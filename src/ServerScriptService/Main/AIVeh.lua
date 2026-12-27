--!native
--!optimize 2
-- Roblox全面大战场——AI 开的地面载具（用户：AI 会自己找载具开）
--   开战后每队最多 2 辆（Config.AIVeh 能改）：坦克三成二、步战车三成一，型号从本队能开的里挑；被毁 45 秒后再派
--   守方：营地车场的空车位出发 → 寻路（Nav 流场）去当前要守的据点（被攻的优先），在据点外 50～110 格找块平地停下当火力点
--   攻方：第二阶段起在攻击出发阵地出发；同一块陆地上有拿下的据点就从那里出发；都没有（第一阶段打前哨岛）就在登陆平台旁坐气垫艇，
--     直线冲到登陆场的海滩、上岸放下车（同玩家开的气垫艇），再寻路去据点
--   打：每 0.3 秒找射程内、看得见（地形、烟幕不挡）的敌人——车、工事用主炮，步兵、机器人用并列机枪（没有机枪就主炮）；
--     炮塔按真实回转速度转过去、按距离抬高炮口（炮弹有落差），对准了才打；新目标先瞄 1～2 秒；有目标时放慢开
--   撤：血掉到三成五以下、或者主炮打光了，往出发的地方撤，撤到了就收走（不算被毁）；卡住了往旁边倒一下
--   11-28 晚（用户「然后目前人机坦克太假」）照真人车组开、打：车速有惯性（按型号加速、刹车，倒车最快 rev），不再一下子满速、一下子停住；
--     主炮打车、工事是「短停射击」——炮快装好了就刹停，停稳、瞄准了才开炮，开完接着走（行进间只有有稳定器的近距离才打，还更散）；
--     在据点守着的：车头对着敌人（正面装甲），打一炮倒回去二三十格躲着装弹、装好了再开出来打（打了就躲）；
--     新目标先瞄一两秒到三秒，第一发更散、第二发好一点、第三发起才准（修正），开着的时候更散
--   车是 Armor 的实体（客户端照样画、炮塔按 Ty / Gp 转、车轮按 Sp 转），Driver 属性 −1：没有「E 上车」、不算「可驾驶」，也不占玩家的名额
local RS = game:GetService("ReplicatedStorage")

local AIVeh = {}

function AIVeh.init(G)
  local Config, Map = G.Config, G.Map
  local VD = require(RS:WaitForChild("VehDefs"))
  local BAL = require(RS:WaitForChild("Ballistics"))
  local VC = require(RS:WaitForChild("VehCollide"))   -- 挡车、绕车（用户「把123做掉」③）
  local V, CF = Vector3.new, CFrame.new
  local now = os.clock
  local A = Config.AIVeh or {}
  local MAX = A.max or 2           -- 每队同时几辆
  local REDO = A.redo or 45        -- 被毁 / 收走以后多久再派（秒）
  local RETREAT = A.retreat or 0.35
  local GUN_R, MG_R = A.gunRange or 1500, A.mgRange or 700   -- 交战距离（格）：主炮约 540 米、机枪约 250 米
  local list = {}
  G.aiVehicles = list
  local nextAt = { atk = 0, def = 0 }
  -- 电脑车不再无限补（12-02 晚，测试员对照战雷、用户转来）：照战雷每个电脑车组一套阵容——每队一局最多派「车位 × LIVES」辆，派完就没了
  local LIVES = A.lives or 3
  local spawnedN = { atk = 0, def = 0 }
  local aiSpawnN = 0   -- 赤桥雪谷：去中间那个点的电脑车两处车场轮着出

  local serial = 0

  local function flat(v) return V(v.X, 0, v.Z) end
  local function angDiff(a, b) return (a - b + 180) % 360 - 180 end
  local function approach(x, to, d)
    if math.abs(to - x) <= d then return to end
    return x + ((to > x) and d or -d)
  end

  ---------------------------------------------------------------- 去哪

  -- 能去的据点：攻方打当前阶段还没拿下的（主攻，不去侧翼）；守方守自己手里的——当前阶段的，或者（当前阶段的不在这块陆地上，
  --   比如第一阶段的前哨岛）下一阶段的（纵深，先在那里等着）。land：车在哪块陆地上（车过不了海，只挑这块陆地上的）
  local function eligible(team, p, land)
    local s = G.points and G.points[p.id]
    if G.conquest and G.conquest() then   -- 征服（沙漠）：两边一样——敌人的、中立的据点去打，自己的被压着回去守
      if not s or s.off then return 0 end   -- ⑱ 这一局不用的据点
      if s.owner == team then return s.pressed and 3 or 0 end
      return (s.owner == "none") and 2 or 2.4
    end
    if not s or s.locked or (land and p.land ~= land) or (G.flankOf and G.flankOf[p.id]) then return 0 end
    local active = not G.pointActive or G.pointActive(p.id)
    if team == "atk" then return (active and s.owner ~= "atk") and 2 or 0 end
    if s.owner ~= "def" then return 0 end
    if active then return 2 + (s.atk or 0) + (s.prog or 0) * 3 end
    return 0   -- 用户（交战区）：只去当前交战区
  end
  local function pickGoal(team, land)
    local best, bs = nil, 0
    for _, p in ipairs(Map.POINTS) do
      local sc = eligible(team, p, land)
      if sc > 0 then
        sc += math.random() * 0.2
        if sc > bs then best, bs = p, sc end
      end
    end
    return best
  end
  -- 据点外一圈找块能停车的平地（攻方停在自己来的那一侧）
  -- 桥面上的位置（赤桥雪谷：B 在钢桥正中，Map.deckAt）：四面 14 格以内都还是桥面（或者差不多高的岸）才算——车身整个在桥面里、掉头有余地
  local function deckOk(x, z)
    local dy = Map.deckAt and Map.deckAt(x, z)
    if not dy then return true end
    return Map.height(x + 14, z) >= dy - 6 and Map.height(x - 14, z) >= dy - 6 and Map.height(x, z + 14) >= dy - 6 and Map.height(x, z - 14) >= dy - 6
  end
  local function holdSpot(p, from)
    -- 地图自己定了守在哪的（Map.pointHold，赤桥雪谷：B 的钢桥炸断以后守在自己来的那一岸的桥头）
    if Map.pointHold then
      for _ = 1, 8 do
        local hx, hz = Map.pointHold(p.id, from and from.X, from and from.Z)
        if not hx then break end
        if Map.isLand(hx, hz) and (not G.spotClear or G.spotClear(hx, hz, 7, 13, 8)) then return V(hx, 0, hz) end
      end
    end
    -- 点在桥面上：沿着桥的中线、在自己来的那一头排开（桥是东西向的；随便朝一个方向挑十有八九落在桥外面的河里）
    local dyP, br = nil, nil
    if Map.deckAt then dyP, br = Map.deckAt(p.x, p.z) end
    if dyP and br then
      local side = (from and from.X < p.x) and -1 or 1
      for _ = 1, 12 do
        local x = p.x + side * (30 + math.random() * 50)   -- 都在占领圈里（半径 90）
        local z = (br.z or p.z) + (math.random() - 0.5) * 16
        if Map.isLand(x, z) and deckOk(x, z) and (not G.spotClear or G.spotClear(x, z, 7, 13, 8)) then return V(x, 0, z) end
      end
    end
    for _ = 1, 16 do
      local a = math.random() * math.pi * 2
      if from then   -- 朝着来的方向 ±60°
        local d = flat(from - V(p.x, 0, p.z))
        if d.Magnitude > 1 then a = math.atan2(d.Z, d.X) + (math.random() - 0.5) * math.rad(120) end
      end
      local r = 50 + math.random() * 60
      local x, z = p.x + math.cos(a) * r, p.z + math.sin(a) * r
      if Map.isLand(x, z) and Map.slope(x, z) < 0.35 and deckOk(x, z) and (not G.spotClear or G.spotClear(x, z, 7, 13, 8)) then return V(x, 0, z) end
    end
    return V(p.x, 0, p.z)
  end
  -- 离据点最近的登陆场（同一块陆地）
  local function landingFor(p)
    local best, bd = nil, 1e18
    for _, b in ipairs(Map.LANDINGS) do
      if (b.isle or "main") == p.land then
        local d = (b.cx - p.x) ^ 2 + (b.z - p.z) ^ 2
        if d < bd then best, bd = b, d end
      end
    end
    return best
  end

  ---------------------------------------------------------------- 派车

  local function maxFor(team)
    local W = Config.Wt or {}
    if W.on and W.aiMax then   -- 战雷式（用户 11-25「都要做」）：真人不够一队 teamSize 个，电脑开车补，每队最多 aiMax 辆
      -- 用户 11-26「匹配一分钟后人不够就补人机」：按这一局真打的人数（WtMatch.lua G.matchPlayers：匹配进来的、半路加入的）补满 teamSize；
      --   在机库里没点开战的不算（原来按在线人数算、最少也补 2 辆）
      local real = 0
      if G.matchPlayers then real = G.matchPlayers(team)
      else for _, P in pairs(G.P) do if P.team == team and P.pl then real += 1 end end end
      return math.max(0, math.min(W.aiMax, (W.teamSize or 8) - real))
    end
    return MAX
  end
  G.aiVehCanSpawn = function(team) return spawnedN[team] < LIVES * math.max(1, maxFor(team)) end   -- Round.lua 判「一方没车可出」
  local function usable(id)
    local d = VD.get(id)
    return d and not d.needsAir and d.weapons and #d.weapons > 0 and (d.cat == "tank" or d.cat == "apc")
  end
  G.aiVehUsable = usable   -- 测试用（wtreal.lua：电脑车按科技树挑得到拆出来的型号——G.treePickAi 就是拿它筛的）
  local pickTree = nil   -- 这次挑中的科技树那一项（setup 记到车上）
  local function pickModel(team)
    local tankK = 0.67
    local cat = (math.random() < tankK) and "tank" or "apc"
    pickTree = nil
    if G.treePickAi and (Config.Wt or {}).on then   -- 战雷式：按这一局的战斗等级从科技树挑，车上写科技树里的名字
      local it = G.treePickAi(team, cat, usable, (cat == "tank") and "apc" or "tank")
      if it then
        pickTree = it
        return it.play
      end
    end
    local ids = {}
    local V0 = Config.Vehicles[team] or {}
    for _, id in ipairs(V0[cat] or {}) do if usable(id) then table.insert(ids, id) end end
    -- 这一类本队没有车了（11-24 红方的步战车全删了）：换另一类挑，不至于这一轮不出车
    if #ids == 0 then
      for _, id in ipairs(V0[(cat == "tank") and "apc" or "tank"] or {}) do if usable(id) then table.insert(ids, id) end end
    end
    if #ids == 0 then return nil end
    return ids[math.random(#ids)]
  end
  -- 车位上有没有车（玩家的、AI 的）
  local function clearAt(pos, r)
    for _, x in ipairs(G.vehicles or {}) do
      if x.alive and (flat(x.root.CFrame.Position) - flat(pos)).Magnitude < r then return false end
    end
    return true
  end
  local function landSpot(x, z, r)
    for _ = 1, 12 do
      local a, rr = math.random() * math.pi * 2, math.random() * r
      local px, pz = x + math.cos(a) * rr, z + math.sin(a) * rr
      if Map.isLand(px, pz) and Map.slope(px, pz) < 0.35 and not (Map.inHarbor and Map.inHarbor(px, pz, 10)) and clearAt(V(px, 0, pz), 16) then return px, pz end
    end
    return nil
  end

  -- 电脑车组（用户 11-26「人机的分数也要出现在记分板」）：每队一份名单，一局里一直是这几个人——车被打掉了，下一辆还是他开（名字、击毁、
  --   阵亡、占点、得分接着记），记分板、结算页照真人一样排（G.aiBoard）；新一局清空
  local CREW_NAMES = {
    atk = { "Wang Lei", "Li Qiang", "Zhang Wei", "Liu Yang", "Chen Jie", "Yang Fan", "Zhao Yong", "Huang Tao", "Zhou Bin", "Wu Hao",
      "Sun Peng", "Ma Jun", "Ivanov", "Petrov", "Smirnov", "Volkov" },
    def = { "J. Miller", "R. Davis", "T. Walker", "M. Carter", "S. Brooks", "D. Hayes", "K. Weber", "F. Becker", "L. Wagner", "H. Schulz",
      "K. Tanaka", "Y. Sato", "A. Reed", "B. Cole", "N. Price", "P. Foster" },
  }
  local crews = { atk = {}, def = {} }
  local function crewFor(team)
    for _, c in ipairs(crews[team]) do
      if not (c.e and c.e.alive and c.e.ai) then return c end   -- 车没了（被毁、撤回去收走了）：这个人接着开下一辆
    end
    local names = CREW_NAMES[team] or CREW_NAMES.atk
    local i = #crews[team] + 1
    local c = { team = team, name = names[(i - 1) % #names + 1] .. ((i > #names) and (" " .. i) or ""), k = 0, d = 0, s = 0, c = 0, vk = 0, ak = 0, ai = true, id = -(1000 + i + ((team == "def") and 100 or 0)) }
    table.insert(crews[team], c)
    return c
  end
  G.aiCrews = crews   -- 测试用
  G.aiCrewFor = crewFor   -- 电脑开的飞机、直升机（AIAir.lua）也从这份名单里出人：记分板、结算页一起排
  function G.aiBoard()
    local out = {}
    for _, team in ipairs({ "atk", "def" }) do
      for _, c in ipairs(crews[team]) do
        local e = c.e
        table.insert(out, { n = c.name, id = c.id, t = team, k = c.k, d = c.d, s = c.s, c = c.c, vk = c.vk, ak = c.ak, r = "crew", bot = true,
          veh = e and e.treeKey or nil })
      end
    end
    return out
  end
  G.on("roundStart", function() crews.atk, crews.def = {}, {} end)

  local function setup(e, team, goal, home, state)
    serial += 1
    local tit = pickTree
    pickTree = nil
    local nm = string.upper(e.def.id)
    if tit then   -- 科技树挑的：车上记着科技树的键（名牌、击毁提示、击杀栏写它的名字；借来的型号也写自己的名字）
      e.treeKey = tit.key
      e.model:SetAttribute("TreeKey", tit.key)
      nm = tit.en or nm
    end
    local crew = crewFor(team)
    crew.e = e
    e.counts = 1   -- 占点算数（Ents.countAt；跟机器人一样按 botW 折算）
    e.ai = { state = state, goal = goal.id, land = goal.land, home = home, hold = nil, tgt = nil, seekT = 0, aimT = 0, stuckT = 0, lastP = e.root.CFrame.Position,
      sideT = 0, holdT = 0, crew = crew, v = 0, shotN = 0, lastShot = -9, scootT = 0, scootTo = nil, goAfter = 0 }
    e.model:SetAttribute("Crew", crew.name)   -- 名牌写开车的人（客户端按这个显示，没有就照旧写车名）
    local _ = nm
    e.emptyAt, e.resP = nil, nil
    e.model:SetAttribute("Driver", -1)   -- 有人开着：客户端不出「E 上车」、不标「可驾驶」
    e.model:SetAttribute("AI", true)
    table.insert(list, e)
    return e
  end

  local function spawn(team)
    local goal = pickGoal(team, nil)   -- 守方也不限陆地了：在目标后面的集结点出车（前哨岛 A 也守得到）
    if not goal then return nil end
    local id = pickModel(team)
    if not id then return nil end
    local d = VD.get(id)
    if (G.conquest and G.conquest()) or Map.BASES then   -- 征服、沙海（固定在主基地出生）：从自己基地车场的空车位出车
      if Map.PADS then   -- 赤桥雪谷：一边两处车场——挑离要去的据点近的那一处的空位（去 A 的从北边出、去 C 的从南边出；去 B 的两处轮着）
        local best, bd = nil, math.huge
        for i, p in ipairs(G.pads or {}) do
          if p.team == team and p.kind == "veh" and not p.sea and clearAt(p.base.Position, 16) then
            local c = p.base.Position
            local dd = math.sqrt((c.X - goal.x) ^ 2 + (c.Z - goal.z) ^ 2) + i * 0.01
            if math.abs(goal.z) < 600 then dd = ((aiSpawnN + (p.zone or 1)) % 2) * 5000 + i end
            if dd < bd then best, bd = p, dd end
          end
        end
        if not best then return nil end
        aiSpawnN += 1
        local e = G.newVehicle(team, id, G.vehBaseAt(d, best.base.Position.X, best.base.Position.Z, best.base.LookVector))
        return setup(e, team, goal, best.base.Position, "go")
      end
      for _, p in ipairs(G.pads or {}) do
        if p.team == team and p.kind == "veh" and not p.sea and clearAt(p.base.Position, 16) then
          local e = G.newVehicle(team, id, G.vehBaseAt(d, p.base.Position.X, p.base.Position.Z, p.base.LookVector))
          return setup(e, team, goal, p.base.Position, "go")
        end
      end
      return nil
    end
    if team == "def" then
      -- 用户（出生点跟着战线走）：目标后面的集结点出车；那里有敌人（或找不到平地）才从营地车场出
      local rp = G.rallyOf and G.rallyOf(goal.id)
      if rp then
        local x, z = landSpot(rp.x, rp.z, 60)
        if x and Map.landOf(x, z) == goal.land then
          local e = G.newVehicle(team, id, G.vehBaseAt(d, x, z, V(goal.x - x, 0, goal.z - z)))
          return setup(e, team, goal, V(x, 0, z), "go")
        end
      end
      if goal.land ~= Map.landOf(Map.CAMP.x, Map.CAMP.z) then return nil end   -- 营地开不过去（在别的岛上）
      for _, p in ipairs(G.pads or {}) do
        if p.team == "def" and p.kind == "veh" and not p.sea and clearAt(p.base.Position, 16) then
          local face = p.base.LookVector
          local e = G.newVehicle(team, id, G.vehBaseAt(d, p.base.Position.X, p.base.Position.Z, face))
          return setup(e, team, goal, p.base.Position, "go")
        end
      end
      return nil
    end
    -- 攻方：攻击出发阵地（第二阶段起）
    local st = G.stagingOk and G.stagingOk(goal.id)
    if st then
      local x, z = landSpot(st.x, st.z, 60)
      if x then
        local e = G.newVehicle(team, id, G.vehBaseAt(d, x, z, V(goal.x - x, 0, goal.z - z)))
        return setup(e, team, goal, V(x, 0, z), "go")
      end
    end
    -- 同一块陆地上拿下的据点
    for _, p in ipairs(Map.POINTS) do
      local s = G.points and G.points[p.id]
      if s and s.owner == "atk" and p.land == goal.land and p.id ~= goal.id then
        local x, z = landSpot(p.x, p.z, 70)
        if x then
          local e = G.newVehicle(team, id, G.vehBaseAt(d, x, z, V(goal.x - x, 0, goal.z - z)))
          return setup(e, team, goal, V(x, 0, z), "go")
        end
      end
    end
    -- 沙漠图：南边前进基地的车场出车，自己开上去（没有气垫艇）
    if Map.LANDONLY then
      for _, p in ipairs(G.pads or {}) do
        if p.team == "atk" and p.kind == "veh" and not p.sea and clearAt(p.base.Position, 16) then
          local face = p.base.LookVector
          local e = G.newVehicle(team, id, G.vehBaseAt(d, p.base.Position.X, p.base.Position.Z, face))
          return setup(e, team, goal, p.base.Position, "go")
        end
      end
      return nil
    end
    -- 坐气垫艇冲滩：登陆平台旁的水面车位
    local LC = G.LCAC
    if not (LC and G.lcacCarry) then return nil end
    for _, p in ipairs(G.pads or {}) do
      if p.team == "atk" and p.kind == "veh" and p.sea and clearAt(p.base.Position, 20) then
        local c = p.base.Position
        local face = V(p.base.LookVector.X, 0, p.base.LookVector.Z).Unit
        local b = CFrame.lookAt(V(c.X, LC.deck, c.Z), V(c.X, LC.deck, c.Z) + face)
        local e = G.newVehicle(team, id, b)
        G.lcacCarry(e, b)
        local e2 = setup(e, team, goal, c, "boat")
        local lb = landingFor(goal)
        e2.ai.beach = lb and V(lb.cx + (math.random() - 0.5) * 120, 0, lb.z - (lb.dir or 1) * 60) or V(goal.x, 0, goal.z)
        return e2
      end
    end
    return nil
  end

  -- 收走（撤回去了、回合结束）：不算被毁
  local function remove(e)
    e.ai = nil
    if e.lcac then G.removeEnt(e.lcac) end
    for i, x in ipairs(G.vehicles or {}) do
      if x == e then table.remove(G.vehicles, i) break end
    end
    G.removeEnt(e)
  end

  ---------------------------------------------------------------- 开

  -- 挡车、绕车（用户「把123做掉」③：原来电脑车直接从别的车、残骸里穿过去）——
  --   往前看一段（越快看得越远，VehCollide.sweep），挡着就往两边找空的方向（这回往哪边躲记着，不左右来回晃）；
  --   挪完这一步撞进去的推回来（VehCollide.resolve：斜着蹭上去顺着滑，正面顶上就停）；前面、两边都挡死，停着顶了一秒多：倒一段再从旁边绕
  local AVOID = { 25, 50, 75, 100 }
  local function clearHeading(e, p, hdg, obs, dist)
    local d, A0 = e.def, e.ai
    local ahead = math.clamp(math.abs(A0.v or 0) * 2.2 + 8, 10, 60)
    ahead = math.min(ahead, math.max(dist - d.L * 0.5, 4))   -- 目标就在前面：不往目标后面看
    if not VC.sweep(p.X, p.Y, p.Z, hdg.X, hdg.Z, d, ahead, obs) then return hdg, 1 end
    local s0 = A0.avoidSide or ((math.random() < 0.5) and 1 or -1)
    for _, a in ipairs(AVOID) do
      for _, s in ipairs({ s0, -s0 }) do
        local h = CFrame.Angles(0, math.rad(a * s), 0) * hdg
        if not VC.sweep(p.X, p.Y, p.Z, h.X, h.Z, d, ahead, obs) then
          A0.avoidSide = s
          return h, (a <= 50) and 0.7 or 0.45
        end
      end
    end
    return hdg, 0
  end
  -- 这一步车底从 p（朝 look）挪到 np（朝 nl）：撞进别的车、残骸的推回来；返回推完的位置、这一步有没有正面顶上（停住）
  local function blockMove(e, p, look, np, nl, v, obs, dt)
    if #obs == 0 then return np, false end
    local d, A0 = e.def, e.ai
    local x, z, hits = VC.resolve({ x = np.X, y = p.Y, z = np.Z, yaw = math.atan2(-nl.X, -nl.Z) }, { x = p.X, y = p.Y, z = p.Z, yaw = math.atan2(-look.X, -look.Z) },
      d, obs, dt)
    local stopped = false
    for _, h in ipairs(hits) do
      local into = -(nl.X * v * h.nx + nl.Z * v * h.nz)   -- 往它里面开的速度
      if into > 0.05 and math.abs(v) > 0.05 and into / math.abs(v) > 0.72 then stopped = true end
      -- 自己开着撞上去、够快：两辆都伤（Armor.lua 按质量分速度变化；同一对车 1.5 秒算一次）
      if h.fresh and into >= VC.RAM_MIN and G.vehRamHit and h.o.e and h.o.e.kind == "veh" then
        G.vehRamHit(e, h.o.e, into, (p + h.o.e.root.CFrame.Position) / 2)
      end
    end
    if #hits > 0 then A0.bumpT = now() end
    return V(x, np.Y, z), stopped
  end

  -- 车底朝 face 往前挪一步（转向有上限、急转弯慢下来）；返回挪了多远
  -- 开：车速有惯性（用户 11-28 晚「然后目前人机坦克太假」：原来一下子满速、一下子停住）——e.ai.v 往要的速度靠，加速按型号的 accel、
  --   刹车快两倍半（快到了按 v² / 2a 提前刹），倒车最快 rev。goalPos = nil：刹停；back：倒着开（车头不转过去，屁股朝着 goalPos）
  --   挡车（用户「把123做掉」③）：前面有车、残骸就往两边绕（clearHeading），撞进去的推回来（blockMove），顶死了倒一段再从旁边绕
  local function drive(e, goalPos, dt, speedK, back)
    local d = e.def
    local A0 = e.ai
    local base = G.vehBaseOf(e)
    local p = base.Position
    local look = flat(base.LookVector)
    look = (look.Magnitude > 0.01) and look.Unit or V(0, 0, -1)
    local acc = d.accel or 6
    local mob = not (e.wt and e.wt.mob == false)   -- 战雷式伤害：开不动了（Wt.lua）
    local t = now()
    local obs = (not e.lcac and G.vehObsNear) and G.vehObsNear(e, p, d.L + math.abs(A0.v or 0) * 2.5 + 40) or {}
    -- 顶死了在倒车（倒 1.6 秒，再往空的那一边绕 3 秒）
    if A0.backUntil and t < A0.backUntil then
      goalPos, back, speedK = p - look * 30, true, 0.6
    elseif A0.sideUntil and t < A0.sideUntil and A0.sideTo then
      goalPos, back = A0.sideTo, false
    elseif A0.backUntil then
      A0.backUntil = nil
      local s = A0.avoidSide or 1
      A0.sideTo, A0.sideUntil = p + (CFrame.Angles(0, math.rad(70 * s), 0) * look) * 45, t + 3
    end
    local want, nl = 0, look
    local jam = false   -- 想走、前面两边都挡着
    local far = false   -- 目标还远（不在跟前）
    if mob and goalPos then
      local to = flat(goalPos - p)
      local dist = to.Magnitude
      if dist >= 4 then
        local hdg = back and -to.Unit or to.Unit
        local slowK = 1
        if not back and #obs > 0 then hdg, slowK = clearHeading(e, p, hdg, obs, dist) end
        -- 前面、两边都挡着：目标还远就算顶死了（等一会儿倒车绕开）；目标就在跟前（守的地方被残骸、别的车占了）就停在这儿，不来回折腾
        far = dist > d.L * 1.5 + 10
        jam = slowK == 0 and far
        local ang = math.atan2(look:Cross(hdg).Y, look:Dot(hdg))
        local maxT = math.rad(d.turn or 36) * dt
        nl = CFrame.Angles(0, math.clamp(ang, -maxT, maxT), 0) * look
        local vmax = back and (d.rev or (d.speed or 30) * 0.35) or (d.speed or 30)
        want = vmax * speedK * math.clamp(1 - math.abs(ang) / math.rad(100), 0.25, 1) * slowK
        local brakeD = ((A0.v or 0) ^ 2) / (2 * acc * 2.5) + 3
        if dist < brakeD then want *= math.clamp(dist / brakeD, 0.15, 1) end
        if back then want = -want end
      end
    end
    local v = A0.v or 0
    local braking = want == 0 or v * want < 0 or math.abs(want) < math.abs(v)
    v = approach(v, want, (braking and acc * 2.5 or acc) * dt)
    if not mob then v = 0 end
    A0.v = v
    -- 顶死了一秒多（前面两边都挡着、或者一直正面顶着别的车）：倒车，倒完往旁边绕；能走了就不算
    if jam and mob then
      A0.blockT = A0.blockT or t
    elseif not (A0.stopT and t - A0.stopT < 0.4) then
      A0.blockT = nil
    end
    if A0.blockT and t - A0.blockT > 1.2 and not A0.backUntil then
      A0.backUntil, A0.blockT = t + 1.6, nil
      A0.unjamN = (A0.unjamN or 0) + 1   -- 测试用
    end
    if G.vehNote then G.vehNote(e, math.abs(v), e.root.CFrame.Position.Y) end   -- 撞车时验速度用（Armor.lua）
    if math.abs(v) < 0.05 then
      A0.v = 0
      e.model:SetAttribute("Sp", 0)
      -- 停着也要让：一开始就叠着的（刚派出来、别人开进来）慢慢分开
      if #obs > 0 then
        local np2 = blockMove(e, p, look, p, look, 0, obs, dt)
        if (np2 - p).Magnitude > 1e-3 then G.moveEnt(e, G.vehBaseAt(d, np2.X, np2.Z, look) * CF(0, d.H / 2, 0)) end
      end
      return 0
    end
    local np = p + nl * (v * dt)
    local nb
    if e.lcac then   -- 气垫艇上：车底在艇的甲板高度；冲上沙滩放下车
      local LC = G.LCAC
      local h = Map.height(np.X, np.Z)
      if h > 0.8 then
        G.lcacDropOff(e)
        nb = G.vehBaseAt(d, np.X, np.Z, nl)
      else
        local y = math.max(Map.ground(np.X, np.Z), 0) + LC.deck
        nb = CFrame.lookAt(V(np.X, y, np.Z), V(np.X, y, np.Z) + nl)
        if e.lcac and e.lcac.alive then G.moveEnt(e.lcac, G.lcacUnder(nb)) end
      end
    else
      -- 前面是海：不往下开。在桥面上（Map.deckAt，赤桥雪谷）再加一条：车身两侧、车头探出桥边（下面比桥面低一大截）也不往前开——
      --   原来只看车身中心，桥面窄，在桥上掉头时半个车身探出去、整车歪到桥外面卡死（12-19 模拟对局里测出来的）
      local wet = Map.height(np.X, np.Z) < -(Map.WADE and (Map.WADE - 0.4) or 2) and not d.amphib   -- 能蹚水的图（雾冠河谷 Map.WADE）：比玩家的限浅 0.4 格
      if not wet and Map.deckAt then
        local dy = Map.deckAt(p.X, p.Z)
        if dy then
          local hw = (d.W or 10) * 0.5 + 1.5
          local rx, rz = -nl.Z, nl.X
          local fk = ((v >= 0) and 1 or -1) * (d.L or 20) * 0.45
          local fx, fz = np.X + nl.X * fk, np.Z + nl.Z * fk
          if Map.height(np.X + rx * hw, np.Z + rz * hw) < dy - 6 or Map.height(np.X - rx * hw, np.Z - rz * hw) < dy - 6
            or Map.height(fx + rx * hw, fz + rz * hw) < dy - 6 or Map.height(fx - rx * hw, fz - rz * hw) < dy - 6 then wet = true end
        else
          -- 从桥底下 / 桥旁边的低处往桥面那一块里开（两栖车在河里游到桥底下、车在原来桥底下的岸坡上）：桥面比这儿高一大截，上不去——
          --   不拦的话下一步整车被摆到桥面上（凭空跳上去）
          --   （看往前走的那一头：车头 / 车尾中间和两个角——车头一探进桥面那一块，摆车的时候那一头就照桥面的高度翘起来）
          local fk = ((v >= 0) and 1 or -1) * (d.L or 20) * 0.45
          local hw = (d.W or 10) * 0.5
          local fx, fz = np.X + nl.X * fk, np.Z + nl.Z * fk
          local g0 = math.max(Map.height(p.X, p.Z), 0) + 6
          local dn = Map.deckAt(fx, fz) or Map.deckAt(fx - nl.Z * hw, fz + nl.X * hw) or Map.deckAt(fx + nl.Z * hw, fz - nl.X * hw)
          if dn and dn > g0 then wet = true end
        end
      end
      if wet then
        -- 停住，车头原地转向要去的方向（原来停住就不转了：面朝水边的车想掉头也动不了，一直卡着）；旁边有别的车 / 残骸时不转（会蹭上）
        A0.v = 0
        e.model:SetAttribute("Sp", 0)
        if #obs == 0 and (nl - look).Magnitude > 1e-4 then G.moveEnt(e, G.vehBaseAt(d, p.X, p.Z, nl) * CF(0, d.H / 2, 0)) end
        return 0
      end
      -- 前面是楼（Map.bldAt，车身半宽）就停住（卡住了 think 里会往旁边倒一下）；已经卡在楼边上的让它开出来
      if Map.bldAt then
        local hw = (d.W or 10) * 0.5
        if Map.bldAt(np.X, np.Z, hw) and not Map.bldAt(p.X, p.Z, hw) then A0.v = 0 e.model:SetAttribute("Sp", 0) return 0 end
      end
      -- 别的车、残骸挡着（用户「把123做掉」③）：推回到刚好碰着；正面顶上就停住（顶久了上面倒车绕开）
      local stopped
      np, stopped = blockMove(e, p, look, np, nl, v, obs, dt)
      if stopped then
        A0.v = 0
        if far then A0.stopT, A0.blockT = t, A0.blockT or t end
      end
      nb = G.vehBaseAt(d, np.X, np.Z, nl)
    end
    G.moveEnt(e, nb * CF(0, d.H / 2, 0))
    if G.treeTouch then G.treeTouch(np, d, nl) end   -- 开过去撞倒树（Trees.lua）
    e.model:SetAttribute("Sp", math.floor(v * 3.6 / 2.8 + 0.5))
    return math.abs(v * dt)
  end
  -- 原地转车头（faceTo、pivot）：转过去车角会撞进别的车、残骸就先不转（用户「把123做掉」③；一开始就叠着的照转）
  local function turnBlocked(e, p, look, nl, dt)
    if not G.vehObsNear then return false end
    local obs = G.vehObsNear(e, p, e.def.L + 20)
    if #obs == 0 then return false end
    local _, _, hits = VC.resolve({ x = p.X, y = p.Y, z = p.Z, yaw = math.atan2(-nl.X, -nl.Z) }, { x = p.X, y = p.Y, z = p.Z, yaw = math.atan2(-look.X, -look.Z) },
      e.def, obs, dt)
    for _, h in ipairs(hits) do if h.fresh then return true end end
    return false
  end
  -- 停着把车头转向 pos（正面装甲对着敌人）：差 25° 以上才转，原地转（按型号的转向速度的七成）
  local function faceTo(e, pos, dt)
    local d = e.def
    if e.wt and e.wt.mob == false then return end
    local base = G.vehBaseOf(e)
    local look = flat(base.LookVector)
    look = (look.Magnitude > 0.01) and look.Unit or V(0, 0, -1)
    local to = flat(pos - base.Position)
    if to.Magnitude < 1 then return end
    local ang = math.atan2(look:Cross(to.Unit).Y, look:Dot(to.Unit))
    if math.abs(ang) < math.rad(25) then return end
    local maxT = math.rad((d.turn or 36) * 0.7) * dt
    local nl = CFrame.Angles(0, math.clamp(ang, -maxT, maxT), 0) * look
    local p = base.Position
    if turnBlocked(e, p, look, nl, dt) then return end
    G.moveEnt(e, G.vehBaseAt(d, p.X, p.Z, nl) * CF(0, d.H / 2, 0))
  end

  -- 没有炮塔的车（VehDefs turret.arc：SU-100 这类）：目标在炮的射界外面——停下来原地转车头（over 度，往右为正），转到射界里再打
  local function pivot(e, over, dt)
    local d = e.def
    if e.wt and e.wt.mob == false then return end
    local base = G.vehBaseOf(e)
    local look = flat(base.LookVector)
    look = (look.Magnitude > 0.01) and look.Unit or V(0, 0, -1)
    local maxT = math.rad(d.turn or 30) * dt
    local nl = CFrame.Angles(0, -math.clamp(math.rad(over), -maxT, maxT), 0) * look   -- 同 drive：绕 Y 转负角是往右
    local p = base.Position
    e.model:SetAttribute("Sp", 0)
    if turnBlocked(e, p, look, nl, dt) then return end
    G.moveEnt(e, G.vehBaseAt(d, p.X, p.Z, nl) * CF(0, d.H / 2, 0))
  end

  -- 朝 key（据点）的下一个路点：流场（Nav）有就跟着走，没有（不在一块陆地上、还没算好）直接朝目标
  local function waypoint(e, dest)
    local p = e.root.CFrame.Position
    -- 离得远、或者（钢城）中间隔着楼：跟着流场走（街道）
    local far = (flat(dest - p)).Magnitude > 140 or (Map.segBlocked and Map.segBlocked(p.X, p.Z, dest.X, dest.Z, 10))
    if far and G.navNext then
      local wp = G.navNext(p, e.ai.goal)
      if wp then return wp end
    end
    return dest
  end

  ---------------------------------------------------------------- 看、打

  local function weaponsOf(d)
    local main, mg = nil, nil
    for _, wid in ipairs(d.weapons or {}) do
      local w = VD.W[wid]
      if w and w.kind == "shell" and not main then main = wid end
      if w and w.kind == "gun" and not mg then mg = wid end
    end
    return main, mg
  end
  local function eyeOf(e) return G.vehBaseOf(e) * CF(0, e.def.H + 1, 0) end
  local function canSee(from, to)
    if not Map.lineClear(from, to, math.clamp((to - from).Magnitude / 40, 10, 40)) then return false end
    if G.smokeBlocks and G.smokeBlocks(from, to) then return false end
    return true
  end
  -- 敌人：{ pos, kind = "veh" / "fort" / "inf", ref }
  local function findTarget(e)
    local main, mg = weaponsOf(e.def)
    local eye = eyeOf(e).Position
    local best, bs = nil, math.huge
    local function consider(pos, kind, ref)
      local dd = (pos - eye).Magnitude
      local range = (kind == "inf") and ((mg and MG_R) or GUN_R * 0.6) or (main and GUN_R or MG_R)
      if kind == "veh" and G.sigK then range *= G.sigK(ref) end   -- 披了多光谱伪装网的车近了才发现（Kit.lua）
      if dd > range then return end
      local sc = dd * ((kind == "veh") and 0.5 or ((kind == "fort") and 0.8 or 1))
      if sc >= bs then return end
      if not canSee(eye, pos + V(0, 1.5, 0)) then return end
      best, bs = { pos = pos, kind = kind, ref = ref }, sc
    end
    for _, P in pairs(G.P) do
      if P.alive and P.team ~= e.team and P.char and not G.inVeh(P) then
        local hrp = P.char:FindFirstChild("HumanoidRootPart")
        if hrp then consider(hrp.Position, "inf", P.char) end
      end
    end
    for _, x in ipairs(G.ents) do
      if x.alive and x.team ~= e.team and x ~= e and not x.air and not x.ship and not x.sea and not x.testDummy then   -- 试驾场的靶车不打（Tech.lua）
        local kind = (x.kind == "bot") and "inf" or ((x.kind == "veh") and "veh") or (x.fort and "fort") or nil
        if kind then consider(x.root.CFrame.Position, kind, x) end
      end
    end
    return best
  end
  local function targetPos(t)
    local r = t.ref
    if typeof(r) == "Instance" then
      local hrp = r.Parent and r:FindFirstChild("HumanoidRootPart")
      return hrp and hrp.Position or nil
    end
    if r and r.alive then return r.root.CFrame.Position end
    return nil
  end
  local function spread(dir, deg)
    local s = math.rad(deg)
    return (dir + V((math.random() - 0.5) * 2 * s, (math.random() - 0.5) * 2 * s, (math.random() - 0.5) * 2 * s)).Unit
  end

  local function fire(e, wid)
    local d, w, st = e.def, VD.wOf(e.def, wid), e.wst[wid]   -- 机枪照战雷那一辆车（射速、弹带，VehDefs.wOf）
    local t = now()
    if not st or t < st.next then return end
    if w and w.kind == "atgm" then return end   -- 反坦克导弹（⑥）要人一直压着十字线导引：电脑车不用
    if w and w.agl then return end   -- 车体上的榴弹发射器（BMPT）：电脑车不用（射界窄、要按瞄准点解抛物线）
    if w and w.kind == "rkt" then return end   -- 车载火箭巢（04 式改）：电脑车不用（九枚一巢、装填 40 秒，留给真人）
    if G.wtCanFire and not G.wtCanFire(e, wid) then return end   -- 战雷式伤害：炮长没了、炮闩坏了
    if st.mag <= 0 then
      if st.reserve <= 0 then return end
      local n = math.min(w.mag, st.reserve)
      st.mag, st.reserve = n, st.reserve - n
    end
    local base = G.vehBaseOf(e)
    local mzw = VD.mgWhich(d, wid)
    local bi = nil
    if not mzw and w.kind == "shell" and d.gun and d.gun.barrels then   -- 双联炮：左右轮流（同 Armor.lua）
      bi = VD.nextBarrel(d, e.barrelI)
      e.barrelI = bi
    end
    local mz = VD.muzzle(d, base, e.ty, e.gp, mzw, e.my, e.mp, bi)
    local S = { team = e.team, name = e.ai.crew.name, bot = e.ai.crew }
    local optK = G.wtOptK and G.wtOptK(e) or 1   -- 观瞄受损 / 打坏（Wt.lua，11-26）：打得不准
    if w.kind == "shell" then
      -- 准头（11-28 晚）：第一发更散（2.2 倍）、第二发 1.4 倍、第三发起照常（修正）；开着打更散（满速 3.5 倍：只有有稳定器的近距离才会行进间开炮）
      local A0 = e.ai
      local mv = math.clamp(math.abs(A0.v or 0) / math.max(d.speed or 30, 1), 0, 1)
      local nk = ((A0.shotN or 0) == 0 and 2.2) or ((A0.shotN or 0) == 1 and 1.4) or 1
      local dir = spread(mz.LookVector, 0.25 * optK * nk * (1 + 2.5 * mv))
      A0.shotN = (A0.shotN or 0) + 1
      A0.lastShot = t
      local ww, a = w, nil
      if G.tankWeaponOf then ww, a = G.tankWeaponOf(wid, w, e.ai.ammo) end
      local trf
      if G.beltRound then ww, a, trf = G.beltRound(e, wid, w, ww, a) end   -- 弹带（BMPT）：一发一发轮（trf：这一发画不画曳光）
      if a then   -- 坦克炮：真实初速、重力、空气阻力（Ballistics.lua），带曳光
        local v0, drag, gs = BAL.launchArgs(a)
        G.launch({ kind = "shell", pos = mz.Position, vel = dir * v0, grav = true, gscale = gs, drag = drag, tracer = G.trOf and G.trOf(a, trf) or a.tr, cls = a.cls, w = ww, src = S, ignore = { e.model },
          life = 60, sab = BAL.sabotOf and BAL.sabotOf(a) or nil })   -- sab：脱壳弹（客户端画弹托飞开、细的弹芯）   -- 用户 11-26「炮弹飞久了会消失」：飞到落地 / 打中 / 出地图才收（Ents.lua），60 秒保底
      else
        G.launch({ kind = "shell", pos = mz.Position, vel = dir * w.speed, grav = true, gscale = w.drop / 0.55, w = w, src = S, ignore = { e.model },
          life = math.max(w.range / w.speed + 0.5, 4000 * BAL.S / w.speed) })   -- 没有弹道表的炮（机关炮、73 毫米）：也飞 4 公里（原来射程 ÷ 初速，一公里多就没了）
      end
      G.fx({ k = "vfire", p = mz.Position, d = dir, f = w.fx, id = e.id, r = (w.rate < 0.5) and w.rate or nil, c = w.cal, g = bi })   -- r、c：机关炮的射速、口径（客户端声音按它）
    else
      if G.mgShot and w.kind == "gun" then   -- 车上机枪照真弹道（12-02 晚，Weapons.lua G.mgShot）：瞄的误差照旧，枪本身的散布那边再加
        e.mgN = e.mgN or {}
        local nB = (e.mgN[wid] or 0) + 1   -- 弹带：第几发（照战雷默认弹带定是不是曳光弹，12-06 夜）
        e.mgN[wid] = nB
        G.mgShot(mz.Position, spread(mz.LookVector, (w.spread or 0.5) * 1.6 * optK), w, S, { e.model }, wid, nil, nil, { tr = BAL.mgTracer(w.trc, nB), vid = e.id })
      else
        G.botShot(mz.Position, mz.Position + spread(mz.LookVector, (w.spread or 0.5) * 1.6 * optK) * (w.range or 600), w, S, { e.model }, 0)
      end
    end
    st.mag -= 1
    local rk = (G.wtReloadK and w.kind == "shell") and G.wtReloadK(e) or 1   -- 装填手没了：装填慢（Wt.lua）
    st.next = t + w.rate * rk
    if st.mag <= 0 and st.reserve > 0 then
      local n = math.min(w.mag, st.reserve)
      st.mag, st.reserve = n, st.reserve - n
      st.next = t + math.max(w.rate, w.reload or 0) * rk
    end
  end

  -- 炮塔转向目标、炮口按距离抬高；对准了开火。返回这次用的武器
  local function aimAndFire(e, tgt, dt)
    local d = e.def
    local main, mg = weaponsOf(d)
    local wid = (tgt.kind == "inf") and (mg or main) or (main or mg)
    if not wid then return end
    local w = VD.W[wid]
    if BAL.GUN[wid] and BAL.aiAmmo then   -- 12-04：每辆车的弹药照战雷那辆车（第一种常是破甲弹）——打车挑穿得最深的炮弹，打人挑榴弹
      local hard = tgt.kind ~= "inf"
      local ck = wid .. (hard and "#h" or "#s")
      e.ai.amPick = e.ai.amPick or {}
      if e.ai.amPick[ck] == nil then e.ai.amPick[ck] = BAL.aiAmmo(wid, d.id, hard) or false end
      e.ai.ammo = e.ai.amPick[ck] or nil
    end
    local base = G.vehBaseOf(e)
    local pos = targetPos(tgt) or tgt.pos
    -- 机枪弹要飞一会儿（12-06 夜起服务器按飞行时间判，Weapons.lua G.mgShot）：车长 / 炮长照目标跑的方向打提前量、按距离往上抬枪口
    --   （0.5 g t²：7.62 毫米 300 米约 0.9 米、600 米 4.5 米）。目标速度按前后两次看到的位置估（水平的；跑得比 60 格 / 秒还快的不算）
    local mgDrop = 0
    if w and w.kind == "gun" and G.mgShot and pos then
      local A0 = e.ai
      local tNow = now()
      local tv = A0.tv
      if not tv or tv.ref ~= tgt.ref then
        tv = { ref = tgt.ref, p = pos, t = tNow, v = V() }
        A0.tv = tv
      elseif tNow - tv.t > 0.08 then
        local v1 = (pos - tv.p) / (tNow - tv.t)
        tv.v = tv.v:Lerp(V(v1.X, 0, v1.Z), 0.5)
        tv.p, tv.t = pos, tNow
      end
      local m = BAL.mgSpec(wid, w)
      local tf = BAL.mgTof(m, (pos - base.Position).Magnitude / BAL.S)
      if tv.v.Magnitude < 60 then pos = pos + tv.v * tf end
      mgDrop = 0.5 * BAL.G * tf * tf
    end
    if d.rws and VD.mgWhich(d, wid) == "rws" then   -- 遥控武器站：机枪塔自己转向目标、M2 自己俯仰，对准了开火（主炮不跟着转）
      local myW, mpW = VD.rwsAim(d, base, e.ty, pos + V(0, ((tgt.kind == "inf") and 1.5 or 1) + mgDrop, 0))
      e.my = (e.my or 0) + approach(0, angDiff(myW, e.my or 0), d.rws.trav * dt)
      e.mp = approach(e.mp or 0, mpW, d.rws.rate * dt)
      e.model:SetAttribute("My", math.floor(e.my * 2 + 0.5) / 2)
      e.model:SetAttribute("Mp", math.floor(e.mp * 2 + 0.5) / 2)
      if now() >= e.ai.aimT and math.abs(angDiff(myW, e.my)) < 3 and math.abs(mpW - e.mp) < 3 then fire(e, wid) end
      return wid
    end
    local l = base:PointToObjectSpace(pos + V(0, (tgt.kind == "inf") and 1.5 or 1, 0)) - d.turret.pivot
    local horiz = math.sqrt(l.X * l.X + l.Z * l.Z)
    local wantYaw = math.deg(math.atan2(l.X, -l.Z))
    local drop = mgDrop
    local se = 0
    if w.kind == "shell" then
      if BAL.GUN[wid] then   -- 坦克炮：车长、炮长有激光测距，按真实弹道算超高角（Ballistics.lua；默认弹种）
        local dist = math.sqrt(horiz * horiz + l.Y * l.Y) / BAL.S
        se = BAL.aimFor(wid, dist, math.atan2(l.Y, math.max(horiz, 1)), e.ai.ammo)
      else
        local tf = horiz / w.speed
        drop = 0.5 * workspace.Gravity * (w.drop or 0.55) * tf * tf
      end
    end
    local el = d.turret.elev or { -6, 18 }
    local wantPitch = math.clamp(math.deg(math.atan2(l.Y + drop, math.max(horiz, 1)) + se), el[1], el[2])
    -- 方向机打坏（Wt.lua trav = 0，用户 11-28「方向机也要能被打坏」）：炮塔不转了，同没有炮塔的车一样原地转车头去瞄；高低机打坏：炮管俯仰定住
    local travK = (e.wt and e.wt.trav) or 1
    e.ty = VD.arcYaw(d, (approach(0, angDiff(wantYaw, e.ty), (d.turret.trav or 40) * travK * dt) + e.ty) % 360)
    if d.turret.arc then
      e.ai.arcOver = VD.arcOver(d, wantYaw)   -- 没有炮塔的车：目标在射界外面，think 里先原地转车头（pivot）
    elseif travK <= 0 then
      local o = angDiff(wantYaw, e.ty)
      e.ai.arcOver = (math.abs(o) > 0.8) and o or 0
    else
      e.ai.arcOver = nil
    end
    if not (e.wt and e.wt.elev == false) then e.gp = approach(e.gp, wantPitch, 22 * dt) end
    e.model:SetAttribute("Ty", math.floor(e.ty * 2 + 0.5) / 2)
    e.model:SetAttribute("Gp", math.floor(e.gp * 2 + 0.5) / 2)
    local tol = (w.kind == "shell") and 1.2 or 4
    -- 主炮：停稳了才打（短停射击）；有稳定器的、四百格（一百四十米）以内的可以行进间打
    local still = math.abs(e.ai.v or 0) < math.max(1.5, (d.speed or 30) * 0.08)
    local moveOk = w.kind ~= "shell" or still or (not d.noStab and horiz < 400)
    if moveOk and now() >= e.ai.aimT and math.abs(angDiff(wantYaw, e.ty)) < tol and math.abs(wantPitch - e.gp) < tol then fire(e, wid) end
    return wid
  end

  ---------------------------------------------------------------- 每辆车一步

  local function think(e, dt)
    local A0 = e.ai
    local t = now()
    -- 准备阶段：原地待命（同真人：WtBattle 倒计时），不找目标、不开火——派在出车位上的先往前开四五十格让出车位
    --   （真人匹配到了也是在出车位上出来：原来电脑车停在车位上，真人的车生不出来），开到了就刹停等着
    if G.round and G.round.phase == "prep" then
      A0.tgt = nil
      if not A0.stage then
        local base = G.vehBaseOf(e)
        local fwd = flat(base.LookVector)
        fwd = (fwd.Magnitude > 0.01) and fwd.Unit or V(0, 0, -1)
        local p = base.Position + fwd * (45 + math.random() * 15) + V(-fwd.Z, 0, fwd.X) * ((math.random() - 0.5) * 30)
        local x, z = landSpot(p.X, p.Z, 30)
        A0.stage = x and V(x, 0, z) or base.Position
      end
      local far = (flat(A0.stage - e.root.CFrame.Position)).Magnitude > 6
      drive(e, far and A0.stage or nil, dt, 0.35)
      return
    end
    local main = weaponsOf(e.def)
    -- 撤：血少了、主炮打光了
    if A0.state ~= "retreat" and A0.state ~= "boat" then
      local st = main and e.wst[main]
      if e.hp < e.maxHp * RETREAT or (st and st.mag <= 0 and st.reserve <= 0) then A0.state = "retreat" end
    end
    -- 目标（0.3 秒一次）
    if t >= A0.seekT then
      A0.seekT = t + 0.3
      local nt = (A0.state ~= "boat") and findTarget(e) or nil
      if nt and (not A0.tgt or A0.tgt.ref ~= nt.ref) then   -- 新目标：车长发现、报给炮长、炮塔转过去，先瞄一会儿（1.5～3 秒），从第一发重新修正
        A0.aimT = t + 1.5 + math.random() * 1.5
        A0.shotN = 0
      end
      A0.tgt = nt
    end
    if A0.tgt then
      local tp = targetPos(A0.tgt)
      if not tp then A0.tgt = nil else A0.tgt.pos = tp aimAndFire(e, A0.tgt, dt) end
    end
    -- 开
    local moved = 0
    local slow = A0.tgt and 0.45 or 0.85
    -- 交战（主炮对车、工事）：炮快装好了（1.5 秒以内）就刹停等着开炮（短停射击），开完看一眼（0.8 秒）再走
    local stMain = main and e.wst[main]
    local engage = A0.tgt ~= nil and A0.tgt.kind ~= "inf" and stMain ~= nil and A0.state ~= "boat" and A0.state ~= "retreat"
    local halt = engage and (stMain.next - t < 1.5 or t < (A0.lastShot or -9) + 0.8) and stMain.mag + stMain.reserve > 0
    if A0.tgt and A0.arcOver and A0.arcOver ~= 0 and A0.state ~= "boat" and A0.state ~= "retreat" then
      pivot(e, A0.arcOver, dt)   -- 没有炮塔的车：先把车头转向目标
      A0.stuckAt = t
    elseif A0.state == "boat" then
      moved = drive(e, A0.beach, dt, 1)
      if not e.lcac then   -- 上岸了：撤的时候撤回这里（登陆平台在海上，车开不回去）
        A0.state, A0.home = "go", e.root.CFrame.Position
      end
    elseif A0.state == "retreat" then
      local home = A0.home
      if (flat(home - e.root.CFrame.Position)).Magnitude < 40 then remove(e) return end
      moved = drive(e, home, dt, 0.8)
    else
      -- 目标据点换了（拿下了、换阶段了）：这块陆地上重新挑；这块陆地上没有能去的了（攻方打下了前哨岛）就收走，换地方再派
      local gp = nil
      for _, p in ipairs(Map.POINTS) do if p.id == A0.goal then gp = p end end
      local cur = gp and eligible(e.team, gp, A0.land) or 0
      if A0.pin then gp, cur = gp or {}, 1 end   -- 测试用（tools/mock/aitank.lua）：钉在 A0.hold 守着，不换目标
      if cur <= 0 or t >= A0.holdT + 30 then
        A0.holdT = t
        local g = pickGoal(e.team, A0.land)
        if not g then remove(e) return end
        if g.id ~= A0.goal and (cur <= 0 or eligible(e.team, g, A0.land) > cur + 0.5) then   -- 有更要紧的（被攻了）才换
          A0.goal, A0.hold, A0.state, gp = g.id, nil, "go", g
        end
      end
      if gp then
        -- 圈会变的点（赤桥雪谷的 B：桥断了圈放大到两岸桥头，修好了缩回桥中间）：原来挑的位置落进了河里 / 落到了圈外面，重挑（两秒看一次）
        if Map.pointR and A0.hold and not A0.pin and gp.x and t >= (A0.holdChk or 0) then
          A0.holdChk = t + 2
          local rr = Map.pointR(gp.id) or Map.POINT_R or 110
          if not Map.isLand(A0.hold.X, A0.hold.Z) or (flat(A0.hold - V(gp.x, 0, gp.z))).Magnitude > math.max(rr, 110) + 5 then A0.hold = nil end
        end
        A0.hold = A0.hold or holdSpot(gp, e.root.CFrame.Position)
        local here = e.root.CFrame.Position
        if A0.state == "hold" and engage and t < (A0.scootT or 0) and A0.scootTo then
          -- 打了就躲：倒回去二三十格（车头还对着敌人）、装好弹再开出来
          moved = drive(e, A0.scootTo, dt, 0.8, true)
        elseif (flat(A0.hold - here)).Magnitude < 25 then
          A0.state = "hold"
          if engage then
            local tp = targetPos(A0.tgt) or A0.tgt.pos
            if math.abs(A0.v or 0) < 0.5 then faceTo(e, tp, dt) end   -- 正面装甲对着敌人
            -- 刚开完一炮、装弹要好几秒：倒回去躲着（后面是楼、是陡坡就不倒）
            if t - (A0.lastShot or -9) < 0.3 and stMain.next - t > 3 and t >= (A0.scootT or 0) + 1 then
              local back = flat(here - tp)
              if back.Magnitude > 1 then
                local to = here + back.Unit * (22 + math.random() * 12)
                local blocked = (Map.bldAt and Map.bldAt(to.X, to.Z, (e.def.W or 10) * 0.5)) or (Map.slope and Map.slope(to.X, to.Z) > 0.35)
                if not blocked then A0.scootTo, A0.scootT = to, t + 2.2 + math.random() * 1.4 end
              end
            end
          end
          moved = drive(e, (not halt and (flat(A0.hold - here)).Magnitude > 6) and A0.hold or nil, dt, 0.5)   -- 躲完开回守的地方；在那儿就刹停
        else
          A0.state = "go"
          local wp = (t < A0.sideT and A0.side) or waypoint(e, A0.hold)
          moved = drive(e, (not halt) and wp or nil, dt, slow)   -- 短停射击：刹停等开炮
        end
      end
    end
    -- 卡住了（想走、走不动）：往旁边倒一下
    if A0.state == "go" or A0.state == "retreat" then
      if t - (A0.stuckAt or t) > 6 then
        local p = e.root.CFrame.Position
        if (flat(p - A0.lastP)).Magnitude < 6 then
          local a = math.random() * math.pi * 2
          A0.side, A0.sideT = p + V(math.cos(a), 0, math.sin(a)) * 60, t + 4
        end
        A0.lastP, A0.stuckAt = p, t
      end
      A0.stuckAt = A0.stuckAt or t
    end
    local _ = moved
  end

  G.aiVehThink = think   -- 测试用（tools/mock/newveh2.lua：没有炮塔的车，目标在射界外面原地转车头）

  ---------------------------------------------------------------- 每帧（10 次 / 秒）

  local acc, spawnT = 0, 0
  G.onFrame(function(dt)
    acc += dt
    if acc < 0.1 then return end
    local step = acc
    acc = 0
    local R = G.round
    -- 准备阶段也派（用户 11-28 晚「点加入战斗就进入地图里面等着吧 等倒计时结束就开战」：真人在基地等倒计时，电脑车原来开战那一刻才冒出来）——
    --   准备阶段派出来的原地待命（think 里刹停、不找目标、不开火），倒计时完一起出发
    if not R or (R.phase ~= "battle" and R.phase ~= "prep") or G.aiVehOff then
      spawnedN.atk, spawnedN.def = 0, 0   -- 新一局重新算
      for i = #list, 1, -1 do
        if list[i].alive then remove(list[i]) end
        table.remove(list, i)
      end
      return
    end
    for i = #list, 1, -1 do
      local e = list[i]
      if not e.alive or not e.ai then
        if not e.alive and e.ai and e.ai.crew then e.ai.crew.d += 1 end   -- 被打掉了（撤回去收走的 remove 先把 e.ai 清了，不算阵亡）
        table.remove(list, i)
        nextAt[e.team] = math.max(nextAt[e.team], now() + REDO)
      else
        G.try("AI 车", think, e, step)
      end
    end
    spawnT -= step
    -- 准备阶段：前 4 秒先让匹配进来的真人在出车位上坐进车（WtMatch matchFound），再派电脑车
    if R.phase == "prep" and now() - (R.t0 or 0) < 4 then spawnT = math.max(spawnT, 0.5) end
    if spawnT <= 0 then
      spawnT = (R.phase == "prep" or (R.battleAt and (now() - R.battleAt) < 40)) and 1 or 3
      for _, team in ipairs({ "atk", "def" }) do
        local n = 0
        for _, e in ipairs(list) do if e.team == team then n += 1 end end
        if n < maxFor(team) and now() >= nextAt[team] and spawnedN[team] < LIVES * math.max(1, maxFor(team)) then
          local ok, e = G.try("派 AI 车", spawn, team)
          if ok and e then spawnedN[team] += 1 end
          -- 一辆一辆来；没派成（车位满、没地方）过一会儿再试。开战头 40 秒（匹配补的人机一起出发，同战雷）两秒一辆，车位空出来就派
          local early = R.phase == "prep" or (R.battleAt and (now() - R.battleAt) < 40)
          nextAt[team] = now() + ((ok and e) and (early and 1 or 8) or (early and 2 or 15))
        end
      end
    end
  end)

  -- 电脑车组的战绩：打掉敌方的车 / 飞机记击毁（vk / ak）、得分；车里坐着真人的那一下，真人阵亡时 Round.lua 记击杀（k），这里不重复记
  G.on("entDied", function(e, src)
    local c = src and src.bot
    if not (c and c.ai) or not e or e.team == c.team or e.cat == "inf" or e.cat == "fort" or e.noScore then return end
    if e.cat == "air" then c.ak += 1 else c.vk += 1 end
    c.s += (Config.Score and Config.Score.vehicleKill) or 0
    if not e.driver then c.k += 1 c.s += (Config.Score and Config.Score.kill) or 0 end
  end)
  -- 占点：据点归到哪一队，那一队在圈里（1.4 倍半径）的电脑车组都记一次
  G.on("captured", function(s)
    local p = nil
    for _, q in ipairs(Map.POINTS) do if q.id == s.id then p = q end end
    if not p or (s.owner ~= "atk" and s.owner ~= "def") then return end
    local r = (Map.POINT_R or 80) * 1.4
    for _, e in ipairs(list) do
      local c = e.alive and e.ai and e.ai.crew
      if c and e.team == s.owner then
        local q = e.root.CFrame.Position
        if (q.X - p.x) ^ 2 + (q.Z - p.z) ^ 2 < r * r then
          c.c += 1
          c.s += (Config.Score and Config.Score.capture) or 0
        end
      end
    end
  end)
end

return AIVeh

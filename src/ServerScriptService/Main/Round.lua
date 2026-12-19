--!optimize 2
-- Roblox全面大战场——回合：分队、部署（装备栏 + 出生点）、出生与复活、据点的占领、阶段与兵力、胜负、得分、结算
--   一局：准备（Config.Round.prep 秒；阵营进服时自己选，真人多的一边进不去）→ 战斗 → 结算 → 开下一局（不打乱分队，各自留在选的阵营）
--   分阶段突破（Config.Stages）：同时只能占当前阶段的据点（抢滩 A → 港口 C + 机场 D → 指挥部 E；灯塔岛 B 是第二阶段起开放的侧翼），
--     打下这一阶段的全部据点就进下一阶段（补兵力、重新计时，出生点跟着往前）；攻方有兵力（每阵亡一个扣 1，Config.Tickets）
--   胜负：打下最后一个阶段 → 攻方赢；兵力扣光、或者这一阶段时间到 → 守方赢（有据点正在被占：加时到占领中断或成功，最多 90 秒）
--   据点被攻方拿下后锁定，守方夺不回去
local Players = game:GetService("Players")
local Teams = game:GetService("Teams")

local Round = {}

function Round.init(G)
  local Config, Map = G.Config, G.Map
  local V = Vector3.new
  local RC, CC = Config.Round, Config.Capture

  -- 两支队（Roblox 自带的队伍：聊天里名字带颜色、头顶名字只给队友看）
  local TEAM = {}
  for _, id in ipairs({ "atk", "def" }) do
    local t = Teams:FindFirstChild(id) or Instance.new("Team")
    t.Name = (id == "atk") and "Attackers" or "Defenders"
    t.TeamColor = BrickColor.new(Config.Teams[id].brick)
    t.AutoAssignable = false
    t:SetAttribute("Side", id)
    t.Parent = Teams
    TEAM[id] = t
  end
  G.TEAM = TEAM

  local R = { phase = "boot", t0 = 0, endsAt = 0, over = nil, winner = nil, n = 0, stage = 1, tickets = 0, ticketsMax = 0 }
  G.round = R
  local points = {}   -- [id] = { id, x, z, y, owner, prog, locked, atk, def, pressed }
  G.points = points
  local now = os.clock

  -- 阶段：每个据点属于第几阶段、是不是侧翼（没写进 Config.Stages 的据点一直开着）
  --   开服时地图还没定（等大家投票），Map / Config.Stages 还是岛的：定了图以后开局前 buildMapTables() 按那张图重算（就地改，G.stageOf 这些引用不变）
  local STAGES = Config.Stages or { { id = "all", points = { "A", "B", "C", "D", "E" }, time = RC.battle } }
  local stageOf, flankOf = {}, {}
  local function buildStages()
    STAGES = Config.Stages or { { id = "all", points = { "A", "B", "C", "D", "E" }, time = RC.battle } }
    table.clear(stageOf)
    table.clear(flankOf)
    for i, st in ipairs(STAGES) do
      for _, id in ipairs(st.points) do stageOf[id] = i end
      for _, id in ipairs(st.flank or {}) do
        if not stageOf[id] then stageOf[id], flankOf[id] = i, true end
      end
    end
    G.STAGES = STAGES
  end
  buildStages()
  G.stageOf, G.flankOf, G.STAGES = stageOf, flankOf, STAGES
  -- 现在能不能占：当前阶段的、开放了的侧翼，还没被拿下
  --   用户（交战区）：同一时间只开一个交战区——没排进阶段的据点（灯塔岛 B）一直不开放
  -- 征服模式（原来给「沙漠风暴」用，用户 11-24 把那张图删了，现在没有图用；留着规则以后别的图要用）：据点开局中立、两边都能占、一直都开着；两边都有兵力，据点少的一边慢慢掉兵力（MapDesert.lua 的 M.desert）
  -- 每局换任务（用户 11-25「全部都做」⑱：战雷每局换地图 / 换任务）：沙海上三种轮着来——
  --   break 突破（原来那套：A～E 一个阶段一个阶段打）、dom 统治（中间三个据点 B / C / D，开局中立，两边抢，据点多的那边按差几个扣对面兵力）、
  --   conq 征服（只有镇子 C 一个点）；统治、征服用下面征服模式那套规则（两边都有兵力、阵亡扣自己的）。
  --   只在战雷式纯载具对战（WtMatch.lua G.wtGroundOnly）里换；PvE、测试照旧突破。workspace 属性 WtMission 给客户端
  local MISSIONS = { "break", "dom", "conq" }
  local MISSION_PTS = { dom = { B = true, C = true, D = true }, conq = { C = true } }
  R.mission = "break"
  local function missionOff(id)
    if Map.CONQUEST then return false end   -- 赤桥雪谷：图上的三个点都是统治的点（上面那张表是按阿哈加尔的 A～E 写的）
    local set = MISSION_PTS[R.mission]
    return set ~= nil and not set[id]
  end
  -- Map.CONQUEST（12-19《赤桥雪谷》：codex 的图就是三个点 A / B / C、两边对称）：这张图一直是统治——开局中立、两边都能占、据点少的一边掉兵力
  local function conquest() return Map.desert == true or Map.CONQUEST == true or MISSION_PTS[R.mission] ~= nil end
  G.conquest = conquest
  G.wtMission = function() return R.mission end
  local function isActive(s)
    if conquest() then return s ~= nil and not s.off end   -- 统治 / 征服（⑱）：这一局不用的据点不算
    if not s or s.locked then return false end
    local k = stageOf[s.id]
    if not k then return false end
    if flankOf[s.id] then return R.stage >= k end
    return k == R.stage
  end
  function G.pointActive(id) return isActive(points[id]) end
  -- 当前阶段要打的据点（Map.POINTS 那一项；withFlank 连侧翼）
  local function objectives(withFlank)
    local out = {}
    for _, p in ipairs(Map.POINTS) do
      local s = points[p.id]
      if isActive(s) and (withFlank or not flankOf[p.id]) then table.insert(out, p) end
    end
    return out
  end
  G.objectives = objectives
  -- 用户（交战区）：出生点跟着战线走——攻方在离目标 Config.StageOff 格（200～300）的攻击出发阵地出生，守方在目标后面
  --   Config.RallyBack 格（150～250）的集结点出生；每处算几个备选位置，对方在附近就换下一个（不出生在敌人脸上）
  local rally = {}   -- [据点] = { {x, z}, … }（在攻方来向的反方向，下面和出发阵地一起算）
  G.rallyOf = function(id) return rally[id] and rally[id][1] end
  local FD = require(game:GetService("ReplicatedStorage"):WaitForChild("FortDefs"))
  local bunkers = {}
  local function buildBunkers()
    table.clear(bunkers)
    for _, f in ipairs(FD.layout(Map)) do
      if f.kind == "bunker" then
        local d = FD.D.bunker
        local pos, lv = f.cf.Position, f.cf.LookVector   -- −Z 朝前
        table.insert(bunkers, { x = pos.X, y = pos.Y + d.turret.pivot.Y, z = pos.Z, fx = lv.X, fz = lv.Z, r = d.sight, cosArc = math.cos(math.rad(d.turret.arc + 12)) })
      end
    end
  end
  local function covered(x, z)
    local y = Map.ground(x, z) + 3
    for _, b in ipairs(bunkers) do
      local dx, dz = x - b.x, z - b.z
      local d = math.sqrt(dx * dx + dz * dz)
      if d < b.r + 40 and d > 1 then
        local fl = math.max(1e-3, math.sqrt(b.fx * b.fx + b.fz * b.fz))
        if (dx * b.fx + dz * b.fz) / (d * fl) > b.cosArc and Map.lineClear(V(b.x, b.y, b.z), V(x, y, z), 12) then return true end
      end
    end
    return false
  end
  local staging = {}   -- [据点] = { {x, z}, … }（好的在前；都在机枪碉堡射界里时才用射界里的）
  local OFF = Config.StageOff or 260
  local BACK = Config.RallyBack or 200
  local function buildStaging()
    table.clear(staging)
    table.clear(rally)
    for _, p in ipairs(Map.POINTS) do
      local k = stageOf[p.id]
      if k and not flankOf[p.id] then
        -- 攻方来的方向：同一块陆地上前面阶段的据点；没有就是最近的登陆点；再没有就是南边（攻方从南边的海上来）
        local fx, fz, fd = nil, nil, math.huge
        for _, q in ipairs(Map.POINTS) do
          if stageOf[q.id] and stageOf[q.id] < k and not flankOf[q.id] and q.land == p.land then
            local d = math.sqrt((q.x - p.x) ^ 2 + (q.z - p.z) ^ 2)
            if d < fd then fx, fz, fd = q.x, q.z, d end
          end
        end
        if not fx then
          for _, b in ipairs(Map.LANDINGS) do
            if (b.isle or "main") == p.land then
              local d = math.sqrt((b.cx - p.x) ^ 2 + (b.z - p.z) ^ 2)
              if d < fd then fx, fz, fd = b.cx, b.z, d end
            end
          end
        end
        local ux, uz = 0, 1
        if fx and fd > 1 then ux, uz = (fx - p.x) / fd, (fz - p.z) / fd end
        local good, bad = {}, {}
        for _, ang in ipairs({ 0, 25, -25, 50, -50, 75, -75, 100, -100 }) do
          local a = math.rad(ang)
          local dx, dz = ux * math.cos(a) - uz * math.sin(a), ux * math.sin(a) + uz * math.cos(a)
          for _, r in ipairs({ OFF, OFF - 40, OFF + 30, 210, 290 }) do
            local x, z = p.x + dx * r, p.z + dz * r
            if Map.isLand(x, z) and Map.landOf(x, z) == p.land and Map.slope(x, z) < 0.9 and not (Map.inHarbor and Map.inHarbor(x, z, 70)) then   -- 港口码头的坑里不行
              table.insert(covered(x, z) and bad or good, { x = x, z = z })
              break
            end
          end
        end
        for _, c in ipairs(bad) do table.insert(good, c) end
        staging[p.id] = (#good > 0) and good or nil
        -- 守方集结点：反方向（据点后面）150～250 格
        local rs = {}
        for _, ang in ipairs({ 0, 30, -30, 60, -60, 90, -90 }) do
          local a = math.rad(ang)
          local dx, dz = -(ux * math.cos(a) - uz * math.sin(a)), -(ux * math.sin(a) + uz * math.cos(a))
          for _, r in ipairs({ BACK, BACK - 30, BACK + 40, 160, 240 }) do
            local x, z = p.x + dx * r, p.z + dz * r
            if Map.isLand(x, z) and Map.landOf(x, z) == p.land and Map.slope(x, z) < 0.9 then
              table.insert(rs, { x = x, z = z })
              break
            end
          end
        end
        rally[p.id] = (#rs > 0) and rs or { { x = p.x, z = p.z - 120 } }
      else
        rally[p.id] = { { x = p.x, z = p.z - 120 } }
      end
    end
  end
  -- 按现在这张图算：阶段表、碉堡射界、攻方出发阵地、守方集结点（原来只在开服时按岛算一次——沙海的 A 出发阵地落在岛的坐标上，跑到了据点北边敌人那一侧）
  local tablesFor = nil
  local function buildMapTables()
    tablesFor = Map.id
    buildStages()
    buildBunkers()
    buildStaging()
  end
  buildMapTables()
  G.mapTablesFor = function() return tablesFor end   -- 测试用
  G.stagingCovered = covered
  G.stagingOf = function(id) return staging[id] and staging[id][1] end

  ---------------------------------------------------------------- 队伍人数、分队

  local function teamCount(team, realOnly)
    local n = 0
    for _, P in pairs(G.P) do if P.team == team then n += 1 end end
    if not realOnly and G.botCount then n += G.botCount(team) end
    return n
  end
  G.teamCount = teamCount

  local function setTeam(P, team)
    P.team = team
    P.pl.Team = TEAM[team]
    P.pl.Neutral = false
    P.pl:SetAttribute("Side", team)   -- 客户端认敌我用（锁定、血条）
  end
  G.setTeamOf = setTeam   -- PvE（Pve.lua）：真人都换到攻方

  -- 新来的人先放到真人少的一方（临时的），进服先看选阵营界面：自己选解放军（攻）还是美军（守）
  local function pickTeam()
    local a, d = teamCount("atk", true), teamCount("def", true)
    if a < d then return "atk" elseif d < a then return "def" end
    return (math.random() < 0.5) and "atk" or "def"
  end

  -- 能不能进这一队：不算自己，这一队的真人不比另一队多（人多的一边「人数已满」）
  local function canJoin(P, team)
    if team ~= "atk" and team ~= "def" then return false end
    local other = (team == "atk") and "def" or "atk"
    local a, b = teamCount(team, true), teamCount(other, true)
    if P.team == team then a -= 1 elseif P.team == other then b -= 1 end
    return a <= b
  end
  G.canJoin = canJoin
  -- 选阵营（解放军 = 攻、美军 = 守）：没出生的时候才能选 / 换；开新一局不再打乱，各自留在自己选的阵营
  function G.ACT.pickTeam(P, team)
    if P.alive or not canJoin(P, team) then
      if not P.alive and (team == "atk" or team == "def") and P.team ~= team then G.msg(P.pl, "bad", "ui.teamFull") end
      if P.team == team then P.picked = true G.pushOne(P) end
      return
    end
    setTeam(P, team)
    P.picked = true
    G.pushAll()
  end

  ---------------------------------------------------------------- 出生点

  -- (x, z) 附近 r 格内有没有 team 一方的人（玩家、机器人、地面载具）：集结点、出发阵地有敌人就不能出生，免得出生就被打
  local function hotFor(team, x, z, r)
    local r2 = r * r
    for _, Q in pairs(G.P) do
      if Q.team == team and Q.alive and Q.char then
        local hrp = Q.char:FindFirstChild("HumanoidRootPart")
        if hrp and (hrp.Position.X - x) ^ 2 + (hrp.Position.Z - z) ^ 2 < r2 then return true end
      end
    end
    if G.countAt then
      local a, d = G.countAt(x, z, Map.ground(x, z), r)
      if ((team == "atk") and a or d) > 0 then return true end
    end
    return false
  end
  -- 集结点现在能用的那一个（攻方 120 格以内没人）
  local function rallyFree(id)
    for _, c in ipairs(rally[id] or {}) do
      if not hotFor("atk", c.x, c.z, 120) then return c end
    end
    return nil
  end
  -- 第一波：准备阶段和开战后 Config.FirstWave 秒（第一阶段）能坐登陆艇抢滩；之后只能在攻击出发阵地出生
  local function firstWave()
    if R.phase == "prep" then return true end
    if Map.LANDONLY then return false end   -- 沙漠图没有登陆艇：一开战就在攻击出发阵地出生
    return R.phase == "battle" and R.stage == 1 and now() - (R.battleAt or 0) < (Config.FirstWave or 45)
  end
  G.firstWave = firstWave
  -- 攻击出发阵地现在能不能用（AI 车出生也看这个）：开战了、过了第一波、据点是当前阶段的目标；守方 150 格以内没人的那一个
  local function stagingOk(id)
    local list = staging[id]
    if not list or R.phase ~= "battle" or flankOf[id] or not isActive(points[id]) or firstWave() then return nil end
    for _, c in ipairs(list) do
      if not hotFor("def", c.x, c.z, 150) then return c end
    end
    return nil
  end
  G.stagingOk = stagingOk

  -- 推荐的出生点（部署界面默认选中、快速加入去的）：离当前要打 / 要守的据点最近的——攻方是登陆点、拿下的据点；守方是据点本身（没被压着）、集结点
  local function recommend(team, list)
    local objs = objectives(false)
    local best, bd = nil, math.huge
    for _, s in ipairs(list) do
      local kindOk = (team == "atk" and (s.kind == "beach" or s.kind == "staging")) or (team == "def" and (s.kind == "point" or s.kind == "rally"))
      if s.ok and s.x and kindOk then
        for _, o in ipairs(objs) do
          local d = math.sqrt((s.x - o.x) ^ 2 + (s.z - o.z) ^ 2)
          if s.kind == "point" and team == "def" then   -- 守方：当前阶段的据点没被压着就去据点（后方的据点不推荐）
            d = (G.pointActive(s.point) and (d - 200)) or math.huge
          elseif s.kind == "staging" then   -- 攻方：出发阵地直接在前线（登陆点还要坐艇）
            d -= 250
          end
          if d < bd then best, bd = s, d end
        end
      end
    end
    if not best then
      for _, s in ipairs(list) do
        if s.ok and ((team == "atk" and (s.kind == "barge" or s.kind == "redbase")) or (team == "def" and s.kind == "camp")) then best = s end
      end
    end
    if best then best.rec = true end
  end

  -- 出生点：{ id, kind, x, z, ok, rec }；每队能选哪些、现在能不能用、推荐哪个（离当前目标最近的）
  --   攻方的登陆点只列当前目标所在的那块陆地上的；守方的集结点只给当前阶段的据点。自己手里的据点都能出生（守方的机场 D 是飞机基地）
  local function spawnList(team, P)
    if conquest() then   -- 征服：自己的基地（营地；车场、机场、直升机坪的召唤位在基地里）+ 本队占着的据点（没被压着才行）
      local out = {}
      local B = Map.BASES and Map.BASES[team]
      if B then table.insert(out, { id = "base", kind = "base", x = B.camp.x, z = B.camp.z, ok = true }) end
      -- 12-19：出飞机 / 直升机要的出生点（Tech.lua deployVeh 按 "baseAir" 出人，再挪到召唤位）——原来统治 / 征服的单子里没有这一项，
      --   飞机在这两种任务里一出就是「出生点不可用」
      if B and B.airSpawn then table.insert(out, { id = "baseAir", kind = "base", x = B.airSpawn.x, z = B.airSpawn.z, ok = true }) end
      local best, bd = nil, math.huge
      for _, p in ipairs(Map.POINTS) do
        local s = points[p.id]
        if s and s.owner == team then
          local sp = { id = "point." .. p.id, kind = "point", point = p.id, x = p.x, z = p.z, ok = not s.pressed }
          table.insert(out, sp)
          -- 推荐：离中线最近（最靠前）的自己的据点
          local d = math.abs(p.x)
          if sp.ok and d < bd then best, bd = sp, d end
        end
      end
      if best then best.rec = true elseif out[1] then out[1].rec = true end
      if G.squadSpawns then for _, s in ipairs(G.squadSpawns(team, P)) do table.insert(out, s) end end   -- 小队队友身边（Squads.lua）
      return out
    end
    -- 用户（交战区）：区外不能出生——步兵只能在当前交战区出生（攻方：第一波的登陆艇、攻击出发阵地、空降；守方：据点本身、后方集结点）；
    --   舰艇、航母、登陆平台、机场、营地是开载具 / 飞机的地方，照旧能去（攻方拿下的据点、守方后方别的据点不能再出生）
    -- 沙海（用户 11-24：「固定两边都在双方各自固定位置出生」）：只在自己主基地出生——营区的出生广场（步兵、车场、直升机）、
    --   机场滑行道边（开飞机的）；不再有攻击出发阵地、集结点、据点、伞降、小队队友身边
    if Map.BASES and Map.BASES[team] then
      local B = Map.BASES[team]
      return {
        { id = "base", kind = (team == "atk") and "redbase" or "camp", x = B.spawn.x, z = B.spawn.z, ok = true, rec = true },
        { id = "baseAir", kind = (team == "atk") and "af2" or "af3", x = B.airSpawn.x, z = B.airSpawn.z, ok = true },
      }
    end
    local out = {}
    local objs = objectives(false)
    if team == "atk" and Map.LANDONLY then   -- 沙漠图：南边的前进基地（地面载具、直升机）、前进机场（飞机）
      table.insert(out, { id = "redbase", kind = "redbase", x = Map.REDBASE.x, z = Map.REDBASE.z, ok = true })
      table.insert(out, { id = "af2", kind = "af2", x = Map.AFIELD2.x, z = Map.AFIELD2.z, ok = true })
    elseif team == "atk" then
      table.insert(out, { id = "fleet", kind = "fleet", ok = true })   -- 两栖攻击舰甲板（直升机生成点）
      table.insert(out, { id = "cv", kind = "cv", ok = true })   -- 航母甲板（舰载机生成点）
      table.insert(out, { id = "barge", kind = "barge", ok = true })   -- 登陆平台（地面载具生成点）
      table.insert(out, { id = "af2", kind = "af2", x = Map.AFIELD2.x, z = Map.AFIELD2.z, ok = true })   -- 攻方机场岛（陆基飞机生成点）
    end
    if team == "atk" then
      if firstWave() then   -- 第一波：坐登陆艇抢滩（准备阶段上艇，开战一起冲）
        local lands = {}
        for _, p in ipairs(objs) do lands[p.land] = true end
        for _, b in ipairs(Map.LANDINGS) do
          if lands[b.isle or "main"] then table.insert(out, { id = "beach." .. b.id, kind = "beach", beach = b.id, x = b.cx, z = b.z, ok = true }) end
        end
      end
      for _, p in ipairs(objs) do   -- 攻击出发阵地：离目标 200～300 格
        local list = staging[p.id]
        if list then
          local c = stagingOk(p.id)
          local sp = c or list[1]
          table.insert(out, { id = "stage." .. p.id, kind = "staging", point = p.id, x = sp.x, z = sp.z, ok = c ~= nil })
        end
      end
      table.insert(out, { id = "para", kind = "para", ok = R.phase == "battle" and now() >= ((P and P.paraCd) or 0) })
    else
      table.insert(out, { id = "camp", kind = "camp", x = Map.CAMP.x, z = Map.CAMP.z, ok = true })   -- 后方营地（地面载具、直升机）
      local D = points.D
      if Map.AIRFIELD and D and D.owner == "def" then   -- 守方机场（战斗机）：机场 D 还在手里
        table.insert(out, { id = "afield", kind = "afield", x = Map.AIRFIELD.x, z = Map.AIRFIELD.z, ok = true })
      end
      for _, p in ipairs(objs) do
        local s = points[p.id]
        if s and s.owner == "def" then
          table.insert(out, { id = "point." .. p.id, kind = "point", point = p.id, x = p.x, z = p.z, ok = not s.pressed })
          local c = rallyFree(p.id)
          local rp = c or rally[p.id][1]
          table.insert(out, { id = "rally." .. p.id, kind = "rally", point = p.id, x = rp.x, z = rp.z, ok = c ~= nil })
        end
      end
    end
    recommend(team, out)
    if G.squadSpawns then for _, s in ipairs(G.squadSpawns(team, P)) do table.insert(out, s) end end   -- 小队队友身边（Squads.lua）
    return out
  end
  G.spawnList = spawnList

  -- 在 (x, z) 附近找一块能站人的地（陆地、不太陡），避开别人
  local function standAt(x, z, spread)
    for _ = 1, 12 do
      local a, r = math.random() * math.pi * 2, math.random() * (spread or 12)
      local px, pz = x + math.cos(a) * r, z + math.sin(a) * r
      if Map.isLand(px, pz) and Map.slope(px, pz) < 0.9 and (not G.spotClear or G.spotClear(px, pz, 1.5, 1.5, 5)) then return V(px, Map.ground(px, pz) + 3.5, pz) end
    end
    return V(x, Map.ground(x, z) + 3.5, z)
  end
  G.standAt = standAt

  -- 主基地的固定出生位（Map.BASES 的 spawns / airSpawns）：从随便一个开始挑第一个没人站着的
  local function fixedSpot(list)
    local n = #list
    local start = math.random(n)
    for k = 0, n - 1 do
      local s = list[(start + k - 1) % n + 1]
      if not G.spotClear or G.spotClear(s.x, s.z, 1.5, 1.5, 5) then return s end
    end
    return list[start]
  end
  local function spawnCF(P, sp)
    local face = (P.team == "atk") and V(0, 0, -1) or V(0, 0, 1)   -- 攻方朝北（岛），守方朝南（海）
    local HB = Map.BASES and Map.BASES[P.team]
    if HB and (sp.id == "base" or sp.id == "baseAir") then   -- 沙海：自己主基地的固定出生位；广场上朝战场，机场边朝跑道
      local s = fixedSpot(sp.id == "base" and HB.spawns or HB.airSpawns)
      local p = V(s.x, Map.ground(s.x, s.z) + 3.5, s.z)
      if HB.fx then   -- 东西向的图（赤桥雪谷）：基地朝战场的方向是个向量
        local k = (sp.id == "base") and 1 or -1
        return CFrame.lookAt(p, p + V(HB.fx * k, 0, HB.fz * k))
      end
      return CFrame.lookAt(p, p + V(0, 0, (sp.id == "base") and HB.face or -HB.face))
    end
    if sp.kind == "fleet" then
      local d = G.decks and G.decks[2] or (G.decks and G.decks[1])
      if d then
        local off = V((math.random() - 0.5) * d.W * 0.6, 3, (math.random() - 0.5) * d.L * 0.5)
        return CFrame.lookAt(d.cf.Position + off, d.cf.Position + off + face)
      end
      local f = Map.FLEET[2] or Map.FLEET[1]
      if f then return CFrame.new(f.x, 40, f.z) end
      local B = Map.BASES and Map.BASES[P.team]   -- 没有舰队的地图（沙漠）：回自己基地
      if B then
        local c = B.camp or B
        local p = standAt(c.x, c.z, 45)
        return CFrame.lookAt(p, p + V(B.face or 1, 0, 0))
      end
      return CFrame.new(0, 60, 0)
    elseif sp.kind == "cv" then   -- 航母（福建舰）：舰岛左边、着舰区右边红线以外，面朝舰尾的停机位；别站在弹射器、着舰区上
      for _, d in ipairs(G.decks or {}) do
        if d.kind == "carrier" then
          local p = (d.cf * CFrame.new(24 + (math.random() - 0.5) * 6, 2, 92 + (math.random() - 0.5) * 20)).Position
          return CFrame.lookAt(p, p + V(0, 0, 1))
        end
      end
    elseif sp.kind == "barge" then   -- 登陆平台中间
      local B = Map.BARGE
      local p = V(B.x + (math.random() - 0.5) * B.W * 0.5, B.top + 3, B.z + (math.random() - 0.5) * B.L * 0.6)
      return CFrame.lookAt(p, p + face)
    elseif sp.kind == "redbase" then   -- 沙漠图的前进基地：车场北边（面朝北，朝着战线）
      local B = Map.REDBASE
      local p = standAt(B.x + (math.random() - 0.5) * 160, B.z - 150, 20)
      return CFrame.lookAt(p, p + V(0, 0, -1))
    elseif sp.kind == "af2" then   -- 攻方机场岛：停机坪北面
      local A = Map.AFIELD2
      local p = standAt(A.x + (math.random() - 0.5) * 120, A.z - A.wid / 2 - 120, 10)
      return CFrame.lookAt(p, p + V(0, 0, 1))
    elseif sp.kind == "afield" then   -- 守方机场：跑道北边
      local A = Map.AIRFIELD
      local p = standAt(A.x + (math.random() - 0.5) * 120, A.z - A.wid / 2 - 60, 10)
      return CFrame.lookAt(p, p + V(0, 0, 1))
    elseif sp.kind == "point" then
      local p = standAt(sp.x, sp.z, 30)
      if conquest() then face = V(-math.sign(sp.x ~= 0 and sp.x or (P.team == "atk" and -1 or 1)), 0, 0) end   -- 征服：朝中线
      return CFrame.lookAt(p, p + face)
    elseif sp.kind == "camp" then
      local p = standAt(sp.x, sp.z, 40)
      return CFrame.lookAt(p, p + face)
    elseif sp.kind == "base" then   -- 征服：自己基地的营地，面朝战场（中线）
      local B = Map.BASES and Map.BASES[P.team]
      local p = standAt(sp.x, sp.z, 45)
      if B and B.fx then return CFrame.lookAt(p, p + V(B.fx, 0, B.fz)) end
      return CFrame.lookAt(p, p + V(B and B.face or 1, 0, 0))
    elseif sp.kind == "rally" or sp.kind == "staging" then   -- 守方前线集结点、攻方攻击出发阵地：面朝据点
      local p = standAt(sp.x, sp.z, 25)
      local pt = nil
      for _, q in ipairs(Map.POINTS) do if q.id == sp.point then pt = q end end
      local look = pt and V(pt.x - p.X, 0, pt.z - p.Z) or face
      return CFrame.lookAt(p, p + ((look.Magnitude > 1) and look.Unit or face))
    elseif sp.kind == "beach" then   -- 没有登陆艇模块时直接站在滩上
      local p = standAt(sp.x, sp.z - 40, 40)
      return CFrame.lookAt(p, p + face)
    elseif sp.kind == "squad" then   -- 小队队友身后（Squads.lua）；刚好不行了（挨打了、上车了）就在他最后报的位置附近
      local cf = G.squadSpawnCF and G.squadSpawnCF(P, sp)
      if cf then return cf end
      if sp.x then
        local p = standAt(sp.x, sp.z, 8)
        return CFrame.lookAt(p, p + face)
      end
    end
    return CFrame.new(0, 60, 0)
  end
  G.spawnCFOf = spawnCF   -- 测试用（ia_carrier：航母出生点）

  ---------------------------------------------------------------- 角色

  -- 角色的样子：两队不同色的迷彩上衣、队伍色臂章；名字只给队友看
  local UNIFORM = { atk = { Color3.fromRGB(150, 128, 92), Color3.fromRGB(110, 96, 70) }, def = { Color3.fromRGB(84, 104, 70), Color3.fromRGB(64, 78, 54) } }
  local function dress(P, char)
    local bc = char:FindFirstChildOfClass("BodyColors") or Instance.new("BodyColors")
    local U = UNIFORM[P.team]
    bc.TorsoColor3 = U[1]
    bc.LeftArmColor3, bc.RightArmColor3 = U[1], U[1]
    bc.LeftLegColor3, bc.RightLegColor3 = U[2], U[2]
    bc.Parent = char
    for _, c in ipairs(char:GetChildren()) do
      if c:IsA("Shirt") or c:IsA("Pants") or c:IsA("ShirtGraphic") then c:Destroy() end
    end
    local arm = char:FindFirstChild("RightUpperArm") or char:FindFirstChild("Right Arm")
    if arm then
      local band = Instance.new("Part")
      band.Name = "Armband"
      band.Size = V(1.05, 0.35, 1.05)
      band.Color = Config.Teams[P.team].color
      band.Material = Enum.Material.Neon
      band.CanCollide, band.CanQuery, band.CanTouch, band.Massless = false, false, false, true
      band.CFrame = arm.CFrame * CFrame.new(0, 0.3, 0)
      local w = Instance.new("WeldConstraint")
      w.Part0, w.Part1 = arm, band
      w.Parent = band
      band.Parent = char
    end
    local hum = char:FindFirstChildOfClass("Humanoid")
    if hum then
      hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.Viewer
      hum.NameOcclusion = Enum.NameOcclusion.EnemyOcclusion
      hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.DisplayWhenDamaged
    end
    G.try("头盔夜视仪", G.helmetGear, P, char)
  end

  -- 夜战装具：头盔（两队不同色）、头盔前面的夜视仪支架和双筒夜视仪（不用时翻上去，开了翻下来，别人看得到）、
  --   头盔后面的红外频闪（平时看不见，队友开着夜视才看得见，Night.lua）
  local HELMET = { atk = Color3.fromRGB(96, 104, 72), def = Color3.fromRGB(146, 128, 96) }
  local NVG_UP, NVG_DOWN = CFrame.Angles(math.rad(-80), 0, 0), CFrame.Angles(0, 0, 0)
  function G.helmetGear(P, char)
    local head = char:FindFirstChild("Head")
    if not head then return end
    for _, a in ipairs(char:GetChildren()) do   -- 帽子类饰品摘掉（头发留着），戴头盔
      if a:IsA("Accessory") and a.AccessoryType == Enum.AccessoryType.Hat then a:Destroy() end
    end
    local hs = head.Size
    local k = math.max(hs.X, hs.Z) / 1.2   -- 按头的大小缩放（R15 头大约 1.2 格）
    local function piece(name, size, off, color, mat, shape)
      local p = Instance.new("Part")
      p.Name = name
      p.Size = size * k
      if shape then p.Shape = shape end
      p.Color = color
      p.Material = mat or Enum.Material.SmoothPlastic
      p.CanCollide, p.CanQuery, p.CanTouch, p.Massless, p.CastShadow = false, false, false, true, true
      p.CFrame = head.CFrame * off
      local w = Instance.new("WeldConstraint")
      w.Part0, w.Part1 = head, p
      w.Parent = p
      p.Parent = char
      return p
    end
    local col = HELMET[P.team] or HELMET.def
    local shell = piece("Helmet", Vector3.new(1.42, 0.86, 1.5), CFrame.new(0, 0.42 * k, 0.04 * k), col, Enum.Material.Fabric)
    local mesh = Instance.new("SpecialMesh")
    mesh.MeshType = Enum.MeshType.Sphere
    mesh.Parent = shell
    piece("HelmetRim", Vector3.new(1.46, 0.14, 1.54), CFrame.new(0, 0.08 * k, 0.04 * k), col:Lerp(Color3.new(0, 0, 0), 0.25), Enum.Material.Fabric)
    local mount = piece("NVGMount", Vector3.new(0.34, 0.26, 0.16), CFrame.new(0, 0.42 * k, -0.74 * k), Color3.fromRGB(34, 36, 38), Enum.Material.Metal)
    -- 夜视仪：支架上一个铰链，两个镜筒（翻上 / 翻下靠改焊接的 C0）
    local body = Instance.new("Part")
    body.Name = "NVG"
    body.Size = Vector3.new(0.62, 0.2, 0.22) * k
    body.Color, body.Material = Color3.fromRGB(28, 30, 32), Enum.Material.Metal
    body.CanCollide, body.CanQuery, body.CanTouch, body.Massless = false, false, false, true
    body.CFrame = mount.CFrame * CFrame.new(0, -0.16 * k, -0.14 * k)
    body.Parent = char
    local hinge = Instance.new("Weld")
    hinge.Name = "NVGHinge"
    hinge.Part0, hinge.Part1 = mount, body
    hinge.C1 = CFrame.new(0, 0.16 * k, 0.1 * k)   -- 铰链在镜筒上沿后面
    hinge.C0 = NVG_UP
    hinge.Parent = body
    for _, sx in ipairs({ -1, 1 }) do
      local tube = Instance.new("Part")
      tube.Name = "NVGTube"
      tube.Shape = Enum.PartType.Cylinder
      tube.Size = Vector3.new(0.42, 0.24, 0.24) * k
      tube.Color, tube.Material = Color3.fromRGB(22, 24, 26), Enum.Material.Metal
      tube.CanCollide, tube.CanQuery, tube.CanTouch, tube.Massless = false, false, false, true
      tube.CFrame = body.CFrame * CFrame.new(sx * 0.17 * k, -0.06 * k, -0.12 * k) * CFrame.Angles(0, math.pi / 2, 0)
      local w = Instance.new("WeldConstraint")
      w.Part0, w.Part1 = body, tube
      w.Parent = tube
      tube.Parent = char
      local lens = Instance.new("Part")   -- 物镜：一点暗绿的反光
      lens.Name = "NVGLens"
      lens.Shape = Enum.PartType.Cylinder
      lens.Size = Vector3.new(0.03, 0.2, 0.2) * k
      lens.Color, lens.Material = Color3.fromRGB(40, 70, 52), Enum.Material.Glass
      lens.CanCollide, lens.CanQuery, lens.CanTouch, lens.Massless = false, false, false, true
      lens.CFrame = tube.CFrame * CFrame.new(-0.215 * k, 0, 0)
      local w2 = Instance.new("WeldConstraint")
      w2.Part0, w2.Part1 = tube, lens
      w2.Parent = lens
      lens.Parent = char
    end
    local ir = piece("IRStrobe", Vector3.new(0.16, 0.16, 0.16), CFrame.new(0, 0.62 * k, 0.62 * k), Color3.fromRGB(255, 255, 255), Enum.Material.Neon)
    ir.Transparency = 1
    ir.CastShadow = false
    char:SetAttribute("NVG", false)
  end
  -- 开关夜视仪：别人看到镜筒翻下来 / 翻上去
  function G.ACT.nvg(P, on)
    local char = P.char
    local body = char and char:FindFirstChild("NVG")
    local hinge = body and body:FindFirstChild("NVGHinge")
    if not hinge then return end
    hinge.C0 = (on == true) and NVG_DOWN or NVG_UP
    char:SetAttribute("NVG", on == true)
  end
  -- 开着狙击镜 / 望远镜、朝哪看：别人的客户端在他镜片上画闪光（只记两个属性；同一状态 0.12 秒内不重复记）
  function G.ACT.scope(P, on, dir)
    local char = P.char
    if not char then return end
    local t = os.clock()
    if t - (P.scopeT or 0) < 0.12 and (on == true) == (char:GetAttribute("Scoped") == true) then return end
    P.scopeT = t
    char:SetAttribute("Scoped", on == true)
    if on == true and typeof(dir) == "Vector3" and dir.X == dir.X and dir.Magnitude > 0.5 and dir.Magnitude < 2 then
      char:SetAttribute("ScopeDir", dir.Unit)
    end
  end

  -- 记功：最后一个打伤的人算击杀，最近 15 秒里打掉 30 以上的算助攻；击杀信息发给所有人。
  --   倒地的那一下就记（Revive.lua 的 G.downPlayer 调）；没倒地直接死的在 onDied 里记。返回凶手那条伤害记录和名字（阵亡镜头用）
  local function creditDeath(P)
    local log, t = P.dmgLog or {}, now()
    local killer, assists = nil, {}
    for i = #log, 1, -1 do
      local e = log[i]
      if t - e.t < 15 then
        if not killer and (e.by or e.bot) then killer = e end
      end
    end
    local sum = {}
    for _, e in ipairs(log) do
      if t - e.t < 15 and e.by and e.by ~= (killer and killer.by) then sum[e.by] = (sum[e.by] or 0) + e.amt end
    end
    for by, amt in pairs(sum) do if amt >= 30 then table.insert(assists, by) end end
    P.dmgLog = {}
    local kname = killer and killer.name or nil
    if killer and killer.by and killer.by ~= P and killer.by.team ~= P.team then
      local K = killer.by
      if G.P[K.pl] == K then
        K.kills += 1
        G.addScore(K, Config.Score.kill)
        G.msg(K.pl, "kill", "ui.youKilled", P.pl.DisplayName)
        if killer.wid and G.gunXp then G.gunXp(K, killer.wid, (Config.GunMods and Config.GunMods.killXp) or 100) end
      end
    end
    for _, A in ipairs(assists) do
      if G.P[A.pl] == A and A.team ~= P.team then G.addScore(A, Config.Score.assist) end
    end
    if killer and killer.bot and killer.bot.team ~= P.team then   -- 机器人打死的
      killer.bot.k += 1
      killer.bot.s += Config.Score.kill
    end
    if kname then
      -- 战雷式（Config.Wt.noInfantry）：击杀栏写双方开的车——「玩家（车）击毁了 玩家（车）」，车名是科技树里的（Tech.lua 出击时记 P.treeCur）
      local vk = (Config.Wt or {}).noInfantry and P.treeCur or nil
      if vk and G.wtFeedOn and G.wtFeedOn() then
        -- 车被打掉那一下 WtMatch.lua 已经发了战雷式击杀栏（WtBattle：谁 [车] 击毁 / 殉爆 / 烧毁 谁 [车]，车名同样是科技树里的）：这里不再写一遍
      elseif vk then
        local K = killer and killer.by
        local kv = K and K.vehicle and K.vehicle.treeKey
        if kv then G.msgAll("feed", "ui.killedVeh", kname, { k = "tree." .. kv }, P.pl.DisplayName, { k = "tree." .. vk })
        else G.msgAll("feed", "ui.killedVeh2", kname, P.pl.DisplayName, { k = "tree." .. vk }) end
      else
        G.msgAll("feed", "ui.killed", kname, P.pl.DisplayName)
      end
    end
    return killer, kname
  end
  G.creditDeath = creditDeath

  local function onDied(P, char)
    if P.char ~= char then return end
    local down = P.downed   -- 倒地以后才死的（流血、放弃、补枪）：击杀在倒地时已经记过了
    P.downed = nil
    P.revT = nil
    P.alive = false
    P.deaths += 1
    P.deadAt = now()
    -- 倒着等过救援了：不用再等复活时间（等的那几秒已经在地上过了）
    P.canDeployAt = now() + ((down and (Config.Revive and Config.Revive.afterDown)) or Config.RespawnDelay)
    P.vehicle = nil
    G.emit("died", P)
    local killer, kname
    if down and down.credited then
      killer, kname = down.killer, down.kname
      P.dmgLog = {}
    else
      killer, kname = creditDeath(P)
    end
    G.msg(P.pl, "center", kname and "ui.killedBy" or "ui.died", kname)
    if killer and G.killcam then G.try("阵亡镜头", G.killcam, P, killer) end   -- 镜头转过去看凶手（Battle.lua）
    G.pushOne(P)
  end

  -- 带什么（P.kit）：部署时选的装备栏；老的兵种名（测试、机器人）换成那个兵种原来的武器
  local function kitFromRole(id)
    local r = Config.RoleById[id]
    return r and { weapons = table.clone(r.weapons), hp = r.hp, speed = r.speed, role = id } or nil
  end
  local LAUNCH_ROLE = { rpg = "at", manpads = "aa", mortar = "mortar" }
  local function kitFromLoadout(L, P)
    if type(L) ~= "table" then return nil end
    local list, pick = {}, {}
    for _, slot in ipairs(Config.Loadout) do
      local v = L[slot.id]
      if v == nil or v == "" or v == false then
        v = (not slot.none) and slot.opts[1] or nil
      elseif type(v) ~= "string" or not table.find(slot.opts, v) then
        return nil
      end
      if v and P and G.passOkFor and not G.passOkFor(P, v) then   -- R 币解锁的（战术平板）没买：这一格空着出去
        G.msg(P.pl, "bad", "pass.locked", { k = "weapon." .. v })
        v = (not slot.none) and slot.opts[1] or nil
      end
      pick[slot.id] = v
      if v then table.insert(list, v) end
    end
    local S = Config.Soldier
    -- 战况表上的标签：按主武器、发射器挑一个
    local role = (pick.primary == "sniper" and "sniper") or LAUNCH_ROLE[pick.launcher or ""] or "rifle"
    -- 走路速度：主武器上的配件越重越慢一点（改枪的「机动性」：弹鼓、长消音器、6 倍镜）
    local mob = (P and G.gunMob) and G.gunMob(P, pick.primary) or 1
    local pw = pick.primary and Config.Weapons[pick.primary]
    local heavy = pick.launcher ~= nil or (pw ~= nil and pw.heavy == true)   -- 带着发射器、机枪（用户 11-24 加的各兵种的枪）走慢一点
    return { weapons = list, hp = S.hp, speed = (heavy and S.heavy or S.speed) * mob, role = role, pick = pick }
  end
  function G.kitOf(P)
    if P.kit and P.kit.role == P.role then return P.kit end   -- 别处直接改了 P.role（测试换成观察员）就按那个兵种
    return kitFromRole(P.role) or kitFromRole("rifle")
  end

  local function onCharacter(P, char)
    P.char = char
    local hum = char:WaitForChild("Humanoid", 10)
    local hrp = char:WaitForChild("HumanoidRootPart", 10)
    if not hum or not hrp or G.P[P.pl] ~= P then return end
    local kit = G.kitOf(P)
    if G.gunApply then G.try("改枪", G.gunApply, P) end   -- 这一条命的武器表按装的配件算（Gunsmith.lua；改了配件下次出击生效）
    hum.MaxHealth = kit.hp
    hum.Health = kit.hp
    hum.WalkSpeed = kit.speed
    hum.BreakJointsOnDeath = false
    if G.persist then G.persist(char) end   -- 开了 streaming：别人那边全图都看得见这个人（队友标记、复活、小队）
    G.try("换衣服", dress, P, char)
    hum.Died:Connect(function() G.try("阵亡", onDied, P, char) end)
    char:SetAttribute("Team", P.team)
    char:SetAttribute("Role", P.role)
    if G.giveLoadout then G.try("发武器", G.giveLoadout, P) end
    local cf = P.spawnCF
    if cf then
      task.wait()
      if G.streamAround then G.streamAround(P.pl, cf.Position) end   -- 开了 streaming：出生点那一片先送到（远处的出生点、队友身边），落地不踩空
      if char.Parent then char:PivotTo(cf) end
    end
    P.alive = true
    P.spawnedAt = now()
    if P.after then
      local f = P.after
      P.after = nil
      G.try("出生后", f, P, char)
    end
    G.pushOne(P)
  end

  -- 部署：装备栏（{ primary, launcher, gadget, throw }；老的兵种名也认）和出生点
  -- after：生出来以后接着做的（只有服务器自己调的时候给：科技树出击 Tech.lua 用它把人塞进车里；客户端发过来的参数里不会有函数）
  function G.ACT.deploy(P, choice, spawnId, after)
    -- 匹配中只能试驾（Tech.lua 置 P.testDeploy）；试驾什么阶段都行（11-28：训练场开服就建，战场的图还没定、还没开局时主界面就能试驾）
    if R.phase ~= "battle" and R.phase ~= "prep" and not P.testDeploy then return end
    if P.alive or now() < (P.canDeployAt or 0) then return end
    -- 战雷式（Config.Wt.noInfantry）：不能当步兵出去，只能从机库的出击阵容里挑车（Tech.lua deployVeh 自己调这里、带 after）
    if (Config.Wt or {}).noInfantry and type(after) ~= "function" and not G.allowInfantry then
      G.msg(P.pl, "bad", "tree.useHangar")
      return
    end
    local kit = (type(choice) == "string") and kitFromRole(choice) or kitFromLoadout(choice, P)
    if not kit then return end
    -- 试驾（Tech.lua 置 P.testDeploy）：不受出生点开放、准备阶段、兵力的限制——用户 11-26「训练场目前没发试驾飞机了」：
    --   原来准备阶段守方机场（af3）不在 PREP_OK 里、有的任务里机场出生点不在单子上，试驾飞机全被「出生点不可用」拦下
    local test = P.testDeploy == true
    P.testDeploy = nil
    local testCF = test and P.testSpawnCF or nil   -- 试驾：人直接生在训练场（Tech.lua 给的位置；战场的出生点还没有也行）
    P.testSpawnCF = nil
    local sp = nil
    local list = testCF and {} or spawnList(P.team, P)
    for _, s in ipairs(list) do if s.id == spawnId then sp = s end end
    if test and not sp then sp = list[1] or (testCF and { id = "test", kind = "test", ok = true }) end
    if not sp or (not sp.ok and not test) then G.msg(P.pl, "bad", "ui.spawnBlocked") return end
    -- 准备阶段：后方、自己的据点和集结点；登陆艇也能上（艇在海上等着，开战一起冲滩）；不能先跳伞
    local PREP_OK = { fleet = true, cv = true, barge = true, af2 = true, camp = true, point = true, rally = true, beach = true, redbase = true, base = true }   -- redbase：沙海的前进基地；base：沙漠风暴两边的基地
    if R.phase == "prep" and not PREP_OK[sp.kind] and not test then G.msg(P.pl, "bad", "ui.spawnBlocked") return end
    if test then   -- 试驾不看兵力
    elseif P.team == "atk" and R.phase == "battle" and (R.tickets or 1) <= 0 then G.msg(P.pl, "bad", "ui.noTickets") return end   -- 兵力打光：攻方不能再出生
    if not test and conquest() and P.team == "def" and R.phase == "battle" and (R.ticketsDef or 1) <= 0 then G.msg(P.pl, "bad", "ui.noTickets") return end   -- 征服：守方也按兵力
    if not test then P.playedRound = R.n end
    P.lastChoice = choice   -- 快速部署照上次的装备
    P.role = kit.role
    P.kit = kit
    P.spawnId = spawnId
    P.spawnCF = testCF or spawnCF(P, sp)
    P.after = (type(after) == "function") and after or nil
    if sp.kind == "beach" and G.boardBoat then
      P.spawnCF, P.after = G.boardBoat(P, sp.beach)
    elseif sp.kind == "para" and G.paraDrop then
      P.spawnCF, P.after = G.paraDrop(P)
    end
    P.canDeployAt = now() + 2
    P.pl:LoadCharacter()
  end

  -- 选地图（主菜单「开始游戏」→ 选地图界面，MapPick.lua）：还没定地图就是投一票（init.server.lua 的 G.voteMap，能改票），大家都看到票数；
  --   定过了就记下他想要哪张（界面上是「加入」）
  function G.ACT.pickMap(P, id)
    if type(id) ~= "string" then return end
    P.wantMap = id
    -- 一张图一个服务器（Places.lua，用户 11-28）：这张图有自己的地点就传送过去（训练场服务器里点哪张都传：这里不打对战）；
    --   没有自己地点的图在训练场里点，传回起始服务器（那边投票）
    if G.teleport and G.placeFor and G.placeRole ~= id then
      if G.placeFor(id) and G.teleport(P, id, { map = id }) then return end
      if G.placeRole == "range" and G.placeFor("all") and G.teleport(P, "all", { map = id }) then return end
    end
    if not G.mapId and G.voteMap and G.voteMap(P.pl, id) then
      G.pushAll()
      return
    end
    -- 图已经定了、点的是另一张（用户 11-28 晚「然后目前没法切地图」：原来这一票什么也不做）：换过去——有自己地点的传送、
    --   没有的开个新服务器传过去，Studio 里提示重新开始（Places.lua G.switchMap）
    if G.mapId and id ~= G.mapId and G.switchMap then
      G.switchMap(P, id)
      return
    end
    G.pushOne(P)
  end

  -- 快速加入（主菜单的大按钮）/ 快速部署（部署界面）：没选阵营的按人数自动分；装备照上次出击的（没有就默认）；
  --   出生在推荐的出生点（离当前目标最近）——点一下就进战场（用户：没法快速进入战局）
  function G.ACT.quickJoin(P)
    if P.alive then return end
    if not P.picked then
      local team = P.team
      if not canJoin(P, team) then team = (team == "atk") and "def" or "atk" end
      if canJoin(P, team) then setTeam(P, team) end
      P.picked = true
    end
    local list = spawnList(P.team, P)
    local sp = nil
    for _, s in ipairs(list) do if s.rec then sp = s end end
    if not sp then
      for _, s in ipairs(list) do if s.ok and not sp then sp = s end end
    end
    if not sp then G.msg(P.pl, "bad", "ui.spawnBlocked") return end
    G.ACT.deploy(P, P.lastChoice or {}, sp.id)
    G.pushAll()
  end

  -- 重新部署（H 键）：换了阶段、新目标在几公里外时，回部署界面重新挑出生点（攻击出发阵地、集结点）——不算阵亡、不扣兵力、不用等。
  --   交火中（8 秒内挨过打）、在载具里不行（不能拿来躲子弹、扔车）
  function G.ACT.redeploy(P)
    if not P.alive or not P.char or R.phase ~= "battle" then return end
    if G.inVeh and G.inVeh(P) then G.msg(P.pl, "bad", "ui.redeployVeh") return end
    local last = P.dmgLog and P.dmgLog[#P.dmgLog]
    if last and now() - last.t < 8 then G.msg(P.pl, "bad", "ui.redeployHot") return end
    local char = P.char
    P.char, P.alive, P.vehicle = nil, false, nil   -- 先断开：角色的 Died 不再算阵亡（onDied 只认 P.char）
    P.canDeployAt = now()
    P.dmgLog = {}
    if char.Parent then char:Destroy() end
    pcall(function() P.pl.Character = nil end)   -- 测试台（Lune）不能把引用属性设成 nil
    G.pushOne(P)
  end

  ---------------------------------------------------------------- 得分

  function G.addScore(P, n)
    P.score += n
    P.roundXp = (P.roundXp or 0) + n
  end
  -- 车 / 飞机被毁，里面的人跟着没了：照 hurtChar 记伤害来源（谁打的、击杀），打不死的（不在开战阶段——训练场随时能试驾；倒地）直接判死。
  --   原来只调 hurtChar：试驾场不是开战阶段，hurtChar 一下不打，人卡在「活着、没车」——回不了机库、也试驾不了下一辆
  --   （用户 11-27「我坠机能不能自动返回主页」；bounds.lua 量出来的）
  function G.killCrew(char, src)
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not hum or hum.Health <= 0 then return end
    pcall(G.hurtChar, char, 1e5, src)
    if hum.Parent and hum.Health > 0 then hum.Health = 0 end
  end
  -- 打伤一个玩家的角色（武器、爆炸、机器人都走这里）：src = { P 打人的玩家 / name 名字（机器人）, team }
  function G.hurtChar(char, amt, src, part)
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not hum or hum.Health <= 0 or amt <= 0 then return false end
    local victim = nil
    for _, P in pairs(G.P) do if P.char == char then victim = P end end
    if victim and src and src.team == victim.team then return false end   -- 不打自己人
    if victim and R.phase ~= "battle" then return false end
    if victim then
      victim.dmgLog = victim.dmgLog or {}
      table.insert(victim.dmgLog, { t = now(), amt = amt, by = src and src.P or nil, bot = src and src.bot or nil, name = src and (src.P and src.P.pl.DisplayName or src.name) or nil,
        wid = src and src.wid or nil })   -- wid：哪把枪打的（改枪的枪械经验）
      if #victim.dmgLog > 30 then table.remove(victim.dmgLog, 1) end
    end
    local head = part ~= nil and part.Name == "Head"
    -- 倒地（Revive.lua）：已经倒着的再挨一下就没了（补枪，不再记一次击杀）；这一下会打死、又不是打得太狠：倒地等人救（击杀现在就记）
    local lethal = false
    if victim and victim.downed then
      hum.Health = 0
    elseif victim and G.downOk and hum.Health - amt <= 0 and G.downOk(victim, hum, amt) then
      G.downPlayer(victim, hum, src, part)
      lethal = true
    else
      hum:TakeDamage(amt)
      lethal = hum.Health <= 0
    end
    -- 打死（打倒）真人是 pkill / headpkill（加分和打死小兵不一样，客户端的加分滚动按它写）
    if src and src.P and src.P.pl then G.R.Msg:FireClient(src.P.pl, "hit", lethal and (head and "headpkill" or "pkill") or (head and "head" or "hit")) end
    -- 挨打的真人：伤害从哪来（客户端在准星周围画一道红弧指过去）——开枪的人 / 小兵的位置，爆炸的话是炸点
    if victim and victim.pl then
      local ap = G.boomAt
      if ap then   -- 炸的：指向炸点
      elseif src and src.P and src.P.char then
        local h = src.P.char:FindFirstChild("HumanoidRootPart")
        ap = h and h.Position or ap
      elseif src and src.bot and src.bot.e then
        ap = src.bot.e.root.CFrame.Position
      end
      if typeof(ap) == "Vector3" then pcall(function() G.R.Msg:FireClient(victim.pl, "hurt", ap) end) end
    end
    return true
  end

  ---------------------------------------------------------------- 据点

  local pointPar = {}   -- 这一局不用的据点（⑱）：模型先摘下来，记着原来挂在哪
  local function resetPoints()
    for k in pairs(points) do points[k] = nil end   -- 换了地图（据点不一样）：旧的清掉
    local own = conquest() and "none" or "def"
    for _, p in ipairs(Map.POINTS) do
      local off = missionOff(p.id)
      points[p.id] = { id = p.id, x = p.x, z = p.z, y = p.y, owner = off and "none" or own, prog = 0, cap = 0, locked = off, off = off or nil, atk = 0, def = 0, pressed = false }
      local m = G.pointModels and G.pointModels[p.id]
      if m then
        m:SetAttribute("Owner", off and "none" or own)
        m:SetAttribute("Prog", 0)
        m:SetAttribute("Off", off or nil)
        if off and m.Parent then pointPar[p.id] = m.Parent m.Parent = nil
        elseif not off and not m.Parent and pointPar[p.id] then m.Parent = pointPar[p.id] end
      end
    end
  end
  resetPoints()

  local function paint(s)
    local m = G.pointModels and G.pointModels[s.id]
    if not m then return end
    m:SetAttribute("Owner", s.owner)
    m:SetAttribute("Prog", s.prog)
    m:SetAttribute("Cap", s.cap or 0)
    local NEUTRAL = Color3.fromRGB(200, 200, 200)
    local col
    if conquest() then   -- 征服：中立灰，往哪边推就往那边的颜色渐变
      local c = s.cap or 0
      col = (c >= 0) and NEUTRAL:Lerp(Config.Teams.atk.color, c) or NEUTRAL:Lerp(Config.Teams.def.color, -c)
    else
      col = Config.Teams[s.owner] and Config.Teams[s.owner].color or NEUTRAL
      if s.owner == "def" and s.prog > 0 then col = col:Lerp(Config.Teams.atk.color, s.prog) end
    end
    for _, n in ipairs({ "Ring", "Flag" }) do
      local p = m:FindFirstChild(n)
      if p then p.Color = col end
    end
  end

  -- 数圈里的人：活着的玩家（不在飞机、舰艇上）、机器人、地面载具
  -- 返回：圈里攻方、守方的人数（真人 + 机器人 + 地面载具）、圈里的真人、攻方真人数、守方真人数
  local function countIn(s)
    local a, d = 0, 0
    local who = {}
    -- 地面的圆、载具和角色用同一条边界。
    local radius = (Map.pointR and Map.pointR(s.id)) or Map.POINT_R or CC.r   -- Map.pointR：这个点现在的圈（赤桥雪谷：桥断了 B 的圈放大到两岸桥头）
    local r2 = radius * radius
    for _, P in pairs(G.P) do
      if P.alive and P.char and not P.downed and not P.inTest then
        local hrp = P.char:FindFirstChild("HumanoidRootPart")
        local hum = P.char:FindFirstChildOfClass("Humanoid")
        if hrp and hum and hum.Health > 0 and not (G.inVeh(P) and (P.vehicle.air or P.vehicle.sea)) then
          local p = hrp.Position
          local dx, dz = p.X - s.x, p.Z - s.z
          if dx * dx + dz * dz < r2 and math.abs(p.Y - s.y) < CC.height then
            if P.team == "atk" then a += 1 else d += 1 end
            P.captureZone = s.id
            table.insert(who, P)
          end
        end
      end
    end
    local ra, rd = a, d
    if G.countAt then
      local ba, bd = G.countAt(s.x, s.z, s.y, radius)
      a += ba
      d += bd
    end
    return a, d, who, ra, rd
  end

  -- 占领速度：多出来的人数（可以是小数：机器人只算 CC.botW 个人）连续地插值——多 1 人 slow 秒、多 2 人两头之间、多 3 人以上 fast 秒，不到 1 人按比例慢下去
  local function capRate(diff)
    if diff <= 0 then return 0 end
    local s1, s2, s3 = 1 / CC.slow, 2 / (CC.slow + CC.fast), 1 / CC.fast
    if diff < 1 then return s1 * diff end
    if diff < 2 then return s1 + (s2 - s1) * (diff - 1) end
    if diff < 3 then return s2 + (s3 - s2) * (diff - 2) end
    return s3
  end

  local finish   -- 下面定义（拿下最后一个阶段时要调）
  -- 这一阶段打完了：进下一阶段（补兵力、重新计时、战线前移：出生点、机器人都跟着走）；最后一个阶段打完攻方赢
  local function stageCleared()
    if R.stage >= #STAGES then
      finish("atk", "objectives")
      return
    end
    R.stage += 1
    local st = STAGES[R.stage]
    R.tickets += (Config.Tickets and Config.Tickets.perStage) or 0
    R.ticketsMax = math.max(R.ticketsMax, R.tickets)
    R.endsAt = now() + (st.time or 480)
    R.overtimeEnds = nil
    R.stageAt = now()
    G.msgAll("stage", "stage." .. st.id, R.stage, #STAGES)   -- 旧客户端的阶段横幅
    G.emit("stage", R.stage, st)
  end
  local function captured(s, who)
    s.owner, s.prog, s.locked = "atk", 1, true
    paint(s)
    for _, P in ipairs(who) do
      if P.team == "atk" then
        P.caps += 1
        G.addScore(P, Config.Score.capture)
        G.msg(P.pl, "good", "ui.capturedYou", { k = "point." .. s.id })
      end
    end
    G.msgAll("center", "ui.captured", { k = "point." .. s.id })
    G.fx({ k = "capture", id = s.id })
    G.emit("captured", s)
    if R.phase ~= "battle" then return end   -- PvE 关卡拿够了据点、这一局已经结束了（Pve.lua）：不再推下一阶段
    local TK = Config.Tickets or {}
    if flankOf[s.id] then   -- 侧翼：补兵力，不影响推进
      R.tickets += TK.flank or 0
      R.ticketsMax = math.max(R.ticketsMax, R.tickets)
      G.msgAll("good", "ui.flankTaken", { k = "point." .. s.id }, TK.flank or 0)
      return
    end
    local st = STAGES[R.stage]
    for _, id in ipairs((st and st.points) or {}) do
      local q = points[id]
      if q and not q.locked then   -- 这一阶段还有没拿下的：加一点时间
        R.endsAt += TK.extraCap or 60
        return
      end
    end
    stageCleared()
  end

  -- 征服模式的占领：s.cap 从 −1（守方占满）经 0（中立）到 +1（攻方占满）；圈里哪边人多往哪边推（同 capRate，机器人算 CC.botW 个人）；
  --   推过 0 变中立、推满归那边；没人 / 人一样多：往原来的主人那边慢慢回
  local function conqStep(dt)
    for _, p in ipairs(Map.POINTS) do
      local s = points[p.id]
      if s and not s.off then
        local a, d, who, ra, rd = countIn(s)
        s.atk, s.def = a, d
        local effA = ra + (a - ra) * (CC.botW or 1)
        local effD = rd + (d - rd) * (CC.botW or 1)
        local diff = effA - effD
        local old = s.cap or 0
        local cap = old
        if diff > 0.01 then cap = math.min(1, cap + capRate(diff) * dt)
        elseif diff < -0.01 then cap = math.max(-1, cap - capRate(-diff) * dt)
        elseif s.owner == "atk" then cap = math.min(1, cap + dt / CC.decay)
        elseif s.owner == "def" then cap = math.max(-1, cap - dt / CC.decay)
        elseif cap > 0 then cap = math.max(0, cap - dt / CC.decay)
        elseif cap < 0 then cap = math.min(0, cap + dt / CC.decay) end
        s.cap = cap
        local owner = s.owner
        if cap >= 1 then owner = "atk"
        elseif cap <= -1 then owner = "def"
        elseif (s.owner == "atk" and cap <= 0) or (s.owner == "def" and cap >= 0) then owner = "none" end
        if owner ~= s.owner then
          local lost = s.owner
          s.owner = owner
          if owner == "none" then
            if lost ~= "none" then G.msgTeam(lost, "bad", "ui.lostPoint", { k = "point." .. s.id }) end
          else
            for _, P in ipairs(who) do
              if P.team == owner then
                P.caps += 1
                G.addScore(P, Config.Score.capture)
                G.msg(P.pl, "good", "ui.capturedYou", { k = "point." .. s.id })
              end
            end
            G.msgTeam(owner, "good", "ui.weTook", { k = "point." .. s.id })
            G.msgTeam((owner == "atk") and "def" or "atk", "bad", "ui.lostPoint", { k = "point." .. s.id })
            G.fx({ k = "capture", id = s.id })
            G.emit("captured", s)
          end
        end
        s.prog = math.abs(cap)
        s.pressed = (s.owner == "atk" and d > a) or (s.owner == "def" and a > d)
        s.motion = (cap > old) and 1 or ((cap < old) and -1 or 0)
        if math.abs(cap - old) > 1e-6 then paint(s) end
      end
    end
  end
  -- 征服模式的兵力：据点少的一边按差几个、每秒掉 BLEED（两边一样多不掉）
  local BLEED = (Config.Tickets and Config.Tickets.bleed) or 0.3
  local bleedAcc = { atk = 0, def = 0 }
  local function conqBleed(dt)
    local nA, nD = 0, 0
    for _, s in pairs(points) do
      if not s.off then
        if s.owner == "atk" then nA += 1 elseif s.owner == "def" then nD += 1 end
      end
    end
    local lose = (nA > nD) and "def" or ((nD > nA) and "atk" or nil)
    if not lose then return end
    bleedAcc[lose] += BLEED * math.abs(nA - nD) * dt
    while bleedAcc[lose] >= 1 do
      bleedAcc[lose] -= 1
      if lose == "atk" then R.tickets = math.max(0, R.tickets - 1) else R.ticketsDef = math.max(0, (R.ticketsDef or 0) - 1) end
    end
  end

  local function capStep(dt)
    for _, P in pairs(G.P) do P.captureZone = nil end
    if conquest() then conqStep(dt) conqBleed(dt) return end
    for _, p in ipairs(Map.POINTS) do
      local s = points[p.id]
      if isActive(s) then
        local a, d, who, ra = countIn(s)
        s.atk, s.def = a, d
        s.pressed = a > 0
        local old = s.prog
        -- PvP（用户：进攻方登陆过快，这是 PvP，不要让 AI 带领节奏）：机器人只算 CC.botW 个人；攻方有真人在服务器上时，
        --   圈里没有攻方真人就不涨——机器人自己占不下来，节奏跟着真人走（攻方全是机器人时照样能慢慢占）
        local needReal = ((G.matchOn and G.matchOn()) and G.matchPlayers("atk") or teamCount("atk", true)) > 0
        local effA = ra + (a - ra) * (CC.botW or 1)
        if a > d and (not needReal or ra > 0) then
          s.prog = math.min(1, s.prog + capRate(effA - d) * dt)
        elseif a > d then
          -- 只有机器人压着：不涨也不退（守方得来把人清掉）
        else
          s.prog = math.max(0, s.prog - dt / CC.decay)
        end
        s.motion = s.prog > old and 1 or (s.prog < old and -1 or 0)
        if s.prog >= 1 then
          captured(s, who)
        elseif math.abs(s.prog - old) > 1e-6 then
          if s.prog > 0 and old == 0 then G.msgTeam("def", "bad", "ui.losing", { k = "point." .. s.id }) end
          paint(s)
        end
      else
        s.atk, s.def, s.pressed, s.motion = 0, 0, false, 0
      end
    end
  end

  ---------------------------------------------------------------- 回合

  local function clearChars()
    for _, P in pairs(G.P) do
      -- 在训练场试驾的不动（11-28：训练场开服就建，主界面就能试驾——投票定图、开局的时候人还在训练场里开着车，原来一开局就被清回机库）
      if not P.inTest then
        if P.char and P.char.Parent then P.char:Destroy() end
        P.char, P.alive, P.vehicle = nil, false, nil
        P.canDeployAt = 0
        pcall(function() P.pl.Character = nil end)   -- 测试台（Lune）不能把引用属性设成 nil
      end
    end
  end

  function G.roundStart()
    if tablesFor ~= Map.id then buildMapTables() end   -- 地图是开服以后投票定的：第一局开局前按那张图重算阶段、出发阵地、集结点
    R.n += 1
    R.phase = "prep"
    R.t0 = now()
    R.prepEnds = now() + RC.prep
    R.queueEnds = nil
    -- 匹配（用户 11-26「点开战先匹配，匹配一分钟后人不够就补人机」，WtMatch.lua）：战雷式对局先是「匹配中」，有人点开战起算一分钟，到点开准备阶段
    if G.matchOn and G.matchOn() then R.phase = "queue" end
    R.winner, R.endReason, R.mvp = nil, nil, nil
    R.outT, R.outSeen, R.emptyT = nil, nil, nil
    bleedAcc.atk, bleedAcc.def = 0, 0
    R.stage, R.stageAt, R.overtimeEnds = 1, now(), nil
    -- 昼夜（用户 11-25 昼夜更替；开服时 World.lighting 记了 DayT0）：用户 11-26「所有地图开局默认白天」——每局开局拨回 Config.DayNight.start（早上），
    --   之后照 48 分钟一天往下走；PvE 关卡（G.pve）照关卡自己的钟点（Pve.lua 的 apply 在开局前后改 DayT0 / DayFix），这里不动
    do
      local DN = Config.DayNight or {}
      if DN.perRound and not DN.lockNight and not DN.lockDay then
        pcall(function()
          local DC = require(game:GetService("ReplicatedStorage"):WaitForChild("DayClock"))
          workspace:SetAttribute("DayFix", nil)
          workspace:SetAttribute("DayT0", DC.t0For(DN.start or 8))
        end)
      end
    end
    -- ⑱ 这一局的任务：战雷式纯载具对战、沙海上按 突破 → 统治 → 征服 轮着来
    if Map.CONQUEST then
      R.mission = "dom"   -- 一直是统治的图（赤桥雪谷）：界面上的任务名写「统治」
    elseif G.wtGroundOnly and G.wtGroundOnly() and Map.id == "hoggar" then
      R.missionI = ((R.missionI or 0) % #MISSIONS) + 1
      R.mission = MISSIONS[R.missionI]
    else
      R.mission = "break"
    end
    workspace:SetAttribute("WtMission", R.mission)
    local TK = Config.Tickets or {}
    R.tickets = (TK.start or 200) + (TK.perReal or 0) * teamCount("atk", true)   -- 准备阶段先给个数（开战时按真人数重算）
    R.ticketsMax = R.tickets
    if conquest() then R.tickets, R.ticketsDef, R.ticketsMax = TK.conquest or 800, TK.conquest or 800, TK.conquest or 800 end
    resetPoints()
    clearChars()
    for _, P in pairs(G.P) do
      P.kills, P.deaths, P.score, P.caps, P.roundXp = 0, 0, 0, 0, 0
      P.captureZone, P.playedRound, P.treeQueued = nil, nil, nil
      P.wtKillRp = nil   -- 击毁加成的研究点（WtMatch.lua）：每局重算
    end
    G.emit("roundStart")
    G.pushAll()
  end

  local function startBattle()
    R.phase = "battle"
    R.stage = 1
    R.battleAt = now()   -- 第一波（登陆艇）从这时算
    R.endsAt = now() + ((STAGES[1] and STAGES[1].time) or RC.battle)
    R.overtimeEnds = nil
    R.stageAt = now()
    -- 兵力：开局的数 + 每个真人攻方多给一点（人多的服打得久）
    local TK = Config.Tickets or {}
    local players = (G.matchOn and G.matchOn()) and G.matchPlayers("atk") or teamCount("atk", true)
    R.tickets = (TK.start or 200) + (TK.perReal or 0) * players
    R.ticketsMax = R.tickets
    if conquest() then
      R.tickets, R.ticketsDef, R.ticketsMax = TK.conquest or 800, TK.conquest or 800, TK.conquest or 800
      R.endsAt = now() + (RC.conquest or 2400)
      -- 载具对局把任务名放进准备倒计时，开局不再叠一条横幅。
      if not (G.wtGroundOnly and G.wtGroundOnly()) then G.msgAll("center", "ui.conquestStart") end
      G.pushAll()
      return
    end
    G.msgAll("stage", "stage." .. ((STAGES[1] and STAGES[1].id) or "all"), 1, #STAGES)
    G.pushAll()
  end
  -- 攻方阵亡一个（真人、机器人都算）：兵力扣 1；剩 50、20 的时候喊一声
  local function ticketLoss(team)
    if R.phase ~= "battle" then return end
    if conquest() then   -- 征服：两边阵亡都扣自己的兵力
      if team == "def" then R.ticketsDef = math.max(0, (R.ticketsDef or 0) - 1) elseif team == "atk" then R.tickets = math.max(0, (R.tickets or 0) - 1) end
      return
    end
    if team ~= "atk" then return end
    R.tickets = math.max(0, (R.tickets or 0) - 1)
    if R.tickets == 50 or R.tickets == 20 then G.msgAll("center", "ui.ticketsLow", R.tickets) end
  end
  G.on("died", function(P) if not P.inTest then ticketLoss(P.team) end end)   -- 试驾场（Tech.lua）里阵亡不扣兵力
  G.on("botDied", function(B) ticketLoss(B.team) end)
  -- 电脑车被打掉（12-02 晚，测试员对照战雷、用户转来：「电脑车阵亡不扣票，也不算击杀」——原来 botDied 没有地方发）：
  --   扣它那一队的兵力；真人打掉的记一次击杀（车里坐着真人的那一下由真人阵亡那边记，这里不重复）
  G.on("entDied", function(e, src)
    if not e or not e.ai or e.driver or e.cat == "inf" or e.cat == "fort" or e.noScore or e.testDrive then return end
    if e.team == "atk" or e.team == "def" then ticketLoss(e.team) end
    local K = src and src.P
    if K and K.pl and G.P[K.pl] == K and K.team ~= e.team then K.kills += 1 end
  end)

  -- 退回机库的参战者保留已得的成绩。只在机库浏览或试驾的人不参与本局结算。
  local function participated(P)
    return not (G.matchOn and G.matchOn()) or P.match == R.n or P.playedRound == R.n
  end
  finish = function(winner, reason)
    if R.phase == "end" then return end
    R.outT, R.outSeen = nil, nil
    R.phase = "end"
    R.winner, R.endReason = winner, reason
    R.nextAt = now() + RC.results
    local best = nil
    for _, P in pairs(G.P) do
      if participated(P) then
        local won = P.team == winner
        G.addScore(P, won and Config.Score.win or Config.Score.lose)
        if not best or P.score > best.score then best = P end
        if G.awardCoins then G.try("结算金币", G.awardCoins, P, won) end
        if G.treeAward then G.try("结算研究点", G.treeAward, P, won) end
        if G.awardXp then G.try("结算经验", G.awardXp, P, won) end
      end
    end
    R.mvp = best and best.pl.DisplayName or nil
    -- 结算页按当前任务和实际结束原因显示结果，避免重复播报突破战文案。
    G.emit("roundEnd", winner)
    G.pushAll()
  end
  G.roundFinish = function(w) return finish(w) end   -- PvE：拿下要求的据点数就提前结束（Pve.lua）

  function G.roundStep(dt)
    local t = now()
    -- 战雷式对局（匹配）：这一局的真人都走了（「退出战斗」、掉线）——电脑车自己打下去没人看，白占服务器（用户 11-28 晚「现在太卡了」），
    --   战场那张雪山图也一直被这一局占着、主界面试驾只能退回训练场区块（「为什么训练场现在还是没有雪山地图」，Tech.lua chooseRM）：
    --   收掉这一局（车、残骸照开局那样清掉），回到匹配中
    if (R.phase == "prep" or R.phase == "battle") and G.matchOn and G.matchOn() then
      local any = false
      for _, Q in pairs(G.P) do
        if Q.match == R.n and Q.pl and Q.pl.Parent then any = true break end
      end
      if any then
        R.emptyT = nil
      else
        R.emptyT = (R.emptyT or 0) + dt
        if R.emptyT >= 5 then
          R.emptyT = nil
          print("[全面大战场] 这一局的真人都走了：收掉，回到匹配中")
          G.roundStart()
          return
        end
      end
    end
    if R.phase == "queue" then   -- 匹配中：匹配够了（WtMatch.lua 的 queueStep）开准备阶段，排着的人坐进自己点的车
      if G.queueStep and G.queueStep(t) then
        R.phase = "prep"
        R.t0, R.prepEnds = t, t + RC.prep
        G.emit("matchFound")
        G.pushAll()
      end
    elseif R.phase == "prep" then
      if t >= R.prepEnds then startBattle() end
    elseif R.phase == "battle" then
      capStep(dt)
      if R.phase ~= "battle" then return end
      -- 一方没车可出就输（12-02 晚，测试员对照战雷、用户转来：「一方没车可出也不判负」）：场上没有这一队活着的车 / 飞机、
      --   这一队的真人谁也出不了车了（G.wtCanSpawnAny：阵容用完、SP 不够）、电脑车也派完了（G.aiVehCanSpawn）——连着 12 秒（给在机库里挑车的人留时间）
      if G.matchOn and G.matchOn() and G.wtCanSpawnAny then
        R.outT = R.outT or { atk = 0, def = 0 }
        for _, team in ipairs({ "atk", "def" }) do
          local alive = false
          for _, e in ipairs(G.vehicles or {}) do
            if e.alive and e.team == team and not e.testDrive then alive = true break end
          end
          if not alive then
            for _, P in pairs(G.P) do
              if P.team == team and P.pl and P.match == R.n and not P.inTest
                and ((P.alive and P.vehicle) or G.wtCanSpawnAny(P)) then alive = true break end
            end
          end
          if alive then R.outSeen = R.outSeen or {} R.outSeen[team] = true end   -- 这一局这一队上过场（一直没人、没电脑车的那一队不算输：测试台、空服）
          if not alive and G.aiVehCanSpawn and not G.aiVehOff and G.aiVehCanSpawn(team) then alive = true end
          R.outT[team] = (alive or not (R.outSeen and R.outSeen[team])) and 0 or (R.outT[team] + dt)
        end
        if R.outT.atk >= 12 and R.outT.def < 12 then finish("def", "reserves") return
        elseif R.outT.def >= 12 and R.outT.atk < 12 then finish("atk", "reserves") return end
      end
      if conquest() then   -- 征服：哪边兵力先扣光哪边输；时间到兵力多的赢
        if (R.tickets or 1) <= 0 then finish("def", "tickets")
        elseif (R.ticketsDef or 1) <= 0 then finish("atk", "tickets")
        elseif t >= R.endsAt then finish(((R.tickets or 0) >= (R.ticketsDef or 0)) and "atk" or "def", "time") end
      elseif R.phase == "battle" and ((R.tickets or 1) <= 0 or t >= R.endsAt) then   -- 兵力扣光、这一阶段时间到：守方赢
        local active = false   -- 有据点正在被占（攻方人多、进度在涨）：加时
        for _, s in pairs(points) do if isActive(s) and s.prog > 0 and s.atk > s.def then active = true end end
        if active then
          R.overtimeEnds = R.overtimeEnds or (t + RC.overtime)
          if t >= R.overtimeEnds then finish("def", "overtime") end
        else
          finish("def", R.overtimeEnds and "overtime" or (R.tickets <= 0 and "tickets" or "time"))
        end
      end
    elseif R.phase == "end" then
      if t >= R.nextAt then G.roundStart() end
    end
    -- 每半秒发一次战况
    R.pushT = (R.pushT or 0) + dt
    if R.pushT >= 0.5 then
      R.pushT = 0
      G.pushAll()
    end
  end

  ---------------------------------------------------------------- 发给客户端的状态

  local function pointsState()
    local out = {}
    for _, p in ipairs(Map.POINTS) do
      local s = points[p.id]
      if s and not s.off then   -- ⑱ 这一局不用的据点不发（比分条、地图上都不画）
      table.insert(out, { id = s.id, owner = s.owner, prog = math.floor(s.prog * 100 + 0.5) / 100, cap = math.floor((s.cap or 0) * 100 + 0.5) / 100, atk = s.atk, def = s.def, locked = s.locked,
        act = isActive(s), stage = stageOf[s.id], flank = flankOf[s.id] or nil, motion = s.motion or 0 })
      end
    end
    return out
  end
  local function boardState()
    local list = {}
    for _, P in pairs(G.P) do
      if participated(P) then
        local row = { n = P.pl.DisplayName, id = P.pl.UserId, t = P.team, k = P.kills, d = P.deaths, s = P.score, c = P.caps, r = P.role, rk = P.rank or 1 }
        if G.wtBoard then G.wtBoard(P, row) end
        table.insert(list, row)
      end
    end
    if G.botBoard then for _, b in ipairs(G.botBoard()) do table.insert(list, b) end end
    if G.aiBoard then for _, b in ipairs(G.aiBoard()) do table.insert(list, b) end end   -- 电脑开的车（用户 11-26「人机的分数也要出现在记分板」，AIVeh.lua）
    return list
  end
  local function common()
    local t = now()
    local left = 0
    if R.phase == "prep" then left = R.prepEnds - t elseif R.phase == "battle" then left = R.endsAt - t elseif R.phase == "end" then left = R.nextAt - t
    elseif R.phase == "queue" then left = R.queueEnds and (R.queueEnds - t) or 0 end
    return {
      phase = R.phase, left = math.max(0, math.floor(left + 0.5)), ot = R.overtimeEnds and math.max(0, math.floor(R.overtimeEnds - t + 0.5)) or nil,
      points = pointsState(), nAtk = teamCount("atk"), nDef = teamCount("def"), winner = R.winner, mvp = R.mvp, round = R.n,
      mission = R.mission, endReason = R.endReason,
      stage = R.stage, stages = #STAGES, stageId = STAGES[R.stage] and STAGES[R.stage].id, tickets = R.tickets, ticketsMax = R.ticketsMax,
      ticketsDef = conquest() and R.ticketsDef or nil, mode = conquest() and "conquest" or "assault",
      -- 地图还没定（等第一个玩家选）：当成「好了」，主菜单、选地图界面才出得来；定了以后照常报生成进度
      progress = (G.worldReady or not G.mapId) and 1 or (G.worldProgress or 0),
      map = G.mapId,   -- 这个服务器在打哪张图（还没定是 nil：选地图界面上三张都能投）
      mapReady = G.worldReady == true,
      vote = G.mapVoteState and G.mapVoteState() or nil,   -- 还在投票：{ n = 各张票数, left = 还剩几秒（第一票投出后才有）, voters, players }
      queue = G.queueState and G.queueState() or nil,   -- 匹配中：{ n 排了几个人, need 凑满几个, left 还剩几秒, wait }（WtMatch.lua）
    }
  end
  -- 这一局算他的（匹配进来 / 半路加入：P.match 是这一局的局号）、在准备 / 战斗阶段：机库是局内选车页（下面 personal 的 C.pick），
  --   局内不能试驾（Tech.lua testDrive 按这个拦；同战雷的出击页）
  function G.inMatch(P)
    return P.match ~= nil and P.match == R.n and (R.phase == "prep" or R.phase == "battle")
  end
  local function personal(P, C)
    local t = now()
    C.team = P.team
    C.round = R.n
    if R.phase == "end" then
      C.returnToHangar = G.matchOn and G.matchOn()
      C.showResults = not C.returnToHangar or P.match == R.n
    end
    if R.phase == "battle" and P.alive and not P.inTest and not P.downed and P.captureZone and G.pointActive(P.captureZone) then
      C.captureZone = P.captureZone
    end
    C.picked = P.picked == true
    C.queued = P.queued   -- 匹配中：自己排着的那一辆（科技树的键；没排是 nil）
    -- 局内选车（用户 11-26：匹配完进局，再在局内的界面选载具；车毁了回到这个界面）：这一局算他的（匹配进来 / 半路加入）、现在没车 →
    --   客户端机库（TechUI.lua）就是选车页：主按钮「出击」、多一个「退出战斗」、先选中匹配时点的那一辆（pickPref）
    local inMatch = G.inMatch(P) and not P.testDeploy
    C.pick = (inMatch and not P.vehicle) or nil
    C.inMatch = inMatch or nil   -- 这一局算他的（准备阶段坐在车里等开战：客户端 G.wtHold 锁住开车、起飞，WtBattle 正中倒计时）
    C.pickPref = C.pick and P.pickPref or nil
    C.myVote = (not G.mapId and G.mapVotes and G.mapVotes[P.pl]) or nil   -- 自己投的哪张（选地图界面高亮）
    C.rAtk, C.rDef = teamCount("atk", true), teamCount("def", true)   -- 选阵营界面：两边各有几个真人、能不能进
    C.canAtk, C.canDef = canJoin(P, "atk"), canJoin(P, "def")
    C.role = P.role
    C.alive = P.alive
    C.wait = math.max(0, math.ceil((P.canDeployAt or 0) - t))
    C.spawns = spawnList(P.team, P)
    if G.vehState then
      C.veh = G.vehState(P)
      C.vehAvail = G.vehAvail(P.team)
      C.vehModels = G.vehModels(P.team)   -- 生成点牌子上写的名额、冷却（Depot.lua）
    end
    C.me = { k = P.kills, d = P.deaths, s = P.score, c = P.caps, xp = P.xp or 0, rank = P.rank or 1, gain = P.roundXp or 0 }
    if G.tacState then C.tac = G.tacState(P) end   -- 战术平板：每样还剩几次、冷却（Tactical.lua）
    if G.wtPersonal then C.wt = G.wtPersonal(P) end   -- 战雷式对局：SP、出击阵容（WtMatch.lua）
    return C
  end
  function G.pushOne(P)
    if G.P[P.pl] ~= P then return end
    G.R.State:FireClient(P.pl, personal(P, common()))
  end
  function G.pushAll()
    local C = common()
    local board = nil
    R.boardT = (R.boardT or 0) + 1
    if R.boardT >= 4 or R.phase == "end" then   -- 战况表两秒一次
      R.boardT = 0
      board = boardState()
    end
    for _, P in pairs(G.P) do
      local c = table.clone(C)
      G.R.State:FireClient(P.pl, personal(P, c))
    end
    if board then G.R.Board:FireAllClients(board) end
  end

  ---------------------------------------------------------------- 进出

  local function onPlayer(pl)
    if G.P[pl] then return end
    local P = { pl = pl, kills = 0, deaths = 0, score = 0, caps = 0, roundXp = 0, alive = false, canDeployAt = 0, dmgLog = {} }
    G.P[pl] = P
    setTeam(P, pickTeam())
    -- 只开车的对局（Config.Wt.noInfantry）：进服按人数自动分队，不再弹「选择阵营」那一页（两张固定装备的阵营卡跟机库的科技树对不上，
    --   用户 11-25：「整个游戏风格极其割裂……四不像」）
    if (Config.Wt or {}).noInfantry then P.picked = true end
    pl.CharacterAdded:Connect(function(char) G.try("出生", onCharacter, P, char) end)
    if G.gunPublish then G.try("改枪属性", G.gunPublish, P) end   -- 改枪（Gunsmith.lua）：读档前先按默认写上，部署界面一进来就有
    if G.loadData then task.spawn(function() G.try("读档", G.loadData, P) end) end
    G.pushOne(P)
    task.delay(1, function()
      if G.P[pl] == P then
        for _, m in ipairs(G.bootErrors) do G.msg(pl, "bad", m) end
      end
    end)
  end
  Players.PlayerAdded:Connect(onPlayer)
  for _, pl in ipairs(Players:GetPlayers()) do task.spawn(onPlayer, pl) end
  Players.PlayerRemoving:Connect(function(pl)
    -- 投了票走了：票不算了，大家的票数刷新
    if G.mapVotes and G.mapVotes[pl] then
      G.mapVotes[pl] = nil
      task.defer(function() if G.pushAll then G.pushAll() end end)
    end
    local P = G.P[pl]
    if not P then return end
    G.emit("left", P)
    if G.saveData then G.try("存档", G.saveData, P) end
    G.P[pl] = nil
  end)
end

return Round

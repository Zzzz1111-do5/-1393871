--!native
--!optimize 2
-- Roblox全面大战场——飞机、直升机（服务器）：生成（名额、挂载）、飞行同步（位置由开飞机的客户端算，服务器查速度、查撞地）、
--   航炮（扣着扳机按射速连发）、空空 / 空地导弹（比例导引、过载有限、近炸引信；热诱弹骗走红外弹）、炸弹（制导的往目标滑）、火箭巢、
--   跳伞（固定翼弹射、直升机高处跳伞）、没人开的飞机掉下来、撞地 / 坠海、落在自己的机场 / 甲板上补弹修理、运输直升机载人
--   生成点在地图里（Depots.lua）：攻方直升机在两栖攻击舰甲板、固定翼在航母（舰载机）和攻方机场岛；
--     守方直升机在营地、固定翼在主岛机场（据点 D 还在手里时）；生成后停在那里，自己走过去按 E 坐上
local RS = game:GetService("ReplicatedStorage")

local Air = {}

function Air.init(G)
  local Config, Map = G.Config, G.Map
  local AD = require(RS:WaitForChild("AirDefs"))
  G.AirDefs = AD   -- 测试用（ia_carrier：甲板判定）
  local V = Vector3.new
  local CF = CFrame.new
  local now = os.clock
  local CATS = Config.VehicleCats
  local AIRCATS = { heli = true, jet = true }
  local GRAV = AD.GRAV

  local aircraft = {}
  local pending = { atk = {}, def = {} }   -- 被毁的占着名额：[cat] = { 冷却到什么时候 }
  G.aircraft = aircraft

  -- RCS（12-08 用户「挂导弹要能影响隐身 你把rcs做的细节一点」，Rcs.lua）：从 p 看飞机实体 t 这一刻的雷达作用距离倍数（对 5 m²）——
  --   外形、三维方位、还挂着的外挂（Stores）、空挂架、弹舱门、起落架、损伤、波段。不是飞机（来袭弹的替身、车）的返回 1。
  --   电脑战斗机（AIAir.lua）发现 / 锁定、防空车锁定复核（GroundRadar.lua）、雷达弹导引头截获（下面 arhStep / sarhStep）都按它
  local RCm = AD.Rcs
  function G.rcsK(t, p, band)
    if not (RCm and t and t.def and t.model and t.root and t.root.Parent) then return 1 end
    return RCm.rangeK(RCm.emAt(t.model, t.root.CFrame, p, band or "X", AD))
  end

  ---------------------------------------------------------------- 地面（含甲板）

  -- (x, z) 处能落地的面多高：地形、甲板
  local function surface(x, z) return AD.ground(Map, x, z) end
  -- 判撞地用看得见的地面（用户 11-28 夜「目前飞机开一会就自动爆炸显示被ground击杀」）：雪山图的地形开服以后在后台写十几二十分钟，
  --   没写到的起伏块真的山还没出来（World.lua 的 G.terrainSeenH：只垫了底的按垫的那层、还没铺的按海面）——原来按高度函数判，
  --   飞进看不见的山就炸；写全了的、平地、甲板照旧
  local function seenSurface(x, z)
    local g = surface(x, z)
    local sh = G.terrainSeenH and G.terrainSeenH(x, z)
    if sh and sh < g then return sh end
    return g
  end
  local REST_WAIT = 3   -- 落地补给：停稳几秒地勤上来
  local SUP_T = ((Config.Wt or {}).airSupT) or 15   -- 加油、挂弹要多久（秒）
  G.airSurface = surface

  ---------------------------------------------------------------- 名额

  local function used(team, cat)
    local n = 0
    for _, e in ipairs(aircraft) do if e.alive and e.team == team and e.vcat == cat and not e.ai then n += 1 end end   -- 电脑开的（AIAir.lua）不占玩家的名额
    local t = now()
    local list = pending[team][cat] or {}
    for i = #list, 1, -1 do if list[i] <= t then table.remove(list, i) else n += 1 end end
    pending[team][cat] = list
    return n
  end
  local function avail(team)
    local out = {}
    local tn = G.teamCount(team)
    for cat in pairs(AIRCATS) do
      local cap = Config.VehicleCap(cat, tn)
      local u = used(team, cat)
      local cd = 0
      if u >= cap then
        local t, soon = now(), math.huge
        for _, x in ipairs(pending[team][cat] or {}) do soon = math.min(soon, x) end
        if soon < math.huge then cd = math.ceil(soon - t) end
      end
      out[cat] = { u = u, cap = cap, cd = cd }
    end
    return out
  end
  -- 接到地面载具的名额、型号表上
  local vehAvail0, vehModels0 = G.vehAvail, G.vehModels
  function G.vehAvail(team)
    local out = vehAvail0 and vehAvail0(team) or {}
    for k, v in pairs(avail(team)) do out[k] = v end
    return out
  end
  function G.vehModels(team)
    local out = vehModels0 and vehModels0(team) or {}
    for _, cat in ipairs(Config.VehicleOrder) do
      if AIRCATS[cat] then
        for _, id in ipairs(Config.TeamVehicles(team, cat)) do if AD.get(id) then table.insert(out, id) end end   -- 两边的型号都能开
      end
    end
    return out
  end

  ---------------------------------------------------------------- 出生点

  local function deckOf(kind)
    for _, d in ipairs(G.decks or {}) do if d.kind == kind then return d end end
    return nil
  end
  local function pointOk(team, id)
    local s = G.points and G.points[id]
    return s and s.owner == team and not (team == "def" and s.pressed)
  end
  ---------------------------------------------------------------- 挂载（每个挂点剩几枚）

  local function storesStr(e)
    local s = {}
    for i, n in ipairs(e.stores) do s[i] = string.char(48 + math.clamp(n, 0, 40)) end   -- '0' 起（40 枚以内一个字符）
    return table.concat(s)
  end
  local function loadStr(e)
    local s = {}
    for i, w in ipairs(e.load) do s[i] = w or "" end
    return table.concat(s, ",")
  end
  -- 油量（用户：增加油量这个东西、可以挂副油箱）：e.fuel 内油、e.fuelX 副油箱里还有的油（都按「内油加满 = 1」算），
  --   属性 Fuel / FuelX 给客户端的油量表和熄火用（往上取整到 0.2%：只有真烧干了才是 0）
  local function pushFuel(e)
    local m = e.model
    local f = math.ceil(math.max(0, e.fuel or 0) * 500) / 500
    local x = math.ceil(math.max(0, e.fuelX or 0) * 500) / 500
    if m:GetAttribute("Fuel") ~= f then m:SetAttribute("Fuel", f) end
    if m:GetAttribute("FuelX") ~= x then m:SetAttribute("FuelX", x) end
  end
  local function fillStores(e)
    local d = e.def
    e.stores = {}
    for i, s in ipairs(d.st or {}) do
      local w = e.load[i]
      e.stores[i] = w and AD.count(s, w) or 0
    end
    e.gunAmmo = d.gunAmmo
    e.flares = d.flares
    e.fuelX = (AD.tankFuel(d, e.load))   -- 副油箱挂回去、加满
    e.model:SetAttribute("Stores", storesStr(e))
    e.model:SetAttribute("Flares", e.flares)
    pushFuel(e)
  end

  ---------------------------------------------------------------- 上下飞机

  local function hideChar(char, on)
    for _, p in ipairs(char:GetDescendants()) do
      if p:IsA("BasePart") or p:IsA("Decal") then
        if on then
          if p:GetAttribute("T0") == nil then p:SetAttribute("T0", p.Transparency) end
          p.Transparency = 1
        else
          local t0 = p:GetAttribute("T0")
          if t0 ~= nil then p.Transparency = t0 p:SetAttribute("T0", nil) end
        end
      end
    end
  end
  -- 战术平板（遥控无人机）：胸前端着一块加固平板（橡胶包角、天线、屏幕亮着），两条胳膊抬起来托着；别人看得到这个人在遥控
  --   （用户：无人机驾驶应该是用一个战术平板）。胳膊靠改肩、肘关节的 C0（动画的 Transform 叠在上面，原来的 C0 记在 P.armC0 里，收起时还原）
  local TAB = { body = Color3.fromRGB(46, 50, 44), bump = Color3.fromRGB(24, 26, 24), scr = Color3.fromRGB(64, 118, 150), bez = Color3.fromRGB(16, 18, 18) }
  local ARM = {
    RightShoulder = CFrame.Angles(math.rad(20), 0, math.rad(-14)), LeftShoulder = CFrame.Angles(math.rad(20), 0, math.rad(14)),   -- R15：大臂往前、往里收
    RightElbow = CFrame.Angles(math.rad(85), 0, 0), LeftElbow = CFrame.Angles(math.rad(85), 0, 0),                                  -- 小臂往前抬平
    ["Right Shoulder"] = CFrame.Angles(0, 0, math.rad(62)), ["Left Shoulder"] = CFrame.Angles(0, 0, math.rad(-62)),                  -- R6：整条胳膊往前抬
  }
  local function tablet(P, on)
    local char = P.char
    if not char then return end
    local old = char:FindFirstChild("UavTablet")
    if old then old:Destroy() end
    for j, c0 in pairs(P.armC0 or {}) do
      if j.Parent then j.C0 = c0 end
    end
    P.armC0 = nil
    char:SetAttribute("Tablet", on == true)
    if not on then return end
    local torso = char:FindFirstChild("UpperTorso") or char:FindFirstChild("Torso") or char:FindFirstChild("HumanoidRootPart")
    if not torso then return end
    P.armC0 = {}
    for _, j in ipairs(char:GetDescendants()) do
      if j:IsA("Motor6D") and ARM[j.Name] then
        P.armC0[j] = j.C0
        j.C0 = j.C0 * ARM[j.Name]
      end
    end
    local m = Instance.new("Model")
    m.Name = "UavTablet"
    local k = math.max(torso.Size.X, 1) / 2   -- 按上身宽缩放（R15、R6 上身都是 2 格宽）
    -- 平板在肚子前面、上沿往外倾 50°，屏幕（+Z 面）朝着脸
    local base = torso.CFrame * CF(0, -0.3 * k, -1.25 * k) * CFrame.Angles(math.rad(-50), 0, 0)
    local function piece(name, size, off, col, mat, shape, rot)
      local p = Instance.new("Part")
      p.Name = name
      if shape then p.Shape = shape end
      p.Size = size * k
      p.Color = col
      p.Material = mat or Enum.Material.SmoothPlastic
      p.CanCollide, p.CanQuery, p.CanTouch, p.Massless, p.CastShadow = false, false, false, true, false
      p.CFrame = base * CF(off.X * k, off.Y * k, off.Z * k) * (rot or CF())   -- 先摆好再焊（焊上以后改 CFrame 会把整个人拖过去）
      local w = Instance.new("WeldConstraint")
      w.Part0, w.Part1 = torso, p
      w.Parent = p
      p.Parent = m
      return p
    end
    piece("Body", V(1.3, 0.88, 0.1), V(), TAB.body)
    piece("Bezel", V(1.16, 0.72, 0.012), V(0, 0.01, 0.054), TAB.bez)
    local scr = piece("Screen", V(1.04, 0.62, 0.01), V(0, 0.02, 0.062), TAB.scr, Enum.Material.Neon)
    scr.Transparency = 0.15
    for _, c in ipairs({ { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } }) do   -- 四个橡胶包角
      piece("Bumper", V(0.2, 0.2, 0.15), V(c[1] * 0.6, c[2] * 0.39, 0), TAB.bump, Enum.Material.Rubber)
    end
    piece("Grip", V(0.1, 0.5, 0.16), V(-0.68, 0, -0.02), TAB.bump, Enum.Material.Rubber)
    piece("Grip", V(0.1, 0.5, 0.16), V(0.68, 0, -0.02), TAB.bump, Enum.Material.Rubber)
    piece("Antenna", V(0.36, 0.05, 0.05), V(0.52, 0.56, -0.03), TAB.bump, Enum.Material.Rubber, Enum.PartType.Cylinder, CFrame.Angles(0, 0, math.pi / 2))   -- 数据链天线竖在右上角
    piece("Led", V(0.035, 0.035, 0.02), V(-0.5, 0.4, 0.06), Color3.fromRGB(90, 255, 120), Enum.Material.Neon)
    m.Parent = char
  end
  G.uavTablet = tablet

  local function seat(P, e, asPass)
    local char = P.char
    if not char then return end
    local hrp = char:FindFirstChild("HumanoidRootPart")
    if hrp then hrp.Anchored = true end
    -- 无人机：人站在原地拿平板遥控（不藏、不挪进机身，照样会挨打）；P.remote 记着遥控的是哪架（G.inVeh 不把他算在载具里）
    local uav = e.def.drone and not asPass
    if uav then tablet(P, true) else hideChar(char, true) end
    P.vehicle = e
    P.remote = uav and e or nil
    if asPass then
      table.insert(e.pass, P)
    else
      e.driver = P
      e.emptyAt = nil
      e.model:SetAttribute("Driver", P.pl.UserId)
      if uav then
        e.loit = nil
        if G.streamFocus then G.streamFocus(P.pl, e.root, true) end   -- 人站在原地遥控：无人机那边也算加载中心（开了 streaming 时画面里有房子、地形细节）
        e.opId = P.pl.UserId
        e.model:SetAttribute("Op", P.pl.UserId)
        e.model:SetAttribute("Loiter", false)
      end
    end
    if not uav then char:PivotTo(e.root.CFrame) end
    G.pushOne(P)
  end
  -- 无人机断了链路（收起平板、操作员阵亡 / 走了）：在天上的照原来的高度自动盘旋 LOITER 秒（等操作员重连，ACT.uavLink），时间到了才掉下来
  local LOITER = 75
  local function startLoiter(e)
    if not e.alive or not e.def.drone or e.onGround then return end
    local cf = e.root.CFrame
    local h = V(cf.LookVector.X, 0, cf.LookVector.Z)
    h = (h.Magnitude > 0.05) and h.Unit or V(0, 0, -1)
    local r = V(-h.Z, 0, h.X)   -- 右边（往右盘旋）
    local R = math.max(e.def.W * 8, 380)
    local p = cf.Position
    local c = p + r * R
    e.loit = { c = c, r = R, a = math.atan2(p.Z - c.Z, p.X - c.X), v = math.max(e.def.stall * 1.25, e.def.vMil * 0.55), y = p.Y, T = now() + LOITER }
    e.model:SetAttribute("Loiter", true)
    e.model:SetAttribute("LoitEnd", workspace:GetServerTimeNow() + LOITER)   -- 客户端提示还剩几秒
  end
  local function loiterStep(e, dt)
    local L = e.loit
    L.a += L.v / L.r * dt
    local x, z = L.c.X + math.cos(L.a) * L.r, L.c.Z + math.sin(L.a) * L.r
    local y = math.max(L.y, math.max(surface(x, z), 0) + e.def.gearH + 120)   -- 盘旋圈上有山：抬高一点绕过去
    L.y = L.y + (y - L.y) * math.min(1, dt * 0.5)
    local np = V(x, L.y, z)
    local tang = V(-math.sin(L.a), 0, math.cos(L.a))
    e.vel = tang * L.v
    G.moveEnt(e, CFrame.lookAt(np, np + tang) * CFrame.Angles(0, 0, -math.rad(16)))
  end

  -- 下飞机：在地上走到机身旁边；在天上跳伞（固定翼是弹射座椅：往上弹出去）
  local function unseat(P, e, place)
    if P.vehicle == e then P.vehicle = nil end
    local uav = P.remote == e
    if uav then P.remote = nil end
    if e.driver == P then
      e.driver = nil
      e.emptyAt = now()
      e.trig = false
      e.model:SetAttribute("Driver", 0)
      e.model:SetAttribute("Fire", false)
      if e.def.drone then startLoiter(e) end
    end
    for i, Q in ipairs(e.pass) do if Q == P then table.remove(e.pass, i) break end end
    local char = P.char
    if uav then   -- 遥控无人机的：人本来就在地上，收起平板就行
      if G.streamFocus then G.streamFocus(P.pl, e.root, false) end
      tablet(P, false)
      local hrp = char and char:FindFirstChild("HumanoidRootPart")
      if hrp and char.Parent then hrp.Anchored = false end
      G.pushOne(P)
      return
    end
    if char and char.Parent and place then
      hideChar(char, false)
      local hrp = char:FindFirstChild("HumanoidRootPart")
      local cf = e.root.CFrame
      local p = cf.Position
      local agl = p.Y - math.max(surface(p.X, p.Z), 0) - e.def.gearH
      if hrp then hrp.Anchored = false end
      if agl > 25 then   -- 天上：跳伞
        local up = (e.def.kind == "jet") and 30 or 0
        local out = (e.def.kind == "jet") and (cf * CF(0, e.def.H * 0.5 + 8 + up, 0)).Position or (cf * CF(e.def.W * 0.5 + 6, -2, 0)).Position
        char:PivotTo(CFrame.lookAt(out, out + cf.LookVector))
        if hrp then hrp.AssemblyLinearVelocity = (e.vel or V()) * 0.25 + V(0, (e.def.kind == "jet") and 20 or 0, 0) end
        P.chute = now()
        char:SetAttribute("Chute", true)
        if e.def.kind == "jet" then G.fx({ k = "eject", p = (cf * CF(0, e.def.H * 0.4, e.def.canopy and e.def.canopy.z or 0)).Position, id = e.id, v = e.vel }) end
      else
        local side = cf * CF(-(e.def.W * 0.5 + 5), 0, 0)
        local x, z = side.Position.X, side.Position.Z
        local y = math.max(surface(x, z), 0) + 3.5
        char:PivotTo(CFrame.lookAt(V(x, y, z), V(x, y, z) + V(cf.LookVector.X, 0, cf.LookVector.Z)))
      end
    end
    G.pushOne(P)
  end

  ---------------------------------------------------------------- 新飞机、被毁

  local function newAircraft(team, id, cf, P, load, vel, onGround, fuel)
    local d = AD.get(id)
    local hp = math.floor(d.hp * ((Config.VehicleMod[id] and Config.VehicleMod[id].hp) or 1))
    local e = G.newEnt({ kind = "air", team = team, cat = "air", hp = hp, size = d.hitbox, cf = cf, air = true, solid = true,   -- 实心：停着的飞机人穿不过去
      extra = { def = d, vcat = d.cat } })
    e.model:SetAttribute("Model", id)
    e.model:SetAttribute("Driver", 0)
    e.load = AD.cleanLoad(d, load)
    e.model:SetAttribute("Load", loadStr(e))
    e.fuelSel = AD.cleanFuel(fuel)   -- 出发时选的内油（落地加油也加到这么多）
    e.fuel = e.fuelSel
    fillStores(e)
    e.restT, e.rearmed = 6, true   -- 新飞机本来就是满的：停在停机位上平显直接写「可以起飞」，不再走一遍补给倒计时
    e.vel = vel or V()
    e.onGround = onGround
    e.pass = {}
    e.lastSync = now()
    e.syncT, e.syncSlack = now(), 160   -- 位置报告的校验（sync）：从这一刻起算
    e.gunT = 0
    e.trig = false
    e.aim, e.stick = nil, nil
    e.bay = 0
    e.model:SetAttribute("Gear", onGround and 1 or 0)
    e.model:SetAttribute("Thr", onGround and 0 or 80)
    e.model:SetAttribute("Rpm", onGround and 0 or 100)
    if G.wtaSetup then G.try("战雷飞机", G.wtaSetup, e) end   -- 战雷式受伤：机翼、尾翼、发动机、油箱、飞行员各一份血（WtAir.lua）
    e.onDeath = function(self, src)
      G.try("飞机被毁", function()
        self.alive = false
        self.wreck = true
        -- 怎么没的（WreckWhy，先于 Wreck 写：客户端 Fly.lua wreckStart 一看到 Wreck 就照着画）——用户 11-28 夜「目前直升机爆炸效果也弄的
        --   跟坦克一样吧」，又发了战雷 P-61 那段的截图（被 20 毫米机炮打中，一团团火球连着炸开、机翼断开、碎片拖着黑烟四散）：
        --   crash 撞地 / 出界、blast 空中相撞（crash() / 相撞那里先标了）；ko 飞行员昏迷（不炸、滑下去）；wing 断翼 / 旋翼没了（已经在掉）；
        --   服务器定，大家看到的一样。落地都照坦克殉爆
        --   12-02 用户「我觉得飞机不需要直接变成残骸 先着火飞一会呗」（同战雷：被打掉的多半先着火、拖着黑烟接着飞，几秒后才空中解体 /
        --   一边机翼烧断打着转 / 一头栽下去）：原来一大下打中（导弹、炮弹）的当场空中炸开、别的六成也炸——现在除了昏迷、断翼，都是 burn：
        --   照原样着火接着飞 WreckFly 秒（最后一下特别大的——占满血六成以上，大导弹——只飞一两秒就炸开；别的三秒半到八秒），
        --   到时候按 WreckEnd 收场：blast 空中炸开、wing 一边机翼烧断打着转（直升机没有这一种：接着打着转往下掉）、dive 机头栽下去一路烧到地上。
        --   撞地 / 出界（crash()）、空中相撞照旧（crashWhy：crash / blast）
        local why = self.crashWhy
        local flyT, endK = nil, nil
        if not why then
          local S = self.wta
          local frac = (S ~= nil and S.lastT ~= nil and now() - S.lastT < 0.5) and (S.lastFrac or 0) or 0
          local bigHit = frac >= 0.15
          if S and S.koT and not bigHit then why = "ko"
          elseif S and S.wingT and not bigHit then why = "wing"
          else
            why = "burn"
            local heli = self.def.kind == "heli"
            if frac >= 0.6 then
              flyT, endK = 1.2 + math.random() * 1.3, "blast"
            else
              flyT = 3.5 + math.random() * 4.5
              local r = math.random()
              if heli then endK = (r < 0.35) and "blast" or "dive"
              else endK = (r < 0.4) and "blast" or ((r < 0.7) and "wing" or "dive") end
            end
          end
        end
        self.model:SetAttribute("WreckFly", flyT)   -- 先于 WreckWhy、Wreck 写（客户端 wreckStart 一看到 Wreck 就照着演）
        self.model:SetAttribute("WreckEnd", endK)
        self.model:SetAttribute("WreckWhy", why)
        self.model:SetAttribute("WreckV", self.vel or V())   -- 被打掉那一刻的速度：每台客户端的残骸都从这接着往前冲（12-02「飞机爆炸后不符合物理引擎」）
        self.model:SetAttribute("Wreck", true)
        -- 天上被打下来不当场炸（用户 11-27「飞机被干掉后不要立马爆炸」，同战雷）：客户端的残骸（Fly.lua wreckStart / wreckMove）
        --   着火冒烟往下掉、砸到地上才炸；撞地 / 出界判毁的 crash() 自己先炸过了
        G.fx({ k = "airWreck", id = self.id, p = self.root.CFrame.Position, v = self.vel or V() })
        if not self.ai then   -- 电脑开的（AIAir.lua）被毁不给玩家记冷却
          local list = pending[self.team][self.vcat] or {}
          table.insert(list, now() + (CATS[self.vcat].cd or 75))
          pending[self.team][self.vcat] = list
        end
        local function kill(Q)
          Q.vehicle = nil
          if Q.char then
            hideChar(Q.char, false)
            G.killCrew(Q.char, src)
          end
          G.msg(Q.pl, "bad", "ui.vehLost")
        end
        local D = self.driver
        if D and D.remote == self then   -- 无人机被打掉：操作员在地上，只是断了链路
          unseat(D, self, true)
          G.msg(D.pl, "bad", "ui.uavLost")
          D = nil
        end
        self.driver = nil
        if D then kill(D) end
        for _, Q in ipairs(self.pass) do kill(Q) end
        self.pass = {}
        local nk = self.treeKey and ("tree." .. self.treeKey) or ("veh." .. self.def.id)   -- 科技树出的飞机写科技树里的名字
        if src and src.P and G.P[src.P.pl] == src.P then G.msg(src.P.pl, "kill", "ui.vehKilled", { k = nk }) end
        for i, x in ipairs(aircraft) do if x == self then table.remove(aircraft, i) break end end
      end)
      task.delay(4, function() G.removeEnt(self) end)
    end
    table.insert(aircraft, e)
    return e
  end

  ---------------------------------------------------------------- 生成点（Depots.lua）摆一架空飞机

  -- 停在停机位上（cf 是机身中心：地面 / 甲板 + 起落架高），挂载照挂载界面选的（没给就按第一套预设）；
  --   生成的人 30 秒内独占；没人上 90 秒收走（不算冷却）
  -- 空中出生（战雷街机，Tech.lua）：离地、收起落架、顺机头带 speed 的初速（客户端接管时照这个速度飞，不会一出来就失速）
  function G.spawnAircraftAir(team, id, cf, load, P, fuel, speed)
    local d = AD.get(id)
    if not d then return nil end
    local e = newAircraft(team, id, cf, nil, (type(load) == "table") and load or AD.presetLoad(d), cf.LookVector * (speed or 0), false, fuel)
    e.home = "pad"
    e.emptyAt = now()
    e.resP, e.resUntil = P, now() + 30
    return e
  end
  function G.spawnAircraft(team, id, cf, load, P, fuel)
    local d = AD.get(id)
    if not d then return nil end
    local e = newAircraft(team, id, cf, nil, (type(load) == "table") and load or AD.presetLoad(d), V(), true, fuel)
    e.home = "pad"
    e.emptyAt = now()
    e.resP, e.resUntil = P, now() + 30
    if d.drone and P and P.alive and P.char and not P.vehicle and G.P[P.pl] == P then   -- 无人机：在终端前直接拿出平板接管，不用走到跑道上
      e.resP = nil
      seat(P, e)
    end
    return e
  end

  -- 上飞机：自己队的、离机身够近；有人开的运输直升机还有空座就坐后面
  -- 太阳在哪（客户端 DayNight.lua 隔一会儿报一次 Lighting:GetSunDirection()：服务器不渲染，自己的 Lighting 不跟钟点走）——
  --   飞行中的红外弹看它（irDistract）。各客户端是同一个钟点、同一张图的纬度，报上来的是同一个方向，记最新的就行
  G.ACT.sunDir = function(_, d)
    if typeof(d) ~= "Vector3" then return end
    local m = d.Magnitude
    if m ~= m or m < 0.9 or m > 1.1 then return end
    G.sunDir, G.sunT = d / m, now()
  end
  local enter0 = G.ACT.enterVeh
  G.ACT.enterVeh = function(P, entId)
    local e = type(entId) == "string" and G.entById[entId] or nil
    if not e or not e.air then
      if enter0 then return enter0(P, entId) end
      return
    end
    if not e.alive or e.team ~= P.team or P.vehicle or not P.alive or not P.char then return end
    if not e.driver and G.reservedFor and G.reservedFor(e, P) then return end
    local hrp = P.char:FindFirstChild("HumanoidRootPart")
    if not hrp or (hrp.Position - e.root.CFrame.Position).Magnitude > math.max(e.def.L, e.def.W) * 0.5 + 18 then return end
    if not e.driver then e.resP = nil seat(P, e) return end
    if e.def.transport and #e.pass < (e.def.seats or 1) then seat(P, e, true) end
  end
  -- 重连自己放出去的无人机（收起平板、操作员阵亡后它在原地盘旋；停在地上的也行）：在哪都能连，不用走到飞机旁边
  G.ACT.uavLink = function(P, entId)
    local e = type(entId) == "string" and G.entById[entId] or nil
    if not e or not e.air or not e.alive or not e.def.drone or e.driver or e.team ~= P.team then return end
    if e.opId ~= P.pl.UserId or P.vehicle or not P.alive or not P.char then return end
    seat(P, e)
  end

  ---------------------------------------------------------------- 武器

  local function src(P) return P and { P = P, team = P.team, name = P.pl.DisplayName } or nil end
  local function ignoreOf(e)
    local list = { e.model }
    if e.driver and e.driver.char then table.insert(list, e.driver.char) end
    for _, Q in ipairs(e.pass) do if Q.char then table.insert(list, Q.char) end end
    return list
  end
  local function turnToward(dir, want, maxA)
    local c = math.clamp(dir:Dot(want), -1, 1)
    local a = math.acos(c)
    if a <= maxA or a < 1e-4 then return want end
    local axis = dir:Cross(want)
    if axis.Magnitude < 1e-6 then axis = (math.abs(dir.Y) < 0.9) and dir:Cross(V(0, 1, 0)) or dir:Cross(V(1, 0, 0)) end
    return (CFrame.fromAxisAngle(axis.Unit, maxA) * dir).Unit
  end
  -- 追来袭导弹 / 炸弹（Ents G.shotProxy 的替身）：直接读那发弹现在的位置、速度——替身一步才跟一次，近炸按晚一步的位置算，
  --   接近速度一千多格每秒时差出十几二十格，在爆炸波及圈外面炸了（12-02 aaradar ⑥）
  local function tgtPos(t)
    if not t then return nil end
    if t.decoy then return t.pos end
    local sh = t.shot
    if sh and t.alive and not sh.killed and not sh.gone and sh.pos then return sh.pos end
    if t.alive and t.root and t.root.Parent then return t.root.CFrame.Position end
    return nil
  end
  local function tgtVel(t)
    if t and t.decoy then return t.vel end
    local sh = t and t.shot
    if sh and sh.vel then return sh.vel end
    return (t and t.vel) or V()
  end
  -- 激光照射（用户 12-01「把吊舱瞄准给做了」，照战雷：激光弹要吊舱一直照着）：开飞机的客户端每 0.1 秒报一次照射点（Fly.lua 吊舱瞄准：
  --   吊舱锁着的车 / 地面点，或者没开吊舱时锁着的目标；转角、遮挡、距离客户端先查过）。服务器再查一遍：离飞机 LASE_R 以内、中间没有地形挡着；
  --   报了车的 id 就按服务器上车的真位置照（车在动也照得准）。0.35 秒没再报 = 不照了。激光弹（guide = "laser"）只往这一点飞（laseOf）
  local LASE_R = 26000
  local laseRay = RaycastParams.new()
  laseRay.FilterType = Enum.RaycastFilterType.Include
  laseRay.FilterDescendantsInstances = { workspace.Terrain }
  local function lase(e, p, id)
    if typeof(p) ~= "Vector3" or p.X ~= p.X or p.Magnitude > 1e6 then
      e.lase = nil
      return
    end
    local o = e.root.CFrame.Position
    local to = p - o
    if to.Magnitude > LASE_R then e.lase = nil return end
    local tg = (type(id) == "string") and G.entById[id] or nil
    if tg and (not tg.alive or not tg.root or (tg.root.CFrame.Position - p).Magnitude > 90) then tg = nil end
    local tn = now()
    -- 地形挡着：每 0.3 秒查一次（一条射线），挡着就不认
    if not e.lase or tn - (e.laseLos or 0) > 0.3 then
      e.laseLos = tn
      local hit = workspace:Raycast(o, to, laseRay)
      e.laseBlocked = hit ~= nil and (hit.Position - p).Magnitude > 20
    end
    if e.laseBlocked then e.lase = nil return end
    -- 烟幕（12-04，照战雷：激光穿不过烟幕）：照射器到照射点中间隔着烟团，光斑打不到目标上（smoked）——半主动激光的导引头就没有光斑可看，
    --   对方的激光告警也不响；驾束弹（旋风）不看光斑、只跟光束，目标那头有烟不碍事（论坛实测），所以这一条报告照样留着
    local smoked = G.smokeBlocks ~= nil and G.smokeBlocks(o, p) == true
    if smoked then G.laseSmoked = (G.laseSmoked or 0) + 1 end   -- 测试用
    e.lase = { p = p, tgt = tg, t = tn, o = o, smoked = smoked }
    -- 被照的车带激光告警：一照上就报（战雷：照射一开告警器就响，不用等导弹飞近）。没报车的 id 时找照射点旁边 14 格以内的敌车
    if G.lwsPing and not smoked and tn >= (e.lasePingT or 0) then
      e.lasePingT = tn + 0.5
      local vt = tg
      if not vt then
        for _, v in ipairs(G.vehicles or {}) do
          if v.alive and v.root and v.team ~= e.team and (v.root.CFrame.Position - p).Magnitude < 14 then vt = v break end
        end
      end
      if vt and vt.team ~= e.team and vt.def and not vt.air then G.lwsPing(vt, o) end
    end
  end
  -- 这枚弹的发射机现在照着哪（没在照返回 nil）：报了车的按车的真位置
  -- 来袭导弹告警（12-02 晚）：红外弹只有装了导弹逼近告警（AD.MAWS）的飞机才知道；雷达 / 指令制导的照旧（雷达告警器收得到制导雷达）
  function G.mslWarn(tg, shId, wid)
    if not (tg and tg.driver and tg.driver.pl) then return end
    local w = AD.W[wid or ""]
    if w and (w.seeker == "ir" or w.guide == "ir") then
      local dd = tg.def
      if not (dd and (AD.MAWS[dd.id] or AD.MAWS[dd.like or ""])) then return end
    end
    G.R.Drive:FireClient(tg.driver.pl, { op = "rwr", id = shId, w = wid })
  end
  -- 返回：照射点、照着的车（没有 nil）、照射器离照射点多远（格）、照射器在哪、光束被烟幕挡在半路（光斑没打到那一点上）
  local function laseOf(s)
    local e = s.byEnt and G.entById[s.byEnt]
    local L = e and e.alive and e.lase
    if not L or now() - L.t > 0.35 then return nil end
    local o = (e.root and e.root.CFrame.Position) or L.o
    if L.tgt and L.tgt.alive and L.tgt.root and L.tgt.root.Parent then
      local tp = L.tgt.root.CFrame.Position
      return tp, L.tgt, (tp - o).Magnitude, o, L.smoked == true
    end
    return L.p, nil, (L.p - o).Magnitude, o, L.smoked == true
  end
  -- 半自动指令弹的瞄准线（12-05 照战雷：陶式、HOT、突击、攻击、红箭-8 跟着瞄准具的十字走，不是打出去自己找目标）：
  --   自己的指令弹在飞时，客户端每 0.1 秒报一次瞄准点（Fly.lua：吊舱的瞄准点 / 按 Y 跟踪着的车 / 准心对着的地方；转角、遮挡客户端查过）。
  --   不是激光：不触发激光告警、目标那头的烟不碍事；0.35 秒没再报 = 瞄准线断了
  local function sight(e, p, id)
    if typeof(p) ~= "Vector3" or p.X ~= p.X or p.Magnitude > 1e6 then
      e.sight = nil
      return
    end
    if (p - e.root.CFrame.Position).Magnitude > LASE_R then e.sight = nil return end
    local tg = (type(id) == "string") and G.entById[id] or nil
    if tg and (not tg.alive or not tg.root or (tg.root.CFrame.Position - p).Magnitude > 90) then tg = nil end
    e.sight = { p = p, tgt = tg, t = now() }
  end
  -- 这枚指令弹的发射机现在瞄着哪：瞄准点、瞄着的车（没有 nil）、瞄准具在哪；没在瞄返回 nil
  local function sightOf(s)
    local e = s.byEnt and G.entById[s.byEnt]
    local L = e and e.alive and e.sight
    if not L or now() - L.t > 0.35 then return nil end
    local o = e.root.CFrame.Position
    if L.tgt and L.tgt.alive and L.tgt.root and L.tgt.root.Parent then return L.tgt.root.CFrame.Position, L.tgt, o end
    return L.p, nil, o
  end
  G.airSight = sight   -- 测试用
  -- 弹上的导引头到光斑中间有没有地形挡着（0.3 秒查一次，一条射线；同 lase 里照射器那一条）
  local function seekerLos(s, sp)
    if (s.losT or -1) > s.age then return s.losOk ~= false end
    s.losT = s.age + 0.3
    local to = sp - s.pos
    local hit = workspace:Raycast(s.pos, to, laseRay)
    s.losOk = not (hit ~= nil and (hit.Position - sp).Magnitude > 20)
    return s.losOk
  end
  -- 激光弹的状态变了告诉客户端（平显上那一行：惯性 IOG / 跟踪 TRK / 丢失；惯性的带上它飞向的那一点，客户端算还有几秒到）
  local function lsrSet(s, m)
    if s.lsr == m then return end
    s.lsr = m
    if s.id then G.fx({ k = "shotLsr", id = s.id, m = m, p = (m == "iog") and s.iogPt or nil }) end
  end
  G.airLaseOf = laseOf   -- 测试用
  G.airLase = lase       -- 测试用

  -- 导弹：助推到额定速度、之后慢慢减速；比例导引（带提前量）、过载有限；导引头看不到目标就丢失；近炸
  -- 主动雷达弹（霹雳-15、AIM-120……；战雷式，用户 11-24 夜：「雷达扫描图……为雷达锁定式导弹提供引导，所以也有 39 机动的这种说法」）：
  --   离目标远时靠发射机的雷达跟踪（数据链）——发射机得一直跟着它（客户端 STT 每半秒报 lockOn → e.radarTgt / e.radarT；边扫边跟每扫一帧报一次，
  --   带 e.radarTws = 一帧几秒，数据链多等这么久），断了就往最后估的拦截点飞（惯导）；
  --   近到 w.act 自己开导引头：只看弹头前方 40°；目标相对地面的速度在视线上的分量小于 w.notch（侧着飞、把导弹放在 3 / 9 点：置零）超过半秒就丢；
  --   开了导引头以后也会被箔条骗（flare 里）。开机以后目标重新进视场、不置零了还能再咬上
  local function arhStep(s, dt)
    local w, ref = s.w, s.ref
    if not ref then return end
    if not ref.alive or not ref.root then
      s.ref = nil
      return
    end
    local rp = ref.root.CFrame.Position
    local dist = (rp - s.pos).Magnitude
    if not s.active and dist > w.act then
      local sh = s.byEnt and G.entById[s.byEnt]
      local dl = sh ~= nil and sh.alive and sh.radarTgt == ref.id and now() - (sh.radarT or -9) < 1.3 + (sh.radarTws or 0)
      s.dl = dl
      if dl then
        if s.tgt ~= ref and not (s.tgt and s.tgt.decoy) then s.tgt, s.tgId, s.aimPt = ref, ref.id, nil end
      elseif s.tgt == ref then   -- 数据链断了：往最后估的拦截点飞
        local tgo = dist / math.max(s.vel.Magnitude, 1)
        s.tgt, s.tgId = nil, nil
        s.aimPt = rp + tgtVel(ref) * math.min(tgo, 6)
        G.fx({ k = "shotFix", id = s.id, ts = workspace:GetServerTimeNow(), p = s.pos, v = s.vel, lost = true })
      end
      return
    end
    if not s.active then
      G.fx({ k = "shotAct", id = s.id })   -- 导引头开机：告诉客户端（雷达屏上这发弹的数据链虚线变实线，WtFlight / Radar.lua）
      -- 边扫边跟打出去的（发射时对方的告警器不知道）：导引头开机这时候才报「导弹来袭」
      if s.rwrLate then G.mslWarn(ref, s.id, s.rwrLate) end
      s.rwrLate = nil
    end
    s.active = true
    if s.tgt and s.tgt.decoy then return end   -- 被箔条骗走了
    local los = (rp - s.pos) / math.max(dist, 1)
    local fov = s.vel.Magnitude > 1 and s.vel.Unit:Dot(los) > math.cos(math.rad(40))
    local notched = math.abs(tgtVel(ref):Dot(los)) < (w.notch or 50) and dist > 250
    s.notched = notched
    -- 12-08：导引头看不看得见按目标这一刻的 RCS——开机距离 w.act 是对 5 m² 说的；隐身机（迎头、没挂外挂、弹舱关着）要飞得更近才咬得上，
    --   咬上之前有数据链就照旧按发射机的跟踪飞，没有就往估的拦截点飞（同置零）
    local seeR = w.act * G.rcsK(ref, s.pos, "X")
    s.faint = dist > seeR and dist > 250
    if fov and not notched and s.faint then
      local sh = s.byEnt and G.entById[s.byEnt]
      local dl = sh ~= nil and sh.alive and sh.radarTgt == ref.id and now() - (sh.radarT or -9) < 1.3 + (sh.radarTws or 0)
      if dl then
        if s.tgt ~= ref and not (s.tgt and s.tgt.decoy) then s.tgt, s.tgId, s.aimPt = ref, ref.id, nil end
        return
      end
      fov = false
    end
    if fov and not notched then
      s.notchT = 0
      if s.tgt ~= ref then s.tgt, s.tgId, s.aimPt = ref, ref.id, nil end   -- 开机咬上 / 重新咬上
    else
      s.notchT = (s.notchT or 0) + dt
      if s.tgt == ref and s.notchT > 0.5 then
        s.tgt, s.tgId = nil, nil
        s.aimPt = rp + tgtVel(ref) * 0.5
        G.fx({ k = "shotFix", id = s.id, ts = workspace:GetServerTimeNow(), p = s.pos, v = s.vel, lost = true })
      end
    end
  end
  G.airArhStep = arhStep   -- 测试用
  -- 半主动雷达弹（12-05 照战雷：「发射以后发射机的雷达要一直锁着目标」——AIM-7、R-27R / ER、阿斯派德、R-98MR）：
  --   发射机的雷达单目标跟踪着它（客户端 STT 每半秒报一次 lockOn；边扫边跟不算照射）——导引头才有回波可跟；
  --   照射断了（解锁、被置零 / 地杂波甩掉、发射机没了）0.6 秒：导引头丢目标——带惯导的（卡上写 SARH+IOG+DL：R-27R / ER）朝最后估的拦截点飞，
  --   别的直飞；照射回来、目标还在弹头前面 60° 以内：重新接上。
  --   卡上的 Lock range（导引头截获距离：R-27R 25 公里、AIM-7F 80 公里）：比它远时导引头看不见回波，带惯导 + 数据链的照样朝目标飞，别的要等飞近
  local function sarhStep(s, dt)
    local w, ref = s.w, s.sref
    if not ref then return end
    if not ref.alive or not ref.root then
      s.sref = nil
      return
    end
    local sh = s.byEnt and G.entById[s.byEnt]
    local lit
    if s.cmdSam then
      -- 防空车的指令 / 驾束弹（铠甲 95Ya6、红旗-17、FK-2000、ADATS；12-05 照战雷资料卡的制导方式）：火控得一直跟踪着目标
      --   （客户端 AaFcs.lua 每 0.3 秒报 samTrack），断了一秒弹就失控；重新跟上、目标还在弹头前面——接回来
      lit = sh ~= nil and sh.alive and sh.samTrkId == ref.id and workspace:GetServerTimeNow() - (sh.samTrkT or -9) < 1.0
    else
      lit = sh ~= nil and sh.alive and sh.radarTgt == ref.id and sh.radarTws == nil and now() - (sh.radarT or -9) < 1.3
    end
    local rp = ref.root.CFrame.Position
    local dist = (rp - s.pos).Magnitude
    s.lit = lit
    -- 12-08：截获距离（卡上的 Lock range，对 5 m²）按目标这一刻的 RCS（从弹这儿看；导引头收的是发射机照过去的回波，X 波段）
    local lockR = w.seekLock and (w.seekLock * G.rcsK(ref, s.pos, "X")) or math.huge
    if lit and (w.iog or dist <= lockR) then
      s.unlitT = nil
      if s.tgt ~= ref and not (s.tgt and s.tgt.decoy) then
        local dir = s.vel.Magnitude > 1 and s.vel.Unit or nil
        if not dir or dir:Dot((rp - s.pos) / math.max(dist, 1)) > math.cos(math.rad(60)) then
          s.tgt, s.tgId, s.aimPt = ref, ref.id, nil
          G.fx({ k = "shotFix", id = s.id, ts = workspace:GetServerTimeNow(), p = s.pos, v = s.vel })
        end
      end
    elseif s.tgt == ref then
      s.unlitT = (s.unlitT or 0) + dt
      if s.unlitT > 0.6 then
        s.tgt, s.tgId = nil, nil
        s.aimPt = w.iog and (rp + tgtVel(ref) * math.min(dist / math.max(s.vel.Magnitude, 1), 6)) or nil
        G.fx({ k = "shotFix", id = s.id, ts = workspace:GetServerTimeNow(), p = s.pos, v = s.vel, lost = true })
      end
    end
  end
  G.airSarhStep = sarhStep   -- 测试用

  -- 红外导引头从 from 看 t 这一架，看不看得见（12-05 照战雷资料卡：后半球 / 全向的截获距离、目标开没开加力——AirDefs.irRange）；
  --   slack：服务器复核客户端的锁定时放宽一点（两边的位置差一两帧）。来袭导弹 / 炸弹的替身（没有型号表）不按这条卡
  local function irSees(w, from, t, slack)
    if not (t and t.root) then return false end
    if not t.def then return true end
    local to = t.root.CFrame.Position - from
    local dist = to.Magnitude
    if dist < 1 then return true end
    local thr = t.model and t.model:GetAttribute("Thr") or nil
    return dist <= AD.irRange(w, t.root.CFrame.LookVector:Dot(to / dist), thr, AD.irK(t.def)) * (slack or 1)
  end
  G.airIrSees = irSees   -- 地空弹（Armor.lua）、测试也用

  -- 不锁就打出去的导弹自己找目标（用户 11-28 夜「然后有的导弹不需要雷达锁定就能发射吧」，照战雷）：
  --   主动雷达弹（w.act：AIM-120、R-77、霹雳-12 / 15……）——「疯狗」：先直飞，1.5 秒后开导引头，咬弹头前方 40°、开机距离 1.3 倍以内
  --   第一个看得见的敌机（侧着飞、把它放在 3 / 9 点的置零看不见）；咬上以后跟有锁发射的一样（开了机的导引头、会被箔条骗、会丢）
  --   红外弹——0.4 秒起盯着弹头前方 12°（旧式不能离轴的 5°）、射程以内最近的敌机
  --   半主动雷达弹（R-27R / ER）要发射机的雷达一直照着：没锁不让打（客户端拦着）
  local function searchFor(s)
    local w = s.w
    local dir = s.vel.Magnitude > 1 and s.vel.Unit or V(0, 0, -1)
    local arh = s.search == "arh"
    local cosA = math.cos(math.rad(arh and 40 or (w.caged and 5 or 12)))
    -- 12-05 照战雷资料卡：主动弹的导引头看 w.act 那么远（战雷一律 16 公里）；红外弹看不看得见按方位、加力算（irSees）
    local rng = arh and ((w.wt and w.act) or math.max(w.act or 2600, 1500) * 1.3) or (w.range or 1900) * 1.1
    local best, bs = nil, math.huge
    for _, t in ipairs(G.ents or {}) do
      -- 红外弹不分敌我（战雷官方：导引头咬任何够强的热源，友机也算）——只有发射机自己不算；主动雷达弹照旧只找敌机
      if t.alive and t.air and (t.team ~= s.team or (not arh and t.id ~= s.byEnt)) and t.root and t.root.Parent then
        local to = t.root.CFrame.Position - s.pos
        local dist = to.Magnitude
        if dist > 50 and dist < rng then
          local u = to / dist
          local c = dir:Dot(u)
          local seen = c > cosA and not (arh and dist > 250 and math.abs(tgtVel(t):Dot(u)) < (w.notch or 50))
          if seen and not arh and w.lockR then seen = G.airIrSees(w, s.pos, t) end
          if seen then
            local sc = (1 - c) * 6 + dist / rng
            if sc < bs then best, bs = t, sc end
          end
        end
      end
    end
    return best
  end
  G.airSearchFor = searchFor   -- 测试用

  -- 太阳、别的飞机把飞行中的红外弹引走（12-05 照战雷官方「Infrared Missiles in War Thunder」，数和说明见 AirDefs.IR.sun / swap / fov）：
  --   · 太阳在目标背后（导引头看目标的方向离太阳不到这一型的 minAngleToSun）：改追太阳——朝太阳直飞到制导时间结束，不再回头
  --     （太阳方向 G.sunDir 是客户端报上来的：服务器不渲染，自己的 Lighting 不跟钟点走；没人报过就不算这一条）
  --   · 导引头视场里另一架信号更强的飞机（更近 / 开着加力 / 拿喷口对着弹），不分敌我：改追它
  local function irDistract(s, w)
    local t = s.tgt
    local to = t.root.CFrame.Position - s.pos
    local d = to.Magnitude
    if d < 1 then return end
    local u = to / d
    local sd = G.sunDir
    if sd and sd.Y > 0.03 and now() - (G.sunT or -1e9) < 180 and u:Dot(sd) > math.cos(math.rad(AD.sunAngle(w, s.wid))) then
      s.tgt, s.tgId, s.search, s.sun = nil, nil, nil, true
      s.aimPt = s.pos + sd * 1e6
      G.fx({ k = "shotFix", id = s.id, ts = workspace:GetServerTimeNow(), p = s.pos, v = s.vel, lost = true })
      return
    end
    local cc = AD.IRCCM[s.wid or ""]
    local cosF = math.cos(math.rad((type(cc) == "number") and cc or AD.IR.fov))
    local best = nil
    local bs = AD.irRange(w, t.root.CFrame.LookVector:Dot(u), t.model and t.model:GetAttribute("Thr"), AD.irK(t.def)) / d * AD.IR.swap
    for _, o in ipairs(G.ents or {}) do
      if o ~= t and o.alive and o.air and o.id ~= s.byEnt and o.root and o.root.Parent then
        local to2 = o.root.CFrame.Position - s.pos
        local d2 = to2.Magnitude
        if d2 > 30 then
          local u2 = to2 / d2
          if u2:Dot(u) > cosF then
            local sig = AD.irRange(w, o.root.CFrame.LookVector:Dot(u2), o.model and o.model:GetAttribute("Thr"), AD.irK(o.def)) / d2
            if sig > 1 and sig > bs then best, bs = o, sig end   -- sig > 1：在导引头看得见它的距离以内
          end
        end
      end
    end
    if best then
      s.tgt, s.tgId, s.swapped = best, best.id, (s.swapped or 0) + 1
      G.fx({ k = "shotFix", id = s.id, ts = workspace:GetServerTimeNow(), p = s.pos, v = s.vel })
    end
  end

  local function guideMissile(s, dt)
    -- 抛射（用户 11-25「部分直升机我记得发射导弹是抛射」「或许不止直升机」）：弹舱、机身半埋挂点的中距弹被弹射器推出去，
    --   直升机的筒射防空弹（毒刺、天燕-90、针-V、西北风）先被抛射药推出发射筒——往下掉 ejT 秒、离开飞机，发动机才点火、开始制导
    if s.ejT and (s.ejAge or 0) < s.ejT then
      s.ejAge = (s.ejAge or 0) + dt
      s.vel += V(0, -GRAV, 0) * dt
      s.vel = s.vel * (1 - 0.04 * dt)
      if s.ejAge >= s.ejT then
        -- 垂直冷发射的（红旗-17，Armor.lua 发射时带 tilt）：弹到空中、点火之前，弹上的燃气发生器先把弹体扳向目标（真弹就是这样）——
        --   12-05 照战雷的卡飞以后刚点火那一两秒过载很小（过载按速度²），不扳的话朝天飞出去再也拐不回来，一两公里内的都打不着
        if s.tilt then
          local tp0 = tgtPos(s.tgt)
          if tp0 and (tp0 - s.pos).Magnitude > 1 then
            local to = (tp0 - s.pos).Unit
            s.vel = to * math.max(s.vel.Magnitude, 1)
            s.ax = to
          end
        end
        G.fx({ k = "shotIgn", id = s.id })   -- 客户端：这时候才喷火、拖烟
      end
      s.fixT = (s.fixT or 0) + dt
      if s.fixT > 0.15 then
        s.fixT = 0
        G.fx({ k = "shotFix", id = s.id, ts = workspace:GetServerTimeNow(), p = s.pos, v = s.vel })
      end
      return false
    end
    s.age += dt
    local w = s.w
    if w.seeker == "radar" and w.act and s.ref then arhStep(s, dt) end
    if s.sref then sarhStep(s, dt) end
    -- 暂停制导（AIM-9M 那一类抗干扰，flare 里起的头）：这一会儿不看导引头，朝「飞机照原来的速度该到的地方」飞；
    --   时间到了看飞机还在不在那个方向上（suspFov 度以内）——在就接着追，被机动甩开了就丢（之后直飞、到制导时间自毁）
    local su = s.susp
    if su then
      su.t -= dt
      su.age += dt
      local pred = su.p0 + su.v0 * su.age
      if su.t > 0 then
        s.tgt, s.aimPt = nil, pred
      else
        s.susp = nil
        local ref = su.ref
        local ok = false
        if ref.alive and ref.root then
          local a = (ref.root.CFrame.Position - s.pos)
          local b = (pred - s.pos)
          ok = a.Magnitude > 1 and b.Magnitude > 1 and a.Unit:Dot(b.Unit) >= math.cos(math.rad(AD.FLARE.suspFov))
        end
        if ok then
          s.tgt, s.tgId, s.aimPt = ref, ref.id, nil
        else
          s.tgt, s.tgId, s.aimPt = nil, nil, nil
          G.fx({ k = "shotFix", id = s.id, ts = workspace:GetServerTimeNow(), p = s.pos, v = s.vel, lost = true })
        end
      end
    end
    -- 红外弹（空空、红外地空）：太阳 / 别的飞机会把它引走（irDistract）；刚出架那一下不看（0.3 秒：还没离开载机）
    if w.seeker == "ir" and (w.kind == "aam" or w.kind == "sam") and s.age > 0.3 then
      local tg0 = s.tgt
      if tg0 and not tg0.decoy and tg0.alive and tg0.root and tg0.air then irDistract(s, w) end
    end
    local spd = s.vel.Magnitude
    local dir = s.vel.Unit
    -- 导弹能量（用户 11-28「导弹能量都搞一下」，照战雷；11-24 夜「不同导弹尾烟 动能 速度都是不一样的」）：
    --   发动机按各型（AirDefs MOTOR 的 mt / dv / pulse）：助推 + 续航（前 35% 猛推、后面顶住阻力）或单推力（整段匀着推）；双脉冲第二次再加一截；
    --     从载机的速度往上加，载机越快弹越快（最多 1.3 倍额定速度）。巡航弹一直开、稳在额定速度
    --   阻力 ∝ v²（满速时每秒掉 bleed 成，各型不一样：大的弹掉得慢；不分高低——用户 11-28「这个不需要引入空气密度差异」）；
    --   重力沿弹道的分量：爬升掉速、俯冲加速；转弯：能拉的过载 ∝ v²、拉得越狠掉得越多（诱导阻力，见下）；
    --   发动机关了、掉到各型的 out（默认 0.3）倍额定速度以下：没能量了——导引头放弃，再过 1 秒自毁（战雷的「导弹能量耗尽」；原来最低 0.22 倍一直飞）
    local motor = AD.motorOn(w, s.age)
    if w.cruise then
      -- 巡航弹往巡航速度上靠；助推那一下多猛按这一型的推力段（冲压的鹰击-91 每秒加两百多米，原来一律每秒 0.8 倍巡航速度）
      local up = (w.thr and w.thr[1] and w.thr[1][2]) or w.speed * 0.8
      spd = spd + math.clamp(w.speed - spd, -w.speed * 0.5 * dt, up * dt)
    else
      if motor then   -- 各型自己的发动机（AirDefs.motorAcc：mt、dv、pulse.dv；用户 11-28「不同导弹的数据要不一样别忘了」）
        spd = spd + AD.motorAcc(w, s.age) * dt
      end
      spd = spd - (w.bleed or 0.12) * w.speed * (spd / w.speed) ^ 2 * dt
      spd = spd - GRAV * dir.Y * dt
      spd = math.min(spd, w.cap and w.speed or w.speed * 1.3)   -- 照战雷资料卡的弹：卡上的最大速度就是封顶（战雷的 endSpeed）
    end
    s.spdK = spd / w.speed   -- 测试用：现在是额定速度的几成
    if not motor and not w.cruise and spd < w.speed * (w.out or 0.3) then   -- 各型自己的「没能量」线（大弹翼面大、低速还能飞）
      s.tgt, s.aimPt = nil, nil   -- 没能量了：导引头放弃
      s.deadT = (s.deadT or 0) + dt
      if s.deadT > 1 then
        G.fx({ k = "boom", p = s.pos, s = 0.5, c = "msl" })   -- 自毁：一小团
        return true
      end
    end
    spd = math.max(spd, 1)
    if s.search and not s.tgt and not s.ref and not s.deadT then   -- 不锁就打出去的：到时候开导引头找（见上面 searchFor）
      if s.age > ((s.search == "arh") and 1.5 or 0.4) then
        s.searchT = (s.searchT or 0) - dt
        if s.searchT <= 0 then
          s.searchT = 0.2
          local found = searchFor(s)
          if found then
            if s.search == "arh" then
              s.ref, s.active = found, true
              G.fx({ k = "shotAct", id = s.id })
            end
            s.tgt, s.tgId, s.search = found, found.id, nil
            G.mslWarn(found, s.id, s.wid)
          end
        end
      end
    end
    if w.guide == "laser" then
      -- 激光弹照战雷（12-04，AirDefs.LASER）：
      --   半主动激光（地狱火、AKD-10、Kh-29L）：导引头看得见发射机打出的光斑（视场以内、够近、中间没有烟幕）才跟——s.lsr = "trk"；
      --     没看见光斑就发射的（loal）先按惯性飞向发射时的瞄准点（"iog"，带漂移），飞行中看见光斑转成跟踪；
      --     跟踪过以后丢了光斑 0.6 秒（关了激光、被山 / 烟幕挡住、光斑出了视场）——"lost"：舵面锁死按弹道掉下去，激光再打开也不会再找
      --   驾束（旋风）：弹尾的接收器跟着光束——发射机一直照着就一直修；光束断了 0.6 秒以后，弹还在光束里（离光束轴线 3° 以内）才接得回来
      local LZ = AD.LASER[s.wid or w.id or ""] or AD.LASER.agm114
      local sp, stg, dLtd, eye, smoked = laseOf(s)
      if LZ.mode == "beam" then
        -- 光束到弹中间隔着烟团：弹尾的接收器收不到（目标那头的烟不管）
        if sp and G.smokeBlocks and G.smokeBlocks(eye, s.pos) then sp, stg = nil, nil end
        if sp and s.lsr == "lost" then
          local ax = (sp - eye)
          local tm = (s.pos - eye)
          if ax.Magnitude < 1 or tm.Magnitude < 1 or ax.Unit:Dot(tm.Unit) < math.cos(math.rad(3)) then sp, stg = nil, nil end
        end
        if sp then
          s.tgt, s.aimPt, s.laseLast = stg, (not stg) and sp or nil, s.age
          lsrSet(s, "trk")
        elseif s.age - (s.laseLast or -9) > 0.6 then
          s.tgt, s.aimPt = nil, nil
          if s.laseLast then lsrSet(s, "lost") end
        end
        s.laseOn = sp ~= nil
      else
        local sees = false
        if sp and not smoked and s.lsr ~= "lost" then
          local axis = (s.age > 0.6) and dir or (sp - s.pos)   -- 刚离轨那一下弹轴还没稳住：不按视场卡
          sees = AD.laserSees(LZ, s.pos, axis, sp, dLtd, s.lsr == "trk") and not (G.smokeBlocks and G.smokeBlocks(s.pos, sp)) and seekerLos(s, sp)
        end
        if sees then
          s.tgt, s.aimPt, s.laseLast = stg, (not stg) and sp or nil, s.age
          lsrSet(s, "trk")
        elseif s.lsr == "trk" then
          if s.age - (s.laseLast or -9) > 0.6 then   -- 丢了一下先按上一个点飞 0.6 秒，再没有就丢了（不再找）
            s.tgt, s.aimPt = nil, nil
            lsrSet(s, "lost")
          end
        elseif s.lsr == "iog" then
          s.tgt, s.aimPt = nil, s.iogPt   -- 惯性段：朝发射时记下的那一点飞
        else
          s.tgt, s.aimPt = nil, nil
        end
        s.laseOn = sees
      end
    end
    if s.saclos then
      -- 半自动指令弹跟着瞄准线：发射机报着瞄准点就朝它修（瞄着车就跟着车）；瞄准线断了 0.6 秒（发射机没了、转出限位、被山挡住），
      --   瞄准具到弹中间隔着烟团（看不见弹尾的信标），或者飞出了卡上的发射距离（导线到头 / 指令够不着）——失控，按弹道掉下去
      local sp, stg, eye = sightOf(s)
      if sp and ((G.smokeBlocks and G.smokeBlocks(eye, s.pos)) or (w.rng and (s.pos - eye).Magnitude > w.rng * 1.02)) then sp, stg = nil, nil end
      if sp then
        s.tgt, s.aimPt, s.sightLast = stg, (not stg) and sp or nil, s.age
      elseif s.age - (s.sightLast or -9) > 0.6 then
        s.tgt, s.aimPt = nil, nil
      end
      s.sightOn = sp ~= nil   -- 测试用
    end
    local t = s.tgt
    if t and t.decoy then t.pos += t.vel * dt t.vel += V(0, -GRAV * 0.4, 0) * dt end
    local tp = tgtPos(t)
    -- 激光制导的弹冲着装了激光告警的坦克去：报警、自动烟幕；烟幕挡住照射点（或 JD-3 把照射干扰掉）就丢了目标（Kit.lua）
    if tp and t and not t.decoy and (w.guide == "laser" or w.guide == "cmd") and G.kitLaser and G.kitLaser(s, t, dt) then   -- 指令制导的问「窗帘-1」红外干扰灯（Kit.lua）
      s.tgt, s.aimPt, t, tp = nil, nil, nil, nil
    end
    if not tp then
      s.tgt, t = nil, nil
      tp = s.aimPt
    end
    -- 抬高弹道（AirDefs 的 loft，度；12-03 用户「你去查询一下每个导弹的轨迹」）：地狱火、AKD-10 这类先往目标上方爬、末段压下来打顶——
    --   中段朝「目标正上方」的一个点飞：抬高角 × 剩下的水平距离，越近抬得越少；进了末段（剩发射时水平距离的 38%、且不小于一公里）直指目标。
    --   一公里多以内的近距离不抬。引信、导引头看不看得见还是按真目标算（下面 tp）；导引朝 tpG 飞
    local tpG = tp
    if tp and w.loft and not (t and t.decoy) then
      local r0 = tp - s.pos
      local hd = math.sqrt(r0.X * r0.X + r0.Z * r0.Z)
      s.loftR0 = s.loftR0 or hd
      local endD = math.max(1000 * AD.M, s.loftR0 * 0.38)
      if s.loftR0 > endD * 1.25 and hd > endD then
        local k = math.clamp((hd - endD) / math.max(s.loftR0 - endD, 1), 0, 1)
        tpG = tp + V(0, math.tan(math.rad(w.loft)) * hd * math.sqrt(k), 0)
        s.lofting = true
      else
        s.lofting = nil
      end
    end
    -- 按物理飞（用户 11-29「导弹运动不连贯 缺乏物理引擎」「玩家利用物理特征让直升机抬头，导弹根据物理轨迹运动」）：
    --   速度沿弹体（上面已经按推力、阻力、重力沿弹道那份算好 spd）；方向不再直接「转向目标」——
    --   重力垂直于弹体的那份一直把弹道往下压（没导引的弹就是一条下坠的弧线），导引头算出的横向过载（比例导引 N = 4，外加托住重力的那份）
    --   把它拉回来，过载有上限（∝ v²，掉了速拉不动）；一步 0.1 秒切成几小步积分，弹道是顺的曲线、不再一段段折线。
    --   出筒 / 弹射的方向、速度本来就跟着载机的姿态（fireStore）：直升机抬头打，弹就往上飞，再按物理弧下来找目标
    local lost = false
    local fuseHit = nil
    if tp then
      local rel = tp - s.pos
      local dist = rel.Magnitude
      if dir:Dot(rel.Unit) < math.cos(math.rad(75)) and s.age > 0.6 then   -- 导引头看不到了：丢失目标（之后只剩重力，按弧线掉下去）
        s.tgt, s.aimPt, t, tp = nil, nil, nil, nil
        lost = true
      else
        local fuse = 8 + ((t and not t.decoy and t.root) and math.min(14, t.root.Size.Magnitude * 0.18) or 0)
        -- 12-06（用户「一旦我直升机导弹命中一次目标后再命中就不显示了」）：对地导弹（地狱火、旋风、攻击、红箭……）打地面目标 / 地面的点是碰炸——
        --   撞上车由 Ents.lua 的射线交给 G.wtShellHit 按穿深判（破甲射流、击穿 / 未击穿、X 光，每一发都有命中提示），撞地就地爆炸。
        --   原来一律近炸：离车中心四五米就在半空炸了，走的是近炸那条路（只算冲击波、破片，破甲战斗部的穿深没用上）——
        --   重坦克第一发炸坏履带、观瞄，后面几发什么新东西都没炸坏，就连「命中」都不报。打飞机、诱饵弹、来袭弹药照旧近炸
        local contact = w.kind == "agm" and not (t and (t.air or t.decoy or t.shot))
        if contact then fuse = -1 end
        -- 这一步里离目标最近是多远（导弹、目标都在动）：导弹一步四五十格，只看步头会从近炸圈里穿过去
        local dvR = dir * spd - tgtVel(t)
        local relM = s.pos - tp
        local tt = math.clamp(-relM:Dot(dvR) / math.max(dvR:Dot(dvR), 1e-6), 0, dt)
        local dmin = (relM + dvR * tt).Magnitude
        if dist < fuse or dmin < fuse then
          -- 炸点：两者最近那一刻导弹相对目标在哪，摆到目标现在的位置旁边。12-05：原来摆在「导弹那一刻的世界位置」——可那一刻目标也往前走了
          --   （每秒两百米横飞的靶机一步走二十米），G.explode 按目标这一步开头的位置算波及，炸点离它十几米、算不上（红旗-17 打四公里外横飞的靶机：
          --   引信明明响了，一点血不掉）。导弹照战雷的速度飞（一步七八十米）以后这个差就大了
          fuseHit = (dist < fuse) and s.pos or (tp + relM + dvR * tt)
        end
      end
    end
    if fuseHit then
      if t and t.decoy then G.fx({ k = "boom", p = fuseHit, s = 0.6, c = "msl" }) return true end
      -- 追的是来袭导弹 / 炸弹（替身）：近炸判在两弹最近的那一刻（离它不到引信距离）——直接算打掉。
      --   接近速度一千多格每秒，一步里两弹已经错开二十来格，等 G.explode 按步末的位置找波及就漏了（12-02 aaradar ⑥）
      if t and t.shot and G.killShot then G.killShot(t.shot, fuseHit, s.src) end
      G.explode(fuseHit, w, s.src)
      return true
    end
    -- 升力 ∝ v²：慢了拉不动。照战雷资料卡的弹：到 w.vG（低空约 2.2 马赫）就拉得满卡上的过载，再快也不超过它
    local kq = (spd / math.max(w.vG or w.speed, 1)) ^ 2
    if w.vG then kq = math.min(kq, 1) end
    local aMax = (w.g or 30) * GRAV * kq
    -- 推力矢量（燃气舵：R-73、R-74、AIM-9X、霹雳-10；12-01 夜「导弹机动性……平衡」）：发动机烧着的时候额外 tvc G，不靠气流——刚出架还慢也拉得动；烧完就没了
    if w.tvc and motor then aMax = aMax + w.tvc * GRAV end
    -- 刚点火、还慢（不到额定速度三成；用户 11-30「导弹是要从 0 加速飞出去的」——悬停的直升机打出去就是从 0 开始）：
    --   弹体还朝着发射时的方向（这么慢没有气流把它扳过来），推力顺着弹体推，重力只让弹道垂一点（推力十几 g 对 1 g：垂三五度）——
    --   不按「速度方向 = 弹体」算（那样几格每秒的时候重力一帧就把弹头扳下去好几度，悬停打出去直接栽地上）；这段也不制导（拉不动）
    --   照战雷资料卡的弹 w.speed 是封顶速度（比原来的额定速度高）：这条线不超过 120 米 / 秒，喷气机上打出去的不走这一段
    local hold = s.ax ~= nil and motor and spd < (w.cap and math.min(w.speed * 0.3, 120 * AD.M) or w.speed * 0.3)
    if s.ax and not hold then s.ax = nil end
    local kStab = (s.age < 0.25) and 0.4 or 1   -- 刚出架先稳一下
    local tv = tgtVel(t)
    local N = w.pn or 4
    local SUB = 4
    local h = dt / SUB
    local vel = dir * spd
    local pos = s.pos
    local aUsed = V()
    for i = 1, SUB do
      local tsub = (i - 1) * h   -- 这一小步时目标走到哪了
      local d1 = hold and s.ax or vel.Unit
      local gPerp = V(0, -GRAV, 0) - d1 * (-GRAV * d1.Y)   -- 重力垂直于弹体的那份（沿弹体的那份已经算在速度里）
      local aLat = V()
      if hold then
        vel = (s.ax * math.max(AD.motorAcc(w, s.age), GRAV) + gPerp).Unit * vel.Magnitude   -- 顺着推力 + 重力的合力走
      elseif tp then
        local r = tpG + tv * tsub - pos
        local vr = tv - vel
        local Om = r:Cross(vr) / math.max(r:Dot(r), 1)   -- 视线的转动角速度
        aLat = Om:Cross(vel) * N - gPerp                 -- 比例导引 + 托住重力
        -- 偏得多（出筒方向离目标十几度以上：直升机抬着头打、目标在侧面）：比例导引只认视线转得多快，远处的目标视线几乎不转、
        --   弹会懒得拐（2.5 秒才拐二十来度）——这时按「离提前量点偏了多少度」再加一份往那边拉的：偏 10° 以上按满的拉（还是受上面过载上限管，
        --   刚出筒速度低拉不动），2° 以内只剩比例导引。提前量点 = 目标照现在的速度飞到相遇那时的位置（最多算 4 秒），跟比例导引不打架
        local clos = math.max((vel - tv):Dot(r.Unit), spd * 0.3)
        local lead = r + tv * (math.min(r.Magnitude / clos, 4) * 0.95)
        local lu = lead.Unit
        local cosL = math.clamp(d1:Dot(lu), -1, 1)
        local ang = math.acos(cosL)
        local wP = math.clamp((ang - math.rad(2)) / math.rad(8), 0, 1)
        if wP > 0 then
          local side = lu - d1 * cosL
          if side.Magnitude > 1e-4 then aLat = aLat + side.Unit * (spd * 2 * ang * wP) end
        end
        aLat = aLat - d1 * aLat:Dot(d1)                  -- 只要垂直于弹体的（不管推力）
        local cap = aMax * kStab
        if aLat.Magnitude > cap then aLat = aLat.Unit * cap end
      end
      local acc = hold and V() or (aLat + gPerp)
      local sp = vel.Magnitude
      vel = vel + acc * h
      vel = vel.Unit * sp   -- 横向的力只改方向（速度大小上面按能量算好了）
      pos = pos + vel * h
      aUsed = acc
    end
    -- 诱导阻力：拉过载也掉能量（满过载转弯时每秒掉 0.15 × 满过载；用户 11-28「导弹能量」）
    local aL = aUsed.Magnitude
    if tp then spd = math.max(1, spd - 0.15 * aL * aL / ((w.g or 30) * GRAV) * dt) end
    s.vel = vel.Unit * spd
    s.acc = aUsed   -- 客户端按它接着预测（shotFix 带过去）
    if lost then G.fx({ k = "shotFix", id = s.id, ts = workspace:GetServerTimeNow(), p = s.pos, v = s.vel, lost = true }) end
    -- 客户端画的弹按服务器的位置校一下：每 0.1 秒（原来 0.3 秒，中间猜错了就一顿一顿往回拽），带上加速度（客户端照它接着弯）
    s.fixT = (s.fixT or 0) + dt
    if s.fixT >= 0.099 then
      s.fixT = 0
      G.fx({ k = "shotFix", id = s.id, ts = workspace:GetServerTimeNow(), p = s.pos, v = s.vel, a = s.acc })
    end
    return false
  end
  G.airGuideMissile = guideMissile   -- 地面车的地空导弹也按这套飞（Armor.lua：铠甲-S1 的 57E6）
  -- 炸弹：真实重力；制导炸弹算还要多久落地，往目标方向改水平速度（带翼的滑得远）
  local function guideBomb(s, dt)
    s.age += dt
    s.vel += V(0, -GRAV, 0) * dt
    s.vel = s.vel * (1 - 0.02 * dt)
    if s.w.guide == "laser" then
      -- 激光制导炸弹（GBU-12、雷石-2）照战雷（12-04，AirDefs.LASER）：导引头顺着弹的速度方向看、不扫描，光斑进了视场（±15°）、
      --   而且够近才截获——照射器离目标越远光斑越暗、截获得越晚（3.7 公里照射 3.7 公里截获，10 公里照射只有一公里多，保底 610 米）；
      --   没截获之前就是一枚普通炸弹（所以要投得准）；截获以后丢了光斑按抛物线掉，光斑回到视场里还能再截获（估：宝石路的导引头不记状态）
      local LZ = AD.LASER[s.wid or s.w.id or ""] or AD.LASER.gbu12
      local sp, _, dLtd, _, smoked = laseOf(s)
      local sees = sp ~= nil and not smoked and s.vel.Magnitude > 1 and AD.laserSees(LZ, s.pos, s.vel, sp, dLtd, s.lsr == "trk")   -- 截获以后按云台限位（gim：宝石路 III；没写的同视场）
        and not (G.smokeBlocks and G.smokeBlocks(s.pos, sp)) and seekerLos(s, sp)
      if sees then
        s.aimPt, s.laseLast = sp, s.age
        lsrSet(s, "trk")
      elseif s.age - (s.laseLast or -9) > 0.6 then   -- 丢了一下（漏了一次报告、遮挡判断闪一下）先按上一个照射点飞 0.6 秒，再没有才按抛物线掉
        s.aimPt = nil
        if s.lsr == "trk" then lsrSet(s, "lost") end
      end
      s.tgt = nil
      s.laseOn = sees
    end
    local tp = tgtPos(s.tgt) or s.aimPt
    if s.w.guided and tp and s.age > 0.4 then
      local h = s.pos.Y - tp.Y
      local vy = -s.vel.Y
      -- 落地时间：h = vy·t + ½g·t²（vy 往下为正）→ t = (−vy + √(vy² + 2gh)) / g。原来写成 (+vy + …)：往下掉得越快多算越多（掉到后半段多算二十几秒），
      --   导引以为时间还多、一直减横向速度，激光弹 / 卫星弹都投近（测试 tgp.lua：离车 7936 格投，落在车前 1883 格）
      local tFall = (-vy + math.sqrt(math.max(0, vy * vy + 2 * GRAV * math.max(h, 0)))) / GRAV
      tFall = math.max(tFall, 0.3)
      local need = V(tp.X - s.pos.X, 0, tp.Z - s.pos.Z) / tFall
      local cur = V(s.vel.X, 0, s.vel.Z)
      local auth = s.w.auth or ((s.w.shape and s.w.shape.wing) and 40 or 26)   -- auth：比例导引的（GBU-27 宝石路 III）修得快
      local dv = need - cur
      if dv.Magnitude > auth * dt then dv = dv.Unit * auth * dt end
      s.vel += dv
    end
    s.fixT = (s.fixT or 0) + dt
    if s.fixT > 0.4 then
      s.fixT = 0
      G.fx({ k = "shotFix", id = s.id, ts = workspace:GetServerTimeNow(), p = s.pos, v = s.vel })
    end
    return false
  end
  G.airBombStep = guideBomb   -- 测试用（客户端 Marks.lua 的炸弹落点按同一套算）
  -- 火箭弹（12-05「准心和火箭弹」）：发动机加速 → 惯性飞、被空气拖慢、全重力（AirDefs.rocketStep：客户端画的弹、落点准星同一套）；
  --   没登记飞法的（AirDefs.RKT 里没有）照旧匀速 + 四分之一重力
  local function guideRocket(s, dt)
    local r = s.w and s.w.rk
    if r then
      -- s.rv 是弹真的速度；s.vel 给成这一步的平均速度——引擎接着按 pos += vel × dt 挪，正好落在 rocketStep 算的位置上
      --   （跟客户端画的弹、落点准星走的是同一条线；直接把新速度给 vel 的话加速那一秒每步差一格多，两公里外落点差二十来米）
      local np, nv = AD.rocketStep(s.pos, s.rv or s.vel, dt, r, s.age)
      s.rv = nv
      s.vel = (np - s.pos) / dt
    else
      s.vel += V(0, -GRAV * 0.25, 0) * dt
    end
    s.age += dt
    return false
  end
  G.airRocketStep = guideRocket   -- 测试用

  -- 挂点的世界位置
  --   歼-20 侧弹舱（AirDefs 的 sideArm）：霹雳-10 在挂架转出舱外的位置发射（s.pos 是收在舱里的位置）
  -- 导入了原模型的飞机：挂点挪到了原模型的机翼 / 短翼 / 挂架下面（ImportedAir 的 pyl，客户端 AirModels 照它画弹）——从画着弹的地方打出去
  --   （原来一律照 AirDefs 的 s.pos：直升机的原模型跟 AirDefs 的坐标差好几格，火箭、导弹从挂架后面冒出来；用户 11-29「直升机挂载位置有问题」）
  local IA = nil
  pcall(function() IA = require(RS:WaitForChild("ImportedAir", 5)) end)
  local impSt = {}   -- [型号] = { [挂点号] = 模型坐标 }（只记找到了的：导入的块开服时就收好了，没找到的下次再看）
  local function impStations(d)
    if impSt[d.id] then return impSt[d.id] end
    local imp = RS:FindFirstChild("Imported")
    local air = imp and imp:FindFirstChild("Air")
    if not (IA and IA.alias and IA.m and air) then return nil end
    for _, id in ipairs({ d.id, d.like }) do
      local k = IA.alias[id]
      if k then
        k = string.gsub(k, "~$", "")
        local info = IA.m[k]
        local adjs = info and info.pyl and (info.pyl[d.id] or (d.like and info.pyl[d.like]))
        if adjs and next(adjs) and air:FindFirstChild(k) then
          local hp = (d.kind == "heli") and 0.4 or 0.8   -- 挂架高（同 AirModels：弹顶在翼下表面往下这么多）
          local c = {}
          for i, a in pairs(adjs) do c[i] = V(a[3], a[1] - d.gearH - hp, a[2]) end
          impSt[d.id] = c
          return c
        end
      end
    end
    return nil
  end
  local function stationWorld(e, s)
    local arm = e.def.sideArm
    if arm and s.bay and s.bay ~= "main" then
      local sd = (s.pos.X >= 0) and 1 or -1
      local P = Vector3.new(sd * arm.p.X, arm.p.Y, s.pos.Z)
      return e.root.CFrame * CF((CF(P) * CFrame.Angles(0, 0, -sd * arm.A) * CF(s.pos - P)).Position)
    end
    local i = table.find(e.def.st or {}, s)
    local ip = i and not s.bay and impStations(e.def)
    return e.root.CFrame * CF((ip and ip[i]) or s.pos)
  end
  G.airStationWorld = stationWorld   -- 测试用
  -- 选一个还有这种弹的挂点（左右交替）
  local function pickStation(e, wid)
    local d = e.def
    local best, bestN = nil, -1
    for i, s in ipairs(d.st or {}) do
      if e.load[i] == wid and e.stores[i] > 0 then
        -- 剩得最多的先用（左右轮流）；一样多的按顺序
        if e.stores[i] > bestN then best, bestN = i, e.stores[i] end
      end
    end
    return best
  end
  local function spend(e, i)
    e.stores[i] -= 1
    e.model:SetAttribute("Stores", storesStr(e))
  end
  -- 抛副油箱：auto 是油用完自动抛（挂着空箱子白白多阻力）；手动抛（J 键，进入空战前）里面剩的油一起扔掉
  local function dropTanks(e, auto)
    local any = false
    for i, s in ipairs(e.def.st or {}) do
      local wid = e.load[i]
      local w = wid and AD.W[wid]
      if w and w.kind == "tank" and (e.stores[i] or 0) > 0 then
        e.stores[i] = 0
        any = true
        G.fx({ k = "tankDrop", w = wid, cf = stationWorld(e, s), v = e.vel or V() })   -- 客户端：箱子翻着掉下去
      end
    end
    if not any then return false end
    e.fuelX = 0
    e.model:SetAttribute("Stores", storesStr(e))
    pushFuel(e)
    if e.driver then
      G.msg(e.driver.pl, "info", auto and "ui.tankEmpty" or "ui.tankDrop")
      G.pushOne(e.driver)
    end
    return true
  end
  -- 烧油：有人开的按他发来的油门 / 总距；链路断了自动盘旋的无人机按巡航；先烧副油箱（真飞机也是先用外挂的油），烧干了自动抛
  local function burnFuel(e, dt)
    local d, m = e.def, e.model
    local r
    if e.loit then
      r = AD.burn(d, 60, 0, 100, 0.6, false)
    elseif e.driver then
      local thr = (d.kind == "heli") and 100 or (m:GetAttribute("Thr") or 0)
      r = AD.burn(d, thr, m:GetAttribute("Col") or 0, m:GetAttribute("Rpm") or 0, (e.vel and e.vel.Magnitude or 0) / math.max(d.vMax, 1), e.onGround)
    else
      return
    end
    local use = r * dt + ((G.wtaLeak and G.wtaLeak(e)) or 0) * dt   -- 油箱被打漏了（WtAir.lua）：多漏掉的
    if (e.fuelX or 0) > 0 then
      local take = math.min(e.fuelX, use)
      e.fuelX -= take
      use -= take
      if e.fuelX <= 1e-5 then dropTanks(e, true) end
    end
    if use > 0 then e.fuel = math.max(0, (e.fuel or 0) - use) end
    pushFuel(e)
  end

  -- 目标：客户端锁定的实体（服务器再看一眼：射程、导引头视场放宽一点）
  local function validTarget(e, w, tid)
    local t = (type(tid) == "string") and G.entById[tid] or nil
    if not t or not t.alive or t == e then return nil end
    -- 同一队的：只有红外空空弹锁得住（战雷官方：红外导引头咬任何够强的热源，历史模式里友机也算——打出去就是误伤）
    if t.team == e.team and not (w.kind == "aam" and w.seeker ~= "radar" and t.air) then return nil end
    local p0 = e.root.CFrame.Position
    local to = t.root.CFrame.Position - p0
    if to.Magnitude > (w.range or 3200) * 1.25 then return nil end   -- 炸弹没写射程
    if w.kind == "aam" and not t.air then return nil end
    if (w.kind == "agm" or w.kind == "bomb") and t.air then return nil end
    local fwd = e.root.CFrame.LookVector
    local cone = (w.kind == "bomb") and 75 or (w.cone * 1.6 + 6)
    if e.def.kind == "heli" and w.kind == "agm" then cone = cone + 20 end
    if w.kind ~= "bomb" and fwd:Dot(to.Unit) < math.cos(math.rad(cone)) then return nil end
    -- 红外空空弹：导引头得看得见它（后半球 / 全向的截获距离、加力，12-05 照战雷；放宽两成）
    if w.kind == "aam" and w.seeker ~= "radar" and w.lockR and not irSees(w, p0, t, 1.2) then return nil end
    return t
  end

  G.airValidTarget = validTarget   -- 测试用；电脑开的飞机（AIAir.lua）发射前也问它

  -- n、rip：战雷的投弹数量（客户端 Shift + B）——n 枚炸弹，双投两枚同时出，齐投（rip）一枚接一枚隔 BOMB_GAP 秒
  local BOMB_GAP = 0.05   -- 12-03「投弹间隔太长」：0.08 → 0.05（同客户端 SERIES_GAP）
  local function fireStore(P, e, wid, tid, aim, n, rip)
    local w = AD.W[type(wid) == "string" and wid or ""]
    if not w or w.kind == "gun" or w.kind == "tank" then return end   -- 副油箱不是弹（抛油箱走 jettison）
    -- 没开战不能打；试驾（训练场，Tech.lua e.testDrive）除外——真游戏开着匹配，机库里试驾时这一局还在「匹配中」，原来靶机、靶车一发都打不了
    if G.round.phase ~= "battle" and not e.testDrive then return end
    local t = now()
    if t < (e.nextStore or 0) then return end
    local i = pickStation(e, wid)
    if not i then return end
    local s = e.def.st[i]
    local scf = stationWorld(e, s)
    local fwd = e.root.CFrame.LookVector
    local S = src(P) or e.aiSrc   -- 电脑开的（AIAir.lua）：电脑机组的名字、队伍（击杀记到它名下）
    local tgt = (w.kind == "aam" or w.kind == "agm" or w.kind == "bomb") and validTarget(e, w, tid) or nil
    local aimPt = (typeof(aim) == "Vector3" and aim.Magnitude < 1e6) and aim or nil
    local lsr0, iogPt = nil, nil   -- 激光弹出膛时的状态（trk 已经跟着光斑 / iog 惯性飞向瞄准点）
    -- 吊舱瞄准：卫星 / 惯性制导的打坐标（投的那一刻的瞄准点；给了车就按车那一刻的位置），不追着车跑；
    --   激光弹不带锁的车：飞的时候按发射机的激光照射点（laseOf），一开始就照着的话从那一点开始
    if w.guide == "gps" then
      aimPt = aimPt or (tgt and tgtPos(tgt))
      tgt = nil
    elseif w.guide == "laser" then
      -- 激光弹照战雷（12-04，AirDefs.LASER）：
      --   驾束（旋风）：光束得开着（照着一个点）才给发射；
      --   半主动的导弹：导引头已经看得见光斑（激光开着、光斑在视场里、够近、没有烟幕）——直接跟踪发射；
      --     看不见：能发射后截获的（地狱火、AKD-10）按惯性飞向客户端报的瞄准点，落点带漂移（战雷里不开激光打出去偏五十到一百米：按发射距离的 1%～2%）；
      --     不能的（Kh-29L）不给发射；
      --   激光炸弹：照样投，没截获光斑之前是普通炸弹
      local LZ = AD.LASER[wid] or AD.LASER.agm114
      local L = e.lase
      local spot = (L and now() - L.t < 0.35) and ((L.tgt and tgtPos(L.tgt)) or L.p) or nil
      local lit = spot ~= nil and not L.smoked   -- 光斑真的打在那一点上（没被烟幕挡在半路）
      local o = e.root.CFrame.Position
      local function refuse(key)
        if P and P.pl then
          G.msg(P.pl, "info", key)
          G.R.Drive:FireClient(P.pl, { op = "storeFix" })   -- 客户端本地先扣过数：让它按服务器的数重新对一遍
        end
        G.laserRefused = (G.laserRefused or 0) + 1   -- 测试用
      end
      if LZ.bomb then
        tgt, aimPt = nil, nil
      elseif LZ.mode == "beam" then
        if not spot then refuse("air.needBeam") return end
        tgt, aimPt, lsr0 = nil, spot, "trk"
      else
        local sees = lit and AD.laserSees(LZ, scf.Position, fwd, spot, (spot - o).Magnitude)
          and not (G.smokeBlocks and G.smokeBlocks(scf.Position, spot))
        if sees then
          tgt, aimPt, lsr0 = nil, spot, "trk"
        elseif LZ.loal and aimPt then
          local dist = (aimPt - o).Magnitude
          local a = math.random() * math.pi * 2
          iogPt = aimPt + V(math.cos(a), 0, math.sin(a)) * dist * (0.01 + math.random() * 0.01)
          tgt, aimPt, lsr0 = nil, iogPt, "iog"
        else
          refuse(LZ.loal and "air.needAim" or "air.needLaser")
          return
        end
      end
    end
    -- 半自动指令弹（12-05 照战雷）：不追「锁着的车」，跟瞄准线——这一刻瞄着哪（客户端发射前先报了一次 sight），没报就朝客户端给的准心点
    local saclos = w.saclos == true and e.driver ~= nil and e.driver.pl ~= nil
    if saclos then
      local L = e.sight
      local spot = (L and now() - L.t < 0.35) and ((L.tgt and tgtPos(L.tgt)) or L.p) or nil
      tgt, aimPt = nil, spot or aimPt
    end
    local base = e.vel or V()
    if w.nuke then   -- 「惊雷-1」高超音速战术核导弹（Nuke.lua）：先看这一队能不能发（冷却、开战多久），再按空射弹道导弹的弹道飞
      local ok, why, n = true, nil, nil
      if G.nukeCheck then ok, why, n = G.nukeCheck(e.team) end
      if not ok or not G.nukeArm then
        if P and P.pl and why then G.msg(P.pl, "bad", why, n) end
        return
      end
      local launch = scf.Position - scf.UpVector * 2.5
      local H = G.nukeArm(e.team, launch, aimPt or (launch + fwd * 9000))
      S = S or { team = e.team, name = "H-6K" }
      S.wid = "hn1"
      G.launch({ kind = "missile", pos = launch, vel = base - scf.UpVector * 10, w = w, src = S, ignore = ignoreOf(e), life = w.life or 90,
        step = G.nukeGuide, age = 0, hyper = H, byEnt = e.id })
      e.nextStore = t + 1
    elseif w.kind == "aam" or w.kind == "agm" then
      local launch = scf.Position - scf.UpVector * 1.2
      -- 抛射（AirDefs.EJ）：弹本身标了 eject（筒射的、投放的、只用弹射挂架的），或者挂在主弹舱、弹射挂点（挂点标了 ej）；
      --   其余的（响尾蛇、霹雳-10 的导轨、侧弹舱伸出去的导轨、地狱火）照旧：在导轨上点火冲出去
      --   用户 11-30「导弹是要从 0 加速飞出去的」：离开导轨时就是载机的速度（原来多给 60 格 / 秒、一出来就窜出去），全靠发动机加上去（AD.motorAcc）
      local ej = w.eject or ((s.ej or s.bay == "main") and "drop") or nil
      local E = ej and (type(ej) == "table" and ej or AD.EJ[ej]) or nil
      -- 对边扫边跟的航迹打主动雷达弹（没有 STT，客户端报的 lockOn 带 tws）：对方的告警器这时不报，等导引头开机（arhStep）
      local quiet = tgt ~= nil and w.seeker == "radar" and w.act ~= nil and e.radarTws ~= nil and e.radarTgt == tgt.id
      -- 红外弹的导引头咬着太阳打出去的（客户端 Fly.lua 报 tid = "sun"）：朝太阳飞，不找别的
      local sunPt = (tid == "sun" and not tgt and w.kind == "aam" and w.seeker ~= "radar" and G.sunDir ~= nil) and (launch + G.sunDir * 1e6) or nil
      local sh = G.launch({ kind = "missile", pos = launch, vel = E and (base + fwd * E.f - scf.UpVector * E.d) or (base + fwd * 4),
        w = w, src = S, ignore = ignoreOf(e), life = (w.life or 8) + (E and E.t or 0),
        step = guideMissile, age = 0, ejT = E and E.t or nil, ax = fwd, tgt = tgt, tgId = tgt and tgt.id or nil, aimPt = (not tgt and w.kind == "agm") and aimPt or sunPt, byEnt = e.id,
        sun = (sunPt ~= nil) or nil,
        ref = (w.seeker == "radar" and w.act) and tgt or nil,   -- 主动雷达弹：记住真正的目标（数据链 / 开导引头按它）
        sref = (w.seeker == "radar" and not w.act and w.wt) and tgt or nil,   -- 半主动雷达弹：发射机得一直照着它（sarhStep）
        saclos = saclos or nil, sightLast = saclos and 0 or nil,                  -- 半自动指令弹：跟瞄准线（guideMissile）
        -- 没锁就打的空空弹：主动雷达弹「疯狗」、红外弹，飞出去自己找（searchFor）；半主动的没有雷达照着就是直飞
        search = (not tgt and not sunPt and w.kind == "aam") and ((w.seeker == "radar" and w.act and "arh") or (w.seeker ~= "radar" and "ir") or nil) or nil,
        team = e.team, wid = wid, iogPt = iogPt, laseLast = (lsr0 == "trk") and 0 or nil })
      if lsr0 then lsrSet(sh, lsr0) end
      e.nextStore = t + 0.35
      if quiet then
        sh.rwrLate = wid
      elseif tgt and tgt.driver then
        G.mslWarn(tgt, sh.id, wid)
      end
    elseif w.kind == "bomb" then
      local function drop(j)
        local c2 = stationWorld(e, e.def.st[j])
        local tg = (tgt and tgt.alive) and tgt or nil
        G.launch({ kind = "bomb", pos = c2.Position - c2.UpVector * 1.5, vel = (e.vel or V()) - c2.UpVector * 4, w = w, src = S, ignore = ignoreOf(e), life = 60,   -- 12-19：原来 30 秒——从七八千米投下去（F-117A 的中空投弹）要落四十多秒，半路就没了
          step = guideBomb, age = 0, tgt = tg, tgId = tg and tg.id or nil, aimPt = aimPt, byEnt = e.id, wid = wid })
        spend(e, j)
        G.fx({ k = "storeOff", id = e.id, st = j, w = wid })
      end
      drop(i)
      local cnt = math.clamp(math.floor(tonumber(n) or 1), 1, 60)
      local gap = (rip == true) and BOMB_GAP or 0
      for k = 2, cnt do
        local function nextOne()
          if not e.alive or (G.round.phase ~= "battle" and not e.testDrive) then return end
          local j = pickStation(e, wid)   -- 剩得多的挂点先投：左右轮流
          if j then drop(j) end
        end
        if gap > 0 then task.delay(gap * (k - 1), nextOne) else nextOne() end
      end
      e.nextStore = t + gap * (cnt - 1) + ((e.def.bomber) and 0.06 or 0.1)   -- 12-03：0.12 / 0.25 → 0.06 / 0.1（客户端 0.08 / 0.12，留一点余量）
      return   -- 上面每枚都扣过数了
    elseif w.kind == "rkt" then
      local r = w.rk
      local sd = r and math.tan(math.rad(r.disp)) * 2 or 0.02   -- 散布：各轴 ± disp 度（原来一律 ± 0.57°）
      local dir = (fwd + V((math.random() - 0.5) * sd, (math.random() - 0.5) * sd, (math.random() - 0.5) * sd)).Unit
      G.launch({ kind = "rocket", pos = scf.Position + fwd * 3, vel = base + dir * (r and r.v0 * AD.M or w.speed), w = w, src = S, ignore = ignoreOf(e),
        life = r and r.life or (w.range / w.speed + 1), step = guideRocket, age = 0, byEnt = e.id })
      e.nextStore = t + w.rate
    end
    spend(e, i)
    G.fx({ k = "storeOff", id = e.id, st = i, w = wid })
  end

  -- 雷达锁定告警（战雷的 RWR：被敌机雷达锁着，告警一阵阵嘀嘀响）：客户端雷达 STT 跟踪着敌机半秒报一次（Radar.lua，跟选的什么弹无关）；
  --   服务器看一眼（敌方、飞机、12000 格以内）转告被锁那架的飞行员（Fly.lua 的 rwrLock）；红外弹是被动的，不报。
  --   tws（数字，一帧几秒）：边扫边跟指定的航迹更新了——只记下来给数据链用（等一帧），**不发 rwrLock**（对方的告警器分不出边扫边跟）
  local function lockOn(e, tid, full, tws)
    local tg = (type(tid) == "string") and G.entById[tid] or nil
    if not tg or not tg.alive or not tg.air or tg.team == e.team or not tg.root or not e.root then return end
    local tn = now()
    local twsS = (type(tws) == "number" and tws == tws) and math.clamp(tws, 0.2, 12) or nil
    -- 12-05 照战雷：导弹的距离都是真的了（主动弹 16 公里开机、半主动弹全程要照射），这里原来按老比例尺只认 7 公里以内、告警只报 4 公里以内——
    --   放到整张图都够（雷达自己锁不锁得上在客户端按各型雷达算过了）
    if (tg.root.CFrame.Position - e.root.CFrame.Position).Magnitude < 150000 then
      e.radarTgt, e.radarT, e.radarTws = tg.id, tn, twsS   -- 雷达跟踪着它：飞出去的主动雷达弹按这个走数据链（arhStep）、半主动弹按它算照射（sarhStep）
    end
    if twsS then return end
    if tn < (e.lockPingT or 0) then return end
    e.lockPingT = tn + 0.35
    if (tg.root.CFrame.Position - e.root.CFrame.Position).Magnitude > 150000 then return end
    if tg.driver and tg.driver.pl then G.R.Drive:FireClient(tg.driver.pl, { op = "rwrLock", by = e.id, full = full == true }) end
  end

  -- 电脑开的飞机（AIAir.lua）用的：发射挂的弹（P = nil：身份用 e.aiSrc）、雷达锁定（照射半主动弹、对方告警器报警）
  G.airFireStore = function(e, wid, tid, aim, n) return fireStore(nil, e, wid, tid, aim, n, nil) end
  G.airLockOn = lockOn

  -- 航炮：扣着扳机，每 0.1 秒打一发弹丸（带这 0.1 秒所有炮弹的伤害）；机头炮塔 / 舱门机枪朝准星（有转动范围）
  local function gunDir(e, w)
    local cf = e.root.CFrame
    local fwd = cf.LookVector
    if w.turret and e.driver and e.driver.pl and e.def.gunPos then
      -- 玩家开的机头炮塔（12-03「机枪随动」）：炮塔按自己的转速追鼠标环（客户端 Fly.lua），按它真朝着的方位 / 俯仰（属性 Ty / Gp）打
      local ty, gp = e.tyRaw or e.model:GetAttribute("Ty"), e.gpRaw or e.model:GetAttribute("Gp")
      local gdw = e.gunDirW
      if gdw and now() - (e.gunDirT or 0) < 0.5 then
        -- 按客户端报的炮口世界朝向打；先看它在不在这一型炮塔的转动范围里（放 6° 的余量：服务器手里的机身姿态晚一拍），不在就退回下面按角度算
        local l = cf:VectorToObjectSpace(gdw)
        local a2 = math.deg(math.atan2(l.X, -l.Z))
        local b2 = math.deg(math.atan2(l.Y, math.sqrt(l.X * l.X + l.Z * l.Z)))
        local lim2 = e.def.gunTur or { -110, 110, -60, 11 }
        if a2 >= lim2[1] - 6 and a2 <= lim2[2] + 6 and b2 >= lim2[3] - 6 and b2 <= lim2[4] + 6 then
          return gdw, (cf * CF(e.def.gunPos)).Position
        end
      end
      if type(ty) == "number" and type(gp) == "number" then
        local lim = e.def.gunTur   -- 这一型炮塔的转动范围（AirDefs gunTur）：客户端报的角度也卡在里面
        if lim then ty, gp = math.clamp(ty, lim[1], lim[2]), math.clamp(gp, lim[3], lim[4]) end
        local a, b = math.rad(ty), math.rad(gp)
        return cf:VectorToWorldSpace(V(math.sin(a) * math.cos(b), math.sin(b), -math.cos(a) * math.cos(b))), (cf * CF(e.def.gunPos)).Position
      end
    end
    if (w.turret or w.door) and typeof(e.aim) == "Vector3" then
      local o = (cf * CF(e.def.gunPos or (e.def.door and V(e.def.door.x, e.def.door.y, e.def.door.z)) or V())).Position
      local want = (e.aim - o)
      if want.Magnitude > 1 then
        -- 照真弹道飞的炮（AirDefs 的 mv）：朝瞄准点直打会打近（弹往下掉、掉速），按弹道解算抬高炮口（舱门机枪手自己会抬枪口）
        if w.real then want = AD.gunSolve(o, e.vel or V(), e.aim, nil, w, AD.G_REAL) else want = want.Unit end
        local lim = w.door and 100 or 85
        if fwd:Dot(want) > math.cos(math.rad(lim)) or w.door then return want, o end
      end
      return fwd, o
    end
    local o = (cf * CF(e.def.gunPos or V(0, 0, -e.def.L * 0.45))).Position
    if (e.driver or e.ai) and e.stick and typeof(e.aim) == "Vector3" then   -- 固定机炮黏住目标（用户 11-21：像 MWT 那样）：客户端给的瞄准点在机头 12° 以内就朝它打
      local want = e.aim - o
      if want.Magnitude > 1 and fwd:Dot(want.Unit) > math.cos(math.rad(12)) then return want.Unit, o end
    end
    return fwd, o
  end
  -- 近似正态分布（三个均匀分布相加），标准差 1
  local function gauss() return (math.random() + math.random() + math.random() - 1.5) * 2 end
  -- 航炮：每发单独打（原来一步里几发合成一发、方向一样，看着像一道激光；用户：飞机机炮要有散布、后坐力和打击感）——
  --   散布按真炮的量级（标准差约 4.5 毫弧度：200 米外一发偏一米左右），连着打越久越散（炮管、机体振动，打满 2 秒到将近两倍），门炮再大一些；
  --   同一步里的几发沿弹道错开（射速间隔 × 弹速），不叠在一个点上
  -- 机炮过热卡壳（战雷：连着打太久炮管过热、卡壳，凉一会儿才能再打；用户 12-01 晚「飞机……各种机制都跟战雷区别很大 去找信息一比一还原」）：
  --   热量按连着打了几秒算（停火每秒凉 1.5 秒的量）；过了 HOT_T 秒开始有机会卡（每秒（热 − HOT_T）/ 4 × 0.6），卡了 JAM_T 秒打不了。
  --   飞机属性 GunHot（热度，1 = 到了会卡的门槛）、GunJam（卡壳还剩几秒）给平显写字（WtFlight：「过热」「卡壳 N 秒」）
  local HOT_T, JAM_T = 4, 6
  -- 弹链（12-03，AirDefs 的 belt）：一发一发轮，每种弹一份武器表——穿深、装药按那一发自己的（WtDamage.AMMO）；实心的穿甲弹不炸（cls = ap）
  local WDm = require(RS:WaitForChild("WtDamage"))
  local gunRounds = {}
  -- 弹链里有没有曳光弹（12-19 第九十八包）：有的话只有曳光弹画那道光（客户端看炮弹的 tr：true 画、false 不画），没有的（M197 的弹链）照旧每发都画
  local trBelt = {}
  local function beltHasTr(w)
    local v = trBelt[w]
    if v == nil then
      v = false
      for _, k in ipairs(w.belt or {}) do
        local a = WDm.AMMO[k]
        if a and a.tr then v = true break end
      end
      trBelt[w] = v
    end
    return v
  end
  local function roundW(w, n)
    local key = w.belt and w.belt[(n - 1) % #w.belt + 1] or nil
    local id = (w.id or "?") .. ":" .. (key or "")
    local ww = gunRounds[id]
    if not ww then
      ww = { dmg = w.dmg, splash = w.splash, vs = w.vs, id = w.id, fx = "agun" }
      local a = key and WDm.AMMO[key] or nil
      if a then
        ww.ammo, ww.tnt = key, a.tnt or 0
        ww.cls = (a.t == "ke") and "ap" or nil
        if a.t == "ke" then ww.splash = 0 end
        -- 打飞机：榴弹炸开一大片（ak 1），穿甲弹只穿个洞（0.55～0.7）——这门炮的 vs.air 按这一发打折（别的目标照旧）
        if a.ak and w.vs and w.vs.air then
          local vs = table.clone(w.vs)
          vs.air = w.vs.air * a.ak
          ww.vs = vs
        end
        if beltHasTr(w) then ww.tr, ww.tc = a.tr == true, a.tc end
      end
      gunRounds[id] = ww
    end
    return ww
  end
  G.airGunRound = roundW   -- 测试用
  local function gunAttrs(e)
    local hot = math.floor(math.clamp((e.gunHeat or 0) / (e.gunHotT or HOT_T), 0, 2) * 10 + 0.5) / 10
    if e.model:GetAttribute("GunHot") ~= hot then e.model:SetAttribute("GunHot", (hot > 0) and hot or nil) end
    local left = e.gunJam and math.max(0, math.ceil(e.gunJam - now())) or nil
    if left == 0 then left = nil end
    if e.model:GetAttribute("GunJam") ~= left then e.model:SetAttribute("GunJam", left) end
  end
  local function stepGuns(dt)
    for _, e in ipairs(aircraft) do
      if e.gunJam and now() >= e.gunJam then e.gunJam = nil end
      if e.alive and e.trig and (e.driver or e.ai) and e.gunAmmo > 0 and not e.gunJam and (G.round.phase == "battle" or e.testDrive) then   -- 试驾：匹配中也能打靶；e.ai：电脑开的（AIAir.lua）
        local w = AD.W[e.def.gun or ""]
        if w then
          e.gunT += dt
          local hotT = w.hot or HOT_T   -- 这门炮连着打几秒开始有机会卡（直升机的链式炮按真炮规定的一次长点射）
          e.gunHotT = hotT
          e.gunHeat = math.min(hotT + 4, (e.gunHeat or 0) + dt)
          if e.gunHeat > hotT and math.random() < (e.gunHeat - hotT) / 4 * 0.6 * dt then
            e.gunJam = now() + JAM_T
            if e.driver and e.driver.pl then G.msg(e.driver.pl, "bad", "air.gunJam", JAM_T) end
          end
          -- 转管炮的预转（12-19，AirDefs 的 spin）：扣着扳机 spin 秒从两成五的射速转到满（头几发慢）；松开慢慢停（下面 else 那里）
          local rate = w.rate
          if w.spin then
            e.gunSpin = math.min(1, (e.gunSpin or 0) + dt / w.spin)
            rate = w.rate / (0.25 + 0.75 * e.gunSpin)
          end
          local nShots = math.min(e.gunAmmo, math.floor(e.gunT / rate))
          if nShots > 0 then
            e.gunT -= nShots * rate
            e.gunAmmo -= nShots
            local dir0, o = gunDir(e, w)
            local sp = ((w.disp or 0.0045) + (w.door and 0.01 or 0)) * (1 + math.min(1, e.gunHeat / 2) * 0.9)
            local right = dir0:Cross(V(0, 1, 0))
            if right.Magnitude < 1e-3 then right = V(1, 0, 0) end
            right = right.Unit
            local up = right:Cross(dir0).Unit
            local gs = w.real and AD.gunG() or 0.08
            -- 几门炮的（歼-6 三门 30 毫米、苏-15 两个炮舱：AirDefs gunPts）：一发一发轮着从各自的炮口出
            local pts = (not w.turret and not w.door) and e.def.gunPts or nil
            local cf = pts and e.root.CFrame or nil
            for k = 1, nShots do
              local dir = (dir0 + right * (gauss() * sp) + up * (gauss() * sp)).Unit
              e.gunN = (e.gunN or 0) + 1
              local ww = roundW(w, e.gunN)
              local o1 = o
              if pts then o1 = (cf * CF(pts[(e.gunN - 1) % #pts + 1])).Position end
              G.launch({ kind = "shell", pos = o1 + dir * (2 + (k - 1) * rate * w.speed), vel = (e.vel or V()) + dir * w.speed, grav = true, gscale = gs, drag = w.drag, w = ww,
                xd = w.real or nil, cls = ww.cls, tracer = ww.tr, tc = ww.tc, src = src(e.driver) or e.aiSrc, ignore = ignoreOf(e), life = (w.life or (w.range / w.speed)) + 0.2, byEnt = e.id })
            end
          end
        end
      else
        e.gunT = 0
        e.gunHeat = math.max(0, (e.gunHeat or 0) - dt * 1.5)
        if e.gunSpin then   -- 转管炮松开扳机：炮管靠惯性慢慢停（停到一半再扣，转得上来快）
          local w = AD.W[e.def.gun or ""]
          e.gunSpin = math.max(0, e.gunSpin - dt / (((w and w.spin) or 0.3) * 2))
          if e.gunSpin <= 0 then e.gunSpin = nil end
        end
      end
      if e.alive and e.model then gunAttrs(e) end
    end
  end

  -- 热诱弹：一次一组 4 发；正在追这架飞机的红外弹六成被骗走，雷达弹一成五
  -- 热诱弹（用户：改成按住连续放）：客户端按住 X 每 0.3 秒发一次，一次放 2 发（原来按一下放 4 发、冷却 1.2 秒）；
  --   每放一组，追着这架飞机的空空弹有一定机会被骗走（连着放几组，红外弹多半被骗走）
  local function flare(P, e)
    local t = now()
    if e.flares <= 0 or t < (e.flareNext or 0) then return end
    local n = math.min(2, e.flares)
    e.flares = math.max(0, e.flares - n)
    e.flareNext = t + 0.25
    e.model:SetAttribute("Flares", e.flares)
    local p = e.root.CFrame.Position
    G.fx({ k = "flares", id = e.id, p = p, v = e.vel or V(), n = n })
    for _, s in ipairs(G.shots) do
      if s.tgt == e and s.w and (s.w.kind == "aam" or (s.w.kind == "sam" and s.w.seeker == "ir")) then   -- 红外地空弹（箭-1 的 9M31）也看热诱弹
        -- 红外弹看热诱弹（三成被骗）；雷达弹看箔条（每组诱饵弹里都有：战雷那样）——只有开了导引头的才会被骗（数据链阶段不看），
        --   同时在置零（侧着飞）的话更容易（战雷里「置零 + 箔条」是躲雷达弹的标准动作）
        local hit = false
        if s.w.seeker == "ir" then
          -- 红外弹看热诱弹（12-05 照战雷官方文档，AirDefs.flareHit）：诱弹在视场里、信号比飞机强才改追它（看方位、加力、距离）；
          --   带抗干扰的：缩视场的只有顺着航迹看才上当，暂停制导的先按原提前量飞一会儿再找（s.susp，guideMissile 里接）。
          --   原来按导引头分代掷骰子、而且只骗 785 米以内的
          local r = AD.flareHit(s.w, s.wid or s.w.id, s.pos, p, e.root.CFrame.LookVector, e.vel or V(), e.model:GetAttribute("Thr"), AD.irK(e.def))
          if r == "susp" then
            if not s.susp then
              s.susp = { t = AD.FLARE.susp, ref = e, p0 = p, v0 = e.vel or V(), age = 0 }
              s.tgt, s.tgId, s.aimPt = nil, nil, p
              G.fx({ k = "shotFix", id = s.id, ts = workspace:GetServerTimeNow(), p = s.pos, v = s.vel })
            end
          else
            hit = r == "decoy"
          end
        else
          -- 雷达弹看箔条（每组诱饵弹里都有：战雷那样）——只有开了导引头的才会被骗（数据链阶段不看），
          --   同时在置零（侧着飞）的话更容易（战雷里「置零 + 箔条」是躲雷达弹的标准动作）
          local chance
          if s.w.act then
            chance = s.active and ((s.notched or (s.notchT or 0) > 0) and 0.5 or 0.2) or 0
          else
            chance = 0.07
          end
          -- 箔条照旧只在弹飞到 785 米以内才起作用（这一条 12-05 没动：主动弹现在 16 公里就开机，不加这个距离的话一路撒箔条几乎必掉）
          hit = (s.pos - p).Magnitude < 2200 and (G.flareRoll or math.random)() < chance   -- G.flareRoll：测试里把运气定死
        end
        if hit then
          s.tgt = { decoy = true, pos = p - (e.vel or V()) * 0.15, vel = (e.vel or V()) * 0.35 + V(0, -10, 0) }
          s.tgId = nil
          G.fx({ k = "shotFix", id = s.id, ts = workspace:GetServerTimeNow(), p = s.pos, v = s.vel, lost = true })
        end
      end
    end
    if P then G.pushOne(P) end
  end
  G.airFlare = function(e) flare(nil, e) end   -- 测试用：让这一架放一组诱弹

  ---------------------------------------------------------------- 飞行同步

  local function crash(e, why)
    if not e.alive then return end
    G.fx({ k = "boom", p = e.root.CFrame.Position, s = 2.8, c = "wreck" })   -- 客户端有这架的残骸就不画这一下（残骸自己照坦克殉爆炸：Fx.lua G.airWreckNear）
    e.crashWhy = (why == "bounds") and "blast" or "crash"   -- 出界读完：在天上炸开；撞地：落地那一下照坦克殉爆
    -- 整架直接判毁（G.wtRaw：不走战雷式按零件分伤——原来撞地 / 出界的 1e6 被当成一发普通命中分到各个零件上，飞机不一定马上毁，
    --   常常要等断翼的计时才算打下来，摔了十几秒才回机库；用户 11-27「我坠机能不能自动返回主页」）
    G.wtRaw = true
    local ok, err = pcall(G.damageEnt, e, 1e9, e.lastHitBy or { team = "none", name = why or "crash" })
    G.wtRaw = nil
    if not ok then G.reportError("飞机坠毁", err) end
  end

  -- 出作战区：读秒，读完判毁（用户 11-27「超出战场区域开始读秒吧 读完了自动炸」，同战雷）——出了作战区的方框（Zones.play）开始读，
  --   飞回来就停；读完服务器判毁（算坠毁：之前打过它的人照旧记功）。原来是客户端自动驾驶掉头、再往外 1200 格服务器不认、拉回。
  --   读秒还没完就飞出 OOB_HARD 格（超音速十秒能飞一两万格）直接判毁。剩几秒写在飞机的 Oob 属性上（整数秒，平显照着显示）
  local OOB_T = { jet = 10, heli = 10 }
  local OOB_HARD = 12000
  local function oobShow(e, left)
    local v = left and math.max(0, math.ceil(left)) or nil
    if e.model:GetAttribute("Oob") ~= v then e.model:SetAttribute("Oob", v) end
  end
  local function oobStep(e, out)
    if not e.alive then return end
    if out then
      local t = now()
      e.oobUntil = e.oobUntil or (t + (OOB_T[e.def.kind] or 10))
      local left = e.oobUntil - t
      if left <= 0 then
        e.oobUntil = nil
        oobShow(e, nil)
        crash(e, "bounds")
        return
      end
      oobShow(e, left)
    elseif e.oobUntil then
      e.oobUntil = nil
      oobShow(e, nil)
    end
  end

  -- 飞得快一卡一卡（用户 11-18）：原来按「两次收到报告的间隔」算允许飞多远（最少按 0.02 秒）——报告挤在一起到（客户端帧率低、网络抖、
  --   服务器一帧处理两包），高速时一包挪的距离就超了，服务器把飞机拉回上一个位置，客户端一顿一顿地往回跳。
  --   现在按「离上次认下的位置过了多久」算（挤在一起到的两包，第二包允许的距离也是按真实经过的时间），再加一个会慢慢回满的余量；
  --   超出一点的不拉回客户端、服务器这边先挪到允许的地方，差得太远（瞬移、出界）才拉回
  local function sync(P, e, d)
    local cf = d.cf
    if typeof(cf) ~= "CFrame" then return end
    local t = now()
    local dtA = math.max(0, t - (e.syncT or t))
    e.syncT = t
    local p0, p1 = e.root.CFrame.Position, cf.Position
    local dist = (p1 - p0).Magnitude
    local def = e.def
    e.syncSlack = math.min(160, (e.syncSlack or 160) + dtA * 120)
    local allow = def.vMax * 1.6 * dtA
    -- 作战区按所在的区块（Zones.lua：训练场在十万格外，按训练场中心、训练场的作战区算）：出了作战区读秒（oobStep），
    --   再往外 OOB_HARD 格直接判毁（原来客户端在边上自动掉头、再往外 1200 格这里不认、拉回去）
    local rx, rz, zn = p1.X, p1.Z, "battle"
    if Map.Zones then rx, rz, zn = Map.Zones.rel(p1.X, p1.Z) end
    local play = Map.Zones and Map.Zones.play(zn, Map) or Map.PLAY
    local lim = play + OOB_HARD
    local bad = p1.Y ~= p1.Y or p1.Y > (Map.CEIL or 2600) + 1400   -- 升限按地图（雪山 7200）
    if not bad and (math.abs(rx) > lim or math.abs(rz) > lim) then
      G.moveEnt(e, cf)
      crash(e, "bounds")
      return
    end
    if not bad and dist > allow then
      local over = dist - allow
      if over <= e.syncSlack then
        e.syncSlack -= over
      elseif over > e.syncSlack + 600 then
        bad = true   -- 差得太远：瞬移、改了速度
      else
        cf = CFrame.new(p0 + (p1 - p0).Unit * (allow + e.syncSlack)) * cf.Rotation   -- 服务器先挪到允许的地方，不拉回客户端，下一包接着追
        p1 = cf.Position
        e.syncSlack = 0
      end
    end
    if bad then
      G.R.Drive:FireClient(P.pl, { op = "fix", cf = e.root.CFrame, v = e.vel })
      return
    end
    local g = seenSurface(p1.X, p1.Z)
    -- 阿哈加尔坦克战场外面：客户端按远处地形画出来的那一层判撞地（楔形拼的三角形，和地形函数差一点）——这里放宽一点，
    --   看不见的小岩尖不会把飞机判撞（12-01「天上有空气墙会撞死飞机」）；真撞上画出来的地面客户端会报（op = crash）
    if Map.farTol then g -= Map.farTol(p1.X, p1.Z) end
    if p1.Y < math.max(g, -2) + def.gearH * 0.25 - 2 then   -- 机身插进地里 / 海里（地形还没写到的地方按看得见的那层）
      G.moveEnt(e, cf)
      crash(e, "ground")
      return
    end
    G.moveEnt(e, cf)
    oobStep(e, math.abs(rx) > play or math.abs(rz) > play)
    if not e.alive then return end
    if typeof(d.v) == "Vector3" and d.v.Magnitude < def.vMax * 1.6 then e.vel = d.v end
    if e.onGround and d.gd ~= true then e.upAt = now() end   -- 刚离地（AI 舰艇的自动防空导弹 12 秒内不打：Navy.lua）
    e.onGround = d.gd == true
    if typeof(d.aim) == "Vector3" then e.aim = d.aim end
    e.eoOn = d.eo == true   -- 开着光电吊舱（瞄准点就是吊舱看着的地方：那一片也算加载中心，aheadStep）
    e.stick = d.stk == true   -- 机炮黏住了目标（客户端 Fly.lua 的 gunStick）
    local m = e.model
    local function q(name, v, k)
      if type(v) ~= "number" or v ~= v then return end
      v = math.floor(v * k + 0.5) / k
      if m:GetAttribute(name) ~= v then m:SetAttribute(name, v) end
    end
    q("Thr", d.thr, 1)          -- 油门 0～100（加力 100～130）
    q("Gear", d.gear, 10)       -- 起落架 0 收起～1 放下
    q("Flap", d.flap, 10)
    q("Pit", d.cp, 20)          -- 操纵：俯仰、滚转、偏航 −1～1
    q("Rol", d.cr, 20)
    q("Yaw", d.cy, 20)
    q("Bay", d.bay, 10)         -- 弹舱门 0～1
    q("BayS", d.bays, 10)       -- 侧弹舱门
    q("Rpm", d.rpm, 1)          -- 旋翼转速 %
    q("Col", d.col, 20)         -- 总距
    q("Can", d.can, 10)         -- 座舱盖
    q("Hook", d.hook, 10)
    q("Brk", d.brk, 10)         -- 减速板
    q("DChute", d.chute, 4)     -- 减速伞（F-117A）0～1；属性名不叫 Chute——那是弹射以后人的降落伞
    q("Ty", d.ty, 2)            -- 机头炮塔：方位、俯仰（度）
    q("Gp", d.gp, 2)
    -- 开火按没取整的角度（12-03：属性取到半度是给别人看炮管用的；一公里多外半度就是好几米，火控解算白算了）
    e.tyRaw = (type(d.ty) == "number" and d.ty == d.ty) and math.clamp(d.ty, -180, 180) or nil
    e.gpRaw = (type(d.gp) == "number" and d.gp == d.gp) and math.clamp(d.gp, -90, 90) or nil
    -- 炮口的世界朝向（客户端每次报状态带着）：机身在转 / 在晃的时候，按它打比「服务器手里的机身姿态 + 炮塔角度」准
    local gdw = d.gdw
    e.gunDirW = (typeof(gdw) == "Vector3" and gdw.Magnitude > 0.5 and gdw.Magnitude < 2) and gdw.Unit or nil
    e.gunDirT = now()
    q("Fold", d.fold, 10)
  end

  local function landedHome(e)
    -- 停在自己的机场 / 甲板 / 停机坪附近：能补弹修理
    local p = e.root.CFrame.Position
    local function near(x, z, r) return (V(p.X, 0, p.Z) - V(x, 0, z)).Magnitude < r end
    local HB = Map.BASES and Map.BASES[e.team]
    if HB then   -- 沙海：自己主基地（跑道、直升机坪、营区）
      local A = HB.airfield
      if near(A.x, A.z, A.len * 0.6) then return true end
      if near(HB.heli.x, HB.heli.z, 260) or near(HB.camp.x, HB.camp.z, 600) then return true end
      -- 一边不止一处出生区的图（赤桥雪谷：北、南两个车场，各有直升机位）：停在哪一处都算回了家
      for _, Zn in ipairs(HB.zones or {}) do
        if near(Zn.x, Zn.z, 600) then return true end
      end
      return false
    end
    if e.team == "atk" then
      local dk = deckOf("carrier")
      if dk and near(dk.cf.Position.X, dk.cf.Position.Z, dk.L * 0.5) then return true end
      dk = deckOf("lhd")
      if dk and near(dk.cf.Position.X, dk.cf.Position.Z, dk.L * 0.5) then return true end
      if near(Map.AFIELD2.x, Map.AFIELD2.z, Map.AFIELD2.len * 0.6) then return true end
      if Map.REDBASE and near(Map.REDBASE.x, Map.REDBASE.z, 500) then return true end   -- 沙漠图：前进基地的直升机坪
      if pointOk("atk", "D") and near(Map.AIRFIELD.x, Map.AIRFIELD.z, Map.AIRFIELD.len * 0.6) then return true end
    else
      if pointOk("def", "D") and near(Map.AIRFIELD.x, Map.AIRFIELD.z, Map.AIRFIELD.len * 0.6) then return true end
      if near(Map.CAMP.x, Map.CAMP.z, 220) then return true end
    end
    return false
  end

  function G.airInput(P, d)
    local e = P.vehicle
    if not e or not e.air or not e.alive or type(d) ~= "table" then return false end
    if e.driver ~= P then
      if d.op == "exit" then unseat(P, e, true) end
      return true
    end
    if d.op == "state" then sync(P, e, d)
    elseif d.op == "trig" then
      e.trig = d.on == true
      e.model:SetAttribute("Fire", e.trig)
      if typeof(d.aim) == "Vector3" then e.aim = d.aim end
      e.stick = d.stk == true
    elseif d.op == "fire" then fireStore(P, e, d.w, d.tgt, d.aim, d.n, d.rip)
    elseif d.op == "lockOn" then lockOn(e, d.tgt, d.full, d.tws)
    elseif d.op == "sight" then sight(e, d.p, d.id)   -- 半自动指令弹的瞄准点（Fly.lua，自己的指令弹在飞时每 0.1 秒）
    elseif d.op == "lase" then lase(e, d.p, d.id)   -- 吊舱 / 光电球的激光照射点（Fly.lua 每 0.1 秒；不带 p = 不照了）
    elseif d.op == "radarPow" then   -- 机载雷达开 / 关（12-02 晚：关了雷达不再出现在对方的告警器上——客户端 WtFlight 看 RadarOn）
      if e.model then e.model:SetAttribute("RadarOn", d.on == true) end
    elseif d.op == "flare" then flare(P, e)
    elseif d.op == "jettison" then dropTanks(e, false)
    elseif d.op == "crash" then
      local p = e.root.CFrame.Position
      if p.Y - math.max(seenSurface(p.X, p.Z), 0) < e.def.H + 40 or d.hit then crash(e, "ground") end   -- 客户端说撞了：离地面 / 障碍物不远才认
    elseif d.op == "exit" then
      unseat(P, e, true)
    end
    return true
  end
  local driveInput0 = G.driveInput
  function G.driveInput(P, d)
    if P.vehicle and P.vehicle.air then
      G.airInput(P, d)
      return
    end
    if driveInput0 then driveInput0(P, d) end
  end

  -- 给客户端的：自己开的 / 坐的飞机
  local vehState0 = G.vehState
  function G.vehState(P)
    local e = P.vehicle
    if e and e.air then
      if not e.alive then return nil end
      return { id = e.id, m = e.def.id, air = true, pilot = e.driver == P, load = e.load, stores = e.stores, gun = e.gunAmmo, flares = e.flares, home = e.home,
        ground = e.onGround == true, uav = (P.remote == e) or nil, fuel = e.fuel, fuelX = e.fuelX,
        v = (not e.onGround and e.vel and e.vel.Magnitude > 1) and e.vel or nil }   -- 空中出生的初速（Fly.lua begin 接着这个速度飞）
    end
    if vehState0 then return vehState0(P) end
    return nil
  end

  ---------------------------------------------------------------- 每帧：机组跟着飞机走；没人开的飞机掉下来；落地补弹

  -- 高速飞行的前方预加载（用户 11-28「飞机飞太快 地图加载跟不上 做一个流体预加载 根据飞机的速度和方向」）：
  --   开了 streaming 时客户端只收到加载中心（藏起来的人物，跟着飞机挪）四周一圈；一秒飞一两千格时前面的房子、地形细节来不及送到。
  --   给开飞机的人加一个「前方加载点」（Player:AddReplicationFocus）：每 0.25 秒挪到这架飞机按现在的速度、方向 3.5 秒后到的地方
  --   （最远 3000 格，不低于地面），服务器按它把前方那一片先送过去；慢下来（每秒 60 格以下）、下飞机、飞机没了就撤掉
  -- 11-28 用户「然后现在开飞机太卡了」：前方加载点让客户端一直多收一大片零件（加载半径 4096 格，前面再多一圈）——
  --   收紧：每秒 250 格以上才挂（原来 60，慢飞的直升机、起飞滑跑也挂着）、看 2.5 秒后（最远 2000 格，原来 3.5 秒 / 3000 格）、
  --   半秒挪一次（原来 0.25 秒）；飞到离地 1400 格（五百米）以上不挂：那么高看不清地上的细节，本来那一圈就够了
  local AHEAD_T, AHEAD_MAX, AHEAD_MIN_V, AHEAD_DT, AHEAD_AGL = 2.5, 2000, 250, 0.5, 1400
  --   光电吊舱放大看远处（用户 11-28「吊舱ui和战雷对其 加一个LOD」）：吊舱看着的那一点（客户端每次同步发的瞄准点，开着吊舱时就是吊舱十字下面）
  --   离飞机 600 格以上也加一个加载点——几公里外的房子、车、地形细节先送过来，放大了看得见（客户端的树按放大后的距离挑版本，Scenery.lua）
  local focusF = nil
  local focusSet = {}   -- 挂着加载点的飞机（飞机从 aircraft 里拿掉以后也要撤）
  local function focusOff(e, key)
    local f = e.focus and e.focus[key]
    if not f then return end
    if G.streamFocus and f.pl then G.streamFocus(f.pl, f.part, false) end
    f.part:Destroy()
    e.focus[key] = nil
    if not next(e.focus) then e.focus = nil focusSet[e] = nil end
  end
  local function focusAllOff(e)
    if not e.focus then return end
    local keys = {}
    for k in pairs(e.focus) do keys[#keys + 1] = k end
    for _, k in ipairs(keys) do focusOff(e, k) end
  end
  local function focusAt(e, key, pl, p)
    local f = e.focus and e.focus[key]
    if f and f.pl ~= pl then focusOff(e, key) f = nil end
    if f then f.part.CFrame = CFrame.new(p) return end
    if not (focusF and focusF.Parent) then
      focusF = Instance.new("Folder")
      focusF.Name = "StreamAhead"
      focusF.Parent = workspace
    end
    local part = Instance.new("Part")
    part.Name = key .. "_" .. tostring(e.id)
    part.Anchored, part.CanCollide, part.CanQuery, part.CanTouch = true, false, false, false
    part.Transparency, part.Size = 1, V(1, 1, 1)
    part.CFrame = CFrame.new(p)
    part.Parent = focusF
    e.focus = e.focus or {}
    e.focus[key] = { part = part, pl = pl }
    focusSet[e] = true
    G.streamFocus(pl, part, true)
  end
  local function aheadStep(e, D, dt)
    if not G.streaming or not D or D.remote == e or not e.alive then focusAllOff(e) return end
    e.focusAcc = (e.focusAcc or 0) + dt
    if e.focus and e.focusAcc < AHEAD_DT then return end
    e.focusAcc = 0
    local p0 = e.root.CFrame.Position
    local v = e.vel or V()
    local spd = v.Magnitude
    local agl = p0.Y - math.max(surface(p0.X, p0.Z), 0)
    if spd >= AHEAD_MIN_V and agl < AHEAD_AGL then
      local p = p0 + v.Unit * math.min(spd * AHEAD_T, AHEAD_MAX)
      focusAt(e, "ahead", D.pl, V(p.X, math.max(p.Y, surface(p.X, p.Z) + 20, 0), p.Z))
    else
      focusOff(e, "ahead")
    end
    local a = e.eoOn and e.aim
    if typeof(a) == "Vector3" and (a - p0).Magnitude > 600 then
      focusAt(e, "look", D.pl, a + V(0, 20, 0))
    else
      focusOff(e, "look")
    end
  end
  G.airAhead = function(e) return e and e.focus and e.focus.ahead and e.focus.ahead.part end   -- 测试用
  G.airLook = function(e) return e and e.focus and e.focus.look and e.focus.look.part end

  ---------------------------------------------------------------- 空中相撞（用户 11-28「然后飞机要有物理引擎能相撞」）
  --   天上的飞机两两查（每秒 30 次）：每架算一个球——固定翼取机身长、翼展里大的那个的三成（机身、机翼大概就在这个圈里），
  --   直升机按旋翼半径；两架各自从上次查到这次走过的那一段按匀速算，最近的时候离多近（迎头对飞一秒合起来三四千格，
  --   只看这一帧的位置两架一帧就穿过去了）。近到两个球半径和的一半多（0.55）以内是正面撞上：两架都毁，火球在撞的地方；
  --   碰到球边（翼尖、旋翼擦过）：各打掉一半血，伤在撞的那一边（战雷式部件伤害：机翼、尾翼、旋翼）。
  --   撞的是敌机：算对面的人打的（拿分、记击落，同战雷撞掉敌机）；友军、没人开的算坠毁。地上停着、滑跑的不算（并排起飞的两架挨得近）
  local COL_K, COL_HARD = 0.3, 0.55
  local colAcc = 0
  G.airCollisions = 0   -- 测试用
  local function colR(e)
    local d = e.def
    if d.kind == "heli" then return math.max((d.rotor and d.rotor.r or 0) * 0.92, (d.L or 40) * COL_K) end
    return math.max(d.L or 40, d.W or 30) * COL_K
  end
  local function hitBy(e, other)
    if other.team ~= e.team and other.driver and other.driver.pl then
      return { P = other.driver, team = other.team, name = other.driver.pl.DisplayName, why = "collide" }
    end
    return { team = "none", name = "collide" }
  end
  local function collideStep()
    local list = {}
    for _, e in ipairs(aircraft) do
      if e.alive and not e.onGround and e.root and e.root.Parent then
        local p = e.root.CFrame.Position
        list[#list + 1] = { e = e, p0 = e.colPrev or p, p1 = p, r = colR(e) }
        e.colPrev = p
      else
        e.colPrev = nil
      end
    end
    for i = 1, #list - 1 do
      local A = list[i]
      for j = i + 1, #list do
        local B = list[j]
        local R = A.r + B.r
        -- 先粗筛：两段的包围盒隔得比半径和还远就不用算
        local ax0, ax1 = math.min(A.p0.X, A.p1.X), math.max(A.p0.X, A.p1.X)
        local bx0, bx1 = math.min(B.p0.X, B.p1.X), math.max(B.p0.X, B.p1.X)
        if ax0 - R <= bx1 and bx0 - R <= ax1 then
          local d0 = A.p0 - B.p0
          local dv = (A.p1 - A.p0) - (B.p1 - B.p0)
          local vv = dv:Dot(dv)
          local tt = (vv > 1e-6) and math.clamp(-d0:Dot(dv) / vv, 0, 1) or 1
          local gap = (d0 + dv * tt).Magnitude
          if gap < R and A.e.alive and B.e.alive then
            local pa = A.p0 + (A.p1 - A.p0) * tt
            local pb = B.p0 + (B.p1 - B.p0) * tt
            local mid = pa + (pb - pa) * (A.r / R)
            G.airCollisions += 1
            -- 先把两边是谁记下来（先毁的那架开的人马上被清下来，后面那架就记不到他头上了）
            local hits = { { A.e, hitBy(A.e, B.e) }, { B.e, hitBy(B.e, A.e) } }
            if gap < R * COL_HARD then   -- 正面撞上：两架都毁（空中炸开：WreckWhy = blast）
              G.fx({ k = "boom", p = mid, s = 3.2, c = "wreck" })
              for _, q in ipairs(hits) do
                q[1].crashWhy = "blast"
                G.wtRaw = true
                local ok, err = pcall(G.damageEnt, q[1], 1e9, q[2])
                G.wtRaw = nil
                if not ok then G.reportError("空中相撞", err) end
              end
            else   -- 擦过：各打掉一半血，伤在撞的那一边
              G.fx({ k = "boom", p = mid, s = 1.4, c = "wreck" })
              for _, q in ipairs(hits) do
                local e = q[1]
                G.wtPos = mid
                local ok, err = pcall(G.damageEnt, e, (e.maxHp or e.hp or 600) * 0.5, q[2])
                G.wtPos = nil
                if not ok then G.reportError("空中擦碰", err) end
              end
            end
          end
        end
      end
    end
  end

  G.airCollideStep = collideStep   -- 测试用
  G.airColR = colR

  local gunAcc = 0
  G.onFrame(function(dt)
    gunAcc += dt
    if gunAcc >= 0.1 then
      stepGuns(gunAcc)
      gunAcc = 0
    end
    colAcc += dt
    if colAcc >= 1 / 30 then
      colAcc = 0
      collideStep()
    end
    local t = now()
    for e in pairs(focusSet) do
      if not e.alive or not e.model.Parent or e.driver == nil then focusAllOff(e) end
    end
    for _, e in ipairs(table.clone(aircraft)) do
      local D = e.driver
      if D and (not D.alive or not D.char or not D.char.Parent or G.P[D.pl] ~= D) then
        e.driver = nil
        e.emptyAt = t
        e.trig = false
        e.model:SetAttribute("Driver", 0)
        if D.remote == e then D.remote = nil end
        if e.def.drone then startLoiter(e) end
        D = nil
      end
      for i = #e.pass, 1, -1 do
        local Q = e.pass[i]
        if not Q.alive or not Q.char or not Q.char.Parent or G.P[Q.pl] ~= Q then table.remove(e.pass, i) end
      end
      if D and D.char and D.remote ~= e then D.char:PivotTo(e.root.CFrame) end
      for i, Q in ipairs(e.pass) do if Q.char then Q.char:PivotTo(e.root.CFrame * CF(((i % 2) * 2 - 1) * 2, 0, -2 + i * 2.5)) end end
      aheadStep(e, D, dt)
      if e.alive then burnFuel(e, dt) end
      if e.alive and e.oobUntil and t >= e.oobUntil then   -- 读秒读完了客户端却不再报位置（掉线、卡住）：照样判毁
        e.oobUntil = nil
        oobShow(e, nil)
        crash(e, "bounds")
      end
      if e.alive and not D and not e.ai then   -- e.ai：电脑开的（AIAir.lua 每帧自己飞）
        local p = e.root.CFrame.Position
        local g = seenSurface(p.X, p.Z)
        local agl = p.Y - math.max(g, 0) - e.def.gearH
        if e.loit and (t >= e.loit.T or (e.fuel or 1) <= 0) then   -- 盘旋到时候了、或者油烧干了：掉下来
          e.loit = nil
          e.model:SetAttribute("Loiter", false)
        end
        if e.loit and not e.onGround then   -- 断了链路的无人机：自动盘旋，等操作员重连
          loiterStep(e, dt)
        elseif agl > 3 and not e.onGround then   -- 没人开、在天上：往下掉，机头慢慢栽下去
          e.vel = (e.vel or V()) + V(0, -GRAV * 0.8, 0) * dt
          e.vel = e.vel * (1 - 0.15 * dt)
          local np = p + e.vel * dt
          local look = e.vel.Magnitude > 5 and e.vel.Unit or e.root.CFrame.LookVector
          if math.abs(look.Y) > 0.97 then   -- 几乎竖直往下掉（悬停时跳伞、原地放出来的）：留一点机头原来的朝向，不然 lookAt 退化成 NaN，位置跟着变 NaN
            local h = V(e.root.CFrame.LookVector.X, 0, e.root.CFrame.LookVector.Z)
            if h.Magnitude < 0.05 then h = V(0, 0, -1) end
            look = (look + h.Unit * 0.3).Unit
          end
          G.moveEnt(e, CFrame.lookAt(np, np + look) * CFrame.Angles(0, 0, math.sin(t * 1.3) * 0.4))
          if np.Y < math.max(seenSurface(np.X, np.Z), -1) + 2 then crash(e, "ground") end
        elseif not e.onGround then   -- 掉到地面 / 海面上：海里、或者还很快，就是摔了（原来停在离地 3 格的地方漂着不炸）；慢慢落在陆地 / 甲板上才算停住
          if (g <= 0.5 and not AD.onDeck(Map, p.X, p.Z)) or (e.vel and e.vel.Magnitude > 25) then
            crash(e, "ground")
          else
            e.onGround, e.vel = true, V()
          end
        elseif e.emptyAt and t - e.emptyAt > 90 then   -- 停着没人开 90 秒：收走（不算冷却）
          for i, x in ipairs(aircraft) do if x == e then table.remove(aircraft, i) break end end
          G.removeEnt(e)
        end
      end
      -- 落地补给（用户 11-25「回跑道降落补给也做出来」，照战雷）：落在自己的机场 / 甲板上停稳 3 秒，地勤开始干活——
      --   油按时间加（SUP_T 秒加到出发时选的油量），弹药、热诱弹、副油箱到时候一起挂上；同时修：机身血每秒一成，
      --   战雷式部件（WtAir.lua wtaRepair：发动机、机翼、尾翼、油箱、操纵面、飞行员，灭火、堵漏、修起落架）每秒修 8 点多；
      --   Rest 属性给平显看（Fly.lua）：1～3 停稳倒计时、10 在自己的机场 / 甲板上还在滑、−1 补给 / 维修中（RestK 进度 0～1）、−2 全好了、−3 这里补不了
      local rest, restK = 0, nil
      if e.alive and e.onGround then
        local fixed0 = (not G.wtaFixK or G.wtaFixK(e) >= 1) and e.hp >= e.maxHp
        if not landedHome(e) then
          rest = -3
          e.restT = 0
        elseif e.vel and e.vel.Magnitude < 4 then
          e.restT = (e.restT or 0) + dt
          if e.restT > REST_WAIT then
            if not e.rearmed then
              if not e.supK then e.supK, e.fuel0 = 0, e.fuel or 0 end
              e.supK = math.min(1, e.supK + dt / SUP_T)
              e.fuel = e.fuel0 + math.max(0, (e.fuelSel or 1) - e.fuel0) * e.supK
              pushFuel(e)
              if e.supK >= 1 then
                e.rearmed, e.supK = true, nil
                e.fuel = math.max(e.fuel or 0, e.fuelSel or 1)   -- 加油：加到出发时选的油量（副油箱在 fillStores 里挂回去加满）
                fillStores(e)
                if e.driver then
                  G.msg(e.driver.pl, "good", "ui.rearmed")
                  G.pushOne(e.driver)
                end
              end
            end
            local partsOk = true
            if G.wtaRepair and not G.wtaNoRepair then partsOk = G.wtaRepair(e, dt) end   -- G.wtaNoRepair：测部件伤害的测试（停在自己营地边上挨打）
            if e.hp < e.maxHp then
              e.hp = math.min(e.maxHp, e.hp + e.maxHp * 0.1 * dt)
              e.model:SetAttribute("Hp", math.floor(e.hp))
            end
            local done = e.rearmed and partsOk and e.hp >= e.maxHp
            rest = done and -2 or -1
            if not done then
              restK = math.min(e.rearmed and 1 or (e.supK or 0), e.hp / math.max(1, e.maxHp), (G.wtaFixK and G.wtaFixK(e)) or 1)
              restK = math.floor(restK * 100) / 100
            end
          else
            rest = math.max(1, math.ceil(REST_WAIT - e.restT))
          end
        else
          rest = (e.rearmed and fixed0) and 0 or 10   -- 补好了的在跑道上滑（起飞滑跑）：不写字
          e.restT = 0
        end
      else
        e.restT, e.rearmed, e.supK = 0, false, nil   -- 飞起来了：下次落地再补
      end
      if e.alive and e.model and e.model:GetAttribute("RestK") ~= restK then e.model:SetAttribute("RestK", restK) end
      if e.alive and e.model and e.model:GetAttribute("Rest") ~= rest then e.model:SetAttribute("Rest", rest) end
    end
  end)

  G.on("died", function(P)
    local e = P.vehicle
    if e and e.air then unseat(P, e, false) end
  end)
  G.on("left", function(P)
    local e = P.vehicle
    if e and e.air then unseat(P, e, false) end
  end)
  G.on("roundStart", function()
    local keep = {}   -- 训练场里试驾的飞机、靶机不动（同 Armor.lua）
    for _, e in ipairs(aircraft) do
      if e.alive and (e.testDrive or e.testDummy) then keep[#keep + 1] = e else G.removeEnt(e) end
    end
    table.clear(aircraft)
    for _, e in ipairs(keep) do table.insert(aircraft, e) end
    pending = { atk = {}, def = {} }
  end)
end

return Air

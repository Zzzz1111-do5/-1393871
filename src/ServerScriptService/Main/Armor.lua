--!native
--!optimize 2
-- Roblox全面大战场——地面载具（坦克、装甲车、防空、火炮）：部署（名额、冷却）、开车（位置由开车的客户端算，服务器查速度、查下水）、
--   开火（主炮炮弹有弹道、并列机枪直射、榴弹炮 / 火箭炮曲射）、烟幕弹（从型号规定的发射筒打出去，落地起烟团，挡住机器人的视线）、
--   下车 / 上车、被毁（车组阵亡、残骸烧一会儿、这个名额冷却）
--   车都在地图里的生成点生成（Depots.lua）：守方营地车场；攻方登陆平台旁的水面——两栖的自己游，不会游的站在 726 气垫艇上连艇一起开，冲上岸放下车
local RS = game:GetService("ReplicatedStorage")

local Armor = {}

function Armor.init(G)
  local Config, Map = G.Config, G.Map
  local VD = require(RS:WaitForChild("VehDefs"))
  local FD = require(RS:WaitForChild("FortDefs"))
  local BAL = require(RS:WaitForChild("Ballistics"))
  local AD = require(RS:WaitForChild("AirDefs"))   -- 地空导弹（铠甲-S1 的 57E6）的飞行参数、外形
  local VC = require(RS:WaitForChild("VehCollide"))   -- 撞车、翻车、摔落（用户「把123做掉」③）
  -- 坦克炮按弹种的一份武器表（伤害倍数、爆炸半径按弹种改；Ballistics.AMMO 的 vs / splash）
  local ammoW = {}
  local function weaponOf(wid, w, key)
    local a, k = BAL.ammo(wid, key)
    if not a then return w, nil, nil end
    local id = wid .. ":" .. k
    if not ammoW[id] then
      local c = table.clone(w)
      c.vs = table.clone(w.vs or {})
      for t, m in pairs(a.vs or {}) do c.vs[t] = (c.vs[t] or 1) * m end
      c.splash = (w.splash or 6) * (a.splash or 1)
      c.tb = a.hef or nil   -- 温压战斗部（9M120-1F）：爆炸画成燃料雾 + 云爆火球（Ents.lua boomKind → "tb"）
      c.ammo, c.base = k, w   -- base：原来那门炮的武器表（比较是哪门炮用）
      -- 12-04（弹药照战雷那辆车的弹药表）：烟幕弹落点起烟（Ents.lua → G.smokeAt）；近炸 / 定时引信的榴弹从飞机旁边飞过就炸（Ents.lua proxAir）、也打得掉来袭的弹（prox）；
      --   发射架上换一型导弹（BMP-1P 的 9M113、陶式 2A / 2B、9M133FM-3……）：速度、射程照那一型（战雷资料卡；原来整具发射架一个数）
      if a.smoke then c.smokeShell = 1.25 end
      if a.prox then c.prox, c.proxAir = true, 9 end
      if a.ota then c.ota = a.ota * BAL.S end   -- 掠飞攻顶（G.atgmStep）
      if w.kind == "atgm" and a.cls == "atgm" and a.wt then
        if a.wt.spd then c.speed = a.wt.spd * BAL.S end
        if a.wt.rng then c.range = a.wt.rng * 1000 * BAL.S end
        if a.beam ~= nil then c.beam = a.beam end
        if a.wt.gd == "Manual (MCLOS)" then c.mclos = true end   -- 手控导弹（战雷资料卡的制导方式：9M14、红箭-73）
      end
      ammoW[id] = c
    end
    return ammoW[id], a, k
  end
  G.tankWeaponOf = weaponOf   -- AIVeh.lua 也用
  local samW = {}   -- 换了型的地空导弹的飞行参数（[武器][哪一型] = 表）
  -- 弹带里的一发（Ballistics 的 belt：BMPT 的 2A42 一发 AP-T 一发榴弹……）：k 是那一发的弹（不在这门炮的弹种表里，单独做一份武器表）
  local function roundOf(wid, w, k)
    local a = BAL.AMMO[k]
    if not a then return w, nil end
    local id = wid .. ":" .. k
    if not ammoW[id] then
      local c = table.clone(w)
      c.vs = table.clone(w.vs or {})
      for t, m in pairs(a.vs or {}) do c.vs[t] = (c.vs[t] or 1) * m end
      c.splash = (w.splash or 6) * (a.splash or 1)
      c.ammo, c.base = k, w
      ammoW[id] = c
    end
    return ammoW[id], a
  end
  -- 这一发是弹带里的哪一种（e.beltN 数着打了第几发，同一辆车的同一门炮接着轮）：不是弹带原样返回
  --   第三个返回值（12-19 第九十八包，战雷那样只有曳光弹画光）：弹带里有曳光弹的——这一发是曳光弹 true、不是 false（客户端不画那道光）；
  --   弹带里一发曳光弹都没有的、不是弹带的：nil（照旧每发都画，不然整条弹带打出去什么也看不见）
  local beltTr = {}
  function G.beltRound(e, wid, w, ww, a)
    if not (a and a.belt) then return ww, a end
    e.beltN = e.beltN or {}
    local n = (e.beltN[wid] or 0) + 1
    e.beltN[wid] = n
    local has = beltTr[a]
    if has == nil then
      has = false
      for _, k in ipairs(a.belt) do
        local r = BAL.AMMO[k]
        if r and r.tr then has = true break end
      end
      beltTr[a] = has
    end
    local ww2, a2 = roundOf(wid, w, a.belt[(n - 1) % #a.belt + 1])
    return ww2, a2, (has and a2) and (a2.tr == true) or nil
  end
  G.trOf = function(a, trf) if trf ~= nil then return trf end return (a and a.tr) and true or nil end   -- 发出去的炮弹 tracer 字段
  local V = Vector3.new
  local CF = CFrame.new
  local now = os.clock
  local CATS = Config.VehicleCats
  local SM = VD.SMOKE
  local GROUND = { tank = true, apc = true, aa = true, arty = true }

  local vehicles = {}   -- 活着的载具实体
  local pending = { atk = {}, def = {} }   -- [cat] = { 冷却到什么时候, … }（被毁的车占着名额）
  G.vehicles = vehicles

  ---------------------------------------------------------------- 名额

  local function used(team, cat)
    local n = 0
    for _, e in ipairs(vehicles) do
      if e.alive and e.team == team and e.vcat == cat and not e.ai then n += 1 end   -- AI 开的车（AIVeh.lua）不占玩家的名额
    end
    local t = now()
    local list = pending[team][cat] or {}
    for i = #list, 1, -1 do
      if list[i] <= t then table.remove(list, i) else n += 1 end
    end
    pending[team][cat] = list
    return n
  end
  -- 每类：在用、上限、要等多久（满了而且有在冷却的）
  function G.vehAvail(team)
    local out = {}
    local tn = G.teamCount(team)
    for cat in pairs(GROUND) do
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

  -- 这一队能开的型号（爱国者要等有飞机）
  function G.vehModels(team)
    local out = {}
    for _, cat in ipairs(Config.VehicleOrder) do
      if GROUND[cat] then
        for _, id in ipairs(Config.TeamVehicles(team, cat)) do   -- 两边的型号都能开（Config.CrossVehicles）
          local d = VD.get(id)
          if d and not d.needsAir then table.insert(out, id) end
        end
      end
    end
    return out
  end

  ---------------------------------------------------------------- 摆车

  -- (x, z) 附近一块够平、够大的地（四个角高度差小）
  -- 车头前方 ahead 格的路能不能开出去：坡不比 Drive.lua 能爬的陡、不下海、不顶着房子 / 帐篷 / 旗杆 / 工事（面朝 ±Z 时按轴对齐的方框查）
  local function laneClear(px, pz, d, face, ahead)
    local h0 = Map.height(px, pz)
    for s = d.L * 0.5 + 4, d.L * 0.5 + ahead, 4 do
      local h1 = Map.height(px + face.X * s, pz + face.Z * s)
      if h1 < 0.6 or (h1 - h0) / 4 > 0.7 then return false end
      h0 = h1
    end
    if not G.spotClear then return true end
    local mid = d.L * 0.5 + ahead * 0.5
    return G.spotClear(px + face.X * mid, pz + face.Z * mid, d.W * 0.5 + 1, ahead * 0.5, d.H)
  end
  -- face：车头朝哪（给了就再要求车头前方几个车长开得出去——营地里车头正对着房子、旗杆的话一出生就开不动）
  local function parkAt(x, z, r0, r1, d, face)
    for try = 1, 60 do
      local a, r = math.random() * math.pi * 2, r0 + math.random() * (r1 - r0)
      local px, pz = x + math.cos(a) * r, z + math.sin(a) * r
      local ok = true
      local hs = {}
      for _, o in ipairs({ { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } }) do
        local h = Map.height(px + o[1] * d.W * 0.5, pz + o[2] * d.L * 0.5)
        if h < 0.6 then ok = false break end
        table.insert(hs, h)
      end
      if ok then
        local lo, hi = math.min(table.unpack(hs)), math.max(table.unpack(hs))
        -- 还要空着：不压在房子、帐篷、工事、钢刺猬上（Forts 的 G.spotClear）；前 40 次还要车头前方开得出去，找不到再放宽
        if hi - lo < d.L * 0.18 and (not G.spotClear or G.spotClear(px, pz, d.W * 0.5 + 1, d.L * 0.5 + 1, d.H))
          and (not face or try > 40 or laneClear(px, pz, d, face, d.L * 3)) then return px, pz end
      end
    end
    return x, z
  end
  -- 车底在 (x, z)、朝向 face 时的车底 CFrame（按四个角的地面高度定俯仰、侧倾）
  local LIFT_UV = { -0.45, 0, 0.45 }   -- 车底下 3 × 3 个点（原来每次现建两张表；12-02）
  local function baseAt(d, x, z, face)
    face = V(face.X, 0, face.Z)
    if face.Magnitude < 0.01 then face = V(0, 0, -1) end
    face = face.Unit
    local right = V(-face.Z, 0, face.X)
    -- 两栖车在深水里浮着：车底在吃水线（同客户端 Drive.lua 的 baseAt）。原来照 Map.ground 摆——赤桥雪谷的河床比水面低十几格，
    --   电脑开的两栖车下了河整车沉在水底下开（12-19 测出来的；阿哈加尔没有水，看不出来）
    local draft = d.amphib and (d.hullH or d.H * 0.6) * 0.55 or nil
    local function gh(p)
      local g = Map.ground(p.X, p.Z)
      if draft and g < -draft then return -draft end
      return g
    end
    local c = V(x, 0, z)
    local f, b = c + face * d.L * 0.4, c - face * d.L * 0.4
    local l, r = c - right * d.W * 0.4, c + right * d.W * 0.4
    local yf, yb, yl, yr = gh(f), gh(b), gh(l), gh(r)
    local y = (yf + yb + yl + yr) / 4
    -- 坡顶、山脊上四角的平面会切进地里：车底下再取 9 个点，冒出平面就整车抬起来（同客户端 Drive.lua）
    local gf, gr = (yf - yb) / (d.L * 0.8), (yr - yl) / (d.W * 0.8)
    local lift = 0
    for _, u in ipairs(LIFT_UV) do
      for _, s in ipairs(LIFT_UV) do
        local p = c + face * (u * d.L) + right * (s * d.W)
        local over = gh(p) - (y + gf * u * d.L + gr * s * d.W)
        if over > lift then lift = over end
      end
    end
    if lift > 0.2 then y += lift - 0.2 end
    local fwd = (V(f.X, yf, f.Z) - V(b.X, yb, b.Z)).Unit
    local side = (V(r.X, yr, r.Z) - V(l.X, yl, l.Z)).Unit
    local up = side:Cross(fwd).Unit
    return CFrame.fromMatrix(V(x, y, z), side, up, -fwd)
  end
  G.vehBaseAt = baseAt
  local function rootFromBase(d, base) return base * CF(0, d.H / 2, 0) end
  local function baseOf(e) return e.root.CFrame * CF(0, -e.def.H / 2, 0) end
  G.vehBaseOf = baseOf

  ---------------------------------------------------------------- 车组（开车的人）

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

  -- asPass：坐后面当乘客（用户 11-24：运兵车、步战车要真的能载人）——人藏进车里、跟着车走，不开车、不开火
  local function seat(P, e, asPass)
    local char = P.char
    if not char then return end
    local hrp = char:FindFirstChild("HumanoidRootPart")
    if hrp then hrp.Anchored = true end
    hideChar(char, true)
    P.vehicle = e
    if asPass then
      e.pass = e.pass or {}
      table.insert(e.pass, P)
      e.model:SetAttribute("Pass", #e.pass)
    else
      e.driver = P
      e.emptyAt = nil
      e.model:SetAttribute("Driver", P.pl.UserId)
    end
    char:PivotTo(e.root.CFrame)
    G.pushOne(P)
  end

  local function unseat(P, e, place)
    if P.vehicle == e then P.vehicle = nil end
    local wasPass = false
    for i, Q in ipairs(e.pass or {}) do
      if Q == P then
        table.remove(e.pass, i)
        wasPass = true
        e.model:SetAttribute("Pass", #e.pass)
        break
      end
    end
    if e.driver == P then
      e.driver = nil
      e.emptyAt = now()
      e.model:SetAttribute("Driver", 0)
    end
    local char = P.char
    if char and char.Parent and place then
      hideChar(char, false)
      local hrp = char:FindFirstChild("HumanoidRootPart")
      local base = baseOf(e)
      -- 开车的从左边下；乘客从车尾（步战车、运兵车的后门）下，几个人错开一点
      local side = wasPass and (base * CF(((#(e.pass or {}) % 3) - 1) * 2.2, 0, e.def.L / 2 + 3.5)) or (base * CF(-(e.def.W / 2 + 4), 0, 0))
      local x, z = side.Position.X, side.Position.Z
      if hrp then hrp.Anchored = false end
      char:PivotTo(CFrame.lookAt(V(x, Map.ground(x, z) + 3.5, z), V(x, Map.ground(x, z) + 3.5, z) + base.LookVector))
    end
    G.pushOne(P)
  end

  ---------------------------------------------------------------- 新车、被毁

  local TM = require(RS:WaitForChild("TankMods"))
  -- mods：改装（TankMods，客户端改装界面选的；AI 的车、没选的用默认）——型号数据按它改一份（车速、武器表），爆反、主动防御按它装
  -- 残骸（用户 11-25「全部都做」②：战雷里打爆的车整局留在原地，烧黑的车壳能当掩体）：留到这一局结束；
  --   一局里太多了（Config.Wt.wreckMax，默认 30 辆）最早的那辆先收——几十辆车壳的零件客户端也要画
  local wrecks = {}
  local function keepWreck(e)
    table.insert(wrecks, e)
    local cap = (Config.Wt and Config.Wt.wreckMax) or 30
    while #wrecks > cap do
      local old = table.remove(wrecks, 1)
      if old then G.removeEnt(old) end
    end
    -- 12-02 用户「游戏内被干掉的载具10秒后消失」：残骸烧 10 秒就收走（原来整局留着当掩体）；试驾场、武器测试场的靶车也一样（到时候再来一辆）
    task.delay((Config.Wt and Config.Wt.wreckKeep) or 10, function()
      for i, x in ipairs(wrecks) do if x == e then table.remove(wrecks, i) break end end
      pcall(G.removeEnt, e)
    end)
  end
  -- 炮管的命中盒（用户 11-29「机炮和坦克炮和导弹是能打烂炮管的」）：车的命中盒是车体那么大的一个方块，伸出车体的那截炮管原来打不着——
  --   每辆有炮的车另放一根细长的方块顺着炮管（炮耳轴前 1.2 格到炮口；双联炮两根都包住），每帧跟着车、炮塔转角、炮管俯仰摆（G.onFrame）；
  --   打在它上面的炮弹、导弹交给 Wt.lua G.wtBarrelHit
  -- 12-01（真外形，WtDamage.hitPlate）：车体（连履带、侧裙）伸出 Root 的另放一个车体命中盒 HullHit（WtDamage 外形的 hb），
  --   炮塔转到侧面时尾舱、炮塔伸出 Root 的另放一个跟着炮塔转的 TurHit（炮塔外形连车长塔的包围盒 tbb）——都不挡人、只给射线碰，
  --   碰到了照样按真外形算打没打着（Ents.lua）；Root 的大小别处拿来算车撞车，不动它
  local function placeGunHit(e)
    local cf = e.root.CFrame
    if e.ghCF == cf and e.ghTy == e.ty and e.ghGp == e.gp then return end
    e.ghCF, e.ghTy, e.ghGp = cf, e.ty, e.gp
    local base = cf * CF(0, -e.def.H / 2, 0)
    local gh = e.gunHit
    if gh and gh.Parent then gh.CFrame = VD.gunCF(e.def, base, e.ty, e.gp) * CF(e.ghOff or V(0, 0, -(1.2 + e.ghLen / 2))) end
    local hh = e.hullHit
    if hh and hh.Parent then hh.CFrame = base * CF(e.hhOff) end
    local th = e.turHit
    if th and th.Parent then th.CFrame = VD.turretCF(e.def, base, e.ty) * CF(e.thOff) end
  end
  G.placeGunHit = placeGunHit   -- 测试用
  local WDm = require(RS:WaitForChild("WtDamage"))
  local function queryPart(e, name, size)
    local p = Instance.new("Part")
    p.Name = name
    p.Size = size
    p.Transparency, p.CanCollide, p.CanTouch, p.CanQuery, p.Anchored, p.CastShadow = 1, false, false, true, true, false
    p.Parent = e.model
    return p
  end
  local function addShapeHits(e, d)
    if not (d.cat == "tank" or d.cat == "apc" or d.cat == "aa" or d.cat == "arty") then return end
    local sh = WDm.shape(d)
    local b = sh.hb
    if b then
      e.hullHit = queryPart(e, "HullHit", V(b[4] - b[1], b[5] - b[2], b[6] - b[3]))
      e.hhOff = V((b[1] + b[4]) / 2, (b[2] + b[5]) / 2, (b[3] + b[6]) / 2)
    end
    local t = sh.tbb
    if t and d.turret then
      -- 炮塔转一圈扫过的范围（转轴为圆心、包围盒最远的角为半径）伸出 Root 才放
      local tp = d.turret.pivot
      local r = 0
      for _, x in ipairs({ t[1], t[4] }) do
        for _, z in ipairs({ t[3], t[6] }) do r = math.max(r, math.sqrt(x * x + z * z)) end
      end
      if math.abs(tp.X) + r > d.W / 2 + 0.3 or math.abs(tp.Z) + r > d.L / 2 + 0.3 or tp.Y + t[5] > d.H + 0.3 then
        e.turHit = queryPart(e, "TurHit", V(t[4] - t[1], t[5] - t[2], t[6] - t[3]))
        e.thOff = V((t[1] + t[4]) / 2, (t[2] + t[5]) / 2, (t[3] + t[6]) / 2)
      end
    end
  end
  -- 这辆车给射线碰的几个盒子（Root、车体命中盒、炮塔命中盒；炮管的 GunHit 不算：它另按炮管挨打算）
  function G.vehHitParts(e)
    local out = { e.root }
    if e.hullHit then out[#out + 1] = e.hullHit end
    if e.turHit then out[#out + 1] = e.turHit end
    return out
  end
  local function addGunHit(e, d)
    if not (d.gun and d.turret and (d.gun.len or 0) > 2) then return end
    local gh = Instance.new("Part")
    gh.Name = "GunHit"
    local hb = d.gun.hit
    if hb then
      -- 12-02：会俯仰的不是炮管、是一整包发射箱的（NASAMS：VehDefs gun.hit = { size, off }，耳轴系里的盒子，照模型量的）——
      --   整包发射箱当「炮管」挨打（原来只有顺着轴线一根 0.6 格见方的细条，打在发射箱上穿过去）
      e.ghLen, e.ghOff = hb.size.Z, hb.off
      gh.Size = hb.size
    else
      local r = math.max(0.32, (d.gun.cal or 0.3) * 1.25)
      local span = 0
      for _, b in ipairs(d.gun.barrels or {}) do span = math.max(span, math.abs(b.X) * 2) end
      e.ghLen = math.max(1, d.gun.len - 1.2)
      gh.Size = V(r * 2 + span, r * 2, e.ghLen)
    end
    gh.Transparency, gh.CanCollide, gh.CanTouch, gh.CanQuery, gh.Anchored, gh.CastShadow = 1, false, false, true, true, false
    gh.Parent = e.model
    e.gunHit = gh
  end

  local function newVehicle(team, id, base, P, mods)
    local d = TM.applyDef(VD.get(id), mods)
    local c = CATS[d.cat]
    local mod = Config.VehicleMod[id] or {}
    local hp = math.floor(c.hp * (mod.hp or 1))
    -- solid：车是实心的，人走不过去、能站上去（用户：让载具建模变成实体）；开车、坐车的人锚定在车里，不受影响
    local e = G.newEnt({ kind = "veh", team = team, cat = c.tgt, hp = hp, size = V(d.W, d.H, d.L), cf = rootFromBase(d, base), solid = true,
      extra = { def = d, vcat = d.cat } })   -- 占领时不单算车：开车的人照常算一个
    e.model:SetAttribute("Model", id)
    if d.mods then e.model:SetAttribute("Mods", TM.encode(d.mods)) end   -- 客户端按它画发射器、加特林，改车速、武器表
    e.model:SetAttribute("Ty", 0)
    e.model:SetAttribute("Gp", 0)
    e.model:SetAttribute("Driver", 0)
    e.ty, e.gp = 0, 0
    e.pass = {}   -- 乘客（d.seats 个座位，步战车、运兵车、卡车）
    e.smokeLeft = SM.salvos
    e.smokeNext = 0
    e.wst = {}
    for _, wid in ipairs(d.weapons) do
      local w = VD.wOf(d, wid)   -- 机枪照战雷那一辆车（WtMg：一条弹带几发、一共带几发）
      e.wst[wid] = { mag = w.mag, reserve = w.reserve or 0, next = 0 }
    end
    e.lastSync = now()
    addGunHit(e, d)
    addShapeHits(e, d)
    placeGunHit(e)
    if G.eraSetup then G.try("爆反", G.eraSetup, e) end   -- Era.lua：原模型上的爆反块
    if G.kitSlatOf then G.try("栅栏", G.kitSlatOf, e) end   -- Kit.lua：栅栏装甲分段（能被一段段打掉）
    if d.kit and d.kit.plow then e.model:SetAttribute("Plow", 0) end   -- 扫雷犁（Kit.lua）：0 收着、1 放下、0.5 正在升
    if G.apsSetup then G.try("主动防御", G.apsSetup, e) end   -- Aps.lua
    if G.wtSetup then G.try("战雷伤害", G.wtSetup, e) end   -- Wt.lua：乘员、模块各自的血（战雷式伤害）
    if G.wtAmmoInit then G.try("配弹", G.wtAmmoInit, e, nil) end   -- Wt.lua ④：每种弹几发（默认配；玩家出车后 WtMatch 按他配的再配一遍）、待发弹架
    e.onDeath = function(self, src)
      G.try("载具被毁", function()
        self.alive = false
        self.wreck = true
        self.model:SetAttribute("Wreck", true)
        -- 战雷式伤害打死的（Wt.lua 给了 wtWhy）照真车：殉爆 Wt.lua 自己炸，乘员打光、烧毁不炸（客户端 WreckFx 画窜火、冒烟）
        if not self.wtWhy then G.fx({ k = "boom", p = self.root.CFrame.Position, s = 2.4, c = "wreck" }) end
        G.fx({ k = "wreck", id = self.id, p = self.root.CFrame.Position, life = 25 })
        if not self.ai then   -- AI 的车被毁不给玩家记冷却
          local list = pending[self.team][self.vcat] or {}
          table.insert(list, now() + (CATS[self.vcat].cd or 60))
          pending[self.team][self.vcat] = list
        end
        local D = self.driver
        if D then
          self.driver = nil
          D.vehicle = nil
          if D.char then
            hideChar(D.char, false)
            G.killCrew(D.char, src)
          end
          G.msg(D.pl, "bad", "ui.vehLost")
        end
        for _, Q in ipairs(self.pass or {}) do   -- 车里的乘客跟着阵亡（同直升机）
          Q.vehicle = nil
          if Q.char then
            hideChar(Q.char, false)
            G.killCrew(Q.char, src)
          end
          G.msg(Q.pl, "bad", "ui.vehLost")
        end
        self.pass = {}
        -- 科技树出的车（Tech.lua 记的 treeKey）写科技树里的名字，借来的型号也写自己的
        local nk = self.treeKey and ("tree." .. self.treeKey) or ("veh." .. self.def.id)
        if src and src.P and G.P[src.P.pl] == src.P then G.msg(src.P.pl, "kill", "ui.vehKilled", { k = nk }) end
        for i, x in ipairs(vehicles) do
          if x == self then table.remove(vehicles, i) break end
        end
      end)
      keepWreck(self)   -- 残骸烧 10 秒收走（12-02 用户「游戏内被干掉的载具10秒后消失」）
    end
    table.insert(vehicles, e)
    return e
  end
  G.newVehicle = newVehicle   -- AIVeh.lua：AI 开的车

  ---------------------------------------------------------------- 气垫艇（攻方不会游的车：登陆平台旁边站在气垫艇上生成，开车的人连艇一起开，冲上岸放下车、艇自己回去）

  local lcacs = {}
  local LCAC = VD.LCAC   -- 同登陆艇：岸防炮要中 3 发才沉；deck 是车底的高度
  G.LCAC = LCAC
  -- 车底在 base 时气垫艇的 CFrame：车停在艇的后半（往后 2 格），艇和车同一朝向
  --   冲上沙滩时艇跟着地面抬高（一层气垫托着），不陷进沙里
  local function lcacUnder(base)
    local look = V(base.LookVector.X, 0, base.LookVector.Z)
    look = (look.Magnitude > 0.01) and look.Unit or V(0, 0, -1)
    local g = Map.ground(base.Position.X, base.Position.Z)
    local p = V(base.Position.X, g + LCAC.y, base.Position.Z) + look * 2
    return CFrame.lookAt(p, p + look)
  end
  local function carryOn(veh, base)
    local boat = G.newEnt({ kind = "lcac", team = veh.team, cat = "ship", hp = LCAC.hp, size = LCAC.size, cf = lcacUnder(base), extra = { sea = true } })
    boat.veh, boat.state = veh, "carry"
    veh.lcac = boat
    veh.model:SetAttribute("Lcac", true)
    boat.model:SetAttribute("Carry", veh.id)   -- 客户端：开这辆车的人本地按自己的车摆这条艇（Drive.lua G.lcacUnderMine）
    boat.onDeath = function(self, src)
      if self.veh and self.veh.alive and self.veh.lcac == self then G.damageEnt(self.veh, 1e6, src) end   -- 艇沉了，车也没了
      self.state = "sunk"
      task.delay(3, function() G.removeEnt(self) end)
    end
    table.insert(lcacs, boat)
  end
  -- 车开上岸了：气垫艇放下车，停一会儿自己回去（收走）
  G.lcacUnder, G.lcacCarry = lcacUnder, carryOn
  local function dropOff(veh)
    local boat = veh.lcac
    veh.lcac = nil
    veh.model:SetAttribute("Lcac", false)
    if boat and boat.model then boat.model:SetAttribute("Carry", nil) end
    if boat and boat.alive then boat.veh, boat.state, boat.backAt = nil, "landed", now() + 8 end
  end
  G.lcacDropOff = dropOff
  local function stepLcacs(dt)
    for i = #lcacs, 1, -1 do
      local boat = lcacs[i]
      if not boat.alive then
        table.remove(lcacs, i)
      elseif boat.state == "carry" then
        local veh = boat.veh
        if not veh or not veh.alive or veh.lcac ~= boat then   -- 车被打爆、没人开收走了：艇也收走
          G.removeEnt(boat)
          table.remove(lcacs, i)
        end
      elseif boat.state == "landed" and now() >= boat.backAt then
        G.removeEnt(boat)
        table.remove(lcacs, i)
      end
    end
  end

  ---------------------------------------------------------------- 生成点（Depots.lua）摆一辆空车

  -- 陆地上停在地台上；登陆平台外的水面上站在气垫艇上（两栖车也坐艇：自己游太慢，三千多格要好几分钟）
  --   生成的人 30 秒内独占（别人上不去）；没人上 90 秒收走（不算冷却）
  function G.spawnGroundVeh(team, id, base, sea, P, mods)
    local d = VD.get(id)
    if not d then return nil end
    local face = V(base.LookVector.X, 0, base.LookVector.Z)
    if face.Magnitude < 0.01 then face = V(0, 0, -1) end
    face = face.Unit
    local p = base.Position
    local e
    if sea then
      local b = CFrame.lookAt(V(p.X, LCAC.deck, p.Z), V(p.X, LCAC.deck, p.Z) + face)
      e = newVehicle(team, id, b, nil, mods)
      carryOn(e, b)
    else
      e = newVehicle(team, id, baseAt(d, p.X, p.Z, face), nil, mods)
    end
    e.emptyAt = now()
    e.resP, e.resUntil = P, now() + 30
    return e
  end

  -- 刚生成的车 / 飞机 30 秒内只给生成的人（他还活着、还在服务器里）；别人上就说一声
  function G.reservedFor(e, P)
    local R = e.resP
    if R and R ~= P and now() < (e.resUntil or 0) and R.alive and G.P[R.pl] == R then
      G.msg(P.pl, "bad", "ui.reserved")
      return true
    end
    return false
  end

  -- 上自己队的空车（离车 18 格以内）
  --   有人开（或者 AI 开着）的车：有座位（d.seats）就坐后面当乘客（用户 11-24：运兵车、步战车要真的能载人）
  function G.ACT.enterVeh(P, entId)
    local e = type(entId) == "string" and G.entById[entId] or nil
    if not e or not e.alive or not e.def or e.team ~= P.team or P.vehicle or not P.alive or not P.char then return end
    local hrp = P.char:FindFirstChild("HumanoidRootPart")
    if not hrp or (hrp.Position - e.root.CFrame.Position).Magnitude > e.def.L * 0.5 + 18 then return end
    local cap = (e.def.seats or 1) - 1   -- seats 连开车的算（悍马、JLTV 4 个座 = 司机 + 3 个乘客）；坦克 1 个座，没有乘客位
    local free = cap > 0 and #(e.pass or {}) < cap
    if not e.driver and not e.ai then
      if G.reservedFor(e, P) then   -- 刚生成、留给别人开的：有座位就先坐后面
        if free then seat(P, e, true) end
        return
      end
      e.resP = nil
      seat(P, e)
    elseif free then
      seat(P, e, true)
    end
  end

  ---------------------------------------------------------------- 开车、开火、烟幕弹（客户端发来的）

  local function src(P) return { P = P, team = P.team, name = P.pl.DisplayName } end
  local function spreadDir(dir, deg)
    if not deg or deg <= 0 then return dir end
    local s = math.rad(deg)
    return (dir + V((math.random() - 0.5) * 2 * s, (math.random() - 0.5) * 2 * s, (math.random() - 0.5) * 2 * s)).Unit
  end

  -- 开出战场区域：读秒，读完判毁（用户 11-27「超出战场区域开始读秒吧 读完了自动炸」，同战雷）——界在地形边上往里 OOB_IN 格
  --   （训练场靶道在中间）；交战区有界的图（阿哈加尔 Map.ZONE）就是那条界。出界读 OOB_T 秒，开回来就停；读完判毁（之前打过它的人照旧记功）。
  --   12-06（用户「交战区有点小 衔接有点不自然」，照战雷）：边上的墙拆了，读秒 10 → 30 秒（战雷：出了界屏幕上一行大红字「返回战场」、
  --   读 30 秒，最后 10 秒闪）；剩几秒写在车的 Oob 属性上（整数秒），客户端 OobWarn.lua 照着画
  local OOB_T, OOB_IN = 30, 1200
  G.OOB_T = OOB_T
  local function oobShow(e, left)
    if e.model and e.model.Parent and e.model:GetAttribute("Oob") ~= left then e.model:SetAttribute("Oob", left) end
  end
  local function oobStep(e, P, out)
    if not e.alive then return end
    if out then
      local t = now()
      e.oobUntil = e.oobUntil or (t + OOB_T)
      local left = math.ceil(e.oobUntil - t)
      if left <= 0 then
        e.oobUntil, e.oobShown = nil, nil
        oobShow(e, nil)
        G.wtRaw = true   -- 战雷式伤害：整车直接判毁（不按零件算）
        local ok, err = pcall(G.damageEnt, e, 1e9, e.lastHitBy or { team = "none", name = "bounds" })
        G.wtRaw = false
        if not ok and G.reportError then G.reportError("出界判毁", err) end
        return
      end
      if e.oobShown ~= left then
        e.oobShown = left
        oobShow(e, left)
      end
    elseif e.oobUntil then
      e.oobUntil, e.oobShown = nil, nil
      oobShow(e, nil)
    end
  end
  G.vehOobStep = oobStep   -- 测试用
  local function sync(P, e, d)
    if e.locked then return end
    local cf = d.cf
    if typeof(cf) ~= "CFrame" then return end
    if type(d.mc) == "table" then   -- 手控导弹的操纵量（G.atgmStep 的 mclos）：{ 左右, 上下 }，各 -1～1
      local x, y = tonumber(d.mc[1]) or 0, tonumber(d.mc[2]) or 0
      if x == x and y == y then e.mclosCmd = { x = math.clamp(x, -1, 1), y = math.clamp(y, -1, 1), t = now() } end
    end
    local t = now()
    local dt = math.max(0.02, t - (e.lastSync or t))
    local p0, p1 = e.root.CFrame.Position, cf.Position
    local flat = V(p1.X - p0.X, 0, p1.Z - p0.Z).Magnitude
    -- 能走多远按「攒下的额度」算（用户 11-26「过一阵子就卡一回 卡的时候坦克速度就归零」）：卡一下时几个包挤在同一帧到，
    --   原来按两包之间的 dt（最少 0.02 秒）算上限，挤在一起的包走的路超了就当瞬移拉回去、客户端车速清零；
    --   现在额度按时间往上攒（最多攒 1.5 秒的量），每个包花掉它走的路
    local vmax = math.max((G.kitSpeedCap and G.kitSpeedCap(e)) or e.def.speed, e.lcac and LCAC.speed or 0) * 1.5   -- 扫雷犁放着：限 15 公里 / 时
    if e.wt and e.wt.mob == false then vmax = math.min(vmax, 3) end   -- 战雷式伤害：驾驶员没了、发动机 / 传动 / 履带坏了，只能滑一点
    e.syncBudget = math.min((e.syncBudget or (vmax * 0.5 + 8)) + vmax * dt, vmax * 1.5 + 12)
    local maxD = e.syncBudget
    local h = Map.height(p1.X, p1.Z)
    local bad = flat > maxD or p1.Y ~= p1.Y or math.abs(p1.Y - math.max(h, -e.def.H) - e.def.H / 2) > e.def.H * 1.5 + 6
    if not e.def.amphib and h < -3 and not e.lcac then bad = true end
    local oobOut = false
    do   -- 开出地图：按所在的区块算（训练场 Zones.RANGE 在十万格外）
      local rx, rz, zn = p1.X, p1.Z, "battle"
      if Map.Zones then rx, rz, zn = Map.Zones.rel(p1.X, p1.Z) end
      local lim = Map.Zones and Map.Zones.land(zn, Map) or Map.R
      if math.abs(rx) > lim or math.abs(rz) > lim then bad = true end
      -- 战场区域的界：地形边上往里 OOB_IN 格（出了界读秒，下面 oobStep；地形边上照旧拉回）
      --   12-02 晚（测试员对照战雷、用户转来：「隐形墙对地面车只是拦住，没有出界读秒」）：交战区有界的图（Map.ZONE）按那条界读秒；
      --   12-06 墙拆了，读秒线就是界（原来离墙 260 格就开始读）
      local oobLim = lim - OOB_IN
      if zn == "battle" and Map.ZONE then oobLim = math.min(oobLim, Map.ZONE) end
      oobOut = math.abs(rx) > oobLim or math.abs(rz) > oobLim
    end
    e.lastSync = t
    if bad then
      e.bad = (e.bad or 0) + 1
      G.R.Drive:FireClient(P.pl, { op = "fix", cf = e.root.CFrame })
      return
    end
    e.syncBudget = math.max(0, e.syncBudget - flat)
    G.moveEnt(e, cf)
    G.vehNote(e, flat / dt, p1.Y)   -- 撞车、摔落验的时候看：最近开得多快、这几秒到过多高
    oobStep(e, P, oobOut)
    if not e.alive then return end
    if e.lcac then   -- 站在气垫艇上：艇跟着车走；开上岸了把车放下
      if e.lcac.alive then G.moveEnt(e.lcac, lcacUnder(cf * CF(0, -e.def.H / 2, 0))) end
      if h > 0.8 then dropOff(e) end
    end
    if e.flip then return end   -- 翻了（用户「把123做掉」③）：炮塔、炮管、机枪塔不认客户端报的转角（转不了）
    local d0 = e.def
    if type(d.ty) == "number" and d.ty == d.ty then e.ty = VD.arcYaw(d0, d.ty % 360) end   -- 没有炮塔的车：炮夹在射界里（VehDefs turret.arc）
    if type(d.gp) == "number" and d.gp == d.gp then e.gp = math.clamp(d.gp, d0.turret.elev[1], d0.turret.elev[2]) end
    e.model:SetAttribute("Ty", math.floor(e.ty * 2 + 0.5) / 2)
    e.model:SetAttribute("Gp", math.floor(e.gp * 2 + 0.5) / 2)
    if type(d.sp) == "number" then e.model:SetAttribute("Sp", math.floor(math.clamp(d.sp, -99, 99) + 0.5)) end
    if d0.rws then   -- 遥控武器站的转角（别人那边的机枪塔跟着转）
      if type(d.my) == "number" and d.my == d.my then e.my = (d.my + 180) % 360 - 180 end
      if type(d.mp) == "number" and d.mp == d.mp then e.mp = math.clamp(d.mp, d0.rws.elev[1], d0.rws.elev[2]) end
      e.model:SetAttribute("My", math.floor((e.my or 0) * 2 + 0.5) / 2)
      e.model:SetAttribute("Mp", math.floor((e.mp or 0) * 2 + 0.5) / 2)
    end
    -- 支腿放下了几成（爱国者 d.legs，12-11 第七十六包）：别人那边的支腿跟着收放（View 读 Lg 再平滑跟）；按 0.05 一档写，省得每次都发
    if d0.legs and type(d.lg) == "number" and d.lg == d.lg then
      e.lg = math.clamp(d.lg, 0, 1)
      e.model:SetAttribute("Lg", math.floor(e.lg * 20 + 0.5) / 20)
    end
  end

  local function angDiff(a, b) return (a - b + 180) % 360 - 180 end

  -- 发射架上看得见的弹（12-11 第七十六 / 七十七包）：车模属性记这一组打了几个——M270 的管子 Tf、地空弹的发射管 Sf、反坦克导弹的导轨 Af；
  --   View 照它把打过的画成空的（M270 管口盖黑、M-SHORAD 的毒刺前盖掉了、地狱火导轨空了）。只有型号表写了发射口的车记
  local LOADVIS = { sam = { "samI", "Sf" }, atgm = { "atgmI", "Af" } }
  local function loadVisKey(d, w)
    if w.rkt and d.mlrs then return { "mlrsI", "Tf" } end
    if w.kind == "sam" and d.sam and d.sam.tubes then return LOADVIS.sam end
    if w.kind == "atgm" and d.atgmTubes then return LOADVIS.atgm end
    return nil
  end
  -- 换弹（弹匣打空、备弹补上）：新的一组从第 1 个打起；delay（换弹要的秒数）以后才把车模上的样子复原——
  --   换好以前又打了的不归零（令牌 + 序号还是 0 才归）
  local function loadVisReset(e, d, w, delay)
    local k = loadVisKey(d, w)
    if not k then return end
    e[k[1]] = 0
    if delay and delay > 0 then
      local tok = {}
      e[k[2] .. "Tok"] = tok
      task.delay(delay, function()
        if e[k[2] .. "Tok"] == tok and (e[k[1]] or 0) == 0 and e.model and e.model.Parent then e.model:SetAttribute(k[2], 0) end
      end)
    elseif e.model then
      e[k[2] .. "Tok"] = nil
      e.model:SetAttribute(k[2], 0)
    end
  end
  -- 据点补给（Wt.lua supplyStep）补进来的备弹：这件武器的弹挂在发射架上看得见的，马上从备弹装上去、车模跟着复原
  --   （原来要等弹匣打空、下一次按开火才从备弹里装：M-SHORAD 打过的毒刺管、地狱火导轨在据点里补完还是空的）。
  --   发射架上空着的是从第 1 个起的前几个（打的时候也是从前往后打）：装上几发，空着的就少几个，下一发从第一个装着弹的口出去
  G.loadVisRefill = function(e, wid)
    local d = e.def
    local st = e.wst and e.wst[wid]
    local w = d and VD.wOf(d, wid)
    local k = st and w and loadVisKey(d, w)
    if not k then return end
    local take = math.min((w.mag or 0) - st.mag, st.reserve)
    if take <= 0 then return end
    st.mag, st.reserve = st.mag + take, st.reserve - take
    local empty = math.max(0, w.mag - st.mag)
    e[k[1]] = empty
    e[k[2] .. "Tok"] = nil   -- 正在换弹（延时复原）的不用再等
    if e.model then e.model:SetAttribute(k[2], empty) end
  end

  -- 开火那一刻客户端的炮塔、炮管、机枪塔角度（用户：弹道要顺着枪管和炮管、开火位置和枪口对上）：
  --   客户端每秒才报十来次角度，炮塔一转服务器记的就落后几度——开火时把这一刻的角度一起发来，和服务器记的差得不多才用（防作弊）
  local function fireAngles(e, m)
    if type(m) ~= "table" then return end
    local d0 = e.def
    local function num(x) return type(x) == "number" and x == x end
    if num(m.ty) and math.abs(angDiff(m.ty, e.ty)) < 25 then e.ty = VD.arcYaw(d0, m.ty % 360) end
    if num(m.gp) and math.abs(m.gp - e.gp) < 15 then e.gp = math.clamp(m.gp, d0.turret.elev[1], d0.turret.elev[2]) end
    if d0.rws then
      if num(m.my) and math.abs(angDiff(m.my, e.my or 0)) < 40 then e.my = (m.my + 180) % 360 - 180 end
      if num(m.mp) and math.abs(m.mp - (e.mp or 0)) < 30 then e.mp = math.clamp(m.mp, d0.rws.elev[1], d0.rws.elev[2]) end
    end
  end

  -- 半自动有线制导（反坦克导弹、炮射导弹，⑥）：导弹往「炮长瞄准线」上靠——线从发射车的炮口顺着现在的炮管方向出去
  --   （开车的人转炮塔、俯仰炮管，服务器每次同步都收到 e.ty / e.gp）；出筒先加速，离线越远拐得越急（转弯角速度有上限）；
  --   发射车没了、导线断了（飞出射程）就直着飞。每 0.15 秒把位置、速度发给客户端（shotFix），别人看到的弹道和服务器一样
  -- 车载火箭巢的火箭弹（同飞机的 guideRocket）：无控，按四分之一重力往下沉
  function G.vehRocketStep(s, dt)
    s.age = (s.age or 0) + dt
    s.vel += Vector3.new(0, -workspace.Gravity * 0.25, 0) * dt
    return false
  end
  -- 激光打在一条线上（坦克的激光测距、驾束导弹的制导光束）：线上（旁边 14 格以内）带激光告警的敌车报警。
  --   12-04 照战雷（论坛实测）：激光测距、照射、驾束制导都触发激光告警（旋风、9M120-1、炮射导弹……）；有线 / 无线电指令的（陶式、竞技、米兰）不触发；
  --   中间隔着烟幕的照不到（不响）。o 起点、ld 方向（单位向量）、maxD 最远多远（格）、team 自己这一队；返回报了几辆
  function G.laserLine(o, ld, maxD, team)
    if not G.lwsPing or not G.kitLwsOf then return 0 end
    local n = 0
    for _, v in ipairs(G.vehicles or {}) do
      if v.alive and v.root and v.def and v.team ~= team and not v.air and G.kitLwsOf(v) then
        local vp = v.root.CFrame.Position
        local rel = vp - o
        local along = rel:Dot(ld)
        if along > 0 and along < maxD and (rel - ld * along).Magnitude < 14 and not G.smokeBlocks(o, vp) then
          if G.lwsPing(v, o) then n += 1 end
        end
      end
    end
    return n
  end
  -- 掠飞攻顶（陶 2B，12-04 照战雷）：导弹在瞄准线上方 ota 格飞，飞到敌车正上方，两枚自锻弹丸一前一后往下打车顶（资料卡：穿深 100 毫米）
  local otaP = RaycastParams.new()
  otaP.FilterType = Enum.RaycastFilterType.Exclude
  function G.atgmStep(s, dt)
    s.age = (s.age or 0) + dt
    local sp = s.vel.Magnitude
    local vmax = s.vmax or sp
    sp = math.min(vmax, sp + vmax * 1.2 * dt)
    local dir = (sp > 0.01 and s.vel.Unit) or Vector3.new(0, 0, -1)
    local e = s.byEnt and G.entById[s.byEnt]
    local ota = s.w and s.w.ota
    if ota and s.age > 0.25 and s.src then
      -- 这一步要飞过的那一段每隔六七格往下看一次（服务器卡的时候一步能飞出去几十格，车身才二十来格长）：
      --   正下方是敌车车体的中段（炮塔、发动机舱那一截；不算伸出去的炮管、车头车尾的斜面）就起爆
      otaP.FilterDescendantsInstances = s.ignore or {}
      local x, at
      local seg = s.vel * dt
      local n = math.clamp(math.ceil(seg.Magnitude / 7), 1, 24)
      for i = 0, n - 1 do
        local p = s.pos + seg * (i / n)
        local res = workspace:Raycast(p, Vector3.new(0, -(ota + 12), 0), otaP)
        local y = res and res.Instance and G.entOf(res.Instance)
        if y and y.alive and y.def and y.root and not y.air and y.team ~= s.src.team and y.id ~= s.byEnt then
          local lp = y.root.CFrame:PointToObjectSpace(res.Position)
          if math.abs(lp.X) <= (y.def.W or 10) * 0.5 and math.abs(lp.Z) <= math.max(4, (y.def.L or 20) * 0.27) then x, at = y, p break end
        end
      end
      if x then
        s.pos = at
        local w2 = s.w.efpW
        if not w2 then
          w2 = table.clone(s.w)
          w2.dmg, w2.splash, w2.ota, w2.efpW = (s.w.dmg or 600) * 0.5, (s.w.splash or 4) * 0.6, nil, nil
          s.w.efpW = w2
        end
        for i = 1, 2 do
          G.launch({ kind = "missile", pos = s.pos + dir * ((i - 1.5) * 3), vel = Vector3.new(0, -1800, 0) + dir * 120, w = w2, src = s.src,
            ignore = s.ignore, life = 0.2, efp = true })
        end
        G.fx({ k = "boom", p = s.pos, s = 0.3, r = 3, c = "gun" })
        G.otaShots = (G.otaShots or 0) + 1   -- 测试用
        return true
      end
    end
    if s.mclos and e and e.alive then
      -- 手控导弹（12-04 用户「以及各种弹道 全部百分百还原战雷」；战雷资料卡上 9M14、红箭-73 的制导方式是 Manual (MCLOS)）：
      --   导弹不往瞄准线上靠——打出去照直飞，车里的人用 W / S / A / D 直接掰它（Drive.lua 每秒 15 次报 mc = { 左右, 上下 }），松手保持方向。
      --   掰得多快：每秒 0.3 弧度（17°；140 米 / 秒时约 4 个过载——估，战雷没有公开这个数）。电脑开的车、没人手控的还是照下面跟瞄准线
      local c = e.mclosCmd
      local cx, cy = 0, 0
      if c and now() - c.t < 0.4 then cx, cy = c.x, c.y end
      if s.age > 0.3 and (cx ~= 0 or cy ~= 0) then
        local right = dir:Cross(Vector3.yAxis)
        right = (right.Magnitude > 1e-3) and right.Unit or Vector3.xAxis
        local up = right:Cross(dir).Unit
        dir = (dir + (right * cx + up * cy) * (0.3 * dt)).Unit
      end
      s.mcT = (s.mcT or 0) - dt
      if s.mcT <= 0 then   -- 告诉开车的客户端「导弹还在飞」（它按这个把 W / S / A / D 交给导弹、车停住）：一个每 0.3 秒加一的序号，
        s.mcT = 0.3        --   客户端看它「多久没变」（不比两边的钟：服务器卡一下、两边钟差一点都不会误判）
        e.mclosSeq = (e.mclosSeq or 0) + 1
        e.model:SetAttribute("Mclos", e.mclosSeq)
      end
      G.mclosSteps = (G.mclosSteps or 0) + 1   -- 测试用
    elseif e and e.alive and e.def and s.age > 0.2 then
      local d = e.def
      local mz = VD.muzzle(d, baseOf(e), e.ty, e.gp, nil, e.my, e.mp)
      local o, ld = mz.Position, mz.LookVector
      if ota then o += Vector3.new(0, ota, 0) end
      if s.beam then   -- 驾束导弹（短号、9M120-1、炮射的「反射」）：制导光束一直指着瞄准线，线上的车激光告警响
        s.lwsT = (s.lwsT or 0) - dt
        if s.lwsT <= 0 then
          s.lwsT = 0.5
          G.laserLine(o, ld, (s.vmax or sp) * (s.life or 12) + 400, e.team)
        end
      end
      local along = math.max(0, (s.pos - o):Dot(ld))
      local want = ((o + ld * (along + sp * (ota and 0.22 or 0.4))) - s.pos)   -- 掠飞攻顶的弹出筒就往上爬到掠飞高度（往线上靠得急一些）
      if want.Magnitude > 0.01 then
        want = want.Unit
        local ang = math.acos(math.clamp(dir:Dot(want), -1, 1))
        local maxA = (s.turn or 2.4) * dt
        if ang > 1e-4 then dir = dir:Lerp(want, math.min(1, maxA / ang)).Unit end
      end
    end
    s.vel = dir * sp
    s.fixT = (s.fixT or 0) - dt
    if s.fixT <= 0 then
      s.fixT = 0.15
      G.fx({ k = "shotFix", id = s.id, ts = workspace:GetServerTimeNow(), p = s.pos, v = s.vel })
    end
    return false
  end

  local function fire(P, e, wid, dir, aim, msg)
    -- 没开战不能打；试驾（训练场，Tech.lua e.testDrive）除外：真游戏开着匹配，机库里试驾时这一局还在「匹配中」，原来打不了靶车
    if (G.round.phase ~= "battle" and not e.testDrive) or e.locked then return end
    if e.flip then return end   -- 翻了打不了（用户「把123做掉」③）
    local d = e.def
    if type(wid) ~= "string" or not table.find(d.weapons, wid) then return end
    if G.wtCanFire and not G.wtCanFire(e, wid) then return end   -- 战雷式伤害（Wt.lua）：炮长没了、炮闩 / 炮管坏了、正在修车
    local w = VD.wOf(d, wid)   -- 机枪：射速、弹带、换弹照战雷那一辆车（WtMg，12-06 夜）
    local st = e.wst[wid]
    local t = now()
    -- 机枪一秒十几发，网络抖一下前后两条消息就挤在一起：早到三成以内也认，下一发从「该到的时刻」往后排（平均射速还是那么多）
    -- 12-11 第七十五包：别的武器（单发的炮、火箭炮、地空弹）同理——客户端按住开火正好按射速一发接一发，两条消息的网络延迟差一点点，
    --   第二条就比服务器记的「下一发」早到几毫秒、被整条丢掉（客户端以为打出去了：M270 按住连射隔一发丢一发）：早到一成（最多 0.2 秒）以内也认，
    --   下一发同样从「该到的时刻」往后排
    local early = (w.kind == "gun") and w.rate * 0.3 or math.min(0.2, (w.rate or 1) * 0.1)
    if t < st.next - early then return end
    if st.mag <= 0 then
      if st.reserve <= 0 then return end
      local n = math.min(w.mag, st.reserve)
      st.mag, st.reserve = n, st.reserve - n
      loadVisReset(e, d, w)   -- 补给来的新发射箱 / 新弹：从第 1 个打起，车模上马上复原（M270、M-SHORAD 的毒刺、地狱火）
    end
    local base = baseOf(e)
    fireAngles(e, msg)
    local mzw = VD.mgWhich(d, wid)
    -- 双联炮（BMPT 的两门 2A42，VehDefs gun.barrels）：一发左一发右轮流打——客户端给的门号（msg.b，它本地画的火光在那一门）认，不对就自己轮
    local bi = nil
    if not mzw and w.kind == "shell" and d.gun and d.gun.barrels then
      local b = type(msg) == "table" and tonumber(msg.b) or nil
      bi = (b and d.gun.barrels[b] and b) or VD.nextBarrel(d, e.barrelI)
      e.barrelI = bi
    end
    local mz = VD.muzzle(d, base, e.ty, e.gp, mzw, e.my, e.mp, bi)
    if wid == "gau8" then   -- 车顶加特林（改装）：从它自己的炮口出去
      local L = TM.eraOf(d.id)
      if L then mz = TM.kitMuzzle(L, base, e.ty, e.gp) end
    end
    local gdir = mz.LookVector   -- 顺着炮管 / 枪管出去（原来客户端给的方向和炮管差 8° 以内就用客户端的，弹道会斜着出炮口）
    local S = src(P)
    if w.agl then
      -- 车体上的自动榴弹发射器（BMPT 的两具 AG-30M）：客户端给第几具（msg.b）、出膛方向（它按瞄准点解好的抛物线）——服务器看那具的
      --   榴弹手还在、方向在射界 / 俯仰里（差 2° 以内拉回来）、那一具自己的射速（400 发 / 分）到了，从挡泥板上的发射口打出去
      local A = d.agl
      local b = type(msg) == "table" and tonumber(msg.b) or nil
      if not (A and b and A.at[b]) then return end
      if G.wtSeatOk and not G.wtSeatOk(e, A.crew[b]) then return end
      e.aglNext = e.aglNext or {}
      if t < (e.aglNext[b] or 0) - 0.02 then return end
      local dir = type(msg) == "table" and typeof(msg.dir) == "Vector3" and msg.dir.Magnitude > 0.5 and msg.dir.Unit or nil
      if not dir then return end
      local ld = base:VectorToObjectSpace(dir)
      local yaw = math.deg(math.atan2(ld.X, -ld.Z))
      local el = math.deg(math.asin(math.clamp(ld.Y, -1, 1)))
      local arc = A.arc[b]
      if yaw < arc[1] - 2 or yaw > arc[2] + 2 or el < A.elev[1] - 2 or el > A.elev[2] + 2 then return end
      yaw, el = math.clamp(yaw, arc[1], arc[2]), math.clamp(el, A.elev[1], A.elev[2])
      local ry, re = math.rad(yaw), math.rad(el)
      dir = base:VectorToWorldSpace(V(math.sin(ry) * math.cos(re), math.sin(re), -math.cos(ry) * math.cos(re)))
      e.aglNext[b] = t + (A.rate or 0.15)
      local o = VD.aglMuzzle(d, base, b, yaw, el) + dir * 0.3   -- 炮管转到这个方向时的炮口（绕转轴转，VehDefs agl.piv）
      -- 这一具转到哪：别人的客户端照它转炮管、炮座（View 的 agl 组；用户 11-29「两具 AG-30M 模型上不会转」）
      local ak, av = "Agl" .. b, string.format("%.0f,%.0f", yaw, el)
      if e.model and e.model:GetAttribute(ak) ~= av then e.model:SetAttribute(ak, av) end
      G.launch({ kind = "shell", pos = o, vel = dir * w.speed, grav = true, gscale = w.drop / 0.55, w = w, src = S, ignore = { e.model, P.char }, life = 30, cls = "he" })
      G.fx({ k = "vfire", p = o, d = dir, f = w.fx, id = e.id, r = A.rate or w.rate, c = w.cal, g = "agl" .. b })
    elseif w.kind == "shell" then
      -- 坦克炮（Ballistics.lua 认得的炮）：按客户端选的弹种（msg.am，这门炮能打的才认）用真实初速、重力、空气阻力，带曳光
      -- 科技树改装：没研究的弹种不认（原厂只有第一种；Tech.lua 写的 e.wtFx.ammo = 能打前几种）
      local am = type(msg) == "table" and msg.am or nil
      if BAL.GUN[wid] then   -- 12-04：这辆车的弹药表、研究过的弹照战雷那辆车（Ballistics.gunList / canUse）；不认的、没研究的换成默认那种
        local vid, got0 = e.def.id, G.wtGot and G.wtGot(e) or nil
        local list = BAL.gunList(wid, vid)
        if not (am and table.find(list, am) and BAL.canUse(wid, vid, got0, am)) then am = BAL.default(wid, vid, got0) end
      end
      if G.wtAmmoTake then   -- ④ 配弹：这种弹打光了换还有的那一种；一发都没了就不打
        local got = G.wtAmmoTake(e, wid, am)
        if got == false then return end
        am = got
      end
      local ww, a = weaponOf(wid, w, am)
      local trf
      ww, a, trf = G.beltRound(e, wid, w, ww, a)   -- 弹带（BMPT 的 2A42）：这一发轮到哪一种（trf：这一发画不画曳光）
      if a and a.pellets then   -- 霰弹（M1028）：出了炮口一锥钨珠——按弹丸射线打（每道一小把），不飞炮弹
        local pw = ww.pelletW
        if not pw then
          pw = { dmg = w.dmg * a.pdmg, range = a.range * BAL.S, vs = ww.vs, fx = "lmg", spread = a.coneDeg }
          ww.pelletW = pw
        end
        for _ = 1, a.pellets do G.botShot(mz.Position, mz.Position + gdir * pw.range, pw, S, { e.model, P.char }, a.coneDeg) end
      elseif a and a.cls == "atgm" then   -- 炮射导弹（9M119M「反射」，⑥）：从炮口出去，按炮长瞄准线导引（G.atgmStep）
        local vm = a.v0 * BAL.S
        G.launch({ kind = "missile", pos = mz.Position + gdir * 2, vel = gdir * vm * 0.7, w = ww, src = S, ignore = { e.model, P.char },
          life = (a.range or 5000) * BAL.S / vm + 2, step = G.atgmStep, byEnt = e.id, vmax = vm, turn = a.turn or 2.2, age = 0, beam = a.beam == true })
      elseif a then
        local v0, drag, gs = BAL.launchArgs(a)
        G.launch({ kind = "shell", pos = mz.Position, vel = gdir * v0, grav = true, gscale = gs, drag = drag, tracer = G.trOf(a, trf), cls = a.cls, w = ww, src = S, ignore = { e.model, P.char },
          life = 60, sab = BAL.sabotOf and BAL.sabotOf(a) or nil })   -- sab：脱壳弹（客户端画弹托飞开、细的弹芯）   -- 用户 11-26「炮弹飞久了会消失」：飞到落地 / 打中 / 出地图才收（Ents.lua），60 秒保底
      else
        G.launch({ kind = "shell", pos = mz.Position, vel = gdir * w.speed, grav = true, gscale = w.drop / 0.55, w = w, src = S, ignore = { e.model, P.char },
          life = 60 })   -- 用户 11-26「炮弹飞久了会消失」：飞到落地 / 打中 / 出地图才收（Ents.lua），60 秒保底
      end
      G.fx({ k = "vfire", p = mz.Position, d = gdir, f = w.fx, id = e.id, r = (w.rate < 0.5) and w.rate or nil, c = w.cal, g = bi, w = wid })   -- r、c：机关炮的射速、口径（客户端声音按它）；g：双联炮哪一门（那一门后坐）
    elseif w.kind == "gun" then
      S.own = true   -- 他自己的客户端已经本地画了、响了（Weapons.lua botShot 给这一发带上 by）
      -- 真弹道（12-02 晚，Weapons.lua G.mgShot）：散布是他客户端随的（曳光照它画好了），这里限一下大小
      local sp = type(msg) == "table" and msg.sp or nil
      local ex, ey = nil, nil
      if type(sp) == "table" and type(sp[1]) == "number" and type(sp[2]) == "number" and sp[1] == sp[1] and sp[2] == sp[2] then
        local lim = math.rad(BAL.mgSpec(wid, w).sp) * 1.05
        ex, ey = math.clamp(sp[1], -lim, lim), math.clamp(sp[2], -lim, lim)
      end
      -- 弹带（12-06 夜）：这挺枪打到第几发了，照战雷那辆车的默认弹带定这一发是不是曳光弹（他自己的客户端也照这个数画）
      e.mgN = e.mgN or {}
      local nB = (e.mgN[wid] or 0) + 1
      e.mgN[wid] = nB
      if G.mgShot then G.mgShot(mz.Position, gdir, w, S, { e.model, P.char }, wid, ex, ey, { tr = BAL.mgTracer(w.trc, nB), vid = e.id })
      else G.botShot(mz.Position, mz.Position + spreadDir(gdir, w.spread) * w.range, w, S, { e.model, P.char }, 0) end
    elseif w.kind == "sam" then
      -- 地空导弹（铠甲-S1 的 57E6）：要客户端用防空火控雷达锁住的那架飞机（msg.tgt，AaFcs 的 Q 锁定）——服务器看一眼（敌方、飞机、射程里），
      --   从炮两边的发射筒出去（左右轮流），按飞机导弹那套导引追（Air.lua 的 G.airGuideMissile，飞行参数 AirDefs.W）；被打的那架响导弹来袭告警
      --   12-02（「防空车拦截机制还原战雷 拦截导弹这些」）：锁着的也可以是来袭的敌方导弹 / 炸弹（「s<弹号>」）——导引追它的替身（Ents.lua G.shotProxy），近炸把它打掉
      local tg = (type(msg) == "table" and type(msg.tgt) == "string") and (G.entById[msg.tgt] or (G.shotProxy and G.shotProxy(msg.tgt, e.team))) or nil
      local aw = AD.W[wid]
      if not tg or not tg.alive or not tg.air or tg.team == e.team or not aw or not G.airGuideMissile then return end
      -- 起竖式发射架（爱国者，VehDefs turret.erect；12-09 第七十四包）：发射架没竖到发射角不发（客户端 Drive.lua 停稳了自动起竖）
      local erD = d.turret and d.turret.erect
      if erD and (e.gp or 0) < erD.deg - 1.5 then G.msg(P.pl, "bad", "veh.notErect") return end
      -- 12-04 照战雷：换一型导弹是一项改装（FB-10 → FB-10A、FIM-92E → FIM-92K）——研究了的用新的那型：射程、速度、制导时间按战雷资料卡上两型的比例
      --   （FIM-92K 带近炸引信：爆炸半径大四成，估）
      local sv = BAL.samVar(wid, e.def.id, G.wtGot and G.wtGot(e) or nil)
      if sv then
        samW[wid] = samW[wid] or {}
        local c = samW[wid][sv.key]
        if not c then
          c = table.clone(aw)
          c.base, c.ammo = aw, sv.key   -- base：原来那型的武器表（认是哪具发射架用）
          -- 12-05：换的那一型有自己的战雷卡（WtMissiles.V：FB-10A、FIM-92K）——整张卡盖上去（速度、射程、制导时间、推力段）；没有卡的照旧按两型的比例
          local WMv = AD.WM
          local vc = WMv and WMv.V and WMv.V[sv.key]
          if vc and AD.applyCard then
            AD.applyCard(c, vc, WMv.K[sv.key])
          else
            c.range, c.speed = (aw.range or 4000) * sv.rng, (aw.speed or 500) * sv.spd
            c.life = (aw.life or 13) * sv.gt
            if aw.burn then c.burn = aw.burn * math.sqrt(sv.rng) end
          end
          if sv.prox then c.splash = (aw.splash or 10) * 1.4 end
          samW[wid][sv.key] = c
        end
        aw = c
      end
      -- 够不够得着：卡上的发射距离（换了型的按新那型）
      local maxR = aw.rng or ((w.range or 6000) * (sv and sv.rng or 1))
      if (tg.root.CFrame.Position - mz.Position).Magnitude > maxR then G.msg(P.pl, "bad", "ui.outOfRange") return end
      -- 红外导引头的地空弹（毒刺、FB-10、前卫-2、箭-1；12-05 照战雷资料卡）：导引头得看得见它——后半球 / 全向的截获距离、它开没开加力（Air.lua irSees）
      if aw.seeker == "ir" and aw.lockR and G.airIrSees and not G.airIrSees(aw, mz.Position, tg, 1.1) then G.msg(P.pl, "bad", "ui.outOfRange") return end
      -- 从哪出去：型号表写了发射筒位置的（VehDefs d.sam.tubes，12-02 新加的防空车：照模型上每个筒口 / 发射口量的，一枚一个口轮着来；
      --   frame = "turret" 是固定在炮塔上的发射箱，不写是跟着炮俯仰的）照那个口；没写的还是炮两边左右轮流。
      --   sam.up：垂直冷发射（红旗-17）——从炮塔顶上的口竖着弹出去，带着往目标那边的偏角（真弹弹到 20 米高，燃气舵把弹体扳向目标再点火；
      --   导引头 / 指令线的视角 75°，全竖着出去打不了贴地飞的）
      local sm = d.sam
      local lp, v0
      if sm and sm.tubes and #sm.tubes > 0 then
        e.samI = (e.samI or 0) % #sm.tubes + 1
        e.model:SetAttribute("Sf", e.samI)   -- 打过几个发射管（View 把它们的前盖藏起来：M-SHORAD 的毒刺箱）
        local fr = (sm.frame == "turret") and VD.turretCF(d, base, e.ty) or VD.gunCF(d, base, e.ty, e.gp)
        lp = (fr * CF(sm.tubes[e.samI])).Position
        if sm.up then
          local to = tg.root.CFrame.Position - lp
          v0 = (fr.UpVector + ((to.Magnitude > 1) and to.Unit or gdir) * 0.8).Unit * 70
        else
          v0 = gdir * 80 + V(0, 12, 0)
        end
      else
        e.samSide = -(e.samSide or 1)
        lp = (mz * CF(e.samSide * 1.3, 0.2, 2.0)).Position
        v0 = gdir * 80 + V(0, 12, 0)
      end
      -- 出筒（12-02 用户「防空车导弹打出去的时候是能感觉到导弹的质量和加速感的」）：抛射的（AirDefs ejT：单兵弹的筒、垂直冷发射）先不点火
      --   飞 ejT 秒（往下坠一点 / 弹到空中），客户端这时候不喷火；点火以后推力按 ramp 涨起来（AirDefs.motorAcc）
      local ejT = aw.ejT
      if ejT and not (sm and sm.up) then v0 = gdir * 60 + V(0, 6, 0) end   -- 抛射药推出来比导轨上冲出去慢
      local sh = G.launch({ kind = "missile", pos = lp, vel = v0, w = aw, src = S, ignore = { e.model, P.char }, life = (aw.life or 13) + (ejT or 0),
        step = G.airGuideMissile, age = 0, ejT = ejT, tgt = tg, tgId = tg.id, byEnt = e.id,
        tilt = (sm and sm.up and ejT ~= nil) or nil })   -- 垂直冷发射：点火前弹体先扳向目标（Air.lua guideMissile）
      -- 指令 / 驾束制导的（卡上写 Semi-Automatic (SACLOS) / Beam riding：铠甲、红旗-17、FK-2000、ADATS）：弹自己没有导引头，靠火控的跟踪线——
      --   发射以后火控得一直跟踪着目标（Air.lua sarhStep 的 cmdSam）。打来袭导弹 / 炸弹的替身、电脑开的车不管这条
      local gdS = aw.wt and aw.wt.gd or ""
      --   爱国者的 GEM-T（卡上写 TVM：经弹跟踪——弹上导引头收到的回波传回地面雷达算指令）同样要发射车的雷达一直跟着
      if (string.find(gdS, "SACLOS", 1, true) or string.find(gdS, "Beam", 1, true) or string.find(gdS, "TVM", 1, true)) and tg.def and P and P.pl then
        sh.sref, sh.cmdSam = tg, true
        e.samTrkId, e.samTrkT = tg.id, workspace:GetServerTimeNow()   -- 发射这一下算跟踪着（客户端的报告 0.3 秒一次）
      end
      if G.mslWarn then G.mslWarn(tg, sh.id, wid) elseif tg.driver and tg.driver.pl then G.R.Drive:FireClient(tg.driver.pl, { op = "rwr", id = sh.id, w = wid }) end
      G.fx({ k = "vfire", p = lp, d = v0.Unit, f = "msl", id = e.id, w = wid })   -- w：哪型弹（客户端按弹的大小画发射那一下的烟尘）
    elseif w.kind == "atgm" then
      -- 反坦克导弹（用户 11-25「全部都做」⑥：布雷德利的陶式、BMP-1 的「婴儿」）：从炮塔侧面的发射架出去，半自动有线制导——
      --   炮长的十字线一直压着目标，导弹自己往瞄准线上靠（G.atgmStep）；速度、射程照真弹（VehDefs.W.tow2 / malyutka）
      -- 发射俯仰范围（战雷 BMPT 的「攻击-T」：−5°～+25°）：炮抬得太高 / 太低不发
      if w.elev and (e.gp < w.elev[1] - 0.5 or e.gp > w.elev[2] + 0.5) then
        G.msg(P.pl, "bad", "veh.atgmElev")
        return
      end
      -- 几种导弹（Ballistics.GUN[wid]：BMPT 的 9M120-1 / 9M120-1F）：客户端选的那种（研究过的才认）
      local ww = w
      if BAL.GUN[wid] then
        local vid, got0 = e.def.id, G.wtGot and G.wtGot(e) or nil
        local list = BAL.gunList(wid, vid)
        local am = type(msg) == "table" and msg.am or nil
        if not (am and table.find(list, am) and BAL.canUse(wid, vid, got0, am)) then am = BAL.default(wid, vid, got0) end   -- 没研究的那种导弹不认
        if G.wtAmmoTake then   -- 机库配的几发串联、几发温压：这种打光了换还有的那种
          local got = G.wtAmmoTake(e, wid, am)
          if got == false then return end
          am = got
        end
        ww = weaponOf(wid, w, am)
      end
      e.atgmSide = -(e.atgmSide or 1)
      local lp = (mz * CF(e.atgmSide * 1.2, 0.6, 1.0)).Position
      -- 只有一具发射架、不在炮旁边的（黄鼠狼 1A3 炮塔右边的「米兰」）：VehDefs atgmAt（炮塔系）就是发射口
      if d.atgmAt then lp = (VD.turretCF(d, base, e.ty) * CF(d.atgmAt)).Position end
      -- 导轨上挂着的（M-SHORAD 的 M299 两枚地狱火，12-11 第七十七包）：VehDefs atgmTubes（耳轴系，跟着炮俯仰）一枚一个口轮着来——
      --   就从挂着的那枚弹的位置出去（View 同时把那一枚藏起来）
      if d.atgmTubes and #d.atgmTubes > 0 then
        e.atgmI = (e.atgmI or 0) % #d.atgmTubes + 1
        e.model:SetAttribute("Af", e.atgmI)
        lp = (VD.gunCF(d, base, e.ty, e.gp) * CF(d.atgmTubes[e.atgmI])).Position
      end
      local amB = ww.ammo and BAL.AMMO[ww.ammo]
      -- 速度、射程照选的那一型导弹（12-04：ww 是 weaponOf 按战雷资料卡盖过的；没换弹的就是发射架原来的数）
      local mv, mr = ww.speed or w.speed, ww.range or w.range
      -- 手控的那几种（ww.mclos）：有人开的车才手控（电脑不会掰，照旧跟瞄准线）
      local manual = ww.mclos == true and P ~= nil and P.pl ~= nil
      if manual then
        e.mclosCmd = nil
        e.mclosSeq = (e.mclosSeq or 0) + 1
        e.model:SetAttribute("Mclos", e.mclosSeq)
      end
      G.launch({ kind = "missile", pos = lp, vel = gdir * mv * 0.5, w = ww, src = S, ignore = { e.model, P.char }, life = mr / mv + 3,
        step = G.atgmStep, byEnt = e.id, vmax = mv, turn = w.turn or 2.4, age = 0, beam = (w.beam == true) or (amB ~= nil and amB.beam == true),
        mclos = manual or nil })
      G.fx({ k = "vfire", p = lp, d = gdir, f = "msl", id = e.id })
    elseif w.kind == "rkt" then
      -- 车载火箭巢（04 式改炮塔右侧的九管，用户 11-29「还有一个密集火箭弹槽吗」；VehDefs d.rkt.at 九个管口，炮塔系）：
      --   一管一管轮着出，顺着炮的指向（炮塔转、炮俯仰）加一点散布；无控，按四分之一重力往下沉（同飞机的火箭弹）
      local R = d.rkt
      local o = mz.Position
      if R and R.at and #R.at > 0 then
        e.rktI = ((e.rktI or 0) % #R.at) + 1
        o = (VD.turretCF(d, base, e.ty) * CF(R.at[e.rktI])).Position
      end
      local sp = w.spread or 0.01
      local dir = (gdir + V((math.random() - 0.5) * 2 * sp, (math.random() - 0.5) * 2 * sp, (math.random() - 0.5) * 2 * sp)).Unit
      G.launch({ kind = "rocket", pos = o + dir * 0.6, vel = dir * w.speed, w = w, src = S, ignore = { e.model, P.char }, life = w.range / w.speed + 1,
        step = G.vehRocketStep, age = 0, byEnt = e.id })
      G.fx({ k = "vfire", p = o, d = dir, f = "msl", id = e.id })
    elseif w.kind == "arty" then
      if typeof(aim) ~= "Vector3" then return end
      local flat = V(aim.X - mz.Position.X, 0, aim.Z - mz.Position.Z)
      local dist = flat.Magnitude
      if dist < w.minR or dist > w.maxR then G.msg(P.pl, "bad", "ui.outOfRange") return end
      -- 火箭炮（M270，VehDefs turret.erect.aim；12-11 第七十五包）：发射架没起竖到 deg 不发；方位没转到瞄准点（差 8° 以上）不发——
      --   客户端 Drive.lua 先查过（差 2.5° 就不发），这里只挡明显不对的
      local erD = d.turret and d.turret.erect
      if erD and (e.gp or 0) < erD.deg - 1.5 then G.msg(P.pl, "bad", "veh.notErect") return end
      if erD and erD.aim then
        local rel = VD.turretCF(d, base, 0):PointToObjectSpace(aim)
        local yawT = math.deg(math.atan2(rel.X, -rel.Z))
        if math.abs(((yawT - (e.ty or 0)) + 180) % 360 - 180) > 8 then G.msg(P.pl, "bad", "veh.laying") return end
      end
      local sc = (w.scatter or 10) + dist * (w.scatterK or 0.01)
      -- 炮兵视角的散布圈（ArtyView.lua，用户 11-25）：瞄准稳了圈小（基础的一半），刚挪过圈大（两倍）；没开炮兵视角按原来的
      local dk = msg and tonumber(msg.disp)
      if dk then sc = sc * (0.5 + 1.5 * math.clamp(dk, 0, 1)) end
      local a, r = math.random() * math.pi * 2, math.sqrt(math.random()) * sc   -- 圈里均匀落
      local x, z = aim.X + math.cos(a) * r, aim.Z + math.sin(a) * r
      local R = d.mlrs
      if w.rkt and R and R.tubes and #R.tubes > 0 and G.mlrsFire then
        -- 看得见的火箭弹（GMLRS）：12 个箱口轮着出（VehDefs mlrs.tubes，耳轴系），顺着发射箱的方向出去、照 VehDefs.rocketPath 的弧线落到点上
        e.mlrsI = ((e.mlrsI or 0) % #R.tubes) + 1
        local g = VD.gunCF(d, base, e.ty, e.gp)
        local o = (g * CF(R.tubes[e.mlrsI])).Position
        G.mlrsFire(o, g.LookVector, V(x, Map.ground(x, z), z), w, S, { e.model, P.char }, e.id)
        G.fx({ k = "vfire", p = o, d = g.LookVector, f = "mlrs", id = e.id, w = wid, ti = e.mlrsI })
        -- 打过的管子（12-11 第七十六包）：车模属性 Tf = 这两个发射箱打了几个管子（从第 1 个起按顺序打）——View 在打过的管口盖一块黑的
        e.model:SetAttribute("Tf", e.mlrsI)
      else
        G.shell(V(x, Map.ground(x, z), z), w, S, w.flight + dist / 700, mz.Position)
        G.fx({ k = "vfire", p = mz.Position, d = gdir, f = "arty", id = e.id })
      end
    end
    st.mag -= 1
    local rk = (G.wtReloadK and w.kind == "shell") and G.wtReloadK(e) or 1   -- 装填手没了：别人凑合装填，慢六成
    if w.kind == "shell" and e.crewRel then rk *= e.crewRel end   -- 乘员技能「装填」（WtCrew，Tech.lua 出车时写的）
    if w.kind == "shell" and BAL.GUN[wid] and G.wtRackK then rk *= G.wtRackK(e) end   -- ④ 待发弹架空了：从车体弹架里拿，装得慢
    st.next = math.max(t, st.next) + w.rate * rk   -- 早到的（上面那点容差）从该到的时刻往后排，不累积提前
    if st.mag <= 0 and st.reserve > 0 then   -- 弹匣打空：换弹
      local n = math.min(w.mag, st.reserve)
      st.mag, st.reserve = n, st.reserve - n
      st.next = t + math.max(w.rate, w.reload or 0) * rk
      -- 换弹（M270 换发射箱：12-11 第七十六包；M-SHORAD 的毒刺、地狱火：第七十七包）：换好以后从第 1 个打起；换好以前发射架上还是打空的样子
      loadVisReset(e, d, w, st.next - t)
    end
  end

  -- 烟幕：G.smokes = { { p, r, t0, t1 } }
  local smokes = {}
  G.smokes = smokes
  local function smokeR(s, t)
    if t >= s.t1 or t < s.t0 then return 0 end
    local grow = math.clamp((t - s.t0) / 2.5, 0.25, 1)
    local fade = math.clamp((s.t1 - t) / 6, 0, 1)
    return s.r * grow * (0.4 + 0.6 * fade)
  end
  -- 线段 a→b 有没有穿过烟团
  function G.smokeBlocks(a, b)
    if #smokes == 0 then return false end
    local t = now()
    local ab = b - a
    local L2 = ab:Dot(ab)
    for i = #smokes, 1, -1 do
      local s = smokes[i]
      if t >= s.t1 then
        table.remove(smokes, i)
      else
        local r = smokeR(s, t)
        if r > 0 then
          local k = (L2 > 0) and math.clamp((s.p - a):Dot(ab) / L2, 0, 1) or 0
          if (a + ab * k - s.p).Magnitude < r * 0.85 then return true end
        end
      end
    end
    return false
  end

  -- 一团烟（烟幕弹落点，Ents.lua）：k 半径倍数
  function G.smokeAt(p, k)
    local r = SM.r * (k or 1)
    table.insert(smokes, { p = p, r = r, t0 = now(), t1 = now() + SM.life })
    G.fx({ k = "smokeCloud", p = p, r = r, life = SM.life })
    G.smokeShells = (G.smokeShells or 0) + 1   -- 测试用
  end
  local function smoke(P, e)
    local t = now()
    if e.locked or e.smokeLeft <= 0 or t < e.smokeNext then return end
    e.smokeLeft -= 1
    e.smokeNext = t + SM.reload
    local tubes = VD.smokeTubes(e.def, baseOf(e), e.ty)
    local list = {}
    for _, tb in ipairs(tubes) do
      local flat = V(tb.dir.X, 0, tb.dir.Z)
      flat = (flat.Magnitude > 0.01) and flat.Unit or V(0, 0, -1)
      local L = SM.range * (0.85 + math.random() * 0.3)
      local x, z = tb.pos.X + flat.X * L, tb.pos.Z + flat.Z * L
      local y = math.max(Map.ground(x, z), 0) + 2.5
      table.insert(list, { a = tb.pos, b = V(x, y, z) })
    end
    G.fx({ k = "smokeLaunch", id = e.id, list = list })
    task.delay(0.9, function()
      for _, it in ipairs(list) do
        table.insert(smokes, { p = it.b, r = SM.r, t0 = now(), t1 = now() + SM.life })
        G.fx({ k = "smokeCloud", p = it.b, r = SM.r, life = SM.life })
      end
    end)
    if P then G.pushOne(P) end
  end
  -- 激光告警自动打烟幕（Kit.lua）：没人开也能打
  function G.vehSmoke(e) smoke(e.driver, e) end
  -- 发动机烟幕（战雷的 ESS，用户 11-29「你根据战雷资料把bmpt功能都实现哈」；VehDefs ess）：按 U，从排气口往外喷 10 秒浓白烟——
  --   每 0.45 秒在排气口放一团（挡视线：同烟幕弹的 smokes，30 秒慢慢散），车开着就拖成一道烟墙；用完 45 秒以后才能再用
  local ESS = { dur = 10, gap = 0.45, cd = 45, r = 9, life = 30 }
  local function ess(P, e)
    local t = now()
    if e.locked or not e.def.ess or e.essOff or t < (e.essCd or 0) then return end   -- essOff：发动机烟幕是改装，还没研究（Tech.lua applyFx）
    e.essUntil, e.essCd, e.essNext = t + ESS.dur, t + ESS.cd, t
    e.model:SetAttribute("EssCd", workspace:GetServerTimeNow() + ESS.cd)   -- 客户端弹药栏那一格按服务器时间倒数
    if P then G.msg(P.pl, "good", "veh.essOn") end
  end
  local function essStep(e, t)
    if not e.essUntil or t > e.essUntil or t < (e.essNext or 0) or not e.alive then return end
    e.essNext = t + ESS.gap
    local d = e.def
    local p = (baseOf(e) * CF(-d.W * 0.4, (d.hullH or d.H * 0.55) * 0.8, d.L * 0.32)).Position   -- T-72 / T-90 的排气口在车尾左侧挡泥板上
    table.insert(smokes, { p = p, r = ESS.r, t0 = t, t1 = t + ESS.life })
    G.fx({ k = "essPuff", p = p, id = e.id })
    G.essPuffs = (G.essPuffs or 0) + 1   -- 测试用
  end
  G.vehEss = function(e) ess(e.driver, e) end   -- 测试用

  function G.driveInput(P, d)
    local e = P.vehicle
    if not e or not e.alive or type(d) ~= "table" then return end
    if e.driver ~= P then   -- 乘客：只能下车
      if d.op == "exit" and table.find(e.pass or {}, P) then unseat(P, e, true) end
      return
    end
    if d.op == "state" then sync(P, e, d)
    elseif d.op == "fire" then fire(P, e, d.w, d.dir, d.aim, d)
    elseif d.op == "smoke" then
      -- 按了放不出来的说一声为什么（没装 / 打光了 / 还在装）；激光告警自动打的（G.vehSmoke）不说
      if e.locked then return end
      local left = math.ceil((e.smokeNext or 0) - now())
      if e.model and e.model:GetAttribute("ModSmoke") == 0 then G.msg(P.pl, "bad", "veh.smokeOff")
      elseif e.smokeLeft <= 0 then G.msg(P.pl, "bad", "veh.smokeNone")
      elseif left > 0 then G.msg(P.pl, "info", "veh.smokeCd", left)
      else smoke(P, e) end
    elseif d.op == "lrf" then   -- 激光测距打了一下（客户端 Drive.lua laseNow）：瞄准线上带激光告警的敌车报警（没有激光测距机的车不算；一秒最多两次）
      local t = now()
      if e.def.lrf ~= false and typeof(d.dir) == "Vector3" and d.dir.Magnitude > 0.5 and t >= (e.lrfT or 0) then
        e.lrfT = t + 0.5
        local mz = VD.muzzle(e.def, baseOf(e), e.ty, e.gp, nil, e.my, e.mp)
        local ld = d.dir.Unit
        if ld:Dot(mz.LookVector) > 0.5 then   -- 和服务器记的炮口方向差不多才认
          G.lrfPings = (G.lrfPings or 0) + G.laserLine(mz.Position, ld, BAL.MAXR * BAL.S, e.team)   -- 测试用
        end
      end
    elseif d.op == "ess" then
      if e.locked or not e.def.ess then return end
      local left = math.ceil((e.essCd or 0) - now())
      if e.essOff then G.msg(P.pl, "bad", "veh.essOff")
      elseif now() < (e.essUntil or 0) then return   -- 正喷着
      elseif left > 0 then G.msg(P.pl, "info", "veh.essCd", left)
      else ess(P, e) end
    elseif d.op == "plow" then if G.kitPlow then G.kitPlow(P, e, d.down == true) end   -- 扫雷犁放下 / 升起（Kit.lua）
    elseif d.op == "exit" then unseat(P, e, true) end
  end

  ---------------------------------------------------------------- 撞车、摔落、翻车（用户「把123做掉」③：照战雷——车挡车、残骸挡车，撞得猛两辆都伤；摔下来伤；侧坡上翻车）
  --   怎么挡由开车的客户端算（Drive.lua，按 VehCollide 的盒子），这里验它报来的：撞车（ACT.vehRam）、摔落（ACT.vehFall）、翻车（ACT.vehFlip）；
  --   电脑车自己撞上的 AIVeh.lua 直接调 G.vehRamHit。伤法在 Wt.lua 的 G.wtImpact（战雷式伤害：行走部分、传动、发动机、乘员震伤）

  -- 车最近开得多快（格 / 秒：一秒里最快的那一下）、这几秒到过多高（Root 的高度：每 0.25 秒记一笔，记 7 秒）——sync 每次报位置、电脑车每一步记
  function G.vehNote(e, sp, y)
    local t = now()
    if sp ~= sp then sp = 0 end
    if sp >= (e.vPk or 0) or t - (e.vPkT or -9) > 1 then e.vPk, e.vPkT = sp, t end
    local H = e.yHist
    if not H then
      H = {}
      e.yHist = H
    end
    local last = H[#H]
    if not last or t - last.t >= 0.25 then
      table.insert(H, { t = t, y = y })
      if #H > 28 then table.remove(H, 1) end
    elseif y > last.y then
      last.y = y
    end
  end
  local function speedPk(e)
    if not e.alive or now() - (e.vPkT or -9) > 1.5 then return 0 end   -- 残骸、一阵子没报位置的：停着
    return e.vPk or 0
  end
  local function yTop(e, win)
    local t = now()
    local top = e.root.CFrame.Position.Y
    for _, s in ipairs(e.yHist or {}) do
      if t - s.t <= win and s.y > top then top = s.y end
    end
    return top
  end
  -- 撞车算谁「打的」：开车的真人；电脑车组（AIVeh 记分）；没人开的车按它那一队
  local function srcOf(e)
    local D = e.driver
    if D and D.pl then return { P = D, team = e.team, name = D.pl.DisplayName } end
    if e.ai and e.ai.crew then return { team = e.team, name = e.ai.crew.name, bot = e.ai.crew } end
    return { team = e.team, name = "?" }
  end

  -- 两车相撞（下面 ACT.vehRam 验过的；电脑车自己撞上的 AIVeh.lua 直接调）：closing 接近速度（格 / 秒）——按两车质量分速度变化
  --   （VehCollide.ramDv），两辆都按战雷式伤害伤（Wt.lua G.wtImpact）；同一对车 RAM_CD 秒只算一次（两边的客户端都会报）。
  --   同一队不伤（同 Ents.damageEnt：自己人不伤自己人）；撞残骸是自己撞的（同摔落，不算谁打的），残骸算 WRECK_K 倍重、它自己不再伤
  local ramCd = {}
  function G.vehRamHit(a, b, closing, pos)
    if not (a and b and a.def and b.def) or a == b or not a.alive then return false end
    local t = now()
    local key = (a.id < b.id) and (a.id .. "|" .. b.id) or (b.id .. "|" .. a.id)
    if t < (ramCd[key] or 0) then return false end
    ramCd[key] = t + VC.RAM_CD
    G.vehRams = (G.vehRams or 0) + 1   -- 测试用：验过、算了的撞车
    local wreck = not b.alive
    if not wreck and a.team == b.team then return true end
    local mA, mB = VC.mass(a.def), VC.mass(b.def)
    if wreck then mB = mB * VC.WRECK_K end
    local dvA, dvB = VC.ramDv(closing, mA, mB)
    G.vehRamLast = { a = a.id, b = b.id, v = closing, dvA = dvA, dvB = dvB }   -- 测试用
    if not G.wtImpact then return true end
    local p = pos or (a.root.CFrame.Position + b.root.CFrame.Position) / 2
    local srcA, srcB = (not wreck) and srcOf(b) or nil, srcOf(a)   -- 先记下来：撞毁了车里的人就下车了
    G.try("撞车", G.wtImpact, a, dvA, srcA, "ram", p)
    if not wreck and b.alive then G.try("撞车", G.wtImpact, b, dvB, srcB, "ram", p) end
    return true
  end

  -- 客户端报的撞车（Drive.lua：撞上别的车、残骸那一下两车接近的速度，格 / 秒）：两辆车都在、离得够近（两个盒子的缝不超过 3 格 +
  --   接近速度 × 0.35 秒：客户端看到的别人的车比服务器晚一点，它自己报位置也晚一点）、速度不比两车最近一秒跑过的最快速度之和快
  --   （超了按上限算——卡一下时位置报得晚，不整个不认），才算
  function G.ACT.vehRam(P, otherId, closing)
    local e = P.vehicle
    if not e or e.driver ~= P or not e.alive or not e.def or e.lcac or e.flip then return end
    if type(closing) ~= "number" or closing ~= closing or closing < VC.RAM_MIN * 0.9 then return end
    local o = type(otherId) == "string" and G.entById[otherId] or nil
    if not o or o == e or o.kind ~= "veh" or not o.def or o.lcac or not (o.alive or o.wreck) then return end
    local ba, bb = VC.box(e.root.CFrame, e.root.Size), VC.box(o.root.CFrame, o.root.Size)
    if -VC.sat(ba, bb) > 3 + closing * 0.35 or VC.yOver(ba, bb) < -2 then
      G.vehRamBad = (G.vehRamBad or 0) + 1   -- 测试用：没认的
      return
    end
    local cap = speedPk(e) + speedPk(o) + 6
    local hard = ((e.def.speed or 40) + (o.alive and (o.def.speed or 40) or 0)) * 1.3
    G.vehRamHit(e, o, math.min(closing, cap, hard))
  end

  -- 摔落（Drive.lua 落地那一下报的：顺着地面法线砸下来的速度，格 / 秒）：按这几秒车到过多高验（VehCollide.fallMax：从那么高掉下来最快多快，
  --   再加车速顺着坡面的那一份），超了按上限算；一秒最多报一次。伤法同撞车（Wt.lua G.wtImpact，kind = "fall"；不算谁打的）
  function G.ACT.vehFall(P, imp)
    local e = P.vehicle
    if not e or e.driver ~= P or not e.alive or not e.def or e.lcac then return end
    if type(imp) ~= "number" or imp ~= imp or imp <= 0 then return end
    local t = now()
    if t - (e.fallT or -9) < 0.8 then return end
    e.fallT = t
    local p = e.root.CFrame.Position
    local rest = Map.ground(p.X, p.Z) + e.def.H / 2   -- 落地以后 Root 大概在多高
    local v = math.min(imp, VC.fallMax(yTop(e, 7) - rest, speedPk(e)))
    e.fallV = v / VC.M   -- 测试用（米 / 秒）
    G.vehFalls = (G.vehFalls or 0) + 1
    if G.wtImpact then G.try("摔落", G.wtImpact, e, v / VC.M, nil, "fall", p) end
  end

  -- 翻车（Drive.lua 判的：侧坡上过了横向稳定角撑够一会儿、落地时侧倾差太多）：看一眼车身真的歪得厉害（最近报的姿态歪了 20° 以上，
  --   或者这块地按服务器算也歪到稳定角的七成半）、或者刚报过落地，就记下翻了——实体属性 Flip（±1：往右 / 左翻；别人的画面上侧躺着，View.lua），
  --   打不了炮、炮塔不转（上面 fire、sync 不认）；回机库照常（长按 H，Tech.lua treeLeave），能下车的模式照常下车
  function G.ACT.vehFlip(P, side, why)
    local e = P.vehicle
    if not e or e.driver ~= P or not e.alive or not e.def or e.flip or e.lcac or e.locked then return end
    if side ~= 1 and side ~= -1 then return end
    local cf = e.root.CFrame
    local ok = VC.tiltDeg(cf) >= 20 or now() - (e.fallT or -9) <= 2
    if not ok then
      local p, lv = cf.Position, cf.LookVector
      ok = VC.tiltAt(Map, e.def, p.X, p.Z, math.atan2(-lv.X, -lv.Z)) >= VC.tipDeg(e.def) * 0.75
    end
    if not ok then
      G.vehFlipBad = (G.vehFlipBad or 0) + 1   -- 测试用：没认的
      return
    end
    e.flip, e.flipAt = side, cf.Position
    e.model:SetAttribute("Flip", side)
    e.model:SetAttribute("Sp", 0)   -- 车轮不转了（sync 翻了以后不再写车速）
    G.vehFlips = (G.vehFlips or 0) + 1
    local _ = why
  end

  -- 电脑车挡车（AIVeh.lua）：pos 附近 r 格以内的地面载具（活的、残骸）和停在地上的飞机、直升机——盒子、叠着时这边让多少
  --   （按质量分；残骸、飞机全让），e 这一辆自己不算
  function G.vehObsNear(e, pos, r)
    local out = {}
    local mine = VC.mass(e.def)
    for _, x in ipairs(G.ents) do
      if x ~= e and x.root and x.root.Parent and not x.lcac
        and ((x.kind == "veh" and (x.alive or x.wreck)) or (x.air and x.alive and x.onGround)) then
        local q = x.root.CFrame.Position
        local rr = r + x.root.Size.Magnitude * 0.5
        local dx, dz = q.X - pos.X, q.Z - pos.Z
        if dx * dx + dz * dz < rr * rr then
          local m = x.air and 9 or VC.mass(x.def)
          table.insert(out, { box = VC.box(x.root.CFrame, x.root.Size), share = (x.alive and not x.air) and m / (m + mine) or 1, e = x })
        end
      end
    end
    return out
  end

  ---------------------------------------------------------------- 每帧：车组跟着车走；空车放久了收走

  G.onFrame(function(dt)
    stepLcacs(dt)
    local t = now()
    for _, e in ipairs(table.clone(vehicles)) do
      if e.gunHit or e.hullHit or e.turHit then placeGunHit(e) end
      if e.essUntil then essStep(e, t) end
      local D = e.driver
      if D then
        if not D.alive or not D.char or not D.char.Parent or G.P[D.pl] ~= D then
          e.driver = nil
          e.emptyAt = t
          e.model:SetAttribute("Driver", 0)
        else
          D.char:PivotTo(e.root.CFrame)
        end
      end
      if e.pass and #e.pass > 0 then   -- 乘客跟着车走（走了、死了、换了角色的去掉）
        for i = #e.pass, 1, -1 do
          local Q = e.pass[i]
          if not Q.alive or not Q.char or not Q.char.Parent or G.P[Q.pl] ~= Q or Q.vehicle ~= e then
            table.remove(e.pass, i)
          else
            Q.char:PivotTo(e.root.CFrame)
          end
        end
        if e.model:GetAttribute("Pass") ~= #e.pass then e.model:SetAttribute("Pass", #e.pass) end
      end
      if not D and e.alive and e.emptyAt and t - e.emptyAt > 90 and #(e.pass or {}) == 0 then   -- 没人开、也没坐人 90 秒：收走（不算冷却）
        for i, x in ipairs(vehicles) do
          if x == e then table.remove(vehicles, i) break end
        end
        if e.lcac then G.removeEnt(e.lcac) end
        G.removeEnt(e)
      end
    end
  end)

  -- 给客户端的：自己的车（弹药、烟幕弹）、名额
  function G.vehState(P)
    local e = P.vehicle
    if not e or not e.alive then return nil end
    local ammo = {}
    for wid, st in pairs(e.wst) do ammo[wid] = { st.mag, st.reserve } end
    local pass = e.driver ~= P   -- 坐后面的乘客（客户端 Ride.lua 管镜头、下车）
    return { id = e.id, m = e.def.id, locked = e.locked or false, smoke = e.smokeLeft, ammo = ammo,
      pass = pass or nil, seats = (e.def.seats or 1) - 1, np = #(e.pass or {}), drv = e.driver and e.driver.pl.DisplayName or (e.ai and "AI") or nil }
  end

  G.on("died", function(P)
    local e = P.vehicle
    if e then unseat(P, e, false) end
  end)
  G.on("left", function(P)
    local e = P.vehicle
    if e then unseat(P, e, false) end
  end)
  G.on("roundStart", function()
    for _, e in ipairs(wrecks) do G.removeEnt(e) end   -- 上一局留下的残骸
    table.clear(wrecks)
    -- 训练场里试驾的车、靶车不动（11-28：训练场开服就建，主界面就能试驾——投票定图、开局时人还在训练场里开着车）
    local keep = {}
    for _, e in ipairs(vehicles) do
      if e.alive and (e.testDrive or e.testDummy) then keep[#keep + 1] = e else G.removeEnt(e) end
    end
    for _, b in ipairs(lcacs) do G.removeEnt(b) end
    vehicles, lcacs = keep, {}
    G.vehicles = vehicles
    pending = { atk = {}, def = {} }
    table.clear(smokes)
    table.clear(ramCd)   -- 撞车的冷却（上一局的车都收了）
    for _, P in pairs(G.P) do if not P.inTest then P.vehicle = nil end end
  end)
end

return Armor

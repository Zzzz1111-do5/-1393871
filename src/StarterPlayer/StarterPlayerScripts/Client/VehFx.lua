--!native
--!optimize 2
-- Roblox全面大战场（客户端）——地面载具自己身上的特效（12-27 第一百零四包，用户「全面把这个游戏的特效和音效做到极致」）
--   原来只有车尾两团尘、两个一样位置的排气口。这里补上缺的，全用自带的柔边贴图（VfxLib.TX），离得近才画：
--   · 扬尘分层：车尾那两团大尘照旧（VehModels / View），这里加履带两侧往外翻的矮尘帘、履带后面甩起来的土块雪粒、
--     别人的车身后跟着风飘的一长条淡尘（远处靠它看出有车在跑）；原地转向也扬尘；按脚下的地面换颜色和浓淡（G.dustOf，View 的大尘也用它）；
--     在水里蹚的时候车头两边和履带后面翻白水花
--   · 排气口按真车的位置（EX 表）：T-72 / T-90 / 59 式在左翼子板，T-80 / M1 在车尾正中，豹 1 在两侧，BMP / 布雷德利 / 113 在车头右侧……
--     原来所有车都是车尾左右各一个——前置发动机的步战车从屁股冒烟；刚打着火那一下喷一口浓烟
--   · 炮管余烟：主炮打完，炮口往外淌几秒的烟，跟着炮管走；机炮、机枪打了一长串，停火以后枪口冒一缕
--   · 抛壳：机炮、车顶机枪的弹壳往右抛出去，落地弹一下、叮一声；T-72 / T-90 / 96 / 99 一发打完，半可燃药筒的底从炮塔后面抛出来
--   · 擦碰：撞上墙、石头、别的车，接触的地方迸火星、掉灰；贴着墙蹭着走一路迸
--   · 灭火：按下灭火器，动力舱和舱口往外喷一大股白的灭火剂（服务器 Wt.lua 发 k = "ext"，大家都看得见）
--   每帧只挪在飞的弹壳和在冒烟的炮口（各几个零件，一次 BulkMoveTo）；尘帘、土块、水花的发射器挂在 View 每帧摆的挂点（v.anchor）上，不用自己挪
local VehFx = {}

---------------------------------------------------------------- 排气口在哪（VehModels 拼车时问）
--   { x（× 车宽）, y（× 车体高）, z（× 车长，正的是车尾）, 往哪喷 }：U 上、B 后、L 左、R 右
local EXR = { { 0.46, 0.88, -0.16, "R" } }                               -- 动力舱在车头右边的步战车、自行火炮
local REAR2 = { { -0.3, 0.74, 0.5, "B" }, { 0.3, 0.74, 0.5, "B" } }      -- 车尾板左右各一个（豹 2 那样）
local LEFT = { { -0.47, 0.88, 0.24, "L" } }                              -- 左翼子板后段（T-72、T-90、T-54 / 59、96 式）
local TRUCK = { { 0.42, 0.46, -0.2, "R" } }                              -- 卡车底盘：驾驶室后面右侧
local EX = {
  t72ural = LEFT, t72a = LEFT, t72b = LEFT, t72b3 = LEFT, t90a = LEFT, t90m = LEFT, bmpt = LEFT,
  type59 = LEFT, type69 = LEFT, ztz96 = LEFT, ztz96a = LEFT, ztz96base = LEFT,
  t80b = { { 0, 0.66, 0.5, "B" } }, t80u = { { 0, 0.66, 0.5, "B" } }, t80bvm = { { 0, 0.66, 0.5, "B" } },
  t64a = { { 0, 0.92, 0.5, "B" } }, t64b = { { 0, 0.92, 0.5, "B" } },
  ztz99a = { { -0.38, 0.9, 0.47, "B" }, { 0.38, 0.9, 0.47, "B" } }, ztz99base = { { -0.38, 0.9, 0.47, "B" }, { 0.38, 0.9, 0.47, "B" } },
  leo1 = { { -0.47, 0.84, 0.36, "L" }, { 0.47, 0.84, 0.36, "R" } },
  leclerc = { { 0.28, 0.8, 0.5, "B" } },
  m60a1 = { { -0.16, 0.7, 0.5, "B" }, { 0.16, 0.7, 0.5, "B" } }, m60a3 = { { -0.16, 0.7, 0.5, "B" }, { 0.16, 0.7, 0.5, "B" } },
  m1a1 = { { -0.12, 0.68, 0.5, "B" }, { 0.12, 0.68, 0.5, "B" } }, m1a2 = { { -0.12, 0.68, 0.5, "B" }, { 0.12, 0.68, 0.5, "B" } },
  type74 = { { -0.3, 0.86, 0.5, "B" }, { 0.3, 0.86, 0.5, "B" } }, type74g = { { -0.3, 0.86, 0.5, "B" }, { 0.3, 0.86, 0.5, "B" } },
  m551 = { { 0.22, 1.02, 0.42, "U" } },
  m26 = { { -0.07, 0.86, 0.5, "B" }, { 0.07, 0.86, 0.5, "B" } },
  sherman = { { -0.16, 0.42, 0.5, "B" }, { 0.16, 0.42, 0.5, "B" } },
  t3485 = { { -0.16, 0.66, 0.5, "B" }, { 0.16, 0.66, 0.5, "B" } }, t34m42 = { { -0.16, 0.66, 0.5, "B" }, { 0.16, 0.66, 0.5, "B" } },
  su100 = { { -0.16, 0.66, 0.5, "B" }, { 0.16, 0.66, 0.5, "B" } },
  kv1 = { { -0.2, 1.04, 0.3, "U" }, { 0.2, 1.04, 0.3, "U" } },
  t26 = { { 0, 0.86, 0.5, "B" } },
  tiger1 = { { -0.16, 1.02, 0.51, "U" }, { 0.16, 1.02, 0.51, "U" } },
  pz4h = { { 0, 0.5, 0.51, "B" } }, pz3j = { { -0.2, 0.42, 0.5, "B" }, { 0.2, 0.42, 0.5, "B" } },
  chiha = { { -0.44, 0.78, 0.34, "B" }, { 0.44, 0.78, 0.34, "B" } }, chinu = { { -0.44, 0.78, 0.34, "B" }, { 0.44, 0.78, 0.34, "B" } },
  m42 = { { -0.42, 0.94, 0.36, "B" }, { 0.42, 0.94, 0.36, "B" } },
  gepard1a1 = { { -0.47, 0.84, 0.36, "L" }, { 0.47, 0.84, 0.36, "R" } }, gepard1a2 = { { -0.47, 0.84, 0.36, "L" }, { 0.47, 0.84, 0.36, "R" } },
  bmp1 = { { 0.4, 1.02, -0.02, "U" } }, bmp2 = { { 0.4, 1.02, -0.02, "U" } }, bmp2m = { { 0.4, 1.02, -0.02, "U" } }, type86 = { { 0.4, 1.02, -0.02, "U" } },
  m2a3 = { { 0.4, 1.0, -0.14, "U" } },
  m163 = { { 0.2, 1.02, -0.26, "U" } }, adats = { { 0.2, 1.02, -0.26, "U" } },
  hq17 = { { 0.3, 0.94, 0.42, "U" } },
  brdm2 = { { -0.44, 0.72, 0.42, "L" }, { 0.44, 0.72, 0.42, "R" } }, strela1 = { { -0.44, 0.72, 0.42, "L" }, { 0.44, 0.72, 0.42, "R" } },
  type87rcv = { { 0.46, 0.84, 0.3, "R" } },
  hmmwv = { { 0.34, 0.2, 0.5, "B" } }, jltv = { { -0.42, 0.24, 0.4, "L" } },
  cram = TRUCK, fk2000 = TRUCK, ld2000 = TRUCK, nasams = TRUCK, pantsir = TRUCK, patriot = TRUCK, pgl625 = TRUCK,
}
local DIRN = { U = "Top", B = "Back", L = "Left", R = "Right" }
-- 这辆车的排气口：{ { cf 车体坐标, dir 往哪喷 } … }
function VehFx.exhaustOf(d)
  local t = EX[d.id or ""] or EX[d.like or ""]
  if not t then t = (d.cat == "tank") and REAR2 or ((d.arch == "wheeled" and d.cat == "aa") and TRUCK or EXR) end
  local out = {}
  local W, L, hh = d.W or 9, d.L or 18, d.hullH or 4.5
  for i, e in ipairs(t) do
    out[i] = { cf = CFrame.new(e[1] * W, e[2] * hh, e[3] * L), dir = Enum.NormalId[DIRN[e[4]]] }
  end
  return out
end

-- 半可燃药筒：打完一发把药筒底从炮塔后面抛出来的（T-64 / T-80 的药筒底留在转盘里，不抛）
local STUB = { t72ural = true, t72a = true, t72b = true, t72b3 = true, t90a = true, t90m = true, ztz96 = true, ztz96a = true, ztz96base = true,
  ztz99a = true, ztz99base = true }
-- 弹壳收在车里、不往外抛的（六管炮的弹鼓把空壳收回去）
local NOCASE = { cram = true, ld2000 = true }

function VehFx.init(G)
  local RS = game:GetService("ReplicatedStorage")
  local HitSurf = require(RS:WaitForChild("HitSurf"))
  local Map = G.Map
  local VL = G.vfx
  if not VL then return end
  local V, CF, RGB = Vector3.new, CFrame.new, Color3.fromRGB
  local TX, ns, cs, upCF = VL.TX, VL.ns, VL.cs, VL.upCF
  local NID = Enum.NormalId
  local UP = V(0, 1, 0)
  local GRAV = 27.5   -- 格 / 秒²（9.81 米，1 米 = 2.8 格）
  local rnd = math.random
  local FXF = VL.folder.Parent
  VehFx.stat = { case = 0, stub = 0, barrel = 0, ext = 0, bump = 0, scrape = 0, start = 0, build = 0 }   -- 测试看
  local stat = VehFx.stat
  G.vehFxStat = stat

  ---------------------------------------------------------------- 脚下的地面 → 尘的颜色、浓淡
  --   k 浓淡（× 车尾大尘的喷量）、soft 软地（履带带得起土块：几成）、clod 土块颜色、snow 雪（土块换成白雪粒）
  local BASE = {
    Ground = { 1, RGB(168, 142, 104), 1, RGB(96, 78, 56) }, Sand = { 1, RGB(192, 175, 142), 1, RGB(152, 128, 96) },
    Sandstone = { 0.5, RGB(196, 176, 138), 0.3, RGB(150, 124, 92) }, Salt = { 0.9, RGB(214, 204, 176), 0.8, RGB(180, 164, 130) },
    Mud = { 0.32, RGB(128, 106, 82), 1.2, RGB(66, 50, 36) },
    Grass = { 0.45, RGB(150, 140, 112), 0.6, RGB(82, 74, 46) }, LeafyGrass = { 0.42, RGB(146, 138, 112), 0.6, RGB(74, 70, 44) },
    Rock = { 0.3, RGB(150, 146, 138), 0.15, RGB(104, 102, 98) }, Slate = { 0.3, RGB(150, 146, 138), 0.15, RGB(104, 102, 98) },
    Basalt = { 0.3, RGB(138, 134, 128), 0.15, RGB(84, 82, 80) }, Limestone = { 0.42, RGB(186, 180, 164), 0.25, RGB(150, 144, 130) },
    CrackedLava = { 0.4, RGB(150, 132, 108), 0.3, RGB(90, 74, 58) },
    Concrete = { 0.22, RGB(164, 160, 152), 0, nil }, Asphalt = { 0.2, RGB(150, 146, 138), 0, nil }, Pavement = { 0.22, RGB(160, 156, 148), 0, nil },
    Cobblestone = { 0.24, RGB(158, 150, 138), 0, nil }, Brick = { 0.24, RGB(168, 146, 128), 0, nil }, WoodPlanks = { 0.12, RGB(160, 148, 128), 0, nil },
    Snow = { 0.95, RGB(238, 242, 248), 1, RGB(236, 240, 248), true }, Ice = { 0.2, RGB(232, 238, 246), 0.2, RGB(230, 238, 248), true },
    Glacier = { 0.25, RGB(232, 238, 246), 0.25, RGB(230, 238, 248), true },
  }
  local DUST, DUST0 = {}, nil
  local function buildDust()
    DUST = {}
    local wet = Map.id == "mistfall"   -- 雨林：地是湿的，尘少、泥多
    for name, b in pairs(BASE) do
      local ok, m = pcall(function() return Enum.Material[name] end)
      if ok and m then
        local col = b[2]
        -- 沙漠图的沙尘照原来定的颜色；别的图跟着那张图的地面颜色走（提亮、去一点色：扬起来的干土比地面浅）
        local gc = (not Map.DESERT and not b[5]) and Map.COLORS and Map.COLORS[name] or nil
        if gc then col = gc:Lerp(RGB(226, 220, 204), 0.36) end
        local k = b[1]
        if wet and b[3] > 0 and name ~= "Sand" then k = k * 0.6 end
        DUST[m] = { k = k, col = col, soft = b[3], clod = b[4], snow = b[5] == true, name = name }
      end
    end
    DUST0 = { k = 0.45, col = RGB(150, 140, 112), soft = 0.4, clod = RGB(82, 74, 46), snow = false, name = "" }
  end
  buildDust()
  if G.onMap then G.onMap(buildDust) end
  function G.dustOf(m) return (m and DUST[m]) or DUST0 end

  ---------------------------------------------------------------- 发射器的样子
  local function lerpC(c, k) return c:Lerp(RGB(255, 255, 255), k) end
  -- 履带两侧往外翻的矮尘帘
  local function oCurt()
    return { tex = TX.SMOKE, life = { 1.0, 2.1 }, spd = { 2.4, 6 }, dir = NID.Front, spread = { 30, 14 }, drag = 1.7, acc = V(0, 1.1, 0), wind = true, rot = 20,
      size = VL.nsE(0, 1.2, 0.3, 0.3, 3.8, 0.8, 1, 8.4, 1.6), tr = ns(0, 0.72, 0.14, 0.6, 0.5, 0.78, 1, 1), col = cs(RGB(206, 190, 150)), li = 1 }
  end
  -- 履带后面甩起来的土块（一颗就是一把碎土）；雪地是白雪粒
  local function oSpray(snow)
    if snow then
      return { tex = TX.GLOW, life = { 0.4, 0.85 }, spd = { 9, 22 }, dir = NID.Front, spread = { 18, 14 }, drag = 0.7, acc = V(0, -34, 0),
        size = ns(0, 0.22, 1, 0.12), tr = ns(0, 0, 0.75, 0.2, 1, 1), col = cs(RGB(246, 249, 255)), li = 1 }
    end
    return { tex = TX.GRIT, life = { 0.4, 0.85 }, spd = { 10, 22 }, dir = NID.Front, spread = { 18, 14 }, drag = 0.6, acc = V(0, -42, 0), rot = 140,
      size = ns(0, 0.9, 1, 1.7), tr = ns(0, 0.05, 0.7, 0.35, 1, 1), col = cs(RGB(120, 100, 74)), li = 1 }
  end
  -- 别人的车身后一长条跟着风飘的淡尘
  local function oHaze()
    return { tex = TX.SMOKE, life = { 6, 9 }, spd = { 0.6, 2.4 }, dir = NID.Top, spread = 60, drag = 0.35, acc = V(0, 0.35, 0), wind = true, rot = 5,
      size = VL.nsE(0, 9, 2, 0.35, 24, 5, 1, 38, 8), tr = ns(0, 1, 0.08, 0.86, 0.45, 0.91, 1, 1), col = cs(RGB(214, 200, 166)), li = 1 }
  end
  -- 蹚水：往两边翻的白水花
  local function oWade()
    return { tex = TX.SMOKE, life = { 0.4, 0.95 }, spd = { 5, 12 }, dir = NID.Front, spread = { 34, 24 }, drag = 1.0, acc = V(0, -24, 0), rot = 60,
      size = ns(0, 0.8, 0.4, 2.2, 1, 3.6), tr = ns(0, 0.35, 0.5, 0.55, 1, 1), col = cs(RGB(228, 236, 238)), li = 1 }
  end

  ---------------------------------------------------------------- 一辆车的扬尘、水花（近了、动了才建）
  local fx = setmetatable({}, { __mode = "k" })   -- [视图] = { M, curt, spray, haze, wade, … }
  local function em(a, o)
    local pe = Instance.new("ParticleEmitter")
    VL.apply(pe, o)
    pe.Rate = 0
    pe.Parent = a
    return pe
  end
  local function build(v)
    local d = v.def
    local F = { M = v.M, curt = {}, spray = {}, wade = {}, wadeA = {} }
    local down = -(d.H + 1)   -- 挂点在车顶上一格（View.lua）：换回车底坐标
    local function att(name, cf)
      local a = Instance.new("Attachment")
      a.Name = name
      a.CFrame = CF(0, down, 0) * cf
      a.Parent = v.anchor
      return a
    end
    local x = d.W * 0.45
    for _, s in ipairs({ -1, 1 }) do
      for _, z in ipairs({ -0.1, 0.3 }) do   -- 往外、稍往后翻
        local a = att("DustCurtain", CFrame.lookAt(V(s * x, 0.5, z * d.L), V(s * (x + 10), 2.6, z * d.L + 4)))
        F.curt[#F.curt + 1] = em(a, oCurt())
      end
      local b = att("TrackSpray", CFrame.lookAt(V(s * d.W * 0.38, 0.8, d.L * 0.47), V(s * d.W * 0.38, 0.8 + 7, d.L * 0.47 + 10)))
      F.spray[#F.spray + 1] = { em(b, oSpray(false)), em(b, oSpray(true)) }
      local w1 = att("WadeBow", CFrame.lookAt(V(s * d.W * 0.4, 0, -d.L * 0.46), V(s * (d.W * 0.4 + 10), 5, -d.L * 0.46 - 3)))
      local w2 = att("WadeRear", CFrame.lookAt(V(s * d.W * 0.4, 0, d.L * 0.44), V(s * (d.W * 0.4 + 4), 6, d.L * 0.44 + 10)))
      F.wade[#F.wade + 1] = em(w1, oWade())
      F.wade[#F.wade + 1] = em(w2, oWade())
      F.wadeA[#F.wadeA + 1] = w1
      F.wadeA[#F.wadeA + 1] = w2
    end
    F.haze = em(att("DustHaze", CF(0, 2.2, d.L * 0.5)), oHaze())
    stat.build += 1
    return F
  end
  local function setRate(pe, r)
    local cur = pe.Rate
    if r <= 0.05 then
      if cur ~= 0 then pe.Rate = 0 end
    elseif cur == 0 or math.abs(r - cur) > cur * 0.12 then pe.Rate = r end
  end
  local function quiet(F)
    if F.off then return end
    F.off = true
    for _, pe in ipairs(F.curt) do setRate(pe, 0) end
    for _, p in ipairs(F.spray) do setRate(p[1], 0) setRate(p[2], 0) end
    for _, pe in ipairs(F.wade) do setRate(pe, 0) end
    setRate(F.haze, 0)
  end
  local function paint(F, D)   -- 换了地面：换颜色
    if F.dust == D then return end
    F.dust = D
    local c = cs(D.col)
    for _, pe in ipairs(F.curt) do pe.Color = c end
    F.haze.Color = cs(lerpC(D.col, 0.18))
    if D.clod and not D.snow then
      for _, p in ipairs(F.spray) do p[1].Color = cs(D.clod) end
    end
  end

  -- 刚打着火：排气口喷一口浓的（柴油机点火那一下黑烟，燃气轮机是淡的热气：颜色 VehModels 已经分了）
  local function startPuff(v)
    local M = v.M
    if not (M and M.exhaust) then return end
    stat.start += 1
    for i = 0, 6 do
      task.delay(i * 0.13, function()
        if v.M ~= M or v.wrecked then return end
        for _, pe in ipairs(M.exhaust) do pcall(function() pe:Emit((i < 3) and 4 or 2) end) end
      end)
    end
  end

  local function slow(v, dtS)   -- 每秒 10 次：喷多少
    local d = v.def
    local pos = v.hullF.Position
    local tl, dd, de = VL.lod(pos)
    -- 打着火（驾驶位有人了）
    local lit = v.crewed == true
    if v.vfLit == nil then v.vfLit = lit
    elseif lit ~= v.vfLit then
      v.vfLit = lit
      if lit and tl <= 2 and not v.wrecked then startPuff(v) end
    end
    local F = fx[v]
    local sp = math.abs(v.speed or 0)
    local turn = (d.arch == "tracked") and math.abs(v.steer or 0) or 0
    -- 12-28 第一百一十三包：别的车身后那条扬尘用体积渲的连续帧（SimFx.lua），隔着一段距离才放（近了就在尘里面，照旧粒子）
    if G.simFx and G.simFx.trail then
      local want = 0
      local d0 = v.simDust and 60 or 75
      if not v.wrecked and not v.farPut and dd > d0 and sp > 9 and not (G.drive ~= nil and G.drive.id ~= nil and G.drive.id == v.id)
        and not (v.em ~= nil and v.em:GetAttribute("Flip") ~= nil) and (d.arch == "tracked" or d.arch == "wheeled") and Map.height(pos.X, pos.Z) > -0.4 then
        want = math.clamp((sp - 8) / 24, 0, 1) * math.min(1, (v.dustK or 0.5) * 1.1)
      end
      v.simDust = G.simFx.trail(v, want) or nil
    end
    local moving = not v.wrecked and not v.farPut and tl <= 2 and (sp > 2.5 or turn > 0.15)
    if not moving or not (v.anchor and v.anchor.Parent) then
      if F then quiet(F) end
      return
    end
    if not F or F.M ~= v.M then
      F = build(v)
      fx[v] = F
    end
    F.off = false
    local pk = VL.perfK()
    local own = (G.drive ~= nil and G.drive.id ~= nil and G.drive.id == v.id) and G.drive or nil
    local h = Map.height(pos.X, pos.Z)
    local inWater = h < -0.4 and pos.Y < 0.4
    -- 蹚水：水面（y = 0）在车体坐标里多高，水花从那里翻出来
    local wr = 0
    if inWater and sp > 2 then
      wr = math.clamp((sp - 2) * 1.5, 0, 24) * pk * ((tl == 2) and 0.5 or 1)
      local ly = -pos.Y + 0.2
      if math.abs(ly - (F.ly or -99)) > 0.2 then
        F.ly = ly
        local dy = -(d.H + 1) + ly
        for _, a in ipairs(F.wadeA) do a.Position = V(a.Position.X, dy, a.Position.Z) end
      end
    end
    for _, pe in ipairs(F.wade) do setRate(pe, wr) end
    local D = v.dustD or DUST0
    local flip = (own and own.flip ~= nil) or (v.em ~= nil and v.em:GetAttribute("Flip") ~= nil)
    if inWater or flip then
      for _, pe in ipairs(F.curt) do setRate(pe, 0) end
      for _, p in ipairs(F.spray) do setRate(p[1], 0) setRate(p[2], 0) end
      setRate(F.haze, 0)
      return
    end
    paint(F, D)
    -- 尘帘：开得快、原地转（履带横着刮地）、侧滑都有
    local slip = (own and own.slipA) and math.clamp(math.abs(math.sin(own.slipA)) * 3, 0, 1.5) or 0
    local cr = math.clamp((sp - 5) * 0.34, 0, 9) * (1 + slip)
    if sp < 14 then cr = cr + 5 * turn * (1 - sp / 14) end
    cr = cr * D.k * pk * ((tl == 2) and 0.55 or 1)
    if v.simDust then cr *= 0.4 end
    for _, pe in ipairs(F.curt) do setRate(pe, cr) end
    -- 土块：近处才看得清
    local sr = (de < 280 and D.soft > 0) and math.clamp((sp - 8) * 0.9, 0, 20) * D.soft * pk or 0
    for _, p in ipairs(F.spray) do
      setRate(p[1], D.snow and 0 or sr)
      setRate(p[2], D.snow and sr * 1.8 or 0)
    end
    -- 身后一长条淡尘：只给隔着一段距离看的车（镜头就在车后面时那几团贴着镜头，糊一层还费显卡）
    local hr = (not v.simDust and not own and dd > 150 and D.k >= 0.7 and sp > 11) and 2.6 * D.k * math.min(1, sp / 30) * pk or 0
    setRate(F.haze, hr)
  end

  -- 砸在地上（跳过坎、翻车砸下来，Drive.lua）：两侧各翻出一片尘
  function G.vehLandFx(v, k)
    if not v or not v.M or not v.hullF or not (v.anchor and v.anchor.Parent) then return end
    local F = fx[v]
    if not F or F.M ~= v.M then
      F = build(v)
      fx[v] = F
    end
    paint(F, v.dustD or DUST0)
    local n = math.floor(3 + 9 * math.clamp(k or 0.5, 0, 1))
    for _, pe in ipairs(F.curt) do pcall(function() pe:Emit(n) end) end
    local D = F.dust
    if D.soft > 0.3 then
      for _, p in ipairs(F.spray) do pcall(function() p[D.snow and 2 or 1]:Emit(n) end) end
    end
  end

  ---------------------------------------------------------------- 炮管余烟
  local BK = {   -- 各一小池：主炮、机炮、机枪
    tank = { n = 5, o = { tex = TX.SMOKE, life = { 1.4, 2.8 }, spd = { 0.6, 1.8 }, spread = 32, size = ns(0, 0.45, 0.3, 1.5, 1, 3.6), tr = ns(0, 0.56, 0.35, 0.74, 1, 1),
      col = cs(RGB(214, 213, 208), RGB(186, 186, 182)), acc = V(0, 2.2, 0), drag = 0.8, wind = true, rot = 26, li = 1 } },
    ac = { n = 5, o = { tex = TX.SMOKE, life = { 0.9, 1.9 }, spd = { 0.5, 1.4 }, spread = 26, size = ns(0, 0.24, 0.3, 0.9, 1, 2.4), tr = ns(0, 0.6, 0.35, 0.76, 1, 1),
      col = cs(RGB(206, 206, 202), RGB(180, 180, 176)), acc = V(0, 2.6, 0), drag = 0.8, wind = true, rot = 30, li = 1 } },
    mg = { n = 4, o = { tex = TX.SMOKE, life = { 0.7, 1.5 }, spd = { 0.4, 1.1 }, spread = 22, size = ns(0, 0.14, 0.3, 0.6, 1, 1.6), tr = ns(0, 0.62, 0.35, 0.78, 1, 1),
      col = cs(RGB(206, 206, 202), RGB(182, 182, 178)), acc = V(0, 2.6, 0), drag = 0.8, wind = true, rot = 30, li = 1 } },
  }
  local HIDE = CF(0, -2000, 0)
  local barrels = {}   -- 正在冒的
  local function bFrame(b)
    local v = b.v
    if b.f == "r" then return v.rgF end
    return v.gF
  end
  local function barrelSmoke(v, f, loc, kind, dur, r0, wait)
    local P = BK[kind]
    P.pool = P.pool or {}
    -- 同一根炮管还在冒：接着冒
    local s = nil
    for _, b in ipairs(barrels) do
      if b.v == v and b.f == f and b.kind == kind and (b.loc - loc).Magnitude < 0.8 then s = b break end
    end
    if not s then
      for _, b in ipairs(P.pool) do if not b.on then s = b break end end
      if not s and #P.pool < P.n then
        local h = VL.holder("BarrelSmoke")
        s = { h = h, pe = em(h, P.o), kind = kind }
        P.pool[#P.pool + 1] = s
      end
      if not s then return end
      barrels[#barrels + 1] = s
    end
    s.on, s.v, s.f, s.loc = true, v, f, loc
    s.t0, s.dur, s.r0 = os.clock() + (wait or 0), dur, r0
    stat.barrel += 1
  end
  -- 主炮、机枪、机炮打了一发（Fx.lua vfire）
  local heat = {}   -- [视图] = { g = { n, t, loc, kind }, r = … }
  local function pick(p, dir)   -- 这一发是哪辆车、哪根管子打的（炮口位置和方向对得上的）；返回 视图、"g" / "r"、炮口在那根管子坐标里的位置
    local bv, bf, bl, bs = nil, nil, nil, 3.6
    for _, v in pairs(G.views or {}) do
      if v.kind == "veh" and v.def and v.gF and v.hullF and not v.wrecked and (v.hullF.Position - p).Magnitude < v.def.L + 8 then
        for i = 1, 2 do
          local F
          if i == 1 then F = v.gF else F = v.rgF end
          if F then
            local l = F:PointToObjectSpace(p)
            local s = math.abs(l.Y) + math.abs(l.X) * ((i == 1) and 0.35 or 1) + math.max(0, l.Z) + 8 * (1 - F.LookVector:Dot(dir))
            if s < bs then bv, bf, bl, bs = v, (i == 1) and "g" or "r", l, s end
          end
        end
      end
    end
    return bv, bf, bl
  end

  ---------------------------------------------------------------- 弹壳
  --   一池 48 个小圆柱（钢 / 黄铜色），抛出去 → 落地弹一下 → 躺几秒 → 收回；离镜头近才抛（机炮 100 格、机枪 60 格、药筒底 160 格）
  local CASE_N = 48
  local CK = {
    ac = { size = V(0.66, 0.18, 0.18), col = RGB(178, 146, 86), vol = 0.9 },
    mg = { size = V(0.34, 0.09, 0.09), col = RGB(186, 152, 88), vol = 0.5 },
    stub = { size = V(0.4, 0.36, 0.36), col = RGB(126, 112, 84), vol = 1.4 },
  }
  local cases, caseFree, caseMade = {}, {}, 0
  local caseTok, caseTokT, tinkT = 24, 0, 0
  local gp = RaycastParams.new()
  gp.FilterType = Enum.RaycastFilterType.Exclude
  local function groundY(p)
    local ex = { FXF }
    if G.viewFolder then ex[#ex + 1] = G.viewFolder end
    local E = workspace:FindFirstChild("Ents")
    if E then ex[#ex + 1] = E end
    gp.FilterDescendantsInstances = ex
    local r = workspace:Raycast(p + V(0, 1, 0), V(0, -26, 0), gp)
    local y = r and r.Position.Y or Map.height(p.X, p.Z)
    if r and G.skinLift and r.Instance:IsA("Terrain") then y = G.skinLift(r.Position).Y end
    return y
  end
  local function spawnCase(kind, p, vel, face)
    local t = os.clock()
    caseTok = math.min(24, caseTok + (t - caseTokT) * 34)
    caseTokT = t
    if caseTok < 1 then return end
    local C = CK[kind]
    local q = table.remove(caseFree)
    if not q then
      if caseMade >= CASE_N then
        q = table.remove(cases, 1)   -- 最早抛的那一颗
      else
        q = Instance.new("Part")
        q.Name = "Case"
        q.Shape = Enum.PartType.Cylinder
        q.Material = Enum.Material.Metal
        q.Anchored, q.CanCollide, q.CanQuery, q.CanTouch, q.CastShadow = true, false, false, false, false
        q.Parent = VL.folder
        caseMade += 1
        q = { p = q }
      end
    end
    if not q then return end
    caseTok -= 1
    if q.kind ~= kind then
      q.kind = kind
      q.p.Size, q.p.Color = C.size, C.col
    end
    q.pos, q.vel, q.t0, q.hop = p, vel, t, 0
    q.rot = CFrame.lookAt(V(), face or vel) * CFrame.Angles(0, math.pi / 2, 0)
    q.ax = V(rnd() - 0.5, rnd() - 0.5, rnd() - 0.5).Unit
    q.w = 9 + rnd() * 16
    q.gy = groundY(p + V(vel.X, 0, vel.Z) * 0.55) + C.size.Y * 0.5
    q.rest = nil
    cases[#cases + 1] = q
    if kind == "stub" then stat.stub += 1 else stat.case += 1 end
  end
  local mvP, mvC = {}, {}
  local function stepCases(dt, t)
    local n = 0
    for i = #cases, 1, -1 do
      local q = cases[i]
      local age = t - q.t0
      if age > 6 then
        q.p.CFrame = HIDE
        table.remove(cases, i)
        caseFree[#caseFree + 1] = q
      elseif not q.rest then
        local vel = q.vel - V(0, GRAV * dt, 0)
        local pos = q.pos + vel * dt
        if pos.Y <= q.gy and vel.Y < 0 then
          pos = V(pos.X, q.gy, pos.Z)
          q.hop += 1
          if q.hop == 1 and t - tinkT > 0.07 then   -- 第一下落地：叮
            tinkT = t
            local c = workspace.CurrentCamera
            if c and (c.CFrame.Position - pos).Magnitude < 46 and G.sfx then G.sfx("brass", pos, { vol = CK[q.kind].vol, rmin = 6, rmax = 60 }) end
          end
          if q.hop >= 3 or vel.Y > -4 then
            q.rest = true
            q.rot = CFrame.Angles(0, rnd() * 6.28, 0)   -- 躺平
          else
            vel = V(vel.X * 0.5, -vel.Y * 0.34, vel.Z * 0.5)
            q.w *= 0.6
          end
        end
        q.pos, q.vel = pos, vel
        if not q.rest then q.rot = CFrame.fromAxisAngle(q.ax, q.w * dt) * q.rot end
        n += 1
        mvP[n], mvC[n] = q.p, q.rot + pos
      end
    end
    return n
  end
  -- 一发小口径的（Fx.lua mgMuzzle / acMuzzle，自己打的、别人打的都走那里）：记热度、抛壳
  local lastCase = {}
  function G.onSmallMuzzle(kind, p, dir)
    local cam = workspace.CurrentCamera
    if not cam or typeof(p) ~= "Vector3" or typeof(dir) ~= "Vector3" or dir.Magnitude < 0.01 then return end
    local dd = (cam.CFrame.Position - p).Magnitude
    if dd > 420 then return end
    dir = dir.Unit
    local v, f, loc = pick(p, dir)
    if not v then return end
    local t = os.clock()
    local H = heat[v]
    if not H then
      H = {}
      heat[v] = H
    end
    local h = H[f]
    if not h then
      h = { n = 0, t = t }
      H[f] = h
    end
    local ac = kind == "a"
    h.n = h.n * math.exp(-(t - h.t) / 2.6) + (ac and 1 or 0.42)
    h.t, h.loc, h.kind = t, loc, ac and "ac" or "mg"
    -- 弹壳：并列机枪在炮塔里、弹壳也落在车里，不抛
    if dd > (ac and 100 or 60) or (not ac and f == "g") or NOCASE[v.def.id or ""] or NOCASE[v.def.like or ""] then return end
    if t - (lastCase[v] or 0) < 0.045 then return end
    lastCase[v] = t
    local F = (f == "r") and v.rgF or v.gF
    local sd = (loc.X < -1) and -1 or 1   -- 双管分在炮塔两边的（猎豹）：往外那一侧抛
    local at, vl
    if ac then
      at = F * V(loc.X + 0.55 * sd, loc.Y + 0.1, -0.7)
      vl = F.RightVector * sd * (9 + rnd() * 4) + UP * (3 + rnd() * 2.5) + F.LookVector * (rnd() * 3)
    else
      at = F * V(0.28, 0.05, -0.2)
      vl = F.RightVector * (10 + rnd() * 4) + F.UpVector * (4 + rnd() * 3) - F.LookVector * (rnd() * 2)
    end
    vl += v.hullF.LookVector * (v.speed or 0)
    spawnCase(ac and "ac" or "mg", at, vl, dir)
  end
  -- 主炮（Fx.lua vfire，e.f = tank / arty）
  function G.onBigGun(e, p, dir, tl)
    if tl > 2 then return end
    local v = e.id and G.viewById and G.viewById(e.id)
    if not (v and v.def and v.gF) or v.wrecked then return end
    local len = (v.def.gun and v.def.gun.len and v.def.gun.len > 0) and v.def.gun.len or 12
    local l = v.gF:PointToObjectSpace(p)
    local loc = (math.abs(l.X) < 2 and math.abs(l.Y) < 2 and l.Z < 0) and V(l.X, l.Y, l.Z) or V(0, 0, -len)
    barrelSmoke(v, "g", loc, "tank", (e.f == "arty") and 7 or 5.6, 15, 0.22)
    -- 炮口冲击波把车两侧的浮土震起来一圈
    if tl == 1 then
      local F = fx[v]
      if F and F.M == v.M and v.anchor and v.anchor.Parent and (v.dustD or DUST0).k >= 0.4 then
        paint(F, v.dustD or DUST0)
        for _, pe in ipairs(F.curt) do pcall(function() pe:Emit(2) end) end
      end
    end
    -- 半可燃药筒：一秒后把药筒底从炮塔后面抛出来
    if e.f == "tank" and (STUB[v.def.id or ""] or STUB[v.def.like or ""]) then
      local cam = workspace.CurrentCamera
      if cam and (cam.CFrame.Position - p).Magnitude < 160 then
        task.delay(1.05, function()
          if v.wrecked or not v.tF or v.toss then return end
          local ts = v.def.turret and v.def.turret.size
          local top, rear = (ts and ts.Y or 2.2), (ts and ts.Z or 7) * 0.4
          local T = v.tF
          spawnCase("stub", T * V(0.7, top, rear), -T.LookVector * (8 + rnd() * 3) + UP * (8 + rnd() * 3) + T.RightVector * (1 + rnd() * 2)
            + v.hullF.LookVector * (v.speed or 0), T.LookVector)
        end)
      end
    end
  end

  ---------------------------------------------------------------- 擦碰
  VL.def("vfBump", function(s, code)   -- 掉下来的灰、扬起来的土
    local P = G.groundPal and G.groundPal(code) or nil
    local c = P and P.dust or RGB(170, 164, 152)
    return { tex = TX.SMOKE, life = { 0.8, 1.8 }, spd = { 3 * s, 9 * s }, spread = 55, drag = 2, acc = V(0, -1, 0), wind = true, rot = 24,
      size = ns(0, 0.9 * s, 0.35, 2.6 * s, 1, 5 * s), tr = ns(0, 0.45, 0.4, 0.62, 1, 1), col = cs(c), prio = 2 }
  end)
  local SPARKY = { a = true, l = true, m = true, s = true, r = true, c = true }
  -- k 0～1 撞得多重、p 接触点、n 外法线、inst / mat 撞的是什么（撞车没有射线结果：code 直接给 "a"）
  function G.vehBumpFx(k, p, n, inst, mat, code)
    if typeof(p) ~= "Vector3" then return end
    local tl = VL.lod(p)
    if tl > 2 then return end
    stat.bump += 1
    n = (typeof(n) == "Vector3" and n.Magnitude > 0.1) and n.Unit or UP
    code = code or (inst and HitSurf.of(inst, mat)) or "c"
    local s = 0.8 + 0.9 * k
    if SPARKY[code] then
      VL.emit("Imp_spark2", 1, upCF(p, (n + UP * 0.4).Unit), 5 + 20 * k)
      VL.flash(p + n, RGB(255, 190, 110), 10 + 10 * k, 2 + 2 * k, 0.09)
    end
    if not HitSurf.METAL[code] then
      VL.emit("vfBump", s, upCF(p, (n + UP * 0.5).Unit), 3 + 8 * k, code)
    elseif k > 0.3 then
      VL.emit("Imp_smoke", 1, upCF(p, n), 2)
    end
  end
  -- 贴着墙蹭着走（Drive.lua 每帧给 st.wallT / wallP / wallN）
  local scrT = 0
  local function stepScrape(t)
    local st = G.drive
    if not st or not st.wallT or not st.wallP or t - st.wallT > 0.1 or math.abs(st.speed or 0) < 7 or t - scrT < 0.07 then return end
    scrT = t
    local code = st.wallI and HitSurf.of(st.wallI, st.wallM) or "c"
    local n = st.wallN or UP
    if SPARKY[code] then
      stat.scrape += 1
      local back = -(st.root and st.root.LookVector or V(0, 0, -1)) * ((st.speed or 0) >= 0 and 1 or -1)
      VL.emit("Imp_spark", 1, upCF(st.wallP + V(0, rnd() * 1.6 - 0.8, 0), (back + n * 0.5 + UP * 0.25).Unit), 2 + rnd(0, 3))
    end
    if rnd() < 0.3 then VL.emit("vfBump", 0.8, upCF(st.wallP, (n + UP * 0.4).Unit), 1, code) end
  end

  ---------------------------------------------------------------- 灭火剂
  VL.def("extJet", function(s)
    return { tex = TX.SMOKE, life = { 0.7, 1.7 }, spd = { 9 * s, 20 * s }, spread = 24, drag = 2.4, acc = V(0, 1.6, 0), wind = true, rot = 40, site = false,
      size = VL.nsE(0, 0.9 * s, 0.2, 0.3, 4 * s, 0.9, 1, 8.5 * s, 1.8), tr = ns(0, 0.12, 0.35, 0.42, 1, 1), col = cs(RGB(250, 252, 255), RGB(226, 230, 234)), prio = 2 }
  end)
  VL.def("extHang", function(s)
    return { tex = TX.SMOKE, life = { 2.4, 4 }, spd = { 1 * s, 3.5 * s }, spread = 80, drag = 1.2, acc = V(0, 0.8, 0), wind = true, rot = 10, wup = true, site = false,
      size = VL.nsE(0, 3 * s, 0.6, 0.35, 8 * s, 1.6, 1, 13 * s, 2.6), tr = ns(0, 0.4, 0.4, 0.62, 1, 1), col = cs(RGB(244, 246, 250), RGB(222, 226, 230)), prio = 2 }
  end)
  local EXT = {}
  G.fxExtra = G.fxExtra or {}
  G.fxExtra.ext = function(e)
    local v = e.id and G.viewById and G.viewById(e.id)
    if not (v and v.def and v.hullF) then return end
    local S = G.vehSpots and G.vehSpots(v.def) or { eng = V(0, v.def.hullH + 0.2, v.def.L * 0.3), hatch = {} }
    EXT[#EXT + 1] = { v = v, S = S, t0 = os.clock(), tJ = 0, tH = 0 }
    stat.ext += 1
    local own = G.drive ~= nil and G.drive.id ~= nil and G.drive.id == e.id
    if not own and G.sfx then G.sfx("extinguish", v.hullF * S.eng, { vol = 0.9, rmin = 16, rmax = 320 }) end   -- 自己的车 SfxMix 已经放过了
  end
  local function stepExt(t)
    for i = #EXT, 1, -1 do
      local x = EXT[i]
      local a = t - x.t0
      local v = x.v
      if a > 3 or not v.hullF or v.wrecked then
        table.remove(EXT, i)
      else
        local eng = v.hullF * x.S.eng
        local tl = VL.lod(eng)
        if tl <= 2 then
          if a < 1.5 and t - x.tJ > 0.06 then
            x.tJ = t
            local q = (tl == 1) and 3 or 1
            VL.emit("extJet", 1, upCF(eng + V(rnd() * 2 - 1, 0, rnd() * 2 - 1), (v.hullF.UpVector + V(rnd() - 0.5, 0, rnd() - 0.5) * 1.1).Unit), q)
            local h = x.S.hatch and x.S.hatch[1 + math.floor(t * 17) % math.max(1, #x.S.hatch)]
            if h and v.tF and a > 0.15 then
              VL.emit("extJet", 0.6, upCF(((v.def.turret and v.tF) or v.hullF) * h, (UP + V(rnd() - 0.5, 0, rnd() - 0.5) * 0.7).Unit), 1)
            end
          end
          if a > 0.3 and t - x.tH > 0.2 then
            x.tH = t
            VL.emit("extHang", 1, CF(eng + V(rnd() * 5 - 2.5, 0.5, rnd() * 5 - 2.5)), 1)
          end
        end
      end
    end
  end

  ---------------------------------------------------------------- 每帧
  local acc = 0
  G.frameConn("vehfx", function(dt)
    local t = os.clock()
    acc += dt
    if acc >= 0.1 then
      local dtS = acc
      acc = 0
      for _, v in pairs(G.views or {}) do
        if v.kind == "veh" and v.def and v.M and v.hullF then slow(v, dtS) end
      end
      -- 停火了的机炮、机枪：枪口冒一缕
      for v, H in pairs(heat) do
        if v.wrecked or not v.gF or (v.model and not v.model.Parent) then heat[v] = nil lastCase[v] = nil
        else
          for f, h in pairs(H) do
            local since = t - h.t
            if h.loc and since > 0.24 and h.n > 2.4 then
              barrelSmoke(v, f, h.loc, h.kind, math.clamp(h.n * 0.4, 1.4, (h.kind == "ac") and 4.5 or 3.2), (h.kind == "ac") and 16 or 14, 0)
              h.n = 0
            elseif since > 12 then H[f] = nil end
          end
          if next(H) == nil then heat[v] = nil lastCase[v] = nil end
        end
      end
      -- 炮口的烟：越冒越少
      for i = #barrels, 1, -1 do
        local b = barrels[i]
        local u = (t - b.t0) / b.dur
        local v = b.v
        local own = G.drive ~= nil and G.drive.id ~= nil and G.drive.id == v.id
        if u >= 1 or v.wrecked or not bFrame(b) then
          setRate(b.pe, 0)
          if u >= 1 and t - b.t0 > b.dur + 3 or v.wrecked or not bFrame(b) then
            b.on = false
            b.h.CFrame = HIDE
            table.remove(barrels, i)
          end
        elseif u < 0 or (own and G.drive.sight == true) then setRate(b.pe, 0)   -- 开着镜：不在镜子前面冒
        else setRate(b.pe, b.r0 * (1 - u) ^ 1.25 * VL.perfK() * (own and 0.6 or 1)) end   -- 自己的炮：淡一点，不挡瞄准
      end
    end
    local n = stepCases(dt, t)
    for _, b in ipairs(barrels) do
      local F = bFrame(b)
      if F then
        n += 1
        mvP[n], mvC[n] = b.h, CF(F * b.loc)
      end
    end
    for j = #mvP, n + 1, -1 do mvP[j], mvC[j] = nil, nil end
    if n > 0 then
      local ok = pcall(function() workspace:BulkMoveTo(mvP, mvC, Enum.BulkMoveMode.FireCFrameChanged) end)
      if not ok then for j = 1, n do mvP[j].CFrame = mvC[j] end end
    end
    stepScrape(t)
    if #EXT > 0 then stepExt(t) end
  end)
end

return VehFx

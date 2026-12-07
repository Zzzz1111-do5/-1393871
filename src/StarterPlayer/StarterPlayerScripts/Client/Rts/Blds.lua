--!optimize 2
-- 建国（客户端）——建筑的样子：每种建筑自己拼一套微缩模型（两个阵营配色不同：北约浅灰水泥 + 橄榄色饰条，华约米黄水泥 + 绿顶红饰条），
--   城里的民房（独栋、公寓、商铺、写字楼、塔楼）按地图给的大小和层数拼；夜里窗户随机亮灯、路灯和基地的探照灯亮；
--   刚摆下从地里升起来（扬一圈土）；打坏了冒烟、着火；被拆了塌下去、炸几下、留一堆瓦砾；
--   会动的：雷达天线转、油井磕头机点头、发电厂冒蒸汽、精炼厂火炬烧着、防御塔的炮塔跟着目标转
local Blds = {}

function Blds.init(C)
  local D, RM = C.D, C.RM
  local V, CF, RGB = Vector3.new, CFrame.new, Color3.fromRGB
  local MAT = Enum.Material
  local floor, max, min, sin, cos, pi, abs = math.floor, math.max, math.min, math.sin, math.cos, math.pi, math.abs
  local CYL, BALL, WEDGE = Enum.PartType.Cylinder, Enum.PartType.Ball, "wedge"
  local CELL = D.CELL
  local hash2 = RM.hash2
  local UPRIGHT = CFrame.Angles(0, 0, pi / 2)
  local ALONG_Z = CFrame.Angles(0, pi / 2, 0)

  local folder = Instance.new("Folder")
  folder.Name = "RtsBuildings"
  folder.Parent = workspace
  local views = C.blds

  local PAL = {
    west = { wall = RGB(198, 194, 184), wall2 = RGB(168, 164, 154), roof = RGB(80, 84, 88), metal = RGB(128, 132, 134), trim = RGB(98, 108, 86),
      accent = RGB(196, 164, 92), glass = RGB(52, 64, 70), slab = RGB(150, 148, 142), door = RGB(66, 70, 72), dark = RGB(58, 60, 62) },
    east = { wall = RGB(190, 178, 156), wall2 = RGB(160, 148, 128), roof = RGB(86, 100, 72), metal = RGB(118, 118, 110), trim = RGB(146, 66, 52),
      accent = RGB(206, 174, 84), glass = RGB(60, 66, 62), slab = RGB(146, 140, 128), door = RGB(78, 70, 60), dark = RGB(60, 58, 54) },
  }
  local CIV = { RGB(222, 210, 186), RGB(200, 172, 140), RGB(184, 112, 88), RGB(214, 204, 190), RGB(168, 176, 160), RGB(196, 188, 170), RGB(150, 120, 96) }
  local ROOFS = { RGB(126, 70, 56), RGB(96, 90, 86), RGB(142, 92, 68), RGB(84, 88, 80) }
  local WIN_ON = { RGB(255, 214, 150), RGB(255, 226, 176), RGB(255, 200, 130) }

  ---------------------------------------------------------------- 拼零件的小工具

  local function newB(origin)
    local m = Instance.new("Model")
    return { model = m, parts = {}, wins = {}, lights = {}, tur = {}, spin = {}, o = origin, top = 6, smokeAt = V(0, 6, 0) }
  end
  -- 加一块：off 是相对建筑中心（地面）的位置
  local function P(B, size, off, color, mat, shape, grp)
    local p
    if shape == WEDGE then p = Instance.new("WedgePart") else p = Instance.new("Part") if shape then p.Shape = shape end end
    p.Size, p.Color = size, color
    p.Material = mat or MAT.SmoothPlastic
    p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
    p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
    p.CastShadow = max(size.X, size.Y, size.Z) > 0.8
    p.CFrame = B.o * off
    p.Parent = B.model
    local e = { p = p, off = off, grp = grp }
    B.parts[#B.parts + 1] = e
    if grp == "tur" then B.tur[#B.tur + 1] = e end
    if grp == "spin" then B.spin[#B.spin + 1] = e end
    return p, e
  end
  -- 窗：白天深色玻璃，夜里一部分亮成暖黄
  local function W(B, size, off)
    local p = P(B, size, off, B.pal and B.pal.glass or RGB(52, 64, 70), MAT.Glass)
    p.CastShadow = false
    B.wins[#B.wins + 1] = p
    return p
  end
  local function light(B, off, range, bright)
    local p = P(B, V(0.3, 0.3, 0.3), off, RGB(240, 230, 210), MAT.SmoothPlastic)
    p.CastShadow = false
    local l = Instance.new("PointLight")
    l.Range, l.Brightness, l.Color, l.Shadows = range or 12, 0, RGB(255, 210, 150), false
    l.Parent = p
    B.lights[#B.lights + 1] = { light = l, bright = bright or 1.4, part = p }
    return p
  end
  local function slab(B, Wd, Dd, col)
    P(B, V(Wd - 0.6, 4, Dd - 0.6), CF(0, -1.7, 0), col or B.pal.slab, MAT.Concrete)
  end
  -- 一排窗（一层一条）：在 face 那一面（"f" 前 +Z、"b" 后、"l" 左 −X、"r" 右）
  local function winRow(B, w, h, y, cx, cz, face, len)
    if face == "f" then W(B, V(len, h, 0.2), CF(cx, y, cz + 0.05))
    elseif face == "b" then W(B, V(len, h, 0.2), CF(cx, y, cz - 0.05))
    elseif face == "l" then W(B, V(0.2, h, len), CF(cx - 0.05, y, cz))
    else W(B, V(0.2, h, len), CF(cx + 0.05, y, cz)) end
  end
  -- 坡屋顶（两块楔块）
  local function gable(B, w, d, h, y, col, cx, cz)
    cx, cz = cx or 0, cz or 0
    -- 楔块高的那一边在 +Z：北边那半不转（高边朝屋脊），南边那半转半圈
    P(B, V(w, h, d / 2), CF(cx, y + h / 2, cz - d / 4), col, MAT.Slate, WEDGE)
    P(B, V(w, h, d / 2), CF(cx, y + h / 2, cz + d / 4) * CFrame.Angles(0, pi, 0), col, MAT.Slate, WEDGE)
  end
  local function flag(B, off, col)
    P(B, V(0.16, 7, 0.16), off * CF(0, 3.5, 0), RGB(200, 200, 196), MAT.Metal, nil)
    local f = P(B, V(2.2, 1.3, 0.08), off * CF(1.15, 6.3, 0), col, MAT.Fabric)
    f.CastShadow = false
    B.flag = f
    return f
  end

  ---------------------------------------------------------------- 各种建筑

  local BUILD = {}
  BUILD.hq = function(B, w, d)
    local p = B.pal
    slab(B, w, d)
    P(B, V(22, 7, 17), CF(0, 3.5, -2.5), p.wall, MAT.Concrete)
    P(B, V(22.4, 0.5, 17.4), CF(0, 7.25, -2.5), p.roof, MAT.Concrete)
    P(B, V(13, 4.6, 11), CF(-2, 9.8, -4), p.wall2, MAT.Concrete)
    P(B, V(13.4, 0.5, 11.4), CF(-2, 12.35, -4), p.roof, MAT.Concrete)
    P(B, V(22.6, 0.7, 0.3), CF(0, 6.6, 6.05), p.trim, MAT.SmoothPlastic)
    for _, y in ipairs({ 2.3, 4.9 }) do
      winRow(B, 0, 1.2, y, -4, 6.0, "f", 12)
      winRow(B, 0, 1.2, y, 7.5, 6.0, "f", 5)
      winRow(B, 0, 1.2, y, -11.05, -2.5, "l", 14)
      winRow(B, 0, 1.2, y, 11.05, -2.5, "r", 14)
    end
    winRow(B, 0, 1.1, 9.8, -2, 1.55, "f", 10)
    -- 门廊：四根柱子、雨棚、门
    for _, x in ipairs({ 1.2, 3.4, 5.6, 7.8 }) do P(B, V(0.5, 4, 0.5), CF(x - 3.5, 2, 8.2), p.wall2, MAT.Concrete, CYL) end
    P(B, V(8, 0.4, 3), CF(1, 4.2, 7.3), p.roof, MAT.Concrete)
    P(B, V(2.6, 3, 0.2), CF(1, 1.5, 6.1), p.door, MAT.Glass)
    -- 天线塔、两个卫星锅
    P(B, V(0.35, 11, 0.35), CF(2.5, 18, -6), p.metal, MAT.Metal, CYL)
    for k = 0, 3 do P(B, V(2.4 - k * 0.4, 0.15, 0.15), CF(2.5, 14 + k * 2, -6), p.metal, MAT.Metal) end
    P(B, V(0.6, 2.6, 2.6), CF(-6, 13.6, -1.5) * CFrame.Angles(0, 0.5, 0.5), RGB(214, 214, 210), MAT.SmoothPlastic, CYL)
    P(B, V(0.5, 2, 2), CF(-6.5, 13.4, -7) * CFrame.Angles(0, -0.4, 0.6), RGB(214, 214, 210), MAT.SmoothPlastic, CYL)
    -- 旗、停着的两辆吉普
    flag(B, CF(-12, 0, 11.5), B.ncol)
    for _, x in ipairs({ 8, 11 }) do
      P(B, V(1.4, 0.9, 2.6), CF(x, 0.75, 11), p.trim, MAT.Metal)
      P(B, V(1.3, 0.5, 1.2), CF(x, 1.4, 11.3), p.trim:Lerp(RGB(0, 0, 0), 0.2), MAT.Metal)
    end
    light(B, CF(-10, 7.8, 6.2), 16, 1.6)
    light(B, CF(10, 7.8, 6.2), 16, 1.6)
    B.top, B.smokeAt = 12.5, V(-2, 12.8, -4)
  end
  BUILD.power = function(B, w, d)
    local p = B.pal
    slab(B, w, d)
    P(B, V(9, 5, 12), CF(-2.5, 2.5, 0), p.wall, MAT.Concrete)
    P(B, V(9.4, 0.5, 12.4), CF(-2.5, 5.2, 0), p.roof, MAT.CorrodedMetal)
    winRow(B, 0, 1, 3.4, -2.5, 6.05, "f", 6)
    winRow(B, 0, 1, 3.4, -7.05, 0, "l", 9)
    -- 两根冷却塔（粗、上面收一点）
    for _, z in ipairs({ -3.2, 3.2 }) do
      P(B, V(9, 3.6, 3.6), CF(4.4, 4.5, z) * UPRIGHT, p.wall2, MAT.Concrete, CYL)
      P(B, V(1.2, 3.2, 3.2), CF(4.4, 9.6, z) * UPRIGHT, p.wall, MAT.Concrete, CYL)
      P(B, V(0.6, 3.25, 3.25), CF(4.4, 8.6, z) * UPRIGHT, p.trim, MAT.SmoothPlastic, CYL)
      local top = P(B, V(0.2, 2.6, 2.6), CF(4.4, 10.25, z) * UPRIGHT, RGB(40, 40, 40), MAT.SmoothPlastic, CYL)
      local pe = Instance.new("ParticleEmitter")
      pe.Texture = "rbxasset://textures/particles/smoke_main.dds"
      pe.Rate = 3
      pe.Lifetime = NumberRange.new(3, 5)
      pe.Speed = NumberRange.new(2, 3)
      pe.SpreadAngle = Vector2.new(12, 12)
      pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.5), NumberSequenceKeypoint.new(1, 6) })
      pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.55), NumberSequenceKeypoint.new(1, 1) })
      pe.Color = ColorSequence.new(RGB(236, 236, 232))
      pe.EmissionDirection = Enum.NormalId.Right
      pe.Parent = top
    end
    -- 变压器、绝缘子
    for k = 0, 2 do
      P(B, V(1.6, 1.6, 1.4), CF(-5.5 + k * 2.4, 0.8, 7.2), p.metal, MAT.Metal)
      P(B, V(0.2, 1.1, 0.2), CF(-5.5 + k * 2.4, 2.1, 7.2), RGB(150, 90, 70), MAT.SmoothPlastic, CYL)
    end
    P(B, V(0.25, 6, 0.25), CF(7, 3, 7), p.metal, MAT.Metal)
    P(B, V(3, 0.2, 0.2), CF(7, 5.8, 7), p.metal, MAT.Metal)
    light(B, CF(0, 5.8, 6.4), 10, 1.2)
    B.top, B.smokeAt = 5.5, V(-2.5, 5.6, 0)
  end
  BUILD.refinery = function(B, w, d)
    local p = B.pal
    slab(B, w, d)
    P(B, V(10, 5, 8), CF(-5.5, 2.5, -5.5), p.wall, MAT.Concrete)
    P(B, V(10.4, 0.4, 8.4), CF(-5.5, 5.2, -5.5), p.roof, MAT.CorrodedMetal)
    winRow(B, 0, 1, 3.2, -5.5, -1.45, "f", 7)
    -- 储罐（三个，顶上鼓一点）
    for k, z in ipairs({ -7, -1, 5 }) do
      P(B, V(4.4, 5.2, 5.2), CF(7, 2.2, z) * UPRIGHT, RGB(214, 212, 206), MAT.Metal, CYL)
      P(B, V(5.2, 1.4, 5.2), CF(7, 4.4, z), RGB(214, 212, 206), MAT.Metal, BALL)
      P(B, V(0.6, 5.25, 5.25), CF(7, 2.6 + (k % 2) * 0.6, z) * UPRIGHT, p.trim, MAT.SmoothPlastic, CYL)
    end
    -- 分馏塔、火炬
    P(B, V(13, 1.8, 1.8), CF(-1, 6.5, -6) * UPRIGHT, p.metal, MAT.Metal, CYL)
    for k = 0, 3 do P(B, V(0.2, 2.1, 2.1), CF(-1, 2 + k * 3, -6) * UPRIGHT, p.dark, MAT.Metal, CYL) end
    P(B, V(15, 0.5, 0.5), CF(-9.5, 7.5, -10) * UPRIGHT, p.metal, MAT.Metal, CYL)
    local fl = P(B, V(0.9, 1.6, 0.9), CF(-9.5, 15.6, -10), RGB(255, 150, 60), MAT.Neon, BALL)
    fl.CastShadow = false
    local fire = Instance.new("Fire")
    fire.Size, fire.Heat = 2.2, 6
    fire.Parent = fl
    local fll = Instance.new("PointLight")
    fll.Range, fll.Brightness, fll.Color = 14, 1.2, RGB(255, 160, 80)
    fll.Parent = fl
    -- 管廊
    P(B, V(14, 0.4, 0.4), CF(1, 4.2, -2.8), p.dark, MAT.Metal)
    P(B, V(14, 0.4, 0.4), CF(1, 4.8, -2.4), p.dark, MAT.Metal)
    P(B, V(0.3, 4.6, 0.3), CF(-5, 2.3, -2.6), p.dark, MAT.Metal)
    P(B, V(0.3, 4.6, 0.3), CF(5, 2.3, -2.6), p.dark, MAT.Metal)
    -- 卸货口：漏斗、传送带、黄黑条
    P(B, V(6, 2, 3), CF(-2, 1, 9.5), p.wall2, MAT.Concrete)
    P(B, V(5, 1.6, 2.6), CF(-2, 2.6, 9.6) * CFrame.Angles(0, pi, 0), p.dark, MAT.Metal, WEDGE)
    P(B, V(1.2, 0.4, 9), CF(-2, 2.4, 4.5) * CFrame.Angles(math.rad(12), 0, 0), RGB(40, 40, 42), MAT.Fabric)
    for k = -2, 2 do P(B, V(0.8, 0.12, 0.5), CF(-2 + k * 1.1, 0.35, 11.4), (k % 2 == 0) and p.accent or RGB(30, 30, 30), MAT.SmoothPlastic) end
    light(B, CF(-2, 4.2, 11), 12, 1.4)
    B.top, B.smokeAt = 5.4, V(-5.5, 5.6, -5.5)
  end
  BUILD.barracks = function(B, w, d)
    local p = B.pal
    slab(B, w, d)
    P(B, V(20, 4, 9), CF(0, 2, -2.2), p.wall, MAT.Brick)
    gable(B, 20.6, 9.8, 2.6, 4, p.roof, 0, -2.2)
    P(B, V(2.2, 2.8, 0.2), CF(0, 1.4, 2.35), p.door, MAT.Wood)
    for _, x in ipairs({ -7, -4, 4, 7 }) do W(B, V(1.6, 1.2, 0.2), CF(x, 2.4, 2.3)) end
    for _, x in ipairs({ -7, -3.5, 0, 3.5, 7 }) do W(B, V(1.6, 1.2, 0.2), CF(x, 2.4, -6.75)) end
    -- 沙袋、旗、操场的单杠
    for k = 0, 5 do P(B, V(1.6, 0.7, 0.8), CF(-9 + k * 1.7, 0.35 + (k % 2) * 0.05, 6.2), RGB(170, 152, 110), MAT.Fabric) end
    for k = 0, 3 do P(B, V(1.6, 0.7, 0.8), CF(5 + k * 1.7, 0.35, 6.2), RGB(170, 152, 110), MAT.Fabric) end
    flag(B, CF(9, 0, 3.5), B.ncol)
    P(B, V(0.2, 2.2, 0.2), CF(-3, 1.1, 4.6), p.metal, MAT.Metal)
    P(B, V(0.2, 2.2, 0.2), CF(-1, 1.1, 4.6), p.metal, MAT.Metal)
    P(B, V(2.2, 0.15, 0.15), CF(-2, 2.1, 4.6), p.metal, MAT.Metal)
    light(B, CF(0, 3.8, 2.6), 10, 1.2)
    B.top, B.smokeAt = 6.6, V(0, 6.4, -2.2)
  end
  BUILD.housing = function(B, w, d, seed)
    local p = B.pal
    slab(B, w, d)
    local floors = 4 + floor(hash2(seed, 1, 51) * 2)
    local fh = 2.5
    local H = floors * fh
    local col = p.wall:Lerp(CIV[(seed % #CIV) + 1], 0.45)
    P(B, V(12, H, 10), CF(0, H / 2, -0.5), col, MAT.Concrete)
    P(B, V(12.4, 0.4, 10.4), CF(0, H + 0.2, -0.5), p.roof, MAT.Concrete)
    for f = 0, floors - 1 do
      local y = f * fh + 1.4
      winRow(B, 0, 1.1, y, 0, 4.5, "f", 10.4)
      winRow(B, 0, 1.1, y, 0, -5.5, "b", 10.4)
      winRow(B, 0, 1.1, y, -6, -0.5, "l", 8)
      winRow(B, 0, 1.1, y, 6, -0.5, "r", 8)
      if f > 0 then
        -- 阳台
        P(B, V(3.2, 0.2, 1.1), CF(-3.3, f * fh + 0.1, 5.05), col:Lerp(RGB(255, 255, 255), 0.25), MAT.Concrete)
        P(B, V(3.2, 0.2, 1.1), CF(3.3, f * fh + 0.1, 5.05), col:Lerp(RGB(255, 255, 255), 0.25), MAT.Concrete)
        P(B, V(3.2, 0.7, 0.1), CF(-3.3, f * fh + 0.55, 5.6), RGB(90, 92, 94), MAT.Metal)
        P(B, V(3.2, 0.7, 0.1), CF(3.3, f * fh + 0.55, 5.6), RGB(90, 92, 94), MAT.Metal)
      end
    end
    -- 楼顶：水箱、空调外机、天线
    P(B, V(1.6, 2, 2), CF(3, H + 1.2, -2) * UPRIGHT, RGB(170, 168, 160), MAT.Metal, CYL)
    for k = 0, 2 do P(B, V(0.9, 0.6, 0.7), CF(-4 + k * 1.2, H + 0.7, 1.5), RGB(200, 200, 196), MAT.Metal) end
    P(B, V(0.12, 2.4, 0.12), CF(-3, H + 1.4, -3), RGB(80, 80, 80), MAT.Metal)
    P(B, V(2.2, 2.4, 0.2), CF(0, 1.2, 4.55), p.door, MAT.Glass)
    light(B, CF(0, 2.8, 5.2), 9, 1)
    B.top, B.smokeAt, B.lit = H, V(0, H + 0.4, -0.5), 0.6
  end
  BUILD.factory = function(B, w, d)
    local p = B.pal
    slab(B, w, d)
    P(B, V(24, 7, 16), CF(-2, 3.5, -3), p.wall, MAT.Concrete)
    -- 锯齿屋顶
    for k = 0, 3 do
      P(B, V(24, 2.2, 4), CF(-2, 8.1, -9 + k * 4), p.roof, MAT.CorrodedMetal, WEDGE)
      W(B, V(24, 2.0, 0.15), CF(-2, 8.1, -11 + k * 4 + 0.05))
    end
    -- 大门（黄黑框）
    P(B, V(9, 6, 0.3), CF(-2, 3, 5.1), RGB(70, 72, 70), MAT.DiamondPlate)
    P(B, V(10, 0.6, 0.4), CF(-2, 6.3, 5.15), p.accent, MAT.SmoothPlastic)
    P(B, V(0.5, 6.2, 0.4), CF(-7, 3.1, 5.15), p.accent, MAT.SmoothPlastic)
    P(B, V(0.5, 6.2, 0.4), CF(3, 3.1, 5.15), p.accent, MAT.SmoothPlastic)
    winRow(B, 0, 1.4, 4.5, -14.05, -3, "l", 12)
    -- 侧边办公楼
    P(B, V(5, 5, 6), CF(12.5, 2.5, 6), p.wall2, MAT.Concrete)
    P(B, V(5.4, 0.4, 6.4), CF(12.5, 5.2, 6), p.roof, MAT.Concrete)
    winRow(B, 0, 1, 3.3, 12.5, 9.05, "f", 4)
    -- 烟囱、门前的龙门吊
    P(B, V(12, 1.4, 1.4), CF(8, 6, -9) * UPRIGHT, p.wall2, MAT.Brick, CYL)
    for _, x in ipairs({ -10, 6 }) do P(B, V(0.5, 7, 0.5), CF(x, 3.5, 10.5), p.accent, MAT.Metal) end
    P(B, V(17, 0.7, 0.7), CF(-2, 7, 10.5), p.accent, MAT.Metal)
    P(B, V(1.6, 0.8, 1.4), CF(-4, 6.3, 10.5), RGB(60, 60, 60), MAT.Metal)
    light(B, CF(-2, 7.2, 6), 18, 1.6)
    B.top, B.smokeAt = 9.2, V(-2, 9.6, -3)
  end
  BUILD.radar = function(B, w, d)
    local p = B.pal
    slab(B, w, d)
    P(B, V(6, 3, 6), CF(-3.5, 1.5, 3), p.wall, MAT.Concrete)
    P(B, V(6.4, 0.3, 6.4), CF(-3.5, 3.1, 3), p.roof, MAT.Concrete)
    winRow(B, 0, 0.9, 2, -3.5, 6.05, "f", 4.5)
    -- 铁架塔（四根腿 + 横撑）
    for _, sx in ipairs({ -1, 1 }) do
      for _, sz in ipairs({ -1, 1 }) do P(B, V(0.25, 9, 0.25), CF(2.5 + sx * 1.2, 4.5, -2 + sz * 1.2), p.metal, MAT.Metal) end
    end
    for k = 1, 3 do P(B, V(2.8, 0.15, 2.8), CF(2.5, k * 2.6, -2), p.metal, MAT.Metal) end
    -- 转的天线（宽的弧面 + 馈源）
    local hub = CF(2.5, 9.6, -2)
    B.spinPiv = hub
    P(B, V(0.6, 0.6, 0.6), hub, p.dark, MAT.Metal, CYL, "spin")
    P(B, V(6.2, 2.4, 0.3), hub * CF(0, 0.8, 0.6) * CFrame.Angles(math.rad(-15), 0, 0), RGB(212, 212, 208), MAT.Metal, nil, "spin")
    P(B, V(0.2, 0.2, 2), hub * CF(0, 0.8, -0.6), p.dark, MAT.Metal, nil, "spin")
    light(B, CF(2.5, 9.2, -2), 8, 0.8)
    B.top, B.smokeAt = 4, V(-3.5, 3.4, 3)
  end
  BUILD.helipad = function(B, w, d)
    local p = B.pal
    P(B, V(w - 1, 1.2, d - 1), CF(0, -0.2, 0), p.slab, MAT.Concrete)
    -- H 和圈
    P(B, V(0.6, 0.06, 5), CF(-1.6, 0.42, 0), RGB(236, 236, 230), MAT.SmoothPlastic)
    P(B, V(0.6, 0.06, 5), CF(1.6, 0.42, 0), RGB(236, 236, 230), MAT.SmoothPlastic)
    P(B, V(3.2, 0.06, 0.6), CF(0, 0.42, 0), RGB(236, 236, 230), MAT.SmoothPlastic)
    for k = 0, 11 do
      local a = k / 12 * 2 * pi
      P(B, V(0.4, 0.06, 1.9), CF(cos(a) * 5.2, 0.42, sin(a) * 5.2) * CFrame.Angles(0, -a, 0), p.accent, MAT.SmoothPlastic)
    end
    -- 边上的灯
    for k = 0, 7 do
      local a = k / 8 * 2 * pi
      local q = P(B, V(0.3, 0.3, 0.3), CF(cos(a) * 6.8, 0.55, sin(a) * 6.8), RGB(120, 200, 110), MAT.Neon)
      q.CastShadow = false
      B.wins[#B.wins + 1] = q
    end
    P(B, V(2.4, 1.8, 2), CF(6, 0.9, -6), p.wall, MAT.Concrete)
    P(B, V(0.12, 3, 0.12), CF(-6.5, 1.5, -6.5), p.metal, MAT.Metal)
    P(B, V(0.3, 0.3, 1.2), CF(-6.5, 2.9, -6), RGB(230, 120, 50), MAT.Fabric)
    B.top, B.smokeAt = 1.5, V(6, 2, -6)
  end
  BUILD.tech = function(B, w, d)
    local p = B.pal
    slab(B, w, d)
    P(B, V(16, 7, 14), CF(0, 3.5, -1), p.wall2, MAT.Concrete)
    -- 玻璃幕墙（前、两侧）
    W(B, V(14, 5.6, 0.2), CF(0, 3.6, 6.05))
    W(B, V(0.2, 5.6, 12), CF(-8.05, 3.6, -1))
    W(B, V(0.2, 5.6, 12), CF(8.05, 3.6, -1))
    for k = -3, 3 do P(B, V(0.2, 5.8, 0.3), CF(k * 2, 3.6, 6.15), p.metal, MAT.Metal) end
    P(B, V(16.4, 0.5, 14.4), CF(0, 7.25, -1), p.roof, MAT.Concrete)
    -- 穹顶
    P(B, V(8, 8, 8), CF(0, 7.5, -2), RGB(214, 214, 210), MAT.SmoothPlastic, BALL)
    P(B, V(0.5, 8.4, 8.4), CF(0, 7.6, -2) * UPRIGHT, p.trim, MAT.Metal, CYL)
    P(B, V(0.2, 3, 0.2), CF(0, 12.6, -2), p.metal, MAT.Metal)
    P(B, V(6, 0.4, 2.6), CF(0, 4.2, 7.6), p.roof, MAT.Concrete)
    light(B, CF(0, 4, 7.8), 12, 1.4)
    B.top, B.smokeAt = 11, V(4, 7.6, -5)
  end
  BUILD.airfield = function(B, w, d)
    local p = B.pal
    -- 跑道（南边）、停机坪（北边，四个停机位）
    P(B, V(w - 1, 1, 9), CF(0, -0.3, 6.5), RGB(62, 62, 64), MAT.Asphalt)
    P(B, V(w - 1, 1, 14), CF(0, -0.35, -5), p.slab, MAT.Concrete)
    for k = -9, 9 do P(B, V(1.6, 0.06, 0.3), CF(k * 2.5, 0.22, 6.5), RGB(232, 232, 226), MAT.SmoothPlastic) end
    for _, x in ipairs({ -22, 22 }) do
      for k = -3, 3 do P(B, V(1.4, 0.06, 0.4), CF(x, 0.22, 6.5 + k * 1.1), RGB(232, 232, 226), MAT.SmoothPlastic) end
    end
    for k = 1, 4 do
      local x = -w / 2 + (k - 0.5) * (w / 4)
      P(B, V(0.3, 0.06, 8), CF(x - 4.5, 0.2, -5), p.accent, MAT.SmoothPlastic)
      P(B, V(0.3, 0.06, 8), CF(x + 4.5, 0.2, -5), p.accent, MAT.SmoothPlastic)
    end
    -- 塔台
    P(B, V(3, 8, 3), CF(21, 4, -9.5), p.wall, MAT.Concrete)
    P(B, V(4.4, 2, 4.4), CF(21, 9, -9.5), p.dark, MAT.Metal)
    W(B, V(4.5, 1.4, 4.5), CF(21, 9.1, -9.5))
    P(B, V(4.8, 0.3, 4.8), CF(21, 10.15, -9.5), p.roof, MAT.Metal)
    -- 跑道边灯
    for k = -10, 10, 2 do
      for _, z in ipairs({ 2.3, 10.7 }) do
        local q = P(B, V(0.25, 0.25, 0.25), CF(k * 2.3, 0.3, z), RGB(236, 214, 150), MAT.Neon)
        q.CastShadow = false
        B.wins[#B.wins + 1] = q
      end
    end
    light(B, CF(21, 10.5, -9.5), 16, 1.2)
    B.top, B.smokeAt = 10, V(21, 10.4, -9.5)
  end
  BUILD.mg = function(B, w, d)
    local p = B.pal
    P(B, V(4.8, 1.8, 4.8), CF(0, 0.6, 0) * UPRIGHT, p.slab, MAT.Concrete, CYL)
    P(B, V(1.0, 0.4, 3.2), CF(0, 1.2, 2.1), RGB(30, 30, 30), MAT.SmoothPlastic)
    for k = 0, 9 do
      local a = k / 10 * 2 * pi
      P(B, V(1.6, 0.7, 0.8), CF(cos(a) * 3.3, 0.35, sin(a) * 3.3) * CFrame.Angles(0, -a + pi / 2, 0), RGB(170, 152, 110), MAT.Fabric)
    end
    B.turPiv = CF(0, 1.7, 0)
    P(B, V(0.5, 0.8, 0.5), CF(0, 1.9, 0), p.dark, MAT.Metal, nil, "tur")
    P(B, V(0.22, 0.26, 1.8), CF(0, 2.35, -0.7), RGB(30, 30, 32), MAT.Metal, nil, "tur")
    P(B, V(0.8, 0.5, 0.12), CF(0, 2.2, -0.2), p.trim, MAT.Metal, nil, "tur")
    B.top, B.smokeAt = 2.4, V(0, 2.4, 0)
  end
  BUILD.atgm = function(B, w, d)
    local p = B.pal
    P(B, V(4, 4.6, 4), CF(0, 2.0, 0), p.wall2, MAT.Concrete)
    P(B, V(4.4, 0.4, 4.4), CF(0, 4.5, 0), p.roof, MAT.Concrete)
    P(B, V(0.8, 0.2, 2.6), CF(0, 2.6, 2.05), RGB(30, 30, 30), MAT.SmoothPlastic)
    B.turPiv = CF(0, 4.7, 0)
    P(B, V(1.2, 0.6, 1.2), CF(0, 5.0, 0), p.dark, MAT.Metal, CYL, "tur")
    P(B, V(2.6, 0.6, 0.6), CF(-0.55, 5.6, -0.3) * ALONG_Z, p.trim, MAT.Metal, CYL, "tur")
    P(B, V(2.6, 0.6, 0.6), CF(0.55, 5.6, -0.3) * ALONG_Z, p.trim, MAT.Metal, CYL, "tur")
    P(B, V(0.5, 0.5, 0.6), CF(0, 6.1, 0.4), RGB(40, 44, 46), MAT.Glass, nil, "tur")
    B.top, B.smokeAt = 6, V(0, 5, 0)
  end
  BUILD.sam = function(B, w, d)
    local p = B.pal
    slab(B, w, d)
    for k = 0, 3 do
      local a = k / 4 * 2 * pi + pi / 4
      P(B, V(6, 1.4, 1.2), CF(cos(a) * 5.4, 0.7, sin(a) * 5.4) * CFrame.Angles(0, -a + pi / 2, 0), RGB(150, 136, 104), MAT.Ground)
    end
    B.turPiv = CF(0, 0.6, 0)
    P(B, V(0.8, 3.2, 3.2), CF(0, 0.8, 0) * UPRIGHT, p.dark, MAT.Metal, CYL, "tur")
    for _, x in ipairs({ -0.9, 0.9 }) do
      for _, y in ipairs({ 0, 1.0 }) do
        P(B, V(4.6, 0.8, 0.8), CF(x, 2.4 + y, 0.3) * CFrame.Angles(math.rad(25), 0, 0) * ALONG_Z, p.trim, MAT.Metal, CYL, "tur")
      end
    end
    P(B, V(0.2, 3.6, 0.2), CF(5, 1.8, -5), p.metal, MAT.Metal)
    P(B, V(0.3, 1.8, 1.8), CF(5, 3.7, -5) * CFrame.Angles(0, 0.7, 0.3), RGB(212, 212, 208), MAT.SmoothPlastic, CYL)
    P(B, V(2, 1.4, 1.4), CF(-5, 0.7, 5), p.metal, MAT.Metal)
    B.top, B.smokeAt = 3, V(0, 2.5, 0)
  end
  BUILD.wall = function(B, w, d)
    -- 装满土的防爆墙（HESCO 那种）
    P(B, V(6.9, 3.2, 6.9), CF(0, 1.3, 0), RGB(176, 160, 122), MAT.Fabric)
    P(B, V(6.5, 0.2, 6.5), CF(0, 2.95, 0), RGB(130, 112, 84), MAT.Ground)
    for _, x in ipairs({ -3.45, 3.45 }) do P(B, V(0.08, 3.2, 6.9), CF(x, 1.3, 0), RGB(110, 110, 106), MAT.DiamondPlate) end
    B.top, B.smokeAt = 3, V(0, 3, 0)
  end
  BUILD.oil = function(B, w, d)
    local p = PAL.west
    P(B, V(w - 2, 0.6, d - 2), CF(0, 0.1, 0), RGB(122, 112, 98), MAT.Concrete)
    -- 磕头机：底座、支架、游梁（点头）、驴头、配重
    P(B, V(1.4, 0.6, 7), CF(-1, 0.7, 0), RGB(70, 70, 70), MAT.Metal)
    P(B, V(0.3, 4.2, 0.3), CF(-1.6, 2.6, 0.6) * CFrame.Angles(0.15, 0, 0), RGB(80, 80, 80), MAT.Metal)
    P(B, V(0.3, 4.2, 0.3), CF(-0.4, 2.6, 0.6) * CFrame.Angles(0.15, 0, 0), RGB(80, 80, 80), MAT.Metal)
    B.spinPiv = CF(-1, 4.6, 0.4)
    P(B, V(0.6, 0.6, 7), CF(-1, 4.7, 0.4), RGB(200, 170, 60), MAT.Metal, nil, "nod")
    P(B, V(0.7, 1.8, 0.9), CF(-1, 4.2, -3.3), RGB(200, 170, 60), MAT.Metal, nil, "nod")
    P(B, V(1.4, 1.4, 1.2), CF(-1, 3.6, 3.6), RGB(60, 60, 62), MAT.Metal, nil, "nod")
    P(B, V(0.3, 2, 0.3), CF(-1, 1.6, -3.4), RGB(80, 80, 80), MAT.Metal)
    -- 储油罐、栏杆、旗
    P(B, V(3, 3, 3), CF(4, 1.5, 3), RGB(200, 196, 186), MAT.Metal, nil)
    P(B, V(3.2, 0.3, 3.2), CF(4, 3.1, 3), p.trim, MAT.Metal)
    B.flag = flag(B, CF(5, 0, -5), B.ncol)
    B.top, B.smokeAt = 4.8, V(4, 3.4, 3)
  end
  -- 城里的楼
  local function civ(B, w, d, kind, floors, seed)
    local col = CIV[(seed % #CIV) + 1]
    local roof = ROOFS[(seed % #ROOFS) + 1]
    local Wd, Dd = w - 1.6, d - 1.6
    P(B, V(w - 0.4, 3, d - 0.4), CF(0, -1.3, 0), RGB(150, 146, 138), MAT.Concrete)
    floors = math.clamp(floors or 2, 1, 9)
    if kind == "house" then
      local H = 2.6 * min(floors, 2)
      P(B, V(Wd, H, Dd), CF(0, H / 2, 0), col, MAT.Brick)
      gable(B, Wd + 0.6, Dd + 0.6, 2.6, H, roof, 0, 0)
      for f = 0, min(floors, 2) - 1 do
        W(B, V(1.4, 1.1, 0.2), CF(-Wd / 4, f * 2.6 + 1.4, Dd / 2 + 0.05))
        W(B, V(1.4, 1.1, 0.2), CF(Wd / 4, f * 2.6 + 1.4, Dd / 2 + 0.05))
        W(B, V(1.4, 1.1, 0.2), CF(0, f * 2.6 + 1.4, -Dd / 2 - 0.05))
      end
      P(B, V(0.8, 2.2, 0.8), CF(Wd / 3, H + 1.6, -Dd / 5), col:Lerp(RGB(0, 0, 0), 0.25), MAT.Brick)
      B.top = H + 2.6
    elseif kind == "shop" then
      local H = 3
      P(B, V(Wd, H, Dd), CF(0, H / 2, 0), col, MAT.Concrete)
      P(B, V(Wd + 0.3, 0.4, Dd + 0.3), CF(0, H + 0.2, 0), RGB(90, 90, 92), MAT.Concrete)
      W(B, V(Wd - 1.4, 1.8, 0.2), CF(0, 1.2, Dd / 2 + 0.05))
      P(B, V(Wd - 1, 0.3, 1.6), CF(0, 2.4, Dd / 2 + 0.8) * CFrame.Angles(math.rad(-12), 0, 0), ROOFS[((seed + 1) % #ROOFS) + 1]:Lerp(RGB(200, 60, 50), 0.4), MAT.Fabric)
      P(B, V(Wd * 0.6, 0.7, 0.15), CF(0, 2.9, Dd / 2 + 0.1), RGB(230, 226, 214), MAT.SmoothPlastic)
      B.top = H
    elseif kind == "office" or kind == "tower" then
      local fl = (kind == "tower") and max(5, floors + 3) or max(3, floors + 1)
      local H = fl * 2.4
      local ww, dd = Wd, Dd
      if kind == "tower" then ww, dd = Wd * 0.8, Dd * 0.8 end
      P(B, V(ww, H, dd), CF(0, H / 2, 0), (kind == "office") and RGB(120, 128, 126) or col, MAT.Concrete)
      if kind == "office" then
        W(B, V(ww + 0.05, H - 1, dd - 0.6), CF(0, H / 2, 0))
        W(B, V(ww - 0.6, H - 1, dd + 0.05), CF(0, H / 2, 0))
        for f = 1, fl - 1 do P(B, V(ww + 0.12, 0.2, dd + 0.12), CF(0, f * 2.4, 0), RGB(150, 156, 154), MAT.Concrete) end
      else
        for f = 0, fl - 1 do
          local y = f * 2.4 + 1.3
          winRow(B, 0, 1, y, 0, dd / 2, "f", ww - 0.8)
          winRow(B, 0, 1, y, 0, -dd / 2, "b", ww - 0.8)
          winRow(B, 0, 1, y, -ww / 2, 0, "l", dd - 0.8)
          winRow(B, 0, 1, y, ww / 2, 0, "r", dd - 0.8)
        end
      end
      P(B, V(ww + 0.3, 0.5, dd + 0.3), CF(0, H + 0.25, 0), RGB(80, 82, 84), MAT.Concrete)
      P(B, V(ww * 0.4, 1.4, dd * 0.4), CF(0, H + 1.2, 0), RGB(170, 168, 160), MAT.Concrete)
      B.top = H + 1.9
    else -- apart
      local fl = max(3, floors + 1)
      local H = fl * 2.5
      P(B, V(Wd, H, Dd), CF(0, H / 2, 0), col, MAT.Concrete)
      P(B, V(Wd + 0.3, 0.4, Dd + 0.3), CF(0, H + 0.2, 0), roof, MAT.Concrete)
      for f = 0, fl - 1 do
        local y = f * 2.5 + 1.4
        winRow(B, 0, 1.1, y, 0, Dd / 2, "f", Wd - 1)
        winRow(B, 0, 1.1, y, 0, -Dd / 2, "b", Wd - 1)
        if f > 0 then P(B, V(Wd * 0.4, 0.18, 0.9), CF(0, f * 2.5 + 0.1, Dd / 2 + 0.45), col:Lerp(RGB(255, 255, 255), 0.3), MAT.Concrete) end
      end
      B.top = H
    end
    B.smokeAt = V(0, B.top, 0)
    B.lit = 0.55
  end

  ---------------------------------------------------------------- 建、摆、动

  local function relColor(nid)
    local r = C.rel(nid)
    local T = C.Theme.C
    if r == "self" or r == "ally" then return T.GOOD elseif r == "enemy" then return T.BAD end
    return T.NEUTRAL
  end
  local function nationColor(nid)
    local n = C.nations[nid]
    if not n then return RGB(200, 200, 196) end
    local c = D.NATION_COLORS[n.color or 1] or D.NATION_COLORS[1]
    return RGB(c[1], c[2], c[3])
  end

  local function build(v)
    local key = v.key
    local w, d = v.w * CELL, v.d * CELL
    local x, z = D.bldCenter(key, v.i, v.j)
    if v.w ~= D.B[key].w or v.d ~= D.B[key].d then x, z = -D.HALF + (v.i + v.w / 2) * CELL, -D.HALF + (v.j + v.d / 2) * CELL end
    local map = C.map
    local y = 0
    local n = 0
    for j = v.j, v.j + v.d - 1 do
      for i = v.i, v.i + v.w - 1 do
        if D.inMap(i, j) then y += map.cellH[map.idx(i, j)] n += 1 end
      end
    end
    y = (n > 0) and (y / n) or RM.GROUND
    local rot = (v.rot or (v.owner ~= 0 and C.nations[v.owner] and C.nations[v.owner].start and (C.nations[v.owner].start == 2 or C.nations[v.owner].start == 3))) and pi or 0
    if key == "airfield" or key == "refinery" or key == "factory" or key == "barracks" then rot = 0 end   -- 门、停机位朝向跟服务器的规则一致
    local origin = CF(x, y, z) * CFrame.Angles(0, rot, 0)
    local B = newB(origin)
    B.pal = PAL[C.campOf(v.owner)] or PAL.west
    B.ncol = nationColor(v.owner)
    local seed = v.i * 131 + v.j * 17
    local ok, err = pcall(function()
      if key == "civ" then civ(B, w, d, v.civ or "house", v.fl or 2, seed)
      elseif BUILD[key] then BUILD[key](B, w, d, seed)
      else slab(B, w, d) P(B, V(w - 2, 4, d - 2), CF(0, 2, 0), B.pal.wall, MAT.Concrete) end
    end)
    if not ok then C.showError("建筑模型 " .. key .. "：" .. tostring(err)) end
    B.model.Name = key
    B.model.Parent = folder
    v.B = B
    v.x, v.z, v.y = x, z, y
    v.origin = origin
    v.rotY = rot
    v.riseTotal = v.r
    v.ty = v.ty or 0
    v.dirtyNight = true
  end

  -- 建造卡、选中面板的 3D 小图：在原点拼一座
  function C.bldPreview(key, camp)
    local def = D.B[key]
    if not def then return nil end
    local B = newB(CF())
    B.pal = PAL[camp or C.camp or "west"] or PAL.west
    B.ncol = nationColor(C.you)
    local ok, err = pcall(function()
      if BUILD[key] then BUILD[key](B, def.w * CELL, def.d * CELL, 7) end
    end)
    if not ok then C.showError("建筑小图 " .. key .. "：" .. tostring(err)) end
    for _, l in ipairs(B.lights) do l.light:Destroy() end
    for _, o in ipairs(B.model:GetDescendants()) do
      if o:IsA("ParticleEmitter") or o:IsA("Fire") or o:IsA("Light") then o:Destroy() end
    end
    return B.model
  end

  local function setPose(v, yOff)
    local B = v.B
    if not B then return end
    local o = v.origin * CF(0, yOff, 0)
    local pl, cl = {}, {}
    local tb = B.turPiv and (o * B.turPiv * CFrame.Angles(0, (v.tyCur or 0) - (v.rotY or 0), 0) * B.turPiv:Inverse()) or o
    for _, e in ipairs(B.parts) do
      if e.p.Parent then
        pl[#pl + 1] = e.p
        if e.grp == "tur" then cl[#cl + 1] = tb * e.off
        elseif e.grp == "spin" and B.spinPiv then cl[#cl + 1] = o * B.spinPiv * CFrame.Angles(0, v.spinA or 0, 0) * B.spinPiv:Inverse() * e.off
        elseif e.grp == "nod" and B.spinPiv then cl[#cl + 1] = o * B.spinPiv * CFrame.Angles(v.spinA or 0, 0, 0) * B.spinPiv:Inverse() * e.off
        else cl[#cl + 1] = o * e.off end
      end
    end
    if #pl > 0 then workspace:BulkMoveTo(pl, cl, Enum.BulkMoveMode.FireCFrameChanged) end
  end

  -- 夜里的窗户、灯
  local function applyNight(v)
    local B = v.B
    if not B then return end
    local n = C.night or 0
    local lit = B.lit or 0.75
    local glass = B.pal and B.pal.glass or RGB(52, 64, 70)
    for i, p in ipairs(B.wins) do
      if p.Size.Y >= 0.4 then   -- 小的是边灯（一直亮），大的是窗
        if n > 0.25 and hash2(v.id or 0, i, 55) < lit then
          p.Material = MAT.Neon
          p.Color = WIN_ON[(i % #WIN_ON) + 1]:Lerp(RGB(60, 40, 20), 0.35)
        else
          p.Material = MAT.Glass
          p.Color = glass
        end
      end
    end
    for _, l in ipairs(B.lights) do l.light.Brightness = l.bright * n end
  end
  C.on("night", function()
    for _, v in pairs(views) do applyNight(v) end
  end)

  -- 冒烟、着火
  local function damageFx(v)
    local B = v.B
    if not B then return end
    local want = (v.hp < 0.25) and 2 or ((v.hp < 0.55) and 1 or 0)
    if v.dmgLv == want then return end
    v.dmgLv = want
    if v.smokePart then v.smokePart:Destroy() v.smokePart = nil end
    if want == 0 or v.key == "civ" then return end
    local p = Instance.new("Part")
    p.Size = V(0.2, 0.2, 0.2)
    p.Transparency = 1
    p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
    p.CFrame = v.origin * CF(B.smokeAt)
    p.Parent = B.model
    local pe = Instance.new("ParticleEmitter")
    pe.Texture = "rbxasset://textures/particles/explosion01_smoke_main.dds"
    pe.Rate = (want == 2) and 9 or 4
    pe.Lifetime = NumberRange.new(3, 5)
    pe.Speed = NumberRange.new(2, 4)
    pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.2), NumberSequenceKeypoint.new(1, 5.5) })
    pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.4), NumberSequenceKeypoint.new(1, 1) })
    pe.Color = ColorSequence.new(RGB(46, 44, 42))
    pe.Acceleration = V(1.2, 1.2, 0)
    pe.Parent = p
    if want == 2 then
      local f = Instance.new("Fire")
      f.Size, f.Heat = 3, 4
      f.Color, f.SecondaryColor = RGB(255, 140, 50), RGB(200, 60, 20)
      f.Parent = p
    end
    v.smokePart = p
  end

  -- 塌：零件往下沉、歪、变黑，炸几下；留一堆瓦砾
  local function collapse(v)
    local B = v.B
    if not B then return end
    v.dead = true
    local TS = game:GetService("TweenService")
    for i, e in ipairs(B.parts) do
      local p = e.p
      if p.Parent then
        local tilt = CFrame.Angles((hash2(i, 1, 41) - 0.5) * 0.9, 0, (hash2(i, 2, 42) - 0.5) * 0.9)
        local sink = max(1, (B.top or 6) * (0.6 + hash2(i, 3, 43) * 0.5))
        pcall(function()
          TS:Create(p, TweenInfo.new(1.6 + hash2(i, 4, 44), Enum.EasingStyle.Quad, Enum.EasingDirection.In),
            { CFrame = p.CFrame * CF(0, -sink, 0) * tilt, Color = p.Color:Lerp(RGB(26, 24, 22), 0.7) }):Play()
        end)
      end
    end
    if C.boomAt then
      local w = v.w * CELL
      for k = 1, min(5, 1 + v.w) do
        task.delay((k - 1) * 0.22, function()
          C.boomAt(v.origin * V((hash2(k, v.id, 45) - 0.5) * w * 0.7, 2, (hash2(v.id, k, 46) - 0.5) * w * 0.7), (k == 1) and "bomb" or "shell", (k == 1) and 24 or 12)
        end)
      end
    end
    local m = B.model
    task.delay(25, function() if m then m:Destroy() end end)
    -- 瓦砾
    task.delay(1.4, function()
      if not m.Parent then return end
      for k = 1, 6 + v.w * 2 do
        local p = Instance.new("Part")
        local s = 0.8 + hash2(k, v.id, 47) * 2
        p.Size = V(s * 1.4, s * 0.6, s)
        p.Color = RGB(70, 66, 60):Lerp(RGB(30, 28, 26), hash2(v.id, k, 48))
        p.Material = MAT.Slate
        p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
        local w = v.w * CELL
        p.CFrame = v.origin * CF((hash2(k, v.id, 49) - 0.5) * w * 0.8, s * 0.2, (hash2(v.id, k, 50) - 0.5) * w * 0.8) * CFrame.Angles(hash2(k, 1, 51), hash2(k, 2, 52) * 6, hash2(k, 3, 53))
        p.Parent = m
      end
    end)
  end

  ---------------------------------------------------------------- 服务器来的建筑

  local function apply(rec)
    local v = views[rec.id]
    local key = D.B_LIST[rec.b]
    if not key then return end
    if v and (v.key ~= key or v.i ~= rec.i or v.j ~= rec.j) then
      if v.B then v.B.model:Destroy() end
      views[rec.id] = nil
      v = nil
    end
    local new = (v == nil)
    if new then
      v = { id = rec.id, key = key, def = D.B[key], i = rec.i, j = rec.j, w = rec.w, d = rec.d, civ = rec.civ, fl = rec.fl, rot = rec.rot }
      views[rec.id] = v
    end
    local oldOwner = v.owner
    v.owner = rec.n
    v.hp = rec.hp or 1
    v.r = rec.r
    v.repairing = rec.rp
    v.primary = rec.pr
    v.rallyX, v.rallyZ = rec.rx, rec.rz
    if rec.ty then v.tyTarget = rec.ty end
    if new and C.map then
      build(v)
      if v.r and v.r > 0 then v.riseTotal = max(v.r, 0.5) end
      applyNight(v)
      C.emit("bldNew", v)
    elseif oldOwner ~= v.owner and v.B then
      -- 换了主人（油井被占）：旗换色
      if v.B.flag then v.B.flag.Color = nationColor(v.owner) end
      C.emit("bldOwner", v)
    end
    damageFx(v)
  end
  function C.onBld(m)
    if type(m) ~= "table" then return end
    if m.full then
      for id, v in pairs(views) do
        if v.B then v.B.model:Destroy() end
        views[id] = nil
      end
    end
    for _, rec in ipairs(m.list or {}) do apply(rec) end
    for _, id in ipairs(m.gone or {}) do
      local v = views[id]
      if v then
        views[id] = nil
        C.sel[-id] = nil
        if v.outline then v.outline:Destroy() end
        if v.quiet then
          if v.B then v.B.model:Destroy() end
        else
          collapse(v)
        end
        C.emit("bldGone", v)
      end
    end
  end
  -- 卖掉的（安静收走，不塌）
  C.on("fx", function(list)
    for _, e in ipairs(list) do
      if e.k == "sold" then
        local v = views[e.id]
        if v then v.quiet = true end
      elseif e.k == "bdie" and e.q == 1 then
        local v = views[e.id]
        if v then v.quiet = true end
      end
    end
  end)

  -- 选中的框
  function C.setBldOutline(v, on)
    if on then
      if v.outline then return end
      local m = Instance.new("Model")
      local w, d = v.w * CELL, v.d * CELL
      local col = relColor(v.owner)
      for _, s in ipairs({ { V(w, 0.12, 0.25), V(0, 0, d / 2) }, { V(w, 0.12, 0.25), V(0, 0, -d / 2) }, { V(0.25, 0.12, d), V(w / 2, 0, 0) }, { V(0.25, 0.12, d), V(-w / 2, 0, 0) } }) do
        local p = Instance.new("Part")
        p.Size = s[1]
        p.Color = col
        p.Material = MAT.SmoothPlastic
        p.Transparency = 0.2
        p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
        p.CFrame = CF(v.x, v.y + 0.45, v.z) * CF(s[2])
        p.Parent = m
      end
      m.Parent = folder
      v.outline = m
    elseif v.outline then
      v.outline:Destroy()
      v.outline = nil
    end
  end

  ---------------------------------------------------------------- 每帧

  C.step("blds", 35, function(dt)
    if not C.map then return end
    local t = os.clock()
    for _, v in pairs(views) do
      local B = v.B
      if B and not v.dead then
        local need = false
        local yOff = 0
        -- 升起来
        if v.r and v.r > 0 and v.riseTotal then
          v.r = max(0, v.r - dt)
          yOff = -(B.top or 6) * (v.r / v.riseTotal)
          need = true
          v.wasRising = true
        elseif v.wasRising then
          v.wasRising = false
          need = true
        end
        -- 炮塔跟着目标转（服务器给的世界朝向）
        if B.turPiv and v.tyTarget then
          local cur = v.tyCur or v.tyTarget
          local dd = (v.tyTarget - cur + pi) % (2 * pi) - pi
          if abs(dd) > 0.002 or v.tyCur == nil then
            v.tyCur = cur + dd * min(1, dt * 8)
            need = true
          end
        end
        if B.spinPiv then
          if v.key == "radar" then v.spinA = (v.spinA or 0) + dt * 1.6
          elseif v.key == "oil" then v.spinA = (v.owner ~= 0) and sin(t * 1.8 + v.id) * 0.28 or 0 end
          need = true
        end
        if need then setPose(v, yOff) end
      end
    end
  end)
  C.on("matchStart", function()
    for id, v in pairs(views) do
      if v.B then v.B.model:Destroy() end
      views[id] = nil
    end
  end)
  -- 地形写好以后才建（模型要贴着地面）：早到的先记着，地图有了再建
  C.on("worldReady", function()
    for _, v in pairs(views) do
      if not v.B then
        build(v)
        applyNight(v)
        damageFx(v)
      end
    end
  end)
end

return Blds

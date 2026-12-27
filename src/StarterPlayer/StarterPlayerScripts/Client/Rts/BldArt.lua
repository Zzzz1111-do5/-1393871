--!optimize 2
-- 建国（客户端）——建筑美术：每种建筑的微缩模型（用户 12-07 晚「建筑画质和种类过于少 体系不够丰富」整个重做）。
--   做法：Roblox 2022 写实材质（灰泥、陶瓦、屋面瓦、陶瓷砖、混凝土、波纹钢……）+ 一扇一扇的窗（墙垛、窗间墙、窗台把玻璃压在里面一点，
--   有进深）+ 女儿墙、檐口、勒脚 + 屋顶的空调外机、通风口、水箱、天线、太阳能板 + 院子里的围栏、路灯、车、树；
--   两个阵营两种建筑语言：北约（west）浅色混凝土、玻璃幕墙、深灰金属屋面、半圆拱的营房和机库；华约（east）米黄灰泥的预制板楼（板缝）、
--   红砖厂房、绿顶、红色饰条；每种建筑按种子挑两三种样式。
--   坐标：原点是占地中心、地面；正面朝 +Z。B.parts 里每块记着相对原点的位置（Blds.lua 每帧按它摆：升起、炮塔转、雷达转、油井点头）
local Art = {}

function Art.init(C)
  C.Art = Art
  local D, RM = C.D, C.RM
  local V, CF, RGB = Vector3.new, CFrame.new, Color3.fromRGB
  local MAT = Enum.Material
  local floor, max, min, sin, cos, pi, abs, sqrt = math.floor, math.max, math.min, math.sin, math.cos, math.pi, math.abs, math.sqrt
  local CYL, BALL = Enum.PartType.Cylinder, Enum.PartType.Ball
  local CELL = D.CELL
  local hash2 = RM.hash2
  local UPRIGHT = CFrame.Angles(0, 0, pi / 2)
  local ALONG_Z = CFrame.Angles(0, pi / 2, 0)

  -- 两套配色（墙、第二种墙、屋面、金属、饰条、强调、玻璃、地坪、门）
  local PAL = {
    west = { wall = RGB(206, 202, 192), wall2 = RGB(176, 172, 162), roof = RGB(78, 82, 86), metal = RGB(132, 136, 138), trim = RGB(96, 106, 84),
      accent = RGB(184, 158, 98), glass = RGB(58, 70, 76), slab = RGB(156, 154, 148), door = RGB(64, 68, 70), dark = RGB(56, 58, 60),
      brick = RGB(150, 106, 84), plaster = RGB(222, 218, 206), camo = RGB(104, 112, 86) },
    east = { wall = RGB(196, 184, 160), wall2 = RGB(166, 154, 132), roof = RGB(82, 102, 72), metal = RGB(118, 120, 112), trim = RGB(126, 66, 56),
      accent = RGB(188, 160, 92), glass = RGB(62, 68, 64), slab = RGB(150, 144, 132), door = RGB(80, 70, 58), dark = RGB(60, 58, 54),
      brick = RGB(140, 88, 72), plaster = RGB(214, 200, 172), camo = RGB(96, 110, 78) },
  }
  Art.PAL = PAL
  local CIV = { RGB(226, 214, 190), RGB(204, 176, 144), RGB(168, 118, 98), RGB(218, 208, 194), RGB(172, 180, 162), RGB(200, 192, 174), RGB(156, 126, 100),
    RGB(232, 226, 214), RGB(180, 150, 120) }
  local ROOFS = { RGB(132, 72, 56), RGB(98, 92, 88), RGB(146, 94, 70), RGB(86, 90, 82), RGB(112, 64, 52) }
  local AWN = { RGB(132, 62, 54), RGB(70, 94, 80), RGB(158, 132, 82), RGB(100, 72, 84), RGB(72, 74, 78) }
  local SIGNS = { "百货", "超市", "饭店", "书店", "药房", "茶馆", "邮局", "面包房", "五金", "照相馆", "理发", "酒吧" }

  ---------------------------------------------------------------- 基本零件

  function Art.newB(origin, pal, ncol, seed, camp)
    return { model = Instance.new("Model"), parts = {}, wins = {}, lights = {}, tur = {}, spin = {}, o = origin, top = 6, smokeAt = V(0, 6, 0),
      pal = pal or PAL.west, ncol = ncol or RGB(200, 200, 196), seed = seed or 1, camp = camp or "west" }
  end
  local function rnd(B, k) return hash2(B.seed, k, 211) end
  local function P(B, size, off, color, mat, shape, grp)
    local p
    if shape == "wedge" then p = Instance.new("WedgePart")
    elseif shape == "corner" then p = Instance.new("CornerWedgePart")
    else
      p = Instance.new("Part")
      if shape then p.Shape = shape end
    end
    p.Size, p.Color = size, color
    p.Material = mat or MAT.SmoothPlastic
    p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
    pcall(function() p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth end)
    p.CastShadow = max(size.X, size.Y, size.Z) > 0.9
    p.CFrame = B.o * off
    p.Parent = B.model
    local e = { p = p, off = off, grp = grp }
    B.parts[#B.parts + 1] = e
    if grp == "tur" then B.tur[#B.tur + 1] = e end
    if grp == "spin" or grp == "nod" or grp == "hatch" then B.spin[#B.spin + 1] = e end
    return p, e
  end
  Art.P = P
  local function box(B, sx, sy, sz, x, y, z, col, mat, grp) return P(B, V(sx, sy, sz), CF(x, y, z), col, mat, nil, grp) end
  local function cylY(B, h, dia, x, y, z, col, mat, grp) return P(B, V(h, dia, dia), CF(x, y, z) * UPRIGHT, col, mat, CYL, grp) end
  local function cylX(B, len, dia, x, y, z, col, mat, grp) return P(B, V(len, dia, dia), CF(x, y, z), col, mat, CYL, grp) end
  local function cylZ(B, len, dia, x, y, z, col, mat, grp) return P(B, V(len, dia, dia), CF(x, y, z) * ALONG_Z, col, mat, CYL, grp) end
  local function ball(B, sx, sy, sz, x, y, z, col, mat, grp) return P(B, V(sx, sy, sz), CF(x, y, z), col, mat, BALL, grp) end
  -- 两点之间一根管子
  local function pipe(B, a, b, dia, col, mat)
    local d = b - a
    local L = d.Magnitude
    if L < 0.05 then return end
    return P(B, V(L, dia, dia), CFrame.lookAt((a + b) / 2, b) * ALONG_Z, col, mat or MAT.Metal, CYL)
  end
  -- 玻璃（夜里一部分亮）
  local function glass(B, sx, sy, sz, x, y, z)
    local p = P(B, V(sx, sy, sz), CF(x, y, z), B.pal.glass, MAT.Glass)
    p.Reflectance = 0.12
    p.CastShadow = false
    B.wins[#B.wins + 1] = p
    return p
  end
  local function light(B, x, y, z, range, bright)
    local p = P(B, V(0.32, 0.18, 0.32), CF(x, y, z), RGB(236, 228, 210), MAT.SmoothPlastic)
    p.CastShadow = false
    local l = Instance.new("PointLight")
    l.Range, l.Brightness, l.Color, l.Shadows = range or 12, 0, RGB(255, 210, 150), false
    l.Parent = p
    B.lights[#B.lights + 1] = { light = l, bright = bright or 1.4, part = p }
    return p
  end
  Art.light = light

  ---------------------------------------------------------------- 立面（一扇一扇的窗）

  -- face：f 前（+Z）· b 后 · l 左（−X）· r 右；(cx, cz)：这一面外皮的中点；span：宽；y0 起始高；floors 层；fh 层高；cols 每层几扇
  -- o.wall 墙垛颜色、o.mat 材质、o.sill 窗台、o.band 层间线脚的颜色、o.shop 底层是商铺的大玻璃
  local function facade(B, face, cx, cz, span, y0, floors, fh, cols, o)
    o = o or {}
    local wc, wm = o.wall or B.pal.wall, o.mat or MAT.Concrete
    -- 局部坐标：u 沿着墙、n 朝外
    local function at(u, y, n)
      if face == "f" then return cx + u, y, cz + n
      elseif face == "b" then return cx - u, y, cz - n
      elseif face == "l" then return cx - n, y, cz + u
      else return cx + n, y, cz - u end
    end
    local function sz(su, sy, sn)
      if face == "f" or face == "b" then return su, sy, sn end
      return sn, sy, su
    end
    local winH = fh * 0.56
    local f0 = o.shop and 1 or 0
    -- 底层商铺：整面大玻璃 + 门头
    if o.shop then
      local x, y, z = at(0, y0 + fh * 0.45, 0.05)
      local a, b, c = sz(span - 0.6, fh * 0.72, 0.1)
      glass(B, a, b, c, x, y, z)
      x, y, z = at(0, y0 + fh * 0.88, 0.2)
      a, b, c = sz(span, fh * 0.22, 0.4)
      box(B, a, b, c, x, y, z, o.band or B.pal.wall2, wm)
    end
    for k = f0, floors - 1 do
      local yc = y0 + k * fh + fh * 0.52
      -- 一层两段玻璃（夜里各自亮不亮）
      for hh = 0, 1 do
        local u = (hh - 0.5) * span / 2
        local x, y, z = at(u, yc, 0.05)
        local a, b, c = sz(span / 2 - 0.08, winH, 0.1)
        glass(B, a, b, c, x, y, z)
      end
      if o.sill ~= false then
        local x, y, z = at(0, yc - winH / 2 - 0.06, 0.2)
        local a, b, c = sz(span - 0.3, 0.1, 0.32)
        box(B, a, b, c, x, y, z, o.band or wc:Lerp(RGB(255, 255, 255), 0.25), wm)
      end
    end
    -- 墙垛（竖）：cols + 1 根，压在玻璃前面
    local hTot = floors * fh
    for i = 0, cols do
      local u = -span / 2 + i * span / cols
      local pw = (i == 0 or i == cols) and 0.5 or 0.34
      local yb = o.shop and (y0 + fh) or y0
      local hh = o.shop and (hTot - fh) or hTot
      if hh > 0.1 then
        local x, y, z = at(u, yb + hh / 2, 0.14)
        local a, b, c = sz(pw, hh, 0.3)
        box(B, a, b, c, x, y, z, wc, wm)
      end
    end
    -- 窗间墙（横）：每层窗下、窗上
    for k = f0, floors do
      local yy = y0 + k * fh
      local x, y, z = at(0, yy + ((k == floors) and -0.18 or 0.06), 0.14)
      local a, b, c = sz(span, (k == floors) and 0.36 or (fh - winH) * 0.72, 0.3)
      box(B, a, b, c, x, y, z, wc, wm)
    end
  end
  Art.facade = facade

  ---------------------------------------------------------------- 屋顶、细部

  -- 平屋顶：女儿墙 + 屋面 + 杂物（按种子）
  local function roofFlat(B, cx, cz, sx, sz2, y, o)
    o = o or {}
    local rc = o.roof or B.pal.roof
    box(B, sx - 0.2, 0.3, sz2 - 0.2, cx, y + 0.1, cz, rc, MAT.Concrete)
    local pc = o.parapet or B.pal.wall2
    box(B, sx + 0.2, 0.7, 0.3, cx, y + 0.45, cz + sz2 / 2, pc, MAT.Concrete)
    box(B, sx + 0.2, 0.7, 0.3, cx, y + 0.45, cz - sz2 / 2, pc, MAT.Concrete)
    box(B, 0.3, 0.7, sz2, cx + sx / 2, y + 0.45, cz, pc, MAT.Concrete)
    box(B, 0.3, 0.7, sz2, cx - sx / 2, y + 0.45, cz, pc, MAT.Concrete)
    if o.bare then return end
    -- 空调外机、通风口、水箱 / 电梯间、天线
    local n = 2 + floor(rnd(B, 1) * 3)
    for k = 1, n do
      local ux = (rnd(B, 10 + k) - 0.5) * (sx - 3)
      local uz = (rnd(B, 20 + k) - 0.5) * (sz2 - 3)
      box(B, 1.0, 0.7, 0.8, cx + ux, y + 0.6, cz + uz, RGB(204, 204, 200), MAT.Metal)
      box(B, 0.75, 0.08, 0.55, cx + ux, y + 0.98, cz + uz, RGB(70, 72, 74), MAT.DiamondPlate)
    end
    if rnd(B, 3) > 0.4 and sx > 6 then
      box(B, 2.4, 1.6, 2.0, cx - sx / 4, y + 1.05, cz - sz2 / 4, pc, MAT.Concrete)
    end
    if rnd(B, 4) > 0.5 then
      cylY(B, 1.6, 1.4, cx + sx / 4, y + 1.6, cz + sz2 / 5, RGB(170, 168, 160), MAT.Metal)
      for _, s in ipairs({ -1, 1 }) do box(B, 0.12, 0.8, 0.12, cx + sx / 4 + s * 0.5, y + 0.6, cz + sz2 / 5, RGB(80, 80, 80), MAT.Metal) end
    end
    if rnd(B, 5) > 0.55 then
      box(B, 0.1, 2.6, 0.1, cx + sx / 3, y + 1.5, cz - sz2 / 3, RGB(70, 70, 70), MAT.Metal)
    end
  end
  Art.roofFlat = roofFlat
  -- 坡屋顶：屋脊沿 X（axis = "x"）或 Z；h 屋脊高；overhang 出檐
  local function roofGable(B, cx, cz, sx, sz2, y, h, col, axis, mat)
    mat = mat or MAT.ClayRoofTiles
    local ov = 0.5
    if axis == "z" then
      -- 转 +90° 楔块高的那边朝 +X、−90° 朝 −X：左半朝右、右半朝左（屋脊在中间）
      P(B, V(sz2 + ov * 2, h, sx / 2 + ov), CF(cx - sx / 4 - ov / 2, y + h / 2, cz) * CFrame.Angles(0, pi / 2, 0), col, mat, "wedge")
      P(B, V(sz2 + ov * 2, h, sx / 2 + ov), CF(cx + sx / 4 + ov / 2, y + h / 2, cz) * CFrame.Angles(0, -pi / 2, 0), col, mat, "wedge")
      box(B, 0.4, 0.22, sz2 + ov * 2, cx, y + h, cz, col:Lerp(RGB(0, 0, 0), 0.2), mat)
      return
    end
    -- 楔块高的那一边在 +Z：北边那半不转、南边那半转半圈（屋脊在中间）
    P(B, V(sx + ov * 2, h, sz2 / 2 + ov), CF(cx, y + h / 2, cz - sz2 / 4 - ov / 2), col, mat, "wedge")
    P(B, V(sx + ov * 2, h, sz2 / 2 + ov), CF(cx, y + h / 2, cz + sz2 / 4 + ov / 2) * CFrame.Angles(0, pi, 0), col, mat, "wedge")
    -- 屋脊
    box(B, sx + ov * 2, 0.22, 0.4, cx, y + h, cz, col:Lerp(RGB(0, 0, 0), 0.2), mat)
  end
  Art.roofGable = roofGable
  -- 半圆拱（营房、机库）：沿 Z 长 L、宽 Wd
  local function quonset(B, cx, cz, Wd, L, y, col, endCol)
    P(B, V(L, Wd, Wd), CF(cx, y, cz) * ALONG_Z, col, MAT.CorrodedMetal, CYL)
    -- 地面以下那半被地坪挡住；两头的山墙（圆片，下半截在地坪里）
    P(B, V(0.2, Wd * 0.97, Wd * 0.97), CF(cx, y, cz + L / 2) * ALONG_Z, endCol or B.pal.wall2, MAT.Concrete, CYL)
    P(B, V(0.2, Wd * 0.97, Wd * 0.97), CF(cx, y, cz - L / 2) * ALONG_Z, endCol or B.pal.wall2, MAT.Concrete, CYL)
    box(B, Wd * 0.3, Wd * 0.34, 0.24, cx, y + Wd * 0.17, cz + L / 2 + 0.02, B.pal.door, MAT.Metal)
  end
  local function door(B, x, y, z, w, h, col, face)
    local dz = (face == "b") and -0.06 or 0.06
    box(B, w + 0.3, h + 0.2, 0.12, x, y + h / 2 + 0.05, z + dz, B.pal.wall2, MAT.Concrete)
    box(B, w, h, 0.14, x, y + h / 2, z + dz * 1.6, col or B.pal.door, MAT.Metal)
  end
  local function stripes(B, x, y, z, w, n, along)
    for k = 0, n - 1 do
      local u = (k - (n - 1) / 2) * (w / n)
      local col = (k % 2 == 0) and B.pal.accent or RGB(34, 34, 34)
      if along == "x" then box(B, w / n, 0.06, 0.5, x + u, y, z, col, MAT.SmoothPlastic)
      else box(B, 0.5, 0.06, w / n, x, y, z + u, col, MAT.SmoothPlastic) end
    end
  end
  local function sign(B, text, x, y, z, w, h, bg, fg, face)
    local p = box(B, w, h, 0.12, x, y, z + ((face == "b") and -0.02 or 0.02), bg or RGB(240, 236, 226), MAT.SmoothPlastic)
    p.CastShadow = false
    local sg = Instance.new("SurfaceGui")
    sg.Face = (face == "b") and Enum.NormalId.Back or Enum.NormalId.Front
    sg.PixelsPerStud = 40
    sg.LightInfluence = 1
    sg.Parent = p
    local t = Instance.new("TextLabel")
    t.BackgroundTransparency = 1
    t.Size = UDim2.fromScale(1, 1)
    t.TextScaled = true
    t.Font = Enum.Font.SourceSans
    t.TextColor3 = fg or RGB(40, 40, 40)
    t.Text = text
    t.Parent = sg
    return p
  end
  Art.sign = sign
  local function fence(B, x0, z0, x1, z1, h, col)
    col = col or RGB(150, 150, 146)
    local a, b = V(x0, 0, z0), V(x1, 0, z1)
    local L = (b - a).Magnitude
    local n = max(1, floor(L / 3))
    for k = 0, n do
      local p = a:Lerp(b, k / n)
      box(B, 0.14, h, 0.14, p.X, h / 2, p.Z, col, MAT.Metal)
    end
    pipe(B, a + V(0, h * 0.92, 0), b + V(0, h * 0.92, 0), 0.08, col)
    local mid = P(B, V(L, h * 0.8, 0.04), CFrame.lookAt((a + b) / 2 + V(0, h * 0.45, 0), b + V(0, h * 0.45, 0)) * ALONG_Z * CFrame.Angles(pi / 2, 0, 0),
      col, MAT.DiamondPlate)
    mid.Transparency = 0.55
    mid.CastShadow = false
  end
  local function lamp(B, x, z, h)
    h = h or 3.6
    box(B, 0.16, h, 0.16, x, h / 2, z, RGB(62, 64, 66), MAT.Metal)
    box(B, 0.9, 0.12, 0.16, x + 0.35, h, z, RGB(62, 64, 66), MAT.Metal)
    light(B, x + 0.75, h - 0.12, z, 12, 1.5)
  end
  Art.lamp = lamp
  -- 树、灌木（用户 12-07「过于卡通风」：原来一根棍子顶一个球的「棒棒糖树」换掉）——
  --   阔叶树：微斜的树干 + 两根枝杈 + 五六团大小、扁圆、颜色都不一样的树冠（叶子材质，压暗的灰绿），轮廓不规整；
  --   杨树：细高的三四团；松树：深绿、往上收的四层；灌木：贴地两三团。共用：沙盘（World）、首都（Capital）、建筑的院子
  --   返回零件的说明 { size, cf（相对树根）, color, mat, shape, shadow }，各模块自己按它建零件
  local FOL = { RGB(62, 74, 46), RGB(70, 80, 50), RGB(56, 68, 44), RGB(78, 86, 54), RGB(66, 74, 48), RGB(84, 88, 58), RGB(60, 70, 50) }
  local PINE = { RGB(44, 58, 44), RGB(50, 64, 46), RGB(40, 54, 42), RGB(54, 66, 48) }
  local function h3(seed, k) return hash2(seed, k, 233) end
  function Art.treeSpec(seed, s, kind)
    s = s or 1
    seed = floor(seed or 1)
    local out = {}
    local function add(size, cf, col, mat, shape, shadow)
      out[#out + 1] = { size = size, cf = cf, color = col, mat = mat, shape = shape, shadow = shadow }
    end
    kind = kind or ((h3(seed, 1) < 0.62) and "broad" or ((h3(seed, 1) < 0.8) and "poplar" or "pine"))
    local lean = CFrame.Angles((h3(seed, 2) - 0.5) * 0.12, h3(seed, 3) * 6.28, (h3(seed, 4) - 0.5) * 0.12)
    local bark = RGB(68, 60, 52):Lerp(RGB(88, 76, 62), h3(seed, 5))
    if kind == "bush" then
      for k = 1, 3 do
        local sx = (0.9 + h3(seed, 10 + k) * 0.9) * s
        local col = FOL[floor(h3(seed, 20 + k) * #FOL) + 1]:Lerp(RGB(90, 92, 60), 0.15)
        add(V(sx * 1.3, sx * 0.75, sx), CF((h3(seed, 30 + k) - 0.5) * 1.4 * s, sx * 0.3, (h3(seed, 40 + k) - 0.5) * 1.4 * s) * CFrame.Angles(0, h3(seed, 50 + k) * 6, 0),
          col, MAT.LeafyGrass, BALL, k == 1)
      end
      return out
    end
    if kind == "pine" then
      local H = (5.4 + h3(seed, 6) * 2) * s
      add(V(H * 0.55, 0.3 * s, 0.3 * s), CF(0, H * 0.27, 0) * UPRIGHT, bark, MAT.Wood, CYL, false)
      local col = PINE[floor(h3(seed, 7) * #PINE) + 1]
      for k = 0, 3 do
        local f = k / 3
        local w = (3.2 - 2.3 * f) * s
        add(V(w, (1.5 - 0.3 * f) * s, w), CF(0, (1.5 + k * 1.15) * s, 0) * CFrame.Angles(0, h3(seed, 60 + k) * 6, 0),
          col:Lerp(RGB(30, 40, 32), 0.12 * (1 - f)), MAT.LeafyGrass, BALL, k <= 1)
      end
      add(V(0.5 * s, 1.3 * s, 0.5 * s), CF(0, 5.6 * s, 0), col, MAT.LeafyGrass, BALL, false)
      return out
    end
    if kind == "poplar" then
      local H = (5 + h3(seed, 6) * 1.6) * s
      add(V(H * 0.4, 0.28 * s, 0.28 * s), lean * CF(0, H * 0.2, 0) * UPRIGHT, bark, MAT.Wood, CYL, false)
      local col = FOL[floor(h3(seed, 7) * #FOL) + 1]
      for k = 0, 3 do
        local w = (1.8 - 0.25 * k) * s
        add(V(w, 2.0 * s, w * 0.9), CF((h3(seed, 70 + k) - 0.5) * 0.4 * s, (2.0 + k * 1.05) * s, (h3(seed, 80 + k) - 0.5) * 0.4 * s),
          col:Lerp(FOL[(k % #FOL) + 1], 0.35), MAT.LeafyGrass, BALL, k <= 1)
      end
      return out
    end
    -- 阔叶
    local H = (2.2 + h3(seed, 6) * 0.8) * s
    add(V(H, 0.34 * s, 0.34 * s), lean * CF(0, H / 2, 0) * UPRIGHT, bark, MAT.Wood, CYL, false)
    for k = 1, 2 do
      local a = h3(seed, 90 + k) * 6.28
      add(V(1.4 * s, 0.16 * s, 0.16 * s), CF(0, H * 0.85, 0) * CFrame.Angles(0, a, 0) * CFrame.Angles(0, 0, 0.6) * CF(0.6 * s, 0, 0), bark, MAT.Wood, CYL, false)
    end
    local base = FOL[floor(h3(seed, 7) * #FOL) + 1]
    local n = 5 + floor(h3(seed, 8) * 2)
    for k = 1, n do
      local main = k == 1
      local r = main and 0 or (0.8 + h3(seed, 100 + k) * 0.9) * s
      local a = h3(seed, 110 + k) * 6.28
      local w = main and (3.0 + h3(seed, 9) * 0.8) * s or (1.5 + h3(seed, 120 + k) * 1.1) * s
      local y = H + (main and 1.0 or (0.3 + h3(seed, 130 + k) * 1.4)) * s
      local col = base:Lerp(FOL[floor(h3(seed, 140 + k) * #FOL) + 1], 0.5):Lerp(RGB(96, 100, 66), (y - H) / (3 * s) * 0.18)
      add(V(w * (0.9 + h3(seed, 150 + k) * 0.25), w * (0.66 + h3(seed, 160 + k) * 0.2), w), CF(math.cos(a) * r, y, math.sin(a) * r) * CFrame.Angles(0, a, 0),
        col, MAT.LeafyGrass, BALL, main or k == 2)
    end
    return out
  end
  -- 按说明直接在 parent 下面种一棵（沙盘、首都用；不进 B）
  function Art.plant(parent, base, spec)
    for _, e in ipairs(spec) do
      local p = Instance.new("Part")
      if e.shape then p.Shape = e.shape end
      p.Size, p.Color, p.Material = e.size, e.color, e.mat
      p.CFrame = base * e.cf
      p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
      pcall(function() p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth end)
      p.CastShadow = e.shadow ~= false
      p.Parent = parent
    end
  end
  -- 按说明在建筑里加一棵（零件进 B.parts，跟着建筑升起、塌）
  local function tree(B, x, z, s, kind)
    for _, e in ipairs(Art.treeSpec(floor(x * 13 + z * 7) + B.seed * 3, s or 1, kind)) do
      local p = P(B, e.size, CF(x, 0, z) * e.cf, e.color, e.mat, e.shape)
      if e.shadow == false then p.CastShadow = false end
    end
  end
  local CARS = { RGB(146, 50, 44), RGB(208, 208, 204), RGB(42, 44, 48), RGB(112, 118, 122), RGB(160, 146, 98), RGB(66, 80, 72), RGB(86, 90, 96) }
  local function car(B, x, z, yaw, col)
    col = col or CARS[(floor(abs(x * 13 + z * 7)) % #CARS) + 1]
    local o = CF(x, 0, z) * CFrame.Angles(0, yaw or 0, 0)
    P(B, V(1.3, 0.45, 2.9), o * CF(0, 0.4, 0), col, MAT.SmoothPlastic)
    P(B, V(1.16, 0.42, 1.5), o * CF(0, 0.82, 0.15), col:Lerp(RGB(0, 0, 0), 0.1), MAT.SmoothPlastic)
    local g = P(B, V(1.18, 0.3, 1.3), o * CF(0, 0.84, 0.15), RGB(40, 52, 58), MAT.Glass)
    g.CastShadow = false
  end
  local function jeep(B, x, z, yaw)
    local o = CF(x, 0, z) * CFrame.Angles(0, yaw or 0, 0)
    P(B, V(1.4, 0.7, 2.7), o * CF(0, 0.65, 0), B.pal.camo, MAT.Metal)
    P(B, V(1.3, 0.5, 1.2), o * CF(0, 1.2, 0.3), B.pal.camo:Lerp(RGB(0, 0, 0), 0.15), MAT.Fabric)
    for _, sx in ipairs({ -0.62, 0.62 }) do
      for _, sz3 in ipairs({ -0.9, 0.9 }) do P(B, V(0.3, 0.6, 0.6), o * CF(sx, 0.3, sz3), RGB(30, 30, 30), MAT.Rubber, CYL) end
    end
  end
  local function tankV(B, x, z, dia, h, col)
    cylY(B, h, dia, x, h / 2, z, col or RGB(214, 212, 206), MAT.Metal)
    ball(B, dia, dia * 0.3, dia, x, h, z, col or RGB(214, 212, 206), MAT.Metal)
    cylY(B, 0.18, dia + 0.06, x, h * 0.66, z, B.pal.trim, MAT.SmoothPlastic)
    -- 爬梯
    box(B, 0.4, h, 0.06, x, h / 2, z + dia / 2 + 0.05, RGB(80, 80, 80), MAT.DiamondPlate)
  end
  local function chimney(B, x, z, dia, h, banded)
    cylY(B, h, dia, x, h / 2, z, banded and RGB(214, 212, 206) or B.pal.brick, banded and MAT.Concrete or MAT.Brick)
    if banded then
      for k = 1, 3 do cylY(B, h * 0.07, dia + 0.04, x, h * (0.55 + k * 0.13), z, RGB(176, 58, 48), MAT.SmoothPlastic) end
    end
    cylY(B, 0.3, dia + 0.12, x, h, z, RGB(50, 48, 46), MAT.Metal)
  end
  local function steam(part, rate, col)
    local pe = Instance.new("ParticleEmitter")
    pe.Texture = "rbxasset://textures/particles/smoke_main.dds"
    pe.Rate = rate or 3
    pe.Lifetime = NumberRange.new(3, 5)
    pe.Speed = NumberRange.new(2, 3.5)
    pe.SpreadAngle = Vector2.new(10, 10)
    pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.4), NumberSequenceKeypoint.new(1, 6) })
    pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.55), NumberSequenceKeypoint.new(1, 1) })
    pe.Color = ColorSequence.new(col or RGB(236, 236, 232))
    pe.Acceleration = V(0.6, 0.8, 0)
    pe.EmissionDirection = Enum.NormalId.Top
    pe.Parent = part
    return pe
  end
  local function dish(B, x, y, z, dia, yaw, tilt, grp)
    local o = CF(x, y, z) * CFrame.Angles(0, yaw or 0, 0) * CFrame.Angles(tilt or 0.6, 0, 0)
    P(B, V(dia * 0.16, dia, dia), o * CFrame.Angles(0, 0, pi / 2), RGB(222, 222, 218), MAT.SmoothPlastic, CYL, grp)
    P(B, V(0.1, 0.1, dia * 0.55), o * CF(0, 0, -dia * 0.28), RGB(80, 80, 80), MAT.Metal, nil, grp)
  end
  local function flag(B, x, z, h, col)
    box(B, 0.14, h, 0.14, x, h / 2, z, RGB(206, 206, 202), MAT.Metal)
    local f = box(B, 2.2, 1.3, 0.06, x + 1.15, h - 0.8, z, col or B.ncol, MAT.Fabric)
    f.CastShadow = false
    B.flag = f
    return f
  end
  local function sandbags(B, x0, z0, x1, z1, h)
    local a, b = V(x0, 0, z0), V(x1, 0, z1)
    local L = (b - a).Magnitude
    local n = max(1, floor(L / 1.3))
    for r = 0, floor((h or 0.7) / 0.35) - 1 do
      for k = 0, n - 1 do
        local p = a:Lerp(b, (k + 0.5 + (r % 2) * 0.5) / (n + 0.5))
        P(B, V(1.2, 0.36, 0.62), CFrame.lookAt(p + V(0, 0.18 + r * 0.34, 0), b + V(0, 0.18 + r * 0.34, 0)) * ALONG_Z, RGB(172, 154, 112):Lerp(RGB(150, 132, 94), (k % 3) / 3), MAT.Fabric)
      end
    end
  end
  local function slab(B, Wd, Dd, col, mat)
    box(B, Wd - 0.4, 4, Dd - 0.4, 0, -1.75, 0, col or B.pal.slab, mat or MAT.Concrete)
    -- 地坪上的白线（停车 / 车道）
  end
  local function apron(B, x, z, w, d, col)
    box(B, w, 0.1, d, x, 0.3, z, col or RGB(70, 70, 72), MAT.Asphalt)
  end
  -- 施工中的脚手架（Blds.lua 升起时显示、完工收掉）
  function Art.scaffold(B, Wd, Dd, H)
    local list = {}
    local col = RGB(196, 166, 72)
    local hw, hd = Wd / 2 - 0.4, Dd / 2 - 0.4
    for _, sx in ipairs({ -1, 1 }) do
      for _, sz3 in ipairs({ -1, 1 }) do
        local p = P(B, V(0.16, H, 0.16), CF(sx * hw, H / 2, sz3 * hd), col, MAT.Metal, nil, "scaf")
        list[#list + 1] = p
      end
    end
    for k = 1, max(1, floor(H / 2.6)) do
      local y = k * 2.6
      for _, sz3 in ipairs({ -1, 1 }) do list[#list + 1] = P(B, V(Wd - 0.8, 0.12, 0.12), CF(0, y, sz3 * hd), col, MAT.Metal, nil, "scaf") end
      for _, sx in ipairs({ -1, 1 }) do list[#list + 1] = P(B, V(0.12, 0.12, Dd - 0.8), CF(sx * hw, y, 0), col, MAT.Metal, nil, "scaf") end
      list[#list + 1] = P(B, V(Wd - 0.6, 0.08, 1.0), CF(0, y - 0.05, hd + 0.4), RGB(120, 96, 62), MAT.WoodPlanks, nil, "scaf")
    end
    -- 大一点的建筑：一台塔吊
    if Wd >= 20 then
      local x0 = -hw - 2
      list[#list + 1] = P(B, V(0.5, H + 8, 0.5), CF(x0, (H + 8) / 2, -hd), RGB(192, 160, 74), MAT.Metal, nil, "scaf")
      list[#list + 1] = P(B, V(Wd * 0.9, 0.4, 0.4), CF(x0 + Wd * 0.35, H + 8, -hd), RGB(192, 160, 74), MAT.Metal, nil, "scaf")
      list[#list + 1] = P(B, V(1.4, 0.9, 0.9), CF(x0 - 1.4, H + 7.6, -hd), RGB(110, 110, 110), MAT.Concrete, nil, "scaf")
    end
    return list
  end

  ---------------------------------------------------------------- 各种建筑

  local BUILD = {}
  Art.BUILD = BUILD

  -- 指挥中心
  BUILD.hq = function(B, W, Dd)
    local p = B.pal
    slab(B, W, Dd)
    apron(B, 0, 10.5, 24, 8)
    if B.camp == "east" then
      -- 华约：对称的大楼、中间带尖顶的塔、门廊柱子
      box(B, 24, 8, 13, 0, 4, -3, p.plaster, MAT.Plaster)
      for _, f in ipairs({ { "f", 0, 3.5 } }) do facade(B, f[1], -7.5, f[3], 8.5, 0.4, 3, 2.5, 4, { wall = p.plaster, mat = MAT.Plaster }) facade(B, f[1], 7.5, f[3], 8.5, 0.4, 3, 2.5, 4, { wall = p.plaster, mat = MAT.Plaster }) end
      facade(B, "l", -12, -3, 12, 0.4, 3, 2.5, 5, { wall = p.plaster, mat = MAT.Plaster })
      facade(B, "r", 12, -3, 12, 0.4, 3, 2.5, 5, { wall = p.plaster, mat = MAT.Plaster })
      roofFlat(B, 0, -3, 24, 13, 8, { roof = p.roof, bare = true })
      -- 中间的塔
      box(B, 7, 14, 7, 0, 7, -3, p.plaster, MAT.Plaster)
      facade(B, "f", 0, 0.5, 6, 8, 2, 2.6, 3, { wall = p.plaster, mat = MAT.Plaster })
      box(B, 5, 3, 5, 0, 15.5, -3, p.plaster:Lerp(RGB(255, 255, 255), 0.1), MAT.Plaster)
      box(B, 3.4, 2.2, 3.4, 0, 18.1, -3, p.trim, MAT.Metal)
      P(B, V(1.6, 5, 1.6), CF(0, 21.6, -3), p.accent, MAT.Metal, "wedge")
      box(B, 0.3, 3.5, 0.3, 0, 24.5, -3, p.accent, MAT.Metal)
      -- 门廊：六根柱子、三角楣
      for k = -2.5, 2.5 do box(B, 0.7, 6, 0.7, k * 1.6, 3, 5.6, p.wall2:Lerp(RGB(255, 255, 255), 0.2), MAT.Marble) end
      box(B, 10.6, 0.8, 3.2, 0, 6.4, 5, p.plaster, MAT.Plaster)
      P(B, V(10.6, 1.8, 1.6), CF(0, 7.7, 5.8) * CFrame.Angles(0, pi, 0), p.plaster, MAT.Plaster, "wedge")
      for k = 0, 3 do box(B, 10 - k * 0.6, 0.3, 1.0, 0, 0.15 + k * 0.3, 7.4 - k * 0.5, RGB(176, 172, 164), MAT.Granite) end
      B.top, B.smokeAt = 18, V(0, 15.5, -3)
    else
      -- 北约：三层主楼（正面玻璃幕墙）+ 一侧五层的塔楼（天线、卫星锅），楼顶直升机坪
      box(B, 22, 8, 15, -3, 4, -3.5, p.wall, MAT.Concrete)
      facade(B, "f", -3, 4, 22, 0.4, 3, 2.55, 8, { wall = p.wall, sill = false })
      facade(B, "l", -14, -3.5, 15, 0.4, 3, 2.55, 5)
      facade(B, "b", -3, -11, 22, 0.4, 3, 2.55, 7)
      roofFlat(B, -3, -3.5, 22, 15, 8, { bare = true })
      box(B, 8, 0.12, 8, -6, 8.6, -4, RGB(70, 72, 74), MAT.Asphalt)
      box(B, 0.6, 0.06, 3.6, -7.2, 8.7, -4, RGB(236, 236, 230), MAT.SmoothPlastic)
      box(B, 0.6, 0.06, 3.6, -4.8, 8.7, -4, RGB(236, 236, 230), MAT.SmoothPlastic)
      box(B, 2.4, 0.06, 0.6, -6, 8.7, -4, RGB(236, 236, 230), MAT.SmoothPlastic)
      -- 塔楼
      box(B, 8, 14, 9, 11, 7, -5, p.wall2, MAT.Concrete)
      facade(B, "f", 11, -0.5, 8, 0.4, 5, 2.6, 3, { wall = p.wall2 })
      facade(B, "r", 15, -5, 9, 0.4, 5, 2.6, 3, { wall = p.wall2 })
      roofFlat(B, 11, -5, 8, 9, 14, { bare = true })
      box(B, 0.4, 9, 0.4, 12, 18.5, -6, p.metal, MAT.Metal)
      for k = 0, 3 do box(B, 2.4 - k * 0.45, 0.14, 0.14, 12, 15.5 + k * 1.8, -6, p.metal, MAT.Metal) end
      dish(B, 9.5, 15.2, -3, 2.4, 0.6, 0.7)
      dish(B, 9.2, 15.0, -7.5, 1.8, -0.8, 0.8)
      -- 门：雨棚、玻璃门
      box(B, 7, 0.4, 2.6, -3, 3.2, 5.5, p.roof, MAT.Metal)
      for _, x in ipairs({ -6, 0 }) do box(B, 0.3, 3.2, 0.3, x, 1.6, 6.6, p.metal, MAT.Metal) end
      B.top, B.smokeAt = 14, V(11, 14.4, -5)
    end
    flag(B, -13.5, 13.5, 8, B.ncol)
    flag(B, -11, 13.5, 8, B.ncol)
    jeep(B, 6, 11, 0.2)
    jeep(B, 9.5, 11.5, -0.1)
    for _, x in ipairs({ -15, 15 }) do lamp(B, x, 14.5, 4.2) end
    for k = -3, 3 do box(B, 0.12, 0.06, 4, k * 3.4 + 3, 0.38, 10.5, RGB(226, 226, 220), MAT.SmoothPlastic) end
  end

  -- 发电厂：厂房 + 冷却塔 + 烟囱 + 变压器场
  BUILD.power = function(B, W, Dd)
    local p = B.pal
    slab(B, W, Dd)
    local brick = B.camp == "east"
    box(B, 8, 6, 11, -3.4, 3, -1, brick and p.brick or p.wall, brick and MAT.Brick or MAT.Concrete)
    facade(B, "l", -7.4, -1, 11, 0.4, 2, 2.8, 4, { wall = brick and p.brick or p.wall, mat = brick and MAT.Brick or MAT.Concrete })
    facade(B, "f", -3.4, 4.5, 8, 0.4, 2, 2.8, 3, { wall = brick and p.brick or p.wall, mat = brick and MAT.Brick or MAT.Concrete })
    roofGable(B, -3.4, -1, 8, 11, 6, 1.6, p.roof, "z", MAT.CorrodedMetal)
    -- 冷却塔：上下粗中间细
    local cx, cz = 4.2, -2.6
    for k, d in ipairs({ 5.2, 4.6, 4.2, 4.0, 4.2, 4.5 }) do cylY(B, 1.55, d, cx, 0.8 + (k - 1) * 1.5, cz, RGB(206, 204, 198), MAT.Concrete) end
    local top = cylY(B, 0.2, 4.0, cx, 9.7, cz, RGB(60, 60, 60), MAT.Concrete)
    steam(top, 4)
    chimney(B, 5.6, 4.4, 1.2, 11, true)
    -- 变压器场：围栏、变压器、绝缘子、门架
    fence(B, -7.6, 6.6, -1, 6.6, 1.4)
    for k = 0, 1 do
      box(B, 1.8, 1.6, 1.5, -6 + k * 3, 0.85, 5.6, p.metal, MAT.Metal)
      for j = -1, 1 do cylY(B, 1.1, 0.22, -6 + k * 3 + j * 0.5, 2.2, 5.6, RGB(150, 92, 74), MAT.CeramicTiles) end
    end
    box(B, 0.25, 6, 0.25, 1, 3, 6.8, p.metal, MAT.Metal)
    box(B, 0.25, 6, 0.25, -7, 3, 6.8, p.metal, MAT.Metal)
    box(B, 8.2, 0.25, 0.25, -3, 5.9, 6.8, p.metal, MAT.Metal)
    light(B, -3.4, 6.4, 4.6, 12, 1.3)
    B.top, B.smokeAt = 7.6, V(-3.4, 6.6, -1)
  end
  -- 光伏电站：五排朝南（+Z，太阳那边）倾斜的深蓝板子（铝框、电池片分格线）、支架、逆变器小屋、变压器、围栏
  BUILD.solar = function(B, W, Dd)
    local p = B.pal
    box(B, W - 0.4, 0.3, Dd - 0.4, 0, 0.05, 0, RGB(128, 120, 98), MAT.Pebble)
    local TILT = CFrame.Angles(math.rad(26), 0, 0)
    for r = 0, 4 do
      local z = -5.6 + r * 2.75
      for _, x in ipairs({ -3.5, 3.5 }) do
        local o = CF(x, 1.15, z) * TILT
        local pnl = P(B, V(6.4, 0.1, 2.3), o, RGB(30, 44, 74), MAT.Glass)
        pnl.Reflectance = 0.3
        pnl.CastShadow = true
        P(B, V(6.56, 0.06, 2.42), o * CF(0, -0.06, 0), RGB(196, 198, 200), MAT.Metal)
        -- 电池片的分格线（两条横的、三条竖的）
        for _, cz in ipairs({ -0.4, 0.4 }) do P(B, V(6.3, 0.02, 0.05), o * CF(0, 0.06, cz), RGB(120, 136, 160), MAT.SmoothPlastic) end
        for _, cx in ipairs({ -1.6, 0, 1.6 }) do P(B, V(0.05, 0.02, 2.2), o * CF(cx, 0.06, 0), RGB(120, 136, 160), MAT.SmoothPlastic) end
        -- 支架：前低后高
        for _, sx in ipairs({ -2.6, 2.6 }) do
          box(B, 0.14, 0.75, 0.14, x + sx, 0.45, z + 0.75, p.metal, MAT.Metal)
          box(B, 0.14, 1.65, 0.14, x + sx, 0.9, z - 0.75, p.metal, MAT.Metal)
        end
      end
    end
    -- 逆变器小屋、变压器、电缆槽
    box(B, 2.2, 1.8, 1.6, 6.0, 0.9, 7.0, RGB(214, 214, 208), MAT.Metal)
    box(B, 2.3, 0.12, 1.7, 6.0, 1.86, 7.0, p.dark, MAT.Metal)
    door(B, 5.6, 0, 7.82, 0.8, 1.5, p.door)
    box(B, 1.2, 1.3, 1.0, 3.6, 0.65, 7.2, RGB(96, 104, 96), MAT.Metal)
    for k = -1, 1 do cylY(B, 0.9, 0.22, 3.6 + k * 0.35, 1.7, 7.2, RGB(150, 110, 70), MAT.SmoothPlastic) end
    box(B, 0.4, 0.14, 13, -7.0, 0.3, 0, RGB(110, 112, 110), MAT.Metal)
    fence(B, -7.6, 7.6, 2.0, 7.6, 1.2)
    fence(B, -7.6, -7.6, 7.6, -7.6, 1.2)
    lamp(B, 7.2, 5.2, 3.2)
    B.top, B.smokeAt = 2, V(6.0, 1.9, 7.0)
  end
  -- 核电站：安全壳（圆柱 + 半球顶）、汽轮机厂房、两座大冷却塔
  BUILD.nuclear = function(B, W, Dd)
    local p = B.pal
    slab(B, W, Dd)
    cylY(B, 9, 8, -5, 4.5, -4, RGB(214, 212, 206), MAT.Concrete)
    ball(B, 8, 6, 8, -5, 9, -4, RGB(214, 212, 206), MAT.Concrete)
    cylY(B, 0.4, 8.1, -5, 8.4, -4, p.trim, MAT.SmoothPlastic)
    box(B, 9, 5, 6, -4, 2.5, 6, p.wall, MAT.Concrete)
    facade(B, "f", -4, 9, 9, 0.4, 2, 2.4, 4)
    roofFlat(B, -4, 6, 9, 6, 5, { bare = true })
    for k, cz in ipairs({ -5.5, 5 }) do
      local cx = 6.5
      for j, d in ipairs({ 7.0, 6.2, 5.6, 5.3, 5.6, 6.0 }) do cylY(B, 2.0, d, cx, 1 + (j - 1) * 1.95, cz, RGB(208, 206, 200), MAT.Concrete) end
      local t = cylY(B, 0.2, 5.4, cx, 12.6, cz, RGB(60, 60, 60), MAT.Concrete)
      steam(t, 6)
    end
    -- 警示黄条、围栏
    stripes(B, -4, 0.36, 9.8, 9, 9, "x")
    fence(B, -11.6, 11.4, 11.6, 11.4, 1.6)
    light(B, -4, 5.6, 9.4, 14, 1.4)
    B.top, B.smokeAt = 12, V(-5, 10, -4)
  end
  -- 精炼厂：储罐、分馏塔、火炬、管廊、卸货口
  BUILD.refinery = function(B, W, Dd)
    local p = B.pal
    slab(B, W, Dd)
    box(B, 9, 5, 7, -6, 2.5, -6.5, p.wall, MAT.Concrete)
    facade(B, "f", -6, -3, 9, 0.4, 2, 2.4, 4)
    roofFlat(B, -6, -6.5, 9, 7, 5)
    for k, z in ipairs({ -7.5, -1.5, 4.5 }) do tankV(B, 7.4, z, 5, 4.4 + (k % 2) * 0.6) end
    -- 分馏塔两座（带平台）
    for k, x in ipairs({ -0.6, 1.8 }) do
      cylY(B, 11 + k, 1.5 - k * 0.2, x, (11 + k) / 2, -7, p.metal, MAT.Metal)
      for j = 1, 3 do cylY(B, 0.12, 2.3, x, j * 3.2, -7, RGB(70, 70, 70), MAT.DiamondPlate) end
    end
    -- 火炬
    cylY(B, 15, 0.5, -10.5, 7.5, -10.5, p.metal, MAT.Metal)
    local fl = ball(B, 0.9, 1.6, 0.9, -10.5, 15.4, -10.5, RGB(255, 150, 60), MAT.Neon)
    fl.CastShadow = false
    local fire = Instance.new("Fire")
    fire.Size, fire.Heat = 2.4, 7
    fire.Parent = fl
    local fll = Instance.new("PointLight")
    fll.Range, fll.Brightness, fll.Color = 16, 1.3, RGB(255, 160, 80)
    fll.Parent = fl
    -- 管廊
    for _, y in ipairs({ 3.6, 4.2 }) do pipe(B, V(-10, y, -2), V(9, y, -2), 0.36, (y > 4) and p.accent or RGB(130, 130, 126)) end
    for _, x in ipairs({ -9, -3, 3, 8 }) do box(B, 0.3, 4.4, 0.3, x, 2.2, -2, RGB(70, 70, 70), MAT.Metal) end
    pipe(B, V(1.8, 4.2, -7), V(1.8, 4.2, -2), 0.3, RGB(130, 130, 126))
    -- 卸货口：漏斗、传送带、黄黑条
    box(B, 6, 2.4, 3, -2, 1.2, 9.4, p.wall2, MAT.Concrete)
    P(B, V(5, 1.8, 2.8), CF(-2, 3.2, 9.4) * CFrame.Angles(0, pi, 0), p.dark, MAT.Metal, "wedge")
    P(B, V(1.3, 0.4, 9), CF(-2, 2.6, 4.6) * CFrame.Angles(math.rad(12), 0, 0), RGB(40, 40, 42), MAT.Rubber)
    stripes(B, -2, 0.38, 11.4, 6, 6, "x")
    light(B, -2, 4.4, 11, 12, 1.4)
    lamp(B, 10.5, 10.5, 4)
    B.top, B.smokeAt = 5.4, V(-6, 5.6, -6.5)
  end
  -- 炼油厂：三座裂化塔、两个球罐、管廊、火炬
  BUILD.oilplant = function(B, W, Dd)
    local p = B.pal
    slab(B, W, Dd)
    for k, x in ipairs({ -8, -5.5, -3 }) do
      local h = 9 + k * 1.5
      cylY(B, h, 1.3, x, h / 2, -3, p.metal, MAT.Metal)
      for j = 1, floor(h / 3) do cylY(B, 0.12, 2.0, x, j * 3, -3, RGB(70, 70, 70), MAT.DiamondPlate) end
    end
    for _, x in ipairs({ 3, 8 }) do
      ball(B, 4.2, 4.2, 4.2, x, 3.4, -2.6, RGB(226, 226, 220), MAT.Metal)
      for _, s in ipairs({ -1, 1 }) do
        for _, t in ipairs({ -1, 1 }) do box(B, 0.25, 1.6, 0.25, x + s * 1.4, 0.8, -2.6 + t * 1.4, RGB(80, 80, 80), MAT.Metal) end
      end
    end
    for _, y in ipairs({ 2.6, 3.2 }) do pipe(B, V(-10, y, 3), V(10, y, 3), 0.32, RGB(140, 138, 132)) end
    pipe(B, V(-8, 6, -3), V(-8, 2.6, 3), 0.26, p.accent)
    box(B, 6, 3, 3.4, 6, 1.5, 5.2, p.wall, MAT.Concrete)
    facade(B, "f", 6, 6.9, 6, 0.4, 1, 2.6, 3)
    cylY(B, 11, 0.45, 9.8, 5.5, 6.8, p.metal, MAT.Metal)
    local fl = ball(B, 0.7, 1.2, 0.7, 9.8, 11.3, 6.8, RGB(255, 150, 60), MAT.Neon)
    fl.CastShadow = false
    local f = Instance.new("Fire")
    f.Size, f.Heat = 1.8, 6
    f.Parent = fl
    B.top, B.smokeAt = 6, V(-5.5, 9, -3)
  end
  -- 商业区：一条街的三间铺子（不同颜色、雨棚、招牌），楼上住人
  BUILD.market = function(B, W, Dd)
    local p = B.pal
    slab(B, W, Dd, RGB(160, 156, 148), MAT.Pavement)
    local x0 = -W / 2 + 0.6
    local widths = { 7.4, 7.4, 7.4 }
    for k, wd in ipairs(widths) do
      local cx = x0 + wd / 2
      local fl = 2 + floor(rnd(B, 30 + k) * 2)
      local H = fl * 2.4
      local col = CIV[(floor(rnd(B, 40 + k) * #CIV) % #CIV) + 1]
      box(B, wd, H, 10, cx, H / 2, -2.5, col, MAT.Plaster)
      facade(B, "f", cx, 2.5, wd, 0, fl, 2.4, 3, { wall = col, mat = MAT.Plaster, shop = true, band = col:Lerp(RGB(0, 0, 0), 0.25) })
      roofFlat(B, cx, -2.5, wd, 10, H, { roof = RGB(98, 94, 90), parapet = col:Lerp(RGB(0, 0, 0), 0.1) })
      local awn = AWN[(k + floor(rnd(B, 50) * 5)) % #AWN + 1]
      P(B, V(wd - 0.6, 0.12, 2.0), CF(cx, 2.3, 3.5) * CFrame.Angles(math.rad(-15), 0, 0), awn, MAT.Fabric)
      sign(B, SIGNS[(floor(rnd(B, 60 + k) * #SIGNS) % #SIGNS) + 1], cx, 2.95, 2.62, wd * 0.6, 0.7, RGB(236, 232, 220), RGB(52, 46, 40))
      x0 += wd + 0.2
    end
    for _, x in ipairs({ -9, 0, 9 }) do lamp(B, x, 6.8, 3.6) end
    car(B, -5, 6.6, pi / 2)
    car(B, 5.5, 6.6, pi / 2)
    B.top, B.smokeAt, B.lit = 7, V(0, 6, -2.5), 0.7
  end
  -- 银行：大理石、柱廊、三角楣、台阶
  BUILD.bank = function(B, W, Dd)
    local p = B.pal
    slab(B, W, Dd, RGB(170, 166, 160), MAT.Granite)
    local col = RGB(222, 216, 204)
    box(B, 13, 7, 9, 0, 3.5, -2.5, col, MAT.Limestone)
    facade(B, "l", -6.5, -2.5, 9, 0.6, 2, 3, 3, { wall = col, mat = MAT.Limestone })
    facade(B, "r", 6.5, -2.5, 9, 0.6, 2, 3, 3, { wall = col, mat = MAT.Limestone })
    for k = -2.5, 2.5 do cylY(B, 6, 0.8, k * 2.2, 3.4, 3.4, RGB(236, 232, 222), MAT.Marble) end
    box(B, 13.4, 0.9, 3.4, 0, 6.8, 3, col, MAT.Limestone)
    P(B, V(13.4, 2.0, 1.7), CF(0, 8.25, 3.9) * CFrame.Angles(0, pi, 0), col, MAT.Limestone, "wedge")
    P(B, V(13.4, 2.0, 1.7), CF(0, 8.25, 2.2), col, MAT.Limestone, "wedge")
    for k = 0, 3 do box(B, 12.6 - k * 0.5, 0.3, 1.1, 0, 0.15 + k * 0.3, 6.2 - k * 0.55, RGB(200, 196, 188), MAT.Marble) end
    roofFlat(B, 0, -2.5, 13, 9, 7, { bare = true, roof = RGB(120, 118, 112) })
    door(B, 0, 0.6, 1.95, 2.4, 3.6, RGB(70, 52, 36))
    sign(B, "银 行", 0, 7.0, 4.72, 6, 0.6, col, RGB(120, 96, 50))
    B.top, B.smokeAt, B.lit = 9, V(0, 7.6, -2.5), 0.5
  end

  -- 城市：平房区（两三栋小屋、院子、篱笆、树）
  BUILD.house = function(B, W, Dd)
    local p = B.pal
    box(B, W - 0.4, 0.3, Dd - 0.4, 0, 0.05, 0, RGB(84, 98, 60), MAT.Grass)
    local spots = { { -3.6, -2.6 }, { 3.6, -2.6 }, { -0.2, 4.2 } }
    local n = 2 + floor(rnd(B, 70) * 2)
    for k = 1, n do
      local s = spots[k]
      local col = CIV[(floor(rnd(B, 71 + k) * #CIV) % #CIV) + 1]
      local roof = ROOFS[(floor(rnd(B, 81 + k) * #ROOFS) % #ROOFS) + 1]
      local wd, dd = 5.2, 4.2
      local H = (rnd(B, 90 + k) > 0.55) and 4.6 or 2.5
      box(B, wd, H, dd, s[1], H / 2, s[2], col, MAT.Plaster)
      for f = 0, floor(H / 2.3) - 1 do
        glass(B, 1.0, 1.0, 0.1, s[1] - 1.4, f * 2.3 + 1.4, s[2] + dd / 2 + 0.05)
        glass(B, 1.0, 1.0, 0.1, s[1] + 1.4, f * 2.3 + 1.4, s[2] + dd / 2 + 0.05)
        glass(B, 0.1, 1.0, 1.0, s[1] - wd / 2 - 0.05, f * 2.3 + 1.4, s[2])
      end
      door(B, s[1], 0.1, s[2] + dd / 2, 0.9, 1.8, RGB(96, 64, 44))
      roofGable(B, s[1], s[2], wd, dd, H, 1.8, roof, "x")
      box(B, 0.6, 1.6, 0.6, s[1] + 1.4, H + 1.3, s[2] - 0.8, col:Lerp(RGB(0, 0, 0), 0.3), MAT.Brick)
    end
    -- 篱笆、树
    for _, z in ipairs({ -7.4, 7.4 }) do
      for k = -3, 3 do box(B, 0.12, 0.8, 0.12, k * 2.3, 0.4, z, RGB(220, 214, 200), MAT.WoodPlanks) end
      box(B, W - 1, 0.1, 0.08, 0, 0.62, z, RGB(220, 214, 200), MAT.WoodPlanks)
    end
    tree(B, 5.6, 5.4, 0.8)
    tree(B, -6, 5.8, 0.7)
    car(B, 4.5, 3.4, 0.1)
    B.top, B.smokeAt, B.lit = 5, V(-3.6, 4, -2.6), 0.55
  end
  -- 公寓楼：北约浅色带阳台、华约预制板楼（板缝）
  BUILD.housing = function(B, W, Dd)
    local p = B.pal
    slab(B, W, Dd, RGB(150, 146, 140), MAT.Pavement)
    local fl = 5 + floor(rnd(B, 100) * 2)
    local fh = 2.3
    local H = fl * fh + 0.4
    local col = (B.camp == "east") and p.plaster or p.wall:Lerp(CIV[(B.seed % #CIV) + 1], 0.35)
    local mat = (B.camp == "east") and MAT.Plaster or MAT.Concrete
    box(B, 12, H, 9.5, 0, H / 2, -1, col, mat)
    facade(B, "f", 0, 3.75, 12, 0.4, fl, fh, 4, { wall = col, mat = mat })
    facade(B, "b", 0, -5.75, 12, 0.4, fl, fh, 4, { wall = col, mat = mat })
    facade(B, "l", -6, -1, 9.5, 0.4, fl, fh, 3, { wall = col, mat = mat, sill = false })
    facade(B, "r", 6, -1, 9.5, 0.4, fl, fh, 3, { wall = col, mat = mat, sill = false })
    if B.camp == "east" then
      -- 预制板的缝：每层一条横缝、每两扇一条竖缝
      for f = 1, fl - 1 do box(B, 12.1, 0.06, 0.06, 0, 0.4 + f * fh, 3.92, col:Lerp(RGB(0, 0, 0), 0.25), MAT.Plaster) end
      for k = -1, 1 do box(B, 0.06, H - 0.4, 0.06, k * 3, H / 2 + 0.2, 3.92, col:Lerp(RGB(0, 0, 0), 0.25), MAT.Plaster) end
    else
      -- 阳台：每层两个（板 + 栏杆）
      for f = 1, fl - 1 do
        for _, x in ipairs({ -3, 3 }) do
          box(B, 2.8, 0.18, 1.2, x, 0.4 + f * fh, 4.4, col:Lerp(RGB(255, 255, 255), 0.25), MAT.Concrete)
          local g = box(B, 2.8, 0.8, 0.06, x, 0.85 + f * fh, 4.98, RGB(80, 86, 88), MAT.Glass)
          g.Transparency = 0.4
        end
      end
    end
    roofFlat(B, 0, -1, 12, 9.5, H)
    door(B, 0, 0.4, 3.85, 1.6, 2.0, B.pal.door)
    box(B, 3.2, 0.2, 1.4, 0, 2.6, 4.5, p.roof, MAT.Concrete)
    lamp(B, 6.8, 6.6, 3.4)
    car(B, -4, 6.4, pi / 2)
    B.top, B.smokeAt, B.lit = H, V(0, H + 0.4, -1), 0.6
  end
  -- 高层住宅：十几层的塔楼（底座 + 塔身 + 顶部）
  BUILD.tower = function(B, W, Dd)
    local p = B.pal
    slab(B, W, Dd, RGB(150, 146, 140), MAT.Pavement)
    local fl = 12 + floor(rnd(B, 110) * 3)
    local fh = 2.25
    local H = fl * fh + 2.2
    local col = (B.camp == "east") and p.plaster:Lerp(RGB(255, 255, 255), 0.1) or RGB(226, 224, 218)
    local mat = (B.camp == "east") and MAT.Plaster or MAT.Concrete
    -- 底座两层商铺
    box(B, 13.2, 4.6, 12, 0, 2.3, 0, p.wall2, MAT.Concrete)
    facade(B, "f", 0, 6, 13.2, 0, 2, 2.3, 5, { wall = p.wall2, shop = true })
    -- 塔身
    box(B, 9.4, H - 4.6, 9, 0, 4.6 + (H - 4.6) / 2, -0.5, col, mat)
    for _, f in ipairs({ { "f", 0, 4 }, { "b", 0, -5 } }) do facade(B, f[1], f[2], f[3], 9.4, 4.6, fl - 2, fh, 4, { wall = col, mat = mat }) end
    facade(B, "l", -4.7, -0.5, 9, 4.6, fl - 2, fh, 3, { wall = col, mat = mat, sill = false })
    facade(B, "r", 4.7, -0.5, 9, 4.6, fl - 2, fh, 3, { wall = col, mat = mat, sill = false })
    -- 每三层一圈阳台线
    for f = 3, fl - 2, 3 do box(B, 9.9, 0.2, 9.5, 0, 4.6 + f * fh, -0.5, col:Lerp(RGB(0, 0, 0), 0.12), mat) end
    roofFlat(B, 0, -0.5, 9.4, 9, H)
    box(B, 4, 2.4, 4, 0, H + 1.5, -1, p.wall2, MAT.Concrete)
    box(B, 0.2, 5, 0.2, 1, H + 4.6, -1, RGB(80, 80, 80), MAT.Metal)
    local beacon = ball(B, 0.4, 0.4, 0.4, 1, H + 7.2, -1, RGB(220, 60, 50), MAT.Neon)
    beacon.CastShadow = false
    B.top, B.smokeAt, B.lit = H, V(0, H + 0.4, -0.5), 0.55
  end
  -- 医院：白楼、楼顶停机坪、救护车、绿十字招牌
  BUILD.hospital = function(B, W, Dd)
    local p = B.pal
    slab(B, W, Dd, RGB(170, 168, 162), MAT.Pavement)
    local col = RGB(236, 236, 232)
    box(B, 20, 7.2, 9, 0, 3.6, -2.5, col, MAT.Plaster)
    facade(B, "f", 0, 2, 20, 0.4, 3, 2.3, 8, { wall = col, mat = MAT.Plaster, band = RGB(120, 160, 130) })
    facade(B, "b", 0, -7, 20, 0.4, 3, 2.3, 8, { wall = col, mat = MAT.Plaster })
    roofFlat(B, 0, -2.5, 20, 9, 7.2, { bare = true })
    box(B, 6, 0.12, 6, 5, 7.6, -2.5, RGB(70, 72, 74), MAT.Asphalt)
    ball(B, 5, 0.06, 5, 5, 7.7, -2.5, RGB(236, 236, 230), MAT.SmoothPlastic)
    box(B, 0.5, 0.08, 2.6, 4.2, 7.72, -2.5, RGB(60, 150, 90), MAT.SmoothPlastic)
    box(B, 0.5, 0.08, 2.6, 5.8, 7.72, -2.5, RGB(60, 150, 90), MAT.SmoothPlastic)
    box(B, 1.6, 0.08, 0.5, 5, 7.72, -2.5, RGB(60, 150, 90), MAT.SmoothPlastic)
    -- 绿十字
    local c1 = box(B, 0.8, 2.2, 0.2, -6, 8.6, 2.1, RGB(74, 138, 98), MAT.Neon)
    local c2 = box(B, 2.2, 0.8, 0.2, -6, 8.6, 2.1, RGB(74, 138, 98), MAT.Neon)
    c1.CastShadow, c2.CastShadow = false, false
    box(B, 6, 0.4, 2.4, 0, 2.9, 3.3, RGB(120, 160, 130), MAT.Metal)
    door(B, 0, 0.4, 2.05, 3, 2.4, RGB(60, 70, 72))
    -- 救护车
    local o = CF(-6, 0, 5.4) * CFrame.Angles(0, pi / 2, 0)
    P(B, V(1.4, 1.3, 3.2), o * CF(0, 0.95, 0), RGB(240, 240, 236), MAT.SmoothPlastic)
    P(B, V(1.42, 0.25, 3.22), o * CF(0, 1.1, 0), RGB(60, 150, 90), MAT.SmoothPlastic)
    lamp(B, 9, 6.4, 3.6)
    B.top, B.smokeAt, B.lit = 8, V(0, 7.6, -2.5), 0.75
  end
  -- 大学：主楼 + 钟楼 + 草坪、小路、树
  BUILD.university = function(B, W, Dd)
    local p = B.pal
    box(B, W - 0.4, 0.3, Dd - 0.4, 0, 0.05, 0, RGB(86, 100, 62), MAT.Grass)
    local brick = p.brick
    box(B, 20, 6.6, 7, 0, 3.3, -6.5, brick, MAT.Brick)
    facade(B, "f", 0, -3, 20, 0.4, 2, 3, 7, { wall = brick, mat = MAT.Brick, band = RGB(226, 220, 206) })
    roofGable(B, 0, -6.5, 20, 7, 6.6, 2.4, RGB(84, 86, 82), "x", MAT.Slate)
    -- 钟楼
    box(B, 3.4, 13, 3.4, -7, 6.5, -6.5, brick, MAT.Brick)
    box(B, 3.8, 0.4, 3.8, -7, 13.2, -6.5, RGB(226, 220, 206), MAT.Limestone)
    local clock = cylZ(B, 0.12, 1.6, -7, 11, -4.75, RGB(240, 236, 224), MAT.SmoothPlastic)
    clock.CastShadow = false
    P(B, V(3.4, 3, 3.4), CF(-7, 14.9, -6.5), RGB(84, 86, 82), MAT.Slate, "corner")
    -- 图书馆（穹顶）
    box(B, 7, 4.4, 7, 6, 2.2, 5, RGB(226, 220, 206), MAT.Limestone)
    ball(B, 5.4, 4, 5.4, 6, 4.6, 5, RGB(120, 136, 120), MAT.Metal)
    for k = -1, 1 do cylY(B, 4, 0.5, 6 + k * 2, 2, 8.7, RGB(236, 232, 222), MAT.Marble) end
    -- 小路、树
    box(B, 2, 0.06, 12, -3, 0.25, 4, RGB(176, 164, 136), MAT.Pavement)
    box(B, 10, 0.06, 2, 2, 0.25, 9.5, RGB(176, 164, 136), MAT.Pavement)
    for _, t in ipairs({ { -9, 3 }, { -9, 8 }, { 0, 2 }, { 10, -1 } }) do tree(B, t[1], t[2], 0.9) end
    B.top, B.smokeAt, B.lit = 9, V(0, 7, -6.5), 0.6
  end

  -- 兵营：北约两座半圆拱的营房、华约红砖坡顶营房 + 岗楼；操场、旗、沙袋
  BUILD.barracks = function(B, W, Dd)
    local p = B.pal
    slab(B, W, Dd)
    if B.camp == "east" then
      box(B, 20, 4, 8, 0, 2, -3, p.brick, MAT.Brick)
      facade(B, "f", 0, 1, 20, 0, 1, 3.6, 8, { wall = p.brick, mat = MAT.Brick })
      roofGable(B, 0, -3, 20, 8, 4, 2.2, p.roof, "x", MAT.CorrodedMetal)
      door(B, 0, 0, 1.05, 1.6, 2.4, RGB(70, 80, 60))
      -- 岗楼
      for _, x in ipairs({ -10, 10 }) do
        for _, s in ipairs({ -0.7, 0.7 }) do box(B, 0.2, 5, 0.2, x + s, 2.5, 6.4, RGB(96, 80, 60), MAT.WoodPlanks) end
        box(B, 2.2, 1.4, 2.2, x, 5.6, 6.4, RGB(96, 80, 60), MAT.WoodPlanks)
        P(B, V(2.6, 1, 2.6), CF(x, 6.8, 6.4), p.roof, MAT.CorrodedMetal, "corner")
      end
    else
      quonset(B, -5.5, -2.5, 7, 11, 0.4, p.camo, p.wall2)
      quonset(B, 5.5, -2.5, 7, 11, 0.4, p.camo, p.wall2)
    end
    -- 操场白线、旗、沙袋、单杠
    box(B, 14, 0.06, 0.2, 0, 0.36, 5.2, RGB(230, 230, 224), MAT.SmoothPlastic)
    flag(B, 9.5, 5.5, 7, B.ncol)
    sandbags(B, -11, 7.2, -4, 7.2, 0.7)
    sandbags(B, 4, 7.2, 11, 7.2, 0.7)
    box(B, 0.14, 2.2, 0.14, -2, 1.1, 5.2, p.metal, MAT.Metal)
    box(B, 0.14, 2.2, 0.14, 0, 1.1, 5.2, p.metal, MAT.Metal)
    box(B, 2.2, 0.12, 0.12, -1, 2.1, 5.2, p.metal, MAT.Metal)
    light(B, 0, 4.4, 1.4, 10, 1.2)
    B.top, B.smokeAt = 6, V(0, 5, -2.5)
  end
  -- 车辆厂：锯齿屋顶（带天窗）的大厂房、两扇大门、龙门吊、烟囱、办公楼
  BUILD.factory = function(B, W, Dd)
    local p = B.pal
    slab(B, W, Dd)
    local wc = (B.camp == "east") and p.brick or p.wall2
    local wm = (B.camp == "east") and MAT.Brick or MAT.Concrete
    box(B, 24, 8, 16, -2, 4, -3, wc, wm)
    for k = 0, 4 do
      P(B, V(24, 2.2, 3.2), CF(-2, 9.1, -9.4 + k * 3.2), p.roof, MAT.CorrodedMetal, "wedge")
      glass(B, 24, 1.9, 0.12, -2, 9.0, -11.0 + k * 3.2 + 0.06)
    end
    facade(B, "l", -14, -3, 16, 1.2, 2, 3.2, 5, { wall = wc, mat = wm, sill = false })
    -- 两扇大门（黄黑框）
    for _, x in ipairs({ -8, 4 }) do
      box(B, 7, 6, 0.3, x, 3, 5.1, RGB(84, 88, 86), MAT.DiamondPlate)
      for k = 1, 5 do box(B, 7, 0.08, 0.32, x, k, 5.12, RGB(60, 62, 62), MAT.Metal) end
      box(B, 7.8, 0.5, 0.4, x, 6.3, 5.15, p.accent, MAT.SmoothPlastic)
      stripes(B, x, 0.38, 6.6, 7, 7, "x")
    end
    -- 办公楼
    box(B, 6, 6, 6, 12.5, 3, 6.5, p.wall, MAT.Concrete)
    facade(B, "f", 12.5, 9.5, 6, 0.3, 2, 2.6, 3)
    facade(B, "r", 15.5, 6.5, 6, 0.3, 2, 2.6, 3, { sill = false })
    roofFlat(B, 12.5, 6.5, 6, 6, 6)
    -- 烟囱、龙门吊
    chimney(B, 9, -9.5, 1.6, 14, false)
    for _, x in ipairs({ -12, 8 }) do box(B, 0.5, 7, 0.5, x, 3.5, 10.6, p.accent, MAT.Metal) end
    box(B, 20.6, 0.7, 0.7, -2, 7, 10.6, p.accent, MAT.Metal)
    box(B, 1.6, 0.9, 1.4, -4, 6.3, 10.6, RGB(62, 62, 62), MAT.Metal)
    pipe(B, V(-4, 5.9, 10.6), V(-4, 3.4, 10.6), 0.06, RGB(30, 30, 30))
    light(B, -8, 7, 6, 16, 1.5)
    light(B, 4, 7, 6, 16, 1.5)
    B.top, B.smokeAt = 10, V(-2, 10.4, -3)
  end
  -- 维修厂：钢架的修车棚（顶棚 + 柱子）、桥吊、工具房、油罐、维修位
  BUILD.depot = function(B, W, Dd)
    local p = B.pal
    slab(B, W, Dd)
    for _, x in ipairs({ -9, -3, 3, 9 }) do
      for _, z in ipairs({ -8, 2 }) do box(B, 0.45, 6.5, 0.45, x, 3.25, z, p.accent, MAT.Metal) end
    end
    box(B, 19.6, 0.4, 11, 0, 6.6, -3, p.roof, MAT.CorrodedMetal)
    box(B, 19, 0.5, 0.5, 0, 6.2, -8, p.metal, MAT.Metal)
    box(B, 19, 0.5, 0.5, 0, 6.2, 2, p.metal, MAT.Metal)
    box(B, 1, 0.6, 10.6, -2, 5.8, -3, p.accent, MAT.Metal)
    box(B, 1.2, 0.8, 1.2, -2, 5.2, -3, RGB(60, 60, 60), MAT.Metal)
    -- 维修位黄线
    for _, x in ipairs({ -6, 0, 6 }) do
      box(B, 0.25, 0.06, 9, x - 2.6, 0.36, -3, p.accent, MAT.SmoothPlastic)
      box(B, 0.25, 0.06, 9, x + 2.6, 0.36, -3, p.accent, MAT.SmoothPlastic)
    end
    -- 工具房、油罐、轮胎堆
    box(B, 5, 3, 4, -8, 1.5, 8, p.wall, MAT.Concrete)
    facade(B, "f", -8, 10, 5, 0.3, 1, 2.6, 2)
    roofFlat(B, -8, 8, 5, 4, 3, { bare = true })
    tankV(B, 8, 8, 2.6, 2.6, RGB(196, 64, 50))
    for k = 0, 2 do cylY(B, 0.4, 1.2, 3 + k * 0.1, 0.4 + k * 0.4, 9, RGB(34, 34, 34), MAT.Rubber) end
    light(B, 0, 6.2, -3, 16, 1.6)
    B.top, B.smokeAt = 7, V(0, 7, -3)
  end
  -- 雷达站：铁架塔 + 转的相控阵天线、方舱、发电机
  BUILD.radar = function(B, W, Dd)
    local p = B.pal
    slab(B, W, Dd)
    box(B, 5.4, 2.6, 2.6, -3.6, 1.3, 4.4, p.camo, MAT.Metal)
    facade(B, "f", -3.6, 5.7, 5.4, 0.3, 1, 2.2, 2, { wall = p.camo, mat = MAT.Metal, sill = false })
    box(B, 2.2, 1.6, 1.4, 4.6, 0.8, 5.4, RGB(84, 90, 72), MAT.Metal)
    -- 铁架塔
    for _, sx in ipairs({ -1, 1 }) do
      for _, sz3 in ipairs({ -1, 1 }) do pipe(B, V(2 + sx * 1.8, 0, -2 + sz3 * 1.8), V(2 + sx * 0.7, 9.4, -2 + sz3 * 0.7), 0.22, p.metal) end
    end
    for k = 1, 4 do
      local y = k * 2.2
      local r = 1.8 - (1.1 * y / 9.4)
      box(B, r * 2, 0.14, 0.14, 2, y, -2 + r, p.metal, MAT.Metal)
      box(B, r * 2, 0.14, 0.14, 2, y, -2 - r, p.metal, MAT.Metal)
      box(B, 0.14, 0.14, r * 2, 2 + r, y, -2, p.metal, MAT.Metal)
      box(B, 0.14, 0.14, r * 2, 2 - r, y, -2, p.metal, MAT.Metal)
    end
    -- 转的天线（桁架 + 反射面 + 馈源）
    local hub = CF(2, 9.8, -2)
    B.spinPiv = hub
    P(B, V(0.7, 0.8, 0.7), hub, p.dark, MAT.Metal, CYL, "spin")
    P(B, V(7.2, 2.6, 0.25), hub * CF(0, 1.2, 0.5) * CFrame.Angles(math.rad(-12), 0, 0), RGB(214, 214, 210), MAT.Metal, nil, "spin")
    P(B, V(7.4, 0.2, 0.2), hub * CF(0, 0.2, 0.2), p.metal, MAT.Metal, nil, "spin")
    P(B, V(0.16, 0.16, 2.2), hub * CF(0, 1.2, -0.7), p.dark, MAT.Metal, nil, "spin")
    light(B, 2, 9.4, -2, 8, 0.8)
    B.top, B.smokeAt = 3, V(-3.6, 2.8, 4.4)
  end
  -- 直升机坪：坪面、H、边灯、小机库（北约半圆拱）、风向袋、加油车
  BUILD.helipad = function(B, W, Dd)
    local p = B.pal
    box(B, W - 1, 1.2, Dd - 1, 0, -0.2, 0, p.slab, MAT.Concrete)
    box(B, 11, 0.06, 11, -0.6, 0.42, -0.4, RGB(84, 86, 84), MAT.Asphalt)
    box(B, 0.6, 0.06, 5, -2.2, 0.47, -0.4, RGB(236, 236, 230), MAT.SmoothPlastic)
    box(B, 0.6, 0.06, 5, 1.0, 0.47, -0.4, RGB(236, 236, 230), MAT.SmoothPlastic)
    box(B, 3.2, 0.06, 0.6, -0.6, 0.47, -0.4, RGB(236, 236, 230), MAT.SmoothPlastic)
    for k = 0, 11 do
      local a = k / 12 * 2 * pi
      P(B, V(0.4, 0.06, 1.9), CF(-0.6 + cos(a) * 4.8, 0.45, -0.4 + sin(a) * 4.8) * CFrame.Angles(0, -a, 0), p.accent, MAT.SmoothPlastic)
    end
    for k = 0, 7 do
      local a = k / 8 * 2 * pi
      local q = box(B, 0.28, 0.28, 0.28, -0.6 + cos(a) * 6, 0.56, -0.4 + sin(a) * 6, RGB(120, 200, 110), MAT.Neon)
      q.CastShadow = false
    end
    if B.camp == "west" then quonset(B, 5.8, 4, 3.6, 5, 0.4, p.camo, p.wall2) else
      box(B, 3.4, 2.6, 4.4, 5.8, 1.3, 4, p.wall2, MAT.Concrete)
      roofGable(B, 5.8, 4, 3.4, 4.4, 2.6, 1, p.roof, "z", MAT.CorrodedMetal)
    end
    box(B, 0.12, 3, 0.12, -6.6, 1.5, -6.6, p.metal, MAT.Metal)
    P(B, V(0.34, 0.34, 1.3), CF(-6.6, 2.9, -6) * CFrame.Angles(math.rad(-10), 0, 0), RGB(200, 112, 64), MAT.Fabric, CYL)
    local o = CF(-6, 0, 5.8) * CFrame.Angles(0, pi / 2, 0)
    P(B, V(1.5, 1.4, 3.4), o * CF(0, 1.0, 0), p.camo, MAT.Metal)
    P(B, V(2.2, 1.3, 1.3), o * CF(0, 1.1, 0.4) * ALONG_Z, RGB(200, 196, 180), MAT.Metal, CYL)
    B.top, B.smokeAt = 2, V(5.8, 2.6, 4)
  end
  -- 研究所：白色板材 + 玻璃的实验楼、屋顶排风、卫星锅
  BUILD.lab = function(B, W, Dd)
    local p = B.pal
    slab(B, W, Dd)
    local col = RGB(232, 232, 228)
    box(B, 20, 6.2, 8, 0, 3.1, -2.5, col, MAT.Concrete)
    facade(B, "f", 0, 1.5, 20, 0.4, 2, 2.8, 7, { wall = col, band = RGB(70, 76, 80) })
    facade(B, "b", 0, -6.5, 20, 0.4, 2, 2.8, 7, { wall = col })
    box(B, 20.2, 0.6, 0.3, 0, 3.0, 1.62, B.pal.trim, MAT.SmoothPlastic)
    roofFlat(B, 0, -2.5, 20, 8, 6.2, { bare = true })
    for k = -2, 2 do cylY(B, 2.4, 0.6, k * 3.2, 7.6, -4.5, RGB(206, 206, 202), MAT.Metal) end
    dish(B, 6, 7.2, -1, 2.2, 0.4, 0.7)
    dish(B, -6.5, 7.2, -1, 1.6, -0.5, 0.8)
    box(B, 3.6, 0.3, 2, 0, 2.8, 2.6, RGB(70, 76, 80), MAT.Metal)
    door(B, 0, 0.4, 1.55, 2, 2.2, RGB(56, 66, 70))
    sign(B, "研究所", -6, 5.4, 1.6, 4, 0.6, col, RGB(60, 66, 70))
    B.top, B.smokeAt, B.lit = 7, V(0, 6.8, -2.5), 0.8
  end
  -- 科研中心：玻璃幕墙主楼、天文台穹顶、天线阵、屋顶光伏
  BUILD.tech = function(B, W, Dd)
    local p = B.pal
    slab(B, W, Dd)
    box(B, 16, 8, 12, -2, 4, -2, p.wall2, MAT.Concrete)
    glass(B, 14.6, 6.6, 0.2, -2, 4.4, 4.05)
    glass(B, 0.2, 6.6, 10.6, -10.05, 4.4, -2)
    for k = -3, 3 do box(B, 0.24, 7, 0.3, -2 + k * 2.1, 4.4, 4.15, p.metal, MAT.Metal) end
    for k = 1, 2 do box(B, 15, 0.22, 0.3, -2, k * 2.7 + 0.6, 4.15, p.metal, MAT.Metal) end
    roofFlat(B, -2, -2, 16, 12, 8, { bare = true })
    for k = 0, 2 do
      local pnl = P(B, V(10, 0.1, 2), CF(-4, 8.9, -6 + k * 2.6) * CFrame.Angles(math.rad(-20), 0, 0), RGB(38, 44, 54), MAT.Glass)
      pnl.Reflectance = 0.2
    end
    -- 天文台
    cylY(B, 4, 6, 7.5, 2, 6.5, RGB(220, 220, 216), MAT.Concrete)
    ball(B, 6, 5.4, 6, 7.5, 4.2, 6.5, RGB(226, 226, 222), MAT.Metal)
    box(B, 0.9, 2.2, 3, 7.5, 5.4, 5.2, RGB(40, 40, 42), MAT.Metal)
    -- 天线阵
    for k = 0, 3 do
      box(B, 0.14, 4 + k, 0.14, 9 + k * 0.6, 2 + k / 2, -7 - k * 0.6, p.metal, MAT.Metal)
    end
    door(B, -2, 0.4, 4.1, 3, 2.6, RGB(56, 66, 70))
    B.top, B.smokeAt, B.lit = 9, V(-2, 8.8, -2), 0.85
  end
  -- 机场：跑道（标线）、停机坪（四个停机位 + 防爆墙）、塔台、机库、边灯
  BUILD.airfield = function(B, W, Dd)
    local p = B.pal
    box(B, W - 1, 1, 9, 0, -0.3, 6.5, RGB(62, 62, 64), MAT.Asphalt)
    box(B, W - 1, 1, 14, 0, -0.35, -5, p.slab, MAT.Concrete)
    for k = -9, 9 do box(B, 1.6, 0.06, 0.3, k * 2.5, 0.22, 6.5, RGB(232, 232, 226), MAT.SmoothPlastic) end
    for _, x in ipairs({ -22, 22 }) do
      for k = -3, 3 do box(B, 1.4, 0.06, 0.4, x, 0.22, 6.5 + k * 1.1, RGB(232, 232, 226), MAT.SmoothPlastic) end
    end
    for k = 1, 4 do
      local x = -W / 2 + (k - 0.5) * (W / 4)
      box(B, 0.3, 0.06, 8, x - 4.5, 0.2, -5, p.accent, MAT.SmoothPlastic)
      box(B, 0.3, 0.06, 8, x + 4.5, 0.2, -5, p.accent, MAT.SmoothPlastic)
      -- 停机位后面的防爆墙（U 形）
      box(B, 10, 1.6, 0.6, x, 0.8, -10.6, p.wall2, MAT.Concrete)
    end
    -- 塔台
    box(B, 3, 8, 3, 21, 4, -9.5, p.wall, MAT.Concrete)
    box(B, 4.4, 2, 4.4, 21, 9, -9.5, p.dark, MAT.Metal)
    glass(B, 4.5, 1.4, 4.5, 21, 9.1, -9.5)
    box(B, 4.8, 0.3, 4.8, 21, 10.15, -9.5, p.roof, MAT.Metal)
    box(B, 0.12, 3, 0.12, 22, 11.8, -9, RGB(80, 80, 80), MAT.Metal)
    -- 机库
    if B.camp == "west" then quonset(B, -20, -9, 6, 5, 0, p.camo, p.wall2) else
      box(B, 6, 3.4, 5, -20, 1.7, -9, p.wall2, MAT.Concrete)
      roofGable(B, -20, -9, 6, 5, 3.4, 1.4, p.roof, "z", MAT.CorrodedMetal)
    end
    for k = -10, 10, 2 do
      for _, z in ipairs({ 2.3, 10.7 }) do
        local q = box(B, 0.25, 0.25, 0.25, k * 2.3, 0.3, z, RGB(236, 214, 150), MAT.Neon)
        q.CastShadow = false
      end
    end
    light(B, 21, 10.5, -9.5, 16, 1.2)
    B.top, B.smokeAt = 10, V(21, 10.4, -9.5)
  end
  -- 卫星中心：一口大锅（慢慢转）、控制楼、小锅
  BUILD.uplink = function(B, W, Dd)
    local p = B.pal
    slab(B, W, Dd)
    box(B, 6, 3.2, 4, -4, 1.6, 4.5, p.wall, MAT.Concrete)
    facade(B, "f", -4, 6.5, 6, 0.3, 1, 2.8, 3)
    roofFlat(B, -4, 4.5, 6, 4, 3.2)
    cylY(B, 3, 1.8, 2, 1.5, -2, RGB(200, 200, 196), MAT.Concrete)
    local hub = CF(2, 3.6, -2)
    B.spinPiv = hub
    P(B, V(1.4, 1.4, 1.4), hub, p.metal, MAT.Metal, CYL, "spin")
    P(B, V(1.2, 9, 9), hub * CF(0, 2.6, -0.8) * CFrame.Angles(math.rad(-50), 0, 0) * CFrame.Angles(0, 0, pi / 2), RGB(232, 232, 228), MAT.SmoothPlastic, CYL, "spin")
    P(B, V(0.2, 0.2, 4), hub * CF(0, 3.6, 0.8) * CFrame.Angles(math.rad(-50), 0, 0), p.dark, MAT.Metal, nil, "spin")
    dish(B, 6, 1.6, 5, 1.8, -0.3, 0.9)
    dish(B, 6.4, 1.6, 1, 1.4, 0.5, 0.8)
    B.top, B.smokeAt = 4, V(-4, 3.4, 4.5)
  end
  -- 导弹发射井：围栏、两扇井盖（发射时打开）、控制掩体、黄黑条、停着的发射车
  BUILD.silo = function(B, W, Dd)
    local p = B.pal
    slab(B, W, Dd)
    cylY(B, 1.0, 9, 0, 0.3, -1, RGB(150, 148, 142), MAT.Concrete)
    B.hatchPiv = CF(0, 0.9, -1)
    P(B, V(4.4, 0.5, 8.6), CF(-2.2, 0.95, -1), RGB(120, 124, 118), MAT.DiamondPlate, nil, "hatch")
    P(B, V(4.4, 0.5, 8.6), CF(2.2, 0.95, -1), RGB(120, 124, 118), MAT.DiamondPlate, nil, "hatch")
    for k = 0, 11 do
      local a = k / 12 * 2 * pi
      box(B, 0.6, 0.08, 2.2, cos(a) * 5.4, 0.86, -1 + sin(a) * 5.4, (k % 2 == 0) and p.accent or RGB(30, 30, 30), MAT.SmoothPlastic)
    end
    box(B, 7, 2.6, 4.4, -6.5, 1.3, 8, p.camo, MAT.Concrete)
    P(B, V(7, 1.6, 2.2), CF(-6.5, 3.4, 8.9) * CFrame.Angles(0, pi, 0), p.camo, MAT.Ground, "wedge")
    door(B, -6.5, 0, 10.25, 1.4, 2, RGB(60, 62, 60))
    -- 发射车
    local o = CF(6.5, 0, 8)
    P(B, V(2.2, 1.6, 8), o * CF(0, 1.2, 0), p.camo, MAT.Metal)
    P(B, V(1.4, 1.4, 7), o * CF(0, 2.6, 0.4) * ALONG_Z, RGB(200, 200, 194), MAT.Metal, CYL)
    fence(B, -11.6, -11.6, 11.6, -11.6, 1.8)
    fence(B, -11.6, -11.6, -11.6, 11.6, 1.8)
    fence(B, 11.6, -11.6, 11.6, 4, 1.8)
    for _, x in ipairs({ -10, 10 }) do lamp(B, x, -10, 4.4) end
    B.top, B.smokeAt = 3, V(-6.5, 3, 8)
  end

  -- 第六十七包：电子战中心（方舱、发电机、三条腿的桅杆，顶上一组转着的干扰天线、鞭状天线、小锅、伪装网）
  BUILD.ew = function(B, W, Dd)
    local p = B.pal
    slab(B, W, Dd)
    box(B, 5.6, 2.4, 2.4, -2.8, 1.2, 4.2, p.camo, MAT.Metal)
    box(B, 5.7, 0.12, 2.5, -2.8, 2.45, 4.2, p.dark, MAT.Metal)
    door(B, -1.2, 0, 5.42, 0.9, 1.8, p.door)
    box(B, 2.2, 1.4, 1.6, 4.2, 0.7, 5.0, RGB(84, 90, 72), MAT.Metal)
    local mx, mz = 2.2, -2.4
    local legs = {}
    for k = 0, 2 do
      local a = k / 3 * 2 * pi
      local foot, top = V(mx + cos(a) * 1.5, 0, mz + sin(a) * 1.5), V(mx + cos(a) * 0.35, 10.5, mz + sin(a) * 0.35)
      pipe(B, foot, top, 0.18, p.metal)
      legs[k + 1] = { foot, top }
    end
    -- 横撑：每 2.6 格一圈
    for lv = 1, 3 do
      local f = lv * 2.6 / 10.5
      for k = 1, 3 do
        local a, b = legs[k], legs[(k % 3) + 1]
        pipe(B, a[1]:Lerp(a[2], f), b[1]:Lerp(b[2], f), 0.1, p.metal)
      end
    end
    local hub = CF(mx, 10.8, mz)
    B.spinPiv = hub
    P(B, V(0.6, 0.5, 0.5), hub, p.dark, MAT.Metal, CYL, "spin")
    for k = 0, 2 do
      local a = k / 3 * 2 * pi
      P(B, V(0.2, 2.2, 1.4), hub * CFrame.Angles(0, a, 0) * CF(0, 1.1, -0.9), RGB(214, 214, 208), MAT.SmoothPlastic, nil, "spin")
    end
    P(B, V(0.08, 3.4, 0.08), hub * CF(0, 2.6, 0), p.metal, MAT.Metal, nil, "spin")
    for _, x in ipairs({ -5.4, -0.3 }) do box(B, 0.06, 3.2, 0.06, x, 4.0, 3.2, p.metal, MAT.Metal) end
    dish(B, -5.2, 0.6, -4.6, 1.6, 0.6, 0.7)
    local net = box(B, 4.6, 0.08, 3.6, 4.2, 2.3, 5.0, p.camo, MAT.Fabric)
    net.Transparency = 0.45
    light(B, mx, 10.4, mz, 6, 0.9)
    B.top, B.smokeAt = 3, V(-2.8, 2.6, 4.2)
  end

  -- 防御
  BUILD.wall = function(B, W, Dd)
    -- 防爆墙（装土的网格箱）
    box(B, 6.9, 3.2, 6.9, 0, 1.3, 0, RGB(176, 160, 122), MAT.Fabric)
    box(B, 6.5, 0.2, 6.5, 0, 2.95, 0, RGB(130, 112, 84), MAT.Ground)
    for _, x in ipairs({ -3.45, 3.45 }) do box(B, 0.06, 3.2, 6.9, x, 1.3, 0, RGB(110, 110, 106), MAT.DiamondPlate) end
    for _, z in ipairs({ -3.45, 3.45 }) do box(B, 6.9, 3.2, 0.06, 0, 1.3, z, RGB(110, 110, 106), MAT.DiamondPlate) end
    B.top, B.smokeAt = 3, V(0, 3, 0)
  end
  BUILD.cwall = function(B, W, Dd)
    -- 混凝土 T 形墙（两块高板 + 底座）
    box(B, 7.4, 0.8, 3.2, 0, 0.4, 0, RGB(172, 170, 164), MAT.Concrete)
    for _, x in ipairs({ -1.85, 1.85 }) do
      box(B, 3.5, 4.6, 0.7, x, 2.9, 0, RGB(186, 184, 178), MAT.Concrete)
      box(B, 3.5, 0.2, 0.75, x, 3.4, 0, RGB(184, 158, 98), MAT.SmoothPlastic)
    end
    B.top, B.smokeAt = 5, V(0, 4.6, 0)
  end
  BUILD.mg = function(B, W, Dd)
    local p = B.pal
    cylY(B, 1.8, 5, 0, 0.6, 0, p.slab, MAT.Concrete)
    box(B, 1.2, 0.4, 3.2, 0, 1.2, 2.1, RGB(30, 30, 30), MAT.SmoothPlastic)
    for k = 0, 9 do
      local a = k / 10 * 2 * pi
      P(B, V(1.6, 0.7, 0.8), CF(cos(a) * 3.3, 0.35, sin(a) * 3.3) * CFrame.Angles(0, -a + pi / 2, 0), RGB(170, 152, 110), MAT.Fabric)
    end
    -- 顶上的波纹钢棚
    for _, s in ipairs({ { -1.6, -1.6 }, { 1.6, -1.6 } }) do box(B, 0.14, 2.6, 0.14, s[1], 2.4, s[2], p.metal, MAT.Metal) end
    P(B, V(4, 0.1, 3), CF(0, 3.6, -1) * CFrame.Angles(math.rad(10), 0, 0), RGB(120, 118, 110), MAT.CorrodedMetal)
    B.turPiv = CF(0, 1.7, 0)
    P(B, V(0.5, 0.8, 0.5), CF(0, 1.9, 0), p.dark, MAT.Metal, nil, "tur")
    P(B, V(0.22, 0.26, 1.8), CF(0, 2.35, -0.7), RGB(30, 30, 32), MAT.Metal, nil, "tur")
    P(B, V(0.9, 0.55, 0.12), CF(0, 2.25, -0.2), p.trim, MAT.Metal, nil, "tur")
    P(B, V(0.3, 0.3, 0.5), CF(0.3, 2.1, 0.2), RGB(84, 90, 60), MAT.Metal, nil, "tur")
    B.top, B.smokeAt = 2.6, V(0, 2.4, 0)
  end
  BUILD.atgm = function(B, W, Dd)
    local p = B.pal
    box(B, 4, 4.6, 4, 0, 2.0, 0, p.wall2, MAT.Concrete)
    box(B, 4.4, 0.4, 4.4, 0, 4.5, 0, p.roof, MAT.Concrete)
    for _, z in ipairs({ -2.02, 2.02 }) do box(B, 1.6, 0.3, 0.1, 0, 2.8, z, RGB(28, 28, 28), MAT.SmoothPlastic) end
    box(B, 0.1, 0.3, 1.6, 2.02, 2.8, 0, RGB(28, 28, 28), MAT.SmoothPlastic)
    B.turPiv = CF(0, 4.7, 0)
    P(B, V(1.2, 0.6, 1.2), CF(0, 5.0, 0), p.dark, MAT.Metal, CYL, "tur")
    P(B, V(2.6, 0.62, 0.62), CF(-0.55, 5.6, -0.3) * ALONG_Z, p.trim, MAT.Metal, CYL, "tur")
    P(B, V(2.6, 0.62, 0.62), CF(0.55, 5.6, -0.3) * ALONG_Z, p.trim, MAT.Metal, CYL, "tur")
    P(B, V(0.5, 0.5, 0.6), CF(0, 6.1, 0.4), RGB(40, 44, 46), MAT.Glass, nil, "tur")
    B.top, B.smokeAt = 6, V(0, 5, 0)
  end
  BUILD.flakt = function(B, W, Dd)
    local p = B.pal
    cylY(B, 0.8, 6, 0, 0.2, 0, p.slab, MAT.Concrete)
    for k = 0, 11 do
      local a = k / 12 * 2 * pi
      P(B, V(1.5, 0.9, 0.7), CF(cos(a) * 3.2, 0.45, sin(a) * 3.2) * CFrame.Angles(0, -a + pi / 2, 0), RGB(168, 150, 108), MAT.Fabric)
    end
    B.turPiv = CF(0, 0.8, 0)
    P(B, V(0.6, 2.2, 2.2), CF(0, 1.0, 0) * UPRIGHT, p.camo, MAT.Metal, CYL, "tur")
    P(B, V(1.6, 1.0, 1.4), CF(0, 1.8, 0.2), p.camo, MAT.Metal, nil, "tur")
    for _, x in ipairs({ -0.45, 0.45 }) do
      P(B, V(3.2, 0.18, 0.18), CF(x, 2.6, -1.4) * CFrame.Angles(math.rad(30), 0, 0) * ALONG_Z, RGB(40, 40, 40), MAT.Metal, CYL, "tur")
    end
    P(B, V(0.6, 0.6, 0.4), CF(0, 2.5, 0.8), RGB(60, 64, 60), MAT.Metal, nil, "tur")
    B.top, B.smokeAt = 3, V(0, 2.4, 0)
  end
  BUILD.gunt = function(B, W, Dd)
    local p = B.pal
    slab(B, W, Dd)
    -- 钢筋混凝土炮塔基座（八角）+ 炮塔
    for k = 0, 7 do
      local a = k / 8 * 2 * pi
      P(B, V(4.6, 2.6, 1.8), CF(cos(a) * 5.4, 1.3, sin(a) * 5.4) * CFrame.Angles(0, -a + pi / 2, 0), p.wall2, MAT.Concrete)
    end
    cylY(B, 2.6, 8.6, 0, 1.3, 0, p.wall, MAT.Concrete)
    B.turPiv = CF(0, 2.6, 0)
    P(B, V(1.2, 5.6, 5.6), CF(0, 3.2, 0) * UPRIGHT, p.camo, MAT.Metal, CYL, "tur")
    P(B, V(4.8, 1.6, 4.4), CF(0, 4.3, 0.4), p.camo, MAT.Metal, nil, "tur")
    P(B, V(4.8, 1.0, 1.8), CF(0, 4.9, -1.8) * CFrame.Angles(math.rad(-20), 0, 0), p.camo, MAT.Metal, nil, "tur")
    P(B, V(7.4, 0.5, 0.5), CF(0, 4.4, -5.6) * ALONG_Z, RGB(60, 62, 58), MAT.Metal, CYL, "tur")
    P(B, V(0.9, 0.7, 0.7), CF(0, 4.4, -9.2) * ALONG_Z, RGB(50, 50, 48), MAT.Metal, CYL, "tur")
    B.top, B.smokeAt = 5, V(0, 5, 0)
  end
  BUILD.sam = function(B, W, Dd)
    local p = B.pal
    slab(B, W, Dd)
    for k = 0, 3 do
      local a = k / 4 * 2 * pi + pi / 4
      P(B, V(6, 1.4, 1.2), CF(cos(a) * 5.4, 0.7, sin(a) * 5.4) * CFrame.Angles(0, -a + pi / 2, 0), RGB(150, 136, 104), MAT.Ground)
    end
    B.turPiv = CF(0, 0.6, 0)
    P(B, V(0.8, 3.2, 3.2), CF(0, 0.8, 0) * UPRIGHT, p.dark, MAT.Metal, CYL, "tur")
    for _, x in ipairs({ -0.9, 0.9 }) do
      for _, y in ipairs({ 0, 1.0 }) do
        P(B, V(4.6, 0.8, 0.8), CF(x, 2.4 + y, 0.3) * CFrame.Angles(math.rad(25), 0, 0) * ALONG_Z, p.camo, MAT.Metal, CYL, "tur")
      end
    end
    -- 制导雷达车、指挥方舱
    box(B, 2.2, 1.6, 4, 5, 1.0, -5, p.camo, MAT.Metal)
    box(B, 0.2, 2.4, 0.2, 5, 3, -5.6, p.metal, MAT.Metal)
    P(B, V(0.3, 2, 2.6), CF(5, 4.4, -5.6) * CFrame.Angles(0, 0.6, 0.2), RGB(212, 212, 208), MAT.Metal)
    box(B, 3, 2, 2, -5, 1.0, 5, p.wall2, MAT.Metal)
    B.top, B.smokeAt = 3, V(0, 2.5, 0)
  end
  BUILD.howitzer = function(B, W, Dd)
    local p = B.pal
    box(B, W - 0.4, 0.3, Dd - 0.4, 0, 0.05, 0, RGB(120, 104, 80), MAT.Ground)
    -- 沙袋围成的炮位、弹药箱、伪装网
    for k = 0, 13 do
      local a = k / 14 * 2 * pi
      if k ~= 0 and k ~= 13 then P(B, V(2.0, 1.0, 0.8), CF(cos(a) * 6, 0.5, sin(a) * 6) * CFrame.Angles(0, -a + pi / 2, 0), RGB(168, 150, 108), MAT.Fabric) end
    end
    for k = 0, 3 do box(B, 1.0, 0.5, 0.6, -4 + k * 1.1, 0.4, 4, RGB(86, 96, 62), MAT.WoodPlanks) end
    for _, s in ipairs({ { -5, -5 }, { 5, -5 }, { -5, 5 }, { 5, 5 } }) do box(B, 0.14, 4, 0.14, s[1], 2, s[2], RGB(90, 80, 60), MAT.Wood) end
    -- 伪装网半透（俯看还看得见下面的炮）
    local net = box(B, 9.6, 0.1, 9.6, 0, 4.2, 0.4, p.camo, MAT.Fabric)
    net.Transparency = 0.5
    net.CastShadow = true
    B.turPiv = CF(0, 0.4, 0)
    P(B, V(2.4, 0.8, 2.4), CF(0, 0.7, 0), p.camo, MAT.Metal, nil, "tur")
    P(B, V(1.6, 1.2, 0.3), CF(0, 1.4, -0.9), p.camo, MAT.Metal, nil, "tur")
    P(B, V(7, 0.42, 0.42), CF(0, 2.6, -3.0) * CFrame.Angles(math.rad(32), 0, 0) * ALONG_Z, RGB(70, 76, 58), MAT.Metal, CYL, "tur")
    for _, x in ipairs({ -1, 1 }) do P(B, V(0.3, 0.3, 4), CF(x * 0.9, 0.4, 2.4) * CFrame.Angles(0, x * 0.3, 0), p.camo, MAT.Metal, nil, "tur") end
    B.top, B.smokeAt = 4, V(0, 2.5, 0)
  end
  -- 第六十七包：碉堡（六角形混凝土、一圈射击孔、顶上覆土和沙袋）
  BUILD.bunker = function(B, W, Dd)
    local p = B.pal
    box(B, W - 0.4, 0.3, Dd - 0.4, 0, 0.05, 0, RGB(120, 106, 84), MAT.Ground)
    for k = 0, 5 do
      local a = k / 6 * 2 * pi
      local cf = CF(cos(a) * 2.7, 1.1, sin(a) * 2.7) * CFrame.Angles(0, -a + pi / 2, 0)
      P(B, V(3.4, 2.2, 0.8), cf, p.wall2, MAT.Concrete)
      if k ~= 1 then P(B, V(1.4, 0.26, 0.84), cf * CF(0, 0.4, 0), RGB(22, 22, 22), MAT.SmoothPlastic) end
    end
    cylY(B, 0.7, 6.8, 0, 2.5, 0, p.wall, MAT.Concrete)
    cylY(B, 0.4, 5.0, 0, 3.0, 0, RGB(118, 104, 80), MAT.Ground)
    for k = 0, 7 do
      local a = k / 8 * 2 * pi
      P(B, V(1.3, 0.5, 0.6), CF(cos(a) * 3.7, 0.25, sin(a) * 3.7) * CFrame.Angles(0, -a + pi / 2, 0), RGB(168, 150, 108), MAT.Fabric)
    end
    B.top, B.smokeAt = 3.2, V(0, 3, 0)
  end
  -- 第六十七包：近防炮塔（底座、白色雷达罩、多管炮，跟着来袭的弹转）
  BUILD.ciws = function(B, W, Dd)
    local p = B.pal
    cylY(B, 0.8, 6.4, 0, 0.2, 0, p.slab, MAT.Concrete)
    for k = 0, 9 do
      local a = k / 10 * 2 * pi
      P(B, V(1.6, 0.8, 0.7), CF(cos(a) * 3.3, 0.4, sin(a) * 3.3) * CFrame.Angles(0, -a + pi / 2, 0), RGB(168, 150, 108), MAT.Fabric)
    end
    cylY(B, 1.4, 1.8, 0, 1.3, 0, p.dark, MAT.Metal)
    B.turPiv = CF(0, 2.0, 0)
    P(B, V(1.6, 1.4, 1.8), CF(0, 2.7, 0.1), RGB(196, 198, 196), MAT.Metal, nil, "tur")
    P(B, V(1.6, 1.3, 1.3), CF(0, 4.1, 0.2) * UPRIGHT, RGB(226, 226, 222), MAT.SmoothPlastic, CYL, "tur")
    P(B, V(1.2, 0.8, 1.2), CF(0, 5.0, 0.2), RGB(226, 226, 222), MAT.SmoothPlastic, BALL, "tur")
    P(B, V(0.7, 0.7, 0.4), CF(0, 2.6, -0.9) * ALONG_Z, p.dark, MAT.Metal, CYL, "tur")
    P(B, V(2.6, 0.5, 0.5), CF(0, 2.6, -2.2) * ALONG_Z, RGB(48, 48, 48), MAT.Metal, CYL, "tur")
    B.top, B.smokeAt = 4.5, V(0, 3, 0)
  end
  -- 油井：磕头机（点头）、储油罐、管子、旗
  BUILD.oil = function(B, W, Dd)
    local p = PAL.west
    box(B, W - 2, 0.6, Dd - 2, 0, 0.1, 0, RGB(122, 112, 98), MAT.Concrete)
    box(B, 1.4, 0.6, 7, -1, 0.7, 0, RGB(70, 70, 70), MAT.Metal)
    pipe(B, V(-1.6, 0.9, 1.4), V(-1.2, 4.6, 0.4), 0.26, RGB(80, 80, 80))
    pipe(B, V(-0.4, 0.9, 1.4), V(-0.8, 4.6, 0.4), 0.26, RGB(80, 80, 80))
    pipe(B, V(-1.0, 0.9, -1.0), V(-1.0, 4.6, 0.4), 0.22, RGB(80, 80, 80))
    B.spinPiv = CF(-1, 4.7, 0.4)
    P(B, V(0.6, 0.6, 7), CF(-1, 4.7, 0.4), RGB(178, 154, 76), MAT.Metal, nil, "nod")
    P(B, V(0.7, 1.8, 0.9), CF(-1, 4.2, -3.3), RGB(178, 154, 76), MAT.Metal, nil, "nod")
    P(B, V(1.4, 1.4, 1.2), CF(-1, 3.6, 3.6), RGB(60, 60, 62), MAT.Metal, nil, "nod")
    box(B, 0.3, 2, 0.3, -1, 1.6, -3.4, RGB(80, 80, 80), MAT.Metal)
    tankV(B, 4, 3, 3, 3, RGB(200, 196, 186))
    pipe(B, V(-1, 0.6, -3.4), V(4, 0.6, 3), 0.2, RGB(70, 70, 70))
    for k = 0, 5 do box(B, 0.14, 1.2, 0.14, -6.6 + k * 2.6, 0.6, -6.6, RGB(150, 150, 146), MAT.Metal) end
    flag(B, 5, -5, 5, B.ncol)
    B.top, B.smokeAt = 4.8, V(4, 3.4, 3)
  end

  ---------------------------------------------------------------- 城里的楼（中立）

  -- kind：house 独栋 · apart 公寓 · shop 商铺 · office 写字楼 · tower 塔楼 · church 教堂 · hall 市政厅 · gas 加油站 · warehouse 仓库 · school 学校
  function Art.civ(B, w, d, kind, floors, seed)
    local col = CIV[(seed % #CIV) + 1]
    local roof = ROOFS[(seed % #ROOFS) + 1]
    local Wd, Dd = w - 1.4, d - 1.4
    box(B, w - 0.2, 3, d - 0.2, 0, -1.3, 0, RGB(150, 146, 138), MAT.Pavement)
    floors = math.clamp(floors or 2, 1, 9)
    if kind == "house" then
      -- 独栋：房子靠后，前面一个小院（草地、篱笆、树、门廊）
      local H = 2.5 * min(floors, 2)
      local hw, hd = Wd * 0.72, Dd * 0.62
      local hz = -Dd / 2 + hd / 2 + 0.3
      box(B, Wd, 0.1, Dd - hd, 0, 0.22, hz + hd / 2 + (Dd - hd) / 2 - 0.3, RGB(82, 96, 60), MAT.Grass)
      box(B, hw, H, hd, 0, H / 2, hz, col, MAT.Plaster)
      box(B, hw + 0.1, 0.35, hd + 0.1, 0, 0.17, hz, col:Lerp(RGB(0, 0, 0), 0.35), MAT.Brick)   -- 勒脚
      for f = 0, min(floors, 2) - 1 do
        for _, x in ipairs({ -hw / 3.2, hw / 3.2 }) do
          glass(B, 1.2, 1.1, 0.1, x, f * 2.5 + 1.4, hz + hd / 2 + 0.05)
          box(B, 1.4, 0.14, 0.24, x, f * 2.5 + 0.8, hz + hd / 2 + 0.1, RGB(230, 226, 214), MAT.Plaster)   -- 窗台
        end
        glass(B, 1.2, 1.1, 0.1, 0, f * 2.5 + 1.4, hz - hd / 2 - 0.05)
        glass(B, 0.1, 1.1, 1.2, hw / 2 + 0.05, f * 2.5 + 1.4, hz)
      end
      door(B, 0, 0, hz + hd / 2, 0.9, 1.8, RGB(96, 64, 44))
      -- 门廊：两根柱子一块小屋檐
      box(B, 2.2, 0.14, 1.3, 0, 2.3, hz + hd / 2 + 0.65, roof, MAT.WoodPlanks)
      for _, x in ipairs({ -0.95, 0.95 }) do box(B, 0.14, 2.2, 0.14, x, 1.15, hz + hd / 2 + 1.2, RGB(236, 232, 222), MAT.Wood) end
      roofGable(B, 0, hz, hw, hd, H, 2.0, roof, (hw >= hd) and "x" or "z")
      box(B, 0.7, 2, 0.7, hw / 3, H + 1.5, hz - hd / 5, col:Lerp(RGB(0, 0, 0), 0.3), MAT.Brick)
      fence(B, -Wd / 2, Dd / 2 - 0.2, -1.2, Dd / 2 - 0.2, 0.8, RGB(236, 232, 222))
      fence(B, 1.2, Dd / 2 - 0.2, Wd / 2, Dd / 2 - 0.2, 0.8, RGB(236, 232, 222))
      tree(B, -Wd / 2 + 1.6, Dd / 2 - 1.8, 0.9 + rnd(B, 5) * 0.4)
      if rnd(B, 6) > 0.5 then car(B, Wd / 2 - 1.6, Dd / 2 - 2.2, pi / 2, AWN[(seed % #AWN) + 1]) end
      B.top = H + 2.0
    elseif kind == "shop" then
      local fl = max(1, min(floors, 3))
      local H = fl * 2.4
      box(B, Wd, H, Dd, 0, H / 2, 0, col, MAT.Plaster)
      facade(B, "f", 0, Dd / 2, Wd, 0, fl, 2.4, 3, { wall = col, mat = MAT.Plaster, shop = true, band = col:Lerp(RGB(0, 0, 0), 0.25) })
      roofFlat(B, 0, 0, Wd, Dd, H, { roof = RGB(98, 94, 90), parapet = col:Lerp(RGB(0, 0, 0), 0.1) })
      P(B, V(Wd - 0.6, 0.12, 1.8), CF(0, 2.3, Dd / 2 + 0.9) * CFrame.Angles(math.rad(-14), 0, 0), AWN[(seed % #AWN) + 1], MAT.Fabric)
      sign(B, SIGNS[(seed % #SIGNS) + 1], 0, 2.95, Dd / 2 + 0.12, Wd * 0.6, 0.7, RGB(236, 232, 220), RGB(52, 46, 40))
      B.top = H
    elseif kind == "office" then
      local fl = max(4, floors + 2)
      local H = fl * 2.4
      box(B, Wd, H, Dd, 0, H / 2, 0, RGB(120, 128, 126), MAT.Concrete)
      glass(B, Wd + 0.05, H - 1, Dd - 0.6, 0, H / 2, 0)
      glass(B, Wd - 0.6, H - 1, Dd + 0.05, 0, H / 2, 0)
      for f = 1, fl - 1 do box(B, Wd + 0.14, 0.2, Dd + 0.14, 0, f * 2.4, 0, RGB(150, 156, 154), MAT.Concrete) end
      for k = -2, 2 do box(B, 0.14, H, 0.3, k * Wd / 5, H / 2, Dd / 2 + 0.1, RGB(150, 156, 154), MAT.Metal) end
      roofFlat(B, 0, 0, Wd, Dd, H)
      B.top = H + 1
    elseif kind == "tower" then
      local fl = max(6, floors + 4)
      local H = fl * 2.3
      local ww, dd = Wd * 0.82, Dd * 0.82
      box(B, ww, H, dd, 0, H / 2, 0, col, MAT.Plaster)
      for _, f in ipairs({ { "f", 0, dd / 2 }, { "b", 0, -dd / 2 } }) do facade(B, f[1], f[2], f[3], ww, 0.4, fl, 2.3, 3, { wall = col, mat = MAT.Plaster }) end
      facade(B, "l", -ww / 2, 0, dd, 0.4, fl, 2.3, 3, { wall = col, mat = MAT.Plaster, sill = false })
      facade(B, "r", ww / 2, 0, dd, 0.4, fl, 2.3, 3, { wall = col, mat = MAT.Plaster, sill = false })
      roofFlat(B, 0, 0, ww, dd, H)
      B.top = H + 1
    elseif kind == "church" then
      box(B, Wd * 0.7, 5, Dd, 0, 2.5, 0, RGB(226, 220, 206), MAT.Limestone)
      roofGable(B, 0, 0, Wd * 0.7, Dd, 5, 3, RGB(96, 100, 104), "z", MAT.Slate)
      box(B, 2.6, 10, 2.6, 0, 5, Dd / 2 - 1.3, RGB(226, 220, 206), MAT.Limestone)
      P(B, V(2.6, 4, 2.6), CF(0, 12, Dd / 2 - 1.3), RGB(96, 100, 104), MAT.Slate, "corner")
      glass(B, 0.8, 2.4, 0.1, 0, 3, Dd / 2 + 0.05)
      for k = -1, 1 do glass(B, 0.1, 2.2, 0.8, -Wd * 0.35 - 0.05, 2.6, k * Dd / 4) end
      B.top = 14
    elseif kind == "hall" then
      box(B, Wd, 6, Dd, 0, 3, 0, RGB(222, 214, 198), MAT.Limestone)
      facade(B, "f", 0, Dd / 2, Wd, 0.4, 2, 2.8, 5, { wall = RGB(222, 214, 198), mat = MAT.Limestone })
      for k = -2, 2 do cylY(B, 5, 0.6, k * Wd / 6, 2.8, Dd / 2 + 1, RGB(236, 232, 222), MAT.Marble) end
      box(B, Wd, 0.6, 2.2, 0, 5.6, Dd / 2 + 0.8, RGB(222, 214, 198), MAT.Limestone)
      ball(B, 5, 4, 5, 0, 6.6, 0, RGB(116, 132, 116), MAT.Metal)
      B.top = 8.6
    elseif kind == "gas" then
      box(B, 4, 2.6, 3, -Wd / 4, 1.3, -Dd / 4, RGB(236, 236, 230), MAT.Plaster)
      glass(B, 3, 1.4, 0.1, -Wd / 4, 1.4, -Dd / 4 + 1.55)
      for _, s in ipairs({ { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } }) do box(B, 0.3, 3.2, 0.3, Wd / 5 + s[1] * 2, 1.6, Dd / 5 + s[2] * 1.6, RGB(220, 220, 214), MAT.Metal) end
      box(B, 5.4, 0.5, 4.2, Wd / 5, 3.4, Dd / 5, RGB(196, 60, 50), MAT.SmoothPlastic)
      for _, x in ipairs({ -1, 1 }) do box(B, 0.5, 1.1, 0.4, Wd / 5 + x, 0.55, Dd / 5, RGB(80, 84, 86), MAT.Metal) end
      car(B, Wd / 5 + 1.6, Dd / 5 + 2.6, 0)
      B.top = 3.6
    elseif kind == "warehouse" then
      -- 仓库：波纹钢墙（竖肋）、坡屋顶、前面两个装卸口（卷帘门、雨棚、月台）、院子里停一辆货车
      local H = 4.6
      local bd = Dd * 0.7
      local bz = -Dd / 2 + bd / 2
      local wc = RGB(156, 160, 156)
      box(B, Wd, H, bd, 0, H / 2, bz, wc, MAT.CorrodedMetal)
      for k = -4, 4 do box(B, 0.12, H, 0.12, k * Wd / 9, H / 2, bz + bd / 2 + 0.06, wc:Lerp(RGB(0, 0, 0), 0.15), MAT.Metal) end
      roofGable(B, 0, bz, Wd, bd, H, 1.3, RGB(118, 120, 116), "x", MAT.CorrodedMetal)
      for _, x in ipairs({ -Wd / 4, Wd / 4 }) do
        box(B, 3, 3, 0.16, x, 1.5 + 0.5, bz + bd / 2 + 0.1, RGB(104, 108, 104), MAT.DiamondPlate)
        box(B, 3.8, 0.14, 1.6, x, 3.75, bz + bd / 2 + 0.8, RGB(86, 88, 86), MAT.Metal)
        box(B, 3.6, 0.5, 1.4, x, 0.25, bz + bd / 2 + 0.7, RGB(140, 138, 132), MAT.Concrete)
        stripes(B, x, 0.52, bz + bd / 2 + 1.42, 3.4, 5, "x")
      end
      -- 货车：车厢 + 车头
      local tz = bz + bd / 2 + 4.2
      box(B, 2.0, 2.2, 5.2, -Wd / 4, 1.5, tz, RGB(226, 224, 218), MAT.Metal)
      box(B, 1.9, 1.7, 1.6, -Wd / 4, 1.25, tz + 3.5, AWN[(seed % #AWN) + 1], MAT.Metal)
      glass(B, 1.6, 0.7, 0.1, -Wd / 4, 1.7, tz + 4.32)
      for _, sz3 in ipairs({ -1.6, 1.6, 3.6 }) do
        for _, sx in ipairs({ -0.95, 0.95 }) do cylX(B, 0.4, 0.8, -Wd / 4 + sx, 0.4, tz + sz3, RGB(30, 30, 30), MAT.Rubber) end
      end
      lamp(B, Wd / 2 - 1, Dd / 2 - 1, 3.6)
      B.top = H + 1.3
    elseif kind == "school" then
      local H = 6
      box(B, Wd, H, Dd * 0.6, 0, H / 2, -Dd * 0.2, RGB(232, 206, 168), MAT.Plaster)
      facade(B, "f", 0, Dd * 0.1, Wd, 0.3, 2, 2.8, 5, { wall = RGB(232, 206, 168), mat = MAT.Plaster })
      roofFlat(B, 0, -Dd * 0.2, Wd, Dd * 0.6, H)
      box(B, Wd * 0.8, 0.06, Dd * 0.3, 0, 0.25, Dd * 0.32, RGB(160, 80, 64), MAT.Rubber)
      flag(B, Wd / 2 - 0.5, Dd / 2 - 0.5, 6, RGB(200, 60, 50))
      B.top = H
    else -- apart
      local fl = max(3, floors + 1)
      local H = fl * 2.4
      box(B, Wd, H, Dd, 0, H / 2, 0, col, MAT.Plaster)
      local cols = max(2, floor(Wd / 3))
      facade(B, "f", 0, Dd / 2, Wd, 0.3, fl, 2.4, cols, { wall = col, mat = MAT.Plaster })
      facade(B, "b", 0, -Dd / 2, Wd, 0.3, fl, 2.4, cols, { wall = col, mat = MAT.Plaster })
      for f = 1, fl - 1 do box(B, Wd * 0.4, 0.16, 0.9, 0, f * 2.4 + 0.3, Dd / 2 + 0.5, col:Lerp(RGB(255, 255, 255), 0.3), MAT.Concrete) end
      roofFlat(B, 0, 0, Wd, Dd, H, { roof = roof })
      B.top = H
    end
    B.smokeAt = V(0, B.top or 6, 0)
    B.lit = 0.55
  end

  -- 国家大厦（首都的中心，4 × 4）：北约——白石头的议会大厦（台基、六根柱子的门廊、山花、鼓座、穹顶、两翼）；
  --   华约——米黄灰泥的大厦（两翼一排排壁柱、红色腰线、中间三段收分的塔、金色尖顶）；前面草坪、甬道、两根国旗
  BUILD.palace = function(B, W, Dd)
    local p = B.pal
    local stone = RGB(228, 222, 208)
    slab(B, W, Dd, RGB(188, 182, 168), MAT.Limestone)
    -- 前面：草坪、甬道、路灯、旗杆
    for _, sx in ipairs({ -1, 1 }) do
      box(B, 10.5, 0.12, 6.6, sx * 8.6, 0.31, 12.2, RGB(82, 96, 60), MAT.Grass)
      lamp(B, sx * 4.2, 14.6, 3.6)
      flag(B, sx * 12.5, 14.2, 9, B.ncol)
      for k = 0, 2 do tree(B, sx * (6 + k * 3.4), 9.6, 0.8, "bush") end
    end
    box(B, 5.4, 0.1, 7, 0, 0.3, 12.2, RGB(206, 200, 186), MAT.Pavement)
    if B.camp == "east" then
      local wall = RGB(216, 202, 174)
      local trim = p.trim
      -- 台基、台阶
      box(B, 27, 1.2, 15, 0, 0.6, -2, RGB(176, 168, 150), MAT.Granite)
      for k = 0, 2 do box(B, 10 - k * 1.2, 0.4, 1.2, 0, 0.2 + k * 0.4, 6.4 - k * 0.6, RGB(186, 180, 166), MAT.Granite) end
      -- 两翼
      for _, sx in ipairs({ -1, 1 }) do
        local cx = sx * 9.2
        box(B, 8.6, 7, 11, cx, 4.7, -2.5, wall, MAT.Plaster)
        facade(B, "f", cx, 3, 8.6, 1.2, 2, 3.2, 5, { wall = wall, mat = MAT.Plaster })
        facade(B, sx < 0 and "l" or "r", cx + sx * 4.3, -2.5, 11, 1.2, 2, 3.2, 4, { wall = wall, mat = MAT.Plaster })
        box(B, 8.8, 0.35, 11.2, cx, 7.2, -2.5, trim, MAT.SmoothPlastic)
        roofFlat(B, cx, -2.5, 8.6, 11, 8.2, { roof = p.roof, bare = true })
      end
      -- 中间：门廊（方柱）+ 三段收分的塔 + 金色尖顶
      box(B, 10, 9, 12, 0, 5.7, -3, wall, MAT.Plaster)
      for k = -3, 3 do box(B, 0.8, 7.4, 0.8, k * 1.4, 4.9, 3.6, RGB(232, 222, 200), MAT.Limestone) end
      box(B, 10.4, 1.0, 2.4, 0, 9.1, 3.2, wall, MAT.Plaster)
      box(B, 10.6, 0.3, 2.6, 0, 8.5, 3.2, trim, MAT.SmoothPlastic)
      door(B, 0, 1.2, 3.02, 2.4, 3.2, RGB(96, 70, 50))
      local y = 10.2
      for k, sz3 in ipairs({ 8, 6.2, 4.4 }) do
        local h = ({ 6, 5, 4 })[k]
        box(B, sz3, h, sz3, 0, y + h / 2, -3, wall, MAT.Plaster)
        for _, f in ipairs({ "f", "b", "l", "r" }) do
          local cx3, cz3 = 0, -3
          if f == "f" then cz3 = -3 + sz3 / 2 elseif f == "b" then cz3 = -3 - sz3 / 2 elseif f == "l" then cx3 = -sz3 / 2 else cx3 = sz3 / 2 end
          facade(B, f, cx3, cz3, sz3, y, 1, h, 3, { wall = wall, mat = MAT.Plaster, sill = false })
        end
        box(B, sz3 + 0.4, 0.4, sz3 + 0.4, 0, y + h + 0.2, -3, trim, MAT.SmoothPlastic)
        y += h + 0.4
      end
      cylY(B, 6, 0.7, 0, y + 3, -3, RGB(212, 176, 84), MAT.Metal)
      ball(B, 1.4, 1.4, 1.4, 0, y + 6.4, -3, RGB(220, 184, 90), MAT.Metal)
      box(B, 0.12, 3, 0.12, 0, y + 8.3, -3, RGB(206, 206, 202), MAT.Metal)
      local fl = box(B, 2.2, 1.3, 0.06, 1.15, y + 9.1, -3, B.ncol, MAT.Fabric)
      fl.CastShadow = false
      for _, sx in ipairs({ -1, 1 }) do light(B, sx * 4.8, 9.8, 3.5, 14, 1.2) end
      B.top, B.smokeAt, B.lit = y + 6, V(0, y, -3), 0.8
      return
    end
    -- 北约：白石头的议会大厦
    box(B, 27, 1.6, 15, 0, 0.8, -2, RGB(206, 200, 186), MAT.Limestone)
    for k = 0, 3 do box(B, 12.4 - k * 0.8, 0.4, 1.1, 0, 0.2 + k * 0.4, 7.4 - k * 0.55, RGB(214, 208, 196), MAT.Marble) end
    for _, sx in ipairs({ -1, 1 }) do
      local cx = sx * 10.2
      box(B, 6.8, 7, 10, cx, 5.1, -3, stone, MAT.Limestone)
      facade(B, "f", cx, 2, 6.8, 1.6, 2, 3.2, 3, { wall = stone, mat = MAT.Limestone })
      facade(B, sx < 0 and "l" or "r", cx + sx * 3.4, -3, 10, 1.6, 2, 3.2, 3, { wall = stone, mat = MAT.Limestone })
      box(B, 7.2, 0.5, 10.4, cx, 8.75, -3, RGB(214, 208, 194), MAT.Limestone)
      roofFlat(B, cx, -3, 6.8, 10, 8.6, { roof = RGB(150, 152, 148), parapet = stone, bare = true })
    end
    box(B, 13.6, 9, 12, 0, 6.1, -3.5, stone, MAT.Limestone)
    facade(B, "b", 0, -9.5, 13.6, 1.6, 2, 4.2, 4, { wall = stone, mat = MAT.Limestone })
    -- 门廊：六根柱子、檐口、山花
    for k = 0, 5 do cylY(B, 7.4, 0.95, -5 + k * 2, 5.3, 5.0, RGB(238, 234, 224), MAT.Marble) end
    box(B, 12.8, 1.1, 3.0, 0, 9.55, 4.4, stone, MAT.Limestone)
    roofGable(B, 0, 4.4, 12.8, 3.0, 10.1, 2.4, stone, "z", MAT.Limestone)
    door(B, 0, 1.6, 2.55, 2.6, 4, RGB(92, 70, 52))
    roofFlat(B, 0, -3.5, 13.6, 12, 10.6, { roof = RGB(150, 152, 148), parapet = stone, bare = true })
    -- 鼓座（一圈小柱子）、穹顶、顶上的灯笼和旗
    cylY(B, 3.4, 9.2, 0, 12.4, -3.5, stone, MAT.Limestone)
    for k = 0, 15 do
      local a = k / 16 * 2 * pi
      box(B, 0.34, 3.0, 0.34, sin(a) * 4.75, 12.4, -3.5 + cos(a) * 4.75, RGB(240, 236, 226), MAT.Marble)
    end
    cylY(B, 0.4, 9.8, 0, 14.25, -3.5, RGB(214, 208, 194), MAT.Limestone)
    ball(B, 9.2, 7.6, 9.2, 0, 14.4, -3.5, RGB(116, 146, 132), MAT.Metal)
    cylY(B, 1.6, 1.5, 0, 18.7, -3.5, stone, MAT.Limestone)
    ball(B, 1.5, 1.0, 1.5, 0, 19.6, -3.5, RGB(116, 146, 132), MAT.Metal)
    box(B, 0.12, 3.2, 0.12, 0, 21.6, -3.5, RGB(206, 206, 202), MAT.Metal)
    local fl = box(B, 2.2, 1.3, 0.06, 1.15, 22.4, -3.5, B.ncol, MAT.Fabric)
    fl.CastShadow = false
    for _, sx in ipairs({ -1, 1 }) do light(B, sx * 5.6, 9.2, 5.6, 14, 1.3) end
    B.top, B.smokeAt, B.lit = 19, V(0, 15, -3.5), 0.8
  end
  -- 公园（2 × 2）：草地、十字甬道、中间喷泉、四棵树、长椅、路灯
  BUILD.park = function(B, W, Dd)
    box(B, W - 0.4, 0.3, Dd - 0.4, 0, 0.05, 0, RGB(80, 94, 58), MAT.Grass)
    box(B, W - 0.4, 0.06, 2, 0, 0.22, 0, RGB(196, 188, 168), MAT.Pavement)
    box(B, 2, 0.06, Dd - 0.4, 0, 0.22, 0, RGB(196, 188, 168), MAT.Pavement)
    cylY(B, 0.7, 5.2, 0, 0.55, 0, RGB(200, 194, 182), MAT.Limestone)
    local water = cylY(B, 0.12, 4.6, 0, 0.86, 0, RGB(86, 132, 136), MAT.Glass)
    water.Transparency = 0.25
    cylY(B, 1.6, 0.5, 0, 1.4, 0, RGB(206, 200, 188), MAT.Limestone)
    cylY(B, 0.3, 1.6, 0, 2.2, 0, RGB(206, 200, 188), MAT.Limestone)
    for _, q in ipairs({ { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } }) do
      tree(B, q[1] * 4.4, q[2] * 4.4, 0.9 + rnd(B, q[1] + q[2] * 3 + 9) * 0.35)
      tree(B, q[1] * 6.2, q[2] * 2.4, 0.7, "bush")
      -- 长椅
      box(B, 1.8, 0.14, 0.55, q[1] * 3.4, 0.55, q[2] * 1.5, RGB(120, 86, 56), MAT.WoodPlanks)
      box(B, 1.8, 0.5, 0.1, q[1] * 3.4, 0.8, q[2] * 1.75, RGB(120, 86, 56), MAT.WoodPlanks)
    end
    lamp(B, 2.4, 2.4, 3.2)
    lamp(B, -2.4, -2.4, 3.2)
    B.top, B.smokeAt, B.lit = 4, V(0, 2, 0), 0
  end

  -- 建一座：key、占地（格）、种子
  -- 做旧（同一个「过于卡通风」）：落地的大块墙脚下一圈深一点的脏带（雨水溅的、积灰），屋檐下一道浅浅的水渍——
  --   只给立在地上、高过 2 格的墙（混凝土、灰泥、砖、石、旧铁皮），不碰玻璃、路面、树
  local WEATHER = { [MAT.Concrete] = true, [MAT.Plaster] = true, [MAT.Brick] = true, [MAT.Limestone] = true, [MAT.CorrodedMetal] = true, [MAT.Granite] = true }
  local function weather(B)
    local list = {}
    for _, e in ipairs(B.parts) do
      local p = e.p
      if p.ClassName == "Part" and p.Shape == Enum.PartType.Block and WEATHER[p.Material] and not e.grp then
        local sz = p.Size
        local y0 = e.off.Position.Y - sz.Y / 2
        local axisOk = abs(e.off.UpVector.Y) > 0.99
        if axisOk and sz.Y >= 2 and y0 > -0.6 and y0 < 0.7 and sz.X > 1.2 and sz.Z > 1.2 then list[#list + 1] = e end
      end
    end
    for _, e in ipairs(list) do
      local p = e.p
      local sz = p.Size
      local y0 = e.off.Position.Y - sz.Y / 2
      local col = p.Color:Lerp(RGB(46, 40, 34), 0.32)
      local band = P(B, V(sz.X + 0.06, 0.55, sz.Z + 0.06), CF(e.off.Position.X, y0 + 0.27, e.off.Position.Z) * (e.off - e.off.Position), col, p.Material)
      band.CastShadow = false
      -- 顶上一道水渍
      local stain = P(B, V(sz.X + 0.04, 0.22, sz.Z + 0.04), CF(e.off.Position.X, y0 + sz.Y - 0.3, e.off.Position.Z) * (e.off - e.off.Position), p.Color:Lerp(RGB(70, 66, 60), 0.18), p.Material)
      stain.CastShadow = false
    end
  end
  function Art.build(B, key, w, d, civ)
    local W, Dd = w * CELL, d * CELL
    if key == "civ" then
      Art.civ(B, W, Dd, civ and civ.kind or "house", civ and civ.fl or 2, B.seed)
    elseif BUILD[key] then
      BUILD[key](B, W, Dd)
    else
      slab(B, W, Dd)
      box(B, W - 2, 4, Dd - 2, 0, 2, 0, B.pal.wall, MAT.Concrete)
    end
    weather(B)
    return B
  end
end

return Art

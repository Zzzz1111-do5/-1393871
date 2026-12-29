--!optimize 2
-- 全面大战场（客户端）——机库厂房、停机坪的布景（HangarStage.lua 管镜头和对外的接口，这里只管搭：地、墙、窗、门外、灯、杂物）
--   12-27 用户「把整个游戏各种细节跟观感全部拉满」，对着 12-16、12-19 两张真机截图重做：
--   · 比例：原来油桶 2.2 米高、轮胎直径 2.5 米、木箱 2.5 米见方，比坦克车体还高——坦克摆在旁边像玩具。现在全部按真实尺寸
--     （1 米 = 2.8 格：200 升油桶直径 0.585 × 高 0.88 米，负重轮直径 0.81 米，弹药箱 1 米长，工作台 0.9 米高……）
--   · 光：原来十几盏很强的黄灯从头顶直打，地面过曝发黄、黄线像灯管、墙全黑、车身背光。现在是上午的太阳从右边一排高窗斜着照进来
--     （地上一格一格的窗影，车的右前方受光），另一头的大门敞着、门外是晒亮的院子，灯只补光；整套光照在 LightLooks 的 "hangar"
--   · 地面：一块块水泥板真的隔着缝（底下有一层深色），深浅略有不同；漆线磨得断断续续；油渍、轮胎黑印用自带的烟团贴图，边缘是软的
--   · 东西：发动机台架、负重轮、摊开的一段履带、炮弹、工具车、气瓶车、叉车、货架、盖篷布的卡车、吊着的动力舱
--   坐标：原点在车底下的地面正中，车头朝 −Z；默认镜头在 (+34, 12, −47) 往 −X +Z 方向看，能看见离地约 30 格以下的墙和远处的大门
--   贴地的东西分层，每层差 0.06 格以上（tools/mock/hangarzfight.lua 查「抢深度」：用户 11-27「开始游戏的那个仓库有些频闪」）：
--     0 水泥板 · 0.06 漆线 · 0.12 污渍（贴在全透明的薄片上）
local Set = {}

local RGB = Color3.fromRGB
local V = Vector3.new
local CF = CFrame.new
local ANG = CFrame.Angles
local MAT = Enum.Material
local PT = Enum.PartType
local rad = math.rad
local UP = ANG(0, 0, math.pi / 2)   -- 圆柱的轴（X）竖起来
local SMOKE = "rbxasset://textures/particles/smoke_main.dds"             -- 白色柔软的一团（染色）
local SOOT = "rbxasset://textures/particles/explosion01_smoke_main.dds"  -- 深灰黑、团块明显
local GLOW = "rbxasset://textures/particles/explosion01_implosion_main.dds"   -- 柔边圆点

Set.HX, Set.Z0, Set.Z1, Set.HY, Set.RISE = 96, -124, 156, 62, 15   -- 半宽、近端墙、远端墙、檐口高、屋脊比檐口高多少
local HX, Z0, Z1, HY, RISE = Set.HX, Set.Z0, Set.Z1, Set.HY, Set.RISE
local LEN, ZC = Z1 - Z0, (Z0 + Z1) / 2

-- 正在搭的那一处：原点、放进哪个 Model
local AT, ROOT = CF(), nil
local function P(name, size, cf, color, mat, shape)
  local p = Instance.new("Part")
  p.Name = name
  if shape then p.Shape = shape end
  p.Size = size
  p.CFrame = AT * cf
  p.Color = color
  p.Material = mat or MAT.SmoothPlastic
  p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
  p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
  if math.max(size.X, size.Y, size.Z) < 1.3 then p.CastShadow = false end   -- 螺栓、把手这些小件：影子看不出来，省掉
  p.Parent = ROOT
  return p
end
-- 斜面（WedgePart：斜面从 +Z 那头的顶边落到 −Z 那头的底边）
local function wedge(name, size, cf, color, mat)
  local p = Instance.new("WedgePart")
  p.Name = name
  p.Size = size
  p.CFrame = AT * cf
  p.Color = color
  p.Material = mat or MAT.SmoothPlastic
  p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
  p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
  p.Parent = ROOT
  return p
end
-- 椭球（方块挂一个球形的网格）
local function egg(name, size, cf, color, mat)
  local p = P(name, size, cf, color, mat)
  local m = Instance.new("SpecialMesh")
  m.MeshType = Enum.MeshType.Sphere
  m.Parent = p
  return p
end
-- 竖着的圆柱：底在 y0
local function vcyl(name, h, d, x, y0, z, color, mat) return P(name, V(h, d, d), CF(x, y0 + h / 2, z) * UP, color, mat, PT.Cylinder) end
-- 某个小件（局部坐标系 c）里的方块 / 圆柱
local function box(c, name, sx, sy, sz, x, y, z, color, mat) return P(name, V(sx, sy, sz), c * CF(x, y, z), color, mat) end
local function rod(c, name, len, d, x, y, z, color, mat, rot) return P(name, V(len, d, d), c * CF(x, y, z) * (rot or UP), color, mat, PT.Cylinder) end
-- 两点之间一根方杆 / 圆管（局部坐标系 c）
local function between(p0, p1)
  local mid, d = (p0 + p1) / 2, p1 - p0
  if math.abs(d.X) + math.abs(d.Z) < 1e-3 then return CF(mid) * ANG(math.pi / 2, 0, 0), d.Magnitude end
  return CFrame.lookAt(mid, p1), d.Magnitude
end
local function bar(c, name, p0, p1, w, h, color, mat)
  local cf, l = between(p0, p1)
  return P(name, V(w, h, l), c * cf, color, mat)
end
local function tube(c, name, p0, p1, d, color, mat)
  local cf, l = between(p0, p1)
  return P(name, V(l, d, d), c * cf * ANG(0, math.pi / 2, 0), color, mat, PT.Cylinder)
end
local function quiet(p) p.CastShadow = false return p end

-- 贴地的软污渍：全透明的薄片，朝上那一面贴自带的烟团贴图（染深色）
local function soft(x, z, sx, sz, yaw, color, tr, tex, y)
  local c = P("Stain", V(sx, 0.05, sz), CF(x, y or 0.095, z) * ANG(0, yaw or 0, 0), color)
  c.Transparency = 1
  c.CastShadow = false
  local d = Instance.new("Decal")
  d.Face = Enum.NormalId.Top
  d.Texture = tex or SOOT
  d.Color3 = color
  d.Transparency = tr or 0
  d.Parent = c
  return c
end
local function mixC(a, b, t) return a:Lerp(b, t) end

-- 颜色：水泥、钢、砖都压暗一档（太阳照到的地方自己会亮起来）
local CONC, CONC2, CONC3 = RGB(112, 110, 104), RGB(92, 91, 86), RGB(126, 123, 114)
local STEEL, STEEL2, DARK = RGB(84, 90, 92), RGB(62, 67, 69), RGB(30, 31, 33)
local SIDING, ROOF = RGB(104, 110, 108), RGB(66, 70, 70)
local BRICK, DADO, CREAM = RGB(116, 94, 82), RGB(70, 84, 78), RGB(158, 152, 134)
local YEL, BLACK = RGB(172, 138, 52), RGB(27, 27, 29)
local RED, OLIVE, OLIVE2 = RGB(128, 42, 36), RGB(78, 84, 60), RGB(64, 70, 50)
local WOOD, WOOD2 = RGB(128, 104, 72), RGB(104, 82, 56)
local RUBBER, BRASS = RGB(28, 28, 30), RGB(150, 118, 62)
local COLS = {}
for k = 0, 6 do COLS[k + 1] = Z0 + 20 + k * 40 end   -- 柱子的 z：−104、−64、−24、16、56、96、136
local PX0, PX1, PZ0, PZ1, PD = 36, 46, -6, 58, 7   -- 检修地沟：车右边一条，7 格深
local SILL, HEAD = 14, 54   -- 窗台、窗顶离地（5 米、19 米）：二十来度高的太阳从这里照进来，光正好铺到车底下和车身上

---------------------------------------------------------------- 地面

local function floor()
  local rng = Random.new(41)
  local X = { -96, -64, -32, 0, 32, 64, 96 }
  local g = 0.13
  local function slab(x0, x1, z0, z1, col)
    if x1 - x0 < 0.3 or z1 - z0 < 0.3 then return end
    P("Floor", V(x1 - x0, 0.8, z1 - z0), CF((x0 + x1) / 2, -0.4, (z0 + z1) / 2), col, MAT.Concrete)
  end
  local ex0, ex1, ez0, ez1 = PX0 - 0.9, PX1 + 0.9, PZ0 - 0.9, PZ1 + 0.9   -- 地沟连边框占的那一块
  for i = 1, #X - 1 do
    for k = 0, 8 do
      local x0, x1 = X[i] + g, X[i + 1] - g
      local z0, z1 = Z0 + k * LEN / 9 + g, Z0 + (k + 1) * LEN / 9 - g
      local col = mixC(CONC, (rng:NextNumber() < 0.5) and CONC2 or CONC3, rng:NextNumber() * 0.34)
      if x1 > ex0 and x0 < ex1 and z1 > ez0 and z0 < ez1 then   -- 这一块被地沟切开
        slab(x0, ex0, z0, z1, col)
        slab(ex1, x1, z0, z1, col)
        slab(ex0, ex1, z0, math.min(z1, ez0), col)
        slab(ex0, ex1, math.max(z0, ez1), z1, col)
      else
        slab(x0, x1, z0, z1, col)
      end
    end
  end
  -- 板缝底下的一层（深色，低 0.3 格）
  local U = RGB(44, 43, 41)
  local function under(x0, x1, z0, z1) P("SubFloor", V(x1 - x0, 1.4, z1 - z0), CF((x0 + x1) / 2, -1.0, (z0 + z1) / 2), U, MAT.Concrete) end
  under(-HX, PX0 - 0.2, Z0, Z1)
  under(PX1 + 0.2, HX, Z0, Z1)
  under(PX0 - 0.2, PX1 + 0.2, Z0, PZ0 - 0.2)
  under(PX0 - 0.2, PX1 + 0.2, PZ1 + 0.2, Z1)

  -- 检修地沟：沟壁、台阶、沿边一圈黄黑相间的角钢、沟里两排灯
  local pcx, pcz, pw, pl = (PX0 + PX1) / 2, (PZ0 + PZ1) / 2, PX1 - PX0, PZ1 - PZ0
  P("PitFloor", V(pw + 1.2, 1, pl + 1.2), CF(pcx, -PD - 0.5, pcz), RGB(58, 57, 54), MAT.Concrete)
  P("PitWall", V(0.6, PD - 0.4, pl + 1.2), CF(PX0 - 0.38, -0.4 - (PD - 0.4) / 2, pcz), CONC2, MAT.Concrete)
  P("PitWall", V(0.6, PD - 0.4, pl + 1.2), CF(PX1 + 0.38, -0.4 - (PD - 0.4) / 2, pcz), CONC2, MAT.Concrete)
  P("PitWall", V(pw + 0.16, PD - 0.4, 0.6), CF(pcx, -0.4 - (PD - 0.4) / 2, PZ0 - 0.38), CONC2, MAT.Concrete)
  P("PitWall", V(pw + 0.16, PD - 0.4, 0.6), CF(pcx, -0.4 - (PD - 0.4) / 2, PZ1 + 0.38), CONC2, MAT.Concrete)
  for i = 0, 7 do P("PitStep", V(pw - 1, 0.7, 1.0), CF(pcx, -0.75 - i * 0.82, PZ0 + 0.7 + i * 1.0), CONC2, MAT.Concrete) end
  local function edge(x0, z0, x1, z1)   -- 沿边一段段黄黑
    local dx, dz = x1 - x0, z1 - z0
    local L = math.abs(dx) + math.abs(dz)
    local n = math.max(1, math.floor(L / 2.1 + 0.5))
    for i = 0, n - 1 do
      local u = (i + 0.5) / n
      local along = L / n
      local wide = math.abs(dx) > math.abs(dz)
      P("PitEdge", V(wide and along or 0.9, 0.5, wide and 0.9 or along), CF(x0 + dx * u, -0.19, z0 + dz * u), (i % 2 == 0) and YEL or DARK, MAT.Metal)
    end
  end
  edge(PX0 - 0.45, PZ0 - 0.9, PX0 - 0.45, PZ1 + 0.9)
  edge(PX1 + 0.45, PZ0 - 0.9, PX1 + 0.45, PZ1 + 0.9)
  edge(PX0, PZ0 - 0.45, PX1, PZ0 - 0.45)
  edge(PX0, PZ1 + 0.45, PX1, PZ1 + 0.45)
  for _, s in ipairs({ -1, 1 }) do
    for i = 0, 4 do
      local z = PZ0 + 14 + i * 11
      local x = (s < 0) and PX0 + 0.12 or PX1 - 0.12
      quiet(P("PitLamp", V(0.24, 0.34, 3.4), CF(x, -2.6, z), RGB(226, 234, 236), MAT.Neon))
    end
  end
  for i = 0, 1 do
    local h = P("PitLight", V(1, 1, 1), CF(pcx, -3, PZ0 + 20 + i * 24), BLACK)
    h.Transparency, h.CastShadow = 1, false
    local pl2 = Instance.new("PointLight")
    pl2.Range, pl2.Brightness, pl2.Color = 18, 0.9, RGB(214, 230, 236)
    pl2.Parent = h
  end

  -- 漆线：磨旧了——一段段长短不一，深浅不同，隔几段缺一小块
  local lr = Random.new(7)
  local L1, L2, L3 = RGB(168, 136, 58), RGB(154, 128, 68), RGB(138, 122, 82)
  local function line(x0, z0, x1, z1, w, solid)
    local dx, dz = x1 - x0, z1 - z0
    local L = math.abs(dx) + math.abs(dz)
    local wide = math.abs(dx) > math.abs(dz)
    local a = 0
    while a < L - 0.05 do
      local b = math.min(L, a + lr:NextNumber(3.5, 11))
      if L - b < 1.2 then b = L end
      local r = lr:NextNumber()
      local col = (r < 0.5) and L1 or ((r < 0.82) and L2 or L3)
      local ww = w * (solid and 1 or lr:NextNumber(0.9, 1.04))
      local u = (a + b) / 2 / L
      quiet(P("Line", V(wide and (b - a) or ww, 0.1, wide and ww or (b - a)), CF(x0 + dx * u, 0.01, z0 + dz * u), col, MAT.Concrete))
      a = b + ((not solid and lr:NextNumber() < 0.3 and b < L) and lr:NextNumber(0.25, 1.5) or 0)
    end
  end
  line(-27, Z0 + 14, -27, Z1 - 6, 0.5)
  line(27, Z0 + 14, 27, Z1 - 6, 0.5)
  for _, s in ipairs({ -1, 1 }) do   -- 停车框（四角断开留 L 形）
    line(s * 13, -20, s * 13, 20, 0.36)
    line(-9, s * 24, 9, s * 24, 0.36)
    for _, t in ipairs({ -1, 1 }) do
      line(s * 13, t * 20.4, s * 13, t * 24.18, 0.62, true)
      line(s * 12.69, t * 23.87, s * 9.4, t * 23.87, 0.62, true)
    end
  end
  line(-57.4, Z1 - 5, 57.4, Z1 - 5, 0.6)
  -- 通道边上的禁停区：斜线
  for i = 0, 8 do
    local z = 66 + i * 3.4
    quiet(P("Line", V(0.42, 0.1, 9.6), CF(-40, 0.01, z) * ANG(0, rad(52), 0), (i % 3 == 1) and L3 or L2, MAT.Concrete))
  end
  -- 排水沟：左边一条，格栅盖板嵌在地里
  P("DrainFrame", V(0.3, 0.6, LEN - 40), CF(-49.4, -0.24, ZC), STEEL2, MAT.Metal)
  P("DrainFrame", V(0.3, 0.6, LEN - 40), CF(-46.6, -0.24, ZC), STEEL2, MAT.Metal)
  P("Drain", V(2.5, 0.5, LEN - 40.4), CF(-48, -0.13, ZC), RGB(24, 25, 26), MAT.Metal)
  for i = 0, 78 do quiet(P("DrainBar", V(2.34, 0.14, 0.9), CF(-48, 0.12, Z0 + 23 + i * 3), RGB(70, 73, 74), MAT.DiamondPlate)) end

  -- 软污渍：油渍、水痕、进出大门的轮胎黑印；互相不压
  for _, s in ipairs({
    { -5, -30, 9, 7, 0.4 }, { 7.5, 30, 8, 10, 1.1 }, { -19, 9, 7, 9, 0.2 }, { 19.5, -9, 8, 6, 2.0 }, { -20, -34, 10, 8, 0.9 }, { 20, 40, 7, 7, 0.1 },
    { -37, 30, 12, 9, 0.7 }, { -38, -14, 9, 11, 1.5 }, { 56, 8, 10, 8, 0.3 }, { 58, -30, 12, 10, 2.4 }, { -66, 26, 14, 9, 0.5 }, { -20, 72, 12, 9, 1.9 },
    { 18, 86, 11, 13, 0.6 }, { 4, 118, 15, 10, 2.8 }, { -36, 108, 11, 9, 0.2 }, { 60, 92, 12, 12, 1.2 }, { 5, -66, 13, 10, 0.4 }, { -34, -70, 12, 12, 2.2 },
  }) do
    soft(s[1], s[2], s[3], s[4], s[5], RGB(255, 255, 255), 0.08, SOOT)
    if s[3] > 9 then soft(s[1] + 0.8, s[2] - 0.6, s[3] * 0.5, s[4] * 0.5, s[5] + 1, RGB(24, 22, 20), 0, SMOKE, 0.155) end
  end
  for _, x in ipairs({ -4.6, 4.6 }) do   -- 履带进出压黑的两道（从停车框一直到大门外）
    for i = 0, 11 do soft(x + math.sin(i * 1.7) * 0.25, 30 + i * 10.5, 2.6, 13, 0, RGB(20, 19, 18), 0.12, SMOKE) end
  end
  for i = 0, 6 do soft(27.5, -100 + i * 38, 9, 30, 0, RGB(196, 188, 170), 0.55, SMOKE) end   -- 走人的道上蹭白了
end

---------------------------------------------------------------- 墙、窗、柱子、屋顶

local function walls()
  local rng = Random.new(19)
  for _, s in ipairs({ -1, 1 }) do
    -- 侧墙的一条：xi 里面那一面离正中多远，往外 t 厚
    local function run(name, t, xi, y0, y1, z0, z1, col, mat) return P(name, V(t, y1 - y0, z1 - z0), CF(s * (xi + t / 2), (y0 + y1) / 2, (z0 + z1) / 2), col, mat) end
    run("Dado", 3.4, HX - 0.4, 0, 5.6, Z0 - 3, Z1 + 3, DADO, MAT.Concrete)
    run("DadoStrip", 3.5, HX - 0.5, 5.6, 6.0, Z0 - 3, Z1 + 3, CREAM, MAT.Concrete)
    run("WallBrick", 3, HX, 6.0, SILL - 1, Z0 - 3, Z1 + 3, BRICK, MAT.Brick)
    run("Sill", 4.2, HX - 0.9, SILL - 1, SILL, Z0 - 3, Z1 + 3, CONC3, MAT.Concrete)
    -- 窗间墙：每根柱子后面一段，两头各一段
    for _, z in ipairs(COLS) do run("Pier", 3, HX, SILL, HEAD, z - 3, z + 3, BRICK, MAT.Brick) end
    run("Pier", 3, HX, SILL, HEAD, Z0 - 3, COLS[1] - 3, mixC(BRICK, DARK, 0.06), MAT.Brick)
    run("Pier", 3, HX, SILL, HEAD, COLS[#COLS] + 3, Z1 + 3, mixC(BRICK, DARK, 0.06), MAT.Brick)
    run("Lintel", 3.6, HX - 0.6, HEAD, HEAD + 1.4, Z0 - 3, Z1 + 3, STEEL, MAT.Metal)
    run("Siding", 1.2, HX + 0.5, HEAD + 1.4, HY + 2.4, Z0 - 3, Z1 + 3, SIDING, MAT.Metal)
    -- 窗：34 × 40 格一樘，细钢格子（竖 9 根、横 7 根），一整块旧玻璃；零星几格换成了铁皮、木板（光斑跟着缺几块）
    for i = 1, #COLS - 1 do
      local zc = (COLS[i] + COLS[i + 1]) / 2
      local x = s * (HX + 1.6)
      local pane = P("Window", V(0.16, HEAD - SILL, 34), CF(x, (SILL + HEAD) / 2, zc), RGB(188, 204, 204), MAT.Glass)
      pane.Transparency = 0.62
      pane.CastShadow = false
      for k = 0, 8 do
        local edgeK = (k == 0 or k == 8)
        P("WinBar", V(edgeK and 0.9 or 0.7, HEAD - SILL, edgeK and 0.8 or ((k == 4) and 0.62 or 0.4)), CF(x, (SILL + HEAD) / 2, zc - 17 + k * 4.25 + ((k == 0) and 0.4 or ((k == 8) and -0.4 or 0))), STEEL2, MAT.Metal)
      end
      for k = 0, 6 do
        local edgeK = (k == 0 or k == 6)
        local y = SILL + k * (HEAD - SILL) / 6 + ((k == 0) and 0.35 or ((k == 6) and -0.35 or 0))
        P("WinBar", V(edgeK and 0.78 or 0.56, edgeK and 0.7 or ((k == 3) and 0.6 or 0.4), 33.4), CF(x, y, zc), STEEL2, MAT.Metal)
      end
      local used = {}
      for _ = 1, rng:NextInteger(1, 4) do
        local a, b = rng:NextInteger(0, 7), rng:NextInteger(0, 5)
        local wood = rng:NextNumber() < 0.4
        if not used[a * 10 + b] then
          used[a * 10 + b] = true
          P("WinPatch", V(wood and 0.43 or 0.34, (HEAD - SILL) / 6 - 0.3, 4.0), CF(x, SILL + (b + 0.5) * (HEAD - SILL) / 6, zc - 17 + (a + 0.5) * 4.25),
            wood and WOOD2 or RGB(92, 96, 94), wood and MAT.WoodPlanks or MAT.CorrodedMetal)
        end
      end
    end
    -- 柱子：工字钢（两片翼缘、一片腹板），柱脚一墩水泥，刷黄黑警示色
    for ci, z in ipairs(COLS) do
      local x = s * (HX - 3)
      P("ColFlange", V(0.6, HY - 1.4, 4.4), CF(s * (HX - 1.0), 1.4 + (HY - 1.4) / 2, z), STEEL, MAT.Metal)
      P("ColFlange", V(0.6, HY - 1.4, 4.4), CF(s * (HX - 5.0), 1.4 + (HY - 1.4) / 2, z), STEEL, MAT.Metal)
      P("ColWeb", V(3.4, HY - 1.4, 0.5), CF(x, 1.4 + (HY - 1.4) / 2, z), STEEL, MAT.Metal)
      P("ColBase", V(5.8, 0.5, 5.6), CF(x, 1.65, z), STEEL2, MAT.Metal)
      P("ColFoot", V(6.4, 1.4, 6.2), CF(x, 0.7, z), CONC3, MAT.Concrete)
      for j = 0, 3 do   -- 护角：四道黄黑
        P("ColGuard", V(0.5, 1.1, 4.8), CF(s * (HX - 5.5), 2.45 + j * 1.1, z), (j % 2 == 0) and YEL or DARK, MAT.Metal)
      end
      P("Corbel", V(7, 2.2, 3.8), CF(s * (HX - 6.6), HY - 12.2, z), STEEL, MAT.Metal)
      if ci % 2 == 0 then   -- 灭火器、它的红牌
        rod(CF(s * (HX - 5.9), 0, z), "Extinguisher", 1.5, 0.5, 0, 3.6, 2.9, RGB(150, 34, 28), MAT.Metal)
        rod(CF(s * (HX - 5.9), 0, z), "ExtValve", 0.34, 0.2, 0, 4.5, 2.9, DARK, MAT.Metal)
        P("ExtSign", V(0.08, 0.9, 0.9), CF(s * (HX - 5.4), 6.6, z), RGB(150, 40, 34))
      end
    end
    -- 沿墙的管子：消防红管、两根灰的线管，每根柱子一道卡箍
    for _, q in ipairs({ { 9.4, 0.7, RGB(124, 44, 38) }, { 10.7, 0.46, RGB(112, 116, 116) }, { 11.5, 0.36, RGB(112, 116, 116) } }) do
      P("Pipe", V(LEN - 4, q[2], q[2]), CF(s * (HX - 0.52), q[1], ZC) * ANG(0, math.pi / 2, 0), q[3], MAT.Metal, PT.Cylinder)
      for i = 0, 13 do quiet(P("PipeClip", V(0.9, q[2] + 0.2, 0.24), CF(s * (HX - 0.5), q[1], Z0 + 10 + i * 20), STEEL2, MAT.Metal)) end
    end
  end

  -- 山墙：dw × dh 的大门；open 敞着（门扇推到两边，只露一条边）
  local function endWall(z, dir, dw, dh, open)
    local side = HX - dw / 2
    for _, s in ipairs({ -1, 1 }) do
      local cx = s * (dw / 2 + side / 2)
      local ew = side - 0.8
      P("EndDado", V(ew, 5.6, 3.4), CF(s * (dw / 2 + 0.32 + ew / 2), 2.8, z + dir * 1.3), DADO, MAT.Concrete)
      P("EndStrip", V(ew, 0.4, 3.52), CF(s * (dw / 2 + 0.32 + ew / 2), 5.8, z + dir * 1.24), CREAM, MAT.Concrete)
      P("EndBrick", V(side + 2, dh - 6, 3), CF(cx, 6 + (dh - 6) / 2, z + dir * 1.5), BRICK, MAT.Brick)
      -- 门边的角钢，下半截黄黑
      P("DoorJamb", V(1.0, dh - 6, 4), CF(s * (dw / 2 - 0.3), 6 + (dh - 6) / 2, z + dir * 1.2), STEEL2, MAT.Metal)
      for j = 0, 4 do P("DoorJamb", V(1.1, 1.2, 4.1), CF(s * (dw / 2 - 0.3), 0.6 + j * 1.2, z + dir * 1.2), (j % 2 == 0) and YEL or DARK, MAT.Metal) end
    end
    P("DoorBeam", V(dw + 14, 2.6, 4.4), CF(0, dh + 1.3, z + dir * 1.0), STEEL, MAT.Metal)
    P("EndTop", V(2 * HX + 4, HY - dh + RISE - 2.6, 1.2), CF(0, dh + 2.6 + (HY - dh + RISE - 2.6) / 2, z + dir * 1.4), SIDING, MAT.Metal)
    for k = -11, 11 do P("EndRib", V(0.7, HY - dh - 3, 0.5), CF(k * 8, dh + 2.7 + (HY - dh - 3) / 2, z + dir * 0.6), mixC(SIDING, DARK, 0.18), MAT.Metal) end
    P("DoorTrack", V(dw + 40, 0.9, 1.4), CF(0, dh - 0.45, z + dir * 4.4), STEEL2, MAT.Metal)
    local DOOR, RIB = RGB(74, 88, 80), RGB(60, 72, 66)
    for _, s in ipairs({ -1, 1 }) do
      local lw = dw / 2 - 0.2
      local cx = open and s * (dw / 2 + lw / 2 - 7) or s * (dw / 4)
      P("Door", V(lw, dh - 0.6, 0.8), CF(cx, dh / 2 + 0.1, z + dir * 4.6), DOOR, MAT.Metal)
      local n = math.floor(lw / 4)
      for k = 0, n do
        local x = cx - lw / 2 + 0.6 + k * (lw - 1.2) / n
        if not open or math.abs(x) < dw / 2 + 0.5 then P("DoorRib", V(0.5, dh - 1.6, 0.5), CF(x, dh / 2 + 0.1, z + dir * 4.0), RIB, MAT.Metal) end
      end
      for _, y in ipairs({ 1.2, dh * 0.34, dh * 0.67, dh - 1.6 }) do P("DoorRail", V(lw - 0.4, 0.9, 0.4), CF(cx, y, z + dir * 4.02), RIB, MAT.Metal) end
      if not open then   -- 关着的门底下透一线光
        quiet(P("DoorGlow", V(lw - 1, 0.12, 0.3), CF(cx, 0.1, z + dir * 5.2), RGB(236, 226, 204), MAT.Neon))
      end
    end
  end
  endWall(Z1, 1, 116, 46, true)
  endWall(Z0, -1, 72, 38, false)
  -- 门边墙上刷的编号（旧白漆）
  for _, q in ipairs({ { 77, 22, Z1 - 0.06, Enum.NormalId.Front, "07" }, { -77, 22, Z1 - 0.06, Enum.NormalId.Front, "07" }, { 66, 22, Z0 + 0.06, Enum.NormalId.Back, "12" } }) do
    local b = P("DoorNo", V(16, 12, 0.1), CF(q[1], q[2], q[3]), BLACK)
    b.Transparency, b.CastShadow = 1, false
    local sg = Instance.new("SurfaceGui")
    sg.Face = q[4]
    sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
    sg.PixelsPerStud = 16
    sg.LightInfluence = 1
    sg.Parent = b
    local t = Instance.new("TextLabel")
    t.BackgroundTransparency = 1
    t.Size = UDim2.fromScale(1, 1)
    t.Font = Enum.Font.RobotoCondensed
    t.TextScaled = true
    t.TextColor3 = RGB(196, 192, 180)
    t.TextTransparency = 0.34
    t.Text = q[5]
    t.Parent = sg
  end

  -- 屋面：两坡，檩条、采光板；每根柱子上一榀桁架
  local sl = math.sqrt(HX * HX + RISE * RISE)
  local a = math.atan2(RISE, HX)
  for _, sd in ipairs({ -1, 1 }) do
    local base = CF(sd * HX / 2, HY + RISE / 2 + 1.2, ZC) * ANG(0, 0, -sd * a)
    P("Roof", V(sl + 3, 1.2, LEN + 14), base, ROOF, MAT.Metal)
    for _, dx in ipairs({ -40, -24, -8, 8, 24, 40 }) do P("Purlin", V(0.8, 1.1, LEN), base * CF(sd * dx, -1.1, 0), STEEL2, MAT.Metal) end
    for i = 1, #COLS - 1 do
      local zc = (COLS[i] + COLS[i + 1]) / 2 - ZC
      quiet(P("Skylight", V(13, 0.3, 26), base * CF(-sd * 16, -0.72, zc), RGB(196, 208, 214), MAT.Neon)).Transparency = 0.2
      for k = -2, 2 do P("SkyBar", V(13.4, 0.4, 0.4), base * CF(-sd * 16, -0.95, zc + k * 5.2), STEEL2, MAT.Metal) end
    end
  end
  local O = CF()
  local function hAt(x) return RISE * (1 - math.abs(x) / HX) end
  for _, z in ipairs(COLS) do
    P("Chord", V(2 * HX - 10, 1.2, 1.4), CF(0, HY, z), STEEL, MAT.Metal)
    for _, sd in ipairs({ -1, 1 }) do
      P("Rafter", V(sl - 4, 1.2, 1.2), CF(sd * HX / 2, HY + RISE / 2 - 0.5, z) * ANG(0, 0, -sd * a), STEEL, MAT.Metal)
      for k = 1, 5 do
        local x, xi = sd * k * HX / 6, sd * (k - 1) * HX / 6
        local h = hAt(x) - 0.5
        P("Post", V(0.7, h, 0.7), CF(x, HY + h / 2, z), STEEL, MAT.Metal)
        bar(O, "Web", V(x, HY, z), V(xi, HY + hAt(xi) - 0.7, z), 0.5, 0.5, STEEL, MAT.Metal)
      end
    end
    P("Post", V(0.9, RISE - 0.4, 0.9), CF(0, HY + (RISE - 0.4) / 2, z), STEEL, MAT.Metal)
  end
end

---------------------------------------------------------------- 门外的院子（大门敞着看出去；远处交给雾）

local function yard()
  local rng = Random.new(83)
  local A, B = RGB(150, 142, 124), RGB(138, 131, 115)
  for i = -3, 2 do   -- 水泥场：六列四排
    for k = 0, 3 do
      P("Yard", V(59.7, 1, 49.7), CF(i * 60 + 30, -0.62, Z1 + 9 + 25 + k * 50), mixC(A, B, rng:NextNumber()), MAT.Concrete)
    end
  end
  P("YardSub", V(364, 1, 206), CF(0, -0.95, Z1 + 107), RGB(70, 66, 58), MAT.Concrete)
  P("YardRamp", V(118, 0.9, 9.2), CF(0, -0.5, Z1 + 4.5), CONC2, MAT.Concrete)
  P("Sand", V(2040, 1, 1400), CF(0, -1.2, Z1 + 900), RGB(176, 152, 112), MAT.Sand)
  -- 集装箱：20 尺（17 × 7.25 × 6.8 格），波纹是一根根竖筋
  local function container(x, y, z, yaw, col)
    local c = CF(x, y, z) * ANG(0, yaw, 0)
    local d = mixC(col, DARK, 0.2)
    box(c, "Cont", 6.6, 6.9, 16.7, 0, 3.6, 0, col, MAT.Metal)
    for _, sx in ipairs({ -1, 1 }) do
      for k = 0, 11 do box(c, "ContRib", 0.2, 6.1, 0.6, sx * 3.36, 3.6, -7.4 + k * 1.345, d, MAT.Metal) end
      box(c, "ContRail", 0.36, 0.44, 17, sx * 3.3, 7.02, 0, d, MAT.Metal)
      box(c, "ContRail", 0.36, 0.46, 17, sx * 3.3, 0.29, 0, d, MAT.Metal)
      for _, sz in ipairs({ -1, 1 }) do box(c, "ContPost", 0.52, 7.36, 0.52, sx * 3.3, 3.68, sz * 8.34, d, MAT.Metal) end
      box(c, "ContDoor", 3.0, 6.2, 0.2, sx * 1.55, 3.6, -8.42, mixC(col, CREAM, 0.08), MAT.Metal)
      for k = 0, 1 do rod(c, "ContLock", 6.3, 0.16, sx * (0.7 + k * 1.5), 3.6, -8.6, STEEL, MAT.Metal) end
    end
  end
  container(44, 0, Z1 + 74, 0.5, RGB(116, 64, 48))
  container(50.6, 0, Z1 + 70.4, 0.5, RGB(70, 86, 96))
  container(47.4, 7.42, Z1 + 72.6, 0.47, RGB(88, 92, 70))
  container(24, 0, Z1 + 118, -0.3, RGB(92, 96, 74))
  container(-66, 0, Z1 + 96, 0.12, RGB(122, 112, 90))
  -- 对面的库房：一排拱顶
  for i = -1, 1 do
    local c = CF(i * 74 + 12, 0, Z1 + 236)
    local col = mixC(RGB(140, 138, 126), RGB(120, 118, 108), rng:NextNumber())
    box(c, "Shed", 60, 20, 46, 0, 9.5, 0, col, MAT.Concrete)
    for _, sd in ipairs({ -1, 1 }) do P("ShedRoof", V(32.6, 1, (sd > 0) and 49.3 or 49), c * CF(sd * 15.6, 22.6, 0) * ANG(0, 0, -sd * 0.21), RGB(104, 100, 92), MAT.CorrodedMetal) end
    box(c, "ShedGable", 58, 3, 45, 0, 20.9, 0, col, MAT.Concrete)
    box(c, "ShedDoor", 26, 15, 0.6, -6, 7.5, -23.2, RGB(84, 94, 86), MAT.Metal)
    for k = 0, 5 do box(c, "ShedRib", 0.5, 14.4, 0.4, -17.4 + k * 4.56, 7.5, -23.6, RGB(70, 78, 72), MAT.Metal) end
    box(c, "ShedWin", 8, 4, 0.5, 19, 11, -23.2, RGB(58, 70, 76), MAT.Glass)
  end
  -- 围栏、电线杆、水塔
  for i = 0, 22 do
    local x = -176 + i * 16
    vcyl("FencePost", 7, 0.4, x, -0.4, Z1 + 206, RGB(120, 118, 110), MAT.Metal)
  end
  for _, y in ipairs({ 2, 4.2, 6.4 }) do P("FenceRail", V(352, 0.18, 0.18), CF(0, y, Z1 + 206), RGB(120, 118, 110), MAT.Metal) end
  for i = 0, 3 do
    local x = -104 + i * 66
    vcyl("Pole", 26, 0.8, x, -0.4, Z1 + 214, WOOD2, MAT.Wood)
    P("PoleArm", V(0.4, 0.4, 6.4), CF(x, 23.4, Z1 + 214), WOOD2, MAT.Wood)
    if i < 3 then for _, dz in ipairs({ -2.8, 2.8 }) do quiet(P("Wire", V(66, 0.08, 0.08), CF(x + 33, 23.8, Z1 + 214 + dz), DARK, MAT.Metal)) end end
  end
  do
    local c = CF(-32, 0, Z1 + 300)
    for _, q in ipairs({ { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } }) do bar(c, "TowerLeg", V(q[1] * 9, -1, q[2] * 9), V(q[1] * 6, 40, q[2] * 6), 1, 1, STEEL, MAT.Metal) end
    rod(c, "TowerTank", 13, 20, 0, 46.5, 0, RGB(146, 146, 136), MAT.CorrodedMetal)
    rod(c, "TowerCap", 1.4, 21, 0, 53.7, 0, RGB(110, 106, 98), MAT.CorrodedMetal)
  end
  -- 远山：压扁的球一个压一个连成一道，雾里只剩影子（地平线底下的天是深蓝的：山把那一条挡住）
  for i, h in ipairs({ 78, 104, 86, 128, 96, 118, 82, 110, 74 }) do
    quiet(egg("Hill", V(760, h * 2, 420), CF(-1700 + i * 340, -14, Z1 + 1380 + (i % 3) * 90), RGB(150, 132, 104), MAT.Sandstone))
  end
  for _, sx in ipairs({ -1, 1 }) do quiet(P("Sand", V(1100, 1, 2000), CF(sx * (HX + 6 + 550), -1.3, -300), RGB(176, 152, 112), MAT.Sand)) end
end

---------------------------------------------------------------- 灯

local WARM, COOL = RGB(255, 239, 214), RGB(214, 226, 240)
local function holder(name, x, y, z)
  local h = P(name, V(1, 1, 1), CF(x, y, z), BLACK)
  h.Transparency, h.CastShadow = 1, false
  return h
end
local shafts = {}   -- 窗里斜下来的光柱：{ h 零件, a0, a1, 窗心 }，方向按真的太阳方向摆（Set.sun）
local function lights()
  -- 吊着的钟形灯：灯杆、灯罩两截、灯口；照度只够在地上留一圈淡淡的亮
  local function lamp(x, z, bright, shadow, LY)
    LY = LY or 38
    P("LampRod", V(0.16, HY - LY - 2.4, 0.16), CF(x, LY + 2.4 + (HY - LY - 2.4) / 2, z), DARK, MAT.Metal)
    vcyl("LampCap", 1.1, 1.3, x, LY + 1.4, z, DADO, MAT.Metal)
    vcyl("LampShade", 1.0, 3.6, x, LY + 0.45, z, DADO, MAT.Metal)
    quiet(vcyl("LampBulb", 0.3, 2.9, x, LY + 0.1, z, WARM, MAT.Neon))
    local h = holder("LampLight", x, LY - 0.7, z)
    local sl = Instance.new("SpotLight")
    sl.Face = Enum.NormalId.Bottom
    sl.Angle, sl.Range, sl.Brightness = 104, 60, bright
    sl.Color = WARM
    sl.Shadows = shadow == true
    sl.Parent = h
  end
  for k = 0, 6 do
    lamp(-58, COLS[k + 1], 1.5)
    if k % 2 == 0 then lamp(58, COLS[k + 1], 1.2) end
  end
  lamp(0, 24, 1.2, true, 52)   -- 车头顶上两盏挂得高：镜头俯着看车时不挡
  lamp(0, -24, 1.0, true, 52)
  lamp(0, 96, 1.2)
  -- 墙上的弯脖子壁灯：在砖墙、墙裙上洗出一扇一扇的亮
  for _, q in ipairs({ { -1, -44 }, { -1, -4 }, { -1, 36 }, { -1, 74 }, { -1, 116 }, { 1, -44 }, { 1, 36 } }) do
    local s, z = q[1], q[2]
    local x = s * (HX - 0.4)
    P("WallArm", V(2.6, 0.18, 0.18), CF(x - s * 1.3, 13.2 - 0.62, z), DARK, MAT.Metal)
    vcyl("WallShade", 0.7, 1.7, x - s * 2.6, 11.75, z, DADO, MAT.Metal)
    quiet(vcyl("WallBulb", 0.2, 1.3, x - s * 2.6, 11.5, z, WARM, MAT.Neon))
    local h = holder("WallLight", x - s * 2.6, 11.0, z)
    local wl = Instance.new("SpotLight")
    wl.Face, wl.Angle, wl.Range, wl.Brightness, wl.Color = Enum.NormalId.Bottom, 118, 20, 1.5, WARM
    wl.Shadows = false
    wl.Parent = h
  end
  -- 天光：大门口往里漫进来的冷光、左墙窗子进来的天光
  local function sky(x, y, z, face, w, h, bright, range, col)
    local p = P("SkyFill", (face == Enum.NormalId.Front or face == Enum.NormalId.Back) and V(w, h, 1) or V(1, h, w), CF(x, y, z), BLACK)
    p.Transparency, p.CastShadow = 1, false
    local sf = Instance.new("SurfaceLight")
    sf.Face, sf.Angle, sf.Range, sf.Brightness, sf.Color = face, 130, range, bright, col
    sf.Shadows = false
    sf.Parent = p
  end
  sky(0, 24, Z1 - 1, Enum.NormalId.Front, 100, 40, 1.1, 60, COOL)
  for _, z in ipairs({ -44, 36, 116 }) do sky(-HX + 2, 30, z, Enum.NormalId.Right, 60, 30, 0.8, 60, COOL) end
  for _, z in ipairs({ -44, 36 }) do sky(HX - 8, 26, z, Enum.NormalId.Left, 60, 30, 0.7, 60, WARM) end
  -- 车尾那头一盏三脚架工作灯（props 里的灯架）打过来的轮廓光
  local w = holder("WorkLight", 9, 6.6, 31)
  w.CFrame = AT * CFrame.lookAt(V(9, 6.6, 31), V(0, 4, 4))
  local ws = Instance.new("SpotLight")
  ws.Face, ws.Angle, ws.Range, ws.Brightness, ws.Color = Enum.NormalId.Front, 70, 46, 2.2, RGB(255, 244, 226)
  ws.Shadows = true
  ws.Parent = w

end
-- 光柱、光里的灰
local function air()
  -- 光柱：右边每樘窗一束，柔边贴图，淡
  table.clear(shafts)
  for i = 1, #COLS - 1 do
    local zc = (COLS[i] + COLS[i + 1]) / 2
    local h = holder("Shaft", 0, 0, 0)
    local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
    a0.Parent, a1.Parent = h, h
    local b = Instance.new("Beam")
    b.Attachment0, b.Attachment1 = a0, a1
    b.Texture = GLOW
    b.TextureMode = Enum.TextureMode.Stretch
    b.TextureLength, b.TextureSpeed = 1, 0
    b.FaceCamera = true
    b.Segments = 1
    b.Width0, b.Width1 = 40, 46
    b.LightEmission, b.LightInfluence = 0.8, 0
    b.Color = ColorSequence.new(RGB(255, 236, 206))
    b.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.9), NumberSequenceKeypoint.new(0.5, 0.92), NumberSequenceKeypoint.new(1, 0.97) })
    b.Parent = h
    shafts[#shafts + 1] = { h = h, a0 = a0, a1 = a1, w = V(HX, (SILL + HEAD) / 2, zc) }
  end
  -- 光里的灰
  local src = P("Dust", V(80, 1, 130), CF(24, 30, 8), BLACK)
  src.Transparency, src.CastShadow = 1, false
  local em = Instance.new("ParticleEmitter")
  em.Name = "Motes"
  em.Texture = GLOW
  em.Color = ColorSequence.new(RGB(255, 240, 214))
  em.LightEmission, em.LightInfluence = 0.6, 0
  em.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.09), NumberSequenceKeypoint.new(1, 0.06) })
  em.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.2, 0.55), NumberSequenceKeypoint.new(0.8, 0.62), NumberSequenceKeypoint.new(1, 1) })
  em.Lifetime = NumberRange.new(14, 22)
  em.Rate = 16
  em.Speed = NumberRange.new(0.2, 0.7)
  em.SpreadAngle = Vector2.new(180, 180)
  em.Acceleration = V(0.03, -0.025, 0.03)
  em.EmissionDirection = Enum.NormalId.Bottom
  em.Parent = src
end
-- 太阳方向（指向太阳的单位向量，世界坐标；厂房没转过，和底座系一样）→ 光柱从窗心顺着光落到地上
function Set.sun(d)
  if typeof(d) ~= "Vector3" or d.Y < 0.12 or d.X < 0.15 then
    for _, s in ipairs(shafts) do s.h.CFrame = AT * CF(0, -400, 0) end   -- 太阳不从右边来：没有光柱
    return false
  end
  for _, s in ipairs(shafts) do
    local t = s.w.Y / d.Y
    s.h.CFrame = AT
    s.a0.Position = s.w
    s.a1.Position = s.w - d * t
  end
  return true
end

---------------------------------------------------------------- 杂物（都按真实尺寸；c：放哪儿、朝哪）

local function shade(c, x, z, sx, sz, tr)   -- 压在地上的一团柔和的暗（东西底下）
  local p = (c * CF(x, 0, z)).Position
  local _, yaw = (c - c.Position):ToOrientation()
  soft(p.X, p.Z, sx, sz, yaw, RGB(12, 12, 13), tr or 0.1, GLOW)
end

local function drum(c, x, z, col, y0)   -- 200 升油桶：直径 1.64、高 2.46
  y0 = y0 or 0
  rod(c, "Drum", 2.4, 1.6, x, y0 + 1.22, z, col, MAT.Metal)
  for _, y in ipairs({ 0.06, 0.86, 1.64, 2.4 }) do rod(c, "DrumRib", 0.12, 1.72, x, y0 + y + 0.02, z, mixC(col, DARK, 0.25), MAT.Metal) end
  rod(c, "DrumLid", 0.12, 1.44, x, y0 + 2.49, z, mixC(col, DARK, 0.4), MAT.Metal)
  rod(c, "DrumBung", 0.12, 0.2, x + 0.44, y0 + 2.57, z + 0.2, STEEL, MAT.Metal)
end
local function crate(c, x, y, z, yaw, col, l)   -- 弹药箱：1 米长的木箱，提手、铁皮包角、两道带
  local k = c * CF(x, y, z) * ANG(0, yaw or 0, 0)
  l = l or 2.9
  box(k, "Crate", l, 1.0, 1.16, 0, 0.56, 0, col, MAT.WoodPlanks)
  box(k, "CrateLid", l + 0.12, 0.12, 1.29, 0, 1.1, 0, mixC(col, DARK, 0.12), MAT.Wood)
  for _, sx in ipairs({ -1, 1 }) do
    box(k, "CrateBand", 0.2, 1.07, 1.42, sx * l * 0.3, 0.55, 0, mixC(col, DARK, 0.3), MAT.Wood)
    box(k, "CrateGrip", 0.16, 0.14, 0.6, sx * (l / 2 + 0.1), 0.7, 0, RGB(110, 100, 80), MAT.Fabric)
    box(k, "CrateLatch", 0.16, 0.24, 0.1, sx * l * 0.17, 0.96, -0.67, STEEL, MAT.Metal)
  end
end
local function pallet(c, x, y, z, yaw)
  local k = c * CF(x, y, z) * ANG(0, yaw or 0, 0)
  for i = 0, 4 do box(k, "Pallet", 3.36, 0.07, 0.4, 0, 0.375, -1.15 + i * 0.575, WOOD, MAT.WoodPlanks) end
  for _, sx in ipairs({ -1.5, 0, 1.5 }) do box(k, "PalletLeg", 0.26, 0.34, 2.7, sx, 0.17, 0, WOOD2, MAT.Wood) end
  return k
end
local function roadWheel(k, tyre)   -- 负重轮（轴朝局部 X）：直径 2.27、双轮片
  for _, sx in ipairs({ -0.44, 0.44 }) do
    rod(k, "Tyre", 0.58, 2.27, sx, 0, 0, tyre or RUBBER, MAT.Rubber, CF())
    rod(k, "Disc", 0.72, 1.66, sx, 0, 0, OLIVE, MAT.Metal, CF())
  end
  rod(k, "Hub", 1.74, 0.62, 0, 0, 0, OLIVE2, MAT.Metal, CF())
  for i = 0, 4 do
    local a = i / 5 * math.pi * 2
    rod(k, "DiscHole", 1.72, 0.36, 0, math.cos(a) * 0.55, math.sin(a) * 0.55, RGB(34, 36, 30), MAT.Metal, CF())
  end
end
local function toolCart(c)   -- 抽屉工具车：0.7 × 0.5 × 0.95 米
  shade(c, 0, 0, 4.2, 3.6, 0.15)
  box(c, "Cart", 1.9, 2.1, 1.3, 0, 1.4, 0, RED, MAT.Metal)
  for i = 0, 5 do
    box(c, "Drawer", 1.74, 0.28, 0.06, 0, 0.58 + i * 0.33, -0.68, mixC(RED, BLACK, 0.12), MAT.Metal)
    box(c, "DrawerPull", 1.3, 0.05, 0.12, 0, 0.63 + i * 0.33, -0.72, RGB(150, 152, 154), MAT.Metal)
  end
  box(c, "CartTop", 2.0, 0.08, 1.4, 0, 2.5, 0, RUBBER, MAT.Rubber)
  for _, sx in ipairs({ -1, 1 }) do
    box(c, "CartRim", 0.06, 0.2, 1.24, sx * 1.03, 2.63, 0, mixC(RED, BLACK, 0.2), MAT.Metal)
    for _, sz in ipairs({ -1, 1 }) do rod(c, "Caster", 0.14, 0.34, sx * 0.76, 0.17, sz * 0.46, BLACK, MAT.Rubber, CF()) end
  end
  tube(c, "CartBar", V(1.22, 2.3, -0.5), V(1.22, 2.3, 0.5), 0.1, STEEL, MAT.Metal)
  box(c, "Drill", 0.17, 0.2, 0.62, -0.4, 2.67, 0.1, RGB(52, 70, 60), MAT.Plastic)
  box(c, "DrillGrip", 0.05, 0.36, 0.16, -0.4, 2.82, 0.27, BLACK, MAT.Plastic)
  for i = 0, 3 do rod(c, "Wrench", 0.9 - i * 0.12, 0.07, 0.3 + i * 0.16, 2.58, -0.1, RGB(150, 152, 156), MAT.Metal, ANG(0, math.pi / 2, 0)) end
end
local function engineStand(c)   -- V12 柴油机上台架：机体、两排缸盖、排气管、进气管、风扇轮、接油盘
  local BODY, HEADC = RGB(104, 106, 104), RGB(84, 88, 88)
  shade(c, 0, 0, 9.5, 6.5, 0.05)
  box(c, "Tray", 5.4, 0.16, 2.6, 0, 0.1, 0, RGB(40, 41, 42), MAT.Metal)
  for _, sx in ipairs({ -1, 1 }) do
    for _, sz in ipairs({ -1, 1 }) do
      bar(c, "StandLeg", V(sx * 2.7, 0.2, sz * 1.5), V(sx * 2.2, 1.9, sz * 0.8), 0.24, 0.24, YEL, MAT.Metal)
      rod(c, "StandWheel", 0.2, 0.44, sx * 2.72, 0.24, sz * 1.66, BLACK, MAT.Rubber, ANG(0, math.pi / 2, 0))
    end
    box(c, "StandCross", 0.24, 0.24, 1.9, sx * 2.2, 1.86, 0, YEL, MAT.Metal)
    box(c, "StandSide", 5.2, 0.22, 0.22, 0, 0.62, sx * 1.42, YEL, MAT.Metal)
  end
  box(c, "Block", 4.9, 1.3, 1.5, 0, 2.7, 0, BODY, MAT.Metal)
  box(c, "Sump", 4.3, 0.7, 1.05, 0, 1.75, 0, HEADC, MAT.Metal)
  for _, s in ipairs({ -1, 1 }) do
    local b = c * CF(0, 3.5, s * 0.78) * ANG(s * 0.52, 0, 0)
    box(b, "Bank", 4.6, 1.2, 0.9, 0, 0.1, 0, BODY, MAT.Metal)
    box(b, "Head", 4.7, 0.4, 1.04, 0, 0.88, 0, HEADC, MAT.Metal)
    for i = 0, 5 do
      box(b, "Bolt", 0.2, 0.14, 0.7, -1.95 + i * 0.78, 1.14, 0, STEEL, MAT.Metal)
      rod(b, "Port", 0.42, 0.3, -1.95 + i * 0.78, 0.52, s * 0.62, RGB(98, 72, 56), MAT.CorrodedMetal, ANG(0, math.pi / 2, 0))
    end
    tube(b, "Exhaust", V(-2.3, 0.52, s * 0.92), V(2.5, 0.52, s * 0.92), 0.44, RGB(104, 74, 56), MAT.CorrodedMetal)
    tube(c, "Intake", V(-1.9, 4.05, s * 0.24), V(1.9, 4.05, s * 0.24), 0.34, RGB(120, 122, 120), MAT.Metal)
  end
  rod(c, "Flywheel", 0.34, 2.0, 2.66, 2.7, 0, STEEL2, MAT.Metal, CF())
  rod(c, "FlywheelHub", 0.5, 0.8, 2.81, 2.7, 0, STEEL, MAT.Metal, CF())
  rod(c, "Pulley", 0.3, 0.9, -2.6, 2.3, 0, DARK, MAT.Metal, CF())
  rod(c, "Pulley", 0.3, 0.6, -2.62, 3.2, 0.4, DARK, MAT.Metal, CF())
  rod(c, "Filter", 0.9, 0.5, -1.4, 4.5, 0, RGB(120, 60, 40), MAT.Metal)
  rod(c, "Filter", 0.9, 0.5, -0.7, 4.5, 0, RGB(120, 60, 40), MAT.Metal)
end
local function trackRun(c, n)   -- 摊在地上的一段履带：0.58 米宽，每节 0.137 米
  shade(c, 0, n * 0.385 / 2, 3.6, n * 0.385 + 3, 0.2)
  for i = 0, n - 1 do
    local z = i * 0.385
    box(c, "Link", 1.62, 0.16, 0.3, 0, 0.14, z, RGB(58, 55, 52), MAT.Metal)
    box(c, "LinkPad", 0.5, 0.1, 0.24, (i % 2 == 0) and -0.46 or 0.46, 0.27, z, RGB(74, 70, 66), MAT.Metal)
    box(c, "LinkHorn", 0.14, 0.34, 0.16, 0, 0.39, z, RGB(82, 78, 72), MAT.Metal)
  end
  for _, sx in ipairs({ -0.93, 0.93 }) do box(c, "LinkPin", 0.14, 0.12, n * 0.385 - 0.2, sx, 0.13, (n - 1) * 0.385 / 2, RGB(66, 62, 58), MAT.Metal) end
end
local function shells(c)   -- 立在托盘上的 100 毫米炮弹：黄铜药筒、涂黑 / 涂绿的弹头
  shade(c, 0, 0, 5.4, 4.6, 0.12)
  pallet(c, 0, 0, 0)
  for i = 0, 5 do
    for k = 0, 3 do
      local x, z = -1.35 + i * 0.54, -0.84 + k * 0.56
      local heat = (i + k) % 3 == 0
      rod(c, "Case", 1.94, 0.42, x, 0.42 + 0.97, z, BRASS, MAT.Metal)
      rod(c, "CaseRim", 0.07, 0.52, x, 0.46, z, mixC(BRASS, DARK, 0.2), MAT.Metal)
      rod(c, "Warhead", 0.8, 0.29, x, 2.74, z, heat and RGB(62, 72, 54) or RGB(34, 34, 36), MAT.SmoothPlastic)
      rod(c, "Band", 0.08, 0.385, x, 2.5, z, RGB(148, 92, 56), MAT.Metal)
      rod(c, "Fuze", 0.36, 0.17, x, 3.3, z, heat and RGB(150, 152, 150) or RGB(40, 40, 42), MAT.Metal)
    end
  end
end
local function gasCart(c)   -- 氧气、乙炔瓶推车
  shade(c, 0, 0, 3.6, 3.2, 0.2)
  for _, q in ipairs({ { -0.4, RGB(74, 104, 122) }, { 0.4, RGB(134, 128, 116) } }) do
    rod(c, "Gas", 3.7, 0.64, q[1], 2.1, 0, q[2], MAT.Metal)
    rod(c, "GasNeck", 0.36, 0.34, q[1], 4.1, 0, mixC(q[2], DARK, 0.2), MAT.Metal)
    rod(c, "GasValve", 0.2, 0.2, q[1], 4.36, 0, BRASS, MAT.Metal)
    rod(c, "Gauge", 0.1, 0.3, q[1], 4.4, -0.24, RGB(196, 194, 186), MAT.SmoothPlastic, ANG(0, math.pi / 2, 0))
  end
  box(c, "GasBase", 1.78, 0.14, 0.9, 0, 0.18, 0, STEEL2, MAT.Metal)
  for _, sx in ipairs({ -0.94, 0.94 }) do
    box(c, "GasFrame", 0.1, 4.2, 0.1, sx, 2.3, 0.44, STEEL2, MAT.Metal)
    rod(c, "GasWheel", 0.2, 0.9, sx * 1.14, 0.46, 0.46, RUBBER, MAT.Rubber, CF())
  end
  for _, y in ipairs({ 1.4, 3.0 }) do box(c, "GasStrap", 1.92, 0.12, 0.76, 0, y, 0.02, STEEL2, MAT.Metal) end
  tube(c, "GasGrip", V(-0.94, 4.4, 0.5), V(0.94, 4.4, 0.5), 0.12, STEEL2, MAT.Metal)
end
local function workLamp(c)   -- 三脚架工作灯（两个灯头）
  for i = 0, 2 do
    local a = i / 3 * math.pi * 2 + 0.4
    bar(c, "Tripod", V(math.cos(a) * 1.5, 0, math.sin(a) * 1.5), V(0, 2.6, 0), 0.1, 0.1, YEL, MAT.Metal)
  end
  rod(c, "TripodPole", 4.6, 0.14, 0, 3.7, 0, STEEL, MAT.Metal)
  box(c, "LampBar", 2.4, 0.1, 0.1, 0, 6, 0, STEEL, MAT.Metal)
  for _, sx in ipairs({ -0.78, 0.78 }) do
    box(c, "WorkHead", 1.1, 0.86, 0.4, sx, 6.5, 0, YEL, MAT.Metal)
    quiet(box(c, "WorkGlass", 0.94, 0.7, 0.06, sx, 6.5, -0.25, RGB(255, 246, 230), MAT.Neon))
  end
end
local function workbench(c, len)   -- 工作台：0.9 米高；台钳、零件盒、挂工具的板、台灯
  shade(c, 0, 0, 4.6, len + 2, 0.15)
  box(c, "BenchTop", 2.2, 0.2, len, 0, 2.5, 0, WOOD, MAT.WoodPlanks)
  for _, z in ipairs({ -len / 2 + 0.3, 0, len / 2 - 0.3 }) do
    for _, x in ipairs({ -0.9, 0.9 }) do box(c, "BenchLeg", 0.2, 2.4, 0.2, x, 1.2, z, STEEL2, MAT.Metal) end
  end
  box(c, "BenchShelf", 1.9, 0.1, len - 0.5, 0, 0.7, 0, RGB(74, 78, 78), MAT.Metal)
  box(c, "PegBoard", 0.1, 3.4, len, -1.18, 4.6, 0, RGB(112, 100, 78), MAT.Wood)
  local r = Random.new(5)
  for i = 0, 11 do
    local z = -len / 2 + 0.7 + i * (len - 1.4) / 11
    local h = r:NextNumber(0.6, 1.5)
    rod(c, "Tool", h, 0.12, -1.04, 5.7 - h / 2, z, (i % 4 == 1) and RGB(120, 44, 36) or RGB(140, 143, 146), MAT.Metal)
    if i % 3 == 0 then box(c, "ToolHead", 0.14, 0.24, 0.5, -1.04, 5.78, z, RGB(86, 88, 90), MAT.Metal) end
  end
  box(c, "Vice", 0.7, 0.5, 0.9, 0.7, 2.86, -len / 2 + 1.4, RGB(56, 78, 92), MAT.Metal)
  box(c, "ViceJaw", 0.6, 0.3, 0.2, 0.7, 3.24, -len / 2 + 1.2, STEEL, MAT.Metal)
  tube(c, "ViceBar", V(1.2, 2.86, -len / 2 + 1.0), V(1.2, 2.86, -len / 2 + 1.9), 0.1, STEEL, MAT.Metal)
  for i = 0, 4 do box(c, "Bin", 0.8, 0.42, 0.56, -0.5, 2.82, -0.6 + i * 0.66, (i % 2 == 0) and RGB(66, 84, 98) or RGB(142, 98, 44), MAT.Plastic) end
  box(c, "BenchBox", 0.9, 0.7, 1.5, -0.2, 2.96, len / 2 - 1.4, OLIVE, MAT.Metal)
  for i = 0, 2 do crate(c, 0, 0.75, -len / 2 + 2 + i * 2.2, math.pi / 2, (i % 2 == 0) and OLIVE or WOOD, 1.7) end
  tube(c, "BenchLampArm", V(-0.8, 2.6, 0.2), V(-0.2, 4.4, 0.2), 0.08, DARK, MAT.Metal)
  rod(c, "BenchLamp", 0.4, 0.6, 0.0, 4.3, 0.2, DADO, MAT.Metal)
  quiet(rod(c, "BenchBulb", 0.06, 0.46, 0.0, 4.08, 0.2, RGB(255, 236, 200), MAT.Neon))
end
local function rack(c, bays, seed)   -- 货架：3 米高、每格 2.7 米
  local r = Random.new(seed)
  local w = 7.6
  shade(c, 0, 0, 5, bays * w + 2, 0.12)
  for b = 0, bays do
    for _, x in ipairs({ -1.4, 1.4 }) do box(c, "RackPost", 0.22, 10.4, 0.22, x, 5.2, -bays * w / 2 + b * w, RGB(58, 78, 94), MAT.Metal) end
    bar(c, "RackBrace", V(-1.3, 0.6, -bays * w / 2 + b * w), V(1.3, 5, -bays * w / 2 + b * w), 0.1, 0.1, RGB(58, 78, 94), MAT.Metal)
  end
  for lv = 0, 3 do
    for _, x in ipairs({ -1.26, 1.26 }) do box(c, "RackBeam", 0.14, 0.3, bays * w - 0.1, x, 0.6 + lv * 3.1, 0, RGB(158, 96, 42), MAT.Metal) end
    box(c, "RackDeck", 2.3, 0.1, bays * w - 0.4, 0, 0.72 + lv * 3.1, 0, RGB(120, 116, 104), MAT.WoodPlanks)
    for b = 0, bays - 1 do
      local z = -bays * w / 2 + b * w + 0.7
      while z < -bays * w / 2 + (b + 1) * w - 1.6 do
        local k = r:NextNumber()
        local l = r:NextNumber(1.1, 2.2)
        if k < 0.42 then
          local h = r:NextNumber(0.8, 1.9)
          box(c, "RackBox", 1.9, h, l, r:NextNumber(-0.1, 0.1), 0.79 + lv * 3.1 + h / 2, z + l / 2, (r:NextNumber() < 0.6) and RGB(142, 120, 88) or RGB(122, 104, 78), MAT.Cardboard)
        elseif k < 0.62 then
          crate(c, 0, 0.78 + lv * 3.1, z + 0.7, 0, (r:NextNumber() < 0.5) and OLIVE or WOOD, 2.0)
          l = 1.4
        elseif k < 0.78 then
          rod(c, "RackCan", 1.3, 1.0, 0.1, 0.78 + lv * 3.1 + 0.65, z + 0.6, (r:NextNumber() < 0.5) and OLIVE2 or RGB(112, 116, 116), MAT.Metal)
          l = 1.2
        end
        z += l + r:NextNumber(0.15, 0.7)
      end
    end
  end
end
local function forklift(c)   -- 内燃叉车：2.5 米长车身、门架、护顶架
  local Y = RGB(166, 124, 44)
  shade(c, 0, 0.4, 6.4, 11, 0.1)
  box(c, "FkBody", 3.0, 1.5, 4.6, 0, 1.75, 1.0, Y, MAT.Metal)
  box(c, "FkTail", 3.3, 2.1, 1.7, 0, 2.05, 3.7, DARK, MAT.Metal)
  box(c, "FkHood", 2.2, 0.7, 2.4, 0, 2.8, 1.9, Y, MAT.Metal)
  box(c, "FkSeat", 1.4, 0.3, 1.2, 0, 3.3, 1.2, BLACK, MAT.Leather)
  box(c, "FkBack", 1.26, 1.4, 0.3, 0, 4.0, 1.9, BLACK, MAT.Leather)
  rod(c, "FkWheel", 0.1, 0.9, 0, 3.7, -0.3, BLACK, MAT.Rubber, ANG(0.5, 0, math.pi / 2))
  for _, sx in ipairs({ -1, 1 }) do
    rod(c, "FkTyre", 0.8, 1.9, sx * 1.35, 0.95, -0.7, RUBBER, MAT.Rubber, CF())
    rod(c, "FkRim", 0.94, 0.9, sx * 1.35, 0.95, -0.7, CREAM, MAT.Metal, CF())
    rod(c, "FkTyre", 0.66, 1.5, sx * 1.24, 0.75, 3.4, RUBBER, MAT.Rubber, CF())
    rod(c, "FkRim", 0.94, 0.7, sx * 1.24, 0.75, 3.4, CREAM, MAT.Metal, CF())
    bar(c, "FkGuard", V(sx * 1.36, 2.5, -1.2), V(sx * 1.2, 6.1, -0.5), 0.16, 0.16, DARK, MAT.Metal)
    bar(c, "FkGuard", V(sx * 1.36, 2.6, 3.0), V(sx * 1.2, 6.1, 2.6), 0.16, 0.16, DARK, MAT.Metal)
    box(c, "FkMast", 0.26, 6.8, 0.36, sx * 0.94, 3.6, -1.75, DARK, MAT.Metal)
    box(c, "FkFork", 0.36, 0.14, 3.2, sx * 0.62, 0.24, -3.7, STEEL2, MAT.Metal)
    box(c, "FkForkUp", 0.24, 1.9, 0.16, sx * 0.62, 1.2, -2.24, STEEL2, MAT.Metal)
    quiet(rod(c, "FkLamp", 0.14, 0.4, sx * 1.18, 5.2, -0.86, RGB(226, 220, 204), MAT.Glass, ANG(0, math.pi / 2, 0)))
  end
  for i = 0, 5 do box(c, "FkRoof", 2.5, 0.12, 0.14, 0, 6.14, -0.5 + i * 0.62, DARK, MAT.Metal) end
  box(c, "FkCarriage", 2.5, 0.3, 0.2, 0, 0.7, -2.0, DARK, MAT.Metal)
  box(c, "FkCarriage", 2.5, 0.3, 0.2, 0, 1.8, -2.0, DARK, MAT.Metal)
end
local function truck(c)   -- 盖着篷布的六轮卡车：7.4 米长
  local G1, G2, CLOTH = RGB(76, 84, 60), RGB(62, 68, 50), RGB(92, 94, 72)
  shade(c, 0, 0, 9, 23, 0.02)
  box(c, "TkFrame", 2.4, 0.5, 19, 0, 2.6, 0.6, DARK, MAT.Metal)
  box(c, "TkHood", 4.6, 2.3, 3.8, 0, 4.1, -7.6, G1, MAT.Metal)
  box(c, "TkGrille", 3.0, 1.6, 0.16, 0, 4.0, -9.54, DARK, MAT.Metal)
  for i = 0, 6 do box(c, "TkSlat", 0.12, 1.5, 0.14, -1.2 + i * 0.4, 4.0, -9.64, G2, MAT.Metal) end
  box(c, "TkCab", 6.0, 3.0, 4.2, 0, 4.4, -3.7, G1, MAT.Metal)
  box(c, "TkCabTop", 5.7, 2.2, 3.7, 0, 6.9, -3.5, G1, MAT.Metal)
  box(c, "TkGlass", 4.9, 1.5, 0.14, 0, 6.9, -5.4, RGB(40, 50, 54), MAT.Glass)
  box(c, "TkBumper", 6.4, 0.7, 0.5, 0, 2.3, -10.0, G2, MAT.Metal)
  for _, sx in ipairs({ -1, 1 }) do
    box(c, "TkFender", 1.5, 0.2, 4.6, sx * 2.6, 3.9, -7.5, G2, MAT.Metal)
    rod(c, "TkLight", 0.24, 0.8, sx * 2.5, 4.3, -9.5, RGB(206, 206, 196), MAT.Glass, ANG(0, math.pi / 2, 0))
    box(c, "TkSideGlass", 0.12, 1.3, 2.2, sx * 2.9, 6.9, -3.6, RGB(40, 50, 54), MAT.Glass)
    box(c, "TkStep", 0.8, 0.14, 2.6, sx * 3.0, 2.3, -3.8, DARK, MAT.DiamondPlate)
    box(c, "TkMirror", 0.1, 0.9, 0.5, sx * 3.5, 7.0, -5.3, DARK, MAT.Metal)
    for _, z in ipairs({ -7.4, 4.0, 7.8 }) do
      rod(c, "TkTyre", 1.05, 3.2, sx * 2.7, 1.6, z, RUBBER, MAT.Rubber, CF())
      rod(c, "TkRim", 1.2, 1.6, sx * 2.7, 1.6, z, G2, MAT.Metal, CF())
      rod(c, "TkHub", 1.4, 0.6, sx * 2.7, 1.6, z, G1, MAT.Metal, CF())
    end
    box(c, "TkBoard", 0.24, 1.6, 12.2, sx * 3.36, 4.5, 4.9, G1, MAT.WoodPlanks)
    P("TkTarp", V(0.16, 3.42, 11.8), c * CF(sx * 3.3, 7.08, 4.9), CLOTH, MAT.Fabric)
    P("TkTarp", V(3.7, 0.16, (sx > 0) and 12.4 or 12.24), c * CF(sx * 1.6, 9.2, 4.9) * ANG(0, 0, -sx * 0.24), CLOTH, MAT.Fabric)
    for i = 0, 4 do box(c, "TkHoop", 0.12, 3.26, 0.26, sx * 3.42, 7.08, -0.4 + i * 2.65, mixC(CLOTH, DARK, 0.16), MAT.Fabric) end
  end
  box(c, "TkBed", 6.6, 0.4, 12.4, 0, 3.4, 4.9, G2, MAT.WoodPlanks)
  box(c, "TkTarpEnd", 6.4, 3.5, 0.16, 0, 7.0, 10.86, mixC(CLOTH, DARK, 0.2), MAT.Fabric)
  box(c, "TkTarpEnd", 6.4, 3.5, 0.16, 0, 7.0, -1.06, mixC(CLOTH, DARK, 0.2), MAT.Fabric)
end
local function platformLadder(c)   -- 上车用的平台梯：2.4 米高
  local Y = RGB(160, 124, 50)
  shade(c, 0, 1.4, 5, 9, 0.25)
  for _, sx in ipairs({ -1.2, 1.2 }) do
    bar(c, "LdLeg", V(sx, 0.1, -1.6), V(sx, 6.12, -1.1), 0.2, 0.2, Y, MAT.Metal)
    bar(c, "LdLeg", V(sx, 0.1, 5.4), V(sx, 6.08, 1.1), 0.2, 0.34, Y, MAT.Metal)
    box(c, "LdPost", 0.14, 2.9, 0.14, sx, 7.73, -1.1, Y, MAT.Metal)
    box(c, "LdPost", 0.14, 2.9, 0.14, sx, 7.73, 1.1, Y, MAT.Metal)
    tube(c, "LdRail", V(sx, 9.2, -1.1), V(sx, 9.2, 1.1), 0.14, Y, MAT.Metal)
    tube(c, "LdRail", V(sx * 1.08, 9.0, 1.2), V(sx * 1.08, 3.6, 5.0), 0.14, Y, MAT.Metal)
  end
  box(c, "LdDeck", 2.7, 0.18, 2.5, 0, 6.26, 0, RGB(84, 87, 88), MAT.DiamondPlate)
  tube(c, "LdRail", V(-1.2, 9.2, -1.1), V(1.2, 9.2, -1.1), 0.12, Y, MAT.Metal)
  for i = 0, 7 do box(c, "LdStep", 2.2, 0.1, 0.6, 0, 0.75 + i * 0.7, 5.0 - i * 0.5, RGB(84, 87, 88), MAT.DiamondPlate) end
end
local function tarpTank(c)   -- 盖着苫布的一辆坦克：露出履带和负重轮的下半截
  local C1, C2 = RGB(96, 98, 74), RGB(82, 84, 62)
  local F = MAT.Fabric
  shade(c, 0, 0, 14, 23, 0)
  for _, s in ipairs({ -1, 1 }) do
    box(c, "TpTrack", 1.6, 0.34, 16.6, s * 4, 0.2, 0, RUBBER, MAT.Metal)
    for i = 0, 5 do rod(c, "TpWheel", 1.5, 2.1, s * 4, 1.36, -6.4 + i * 2.5, OLIVE2, MAT.Metal, CF()) end
    P("TpSkirt", V(0.2, 2.5, 17.4), c * CF(s * 5.12, 3.1, 0) * ANG(0, 0, s * 0.1), C2, F)
    for i = 0, 5 do   -- 垂下来的褶
      P("TpFold", V(0.24, 2.3 - (i % 2) * 0.3, 0.7), c * CF(s * 5.27, 3.08, -7 + i * 2.8 + (i % 3) * 0.3) * ANG(0, 0, s * 0.1), C1, F)
    end
  end
  box(c, "TpHull", 9.9, 1.5, 17.2, 0, 3.7, 0, C1, F)
  wedge("TpNose", V(9.9, 1.9, 3.6), c * CF(0, 3.35, -10.3), C1, F)
  wedge("TpTail", V(9.9, 2.4, 1.6), c * CF(0, 3.1, 9.4) * ANG(0, math.pi, 0), C2, F)
  box(c, "TpTurret", 5.4, 2.1, 5.8, 0, 5.5, -0.4, C1, F)
  wedge("TpTurretF", V(5.4, 2.1, 2.2), c * CF(0, 5.5, -4.4), C1, F)
  wedge("TpTurretB", V(5.4, 2.1, 2.4), c * CF(0, 5.5, 3.7) * ANG(0, math.pi, 0), C2, F)
  for _, s in ipairs({ -1, 1 }) do wedge("TpTurretS", V(5.8, 2.1, 1.7), c * CF(s * 3.55, 5.5, -0.4) * ANG(0, -s * math.pi / 2, 0), C2, F) end
  egg("TpHatch", V(2.0, 1.1, 2.0), c * CF(1.2, 6.6, 0.4), C1, F)
  tube(c, "TpGun", V(0, 5.3, -5), V(0, 5.6, -15.4), 0.95, C2, F)
  egg("TpMuzzle", V(1.0, 1.0, 1.4), c * CF(0, 5.6, -15.5), C2, F)
  for i = 0, 3 do   -- 勒着的绳子
    local z = -6 + i * 4.1
    box(c, "TpRope", 10.0, 0.1, 0.12, 0, 4.5, z, RGB(150, 138, 108), F)
    for _, s in ipairs({ -1, 1 }) do bar(c, "TpRope", V(s * 5.02, 4.44, z), V(s * 5.46, 1.9, z), 0.24, 0.1, RGB(150, 138, 108), F) end
  end
end
local function partsMat(c)   -- 摊在苫布上的一排拆下来的零件
  quiet(box(c, "Mat", 5.6, 0.06, 3.8, 0, 0.05, 0, RGB(84, 90, 66), MAT.Fabric))
  local r = Random.new(12)
  for i = 0, 6 do
    local x = -2.3 + i * 0.76
    rod(c, "Piston", 0.62, 0.5, x, 0.39, -1.2, RGB(150, 152, 154), MAT.Metal)
    box(c, "ConRod", 0.2, 0.14, 1.1, x, 0.15, -0.1, RGB(124, 126, 128), MAT.Metal)
    rod(c, "Valve", 0.7 + r:NextNumber(0, 0.2), 0.12, x, 0.15, 1.0, RGB(140, 128, 104), MAT.Metal, ANG(0, math.pi / 2, 0))
  end
  box(c, "MatBox", 1.1, 0.4, 0.7, 1.9, 0.28, 1.4, RGB(56, 78, 92), MAT.Metal)
end

local function cable(x, z, r, turns, tail)   -- 盘着的电缆：一圈十二段
  local n = 12
  for t = 0, turns - 1 do
    local rr = r - t * 0.34
    for i = 0, n - 1 do
      local a0, a1 = (i / n) * math.pi * 2, ((i + 1) / n) * math.pi * 2
      quiet(tube(CF(x, 0.1 + t * 0.11, z), "Cable", V(math.cos(a0) * rr, 0, math.sin(a0) * rr), V(math.cos(a1) * rr, 0, math.sin(a1) * rr), 0.2, RUBBER, MAT.Rubber))
    end
  end
  local p0 = V(r, 0, 0)
  for i, q in ipairs(tail or {}) do
    local p1 = V(q[1], 0, q[2])
    quiet(tube(CF(x, 0.1, z), "Cable", p0, p1, 0.2, RUBBER, MAT.Rubber))
    p0 = p1
    local _ = i
  end
end
local function cone(x, z)
  local c = CF(x, 0, z)
  box(c, "ConeBase", 1.0, 0.1, 1.0, 0, 0.05, 0, BLACK, MAT.Rubber)
  for i = 0, 4 do rod(c, "Cone", 0.42, 0.74 - i * 0.13, 0, 0.3 + i * 0.4, 0, (i == 2) and RGB(206, 206, 200) or RGB(176, 84, 40), MAT.Plastic) end
end
local function lockers(c, n)
  for i = 0, n - 1 do
    local z = (i - (n - 1) / 2) * 1.16
    box(c, "Locker", 1.3, 5.2, 1.12, 0, 2.7, z, RGB(84, 98, 102), MAT.Metal)
    box(c, "LockerDoor", 0.06, 4.9, 1.0, 0.68, 2.7, z, RGB(94, 108, 112), MAT.Metal)
    for k = 0, 3 do box(c, "LockerSlot", 0.06, 0.06, 0.5, 0.72, 4.3 + k * 0.16, z, DARK, MAT.Metal) end
    box(c, "LockerGrip", 0.1, 0.4, 0.08, 0.74, 2.8, z + 0.36, STEEL, MAT.Metal)
  end
end
local function switchBox(c)   -- 配电柜：两扇门、把手、线管往上走
  box(c, "Switch", 1.4, 5.6, 4.6, 0, 3.0, 0, RGB(112, 118, 116), MAT.Metal)
  for _, z in ipairs({ -1.14, 1.14 }) do
    box(c, "SwitchDoor", 0.08, 5.2, 2.16, 0.72, 3.0, z, RGB(122, 128, 126), MAT.Metal)
    box(c, "SwitchGrip", 0.14, 0.5, 0.12, 0.8, 3.0, z + ((z < 0) and 0.8 or -0.8), DARK, MAT.Metal)
  end
  box(c, "SwitchSign", 0.06, 0.62, 0.62, 0.78, 4.6, -1.14, RGB(178, 146, 52))
  for i = 0, 2 do rod(c, "SwitchPipe", 5.6, 0.3, -0.3, 8.5, -1.2 + i * 1.2, RGB(112, 116, 116), MAT.Metal) end
end

local function props()
  local r = Random.new(3)
  local function at(x, z, yaw) return CF(x, 0, z) * ANG(0, rad(yaw or 0), 0) end
  -- 车左后（默认镜头正对着的那一片）：发动机台架、工具车、工作灯、气瓶
  engineStand(at(-31, 22, 24))
  toolCart(at(-22, 14, 62))
  workLamp(at(9, 31, 16))
  gasCart(at(-35.5, 6, 70))
  platformLadder(at(-17.5, -1, 90))
  -- 摊开的履带和一溜负重轮
  trackRun(at(-20, 34, 6), 44)
  for i = 0, 4 do   -- 平放摞着的
    roadWheel(at(-29.5, 40) * CF((i % 3) * 0.05, 0.88 + i * 1.8, 0) * UP)
  end
  for i = 0, 3 do roadWheel(at(-32.5 - i * 0.2, 45 + i * 1.9, 84) * CF(0, 1.13, 0) * ANG(0, 0, rad(9))) end
  shade(at(-29.5, 40), 0, 0, 4.6, 4.6, 0.05)
  shade(at(-33, 48), 0, 0, 4, 10, 0.2)
  -- 炮弹、弹药箱
  shells(at(-34, -8, 12))
  local k = at(-39, -16, -8)
  pallet(k, 0, 0, 0)
  shade(k, 0, 0, 5.4, 4.6, 0.12)
  for lv = 0, 2 do
    for j = 0, 1 do crate(k, r:NextNumber(-0.08, 0.08), 0.42 + lv * 1.18, -0.74 + j * 1.48, r:NextNumber(-0.03, 0.03), (lv + j) % 2 == 0 and OLIVE or OLIVE2) end
  end
  crate(at(-32, -17, 30), 0, 0, 0, 0, WOOD)
  crate(at(-32.6, -19.4, 12), 0, 0, 0, 0, OLIVE)
  -- 油桶：一小堆、托盘上四只
  local d = at(-40.5, 58, 10)
  shade(d, 0.6, 0.6, 8, 7, 0.05)
  drum(d, 0, 0, RGB(120, 46, 38))
  drum(d, 1.8, 0.5, RGB(120, 46, 38))
  drum(d, 0.7, 1.9, RGB(62, 78, 88))
  drum(d, -1.3, 1.6, OLIVE)
  local dl = at(-37, 63.4, 64)
  P("Drum", V(2.4, 1.6, 1.6), dl * CF(0, 0.86, 0), RGB(110, 84, 60), MAT.CorrodedMetal, PT.Cylinder)
  for _, x in ipairs({ -1.08, -0.4, 0.4, 1.08 }) do P("DrumRib", V(0.1, 1.72, 1.72), dl * CF(x, 0.86, 0), RGB(86, 64, 46), MAT.CorrodedMetal, PT.Cylinder) end
  local dp = at(56, -18, 20)
  shade(dp, 0, 0, 5.6, 5, 0.1)
  pallet(dp, 0, 0, 0)
  for i = 0, 3 do drum(dp, -0.89 + (i % 2) * 1.78, -0.89 + math.floor(i / 2) * 1.78, OLIVE, 0.42) end
  -- 左墙根：工作台、储物柜、配电柜、货架
  workbench(at(-HX + 3.6, -4, 0), 15)
  workbench(at(-HX + 3.6, 36, 0), 13)
  lockers(at(-HX + 2.2, 74, 0), 9)
  switchBox(at(-HX + 1.4, -40, 0))
  switchBox(at(-HX + 1.4, 23.5, 0))
  rack(at(-72, 114, 90), 4, 23)
  rack(at(-72, 128, 90), 4, 31)
  partsMat(at(20, 4, 14))
  toolCart(at(21.5, 13, -70))
  -- 远处：盖着苫布的坦克（发动机正吊在它上头）、卡车、叉车、码着的木箱
  tarpTank(at(9, 100, 28))
  truck(at(-62, 78, -148))
  forklift(at(-45, 98, 118))
  for i = 0, 2 do
    local q = at(-34 + i * 5.2, 116 + (i % 2) * 1.4, r:NextNumber(-8, 8))
    pallet(q, 0, 0, 0)
    shade(q, 0, 0, 5.4, 4.6, 0.12)
    for lv = 0, 2 - (i % 2) do
      for j = 0, 1 do crate(q, 0, 0.42 + lv * 1.18, -0.74 + j * 1.48, 0, (i == 1) and WOOD or OLIVE) end
    end
  end
  -- 右边（转过去才看得见）：货架、轮子、工作台、梯子
  rack(at(HX - 9, 100, 0), 4, 47)
  workbench(at(HX - 3.6, -44, 180), 14)
  toolCart(at(66, -36, -80))
  engineStand(at(68, 20, 100))
  for i = 0, 2 do roadWheel(at(58, 34) * CF(0, 0.88 + i * 1.8, 0) * UP) end
  platformLadder(at(62, 66, -30))
  lockers(at(HX - 2.2, 36, 180), 8)
  switchBox(at(HX - 1.4, -84, 180))
  for i = 0, 3 do crate(at(56 + i * 0.2, -66, 4 * i), 0, i * 1.18, 0, 0, (i % 2 == 0) and OLIVE or WOOD) end
  -- 近端墙：盖板、木箱、油桶
  for i = 0, 2 do
    local q = at(-60 + i * 6, -106, 4 * i)
    pallet(q, 0, 0, 0)
    for j = 0, 1 do crate(q, 0, 0.42, -0.74 + j * 1.48, 0, OLIVE) crate(q, 0, 1.6, -0.74 + j * 1.48, 0, OLIVE2) end
  end
  local e = at(52, -104, 0)
  for i = 0, 4 do drum(e, i * 1.86, (i % 2) * 0.5, (i % 2 == 0) and RGB(62, 78, 88) or OLIVE) end
  -- 地上：电缆、路锥、千斤顶、垫木
  cable(-26.5, 31.5, 1.7, 3, { { 4.0, 1.4 }, { 5.5, -3.2 } })
  cable(24, 26, 1.5, 3, { { -3, 2.5 } })
  for _, q in ipairs({ { 33.6, -9 }, { 48.4, -9 }, { 33.6, 61 }, { 48.4, 61 } }) do cone(q[1], q[2]) end
  local j = at(-15, 20, -28)
  box(j, "Jack", 1.1, 0.4, 2.8, 0, 0.42, 0, RED, MAT.Metal)
  bar(j, "JackArm", V(0, 0.6, 0.6), V(0, 1.3, -1.1), 0.5, 0.3, mixC(RED, DARK, 0.2), MAT.Metal)
  rod(j, "JackPad", 0.16, 0.6, 0, 1.44, -1.16, STEEL, MAT.Metal)
  tube(j, "JackHandle", V(0, 0.6, 1.3), V(0, 3.0, 3.6), 0.12, DARK, MAT.Metal)
  for _, sx in ipairs({ -0.62, 0.62 }) do
    for _, sz in ipairs({ -1.1, 1.1 }) do rod(j, "JackWheel", 0.18, 0.42, sx, 0.21, sz, BLACK, MAT.Rubber, CF()) end
  end
  for i = 0, 4 do box(at(16.5, 30 + i * 0.62, 90), "Sleeper", 0.56, 0.46, 5.2, 0, 0.23 + ((i == 2) and 0.47 or 0), 0, WOOD2, MAT.Wood) end
end

---------------------------------------------------------------- 桥式起重机：吊着一台动力舱

local function crane()
  local RX, RY, CZ = HX - 8.5, HY - 10, 97
  for _, sd in ipairs({ -1, 1 }) do P("CraneRail", V(1.6, 2.4, LEN - 8), CF(sd * RX, RY, ZC), STEEL, MAT.Metal) end
  local Y = RGB(166, 128, 44)
  for _, dz in ipairs({ -3.6, 3.6 }) do P("CraneBridge", V(2 * RX + 2, 3.6, 1.6), CF(0, RY + 3.4, CZ + dz), Y, MAT.Metal) end
  for _, sd in ipairs({ -1, 1 }) do P("CraneTruck", V(2.6, 2.4, 12), CF(sd * RX, RY + 2.5, CZ), STEEL2, MAT.Metal) end
  local hx = 8   -- 在盖苫布的那辆坦克正上方；默认镜头里衬在门外的亮处，镜头绕到车尾也碰不着
  P("Trolley", V(7, 2, 9), CF(hx, RY + 6.3, CZ), STEEL2, MAT.Metal)
  P("TrolleyDrum", V(5, 2, 2), CF(hx, RY + 4.2, CZ), DARK, MAT.Metal, PT.Cylinder)
  local top, hookY = RY + 3.4, 25
  for _, dx in ipairs({ -0.36, 0.36 }) do quiet(P("CraneRope", V(top - hookY, 0.14, 0.14), CF(hx + dx, (top + hookY) / 2, CZ) * UP, DARK, MAT.Metal, PT.Cylinder)) end
  local c = CF(hx, hookY - 1.2, CZ) * ANG(0, rad(24), 0)
  box(c, "HookBlock", 1.3, 2.0, 0.9, 0, 0.6, 0, Y, MAT.Metal)
  for i = 0, 1 do box(c, "HookStripe", 1.4, 0.3, 1.0, 0, 0.2 + i * 0.8, 0, DARK, MAT.Metal) end
  rod(c, "Hook", 1.0, 0.3, 0, -0.8, 0, STEEL2, MAT.Metal)
  -- 四根钢索吊着的动力舱：发动机、变速箱、散热器，搁在槽钢底架上
  local e = c * CF(0, -8.4, 0)
  for _, sx in ipairs({ -1, 1 }) do
    for _, sz in ipairs({ -1, 1 }) do quiet(tube(e, "Sling", V(0, 7.2, 0), V(sx * 2.5, 2.4, sz * 1.1), 0.1, DARK, MAT.Metal)) end
    box(e, "PackRail", 6.4, 0.34, 0.3, 0, 0.2, sx * 1.0, STEEL2, MAT.Metal)
  end
  box(e, "PackBlock", 4.0, 1.5, 1.6, -0.8, 1.2, 0, RGB(112, 114, 110), MAT.Metal)
  for _, s in ipairs({ -1, 1 }) do
    local b = e * CF(-0.8, 2.1, s * 0.66) * ANG(s * 0.5, 0, 0)
    box(b, "PackHead", 3.8, 0.8, 0.8, 0, 0.1, 0, RGB(92, 96, 94), MAT.Metal)
    for i = 0, 5 do rod(b, "PackPort", 0.4, 0.26, -1.6 + i * 0.64, 0.1, s * 0.52, RGB(104, 74, 56), MAT.CorrodedMetal, ANG(0, math.pi / 2, 0)) end
  end
  box(e, "Gearbox", 1.9, 1.9, 2.3, 2.2, 1.35, 0, RGB(86, 92, 86), MAT.Metal)
  for _, s in ipairs({ -1, 1 }) do rod(e, "OutputShaft", 0.5, 0.9, 2.2, 1.3, s * 1.36, STEEL, MAT.Metal, ANG(0, math.pi / 2, 0)) end
  rod(e, "PackFan", 0.4, 1.5, -3.0, 1.5, 0, DARK, MAT.Metal, CF())
end

-- 搭一间：放进 m，原点 at
-- 影片级机库（HangarArt.lua）用的：厂房本身是烤好的网格，这里只补门外的院子、光柱、灰、照着车的灯（别的灯都算进染色里了）
function Set.artExtras(m, at)
  AT, ROOT = at, m
  yard()
  air()
  local function spot(name, x, y, z, tx, ty, tz, angle, range, bright, col, shadow)
    local h = holder(name, x, y, z)
    h.CFrame = AT * CFrame.lookAt(V(x, y, z), V(tx, ty, tz))
    local s = Instance.new("SpotLight")
    s.Face, s.Angle, s.Range, s.Brightness, s.Color, s.Shadows = Enum.NormalId.Front, angle, range, bright, col, shadow
    s.Parent = h
  end
  spot("KeyLight", -26, 30, -34, 0, 3, 0, 46, 60, 0.9, COOL, true)     -- 左前上方冷一点的补光：背着太阳的那一面不死黑
  spot("RimLight", 9, 6.6, 31, 0, 4, 4, 70, 46, 1.6, RGB(255, 244, 226), true)   -- 三脚架工作灯打过来的轮廓光
  ROOT = nil
end
function Set.ground(m, at)
  AT, ROOT = at, m
  floor()
  walls()
  yard()
  lights()
  air()
  crane()
  props()
  ROOT = nil
end

---------------------------------------------------------------- 停机坪（看飞机、直升机时）
-- 坐标同厂房：原点在飞机底下，机头朝 −Z；默认镜头在 (+54, 18, −75) 一带往 −X +Z 看：背后是一排加固机库、右边一座维修机库
--   太阳同厂房（从 +X 偏 −Z 斜着来）：机身右前方、背后那排机库的正面都受光。层次：0 水泥板 · 0.06 漆线 · 0.12 污渍

local AC1, AC2, AC3 = RGB(146, 143, 134), RGB(132, 130, 122), RGB(156, 151, 138)   -- 晒旧了的水泥
local AY, AW = RGB(176, 144, 58), RGB(178, 176, 166)   -- 旧黄漆、旧白漆
local GEAR = RGB(150, 122, 52)   -- 地面设备的黄

local function bombs(c)   -- 挂弹拖车：三颗 500 磅低阻炸弹
  shade(c, 0, 0, 6, 11, 0.1)
  for _, sx in ipairs({ -1.5, 1.5 }) do
    box(c, "BtRail", 0.24, 0.3, 8.4, sx, 1.0, 0, GEAR, MAT.Metal)
    for _, z in ipairs({ -2.6, 2.6 }) do
      rod(c, "BtTyre", 0.5, 1.3, sx * 1.2, 0.65, z, RUBBER, MAT.Rubber, CF())
      rod(c, "BtRim", 0.64, 0.7, sx * 1.2, 0.65, z, CREAM, MAT.Metal, CF())
    end
  end
  for _, z in ipairs({ -3, 0, 3 }) do box(c, "BtCross", 2.98, 0.26, 0.5, 0, 1.12, z, GEAR, MAT.Metal) end
  tube(c, "BtBar", V(0, 0.9, -4.2), V(0, 0.5, -7.6), 0.22, GEAR, MAT.Metal)
  local G1 = RGB(74, 80, 58)
  for i = -1, 1 do
    local b = c * CF(i * 1.02, 1.72, -0.3 + (i == 0 and 0.4 or 0))
    rod(b, "Bomb", 3.2, 0.78, 0, 0, 0, G1, MAT.Metal, ANG(0, math.pi / 2, 0))
    egg("BombNose", V(0.78, 0.78, 2.6), b * CF(0, 0, -1.6), G1, MAT.Metal)
    egg("BombTail", V(0.74, 0.74, 3.0), b * CF(0, 0, 1.5), G1, MAT.Metal)
    rod(b, "BombBand", 0.14, 0.88, 0, 0, -0.8, RGB(176, 148, 60), MAT.SmoothPlastic, ANG(0, math.pi / 2, 0))
    rod(b, "BombFuze", 0.4, 0.2, 0, 0, -2.95, STEEL, MAT.Metal, ANG(0, math.pi / 2, 0))
    for k = 0, 1 do P("BombFin", V(1.15, 0.06, 0.8 + k * 0.12), b * CF(0, 0, 2.7) * ANG(0, 0, math.pi / 4 + k * math.pi / 2), G1, MAT.Metal) end
    box(c, "BombCradle", 0.9, 0.3, 0.3, i * 1.02, 1.34, -1.4, DARK, MAT.Metal)
    box(c, "BombCradle", 0.9, 0.3, 0.3, i * 1.02, 1.34, 1.4, DARK, MAT.Metal)
  end
end
local function jetOnDolly(c)   -- 拆下来的涡扇发动机搁在运输架上
  local TI, HOT, PIPE = RGB(128, 130, 130), RGB(96, 84, 74), RGB(150, 146, 134)
  shade(c, 0, 0, 7, 17, 0.05)
  local e = c * CF(0, 3.1, 0) * ANG(0, math.pi / 2, 0)   -- 轴朝局部 X（机头那头是 +X → 局部 −Z）
  rod(e, "JetFan", 2.6, 3.0, 5.0, 0, 0, TI, MAT.Metal, CF())
  rod(e, "JetCover", 0.3, 3.3, 6.5, 0, 0, RGB(132, 44, 36), MAT.Fabric, CF())
  rod(e, "JetCase", 3.4, 2.6, 2.0, 0, 0, TI, MAT.Metal, CF())
  rod(e, "JetCore", 1.6, 2.3, -0.5, 0, 0, HOT, MAT.Metal, CF())
  rod(e, "JetBurn", 4.4, 2.7, -3.5, 0, 0, RGB(112, 104, 96), MAT.Metal, CF())
  for _, x in ipairs({ 6.31, 3.7, 0.3, -1.3, -3.4, -5.72 }) do rod(e, "JetFlange", 0.16, (x > 3) and 3.12 or 2.84, x, 0, 0, STEEL2, MAT.Metal, CF()) end
  for i = 0, 11 do   -- 喷口的鱼鳞片
    local a = i / 12 * math.pi * 2
    P("JetPetal", V(1.7, 0.1, 0.72), e * ANG(a, 0, 0) * CF(-6.5, 1.22, 0) * ANG(0, 0, 0.13), RGB(84, 78, 74), MAT.Metal)
  end
  for i = 0, 5 do   -- 机匣上的管子、附件
    local a = 0.5 + i * 1.02
    tube(e, "JetPipe", V(4.6 - (i % 3) * 0.9, math.cos(a) * 1.5, math.sin(a) * 1.5), V(-2.4 + (i % 2) * 1.2, math.cos(a + 0.2) * 1.46, math.sin(a + 0.2) * 1.46), 0.14 + (i % 3) * 0.05, PIPE, MAT.Metal)
  end
  box(e, "JetGearbox", 1.9, 0.7, 1.3, 1.6, -1.55, 0, STEEL2, MAT.Metal)
  rod(e, "JetPump", 0.8, 0.6, 0.4, -1.6, 0.5, STEEL, MAT.Metal, CF())
  for _, sx in ipairs({ -1.5, 1.5 }) do
    box(c, "DollyRail", 0.3, 0.34, 11.6, sx, 0.9, 0, GEAR, MAT.Metal)
    for _, z in ipairs({ -4.6, 4.6 }) do rod(c, "DollyWheel", 0.4, 1.0, sx * 1.16, 0.5, z, RUBBER, MAT.Rubber, CF()) end
    for _, z in ipairs({ -4.0, 0.6, 3.6 }) do bar(c, "DollyPost", V(sx, 1.0, z), V(sx * 0.72, 2.6, z), 0.2, 0.2, GEAR, MAT.Metal) end
  end
  for _, z in ipairs({ -5.4, -1.8, 1.8, 5.4 }) do box(c, "DollyCross", 2.9, 0.2, 0.26, 0, 0.9, z, GEAR, MAT.Metal) end
end
local function towTractor(c)   -- 低矮的牵引车
  local Y = RGB(158, 126, 46)
  shade(c, 0, 0, 7, 12, 0.08)
  box(c, "TgBody", 4.6, 1.5, 9.0, 0, 1.7, 0, Y, MAT.Metal)
  box(c, "TgNose", 4.4, 0.6, 3.6, 0, 2.7, -2.5, Y, MAT.Metal)
  box(c, "TgBumper", 5.0, 0.6, 0.4, 0, 1.2, -4.7, DARK, MAT.Metal)
  box(c, "TgBumper", 5.0, 0.6, 0.4, 0, 1.2, 4.7, DARK, MAT.Metal)
  box(c, "TgWell", 4.0, 0.2, 2.8, 0, 2.5, 1.2, DARK, MAT.DiamondPlate)
  for _, sx in ipairs({ -1, 1 }) do
    box(c, "TgSeat", 1.3, 0.4, 1.3, sx * 0.95, 2.8, 1.8, BLACK, MAT.Leather)
    box(c, "TgSeatBack", 1.16, 1.3, 0.3, sx * 0.95, 3.5, 2.5, BLACK, MAT.Leather)
    for _, z in ipairs({ -2.9, 2.9 }) do
      rod(c, "TgTyre", 0.8, 2.0, sx * 2.1, 1.0, z, RUBBER, MAT.Rubber, CF())
      rod(c, "TgRim", 0.94, 1.0, sx * 2.1, 1.0, z, CREAM, MAT.Metal, CF())
    end
    quiet(rod(c, "TgLamp", 0.12, 0.5, sx * 1.6, 1.9, -4.56, RGB(214, 212, 200), MAT.Glass, ANG(0, math.pi / 2, 0)))
  end
  rod(c, "TgWheel", 0.1, 1.0, 0.95, 3.4, 0.4, BLACK, MAT.Rubber, ANG(0.6, 0, math.pi / 2))
  rod(c, "TgBeaconPole", 2.4, 0.12, -1.9, 3.7, 3.6, DARK, MAT.Metal)
  rod(c, "TgBeacon", 0.4, 0.4, -1.9, 5.0, 3.6, RGB(196, 110, 34), MAT.Glass)
  tube(c, "TowBar", V(0, 1.0, 4.9), V(0, 0.9, 13.5), 0.3, RGB(150, 60, 40), MAT.Metal)
  box(c, "TowHead", 1.6, 0.3, 0.5, 0, 0.9, 13.6, RGB(150, 60, 40), MAT.Metal)
end
local function gpu(c)   -- 地面电源车
  shade(c, 0, 0, 5.6, 8, 0.1)
  box(c, "GpuBody", 3.6, 3.0, 6.0, 0, 2.5, 0, RGB(76, 84, 62), MAT.Metal)
  for _, sx in ipairs({ -1, 1 }) do
    for i = 0, 6 do box(c, "GpuLouver", 0.1, 0.12, 3.4, sx * 1.84, 1.7 + i * 0.28, -0.6, DARK, MAT.Metal) end
    for _, z in ipairs({ -1.9, 1.9 }) do rod(c, "GpuTyre", 0.5, 1.5, sx * 1.7, 0.75, z, RUBBER, MAT.Rubber, CF()) end
  end
  box(c, "GpuPanel", 2.4, 1.3, 0.1, 0, 3.0, -3.05, RGB(44, 47, 46), MAT.Metal)
  for i = 0, 2 do rod(c, "GpuDial", 0.08, 0.44, -0.7 + i * 0.7, 3.2, -3.13, RGB(196, 194, 184), MAT.SmoothPlastic, ANG(0, math.pi / 2, 0)) end
  rod(c, "GpuExhaust", 1.0, 0.3, 1.1, 4.5, 1.6, RGB(96, 70, 54), MAT.CorrodedMetal)
  tube(c, "GpuBar", V(0, 0.9, 3.0), V(0, 0.4, 6.0), 0.2, DARK, MAT.Metal)
end
local function cockpitLadder(c)   -- 登机梯
  local Y = RGB(168, 134, 52)
  shade(c, 0, 0, 4, 5, 0.25)
  for _, sx in ipairs({ -0.8, 0.8 }) do
    bar(c, "ClLeg", V(sx, 0.1, 1.9), V(sx, 8.36, -0.44), 0.16, 0.2, Y, MAT.Metal)
    bar(c, "ClLeg", V(sx, 0.1, -2.2), V(sx, 7.4, -0.5), 0.14, 0.14, Y, MAT.Metal)
  end
  for i = 0, 8 do rod(c, "ClRung", 1.6, 0.13, 0, 0.9 + i * 0.86, 1.68 - i * 0.243, RGB(150, 152, 150), MAT.Metal, CF()) end
  box(c, "ClHook", 1.8, 0.2, 0.9, 0, 8.6, -0.9, Y, MAT.Metal)
end
local function fireCart(c)   -- 推车式灭火器
  shade(c, 0, 0, 3.4, 3, 0.2)
  rod(c, "FcTank", 3.0, 1.0, 0, 2.0, 0, RGB(146, 40, 32), MAT.Metal)
  egg("FcDome", V(1.0, 0.6, 1.0), c * CF(0, 3.5, 0), RGB(146, 40, 32), MAT.Metal)
  rod(c, "FcValve", 0.4, 0.24, 0, 3.9, 0, BRASS, MAT.Metal)
  for _, sx in ipairs({ -0.75, 0.75 }) do
    rod(c, "FcWheel", 0.22, 1.5, sx, 0.75, 0.3, RUBBER, MAT.Rubber, CF())
    bar(c, "FcHandle", V(sx * 0.7, 1.0, 0.6), V(sx * 0.7, 4.0, 1.2), 0.1, 0.1, DARK, MAT.Metal)
  end
  rod(c, "FcHose", 0.4, 1.3, 0, 2.6, 0.66, BLACK, MAT.Rubber, ANG(0, math.pi / 2, 0))
end
local function bowser(c)   -- 加油车：八米多长的六轮罐车
  local G1, TANK = RGB(84, 92, 70), RGB(132, 134, 120)
  shade(c, 0, 0, 10, 28, 0.02)
  box(c, "BwFrame", 2.6, 0.5, 23, 0, 2.6, 0, DARK, MAT.Metal)
  box(c, "BwCab", 6.4, 3.2, 5.0, 0, 4.4, -9.2, G1, MAT.Metal)
  box(c, "BwCabTop", 6.1, 2.4, 4.4, 0, 7.2, -8.9, G1, MAT.Metal)
  box(c, "BwGlass", 5.4, 1.7, 0.14, 0, 7.2, -11.16, RGB(40, 50, 54), MAT.Glass)
  box(c, "BwGrille", 3.6, 1.3, 0.14, 0, 4.2, -11.76, DARK, MAT.Metal)
  box(c, "BwBumper", 6.8, 0.8, 0.6, 0, 2.5, -12.0, STEEL2, MAT.Metal)
  egg("BwTank", V(5.8, 5.8, 2.2), c * CF(0, 5.9, -5.0), TANK, MAT.Metal)
  egg("BwTank", V(5.8, 5.8, 2.2), c * CF(0, 5.9, 8.8), TANK, MAT.Metal)
  rod(c, "BwTank", 13.8, 5.8, 0, 5.9, 1.9, TANK, MAT.Metal, ANG(0, math.pi / 2, 0))
  for _, z in ipairs({ -3.4, 0.2, 3.8, 7.4 }) do box(c, "BwSaddle", 5.4, 1.0, 0.4, 0, 3.2, z, STEEL2, MAT.Metal) end
  box(c, "BwWalk", 2.0, 0.2, 13, 0, 8.8, 1.9, RGB(84, 87, 88), MAT.DiamondPlate)
  for _, z in ipairs({ -2, 2, 6 }) do rod(c, "BwHatch", 0.4, 1.3, 0, 9.0, z, STEEL, MAT.Metal) end
  box(c, "BwPump", 6.2, 3.6, 2.6, 0, 4.6, 10.6, G1, MAT.Metal)
  box(c, "BwPumpDoor", 0.1, 2.8, 2.0, 3.14, 4.6, 10.6, STEEL2, MAT.Metal)
  rod(c, "BwReel", 1.0, 2.0, 3.3, 4.6, 10.6, DARK, MAT.Rubber, CF())
  for _, sx in ipairs({ -1, 1 }) do
    rod(c, "BwLight", 0.2, 0.8, sx * 2.5, 3.9, -11.8, RGB(206, 206, 196), MAT.Glass, ANG(0, math.pi / 2, 0))
    box(c, "BwSideGlass", 0.12, 1.5, 2.4, sx * 3.08, 7.2, -9.2, RGB(40, 50, 54), MAT.Glass)
    box(c, "BwBox", 0.9, 1.2, 4.0, sx * 2.6, 2.5, -2.4, G1, MAT.Metal)
    for _, z in ipairs({ -8.6, 5.0, 8.8 }) do
      rod(c, "BwTyre", 1.1, 3.0, sx * 2.8, 1.5, z, RUBBER, MAT.Rubber, CF())
      rod(c, "BwRim", 1.24, 1.5, sx * 2.8, 1.5, z, CREAM, MAT.Metal, CF())
    end
  end
end
-- 加固机库：二十四米宽的混凝土拱（一段段弧板），两扇滑门推开，里面暗
local function shelter(c, seed)
  local R1, D, N = 34, 92, 12
  local r = Random.new(seed)
  local SH, SH2 = RGB(142, 138, 124), RGB(122, 119, 108)
  for i = 0, N - 1 do
    local a = (i + 0.5) / N * math.pi
    local L = 2 * (R1 + 2) * math.sin(math.pi / N / 2) + 0.3
    local odd = i % 2   -- 一段段首尾压着：单双数的深浅差一点，端面不贴在一起
    P("HasArch", V(L, 4 + odd * 0.16, D - odd * 0.3), c * CF(math.cos(a) * R1, math.sin(a) * R1 * 0.8, D / 2) * ANG(0, 0, math.atan2(math.sin(a) * 1.25, math.cos(a)) - math.pi / 2), mixC(SH, SH2, r:NextNumber() * 0.7), MAT.Concrete)
    -- 门口加厚的一圈
    P("HasRim", V(L + 0.7, 5.4 + odd * 0.16, 3 + odd * 0.16), c * CF(math.cos(a) * (R1 + 0.3), math.sin(a) * (R1 + 0.3) * 0.8, 0) * ANG(0, 0, math.atan2(math.sin(a) * 1.25, math.cos(a)) - math.pi / 2), SH2, MAT.Concrete)
  end
  P("HasBack", V(66, 28, 2), c * CF(0, 13, D - 2), RGB(52, 51, 48), MAT.Concrete)
  P("HasFloor", V(64, 0.5, D), c * CF(0, -0.18, D / 2), RGB(98, 96, 90), MAT.Concrete)
  for _, s in ipairs({ -1, 1 }) do   -- 滑门、门轨墩子
    P("HasDoor", V(24, 24, 3), c * CF(s * 45.4, 12, -3.4), RGB(96, 104, 92), MAT.Metal)
    for k = 0, 4 do P("HasDoorRib", V(0.8, 23, 0.5), c * CF(s * 45.4 + (k - 2) * 5.4, 12, -5.1), RGB(82, 90, 78), MAT.Metal) end
    P("HasBlock", V(6, 9, 6), c * CF(s * 61, 4.4, -3), SH2, MAT.Concrete)
  end
  P("HasRail", V(130, 0.3, 1.2), c * CF(0, -0.02, -3.4), STEEL2, MAT.Metal)
  -- 里头停着的一架只看得见轮廓：盖着蒙布的机头、进气道、垂尾
  local K, K2 = RGB(70, 72, 70), RGB(56, 58, 57)
  egg("HasJet", V(5, 5.4, 30), c * CF(0, 7, 26), K, MAT.Fabric)
  egg("HasJetHump", V(3.4, 4, 13), c * CF(0, 9.4, 26), K2, MAT.Fabric)
  P("HasJetWing", V(34, 0.7, 13), c * CF(0, 6.6, 38), K2, MAT.Fabric)
  P("HasJetTail", V(0.6, 8, 7), c * CF(0, 13, 46) * ANG(-0.5, 0, 0), K2, MAT.Fabric)
  for _, q in ipairs({ { 0, 16 }, { -4, 36 }, { 4, 36 } }) do rod(c, "HasJetLeg", 5, 0.5, q[1], 2.5, q[2], STEEL2, MAT.Metal) end
  quiet(P("HasLamp", V(1, 0.4, 40), c * CF(0, 24, 46), RGB(255, 244, 222), MAT.Neon)).Transparency = 0.3
  soft((c * CF(0, 0, -14)).Position.X, (c * CF(0, 0, -14)).Position.Z, 46, 34, 0, RGB(255, 255, 255), 0.25, SOOT)
end

function Set.air(m, at)
  AT, ROOT = at, m
  local rng = Random.new(61)
  local g = 0.14
  local function slab(x0, x1, z0, z1, col) P("Apron", V(x1 - x0 - 2 * g, 1, z1 - z0 - 2 * g), CF((x0 + x1) / 2, -0.5, (z0 + z1) / 2), col, MAT.Concrete) end
  local function tone(k) return mixC(AC1, (rng:NextNumber() < 0.5) and AC2 or AC3, rng:NextNumber() * k) end
  -- 近处十四块见方五米多的板，外面换大块
  for i = -7, 6 do
    for k = -7, 6 do slab(i * 20, i * 20 + 20, k * 20, k * 20 + 20, tone(0.55)) end
  end
  for i = -4, 3 do
    for k = -4, 3 do
      local x0, x1, z0, z1 = i * 100, i * 100 + 100, k * 100, k * 100 + 100
      -- 扣掉中间那块 ±140
      local function cut(a0, a1, b0, b1) if a1 - a0 > 1 and b1 - b0 > 1 then slab(a0, a1, b0, b1, tone(0.35)) end end
      local cx0, cx1, cz0, cz1 = math.max(x0, -140), math.min(x1, 140), math.max(z0, -140), math.min(z1, 140)
      if cx0 < cx1 and cz0 < cz1 then
        cut(x0, cx0, z0, z1)
        cut(cx1, x1, z0, z1)
        cut(cx0, cx1, z0, cz0)
        cut(cx0, cx1, cz1, z1)
      else
        cut(x0, x1, z0, z1)
      end
    end
  end
  P("Apron", V(800, 1, 800), CF(0, -0.86, 0), RGB(74, 71, 64), MAT.Concrete)   -- 板缝底下那一层
  for _, q in ipairs({ { 0, 1200, 4000, 1600 }, { 0, -1200, 4000, 1600 }, { 1200, 0, 1600, 800 }, { -1200, 0, 1600, 800 } }) do
    local sx, sz = math.min(q[3], 2040), q[4]
    if q[3] > 2040 then
      for _, s in ipairs({ -1, 1 }) do P("Field", V(2000, 1, sz), CF(s * 1000, -0.9, q[2]), RGB(158, 140, 106), MAT.Ground) end
    else
      P("Field", V(sx, 1, sz), CF(q[1], -0.9, q[2]), RGB(158, 140, 106), MAT.Ground)
    end
  end

  -- 漆线：滑行线（黄，镶黑边）、停机位的停止线、设备区的红白线；都磨断了
  local lr = Random.new(9)
  local function line(x0, z0, x1, z1, w, c1, c2, wear)
    local dx, dz = x1 - x0, z1 - z0
    local L = math.abs(dx) + math.abs(dz)
    local wide = math.abs(dx) > math.abs(dz)
    local a, n = 0, 0
    while a < L - 0.05 do
      local b = math.min(L, a + (c2 and 3 or lr:NextNumber(5, 14)))
      if L - b < 1.2 then b = L end
      local col = c2 and ((n % 2 == 0) and c1 or c2) or mixC(c1, AC2, lr:NextNumber(0, 0.4))
      quiet(P("Line", V(wide and (b - a) or w, 0.1, wide and w or (b - a)), CF(x0 + dx * (a + b) / 2 / L, 0.01, z0 + dz * (a + b) / 2 / L), col, MAT.Concrete))
      a = b + ((lr:NextNumber() < (wear or 0.25) and b < L) and lr:NextNumber(0.3, 1.6) or 0)
      n += 1
    end
  end
  line(0, -360, 0, -9, 0.8, AY)
  for _, s in ipairs({ -1, 1 }) do line(s * 0.72, -360, s * 0.72, -9, 0.34, RGB(52, 51, 48), nil, 0.1) end
  line(-7, -8.3, 7, -8.3, 0.9, AY)
  line(-60, -360, -60, 128, 0.8, AY)
  line(-59.4, -150, -0.9, -150, 0.8, AY)
  for _, s in ipairs({ -1, 1 }) do line(s * 34, -40, s * 34, 46, 0.5, RGB(150, 58, 46), AW, 0.12) end
  line(-33.6, 46.5, 33.6, 46.5, 0.5, RGB(150, 58, 46), AW, 0.12)
  -- 系留环、排水井盖
  for i = -2, 2 do
    for k = -2, 2 do quiet(vcyl("TieDown", 0.05, 0.9, i * 20 + 10, 0.05, k * 20 + 10, RGB(62, 60, 56), MAT.Metal)) end
  end
  -- 污渍：滴油、轮胎黑印、尾喷口熏黑的一片
  for _, s in ipairs({ { 1.5, 4, 9, 8 }, { -5, 13, 8, 12 }, { 5.5, 15, 7, 9 }, { 0.5, 25, 10, 9 }, { -11, -4, 7, 6 }, { 11, 3, 8, 7 }, { -24, 10, 10, 9 }, { 25, 24, 11, 9 }, { -26, 34, 12, 10 }, { 22, -22, 9, 8 } }) do
    soft(s[1], s[2], s[3], s[4], rng:NextNumber(0, 3), RGB(255, 255, 255), 0.12, SOOT)
  end
  soft(0, 58, 26, 46, 0, RGB(255, 255, 255), 0.1, SOOT)
  soft(-2, 86, 34, 40, 0.3, RGB(255, 255, 255), 0.35, SOOT, 0.155)
  for _, x in ipairs({ -4.2, 0, 4.2 }) do
    for i = 0, 7 do soft(x + math.sin(i * 1.9) * 0.3, -22 - i * 17, 1.6, 21, 0, RGB(24, 23, 21), 0.2, SMOKE, (i % 2 == 0) and 0.095 or 0.155) end
  end
  for i = 0, 5 do soft(-60 + math.sin(i * 2.3) * 1.2, -170 + i * 62, 5, 70, 0, RGB(28, 26, 24), 0.3, SMOKE) end

  -- 背后一排加固机库（正面朝 −Z），之间堆土；右边一座维修机库（朝 +X）
  for i = 0, 2 do shelter(CF(62 - i * 150, 0, 176), 5 + i) end
  for i = 0, 2 do   -- 堆在机库之间的土坡
    quiet(egg("Berm", V(58, 34, 100), CF(-13 - i * 150, -3, 236), RGB(150, 132, 98), MAT.Ground))
  end
  do
    local c = CF(-262, 0, 24) * ANG(0, -math.pi / 2, 0)   -- 局部 −Z 朝世界 +X
    local W, H, D = 150, 40, 110
    local SID, FR = RGB(138, 144, 138), RGB(92, 100, 98)
    for _, s in ipairs({ -1, 1 }) do
      box(c, "MhSide", 2, H, D, s * (W / 2 - 1), H / 2, D / 2, SID, MAT.Metal)
      box(c, "MhFront", 14, H - 0.3, 1.6, s * (W / 2 - 7.12), (H - 0.3) / 2, 0, SID, MAT.Metal)
      box(c, "MhDoor", 26, H - 6, 1.2, s * (W / 2 - 24), (H - 6) / 2, -1.8, RGB(104, 114, 108), MAT.Metal)
      for k = 0, 6 do box(c, "MhDoorRib", 0.5, H - 7, 0.5, s * (W / 2 - 24) + (k - 3) * 4, (H - 6) / 2, -2.6, RGB(88, 98, 92), MAT.Metal) end
      for k = 0, 2 do box(c, "MhRib", 0.6, H - 1, 0.5, s * (W / 2 - 2 - k * 5), H / 2, -1.0, mixC(SID, DARK, 0.2), MAT.Metal) end
      P("MhRoof", V(W / 2 + 4, 1.6, D + 6 + ((s > 0) and 0.3 or 0)), c * CF(s * W / 4, H + 6.4, D / 2) * ANG(0, 0, -s * 0.16), RGB(108, 112, 108), MAT.Metal)
    end
    box(c, "MhHeader", W - 28, 6, 1.8, 0, H - 3, 0, FR, MAT.Metal)
    box(c, "MhGable", W, 6, 1.4, 0, H + 2.6, 0.4, SID, MAT.Metal)
    box(c, "MhGable", W / 2, 5, 1.2, 0, H + 7.4, 0.8, SID, MAT.Metal)
    box(c, "MhBack", W - 4, H, 2, 0, H / 2, D - 1, RGB(60, 62, 62), MAT.Metal)
    box(c, "MhFloor", W - 4, 0.5, D - 2.6, 0, -0.18, D / 2 - 1.2, RGB(104, 102, 96), MAT.Concrete)
    for i = 0, 3 do quiet(box(c, "MhLamp", 1.2, 0.5, 60, -48 + i * 32, H - 2.4, 56, RGB(255, 246, 228), MAT.Neon)) end
    for k = 0, 4 do box(c, "MhTruss", W - 6, 1.4, 1.2, 0, H - 0.4, 12 + k * 21, STEEL2, MAT.Metal) end
    local lp = P("MhLight", V(1, 1, 1), c * CF(0, H - 8, 40), BLACK)
    lp.Transparency, lp.CastShadow = 1, false
    local pl = Instance.new("PointLight")
    pl.Range, pl.Brightness, pl.Color = 60, 1.4, RGB(255, 240, 216)
    pl.Parent = lp
    toolCart(c * CF(-30, 0, 20))
    engineStand(c * CF(22, 0, 26))
    for i = 0, 2 do drum(c, 40 + i * 1.9, 14, OLIVE) end
  end

  -- 近处的地面设备（默认镜头里在飞机左后、右后）
  local function at2(x, z, yaw) return CF(x, 0, z) * ANG(0, rad(yaw or 0), 0) end
  bombs(at2(-31, 22, 34))
  bombs(at2(-62, 5, 58))
  jetOnDolly(at2(24, 68, 58))
  towTractor(at2(-34, -22, 200))
  gpu(at2(-23, 0, 74))
  cockpitLadder(at2(-15.5, -16, 90))
  fireCart(at2(-37.5, 3, 40))
  fireCart(at2(39, 28, -60))
  bowser(at2(-74, 78, 118))
  toolCart(at2(-26.5, 10, 50))
  workLamp(at2(-28, 34, -30))
  platformLadder(at2(-21, 44, 150))
  for i = 0, 1 do
    local q = at2(-50 - i * 5, 26 + i * 2, 10 * i)
    pallet(q, 0, 0, 0)
    for lv = 0, 1 do for j = 0, 1 do crate(q, 0, 0.42 + lv * 1.18, -0.74 + j * 1.48, 0, (i == 0) and OLIVE or WOOD, 3.2) end end
  end
  for i = 0, 3 do drum(at2(-54, 38, 20), (i % 2) * 1.8, math.floor(i / 2) * 1.8, (i == 1) and RGB(120, 46, 38) or OLIVE) end
  -- 电源车拖过去的电缆
  do
    local pts = { V(-20.4, 0.14, -0.6), V(-16.5, 0.14, 1.8), V(-12, 0.14, 0.4), V(-8, 0.14, -2.6), V(-4.4, 0.14, -3.4) }
    for i = 1, #pts - 1 do quiet(tube(CF(), "Cable", pts[i], pts[i + 1], 0.24, RUBBER, MAT.Rubber)) end
  end
  for _, q in ipairs({ { 34, -40 }, { 34, 46 }, { -34, 46 }, { -34, -40 } }) do cone(q[1] + ((q[1] > 0) and 1.6 or -1.6), q[2]) end
  -- 轮挡：摆在停机位边上备用（机轮的位置每架都不一样，不去凑）
  for i = 0, 3 do
    local c = at2(-29 + (i % 2) * 2.2, -8 + math.floor(i / 2) * 1.2, 12 * i)
    wedge("Chock", V(1.7, 0.6, 0.7), c * CF(0, 0.3, 0), RGB(168, 134, 52), MAT.Wood)
  end

  -- 灯杆、塔台、雷达罩、风向袋、导流板、围栏、远处的营房
  for _, q in ipairs({ { -150, 130 }, { 128, 150 }, { -196, -120 }, { 196, 60 } }) do
    vcyl("MastFoot", 2.4, 5, q[1], 0, q[2], AC2, MAT.Concrete)
    P("Mast", V(1.3, 64, 1.3), CF(q[1], 34, q[2]), RGB(120, 122, 120), MAT.Metal)
    P("MastBar", V(12, 0.6, 1), CF(q[1], 65.6, q[2]), RGB(96, 98, 98), MAT.Metal)
    for k = -2, 2 do P("MastHead", V(1.9, 1.5, 1.1), CF(q[1] + k * 2.6, 66.8, q[2]) * ANG(0.5, 0, 0), RGB(70, 72, 72), MAT.Metal) end
  end
  do
    local c = CF(-176, 0, 330)
    local W1 = RGB(172, 168, 154)
    box(c, "TwShaft", 17, 78, 17, 0, 39, 0, W1, MAT.Concrete)
    for i = 0, 7 do box(c, "TwWin", 3, 3.4, 0.4, -4, 9 + i * 9, -8.6, RGB(52, 62, 66), MAT.Glass) end
    box(c, "TwDeck", 28, 2.4, 28, 0, 79, 0, RGB(120, 118, 110), MAT.Concrete)
    for k = 0, 7 do
      local a = k / 8 * math.pi * 2
      P("TwGlass", V(9.6, 9.4, 0.5), c * ANG(0, a, 0) * CF(0, 85.2, -11.2) * ANG(0.2, 0, 0), RGB(50, 68, 72), MAT.Glass)
      P("TwPost", V(0.7, 10, 0.7), c * ANG(0, a + math.pi / 8, 0) * CF(0, 85.2, -12.2) * ANG(0.2, 0, 0), RGB(84, 86, 84), MAT.Metal)
    end
    rod(c, "TwRoof", 1.8, 29, 0, 91.2, 0, RGB(94, 96, 94), MAT.Metal)
    rod(c, "TwMast", 16, 0.6, 3, 100, 0, STEEL, MAT.Metal)
    box(c, "TwBase", 62, 14, 34, 14, 7, 4, mixC(W1, AC2, 0.4), MAT.Concrete)
    for i = 0, 6 do box(c, "TwWin", 4.6, 4, 0.4, -12 + i * 8, 8.4, -13.2, RGB(52, 62, 66), MAT.Glass) end
    box(c, "TwBaseCap", 64, 1.2, 36, 14, 14.4, 4, RGB(120, 118, 110), MAT.Concrete)
  end
  do   -- 雷达：钢架 + 白色球罩
    local c = CF(84, 0, 350)
    for _, q in ipairs({ { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } }) do
      bar(c, "RadLeg", V(q[1] * 7, 0, q[2] * 7), V(q[1] * 5, 34, q[2] * 5), 0.9, 0.9, STEEL, MAT.Metal)
      bar(c, "RadBrace", V(q[1] * 7, 4, q[2] * 7), V(-q[1] * 5.6, 22, q[2] * 5.6), 0.4, 0.4, STEEL, MAT.Metal)
    end
    rod(c, "RadDeck", 1.4, 16, 0, 34.6, 0, RGB(120, 122, 118), MAT.Metal)
    P("RadDome", V(19, 19, 19), c * CF(0, 43, 0), RGB(206, 204, 194), MAT.SmoothPlastic, PT.Ball)
  end
  do   -- 风向袋
    vcyl("SockPole", 22, 0.5, 118, 0, 96, RGB(176, 174, 166), MAT.Metal)
    local c = CF(118, 21, 96) * ANG(0, -0.6, 0)
    for i = 0, 4 do rod(c, "Sock", 2.2, 2.0 - i * 0.24, -1.6 - i * 2.1, -0.2 - i * i * 0.22, 0, (i % 2 == 0) and RGB(178, 92, 46) or RGB(200, 196, 184), MAT.Fabric, ANG(0, 0, 0.08 + i * 0.09)) end
  end
  for i = 0, 7 do   -- 导流板
    local c = CF(132 + i * 9.4, 0, -36 + i * 3)
    P("Blast", V(9, 12, 0.6), c * CF(0, 5.6, 0) * ANG(-0.5, 0.3, 0), RGB(124, 124, 116), MAT.Metal)
    P("BlastRib", V(0.6, 11, 0.8), c * CF(0, 5.2, 1.2) * ANG(-0.5, 0.3, 0), STEEL2, MAT.Metal)
  end
  for i = 0, 3 do   -- 营房
    local c = CF(168 + (i % 2) * 74, 0, 232 + math.floor(i / 2) * 60) * ANG(0, 0.1, 0)
    local col = mixC(RGB(156, 146, 122), RGB(140, 134, 116), rng:NextNumber())
    box(c, "Hut", 58, 13, 26, 0, 6, 0, col, MAT.Concrete)
    for _, s in ipairs({ -1, 1 }) do P("HutRoof", V((s > 0) and 60.3 or 60, 0.8, 15.4), c * CF(0, 15, s * 6.8) * ANG(s * 0.42, 0, 0), RGB(112, 88, 72), MAT.CorrodedMetal) end
    for k = 0, 5 do box(c, "HutWin", 3.6, 3.4, 0.4, -24 + k * 9.6, 7.4, -13.1, RGB(56, 66, 70), MAT.Glass) end
  end
  for i = 0, 24 do vcyl("FencePost", 7, 0.4, -384 + i * 32, -0.4, 392, RGB(120, 118, 110), MAT.Metal) end
  for _, y in ipairs({ 2, 4.2, 6.4 }) do quiet(P("FenceRail", V(768, 0.18, 0.18), CF(0, y, 392), RGB(120, 118, 110), MAT.Metal)) end
  -- 远山：绕一圈，雾里一层层淡下去
  for i = 0, 21 do
    local a = i / 22 * math.pi * 2
    local far = 1840 + (i % 3) * 170
    local h = 96 + ((i * 7) % 5) * 26
    quiet(egg("Hill", V(760, h * 2, 420), CF(math.sin(a) * far, -16, math.cos(a) * far) * ANG(0, a, 0), RGB(152, 134, 104), MAT.Sandstone))
  end
  ROOT = nil
end

return Set

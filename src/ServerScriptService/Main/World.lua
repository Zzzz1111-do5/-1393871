--!native
--!optimize 2
-- 全面大战场：地图——光影、地形（Map.lua 的高度按块写体素）、整片海水和海底、远海平面、
--   5 个据点（旗杆、旗、地上的圈、沙袋）、守方机场、港口镇（崖下的码头：挡土墙、坡道、木码头、吊车、集装箱堆场、油罐）、指挥所、北岸营地、灯塔、
--   西礁岛岸防炮台、攻方机场岛、攻方舰队（固定平台，打不掉）；细节（World.details）：防爆掩体、油库、雷达、HESCO 墙、瞭望塔、停机坪、
--   海滩后面的沙袋战壕、烧毁的坦克 / 卡车 / 登陆艇 / 直升机、路口检查站、镇上的路灯和车
--   都是锚定的静态零件；小装饰不挡人、不挡射线、不投影，省性能
local RS = game:GetService("ReplicatedStorage")
local Lighting = game:GetService("Lighting")
local Map = require(RS:WaitForChild("Map"))

local World = {}

local V, CF, RGB, MAT = Vector3.new, CFrame.new, Color3.fromRGB, Enum.Material
local CYL = Enum.PartType.Cylinder
local UP = CFrame.Angles(0, 0, math.pi / 2)   -- Roblox 圆柱的轴在 X：转 90° 立起来

local C = {
  concrete = RGB(168, 168, 162), asphalt = RGB(52, 54, 58), dark = RGB(38, 40, 44), glass = RGB(66, 104, 134),
  white = RGB(236, 236, 230), red = RGB(200, 50, 45), yellow = RGB(236, 190, 40), sandbag = RGB(176, 160, 116),
  wood = RGB(120, 88, 58), metal = RGB(122, 126, 130), roof = RGB(150, 70, 52), wall = RGB(214, 204, 178),
  hull = RGB(118, 124, 128), deck = RGB(70, 74, 78), olive = RGB(92, 104, 70), tent = RGB(110, 118, 84),
}
World.C = C

-- 零件：solid 挡人（墙、楼、船体），否则是装饰（不挡人、不挡射线、小的不投影）
local function part(parent, size, cf, color, mat, shape, solid)
  local p = Instance.new("Part")
  if shape then p.Shape = shape end
  p.Anchored = true
  p.Size = size
  p.CFrame = cf
  p.Color = color
  p.Material = mat or MAT.SmoothPlastic
  p.TopSurface = Enum.SurfaceType.Smooth
  p.BottomSurface = Enum.SurfaceType.Smooth
  if not solid then
    p.CanCollide = false
    p.CanQuery = false
    p.CanTouch = false
    if size.Magnitude < 8 then p.CastShadow = false end
  end
  p.Parent = parent
  return p
end
World.part = part
local function cyl(parent, h, dia, cf, color, mat, solid) return part(parent, V(h, dia, dia), cf * UP, color, mat, CYL, solid) end
World.cyl = cyl
local function wedge(parent, size, cf, color, mat, solid)
  local w = Instance.new("WedgePart")
  w.Anchored, w.Size, w.CFrame, w.Color, w.Material = true, size, cf, color, mat or MAT.SmoothPlastic
  if not solid then w.CanCollide, w.CanQuery, w.CanTouch = false, false, false end
  w.Parent = parent
  return w
end
local function folder(name, parent)
  local f = Instance.new("Folder")
  f.Name = name
  f.Parent = parent or workspace
  return f
end
-- 开了流式加载（Workspace.StreamingEnabled）：一栋房子整栋一起流进流出（不会先来了看不见的碰撞盒、墙还没到，或者只剩半栋）
local function atomic(m)
  pcall(function() m.ModelStreamingMode = Enum.ModelStreamingMode.Atomic end)
end
-- 地面高度上的一点（海上是海面）
local function at(x, z, dy) return V(x, Map.ground(x, z) + (dy or 0), z) end

-- 头顶的字（离远了跟着变小）
local function sign(p, text, height, w, h, color, maxDist)
  local bb = Instance.new("BillboardGui")
  bb.Size = UDim2.new(w or 16, 0, h or 3, 0)
  bb.StudsOffsetWorldSpace = V(0, height, 0)
  bb.LightInfluence = 0
  bb.MaxDistance = maxDist or 400
  bb.AlwaysOnTop = false
  bb.Parent = p
  local t = Instance.new("TextLabel")
  t.Size = UDim2.fromScale(1, 1)
  t.BackgroundTransparency = 1
  t.Font = Enum.Font.Roboto
  t.TextScaled = true
  t.TextColor3 = color or Color3.new(1, 1, 1)
  t.TextStrokeTransparency = 0.3
  t.Text = text
  t.Parent = bb
  return bb, t
end
World.sign = sign

-- 夜里的灯：霓虹小块 + 光晕（BillboardGui：远处也看得见一个亮点）+ 可选的点光源 / 射灯（spot = { face, angle }，照向那一面）
--   光源都不投影（几十盏投影的灯太费）；小装饰不挡人、不挡射线
local function light(parent, pos, color, size, range, bright, spot, px)
  local p = part(parent, V(size, size * 0.6, size), CF(pos), color, MAT.Neon)
  p.CastShadow = false
  local bb = Instance.new("BillboardGui")
  bb.Name = "Glow"
  bb.Size = UDim2.new(size * 4, px or 4, size * 4, px or 4)
  bb.LightInfluence = 0
  bb.MaxDistance = 6000
  bb.Parent = p
  local halo = Instance.new("Frame")
  halo.AnchorPoint, halo.Position, halo.Size = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5), UDim2.fromScale(1, 1)
  halo.BackgroundColor3, halo.BackgroundTransparency, halo.BorderSizePixel = color, 0.76, 0
  halo.Parent = bb
  local core = Instance.new("Frame")
  core.AnchorPoint, core.Position, core.Size = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5), UDim2.fromScale(0.36, 0.36)
  core.BackgroundColor3, core.BackgroundTransparency, core.BorderSizePixel = color:Lerp(Color3.new(1, 1, 1), 0.5), 0.02, 0
  core.Parent = bb
  for _, fr in ipairs({ halo, core }) do
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0.5, 0)
    c.Parent = fr
  end
  if range then
    local L = spot and Instance.new("SpotLight") or Instance.new("PointLight")
    L.Color, L.Range, L.Brightness, L.Shadows = color, range, bright or 1.5, false
    if spot then L.Face, L.Angle = spot.face or Enum.NormalId.Bottom, spot.angle or 70 end
    L.Parent = p
  end
  return p
end
World.light = light
-- 探照灯杆：一根杆子、顶上一盏往下照的大灯（营地、停机坪、登陆平台）
local function floodPole(parent, x, y, z, h, color, range)
  part(parent, V(0.7, h, 0.7), CF(x, y + h / 2, z), RGB(60, 62, 66), MAT.Metal, nil, true)
  part(parent, V(3.2, 0.5, 1.6), CF(x, y + h, z), RGB(40, 42, 46), MAT.Metal)
  light(parent, V(x, y + h - 0.4, z), color or RGB(255, 226, 178), 1.4, range or 110, 2.4, { face = Enum.NormalId.Bottom, angle = 95 }, 3)
end
World.floodPole = floodPole

---------------------------------------------------------------- 光影

-- 昼夜更替（用户 11-25「给沙漠地图做个昼夜更替」；11-26「所有地图开局默认白天」）：光照由客户端 DayNight.lua 按钟点画，
--   这里开服时先按当前钟点设一套（数和客户端同一份：ReplicatedStorage/LightLooks.lua）——原来这里写死夜里那套，开局在白天时，
--   服务器这一下复制到客户端，画面先闪一下夜里、过 0.1 秒 DayNight 才改回来。还建好客户端要调的几样：大气、天空、泛光、调色
--   用户 11-27 光影照战雷（LightLooks.lua 开头写了为什么这么调）：按图设纬度（太阳低一点、影子长一点）、全局风（烟尘、草顺着一个方向飘）
-- LightLooks 读不到（脚本没换全）时的兜底：原来写死的那套（11-25 DayNight 的白天 / 夜里、11-22「视野无限远」的大气），按开服的钟点二选一——
--   不能落到 Roblox 的默认值（Atmosphere 默认 Density 0.395：几百格外就灰成一片；泛光、调色也是默认的）。客户端 DayNight 那时也起不来，
--   画面就停在这一套上（钟点不走），能玩、不难看
local FALLBACK = {
  day = { bright = 3.3, amb = RGB(56, 58, 64), oamb = RGB(104, 108, 116), top = RGB(255, 246, 230), bot = RGB(42, 38, 32), diff = 1, spec = 1, exp = 0.05,
    shadow = 0.12, dens = 0.07, off = 0.06, acol = RGB(196, 208, 224), adec = RGB(96, 112, 136), glare = 0.35, haze = 0.3,
    bloomI = 0.6, bloomS = 26, bloomT = 1.3, ccB = 0.02, ccC = 0.12, ccS = 0.08, ccTint = RGB(255, 251, 244) },
  night = { bright = 2.2, amb = RGB(14, 17, 24), oamb = RGB(38, 45, 62), top = RGB(140, 160, 210), bot = RGB(8, 10, 16), diff = 0.35, spec = 0.9, exp = 0.55,
    shadow = 0.3, dens = 0.085, off = 0.06, acol = RGB(44, 54, 76), adec = RGB(12, 15, 24), glare = 0.15, haze = 0.5,
    bloomI = 1.1, bloomS = 36, bloomT = 1.05, ccB = 0.02, ccC = 0.14, ccS = -0.12, ccTint = RGB(222, 232, 255) },
}
World.LIGHT_FALLBACK = FALLBACK   -- 测试用
function World.lighting()
  -- 开服记一次这一圈从哪一刻起算，之后跨局接着走（ReplicatedStorage/DayClock.lua；每局开局 Round.lua 拨回早上）
  pcall(function()
    if type(workspace:GetAttribute("DayT0")) ~= "number" then
      local DC = require(RS:WaitForChild("DayClock"))
      local DN = require(RS:WaitForChild("Config")).DayNight or {}
      workspace:SetAttribute("DayT0", DC.t0For(DN.start or 15.5))
    end
  end)
  -- 这一局的战场那套（训练场那块由客户端按镜头换）；LightLooks 没换进来（脚本没换全）就用上面的兜底那套
  local LL, v, key, clock = nil, nil, "hoggar", 2.3
  local okL, errL = pcall(function()
    local DC = require(RS:WaitForChild("DayClock"))
    clock = DC.clock()
    LL = require(RS:WaitForChild("LightLooks", 10))   -- 等 10 秒（项目里等模块的规矩；原来 20 秒）
    key = LL.keyFor(Map, nil)
    v = LL.at(key, LL.weights(clock, DC))
  end)
  if not okL then
    warn("[全面大战场] 光照参数（ReplicatedStorage.LightLooks）读不了，先用原来的那套：" .. tostring(errL))
    LL = nil
    local okD, dk = pcall(function() return require(RS:WaitForChild("DayClock", 5)).dayK(clock) end)
    v = (okD and type(dk) == "number" and dk >= 0.5) and FALLBACK.day or FALLBACK.night
  end
  -- 新版光照（Technology 弃用了）：LightingStyle = Realistic（写实：硬的太阳影子、高光）、PrioritizeLightingQuality = false。
  --   后一项官方说明：画质档往下降的时候先降什么——true 先保住近处的高级阴影、高质量着色器（视野距离先缩），false 先保住视野距离
  --   （光照、着色先降）；满画质时两样一样。用户 11-22 要「视野无限远」、11-27 要 M3 上非常丝滑（M3 跟不上时 Roblox 自动把画质档往下调）：false。
  --   这两项游戏脚本写不了（API 的写权限是 PluginOrOpenCloud：只有插件、命令栏、Open Cloud 能改，同 Terrain.Decoration、StreamingEnabled），
  --   真游戏里下面两行会被 pcall 吞掉，以地点文件为准：tools/build.luau、build_rbxlx.py 写好了；已经导入过的地点要在 Studio 里改一次
  --   （Lighting 的属性里 PrioritizeLightingQuality 取消勾选，docs/import_guide.txt「三、只换脚本」）。留着这两行：模拟器里能写，测试照这个查
  pcall(function() Lighting.LightingStyle = Enum.LightingStyle.Realistic end)
  pcall(function() Lighting.PrioritizeLightingQuality = false end)
  if v then pcall(function()
    Lighting.ClockTime = math.floor(clock / 0.02 + 0.5) * 0.02
    Lighting.GeographicLatitude = LL and (LL.LAT[key] or LL.LAT0) or 23
    Lighting.Brightness = v.bright
    Lighting.GlobalShadows = true
    Lighting.Ambient = v.amb
    Lighting.OutdoorAmbient = v.oamb
    Lighting.ColorShift_Top = v.top
    Lighting.ColorShift_Bottom = v.bot
    Lighting.EnvironmentDiffuseScale = v.diff
    Lighting.EnvironmentSpecularScale = v.spec
    Lighting.ShadowSoftness = v.shadow
    Lighting.ExposureCompensation = v.exp
    Lighting.FogColor = v.fogc or v.acol
    Lighting.FogStart = v.fogs or 900
    Lighting.FogEnd = v.foge or 100000
  end) end
  -- 全局风（格/秒）：WindAffectsDrag 的烟尘、地形的草、云都顺着它；暴风雨（客户端 Warfx.lua）在这个基础上往大了插
  if LL then pcall(function() workspace.GlobalWind = LL.WIND[key] end) end
  pcall(function()
    -- 距离雾与 Atmosphere 互斥。第一帧就按地图选，避免客户端就绪前远山被天空盒染成深蓝。
    local atm = Lighting:FindFirstChildOfClass("Atmosphere")
    if LL and LL.LEGACY_FOG and LL.LEGACY_FOG[key] then
      if atm then atm.Parent = nil end
      return
    end
    atm = atm or Instance.new("Atmosphere")
    if v then atm.Density, atm.Offset, atm.Color, atm.Decay, atm.Glare, atm.Haze = v.dens, v.off, v.acol, v.adec, v.glare, v.haze end
    atm.Parent = Lighting
  end)
  pcall(function()   -- 星空、大一点的月亮（雪山客户端换成银河天空盒、木卫三：SnowLook.lua）
    local sky = Lighting:FindFirstChildOfClass("Sky") or Instance.new("Sky")
    sky.StarCount = 6000
    sky.MoonAngularSize = 13
    sky.SunAngularSize = 11   -- 默认 21：太大、像卡通；开镜时客户端再缩（DayNight.lua）
    sky.CelestialBodiesShown = true
    if LL and LL.setSky then LL.setSky(sky, key) end
    sky.Parent = Lighting
  end)
  pcall(function()   -- 后期：亮的东西（火球、闪光、灯、曳光）泛光；调色（DayNight 跟着钟点改）
    local bloom = Lighting:FindFirstChild("NightBloom") or Instance.new("BloomEffect")
    bloom.Name = "NightBloom"
    if v then bloom.Intensity, bloom.Size, bloom.Threshold = v.bloomI, v.bloomS, v.bloomT end
    bloom.Parent = Lighting
    local cc = Lighting:FindFirstChild("NightGrade") or Instance.new("ColorCorrectionEffect")
    cc.Name = "NightGrade"
    if v then cc.Brightness, cc.Contrast, cc.Saturation, cc.TintColor = v.ccB, v.ccC, v.ccS, v.ccTint end
    cc.Parent = Lighting
  end)
end

---------------------------------------------------------------- 地形

-- Mud：弹坑烧焦的地面（Battle.lua 把坑里坑边的草、土、沙换成它；地图别处不用泥）——焦黑偏褐
-- LeafyGrass：草地（用户 11-21：坦克还是半截身子在地里——Roblox 会动的草叶只长在 Grass 材质上，脚本又改不了 Decoration / GrassLength，
--   writeChunk 把 Grass 都写成 LeafyGrass，染成原来草地的颜色）
local TERRAIN_COLORS = { Grass = RGB(96, 146, 64), LeafyGrass = RGB(98, 148, 64), Sand = RGB(226, 208, 160), Rock = RGB(124, 118, 110), Slate = RGB(98, 98, 104), Ground = RGB(122, 98, 70),
  Mud = RGB(54, 47, 40), Concrete = RGB(150, 148, 140), Asphalt = RGB(70, 72, 76) }   -- 水泥、柏油：港口的码头平地、坡道

---------------------------------------------------------------- 地形网格器校准
-- 用户 11-22：「无数个 AI 修了半天修不好，坦克半截身子卡在地里」。
--   车、机器人小兵、沙袋、工事全按 Map.height（一个数）摆；地形是 4 格见方的体素，最上面那个体素填几成（占有率）是我们写的，
--   画出来的地面到底在哪是 Roblox 的网格器定的——它不是「填几成，地面就在几成高」（2017 年有人试过一块全是一成满的体素，看着是满的；
--   2024 年有人把占有率乘 10 才去掉棱）。画出来的地面比 Map.height 高一截，车就像半截陷在地里，草叶去掉了也一样。
--   办法：开服写地图之前，在地图外面很深的地方（谁也看不见）写两排试验平台，最上面一层体素分别填 0、5%、10%……100%，
--   用射线量每块的地面实际在哪，得到「占有率 → 地面在这一层体素里几成高」的对照表；写地图时倒过来查：想让地面在 Map.height，
--   就填对照表里对应的占有率。量不出来（射线打不到、数不对）就照原来的写法，Output 里说一声。
--   量出来的表写在 Terrain 的属性 SurfCal 上（客户端性能面板、测试看），Output 里也打一行
local CAL_OCC = { 0, 0.05, 0.1, 0.15, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 1 }
local CAL_PAD, CAL_GAP = 6, 4   -- 每块试验平台 6 × 6 列，平台之间空 4 列（边上的斜坡不影响中间）
local CAL = {}                  -- [材质名] = { o = {…}, s = {…} }：s 单调不减，s[1] 是全空（下面一层满）、s[#] 是这一层也满
local function calibrate(T, mats)
  local RES = Map.RES
  local SR = Map.SEA_R or Map.R
  local x0 = math.floor((SR + 2048) / RES) * RES   -- 地图外面
  local y0 = -2048                                  -- 很深：海底下面空着
  local z0 = 0
  local n = #CAL_OCC
  local NX, NY, NZ = n * (CAL_PAD + CAL_GAP), 5, #mats * (CAL_PAD + CAL_GAP)
  local M, O = table.create(NX), table.create(NX)
  for i = 1, NX do
    local Mi, Oi = table.create(NY), table.create(NY)
    for j = 1, NY do
      local mr, orow = table.create(NZ, MAT.Air), table.create(NZ, 0)
      Mi[j], Oi[j] = mr, orow
    end
    M[i], O[i] = Mi, Oi
  end
  -- 第 0、1 层满（底座），第 2 层是试验的那层（占有率按平台），第 3、4 层空
  for a = 0, n - 1 do
    for b = 0, #mats - 1 do
      for di = 0, CAL_PAD - 1 do
        for dk = 0, CAL_PAD - 1 do
          local i, k = a * (CAL_PAD + CAL_GAP) + di + 1, b * (CAL_PAD + CAL_GAP) + dk + 1
          M[i][1][k], O[i][1][k] = MAT.Ground, 1
          M[i][2][k], O[i][2][k] = mats[b + 1], 1
          local oc = CAL_OCC[a + 1]
          if oc > 0 then M[i][3][k], O[i][3][k] = mats[b + 1], oc end
        end
      end
    end
  end
  local reg = Region3.new(V(x0, y0, z0), V(x0 + NX * RES, y0 + NY * RES, z0 + NZ * RES))
  local okW = pcall(function() T:WriteVoxels(reg, RES, M, O) end)
  if not okW then return false, "写试验平台失败" end
  local params = RaycastParams.new()
  params.FilterType = Enum.RaycastFilterType.Include
  params.FilterDescendantsInstances = { T }
  params.IgnoreWater = true
  local ybT = y0 + 2 * RES   -- 试验那层的底
  local res, why = nil, "射线打不到试验平台"
  for _ = 1, 40 do   -- 刚写的体素物理那边可能还没好：最多等两秒左右
    local all = {}
    local ok = true
    for b = 1, #mats do
      local o, sv = {}, {}
      for a = 1, n do
        local cx = x0 + ((a - 1) * (CAL_PAD + CAL_GAP) + CAL_PAD / 2) * RES
        local cz = z0 + ((b - 1) * (CAL_PAD + CAL_GAP) + CAL_PAD / 2) * RES
        local hit = workspace:Raycast(V(cx, y0 + NY * RES + 6, cz), V(0, -(NY * RES + 12), 0), params)
        if not hit then ok = false break end
        o[a], sv[a] = CAL_OCC[a], (hit.Position.Y - ybT) / RES
      end
      if not ok then break end
      all[mats[b].Name] = { o = o, s = sv }
    end
    if ok then res = all break end
    task.wait(0.05)
  end
  pcall(function() T:FillBlock(CFrame.new(reg.CFrame.Position), reg.Size + V(8, 8, 8), MAT.Air) end)   -- 量完拆掉
  if not res then return false, why end
  -- 检查：全空那块的地面在层底附近、全满那块正好高一层（换个位置的同一种摆法）；数值整理成单调不减
  for name, t in pairs(res) do
    local s0, s1 = t.s[1], t.s[#t.s]
    if math.abs(s0) > 0.8 or math.abs(s1 - s0 - 1) > 0.2 then
      return false, string.format("%s 量出来不对：全空 %.2f、全满 %.2f", name, s0, s1)
    end
    for a = 2, #t.s do t.s[a] = math.max(t.s[a], t.s[a - 1]) end
    t.s[#t.s] = t.s[1] + 1   -- 全满就是上一层全空：按定义对齐
  end
  return true, res
end
-- 想让地面在高度 h：返回最上面那层体素的序号（y / RES 向下取整的那种）和它的占有率；这层下面全满、上面全空。
--   没校准：同原来的写法（地面在几成高就填几成，最少 5%）
local function surfAt(h, t)
  local x = h / Map.RES
  if not t then
    local j = math.floor(x)
    local f = x - j
    if f <= 1e-6 then return j, 0 end
    return j, math.max(f, 0.05)
  end
  local s, o = t.s, t.o
  local j = math.floor(x - s[1])
  local g = x - j   -- 在 [s0, s0 + 1) 里
  if g <= s[1] then return j, 0 end
  for a = 2, #s do
    if g <= s[a] then
      local s0, s1 = s[a - 1], s[a]
      if a == 2 and s1 - s0 > 0.1 then   -- 全空和最小的一档之间差得多（网格器画不出这么薄）：挑近的那个
        return j, ((g - s0) < (s1 - g)) and 0 or o[2]
      end
      if s1 - s0 < 1e-4 then return j, o[a] end
      return j, o[a - 1] + (g - s0) / (s1 - s0) * (o[a] - o[a - 1])
    end
  end
  return j, 1
end
local function calFor(mat) return CAL[mat.Name] or CAL.LeafyGrass end
World.surfAt = function(h, matName) return surfAt(h, matName and (CAL[matName] or CAL.LeafyGrass) or CAL.LeafyGrass) end   -- 测试用
World.terrainCal = function() return CAL end

-- 一块 64 × 64 列（256 × 256 格）：按高度写体素，海平面以下没土的格子是水。
--   n、yFloor（Battle.lua 填弹坑用）：只写 n × n 列的一小块，至少从 yFloor 往上写（坑底比这一小块里最低的地面还深）
-- 雪山（MapSnow）：谷边山体模型脚下的体素只写一层壳（Map.shellCol 说这一列是壳）——几百上千格高的山整列填实心要几十亿个体素；
--   壳从这一列和四邻里最低的那个往下 SHELL 格写到地面（陡坡上相邻两列的壳上下搭得上，侧面不漏缝），下面是空的（模型盖着，进不去）
local SHELL = 16
-- 训练场那一块（Zones.RANGE）的地形按训练场自己的图写（11-28：原来体素高度、壳、缓存、材质这几样问的是当前战场那张——
--   雪山的 voxelHeight 在十万格外给的是海底，训练场的挡弹墙、丘陵在雪山图上写成了塌坑）
local RANGE_P = nil
local function chunkProfile(x0, z0)
  local R = Map.Range
  if R and Map.zoneOf and Map.zoneOf(x0 + 1, z0 + 1) == "range" then
    RANGE_P = RANGE_P or { RES = 4, SEA_DEPTH = 30, height = R.height, material = R.material, underMat = R.underMat, GRASS = false }
    return RANGE_P
  end
  return Map
end
-- WriteVoxels 的材质 / 占有率三维表：按形状（列数 N、层数 NY）建一次反复用（12-02 卡顿排查）——每一格下面都会重新写一遍，
--   WriteVoxels 把数据拷走、不留着这些表；原来每写一份（16 × 16 列）新建三百来个小表，一张图写下来几千万个，垃圾回收一直在忙
local voxPool, hsPool, colPool = {}, {}, {}
local voxPoolN = 0   -- 存着几种形状：层数（NY）每份不一样，一种一份，写全图会攒几十上百种——超过 40 种就整个清掉重攒（常用的几种马上又建回来）
local function voxArrays(N, NY)
  local key = N * 4096 + NY
  local a = voxPool[key]
  if a then return a[1], a[2] end
  if voxPoolN >= 40 then
    table.clear(voxPool)
    voxPoolN = 0
  end
  voxPoolN += 1
  local M, O = table.create(N), table.create(N)
  for i = 1, N do
    local Mi, Oi = table.create(NY), table.create(NY)
    for j = 1, NY do Mi[j], Oi[j] = table.create(N), table.create(N) end
    M[i], O[i] = Mi, Oi
  end
  voxPool[key] = { M, O }
  return M, O
end
local function writeChunk(T, x0, z0, n, yFloor, baseY)
  local MP = chunkProfile(x0, z0)
  local RES, N, D = MP.RES or 4, n or 64, MP.SEA_DEPTH or 30
  local hfun = MP.voxelHeight or MP.height   -- 雪山：体素比山体模型表面低 4 格（藏在模型下面）
  local shellCol = MP.shellCol
  local SHELL = MP.SHELL or SHELL   -- 阿哈加尔第三版（整片沙丘都是壳）：24 格厚
  if shellCol and N > 16 and MP.hollowAt and MP.hollowAt(x0, z0) then
    -- 大块里有壳：拆成 16 × 16 列一份写（一份上下跨度小，空气体素少）
    local v = 0
    for q = 0, (N // 16) * (N // 16) - 1 do
      v += writeChunk(T, x0 + (q % (N // 16)) * 16 * RES, z0 + (q // (N // 16)) * 16 * RES, 16, yFloor, baseY)
    end
    return v
  end
  if MP.colCache then MP.colCache(true) end   -- 沙漠图：先算的高度顺手记下地貌，定材质时不用再算一遍
  local hs = hsPool[N]   -- 高度表也按列数复用（下面每一格都会重新写）
  if not hs then hs = table.create(N * N) hsPool[N] = hs end
  local ymin, ymax = 1e9, -1e9
  for i = 0, N - 1 do
    local x = x0 + (i + 0.5) * RES
    for k = 0, N - 1 do
      local h = hfun(x, z0 + (k + 0.5) * RES)
      hs[i * N + k + 1] = h
      if h < ymin then ymin = h end
      if h > ymax then ymax = h end
    end
  end
  -- 壳的下沿（只有雪山有）：lo[列] = 这一列和四邻（块外的邻列另算）里最低的往下 SHELL 格；不是壳的列 nil（照旧实心到底）
  local lo, anyShell = nil, false
  if shellCol then
    lo = table.create(N * N, false)
    -- 四邻的高：块里的查表，块外的现算（12-02：原来每列四次走一个带边界判断的小函数）
    local min = math.min
    for i = 0, N - 1 do
      local x = x0 + (i + 0.5) * RES
      local r = i * N
      for k = 0, N - 1 do
        local h = hs[r + k + 1]
        local z = z0 + (k + 0.5) * RES
        if shellCol(x, z, h) then
          local hl = (i > 0) and hs[r - N + k + 1] or hfun(x - RES, z)
          local hr = (i < N - 1) and hs[r + N + k + 1] or hfun(x + RES, z)
          local hd = (k > 0) and hs[r + k] or hfun(x, z - RES)
          local hu = (k < N - 1) and hs[r + k + 2] or hfun(x, z + RES)
          local m = min(h, hl, hr, hd, hu)
          lo[r + k + 1] = m - SHELL
          anyShell = true
          if m - SHELL < ymin then ymin = m - SHELL end
        end
      end
    end
    if anyShell then
      baseY = nil   -- 有壳：底下不补实心的底
      -- 同一份里不是壳的列（山脚和谷底交界）：至少也有 SHELL 格厚（弹坑最深 5.5 格，挖不穿）
      for q = 1, N * N do
        if not lo[q] and hs[q] - SHELL < ymin then ymin = hs[q] - SHELL end
      end
    end
  end
  -- 长在地形里的石头（没导入石头模型时）：这几列抬到石头顶，整列是石头
  local rTop, rMat = nil, nil
  if MP.rockVoxOn and MP.rockCols then
    rTop, rMat = MP.rockCols(x0, z0, N, RES)
    for q, y in pairs(rTop or {}) do
      if y > hs[q] + 1 then
        if y > ymax then ymax = y end
      else rTop[q] = nil end
    end
  end
  -- 海底只写上面 30 格（大陆坡再往下是开头铺好的海水和远海海底：深水里看不见，写全了近岸的块要多两三倍体素）
  local DW = math.min(D, 30)
  if ymax <= -DW + 0.5 then   -- 整块都比 30 格深（海水、海底已经铺了）
    if MP.colCache then MP.colCache(false) end
    return 0
  end
  local yb0 = math.floor((math.max(ymin, -DW) - RES) / RES)
  if yFloor then yb0 = math.min(yb0, math.floor(yFloor / RES)) end
  local yb1 = math.ceil((math.max(ymax, 0) + RES) / RES)
  local NY = yb1 - yb0
  if baseY and yb0 * RES > baseY then   -- 沙漠：下面没灌海水，补一块实心的底（弹坑挖不穿）
    T:FillBlock(CFrame.new(x0 + N * RES / 2, (baseY + yb0 * RES) / 2, z0 + N * RES / 2), V(N * RES, yb0 * RES - baseY, N * RES), MAT.Sand)
  end
  local M, O = voxArrays(N, NY)
  local Water, Air, Sand, Ground, Rock = MAT.Water, MAT.Air, MAT.Sand, MAT.Ground, MAT.Rock
  local Grass, Leafy = MAT.Grass, MAT.LeafyGrass
  -- 一行（同一个 i）先按列把材质、最上面那层、壳的下沿算好，再一层一层填（同一层的一行是一张表：每个体素少查两层表）——
  --   12-02 卡顿排查：没烘焙时边玩边写、插件烘焙都走这里；写出来的跟原来逐个体素一样
  local C = colPool[N]
  if not C then
    C = { top = table.create(N), under = table.create(N), jT = table.create(N), oT = table.create(N), sl = table.create(N), h = table.create(N) }
    colPool[N] = C
  end
  local cTop, cUnder, cJT, cOT, cSL, cH = C.top, C.under, C.jT, C.oT, C.sl, C.h
  local min = math.min
  for i = 0, N - 1 do
    local x = x0 + (i + 0.5) * RES
    for k = 0, N - 1 do
      local z = z0 + (k + 0.5) * RES
      local h = hs[i * N + k + 1]
      local top = Sand
      if h > 0.3 then
        local hx1 = hs[math.min(N - 1, i + 1) * N + k + 1] - hs[math.max(0, i - 1) * N + k + 1]
        local hz1 = hs[i * N + math.min(N - 1, k + 1) + 1] - hs[i * N + math.max(0, k - 1) + 1]
        top = MP.material(x, z, h, math.sqrt(hx1 * hx1 + hz1 * hz1) / (2 * RES))
        -- 草地：图上开了 Map.GRASS（海岛，用户 11-24 发截图「这种草给海岛地图加上」）照写 Grass，长 Roblox 会动的草叶——
        --   开关（Terrain.Decoration）和草长（GrassLength）脚本改不了，地点文件里的 Terrain 写好了（tools/build.luau）；
        --   别的图写成 LeafyGrass（不长草叶；用户 11-21 嫌草叶盖住履带、车轮、小人的腿，看着像半截身子在地里）
        if top == Grass and not MP.GRASS then top = Leafy end
      end
      local under = MP.underMat and MP.underMat(top) or ((h > 20) and Rock or (h > 0.3 and Ground or Sand))
      local rk = rTop and rTop[i * N + k + 1]
      if rk then h, top, under = rk, MAT[rMat[i * N + k + 1]], MAT[rMat[i * N + k + 1]] end
      -- 最上面那层：序号 jT、占有率 oT（按开服量的网格器对照表，地面画出来正好在 h；没量出来同原来的写法）
      local jT, oT = surfAt(h, calFor(top))
      local sl = lo and lo[i * N + k + 1]   -- 壳的下沿（雪山山脚）：再往下是空的
      cTop[k + 1], cUnder[k + 1], cJT[k + 1], cOT[k + 1], cSL[k + 1], cH[k + 1] = top, under, jT, oT, sl or false, h
    end
    local Mi, Oi = M[i + 1], O[i + 1]
    for j = 0, NY - 1 do
      local ja = yb0 + j
      local yb = ja * RES
      local wet = yb + RES <= 0
      local Mj, Oj = Mi[j + 1], Oi[j + 1]
      for k = 1, N do
        local jT = cJT[k]
        if ja < jT then
          local sl = cSL[k]
          if sl and yb + RES <= sl then
            Mj[k], Oj[k] = Air, 0
          else
            Mj[k], Oj[k] = (yb + RES > cH[k] - 5) and cTop[k] or cUnder[k], 1
          end
        elseif ja == jT and cOT[k] > 0 then
          Mj[k], Oj[k] = cTop[k], min(cOT[k], 1)
        elseif wet then
          Mj[k], Oj[k] = Water, 1
        else
          Mj[k], Oj[k] = Air, 0
        end
      end
    end
  end
  if MP.colCache then MP.colCache(false) end
  local region = Region3.new(V(x0, yb0 * RES, z0), V(x0 + N * RES, yb1 * RES, z0 + N * RES))
  T:WriteVoxels(region, RES, M, O)
  return N * N * NY
end

-- 沙漠地图（沙海 MapSands：没有海）：按 2048 格一大块、里面 8 × 8 个 256 格小块看；平地小块按矩形合并成尽量大的一次 FillBlock，
--   有起伏的小块逐列写体素。
-- 开服前只写两边主基地一带（Map.CORES，出生只在自己基地），写完就让人出生；其余全在后台一小份一小份写（每帧 4 毫秒左右），顺序：
--   ① 插队：真人、机器人、车、飞机身边（±6 个小块，约 1500 格）还没写的，先写；② 据点一带（Map.HOTS）写全；
--   ③ 全图的平地（起伏块先垫一层薄底，不是窟窿）；④ 剩下的起伏块，离据点近的先。
-- 用户 11-24 晚：「目前游戏的优化没有效果 沙海地图还是加载不出来」——卡在「正在生成地图……%」：原来开服前要把全图平地都铺完
--   （3 万多次 FillBlock、16 亿个体素，进度条涨 1% 要铺一千多次），Roblox 里地形引擎铺这些远比算高度慢；现在开服前只剩基地一带几百次
-- 地底只填到这里（原来 −40：整张图平地填 13 层体素——用户 11-24「沙海加载时间太长」；弹坑最深 5.5 格（Config.Battle.crater.maxDepth），16 格厚的地壳够了）
local DESERT_BASE = -4
local BG_BUDGET = 0.004   -- 开服以后后台铺地形：每帧最多花几秒（见下面 terrainDesert 的后台那段）
-- 后台写地形的「这一轮」（World.bake 换一个编号，正在跑的那一轮在下一次让帧时停下）：烘焙前先停掉开服时起的后台——
--   不然它照自己的进度（它不知道烘焙写过哪些块）往烘好的山上垫底（模拟器 terrainbake ①：烘焙时后台还在跑，垫了 3002 块）
World.bgGen, World.bgRunning = 0, false
local BG_STOP = "__terrain_bg_stop__"
local function terrainDesert(T, onProgress, G, bake)
  local SR, TILE, CH = Map.SEA_R, 2048, 256
  local NT = math.floor(2 * SR / TILE)   -- 一边几个大块
  local PH = (Map.PLAIN or 12) - 8       -- 垫底那层的顶
  local PLAY = Map.PLAY or SR
  local diag = { fills = 0, vox = 0, fillT = 0, chunks = 0, chunkT = 0, bgMax = 0, bgFills = 0, bgPieces = 0 }
  local t0 = os.clock()
  local budget = 0.03   -- 让一帧：开服前 30 毫秒一让，后台 4 毫秒一让（开打以后服务器不卡）
  local function pace(b)
    if os.clock() - t0 > (b or budget) then task.wait() t0 = os.clock() end
  end
  -- 后台（开打以后）：一次只铺一小份、每份之后看一眼——用户 11-25「把抽搐bug弄完」：11-22 那条「加载地图的时候坦克飞机抽搐」又回来了，
  --   这回是后台写地形：平地按矩形合并成一次 FillBlock，最大一次 2048 × 2048 × 16 格（一百万体素），Roblox 铺这么一块要几十上百毫秒，
  --   「每帧 8 毫秒」拦不住单次调用——服务器停一下，车、飞机、人的同步跟着一顿；插队扫描每半秒把所有人身边 ±6 块的地貌一口气算完也是。
  --   现在后台的平地切成 bgSide 见方一块块铺（量着每次的耗时自己调：超过 6 毫秒减半、不到 1.5 毫秒加倍，64～512 格），起伏块 16 × 16 列一份，
  --   扫描算地貌也分着算；每份之后超了 4 毫秒就让一帧。测试台的 os.clock 是模拟时钟（同一步里不走），再按份数让（8 份一让）
  local bg, bgSide, since = false, 256, 0
  local myGen = nil   -- 后台这一轮的编号（World.bgGen 变了就停：见上面 BG_STOP）
  local function alive()
    if myGen and World.bgGen ~= myGen then error(BG_STOP, 0) end
  end
  -- 后台一帧写几份（bgK）：照服务器这一帧实际多长自己调。12-01 夜用户截图（没烘焙，Studio 里服务器 159 毫秒 / 帧、最慢 318，客户端 13 帧）：
  --   那天把「8 份一让」改成了 24 份——脚本这边一份只要零点几毫秒，可是每写一份引擎都要重建那一片地形的网格、碰撞、再发给客户端，
  --   这些不在脚本的计时里；一帧写 24 份，引擎一帧要花一百多毫秒收拾。现在量「让出去到下一帧回来」这一整帧多长：
  --   超过 40 毫秒就少写（× 0.6），不到 22 毫秒慢慢加（+ 1），1～24 份。真人身边还有没写的（开着车等地面）不少于 3 份；
  --   场上没有活人（都在机库 / 菜单）不少于 8 份；有人盖着加载画面等试驾的那一片：照旧 24 份（卡一点没关系，快写完要紧）
  local bgK, bgMinK, bgRush = 6, 1, false
  -- 客户端每帧多长（12-02：Studio 里服务器和客户端并行跑——12-01 截图服务器 159 毫秒一帧、客户端 13 帧，两边不同步；
  --   客户端收到写好的地形还要建网格、碰撞，这份开销服务器量不到）：只在 Studio 里、后台写着的时候，客户端每秒报一次（Client/Perf.lua，
  --   操作 cliMs）；最近 3 秒里最慢的那个客户端一帧超过 40 毫秒（不到 25 帧）也照「这一帧太长」少写，不过每帧至少还写 4 份
  --   （真服务器上不看：一个卡的手机不该拖慢全服写地形）
  local studio = false
  pcall(function() studio = game:GetService("RunService"):IsStudio() end)
  local function cliSlow()
    if not studio or not G or not G.P then return nil end
    local worst, t = nil, os.clock()
    for _, Q in pairs(G.P) do
      local ms = Q.cliMs
      if type(ms) == "number" and t - (Q.cliMsT or -1e9) < 3 and (not worst or ms > worst) then worst = ms end
    end
    return worst
  end
  if G and G.ACT and not G.ACT.cliMs then
    G.ACT.cliMs = function(P, ms)
      if type(ms) ~= "number" or ms ~= ms then return end
      P.cliMs, P.cliMsT = math.clamp(ms, 0, 2000), os.clock()
    end
  end
  local function step(w)
    since += (w or 1)   -- w：这一下算几份（reliefBg 一组 4 份）
    -- 烘焙（Studio 编辑模式、没人在玩）：按 0.1 秒的预算让，不按份数（8 份一让的话一帧只写半块起伏地形，烘得慢一倍）
    if os.clock() - t0 > budget or since >= (bake and 64 or (bgRush and 24 or math.max(bgK, bgMinK))) then
      local w0 = os.clock()
      task.wait()
      if not bake then
        local fr = os.clock() - w0
        local cms = cliSlow()
        if fr > 0.040 then bgK = math.max(1, math.floor(bgK * 0.6))
        elseif cms and cms > 40 then bgK = math.max(math.min(bgK, 4), math.floor(bgK * 0.6))   -- 客户端卡（见上面 cliSlow）：少写，不低于 4 份（本来就不到 4 份的不动）
        elseif fr < 0.022 and not (cms and cms > 30) then bgK = math.min(24, bgK + 1) end
        diag.bgK, diag.bgFrame, diag.cliMs = bgK, fr, cms
        if G then G.terrainBgK = bgK end
      end
      t0 = os.clock()
      since = 0
      alive()
    end
  end
  -- Roblox 论坛（2025-02，Roblox 员工）：Terrain 的 SmoothVoxelsUpgraded 是没做完的功能，开着时 FillBlock 慢几千到几万倍，要关着——读得到就查一下
  do
    local okS, sv = pcall(function() return T.SmoothVoxelsUpgraded end)
    if okS and sv == true then
      warn("[地形] Workspace → Terrain 的 SmoothVoxelsUpgraded 开着：写地形会慢几千倍（地图生成卡住）。在 Studio 里选中 Terrain，属性里取消勾选再保存")
      -- 12-02：只在输出窗口说一声看不到——屏幕上方那条地形提示也写出来（Client/Perf.lua）
      pcall(function() workspace:SetAttribute("TerrainSVU", true) end)
    end
  end
  local function fill(x0, z0, w, d, y, mat, ybOver)
    -- 平的海（chunkKind 给 Water 的块；11-29 以前雪山冰岛岛外那一圈海用）：先铺一层玄武岩海底，上面灌 SEA_FLOOR 格海水
    if mat == MAT.Water and not ybOver then
      local SF = Map.SEA_FLOOR or 26
      fill(x0, z0, w, d, y - SF, MAT.Basalt, y - SF - 4)
      fill(x0, z0, w, d, y, MAT.Water, y - SF)
      return
    end
    -- 作战区里地壳 16 格厚（弹坑挖不穿）；作战区外面那一圈只是远景，8 格（PLAY 正好落在 2048 的格线上，一个大块不会跨两边）
    local inner = math.abs(x0 + w / 2) < PLAY and math.abs(z0 + d / 2) < PLAY
    local yb = ybOver or math.max(math.min(DESERT_BASE, y - 8), y - (inner and 16 or 8))
    while yb < y do   -- 一次 FillBlock 别超过四百万体素：按 60 格一层（2048 × 2048 × 60 格 ≈ 390 万）
      local h = math.min(60, y - yb)
      if not bg then
        local c0 = os.clock()
        T:FillBlock(CF(x0 + w / 2, yb + h / 2, z0 + d / 2), V(w, h, d), mat)
        diag.fills += 1
        diag.vox += (w / 4) * (h / 4) * (d / 4)
        diag.fillT += os.clock() - c0
        pace()
      else   -- 后台：切成 bgSide 见方一块块铺
        local xs = 0
        while xs < w do
          local ww = math.min(bgSide, w - xs)
          local zs = 0
          while zs < d do
            local dd = math.min(bgSide, d - zs)
            local c0 = os.clock()
            T:FillBlock(CF(x0 + xs + ww / 2, yb + h / 2, z0 + zs + dd / 2), V(ww, h, dd), mat)
            local dt = os.clock() - c0
            diag.fills += 1
            diag.bgFills += 1
            diag.vox += (ww / 4) * (h / 4) * (dd / 4)
            diag.fillT += dt
            if dt > diag.bgMax then diag.bgMax = dt end
            if dt > 0.006 and bgSide > 64 then bgSide //= 2 elseif dt < 0.0015 and bgSide < 512 then bgSide *= 2 end
            diag.side = bgSide
            zs += dd
            step()
          end
          xs += ww
        end
      end
      yb += h
    end
  end
  local function relief(x0, z0, n)
    local c0 = os.clock()
    local v = writeChunk(T, x0, z0, n, nil, DESERT_BASE)
    diag.chunks += 1
    diag.chunkT += os.clock() - c0
    return v
  end
  -- 后台的一个起伏小块（256 格见方）：分 16 份写（64 格见方、16 × 16 列），每份之后看一眼
  local curK = nil   -- 后台正在写的那块（分 16 份写、中间让帧：写完之前不算写全，G.terrainAreaLeft）
  local function reliefBg(x0, z0)
    curK = x0 * 1048576 + z0
    -- 12-02（用户「目前非常非常卡」）：按 128 格一组写——Roblox 地形内部一块是 32 体素（128 格）见方，
    --   原来一份（64 格）一让，同一块分在四帧里写，引擎就重建四遍网格、碰撞，往客户端发四遍；现在同一块的四份在同一帧里写完再让
    --   （脚本这边的活一样多；一帧写几份照旧按 bgK 量着调）
    for qd = 0, 3 do
      local bx, bz = x0 + (qd % 2) * 128, z0 + (qd // 2) * 128
      for q = 0, 3 do
        relief(bx + (q % 2) * 64, bz + (q // 2) * 64, 16)
        diag.bgPieces += 1
      end
      step(4)
    end
    curK = nil
  end
  local function tileOf(x, z) return math.floor((x + SR) / TILE), math.floor((z + SR) / TILE) end
  local function ckey(x0, z0) return x0 * 1048576 + z0 end
  -- 到一组圈（核心区 / 据点）圈边多远
  local function distTo(list, x, z)
    local best = math.huge
    for _, C in ipairs(list) do best = math.min(best, math.sqrt((x - C.x) ^ 2 + (z - C.z) ^ 2) - C.r) end
    return best
  end
  local cores = Map.CORES or { Map.CORE or { x = 0, z = 0, r = 12000 } }
  local hots = Map.HOTS or cores

  -- 一个大块的平地：8 × 8 小块分类，同一级、同材质的平地小块贪心合并成矩形一次 FillBlock；起伏小块（没写过的）先垫一层薄底、交出去
  local tileDone, reliefDone, kindOf = {}, {}, {}
  -- "none"：这块不写体素（阿哈加尔：体素只写坦克战场那一块，外面是客户端的地形网格 Client/HoggarFar.lua）——不铺、不垫底、不排进后台
  local NONE = { none = true }
  local function kindAt(x0, z0)   -- Map.chunkKind 要在块里打 81 个点：算过的记下来（插队扫描每半秒要看几百块）
    local k = ckey(x0, z0)
    local v = kindOf[k]
    if v == nil then
      local kind, L, M = Map.chunkKind(x0, z0)
      v = (kind == "flat") and { L, M } or ((kind == "none") and NONE or false)
      kindOf[k] = v
    end
    return v
  end
  -- 起伏小块写全之前垫的那层薄底（后台写到它之前这里不是个窟窿：车、人不会掉下去，天上看不到洞）：原来一律在平地往下 8 格铺沙——
  --   雪山图的「沙」染成了黑沙滩的深灰，没写到的一块块成了深灰的大坑，车、树、靶车悬在半空（用户 11-28 晚截图「雪山图这一块一直加载不」）。
  --   图上开了 Map.UNDERLAY_FOLLOW（雪山）：按这一块 3 × 3 个点里最低的地面往下 3 格铺、用这一块中间的地面材质（雪），
  --   后台写全之前看着是一块略低一点的雪地，写的时候整块盖掉
  local underTop = {}   -- [ckey] = 垫底那层的顶：这块起伏写全之前看得见的地面（G.terrainSeenH）
  local function underlay(x0, z0)
    alive()
    local yTop, mat = PH, MAT.Sand
    if Map.UNDERLAY_FOLLOW then
      local hf = Map.voxelHeight or Map.height
      local lo = math.huge
      for i = 0, 2 do
        for k = 0, 2 do
          local h = hf(x0 + 16 + i * 112, z0 + 16 + k * 112)
          if h < lo then lo = h end
        end
      end
      if lo > 2 and lo < 1e6 then
        yTop = math.floor((lo - 3) / 4) * 4
        mat = Map.material(x0 + CH / 2, z0 + CH / 2, lo, 0)
        if mat == MAT.Water or mat == MAT.Air then mat = Map.UNDER_MAT or MAT.Sand end
      end
    end
    T:FillBlock(CF(x0 + CH / 2, yTop - 2, z0 + CH / 2), V(CH, 4, CH), mat)
    underTop[ckey(x0, z0)] = yTop
  end
  -- 看得见的地面（用户 11-28 夜「目前飞机开一会就自动爆炸显示被ground击杀」）：后台还没写全的起伏块，真的山还没出来——只垫了底的
  --   看得见的是垫的那层顶；整个大块还没铺的什么都没有（按海面算）；写全了的、平地照 Map.height（返回 nil）。
  --   原来飞机按地图的高度函数判撞地，飞进没写到的山里（看着是一片低低的雪地、或者什么都没有）就炸了、显示被 ground 击杀。
  --   Air.lua 判撞地按这个（客户端 Fly.lua 地形还在写时也先打一条射线看那里真有没有地形）；烘焙过的地形开服就全了，不走这里
  if G then
    G.terrainSeenH = function(x, z)
      local x0, z0 = math.floor(x / CH) * CH, math.floor(z / CH) * CH
      local k = ckey(x0, z0)
      if reliefDone[k] then return nil end
      local ix, iz = tileOf(x0 + 1, z0 + 1)
      if ix < 0 or iz < 0 or ix >= NT or iz >= NT then return nil end   -- 地形外面（远处的平地、山）：照旧
      if not tileDone[ix * 4096 + iz] then return -2 end
      if kindOf[k] then return nil end   -- 平地：铺大块的时候就铺好了
      return underTop[k] or -2
    end
  end
  -- 试驾出车前先把那一片写出来（用户 11-28 夜「然后我能不能提前把训练场的地图加载好再进入啊」「因为我在图内 你不给我加载好 看起来太别扭了」）：
  --   Tech.lua 出车前把要看的几片（出生点一带、往靶车那一线 / 跑道、空中靶区）交给 G.terrainWant——后台马上扫一次、排在最前面
  --   （按离出生点多远排，同真人身边那一套），这期间每帧多给一点；G.terrainAreaLeft 说这几片还剩几块没写，写完了才把人放进去
  local forced, forceScan = {}, false   -- forced[token] = { pts = { { p = 位置, rad = 半径（块） }, ... }, ref = 按离哪儿多远排, till = 截止（os.clock） }
  local function areaChunks(pts, f)
    for _, w in ipairs(pts) do
      local cx0, cz0 = math.floor(w.p.X / CH), math.floor(w.p.Z / CH)
      local rad = w.rad or 6
      local r2 = (rad + 0.5) ^ 2
      for dx = -rad, rad do
        for dz = -rad, rad do
          if dx * dx + dz * dz <= r2 then   -- 一圈，不是方的（方的四个角多三成）
            local x0, z0 = (cx0 + dx) * CH, (cz0 + dz) * CH
            if math.abs(x0 + CH / 2) < SR and math.abs(z0 + CH / 2) < SR then f(x0, z0) end
          end
        end
      end
    end
  end
  if G then
    G.terrainAreaLeft = function(pts)
      local left, all, got = 0, 0, {}
      areaChunks(pts, function(x0, z0)
        local k = ckey(x0, z0)
        if got[k] then return end
        got[k] = true
        all += 1
        if reliefDone[k] then
          if k == curK then left += 1 end   -- 正写着（分 16 份写，中间让帧）
          return
        end
        local ix, iz = tileOf(x0 + 1, z0 + 1)
        if not tileDone[ix * 4096 + iz] then left += 1 return end
        if kindOf[k] then return end   -- 平地：铺大块时就铺好了
        left += 1   -- 起伏块：只垫了底
      end)
      return left, all
    end
    local nTok = 0
    G.terrainWant = function(pts, ref, secs)
      nTok += 1
      forced[nTok] = { pts = pts, ref = ref or (pts[1] and pts[1].p), till = os.clock() + (secs or 30) }
      forceScan = true
      return nTok
    end
    G.terrainUnwant = function(tok) if tok then forced[tok] = nil end end
  end
  local function tileFlat(ix, iz, onRelief)
    local tk = ix * 4096 + iz
    if tileDone[tk] then return false end
    tileDone[tk] = true
    local tx, tz = -SR + ix * TILE, -SR + iz * TILE
    local K = table.create(64)
    for i = 0, 7 do
      for k = 0, 7 do
        K[i * 8 + k + 1] = kindAt(tx + i * CH, tz + k * CH)
        if bg and k % 2 == 1 then step() end   -- 后台：一块要打 81 个点，64 块一口气算完要几十毫秒（服务器顿一下）
      end
    end
    local used = {}
    local function same(i, k, e)
      local f = K[i * 8 + k + 1]
      return f and f ~= NONE and not used[i * 8 + k] and f[1] == e[1] and f[2] == e[2]
    end
    for k = 0, 7 do
      for i = 0, 7 do
        local e = K[i * 8 + k + 1]
        if e == NONE then
          used[i * 8 + k] = true
        elseif e and not used[i * 8 + k] then
          local i1 = i
          while i1 < 7 and same(i1 + 1, k, e) do i1 += 1 end
          local k1, grow = k, true
          while grow and k1 < 7 do
            for ii = i, i1 do
              if not same(ii, k1 + 1, e) then grow = false break end
            end
            if grow then k1 += 1 end
          end
          for ii = i, i1 do for kk = k, k1 do used[ii * 8 + kk] = true end end
          fill(tx + i * CH, tz + k * CH, (i1 - i + 1) * CH, (k1 - k + 1) * CH, e[1], e[2])
        elseif not e then
          local x0, z0 = tx + i * CH, tz + k * CH
          -- onRelief 返回 true：这块马上就写全，不用垫；否则先垫一层薄底——后台写到它之前这里不是个窟窿（车、人不会掉下去，天上看不到洞）
          if not reliefDone[ckey(x0, z0)] and not (onRelief and onRelief(x0, z0)) and not bake then   -- 烘焙：整张图一口气写全，不用垫
            underlay(x0, z0)
            diag.fills += 1
            if bg then step() else pace() end
          end
        end
      end
    end
    return true
  end

  -- ① 开服前：两边基地一带（核心圈碰到的大块铺平地，圈里的起伏块写全）
  local coreTiles, coreSet, coreRelief = {}, {}, {}
  for _, C in ipairs(cores) do
    local a0, b0 = tileOf(C.x - C.r - CH, C.z - C.r - CH)
    local a1, b1 = tileOf(C.x + C.r + CH, C.z + C.r + CH)
    for ix = math.max(0, a0), math.min(NT - 1, a1) do
      for iz = math.max(0, b0), math.min(NT - 1, b1) do
        local tk = ix * 4096 + iz
        if not coreSet[tk] then
          coreSet[tk] = true
          table.insert(coreTiles, { ix, iz })
        end
      end
    end
  end
  local laterRelief = {}   -- 核心大块里、圈外面的起伏块：交给后台
  local nPre = #coreTiles
  local doneUnits = 0
  for _, t in ipairs(coreTiles) do
    tileFlat(t[1], t[2], function(x0, z0)
      if distTo(cores, x0 + CH / 2, z0 + CH / 2) <= CH then
        table.insert(coreRelief, { x0, z0 })
        return true
      end
      table.insert(laterRelief, { x0, z0 })
      return false
    end)
    doneUnits += 1
    if onProgress then onProgress(0.3 * doneUnits / math.max(1, nPre)) end
    pace(0.03)
  end
  table.sort(coreRelief, function(a, b) return distTo(cores, a[1], a[2]) < distTo(cores, b[1], b[2]) end)
  local total = 0
  for n, c in ipairs(coreRelief) do
    reliefDone[ckey(c[1], c[2])] = true
    total += relief(c[1], c[2])
    if onProgress then onProgress(0.3 + 0.7 * n / #coreRelief) end
    if n % 2 == 0 then task.wait() t0 = os.clock() else pace(0.03) end   -- 也按块数让：测试台里 os.clock 是模拟时钟，同一步里不走
  end
  print(string.format("[地形] 开服前写了基地一带：%d 次 FillBlock（%.2f 亿体素，共 %.1f 秒，平均每次 %.1f 毫秒）、%d 块起伏（共 %.1f 秒，平均每块 %.0f 毫秒）",
    diag.fills, diag.vox / 1e8, diag.fillT, diag.fills > 0 and diag.fillT * 1000 / diag.fills or 0, diag.chunks, diag.chunkT, diag.chunks > 0 and diag.chunkT * 1000 / diag.chunks or 0))
  if diag.fills > 20 and diag.fillT * 1000 / diag.fills > 40 then
    warn("[地形] Roblox 写地形特别慢（每次 FillBlock 平均 " .. math.floor(diag.fillT * 1000 / diag.fills) .. " 毫秒）：在 Studio 里看一下 Workspace → Terrain 的属性"
      .. "，SmoothVoxelsUpgraded 要是勾着，取消勾（Roblox 说这是没做完的功能，开着地形操作慢几千倍）")
  end
  -- 起伏块也看（12-02：沙漠图整片都是起伏块、一次 FillBlock 都没有，上面那条从来不会触发）：开服前写的起伏块平均一块超过 1.5 秒
  --   （256 格见方的一块平常几十毫秒）——多半是 SmoothVoxelsUpgraded 开着：屏幕上方那条地形提示写出来怎么改（Client/Perf.lua）
  if not bake and diag.chunks >= 4 and diag.chunkT * 1000 / diag.chunks > 1500 then
    local ms = math.floor(diag.chunkT * 1000 / diag.chunks)
    warn("[地形] Roblox 写地形特别慢（开服前的起伏块平均每块 " .. ms .. " 毫秒）：在 Studio 里看一下 Workspace → Terrain 的属性，SmoothVoxelsUpgraded 要是勾着，取消勾、保存")
    pcall(function() workspace:SetAttribute("TerrainSlowMs", ms) end)
  end
  if G then G.terrainDiag = diag end

  -- 后台：剩下的大块、起伏块
  local tilesLeft, reliefQ = {}, {}
  for ix = 0, NT - 1 do
    for iz = 0, NT - 1 do
      if not tileDone[ix * 4096 + iz] then
        local cx, cz = -SR + (ix + 0.5) * TILE, -SR + (iz + 0.5) * TILE
        table.insert(tilesLeft, { ix, iz, distTo(hots, cx, cz) })
      end
    end
  end
  table.sort(tilesLeft, function(a, b) return a[3] < b[3] end)
  local function queueRelief(x0, z0)
    if not reliefDone[ckey(x0, z0)] then table.insert(reliefQ, { x0, z0, distTo(hots, x0 + CH / 2, z0 + CH / 2) }) end
  end
  for _, c in ipairs(laterRelief) do queueRelief(c[1], c[2]) end
  if G then G.terrainRest, G.terrainTilesLeft = #tilesLeft + #reliefQ, #tilesLeft end
  local function bgLoop()
    if not bake then
      myGen = World.bgGen
      World.bgRunning = true
    end
    local Players = game:GetService("Players")
    -- 客户端看这个：地形还在后台写（Fly.lua 判撞地先看那里真有没有地形）；写完去掉
    if not bake then pcall(function() workspace:SetAttribute("TerrainBusy", true) end) end
    -- 后台每帧最多 4 毫秒（B：原来 8——用户 11-25「然后现在特别卡」「坦克一直在抽搐」：开服后十几分钟一直在铺远处的平地，
    --   Studio 里点「开始」时服务器和客户端在同一台电脑上，服务器每帧花 8 毫秒铺地形，客户端跟着掉帧）；铺得慢一点，近处的照样插队先铺
    --   D：后台的平地切成 bgSide 见方一块块铺、起伏块分 16 份写（fill / reliefBg），单次调用也不会让服务器停一下
    budget = bake and 0.1 or BG_BUDGET   -- 烘焙（Studio 编辑模式里一次写全）：每 0.1 秒让一帧，Studio 不会卡死
    bg = true
    local bgT0, bgSay = os.clock(), os.clock() + (bake and 5 or 30)
    local pctT = 0   -- 进度（workspace 属性 TerrainPct，客户端屏幕上方那一行用：Client/Perf.lua）每秒写一次
    local urgentTiles, urgentRelief = {}, {}
    local seen = {}
    -- 这一点身边 ±6 个小块：还没铺的大块、还没写的起伏块排进插队。pri 0：真人（和他开的车、试驾的靶子）——先写；
    --   pri 1：电脑开的车、机器人（开车按 Map.height 算，不用看画面）——真人身边的都写完了再写。用户 11-28 晚截图「雪山图这一块一直加载不」：
    --   原来真人和十几辆电脑车身边的块混在一起按离各自多远排，真人身边那几块要跟两千多块抢
    local function want(p, pri, rad)
      pri, rad = pri or 0, rad or 6
      local cx0, cz0 = math.floor(p.X / CH), math.floor(p.Z / CH)
      local here = ckey(cx0, cz0) * 2 + pri
      if seen[here] then return end   -- 好几个人挤在同一块：看一次就够
      seen[here] = true
      for dx = -rad, rad do
        for dz = -rad, rad do
          local x0, z0 = (cx0 + dx) * CH, (cz0 + dz) * CH
          if math.abs(x0 + CH / 2) < SR and math.abs(z0 + CH / 2) < SR then
            local ix, iz = tileOf(x0 + 1, z0 + 1)
            local sc0 = dx * dx + dz * dz + pri * 1000
            if not tileDone[ix * 4096 + iz] then
              local ut = urgentTiles[ix * 4096 + iz]
              if not ut then urgentTiles[ix * 4096 + iz] = { ix, iz, sc0 } elseif sc0 < ut[3] then ut[3] = sc0 end
            end
            local k = ckey(x0, z0)
            if kindOf[k] == nil then step() end   -- 这块的地貌还没算过（要打 81 个点）：算之前看一眼预算，扫描不再一口气算几千个点
            if not reliefDone[k] and kindAt(x0, z0) == false then
              local sc = dx * dx + dz * dz + pri * 1000
              local u = urgentRelief[k]
              if not u then urgentRelief[k] = { x0, z0, sc } elseif sc < u[3] then u[3] = sc end
            end
          end
        end
      end
    end
    -- 每帧给后台多少：真人身边还有没写的块——8 毫秒（先把他身边写出来）；一个真人都没在场上（都在机库、主菜单）——12 毫秒（趁没人在打多写点）；
    --   别的时候照旧 4 毫秒（开打以后服务器不卡）
    local function setBudget()
      if bake then return end
      local mine = false
      for _, c in pairs(urgentRelief) do if c[3] < 1000 then mine = true break end end
      local anyAlive = false
      for _, Q in pairs(G and G.P or {}) do if Q.alive then anyAlive = true break end end
      -- 有人在等试驾出车（G.terrainWant，盖着加载画面）：15 毫秒——几秒写完他要看的那一片，比慢慢写、人进去以后看着山一块块长出来强
      -- 12-02（用户「目前非常非常卡」）：一个真人都没在场上（都在机库、菜单）时 12 → 25 毫秒、至少 12 份：趁着还没进战场多写，进去以后剩得少
      budget = (next(forced) ~= nil and 0.015) or (mine and 0.008) or ((not anyAlive) and 0.025) or BG_BUDGET
      bgRush = next(forced) ~= nil
      bgMinK = (mine and 3) or ((not anyAlive) and 12) or 1
      if G then G.terrainBudget, G.terrainMinePending = budget, mine end
    end
    -- 试驾出车前要写的那几片（G.terrainWant）：按离出生点多远排（真人身边那一套：离得近的先写），不看 seen（跟真人身边的不是一回事）
    local function wantForced(F)
      local ref = F.ref
      local rx, rz = ref.X / CH - 0.5, ref.Z / CH - 0.5
      areaChunks(F.pts, function(x0, z0)
        local sc0 = (x0 / CH - rx) ^ 2 + (z0 / CH - rz) ^ 2
        local ix, iz = tileOf(x0 + 1, z0 + 1)
        if not tileDone[ix * 4096 + iz] then
          local ut = urgentTiles[ix * 4096 + iz]
          if not ut then urgentTiles[ix * 4096 + iz] = { ix, iz, sc0 } elseif sc0 < ut[3] then ut[3] = sc0 end
        end
        local k = ckey(x0, z0)
        if kindOf[k] == nil then step() end
        if not reliefDone[k] and kindAt(x0, z0) == false then
          local u = urgentRelief[k]
          if not u then urgentRelief[k] = { x0, z0, sc0 } elseif sc0 < u[3] then u[3] = sc0 end
        end
      end)
    end
    local function scan()
      table.clear(seen)
      local tNow = os.clock()
      for tok, F in pairs(forced) do
        if tNow > F.till then forced[tok] = nil else wantForced(F) end
      end
      -- 真人（和他开的车、试驾的靶子）先扫、先定预算：身边 ±6 块（一千五百格）。原来十几辆电脑车也一样 ±6 块、按实体的顺序扫——
      --   头一回扫到一块要打 81 个点定地貌，十辆车两千来块，扫完才轮到真人
      for _, pl in ipairs(Players:GetPlayers()) do
        local ch = pl.Character
        local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
        if hrp then
          -- 12-01 夜：开着飞机在高处的不插队——他脚下看到的是远处地形（零件 / 光滑网格），飞机撞地也不靠体素；
          --   原来喷气机飞到哪、哪里 ±6 块（一千五百格见方）就排到最前面写，一秒换一片，服务器一直按「真人等着」的档写、一直卡
          local p = hrp.CFrame.Position
          local Q = G and G.P and G.P[pl]
          local e = Q and Q.vehicle
          local high = false
          if e and e.air then
            local okH, h = pcall(Map.height, p.X, p.Z)
            high = okH and type(h) == "number" and p.Y > h + 400
          end
          if not high then want(p, 0) end
        end
      end
      local others = {}
      for _, e in ipairs(G and G.ents or {}) do   -- 机器人、车、飞机（飞得高的不管：底下没铺好看着是远景，不会掉下去）
        if e.alive and e.root and e.root.Parent then
          local p = e.root.CFrame.Position
          if not e.air or p.Y < (Map.PLAIN or 12) + 600 then
            -- 试驾的靶机满天飞（用户 11-28 夜：真人飞机脚下的山一直排不上——靶机不停地把新的大块排进插队）：天上的靶子排在真人后面
            if (e.driver ~= nil and e.driver.pl ~= nil) or e.testDrive == true or (e.testDummy == true and not e.air) then want(p, 0)
            else others[#others + 1] = p end
          end
        end
      end
      setBudget()
      -- 电脑开的车、机器人：身边 ±3 块（开车按 Map.height 算、不用看画面；炮弹打到它们附近的地面要有地形）
      for _, p in ipairs(others) do want(p, 1, 3) end
      setBudget()
    end
    -- 真人开的飞机正在这块里、而且比这块真的地面还低（飞进了还没写出来的山——看着是垫底的雪地，World.lua G.terrainSeenH /
    --   Air.lua 按看得见的判、不炸）：这块先不写，等它飞走（不然山一下子长出来把飞机埋在里面，照样炸。用户 11-28 夜「飞机开一会就自动爆炸」）
    local function airInside(x0, z0)
      if not G then return false end
      for _, e in ipairs(G.ents or {}) do
        if e.air and e.alive and e.driver ~= nil and e.driver.pl ~= nil and e.root and e.root.Parent then
          local p = e.root.CFrame.Position
          if p.X > x0 - 96 and p.X < x0 + CH + 96 and p.Z > z0 - 96 and p.Z < z0 + CH + 96 then
            local okH, h = pcall(Map.height, p.X, p.Z)
            if okH and type(h) == "number" and p.Y < h + 40 then return true end
          end
        end
      end
      return false
    end
    local function urgentStep()
      -- 插队的大块、起伏块一起按「离真人多近」排（原来先把插队的大块一个个铺完才轮到起伏块：靶机、电脑车身边不停冒出新的大块，
      --   真人脚下的起伏块一直排不上）
      local tBest, tk = nil, nil
      for k, t in pairs(urgentTiles) do
        if tileDone[k] then urgentTiles[k] = nil
        elseif not tBest or (t[3] or 0) < (tBest[3] or 0) then tBest, tk = t, k end
      end
      local best, bk = nil, nil
      for k, c in pairs(urgentRelief) do
        if reliefDone[k] then urgentRelief[k] = nil
        elseif (not best or c[3] < best[3]) and not airInside(c[1], c[2]) then best, bk = c, k end
      end
      if tBest and (not best or (tBest[3] or 0) <= best[3]) then
        urgentTiles[tk] = nil
        if tileFlat(tBest[1], tBest[2], queueRelief) then return true end
      end
      if best then
        urgentRelief[bk] = nil
        reliefDone[bk] = true
        reliefBg(best[1], best[2])
        return true
      end
      return false
    end
    local scanAt, ti, ri, sorted = 0, 1, 1, false
    -- 据点一带的起伏块：铺大块时排进来、一块一块写（原来在铺大块那一下里一口气写全——一个大块里几十块、一块六十多毫秒，
    --   按每帧 4 毫秒要十几秒，这期间不看真人在哪：用户 11-28 晚截图「雪山图这一块一直加载不」，真人身边那块一直排不上）
    local hotQ, hi = {}, 1
    while true do
      alive()
      if os.clock() >= scanAt or forceScan then
        forceScan = false
        scanAt = os.clock() + 0.5
        local okS, errS = pcall(scan)   -- 扫描出错（某个实体的零件刚被删之类）不能把整个后台写地形停掉
        if not okS then warn("[地形] 插队扫描出错：" .. tostring(errS)) end
      end
      if not urgentStep() then
        if hi <= #hotQ then
          local c = hotQ[hi]
          hi += 1
          local k = ckey(c[1], c[2])
          if not reliefDone[k] then
            if airInside(c[1], c[2]) then
              table.insert(hotQ, c)   -- 飞机正在这块的山里：排到后面，等它飞走
              task.wait(0.05)   -- 一次只看一眼（直升机悬停在里面时别空转、别把队排长）
              t0, since = os.clock(), 0
            else
              reliefDone[k] = true
              reliefBg(c[1], c[2])
            end
          end
        elseif ti <= #tilesLeft then
          -- ②③ 大块：据点一带的先（tilesLeft 按离据点的距离排好了）；据点圈里的起伏块跟着写全
          local t = tilesLeft[ti]
          ti += 1
          local hot = t[3] <= TILE
          local did = tileFlat(t[1], t[2], function(x0, z0)
            if hot and distTo(hots, x0 + CH / 2, z0 + CH / 2) <= 0 then
              table.insert(hotQ, { x0, z0 })   -- 先垫底，紧接着一块一块写（上面 hotQ）
              return false
            end
            queueRelief(x0, z0)
            return false
          end)
          if did then   -- 插队时已经铺过的大块：不白等一帧
            task.wait()
            t0 = os.clock()
          end
        else
          -- ④ 剩下的起伏块：离据点近的先
          if not sorted then
            sorted = true
            table.sort(reliefQ, function(a, b) return a[3] < b[3] end)
          end
          local c = reliefQ[ri]
          if not c then break end
          ri += 1
          local k = ckey(c[1], c[2])
          if not reliefDone[k] then
            if airInside(c[1], c[2]) then
              table.insert(reliefQ, c)   -- 飞机正在这块的山里：排到最后，等它飞走
              task.wait(0.05)   -- 一次只看一眼（直升机悬停在里面时别空转、别把队排长）
              t0, since = os.clock(), 0
            else
              reliefDone[k] = true
              reliefBg(c[1], c[2])
            end
          end
        end
      end
      if G then
        G.terrainRest = math.max(0, #tilesLeft - ti + 1) + math.max(0, #reliefQ - ri + 1) + math.max(0, #hotQ - hi + 1)
        G.terrainTilesLeft = math.max(0, #tilesLeft - ti + 1)   -- 还没铺的大块（只减不增；terrainRest 里的起伏块是铺大块时才排进来的）
      end
      if not bake and os.clock() >= pctT then
        pctT = os.clock() + 1
        local doneN = (ti - 1) + (ri - 1) + (hi - 1)
        local rest = (G and G.terrainRest) or 0
        pcall(function() workspace:SetAttribute("TerrainPct", math.floor(100 * doneN / math.max(1, doneN + rest))) end)
        pcall(function() workspace:SetAttribute("TerrainBgK", bgK) end)   -- 性能面板看：后台一帧写几份（客户端、服务器卡了会降）
      end
      if os.clock() >= bgSay then   -- 每 30 秒说一声还剩多少（卡不卡、是不是在铺地形，对照 Output 就知道）；烘焙时 5 秒一次、带百分比
        bgSay = os.clock() + (bake and 5 or 30)
        if bake then
          local doneN = (ti - 1) + (ri - 1) + (hi - 1)
          local all = #tilesLeft + #reliefQ + #hotQ
          print(string.format("[烘焙地形] %d%%（已经 %.0f 秒）", math.floor(100 * doneN / math.max(1, all)), os.clock() - bgT0))
          if onProgress then onProgress(doneN / math.max(1, all)) end
        else
          print(string.format("[地形] 后台还在铺远处：剩 %d 项（已经 %.0f 秒，一共 %d 次 FillBlock）", G and G.terrainRest or -1, os.clock() - bgT0, diag.fills))
        end
      end
    end
    if G then G.terrainRest = 0 end
    pcall(function() workspace:SetAttribute("TerrainBusy", nil) workspace:SetAttribute("TerrainPct", nil) workspace:SetAttribute("TerrainBgK", nil) end)
    print(string.format("[地形] 后台写完：一共 %d 次 FillBlock（%.2f 亿体素）、%d 块起伏（后台用了 %.0f 秒）；后台单次 FillBlock 最长 %.1f 毫秒，小块边长最后 %d 格",
      diag.fills, diag.vox / 1e8, diag.chunks, os.clock() - bgT0, diag.bgMax * 1000, bgSide))
  end
  if bake then
    bgLoop()
  else
    task.spawn(function()
      local okB, errB = pcall(bgLoop)
      World.bgRunning = false
      if not okB then
        pcall(function() workspace:SetAttribute("TerrainBusy", nil) workspace:SetAttribute("TerrainPct", nil) workspace:SetAttribute("TerrainBgK", nil) end)
        if errB == BG_STOP then print("[地形] 后台写地形停了（要烘焙）")
        else warn("[地形] 后台写地形出错停了：" .. tostring(errB)) end
      end
    end)
  end
  return total, #coreRelief + #reliefQ
end

-- 整个地形：海底沙、海水（分块 FillBlock），再按块写岛（每块之间让出一帧）；返回写了多少体素
-- 烘焙好的地形（World.bake，用户 11-28 夜「然后卡顿问题你给他想办法解决」）：在 Studio 编辑模式里把整张图的地形一次写全、跟地点文件一起存下来，
--   Terrain 的属性 Baked = 「图 | 地形版本」（Map.TERRAIN_VER，地形的算法一改就换版本号）。开服对得上：不再写地形——
--   原来雪山图开服前只写两边基地一带，其余四千七百多块起伏地块开服以后在后台写十几二十分钟：服务器一直占着、客户端一直在重建地形网格，
--   没写到的地方是一块块垫底的平地（截图「雪山图这一块一直加载不 这个图非常卡顿」）。对不上（烘的是别的图、旧版本）：清掉，照旧开服现写
local function bakeKey() return tostring(Map.id) .. "|" .. tostring(Map.TERRAIN_VER) end
-- 核对地点文件里的地形是不是这张图的（Map.BAKE_CHECK 的图才查）。雾冠河谷（12-21）的地形不是在 Studio 里烘的，是离线照格式写进
--   地点文件的（tools/mistfall/smoothgrid.py：格式是对着 codex 的文件量出来的，引擎认不认没法离线验证）——
--   在据点、两边基地、几个路口各打一条竖直的射线，落点的高和地形函数对得上（差不到 6 格）的要有七成。
--   ray(x, z)：这一点地形顶的高（打不到返回 nil）；不给就真打射线（测试给假的）。返回 对上几处、查了几处
function World.bakeCheck(ray)
  local T = workspace.Terrain
  if not ray then
    local rp = RaycastParams.new()
    rp.FilterType = Enum.RaycastFilterType.Include
    rp.FilterDescendantsInstances = { T }
    rp.IgnoreWater = true
    local top = (Map.MAXH or 600) + 80
    ray = function(x, z)
      local r = workspace:Raycast(V(x, top, z), V(0, -(top + 200), 0), rp)
      return r and r.Position.Y or nil
    end
  end
  local pts = {}
  for _, p in ipairs(Map.POINTS or {}) do pts[#pts + 1] = { p.x, p.z } end
  for _, side in ipairs({ "atk", "def" }) do
    local B = Map.BASES and Map.BASES[side]
    if B then pts[#pts + 1] = { B.x, B.z } end
  end
  for i, r in ipairs(Map.ROADS or {}) do
    if i > 6 then break end
    local k = math.max(1, math.floor(#r.x / 2))
    pts[#pts + 1] = { r.x[k], r.z[k] }
  end
  local hit = 0
  for _, p in ipairs(pts) do
    local okR, y = pcall(ray, p[1], p[2])
    if okR and type(y) == "number" and math.abs(y - (Map.voxelHeight or Map.height)(p[1], p[2])) < 6 then hit += 1 end
  end
  return hit, #pts
end
-- 导入过石头模型没有：Imports.lua 开服时把 Imported.Rocks 这些文件夹先都建好（空的），要看里头有没有东西
function World.rocksImported()
  local imp = RS:FindFirstChild("Imported")
  local r = imp and imp:FindFirstChild("Rocks")
  return r ~= nil and #r:GetChildren() > 0
end
function World.terrain(onProgress, G, bake)
  if Map.rockCols then   -- 没导入石头模型：石头写进地形（MapHoggar.lua、HoggarBuild.lua）
    Map.rockVoxOn = not World.rocksImported() and not Map.rockBaked   -- rockBaked：现场烤了扫描模型的（World.probeArt）
  end
  local T = workspace.Terrain
  local baked = nil
  pcall(function() baked = T:GetAttribute("Baked") end)
  local wrong = nil   -- 版本对得上、核对却没过：照对不上办（清掉现写）
  if not bake and Map.TERRAIN_VER and baked == bakeKey() and Map.BAKE_CHECK then
    local hit, n = World.bakeCheck()
    if n > 0 and hit < math.ceil(n * 0.7) then
      wrong = string.format("核对了 %d 处、只对上 %d 处", n, hit)
    else
      print(string.format("[地形] 地点文件里的地形核对过了（%d 处里对上 %d 处）", n, hit))
      -- 离线写的地形没有经过下面「现写」那一段：水、各种材质的颜色在这里设
      pcall(function()
        T.WaterColor = Map.WATER_COLOR or T.WaterColor
        local WQ = Map.WATER or {}
        T.WaterTransparency, T.WaterReflectance = WQ.tr or T.WaterTransparency, WQ.refl or T.WaterReflectance
        T.WaterWaveSize, T.WaterWaveSpeed = WQ.wave or T.WaterWaveSize, WQ.speed or T.WaterWaveSpeed
      end)
      for m, c in pairs(Map.COLORS or {}) do pcall(function() T:SetMaterialColor(MAT[m], c) end) end
    end
  end
  if not bake and Map.TERRAIN_VER and baked == bakeKey() and not wrong then
    print("[地形] 地点文件里已经烘焙好了这张图的地形（" .. baked .. "）：开服不再写")
    if G then G.terrainRest, G.terrainTilesLeft, G.terrainBaked = 0, 0, true end
    pcall(function() workspace:SetAttribute("TerrainBusy", nil) end)
    if onProgress then onProgress(1) end
    return 0, 0
  end
  if baked ~= nil or bake then
    if wrong then
      warn("[地形] 地点文件里记着烘焙好了（" .. tostring(baked) .. "），可是地形和这张图对不上（" .. wrong .. "）：清掉，开服现写")
    elseif baked ~= nil and not bake then
      warn("[地形] 地点文件里烘焙的地形是「" .. tostring(baked) .. "」，跟这一局的图（" .. bakeKey() .. "）对不上：清掉，开服现写（卡十几分钟）。"
        .. "要重新烘焙：停止游戏，在 Studio 的命令栏里跑 require(game.ServerScriptService.Main.TerrainBake)() ，跑完存档")
    end
    T:Clear()
    pcall(function() T:SetAttribute("Baked", nil) end)
  end
  pcall(function()
    T.WaterColor = Map.WATER_COLOR or RGB(30, 112, 136)   -- 雪山：冷水的深灰蓝
    local WQ = Map.WATER or {}   -- 赤桥雪谷（12-19）：河水照 codex 调的那一套（清一点、浪小）
    T.WaterTransparency = WQ.tr or 0.5
    T.WaterReflectance = WQ.refl or 0.5
    T.WaterWaveSize = WQ.wave or 0.15
    T.WaterWaveSpeed = WQ.speed or 8
    -- 地形草叶：Roblox 不许脚本改 GrassLength、Decoration（文档写着 Not Scriptable，一改就报错，被 pcall 吞了；以前调过的 0.55 / 0.45 / 0.28 / 0.22、
    --   关 Decoration 都没生效）。用户 11-21 嫌草叶盖住车：writeChunk 改写 LeafyGrass（不长草叶）；用户 11-24 又要回来（发了截图）：
    --   海岛图（Map.GRASS）照写 Grass，开关、草长写在地点文件的 Terrain 上（tools/build.luau：Decoration 开、GrassLength 1）
  end)
  for m, c in pairs(Map.COLORS or TERRAIN_COLORS) do pcall(function() T:SetMaterialColor(MAT[m], c) end) end
  -- 先量网格器（见上面 calibrate）：量出来的对照表写地图时用
  do
    local calMats = Map.GRASS and { MAT.Grass, MAT.LeafyGrass, MAT.Sand } or { MAT.LeafyGrass, MAT.Sand }   -- 长草叶的图草地写 Grass：也量它
    local okC, res = calibrate(T, calMats)
    if okC then
      CAL = res
      local parts = {}
      for _, name in ipairs({ "Grass", "LeafyGrass", "Sand" }) do
        local t = res[name]
        if t then
          local bits = {}
          for a = 1, #t.o do table.insert(bits, string.format("%g:%.2f", t.o[a], t.s[a])) end
          table.insert(parts, name .. "=" .. table.concat(bits, ","))
        end
      end
      local str = table.concat(parts, ";")
      pcall(function() T:SetAttribute("SurfCal", str) end)
      print("[地形] 网格器校准：占有率 → 地面在体素里几成高（" .. str .. "）")
    else
      CAL = {}
      pcall(function() T:SetAttribute("SurfCal", "fail:" .. tostring(res)) end)
      warn("[地形] 网格器校准没做成（" .. tostring(res) .. "）：照原来的写法")
    end
  end
  -- 现在只剩雪山（Map.chunkKind：平地按块 FillBlock、起伏的块逐列写）；岛图那条路（海底沙、海水、逐块写岛）11-29 删了
  if not Map.chunkKind then error("这张图没有 Map.chunkKind：写不了地形（" .. tostring(Map.id) .. "）") end
  return terrainDesert(T, onProgress, G, bake)
end

-- 烘焙地形（Studio 编辑模式的命令栏：require(game.ServerScriptService.Main.TerrainBake)() ，见 TerrainBake.lua）：清掉 Terrain，
--   整张图一口气写全（同开服前 + 后台那一套，不垫底、不看人，每 0.1 秒让一帧），写完记下 Baked = 「图 | 地形版本」；存档以后开服就不再写
function World.bake(mapId, onProgress)
  mapId = mapId or "hoggar"
  if Map.id ~= mapId and not Map.use(mapId) then error("没有这张图：" .. tostring(mapId)) end
  if not Map.TERRAIN_VER then error("这张图（" .. tostring(mapId) .. "）没有地形版本号 Map.TERRAIN_VER：不能烘焙") end
  -- 开服时起的后台写地形还在跑（这个服务器开着）：先停下来再烘（见上面 World.bgGen）
  World.bgGen += 1
  local tw = os.clock()
  while World.bgRunning and os.clock() - tw < 10 do task.wait(0.05) end
  local t0 = os.clock()
  local n, chunks = World.terrain(onProgress, nil, true)
  workspace.Terrain:SetAttribute("Baked", bakeKey())
  return n, chunks, os.clock() - t0
end
World.bakeKey = bakeKey   -- 测试用

World.writeChunk = function(T, x0, z0, n, yFloor)   -- 填坑（Battle.lua、Nuke.lua）：按当前地图的写法
  return writeChunk(T, x0, z0, n, yFloor)
end

---------------------------------------------------------------- 小建筑

local function sandbags(f, c, r, a0, a1, h)   -- 一圈 / 一段沙袋墙（圆心 c、半径 r、从角 a0 到 a1）
  local n = math.max(2, math.floor((a1 - a0) * r / 5))
  for i = 0, n - 1 do
    local a = a0 + (a1 - a0) * (i + 0.5) / n
    local p = c + V(math.cos(a) * r, 0, math.sin(a) * r)
    local y = Map.ground(p.X, p.Z)
    part(f, V(5.2, h or 3, 2.2), CF(p.X, y + (h or 3) / 2 - 0.2, p.Z) * CFrame.Angles(0, -a + math.pi / 2, 0), C.sandbag, MAT.Fabric, nil, true)
  end
end
World.sandbags = sandbags



---------------------------------------------------------------- 建筑（用户：继续把游戏内地图的建筑的建模优化）
-- 导入了 models/bld/buildings.glb（网页版地图用的写实模型，带贴图）：摆原模型，外加看不见的碰撞盒挡人、挡子弹、挡车（G.spotClear 也靠它判断）；
--   没导入：零件拼一座（坡屋顶带檐口和山墙、窗框窗台、门廊、烟囱；平顶楼的楼层线、女儿墙、屋顶设备；铁皮营房、拱顶机库、八角玻璃塔台……）
--   尺寸都照 BuildingMeta（导没导入占地一样，出生点、停车位、掩体的判断都一样）
local BM, TURN = nil, CFrame.new()
pcall(function() BM = require(RS:WaitForChild("BuildingMeta", 5)) end)
-- 雪山的写实房子（SnowMeta，models/bld/snow.glb；用户 11-26 晚「多搞点房屋 你自己去sketchfeb找 再加点坏掉的屋子」）：同上并进来
pcall(function()
  local sm = RS:FindFirstChild("SnowMeta") and require(RS.SnowMeta)
  if type(sm) == "table" then
    BM = BM or {}
    for k, v in pairs(sm) do if BM[k] == nil then BM[k] = v end end
  end
end)
-- 雪山的车辆残骸（WreckMeta，models/bld/wrecks.glb；用户 11-28「废弃的各种车等等让这个地图丰富起来」）：轿车、卡车、客车、拖拉机、
--   铁路车皮、机车、飞机残骸 wk_*，同上并进来（MapSnow 的 Map.CIV 照它摆，SnowBuild.lua 盖）
pcall(function()
  local wm = RS:FindFirstChild("WreckMeta") and require(RS.WreckMeta)
  if type(wm) == "table" then
    BM = BM or {}
    for k, v in pairs(wm) do if BM[k] == nil then BM[k] = v end end
  end
end)
-- 雪山中间的合掌村（VillageMeta，models/bld/village.glb；用户 11-27：村子照白川乡合掌村复刻）：合掌造 gs_*、神社鸟居灯笼钟楼 jp_*，同上并进来
pcall(function()
  local vm = RS:FindFirstChild("VillageMeta") and require(RS.VillageMeta)
  if type(vm) == "table" then
    BM = BM or {}
    for k, v in pairs(vm) do if BM[k] == nil then BM[k] = v end end
  end
end)
-- 阿哈加尔的沙漠村落（DesertMeta，models/bld/desert.glb；12-01 用户「交战区的各种你从sketchfeb找模型换上吧」）：
--   泥砖 / 水泥民房 ds_h* ds_c*、抹灰平房、石楼、塌了的泥砖房、清真寺、残破的宣礼塔、图阿雷格帐篷，同上并进来（HoggarBuild.lua 按占地挑、缩放）
pcall(function()
  local dm = RS:FindFirstChild("DesertMeta") and require(RS.DesertMeta)
  if type(dm) == "table" then
    BM = BM or {}
    for k, v in pairs(dm) do if BM[k] == nil then BM[k] = v end end
  end
end)
pcall(function() TURN = require(RS:WaitForChild("ImportTurn", 5)).TURN end)
World.BM = BM

local function importedBld(key)
  local imp = RS:FindFirstChild("Imported")
  local b = imp and imp:FindFirstChild("Bld")
  return b and b:FindFirstChild(key)
end
World.importedBld = importedBld

-- 占地四角、中心里最低的地面（坡上的房子不悬空：上坡那边埋进去一点）
local function footY(x, z, w, d, rot)
  local c, s = math.cos(rot or 0), math.sin(rot or 0)
  local y = Map.ground(x, z)
  for _, o in ipairs({ { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 }, { 0, -1 }, { 0, 1 }, { -1, 0 }, { 1, 0 } }) do
    local lx, lz = o[1] * w / 2, o[2] * d / 2
    y = math.min(y, Map.ground(x + lx * c + lz * s, z - lx * s + lz * c))
  end
  return y
end
World.footY = footY

-- 占地全在陆上（四角、四边中点都不是海）：港口镇、机场摆房子前先看一眼

-- 零件拼的建筑用的小工具：deco 装饰（不挡人、不挡射线）、slab 实心
local function deco(m, size, cf, col, mat, shape) return part(m, size, cf, col, mat, shape) end
local function slab(m, size, cf, col, mat, shape) return part(m, size, cf, col, mat, shape, true) end
-- 窗：白窗框 + 深色玻璃 + 窗台（贴在墙面上：face 是墙面的 CFrame，Z 朝外）
local GLASS_D, FRAME_W = RGB(44, 58, 70), RGB(222, 222, 214)
local function window(m, face, x, y, ww, wh, frameCol)
  deco(m, V(ww + 0.5, wh + 0.5, 0.2), face * CF(x, y, 0.1), frameCol or FRAME_W, MAT.SmoothPlastic)
  local g = deco(m, V(ww, wh, 0.3), face * CF(x, y, 0.18), GLASS_D, MAT.Glass)
  g.Reflectance = 0.15
  deco(m, V(ww + 1.0, 0.3, 0.7), face * CF(x, y - wh / 2 - 0.35, 0.35), FRAME_W, MAT.Concrete)
  if ww > 2.4 then deco(m, V(0.18, wh, 0.34), face * CF(x, y, 0.2), frameCol or FRAME_W, MAT.SmoothPlastic) end   -- 竖窗棂
end
-- 门：门框 + 门板 + 台阶 + 小雨棚
local function door(m, face, x, dw, dh, col)
  deco(m, V(dw + 0.8, dh + 0.5, 0.2), face * CF(x, dh / 2 + 0.6, 0.1), FRAME_W, MAT.SmoothPlastic)
  deco(m, V(dw, dh, 0.3), face * CF(x, dh / 2 + 0.6, 0.18), col or C.wood, MAT.Wood)
  slab(m, V(dw + 2.2, 0.6, 2.2), face * CF(x, 0.3, 1.1), RGB(150, 150, 146), MAT.Concrete)
  deco(m, V(dw + 3, 0.35, 2.6), face * CF(x, dh + 1.5, 1.3), RGB(80, 84, 88), MAT.Metal)
end
-- 四面墙的 CFrame（相对建筑底面中心，Z 朝外）：前（−Z）、后、左、右
local function faces(base, w, d)
  return {
    { cf = base * CF(0, 0, -d / 2) * CFrame.Angles(0, math.pi, 0), len = w },
    { cf = base * CF(0, 0, d / 2), len = w },
    { cf = base * CF(-w / 2, 0, 0) * CFrame.Angles(0, -math.pi / 2, 0), len = d },
    { cf = base * CF(w / 2, 0, 0) * CFrame.Angles(0, math.pi / 2, 0), len = d },
  }
end

-- 坡屋顶民房：墙到檐口（六成高），山墙、两片屋面带出檐、屋脊、烟囱；一层或两层窗；正面中间门
local function fbHouse(m, base, w, h, d, o)
  local eave = h * 0.58
  local rh = h - eave
  slab(m, V(w + 0.8, 1.2, d + 0.8), base * CF(0, 0.3, 0), RGB(120, 118, 112), MAT.Concrete)   -- 墙基
  slab(m, V(w, eave, d), base * CF(0, eave / 2, 0), o.wall, o.wallMat or MAT.Concrete)
  -- 山墙（墙色的实心三角）+ 屋面（薄板，四边出檐）
  wedge(m, V(w, rh, d / 2), base * CF(0, eave + rh / 2, -d / 4), o.wall, o.wallMat or MAT.Concrete, true)
  wedge(m, V(w, rh, d / 2), base * CF(0, eave + rh / 2, d / 4) * CFrame.Angles(0, math.pi, 0), o.wall, o.wallMat or MAT.Concrete, true)
  for _, s in ipairs({ -1, 1 }) do   -- −1 前坡、1 后坡
    local th = math.atan2(rh, d / 2)
    local n = V(0, math.cos(th), s * math.sin(th))
    local L = math.sqrt((d / 2) ^ 2 + rh ^ 2) + 1.6
    local mid = (base * CF(0, eave + rh / 2, s * d / 4)).Position
    local rot = base - base.Position
    local pos = mid + rot:VectorToWorldSpace(n * 0.3 + V(0, -math.sin(th), s * math.cos(th)) * 0.8)
    local cf = CFrame.fromMatrix(pos, rot:VectorToWorldSpace(V(1, 0, 0)), rot:VectorToWorldSpace(n))
    slab(m, V(w + 2.4, 0.6, L), cf, o.roof, o.roofMat or MAT.Slate)
  end
  deco(m, V(w + 2.6, 0.7, 1.0), base * CF(0, h + 0.15, 0), o.roof:Lerp(Color3.new(0, 0, 0), 0.25), o.roofMat or MAT.Slate)   -- 屋脊
  deco(m, V(2.4, rh * 0.9 + 1.5, 2.4), base * CF(w * 0.26, eave + rh * 0.62, d * 0.12), RGB(120, 70, 56), MAT.Brick)   -- 烟囱
  deco(m, V(2.8, 0.4, 2.8), base * CF(w * 0.26, eave + rh * 1.07 + 0.75, d * 0.12), RGB(70, 70, 70), MAT.Concrete)
  -- 窗、门
  local floors = (eave > 11) and 2 or 1   -- 檐口高过 4 米：两层
  local F = faces(base, w, d)
  for fi, fc in ipairs(F) do
    local n = math.max(1, math.floor(fc.len / 8.5))
    for fl = 1, floors do
      local y = (floors == 1) and eave * 0.55 or eave * (fl == 1 and 0.3 or 0.74)
      for i = 1, n do
        local x = -fc.len / 2 + (i - 0.5) * fc.len / n
        if not (fi == 1 and fl == 1 and math.abs(x) < 3.5) then window(m, fc.cf, x, y, 3.0, 3.8, o.frame) end
      end
    end
  end
  door(m, F[1].cf, 0, 3.4, 6.6, o.door)
  return eave
end

-- 平顶楼（水泥楼、办公楼、公寓楼、消防站）：楼层线、每层一条窗带（窗间墙隔开）、女儿墙、屋顶空调外机 / 水箱；消防站正面几扇红色车库门
local function fbBlock(m, base, w, h, d, o)
  slab(m, V(w + 0.6, 1.0, d + 0.6), base * CF(0, 0.3, 0), RGB(110, 110, 106), MAT.Concrete)
  slab(m, V(w, h - 1.6, d), base * CF(0, (h - 1.6) / 2, 0), o.wall, o.wallMat or MAT.Concrete)
  for _, p in ipairs({ { 0, -d / 2, w + 0.6, 0.8 }, { 0, d / 2, w + 0.6, 0.8 }, { -w / 2, 0, 0.8, d }, { w / 2, 0, 0.8, d } }) do   -- 女儿墙
    slab(m, V(p[3], 1.8, p[4]), base * CF(p[1], h - 0.9, p[2]), o.trim or o.wall, o.wallMat or MAT.Concrete)
  end
  local floors = math.max(1, math.floor((h - 1.6) / 7.6))   -- 一层 2.7 米上下
  local fh = (h - 1.6) / floors
  local F = faces(base, w, d)
  for fi, fc in ipairs(F) do
    for fl = 1, floors do
      local y0 = (fl - 1) * fh
      if fl > 1 then deco(m, V(fc.len + 0.4, 0.6, 0.6), fc.cf * CF(0, y0, 0.2), o.trim or RGB(196, 196, 190), MAT.Concrete) end   -- 楼层线
      local garage = o.garage and fi == 1 and fl == 1
      if garage then
        for g = 1, o.garage do
          local x = -fc.len / 2 + (g - 0.5) * fc.len / (o.garage + 1)
          deco(m, V(fc.len / (o.garage + 1) * 0.78, fh * 0.78, 0.35), fc.cf * CF(x, fh * 0.39 + 0.5, 0.18), RGB(170, 36, 30), MAT.Metal)   -- 车库门
        end
        door(m, fc.cf, fc.len / 2 - fc.len / (o.garage + 1) * 0.5, 3.2, 6.4, RGB(80, 84, 90))
      else
        local n = math.max(1, math.floor(fc.len / 8))
        for i = 1, n do
          local x = -fc.len / 2 + (i - 0.5) * fc.len / n
          if not (fi == 1 and fl == 1 and i == math.ceil(n / 2)) then   -- 窗（平顶楼窗多：只要玻璃和窗台两块）
            local ww, wh = math.min(4.2, fc.len / n * 0.62), fh * 0.46
            local g = deco(m, V(ww, wh, 0.3), fc.cf * CF(x, y0 + fh * 0.55, 0.15), GLASS_D, MAT.Glass)
            g.Reflectance = 0.15
            deco(m, V(ww + 0.8, 0.3, 0.6), fc.cf * CF(x, y0 + fh * 0.55 - wh / 2 - 0.3, 0.3), o.trim or FRAME_W, MAT.Concrete)
          end
        end
        if fi == 1 and fl == 1 then door(m, fc.cf, -fc.len / 2 + (math.ceil(n / 2) - 0.5) * fc.len / n, 3.6, 6.6, RGB(70, 76, 82)) end
      end
    end
  end
  -- 屋顶：空调外机、水箱、检修口
  deco(m, V(4, 2.4, 3), base * CF(-w * 0.22, h - 0.4, d * 0.18), RGB(196, 198, 196), MAT.Metal)
  deco(m, V(3, 2.0, 3), base * CF(w * 0.2, h - 0.6, -d * 0.2), RGB(186, 188, 186), MAT.Metal)
  deco(m, V(3.4, 4.5, 3.4), base * CF(w * 0.3, h + 0.6, d * 0.25), RGB(150, 152, 150), MAT.Metal, CYL)
end

-- 半圆铁皮营房（匡西特）：瓦楞铁拱顶（顺着长边）、两头的端墙带门和窗
local function fbQuonset(m, base, w, h, d, o)
  slab(m, V(w + 1.2, 0.8, d + 1.2), base * CF(0, 0.2, 0), RGB(120, 120, 116), MAT.Concrete)
  local r = math.min(w / 2, h)
  slab(m, V(d, r * 2, r * 2), base * CF(0, 0, 0) * CFrame.Angles(0, math.pi / 2, 0), o.wall or RGB(110, 116, 100), MAT.CorrodedMetal, CYL)
  for k = 1, math.floor(d / 6) do   -- 拱上一道道接缝
    deco(m, V(0.4, r * 2 + 0.25, r * 2 + 0.25), base * CF(0, 0, -d / 2 + k * 6) * CFrame.Angles(0, math.pi / 2, 0), RGB(84, 88, 78), MAT.Metal, CYL)
  end
  for _, s in ipairs({ -1, 1 }) do
    local face = base * CF(0, 0, s * d / 2) * (s < 0 and CFrame.Angles(0, math.pi, 0) or CFrame.new())
    door(m, face, 0, 4.0, 6.8, RGB(70, 78, 66))
    window(m, face, -r * 0.55, r * 0.45, 2.6, 2.6)
    window(m, face, r * 0.55, r * 0.45, 2.6, 2.6)
  end
end

-- 拱顶机库：矮侧墙 + 椭圆拱（十几块板拼）、正面大推拉门（门缝、门上的窗带）、背面墙
local function fbHangar(m, base, w, h, d, o)
  local wall = h * 0.3
  slab(m, V(w + 2, 1, d + 2), base * CF(0, 0.3, 0), RGB(130, 130, 126), MAT.Concrete)
  for _, s in ipairs({ -1, 1 }) do slab(m, V(1.2, wall, d), base * CF(s * w / 2, wall / 2, 0), RGB(150, 152, 146), MAT.Concrete) end
  local N = 12
  local pts = {}
  for i = 0, N do
    local t = math.pi * i / N
    table.insert(pts, V(math.cos(t) * w / 2, wall + math.sin(t) * (h - wall), 0))
  end
  for i = 1, N do
    local a, b = pts[i], pts[i + 1]
    local mid, L = (a + b) / 2, (b - a).Magnitude
    local dir = (b - a).Unit
    local up = V(-dir.Y, dir.X, 0)
    if up.Y < 0 then up = -up end
    local rot = base - base.Position
    slab(m, V(L + 0.4, 0.8, d + 1.6), CFrame.fromMatrix((base * CF(mid)).Position, rot:VectorToWorldSpace(dir), rot:VectorToWorldSpace(up)), o.wall or RGB(126, 132, 128), MAT.CorrodedMetal)
  end
  -- 两头：拱形端墙用几层横条拼（宽度照椭圆）；正面下面是大门
  for _, s in ipairs({ -1, 1 }) do
    local face = base * CF(0, 0, s * d / 2) * (s < 0 and CFrame.Angles(0, math.pi, 0) or CFrame.new())
    local layers = 6
    for k = 0, layers - 1 do
      local y0 = wall + (h - wall) * k / layers
      local y1 = wall + (h - wall) * (k + 1) / layers
      local hw = w / 2 * math.sqrt(math.max(0, 1 - (((y1 - wall) / (h - wall)) ^ 2)))
      slab(m, V(hw * 2, y1 - y0, 0.8), face * CF(0, (y0 + y1) / 2, -0.2), RGB(140, 144, 140), MAT.Metal)
    end
    if s < 0 then   -- 正面：四扇推拉门（门缝）+ 门上一条窗带
      for k = 1, 4 do
        deco(m, V(w / 4 - 0.4, wall - 0.4, 0.5), face * CF(-w / 2 + (k - 0.5) * w / 4, wall / 2, 0.1), RGB(96, 102, 98), MAT.DiamondPlate)
      end
      slab(m, V(w, wall, 0.5), face * CF(0, wall / 2, -0.3), RGB(96, 102, 98), MAT.Metal)
      deco(m, V(w * 0.8, 1.6, 0.4), face * CF(0, wall + 2, 0.1), GLASS_D, MAT.Glass)
    else
      slab(m, V(w, wall, 0.8), face * CF(0, wall / 2, -0.2), RGB(140, 144, 140), MAT.Metal)
    end
  end
end

-- 塔台：两段收分的混凝土塔身、两圈检修平台、八角形外倾的玻璃塔顶（窗棂）、顶上的天线杆
local function fbTower(m, base, w, h, d, o)
  local cab = h * 0.14
  local shaftH = h - cab - 3
  slab(m, V(w * 0.62, 2, w * 0.62), base * CF(0, 1, 0), RGB(140, 140, 136), MAT.Concrete)
  slab(m, V(w * 0.36, shaftH * 0.6, w * 0.36), base * CF(0, shaftH * 0.3, 0), C.concrete, MAT.Concrete)
  slab(m, V(w * 0.3, shaftH * 0.4, w * 0.3), base * CF(0, shaftH * 0.8, 0), C.concrete, MAT.Concrete)
  for _, y in ipairs({ shaftH * 0.42, shaftH * 0.7 }) do deco(m, V(w * 0.5, 0.6, w * 0.5), base * CF(0, y, 0), RGB(110, 112, 110), MAT.Metal) end
  slab(m, V(1.5, w * 0.86, w * 0.86), base * CF(0, shaftH + 0.75, 0) * UP, RGB(96, 98, 100), MAT.Concrete, CYL)   -- 塔顶楼板
  local R = w * 0.4
  for k = 0, 7 do   -- 八块外倾的玻璃 + 窗棂
    local a = k * math.pi / 4
    local cf = base * CF(0, shaftH + 1.5 + cab / 2, 0) * CFrame.Angles(0, a, 0) * CF(0, 0, -R) * CFrame.Angles(math.rad(-12), 0, 0)
    local g = slab(m, V(R * 0.83, cab, 0.4), cf, GLASS_D, MAT.Glass)
    g.Reflectance = 0.2
    deco(m, V(0.5, cab + 0.2, 0.6), base * CF(0, shaftH + 1.5 + cab / 2, 0) * CFrame.Angles(0, a + math.pi / 8, 0) * CF(0, 0, -R * 0.98), RGB(60, 62, 66), MAT.Metal)
  end
  slab(m, V(1.2, w * 0.92, w * 0.92), base * CF(0, shaftH + 1.5 + cab + 0.6, 0) * UP, C.dark, MAT.Metal, CYL)   -- 塔顶
  deco(m, V(0.4, 7, 0.4), base * CF(R * 0.3, shaftH + cab + 5.5, 0), C.metal, MAT.Metal)   -- 天线
  deco(m, V(2.4, 0.3, 2.4), base * CF(-R * 0.3, shaftH + cab + 3.2, 0), C.metal, MAT.Metal)   -- 雷达盘座
end

-- 库房、厂房：瓦楞铁墙、坡顶或锯齿顶（采光窗）、正面卷帘门；砖砌库房墙用砖
local function fbShed(m, base, w, h, d, o)
  local eave = h * (o.saw and 0.62 or 0.7)
  slab(m, V(w + 0.6, 0.8, d + 0.6), base * CF(0, 0.2, 0), RGB(118, 118, 114), MAT.Concrete)
  slab(m, V(w, eave, d), base * CF(0, eave / 2, 0), o.wall, o.wallMat or MAT.CorrodedMetal)
  local rh = h - eave
  if o.saw then   -- 锯齿顶：一排朝北的采光窗
    local n = math.max(2, math.floor(d / 14))
    for k = 1, n do
      local z = -d / 2 + (k - 0.5) * d / n
      wedge(m, V(w, rh, d / n), base * CF(0, eave + rh / 2, z) * CFrame.Angles(0, math.pi, 0), o.roof, MAT.CorrodedMetal, true)   -- 竖着的一面朝前
      deco(m, V(w - 1, rh * 0.8, 0.3), base * CF(0, eave + rh * 0.45, z - d / n / 2 - 0.2), GLASS_D, MAT.Glass)
    end
  else
    wedge(m, V(w, rh, d / 2), base * CF(0, eave + rh / 2, -d / 4), o.roof, MAT.CorrodedMetal, true)
    wedge(m, V(w, rh, d / 2), base * CF(0, eave + rh / 2, d / 4) * CFrame.Angles(0, math.pi, 0), o.roof, MAT.CorrodedMetal, true)
    deco(m, V(w + 1, 0.6, 1.2), base * CF(0, h + 0.1, 0), o.roof:Lerp(Color3.new(0, 0, 0), 0.3), MAT.Metal)
  end
  local F = faces(base, w, d)
  local n = math.max(1, math.floor(F[1].len / 22))
  for i = 1, n do   -- 正面卷帘门（带一道道横纹）
    local x = -F[1].len / 2 + (i - 0.5) * F[1].len / n
    local dw, dh = math.min(14, F[1].len / n * 0.6), math.min(eave * 0.8, 11)
    deco(m, V(dw + 1, dh + 0.8, 0.25), F[1].cf * CF(x, dh / 2 + 0.4, 0.12), RGB(70, 72, 74), MAT.Metal)
    deco(m, V(dw, dh, 0.35), F[1].cf * CF(x, dh / 2 + 0.4, 0.2), RGB(150, 154, 150), MAT.DiamondPlate)
  end
  for _, fc in ipairs({ F[3], F[4] }) do   -- 侧面高窗
    local k = math.max(1, math.floor(fc.len / 12))
    for i = 1, k do window(m, fc.cf, -fc.len / 2 + (i - 0.5) * fc.len / k, eave * 0.75, 4, 2) end
  end
end

-- 每种建筑：零件拼的样子、颜色，碰撞盒（相对宽 / 高 / 深的比例：{ 中心 x, y, z, 大小 x, y, z }）
local BLD = {
  jph1 = { fb = fbHouse, wall = RGB(214, 210, 198), roof = RGB(58, 62, 68), roofMat = MAT.Slate, frame = RGB(230, 230, 226) },
  jph2 = { fb = fbHouse, wall = RGB(160, 120, 92), wallMat = MAT.WoodPlanks, roof = RGB(60, 58, 56), roofMat = MAT.Slate },
  jph3 = { fb = fbHouse, wall = RGB(200, 200, 194), roof = RGB(70, 74, 80), roofMat = MAT.Slate },
  house = { fb = fbHouse, wall = RGB(196, 186, 160), roof = RGB(150, 78, 58), roofMat = MAT.Slate, door = RGB(90, 60, 40) },
  conc1 = { fb = fbBlock, wall = RGB(176, 174, 166), trim = RGB(150, 148, 140) },
  conc2 = { fb = fbBlock, wall = RGB(168, 166, 160), trim = RGB(144, 142, 136) },
  conc3 = { fb = fbBlock, wall = RGB(182, 178, 168), trim = RGB(150, 146, 136) },
  industrial = { fb = fbBlock, wall = RGB(150, 92, 72), wallMat = MAT.Brick, trim = RGB(190, 186, 176) },
  flats1 = { fb = fbBlock, wall = RGB(140, 76, 58), wallMat = MAT.Brick, trim = RGB(200, 196, 186) },
  firestation = { fb = fbBlock, wall = RGB(156, 70, 56), wallMat = MAT.Brick, trim = RGB(210, 206, 196), garage = 3 },
  quonset = { fb = fbQuonset, wall = RGB(104, 112, 96), coll = { { 0, 0.4, 0, 0.86, 0.8, 0.98 } } },
  hangar = { fb = fbHangar, wall = RGB(126, 132, 128), coll = { { 0, 0.42, 0, 0.96, 0.84, 0.98 } } },
  atc = { fb = fbTower, coll = { { 0, 0.4, 0, 0.36, 0.8, 0.36 }, { 0, 0.9, 0, 0.86, 0.2, 0.86 } } },
  wh3 = { fb = fbShed, wall = RGB(150, 156, 150), roof = RGB(110, 116, 112) },
  sawtooth = { fb = fbShed, wall = RGB(120, 96, 84), roof = RGB(96, 90, 86), saw = true },
  smallwh = { fb = fbShed, wall = RGB(118, 124, 104), roof = RGB(90, 96, 84) },
  wh99 = { fb = fbShed, wall = RGB(136, 70, 54), wallMat = MAT.Brick, roof = RGB(80, 84, 88) },
}
World.BLD = BLD
-- 默认碰撞盒：墙身整块 + 屋顶收窄一点（坡屋顶上面空着的地方不挡子弹太多）
local COLL_DEF = { { 0, 0.33, 0, 0.96, 0.66, 0.96 }, { 0, 0.8, 0, 0.8, 0.3, 0.7 } }

-- 摆一座建筑：key 是 BuildingMeta 的键；front 朝向 = 正面（−Z）转 rot；返回 (底面 CFrame, Model)
local function building(f, key, x, z, rot, opt)
  opt = opt or {}
  local info = BM and BM[key]
  local spec = BLD[key] or BLD.conc1
  local sc = opt.scale or 1   -- 整体缩放（钢城按街坊大小把楼缩放 0.72～1.2 倍凑进去）
  local w, h, d = ((info and info.w) or opt.w or 24) * sc, ((info and info.h) or opt.h or 16) * sc, ((info and info.d) or opt.d or 24) * sc
  local y = footY(x, z, w * 0.9, d * 0.9, rot) - 0.25
  local base = CF(x, y, z) * CFrame.Angles(0, rot or 0, 0)
  local m = Instance.new("Model")
  m.Name = "Bld_" .. key
  m:SetAttribute("Bld", key)
  local src = info and importedBld(key)
  local n = 0
  if src then   -- 原模型：每块照元数据的中心摆，补回导入时转掉的半圈（同载具）
    for name, p in pairs(info.parts) do
      local s0 = src:FindFirstChild("B_" .. key .. "__" .. name)
      if s0 and s0:IsA("BasePart") then
        local mp = s0:Clone()
        mp.Anchored = true
        mp.CanCollide, mp.CanQuery, mp.CanTouch = false, false, false
        mp.Size = V(p.s[1], p.s[2], p.s[3]) * sc
        mp.CFrame = base * CF(p.c[1] * sc, p.c[2] * sc, p.c[3] * sc) * TURN
        if p.col then
          local okT, tid = pcall(function() return mp.TextureID end)
          if not mp:FindFirstChildOfClass("SurfaceAppearance") and (not okT or (tid or "") == "") then mp.Color = RGB(p.col[1], p.col[2], p.col[3]) end
        end
        mp.Parent = m
        n += 1
      end
    end
    if n > 0 then
      for _, c in ipairs(opt.coll or spec.coll or COLL_DEF) do   -- 看不见的碰撞盒：挡人、挡车、挡子弹（原模型的网格不参与碰撞：窗洞、门洞会卡人）
        local bx = part(m, V(w * c[4], h * c[5], d * c[6]), base * CF(w * c[1], h * c[2], d * c[3]), C.concrete, MAT.SmoothPlastic, nil, true)
        bx.Name = "Collision"
        bx.Transparency = 1
        bx.CastShadow = false
      end
    end
  end
  if n == 0 then spec.fb(m, base, w, h, d, spec) end
  -- 夜里：正门边一盏暖黄的壁灯（机库、塔台不要：机库有停机坪的探照灯，塔台顶上有红灯）
  if key ~= "hangar" and key ~= "atc" and not opt.noLight then   -- noLight：车辆残骸（雪山 Map.CIV）不要壁灯
    light(m, (base * CF(math.min(4.2, w * 0.18), math.min(8.6, h * 0.45), -d / 2 - 0.7)).Position, RGB(255, 196, 132), 0.5, 16, 0.9, nil, 2)
  end
  m:SetAttribute("Imported", n > 0)
  -- 标签 Bld：客户端（Perf.lua）按离镜头的距离开关这座的影子（远处的房子、废车不投影子，11-29 优化）
  pcall(function() game:GetService("CollectionService"):AddTag(m, "Bld") end)
  -- 占地（Battle.lua 炸塌房子用：废墟按这个摆）
  m:SetAttribute("BldBase", base)
  m:SetAttribute("BldSize", V(w, h, d))
  atomic(m)
  m.Parent = f
  return base, m, w, h, d
end
World.building = building


---------------------------------------------------------------- 据点

-- 据点：地上一圈（颜色跟着归属变）、旗杆和旗、一圈断续的沙袋、远处也看得到的字母牌；Round 按属性 Owner 改颜色
-- 开了 streaming（地点文件的 Workspace.StreamingEnabled）也一直留在每个客户端上：据点（远处九千格就看得见旗杆上的字母）、舰队（航母甲板上站着人、远处就看得见）
local function persist(m)
  pcall(function() m.ModelStreamingMode = Enum.ModelStreamingMode.Persistent end)
end

function World.points(f)
  local list = {}
  for _, p in ipairs(Map.POINTS) do
    local m = Instance.new("Model")
    m.Name = "Point_" .. p.id
    local y = Map.ground(p.x, p.z)
    local ring = part(m, V(0.3, Map.POINT_R * 2, Map.POINT_R * 2), CF(p.x, y + 0.2, p.z) * UP, RGB(64, 186, 92), MAT.Neon, CYL)   -- 开局归守方：守方的绿（同 Config.Teams.def）
    ring.Name = "Ring"
    ring.Transparency = 0.82
    -- 旗杆：平常立在据点正中；图上给了 p.flag（赤桥雪谷 12-19：三个点都在路中间 / 桥面上，立在正中挡车）就立在那里，圈照旧画在正中
    local fx, fz = (p.flag and p.flag.x) or p.x, (p.flag and p.flag.z) or p.z
    local fy = (p.flag and p.flag.y) or ((p.flag and Map.ground(fx, fz)) or y)
    local pole = cyl(m, 34, 0.9, CF(fx, fy + 17, fz), C.white, MAT.Metal, true)
    pole.Name = "Pole"
    local flag = part(m, V(10, 6, 0.3), CF(fx + 5.4, fy + 30, fz), RGB(64, 186, 92), MAT.Fabric)
    flag.Name = "Flag"
    local _, lbl = sign(pole, p.id, 24, 9, 9, Color3.new(1, 1, 1), 9000)
    lbl.Name = "Letter"
    if not Map.POINT_NO_BAGS then
      sandbags(m, V(p.x, 0, p.z), 16, 0.3, 2.4, 3)
      sandbags(m, V(p.x, 0, p.z), 16, 3.5, 5.6, 3)
    end
    m:SetAttribute("Id", p.id)
    m:SetAttribute("Owner", "def")
    persist(m)
    m.Parent = f
    list[p.id] = m
  end
  return list
end

---------------------------------------------------------------- 场景

local function airfield(f, A, team)   -- 跑道东西向、北面停机坪、机库、塔台
  local y = A.y or Map.ground(A.x, A.z)
  local base = CF(A.x, y, A.z)
  -- 跑道长过 2048 格（零件最长 2048）：分几段铺
  local nseg = math.ceil(A.len / 2000)
  for i = 1, nseg do
    local L = A.len / nseg
    part(f, V(L, 1, A.wid), base * CF(-A.len / 2 + (i - 0.5) * L, 0.45, 0), C.asphalt, MAT.Asphalt, nil, true)
  end
  for i = -A.len / 2 + 20, A.len / 2 - 20, 45 do part(f, V(22, 0.1, 1.6), base * CF(i, 1, 0), C.white, MAT.SmoothPlastic) end   -- 中线
  for s = -1, 1, 2 do
    part(f, V(6, 0.1, A.wid - 8), base * CF(s * (A.len / 2 - 8), 1, 0), C.white, MAT.SmoothPlastic)   -- 两头的入口线
    for k = -3, 3 do if k ~= 0 then part(f, V(40, 0.1, 4), base * CF(s * (A.len / 2 - 50), 1, k * A.wid / 8), C.white, MAT.SmoothPlastic) end end   -- 入口的斑马线
    for e2 = -1, 1, 2 do   -- 两边的边线（分段，零件最长 2048）
      for i = 1, nseg do
        local L = A.len / nseg
        part(f, V(L, 0.1, 1.2), base * CF(-A.len / 2 + (i - 0.5) * L, 1, e2 * (A.wid / 2 - 3)), C.white, MAT.SmoothPlastic)
      end
    end
  end
  part(f, V(math.min(2000, A.len * 0.6), 1, 70), base * CF(0, 0.45, -A.wid / 2 - 45), C.concrete, MAT.Concrete, nil, true)   -- 停机坪
  -- 机库、塔台、营房（用户：继续把地图建筑的建模优化）：网页版地图的写实模型（导入了 buildings.glb）或零件拼的；
  --   两座拱顶机库在停机坪北边、大门朝南对着停机坪（中间空着：攻方机场岛的出生点在 x 0 一带，守方据点 D 的圈也在那里）
  local bf = folder("Buildings", f)
  local hz = -A.wid / 2 - 80 - ((BM and BM.hangar and BM.hangar.d) or 126) / 2 - 6
  for _, sx in ipairs({ -1, 1 }) do building(bf, "hangar", A.x + sx * 130, A.z + hz, math.pi) end
  -- 塔台在跑道东头北边（原来的位置）；旁边一座消防站（机场救援）、北边一排铁皮营房、一座小库房
  local tx, tz = A.x + A.len / 2 - 40, A.z - A.wid / 2 - 110
  local _, _, _, th = building(bf, "atc", tx, tz, math.pi)
  local ty = footY(tx, tz, 20, 20, 0) - 0.25
  light(f, V(tx, ty + th + 1.2, tz), RGB(255, 40, 40), 1, 14, 1.2).Name = "TowerBeacon"
  building(bf, "firestation", tx - 130, A.z - A.wid / 2 - 130, math.pi)
  for k = 0, 2 do building(bf, "quonset", A.x - 330 - k * 50, A.z - A.wid / 2 - 170, math.pi) end
  building(bf, "smallwh", A.x + 300, A.z - A.wid / 2 - 120, math.pi)
  -- 夜里的跑道灯：两边白色边灯每 40 格一盏，两头入口绿灯、末端红灯（两头都能起降：一头绿一头红）；停机坪南边一排蓝色滑行道灯
  local lights = Instance.new("Folder")
  lights.Name = "RunwayLights"
  lights.Parent = f
  -- 用户 11-24：「现在所有显示屏的清晰度非常低」——每盏灯一个 BillboardGui 光晕，整张图上千个，引擎画 3D 界面的预算被占满，
  --   车里、座舱的屏幕跟着降分辨率：大部分灯只是一块霓虹，每隔几盏、跑道头两边那几盏留光晕（远处飞机看得到）
  local function neon(pos, col, sz)
    local p = part(lights, V(sz, sz * 0.6, sz), CF(pos), col, MAT.Neon)
    p.CastShadow = false
  end
  local k = 0
  for xx = -A.len / 2 + 10, A.len / 2 - 10, 60 do   -- 跑道长了：60 格一盏（灯太多费）
    k += 1
    for sd = -1, 1, 2 do
      local pos = (base * CF(xx, 1.2, sd * (A.wid / 2 + 1.5))).Position
      if k % 4 == 1 then light(lights, pos, RGB(255, 246, 220), 0.6, nil, nil, nil, 3) else neon(pos, RGB(255, 246, 220), 0.6) end
    end
  end
  for zz = -A.wid / 2 + 3, A.wid / 2 - 3, 8 do
    local edge = math.abs(zz) > A.wid / 2 - 12
    local pa, pb = (base * CF(-A.len / 2 - 2, 1.2, zz)).Position, (base * CF(A.len / 2 + 2, 1.2, zz)).Position
    if edge then
      light(lights, pa, RGB(60, 255, 120), 0.6, nil, nil, nil, 3)
      light(lights, pb, RGB(255, 50, 40), 0.6, nil, nil, nil, 3)
    else
      neon(pa, RGB(60, 255, 120), 0.6)
      neon(pb, RGB(255, 50, 40), 0.6)
    end
  end
  for xx = -math.min(1000, A.len * 0.3), math.min(1000, A.len * 0.3), 50 do neon((base * CF(xx, 1.2, -A.wid / 2 - 9)).Position, RGB(70, 120, 255), 0.5) end
  for i = -1, 1 do floodPole(lights, A.x + i * A.len * 0.24, y, A.z - A.wid / 2 - 84, 22, RGB(255, 222, 170), 120) end
  local _ = team
end

World.airfield = function(f, A, team) return airfield(f, A, team) end   -- 训练场（Range.lua）也照这个建跑道

-- 开服时建整张地图；地形分块写（要好几秒），写完才让人出生
-- 小零件不投影子（用户 11-28「现在感觉有点卡」）：雪山一张图三万多块零件、一万六千块投影子——阴影图每帧要把它们再画一遍；
--   一两格大的木桩、铁丝网、沙袋、栏杆、碎块投下的影子几乎看不出来。最长边不到 3 格、或者体积不到 6 立方格的不投影子（房子、墙、车壳照旧投）
--   11-28 晚（「这个图非常卡顿」）：量过还有一万块在投（两边基地的防爆墙一边一千二、营房六百、谷里的工事五百）——门槛放宽：
--   最长边不到 8 格（约 3 米）、体积不到 60 立方格、或者薄板（最薄的一边不到半格、最长边不到 24 格：栅栏、木板、铁皮）都不投；
--   房子的墙、屋顶、桥、大的掩体照旧投
function World.trimShadows(root)
  local n = 0
  for _, d in ipairs(root:GetDescendants()) do
    if d:IsA("BasePart") and d.CastShadow then
      local s = d.Size
      local mx, mn = math.max(s.X, s.Y, s.Z), math.min(s.X, s.Y, s.Z)
      if mx < 8 or s.X * s.Y * s.Z < 60 or (mn < 0.5 and mx < 24) then
        d.CastShadow = false
        n += 1
      end
    end
  end
  return n
end

-- 能不能现场烘焙平滑沙丘、真天空（ReplicatedStorage/Bake.lua；只有阿哈加尔用、只在 Studio 里开）：真的烤一小块试试，结果写在 workspace 属性上告诉客户端
function World.probeArt()
  if not Map.BAKE_ART then return end
  local ok, yes, why = pcall(function() return require(RS:WaitForChild("Bake")).test() end)
  yes = ok and yes == true
  local baked = nil
  pcall(function() baked = workspace.Terrain:GetAttribute("Baked") end)
  local d = (yes and not (baked and baked == bakeKey())) and 0.8 or 0   -- 地形早就烘在地点文件里的：沉不了，客户端把网格抬高一点
  if Map.setDrop then Map.setDrop(d) end
  workspace:SetAttribute("DuneDrop", d)
  workspace:SetAttribute("BakeArt", yes)
  if yes then
    local LL = nil
    pcall(function() LL = require(RS:WaitForChild("LightLooks")) end)
    if LL and LL.useLow then LL.useLow() end
    -- 石头：没导入的话现场烤实物扫描的那七种（RockBake.lua），碰撞也按真外形
    if not World.rocksImported() then
      local okR, t = pcall(function() return require(RS:WaitForChild("RockBake")).server() end)
      Map.rockBaked = okR and t ~= nil
      if not Map.rockBaked then warn("[全面大战场] 石头没烤成（" .. tostring(okR and require(RS.RockBake).why or t) .. "）：照旧写进地形") end
    end
    workspace:SetAttribute("RockArt", Map.rockBaked == true)
    print("[全面大战场] 现场烘焙能用：平滑沙丘、真天空、低太阳" .. (Map.rockBaked and "、扫描的石头" or ""))
  else
    print("[全面大战场] 现场烘焙用不了（" .. tostring(why or yes) .. "）：地面、天空照原来的")
  end
end

function World.build(G)
  World.probeArt()
  World.lighting()
  local root = folder("Map")
  local deco = folder("Scenery", root)
  local n, chunks = World.terrain(function(p) G.worldProgress = p end, G)
  G.terrainVoxels, G.terrainChunks = n, chunks
  -- 远海改在客户端跟着镜头铺（Scenery.lua）：地图放大以后服务器这一圈不够远，飞机飞出去看得到海的尽头
  -- 雪山（MapSnow.lua，用户 11-26 晚）：两边主基地（FOB.lua）+ 谷里的山村、小村落、锯木厂、雷达站、水电站、检查站、桥（SnowBuild.lua）；
  --   岛图、沙海、钢城 11-29 删了（用户「你把目前游戏里用不到的代码和模型都删了」）
  if not Map.NOMIDAF then G.try("机场", airfield, deco, Map.AIRFIELD, "def") end
  local FOB = require(script.Parent:WaitForChild("FOB"))
  G.fobParts = {}
  for _, side in ipairs({ "atk", "def" }) do
    G.try("主基地 " .. side, function() G.fobParts[side] = FOB.build(World, deco, side) end)
  end
  -- 这张图自己的房子、据点设施、打过仗的痕迹（阿哈加尔：HoggarBuild.lua）
  local bname = Map.BUILD or "HoggarBuild"
  G.try(bname, function() require(script.Parent:WaitForChild(bname)).build(World, deco, G) end)
  G.pointModels = World.points(folder("Points", root))
  G.shadowTrim = World.trimShadows(root)
  G.worldReady = true
end

return World

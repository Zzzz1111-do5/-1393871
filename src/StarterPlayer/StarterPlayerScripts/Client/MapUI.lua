--!native
--!optimize 2
-- Roblox全面大战场——地图界面：按 Map.lua 的高度画出群岛（每行相邻的同色格并成一块，几百个方块），标据点、海滩、舰队、出生点、自己、被标记的敌人
--   部署界面的大地图和右上角的小地图是同一张图：换父级、改大小（里面都按比例摆）
--   有 EditableImage 时上面盖一张 MapPaint 画的卫星图（整张图的底图 + 小地图身边的细节块），见下面「卫星图」
local RS = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local MapUI = {}

function MapUI.init(G)
  local Map = require(RS:WaitForChild("Map"))
  local Config = G.Config
  local player = Players.LocalPlayer
  local RGB = Color3.fromRGB

  -- 地图范围（世界坐标）：所有岛和舰队都在里面
  -- 范围按当前地图（换了地图以后 rebuild 重算）：沙海按 Map.UIBOX（战区那一片，整张图太大，看不清据点）
  local X0, X1, Z0, Z1, SPAN
  local airView = false   -- 开飞机时看整张图（Map.AIRBOX，阿哈加尔 65 × 65 公里）；12-01 用户「我要65x65」
  local function extent()
    local K = Map.K or 1   -- 地图放大的倍数（Map.lua）
    local box = (airView and Map.AIRBOX) or Map.UIBOX
    if box then
      X0, X1, Z0, Z1 = box.x0, box.x1, box.z0, box.z1
    else
      X0, X1, Z0, Z1 = -3000 * K, 3000 * K, -2500 * K, 3600 * K
    end
    SPAN = math.max(X1 - X0, Z1 - Z0)
    G.mapSpan = SPAN
  end
  extent()
  local function toUV(x, z) return (x - X0) / SPAN, (z - Z0) / SPAN end
  G.mapUV = toUV
  G.mapWorld = function(u, v) return X0 + u * SPAN, Z0 + v * SPAN end   -- 反过来：大地图上点的位置 → 世界 x、z（WtMap 标目标点）
  G.mapXZ = function(u, v) return X0 + u * SPAN, Z0 + v * SPAN end   -- 地图上的点 → 世界坐标（战术平板点目标用）

  local root = Instance.new("Frame")
  root.Name = "IslandMap"
  -- 配色压暗、去饱和（用户：界面太卡通，要精致、简洁）：深色的海、灰绿的陆地、细网格、直角
  root.BackgroundColor3 = RGB(14, 24, 32)
  root.BorderSizePixel = 0
  root.ClipsDescendants = true
  root.SizeConstraint = Enum.SizeConstraint.RelativeYY
  local land = Instance.new("Frame")
  land.Name = "Land"
  land.BackgroundTransparency = 1
  land.Size = UDim2.fromScale(1, 1)
  land.Parent = root
  local bands = Instance.new("Frame")   -- 按高度分档的色块、路线（有卫星图以后藏起来：用不了 EditableImage 时才看得到）
  bands.Name = "Bands"
  bands.BackgroundTransparency = 1
  bands.Size = UDim2.fromScale(1, 1)
  bands.Parent = land
  for k = 1, 7 do   -- 细网格
    for _, vert in ipairs({ true, false }) do
      local g = Instance.new("Frame")
      g.Name = "Grid"
      g.BorderSizePixel = 0
      g.BackgroundColor3 = Color3.new(1, 1, 1)
      g.BackgroundTransparency = 0.93
      g.Size = vert and UDim2.new(0, 1, 1, 0) or UDim2.new(1, 0, 0, 1)
      g.Position = vert and UDim2.fromScale(k / 8, 0) or UDim2.fromScale(0, k / 8)
      g.ZIndex = 2
      g.Parent = root
    end
  end
  local marks = Instance.new("Frame")
  marks.Name = "Marks"
  marks.BackgroundTransparency = 1
  marks.Size = UDim2.fromScale(1, 1)
  marks.ZIndex = 3
  marks.Parent = root

  -- 陆地：按高度分几档颜色
  local function band(y)
    if Map.VERMILION then   -- 赤桥雪谷：河（不画，露底色）、谷底的草场、山脚的林子、灰岩、雪线以上
      if y <= 0.3 then return nil end
      if y < 260 then return 1 end
      if y < 900 then return 2 end
      if y < 2200 then return 3 end
      if y < 3400 then return 4 end
      return 5
    end
    if Map.MISTFALL then   -- 雾冠河谷（12-21）：水（不画，露底色；蹚得过去的浅水也算水）、沙滩和河滩、谷底的林子、山坡、石灰岩山、山顶
      if y <= 0.3 then return nil end
      if y < 6 then return 1 end
      if y < 60 then return 2 end
      if y < 160 then return 3 end
      if y < 320 then return 4 end
      return 5
    end
    if Map.SNOW or Map.HOGGAR then   -- 雪山 / 阿哈加尔（没有海）：谷底、谷边、山麓、高处、山尖
      if y < 30 then return 1 end
      if y < 120 then return 2 end
      if y < 400 then return 3 end
      if y < 1200 then return 4 end
      return 5
    end
    if y <= 0.3 then return nil end
    if y < 4 then return 1 end
    if y < 40 then return 2 end
    if y < 110 then return 3 end
    if y < 200 then return 4 end
    return 5
  end
  local BAND = { RGB(118, 112, 92), RGB(62, 74, 58), RGB(54, 66, 50), RGB(70, 74, 64), RGB(92, 92, 88), RGB(42, 54, 42) }
  -- 放进左下的雷达时整张图换成墨绿（Hud.lua 调 G.mapTheme("radar")）：海近黑、陆地按高低深浅、路和网格是亮一点的绿
  local RADAR = { RGB(22, 66, 38), RGB(16, 54, 30), RGB(14, 48, 27), RGB(20, 60, 34), RGB(28, 72, 42), RGB(10, 40, 22) }
  -- 右上的小地图（用户 11-19：不要黑绿，改成正常的；再要暗淡、拟真）：深蓝的海，暗沙色海滩，暗绿的低地、山坡，高处灰褐；路是土色
  --   （有 EditableImage 时上面盖一张 MapPaint 画的卫星图，这些色块只在用不了时看得到）
  local MINI = { RGB(146, 136, 110), RGB(76, 90, 58), RGB(68, 82, 54), RGB(92, 94, 82), RGB(100, 98, 92), RGB(60, 74, 48) }
  local SEA = { map = RGB(14, 24, 32), radar = RGB(3, 14, 8), mini = RGB(22, 36, 50) }
  -- 雪山（MapSnow）的色块（用户 11-29「小地图为什么是绿色的」：原来照草地配色画成了暗绿）：雪白、往高处偏灰蓝，雪峰灰白；
  --   谷外的雪原（原来是海）是底色
  local BAND0, MINI0, SEA0 = BAND, MINI, { map = SEA.map, mini = SEA.mini }
  local function snowPalette()
    BAND, MINI, SEA.map, SEA.mini = BAND0, MINI0, SEA0.map, SEA0.mini   -- 换回别的图：先还原
    if Map.VERMILION then   -- 赤桥雪谷（12-19）：秋天的草场、深绿的林坡、灰岩、雪峰；底色是河水的青绿
      BAND = { RGB(122, 124, 78), RGB(62, 74, 50), RGB(104, 100, 92), RGB(150, 150, 150), RGB(206, 212, 218), RGB(62, 74, 50) }
      MINI = { RGB(136, 138, 84), RGB(70, 84, 56), RGB(116, 112, 104), RGB(164, 164, 164), RGB(222, 228, 234), RGB(70, 84, 56) }
      SEA.map, SEA.mini = RGB(40, 92, 100), RGB(44, 104, 112)
      root.BackgroundColor3 = SEA.map
      return
    end
    if Map.MISTFALL then   -- 雾冠河谷（12-21）：白沙滩、深绿的雨林、往高处的灰绿石灰岩；底色是 codex 调的河水
      BAND = { RGB(188, 176, 138), RGB(52, 84, 46), RGB(66, 92, 56), RGB(112, 120, 100), RGB(150, 152, 136), RGB(52, 84, 46) }
      MINI = { RGB(204, 192, 152), RGB(60, 96, 52), RGB(76, 104, 64), RGB(124, 132, 110), RGB(164, 166, 150), RGB(60, 96, 52) }
      SEA.map, SEA.mini = RGB(26, 92, 92), RGB(30, 106, 104)
      root.BackgroundColor3 = SEA.map
      return
    end
    if Map.HOGGAR then   -- 阿哈加尔：赭黄的沙原、红褐的谷底、往高处越来越深的玄武岩（12-01）
      BAND = { RGB(150, 116, 80), RGB(138, 104, 74), RGB(118, 90, 66), RGB(86, 70, 60), RGB(66, 56, 52), RGB(138, 104, 74) }
      MINI = { RGB(184, 146, 102), RGB(170, 132, 94), RGB(146, 114, 84), RGB(108, 90, 76), RGB(84, 72, 66), RGB(170, 132, 94) }
      SEA.map, SEA.mini = RGB(156, 120, 82), RGB(186, 148, 104)
      root.BackgroundColor3 = SEA.map
      return
    end
    if not Map.SNOW then return end
    BAND = { RGB(168, 174, 182), RGB(156, 163, 173), RGB(142, 150, 162), RGB(128, 134, 146), RGB(150, 156, 166), RGB(156, 163, 173) }
    MINI = { RGB(198, 204, 212), RGB(186, 193, 203), RGB(170, 178, 190), RGB(150, 156, 168), RGB(178, 184, 194), RGB(186, 193, 203) }
    SEA.map, SEA.mini = RGB(168, 174, 182), RGB(198, 204, 212)
    root.BackgroundColor3 = SEA.map
  end
  snowPalette()
  local theme = "map"
  local landBand = {}   -- 陆地块 → 档（换配色用）
  local roads = {}
  local fleetMarks = {}   -- 舰队、机场岛的小灰块：雷达里换成暗绿
  local function landCol(b)
    return ((theme == "radar" and RADAR) or (theme == "mini" and MINI) or BAND)[b]
  end
  local function bgCol(t) return SEA[t] or SEA.map end
  local gen = 0   -- 换地图重画：旧的那轮画到一半就停
  local function drawBase()
    gen += 1
    local my = gen
    for _, c in ipairs(bands:GetChildren()) do c:Destroy() end
    table.clear(landBand)
    table.clear(roads)
    root.BackgroundColor3 = bgCol(theme)
    local N = 110
    local cell = SPAN / N
  task.spawn(function()
    for j = 0, N - 1 do
      if my ~= gen then return end
      local z = Z0 + (j + 0.5) * cell
      local runB, runI = nil, 0
      for i = 0, N do
        local b = nil
        if i < N then
          local x = X0 + (i + 0.5) * cell
          local h = Map.height(x, z)
          b = band(h)
          -- （树林删掉了，地图上不再画深绿的林子）
        end
        if b ~= runB then
          if runB then
            local f = Instance.new("Frame")
            f.BorderSizePixel = 0
            f.BackgroundColor3 = landCol(runB)
            landBand[f] = runB
            f.Position = UDim2.fromScale(runI / N, j / N)
            f.Size = UDim2.fromScale((i - runI) / N, 1 / N + 0.0008)
            f.Parent = bands
          end
          runB, runI = b, i
        end
      end
      if j % 12 == 0 then task.wait() end
    end
    -- 路网：沿路每隔几个点连一段细线（土黄色）
    for _, r in ipairs(Map.ROADS or {}) do
      local step = 3
      for i = 1, #r.x - 1, step do
        local k = math.min(#r.x, i + step)
        local u0, v0 = toUV(r.x[i], r.z[i])
        local u1, v1 = toUV(r.x[k], r.z[k])
        local len = math.sqrt((u1 - u0) ^ 2 + (v1 - v0) ^ 2)
        if len > 0 then
          local f = Instance.new("Frame")
          f.Name = "Road"
          f.BorderSizePixel = 0
          f.BackgroundColor3 = (theme == "radar") and RGB(70, 150, 90) or RGB(150, 140, 116)
          table.insert(roads, f)
          f.AnchorPoint = Vector2.new(0.5, 0.5)
          f.Position = UDim2.fromScale((u0 + u1) / 2, (v0 + v1) / 2)
          f.Size = UDim2.new(len * 1.04, 0, 0, 1)
          f.Rotation = math.deg(math.atan2(v1 - v0, u1 - u0))
          f.ZIndex = 2
          f.Parent = bands
        end
      end
    end
  end)
  end
  drawBase()

  local function dot(parent, u, v, size, color, text, z)
    local f = Instance.new("TextLabel")
    f.AnchorPoint = Vector2.new(0.5, 0.5)
    f.Position = UDim2.fromScale(u, v)
    f.Size = UDim2.fromOffset(size, size)
    f.BackgroundColor3 = color
    f.BorderSizePixel = 0
    f.Text = text or ""
    f.ZIndex = z or 4
    f.Parent = parent
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0.5, 0)
    c.Parent = f
    local s = Instance.new("UIStroke")
    s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    s.Parent = f
    -- 12-04 用户「目前游戏ui ai感卡通感很强」：据点原来是实心的队色圆 + 白色最粗的字（像玩具按钮）——
    --   改成一个细圈、里面淡淡一层队色、字和圈同色（战雷地图上的据点也是圈里一个字母）。
    --   别处照旧只改 BackgroundColor3（G.mapRefresh 按归属换色）：圈和字跟着它走
    f.BackgroundTransparency = 0.78
    f.TextScaled = false
    f.TextSize = math.max(9, math.floor(size * 0.66))
    f.Font = Enum.Font.Roboto
    f.TextStrokeTransparency, f.TextStrokeColor3 = 0.55, Color3.new(0, 0, 0)
    s.Thickness, s.Transparency = 1.5, 0.05
    local function paint()
      local col = f.BackgroundColor3
      s.Color = col
      f.TextColor3 = col:Lerp(Color3.new(1, 1, 1), 0.35)
    end
    paint()
    f:GetPropertyChangedSignal("BackgroundColor3"):Connect(paint)
    return f
  end
  G.mapDot = dot

  -- 据点、舰队、海滩（换地图时 drawMarks 重摆）
  local pointDots = {}
  local mapMarks = {}
  local bridgeMarks = {}   -- [桥的编号] = 那一道（赤桥雪谷）
  local function syncBridges()
    if next(bridgeMarks) == nil then return end
    local down, hp = {}, {}
    local sd, sh = workspace:GetAttribute("VpBridgeDown"), workspace:GetAttribute("VpBridgeHp")
    if type(sd) == "string" then for n in string.gmatch(sd, "%d+") do down[tonumber(n)] = true end end
    if type(sh) == "string" then
      local i = 0
      for n in string.gmatch(sh, "%d+") do i += 1 hp[i] = tonumber(n) end
    end
    for i, f in pairs(bridgeMarks) do
      local gap = f:FindFirstChild("Gap")
      if down[i] then
        f.BackgroundColor3 = RGB(226, 54, 40)
        if gap then gap.Visible = true end
      else
        local k = math.clamp((hp[i] or 100) / 100, 0, 1)   -- 挨了炸：从白往橙黄偏
        f.BackgroundColor3 = RGB(236, 236, 230):Lerp(RGB(240, 150, 60), 1 - k)
        if gap then gap.Visible = false end
      end
    end
  end
  workspace:GetAttributeChangedSignal("VpBridgeDown"):Connect(syncBridges)
  workspace:GetAttributeChangedSignal("VpBridgeHp"):Connect(syncBridges)
  G.mapBridgeMarks = bridgeMarks   -- 测试用
  local function drawMarks()
  for _, f in ipairs(mapMarks) do f:Destroy() end
  table.clear(mapMarks)
  table.clear(pointDots)
  table.clear(fleetMarks)
  for _, p in ipairs(Map.POINTS) do
    local u, v = toUV(p.x, p.z)
    pointDots[p.id] = dot(marks, u, v, 18, Config.Teams.def.color, p.id, 5)
    table.insert(mapMarks, pointDots[p.id])
  end
  -- 舰队、机场岛（小灰块）
  for _, s in ipairs(Map.FLEET) do
    local u, v = toUV(s.x, s.z)
    local f = Instance.new("Frame")
    f.AnchorPoint = Vector2.new(0.5, 0.5)
    f.Position = UDim2.fromScale(u, v)
    f.Size = UDim2.fromScale((s.kind == "lst") and 0.006 or 0.009, (s.kind == "carrier") and 0.1 or 0.07)
    f.Size = UDim2.fromScale(0.012, (s.kind == "carrier") and 0.09 or ((s.kind == "lhd") and 0.07 or 0.045))
    f.BackgroundColor3 = (theme == "radar") and RGB(50, 110, 70) or RGB(120, 126, 132)
    f.BorderSizePixel = 0
    f.ZIndex = 2
    f.Parent = marks
    table.insert(fleetMarks, f)
    table.insert(mapMarks, f)
  end
  -- 赤桥雪谷（12-19）：三座桥（白色的一道；被炸断了变红、中间断开——workspace 属性 VpBridgeDown / VpBridgeHp，服务器 VermilionBuild）、
  --   两处浅滩（沙色的虚线）、两边各两处出生区（队色的小方框）
  table.clear(bridgeMarks)
  for _, b in ipairs(Map.BRIDGES or {}) do
    local u0, v = toUV(b.x - b.hx, b.z)
    local u1 = toUV(b.x + b.hx, b.z)
    local f = Instance.new("Frame")
    f.Name = "Bridge_" .. b.id
    f.AnchorPoint = Vector2.new(0, 0.5)
    f.Position = UDim2.fromScale(u0, v)
    f.Size = UDim2.new(u1 - u0, 0, 0, 3)
    f.BackgroundColor3 = RGB(236, 236, 230)
    f.BorderSizePixel = 0
    f.ZIndex = 3
    f.Parent = marks
    local gap = Instance.new("Frame")   -- 断了：中间一截露出河
    gap.Name = "Gap"
    gap.AnchorPoint = Vector2.new(0.5, 0.5)
    gap.Position = UDim2.fromScale(0.5, 0.5)
    gap.Size = UDim2.new(0.34, 0, 1, 2)
    gap.BackgroundColor3 = RGB(40, 92, 100)
    gap.BorderSizePixel = 0
    gap.Visible = false
    gap.ZIndex = 3
    gap.Parent = f
    bridgeMarks[b.i] = f
    table.insert(mapMarks, f)
  end
  for _, fd in ipairs(Map.FORDS or {}) do
    local u0, v = toUV(fd.x - fd.hx, fd.z)
    local u1 = toUV(fd.x + fd.hx, fd.z)
    for k = 0, 2 do
      local f = Instance.new("Frame")
      f.Name = "Ford"
      f.AnchorPoint = Vector2.new(0, 0.5)
      f.Position = UDim2.fromScale(u0 + (u1 - u0) * (k * 0.36 + 0.04), v)
      f.Size = UDim2.new((u1 - u0) * 0.22, 0, 0, 2)
      f.BackgroundColor3 = RGB(222, 204, 160)
      f.BorderSizePixel = 0
      f.ZIndex = 3
      f.Parent = marks
      table.insert(mapMarks, f)
    end
  end
  if Map.PADS and Map.BASES then
    for _, side in ipairs({ "atk", "def" }) do
      local B = Map.BASES[side]
      for _, Zn in ipairs(B and B.zones or {}) do
        local r = Zn.rect
        if r then
          local u0, v0 = toUV(r.x0, r.z0)
          local u1, v1 = toUV(r.x1, r.z1)
          local f = Instance.new("Frame")
          f.Name = "Zone_" .. side .. "_" .. tostring(Zn.id)
          f.Position = UDim2.fromScale(u0, v0)
          f.Size = UDim2.fromScale(u1 - u0, v1 - v0)
          f.BackgroundColor3 = Config.Teams[side].color
          f.BackgroundTransparency = 0.72
          f.BorderSizePixel = 0
          f.ZIndex = 3
          f.Parent = marks
          local st = Instance.new("UIStroke")
          st.Color, st.Thickness, st.Transparency = Config.Teams[side].color, 1.5, 0.1
          st.Parent = f
          table.insert(mapMarks, f)
        end
      end
    end
  end
  syncBridges()
  -- 海滩：彩色短线
  for _, b in ipairs(Map.BEACHES) do
    local u0, v = toUV(b.x0, b.z)
    local u1 = toUV(b.x1, b.z)
    local f = Instance.new("Frame")
    f.AnchorPoint = Vector2.new(0, 0.5)
    f.Position = UDim2.fromScale(u0, v)
    f.Size = UDim2.new(u1 - u0, 0, 0, 4)
    f.BackgroundColor3 = b.color
    f.BorderSizePixel = 0
    f.ZIndex = 2
    f.Parent = marks
    table.insert(mapMarks, f)
  end
  end
  drawMarks()

  ---------------------------------------------------------------- 卫星图（用户 11-19：右上角小地图显示内容更精细、颜色更暗淡、更拟真）
  --   有 EditableImage（游戏设置 → 安全里打开 Mesh / Image API）就照 MapPaint 一个像素一个像素画：
  --   · 整张图一张 512 × 512 的底图（开局在后台画，每帧最多 3 毫秒，一行一行写上去），画完把色块、路线藏起来；
  --   · 小地图跟着人的时候（Hud.lua 每帧调 G.mapFocus），身边再画细节块（电脑 128 × 128 像素一块、800 格见方，每像素 6.25 格；
  --     触屏 80 × 80，每像素 10 格）：近的先画，全是深海的不画（底图就够了），最多留 36 块（最久没用的先扔）
  --   用不了 EditableImage 就照旧是色块（暗淡的那套配色）
  local AS = game:GetService("AssetService")
  local UIS = game:GetService("UserInputService")
  local Paint = require(RS:WaitForChild("MapPaint"))
  local imgOK = nil   -- nil 还没试、true 能用、false 用不了
  local function newImage(n)
    if imgOK == false then return nil end
    local ok, img = pcall(function() return AS:CreateEditableImage({ Size = Vector2.new(n, n) }) end)
    imgOK = (ok and img ~= nil) and true or false
    return imgOK and img or nil
  end
  local function satLabel(img, u0, v0, us, z)
    local l = Instance.new("ImageLabel")
    l.Name = "Sat"
    l.BackgroundTransparency = 1
    l.BorderSizePixel = 0
    l.Position = UDim2.fromScale(u0, v0)
    l.Size = UDim2.fromScale(us, us)
    l.ZIndex = z
    local ok = pcall(function() l.ImageContent = Content.fromObject(img) end)
    if not ok then
      l:Destroy()
      return nil
    end
    l.Parent = land
    return l
  end
  local BUDGET = 0.003
  local satReady = false
  -- 一块图一行一行画（每帧画到 BUDGET 为止），每行画完写进 EditableImage（没画到的行是透明的：底下的底图、色块照样看得到）
  local function paintInto(img, P, alive)
    local row = buffer.create(P.w * 4)
    local t0 = os.clock()
    for r = 0, P.h - 1 do
      if alive and not alive() then return false end
      Paint.paint(Map, P, r, r + 1, row)
      local ok = pcall(function() img:WritePixelsBuffer(Vector2.new(0, r), Vector2.new(P.w, 1), row) end)
      if not ok then return false end
      if os.clock() - t0 > BUDGET then
        task.wait()
        t0 = os.clock()
      end
    end
    return true
  end
  local baseLab = nil
  local baseInfo = {}    -- [底图的 ImageLabel] = { lab, img, key = 地图|范围, done = 画完了 }
  local baseCache = {}   -- [地图|范围] = 同上（画完了、换走时藏起来的）
  local satGen = 0
  -- 提前烘好的卫星图（用户 11-29「Studio 可以运行小地图，但是进游戏小地图就会变成紫色黑色的色块」）：上线的游戏里 EditableImage 要实名 +
  --   游戏设置 → 安全里开「允许网格 / 图像 API」，客户端还有内存上限（Studio 都没有），画不出来就是紫黑的错误贴图。
  --   雪山的卫星图用同一套 MapPaint 提前烘成 4 × 4 张 1024² 的图（tools/snow/minimap_bake.lua → tools/snow/minimap.py → models/snow/minimap.glb，
  --   每像素约 4.5 格，比现画的细节块还细），Studio「导入 3D」时上传成普通图片（块叫 N_msat<行><列>__Body，Imports.lua 收进 Imported.Scenery）；
  --   这里读出贴图编号，用普通 ImageLabel 显示，不用 EditableImage。导入了就一直用它（Studio 里也是）；
  --   没导入：Studio 照旧现画（EditableImage），上线的游戏里只用色块（不再冒出紫黑块），输出窗口提示去导入 minimap.glb
  --   12-19《赤桥雪谷》（用户「小地图你直接用这个就行」）：codex 那张 4096² 的地表图切成 4 × 4 张（tools/vermilion/build.py minimap →
  --   models/vermilion/vermilion_map.glb，块叫 N_vpsat<行><列>__Body），正好盖谷地 ±5600（box：这张图盖的那一块；开飞机时地图范围
  --   是整片雪山，图只铺在中间那一块，四周照高度分档的色块）
  local BAKED = { snow = { prefix = "msat", n = 4 }, vermilion = { prefix = "vpsat", n = 4, box = { x0 = -5600, z0 = -5600, x1 = 5600, z1 = 5600 } } }
  local tiles, nTiles = {}, 0   -- 细节块（现画的）：[键] = { img, lab, used, sea }
  local queue = {}              -- [键] = { tx, tz }
  local baked = nil   -- 用着烘好的图时：{ labs = { ImageLabel… } }
  local isStudio = false
  pcall(function() isStudio = game:GetService("RunService"):IsStudio() end)
  local function bakedTex(key)
    local imp = RS:FindFirstChild("Imported")
    local sc = imp and imp:FindFirstChild("Scenery")
    local f = sc and sc:FindFirstChild(key)
    local p = f and f:FindFirstChildWhichIsA("BasePart")
    if not p then return nil end
    local id = nil
    local sa = p:FindFirstChildOfClass("SurfaceAppearance")
    if sa then
      pcall(function() id = sa.ColorMap end)
      if (id or "") == "" then pcall(function() id = sa.ColorMapContent.Uri end) end
    end
    if (id or "") == "" and p:IsA("MeshPart") then
      pcall(function() id = p.TextureID end)
      if (id or "") == "" then pcall(function() id = p.TextureContent.Uri end) end
    end
    if (id or "") == "" then return nil end
    return id
  end
  local function clearBaked()
    if not baked then return end
    for _, l in ipairs(baked.labs) do l:Destroy() end
    baked = nil
  end
  -- 12-19 晚：赤桥雪谷用 codex 的工程时（单个地点文件，打开就能玩、不导入模型），那张地表图存在 ReplicatedStorage.VP_Source.Minimap 里
  --   （Base64 + Zstd，存法同 codex 别的内嵌数据；tools/vermilion/codex_place.py 放进去的：4 × 4 张 256² 的 RGBA）。
  --   没导入 vermilion_map.glb 时，Studio 里解出来现做 16 张 EditableImage 铺上——同导入的那 16 张图一个摆法。
  --   上线的游戏里不这么做（EditableImage 在那边画出来是紫黑块，见上）：那边照旧要导入 vermilion_map.glb
  local emb = { tried = false, list = nil }
  local function embedded(B)
    if Map.id ~= "vermilion" or not isStudio then return nil end
    if emb.tried then return emb.list end
    emb.tried = true
    local ok, list = pcall(function()
      local src = RS:FindFirstChild("VP_Source")
      local v = src and src:FindFirstChild("Minimap")
      if not v then return nil end
      local enc
      if v:IsA("StringValue") then
        enc = v.Value
      else
        local segs = {}
        for _, p in ipairs(v:GetChildren()) do segs[tonumber(p.Name)] = p.Value end
        enc = table.concat(segs)
      end
      local ES = game:GetService("EncodingService")
      local raw = ES:DecompressBuffer(ES:Base64Decode(buffer.fromstring(enc)), Enum.CompressionAlgorithm.Zstd)
      if buffer.readstring(raw, 0, 4) ~= "VPMM" then error("VP_Source.Minimap 的开头不对") end
      local n, px = buffer.readu16(raw, 4), buffer.readu16(raw, 6)
      if n ~= B.n or buffer.len(raw) ~= 8 + n * n * px * px * 4 then error("VP_Source.Minimap 的大小不对") end
      local out = {}
      for r = 0, n - 1 do
        for c = 0, n - 1 do
          local img = AS:CreateEditableImage({ Size = Vector2.new(px, px) })
          local b = buffer.create(px * px * 4)
          buffer.copy(b, 0, raw, 8 + (r * n + c) * px * px * 4, px * px * 4)
          img:WritePixelsBuffer(Vector2.zero, Vector2.new(px, px), b)
          out[#out + 1] = { r = r, c = c, img = img }
        end
      end
      return out
    end)
    emb.list = (ok and list) or nil
    return emb.list
  end
  -- 这张图有没有烘好的、导入了没有：全齐了就铺上（返回 true），少一张都不用
  local function useBaked()
    local B = BAKED[Map.id or ""]
    if not B then return false end
    local ids = {}
    for r = 0, B.n - 1 do
      for c = 0, B.n - 1 do
        local id = ids and bakedTex(B.prefix .. r .. c)
        if not id then ids = nil break end
        ids[#ids + 1] = { r = r, c = c, id = id }
      end
      if not ids then break end
    end
    if not ids then   -- 没导入：内嵌的那一份（只有赤桥雪谷用 codex 的工程时有）
      ids = embedded(B)
      if not ids then return false end
    end
    clearBaked()
    baked = { labs = {} }
    -- 图盖的那一块在现在的地图范围里占哪（没写 box 的：整张地图）
    local u0, v0, du, dv = 0, 0, 1 / B.n, 1 / B.n
    local whole = true
    if B.box then
      local a0, b0 = toUV(B.box.x0, B.box.z0)
      local a1, b1 = toUV(B.box.x1, B.box.z1)
      u0, v0, du, dv = a0, b0, (a1 - a0) / B.n, (b1 - b0) / B.n
      whole = a0 <= 0.001 and b0 <= 0.001 and a1 >= 0.999 and b1 >= 0.999
    end
    for _, t in ipairs(ids) do
      local l = Instance.new("ImageLabel")
      l.Name = "SatBaked"
      l.BackgroundTransparency = 1
      l.BorderSizePixel = 0
      if t.id then l.Image = t.id else pcall(function() l.ImageContent = Content.fromObject(t.img) end) end
      l.Position = UDim2.fromScale(u0 + t.c * du, v0 + t.r * dv)
      l.Size = UDim2.fromScale(du * 1.002, dv * 1.002)   -- 多出一丝：块和块之间不露缝
      l.ZIndex = 1
      l.Parent = land
      table.insert(baked.labs, l)
    end
    baked.whole = whole
    -- 现画的（Studio 里先画上的底图、细节块）收起来
    if baseLab then baseLab:Destroy() baseLab = nil end
    for k, e in pairs(baseCache) do   -- 现画过、留着的底图也不要了
      baseCache[k] = nil
      e.lab:Destroy()
      pcall(function() e.img:Destroy() end)
    end
    table.clear(baseInfo)
    for key0, t in pairs(tiles) do
      if t.lab then t.lab:Destroy() end
      if t.img then pcall(function() t.img:Destroy() end) end
      tiles[key0] = nil
    end
    nTiles = 0
    table.clear(queue)
    satReady = true
    bands.Visible = not baked.whole   -- 图没盖满（开飞机看整片雪山）：四周的色块留着
    return true
  end
  G.mapSatBaked = function() return baked ~= nil end   -- 测试用
  G.mapSatEmbedded = function() return emb.list ~= nil end
  local warnedBaked = false
  local function startSat(delay)
    satGen += 1
    local my = satGen
    satReady = false
    bands.Visible = true
    clearBaked()
    -- 画好的底图按「哪张图 + 哪个范围」留着（12-02 卡顿排查：上飞机地图范围换成整张大图、下飞机换回交战区，原来每换一次
    --   512 × 512 的底图就从头算一遍）：换走时藏起来，换回来直接用；换了别的地图的扔掉
    local want = tostring(Map.id) .. "|" .. (airView and "air" or "ui")
    if baseLab then
      local e = baseInfo[baseLab]
      if e and e.done and e.key ~= want then
        baseLab.Visible = false
        baseCache[e.key] = e
      else
        baseInfo[baseLab] = nil
        local oi = e and e.img
        baseLab:Destroy()
        if oi then pcall(function() oi:Destroy() end) end
      end
      baseLab = nil
    end
    for k, e in pairs(baseCache) do
      if string.sub(k, 1, #tostring(Map.id) + 1) ~= tostring(Map.id) .. "|" then
        baseCache[k] = nil
        baseInfo[e.lab] = nil
        e.lab:Destroy()
        pcall(function() e.img:Destroy() end)
      end
    end
    task.spawn(function()
      task.wait(delay or 1)   -- 开局别的先跑
      if my ~= satGen then return end
      if useBaked() then return end
      local hit = isStudio and baseCache[want]
      if hit then   -- 这个范围画过：拿出来用
        baseCache[want] = nil
        baseLab = hit.lab
        baseLab.Visible = true
        baseInfo[baseLab] = hit
        satReady = true
        bands.Visible = false
        return
      end
      -- 导入的块可能还在往下传（进服头几秒）：一边等一边照旧（Studio 现画、上线的游戏是色块），等到了换上
      task.spawn(function()
        for _ = 1, 60 do
          task.wait(3)
          if my ~= satGen or baked then return end
          if useBaked() then return end
        end
        if not baked and BAKED[Map.id or ""] and not warnedBaked then
          warnedBaked = true
          warn("[全面大战场] 小地图的卫星图还没导入：Studio「导入 3D」导入 " .. ((Map.id == "vermilion") and "models/vermilion/vermilion_map.glb" or "models/snow/minimap.glb")
            .. "（16 张图），上线的游戏里才有卫星图（没导入只有色块）")
        end
      end)
      if not isStudio then return end   -- 上线的游戏不现画（EditableImage 画不出来就是紫黑块）
      local NB = 512
      local img = newImage(NB)
      local lab = img and satLabel(img, 0, 0, 1, 1)
      if not lab then
        imgOK = false
        return
      end
      baseLab = lab
      local e = { lab = lab, img = img, key = want, done = false }
      baseInfo[lab] = e
      if paintInto(img, { x0 = X0, z0 = Z0, step = SPAN / NB, w = NB, h = NB, detail = false, exag = 2.6 }, function() return my == satGen and not baked end) and not baked then
        e.done = true
        satReady = true
        bands.Visible = false
      end
    end)
  end
  startSat(1)
  -- 细节块
  local touch = UIS.TouchEnabled and not UIS.KeyboardEnabled
  local TPX = touch and 80 or 128
  local TILE = 800
  local focusX, focusZ = nil, nil
  local function key(tx, tz) return tx * 100000 + tz end
  -- 细节块画多细（12-02 卡顿排查：开喷气机时小地图半边 9000 格，一块 800 格在 216 像素的小地图上只有十来个像素，
  --   原来照样按 128 × 128 一个像素一个像素算——飞着几乎每帧都在用满 3 毫秒画看不出来的细节）：
  --   按这一块在屏幕上有多大算（× 3：高分屏两倍、界面缩放再留一半余量），取 32 / 64 / 128（触屏最多 80）——屏幕上看着一样细；
  --   之后放大了（下了飞机、开坦克）粗的那块按细的重画一遍（画好了再换上，换之前照旧显示粗的）
  local function wantPx(radius, msPx)
    local disp = TILE / (2 * math.max(radius or 600, 1)) * (msPx or 216) * 3
    if disp <= 32 then return 32 end
    if disp <= 64 then return 64 end
    return TPX
  end
  function G.mapFocus(x, z, radius, msPx)
    if not satReady or baked then return end   -- 用着烘好的图：不用现画细节块
    focusX, focusZ = x, z
    local px = math.min(wantPx(radius, msPx), TPX)
    local R = math.min((radius or 600) * 1.5, TILE * 2.5)
    local now = os.clock()
    for tz = math.floor((z - R - Z0) / TILE), math.floor((z + R - Z0) / TILE) do
      for tx = math.floor((x - R - X0) / TILE), math.floor((x + R - X0) / TILE) do
        local k = key(tx, tz)
        local t = tiles[k]
        local q = queue[k]
        if t then
          t.used = now
          if not t.sea and (t.px or TPX) < px then   -- 画粗了：按现在要的细重画
            if not q then queue[k] = { tx = tx, tz = tz, px = px } elseif q.px < px then q.px = px end
          end
        elseif not q then queue[k] = { tx = tx, tz = tz, px = px }
        elseif q.px < px then q.px = px end
      end
    end
  end
  G.mapSatState = function() return imgOK, satReady, nTiles end   -- 测试用
  G.mapTilePx = function(x, z)   -- 测试用：这一点所在的细节块画了多细（没有 nil）
    local t = tiles[key(math.floor((x - X0) / TILE), math.floor((z - Z0) / TILE))]
    return t and t.px or nil
  end
  task.spawn(function()
    while true do
      local pick, pk, best = nil, nil, math.huge
      if focusX then
        for k, q in pairs(queue) do
          local cx, cz = X0 + (q.tx + 0.5) * TILE, Z0 + (q.tz + 0.5) * TILE
          local d = (cx - focusX) ^ 2 + (cz - focusZ) ^ 2
          if d > (TILE * 3.5) ^ 2 then queue[k] = nil   -- 走远了：不画了
          elseif d < best then pick, pk, best = q, k, d end
        end
      end
      if not pick then
        task.wait(0.25)
      else
        queue[pk] = nil
        local x0, z0 = X0 + pick.tx * TILE, Z0 + pick.tz * TILE
        local px = math.min(pick.px or TPX, TPX)
        local cur = tiles[pk]
        if cur and not cur.sea and cur.img and (cur.px or TPX) < px then
          -- 粗的换细的：另画一张（不显示），画完了再换上；画的时候这块被扔了 / 换了图就作罢
          local img = newImage(px)
          if img then
            local done = paintInto(img, { x0 = x0, z0 = z0, step = TILE / px, w = px, h = px, detail = true, exag = 1.5 }, function() return tiles[pk] == cur end)
            local u0, v0 = toUV(x0, z0)
            local lab = (done and tiles[pk] == cur) and satLabel(img, u0, v0, TILE / SPAN, 2) or nil
            if lab then
              cur.lab:Destroy()
              local oi = cur.img
              pcall(function() oi:Destroy() end)
              cur.img, cur.lab, cur.px = img, lab, px
            else
              pcall(function() img:Destroy() end)
            end
          end
        elseif cur then
          -- 已经有了（排队的时候按更细的要了、后来又不用那么细了）：不用再画
        elseif not Paint.hasLand(Map, x0, z0, TILE) then
          tiles[pk] = { sea = true, used = os.clock() }
        else
          -- 太多了：扔掉最久没用的那块
          if nTiles >= 36 then
            local old, ok2, ot = nil, nil, math.huge
            for k, t in pairs(tiles) do
              if not t.sea and t.used < ot then old, ok2, ot = t, k, t.used end
            end
            if old then
              old.lab:Destroy()
              pcall(function() old.img:Destroy() end)
              tiles[ok2] = nil
              nTiles -= 1
            end
          end
          local img = newImage(px)
          local u0, v0 = toUV(x0, z0)
          local lab = img and satLabel(img, u0, v0, TILE / SPAN, 2)
          if lab then
            local t = { img = img, lab = lab, used = os.clock(), px = px }
            tiles[pk] = t
            nTiles += 1
            paintInto(img, { x0 = x0, z0 = z0, step = TILE / px, w = px, h = px, detail = true, exag = 1.5 }, function() return tiles[pk] == t end)
          end
        end
        task.wait()
      end
    end
  end)

  -- 自己（箭头）、被标记的敌人（红点）
  local me = dot(marks, 0.5, 0.5, 10, RGB(255, 255, 255), "", 7)
  me.Visible = false
  local spotDots = {}

  function G.mapRefresh(S)
    if S and S.points then
      -- ⑱ 每局换任务：这一局不用的据点服务器不发——地图上的点也藏起来
      local inS = {}
      for _, s in ipairs(S.points) do inS[s.id] = true end
      for id, d in pairs(pointDots) do d.Visible = inS[id] == true end
      for _, s in ipairs(S.points) do
        local d = pointDots[s.id]
        if d then
          local col
          -- 据点颜色按看的人算：自己这边绿、对面红、中立灰（统一外观 docs/style.md）
          local TH = G.Theme
          local cA, cD, N0 = TH.side("atk"), TH.side("def"), TH.C.NEUTRAL
          if S.mode == "conquest" then   -- 征服：中立灰，往哪边推就往那边的颜色渐变
            local c = s.cap or 0
            col = (c >= 0) and N0:Lerp(cA, c) or N0:Lerp(cD, -c)
          else
            col = (s.owner == "atk" and cA) or (s.owner == "def" and cD) or N0
            if s.owner == "def" and s.prog > 0 then col = col:Lerp(cA, s.prog) end
          end
          d.BackgroundColor3 = col
        end
      end
    end
  end

  function G.mapSpots(list)
    for _, d in ipairs(spotDots) do d:Destroy() end
    spotDots = {}
    for _, p in ipairs(list or {}) do
      local u, v = toUV(p.X, p.Z)
      table.insert(spotDots, dot(marks, u, v, 8, RGB(255, 50, 40), "", 6))
    end
  end

  function G.stepMap()
    local char = player.Character
    local hrp = char and char:FindFirstChild("HumanoidRootPart")
    if hrp and root.Parent then
      local u, v = toUV(hrp.Position.X, hrp.Position.Z)
      me.Position = UDim2.fromScale(u, v)
      me.Visible = true
    else
      me.Visible = false
    end
  end

  -- 交战区的界（12-06，用户「交战区有点小 衔接有点不自然」，照战雷）：边上没有墙了，界只画在地图上——界外盖一层淡红、
  --   画一道道红色斜线（战雷小地图上的「红区」），界线一道红线。坦克看坦克的界（Map.ZONE）；开飞机看飞机的作战区（Map.PLAY），
  --   坦克那一块只描一圈细红框（看得出地面在哪打）
  local bounds = Instance.new("Frame")
  bounds.Name = "Bounds"
  bounds.BackgroundTransparency = 1
  bounds.Size = UDim2.fromScale(1, 1)
  bounds.ZIndex = 2
  bounds.Parent = root
  local OOB_FILL, OOB_LINE = RGB(150, 24, 18), RGB(226, 54, 40)
  local HATCH = 0.022   -- 斜线间隔（地图宽的几分之一）
  local function boxUV(A)
    local u0, v0 = toUV(-A, -A)
    local u1, v1 = toUV(A, A)
    return u0, v0, u1, v1
  end
  local function band(u0, v0, u1, v1)
    local bw, bh = u1 - u0, v1 - v0
    if bw <= 1e-4 or bh <= 1e-4 then return end
    local f = Instance.new("Frame")
    f.Name = "OobBand"
    f.BorderSizePixel = 0
    f.BackgroundColor3 = OOB_FILL
    f.BackgroundTransparency = 0.74
    f.ClipsDescendants = true
    f.Position = UDim2.fromScale(u0, v0)
    f.Size = UDim2.fromScale(bw, bh)
    f.ZIndex = 2
    f.Parent = bounds
    -- 45° 的斜线（x + y = c，c 每隔 HATCH 一条）：竖着的一根细条转 45°，长度够斜着穿过这一条
    local len = (bw + bh) * 1.5
    local c = HATCH * 0.5
    while c < bw + bh do
      local cx, cy = c - bh / 2, bh / 2
      local l = Instance.new("Frame")
      l.Name = "Hatch"
      l.BorderSizePixel = 0
      l.BackgroundColor3 = OOB_LINE
      l.BackgroundTransparency = 0.45
      l.AnchorPoint = Vector2.new(0.5, 0.5)
      l.Position = UDim2.fromScale(cx / bw, cy / bh)
      l.Size = UDim2.new(0, 1, len / bh, 0)
      l.Rotation = 45
      l.ZIndex = 2
      l.Parent = f
      c += HATCH
    end
  end
  local function outline(u0, v0, u1, v1, px, tr, name)
    for _, e in ipairs({ { u0, v0, u1 - u0, 0 }, { u0, v1, u1 - u0, 0 }, { u0, v0, 0, v1 - v0 }, { u1, v0, 0, v1 - v0 } }) do
      local l = Instance.new("Frame")
      l.Name = name or "OobEdge"
      l.BorderSizePixel = 0
      l.BackgroundColor3 = OOB_LINE
      l.BackgroundTransparency = tr
      l.AnchorPoint = Vector2.new(e[3] == 0 and 0.5 or 0, e[4] == 0 and 0.5 or 0)
      l.Position = UDim2.fromScale(e[1], e[2])
      l.Size = UDim2.new(e[3], (e[3] == 0) and px or 0, e[4], (e[4] == 0) and px or 0)
      l.ZIndex = 2
      l.Parent = bounds
    end
  end
  local function drawBounds()
    bounds:ClearAllChildren()
    local A = airView and Map.PLAY or Map.ZONE
    if not A then return end
    local u0, v0, u1, v1 = boxUV(A)
    if u0 > 0 or v0 > 0 or u1 < 1 or v1 < 1 then
      u0, v0, u1, v1 = math.max(0, u0), math.max(0, v0), math.min(1, u1), math.min(1, v1)
      band(0, 0, 1, v0)
      band(0, v1, 1, 1)
      band(0, v0, u0, v1)
      band(u1, v0, 1, v1)
      outline(u0, v0, u1, v1, 2, 0.05)
    end
    if airView and Map.ZONE then   -- 开飞机：坦克打的那一块描一圈细框
      local a0, b0, a1, b1 = boxUV(Map.ZONE)
      outline(a0, b0, a1, b1, 1, 0.3, "ZoneEdge")
    end
  end
  drawBounds()
  G.mapBounds = bounds   -- 测试用

  -- 放到某个界面里：size 是 UDim2，pos 位置
  function G.mapMount(parent, size, pos, anchor)
    root.Parent = parent
    root.Size = size
    root.Position = pos or UDim2.new()
    root.AnchorPoint = anchor or Vector2.new()
    return root, marks
  end
  G.mapRoot = root
  -- 配色：「map」部署界面的大地图（灰绿），「mini」右上的小地图（正常的地图颜色：深蓝的海、暗沙色海滩、暗绿的地），「radar」墨绿的雷达（不再用）
  function G.mapTheme(t)
    if t == theme then return end
    theme = t
    local radar, mini = t == "radar", t == "mini"
    root.BackgroundColor3 = bgCol(t)
    for f, b in pairs(landBand) do f.BackgroundColor3 = landCol(b) end
    for _, f in ipairs(roads) do f.BackgroundColor3 = radar and RGB(70, 150, 90) or (mini and RGB(122, 110, 90) or RGB(150, 140, 116)) end
    for _, f in ipairs(fleetMarks) do f.BackgroundColor3 = radar and RGB(50, 110, 70) or (mini and RGB(128, 132, 136) or RGB(120, 126, 132)) end
    for _, g in ipairs(root:GetChildren()) do
      if g.Name == "Grid" then
        g.BackgroundColor3 = radar and RGB(80, 255, 140) or Color3.new(1, 1, 1)
        g.BackgroundTransparency = radar and 0.9 or (mini and 0.9 or 0.93)
      end
    end
  end
  G.mapThemeNow = function() return theme end   -- 测试用
  -- 换了地图（选地图界面选了沙漠，init.client.lua 的 G.onMap）：范围、色块、据点、卫星图都重来
  local function rebuildAll()
    extent()
    snowPalette()
    for k, t in pairs(tiles) do
      if t.lab then t.lab:Destroy() end
      if t.img then pcall(function() t.img:Destroy() end) end
      tiles[k] = nil
    end
    nTiles = 0
    table.clear(queue)
    drawBase()
    drawMarks()
    drawBounds()
    startSat(0.2)
  end
  if G.onMap then G.onMap(rebuildAll) end
  -- 上了飞机 / 下了飞机：地图范围在整张图和坦克那一块之间换
  game:GetService("RunService").Heartbeat:Connect(function()
    local want = (G.fly ~= nil) and Map.AIRBOX ~= nil
    if G.mapAirTest ~= nil then want = G.mapAirTest and Map.AIRBOX ~= nil end   -- 测试用：不出飞机也能换范围
    if want ~= airView then
      airView = want
      rebuildAll()
    end
  end)
  G.mapAirView = function() return airView end   -- 测试用
end

return MapUI

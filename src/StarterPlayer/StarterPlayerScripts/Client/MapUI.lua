--!native
--!optimize 2
-- 全面大战场——地图界面：小地图、B 键大地图、选车上场那一页是同一张图（换父级、改大小，里面都按比例摆）
--   · 底图（12-27 重画）：照地形高度算出明暗的浮雕（ReplicatedStorage/MapRelief.lua），一行行带渐变的色条拼成。
--     不用 EditableImage——上线的游戏里画不出来（紫黑块）；现在 Studio 和上线的游戏看到的是同一张，也不用边走边画细节块了
--   · 赤桥雪谷有现成的卫星图（导入以后，或者 Studio 里解内嵌的那一份）：盖在浮雕上面
--   · 上面标着：据点、出生区、桥、自己、被侦察到的敌人、交战区的界
local RS = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local MapUI = {}

function MapUI.init(G)
  local Map = require(RS:WaitForChild("Map"))
  local Config = G.Config
  local player = Players.LocalPlayer
  local RGB = Color3.fromRGB
  local K, TH = G.Kit, G.Theme
  local Relief = require(RS:WaitForChild("MapRelief"))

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
  root.BorderSizePixel = 0
  root.ClipsDescendants = true
  root.SizeConstraint = Enum.SizeConstraint.RelativeYY
  local function layer(name, z, parent)
    local f = Instance.new("Frame")
    f.Name = name
    f.BackgroundTransparency = 1
    f.Size = UDim2.fromScale(1, 1)
    f.ZIndex = z
    f.Parent = parent or root
    return f
  end
  local land = layer("Land", 1)
  local relief = layer("Relief", 1, land)   -- 浮雕底图（盖满整张的卫星图到了以后收起来）
  local roadsL = layer("Roads", 2, land)
  local rocksL = layer("Rocks", 2, land)
  local marks = layer("Marks", 3)
  local theme = "map"   -- map = 大地图、选车上场那页；mini = 右下角的小地图

  ---------------------------------------------------------------- 浮雕底图
  local ROWS, SEGS = Relief.ROWS, Relief.SEGS
  local base, blend = {}, nil   -- [行 × 段] = { f, g }；blend = 大地图上叠的那层过渡
  local WHITE = Color3.new(1, 1, 1)
  local function strip(cls, name, r, s)
    local f = Instance.new(cls)
    f.Name = name
    f.BorderSizePixel = 0
    f.Position = UDim2.fromScale((s - 1) / SEGS, r / ROWS)
    f.Size = UDim2.new(1 / SEGS, 1, 1 / ROWS, 1)   -- 多出一像素：条和条之间不露缝
    f.Visible = false
    local g = Instance.new("UIGradient")
    g.Parent = f
    return { f = f, g = g }
  end
  for r = 0, ROWS - 1 do
    for s = 1, SEGS do
      local e = strip("Frame", "Strip", r, s)
      e.f.BackgroundColor3 = WHITE
      e.f.Parent = relief
      base[#base + 1] = e
    end
  end
  -- 大地图上一行有八九像素高，光一行一个颜色看得出台阶：再叠一层图，颜色是下一行的、从上到下由透明到不透明，两行之间就接上了。
  --   透明度用 Roblox 自带的 gradient.png 里那一段斜坡（没有这张图也只是有台阶）；小地图上一行两三像素，不叠
  local function buildBlend()
    if blend then return end
    blend = {}
    for r = 0, ROWS - 1 do
      for s = 1, SEGS do
        local e = strip("ImageLabel", "Blend", r, s)
        e.f.BackgroundTransparency = 1
        e.f.Image = K.TX.band
        e.f.ImageRectOffset, e.f.ImageRectSize = Vector2.new(200, 63), Vector2.new(112, 191)
        e.f.Size = UDim2.new(1 / SEGS, 1, 1 / ROWS, 0)
        e.f.ZIndex = 2
        e.f.Parent = relief
        blend[#blend + 1] = e
      end
    end
  end
  local shownRows = nil   -- 现在铺着的那一份颜色
  local function paintBlend()
    if theme ~= "map" or not shownRows then
      if blend then for _, e in ipairs(blend) do e.f.Visible = false end end
      return
    end
    buildBlend()
    for i, e in ipairs(blend) do
      local r, s = (i - 1) // SEGS, (i - 1) % SEGS + 1
      e.g.Color = shownRows[r + 1][s]
      e.f.Visible = true
    end
  end
  local function paintRelief(rows)
    shownRows = rows
    for i, e in ipairs(base) do
      if rows then e.g.Color = rows[(i - 1) // SEGS][(i - 1) % SEGS + 1] end
      e.f.Visible = rows ~= nil
    end
    paintBlend()
  end
  local cache = {}   -- [地图|范围] = 算好的颜色：上飞机、下飞机换范围时不重算
  local gen = 0      -- 换了地图 / 范围：旧的那轮算到一半就停
  local function drawBase()
    gen += 1
    local my = gen
    local pal = Relief.pal(Map, airView)
    root.BackgroundColor3 = pal.mean
    local id = tostring(Map.id)
    for k in pairs(cache) do
      if string.sub(k, 1, #id + 1) ~= id .. "|" then cache[k] = nil end
    end
    local want = id .. (airView and "|air" or "|ui")
    paintRelief(cache[want])
    if cache[want] then return end
    local x0, z0, span = X0, Z0, SPAN
    task.spawn(function()
      local t0 = os.clock()
      local rows = Relief.rows(Map, x0, z0, span, pal, function()   -- 每帧最多两毫秒
        if os.clock() - t0 > 0.002 then
          task.wait()
          t0 = os.clock()
        end
        return my == gen
      end)
      if rows and my == gen then
        cache[want] = rows
        paintRelief(rows)
      end
    end)
  end
  G.mapReliefState = function() return shownRows ~= nil, #base, blend and #blend or 0 end   -- 测试用

  -- 路（雾冠河谷）、大石头（阿哈加尔：战区里最大的一百来块，看得出哪里有掩体；只画在大地图上，小地图上不到一像素）
  local function drawRoads()
    roadsL:ClearAllChildren()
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
          f.BackgroundColor3, f.BackgroundTransparency = RGB(178, 164, 132), 0.3
          f.AnchorPoint = Vector2.new(0.5, 0.5)
          f.Position = UDim2.fromScale((u0 + u1) / 2, (v0 + v1) / 2)
          f.Size = UDim2.new(len * 1.04, 0, 0.0012, 1)
          f.Rotation = math.deg(math.atan2(v1 - v0, u1 - u0))
          f.Parent = roadsL
        end
      end
    end
  end
  local rocksFor = nil
  local function drawRocks()
    rocksL.Visible = theme == "map" and not airView
    if not rocksL.Visible or rocksFor == Map.id then return end
    rocksFor = Map.id
    rocksL:ClearAllChildren()
    local list = {}
    for _, q in ipairs(Map.ROCKS or {}) do
      if (q.r or 0) >= 26 and q.x > X0 and q.x < X1 and q.z > Z0 and q.z < Z1 then list[#list + 1] = q end
    end
    table.sort(list, function(a, b) return a.r > b.r end)
    for i = 1, math.min(#list, 120) do
      local q = list[i]
      local u, v = toUV(q.x, q.z)
      local d = q.r * 1.7 / SPAN
      local f = Instance.new("Frame")
      f.Name = "Rock"
      f.BorderSizePixel = 0
      f.AnchorPoint = Vector2.new(0.5, 0.5)
      f.Position = UDim2.fromScale(u, v)
      f.Size = UDim2.new(d, 1, d, 1)
      f.BackgroundColor3, f.BackgroundTransparency = RGB(58, 43, 31), 0.22
      TH.corner(f, 8)
      f.Parent = rocksL
    end
  end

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
    -- 一个细圈、里面淡淡一层同色；换色只改 BackgroundColor3，圈跟着它走
    f.BackgroundTransparency = 0.6
    f.TextSize = math.max(9, math.floor(size * 0.66))
    f.Font = Enum.Font.Roboto
    f.TextStrokeTransparency, f.TextStrokeColor3 = 0.55, Color3.new(0, 0, 0)
    s.Thickness, s.Transparency = 1.5, 0.05
    local function paint()
      local col = f.BackgroundColor3
      s.Color = col
      f.TextColor3 = col:Lerp(WHITE, 0.35)
    end
    paint()
    f:GetPropertyChangedSignal("BackgroundColor3"):Connect(paint)
    return f
  end
  G.mapDot = dot

  -- 据点、桥、浅滩、出生区（换地图时 drawMarks 重摆）
  local pointMarks = {}   -- [据点] = K.point（同比分条、世界里的标记一个样子）
  local mapMarks = {}
  -- 牌子多大跟着图走：小地图上 17 像素，大地图上放大
  local function markScale()
    if theme == "mini" then return 1 end
    return math.clamp(root.AbsoluteSize.X / 420, 1, 1.7)
  end
  local function scaleMarks()
    local k = markScale()
    for _, o in pairs(pointMarks) do o.sc.Scale = k end
  end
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
  table.clear(pointMarks)
  for _, p in ipairs(Map.POINTS) do
    local u, v = toUV(p.x, p.z)
    local o = K.point(marks, p.id, 15, 5)
    o.f.Position = UDim2.fromScale(u, v)
    o.sc = Instance.new("UIScale")
    o.sc.Parent = o.f
    o.set(TH.C.NEUTRAL, 0, nil, TH.C.NEUTRAL)
    pointMarks[p.id] = o
    table.insert(mapMarks, o.f)
  end
  scaleMarks()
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
          f.BackgroundTransparency = 0.8
          f.BorderSizePixel = 0
          f.ZIndex = 3
          f.Parent = marks
          local st = Instance.new("UIStroke")
          st.Color, st.Thickness, st.Transparency = Config.Teams[side].color, 1, 0.3
          st.Parent = f
          table.insert(mapMarks, f)
        end
      end
    end
  end
  syncBridges()
  end
  drawMarks()

  ---------------------------------------------------------------- 现成的卫星图（盖在浮雕上面）
  --   雪山（tools/snow/minimap_bake.lua → models/snow/minimap.glb）、赤桥雪谷（12-19 用户「小地图你直接用这个就行」：codex 那张 4096² 的地表图
  --   切成 4 × 4，tools/vermilion/build.py minimap → models/vermilion/vermilion_map.glb）：Studio「导入 3D」时上传成普通图片，
  --   块叫 N_<前缀><行><列>__Body（Imports.lua 收进 Imported.Scenery），这里读贴图编号、用 ImageLabel 显示。
  --   box：这张图盖的那一块（赤桥雪谷 ±5600；开飞机时地图范围是整片雪山，图只铺在中间，四周照旧是浮雕）
  local BAKED = { snow = { prefix = "msat", n = 4 }, vermilion = { prefix = "vpsat", n = 4, box = { x0 = -5600, z0 = -5600, x1 = 5600, z1 = 5600 } } }
  local AS = game:GetService("AssetService")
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
    relief.Visible = not whole   -- 图没盖满（开飞机看整片雪山）：四周的浮雕留着
    return true
  end
  G.mapSatBaked = function() return baked ~= nil end   -- 测试用
  G.mapSatEmbedded = function() return emb.list ~= nil end
  local satGen, warnedBaked = 0, false
  local function startSat(delay)
    satGen += 1
    local my = satGen
    clearBaked()
    relief.Visible = true
    if not BAKED[Map.id or ""] then return end
    task.spawn(function()
      task.wait(delay or 1)   -- 开局别的先跑
      -- 导入的块可能还在往下传（进服头几秒）：等到了换上
      for _ = 1, 60 do
        if my ~= satGen or baked or useBaked() then return end
        task.wait(3)
      end
      if my == satGen and not baked and not warnedBaked then
        warnedBaked = true
        warn("[全面大战场] 小地图的卫星图还没导入：Studio「导入 3D」导入 " .. ((Map.id == "vermilion") and "models/vermilion/vermilion_map.glb" or "models/snow/minimap.glb")
          .. "（16 张图）；没导入时小地图是按地形算的浮雕")
      end
    end)
  end

  ---------------------------------------------------------------- 自己、被侦察到的敌人
  -- 自己：白箭头（跟着镜头转）+ 前面一片视野。小地图上的那个箭头是 Hud.lua 画的，这里只在大地图上显示
  local me = Instance.new("Frame")
  me.Name = "Me"
  me.BackgroundTransparency = 1
  me.AnchorPoint = Vector2.new(0.5, 0.5)
  me.Size = UDim2.fromOffset(2, 2)
  me.ZIndex = 7
  me.Visible = false
  me.Parent = marks
  K.mapArrow(me, 20)
  local spotDots = {}

  function G.mapRefresh(S)
    if S and S.points then
      -- ⑱ 每局换任务：这一局不用的据点服务器不发——地图上的点也藏起来
      local inS = {}
      for _, s in ipairs(S.points) do
        inS[s.id] = true
        if pointMarks[s.id] and G.pointLook then G.pointLook(pointMarks[s.id], s, S) end   -- 颜色、占领进度：同比分条（Hud.lua）
      end
      for id, o in pairs(pointMarks) do o.f.Visible = inS[id] == true end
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
    local on = false
    if theme == "map" and root.Parent then
      local char = player.Character
      local hrp = char and char:FindFirstChild("HumanoidRootPart")
      if hrp then
        on = true
        local u, v = toUV(hrp.Position.X, hrp.Position.Z)
        me.Position = UDim2.fromScale(u, v)
        local cam = workspace.CurrentCamera
        local lv = cam and cam.CFrame.LookVector
        if lv then me.Rotation = math.deg(math.atan2(lv.X, -lv.Z)) end   -- 北 = −Z（图的上边）
      end
    end
    if me.Visible ~= on then me.Visible = on end
  end

  ---------------------------------------------------------------- 交战区的界
  --   12-06（用户「交战区有点小 衔接有点不自然」）：边上没有墙，界只画在地图上。12-27：原来一圈大红斜纹 + 两像素红线比据点还抢眼——
  --   界外压暗、偏红，斜纹收淡，界线一像素。坦克看坦克的界（Map.ZONE）；开飞机看飞机的作战区（Map.PLAY），坦克那一块描一圈细框
  local bounds = layer("Bounds", 2)
  local OOB_FILL, OOB_LINE = RGB(26, 16, 12), RGB(168, 96, 76)
  local HATCH = 0.045   -- 斜线间隔（地图宽的几分之一）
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
    f.BackgroundTransparency = 0.46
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
      l.BackgroundTransparency = 0.9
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
      outline(u0, v0, u1, v1, 1, 0.2)
    end
    if airView and Map.ZONE then   -- 开飞机：坦克打的那一块描一圈细框
      local a0, b0, a1, b1 = boxUV(Map.ZONE)
      outline(a0, b0, a1, b1, 1, 0.35, "ZoneEdge")
    end
  end
  drawBounds()
  G.mapBounds = bounds   -- 测试用

  drawBase()
  drawRoads()
  drawRocks()
  startSat(1)

  -- 放到某个界面里：size 是 UDim2，pos 位置
  function G.mapMount(parent, size, pos, anchor)
    root.Parent = parent
    root.Size = size
    root.Position = pos or UDim2.new()
    root.AnchorPoint = anchor or Vector2.new()
    return root, marks
  end
  G.mapRoot = root
  -- 「map」大地图（叠过渡层、画石头、牌子放大），「mini」小地图
  function G.mapTheme(t)
    if t == theme then return end
    theme = t
    paintBlend()
    drawRocks()
    scaleMarks()
  end
  G.mapThemeNow = function() return theme end   -- 测试用
  root:GetPropertyChangedSignal("AbsoluteSize"):Connect(scaleMarks)
  -- 换了地图（init.client.lua 的 G.onMap）、换了范围：底图、据点、界都重来
  local function rebuildAll()
    extent()
    rocksFor = nil
    drawBase()
    drawRoads()
    drawRocks()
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

--!optimize 2
-- 全面大战场（客户端）——试驾的加载画面（用户 11-28 夜「然后我能不能提前把训练场的地图加载好再进入啊」「因为我在图内 你不给我加载好 看起来太别扭了」）
--   原来点了试驾马上把人放进训练场：雪山图的地形还在服务器后台一块块写、客户端也还没收到那一片——人已经在图里了，周围一块块平地，山一座座长出来。
--   现在服务器（Tech.lua prepArea）出车前先把要看的那几片写出来、送过来，一路发 testLoad（进度 k、到哪一步、哪辆车）：
--   ① 这里盖一整屏加载画面：左下角「训练场」、车名、细进度条、百分比、在做什么（生成地形 / 加载周围 / 出车），盖着的时候机库点不了
--   ② 坐进车（"in"）以后再看一眼脚下、周围的地形真的到了客户端（往下打几条只打地形的射线），至少 0.5 秒（镜头到位、近处的地形画出来），
--      最多再等 4 秒，淡开
--   ③ 出车没成（"fail"）马上收；45 秒没有新消息也收（别一直盖着）
--   12-01 深夜（用户「你改成 我进地图前 先让地图预加载好再进去」）：上面那一套只等服务器把那一片的体素写出来——客户端这边远处的地形
--   （Client/HoggarFar.lua 零件拼的 / Client/DuneTiles.lua 光滑网格）、石头、石子是照镜头铺的，镜头还在机库，人进去以后才开始铺：
--   掀开加载画面时身边还是一块块往外长。现在进图（试驾、武器测试场、局内出击都走这一套）前：
--   ④ 服务器第一条消息带着出生的地方（info：cf 镜头摆哪、spd 出来时多快、tok 这一趟的编号、where 试驾 / 战场）：这里盖上加载画面，
--      镜头先挪到出生点（盖着看不见；机库 / 主菜单这时不摆镜头，TechUI.lua / Menu.lua 看 G.preload）——照镜头铺的东西都照那里铺起来，
--      远处地形按出来时的速度定铺多细（HoggarFar 看 G.preload.spd）、每帧多给时间；模型、网格先下载（ContentProvider:PreloadAsync）
--   ⑤ 服务器写完地形、送过来以后问一声（"client"）：这边远处地形排的活清了、最细那一圈到位了、网格 / 石头 / 石子摆完了、脚下的体素到了、
--      模型下完了（连着 PRE_HOLD 秒都好着；最多等 PRE_MAX 秒）才回 preReady，服务器这才出人出车
--   ⑥ 坐进车：镜头就在出生点旁边，周围早铺好了，照 ② 掀开
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local RS = game:GetService("ReplicatedStorage")

local TestLoad = {}

-- 12-03 用户「增加进入地图和测试场的时间 等他加载」：各项都放宽——坐进车以后至少 2.5 秒、最多 12 秒（原来 0.5 / 4），
--   进图前至少 3 秒、都好了再连着稳 1.5 秒（原来 0.8 / 0.4），铺不完最多等 50 秒（原来 25），模型下载最多 30 秒（原来 12）；
--   另外 Roblox 还在下载的网格、贴图（ContentProvider.RequestQueueSize）也算没好：下完了才掀开
local SETTLE_MIN, SETTLE_MAX, QUIET_MAX = 2.5, 12, 90
-- 进图前先加载：镜头到出生点以后至少 PRE_MIN 秒（各模块看见镜头换了地方、把活排上）；都好了连着 PRE_HOLD 秒才算；
--   服务器问了以后最多再等 PRE_MAX 秒（铺不完也进：别一直盖着）；模型下载最多等 ASSET_MAX 秒
local PRE_MIN, PRE_HOLD, PRE_MAX, ASSET_MAX = 3, 1.5, 50, 30

function TestLoad.init(G)
  local T = G.T or function(k) return k end
  local TH = G.Theme
  local player = Players.LocalPlayer
  local RGB = Color3.fromRGB
  local okTT, TT = pcall(function() return require(RS:WaitForChild("TechTree", 10)) end)
  local Map = nil
  pcall(function() Map = require(RS:WaitForChild("Map", 10)) end)
  local CP = nil
  pcall(function() CP = game:GetService("ContentProvider") end)
  local function act(...)
    local args = table.pack(...)
    pcall(function() G.R.Act:FireServer(table.unpack(args, 1, args.n)) end)
  end

  local gui = Instance.new("ScreenGui")
  gui.Name = "TestLoad"
  gui.ResetOnSpawn = false
  gui.IgnoreGuiInset = true
  gui.DisplayOrder = 44   -- 机库（12）、挂载表（22）、设置（30）、阵亡黑幕（41）、镜头切换的黑（42）上面
  gui.Enabled = false
  gui.Parent = player:WaitForChild("PlayerGui")

  -- 整屏一个按钮：吃掉点击（加载的时候机库里的按钮点不到）
  local cover = Instance.new("TextButton")
  cover.Name = "Cover"
  cover.AutoButtonColor = false
  cover.Text = ""
  cover.Size = UDim2.fromScale(1, 1)
  cover.BackgroundColor3 = RGB(255, 255, 255)
  cover.BorderSizePixel = 0
  cover.Parent = gui
  gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
  local pageTex = {}   -- 底纹、四周压暗（同机库各页，UiKit.pageBack）：淡开的时候跟着一起淡
  do
    local K = G.Kit or require(RS:WaitForChild("UiKit"))
    K.pageBack(cover)
    for _, c in ipairs(cover:GetChildren()) do
      if c:IsA("ImageLabel") then pageTex[c] = c.ImageTransparency end
    end
  end

  local function label(parent, size, pos, ts, col, font, ax)
    local t = Instance.new("TextLabel")
    t.BackgroundTransparency = 1
    t.Size, t.Position = size, pos
    t.TextSize, t.TextColor3, t.Font = ts, col, font
    t.TextXAlignment = ax or Enum.TextXAlignment.Left
    t.TextYAlignment = Enum.TextYAlignment.Bottom
    t.Text = ""
    t.Parent = parent
    return t
  end
  -- 左下角一块（宽 440）：小字「训练场」、车名、进度条、下面一行在做什么 + 百分比；再往下一行操作提示
  local card = Instance.new("Frame")
  card.Name = "Card"
  card.BackgroundTransparency = 1
  card.AnchorPoint = Vector2.new(0, 1)
  card.Position = UDim2.new(0, 48, 1, -64)
  card.Size = UDim2.fromOffset(440, 118)
  card.Parent = cover
  local cap = label(card, UDim2.new(1, 0, 0, 16), UDim2.fromOffset(0, 0), TH.S.small, TH.C.MUTE, TH.F.bold)
  cap.Name = "Cap"
  local title = label(card, UDim2.new(1, 0, 0, 36), UDim2.fromOffset(0, 18), TH.S.big, TH.C.TEXT, TH.F.bold)
  title.Name = "Title"
  title.TextTruncate = Enum.TextTruncate.AtEnd
  local track = Instance.new("Frame")
  track.Name = "Track"
  track.Position = UDim2.fromOffset(0, 66)
  track.Size = UDim2.new(1, 0, 0, 2)
  track.BackgroundColor3 = TH.C.LINE
  track.BackgroundTransparency = TH.A.line
  track.BorderSizePixel = 0
  track.Parent = card
  local fill = Instance.new("Frame")
  fill.Name = "Fill"
  fill.Size = UDim2.fromScale(0, 1)
  fill.BackgroundColor3 = TH.C.TEXT
  fill.BorderSizePixel = 0
  fill.Parent = track
  local status = label(card, UDim2.new(1, -60, 0, 18), UDim2.fromOffset(0, 74), TH.S.small, TH.C.MUTE, TH.F.body)
  status.Name = "Status"
  local pct = label(card, UDim2.new(0, 60, 0, 18), UDim2.new(1, -60, 0, 74), TH.S.small, TH.C.TEXT, TH.F.mono, Enum.TextXAlignment.Right)
  pct.Name = "Pct"
  local tip = label(card, UDim2.new(1, 0, 0, 16), UDim2.fromOffset(0, 102), TH.S.tiny, TH.C.FAINT, TH.F.body)
  tip.Name = "Tip"
  local texts = { cap, title, status, pct, tip }

  -- targets：武器测试场（服务器 Armory.lua）出人以后摆三排靶子（几十辆车、飞机一起出来，客户端搭模型那几秒盖着）
  -- client：服务器写完地形、送过来了，在等这边把出生点一带铺好（见文件头 ⑤）——这时下面一行写这边还在等什么（WHAT_KEY）
  local ST_KEY = { terrain = "tload.terrain", stream = "tload.stream", client = "tload.far", spawn = "tload.spawn", targets = "tload.targets", ["in"] = "tload.settle" }
  local WHAT_KEY = { far = "tload.far", ground = "tload.stream", assets = "tload.assets" }
  local S = {
    on = false,     -- 盖着
    k = 0,          -- 服务器说的进度
    shown = 0,      -- 画出来的进度（慢慢追，不往回走）
    stage = nil,
    last = 0,       -- 上一条消息什么时候到的
    inAt = nil,     -- 坐进车（"in"）的时候
    fading = false,
    probeAt = 0,
    ground = false, -- 脚下、周围的地形到了
    pre = nil,      -- 进图前先加载（镜头先到出生点）：{ cf, spd, tok, t0, ask 服务器问了, sent 回过了, okAt 从什么时候起都好着, k 本机铺了多少, what 在等什么 }
  }
  G.testLoadState = S   -- 测试用

  local fadeTw = {}
  local function stopTweens()
    for _, tw in ipairs(fadeTw) do tw:Cancel() end
    table.clear(fadeTw)
  end
  local function setAlpha(a)   -- a：0 全盖着、1 全透
    cover.BackgroundTransparency = a
    for i, t0 in pairs(pageTex) do i.ImageTransparency = t0 + (1 - t0) * a end
    for _, t in ipairs(texts) do t.TextTransparency = a end
    track.BackgroundTransparency = TH.A.line + (1 - TH.A.line) * a
    fill.BackgroundTransparency = a
  end
  -- 坐进车 / 飞机了（本机认出来了：镜头归开车的那一套）
  local function seated()
    local d, f = G.drive, G.fly
    return (d ~= nil and d.em ~= nil) or (f ~= nil and f.em ~= nil)
  end
  -- 镜头有人接手了：坐进车了，或者进了武器测试场（Client/Armory.lua 自己的自由镜头）
  local function taken()
    return seated() or (G.armoryOn ~= nil and G.armoryOn() == true)
  end

  ---------------------------------------------------------------- 进图前先加载：镜头先到出生点
  -- 模型、网格先下载好（不然掀开以后一块块冒出来）：沙丘地块的三档网格、大石头的三档、这一辆的导入模型
  local function assetsStart(pre, key)
    local A = { done = false, n = 0 }
    pre.assets = A
    local list = {}
    local function add(inst) if typeof(inst) == "Instance" then list[#list + 1] = inst end end
    pcall(function()
      local dt = G.duneTiles
      for _, set in pairs((dt and dt.sets) or {}) do
        if type(set) == "table" then
          for _, rec in pairs(set) do if type(rec) == "table" then add(rec.part) end end
        end
      end
    end)
    pcall(function()
      local imp = RS:FindFirstChild("Imported")
      if not imp then return end
      add(imp:FindFirstChild("Rocks"))
      local it = okTT and TT and TT.byKey and type(key) == "string" and TT.byKey[key] or nil
      local id = it and it.play
      if type(id) == "string" then
        for _, kind in ipairs({ "Veh", "Air" }) do
          local f = imp:FindFirstChild(kind)
          if f then
            add(f:FindFirstChild(id))
            add(f:FindFirstChild(id .. "_v3"))
          end
        end
      end
    end)
    A.all = #list
    if not CP or #list == 0 then A.done = true return end
    task.spawn(function()
      pcall(function() CP:PreloadAsync(list, function() A.n += 1 end) end)
      A.done = true
    end)
  end
  local function camPut(pre)
    local cam = workspace.CurrentCamera
    if not cam then return end
    if cam.CameraType ~= Enum.CameraType.Scriptable then cam.CameraType = Enum.CameraType.Scriptable end
    if cam.FieldOfView ~= 70 then cam.FieldOfView = 70 end
    cam.CFrame = pre.cf
    pcall(function() cam.Focus = pre.cf end)
  end
  local function preStart(info, key)
    if typeof(info.cf) ~= "CFrame" or type(info.tok) ~= "number" then return end
    local pre = S.pre
    if pre and pre.tok == info.tok then return end
    local cam = workspace.CurrentCamera
    pre = { cf = info.cf, spd = math.max(0, tonumber(info.spd) or 0), tok = info.tok, t0 = os.clock(), ask = false, sent = false,
      okAt = nil, k = 0, peak = 1, what = nil,
      cam0 = cam and { cf = cam.CFrame, type = cam.CameraType, fov = cam.FieldOfView } or nil }   -- 没进成时镜头还回这里
    pcall(function()
      local it = okTT and TT and TT.byKey and type(key) == "string" and TT.byKey[key] or nil
      if it and it.play then pre.def = require(RS:WaitForChild("VehDefs")).get(it.play) or require(RS:WaitForChild("AirDefs")).get(it.play, it.key) end
    end)
    S.pre = pre
    G.preload = pre   -- 别的模块看：HoggarFar（出来时的速度、多给时间）、DuneTiles / BigRocks / Pebbles（多给时间）、TechUI / Menu（这时不摆镜头）
    camPut(pre)
    act("preReady", pre.tok, "start")   -- 告诉服务器这边开始铺了：它等这边铺完再出车（没听到这一声的只多等 3 秒）
    assetsStart(pre, key)
  end
  -- 加载完了 / 没进成：别的模块不用再照「加载中」多给时间。镜头——坐进车了归开车的；机库开着它每帧自己摆，武器测试场也是。
  --   过一下看还有没有人动镜头，没人动的话：人已经出生了（没坐上车，在外面走着）还给默认镜头；人没出生（没进成，
  --   这时开着的可能是局内出击页：它不摆镜头）还回加载之前的样子
  local function preStop()
    local pre = S.pre
    if not pre then return end
    S.pre = nil
    G.preload = nil
    if taken() then return end
    local at, cam0 = pre.cf.Position, pre.cam0
    task.delay(0.1, function()
      if S.pre or taken() then return end
      local c = workspace.CurrentCamera
      if not c or c.CameraType ~= Enum.CameraType.Scriptable or (c.CFrame.Position - at).Magnitude >= 0.05 then return end
      local ch = player.Character
      if ch and ch:FindFirstChildOfClass("Humanoid") then
        c.CameraType = Enum.CameraType.Custom
      elseif cam0 then
        c.CameraType, c.FieldOfView, c.CFrame = cam0.type, cam0.fov, cam0.cf
      end
    end)
  end
  do
    local function camStep()
      local pre = S.pre
      if pre and not taken() then camPut(pre) end
    end
    if G.frameConn then G.frameConn("preloadCam", camStep) else RunService.RenderStepped:Connect(camStep) end
    -- 再在「最后」之后摆一次：阵亡镜头（DeathFx）、击杀镜头（Warfx）这些是按渲染优先级挂的，万一还没收，也压得住
    pcall(function() RunService:BindToRenderStep("IAPreloadCam", Enum.RenderPriority.Last.Value + 200, camStep) end)
  end

  local function show(key, info)
    stopTweens()
    S.on, S.fading = true, false
    S.inAt, S.ground = nil, false
    S.preK = nil
    setAlpha(0)
    gui.Enabled = true
    -- 左下角小字：试驾 / 武器测试场写「训练场」；局内出击写这张图的名字
    local capText = T("tload.cap")
    if type(info) == "table" and info.where == "battle" then
      local id = Map and Map.NAME
      local k = "map." .. tostring(id) .. ".name"
      local name = id and T(k) or k
      capText = (name ~= k) and name or T("tload.capBattle")
    end
    cap.Text = capText
    local it = okTT and TT and TT.byKey and type(key) == "string" and TT.byKey[key] or nil
    title.Text = it and G.L(it.name, it.en) or ((key == "armory") and T("arm.title") or "")   -- 武器测试场（Armory.lua）：没有车名
    tip.Text = T("ui.holdHangar")
  end
  local function hide(now)
    if not S.on then return end
    S.on = false
    preStop()
    if now then
      stopTweens()
      gui.Enabled = false
      S.fading = false
      return
    end
    S.fading = true
    stopTweens()
    local ti = TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
    table.insert(fadeTw, TweenService:Create(cover, ti, { BackgroundTransparency = 1 }))
    for i in pairs(pageTex) do table.insert(fadeTw, TweenService:Create(i, ti, { ImageTransparency = 1 })) end
    for _, t in ipairs(texts) do table.insert(fadeTw, TweenService:Create(t, ti, { TextTransparency = 1 })) end
    table.insert(fadeTw, TweenService:Create(track, ti, { BackgroundTransparency = 1 }))
    table.insert(fadeTw, TweenService:Create(fill, ti, { BackgroundTransparency = 1 }))
    for _, tw in ipairs(fadeTw) do tw:Play() end
    task.delay(0.5, function()
      if S.on or not S.fading then return end
      S.fading = false
      gui.Enabled = false
    end)
  end
  G.testLoadHide = hide

  -- 服务器（Tech.lua prepArea / go）：k 进度 0～1，stage = terrain / stream / client / spawn / targets / in / fail，key 哪辆车，
  --   info = { cf, spd, tok, where }（进图前先加载：出生的地方，见文件头 ④）
  function G.testLoadMsg(k, stage, key, info)
    S.last = os.clock()
    if stage == "fail" then hide(true) preStop() return end
    if not S.on then
      if stage == "in" then return end   -- 没盖着（比如上一条丢了）：坐进车了就不再盖
      show(key, info)
      S.shown = 0
    elseif type(key) == "string" and title.Text == "" then
      local it = okTT and TT and TT.byKey and TT.byKey[key] or nil
      if it then title.Text = G.L(it.name, it.en) end
    end
    if type(info) == "table" and stage ~= "in" then preStart(info, key) end
    S.k = math.clamp(tonumber(k) or 0, 0, 1)
    S.stage = stage
    local pre = S.pre
    if stage == "client" and pre and not pre.ask then pre.ask, pre.askAt = true, os.clock() end
    status.Text = T((stage == "client" and pre and WHAT_KEY[pre.what or ""]) or ST_KEY[stage] or "tload.terrain")
    if stage == "in" and not S.inAt then S.inAt = os.clock() end
  end

  -- 脚下、周围的地形到了没有：镜头下面、四周 400 格往下打只打地形的射线，都打到了算到了
  local rp = RaycastParams.new()
  rp.FilterType = Enum.RaycastFilterType.Include
  rp.FilterDescendantsInstances = { workspace.Terrain }
  local function groundHere()
    local cam = workspace.CurrentCamera
    if not cam then return true end
    local p = cam.CFrame.Position
    for i = 0, 6 do
      local x, z = p.X, p.Z
      if i > 0 then
        local a = (i - 1) * math.pi / 3
        x, z = x + math.cos(a) * 400, z + math.sin(a) * 400
      end
      local hit = workspace:Raycast(Vector3.new(x, p.Y + 2000, z), Vector3.new(0, -8000, 0), rp)
      if not hit then return false end
    end
    return true
  end
  -- 这一点该不该有体素地形：在写体素的那一块里（阿哈加尔只有坦克战场那一块 ±Map.SEA_R；训练场 ±Zones.RANGE.R）、离地面不远
  --   （飞机在一千多米高空出生：脚下看到的是客户端画的远处地形，不等体素）
  local function voxelExpected(p)
    if not Map or type(Map.height) ~= "function" then return false end
    local okH, h = pcall(Map.height, p.X, p.Z)
    if not okH or type(h) ~= "number" or p.Y - h > 1200 then return false end
    local Z = Map.Zones
    local zn = Z and Z.of(p.X, p.Z) or "battle"
    if zn == "lobby" then return false end
    local half = (zn == "range" and Z and Z.RANGE and Z.RANGE.R) or Map.SEA_R or Map.R or 12288
    local rx, rz = p.X, p.Z
    if Z and Z.rel then rx, rz = Z.rel(p.X, p.Z) end
    return math.max(math.abs(rx), math.abs(rz)) < half - 500
  end
  -- Roblox 还排着要下载的东西（网格、贴图、声音）：0 = 下完了
  local function queueLeft()
    if not CP then return 0 end
    local ok, q = pcall(function() return CP.RequestQueueSize end)
    return (ok and type(q) == "number") and q or 0
  end
  -- 本机还剩多少没铺好（0 = 都好了）、在等什么（far 远处的地形 / 石头 / 石子，ground 脚下的体素，assets 模型下载）
  local function localLeft(pre)
    local p = pre.cf.Position
    local left, what = 0, nil
    local function need(n, w)
      left += math.max(1, n or 1)
      what = what or w
    end
    if G.hoggarFarReady then   -- 零件拼的远处地形（Client/HoggarFar.lua）：排的活清了、最细那一圈到位了
      local ok, ready, n = pcall(G.hoggarFarReady, p)
      if ok and not ready then need(n, "far") end
    end
    local dt = G.duneTiles     -- 光滑网格（Client/DuneTiles.lua）
    if dt and dt.on and dt.want ~= false and (dt.center == nil or (dt.queue or 0) > 0) then need(dt.queue, "far") end
    -- 平滑沙丘、天空、石头还在现场烤（DuneBake.lua、BakeArt.lua）：等一等再掀开（封顶同模型下载）
    if G.bakeArt and G.bakeArt.busy and G.Map and G.Map.NAME == "hoggar" and os.clock() - pre.t0 < ASSET_MAX then need(30, "far") end
    local br = G.bigRocks      -- 大石头（Client/BigRocks.lua）
    if br and br.on and (br.queue or 0) > 0 then need(br.queue, "far") end
    local vp = G.vpView        -- 赤桥雪谷的树、岩石（Client/VermilionView.lua）：出生点身边那几块摆齐了再掀开
    if vp and vp.on and (vp.queue or 0) > 0 then need(vp.queue, "far") end
    if G.pebbleStats then      -- 石子（Client/Pebbles.lua）
      local ok, ps = pcall(G.pebbleStats)
      if ok and ps and (ps.queue or 0) > 0 then need(ps.queue, "far") end
    end
    if pre.def and G.artPending and os.clock() - pre.t0 < ASSET_MAX and G.artPending(pre.def) then need(20, "assets") end   -- 要开的那辆的真模型还在装（VehArt.lua）
    if pre.voxel == nil then pre.voxel = voxelExpected(p) end
    if pre.voxel and not groundHere() then need(40, "ground") end
    local A = pre.assets
    if A and not A.done and os.clock() - pre.t0 < ASSET_MAX then need(20, "assets") end
    local q = queueLeft()
    if q > 0 and os.clock() - pre.t0 < ASSET_MAX then need(q, "assets") end
    return left, what
  end
  G.testLoadLeft = function() return S.pre and localLeft(S.pre) or 0 end   -- 测试用

  RunService.Heartbeat:Connect(function(dt)
    if not S.on then return end
    local now = os.clock()
    if now - S.last > QUIET_MAX then hide(true) return end
    local pre = S.pre
    if pre and taken() then   -- 坐进去了：镜头归开车的，各模块不用再照「加载中」多给时间
      preStop()
      pre = nil
    end
    if pre and not pre.sent and now >= (pre.probeAt or 0) then
      pre.probeAt = now + 0.1
      local left, what = localLeft(pre)
      pre.peak = math.max(pre.peak, left)
      pre.k = math.max(pre.k, 1 - left / pre.peak)
      pre.what = what
      if left == 0 and now - pre.t0 >= PRE_MIN then pre.okAt = pre.okAt or now else pre.okAt = nil end
      if S.stage == "client" then status.Text = T(WHAT_KEY[what or ""] or ST_KEY.client) end
      -- 服务器问了（它那边写完、送完了）：这边都好着连着 PRE_HOLD 秒——回一声，它出人出车；铺不完最多等 PRE_MAX 秒
      if pre.ask and ((pre.okAt and now - pre.okAt >= PRE_HOLD) or now - (pre.askAt or now) > PRE_MAX) then
        pre.sent = true
        pre.late = not pre.okAt or nil   -- 测试用：没铺完、到点进的
        pre.took = now - pre.t0
        act("preReady", pre.tok)
      end
    end
    local target = S.k
    -- 12-13：坐进车以后又回了机库（长按 H、一出来就被打掉）——出击页 / 机库开着就不再盖着等脚下的地形（原来最多再盖 12 秒，盖在出击页上）
    if S.inAt and now - S.inAt > 0.5 and ((G.wtSpawnOn and G.wtSpawnOn()) or (G.S and G.S.alive == false)) then
      hide(true)
      return
    end
    if S.inAt then
      -- 坐进车了：车在客户端也认出来了、脚下的地形到了，至少 SETTLE_MIN 秒；最多 SETTLE_MAX 秒
      if now >= S.probeAt then
        S.probeAt = now + 0.2
        local inCar = seated() or (G.inTestDrive ~= nil and G.inTestDrive() == true)
        S.ground = inCar and groundHere()
      end
      local waited = now - S.inAt
      if (S.ground and waited >= SETTLE_MIN and queueLeft() == 0) or waited >= SETTLE_MAX then
        S.shown = 1
        fill.Size = UDim2.fromScale(1, 1)
        pct.Text = "100%"
        hide(false)
        return
      end
      target = 0.97
    elseif pre or S.preK then
      -- 进度条：服务器那边（写地形、送过来）占一半，本机铺出生点一带占一半——两边同时在做；出车、摆靶子照服务器说的
      if pre then S.preK = pre.k end
      if S.stage == "spawn" or S.stage == "targets" then target = math.max(S.k, 0.94)
      else target = 0.04 + 0.48 * math.clamp(S.k / 0.82, 0, 1) + 0.42 * (S.preK or 0) end
    end
    S.shown = math.max(S.shown, S.shown + (target - S.shown) * math.min(1, dt * 5))
    fill.Size = UDim2.fromScale(S.shown, 1)
    pct.Text = string.format("%d%%", math.floor(S.shown * 100 + 0.5))
  end)
end

return TestLoad

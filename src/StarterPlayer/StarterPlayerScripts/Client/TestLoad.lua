-- 全面大战场（客户端）——试驾的加载画面（用户 11-28 夜「然后我能不能提前把训练场的地图加载好再进入啊」「因为我在图内 你不给我加载好 看起来太别扭了」）
--   原来点了试驾马上把人放进训练场：雪山图的地形还在服务器后台一块块写、客户端也还没收到那一片——人已经在图里了，周围一块块平地，山一座座长出来。
--   现在服务器（Tech.lua prepArea）出车前先把要看的那几片写出来、送过来，一路发 testLoad（进度 k、到哪一步、哪辆车）：
--   ① 这里盖一整屏加载画面：左下角「训练场」、车名、细进度条、百分比、在做什么（生成地形 / 加载周围 / 出车），盖着的时候机库点不了
--   ② 坐进车（"in"）以后再看一眼脚下、周围的地形真的到了客户端（往下打几条只打地形的射线），至少 0.5 秒（镜头到位、近处的地形画出来），
--      最多再等 4 秒，淡开
--   ③ 出车没成（"fail"）马上收；45 秒没有新消息也收（别一直盖着）
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local RS = game:GetService("ReplicatedStorage")

local TestLoad = {}

local SETTLE_MIN, SETTLE_MAX, QUIET_MAX = 0.5, 4, 45

function TestLoad.init(G)
  local T = G.T or function(k) return k end
  local TH = G.Theme
  local player = Players.LocalPlayer
  local RGB = Color3.fromRGB
  local okTT, TT = pcall(function() return require(RS:WaitForChild("TechTree", 10)) end)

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
  local grad = Instance.new("UIGradient")   -- 上面稍亮、下面压暗（冬天阴天的那种灰蓝）
  grad.Rotation = 90
  grad.Color = ColorSequence.new(RGB(24, 31, 38), RGB(7, 9, 11))
  grad.Parent = cover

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
  local ST_KEY = { terrain = "tload.terrain", stream = "tload.stream", spawn = "tload.spawn", targets = "tload.targets", ["in"] = "tload.settle" }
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
  }
  G.testLoadState = S   -- 测试用

  local fadeTw = {}
  local function stopTweens()
    for _, tw in ipairs(fadeTw) do tw:Cancel() end
    table.clear(fadeTw)
  end
  local function setAlpha(a)   -- a：0 全盖着、1 全透
    cover.BackgroundTransparency = a
    for _, t in ipairs(texts) do t.TextTransparency = a end
    track.BackgroundTransparency = TH.A.line + (1 - TH.A.line) * a
    fill.BackgroundTransparency = a
  end
  local function show(key)
    stopTweens()
    S.on, S.fading = true, false
    S.inAt, S.ground = nil, false
    setAlpha(0)
    gui.Enabled = true
    cap.Text = T("tload.cap")
    local it = okTT and TT and TT.byKey and type(key) == "string" and TT.byKey[key] or nil
    title.Text = it and G.L(it.name, it.en) or ((key == "armory") and T("arm.title") or "")   -- 武器测试场（Armory.lua）：没有车名
    tip.Text = T("ui.holdHangar")
  end
  local function hide(now)
    if not S.on then return end
    S.on = false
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

  -- 服务器（Tech.lua prepArea / go）：k 进度 0～1，stage = terrain / stream / spawn / in / fail，key 哪辆车
  function G.testLoadMsg(k, stage, key)
    S.last = os.clock()
    if stage == "fail" then hide(true) return end
    if not S.on then
      if stage == "in" then return end   -- 没盖着（比如上一条丢了）：坐进车了就不再盖
      show(key)
      S.shown = 0
    elseif type(key) == "string" and title.Text == "" then
      local it = okTT and TT and TT.byKey and TT.byKey[key] or nil
      if it then title.Text = G.L(it.name, it.en) end
    end
    S.k = math.clamp(tonumber(k) or 0, 0, 1)
    S.stage = stage
    status.Text = T(ST_KEY[stage] or "tload.terrain")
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

  RunService.Heartbeat:Connect(function(dt)
    if not S.on then return end
    local now = os.clock()
    if now - S.last > QUIET_MAX then hide(true) return end
    local target = S.k
    if S.inAt then
      -- 坐进车了：车在客户端也认出来了（G.inTestDrive）、脚下的地形到了，至少 SETTLE_MIN 秒；最多 SETTLE_MAX 秒
      if now >= S.probeAt then
        S.probeAt = now + 0.2
        local inCar = (not G.inTestDrive) or G.inTestDrive() == true
        S.ground = inCar and groundHere()
      end
      local waited = now - S.inAt
      if (S.ground and waited >= SETTLE_MIN) or waited >= SETTLE_MAX then
        S.shown = 1
        fill.Size = UDim2.fromScale(1, 1)
        pct.Text = "100%"
        hide(false)
        return
      end
      target = 0.97
    end
    S.shown = math.max(S.shown, S.shown + (target - S.shown) * math.min(1, dt * 5))
    fill.Size = UDim2.fromScale(S.shown, 1)
    pct.Text = string.format("%d%%", math.floor(S.shown * 100 + 0.5))
  end)
end

return TestLoad

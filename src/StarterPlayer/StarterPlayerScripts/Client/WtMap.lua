--!optimize 2
-- 战场地图：地面按 B、飞行中按 M、触屏点小地图。左栏显示任务，右边是与小地图共用的地图。
--   · 右边：MapUI 那张图（同小地图、部署界面是同一张，挂过来、关的时候挂回小地图），盖 10 × 10 的网格，行 A～J、列 1～10
--   · 左边：模式和阶段、剩余时间、我的 SP 和据点控制进度
local RS = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")

local ObjectiveView = require(script.Parent:WaitForChild("ObjectiveView"))
local WtMap = {}

function WtMap.init(G)
  local TH = require(RS:WaitForChild("Theme"))
  local me = Players.LocalPlayer
  local RGB = Color3.fromRGB
  local function L(zh, en) return G.L(zh, en) end   -- 多语言（11-28）
  local open = false

  local gui = Instance.new("ScreenGui")
  gui.Name = "WtMap"
  gui.ResetOnSpawn = false
  gui.IgnoreGuiInset = true
  gui.DisplayOrder = 16   -- 在观战层上面，设置和过场下面
  gui.Enabled = false
  gui.Parent = me:WaitForChild("PlayerGui")
  local dim = Instance.new("Frame")
  dim.Size = UDim2.fromScale(1, 1)
  dim.BackgroundColor3, dim.BackgroundTransparency, dim.BorderSizePixel = TH.C.BG, 0.16, 0
  dim.Active = true
  dim.Parent = gui
  local function frame(parent, size, pos, col, tr)
    local f = Instance.new("Frame")
    f.Size, f.Position = size, pos or UDim2.new()
    f.BackgroundColor3, f.BackgroundTransparency, f.BorderSizePixel = col or TH.C.PANEL, tr or 0, 0
    f.Parent = parent
    return f
  end
  local function text(parent, s, size, pos, ts, col, font, xa)
    local t = Instance.new("TextLabel")
    t.BackgroundTransparency = 1
    t.Text, t.Size, t.Position = s, size, pos or UDim2.new()
    t.TextSize, t.TextColor3, t.Font = ts or TH.S.body, col or TH.C.TEXT, font or TH.F.body
    t.TextXAlignment = xa or Enum.TextXAlignment.Left
    t.TextStrokeTransparency = 0.6
    t.Parent = parent
    return t
  end
  -- 左栏
  local LW = 320
  -- 锚点放在中间（11-27 审查）：打开时 G.uiPop 的 UIScale 以锚点为原点缩放——锚点在左上角时是从左上往右下长，看着像往右下飘了一下
  -- 12-06：只剩时间 / SP 和五个据点，左栏缩成上面一小块（原来从上到下一整条，大半是空的）
  local left = frame(dim, UDim2.new(0, LW, 0, 230), UDim2.new(0, 28 + LW / 2, 0, 60 + 115), TH.C.PANEL, 0.12)
  left.AnchorPoint = Vector2.new(0.5, 0.5)
  left.Name = "Side"
  TH.corner(left)
  TH.stroke(left)
  local info = text(left, "", UDim2.new(1, -62, 0, 42), UDim2.fromOffset(12, 2), TH.S.body, TH.C.TEXT, TH.F.bold)
  info.Name = "Info"
  info.TextTruncate = Enum.TextTruncate.AtEnd
  local close = Instance.new("TextButton")
  close.Name = "MapClose"
  close.Size, close.Position = UDim2.fromOffset(44, 44), UDim2.new(1, -44, 0, 0)
  close.BackgroundTransparency = 1
  close.Text, close.TextColor3, close.TextSize, close.Font = "×", TH.C.TEXT, TH.S.big, TH.F.body
  close.Parent = left
  local body = Instance.new("ScrollingFrame")
  body.Name = "Details"
  body.Position, body.Size = UDim2.fromOffset(0, 46), UDim2.new(1, 0, 1, -48)
  body.CanvasSize = UDim2.new()
  body.ScrollBarThickness = 4
  body.ScrollBarImageColor3 = TH.C.MUTE
  body.ScrollingDirection = Enum.ScrollingDirection.Y
  body.BackgroundTransparency, body.BorderSizePixel, body.ClipsDescendants = 1, 0, true
  body.Parent = left
  local objList = frame(body, UDim2.new(1, -24, 0, 150), UDim2.fromOffset(12, 0), TH.C.BG, 1)
  objList.Name = "Objectives"
  -- 右边：大地图 + 网格
  local mapBox = frame(dim, UDim2.fromOffset(600, 600), UDim2.fromOffset(28 + LW + 40 + 300, 60 + 300), RGB(0, 0, 0), 0.2)
  mapBox.AnchorPoint = Vector2.new(0.5, 0.5)   -- 同左栏：锚点在中间（大小在 layout 里按屏幕定，位置跟着摆）
  mapBox.Name = "MapBox"
  TH.stroke(mapBox)
  local holder = frame(mapBox, UDim2.fromScale(1, 1), nil, RGB(0, 0, 0), 1)
  holder.Name = "Holder"
  holder.ClipsDescendants = true
  local grid = frame(mapBox, UDim2.fromScale(1, 1), nil, RGB(0, 0, 0), 1)
  grid.Name = "Grid"
  grid.ZIndex = 20
  local ROWS = { "A", "B", "C", "D", "E", "F", "G", "H", "I", "J" }
  for i = 1, 9 do
    local v = frame(grid, UDim2.new(0, 1, 1, 0), UDim2.fromScale(i / 10, 0), RGB(255, 255, 255), 0.82)
    v.ZIndex = 20
    local h = frame(grid, UDim2.new(1, 0, 0, 1), UDim2.fromScale(0, i / 10), RGB(255, 255, 255), 0.82)
    h.ZIndex = 20
  end
  for i = 1, 10 do   -- 行 A～J 写在左边、列 1～10 写在上边（战雷那样）
    local r = text(mapBox, ROWS[i], UDim2.new(0, 20, 0.1, 0), UDim2.new(0, -24, (i - 1) / 10, 0), TH.S.small, TH.C.TEXT, TH.F.bold, Enum.TextXAlignment.Center)
    r.Name = "Row_" .. ROWS[i]
    local c = text(mapBox, tostring(i), UDim2.new(0.1, 0, 0, 18), UDim2.new((i - 1) / 10, 0, 0, -20), TH.S.small, TH.C.TEXT, TH.F.bold, Enum.TextXAlignment.Center)
    c.Name = "Col_" .. i
  end
  -- 左栏保留可滚动的详情区。短横屏让地图占满高度，竖屏时把详情放到地图下方。
  local function layout(vs, count)
    local compact = vs.Y < 610 or vs.X < 840
    local pad = compact and 12 or 28
    local top, bottom = compact and 48 or 60, compact and 12 or 60
    local width = compact and math.clamp(math.floor(vs.X * 0.37), 208, LW) or LW
    local x, y = pad + width + (compact and 28 or 40), top
    local h = math.max(1, vs.Y - top - bottom)
    local s = math.min(h, vs.X - x - pad)
    if vs.X < 478 or vs.X < vs.Y then
      width = vs.X - pad * 2
      s = math.min(width - 24, math.floor(h * 0.53))
      x = (vs.X - s + 24) / 2
      top = top + s + 12
      h = math.max(1, vs.Y - top - bottom)
    elseif compact then
      x += math.max(0, (vs.X - x - pad - s) / 2)
    end
    s = math.max(1, s)
    h = math.min(h, 54 + count * 30)
    left.Size = UDim2.fromOffset(width, h)
    left.Position = UDim2.fromOffset(pad + width / 2, top + h / 2)
    mapBox.Size = UDim2.fromOffset(s, s)
    mapBox.Position = UDim2.fromOffset(x + s / 2, y + s / 2)
  end
  -- 格子坐标（小地图、地图上的点说位置用）：世界坐标 → 「C7」
  function G.mapGridRef(x, z)
    if not G.mapUV then return "" end
    local u, v = G.mapUV(x, z)
    local col = math.clamp(math.floor(u * 10) + 1, 1, 10)
    local row = math.clamp(math.floor(v * 10) + 1, 1, 10)
    return ROWS[row] .. col
  end

  -- 每次只更新战况，保留列表和滚动位置。
  local pointRows = {}
  local function pointRow(i)
    if pointRows[i] then return pointRows[i] end
    local row = frame(objList, UDim2.new(1, 0, 0, 27), UDim2.fromOffset(0, (i - 1) * 30), TH.C.BG, 0.5)
    local badge = frame(row, UDim2.fromOffset(22, 22), UDim2.fromOffset(1, 1))
    TH.corner(badge, 2)
    local id = text(badge, "", UDim2.fromScale(1, 1), nil, TH.S.small, TH.C.BG, TH.F.title, Enum.TextXAlignment.Center)
    local status = text(row, "", UDim2.new(1, -64, 1, 0), UDim2.fromOffset(30, 0), TH.S.small, nil, TH.F.bold)
    status.Name = "Control"
    status.TextTruncate = Enum.TextTruncate.AtEnd
    local ref = text(row, "", UDim2.new(0, 32, 1, 0), UDim2.new(1, -36, 0, 0), TH.S.small, TH.C.MUTE, TH.F.mono, Enum.TextXAlignment.Right)
    local progress = frame(row, UDim2.new(), UDim2.new(0, 26, 1, -2), TH.C.WARN)
    pointRows[i] = { root = row, badge = badge, id = id, status = status, ref = ref, progress = progress }
    return pointRows[i]
  end
  local function fill()
    local S = G.S
    local seconds = math.max(0, math.floor(S.ot or S.left or 0))
    local mission = S.mission or (S.mode == "conquest" and "conq" or "break")
    local tag = S.ot and G.T("hud.ot") or (S.phase == "prep" and L("准备", "Prep") or G.T("wtm.mi." .. mission))
    info.Text = string.format("%s    %d:%02d    SP %d", tag, seconds // 60, seconds % 60, (S.wt and S.wt.sp) or 0)
    local points = S.points or {}
    for i, p in ipairs(points) do
      local r = pointRow(i)
      local status, color, amount, barColor, ref = ObjectiveView.point(G, S, p)
      local partial = p.act and not p.locked and amount > 0 and amount < 1
      if partial then status ..= string.format("  %d%%", math.floor(amount * 100 + 0.5)) end
      r.progress.BackgroundColor3 = barColor
      r.progress.Size = UDim2.new(amount, -26 * amount, 0, 2)
      r.progress.Visible = partial == true
      r.root.Name, r.root.Visible = "Point_" .. p.id, true
      r.badge.BackgroundColor3, r.id.Text = color, p.id
      r.status.Text, r.status.TextColor3 = status, p.act and TH.C.TEXT or TH.C.MUTE
      r.ref.Text = ref
    end
    for i = #points + 1, #pointRows do pointRows[i].root.Visible = false end
    body.CanvasSize = UDim2.fromOffset(0, #points * 30)
  end

  local function canOpen()
    local S = G.S
    if not G.mapRoot or not G.mapMount then return false end
    if not S or (S.phase ~= "battle" and S.phase ~= "prep") or G.preload then return false end
    if not S.alive and not (G.wtSpectating and G.wtSpectating()) then return false end
    if G.hangarGui and G.hangarGui.Visible then return false end
    if G.wtSpawnOn and G.wtSpawnOn() then return false end
    if G.menuShown and G.menuShown() then return false end
    if G.settingsShown and G.settingsShown() then return false end
    if G.deathFxOn and G.deathFxOn() then return false end
    if G.boardShown and G.boardShown() then return false end
    if G.inTestDrive and G.inTestDrive() then return false end
    return true
  end

  local lastView, lastState, lastLang, lastSpan, lastCount
  local function refresh()
    local vs = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize
    local count = #(G.S.points or {})
    if vs and (vs ~= lastView or count ~= lastCount) then
      layout(vs, count)
      lastView, lastCount = vs, count
    end
    if G.S ~= lastState or G.lang ~= lastLang or G.mapSpan ~= lastSpan then
      fill()
      lastState, lastLang, lastSpan = G.S, G.lang, G.mapSpan
    end
  end
  local TweenService = game:GetService("TweenService")
  local DIM_T = TweenInfo.new((TH.T and TH.T.ui) or 0.22, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)   -- Theme.T.ui、EASE.out（docs/style.md「动效」）
  local function setOpen(on)
    if on == open or (on and not canOpen()) then return end
    open = on
    gui.Enabled = on
    if on then
      lastView, lastState = nil, nil
      body.CanvasPosition = Vector2.new()
      refresh()
      G.mapMount(holder, UDim2.fromScale(1, 1))
      G.mapRoot.Visible = true
      -- 打开（11-27「动画做出丝滑感」）：原来一下子盖满屏——背后暗下来（0.22 秒）、左栏和地图从 0.96 弹到 1（0.18 秒，从各自的中心长开）
      if G.uiPop and not (G.reducedMotion and G.reducedMotion()) then
        dim.BackgroundTransparency = 1
        TweenService:Create(dim, DIM_T, { BackgroundTransparency = 0.16 }):Play()
        G.uiPop(left, 0.96, true)
        G.uiPop(mapBox, 0.96, true)
      end
    else
      local P = G.hudParts
      -- 阵亡或出击时，新的页面可能已接管同一个根节点。
      if G.mapRoot.Parent == holder and P then G.mapMount(P.miniClip or P.miniBox, UDim2.fromScale(1, 1)) end
    end
  end
  G.wtMapOpen = function() return open end
  -- 开飞机时在大地图上左键点一下：那里标成目标点（Fly.lua G.flySetPoi）；右键点：取消
  local function mapClick(io)
    if not open or not G.fly or not G.fly.pilot or not G.flySetPoi or not G.mapWorld then return end
    local root = G.mapRoot
    if not root or not root.Parent then return end
    local ap, as = root.AbsolutePosition, root.AbsoluteSize
    if as.X < 10 or as.Y < 10 then return end
    local m = UIS:GetMouseLocation() - game:GetService("GuiService"):GetGuiInset()
    local u, v = (m.X - ap.X) / as.X, (m.Y - ap.Y) / as.Y
    if u < 0 or u > 1 or v < 0 or v > 1 then return end
    if io.UserInputType == Enum.UserInputType.MouseButton2 then
      G.fly.poi = nil
      if G.toast then G.toast(G.T("air.poiOff"), "info") end
      return
    end
    local x, z = G.mapWorld(u, v)
    G.flySetPoi(x, z)
  end
  UIS.InputBegan:Connect(function(io)
    if io.UserInputType == Enum.UserInputType.MouseButton1 or io.UserInputType == Enum.UserInputType.MouseButton2 then pcall(mapClick, io) end
  end)
  G.wtMapToggle = function(on) if on == nil then on = not open end setOpen(on) end
  close.Activated:Connect(function() setOpen(false) end)
  local expand
  if G.mobile then
    -- 点整个小地图都能打开，角上的标识只占一小块。
    expand = Instance.new("TextButton")
    expand.Name = "MapExpand"
    expand.BackgroundTransparency, expand.Text, expand.ZIndex = 1, "", 30
    expand.Size = UDim2.fromScale(1, 1)
    expand.Visible = false
    expand.Parent = G.hudParts.miniBox
    local corner = frame(expand, UDim2.fromOffset(23, 23), UDim2.new(1, -24, 1, -24), TH.C.PANEL, 0.14)
    corner.ZIndex = 31
    for _, sign in ipairs({ -1, 1 }) do
      local x = sign * 6
      local h = frame(corner, UDim2.fromOffset(7, 2), UDim2.new(0.5, x - (sign > 0 and 6 or 0), 0.5, -x), TH.C.TEXT)
      local v = frame(corner, UDim2.fromOffset(2, 7), UDim2.new(0.5, x, 0.5, -x - (sign < 0 and 5 or 0)), TH.C.TEXT)
      h.ZIndex, v.ZIndex = 32, 32
    end
    expand.Activated:Connect(function() setOpen(true) end)
  end
  UIS.InputBegan:Connect(function(io, gp)
    if gp or UIS:GetFocusedTextBox() then return end
    local k = io.KeyCode
    if k == Enum.KeyCode.Escape and open then setOpen(false) return end
    local jet = G.fly ~= nil and G.fly.d and G.fly.d.kind == "jet"
    local ground = G.drive ~= nil and not G.fly
    -- 12-02 用户「按m能放大地图 标点」：开喷气机也是 M（鼠标瞄准挪到 K）；开着的时候在地图上点一下 = 标目标点（CCRP 自动投弹）
    if (k == Enum.KeyCode.B and not jet and not (G.interiorOn and G.interiorOn())) or (k == Enum.KeyCode.M and not ground) then
      setOpen(not open)
    end
  end)
  G.frameConn("WtMap", function()
    if open then
      if not canOpen() or G.mapRoot.Parent ~= holder then setOpen(false) else refresh() end
    end
    if expand then
      local visible = not open and canOpen()
      if expand.Visible ~= visible then expand.Visible = visible end
    end
  end)
end

return WtMap

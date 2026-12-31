--!optimize 2
-- 沙盘建国（客户端）——设置（第八十七包）：总音量、移轴景深、阴影、屏幕边缘平移、界面大小。
--   一个居中的不透明窗（同出征窗的画法：深色底、细线、标题一行、分段键），首都、沙盘顶栏右边的「设置」打开；改了马上用上，
--   一秒后发给服务器存进首都存档（Capital.lua 的 prefs 命令），下次进来、换设备都还在。收到首都存档时按存的用上。
--   · 总音量：SoundService.Master（借来的爆炸特效 Fx.lua 建的那个组，别的声音都在它下面）
--   · 移轴景深：Look.lua 看 C.settings.dof；阴影：Lighting.GlobalShadows（手机上关掉更流畅）
--   · 屏幕边缘平移：Cam.lua 看 C.edgeScroll（只有触屏的设备不显示这一项）
--   · 界面大小：C.uiMul（UI.lua、Capital.lua 的整体缩放乘上它），发 prefs 事件让它们重排
local Prefs = {}

function Prefs.init(C)
  local Players = game:GetService("Players")
  local SoundService = game:GetService("SoundService")
  local Lighting = game:GetService("Lighting")
  local Th = C.Theme
  local T, F, S, A = Th.C, Th.F, Th.S, Th.A
  local L = C.G.L or function(zh) return zh end
  local U2 = UDim2.new
  local cam = workspace.CurrentCamera
  local pg = Players.LocalPlayer:WaitForChild("PlayerGui")
  local K = C.ui
  if not K then return end

  local P = { vol = 1, dof = true, shadow = true, edge = true, ui = 1 }
  C.prefs = P
  C.uiMul = 1
  local function apply()
    C.settings = C.settings or {}
    C.settings.dof = P.dof
    C.edgeScroll = P.edge
    pcall(function() Lighting.GlobalShadows = P.shadow end)
    pcall(function()
      local m = SoundService:FindFirstChild("Master")
      if m and m:IsA("SoundGroup") then m.Volume = P.vol end
    end)
    if C.uiMul ~= P.ui then
      C.uiMul = P.ui
      C.emit("prefs", P)
    end
  end
  C.applyPrefs = apply
  local sendAt = nil
  local function changed()
    apply()
    sendAt = os.clock() + 1
  end

  ---------------------------------------------------------------- 窗

  local gui = Instance.new("ScreenGui")
  gui.Name = "RtsPrefs"
  gui.ResetOnSpawn = false
  gui.IgnoreGuiInset = true
  gui.DisplayOrder = 12
  gui.Enabled = false
  gui.Parent = pg
  local box = K.frame(gui, U2(0, 560, 0, 430), U2(0.5, 0, 0.5, 0), T.PANEL, 0)
  box.AnchorPoint = Vector2.new(0.5, 0.5)
  box.Active = true
  K.stroke(box, A.line)
  local sc = Instance.new("UIScale")
  sc.Parent = box
  K.text(box, L("设置", "Settings"), S.sub + 4, F.body, T.TEXT, nil, U2(0, 28, 0, 20), U2(1, -56, 0, 26))
  K.line(box, U2(1, -56, 0, 1), U2(0, 28, 0, 56))
  -- 分段键（同出征窗：选中 = 底色亮一档 + 1 像素琥珀描边 + 贴底 2 像素琥珀线）
  local function segmented(parent, items, x, y, w, onPick)
    local f = K.frame(parent, U2(0, w * #items, 0, 30), U2(0, x, 0, y), T.PANEL, 1)
    local btns = {}
    local function show(i)
      for j, b in ipairs(btns) do
        local on = i == j
        b.b.BackgroundTransparency = on and 0 or 0.6
        b.b.BackgroundColor3 = on and T.SEL or T.RAISE
        b.s.Color = on and T.WARN or T.LINE
        b.s.Transparency = on and 0 or A.line
        b.u.Visible = on
        b.t.TextColor3 = on and T.TEXT or T.MUTE
      end
    end
    for i, it in ipairs(items) do
      local b = Instance.new("TextButton")
      b.AutoButtonColor = false
      b.Text = ""
      b.Size = U2(0, w - 4, 1, 0)
      b.Position = U2(0, (i - 1) * w, 0, 0)
      b.BorderSizePixel = 0
      b.BackgroundColor3 = T.RAISE
      b.BackgroundTransparency = 0.6
      b.Parent = f
      local s = K.stroke(b, A.line)
      local t = K.text(b, it, S.small, F.cond, T.MUTE, Enum.TextXAlignment.Center, U2(0, 0, 0, 6), U2(1, 0, 0, 17))
      local u = K.frame(b, U2(1, 0, 0, 2), U2(0, 0, 1, -2), T.WARN, 0)
      btns[i] = { b = b, s = s, t = t, u = u }
      b.MouseButton1Click:Connect(function()
        show(i)
        onPick(i)
      end)
    end
    return f, show
  end
  local rows = {}
  local function row(y, label, items, w, get, set, hint)
    local lab = K.text(box, label, S.small, F.cond, T.MUTE, nil, U2(0, 28, 0, y + 7), U2(0, 150, 0, 17))
    local f, show = segmented(box, items, 180, y, w, set)
    if hint then K.text(box, hint, S.tiny, F.cond, T.FAINT, nil, U2(0, 180, 0, y + 33), U2(1, -200, 0, 14)) end
    rows[#rows + 1] = { show = show, get = get }
    return f, lab
  end
  local VOLS = { 0, 0.25, 0.5, 0.75, 1 }
  row(78, L("总音量", "Master volume"), { L("关", "Off"), "25%", "50%", "75%", "100%" }, 64,
    function() local best, bd = 5, 9 for i, v in ipairs(VOLS) do if math.abs(v - P.vol) < bd then best, bd = i, math.abs(v - P.vol) end end return best end,
    function(i) P.vol = VOLS[i] changed() end)
  row(130, L("移轴景深", "Tilt-shift blur"), { L("开", "On"), L("关", "Off") }, 80,
    function() return P.dof and 1 or 2 end, function(i) P.dof = (i == 1) changed() end, L("远近两头轻轻糊一点，像在看沙盘", "Soft blur at the near and far ends"))
  row(196, L("阴影", "Shadows"), { L("开", "On"), L("关", "Off") }, 80,
    function() return P.shadow and 1 or 2 end, function(i) P.shadow = (i == 1) changed() end, L("手机上关掉更流畅", "Turn off on phones for smoother play"))
  local edgeRow, edgeLab = row(262, L("屏幕边缘平移", "Edge scrolling"), { L("开", "On"), L("关", "Off") }, 80,
    function() return P.edge and 1 or 2 end, function(i) P.edge = (i == 1) changed() end)
  local UIS3 = { 0.85, 1, 1.15 }
  row(310, L("界面大小", "Interface size"), { L("小", "Small"), L("中", "Medium"), L("大", "Large") }, 80,
    function() return (P.ui < 0.95 and 1) or (P.ui > 1.05 and 3) or 2 end, function(i) P.ui = UIS3[i] changed() end)
  K.text(box, L("存在首都存档里，换设备也在", "Saved with your capital"), S.tiny, F.cond, T.FAINT, nil, U2(0, 28, 1, -40), U2(0, 300, 0, 16))
  local closeB = K.button(box, L("关闭", "Close"), U2(0, 120, 0, 38), U2(1, -148, 1, -56), true)
  closeB.MouseButton1Click:Connect(function() C.closePrefs() end)

  local function refreshRows()
    for _, r in ipairs(rows) do r.show(r.get()) end
    -- 只有触屏的设备：没有鼠标，屏幕边缘平移用不上
    local touchOnly = C.isTouch == true
    edgeRow.Visible = not touchOnly
    edgeLab.Visible = not touchOnly
  end
  function C.openPrefs()
    refreshRows()
    gui.Enabled = true
  end
  function C.closePrefs()
    gui.Enabled = false
  end
  function C.prefsOpen() return gui.Enabled end

  -- 首都存档到了：按存的用上（自己刚改过、还没发出去的不让旧的盖掉）
  C.on("cap", function(m)
    if type(m) ~= "table" or type(m.prefs) ~= "table" or sendAt then return end
    for k, v in pairs(m.prefs) do
      if P[k] ~= nil and type(v) == type(P[k]) then P[k] = v end
    end
    apply()
    if gui.Enabled then refreshRows() end
  end)

  C.step("prefs", 95, function()
    if sendAt and os.clock() >= sendAt then
      sendAt = nil
      if C.capCmd then C.capCmd("prefs", { vol = P.vol, dof = P.dof, shadow = P.shadow, edge = P.edge, ui = P.ui }) end
    end
    if gui.Enabled then
      local vs = cam.ViewportSize
      sc.Scale = math.clamp(math.min(vs.X / 1280, vs.Y / 760), 0.6, 1.3)
    end
  end)
  apply()
end

return Prefs

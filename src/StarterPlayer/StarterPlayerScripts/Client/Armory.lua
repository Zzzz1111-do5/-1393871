--!optimize 2
-- 全面大战场（客户端）——武器测试场（用户 12-01「然后我需要一个训练场测试 我可以用我的准心发射所有可发射物 然后所有坦克 飞机 直升机排成三排
--   来测试不同角度的效果」；服务器 Main/Armory.lua）
--   · 人没有出生：这里一个自己的镜头——飞（WASD 平着走、E / 空格往上、Q 往下、Shift 快）或者走（G：贴着地面、眼睛离地 1.7 米），
--     鼠标锁在屏幕中间转视角（Tab 打开选单时放开鼠标）；滚轮 / 按住右键放大（Z 还原）；镜头飞不出测试场那一片
--   · 屏幕正中的准星：左键打出去（连发的武器按住），出膛点在镜头前下方一点；准星下是靶子就把它的名字、距离写在下面，
--     导引的武器追它（没有靶子：顺着准星线 / 飞向准星那一点）；弹道修正（B，默认开）：服务器按这一发真实的重力、阻力抬好，落在准星那一点
--   · 武器：Tab 选单（按组：坦克炮弹 / 机炮机枪 / 反坦克导弹 / 火箭弹 / 空空 / 空地 / 炸弹 / 防空导弹 / 火炮 / 空中支援 / 步兵，能搜），
--     数字键 1～0 直接换组（再按同一个键换组里下一种）、[ ] 组里上 / 下一种；核武器默认藏着（选单底下打开，只在没有对战的服务器能打）
--   · 靶子：R 重摆（打过的、打掉的）；Y 朝向（错开 / 正面 / 侧面 / 尾部朝我）；T 整体转 30°（Shift + T 反着转）；U 炮塔转 45°；
--     靶子头上写名字（科技树里的名字、战斗等级、哪个系）
--   · 回机库：按住 H 一秒，或者点「返回机库」
--   · 手机（G.mobile）：左下摇杆走、右边拖着转视角，右下「开火」（按住连发），上 / 下、换武器、重摆、朝向、回机库都是按钮
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local UIS = game:GetService("UserInputService")

local Armory = {}

function Armory.init(G)
  local me = Players.LocalPlayer
  local AR = require(RS:WaitForChild("ArmoryDefs"))
  local VD = require(RS:WaitForChild("VehDefs"))
  local AD = require(RS:WaitForChild("AirDefs"))
  local BAL = require(RS:WaitForChild("Ballistics"))
  local TT = require(RS:WaitForChild("TechTree"))
  local okWD, WD = pcall(function() return require(RS:WaitForChild("WtDamage", 10)) end)
  if not okWD then WD = nil end
  local Map = G.Map
  local TH = G.Theme
  local V3, CF, U2 = Vector3.new, CFrame.new, UDim2.new
  local function T(k, ...) return (G.T and G.T(k, ...)) or k end
  local function has(k) local s = T(k) return s ~= k end
  local mobile = G.mobile == true or (UIS.TouchEnabled and not UIS.KeyboardEnabled)
  local remote = nil
  local onMsg   -- 服务器发来的（下面定义）
  task.spawn(function()
    local f = RS:WaitForChild("Remotes", 30)
    remote = f and f:WaitForChild("Armory", 30) or nil
    if remote then remote.OnClientEvent:Connect(function(m) if G.try_ then G.try_(onMsg, m) else pcall(onMsg, m) end end) end
  end)
  local function send(...)
    local a = table.pack(...)
    if remote then pcall(function() remote:FireServer(table.unpack(a, 1, a.n)) end) end
  end

  local st = {
    on = false, info = nil, pos = V3(), yaw = 0, pitch = 0, walk = false, fov = 70, zoomHold = false,
    picker = false, key = nil, grp = "tank", lastIn = {}, fcs = true, showNuke = false,
    trig = false, nextFire = 0, aimT = 0, tgt = nil, aimPt = nil, holdH = nil, search = "",
    mode = "stagger", rot = 0, tur = 0, left = 0, total = 0, fired = 0, move = V3(), look = Vector2.new(),
  }
  G.armoryOn = function() return st.on end
  G.armoryState = function() return st end   -- 测试用

  ---------------------------------------------------------------- 武器的名字、说明

  local list = AR.list()
  local function wname(E)
    local w = AR.weapon(E)
    if E.src == "vd" then return has("vw." .. E.wid) and T("vw." .. E.wid) or string.upper(E.wid) end
    if E.src == "ad" then return has("aw." .. E.wid) and T("aw." .. E.wid) or string.upper(E.wid) end
    if E.src == "inf" then return has("weapon." .. E.wid) and T("weapon." .. E.wid) or string.upper(E.wid) end
    if E.src == "fort" then return has("fw." .. E.wid) and T("fw." .. E.wid) or string.upper(E.wid) end
    if E.src == "tac" then return T("tac." .. E.wid) end
    if E.key == "s:binoc" then return T("arm.w.binoc") end
    if E.key == "s:wtarty" then return T("arm.w.wtarty") end
    return (w and w.id) or E.key
  end
  -- 带着它的车 / 飞机（选单第二行、组头）
  local function carrierName(E)
    local k = AR.carrier(E)
    if not k then
      if E.src == "fort" then return T("arm.fort") end
      if E.src == "inf" then return T("arm.infantry") end
      return nil
    end
    return T(k)
  end
  -- 弹种那一行（坦克炮弹：型号 + 弹种全称；别的：导引方式 / 类型）
  local GUIDE_K = { ir = "arm.gd.ir", radar = "arm.gd.radar", laser = "arm.gd.laser", gps = "arm.gd.gps", tv = "arm.gd.tv", arm = "arm.gd.arm", cmd = "arm.gd.cmd" }
  local function subLine(E)
    if E.am then
      local a = BAL.AMMO[E.am]
      local kd = BAL.kindOf(E.am)
      return BAL.desig(E.am) .. "  " .. ((kd and has("ammo.t." .. kd)) and T("ammo.t." .. kd) or (a and a.name or E.am))
    end
    local w = AR.weapon(E)
    if E.src == "ad" and w and w.guide and GUIDE_K[w.guide] then return T(GUIDE_K[w.guide]) end
    if E.guide == "line" then return T("arm.gd.line") end
    if E.guide == "pursuit" then return T("arm.gd.ir") end
    return carrierName(E) or ""
  end
  -- 数据一行：穿深（0 / 1000 米）、初速、单发 / 连发、导引
  -- 穿深只写打装甲的（空空 / 防空导弹、火炮、空中支援、核弹按近炸 / 爆破算，WtDamage 没有它们自己的穿深，写出来是兜底的数）
  local NO_PEN = { aam = true, sam = true, arty = true, strike = true, nuke = true }
  local function penOf(E, d)
    if not (WD and WD.pen) or NO_PEN[E.grp] then return nil end
    local w
    if E.am then w = { ammo = E.am }
    elseif E.src == "ad" then
      local aw = AD.W[E.wid]
      w = aw and (aw.kind == "gun") and { id = aw.id, kind = "gun" } or aw
    elseif E.src == "vd" then w = VD.W[E.wid]
    elseif E.src == "inf" then local C = G.Config.Weapons[E.wid] w = C and { id = E.wid, kind = C.kind } or nil
    else return nil end
    if not w then return nil end
    local ok, p, a = pcall(WD.pen, w, d)
    if not ok or type(p) ~= "number" then return nil end
    return math.floor(p + 0.5), a
  end
  local function speedOf(E)
    if E.am then local a = BAL.AMMO[E.am] return a and a.v0 or nil end
    local w = AR.weapon(E)
    if w and type(w.speed) == "number" and w.speed > 0 then return math.floor(w.speed / 2.8 + 0.5) end
    return nil
  end
  local function statsLine(E)
    local bits = {}
    local p0, a = penOf(E, 0)
    if p0 and a then
      local p1 = penOf(E, 1000)
      if a.t == "ke" and p1 and p1 ~= p0 then table.insert(bits, T("arm.pen2", p0, p1))
      else table.insert(bits, T("arm.pen", p0)) end
    end
    local sp = speedOf(E)
    if sp then table.insert(bits, T("arm.v0", sp)) end
    if E.auto then table.insert(bits, T("arm.auto", math.floor(60 / E.rate + 0.5))) else table.insert(bits, T("arm.single")) end
    if E.guide == "line" then table.insert(bits, T("arm.gl")) elseif E.guide == "home" then table.insert(bits, T("arm.gh"))
    elseif E.guide == "pursuit" then table.insert(bits, T("arm.gp")) end
    return table.concat(bits, "  ·  ")
  end

  ---------------------------------------------------------------- 界面

  local gui = Instance.new("ScreenGui")
  gui.Name = "Armory"
  gui.ResetOnSpawn = false
  gui.IgnoreGuiInset = true
  gui.DisplayOrder = 14   -- 机库（12）、局内出击页（13）上面，观战（15）、挂载表（22）、设置（30）、加载画面（44）下面
  gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
  gui.Enabled = false
  gui.Parent = me:WaitForChild("PlayerGui")
  local labels = Instance.new("Folder")   -- 靶子头上的名字（BillboardGui，挂在实体的 Root 上）
  labels.Name = "ArmoryLabels"
  labels.Parent = me:WaitForChild("PlayerGui")

  local root = Instance.new("Frame")
  root.Name = "Root"
  root.BackgroundTransparency = 1
  root.Size = U2(1, 0, 1, 0)
  root.Parent = gui
  local scale = Instance.new("UIScale")
  scale.Parent = root
  local function fit()
    local c = workspace.CurrentCamera
    local vp = c and c.ViewportSize or Vector2.new(1280, 720)
    local s = math.clamp(math.min(vp.X / (mobile and 1000 or 1280), vp.Y / (mobile and 500 or 720)), 0.45, 2) * (G.uiScaleK or 1)
    scale.Scale = s
    root.Size = U2(1 / s, 0, 1 / s, 0)
  end
  fit()
  pcall(function() workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fit) end)

  local function frame(parent, size, pos, col, tr, anchor)
    local f = Instance.new("Frame")
    f.Size, f.Position = size, pos or U2()
    if anchor then f.AnchorPoint = anchor end
    f.BackgroundColor3, f.BackgroundTransparency, f.BorderSizePixel = col or TH.C.PANEL, tr or 1, 0
    f.Parent = parent
    return f
  end
  local function text(parent, str, size, pos, ts, col, font, ax)
    local t = Instance.new("TextLabel")
    t.BackgroundTransparency = 1
    t.Size, t.Position = size, pos or U2()
    t.Font = font or TH.F.body
    t.TextSize = ts or TH.S.body
    t.TextColor3 = col or TH.C.TEXT
    t.TextXAlignment = ax or Enum.TextXAlignment.Left
    t.TextTruncate = Enum.TextTruncate.AtEnd
    t.Text = str or ""
    t.Parent = parent
    return t
  end
  local function onField(t)   -- 战场上的字：黑描边
    t.TextStrokeColor3 = TH.C.INK
    t.TextStrokeTransparency = TH.A.stroke
    return t
  end
  local function button(parent, str, size, pos, primary)
    local b = TH.button(parent, str, size, pos, primary)
    b.TextSize = TH.S.small
    return b
  end

  -- 准星（正中，HUD 亮绿：同车上、飞机上的瞄准符号）：四条短线 + 中心点；准星下是靶子时四个角括起来
  local HUD = TH.C.HUD
  local cross = frame(root, U2(0, 64, 0, 64), U2(0.5, 0, 0.5, 0), nil, 1, Vector2.new(0.5, 0.5))
  cross.Name = "Cross"
  for _, b in ipairs({ { 2, 12, 31, 8 }, { 2, 12, 31, 44 }, { 12, 2, 8, 31 }, { 12, 2, 44, 31 } }) do
    local l = frame(cross, U2(0, b[1], 0, b[2]), U2(0, b[3], 0, b[4]), HUD, 0)
    local s = Instance.new("UIStroke")
    s.Color, s.Thickness, s.Transparency = TH.C.INK, 1, 0.55
    s.Parent = l
  end
  local dot = frame(cross, U2(0, 3, 0, 3), U2(0.5, 0, 0.5, 0), HUD, 0, Vector2.new(0.5, 0.5))
  dot.Name = "Dot"
  local brackets = frame(cross, U2(1, 16, 1, 16), U2(0.5, 0, 0.5, 0), nil, 1, Vector2.new(0.5, 0.5))
  brackets.Name = "Lock"
  for _, c in ipairs({ { 0, 0 }, { 1, 0 }, { 0, 1 }, { 1, 1 } }) do
    local h = frame(brackets, U2(0, 12, 0, 2), U2(c[1], c[1] == 1 and -12 or 0, c[2], c[2] == 1 and -2 or 0), TH.C.BAD, 0)
    local v = frame(brackets, U2(0, 2, 0, 12), U2(c[1], c[1] == 1 and -2 or 0, c[2], c[2] == 1 and -12 or 0), TH.C.BAD, 0)
    h.Name, v.Name = "H", "V"
  end
  brackets.Visible = false
  local aimInfo = onField(text(root, "", U2(0, 420, 0, 20), U2(0.5, -210, 0.5, 40), TH.S.small, TH.C.TEXT, TH.F.bold, Enum.TextXAlignment.Center))
  aimInfo.Name = "AimInfo"
  local aimSub = onField(text(root, "", U2(0, 420, 0, 16), U2(0.5, -210, 0.5, 60), TH.S.tiny, TH.C.MUTE, TH.F.mono, Enum.TextXAlignment.Center))
  aimSub.Name = "AimSub"
  local holdBar = frame(root, U2(0, 160, 0, 3), U2(0.5, -80, 0.5, 82), TH.C.LINE, 0.82)
  holdBar.Name = "HoldH"
  local holdFill = frame(holdBar, U2(0, 0, 1, 0), nil, TH.C.TEXT, 0)
  holdBar.Visible = false

  -- 左上：标题、在哪、几排靶子、朝向
  local info = TH.panel(root, U2(0, 330, 0, 106), U2(0, 16, 0, 16))
  info.Name = "Info"
  local infoTitle = text(info, T("arm.title"), U2(1, -24, 0, 24), U2(0, 12, 0, 8), TH.S.title, TH.C.TEXT, TH.F.title)
  local infoWhere = text(info, "", U2(1, -24, 0, 16), U2(0, 12, 0, 34), TH.S.small, TH.C.MUTE)
  local infoRows = text(info, "", U2(1, -24, 0, 16), U2(0, 12, 0, 52), TH.S.small, TH.C.TEXT)
  local infoMode = text(info, "", U2(1, -24, 0, 16), U2(0, 12, 0, 70), TH.S.small, TH.C.TEXT)
  local infoLeft = text(info, "", U2(1, -24, 0, 14), U2(0, 12, 0, 88), TH.S.tiny, TH.C.WARN)
  infoWhere.Name, infoRows.Name, infoMode.Name, infoLeft.Name = "Where", "Rows", "Mode", "Left"
  local _ = infoTitle

  -- 中下：现在的武器（组、名字、弹种 / 导引、数据、怎么打）+ 装填条
  local card = TH.panel(root, U2(0, 520, 0, 96), U2(0.5, 0, 1, -16), Vector2.new(0.5, 1))
  card.Name = "Weapon"
  local cardGrp = text(card, "", U2(1, -24, 0, 14), U2(0, 12, 0, 8), TH.S.tiny, TH.C.MUTE, TH.F.bold)
  local cardName = text(card, "", U2(1, -24, 0, 22), U2(0, 12, 0, 22), TH.S.sub, TH.C.TEXT, TH.F.bold)
  local cardSub = text(card, "", U2(1, -24, 0, 16), U2(0, 12, 0, 45), TH.S.small, TH.C.TEXT)
  local cardStats = text(card, "", U2(1, -24, 0, 16), U2(0, 12, 0, 62), TH.S.tiny, TH.C.MUTE, TH.F.mono)
  local cardHow = text(card, "", U2(1, -24, 0, 14), U2(0, 12, 0, 78), TH.S.tiny, TH.C.FAINT)
  cardGrp.Name, cardName.Name, cardSub.Name, cardStats.Name, cardHow.Name = "Group", "Name", "Sub", "Stats", "How"
  local reload = frame(card, U2(1, 0, 0, 2), U2(0, 0, 1, -2), TH.C.WARN, 0)
  reload.Name = "Reload"
  reload.Size = U2(0, 0, 0, 2)

  -- 右上：几个键（手机上就是按钮；电脑上鼠标放开时也能点）
  local bar = frame(root, U2(0, 560, 0, 30), U2(1, -16, 0, 16), nil, 1, Vector2.new(1, 0))
  bar.Name = "Buttons"
  local bl = Instance.new("UIListLayout")
  bl.FillDirection = Enum.FillDirection.Horizontal
  bl.HorizontalAlignment = Enum.HorizontalAlignment.Right
  bl.SortOrder = Enum.SortOrder.LayoutOrder
  bl.Padding = UDim.new(0, 6)
  bl.Parent = bar
  local btns = {}
  local function barBtn(name, key, w, f)
    local b = button(bar, "", U2(0, w, 1, 0))
    b.Name = name
    b.LayoutOrder = #bar:GetChildren()
    b.MouseButton1Click:Connect(f)
    btns[name] = { b = b, key = key }
    return b
  end

  -- 右边：键位说明（电脑）
  local keys = TH.panel(root, U2(0, 250, 0, 0), U2(1, -16, 0, 54), Vector2.new(1, 0))
  keys.Name = "Keys"
  keys.AutomaticSize = Enum.AutomaticSize.Y
  local kl = Instance.new("UIListLayout")
  kl.SortOrder = Enum.SortOrder.LayoutOrder
  kl.Padding = UDim.new(0, 1)
  kl.Parent = keys
  local kp = Instance.new("UIPadding")
  kp.PaddingTop, kp.PaddingBottom, kp.PaddingLeft, kp.PaddingRight = UDim.new(0, 8), UDim.new(0, 8), UDim.new(0, 10), UDim.new(0, 10)
  kp.Parent = keys
  local KEYLINES = { "arm.k.move", "arm.k.up", "arm.k.fast", "arm.k.walk", "arm.k.fire", "arm.k.zoom", "arm.k.pick", "arm.k.grp",
    "arm.k.reset", "arm.k.mode", "arm.k.rot", "arm.k.tur", "arm.k.fcs", "arm.k.back" }
  local keyLabels = {}
  for i, k in ipairs(KEYLINES) do
    local t = text(keys, "", U2(1, 0, 0, 15), nil, TH.S.tiny, TH.C.MUTE)
    t.LayoutOrder = i
    keyLabels[k] = t
  end
  keys.Visible = not mobile

  ---------------------------------------------------------------- 选单（Tab）
  local picker = TH.panel(root, U2(0, 620, 1, -150), U2(0, 16, 0, 134))
  picker.Name = "Picker"
  picker.Visible = false
  picker.ZIndex = 5
  local pTitle = text(picker, T("arm.pick"), U2(0, 200, 0, 24), U2(0, 12, 0, 8), TH.S.sub, TH.C.TEXT, TH.F.title)
  pTitle.Name = "Title"
  local search = Instance.new("TextBox")
  search.Name = "Search"
  search.Size, search.Position = U2(0, 230, 0, 26), U2(1, -284, 0, 8)
  search.BackgroundColor3, search.BackgroundTransparency, search.BorderSizePixel = TH.C.RAISE, 0.1, 0
  search.Font, search.TextSize, search.TextColor3 = TH.F.body, TH.S.small, TH.C.TEXT
  search.PlaceholderText = T("arm.search")
  search.PlaceholderColor3 = TH.C.FAINT
  search.Text = ""
  search.ClearTextOnFocus = false
  search.TextXAlignment = Enum.TextXAlignment.Left
  TH.corner(search)
  TH.stroke(search)
  local sp = Instance.new("UIPadding")
  sp.PaddingLeft = UDim.new(0, 8)
  sp.Parent = search
  search.Parent = picker
  local pClose = button(picker, "×", U2(0, 30, 0, 26), U2(1, -42, 0, 8))
  pClose.Name = "Close"
  local tabs = frame(picker, U2(0, 150, 1, -84), U2(0, 12, 0, 42))
  tabs.Name = "Groups"
  local tl = Instance.new("UIListLayout")
  tl.SortOrder = Enum.SortOrder.LayoutOrder
  tl.Padding = UDim.new(0, 4)
  tl.Parent = tabs
  local items = Instance.new("ScrollingFrame")
  items.Name = "Items"
  items.Size, items.Position = U2(1, -186, 1, -84), U2(0, 174, 0, 42)
  items.BackgroundTransparency = 1
  items.BorderSizePixel = 0
  items.ScrollBarThickness = 4
  items.ScrollBarImageColor3 = TH.C.MUTE
  items.CanvasSize = U2()
  items.AutomaticCanvasSize = Enum.AutomaticSize.Y
  items.ScrollingDirection = Enum.ScrollingDirection.Y
  items.Parent = picker
  local il = Instance.new("UIListLayout")
  il.SortOrder = Enum.SortOrder.LayoutOrder
  il.Padding = UDim.new(0, 3)
  il.Parent = items
  local foot = frame(picker, U2(1, -24, 0, 28), U2(0, 12, 1, -38))
  foot.Name = "Foot"
  local fcsBtn = button(foot, "", U2(0, 180, 1, 0), U2(0, 0, 0, 0))
  fcsBtn.Name = "Fcs"
  local nukeBtn = button(foot, "", U2(0, 200, 1, 0), U2(0, 188, 0, 0))
  nukeBtn.Name = "ShowNuke"

  ---------------------------------------------------------------- 选武器

  local function entry(key) return key and list.byKey[key] or nil end
  local function groupOk(g)
    if g == "nuke" then return st.showNuke and st.info ~= nil and st.info.nukeOk == true end
    return #(list.byGrp[g] or {}) > 0
  end
  local refreshCard
  local function select(key)
    local E = entry(key)
    if not E then return end
    if st.trig then
      st.trig = false
      send("trig", false)
    end
    st.key = key
    st.grp = E.grp
    st.lastIn[E.grp] = key
    if refreshCard then refreshCard() end
  end
  G.armorySelect = select   -- 测试用
  -- 组里下一种 / 上一种
  local function cycle(dir)
    local g = list.byGrp[st.grp] or {}
    if #g == 0 then return end
    local i = 1
    for j, E in ipairs(g) do if E.key == st.key then i = j end end
    select(g[((i - 1 + dir) % #g) + 1].key)
  end
  -- 换组（数字键）：到了这一组先选上次用的那种，已经在这一组就换下一种
  local function pickGroup(g)
    if not groupOk(g) then return end
    if st.grp == g and st.key and entry(st.key) and entry(st.key).grp == g then cycle(1) return end
    local k = st.lastIn[g] or (list.byGrp[g][1] and list.byGrp[g][1].key)
    if k then select(k) end
  end

  local renderList
  local function itemRow(E, order, header)
    local b = Instance.new("TextButton")
    b.Name = "W_" .. E.key
    b.LayoutOrder = order
    b.AutoButtonColor = false
    b.Text = ""
    b.Size = U2(1, -8, 0, header and 50 or 40)
    b.BackgroundColor3, b.BorderSizePixel = TH.C.PANEL, 0
    b.BackgroundTransparency = 0.35
    b.Parent = items
    TH.corner(b)
    local s = TH.stroke(b)
    local on = E.key == st.key
    if on then s.Color, s.Transparency = TH.C.WARN, 0 end
    local y = 3
    if header then
      text(b, header, U2(1, -16, 0, 14), U2(0, 8, 0, y), TH.S.tiny, TH.C.MUTE, TH.F.bold).Name = "Head"
      y += 14
    end
    local n = text(b, E.am and (BAL.desig(E.am)) or wname(E), U2(1, -16, 0, 18), U2(0, 8, 0, y), TH.S.body, TH.C.TEXT, TH.F.bold)
    n.Name = "Label"
    local sub = subLine(E)
    if sub == "" then sub = carrierName(E) or "" end
    text(b, sub, U2(1, -16, 0, 14), U2(0, 8, 0, y + 18), TH.S.tiny, TH.C.MUTE).Name = "Sub"
    if on then
      local u = frame(b, U2(1, 0, 0, 2), U2(0, 0, 1, -2), TH.C.WARN, 0)
      u.Name = "PickLine"
    end
    b.MouseEnter:Connect(function() if E.key ~= st.key then s.Transparency = TH.A.lineHi end end)
    b.MouseLeave:Connect(function() if E.key ~= st.key then s.Transparency = TH.A.line end end)
    b.MouseButton1Click:Connect(function()
      select(E.key)
      renderList()
      if not mobile then st.picker = false end
    end)
    return b
  end
  -- 列表：现在这一组（搜索时搜全部）；坦克炮弹按炮分节（节头写炮和哪辆车带着）
  function renderList()
    for _, c in ipairs(items:GetChildren()) do if c:IsA("GuiObject") then c:Destroy() end end
    local q = string.lower(st.search or "")
    local n, lastW = 0, nil
    for _, E in ipairs(list.entries) do
      local inGrp = (q == "") and E.grp == st.grp
      local hit = false
      if q ~= "" and groupOk(E.grp) then
        local hay = string.lower(wname(E) .. " " .. (E.am and BAL.desig(E.am) or "") .. " " .. subLine(E) .. " " .. (carrierName(E) or "") .. " " .. E.key)
        hit = string.find(hay, q, 1, true) ~= nil
      end
      if inGrp or hit then
        n += 1
        local head = nil
        if (E.am or E.grp == "tank") and E.wid ~= lastW then
          local c = carrierName(E)
          head = wname(E) .. (c and ("  ·  " .. c) or "")
        end
        lastW = E.wid
        itemRow(E, n, head)
      end
    end
    if n == 0 then text(items, T("arm.none"), U2(1, 0, 0, 20), nil, TH.S.small, TH.C.MUTE).LayoutOrder = 1 end
  end
  local tabBtns = {}
  local function renderTabs()
    for g, b in pairs(tabBtns) do
      b.Visible = groupOk(g)
      TH.setSelected(b, g == st.grp)
    end
  end
  for i, g in ipairs(AR.GROUPS) do
    local b = button(tabs, T("arm.g." .. g), U2(1, 0, 0, 28))
    b.Name = "G_" .. g
    b.LayoutOrder = i
    b.TextXAlignment = Enum.TextXAlignment.Left
    local pd = Instance.new("UIPadding")
    pd.PaddingLeft = UDim.new(0, 8)
    pd.Parent = b
    b.MouseButton1Click:Connect(function()
      st.grp = g
      st.search = ""
      search.Text = ""
      renderTabs()
      renderList()
    end)
    tabBtns[g] = b
  end
  search:GetPropertyChangedSignal("Text"):Connect(function()
    st.search = search.Text
    if picker.Visible then renderList() end
  end)
  pClose.MouseButton1Click:Connect(function() st.picker = false end)
  local function renderFoot()
    fcsBtn.Text = T(st.fcs and "arm.fcsOn" or "arm.fcsOff")
    TH.setPicked(fcsBtn, st.fcs)
    nukeBtn.Visible = st.info ~= nil and st.info.nukeOk == true
    nukeBtn.Text = T(st.showNuke and "arm.nukeOn" or "arm.nukeOff")
    TH.setPicked(nukeBtn, st.showNuke)
  end
  fcsBtn.MouseButton1Click:Connect(function()
    st.fcs = not st.fcs
    renderFoot()
    if refreshCard then refreshCard() end
  end)
  nukeBtn.MouseButton1Click:Connect(function()
    st.showNuke = not st.showNuke
    if not st.showNuke and st.grp == "nuke" then pickGroup("tank") end
    renderFoot()
    renderTabs()
    renderList()
  end)

  local GROUP_KEY = { [Enum.KeyCode.One] = "tank", [Enum.KeyCode.Two] = "ac", [Enum.KeyCode.Three] = "atgm", [Enum.KeyCode.Four] = "rkt",
    [Enum.KeyCode.Five] = "aam", [Enum.KeyCode.Six] = "agm", [Enum.KeyCode.Seven] = "bomb", [Enum.KeyCode.Eight] = "sam",
    [Enum.KeyCode.Nine] = "arty", [Enum.KeyCode.Zero] = "strike" }

  function refreshCard()
    local E = entry(st.key)
    if not E then
      cardGrp.Text, cardName.Text, cardSub.Text, cardStats.Text, cardHow.Text = "", T("arm.noWeapon"), "", "", ""
      return
    end
    local gi = table.find(AR.GROUPS, E.grp) or 0
    cardGrp.Text = string.upper(T("arm.g." .. E.grp)) .. ((gi >= 1 and gi <= 10) and ("  ·  " .. tostring(gi % 10)) or "")
    local c = carrierName(E)
    if E.am then   -- 坦克炮弹：弹的型号 + 弹种；下一行是哪门炮、哪辆车
      cardName.Text = subLine(E)
      cardSub.Text = wname(E) .. (c and ("  ·  " .. c) or "")
    else
      cardName.Text = wname(E) .. ((c and E.src ~= "inf" and E.src ~= "fort") and ("  ·  " .. c) or "")
      cardSub.Text = subLine(E)
    end
    cardStats.Text = statsLine(E)
    local howK = E.auto and "arm.h.hold" or "arm.h.click"
    if E.how == "varty" or E.how == "farty" or E.how == "mortar" or E.how == "binoc" or E.how == "wtarty" or E.how == "tac" then howK = "arm.h.ground" end
    cardHow.Text = T(howK) .. "   " .. T(st.fcs and "arm.fcsOn" or "arm.fcsOff")
  end

  ---------------------------------------------------------------- 按钮

  local function setMode(m)
    send("mode", m, workspace.CurrentCamera.CFrame.Position)
  end
  local MODES = { "stagger", "front", "side", "rear" }
  local function nextMode()
    local i = table.find(MODES, st.mode) or 1
    setMode(MODES[i % #MODES + 1])
  end
  local function leave() send("leave") end
  barBtn("BtnPick", "arm.b.pick", 96, function() st.picker = not st.picker end)
  barBtn("BtnReset", "arm.b.reset", 96, function() send("reset") end)
  barBtn("BtnMode", "arm.b.mode", 104, nextMode)
  barBtn("BtnRot", "arm.b.rot", 84, function() send("rot", 30) end)
  barBtn("BtnTur", "arm.b.tur", 84, function() send("turret", 45) end)
  local backB = barBtn("BtnBack", "arm.b.back", 96, function()
    pcall(function() G.R.Act:FireServer("armoryLeave") end)
  end)
  backB.TextColor3 = TH.C.TEXT
  local _ = leave

  -- 手机：左下摇杆、右下开火、上 / 下
  local mob = frame(root, U2(1, 0, 1, 0), nil, nil, 1)
  mob.Name = "Mobile"
  mob.Visible = mobile
  local stick = frame(mob, U2(0, 130, 0, 130), U2(0, 40, 1, -170), TH.C.PANEL, 0.6)
  stick.Name = "Stick"
  TH.corner(stick, 65)
  TH.stroke(stick)
  local knob = frame(stick, U2(0, 50, 0, 50), U2(0.5, -25, 0.5, -25), TH.C.TEXT, 0.4)
  TH.corner(knob, 25)
  local fireB = Instance.new("TextButton")
  fireB.Name = "Fire"
  fireB.Size, fireB.Position = U2(0, 110, 0, 110), U2(1, -150, 1, -260)
  fireB.BackgroundColor3, fireB.BackgroundTransparency, fireB.BorderSizePixel = TH.C.PANEL, 0.3, 0
  fireB.Text = T("arm.fire")
  fireB.Font, fireB.TextSize, fireB.TextColor3 = TH.F.bold, TH.S.sub, TH.C.TEXT
  TH.corner(fireB, 55)
  TH.stroke(fireB, true)
  fireB.Parent = mob
  local upB = button(mob, "▲", U2(0, 56, 0, 44), U2(1, -80, 1, -140))
  upB.Name = "Up"
  local dnB = button(mob, "▼", U2(0, 56, 0, 44), U2(1, -80, 1, -88))
  dnB.Name = "Down"
  local walkB = button(mob, "", U2(0, 72, 0, 44), U2(1, -160, 1, -88))
  walkB.Name = "Walk"

  ---------------------------------------------------------------- 开火

  local function camCF() return workspace.CurrentCamera.CFrame end
  local function muzzle()
    local c = camCF()
    return c.Position + c.LookVector * 3 - V3(0, 1.2, 0)
  end
  local function localSound(E, o)
    local w = AR.weapon(E)
    pcall(function()
      local h = E.how
      if h == "bal" or h == "vshell" or h == "fshell" then
        if w and (w.fx == "tank" or E.am) and not E.auto then G.sfx("tankGun", o, { vol = 0.7 })
        elseif G.gunSnd then G.gunSnd("arm:" .. E.key, "ac", o, E.rate, w and w.cal or 0.2, true) end
      elseif h == "agun" or h == "agl" or h == "flak" then
        if G.gunSnd then G.gunSnd("arm:" .. E.key, "ac", o, E.rate, w and w.cal or 0.2, true) end
      elseif h == "vgun" or h == "fgun" or h == "igun" then
        if G.gunSnd then G.gunSnd("arm:" .. E.key, (w and w.snd) or "mg762", o, E.rate, nil, true) end
      elseif h == "vatgm" or h == "aam" or h == "agm" or h == "vsam" or h == "lock" or h == "nuke" then
        if G.sfx then G.sfx("msl", o) end
      elseif h == "vrkt" or h == "arkt" or h == "proj" then
        if G.sfx then G.sfx("rkt", o) end
      elseif h == "bomb" then
        if G.sfx then G.sfx("bombRel", o) end
      end
    end)
  end
  local function fireOnce()
    local E = entry(st.key)
    if not E or not st.on then return end
    if E.auto then return end
    local t = os.clock()
    if t < st.nextFire then return end
    st.nextFire = t + E.rate
    local o = muzzle()
    send("fire", E.key, o, camCF().LookVector, st.tgt or false, st.aimPt or false, st.fcs)
    st.fired += 1
    localSound(E, o)
    if G.shake and (E.how == "bal" or E.how == "vshell") and not E.auto then G.shake(0.12) end
  end
  local function trigger(on)
    local E = entry(st.key)
    if on then
      if not E then return end
      if E.auto then
        if not st.trig then
          st.trig = true
          st.trigT = 0
          send("aim", camCF().Position, camCF().LookVector, st.tgt or false, st.aimPt or false)
          send("trig", E.key, st.fcs)
        end
      else
        fireOnce()
      end
    elseif st.trig then
      st.trig = false
      send("trig", false)
      if G.gunSndOff then pcall(G.gunSndOff, "arm:" .. tostring(st.key)) end
    end
  end
  G.armoryFire = function() trigger(true) trigger(false) end   -- 测试用

  fireB.MouseButton1Down:Connect(function() trigger(true) end)
  fireB.MouseButton1Up:Connect(function() trigger(false) end)
  fireB.MouseLeave:Connect(function() trigger(false) end)

  ---------------------------------------------------------------- 靶子头上的名字

  local tagOf = {}   -- [实体模型] = BillboardGui
  local function nameOfEm(em)
    local tk = em:GetAttribute("TreeKey")
    local keysS = em:GetAttribute("ArmKeys")
    if type(keysS) == "string" and keysS ~= "" then
      local names = {}
      for k in string.gmatch(keysS, "[^,]+") do
        names[#names + 1] = T("tree." .. k)
        if #names >= 2 then break end
      end
      return table.concat(names, " / ")
    end
    if type(tk) == "string" then return T("tree." .. tk) end
    return T("veh." .. tostring(em:GetAttribute("Model") or "?"))
  end
  local function subOfEm(em)
    local tk = em:GetAttribute("TreeKey")
    local it = type(tk) == "string" and TT.byKey[tk] or nil
    if it then
      local N = TT.NAT[it.nat]
      return T("arm.tagBr", TT.brText(it.br), N and G.L(N.name, N.en) or it.nat)
    end
    return T("arm.tagExtra")
  end
  local function addTag(em)
    if tagOf[em] or not em:GetAttribute("ArmTarget") then return end
    local r = em:FindFirstChild("Root")
    if not r then return end
    local bb = Instance.new("BillboardGui")
    bb.Name = "Tag_" .. tostring(em:GetAttribute("EntId") or em.Name)
    bb.Adornee = r
    bb.Size = UDim2.fromOffset(180, 34)
    bb.StudsOffsetWorldSpace = V3(0, r.Size.Y / 2 + 5, 0)
    bb.MaxDistance = 700
    bb.LightInfluence = 0
    bb.AlwaysOnTop = false
    local n = onField(text(bb, nameOfEm(em), U2(1, 0, 0, 18), nil, TH.S.small, TH.C.TEXT, TH.F.bold, Enum.TextXAlignment.Center))
    n.Name = "Name"
    local s = onField(text(bb, subOfEm(em), U2(1, 0, 0, 14), U2(0, 0, 0, 18), TH.S.tiny, TH.C.MUTE, TH.F.body, Enum.TextXAlignment.Center))
    s.Name = "Sub"
    bb.Parent = labels
    tagOf[em] = bb
    em.AncestryChanged:Connect(function(_, parent)
      if parent == nil and tagOf[em] then
        tagOf[em]:Destroy()
        tagOf[em] = nil
      end
    end)
  end
  local function clearTags()
    for em, bb in pairs(tagOf) do bb:Destroy() tagOf[em] = nil end
  end
  local entsConn = nil
  local function watchEnts(on)
    if entsConn then entsConn:Disconnect() entsConn = nil end
    if not on then clearTags() return end
    local ents = workspace:FindFirstChild("Ents")
    if not ents then return end
    for _, em in ipairs(ents:GetChildren()) do addTag(em) end
    entsConn = ents.ChildAdded:Connect(function(em)
      task.defer(function() if st.on then addTag(em) end end)   -- 属性跟着模型一起到（ArmTarget 在放进 Ents 之前就设了）；晚一帧再看
    end)
  end
  -- 服务器摆好靶子以后才设 ArmTarget：每秒补看一遍还没挂上名字的
  local tagScanT = 0

  ---------------------------------------------------------------- 镜头

  local rp = RaycastParams.new()
  rp.FilterType = Enum.RaycastFilterType.Exclude
  rp.IgnoreWater = true
  local groundP = RaycastParams.new()
  groundP.FilterType = Enum.RaycastFilterType.Include
  groundP.IgnoreWater = false
  local function groundY(x, z)
    local okT, terr = pcall(function() return workspace.Terrain end)
    if okT and terr then
      groundP.FilterDescendantsInstances = { terr }
      local top = (Map.MAXH or 3000) + 300
      local hit = workspace:Raycast(V3(x, top, z), V3(0, -top - 2000, 0), groundP)
      if hit then return hit.Position.Y end
    end
    return (Map.ground and Map.ground(x, z)) or Map.height(x, z)
  end
  local function clampPos(p)
    local I = st.info
    if not I then return p end
    local c = I.c
    local d = V3(p.X - c.X, 0, p.Z - c.Z)
    if d.Magnitude > I.R then
      local q = c + d.Unit * I.R
      p = V3(q.X, p.Y, q.Z)
    end
    local g = groundY(p.X, p.Z)
    local y = math.clamp(p.Y, g + 2, math.max(g + 2, c.Y + I.up))   -- 山比上限还高：贴着山顶
    return V3(p.X, y, p.Z)
  end
  local function lookVec() return CFrame.fromEulerAnglesYXZ(st.pitch, st.yaw, 0).LookVector end

  -- 准星下：先打实体的命中盒、地形、地图上的房子（同服务器的弹打到的那些）；打不到（远处没有体素的地方）按地图的高度函数找落点
  local function aimProbe(cf)
    local fl = { labels }
    local vf = G.viewFolder
    if vf then fl[#fl + 1] = vf end
    rp.FilterDescendantsInstances = fl
    local o, d = cf.Position, cf.LookVector
    local hit = workspace:Raycast(o, d * 12000, rp)
    local tgt, pt, em = nil, nil, nil
    if hit then
      pt = hit.Position
      local m = hit.Instance
      while m and m ~= workspace do
        if m:IsA("Model") and m:GetAttribute("EntId") then em = m break end
        m = m.Parent
      end
      if em and em:GetAttribute("ArmTarget") and not em:GetAttribute("Wreck") then tgt = em:GetAttribute("EntId") else em = nil end
    elseif Map.rayGround then
      pt = Map.rayGround(o, d * 12000)
    end
    return tgt, pt, em
  end

  local function setOn(m)
    local fresh = not st.on   -- 已经在里面（服务器补发的「on」）：镜头不跳回起点
    st.on = true
    st.onT = os.clock()
    st.info = m
    if fresh then
      st.pos = m.start.Position
      local lv = m.start.LookVector
      st.yaw = math.atan2(-lv.X, -lv.Z)
      st.pitch = math.asin(math.clamp(lv.Y, -1, 1))
      st.walk, st.fov, st.picker, st.trig = false, 70, false, false
    end
    st.mode, st.rot, st.tur = m.mode or "stagger", m.rot or 0, m.tur or 0
    if not st.key or not entry(st.key) then pickGroup("tank") end
    gui.Enabled = true
    local w = m.where
    local mk = "map." .. tostring(Map.id) .. ".name"
    infoWhere.Text = T((w == "zone") and "arm.where.zone" or ((w == "range") and "arm.where.range" or "arm.where.battle"), has(mk) and T(mk) or tostring(Map.id))
    local n = m.n or {}
    infoRows.Text = T("arm.rows", n[1] or 0, n[2] or 0, n[3] or 0)
    for k, t in pairs(keyLabels) do t.Text = T(k) end
    for _, x in pairs(btns) do x.b.Text = T(x.key) end
    renderFoot()
    renderTabs()
    refreshCard()
    watchEnts(true)
    if G.hangarSet then pcall(G.hangarSet, false) end
    if G.refresh then pcall(G.refresh) end
  end
  local function setOff()
    if not st.on then return end
    st.on = false
    st.picker = false
    if st.trig then st.trig = false end
    gui.Enabled = false
    watchEnts(false)
    pcall(function() UIS.MouseBehavior = Enum.MouseBehavior.Default end)
    pcall(function() UIS.MouseIconEnabled = true end)
    local cam = workspace.CurrentCamera
    if cam then pcall(function() cam.FieldOfView = 70 end) end
    if G.refresh then pcall(G.refresh) end   -- 机库回来（TechUI G.hangarSet）
  end
  onMsg = function(m)
    if type(m) ~= "table" then return end
    if m.op == "on" and typeof(m.start) == "CFrame" then
      setOn(m)
    elseif m.op == "off" then
      setOff()
    elseif m.op == "state" then
      st.mode, st.rot, st.tur = m.mode or st.mode, m.rot or st.rot, m.tur or st.tur
      st.left, st.total = m.left or 0, m.total or st.total
    end
  end
  -- 服务器说在测试场里、这边却没收到「on」（刚进服时还没连上远程事件）：要一次
  local askT = 0

  ---------------------------------------------------------------- 输入

  local keysDown = {}
  local function key(k) return keysDown[k] == true end
  UIS.InputBegan:Connect(function(io, gp)
    if not st.on then return end
    if io.UserInputType == Enum.UserInputType.Keyboard then
      if UIS:GetFocusedTextBox() then return end
      keysDown[io.KeyCode] = true
      local k = io.KeyCode
      if k == Enum.KeyCode.Tab then st.picker = not st.picker return end
      if gp then return end
      if GROUP_KEY[k] then pickGroup(GROUP_KEY[k])
      elseif k == Enum.KeyCode.LeftBracket then cycle(-1)
      elseif k == Enum.KeyCode.RightBracket then cycle(1)
      elseif k == Enum.KeyCode.R then send("reset")
      elseif k == Enum.KeyCode.Y then nextMode()
      elseif k == Enum.KeyCode.T then send("rot", (key(Enum.KeyCode.LeftShift) or key(Enum.KeyCode.RightShift)) and -30 or 30)
      elseif k == Enum.KeyCode.U then send("turret", 45)
      elseif k == Enum.KeyCode.G then st.walk = not st.walk
      elseif k == Enum.KeyCode.B then
        st.fcs = not st.fcs
        renderFoot()
        refreshCard()
      elseif k == Enum.KeyCode.Z then st.fov = 70
      elseif k == Enum.KeyCode.H then st.holdH = os.clock()
      end
    elseif io.UserInputType == Enum.UserInputType.MouseButton1 then
      if gp or st.picker or mobile then return end
      trigger(true)
    elseif io.UserInputType == Enum.UserInputType.MouseButton2 then
      if not gp and not st.picker then st.zoomHold = true end
    end
  end)
  UIS.InputEnded:Connect(function(io)
    if io.UserInputType == Enum.UserInputType.Keyboard then
      keysDown[io.KeyCode] = nil
      if io.KeyCode == Enum.KeyCode.H then st.holdH = nil end
    elseif io.UserInputType == Enum.UserInputType.MouseButton1 then
      if st.on then trigger(false) end
    elseif io.UserInputType == Enum.UserInputType.MouseButton2 then
      st.zoomHold = false
    end
  end)
  UIS.InputChanged:Connect(function(io, gp)
    if not st.on or gp then return end
    if io.UserInputType == Enum.UserInputType.MouseWheel and not st.picker then
      local z = io.Position and io.Position.Z or 0
      st.fov = math.clamp(st.fov * ((z > 0) and 0.85 or 1 / 0.85), 6, 80)
    end
  end)
  -- 手机：摇杆、拖着转视角（不在按钮上的手指）
  local stickTouch, lookTouch, lookLast = nil, nil, nil
  local function overBtn(p)
    for _, g in ipairs({ fireB, upB, dnB, walkB, bar, picker, stick }) do
      if g.Visible then
        local a, s = g.AbsolutePosition, g.AbsoluteSize
        if p.X >= a.X and p.X <= a.X + s.X and p.Y >= a.Y and p.Y <= a.Y + s.Y then return g end
      end
    end
    return nil
  end
  -- 触屏的手指走 InputBegan / Changed / Ended（UserInputType.Touch）
  UIS.InputBegan:Connect(function(io, gp)
    if not st.on or not mobile or io.UserInputType ~= Enum.UserInputType.Touch then return end
    local p = io.Position
    local g = overBtn(p)
    if g == stick and not stickTouch then stickTouch = io
    elseif not g and not gp and not lookTouch then lookTouch, lookLast = io, Vector2.new(p.X, p.Y) end
  end)
  UIS.InputChanged:Connect(function(io)
    if not st.on or io.UserInputType ~= Enum.UserInputType.Touch then return end
    if io == stickTouch then
      local a, s2 = stick.AbsolutePosition, stick.AbsoluteSize
      local c = a + s2 / 2
      local d = Vector2.new(io.Position.X, io.Position.Y) - c
      local r = math.max(s2.X / 2, 1)
      if d.Magnitude > r then d = d.Unit * r end
      knob.Position = U2(0.5, d.X / scale.Scale - 25, 0.5, d.Y / scale.Scale - 25)
      st.move = V3(d.X / r, 0, d.Y / r)
    elseif io == lookTouch and lookLast then
      local p = Vector2.new(io.Position.X, io.Position.Y)
      local d = p - lookLast
      lookLast = p
      local k = 0.0045 * (st.fov / 70)
      st.yaw -= d.X * k
      st.pitch = math.clamp(st.pitch - d.Y * k, -1.45, 1.45)
    end
  end)
  UIS.InputEnded:Connect(function(io)
    if io.UserInputType ~= Enum.UserInputType.Touch then return end
    if io == stickTouch then
      stickTouch = nil
      st.move = V3()
      knob.Position = U2(0.5, -25, 0.5, -25)
    elseif io == lookTouch then
      lookTouch, lookLast = nil, nil
    end
  end)
  local upHeld, dnHeld = false, false
  upB.MouseButton1Down:Connect(function() upHeld = true end)
  upB.MouseButton1Up:Connect(function() upHeld = false end)
  upB.MouseLeave:Connect(function() upHeld = false end)
  dnB.MouseButton1Down:Connect(function() dnHeld = true end)
  dnB.MouseButton1Up:Connect(function() dnHeld = false end)
  dnB.MouseLeave:Connect(function() dnHeld = false end)
  walkB.MouseButton1Click:Connect(function() st.walk = not st.walk end)

  ---------------------------------------------------------------- 每帧

  local aimSendT, probeT = 0, 0
  G.frameConn("Armory", function(dt)
    -- 服务器在测试场里（属性 Armory）这边却没开：要一次「on」；服务器已经不在了这边还开着：关
    local srvOn = me:GetAttribute("Armory") == true
    if srvOn and not st.on and remote and os.clock() - askT > 2 then
      askT = os.clock()
      send("info")
    elseif st.on and not srvOn and os.clock() - (st.onT or 0) > 3 then   -- 「on」比属性先到的那一下不算
      setOff()
      return
    end
    if not st.on then return end
    dt = math.min(dt, 0.1)
    local cam = workspace.CurrentCamera
    if not cam then return end
    local loading = G.testLoadState and G.testLoadState.on == true
    -- 鼠标：选单开着放开（能点），平时锁在正中转视角
    if not mobile then
      local free = st.picker or loading
      pcall(function()
        UIS.MouseBehavior = free and Enum.MouseBehavior.Default or Enum.MouseBehavior.LockCenter
        UIS.MouseIconEnabled = free
      end)
      if not free then
        local d = UIS:GetMouseDelta()
        local k = 0.0032 * (cam.FieldOfView / 70)
        st.yaw -= d.X * k
        st.pitch = math.clamp(st.pitch - d.Y * k, -1.45, 1.45)
      end
    end
    if picker.Visible ~= st.picker then
      picker.Visible = st.picker
      if st.picker then
        renderTabs()
        renderList()
        renderFoot()
      end
    end
    -- 走 / 飞：WASD（手机摇杆）按镜头的水平朝向；飞的时候 E / 空格上、Q 下；Shift 快
    local typing = UIS:GetFocusedTextBox() ~= nil
    local mv = st.move
    if not typing and not mobile then
      local x = (key(Enum.KeyCode.D) and 1 or 0) - (key(Enum.KeyCode.A) and 1 or 0)
      local z = (key(Enum.KeyCode.S) and 1 or 0) - (key(Enum.KeyCode.W) and 1 or 0)
      mv = V3(x, 0, z)
    end
    local up = 0
    if not typing then
      up = ((key(Enum.KeyCode.E) or key(Enum.KeyCode.Space) or upHeld) and 1 or 0) - ((key(Enum.KeyCode.Q) or dnHeld) and 1 or 0)
    end
    local fast = key(Enum.KeyCode.LeftShift) or key(Enum.KeyCode.RightShift)
    local yawCF = CFrame.fromEulerAnglesYXZ(0, st.yaw, 0)
    local hor = yawCF:VectorToWorldSpace(mv)
    if hor.Magnitude > 1 then hor = hor.Unit end
    local p = st.pos
    if st.walk then
      local spd = (fast and 10 or 5) * 2.8   -- 走 5 米 / 秒、跑 10 米 / 秒
      p += hor * spd * dt
      local g = groundY(p.X, p.Z) + 4.8      -- 眼睛离地 1.7 米
      p = V3(p.X, p.Y + (g - p.Y) * math.min(1, dt * 12), p.Z)
    else
      local spd = fast and 300 or 70   -- 飞 70 格 / 秒（25 米 / 秒）、Shift 300 格 / 秒（一百多米 / 秒：两千多格的一排十来秒飞完）
      p += (hor + V3(0, up, 0)) * spd * dt
    end
    st.pos = clampPos(p)
    local fov = st.fov * (st.zoomHold and 0.25 or 1)
    cam.CameraType = Enum.CameraType.Scriptable
    cam.FieldOfView = math.clamp(fov, 3, 80)
    cam.CFrame = CFrame.lookAt(st.pos, st.pos + lookVec())
    -- 准星下（一秒 20 次）
    probeT += dt
    if probeT >= 0.05 then
      probeT = 0
      local tgt, pt, em = aimProbe(cam.CFrame)
      st.tgt, st.aimPt, st.aimEm = tgt, pt, em
      brackets.Visible = tgt ~= nil
      if em then
        aimInfo.Text = nameOfEm(em)
        aimInfo.TextColor3 = TH.C.BAD
      else
        aimInfo.Text = ""
      end
      aimSub.Text = pt and T("arm.dist", math.floor((pt - cam.CFrame.Position).Magnitude / 2.8 + 0.5)) or T("arm.noAim")
    end
    -- 镜头报给服务器（一秒十次：顺着准星线导引的导弹、按住连发按它）
    aimSendT += dt
    if aimSendT >= 0.1 then
      aimSendT = 0
      send("aim", cam.CFrame.Position, cam.CFrame.LookVector, st.tgt or false, st.aimPt or false)
    end
    -- 连发的武器：按住时本地的枪声（服务器那边按射速一发一发打）
    local E = entry(st.key)
    if st.trig and E then
      st.trigT = (st.trigT or 0) + dt
      if st.trigT >= E.rate then
        st.trigT = 0
        localSound(E, muzzle())
      end
    end
    -- 装填条（单发：两发之间的间隔）
    if E and not E.auto then
      local left = math.max(0, st.nextFire - os.clock())
      reload.Size = U2(1 - left / math.max(E.rate, 0.01), 0, 0, 2)
    else
      reload.Size = U2(st.trig and 1 or 0, 0, 0, 2)
    end
    -- 左上：朝向、还在摆的靶子
    local mk = "arm.mode." .. st.mode
    infoMode.Text = T("arm.modeLine", T(mk), st.rot, st.tur)
    infoLeft.Text = (st.left > 0) and T("arm.placing", st.total - st.left, st.total) or ""
    -- 按住 H 一秒回机库
    if st.holdH then
      local k = (os.clock() - st.holdH) / 1.0
      holdBar.Visible = true
      holdFill.Size = U2(math.clamp(k, 0, 1), 0, 1, 0)
      if k >= 1 then
        st.holdH = nil
        holdBar.Visible = false
        pcall(function() G.R.Act:FireServer("armoryLeave") end)
      end
    else
      holdBar.Visible = false
    end
    walkB.Text = T(st.walk and "arm.walk" or "arm.fly")
    tagScanT += dt
    if tagScanT > 1 then
      tagScanT = 0
      local ents = workspace:FindFirstChild("Ents")
      if ents then
        if not entsConn then watchEnts(true) end
        for _, em in ipairs(ents:GetChildren()) do if not tagOf[em] then addTag(em) end end
      end
    end
  end)
end

return Armory

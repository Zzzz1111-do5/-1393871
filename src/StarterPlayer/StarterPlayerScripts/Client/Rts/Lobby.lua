--!optimize 2
-- 建国（客户端）——首都上面弹出来的两个窗、建图时的进度、打完的结算页。窗是不透明的深色底（规范：盖住画面的页面不透明），字少。
--   建国（第一次进来、以后在首都「国家」页改）：国名、阵营（北约 / 华约，各一辆主战坦克的 3D 小图）、迷彩、国色——存进首都（Capital.lua 发给服务器）
--   出征：对手（1～3 个：性格、难度）、盟友（0～1）、开局时间；右边一列：国家、这一回带的装备（首都科技树研究到第几代）、出征加成、赢了大概带回多少；
--     一个主按钮「开战」
--   结算：胜利 / 失败、各国的数（生产、击毁、损失、采矿、油井）、带回首都的资金和科技点；「回首都」
local Lobby = {}

function Lobby.init(C)
  local Players = game:GetService("Players")
  local RS = game:GetService("ReplicatedStorage")
  local D, Th = C.D, C.Theme
  local T, F, S, A = Th.C, Th.F, Th.S, Th.A
  local L = C.G.L or function(zh) return zh end
  local U2, RGB = UDim2.new, Color3.fromRGB
  local floor = math.floor
  local K = C.ui
  local cam = workspace.CurrentCamera
  local pg = Players.LocalPlayer:WaitForChild("PlayerGui")
  local CD = require(RS:WaitForChild("CapDefs"))

  local gui = Instance.new("ScreenGui")
  gui.Name = "RtsLobby"
  gui.ResetOnSpawn = false
  gui.IgnoreGuiInset = true
  gui.DisplayOrder = 10
  gui.Parent = pg
  -- 缩放：整屏的底不缩，中间那一块（居中锚定）自己缩
  local scales = {}
  local function scaled(f)
    local sc = Instance.new("UIScale")
    sc.Parent = f
    scales[#scales + 1] = sc
    return f
  end
  local function rescale()
    local vs = cam.ViewportSize
    local k = math.clamp(math.min(vs.X / 1500, vs.Y / 860), 0.5, 1.3)
    for _, sc in ipairs(scales) do sc.Scale = k end
  end
  local function fmtN(n)
    local s = tostring(floor(n + 0.5))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (out:gsub("^,", ""))
  end
  C.fmtN = fmtN

  local function label(parent, str, x, y)
    return K.text(parent, str, S.small, F.cond, T.MUTE, nil, U2(0, x, 0, y), U2(0, 300, 0, 17))
  end
  -- 一组分段键（选中：底色亮一档 + 1 像素琥珀描边 + 贴底 2 像素琥珀线）
  local function segmented(parent, items, x, y, w, onPick)
    local f = K.frame(parent, U2(0, w * #items, 0, 30), U2(0, x, 0, y), T.PANEL, 1)
    local btns = {}
    local function pick(i)
      for j, b in ipairs(btns) do
        local on = i == j
        b.b.BackgroundTransparency = on and 0 or 0.6
        b.b.BackgroundColor3 = on and T.SEL or T.RAISE
        b.s.Color = on and T.WARN or T.LINE
        b.s.Transparency = on and 0 or A.line
        b.u.Visible = on
        b.t.TextColor3 = on and T.TEXT or T.MUTE
      end
      onPick(i)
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
      b.MouseButton1Click:Connect(function() pick(i) end)
    end
    return f, pick
  end
  -- 弹窗：居中、不透明、一圈细线、标题一行
  local function modal(w, h, title)
    local f = scaled(K.frame(gui, U2(0, w, 0, h), U2(0.5, 0, 0.5, 0), T.PANEL, 0))
    f.AnchorPoint = Vector2.new(0.5, 0.5)
    f.Active = true
    f.Visible = false
    K.stroke(f, A.line)
    local t = K.text(f, title, S.sub + 4, F.body, T.TEXT, nil, U2(0, 28, 0, 20), U2(1, -56, 0, 26))
    K.line(f, U2(1, -56, 0, 1), U2(0, 28, 0, 56))
    return f, t
  end

  ---------------------------------------------------------------- 建国窗

  local ncfg = { camp = "west", name = "", camo = 1, color = 1 }
  local nationBox, nationTitle = modal(700, 600, L("建国", "Found your nation"))
  local nBody = K.frame(nationBox, U2(1, -56, 1, -130), U2(0, 28, 0, 72), T.PANEL, 1)
  label(nBody, L("国名", "Nation"), 0, 0)
  local nameBox = Instance.new("TextBox")
  nameBox.Size = U2(0, 420, 0, 36)
  nameBox.Position = U2(0, 0, 0, 22)
  nameBox.BackgroundColor3 = T.BG
  nameBox.BackgroundTransparency = 0.2
  nameBox.BorderSizePixel = 0
  nameBox.ClearTextOnFocus = false
  nameBox.Text = ""
  nameBox.PlaceholderText = L("给你的国家起个名字", "Name your nation")
  nameBox.PlaceholderColor3 = T.FAINT
  nameBox.TextColor3 = T.TEXT
  nameBox.Font = F.body
  nameBox.TextSize = S.sub
  nameBox.TextXAlignment = Enum.TextXAlignment.Left
  nameBox.Parent = nBody
  local pad = Instance.new("UIPadding")
  pad.PaddingLeft = UDim.new(0, 10)
  pad.Parent = nameBox
  K.stroke(nameBox, A.line)
  nameBox.FocusLost:Connect(function() ncfg.name = nameBox.Text end)

  label(nBody, L("阵营", "Bloc"), 0, 78)
  local campCards = {}
  local function pickCamp(id)
    ncfg.camp = id
    for cid, c in pairs(campCards) do
      local on = cid == id
      c.s.Color = on and T.WARN or T.LINE
      c.s.Transparency = on and 0 or A.line
      c.u.Visible = on
      c.f.BackgroundTransparency = on and 0.1 or 0.35
    end
  end
  for i, cid in ipairs(D.CAMP_ORDER) do
    local cp = D.CAMPS[cid]
    local b = Instance.new("TextButton")
    b.AutoButtonColor = false
    b.Text = ""
    b.Size = U2(0, 310, 0, 220)
    b.Position = U2(0, (i - 1) * 330, 0, 100)
    b.BackgroundColor3 = T.PANEL
    b.BackgroundTransparency = 0.35
    b.BorderSizePixel = 0
    b.Parent = nBody
    local s = K.stroke(b, A.line)
    local glow = K.frame(b, U2(1, 0, 0, 150), U2(0, 0, 0, 0), RGB(255, 255, 255), 0.93)
    local gr = Instance.new("UIGradient")
    gr.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.5, 0), NumberSequenceKeypoint.new(1, 1) })
    gr.Parent = glow
    task.spawn(function()
      local ok, m = pcall(function() return C.unitPreview and C.unitPreview("mbt", cid, 0) end)
      K.preview(b, ok and m or nil, U2(1, 0, 0, 150), U2(0, 0, 0, 0), 140)
    end)
    K.text(b, cp.name, S.sub + 4, F.body, T.TEXT, nil, U2(0, 14, 0, 156), U2(1, -20, 0, 26))
    local sub = K.text(b, L("建筑：", "Style: ") .. ((cid == "west") and L("浅色混凝土、玻璃幕墙、拱顶营房", "concrete, glass, quonsets") or L("米黄灰泥楼、红砖厂房、绿顶", "plaster, brick, green roofs")),
      S.tiny, F.cond, T.MUTE, nil, U2(0, 14, 0, 188), U2(1, -24, 0, 16))
    sub.TextTruncate = Enum.TextTruncate.AtEnd
    local u = K.frame(b, U2(1, 0, 0, 2), U2(0, 0, 1, -2), T.WARN, 0)
    campCards[cid] = { f = b, s = s, u = u }
    b.MouseButton1Click:Connect(function() pickCamp(cid) end)
  end
  pickCamp("west")

  label(nBody, L("迷彩", "Camo"), 0, 336)
  local camoBtns = {}
  local function pickCamo(i)
    ncfg.camo = i
    for j, b in ipairs(camoBtns) do
      b.s.Color = (i == j) and T.WARN or T.LINE
      b.s.Transparency = (i == j) and 0 or A.line
      b.s.Thickness = (i == j) and 2 or 1
    end
  end
  for i, cm in ipairs(D.CAMO) do
    local b = Instance.new("TextButton")
    b.AutoButtonColor = false
    b.Text = ""
    b.Size = U2(0, 44, 0, 30)
    b.Position = U2(0, (i - 1) * 52, 0, 358)
    b.BackgroundColor3 = RGB(cm.base[1], cm.base[2], cm.base[3])
    b.BorderSizePixel = 0
    b.Parent = nBody
    K.frame(b, U2(0.4, 0, 0.5, 0), U2(0.55, 0, 0.45, 0), RGB(cm.dark[1], cm.dark[2], cm.dark[3]), 0)
    K.frame(b, U2(0.3, 0, 0.35, 0), U2(0.1, 0, 0.1, 0), RGB(cm.light[1], cm.light[2], cm.light[3]), 0)
    local s = K.stroke(b, A.line)
    camoBtns[i] = { b = b, s = s }
    b.MouseButton1Click:Connect(function() pickCamo(i) end)
  end
  pickCamo(1)
  label(nBody, L("国色", "Colour"), 0, 404)
  local colBtns = {}
  local function pickCol(i)
    ncfg.color = i
    for j, b in ipairs(colBtns) do
      b.s.Color = (i == j) and T.WARN or T.LINE
      b.s.Transparency = (i == j) and 0 or A.line
      b.s.Thickness = (i == j) and 2 or 1
    end
  end
  for i, c in ipairs(D.NATION_COLORS) do
    local b = Instance.new("TextButton")
    b.AutoButtonColor = false
    b.Text = ""
    b.Size = U2(0, 30, 0, 30)
    b.Position = U2(0, (i - 1) * 38, 0, 426)
    b.BackgroundColor3 = RGB(c[1], c[2], c[3])
    b.BorderSizePixel = 0
    b.Parent = nBody
    local s = K.stroke(b, A.line)
    colBtns[i] = { b = b, s = s }
    b.MouseButton1Click:Connect(function() pickCol(i) end)
  end
  pickCol(1)
  local nOk = K.button(nationBox, L("建国", "Found"), U2(0, 200, 0, 42), U2(1, -228, 1, -62), true)
  nOk.TextSize = S.sub
  local nCancel = K.button(nationBox, L("取消", "Cancel"), U2(0, 120, 0, 42), U2(1, -360, 1, -62))
  local nHint = K.text(nationBox, L("阵营定了建筑的样子和装备的型号；以后在首都「国家」页能改", "Bloc sets building style and equipment; change it later in the capital"),
    S.tiny, F.cond, T.MUTE, nil, U2(0, 28, 1, -50), U2(0, 300, 0, 16))
  nHint.TextWrapped = true
  nHint.Size = U2(0, 300, 0, 34)
  nOk.MouseButton1Click:Connect(function()
    ncfg.name = nameBox.Text
    if C.capCmd then C.capCmd("nation", { name = ncfg.name, camp = ncfg.camp, camo = ncfg.camo, color = ncfg.color }) end
    nationBox.Visible = false
    C.emit("modal")
  end)
  nCancel.MouseButton1Click:Connect(function()
    nationBox.Visible = false
    C.emit("modal")
  end)
  -- first：第一次建国（没有「取消」）
  function C.openNation(first)
    local cap = C.cap
    if cap then
      nameBox.Text = cap.name or ""
      pickCamp(cap.camp or "west")
      pickCamo(cap.camo or 1)
      pickCol(cap.color or 1)
    end
    nationTitle.Text = first and L("建国", "Found your nation") or L("国家", "Nation")
    nOk.Text = first and L("建国", "Found") or L("保存", "Save")
    nCancel.Visible = not first
    nationBox.Visible = true
    C.emit("modal")
  end

  ---------------------------------------------------------------- 出征窗

  local cfg = { enemies = { { persona = "rush", level = "normal" } }, allies = {}, clock = 15 }
  local sortieBox = modal(1040, 700, L("出征", "Deploy"))
  local sBody = K.frame(sortieBox, U2(0, 620, 1, -130), U2(0, 28, 0, 72), T.PANEL, 1)
  label(sBody, L("对手", "Opponents"), 0, 0)
  local rowsF = K.frame(sBody, U2(1, 0, 0, 140), U2(0, 0, 0, 22), T.PANEL, 1)
  local PERS = { L("猛攻", "Rush"), L("科技", "Tech"), L("偷袭", "Raid"), L("随机", "Random") }
  local PKEY = { "rush", "tech", "raid", "random" }
  local LV = {}
  for _, k in ipairs(D.LEVEL_ORDER) do LV[#LV + 1] = D.LEVEL[k].name end
  local refreshSummary   -- 下面定义
  local function rebuildRows()
    for _, ch in ipairs(rowsF:GetChildren()) do ch:Destroy() end
    for i, e in ipairs(cfg.enemies) do
      local y = (i - 1) * 44
      K.text(rowsF, L("电脑 ", "AI ") .. i, S.small, F.cond, T.TEXT, nil, U2(0, 0, 0, y + 7), U2(0, 60, 0, 17))
      local _, pickP = segmented(rowsF, PERS, 60, y, 62, function(j) e.persona = PKEY[j] end)
      local _, pickL = segmented(rowsF, LV, 318, y, 62, function(j)
        e.level = D.LEVEL_ORDER[j]
        if refreshSummary then refreshSummary() end
      end)
      local pi = 1
      for j, k in ipairs(PKEY) do if k == e.persona then pi = j end end
      local li = 2
      for j, k in ipairs(D.LEVEL_ORDER) do if k == e.level then li = j end end
      pickP(pi)
      pickL(li)
      if #cfg.enemies > 1 then
        local x = K.button(rowsF, "−", U2(0, 30, 0, 30), U2(0, 572, 0, y))
        x.MouseButton1Click:Connect(function()
          table.remove(cfg.enemies, i)
          rebuildRows()
        end)
      end
    end
    if refreshSummary then refreshSummary() end
  end
  rebuildRows()
  local addB = K.button(sBody, L("加一个对手", "Add opponent"), U2(0, 160, 0, 30), U2(0, 60, 0, 156))
  addB.MouseButton1Click:Connect(function()
    if #cfg.enemies + #cfg.allies < 3 then
      cfg.enemies[#cfg.enemies + 1] = { persona = "random", level = "normal" }
      rebuildRows()
    end
  end)
  label(sBody, L("盟友", "Ally"), 0, 206)
  local _, pickAlly = segmented(sBody, { L("没有", "None"), L("电脑盟友", "AI ally") }, 60, 228, 120, function(j)
    if j == 2 then
      cfg.allies = { { persona = "tech", level = "normal" } }
      while #cfg.enemies > 2 do table.remove(cfg.enemies) end
      rebuildRows()
    else
      cfg.allies = {}
      if refreshSummary then refreshSummary() end
    end
  end)
  pickAlly(1)
  -- 第八十四包：真人指挥官（同一个服务器里在首都点了「加入」的人）——房主在这里换边、请出去
  label(sBody, L("真人指挥官", "Commanders"), 0, 276)
  local humanHint = K.text(sBody, "", S.tiny, F.cond, T.MUTE, nil, U2(0, 120, 0, 278), U2(1, -120, 0, 16))
  local humansF = K.frame(sBody, U2(1, 0, 0, 104), U2(0, 0, 0, 298), T.PANEL, 1)
  local function rebuildHumans()
    for _, ch in ipairs(humansF:GetChildren()) do ch:Destroy() end
    local r = C.match and C.match.room
    local me = C.me and C.me.UserId
    local mine = r and r.host == me
    local list = (mine and r.members) or {}
    if #list == 0 then
      K.text(humansF, L("同一服务器的人在首都顶上点「加入盟友 / 加入对手」就进这一局", "Players on this server join from the bar at the top of their capital"),
        S.small, F.cond, T.MUTE, nil, U2(0, 0, 0, 6), U2(1, 0, 0, 17))
    end
    for i, m in ipairs(list) do
      local y = (i - 1) * 34
      local who = (m.nation ~= "" and (m.nation .. "  ·  " .. m.name)) or m.name
      local t = K.text(humansF, who, S.small, F.cond, T.TEXT, nil, U2(0, 0, 0, y + 7), U2(0, 250, 0, 17))
      t.TextTruncate = Enum.TextTruncate.AtEnd
      local _, pickS = segmented(humansF, { L("盟友", "Ally"), L("对手", "Enemy") }, 260, y, 70, function(j)
        local want = (j == 2) and "enemy" or "ally"
        if want ~= m.side then C.cmd("roomSide", m.uid, want) end
      end)
      pickS((m.side == "enemy") and 2 or 1)
      local kick = K.button(humansF, L("请出", "Remove"), U2(0, 70, 0, 30), U2(0, 412, 0, y))
      kick.MouseButton1Click:Connect(function() C.cmd("roomSide", m.uid, "kick") end)
    end
    -- 一局最多四国：真人优先，放不下开战时先去掉电脑对手、再去掉电脑盟友
    local total = 1 + #list + #cfg.enemies + #cfg.allies
    if total > 4 then
      humanHint.Text = string.format(L("一局最多四国：现在 %d 国，开战时去掉 %d 个电脑", "Max 4 nations: %d now, %d AI will be dropped"), total, total - 4)
      humanHint.TextColor3 = T.WARN
    else
      humanHint.Text = L("一局最多四国 · 真人优先", "Up to 4 nations · players first")
      humanHint.TextColor3 = T.MUTE
    end
  end
  label(sBody, L("开局时间", "Start time"), 0, 410)
  local _, pickClock = segmented(sBody, { L("下午", "Afternoon"), L("黄昏", "Dusk"), L("夜晚", "Night") }, 60, 432, 100, function(j)
    cfg.clock = ({ 15, 17.6, 21 })[j]
  end)
  pickClock(1)
  -- 第八十五包：新手引导（Guide.lua：第一局左上角一步一步的目标）——没打过一局的默认开
  label(sBody, L("新手引导", "Tutorial"), 380, 410)
  local guideSet = false
  local _, pickGuide = segmented(sBody, { L("开", "On"), L("关", "Off") }, 380, 432, 70, function(j)
    C.guideOn = (j == 1)
    guideSet = true
  end)
  pickGuide(2)
  guideSet = false
  C.guideOn = false
  C.on("cap", function(cap)
    if guideSet or type(cap) ~= "table" then return end
    local fresh = (cap.st == nil) or ((cap.st.games or 0) == 0)
    pickGuide(fresh and 1 or 2)
    guideSet = false
  end)
  K.text(sBody, L("电脑的装备：简单、普通一代 · 困难二代 · 残酷三代", "AI equipment: easy/normal gen 1 · hard gen 2 · brutal gen 3"),
    S.tiny, F.cond, T.MUTE, nil, U2(0, 0, 0, 482), U2(1, 0, 0, 16))
  K.text(sBody, L("采矿、占油井攒钱 · 电力不够生产减半 · 住宅加人口", "Mine ore and capture oil · keep power up · housing raises population"),
    S.tiny, F.cond, T.MUTE, nil, U2(0, 0, 0, 502), U2(1, 0, 0, 16))
  K.text(sBody, L("左键选 · 拖框多选 · 右键下令 · F 攻击移动 · WASD 平移 · 滚轮推拉", "LMB select · drag box · RMB order · F attack-move · WASD pan · wheel zoom"),
    S.tiny, F.cond, T.MUTE, nil, U2(0, 0, 0, 522), U2(1, 0, 0, 16))
  -- 只换了脚本、地点文件还开着流式加载：提醒关掉（沙盘的地形是客户端自己写的，流式会把它盖掉）
  local okS, streaming = pcall(function() return workspace.StreamingEnabled end)
  if okS and streaming then
    K.text(sBody, L("提示：Studio 里选中 Workspace，把 StreamingEnabled 取消勾选再保存（不然地形可能显示不全）", "Tip: turn off Workspace.StreamingEnabled in Studio"),
      S.tiny, F.cond, T.WARN, nil, U2(0, 0, 0, 546), U2(1, 0, 0, 16))
    warn("[建国] 这个地点开着流式加载（Workspace.StreamingEnabled）：沙盘的地形是客户端自己写的，请在 Studio 里关掉再保存")
  end
  -- 右边一列：国家、装备、加成、奖励
  local side = K.frame(sortieBox, U2(0, 340, 1, -130), U2(1, -368, 0, 72), T.PANEL, 1)
  K.line(side, U2(0, 1, 1, 0), U2(0, -14, 0, 0))
  local sNation = K.text(side, "", S.sub, F.body, T.TEXT, nil, U2(0, 0, 0, 0), U2(1, 0, 0, 22))
  local sCamp = K.text(side, "", S.tiny, F.cond, T.MUTE, nil, U2(0, 0, 0, 24), U2(1, 0, 0, 16))
  label(side, L("装备", "Equipment"), 0, 52)
  local gearRows = {}
  local SLOT_NAMES = { mbt = L("主战坦克", "MBT"), ifv = L("步战车", "IFV"), spaa = L("防空车", "SPAA"), heli = L("武装直升机", "Gunship"), jet = L("战机", "Jet") }
  for i, slot in ipairs(CD.GEN_SLOTS) do
    local y = 74 + (i - 1) * 22
    K.text(side, SLOT_NAMES[slot], S.small, F.cond, T.MUTE, nil, U2(0, 0, 0, y), U2(0, 80, 0, 18))
    gearRows[slot] = K.text(side, "", S.small, F.cond, T.TEXT, nil, U2(0, 84, 0, y), U2(1, -84, 0, 18))
    gearRows[slot].TextTruncate = Enum.TextTruncate.AtEnd
  end
  label(side, L("出征加成", "Perks"), 0, 196)
  local perkT = K.text(side, "", S.small, F.cond, T.TEXT, nil, U2(0, 0, 0, 218), U2(1, 0, 0, 60))
  perkT.TextWrapped = true
  perkT.TextYAlignment = Enum.TextYAlignment.Top
  label(side, L("胜利带回首都", "Victory brings home"), 0, 300)
  local rewT = K.text(side, "", S.sub, F.mono, T.TEXT, nil, U2(0, 0, 0, 322), U2(1, 0, 0, 22))
  local rewSub = K.text(side, L("输了（打满五分钟）带回四分之一", "A loss after 5 min brings a quarter"), S.tiny, F.cond, T.MUTE, nil, U2(0, 0, 0, 348), U2(1, 0, 0, 16))
  local busyT = K.text(sortieBox, "", S.small, F.cond, T.WARN, nil, U2(0, 28, 1, -48), U2(0, 560, 0, 18))
  local start = K.button(sortieBox, L("开战", "Start"), U2(0, 220, 0, 44), U2(1, -248, 1, -64), true)
  start.TextSize = S.sub
  local sCancel = K.button(sortieBox, L("取消", "Cancel"), U2(0, 120, 0, 44), U2(1, -380, 1, -64))
  refreshSummary = function()
    local cap = C.cap
    local camp = (cap and cap.camp) or "west"
    sNation.Text = (cap and cap.name ~= "" and cap.name) or L("（还没建国）", "(no nation yet)")
    sCamp.Text = (D.CAMPS[camp] and D.CAMPS[camp].name or "") .. ((cap and cap.st) and string.format(L(" · 打过 %d 局、胜 %d", " · %d played, %d won"), cap.st.games or 0, cap.st.wins or 0) or "")
    local gen = (cap and cap.gen) or {}
    for _, slot in ipairs(CD.GEN_SLOTS) do
      local g = gen[slot] or 1
      local c = D.CAMPS[camp]
      local names = c and c.genSub and c.genSub[g] and c.genSub[g][slot] or ""
      gearRows[slot].Text = CD.GEN_NAMES[g] .. "  " .. names
      gearRows[slot].TextColor3 = (g >= 3) and T.GOOD or T.TEXT
    end
    local pk = (cap and cap.perks) or { credits = 0, units = {}, bld = 0, inf = 0, mlrs = 0 }
    local lines = {}
    if (pk.credits or 0) > 0 then lines[#lines + 1] = string.format(L("开局资金 +%d", "Start funds +%d"), pk.credits) end
    local uc = {}
    for _, u in ipairs(pk.units or {}) do uc[u] = (uc[u] or 0) + 1 end
    for u, n in pairs(uc) do lines[#lines + 1] = string.format(L("开局多 %d 个%s", "+%d %s"), n, D.U[u] and D.U[u].name or u) end
    if (pk.bld or 0) > 0 then lines[#lines + 1] = string.format(L("建筑快 %d%%", "Build +%d%%"), floor(pk.bld * 100 + 0.5)) end
    if (pk.inf or 0) > 0 then lines[#lines + 1] = string.format(L("步兵血 +%d%%", "Infantry HP +%d%%"), floor(pk.inf * 100 + 0.5)) end
    if (pk.mlrs or 0) > 0 then lines[#lines + 1] = string.format(L("火箭炮射程 +%d%%", "MLRS range +%d%%"), floor(pk.mlrs * 100 + 0.5)) end
    perkT.Text = (#lines > 0) and table.concat(lines, " · ") or L("没有（首都里盖军营、兵工厂，研究出征后勤）", "None yet (barracks, arsenal, logistics research)")
    local levels = {}
    for _, e in ipairs(cfg.enemies) do levels[#levels + 1] = e.level end
    local room = C.match and C.match.room
    local me = C.me and C.me.UserId
    if room and room.host == me then
      for _, m in ipairs(room.members or {}) do
        if m.side == "enemy" then levels[#levels + 1] = "hard" end   -- 打真人按困难算（Capital.lua capAfterMatch）
      end
    end
    local f, tp = CD.reward(levels, true, {}, 900, #cfg.allies)
    rewT.Text = string.format(L("资金 %s · 科技点 %d", "Funds %s · TP %d"), fmtN(f), tp)
    local otherRoom = room and room.host ~= me
    local busy = ((C.phase == "play" or C.phase == "over") and (C.you or 0) == 0) or otherRoom
    if otherRoom then
      busyT.Text = string.format(L("%s 在组一局：在首都顶上点「加入」，或者等他开战", "%s is forming a battle: join from the top bar or wait"), room.hostName or "?")
    else
      busyT.Text = busy and L("另一位指挥官正在作战，等这一局打完", "Another commander is in a battle") or ""
    end
    if rebuildHumans then rebuildHumans() end
    start.Active = not busy
    start.AutoButtonColor = false
    start.BackgroundTransparency = busy and 0.6 or 0
  end
  start.MouseButton1Click:Connect(function()
    if (C.phase == "play" or C.phase == "over") and (C.you or 0) == 0 then return end
    local room = C.match and C.match.room
    if room and C.me and room.host ~= C.me.UserId then return end   -- 别人在组队
    local enemies = {}
    for _, e in ipairs(cfg.enemies) do
      enemies[#enemies + 1] = { persona = (e.persona ~= "random") and e.persona or nil, level = e.level }
    end
    local cap = C.cap or {}
    C.cmd("start", { camp = cap.camp, name = cap.name, camo = cap.camo, color = cap.color, enemies = enemies, allies = cfg.allies, clock = cfg.clock })
    start.Text = L("开战中……", "Starting…")
  end)
  sCancel.MouseButton1Click:Connect(function()
    sortieBox.Visible = false
    C.cmd("roomClose")   -- 第八十四包：关了出征窗，房间散
    C.emit("modal")
  end)
  function C.openSortie()
    start.Text = L("开战", "Start")
    -- 第八十四包：打开出征窗就开一个房间（同一服务器的人能加入）；别人已经在组就不开
    local room = C.match and C.match.room
    if not (room and C.me and room.host ~= C.me.UserId) then C.cmd("roomOpen") end
    refreshSummary()
    sortieBox.Visible = true
    C.emit("modal")
  end
  -- 房间变了（有人加入、换边、走了）：出征窗开着就刷新
  C.on("match", function() if sortieBox.Visible and refreshSummary then refreshSummary() end end)
  function C.modalOpen() return nationBox.Visible or sortieBox.Visible end
  function C.closeModals()
    nationBox.Visible = false
    sortieBox.Visible = false
  end
  C.on("cap", function() if sortieBox.Visible then refreshSummary() end end)

  ---------------------------------------------------------------- 建图进度

  local load = K.frame(gui, U2(1, 0, 1, 0), U2(), T.BG, 0)
  load.Visible = false
  local loadBox = scaled(K.frame(load, U2(0, 400, 0, 80), U2(0.5, 0, 0.5, 0), T.PANEL, 1))
  loadBox.AnchorPoint = Vector2.new(0.5, 0.5)
  K.text(loadBox, L("铺沙盘", "Building the table"), S.sub, F.body, T.TEXT, Enum.TextXAlignment.Center, U2(0, 0, 0, 0), U2(1, 0, 0, 22))
  local loadBar = K.frame(loadBox, U2(0, 360, 0, 2), U2(0, 20, 0, 34), T.LINE, 0.85)
  local loadFill = K.frame(loadBar, U2(0, 0, 1, 0), U2(), T.WARN, 0)
  local loadP = K.text(loadBox, "0%", S.small, F.mono, T.MUTE, Enum.TextXAlignment.Center, U2(0, 0, 0, 46), U2(1, 0, 0, 18))
  C.on("loading", function(f)
    loadFill.Size = U2(f, 0, 1, 0)
    loadP.Text = string.format("%d%%", floor(f * 100))
  end)

  ---------------------------------------------------------------- 结算

  local over = K.frame(gui, U2(1, 0, 1, 0), U2(), T.BG, 0)
  over.Visible = false
  local overBox = scaled(K.frame(over, U2(0, 780, 0, 460), U2(0.5, 0, 0.5, 0), T.PANEL, 1))
  overBox.AnchorPoint = Vector2.new(0.5, 0.5)
  local overT = K.text(overBox, "", 30, F.body, T.TEXT, Enum.TextXAlignment.Center, U2(0, 0, 0, 0), U2(1, 0, 0, 36))
  local overSub = K.text(overBox, "", S.body, F.mono, T.MUTE, Enum.TextXAlignment.Center, U2(0, 0, 0, 44), U2(1, 0, 0, 20))
  local tbl = K.frame(overBox, U2(0, 760, 0, 220), U2(0, 10, 0, 90), T.PANEL, 1)
  local rewLine = K.text(overBox, "", S.sub, F.mono, T.TEXT, Enum.TextXAlignment.Center, U2(0, 0, 0, 326), U2(1, 0, 0, 22))
  local home = K.button(overBox, L("回首都", "Back to capital"), U2(0, 220, 0, 44), U2(0.5, -230, 0, 384), true)
  local watch = K.button(overBox, L("看战场", "View battlefield"), U2(0, 220, 0, 44), U2(0.5, 10, 0, 384))
  home.MouseButton1Click:Connect(function()
    over.Visible = false
    C.overHidden = false
    if (C.you or 0) ~= 0 then C.cmd("lobby") end
    C.setScene("capital")
  end)
  watch.MouseButton1Click:Connect(function() over.Visible = false C.overHidden = true end)
  local function showOver(info)
    for _, ch in ipairs(tbl:GetChildren()) do ch:Destroy() end
    local myN = C.nations[C.you]
    local won = myN and info.winner == myN.team
    if myN then
      overT.Text = won and L("胜利", "Victory") or L("失败", "Defeat")
      overT.TextColor3 = won and T.GOOD or T.BAD
    else
      overT.Text = L("这一局打完了", "Battle over")
      overT.TextColor3 = T.TEXT
    end
    overSub.Text = L("用时 ", "Time ") .. K.fmtT(info.t or C.serverNow())
    local rw = info.reward
    if rw then
      if (rw.funds or 0) > 0 or (rw.tp or 0) > 0 then
        rewLine.Text = string.format(L("带回首都　资金 +%s　科技点 +%d", "To the capital   Funds +%s   TP +%d"), fmtN(rw.funds or 0), rw.tp or 0)
        rewLine.TextColor3 = T.TEXT
      else
        rewLine.Text = L("不到五分钟就输了：这一局没有带回首都的", "Lost within 5 minutes: nothing to bring home")
        rewLine.TextColor3 = T.MUTE
      end
    else
      rewLine.Text = ""
    end
    local cols = { { L("国家", "Nation"), 220 }, { L("生产", "Built"), 90 }, { L("击毁", "Kills"), 90 }, { L("损失", "Lost"), 90 }, { L("采矿", "Mined"), 110 }, { L("油井", "Oil"), 100 } }
    local x = 0
    for _, c in ipairs(cols) do
      K.text(tbl, c[1], S.small, F.cond, T.MUTE, (x == 0) and Enum.TextXAlignment.Left or Enum.TextXAlignment.Right, U2(0, x, 0, 0), U2(0, c[2], 0, 18))
      x += c[2] + 10
    end
    K.line(tbl, U2(1, 0, 0, 1), U2(0, 0, 0, 24))
    local stats = C.finalStats or {}
    local row = 0
    for _, n in ipairs(info.nations or {}) do
      row += 1
      local y = 32 + (row - 1) * 28
      local st = n.st or stats[n.id] or (n.id == C.you and C.meState and C.meState.st) or {}
      local rel = C.rel(n.id)
      -- 第八十四包：真人的国家后面写玩家名；掉线由电脑接管的写一声
      local nm = n.name .. ((n.pname and n.id ~= C.you) and ("  " .. n.pname) or "") .. (n.aiTook and L("（电脑接管）", " (AI)") or "")
      local vals = { nm, st.built or "—", (st.killed or 0) + (st.killedB or 0), (st.lost or 0) + (st.lostB or 0), floor(st.harvested or 0), floor(st.oil or 0) }
      x = 0
      for i, c in ipairs(cols) do
        local col = (i == 1) and ((rel == "enemy") and T.BAD or T.GOOD) or T.TEXT
        K.text(tbl, tostring(vals[i]), S.body, (i == 1) and F.body or F.mono, col, (i == 1) and Enum.TextXAlignment.Left or Enum.TextXAlignment.Right,
          U2(0, x, 0, y), U2(0, c[2], 0, 20))
        x += c[2] + 10
      end
    end
  end

  rescale()
  cam:GetPropertyChangedSignal("ViewportSize"):Connect(rescale)

  ---------------------------------------------------------------- 切换

  local function refresh()
    local ph = C.phase
    load.Visible = ph == "play" and not C.worldReady and C.scene == "match"
    if ph == "lobby" then
      start.Text = L("开战", "Start")
      over.Visible = false
      C.overHidden = false
    end
    if C.scene ~= "match" then over.Visible = false end
    if C.scene == "match" then
      nationBox.Visible = false
      sortieBox.Visible = false
    end
    gui.Enabled = nationBox.Visible or sortieBox.Visible or load.Visible or over.Visible
  end
  C.on("match", function()
    refresh()
    if sortieBox.Visible then refreshSummary() end
  end)
  C.on("worldReady", refresh)
  C.on("scene", refresh)
  C.on("modal", refresh)
  C.on("matchOver", function(info)
    if C.overHidden or C.scene ~= "match" then return end
    over.Visible = true
    pcall(showOver, info)
    refresh()
  end)
  C.step("lobby", 80, function()
    if load.Visible ~= (C.phase == "play" and not C.worldReady and C.scene == "match") then refresh() end
  end)
  refresh()
end

return Lobby

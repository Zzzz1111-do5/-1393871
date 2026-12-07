--!optimize 2
-- 建国（客户端）——开战前的「建国」页、建图时的进度、打完的结算页。整屏不透明的深色底（规范：盖住战场的页面不透明），字少。
--   建国：国名、阵营（北约 / 华约，各一辆主战坦克的 3D 小图）、迷彩、国色；对局：对手（1～3 个：性格、难度）、盟友（0～1）、开局时间；一个主按钮「开战」
--   结算：胜利 / 失败、各国的数（生产、击毁、损失、采矿、油井），「再来一局」
local Lobby = {}

function Lobby.init(C)
  local Players = game:GetService("Players")
  local D, Th = C.D, C.Theme
  local T, F, S, A = Th.C, Th.F, Th.S, Th.A
  local L = C.G.L or function(zh) return zh end
  local U2, RGB = UDim2.new, Color3.fromRGB
  local floor = math.floor
  local K = C.ui
  local cam = workspace.CurrentCamera
  local pg = Players.LocalPlayer:WaitForChild("PlayerGui")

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

  local bg = K.frame(gui, U2(1, 0, 1, 0), U2(), T.BG, 0)
  bg.Active = true
  -- 指挥台的底纹：几道很淡的网格线
  for i = 1, 11 do K.line(bg, U2(0, 1, 1, 0), U2(i / 12, 0, 0, 0), 0.96) end
  for i = 1, 6 do K.line(bg, U2(1, 0, 0, 1), U2(0, 0, i / 7, 0), 0.96) end
  local page = scaled(K.frame(bg, U2(0, 1400, 0, 760), U2(0.5, 0, 0.5, 0), T.PANEL, 1))
  page.AnchorPoint = Vector2.new(0.5, 0.5)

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

  ---------------------------------------------------------------- 建国页

  local cfg = { camp = "west", name = "", camo = 1, color = 1, enemies = { { persona = "rush", level = "normal" } }, allies = {}, clock = 15 }
  K.text(page, L("沙盘指挥", "Sand Table Command"), S.title, F.body, T.TEXT, nil, U2(0, 0, 0, 0), U2(0, 400, 0, 26))
  K.line(page, U2(1, 0, 0, 1), U2(0, 0, 0, 36))
  -- 左：国家
  local left = K.frame(page, U2(0, 640, 0, 680), U2(0, 0, 0, 60), T.PANEL, 1)
  label(left, L("国名", "Nation"), 0, 0)
  local nameBox = Instance.new("TextBox")
  nameBox.Size = U2(0, 420, 0, 36)
  nameBox.Position = U2(0, 0, 0, 22)
  nameBox.BackgroundColor3 = T.PANEL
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
  nameBox.Parent = left
  local pad = Instance.new("UIPadding")
  pad.PaddingLeft = UDim.new(0, 10)
  pad.Parent = nameBox
  K.stroke(nameBox, A.line)
  nameBox.FocusLost:Connect(function() cfg.name = nameBox.Text end)

  label(left, L("阵营", "Bloc"), 0, 80)
  local campCards = {}
  local function pickCamp(id)
    cfg.camp = id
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
    b.Size = U2(0, 300, 0, 240)
    b.Position = U2(0, (i - 1) * 320, 0, 102)
    b.BackgroundColor3 = T.PANEL
    b.BackgroundTransparency = 0.35
    b.BorderSizePixel = 0
    b.Parent = left
    local s = K.stroke(b, A.line)
    local glow = K.frame(b, U2(1, 0, 0, 160), U2(0, 0, 0, 0), RGB(255, 255, 255), 0.93)
    local gr = Instance.new("UIGradient")
    gr.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.5, 0), NumberSequenceKeypoint.new(1, 1) })
    gr.Parent = glow
    task.spawn(function()
      local ok, m = pcall(function() return C.unitPreview and C.unitPreview("mbt", cid, 0) end)
      K.preview(b, ok and m or nil, U2(1, 0, 0, 160), U2(0, 0, 0, 0), 140)
    end)
    K.text(b, cp.name, S.title, F.body, T.TEXT, nil, U2(0, 14, 0, 168), U2(1, -20, 0, 26))
    local list = {}
    for _, slot in ipairs({ "mbt", "ifv", "heli", "jet" }) do
      list[#list + 1] = string.match(cp.sub[slot], "^([^·]-)%s*·") or cp.sub[slot]
    end
    local sub = K.text(b, table.concat(list, " · "), S.tiny, F.cond, T.MUTE, nil, U2(0, 14, 0, 200), U2(1, -24, 0, 16))
    sub.TextTruncate = Enum.TextTruncate.AtEnd
    local u = K.frame(b, U2(1, 0, 0, 2), U2(0, 0, 1, -2), T.WARN, 0)
    campCards[cid] = { f = b, s = s, u = u }
    b.MouseButton1Click:Connect(function() pickCamp(cid) end)
  end
  pickCamp("west")

  label(left, L("迷彩", "Camo"), 0, 364)
  local camoBtns = {}
  local function pickCamo(i)
    cfg.camo = i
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
    b.Position = U2(0, (i - 1) * 52, 0, 386)
    b.BackgroundColor3 = RGB(cm.base[1], cm.base[2], cm.base[3])
    b.BorderSizePixel = 0
    b.Parent = left
    K.frame(b, U2(0.4, 0, 0.5, 0), U2(0.55, 0, 0.45, 0), RGB(cm.dark[1], cm.dark[2], cm.dark[3]), 0)
    K.frame(b, U2(0.3, 0, 0.35, 0), U2(0.1, 0, 0.1, 0), RGB(cm.light[1], cm.light[2], cm.light[3]), 0)
    local s = K.stroke(b, A.line)
    camoBtns[i] = { b = b, s = s }
    b.MouseButton1Click:Connect(function() pickCamo(i) end)
  end
  pickCamo(1)
  label(left, L("国色", "Colour"), 0, 438)
  local colBtns = {}
  local function pickCol(i)
    cfg.color = i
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
    b.Position = U2(0, (i - 1) * 38, 0, 460)
    b.BackgroundColor3 = RGB(c[1], c[2], c[3])
    b.BorderSizePixel = 0
    b.Parent = left
    local s = K.stroke(b, A.line)
    colBtns[i] = { b = b, s = s }
    b.MouseButton1Click:Connect(function() pickCol(i) end)
  end
  pickCol(1)

  -- 右：对局
  local right = K.frame(page, U2(0, 680, 0, 680), U2(0, 720, 0, 60), T.PANEL, 1)
  label(right, L("对手", "Opponents"), 0, 0)
  local rowsF = K.frame(right, U2(1, 0, 0, 150), U2(0, 0, 0, 22), T.PANEL, 1)
  local PERS = { L("猛攻", "Rush"), L("科技", "Tech"), L("偷袭", "Raid"), L("随机", "Random") }
  local PKEY = { "rush", "tech", "raid", "random" }
  local LV = {}
  for _, k in ipairs(D.LEVEL_ORDER) do LV[#LV + 1] = D.LEVEL[k].name end
  local function rebuildRows()
    for _, ch in ipairs(rowsF:GetChildren()) do ch:Destroy() end
    for i, e in ipairs(cfg.enemies) do
      local y = (i - 1) * 44
      K.text(rowsF, L("电脑 ", "AI ") .. i, S.small, F.cond, T.TEXT, nil, U2(0, 0, 0, y + 7), U2(0, 60, 0, 17))
      local _, pickP = segmented(rowsF, PERS, 64, y, 64, function(j) e.persona = PKEY[j] end)
      local _, pickL = segmented(rowsF, LV, 330, y, 64, function(j) e.level = D.LEVEL_ORDER[j] end)
      local pi = 1
      for j, k in ipairs(PKEY) do if k == e.persona then pi = j end end
      local li = 2
      for j, k in ipairs(D.LEVEL_ORDER) do if k == e.level then li = j end end
      pickP(pi)
      pickL(li)
      if #cfg.enemies > 1 then
        local x = K.button(rowsF, "−", U2(0, 30, 0, 30), U2(0, 600, 0, y))
        x.MouseButton1Click:Connect(function()
          table.remove(cfg.enemies, i)
          rebuildRows()
        end)
      end
    end
  end
  rebuildRows()
  local addB = K.button(right, L("加一个对手", "Add opponent"), U2(0, 160, 0, 30), U2(0, 64, 0, 160))
  addB.MouseButton1Click:Connect(function()
    if #cfg.enemies + #cfg.allies < 3 then
      cfg.enemies[#cfg.enemies + 1] = { persona = "random", level = "normal" }
      rebuildRows()
    end
  end)
  label(right, L("盟友", "Ally"), 0, 214)
  local _, pickAlly = segmented(right, { L("没有", "None"), L("电脑盟友", "AI ally") }, 64, 236, 120, function(j)
    if j == 2 then
      cfg.allies = { { persona = "tech", level = "normal" } }
      while #cfg.enemies > 2 do table.remove(cfg.enemies) end
      rebuildRows()
    else
      cfg.allies = {}
    end
  end)
  pickAlly(1)
  label(right, L("开局时间", "Start time"), 0, 290)
  local _, pickClock = segmented(right, { L("下午", "Afternoon"), L("黄昏", "Dusk"), L("夜晚", "Night") }, 64, 312, 100, function(j)
    cfg.clock = ({ 15, 17.6, 21 })[j]
  end)
  pickClock(1)
  -- 说明（字少：两行）
  K.text(right, L("采矿、占油井攒钱 · 电力不够生产减半 · 住宅区加人口", "Mine ore and capture oil · keep power up · housing raises population"),
    S.tiny, F.cond, T.MUTE, nil, U2(0, 0, 0, 380), U2(1, 0, 0, 16))
  K.text(right, L("左键选 · 拖框多选 · 右键下令 · F 攻击移动 · WASD 平移 · 滚轮推拉", "LMB select · drag box · RMB order · F attack-move · WASD pan · wheel zoom"),
    S.tiny, F.cond, T.MUTE, nil, U2(0, 0, 0, 400), U2(1, 0, 0, 16))
  -- 只换了脚本、地点文件还开着流式加载：提醒关掉（沙盘的地形是客户端自己写的，流式会把它盖掉）
  local okS, streaming = pcall(function() return workspace.StreamingEnabled end)
  if okS and streaming then
    K.text(right, L("提示：Studio 里选中 Workspace，把 StreamingEnabled 取消勾选再保存（不然地形可能显示不全）", "Tip: turn off Workspace.StreamingEnabled in Studio"),
      S.tiny, F.cond, T.WARN, nil, U2(0, 0, 0, 430), U2(1, 0, 0, 16))
    warn("[建国] 这个地点开着流式加载（Workspace.StreamingEnabled）：沙盘的地形是客户端自己写的，请在 Studio 里关掉再保存")
  end
  local start = K.button(right, L("开战", "Start"), U2(0, 240, 0, 46), U2(1, -240, 0, 620), true)
  start.TextSize = S.sub
  start.MouseButton1Click:Connect(function()
    cfg.name = nameBox.Text
    local enemies = {}
    for _, e in ipairs(cfg.enemies) do
      enemies[#enemies + 1] = { persona = (e.persona ~= "random") and e.persona or nil, level = e.level }
    end
    C.cmd("start", { camp = cfg.camp, name = cfg.name, camo = cfg.camo, color = cfg.color, enemies = enemies, allies = cfg.allies, clock = cfg.clock })
    start.Text = L("开战中……", "Starting…")
  end)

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
  local overBox = scaled(K.frame(over, U2(0, 780, 0, 420), U2(0.5, 0, 0.5, 0), T.PANEL, 1))
  overBox.AnchorPoint = Vector2.new(0.5, 0.5)
  local overT = K.text(overBox, "", 30, F.body, T.TEXT, Enum.TextXAlignment.Center, U2(0, 0, 0, 0), U2(1, 0, 0, 36))
  local overSub = K.text(overBox, "", S.body, F.mono, T.MUTE, Enum.TextXAlignment.Center, U2(0, 0, 0, 44), U2(1, 0, 0, 20))
  local tbl = K.frame(overBox, U2(0, 760, 0, 220), U2(0, 10, 0, 90), T.PANEL, 1)
  local again = K.button(overBox, L("再来一局", "Play again"), U2(0, 220, 0, 44), U2(0.5, -230, 0, 350), true)
  local watch = K.button(overBox, L("看战场", "View battlefield"), U2(0, 220, 0, 44), U2(0.5, 10, 0, 350))
  again.MouseButton1Click:Connect(function() C.cmd("lobby") end)
  watch.MouseButton1Click:Connect(function() over.Visible = false C.overHidden = true end)
  local function showOver(info)
    for _, ch in ipairs(tbl:GetChildren()) do ch:Destroy() end
    local myN = C.nations[C.you]
    local won = myN and info.winner == myN.team
    overT.Text = won and L("胜利", "Victory") or L("失败", "Defeat")
    overT.TextColor3 = won and T.GOOD or T.BAD
    overSub.Text = L("用时 ", "Time ") .. K.fmtT(info.t or C.serverNow())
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
      local vals = { n.name, st.built or "—", (st.killed or 0) + (st.killedB or 0), (st.lost or 0) + (st.lostB or 0), floor(st.harvested or 0), floor(st.oil or 0) }
      x = 0
      for i, c in ipairs(cols) do
        local col = (i == 1) and ((rel == "enemy") and T.BAD or T.GOOD) or T.TEXT
        K.text(tbl, tostring(vals[i]), (i == 1) and S.body or S.body, (i == 1) and F.body or F.mono, col, (i == 1) and Enum.TextXAlignment.Left or Enum.TextXAlignment.Right,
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
    page.Visible = ph == "lobby"
    bg.Visible = ph == "lobby"
    load.Visible = ph == "play" and not C.worldReady
    if ph == "lobby" then
      start.Text = L("开战", "Start")
      over.Visible = false
      C.overHidden = false
    end
    gui.Enabled = (ph == "lobby") or load.Visible or over.Visible
  end
  C.on("match", refresh)
  C.on("worldReady", refresh)
  C.on("matchOver", function(info)
    if C.overHidden then return end
    over.Visible = true
    pcall(showOver, info)
    refresh()
  end)
  C.step("lobby", 80, function()
    -- 大厅里：镜头对着一张空的桌面
    if C.phase == "lobby" then
      cam.CameraType = Enum.CameraType.Scriptable
      cam.CFrame = CFrame.new(0, 300, 400) * CFrame.Angles(-0.6, 0, 0)
    end
    if load.Visible ~= (C.phase == "play" and not C.worldReady) then refresh() end
  end)
  refresh()
end

return Lobby

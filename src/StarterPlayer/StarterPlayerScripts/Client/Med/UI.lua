--!optimize 2
-- 「铁冠」客户端：界面。大厅（选阵营、难度、兵团规模，房主开战）→ 搭战场的进度 → 布阵（倒计时、「开战」）→
--   战斗（顶上兵力对比和计时、底下一排兵团卡：人数、士气、箭、疲劳；战场上每个兵团头顶一面小旗）→ 结算（胜负、伤亡）。
--   配色：羊皮纸 + 深墨色、金边，字少；不写开发口吻的话。
local UI = {}

function UI.init(C)
  local D = C.D
  local UIS = game:GetService("UserInputService")
  local V3, U2, UD = Vector3.new, UDim2.new, UDim.new
  local RGB = Color3.fromRGB
  local floor, min, max = math.floor, math.min, math.max

  local INK = RGB(26, 22, 18)
  local PAPER = RGB(226, 214, 186)
  local GOLD = RGB(196, 160, 92)
  local DIM = RGB(140, 128, 104)
  local FONT = Enum.Font.Merriweather      -- 衬线体（中文字自动用系统的中文字体）
  local FONTB = Enum.Font.Merriweather

  local pg = C.me:WaitForChild("PlayerGui")
  local gui = Instance.new("ScreenGui")
  gui.Name = "MedUI"
  gui.ResetOnSpawn = false
  gui.IgnoreGuiInset = true
  gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
  gui.Parent = pg
  C.gui = gui

  local function frame(parent, size, pos, color, trans, z)
    local f = Instance.new("Frame")
    f.Size, f.Position = size, pos or U2()
    f.BackgroundColor3 = color or INK
    f.BackgroundTransparency = trans or 0
    f.BorderSizePixel = 0
    f.ZIndex = z or 1
    f.Parent = parent
    return f
  end
  local function text(parent, str, size, pos, ts, color, font, align, z)
    local t = Instance.new("TextLabel")
    t.Size, t.Position = size, pos or U2()
    t.BackgroundTransparency = 1
    t.Text = str
    t.TextSize = ts or 16
    t.TextColor3 = color or PAPER
    t.Font = font or FONT
    t.TextXAlignment = align or Enum.TextXAlignment.Center
    t.ZIndex = z or 2
    t.Parent = parent
    return t
  end
  local function button(parent, str, size, pos, cb, z)
    local b = Instance.new("TextButton")
    b.Size, b.Position = size, pos or U2()
    b.BackgroundColor3 = RGB(58, 46, 34)
    b.BorderSizePixel = 0
    b.AutoButtonColor = true
    b.Text = str
    b.TextSize = 18
    b.TextColor3 = PAPER
    b.Font = FONTB
    b.ZIndex = z or 3
    b.Parent = parent
    local st = Instance.new("UIStroke")
    st.Color = GOLD
    st.Thickness = 1
    st.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    st.Parent = b
    local c = Instance.new("UICorner")
    c.CornerRadius = UD(0, 3)
    c.Parent = b
    b.MouseButton1Click:Connect(function()
      local ok, err = pcall(cb)
      if not ok then C.showError(tostring(err)) end
    end)
    return b
  end
  local function corner(o, r)
    local c = Instance.new("UICorner")
    c.CornerRadius = UD(0, r or 4)
    c.Parent = o
  end
  local function stroke(o, col, th)
    local s = Instance.new("UIStroke")
    s.Color = col or GOLD
    s.Thickness = th or 1
    s.Parent = o
    return s
  end

  ---------------------------------------------------------------- 报错一行
  local errL = text(gui, "", U2(1, -40, 0, 22), U2(0, 20, 0, 6), 15, RGB(255, 120, 100), Enum.Font.Gotham, Enum.TextXAlignment.Left, 20)
  local errT = 0
  function C.uiError(m)
    errL.Text = m
    errT = os.clock()
  end

  ---------------------------------------------------------------- 大厅
  local lobby = frame(gui, U2(1, 0, 1, 0), U2(), RGB(18, 15, 12), 0.08, 5)
  local panel = frame(lobby, U2(0, 640, 0, 460), U2(0.5, -320, 0.5, -230), RGB(34, 28, 22), 0, 6)
  corner(panel, 6)
  stroke(panel, GOLD, 1.5)
  text(panel, D.GAME.zh, U2(1, 0, 0, 64), U2(0, 0, 0, 18), 52, GOLD, FONTB, nil, 7)
  text(panel, D.GAME.en, U2(1, 0, 0, 20), U2(0, 0, 0, 78), 19, DIM, Enum.Font.Fondamento, nil, 7)
  local sideBtns, lvlBtns, sizeBtns = {}, {}, {}
  local setup = { side = 1, level = 2, size = 2 }
  local function sendSetup() C.cmd("setup", { side = setup.side, level = setup.level, size = setup.size }) end
  for i = 1, 2 do
    local sd = D.SIDES[i]
    local card = Instance.new("TextButton")
    card.Size = U2(0, 280, 0, 120)
    card.Position = U2(0, 30 + (i - 1) * 300, 0, 116)
    card.BackgroundColor3 = RGB(44, 36, 28)
    card.BorderSizePixel = 0
    card.Text = ""
    card.ZIndex = 7
    card.Parent = panel
    corner(card, 4)
    sideBtns[i] = stroke(card, DIM, 1)
    local sw = frame(card, U2(0, 46, 0, 64), U2(0, 14, 0, 28), D.rgb(sd.rgb), 0, 8)
    corner(sw, 2)
    frame(sw, U2(1, 0, 0, 10), U2(0, 0, 0.45, 0), D.rgb(sd.rgb2), 0, 9)
    text(card, sd.zh, U2(1, -80, 0, 30), U2(0, 72, 0, 24), 24, PAPER, FONTB, Enum.TextXAlignment.Left, 8)
    text(card, sd.en, U2(1, -80, 0, 18), U2(0, 72, 0, 54), 14, DIM, FONT, Enum.TextXAlignment.Left, 8)
    text(card, "「" .. sd.motto .. "」", U2(1, -80, 0, 20), U2(0, 72, 0, 80), 16, GOLD, FONT, Enum.TextXAlignment.Left, 8)
    card.MouseButton1Click:Connect(function()
      setup.side = i
      sendSetup()
    end)
  end
  text(panel, "难度", U2(0, 80, 0, 26), U2(0, 30, 0, 258), 18, DIM, FONT, Enum.TextXAlignment.Left, 7)
  for i, lv in ipairs(D.LEVELS) do
    lvlBtns[i] = button(panel, lv.zh, U2(0, 110, 0, 32), U2(0, 110 + (i - 1) * 122, 0, 254), function()
      setup.level = i
      sendSetup()
    end, 7)
  end
  text(panel, "兵力", U2(0, 80, 0, 26), U2(0, 30, 0, 302), 18, DIM, FONT, Enum.TextXAlignment.Left, 7)
  for i, sz in ipairs(D.SIZES) do
    sizeBtns[i] = button(panel, sz.zh, U2(0, 110, 0, 32), U2(0, 110 + (i - 1) * 122, 0, 298), function()
      setup.size = i
      sendSetup()
    end, 7)
  end
  local beginB = button(panel, "开 战", U2(0, 220, 0, 48), U2(0.5, -110, 0, 352), function() C.cmd("begin") end, 7)
  beginB.TextSize = 26
  local waitL = text(panel, "", U2(1, 0, 0, 24), U2(0, 0, 0, 362), 18, DIM, FONT, nil, 7)
  text(panel, "左键选兵团 · 右键走 / 打 · 右键拖一条线摆阵 · 双击右键冲锋 · WASD 移镜头 · 滚轮远近 · Q E 转向",
    U2(1, -40, 0, 20), U2(0, 20, 0, 414), 14, DIM, FONT, nil, 7)

  local function refreshLobby(st)
    local lb = st.lobby or {}
    setup.side, setup.level, setup.size = lb.side or 1, lb.level or 2, lb.size or 2
    for i, s in ipairs(sideBtns) do
      s.Color = (i == setup.side) and GOLD or DIM
      s.Thickness = (i == setup.side) and 2.5 or 1
    end
    for i, b in ipairs(lvlBtns) do b.BackgroundColor3 = (i == setup.level) and RGB(110, 84, 46) or RGB(58, 46, 34) end
    for i, b in ipairs(sizeBtns) do b.BackgroundColor3 = (i == setup.size) and RGB(110, 84, 46) or RGB(58, 46, 34) end
    beginB.Visible = st.host == true
    waitL.Text = st.host and "" or ("等 " .. tostring(lb.host or "房主") .. " 开战")
  end

  ---------------------------------------------------------------- 搭战场的进度
  local loading = frame(gui, U2(1, 0, 1, 0), U2(), RGB(16, 13, 10), 0, 15)
  loading.Visible = false
  local loadL = text(loading, "", U2(1, 0, 0, 40), U2(0, 0, 0.5, -20), 24, PAPER, FONTB, nil, 16)

  ---------------------------------------------------------------- 顶栏：兵力对比、计时、布阵 / 暂停
  local top = frame(gui, U2(0, 520, 0, 52), U2(0.5, -260, 0, 8), RGB(30, 25, 20), 0.15, 4)
  corner(top, 4)
  stroke(top, GOLD, 1)
  top.Visible = false
  local balBg = frame(top, U2(1, -24, 0, 10), U2(0, 12, 0, 8), RGB(20, 18, 15), 0, 5)
  local balA = frame(balBg, U2(0.5, 0, 1, 0), U2(), RGB(150, 30, 26), 0, 6)
  local balB = frame(balBg, U2(0.5, 0, 1, 0), U2(0.5, 0, 0, 0), RGB(30, 58, 132), 0, 6)
  local topL = text(top, "", U2(1, -150, 0, 26), U2(0, 12, 0, 22), 18, PAPER, FONTB, Enum.TextXAlignment.Left, 5)
  local readyB = button(top, "开 战", U2(0, 120, 0, 28), U2(1, -132, 0, 21), function() C.cmd("ready") end, 6)
  local pauseB = button(top, "暂停", U2(0, 70, 0, 24), U2(1, -82, 0, 23), function() C.cmd("pause") end, 6)
  pauseB.TextSize = 15

  ---------------------------------------------------------------- 兵团卡
  local bar = frame(gui, U2(1, -40, 0, 112), U2(0, 20, 1, -122), RGB(0, 0, 0), 1, 4)
  local layout = Instance.new("UIListLayout")
  layout.FillDirection = Enum.FillDirection.Horizontal
  layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
  layout.Padding = UD(0, 6)
  layout.Parent = bar
  bar.Visible = false
  local cards = {}
  local lastClick = {}
  local function buildCards()
    for _, c in pairs(cards) do c.root:Destroy() end
    cards = {}
    if not C.units then return end
    local ids = {}
    for id, u in pairs(C.units) do
      if u.side == C.humanSide then ids[#ids + 1] = id end
    end
    table.sort(ids)
    for order_, id in ipairs(ids) do
      local u = C.units[id]
      local root = Instance.new("TextButton")
      root.Size = U2(0, 82, 0, 106)
      root.BackgroundColor3 = RGB(40, 33, 26)
      root.BorderSizePixel = 0
      root.Text = ""
      root.LayoutOrder = order_
      root.ZIndex = 5
      root.Parent = bar
      corner(root, 3)
      local st = stroke(root, DIM, 1)
      frame(root, U2(1, 0, 0, 5), U2(), D.rgb(D.SIDES[u.side].rgb), 0, 6)
      local glyph = text(root, u.def.short, U2(1, 0, 0, 40), U2(0, 0, 0, 8), 34, PAPER, FONTB, nil, 6)
      text(root, u.def.zh, U2(1, -6, 0, 16), U2(0, 3, 0, 48), 13, DIM, FONT, nil, 6)
      local men = text(root, "", U2(1, 0, 0, 18), U2(0, 0, 0, 63), 15, PAPER, FONTB, nil, 6)
      local mor = frame(root, U2(1, -12, 0, 5), U2(0, 6, 0, 85), RGB(20, 18, 14), 0, 6)
      local morF = frame(mor, U2(1, 0, 1, 0), U2(), RGB(120, 170, 90), 0, 7)
      local amm = frame(root, U2(1, -12, 0, 4), U2(0, 6, 0, 94), RGB(20, 18, 14), 0, 6)
      local ammF = frame(amm, U2(1, 0, 1, 0), U2(), RGB(200, 180, 120), 0, 7)
      amm.Visible = u.def.weapon == "bow"
      local flag = text(root, "", U2(1, 0, 0, 14), U2(0, 0, 0, 30), 12, RGB(255, 140, 110), FONTB, Enum.TextXAlignment.Right, 8)
      root.MouseButton1Click:Connect(function()
        local now = os.clock()
        local shift = UIS:IsKeyDown(Enum.KeyCode.LeftShift) or UIS:IsKeyDown(Enum.KeyCode.RightShift)
        C.select({ id }, shift)
        if lastClick[id] and now - lastClick[id] < 0.35 then
          local x, z = C.unitPos(u)
          if x then C.focusOn(x, z, 90) end
        end
        lastClick[id] = now
      end)
      cards[id] = { root = root, st = st, men = men, morF = morF, ammF = ammF, flag = flag, glyph = glyph, u = u }
    end
  end
  C.on("troopsBuilt", buildCards)

  ---------------------------------------------------------------- 兵团头顶的小旗（每个兵团一面：国色、兵种字、士气条）
  local markFold = Instance.new("Folder")
  markFold.Name = "MedMarkers"
  markFold.Parent = workspace
  local marks = {}
  local function buildMarks()
    markFold:ClearAllChildren()
    marks = {}
    for id, u in pairs(C.units or {}) do
      local anchor = Instance.new("Part")
      anchor.Size = V3(0.2, 0.2, 0.2)
      anchor.Transparency = 1
      anchor.Anchored, anchor.CanCollide, anchor.CanQuery, anchor.CanTouch = true, false, false, false
      anchor.Parent = markFold
      local bb = Instance.new("BillboardGui")
      bb.Size = U2(0, 34, 0, 44)
      bb.AlwaysOnTop = true
      bb.LightInfluence = 0
      bb.MaxDistance = 2400
      bb.Adornee = anchor
      bb.Parent = anchor
      local fl = frame(bb, U2(1, 0, 0, 32), U2(), D.rgb(D.SIDES[u.side].rgb), 0.05, 1)
      corner(fl, 2)
      local st = stroke(fl, (u.side == C.humanSide) and GOLD or RGB(60, 50, 40), 1.2)
      text(fl, u.def.short, U2(1, 0, 1, 0), U2(), 20, D.rgb(D.SIDES[u.side].rgb2), FONTB, nil, 2)
      local mb = frame(bb, U2(1, 0, 0, 5), U2(0, 0, 0, 36), RGB(20, 18, 14), 0, 1)
      local mf = frame(mb, U2(1, 0, 1, 0), U2(), RGB(120, 170, 90), 0, 2)
      marks[id] = { a = anchor, bb = bb, st = st, mf = mf, fl = fl }
    end
  end
  C.on("troopsBuilt", buildMarks)

  ---------------------------------------------------------------- 结算
  local res = frame(gui, U2(0, 560, 0, 420), U2(0.5, -280, 0.5, -210), RGB(34, 28, 22), 0.02, 10)
  corner(res, 6)
  stroke(res, GOLD, 1.5)
  res.Visible = false
  local resT = text(res, "", U2(1, 0, 0, 60), U2(0, 0, 0, 14), 46, GOLD, FONTB, nil, 11)
  local resS = text(res, "", U2(1, 0, 0, 22), U2(0, 0, 0, 74), 17, DIM, FONT, nil, 11)
  local resList = frame(res, U2(1, -40, 0, 250), U2(0, 20, 0, 104), RGB(0, 0, 0), 1, 11)
  local resLay = Instance.new("UIListLayout")
  resLay.Padding = UD(0, 2)
  resLay.Parent = resList
  button(res, "再来一场", U2(0, 180, 0, 40), U2(0.5, -90, 1, -56), function() C.cmd("again") end, 12)

  local function showResults(r)
    for _, ch in ipairs(resList:GetChildren()) do
      if ch:IsA("TextLabel") then ch:Destroy() end
    end
    local win = r.winner == C.humanSide
    resT.Text = (r.winner == 0) and "两败俱伤" or (win and "大 捷" or "败 退")
    resT.TextColor3 = win and GOLD or RGB(200, 110, 90)
    local me = C.humanSide
    local st = r.stats or {}
    local mine_ = st[me] or {}
    resS.Text = string.format("用时 %d 分 %02d 秒 · 我军阵亡 %d · 斩敌 %d · 放箭 %d", floor((r.t or 0) / 60), floor((r.t or 0) % 60),
      mine_.lost or 0, mine_.killed or 0, mine_.shot or 0)
    for _, u in ipairs(r.units or {}) do
      if u.side == me then
        local def = D.UNITS[u.key]
        text(resList, string.format("%s　　剩 %d / %d　　斩 %d%s", def.zh, u.alive, u.n0, u.kills, u.shattered and "　　溃散" or ""),
          U2(1, 0, 0, 22), U2(), 17, PAPER, FONT, Enum.TextXAlignment.Left, 12)
      end
    end
    res.Visible = true
  end

  ---------------------------------------------------------------- 状态切换
  C.on("state", function(st, was)
    lobby.Visible = (st.phase == "lobby")
    if st.phase == "lobby" then refreshLobby(st) end
    top.Visible = (st.phase == "deploy" or st.phase == "battle")
    bar.Visible = top.Visible
    readyB.Visible = (st.phase == "deploy") and not st.ready
    pauseB.Visible = (st.phase == "battle") and st.solo == true
    pauseB.Text = st.paused and "继续" or "暂停"
    res.Visible = false
    if st.phase == "over" and st.res then showResults(st.res) end
    markFold.Parent = (st.phase == "lobby") and nil or workspace
  end)

  ---------------------------------------------------------------- 每帧刷新
  local anchors, anchorCF = {}, {}
  C.step("ui", 80, function(dt)
    if errT > 0 and os.clock() - errT > 8 then errL.Text = "" errT = 0 end
    -- 搭战场的进度
    local wp = C.worldProgress
    loading.Visible = (C.phase == "deploy" or C.phase == "battle") and wp ~= nil and wp < 1
    if loading.Visible then loadL.Text = string.format("铺开战场…… %d%%", floor((wp or 0) * 100)) end
    if not C.units or C.phase == "lobby" then return end
    -- 顶栏
    local str = { 0, 0 }
    for _, u in pairs(C.units) do
      if u.alive > 0 and u.state ~= "rout" and u.state ~= "gone" then str[u.side] = str[u.side] + u.alive * u.def.value end
    end
    local me = C.humanSide or 1
    local foe = (me == 1) and 2 or 1
    local tot = max(1, str[1] + str[2])
    balA.Size = U2(str[me] / tot, 0, 1, 0)
    balA.BackgroundColor3 = D.rgb(D.SIDES[me].rgb)
    balB.Position = U2(str[me] / tot, 0, 0, 0)
    balB.Size = U2(str[foe] / tot, 0, 1, 0)
    balB.BackgroundColor3 = D.rgb(D.SIDES[foe].rgb)
    local st = C.state or {}
    if C.phase == "deploy" then
      local left = max(0, (st.deployLeft or 0))
      topL.Text = string.format("布阵　%d 秒", floor(left))
    elseif C.phase == "battle" then
      local t = C.serverNow()
      topL.Text = string.format("%s　%d:%02d%s", D.SIDES[me].zh, floor(t / 60), floor(t % 60), st.paused and "　（暂停）" or "")
    end
    -- 兵团卡
    for id, c in pairs(cards) do
      local u = c.u
      local sel = C.sel[id]
      c.st.Color = sel and GOLD or DIM
      c.st.Thickness = sel and 2.5 or 1
      c.men.Text = string.format("%d / %d", u.alive, u.n0)
      local m = math.clamp(u.morale / 100, 0, 1)
      c.morF.Size = U2(m, 0, 1, 0)
      c.morF.BackgroundColor3 = (m > 0.5) and RGB(120, 170, 90) or ((m > 0.28) and RGB(210, 170, 70) or RGB(200, 80, 60))
      if u.def.weapon == "bow" then c.ammF.Size = U2(math.clamp(u.ammo / max(1, u.n0 * (u.def.ammo or 1)), 0, 1), 0, 1, 0) end
      local gone = (u.alive <= 0 or u.state == "gone")
      c.root.BackgroundColor3 = gone and RGB(24, 22, 20) or ((u.state == "rout") and RGB(70, 30, 24) or RGB(40, 33, 26))
      c.flag.Text = gone and "覆灭" or ((u.state == "rout") and "溃逃" or ((u.state == "melee") and "交战" or (u.brace and "顶矛" or (u.running and "跑" or ""))))
      c.glyph.TextTransparency = gone and 0.6 or 0
    end
    -- 头顶小旗：跟着兵团走
    table.clear(anchors)
    table.clear(anchorCF)
    for id, mk in pairs(marks) do
      local u = C.units[id]
      local x, z
      if u then x, z = C.unitPos(u) end
      if x and u.state ~= "gone" then
        local y = C.map.h(x, z) + (u.def.mounted and 16 or 11)
        anchors[#anchors + 1] = mk.a
        anchorCF[#anchorCF + 1] = CFrame.new(x, y, z)
        mk.bb.Enabled = true
        mk.st.Color = (C.sel[id] and GOLD) or ((C.hover == u) and PAPER) or ((u.side == C.humanSide) and RGB(120, 100, 60) or RGB(50, 40, 32))
        mk.st.Thickness = C.sel[id] and 2.5 or 1.2
        local m = math.clamp(u.morale / 100, 0, 1)
        mk.mf.Size = U2(m, 0, 1, 0)
        mk.mf.BackgroundColor3 = (m > 0.5) and RGB(120, 170, 90) or ((m > 0.28) and RGB(210, 170, 70) or RGB(200, 80, 60))
        mk.fl.BackgroundTransparency = (u.state == "rout") and 0.55 or 0.05
      else
        mk.bb.Enabled = false
      end
    end
    if #anchors > 0 then workspace:BulkMoveTo(anchors, anchorCF, Enum.BulkMoveMode.FireCFrameChanged) end
  end)

  -- 框选的框
  local box = frame(gui, U2(), U2(), GOLD, 0.85, 3)
  stroke(box, GOLD, 1)
  box.Visible = false
  C.step("box", 81, function()
    local b = C.dragBox
    if b then
      local a, c = b[1], b[2]
      box.Position = U2(0, min(a.X, c.X), 0, min(a.Y, c.Y))
      box.Size = U2(0, math.abs(a.X - c.X), 0, math.abs(a.Y - c.Y))
      box.Visible = true
    else
      box.Visible = false
    end
  end)
end

return UI

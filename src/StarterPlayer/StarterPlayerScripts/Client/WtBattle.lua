--!optimize 2
-- Roblox全面大战场（客户端）——战雷式对局的界面（用户 11-24 夜「把整个游戏做成战雷」③：对局玩法）
--   服务器 WtMatch.lua 推的 S.wt：{ sp, free 第一辆免费还在, paid 花 SP 出过几辆, order 阵容（先后）, ln 每型出过几次, lost 每型被毁几次, max, backup, earned, vk, ak }
--   · SP：比分条下面一块「SP 350 · 出击阵容 2 / 5」（部署界面、步行时；开车开飞机时收起，那时是战雷的车辆界面），攒了 SP 下面飘「+100 SP」
--   · 选车（Depot.lua 的召唤列表）：每张卡写这辆现在要多少 SP（免费 / 够了金黄 / 不够红），阵容满了、备用用完了写出来；标题行带上 SP
--   · 结算（一局打完、不是 PvE）：战雷那样——中间一条大字「任务完成 / 任务失败」，下面我方 / 敌方两张表（名次、名字、得分、击毁、击落、击杀、
--     占点、阵亡，自己那行高亮），最下面这一局的得分、经验、攒的 SP、下一局倒计时；原来的结算卡（UI.lua）收起
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")

local WtBattle = {}

function WtBattle.init(G)
  local Config = require(RS:WaitForChild("Config"))
  local VD = require(RS:WaitForChild("VehDefs"))
  local AD = require(RS:WaitForChild("AirDefs"))
  local V2, UD2 = Vector2.new, UDim2.new
  local RGB = Color3.fromRGB
  local me = Players.LocalPlayer
  local function T(k, ...) return G.T and G.T(k, ...) or k end
  local BOLD, MED, BLACK = Enum.Font.Roboto, Enum.Font.Roboto, Enum.Font.Roboto   -- 12-04：不用最粗的那一档了
  local LEFT, RIGHT = Enum.TextXAlignment.Left, Enum.TextXAlignment.Right
  local TH = G.Theme   -- 统一外观（docs/style.md）
  local WHITE, MUTE, INK = TH.C.TEXT, TH.C.MUTE, TH.C.INK
  local GOOD, BAD, GOLD = TH.C.GOOD, TH.C.BAD, TH.C.WARN

  -- 聊天窗（12-04）：Roblox 自带的默认在左上角——那里现在是档位 / 转速 / 速度（坦克）、飞行参数表（飞机）。
  --   战雷的聊天记录在屏幕左边中间偏下、损伤图上面：把自带的聊天窗挪到左边中间、收窄收矮（位置只能选 上 / 中 / 下，没法再细调）
  pcall(function()
    local cw = game:GetService("TextChatService"):FindFirstChildOfClass("ChatWindowConfiguration")
    if cw then
      cw.HorizontalAlignment = Enum.HorizontalAlignment.Left
      cw.VerticalAlignment = Enum.VerticalAlignment.Center
      cw.HeightScale, cw.WidthScale = 0.6, 0.8
    end
  end)

  local gui = Instance.new("ScreenGui")
  gui.Name = "WtBattle"
  gui.ResetOnSpawn = false
  gui.IgnoreGuiInset = true
  gui.DisplayOrder = 12   -- 盖在部署界面上面（结算页要盖住一切）
  gui.Parent = me:WaitForChild("PlayerGui")

  local function frame(parent, size, pos, color, tr, anchor)
    local f = Instance.new("Frame")
    f.Size, f.Position, f.AnchorPoint = size, pos or UD2(), anchor or V2()
    f.BackgroundColor3, f.BackgroundTransparency, f.BorderSizePixel = color or INK, tr or 0, 0
    f.Parent = parent
    return f
  end
  local function label(parent, text, size, pos, ts, color, font, anchor, align)
    local l = Instance.new("TextLabel")
    l.Size, l.Position, l.AnchorPoint = size, pos or UD2(), anchor or V2()
    l.BackgroundTransparency = 1
    l.Text, l.TextSize, l.TextColor3, l.Font = text or "", ts or 13, color or WHITE, font or BOLD
    l.TextXAlignment = align or Enum.TextXAlignment.Center
    l.TextStrokeTransparency, l.TextStrokeColor3 = 0.6, INK
    l.Parent = parent
    return l
  end
  local function hex(c) return string.format("#%02X%02X%02X", math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5)) end
  local function teamColor(t)
    -- 队伍的颜色按看的人算：自己这一边绿、对面红、中立灰（统一外观 docs/style.md，不再攻方一律红、守方一律绿）
    if t ~= "atk" and t ~= "def" then return TH.C.NEUTRAL end
    return TH.side(t)
  end

  ---------------------------------------------------------------- SP 那一块
  -- 12-04（去卡通感）：一行带描边的字（原来圆角深色底 + 金色描边的小牌子）
  local chip = frame(gui, UD2(0, 260, 0, 26), UD2(0.5, 0, 0, 80), RGB(8, 12, 14), 1, V2(0.5, 0))
  chip.Name = "WtSp"
  chip.Visible = false
  local chipT = label(chip, "", UD2(1, -16, 1, 0), UD2(0, 8, 0, 0), 13, WHITE, MED)
  chipT.RichText = true
  chipT.TextStrokeTransparency = 0.45
  local gainT = label(gui, "", UD2(0, 160, 0, 18), UD2(0.5, 0, 0, 110), 15, GOLD, BLACK, V2(0.5, 0))
  gainT.Name = "WtSpGain"
  gainT.Visible = false
  local lastSp, gainUntil, gainSum = nil, 0, 0

  local function catOf(id)
    local d = AD.get(id)
    if d then return d.cat end
    d = VD.get(id)
    return d and d.cat or "ship"
  end
  -- 这一型现在的状态：字、颜色
  local function tagOf(id, cat, w, S)
    local n = (w.ln and w.ln[id]) or 0
    if n == 0 and #(w.order or {}) >= (w.max or 5) then return T("wtm.full"), MUTE end
    if n >= 1 + (w.backup or 1) then return T("wtm.used"), BAD end
    local c = 0
    if S.phase == "battle" and not w.free then c = Config.WtCost(id, cat or catOf(id), w.paid or 0) end
    local txt, col
    if c == 0 then txt, col = T("wtm.free"), GOOD
    else txt, col = T("wtm.cost", c), (c <= (w.sp or 0)) and GOLD or BAD end
    if n >= 1 then txt ..= "    " .. T("wtm.backup") end   -- 已经出过一次：这次是备用
    return txt, col
  end
  G.wtTagOf = function(id, cat) local S = G.S return (S and S.wt) and tagOf(id, cat, S.wt, S) or nil end   -- 测试用
  -- Depot.lua 的召唤卡片：y 是这张卡上放这行字的高度（跟左边那行「类别、名额」并排，靠右）
  function G.wtCardTag(b, id, cat, y)
    local S = G.S
    local w = S and S.wt
    if not w then return end
    local txt, col = tagOf(id, cat, w, S)
    local l = label(b, txt, UD2(0, 120, 0, 16), UD2(1, -10, 0, y or 74), 12, col, BLACK, V2(1, 0), RIGHT)
    l.Name = "WtSpTag"
  end
  function G.wtSpLine()
    local S = G.S
    local w = S and S.wt
    if not w then return nil end
    return T("wtm.sp", w.sp or 0) .. "    " .. T("wtm.lineup", #(w.order or {}), w.max or 5)
  end

  ---------------------------------------------------------------- 出击栏（战雷：阵亡以后在出击界面直接选车，人在车里出生）
  --   部署界面下面一条：本队能开的地面车一排、飞机直升机一排，每张卡写名字、这辆现在要多少 SP（免费 / 够了 / 不够 / 阵容满了 / 备用用完）；
  --   点一张 → 服务器 WtMatch.lua G.ACT.wtDeployVeh（在主基地出生、出车、坐进去）；装备照部署界面左下选的
  local strip = Instance.new("ScrollingFrame")
  strip.Name = "WtLineup"
  strip.Size, strip.Position, strip.AnchorPoint = UD2(0.62, 0, 0, 76), UD2(0.5, 0, 1, -104), V2(0.5, 1)
  strip.BackgroundColor3, strip.BackgroundTransparency, strip.BorderSizePixel = RGB(8, 12, 14), 0.35, 0
  strip.ScrollingDirection = Enum.ScrollingDirection.X
  strip.ScrollBarThickness = 4
  strip.CanvasSize = UD2(0, 0, 0, 0)
  strip.AutomaticCanvasSize = Enum.AutomaticSize.X
  strip.Visible = false
  strip.Parent = gui
  do
    local l = Instance.new("UIListLayout")
    l.FillDirection = Enum.FillDirection.Horizontal
    l.Padding = UDim.new(0, 6)
    l.VerticalAlignment = Enum.VerticalAlignment.Center
    l.SortOrder = Enum.SortOrder.LayoutOrder
    l.Parent = strip
    local pd = Instance.new("UIPadding")
    pd.PaddingLeft, pd.PaddingRight = UDim.new(0, 8), UDim.new(0, 8)
    pd.Parent = strip
  end
  local stripTitle = label(gui, "", UD2(0.62, 0, 0, 18), UD2(0.5, 0, 1, -182), 13, GOLD, BOLD, V2(0.5, 1), LEFT)
  stripTitle.Visible = false
  local cards, cardKey, cardGen = {}, nil, 0
  local function buildCards(S)
    local team = S.team or "atk"
    local key = team .. ":" .. tostring(#(S.wt and S.wt.order or {}))
    if key == cardKey and #cards > 0 then return end
    cardKey = key
    cardGen += 1
    for _, c in ipairs(cards) do c.b:Destroy() end
    cards = {}
    local ids = {}
    for _, cat in ipairs({ "tank", "apc", "aa", "arty", "jet", "heli" }) do
      for _, id in ipairs(Config.TeamVehicles(team, cat)) do table.insert(ids, { id = id, cat = cat }) end
    end
    for i, it in ipairs(ids) do
      local b = Instance.new("TextButton")
      b.Name = "Deploy_" .. it.id
      b.Text = ""
      b.LayoutOrder = i
      b.Size = UD2(0, 132, 0, 60)
      b.BackgroundColor3, b.BackgroundTransparency, b.BorderSizePixel = RGB(22, 26, 30), 0.1, 0
      b.AutoButtonColor = true
      b.Parent = strip
      local st = Instance.new("UIStroke")
      st.Color, st.Transparency, st.Thickness = WHITE, 0.85, 1
      st.Parent = b
      local nm = string.match(T("veh." .. it.id), "^(%S+)") or T("veh." .. it.id)
      label(b, nm, UD2(1, -10, 0, 20), UD2(0, 6, 0, 5), 14, WHITE, BLACK, nil, LEFT)
      label(b, T("vcat." .. it.cat), UD2(1, -10, 0, 14), UD2(0, 6, 0, 24), 11, MUTE, MED, nil, LEFT)
      local tag = label(b, "", UD2(1, -10, 0, 16), UD2(0, 6, 1, -20), 12, GOLD, BLACK, nil, LEFT)
      b.Activated:Connect(function()
        local sel = G.deploySel
        G.R.Act:FireServer("wtDeployVeh", it.id, sel and sel.kit or nil)
      end)
      table.insert(cards, { b = b, tag = tag, id = it.id, cat = it.cat, st = st })
    end
  end
  local stripS, stripLang, stripGen = nil, nil, -1   -- 上次写卡片时的战况表、语言、第几批卡
  local function stepStrip(S)
    local dying = G.deathFxOn ~= nil and G.deathFxOn() == true
    -- 机库开着（D 的 TechUI：Config.Wt.noInfantry，玩家不当步兵）就是它管出击——这条出击栏只在还能当步兵的时候出来
    local hangar = G.hangarActive ~= nil and G.hangarActive() == true
    local show = S.wt ~= nil and S.alive == false and (S.phase == "battle" or S.phase == "prep") and not dying and not hangar
      and not (G.menuShown and G.menuShown()) and not G.factionOpen and S.picked ~= false
    strip.Visible, stripTitle.Visible = show, show
    if not show then stripS = nil return end
    buildCards(S)
    -- 卡上的字、描边只跟服务器推的战况（G.S，一秒两次）有关：没来新的就不每帧重写几十张卡（11-27 M3 丝滑）
    if S == stripS and G.lang == stripLang and cardGen == stripGen then return end
    stripS, stripLang, stripGen = S, G.lang, cardGen
    stripTitle.Text = T("wtm.lineupTitle") .. "    " .. (G.wtSpLine() or "")
    for _, c in ipairs(cards) do
      local txt, col = tagOf(c.id, c.cat, S.wt, S)
      c.tag.Text, c.tag.TextColor3 = txt, col
      local inLine = (S.wt.ln and S.wt.ln[c.id] or 0) > 0
      c.st.Color, c.st.Transparency = inLine and GOLD or WHITE, inLine and 0.2 or 0.85
    end
  end

  ---------------------------------------------------------------- 结算页
  -- 12-04 用户「目前游戏ui ai感卡通感很强」：结算页的底原来透 22%——后面的提示条、小地图、小队名单、屏幕中间的大字全透出来叠成一团；
  --   改成完全不透。标题不用 46 号最粗的字，下面那道金线去掉；表头的队色线 1 像素；奖励两行用白 / 灰字（原来整行金黄）
  local K = G.Kit or require(RS:WaitForChild("UiKit"))
  local res = frame(gui, UD2(1, 0, 1, 0), nil, RGB(10, 12, 14), 0)
  res.Name = "WtResults"
  gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling   -- 底纹、暗角画在 ZIndex 0
  K.pageBack(res)
  res.Active = true
  res.Visible = false
  -- 遮罩始终铺满屏幕。矮屏只让名次表滚动，标题、个人奖励和倒计时保持可见。
  local body = frame(res, UD2(), UD2(0.5, 0, 0.5, 0), INK, 1, V2(0.5, 0.5))
  body.Name = "Summary"
  local banT = label(body, "", UD2(), nil, 30, WHITE, BOLD)
  banT.Name = "Title"
  local banS = label(body, "", UD2(), nil, 14, MUTE, MED)
  banS.Name = "Reason"
  local tables = Instance.new("ScrollingFrame")
  tables.Name = "Teams"
  tables.BackgroundTransparency, tables.BorderSizePixel, tables.ScrollBarThickness = 1, 0, 4
  tables.ScrollingDirection = Enum.ScrollingDirection.Y
  tables.ScrollBarImageColor3 = MUTE
  tables.ClipsDescendants = true
  tables.Parent = body
  local rewards = label(body, "", UD2(), nil, 14, WHITE, MED)
  local treeT = label(body, "", UD2(), nil, 12, MUTE, MED)
  treeT.Name = "TreeResult"
  treeT.TextWrapped = true
  treeT.TextTruncate = Enum.TextTruncate.AtEnd
  local nextT = label(body, "", UD2(), nil, 13, WHITE, MED)
  nextT.Name = "Countdown"

  local keys = { "#", "wtm.cName", "wtm.cScore", "wtm.cVk", "wtm.cAk", "wtm.cK", "wtm.cC", "wtm.cD" }
  local function makeCells(parent, header)
    local cells = {}
    for i = 1, #keys do
      local l = label(parent, "", UD2(), nil, header and 12 or 13, MUTE, (header or i == 2) and MED or TH.F.num, nil, i == 2 and LEFT or nil)
      l.TextTruncate = Enum.TextTruncate.AtEnd
      cells[i] = l
    end
    return cells
  end
  local function makeTable(name)
    local root = frame(tables, UD2(), nil, RGB(15, 19, 22), 0)
    root.Name = name
    K.skin(root, "panel", { r = 0, edge = false, grain = false })
    local head = frame(root, UD2(1, 0, 0, 16), UD2(0, 0, 0, 24), INK, 1)
    return {
      root = root, header = makeCells(head, true), rows = {},
      title = label(root, "", UD2(1, -16, 0, 22), UD2(0, 8, 0, 2), 14, WHITE, BOLD, nil, LEFT),
      bar = frame(root, UD2(1, 0, 0, 1), nil, WHITE, 0.3),
    }
  end
  local tA, tB = makeTable("Allies"), makeTable("Opponents")
  local board, lastBoard, lastTeam, lastLang, lastView, lastResult
  local baseBoard = G.onBoard
  G.onBoard = function(d)
    if type(d) == "table" then board = d end
    if baseBoard then return baseBoard(d) end
  end

  local function fill(o, team, width, rowH)
    local rows = {}
    for _, r in ipairs(board or {}) do
      if r.t == team then table.insert(rows, r) end
    end
    table.sort(rows, function(a, b)
      if (a.s or 0) ~= (b.s or 0) then return (a.s or 0) > (b.s or 0) end
      if a.n ~= b.n then return (a.n or "") < (b.n or "") end
      return (a.id or 0) < (b.id or 0)
    end)
    local col = teamColor(team)
    o.bar.BackgroundColor3 = col
    o.title.Text = T(o == tA and "result.home" or "result.away")
    o.title.TextColor3 = col:Lerp(WHITE, 0.3)
    -- 小屏保留名次、玩家、得分和占点。姓名单独截断，不挤进右边的数字。
    local widths = width >= 460 and { 28, 0, 64, 55, 44, 44, 44, 52 } or { 24, 0, 48, 0, 0, 0, 38, 0 }
    local spare = width - 16
    for _, w in ipairs(widths) do spare -= w end
    widths[2] = math.max(32, spare)
    local function setCells(cells, values, mine)
      local x = 8
      for j, l in ipairs(cells) do
        local w = widths[j]
        l.Visible = w > 0
        if w > 0 then
          l.Size, l.Position = UD2(0, w, 1, 0), UD2(0, x, 0, 0)
          if values then
            l.Text = tostring(values[j] or 0)
            l.TextColor3 = mine and GOLD or (j == 2 and WHITE or MUTE:Lerp(WHITE, 0.4))
          else
            l.Text = j == 1 and "#" or T(keys[j])
          end
          x += w
        end
      end
    end
    setCells(o.header)
    for i, r in ipairs(rows) do
      local row = o.rows[i]
      if not row then
        local f = frame(o.root, UD2(), nil, WHITE, 1)
        row = { f = f, c = makeCells(f, false) }
        o.rows[i] = row
      end
      local mine = r.id == me.UserId
      if mine then o.title.Text ..= "    " .. T("result.rank", i) end
      row.f.Visible, row.f.Name = true, mine and "Me" or "Row"
      row.f.Position, row.f.Size = UD2(0, 0, 0, 42 + (i - 1) * rowH), UD2(1, 0, 0, rowH)
      row.f.BackgroundTransparency = mine and 0.88 or ((i % 2 == 0) and 0.97 or 1)
      setCells(row.c, { i, r.n or "?", r.s, r.vk, r.ak, r.k, r.c, r.d }, mine)
    end
    for i = #rows + 1, #o.rows do o.rows[i].f.Visible = false end
    local h = 46 + #rows * rowH
    o.root.Size = UD2(0, width, 0, h)
    return h
  end

  G.wtResultsOn = function()
    local S = G.S
    return S ~= nil and S.phase == "end" and S.showResults ~= false and not S.pve
      and S.wt ~= nil and not (G.inTestDrive and G.inTestDrive())
  end
  local function stepResults(S)
    local on = G.wtResultsOn()
    if on ~= res.Visible then
      res.Visible = on
      lastResult, lastView, lastBoard = nil, nil, nil
      if on then tables.CanvasPosition = V2() end
    end
    if not on then return end
    local vp = workspace.CurrentCamera.ViewportSize
    local mine = S.team or "atk"
    local other = mine == "atk" and "def" or "atk"
    local compact = vp.Y < 520 or vp.X < 960
    if lastBoard ~= board or lastView ~= vp or lastTeam ~= mine or lastLang ~= G.lang then
      lastBoard, lastView, lastTeam, lastLang = board, vp, mine, G.lang
      lastResult = nil
      local w = math.min(1088, vp.X - (compact and 24 or 64))
      local h = math.min(540, vp.Y - (compact and 20 or 56))
      local top, footer = compact and 56 or 94, compact and 76 or 102
      body.Size = UD2(0, w, 0, h)
      banT.TextSize = compact and 20 or 30
      banT.Size = UD2(1, 0, 0, compact and 26 or 48)
      banS.Position = UD2(0, 0, 0, compact and 26 or 48)
      banS.Size = UD2(1, 0, 0, 22)
      banS.TextSize = compact and 12 or 14
      tables.Position, tables.Size = UD2(0, 0, 0, top), UD2(1, 0, 0, h - top - footer)
      local gap = compact and 10 or 24
      local stack = w < 480
      local tw = stack and w - 6 or math.floor((w - gap - 6) / 2)
      local rowH = compact and 20 or 25
      local ha, hb = fill(tA, mine, tw, rowH), fill(tB, other, tw, rowH)
      tB.root.Position = stack and UD2(0, 0, 0, ha + gap) or UD2(0, tw + gap, 0, 0)
      tables.CanvasSize = UD2(0, 0, 0, stack and (ha + gap + hb) or math.max(ha, hb))
      rewards.TextSize = compact and 12 or 14
      rewards.Size, rewards.Position = UD2(1, 0, 0, 21), UD2(0, 0, 1, -footer + 4)
      treeT.Size, treeT.Position = UD2(1, 0, 0, footer - 50), UD2(0, 0, 1, -footer + 26)
      nextT.Size, nextT.Position = UD2(1, 0, 0, 20), UD2(0, 0, 1, -20)
    end
    if lastResult == S then return end
    lastResult = S
    local won = S.winner == mine
    banT.Text = T(won and "wtm.win" or "wtm.lose")
    banT.TextColor3 = won and WHITE or BAD
    local why = T("result." .. (S.endReason or "complete"))
    local loser = T(won and "result.away" or "result.home")
    if S.endReason == "tickets" then why = T("result.lostTickets", loser)
    elseif S.endReason == "reserves" then why = T("result.noVehicles", loser) end
    banS.Text = (S.mission and (T("wtm.mi." .. S.mission) .. "     ") or "") .. why
    local m, w = S.me or {}, S.wt
    rewards.Text = T("wtm.rewards", m.s or 0, m.gain or 0, w.earned or 0, w.vk or 0, w.ak or 0)
    treeT.Text = G.treeResultText and G.treeResultText() or ""
    nextT.Text = T(S.returnToHangar and "result.queue" or "ui.nextRound", S.left or 0)
  end

  ---------------------------------------------------------------- 击杀信息（战雷左边那一栏）：「玩家A [豹 2A6] 击毁 玩家B [T-72B3]」
  --   服务器 WtMatch.lua 车被打掉时发 { op = "wtFeed", k 打的人, kt 他那队, kv 他开的车, v 车里的人, vt 那队, vv 那辆车, air 打下来的是飞机, why 殉爆 / 起火 / 超压 }；
  --   我方蓝、敌方红；最多 7 行，8 秒后淡掉；自己相关的那行底色亮一点
  --   12-04（照战雷的坦克界面，用户「弄ui」）：开坦克时这一栏在右下角小地图的正上方、字靠右、新的在最下面（贴着小地图）往上顶，
  --   不垫底色（字自带描边）。别的时候（飞机、没上车）照旧在左边
  local FEED_N = 7
  local feedBox = frame(gui, UD2(0, 460, 0, FEED_N * 22), UD2(0, 16, 0.36, 0), INK, 1)
  feedBox.Name = "WtKillFeed"
  local feedRows, feedList = {}, {}
  local feedRight = false
  local function feedSlot(i)   -- 第 i 行（1 最新）摆在哪
    if feedRight then return UD2(0, 0, 0, (FEED_N - i) * 22) end
    return UD2(0, 0, 0, (i - 1) * 22)
  end
  local function feedLayout()
    local mb = G.wtMiniBox
    local right = mb ~= nil
    local key = right and (mb.w .. "|" .. mb.m) or "L"
    if feedBox:GetAttribute("Lay") == key then return end
    feedBox:SetAttribute("Lay", key)
    feedRight = right
    if right then
      feedBox.AnchorPoint, feedBox.Position = V2(1, 1), UD2(1, -mb.m, 1, -(mb.m + mb.w + 6))
    else
      feedBox.AnchorPoint, feedBox.Position = V2(0, 0), UD2(0, 16, 0.36, 0)
    end
    for i, R in ipairs(feedRows) do
      R.f.Position = feedSlot(i)
      R.l.TextXAlignment = right and Enum.TextXAlignment.Right or LEFT
      R.l.TextStrokeTransparency = right and 0.45 or 1
      R.bt = nil   -- 底色下一帧按新的摆法重算
    end
  end
  for i = 1, FEED_N do
    local r = frame(feedBox, UD2(1, 0, 0, 20), UD2(0, 0, 0, (i - 1) * 22), INK, 0.6)
    local l = label(r, "", UD2(1, -12, 1, 0), UD2(0, 6, 0, 0), 13, WHITE, BOLD, nil, LEFT)
    l.RichText = true
    r.Visible = false
    feedRows[i] = { f = r, l = l }
  end
  local BLUE, RED = TH.C.FRIEND, TH.C.FOE   -- 自己这边绿、对面红（统一外观，不用蓝）
  local function vehName(id, tk)   -- tk：科技树的键（科技树出的车写科技树里的名字）
    if tk then
      local nm = T("tree." .. tk)
      if nm ~= "tree." .. tk then return nm end
    end
    return id and (string.match(T("veh." .. id), "^(%S+)") or T("veh." .. id)) or nil
  end
  local function feedLine(m)
    local side = me:GetAttribute("Side")
    local function who(name, team, veh, tk)
      local col = (team == side) and BLUE or RED
      local v = vehName(veh, tk)
      -- 没有玩家名的（电脑车）：照战雷只写车名（原来写一个「AI」：12-06 用户「现在的文字和ui ai感强」）
      if not name or name == "AI" then return string.format('<font color="%s">%s</font>', hex(col), v or "?") end
      return string.format('<font color="%s">%s</font>%s', hex(col), name, v and string.format(' <font color="#C8CDD0">[%s]</font>', v) or "")
    end
    local verb = T(m.air and "wtm.shotDown" or ((m.why == "ammo") and "wtm.ammoRack" or ((m.why == "fire") and "wtm.burned"
      or ((m.why == "ovp") and "wtm.ovp" or "wtm.destroyed"))))   -- ovp：超压打死的（12-01，服务器 Wt.lua after）
    if not m.k then return who(m.v, m.vt, m.vv, m.vk) .. "  " .. verb end
    return who(m.k, m.kt, m.kv, m.kk) .. "  " .. verb .. "  " .. who(m.v, m.vt, m.vv, m.vk)
  end
  -- 每帧只写变了的（11-27 M3 丝滑：原来每帧每行重设字、透明度——字一样也重排一遍）
  local function redrawFeed()
    local t = os.clock()
    for i = #feedList, 1, -1 do if t - feedList[i].t > 9 then table.remove(feedList, i) end end
    for i, R in ipairs(feedRows) do
      local e = feedList[i]
      local vis = e ~= nil
      if R.vis ~= vis then R.vis = vis R.f.Visible = vis end
      if e then
        if R.txt ~= e.txt then R.txt = e.txt R.l.Text = e.txt end
        local a = math.clamp((t - e.t - 7.5) / 1.5, 0, 1)
        if R.a ~= a then R.a = a R.l.TextTransparency = a end
        local bt = (e.mine and 0.35 or 0.6) + a * 0.4
        if feedRight then bt = 1 end   -- 小地图上方那种：不垫底色（字自带描边，同战雷的战斗日志）
        if R.bt ~= bt then R.bt = bt R.f.BackgroundTransparency = bt end
      end
    end
  end
  -- 新的一条（11-27「把各种动画效果做出丝滑感」）：原来一下子冒出来、下面几行一下子跳一格——
  --   现在旧的几行往下滑一格、新的那行从左上滑进第一行（Theme.T.ui 0.22 秒、Quart Out，docs/style.md「动效」）。
  --   第 i 行现在显示的是原来第 i - 1 行的那条：从「那一行现在在哪」接着滑——上一条还没滑完又来一条（打得热闹时）
  --   不会往回跳半格；都停稳了的时候就是往上一格，跟原来一样
  local TweenService = game:GetService("TweenService")
  local SLIDE = TweenInfo.new((TH.T and TH.T.ui) or 0.22, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
  local feedNow, feedStart = {}, {}
  local function slideFeed()
    if G.reducedMotion and G.reducedMotion() then return end
    for i, R in ipairs(feedRows) do feedNow[i] = R.f.Position end
    for i, R in ipairs(feedRows) do
      feedStart[i] = (i == 1) and (feedRight and UD2(0, 18, 0, FEED_N * 22) or UD2(0, -18, 0, -22)) or feedNow[i - 1]
      R.f.Position = feedStart[i]
      TweenService:Create(R.f, SLIDE, { Position = feedSlot(i) }):Play()
    end
  end
  G.wtFeedSlide = function() return feedStart, feedRows, UD2 end   -- 测试用：上一次各行从哪开始滑、各行（UD2：测试拿来摆位置）
  -- 火炮支援的落点：地上一圈红（本队看得见；敌人只看得见炮弹落下来）
  local artyMarks = {}
  local function artyMark(e)
    if typeof(e.p) ~= "Vector3" or e.team ~= me:GetAttribute("Side") then return end
    local p = Instance.new("Part")
    p.Name = "WtArtyMark"
    p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
    p.Shape = Enum.PartType.Cylinder
    p.Size = Vector3.new(0.3, (e.r or 70) * 2, (e.r or 70) * 2)
    p.CFrame = CFrame.new(e.p + Vector3.new(0, 0.4, 0)) * CFrame.Angles(0, 0, math.pi / 2)
    p.Material, p.Color, p.Transparency = Enum.Material.Neon, RGB(255, 70, 50), 0.82
    p.Parent = workspace
    table.insert(artyMarks, { p = p, till = os.clock() + (e.t or 10) })
  end
  G.R.Fx.OnClientEvent:Connect(function(list)
    if type(list) ~= "table" then return end
    for _, e in ipairs(list) do
      if type(e) == "table" and e.k == "artyMark" then G.try_(artyMark, e) end
    end
  end)
  -- 战场奖章：屏幕上方一条——左边一道琥珀细条 + 名字 + 加了多少分，几个一起来就排队
  --   （统一外观 docs/style.md：不再画金色圆章、星星、22 号金字；用户 11-25「四不像」）
  --   12-04 用户「目前游戏ui ai感卡通感很强」：深色牌子 + 左边一道色条是「信息卡片」的套路——改成屏幕上方正中两行字
  --   （名字 15 号白字、下面一行灰色小字写加了多少分），带描边，不垫底
  local award = frame(gui, UD2(0, 260, 0, 40), UD2(0.5, 0, 0, 150), TH.C.PANEL, 1, V2(0.5, 0))
  award.Name = "WtAward"
  award.Visible = false
  local awName = label(award, "", UD2(1, 0, 0, 20), UD2(0, 0, 0, 2), 15, WHITE, BOLD, nil, Enum.TextXAlignment.Center)
  local awPts = label(award, "", UD2(1, 0, 0, 16), UD2(0, 0, 0, 22), 12, MUTE, TH.F.mono, nil, Enum.TextXAlignment.Center)
  awName.TextStrokeTransparency, awPts.TextStrokeTransparency = 0.4, 0.5
  local awQueue, awUntil = {}, 0
  local function nextAward()
    local a = table.remove(awQueue, 1)
    if not a then award.Visible = false return end
    awName.Text = T("wta.aw." .. a.a)
    awPts.Text = T("wtm.awardPts", a.pts or 0)
    award.Visible = true
    awUntil = os.clock() + 2.6
    if G.sfx then pcall(G.sfx, "uiClick") end
  end
  G.R.Drive.OnClientEvent:Connect(function(m)
    if type(m) == "table" and m.op == "wtAward" then
      table.insert(awQueue, m)
      if not award.Visible then nextAward() end
    end
  end)
  G.frameConn("WtAward", function()
    if award.Visible then
      local t = os.clock()
      local k = math.clamp(1 - (awUntil - t) / 0.25, 0, 1)   -- 刚出来的 0.25 秒：从大缩到正常
      local pop = 1 - math.clamp((t - (awUntil - 2.6)) / 0.25, 0, 1)
      local _p = pop
      if t > awUntil then nextAward() end
      local _ = k
    end
  end)
  G.R.Drive.OnClientEvent:Connect(function(m)
    if type(m) ~= "table" or m.op ~= "wtFeed" then return end
    table.insert(feedList, 1, { txt = feedLine(m), t = os.clock(), mine = m.vid == me.UserId or m.k == me.DisplayName })
    while #feedList > FEED_N do table.remove(feedList) end
    feedLayout()
    redrawFeed()
    slideFeed()
  end)
  G.wtFeedRows = function() return feedList end   -- 测试用

  ---------------------------------------------------------------- 开战倒计时（用户 11-28 晚「点加入战斗就进入地图里面等着吧 等倒计时结束就开战」，同战雷）
  --   匹配到了直接坐进机库里选的那一辆、出现在自己基地（服务器 WtMatch.lua matchFound）；准备阶段车开不了、跑道上的飞机推不上油门
  --   （G.wtHold：Drive.lua、Fly.lua 看它），炮打不了（服务器 Armor.lua / Air.lua 只在开战以后开火）；屏幕正中大字倒计时，最后三秒变色
  local cdBox = frame(gui, UD2(0, 520, 0, 86), UD2(0.5, 0, 0.26, 0), INK, 1, V2(0.5, 0.5))
  cdBox.Name = "PrepCountdown"
  cdBox.Visible = false
  local cdTitle = label(cdBox, "", UD2(1, 0, 0, 22), UD2(0.5, 0, 0, 0), 18, MUTE, MED, V2(0.5, 0), Enum.TextXAlignment.Center)
  local cdNum = label(cdBox, "", UD2(1, 0, 0, 56), UD2(0.5, 0, 0, 24), 40, WHITE, TH.F.mono, V2(0.5, 0), Enum.TextXAlignment.Center)
  cdNum.TextStrokeTransparency, cdTitle.TextStrokeTransparency = 0.55, 0.7
  local function myTest()
    local st = G.drive or G.myVeh
    return st and st.em and st.em:GetAttribute("TestDrive") == true
  end
  -- 这一刻要不要锁住：准备阶段、这一局算自己的（S.inMatch）、坐在车里 / 飞机里、不是试驾
  function G.wtHold()
    local S = G.S
    if not S or S.phase ~= "prep" or not S.inMatch then return false end
    if not (G.drive or G.myVeh) or myTest() then return false end
    return true
  end
  local cdLast = nil
  local function stepCountdown(S)
    local on = S ~= nil and S.phase == "prep" and S.inMatch == true and (G.drive ~= nil or G.myVeh ~= nil) and not myTest()
      and not ((G.menuShown and G.menuShown()) or (G.boardShown and G.boardShown()) or (G.wtMapOpen and G.wtMapOpen()))
    cdBox.Visible = on
    if not on then cdLast = nil return end
    local n = math.max(0, math.ceil(S.left or 0))
    if n ~= cdLast then
      cdLast = n
      local small = workspace.CurrentCamera.ViewportSize.Y < 500
      cdBox.Position = UD2(0.5, 0, small and 0.40 or 0.26, 0)
      cdTitle.TextSize, cdNum.TextSize = small and 14 or 18, small and 20 or 40
      cdTitle.Text = S.mission and T("wtm.mi." .. S.mission) or T("wtm.prepTitle")
      cdNum.Text = T("wtm.prepIn", n)
      cdNum.TextColor3 = (n <= 3) and GOLD or WHITE
    end
  end

  ---------------------------------------------------------------- 每帧
  local chipTxt, chipY, chipW = nil, nil, nil
  G.frameConn("WtBattle", function()
    if feedBox.Visible == res.Visible then feedBox.Visible = not res.Visible end   -- 结算页开着：击杀记录收起（原来压在结算表上）
    if #feedList > 0 then feedLayout() G.try_(redrawFeed) end
    for i = #artyMarks, 1, -1 do
      local a = artyMarks[i]
      if os.clock() > a.till then a.p:Destroy() table.remove(artyMarks, i) end
    end
    local S = G.S
    local w = S and S.wt
    if S then G.try_(stepResults, S) G.try_(stepStrip, S) end
    G.try_(stepCountdown, S)
    -- 阵亡镜头里（DeathFx：跟着残骸、看凶手）整屏只留那一行字（用户 11-27「雷达什么图全部消失」）
    local covered = (G.menuShown and G.menuShown()) or (G.boardShown and G.boardShown()) or G.factionOpen or (G.deathFxOn and G.deathFxOn())
    local driving = G.drive ~= nil or G.myVeh ~= nil
    local show = w ~= nil and not covered and not driving and (S.phase == "battle" or S.phase == "prep") and S.picked ~= false
      and not (G.hangarGui and G.hangarGui.Visible)   -- 机库顶上自己写了 SP（TechUI.lua），这一块不再叠在 3D 车上
    chip.Visible = show
    local t = os.clock()
    if w then
      if lastSp and (w.sp or 0) > lastSp then   -- 攒了 SP：下面飘一下
        gainSum = ((t < gainUntil) and gainSum or 0) + (w.sp - lastSp)
        gainUntil = t + 1.8
      end
      lastSp = w.sp or 0
    else
      lastSp = nil
    end
    if show then
      local y = ((G.hudLayout and G.hudLayout.scoreBottom) or 64) + 8
      local free = w.free and S.phase == "battle"
      local txt = string.format('<font color="%s">%s</font>    %s%s', hex(GOLD), T("wtm.sp", w.sp or 0), T("wtm.lineup", #(w.order or {}), w.max or 5),
        free and ("    " .. T("wtm.firstFree")) or "")
      -- 字、位置、宽度没变就不重设（11-27：原来每帧重设一遍字，界面每帧重排）；字宽照旧每帧量（字体刚载好时宽度会变）
      if txt ~= chipTxt then chipTxt = txt chipT.Text = txt end
      if y ~= chipY then
        chipY = y
        chip.Position = UD2(0.5, 0, 0, y)
        gainT.Position = UD2(0.5, 0, 0, y + 30)
      end
      local okB, tw = pcall(function() return chipT.TextBounds.X end)   -- 测试用的模拟器里没有 TextBounds：按字数估
      if not okB then tw = (utf8.len((string.gsub(chipT.Text, "<[^>]+>", ""))) or 30) * 8 end
      local cw = math.clamp(tw + 24, 200, 460)
      if cw ~= chipW then chipW = cw chip.Size = UD2(0, cw, 0, 26) end
    end
    gainT.Visible = show and t < gainUntil
    if gainT.Visible then
      gainT.Text = T("wtm.gain", math.floor(gainSum + 0.5))
      gainT.TextTransparency = math.clamp((t - (gainUntil - 0.5)) / 0.5, 0, 1)
    end
  end)
end

return WtBattle

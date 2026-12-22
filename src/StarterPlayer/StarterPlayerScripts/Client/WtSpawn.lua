--!optimize 2
-- 全面大战场（客户端）——局内出击页（战雷的「重生界面」）
--   用户 11-28（给了战雷截图）：「被击毁重新召唤载具要有这个界面」——进局选第一辆、被打掉以后选下一辆都在这一页，不再回 3D 机库：
--   · 顶上一排出击阵容卡（车图、名字、战斗等级、乘员组号、这一局要多少 SP / 免费 / 备用 / 用完了 / 超出本局战斗等级）；
--     选中的那张上面一块琥珀色「加入战斗」（点它直接出）
--   · 左栏：选中那一辆的出击设置——飞机 / 直升机：挂载方案、燃油量（几成 · 能飞几分钟）；地面车：按机库里配的弹出击；下面「任务目标」
--   · 右边：大地图（同小地图那张，挂过来；网格 A～J / 1～10，同 M 键大地图 WtMap.lua）
--   · 底下一条：数据统计（战况表）· 观战模式 · 退出战斗；右边大按钮「加入战斗（重生次数：N）」，回车也是它
--   · 左上：模式 · 地图、阶段、剩余时间、我的 SP
--   什么时候出来：在局里（服务器推的 S.pick：这一局算他的、人还没出生）、阵亡镜头放完了、没开主菜单 / 设置 / 观战 / 战况表。
--   开着它的时候机库（TechUI.lua G.hangarSet）不出来；阵容、SP 规矩、能不能出全借机库那边（G.techLineup），出击发同一个 deployVeh
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local UIS = game:GetService("UserInputService")

local ObjectiveView = require(script.Parent:WaitForChild("ObjectiveView"))
local WtSpawn = {}

function WtSpawn.init(G)
  local TH = require(RS:WaitForChild("Theme"))
  local AD = require(RS:WaitForChild("AirDefs"))
  local me = Players.LocalPlayer
  local RGB, U2, V2 = Color3.fromRGB, UDim2, Vector2.new
  local function L(zh, en) return G.L(zh, en) end   -- 多语言（11-28）
  local function T(k, ...) return G.T and G.T(k, ...) or k end
  local mobile = UIS.TouchEnabled and not UIS.KeyboardEnabled
  local AMBER, TEXT, MUTE, FAINT, GOOD, BAD = TH.C.WARN, TH.C.TEXT, TH.C.MUTE, TH.C.FAINT, TH.C.GOOD, TH.C.BAD
  local function act(...)
    local args = table.pack(...)
    return pcall(function() G.R.Act:FireServer(table.unpack(args, 1, args.n)) end)
  end

  local gui = Instance.new("ScreenGui")
  gui.Name = "WtSpawn"
  gui.ResetOnSpawn = false
  gui.IgnoreGuiInset = true
  gui.DisplayOrder = 13   -- 机库（12）上面、观战（15）/ 设置（30）/ 阵亡效果（40）下面
  gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
  gui.Enabled = false
  gui.Parent = me:WaitForChild("PlayerGui")
  G.wtSpawnGui = gui   -- 测试用

  local function frame(parent, size, pos, col, tr, name)
    local f = Instance.new("Frame")
    f.Size, f.Position = size, pos or U2.new()
    f.BackgroundColor3, f.BackgroundTransparency, f.BorderSizePixel = col or TH.C.PANEL, tr or 0, 0
    if name then f.Name = name end
    f.Parent = parent
    return f
  end
  local function text(parent, s, size, pos, ts, col, font, xa, name)
    local t = Instance.new("TextLabel")
    t.BackgroundTransparency = 1
    t.Text, t.Size, t.Position = s or "", size, pos or U2.new()
    t.TextSize, t.TextColor3, t.Font = ts or TH.S.body, col or TEXT, font or TH.F.body
    t.TextXAlignment = xa or Enum.TextXAlignment.Left
    t.TextStrokeTransparency = 0.7
    if name then t.Name = name end
    t.Parent = parent
    return t
  end
  local function btn(parent, s, size, pos, name, primary)
    local b = Instance.new("TextButton")
    b.AutoButtonColor = false
    b.Text = s
    b.Size, b.Position = size, pos or U2.new()
    b.Font = primary and TH.F.bold or TH.F.body
    b.TextSize = primary and TH.S.sub or TH.S.small
    b.TextColor3 = primary and RGB(24, 18, 8) or TEXT
    b.BackgroundColor3 = primary and AMBER or TH.C.RAISE
    b.BackgroundTransparency = primary and 0 or 0.15
    b.BorderSizePixel = 0
    if name then b.Name = name end
    b.Parent = parent
    TH.corner(b, 2)
    -- 12-04（去卡通感，同机库的「加入战斗」）：主按钮渐变收窄（原来亮黄到橙）；别的按钮平涂、不描边
    if primary then TH.grad(b, RGB(226, 168, 62), RGB(196, 134, 38)) end
    b.MouseEnter:Connect(function() if not primary then b.BackgroundColor3 = RGB(48, 54, 60) end end)
    b.MouseLeave:Connect(function() if not primary then b.BackgroundColor3 = TH.C.RAISE end end)
    return b
  end

  -- 手机横屏用短画布，留足底部按钮高度。窄屏按实际视口缩放，不能把出击按钮裁到画面外。
  local width, height = mobile and 940 or 1280, mobile and 464 or 720
  local root = frame(gui, U2.fromOffset(width, height), U2.fromScale(0.5, 0.5), TH.C.BG, 1, "Root")
  root.AnchorPoint = V2(0.5, 0.5)
  local scale = Instance.new("UIScale")
  scale.Parent = root
  local dim = frame(gui, U2.fromScale(1, 1), nil, RGB(9, 12, 15), 0, "Dim")   -- 遮住上一页残留的提示
  dim.ZIndex = 0
  root.ZIndex = 1
  local function layout()
    local vs = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or V2(1280, 720)
    if vs.X > 0 and vs.Y > 0 then scale.Scale = math.min(vs.X / width, vs.Y / height) end
  end

  ---------------------------------------------------------------- 左上：这一局
  local info = text(root, "", U2.fromOffset(260, 18), U2.fromOffset(width / 2 - 320, 10), TH.S.body, TEXT, TH.F.bold, nil, "Info")
  local info2 = text(root, "", U2.fromOffset(320, 18), U2.fromOffset(width / 2 - 56, 10), TH.S.body, TEXT, TH.F.body, Enum.TextXAlignment.Right, "Info2")
  local info3 = text(root, "", U2.fromOffset(128, 18), U2.new(1, -148, 0, 10), TH.S.body, MUTE, TH.F.body, Enum.TextXAlignment.Right, "Info3")

  ---------------------------------------------------------------- 顶上一排出击阵容卡
  local CW, CH, CG = 168, mobile and 76 or 92, 8
  local row = frame(root, U2.fromOffset(5 * CW + 4 * CG, CH), U2.fromOffset((width - 5 * CW - 4 * CG) / 2, mobile and 36 or 62), TH.C.BG, 1, "Lineup")
  local tab = btn(row, L("加入战斗", "Join battle"), U2.fromOffset(CW - 24, 22), U2.fromOffset(0, -24), "JoinTab", true)
  tab.TextSize = TH.S.small
  tab.ZIndex = 3
  local cards = {}

  ---------------------------------------------------------------- 左栏：这一辆的出击设置、任务目标
  local LX, LY, LW = mobile and 16 or 28, mobile and 134 or 186, mobile and 316 or 340
  local MS = height - LY - (mobile and 66 or 84)
  local side = frame(root, U2.fromOffset(LW, MS), U2.fromOffset(LX, LY), TH.C.PANEL, 0.1, "Side")
  TH.corner(side, 2)
  TH.stroke(side)
  local selName = text(side, "", U2.new(1, -24, 0, 26), U2.fromOffset(12, 8), TH.S.title, TEXT, TH.F.title, nil, "SelName")
  selName.TextTruncate = Enum.TextTruncate.AtEnd
  local selSub = text(side, "", U2.new(1, -24, 0, 18), U2.fromOffset(12, 36), TH.S.small, MUTE, TH.F.body, nil, "SelSub")
  local opts = frame(side, U2.new(1, -24, 1, -114), U2.fromOffset(12, 64), TH.C.BG, 1, "Options")
  local status = text(side, "", U2.new(1, -24, 0, 38), U2.new(0, 12, 1, -46), TH.S.body, MUTE, TH.F.bold, nil, "SpawnStatus")
  status.TextWrapped = true

  ---------------------------------------------------------------- 右边：大地图
  local MX, MY = LX + LW + (mobile and 32 or 48), LY
  local mapBox = frame(root, U2.fromOffset(MS, MS), U2.fromOffset(MX, MY), RGB(0, 0, 0), 0.2, "MapBox")
  TH.stroke(mapBox)
  local holder = frame(mapBox, U2.fromScale(1, 1), nil, RGB(0, 0, 0), 1, "Holder")
  holder.ClipsDescendants = true
  local grid = frame(mapBox, U2.fromScale(1, 1), nil, RGB(0, 0, 0), 1, "Grid")
  grid.ZIndex = 20
  local ROWS = { "A", "B", "C", "D", "E", "F", "G", "H", "I", "J" }
  for i = 1, 9 do
    frame(grid, U2.new(0, 1, 1, 0), U2.fromScale(i / 10, 0), RGB(255, 255, 255), 0.82).ZIndex = 20
    frame(grid, U2.new(1, 0, 0, 1), U2.fromScale(0, i / 10), RGB(255, 255, 255), 0.82).ZIndex = 20
  end
  for i = 1, 10 do   -- 行 A～J 在左边、列 1～10 在上边（战雷）
    text(mapBox, ROWS[i], U2.new(0, 20, 0.1, 0), U2.new(0, -22, (i - 1) / 10, 0), TH.S.small, MUTE, TH.F.bold, Enum.TextXAlignment.Center)
    text(mapBox, tostring(i), U2.new(0.1, 0, 0, 16), U2.new((i - 1) / 10, 0, 0, -18), TH.S.small, MUTE, TH.F.bold, Enum.TextXAlignment.Center)
  end

  ---------------------------------------------------------------- 底下一条
  local bar = frame(root, U2.fromOffset(width - 2 * LX, 48), U2.fromOffset(LX, height - 56), TH.C.BG, 1, "Bar")
  local bStats = btn(bar, "", U2.fromOffset(124, 48), U2.fromOffset(0, 0), "Stats")
  local bSpec = btn(bar, "", U2.fromOffset(124, 48), U2.fromOffset(132, 0), "Spectate")
  local bLeave = btn(bar, "", U2.fromOffset(124, 48), U2.fromOffset(264, 0), "SpawnLeave")
  local go = btn(bar, "", U2.fromOffset(330, 48), U2.new(1, -330, 0, 0), "SpawnGo", true)
  local goSub = text(go, "", U2.new(1, -16, 0, 12), U2.new(0, 8, 1, -13), TH.S.tiny, RGB(60, 42, 14), TH.F.bold, Enum.TextXAlignment.Center, "GoSub")
  go.TextYAlignment = Enum.TextYAlignment.Top
  local goPad = Instance.new("UIPadding")
  goPad.PaddingTop = UDim.new(0, 6)
  goSub.TextTruncate = Enum.TextTruncate.AtEnd
  goPad.Parent = go
  local hint = text(root, L("[回车] 加入战斗    [Tab] 战况", "[Enter] Join    [Tab] Scores"), U2.fromOffset(300, 14), U2.new(1, -328, 1, -76), TH.S.tiny, FAINT, TH.F.body, Enum.TextXAlignment.Right, "Hint")
  if mobile then hint.Visible = false end

  ---------------------------------------------------------------- 状态
  local on = false
  local lastClick = { key = nil, t = -9 }   -- 双击一张卡直接出（同战雷；单击会重画卡片，所以不记在卡上）
  local sel = nil        -- 选中的那一位：{ key, it, can, sp, ... }（G.techLineup 的一项）
  local spawnZone = nil  -- 从哪个出生区出（赤桥雪谷 12-19：每边北、南两处车场；1 北 2 南，没选过让服务器挑）
  local lineSig = nil    -- 上次画卡片时的阵容、战况
  G.wtSpawnOn = function() return on end
  G.wtSpawnZone = function() return spawnZone end   -- 测试用

  local function lineup()
    if not G.techLineup then return {}, 1 end
    local ok, list, si = pcall(G.techLineup)
    if not ok then return {}, 1 end
    return list or {}, si or 1
  end
  local function spawnsLeft(key)
    local w = G.S and G.S.wt
    if not w then return nil end
    local n = (w.ln and w.ln[key]) or 0
    return math.max(0, 1 + (w.backup or 1) - n)
  end

  -- 一个选项行：标题 + 一排小按钮（点一个就是它；当前的那个亮）
  local function optRow(y, title, choices, cur, onPick, name)
    text(opts, title, U2.new(1, 0, 0, 16), U2.fromOffset(0, y), TH.S.tiny, MUTE, TH.F.bold)
    local n = #choices
    local w = math.floor((LW - 24 - (n - 1) * 4) / math.max(n, 1))
    for i, c in ipairs(choices) do
      local b = btn(opts, c.label, U2.fromOffset(w, 28), U2.fromOffset((i - 1) * (w + 4), y + 18), (name or "Opt") .. "_" .. tostring(c.v))
      b.TextSize = TH.S.tiny
      b.TextWrapped = true
      local isCur = c.v == cur
      if isCur then
        b.BackgroundColor3, b.BackgroundTransparency = RGB(70, 58, 30), 0
        local st = b:FindFirstChildOfClass("UIStroke")
        if st then st.Color, st.Transparency = AMBER, 0.2 end
      end
      b.MouseButton1Click:Connect(function() if not isCur then onPick(c.v) end end)
    end
    return y + 52
  end

  local function fillOptions()
    for _, c in ipairs(opts:GetChildren()) do c:Destroy() end
    local it = sel and sel.it
    if not it then
      selName.Text = L("出击阵容是空的", "Lineup is empty")
      selSub.Text = ""
      return
    end
    selName.Text = sel.name or it.key
    local kind = (it.branch == "air") and L("战机", "Aircraft") or (it.branch == "heli") and L("直升机", "Helicopter") or L("地面车", "Ground vehicle")
    selSub.Text = kind .. "    BR " .. (sel.br or "?") .. ((G.treeNuke and G.treeNuke(it)) and ("    ☢ " .. T("nuke.badge")) or "")
    local a = (it.branch ~= "ground") and AD.get(it.play, it.key) or nil
    local y = 0
    if a and G.treeAirLoad and G.treeSaveLoad then
      local _, p, f = G.treeAirLoad(it)
      -- 挂载方案（这一型的预设；整备里改过的写「自定」）
      local ch = {}
      for _, pr in ipairs(a.presets or {}) do
        local nmp = T("preset." .. pr.key)
        if nmp == "preset." .. pr.key then nmp = pr.key end
        if AD.loadNuke and AD.loadNuke(AD.presetLoad(a, pr.key)) then nmp = "☢ " .. nmp end   -- 挂核弹的方案
        local fav = G.treeFav and G.treeFav(it.key, pr.key)
        table.insert(ch, { v = pr.key, label = (fav and "★ " or "") .. nmp, fav = fav })
      end
      -- 收藏标记（12-01，挂载表的「添加收藏标记」，同战雷）：收藏的方案排前面（下面只列得下四个）
      local ord = {}
      for i, c in ipairs(ch) do ord[c] = i end
      table.sort(ch, function(x, y)
        if (x.fav and true or false) ~= (y.fav and true or false) then return x.fav == true end
        return ord[x] < ord[y]
      end)
      if #ch > 4 then   -- 太多放不下一排：只列前四个（其余在机库整备里换）
        local keep = {}
        for i = 1, 4 do keep[i] = ch[i] end
        local hasCur = false
        for _, c in ipairs(keep) do if c.v == p then hasCur = true end end
        if not hasCur and p then
          for _, c in ipairs(ch) do if c.v == p then keep[4] = c end end
        end
        ch = keep
      end
      if #ch > 0 then
        y = optRow(y, L("挂载", "Loadout"), ch, p, function(v)
          local _, _, f0 = G.treeAirLoad(it)
          G.treeSaveLoad(it.key, AD.presetLoad(a, v), v, f0, true)
          lineSig = nil   -- 卡片重画（换成 / 换掉挂核弹的方案：卡片上的 ☢ 跟着变）
        end, "Preset")
      end
      -- 燃油量（几成 · 能飞几分钟，同战雷「62%（25 分）」）
      local fc = {}
      for _, fv in ipairs(AD.FUEL_OPTS or { 0.25, 0.5, 0.75, 1 }) do
        local mins = AD.fuelMin and AD.fuelMin(a, fv) or nil
        table.insert(fc, { v = fv, label = string.format("%d%%", math.floor(fv * 100 + 0.5)) .. (mins and ("  " .. mins .. L(" 分", " min")) or "") })
      end
      local fNow = AD.cleanFuel(f)
      local best, bd = nil, math.huge
      for _, c in ipairs(fc) do if math.abs(c.v - fNow) < bd then best, bd = c.v, math.abs(c.v - fNow) end end
      y = optRow(y, L("燃油量", "Fuel"), fc, best, function(v)
        local l2, p2 = G.treeAirLoad(it)
        G.treeSaveLoad(it.key, l2, p2, v, true)
        fillOptions()
      end, "Fuel")
      -- 挂载表（战雷的「挂载」窗口，LoadoutWin.lua；用户 11-28「飞机选挂载我还是没找到位置 你给我做成这样」）
      local lb = btn(opts, L("挂载方案…", "Loadout presets…"), U2.new(1, 0, 0, 28), U2.fromOffset(0, y + 2), "OpenLoadout")
      lb.TextSize = TH.S.small
      lb.MouseButton1Click:Connect(function() if G.openLoadout then G.openLoadout(it.key) end end)
      y += 36
    else
      text(opts, L("弹药：按机库里配的出击", "Ammo: as loaded in the hangar"), U2.new(1, 0, 0, 18), U2.fromOffset(0, y), TH.S.small, MUTE, TH.F.bold)
      y += 26
    end
    -- 出生区（赤桥雪谷 12-19：每边两处车场，北边的离 A 近、南边的离 C 近；固定翼在空中出生，不用选）：
    --   没选过时哪个也不亮——服务器挑（上次用的那处 / 有空车位的那处，Tech.lua padFor）
    local MP = G.Map
    local PD = MP and MP.PADS
    if PD and it.branch ~= "air" then
      local pts = MP.POINTS or {}
      local function near(i) return pts[i] and (" · " .. pts[i].id) or "" end
      optRow(y, L("出生区", "Spawn zone"), {
        { v = 1, label = L("北", "North") .. near(1) },
        { v = 2, label = L("南", "South") .. near(#pts) },
      }, spawnZone, function(v)
        spawnZone = v
        fillOptions()
      end, "SpawnZone")
    end
  end

  -- 战况独立于选车刷新。控件只建一次，换点、争夺和兵力变化不重建五张车卡。
  local ox = MX + MS + (mobile and 16 or 36)
  local overview = frame(root, U2.fromOffset(width - ox - LX, MS), U2.fromOffset(ox, LY), TH.C.PANEL, 0.1, "Overview")
  TH.corner(overview, 2)
  TH.stroke(overview)
  local scores = {}
  for i, color in ipairs({ GOOD, BAD }) do
    local box = frame(overview, U2.new(0.5, -18, 0, 52), U2.new((i - 1) * 0.5, i == 1 and 12 or 6, 0, 10), TH.C.BG, 1)
    local tag = text(box, "", U2.new(1, 0, 0, 16), nil, TH.S.small, MUTE, TH.F.bold)
    local value = text(box, "", U2.new(1, 0, 0, 24), U2.fromOffset(0, 16), TH.S.title, color, TH.F.mono, nil, "Tickets" .. i)
    local track = frame(box, U2.new(1, 0, 0, 4), U2.fromOffset(0, 46), TH.C.RAISE)
    scores[i] = { tag = tag, value = value, fill = frame(track, U2.fromScale(1, 1), nil, color) }
  end
  local headingY = mobile and 72 or 104
  local objT = text(overview, "", U2.new(1, -24, 0, 20), U2.fromOffset(12, headingY), TH.S.sub, TEXT, TH.F.bold, nil, "ObjTitle")
  local objective = text(overview, "", U2.new(1, -24, 0, 34), U2.fromOffset(12, headingY + 20), TH.S.small, MUTE, TH.F.body, nil, "Obj0")
  objective.TextWrapped = true
  local objList = frame(overview, U2.new(1, -24, 1, -headingY - 66), U2.fromOffset(12, headingY + 56), TH.C.BG, 1, "Objectives")
  local zones = {}
  local function zoneRow(i)
    local box = frame(objList, U2.fromScale(1, 1), nil, TH.C.BG, 1, "Zone" .. i)
    local id = text(box, "", U2.new(0.43, 0, 1, -6), nil, TH.S.body, TEXT, TH.F.bold, nil, "GridRef")
    local state = text(box, "", U2.new(0.57, 0, 1, -6), U2.fromScale(0.43, 0), TH.S.body, TEXT, TH.F.bold, Enum.TextXAlignment.Right, "Control")
    local track = frame(box, U2.new(1, 0, 0, 3), U2.new(0, 0, 1, -5), TH.C.RAISE)
    local fill = frame(track, U2.fromScale(0, 1), nil, GOOD, 0, "Progress")
    zones[i] = { box = box, id = id, state = state, fill = fill }
    return zones[i]
  end
  local function fillObjectives(S)
    local mine = S.team or me:GetAttribute("Side")
    local points = S.points or {}
    local assault = S.mode == "assault"
    local held, active = 0, {}
    for _, p in ipairs(points) do
      if p.owner == "def" then held += 1 end
      if p.act and not p.locked then table.insert(active, p.id) end
    end
    for i, score in ipairs(scores) do
      local allied = i == 1
      local atk = (mine == "atk") == allied
      local value = atk and S.tickets or S.ticketsDef
      local limit = S.ticketsMax
      if assault and not atk then
        score.tag.Text = allied and L("我方据点", "Our zones") or L("敌方据点", "Enemy zones")
        value, limit = held, #points
      else
        score.tag.Text = allied and L("我方兵力", "Our tickets") or L("敌方兵力", "Enemy tickets")
      end
      score.value.Text = tostring(value or "–")
      score.fill.Size = U2.fromScale(math.clamp((value or 0) / math.max(1, limit or 1), 0, 1), 1)
    end
    objT.Text = S.mission and T("wtm.mi." .. S.mission) or L("任务目标", "Mission objective")
    if assault then
      objective.Text = (mine == "def" and L("守住", "Defend") or L("占领", "Capture")) .. " " .. table.concat(active, " / ")
    elseif #points == 1 then
      objective.Text = L("控制据点", "Hold zone") .. " " .. points[1].id
    else
      objective.Text = L("占领多数据点，消耗对方兵力", "Hold more zones to drain enemy tickets.")
    end
    local h = math.min(mobile and 44 or 62, (MS - headingY - 66) / math.max(1, #points))
    for i, p in ipairs(points) do
      local z = zones[i] or zoneRow(i)
      z.box.Visible = true
      z.box.Position, z.box.Size = U2.fromOffset(0, (i - 1) * h), U2.new(1, 0, 0, h)
      local who, color, amount, barColor, ref = ObjectiveView.point(G, S, p)
      z.id.Text = tostring(p.id) .. "   " .. ref
      z.state.Text, z.state.TextColor3 = who, color
      z.fill.BackgroundColor3 = barColor
      z.fill.Size = U2.fromScale(amount, 1)
    end
    for i = #points + 1, #zones do zones[i].box.Visible = false end
  end

  local function fillTop()
    local S = G.S or {}
    local w = S.wt or {}
    local seconds = S.ot or S.left or 0
    local left = string.format("%d:%02d", seconds // 60, seconds % 60)
    local mid = S.map or (G.Map and G.Map.id) or ""
    local mapN = T("map." .. mid .. ".name")
    if mapN == "map." .. mid .. ".name" then mapN = mid end
    info.Text = L("历史", "Realistic") .. ((mapN ~= "") and ("    " .. mapN) or "")
    local phase = S.ot and T("hud.ot") or (S.phase == "prep" and L("准备阶段", "Preparation") or L("剩余时间", "Time left"))
    info2.Text = phase .. "   " .. left
    info3.Text = "SP " .. tostring(w.sp or 0)
  end

  -- 服务器接受冷却期内的预约。所有输入共用一次请求，加载期间不再提交。
  local pendingUntil = 0
  local function loading()
    return G.preload ~= nil or (G.testLoadState and G.testLoadState.on)
  end
  local function blocked()
    local S = G.S
    return not on or not S or not S.pick or S.alive or S.phase == "end"
      or loading() or (G.loadoutOpen and G.loadoutOpen()) or (G.boardShown and G.boardShown())
      or (G.settingsShown and G.settingsShown()) or (G.menuShown and G.menuShown())
      or (G.wtSpectating and G.wtSpectating()) or os.clock() < pendingUntil
  end
  local function setGo()
    local key = sel and sel.key
    local left = key and spawnsLeft(key)
    local wait = (G.S and G.S.wait) or 0
    local pending = os.clock() < pendingUntil or loading()
    local can = sel ~= nil and sel.can == true
    local ready = can and not pending
    tab.Visible = ready and not mobile
    hint.Visible = ready and not mobile
    go.BackgroundTransparency = ready and 0 or 0.55
    go.TextColor3 = ready and TH.C.INK or TEXT
    goSub.TextColor3 = ready and TH.C.INK or TEXT
    goSub.Text = sel and ((sel.name or "") .. ((sel.sp and sel.sp ~= "") and ("  ·  " .. sel.sp) or "")) or ""
    if pending then
      go.Text = wait > 0 and T("tree.waitDeploy", wait) or L("正在部署…", "Deploying…")
      status.Text, status.TextColor3 = go.Text, AMBER
    elseif not can then
      go.Text = T("deploy.blocked")
      status.Text, status.TextColor3 = L("请选择其他载具，或进入观战模式", "Select another vehicle or spectate."), AMBER
    else
      go.Text = L("加入战斗", "Join battle") .. ((left ~= nil) and string.format(L("（还能出 %d 次）", "  (%d left)"), left) or "")
      status.Text = wait > 0 and T("ui.waitRespawn", wait) or T("deploy.ready")
      status.TextColor3 = wait > 0 and AMBER or GOOD
    end
  end

  local function deploy()
    if blocked() or not sel or not sel.can then return end
    pendingUntil = os.clock() + (G.S.wait or 0) + 3
    if not act("deployVeh", sel.key, spawnZone) then pendingUntil = 0 end
    lastClick.key = nil
    setGo()
  end

  local function buildCards(list, si)
    for _, c in ipairs(cards) do c:Destroy() end
    table.clear(cards)
    sel = list[si]
    if not sel or not sel.can then
      -- 优先选能出击的车。没有可用名额时保留卡片上的具体原因。
      for i = 1, 5 do
        if list[i] and list[i].can then sel = list[i] break end
      end
    end
    for i = 1, 5 do
      local c = list[i]
      local x = (i - 1) * (CW + CG)
      local card = Instance.new("TextButton")
      card.Name = c and ("Spawn_" .. c.key) or ("SpawnEmpty_" .. i)
      card.AutoButtonColor = false
      card.Text = ""
      card.Size, card.Position = U2.fromOffset(CW, CH), U2.fromOffset(x, 0)
      card.BackgroundColor3, card.BackgroundTransparency, card.BorderSizePixel = RGB(27, 31, 36), 0.08, 0
      card.Parent = row
      TH.corner(card, 2)
      table.insert(cards, card)
      local isSel = c ~= nil and sel ~= nil and c.key == sel.key
      if c and c.lock then card:SetAttribute("Locked", true) end   -- 禁选（还没出过地面车的飞机）
      -- 12-04：选中 = 1 像素琥珀细线 + 贴底 2 像素（同机库的车位卡；原来 2 像素发光描边）
      local cs = TH.stroke(card, false, isSel and AMBER or TH.C.LINE)
      cs.Transparency = isSel and 0.15 or 0.86
      if isSel then frame(card, U2.new(1, 0, 0, 2), U2.new(0, 0, 1, -2), AMBER, 0, "SelLine").ZIndex = 5 end
      if c then
        local dead = c.can ~= true
        local bay = frame(card, U2.fromScale(1, 1), nil, RGB(255, 255, 255), dead and 0.8 or 0.35, "Bay")
        bay.ZIndex = 0
        TH.corner(bay, 2)
        if TH.rankGrad then TH.rankGrad(bay, c.it.rank) end
        local img = Instance.new("ImageLabel")
        img.Name = "Pic"
        img.BackgroundTransparency = 1
        img.ScaleType = Enum.ScaleType.Fit
        img.Size, img.Position = U2.new(1, -16, 1, -38), U2.fromOffset(8, 16)
        img.ImageTransparency = dead and 0.6 or 0
        img.Parent = card
        if G.techPicOn then pcall(G.techPicOn, img, c.it) end
        local name = text(card, c.name or c.key, U2.new(1, -52, 0, 16), U2.fromOffset(6, 2), TH.S.small, dead and MUTE or TEXT, TH.F.bold, Enum.TextXAlignment.Left, "VehName")
        name.TextTruncate = Enum.TextTruncate.AtEnd
        local br = text(card, c.br or "", U2.fromOffset(40, 16), U2.new(1, -44, 0, 2), TH.S.small, c.over and BAD or MUTE, TH.F.mono, Enum.TextXAlignment.Right, "Br")
        br.TextStrokeTransparency = 0.5
        text(card, "#" .. i, U2.fromOffset(24, 14), U2.new(0, 6, 1, -16), TH.S.tiny, FAINT, TH.F.mono, nil, "Slot")
        if G.treeNuke and G.treeNuke(c.it) and G.nukeBadge then G.nukeBadge(card, U2.fromOffset(6, 20)) end   -- 挂着核弹（用户 11-28 夜「召唤界面有核弹标识」）
        text(card, c.sp or "", U2.new(1, -36, 0, 14), U2.new(0, 30, 1, -16), TH.S.tiny, c.spC or MUTE, TH.F.bold, Enum.TextXAlignment.Right, "Sp")
        local slotI = i
        card.MouseButton1Click:Connect(function()
          if blocked() or c.lock then return end
          if not c.can then
            if G.toast and c.sp then G.toast(c.sp, "bad") end
            return
          end
          local t = os.clock()
          if lastClick.key == c.key and t - lastClick.t < 0.35 then
            deploy()
            return
          end
          lastClick.key, lastClick.t = c.key, t
          if G.techSelectSlot then G.techSelectSlot(slotI) end
          sel = c   -- 回车和快速双击也要出刚点的那一辆，不能等下一次刷新。
          lineSig = nil
          setGo()
        end)
      else
        text(card, L("空位", "Empty"), U2.fromScale(1, 1), nil, TH.S.small, FAINT, TH.F.body, Enum.TextXAlignment.Center)
      end
      if isSel then tab.Position = U2.fromOffset(x + 12, -24) end
    end
    fillOptions()
    setGo()
  end
  go.MouseButton1Click:Connect(deploy)
  tab.MouseButton1Click:Connect(deploy)
  bStats.MouseButton1Click:Connect(function() if G.boardToggle then G.boardToggle(true) end end)
  bSpec.MouseButton1Click:Connect(function() if G.wtSpecStart then G.wtSpecStart() end end)
  bLeave.MouseButton1Click:Connect(function() act("matchLeave") end)

  ---------------------------------------------------------------- 开、关
  local function wantOn()
    local S = G.S
    if not S or S.pick ~= true or S.alive then return false end
    if not (G.hangarActive and G.hangarActive()) then return false end
    if G.deathFxOn and G.deathFxOn() then return false end
    if G.menuShown and G.menuShown() then return false end
    if G.settingsShown and G.settingsShown() then return false end
    if G.wtSpectating and G.wtSpectating() then return false end
    if G.boardShown and G.boardShown() then return false end
    if S.phase == "end" then return false end
    return true
  end
  local lastState, lastLang
  local function setOn(v)
    if v == on then return end
    on = v
    gui.Enabled = v
    lastClick.key = nil
    if v then
      layout()
      lineSig, lastState = nil, nil
      if G.mapMount then G.mapMount(holder, U2.fromScale(1, 1)) end
      -- 弹一下（0.97 → 1）：根上已经有一个按窗口大小缩放的 UIScale（上面 layout），G.uiPop 不能再挂第二个（原来每次都弹不起来、
      --   Studio 里报一条「上面有别的 UIScale」）——直接在这个 UIScale 上从 0.97 倍补间回来
      if not (G.reducedMotion and G.reducedMotion()) then
        local s1 = scale.Scale
        scale.Scale = s1 * 0.97
        game:GetService("TweenService"):Create(scale, TweenInfo.new(0.18, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Scale = s1 }):Play()
      end
    else
      local P = G.hudParts
      if G.mapMount and P and G.mapRoot.Parent == holder then G.mapMount(P.miniClip or P.miniBox, U2.fromScale(1, 1)) end
    end
    if G.refresh then pcall(G.refresh) end   -- 机库跟着收 / 出（TechUI G.hangarSet 看 G.wtSpawnOn）
  end
  G.wtSpawnSet = function(v) setOn(v == true) end   -- 测试用

  UIS.InputBegan:Connect(function(io, gp)
    if not on or gp or UIS:GetFocusedTextBox() then return end
    if io.KeyCode == Enum.KeyCode.Return or io.KeyCode == Enum.KeyCode.KeypadEnter then deploy() end
  end)
  -- 战况表从这一页点开的：Esc 关上回到这一页
  UIS.InputBegan:Connect(function(io, gp)
    if gp then return end
    if io.KeyCode == Enum.KeyCode.Escape and G.boardShown and G.boardShown() and G.S and G.S.pick and G.boardToggle then G.boardToggle(false) end
  end)

  local acc = 0
  local function step(dt)
    acc += dt
    if acc < 0.1 then return end
    acc = 0
    if not G.S or G.S.alive or not G.S.pick then pendingUntil = 0 end
    setOn(wantOn())
    if not on then return end
    -- 阵容、战况（服务器一秒推两次 G.S）、语言变了才重画卡片
    local S = G.S or {}
    if lastLang ~= G.lang then
      lastLang = G.lang
      lastState = nil
      bStats.Text = L("数据统计", "Statistics")
      bSpec.Text = L("观战模式", "Spectate")
      bLeave.Text = L("退出战斗", "Leave battle")
      tab.Text = L("加入战斗", "Join battle")
      hint.Text = L("[回车] 加入战斗    [Tab] 战况", "[Enter] Join    [Tab] Scores")
    end
    if S ~= lastState then
      lastState = S
      fillTop()
      fillObjectives(S)
    elseif lineSig then
      setGo()
      return
    end
    local list, si = lineup()
    local w = S.wt or {}
    local bits = { tostring(si), tostring(G.lang), tostring(w.sp), tostring(w.free), tostring(w.paid), tostring(S.phase) }
    for i = 1, 5 do
      local c = list[i]
      bits[#bits + 1] = c and (c.key .. ":" .. tostring(c.sp) .. ":" .. tostring(c.can)) or "-"
    end
    local sig = table.concat(bits, "|")
    if sig ~= lineSig then
      lineSig = sig
      buildCards(list, si)
    else
      setGo()
    end
  end
  if G.frameConn then G.frameConn("WtSpawn", step) else game:GetService("RunService").RenderStepped:Connect(step) end
  local cam = workspace.CurrentCamera
  if cam then cam:GetPropertyChangedSignal("ViewportSize"):Connect(function() if on then layout() end end) end
end

return WtSpawn

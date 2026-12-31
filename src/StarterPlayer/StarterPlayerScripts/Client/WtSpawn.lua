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
--   12-27 起外观照机库那一套（UiKit）：顶上一条、车卡同机库的卡、选项是一排页签，全页只有一个主按钮的颜色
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
  local K = G.Kit or require(RS:WaitForChild("UiKit"))
  local function btn(parent, s, size, pos, name, kind, onClick, o)
    o = o or {}
    return K.button(parent, { name = name, text = s or "", ts = o.ts or TH.S.small, kind = kind or "btn", align = "center", mark = false, size = size, pos = pos, z = o.z, hint = o.hint, hintW = o.hintW, onClick = onClick })
  end

  -- 手机横屏用短画布，留足底部按钮高度。窄屏按实际视口缩放，不能把出击按钮裁到画面外。
  local width, height = mobile and 940 or 1280, mobile and 464 or 720
  local root = frame(gui, U2.fromOffset(width, height), U2.fromScale(0.5, 0.5), TH.C.BG, 1, "Root")
  root.AnchorPoint = V2(0.5, 0.5)
  local scale = Instance.new("UIScale")
  scale.Parent = root
  local dim = frame(gui, U2.fromScale(1, 1), nil, RGB(9, 12, 15), 0, "Dim")   -- 遮住上一页残留的提示
  K.pageBack(dim)
  dim.ZIndex = 0
  root.ZIndex = 1
  local function layout()
    local vs = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or V2(1280, 720)
    if vs.X > 0 and vs.Y > 0 then scale.Scale = math.min(vs.X / width, vs.Y / height) end
  end

  ---------------------------------------------------------------- 顶上一条：地图、阶段和时间、我的重生点
  local BH = mobile and 28 or 44
  local topBar = frame(gui, U2.new(1, 0, 0, BH), nil, nil, 0, "TopBar")   -- 整屏宽（画布按窗口缩放，条自己跟着高度走）
  K.skin(topBar, "bar", { r = 0, edge = false })
  topBar.ZIndex = 0
  local head = frame(root, U2.fromOffset(width, BH), nil, TH.C.BG, 1, "Head")
  local M = mobile and 16 or 28
  local info = K.text(head, "", mobile and TH.S.body or TH.S.sub, TEXT, U2.fromOffset(300, BH), U2.fromOffset(M, 0))
  info.Name = "Info"
  local info2 = K.text(head, "", TH.S.small, MUTE, U2.fromOffset(160, BH), U2.new(0.5, -168, 0, 0), Enum.TextXAlignment.Right)
  info2.Name = "Info2"
  local clockT = K.text(head, "", mobile and TH.S.sub or TH.S.title, TEXT, U2.fromOffset(120, BH), U2.new(0.5, 4, 0, 0), nil, "num")
  clockT.Name = "Clock"
  local info3 = K.text(head, "", TH.S.body, TEXT, U2.fromOffset(200, BH), U2.new(1, -M - 200, 0, 0), Enum.TextXAlignment.Right, "num")
  info3.Name = "Info3"

  ---------------------------------------------------------------- 一排出击阵容卡（同机库的卡：灯、名字、车图、底下战斗等级和这一局的状态）
  local CW, CH, CG = mobile and 168 or 198, mobile and 76 or 98, mobile and 8 or 10
  local FOOT, HEADH = mobile and 16 or 20, mobile and 18 or 24
  local row = frame(root, U2.fromOffset(5 * CW + 4 * CG, CH), U2.fromOffset((width - 5 * CW - 4 * CG) / 2, mobile and 38 or 82), TH.C.BG, 1, "Lineup")
  local tab, tabP = btn(row, L("加入战斗", "Join battle"), U2.fromOffset(CW - 48, 22), U2.fromOffset(0, -25), "JoinTab", "go", nil, { z = 3 })
  local cards = {}

  ---------------------------------------------------------------- 左栏：这一辆的出击设置、任务目标
  local LX, LY, LW = M, mobile and 134 or 198, mobile and 316 or 340
  local MS = height - LY - (mobile and 66 or 76)
  local side = frame(root, U2.fromOffset(LW, MS), U2.fromOffset(LX, LY), nil, 0, "Side")
  K.skin(side, "panel")
  local selName = text(side, "", U2.new(1, -24, 0, 26), U2.fromOffset(12, 10), TH.S.title, TEXT, TH.F.title, nil, "SelName")
  selName.TextTruncate = Enum.TextTruncate.AtEnd
  local selSub = text(side, "", U2.new(1, -24, 0, 18), U2.fromOffset(12, 36), TH.S.small, MUTE, TH.F.body, nil, "SelSub")
  K.line(side, U2.new(1, -24, 0, 1), U2.fromOffset(12, 64), 0.86)
  local opts = frame(side, U2.new(1, -24, 1, -126), U2.fromOffset(12, 76), TH.C.BG, 1, "Options")
  local status = text(side, "", U2.new(1, -24, 0, 38), U2.new(0, 12, 1, -44), TH.S.small, MUTE, TH.F.body, nil, "SpawnStatus")
  status.TextWrapped = true
  status.Visible = not mobile   -- 手机上地方小：能不能出看出击键上的字

  ---------------------------------------------------------------- 右边：大地图
  local MX, MY = LX + LW + (mobile and 32 or 48), LY
  local mapBox = frame(root, U2.fromOffset(MS, MS), U2.fromOffset(MX, MY), nil, 0, "MapBox")
  K.skin(mapBox, "well", { r = 0 })
  local holder = frame(mapBox, U2.fromScale(1, 1), nil, RGB(0, 0, 0), 1, "Holder")
  holder.ClipsDescendants = true
  local grid = frame(mapBox, U2.fromScale(1, 1), nil, RGB(0, 0, 0), 1, "Grid")
  grid.ZIndex = 20
  local ROWS = { "A", "B", "C", "D", "E", "F", "G", "H", "I", "J" }
  for i = 1, 9 do
    frame(grid, U2.new(0, 1, 1, 0), U2.fromScale(i / 10, 0), RGB(0, 0, 0), 0.72).ZIndex = 20
    frame(grid, U2.new(1, 0, 0, 1), U2.fromScale(0, i / 10), RGB(0, 0, 0), 0.72).ZIndex = 20
  end
  for i = 1, 10 do   -- 行 A～J 在左边、列 1～10 在上边（战雷）
    text(mapBox, ROWS[i], U2.new(0, 20, 0.1, 0), U2.new(0, -22, (i - 1) / 10, 0), TH.S.tiny, FAINT, TH.F.num, Enum.TextXAlignment.Center)
    text(mapBox, tostring(i), U2.new(0.1, 0, 0, 16), U2.new((i - 1) / 10, 0, 0, -17), TH.S.tiny, FAINT, TH.F.num, Enum.TextXAlignment.Center)
  end

  ---------------------------------------------------------------- 底下一条
  local bar = frame(root, U2.fromOffset(width - 2 * LX, 48), U2.fromOffset(LX, height - 60), TH.C.BG, 1, "Bar")
  local bStats, pStats = btn(bar, "", U2.fromOffset(132, 40), U2.fromOffset(0, 4), "Stats", "btn", function() if G.boardToggle then G.boardToggle(true) end end)
  local bSpec, pSpec = btn(bar, "", U2.fromOffset(132, 40), U2.fromOffset(140, 4), "Spectate", "btn", function() if G.wtSpecStart then G.wtSpecStart() end end)
  local bLeave, pLeave = btn(bar, "", U2.fromOffset(132, 40), U2.fromOffset(280, 4), "SpawnLeave", "btn", function() act("matchLeave") end)
  local _, _, _ = bStats, bSpec, bLeave
  local go, pGo = btn(bar, "", U2.fromOffset(330, 48), U2.new(1, -330, 0, 0), "SpawnGo", "go", nil, { ts = mobile and TH.S.sub or 19 })
  pGo.label.Size = U2.new(1, 0, 0, 30)
  pGo.label.Position = U2.fromOffset(0, 2)
  local goSub = K.text(go, "", TH.S.tiny, RGB(244, 214, 190), U2.new(1, -16, 0, 14), U2.new(0, 8, 1, -17), Enum.TextXAlignment.Center, "num")
  goSub.Name = "GoSub"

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
    text(opts, title, U2.new(1, 0, 0, 16), U2.fromOffset(0, y), TH.S.tiny, MUTE, TH.F.body)
    local n = #choices
    local well = frame(opts, U2.new(1, 0, 0, 30), U2.fromOffset(0, y + 20), nil, 0, (name or "Opt") .. "Row")
    K.skin(well, "well", { hi = false })
    local w = (LW - 24 - 4) / math.max(n, 1)
    for i, c in ipairs(choices) do
      local isCur = c.v == cur
      local b, bp = btn(well, c.label, U2.fromOffset(math.floor(w) - 2, 24), U2.fromOffset(math.floor(3 + (i - 1) * w), 3), (name or "Opt") .. "_" .. tostring(c.v), "tab",
        function() if not isCur then onPick(c.v) end end, { ts = (n > 3) and TH.S.tiny or TH.S.small })
      bp.set(isCur)
      if isCur then frame(b, U2.new(1, -12, 0, 2), U2.new(0, 6, 1, -2), AMBER, 0, "CurLine").ZIndex = 3 end
    end
    return y + 62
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
    selSub.Text = kind .. "    " .. L("战斗等级 ", "BR ") .. (sel.br or "?") .. ((G.treeNuke and G.treeNuke(it)) and ("    ☢ " .. T("nuke.badge")) or "")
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
      btn(opts, L("挂载方案", "Loadout presets"), U2.new(1, 0, 0, 32), U2.fromOffset(0, y + 2), "OpenLoadout", "btn", function() if G.openLoadout then G.openLoadout(it.key) end end)
      y += 44
    end
    -- 出生区（赤桥雪谷 12-19：每边两处车场，北边的离 A 近、南边的离 C 近；固定翼在空中出生，不用选）：
    --   没选过时哪个也不亮——服务器挑（上次用的那处 / 有空车位的那处，Tech.lua padFor）
    local MP = G.Map
    local PD = MP and MP.PADS
    if PD and it.branch ~= "air" then
      local pts = MP.POINTS or {}
      local function near(i) return pts[i] and ("  " .. pts[i].id) or "" end
      optRow(y, L("出生区", "Spawn zone"), {
        { v = 1, label = L("北", "North") .. near(1) },
        { v = 2, label = L("南", "South") .. near(#pts) },
      }, spawnZone, function(v)
        spawnZone = v
        fillOptions()
      end, "SpawnZone")
      y += 62
    end
    -- 剩下的地方写这辆车的主要数据（同机库左边那张，VehSpec.lua）
    local okS, spec = pcall(function() return G.vehSpec and G.vehSpec(it) end)
    if okS and spec then
      local holder = frame(opts, U2.new(1, 0, 1, -y), U2.fromOffset(0, y), nil, 1, "Spec")
      K.specs(holder, LW - 24, spec, mobile and 17 or 22, mobile and 18 or 26, 14, nil, MS - 126 - y)
    end
  end

  -- 战况独立于选车刷新。控件只建一次，换点、争夺和兵力变化不重建五张车卡。
  local ox = MX + MS + (mobile and 16 or 36)
  local overview = frame(root, U2.fromOffset(width - ox - LX, MS), U2.fromOffset(ox, LY), nil, 0, "Overview")
  K.skin(overview, "panel")
  local scores = {}
  for i, color in ipairs({ GOOD, BAD }) do
    local box = frame(overview, U2.new(0.5, -18, 0, 52), U2.new((i - 1) * 0.5, i == 1 and 12 or 6, 0, 10), TH.C.BG, 1)
    local tag = text(box, "", U2.new(1, 0, 0, 16), nil, TH.S.tiny, MUTE, TH.F.body)
    local value = text(box, "", U2.new(1, 0, 0, 24), U2.fromOffset(0, 16), TH.S.title, color, TH.F.num, nil, "Tickets" .. i)
    local track = frame(box, U2.new(1, 0, 0, 2), U2.fromOffset(0, 46), RGB(12, 13, 11), 0.2)
    scores[i] = { tag = tag, value = value, fill = frame(track, U2.fromScale(1, 1), nil, color) }
  end
  local headingY = mobile and 72 or 88
  local objT = text(overview, "", U2.new(1, -24, 0, 20), U2.fromOffset(12, headingY), TH.S.body, TEXT, TH.F.bold, nil, "ObjTitle")
  local objective = text(overview, "", U2.new(1, -24, 0, 34), U2.fromOffset(12, headingY + 20), TH.S.small, MUTE, TH.F.body, nil, "Obj0")
  objective.TextWrapped = true
  local objList = frame(overview, U2.new(1, -24, 1, -headingY - 66), U2.fromOffset(12, headingY + 56), TH.C.BG, 1, "Objectives")
  local zones = {}
  local function zoneRow(i)
    local box = frame(objList, U2.fromScale(1, 1), nil, TH.C.BG, 1, "Zone" .. i)
    local id = text(box, "", U2.new(0.43, 0, 1, -6), nil, TH.S.body, TEXT, TH.F.num, nil, "GridRef")
    local state = text(box, "", U2.new(0.57, 0, 1, -6), U2.fromScale(0.43, 0), TH.S.small, TEXT, TH.F.body, Enum.TextXAlignment.Right, "Control")
    local track = frame(box, U2.new(1, 0, 0, 2), U2.new(0, 0, 1, -4), RGB(12, 13, 11), 0.2)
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
    info.Text = (mapN ~= "") and mapN or L("历史", "Realistic")
    local phase = S.ot and T("hud.ot") or (S.phase == "prep" and L("准备阶段", "Preparation") or L("剩余时间", "Time left"))
    info2.Text, clockT.Text = phase, left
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
    pGo.off(not ready)
    pGo.labelCol = ready and TEXT or MUTE
    goSub.TextColor3 = ready and RGB(244, 214, 190) or FAINT
    local bits = {}
    if sel then
      bits[1] = sel.name or ""
      if sel.sp and sel.sp ~= "" then bits[#bits + 1] = sel.sp end
      if can and left ~= nil then bits[#bits + 1] = string.format(L("还能出 %d 次", "%d left"), left) end
    end
    goSub.Text = table.concat(bits, "    ")
    if pending then
      pGo.label.Text = wait > 0 and T("tree.waitDeploy", wait) or L("正在部署…", "Deploying…")
      status.Text, status.TextColor3 = pGo.label.Text, AMBER
    elseif not can then
      pGo.label.Text = T("deploy.blocked")
      status.Text, status.TextColor3 = L("请选择其他载具，或进入观战模式", "Select another vehicle or spectate."), AMBER
    else
      pGo.label.Text = L("加入战斗", "Join battle")
      status.Text = wait > 0 and T("ui.waitRespawn", wait) or T("deploy.ready")
      status.TextColor3 = wait > 0 and AMBER or MUTE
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
      card.Parent = row
      table.insert(cards, card)
      local isSel = c ~= nil and sel ~= nil and c.key == sel.key
      if c and c.lock then card:SetAttribute("Locked", true) end   -- 禁选（还没出过地面车的飞机）
      if c then
        local dead = c.can ~= true
        K.skin(card, "card", { t = dead and 0.3 or 0.02, line = isSel and AMBER or RGB(8, 9, 7), lineT = isSel and 0.25 or 0.3 })
        local clip = frame(card, U2.new(1, -4, 1, -HEADH - FOOT), U2.fromOffset(2, HEADH), nil, 1, "PicBox")
        clip.ClipsDescendants = true
        local img = Instance.new("ImageLabel")
        img.Name = "Pic"
        img.BackgroundTransparency, img.ScaleType = 1, Enum.ScaleType.Fit
        img.AnchorPoint, img.Position, img.Size = V2(0.5, 0.5), U2.fromScale(0.5, 0.48), U2.fromScale(1.16, 1.36)   -- 照片四周留了边：放大一点，边裁掉
        img.ImageColor3 = isSel and TEXT or MUTE
        img.ImageTransparency = dead and 0.6 or 0.1
        img.Parent = clip
        if G.techPicOn then pcall(G.techPicOn, img, c.it) end
        if img:GetAttribute("Photo") then
          img.ImageTransparency = dead and 0.6 or 0
          img.ImageColor3 = isSel and Color3.new(1, 1, 1) or RGB(206, 206, 206)
        end
        local lp = K.lamp(card, 6, 6, 3)
        lp.f.AnchorPoint, lp.f.Position = V2(0, 0.5), U2.fromOffset(9, HEADH / 2 + 1)
        lp.set(isSel and AMBER or nil)
        local name = text(card, c.name or c.key, U2.new(1, -30, 0, HEADH), U2.fromOffset(22, 1), mobile and TH.S.small or TH.S.body, dead and FAINT or TEXT, TH.F.body, Enum.TextXAlignment.Left, "VehName")
        name.TextTruncate, name.ZIndex = Enum.TextTruncate.AtEnd, 3
        local foot = frame(card, U2.new(1, 0, 0, FOOT), U2.new(0, 0, 1, -FOOT), RGB(8, 9, 10), 0.55, "Foot")
        foot.ZIndex = 2
        local br = text(card, c.br or "", U2.fromOffset(40, FOOT), U2.new(0, 9, 1, -FOOT), TH.S.small, c.over and BAD or (isSel and TEXT or MUTE), TH.F.num, nil, "Br")
        br.ZIndex = 3
        if G.treeNuke and G.treeNuke(c.it) and G.nukeBadge then G.nukeBadge(card, U2.fromOffset(6, HEADH + 1)) end   -- 挂着核弹（用户 11-28 夜「召唤界面有核弹标识」）
        text(card, c.sp or "", U2.new(1, -60, 0, FOOT), U2.new(0, 52, 1, -FOOT), TH.S.small, c.spC or MUTE, TH.F.num, Enum.TextXAlignment.Right, "Sp").ZIndex = 3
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
        K.skin(card, "well", { hi = false, t = 0.4, line = Color3.new(1, 1, 1), lineT = 0.92 })
        text(card, L("空位", "Empty"), U2.fromScale(1, 1), nil, TH.S.small, FAINT, TH.F.body, Enum.TextXAlignment.Center)
      end
      if isSel then tab.Position = U2.fromOffset(x + 24, -25) end
    end
    fillOptions()
    setGo()
  end
  go.MouseButton1Click:Connect(deploy)
  tab.MouseButton1Click:Connect(deploy)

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
      pStats.label.Text = L("战况", "Scores")
      pSpec.label.Text = L("观战", "Spectate")
      pLeave.label.Text = L("退出战斗", "Leave battle")
      tabP.label.Text = L("加入战斗", "Join battle")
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

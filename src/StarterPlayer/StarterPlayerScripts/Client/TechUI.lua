--!optimize 2
-- 全面大战场（客户端）——机库（出击阵容、出击）和研究（科技树）界面（用户 11-25：「从1960到现代的战机和坦克 科技树」「再去做一个中 德 美 日 俄系」
--   「不要让玩家拿枪之类的了 就跟战雷完全一样」；同一天给了截图：「一进入游戏的界面给我改成这样」「然后点研究就跳科技树」）
--   机库：没出击的时候（Config.Wt.noInfantry 开着）盖住原来的步兵部署页。背后是 3D 厂房（HangarStage.lua），出击阵容里选中的那一辆停在正中；
--     顶上一排（等级圈 + 经验条、主菜单 / 技能树 / 研究 / 观战四个括号角按钮、改装 / 弹药 / 帮助 / 资料卡四个方图标键、SP、金币）、左边一列国旗选系、
--     右边「乘员」框和选中这一辆的资料、底下五个槽位（出击阵容，点一张选中）、右下这一局的信息和「战斗」——出选中的那一辆（服务器 Tech.lua deployVeh）
--   研究（科技树）：盖在机库上的窗口——左边国旗、等级 I～VII 横排、每列按车种分行、同一行前后连线（前置）；没开的等级整列上锁；
--     格子的颜色：买下的深绿、研究完没买的灰绿、正在研究的琥珀（带进度）、能研究的灰、还没开的暗；点一格右边出详情：
--     年份、战斗等级、研究点、价钱，「研究」「购买」「放进出击阵容」「试驾」「资料卡」；暂借别的型号的写「暂用 某某」
--   存档在服务器（玩家属性 Tree，JSON）；动作发 Act：treeNat / treeResearch / treeBuy / treeLineup / deployVeh
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local Http = game:GetService("HttpService")
local UIS = game:GetService("UserInputService")

local TechUI = {}

function TechUI.init(G)
  local me = Players.LocalPlayer
  local TT = require(RS:WaitForChild("TechTree"))
  local Config = G.Config
  local VD = require(RS:WaitForChild("VehDefs"))
  local AD = require(RS:WaitForChild("AirDefs"))
  local FMok, FM = pcall(function() return require(RS:WaitForChild("FlightModel", 10)) end)   -- 飞行物理（每型的真实物理量，资料卡上列出来）
  if not FMok then FM = nil end
  local WM = require(RS:WaitForChild("WtMods"))   -- 每辆车的改装
  local WC = require(RS:WaitForChild("WtCrew"))   -- 乘员
  local WD = require(RS:WaitForChild("WtDamage"))   -- 装甲、穿深（资料卡）
  local BAL = require(RS:WaitForChild("Ballistics"))
  local VM = require(script.Parent:WaitForChild("VehModels"))   -- 装甲查看器里的车模
  local RunService = game:GetService("RunService")
  local zh = G.isZh()   -- 多语言（11-28）：中文（简 / 繁）
  local function L(a, b) return G.L(a, b) end   -- 多语言（11-28）：按现在的语言查
  local function nm(it) return G.L(it.name, it.en) end
  -- 型号的名字（Lang 的 veh.<型号>；没有就写型号）：暂用 / 同族模型那一行写借的是哪一型
  local function vname(id)
    local t = id and G.T and G.T("veh." .. id)
    return (t and t ~= "veh." .. id) and t or string.upper(tostring(id))
  end
  local RGB = Color3.fromRGB
  local TH = G.Theme   -- 统一外观（docs/style.md）
  local WHITE, DIM, FAINT = Color3.new(1, 1, 1), TH.C.MUTE, TH.C.FAINT
  local GOOD, GOLD, BAD = TH.C.GOOD, TH.C.WARN, TH.C.BAD
  local mobile = UIS.TouchEnabled and not UIS.KeyboardEnabled

  local tree = { res = {}, own = {}, rp = {}, cur = {}, lineup = {}, nat = "cn", free = {} }
  local function readTree()
    local s = me:GetAttribute("Tree")
    if type(s) ~= "string" then return end
    local ok, t = pcall(function() return Http:JSONDecode(s) end)
    if ok and type(t) == "table" then
      for _, f in ipairs({ "res", "own", "rp", "cur", "lineup", "free", "load", "ammo", "skin", "sets" }) do t[f] = (type(t[f]) == "table") and t[f] or {} end
      if not TT.NAT[t.nat] then t.nat = "cn" end
      tree = t
    end
  end
  readTree()
  G.treeState = function() return tree end   -- 测试用
  local function act(...)
    local args = table.pack(...)
    pcall(function() G.R.Act:FireServer(table.unpack(args, 1, args.n)) end)
  end
  local noInf = (Config.Wt or {}).noInfantry == true
  G.hangarActive = function() return noInf and not G.forceInfantry end

  -- 这一系现在的出击阵容（服务器没给就按白送的那几辆）
  local function lineupOf(nat)
    local L0 = tree.lineup[nat]
    if type(L0) == "table" and #L0 > 0 then return L0 end
    local out = {}
    for _, br in ipairs(TT.BRANCHES) do
      for _, it in ipairs(TT.list[nat][br]) do if it.free and #out < 5 then table.insert(out, it.key) end end
    end
    return out
  end
  -- 阵容里几个飞行单位 / 几辆地面车（最多两个飞行单位；至少留一辆地面车——服务器 Tech.lua treeLineup 同样拦）
  local function lineupCount(Lk)
    local na, ng = 0, 0
    for _, k in ipairs(Lk) do
      local x = TT.get(k)
      if x and (x.branch == "air" or x.branch == "heli") then na += 1 elseif x then ng += 1 end
    end
    return na, ng
  end
  -- 改出击阵容（12-18 用户「已经装了的载具没法卸下」）：先改自己这份马上显示，再发服务器；
  --   服务器没收（没有变化就不会发新的 Tree 属性）的话过一会儿照属性读回来
  local function setLineup(nat, Lk)
    tree.lineup[nat] = Lk
    act("treeLineup", nat, Lk)
    task.delay(2, function()
      readTree()
      if G.refreshLineup then G.refreshLineup() end
    end)
  end
  local function defOf(it) return VD.get(it.play) or AD.get(it.play) end
  -- 飞机 / 直升机存的挂载（服务器 Tech.lua treeLoad 收的：tree.load[键] = { p 照哪套预设改的, l 每个挂点, f 内油 }）：
  --   挂载表（同 AD.presetLoad）、预设键、内油；没存过按第一套预设、满内油（同服务器出击）。机库里摆的、资料卡写的、挂载编辑器打开时都按它
  local function airLoad(it)
    local a = it and AD.get(it.play, it.key)   -- 12-01：科技树那一版的挂点、预设（AirDefs.VER）
    if not a then return nil, nil, 1 end
    local v = tree.load and tree.load[it.key]
    if type(v) == "table" and type(v.l) == "table" then
      return AD.cleanLoad(a, v.l), (type(v.p) == "string") and v.p or nil, AD.cleanFuel(v.f)
    end
    local p = (type(v) == "table" and type(v.p) == "string") and v.p or nil
    return AD.presetLoad(a, p), p or (a.presets and a.presets[1] and a.presets[1].key), (type(v) == "table") and AD.cleanFuel(v.f) or 1
  end
  local function loadSig(load)
    local s = {}
    for i, w in ipairs(load or {}) do s[i] = w or "" end
    return table.concat(s, ",")
  end
  G.treeAirLoad = airLoad   -- 整备的挂载页（WsArms.lua）、测试用
  -- 这一架现在存的挂载里有没有核弹（用户 11-28 夜「然后挂载核弹的飞机要在召唤界面有核弹标识」）：机库、出击页的阵容卡挂 ☢
  G.treeNuke = function(it)
    if not it or (it.branch ~= "air" and it.branch ~= "heli") then return false end
    local l = airLoad(it)
    return AD.loadNuke(l)
  end
  -- 核弹标识：黑底黄字「☢ 挂核弹」（核辐射警示牌的配色），卡片左上角
  G.nukeBadge = function(parent, pos)
    local b = Instance.new("TextLabel")
    b.Name = "NukeBadge"
    b.Size = UDim2.fromOffset(62, 18)
    b.Position = pos or UDim2.fromOffset(4, 20)
    b.BackgroundColor3 = Color3.fromRGB(14, 12, 6)
    b.BackgroundTransparency = 0.1
    b.BorderSizePixel = 0
    b.Font = TH.F.bold
    b.TextSize = TH.S.tiny
    b.TextColor3 = Color3.fromRGB(255, 214, 40)
    b.Text = "☢ " .. ((G.T and G.T("nuke.badge")) or "Nuke")
    b.ZIndex = 5
    local st = Instance.new("UIStroke")
    st.Color, st.Thickness, st.Transparency = Color3.fromRGB(255, 214, 40), 1, 0.2
    st.Parent = b
    b.Parent = parent
    return b
  end
  -- 整备改了挂载（即时存，不设「保存」键）：先改自己这份（机库里摆的、资料卡马上按新的），再发服务器（Tech.lua treeLoad；quiet：不弹「挂载已保存」）
  --   没有预设传 false：中间夹着 nil 的参数表有空洞（同 Depot.lua）
  G.treeSaveLoad = function(key, l, p, f, quiet)
    tree.load = tree.load or {}
    tree.load[key] = { p = p or nil, l = table.clone(l), f = f }
    act("treeLoad", key, l, p or false, f, quiet == true)
  end
  -- 「我的方案」（整备左栏，每一架三个）：存 / 清（l = false）；存档 tree.sets[键]["1"～"3"] = { l, f }（Tech.lua treeLoadSet）
  G.treeSaveSet = function(key, slot, l, f)
    tree.sets = tree.sets or {}
    tree.sets[key] = tree.sets[key] or {}
    tree.sets[key][tostring(slot)] = l and { l = table.clone(l), f = f } or nil
    act("treeLoadSet", key, slot, l or false, f or 1)
  end
  -- 收藏标记（12-01，挂载表的「添加收藏标记」）：pk 预设键或 "c1"～"c3"；存档 tree.fav[键][pk] = true（Tech.lua treeLoadFav）
  G.treeFav = function(key, pk)
    local f = tree.fav and tree.fav[key]
    return (f and pk and f[pk] == true) and true or false
  end
  G.treeSaveFav = function(key, pk, on)
    tree.fav = tree.fav or {}
    local f = tree.fav[key] or {}
    f[pk] = on and true or nil
    tree.fav[key] = next(f) and f or nil
    act("treeLoadFav", key, pk, on == true)
  end

  ---------------------------------------------------------------- 小零件
  local gui = Instance.new("ScreenGui")
  gui.Name = "TechHangar"   -- 别叫 Hangar：改挂载的编辑器（Hangar.lua）已经用了这个名字
  gui.ResetOnSpawn = false
  gui.IgnoreGuiInset = true
  gui.DisplayOrder = 12
  gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling   -- 子零件叠在父零件上面、同级的按 ZIndex（默认的 Global 下，ZIndex 高的面板会盖住自己的内容）
  gui.Parent = me:WaitForChild("PlayerGui")
  local function frame(parent, size, pos, col, tr)
    local f = Instance.new("Frame")
    f.Size, f.Position = size, pos or UDim2.new()
    f.BackgroundColor3, f.BackgroundTransparency, f.BorderSizePixel = col or RGB(10, 12, 14), tr or 0, 0
    f.Parent = parent
    return f
  end
  local function text(parent, str, size, pos, ts, col, align)
    local t = Instance.new("TextLabel")
    t.BackgroundTransparency = 1
    t.Size, t.Position = size, pos or UDim2.new()
    t.Font = TH.F.body
    t.TextSize = ts or 14
    t.TextColor3 = col or WHITE
    t.TextXAlignment = align or Enum.TextXAlignment.Left
    t.TextTruncate = Enum.TextTruncate.AtEnd
    t.Text = str
    t.Parent = parent
    return t
  end
  local function button(parent, str, size, pos, primary)   -- 统一外观：主按钮白底黑字，其余灰底白字细边，2 像素圆角（docs/style.md）
    local b = Instance.new("TextButton")
    b.Size, b.Position = size, pos or UDim2.new()
    -- 12-04（去卡通感，同 Theme.button）：平涂深灰、白字、不描边；主按钮只是底色亮一档（原来白底黑字）
    b.BackgroundColor3 = primary and TH.C.SEL or TH.C.RAISE
    b.BackgroundTransparency = primary and 0 or 0.2
    b.BorderSizePixel = 0
    b.AutoButtonColor = true
    b.Font = primary and TH.F.bold or TH.F.body
    b.TextSize = TH.S.body
    b.TextColor3 = TH.C.TEXT
    b.Text = str
    b.Parent = parent
    TH.corner(b)
    local s = TH.stroke(b)
    s.Transparency = 1
    return b
  end
  local function clear(f) for _, c in ipairs(f:GetChildren()) do if not c:IsA("UIListLayout") then c:Destroy() end end end
  ---------------------------------------------------------------- 机库（D 11-25：用户看了 E 重排的那一版，又发了两张截图——「看最新提交 一进入游戏的界面给我改成这样」）
  --   背后是 3D 厂房（HangarStage.lua），出击阵容里选中的那一辆停在正中，按住空白处拖动转着看、滚轮缩放；界面压在上面，布局照截图：
  --   版面在 HangarUi.lua（12-27 起：钢板顶栏、左边选中这一辆的档案、右边能做的事、底下科技树把手 / 各国页签 / 车卡），这里管数据和规矩；
  --   颜色、字体照 docs/style.md 从 Theme 取，部件从 UiKit.lua（G.Kit）取；整套按 1280 × 720 画，窗口大了小了整体缩放（手机按 1000 × 500）
  local H = { modeBtns = {}, vw = 1280, vh = 720 }   -- 机库界面上要改字、要重排的那些零件；vw × vh 是缩放以后的画布
  local root = frame(gui, UDim2.fromScale(1, 1), nil, nil, 1)
  root.Name = "Root"
  do
    local sc = Instance.new("UIScale")
    sc.Parent = root
    local function fit()
      local c = workspace.CurrentCamera
      local vp = c and c.ViewportSize or Vector2.new(1280, 720)
      local s = math.clamp(math.min(vp.X / (mobile and 1000 or 1280), vp.Y / (mobile and 500 or 720)), 0.4, 2.2) * (G.uiScaleK or 1)   -- 设置里的界面比例
      sc.Scale = s
      root.Size = UDim2.fromScale(1 / s, 1 / s)
      H.vw, H.vh, H.scale = vp.X / s, vp.Y / s, s   -- scale：屏幕像素 ÷ 它 = Root 里的坐标（整备把 HangarStage.toScreen 的点换进来）
      -- 主页那一层自己再放大一点（12-27）：矮而宽的窗口（Studio 里常见的 1400 × 470）按 720 高算出来的字太小，主页按 580 高排
      local k = mobile and 1 or math.clamp(math.min(vp.X / 1280, vp.Y / 580) / math.max(math.min(vp.X / 1280, vp.Y / 720), 0.01), 1, 1.3)
      H.uiK, H.uiS, H.uvw, H.uvh = k, s * k, H.vw / k, H.vh / k
      if H.uiScale then
        H.uiScale.Scale = k
        H.ui.Size = UDim2.fromScale(1 / k, 1 / k)
      end
      if H.layout then H.layout() end
      if H.refit then H.refit() end
      -- 乘员、资料卡这些小窗口：整套缩小了（矮窗口）就把它们放大回接近真实字号，放得下为止
      for _, q in ipairs(H.dialogs or {}) do
        q[1].Scale = math.clamp(1 / math.max(s, 0.01), 1, math.max(1, math.min(1.45, H.vw / (q[2] + 40), H.vh / (q[3] + 20))))
      end
    end
    H.addDialog = function(card, w, h)
      local sc = Instance.new("UIScale")
      sc.Parent = card
      H.dialogs = H.dialogs or {}
      table.insert(H.dialogs, { sc, w, h })
      sc.Scale = math.clamp(1 / math.max(H.scale or 1, 0.01), 1, math.max(1, math.min(1.45, H.vw / (w + 40), H.vh / (h + 20))))
    end
    fit()
    G.uiRefit = G.uiRefit or {}
    table.insert(G.uiRefit, fit)
    local c = workspace.CurrentCamera
    if c then c:GetPropertyChangedSignal("ViewportSize"):Connect(fit) end
  end
  local hangar = frame(root, UDim2.fromScale(1, 1), nil, nil, 1)
  hangar.Name = "Hangar"
  hangar.Visible = false
  G.hangarGui = hangar   -- 测试用
  local M0 = mobile and 14 or 24
  local AMBER = TH.C.WARN
  local function fmtNum(n)
    local s = tostring(math.floor(n or 0))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    if out:sub(1, 1) == "," then out = out:sub(2) end
    return out
  end
  -- 国旗：真国旗用色块拼（中国五星红旗、德国黑红金、美国星条旗、日本日章旗、俄罗斯白蓝红）
  local function drawFlag(f, nat)
    f.ClipsDescendants = true
    local function bar(x, y, w, h, c) frame(f, UDim2.fromScale(w, h), UDim2.fromScale(x, y), c, 0) end
    if nat == "cn" then
      bar(0, 0, 1, 1, RGB(222, 41, 16))
      local function star(x, y, s, rot)
        local t = text(f, "★", UDim2.fromScale(s, s * 1.5), UDim2.fromScale(x, y), 10, RGB(255, 222, 0), Enum.TextXAlignment.Center)
        t.TextScaled = true
        t.TextTruncate = Enum.TextTruncate.None
        t.AnchorPoint = Vector2.new(0.5, 0.5)
        t.Rotation = rot or 0
      end
      star(0.17, 0.28, 0.24)
      star(0.34, 0.1, 0.08, 20)
      star(0.41, 0.21, 0.08, 45)
      star(0.41, 0.35, 0.08, 0)
      star(0.34, 0.45, 0.08, 20)
    elseif nat == "de" then
      bar(0, 0, 1, 1 / 3, RGB(0, 0, 0))
      bar(0, 1 / 3, 1, 1 / 3, RGB(221, 0, 0))
      bar(0, 2 / 3, 1, 1 / 3 + 0.01, RGB(255, 206, 0))
    elseif nat == "us" then
      for i = 0, 12 do bar(0, i / 13, 1, 1 / 13 + 0.005, (i % 2 == 0) and RGB(178, 34, 52) or RGB(255, 255, 255)) end
      bar(0, 0, 0.42, 7 / 13, RGB(60, 59, 110))
      -- 星：5 行交错（4、3、4、3、4 颗）一颗颗摆（原来一个三行的字符串 TextScaled，旗子小的时候挤成一团）
      for r = 0, 4 do
        local odd = r % 2 == 1
        for c = 0, odd and 2 or 3 do
          local x = 0.42 * (c + (odd and 1 or 0.5)) / 4
          local y = (7 / 13) * (r + 0.5) / 5
          local t = text(f, "★", UDim2.fromScale(0.42 / 4.4, (7 / 13) / 4.2), UDim2.fromScale(x, y), 6, RGB(255, 255, 255), Enum.TextXAlignment.Center)
          t.TextScaled, t.TextTruncate = true, Enum.TextTruncate.None
          t.AnchorPoint = Vector2.new(0.5, 0.5)
        end
      end
    elseif nat == "jp" then
      bar(0, 0, 1, 1, RGB(250, 250, 250))
      local d = frame(f, UDim2.fromScale(0.36, 0.54), UDim2.fromScale(0.5, 0.5), RGB(188, 0, 45), 0)
      d.AnchorPoint = Vector2.new(0.5, 0.5)
      local ar = Instance.new("UIAspectRatioConstraint")
      ar.AspectRatio = 1
      ar.Parent = d
      local c = Instance.new("UICorner")
      c.CornerRadius = UDim.new(0.5, 0)
      c.Parent = d
    elseif nat == "ru" then
      bar(0, 0, 1, 1 / 3, RGB(255, 255, 255))
      bar(0, 1 / 3, 1, 1 / 3, RGB(0, 57, 166))
      bar(0, 2 / 3, 1, 1 / 3 + 0.01, RGB(213, 43, 30))
    end
  end

  -- 机库背后的厂房（HangarStage.lua）：按住空白处拖动转着看车、滚轮拉近拉远
  local Stage = nil
  do
    local ok, S2 = pcall(function() return require(script.Parent:WaitForChild("HangarStage", 3)) end)
    if ok and type(S2) == "table" then
      Stage = S2
      S2.still = G.Kit.still
    end
    -- 点在空白处（没点到按钮、上面也没开着别的窗口）才算拖车；位移自己拿位置算（鼠标没锁定时 Delta 不一定有）
    --   浮在 3D 上的面板（整备的左右栏、底部条，配弹面板……）多半是不接收点击的 Frame：gp 是 false，只看 gp 的话在面板空白处按住拖动会转后面的车——
    --   登记进 G.stageBlockers（[界面零件] = true）的、看得见的，按位置挡住；面板自己最好也设 Active = true（引擎直接把点击吞掉、gp 为 true）
    G.stageBlockers = G.stageBlockers or {}
    local function shownGui(o)
      local g = o
      while g and g:IsA("GuiObject") do
        if not g.Visible then return false end
        g = g.Parent
      end
      return not (g and g:IsA("LayerCollector") and not g.Enabled)
    end
    local function overBlocker(pos)
      if not pos then return false end
      for o in pairs(G.stageBlockers) do
        local ok, hit = pcall(function()
          if not o.Parent or not shownGui(o) then return false end
          local a, s = o.AbsolutePosition, o.AbsoluteSize
          return pos.X >= a.X and pos.X <= a.X + s.X and pos.Y >= a.Y and pos.Y <= a.Y + s.Y
        end)
        if ok and hit then return true end
      end
      return false
    end
    local dragIo, last = nil, nil
    local function free(pos)
      return hangar.Visible and not ((G.crewGui and G.crewGui.Visible) or (G.modsGui and G.modsGui.Visible)
        or (G.infoGui and G.infoGui.Visible) or (G.treeGui and G.treeGui.Visible)
        or (G.hangarOpen and G.hangarOpen()) or (G.ammoPanelOpen and G.ammoPanelOpen())   -- 挂载编辑器（Hangar.lua）、配弹面板（WtAmmo.lua）开着
        or overBlocker(pos))
    end
    G.stageFree = free   -- 整备、测试用：这个位置按下去算不算拖车
    UIS.InputBegan:Connect(function(io, gp)
      if gp or not Stage or not free(io.Position) then return end
      if io.UserInputType == Enum.UserInputType.MouseButton1 or io.UserInputType == Enum.UserInputType.Touch then
        dragIo, last = io, io.Position
      end
    end)
    UIS.InputEnded:Connect(function(io)
      if io == dragIo or io.UserInputType == Enum.UserInputType.MouseButton1 then dragIo, last = nil, nil end
    end)
    UIS.InputChanged:Connect(function(io, gp)
      if not (Stage and hangar.Visible) then return end
      if io.UserInputType == Enum.UserInputType.MouseWheel then
        if not gp and free(io.Position) then Stage.zoom(io.Position.Z) end
      elseif last and dragIo and (io == dragIo
        or (io.UserInputType == Enum.UserInputType.MouseMovement and dragIo.UserInputType == Enum.UserInputType.MouseButton1)) then
        local p = io.Position
        Stage.drag(p.X - last.X, p.Y - last.Y)
        last = p
      end
    end)
    -- 厂房没搭起来（模块没到 / 报错）时的底：一块深色（平时不显示）
    local back = frame(hangar, UDim2.fromScale(1, 1), nil, TH.C.BG, 0.04)
    back.Name = "Backdrop"
    back.ZIndex = 0
    back.Visible = false
    H.backdrop = back
    -- 上下两条压暗的渐变：字压在 3D 画面上也看得清
    for i = 1, 2 do
      local top = i == 1
      local sh = frame(hangar, UDim2.new(1, 0, 0, top and 150 or 230), UDim2.new(0, 0, top and 0 or 1, top and 0 or -230), Color3.new(0, 0, 0), 0)
      sh.Name = "Shade"
      sh.ZIndex = 0
      local g = Instance.new("UIGradient")
      g.Rotation = 90
      g.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, top and 0.35 or 1), NumberSequenceKeypoint.new(1, top and 1 or 0.3) })
      g.Parent = sh
    end
  end
  -- 交给整备（Workshop，下一步：挂载 / 弹药 · 改装 · 乘员 · 涂装 · 资料）：同一块 1280 × 720 缩放的画布、同一间 3D 厂房 / 停机坪
  --   G.techRoot：Root（UIScale 缩放，H.vw × H.vh 是缩放后的画布、H.scale 是缩放倍数）；G.hangarStage：HangarStage（focus / highlight / toScreen，见那个文件）；
  --   G.hangarParts：机库界面里整备时要收起来的那几层（下面建好以后填：ui、mid、top、row、dock、match）；G.hangarSel()：选中的那一辆（科技树的项、键）
  G.techRoot = root
  G.hangarStage = Stage
  G.hangarParts = H
  local ui = frame(hangar, UDim2.fromScale(1, 1), nil, nil, 1)    -- 整套界面（「只看车」时整个藏起来）
  ui.Name = "UI"
  H.ui = ui
  do
    local sc = Instance.new("UIScale")
    sc.Scale = H.uiK or 1
    sc.Parent = ui
    H.uiScale = sc
    ui.Size = UDim2.fromScale(1 / (H.uiK or 1), 1 / (H.uiK or 1))
  end
  local mid = frame(ui, UDim2.fromScale(1, 1), nil, nil, 1)       -- 中间那一层（国旗、乘员、这一局的信息）：开着研究窗口时让开
  mid.Name = "Mid"
  H.mid = mid

  local selSlot = 1   -- 出击阵容里选中的第几位（厂房里停的、右下「战斗」出的都是这一辆）
  -- 选中的那一辆：键、科技树里的项
  local function selIt()
    local key = lineupOf(tree.nat)[selSlot]
    return key and TT.get(key), key, selSlot
  end
  G.hangarSel = selIt
  -- 「帮助」：怎么玩（窗口框、图标用 UiKit）
  local function toggleHelp()
    local K = G.Kit
    if H.help then
      H.help.Visible = not H.help.Visible
      if H.help.Visible then K.enter(H.help, "down", 1, 18) end
      return
    end
    local W, RH = mobile and 520 or 600, mobile and 44 or 54
    local lines = {
      { "tree", L("研究", "Research"), L("用研究点解锁载具，买下后放进出击阵容，最多 5 辆。", "Unlock vehicles with research points, buy them, then add them to the lineup (up to 5).") },
      { "star", L("出击", "Sortie"), L("选中一辆，点「加入战斗」。被击毁后可以换一辆再出。", "Pick a vehicle and press To Battle. When it is destroyed you can take another one.") },
      { "swap", L("重生点", "Spawn points"), L("第一辆地面车免费，之后每一辆都要花重生点。", "The first ground vehicle is free; every later one costs spawn points.") },
      { "ammo", L("整备", "Setup"), L("右边一列可以换弹药、挂载，研究改装，训练乘员。", "The list on the right sets ammunition and loadout, modifications and crew.") },
      { "map", L("地图", "Map"), L("点「加入战斗」下面的地图名投票。", "Click the map name under To Battle to vote.") },
      { "keys", L("操作", "Controls"), L("按住拖动旋转，滚轮缩放。上车后按 F1 看按键。", "Drag to rotate, wheel to zoom. Press F1 in a vehicle for its keys.") },
    }
    local p = frame(root, UDim2.fromOffset(W, 62 + #lines * RH), UDim2.new(0.5, -W / 2, 0.5, -(62 + #lines * RH) / 2), nil, 1)
    p.Name = "Help"
    p.ZIndex = 20
    p.Active = true
    K.frameUp(p, { icon = "help", title = L("怎么玩", "How to play"), close = function() p.Visible = false end })
    for i, s in ipairs(lines) do
      local r = frame(p, UDim2.new(1, -32, 0, RH), UDim2.fromOffset(16, 52 + (i - 1) * RH), nil, 1)
      local ic = K.icon(r, s[1], 22, TH.C.MUTE, true)
      ic.AnchorPoint, ic.Position = Vector2.new(0, 0.5), UDim2.new(0, 6, 0.5, 0)
      K.text(r, s[2], TH.S.body, TH.C.TEXT, UDim2.fromOffset(96, RH), UDim2.fromOffset(46, 0))
      local l = K.text(r, s[3], TH.S.small, TH.C.MUTE, UDim2.new(1, -150, 1, 0), UDim2.fromOffset(146, 0))
      l.TextWrapped, l.TextTruncate = true, Enum.TextTruncate.None
      if i < #lines then K.line(r, UDim2.new(1, 0, 0, 1), UDim2.new(0, 0, 1, 0), 0.88) end
    end
    H.help = p
    K.enter(p, "down", 1, 18)
  end

  -- 选中的这一辆能做的事
  local function doAmmo()   -- 配弹（C：WtAmmo.lua）：地面车的主炮每种弹带几发；飞机、直升机打开整备的挂载页
    local it, key = selIt()
    if it and it.branch == "ground" and G.openAmmo then
      local md = tree.mods and tree.mods[key]
      local fx = WM.fx and WM.fx(it, md and md.done)
      G.openAmmo(key, fx)
    elseif it and G.openWorkshop and G.openWorkshop(it, "arms") then
      -- 飞机 / 直升机（用户 11-27「整个给载具配置武器的系统 做的很粗糙 我需要非常艺术经验的效果 参考战雷」）：打开整备的挂载页（Workshop.lua / WsArms.lua）——
      --   舞台就是这间停机坪，改动即时存（Tech.lua treeLoad），出击、试驾都按它
    elseif it and G.openHangar then
      -- 整备没搭起来（模块出错）：退回老的 3D 挂载编辑器（Hangar.lua）——按存的那套打开，「保存」发服务器存档
      local a = AD.get(it.play)
      if not (a and a.st and #a.st > 0) then return end
      local load, pk, fuel = airLoad(it)
      G.openHangar(it.play, load, function(nl, npk, nf)
        tree.load = tree.load or {}
        tree.load[key] = { p = npk, l = nl, f = nf }   -- 先按自己存的摆（服务器收完再推一份 Tree 过来，内容一样）
        act("treeLoad", key, nl, npk or false, nf)   -- 没有预设传 false：中间夹着 nil 的参数表有空洞（同 Depot.lua）
        if hangar.Visible and G.refreshLineup then G.refreshLineup() end   -- refreshHangar 在下面才定义
      end, pk, { fuel = fuel, key = key })
    end
  end
  function H.testDrive(key)
    if G.S and G.S.queued then
      G.toast(L("先取消匹配，再开始试驾", "Cancel matchmaking before a test drive"), "info")
      return
    end
    act("testDrive", key)
  end
  local function mapName(id)
    local t = (G.T and G.T("map." .. id .. ".name")) or id
    return (t == "map." .. id .. ".name") and id or t
  end
  -- 点主按钮下面的地图：可选的图（投下一局的；现在打的那张标着「本局」）
  local function mapRows()
    local Map = G.Map
    local ids = table.clone((Map and Map.ids) or { "hoggar" })
    local S = G.S or {}
    -- 不进投票的图（Map.extra，12-19《赤桥雪谷》）：有自己的地点（服务器 Places.lua 发的 ReplicatedStorage 属性 PlaceMaps）就列出来——
    --   点了传送过去；正在打的就是它（这个服务器是那张图的地点）也列上
    local have = {}
    for _, id in ipairs(ids) do have[id] = true end
    local pm = RS:GetAttribute("PlaceMaps")
    for _, id in ipairs((Map and Map.extra) or {}) do
      local listed = type(pm) == "string" and string.find("," .. pm .. ",", "," .. id .. ",", 1, true) ~= nil
      if not have[id] and (listed or S.map == id) then
        table.insert(ids, id)
        have[id] = true
      end
    end
    local cur = S.map or S.myVote   -- 高亮：本局那张；还没定就是自己投的那张
    local out = {}
    for _, id in ipairs(ids) do
      -- 图还没定：投票（写票数，自己投的那张标「已投」）；定了：现在这张「本局」，别的「换到这张」（服务器 Places.lua G.switchMap：
      --   有自己地点的传送、没有的开个新服务器传过去，Studio 里提示重新开始）
      local tag = ""
      if not S.map then
        local nv = (S.vote and S.vote.n and S.vote.n[id]) or 0
        tag = (nv > 0) and (nv .. L(" 票", " votes")) or ((S.myVote == id) and L("已投", "Voted") or "")
      elseif id == S.map then
        tag = L("本局", "Current")
      end
      table.insert(out, { id = id, name = mapName(id), tag = tag, cur = id == cur })
    end
    return out
  end
  do   -- 版面（HangarUi.lua）：顶栏、左边的档案、右边能做的事、底下的科技树把手 / 各国页签 / 车卡
    local nations = {}
    for _, nat in ipairs(TT.NATIONS) do
      local N = TT.NAT[nat]
      table.insert(nations, { id = nat, name = G.L(N.name, N.en) })
    end
    require(script.Parent:WaitForChild("HangarUi")).build(G, H, {
      L = L, mobile = mobile, ui = ui, hangar = hangar, mid = mid, M0 = M0, drawFlag = drawFlag, nations = nations,
      armLabel = (G.T and G.T("arm.btn")) or "武器测试场",
      picOn = function(img, it) G.techPicOn(img, it) end,   -- 下面才定义
      help = toggleHelp, ammo = doAmmo, mapRows = mapRows,
      pickMap = function(id) act("pickMap", id) end,
      canVote = function() return not (G.S and G.S.pick) end,   -- 局内（这一局算他的）：不能选图（用户 11-26「为什么局内还能选地图 去掉」）
      leave = function() act("matchLeave") end,   -- 这一局不打了，回到匹配前的机库：WtMatch.lua matchLeave
      -- 用户 11-26「点开战先匹配」：匹配中点一下排上（带着选中的这一辆）、再点取消；已经打起来了就直接加入（WtMatch.lua）
      onGo = function()
        local S = G.S or {}
        if S.phase == "queue" or S.phase == "boot" then   -- boot：图还没定 / 还在建——点了先排上（服务器按选的图开，WtMatch.lua）
          if S.queued then act("matchCancel") elseif H.goKey then act("matchJoin", H.goKey) end
        elseif S.phase ~= "end" and H.goKey then
          act("deployVeh", H.goKey)
        end
      end,
      mods = function() local it = selIt() if it and G.openMods then G.openMods(it) end end,
      info = function() local it = selIt() if it and G.openInfo then G.openInfo(it) end end,
      crew = function() local it, key = selIt() if it and G.openCrew then G.openCrew(tree.nat, selSlot, key) end end,
      loadout = function() local _, key = selIt() if key and G.openLoadout then G.openLoadout(key) end end,   -- 挂载表（LoadoutWin.lua）
      test = function() local _, key = selIt() if key then H.testDrive(key) end end,
      armory = function() act("armoryEnter") end,   -- 武器测试场（Main/Armory.lua、客户端 Armory.lua）
      tree = function()
        -- 按「科技树开着没有」（treeShown 记的 H.treeOpen），不按面板 Visible：往下滑着关的那 0.18 秒里面板还 Visible，
        --   原来这时点把手走 closeTree、被 closing 挡掉，什么都不发生；现在走 openTree（它会从现在的位置滑回来）
        if H.treeOpen then
          if H.closeTree then H.closeTree() end
        elseif G.openTechTree then
          G.openTechTree()
        end
      end,
    })
  end
  local function refreshMode()
    -- 11-25「把那个选择真实度的图改成选地图吧」：主按钮下面写地图（点了投下一局的图）
    local S = G.S or {}
    local id = S.map or S.myVote
    H.mapT.Text = id and mapName(id) or L("选择地图", "Choose a map")   -- 图还没定：等人选（11-28 晚）
    local inMatch = S.pick == true   -- 局内：只写这一局打的是什么图，不能点开选图（没有箭头）
    H.mapB.Active, H.mapChev.Visible = not inMatch, not inMatch
    if inMatch then H.closeMapList() end
  end

  -- 厂房里停哪一辆：出击阵容里选中的（按真车涂装；有原模型的就是原模型）；飞机挂着存的那套挂载
  --   shownKey 是「键 | 挂载」：存了新挂载重新摆（同一辆只换模型、镜头不动：整备里正看着某个挂点时不跳回全景）
  local shownKey, shownVeh = nil, nil
  G.hangarShown = function() return shownKey end   -- 测试用
  -- 整备（Workshop.lua / WsArms.lua）给停机坪上这架飞机的：airOver 换上预览 / 刚改的挂载（只认同一架）、airPose 摆的姿势（弹舱开着）；
  --   airShown 现在摆着的 { M = AirModels 的模型表, d, cf 飞机的 CFrame, it, key, load }；每次（重新）搭好以后回调 G.onHangarAir(airShown)
  --   （整备把挂点上的零件分组、补高亮、做装上的动效）
  local airOver, airPose, airShown = nil, nil, nil
  -- 整备里来回换挂载（悬停预览、装上、撤销）：同一架搭过的几套先收着（最多 6 套，留最近用过的），换回来只换模型、不重搭——
  --   原模型几百个零件，扫一列武器卡时每次重搭会卡一下；点了装上的那一套就是刚才悬停预览搭好的那套，直接换上。整备关了、换了别的车全部清掉
  local airCache = {}   -- [「键 | 挂载」] = { A = 当时的 airShown, t = 收进来的时间 }
  local function airCacheClear()
    for k, e in pairs(airCache) do
      pcall(function() e.A.M.model:Destroy() end)
      airCache[k] = nil
    end
  end
  G.hangarAirCacheClear = airCacheClear
  G.hangarAirCached = function() local n = 0 for _ in pairs(airCache) do n += 1 end return n end   -- 测试用
  local function showVehicle(it)
    if not (Stage and Stage.active()) then return end
    local key = it and it.key or ""
    local aload = it and it.branch ~= "ground" and ((airOver and airOver.key == key and airOver.load) or (airLoad(it))) or nil
    local sig = key .. "|" .. loadSig(aload)
    if shownKey == sig then return end
    local prevSig, prevAir = shownKey, airShown
    shownKey = sig
    local keepCam = shownVeh == key and key ~= ""
    if shownVeh ~= key then airCacheClear() end
    shownVeh = key
    airShown = nil
    -- 整备开着、还是这一架：现在摆着的那套收进缓存（不销毁）
    if H.wsOn and prevAir and prevAir.key == key and prevSig and Stage.take then
      local m = Stage.take()
      if m then
        airCache[prevSig] = { A = prevAir, t = os.clock() }
        local n, oldK, oldT = 0, nil, math.huge
        for k, e in pairs(airCache) do
          n += 1
          if e.t < oldT then oldK, oldT = k, e.t end
        end
        if n > 6 and oldK then
          pcall(function() airCache[oldK].A.M.model:Destroy() end)
          airCache[oldK] = nil
        end
      end
    end
    if not it then
      Stage.put(nil)
      return
    end
    -- 飞机、直升机停在露天机场停机坪上（用户 11-25「查看飞机和直升机的时候单独做个背景吧」），车停在厂房里
    if Stage.mode then Stage.mode((it.branch ~= "ground") and "air" or "ground") end
    local base = Stage.floorCF()
    local side = (me:GetAttribute("Side") == "def") and "def" or "atk"
    local d = VD.get(it.play)
    if d then
      local ok, M = pcall(VM.build, d, side, nil, TT.paint(it))
      if ok and M and M.model then
        pcall(function()
          VM.pose(M, d)
          for _, x in ipairs(M.parts) do
            local p = x[1]
            if p:IsA("BasePart") then
              p.CFrame = base * p.CFrame
              p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
            end
          end
        end)
        Stage.put(M.model, { L = d.L or 26, W = d.W or 12, H = d.H or 9 })
        return
      end
    else
      local a = AD.get(it.play, it.key)
      local okA, AM = pcall(function() return require(script.Parent:WaitForChild("AirModels", 2)) end)
      if a and okA and AM then
        local ce = H.wsOn and airCache[sig] or nil
        local ok, M = false, nil
        if ce and ce.A and ce.A.M and ce.A.M.model then   -- 搭过这一套：直接换上
          airCache[sig] = nil
          ok, M = true, ce.A.M
        else
          -- 真机上用 MicroProfiler 看一套原模型飞机搭多久（整备悬停预览的卡顿就看这一段）
          local prof = debug and debug.profilebegin
          if prof then pcall(debug.profilebegin, "hangarAirBuild") end
          ok, M = pcall(AM.build, a, side, aload or AD.presetLoad(a))
          if prof then pcall(debug.profileend) end
        end
        if ok and M and M.model then
          local cf = base * CFrame.new(0, a.gearH or 6, 0)
          pcall(AM.pose, M, cf, airPose or { gear = 1, thr = 0 }, os.clock())
          Stage.put(M.model, { L = a.L or 50, W = a.W or 36, H = (a.H or 13) + (a.gearH or 0) * 0.5 }, keepCam)
          airShown = { M = M, d = a, cf = cf, it = it, key = key, load = aload or AD.presetLoad(a), AM = AM }
          if G.onHangarAir then
            local okH, err = pcall(G.onHangarAir, airShown)
            if not okH and G.showError then G.showError("local workshop: " .. tostring(err)) end
          end
          return
        end
      end
    end
    Stage.put(nil)
  end
  G.hangarAir = function() return airShown end
  -- 换上一套挂载（整备：悬停预览、刚改的）；nil 还原成存的那套。返回 true = 重新搭了模型（同一架只换模型、镜头不动）
  G.hangarAirLoad = function(load)
    local it = selIt()
    airOver = (load and it) and { key = it.key, load = table.clone(load) } or nil
    local before = shownKey
    if hangar.Visible then showVehicle(it) end
    return shownKey ~= before
  end
  -- 摆姿势（整备：放下起落架、打开弹舱 { gear = 1, bay = 1, bayS = 1, thr = 0 }）；nil 回到机库平时的样子
  G.hangarAirPose = function(c)
    airPose = c
    local a = airShown
    if a and a.M and a.AM then pcall(a.AM.pose, a.M, a.cf, c or { gear = 1, thr = 0 }, os.clock()) end
  end

  -- 正在试驾（服务器 Tech.lua testDrive 给车 / 飞机的模型打 TestDrive 属性）：Drive.lua、Interior.lua 也看这个
  --   武器测试场（Armory.lua）也算：一直白天、不报主战场的事、不弹这一局的结算（同试驾）
  G.inTestDrive = function()
    if G.armoryOn and G.armoryOn() then return true end
    local d = G.drive
    local em = d and d.em
    if em and em:GetAttribute("TestDrive") == true then return true end
    local f = G.fly
    local fm = f and f.em
    return fm ~= nil and fm:GetAttribute("TestDrive") == true
  end

  local openTree, closeTree   -- 下面定义
  local treeDetailAgain        -- 下面定义：科技树开着时按选中的那辆重画右边详情（阵容卡换了选中的一位，「换下第几位」跟着变）
  -- 这一辆这一局出车要什么（照服务器 WtMatch 推的 S.wt：准备阶段、第一辆免费；出过一次的是备用；备用用完、阵容满了不能出）
  local function spState(it)
    local d = defOf(it)
    if not d or not Config.WtCost then return nil end
    local cat = d.cat or (it.branch == "air" and "jet" or "tank")
    local S = G.S
    -- 用户 11-28 夜「主页不要显示sp点数」：SP 只在这一局里（局内选车页、准备 / 战斗阶段）写，主页的机库卡片上不写要多少 SP、不写免费 / 备用
    if not (S and (S.pick or S.inMatch)) then return nil end
    local w = S and S.wt
    if not w then
      local ok, c = pcall(Config.WtCost, it.play, cat, 0)
      return ok and c and ("SP " .. c) or nil, FAINT
    end
    local n = (w.ln and w.ln[it.key]) or 0
    if n >= 1 + (w.backup or 1) then return L("备用也用完了", "Used up"), BAD end
    if n == 0 and #(w.order or {}) >= (w.max or 5) then return L("这一局阵容满了", "Lineup full"), BAD end
    local air = it.branch == "air" or it.branch == "heli"
    -- 飞机（同服务器 WtMatch：用户 11-25「第一辆必须是地面车，飞机要攒点数才能出」）：先出一辆地面车；一直要 SP，不免费
    --   用户 11-26「不要写先出击地面车 你直接禁止选飞机就行」：不写字，第三个返回值说这张卡禁选（卡片压暗、点了不理）——只在局内选车（S.pick）禁选。
    --   用户 11-27「飞机试驾不了」：原来不管在不在局里都禁选——S.wt 一直有（WtMatch.wtPersonal 不在局里也发这一局的账，没出过车 ground 就是 false），
    --   匹配中的机库里阵容的飞机、直升机点不动，右边「试驾」只能开地面车（乘员、改装、挂载也点不到）。
    --   不在局里照样能选（试驾、看车、改装）；匹配中（还没进局，谁都出不了车）只淡淡写这一型要多少 SP，不压暗、不拦「开战」
    if air and not w.ground then
      if S.pick then return nil, BAD, true end
      if S.phase == "queue" then
        local ok, v = pcall(Config.WtCost, it.play, cat, 0)
        return ok and v and ("SP " .. v) or nil, FAINT
      end
    end
    local c = 0
    if air or (S.phase == "battle" and not w.free) then
      local ok, v = pcall(Config.WtCost, it.play, cat, w.paid or 0)
      c = ok and v or 0
    end
    local txt = (c == 0) and L("免费", "Free") or ("SP " .. c .. " / " .. (w.sp or 0))
    if n >= 1 then txt = txt .. L("  备用", "  backup") end
    return txt, (c == 0) and GOOD or ((c <= (w.sp or 0)) and GOLD or BAD)
  end
  -- 这一局的战斗等级（服务器 Tech.lua 写 workspace 属性 WtBr）：能出到 BR + brUp
  local function brCap()
    -- 排队期间等级取决于已排队的阵容，服务器允许新玩家带更高等级的阵容加入。
    if G.S and (G.S.phase == "boot" or G.S.phase == "queue") then return nil, nil end
    local rb = workspace:GetAttribute("WtBr")
    if type(rb) ~= "number" then return nil, nil end
    return rb, rb + ((Config.Wt or {}).brUp or 1.0)
  end
  ---------------------------------------------------------------- 乘员（WtCrew）：阵容每一位一组乘员，升级给技能点，点技能
  local K = G.Kit
  local openCrew, refreshCrew = require(script.Parent:WaitForChild("CrewUi")).build(G, H, {
    root = root, mobile = mobile, nm = nm, act = act, tree = function() return tree end })
  G.openCrew = openCrew

  -- 卡片上的车：HudIcons 里这一型的侧面剪影；没有就用通用的（飞机、直升机的符号），地面车没有就空着（写了车种、名字）
  local function picOn(img, it)
    -- 先用写实车图（用户 11-25「主页和科技树的载具图用实拍图吧 然后角度要像战雷那样」：HudArt 的 G.vehPicOn），没有才用白色剪影
    if G.vehPicOn and G.vehPicOn(img, it.branch ~= "ground", it.play, it.model, it.base) then
      img:SetAttribute("Photo", true)
      return
    end
    img:SetAttribute("Photo", nil)
    if not G.hudIconOn then return end
    local pre = (it.branch == "ground") and "veh_" or "air_"   -- 战机、直升机的剪影都在 air_ 下
    -- 同族变体（T-72A 借 T-72B3 的模型）没有自己的图标：用模型那一型的；再退到 VehDefs 的 like（科技树 M1A1 开 m1a1base、不写 model：同驾驶界面 VehHud）
    --   （按下标走：model / base 常常是 nil，ipairs 碰到 nil 就停了）
    local dl = it.branch == "ground" and VD.get(it.play or "")
    local keys = { it.play, it.model, it.base, dl and dl.like or nil }
    for i = 1, 4 do
      local k = keys[i]
      if k and G.hudIconOn(img, pre .. tostring(k)) then return end
    end
    if it.branch ~= "ground" then
      local d = AD.get(it.play)
      G.hudIconOn(img, (d and d.kind == "heli") and "heliMark" or "planeMark")
    end
  end
  -- 顶上的等级圈、经验条、SP、金币（服务器每次推状态都刷）
  local function refreshTop()
    local mine = (G.S and G.S.me) or {}
    local R = Config.Ranks or { 0 }
    local rk = math.clamp(mine.rank or 1, 1, #R)
    local xp = mine.xp or 0
    local frac = 1
    if rk < #R then
      frac = math.clamp((xp - R[rk]) / math.max(1, R[rk + 1] - R[rk]), 0, 1)
      H.xpT.Text = fmtNum(xp) .. " / " .. fmtNum(R[rk + 1]) .. L(" 经验", " XP")
    else
      H.xpT.Text = fmtNum(xp) .. L(" 经验", " XP")
    end
    H.lvT.Text = tostring(rk)
    H.setXp(frac)
    local c = me:GetAttribute("Coins")
    H.coinT.Text = (me:GetAttribute("CoinsInf") == true) and "∞" or ((type(c) == "number") and fmtNum(c) or "—")
    local w2 = G.S and G.S.wt
    H.spT.Text = "SP " .. tostring(w2 and w2.sp or 0)
    H.spT.Visible = G.S ~= nil and (G.S.pick == true or G.S.inMatch == true)   -- 主页（不在这一局里）不显示 SP（用户 11-28 夜）
  end

  -- 车种名（左边档案里那一行）：不照科技树的列名写（「重型 / 主战坦克 · 第二条线」是排树用的）
  local function clsName(it)
    if it.branch == "ground" then
      if it.col == 4 then return L("步兵战车", "Infantry fighting vehicle") end
      if it.col == 5 then return L("自行防空", "Anti-air vehicle") end
      local c = G.unitClass and G.unitClass(it.play or "")
      if c == "td" then return L("坦克歼击车", "Tank destroyer") end
      if it.col == 3 then return L("轻型坦克", "Light tank") end
      return (it.rank >= 4) and L("主战坦克", "Main battle tank") or L("中型坦克", "Medium tank")
    end
    local a = AD.get(it.play)
    local r = a and a.role and G.T and G.T("arole." .. a.role)
    if r and r ~= "arole." .. tostring(a.role) then return r end
    if it.branch == "heli" then return (it.col == 1) and L("攻击直升机", "Attack helicopter") or L("多用途直升机", "Utility helicopter") end
    return (it.col == 3) and L("攻击机", "Attack aircraft") or L("战斗机", "Fighter")
  end

  -- 几行看家的性能：{ 图标, 名字, 值, 0～1 的条（没有就不画） }
  local function perfRows(it)
    local rows, num = {}, fmtNum
    local d = VD.get(it.play)
    if d then
      local v = math.floor((d.speed or 0) / 2.8 * 3.6 + 0.5)
      table.insert(rows, { "speed", L("公路极速", "Top speed"), v .. " km/h", v / 80 })
      local okP, prof = pcall(WD.prof, d)
      local tf = okP and prof and prof.tur and prof.tur.f
      local hf = okP and prof and prof.hull and prof.hull.f
      if tf or hf then
        local a1, a2 = tf and tf[1], hf and hf[1]
        table.insert(rows, { "armor", L("炮塔 / 车体正面", "Turret / hull front"), ((a1 and num(a1)) or "—") .. " / " .. ((a2 and num(a2)) or "—") .. " mm", (math.max(tonumber(a1) or 0, tonumber(a2) or 0) / 900) ^ 0.6 })
      end
      local w1 = d.weapons and d.weapons[1]
      if w1 then
        local best = 0
        for _, k in ipairs(BAL.gunList(w1, d.id) or {}) do
          local pa = WD.AMMO[k]
          if pa and pa.p0 and pa.p0 > best then best = pa.p0 end
        end
        if best > 0 then table.insert(rows, { "pen", L("最大穿深", "Penetration"), num(best) .. " mm", (best / 900) ^ 0.7 }) end
        table.insert(rows, { "gun", L("主炮", "Main gun"), (G.T and G.T("vw." .. w1)) or w1 })
      end
    else
      local a = AD.get(it.play, it.key)
      if a then
        local k = 3.6 / (AD.M or 2.8)
        if a.vMax then table.insert(rows, { "speed", L("最大速度", "Max speed"), num(a.vMax * k + 0.5) .. " km/h", a.vMax * k / ((it.branch == "heli") and 380 or 2700) }) end
        if a.vMil then table.insert(rows, { "alt", L("军推速度", "Military thrust"), num(a.vMil * k + 0.5) .. " km/h", a.vMil * k / 1700 }) end
        if a.stall then table.insert(rows, { "down", L("失速速度", "Stall speed"), num(a.stall * k + 0.5) .. " km/h", a.stall * k / 420 }) end
        if a.st then table.insert(rows, { "ammo", L("挂点", "Pylons"), tostring(#a.st), #a.st / 14 }) end
      end
    end
    return rows
  end

  local function refreshHangar()
    H.bays = {}   -- 这一次重画的阵容卡片的等级底色（treeShown 开关它们）
    -- 底下一条（同战雷）：「科技树」把手 + 各国页签；点国家换系（机库阵容、科技树一起换）
    H.treeLit(H.treeOpen == true)
    H.dockNations(tree.nat, function(nat)
      if nat == tree.nat then return end
      if G.S and G.S.pick then return end   -- 局内选车：阵容跟着这一局，不换系
      tree.nat = nat
      selSlot = 1
      act("treeNat", nat)
      if H.treeOpen and G.treeView then G.treeView(nat) end   -- 正在滑出去：不再整棵重建（滑的时候卡一下）
      refreshHangar()
    end)
    clear(H.row)
    local keys = lineupOf(tree.nat)
    if not keys[selSlot] then selSlot = 1 end
    local function locked(k)   -- 这一局还没出过地面车：飞机、直升机禁选（服务器 WtMatch 照样拦）
      local x = k and TT.get(k)
      return x ~= nil and select(3, spState(x)) == true
    end
    if locked(keys[selSlot]) then
      for i = 1, #keys do if not locked(keys[i]) then selSlot = i break end end
    end
    do   -- 底下那一条右头：阵容里几个飞行单位（用户 11-25「最多两个飞行单位」）
      local na = 0
      for _, k in ipairs(keys) do local x = TT.get(k) if x and (x.branch == "air" or x.branch == "heli") then na += 1 end end
      H.airT.Text = L("飞行单位 ", "Aircraft ") .. na .. " / 2"
      H.airT.TextColor3 = (na >= 2) and AMBER or TH.C.MUTE
    end
    local rb, cap = brCap()
    local crews = tree.crew and tree.crew[tree.nat] or {}
    local rankOn = H.treeOpen == true or (G.S ~= nil and G.S.pick == true)   -- 等级底色：科技树开着、局内选车时才画（用户 11-25 晚、11-26）
    local canOut = not (G.S and (G.S.pick or G.S.inMatch))   -- 在这一局里（阵容跟着这一局）不能移出
    for i = 1, 5 do
      local key = keys[i]
      local it = key and TT.get(key)
      if it then
        local over = cap ~= nil and it.br > cap + 0.05   -- 超出这一局能出的战斗等级（点了服务器也会说）
        local spTx, spC = spState(it)
        if over then spTx, spC = L("超出本局战斗等级", "Above battle BR"), BAD end
        local ad1 = (it.branch ~= "ground") and AD.get(it.play) or nil
        local lock = locked(key)   -- 禁选（还没出过地面车的飞机）：整张卡压暗，点了不理
        H.card(i, { key = key, it = it, name = nm(it), br = TT.brText(it.br), on = i == selSlot, over = over, lock = lock, canOut = canOut, rankOn = rankOn,
          cls = G.unitClass and G.unitClass(it.play or it.veh or it.base or "") or "mt", sp = spTx, spC = spC,
          nuke = G.treeNuke(it), lv = WC.level((crews[tostring(i)] or { xp = 0 }).xp),
          load = (ad1 and ad1.st and #ad1.st > 0 and G.openLoadout and not lock) and true or false,
          onLoad = function() G.openLoadout(key) end,
          onPick = function()
            if selSlot ~= i then
              selSlot = i
              refreshHangar()
              if treeDetailAgain then treeDetailAgain() end   -- 科技树开着：详情里「换下第几位」跟着换
            end
          end,
          -- 移出（12-18 用户「已经装了的载具没法卸下」）：最后一辆地面车不移（第一辆只能出地面车），点了提示一行；
          --   移出以后后面的车往前挪，乘员跟着车走（服务器 Tech.lua crewFollow）
          onOut = function()
            local L1 = table.clone(keys)
            local x = TT.get(L1[i])
            if not x then return end
            local _, ng = lineupCount(L1)
            if x.branch == "ground" and ng <= 1 then
              if G.toast then G.toast(G.T and G.T("tree.needGround") or L("出击阵容里至少要留一辆地面载具", "Keep at least one ground vehicle in the lineup"), "bad") end
              return
            end
            table.remove(L1, i)
            if selSlot > i or selSlot > #L1 then selSlot = math.max(1, math.min(#L1, selSlot - 1)) end
            setLineup(tree.nat, L1)
            refreshHangar()
            if treeDetailAgain then treeDetailAgain() end
          end })
      else
        H.card(i, nil)
      end
    end
    -- 左边：选中这一辆的档案；右边那一列的现状
    local key = keys[selSlot]
    local it = key and TT.get(key)
    if it then
      local N = TT.NAT[it.nat]
      local cs = crews[tostring(selSlot)] or { xp = 0 }
      local md = tree.mods and tree.mods[key]
      local nDone, nAll = WM.count(it, md and md.done)
      local rows = perfRows(it)
      H.showSel({ key = key, name = nm(it), nat = it.nat, natName = G.L(N.name, N.en), rank = it.rank, roman = TT.RANKS[it.rank].roman, br = TT.brText(it.br),
        cls = G.unitClass and G.unitClass(it.play or it.veh or it.base or "") or "mt", clsName = clsName(it), rows = rows })
      H.showMenu({ modDone = nDone, modAll = nAll, crewLv = WC.level(cs.xp), crewFree = WC.free(cs) })
    else
      H.showSel(nil)
      H.showMenu(nil)
    end
    -- 右边一列：地面车是「弹药」；有挂点的飞机 / 直升机是「挂载」（挂载表）和「整备」（停机坪上直接在挂点上装，Workshop.lua）
    do
      local ad0 = it and it.branch ~= "ground" and AD.get(it.play)
      local armed = (ad0 and ad0.st and #ad0.st > 0) and true or false
      H.loadBtn.Visible = armed
      H.menuAmmo.Visible = it ~= nil and it.branch == "ground"
      H.ammoBtn.Visible = armed and (G.openWorkshop ~= nil or G.openHangar ~= nil)
      H.layoutMenu()
    end
    -- 右下「战斗」：出选中的那一辆；出不了（超出战斗等级、备用用完、SP 不够）就灰掉、写原因
    local can, why = it ~= nil, nil
    if it then
      local spTx, spC = spState(it)
      why = spTx
      if cap ~= nil and it.br > cap + 0.05 then can, why = false, L("超出本局战斗等级", "Above battle BR") end
      if spC == BAD then can = false end
    end
    H.goKey = can and key or nil
    if not (G.S and G.S.queued) then
      H.goLook(can and "on" or "off")
      H.goSub.Text = it and (why or nm(it)) or L("没有载具", "No vehicle")
    end
    -- 主按钮下面那块的右头：战斗等级
    H.brT.Text = rb and ("BR " .. TT.brText(rb) .. " – " .. TT.brText(cap)) or ("BR " .. TT.brText(TT.lineupBr(keys)))
    refreshTop()
    showVehicle(it)
  end
  G.refreshLineup = refreshHangar   -- 不叫 G.refreshHangar：Hangar.lua（改挂载）的刷新函数叫这个名字，顶掉了它就坏了
  G.hangarSelect = function(i) selSlot = i refreshHangar() end   -- 测试用
  -- 局内出击页（WtSpawn.lua，战雷的重生界面；用户 11-28「被击毁重新召唤载具要有这个界面」）借这边的阵容和规矩：
  --   每一位的车、名字、战斗等级、这一局要多少 SP（spState）、禁选（还没出过地面车的飞机）、超出本局战斗等级、能不能出；选中第几位
  G.techLineup = function()
    local keys = lineupOf(tree.nat)
    local _, cap = brCap()
    local out = {}
    for i = 1, 5 do
      local key = keys[i]
      local it = key and TT.get(key)
      if it then
        local spTx, spC, lock = spState(it)
        local over = cap ~= nil and it.br > cap + 0.05
        out[i] = { key = key, it = it, name = nm(it), br = TT.brText(it.br), sp = over and L("超出本局战斗等级", "Above battle BR") or spTx,
          spC = over and BAD or spC, lock = lock == true, over = over, can = (not over) and spC ~= BAD and lock ~= true }
      end
    end
    return out, selSlot
  end
  G.techSelectSlot = function(i) if selSlot ~= i then selSlot = i refreshHangar() end end
  G.techPicOn = function(img, it) picOn(img, it) end
  me:GetAttributeChangedSignal("Coins"):Connect(function() if hangar.Visible then refreshTop() end end)
  me:GetAttributeChangedSignal("CoinsInf"):Connect(function() if hangar.Visible then refreshTop() end end)

  -- 顶栏的主按钮放哪：br = true 放到右下角（局内选车），false 放回顶栏正中
  function H.placeGo(br)
    if H.goBR == br or not (H.goBtn and H.go0) then return end
    H.goBR = br
    local b, o = H.goBtn, H.go0
    if br then
      local w, h = mobile and 220 or 320, mobile and 62 or 84
      b.Parent = ui
      b.AnchorPoint = Vector2.new(1, 1)
      b.Size, b.Position = UDim2.fromOffset(w, h), UDim2.new(1, -M0, 1, -(18 + H.SH + 20))   -- 局内没有「科技树」那一条：放在车卡上面、靠右
      H.goT.Size, H.goT.Position, H.goT.TextSize = UDim2.new(1, 0, 0, math.floor(h * 0.56)), UDim2.new(0, 0, 0, math.floor(h * 0.1)), mobile and 26 or 34
      H.goSub.Position, H.goSub.TextSize = UDim2.new(0, 8, 1, -(mobile and 22 or 28)), TH.S.small
    else
      b.Parent = o.parent
      b.AnchorPoint = o.anchor
      b.Size, b.Position = o.size, o.pos
      H.goT.Size, H.goT.Position, H.goT.TextSize = o.tSize, o.tPos, o.tTs
      H.goSub.Position, H.goSub.TextSize = o.sPos, o.sTs
    end
  end
  -- 整备开着（Workshop.lua）：机库中间那一层（国旗、乘员框、选中车的资料）、顶栏下面「这一局」那块、「退出战斗」收起；
  --   阵容卡、科技树把手往下滑出 24 像素再藏（0.18 秒）；关了照原样滑回来（0.28 秒）。开着的时候 hangarSet、treeShown 也不把它们翻出来（H.wsOn）
  G.hangarWsMode = function(on, instant)
    on = on == true
    if (H.wsOn == true) == on then return end
    H.wsOn = on or nil
    local S = G.S or {}
    local tok = {}
    H.wsTok = tok
    if on then
      if G.treeGui and G.treeGui.Visible and H.closeTree then H.closeTree() end   -- 科技树盖在机库上面：先收起
      H.mid.Visible = false
      if H.match then H.match.Visible = false end
      H.closeMapList()
      H.console.Visible = false
      if H.leaveBtn then H.leaveBtn.Visible = false end
      for _, k in ipairs({ "row", "dock" }) do
        local f = H[k]
        if instant then
          f.Visible = false
        else
          TH.tween(f, { Position = H.wsBase[k] + UDim2.new(0, 0, 0, 24) }, "out", "out")
          task.delay(TH.T.out, function() if H.wsTok == tok and H.wsOn then f.Visible = false end end)
        end
      end
    else
      airCacheClear()
      H.mid.Visible = not H.treeOpen
      if H.match then H.match.Visible = true end
      H.console.Visible = true
      if H.leaveBtn then H.leaveBtn.Visible = S.pick == true end
      for _, k in ipairs({ "row", "dock" }) do
        local f = H[k]
        f.Visible = (k ~= "dock") or not S.pick
        if instant then
          f.Position = H.wsBase[k]
        else
          f.Position = H.wsBase[k] + UDim2.new(0, 0, 0, 24)
          TH.tween(f, { Position = H.wsBase[k] }, "panel", "out")
        end
      end
    end
    H.placeGo(S.pick == true and not H.wsOn)
  end

  -- 原来的部署界面（UI.lua）每次刷新都问一下：该显示部署页的时候机库盖上去
  local lastSig = nil
  function G.hangarSet(show)
    local want = show and G.hangarActive() and not (G.wtSpectating and G.wtSpectating())   -- C ⑮：观战的时候机库收起（WtCam.lua）
      and not (G.wtSpawnOn and G.wtSpawnOn())   -- 局内出击页（WtSpawn.lua，战雷的重生界面）开着：机库不出来
      and not (G.armoryOn and G.armoryOn())   -- 在武器测试场里（Armory.lua：人没出生，镜头是它的）
    if hangar.Visible ~= want then
      -- 出击（机库收起、人已经出生了）：镜头从机库一下切到战场——盖 0.1 秒黑再 0.25 秒淡开（UI.lua G.sceneFade；
      --   11-27「动画做出丝滑感」，顺便把进战场那一下的加载、阴影重画藏在黑里）。阵亡回机库 DeathFx 自己有淡黑淡开
      --   黑着等到镜头真到了车 / 飞机 / 船上（G.drive 可能比 S.alive 晚到），最多多等 0.8 秒（UI.lua 的 opt.ready）
      if hangar.Visible and not want and G.sceneFade and G.S and G.S.alive then
        G.sceneFade(0.1, 0.25, { ready = function() return G.drive ~= nil or G.fly ~= nil or G.sail ~= nil end })
      end
      hangar.Visible = want
      if want then H.enter() end   -- 顶栏、两边、底下各从自己那一边滑进来
      if Stage then
        shownKey, shownVeh = nil, nil
        if want then
          Stage.show(true)
        else
          -- 镜头已经有人接手了：开着主菜单（它自己的场景、视场角）一点不动；坐进了车 / 飞机、在观战只把视场角还回去
          local keep = nil
          if G.menuShown ~= nil and G.menuShown() == true then
            keep = "all"
          elseif G.drive ~= nil or G.fly ~= nil or (G.wtSpectating and G.wtSpectating()) or (G.armoryOn and G.armoryOn()) then
            keep = "type"
          end
          Stage.show(false, keep)
          Stage.put(nil)
        end
      end
      H.backdrop.Visible = not (Stage and Stage.active())   -- 厂房没搭起来：垫一块深色的底
      if want then
        refreshHangar()
        if Stage and Stage.intro then Stage.intro() end   -- 镜头从远处推近
      elseif closeTree then
        closeTree()
      end
    end
    if want then
      refreshMode()
      refreshTop()
      local S = G.S
      if S then
        local fmt = function(s) s = math.max(0, math.floor(s or 0)) return string.format("%d:%02d", s // 60, s % 60) end
        -- 这一局的账（SP、免费那一辆、出过几次）、战斗等级变了：卡片上的「免费 / SP / 备用 / 用完」跟着刷新
        local w = S.wt or {}
        local sig = table.concat({ tostring(S.phase), tostring(w.sp), tostring(w.free), tostring(w.paid), tostring(#(w.order or {})), tostring(workspace:GetAttribute("WtBr")), tostring(S.pick), tostring(S.queued) }, "|")
        if sig ~= lastSig then
          lastSig = sig
          refreshHangar()
        end
        local Q = S.queue
        local progress
        H.goBtn.Active = S.phase ~= "end"
        if S.phase == "end" then
          H.goT.Text = L("本局结算", "RESULTS")
          H.goSub.Text = L("下一局 ", "Next round ") .. fmt(S.left)
          H.phaseT.Text = L("下一局开放后可匹配", "Queue opens next round")
          H.goLook("off")
        elseif S.phase == "queue" or S.phase == "boot" then
          H.goT.Text = S.queued and L("取消匹配", "CANCEL") or L("加入战斗", "TO BATTLE")
          local status
          if S.phase == "boot" then
            if S.map then
              local k = math.clamp(S.progress or 0, 0, 1)
              status = L("生成地图 ", "Loading ") .. math.floor(k * 100) .. "%"
              H.phaseT.Text = S.queued and L("地图就绪后自动匹配", "Auto-queue when ready") or status
              if S.queued then progress = k end
            else
              local vote = S.vote
              status = L("选图中", "Voting")
              H.phaseT.Text = (S.queued and L("选图后自动匹配", "Auto-queue after vote") or L("点这里选择地图", "Click to select a map")) .. ((vote and vote.left) and ("   " .. fmt(vote.left)) or "")
            end
          elseif Q and Q.left ~= nil then
            local count = string.format("%d / %d", Q.n, Q.need)
            status = fmt(Q.left)
            if S.queued then
              H.phaseT.Text = count .. L(" 人，倒计时结束由人机补位", " players, bots fill the rest")
              progress = 1 - math.clamp(Q.left / math.max(1, Q.wait), 0, 1)
            else
              H.phaseT.Text = L("可加入  ", "Open  ") .. count .. "   " .. status
            end
          else
            status = L("匹配中", "Matching")
            H.phaseT.Text = S.queued and status or L("等待开战", "Ready")
          end
          if S.queued then
            local queuedIt = TT.get(S.queued)
            H.goSub.Text = status .. (queuedIt and ("   " .. nm(queuedIt)) or "")
            H.goLook("cancel")
          end
          H.brT.Visible = not S.queued
        else
          H.brT.Visible = true
          H.phaseT.Text = ((S.phase == "prep") and L("准备阶段 ", "Preparing ") or L("剩余时间 ", "Time left ")) .. fmt(S.left)
          H.goT.Text = S.pick and L("出击", "SPAWN") or L("加入战斗", "TO BATTLE")
        end
        H.terrain.Visible = S.phase ~= "boot" and workspace:GetAttribute("TerrainBusy") == true
        if H.terrain.Visible then
          local pct = math.clamp(math.floor(workspace:GetAttribute("TerrainPct") or 0), 0, 100)
          H.terrain.Text = L("地形载入", "Loading terrain") .. " " .. pct .. "%"
        end
        H.queueTrack.Visible = progress ~= nil
        if progress then H.queueFill.Size = UDim2.fromScale(progress, 1) end
        if H.leaveBtn then H.leaveBtn.Visible = S.pick == true and not H.wsOn end
        -- 局内选车：「出击」放到右下角（用户 11-26「出击的按钮放到右下角吧」，同战雷的出击页），和阵容卡一样高；不在局里放回顶栏正中
        --   整备开着时（H.wsOn）照旧放在顶栏正中：右下是整备的底部条
        H.placeGo(S.pick == true and not H.wsOn)
        if H.nats then H.nats.Visible = not S.pick end   -- 这一局里不能换系（阵容跟着这一局）
        -- 局内选车页没有「试驾」（同战雷的出击页；试驾审查 4：局内飞机卡按设计禁选，右边「试驾」还在、点了开的是选中的坦克）——
        --   「只看车」挪到最右边补上空位；局外、匹配中照旧
        if H.testBtn and H.testBtn.Visible == (S.pick == true) then
          H.testBtn.Visible = not S.pick
          H.armBtn.Visible = not S.pick   -- 局内（这一局算他的）不能去武器测试场，同试驾
          H.layoutMenu()
        end
        -- 用户 11-26「那个局内选车的界面别弄科技树了」：底下「科技树」那一条整条收起、开着的科技树关上（整备开着时也收着）
        if H.dock then H.dock.Visible = not S.pick and not H.wsOn end
        if S.pick and G.treeGui and G.treeGui.Visible and closeTree then closeTree() end
        -- 刚进这一局：阵容里先选中匹配时点的那一辆（服务器记的 pickPref）
        if S.pick and S.pickPref and H.lastPref ~= tostring(S.round) .. S.pickPref then
          H.lastPref = tostring(S.round) .. S.pickPref
          for i, k in ipairs(lineupOf(tree.nat)) do
            if k == S.pickPref and selSlot ~= i then
              selSlot = i
              refreshHangar()
            end
          end
        end
      end
    end
  end
  -- 厂房的镜头每帧摆（坐进车以后镜头归驾驶的）
  do
    -- G.preload：进图前先加载（TestLoad.lua，盖着加载画面）——镜头先摆到出生点让那一带铺起来，这几秒机库不摆镜头
    local function stepStage(dt)
      if Stage and hangar.Visible and not G.drive and not G.preload then Stage.step(dt or 0.016) end
    end
    if G.frameConn then G.frameConn("hangarStage", stepStage) else RunService.RenderStepped:Connect(stepStage) end
  end

  ---------------------------------------------------------------- 科技树（E 11-25 照用户发的截图重排：「全部按照这个风格做科技树」）
  --   盖在机库上的一个窗口（底下的出击阵容还看得见）：顶上「科技树 · 系名」、坦克 / 战机、自由研究点、关闭；左边一列国旗；
  --   中间按等级横着排（I 到 VII 一列一列往右），每列里按车种一行一行（主战坦克、第二条线、轻型 / 歼击车、步兵战车、自行防空），同一行前后连线（前置）；
  --   还没开的等级整列盖一层：一把锁 +「再研究 N 辆 X 级车」+ 进度；卡片：车种、战斗等级、车的侧面剪影、名字、研究进度；
  --   点一张卡片：右边出详情（研究 / 购买 / 放进阵容 / 试驾 / 资料卡）
  -- 12-27：窗口框、图标、钢板换成 UiKit；放在主页那一层（ui：矮窗口整体放大），同一列同一级的车上下排、不用左右滚
  local panel = frame(ui, UDim2.new(1, -2 * M0, 1, -300), UDim2.fromOffset(M0, 74), nil, 1)
  panel.Name = "TechTree"
  panel.Visible = false
  panel.ZIndex = 5
  panel.Active = true   -- 挡住底下的拖动（转车）
  G.treeGui = panel   -- 测试用
  local HEAD_H = 46
  local view = { nat = tree.nat, branch = "ground", sel = nil }
  local fu = K.frameUp(panel, { title = "", close = function() closeTree() end, h = HEAD_H })
  local tFlag = frame(fu.head, UDim2.fromOffset(32, 21), UDim2.new(0, 14, 0.5, -10), TH.C.BG, 0)
  tFlag.Name, tFlag.ZIndex = "TreeFlag", 2
  local tTitle = fu.title
  tTitle.Position, tTitle.Size = UDim2.fromOffset(58, 0), UDim2.new(0, 130, 1, 0)
  -- 坦克 / 战机 / 直升机三棵树：兵种图标 + 字，下面一道琥珀线滑过去
  local tBr = frame(fu.head, UDim2.new(0, 420, 1, 0), UDim2.fromOffset(mobile and 150 or 196, 0), nil, 1)
  tBr.ZIndex = 2
  local TABW = mobile and 104 or 128
  local tabs, tabLine = {}, frame(tBr, UDim2.fromOffset(TABW - 20, 2), UDim2.new(0, 10, 1, -2), AMBER, 0)
  tabLine.ZIndex = 4
  local refreshTree, pickSel
  for i, br in ipairs(TT.BRANCHES) do
    local B0 = TT.BRANCH[br]
    local b, bp = K.button(tBr, { name = "Br_" .. br, text = G.L(B0.name, B0.en), ts = TH.S.body, align = "center", kind = "tab", size = UDim2.new(0, TABW, 1, -2), pos = UDim2.fromOffset((i - 1) * TABW, 0), skin = { r = 0 }, mark = false,
      onClick = function()
        if view.branch == br then return end
        view.branch, view.sel = br, nil
        pickSel()
        refreshTree(true)
      end })
    tabs[br] = { b = b, set = bp.set, i = i }
  end
  -- 自由研究点
  local freeIc = K.icon(fu.head, "research", 16, DIM, true, 2)
  freeIc.AnchorPoint = Vector2.new(1, 0.5)
  local freeT = K.text(fu.head, "", TH.S.small, DIM, UDim2.new(0, 260, 1, 0), UDim2.new(1, -314, 0, 0), Enum.TextXAlignment.Right, "num")
  freeT.Name = "FreeRp"
  local DETAIL_W = mobile and 220 or 300
  -- 列头（车种）：不跟着滚
  local heads = frame(panel, UDim2.new(1, -(DETAIL_W + 28), 0, 28), UDim2.fromOffset(12, HEAD_H + 2), nil, 1)
  heads.Name = "Heads"
  local scroll = K.scroll(panel, "Grid", UDim2.new(1, -(DETAIL_W + 28), 1, -(HEAD_H + 40)), UDim2.fromOffset(12, HEAD_H + 32))
  local detail = frame(panel, UDim2.new(0, DETAIL_W, 1, -(HEAD_H + 16)), UDim2.new(1, -DETAIL_W - 8, 0, HEAD_H + 8), nil, 1)
  detail.Name = "Detail"
  K.skin(detail, "well", { hi = false, t = 0.18, line = Color3.new(1, 1, 1), lineT = 0.9 })
  local dBody = frame(detail, UDim2.fromScale(1, 1), nil, nil, 1)   -- 里面的东西（换车时整个重画）
  -- 窗口放哪：顶栏下面、底下「科技树」那一条上面（窗口大小变了、顶栏高度变了都重算）
  local function treeHome()
    local topY = H.TY + H.TH + 12
    return UDim2.fromOffset(M0, topY), UDim2.new(1, -2 * M0, 1, -(topY + H.winBottom)), (H.uvh or 720) - topY - H.winBottom
  end
  local function treeShown(on)   -- 开着科技树：底下的「科技树」把手亮着、箭头朝下，机库中间那一层（乘员、选中的车）让开（整备开着时也让开）
    H.mid.Visible = not on and not H.wsOn
    if H.match and not H.wsOn then H.match.Visible = not on end   -- 「这一局」那块正好在科技树抬头后面：开着时收起
    H.treeOpen = on
    for _, b in ipairs(H.bays or {}) do if b.Parent then b.Visible = on or (G.S ~= nil and G.S.pick == true) end end   -- 阵容卡片的等级底色：科技树开着、局内选车时画
    H.treeLit(on)
  end
  -- 关上：原来一下子没了（打开是从下往上滑出来的）——现在先把机库排好，再往下滑出去（Theme.T.out 0.18 秒、Quart Out：docs/style.md
  --   「界面不用 In」）、滑完再藏（11-27「动画做出丝滑感」；先排机库再开始滑：排机库那一帧卡一下不会吃掉动画的开头）。滑的时候又点开：停下来滑回去。
  --   开、关都滑出屏幕（原来只挪 520，16:10 的屏上还剩一两百像素的面板盖着阵容卡，到头「啪」一下没了）
  local TSc = game:GetService("TweenService")
  local SLIDE_OUT = TweenInfo.new((TH.T and TH.T.out) or 0.18, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
  local function offScreen() return UDim2.fromOffset(0, (H.uvh or 720) - (H.TY + H.TH + 12) + 8) end
  local closing, closeTok, panelHome = false, 0, nil
  H.treeClosing = function() return closing end
  closeTree = function()
    if not panel.Visible or closing then return end
    treeShown(false)
    if hangar.Visible then refreshHangar() end
    if (G.reducedMotion and G.reducedMotion()) or not panelHome or not hangar.Visible then
      panel.Visible = false
      return
    end
    closing = true
    closeTok += 1
    local tok = closeTok
    pcall(function() TSc:Create(panel, SLIDE_OUT, { Position = panelHome + offScreen() }):Play() end)
    task.delay(SLIDE_OUT.Time, function()
      if closeTok ~= tok or not closing then return end
      closing = false
      panel.Visible = false
      panel.Position = panelHome
    end)
  end
  H.closeTree = closeTree

  local function status(it)
    if TT.owned(tree, it.key) then return "own" end
    if TT.researched(tree, it.key) then return "res" end
    if tree.cur[it.nat .. ":" .. it.branch] == it.key then return "cur" end
    if TT.canResearch(tree, it.key) then return "can" end
    return "lock"
  end
  ---------------------------------------------------------------- 改装：每辆车自己的一棵改装树（12-04，ModTree.lua：画法同下面的载具科技树）
  local function openMods(it)
    if G.openMods then G.openMods(it) end
  end

  ---------------------------------------------------------------- 资料卡、装甲查看器（详情里「资料卡」）：左边 3D 车模按装甲厚度上色（拖动转、滚轮缩放），
  --   右边性能：极速、炮塔转速 / 俯仰、各处装甲（动能 / 破甲毫米）、主炮每种弹的初速和 0 / 500 / 1000 / 2000 米穿深；飞机写速度、挂载
  local IW, IH = mobile and 940 or 1120, mobile and 470 or 632
  local infoP, iCard = K.dialog(root, "Info", IW, IH)
  G.infoGui = infoP   -- 测试用
  H.addDialog(iCard, IW, IH)
  local iFu = K.frameUp(iCard, { icon = "info", title = "", sub = "", close = function() infoP.Visible = false end })
  local iTitle, iSub = iFu.title, iFu.sub
  local _, iRank = K.chip(iFu.head, "", UDim2.fromOffset(42, 22), UDim2.new(1, -108, 0.5, 0), nil, Vector2.new(1, 0.5))
  local _, iBr = K.chip(iFu.head, "", UDim2.fromOffset(48, 22), UDim2.new(1, -56, 0.5, 0), nil, Vector2.new(1, 0.5))
  local iBay = frame(iCard, UDim2.new(0.56, -24, 1, -128), UDim2.fromOffset(16, 60), nil, 1)
  iBay.ClipsDescendants = true
  K.skin(iBay, "well", { hi = false, t = 0.05, line = Color3.new(1, 1, 1), lineT = 0.9 })
  K.pool(iBay, UDim2.fromScale(1.05, 1.2), UDim2.fromScale(0.5, 0.56), RGB(206, 214, 216), 0.78, 0)
  local vp = Instance.new("ViewportFrame")
  vp.Name = "ArmorView"
  vp.Size, vp.Position = UDim2.fromScale(1, 1), UDim2.new()
  vp.BackgroundTransparency, vp.BorderSizePixel = 1, 0
  vp.Ambient, vp.LightColor, vp.LightDirection = RGB(106, 109, 112), RGB(150, 147, 140), Vector3.new(-0.45, -1, -0.55)
  vp.Parent = iBay
  local vcam = Instance.new("Camera")
  vcam.FieldOfView = 38
  vcam.Parent = vp
  vp.CurrentCamera = vcam
  -- 图例：装甲厚度 → 颜色
  --   12-04：最薄的两档原来是蓝、青（界面不用蓝：docs/style.md），最厚一档是品红——换成灰绿、淡绿……深红，一条由浅到深的色带
  --   12-27：整条压暗、去荧光（像涂在钢板上的标色）
  local RAMP = { { 15, RGB(122, 126, 124) }, { 40, RGB(112, 134, 112) }, { 80, RGB(104, 136, 78) }, { 150, RGB(168, 152, 70) },
    { 300, RGB(190, 118, 52) }, { 600, RGB(168, 66, 46) }, { 1e9, RGB(112, 34, 34) } }
  local function rampCol(mm)
    for _, r in ipairs(RAMP) do if mm <= r[1] then return r[2] end end
    return RAMP[#RAMP][2]
  end
  local legend = frame(iCard, UDim2.new(0.56, -24, 0, 44), UDim2.new(0, 16, 1, -56), nil, 1)
  K.text(legend, L("装甲厚度  毫米", "Armor thickness  mm"), TH.S.tiny, DIM, UDim2.new(1, 0, 0, 16), UDim2.fromOffset(0, 0))
  for i, r in ipairs(RAMP) do
    frame(legend, UDim2.new(1 / #RAMP, -1, 0, 7), UDim2.new((i - 1) / #RAMP, 0, 0, 19), r[2], 0)
    K.text(legend, (i < #RAMP) and ("≤ " .. r[1]) or "> 600", TH.S.tiny, DIM, UDim2.new(1 / #RAMP, -1, 0, 16), UDim2.new((i - 1) / #RAMP, 0, 0, 28), nil, "num")
  end
  -- 按哪一种弹看：车模左上角两个连着的键
  local keBtn, keP = K.button(iBay, { name = "KE", text = L("对动能弹", "vs KE"), ts = TH.S.small, align = "center", kind = "btn", size = UDim2.fromOffset(104, 28), pos = UDim2.fromOffset(10, 10), z = 3 })
  local ceBtn, ceP = K.button(iBay, { name = "CE", text = L("对破甲弹", "vs HEAT"), ts = TH.S.small, align = "center", kind = "btn", size = UDim2.fromOffset(104, 28), pos = UDim2.fromOffset(116, 10), z = 3 })
  local stats = K.scroll(iCard, "Stats", UDim2.new(0.44, -24, 1, -74), UDim2.new(0.56, 8, 0, 60))
  local av = { yaw = math.pi - 0.75, pitch = 0.32, dist = 40, ce = false, it = nil, drag = false }
  -- 一块零件在哪一区：炮塔 / 炮的按炮塔的长宽分正面、侧面（前半截 sf）、后面、顶上；车体按车长车宽分；底下的悬挂、轮子不算
  local function zoneOf(d, tp, grp, pos)
    if grp == "wheel" or grp == "seg" then return nil end
    if grp == "gun" then return "tur", "f" end
    if grp == "turret" or grp == "rws" or grp == "rwg" or grp == "kit" or grp == "aps" then
      local ts = (d.turret and d.turret.size) or Vector3.new(7, 2, 7)
      local tz, tx = (pos.Z - tp.Z) / math.max(ts.Z / 2, 0.5), (pos.X - tp.X) / math.max(ts.X / 2, 0.5)
      if tz < -0.4 then return "tur", "f" elseif tz > 0.55 then return "tur", "r" elseif math.abs(tx) > 0.6 then return "tur", (tz < 0) and "sf" or "s" end
      return "tur", "t"
    end
    if pos.Y < (d.clear or 1) + 0.6 then return nil end
    local nz, nx = pos.Z / math.max((d.L or 20) / 2, 0.5), pos.X / math.max((d.W or 10) / 2, 0.5)
    if nz < -0.55 then return "hull", "f" elseif nz > 0.6 then return "hull", "r" elseif math.abs(nx) > 0.72 then return "hull", "s" end
    return "hull", "t"
  end
  local function armorMM(prof, zone, face, ce)
    local z = prof[zone] or prof.hull
    local f = z and (z[face] or ((face == "sf") and z.s) or z.f)
    return f and f[ce and 2 or 1] or nil
  end
  local function clearView()
    for _, c in ipairs(vp:GetChildren()) do if c ~= vcam then c:Destroy() end end
  end
  local function buildView(it)
    clearView()
    av.wm, av.hl = nil, nil
    local d = VD.get(it.play)
    if not d then   -- 飞机：只看外形
      local AD2 = AD.get(it.play)
      local okA, AM = pcall(function() return require(script.Parent:WaitForChild("AirModels", 2)) end)
      if AD2 and okA and AM then
        local okB, M = pcall(AM.build, AD2, "atk", (airLoad(it)) or AD.presetLoad(AD2))   -- 挂着存的那套（整备）
        if okB and M and M.model then
          pcall(AM.pose, M, CFrame.new(), { gear = 1, thr = 0 }, os.clock())
          M.model.Parent = vp
          av.d = { L = (AD2.hitbox and AD2.hitbox.Z) or 50, W = (AD2.hitbox and AD2.hitbox.X) or 40, H = (AD2.hitbox and AD2.hitbox.Y) or 12 }
          av.dist = math.max(av.d.L, av.d.W) * 1.6
        end
      end
      return
    end
    local okB, M = pcall(VM.build, d, "atk", nil, TT.paint(it))
    if not okB or not M then return end
    local tp = VM.pose(M, d)
    local prof = WD.prof(d)
    for _, x in ipairs(M.parts) do
      local p, grp = x[1], x[2]
      if p:IsA("BasePart") then
        for _, c in ipairs(p:GetChildren()) do
          if c:IsA("SurfaceAppearance") or c:IsA("Decal") or c:IsA("Texture") or c:IsA("ParticleEmitter") or c:IsA("Light") then c:Destroy() end
        end
        pcall(function() p.TextureID = "" end)
        p.Material = Enum.Material.SmoothPlastic
        local zone, face = zoneOf(d, tp, grp, p.CFrame.Position)
        local mm = zone and armorMM(prof, zone, face, av.ce)
        p.Color = mm and rampCol(mm) or RGB(64, 66, 70)
      end
    end
    -- 鼠标指哪显示那一块的厚度（用户 11-28 夜「载具各个面也要鼠标光标点哪显示那一块的厚度 根据公开资料做」）：
    --   车模放进 WorldModel（ViewportFrame 里打射线要它），每块都能打到
    local wm = Instance.new("WorldModel")
    wm.Name = "ArmorWorld"
    wm.Parent = vp
    for _, q in ipairs(M.model:GetDescendants()) do
      if q:IsA("BasePart") then q.CanQuery = true end
    end
    M.model.Parent = wm
    av.wm = wm
    av.hl = nil
    av.d = d
    -- 取景：连炮管一起装下（不只按车体长宽）。先按现在这个角度投影量，再保证转到侧面也不出框
    local x0, y0, z0, x1, y1, z1 = 1e9, 1e9, 1e9, -1e9, -1e9, -1e9
    for _, q in ipairs(M.model:GetDescendants()) do
      if q:IsA("BasePart") and q.Transparency < 0.95 then
        local p, s = q.CFrame, q.Size / 2
        for i = 0, 7 do
          local c = p * Vector3.new((i % 2 == 0) and s.X or -s.X, (i % 4 < 2) and s.Y or -s.Y, (i < 4) and s.Z or -s.Z)
          x0, y0, z0 = math.min(x0, c.X), math.min(y0, c.Y), math.min(z0, c.Z)
          x1, y1, z1 = math.max(x1, c.X), math.max(y1, c.Y), math.max(z1, c.Z)
        end
      end
    end
    if x1 < x0 then x0, y0, z0, x1, y1, z1 = -5, 0, -10, 5, 6, 10 end
    av.c = Vector3.new((x0 + x1) / 2, y0 + (y1 - y0) * 0.45, (z0 + z1) / 2)
    local as = vp.AbsoluteSize
    local tanV = math.tan(math.rad(vcam.FieldOfView / 2))
    local tanH = tanV * ((as.Y > 1) and as.X / as.Y or 1.3)
    local cp = math.cos(av.pitch)
    local dir = Vector3.new(math.sin(av.yaw) * cp, math.sin(av.pitch), math.cos(av.yaw) * cp)
    local rt = dir:Cross(Vector3.new(0, 1, 0)).Unit
    local up = rt:Cross(dir).Unit
    local need = math.max(x1 - x0, z1 - z0) / 2 / (tanH * 0.94)
    for i = 0, 7 do
      local q = Vector3.new((i % 2 == 0) and x0 or x1, (i % 4 < 2) and y0 or y1, (i < 4) and z0 or z1) - av.c
      need = math.max(need, math.abs(q:Dot(rt)) / (tanH * 0.92) + q:Dot(dir), math.abs(q:Dot(up)) / (tanV * 0.86) + q:Dot(dir))
    end
    av.dist = need
  end
  -- 指着的那一块：名字（车体首上 / 首下、炮塔正面 / 炮盾 / 炮塔座圈……）、装甲（毫米，对动能弹 / 破甲弹，按资料卡上的数）、
  --   从这个角度打过去的入射角、等效厚度——同实战判定（WtDamage.where / armor / effective：服务器 Wt.lua、准星穿深指示一样的算法）
  local tip = frame(iCard, UDim2.fromOffset(270, 74), nil, nil, 1)
  tip.Name = "ArmorTip"
  tip.Visible = false
  tip.ZIndex = 20
  K.back(tip, "panel", { t = 0, spread = 18 })
  local tip1 = K.text(tip, "", TH.S.body, WHITE, UDim2.new(1, -20, 0, 20), UDim2.fromOffset(10, 6))
  tip1.Name = "Plate"
  local tip2 = K.text(tip, "", TH.S.body, GOLD, UDim2.new(1, -20, 0, 20), UDim2.fromOffset(10, 27), nil, "num")
  tip2.Name = "Mm"
  local tip3 = K.text(tip, "", TH.S.small, DIM, UDim2.new(1, -20, 0, 18), UDim2.fromOffset(10, 49), nil, "num")
  tip3.Name = "Eff"
  -- 12-01（真外形，WtDamage.hitPlate）：板的名字按打着的那块真板子（Lang 的 wt.pl.<名>：首上 / 首下 / 炮塔正面 / 炮盾 / 座圈 / 车长塔 / 侧面（履带）……）
  local function plateName(label)
    local k = "wt.pl." .. tostring(label)
    local s = G.T and G.T(k)
    return (s and s ~= k) and s or tostring(label)
  end
  local function unHl()
    if av.hl and av.hl.p and av.hl.p.Parent then av.hl.p.Color = av.hl.c end
    av.hl = nil
  end
  local hpT = {}   -- hitPlate 的结果表（每帧复用）
  local function hoverArmor()
    local d = av.wm and av.d
    if not d or av.drag or not d.id then tip.Visible = false unHl() return end
    local m = UIS:GetMouseLocation()
    local ap, as = vp.AbsolutePosition, vp.AbsoluteSize
    local rx, ry = m.X - ap.X, m.Y - ap.Y
    if as.Y < 2 or rx < 0 or ry < 0 or rx > as.X or ry > as.Y then tip.Visible = false unHl() return end
    local tanY = math.tan(math.rad(vcam.FieldOfView) / 2)
    local dirC = Vector3.new(((rx / as.X) * 2 - 1) * tanY * as.X / as.Y, (1 - (ry / as.Y) * 2) * tanY, -1).Unit
    local dir = vcam.CFrame:VectorToWorldSpace(dirC)
    -- 鼠标那条线打在哪块装甲板上：同实战判定（服务器 Wt.lua、准星的穿深指示都按 WtDamage.hitPlate；查看器里的车摆在原点、炮塔朝前，就是车的底座系）；
    --   车模只拿来提亮指着的那一块
    local t = av.ce and "ce" or "ke"
    local H = WD.hitPlate(d, 0, vcam.CFrame.Position, dir, 2000, t, nil, hpT)
    if not H then tip.Visible = false unHl() return end
    local res = av.wm:Raycast(vcam.CFrame.Position, dir * 2000)
    local part = res and res.Instance
    local mm = math.floor(H.mm + 0.5)
    local ang = H.ang
    local eff = math.floor(H.eff + 0.5)
    tip1.Text = plateName(H.label)
    tip2.Text = L("装甲 ", "Armor ") .. mm .. L(" 毫米", " mm") .. "    " .. ((t == "ce") and L("对破甲弹", "vs HEAT") or L("对动能弹", "vs KE"))
    local est = ""
    -- 12-06：原来后面跟「 · 按同类车估算」「 · 座圈厚度是估的」——开发备注，不写
    tip3.Text = L("入射角 ", "Angle ") .. math.floor(ang + 0.5) .. "°    " .. L("等效 ", "effective ") .. eff .. L(" 毫米", " mm")
      .. (H.trk and ((G.T and G.T("wt.plTrk")) or "") or "") .. est
    av.tip = { zone = H.zone, face = H.face, weak = H.weak, mm = mm, ang = ang, eff = eff, label = H.label, theta = H.theta, trk = H.trk }   -- 测试用
    local cp = iCard.AbsolutePosition
    local k = math.max((iCard.AbsoluteSize.X) / IW, 0.05)   -- 屏幕像素 ÷ 它 = 窗口自己的坐标（整套界面有缩放）
    local x = math.clamp((m.X - cp.X) / k + 16, 0, IW - 276)
    local y = math.clamp((m.Y - cp.Y) / k + 14, 0, IH - 80)
    tip.Position = UDim2.fromOffset(x, y)
    tip.Visible = true
    if not part then
      unHl()
    elseif not (av.hl and av.hl.p == part) then
      unHl()
      av.hl = { p = part, c = part.Color }
      part.Color = part.Color:Lerp(Color3.new(1, 1, 1), 0.45)
    end
  end
  G.armorHover = function() hoverArmor() return av.tip, tip end   -- 测试用
  local function placeCam()
    local d = av.d
    if not d then return end
    local c = av.c or Vector3.new(0, (d.H or 6) * 0.45, 0)
    local cp = math.cos(av.pitch)
    local dir = Vector3.new(math.sin(av.yaw) * cp, math.sin(av.pitch), math.cos(av.yaw) * cp)
    vcam.CFrame = CFrame.lookAt(c + dir * av.dist, c)
  end
  vp.InputBegan:Connect(function(io)
    if io.UserInputType == Enum.UserInputType.MouseButton1 or io.UserInputType == Enum.UserInputType.Touch then av.drag = true end
  end)
  vp.InputEnded:Connect(function(io)
    if io.UserInputType == Enum.UserInputType.MouseButton1 or io.UserInputType == Enum.UserInputType.Touch then av.drag = false end
  end)
  vp.InputChanged:Connect(function(io)
    if io.UserInputType == Enum.UserInputType.MouseWheel then
      av.dist = math.clamp(av.dist * (1 - 0.1 * io.Position.Z), 8, 400)
    elseif av.drag and (io.UserInputType == Enum.UserInputType.MouseMovement or io.UserInputType == Enum.UserInputType.Touch) then
      av.yaw -= io.Delta.X * 0.01
      av.pitch = math.clamp(av.pitch + io.Delta.Y * 0.008, -0.2, 1.3)
    end
  end)
  -- 松开鼠标时指针已经拖出了视口（视口自己的 InputEnded 收不到）：在全局也认一下，别卡在拖动状态
  UIS.InputEnded:Connect(function(io)
    if io.UserInputType == Enum.UserInputType.MouseButton1 or io.UserInputType == Enum.UserInputType.Touch then av.drag = false end
  end)
  RunService.RenderStepped:Connect(function()
    if not infoP.Visible then return end
    -- 不再自己慢慢转（用户 11-27「这里面飞机不要自动旋转了 改为鼠标拖动旋转吧」）：左键 / 手指拖动转、滚轮缩放
    placeCam()
    hoverArmor()
  end)
  -- 资料卡右边写什么：一行一项 { 种类, … }：
  --   h 小标题（图标、字）· s 带条的一行（图标、名字、值、0～1）· kv 名字……值 · a3 装甲表（部位、动能、破甲）· w 武器名 · am 弹（名字、初速、四个距离的穿深）· t 一行字
  local function statRows(it)
    local rows = {}
    local function add(...) table.insert(rows, { ... }) end
    local function T2(k) return G.T and G.T(k) or k end
    -- 12-06：原来这里写「还没有自己的模型：…暂用 …」「模型暂用同族的 …（性能是本车的）」——开发备注，不写
    local d = VD.get(it.play)
    if d then
      add("h", "speed", L("机动", "Mobility"))
      local v = math.floor((d.speed or 0) / 2.8 * 3.6 + 0.5)
      add("s", nil, L("公路极速", "Top speed"), v .. " km/h", v / 80)
      if d.turret then
        local el = d.turret.elev
        local arc = d.turret.arc   -- 没有炮塔的车（SU-100 这类）：写炮的方向射界
        if arc then add("kv", L("方向射界", "Traverse"), "−" .. -arc[1] .. "° / +" .. arc[2] .. "°") else add("kv", L("炮塔转速", "Turret traverse"), (d.turret.trav or 0) .. " °/s") end
        if el then add("kv", L("俯仰", "Elevation"), el[1] .. "° / +" .. el[2] .. "°") end
      end
      local prof = WD.prof(d)
      add("h", "armor", L("装甲  毫米", "Armor  mm"))
      add("a3", "", L("动能弹", "KE"), L("破甲弹", "HEAT"), true)
      for _, f in ipairs({ { "tur", "f", L("炮塔正面", "Turret front") }, { "tur", "s", L("炮塔侧面", "Turret side") }, { "tur", "r", L("炮塔后面", "Turret rear") },
        { "hull", "f", L("车体正面", "Hull front") }, { "hull", "s", L("车体侧面", "Hull side") }, { "hull", "r", L("车体后面", "Hull rear") }, { "hull", "t", L("顶上", "Roof") } }) do
        local z = prof[f[1]]
        local a = z and z[f[2]]
        if a then add("a3", f[3], tostring(a[1]), tostring(a[2])) end
      end
      for _, wid in ipairs(d.weapons or {}) do
        table.insert(rows, { "w", T2("vw." .. wid), nil })
        local head = rows[#rows]
        local first = true
        for _, k in ipairs(BAL.gunList(wid, d.id) or {}) do
          local a, pa = BAL.AMMO[k], WD.AMMO[k]
          if a then
            if first then
              first = false
              head[3] = L("穿深  毫米", "Penetration  mm")
              add("am", L("弹种", "Round"), L("初速", "Velocity"), { "10 m", "500 m", "1000 m", "2000 m" }, true)
            end
            local pens = {}
            for _, m in ipairs({ 10, 500, 1000, 2000 }) do
              table.insert(pens, tostring(pa and math.floor(WD.pen({ ammo = k }, m) + 0.5) or 0))
            end
            local kd = BAL.kindOf and BAL.kindOf(k)   -- 弹种按语言写（用户 11-28）
            add("am", ((BAL.desig and BAL.desig(k)) or a.name or k) .. (kd and (" " .. T2("ammo.t." .. kd)) or ""), tostring(a.v0 or 0), pens)
          end
        end
      end
    else
      local a = AD.get(it.play, it.key)
      if a then
        local k = 3.6 / (AD.M or 2.8)
        add("h", "speed", L("性能", "Performance"))
        local heli = it.branch == "heli"
        if a.vMax then add("s", nil, L("最大速度", "Max speed"), fmtNum(a.vMax * k + 0.5) .. " km/h", a.vMax * k / (heli and 380 or 2700)) end
        if a.vMil then add("s", nil, L("军推速度", "Military thrust"), fmtNum(a.vMil * k + 0.5) .. " km/h", a.vMil * k / 1700) end
        if a.stall then add("kv", L("失速速度", "Stall speed"), math.floor(a.stall * k + 0.5) .. " km/h") end
        -- 飞行物理（用户 11-26 晚「每个飞机要有不同的参数」）：这一型（科技树的版本）自己的重量、推力、翼面积、升力、阻力、过载、失速迎角、
        --   转动惯量、静稳定、操纵方式；下面的转弯是按这些量用能量机动公式算的（1000 米、一半内油 + 两枚中距弹）
        local D = FM and a.kind == "jet" and (FM.get(a.id, it.key) or FM.get(a.like or ""))
        if D then
          local c = FM.card(D)
          local dg = 180 / math.pi
          -- 12-06 用户「现在的文字和ui ai感强」：原来这里列一整页气动参数（升力 / 阻力系数、转动惯量、静稳定裕度……）——战雷的资料卡只写玩家用得上的几项
          add("h", "swap", L("飞行性能", "Flight performance"))
          add("s", nil, L("推重比", "Thrust-to-weight"), string.format("%.2f", c.tw), c.tw / 1.4)
          add("s", nil, L("持续转弯", "Sustained turn"), string.format("%.1f °/s", c.str * dg), c.str * dg / 24)
          add("s", nil, L("瞬时转弯", "Instant turn"), string.format("%.1f °/s", c.itr * dg), c.itr * dg / 34)
          add("kv", L("最大过载", "Max G"), "+" .. D.nzP .. " g")
          add("kv", L("最大滚转", "Roll rate"), D.pmax .. " °/s")
        end
        -- 当前挂载（整备里存的那套，没存过是第一套预设）：武器、内油；外挂重量、阻力增量用飞行物理同一套算（FlightModel.loadout）
        local cl, cpk, cf = airLoad(it)
        -- 雷达（Radars.lua，按科技树的版本取：F-16A 是 APG-66、苏-30SM 是 N011M；没有的写「没有对空雷达」）
        --   前面几行写这一型自己的 RCS（用户 11-28「引入一下rcs这个概念」；12-08「挂导弹要能影响隐身 你把rcs做的细节一点」→ Rcs.lua）：
        --   干净构型平视的迎头 / 侧面 / 尾后、迎头被发现的距离（对 5 m² 的普通战斗机）、挂着当前这套时迎头多大、被发现的距离远几倍
        local rc = nil
        if AD.Rcs then
          local okR, sm = pcall(function()
            local RCm = AD.Rcs
            local s0 = RCm.summary(RCm.build(a, { key = it.key, W = AD.W }))
            if cl then s0.load = RCm.summary(RCm.build(a, { key = it.key, load = cl, W = AD.W })).front end
            return s0
          end)
          rc = okR and sm or nil
        end
        do
          local r = AD.radarOf(a.id, it.key)
          add("h", "radar", L("雷达", "Radar"))
          if r then
            local function km(g) return string.format("%.0f", g / AD.Radars.M / 1000) end
            local rn = zh and r.name or (r.en or r.name)
            add("kv", L("型号", "Type"), (rn:gsub("（[^）]*）", ""):gsub(" ?%([^%)]*%)", "")))
            local arr = T2("rd.arr." .. r.arr)
            if not string.find(rn, arr, 1, true) then add("kv", L("天线", "Antenna"), arr) end   -- 型号里已经写了就不再写一遍
            add("kv", L("搜索距离", "Search range"), km(r.range) .. " km")
            add("kv", L("锁定距离", "Lock range"), km(r.lock) .. " km")
            add("kv", L("扫描方位", "Azimuth"), "±" .. r.az .. "°")
            add("kv", L("扫描俯仰", "Elevation"), "−" .. math.abs(r.elD) .. "° / +" .. r.elU .. "°")
            if (r.tws or 0) > 0 then add("kv", L("同时跟踪 / 攻击", "Tracks / engages"), r.tws .. " / " .. (r.eng or 1)) end
            add("kv", L("敌我识别", "IFF"), r.iff and L("有", "Yes") or L("无", "No"))
          else
            add("t", T2("tech.radar.none"))
          end
          if rc and rc.front then
            local f = AD.Radars.fmtSig
            add("h", "eye", L("雷达反射截面  m²", "Radar cross-section  m²"))
            add("kv", L("迎头", "Front"), f(rc.front))
            if rc.side then add("kv", L("侧面", "Side"), f(rc.side)) end
            if rc.rear then add("kv", L("尾后", "Rear"), f(rc.rear)) end
            if rc.load and math.abs(rc.load - rc.front) > rc.front * 0.05 then add("kv", L("带挂载迎头", "Front, loaded"), f(rc.load)) end
          end
        end
        local pName = cpk and T2("preset." .. cpk) or nil
        add("h", "ammo", L("当前挂载", "Current loadout") .. ((pName and pName ~= "preset." .. cpk) and ("    " .. pName) or ""))
        local okG, list = pcall(AD.groups, a, cl or AD.presetLoad(a))
        for _, wid in ipairs(okG and list or {}) do add("t", T2("aw." .. wid)) end
        if FM and FM.loadout and cl then
          local okL, Lo = pcall(FM.loadout, a, cl, cf, { key = it.key, AD = AD })
          if okL and Lo then
            add("kv", L("内油", "Internal fuel"), math.floor(cf * 100 + 0.5) .. "%")
            add("kv", L("外挂重量", "Stores weight"), fmtNum(Lo.ext + 0.5) .. " kg")
          end
        end
      end
    end
    -- 这辆车现在的改装（买下了才有）
    local md = tree.mods and tree.mods[it.key]
    if TT.owned(tree, it.key) then
      local nDone, nAll = WM.count(it, md and md.done)
      add("h", "mods", L("改装", "Modifications"))
      add("s", nil, L("已装", "Installed"), nDone .. " / " .. nAll, nDone / math.max(nAll, 1))
    end
    return rows
  end
  local function refreshInfo()
    local it = av.it
    if not it then return end
    iTitle.Text = nm(it)
    iSub.Text = clsName(it) .. "    " .. G.L(TT.NAT[it.nat].name, TT.NAT[it.nat].en)
    iRank.Text, iBr.Text = TT.RANKS[it.rank].roman, TT.brText(it.br)
    local gnd = VD.get(it.play) ~= nil
    keBtn.Visible, ceBtn.Visible, legend.Visible = gnd, gnd, gnd   -- 飞机没有分区装甲：只看外形
    iBay.Size = UDim2.new(0.56, -24, 1, gnd and -128 or -76)
    keP.set(not av.ce)
    ceP.set(av.ce)
    buildView(it)
    clear(stats)
    local y, W = 0, math.floor(IW * 0.44) - 24 - 12
    local R, CN = Enum.TextXAlignment.Right, "num"
    for _, r in ipairs(statRows(it)) do
      local k = r[1]
      if k == "h" then
        y += (y > 0) and 10 or 0
        K.section(stats, r[2], r[3], UDim2.fromOffset(0, y), UDim2.fromOffset(W, 22))
        y += 27
      elseif k == "s" then
        local row, set = K.stat(stats, r[2], r[3], y, 0)
        row.Size = UDim2.fromOffset(W, 30)
        set(r[4], r[5], true)
        y += 33
      elseif k == "kv" then
        K.text(stats, r[2], TH.S.small, DIM, UDim2.fromOffset(W * 0.6, 20), UDim2.fromOffset(0, y))
        K.text(stats, r[3], TH.S.body, TH.C.TEXT, UDim2.fromOffset(W * 0.5, 20), UDim2.fromOffset(W * 0.5, y), R, CN)
        y += 24
      elseif k == "a3" then
        local hd = r[5]
        if not hd and (math.floor(y / 22) % 2 == 0) then frame(stats, UDim2.fromOffset(W, 22), UDim2.fromOffset(0, y), Color3.new(1, 1, 1), 0.97) end
        K.text(stats, r[2], TH.S.small, DIM, UDim2.fromOffset(W - 170, 22), UDim2.fromOffset(6, y))
        K.text(stats, r[3], hd and TH.S.tiny or TH.S.body, hd and FAINT or TH.C.TEXT, UDim2.fromOffset(80, 22), UDim2.fromOffset(W - 172, y), R, CN)
        K.text(stats, r[4], hd and TH.S.tiny or TH.S.body, hd and FAINT or TH.C.TEXT, UDim2.fromOffset(80, 22), UDim2.fromOffset(W - 86, y), R, CN)
        y += hd and 18 or 22
      elseif k == "w" then
        y += 10
        K.section(stats, "gun", r[2], UDim2.fromOffset(0, y), UDim2.fromOffset(W, 22), nil, r[3])
        y += 25
      elseif k == "am" then
        local hd = r[5]
        local cw = 46
        local x0 = W - 4 * cw - 6
        if not hd and (math.floor(y / 22) % 2 == 0) then frame(stats, UDim2.fromOffset(W, 22), UDim2.fromOffset(0, y), Color3.new(1, 1, 1), 0.97) end
        K.text(stats, r[2], TH.S.tiny, hd and FAINT or TH.C.TEXT, UDim2.fromOffset(x0 - 62, 22), UDim2.fromOffset(6, y))
        K.text(stats, r[3], hd and TH.S.tiny or TH.S.small, hd and FAINT or DIM, UDim2.fromOffset(52, 22), UDim2.fromOffset(x0 - 54, y), R, CN)
        for i, v in ipairs(r[4]) do
          K.text(stats, v, hd and TH.S.tiny or TH.S.small, hd and FAINT or TH.C.TEXT, UDim2.fromOffset(cw, 22), UDim2.fromOffset(x0 + (i - 1) * cw, y), R, CN)
        end
        y += hd and 18 or 22
      else
        local t = K.text(stats, r[2], TH.S.small, DIM, UDim2.fromOffset(W - 6, 20), UDim2.fromOffset(6, y))
        t.TextWrapped, t.TextTruncate, t.TextYAlignment = true, Enum.TextTruncate.None, Enum.TextYAlignment.Top
        local hh = 20
        pcall(function() hh = math.max(20, t.TextBounds.Y + 4) end)
        t.Size = UDim2.fromOffset(W - 6, hh)
        y += hh + 2
      end
    end
    stats.CanvasSize = UDim2.new(0, 0, 0, y + 10)
  end
  keBtn.MouseButton1Click:Connect(function() av.ce = false refreshInfo() end)
  ceBtn.MouseButton1Click:Connect(function() av.ce = true refreshInfo() end)
  local function openInfo(it)
    av.it = it
    av.yaw, av.pitch = math.pi - 0.75, 0.32
    infoP.Visible = true
    refreshInfo()
  end
  G.openInfo = openInfo

  -- 结算页那一行（WtBattle.lua 结算页里调；服务器 Tech.lua treeAward 写的 t.last）：研究点、倍率、记在哪辆上、改装、乘员经验
  local MODE_NM = { [1] = L("街机", "Arcade") }
  G.treeResultText = function()
    local last = tree and tree.last
    if type(last) ~= "table" or not last.rp then return "" end
    local S = G.S
    if S and S.round and last.n and last.n ~= S.round then return "" end
    local parts = {}
    local mk = last.mk or 1
    table.insert(parts, L("研究点 +", "RP +") .. last.rp)   -- 12-06：不再接「（模式 ×1.3）」
    local _ = mk
    if (last.coins or 0) > 0 then table.insert(parts, L("金币 +", "Coins +") .. fmtNum(last.coins)) end   -- 11-26 金币不再无限：这一局挣了多少
    for _, c in ipairs(last.cur or {}) do
      local it = TT.get(c.k)
      if it then table.insert(parts, nm(it) .. " " .. math.min(c.rp, c.need) .. " / " .. c.need) end
    end
    for k, m in pairs(last.mods or {}) do
      local it = TT.get(k)
      if it then
        local s = nm(it) .. L(" 改装 +", " mods +") .. (m.g or 0)
        local fin = {}
        for _, mkey in ipairs(m.fin or {}) do
          local mm = WM.get(it, mkey)
          if mm then table.insert(fin, G.L(mm.zh, mm.en)) end
        end
        local _ = fin   -- 12-06：原来后面跟一串「（研究完：履带、…）」，不写
        table.insert(parts, s)
      end
    end
    local cx = 0
    for _, x in pairs(last.crew or {}) do cx = math.max(cx, x) end
    if cx > 0 then table.insert(parts, L("乘员经验 +", "Crew XP +") .. cx) end
    return table.concat(parts, "      ")
  end

  -- 状态：图标、颜色、字
  local ST = {
    own = { "ok", GOOD, L("已买下", "Owned") }, res = { "tag", TH.C.TEXT, L("已研究", "Researched") }, cur = { "research", GOLD, L("正在研究", "Researching") },
    can = { "research", TH.C.TEXT, L("可以研究", "Can research") }, lock = { "lock", FAINT, L("未解锁", "Locked") },
  }
  -- 没解锁：先研究哪一辆，或者上一级还差几辆
  local function lockWhy(it)
    if it.prev and not TT.researched(tree, it.prev) then
      local p = TT.get(it.prev)
      return L("先研究 ", "Research first: ") .. (p and nm(p) or "")
    end
    if it.rank > 1 and not TT.rankOpen(tree, it.nat, it.branch, it.rank) then
      local have, need, pr = TT.rankNeed(tree, it.nat, it.branch, it.rank)
      return L("需研究 ", "Requires rank ") .. TT.RANKS[pr].roman .. L(" 级载具  ", " vehicles  ") .. have .. " / " .. need
    end
    return nil
  end
  local function showDetail(it)
    clear(dBody)
    if not it then
      local t = K.text(dBody, L("选择载具查看详情", "Select a vehicle for details"), TH.S.small, FAINT, UDim2.new(1, -24, 0, 60), UDim2.new(0, 12, 0, 12))
      t.TextWrapped, t.TextTruncate, t.TextYAlignment = true, Enum.TextTruncate.None, Enum.TextYAlignment.Top
      return
    end
    local stt = status(it)
    -- 先定底下有哪几个键：最要紧的一个（研究 / 购买 / 放进阵容）占一整行，其余两个一行
    local prim, secs, note = nil, {}, nil
    local isAirIt = it.branch == "air" or it.branch == "heli"
    table.insert(secs, { "InfoBtn", "info", L("资料卡", "Stats card"), function() openInfo(it) end })
    -- 试驾：随便哪一辆都能试（服务器 Tech.lua testDrive：东边单独一块场地、三辆靶车、改装全装；下车回机库）
    table.insert(secs, { "TestBtn", "drive", L("试驾", "Test drive"), function()
      closeTree()
      H.testDrive(it.key)
    end })
    if stt == "can" then
      prim = { "Research", "research", L("研究这一辆", "Research"), function() act("treeResearch", it.key) end }
    elseif stt == "res" then
      -- 金币不够（用户 11-26「金币不要设置成无限」）：不是主按钮，点了打开金币充值（CoinShop.lua；用户 11-28「你做个金币充值界面好了收robux」）
      local coins = me:GetAttribute("Coins")
      local short = (me:GetAttribute("CoinsInf") ~= true and type(coins) == "number") and (it.cost - coins) or 0
      prim = { "Buy", "tag", short > 0 and L("金币不足", "Not enough coins") or (L("购买  ", "Buy  ") .. fmtNum(it.cost)), function()
        if short > 0 and G.openCoinShop then G.openCoinShop() else act("treeBuy", it.key) end
      end, short > 0 and "btn" or nil, short > 0 and short or nil }
    elseif stt == "lock" then
      note = lockWhy(it)
    elseif stt == "own" then
      local md = tree.mods and tree.mods[it.key]
      local nDone, nAll = WM.count(it, md and md.done)
      table.insert(secs, { "ModsBtn", "mods", L("改装  ", "Modifications  ") .. nDone .. "/" .. nAll, function() openMods(it) end })
      local L0 = table.clone(lineupOf(it.nat))
      local idx = table.find(L0, it.key)
      local na, ng = lineupCount(L0)
      if idx then
        if not isAirIt and ng <= 1 then   -- 最后一辆地面车（第一辆只能出地面车）：先放进别的地面车，或者在别的地面车上点「换下」
          note = L("出击阵容里至少要留一辆地面载具", "Keep at least one ground vehicle in the lineup")
        else
          table.insert(secs, { "LineupOut", "close", L("移出阵容", "Remove"), function()
            table.remove(L0, idx)
            if it.nat == tree.nat and selSlot > #L0 then selSlot = math.max(1, #L0) end
            setLineup(it.nat, L0)
            if G.refreshLineup then G.refreshLineup() end
            showDetail(it)
          end })
        end
      elseif #L0 < 5 and not (isAirIt and na >= 2) then
        prim = { "LineupIn", "add", L("放进出击阵容", "Add to lineup"), function()
          table.insert(L0, it.key)
          setLineup(it.nat, L0)
          if G.refreshLineup then G.refreshLineup() end
          showDetail(it)
        end }
      else
        -- 满了 / 飞行单位已经两个（用户 11-25「最多两个飞行单位」）：换下机库里选中的那一位（12-18；同战雷——车放进那一组乘员，
        --   原来那辆下来）。选中的那一位换不了（换完飞行单位超了、或者换走的是最后一辆地面车）就挑第一个能换的位置
        local function swapOk(i)
          local L1 = table.clone(L0)
          L1[i] = it.key
          local a, g = lineupCount(L1)
          return a <= 2 and g >= 1
        end
        local slot = (it.nat == tree.nat) and selSlot or 1
        if not L0[slot] or not swapOk(slot) then
          slot = nil
          for i = 1, #L0 do if swapOk(i) then slot = i break end end
        end
        note = (isAirIt and na >= 2) and L("出击阵容里最多带两个飞行单位", "At most two aircraft in the lineup") or L("出击阵容已满", "Lineup is full")
        local out = slot and TT.get(L0[slot])
        if out then
          prim = { "LineupSwap", "swap", L("换下第 ", "Swap out #") .. slot .. L(" 位：", ": ") .. nm(out), function()
            L0[slot] = it.key
            if it.nat == tree.nat then selSlot = slot end
            setLineup(it.nat, L0)
            if G.refreshLineup then G.refreshLineup() end
            showDetail(it)
          end }
        end
      end
    end
    local BH, SB = mobile and 32 or 40, mobile and 28 or 34
    local by = 10   -- 从底边往上摆
    local nr = math.ceil(#secs / 2)
    for i, b in ipairs(secs) do
      local r, c = math.floor((i - 1) / 2), (i - 1) % 2
      local alone = i == #secs and c == 0
      K.button(dBody, { name = b[1], icon = b[2], iconSize = 15, text = b[3], ts = TH.S.small, kind = "btn", size = UDim2.new(alone and 1 or 0.5, alone and -24 or -15, 0, SB),
        pos = UDim2.new(c * 0.5, (c == 0) and 12 or 3, 1, -(by + (nr - r) * (SB + 6) - 6)), onClick = b[4] })
    end
    by += nr * (SB + 6) + 2
    if prim then
      local pb = K.button(dBody, { name = prim[1], icon = prim[2], iconSize = 17, text = prim[3], align = "center", kind = prim[5] or "main", size = UDim2.new(1, -24, 0, BH), pos = UDim2.new(0, 12, 1, -(by + BH)), onClick = prim[4] })
      if prim[6] then pb:SetAttribute("Short", prim[6]) end
      pb:SetAttribute("Text", prim[3])   -- 测试用（按钮自己的 Text 是空的，字在 Label 上）
      by += BH + 8
    end
    if note then
      local n = K.text(dBody, note, TH.S.tiny, (stt == "lock") and GOLD or DIM, UDim2.new(1, -24, 0, 16), UDim2.new(0, 12, 1, -(by + 16)))
      n.Name = "Note"
      by += 20
    end
    -- 上面：图、名字、车种、等级、几行性能（放得下几行放几行）；窗口矮（只剩两百多）：图缩成左上角一张小的，名字、等级放在它右边
    local _, _, winH = treeHome()
    local HT = winH - HEAD_H - 16
    local rows = perfRows(it)
    local need = stt ~= "own" and 24 or 0
    local tight = HT - by - 8 - 92 - need < 84
    local infoH = tight and 70 or 92   -- 名字、车种、等级这几行（紧凑时跟图并排）
    local nRow = math.min(#rows, math.max(0, math.floor((HT - by - 8 - (tight and 0 or 84) - infoH - need) / 33)))
    local PH = tight and 64 or math.clamp(HT - by - 8 - 92 - need - nRow * 33, 60, mobile and 96 or 190)
    local PW = 104
    local bay = frame(dBody, tight and UDim2.fromOffset(PW, PH) or UDim2.new(1, -16, 0, PH), UDim2.fromOffset(8, 8), Color3.new(1, 1, 1), 0.1)
    bay.Name = "DetailBay"
    bay.ClipsDescendants = true
    TH.corner(bay, 2)
    TH.rankGrad(bay, it.rank)
    K.pool(bay, UDim2.new(1, 0, 1.3, 0), UDim2.fromScale(0.5, 0.52), RGB(255, 232, 200), 0.62, 0)
    local big = Instance.new("ImageLabel")
    big.Name = "DetailPic"
    big.BackgroundTransparency = 1
    big.ScaleType = Enum.ScaleType.Fit
    big.AnchorPoint = Vector2.new(0.5, 0.5)
    big.Size, big.Position = UDim2.fromScale(1.12, 1.3), UDim2.fromScale(0.5, 0.5)
    big.Parent = bay
    picOn(big, it)
    local x0 = tight and (PW + 18) or 12
    local y = tight and 6 or (PH + 14)
    K.text(dBody, nm(it), tight and TH.S.sub or TH.S.title, WHITE, UDim2.new(1, -x0 - 12, 0, tight and 22 or 28), UDim2.fromOffset(x0, y)).Name = "DetailName"
    y += tight and 21 or 28
    local cls = G.unitClass and G.unitClass(it.play or it.veh or it.base or "") or "mt"
    if G.unitGlyph then
      local gl = G.unitGlyph(dBody, cls, 15, DIM, "ClassGlyph")
      gl.AnchorPoint, gl.Position = Vector2.new(0, 0.5), UDim2.fromOffset(x0 + 1, y + 10)
    end
    K.text(dBody, clsName(it), TH.S.small, DIM, UDim2.new(1, -x0 - 48, 0, 20), UDim2.fromOffset(x0 + 24, y))
    y += tight and 22 or 25
    K.chip(dBody, TT.RANKS[it.rank].roman, UDim2.fromOffset(38, 22), UDim2.fromOffset(x0, y))
    K.chip(dBody, TT.brText(it.br), UDim2.fromOffset(46, 22), UDim2.fromOffset(x0 + 42, y))
    local sd = ST[stt]
    local si = K.icon(dBody, sd[1], 16, sd[2], true)
    si.AnchorPoint, si.Position = Vector2.new(1, 0.5), UDim2.new(1, -12, 0, y + 11)
    K.text(dBody, sd[3], TH.S.small, sd[2], UDim2.new(1, -(x0 + 134), 0, 22), UDim2.fromOffset(x0 + 100, y), Enum.TextXAlignment.Right).Name = "DetailState"
    y = tight and 80 or (y + 30)
    if stt ~= "own" then   -- 研究点、价钱：一行，图标 + 数
      local function item(ic, col, str, x, w)
        local q = K.icon(dBody, ic, 14, col, true)
        q.AnchorPoint, q.Position = Vector2.new(0, 0.5), UDim2.fromOffset(x, y + 9)
        K.text(dBody, str, TH.S.small, TH.C.TEXT, UDim2.fromOffset(w, 18), UDim2.fromOffset(x + 21, y), nil, "num")
      end
      item("research", DIM, fmtNum(tree.rp[it.key] or 0) .. " / " .. fmtNum(it.rp), 12, 130)
      item("coin", GOLD, fmtNum(it.cost), math.floor(DETAIL_W * 0.6), 100)
      y += 24
    end
    for i = 1, nRow do
      local r = rows[i]
      local row, set = K.stat(dBody, r[1], r[2], y, -24)
      row.Position = UDim2.fromOffset(12, y)
      set(r[3], r[4])
      y += 33
    end
  end
  treeDetailAgain = function()
    if panel.Visible and view.sel then showDetail(TT.get(view.sel)) end
  end
  -- 打开、换系、换树的时候先选中一辆：机库里选着的那辆在这棵树上就是它，不然是正在研究的、已经有的、第一辆
  pickSel = function()
    if view.sel then return end
    local list = TT.list[view.nat][view.branch]
    local cur = lineupOf(view.nat)[selSlot]
    local ci = cur and TT.get(cur)
    if ci and ci.nat == view.nat and ci.branch == view.branch then view.sel = cur return end
    local q = tree.cur[view.nat .. ":" .. view.branch]
    if q then view.sel = q return end
    for _, it in ipairs(list) do if TT.owned(tree, it.key) then view.sel = it.key return end end
    view.sel = list[1] and list[1].key or nil
  end
  local GUT = mobile and 58 or 84   -- 左边等级那一栏
  local CH, VG = mobile and 52 or 66, mobile and 12 or 15   -- 卡高、上下两张之间（连线、箭头）
  refreshTree = function(seek)
    local N = TT.NAT[view.nat]
    tTitle.Text = G.L(N.name, N.en)
    clear(tFlag)
    drawFlag(tFlag, view.nat)
    for br, t in pairs(tabs) do
      local on = br == view.branch
      if (t.on == true) ~= on then
        t.on = on
        t.set(on)
      end
      if on then TH.tween(tabLine, { Position = UDim2.new(0, (t.i - 1) * TABW + 10, 1, -2) }, "ui", "out") end
    end
    freeT.Text = L("自由研究点 ", "Free RP ") .. fmtNum(tree.free[view.nat] or 0)
    do
      local w = 0
      pcall(function() w = freeT.TextBounds.X end)
      freeIc.Position = UDim2.new(1, -54 - w - 8, 0.5, 0)
    end
    clear(scroll)
    clear(heads)
    local B = TT.BRANCH[view.branch]
    local list = TT.list[view.nat][view.branch]
    -- 等级从上往下一行一行，车种一列一列；同一级同一列有几辆就上下排（一列只有一张卡宽：整棵树不用左右滚），前后用竖线连着
    local nCols = #B.cols
    local W = (H.uvw or 1280) - 2 * M0 - (DETAIL_W + 28) - 8
    local colW = math.floor((W - GUT) / nCols)
    local CW = math.min(colW - 12, 236)
    local cnt, inRank, stack = {}, {}, {}
    for _, it in ipairs(list) do
      cnt[it.col] = cnt[it.col] or {}
      cnt[it.col][it.rank] = (cnt[it.col][it.rank] or 0) + 1
      inRank[it.rank] = (inRank[it.rank] or 0) + 1
      stack[it.rank] = math.max(stack[it.rank] or 0, cnt[it.col][it.rank])
    end
    local rowY, rowHs, padT, y = {}, {}, {}, 0
    for r = 1, #TT.RANKS do
      local locked = r > 1 and (inRank[r] or 0) > 0 and not TT.rankOpen(tree, view.nat, view.branch, r)
      padT[r] = locked and 26 or 12
      rowY[r] = y
      rowHs[r] = ((inRank[r] or 0) > 0) and (padT[r] + stack[r] * CH + (stack[r] - 1) * VG + 12) or 26   -- 这一级这棵树没有车：收成一条窄的
      y += rowHs[r]
    end
    local totalH = y
    -- 列头：兵种图标 + 车种名
    local GL = { ground = { "mt", "ht", "lt", "lt", "spaa" }, air = { "fighter", "fighter", "attacker" }, heli = { "heli", "heli" } }
    for c = 1, nCols do
      local cn = B.cols[c] or { "", "" }
      local h = frame(heads, UDim2.fromOffset(colW, 28), UDim2.fromOffset(GUT + (c - 1) * colW, 0), nil, 1)
      local t = K.text(h, G.L(cn[1], cn[2]), TH.S.small, TH.C.MUTE, UDim2.new(1, -24, 1, 0), UDim2.fromOffset(22, 0), Enum.TextXAlignment.Center)
      t.Name = "Col_" .. c
      if G.unitGlyph then
        local w = 0
        pcall(function() w = t.TextBounds.X end)
        local gl = G.unitGlyph(h, (GL[view.branch] or {})[c] or "mt", 14, FAINT, "ClassGlyph")
        gl.AnchorPoint, gl.Position = Vector2.new(1, 0.5), UDim2.new(0.5, 10 - math.min(w, colW - 24) / 2 - 7, 0.5, 0)
      end
      if c > 1 then K.line(scroll, UDim2.new(0, 1, 0, totalH), UDim2.fromOffset(GUT + (c - 1) * colW, 0), 0.93, nil, 1, true) end   -- 列和列之间一条淡线
    end
    -- 行：左边等级那一块是这一级的颜色，右边一整条深色底
    for r = 1, #TT.RANKS do
      local thin = (inRank[r] or 0) == 0
      local band = frame(scroll, UDim2.new(0, W, 0, rowHs[r] - 3), UDim2.fromOffset(0, rowY[r]), RGB(20, 22, 24), (r % 2 == 0) and 0.35 or 0.5)
      band.Name = "Rank_" .. r
      band.ZIndex = 0
      K.line(band, UDim2.new(1, 0, 0, 1), nil, 0.9, nil, 1, true)
      local tag = frame(band, UDim2.new(0, GUT - 10, 1, 0), nil, Color3.new(1, 1, 1), thin and 0.75 or 0.25)
      TH.rankGrad(tag, r)
      K.line(tag, UDim2.new(1, 0, 0, 1), nil, 0.7, nil, 1, true)
      if thin then
        K.text(tag, TT.RANKS[r].roman, TH.S.small, FAINT, UDim2.new(1, -20, 1, 0), UDim2.fromOffset(10, 0), nil, "num")
      else
        K.text(tag, TT.RANKS[r].roman, TH.S.title, TH.C.TEXT, UDim2.new(1, -14, 0, 24), UDim2.fromOffset(10, 8), nil, "num")
        K.text(tag, TT.RANKS[r].years, TH.S.tiny, DIM, UDim2.new(1, -12, 0, 16), UDim2.fromOffset(10, 32), nil, "num")
      end
    end
    if #list == 0 then   -- 这棵树一项都没有（11-25 没有原模型的都删了，德国固定翼一架也没找到）
      local e = K.text(scroll, L("这一系还没有这类载具", "No vehicles of this type yet"), TH.S.body, DIM, UDim2.new(0, 560, 0, 24), UDim2.fromOffset(GUT + 16, 16))
      e.Name = "Empty"
    end
    -- 卡片
    local used, pos = {}, {}
    local white = Color3.new(1, 1, 1)
    for _, it in ipairs(list) do
      used[it.col] = used[it.col] or {}
      local k = used[it.col][it.rank] or 0
      used[it.col][it.rank] = k + 1
      local cx, cy = GUT + (it.col - 1) * colW + math.floor((colW - CW) / 2), rowY[it.rank] + padT[it.rank] + k * (CH + VG)
      pos[it.key] = { x = cx, y = cy }
      local stt = status(it)
      local lock = stt == "lock"
      local sel = view.sel == it.key
      local card = Instance.new("TextButton")
      card.Name = "Card_" .. it.key
      card.AutoButtonColor, card.Text = false, ""
      card.Size, card.Position = UDim2.fromOffset(CW, CH), UDim2.fromOffset(cx, cy)
      card.ZIndex = 3
      K.skin(card, "card", { t = lock and 0.3 or 0, line = sel and AMBER or RGB(6, 7, 8), lineT = sel and 0 or 0.3 })
      -- 整张卡的底色是这一级的颜色（用户 11-26「车辆那个跟等级挂钩的背景颜色改成覆盖整个车辆的方框」）；没解锁的压淡
      local bay = frame(card, UDim2.fromScale(1, 1), nil, white, lock and 0.78 or 0.22)
      bay.Name, bay.ZIndex = "Bay", 0
      TH.corner(bay, TH.R)
      TH.rankGrad(bay, it.rank)
      local pool = K.pool(card, UDim2.new(0.8, 0, 1.3, 0), UDim2.fromScale(0.64, 0.55), RGB(255, 236, 206), lock and 1 or (sel and 0.66 or 0.82), 0)
      local clip = frame(card, UDim2.new(1, -2, 1, -2), UDim2.fromOffset(1, 1), nil, 1)
      clip.Name, clip.ClipsDescendants, clip.ZIndex = "PicBox", true, 1
      local img = Instance.new("ImageLabel")   -- 写实车图（没有才是白色剪影）
      img.Name = "Pic"
      img.BackgroundTransparency = 1
      img.ScaleType = Enum.ScaleType.Fit
      img.AnchorPoint = Vector2.new(0.5, 0.5)
      local PS = UDim2.new(0, math.floor(math.min(CW * 0.92, CH * 2.5)), 0, math.floor(CH * 1.24))
      img.Size, img.Position = PS, UDim2.new(1, -math.floor(math.min(CW * 0.4, CH * 0.98)), 0.5, 5)
      img.ImageColor3 = (stt == "own") and TH.C.TEXT or (lock and FAINT or DIM)
      img.ImageTransparency = lock and 0.4 or 0.1
      img.Parent = clip
      picOn(img, it)
      if img:GetAttribute("Photo") then
        img.ImageTransparency = lock and 0.42 or 0
        img.ImageColor3 = lock and RGB(150, 152, 154) or white
      end
      local n1 = K.text(card, nm(it), TH.S.small, lock and DIM or TH.C.TEXT, UDim2.new(1, -14, 0, 18), UDim2.fromOffset(8, 3))
      n1.Name, n1.TextStrokeTransparency, n1.ZIndex = "VehName", 0.5, 4
      local gx = 8
      if G.unitGlyph and G.unitClass then
        local gl = G.unitGlyph(card, G.unitClass(it.play or it.veh or it.base or "") or "mt", 13, lock and FAINT or DIM, "ClassGlyph")
        gl.AnchorPoint, gl.Position, gl.ZIndex = Vector2.new(0, 1), UDim2.new(0, 8, 1, -6), 4
        gx = 27
      end
      local brL = K.text(card, TT.brText(it.br), TH.S.small, lock and DIM or TH.C.TEXT, UDim2.fromOffset(40, 16), UDim2.new(0, gx, 1, -20), nil, "num")
      brL.Name, brL.ZIndex, brL.TextStrokeTransparency = "Br", 4, 0.6
      local sd = ST[stt]
      if stt ~= "can" then
        local si = K.icon(card, sd[1], 14, sd[2], true, 5)
        si.Name = "State"
        si.AnchorPoint, si.Position = Vector2.new(1, 1), UDim2.new(1, -6, 1, -6)
      end
      if stt == "cur" or ((tree.rp[it.key] or 0) > 0 and stt ~= "own" and stt ~= "res") then   -- 研究进度：卡片底边一道琥珀
        local bg = K.bar(card, UDim2.new(1, -4, 0, 3), UDim2.new(0, 2, 1, -4), GOLD, 5)
        local fl = bg:FindFirstChild("Fill")
        if fl then fl.Size = UDim2.fromScale(math.clamp((tree.rp[it.key] or 0) / it.rp, 0, 1), 1) end
      end
      if sel then
        local ln = frame(card, UDim2.new(1, 0, 0, 2), UDim2.new(0, 0, 1, -2), AMBER, 0)
        ln.ZIndex = 6
      end
      card.MouseEnter:Connect(function()
        TH.tween(bay, { BackgroundTransparency = lock and 0.6 or 0 }, "hover", "hover")
        TH.tween(img, { Size = UDim2.new(0, math.floor(PS.X.Offset * 1.06), 0, math.floor(PS.Y.Offset * 1.06)) }, "ui", "out")
        if not lock then TH.tween(pool, { ImageTransparency = 0.6 }, "hover", "hover") end
      end)
      card.MouseLeave:Connect(function()
        TH.tween(bay, { BackgroundTransparency = lock and 0.78 or 0.22 }, "hover", "hover")
        TH.tween(img, { Size = PS }, "ui", "out")
        if not lock then TH.tween(pool, { ImageTransparency = sel and 0.66 or 0.82 }, "hover", "hover") end
      end)
      card.MouseButton1Click:Connect(function()
        view.sel = it.key
        refreshTree()
      end)
      card.Parent = scroll
    end
    -- 同一列前后连线：前置的下沿 → 这一张的上沿（前置研究完的亮、没研究的暗）
    for _, it in ipairs(list) do
      local a, b = it.prev and pos[it.prev], pos[it.key]
      if a and b and b.y > a.y + CH then
        local col = TT.researched(tree, it.prev) and DIM or RGB(64, 68, 71)
        local ln = frame(scroll, UDim2.fromOffset(2, b.y - (a.y + CH) - 6), UDim2.fromOffset(a.x + CW // 2 - 1, a.y + CH), col, 0)
        ln.ZIndex = 2
        local arrow = K.text(scroll, "▼", 10, col, UDim2.fromOffset(14, 10), UDim2.fromOffset(b.x + CW // 2 - 7, b.y - 10), Enum.TextXAlignment.Center)
        arrow.ZIndex, arrow.TextTruncate = 2, Enum.TextTruncate.None
      end
    end
    -- 还没开的等级：这一行顶上写还差几辆
    for r = 2, #TT.RANKS do
      if (inRank[r] or 0) > 0 and not TT.rankOpen(tree, view.nat, view.branch, r) then
        -- 要几辆按服务器同一条规则（TT.rankNeed：上一级车不够数的按有几辆算，上一级没车再往上看）
        local have, need, pr = TT.rankNeed(tree, view.nat, view.branch, r)
        K.lockNote(scroll, "Locked_" .. r, L("需研究 ", "Requires rank ") .. TT.RANKS[pr].roman .. L(" 级载具  ", " vehicles  ") .. have .. " / " .. need, UDim2.fromOffset(GUT + 6, rowY[r] + 5), 4)
      end
    end
    scroll.CanvasSize = UDim2.new(0, 0, 0, totalH + 6)
    if seek then   -- 刚打开、换了树：滚到选中的那一辆
      local at = view.sel and pos[view.sel]
      local _, _, winH = treeHome()
      local viewH = winH - HEAD_H - 40
      scroll.CanvasPosition = Vector2.new(0, at and math.clamp(at.y + CH / 2 - viewH / 2, 0, math.max(0, totalH + 6 - viewH)) or 0)
    end
    G.treeLayout = { cols = nCols, rows = rowY }   -- 测试用：等级是行、车种是列
    showDetail(view.sel and TT.get(view.sel))
  end
  -- 点底下的「科技树」：从下往上弹出来（同战雷），停在顶栏下面、底下那一条上面
  local TS = game:GetService("TweenService")
  openTree = function()
    -- 用户 11-26「那个局内选车的界面别弄科技树了」：局内选车（S.pick）不开——11-28 起局内选车是战雷式出击页（WtSpawn），
    --   机库那段按阶段刷新的不跑了，原来在那里「见到 S.pick 就关上」管不到，这里直接不开
    if G.S and G.S.pick then return end
    if view.nat ~= tree.nat then view.nat, view.sel = tree.nat, nil end
    local panelPos, panelSize = treeHome()
    panelHome = panelPos
    panel.Size = panelSize
    local back = closing   -- 正在往下滑着关：从现在的位置滑回去
    if closing then
      closing = false
      closeTok += 1
    end
    local was = panel.Visible and not back
    if not was then   -- 每次打开从机库里选着的那一辆看起
      local cur = lineupOf(tree.nat)[selSlot]
      local ci = cur and TT.get(cur)
      if ci then view.branch, view.sel = ci.branch, cur else view.sel = nil end
    end
    pickSel()
    panel.Visible = true
    treeShown(true)
    refreshTree(not was)
    if not was then
      if G.reducedMotion and G.reducedMotion() then   -- 「减少动态效果」：跟关的时候一样直接出来
        panel.Position = panelPos
      else
        if not back then panel.Position = panelPos + offScreen() end
        pcall(function() TS:Create(panel, TweenInfo.new((TH.T and TH.T.panel) or 0.28, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Position = panelPos }):Play() end)
      end
    end
  end
  -- 底下换了国家（科技树开着）：科技树跟着换
  G.treeView = function(nat)
    view.nat = nat
    view.sel = nil
    pickSel()
    if panel.Visible then refreshTree(true) end
  end
  -- 窗口大小变了（TechUI 的 fit 调）：科技树开着就重排
  H.refit = function()
    if not panel.Visible or closing then return end
    local p, z = treeHome()
    panelHome, panel.Position, panel.Size = p, p, z
    refreshTree()
  end
  G.openTechTree = openTree
  G.refreshTechTree = function() if panel.Visible then refreshTree() end end

  -- 金币变了（买了车、一局结算）：科技树开着的话详情里的「购买 / 金币不够」跟着变
  me:GetAttributeChangedSignal("Coins"):Connect(function()
    if panel.Visible then showDetail(view.sel and TT.get(view.sel)) end
  end)
  me:GetAttributeChangedSignal("Tree"):Connect(function()
    readTree()
    if panel.Visible then refreshTree() end
    refreshCrew()
    if hangar.Visible then refreshHangar() end
  end)
end

return TechUI

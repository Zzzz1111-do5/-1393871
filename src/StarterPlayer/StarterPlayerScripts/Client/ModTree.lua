--!optimize 2
-- Roblox全面大战场（客户端）——每辆车的改装树
--   用户 12-04「每一个坦克的改造都开一个科技树 且要有合载具科技树一样的风格」：机库里点「改装」打开——
--   三栏（机动 / 防护 / 火力）× 四级，每一项一张卡（画法同载具科技树 TechUI.lua：等级色带、卡片上亮下暗、左边一道状态色条、
--   图在左字在右、同一栏上下级之间的连线、没开的等级整行压暗写还差几项），右边是选中那一项的详情：
--   名字、说明、弹的资料（弹种、口径、弹重、初速、各距离穿深、装药）、研究点 / 金币、「研究」「购买」。
--   哪几项、在哪一栏第几级、先后、价钱比例照战雷那辆车的改装表（WtMods / WtModTrees）；飞机、直升机用通用那套（没有购买这一步）。
--   改装的图：通用改装是 Blender 渲的立体图标（ActionPics：mTracks、mEngine……，HudArt 的 G.actionPicOn），弹是弹药栏那套写实弹种图（G.ammoPicOn）。
--   状态：own 装上了（绿）、res 研究完还没买（淡绿，写金币价）、cur 正在研究（琥珀，底边进度条）、can 能研究（白，写研究点）、lock 这一级还没开（灰）
--   G.openMods(科技树那一项)：TechUI / Workshop 调；G.modTreeRefresh()：存档变了重画（TechUI 收到 Tree 属性变了调）
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local UIS = game:GetService("UserInputService")
local RunService = game:GetService("RunService")

local ModTree = {}

function ModTree.init(G)
  local WM = require(RS:WaitForChild("WtMods"))
  local BAL = require(RS:WaitForChild("Ballistics"))
  local WD = require(RS:WaitForChild("WtDamage"))
  local me = Players.LocalPlayer
  local TH = G.Theme
  local RGB, UD2, V2 = Color3.fromRGB, UDim2.new, Vector2.new
  local function L(a, b) return G.L(a, b) end
  local function T(k, ...) return G.T and G.T(k, ...) or k end
  local WHITE, DIM, FAINT, GOOD, GOLD = TH.C.TEXT, TH.C.MUTE, TH.C.FAINT, TH.C.GOOD, TH.C.WARN
  local RES = RGB(120, 170, 126)   -- 研究完没买（同载具科技树「研究完」那一档）
  local mobile = UIS.TouchEnabled and not UIS.KeyboardEnabled
  local ROMAN = { "I", "II", "III", "IV", "V" }

  local gui = Instance.new("ScreenGui")
  gui.Name = "ModTree"
  gui.ResetOnSpawn = false
  gui.IgnoreGuiInset = true
  gui.DisplayOrder = 13   -- 盖在机库（TechUI 12）上面、配弹（WtAmmo 14）下面
  gui.Enabled = false
  gui.Parent = me:WaitForChild("PlayerGui")

  local function frame(parent, size, pos, col, tr, anchor)
    local f = Instance.new("Frame")
    f.Size, f.Position, f.AnchorPoint = size, pos or UD2(), anchor or V2()
    f.BackgroundColor3, f.BackgroundTransparency, f.BorderSizePixel = col or TH.C.PANEL, tr or 0, 0
    f.Parent = parent
    return f
  end
  local function text(parent, s, size, pos, ts, col, align, font)
    local l = Instance.new("TextLabel")
    l.Size, l.Position = size, pos or UD2()
    l.BackgroundTransparency = 1
    l.Text, l.TextSize, l.TextColor3, l.Font = s or "", ts or TH.S.small, col or WHITE, font or TH.F.body
    l.TextXAlignment = align or Enum.TextXAlignment.Left
    l.TextTruncate = Enum.TextTruncate.AtEnd
    l.Parent = parent
    return l
  end
  local function fmtNum(n)
    local s = tostring(math.floor((n or 0) + 0.5))
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    if out:sub(1, 1) == "," then out = out:sub(2) end
    return out
  end
  local function fmt1(v)   -- 一位小数（整数不带小数点）
    if not v then return "—" end
    if math.abs(v - math.floor(v + 0.5)) < 0.05 then return tostring(math.floor(v + 0.5)) end
    return string.format("%.1f", v)
  end

  ---------------------------------------------------------------- 外框
  local root = frame(gui, UDim2.fromScale(1, 1), nil, RGB(2, 3, 4), 0.3)
  root.Name = "Mods"
  root.Active = true
  local card = frame(root, UDim2.fromScale(0.96, 0.9), UDim2.fromScale(0.5, 0.5), TH.C.PANEL, 0.02, V2(0.5, 0.5))
  card.Name = "Card"
  do
    local lim = Instance.new("UISizeConstraint")
    lim.MaxSize = V2(1240, 660)
    lim.Parent = card
    TH.corner(card, 4)
    TH.stroke(card, false, TH.C.LINE).Transparency = 0.8
  end
  local HEAD = 58
  local DW = mobile and 236 or 300   -- 右边详情的宽
  local headPic = Instance.new("ImageLabel")
  headPic.Name = "VehPic"
  headPic.BackgroundTransparency = 1
  headPic.ScaleType = Enum.ScaleType.Fit
  headPic.Size, headPic.Position = UD2(0, 92, 0, HEAD - 14), UD2(0, 14, 0, 7)
  headPic.Parent = card
  local title = text(card, "", UD2(1, -(DW + 260), 0, 26), UD2(0, 116, 0, 8), TH.S.title, WHITE, nil, TH.F.bold)
  title.Name = "Title"
  local sub = text(card, "", UD2(1, -(DW + 260), 0, 18), UD2(0, 116, 0, 34), TH.S.small, DIM)
  sub.Name = "Sub"
  local coinT = text(card, "", UD2(0, 220, 0, 20), UD2(1, -(64 + 220), 0, 19), TH.S.body, GOLD, Enum.TextXAlignment.Right, TH.F.mono)
  coinT.Name = "Coins"
  local close = TH.button(card, "✕", UD2(0, 36, 0, 32), UD2(1, -50, 0, 13), false)
  close.Name = "Close"
  frame(card, UD2(1, -28, 0, 1), UD2(0, 14, 0, HEAD), TH.C.LINE, 0.86)

  local scroll = Instance.new("ScrollingFrame")
  scroll.Name = "Tree"
  scroll.Size, scroll.Position = UD2(1, -(DW + 30), 1, -(HEAD + 20)), UD2(0, 14, 0, HEAD + 10)
  scroll.BackgroundTransparency, scroll.BorderSizePixel = 1, 0
  scroll.ScrollBarThickness = 6
  scroll.ScrollBarImageColor3 = TH.C.LINE
  scroll.ScrollBarImageTransparency = 0.6
  scroll.CanvasSize = UD2()
  scroll.ClipsDescendants = true
  scroll.Parent = card
  local detail = frame(card, UD2(0, DW, 1, -(HEAD + 20)), UD2(1, -(DW + 10), 0, HEAD + 10), RGB(6, 8, 9), 0.08)
  detail.Name = "Detail"
  TH.corner(detail, 3)

  local view = { it = nil, sel = nil }
  local pend = {}   -- 还没解出来的弹种图：{ 图片框, 图名 }（没导入图集、现解的时候一帧解一张）

  local function treeOf() return (G.treeState and G.treeState()) or {} end
  local function mdOf(it)
    local t = treeOf()
    local md = (t.mods and t.mods[it.key]) or {}
    return { done = md.done or {}, res = md.res or {}, cur = md.cur, rp = md.rp or 0 }
  end
  local function nameOf(m) return G.L(m.zh or m.en or m.key, m.en or m.zh or m.key) end
  local function stateOf(it, md, m)
    if md.done[m.key] then return "own" end
    if md.res[m.key] then return "res" end
    if md.cur == m.key then return "cur" end
    if WM.canResearch(it, md.done, m.key, md.res) then return "can" end
    return "lock"
  end
  G.modTreeState = function(it, key)   -- 测试用
    local m = WM.get(it, key)
    return m and stateOf(it, mdOf(it), m) or nil
  end
  local STRIP = { own = GOOD, res = RES, cur = GOLD, can = WHITE, lock = RGB(70, 74, 78) }

  local TOOLPIC = { mParts = { "tool", "fix" }, mFpe = { "tool", "ext" }, mArty = { "tool", "arty" }, mSmoke = { "tool", "smoke" }, mOptics = { "tool", "bino" } }
  -- 一项改装的图：弹 / 弹带 / 导弹是弹药栏那套写实弹种图，别的是立体图标；都没有（模块没到、图没导入）先空着
  local function putPic(img, m)
    img.Image = ""
    if m.shell then
      local pn = G.ammoPicName and G.ammoPicName("ammo", m.shell)
      if pn then
        local r = G.ammoPicOn(img, pn, false, 2)
        if r == nil and G.ammoPicWant then
          G.ammoPicWant(pn, false, 2)
          table.insert(pend, { img, pn })
        end
        if r then return true end
      end
      return false
    end
    local tp = m.pic and TOOLPIC[m.pic]
    if tp then   -- 跟弹药栏工具格同一样东西的（维修、灭火、炮火支援、烟幕弹、望远镜）：用同一张图
      local pn = G.ammoPicName and G.ammoPicName(tp[1], tp[2])
      if pn then
        local r = G.ammoPicOn(img, pn, false, 2)
        if r == nil and G.ammoPicWant then
          G.ammoPicWant(pn, false, 2)
          table.insert(pend, { img, pn })
        end
        return r == true
      end
      return false
    end
    if m.pic and G.actionPicOn and G.actionPicOn(img, m.pic, false) then return true end
    return false
  end

  ---------------------------------------------------------------- 详情
  local GD = { ["Beam riding"] = { "激光驾束", "Beam riding" }, ["Semi-Automatic (SACLOS)"] = { "半自动指令", "SACLOS" }, ["Manual (MCLOS)"] = { "手动指令", "MCLOS" },
    IR = { "红外", "IR" }, ["IR+IOG+DL"] = { "红外 + 惯导 + 数据链", "IR + IOG + DL" } }
  local function clear(o) for _, c in ipairs(o:GetChildren()) do if not c:IsA("UICorner") then c:Destroy() end end end
  local function act(...)
    local args = table.pack(...)
    pcall(function() G.R.Act:FireServer(table.unpack(args, 1, args.n)) end)
  end
  local function showDetail()
    clear(detail)
    local it = view.it
    local m = it and view.sel and WM.get(it, view.sel)
    if not m then return end
    local md = mdOf(it)
    local st = stateOf(it, md, m)
    local y = 10
    local W = DW - 20
    -- 图
    local bay = frame(detail, UD2(1, -20, 0, 84), UD2(0, 10, 0, y), Color3.new(1, 1, 1), 0)
    bay.Name = "Bay"
    TH.rankGrad(bay, m.tier)
    TH.corner(bay, 3)
    local img = Instance.new("ImageLabel")
    img.Name = "Pic"
    img.BackgroundTransparency = 1
    img.ScaleType = Enum.ScaleType.Fit
    img.Size, img.Position, img.AnchorPoint = UD2(1, -16, 1, -12), UDim2.fromScale(0.5, 0.5), V2(0.5, 0.5)
    img.Parent = bay
    putPic(img, m)
    y += 92
    local nmL = text(detail, nameOf(m), UD2(0, W, 0, 24), UD2(0, 10, 0, y), TH.S.sub, WHITE, nil, TH.F.bold)
    nmL.Name = "Name"
    y += 24
    local a = m.shell and BAL.AMMO[m.shell]
    local kd = a and BAL.kindOf and BAL.kindOf(m.shell)
    local cls = WM.CLS_NAME[m.cls]
    local line2 = (cls and L(cls[1], cls[2]) or "") .. " · " .. (ROMAN[m.tier] or "") .. ((kd and (" · " .. T("ammo.t." .. kd))) or "")
    text(detail, line2, UD2(0, W, 0, 16), UD2(0, 10, 0, y), TH.S.tiny, DIM).Name = "Line2"
    y += 22
    local function row(k, v, col)
      local kl = text(detail, k, UD2(0, W * 0.5, 0, 16), UD2(0, 10, 0, y), TH.S.tiny, DIM)
      kl.Font = TH.F.cond
      local vl = text(detail, v, UD2(0, W * 0.5, 0, 16), UD2(0, 10 + W * 0.5, 0, y), TH.S.small, col or WHITE, Enum.TextXAlignment.Right, TH.F.mono)
      vl.Name = "V"
      y += 17
      return vl
    end
    if m.dz or m.de then
      local d = text(detail, G.L(m.dz or m.de, m.de or m.dz), UD2(0, W, 0, 36), UD2(0, 10, 0, y), TH.S.small, WHITE)
      d.Name = "Desc"
      d.TextWrapped, d.TextTruncate, d.TextYAlignment = true, Enum.TextTruncate.None, Enum.TextYAlignment.Top
      y += 40
    end
    -- 弹的资料（战雷资料卡上那几行）
    local r = a and a.wt
    if r then
      if r.belt then   -- 弹带：带里一发一发是什么
        local names = {}
        for _, k in ipairs(r.belt) do
          local ra = BAL.AMMO[k]
          table.insert(names, (ra and ra.name) or k)
        end
        local bl = text(detail, table.concat(names, " / "), UD2(0, W, 0, 30), UD2(0, 10, 0, y), TH.S.tiny, WHITE)
        bl.Name = "Belt"
        bl.TextWrapped, bl.TextTruncate, bl.TextYAlignment = true, Enum.TextTruncate.None, Enum.TextYAlignment.Top
        y += 32
      end
      if r.cal then row(L("口径", "Caliber"), fmt1(r.cal) .. " mm") end
      if r.kg then row(L("弹丸质量", "Projectile mass"), (r.kg < 1) and (fmt1(r.kg * 1000) .. " g") or (fmt1(r.kg) .. " kg")) end
      if r.v then row(L("初速", "Muzzle velocity"), fmtNum(r.v) .. " m/s") end
      if r.gd then
        local g = GD[r.gd]
        row(L("制导", "Guidance"), g and L(g[1], g[2]) or r.gd)
      end
      if r.rng then row(L("射程", "Launch range"), fmt1(r.rng) .. " km") end
      if r.spd then row(L("最大速度", "Maximum speed"), fmtNum(r.spd) .. " m/s") end
      if r.jet then row(L("射流穿深", "Armor penetration"), fmtNum(r.jet[1]) .. " mm") end
      local ke = r.tab and not r.jet and (r.tab[1] or 0) > ((r.he or 0) + 1)
      if ke then   -- 动能弹：各距离的穿深（垂直）
        local hd = text(detail, L("穿深（毫米）", "Armor penetration (mm)"), UD2(0, W, 0, 14), UD2(0, 10, 0, y), TH.S.tiny, DIM)
        hd.Font = TH.F.cond
        y += 15
        local cw = W / 6
        for i, dm in ipairs(WD.TABD or { 10, 100, 500, 1000, 1500, 2000 }) do
          local c1 = text(detail, tostring(dm), UD2(0, cw, 0, 12), UD2(0, 10 + (i - 1) * cw, 0, y), 10, FAINT, Enum.TextXAlignment.Center, TH.F.mono)
          c1.Name = "PenD" .. i
          local c2 = text(detail, fmtNum(r.tab[i]), UD2(0, cw, 0, 16), UD2(0, 10 + (i - 1) * cw, 0, y + 12), TH.S.small, WHITE, Enum.TextXAlignment.Center, TH.F.mono)
          c2.Name = "Pen" .. i
        end
        y += 32
        if r.a30 and r.a60 then row(L("10 米 · 30° / 60°", "10 m · 30° / 60°"), fmtNum(r.a30) .. " / " .. fmtNum(r.a60) .. " mm") end
      elseif r.he and not r.jet then
        row(L("高爆穿深", "HE penetration"), fmt1(r.he) .. " mm")
      end
      if r.exp then row(L("装药", "Explosive"), r.exp .. (r.ex and ("  " .. ((r.ex < 1) and (fmt1(r.ex * 1000) .. " g") or (fmt1(r.ex) .. " kg"))) or "")) end
      if r.tnt then row(L("TNT 当量", "TNT equivalent"), (r.tnt < 1) and (fmt1(r.tnt * 1000) .. " g") or (fmt1(r.tnt) .. " kg")) end
      y += 4
    end
    -- 价钱、状态、按钮（贴着底）
    local cost, price = WM.cost(it, m), WM.price(it, m)
    local by = -10
    local coins = me:GetAttribute("Coins")
    local inf = me:GetAttribute("CoinsInf") == true
    local function bottomText(s, col)
      by -= 20
      local l = text(detail, s, UD2(0, W, 0, 18), UD2(0, 10, 1, by), TH.S.small, col or DIM, Enum.TextXAlignment.Center)
      l.Name = "State"
      return l
    end
    local function bottomBtn(s, primary, name, fn)
      by -= 38
      local b = TH.button(detail, s, UD2(0, W, 0, 32), UD2(0, 10, 1, by), primary)
      b.Name = name
      b.MouseButton1Click:Connect(fn)
      return b
    end
    if st == "own" then
      bottomText(L("已安装", "Installed"), GOOD)
    elseif st == "res" then
      local short = (not inf and type(coins) == "number") and math.max(0, price - coins) or 0
      local b = bottomBtn(L("购买 · ", "Purchase · ") .. fmtNum(price) .. L(" 金币", " coins"), true, "Buy", function()
        if short > 0 and G.openCoinShop then G.openCoinShop() else act("treeModBuy", it.key, m.key) end
      end)
      if short > 0 then b:SetAttribute("Short", short) end
      bottomText(L("研究完成", "Researched"), RES)
    elseif st == "cur" then
      local bar = frame(detail, UD2(0, W, 0, 4), UD2(0, 10, 1, by - 10), RGB(30, 30, 30), 0)
      bar.Name = "Bar"
      frame(bar, UD2(math.clamp(md.rp / math.max(cost, 1), 0, 1), 0, 1, 0), nil, GOLD, 0).Name = "Fill"
      by -= 14
      bottomText(L("研究中 ", "Researching ") .. fmtNum(md.rp) .. " / " .. fmtNum(cost), GOLD)
    elseif st == "can" then
      bottomBtn(L("研究 · ", "Research · ") .. fmtNum(cost) .. " RP", true, "Research", function() act("treeMod", it.key, m.key) end)
      if price > 0 then bottomText(L("购买价 ", "Purchase ") .. fmtNum(price) .. L(" 金币", " coins"), DIM) end
    else
      bottomText(L("未解锁 · ", "Locked · ") .. fmtNum(cost) .. " RP", FAINT)
    end
  end

  ---------------------------------------------------------------- 树
  local CW0, CH, GAP, HH = mobile and 124 or 150, mobile and 48 or 54, 8, 26   -- 卡宽（最宽）、卡高、间距、栏头高
  local GUT = mobile and 40 or 52   -- 左边等级那一栏
  local function refresh()
    local it = view.it
    if not it or not gui.Enabled then return end
    clear(scroll)
    pend = {}
    local md = mdOf(it)
    local list = WM.list(it)
    local nDone, nAll = WM.count(it, md.done)
    title.Text = G.L(it.name, it.en) .. L("  ·  改装", "  ·  Modifications")
    local curM = md.cur and WM.get(it, md.cur)
    sub.Text = L("已安装 ", "Installed ") .. nDone .. " / " .. nAll .. (curM and (L("   ·   研究中：", "   ·   Researching: ") .. nameOf(curM)) or "")
    local c = me:GetAttribute("Coins")
    coinT.Text = L("金币 ", "Coins ") .. ((me:GetAttribute("CoinsInf") == true) and "∞" or ((type(c) == "number") and fmtNum(c) or "—"))
    if G.techPicOn then pcall(G.techPicOn, headPic, it) end
    -- 每一栏每一级几项：栏宽按最多的那一级
    local per, maxTier = {}, 1
    for _, m in ipairs(list) do
      per[m.cls] = per[m.cls] or {}
      per[m.cls][m.tier] = (per[m.cls][m.tier] or 0) + 1
      if m.tier > maxTier then maxTier = m.tier end
    end
    local cols = {}
    for _, cl in ipairs(WM.CLS) do if per[cl] then table.insert(cols, cl) end end
    -- 卡宽：三栏并排正好放进左边这一块的话就按它（最多的车三栏一共七列：电脑上最窄 100 正好放得下；手机上放不下的横着拖）
    local nSlot, mxOf = 0, {}
    for _, cl in ipairs(cols) do
      local mx = 1
      for _, n in pairs(per[cl]) do if n > mx then mx = n end end
      mxOf[cl] = mx
      nSlot += mx
    end
    local availW = scroll.AbsoluteSize.X
    if not availW or availW < 200 then availW = (mobile and 560 or 900) end
    view.layW = availW
    local CW = math.clamp(math.floor((availW - 8 - GUT - #cols * GAP) / math.max(nSlot, 1) - GAP), mobile and 104 or 100, CW0)
    local colX, colW, x = {}, {}, GUT
    for _, cl in ipairs(cols) do
      colX[cl], colW[cl] = x, mxOf[cl] * (CW + GAP) + GAP
      x += colW[cl]
    end
    local rowH = CH + 2 * GAP + 12
    local rowY = {}
    for t = 1, maxTier do rowY[t] = HH + (t - 1) * rowH end
    local totalH = HH + maxTier * rowH
    -- 栏头
    for i, cl in ipairs(cols) do
      local h = text(scroll, L(WM.CLS_NAME[cl][1], WM.CLS_NAME[cl][2]), UD2(0, colW[cl] - 8, 0, HH - 6), UD2(0, colX[cl] + 4, 0, 2), TH.S.body, DIM, Enum.TextXAlignment.Center, TH.F.bold)
      h.Name = "Head_" .. cl
      h.ZIndex = 2
      if i > 1 then frame(scroll, UD2(0, 1, 0, totalH - 4), UD2(0, colX[cl], 0, 2), TH.C.LINE, 0.9).ZIndex = 2 end   -- 栏和栏之间一道细线
    end
    -- 级：每一级一条色带（同载具科技树的等级色），左边罗马数字
    for t = 1, maxTier do
      local band = frame(scroll, UD2(0, x - 2, 0, rowH - 2), UD2(0, 0, 0, rowY[t]), TH.rankColor(t), 0.72)
      band.Name = "Tier_" .. t
      band.ZIndex = 1
      local g = Instance.new("UIGradient")
      g.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(math.min(0.3, GUT / math.max(x, 1) * 1.6), 0.35), NumberSequenceKeypoint.new(1, 0.6) })
      g.Parent = band
      frame(band, UD2(1, 0, 0, 1), nil, TH.C.LINE, 0.88).ZIndex = 2
      local h = text(band, ROMAN[t] or tostring(t), UD2(0, GUT - 8, 0, 20), UD2(0, 8, 0, 8), TH.S.sub, WHITE, nil, TH.F.bold)   -- 12-04（去卡通感，同科技树）：17 号中等粗细（原来 29 号最粗）
      h.TextTransparency = 0.25
      h.ZIndex = 2
    end
    -- 卡片
    local pos = {}
    local byCell = {}   -- [栏][级][第几个] = 那一项
    for _, m in ipairs(list) do
      byCell[m.cls] = byCell[m.cls] or {}
      byCell[m.cls][m.tier] = byCell[m.cls][m.tier] or {}
      local row = byCell[m.cls][m.tier]
      local k = #row
      table.insert(row, m)
      local cx, cy = colX[m.cls] + GAP + k * (CW + GAP), rowY[m.tier] + GAP + 6
      pos[m.key] = { x = cx, y = cy }
      local st = stateOf(it, md, m)
      local lock = st == "lock"
      local sel = view.sel == m.key
      local cardB = Instance.new("TextButton")
      cardB.Name = "Mod_" .. m.key
      cardB.Text = ""
      cardB.AutoButtonColor = false
      cardB.Size, cardB.Position = UD2(0, CW, 0, CH), UD2(0, cx, 0, cy)
      local BASE = lock and RGB(120, 120, 120) or Color3.new(1, 1, 1)
      cardB.BackgroundColor3, cardB.BackgroundTransparency, cardB.BorderSizePixel = BASE, 0, 0
      TH.rankGrad(cardB, m.tier)
      cardB.ZIndex = 3
      cardB.Parent = scroll
      cardB:SetAttribute("St", st)
      TH.corner(cardB, 2)
      -- 12-04（去卡通感，同科技树的卡片）：选中 = 1 像素琥珀细线 + 贴底 2 像素；状态是左上角一个 6 像素的小方点（原来左边一道色条、选中 2 像素发光描边）
      local cs = TH.stroke(cardB, false, sel and GOLD or TH.C.LINE)
      cs.Transparency = sel and 0.15 or 0.86
      if sel then frame(cardB, UD2(1, 0, 0, 2), UD2(0, 0, 1, -2), GOLD, 0).ZIndex = 6 end
      local strip = frame(cardB, UD2(0, 6, 0, 6), UD2(0, 5, 0, 5), STRIP[st], (st == "can") and 0.45 or 0)
      strip.Name = "Strip"
      strip.Visible = st ~= "lock"
      strip.ZIndex = 5
      local bw = m.shell and math.floor(CW * 0.46) or (CH - 6)   -- 弹种图是横的（92 × 40）、改装图标是方的
      local bay = frame(cardB, UD2(0, bw, 1, -6), UD2(0, 3, 0, 3), RGB(0, 0, 0), lock and 0.55 or 0.7)
      bay.Name = "Bay"
      bay.ZIndex = 3
      TH.corner(bay, 2)
      local img = Instance.new("ImageLabel")
      img.Name = "Pic"
      img.BackgroundTransparency = 1
      img.ScaleType = Enum.ScaleType.Fit
      img.Size, img.Position = UD2(0, bw - 4, 1, -10), UD2(0, 5, 0, 5)
      img.ZIndex = 4
      img.Parent = cardB
      putPic(img, m)
      if lock then
        img.ImageTransparency = 0.4
        img.ImageColor3 = RGB(130, 130, 130)
      end
      local n1 = text(cardB, nameOf(m), UD2(1, -(bw + 12), 0, 32), UD2(0, bw + 7, 0, 4), mobile and TH.S.tiny or TH.S.small, lock and FAINT or WHITE, Enum.TextXAlignment.Right, TH.F.body)
      n1.Name = "Name"
      n1.TextWrapped, n1.TextYAlignment, n1.TextTruncate = true, Enum.TextYAlignment.Top, Enum.TextTruncate.None
      if utf8.len(n1.Text) and utf8.len(n1.Text) > 12 then n1.TextSize = TH.S.tiny end   -- 长名字（「30 mm APDS-FS」「激光告警 / 激光测距」）：小一号、折两行
      n1.ZIndex = 4
      -- 右下：装上了打勾、研究完写金币价、别的写研究点
      local cost, price = WM.cost(it, m), WM.price(it, m)
      local s2, c2 = fmtNum(cost), lock and FAINT or WHITE
      if st == "own" then s2, c2 = "✓", GOOD
      elseif st == "res" then s2, c2 = fmtNum(price), GOLD
      elseif st == "cur" then c2 = GOLD end
      local v = text(cardB, s2, UD2(1, -(bw + 18), 0, 14), UD2(0, bw + 13, 1, -18), TH.S.small, c2, Enum.TextXAlignment.Right, TH.F.mono)
      v.Name = "State"
      v.ZIndex = 4
      if st ~= "own" then
        -- 「RP」/「金币」小字紧贴在数字左边（等宽字：一个字 0.6 个字号宽；模拟器里没有 TextBounds 就按这个估）
        local tw = #s2 * TH.S.small * 0.6
        pcall(function() if v.TextBounds.X > 0 then tw = v.TextBounds.X end end)
        local tag = text(cardB, (st == "res") and L("金币", "coins") or "RP", UD2(0, 34, 0, 12), UD2(1, -(5 + tw + 4 + 34), 1, -17), 10, FAINT, Enum.TextXAlignment.Right, TH.F.cond)
        tag.Name = "Tag"
        tag.ZIndex = 4
      end
      if st == "cur" or (md.cur == m.key and md.rp > 0) then   -- 研究进度：卡片底边一道琥珀
        local bg = frame(cardB, UD2(1, -4, 0, 3), UD2(0, 2, 1, -4), RGB(30, 30, 30), 0)
        bg.Name = "Bar"
        bg.ZIndex = 5
        frame(bg, UD2(math.clamp(md.rp / math.max(cost, 1), 0, 1), 0, 1, 0), nil, GOLD, 0).ZIndex = 6
      end
      cardB.MouseEnter:Connect(function() cardB.BackgroundColor3 = lock and RGB(160, 160, 160) or Color3.new(1, 1, 1) end)
      cardB.MouseLeave:Connect(function() cardB.BackgroundColor3 = BASE end)
      cardB.MouseButton1Click:Connect(function()
        view.sel = m.key
        refresh()
      end)
    end
    -- 连线：同一栏里上一级 → 下一级（上一级同一个位置有就竖着连，没有就从上一级最后一个先往下再横过来）；上面那项装上了的亮、没装的暗
    for _, cl in ipairs(cols) do
      local lastT = nil
      for t = 1, maxTier do
        local row = byCell[cl][t]
        if row and #row > 0 then
          local up = lastT and byCell[cl][lastT]
          if up then
            for k, m in ipairs(row) do
              local src = up[k] or up[#up]
              local a, b = pos[src.key], pos[m.key]
              local col = md.done[src.key] and DIM or RGB(56, 60, 64)
              local arrow = text(scroll, "▼", UD2(0, 14, 0, 10), UD2(0, b.x + CW / 2 - 7, 0, b.y - 10), 10, col, Enum.TextXAlignment.Center)
              arrow.ZIndex = 2
              if math.abs(a.x - b.x) < 1 then
                frame(scroll, UD2(0, 2, 0, b.y - (a.y + CH) - 6), UD2(0, a.x + CW / 2 - 1, 0, a.y + CH), col, 0).ZIndex = 2
              else
                local my = a.y + CH + (b.y - a.y - CH) / 2
                frame(scroll, UD2(0, 2, 0, my - (a.y + CH)), UD2(0, a.x + CW / 2 - 1, 0, a.y + CH), col, 0).ZIndex = 2
                frame(scroll, UD2(0, math.abs(b.x - a.x) + 2, 0, 2), UD2(0, math.min(a.x, b.x) + CW / 2 - 1, 0, my - 1), col, 0).ZIndex = 2
                frame(scroll, UD2(0, 2, 0, b.y - my - 6), UD2(0, b.x + CW / 2 - 1, 0, my), col, 0).ZIndex = 2
              end
            end
          end
          lastT = t
        end
      end
    end
    -- 没开的级：整行盖一层，写还差几项
    for t = 2, maxTier do
      if not WM.tierOpen(it, md.done, t) then
        local have, all = 0, 0
        for _, m in ipairs(list) do
          if m.tier == t - 1 then
            all += 1
            if md.done[m.key] then have += 1 end
          end
        end
        local need = math.min(WM.TIER_NEED, all)
        local cover = frame(scroll, UD2(0, x - GUT - 2, 0, rowH - 2), UD2(0, GUT, 0, rowY[t]), TH.C.BG, 0.45)
        cover.Name = "Locked_" .. t
        cover.ZIndex = 7
        cover.Active = false
        local t1 = text(cover, L("未解锁 · 再购买 ", "Locked · purchase ") .. math.max(0, need - have) .. L(" 项 ", " more tier ") .. (ROMAN[t - 1] or "") .. L(" 级改装（", " (") .. have .. " / " .. need .. L("）", ")"),
          UD2(0, 420, 0, 14), UD2(0, 8, 1, -15), TH.S.tiny, DIM, nil, TH.F.body)   -- 12-04：这一行的左下角（原来在左上角压着卡片）
        t1.ZIndex = 8
        t1.TextStrokeTransparency = 0.5
      end
    end
    scroll.CanvasSize = UD2(0, x + 8, 0, totalH + 8)
    G.modTreeLayout = { cols = colX, rows = rowY, pos = pos }   -- 测试用
    if not (view.sel and WM.get(it, view.sel)) then   -- 没选：选正在研究的那项，没有就选第一项能研究的
      view.sel = md.cur or WM.nextKey(it, md.done, md.res) or (list[1] and list[1].key)
      if view.sel then return refresh() end
    end
    showDetail()
  end

  -- 现解的弹种图（没导入图集）：一帧解一张，解好了装上
  RunService.Heartbeat:Connect(function()
    if not gui.Enabled or #pend == 0 then return end
    if G.ammoPicPump then G.ammoPicPump() end
    for i = #pend, 1, -1 do
      local p = pend[i]
      if not p[1].Parent then
        table.remove(pend, i)
      else
        local r = G.ammoPicOn(p[1], p[2], false, 2)
        if r ~= nil then table.remove(pend, i) end
      end
    end
  end)

  -- 开着没有：别处按 G.modsGui.Visible 认（机库空白处拖动转车 TechUI.stageFree、整备 Workshop 的面板开关）——
  --   所以外框的 Visible 跟着开关走（原来只关 ScreenGui，外框一直 Visible：机库里就一直以为改装页开着，拖不动车）
  root.Visible = false
  local function closeMods()
    gui.Enabled = false
    view.it = nil
    if root.Visible then root.Visible = false end
  end
  close.MouseButton1Click:Connect(closeMods)
  G.openMods = function(it)
    if not it then return end
    view.it, view.sel = it, nil
    root.Visible = true
    gui.Enabled = true
    refresh()
  end
  root:GetPropertyChangedSignal("Visible"):Connect(function()   -- 别处直接把它藏了（整备关面板）：当成关掉
    if not root.Visible and gui.Enabled then closeMods() end
  end)
  -- 左边这一块的宽度变了（刚打开那一帧还没排好、窗口缩放）：按新的宽度重排一遍卡片
  scroll:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
    local w = scroll.AbsoluteSize.X
    if gui.Enabled and view.it and w >= 200 and view.layW and math.abs(w - view.layW) > 8 and not view.relay then
      view.relay = true
      task.defer(function()
        view.relay = nil
        if gui.Enabled and view.it then refresh() end
      end)
    end
  end)
  -- Esc 关掉（整备里开着的归整备自己管：它先关面板再退回全景，这里再关一遍会连退两步）
  game:GetService("UserInputService").InputBegan:Connect(function(io)
    if io.KeyCode == Enum.KeyCode.Escape and gui.Enabled and not (G.workshopOpen and G.workshopOpen()) then closeMods() end
  end)
  G.modTreeClose = closeMods
  G.modTreeOpen = function() return gui.Enabled and view.it or nil end
  G.modTreeRefresh = function() if gui.Enabled then refresh() end end
  G.modTreeSelect = function(key)   -- 测试用：选中一项
    view.sel = key
    refresh()
  end
  G.modsGui = root   -- 测试用
  me:GetAttributeChangedSignal("Coins"):Connect(function() if gui.Enabled then refresh() end end)
  me:GetAttributeChangedSignal("Tree"):Connect(function() task.defer(function() if gui.Enabled then refresh() end end) end)
end

return ModTree

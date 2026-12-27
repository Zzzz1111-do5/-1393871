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
  local mobile = UIS.TouchEnabled and not UIS.KeyboardEnabled
  local ROMAN = { "I", "II", "III", "IV", "V" }

  local gui = Instance.new("ScreenGui")
  gui.Name = "ModTree"
  gui.ResetOnSpawn = false
  gui.IgnoreGuiInset = true
  gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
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

  ---------------------------------------------------------------- 外框（12-27：窗口框、钢板、图标换成 UiKit 那一套，画法同新的载具科技树）
  local K = G.Kit
  local HEAD = 56
  local DW = mobile and 236 or 300   -- 右边详情的宽
  local root, card = K.dialog(gui, "Mods", 1240, 660)
  local fu = K.frameUp(card, { h = HEAD, x = 122, title = "", sub = "", close = function() G.modTreeClose() end })
  local title, sub = fu.title, fu.sub
  local headPic = K.mk("ImageLabel", fu.head, "VehPic", 2)
  headPic.BackgroundTransparency = 1
  headPic.ScaleType = Enum.ScaleType.Fit
  headPic.Size, headPic.Position = UD2(0, 98, 0, HEAD - 8), UD2(0, 14, 0, 4)
  local coinI = K.icon(fu.head, "coin", 17, GOLD, true, 2)
  coinI.AnchorPoint = V2(1, 0.5)
  local coinT = K.text(fu.head, "", TH.S.body, WHITE, UD2(0, 160, 1, 0), UD2(1, -(60 + 160), 0, 0), Enum.TextXAlignment.Right, "num")
  coinT.Name = "Coins"
  -- 栏头不跟着滚
  local heads = frame(card, UD2(1, -(DW + 30), 0, 28), UD2(0, 14, 0, HEAD + 4), nil, 1)
  heads.Name, heads.ClipsDescendants = "Heads", true
  local scroll = K.scroll(card, "Tree", UD2(1, -(DW + 30), 1, -(HEAD + 46)), UD2(0, 14, 0, HEAD + 34))
  local detail = frame(card, UD2(0, DW, 1, -(HEAD + 20)), UD2(1, -(DW + 10), 0, HEAD + 10), nil, 1)
  detail.Name = "Detail"
  K.skin(detail, "well", { hi = false, t = 0.18, line = Color3.new(1, 1, 1), lineT = 0.9 })
  local dBody = frame(detail, UDim2.fromScale(1, 1), nil, nil, 1)
  K.fit(card, 1240, 660, mobile and 360 or 400)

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
  -- 状态：图标、颜色（同载具科技树）
  local STI = { own = { "ok", GOOD }, res = { "coin", GOLD }, cur = { "research", GOLD }, can = { "research", DIM }, lock = { "lock", FAINT } }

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
    clear(dBody)
    local it = view.it
    local m = it and view.sel and WM.get(it, view.sel)
    if not m then return end
    local md = mdOf(it)
    local st = stateOf(it, md, m)
    local W = DW - 24
    -- 图
    local bay = frame(dBody, UD2(1, -16, 0, 104), UD2(0, 8, 0, 8), Color3.new(1, 1, 1), 0.1)
    bay.Name = "Bay"
    bay.ClipsDescendants = true
    TH.rankGrad(bay, m.tier)
    TH.corner(bay, 2)
    K.pool(bay, UD2(1, 0, 1.4, 0), UDim2.fromScale(0.5, 0.52), RGB(255, 232, 200), 0.66, 0)
    local img = Instance.new("ImageLabel")
    img.Name = "Pic"
    img.BackgroundTransparency = 1
    img.ScaleType = Enum.ScaleType.Fit
    img.Size, img.Position, img.AnchorPoint = UD2(1, -16, 1, -12), UDim2.fromScale(0.5, 0.5), V2(0.5, 0.5)
    img.Parent = bay
    putPic(img, m)
    local y = 118
    local nmL = text(dBody, nameOf(m), UD2(0, W, 0, 24), UD2(0, 12, 0, y), TH.S.sub, WHITE)
    nmL.Name = "Name"
    y += 25
    local a = m.shell and BAL.AMMO[m.shell]
    local kd = a and BAL.kindOf and BAL.kindOf(m.shell)
    local cls = WM.CLS_NAME[m.cls]
    K.chip(dBody, ROMAN[m.tier] or "", UD2(0, 34, 0, 20), UD2(0, 12, 0, y))
    text(dBody, (kd and T("ammo.t." .. kd)) or (cls and L(cls[1], cls[2])) or "", UD2(0, W - 44, 0, 20), UD2(0, 54, 0, y), TH.S.small, DIM).Name = "Line2"
    y += 28
    local function row(k, v, col)
      text(dBody, k, UD2(0, W * 0.6, 0, 18), UD2(0, 12, 0, y), TH.S.small, DIM)
      local vl = K.text(dBody, v, TH.S.small, col or WHITE, UD2(0, W * 0.6, 0, 18), UD2(0, 12 + W * 0.4, 0, y), Enum.TextXAlignment.Right, "num")
      vl.Name = "V"
      y += 19
      return vl
    end
    if m.dz or m.de then
      local d = text(dBody, G.L(m.dz or m.de, m.de or m.dz), UD2(0, W, 0, 36), UD2(0, 12, 0, y), TH.S.small, WHITE)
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
        local bl = text(dBody, table.concat(names, " / "), UD2(0, W, 0, 30), UD2(0, 12, 0, y), TH.S.tiny, WHITE)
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
        local hd = text(dBody, L("穿深  毫米", "Penetration  mm"), UD2(0, W, 0, 14), UD2(0, 12, 0, y), TH.S.tiny, DIM)
        y += 17
        local cw = W / 6
        for i, dm in ipairs(WD.TABD or { 10, 100, 500, 1000, 1500, 2000 }) do
          local c1 = text(dBody, tostring(dm), UD2(0, cw, 0, 14), UD2(0, 12 + (i - 1) * cw, 0, y), TH.S.tiny, FAINT, Enum.TextXAlignment.Center, TH.F.num)
          c1.Name = "PenD" .. i
          local c2 = text(dBody, fmtNum(r.tab[i]), UD2(0, cw, 0, 16), UD2(0, 12 + (i - 1) * cw, 0, y + 14), TH.S.small, WHITE, Enum.TextXAlignment.Center, TH.F.num)
          c2.Name = "Pen" .. i
        end
        y += 34
        if r.a30 and r.a60 then row(L("10 米  30° / 60°", "10 m  30° / 60°"), fmtNum(r.a30) .. " / " .. fmtNum(r.a60) .. " mm") end
      elseif r.he and not r.jet then
        row(L("高爆穿深", "HE penetration"), fmt1(r.he) .. " mm")
      end
      if r.exp then row(L("装药", "Explosive"), r.exp .. (r.ex and ("  " .. ((r.ex < 1) and (fmt1(r.ex * 1000) .. " g") or (fmt1(r.ex) .. " kg"))) or "")) end
      if r.tnt then row(L("TNT 当量", "TNT equivalent"), (r.tnt < 1) and (fmt1(r.tnt * 1000) .. " g") or (fmt1(r.tnt) .. " kg")) end
      y += 4
    end
    -- 价钱、状态、按钮（贴着底）
    local cost, price = WM.cost(it, m), WM.price(it, m)
    local by = 10
    local coins = me:GetAttribute("Coins")
    local inf = me:GetAttribute("CoinsInf") == true
    local function bottomText(ic, s, col)
      local ci = K.icon(dBody, ic, 15, col or DIM, true)
      ci.AnchorPoint, ci.Position = V2(0, 0.5), UD2(0, 12, 1, -(by + 10))
      local l = K.text(dBody, s, TH.S.small, col or DIM, UD2(0, W - 24, 0, 20), UD2(0, 36, 1, -(by + 20)))
      l.Name = "State"
      by += 24
      return l
    end
    local function bottomBtn(ic, s, name, fn, kind)
      local b = K.button(dBody, { name = name, icon = ic, iconSize = 16, text = s, kind = kind or "main", align = "center", size = UD2(1, -24, 0, 38), pos = UD2(0, 12, 1, -(by + 38)), onClick = fn })
      by += 46
      return b
    end
    if st == "own" then
      bottomText("ok", L("已安装", "Installed"), GOOD)
    elseif st == "res" then
      local short = (not inf and type(coins) == "number") and math.max(0, price - coins) or 0
      local b = bottomBtn("tag", (short > 0) and L("金币不足", "Not enough coins") or (L("购买  ", "Buy  ") .. fmtNum(price)), "Buy", function()
        if short > 0 and G.openCoinShop then G.openCoinShop() else act("treeModBuy", it.key, m.key) end
      end, (short > 0) and "btn" or nil)
      if short > 0 then b:SetAttribute("Short", short) end
      bottomText("coin", fmtNum(price), GOLD)
    elseif st == "cur" then
      local _, setB = K.bar(dBody, UD2(1, -24, 0, 4), UD2(0, 12, 1, -(by + 4)), GOLD)
      setB(md.rp / math.max(cost, 1), true)
      by += 10
      bottomText("research", L("正在研究  ", "Researching  ") .. fmtNum(md.rp) .. " / " .. fmtNum(cost), GOLD)
    elseif st == "can" then
      bottomBtn("research", L("研究", "Research"), "Research", function() act("treeMod", it.key, m.key) end)
      if price > 0 then bottomText("coin", fmtNum(price), DIM) end
      bottomText("research", fmtNum(cost), DIM)
    else
      if price > 0 then bottomText("coin", fmtNum(price), FAINT) end
      bottomText("research", fmtNum(cost), FAINT)
      bottomText("lock", L("未解锁", "Locked"), FAINT)
    end
  end

  ---------------------------------------------------------------- 树
  local CW0, CH, GAP = mobile and 150 or 196, 54, 8   -- 卡宽（最宽）、卡高（每次按窗口高矮定）、间距
  local GUT = mobile and 40 or 52   -- 左边等级那一栏
  local CLS_IC = { mob = "speed", pro = "armor", fire = "gun" }
  local function refresh()
    local it = view.it
    if not it or not gui.Enabled then return end
    clear(scroll)
    clear(heads)
    pend = {}
    local md = mdOf(it)
    local list = WM.list(it)
    local nDone, nAll = WM.count(it, md.done)
    title.Text = G.L(it.name, it.en)
    local curM = md.cur and WM.get(it, md.cur)
    sub.Text = L("改装  ", "Modifications  ") .. nDone .. " / " .. nAll .. (curM and (L("    正在研究：", "    Researching: ") .. nameOf(curM)) or "")
    local c = me:GetAttribute("Coins")
    coinT.Text = (me:GetAttribute("CoinsInf") == true) and "∞" or ((type(c) == "number") and fmtNum(c) or "—")
    do
      local w = #coinT.Text * TH.S.body * 0.5
      pcall(function() if coinT.TextBounds.X > 0 then w = coinT.TextBounds.X end end)
      coinI.Position = UD2(1, -60 - w - 8, 0.5, 0)
    end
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
    -- 卡宽：三栏并排正好放进左边这一块（最多的车三栏一共七列：电脑上最窄 100 正好放得下；手机上放不下的横着拖）
    local nSlot, mxOf = 0, {}
    for _, cl in ipairs(cols) do
      local mx = 1
      for _, n in pairs(per[cl]) do if n > mx then mx = n end end
      mxOf[cl] = mx
      nSlot += mx
    end
    local sc1 = card:FindFirstChildOfClass("UIScale")
    local availW = scroll.AbsoluteSize.X / math.max(sc1 and sc1.Scale or 1, 0.05)
    if not availW or availW < 200 then availW = (mobile and 560 or 900) end
    view.layW = availW
    local CW = math.clamp(math.floor((availW - 8 - GUT - #cols * GAP) / math.max(nSlot, 1) - GAP), mobile and 104 or 100, CW0)
    -- 卡窄了没把一整块占满：栏和栏之间摊开
    local colX, colW, x = {}, {}, GUT
    local used = 0
    for _, cl in ipairs(cols) do used += mxOf[cl] * (CW + GAP) + GAP end
    local extra = math.max(0, math.floor((availW - 8 - GUT - used) / math.max(#cols, 1)))
    for _, cl in ipairs(cols) do
      colX[cl], colW[cl] = x, mxOf[cl] * (CW + GAP) + GAP + extra
      x += colW[cl]
    end
    -- 每一级一行；没开的那一级上面留出一行字的地方
    local rowY, rowH, padT, y0 = {}, {}, {}, 0
    local pads = 0
    for t = 1, maxTier do
      padT[t] = (t > 1 and not WM.tierOpen(it, md.done, t)) and 26 or 13
      pads += padT[t] + 13
    end
    local availH = scroll.AbsoluteSize.Y / math.max(sc1 and sc1.Scale or 1, 0.05)
    view.layH = availH
    CH = math.clamp(math.floor((availH - pads - 2) / maxTier), 52, 96)   -- 把这一块占满；矮窗口里最矮 52
    for t = 1, maxTier do
      rowY[t], rowH[t] = y0, padT[t] + CH + 13
      y0 += rowH[t]
    end
    local totalH = y0
    -- 栏头：图标 + 字
    for i, cl in ipairs(cols) do
      local nm1 = L(WM.CLS_NAME[cl][1], WM.CLS_NAME[cl][2])
      local h = frame(heads, UD2(0, colW[cl], 1, 0), UD2(0, colX[cl], 0, 0), nil, 1)
      h.Name = "Head_" .. cl
      local ht = K.text(h, nm1, TH.S.body, DIM, UD2(1, -28, 1, 0), UD2(0, 28, 0, 0), Enum.TextXAlignment.Center)
      local w = 0
      pcall(function() w = ht.TextBounds.X end)
      local hi = K.icon(h, CLS_IC[cl] or "mods", 16, DIM, true)
      hi.AnchorPoint, hi.Position = V2(1, 0.5), UD2(0.5, 14 - w / 2 - 8, 0.5, 0)
      if i > 1 then K.line(scroll, UD2(0, 1, 0, totalH), UD2(0, colX[cl], 0, 0), 0.93, nil, 1, true) end   -- 栏和栏之间一道淡线
    end
    -- 级：左边一块这一级的颜色 + 罗马数字，右边一整条深色底
    for t = 1, maxTier do
      local band = frame(scroll, UD2(0, x - 2, 0, rowH[t] - 3), UD2(0, 0, 0, rowY[t]), RGB(20, 22, 24), (t % 2 == 0) and 0.35 or 0.5)
      band.Name = "Tier_" .. t
      band.ZIndex = 0
      K.line(band, UD2(1, 0, 0, 1), nil, 0.9, nil, 1, true)
      local tag = frame(band, UD2(0, GUT - 8, 1, 0), nil, Color3.new(1, 1, 1), 0.25)
      TH.rankGrad(tag, t)
      K.line(tag, UD2(1, 0, 0, 1), nil, 0.7, nil, 1, true)
      K.text(tag, ROMAN[t] or tostring(t), TH.S.title, WHITE, UD2(1, 0, 0, 24), UD2(0, 0, 0, 8), Enum.TextXAlignment.Center, "num")
    end
    -- 卡片
    local pos = {}
    local byCell = {}   -- [栏][级][第几个] = 那一项
    local white = Color3.new(1, 1, 1)
    for _, m in ipairs(list) do
      byCell[m.cls] = byCell[m.cls] or {}
      byCell[m.cls][m.tier] = byCell[m.cls][m.tier] or {}
      local row = byCell[m.cls][m.tier]
      local k = #row
      table.insert(row, m)
      local cx, cy = colX[m.cls] + GAP + math.floor(extra / 2) + k * (CW + GAP), rowY[m.tier] + padT[m.tier]
      pos[m.key] = { x = cx, y = cy }
      local st = stateOf(it, md, m)
      local lock = st == "lock"
      local sel = view.sel == m.key
      local cardB = Instance.new("TextButton")
      cardB.Name = "Mod_" .. m.key
      cardB.Text = ""
      cardB.AutoButtonColor = false
      cardB.Size, cardB.Position = UD2(0, CW, 0, CH), UD2(0, cx, 0, cy)
      cardB.ZIndex = 3
      K.skin(cardB, "card", { t = lock and 0.3 or 0, line = sel and GOLD or RGB(6, 7, 8), lineT = sel and 0 or 0.3 })
      cardB:SetAttribute("St", st)
      local bay = frame(cardB, UDim2.fromScale(1, 1), nil, white, lock and 0.8 or 0.35)
      bay.Name, bay.ZIndex = "Bay", 0
      TH.corner(bay, 2)
      TH.rankGrad(bay, m.tier)
      if sel then
        local ln = frame(cardB, UD2(1, 0, 0, 2), UD2(0, 0, 1, -2), GOLD, 0)
        ln.ZIndex = 6
      end
      -- 名字占顶上一整条（长的折两行），图在左下，价钱在右下
      local nmS = nameOf(m)
      local two = CH >= 78
      local nh = two and 32 or 17
      local n1 = text(cardB, nmS, UD2(1, -16, 0, nh), UD2(0, 9, 0, 5), (CH < 62) and TH.S.tiny or TH.S.small, lock and DIM or WHITE)
      n1.Name = "Name"
      n1.TextWrapped, n1.TextYAlignment, n1.TextTruncate = two, Enum.TextYAlignment.Top, Enum.TextTruncate.AtEnd
      n1.ZIndex = 5
      local ph = CH - nh - 9   -- 图的高；弹种图是横的（92 × 40）、改装图标是方的
      local img = Instance.new("ImageLabel")
      img.Name = "Pic"
      img.BackgroundTransparency = 1
      img.ScaleType = Enum.ScaleType.Fit
      img.Size = m.shell and UD2(0, math.floor(math.min(CW * 0.5, ph * 2.3)), 0, ph) or UD2(0, math.min(ph + 4, CW - 66), 0, ph + (two and 6 or 0))   -- 右下角留给价钱
      img.AnchorPoint, img.Position = V2(0, 1), UD2(0, 6, 1, -4)
      img.ZIndex = 4
      img.Parent = cardB
      putPic(img, m)
      if lock then
        img.ImageTransparency = 0.45
        img.ImageColor3 = RGB(140, 142, 144)
      end
      -- 右下：装上了打勾；别的 图标 + 数（研究点 / 金币）
      local cost, price = WM.cost(it, m), WM.price(it, m)
      local si = STI[st]
      local s2 = (st == "res") and fmtNum(price) or ((st ~= "own") and fmtNum(cost) or "")
      local v = K.text(cardB, s2, TH.S.small, (st == "cur" or st == "res") and GOLD or (lock and FAINT or DIM), UD2(0, 70, 0, 16), UD2(1, -76, 1, -20), Enum.TextXAlignment.Right, "num")
      v.Name = "State"
      v.ZIndex = 4
      local tw = #s2 * TH.S.small * 0.48
      pcall(function() if v.TextBounds.X > 0 then tw = v.TextBounds.X end end)
      local ic = K.icon(cardB, si[1], 13, si[2], true, 4)
      ic.AnchorPoint, ic.Position = V2(1, 0.5), UD2(1, -6 - ((s2 ~= "") and (tw + 5) or 0), 1, -12)
      if st == "cur" or (md.cur == m.key and md.rp > 0) then   -- 研究进度：卡片底边一道琥珀
        local bg, setB = K.bar(cardB, UD2(1, -4, 0, 3), UD2(0, 2, 1, -4), GOLD, 5)
        bg.Name = "Bar"
        setB(md.rp / math.max(cost, 1), true)
      end
      cardB.MouseEnter:Connect(function() TH.tween(bay, { BackgroundTransparency = lock and 0.62 or 0.08 }, "hover", "hover") end)
      cardB.MouseLeave:Connect(function() TH.tween(bay, { BackgroundTransparency = lock and 0.8 or 0.35 }, "hover", "hover") end)
      cardB.MouseButton1Click:Connect(function()
        view.sel = m.key
        refresh()
      end)
      cardB.Parent = scroll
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
              local col = md.done[src.key] and DIM or RGB(64, 68, 71)
              local arrow = text(scroll, "▼", UD2(0, 14, 0, 10), UD2(0, b.x + CW / 2 - 7, 0, b.y - 10), 10, col, Enum.TextXAlignment.Center)
              arrow.ZIndex = 2
              if math.abs(a.x - b.x) < 1 then
                frame(scroll, UD2(0, 2, 0, b.y - (a.y + CH) - 6), UD2(0, a.x + CW / 2 - 1, 0, a.y + CH), col, 0).ZIndex = 2
              else
                local my = a.y + CH + 7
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
    -- 没开的级：这一行顶上写还差几项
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
        K.lockNote(scroll, "Locked_" .. t, L("需安装 ", "Requires tier ") .. (ROMAN[t - 1] or "") .. L(" 级改装  ", " modifications  ") .. have .. " / " .. need, UD2(0, GUT + 6, 0, rowY[t] + 5), 4)
      end
    end
    scroll.CanvasSize = UD2(0, (x > availW) and (x + 8) or 0, 0, totalH + 8)
    scroll.ScrollingDirection = (x > availW) and Enum.ScrollingDirection.XY or Enum.ScrollingDirection.Y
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
    local sc1 = card:FindFirstChildOfClass("UIScale")
    local w = scroll.AbsoluteSize.X / math.max(sc1 and sc1.Scale or 1, 0.05)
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

-- 飞机的挂载表（战雷机库的「挂载」窗口，LoadoutWin.lua）：python3 tools/mock/run.py tools/mock/loadoutwin.lua
--   用户 12-01（战雷机库挂载窗口的截图）：「主页飞机挂载ui复刻这个 导弹也要用这个角度 实拍图」
--   ① 机库里选中歼-10C：「挂载」键（选地面车时看不见）→ 挂载表；背后是机库里停着的这一架（机库的阵容卡那几层收起来），标题「挂载 - 歼-10C」
--   ② 表：表头一列一个挂点（编号）；「对空中目标」「对地面目标」分组，一套预设一行（名字下面写 ×N 一共几枚），一列一个挂点；
--      有弹的格子是圆形的写实小图（StorePics），底色按类别（对空灰绿、对地橙褐），多联挂架写 ×N；现在装着的那一行打 ✓、开窗就选中
--   ③ 右边：选中那一套的名字、挂了什么，「性能参数变化」五行（空重、寄生阻力、最大速度、爬升速率、回转时间：变差红、变好绿），一行小注
--   ④ 点对地那一行：选中、右边换、背后的飞机换成这一套（还没存）；「返回」不换、关窗、背后换回存着的那套
--   ⑤ 筛选：炸弹 → 只剩挂炸弹的方案；全部 → 回来；收藏标记：存进服务器、行上一颗星、键变「取消收藏标记」，筛选「收藏」只剩它
--   ⑥ 复制：存成编组方案 #1（服务器 tree.sets）、表里多一行并选中；「选择」：即时存（客户端、服务器）、关窗；再开 ✓ 在那一行
--   ⑦ 双击一行直接换上、关窗；Esc 关窗；「创建」关窗、开整备的挂载页
--   ⑧ 按科技树的版本：出击页那种（机库停着别的）打开 F-16A——自己画 3D、只有 F-16A 那几套（没有 AIM-120 / AIM-9X），米格-29G 有 R-73
--   ⑨ 收藏标记的服务器校验：不认得的预设键不收
local T = dofile(MOCK_DIR .. "/common.lua")
local R, Enum = T.R, T.Enum
local check = T.check

T.wtMode = true
T.matchMode = true
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
G.Config.Match.wait = 600   -- 不让它开局（只在机库里看）
T.runUntil(function() return G.worldReady end, 900)
local RS = R.services.ReplicatedStorage
local TT = R.require(RS:FindFirstChild("TechTree"))
local AD = R.require(RS:FindFirstChild("AirDefs"))
local Theme = R.require(RS:FindFirstChild("Theme"))
local me = T.join("P1", 9573, true)
T.runUntil(function() return G.round ~= nil end, 30)
local P = G.P[me]
local C = T.C
T.leaveMenu()
T.runUntil(function() return G.rangeReady == true and T.findNamed("HangarGo") ~= nil end, 120, 1 / 10)
R.run(1)

local KEY = "cn_j10c"
local it = TT.byKey[KEY]
local d = AD.get(it.play, KEY)   -- 科技树那一版（歼-10C）
local function same(a, b)
  if type(a) ~= "table" or type(b) ~= "table" then return false end
  for i = 1, #(d.st or {}) do if (a[i] or false) ~= (b[i] or false) then return false end end
  return true
end
local function sig(load)
  local s = {}
  for i = 1, #(d.st or {}) do s[i] = (load and load[i]) or "" end
  return table.concat(s, ",")
end
local function airOnly(load)
  for _, wid in ipairs(load or {}) do
    local w = wid and AD.W[wid]
    if w and w.kind ~= "aam" and w.kind ~= "tank" then return false end
  end
  return true
end
local gui = C.loadoutGui
local function named(name, root)
  for _, x in ipairs((root or gui):GetDescendants()) do if x.Name == name then return x end end
  return nil
end
local function vis(x) return x ~= nil and T.visible(x) end
local function stateSel() local s = C.loadoutState() return s.sel end

print("① 机库里选中歼-10C，点「挂载」")
T.act("redeem", "Zhengyongshuo")   -- 全部解锁
R.run(1)
local starter = TT.starter("cn", "ground")
T.act("treeLineup", "cn", { starter.key, KEY })
R.run(1)
local card0 = T.findNamed("Line_" .. starter.key)
if card0 then T.press(card0) R.run(0.5) end
local lb = me.PlayerGui:FindFirstChild("LoadoutBtn", true)
check(lb ~= nil and not T.visible(lb), "选中地面车：「挂载」键收着")
local card = T.findNamed("Line_" .. KEY)
if card then T.press(card) R.run(0.5) end
check(lb ~= nil and T.visible(lb), "选中歼-10C：「挂载」键出来了")
check(gui ~= nil and not gui.Enabled, "挂载表还没开")
-- 12-02（用户「我也不知道飞机在哪设置挂载」）：阵容卡片上有挂点的飞机右上角一个「挂载」键，地面车没有；点了直接开挂载表
local cardN, card0N = T.findNamed("Line_" .. KEY), T.findNamed("Line_" .. starter.key)   -- 点过以后阵容重画了：重新找
local chip = cardN and cardN:FindFirstChild("LoadoutChip")
local chip0 = card0N and card0N:FindFirstChild("LoadoutChip")
check(chip ~= nil and T.visible(chip) and chip0 == nil, "阵容卡片：歼-10C 上有「挂载」键，地面车没有")
if chip then T.press(chip) R.run(0.8) end
check(gui ~= nil and gui.Enabled and C.loadoutOpen(), "点卡片上的「挂载」开了挂载表")
if C.loadoutOpen() then T.press(named("Back")) R.run(0.8) end
check(gui ~= nil and not gui.Enabled, "「返回」关上")
local shown0 = C.hangarShown and C.hangarShown()
if lb then T.press(lb) R.run(0.8) end
check(gui ~= nil and gui.Enabled and C.loadoutOpen(), "点「挂载」开了挂载表")
local st0 = C.loadoutState()
check(st0.hangar == true and C.hangarParts.wsOn == true and not C.hangarParts.row.Visible, "背后是机库里停着的这一架，阵容卡那几层收起来了")
local title = named("Title")
check(title ~= nil and title.Text:find(it.name, 1, true) ~= nil and T.say(named("Panel")):find("挂载", 1, true) ~= nil, "标题写机名、下面写「挂载」（" .. tostring(title and title.Text) .. "）")
local panel = named("Panel")
check(panel ~= nil and panel.Position.Y.Offset >= 300, "窗口是屏幕下面一整条面板（上面让给飞机）")

print("② 表：挂点编号、分组、一套一行、写实小图")
local nNum = 0
for _, x in ipairs(named("GridHead"):GetChildren()) do if x.Name:match("^Num_%d+$") then nNum = nNum + 1 end end
check(nNum == #d.st, "表头一列一个挂点（" .. nNum .. " / " .. #d.st .. "）")
local gA, gG = named("GroupAir"), named("GroupGnd")
check(gA ~= nil and T.say(gA):find("对空中目标", 1, true) and gG ~= nil and T.say(gG):find("对地面目标", 1, true) and gG.Position.Y.Offset > gA.Position.Y.Offset,
  "分组：对空中目标在前、「对地面目标」一行隔开")
local nRows, cellsOk, gnd, air = 0, true, nil, nil
for _, pr in ipairs(d.presets) do
  local r = named("Preset_" .. pr.key)
  if r then
    nRows = nRows + 1
    local nc = 0
    for _, c in ipairs(r:GetChildren()) do if c.Name:match("^Cell_%d+$") then nc = nc + 1 end end
    if nc ~= #d.st then cellsOk = false end
    local load = AD.presetLoad(d, pr.key)
    if airOnly(load) then air = air or pr.key else gnd = gnd or pr.key end
  end
end
check(nRows == #d.presets, string.format("一套预设一行（%d / %d）", nRows, #d.presets))
check(cellsOk, "每行 " .. #d.st .. " 格（一个挂点一格）")
check(air ~= nil and gnd ~= nil, "有对空的（" .. tostring(air) .. "）也有对地的（" .. tostring(gnd) .. "）")
local first = d.presets[1].key
local r1 = named("Preset_" .. first)
local nPic, nDisc, picNames, tintAir = 0, 0, {}, nil
for _, x in ipairs(r1:GetDescendants()) do
  if x.Name == "Disc" then
    nDisc = nDisc + 1
    tintAir = tintAir or x.BackgroundColor3
  end
  if x.Name == "Pic" and x:GetAttribute("StorePic") then nPic = nPic + 1 picNames[#picNames + 1] = x:GetAttribute("StorePic") end
end
local nLoaded = 0
for _, w in ipairs(AD.presetLoad(d, first)) do if w then nLoaded = nLoaded + 1 end end
check(nDisc == nLoaded and nPic == nLoaded, string.format("「%s」：挂了东西的 %d 格都是圆形写实小图（%s）", first, nPic, table.concat(picNames, " ")))
local rg = named("Preset_" .. gnd)
local tintGnd = nil
for _, x in ipairs(rg:GetDescendants()) do
  if x.Name == "Disc" and x.Parent:GetAttribute("Store") and AD.W[x.Parent:GetAttribute("Store")].kind ~= "aam" and AD.W[x.Parent:GetAttribute("Store")].kind ~= "tank" then tintGnd = x.BackgroundColor3 end
end
check(tintAir ~= nil and tintGnd ~= nil and tintAir.G > tintAir.R and tintGnd.R > tintGnd.G, "圆底按类别：对空灰绿、对地橙褐")
local multi = false
for _, x in ipairs(r1:GetDescendants()) do if x.Name == "Count" and x.Text:find("×", 1, true) then multi = true end end
local wantMulti = false
for i, wid in ipairs(AD.presetLoad(d, first)) do if wid and AD.count(d.st[i], wid) > 1 then wantMulti = true end end
check(multi == wantMulti, "多联挂架写 ×N（机腹霹雳-12 双联）")
local sub1 = named("Sub", r1)
check(sub1 ~= nil and sub1.Text:find("×", 1, true) ~= nil, "名字下面写一共几枚（" .. tostring(sub1 and sub1.Text) .. "）")
check(named("CurTag", r1) ~= nil and stateSel() ~= nil and stateSel().key == first, "没存过：第一套打 ✓、开窗就选中它")

print("③ 右边：名字、性能参数变化")
local sn = named("SelName")
check(sn ~= nil and sn.Text ~= "" and sn.Text == C.T("preset." .. first), "选中那一套的名字（" .. tostring(sn and sn.Text) .. "）")
check(T.say(named("PerfHead")):find("性能参数变化", 1, true) ~= nil, "「性能参数变化」")
local function pv(id) local r = named("PerfRow_" .. id) return r and named("Val", r) end
local function pm(id) local r = named("PerfRow_" .. id) local m = r and named("Mark", r) return m and m.TextColor3 end   -- 变差的红三角、变好的绿三角
local vm, vd, vv, vc, vt = pv("m"), pv("d"), pv("v"), pv("c"), pv("t")
check(vm and vm.Text:sub(1, 1) == "+" and vm.Text:find("千克", 1, true) and pm("m") == Theme.C.BAD, "空重变多（红）：" .. tostring(vm and vm.Text))
check(vd and vd.Text:sub(1, 1) == "+" and vd.Text:find("千克力", 1, true) and vd.Text:match("%d%.%d%d%d%d%d"), "寄生阻力（五位小数、千克力）：" .. tostring(vd and vd.Text))
check(vv and vv.Text:sub(1, 1) == "-" and vv.Text:find("km/h", 1, true) and pm("v") == Theme.C.BAD, "最大速度变少（红）：" .. tostring(vv and vv.Text))
check(vc and vt and vc.Text ~= "—" and vt.Text ~= "—", "爬升速率、回转时间也写了（" .. tostring(vc and vc.Text) .. "；" .. tostring(vt and vt.Text) .. "）")
check(named("Note") ~= nil and named("Note").Text ~= "", "一行小注：" .. tostring(named("Note") and named("Note").Text))
local nBtn = 0
for _, n in ipairs({ "Back", "Filter", "Copy", "Create", "Fav", "Select" }) do if vis(named(n)) then nBtn = nBtn + 1 end end
check(nBtn == 6 and T.say(named("Back")) == "返回" and T.say(named("Select")) == "选择" and T.say(named("Fav")) == "添加收藏标记", "底下六个键：返回 / 筛选 / 复制 / 创建、添加收藏标记 / 选择")

print("④ 点对地那一行：选中、背后的飞机换上；「返回」不换")
T.press(rg)
R.run(1)
check(stateSel() and stateSel().key == gnd, "选中了对地那一行（" .. tostring(stateSel() and stateSel().key) .. "）")
check(named("SelName").Text == C.T("preset." .. gnd), "右边换成它的名字")
check(C.hangarShown() == KEY .. "|" .. sig(AD.presetLoad(d, gnd)), "背后机库里的飞机换成了这一套（" .. tostring(C.hangarShown()) .. "）")
local tl = C.treeState().load and C.treeState().load[KEY]
check(tl == nil, "还没存（选中不是换上）")
T.press(named("Back"))
R.run(1)
check(not gui.Enabled, "「返回」关窗")
check(C.hangarShown() == shown0 and C.hangarParts.wsOn ~= true, "背后换回存着的那套、机库界面放回来（" .. tostring(C.hangarShown()) .. "）")

print("⑤ 筛选、收藏标记")
T.press(lb)
R.run(0.8)
T.press(named("Filter"))
R.run(0.3)
local fp = named("FilterPop")
local nF = 0
for _, x in ipairs(fp:GetChildren()) do if x.Name:match("^F_") then nF = nF + 1 end end
check(vis(fp) and nF == 7, "「筛选」：全部 / 空空导弹 / 空地导弹 / 炸弹 / 火箭弹 / 副油箱 / 收藏（" .. nF .. "）")
T.press(named("F_bomb"))
R.run(0.5)
local okB, nVis = true, 0
for _, pr in ipairs(d.presets) do
  local r = named("Preset_" .. pr.key)
  if r then
    nVis = nVis + 1
    local hasBomb = false
    for _, w in ipairs(AD.presetLoad(d, pr.key)) do if w and AD.W[w].kind == "bomb" then hasBomb = true end end
    if not hasBomb then okB = false end
  end
end
check(okB and nVis >= 1 and nVis < #d.presets and T.say(named("Filter")):find("炸弹", 1, true), "筛选「炸弹」：只剩挂炸弹的 " .. nVis .. " 套")
T.press(named("Filter"))
R.run(0.2)
T.press(named("F_all"))
R.run(0.5)
local nAll = 0
for _, pr in ipairs(d.presets) do if named("Preset_" .. pr.key) then nAll = nAll + 1 end end
check(nAll == #d.presets and T.say(named("Filter")) == "筛选", "「全部」：都回来了")
T.press(named("Preset_" .. gnd))
R.run(0.6)
T.press(named("Fav"))
R.run(0.6)
local fv = P.data.tree.fav and P.data.tree.fav[KEY]
check(fv ~= nil and fv[gnd] == true and C.treeFav(KEY, gnd), "收藏标记存进服务器（tree.fav）")
local rg2 = named("Preset_" .. gnd)
check(vis(named("Star", rg2)) and T.say(named("Fav")) == "取消收藏标记", "这一行一颗星，键变「取消收藏标记」")
T.press(named("Filter"))
R.run(0.2)
T.press(named("F_fav"))
R.run(0.5)
local favRows = {}
for _, e in ipairs(C.loadoutState().rows) do if e.r and e.r.Parent then favRows[#favRows + 1] = e.r.Name end end
check(#favRows == 1 and favRows[1] == "Preset_" .. gnd, "筛选「收藏」只剩它（" .. table.concat(favRows, ",") .. "）")
T.press(named("Filter"))
R.run(0.2)
T.press(named("F_all"))
R.run(0.5)

print("⑥ 复制、选择")
T.press(named("Preset_" .. gnd))
R.run(0.6)
T.press(named("Copy"))
R.run(1)
local ss = P.data.tree.sets and P.data.tree.sets[KEY] and P.data.tree.sets[KEY]["1"]
check(ss ~= nil and same(ss.l, AD.presetLoad(d, gnd)), "「复制」：服务器存档 tree.sets 记着这一套（编组方案 #1）")
check(named("Custom_1") ~= nil and stateSel() and stateSel().kind == "custom" and stateSel().slot == 1, "表里多一行「编组方案 #1」、选中它")
T.press(named("Preset_" .. gnd))
R.run(0.6)
T.press(named("Select"))
R.run(1)
local cl = C.treeState().load and C.treeState().load[KEY]
check(cl ~= nil and cl.p == gnd and same(cl.l, AD.presetLoad(d, gnd)), "「选择」：客户端存了对地那套（" .. tostring(cl and cl.p) .. "）")
local sv = P.data.tree.load and P.data.tree.load[KEY]
check(sv ~= nil and sv.p == gnd and same(sv.l, AD.presetLoad(d, gnd)), "服务器存档也是（" .. tostring(sv and sv.p) .. "）")
check(not gui.Enabled and C.hangarShown() == KEY .. "|" .. sig(AD.presetLoad(d, gnd)), "关窗、机库里摆的是新的这套")
T.press(lb)
R.run(0.8)
check(named("CurTag", named("Preset_" .. gnd)) ~= nil and stateSel().key == gnd, "再开：✓ 在对地那一行、选中它")

print("⑦ 双击换上、Esc、创建")
local ra = named("Preset_" .. air)
T.press(ra)
T.press(ra)
R.run(1)
check(not gui.Enabled and C.treeState().load[KEY].p == air, "双击对空那一行：直接换上、关窗")
T.press(lb)
R.run(0.8)
T.tap(Enum.KeyCode.Escape)
R.run(0.4)
check(not gui.Enabled, "Esc 关窗")
T.press(lb)
R.run(0.8)
T.press(named("Create"))
R.run(1.2)
local Wk, wst = C.workshopState()
check(not gui.Enabled and Wk.on and wst ~= nil and wst.key == KEY, "「创建」：挂载表关了、整备的挂载页开了（" .. tostring(wst and wst.key) .. "）")
T.key(Enum.KeyCode.Escape, true)
T.key(Enum.KeyCode.Escape, false)
R.run(0.6)
T.key(Enum.KeyCode.Escape, true)
T.key(Enum.KeyCode.Escape, false)
R.run(1)

print("⑧ 按科技树的版本：F-16A（机库停着别的：自己画 3D）、米格-29G")
local okA = false
R.as("client", function() okA = C.openLoadout("us_f16a") end)
R.run(1)
local s8 = C.loadoutState()
check(okA and gui.Enabled and s8.hangar == false and vis(named("Hero")), "F-16A：机库停着歼-10C，上半屏自己画 3D")
local f16a = AD.get("f16", "us_f16a")
local legal, bad = {}, {}
for _, s in ipairs(f16a.st) do for _, w in ipairs(s.opts) do legal[w] = true end end
for _, x in ipairs(gui:GetDescendants()) do
  local w = x:GetAttribute("Store")
  if w and not legal[w] then bad[#bad + 1] = w end
end
local nPre = 0
for _, pr in ipairs(f16a.presets) do if named("Preset_" .. pr.key) then nPre = nPre + 1 end end
check(#bad == 0 and nPre == #f16a.presets and not legal.aim120 and not legal.aim9x, "F-16A 只有它自己那几套（" .. nPre .. "），格子里没有 AIM-120 / AIM-9X" .. ((#bad > 0) and ("：" .. table.concat(bad, ",")) or ""))
R.as("client", function() C.closeLoadout() end)
R.as("client", function() C.openLoadout("de_mig29g") end)
R.run(1)
local has73 = false
for _, x in ipairs(gui:GetDescendants()) do if x:GetAttribute("Store") == "r73" then has73 = true end end
check(has73, "米格-29G 的格子里有 R-73（俄系米格-29 没有）")
R.as("client", function() C.closeLoadout() end)
R.run(0.3)

print("⑨ 收藏标记的服务器校验")
T.act("treeLoadFav", KEY, "nope", true)
T.act("treeLoadFav", KEY, "c2", true)
T.act("treeLoadFav", "nope_key", "aa", true)
R.run(0.5)
local fv2 = P.data.tree.fav and P.data.tree.fav[KEY] or {}
check(fv2.nope == nil and fv2.c2 == true and (P.data.tree.fav or {}).nope_key == nil, "不认得的预设键、不认得的车不收；自定义方案 c2 收")
T.act("treeLoadFav", KEY, gnd, false)
R.run(0.4)
check(P.data.tree.fav[KEY][gnd] == nil, "去掉收藏标记")
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | ", 1, math.min(#R.errors, 3)))
T.summary()

-- 出击阵容能卸下（12-18 用户「已经装了的载具没法卸下」）：python3 tools/mock/run.py tools/mock/lineupout.lua
--   ① 机库阵容卡：选中的那张左上角有移出键（×），别的卡平时不显示、鼠标移上去才显示
--   ② 点 × 移出第 2 位：后面的车往前挪；乘员跟着车走（原来第 3 位那辆还是它的乘员），被移出的车的乘员挪到空位上，放回来又是它的
--   ③ 最后一辆地面车：× 点了不移（提示一行）；服务器收到一辆地面车都没有的阵容不收
--   ④ 科技树：阵容满了，详情里「换下第 N 位：车名」（N = 机库里选中的那一位），点了换上，新车接那一位的乘员
--   ⑤ 局内选车（S.pick）：阵容卡上没有 ×
local T = dofile(MOCK_DIR .. "/common.lua")
local R = T.R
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
local me = T.join("P1", 9574, true)
T.runUntil(function() return G.round ~= nil end, 30)
local P = G.P[me]
local C = T.C
T.leaveMenu()
T.runUntil(function() return G.rangeReady == true and T.findNamed("HangarGo") ~= nil end, 120, 1 / 10)
R.run(1)

T.act("redeem", "Zhengyongshuo")   -- 全部解锁
R.run(1)
local t = G.treeOf(P)
local gk = {}
for _, it in ipairs(TT.list.cn.ground) do if #gk < 5 then table.insert(gk, it.key) end end
local ak = TT.list.cn.air[1].key
local hk = TT.list.cn.heli[1].key
local function lineup()
  local o = {}
  for _, k in ipairs(t.lineup.cn or {}) do table.insert(o, k) end
  return o
end
local function same(a, b)
  if #a ~= #b then return false end
  for i = 1, #a do if a[i] ~= b[i] then return false end end
  return true
end
local function str(a) return table.concat(a, ",") end
local function crewXp(i)
  local c = t.crew and t.crew.cn and t.crew.cn[tostring(i)]
  return c and c.xp or nil
end
local function anyNamed(name, root)
  for _, d in ipairs((root or me.PlayerGui):GetDescendants()) do if d.Name == name then return d end end
end
local toasts = {}
local toast0 = C.toast
C.toast = function(text, kind)
  toasts[#toasts + 1] = text
  if toast0 then return toast0(text, kind) end
end
local function refresh() R.as("client", function() if C.refreshLineup then C.refreshLineup() end end) end

print("① 阵容卡上的移出键")
T.act("treeLineup", "cn", { gk[1], gk[2], ak, gk[3] })
R.run(1)
check(same(lineup(), { gk[1], gk[2], ak, gk[3] }), "阵容摆好：" .. str(lineup()))
-- 每一位一组乘员，经验不一样（看得出跟没跟车走）
t.crew.cn = { ["1"] = { xp = 100, sk = {} }, ["2"] = { xp = 200, sk = {} }, ["3"] = { xp = 300, sk = {} }, ["4"] = { xp = 400, sk = {} } }
R.as("client", function() C.hangarSelect(1) end)
R.run(0.3)
local c1, c2 = anyNamed("Line_" .. gk[1]), anyNamed("Line_" .. gk[2])
local x1 = c1 and c1:FindFirstChild("RemoveChip")
local x2 = c2 and c2:FindFirstChild("RemoveChip")
check(x1 ~= nil and T.visible(x1), "选中的第 1 位：左上角有 ×")
check(x2 ~= nil and not T.visible(x2), "没选中的第 2 位：× 平时收着")
if c2 then R.as("client", function() c2.MouseEnter:Fire(100, 100) end) end
check(x2 ~= nil and T.visible(x2), "鼠标移上第 2 位：× 出来了")
if c2 then R.as("client", function() c2.MouseLeave:Fire(100, 100) end) end
check(x2 ~= nil and not T.visible(x2), "移开：又收起来")
local nm1 = c1 and c1:FindFirstChild("VehName")
check(nm1 ~= nil and nm1.Position.X.Offset >= 20, "车名往右让开 ×（不叠在一起）")

print("② 点 × 移出第 2 位：后面的往前挪，乘员跟车走")
R.as("client", function() C.hangarSelect(2) end)
R.run(0.3)
c2 = anyNamed("Line_" .. gk[2])
x2 = c2 and c2:FindFirstChild("RemoveChip")
check(x2 ~= nil and T.visible(x2), "选中第 2 位：× 出来了")
if x2 then T.press(x2) end
R.run(0.2)
check(anyNamed("Line_" .. gk[2]) == nil, "点了马上从阵容卡里没了（不等服务器）")
R.run(1)
check(same(lineup(), { gk[1], ak, gk[3] }), "服务器的阵容：" .. str(lineup()))
check(same(C.treeState().lineup.cn or {}, { gk[1], ak, gk[3] }), "客户端读回来的一样")
check(crewXp(1) == 100 and crewXp(2) == 300 and crewXp(3) == 400,
  string.format("乘员跟着车走：第 1～3 位经验 %s / %s / %s（该是 100 / 300 / 400）", tostring(crewXp(1)), tostring(crewXp(2)), tostring(crewXp(3))))
check(crewXp(4) == 200, "被移出的车的乘员挪到空位（第 4 位，经验 " .. tostring(crewXp(4)) .. "）")
check(G.treeCrewOf(P, gk[3]).xp == 400, "出车时按车找乘员：原第 4 位那辆还是经验 400")
check(#(C.hangarParts.row:GetChildren()) >= 5 and anyNamed("Empty_4") ~= nil and anyNamed("Empty_5") ~= nil, "后面两格是空位")
-- 放回来：科技树里点这一辆「放进出击阵容」，接回原来那组乘员
R.as("client", function() C.openTechTree() end)
R.run(0.4)
local panel = C.treeGui
local nat = anyNamed("Nat_cn", panel)
if nat then T.press(nat) R.run(0.3) end
local brg = anyNamed("Br_ground", panel)
if brg then T.press(brg) R.run(0.3) end
local card = anyNamed("Card_" .. gk[2], panel)
if card then T.press(card) R.run(0.3) end
local inB = anyNamed("LineupIn", panel)
check(inB ~= nil and T.visible(inB), "科技树详情：「放进出击阵容」")
if inB then T.press(inB) end
R.run(1)
check(same(lineup(), { gk[1], ak, gk[3], gk[2] }), "放回来了（排在最后）：" .. str(lineup()))
check(G.treeCrewOf(P, gk[2]).xp == 200, "放回来的车接回原来那组乘员（经验 " .. tostring(G.treeCrewOf(P, gk[2]).xp) .. "）")

print("③ 最后一辆地面车不移")
T.act("treeLineup", "cn", { gk[1], ak })
R.run(1)
check(same(lineup(), { gk[1], ak }), "阵容只剩一辆地面车 + 一架飞机")
R.as("client", function() C.hangarSelect(1) end)
R.run(0.3)
c1 = anyNamed("Line_" .. gk[1])
x1 = c1 and c1:FindFirstChild("RemoveChip")
local nT = #toasts
if x1 then T.press(x1) end
R.run(1)
check(same(lineup(), { gk[1], ak }), "点 × 没移（" .. str(lineup()) .. "）")
check(anyNamed("Line_" .. gk[1]) ~= nil, "卡片还在")
check(#toasts > nT and tostring(toasts[#toasts]):find("地面", 1, true) ~= nil, "提示一行：" .. tostring(toasts[#toasts]))
T.act("treeLineup", "cn", { ak })
R.run(1)
check(same(lineup(), { gk[1], ak }), "服务器收到只有飞机的阵容：不收（" .. str(lineup()) .. "）")
-- 科技树详情里这一辆：不给「移出」，写原因
card = anyNamed("Card_" .. gk[1], panel)
if card then T.press(card) R.run(0.3) end
check(anyNamed("LineupOut", panel) == nil, "科技树详情：最后一辆地面车没有「移出出击阵容」")
-- 飞机能移出（还剩一辆地面车）
local ca = anyNamed("Line_" .. ak)
if ca then T.press(ca) R.run(0.3) end
ca = anyNamed("Line_" .. ak)
local xa = ca and ca:FindFirstChild("RemoveChip")
if xa then T.press(xa) end
R.run(1)
check(same(lineup(), { gk[1] }), "飞机移出了：" .. str(lineup()))

print("④ 科技树：阵容满了，换下选中的那一位")
T.act("treeLineup", "cn", { gk[1], gk[2], gk[3], ak, hk })
R.run(1)
check(#lineup() == 5, "阵容满了：" .. str(lineup()))
t.crew.cn = { ["1"] = { xp = 11, sk = {} }, ["2"] = { xp = 22, sk = {} }, ["3"] = { xp = 33, sk = {} }, ["4"] = { xp = 44, sk = {} }, ["5"] = { xp = 55, sk = {} } }
R.as("client", function() C.hangarSelect(2) end)
R.run(0.3)
card = anyNamed("Card_" .. gk[4], panel)
if card then T.press(card) R.run(0.3) end
local sw = anyNamed("LineupSwap", panel)
check(sw ~= nil and T.visible(sw) and sw.Text:find("2", 1, true) ~= nil, "详情：「" .. tostring(sw and sw.Text) .. "」")
check(anyNamed("LineupIn", panel) == nil, "满了不给「放进」")
-- 阵容卡上选别的一位：详情里跟着换
local c3 = anyNamed("Line_" .. gk[3])
if c3 then T.press(c3) R.run(0.3) end
sw = anyNamed("LineupSwap", panel)
check(sw ~= nil and sw.Text:find("3", 1, true) ~= nil, "阵容卡选了第 3 位：「" .. tostring(sw and sw.Text) .. "」")
if sw then T.press(sw) end
R.run(1)
check(same(lineup(), { gk[1], gk[2], gk[4], ak, hk }), "第 3 位换成了新车：" .. str(lineup()))
check(G.treeCrewOf(P, gk[4]).xp == 33 and G.treeCrewOf(P, gk[2]).xp == 22 and G.treeCrewOf(P, hk).xp == 55,
  "新车接那一位的乘员（经验 " .. tostring(G.treeCrewOf(P, gk[4]).xp) .. "），别的不动")
-- 飞机换飞机：选中飞机那一位、点一架没在阵容里的飞机
local ak2 = TT.list.cn.air[2] and TT.list.cn.air[2].key
if ak2 then
  local ca2 = anyNamed("Line_" .. ak)
  if ca2 then T.press(ca2) R.run(0.3) end
  local bra = anyNamed("Br_air", panel)
  if bra then T.press(bra) R.run(0.3) end
  card = anyNamed("Card_" .. ak2, panel)
  if card then T.press(card) R.run(0.3) end
  sw = anyNamed("LineupSwap", panel)
  check(sw ~= nil and sw.Text:find("4", 1, true) ~= nil, "飞行单位满两个：换下选中的那架（" .. tostring(sw and sw.Text) .. "）")
  if sw then T.press(sw) end
  R.run(1)
  check(same(lineup(), { gk[1], gk[2], gk[4], ak2, hk }), "飞机换上了：" .. str(lineup()))
end
R.as("client", function() if C.hangarParts.closeTree then C.hangarParts.closeTree() end end)
R.run(0.5)

print("⑤ 局内选车：阵容卡上没有 ×")
local S0 = C.S
R.as("client", function()
  C.S = { pick = true, wt = {} }
  C.refreshLineup()
end)
R.run(0.2)
local anyChip = false
for _, d in ipairs(C.hangarParts.row:GetDescendants()) do if d.Name == "RemoveChip" then anyChip = true end end
check(not anyChip, "局内（这一局的阵容定住了）不能移出")
R.as("client", function()
  C.S = S0
  C.refreshLineup()
end)
R.run(0.2)
anyChip = false
for _, d in ipairs(C.hangarParts.row:GetDescendants()) do if d.Name == "RemoveChip" then anyChip = true end end
check(anyChip, "回到局外：× 回来了")

check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | ", 1, math.min(#R.errors, 3)))
T.summary()

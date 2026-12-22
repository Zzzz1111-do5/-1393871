-- 飞机试驾（用户 11-27「飞机试驾不了」）：python3 tools/mock/run.py tools/mock/wttestair.lua
--   真游戏开着匹配（Config.Match.on）：没进局的人在「匹配中」的机库里，这里照这个跑（T.matchMode）——
--   ① 机库底下阵容里的飞机卡能选（原来 S.wt 一直有、这一局没出过地面车就整张卡禁选，点了不理，右边「试驾」只能开地面车）；
--      选中飞机点右边「试驾」：坐进这架飞机，在空中出发（12-01 用户「飞机不是从天上召唤来的 还是在地面上走」：原来停在训练场跑道东头、
--      自己滑跑起飞）——在靶区南边朝北、靶区在正前方、带着速度在飞，服务器不往回拉、飞机没坏、没报错；
--      能开炮打靶（原来「匹配中」服务器、客户端都按没开战不让打）；长按 H 回机库
--   ② 阵容里的直升机也能选、试驾：停在训练场直升机坪，拉总距飞起来
--   ③ 科技树里点挂火箭巢的苏-25「试驾」：飞行物理的质量照真机（原来火箭巢按「巢里几发 × 一整个装满的巢」算：凭空重 27 吨、
--      43 吨推不动），在空中出发；按 F 打得出挂着的弹
--   ④ 地面车试驾在「匹配中」也能开炮；打空待发弹架以后会从车体弹架补回来（试驾审查 3：原来回补只在开战以后跑）
--   ⑤ 大飞机（轰-6K）一样在空中出生、在飞——在靶区南边朝北进场、炸弹落点还没到靶子，先送过去的是空中那一片
--      （后续审查 1、2：原来在靶区中心正上方出来、预加载的是跑道东头）
--   ⑥ 无人机 MQ-9：在空中出生，操作员站在跑道南边的地上、钉住；固定翼试驾不再走摆跑道那条路（G.spawnAircraft 出错也照样在空中出来）
--   ① 里还查手机：摇杆往前推机头往下、往回拉机头往上（试驾审查 8：原来 Fly.lua pitchIn = mv.Z，反着）
--   局内选车（这一局算他的）照旧禁选飞机、没有「试驾」、服务器也不让试驾：tools/mock/match.lua ②
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)   -- 跑得久：一行一行写出来（重定向到文件时也看得见进度）
local R, Enum = T.R, T.Enum
local check = T.check

T.mapName = "city"
T.wtMode = true
T.matchMode = true
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local RS = R.services.ReplicatedStorage
local TT = R.require(RS:FindFirstChild("TechTree"))
local me = T.join("P1", 9561, true)
T.runUntil(function() return G.round ~= nil end, 30)
local P = G.P[me]
local C = T.C
T.leaveMenu()
T.runUntil(function() return G.rangeReady == true and T.findNamed("HangarGo") ~= nil end, 120, 1 / 10)
R.run(1)
check(G.round.phase == "queue" and not (C.S and C.S.pick), "在匹配中的机库（还没进局）：" .. tostring(G.round.phase))
-- 试驾实际用的靶场（Tech.lua chooseRM）：战场是阿哈加尔、没在打的时候就在这张图上试（SnowRange：G.battleRange），
--   别的时候在训练场区块（MapRange）——跑道、直升机坪、空中靶区都按实际用的那个查（12-01：原来一律按训练场区块查，换图以后对不上）
local RM = (G.testWhere and G.testWhere() == "battle" and G.battleRange) or G.Map.Range
local A = (RM.airfield and RM.airfield()) or (G.Map.BASES and G.Map.BASES.atk and G.Map.BASES.atk.airfield)
print("   试驾在：" .. tostring(G.testWhere and G.testWhere()))

-- 服务器发给客户端的「拉回去」（Air.lua sync 不认客户端报的位置）
local fixSeen = #R.sent
local function fixes()
  local n = 0
  for i = fixSeen + 1, #R.sent do
    local s = R.sent[i]
    if s.name == "Drive" and type(s.args[1]) == "table" and s.args[1].op == "fix" then n = n + 1 end
  end
  fixSeen = #R.sent
  return n
end
local function selName()
  for _, d in ipairs(me.PlayerGui:GetDescendants()) do if d.Name == "SelName" then return d.Text end end
end
-- 服务器第 since 条以后发的试驾提示（Tech.lua testDrive 最后那条 G.msg：tree.testOn / testOnAir / testOnPad / testInAir）——
--   看 R.sent 不看界面（提示条 4 秒就没了，连着几次试驾还会叠着）
local function testMsg(since)
  local k
  for i = since + 1, #R.sent do
    local s = R.sent[i]
    if s.name == "Msg" and type(s.args[2]) == "string" and s.args[2]:find("^tree%.test") then k = s.args[2] end
  end
  return k
end
-- 服务器请客户端预加载过 pos 附近（水平 r 格以内）那一片没有（RequestStreamAroundAsync：模拟器记在 R.streamLog；要 G.streaming 开着）
local function streamNear(pos, r)
  for _, x in ipairs(R.streamLog or {}) do
    if x.op == "around" and x.pl == me and math.sqrt((x.pos.X - pos.X) ^ 2 + (x.pos.Z - pos.Z) ^ 2) < r then return true end
  end
  return false
end
-- 在空中出发：靶区南边、朝北对着靶区（试驾审查后续 1：原来在靶区中心正上方朝北出来——地面靶在正前方 0～1460 格，炸弹要提前 5000 多格松手，
--   一出来就飞过了靶子）；离地 600 格以上、带着速度（不会一出来就失速）
local function approach(st, who)
  local tgt = RM.airTarget()
  local p = st.cf.Position
  local south = p.Z - tgt.Z   -- 北是 −Z
  check(south > 2000 and math.abs(p.X - tgt.X) < 300 and st.cf.LookVector.Z < -0.95,
    string.format("%s在靶区南边 %.0f 格、朝北对着靶区（横着偏 %.0f 格，机头 %.2f）", who, south, p.X - tgt.X, st.cf.LookVector.Z))
end
local function aloft(e, st, who)
  local p = st.cf.Position
  local agl = p.Y - G.Map.height(p.X, p.Z)
  check(e.onGround == false and st.ground == false and agl > 600,
    string.format("%s空中出生：没摆在跑道上，离地 %.0f 格（服务器 onGround = %s）", who, agl, tostring(e.onGround)))
  approach(st, who)
  check(st.spd > st.d.stall * 1.2, string.format("%s带着速度出来（%.0f 格 / 秒，失速 %.0f）", who, st.spd, st.d.stall))
end
-- 出来以后 secs 秒还在飞：没撞地、没失速、服务器没往回拉
local function keepsFlying(e, secs, who)
  fixes()
  R.run(secs)
  local st = C.fly
  local p1 = st and st.cf.Position
  local agl1 = p1 and (p1.Y - G.Map.height(p1.X, p1.Z)) or 0
  check(st ~= nil and not st.crashed and e.alive and not st.ground and agl1 > 400 and st.spd > st.d.stall,
    string.format("%s%d 秒后还在飞（离地 %.0f 格、%.0f 格 / 秒）", who, secs, agl1, st and st.spd or 0))
  local nf = fixes()
  check(nf == 0, who .. "服务器没往回拉（" .. nf .. " 次）")
end
local function backToHangar()
  T.remoteAs(me, "Drive", { op = "exit", hangar = true })
  T.runUntil(function() return not P.alive end, 15)
  T.runUntil(function() return T.findNamed("HangarTest") ~= nil end, 10)
  R.run(1)
end
-- 机头俯仰角（度，抬头为正）、俯仰角速度（飞行物理的 q，抬头为正）
local function nose()
  local st = C.fly
  if not st then return 0, 0 end
  local y = math.max(-1, math.min(1, st.cf.LookVector.Y))
  return math.deg(math.asin(y)), math.deg((st.fm and st.fm.q) or 0)
end
-- 手机（试驾审查 8）：摇杆直接当驾驶杆（Fly.lua jetPhysics：G.mobile 时读 controls:GetMoveVector()；模拟器里摇杆是 R.moveVec）——
--   往前推（MoveVector.Z = −1，同按 W）机头往下，往回拉（Z = +1，同按 S）机头往上。原来 pitchIn = mv.Z，正好反着
local function mobilePitch()
  local mob0 = C.mobile
  C.mobile = true
  R.moveVec = nil
  R.run(0.4)
  local calls0 = R.moveCalls or 0
  local a0 = nose()
  R.moveVec = T.V3(0, 0, -1)
  R.run(0.8)
  local a1, q1 = nose()
  R.moveVec = T.V3(0, 0, 1)
  R.run(1.2)
  local a2, q2 = nose()
  R.moveVec = nil
  C.mobile = mob0
  R.run(0.3)
  check((R.moveCalls or 0) > calls0, string.format("手机：摇杆当驾驶杆（读了 %d 次 MoveVector）", (R.moveCalls or 0) - calls0))
  check(a1 < a0 - 0.5 and q1 < 0, string.format("手机摇杆往前推：机头往下（%.1f° → %.1f°，俯仰角速度 %.1f°/s）", a0, a1, q1))
  check(a2 > a1 + 0.5 and q2 > 0, string.format("手机摇杆往回拉：机头往上（%.1f° → %.1f°，俯仰角速度 %.1f°/s）", a1, a2, q2))
end

print("① 机库阵容里的飞机：选中、右边「试驾」、在空中出发")
-- 11-28 起新账号只白送地面树的一级车（飞机、直升机拿金币买，TechTree.pickStarter 只给 ground）：照原来的规则把这一系的
--   起步飞机、直升机直接写进科技树存档、放进阵容（同 wtbr.lua），再照原样测试驾
do
  local t = G.treeOf(P)
  local L2 = {}
  for _, k in ipairs(G.treeLineup(P)) do table.insert(L2, k) end
  for _, br in ipairs({ "air", "heli" }) do
    local it = TT.pickStarter(TT.list[t.nat][br], br)
    if it and not t.own[it.key] then
      t.res[it.key], t.own[it.key] = true, true
      table.insert(L2, it.key)
    end
  end
  G.ACT.treeLineup(P, t.nat, L2)
  G.treePublish(P)
  R.run(1)
end
local keys = G.treeLineup(P)
local airKey, heliKey
for _, k in ipairs(keys) do
  local it = TT.byKey[k]
  if it and it.branch == "air" and not airKey then airKey = k end
  if it and it.branch == "heli" and not heliKey then heliKey = k end
end
check(airKey ~= nil and heliKey ~= nil, "阵容里有飞机、直升机（" .. table.concat(keys, " ") .. "）")
local card = airKey and T.findNamed("Line_" .. airKey)
check(card ~= nil and card:GetAttribute("Locked") ~= true, "飞机卡没被禁选（匹配中还没进局，原来整张压暗、点了不理）")
if card then T.press(card) R.run(0.5) end
check(airKey ~= nil and selName() == TT.byKey[airKey].name, "点飞机卡：右边选中这架飞机（" .. tostring(selName()) .. "）")
local tb = T.findNamed("HangarTest")
check(tb ~= nil, "右边有「试驾」")
local n0 = #R.sent
if tb then T.press(tb) end
T.runUntil(function() return P.alive and P.vehicle ~= nil and C.fly ~= nil end, 30)
local e = P.vehicle
check(e ~= nil and e.air and e.testDrive and e.treeKey == airKey, "坐进了试驾的飞机（" .. tostring(e and e.def and e.def.id) .. "，原来坐进的是坦克）")
R.run(1)
if e and e.air and C.fly then
  check(testMsg(n0) == "tree.testOnAir", "提示：在空中出发、靶区在正前方（" .. tostring(testMsg(n0)) .. "）")
  aloft(e, C.fly, "")
  keepsFlying(e, 4, "")
  mobilePitch()
  -- 打靶：这一局还在「匹配中」——原来服务器、客户端都按「没开战」不让打（航炮不出弹、导弹炸弹弹「尚未开战」）
  local g0 = e.gunAmmo or 0
  T.mouse(true)
  R.run(1)
  T.mouse(false)
  R.run(0.3)
  check((e.gunAmmo or 0) < g0, string.format("匹配中试驾也能开炮（炮弹 %d → %d）", g0, e.gunAmmo or 0))
end
backToHangar()
check(not P.alive and not P.inTest, "长按 H 回机库")

print("② 阵容里的直升机：选中、试驾、拉总距飞起来")
card = heliKey and T.findNamed("Line_" .. heliKey)
check(card ~= nil and card:GetAttribute("Locked") ~= true, "直升机卡也能选")
if card then T.press(card) R.run(0.5) end
tb = T.findNamed("HangarTest")
n0 = #R.sent
if tb then T.press(tb) end
T.runUntil(function() return P.alive and P.vehicle ~= nil and C.fly ~= nil end, 30)
local eh = P.vehicle
check(eh ~= nil and eh.air and eh.def.kind == "heli" and eh.treeKey == heliKey, "坐进了试驾的直升机（" .. tostring(eh and eh.def and eh.def.id) .. "）")
R.run(1)
if eh and eh.air and C.fly then
  local ph = eh.root.CFrame.Position
  local hp = RM.heliPad(0)
  check(math.abs(ph.X - hp.X) < 120 and math.abs(ph.Z - hp.Z) < 120 and C.fly.ground == true, string.format("停在训练场直升机坪上（偏 %.0f, %.0f）", ph.X - hp.X, ph.Z - hp.Z))
  -- 原来直升机和固定翼一个提示（tree.testOnAir「在训练场跑道上，推油门起飞」）
  check(testMsg(n0) == "tree.testOnPad", "提示：在直升机坪上拉总距起飞（" .. tostring(testMsg(n0)) .. "）")
  fixes()
  local y0 = C.fly.cf.Position.Y
  T.key(Enum.KeyCode.W, true)   -- 直升机 W 提总距（11-28 起同战雷；原来是 E）
  T.runUntil(function() return C.fly == nil or C.fly.cf.Position.Y > y0 + 120 end, 20)
  T.key(Enum.KeyCode.W, false)
  R.run(1)
  local y1 = C.fly and C.fly.cf.Position.Y or y0
  check(y1 > y0 + 100, string.format("拉总距飞起来了（高了 %.0f 格）", y1 - y0))
  local nf = fixes()
  check(nf == 0 and eh.alive, "服务器没往回拉（" .. nf .. " 次）、直升机没坏")
end
backToHangar()

print("③ 科技树里挂火箭巢的苏-25：质量照真机，在空中出发")
R.as("client", function() C.openTechTree() end)
R.run(0.3)
local panel = C.treeGui
local function find(name)
  for _, c in ipairs(panel and panel:GetDescendants() or {}) do if c.Name == name then return c end end
end
local key = "ru_su25"
for _, n in ipairs({ "Nat_ru", "Br_air", "Card_" .. key }) do
  local b = find(n)
  if b then T.press(b) R.run(0.3) end
end
tb = find("TestBtn")
check(tb ~= nil, "科技树详情里有「试驾」")
if tb then T.press(tb) end
T.runUntil(function() return P.alive and P.vehicle ~= nil and C.fly ~= nil end, 30)
local es = P.vehicle
check(es ~= nil and es.air and es.treeKey == key, "坐进了试驾的苏-25（" .. tostring(es and es.def and es.def.id) .. "）")
R.run(1)
if es and es.air and C.fly then
  local AD = R.require(RS:FindFirstChild("AirDefs"))
  local rk = 0
  for i, w in ipairs(es.load or {}) do
    local W = w and AD.W[w]
    if W and W.kind == "rkt" and (es.stores[i] or 0) > 1 then rk = rk + 1 end
  end
  local m = C.flyMass()
  check(rk >= 2 and m > 12000 and m < 20000, string.format("挂着 %d 个火箭巢，质量 %.0f 公斤（真机最大起飞约 1.76 万；原来 4.3 万）", rk, m))
  aloft(es, C.fly, "苏-25：")
  -- 按 F 打挂着的弹（选中的第一种）：匹配中照样打得出去
  local function left()
    local n = 0
    for _, k in ipairs(es.stores or {}) do n = n + k end
    return n
  end
  -- 12-05：选上火箭弹再打（第四十五包起红外弹要先按 R 开导引头、锁上才打得出去——原来按「选中的第一种」打，第一种是 R-60 就打不出去）
  local selW = nil
  for i, w in ipairs(C.fly.wl or {}) do
    if AD.W[w] and AD.W[w].kind == "rkt" then
      C.fly.wi = i
      selW = w
      break
    end
  end
  R.run(0.2)
  local s0 = left()
  T.key(Enum.KeyCode.F, true)
  R.run(0.3)
  T.key(Enum.KeyCode.F, false)
  R.run(1)
  check(left() < s0 and #T.texts("尚未开战") == 0, string.format("匹配中试驾也能打挂着的弹（%s：服务器那边挂的 %d → %d，没弹「尚未开战」）", tostring(selW), s0, left()))
end
backToHangar()

print("④ 地面车试驾也一样：匹配中照样能开炮打靶车")
-- 11-28 起俄系白送的是 BMP-1（俄系地面树没有一级坦克；它的 73 毫米炮是自动装弹机，没有待发弹架可查）：
--   先把这一系第一辆坦克写进科技树存档、排在阵容最前面（同上面①）
do
  local t = G.treeOf(P)
  local VDx = R.require(RS:FindFirstChild("VehDefs"))
  local tank = nil
  for _, it in ipairs(TT.list[t.nat].ground) do
    local d = VDx.get(it.play)
    if d and d.cat == "tank" then tank = it break end
  end
  if tank and not t.own[tank.key] then
    t.res[tank.key], t.own[tank.key] = true, true
    local L2 = { tank.key }
    for _, k in ipairs(G.treeLineup(P)) do table.insert(L2, k) end
    G.ACT.treeLineup(P, t.nat, L2)
    G.treePublish(P)
    R.run(1)
  end
end
local gKey
for _, k in ipairs(G.treeLineup(P)) do   -- ③ 在科技树里点了俄国旗：机库跟着换成俄系的阵容
  local it = TT.byKey[k]
  if it and it.branch == "ground" and not gKey then gKey = k end
end
card = gKey and T.findNamed("Line_" .. gKey)
if card then T.press(card) R.run(0.5) end
tb = T.findNamed("HangarTest")
if tb then T.press(tb) end
T.runUntil(function() return P.alive and P.vehicle ~= nil end, 30)
local eg = P.vehicle
check(eg ~= nil and not eg.air and eg.testDrive and eg.treeKey == gKey, "坐进了试驾的地面车（" .. tostring(eg and eg.def and eg.def.id) .. "）")
R.run(2)
if eg and not eg.air then
  local wid = eg.def.weapons[1]
  local ws = eg.wst and eg.wst[wid]
  local before = ws and (ws.mag + ws.reserve) or 0
  T.remoteAs(me, "Drive", { op = "fire", w = wid, dir = eg.root.CFrame.LookVector })
  R.run(0.5)
  ws = eg.wst and eg.wst[wid]
  local after = ws and (ws.mag + ws.reserve) or 0
  check(after < before, string.format("主炮打出去了（%s：%d → %d 发）", tostring(wid), before, after))
  -- 打空待发弹架（Wt.lua：转盘 22 发 / 尾舱 15 发）以后不开炮的时候从车体弹架一发一发补回来——原来回补（rackStep）只在开战以后跑，
  --   匹配中试驾打空了就一直不补、后面每一发都按从车体拿的慢速装（试驾审查 3）。这里把待发弹架当成刚打空（上面那一发记着 lastShot）
  if eg.rdyCap then
    eg.rdy = 0
    local ok = T.runUntil(function() return (eg.rdy or 0) > 0 end, 30, 1 / 10)
    check(ok and eg.model:GetAttribute("Rdy") == eg.rdy, string.format("匹配中试驾打空待发弹架：不开炮的时候补回来（待发 0 → %d / %d 发，属性 Rdy %s）",
      eg.rdy or 0, eg.rdyCap, tostring(eg.model:GetAttribute("Rdy"))))
  else
    check(false, "这辆车有待发弹架（" .. tostring(eg.def.id) .. "）")
  end
end
backToHangar()

print("⑤ 大飞机（轰-6K）：一样在空中出生——在靶区南边朝北进场、在飞")
local hKey = "cn_h6k"
R.as("client", function() C.openTechTree() end)
R.run(0.3)
panel = C.treeGui
for _, n in ipairs({ "Nat_cn", "Br_air", "Card_" .. hKey }) do
  local b = find(n)
  if b then T.press(b) R.run(0.3) end
end
tb = find("TestBtn")
check(tb ~= nil, "科技树详情里有「试驾」")
-- 流式加载（真游戏开着）：看服务器请客户端先送哪一片（模拟器只记一笔：R.streamLog）；⑥ 完了关回去
G.streaming = true
R.streamLog = {}
n0 = #R.sent
if tb then T.press(tb) end
T.runUntil(function() return P.alive and P.vehicle ~= nil and C.fly ~= nil end, 30)
local eb = P.vehicle
check(eb ~= nil and eb.air and eb.testDrive and eb.treeKey == hKey, "坐进了试驾的轰-6K（" .. tostring(eb and eb.def and eb.def.id) .. "）")
R.run(1)
local tgt = RM.airTarget()
if eb and eb.air and C.fly then
  local st = C.fly
  local p = st.cf.Position
  aloft(eb, st, "")
  -- 现在平飞投下去的炸弹落在哪（客户端 G.bombImpact：同平显上的落点、轰炸瞄准镜的十字）：还在靶区南边——还没到投弹点，平飞过去就能对准了投
  local imp = C.bombImpact and C.bombImpact(p, st.vel)
  local lead = imp and (imp.Z - tgt.Z) / math.max(st.spd, 1)
  check(lead ~= nil and lead > 4, string.format("现在投弹落在靶区中心南边 %s 格：还要飞 %s 秒才到投弹点（原来一出来就过了）",
    imp and string.format("%.0f", imp.Z - tgt.Z) or "?", lead and string.format("%.1f", lead) or "?"))
  check(testMsg(n0) == "tree.testOnAir", "提示：在空中出发、靶区在正前方（" .. tostring(testMsg(n0)) .. "）")
  -- 先送过来的是空中出生那一片（试驾审查后续 2：原来送的是跑道东头，在训练场区块上离空中出生的地方一万多格）。
  --   在战场那张图上试驾时（阿哈加尔）靶区、空中出生点离基地的跑道本来就不远：这时不要求「没送跑道那一片」
  local rw = RM.runwayStart(0)
  local function hd(a, b) return math.sqrt((a.X - b.X) ^ 2 + (a.Z - b.Z) ^ 2) end
  local rwFar = hd(rw, p) > 6000 and hd(rw, tgt) > 6000
  check(streamNear(p, 2500) and (not rwFar or not streamNear(rw, 3000)),
    string.format("先送过来的是空中出生那一片（跑道离出生点 %.0f 格、离靶区 %.0f 格）", hd(rw, p), hd(rw, tgt)))
  keepsFlying(eb, 4, "")
end
backToHangar()

print("⑥ 无人机（MQ-9）试驾：在空中出生，操作员站在跑道南边的地上、钉住；摆跑道那条路出错也照样在空中出来（试驾审查后续 4、5）")
-- 遥控无人机的人（Air.lua seat：拿平板、HumanoidRootPart 钉住）站在起飞位旁边跑道南边的地上——不留在天上（收起平板就掉下来），
--   也不站在起飞位上
local function operator(e, who)
  local hrp = P.char and P.char:FindFirstChild("HumanoidRootPart")
  local hp = hrp and hrp.Position
  local agl = hp and (hp.Y - G.Map.height(hp.X, hp.Z)) or -1
  local off = hp and (hp.Z - A.z) or 0   -- 离跑道中线多远（往南为正）
  check(P.remote == e and hrp ~= nil and hrp.Anchored == true and agl > 1 and agl < 6 and off > A.wid / 2 + 20,
    string.format("%s：人拿着平板遥控（P.remote），站在跑道南边的地上（离跑道中线 %.0f 格、离地 %.1f 格）、钉住了（Anchored = %s）",
      who, off, agl, tostring(hrp and hrp.Anchored)))
end
local function ride(k)
  local n = #R.sent
  T.act("testDrive", k)
  T.runUntil(function() return P.alive and P.vehicle ~= nil and C.fly ~= nil end, 30)
  R.run(1)
  return P.vehicle, testMsg(n)
end
local mqKey = "us_mq9"
R.streamLog = {}
local em, mk = ride(mqKey)
check(em ~= nil and em.air and em.def.drone and em.testDrive and em.treeKey == mqKey, "坐进了试驾的 MQ-9（" .. tostring(em and em.def and em.def.id) .. "）")
if em and em.air and C.fly then
  local p = em.root.CFrame.Position
  check(mk == "tree.testOnAir", "提示：在空中出发（" .. tostring(mk) .. "）")
  aloft(em, C.fly, "无人机：")
  operator(em, "空中出生")
  check(streamNear(p, 2500), "先送过来的是无人机出生那一片（画面是无人机那边）")
end
backToHangar()
G.streaming = false
-- 固定翼试驾不走摆跑道那条路（G.spawnAircraft）：让它出错，歼-6 照样在空中出来、提示照常（原来这是「跑道上摆不下」的兜底）
local sa0 = G.spawnAircraft
local saN = 0
G.spawnAircraft = function() saN = saN + 1 error("测试：摆不到跑道上") end
local ej
ej, mk = ride("cn_j6")
G.spawnAircraft = sa0
if ej and ej.air and C.fly then
  check(saN == 0 and mk == "tree.testOnAir", string.format("歼-6：没去摆跑道（调了 %d 次），提示在空中出发（%s）", saN, tostring(mk)))
  aloft(ej, C.fly, "歼-6：")
else
  check(false, "歼-6：坐进去了（" .. tostring(ej and ej.def and ej.def.id) .. "）")
end
backToHangar()
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | ", 1, math.min(#R.errors, 3)))
T.summary()

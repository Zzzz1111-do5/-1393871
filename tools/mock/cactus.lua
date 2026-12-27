-- 仙人掌怎么碰（模拟器）：python3 tools/mock/run.py tools/mock/cactus.lua
--   用户 12-12「仙人掌交互逻辑很奇怪」：原来车轻轻蹭一下也当场炸成满天飞的绿块、整棵没了；慢慢蹭、原地转，车身穿过去它又不动。现在：
--   ① 电脑车撞大仙人掌：推倒（往车头方向倒、躺着），没炸；客户端画「折断」（根上崩几块），不画炸开
--   ② 倒地以前车再压上去不算；倒完了车开上躺着的那一段：碾碎（服务器记「压扁」、客户端画「噗嚓」）
--   ③ 矮胖的一丛（cactus3）：一撞就压扁；碰得到的范围按模型外沿（车身挨着外圈就算，不是挨着中心）
--   ④ 炮弹穿过：炸开；机枪打光血：小一号的炸开（打了好几发才爆，不是一枪）
--   ⑤ 爆炸：内圈的炸开、外圈的往外推倒；躺着的在内圈也炸掉
--   ⑥ 后进来的人：属性 TreesDown 带着「没了」的方式，客户端照着摆（不播动画）
--   ⑦ 自己开车（Drive.lua 本地先倒）：往前开撞上——推倒、往车头方向；接着开过去——碾碎；服务器都认了
--   ⑧ 原地转向：车身扫到旁边的矮丛——压扁（原来要每秒 1.2 格以上往前 / 往后挪才算）
--   ⑨ 新一局：全部立回来；没有报错
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check
local Enum = R.Enum

local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
G.Config.Round.prep = 4
T.runUntil(function() return G.worldReady end, 900)
if G.botsClear then G.botsClear() end
local me = T.join("P1", 8761, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 60)
local P = G.P[me]
P.team = "def"
me.Team = G.TEAM.def
me.Neutral = false
me:SetAttribute("Side", "def")
G.pushOne(P)
R.run(1)
local C = T.C
if C.menuShown and C.menuShown() then C.menuEnter() end
T.actAs(me, "deploy", "rifle", "base")
T.runUntil(function() return P.alive and P.char ~= nil end, 15)
T.runUntil(function() return G.round.phase == "battle" end, 200, 1 / 10)
R.run(1)
local RS = R.services.ReplicatedStorage
local VD = R.require(RS:FindFirstChild("VehDefs"))
local Map = G.Map
local KEY = "t72b3"
local def = VD.get(KEY)
local e0 = #R.errors
check(Map.TREES ~= nil and #Map.TREES > 0, "地图上有仙人掌、枯树（" .. tostring(Map.TREES and #Map.TREES) .. " 棵）")

local function slopeAt(x, z)
  local h = 6
  local gx = (Map.height(x + h, z) - Map.height(x - h, z)) / (2 * h)
  local gz = (Map.height(x, z + h) - Map.height(x, z - h)) / (2 * h)
  return math.sqrt(gx * gx + gz * gz)
end
local used = {}
-- 一棵某种的、立着的、周围平（离别的树 60 格以上：别的测试不碰到它）
local function pick(k, minS)
  for _, t in ipairs(Map.TREES) do
    if t.k == k and not used[t.id] and not G.treeIsDown(t.id) and (t.s or 1) >= (minS or 0) and slopeAt(t.x, t.z) < 0.12 then
      local alone = true
      for _, o in ipairs(Map.treesNear(t.x, t.z, 60)) do if o.id ~= t.id then alone = false break end end
      if alone then used[t.id] = true return t end
    end
  end
  return nil
end
local function counts() return C.cactusBursts or 0, C.cactusSnaps or 0, C.cactusCrushes or 0 end
local function cstate(id) return C.plantState and C.plantState(id) end
local function deg(a) return math.deg(a) end
local function angDiff(a, b)
  local d = (a - b) % (2 * math.pi)
  if d > math.pi then d = d - 2 * math.pi end
  return math.abs(d)
end

print("① 电脑车撞大仙人掌：推倒")
local t1 = pick("cactus1", 0.9)
check(t1 ~= nil, "找到一棵大仙人掌（cactus1）")
if t1 then
  local b0, s0, c0 = counts()
  local y = Map.ground(t1.x, t1.z)
  -- 车头朝北（−Z），车中心在仙人掌南边 5 格：车身压着它
  G.treeTouch(V3(t1.x, y, t1.z + 5), def, V3(0, 0, -1))
  R.run(0.5)
  local yaw = G.treesDown()[t1.id]
  check(G.treeIsDown(t1.id) and not G.treeGone(t1.id), "服务器：倒了、没「没」（推倒，不是炸开）")
  check(yaw ~= nil and angDiff(yaw, math.pi) < 0.05, string.format("往车头方向倒（%.0f°，车头朝北 = ±180°）", yaw and deg(yaw) or -1))
  local st = cstate(t1.id)
  local b1, s1, c1 = counts()
  check(st == "down", "客户端：躺着（" .. tostring(st) .. "）")
  check(b1 == b0 and c1 == c0 and s1 == s0 + 1, string.format("客户端画的是「折断」（炸开 +%d、折断 +%d、压扁 +%d）", b1 - b0, s1 - s0, c1 - c0))

  print("② 躺着的：倒完了车开上去碾碎")
  local sx, sz = math.sin(yaw), math.cos(yaw)
  local mid = V3(t1.x + sx * t1.h * 0.5, y, t1.z + sz * t1.h * 0.5)
  G.treeTouch(mid, def, V3(sx, 0, sz))
  check(not G.treeGone(t1.id), "还在倒（1.3 秒以内）：车压上去不算")
  R.run(1.5)
  local b2, s2, c2 = counts()
  G.treeTouch(mid, def, V3(sx, 0, sz))
  R.run(0.5)
  local b3, s3, c3 = counts()
  check(G.treeGone(t1.id) == 2, "倒完了车开上躺着的那一段：碾碎（服务器记 " .. tostring(G.treeGone(t1.id)) .. "）")
  check(cstate(t1.id) == "gone" and c3 == c2 + 1 and b3 == b2, string.format("客户端：没了、画的是「噗嚓」（压扁 +%d、炸开 +%d）", c3 - c2, b3 - b2))
  local fx = R.workspace:FindFirstChild("Scenery") and R.workspace.Scenery:FindFirstChild("CactusCrush")
  local flat, hi = 0, -1e9
  for _, p in ipairs(fx and fx:GetChildren() or {}) do
    if p:IsA("BasePart") then
      if p.Anchored and p.Size.Y < 0.3 then flat = flat + 1 end
      hi = math.max(hi, p.Position.Y - y)
    end
  end
  check(flat >= 3, "地上留了一摊压扁的肉（" .. flat .. " 片）")
  check(hi < 8, string.format("碎块贴地挤出来（最高离地 %.1f 格；原来炸开往上飞二三十格）", hi))
end

print("③ 矮的一丛：一撞就压扁；碰得到的范围按模型外沿")
local t3 = pick("cactus3")
check(t3 ~= nil, "找到一丛矮仙人掌（cactus3）")
if t3 then
  check(t3.r > 4.5 * (t3.s or 1), string.format("碰得到的半径按外沿（%.1f 格，缩放 %.2f；原来按中间一根 %.1f）", t3.r, t3.s or 1, 1.6 * (t3.s or 1) + 0.3))
  local y = Map.ground(t3.x, t3.z)
  local b0, s0, c0 = counts()
  -- 车头离中心 t.r − 1 格：挨着外圈
  G.treeTouch(V3(t3.x, y, t3.z + def.L * 0.5 + t3.r - 1), def, V3(0, 0, -1))
  R.run(0.5)
  local b1, s1, c1 = counts()
  check(G.treeGone(t3.id) == 2, "车头挨着外圈：压扁（服务器记 " .. tostring(G.treeGone(t3.id)) .. "）")
  check(cstate(t3.id) == "gone" and c1 == c0 + 1 and b1 == b0 and s1 == s0, string.format("客户端：压扁（压扁 +%d、炸开 +%d、折断 +%d）", c1 - c0, b1 - b0, s1 - s0))
end

print("④ 炮弹穿过：炸开；机枪打光血：小一号的炸开")
local t2 = pick("cactus2")
check(t2 ~= nil, "找到一丛柱子仙人掌（cactus2）")
if t2 then
  local y = Map.ground(t2.x, t2.z) + 4
  local b0 = counts()
  G.treeSeg({}, V3(t2.x - 40, y, t2.z), V3(t2.x + 40, y, t2.z))
  R.run(0.5)
  check(G.treeGone(t2.id) == 1, "炮弹穿过：炸开（服务器记 " .. tostring(G.treeGone(t2.id)) .. "）")
  check(cstate(t2.id) == "gone" and (counts()) == b0 + 1, "客户端：炸开、没了")
end
local t4 = pick("cactus1")
if t4 then
  local y = Map.ground(t4.x, t4.z) + 5
  local shots = 0
  while not G.treeIsDown(t4.id) and shots < 60 do
    shots = shots + 1
    G.treeRay(V3(t4.x - 300, y, t4.z), V3(t4.x + 10, y, t4.z), { dmg = 34 })
  end
  check(G.treeGone(t4.id) == 3 and shots > 3, string.format("机枪打了 %d 发打爆（小一号，服务器记 %s；不是一枪就爆）", shots, tostring(G.treeGone(t4.id))))
end

print("⑤ 爆炸：内圈炸开、外圈推倒，躺着的在内圈炸掉")
local tA, tB = pick("cactus1"), pick("cactus2")
if tA and tB then
  local w = { splash = 20 }
  local r = math.min(30, w.splash * 0.9 + 3)
  G.onExplode(V3(tA.x + 2, Map.ground(tA.x, tA.z) + 1, tA.z), w, nil)
  local dd = r * 0.5 + tB.r + 3
  G.onExplode(V3(tB.x + dd, Map.ground(tB.x + dd, tB.z) + 1, tB.z), w, nil)
  R.run(0.5)
  check(G.treeGone(tA.id) == 1, "炸点旁边 2 格的：炸开")
  local yb = G.treesDown()[tB.id]
  check(G.treeIsDown(tB.id) and not G.treeGone(tB.id), string.format("离炸点 %.0f 格（半径 %.0f 的外圈）：推倒、没炸", dd, r))
  check(yb ~= nil and angDiff(yb, -math.pi / 2) < 0.05, string.format("往外倒（背着炸点：%.0f°，应为 −90°）", yb and deg(yb) or -1))
  check(cstate(tB.id) == "down", "客户端：躺着")
  G.onExplode(V3(tB.x + 1, Map.ground(tB.x, tB.z) + 1, tB.z), w, nil)
  R.run(0.5)
  check(G.treeGone(tB.id) == 1 and cstate(tB.id) == "gone", "躺着的在内圈：也炸掉")
end

print("⑥ 后进来的人：照属性摆")
R.run(1.5)
local attr = R.workspace:GetAttribute("TreesDown") or ""
check(t1 ~= nil and attr:find(tostring(t1.id) .. ":%-?%d+:2") ~= nil, "属性里碾碎的那棵带着「:2」")
check(tB ~= nil and attr:find(tostring(tB.id) .. ":%-?%d+:1") ~= nil, "属性里炸开的那棵带着「:1」")
local tX, tY = pick("cactus1"), pick("cactus2")
if tX and tY then
  local b0, s0, c0 = counts()
  R.workspace:SetAttribute("TreesDown", attr .. "," .. tX.id .. ":90:2," .. tY.id .. ":45")
  R.run(0.3)
  check(cstate(tX.id) == nil, "属性刚变：先不补（等 1.5 秒，让同一帧发的 fx 先播动画）")
  R.run(1.6)
  local b1, s1, c1 = counts()
  check(cstate(tX.id) == "gone" and cstate(tY.id) == "down", string.format("客户端照属性摆：%s / %s（应为 gone / down）", tostring(cstate(tX.id)), tostring(cstate(tY.id))))
  check(b1 == b0 and s1 == s0 and c1 == c0, "补的不播动画（碎块一块没撒）")
  used[tX.id], used[tY.id] = true, true
end

print("⑦ 自己开车：往前开撞上推倒，开过去碾碎")
local t5 = pick("cactus1", 0.9)
local t6 = pick("cactus3")
if t5 and t6 then
  -- 车出在仙人掌南边 24 格、车头朝北
  local function base(x, z, yaw) return G.vehBaseAt(def, x, z, V3(-math.sin(yaw), 0, -math.cos(yaw))) end
  local e = G.newVehicle("def", KEY, base(t5.x, t5.z + 24, 0))
  R.run(0.5)
  me.Character:PivotTo(CF(t5.x + def.W / 2 + 4, Map.height(t5.x, t5.z + 24) + 3, t5.z + 24))
  R.run(0.3)
  T.act("enterVeh", e.id)
  R.run(1.2)
  local st = C.drive
  check(P.vehicle == e and st ~= nil, "坐进了 T-72B3")
  if st then
    local FPS = 20
    local hitAt = nil
    T.key(Enum.KeyCode.W, true)
    for i = 1, 6 * FPS do
      R.run(1 / FPS, 1 / FPS)
      if not hitAt and cstate(t5.id) ~= nil then hitAt = i end
      if cstate(t5.id) == "gone" then break end
    end
    T.key(Enum.KeyCode.W, false)
    R.run(0.6)
    check(hitAt ~= nil, "开过去撞上了（第 " .. tostring(hitAt) .. " 帧）")
    local yaw = G.treesDown()[t5.id]
    check(yaw ~= nil and angDiff(yaw, math.pi) < 0.6, string.format("推倒、往车头方向（%.0f°）", yaw and deg(yaw) or -1))
    check(G.treeGone(t5.id) == 2 and cstate(t5.id) == "gone", "接着开过去：碾碎（服务器 " .. tostring(G.treeGone(t5.id)) .. "、客户端 " .. tostring(cstate(t5.id)) .. "）")

    print("⑧ 原地转向：车身扫到旁边的矮丛——压扁")
    -- 车停在矮丛西边，车身侧面离它的外沿 1.5 格，然后原地左转
    local cx = t6.x - (def.W * 0.5 + t6.r + 1.5)
    local b = base(cx, t6.z, 0)
    st.pos = b.Position
    st.yaw, st.travel = 0, 0
    st.speed, st.slL, st.yr, st.accel = 0, 0, 0, 0
    st.root = b * CF(0, def.H / 2, 0)
    G.moveEnt(e, st.root)
    R.run(0.5, 1 / FPS)
    check(cstate(t6.id) == nil, "停在旁边、没挨着：还立着")
    T.key(Enum.KeyCode.A, true)
    for _ = 1, 4 * FPS do
      R.run(1 / FPS, 1 / FPS)
      if cstate(t6.id) ~= nil then break end
    end
    T.key(Enum.KeyCode.A, false)
    R.run(0.6)
    check(cstate(t6.id) == "gone" and G.treeGone(t6.id) == 2, string.format("原地转、车身扫到：压扁（客户端 %s、服务器 %s；车速 %.1f 格 / 秒）",
      tostring(cstate(t6.id)), tostring(G.treeGone(t6.id)), st.speed or -1))
  end
end

print("⑨ 新一局：立回来")
G.roundFinish("def")
T.runUntil(function() return G.round.phase == "prep" end, 40, 1 / 10)
R.run(1)
local allUp = true
for id in pairs(used) do if G.treeIsDown(id) or cstate(id) ~= nil then allUp = false end end
check(allUp, "服务器、客户端都立回来了")
check(#R.errors == e0, "没有报错：" .. table.concat(R.errors, " | ", e0 + 1))
T.summary()

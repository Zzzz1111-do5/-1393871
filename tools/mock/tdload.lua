-- 试驾出车前先加载好训练场（模拟器）：python3 tools/mock/run.py tools/mock/tdload.lua
--   用户 11-28 夜「然后我能不能提前把训练场的地图加载好再进入啊」「因为我在图内 你不给我加载好 看起来太别扭了」——原来点了试驾马上把人放进去，
--   雪山图没烘焙时地形开服以后在后台一块块写，人已经在图里了、周围一块块垫底的平地，山一座座长出来。现在（Tech.lua prepArea、World.lua G.terrainWant、
--   客户端 TestLoad.lua）：
--   ① 刚开服（雪山图、Studio 一个服务器全包）点坦克试驾：马上盖上加载画面（训练场、车名、「正在生成地形」、进度条）；服务器先把出生点一圈、
--      每辆靶车那儿写出来——写的这几秒人还在机库（没出生），后台每帧给 15 毫秒；写完了才出人出车：出车那一刻这几片一块不剩
--   ② 坐进车以后：客户端看脚下、周围的地形到了，掀开加载画面（几秒内）；进度条一路只往前走；后台写地形的预算回到平常
--   ③ 加载的时候再点一次试驾：不理（不出两辆车、不占两条靶道）
--   ④ 长按 H 回机库，点飞机试驾：跑道那一圈、空中靶区写好了才出来，加载画面照样盖着、照样掀开
--   12-01 深夜（用户「你改成 我进地图前 先让地图预加载好再进去」）：等的时候客户端的镜头先到出车的地方（照镜头铺的远处地形、石头在那里铺起来），
--   服务器等客户端回「好了」才出车；掀开以后不留「加载中」的状态（远处地形开着的整套流程在 tools/mock/enterload.lua 测）
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check
local KEY, AIR = "de_leo2a6", "cn_j6"

T.mapName = "hoggar"
T.wtMode = true
T.matchMode = true
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 1200)
T.runUntil(function() return G.battleRange ~= nil end, 60)
check(type(G.terrainWant) == "function" and type(G.terrainAreaLeft) == "function", "World.lua 给出 G.terrainWant / G.terrainAreaLeft")
local rm = G.battleRange
check(rm ~= nil, "雪山图上的靶道算好了")
if not rm then T.summary() return end

local me = T.join("P1", 9921, true)
T.runUntil(function() return G.round ~= nil and G.P[me] ~= nil and G.P[me].data ~= nil end, 30)
local P = G.P[me]
local C = T.C
T.leaveMenu()
R.run(1)

local function loadGui()
  local pg = me:FindFirstChild("PlayerGui")
  return pg and pg:FindFirstChild("TestLoad")
end
local function guiOn()
  local g = loadGui()
  return g ~= nil and g.Enabled == true
end
local function find(name)
  local g = loadGui()
  if not g then return nil end
  for _, d in ipairs(g:GetDescendants()) do if d.Name == name then return d end end
  return nil
end
local S = C.testLoadState
check(loadGui() ~= nil and S ~= nil, "客户端有加载画面（TestLoad）")
if not S then T.summary() return end
check(not guiOn(), "平时不盖着")

-- 这条靶道一带（出生点一圈 6 块、每辆靶车一圈 2 块）现在还剩多少没写
local RANGE = { { 300, -40 }, { 500, 60 }, { 700, -70, 70 }, { 1000, 30 }, { 1300, 60, 90 }, { 1600, -110 }, { 2000, 50 } }
local lanePts, tankLeft0
R.task.spawn(function()
  local p0 = rm.lane(1)
  lanePts = { { p = p0, rad = 6 } }
  for _, t in ipairs(rm.targets(1, RANGE) or {}) do table.insert(lanePts, { p = t.pos, rad = 2 }) end
  tankLeft0 = G.terrainAreaLeft(lanePts)
end)
T.runUntil(function() return tankLeft0 ~= nil end, 120)
print(string.format("   第一条靶道一带还没写的：%d 块", tankLeft0 or -1))
check((tankLeft0 or 0) > 10, "刚开服：第一条靶道一带还有没写的地形（" .. tostring(tankLeft0) .. " 块）")

print("① 点坦克试驾：先盖上加载画面，地形写好了才出车")
local t0 = R.clock()
T.act("testDrive", KEY)
T.runUntil(guiOn, 3, 0.05)
check(guiOn(), "马上盖上了加载画面")
local cap, title, status = find("Cap"), find("Title"), find("Status")
print(string.format("   画面：%s / %s / %s", cap and cap.Text or "?", title and title.Text or "?", status and status.Text or "?"))
check(cap and cap.Text == C.T("tload.cap"), "左下角写着「训练场」")
check(title and title.Text ~= "", "写着车名")
check(status and status.Text == C.T("tload.terrain"), "在做什么：正在生成地形")
do   -- 人还在机库，镜头先到了出车的地方
  R.run(0.2)
  local cp = R.workspace.CurrentCamera.CFrame.Position
  local d = (cp - rm.lane(1)).Magnitude
  check(not P.alive and C.preload ~= nil and d < 400, string.format("人还没出生，镜头先到了出车的地方（离第一条靶道 %.0f 格）", d))
end
-- 加载的这几秒：人还在机库；后台每帧 15 毫秒；进度只往前走
local sawBudget, back, lastShown, mid = false, false, 0, nil
local okSpawn = T.runUntil(function()
  if G.terrainBudget and G.terrainBudget >= 0.015 then sawBudget = true end
  if S.shown + 1e-6 < lastShown then back = true end
  lastShown = S.shown
  if not P.alive and S.shown > 0.15 and not mid then mid = { k = S.shown, left = G.terrainAreaLeft(lanePts) } end
  return P.alive
end, 40, 0.05)
check(okSpawn, "出生了")
local tWait = R.clock() - t0
print(string.format("   等了 %.1f 秒出生；服务器说写地形 + 送过来用了 %.1f 秒，进去时还剩 %s 块", tWait, G.testPrepT or -1, tostring(G.testPrepLeft)))
check(mid ~= nil, "写地形的时候人还在机库、进度条在涨（" .. (mid and string.format("%.0f%%、还剩 %d 块", mid.k * 100, mid.left) or "?") .. "）")
check(sawBudget, "有人在等试驾：后台写地形每帧 15 毫秒")
check(G.testPrepLeft == 0, "出车那一刻这几片一块不剩（" .. tostring(G.testPrepLeft) .. "）")
check(G.terrainAreaLeft(lanePts) == 0, "第一条靶道一带写全了")
check((G.testPrepClient or -1) >= 0, string.format("服务器等到客户端回「好了」才出车（等了 %.1f 秒）", G.testPrepClient or -1))
check(guiOn(), "刚出生：加载画面还盖着（车还没坐进去、地形还没到客户端）")
T.runUntil(function() return P.vehicle ~= nil and P.vehicle.testDrive end, 30)
check(P.vehicle ~= nil and P.vehicle.testDrive, "坐进试驾的车")
print("② 坐进车：看脚下的地形到了，掀开加载画面")
local t1 = R.clock()
T.runUntil(function() return not guiOn() end, 16, 0.05)
print(string.format("   坐进车 %.1f 秒后掀开", R.clock() - t1))
check(not guiOn(), "掀开了")
check(C.preload == nil, "掀开以后没有「加载中」的状态了")
check(not back, "进度条一路只往前走")
check(C.inTestDrive and C.inTestDrive(), "客户端认出在试驾")
R.run(1.5)
check(G.terrainBudget == nil or G.terrainBudget < 0.015, "后台写地形的预算回到平常（" .. tostring(G.terrainBudget) .. "）")

print("③ 加载的时候再点一次试驾：不理")
T.remoteAs(me, "Drive", { op = "exit", hangar = true })
T.runUntil(function() return P.vehicle == nil and not P.alive end, 10)
R.run(2.5)
local nVeh0 = 0
for _, e in ipairs(G.ents) do if e.alive and e.testDrive then nVeh0 = nVeh0 + 1 end end
check(nVeh0 == 0, "回机库：试驾的车收走了")
-- 点飞机：跑道那一圈、空中靶区；加载的时候又点一次
local airPts = { { p = rm.runwayStart(0), rad = 6 }, { p = rm.airTarget(), rad = 3 } }
local airLeft0 = G.terrainAreaLeft(airPts)
print(string.format("   跑道、空中靶区还没写的：%d 块", airLeft0))
T.act("testDrive", AIR)
T.runUntil(guiOn, 3, 0.05)
check(guiOn(), "又盖上了加载画面")
R.run(0.4)
T.act("testDrive", AIR)
print("④ 飞机试驾：跑道、空中靶区写好了才出来")
local okAir = T.runUntil(function() return P.alive and P.vehicle ~= nil and P.vehicle.air end, 60, 0.05)
check(okAir, "坐进了飞机")
check(G.testPrepLeft == 0, "出来那一刻跑道、空中靶区一块不剩（" .. tostring(G.testPrepLeft) .. "）")
R.run(1)
local nVeh, nAir = 0, 0
for _, e in ipairs(G.ents) do
  if e.alive and e.testDrive then
    nVeh = nVeh + 1
    if e.air then nAir = nAir + 1 end
  end
end
check(nVeh == 1 and nAir == 1, "只出了一架（点了两次）：试驾的 " .. nVeh .. " 辆")
T.runUntil(function() return not guiOn() end, 16, 0.05)
check(not guiOn(), "加载画面掀开了")
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 800))
T.summary()

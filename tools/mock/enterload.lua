-- 进图前先把地图加载好再进去（模拟器）：python3 tools/mock/run.py tools/mock/enterload.lua
--   用户 12-01 深夜「你改成 我进地图前 先让地图预加载好再进去」——原来试驾只等服务器把出生点一带的体素写出来；客户端那边远处的地形
--   （Client/HoggarFar.lua 零件拼的那一套）、石头、石子是照镜头铺的，镜头还在机库，人进去以后才开始铺：掀开加载画面时身边还在一块块往外长；
--   局内出击（Tech.lua deployVeh）压根没有加载画面。现在（Tech.lua prepArea、Client/TestLoad.lua）：
--   ① 局内出坦克：马上盖上加载画面（左下角写地图名）；人还没出生，镜头先到了出车的地方（不在机库了）、远处的地形在那里铺起来；
--      服务器把那一片体素写全、等客户端回「好了」才出人出车——出生那一刻客户端那一带没拼出来的格子是 0、最细那一圈到位了；
--      坐进车很快掀开，掀开以后不用再补铺
--   ② 局内出固定翼（在自己一侧后方四万多格、一千多米高空出来）：镜头先到空中的出生点；远处地形照出来时的速度定铺多细——
--      进去以后最细那一圈不换档、头几秒新排的格子很少；点两下只出一架
--   ③ 没出成（等的时候出击被拦下了）：加载画面马上收，镜头回机库，不留「加载中」的状态
--   ④ 开着 streaming：等的时候出生点有一个加载中心（不然送过去的那一片转头就被卸掉），出车以后收掉
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check

T.mapName = "hoggar"
T.wtMode = true
T.farMesh = true
R.workspace.StreamingEnabled = true
R.workspace:SetAttribute("FarWorkCap", 25)   -- 真机 2 毫秒拼得出二十来格（同 farjet.lua：模拟器的时钟不走，按格数拦）
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local RS = R.services.ReplicatedStorage
local TT = R.require(RS:FindFirstChild("TechTree"))
local AD = R.require(RS:FindFirstChild("AirDefs"))
local Zones = R.require(RS:FindFirstChild("Zones"))
local Map = G.Map
local me = T.join("P1", 9241, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 60)
local P = G.P[me]
P.team = "atk"
me.Team = G.TEAM.atk
me.Neutral = false
me:SetAttribute("Side", "atk")
G.pushOne(P)
T.leaveMenu()
T.runUntil(function() return G.round.phase == "battle" end, 200, 1 / 10)
R.run(1)
local C = T.C
local S = C.testLoadState
check(S ~= nil and type(C.hoggarFarReady) == "function" and type(G.padSpawnView) == "function" and type(G.ACT.preReady) == "function",
  "有这一套：客户端加载画面、远处地形「铺好了没有」、服务器「出车的地方」「客户端说好了」")
if not S then T.summary() return end
G.treeBrCap = function() return 99 end

local cam = R.workspace.CurrentCamera
local function camPos() return cam.CFrame.Position end
local function zoneOf(p) return Zones.of(p.X, p.Z) end
local function guiOn()
  local pg = me:FindFirstChild("PlayerGui")
  local g = pg and pg:FindFirstChild("TestLoad")
  return g ~= nil and g.Enabled == true
end
local function find(name)
  local pg = me:FindFirstChild("PlayerGui")
  local g = pg and pg:FindFirstChild("TestLoad")
  for _, d in ipairs(g and g:GetDescendants() or {}) do if d.Name == name then return d end end
  return nil
end
local function far() return C.hoggarFarStats() end
local function farLeft(p)
  local ok, left
  R.as("client", function() ok, left = C.hoggarFarReady(p) end)
  return ok, left
end
local function focusLog(op)
  local n = 0
  for _, e in ipairs(R.streamLog or {}) do
    if e.op == op and e.pl == me and e.part and e.part.Name == "PrepFocus" then n = n + 1 end
  end
  return n
end
local function enoughSp()
  local s = G.wtState(P)
  s.ground, s.sp = true, 99999
end
local function backToHangar()
  T.remoteAs(me, "Drive", { op = "exit", hangar = true })
  T.runUntil(function() return not P.alive end, 15)
  R.run(1.5)
  P.canDeployAt = 0
end

R.run(2)
check(zoneOf(camPos()) == "lobby", "平时镜头在机库（大厅那一块）")
check(not guiOn() and C.preload == nil, "平时不盖着、没有「加载中」的状态")

-- 一趟出击：点了以后一路看到坐进车、掀开加载画面。返回这一趟量到的东西
local function sortie(key, name)
  local out = { name = name }
  local pad = G.treePadFor(P.team, TT.byKey[key].branch ~= "ground", TT.byKey[key].branch == "heli")
  local pos, dir, spd, aloft = G.padSpawnView(P, pad, TT.byKey[key].play)
  out.pos, out.spd, out.aloft = pos, spd, aloft
  print(string.format("   出车的地方 (%.0f, %.0f, %.0f)，%s，出来时 %.0f 格 / 秒", pos.X, pos.Y, pos.Z, aloft and "在空中" or "在地上", spd))
  local add0, rem0 = focusLog("add"), focusLog("remove")
  local t0 = R.clock()
  T.act("deployVeh", key)
  T.runUntil(guiOn, 3, 0.05)
  out.covered = guiOn()
  out.cap = find("Cap") and find("Cap").Text
  R.run(0.3)
  out.aliveEarly = P.alive
  out.camEarly = camPos()
  out.preEarly = C.preload ~= nil
  out.focusAdd = focusLog("add") - add0
  -- 等的这一段：人没出生；量客户端远处地形还剩多少、速度按多少算
  local peak, sawSpd, sawZero, camFar = 0, 0, false, 0
  local ok = T.runUntil(function()
    if not P.alive then
      local _, left = farLeft(camPos())
      if left then peak = math.max(peak, left) end
      sawSpd = math.max(sawSpd, far().spd or 0)
      camFar = math.max(camFar, (camPos() - pos).Magnitude)
      if S.pre and S.pre.sent then sawZero = true end
    end
    return P.alive
  end, 90, 0.05)
  out.spawned = ok
  out.wait = R.clock() - t0
  out.peak, out.sawSpd, out.sent, out.camFar = peak, sawSpd, sawZero, camFar
  -- 出生那一刻：客户端那一带铺好了没有
  local ready, left = farLeft(camPos())
  local st = far()
  out.readyAtSpawn, out.leftAtSpawn, out.actAtSpawn, out.targetAtSpawn, out.zoneAtSpawn = ready, left, st.act, st.target, st.zone
  out.client = G.testPrepClient
  out.late = S.pre and S.pre.late
  out.left = G.testPrepLeft
  T.runUntil(function() return P.vehicle ~= nil end, 30, 0.05)
  out.veh = P.vehicle
  local t1 = R.clock()
  T.runUntil(function() return not guiOn() end, 16, 0.05)
  out.lift = R.clock() - t1
  out.off = not guiOn()
  out.actAtLift = far().act
  out.preAfter = C.preload
  out.focusRemSoon = focusLog("remove") - rem0
  return out
end

print("① 局内出坦克")
local key1 = G.treeLineup(P)[1]
check(key1 ~= nil and TT.byKey[key1] ~= nil and TT.byKey[key1].branch == "ground", "阵容里第一辆是地面车（" .. tostring(key1) .. "）")
enoughSp()
local pts1
do
  local pad = G.treePadFor(P.team, false, false)
  local pos = G.padSpawnView(P, pad, TT.byKey[key1].play)
  pts1 = { { p = pos, rad = 6 } }
end
local o = sortie(key1, "坦克")
check(o.covered, "点了出击：马上盖上加载画面")
check(o.cap ~= nil and o.cap ~= "" and o.cap ~= C.T("tload.cap"), "左下角写的是这张图（" .. tostring(o.cap) .. "），不是「训练场」")
check(not o.aliveEarly and o.preEarly, "人还没出生，客户端已经在「加载中」")
check(zoneOf(o.camEarly) == "battle" and (o.camEarly - o.pos).Magnitude < 120,
  string.format("镜头先到了出车的地方（离出车点 %.0f 格），不在机库了", (o.camEarly - o.pos).Magnitude))
check(o.camFar < 120, string.format("等的时候镜头一直在那里（最远 %.0f 格）", o.camFar))
check(o.spawned, string.format("出生了（等了 %.1f 秒）", o.wait))
print(string.format("   等的时候客户端远处地形最多还剩 %d 格没拼；服务器等客户端 %.1f 秒；进去时体素还剩 %s 块", o.peak, o.client or -1, tostring(o.left)))
check(o.peak > 200, "等的时候远处的地形真在那一带铺（最多还剩 " .. o.peak .. " 格）")
check((o.client or -1) >= 0 and o.sent and not o.late, "服务器等到客户端回「好了」才出车（客户端是铺完了回的，不是到点）")
check(o.left == 0 and G.terrainAreaLeft(pts1) == 0, "出车那一刻这一片体素写全了")
check(o.readyAtSpawn and o.leftAtSpawn == 0 and o.actAtSpawn == o.targetAtSpawn and o.zoneAtSpawn == "battle",
  string.format("出生那一刻客户端那一带铺好了（没拼的 %s 格，最细第 %s 圈 / 该到第 %s 圈）", tostring(o.leftAtSpawn), tostring(o.actAtSpawn), tostring(o.targetAtSpawn)))
check(o.veh ~= nil and not o.veh.air, "坐进了坦克")
check(o.off and o.lift >= 2.4 and o.lift <= 4.5, string.format("坐进车 %.1f 秒掀开加载画面（12-03「增加进入地图和测试场的时间 等他加载」：至少多盖 2.5 秒）", o.lift))
check(o.preAfter == nil, "掀开以后没有「加载中」的状态了")
check(o.focusAdd == 1, "开着 streaming：等的时候出生点有一个加载中心（" .. o.focusAdd .. " 个）")
-- 掀开以后：镜头归开车的、就在车旁边；远处的地形不用再补铺
do
  local e = o.veh
  local d = e and (camPos() - e.root.CFrame.Position).Magnitude or 1e9
  check(d < 200, string.format("掀开以后镜头在车旁边（%.0f 格）", d))
  local worst = 0
  local t0 = R.clock()
  T.runUntil(function()
    local _, left = farLeft(camPos())
    worst = math.max(worst, left or 0)
    return R.clock() - t0 >= 3
  end, 5, 0.05)
  check(worst <= 60, "掀开以后三秒里不用再补铺（最多排了 " .. worst .. " 格没拼的）")
  -- 脚下的体素在客户端打得到
  local hit
  local p = e.root.CFrame.Position
  R.as("client", function()
    local rp = R.RaycastParams.new()
    rp.FilterType = R.Enum.RaycastFilterType.Include
    rp.FilterDescendantsInstances = { R.workspace.Terrain }
    hit = R.workspace:Raycast(R.Vector3.new(p.X, p.Y + 500, p.Z), R.Vector3.new(0, -2000, 0), rp)
  end)
  check(hit ~= nil, "车脚下的地形在客户端打得到")
end
R.run(21)   -- 加载中心出车以后留 20 秒（12-03 从 12 秒放宽）
check(focusLog("remove") >= 1, "出车以后加载中心收掉了")
backToHangar()
check(zoneOf(camPos()) == "lobby", "回机库：镜头回到机库")

print("② 局内出固定翼（空中出生）")
local t = G.treeOf(P)
local L2 = {}
for _, k in ipairs(G.treeLineup(P)) do table.insert(L2, k) end
local airIt = TT.pickStarter(TT.list[t.nat].air, "air")
if airIt and not t.own[airIt.key] then
  t.res[airIt.key], t.own[airIt.key] = true, true
  table.insert(L2, airIt.key)
end
G.ACT.treeLineup(P, t.nat, L2)
G.treePublish(P)
R.run(1)
check(airIt ~= nil, "阵容里有一架固定翼（" .. tostring(airIt and airIt.key) .. "）")
enoughSp()
local nAir0 = 0
for _, e in ipairs(G.ents) do if e.alive and e.air then nAir0 = nAir0 + 1 end end
-- 点两下（第二下在加载的时候）
R.task.delay(0.6, function() T.act("deployVeh", airIt.key) end)
o = sortie(airIt.key, "固定翼")
local d2 = AD.get(airIt.play)
check(o.aloft and o.spd > 100, string.format("这一架在空中出来（%.0f 格 / 秒）", o.spd))
check(o.covered and not o.aliveEarly, "盖上了加载画面，人还没出生")
check((o.camEarly - o.pos).Magnitude < 5, string.format("镜头先到了空中的出生点（离 %.1f 格，海拔 %.0f）", (o.camEarly - o.pos).Magnitude, o.camEarly.Y))
check(o.spawned, string.format("出生了（等了 %.1f 秒）", o.wait))
print(string.format("   等的时候最多还剩 %d 格没拼；远处地形按 %.0f 格 / 秒定铺多细；服务器等客户端 %.1f 秒", o.peak, o.sawSpd, o.client or -1))
check(math.abs(o.sawSpd - o.spd) < 5, string.format("远处地形照出来时的速度铺（%.0f，出来时 %.0f）", o.sawSpd, o.spd))
check((o.client or -1) >= 0 and o.sent and not o.late, "服务器等到客户端回「好了」才出车")
check(o.readyAtSpawn and o.leftAtSpawn == 0 and o.actAtSpawn == o.targetAtSpawn,
  string.format("出生那一刻客户端那一带铺好了（没拼的 %s 格，最细第 %s 圈）", tostring(o.leftAtSpawn), tostring(o.actAtSpawn)))
check(o.veh ~= nil and o.veh.air and not o.veh.def.heli, "坐进了固定翼")
check(o.off and o.lift >= 2.4 and o.lift <= 4.5, string.format("坐进飞机 %.1f 秒掀开加载画面（至少多盖 2.5 秒）", o.lift))
do
  -- 飞三秒：最细那一圈不换档、新排的没拼的格子不多（照镜头挪动正常换的那几排）
  local act0, worst, changed = far().act, 0, false
  local t0 = R.clock()
  T.runUntil(function()
    local st = far()
    if st.act ~= act0 then changed = true end
    local _, left = farLeft(camPos())
    worst = math.max(worst, left or 0)
    return R.clock() - t0 >= 3
  end, 5, 0.05)
  local e = o.veh
  check(e.alive and C.fly ~= nil and not C.fly.crashed, "飞了三秒还在飞")
  check(not changed, "进去以后最细那一圈没换档（一直是第 " .. act0 .. " 圈）")
  check(worst < 700, "头三秒新排的没拼的格子不多（最多 " .. worst .. " 格）")
end
local nAir = 0
for _, e in ipairs(G.ents) do if e.alive and e.air then nAir = nAir + 1 end end
check(nAir - nAir0 == 1, "点了两下只出了一架（多了 " .. (nAir - nAir0) .. " 架）")
backToHangar()

print("③ 没出成：加载画面马上收、镜头回机库")
enoughSp()
local dep0 = G.ACT.deploy
G.ACT.deploy = function() end   -- 假装出击被拦下了（阶段过了 / 出生点关了）
T.act("deployVeh", key1)
T.runUntil(guiOn, 3, 0.05)
check(guiOn(), "盖上了加载画面")
local okOff = T.runUntil(function() return not guiOn() end, 60, 0.05)
G.ACT.deploy = dep0
check(okOff and not P.alive, "出击被拦下：加载画面收了，人没出生")
R.run(0.5)
check(C.preload == nil, "没有「加载中」的状态了")
check(zoneOf(camPos()) == "lobby", "镜头回到机库")
P.canDeployAt = 0
R.run(6)   -- 再点一次照常能出
enoughSp()
T.act("deployVeh", key1)
local okAgain = T.runUntil(function() return P.alive and P.vehicle ~= nil end, 60, 0.05)
check(okAgain, "再点一次照常出得来")
T.runUntil(function() return not guiOn() end, 16, 0.05)
check(not guiOn(), "加载画面掀开了")
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 800))
T.summary()

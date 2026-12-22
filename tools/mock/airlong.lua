-- 召唤飞机以后飞久一点（模拟器）：python3 tools/mock/run.py tools/mock/airlong.lua [secs=150] [id=<机型>] [ab=1 一直开加力] [ai=1 电脑车、据点防空照常] [far=1 开远处地形] [stream=1 开流式加载] [side=def]
--   用户 12-01「我召唤飞机后开一会就会死」。照出击界面的路子（Tech.lua deployVeh）在阿哈加尔出一架固定翼，
--   不碰杆（键盘操作：松手就保持现在的姿态、油门照出生时的）朝战场飞 secs 秒，每 5 秒记一次位置、离地多高、速度、油门、出界读秒；
--   ① 飞满全程还活着 ② 没有被判撞地 / 出界 / 自己炸（死了的话写清楚是谁、因为什么判的）③ 一路离画出来的地面、地形函数都有高度
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3 = T.R, T.V3
local check = T.check
local SECS = tonumber(TEST_ARGS:match("secs=(%d+)")) or 150
local WANT = TEST_ARGS:match("id=(%w+)")
local AB = TEST_ARGS:match("ab=1") ~= nil
local AI = TEST_ARGS:match("ai=1") ~= nil
local SIDE = TEST_ARGS:match("side=(%a+)") or "atk"
if TEST_ARGS:match("far=1") then T.farMesh = true end
-- stream=1：开着流式加载（12-01 重新打开：目标半径 8192 格；模拟器里假装——离本机玩家超过这个半径的地形、地图零件客户端的射线打不到）
if TEST_ARGS:match("stream=1") then
  R.workspace.StreamingEnabled = true
  R.streamSim = 8192
end

T.mapName = "hoggar"
T.wtMode = true
local G = T.boot()
if not AI then
  G.fortsHold = true
  G.navyNoAI = true
  G.aiVehOff = true
  G.Config.Bots.minPerTeam = 0
end
T.runUntil(function() return G.worldReady end, 900)
local RS = R.services.ReplicatedStorage
local TT = R.require(RS:FindFirstChild("TechTree"))
local Map = G.Map
local me = T.join("P1", 9241, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 60)
local P = G.P[me]
P.team = SIDE
me.Team = G.TEAM[SIDE]
me.Neutral = false
me:SetAttribute("Side", SIDE)
G.pushOne(P)
T.leaveMenu()
T.runUntil(function() return G.round.phase == "battle" end, 200, 1 / 10)
R.run(1)
local C = T.C

local t = G.treeOf(P)
local L2 = {}
for _, k in ipairs(G.treeLineup(P)) do table.insert(L2, k) end
local airIt = nil
if WANT then
  for _, it in ipairs(TT.list[t.nat].air or {}) do if (it.veh or it.key) == WANT or it.key == WANT then airIt = it end end
end
airIt = airIt or TT.pickStarter(TT.list[t.nat].air, "air")
if airIt and not t.own[airIt.key] then
  t.res[airIt.key], t.own[airIt.key] = true, true
  table.insert(L2, airIt.key)
end
G.ACT.treeLineup(P, t.nat, L2)
G.treePublish(P)
R.run(1)
check(airIt ~= nil, "阵容里有一架固定翼（" .. tostring(airIt and airIt.key) .. "）")
local s = G.wtState(P)
s.ground, s.sp = true, 99999
G.treeBrCap = function() return 99 end

-- 谁判它死的：包一层 damageEnt，记下打在这架飞机上的每一下大伤害
local hits = {}
local dmg0 = G.damageEnt
G.damageEnt = function(e, n, by, ...)
  if P.vehicle and e == P.vehicle and (n or 0) >= 50 then
    table.insert(hits, string.format("伤害 %.0f，来自 %s（队 %s，why %s）%s", n, tostring(by and by.name), tostring(by and by.team), tostring(by and by.why),
      debug and debug.traceback and ("\n" .. debug.traceback("", 2):sub(1, 900)) or ""))
  end
  return dmg0(e, n, by, ...)
end

T.act("deployVeh", airIt.key)
T.runUntil(function() return P.alive and P.vehicle ~= nil end, 20)
local e = P.vehicle
check(e ~= nil and e.air, "出来了一架固定翼（" .. tostring(e and e.def and e.def.id) .. "）")
if not (e and e.air) then
  T.summary()
  return
end
R.run(0.5)
local st = C.fly
check(st ~= nil and st.pilot, "客户端接管了")
print(string.format("   出生：油门 %s、速度 %.0f、失速 %.0f、军推最大 %.0f；键盘操作 %s", tostring(st and st.thr), st and st.spd or 0, st and st.d.stall or 0, st and st.d.vMil or 0,
  tostring(st and st.kb)))

local died, minAgl, minFar = nil, math.huge, math.huge
local t0 = os.clock()
for i = 1, math.ceil(SECS / 5) do
  if AB then
    for _ = 1, 50 do
      if C.fly then C.fly.thr = 130 end
      R.run(0.1)
    end
  else
    R.run(5)
  end
  st = C.fly
  local alive = e.alive and P.alive and P.vehicle == e
  local p = (st and st.cf and st.cf.Position) or e.root.CFrame.Position
  local h = Map.height(p.X, p.Z)
  local fg = C.farGround and C.farGround(p.X, p.Z)
  local agl = p.Y - h
  local wa = e.wta
  minAgl = math.min(minAgl, agl)
  if fg then minFar = math.min(minFar, p.Y - fg) end
  print(string.format("   %3d 秒：(%.0f, %.0f, %.0f) 离地 %.0f（画出来的地面 %s） 速度 %.0f 油门 %s 出界 %s 油 %s %s",
    i * 5, p.X, p.Y, p.Z, agl, fg and string.format("%.0f", p.Y - fg) or "—", st and st.spd or -1, tostring(st and math.floor(st.thr or 0)), tostring(e.model:GetAttribute("Oob")),
    tostring(e.model:GetAttribute("Fuel")), alive and "" or "【死了】")
    .. string.format(" 血 %s 超速 %s 断翼 %s", tostring(e.hp and math.floor(e.hp)), tostring(st and st.overK and math.floor(st.overK * 100) / 100), tostring(wa and wa.wing)))
  if not alive then
    died = i * 5
    break
  end
end
if died then
  print(string.format("   第 %d 秒前后死了：crashWhy = %s，客户端 crashed = %s、out = %s，lastHitBy = %s", died, tostring(e.crashWhy), tostring(st and st.crashed), tostring(st and st.out),
    tostring(e.lastHitBy and e.lastHitBy.name)))
  for _, hgt in ipairs(hits) do print("   " .. hgt) end
  for i = math.max(1, #R.sent - 40), #R.sent do
    local m = R.sent[i]
    if m.name == "Msg" or m.name == "Kill" or m.name == "Feed" then
      local a = {}
      for k = 1, math.min(#m.args, 6) do a[k] = tostring(m.args[k]) end
      print("   服务器发：" .. m.name .. " " .. table.concat(a, " | "))
    end
  end
end
check(died == nil, died and ("飞了 " .. died .. " 秒就死了") or ("不碰杆飞了 " .. SECS .. " 秒还活着"))
check(minAgl > 200, string.format("一路离地形最低 %.0f 格", minAgl))
local errs = R.errors or {}
check(#errs == 0, "没有报错（" .. #errs .. "）" .. (errs[1] and ("：" .. tostring(errs[1]):sub(1, 400)) or ""))
if T.fails > 0 then TEST_CODE = 1 end
print(T.fails == 0 and "全部通过" or ("不对 " .. T.fails .. " 条"))

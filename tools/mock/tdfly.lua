-- 飞机试驾飞久一点（模拟器）：python3 tools/mock/run.py tools/mock/tdfly.lua [secs=90] [id=<科技树键 / 机型>] [stream=1] [far=1] [in=none|pull|turn|dive|ab] [match=0]
--   用户 12-01「现在飞机测试驾驶开一下就会坠机」。照机库里点「试驾」的路子（Tech.lua testDrive：阿哈加尔上就在战场这张图上试，
--   固定翼在靶区南边朝北空中出发），出来以后照 in= 的手法飞 secs 秒，每 2 秒记一次位置、离地（地形函数 / 画出来的地面）、速度、油门、
--   过载、超速几成、部件；死了的话写清楚谁判的、因为什么。
--   in=none 不碰杆；pull 每 6 秒拉 2 秒杆；turn 压坡度转弯；dive 推杆俯冲再拉起；ab 一直开加力平飞
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3, Enum = T.R, T.V3, T.Enum
local check = T.check
local SECS = tonumber(TEST_ARGS:match("secs=(%d+)")) or 90
local WANT = TEST_ARGS:match("id=([%w_]+)")
local IN = TEST_ARGS:match("in=(%a+)") or "none"
if TEST_ARGS:match("far=1") then T.farMesh = true end
if TEST_ARGS:match("stream=1") then
  R.workspace.StreamingEnabled = true
  R.streamSim = 8192
end

T.mapName = "hoggar"
T.wtMode = true
if not TEST_ARGS:match("match=0") then T.matchMode = true end
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local RS = R.services.ReplicatedStorage
local TT = R.require(RS:FindFirstChild("TechTree"))
local Map = G.Map
local me = T.join("P1", 9562, true)
T.runUntil(function() return G.round ~= nil end, 30)
local P = G.P[me]
local C = T.C
T.leaveMenu()
T.runUntil(function() return T.findNamed("HangarGo") ~= nil or T.findNamed("HangarTest") ~= nil end, 120, 1 / 10)
R.run(1)
print("   回合阶段 " .. tostring(G.round and G.round.phase) .. "；试驾在：" .. tostring(G.testWhere and G.testWhere()))

-- 挑一架固定翼
local t = G.treeOf(P)
local airIt = nil
if WANT then
  airIt = TT.byKey[WANT]
  if not airIt then
    for _, nat in pairs(TT.list) do
      for _, it in ipairs(nat.air or {}) do if (it.play == WANT or it.veh == WANT) and not airIt then airIt = it end end
    end
  end
end
airIt = airIt or TT.pickStarter(TT.list[t.nat].air, "air")
check(airIt ~= nil, "挑了一架固定翼（" .. tostring(airIt and airIt.key) .. "）")
if not airIt then T.summary() return end
if not t.own[airIt.key] then t.res[airIt.key], t.own[airIt.key] = true, true end
G.treePublish(P)
R.run(0.5)

-- 谁判它死的
local hits = {}
local dmg0 = G.damageEnt
G.damageEnt = function(e, n, by, ...)
  if P.vehicle and e == P.vehicle and (n or 0) >= 50 then
    table.insert(hits, string.format("伤害 %.0f，来自 %s（队 %s）%s", n, tostring(by and by.name), tostring(by and by.team),
      debug and debug.traceback and ("\n" .. debug.traceback("", 2):sub(1, 1200)) or ""))
  end
  return dmg0(e, n, by, ...)
end
-- 客户端报的 crash / 服务器收到的 Drive 操作
local ops = {}
local seen0 = #R.sent

T.act("testDrive", airIt.key)
local okIn = T.runUntil(function() return P.alive and P.vehicle ~= nil and C.fly ~= nil end, 60)
local e = P.vehicle
check(okIn and e ~= nil and e.air and e.testDrive, "坐进了试驾的飞机（" .. tostring(e and e.def and e.def.id) .. "）")
if not (e and e.air and C.fly) then
  for i = math.max(1, #R.sent - 20), #R.sent do
    local m = R.sent[i]
    if m.name == "Msg" then print("   服务器发：" .. tostring(m.args[1]) .. " | " .. tostring(m.args[2])) end
  end
  T.summary()
  return
end
local st = C.fly
local p0 = st.cf.Position
print(string.format("   出生：(%.0f, %.0f, %.0f) 离地 %.0f、速度 %.0f（失速 %.0f、军推最大 %.0f）、油门 %s、键盘操作 %s、机头 (%.2f, %.2f, %.2f)",
  p0.X, p0.Y, p0.Z, p0.Y - Map.height(p0.X, p0.Z), st.spd or 0, st.d.stall or 0, st.d.vMil or 0, tostring(st.thr), tostring(st.kb),
  st.cf.LookVector.X, st.cf.LookVector.Y, st.cf.LookVector.Z))
local tgt = e.testDrive and G.battleRange and G.testWhere and G.testWhere() == "battle" and G.battleRange.airTarget and G.battleRange.airTarget()
if tgt then print(string.format("   空中靶区中心 (%.0f, %.0f, %.0f)，地面 %.0f", tgt.X, tgt.Y, tgt.Z, Map.height(tgt.X, tgt.Z))) end

local function keys(t2, down)
  for _, k in ipairs(t2) do T.key(k, down) end
end
local died, minAgl, minFar = nil, math.huge, math.huge
local STEP = 2
local held = {}
local function hold(list)
  keys(held, false)
  held = list or {}
  keys(held, true)
end
for i = 1, math.ceil(SECS / STEP) do
  local tt = (i - 1) * STEP
  -- 手法
  if IN == "pull" then
    hold(((tt % 6) < 2) and { Enum.KeyCode.S } or nil)
  elseif IN == "turn" then
    hold(((tt % 10) < 6) and { Enum.KeyCode.A } or { Enum.KeyCode.S })
  elseif IN == "dive" then
    local ph = tt % 16
    hold((ph < 4) and { Enum.KeyCode.W } or ((ph < 10) and { Enum.KeyCode.S } or nil))
  elseif IN == "ab" then
    hold({ Enum.KeyCode.LeftShift })
  end
  R.run(STEP)
  st = C.fly
  local alive = e.alive and P.alive and P.vehicle == e
  local p = (st and st.cf and st.cf.Position) or e.root.CFrame.Position
  local h = Map.height(p.X, p.Z)
  local fg = C.farGround and C.farGround(p.X, p.Z)
  local agl = p.Y - h
  local wa = e.wta
  minAgl = math.min(minAgl, agl)
  if fg then minFar = math.min(minFar, p.Y - fg) end
  local lv = st and st.cf and st.cf.LookVector
  print(string.format("   %3d 秒：(%.0f, %.0f, %.0f) 离地 %.0f（画的地面 %s） 速度 %.0f 油门 %s 俯仰 %.0f° 过载 %.1f 超速 %s 出界 %s 油 %s 血 %s 部件 %s 断翼 %s%s",
    i * STEP, p.X, p.Y, p.Z, agl, fg and string.format("%.0f", p.Y - fg) or "—", st and st.spd or -1, tostring(st and math.floor(st.thr or 0)),
    lv and math.deg(math.asin(math.max(-1, math.min(1, lv.Y)))) or 0, st and st.gLoad or 0, tostring(st and st.overK and math.floor(st.overK * 100) / 100),
    tostring(e.model:GetAttribute("Oob")), tostring(e.model:GetAttribute("Fuel")), tostring(e.hp and math.floor(e.hp)), tostring(e.model:GetAttribute("WtaP")),
    tostring(wa and wa.wing), alive and "" or "【死了】"))
  if not alive then
    died = i * STEP
    break
  end
end
hold(nil)
if died then
  print(string.format("   第 %d 秒前后死了：crashWhy = %s，客户端 crashed = %s、out = %s、ground = %s，lastHitBy = %s", died, tostring(e.crashWhy), tostring(st and st.crashed),
    tostring(st and st.out), tostring(st and st.ground), tostring(e.lastHitBy and e.lastHitBy.name)))
  for _, hgt in ipairs(hits) do print("   " .. hgt) end
  for i = math.max(seen0 + 1, #R.sent - 60), #R.sent do
    local m = R.sent[i]
    if m.name == "Msg" or m.name == "Kill" or m.name == "Feed" then
      local a = {}
      for k = 1, math.min(#m.args, 6) do a[k] = tostring(m.args[k]) end
      print("   服务器发：" .. m.name .. " " .. table.concat(a, " | "))
    elseif m.name == "Drive" and type(m.args[1]) == "table" and (m.args[1].op == "wtaHurt" or m.args[1].op == "fix") then
      local ev = m.args[1].ev
      print("   服务器发：Drive " .. tostring(m.args[1].op) .. " " .. ((type(ev) == "table") and table.concat(ev, ",") or ""))
    end
  end
end
check(died == nil, died and ("试驾（" .. IN .. "）飞了 " .. died .. " 秒就死了") or ("试驾（" .. IN .. "）飞了 " .. SECS .. " 秒还活着"))
print(string.format("   一路离地形最低 %.0f 格、离画出来的地面最低 %s 格", minAgl, (minFar < math.huge) and string.format("%.0f", minFar) or "—"))
local errs = R.errors or {}
check(#errs == 0, "没有报错（" .. #errs .. "）" .. (errs[1] and ("：" .. tostring(errs[1]):sub(1, 400)) or ""))
if T.fails > 0 then TEST_CODE = 1 end
print(T.fails == 0 and "全部通过" or ("不对 " .. T.fails .. " 条"))

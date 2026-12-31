-- 卡顿的尖峰（模拟器）：python3 tools/mock/run.py tools/mock/spikes.lua "[测多少秒，默认 8] [id=<机型>] [ground=1 开坦克] [heli=1] [ai=0]"
--   12-02（用户「目前非常非常卡」「9 小时 主线任务就一个 保留画质 做优化」）：平均每帧多少毫秒看不出「隔一会儿卡一下」——
--   这里照真游戏开一局阿哈加尔（战雷式对局、电脑车和据点照常、远处地形开着），出一架飞机（或坦克）带加力朝战场跑，
--   每恢复一次线程都量它自己用了多少 CPU（rbx.lua 的 R.spike：里面再恢复的线程另算、射线另算），列出：
--   ① 最长一次最长的回调（和它的平均：最长 / 平均大的就是隔一会儿干一大票活的）；② 最卡的几帧（客户端、服务器分开）是谁占的
--   模拟器比真 Roblox 慢几倍（Lua 5.4 解释执行、属性读写过元表），只看相对大小和「谁」
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check
local secs = tonumber(TEST_ARGS:match("^%s*(%d+)")) or 8
local WANT = TEST_ARGS:match("id=(%w+)")
local HELI = TEST_ARGS:match("heli=1") ~= nil
local GROUND = TEST_ARGS:match("ground=1") ~= nil
local AI = TEST_ARGS:match("ai=0") == nil
T.farMesh = true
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
local t = G.treeOf(P)
local L2 = {}
for _, k in ipairs(G.treeLineup(P)) do table.insert(L2, k) end
local kind = GROUND and "ground" or (HELI and "heli" or "air")
local it = nil
if WANT then
  for _, x in ipairs(TT.list[t.nat][kind] or {}) do if (x.veh or x.key) == WANT or x.key == WANT then it = x end end
end
it = it or TT.pickStarter(TT.list[t.nat][kind], kind)
if it and not t.own[it.key] then
  t.res[it.key], t.own[it.key] = true, true
  table.insert(L2, it.key)
end
G.ACT.treeLineup(P, t.nat, L2)
G.treePublish(P)
R.run(1)
local s = G.wtState(P)
s.ground, s.sp = true, 99999
G.treeBrCap = function() return 99 end
T.act("deployVeh", it.key)
T.runUntil(function() return P.alive and P.vehicle ~= nil end, 20)
local e = P.vehicle
check(e ~= nil, "出来了（" .. tostring(e and e.def and e.def.id) .. "）")
R.run(3)
print(string.format("后台还在写地形：%s", tostring(R.workspace:GetAttribute("TerrainBusy"))))

local sp = { by = {}, frames = {}, keys = {} }
-- 模拟器自己的垃圾回收（Lua 5.4）会落在随便哪个线程里、一下几百毫秒：量的时候停掉，每步之间（不在任何线程里）手动收一次
collectgarbage("collect")
collectgarbage("stop")
R.spike = sp
-- 游戏代码里按 os.clock 控制每帧干多少活的（小地图现画、写地形、远处地形……）：模拟器的 os.clock 是模拟时间，一步里不走，
--   那些「每帧干到 3 毫秒就让」永远让不出来、一下干完。量的时候让 os.clock 在一步之内跟着真 CPU 走（按 KCPU 折成真游戏大概的快慢）
local KCPU = tonumber(TEST_ARGS:match("kcpu=([%d%.]+)")) or 0.2
local cpu0 = os.clock()
local lastC = 0
R.clockHook = function()
  local v = R.clock() + (os.clock() - cpu0) * KCPU
  if v < lastC then v = lastC end   -- 一步用的 CPU 折完比一步的模拟时间还长：别往回走
  lastC = v
  return v
end
local s0 = R.stepNo or 0
local N = math.floor(secs * 30)
for _ = 1, N do
  if C.fly and not HELI and not GROUND then C.fly.thr = 130 end
  if GROUND and C.drive then C.drive.thr = 1 end
  cpu0 = os.clock()
  R.step(1 / 30)
  R.spike = nil
  collectgarbage("collect")
  R.spike = sp
end
R.spike = nil
R.clockHook = nil
-- 每步新分配多少（垃圾回收停着、步与步之间收干净：一步里涨的就是这一步新建的表、字符串、闭包……）
do
  local tot, nS = 0, 0
  for _ = 1, 60 do
    collectgarbage("collect")
    local k0 = collectgarbage("count")
    R.step(1 / 30)
    tot = tot + (collectgarbage("count") - k0)
    nS = nS + 1
  end
  print(string.format("每步新分配约 %.0f KB（服务器、客户端加在一起；模拟器自己的也在里面）", tot / nS))
end
collectgarbage("restart")

local rows = {}
for k, b in pairs(sp.by) do rows[#rows + 1] = { k = k, b = b } end
table.sort(rows, function(a, b) return a.b.max > b.b.max end)
print(string.format("一共 %d 步。最长一次最长的回调（毫秒；平均 = 总和 / 步数）：", N))
print("     最长    平均/步   次数   最长/平均  哪边    第几步  谁")
for i = 1, math.min(30, #rows) do
  local r = rows[i]
  local avg = r.b.sum / N
  print(string.format("  %7.2f  %8.3f  %6d  %8.1f   %-6s  %5d   %s", r.b.max * 1000, avg * 1000, r.b.n,
    (r.b.sum > 0) and (r.b.max / (r.b.sum / math.max(1, r.b.n))) or 0, r.b.side, r.b.at - s0, r.k))
end
for _, sd in ipairs({ "client", "server" }) do
  local fr = {}
  local tot = 0
  for st, f in pairs(sp.frames) do
    if st > s0 then
      fr[#fr + 1] = { st = st, f = f }
      tot = tot + (f[sd] or 0)
    end
  end
  table.sort(fr, function(a, b) return (a.f[sd] or 0) > (b.f[sd] or 0) end)
  print(string.format("%s 最卡的几步（平均每步 %.2f 毫秒）：", sd, tot / N * 1000))
  for i = 1, math.min(8, #fr) do
    local f = fr[i]
    local tops = {}
    for k, v in pairs(f.f.top) do
      local b = sp.by[k]
      if b and b.side == sd then tops[#tops + 1] = { k = k, v = v } end
    end
    table.sort(tops, function(a, b) return a.v > b.v end)
    local txt = {}
    for j = 1, math.min(4, #tops) do txt[#txt + 1] = string.format("%s %.1f", tops[j].k, tops[j].v * 1000) end
    print(string.format("   第 %4d 步  %6.1f 毫秒  ← %s", f.st - s0, (f.f[sd] or 0) * 1000, table.concat(txt, "，")))
  end
end
local errs = R.errors or {}
check(#errs == 0, "没有报错（" .. #errs .. "）" .. (errs[1] and ("：" .. tostring(errs[1]):sub(1, 400)) or ""))
if T.fails > 0 then TEST_CODE = 1 end
T.summary()

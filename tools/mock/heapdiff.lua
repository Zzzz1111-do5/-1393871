-- 哪张表一直在长（模拟器）：python3 tools/mock/run.py tools/mock/heapdiff.lua "[两次之间模拟多少秒，默认 60] [ground=1] [heli=1]"
--   leaks.lua 看到 Lua 内存慢慢涨时用：开一局阿哈加尔、出一架飞机（或坦克）飞着，隔一段时间对整个 Lua 堆拍两次「快照」——
--   从服务器、客户端的 G 表和游戏模块的函数（上值）出发，走遍能走到的表，按第一次走到它的路径记下每张表有几项；
--   两次比，列出项数涨得最多的表（路径 = 从哪个模块的哪个局部变量 / 字段走到的）
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check
local secs = tonumber(TEST_ARGS:match("^%s*(%d+)")) or 60
local HELI = TEST_ARGS:match("heli=1") ~= nil
local GROUND = TEST_ARGS:match("ground=1") ~= nil
T.farMesh = true
T.mapName = "hoggar"
T.wtMode = true
local G = T.boot()
T.runUntil(function() return G.worldReady end, 900)
local RS = R.services.ReplicatedStorage
local TT = R.require(RS:FindFirstChild("TechTree"))
local me = T.join("P1", 9244, true)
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
local it = TT.pickStarter(TT.list[t.nat][kind], kind)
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
local function deploy()
  T.act("deployVeh", it.key)
  T.runUntil(function() return P.alive and P.vehicle ~= nil end, 30)
end
deploy()
check(P.vehicle ~= nil, "出来了（" .. tostring(P.vehicle and P.vehicle.def and P.vehicle.def.id) .. "）")

-- 模拟器自己的表（实例、信号、调度）不算：只看游戏代码的
local skip = {}
for _, x in ipairs({ R, R.services, R.workspace, _G, package.loaded, string, math, table, coroutine, debug, os, io }) do
  if type(x) == "table" then skip[x] = true end
end
local function short(src) return (tostring(src or "?"):match("([^/]+)$")) or "?" end
local TOP = TEST_ARGS:find("top=1", 1, true) ~= nil
local CAP = TOP and 1e9 or 4000            -- top=1：大表也走完（数表的张数）
local QMAX = TOP and 4e7 or 3000000
local function snapshot()
  collectgarbage("collect")
  local seen = setmetatable({}, { __mode = "k" })
  local out = {}     -- 路径 → 项数
  local cnt = {}     -- 路径 → 几张表（数组里的一张张表路径一样）
  local queue = {}
  local function push(v, path)
    local tv = type(v)
    if (tv ~= "table" and tv ~= "function") or seen[v] or skip[v] then return end
    -- 模拟器的实例 / 数据类型（有 _cls、_p 的）不往里走
    if tv == "table" and (rawget(v, "_cls") ~= nil or rawget(v, "_p") ~= nil) then return end
    seen[v] = true
    queue[#queue + 1] = { v, path }
  end
  push(G, "G(server)")
  push(C, "G(client)")
  -- 每帧回调（直接连在 RenderStepped / Heartbeat 上的，和 BindToRenderStep 的）：它们的上值是各模块自己的局部表
  push(R.RenderStepped, "RenderStepped")
  push(R.Heartbeat, "Heartbeat")
  if R.boundSteps then push(R.boundSteps, "BindToRenderStep") end
  local qi = 1
  while qi <= #queue and qi < QMAX do
    local v, path = queue[qi][1], queue[qi][2]
    qi = qi + 1
    if type(v) == "table" then
      local n = 0
      for k, x in next, v do
        n = n + 1
        if n <= CAP then   -- 很大的表只往前走一段（数项数照样全数）
          local kn = (type(k) == "string") and k or ("[" .. type(k) .. "]")
          push(x, path .. "." .. kn)
          if type(k) == "table" or type(k) == "function" then push(k, path .. ".<key>") end
        end
      end
      out[path] = (out[path] or 0) + n
      cnt[path] = (cnt[path] or 0) + 1
    else
      local info = debug.getinfo(v, "S")
      local src = info and info.source or ""
      if src:find("/src/", 1, true) then
        for i = 1, 200 do
          local name, x = debug.getupvalue(v, i)
          if not name then break end
          push(x, short(src) .. ":" .. tostring(info.linedefined) .. "↑" .. name)
        end
      end
    end
  end
  return out, #queue, cnt
end
local A, nA, CA = snapshot()
local kb0 = collectgarbage("count")
print(string.format("快照一：走到 %d 张表 / 函数，Lua %d KB", nA, math.floor(kb0)))
-- top=1：不比两次，只列现在最大的表（项数）、按模块数表的个数——看 Lua 堆里常驻的是谁（垃圾回收每一轮都要走一遍）
if TOP then
  local rows = {}
  for k, n in pairs(A) do rows[#rows + 1] = { k = k, n = n, c = CA[k] or 0 } end
  table.sort(rows, function(a, b) return a.n > b.n end)
  print("项数最多的（同一路径的表加在一起；张 = 这条路径上有几张表）：")
  for i = 1, math.min(40, #rows) do print(string.format("  %9d 项 %8d 张  %s", rows[i].n, rows[i].c, rows[i].k:sub(1, 160))) end
  table.sort(rows, function(a, b) return a.c > b.c end)
  print("表的张数最多的（垃圾回收每一轮要一张张走）：")
  for i = 1, math.min(40, #rows) do print(string.format("  %8d 张 %9d 项  %s", rows[i].c, rows[i].n, rows[i].k:sub(1, 160))) end
end
for _ = 1, math.floor(secs * 30) do
  if C.fly and not HELI and not GROUND then C.fly.thr = 130 end
  if GROUND and C.drive then C.drive.thr = 1 end
  R.step(1 / 30)
  if not (P.alive and P.vehicle) then deploy() end
end
local B, nB = snapshot()
local kb1 = collectgarbage("count")
print(string.format("快照二（%d 秒后）：走到 %d 张表 / 函数，Lua %d KB（%+d KB）", secs, nB, math.floor(kb1), math.floor(kb1 - kb0)))
local rows = {}
for k, n in pairs(B) do
  local d = n - (A[k] or 0)
  if d > 0 then rows[#rows + 1] = { k = k, d = d, n = n } end
end
table.sort(rows, function(a, b) return a.d > b.d end)
print("项数涨得最多的表（路径：第一次走到它的地方）：")
for i = 1, math.min(40, #rows) do
  print(string.format("  %+7d  （现在 %7d）  %s", rows[i].d, rows[i].n, rows[i].k:sub(1, 160)))
end
local errs = R.errors or {}
check(#errs == 0, "没有报错（" .. #errs .. "）" .. (errs[1] and ("：" .. tostring(errs[1]):sub(1, 300)) or ""))
if T.fails > 0 then TEST_CODE = 1 end
T.summary()

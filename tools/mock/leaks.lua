-- 长时间跑会不会越积越多（模拟器）：python3 tools/mock/run.py tools/mock/leaks.lua "[模拟多少秒，默认 120] [ground=1 开坦克] [heli=1]"
--   12-02（用户截图内存 6.4 GB、「目前非常非常卡」）：照真游戏开一局阿哈加尔（战雷式对局、电脑车和据点照常、远处地形开着），出一架飞机（或坦克）
--   带加力一直飞（到边上自动掉头），每 10 秒记一次：workspace 各顶层文件夹的实例数、PlayerGui 的实例数、Lua 占的内存（垃圾回收以后）、
--   实体数。最后列出一直在涨的——玩久了内存越来越大、越来越卡的那种
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check
local secs = tonumber(TEST_ARGS:match("^%s*(%d+)")) or 120
local HELI = TEST_ARGS:match("heli=1") ~= nil
local GROUND = TEST_ARGS:match("ground=1") ~= nil
T.farMesh = true
T.mapName = "hoggar"
T.wtMode = true
local G = T.boot()
T.runUntil(function() return G.worldReady end, 900)
local RS = R.services.ReplicatedStorage
local TT = R.require(RS:FindFirstChild("TechTree"))
local me = T.join("P1", 9243, true)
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

local function snap()
  local by = {}
  for _, c in ipairs(R.workspace:GetChildren()) do
    by[c.Name] = (by[c.Name] or 0) + 1 + #c:GetDescendants()
  end
  local pg = me:FindFirstChild("PlayerGui")
  by["(PlayerGui)"] = pg and #pg:GetDescendants() or 0
  by["(Lighting)"] = #R.services.Lighting:GetDescendants()
  by["(ReplicatedStorage)"] = #RS:GetDescendants()
  local nE = 0
  for _, e in ipairs(G.ents or {}) do if e.alive then nE = nE + 1 end end
  by["(实体)"] = nE
  collectgarbage("collect")
  by["(Lua KB)"] = math.floor(collectgarbage("count"))
  return by
end
local rows = {}
local t0 = R.clock()
rows[1] = { t = 0, s = snap() }
local N = math.floor(secs / 10)
for i = 1, N do
  for _ = 1, 300 do
    if C.fly and not HELI and not GROUND then C.fly.thr = 130 end
    if GROUND and C.drive then C.drive.thr = 1 end
    R.step(1 / 30)
  end
  if not (P.alive and P.vehicle) then deploy() end   -- 被打下来 / 撞了：再出一架接着跑
  rows[#rows + 1] = { t = math.floor(R.clock() - t0 + 0.5), s = snap() }
  print(string.format("  %3d 秒：实例 %d，Lua %d KB", rows[#rows].t, rows[#rows].s["(PlayerGui)"] + (rows[#rows].s.EntView or 0) + (rows[#rows].s.ClientFx or 0), rows[#rows].s["(Lua KB)"]))
end
-- 一直在涨的：后一半的平均比前一半的多、最后一次是最大的那几次之一、最后三分之一还在涨
local keys = {}
for k in pairs(rows[#rows].s) do keys[#keys + 1] = k end
table.sort(keys)
print("每 10 秒（模拟时间）的计数：")
local grow = {}
for _, k in ipairs(keys) do
  local vals = {}
  for _, r in ipairs(rows) do vals[#vals + 1] = r.s[k] or 0 end
  local h = math.floor(#vals / 2)
  local a, b = 0, 0
  for i = 1, h do a = a + vals[i] end
  for i = h + 1, #vals do b = b + vals[i] end
  a, b = a / math.max(h, 1), b / math.max(#vals - h, 1)
  local mx = 0
  for _, v in ipairs(vals) do if v > mx then mx = v end end
  local tag = ""
  -- 涨到一个数就停的（飞到有景物的地方、池子装满）不算：最后三分之一还在涨才算
  local v23 = vals[math.max(1, math.floor(#vals * 2 / 3))]
  if b > a * 1.01 + 20 and vals[#vals] >= mx * 0.95 and vals[#vals] > v23 + math.max(5, 0.01 * v23) then
    tag = "  ← 一直在涨"
    grow[#grow + 1] = k
  end
  local show = {}
  for i = 1, #vals, math.max(1, math.floor(#vals / 8)) do show[#show + 1] = tostring(vals[i]) end
  if (show[#show] ~= tostring(vals[#vals])) then show[#show + 1] = tostring(vals[#vals]) end
  print(string.format("  %-24s %s%s", k, table.concat(show, " → "), tag))
end
print("一直在涨的：" .. ((#grow > 0) and table.concat(grow, "、") or "没有"))
local errs = R.errors or {}
check(#errs == 0, "没有报错（" .. #errs .. "）" .. (errs[1] and ("：" .. tostring(errs[1]):sub(1, 300)) or ""))
if T.fails > 0 then TEST_CODE = 1 end
T.summary()

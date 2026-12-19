-- 电脑车寻路「这段路有没有石头挡」（MapHoggar.segBlocked，12-02 卡顿排查改成只看附近的石头、每块石头只看最近的几个取样点）：
--   python3 tools/mock/run.py tools/mock/segblock.lua
--   和原来的算法（沿线每 10 格取一个点问 rockAt）逐条对照：① 交战区里随便画的六万条；② 贴着每块石头的边擦过去的（最容易差在取样点上）——一条都不能不一样
local T = dofile(MOCK_DIR .. "/common.lua")
local R = T.R
T.mapName = "hoggar"
local G = T.boot()
T.runUntil(function() return G.worldReady end, 900)
local Map = G.Map
local floor, sqrt, max = math.floor, math.sqrt, math.max
local function ref(ax, az, bx, bz, pad)
  local dx, dz = bx - ax, bz - az
  local L = sqrt(dx * dx + dz * dz)
  local n = max(1, floor(L / 10))
  for q = 0, n do
    local t = q / n
    if Map.rockAt(ax + dx * t, az + dz * t, pad or 8) then return true end
  end
  return false
end
local rng = R.Random and R.Random.new(42) or nil
local seed = 42
local function nn(a, b) seed = (seed * 1103515245 + 12345) % 2147483648 return a + (b - a) * seed / 2147483648 end
rng = { NextNumber = function(_, a, b) return nn(a, b) end }
local bad, nT, nB = 0, 0, 0
local t0 = os.clock()
for i = 1, 60000 do
  local ax, az = rng:NextNumber(-8400, 8400), rng:NextNumber(-8400, 8400)
  local L = (i % 3 == 0) and rng:NextNumber(0, 2000) or rng:NextNumber(0, 300)
  local a = rng:NextNumber(0, 2 * math.pi)
  local bx, bz = ax + math.cos(a) * L, az + math.sin(a) * L
  local pad = (i % 2 == 0) and 8 or nil
  local r1 = Map.segBlocked(ax, az, bx, bz, pad)
  local r2 = ref(ax, az, bx, bz, pad)
  if r1 ~= r2 then bad = bad + 1 end
  if r2 then nB = nB + 1 end
  nT = nT + 1
end
print(string.format("segBlocked 对照：%d 条，挡住的 %d 条，不一样的 %d 条（%.1f 秒）", nT, nB, bad, os.clock() - t0))
T.check(bad == 0 and nB > 100, "① 随便画的线段：和原来逐点问的结果一样（不一样的 " .. bad .. " 条）")
-- 贴着石头边擦过去的线段（最容易差在取样点上）
local bad2, nT2, nB2 = 0, 0, 0
local maxR = 0
for _, q in ipairs(Map.ROCKS) do
  if q.r > maxR then maxR = q.r end
  for j = 1, 12 do
    local pad = (j % 2 == 0) and 8 or nil
    local rr = q.r + (pad or 8)
    local a = rng:NextNumber(0, 2 * math.pi)
    local off = rr + rng:NextNumber(-3, 3)
    local cx, cz = q.x + math.cos(a + math.pi / 2) * off, q.z + math.sin(a + math.pi / 2) * off
    local L1, L2 = rng:NextNumber(0, 300), rng:NextNumber(0, 300)
    local ax, az = cx - math.cos(a) * L1, cz - math.sin(a) * L1
    local bx, bz = cx + math.cos(a) * L2, cz + math.sin(a) * L2
    local r1, r2 = Map.segBlocked(ax, az, bx, bz, pad), ref(ax, az, bx, bz, pad)
    if r1 ~= r2 then bad2 = bad2 + 1 end
    if r2 then nB2 = nB2 + 1 end
    nT2 = nT2 + 1
  end
end
print(string.format("贴着石头擦过：%d 条，挡住的 %d 条，不一样的 %d 条；石头最大占地半径 %.1f", nT2, nB2, bad2, maxR))
T.check(bad2 == 0 and nB2 > 100, "② 贴着石头边擦过的：一样（不一样的 " .. bad2 .. " 条）")
if T.fails > 0 then TEST_CODE = 1 end
T.summary()

-- 没烘焙时后台写地形照客户端卡不卡调（World.lua cliSlow，12-02）：python3 tools/mock/run.py tools/mock/cliterrain.lua
--   Studio 里服务器和客户端并行跑，客户端收到地形要建网格——服务器只看自己每帧多长量不到。客户端（Client/Perf.lua）每秒报一次每帧多长（操作 cliMs）：
--   ① 客户端报 60 毫秒一帧（不到 25 帧）：后台一帧写的份数降下来，但不低于 4 份
--   ② 客户端报 16 毫秒（60 帧）：份数照旧往上加
local T = dofile(MOCK_DIR .. "/common.lua")
local R = T.R
local check = T.check
T.mapName = "hoggar"
T.wtMode = true
local G = T.boot()
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 9247, false)
local P = G.P[me]
check(R.workspace:GetAttribute("TerrainBusy") == true, "后台在写地形")
check(G.ACT.cliMs ~= nil, "服务器认 cliMs 这个操作")
local function feed(ms, secs)
  local lo, hi = 1e9, -1e9
  for _ = 1, math.floor(secs * 60) do   -- 一秒 60 帧：服务器量到的一帧 16.7 毫秒（不到 22 毫秒才往上加）
    G.ACT.cliMs(P, ms)
    R.step(1 / 60)
    local k = G.terrainBgK or 0
    if k < lo then lo = k end
    if k > hi then hi = k end
  end
  return lo, hi, G.terrainBgK
end
-- 先跑一会儿让份数爬上去（模拟器里服务器一帧很短）
local _, _, k0 = feed(16, 4)
print("客户端 16 毫秒：份数到了 " .. tostring(k0))
local lo1, _, k1 = feed(60, 3)
print(string.format("客户端 60 毫秒：份数降到 %s（最低 %s）", tostring(k1), tostring(lo1)))
check(k0 and k1 and k1 < k0 and lo1 >= math.min(4, k0), string.format("① 客户端卡：份数降下来（%s → %s），不低于 4", tostring(k0), tostring(k1)))
local _, hi2, k2 = feed(16, 4)
print("客户端又回到 16 毫秒：份数到了 " .. tostring(k2))
check(k2 and k2 > k1, string.format("② 客户端不卡：份数照旧往上加（%s → %s）", tostring(k1), tostring(k2)))
local errs = R.errors or {}
check(#errs == 0, "没有报错（" .. #errs .. "）" .. (errs[1] and ("：" .. tostring(errs[1]):sub(1, 300)) or ""))
if T.fails > 0 then TEST_CODE = 1 end
T.summary()

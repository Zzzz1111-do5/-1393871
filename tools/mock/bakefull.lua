-- python3 tools/mock/run.py tools/mock/bakefull.lua "py=<装了 zstandard 的 python>"
-- 整个走一遍（12-28 第一百一十包）：开服时试出能现场烘焙 → 体素沉下去、石头烤成真外形的碰撞体、钟点压到 7.3；进一个玩家坐坦克试驾 →
--   本机的沙丘网格、扫描的石头摆出来；炸一下 → 不挖体素、画弹坑；没有报错。天空、沙纹那两样解压太慢，这里跳过（单独在真 Luau 里对过）
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check
R.bakeOk, R.surfaceOk = true, true
R.zstd = TEST_ARGS:match("py=(%S+)") or "python3"
T.mapName, T.wtMode, T.matchMode, T.farMesh = "hoggar", true, true, true
R.workspace:SetAttribute("FarMeshCfg", "7,6,10")
R.workspace:SetAttribute("DuneTilesCfg", "2,3,5")
local G = T.boot()
G.fortsHold, G.navyNoAI, G.aiVehOff = true, true, true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 1200)
local ws, Map, RS = R.workspace, G.Map, R.services.ReplicatedStorage
print("① 服务器")
check(ws:GetAttribute("BakeArt") == true and ws:GetAttribute("DuneDrop") == 0.8, "试出来能烤（BakeArt）、体素沉 0.8 格（DuneDrop）")
check(math.abs(Map.height(300, 400) - Map.voxelHeight(300, 400) - 0.8) < 1e-6, "写体素用沉下去的高度")
check(ws:GetAttribute("RockArt") == true and Map.rockVoxOn == false, "石头现场烤成了，不写进体素（" .. tostring(R.require(RS.RockBake).why) .. "）")
local hr = G.hoggarRocks()
check(hr.mesh > 500 and hr.ball == 0, string.format("碰撞体：真外形 %d 块、圆球 %d 块", hr.mesh, hr.ball))
check(math.abs(R.services.Lighting.ClockTime - 7.3) < 0.03, "钟点 " .. R.services.Lighting.ClockTime)
print("② 进一个玩家，坦克试驾到战场")
R.require(R.services.StarterPlayer.StarterPlayerScripts.Client.BakeArt)
local A = R.require(RS.SkyArt)
for k in pairs(A) do A[k] = "" end   -- 天空跳过
R.require(RS.SandArt).ripple = ""
local me = T.join("P1", 9931, true)
T.runUntil(function() return G.round ~= nil and G.P[me] ~= nil and G.P[me].data ~= nil end, 30)
local P, C = G.P[me], T.C
T.leaveMenu()
R.run(1)
T.act("testDrive", "de_leo2a6")
check(T.runUntil(function() return P.vehicle ~= nil and P.vehicle.testDrive end, 240), "坐进试驾的坦克")
local cam = ws.CurrentCamera
local function look() end
look()
T.runUntil(function() look() return C.duneTiles and C.duneTiles.on and C.duneTiles.queue == 0 and C.bigRocks and C.bigRocks.on end, 25)
check(C.duneTiles.on, "平滑沙丘：" .. tostring(C.duneTiles.why) .. "，摆着 " .. tostring(C.duneTiles.n) .. " 块")
check(C.bigRocks.on and C.bigRocks.n > 100, "扫描的石头：" .. tostring(C.bigRocks.why) .. "，摆着 " .. tostring(C.bigRocks.n) .. " 块（" .. tostring(C.bakeArt.rocks) .. "）")
check(C.groundSkin == true, "看得见的地面归网格管")
print("③ 炸一下")
local x, z = 2000, 1000   -- 出生点跟前不留坑（blocked）
G.crater(R.Vector3.new(x, Map.height(x, z), z), { boom = "bomb", splash = 30, dmg = 100 })
R.run(1)
check((ws:GetAttribute("VpScorch") or ""):find("2000,1000") ~= nil, "服务器只记一笔：" .. tostring(ws:GetAttribute("VpScorch")))
check(C.scarStat and (C.scarStat.dug or 0) >= 1, "客户端画了弹坑：" .. tostring(C.scarStat and C.scarStat.dug))
local p = Map.fxTop(R.Vector3.new(x, Map.height(x, z) - 0.8, z))
check(math.abs(p.Y - Map.height(x, z) - 0.02) < 1e-6, "弹着点抬到看得见的地面上")
print("④ 报错")
local errs = {}
for _, e in ipairs(R.errors or {}) do errs[#errs + 1] = tostring(e) end
check(#errs == 0, "没有报错（" .. #errs .. "）" .. (errs[1] and ("：" .. errs[1]:sub(1, 300)) or ""))
print(T.fails == 0 and "全部通过" or (T.fails .. " 项不对"))
TEST_CODE = T.fails == 0 and 0 or 1

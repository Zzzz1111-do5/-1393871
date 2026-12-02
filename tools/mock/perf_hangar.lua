-- 机库里卡不卡（模拟器）：python3 tools/mock/run.py tools/mock/perf_hangar.lua "[测多少秒，默认 4] [tree=1 打开科技树]"
--   12-02（用户「目前非常非常卡」）：在机库 / 菜单里待着的时候客户端每帧在干什么——每个回调多少 CPU、每帧建 / 删 / 改属性多少次（哪一行最多）、
--   界面有多少元素。阿哈加尔、战雷式对局照常（服务器后台照样在写地形）
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check
local K = dofile(MOCK_DIR .. "/perfkit.lua")(T)
local secs = tonumber(TEST_ARGS:match("^%s*(%d+)")) or 4
local TREE = TEST_ARGS:match("tree=1") ~= nil
T.farMesh = true
T.mapName = "hoggar"
T.wtMode = true
local G = T.boot()
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 9245, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 60)
local P = G.P[me]
P.team = "atk"
me.Team = G.TEAM.atk
me.Neutral = false
me:SetAttribute("Side", "atk")
G.pushOne(P)
R.run(3)
local C = T.C
if TREE and C.openTechTree then pcall(C.openTechTree) R.run(1) end
check(not P.alive, "人在机库（没出生）")
K.inventory("机库", me)
local timed = { t = {}, n = {} }
K.wrap(C, "^step", "客户端 G.", timed)
K.wrap(G, "Step$", "服务器 G.", timed)
K.measure("机库里待着", secs, timed, nil)
local errs = R.errors or {}
check(#errs == 0, "没有报错（" .. #errs .. "）" .. (errs[1] and ("：" .. tostring(errs[1]):sub(1, 400)) or ""))
if T.fails > 0 then TEST_CODE = 1 end
T.summary()

-- 局内的出击页、被击毁以后的画面（模拟器）：python3 tools/mock/run.py tools/mock/uishots3.lua dir=<输出目录>
--   12-04 用户「目前游戏ui ai感卡通感很强」：机库、战斗界面以外还要看——
--   21 出击页（WtSpawn：这一局里被击毁 / 长按 H 回来以后重新选车）
--   每张写成 JSON（tools/mock/uidump.lua），tools/mock/hud_render.py 画成图
local T = dofile(MOCK_DIR .. "/common.lua")
local R = T.R
local check = T.check
local dir = TEST_ARGS:match("dir=(%S+)") or "."
local dump = dofile(MOCK_DIR .. "/uidump.lua")

T.wtMode = true
T.matchMode = true
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.Config.Bots.minPerTeam = 0
G.Config.Match.wait = 3
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 9641, true)
T.runUntil(function() return G.round ~= nil and G.P[me] ~= nil end, 30)
local P = G.P[me]
T.leaveMenu()
R.run(2)
local C = T.C
local function shot(tag, name)
  local items = dump(T, me, dir .. "/" .. tag .. "_" .. name .. ".json", true)
  print(string.format("拍了 %s_%s（%d 个元素）", tag, name, #items))
end
local key = G.treeLineup(P)[1]
T.act("matchJoin", key)
T.runUntil(function() return G.round.phase ~= "queue" end, 20)
T.runUntil(function() return P.vehicle ~= nil end, 15)
R.run(1)
check(C.S and C.S.inMatch == true, "进了这一局、坐进了车")
-- 22 被击毁：把自己的车打掉
-- 21 出击页：照长按 H 那样回去（同 hangarsp.lua）
T.remoteAs(me, "Drive", { op = "exit", hangar = true })
T.runUntil(function() return P.vehicle == nil end, 10)
T.runUntil(function() return C.wtSpawnOn and C.wtSpawnOn() end, 10)
R.run(1)
check(C.wtSpawnOn and C.wtSpawnOn(), "出击页开着")
shot("21", "spawn")
T.summary()

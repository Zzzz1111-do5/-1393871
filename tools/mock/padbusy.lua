-- 开局自动出击撞上召唤台被占（模拟器）：python3 tools/mock/run.py tools/mock/padbusy.lua
--   12-13 排查截图时发现：点「加入战斗」以后，台是点那一下挑的，等加载画面那几秒电脑车从这个台出来了——出车失败，
--   人却已经生在基地里（没车），出击页又只在「没活着」的时候开：卡死。现在：
--   ① 挑的台被占：换一个空着的台，照样坐进车
--   ② 台全被占、一直占着：等几秒还不行就把人收回去（不算阵亡），回出击页能重新点；没有「活着没车」的人
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check

T.wtMode = true
T.matchMode = true
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
G.Config.Match.wait = 3
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 9671, true)
T.runUntil(function() return G.round ~= nil and G.P[me] ~= nil end, 30)
local P = G.P[me]
T.leaveMenu()
R.run(2)
local C = T.C
local key = G.treeLineup(P)[1]

print("① 挑的台被占：换一个空着的")
local busy0 = G.padBusy
local first = nil
-- 第一次挑的那个台一直算被占（电脑车停在上面）
G.padBusy = function(p)
  if first == nil then first = p end
  if p == first then return true end
  return busy0(p)
end
T.act("matchJoin", key)
T.runUntil(function() return G.round.phase ~= "queue" end, 20)
T.runUntil(function() return P.vehicle ~= nil end, 20)
check(P.vehicle ~= nil and P.alive, "坐进了车（" .. tostring(P.vehicle and P.vehicle.def and P.vehicle.def.id) .. "）")
check(first ~= nil and P.vehicle ~= nil and (P.vehicle.padId ~= first.id), "出在另一个台上（原来挑的 " .. tostring(first and first.id) .. "，出在 " .. tostring(P.vehicle and P.vehicle.padId) .. "）")

print("② 台全被占：收回去、回出击页")
T.remoteAs(me, "Drive", { op = "exit", hangar = true })
T.runUntil(function() return P.vehicle == nil and not P.alive end, 10)
R.run(1)
G.padBusy = busy0
-- 每个地面召唤台上停一辆车（同电脑车刚出来还没开走）
local VD = R.require(R.services.ReplicatedStorage:FindFirstChild("VehDefs"))
local blockers = {}
for _, p in ipairs(G.pads or {}) do
  if p.team == P.team and p.kind == "veh" then
    local d = VD.get("t72b3")
    local b = G.newVehicle(P.team, "t72b3", p.base * T.CF(0, d.H / 2, 0))
    if b then
      G.moveEnt(b, p.base * T.CF(0, d.H / 2, 0))
      table.insert(blockers, b)
    end
  end
end
check(#blockers > 0, "每个地面召唤台上停了一辆车（" .. #blockers .. " 辆）")
T.act("deployVeh", key)
local stuck = 0
for _ = 1, 16 do
  R.run(0.5)
  if P.alive and P.vehicle == nil and P.char ~= nil then stuck = stuck + 1 end
end
R.run(1)
check(not P.alive and P.char == nil and P.vehicle == nil, string.format("等不到空台：人收回去了（活着 %s、角色 %s）", tostring(P.alive), tostring(P.char)))
check(stuck <= 10, string.format("没有一直「活着没车」（%d / 16 次看到，最多等 4 秒）", stuck))
T.runUntil(function() return C.wtSpawnOn and C.wtSpawnOn() end, 10)
check(C.wtSpawnOn and C.wtSpawnOn(), "回到了出击页（能重新点）")
for _, b in ipairs(blockers) do pcall(G.removeEnt, b) end
R.run(1)
T.act("deployVeh", key)
T.runUntil(function() return P.vehicle ~= nil end, 20)
check(P.vehicle ~= nil, "台空出来以后再点：坐进了车")
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 600))
T.summary()

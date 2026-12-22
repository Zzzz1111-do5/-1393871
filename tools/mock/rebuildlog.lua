-- 调试（11-29「游戏有点卡」）：战雷式对局准备阶段坐在车里，谁在一直建车模（perf_wt 量到客户端每帧新建 7 块零件：VehModels.lua 的 add）
--   python3 tools/mock/run.py tools/mock/rebuildlog.lua
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
T.mapName = "hoggar"
T.wtMode = true
T.matchMode = true
local G = T.boot()
G.Config.Match.wait = 3
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 7401, true)
T.runUntil(function() return G.round ~= nil end, 30)
local P = G.P[me]
T.leaveMenu()
R.run(1)
local key = G.treeLineup(P)[1]
T.act("matchJoin", key)
T.runUntil(function() return G.round.phase ~= "queue" end, 20)
T.runUntil(function() return P.vehicle ~= nil end, 15)
local C = T.C
local VM = R.require(R.services.StarterPlayer:FindFirstChild("StarterPlayerScripts"):FindFirstChild("Client"):FindFirstChild("VehModels"))
local n, seen = 0, {}
local b0 = VM.build
VM.build = function(d, ...)
  n = n + 1
  local tb = debug.traceback("", 2)
  local k = (d and d.id or "?") .. " | " .. tb:gsub("\n", " / "):sub(1, 300)
  seen[k] = (seen[k] or 0) + 1
  local M = b0(d, ...)
  local em = P.vehicle and P.vehicle.model
  local function a(nm) return em and tostring(em:GetAttribute(nm)) or "-" end
  print(string.format("  build %s：imported=%s importedFor=%s；Mods=%s TreeKey=%s Camo=%s TacNo=%s Emb=%s；车 EntId=%s P.vehicle.id=%s 时刻 %.2f", d.id, tostring(M and M.imported),
    tostring(VM.importedFor(d) ~= nil), a("Mods"), a("TreeKey"), a("Camo"), a("TacNo"), a("Emb"), a("EntId"), tostring(P.vehicle and P.vehicle.id), os.clock()))
  print("    " .. debug.traceback("", 2):gsub("\n", " / "):gsub("[^ ]*/src/StarterPlayer/StarterPlayerScripts/Client/", ""):sub(1, 400))
  return M
end
local ents = R.workspace:FindFirstChild("Ents")
if ents then ents.ChildAdded:Connect(function(c) print(string.format("  Ents 加了 %s（EntId %s）时刻 %.2f", c.Name, tostring(c:GetAttribute("EntId")), os.clock())) end)
  ents.ChildRemoved:Connect(function(c) print(string.format("  Ents 删了 %s（EntId %s）时刻 %.2f", c.Name, tostring(c:GetAttribute("EntId")), os.clock())) end) end
R.run(6)
print(string.format("准备阶段 6 秒里 VehModels.build 调了 %d 次", n))
for k, v in pairs(seen) do print(string.format("  %3d 次  %s", v, k)) end

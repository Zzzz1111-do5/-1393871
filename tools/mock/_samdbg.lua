local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3 = T.R, T.V3
local G = T.boot()
G.fortsHold = true G.navyNoAI = true G.aiVehOff = true G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 8161, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 30)
local P = G.P[me] P.team = "def"
local AD = R.require(R.services.ReplicatedStorage:FindFirstChild("AirDefs"))
local Map = G.Map
local o0 = V3(Map.CAMP.x, math.max(Map.height(Map.CAMP.x, Map.CAMP.z), 0) + 6, Map.CAMP.z)
local fwd = V3(0, 0, -1)
local noRamp = TEST_ARGS and TEST_ARGS:match("ramp=0")
if noRamp then AD.W.s57e6.ramp = nil end
local m3p = o0 + fwd * 7000 + V3(0, 1500, 0)
local m3 = G.launch({ kind = "missile", pos = m3p, vel = (o0 - m3p).Unit * 250, w = AD.W.agm65, src = { team = "atk", name = "AI" }, ignore = {}, life = 30 })
R.run(0.1)
local px = G.shotProxy("s" .. m3.id, "def")
local k2 = G.munKills or 0
local lp = o0 + V3(0, 30, 0)
local s = G.launch({ kind = "missile", pos = lp, vel = (m3.pos - lp).Unit * 300, w = AD.W.s57e6, src = { team = "def", P = P, name = "P1" }, ignore = {}, life = 20,
  step = G.airGuideMissile, age = 0, tgt = px, tgId = px.id })
local ex0 = G.explode
G.explode = function(pos, w, src, ...) if w == AD.W.s57e6 then print(string.format("  炸：离来袭弹 %.1f", (pos - m3.pos).Magnitude)) end return ex0(pos, w, src, ...) end
local t0 = R.clock()
local best = 1e9
while R.clock() - t0 < 12 do
  R.run(1/60)
  if s.pos and m3.pos then best = math.min(best, (s.pos - m3.pos).Magnitude) end
  if math.floor((R.clock() - t0) * 2) ~= math.floor((R.clock() - t0 - 1/60) * 2) then
    print(string.format("t=%.1f d=%.0f spd=%.0f tgt=%s gone=%s age=%.2f kills=%d", R.clock() - t0, (s.pos - m3.pos).Magnitude, s.vel.Magnitude, tostring(s.tgt ~= nil), tostring(s.gone), s.age or -1, (G.munKills or 0) - k2))
  end
  if s.gone or (G.munKills or 0) > k2 then break end
end
print(string.format("最近 %.1f  打掉 %s", best, tostring((G.munKills or 0) > k2)))

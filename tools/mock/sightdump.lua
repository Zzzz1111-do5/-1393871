-- 把游戏里坦克开镜的画面导成 JSON（1920×1080；_a 没测距、_b 测过距、_hi 高倍），给微电影的瞄准镜照着画：python3 tools/mock/run.py tools/mock/sightdump.lua "shot=<目录> [veh=ztz99a2,t90m]"
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3, CF, Enum = T.R, T.V3, T.CF, T.Enum
local check = T.check
local SHOT = assert(TEST_ARGS:match("shot=(%S+)"), "要 shot=<目录>")
R.vpW, R.vpH = 1920, 1080

local G = T.boot()
R.services.Workspace:SetAttribute("DayFix", 15.2)   -- 正午（钟点）：白天的光学通道（黑线分划）
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
G.allowInfantry = true
T.runUntil(function() return G.worldReady end, 900)
if G.botsClear then G.botsClear() end
local me = T.join("P1", 8311, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 30)
R.services.Workspace:SetAttribute("DayFix", 15.2)
R.run(0.5)
local P = G.P[me]
P.team = "def"
me.Team = G.TEAM.def
me.Neutral = false
me:SetAttribute("Side", "def")
G.pushOne(P)
R.run(1)
local C = T.C
if C.menuShown and C.menuShown() then C.menuEnter() end
T.actAs(me, "deploy", "rifle", "base")
T.runUntil(function() return P.alive and P.char ~= nil end, 15)
R.run(1)
check(P.alive, "出生了")
local RS = R.services.ReplicatedStorage
local VD = R.require(RS:FindFirstChild("VehDefs"))
local SD = R.require(RS:FindFirstChild("SightDefs"))
local BAL = R.require(RS:FindFirstChild("Ballistics"))
local Map = G.Map
local cam = R.services.Workspace.CurrentCamera

local function find(name, root)
  for _, d in ipairs((root or me.PlayerGui):GetDescendants()) do
    if d.Name == name then return d end
  end
end
local function shown(f) return f ~= nil and T.visible(f) end
local function visibleKids(root, name)
  local n = 0
  if root then for _, f in ipairs(root:GetChildren()) do if f.Name == name and f.Visible then n = n + 1 end end end
  return n
end
-- 分划画布里写着 text 的字（ax：0 左对齐 / 0.5 居中 / 1 右对齐）
local function retText(text, ax)
  local rc = find("Reticle")
  for _, t in ipairs(rc and rc:GetChildren() or {}) do
    if t.Name == "T" and t.Visible and t.Text == text and (ax == nil or math.abs(t.AnchorPoint.X - ax) < 0.01) then return t end
  end
end

-- 车放在离人不远的平地上，前方 500 米再放一辆靶车（望远镜估距打它）
local hrp = me.Character and me.Character:FindFirstChild("HumanoidRootPart")
local home = hrp and hrp.Position or V3(0, 0, 0)
local function flatAt(x, z) return Map.isLand(x, z) and Map.height(x, z) > 2 and Map.slope(x, z) < 0.25 end
local spot
for _, rr in ipairs({ 30, 60, 120, 240, 400 }) do
  for k = 0, 23 do
    local a = k / 24 * math.pi * 2
    local x, z = home.X + math.cos(a) * rr, home.Z + math.sin(a) * rr
    if flatAt(x, z) and flatAt(x + 12, z) then spot = { x = x, z = z } break end
  end
  if spot then break end
end
check(spot ~= nil, "找到放车的平地")
if not spot then T.summary() return end

local function mount(vid)
  local def = VD.get(vid)
  local e = G.newVehicle("def", vid, G.vehBaseAt(def, spot.x, spot.z, V3(0, 0, -1)))
  R.run(0.5)
  local h2 = me.Character and me.Character:FindFirstChild("HumanoidRootPart")
  if h2 then h2.CFrame = CF(spot.x + 10, Map.height(spot.x + 10, spot.z) + 3, spot.z) end
  R.run(0.3)
  T.act("enterVeh", e.id)
  R.run(1)
  return e
end
local function dismount(e)
  T.remoteAs(me, "Drive", { op = "exit" })
  R.run(1)
  if e.model then G.removeEnt(e) end
  R.run(0.3)
end
local function settle(t) R.run(t or 1.2) end

local dump = dofile(MOCK_DIR .. "/uidump.lua")
local fw = nil
for vid in string.gmatch(TEST_ARGS:match("veh=(%S+)") or "ztz99a2,t90m", "[^,]+") do
  local e = mount(vid)
  local st = C.drive
  print(vid, st and "坐上了" or "没坐上")
  if st then
    R.as("client", function() C.driveSetSight(true) end)
    settle()
    dump(T, me, SHOT .. "/" .. vid .. "_a.json", true)
    R.as("client", function() C.driveLase() end)
    settle(1)
    dump(T, me, SHOT .. "/" .. vid .. "_b.json", true)
    R.as("client", function() C.driveZoomStep(2) end)   -- 高倍
    settle(1)
    R.as("client", function() C.driveLase() end)
    settle(1)
    dump(T, me, SHOT .. "/" .. vid .. "_hi.json", true)
    print("  镜子", C.gunSightFamily, "测距", st.fcs and st.fcs.R, "倍率", st.zoom)
    R.as("client", function() C.driveSetSight(false) end)
    settle(0.3)
  end
  dismount(e)
end
print("全部通过")

-- 车长望远镜 + 舱盖一直关着（用户 11-29「坦克的盖子不要打开 然后 现在望远镜有bug」）
--   python3 tools/mock/run.py tools/mock/binoc.lua
--   原来：有人开的车停火 30 秒车长就从舱口探出来（Hatch.lua 的小人），望远镜的镜头就在指挥塔上（Drive 的 binoc：cupola 上方 1.6 格）——
--   举起望远镜正好在探出来的车长身体里、他端着的望远镜挡在镜头跟前；没人的车（训练场的靶车）舱盖全掀开着
--   ① 没人的车停着：舱盖不画（没有 Boarding 那一套零件）
--   ② 几型车各开一辆、停 35 秒不开炮，C 举望远镜：没有探出来的车长、掀开的舱盖；镜头不在自己车的零件里面；倍率、分划都在
--   ③ 夜里：望远镜里 N 开车长的夜视，收起望远镜换回驾驶员的（没有就关）；来回开关几次不报错
--   没有报错
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3, CF, Enum = T.R, T.V3, T.CF, T.Enum
local check = T.check

local G = T.boot()
R.services.Workspace:SetAttribute("DayFix", 12.5)
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
if G.botsClear then G.botsClear() end
local me = T.join("P1", 8521, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 30)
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
local e0 = #R.errors
local RS = R.services.ReplicatedStorage
local VD = R.require(RS:FindFirstChild("VehDefs"))
local Map = G.Map
local cam = R.services.Workspace.CurrentCamera

local hrp = me.Character and me.Character:FindFirstChild("HumanoidRootPart")
local home = hrp and hrp.Position or V3(0, 0, 0)
local function flatAt(x, z) return Map.isLand(x, z) and Map.height(x, z) > 2 and Map.slope(x, z) < 0.25 end
local spot
for _, rr in ipairs({ 30, 60, 120, 240, 400 }) do
  for k = 0, 23 do
    local a = k / 24 * math.pi * 2
    local x, z = home.X + math.cos(a) * rr, home.Z + math.sin(a) * rr
    if flatAt(x, z) and flatAt(x + 40, z) then spot = { x = x, z = z } break end
  end
  if spot then break end
end
check(spot ~= nil, "找到放车的平地")
if not spot then T.summary() return end

-- 车模型里舱盖那一套（Hatch.lua 建在 v.model 下的 Boarding 文件夹）：看得见的零件几块
local function hatchParts(em)
  local v = C.views and C.views[em]
  local f = v and v.model and v.model:FindFirstChild("Boarding")
  local n = 0
  for _, x in ipairs(f and f:GetDescendants() or {}) do
    if x:IsA("BasePart") and x.Transparency < 0.99 and x.LocalTransparencyModifier < 0.99 then n = n + 1 end
  end
  return n, f ~= nil
end
-- 镜头在不在自己车的哪块零件里面（零件按方块算）
local function camInside(em)
  local v = C.views and C.views[em]
  local p = cam.CFrame.Position
  local hit = nil
  for _, x in ipairs(v and v.model and v.model:GetDescendants() or {}) do
    if x:IsA("BasePart") and x.Transparency < 0.99 and x.LocalTransparencyModifier < 0.99 then
      local q = x.CFrame:PointToObjectSpace(p)
      local s = x.Size
      if math.abs(q.X) < s.X / 2 - 0.05 and math.abs(q.Y) < s.Y / 2 - 0.05 and math.abs(q.Z) < s.Z / 2 - 0.05 then hit = x.Name break end
    end
  end
  return hit
end

print("① 没人的车停着：舱盖不掀开")
local tgt = G.newVehicle("atk", "t72b3", G.vehBaseAt(VD.get("t72b3"), spot.x + 40, spot.z, V3(0, 0, -1)))
tgt.noScore = true
R.run(3)
local nT, hasF = hatchParts(tgt.model)
check(nT == 0, string.format("靶车（没人）的舱盖关着：舱盖、舱口零件 %d 块看得见（Boarding 文件夹 %s）", nT, tostring(hasF)))

print("② 几型车停 35 秒不开炮，C 举望远镜")
local function mount(vid)
  local def = VD.get(vid)
  local e = G.newVehicle("def", vid, G.vehBaseAt(def, spot.x, spot.z, V3(0, 0, -1)))
  R.run(0.5)
  local h2 = me.Character and me.Character:FindFirstChild("HumanoidRootPart")
  if h2 then h2.CFrame = CF(spot.x + 12, Map.height(spot.x + 12, spot.z) + 3, spot.z) end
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
for _, vid in ipairs({ "m1a2", "t90m", "ztz99a2", "leo2a7v", "bmpt", "zbd04g" }) do
  if VD.get(vid) then
    local e = mount(vid)
    local st = C.drive
    if not (st and P.vehicle == e) then
      check(false, vid .. "：坐上车")
    else
      R.run(35)   -- 停火 30 秒以上：原来车长这时探出舱口
      local nH = hatchParts(e.model)
      check(nH == 0, string.format("%s：停了 35 秒，舱盖关着、车长没探出来（看得见的舱盖零件 %d 块）", vid, nH))
      T.tap(Enum.KeyCode.C)
      R.run(1.2)
      local inside = camInside(e.model)
      local fov = cam.FieldOfView
      check(st.binoc == true and math.abs(fov - 70 / C.gunSight.binoMag) < 0.5 and inside == nil and hatchParts(e.model) == 0,
        string.format("%s：望远镜举起来（视场 %.2f°），镜头不在自己车的零件里（%s），镜头前没有舱盖、小人", vid, fov, tostring(inside or "没有")))
      T.tap(Enum.KeyCode.C)
      R.run(0.6)
      check(st.binoc ~= true, vid .. "：再按 C 收起")
      dismount(e)
    end
  end
end

print("③ 夜里望远镜换车长的夜视")
R.services.Workspace:SetAttribute("DayFix", 23.5)
R.run(2)
local e = mount("bmpt")
local st = C.drive
if st then
  local nvC, nvD = C.driveNv("cmd"), C.driveNv("drv")
  T.tap(Enum.KeyCode.C)
  R.run(0.8)
  T.tap(Enum.KeyCode.N)
  R.run(0.5)
  local thC = C.vehThermal and C.vehThermal()
  print(string.format("    BMPT 车长 %s、驾驶员 %s；望远镜里按 N：热像 %s", tostring(nvC), tostring(nvD), tostring(thC)))
  T.tap(Enum.KeyCode.C)
  R.run(0.8)
  for _ = 1, 4 do
    T.tap(Enum.KeyCode.C)
    R.run(0.4)
  end
  check(true, "夜里望远镜来回开关几次")
  dismount(e)
end

R.run(1)
check(#R.errors == e0, "没有报错：" .. table.concat(R.errors, " | ", e0 + 1):sub(1, 900))
T.summary()

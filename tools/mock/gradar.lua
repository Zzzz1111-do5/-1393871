-- 地面防空车的雷达（模拟器）：python3 tools/mock/run.py tools/mock/gradar.lua
--   用户 11-28 夜「然后 部分地面载具开雷达要会暴露自身位置」「然后地面载具也要有雷达探测能力和雷达图标哈」：
--   ① 开猎豹试驾：雷达默认开着——小圆屏上方雷达图标「◉ 雷达 · 搜索」、天上的靶机雷达看得到（标框、小圆屏上的点）
--   ② Alt+R 关雷达：车模属性 RadarOn = false（服务器记下、全场看得到）；看不到雷达目标（不标框、小圆屏写「雷达关」）、图标变灰；再开回来又看得到
--   ③ 锁定：雷达开着、锁着一架敌机——服务器转告那架的飞行员（rwrLock）；雷达关着服务器不理
--   ④ 开飞机：敌方的猎豹开着雷达、罩着我——告警器上「▲GEP」（同敌机雷达的代号）；它关了雷达就没了；它锁上我（rwrLock）变成橙色虚线
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local V3 = T.V3
local check = T.check

T.wtMode = true
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local RS = R.services.ReplicatedStorage
local GR = R.require(RS:FindFirstChild("GroundRadars"))
check(GR.of("gepard1a1") ~= nil and GR.of("gepard1a1").range > 10000 and GR.of("m163").search == false, "雷达表：猎豹搜索 15 公里（" .. GR.of("gepard1a1").range .. " 格）、M163 只有测距雷达")
local me = T.join("P1", 9951, true)
T.runUntil(function() return G.round ~= nil and G.P[me] ~= nil end, 30)
local P = G.P[me]
local C = T.C
T.leaveMenu()
R.run(1)

print("① 开猎豹试驾：雷达开着，看得到天上的靶机")
T.act("testDrive", "de_gepard")
T.runUntil(function() return P.alive and P.vehicle ~= nil and P.vehicle.testDrive end, 90)
local e = P.vehicle
check(e ~= nil and e.def and e.def.id == "gepard1a1", "坐进猎豹（" .. tostring(e and e.def and e.def.id) .. "）")
if not e then T.summary() return end
-- 靶机飞起来、雷达扫到
T.runUntil(function() return C.aaFcsLast ~= nil and (C.aaFcsLast.det or 0) >= 1 end, 20, 0.1)
local L0 = C.aaFcsLast or {}
local function findText(pat, visibleOnly)
  for _, x in ipairs(me.PlayerGui:GetDescendants()) do
    if x:IsA("TextLabel") and x.Text:find(pat, 1, true) and (not visibleOnly or x.Visible) then return x end
  end
end
local icon = me.PlayerGui:FindFirstChild("AaRadarIcon", true)
print(string.format("   雷达开着：%s；小圆屏上的目标 %d；图标「%s」", tostring(L0.radarOn), L0.det or -1, icon and icon.Text or "?"))
check(L0.radarOn == true and (L0.det or 0) >= 1, "雷达默认开着、看得到靶机（" .. tostring(L0.det) .. " 架）")
check(icon and icon.Visible and icon.Text:find("搜索", 1, true) ~= nil, "雷达状态：搜索（" .. tostring(icon and icon.Text) .. "）")

print("② Alt+R 关雷达")
R.as("client", function() C.aaRadarSet(false) end)
R.run(0.6)
check(e.model:GetAttribute("RadarOn") == false, "服务器记下了：车模属性 RadarOn = false")
local L1 = C.aaFcsLast or {}
check(L1.radarOn == false and (L1.det or 0) == 0, "关了雷达看不到雷达目标（" .. tostring(L1.det) .. "）")
check(icon.Text:find("关", 1, true) ~= nil, "状态变成「关机」：" .. icon.Text)
local off = me.PlayerGui:FindFirstChild("AaRadarOff", true)
check(off and off.Visible, "小圆屏上写「雷达关」")
R.as("client", function() C.aaRadarSet(true) end)
T.runUntil(function() return C.aaFcsLast and (C.aaFcsLast.det or 0) >= 1 end, 10, 0.1)   -- 开机要自检、预热几秒（12-02）
check(e.model:GetAttribute("RadarOn") == true and (C.aaFcsLast.det or 0) >= 1, "开回来又看得到")

print("③ 锁定：服务器转告被锁的那架")
local drone
for _, x in pairs(G.entById or {}) do
  if x.alive and x.air and x.team ~= e.team then drone = x break end
end
check(drone ~= nil, "有一架敌方靶机")
if drone then
  local n0 = G.gRadarPings or 0
  G.ACT.gRadarLock(P, drone.id)
  check((G.gRadarPings or 0) == n0 + 1, "雷达开着：锁定报上来，服务器转告")
  R.run(0.5)
  e.model:SetAttribute("RadarOn", false)
  G.ACT.gRadarLock(P, drone.id)
  check((G.gRadarPings or 0) == n0 + 1, "雷达关着：服务器不理")
  e.model:SetAttribute("RadarOn", true)
end

print("④ 开飞机：告警器看得到敌方猎豹的雷达")
T.remoteAs(me, "Drive", { op = "exit", hangar = true })
T.runUntil(function() return P.vehicle == nil and not P.alive end, 15)
R.run(2.5)
T.act("testDrive", "cn_j6")
T.runUntil(function() return P.alive and P.vehicle ~= nil and P.vehicle.air and C.fly ~= nil end, 90)
local a = P.vehicle
check(a ~= nil and a.air, "坐进歼-6")
if not a then T.summary() return end
local foe = (P.team == "atk") and "def" or "atk"
local ap = a.root.Position
local gx, gz = ap.X + 1800, ap.Z - 600
local gy = G.Map.height(gx, gz)
local gep = G.spawnGroundVeh(foe, "gepard1a1", R.CFrame.lookAt(V3(gx, gy, gz), V3(ap.X, gy, ap.Z)), false, nil, nil)
check(gep ~= nil, "对面一辆猎豹（开着雷达）")
local tag
T.runUntil(function()
  tag = findText("▲GEP", true)
  return tag ~= nil
end, 8, 0.1)
print("   告警器：" .. tostring(tag and tag.Text))
check(tag ~= nil, "告警器上「▲GEP」（地面雷达）")
if gep then
  gep.model:SetAttribute("RadarOn", false)
  R.run(0.5)
  check(findText("▲GEP", true) == nil, "它关了雷达：告警器上没了")
  gep.model:SetAttribute("RadarOn", true)
  R.run(0.5)
  R.as("server", function() G.R.Drive:FireClient(me, { op = "rwrLock", by = gep.id, full = true }) end)
  R.run(0.3)
  local t2 = findText("▲GEP", true)
  local c = t2 and t2.TextColor3
  print(string.format("   被锁：%s 颜色 %s", tostring(t2 and t2.Text), c and string.format("%d,%d,%d", c.R * 255, c.G * 255, c.B * 255) or "?"))
  check(t2 ~= nil and c and c.G < 0.8 and c.R > 0.8, "它锁上我：变成橙色（虚线）")
end
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 800))
T.summary()

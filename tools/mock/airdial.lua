-- 飞机右上角的圆图：机头朝上、跟着机头转的半透明灰盘（模拟器）：python3 tools/mock/run.py tools/mock/airdial.lua
--   12-05 照战雷官方空战截图（维基「Airborne radars」那篇）：整张盘跟着机头转——机头方向永远在上；外圈 N / E / S / W 跟着转；
--   盘是半透明的灰底、没有地图底图。坦克的小地图（固定大图）不受影响
--   ① 朝东飞：G.miniHeadUp 开着、地图底图收起、盘是半透明灰底
--   ② 外圈的「N」转到左边（北在机头的左手边）、「E」在上
--   ③ 正前方（东边）的友军亮点在盘的上半、北边的友军亮点在盘的左半
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check

local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 9651, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 60)
local P = G.P[me]
P.team = "def"
me.Team = G.TEAM.def
me.Neutral = false
me:SetAttribute("Side", "def")
G.pushOne(P)
R.run(1)
local C = T.C
T.act("deploy", "rifle", G.Map.LANDONLY and "base" or "camp")   -- 先当步兵出生（老测试的路子），再坐进放好的飞机
R.run(3)
check(P.alive, "出生了")
T.runUntil(function() return G.round.phase == "battle" end, 200, 1 / 10)

local p = me.Character.HumanoidRootPart.Position
local x, z = p.X, p.Z
local alt = math.max(G.Map.ground(x, z), 0) + 700
-- 朝东（+X）：绕 Y 转 −90°
local cf = CF(x, alt, z) * R.CFrame.Angles(0, -math.pi / 2, 0)
local id = G.Config.Vehicles.def.jet[1]
local VD = R.require(R.services.ReplicatedStorage:FindFirstChild("VehDefs"))
local ft = G.Config.Vehicles.def.tank[1]
-- 两辆友军车：一辆在正前方（东 1500 格）、一辆在北边（−Z 1500 格）
local okE = pcall(function() G.newVehicle("def", ft, G.vehBaseAt(VD.get(ft), x + 1500, z, V3(0, 0, 1))) end)
local okN = pcall(function() G.newVehicle("def", ft, G.vehBaseAt(VD.get(ft), x, z - 1500, V3(0, 0, 1))) end)
local e = G.spawnAircraft("def", id, cf, nil, P)
me.Character:PivotTo(cf * CF(4, 0, 0))
T.act("enterVeh", e.id)
R.run(0.2)
local st = C.fly
check(st ~= nil and st.pilot, "坐进了 " .. tostring(id))
if not st then T.summary() return end
st.ground = false
st.spd = st.d.vMil * 0.8
st.vel = st.cf.LookVector * st.spd
st.vdir = st.cf.LookVector
st.thr, st.gearWant, st.gear = 85, 0, 0
R.run(1.2)
local nose = st.cf.LookVector
check(nose.X > 0.9, string.format("机头朝东（%.2f, %.2f）", nose.X, nose.Z))

print("① 机头朝上的灰盘")
local box = C.hudParts and C.hudParts.miniBox
check(C.miniHeadUp == true, "G.miniHeadUp 开着")
check(C.mapRoot ~= nil and C.mapRoot.Visible == false, "地图底图收起来了")
check(box ~= nil and box.BackgroundTransparency < 0.9 and box.BackgroundTransparency > 0.2, "盘是半透明的底（" .. tostring(box and box.BackgroundTransparency) .. "）")

print("② 外圈的字母跟着机头转")
local labs = {}
for _, d in ipairs(me.PlayerGui:GetDescendants()) do
  if d:IsA("TextLabel") and d:GetAttribute("Brg") ~= nil and T.visible(d) then labs[d.Text] = d end
end
local N, E = labs.N, labs.E
check(N ~= nil and E ~= nil, "外圈有 N、E")
if N and E then
  check(N.Position.X.Offset < -60 and math.abs(N.Position.Y.Offset) < 30, string.format("N 在左边（%.0f, %.0f）", N.Position.X.Offset, N.Position.Y.Offset))
  check(E.Position.Y.Offset < -60 and math.abs(E.Position.X.Offset) < 30, string.format("E 在上边（%.0f, %.0f）", E.Position.X.Offset, E.Position.Y.Offset))
end

print("③ 亮点按机头方向摆")
R.run(0.5)
local up, left, n = 0, 0, 0
if box then
  for _, d in ipairs(box:GetDescendants()) do
    if d:IsA("Frame") and d.ZIndex == 21 and d.Visible and d.Parent and d.Parent.Parent == box then
      local ox, oy = d.Position.X.Offset, d.Position.Y.Offset
      if math.abs(ox) > 3 or math.abs(oy) > 3 then
        n = n + 1
        if oy < -8 and math.abs(ox) < math.abs(oy) * 0.5 then up = up + 1 end
        if ox < -8 and math.abs(oy) < math.abs(ox) * 0.5 then left = left + 1 end
      end
    end
  end
end
check(okE and okN and n >= 2, "盘上有那两辆友军车的亮点（" .. n .. " 个）")
check(up >= 1, "正前方（东边）那辆在盘的上半（" .. up .. "）")
check(left >= 1, "北边那辆在盘的左半（" .. left .. "）")
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 600))
T.summary()

-- 车里 / 炮长镜 / 座舱里听外面发闷（模拟器，开服）：python3 tools/mock/run.py tools/mock/sndinside.lua
--   B 第八十一包（Fx.lua 的 Outside 声音组；用户「真实度更高」）：
--   ① SoundService.Master 下面有 Outside 组（音量 1、均衡器 0）；步行时不闷
--   ② 哪些进车外组：挂在世界上的音效、简单音效、别人的发动机循环、别人的机枪；不进：耳边的、耳鸣、自己车里开炮那套、自己的发动机、自己的机枪
--   ③ 坦克炮长镜：车外组发闷（高频 −18、中频 −6、音量 0.8）；关镜回来
--   ④ 飞机第三人称不闷；V 进座舱更闷（−24 / −8 / 0.65）；V 出来回来；P 开吊舱也闷
--   ⑤ 总音量（Settings 的 Master）照样管车外组：Outside 挂在 Master 下面
local T = dofile(MOCK_DIR .. "/common.lua")
T.fpAll = true   -- 歼-20 的座舱
pcall(function() io.stdout:setvbuf("line") end)
local R, V3, CF, Enum = T.R, T.V3, T.CF, T.Enum
local check = T.check

local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
if G.botsClear then G.botsClear() end
local me = T.join("P1", 8181, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 30)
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
R.run(1.5)
local RS = R.services.ReplicatedStorage
local SL = R.require(RS:FindFirstChild("SoundLib"))
local VD = R.require(RS:FindFirstChild("VehDefs"))
local SS = R.services.SoundService
local Map = G.Map
local function near(a, b, e) return math.abs(a - b) <= (e or 0.6) end

print("① 声音组")
local S = C.sndInsideState()
local OUT, EQ, MASTER = S.out, S.eq, S.master
check(OUT ~= nil and OUT.Name == "Outside" and MASTER ~= nil and OUT.Parent == MASTER and MASTER.Parent == SS, "SoundService.Master 下面有 Outside 组")
check(OUT ~= nil and near(OUT.Volume, 1, 0.01) and EQ ~= nil and EQ.Parent == OUT and near(EQ.HighGain, 0, 0.01) and near(EQ.MidGain, 0, 0.01),
  string.format("步行：不闷（音量 %.2f、高频 %.1f）", OUT and OUT.Volume or -1, EQ and EQ.HighGain or -99))

print("② 哪些声音进车外组")
local REAL = C.realSoundState()
for _, k in ipairs({ "jetEngine", "bmg50" }) do
  if SL[k] then
    local l = {}
    for _, id in ipairs(SL[k].ids) do l[#l + 1] = "rbxassetid://" .. id end
    REAL[k] = l
  end
end
local hold = R.Instance.new("Part")
hold.Anchored, hold.Transparency = true, 1
hold.Parent = R.workspace
local L = { id = "rbxassetid://1", vol = 1, s = { 1, 1 } }
local s1 = C.makeSound(L, hold, {})
local s2 = C.makeSound(L, SS, {})
local s3 = C.makeSound(L, hold, { inside = true })
local s4 = C.makeSound(L, hold, { dry = true })
check(s1.SoundGroup == OUT, "挂在世界上的音效（爆炸、炮声……）：进")
check(s2.SoundGroup ~= OUT, "耳边的（界面、提示音）：不进")
check(s3.SoundGroup ~= OUT, "自己在车里开炮那套（inside）：不进")
check(s4.SoundGroup ~= OUT, "耳鸣（dry）：不进")
local l1 = C.realLoop("jetEngine", hold)
local l2 = C.realLoop("jetEngine", SS)
check(l1 ~= nil and l1.SoundGroup == OUT, "别人的发动机（挂在车 / 飞机上的循环）：进")
check(l2 ~= nil and l2.SoundGroup ~= OUT, "自己的发动机（挂在 SoundService）：不进")
local function gunVoices(p)
  for _, d in ipairs(R.workspace:GetDescendants()) do
    if d.Name == "GunSnd" and d:IsA("BasePart") and (d.Position - p).Magnitude < 0.5 then
      local out = {}
      for _, x in ipairs(d:GetChildren()) do if x:IsA("Sound") then out[#out + 1] = x end end
      return out
    end
  end
  return {}
end
local hrp = me.Character and me.Character:FindFirstChild("HumanoidRootPart")
local hp = hrp and hrp.Position or V3(Map.CAMP.x, 0, Map.CAMP.z)
local pMine, pOther = hp + V3(3, 2, 0), hp + V3(-40, 2, 0)
local cam = R.workspace.CurrentCamera
local camType0 = cam.CameraType
cam.CameraType = Enum.CameraType.Scriptable
cam.CFrame = CF(hp.X, hp.Y + 5, hp.Z + 12)   -- 机枪声的池子只放镜头附近的（GS_FAR）
C.gunSnd("me:test", "mg127", pMine, 0.1, nil, true)
C.gunSnd("v999", "mg127", pOther, 0.1, nil, false)
R.run(0.1)
local vm, vo = gunVoices(pMine), gunVoices(pOther)
local okM, okO = #vm > 0, #vo > 0
for _, x in ipairs(vm) do if x.SoundGroup == OUT then okM = false end end
for _, x in ipairs(vo) do if x.SoundGroup ~= OUT then okO = false end end
check(okM, string.format("自己的机枪：不进（%d 个声音）", #vm))
check(okO, string.format("别人的机枪：进（%d 个声音）", #vo))
for _, x in ipairs({ s1, s2, s3, s4, l1, l2 }) do if x then x:Destroy() end end
cam.CameraType = camType0

print("③ 坦克炮长镜：车外发闷")
local VEH = "m1a2"
local def = VD.get(VEH)
local bx, bz = hp.X + 16, hp.Z
for k = 0, 23 do
  local a = k / 24 * math.pi * 2
  local x, z = hp.X + math.cos(a) * 20, hp.Z + math.sin(a) * 20
  if Map.isLand(x, z) and Map.slope(x, z) < 0.2 then bx, bz = x, z break end
end
local tank = G.newVehicle("def", VEH, G.vehBaseAt(def, bx, bz, V3(0, 0, -1)))
if hrp then me.Character:PivotTo(CF(bx + def.W / 2 + 4, Map.height(bx, bz) + 3, bz)) end
R.run(0.5)
T.act("enterVeh", tank.id)
R.run(1)
check(C.drive ~= nil, "坐进 M1A2")
R.run(0.5)
check(near(EQ.HighGain, 0, 0.3) and near(OUT.Volume, 1, 0.02), string.format("第三人称：不闷（高频 %.1f）", EQ.HighGain))
if C.drive then
  R.as("client", function() C.driveToggleSight() end)
  R.run(0.8)
  check(C.drive.sight == true, "开了炮长镜")
  local st3 = C.sndInsideState()
  check(st3.mode == "veh" and near(EQ.HighGain, -18) and near(EQ.MidGain, -6) and near(OUT.Volume, 0.8, 0.02),
    string.format("炮长镜里：车外发闷（高频 %.1f、中频 %.1f、音量 %.2f）", EQ.HighGain, EQ.MidGain, OUT.Volume))
  R.as("client", function() C.driveToggleSight() end)
  R.run(0.8)
  check(not C.drive.sight and near(EQ.HighGain, 0, 0.3) and near(OUT.Volume, 1, 0.02), string.format("关镜：回来（高频 %.1f）", EQ.HighGain))
end
T.remoteAs(me, "Drive", { op = "exit" })
T.runUntil(function() return P.vehicle == nil end, 5)
R.run(1)

print("④ 飞机：座舱、吊舱")
local hrp2 = me.Character and me.Character:FindFirstChild("HumanoidRootPart")
local hp2 = hrp2 and hrp2.Position or hp
local p0 = V3(hp2.X, Map.height(hp2.X, hp2.Z) + 1500, hp2.Z)
local jet = G.spawnAircraft("def", "j20", CF(p0.X, p0.Y, p0.Z), nil, P)
for _ = 1, 3 do
  if C.fly then break end
  if P.char then P.char:PivotTo(CF(p0.X + 4, p0.Y, p0.Z)) end
  T.act("enterVeh", jet and jet.id)
  R.run(0.5)
end
check(C.fly ~= nil, "坐进歼-20")
if C.fly then
  C.fly.ground, C.fly.gear, C.fly.gearWant = false, 0, 0
  local holdJ = R.Heartbeat:Connect(function()
    if C.fly then
      C.fly.cf = R.CFrame.lookAt(p0, p0 + V3(0, 0, -1))
      C.fly.vdir, C.fly.spd, C.fly.vel = V3(0, 0, -1), 0, V3()
    end
  end)
  R.run(0.8)
  check(near(EQ.HighGain, 0, 0.3) and near(OUT.Volume, 1, 0.02), string.format("第三人称：不闷（高频 %.1f）", EQ.HighGain))
  T.tap(Enum.KeyCode.V)
  R.run(0.8)
  local I = C.interiorState()
  check(I.mode == "seat" and I.cur and I.cur.spec.air, "按 V：坐进座舱")
  local st4 = C.sndInsideState()
  check(st4.mode == "air" and near(EQ.HighGain, -24) and near(EQ.MidGain, -8) and near(OUT.Volume, 0.65, 0.02),
    string.format("座舱里：比坦克还闷（高频 %.1f、中频 %.1f、音量 %.2f）", EQ.HighGain, EQ.MidGain, OUT.Volume))
  T.tap(Enum.KeyCode.V)
  R.run(0.8)
  check(near(EQ.HighGain, 0, 0.3) and near(OUT.Volume, 1, 0.02), string.format("出座舱：回来（高频 %.1f）", EQ.HighGain))
  T.tap(Enum.KeyCode.P)
  R.run(0.8)
  check(C.fly and C.fly.eo == true and near(EQ.HighGain, -24) and near(OUT.Volume, 0.65, 0.02), string.format("开吊舱：也闷（高频 %.1f）", EQ.HighGain))
  T.tap(Enum.KeyCode.P)
  R.run(0.8)
  check(C.fly and not C.fly.eo and near(EQ.HighGain, 0, 0.3), "关吊舱：回来")
  holdJ:Disconnect()
end

print("⑤ 总音量照样管车外组")
check(OUT.Parent == MASTER, "Outside 挂在 Master 下面（组的音量相乘）")
local mv = MASTER.Volume
check(mv > 0.9, string.format("Master 音量 %.2f（Settings 按设置给的，不是声音组默认的 0.5）", mv))

T.summary()

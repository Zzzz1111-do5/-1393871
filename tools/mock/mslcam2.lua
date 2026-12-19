-- 导弹视角：开车打的（模拟器）：python3 tools/mock/run.py tools/mock/mslcam2.lua
--   12-11 B 第七十八包（用户「这游戏整体还需要打磨 画面等一系列的 以及导弹视角」）：原来只有自己开的飞机打的弹能按 L 跟（Fx.lua 的 mine 只比 G.fly.id）——
--   ① M-SHORAD 打地狱火：屏幕下方提示按 L 跟踪，按了镜头飞到弹后面
--   ② 地狱火贴着地飞：跟着的每一帧镜头都在地面以上（不钻地、不被坡挡住）
--   ③ 打中以后停在落点、往后上方退，再飞回车上的镜头
--   ④ 跟着的时候下了车：结束以后镜头类型还回人物镜头（原来一直是 Scriptable，人物镜头卡住不动）
local T = dofile(MOCK_DIR .. "/common.lua")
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
local RS = R.services.ReplicatedStorage
local me = T.join("P1", 8178, true)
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
local VD = R.require(RS:FindFirstChild("VehDefs"))
local Map = G.Map
local cam = R.workspace.CurrentCamera
T.runUntil(function() return G.round.phase == "battle" end, 60)

-- 找块平地、前方几百格一路看得见（同 mshorad.lua：地狱火贴着视线飞）
local hrp = me.Character and me.Character:FindFirstChild("HumanoidRootPart")
local hp = hrp and hrp.Position or V3(Map.CAMP.x, 0, Map.CAMP.z)
local function flatLine(x0, z0, x1, z1)
  local h0, h1 = Map.ground(x0, z0) + 9, Map.ground(x1, z1) + 3
  for k = 1, 39 do
    local f = k / 40
    local x, z = x0 + (x1 - x0) * f, z0 + (z1 - z0) * f
    if not Map.isLand(x, z) or Map.ground(x, z) > h0 + (h1 - h0) * f - 4 then return false end
  end
  return Map.isLand(x1, z1) and Map.slope(x1, z1) < 0.2
end
local bx, bz, tgt = nil, nil, nil
for k = 0, 47 do
  local a = k / 48 * math.pi * 2
  for _, r in ipairs({ 40, 80, 140 }) do
    local x, z = hp.X + math.cos(a) * r, hp.Z + math.sin(a) * r
    local ok = Map.isLand(x, z) and Map.slope(x, z) < 0.12
    if ok then
      for _, rg in ipairs({ 700, 550, 900 }) do
        for _, az in ipairs({ 0, 15, -15, 30, -30 }) do
          local aa = math.rad(az)
          local tx, tz = x + math.sin(aa) * rg, z - math.cos(aa) * rg
          if flatLine(x, z, tx, tz) then bx, bz, tgt = x, z, V3(tx, 0, tz) break end
        end
        if tgt then break end
      end
    end
    if tgt then break end
  end
  if tgt then break end
end
if not tgt then bx, bz, tgt = hp.X + 40, hp.Z, V3(hp.X + 40, 0, hp.Z - 600) end
local def = VD.get("mshorad")
local e = G.newVehicle("def", "mshorad", G.vehBaseAt(def, bx, bz, V3(0, 0, -1)))
if hrp then me.Character:PivotTo(CF(bx + def.W / 2 + 4, Map.height(bx, bz) + 3, bz)) end
R.run(0.5)
T.act("enterVeh", e.id)
R.run(0.5)
local st = C.drive
check(P.vehicle == e and st ~= nil, "坐上了 M-SHORAD")
if not st then T.summary() return end
local gT = Map.ground(tgt.X, tgt.Z)
local tank = G.newVehicle("atk", "ztz99a", G.vehBaseAt(VD.get("ztz99a"), tgt.X, tgt.Z, V3(1, 0, 0)))
local aimP = V3(tgt.X, gT + 3, tgt.Z)
local function lookAt(p)
  local d = (p - cam.CFrame.Position).Unit
  st.camYaw = math.atan2(-d.X, -d.Z)
  st.camPitch = math.max(-0.75, math.min(0.6, math.asin(d.Y)))
end
C.driveWeapon(3)   -- 地狱火
R.run(0.2)
for _ = 1, 10 do lookAt(aimP) R.run(0.2) end
local function myMsl()
  for id, f in pairs(C.flyingShots or {}) do if f.w == "hf114l" then return id, f end end
  return nil
end

print("① 开车打的地狱火：提示按 L，按了镜头飞到弹后面")
R.as("client", function() C.driveTryFire() end)
local id1, f1 = nil, nil
T.runUntil(function() id1, f1 = myMsl() return id1 ~= nil end, 2, 1 / 30)
check(f1 ~= nil, "客户端画着这枚地狱火")
local hint = false
for _, t in ipairs(T.texts()) do if t == C.T("mcam.followHint") then hint = true end end
check(hint and C.mslFollowAvail and C.mslFollowAvail(), "提示按 L 跟踪（原来只有开飞机打的才有）")
local camVeh = cam.CFrame.Position
T.tap(Enum.KeyCode.L)
R.run(1 / 60, 1 / 60)
local first = (cam.CFrame.Position - camVeh).Magnitude
local minClear, endT, hold, back = 1e9, nil, 0, nil
local holdD0, holdD1, endP = nil, nil, nil
local offD0, offD1, lastCam = nil, nil, nil   -- 镜头架子想退到哪（相对弹）：被挡住的话镜头停在挡住的地方前面
for i = 1, 60 * 6 do
  R.run(1 / 60, 1 / 60)
  local cp = cam.CFrame.Position
  local f = C.flyingShots[id1]
  if f then endP = f.p end
  if C.mslFollowing() then
    local gyc = C.camGroundAt and C.camGroundAt(cp.X, cp.Z, cp.Y) or Map.ground(cp.X, cp.Z)
    if i > 27 then minClear = math.min(minClear, cp.Y - gyc) end   -- 飞过去的那 0.45 秒（从车上的镜头起）不算
    if i == 30 and f then check((cp - f.p).Magnitude < 40, string.format("0.5 秒：镜头在弹后面（离弹 %.0f 格）", (cp - f.p).Magnitude)) end
    if not f then
      endT = endT or i
      hold = hold + 1
      local fol = C.mslCamFollowState()
      if fol and fol.off and fol.last then   -- 按镜头跟着的那一点量（弹最后那一帧客户端又往前走了一步，比测试这边看到的落点远一截）
        endP = fol.last
        holdD0 = holdD0 or (cp - fol.last).Magnitude
        holdD1 = (cp - fol.last).Magnitude
        offD0 = offD0 or fol.off.Magnitude
        offD1 = fol.off.Magnitude
        lastCam = cp
      end
    end
  elseif endT and not back then
    back = i
  end
  if back and i > back + 45 then break end
end
check(first < 30, string.format("按 L 的第一帧镜头只挪了 %.1f 格（不是一下跳过去）", first))
print("② 贴着地飞：镜头一直在地面以上")
check(minClear >= 2.3 and minClear < 1e8, string.format("跟着的时候离地最少 %.1f 格", minClear))
print("③ 打中以后停在落点、往后上方退，再飞回车上")
check(endT ~= nil and hold > 60 and hold < 120, string.format("弹没了以后在落点停了 %.2f 秒", hold / 60))
check(offD0 and offD1 and offD1 > offD0 * 1.3, string.format("停的时候镜头往后上方退（想退到的距离 %.0f → %.0f 格；实际离落点 %.0f → %.0f 格）",
  offD0 or -1, offD1 or -1, holdD0 or -1, holdD1 or -1))
if offD1 and holdD1 and holdD1 < offD1 * 0.8 and lastCam and endP then   -- 实际没退那么远：被什么挡住了（看是不是该挡的）
  local m = R.workspace:FindFirstChild("Map")
  local rp = R.RaycastParams.new()
  rp.FilterType = Enum.RaycastFilterType.Include
  rp.FilterDescendantsInstances = m and { R.workspace.Terrain, m } or { R.workspace.Terrain }
  local o = endP + V3(0, 1.5, 0)
  local want = o + (lastCam - o).Unit * offD1
  local hit = R.workspace:Raycast(o, want - o, rp)
  print(string.format("   （镜头被挡在 %.0f 格：%s）", holdD1, hit and (hit.Instance:GetFullName() .. string.format(" 离落点 %.1f 格", (hit.Position - o).Magnitude)) or "射线没碰到东西——是贴地垫高"))
end
local vcp = (st.em and st.em:FindFirstChild("Root") and st.em.Root.Position) or e.root.Position
check(back ~= nil and not C.mslFollowing() and (cam.CFrame.Position - vcp).Magnitude < 120, string.format("飞回车上的镜头（离车 %.0f 格）", (cam.CFrame.Position - vcp).Magnitude))

print("④ 跟着的时候下了车：结束以后人物镜头能动")
R.run(2.2)
for _ = 1, 4 do lookAt(aimP) R.run(0.2) end
R.as("client", function() C.driveTryFire() end)
local id2 = nil
T.runUntil(function()
  for id, f in pairs(C.flyingShots or {}) do if f.w == "hf114l" and id ~= id1 then id2 = id end end
  return id2 ~= nil
end, 2, 1 / 30)
check(id2 ~= nil, "第二枚打出去了")
T.tap(Enum.KeyCode.L)
R.run(0.3)
check(C.mslFollowing() == true, "跟着第二枚")
T.remoteAs(me, "Drive", { op = "exit" })
T.runUntil(function() return C.drive == nil end, 3, 1 / 30)
check(C.drive == nil, "下了车（还跟着弹）")
T.runUntil(function() return not C.mslFollowing() end, 8, 1 / 30)
R.run(1)
local hum = me.Character and me.Character:FindFirstChildOfClass("Humanoid")
check(cam.CameraType == Enum.CameraType.Custom and (hum == nil or cam.CameraSubject == hum),
  string.format("跟完以后镜头类型还回人物镜头（%s）", tostring(cam.CameraType)))

check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 600))
T.summary()

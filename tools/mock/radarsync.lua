-- 防空车：雷达屏的扫描线和车上转的天线是同一个（模拟器）：python3 tools/mock/run.py tools/mock/radarsync.lua
--   用户 12-02「雷达图的转速和游戏里aa车的雷达对不上 方向也对不上」——原来车上的天线固定每秒 3 弧度、逆时针（从上往下看）转，
--   屏上的扫描线按这部雷达一圈几秒（GroundRadars per）顺时针扫，两边各转各的
--   ① 坐上猎豹 1A2：开机预热的时候天线和屏上一起慢慢转起来
--   ② 开着：天线的波束方位 = 屏上扫描线的方位（差不到 3°），顺时针转，一圈 = 这部雷达的 per 秒
--   ③ 转炮塔：天线照样对着扫描线（屏是正北朝上，天线在炮塔上：炮塔转了，天线相对炮塔的角度跟着补）
--   ④ 按 0 关雷达：天线和扫描线一起减速停下、停在同一个方位
--   ⑤ 别人的车（不是自己坐的）：天线也按这部雷达的转速顺时针转，关了雷达就停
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
local me = T.join("P1", 8139, true)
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
local VD = R.require(RS:FindFirstChild("VehDefs"))
local GR = R.require(RS:FindFirstChild("GroundRadars"))
local Map = G.Map
local TAU = math.pi * 2
local function adiff(a, b) return (a - b + math.pi) % TAU - math.pi end

local VEH = "gepard1a2"
local def = VD.get(VEH)
local rd = GR.of(VEH)
local hrp = me.Character and me.Character:FindFirstChild("HumanoidRootPart")
local hp = hrp and hrp.Position or V3(Map.CAMP.x, 0, Map.CAMP.z)
local bx, bz = hp.X + 16, hp.Z
for k = 0, 23 do
  local a = k / 24 * math.pi * 2
  local x, z = hp.X + math.cos(a) * 20, hp.Z + math.sin(a) * 20
  if Map.isLand(x, z) and Map.slope(x, z) < 0.2 then bx, bz = x, z break end
end
local e = G.newVehicle("def", VEH, G.vehBaseAt(def, bx, bz, V3(0, 0, -1)))
if hrp then me.Character:PivotTo(CF(bx + def.W / 2 + 4, Map.height(bx, bz) + 3, bz)) end
R.run(0.5)
T.act("enterVeh", e.id)
R.run(0.05)
local st = C.drive
check(P.vehicle == e and st ~= nil, "坐上了猎豹 1A2（雷达一圈 " .. tostring(rd and rd.per) .. " 秒、预热 " .. tostring(rd and rd.boot) .. " 秒）")
if not st then T.summary() return end

-- 天线（按零件摆出来的样子）、屏上扫描线的方位
local function antenna() return C.radarPartBeam and C.radarPartBeam(e.id) end
local function sweep() local d = C.aaRadarDbg and C.aaRadarDbg() return d and d.sweepB end
check(antenna() ~= nil, "车上有一副会转的搜索雷达天线")

print("① 开机预热：天线和屏上一起慢慢转起来")
do
  local seen, slowEarly, maxGap = 0, true, 0
  local last = antenna()
  local t0 = R.clock()
  while R.clock() - t0 < (rd.boot or 3) + 1.5 do
    R.run(1 / 30)
    local a, s = antenna(), sweep()
    if a and s then
      seen = seen + 1
      maxGap = math.max(maxGap, math.abs(adiff(a, s)))
      local u = (R.clock() - t0) / (rd.boot or 3)
      if u < 0.5 and last and math.abs(adiff(a, last)) > 0.01 then slowEarly = false end
    end
    last = a
  end
  check(seen > 20, "屏上有扫描线（" .. seen .. " 帧）")
  check(slowEarly, "预热前一半天线不转（同屏上）")
  check(maxGap < math.rad(3), string.format("预热这段天线一直对着扫描线（最多差 %.1f°）", math.deg(maxGap)))
end

print("② 开着：天线 = 扫描线，顺时针，一圈 per 秒")
do
  T.runUntil(function() local pw = C.aaRadarPower and C.aaRadarPower() return pw == "on" end, 12, 0.1)
  R.run(0.5)
  local maxGap, cw, n = 0, 0, 0
  local a0 = antenna()
  local turned = 0
  local last = a0
  local t0 = R.clock()
  while R.clock() - t0 < 2.0 do
    R.run(1 / 30)
    local a, s = antenna(), sweep()
    if a and s then
      maxGap = math.max(maxGap, math.abs(adiff(a, s)))
      local d = adiff(a, last)
      turned = turned + d
      if d > 0 then cw = cw + 1 end
      n = n + 1
    end
    last = a
  end
  local rate = turned / 2.0
  local want = TAU / rd.per
  print(string.format("   2 秒转了 %.0f°（每秒 %.2f 弧度，雷达表 %.2f）、%d / %d 帧顺时针、天线和扫描线最多差 %.1f°", math.deg(turned), rate, want, cw, n, math.deg(maxGap)))
  check(maxGap < math.rad(3), "天线一直对着屏上的扫描线")
  check(n > 0 and cw == n, "顺时针转（从上往下看：方位一直在加）")
  check(math.abs(rate - want) < want * 0.05, "一圈的时间 = 这部雷达的 per 秒")
end

print("③ 转炮塔：天线照样对着扫描线")
do
  local g0 = C.drive and C.drive.ty or 0
  local maxGap = 0
  local t0 = R.clock()
  while R.clock() - t0 < 1.5 do
    if C.drive then C.drive.ty = (C.drive.ty or 0) + 2 end   -- 炮塔转起来（客户端的炮塔方位，度）
    R.run(1 / 30)
    local a, s = antenna(), sweep()
    if a and s then maxGap = math.max(maxGap, math.abs(adiff(a, s))) end
  end
  check(maxGap < math.rad(4), string.format("炮塔转着的时候天线也对着扫描线（最多差 %.1f°）", math.deg(maxGap)))
  if C.drive then C.drive.ty = g0 end
end

print("④ 关雷达：天线和扫描线一起停下")
do
  if C.aaRadarSet then C.aaRadarSet(false) end
  R.run(1.5)
  local a1, s1 = antenna(), sweep()
  R.run(1)
  local a2, s2 = antenna(), sweep()
  check(a1 and a2 and math.abs(adiff(a2, a1)) < 0.01, "天线停了")
  check(s1 and s2 and math.abs(adiff(s2, s1)) < 0.01, "扫描线停了")
  check(a2 and s2 and math.abs(adiff(a2, s2)) < math.rad(3), string.format("停在同一个方位（差 %.1f°）", math.deg(math.abs(adiff(a2 or 0, s2 or 0)))))
end

print("⑤ 别人的车：天线照这部雷达的转速顺时针转，关了就停")
do
  local p2 = V3(bx + 60, 0, bz + 40)
  local e2 = G.newVehicle("atk", "pantsir", G.vehBaseAt(VD.get("pantsir"), p2.X, p2.Z, V3(1, 0, 0)))
  R.run(1)
  local rd2 = GR.of("pantsir")
  local a0 = C.radarPartBeam and C.radarPartBeam(e2.id)
  check(a0 ~= nil, "铠甲-S1 上有会转的天线")
  if a0 then
    local turned, last, cw, n = 0, a0, 0, 0
    local t0 = R.clock()
    while R.clock() - t0 < 2 do
      R.run(1 / 30)
      local a = C.radarPartBeam(e2.id)
      local d = adiff(a, last)
      turned = turned + d
      if d > 0 then cw = cw + 1 end
      n = n + 1
      last = a
    end
    local rate = turned / 2
    check(cw == n and math.abs(rate - TAU / rd2.per) < TAU / rd2.per * 0.06, string.format("顺时针、每秒 %.2f 弧度（雷达表 %.2f）", rate, TAU / rd2.per))
    e2.model:SetAttribute("RadarOn", false)
    R.run(1.2)
    local b1 = C.radarPartBeam(e2.id)
    R.run(0.8)
    local b2 = C.radarPartBeam(e2.id)
    check(math.abs(adiff(b2, b1)) < 0.01, "关了雷达天线停下")
  end
end

print("⑥ 地空导弹的大圈、小圈")
do
  if C.aaRadarSet then C.aaRadarSet(true) end
  T.runUntil(function() local pw = C.aaRadarPower and C.aaRadarPower() return pw == "on" end, 12, 0.1)
  local gui = me.PlayerGui:FindFirstChild("AaFcs")
  local cone = gui and gui:FindFirstChild("AaMslCone")
  local head = gui and gui:FindFirstChild("AaMslHead")
  check(cone ~= nil and head ~= nil, "火控界面里有大圈、小圈")
  check(cone and not cone.Visible, "选着炮的时候不画")
  st.wi = 2   -- 毒刺
  R.run(0.3)
  local w = def.weapons[st.wi]
  check(w == "sfim92", "换成毒刺（" .. tostring(w) .. "）")
  local function strokeOf(f) return f and f:FindFirstChildOfClass("UIStroke") end
  local sc, sh = strokeOf(cone), strokeOf(head)
  check(cone and cone.Visible and head.Visible, "选着地空导弹：大圈、小圈都出来了")
  local d0 = cone and cone.Size.X.Offset or 0
  local vh = R.workspace.CurrentCamera.ViewportSize.Y
  check(d0 > 60 and d0 <= vh * 0.64 + 1, string.format("大圈 %.0f 像素（屏幕高 %.0f）", d0, vh))
  check(sc and sc.Color.R > 0.95 and sc.Color.G > 0.95 and sc.Color.B > 0.95, "没锁：白色")
  check(head and cone and math.abs(head.Position.X.Offset - cone.Position.X.Offset) < 1 and math.abs(head.Position.Y.Offset - cone.Position.Y.Offset) < 1, "小圈在大圈正中")
  -- 前面摆一架敌机，雷达扫到以后 Q 锁上
  local base = st.root * CF(0, -def.H / 2, 0)
  local fwd = V3(base.LookVector.X, 0, base.LookVector.Z).Unit
  local gy = Map.height(bx, bz)
  local fp = V3(bx, gy + 500, bz) + fwd * 2600
  local foe = G.newEnt({ kind = "air", team = "atk", cat = "air", hp = 900, size = V3(16, 6, 24), cf = R.CFrame.lookAt(fp, fp + fwd), air = true })
  foe.model:SetAttribute("Model", "j20")
  local cam = R.workspace.CurrentCamera
  local dd = (fp - cam.CFrame.Position).Unit
  st.camYaw = math.atan2(-dd.X, -dd.Z)
  st.camPitch = math.max(-0.75, math.min(0.6, math.asin(dd.Y)))
  R.run(2.5)
  T.tap(Enum.KeyCode.Q)
  R.run(0.6)
  local fs = C.aaFcsState and C.aaFcsState()
  check(fs and fs.lockId ~= nil, "Q 锁上了（" .. tostring(fs and fs.lockId) .. "）")
  sc, sh = strokeOf(cone), strokeOf(head)
  check(sc and sc.Color.R > 0.9 and sc.Color.G < 0.4, "锁上：大圈变红")
  check(sh and sh.Color.R > 0.9 and sh.Color.G < 0.4, "小圈也变红")
  local tp = cam:WorldToViewportPoint(foe.root.CFrame.Position)
  check(head and math.abs(head.Position.X.Offset - tp.X) < 40 and math.abs(head.Position.Y.Offset - tp.Y) < 40, "小圈滑到锁着的那一架上")
  st.wi = 1
  R.run(0.3)
  check(not cone.Visible and not head.Visible, "换回炮：大圈小圈收起来")
end
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 600))
T.summary()

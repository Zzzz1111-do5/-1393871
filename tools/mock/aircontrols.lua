-- 飞机 / 直升机的鼠标操纵（模拟器）：python3 tools/mock/run.py tools/mock/aircontrols.lua
--   用户 12-06「直升机和战机都改成圆环跟着准心 然后右键摁住屏幕推动视角 然后直升机机炮跟着准心」：
--   ① 固定翼默认战雷鼠标瞄准：鼠标转想去的方向，镜头跟着它看，飞机追过去；按住右键是自由视角（准星圈不动）
--   ② 直升机按住右键自由看：镜头转开，机头、准心（瞄准方向）停在按下那一刻；鼠标环画在停住的方向上；松开回去
--   ③ 直升机机炮跟着准心：鼠标把准心转到左下方，炮塔追过去，炮弹的落点落在准心打到的地方
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check
local G = T.boot()
G.fortsHold, G.navyNoAI, G.aiVehOff = true, true, true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 6615, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 60)
local P = G.P[me]
P.team = "def"
me.Team = G.TEAM.def
me.Neutral = false
me:SetAttribute("Side", "def")
G.pushOne(P)
R.run(1)
local C = T.C
G.allowInfantry = true
if C.menuShown and C.menuShown() then C.menuEnter() end
T.runUntil(function() return G.round.phase == "battle" end, 120)
T.actAs(me, "deploy", "rifle", "base")
R.run(2)
local M2 = R.Enum.UserInputType.MouseButton2
local function deg(a, b) return math.deg(math.acos(math.max(-1, math.min(1, a.Unit:Dot(b.Unit))))) end
local function camLook() return R.workspace.CurrentCamera.CFrame.LookVector end
local function moveMouse(dx, dy, frames)
  for _ = 1, frames do
    R.mouseDelta = R.Vector2.new(dx, dy)
    R.run(1 / 30, 1 / 30)
  end
end
local function board(kind, id, alt)
  if C.fly and P.vehicle then T.tap(R.Enum.KeyCode.Space) R.run(1) end
  if not P.alive then T.actAs(me, "deploy", "rifle", "base") R.run(2) end
  local gy = math.max(G.Map.ground(0, 0), 0)
  local p = V3(0, gy + alt, 0)
  local e = G.spawnAircraft("def", id or G.Config.Vehicles.def[kind][1], CF(p.X, p.Y, p.Z), nil, P)
  P.char:PivotTo(CF(p.X + 4, p.Y, p.Z))
  R.run(0.2)
  T.act("enterVeh", e.id)
  R.run(0.5)
  local st = C.fly
  if st then
    st.ground = false
    if kind == "jet" then
      st.spd = st.d.vMil * 0.8
      st.vel = st.cf.LookVector * st.spd
      st.vdir = st.cf.LookVector
      st.thr, st.gearWant, st.gear = 85, 0, 0
    end
  end
  return st, e
end

print("① 固定翼：默认战雷鼠标瞄准")
do
  check(C.flyMouseAim and C.flyMouseAim() == true, "默认是鼠标瞄准（不是纯键盘）")
  local st = board("jet", nil, 1400)
  check(st ~= nil and st.pilot, "坐进战斗机、在天上")
  if st then
    R.run(1)
    local a0 = C.flyAimRingDir()
    local c0 = camLook()
    local y0 = math.atan2(-st.cf.LookVector.X, -st.cf.LookVector.Z)
    moveMouse(-12, 0, 20)   -- 鼠标往左推
    local a1 = C.flyAimRingDir()
    check(deg(a0, a1) > 8, string.format("鼠标往左推：准星圈转开 %.0f°", deg(a0, a1)))
    R.run(1.2)
    local c1 = camLook()
    check(deg(c0, c1) > 8, string.format("镜头跟着准星圈看过去（转了 %.0f°）", deg(c0, c1)))
    local y1 = math.atan2(-st.cf.LookVector.X, -st.cf.LookVector.Z)
    local dy = math.deg(math.atan2(math.sin(y1 - y0), math.cos(y1 - y0)))
    check(dy > 5, string.format("飞机追着准星圈往左转（机头转了 %.0f°）", dy))
    -- 按住右键：自由视角，准星圈不动
    local aR = C.flyAimRingDir()
    T.mouse(true, 640, 360, M2)
    R.run(0.2)
    local cR = camLook()
    moveMouse(25, 0, 20)
    local aR2 = C.flyAimRingDir()
    check(st.fl ~= nil and deg(aR, aR2) < 3, string.format("按住右键拖：准星圈不跟着挪（差 %.1f°）", deg(aR, aR2)))
    check(deg(cR, camLook()) > 15, string.format("镜头转开了（%.0f°）", deg(cR, camLook())))
    T.mouse(false, 640, 360, M2)
    R.run(1)
    check(st.fl == nil, "松开右键：自由视角结束")
  end
end

print("② 直升机：按住右键自由看")
do
  local st = board("heli", nil, 160 * 2.8)
  check(st ~= nil and st.pilot, "坐进直升机、在天上")
  if st then
    R.run(1.5)
    local a0 = C.flyAimDir()
    local yawNose0 = st.yaw
    T.mouse(true, 640, 360, M2)
    R.run(0.1)
    moveMouse(30, 0, 25)   -- 往右拖
    local a1 = C.flyAimDir()
    local c1 = camLook()
    check(st.freeLook ~= nil, "按住右键：自由看开着")
    check(deg(a0, a1) < 1.5, string.format("准心（瞄准方向）停在按下那一刻（差 %.2f°）", deg(a0, a1)))
    check(deg(a0, c1) > 15, string.format("镜头转开了 %.0f°", deg(a0, c1)))
    local dN = math.abs(math.deg(math.atan2(math.sin(st.yaw - yawNose0), math.cos(st.yaw - yawNose0))))
    check(dN < 6, string.format("机头没跟着镜头转（%.1f°）", dN))
    local W = C.wtFlight
    local ring = W and W.heli and W.heli.aim
    local vs = R.workspace.CurrentCamera.ViewportSize
    if ring then
      local dx = math.abs(ring.Position.X.Offset + ring.Position.X.Scale * vs.X - vs.X / 2)
      check(not ring.Visible or dx > 40, string.format("鼠标环跟着停住的方向挪开（离画面中心 %.0f 像素）", dx))
    end
    T.mouse(false, 640, 360, M2)
    R.run(1)
    check(st.freeLook == nil and deg(C.flyAimDir(), a0) < 3, string.format("松开：回到原来的准心（差 %.1f°）", deg(C.flyAimDir(), a0)))
    local c2 = camLook()
    check(deg(c2, a0) < 6, string.format("镜头回到准心（差 %.1f°）", deg(c2, a0)))
  end
end

print("③ 直升机：机炮跟着准心")
do
  local st = C.fly
  if st and st.d.kind == "heli" then
    -- 准心往左下压：左 25°、下 12°（炮塔够得着）
    moveMouse(-14, 7, 20)
    R.run(2)
    local fc = st.gunFc
    local aim = st.aimPt
    check(fc ~= nil and fc.imp ~= nil and aim ~= nil, "火控算出了炮弹落点")
    if fc and fc.imp and aim and st.aimHit then
      local o = st.cf.Position
      local rng = (aim - o).Magnitude
      local miss = (fc.imp - aim).Magnitude
      print(string.format("    准心打到 %.0f 米外；炮弹落点离准心 %.1f 米", rng / 2.8, miss / 2.8))
      check(miss < math.max(6 * 2.8, rng * 0.02), "炮弹落在准心打到的地方（差 2% 以内）")
      check(fc.ready == true, "炮口对上了（不是还在转）")
    end
    -- 机头也跟着准心转（方位），炮塔相对机身的方位可能就是 0：比的是炮口的世界朝向对着准心那一点（近处弹道几乎是直线）
    if st.gunDirW and aim then
      local gp = st.cf:PointToWorldSpace(st.d.gunPos or V3())
      local off = deg(st.gunDirW, aim - gp)
      check(off < 3, string.format("炮口对着准心打到的那一点（差 %.1f°）", off))
    end
  end
end
T.summary()

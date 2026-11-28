-- 飞机不回正（模拟器）：python3 tools/mock/run.py tools/mock/nolevel.lua
--   用户 11-28 夜「把飞机回正取消掉」（之前「飞机不管转弯还有滚筒 为什么都会回正呢」）：
--   ① 纯键盘（默认）、电传的歼-11：按住 D 压到 45° 左右松手——停住以后 5 秒坡度不往回摆（变化 6° 以内）
--   ② 纯键盘、机械操纵的歼-8：同上（原来上反效应、螺旋稳定性让机翼自己慢慢摆平，8 秒回十几度；苏-25、A-10C 回二十多度）
--   ③ 战雷鼠标瞄准、歼-11：按住 D 压坡度（方向键直接操纵）松手——不被教官拽回原来准星圈那里：5 秒坡度不往回摆、
--      准星圈跟着航迹走（不停在按键之前的地方）
--   ④ 接着鼠标往右推 15°：教官接手，照鼠标推的方向飞过去（从现在的航迹出发，不是回到按键之前的方向）
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3, CF, Enum = T.R, T.V3, T.CF, T.Enum
local V2 = R.Vector2.new
local check = T.check

local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.allowInfantry = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 9871, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 60)
local P = G.P[me]
P.team = "atk"
me.Team = G.TEAM.atk
me.Neutral = false
me:SetAttribute("Side", "atk")
G.pushOne(P)
R.run(1)
local C = T.C
local CFr = R.CFrame
if C.menuShown and C.menuShown() then C.menuEnter() end
T.actAs(me, "deploy", "rifle", "base")
T.runUntil(function() return P.alive and P.char ~= nil end, 15)
R.run(1)
local gy = math.max(G.Map.ground(0, 0), 0)
local Y = math.min(gy + 2600, (G.Map.CEIL or 2600) - 900)   -- 离升限远一点（贴着升限时高度、爬升率被封住）
local DT = 1 / 60
local function ang(a, b) return math.deg(math.acos(math.max(-1, math.min(1, a.Unit:Dot(b.Unit))))) end

local cur = nil
local function board(id)
  if cur and cur.model and cur.model.Parent then
    T.remoteAs(me, "Drive", { op = "exit" })
    R.run(0.5)
    G.removeEnt(cur)
    R.run(0.3)
  end
  local jet = G.spawnAircraft("atk", id, CF(0, Y, 0), nil, P)
  P.char:PivotTo(CF(6, Y, 0))
  T.act("enterVeh", jet.id)
  R.run(0.3)
  cur = jet
  return C.fly, jet
end
local function level(st, jet, v)
  local p = V3(0, Y, 0)
  local look = V3(0, 0, -1)
  st.cf = CFr.lookAt(p, p + look)
  st.vdir, st.spd, st.vel = look, v, look * v
  st.thr, st.thrE = 100, 100
  st.ground, st.gearWant, st.gear = false, 0, 0
  st.kP, st.kR, st.kY = 0, 0, 0
  st.aimYaw, st.aimPitch = 0, 0
  G.moveEnt(jet, st.cf)
  jet.vel = st.vel
  jet.syncT, jet.syncSlack = os.clock(), 400
  R.run(1.5, DT)
end
local function bank(st)
  local r, u = st.cf.RightVector, st.cf.UpVector
  return math.deg(math.atan(-r.Y, u.Y))
end
-- 按住 D 压到 deg 度左右松手，等滚转停住（1 秒），量 5 秒里坡度变了多少
local function rollHold(st, deg)
  T.key(Enum.KeyCode.D, true)
  local t = 0
  while math.abs(bank(st)) < deg - 18 and t < 4 do R.run(DT, DT) t = t + DT end
  T.key(Enum.KeyCode.D, false)
  R.run(1.0, DT)
  local b1 = bank(st)
  R.run(5.0, DT)
  return b1, bank(st)
end

print("① 纯键盘、电传的歼-11：压坡度松手不回正")
local st, jet = board("j11")
check(st ~= nil and st.pilot, "坐进歼-11")
if not st then T.summary() return end
C.flyMouseAim(false)
level(st, jet, 300)
local b1, b2 = rollHold(st, 45)
print(string.format("   松手停住 %.0f° → 5 秒后 %.0f°", b1, b2))
check(math.abs(b1) > 25 and math.abs(b2 - b1) < 6, string.format("坡度保持住（%.0f° → %.0f°）", b1, b2))

print("② 纯键盘、机械操纵的歼-8：压坡度松手不回正")
st, jet = board("j8")
check(st ~= nil and st.pilot and st.fmD and st.fmD.fcs == "mech", "坐进歼-8（机械操纵：" .. tostring(st and st.fmD and st.fmD.fcs) .. "）")
if not st then T.summary() return end
C.flyMouseAim(false)
level(st, jet, 300)
b1, b2 = rollHold(st, 45)
print(string.format("   松手停住 %.0f° → 5 秒后 %.0f°", b1, b2))
check(math.abs(b1) > 25 and math.abs(b2 - b1) < 6, string.format("坡度保持住（%.0f° → %.0f°，原来上反效应自己摆平十几度）", b1, b2))

print("③ 战雷鼠标瞄准、歼-11：按 D 压坡度松手，不被拽回原来的准星圈")
st, jet = board("j11")
C.flyMouseAim(true)
level(st, jet, 300)
local aim0 = (CFr.Angles(0, st.aimYaw, 0) * CFr.Angles(st.aimPitch, 0, 0)).LookVector
b1, b2 = rollHold(st, 45)
local aimNow = (CFr.Angles(0, st.aimYaw, 0) * CFr.Angles(st.aimPitch, 0, 0)).LookVector
print(string.format("   松手停住 %.0f° → 5 秒后 %.0f°；准星圈离航迹 %.1f°、离按键之前 %.0f°", b1, b2, ang(aimNow, st.vdir), ang(aimNow, aim0)))
check(math.abs(b1) > 25 and math.abs(b2 - b1) < 6, string.format("坡度保持住（%.0f° → %.0f°；原来教官马上滚回去）", b1, b2))
check(st.mHold == true and ang(aimNow, st.vdir) < 3, string.format("准星圈跟着航迹（差 %.1f°）", ang(aimNow, st.vdir)))
check(ang(aimNow, aim0) > 15, string.format("不停在按键之前的方向（航向已经转开 %.0f°）", ang(aimNow, aim0)))

print("④ 鼠标往右推：教官接手，从现在的航迹出发照鼠标飞")
local v0 = st.vdir
for _ = 1, 15 do
  R.mouseDelta = V2(1 / 0.0042 * math.rad(1), 0)   -- 每帧 1°
  R.run(1 / 30)
end
R.mouseDelta = V2(0, 0)
check(st.mHold ~= true, "鼠标一动：教官接手")
local aimR = (CFr.Angles(0, st.aimYaw, 0) * CFr.Angles(st.aimPitch, 0, 0)).LookVector
local function yawOf(v) return math.deg(math.atan(-v.X, -v.Z)) end
local dy = yawOf(aimR) - yawOf(v0)
if dy > 180 then dy = dy - 360 elseif dy < -180 then dy = dy + 360 end
print(string.format("   准星圈在航迹右边 %.0f°", -dy))
check(-dy > 8 and -dy < 25, string.format("准星圈 = 松键时的航迹 + 鼠标推的（右 %.0f°）", -dy))
R.run(4, DT)
check(ang(st.vdir, aimR) < 8, string.format("飞过去了（航迹离准星圈 %.1f°）", ang(st.vdir, aimR)))
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 800))
T.summary()

-- 直升机操纵测试（模拟器）：python3 tools/mock/run.py tools/mock/heli.lua [v]
--   11-28 起照战雷的鼠标瞄准（用户「直升机……反正就弄成和战雷一样就行」）：W 升、S 降（松开自动定高）；鼠标准心定方向
--   （往下前倾往前飞、往上后仰减速）；A / D 侧飞；Q / E 转机头（转准心）。原来 E 升 Q 降、W / S 前推后拉
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3, CF, Enum = T.R, T.V3, T.CF, T.Enum
local check = T.check

local G = T.boot()
G.fortsHold = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 120)
local me = T.join("P1", 6001, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 30)
local P = G.P[me]
P.team = "atk"
me.Team = G.TEAM.atk
me.Neutral = false
me:SetAttribute("Side", "atk")
G.pushOne(P)
R.run(1)
local C = T.C
G.allowInfantry = true   -- 先当步兵出生，再走过去坐进测试放的直升机（11-25 起只开载具：同 wtcrisp.lua）
if C.menuShown and C.menuShown() then C.menuEnter() end
T.actAs(me, "deploy", "rifle", "base")
R.run(2)
check(P.alive and me.Character ~= nil, "出生了")
if not me.Character then T.summary() return end

print("① 在机场岛上放一架直升机、坐进去，等旋翼转起来")
local A2 = G.Map.AFIELD2
local x, z = A2.x + 300, A2.z - A2.wid / 2 - 200
local d = G.AD and G.AD.get and G.AD.get("ah64e")   -- 原来开直-10（11-27 删了：原模型是扒的），换成阿帕奇（攻方也能开对面的直升机）
local gy = G.airSurface(x, z)
local e = G.spawnAircraft("atk", "ah64e", CF(x, gy + 6, z), nil, P)
check(e ~= nil, "放了一架阿帕奇")
if not e then T.summary() return end
me.Character:PivotTo(CF(x + 20, gy + 3.5, z))
T.tap(Enum.KeyCode.Backspace)   -- 先关上出生时的「目标与据点」说明（开着的时候三步卡等它）
R.run(0.3)
T.act("enterVeh", e.id)
R.run(1)
local st = C.fly
check(P.vehicle == e and st ~= nil and st.d.kind == "heli", "坐进了直升机")
if not st then T.summary() return end
-- 新手指导（Coach.lua）：最下面一排只给几个键；旋翼没转起来时只有一句「等转速到 100%」；第一次开直升机弹三步卡
local function keyShown(k)
  for _, dd in ipairs(me.PlayerGui:GetDescendants()) do
    if dd.ClassName == "TextLabel" and dd.Name == "Key" and dd.Text == k and T.visible(dd) then return true end
  end
  return false
end
R.run(0.2)
check(#T.texts("^" .. (C.T("coach.spool"):gsub("%p", "%%%0")) .. "$") > 0, "旋翼还没转起来：提示等转速到 100%")
check(C.coachCard and C.coachCard() == "heli" and #T.texts((C.T("coach.card.heli.2"):gsub("%p", "%%%0"))) > 0, "第一次开直升机：左边弹出三步卡（第二步写着 W 升、S 降）")
T.runUntil(function() return st.rpm and st.rpm >= 95 end, 15)
check(st.rpm >= 95, string.format("旋翼转起来了（%.0f%%）", st.rpm))
do   -- 停在地上不能原地转（用户 11-29「在地面不应可以转身」）：鼠标往旁边转，机头不跟；按 Q / E 也不动
  local gy0, gp0 = st.yaw, st.cf.Position
  local cy0 = st.camYaw
  st.camYaw = (st.camYaw or st.yaw) - 1.0
  T.key(Enum.KeyCode.Q, true)
  R.run(2)
  T.key(Enum.KeyCode.Q, false)
  local dgy = (st.yaw - gy0 + math.pi) % (2 * math.pi) - math.pi
  check(st.ground and math.abs(dgy) < 0.01 and (st.cf.Position - gp0).Magnitude < 0.5,
    string.format("停在地上：鼠标转了、按着 Q，机头不转（%.2f°）、也不挪（%.2f 格）", math.deg(dgy), (st.cf.Position - gp0).Magnitude))
  st.camYaw = cy0
end
R.run(0.2)
check(keyShown("W/S") and keyShown("A/D") and keyShown("Q/E") and not keyShown("E/Q") and #T.texts("^" .. C.T("coach.updown") .. "$") > 0,
  "能飞了：最下面一排换成 鼠标 机头朝向、W/S 升降、A/D 滚转、Q/E 转机头……（同战雷）")
T.tap(Enum.KeyCode.Return)
R.run(0.2)
check(C.coachCard() == nil and me:GetAttribute("Seen") and me:GetAttribute("Seen"):find("heli", 1, true), "回车关上三步卡；服务器记下看过了（" .. tostring(me:GetAttribute("Seen")) .. "）")

print("② W 升、S 降（同战雷：W / S 是总距）")
local y0 = st.cf.Position.Y
T.key(Enum.KeyCode.W, true)
R.run(4)
T.key(Enum.KeyCode.W, false)
local y1 = st.cf.Position.Y
check(y1 > y0 + 25 and not st.ground, string.format("按住 W 往上升（%.0f → %.0f 格）", y0, y1))
R.run(2)
local y2 = st.cf.Position.Y
T.key(Enum.KeyCode.S, true)
R.run(2)
T.key(Enum.KeyCode.S, false)
local y3 = st.cf.Position.Y
check(y3 < y2 - 5, string.format("按住 S 往下降（%.0f → %.0f 格）", y2, y3))
T.key(Enum.KeyCode.W, true)
R.run(4)
T.key(Enum.KeyCode.W, false)
R.run(2)
local y4 = st.cf.Position.Y
R.run(3)
check(math.abs(st.cf.Position.Y - y4) < 6, string.format("松开 W / S：自动定高（3 秒高度差 %.1f 格）", st.cf.Position.Y - y4))

print("③ 准心往下桨盘前倾往前冲；准心放平桨盘回平、人还往前飘（有惯性）；准心往上往后带杆刹车")
local function fwdSpeed()
  local f = V3(-math.sin(st.yaw), 0, -math.cos(st.yaw))
  return st.hv:Dot(f)
end
local function sideSpeed()
  local r = V3(math.cos(st.yaw), 0, -math.sin(st.yaw))
  return st.hv:Dot(r)
end
local AIM0 = -0.15   -- 坐进来时镜头的俯仰：这时桨盘是平的
local v0 = fwdSpeed()
st.camPitch = AIM0 - 0.35   -- 准心往下 20°
R.run(4)
local v1 = fwdSpeed()
check(st.tiltP < -0.15, string.format("准心往下：桨盘往前倾了（%.0f°）", math.deg(st.tiltP)))
check(v1 > v0 + 25, string.format("往前冲（前进速度 %.0f → %.0f 格 / 秒）", v0, v1))
st.camPitch = AIM0
R.run(1.5)
local vc = fwdSpeed()
check(math.abs(st.tiltP) < 0.12 and vc > v1 * 0.6, string.format("准心放平：桨盘回平（%.0f°），速度还留着（%.0f → %.0f），不会一下停住", math.deg(st.tiltP), v1, vc))
st.camPitch = AIM0 + 0.3
R.run(3)
st.camPitch = AIM0
local v2 = fwdSpeed()
check(v2 < vc - 10, string.format("准心往上：往后带杆刹车（%.0f → %.0f）", vc, v2))
R.run(1.5)   -- 桨盘回平（二阶弹簧，一秒多到位）
local tw0 = st.tiltP
T.key(Enum.KeyCode.W, true)
R.run(0.5)
T.key(Enum.KeyCode.W, false)
check(math.abs(st.tiltP) < 0.12 and math.abs(st.tiltP - tw0) < 0.05,
  string.format("按 W 不再前推杆（W 是升降）：桨盘 %.1f° → %.1f°", math.deg(tw0), math.deg(st.tiltP)))
R.run(6)
-- Q / E 转机头（用户 11-30「eq 改成机头朝右朝左倾斜」「qe 不要有回正」）：机头在准心的方位上往右偏，最多 90°；松开停在那儿
local function angq(a, b) return (b - a + math.pi) % (2 * math.pi) - math.pi end
local cq0 = st.camYaw
T.key(Enum.KeyCode.E, true)
R.run(0.4)
local qEarly = angq(cq0, st.yaw)
R.run(6)   -- 12-02 晚起 Q / E 只按尾桨转速的三成偏（用户「qe机头转向过于灵敏」）：偏满 90° 要五秒多
local qOff = angq(cq0, st.yaw)
check(qEarly < -0.005 and qEarly > -0.2, string.format("按住 E：机头慢慢往右转（尾桨有惯性：0.4 秒偏了 %.0f°）", -math.deg(qEarly)))
check(qOff < -1.4 and qOff > -1.62, string.format("按住 E：机头往右偏到 90° 为止（%.0f°）", -math.deg(qOff)))
check(math.abs(angq(cq0, st.camYaw)) < 0.01, "准心不跟着转（还在原来的方向）")
T.key(Enum.KeyCode.E, false)
R.run(4)
local qStay = angq(st.camYaw, st.yaw)
check(qStay < -1.4, string.format("松开 E：机头停在那儿、不回正（用户 11-30「qe 不要有回正」：还偏着 %.0f°）", -math.deg(qStay)))
T.key(Enum.KeyCode.Q, true)   -- 按 Q 转回来（后面几段按机头对着准心测）：转回准心就松手——不回正，按久了会一直转到另一边的 90°
local tq = 0
while tq < 7 and (st.yawOff or 0) < -0.03 do
  R.run(0.05)
  tq = tq + 0.05
end
T.key(Enum.KeyCode.Q, false)
R.run(3)
check(math.abs(angq(st.camYaw, st.yaw)) < 0.1, string.format("按 Q 转回准心（还差 %.1f°）", math.deg(angq(st.camYaw, st.yaw))))

print("④ 准心决定机头朝向：鼠标转准心，机头跟过去（尾桨有惯性，不一下到位）；A / D 滚转；按住 C 自由看")
local function angd(a, b) return (b - a + math.pi) % (2 * math.pi) - math.pi end
local yaw0 = st.yaw
st.camYaw = yaw0 - 1.2   -- 鼠标往右转 69°
R.run(0.25)
local early = angd(yaw0, st.yaw)
-- 第七十三包起机头转多快是尾桨真推出来的（HeliPhys：尾桨拉力减去配平反扭矩那份才是用来转的，满挂的阿帕奇头 0.25 秒一两度）
check(early < -0.005 and early > -0.6, string.format("机头开始往右转，但不是一下子到位（0.25 秒转了 %.1f°）", -math.deg(early)))
R.run(3.25)
check(math.abs(angd(st.yaw, st.camYaw)) < 0.06, string.format("机头转到准心那边（还差 %.1f°）", math.deg(angd(st.yaw, st.camYaw))))
-- A / D 滚转（用户 11-30「ad 改成最多能滚 180 度」「直升机依旧要有惯性」）：按住慢慢滚起来、最多 180°；松手顺着再滚一点、停住以后慢慢回平
-- 先爬高（滚过 90° 拉力朝下会往下掉：低空滚到倒飞直接摔）
T.key(Enum.KeyCode.W, true)   -- 第七十三包：爬到离地九百格以上（真的功率：满挂的阿帕奇每秒爬五六米，原来 8 秒能爬两百多格；
--   倒飞时拉力朝下，滚过去、滚回来再把四十米每秒的下沉收住，一共要掉一百八十米上下——五百多格；后面⑤⑥还要往下冲）
T.runUntil(function() return st.cf.Position.Y - G.Map.height(st.cf.Position.X, st.cf.Position.Z) > 900 end, 120)
T.key(Enum.KeyCode.W, false)
R.run(1)
local yAD = st.cf.Position.Y
T.key(Enum.KeyCode.D, true)
R.run(0.25)
local r025 = st.tiltR
R.run(1.0)
local r125 = st.tiltR
check(r025 > 0.005 and r025 < 0.35 and r125 > 0.9, string.format("按住 D：慢慢滚起来（0.25 秒 %.0f°、1.25 秒 %.0f°）", math.deg(r025), math.deg(r125)))
R.run(1.5)
-- （第七十三包起 tiltR 是从姿态矩阵读的：过了 180° 读成 −179°，所以按绝对值看）
check(math.abs(st.tiltR) > 2.8 and math.abs(st.tiltR) < math.pi + 0.15, string.format("一直按着：滚到 180° 为止（%.0f°）", math.deg(st.tiltR)))
T.key(Enum.KeyCode.D, false)
R.run(0.3)
check(math.abs(st.tiltR) > 2.8, string.format("松手：没有一下回平（%.0f°）", math.deg(st.tiltR)))
R.run(1)
local vs = sideSpeed()
local trel = st.tiltR
-- 再按 A 滚回来，飞稳
T.key(Enum.KeyCode.A, true)
R.run(1.6)
T.key(Enum.KeyCode.A, false)
st.camPitch = -0.15
R.run(6)
check(not st.crashed and not st.ground, "滚了一圈回来没摔（先爬高了）")
check(math.abs(st.tiltR) < 0.35, string.format("松手以后慢慢回平（%.0f°）", math.deg(st.tiltR)))
check(st.cf.Position.Y < yAD, string.format("滚过 90° 拉力朝下：往下掉（%.0f → %.0f）", yAD, st.cf.Position.Y))
local yaw3, cy = st.yaw, st.camYaw
T.key(Enum.KeyCode.C, true)
R.run(0.1)
st.camYaw = cy + 1.4   -- 按着 C 往左看（原来按 Alt，用户 11-29「不要用到alt建」）
R.run(2)
check(math.abs(angd(yaw3, st.yaw)) < 0.05, string.format("按住 C 自由看：机头不跟着转（%.1f°）", math.deg(angd(yaw3, st.yaw))))
T.key(Enum.KeyCode.C, false)
R.run(0.2)
check(math.abs(angd(cy, st.camYaw)) < 0.01, "松开 C：准心回到原来的方向")

print("⑤ 快速前飞时转机头：桨盘自动往那边压坡度，航迹跟着机头弯过去")
st.camPitch = AIM0 - 0.35   -- 准心往下：往前飞
R.run(6)
local sp0 = st.hv.Magnitude
local yaw4 = st.yaw
st.camYaw = yaw4 - math.pi / 2   -- 准心往右 90°
local bankMax = 0
for _ = 1, 50 do
  R.run(0.1)
  bankMax = math.max(bankMax, st.tiltR)
end
local f4 = V3(-math.sin(st.yaw), 0, -math.cos(st.yaw))
local hu = (st.hv.Magnitude > 1) and st.hv.Unit or f4
local off = math.deg(math.acos(math.max(-1, math.min(1, hu:Dot(f4)))))
check(bankMax > 0.12, string.format("往右转时桨盘往右压坡度（最大 %.0f°，速度 %.0f 格 / 秒）", math.deg(bankMax), sp0))
check(off < 35, string.format("五秒后航迹跟着机头弯过去了（还差 %.0f°）", off))
st.camPitch = AIM0 + 0.3   -- 准心往上：刹车
R.run(3)
st.camPitch = AIM0
R.run(3)
local p = st.cf.Position
check(p.X == p.X and p.Y == p.Y and p.Z == p.Z, "位置正常（没有 NaN）")
print("⑥ 准心决定机头（用户 11-22）：准心往下 → 桨盘前倾往前飞；准心猛往上 → 往后仰，受力往后、往上；机炮比机身先对上准心")
R.run(4)
local base = -0.15
st.camPitch = base - 0.35   -- 准心往下 20°
local vA = fwdSpeed()
R.run(4)
local vB = fwdSpeed()
check(st.tiltP < -0.2 and vB > vA + 20, string.format("准心往下：机头、桨盘往前倾（%.0f°），往前飞（%.0f → %.0f 格 / 秒）", math.deg(st.tiltP), vA, vB))
st.camPitch = base + 0.45   -- 准心猛往上 26°
local vyMax, yS = -1e9, st.cf.Position.Y
for _ = 1, 20 do
  R.run(0.1)
  vyMax = math.max(vyMax, st.vy)
end
local vC = fwdSpeed()
check(st.tiltP > 0.15, string.format("准心猛往上：机头往后仰（%.0f°）", math.deg(st.tiltP)))
check(vC < vB - 10, string.format("受力往后：前进速度 %.0f → %.0f 格 / 秒", vB, vC))
check(vyMax > 3 and st.cf.Position.Y > yS, string.format("受力往上：升降速度最大 %.1f 格 / 秒，高度 %.0f → %.0f", vyMax, yS, st.cf.Position.Y))
-- 用户 11-30「准心往下移动机头压不下去，往上机头也上不去」：原来机头最多倾到型号的最大倾角（这架 26°），准心再往下 / 往上也不动
local maxT = math.rad(st.d.tilt)
st.camPitch = base   -- 先放平稳住（上一步抬头刹车还带着往上的速度）
R.run(3)
st.camPitch = base - 0.85   -- 准心往下压到 57°
local yD = st.cf.Position.Y
R.run(2.5)
check(st.tiltP < -(maxT + 0.25), string.format("准心往下压得多：机头跟着压下去 %.0f°（原来最多 %.0f°）", -math.deg(st.tiltP), math.deg(maxT)))
R.run(1.5)
check(st.cf.Position.Y < yD - 5 and st.vy < -3, string.format("压得猛就俯冲、掉高度（%.0f → %.0f，升降 %.1f 格 / 秒）", yD, st.cf.Position.Y, st.vy))
st.camPitch = base + 0.6   -- 准心往上抬到 26°
R.run(2.5)
check(st.tiltP > maxT + 0.1, string.format("准心往上抬得多：机头跟着抬起来 %.0f°（原来最多 %.0f°）", math.deg(st.tiltP), math.deg(maxT)))
st.camPitch = base
R.run(6)
local yawN = st.yaw
st.camYaw = yawN + 0.9   -- 准心往左 52°
R.run(0.25)
local noseLeft = math.abs(angd(st.yaw, st.camYaw))
local gunLeft = -(st.ty or 0)   -- 炮塔相对机头往左转了多少度
-- 12-03 起炮塔按自己的转速追（方位每秒 90°，「机枪随动」）：0.25 秒转二十度上下，再过半秒对上准心，机身这时还差得远
check(noseLeft > 0.45 and gunLeft > 16, string.format("准心一甩：机身才转了 %.0f°（还差 %.0f°），机头炮塔已经往左转了 %.0f°", math.deg(0.9) - math.deg(noseLeft), math.deg(noseLeft), gunLeft))
R.run(0.4)
do
  local noseL2 = math.abs(angd(st.yaw, st.camYaw))
  local gunL2 = -(st.ty or 0)
  check(noseL2 > 0.2 and math.abs(math.rad(gunL2) - noseL2) < 0.12, string.format("炮比机身先对上准心（炮还差 %.0f°，机身还差 %.0f°）", math.abs(math.deg(noseL2) - gunL2), math.deg(noseL2)))
end
R.run(3.6)
-- 开了一会儿（看过三步卡的 10 秒后）：最下面收成一个「F1 全部按键」；F1 打开全部按键（原来最下面那一整行说明的全文）
check(not keyShown("Q/E"), "开了一会儿：最下面的按键提示收起来（12-02 晚起飞着的时候不留「F1」那一格，按 F1 照样开）")
T.tap(Enum.KeyCode.F1)
R.run(0.2)
local panel = me.PlayerGui:FindFirstChild("CoachPanel", true)
local qd = C.T("air.helpHeli"):match("W ([^·]-)%s*·")   -- 「升 / S 降（松开自动定高）」：W 那一格的动作
check(panel and T.visible(panel) and keyShown("W") and keyShown("A/D") and keyShown("Q/E") and keyShown("F") and qd and #T.texts("^" .. qd:gsub("%p", "%%%0") .. "$") > 0,
  "F1：全部按键面板（W 升 / S 降、A/D 滚转、Q/E 转机头、F 导弹……）")
T.tap(Enum.KeyCode.F1)
R.run(0.2)
check(not T.visible(panel), "再按 F1 关上")

print("⑧ 悬停（用户 11-30「h 键改成悬停：悬停时摁 shift 往上、z 往下，ad 在保持高度的前提左右倾斜，ws 前后，设置里要能调这些」）")
-- 先爬到离地两百六十格以上（12-01 夜：第三版地图是三百米高的沙丘——前面几项飞下来离地只剩三四十格，悬停着往旁边平移、按 Z 降一点
--   就落到坡上了，落了地按 W 当然不往前飞，后面仪表那几项的速度也全是 0）
T.key(Enum.KeyCode.W, true)
T.runUntil(function() return st.cf.Position.Y - G.Map.height(st.cf.Position.X, st.cf.Position.Z) > 260 end, 40)
T.key(Enum.KeyCode.W, false)
st.camPitch = -0.15
R.run(3)
T.tap(Enum.KeyCode.H)
R.run(0.2)
check(st.hover == true, "短按 H：悬停开了")
R.run(4)
local yH = st.cf.Position.Y
T.key(Enum.KeyCode.LeftShift, true)
R.run(2)
T.key(Enum.KeyCode.LeftShift, false)
local yU = st.cf.Position.Y
check(yU > yH + 8, string.format("按住 Shift 往上（%.0f → %.0f）", yH, yU))
R.run(3)
local yS = st.cf.Position.Y
T.key(Enum.KeyCode.Z, true)
R.run(2)
T.key(Enum.KeyCode.Z, false)
check(st.cf.Position.Y < yS - 8, string.format("按住 Z 往下（%.0f → %.0f）", yS, st.cf.Position.Y))
R.run(9)   -- 松开 Z 以后等高度稳住再量（离地高、没有地效时回稳慢一点：等 4 秒时还在往回升，平移那 3 秒正好飘 6 格；单独量稳住以后平移一格不飘）
local yA = st.cf.Position.Y
local rH = V3(math.cos(st.yaw), 0, -math.sin(st.yaw))
T.key(Enum.KeyCode.D, true)
R.run(3)
local tiltH, sideV = st.tiltR, st.hv:Dot(rH)
T.key(Enum.KeyCode.D, false)
check(tiltH > 0.2 and tiltH < math.rad(st.d.tilt) + 0.1 and sideV > 8, string.format("悬停按 D：往右倾斜（%.0f°）、往右平移（%.0f 格 / 秒），不滚过头", math.deg(tiltH), sideV))
check(math.abs(st.cf.Position.Y - yA) < 6, string.format("倾斜着平移高度定住（%.0f → %.0f）", yA, st.cf.Position.Y))
R.run(4)
local fH = V3(-math.sin(st.yaw), 0, -math.cos(st.yaw))
local yW = st.cf.Position.Y
T.key(Enum.KeyCode.W, true)
R.run(3)
local fwdV = st.hv:Dot(fH)
T.key(Enum.KeyCode.W, false)
check(st.tiltP < -0.15 and fwdV > 10 and math.abs(st.cf.Position.Y - yW) < 8, string.format("悬停按 W：往前飞（%.0f 格 / 秒），高度定住（%.0f → %.0f）", fwdV, yW, st.cf.Position.Y))
R.run(4)
-- 设置里改键：悬停改成 J
C.setPref("hkHover", "J")
R.run(0.6)
T.tap(Enum.KeyCode.H)
R.run(0.2)
check(st.hover == true, "改键以后 H 不再管悬停")
T.tap(Enum.KeyCode.J)
R.run(0.2)
check(st.hover == false, "按改成的 J：悬停关了")
C.setPref("hkHover", "H")
R.run(0.6)
check(C.heliKeys and C.heliKeys.hover == Enum.KeyCode.H, "改回 H")

print("⑦ 直升机仪表（用户 11-30「直升机操作 ui 改成这样」，战雷直升机平显的截图）：参数表在画面中间偏左、全绿，转速 / 总距 / 速度打头；机头 W 标记、高度尺、升降速度")
R.run(0.3)
local WF = C.wtFlight
local hg = WF and WF.heli
local r1 = WF and WF.rows and WF.rows[1]
local r2 = WF and WF.rows and WF.rows[2]
local r3 = WF and WF.rows and WF.rows[3]
local function plain(k) return (string.gsub(C.T(k), "　", "")) end   -- 12-03：直升机的表标签不用全角空格撑齐（「转　速」→「转速」）
check(r1 and r1.lab.Text == plain("wt.hRotor") and r2 and r2.lab.Text == plain("wt.coll") and r3 and r3.lab.Text == plain("wt.tas"),
  "参数表头三行：转速、总距、速度（" .. tostring(r1 and r1.lab.Text) .. " / " .. tostring(r2 and r2.lab.Text) .. " / " .. tostring(r3 and r3.lab.Text) .. "）")
local list = r1 and r1.lab.Parent
local lp = list and list.Position
-- 12-03 照战雷 AH-64 的截图量：参数表在画面横向 15.6%、第一行在屏高 41% 上下，字大（按屏高放大）
check(lp and math.abs(lp.X.Scale - 0.156) < 0.01 and math.abs(lp.Y.Scale - 0.405) < 0.01, "参数表在画面横向 15.6%、屏高 40.5% 往下（战雷截图）")
check(r1 and r1.lab.TextSize >= 14, "直升机的参数表字大一号（" .. tostring(r1 and r1.lab.TextSize) .. "）")
local labs = {}
for _, r in ipairs(WF.rows) do if r.lab.Visible then labs[r.lab.Text] = r end end
local rof, ircm, gunR, chH = labs[plain("wt.rof")], labs[plain("wt.ircm")], labs[plain("wt.gunH")], labs[plain("wt.chaffH")]
check(ircm ~= nil and ircm.val.Text == C.T("wt.on"), "阿帕奇带红外干扰机：「红外对抗 开」")
-- 12-03 清理（用户「丑死了 而且乱」）：不变的「射速 高」、永远是 0 的「干扰弹」两行去掉；机炮一行写「机炮  弹数  型号」（过热 / 卡壳写在型号那一列）
check(rof == nil and chH == nil, "没有「射速 高」「干扰弹 0」这两行")
check(gunR ~= nil and tonumber(gunR.val.Text) ~= nil and gunR.ext.Text == C.T("aw.m230"), "机炮一行：弹数 + 型号（" .. tostring(gunR and gunR.val.Text) .. "  " .. tostring(gunR and gunR.ext.Text) .. "）")
check(r1 and r1.lab.TextColor3 == r1.val.TextColor3 and r1.val.TextColor3.G > r1.val.TextColor3.R, "参数表全是绿的")
local hasOil2 = false
for _, r in ipairs(WF.rows) do if r.lab.Visible and r.lab.Text == plain("wt.oil") .. " 2" then hasOil2 = true end end
check(hasOil2, "两台发动机：油温 1 / 引擎 1、油温 2 / 引擎 2")
check(hg and hg.tape.Visible and hg.altText.Visible and hg.altText.Text:find("%d") ~= nil, "右边高度尺、现在的高度：" .. tostring(hg and hg.altText.Text))
check(hg and hg.vsText.Visible and hg.vsText.Text:find("m/s", 1, true) ~= nil, "高度尺顶上写升降速度：" .. tostring(hg and hg.vsText.Text))
local wOn = 0
local vpw, vph = 1280, 720
do local cam0 = R.services.Workspace.CurrentCamera if cam0 then vpw, vph = cam0.ViewportSize.X, cam0.ViewportSize.Y end end
for _, f in ipairs(hg and hg.w or {}) do
  if f.Visible then wOn = wOn + 1 end
end
check(wOn == 6, "W 形小飞机符号（6 段线）：" .. wOn)
-- 12-01 用户「直升机准心那俩横杠不应该动 而是那个w形动」：两边的横杠钉在画面正中、是平的；W 跟着机身滚转转。
--   紧接着「w我记得只能转不能位移 用来知道直升机倾斜角度的 飞机飞的方向我记得是那个小箭头指引 越快越长」：W 只在原地转、不上下挪；
--   往哪飞看速度箭头（下面那段：越快越长）
local function hzFixed()
  local n, ok = 0, true
  for _, f in ipairs(hg and hg.hz or {}) do
    if f.Visible then
      n = n + 1
      -- 12-03 照战雷截图：横杠离中心 56～82 像素（× 屏高 / 1080，不小于 0.75），整组画在鼠标环下面屏高 6.5% 处
      local ks = math.max(0.75, math.min(1.5, vph / 1080))
      if math.abs(f.Position.Y.Offset - vph * 0.565) > 1.5 or math.abs(f.Rotation) > 0.5 or math.abs(math.abs(f.Position.X.Offset - vpw / 2) - 69 * ks) > 2 then ok = false end
    end
  end
  return n == 2 and ok, n
end
local function wPose()   -- W 最外面两段（左、右那两根短横）的中点和转角
  local a, b = hg.w[1], hg.w[6]
  return (a.Position.X.Offset + b.Position.X.Offset) / 2, (a.Position.Y.Offset + b.Position.Y.Offset) / 2, a.Rotation, b.Position.Y.Offset - a.Position.Y.Offset
end
do
  local okH, nH = hzFixed()
  check(okH, "两边各一根横杠，钉在鼠标环下面、是平的（" .. nH .. " 根）")
  local st = C.fly
  local p0, r0 = st.tiltP, st.tiltR
  -- 摆一个姿态（直升机的姿态是桨盘的俯仰 tiltP、滚转 tiltR：往右滚、机头抬为正），走一帧让平显照它画（一帧里弹簧只拉回千分之一弧度）
  -- 第七十三包起姿态是刚体（HeliPhys）的：直接摆机身的 CFrame（tiltP / tiltR 每帧从它读），角速度、桨盘挥舞清零，走一帧（一帧里只转零点几度）
  local function setAtt(rollDeg, pitchDeg)
    st.cf = CF(st.cf.Position) * R.CFrame.Angles(0, st.yaw, 0) * R.CFrame.Angles(math.rad(pitchDeg), 0, -math.rad(rollDeg))
    st.tiltP, st.tiltR, st.pR, st.rR = math.rad(pitchDeg), math.rad(rollDeg), 0, 0
    if st.hb then st.hb.w[1], st.hb.w[2], st.hb.w[3], st.hb.af, st.hb.ar = 0, 0, 0, 0, 0 end
    R.run(1 / 60)
  end
  setAtt(0, 0)
  local x0, y0 = wPose()
  setAtt(20, 0)
  local _, _, r1, dy1 = wPose()
  check(hzFixed(), "往右滚 20°：两根横杠照样不动、是平的")
  check(math.abs(r1 - 20) < 2.5 and dy1 > 10, string.format("往右滚 20°：W 跟着顺时针转 20°、右边往下（转了 %.1f°，右头比左头低 %.0f 像素）", r1, dy1))
  check(math.abs(x0 - vpw / 2) < 2 and math.abs(y0 - vph * 0.565) < 2, string.format("平着：W 在两根横杠中间（偏 %.0f, %.0f）", x0 - vpw / 2, y0 - vph * 0.565))
  setAtt(20, 0)
  local x1, y1 = wPose()
  check(math.abs(x1 - x0) < 2 and math.abs(y1 - y0) < 2, string.format("往右滚 20°：W 只转、中心不挪（挪了 %.1f, %.1f）", x1 - x0, y1 - y0))
  setAtt(0, 10)
  local x2, y2, r2 = wPose()
  check(math.abs(y2 - y0) < 2 and math.abs(x2 - x0) < 2 and math.abs(r2) < 2.5 and hzFixed(),
    string.format("机头抬 10°：W 不上下挪（挪了 %.1f 像素）、不转，横杠不动", y0 - y2))
  setAtt(0, -25)
  local _, y3 = wPose()
  check(math.abs(y3 - y0) < 2, string.format("机头压 25°：W 照样在正中（挪了 %.1f 像素）", y0 - y3))
  st.cf = CF(st.cf.Position) * R.CFrame.Angles(0, st.yaw, 0) * R.CFrame.Angles(p0, 0, -r0)
  st.tiltP, st.tiltR, st.pR, st.rR = p0, r0, 0, 0
  if st.hb then st.hb.w[1], st.hb.w[2], st.hb.w[3], st.hb.af, st.hb.ar = 0, 0, 0, 0, 0 end
  R.run(0.1)
end
local triOn = 0
for _, f in ipairs(hg and hg.tri or {}) do if f.Visible then triOn = triOn + 1 end end
check(triOn == 3, "高度尺右边升降速度的三角（3 段线）：" .. triOn)
-- 往前飞一下：中间伸出速度矢量的箭头，朝上
do
  local arrOn, up = 0, false
  T.tap(Enum.KeyCode.H)   -- 悬停开着：W 是往前（关着时 W 是总距）
  R.run(0.3)
  T.key(Enum.KeyCode.W, true)
  R.run(1.0)
  local a1 = hg and hg.arr[1]
  local len1, spd1 = (a1 and a1.Visible) and a1.Size.X.Offset or 0, C.fly and C.fly.hv and C.fly.hv.Magnitude or 0
  R.run(2.5)   -- 第七十三包：真的受力，桨盘前倾到位要零点几秒、加速没原来猛——多推一秒再量
  for _, f in ipairs(hg and hg.arr or {}) do if f.Visible then arrOn = arrOn + 1 end end
  if a1 and a1.Visible then up = a1.Position.Y.Offset < vph * 0.565 end
  local len2, spd2 = (a1 and a1.Visible) and a1.Size.X.Offset or 0, C.fly and C.fly.hv and C.fly.hv.Magnitude or 0
  T.key(Enum.KeyCode.W, false)
  T.tap(Enum.KeyCode.H)
  check(arrOn == 3 and up, "往前飞：中间伸出带箭头的速度矢量、朝上（" .. arrOn .. " 段）")
  -- 用户 12-01「飞机飞的方向我记得是那个小箭头指引 越快越长」
  check(spd2 > spd1 + 3 and len2 > len1 + 2, string.format("越快越长：%.0f 格 / 秒时 %.0f 像素，%.0f 格 / 秒时 %.0f 像素", spd1, len1, spd2, len2))
end

T.summary()

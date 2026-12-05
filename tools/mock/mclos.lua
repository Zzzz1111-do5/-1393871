-- 手控导弹（模拟器）：python3 tools/mock/run.py tools/mock/mclos.lua
--   用户 12-04「以及各种弹道 全部百分百还原战雷」：战雷资料卡上 9M14（BMP-1）、红箭-73（86 式）的制导方式是 Manual (MCLOS)——
--   导弹打出去照直飞、不跟瞄准线，车里的人用 W / S / A / D 掰它；同一具发射架上研究出来的 9M113 / 红箭-73E 是半自动的，照旧跟瞄准线。
--   ① 数据：m14 / hj73 是手控，m113 / hj73e / 陶式不是
--   ② BMP-1 打 9M14：炮塔转开 30°，导弹不跟着拐（还照发射时的方向飞）；服务器在车上写 MclosT（导弹还在飞）
--   ③ 报操纵量 { 1, 0 }（按 D）：导弹往右拐；{ 0, 1 }（按 W）：往上抬；松手保持方向
--   ④ 客户端：导弹在飞时按着 W，车不走、操纵量报给服务器（st.mc）；导弹没了按键还给车
--   ⑤ 同一具发射架换 9M113：炮塔转开，导弹跟着瞄准线拐（半自动）
--   ⑥ 电脑开的 BMP-1 打 9M14：不手控（跟瞄准线）
local T = dofile(MOCK_DIR .. "/common.lua")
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
local BAL = R.require(RS:FindFirstChild("Ballistics"))
local WS = R.require(RS:FindFirstChild("WtShells"))
local VD = R.require(RS:FindFirstChild("VehDefs"))

print("① 数据")
local function gd(k) return WS.A[k] and WS.A[k].gd end
check(gd("m14") == "Manual (MCLOS)" and gd("hj73") == "Manual (MCLOS)", "9M14、红箭-73：" .. tostring(gd("m14")))
check(gd("m113") ~= "Manual (MCLOS)" and gd("hj73e") ~= "Manual (MCLOS)" and gd("tow2") ~= "Manual (MCLOS)", "9M113、红箭-73E、陶 2：" .. tostring(gd("m113")))

local me = T.join("P1", 9431, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 30)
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
T.runUntil(function() return G.round.phase == "battle" end, 200, 1 / 10)
T.actAs(me, "deploy", "rifle", "base")
R.run(2)
local Map = G.Map
local hrp = P.char and P.char:FindFirstChild("HumanoidRootPart")
local hp = hrp and hrp.Position or V3(Map.CAMP.x, 0, Map.CAMP.z)
local bx, bz = hp.X + 20, hp.Z
for k = 0, 23 do
  local a = k / 24 * math.pi * 2
  local x, z = hp.X + math.cos(a) * 26, hp.Z + math.sin(a) * 26
  if Map.isLand(x, z) and Map.slope(x, z) < 0.2 then bx, bz = x, z break end
end
local shots = {}
local launch0 = G.launch
G.launch = function(s) table.insert(shots, s) return launch0(s) end
local cur
local function board(vid)
  if cur then
    T.remoteAs(me, "Drive", { op = "exit" })
    R.run(0.8)
    G.removeEnt(cur)
    R.run(0.3)
  end
  local def = VD.get(vid)
  local e = G.newVehicle("def", vid, G.vehBaseAt(def, bx, bz, V3(0, 0, -1)))
  if P.char then P.char:PivotTo(CF(bx + def.W / 2 + 4, Map.height(bx, bz) + 3, bz)) end
  R.run(0.5)
  T.act("enterVeh", e.id)
  R.run(1)
  cur = e
  return e, def
end
-- 炮塔转到相对车体 ty、仰 gp（度）：让开着的客户端往那个方向瞄（它每拍把炮塔转过去、每秒 15 次报给服务器），每拍压一次
local hold = nil
local hb = R.services.RunService.Heartbeat:Connect(function()
  local st = C.drive
  if hold and hold.e.alive and st then
    local e = hold.e
    local base = e.root.CFrame * CF(0, -e.def.H / 2, 0)
    local lv = VD.gunCF(e.def, base, hold.ty, hold.gp).LookVector
    st.camYaw = math.atan2(-lv.X, -lv.Z)
    st.camPitch = math.asin(math.max(-1, math.min(1, lv.Y)))
  end
end)
local function turnTo(e, ty, gp, maxT)
  hold = { e = e, ty = ty, gp = gp }
  T.runUntil(function() return math.abs(((e.ty or 0) - ty + 180) % 360 - 180) < 1.5 and math.abs((e.gp or 0) - gp) < 1.5 end, maxT or 6, 1 / 20)
end
local function fire(e, wid, am, ty, gp)
  shots = {}
  local st = e.wst[wid]
  st.next, st.mag = 0, math.max(st.mag, 1)
  turnTo(e, ty, gp)
  T.remoteAs(me, "Drive", { op = "fire", w = wid, am = am, dir = V3(0, 0, -1), ty = e.ty, gp = e.gp })
  R.run(0.05)
  for _, s in ipairs(shots) do if s.kind == "missile" then return s end end
end
local function dirOf(s) return s.vel.Unit end
local function yawOf(v) return math.deg(math.atan2(v.X, -v.Z)) end
local function pitchOf(v) return math.deg(math.asin(math.max(-1, math.min(1, v.Y)))) end
local function alive(s) for _, q in ipairs(G.shots) do if q == s then return true end end return false end

print("② BMP-1 打 9M14：照直飞，不跟瞄准线")
local e = board("bmp1")
check(P.vehicle == e, "坐上了 BMP-1")
local s1 = fire(e, "malyutka", "m14", 0, 6)
check(s1 ~= nil and s1.mclos == true, "9M14 打出去是手控的（mclos = " .. tostring(s1 and s1.mclos) .. "）")
if s1 then
  R.run(0.8)
  local y0, p0 = yawOf(dirOf(s1)), pitchOf(dirOf(s1))
  local q0 = e.model:GetAttribute("Mclos")
  R.run(0.5)
  local q1 = e.model:GetAttribute("Mclos")
  check(type(q0) == "number" and type(q1) == "number" and q1 > q0, "车上的「手控导弹在飞」序号在涨（" .. tostring(q0) .. " → " .. tostring(q1) .. "）")
  turnTo(e, 30, 6)   -- 炮塔转开 30°
  R.run(0.6)
  local y1 = yawOf(dirOf(s1))
  check(alive(s1) and math.abs((e.ty or 0) - 30) < 2 and math.abs(y1 - y0) < 1.5, string.format("炮塔转开 %.0f°，导弹没跟着拐（航向 %.1f° → %.1f°）", e.ty or -1, y0, y1))

  print("③ 操纵量：往右、往上，松手保持")
  local function cmd(x, y, sec)
    local t0 = 0
    while t0 < sec do
      T.remoteAs(me, "Drive", { op = "state", cf = e.root.CFrame, ty = e.ty, gp = e.gp, sp = 0, mc = { x, y } })
      R.run(0.1)
      t0 = t0 + 0.1
    end
  end
  cmd(1, 0, 1.0)
  local y2 = yawOf(dirOf(s1))
  check(alive(s1) and y2 - y1 > 8 and y2 - y1 < 30, string.format("按右 1 秒：往右拐了 %.1f°（每秒 0.3 弧度 ≈ 17°）", y2 - y1))
  local p1 = pitchOf(dirOf(s1))
  cmd(0, 1, 0.8)
  local p2 = pitchOf(dirOf(s1))
  check(alive(s1) and p2 - p1 > 6, string.format("按上 0.8 秒：抬头 %.1f°", p2 - p1))
  local y3 = yawOf(dirOf(s1))
  R.run(0.8)   -- 松手（操纵量 0.4 秒没更新就算松手）
  local y4, p4 = yawOf(dirOf(s1)), pitchOf(dirOf(s1))
  check(not alive(s1) or (math.abs(y4 - y3) < 1 and math.abs(p4 - p2) < 1), string.format("松手：保持方向（航向差 %.2f°、俯仰差 %.2f°）", y4 - y3, p4 - p2))
end

print("④ 客户端：导弹在飞时 W / S / A / D 归导弹")
do
  local st = C.drive
  local s2 = fire(e, "malyutka", "m14", 0, 8)
  check(s2 ~= nil and s2.mclos == true, "又打一发 9M14")
  R.run(0.5)
  local p0 = e.root.Position
  T.key(Enum.KeyCode.W, true)
  R.run(1.2)
  local moved = (e.root.Position - p0).Magnitude
  check(st ~= nil and st.mc ~= nil and st.mc[2] == 1, "按着 W：操纵量上 = 1（st.mc = " .. (st and st.mc and (tostring(st.mc[1]) .. "," .. tostring(st.mc[2])) or "nil") .. "）")
  check(moved < 1.5, string.format("车没走（挪了 %.2f 格）", moved))
  check(e.mclosCmd ~= nil and e.mclosCmd.y == 1, "服务器收到了操纵量（上 = " .. tostring(e.mclosCmd and e.mclosCmd.y) .. "）")
  -- 导弹没了（两发都收掉：前面那发可能还在飞）：按键还给车
  for i = #G.shots, 1, -1 do if G.shots[i].mclos then table.remove(G.shots, i) end end
  R.run(1.5)
  check(st ~= nil and st.mc == nil, "导弹没了：按键还给车（st.mc = nil）")
  R.run(1.5)
  local moved2 = (e.root.Position - p0).Magnitude
  check(moved2 > 2, string.format("还按着 W：车往前走了（%.1f 格）", moved2))
  T.key(Enum.KeyCode.W, false)
  R.run(0.5)
end

print("⑤ 9M113（半自动）：跟瞄准线")
do
  local s3 = fire(e, "malyutka", "m113", 0, 6)
  check(s3 ~= nil and s3.mclos ~= true, "9M113 不是手控（mclos = " .. tostring(s3 and s3.mclos) .. "）")
  if s3 then
    R.run(0.5)
    local y0 = yawOf(dirOf(s3))
    turnTo(e, 25, 6)
    R.run(0.8)
    local y1 = yawOf(dirOf(s3))
    check(math.abs(y1 - y0) > 2.5, string.format("炮塔转开 25°：导弹跟着瞄准线拐了 %.1f°（手控的那发转开 30° 一点没拐）", y1 - y0))
  end
end

print("⑥ 电脑开的车不手控")
do
  local Wp = G.tankWeaponOf and select(1, G.tankWeaponOf("malyutka", VD.W.malyutka, "m14"))
  check(Wp ~= nil and Wp.mclos == true, "9M14 的武器表带着手控标记")
  -- 服务器只有「有人开」的车才手控（Armor.lua fire 里看 P.pl）：不手控的 9M14（没有 mclos 标记的弹）照旧跟瞄准线——
  --   拿刚才那套办法验：直接往 G.launch 塞一发不带 mclos 的 9M14，炮塔转开，它跟着拐
  local base = e.root.CFrame
  local mz = VD.muzzle(e.def, base * CF(0, -e.def.H / 2, 0), 0, 6)
  turnTo(e, 0, 6)
  local s4 = launch0({ kind = "missile", pos = mz.Position + mz.LookVector * 4, vel = mz.LookVector * (140 * BAL.S) * 0.5, w = Wp,
    src = { team = "def", name = "AI" }, ignore = { e.model }, life = 20, step = G.atgmStep, byEnt = e.id, vmax = 140 * BAL.S, turn = 1.3, age = 0 })
  R.run(0.5)
  local y0 = yawOf(s4.vel.Unit)
  turnTo(e, 25, 6)
  R.run(0.8)
  local y1 = yawOf(s4.vel.Unit)
  check(math.abs(y1 - y0) > 2.5, string.format("不手控的 9M14（电脑打的）：炮塔转开 25°，跟着拐了 %.1f°", y1 - y0))
end
hb:Disconnect()
T.summary()

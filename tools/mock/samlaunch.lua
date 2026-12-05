-- 防空车发射地空弹的分量和加速感（模拟器）：python3 tools/mock/run.py tools/mock/samlaunch.lua
--   12-02 用户「防空车导弹打出去的时候是能感觉到导弹的质量和加速感的」：
--   ① 猎豹 1A2 锁一架飞机、换毒刺发射：弹先被抛射药推出筒（ejT 秒不点火，客户端不喷火），速度很低
--   ② 点火以后推力从零涨起来（AirDefs ramp）：刚点着的那一下还慢，一秒多以后接近额定速度——这一段的速度增量不变（motorAcc 补上）
--   ③ 发射筒口一团白烟、后喷一道（Fx samPuff / samBlast），车身、镜头一顿
--   ④ 照样追得上：几秒后打中那架（掉血 / 打掉）
--   ⑤ motorAcc 的推力曲线：有 ramp 的弹，助推段的速度增量和没 ramp 的一样（差 < 1%）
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
local me = T.join("P1", 8153, true)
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
local AD = R.require(RS:FindFirstChild("AirDefs"))
local Map = G.Map
local cam = R.workspace.CurrentCamera

print("⑤ 推力曲线：ramp 只改起势，助推段的速度增量不变")
do
  for _, wid in ipairs({ "sfim92", "s57e6", "shq17" }) do
    local w = AD.W[wid]
    local function dv(ww)
      local s, dt = 0, 1 / 600
      for i = 0, math.floor((ww.burn or 3) / dt) do s = s + AD.motorAcc(ww, i * dt) * dt end
      return s
    end
    local w0 = {}
    for k, v in pairs(w) do w0[k] = v end
    w0.ramp = nil
    local a, b = dv(w), dv(w0)
    local a0 = AD.motorAcc(w, 0.02)
    local aFull = AD.motorAcc(w0, 0.02)
    check(math.abs(a - b) / b < 0.01 and a0 < aFull * 0.25,
      string.format("%s：整段速度增量 %.0f / 没 ramp %.0f；刚点着的推力是满推力的 %.0f%%", wid, a, b, a0 / aFull * 100))
  end
end

local VEH = "gepard1a2"
local def = VD.get(VEH)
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
R.run(0.5)
local st = C.drive
check(P.vehicle == e and st ~= nil, "坐上了猎豹 1A2")
if not st then T.summary() return end
T.runUntil(function() return G.round.phase == "battle" end, 60)
T.runUntil(function() local pw = C.aaRadarPower and C.aaRadarPower() return pw == "on" or pw == "none" end, 12, 0.1)

-- 前面一架敌机（慢、平飞）
local base = st.root * CF(0, -def.H / 2, 0)
local fwd = V3(base.LookVector.X, 0, base.LookVector.Z).Unit
local right = V3(-fwd.Z, 0, fwd.X)
local gy = Map.height(bx, bz)
local p0 = V3(bx, gy + 500, bz) + fwd * 2000 - right * 100   -- 毒刺射程 2200 格以内（搜索雷达也有最近距离）
local foe = G.newEnt({ kind = "air", team = "atk", cat = "air", hp = 900, size = V3(16, 6, 24), cf = R.CFrame.lookAt(p0, p0 + right), air = true })
foe.model:SetAttribute("Model", "j20")
local fly = { p = p0, v = right * 40 }
R.Heartbeat:Connect(function(dt)
  if foe.alive then
    fly.p = fly.p + fly.v * dt
    G.moveEnt(foe, R.CFrame.lookAt(fly.p, fly.p + fly.v))
  end
end)
local function lookAt(p)
  local d = (p - cam.CFrame.Position).Unit
  st.camYaw = math.atan2(-d.X, -d.Z)
  st.camPitch = math.max(-0.75, math.min(0.6, math.asin(d.Y)))
end
lookAt(fly.p)
R.run(2.5)
st.wi = 2
R.run(0.3)
check(def.weapons[st.wi] == "sfim92", "换成毒刺")
T.tap(Enum.KeyCode.Q)
R.run(0.4)
check(C.aaFcsState().lockId ~= nil, "Q 锁上了")
lookAt(fly.p)
R.run(1.5)   -- 炮塔转过去

print("① 发射：先被推出筒、不点火")
C.vfx.logOn = true
C.vfx.log = {}
local n0 = #G.shots
local hp0 = foe.hp
T.mouse(true)
R.run(0.05)
T.mouse(false)
local s = nil
for i = 1, 20 do
  for _, x in ipairs(G.shots) do if x.kind == "missile" and x.byEnt == e.id then s = x end end
  if s then break end
  R.run(0.02)
end
check(s ~= nil, "打出去了一发（" .. tostring(s and s.id) .. "）")
if not s then T.summary() return end
local w = s.w
check(s.ejT ~= nil and (s.ejAge or 0) < s.ejT, string.format("抛射段：%.2f 秒里不点火（已经 %.2f 秒）", s.ejT or -1, s.ejAge or -1))
check(s.vel.Magnitude < w.speed * 0.15, string.format("出筒速度很低（%.0f 格 / 秒，额定 %.0f）", s.vel.Magnitude, w.speed))
local fs = C.flyingShots and C.flyingShots[s.id]
check(fs ~= nil and fs.ejUntil ~= nil, "客户端：抛射段不喷火（等点火）")

print("② 点火以后推力涨起来：先慢、一秒多后接近额定速度")
T.runUntil(function() return (s.ejAge or 0) >= (s.ejT or 0) end, 2, 1 / 60)
local t0 = R.clock()
R.run(0.12)
local v1 = s.vel.Magnitude
R.run(math.max(1.3, w.burn - 0.2))   -- 12-05：照战雷的卡，毒刺的发动机烧 2.2 秒才到最大速度（原来一秒多）
local v2 = s.vel.Magnitude
check(v1 < w.speed * 0.45, string.format("点着 0.12 秒：还慢（%.0f，额定的 %.0f%%）", v1, v1 / w.speed * 100))
check(v2 > w.speed * 0.75, string.format("发动机快烧完时接近最大速度（%.0f，最大的 %.0f%%）", v2, v2 / w.speed * 100))

print("③ 发射烟、车身一顿")
local puff, blast = 0, 0
for _, x in ipairs(C.vfx.log or {}) do
  if x.name == "samPuff" then puff = puff + 1 end
  if x.name == "samBlast" then blast = blast + 1 end
end
check(puff >= 1 and blast >= 1, string.format("发射筒口一团白烟（%d）、后喷一道（%d）", puff, blast))
do   -- 12-05：发射那一下的烟尘按弹的大小（弹重的立方根；毒刺 10 公斤 0.8、铠甲 75 公斤 1、红旗-17 一百六十多公斤 1.3）
  local kg = w.wt and w.wt.kg or 60
  local want = math.max(0.8, math.min(2.2, (kg / 75) ^ (1 / 3)))
  local got = C.fxMslFL and C.fxMslFL.samK
  check(got ~= nil and math.abs(got - want) < 1e-6, string.format("发射烟尘按弹重 %.0f 公斤画成 %.2f 倍", kg, got or -1))
  local dust = 0
  for _, x in ipairs(C.vfx.log or {}) do if x.name == "gFan" or x.name == "gRise" then dust = dust + 1 end end
  print(string.format("   发射车周围的扬尘：%d 次（贴着地才有）", dust))
end
C.vfx.logOn = false

print("④ 照样追得上")
T.runUntil(function() return not foe.alive or foe.hp < hp0 end, 10, 1 / 30)
check(not foe.alive or foe.hp < hp0, string.format("打中了（血 %d → %s）", hp0, foe.alive and tostring(math.floor(foe.hp)) or "打掉"))
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 600))
T.summary()

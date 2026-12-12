-- 别的飞机的发动机声（模拟器，开服）：python3 tools/mock/run.py tools/mock/airsound.lua
--   B 第八十包（AirSound.lua；用户 12-11「按照你的想法 让这个游戏更好」「真实度更高」）：
--   ① 别人的喷气机从头顶 300 格高横着飞过去（250 米 / 秒）：挂上 3D 的发动机声（InverseTapered，3 公里衰减完）
--   ② 声速：声源在飞机后面——|声源 − 我| = 声速 × 晚的秒数；声源到飞机 = 飞的速度 × 晚的秒数
--   ③ 多普勒：迎面来音调高、飞走了低
--   ④ 远处的高音削得多（2 公里外比头顶过的时候低）
--   ⑤ 超音速（500 米 / 秒）冲过来：到头顶之前一点声音没有，过去以后才响（先看见后听见）
--   ⑥ 直升机：旋翼声；旋翼停了（Rpm 0）声音慢慢没了、拆掉
--   ⑦ 一次最多 8 架出声：12 架都在附近时只有最近的 8 架响
--   ⑧ 发动机打坏（WtaEng = 0）：声音几秒里没了
--   ⑨ 飞机被收走：声音拆掉；飞出 3 公里：拆掉
--   ⑩ 自己开的飞机不挂（Fly.lua 自己的发动机声管）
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
local me = T.join("P1", 8180, true)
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
local AD = R.require(RS:FindFirstChild("AirDefs"))
local SL = R.require(RS:FindFirstChild("SoundLib"))
local cam = R.workspace.CurrentCamera
local SPD = C.airSoundSpeed
check(SPD ~= nil and math.abs(SPD - 340 * AD.M) < 1, string.format("声速 %.0f 格 / 秒（340 米 / 秒）", SPD or -1))

-- 录音当成载上了（模拟器里不下载）
local REAL = C.realSoundState()
for _, k in ipairs({ "jetEngine", "heliRotor" }) do
  local l = {}
  for _, id in ipairs(SL[k].ids) do l[#l + 1] = "rbxassetid://" .. id end
  REAL[k] = l
end

-- 听的人：镜头钉在这儿
local hrp = me.Character and me.Character:FindFirstChild("HumanoidRootPart")
local hp = hrp and hrp.Position or V3(0, 0, 0)
local L = V3(hp.X, G.Map.height(hp.X, hp.Z) + 20, hp.Z)
cam.CameraType = Enum.CameraType.Scriptable
local camHold = R.Heartbeat:Connect(function() cam.CFrame = CF(L.X, L.Y, L.Z) end)
cam.CFrame = CF(L.X, L.Y, L.Z)

-- 别的飞机：裸实体，测试自己按直线挪（同 aaradar.lua 的做法）
local planes = {}
local function plane(model, team, p, v, attrs)
  local e = G.newEnt({ kind = "air", team = team, cat = "air", hp = 900, size = V3(16, 6, 24), cf = CF(p.X, p.Y, p.Z), air = true })
  e.model:SetAttribute("Model", model)
  for k, x in pairs(attrs or { Thr = 90 }) do e.model:SetAttribute(k, x) end
  local rec = { e = e, p = p, v = v }
  planes[#planes + 1] = rec
  return rec
end
local mover = R.Heartbeat:Connect(function(dt)
  for _, r in ipairs(planes) do
    if r.e.alive then
      r.p = r.p + r.v * dt
      local dir = (r.v.Magnitude > 1) and r.v or V3(0, 0, -1)
      G.moveEnt(r.e, R.CFrame.lookAt(r.p, r.p + dir))
      r.e.vel = r.v
    end
  end
end)
local function kill(r) if r.e.alive then G.removeEnt(r.e) end end
local function snd(r)
  for _, x in ipairs(C.airSoundState().list) do if x.id == r.e.id then return x end end
  return nil
end

print("① 喷气机从头顶 300 格高横着飞过去（250 米 / 秒）")
local V250 = 250 * AD.M
local j1 = plane("f15", "atk", L + V3(-6000, 300, 0), V3(V250, 0, 0))
R.run(3)
local s = snd(j1)
check(s ~= nil and s.playing, "挂上了发动机声")
check(s ~= nil and s.roll ~= nil and s.roll[1] == Enum.RollOffMode.InverseTapered and s.roll[3] >= 8000,
  string.format("3D、按距离衰减（%s，%s～%s 格）", tostring(s and s.roll and s.roll[1]), tostring(s and s.roll and s.roll[2]), tostring(s and s.roll and s.roll[3])))
check(s ~= nil and s.part ~= nil and s.part.Parent ~= nil and s.vol > 0, string.format("声源零件在场、在响（音量 %.2f）", s and s.vol or -1))

print("② 声速：声音是飞机几秒前在后面发的")
s = snd(j1)
if s and s.pe then
  local back = (s.cur - s.pe).Magnitude
  check(math.abs(s.de - SPD * s.delay) < 0.02 * s.de + 5, string.format("|声源 − 我| %.0f 格 = 声速 × 晚的 %.2f 秒（%.0f 格）", s.de, s.delay, SPD * s.delay))
  check(math.abs(back - V250 * s.delay) < 0.06 * back + 20, string.format("声源在飞机后面 %.0f 格 = 速度 × 晚的秒数（%.0f 格）", back, V250 * s.delay))
  check(s.pe.X < s.cur.X - 100, string.format("声源在飞机身后（声源 x %.0f，飞机 x %.0f）", s.pe.X - L.X, s.cur.X - L.X))
  check(s.delay > 1.5, string.format("飞机离我 %.1f 公里、迎面 250 米 / 秒：这一刻听到的是 %.1f 秒前、%.1f 公里外发的（所以飞近之前声音小）",
    (s.cur - L).Magnitude / AD.M / 1000, s.delay, s.de / AD.M / 1000))
else
  check(false, "解出了声源的位置")
end

print("③ 多普勒：迎面来高、飞走了低；④ 远处高音削得多")
local spIn, dopIn, hiFar = s and s.speed or 0, s and s.dop or 0, s and s.high or 0
check(dopIn > 1.25, string.format("迎面来：音调 × %.2f", dopIn))
-- 头顶附近（声源离我最近的时候）的高频
local hiNear, nearDe = nil, 1e9
for _ = 1, 160 do
  R.run(1 / 20)
  local x = snd(j1)
  if x and x.de and x.de < nearDe then nearDe, hiNear = x.de, x.high end
end
check(hiNear ~= nil and hiNear > hiFar + 4, string.format("离得近高音削得少（声源 %.0f 格处 %.1f dB，远处 %.1f dB）", nearDe, hiNear or -99, hiFar))
T.runUntil(function() local x = snd(j1) return x and x.pe and x.pe.X > L.X + 3000 end, 12)
local so = snd(j1)
check(so ~= nil and so.dop < 0.9, string.format("飞走了：音调 × %.2f", so and so.dop or -1))
check(so ~= nil and spIn > so.speed * 1.5, string.format("迎面和飞走的音高差一大截（%.2f → %.2f）", spIn, so and so.speed or -1))
kill(j1)

print("⑤ 超音速（500 米 / 秒）冲过来：先看见后听见")
local V500 = 500 * AD.M
local j2 = plane("f15", "atk", L + V3(-8000, 300, 2000), V3(V500, 0, 0))
local maxVolIn, sawAfter = 0, false
for _ = 1, 200 do
  R.run(1 / 20)
  local x = snd(j2)
  local px = j2.p.X - L.X
  if x then
    if px < -300 then maxVolIn = math.max(maxVolIn, x.vol)
    elseif px > 1500 and x.vol > 0 then sawAfter = true end
  end
  if px > 6000 then break end
end
check(maxVolIn == 0, string.format("飞到头顶之前：一点声音没有（最大音量 %.3f）", maxVolIn))
check(sawAfter, "冲过去以后：才轰地响起来")
kill(j2)
R.run(1)

print("⑥ 直升机：旋翼声；旋翼停了就没声")
local h1 = plane("ah64e", "atk", L + V3(1500, 200, 0), V3(0, 0, 0), { Rpm = 100, Thr = 0 })
R.run(2)
local sh = snd(h1)
check(sh ~= nil and sh.kind == "heli" and sh.playing and sh.vol > 0, string.format("旋翼声（%s，音量 %.2f）", sh and sh.kind or "?", sh and sh.vol or -1))
h1.e.model:SetAttribute("Rpm", 0)
T.runUntil(function() local x = snd(h1) return x == nil or not x.playing end, 8)
local sh2 = snd(h1)
check(sh2 == nil or not sh2.playing, "旋翼停了：声音拆掉")
kill(h1)
R.run(1)

print("⑦ 12 架都在附近：只有最近的 8 架响")
local many = {}
for i = 1, 12 do many[i] = plane("f16", "atk", L + V3(0, 300, -(800 + 300 * i)), V3(0, 0, 0)) end
R.run(2)
local st7 = C.airSoundState()
local on, worstOn, bestOff = 0, 0, 1e9
for i, r in ipairs(many) do
  local x = snd(r)
  if x and x.playing then on = on + 1 worstOn = math.max(worstOn, i) else bestOff = math.min(bestOff, i) end
end
check(on == 8 and st7.n == 8, string.format("响的 %d 架（AirSound 记 %d）", on, st7.n))
check(worstOn < bestOff, string.format("响的是最近的那几架（最远响的第 %d 架，最近不响的第 %d 架）", worstOn, bestOff))

print("⑧ 发动机打坏：几秒里没声")
local r1 = many[1]
local v0 = snd(r1) and snd(r1).vol or 0
local sp0 = snd(r1) and snd(r1).speed or 0
r1.e.model:SetAttribute("WtaEng", 0)
R.run(1)
local x1 = snd(r1)
local v1, sp1 = x1 and x1.vol or 0, x1 and x1.speed or 0
check(v0 > 0 and v1 < v0 * 0.75 and v1 > v0 * 0.25, string.format("不是一下没声：一秒后音量 %.2f → %.2f", v0, v1))
check(sp1 < sp0 * 0.97, string.format("音调跟着往下掉（转速慢下来）：%.2f → %.2f", sp0, sp1))
T.runUntil(function() local x = snd(r1) return x == nil or not x.playing end, 12)
local x8 = snd(r1)
check(x8 == nil or not x8.playing, "几秒后声音拆掉")

print("⑨ 飞机被收走、飞出 3 公里：声音拆掉")
local r2 = many[2]
local part2 = snd(r2) and snd(r2).part
kill(r2)
R.run(1.5)
check(snd(r2) == nil and (part2 == nil or part2.Parent == nil), "被收走：记录和声源零件都没了")
local r3 = many[3]
r3.p = L + V3(0, 300, -12000)
R.run(1.5)
local x9 = snd(r3)
check(x9 == nil or not x9.playing, "飞到 4 公里外：不响了")
for _, r in ipairs(many) do kill(r) end
R.run(1)

print("⑩ 自己开的飞机不挂")
local p0 = L + V3(200, 1500, 0)
local jet = G.spawnAircraft("def", "j20", CF(p0.X, p0.Y, p0.Z), nil, P)
for _ = 1, 3 do
  if C.fly then break end
  if P.char then P.char:PivotTo(CF(p0.X + 4, p0.Y, p0.Z)) end
  T.act("enterVeh", jet and jet.id)
  R.run(0.5)
end
check(C.fly ~= nil, "坐进歼-20")
R.run(1)
local mine = nil
for _, x in ipairs(C.airSoundState().list) do if x.id == jet.id then mine = x end end
check(mine == nil, "自己的飞机：AirSound 不挂（Fly.lua 的发动机声管）")

mover:Disconnect()
camHold:Disconnect()
T.summary()

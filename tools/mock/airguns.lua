-- 固定翼航炮照真炮（模拟器，12-19 第九十八包）：python3 tools/mock/run.py tools/mock/airguns.lua
--   用户「飞机的机炮可以做的真实一点，根据每个飞机不一样的那种去设定一下」「拟真度拉满」——检查：
--   ① 每门炮的初速、阻力、弹链（WtDamage.AMMO 里都有、每条至少一颗曳光弹）、飞行时间（M61 一千米 1.6 秒上下、GSh-30-1 1.4、GAU-8 一千二 1.4）
--   ② 打飞机按弹打折：榴弹 ak 1、穿甲弹 0.55～0.7；30 毫米榴弹一发 ≈ 战斗机血的四分之一、20 毫米九分之一；防空炮跟着按口径
--   ③ 服务器真打：F-15C 的 M61 扣扳机头 0.3 秒转起来（头几发慢）、转满一秒一百发上下；四发一颗曳光（炮弹带 tracer = true / false）
--   ④ 歼-6 三门 30 毫米轮着从左右翼根、机头三个炮口出；歼-10 换成 23-3 型
--   ⑤ 提前量按真弹道解：打 800 米外不动的靶子，炮口要往上抬（弹往下掉）
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3 = T.R, T.V3
local check = T.check

T.mapName = "hoggar"
T.wtMode = true
T.matchMode = true
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 1200)
local RS = R.services.ReplicatedStorage
local AD = R.require(RS:FindFirstChild("AirDefs"))
local WD = R.require(RS:FindFirstChild("WtDamage"))
local VD = R.require(RS:FindFirstChild("VehDefs"))

print("① 每门固定翼航炮照真炮")
local GUNS = { gsh30 = 860, m61 = 1030, gau22 = 1050, gsh23 = 715, gsh302 = 870, gsh23l = 715, nr30 = 780, gau8 = 1010 }
for id, mv in pairs(GUNS) do
  local w = AD.W[id]
  local okB, nTr = true, 0
  for _, k in ipairs((w and w.belt) or {}) do
    local a = WD.AMMO[k]
    if not a then okB = false elseif a.tr then nTr = nTr + 1 end
  end
  check(w ~= nil and w.real == true and math.abs(w.speed - mv * AD.M) < 1 and (w.drag or 0) > 0 and okB and nTr >= 1 and #w.belt >= 2,
    string.format("%s：初速 %d 米 / 秒、有阻力、弹链 %d 发里 %d 颗曳光", id, mv, w and w.belt and #w.belt or 0, nTr))
end
-- 飞多远要几秒（真重力、阻力，同服务器 Ents.lua 那一套）
local function tof(w, meters)
  local p, v = V3(0, 0, 0), V3(w.speed, 0, 0)
  local t, dt = 0, 1 / 240
  while p.X < meters * AD.M and t < 10 do
    p, v = AD.shellStep(p, v, dt, w.drag, AD.G_REAL)
    t = t + dt
  end
  return t, -p.Y / AD.M
end
local t61, d61 = tof(AD.W.m61, 1000)
local t30, d30 = tof(AD.W.gsh30, 1000)
local t8, d8 = tof(AD.W.gau8, 1200)
local t23 = tof(AD.W.gsh23, 1000)
print(string.format("   M61 1000 米 %.2f 秒（掉 %.1f 米）、GSh-30-1 1000 米 %.2f 秒（掉 %.1f 米）、GAU-8 1200 米 %.2f 秒（掉 %.1f 米）、23 毫米 1000 米 %.2f 秒",
  t61, d61, t30, d30, t8, d8, t23))
check(t61 > 1.4 and t61 < 1.8 and t30 > 1.2 and t30 < 1.6 and t8 > 1.2 and t8 < 1.7 and t23 > 1.8 and t23 < 2.5,
  "飞行时间照真弹（20 毫米弹轻、掉速快；GAU-8 的弹重、存速好；23 毫米初速低）")
check(d61 > 5 and d61 < 20 and d30 > 4 and d30 < 16, "一千米外弹往下掉好几米（原来重力只有一成，几乎不掉）")
check(AD.W.m61.spin and AD.W.gau8.spin and AD.W.gau22.spin and not AD.W.gsh30.spin, "转管炮（M61、GAU-8、GAU-22）有预转，GSh-30-1 没有")
check(AD.W.gau8.recoil == 45 and AD.W.gsh30.recoil == 50 and AD.W.m61.recoil == 18, "后坐力：GAU-8 45 千牛、GSh-30-1 50、M61 18")

print("② 打飞机按弹打折、防空炮跟着按口径")
local FIGHTER = 760
local function perHit(w, k) return w.dmg * w.vs.air * ((WD.AMMO[k] and WD.AMMO[k].ak) or 1) end
local h30 = FIGHTER / perHit(AD.W.gsh30, "ofz30")
local h20 = FIGHTER / perHit(AD.W.m61, "m56")
local hap = FIGHTER / perHit(AD.W.gsh30, "br30")
print(string.format("   打一架 760 血的战斗机：OFZ-30 %.1f 发、BR-30 %.1f 发、M56 %.1f 发", h30, hap, h20))
check(h30 > 3 and h30 < 5 and h20 > 7.5 and h20 < 11 and hap > h30 * 1.5, "30 毫米榴弹四发上下、20 毫米九发上下、穿甲弹打飞机差得多")
local function vehPer(id) local w = VD.W[id] return w and w.dmg * w.vs.air or 0 end
print(string.format("   防空炮一发：35 毫米 %.0f、40 毫米 %.0f、2A38M %.0f、M163 火神 %.0f", vehPer("ac35"), vehPer("bofors40"), vehPer("ac30aa"), vehPer("vulcan")))
check(vehPer("ac35") > 220 and vehPer("bofors40") > 290 and vehPer("ac30aa") > 170 and vehPer("vulcan") > 75 and vehPer("vulcan") < 100,
  "防空炮打飞机按口径：35 毫米三发、40 毫米两三发、30 毫米四发、20 毫米九发")
local ww1, ww4 = G.airGunRound(AD.W.m61, 1), G.airGunRound(AD.W.m61, 4)
check(ww1 and ww4 and ww1.tr == false and ww4.tr == true and ww4.tc == "r", "M61 的弹链：第一发 PGU-28 不画光，第四发 M242 曳光（红）")
local wb = G.airGunRound(AD.W.gsh30, 3)
check(wb and wb.cls == "ap" and math.abs(wb.vs.air - AD.W.gsh30.vs.air * 0.55) < 1e-6, "BR-30 穿甲弹：实心不炸，打飞机 ×0.55")

print("③ 服务器真打：F-15C 的 M61")
local me = T.join("P1", 9861, true)
T.runUntil(function() return G.round ~= nil and G.P[me] ~= nil and G.P[me].data ~= nil end, 30)
local P = G.P[me]
local C = T.C
T.leaveMenu()
R.run(1)
local launched = {}
local launch0 = G.launch
G.launch = function(s)
  local r = launch0(s)
  if s.kind == "shell" then table.insert(launched, { t = os.clock(), s = s, p = s.pos }) end
  return r
end
local function leave()   -- 下飞机回机库（同 wtreal.lua）：再试驾下一架
  if P.vehicle then T.remoteAs(me, "Drive", { op = "exit", hangar = true }) end
  T.runUntil(function() return not P.alive end, 15)
  R.run(1.5)
end
local function fly(key)
  if P.vehicle then leave() end
  T.act("testDrive", key)
  T.runUntil(function() return P.alive and P.vehicle ~= nil and P.vehicle.air and C.fly ~= nil and C.fly.d ~= nil and C.fly.d.id == P.vehicle.def.id end, 60)
  return P.vehicle
end
local ea = fly("us_f15c")
check(ea ~= nil and ea.def.gun == "m61", "坐进了试驾的 F-15C（M61）")
if ea then
  R.run(1)
  local function burst(secs)
    for k = #launched, 1, -1 do launched[k] = nil end
    ea.gunAmmo = 900
    ea.trig = true
    R.run(secs)
    ea.trig = false
    local n, nt, nf = 0, 0, 0
    for _, L in ipairs(launched) do
      if L.s.byEnt == ea.id then
        n = n + 1
        if L.s.tracer == true then nt = nt + 1 elseif L.s.tracer == false then nf = nf + 1 end
      end
    end
    return n, nt, nf
  end
  local n1 = burst(0.25)
  R.run(2)   -- 松开：炮管停下来
  local n2, nt2, nf2 = burst(1.25)
  print(string.format("   头 0.25 秒 %d 发（满射速该 25 发）；1.25 秒 %d 发（曳光 %d、不画光 %d）", n1, n2, nt2, nf2))
  check(n1 > 3 and n1 < 20, "转管炮扣扳机头 0.3 秒转起来：头几发慢")
  check(n2 > 95 and n2 < 125, "转满以后一秒一百发上下（每分钟六千发）")
  check(nt2 > 0 and nf2 > 0 and math.abs(nt2 * 4 - n2) <= 4, "四发一颗曳光弹（服务器给炮弹 tracer = true / false）")
end

print("④ 歼-6 三门 30 毫米轮着出")
local ej = fly("cn_j6")
check(ej ~= nil and ej.def.gun == "nr30" and ej.def.gunPts and #ej.def.gunPts == 3, "坐进了试驾的歼-6（三门 30 毫米）")
if ej then
  R.run(1)
  for k = #launched, 1, -1 do launched[k] = nil end
  ej.gunAmmo = 195
  ej.trig = true
  R.run(0.5)
  ej.trig = false
  local seen = {}
  local cf = ej.root.CFrame
  for _, L in ipairs(launched) do
    if L.s.byEnt == ej.id then
      local l = cf:PointToObjectSpace(L.p)
      local key = (l.X < -1) and "L" or ((l.X > 1.5) and "R" or "N")
      seen[key] = (seen[key] or 0) + 1
    end
  end
  print(string.format("   左翼根 %d、右翼根 %d、机头 %d", seen.L or 0, seen.R or 0, seen.N or 0))
  check((seen.L or 0) > 0 and (seen.R or 0) > 0 and (seen.N or 0) > 0, "三个炮口都出弹（左右翼根、机头右下）")
end
check(AD.get("j10").gun == "gsh23", "歼-10 是 23-3 型双管 23 毫米（原来写成了 GSh-30-1）")

print("⑤ 提前量按真弹道")
do
  local w = AD.W.m61
  local o, tgt = V3(0, 500, 0), V3(0, 500, -800 * AD.M)
  local dir, tf = AD.gunSolve(o, V3(0, 0, -250 * AD.M), tgt, V3(0, 0, 0), w, AD.G_REAL)
  local up = math.deg(math.asin(dir.Y))
  print(string.format("   800 米外不动的靶子（自己 250 米 / 秒往前飞）：炮口抬 %.2f°、飞 %.2f 秒", up, tf or -1))
  check(tf ~= nil and up > 0.05 and up < 1.5 and tf > 0.5 and tf < 1.2, "要往上抬一点（弹往下掉）、飞的时间对得上")
end

check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 800))
T.summary()

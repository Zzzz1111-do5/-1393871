--!nocheck
-- 往哪拉往哪飞（用户 11-30「飞机不要出现我突然往上拉，飞机还在往前飞——我往哪拉它就得往哪飞；可以因为我拉减速，但是不可以还在往原来的方向飞」；
--   11-30 晚「往上拉的时候还是可以感觉到有个反作用力跟我作对」「滚筒有些灵敏，要有个开始滚的过程」「抬头机动稍微有一点点灵敏」
--   「拉到机头朝上的时候飞机还是往前飞」）：lune run tools/test/pullpath.luau [型号…]
--   只跑飞行模型，照 Fly.lua 的键盘喂杆（俯仰 0.35 秒、滚转 0.7 秒推满，松开 0.05 秒回中），玩家的飞机（env.pathFollow）：
--   ① 平飞按住 S 4 秒（筋斗）：机头抬的角速度不越拉越慢（第 1～3 秒里最慢的不低于最快的 55%——除非已经快失速，看下面），
--      机头和航迹最多差 12° 以内；机头竖起来（俯仰 70° 以上）那一刻航迹也跟上来了（航迹角差不超过 15°）——不再「机头朝上、飞机往前冲」
--   ② 拉得猛要掉速：满杆 4 秒至少掉一成（原来的物理机头翘着、迎角二十几度硬拖，掉得也差不多）
--   ③ 按住 D：有个滚起来的过程——0.2 秒时的滚转角速度不到 1.2 秒时的 40%，1.2 秒时到 80°/s 以上（战斗机）
--   ④ 平飞不拉杆 3 秒：高度、速度跟原来的物理差不多
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local FM = luau.load(fs.readFile("src/ReplicatedStorage/FlightModel.lua"), { debugName = "FlightModel" })()
local RAD, DEG = math.pi / 180, 180 / math.pi
local DT = 1 / 60
local RAMP_P, RAMP_R = 0.35, 0.7

local ids = {}
for i = 1, #process.args do table.insert(ids, process.args[i]) end
if #ids == 0 then ids = { "f16", "su27", "j20", "j10", "j6", "a10c", "mig29", "f15" } end
local bad = 0
local function check(ok, msg)
  if not ok then
    bad += 1
    print("    ✗ " .. msg)
  end
end
local function approach(cur, want, step)
  if cur < want then return math.min(want, cur + step) end
  return math.max(want, cur - step)
end
local function pitchOf(F)
  local _, _, _, _, _, _, fX, fY = FM.axes(F)
  return math.asin(math.clamp(fY, -1, 1))
end
local function gamma(F)
  local V = math.sqrt(F.vx * F.vx + F.vy * F.vy + F.vz * F.vz)
  return math.asin(math.clamp(F.vy / math.max(V, 1), -1, 1)), V
end
local function start(D, m, V, pf)
  local h = 2000
  local a = FM.trimLevel(D, m, V, (FM.atmo(h)))
  local c, s = math.cos(a), math.sin(a)
  local F = FM.new(D, { 1, 0, 0, 0, c, -s, 0, s, c }, 0, 0, -V, 100)
  local env = { m = m, h = h, pathFollow = pf }
  local inp = { mode = "stick", sx = 0, sy = 0, sz = 0, thr = 100, lin = true, guard = true }
  for _ = 1, 60 do local _, dy = FM.step(F, D, DT, inp, env) env.h += dy end
  return F, env, inp
end

-- ① 按住 S T 秒
local function pull(D, m, V, pf, T)
  local F, env, inp = start(D, m, V, pf)
  local v0 = select(2, gamma(F))
  local k, t, aMax = 0, 0, 0
  local qs, vert = {}, nil
  local qMax, qMin = 0, math.huge
  while t < T do
    k = approach(k, 1, DT / RAMP_P)
    inp.sy = k
    local _, dy = FM.step(F, D, DT, inp, env)
    env.h += dy
    t += DT
    local th = pitchOf(F)
    aMax = math.max(aMax, math.abs(F.al))
    local g, Vn = gamma(F)
    if t >= 1 and t <= 3 and th < 80 * RAD and Vn > 0 then   -- 筋斗翻过顶以后不算（俯仰角回落）
      local stallish = F.al > 0.85 * D.aSr
      if not stallish then
        qMax = math.max(qMax, F.q)
        qMin = math.min(qMin, F.q)
      end
    end
    if not vert and th > 70 * RAD then vert = { th = th, g = g, V = Vn, t = t } end
  end
  return { aMax = aMax * DEG, v0 = v0, v1 = select(2, gamma(F)), qMax = qMax * DEG, qMin = qMin * DEG, vert = vert }
end
-- ③ 按住 D：0.2 秒、1.2 秒时的滚转角速度
local function roll(D, m, V)
  local F, env, inp = start(D, m, V, true)
  local k, t, p2, p12 = 0, 0, 0, 0
  while t < 1.25 do
    k = approach(k, 1, DT / RAMP_R)
    inp.sx = k
    local _, dy = FM.step(F, D, DT, inp, env)
    env.h += dy
    t += DT
    if math.abs(t - 0.2) < DT / 2 then p2 = F.p end
    if math.abs(t - 1.2) < DT / 2 then p12 = F.p end
  end
  return p2 * DEG, p12 * DEG
end
-- ⑤ 方向舵：按住 E 1 秒，松手再飞 3 秒（用户 11-30「战斗机 qe 还是会回正」）
local function hdgOf(F)
  local _, _, _, _, _, _, fX, fY, fZ = FM.axes(F)
  return math.atan2(fX, -fZ)
end
local function rudder(D, m, V)
  local F, env, inp = start(D, m, V, true)
  local h0 = hdgOf(F)
  local k, t = 0, 0
  while t < 1 do
    k = approach(k, 1, DT / 0.3)
    inp.sz = k
    local _, dy = FM.step(F, D, DT, inp, env) env.h += dy
    t += DT
  end
  while k > 0 do k = approach(k, 0, DT / 0.05) inp.sz = k local _, dy = FM.step(F, D, DT, inp, env) env.h += dy end
  for _ = 1, 15 do local _, dy = FM.step(F, D, DT, inp, env) env.h += dy end   -- 松手顺着的那一下
  local h1 = hdgOf(F)
  for _ = 1, 180 do local _, dy = FM.step(F, D, DT, inp, env) env.h += dy end
  local h2 = hdgOf(F)
  local function w(a) while a > math.pi do a -= 2 * math.pi end while a < -math.pi do a += 2 * math.pi end return a end
  return math.abs(w(h1 - h0)) * DEG, w(h2 - h1) * DEG * ((w(h1 - h0) >= 0) and 1 or -1), math.abs(F.be) * DEG
end
local function level(D, m, V, pf)
  local F, env, inp = start(D, m, V, pf)
  local h0 = env.h
  for _ = 1, 180 do local _, dy = FM.step(F, D, DT, inp, env) env.h += dy end
  return env.h - h0, select(2, gamma(F))
end

print("型号     速度 | 满杆 4 秒：最大迎角° 机头角速度 °/s 最快 / 最慢 | 机头竖起时 俯仰 / 航迹° 速度 | 掉速 开 / 关 | 滚转 0.2 / 1.2 秒 °/s")
for _, id in ipairs(ids) do
  local D = FM.get(id)
  if D then
    local m = D.m0 + 0.5 * D.fi + 320
    for _, V in ipairs({ 150, 220 }) do
      local on, off = pull(D, m, V, true, 4), pull(D, m, V, false, 4)
      local p2, p12 = roll(D, m, V)
      local vt = on.vert
      print(string.format("%-7s %4d | %5.1f   %5.1f / %5.1f | %s | %4.0f / %4.0f | %5.0f / %5.0f", id, V, on.aMax, on.qMax, on.qMin,
        vt and string.format("%5.1f / %5.1f %4.0f", vt.th * DEG, vt.g * DEG, vt.V) or "  没竖起来       ", on.v1, off.v1, p2, p12))
      local tag = string.format("%s %d m/s：", id, V)
      check(on.aMax < 12, tag .. string.format("拉杆时机头和航迹最多差 %.1f°（该 12° 以内）", on.aMax))
      if on.qMax > 0 and on.qMin < math.huge then
        check(on.qMin >= on.qMax * 0.55, tag .. string.format("机头越抬越慢：最快 %.1f°/s、最慢 %.1f°/s（不该低于 55%%）", on.qMax, on.qMin))
      end
      if vt then
        check(vt.th - vt.g < 15 * RAD, tag .. string.format("机头竖起来（%.0f°）时航迹才 %.0f°：飞机还在往前飞", vt.th * DEG, vt.g * DEG))
      end
      check(on.v1 < on.v0 * 0.9, tag .. string.format("拉得猛要掉速：%.0f → %.0f（原来的物理 → %.0f）", on.v0, on.v1, off.v1))
      if D.pmax >= 150 then
        check(p2 < p12 * 0.4 and p12 > 80, tag .. string.format("滚转要有个滚起来的过程：0.2 秒 %.0f°/s、1.2 秒 %.0f°/s", p2, p12))
      end
      local turned, back, beEnd = rudder(D, m, V)
      check(turned > 6 and back > -3 and beEnd < 2, tag .. string.format("按住 E 一秒机头转 %.0f°，松手 3 秒往回摆 %.1f°（该 3° 以内）、侧滑剩 %.1f°", turned, -back, beEnd))
      local dh1, v1 = level(D, m, V, true)
      local dh0, v0 = level(D, m, V, false)
      check(math.abs(dh1 - dh0) < 5 and math.abs(v1 - v0) < 2, tag .. string.format("平飞不受影响（高度差 %.1f 米、速度差 %.1f）", dh1 - dh0, v1 - v0))
    end
  end
end
print(bad == 0 and "全部通过" or ("不对 " .. bad .. " 处"))
process.exit(bad == 0 and 0 or 1)

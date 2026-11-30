--!nocheck
-- 往哪拉往哪飞（用户 11-30「飞机不要出现我突然往上拉，飞机还在往前飞——我往哪拉它就得往哪飞；可以因为我拉减速，但是不可以还在往原来的方向飞」）：
--   lune run tools/test/pullpath.luau [型号…]
--   只跑飞行模型（键盘喂杆：0.25 秒推满），平飞起步按住 S 1.5 秒，同一架飞机「航迹跟机头」开（玩家）/ 关（原来的物理）各飞一次：
--   ① 开着的：拉杆过程中机头和航迹最多差（迎角）比关着的小一截，1.5 秒时航迹抬起来的角度比关着的多
--   ② 拉得猛要掉速：开着的掉速不少于关着的（拉杆转弯的代价）
--   ③ 平飞、小机动不受影响：不拉杆平飞 3 秒，开 / 关的高度、速度差不多（迎角 8° 以内不帮）
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local FM = luau.load(fs.readFile("src/ReplicatedStorage/FlightModel.lua"), { debugName = "FlightModel" })()
local RAD, DEG = math.pi / 180, 180 / math.pi
local DT = 1 / 60

local ids = {}
for i = 1, #process.args do table.insert(ids, process.args[i]) end
if #ids == 0 then ids = { "f16", "su27", "j20", "j10", "j6", "a10c", "mig29" } end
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
local function gamma(F)   -- 航迹角
  local V = math.sqrt(F.vx * F.vx + F.vy * F.vy + F.vz * F.vz)
  return math.asin(math.clamp(F.vy / math.max(V, 1), -1, 1)), V
end

local function run(D, m, V, pf, pull, T)
  local h = 2000
  local a = FM.trimLevel(D, m, V, (FM.atmo(h)))
  local c, s = math.cos(a), math.sin(a)
  local F = FM.new(D, { 1, 0, 0, 0, c, -s, 0, s, c }, 0, 0, -V, 100)
  local env = { m = m, h = h, pathFollow = pf }
  local inp = { mode = "stick", sx = 0, sy = 0, sz = 0, thr = 100, lin = true, guard = true }
  for _ = 1, 60 do local _, dy = FM.step(F, D, DT, inp, env) env.h += dy end
  local g0, v0, h0 = gamma(F)
  h0 = env.h
  local k, t, aMax = 0, 0, 0
  while t < T do
    if pull then k = approach(k, 1, DT / 0.25) end
    inp.sy = k
    local _, dy = FM.step(F, D, DT, inp, env)
    env.h += dy
    t += DT
    aMax = math.max(aMax, math.abs(F.al))
  end
  local g1, v1 = gamma(F)
  return { aMax = aMax * DEG, dg = (g1 - g0) * DEG, v0 = v0, v1 = v1, dh = env.h - h0 }
end

print("型号     速度 | 开/关 最大迎角° | 航迹抬起° | 速度 m/s")
for _, id in ipairs(ids) do
  local D = FM.get(id)
  if D then
    local m = D.m0 + 0.5 * D.fi + 320
    for _, V in ipairs({ 140, 200 }) do
      local on, off = run(D, m, V, true, true, 1.5), run(D, m, V, false, true, 1.5)
      print(string.format("%-7s %4d | %5.1f / %5.1f | %5.1f / %5.1f | %4.0f→%4.0f / %4.0f→%4.0f", id, V, on.aMax, off.aMax, on.dg, off.dg, on.v0, on.v1, off.v0, off.v1))
      local tag = string.format("%s %d m/s：", id, V)
      if off.aMax > 14 then   -- 拉得动的（迎角原来到 14° 以上）才查：小迎角本来就不帮
        check(on.aMax < off.aMax - 2, tag .. string.format("拉杆时机头和航迹最多差 %.1f°（原来 %.1f°，该小一截）", on.aMax, off.aMax))
        check(on.dg > off.dg + 3, tag .. string.format("航迹抬起 %.1f°（原来 %.1f°，该多）", on.dg, off.dg))
      end
      check(on.v1 <= off.v1 + 2, tag .. string.format("拉得猛要掉速：%.0f（原来 %.0f）", on.v1, off.v1))
      local lv1, lv0 = run(D, m, V, true, false, 3), run(D, m, V, false, false, 3)
      check(math.abs(lv1.dh - lv0.dh) < 3 and math.abs(lv1.v1 - lv0.v1) < 2, tag .. string.format("平飞不受影响（高度差 %.1f 米、速度差 %.1f）", lv1.dh - lv0.dh, lv1.v1 - lv0.v1))
    end
  end
end
print(bad == 0 and "全部通过" or ("不对 " .. bad .. " 处"))
process.exit(bad == 0 and 0 or 1)

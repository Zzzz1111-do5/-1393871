--!nocheck
-- 飞机不回正（用户 11-30「飞机不管在什么角度 做任何动作都不要回正」）：lune run tools/test/norecenter.luau [型号…]
--   只跑飞行模型（同 kbfeel.luau 的键盘喂杆：按住匀速推、0.25 秒满杆，松开 0.05 秒回中），中速平飞起步，各科目松杆后再飞 6 秒，量姿态往回走了多少：
--   ① 压坡度到 45° / 80° / 135° / 倒飞（180°）松手：坡度往「摆平」那边走了几度（往 0° 走为正）——该 3° 以内
--   ② 抬头到 30° 松手：俯仰往回落几度——机头往下掉只能是没速度了托不住（重力），不是飞控拽回去：按「掉了多少速」放宽
--   ③ 坡度 60° 再抬头 20° 松手：坡度不回、俯仰 10° 以内（电传 55°～85° 坡度渐渐放手姿态保持）
--   机械操纵的老飞机没有姿态保持（按自己的稳定性），不查俯仰；坡度照查
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local FM = luau.load(fs.readFile(process.env.FM_PATH or "src/ReplicatedStorage/FlightModel.lua"), { debugName = "FlightModel" })()
local RAD, DEG = math.pi / 180, 180 / math.pi
local DT = 1 / 60

local ids = {}
for i = 1, #process.args do table.insert(ids, process.args[i]) end
if #ids == 0 then ids = { "f16", "su27", "j20", "j10", "j6", "a10c", "h6k", "f14" } end

local bad = 0
local function check(ok, msg)
  if not ok then
    bad += 1
    print("    ✗ " .. msg)
  end
end
local function bankOf(F)
  local rX, rY, rZ, uX, uY = FM.axes(F)
  return math.atan2(-rY, uY)
end
local function pitchOf(F)
  local _, _, _, _, _, _, fX, fY = FM.axes(F)
  return math.asin(math.clamp(fY, -1, 1))
end
local function wrap(a)
  while a > math.pi do a -= 2 * math.pi end
  while a < -math.pi do a += 2 * math.pi end
  return a
end
local function approach(cur, want, step)
  if cur < want then return math.min(want, cur + step) end
  return math.max(want, cur - step)
end

-- 起步：平飞 V；先按住 D 滚到 bank（度），再按住 S 抬到 pitch（度），松手飞 after 秒
local function run(D, m, V, bankT, pitchT, after)
  local h = 3000
  local a = FM.trimLevel(D, m, V, (FM.atmo(h)))
  local c, s = math.cos(a), math.sin(a)
  local F = FM.new(D, { 1, 0, 0, 0, c, -s, 0, s, c }, 0, 0, -V, 100)
  local env = { m = m, h = h, pathFollow = true }   -- 玩家的飞机（Fly.lua）：拉杆要俯仰角速度、航迹跟机头
  local inp = { mode = "stick", sx = 0, sy = 0, sz = 0, thr = 100, lin = true, level = true }
  local function step() local _, dy = FM.step(F, D, DT, inp, env) env.h += dy end
  for _ = 1, 90 do step() end
  local kx, ky = 0, 0
  -- 滚到坡度
  if bankT ~= 0 then
    local t = 0
    while t < 8 do
      local b = bankOf(F) * DEG
      local remain = (bankT >= 180) and (180 - math.abs(b)) * ((b < 0 and math.abs(b) > 90) and -1 or 1) or (bankT - b)
      if bankT >= 180 and b < 0 and math.abs(b) > 150 then remain = 0 end
      if remain <= math.max(2, math.abs(F.p) * DEG * 0.3) then break end   -- 松手以后还会顺着滚一段（滚转刹车、0.7 秒的杆量回中）
      kx = approach(kx, 1, DT / 0.25)
      inp.sx, inp.level = kx, false
      step()
      t += DT
    end
  end
  while math.abs(kx) > 0 do kx = approach(kx, 0, DT / 0.05) inp.sx = kx inp.level = kx == 0 step() end
  -- 抬头
  if pitchT ~= 0 then
    local t = 0
    while t < 8 and pitchOf(F) * DEG < pitchT - math.max(2, F.q * DEG * 0.15) do
      ky = approach(ky, 1, DT / 0.25)
      inp.sy = ky
      step()
      t += DT
    end
  end
  while math.abs(ky) > 0 do ky = approach(ky, 0, DT / 0.05) inp.sy = ky step() end
  -- 松手
  for _ = 1, 30 do step() end   -- 半秒：松手时顺着冲的那一段不算
  local b0, p0, v0 = bankOf(F), pitchOf(F), F.Va
  local bMin, bMax = b0, b0
  local t = 0
  while t < after do
    step()
    t += DT
  end
  return { b0 = b0 * DEG, p0 = p0 * DEG, b1 = bankOf(F) * DEG, p1 = pitchOf(F) * DEG, v0 = v0, v1 = F.Va }
end

print("型号      速度 | 科目              | 松手时 坡度 / 俯仰 → 6 秒后 坡度 / 俯仰 | 往回走 坡度° 俯仰°")
for _, id in ipairs(ids) do
  local D = FM.get(id)
  if D then
    local m = D.m0 + 0.5 * D.fi + 320
    local V = D.vne * 0.5
    local cases = {
      { "坡度 45°", 45, 0 }, { "坡度 80°", 80, 0 }, { "坡度 135°", 135, 0 }, { "倒飞", 180, 0 },
      { "抬头 30°", 0, 30 }, { "坡度 60° + 抬头 20°", 60, 20 },
    }
    for _, cs in ipairs(cases) do
      local r = run(D, m, V, cs[2], cs[3], 6)
      -- 坡度往摆平那边走了多少：|坡度| 变小为正（倒飞：离 180° 越来越远为正）
      local back
      if cs[2] >= 135 then back = math.abs(wrap((r.b1 - r.b0) * RAD)) * DEG * ((math.abs(r.b1) < math.abs(r.b0)) and 1 or -1)
      else back = math.abs(r.b0) - math.abs(r.b1) end
      local pBack = r.p0 - r.p1
      print(string.format("%-8s %5.0f | %-18s | %6.1f / %5.1f → %6.1f / %5.1f | %6.1f  %6.1f", id, V, cs[1], r.b0, r.p0, r.b1, r.p1, back, pBack))
      -- 大坡度里机头往下掉（重力）时，欧拉坡度角跟着几何上变一点（滚转角速度是零）：80° 那档放到 4°
      check(back <= ((cs[2] >= 70 and cs[2] < 135) and 4 or 3), string.format("%s %s：坡度往回走了 %.1f°", id, cs[1], back))
      -- 俯仰：坡度 50° 以内电传保持俯仰角（3.5° 以内）；55°～85° 渐渐放手，60° 那档松一点（10° 以内）；再大的坡度、倒飞升力不朝上，
      --   机头往下掉是重力，不查。机械操纵的老飞机（歼-6、A-10……）没有姿态保持，按自己的稳定性飞，照真机，不查俯仰
      local lost = math.max(0, (r.v0 - r.v1) / r.v0)
      local lim = (cs[2] <= 50) and 3.5 or ((cs[2] <= 65) and 10 or nil)
      if lim and D.fcs ~= "mech" then
        check(pBack <= lim + 40 * lost, string.format("%s %s：俯仰往回落了 %.1f°（掉速 %.0f%%，该 %.1f° 以内）", id, cs[1], pBack, lost * 100, lim))
      end
    end
  end
end
print(bad == 0 and "全部通过" or ("不对 " .. bad .. " 处"))
process.exit(bad == 0 and 0 or 1)

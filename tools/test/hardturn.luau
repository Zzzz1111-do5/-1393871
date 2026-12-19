--!nocheck
-- 键盘急转弯稳不稳（只跑飞行模型）：lune run tools/test/hardturn.luau [型号…] [trace]
--   用户 11-28 夜「飞机飞的还是不够稳」「我急转弯的时候 飞机乱摆头」。照 Fly.lua 的键盘喂杆量（按住匀速推、0.25 秒满杆，
--   松开 0.05 秒回中；inp.lin），三个速度（0.35 / 0.5 / 0.65 倍最大允许速度，不低于 1.6 倍失速速度）各飞一遍急转弯：
--   按住 D 压到 75° 坡度松开 → 按住 S 拉满 5 秒（拉到 1.5 秒时按 A 0.4 秒往回修一点坡度）→ 松开再飞 2 秒。量：
--   ① 侧滑：整个过程最大侧滑不超过 4°（机头不左右甩；原来大迎角时绕机体轴滚转，迎角变成侧滑，协调偏航再去追）
--   ② 不来回摆：侧滑、偏航角速度来回过零（幅度 1° / 3°/s 以上才算）不超过 3 次
--   ③ 不进失速：迎角不超过失速迎角（键盘急转弯：教官管着，同战雷；摇杆满杆照旧能拉进失速，见 flight.luau ⑦）
--   ④ 不来回点头：拉住以后过载稳住，过载来回（幅度 0.3 g 以上）不超过 3 次
--   比较改前：FM_PATH=旧的 FlightModel.lua 文件
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local FM = luau.load(fs.readFile(process.env.FM_PATH or "src/ReplicatedStorage/FlightModel.lua"), { debugName = "FlightModel" })()
local RAD, DEG = math.pi / 180, 180 / math.pi

local ids, TRACE = {}, false
for i = 1, #process.args do
  local a = process.args[i]
  if a == "trace" then TRACE = true else table.insert(ids, a) end
end
if #ids == 0 then
  for id in pairs(FM.AC) do table.insert(ids, id) end
  table.sort(ids)
end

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
local function approach(cur, want, step)
  if cur < want then return math.min(want, cur + step) end
  return math.max(want, cur - step)
end
local DT = 1 / 60

-- 来回过零几次（幅度 amp 以上才算一次）
local function crossCounter(amp)
  local c = { n = 0, sgn = 0 }
  function c.add(x)
    if math.abs(x) < amp then return end
    local s = (x > 0) and 1 or -1
    if c.sgn ~= 0 and s ~= c.sgn then c.n += 1 end
    c.sgn = s
  end
  return c
end

local function run(D, m, V, trace)
  local h = 1500
  local a = FM.trimLevel(D, m, V, (FM.atmo(h)))
  local c, s = math.cos(a), math.sin(a)
  local F = FM.new(D, { 1, 0, 0, 0, c, -s, 0, s, c }, 0, 0, -V, 100)
  local env = { m = m, h = h }
  local inp = { mode = "stick", sx = 0, sy = 0, sz = 0, thr = 100, lin = true, guard = true }   -- 同 Fly.lua：键盘、教官管着迎角
  for _ = 1, 90 do local _, dy = FM.step(F, D, DT, inp, env) env.h += dy end
  local kx, ky, t = 0, 0, 0
  local r = { beMax = 0, aMax = 0, nMax = 0, stall = 0 }
  local beX, rX, nX = crossCounter(1 * RAD), crossCounter(3 * RAD), crossCounter(0.3)
  local phase = "roll"
  local tPull = nil
  local nRef = nil
  while t < 12 do
    -- 按键：先压 D 到 75°，再拉 S 5 秒（1.5 秒时按 A 0.4 秒），松开再飞 2 秒
    local wantX, wantY = 0, 0
    if phase == "roll" then
      wantX = 1
      if math.abs(bankOf(F)) >= 75 * RAD - math.abs(F.p) * 0.12 then phase = "pull" tPull = t end
    elseif phase == "pull" then
      local u = t - tPull
      wantY = 1
      if u >= 1.5 and u < 1.9 then wantX = -1 end
      if u >= 5 then phase = "after" end
    elseif phase == "after" then
      if t - tPull >= 7 then break end
    end
    kx = (wantX ~= 0) and approach(kx, wantX, DT / 0.25) or approach(kx, 0, DT / 0.05)
    ky = (wantY ~= 0) and approach(ky, wantY, DT / 0.25) or approach(ky, 0, DT / 0.05)
    inp.sx, inp.sy = kx, ky
    local _, dy = FM.step(F, D, DT, inp, env)
    env.h += dy
    t += DT
    if phase ~= "roll" then
      local be = F.be or 0
      r.beMax = math.max(r.beMax, math.abs(be))
      r.aMax = math.max(r.aMax, F.al or 0)
      r.nMax = math.max(r.nMax, F.nz or 0)
      if (F.stallK or 0) > 0.05 then r.stall += DT end
      beX.add(be)
      rX.add((F.r or 0) - (F.p or 0) * math.tan(math.clamp(F.al or 0, -1.2, 1.2)))   -- 去掉绕速度矢量滚转该有的那份（看的是「甩头」）
      local u = t - (tPull or t)
      if phase == "pull" and u > 2.6 and u < 5 then   -- 修完坡度以后拉住：过载该稳住
        nRef = nRef or F.nz
        nX.add((F.nz or 0) - nRef)
      end
    end
    if trace then
      print(string.format("%5.2f %-5s sx %5.2f sy %4.2f | 坡度 %6.1f 迎角 %5.1f 侧滑 %5.1f | p %6.1f q %6.1f r %6.1f °/s | n %4.1f stallK %.2f | 方向舵 %5.1f°/%4.1f° 副翼 %5.1f°",
        t, phase, inp.sx, inp.sy, bankOf(F) * DEG, (F.al or 0) * DEG, (F.be or 0) * DEG, (F.p or 0) * DEG, (F.q or 0) * DEG, (F.r or 0) * DEG, F.nz or 0, F.stallK or 0, (F.dr or 0) * DEG, (D.drr or 0) * DEG, (F.da or 0) * DEG))
    end
  end
  r.beN, r.rN, r.nN = beX.n, rX.n, nX.n
  return r
end

local rows = {}
for _, id in ipairs(ids) do
  local D = FM.get(id)
  if D then
    local m = D.m0 + 0.5 * D.fi + 320   -- 半油、两发近距弹（同 kbfeel）
    local Vs = math.sqrt(2 * m * FM.G / (1.225 * D.S * D.CLm))
    print(string.format("%s（%s）", id, D.fcs or "?"))
    for i, k in ipairs({ 0.35, 0.5, 0.65 }) do
      local V = math.max(D.vne * k, Vs * 1.6)
      local res = run(D, m, V, TRACE and i == tonumber(process.env.TI or "2") and id == ids[1])
      print(string.format("  %4.0f km/h：侧滑最大 %4.1f°、来回 %d 次；甩头来回 %d 次；迎角最大 %4.1f°（失速 %4.1f°）、失速 %.1f 秒；过载最大 %4.1f、来回 %d 次",
        V * 3.6, res.beMax * DEG, res.beN, res.rN, res.aMax * DEG, D.aSr * DEG, res.stall, res.nMax, res.nN))
      local tag = string.format("%s @%.0f km/h", id, V * 3.6)
      check(res.beMax <= 4 * RAD, tag .. string.format("：侧滑 %.1f°（不超过 4°）", res.beMax * DEG))
      check(res.beN <= 3 and res.rN <= 3, tag .. string.format("：机头来回摆（侧滑来回 %d 次、甩头来回 %d 次，不超过 3）", res.beN, res.rN))
      check(res.stall < 0.05, tag .. string.format("：键盘急转弯进了失速（%.1f 秒）", res.stall))
      check(res.nN <= 3, tag .. string.format("：过载来回点头 %d 次（不超过 3）", res.nN))
    end
  end
end
print(bad == 0 and "全部通过" or ("不对的 " .. bad .. " 处"))

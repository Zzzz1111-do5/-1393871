-- 纯键盘追尾镜头的「跷跷板」（只跑飞行模型 + 镜头的算法，几秒出结果）：lune run tools/test/camsim.luau [old] [trace]
--   用户 11-29「俯仰给我一种跷跷板的感觉」「我不要回正悄悄板 反而要有点刹不住的感觉」「还是会啊」：飞行模型松手已经保持俯仰角了，
--   画面里还是一上一下——原来的镜头一阶平滑慢半拍追机头（最多差 7°）、位置的弹簧慢（7/s）、按过载往反方向甩开：
--   机头停住以后镜头还在往上追，画面里的机头、机头标记往回摆。这里照 Fly.lua 的镜头算法（noseCam：朝机头 0.1 秒前的方向，最多让 3.5°；
--   位置弹簧 20/s；过载甩开只留前后）把点 S 0.3 秒、再飞 4 秒算一遍，量机头停住以后画面里还摆多少
--   old：按原来的镜头算（对比用，不判对错）；trace：逐帧打印第一个型号 200 米 / 秒那一次
--   改了 Fly.lua 的镜头（找「noseCam」「位置的弹簧」「只留前后」）要同步改这里
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local FM = luau.load(fs.readFile("src/ReplicatedStorage/FlightModel.lua"), { debugName = "FlightModel" })()
local M = 2.8
local DEG, RAD = 180 / math.pi, math.pi / 180
local DT = 1 / 60
local mode, TRACE = "new", false
for _, a in ipairs(process.args) do
  if a == "old" then mode = "old" elseif a == "trace" then TRACE = true end
end
local bad = 0
local function check(ok, msg)
  if not ok then bad += 1 print("    ✗ " .. msg) end
end
local ids = { "j20", "j11", "su35", "f16" }
local function v3(x, y, z) return { x, y, z } end
local function add(a, b) return v3(a[1] + b[1], a[2] + b[2], a[3] + b[3]) end
local function sub(a, b) return v3(a[1] - b[1], a[2] - b[2], a[3] - b[3]) end
local function mul(a, k) return v3(a[1] * k, a[2] * k, a[3] * k) end
local function dot(a, b) return a[1] * b[1] + a[2] * b[2] + a[3] * b[3] end
local function len(a) return math.sqrt(dot(a, a)) end
local function unit(a) local l = len(a) return (l > 1e-9) and mul(a, 1 / l) or a end
local function lerp(a, b, k) return add(a, mul(sub(b, a), k)) end
local function cross(a, b) return v3(a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1]) end
local function pitchOf(v) return math.asin(math.clamp(v[2] / len(v), -1, 1)) end
local function look(F)   -- 机头方向（Roblox：−Z 朝前）
  local w, x, y, z = F.qw, F.qx, F.qy, F.qz
  -- 旋转矩阵第三列取负
  return v3(-(2 * (x * z + w * y)), -(2 * (y * z - w * x)), -(1 - 2 * (x * x + y * y)))
end
local function upv(F)
  local w, x, y, z = F.qw, F.qx, F.qy, F.qz
  return v3(2 * (x * y - w * z), 1 - 2 * (x * x + z * z), 2 * (y * z + w * x))
end
for _, id in ipairs(ids) do
  local D = FM.get(id)
  local m = D.m0 + 0.5 * D.fi + 320
  for _, V in ipairs({ 140, 200, 260 }) do
    local h = 1000
    local a = FM.trimLevel(D, m, V, (FM.atmo(h)))
    local c, s = math.cos(a), math.sin(a)
    local F = FM.new(D, { 1, 0, 0, 0, c, -s, 0, s, c }, 0, 0, -V, 100)
    local env = { m = m, h = h }
    local inp = { mode = "stick", sx = 0, sy = 0, sz = 0, thr = 100, lin = true, guard = true }
    for _ = 1, 90 do local _, dy = FM.step(F, D, DT, inp, env) env.h += dy end
    local back, hgt = 41, 6   -- 歼-20 的镜头后拉 41 格、高 d.H*0.45+2.5
    local pos = v3(0, 0, 0)
    local camF, camOff, camPush, vel0, accV = nil, nil, nil, nil, nil
    local k, t = 0, 0
    local th0 = pitchOf(look(F))
    local rows = {}
    local noseRelPk, noseRelEnd, posRelPk, posRelEnd = -1e9, 0, -1e9, 0
    local scrPk, scrEnd = -1e9, 0
    local stopT, nr0, sc0, pr0, lastTh = nil, 0, 0, 0, nil
    local swN, swS, swP = 0, 0, 0
    while t < 4.0 do
      local want = (t < 0.3 - 1e-9) and 1 or 0
      if want ~= 0 then k = math.min(1, k + DT / 0.25) else k = math.max(0, k - DT / 0.05) end
      inp.sy = k
      local dx, dy, dz = FM.step(F, D, DT, inp, env)
      env.h += dy
      t += DT
      pos = add(pos, mul(v3(dx, dy, dz), M))
      local vel = mul(v3(F.vx, F.vy, F.vz), M)
      if vel0 then
        local acc = mul(sub(vel, vel0), 1 / DT)
        accV = accV and lerp(accV, acc, math.min(1, DT * 6)) or acc
      end
      vel0 = vel
      local nose = look(F)
      -- jetCamBasis：地平线水平（kw = 1）
      local upW = v3(0, 1, 0)
      local rt = unit(cross(nose, upW))
      local upC = unit(cross(rt, nose))
      local fwd = nose
      if mode == "old" then
        local cf2 = nose
        if camF and dot(camF, nose) > 0.5 then
          cf2 = unit(lerp(camF, nose, 1 - math.exp(-DT * 4.5)))
          local MAXA = 7 * RAD
          local ang = math.acos(math.clamp(dot(cf2, nose), -1, 1))
          if ang > MAXA then cf2 = unit(lerp(nose, cf2, MAXA / ang)) end
        end
        camF = cf2
        fwd = cf2
      elseif mode == "new" then
        local K, MAXA = 0.1, 3.5 * RAD
        local rtB = upv(F)
        rtB = unit(cross(nose, rtB))   -- 机身右
        local upB = unit(cross(rtB, nose))
        local lagV = add(mul(upB, F.q * K), mul(rtB, F.r * K))
        local la = len(lagV)
        if la > MAXA then lagV = mul(lagV, MAXA / la) end
        fwd = unit(sub(nose, lagV))
      end
      local wantOff = add(mul(fwd, -back), mul(upC, hgt))
      camOff = camOff and lerp(camOff, wantOff, 1 - math.exp(-DT * ((mode == "old") and 7 or 20))) or wantOff
      local push = mul(accV or v3(0, 0, 0), -0.014)
      if mode == "new" then push = mul(fwd, dot(push, fwd)) end   -- 只留前后（加速往后退一点），不按升力方向甩
      if len(push) > 5 then push = mul(unit(push), 5) end
      camPush = camPush and lerp(camPush, push, 1 - math.exp(-DT * 4)) or push
      local camPos = add(add(pos, camOff), camPush)
      local camLook = unit(sub(add(pos, mul(fwd, 300)), camPos))
      -- 画面里：机头比镜头往上翘几度、飞机在画面正中往上 / 下几度
      local noseRel = (pitchOf(nose) - pitchOf(camLook)) * DEG
      local toPlane = unit(sub(pos, camPos))
      local posRel = (pitchOf(toPlane) - pitchOf(camLook)) * DEG
      -- 画面上机头那个「+」（机头前方 300 格）离屏幕正中几度
      local toNoseMark = unit(sub(add(pos, mul(nose, 300)), camPos))
      local scr = (pitchOf(toNoseMark) - pitchOf(camLook)) * DEG
      local thd = (pitchOf(nose) - (lastTh or pitchOf(nose))) / DT
      lastTh = pitchOf(nose)
      if t > 0.35 and not stopT and math.abs(thd) < 1 * RAD then stopT, nr0, sc0, pr0 = t, noseRel, scr, posRel end
      if stopT then
        swN = math.max(swN, math.abs(noseRel - nr0))
        swS = math.max(swS, math.abs(scr - sc0))
        swP = math.max(swP, math.abs(posRel - pr0))
      end
      if t > 0.3 then
        noseRelPk = math.max(noseRelPk, noseRel)
        posRelPk = math.max(posRelPk, posRel)
        scrPk = math.max(scrPk, scr)
      end
      noseRelEnd, posRelEnd, scrEnd = noseRel, posRel, scr
      if TRACE and id == ids[1] and V == 200 and math.floor(t / DT + 0.5) % 6 == 0 then
        print(string.format("   t %.2f  俯仰 %5.1f°  机头相对镜头 %5.2f°  飞机在画面里 %5.2f°  机头标记离正中 %5.2f°", t, (pitchOf(nose) - th0) * DEG, noseRel, posRel, scr))
      end
    end
    print(string.format("%-5s %3d m/s [%s] 标记离正中最多 %4.2f°；机头停住（%.2f 秒）以后画面里还摆：机头 %4.2f°、标记 %4.2f°、飞机位置 %4.2f°",
      id, V, mode, scrPk, stopT or -1, swN, swS, swP))
    if mode == "new" then
      local tag = string.format("%s %d m/s：", id, V)
      check(stopT ~= nil and math.max(swN, swS, swP) <= 0.3, tag .. string.format("机头停住以后画面里还摆 %.2f°（该 0.3° 以内：不跷跷板）", math.max(swN, swS, swP)))
      check(scrPk >= 1 and scrPk <= 4, tag .. string.format("拉杆时机头标记离正中最多 %.2f°（该 1°～4°：有一点慢半拍的动感，不乱跑）", scrPk))
    end
  end
end
if mode == "new" then
  print(bad == 0 and "全部通过" or ("不对 " .. bad .. " 处"))
  if bad > 0 then process.exit(1) end
end

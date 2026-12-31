--!nocheck
-- 过失速机动、方向舵侧滑、尾冲（src/ReplicatedStorage/FlightModel.lua；用户待办「飞控放开机动：大迎角、失速后、推力矢量、方向舵侧滑、尾冲」）
--   lune run tools/test/poststall.luau
--   ① 苏-57（推力矢量）解除迎角限制拉满杆：迎角过 75°（眼镜蛇），松杆 4 秒内回到 30° 以内，高度变化不大
--   ② 不解除限制：迎角不超过限制几度
--   ③ 歼-11（苏-27 布局，没有推力矢量）解除限制：迎角过 55°，能改出
--   ④ F-16 解除限制：能拉过平时的 25° 限制
--   ⑤ 苏-57 低速一直拉杆：原地翻一整圈（库尔比特，俯仰转过 330° 以上），松杆能改出
--   ⑥ F-16 满右舵：侧滑 6° 以上、坡度不大；松舵侧滑回零
--   ⑦ 尾冲：F-16 机头朝上、油门收小一直爬到没速度——先机尾朝下往后滑，然后机头甩下去；一直不出 NaN、角速度不发散
--   过失速惯性（用户 12-01「稍微加一点点飞行惯性只针对超机动动作」，FlightModel PS_Q）：同一架飞机、同样的输入，跟把惯性关掉（psq = psr = 0）的比
--   ⑧ 迎角在平时的限制以内一点不变：不解除限制的键盘乱打杆（拉满、推、滚、蹬舵）、解除限制但只轻拉——两次的轨迹逐帧一模一样，惯性一直没进来
--   ⑨ 过了限制才有：解除限制拉到迎角过限制 15° 松杆——机头多冲 2° 以上、反向不更早（「机头带着劲」）
--   ⑩ 按型号：推力矢量的轻（苏-57 俯仰、偏航都只加一成半，F-22 俯仰一成半、偏航照常三成，没有推力矢量的三成）
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local FM = luau.load(fs.readFile("src/ReplicatedStorage/FlightModel.lua"), { debugName = "FlightModel" })()
local DEG, RAD = 180 / math.pi, math.pi / 180

local bad = 0
local function check(ok, msg)
  print((ok and "  通过 " or "  不对 ") .. msg)
  if not ok then bad += 1 end
end
local function mass(D) return D.m0 + 0.5 * D.fi + 300 end
local function finite(F)
  for _, k in ipairs({ "vx", "vy", "vz", "p", "q", "r", "qw", "qx", "qy", "qz" }) do
    local v = F[k]
    if v ~= v or v == math.huge or v == -math.huge then return false end
  end
  return true
end
local LEVEL = { 1, 0, 0, 0, 1, 0, 0, 0, 1 }   -- 机头朝 −Z、平飞
local UP = { 1, 0, 0, 0, 0, -1, 0, 1, 0 }     -- 机头朝上（绕 X 转 90°）
-- 飞 T 秒，每 1/60 秒一帧；inpF(t) 给这一帧的输入；返回统计
local function fly(F, D, T, inpF, h0, each)
  local env = { m = mass(D), h = h0 }
  local st = { aMax = -1e9, aMin = 1e9, vMin = 1e9, hMin = h0, hMax = h0, pitchSum = 0, wMax = 0, ok = true }
  local t, dt, h = 0, 1 / 60, h0
  while t < T do
    local inp = inpF(t)
    local _, dy = FM.step(F, D, dt, inp, env)
    h += dy
    env.h = h
    t += dt
    if not finite(F) then st.ok = false break end
    local a = F.al * DEG
    st.aMax, st.aMin = math.max(st.aMax, a), math.min(st.aMin, a)
    local V = math.sqrt(F.vx * F.vx + F.vy * F.vy + F.vz * F.vz)
    st.vMin = math.min(st.vMin, V)
    st.hMin, st.hMax = math.min(st.hMin, h), math.max(st.hMax, h)
    st.pitchSum += F.q * dt
    st.wMax = math.max(st.wMax, math.abs(F.p), math.abs(F.q), math.abs(F.r))
    if each then each(t, F, h, st) end
  end
  st.h, st.a = h, F.al * DEG
  return st
end
local function stick(sy, sx, sz, thr, ovr) return { mode = "stick", sx = sx or 0, sy = sy or 0, sz = sz or 0, thr = thr or 100, ovr = ovr } end

print("① 苏-57 眼镜蛇（解除迎角限制）")
do
  local D = FM.get("su57")
  local F = FM.new(D, LEVEL, 0, 0, -115, 100)
  local s = fly(F, D, 1.8, function() return stick(1, 0, 0, 100, true) end, 3000)
  local aPeak = s.aMax
  local s2 = fly(F, D, 4, function() return stick(0, 0, 0, 100, true) end, s.h)
  check(s.ok and s2.ok, "不出 NaN")
  check(aPeak > 75, string.format("迎角最大 %.0f°（> 75°）", aPeak))
  check(math.abs(s2.a) < 30, string.format("松杆 4 秒后迎角 %.0f°（< 30°）", s2.a))
  check(math.abs(s2.h - 3000) < 300, string.format("高度变化 %.0f 米", s2.h - 3000))
  print(string.format("    速度最低 %.0f 米 / 秒", math.min(s.vMin, s2.vMin)))
end

print("② 苏-57 不解除限制")
do
  local D = FM.get("su57")
  local F = FM.new(D, LEVEL, 0, 0, -115, 100)
  local s = fly(F, D, 3, function() return stick(1, 0, 0, 100, false) end, 3000)
  check(s.ok and s.aMax < (D.aL or D.aS) + 5, string.format("迎角最大 %.0f°（限制 %d°）", s.aMax, D.aL or D.aS))
end

print("③ 歼-11 眼镜蛇（没有推力矢量）")
do
  local D = FM.get("j11")
  local F = FM.new(D, LEVEL, 0, 0, -115, 100)
  local s = fly(F, D, 2.2, function() return stick(1, 0, 0, 100, true) end, 3000)
  local s2 = fly(F, D, 5, function() return stick(0, 0, 0, 100, true) end, s.h)
  check(s.ok and s2.ok, "不出 NaN")
  check(s.aMax > 55, string.format("迎角最大 %.0f°（> 55°）", s.aMax))
  check(math.abs(s2.a) < 35, string.format("松杆 5 秒后迎角 %.0f°", s2.a))
end

print("④ F-16 解除限制")
do
  local D = FM.get("f16")
  local F = FM.new(D, LEVEL, 0, 0, -120, 100)
  local s = fly(F, D, 2.5, function() return stick(1, 0, 0, 100, true) end, 3000)
  local s2 = fly(F, D, 5, function() return stick(0, 0, 0, 100, true) end, s.h)
  check(s.ok and s2.ok, "不出 NaN")
  check(s.aMax > (D.aL or 25) + 8, string.format("迎角最大 %.0f°（平时限制 %d°）", s.aMax, D.aL or 25))
  check(math.abs(s2.a) < 35, string.format("松杆 5 秒后迎角 %.0f°", s2.a))
end

print("⑤ 苏-57 库尔比特（低速一直拉着）")
do
  local D = FM.get("su57")
  local F = FM.new(D, LEVEL, 0, 0, -75, 130)
  local s = fly(F, D, 5.5, function() return stick(1, 0, 0, 130, true) end, 3000)
  local s2 = fly(F, D, 6, function() return stick(0, 0, 0, 130, true) end, s.h)
  check(s.ok and s2.ok, "不出 NaN")
  check(s.pitchSum * DEG > 330, string.format("俯仰一共转了 %.0f°（> 330°）", s.pitchSum * DEG))
  check(math.abs(s2.a) < 40, string.format("松杆 6 秒后迎角 %.0f°", s2.a))
  check(s.wMax < 6 and s2.wMax < 6, string.format("角速度最大 %.1f rad/s", math.max(s.wMax, s2.wMax)))
end

print("⑥ F-16 方向舵侧滑")
do
  local D = FM.get("f16")
  local F = FM.new(D, LEVEL, 0, 0, -160, 90)
  local s = fly(F, D, 3, function() return stick(0, 0, 1, 90, false) end, 2000)
  local be = F.be * DEG
  local phi = (F.phi or 0) * DEG
  check(s.ok and math.abs(be) > 6, string.format("满右舵侧滑 %.1f°（> 6°）", be))
  check(be < 0, "踩右舵机头偏右（侧滑角为负）")
  check(math.abs(phi) < 20, string.format("坡度 %.0f°（< 20°）", phi))
  fly(F, D, 2.5, function() return stick(0, 0, 0, 90, false) end, s.h)
  check(math.abs(F.be * DEG) < 1.5, string.format("松舵 2.5 秒后侧滑 %.1f°", F.be * DEG))
end

print("⑦ 尾冲")
do
  local D = FM.get("f16")
  local F = FM.new(D, UP, 0, 90, 0, 30)
  local slid, whip = false, false
  local s = fly(F, D, 22, function() return stick(0, 0, 0, 30, false) end, 3000, function(t, F2, h, st)
    local _, _, _, _, _, _, fX, fY, fZ = FM.axes(F2)
    if fY > 0.7 and F2.vy < -5 then slid = true end    -- 机头还朝上、往下掉：机尾朝下往后滑
    if slid and fY < 0 then whip = true end             -- 之后机头甩到地平线以下
  end)
  check(s.ok, "不出 NaN")
  check(s.vMin < 20, string.format("速度掉到 %.0f 米 / 秒", s.vMin))
  check(slid, "机尾朝下往后滑")
  check(whip, "然后机头甩下去")
  check(s.wMax < 6, string.format("角速度最大 %.1f rad/s（不发散）", s.wMax))
end

-- 把过失速惯性关掉的一份（同一架飞机）：psq / psr 写 0（F-14 变后掠的那张表按 psq 重算，所以源头也写 0）、key 另起（后掠缓存分开）
local function noInertia(D)
  return setmetatable({ psq = 0, psr = 0, psqK = 0, psrK = 0, key = D.key .. "#无惯性" }, { __index = D })
end
-- 平时守的迎角（同 FlightModel：电传按迎角限制，增稳 / 机械按失速迎角九成四）
local function aNorm(D) return (D.fcs == "fbw") and (D.aLr or D.aSr * 0.92) or D.aSr * 0.94 end

print("⑧ 过失速惯性：迎角在平时的限制以内一点不变")
do
  -- 一段输入（每 1/60 秒一帧）：拉满 1 秒、松、推半杆、压满杆滚、蹬满舵；ovr 时只轻拉
  local function seq(i, ovr)
    if ovr then
      return { mode = "stick", sx = (i > 150 and i < 200) and 1 or 0, sy = (i < 90) and 0.3 or ((i < 130) and 0 or -0.2), sz = (i > 220 and i < 260) and 1 or 0,
        thr = 100, ovr = true, lin = true }
    end
    return { mode = "stick", sx = (i > 150 and i < 200) and 1 or 0, sy = (i < 60) and 1 or ((i < 120) and 0 or ((i < 150) and -0.5 or 0)), sz = (i > 220 and i < 260) and 1 or 0,
      thr = 100, lin = true, guard = true }
  end
  for _, key in ipairs({ "f16", "su57", "j11", "mig29", "f15", "f14" }) do
    local D0 = FM.get(key)
    -- { 解除限制, 速度, 航迹跟机头 }：玩家平常飞（航迹跟机头开着，迎角不大）、不帮航迹的慢速拉满（迎角拉到平时的限制上）、解除限制轻拉
    for _, case in ipairs({ { false, 150, true }, { false, 250, true }, { false, 110, false }, { true, 220, false } }) do
      local ovr, V, pf = case[1], case[2], case[3]
      local function run(D)
        math.randomseed(11)
        local F = FM.new(D, LEVEL, 0, 0, -V, 100)
        local env = { m = mass(D0), h = 3000, pathFollow = pf }
        local tr, pswMax, aMax = {}, 0, 0
        for i = 1, 300 do
          FM.step(F, D, 1 / 60, seq(i, ovr), env)
          tr[i] = { F.vx, F.vy, F.vz, F.p, F.q, F.r, F.qw, F.qx }
          pswMax = math.max(pswMax, F.psw or 0)
          aMax = math.max(aMax, math.abs(F.al))
        end
        return tr, pswMax, aMax
      end
      local a, pswA, aMax = run(D0)
      local b = run(noInertia(D0))
      local d = 0
      for i = 1, #a do for k = 1, 8 do d = math.max(d, math.abs(a[i][k] - b[i][k])) end end
      check(d == 0 and pswA == 0, string.format("%s %s %d m/s：迎角最大 %.0f°（平时限制 %.0f°），轨迹差 %.1e、惯性 %.2f", key,
        ovr and "解除限制轻拉" or (pf and "平常飞" or "不解除限制慢速拉满"), V, aMax * DEG, aNorm(D0) * DEG, d, pswA))
    end
  end
end

print("⑨ 过失速惯性：过了限制才有，机头带着劲")
do
  -- 解除限制拉满杆，迎角过平时限制 15° 就松杆：松杆以后机头还往上走多少度、多久反向
  local function rel(D, D0)
    math.randomseed(7)
    local F = FM.new(D, LEVEL, 0, 0, -150, 100)
    local env = { m = mass(D0), h = 3000 }
    local t, dt, th, out = 0, 1 / 60, 0, { psw = 0 }
    local released, tR, thR = false, nil, nil
    while t < 6 do
      if not released and (F.al > aNorm(D0) + 15 * RAD or t > 3) then released, tR, thR = true, t, th end
      local _, dy = FM.step(F, D, dt, stick(released and 0 or 1, 0, 0, 100, true), env)
      env.h += dy
      t += dt
      th += F.q * dt
      out.psw = math.max(out.psw, F.psw or 0)
      if released and not out.tRev and F.q <= 0 then out.tRev, out.extra = t - tR, (th - thR) * DEG end
    end
    return out
  end
  for _, key in ipairs({ "f16", "j20", "j11", "su27", "f15", "mig29", "j10" }) do
    local D0 = FM.get(key)
    local a, b = rel(D0, D0), rel(noInertia(D0), D0)
    check(a.psw > 0.99 and b.extra and a.extra and a.extra >= b.extra + 2 and (a.tRev or 9) >= (b.tRev or 9) - 1e-9,
      string.format("%s：松杆以后机头多冲 %.1f° → %.1f°、%.2f → %.2f 秒反向（惯性加到 %.2f，俯仰惯量 +%.0f%%）", key, b.extra or -1, a.extra or -1,
        b.tRev or -1, a.tRev or -1, a.psw, D0.psqK * 100))
  end
  -- 偏航：解除限制拉到迎角过限制 10°，保持半杆、蹬满右舵——0.3 秒时的偏航角速度起得慢一点
  local function yawKick(D, D0)
    math.randomseed(3)
    local F = FM.new(D, LEVEL, 0, 0, -120, 100)
    local env = { m = mass(D0), h = 3000 }
    local t, dt, tP = 0, 1 / 60, nil
    while t < 4 do
      if not tP and F.al > aNorm(D0) + 10 * RAD then tP = t end
      FM.step(F, D, dt, stick(tP and 0.5 or 1, 0, tP and 1 or 0, 100, true), env)
      t += dt
      if tP and t - tP >= 0.3 then return F.r, F.psw or 0 end
    end
    return 0, 0
  end
  for _, key in ipairs({ "f16", "j11", "f22", "su35" }) do
    local D0 = FM.get(key)
    local ra, pa = yawKick(D0, D0)
    local rb = yawKick(noInertia(D0), D0)
    check(pa > 0.99 and ra > 0 and ra < rb * 0.95, string.format("%s：蹬舵 0.3 秒偏航角速度 %.1f → %.1f°/s（偏航惯量 +%.0f%%）", key, rb * DEG, ra * DEG, D0.psrK * 100))
  end
end

print("⑩ 过失速惯性：按型号，推力矢量的轻")
do
  local s57, f22, s35, f16, j11 = FM.get("su57"), FM.get("f22"), FM.get("su35"), FM.get("f16"), FM.get("j11")
  check(s57.psqK < f16.psqK and s57.psrK < f16.psrK, string.format("苏-57（喷口俯仰 / 偏航 ±16°）俯仰 +%.0f%%、偏航 +%.0f%%，F-16 +%.0f%% / +%.0f%%",
    s57.psqK * 100, s57.psrK * 100, f16.psqK * 100, f16.psrK * 100))
  check(f22.psqK < f16.psqK and math.abs(f22.psrK - f16.psrK) < 1e-9, string.format("F-22（只有俯仰喷口）俯仰 +%.0f%%、偏航 +%.0f%%", f22.psqK * 100, f22.psrK * 100))
  check(s35.psrK > s57.psrK and s35.psrK < f16.psrK, string.format("苏-35S（偏航喷口 8°）偏航 +%.0f%%，在苏-57 和 F-16 之间", s35.psrK * 100))
  check(j11.psqK == f16.psqK, string.format("歼-11B（没有推力矢量）俯仰 +%.0f%%，同 F-16", j11.psqK * 100))
end

print(bad == 0 and "全部通过" or ("不对 " .. bad .. " 处"))

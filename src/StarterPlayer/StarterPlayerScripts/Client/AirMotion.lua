-- 全面大战场 · 客户端飞机外观。这里只改视图 v.c，飞行模型、操纵、网络快照不读这些插值。
-- 这些是画面调校值，非实机测量值。长度、波节间距相对于各自喷口，舵机时间以秒计。
local Motion = {}
local function jet(tone, length, spacing, response, haze)
  return { tone = tone, length = length, spacing = spacing, response = response, haze = haze or 0.42 }
end
local function shaft(response, cone, wash)
  return { response = response, cone = cone, wash = wash }
end
local presets = {
  -- 轴对称、扁口、三发各按原来的几何出口建束。光色从炽白内核过渡到不同混合层。
  j6 = jet("ember", 0.80, 0.93, 0.098, 0.92), j8 = jet("ember", 0.94, 0.98, 0.096, 0.78),
  j10 = jet("pearl", 0.97, 0.97, 0.058), j11 = jet("amber", 1.03, 1.01, 0.079),
  j15t = jet("amber", 1.04, 1.02, 0.081), j16 = jet("pearl", 1.01, 1.01, 0.066),
  j20 = jet("iris", 0.99, 0.97, 0.052), j35 = jet("iris", 0.93, 0.96, 0.054),
  j36 = jet("pearl", 0.81, 0.94, 0.074, 0.24),
  f14 = jet("ember", 1.04, 1.02, 0.087, 0.71), f15 = jet("amber", 1.06, 1.02, 0.071),
  f16 = jet("amber", 1.02, 1.01, 0.056), f22 = jet("pearl", 0.86, 0.96, 0.049, 0.24),
  f35 = jet("iris", 0.94, 1.03, 0.055, 0.31),
  mig29 = jet("ember", 0.91, 0.96, 0.073, 0.86), su27 = jet("amber", 1.04, 1.02, 0.082),
  su35 = jet("pearl", 1.05, 1.01, 0.059), su57 = jet("iris", 0.98, 1.00, 0.053),
  t50 = jet("pearl", 1.00, 1.01, 0.061),
  -- 无加力机型只做淡排气。推进桨使用各自的桨径、桨轴和转速。
  a10c = jet(nil, 0, 0, 0.12, 0.32), su25 = jet(nil, 0, 0, 0.11, 0.82),
  h6k = jet(nil, 0, 0, 0.21, 0.65), b2 = jet(nil, 0, 0, 0.17, 0.13),
  gj11 = jet(nil, 0, 0, 0.093, 0.16), mq9 = { response = 0.134, prop = 34 },
  gj2 = { response = 0.122, prop = 30 },
  -- 旋翼：盘面跟随时间、桨叶锥角幅度、下洗强度。转向、转速、桨数和轴心均来自机模。
  ah1s = shaft(0.100, 0.84, 0.81), ah1w = shaft(0.105, 0.90, 0.89),
  ah64e = shaft(0.112, 1.00, 1.00), ah64dj = shaft(0.112, 1.00, 1.00),
  ch47 = shaft(0.165, 1.18, 1.28), ch47j = shaft(0.165, 1.18, 1.28),
  ka52 = shaft(0.085, 0.61, 1.12), mi24 = shaft(0.137, 1.02, 1.09),
  mi28 = shaft(0.123, 1.04, 1.03), mi8 = shaft(0.153, 1.17, 1.14),
  nh90 = shaft(0.132, 1.06, 1.04), oh1 = shaft(0.080, 0.81, 0.67),
  tiger = shaft(0.093, 0.88, 0.84), uh1n = shaft(0.120, 0.98, 0.91),
  uh60 = shaft(0.129, 1.05, 1.02), uh60ja = shaft(0.129, 1.05, 1.02),
  z20 = shaft(0.118, 1.02, 1.04), z8 = shaft(0.164, 1.16, 1.21),
}
Motion.presets = presets
function Motion.profile(d)
  return presets[d.id] or presets[d.like] or (d.rotor and presets.uh60 or d.ab and presets.f15 or presets.a10c)
end

local clamp, abs, exp = math.clamp, math.abs, math.exp
local function smooth(x)
  x = clamp(x, 0, 1)
  return x * x * (3 - 2 * x)
end
Motion.smooth = smooth

local function settle(q, name, target, dt, tau)
  local old = q[name]
  local value = old and target + (old - target) * exp(-dt / tau) or target
  if abs(target - value) < 0.0005 then value = target end
  q[name] = value
  return value
end
local function actuator(q, name, target, dt, seconds)
  local old = q[name] or target
  local v = old + clamp(target - old, -dt / seconds, dt / seconds)
  q[name] = v
  return smooth(v)
end

function Motion.step(v, dt, own, ground, dead, quality)
  local d, c = v.def, v.c
  local p = Motion.profile(d)
  if not v.airMotion or dt > 0.45 then v.airMotion = {} end
  local q = v.airMotion
  dt = clamp(dt, 0, 0.25)
  local vel = (own and own.vel) or (v.fl and v.fl.vel) or v.vel or Vector3.zero
  local spd = vel.Magnitude
  c.quality = clamp(quality or 1, 0.25, 1)
  c.dead = dead
  -- 侧滑、迎角只带走外层已混合的气体。激波仍锁定在喷口轴线上。
  local norm = math.max(spd, 120)
  c.flowX = settle(q, "flowX", clamp(-vel:Dot(v.cf.RightVector) / norm, -0.42, 0.42), dt, 0.1)
  c.flowY = settle(q, "flowY", clamp(-vel:Dot(v.cf.UpVector) / norm, -0.42, 0.42), dt, 0.1)
  local tau = p.response * (own and 0.73 or 1)
  c.pit = settle(q, "pit", c.pit or 0, dt, tau)
  c.rol = settle(q, "rol", c.rol or 0, dt, tau)
  c.yaw = settle(q, "yaw", c.yaw or 0, dt, tau * 1.16)
  if d.rotor then
    c.col = settle(q, "col", c.col or 0, dt, 0.12)
    local target = c.rpm or 0
    -- 断油后空中可自转，停在地面则逐渐停桨。
    if dead then target = (ground or v.wreck) and 0 or math.min(72, target) end
    c.rpm = settle(q, "rotor", target, dt, dead and 1.18 or 0.09)
    c.door = actuator(q, "door", d.sideDoor and ground and spd < 9 and 1 or 0, dt, 1.32)
    c.ramp = actuator(q, "ramp", d.ramp and ground and spd < 8 and 1 or 0, dt, 2.48)
    return
  end
  if d.id == "f14" then
    -- 本机跟飞行模型的后掠量，旁观时以同一马赫窗口近似；落地或放襟翼回到展翼。
    local target = (own and own.fm and own.fm.sweep) or smooth((spd / (2.8 * 340) - 0.55) / 0.40)
    if ground or (c.flap or 0) > 0.1 then target = 0 end
    local old = q.sweep or target
    c.sweep = old + clamp(target - old, -dt * 0.26, dt * 0.26)
    q.sweep = c.sweep
  end
  c.can = actuator(q, "can", c.can or 0, dt, 1.43)
  c.fold = actuator(q, "fold", c.fold or 0, dt, 4.5)
  c.flap = (own and own.flapK) or actuator(q, "flap", c.flap or 0, dt, 2)
  q.flap = (own and own.flapK) or q.flap
  c.brk = actuator(q, "brake", c.brk or 0, dt, 0.58)
  c.hook = actuator(q, "hook", c.hook or 0, dt, 0.92)
  if not own then c.gear = settle(q, "gear", c.gear or 0, dt, 0.075) else q.gear = c.gear end
  -- 本机读滑行输入。其他飞机由两次朝向估算，不额外发包。
  local demand = 0
  if ground and (c.gear or 0) > 0.98 then
    if own then demand = own.visualSteer or 0
    elseif q.heading and dt > 0 and spd > 1 then
      demand = clamp(-q.heading:Dot(v.cf.RightVector) / (dt * 0.52), -1, 1)
      if vel:Dot(v.cf.LookVector) < 0 then demand = -demand end
    end
  end
  q.heading = v.cf.LookVector
  c.steer = settle(q, "steer", demand * math.rad(28) / (1 + (spd / 46)^2), dt, 0.09)
  -- 喉道调节片有执行机构惯性。燃烧本身仍由原始有效推力决定，熄火绝不延迟。
  c.nozzlePower = settle(q, "nozzle", c.jetPower or c.thr or 0, dt, 0.085)
  c.dryPower = settle(q, "dry", dead and 0 or clamp(c.rpm or c.thr or 0, 0, 100), dt, 0.27)
end

-- 滤掉低帧率的倒转假象。每次实际显示的步长至多是相邻叶片夹角的 40%。
function Motion.spin(cur, rate, blades, dt)
  return ((cur or 0) + math.min(rate * dt, 0.4 * (2 * math.pi / math.max(blades, 1)))) % (math.pi * 2)
end

-- 双旋翼同轴反转与纵列双旋翼的转向由 AirDefs 决定。纵列型在偏航时两盘横向反向倾斜。
function Motion.disk(c, tandem, rear)
  local k = smooth((c.rpm or 0) / 70)
  local rudder = tandem and (rear and -1 or 1) * (c.yaw or 0) * 0.036 or 0
  return CFrame.Angles(-(c.pit or 0) * 0.07 * k, 0, (rudder - (c.rol or 0) * 0.07) * k)
end

return Motion

-- 加力喷流，纯客户端。坐标系跟着喷口走，局部 +Z 朝下游，D 是喷口等效直径。
-- 马赫环是喷流里的驻波。点火前沿向后传播，稳定后只让波节在原位微动。
-- 飞机自身的凝结云和音爆由 Aero 处理，这里只读油门、环境和镜头。
local Lighting = game:GetService("Lighting")
local DayClock = require(game:GetService("ReplicatedStorage"):WaitForChild("DayClock"))
local V, RGB = Vector3.new, Color3.fromRGB
local NK, CK = NumberSequenceKeypoint.new, ColorSequenceKeypoint.new
local sin, exp, floor, clamp = math.sin, math.exp, math.floor, math.clamp
local Motion = require(script.Parent:WaitForChild("AirMotion"))
local AB = {}
-- 喉部、剪切层、尾端、反射光。喷口轮廓和激波仍由原几何决定。
local tones = {
  ember = { RGB(255, 222, 171), RGB(255, 151, 75), RGB(196, 70, 41), RGB(255, 139, 78) },
  amber = { RGB(255, 238, 205), RGB(252, 162, 103), RGB(203, 85, 53), RGB(255, 168, 101) },
  pearl = { RGB(227, 238, 255), RGB(233, 181, 163), RGB(201, 111, 78), RGB(255, 193, 138) },
  iris  = { RGB(215, 223, 255), RGB(182, 161, 224), RGB(209, 125, 106), RGB(225, 183, 192) },
}
local smoke = "rbxasset://textures/particles/smoke_main.dds"
local CELLS, LEVELS = 9, 64
local PEAK, SHOULDER = 0.36, 0.68

local function smooth(v)
  v = clamp(v, 0, 1)
  return v * v * (3 - 2 * v)
end

-- 共享透明度曲线。各段交界的颜色、宽度、透明度相等，亮核前陡后缓。
-- 把大面积的底光留得暗一些，避免夜景泛光吞掉前两颗亮核。
local profiles = {}
for level = 0, LEVELS do
  local a = level / LEVELS
  profiles[level] = {
    NumberSequence.new({ NK(0, 1), NK(0.52, 1 - a * 0.26), NK(1, 1 - a) }),
    NumberSequence.new({ NK(0, 1 - a), NK(0.42, 1 - a * 0.66), NK(1, 1 - a * 0.32) }),
    NumberSequence.new({ NK(0, 1 - a * 0.32), NK(0.46, 1 - a * 0.09), NK(1, 1) }),
    skin = NumberSequence.new({ NK(0, 1), NK(0.12, 1 - a * 0.36), NK(0.46, 1 - a * 0.22), NK(1, 1) }),
    wake = NumberSequence.new({ NK(0, 1), NK(0.16, 1 - a * 0.115), NK(0.53, 1 - a * 0.045), NK(1, 1) }),
    halo = NumberSequence.new({ NK(0, 1), NK(0.2, 1 - 0.04 * a), NK(PEAK, 1 - 0.19 * a),
      NK(0.56, 1 - 0.085 * a), NK(1, 1) }),
    body = NumberSequence.new({ NK(0, 1 - a * 0.48), NK(0.25, 1 - a * 0.33),
      NK(0.64, 1 - a * 0.14), NK(1, 1) }),
    core = NumberSequence.new({ NK(0, 1 - a * 0.74), NK(0.38, 1 - a * 0.36), NK(1, 1) }),
    tail = NumberSequence.new({ NK(0, 1), NK(0.28, 1 - a * 0.10), NK(0.67, 1 - a * 0.065), NK(1, 1) }),
  }
end

local function quant(a)
  return floor(clamp(a, 0, 1) * LEVELS + 0.5)
end

function AB.new(index, aircraft)
  local profile = aircraft and Motion.profile(aircraft) or Motion.presets.f15
  return { profile = profile, phase = index * 2.39996, power = 0, heat = 0, on = false, age = 0 }
end

-- 每台发动机只算一次，稳定器、内壁和尾焰共用。按实际秒数积分，远距离跳帧也能跟上。
function AB.advance(s, t, now)
  local dt = s.last and now - s.last or 1
  s.last = now
  if s.throttle == t and t <= 100 and s.heat == 0 and not s.on then return end
  s.throttle = t
  local reset = dt < 0 or dt > 0.5 or t <= 0
  -- 加力门限留一点回差，压住远端油门采样在 100 附近的抖动。
  local on = t > (s.on and 100.15 or 100.65)
  local target = on and clamp((t - 100) / 25, 0, 1) or 0
  if reset then
    -- 新创建、重新进视野和跳时直接显示当前状态。断油/损坏时立即熄灭。
    s.power, s.heat, s.age, s.spark = target, on and 1 or 0, on and 1 or 0, 0
  else
    if on and not s.on then s.spark = 1 - s.heat end
    s.age = on and math.min(1, s.age + dt) or 0
    s.power = target + (s.power - target) * exp(-dt / (target > s.power and 0.082 or 0.052))
    local heat = on and 1 or 0
    s.heat = heat + (s.heat - heat) * exp(-dt / (on and 0.042 or 0.076))
    if not on and s.heat < 0.002 then s.heat, s.power = 0, 0 end
  end
  s.on = on
  local p, h = s.power, s.heat
  local flash = on and s.spark * smooth(s.age / 0.034) * exp(-s.age / 0.114) or 0
  s.flash = flash
  local tau = now * 17.2 + s.phase
  s.wave = on and (0.66 * sin(tau + 0.54 * sin(now * 4.5 + s.phase)) + 0.34 * sin(2.19 * tau)) or 0
  -- 收油后激波立刻消失，喷口金属还短暂发红。各片共用颜色，避免重复三角函数。
  local dark = RGB(46, 44, 42):Lerp(RGB(120, 52, 30), clamp((t - 60) / 40, 0, 1))
  local hot = RGB(255, 124, 54):Lerp(RGB(255, 184, 110), 0.14 + 0.28 * p + 0.1 * s.wave)
  s.holder = dark:Lerp(hot, h):Lerp(RGB(255, 248, 226), flash)
  local mil = RGB(150, 40, 20):Lerp(RGB(255, 118, 42), clamp(t / 100, 0, 1))
  s.color = mil:Lerp(RGB(255, 149, 82):Lerp(tones[s.profile.tone][1], 0.72 * p), h):Lerp(RGB(255, 244, 211), flash)
  s.tr = clamp(0.95 - t * 0.0055, 0.4, 0.95) * (1 - h) + (0.2 - 0.155 * p) * h
end

-- 全部对象随飞机创建。每颗共用上一颗的尾点，近景前五颗再叠一条宽而淡的光晕。
function AB.build(it, flat)
  local src, r = it.p, it.r
  local function attach(name)
    local a = Instance.new("Attachment")
    a.Name, a.Parent = name, src
    return a
  end
  local function beam(name, a, b, color, segments, emission)
    local v = Instance.new("Beam")
    v.Name, v.Enabled = name, false
    v.Attachment0, v.Attachment1 = a, b
    v.FaceCamera, v.Segments = true, segments
    v.Color, v.LightInfluence, v.LightEmission = color, 0, emission or 1
    v.Parent = src
    return v
  end
  it.flat, it.diaD = flat, r * (flat and 1.3 or 2)
  local root = attach("P0")
  local palette = tones[it.burner.profile.tone]
  local throat, rim, endColor = palette[1], palette[2], palette[3]
  it.fillEnd, it.coreEnd = attach("FillEnd"), attach("CoreEnd")
  it.fill = beam("AbFill", root, it.fillEnd, ColorSequence.new({
    CK(0, throat), CK(0.38, rim), CK(1, endColor) }), 9, 0.82)
  it.coreB = beam("AbCore", root, it.coreEnd, ColorSequence.new(throat, rim), 6)
  it.tailA, it.tailB = attach("TailA"), attach("TailB")
  it.tail = beam("AbTail", it.tailA, it.tailB, ColorSequence.new(rim, endColor), 8)
  -- 上下两层由同一喷口发出，沿流向逐渐偏移。边缘软化，正后方让出热芯。
  it.layers = {}
  for i = 1, 2 do
    local point = attach("Mix" .. i)
    local skin = beam("AbShear", root, point, ColorSequence.new(i == 1 and throat or rim, endColor), 8)
    skin.Texture, skin.TextureMode, skin.TextureLength, skin.TextureSpeed = smoke, Enum.TextureMode.Stretch, 1, 0
    it.layers[i] = { point = point, beam = skin }
  end
  local bounce = Instance.new("PointLight")
  bounce.Name, bounce.Enabled, bounce.Shadows = "AbBounce", false, false
  bounce.Color, bounce.Range, bounce.Brightness = palette[4], math.min(20, 5.2 * it.diaD), 0
  bounce.Parent = root
  it.bounce = bounce
  it.dia0, it.dia, it.visible = attach("Dia0"), {}, 0
  it.dia0.Position = V(0, 0, it.diaD * 0.12)
  local prev = it.dia0
  for k = 1, CELLS do
    local f = (k - 1) / (CELLS - 1)
    local tip = rim:Lerp(endColor, f)
    local peak = RGB(255, 251, 232):Lerp(throat, 0.42):Lerp(rim, f)
    local mid = throat:Lerp(rim, 0.57):Lerp(endColor, f)
    local a, b, c = attach("DiaC" .. k), attach("DiaB" .. k), attach("DiaT" .. k)
    local bm = {
      beam("AbDiamond", prev, a, ColorSequence.new(tip, peak), 3),
      beam("AbDiamond", a, b, ColorSequence.new(peak, mid), 3),
      beam("AbDiamond", b, c, ColorSequence.new(mid, tip), 3),
    }
    local halo = k <= 5 and beam("AbHalo", prev, c, ColorSequence.new(mid, tip), 8) or nil
    it.dia[k] = { p = { a, b, c }, bm = bm, halo = halo }
    prev = c
  end
  -- 粒子只补斜后方看光带缺少的厚度，锁在喷口局部，转弯时不会甩出火球。
  local pe = Instance.new("ParticleEmitter")
  pe.Name, pe.Enabled, pe.Rate = "AbBody", false, 0
  pe.Texture = "rbxasset://textures/particles/fire_main.dds"
  pe.LockedToPart, pe.EmissionDirection = true, Enum.NormalId.Back
  pe.SpreadAngle = Vector2.new(2.4, flat and 1.1 or 2.4)
  pe.LightEmission, pe.LightInfluence = 1, 0
  pe.Color = ColorSequence.new({ CK(0, throat), CK(0.34, rim),
    CK(0.7, rim:Lerp(endColor, 0.7)), CK(1, endColor) })
  local d = it.diaD
  pe.Size = NumberSequence.new({ NK(0, d * 0.73), NK(0.5, d * 0.54), NK(1, d * 0.24) })
  pe.Transparency = NumberSequence.new({ NK(0, 0.52), NK(0.38, 0.73), NK(1, 1) })
  pe.Lifetime, pe.Rotation, pe.RotSpeed = NumberRange.new(0.076, 0.115), NumberRange.new(0, 360), NumberRange.new(-140, 140)
  pe.Parent = src
  it.pe = pe
end

local function enable(v, on)
  if v.Enabled ~= on then v.Enabled = on end
end

-- 只遍历上次留下的尾段。背视、收油、换镜头时也要先灭掉多余的光带。
local function trim(it, n)
  for k = n + 1, it.visible do
    local cell = it.dia[k]
    for j = 1, 3 do cell.bm[j].Enabled = false end
    if cell.halo then enable(cell.halo, false) end
  end
  it.visible = n
  if n == 0 then enable(it.tail, false) end
end

local function cellPose(cell, z, spacing, width, level, glow, brightness)
  local a, b, c = cell.bm[1], cell.bm[2], cell.bm[3]
  local p = cell.p
  p[1].Position = V(0, 0, z + spacing * PEAK)
  p[2].Position = V(0, 0, z + spacing * SHOULDER)
  p[3].Position = V(0, 0, z + spacing)
  if cell.width ~= width then
    cell.width = width
    a.Width0, a.Width1, b.Width0 = width * 0.18, width, width
    b.Width1, c.Width0, c.Width1 = width * 0.64, width * 0.64, width * 0.09
  end
  if cell.level ~= level then
    cell.level = level
    local curve = profiles[level]
    a.Transparency, b.Transparency, c.Transparency = curve[1], curve[2], curve[3]
  end
  if cell.br ~= brightness then
    cell.br = brightness
    a.Brightness, b.Brightness, c.Brightness = brightness, brightness, brightness
  end
  if not a.Enabled then a.Enabled, b.Enabled, c.Enabled = true, true, true end
  if cell.halo then
    if glow > 0 then
      if cell.glow ~= glow then cell.halo.Transparency = profiles[glow].halo end
      if cell.hw ~= width then cell.halo.Width0, cell.halo.Width1 = width * 1.65, width * 1.3 end
      cell.glow, cell.hw = glow, width
    end
    enable(cell.halo, glow > 0)
  end
end

local function shocks(it, s, night, high, width, face, distance)
  local fade = face * (1 - smooth((distance - 410) / 275))
  if fade <= 0 then trim(it, 0) return end
  local d, p = it.diaD, s.power
  local detail = 1 - smooth((distance - 115) / 195)
  local vibration = s.wave * detail
  local step = d * s.profile.spacing * (1.04 + 0.205 * p) * (1 + 0.52 * high) * (1 + 0.014 * vibration)
  local w = width * (0.43 + 0.10 * p) * (1 + 0.2 * high)
  local n = (1.5 + 4.5 * p + night * (0.8 + 2.6 * p)) * (1 - 0.32 * high)
  local tau = (2.94 + 1.55 * night) * (0.55 + 0.45 * p) * (1 - 0.3 * high)
  local a = (0.125 + 0.58 * p ^ 0.8) * (1 + 0.105 * night) * fade
  local brightness = 1.38 + floor(12 * night + 0.5) * 0.03
  local z, count = d * 0.12, 0
  for k = 1, CELLS do
    local i = k - 1
    -- 点火时一道短暂的亮峰扫到尾端，随后各亮核围绕自己的平衡位置呼吸。
    local age = s.age - 0.017 * i
    if age <= 0 or i >= n then break end
    local front = smooth(age / 0.052)
    local spark = s.spark * exp(-age * 18) * front
    local ripple = detail * sin(23.1 * s.last + s.phase - i * 1.32)
    local amp = a * exp(-i / tau) * smooth(n - i) * front * (1 + 0.045 * ripple + 0.57 * spark)
    local level = quant(amp)
    if level == 0 then break end
    local spacing = step * (1 - 0.027 * i) * (1 + 0.018 * ripple + 0.055 * spark)
    -- 量化宽度省下六次重复属性写入，轴向位置一直连续。
    local wk = d * floor(192 * w / d * (1 - 0.04 * i) * (1 + 0.035 * ripple + 0.14 * spark) + 0.5) / 192
    cellPose(it.dia[k], z, spacing, wk, level, quant(amp * detail), brightness)
    z, count = z + spacing, k
  end
  trim(it, count)
  local tail = count > 0 and quant(a * smooth((z - it.diaL) / d)) or 0
  if tail > 0 then
    it.tailA.Position, it.tailB.Position = V(0, 0, it.diaL * 0.54), V(0, 0, z)
    it.tail.Width0, it.tail.Width1 = width * 0.72, width * 0.32
    if it.tailLevel ~= tail then it.tail.Transparency, it.tailLevel = profiles[tail].tail, tail end
  end
  enable(it.tail, tail > 0)
end

local function particles(it, s, length, face, distance, quality)
  local pe = it.pe
  local fade = 1 - smooth((distance - 130) / 340)
  local rate = floor((42 + 54 * s.power + 24 * (1 - face)) * fade * quality + 0.5)
  if rate > 0 then
    local v = length * 8.2
    if not it.speed or math.abs(v - it.speed) > it.speed * 0.065 then
      it.speed, pe.Speed = v, NumberRange.new(v * 0.86, v * 1.11)
    end
    if pe.Rate ~= rate then pe.Rate = rate end
  end
  enable(pe, rate > 0)
end

-- 干推或无加力时的近景混合尾迹。颗粒很淡，随喷口移动，不留长烟柱。
-- 核心零件的圆柱轴是 X，先消掉 ALONG_Z，再将发射点移回喷口外沿。
function AB.exhaust(it, d, flat)
  local a = Instance.new("Attachment")
  a.Name, a.CFrame = "DryExit", CFrame.Angles(0, -math.pi / 2, 0) * CFrame.new(0, 0, 0.34)
  a.Parent = it.p
  local pe = Instance.new("ParticleEmitter")
  pe.Name, pe.Enabled, pe.Rate = "ExhaustMix", false, 0
  pe.Texture, pe.LockedToPart = smoke, true
  pe.EmissionDirection = Enum.NormalId.Back
  pe.SpreadAngle = Vector2.new(6, flat and 2 or 6)
  pe.Lifetime, pe.Rotation, pe.RotSpeed = NumberRange.new(0.105, 0.174), NumberRange.new(0, 360), NumberRange.new(-75, 75)
  pe.LightInfluence, pe.LightEmission = 0.83, 0.05
  pe.Color = ColorSequence.new(RGB(134, 135, 140), RGB(184, 190, 202))
  local r = it.r * (flat and 0.68 or 1)
  pe.Size = NumberSequence.new({ NK(0, 1.27 * r), NK(0.47, 2.05 * r), NK(1, 3.28 * r) })
  pe.Transparency = profiles[0].wake
  pe.Parent = a
  it.dry, it.haze = pe, Motion.profile(d).haze or 0.35
end

function AB.dryPose(it, c, t, dist)
  local pe = it.dry
  local amount = 0
  if not c.dead and dist < 370 and t > 0 and not (it.burner and it.burner.on) then
    local n = clamp((c.dryPower or t) / 100, 0, 1)
    amount = quant(it.haze * n * (0.48 + 0.52 * n) * (1 - smooth((dist - 130) / 240)) * (c.quality or 1))
  end
  if it.amount == amount then return end
  it.amount = amount
  if amount == 0 then
    if pe.Enabled then pe.Enabled = false pe:Clear() end
    return
  end
  pe.Rate = 10 + amount * 0.44
  local v = it.r * (23 + amount * 0.32)
  pe.Speed, pe.Transparency = NumberRange.new(0.77 * v, 1.15 * v), profiles[amount].wake
  pe.Enabled = true
end

local function mixLayers(it, s, c, distance, night, face, width, length)
  local quality = c.quality or 1
  local near = 1 - smooth((distance - 95) / 205)
  local f = near * smooth(s.age / 0.089) * face * quality
  local on = near > 0 and quality > 0.54
  enable(it.bounce, on)
  if on then
    it.bounce.Brightness = (0.36 + night * 1.16) * near * (s.power + s.flash * 1.35) * (1 + s.wave * 0.052)
  end
  for i, layer in ipairs(it.layers) do
    local b = layer.beam
    local level = quant(f * (0.4 + 0.5 * s.power + 0.1 * s.flash) * (i == 1 and 1 or 0.69))
    enable(b, level > 0)
    if level > 0 then
      local phase = s.phase * i + s.last * (i == 1 and 19.5 or 28.6)
      local spread = width * (i == 1 and 0.12 or 0.21)
      local x = (c.flowX or 0) * length * 0.23 + spread * sin(phase)
      local y = (c.flowY or 0) * length * 0.23 + spread * sin(phase * 1.37)
      layer.point.Position = V(x, y, length * (0.83 + i * 0.157 + 0.043 * sin(phase * 0.72)))
      b.Width0, b.Width1 = width * (1.31 + 0.18 * i), width * (0.51 + 0.1 * sin(phase))
      if layer.level ~= level then b.Transparency, layer.level = profiles[level].skin, level end
    end
  end
end

-- 渲染只改已有挂点。远景保留便宜的底光，斜视时用粒子补厚度，正对喷口时以热芯为主。
function AB.pose(it, out, cameraPos, distance, c)
  c = c or {}
  local s = it.burner
  if not s.on then
    if it.fill.Enabled then
      it.fill.Enabled, it.coreB.Enabled, it.pe.Enabled = false, false, false
      it.pe:Clear()
      it.bounce.Enabled = false
      for _, layer in ipairs(it.layers) do layer.beam.Enabled = false end
      trim(it, 0)
      it.drawTime = nil
    end
    return
  end
  local now, p = s.last, s.power
  local lod = distance < 175 and 1 or distance < 420 and 2 or distance < 700 and 3 or 4
  -- 转向和相机跨档立即生效。远处稳态只低频更新局部几何，喷口本身每帧跟随飞机。
  local face, width = 1, it.diaD
  if cameraPos then
    local delta = cameraPos - out.Position
    local len = math.max(delta.Magnitude, 0.001)
    local axial = math.abs(out.ZVector:Dot(delta)) / len
    face = smooth((0.985 - axial) / 0.065)
    if it.flat then
      -- 二元喷口在屏幕横截面上的投影，俯视宽，侧视窄。轴向退回等效直径。
      local x, y = out.RightVector:Dot(delta), out.UpVector:Dot(delta)
      local span = math.sqrt((0.85 ^ 2 * x * x + 2.1 ^ 2 * y * y) / math.max(x * x + y * y, 0.0001))
      width = width + (it.r * span - width) * face
    end
  end
  local interval = lod == 1 and 0 or lod == 2 and 1 / 30 or lod == 3 and 1 / 18 or 1 / 10
  local elapsed = it.drawTime and now - it.drawTime
  if elapsed and elapsed >= 0 and elapsed < interval and lod == it.lod and s.age > 0.24
      and math.abs(face - it.face) < 0.045 and math.abs(p - it.power) < 0.035 then return end
  it.drawTime, it.lod, it.face, it.power = now, lod, face, p
  local night = 1 - DayClock.dayK(Lighting.ClockTime)
  local high = smooth((out.Position.Y / 2.8 - 1500) / 9000)
  local flutter = lod <= 2 and s.wave or 0
  local reach = 0.26 + 0.74 * smooth(s.age / 0.155)
  local length = it.r * 2 * s.profile.length * (2.1 + 4.9 * p) * (1 + 0.135 * night + 0.08 * high) * reach
  length = length * (1 + 0.046 * flutter + 0.065 * s.flash)
  it.diaL = length
  it.fillEnd.Position = V(0, 0, length)
  it.coreEnd.Position = V(0, 0, it.diaD * (0.49 + 0.8 * p + 0.27 * s.flash) * (1 - 0.04 * flutter))
  local w = width * (0.87 + 0.09 * p + 0.04 * s.flash)
  if not it.bodyWidth or math.abs(it.bodyWidth - w) > 0.006 * it.diaD then
    it.bodyWidth = w
    it.fill.Width0, it.fill.Width1 = w, w * (it.flat and 0.58 or 0.66)
    it.coreB.Width0, it.coreB.Width1 = w * 0.77, w * 0.33
  end
  local level = quant((0.43 + 0.525 * p + 0.43 * s.flash + 0.035 * flutter) * (0.44 + 0.56 * face) * smooth(s.age / 0.035))
  if it.bodyLevel ~= level then
    it.bodyLevel = level
    it.fill.Transparency, it.coreB.Transparency = profiles[level].body, profiles[level].core
  end
  enable(it.fill, true)
  enable(it.coreB, true)
  particles(it, s, length, face, distance, c.quality or 1)
  mixLayers(it, s, c, distance, night, face, w, length)
  if lod < 4 then shocks(it, s, night, high, width, face, distance) else trim(it, 0) end
end

return AB

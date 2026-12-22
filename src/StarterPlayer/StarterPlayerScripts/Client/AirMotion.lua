--!optimize 2
-- 全面大战场（客户端）——飞机「看上去」的动作：只改画面用的那份操纵量（视图的 v.c），飞行模型、操纵、网络快照都不读这里的数
--   12-21 用户「看最新提交 新版本然后完善」：codex 12-20 提交的飞机更新（分支 codex/aircraft-motion c94dd9aa，是在 11-27 的老代码上做的，
--   不能整个拿来换）里，现在这版没有的几样照它的做法接进来——这个模块是它的 AirMotion 改的：
--   · 舵面、桨盘不跟着操纵量一格一格跳：每型一个跟随时间（response；别人的飞机操纵量是服务器一秒十几次发来的）
--   · 直升机：总距平滑；发动机停了旋翼不是立刻不转——空中靠自转慢慢掉到七成，落地才慢慢停；
--     桨叶转得慢看得清、越快越虚（AirModels 按 c.rpm 分 48 档淡出，原来过 55% 一下变成玻璃片）；零件拼的桨叶停着往下垂、
--     转起来抬成一个浅锥、拉总距再抬一点（cone）；纵列双旋翼（CH-47）蹬舵时前后两个桨盘往相反的两边倾
--   · 固定翼：襟翼、减速板、尾钩有收放的过程（原来减速板、尾钩是 0 / 1 一下到位）；别人的飞机起落架收放不一顿一顿；
--     地面滑行前轮跟着转向（自己的看操纵，别人的看机头转得多快）；喷口调节片有作动的惯性（c.nozzlePower）
--   · 转的东西（旋翼、螺旋桨、风扇）：远处隔几帧才摆一次的，按真隔了多久转（Motion.spin 照旧限幅，不倒转）
--   没接的：座舱盖、直升机滑门 / 跳板的开合（用户 12-01 要全程关着）；F-14 变后掠翼、F-22 喷口上下唇、苏-35 / 57 零件版喷口偏转
--   （只在零件拼的版本上看得见，现在用的是导入的整机模型）；各型加力的色温 / 长度（这边的尾焰是另一套，见 AirModels 的 plume）
--   这些都是画面上的调校值，不是照真机量的
local Motion = {}

local function shaft(response, cone, wash) return { response = response, cone = cone, wash = wash } end
local function jet(response) return { response = response } end
local presets = {
  -- 喷气机：舵面跟随时间（秒）。电传的新飞机快，老的、大的慢
  j6 = jet(0.098), j8 = jet(0.096), j10 = jet(0.058), j11 = jet(0.079), j15t = jet(0.081), j16 = jet(0.066), j20 = jet(0.052), j35 = jet(0.054), j36 = jet(0.074),
  f14 = jet(0.087), f15 = jet(0.071), f16 = jet(0.056), f22 = jet(0.049), f35 = jet(0.055),
  mig29 = jet(0.073), su27 = jet(0.082), su35 = jet(0.059), su57 = jet(0.053), t50 = jet(0.061),
  a10c = jet(0.12), su25 = jet(0.11), h6k = jet(0.21), b2 = jet(0.17), gj11 = jet(0.093), f117 = jet(0.15),
  -- 螺旋桨无人机：prop = 桨转多快（看上去的角速度，弧度 / 秒 × 转速百分比）
  mq9 = { response = 0.134, prop = 34 }, gj2 = { response = 0.122, prop = 30 },
  -- 直升机：桨盘跟随时间、桨叶锥角的幅度、下洗的强度（重的吹得凶）
  ah1s = shaft(0.100, 0.84, 0.81), ah1w = shaft(0.105, 0.90, 0.89),
  ah64e = shaft(0.112, 1.00, 1.00), ah64dj = shaft(0.112, 1.00, 1.00),
  ch47 = shaft(0.165, 1.18, 1.28), ch47j = shaft(0.165, 1.18, 1.28),
  ka52 = shaft(0.085, 0.61, 1.12), mi24 = shaft(0.137, 1.02, 1.09),
  mi28 = shaft(0.123, 1.04, 1.03), mi8 = shaft(0.153, 1.17, 1.14),
  nh90 = shaft(0.132, 1.06, 1.04), oh1 = shaft(0.080, 0.81, 0.67),
  tiger = shaft(0.093, 0.88, 0.84), uh1n = shaft(0.120, 0.98, 0.91),
  uh60 = shaft(0.129, 1.05, 1.02), uh60ja = shaft(0.129, 1.05, 1.02),
  z20 = shaft(0.118, 1.02, 1.04), z8 = shaft(0.164, 1.16, 1.21),
  -- 下面这些 codex 那一版里还没有（它是照 11-27 的机型表做的）：照同类的机型给
  ah1z = shaft(0.105, 0.90, 0.89), oh58d = shaft(0.085, 0.80, 0.62), mh60l = shaft(0.129, 1.05, 1.02), rah66 = shaft(0.082, 0.80, 0.80),
  z9w = shaft(0.095, 0.86, 0.78), z9wa = shaft(0.095, 0.86, 0.78), z10 = shaft(0.100, 0.92, 0.90), z10w = shaft(0.100, 0.92, 0.90),
  z21 = shaft(0.115, 1.00, 1.02), mi171 = shaft(0.153, 1.17, 1.14), ka58 = shaft(0.085, 0.61, 1.12),
  su15 = jet(0.10),
}
Motion.presets = presets
-- 这一型用哪一套：自己的、借谁的模型就用谁的（like）、都没有就按大类
function Motion.profile(d)
  return presets[d.id] or presets[d.like] or (d.rotor and presets.uh60) or (d.prop and presets.mq9) or (d.ab and presets.f15) or presets.a10c
end

local clamp, abs, exp = math.clamp, math.abs, math.exp
local ZERO = Vector3.new(0, 0, 0)
local function smooth(x)
  x = clamp(x, 0, 1)
  return x * x * (3 - 2 * x)
end
Motion.smooth = smooth

-- 一阶跟随：q[name] 往 target 靠，时间常数 tau 秒（第一次直接到位）
local function settle(q, name, target, dt, tau)
  local old = q[name]
  local value = old and (target + (old - target) * exp(-dt / tau)) or target
  if abs(target - value) < 0.0005 then value = target end
  q[name] = value
  return value
end
-- 作动筒：匀速走，全行程 seconds 秒，两头缓一下（第一次直接到位）
local function actuator(q, name, target, dt, seconds)
  local old = q[name] or target
  local v = old + clamp(target - old, -dt / seconds, dt / seconds)
  q[name] = v
  return smooth(v)
end
Motion.settle, Motion.actuator = settle, actuator

-- 每帧一次（Fly.lua 的飞机视图那一段）：v 视图（v.def、v.c、v.cf）、own 自己开的话是 Fly 的状态表、ground 在不在地上、dead 发动机停了
function Motion.step(v, dt, own, ground, dead)
  local d, c = v.def, v.c
  local p = Motion.profile(d)
  local q = v.airMotion
  if not q or dt > 0.45 then   -- 刚出现、隔了很久才又更新：不从老值慢慢过渡
    q = {}
    v.airMotion = q
  end
  dt = clamp(dt, 0, 0.25)
  local vel = (own and own.vel) or (v.fl and v.fl.vel) or v.vel or ZERO
  local spd = vel.Magnitude
  c.dead = dead
  local tau = p.response * (own and 0.73 or 1)
  c.pit = settle(q, "pit", c.pit or 0, dt, tau)
  c.rol = settle(q, "rol", c.rol or 0, dt, tau)
  c.yaw = settle(q, "yaw", c.yaw or 0, dt, tau * 1.16)
  if d.rotor then
    c.col = settle(q, "col", c.col or 0, dt, 0.12)
    local target = c.rpm or 0
    -- 发动机停了：空中旋翼靠自转接着转（掉到七成左右），落了地 / 成了残骸才慢慢停
    if dead then target = (ground or v.wreck) and 0 or math.min(72, target) end
    c.rpm = settle(q, "rotor", target, dt, dead and 1.18 or 0.09)
    return
  end
  c.flap = (own and own.flapK) or actuator(q, "flap", c.flap or 0, dt, 2)
  c.brk = actuator(q, "brake", c.brk or 0, dt, 0.58)
  c.hook = actuator(q, "hook", c.hook or 0, dt, 0.92)
  if not own then c.gear = settle(q, "gear", c.gear or 0, dt, 0.075) end
  -- 前轮转向：自己的读滑行时的转向量（Fly 的 st.visualSteer）；别人的看机头这一帧转了多少（不另外发包）。越快转得越少
  local demand = 0
  if ground and (c.gear or 0) > 0.98 then
    if own then
      demand = own.visualSteer or 0
    elseif q.heading and dt > 0 and spd > 1 then
      demand = clamp(-q.heading:Dot(v.cf.RightVector) / (dt * 0.52), -1, 1)
      if vel:Dot(v.cf.LookVector) < 0 then demand = -demand end
    end
  end
  q.heading = v.cf.LookVector
  c.steer = settle(q, "steer", demand * math.rad(28) / (1 + (spd / 46) ^ 2), dt, 0.09)
  -- 喷口调节片：作动有惯性（火还是照实际推力，不跟着晚）
  c.nozzlePower = settle(q, "nozzle", c.thr or 0, dt, 0.085)
end

-- 转的东西这一步转到哪：一步最多转过相邻两片叶片夹角的四成（再多，眼睛看到的就是停住、倒着转）
function Motion.spin(cur, rate, blades, dt)
  return ((cur or 0) + math.min(rate * dt, 0.4 * (2 * math.pi / math.max(blades, 1)))) % (math.pi * 2)
end

-- 桨盘跟着操纵倾（转起来了才倾）；纵列双旋翼蹬舵时前后两盘往相反的两边倾
function Motion.disk(c, tandem, rear)
  local k = smooth((c.rpm or 0) / 70)
  local rudder = tandem and ((rear and -1 or 1) * (c.yaw or 0) * 0.036) or 0
  return CFrame.Angles(-(c.pit or 0) * 0.07 * k, 0, (rudder - (c.rol or 0) * 0.07) * k)
end

-- 桨叶淡出几成（0 清清楚楚、1 全虚）：按转速分 48 档。螺旋桨（prop）转得快，起点、终点都高
function Motion.blur(rpm, prop)
  return math.floor(48 * smooth((rpm - (prop and 32 or 19)) / (prop and 47 or 68)) + 0.5) / 48
end

-- 零件拼的主桨叶的锥角：停着往下垂两度；转起来抬起来，拉总距再抬一点、桨叶变距
function Motion.coning(d, c)
  local lift = smooth(((c.rpm or 0) - 10) / 78)
  local collective = clamp(c.col or 0, -1, 1)
  local angle = (Motion.profile(d).cone or 1) * (-2.1 + lift * (4.2 + 1.32 * collective))
  return CFrame.Angles(0, 0, math.rad(angle)) * CFrame.Angles(math.rad(collective * 4.6 * lift), 0, 0), angle
end

-- 下洗多强（0～1）：转速的平方、拉着总距的更强，离地一个半桨径以内才有，越低越强
function Motion.wash(d, c, rotorR, altitude)
  local rpm = clamp((c.rpm or 0) / 100, 0, 1)
  local falloff = smooth(1 - altitude / (rotorR * 3.8))
  return clamp(rpm * rpm * (0.83 + 0.17 * (c.col or 0)) * falloff * (Motion.profile(d).wash or 1), 0, 1)
end

return Motion

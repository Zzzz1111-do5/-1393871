-- 飞机看上去的动作（12-21 接 codex 的飞机更新：AirMotion.lua + AirModels / Fly / AirFx 里跟着改的）：python3 tools/mock/run.py tools/mock/airmotion.lua
--   ① AirMotion 的几个算法：每型用哪一套、一阶跟随、作动筒、转角限幅、桨盘倾、淡出的档、锥角、下洗
--   ② Motion.step：减速板 / 尾钩 / 襟翼有收放的过程，别人的起落架不一顿一顿，前轮转向（自己的看操纵、别人的看机头转多快），
--      喷口调节片的惯性；直升机发动机停了空中靠自转、落地才停；隔了很久才更新不从老值过渡
--   ③ 模型（零件版）：桨叶停着清清楚楚往下垂、转起来越转越虚抬成浅锥、满转速和原来一样（0.72 / 0.86）；CH-47 蹬舵前后桨盘反着倾；
--      起落架舱门先开腿再放；前轮跟着 c.steer 转（主轮不转）；调节片按 c.nozzlePower
--   ④ 模型（假装导入了原模型）：导入的直升机一根主轴补一片桨盘（RotorBlur），转起来才显
--   ⑤ 飞起来（带客户端）：直升机贴地悬停有下洗，CH-47 前后各一圈、卡-52 只一圈，飞高了没有，水面上是白的短水雾；
--      远处的直升机隔几帧摆一次，桨每次转的角度不过限、不倒转；自己的喷气机地上滑行蹬舵前轮转
--   ⑥ 别人的飞机（AirFx）：拉过载有拖线（原来读错了字段，别人的一直没有）、直线加速不拖、断了翼的那边不拖；
--      第一次看见一架已经超音速的不补放音爆，看着它冲过去才放
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3, CF, Enum = T.R, T.V3, T.CF, T.Enum
local check = T.check

local G = T.boot()
G.fortsHold = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
local RS = R.services.ReplicatedStorage
local AD = R.require(RS:FindFirstChild("AirDefs"))
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 8811, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 60)
local P = G.P[me]
P.team = "atk"
me.Team = G.TEAM.atk
me.Neutral = false
me:SetAttribute("Side", "atk")
G.pushOne(P)
R.run(1)
local C = T.C
G.allowInfantry = true
if C.menuShown and C.menuShown() then C.menuEnter() end
T.actAs(me, "deploy", "rifle", "base")
R.run(2)
local Client = R.services.StarterPlayer:FindFirstChild("StarterPlayerScripts"):FindFirstChild("Client")
local AM = R.require(Client:FindFirstChild("AirModels"))
local Motion = R.require(Client:FindFirstChild("AirMotion"))
check(AM.Motion == Motion, "AirModels 把 AirMotion 挂出来了（Fly、AirFx 从这里拿）")

print("① 算法")
do
  check(Motion.profile(AD.get("ch47")).wash == 1.28 and Motion.profile(AD.get("ch47j")).cone == 1.18, "CH-47 / CH-47J 用自己的那一套")
  check(Motion.profile(AD.get("ah64a")) == Motion.presets.ah64e, "AH-64A 借 AH-64E 的模型：用它的那一套（like）")
  check(Motion.profile({ id = "x1", rotor = {} }) == Motion.presets.uh60 and Motion.profile({ id = "x2", ab = true }) == Motion.presets.f15
    and Motion.profile({ id = "x3" }) == Motion.presets.a10c and Motion.profile({ id = "x4", prop = true }) == Motion.presets.mq9, "表里没有的按大类")
  local missing = {}
  for id, d in pairs(AD.all and AD.all() or {}) do
    if not (Motion.presets[id] or Motion.presets[d.like or ""]) then missing[#missing + 1] = id end
  end
  table.sort(missing)
  print("   没有自己那一套、按大类给的：" .. (#missing > 0 and table.concat(missing, " ") or "（没有）"))
  -- 一阶跟随
  local q = {}
  check(Motion.settle(q, "a", 5, 0.1, 0.2) == 5, "一阶跟随：第一次直接到位")
  local v1 = Motion.settle(q, "a", 10, 0.2, 0.2)
  check(math.abs(v1 - (10 - 5 * math.exp(-1))) < 1e-9, string.format("过一个时间常数走了 63%%（%.3f）", v1))
  for _ = 1, 200 do Motion.settle(q, "a", 10, 0.05, 0.2) end
  check(q.a == 10, "走到跟前就贴上（不留一点尾巴）")
  -- 作动筒
  local q2 = {}
  check(Motion.actuator(q2, "b", 0, 0.1, 2) == 0, "作动筒：第一次直接到位")
  local n, last = 0, 0
  while last < 1 and n < 1000 do
    last = Motion.actuator(q2, "b", 1, 0.05, 2)
    n = n + 1
  end
  check(math.abs(n * 0.05 - 2) < 0.06, string.format("全行程 2 秒（%.2f 秒）", n * 0.05))
  local q3 = {}
  Motion.actuator(q3, "b", 0, 0.1, 2)
  local a1 = Motion.actuator(q3, "b", 1, 0.2, 2)
  local a5 = Motion.actuator(q3, "b", 1, 0.8, 2)
  check(a1 < 0.1 * 1 and a5 == 0.5, string.format("两头缓、中间匀（走一成时显示 %.3f、走一半时 %.2f）", a1, a5))
  -- 转角限幅
  local s1 = Motion.spin(0, 100, 4, 1 / 60)
  check(math.abs(s1 - 0.4 * math.pi / 2) < 1e-9, "转得太快：一步最多转过相邻叶片夹角的四成")
  check(math.abs(Motion.spin(1, 6, 4, 1 / 60) - 1.1) < 1e-9, "转得慢：照实转")
  check(Motion.spin(6.2, 6, 4, 0.1) < 1, "转过一圈绕回来")
  -- 桨盘倾
  local up0 = Motion.disk({ rpm = 0, pit = 1, rol = 1, yaw = 1 }, true, false).UpVector
  check(math.abs(up0.Y - 1) < 1e-9, "没转起来：桨盘不倾")
  local f = Motion.disk({ rpm = 100, pit = 0, rol = 0, yaw = 1 }, true, false).UpVector
  local r = Motion.disk({ rpm = 100, pit = 0, rol = 0, yaw = 1 }, true, true).UpVector
  local s = Motion.disk({ rpm = 100, pit = 0, rol = 0, yaw = 1 }, false, false).UpVector
  check(f.X * r.X < 0 and math.abs(f.X) > 0.02 and math.abs(s.X) < 1e-9, string.format("纵列双旋翼蹬舵：前后两盘往相反的两边倾（%.3f / %.3f）；单旋翼不因为蹬舵倾", f.X, r.X))
  -- 淡出
  check(Motion.blur(0) == 0 and Motion.blur(19) == 0 and Motion.blur(87) == 1 and Motion.blur(100) == 1, "桨叶淡出：19% 以下清清楚楚、87% 以上全虚")
  local mono, prev = true, 0
  for rpm = 0, 100 do
    local b = Motion.blur(rpm)
    if b < prev then mono = false end
    prev = b
  end
  check(mono and Motion.blur(50) > 0.1 and Motion.blur(50) < 0.9, string.format("中间一档一档变（50%% 时 %.2f）", Motion.blur(50)))
  check(Motion.blur(32, true) == 0 and Motion.blur(79, true) == 1 and Motion.blur(50, true) > 0 and Motion.blur(50, true) < 1, "螺旋桨：32% 起、79% 全虚")
  -- 锥角
  local d64 = AD.get("ah64e")
  local _, a0 = Motion.coning(d64, { rpm = 0, col = 0 })
  local _, a100 = Motion.coning(d64, { rpm = 100, col = 0 })
  local _, aUp = Motion.coning(d64, { rpm = 100, col = 1 })
  local _, a47 = Motion.coning(AD.get("ch47"), { rpm = 100, col = 0 })
  check(a0 < -1.5 and a100 > 1.5 and aUp > a100 + 1 and a47 > a100, string.format("桨叶：停着往下垂 %.1f°、转起来抬 %.1f°、拉满总距 %.1f°；重的（CH-47）锥得大 %.1f°", a0, a100, aUp, a47))
  -- 下洗
  local c100 = { rpm = 100, col = 0 }
  local w0, w1, w2 = Motion.wash(d64, c100, 24, 5), Motion.wash(d64, c100, 24, 45), Motion.wash(d64, c100, 24, 24 * 3.8)
  check(w0 > w1 and w1 > 0 and w2 == 0, string.format("下洗：越低越强（离地 5 格 %.2f、45 格 %.2f），3.8 个桨半径以上没有", w0, w1))
  check(math.abs(Motion.wash(d64, { rpm = 50, col = 0 }, 24, 5) - w0 / 4) < 0.01, "按转速的平方（半转速只有四分之一）")
  check(Motion.wash(d64, { rpm = 100, col = 1 }, 24, 30) > Motion.wash(d64, { rpm = 100, col = -1 }, 24, 30), "拉着总距的更强")
end

print("② Motion.step")
do
  local dj = AD.get("j10")
  local function view(d) return { def = d, c = {}, cf = CF(0, 100, 0), fl = { vel = V3(0, 0, -200) } } end
  -- 别人的喷气机：减速板 0 → 1
  local v = view(dj)
  local function step(v0, set, dt, own, ground, dead)
    for k, x in pairs(set) do v0.c[k] = x end
    Motion.step(v0, dt, own, ground or false, dead or false)
  end
  local base = { pit = 0, rol = 0, yaw = 0, thr = 60, gear = 0, flap = 0, brk = 0, hook = 0 }
  step(v, base, 1 / 30)
  local t, tb, th, tf = 0, nil, nil, nil
  local midB = nil
  while t < 3 do
    local set = { pit = 0, rol = 0, yaw = 0, thr = 60, gear = 0, flap = 1, brk = 1, hook = 1 }
    step(v, set, 1 / 30)
    t = t + 1 / 30
    if not midB and t >= 0.29 then midB = v.c.brk end
    if not tb and v.c.brk >= 1 then tb = t end
    if not th and v.c.hook >= 1 then th = t end
    if not tf and v.c.flap >= 1 then tf = t end
  end
  check(tb and math.abs(tb - 0.58) < 0.06 and midB > 0.2 and midB < 0.8, string.format("减速板 0.58 秒打开（%.2f 秒；半程时 %.2f）", tb or -1, midB or -1))
  check(th and math.abs(th - 0.92) < 0.06, string.format("尾钩 0.92 秒放下（%.2f 秒）", th or -1))
  check(tf and math.abs(tf - 2) < 0.08, string.format("别人的襟翼 2 秒放下（%.2f 秒）", tf or -1))
  -- 自己的襟翼照飞行模型那一份（st.flapK）
  local vo = view(dj)
  step(vo, { pit = 0, rol = 0, yaw = 0, thr = 60, gear = 1, flap = 1, brk = 0, hook = 0 }, 1 / 60, { flapK = 0.37, vel = V3(0, 0, -100) })
  check(vo.c.flap == 0.37, "自己的襟翼：照飞行模型的襟翼量（升力按它算，画的和算的一致）")
  -- 别人的起落架：属性 0.1 一档跳，显示出来是连着的
  local vg = view(dj)
  step(vg, { pit = 0, rol = 0, yaw = 0, thr = 60, gear = 0, flap = 0, brk = 0, hook = 0 }, 1 / 60)
  local maxJump, lastG = 0, 0
  for i = 1, 150 do
    local g = math.min(1, math.floor(i / 12) * 0.1)
    step(vg, { pit = 0, rol = 0, yaw = 0, thr = 60, gear = g, flap = 0, brk = 0, hook = 0 }, 1 / 60)
    maxJump = math.max(maxJump, math.abs(vg.c.gear - lastG))
    lastG = vg.c.gear
  end
  check(maxJump < 0.03 and math.abs(lastG - 1) < 0.02, string.format("别人的起落架：服务器一档一档发、画出来一帧最多挪 %.3f", maxJump))
  -- 前轮转向：自己的
  local vs = view(dj)
  local own = { flapK = 0, vel = V3(0, 0, -5), visualSteer = 1 }
  for _ = 1, 60 do step(vs, { pit = 0, rol = 0, yaw = 0, thr = 20, gear = 1, flap = 0, brk = 0, hook = 0 }, 1 / 60, own, true) end
  local slow = vs.c.steer
  own.vel = V3(0, 0, -92)
  for _ = 1, 60 do step(vs, { pit = 0, rol = 0, yaw = 0, thr = 20, gear = 1, flap = 0, brk = 0, hook = 0 }, 1 / 60, own, true) end
  local fast = vs.c.steer
  check(math.abs(slow - math.rad(28) / (1 + (5 / 46) ^ 2)) < 0.01 and fast < slow * 0.3, string.format("自己滑行蹬满舵：慢的时候前轮转 %.0f°，快了只转 %.0f°", math.deg(slow), math.deg(fast)))
  for _ = 1, 60 do step(vs, { pit = 0, rol = 0, yaw = 0, thr = 20, gear = 1, flap = 0, brk = 0, hook = 0 }, 1 / 60, own, false) end
  check(vs.c.steer == 0, "离了地：前轮回正")
  -- 前轮转向：别人的，看机头转得多快
  local vr = view(dj)
  vr.fl.vel = V3(0, 0, -10)
  local yaw = 0
  local maxS = 0
  for _ = 1, 90 do
    yaw = yaw - math.rad(20) / 60   -- 一秒往右转 20°
    vr.cf = CF(0, 5, 0) * R.CFrame.Angles(0, yaw, 0)
    vr.fl.vel = vr.cf.LookVector * 10
    step(vr, { pit = 0, rol = 0, yaw = 0, thr = 20, gear = 1, flap = 0, brk = 0, hook = 0 }, 1 / 60, nil, true)
    maxS = math.max(maxS, vr.c.steer)
  end
  check(maxS > math.rad(8), string.format("别人的飞机在地上往右转：前轮往右偏（%.0f°）", math.deg(maxS)))
  -- 调节片的惯性
  local vn = view(dj)
  step(vn, { pit = 0, rol = 0, yaw = 0, thr = 60, gear = 0, flap = 0, brk = 0, hook = 0 }, 1 / 60)
  step(vn, { pit = 0, rol = 0, yaw = 0, thr = 130, gear = 0, flap = 0, brk = 0, hook = 0 }, 1 / 60)
  local n1 = vn.c.nozzlePower
  for _ = 1, 40 do step(vn, { pit = 0, rol = 0, yaw = 0, thr = 130, gear = 0, flap = 0, brk = 0, hook = 0 }, 1 / 60) end
  check(n1 > 60 and n1 < 80 and vn.c.nozzlePower > 129 and vn.c.thr == 130, string.format("油门一下推到加力：调节片的开度慢慢跟上（第一帧 %.0f、0.7 秒后 %.0f）；油门本身不动", n1, vn.c.nozzlePower))
  -- 直升机
  local dh = AD.get("ah64e")
  local vh = view(dh)
  step(vh, { pit = 0, rol = 0, yaw = 0, thr = 80, rpm = 100, col = 0 }, 1 / 60)
  for _ = 1, 600 do step(vh, { pit = 0, rol = 0, yaw = 0, thr = 0, rpm = 100, col = 0 }, 1 / 60, nil, false, true) end
  check(math.abs(vh.c.rpm - 72) < 1, string.format("直升机发动机停了、还在空中：旋翼靠自转接着转（%.0f%%）", vh.c.rpm))
  local r1 = nil
  for i = 1, 600 do
    step(vh, { pit = 0, rol = 0, yaw = 0, thr = 0, rpm = 100, col = 0 }, 1 / 60, nil, true, true)
    if i == 60 then r1 = vh.c.rpm end
  end
  check(r1 > 20 and r1 < 50 and vh.c.rpm < 1, string.format("落了地：慢慢停下来（一秒后 %.0f%%、十秒后 %.0f%%）", r1, vh.c.rpm))
  -- 隔了很久
  local vq = view(dj)
  step(vq, { pit = 1, rol = 0, yaw = 0, thr = 60, gear = 0, flap = 0, brk = 1, hook = 0 }, 1 / 60)
  step(vq, { pit = -1, rol = 0, yaw = 0, thr = 60, gear = 0, flap = 0, brk = 0, hook = 0 }, 0.6)
  check(vq.c.pit == -1 and vq.c.brk == 0, "隔了半秒多才又更新：直接到位，不从老值慢慢过渡")
end

local function partsOf(M, pred)
  local out = {}
  for i, it in ipairs(M.items) do if pred(it) then out[#out + 1] = it end end
  return out
end
local function chan(set)
  local c = { thr = 0, gear = 1, flap = 0, pit = 0, rol = 0, yaw = 0, bay = 0, bayS = 0, rpm = 0, col = 0, can = 0, hook = 0, brk = 0, ty = 0, gp = 0, fold = 0 }
  for k, x in pairs(set or {}) do c[k] = x end
  return c
end

print("③ 模型（零件版）")
do
  local d = AD.get("ah64e")
  local M = AM.build(d, "atk", {})
  check(M ~= nil and not M.imported and #M.blades > 0 and #M.discs > 0, "AH-64E 零件版：有桨叶、桨盘")
  local hinged = partsOf(M, function(it) return it.arm ~= nil end)
  check(#hinged == (d.rotor.blades or 4) * 2, "主桨叶和桨尖条都记了铰（" .. #hinged .. " 件）")
  local base = CF(0, 50, 0)
  local function tipY(it) return (base:Inverse() * (it.p.CFrame * CF(it.p.Size.X / 2, 0, 0))).Y end
  AM.pose(M, base, chan({ rpm = 0 }), 0)
  local main = hinged[1]
  local y0 = tipY(main)
  local trB0, trD0 = M.blades[1].p.Transparency, M.discs[1].p.Transparency
  AM.pose(M, base, chan({ rpm = 50 }), 0)
  local trB5, trD5 = M.blades[1].p.Transparency, M.discs[1].p.Transparency
  AM.pose(M, base, chan({ rpm = 100 }), 0)
  local y1 = tipY(main)
  local trB1, trD1 = M.blades[1].p.Transparency, M.discs[1].p.Transparency
  AM.pose(M, base, chan({ rpm = 100, col = 1 }), 0)
  local y2 = tipY(main)
  check(trB0 == 0 and trD0 == 1, "停着：桨叶清清楚楚、没有桨盘")
  check(trB5 > 0.05 and trB5 < 0.7 and trD5 < 1 and trD5 > 0.86, string.format("半转速：桨叶淡了一些（%.2f）、桨盘淡淡地出来（%.2f）", trB5, trD5))
  check(math.abs(trB1 - 0.72) < 1e-6 and math.abs(trD1 - 0.86) < 1e-6, "满转速：和原来一样（桨叶 0.72、桨盘 0.86）")
  check(y1 > y0 + 0.5 and y2 > y1 + 0.2, string.format("桨尖的高度：停着 %.2f、转起来 %.2f、拉满总距 %.2f（越来越高）", y0, y1, y2))
  -- CH-47：蹬舵前后桨盘反着倾
  local M47 = AM.build(AD.get("ch47"), "atk", {})
  AM.pose(M47, base, chan({ rpm = 100, yaw = 1 }), 0)
  local ups = {}
  for _, it in ipairs(M47.discs) do ups[#ups + 1] = (base:Inverse() * it.p.CFrame) end
  check(#M47.discs == 2, "CH-47 两个桨盘")
  if #ups == 2 then
    -- 桨盘是竖着摆的圆柱（轴是零件的 X）：看它的轴往左右偏了多少
    local a, b = ups[1].XVector, ups[2].XVector
    check(a.X * b.X < 0 and math.abs(a.X) > 0.02, string.format("蹬舵：前后桨盘的轴往相反的两边偏（%.3f / %.3f）", a.X, b.X))
  end
  -- 喷气机：起落架、前轮、调节片
  local dj = AD.get("j10")
  local MJ = AM.build(dj, "atk", {})
  local steer = partsOf(MJ, function(it) return it.steer end)
  check(not MJ.imported and #steer >= 3, "歼-10 零件版：前起落架的轮叉 / 机轮记了转向（" .. #steer .. " 件）")
  local function snap(list)
    local t = {}
    for i, it in ipairs(list) do t[i] = it.p.CFrame end
    return t
  end
  local function moved(a, b)
    local m = 0
    for i = 1, #a do m = math.max(m, (a[i].Position - b[i].Position).Magnitude) end
    return m
  end
  AM.pose(MJ, base, chan({ gear = 0 }), 0)
  local g0 = snap(steer)
  AM.pose(MJ, base, chan({ gear = 0.2 }), 0)
  local g2 = snap(steer)
  AM.pose(MJ, base, chan({ gear = 0.6 }), 0)
  local g6 = snap(steer)
  AM.pose(MJ, base, chan({ gear = 1 }), 0)
  local g10 = snap(steer)
  check(moved(g0, g2) < 1e-6, "起落架放到两成：腿还没动（舱门先开）")
  check(moved(g2, g6) > 0.5 and moved(g6, g10) > 0.3, string.format("再往下放：腿放出来（两成到六成挪了 %.1f 格、六成到放好 %.1f 格）", moved(g2, g6), moved(g6, g10)))
  local all0 = snap(MJ.items)
  AM.pose(MJ, base, chan({ gear = 1, steer = 0.4 }), 0)
  local s1 = snap(steer)
  local allS = snap(MJ.items)
  local nMoved = 0
  for i = 1, #all0 do if (all0[i].Position - allS[i].Position).Magnitude > 1e-4 or math.abs(all0[i].LookVector:Dot(allS[i].LookVector) - 1) > 1e-6 then nMoved = nMoved + 1 end end
  local turned = 0
  for i = 1, #s1 do if math.abs(g10[i].LookVector:Dot(s1[i].LookVector) - 1) > 1e-4 or (g10[i].Position - s1[i].Position).Magnitude > 1e-3 then turned = turned + 1 end end
  check(turned >= 1 and nMoved == turned, string.format("前轮转向：只有前起落架那几件动了（动了 %d 件，其中记了转向的 %d 件）", nMoved, turned))
  -- 调节片
  local petals = partsOf(MJ, function(it) return it.kind == "h" and it.ax ~= nil and it.p.Size.Y < 0.2 and it.p.Size.Z > 1.2 and it.p.Size.Z < 1.6 end)
  if #petals >= 8 then
    AM.pose(MJ, base, chan({ thr = 50 }), 0)
    local p50 = snap(petals)
    AM.pose(MJ, base, chan({ thr = 130, nozzlePower = 50 }), 0)
    local pLag = snap(petals)
    AM.pose(MJ, base, chan({ thr = 130, nozzlePower = 130 }), 0)
    local pFull = snap(petals)
    check(moved(p50, pLag) < 1e-6 and moved(p50, pFull) > 0.05, "调节片按 c.nozzlePower 开（油门到了加力、作动还没跟上时还是原来的开度）")
  else
    print("   （歼-10 零件版没认出 8 片调节片：" .. #petals .. "，这一项不查）")
  end
end

print("④ 模型（导入的）")
do
  local IA = R.require(RS:FindFirstChild("ImportedAir"))
  local d = AD.get("ah64e")
  local key = IA.alias["ah64e"]
  key = key and (key:gsub("~$", ""))
  check(key ~= nil and T.fakeImportAir(key) ~= 0, "假装导入了 AH-64E 的原模型（" .. tostring(key) .. "）")
  local M = AM.build(d, "atk", {})
  check(M and M.imported == key, "用的是原模型")
  local blur = {}
  for _, dsc in ipairs(M.model:GetDescendants()) do if dsc.Name == "RotorBlur" then blur[#blur + 1] = dsc end end
  check(#blur == 1 and #M.discs == 1, "补了一片桨盘（" .. #blur .. "；一根主轴一片）")
  if #blur == 1 then
    local base = CF(0, 50, 0)
    AM.pose(M, base, chan({ rpm = 0 }), 0)
    check(blur[1].Transparency == 1, "停着：桨盘看不见")
    AM.pose(M, base, chan({ rpm = 100 }), 0)
    check(math.abs(blur[1].Transparency - 0.86) < 1e-6, "满转速：淡淡的一圈（0.86）")
    local rel = base:Inverse() * blur[1].CFrame
    -- 原模型的主桨轴（导入的主桨叶绕它转）。M.blades 里也有尾桨的块、先后顺序每次运行不一样（按字符串键遍历）：挑带桨盘倾的（主桨才有）
    local hubP = nil
    for _, it in ipairs(M.blades) do
      if it.tilt and not hubP then hubP = it.hub.Position end
    end
    hubP = hubP or R.Vector3.new(1e9, 0, 0)
    check((rel.Position - hubP).Magnitude < 0.01 and math.abs(blur[1].Size.Y - d.rotor.r * 2) < 0.01,
      string.format("在原模型的主桨轴上、桨径那么大（%.1f, %.1f, %.1f；直径 %.1f）", rel.Position.X, rel.Position.Y, rel.Position.Z, blur[1].Size.Y))
    AM.pose(M, base, chan({ rpm = 100, rol = 1 }), 0)
    local rel2 = base:Inverse() * blur[1].CFrame
    check(math.abs(rel2.XVector:Dot(rel.XVector)) < 0.9999, "压杆：桨盘跟着倾")
  end
end

print("⑤ 飞起来")
local Map = G.Map
local function spot(dx, dz)
  local B = Map.BASES and Map.BASES.atk
  local x, z = (B and B.x or 0) + dx, (B and B.z or 0) + dz
  return x, z, math.max(Map.height(x, z), 0)
end
do
  local x, z, gy = spot(0, -400)
  me.Character:PivotTo(CF(x + 30, gy + 4, z))
  R.run(0.5)
  local e47 = G.spawnAircraft("atk", "ch47", CF(x, gy + 14, z), nil, nil)
  local e52 = G.spawnAircraft("atk", "ka52", CF(x + 120, gy + 12, z), nil, nil)
  R.run(1)
  local v47, v52 = C.views[e47.model], C.views[e52.model]
  check(v47 ~= nil and v52 ~= nil, "客户端有 CH-47、卡-52 的视图")
  if v47 and v52 then
    local cam = R.workspace.CurrentCamera
    R.as("client", function() cam.CFrame = CF(x + 40, gy + 20, z + 60) end)
    for _, e in ipairs({ e47, e52 }) do
      e.model:SetAttribute("Rpm", 100)
      e.model:SetAttribute("Col", 0.5)
    end
    R.run(2)
    local function rate(W) return (W and W.pe.Enabled) and W.pe.Rate or 0 end
    check(v47.wash ~= nil and v47.washRear ~= nil and rate(v47.wash) > 5 and rate(v47.washRear) > 5,
      string.format("CH-47 贴地：前后桨盘底下各一圈下洗（强度 %.2f / %.2f）", v47.washK or 0, v47.washRearK or 0))
    if v47.wash and v47.washRear then
      local a = v47.cf:Inverse() * v47.wash.part.CFrame.Position
      local b = v47.cf:Inverse() * v47.washRear.part.CFrame.Position
      local d47 = AD.get("ch47")
      check(math.abs(a.Z - d47.rotor.hub.Z) < 3 and math.abs(b.Z - d47.rotor2.hub.Z) < 3, string.format("各在自己桨毂的正下方（机体坐标 z = %.1f / %.1f；桨毂 %.1f / %.1f）", a.Z, b.Z, d47.rotor.hub.Z, d47.rotor2.hub.Z))
      check(math.abs(v47.wash.part.CFrame.Position.Y - (gy + 0.56)) < 0.5, "贴着地面")
    end
    check(v52.wash ~= nil and rate(v52.wash) > 5 and v52.washRear == nil, "卡-52（共轴双旋翼）：只一圈")
    -- 飞高
    local p47 = e47.root.CFrame.Position
    G.moveEnt(e47, CF(p47.X, gy + 200, p47.Z))
    R.run(1.5)
    check(rate(v47.wash) == 0 and rate(v47.washRear) == 0 and (v47.washK or 0) == 0, "飞到两百格高：没有下洗")
    -- 远处：隔几帧摆一次，桨每次转的角度不过限
    local v = v52
    R.as("client", function() cam.CFrame = CF(x + 120, gy + 12, z + 5000) end)
    R.run(0.5)
    local limit = 0.4 * (2 * math.pi / (AD.get("ka52").rotor.blades or 3))
    local lastSpin, maxStep, nStep, back = v.spin1, 0, 0, 0
    for _ = 1, 120 do
      R.run(1 / 60, 1 / 60)
      local ds = (v.spin1 - lastSpin) % (2 * math.pi)
      if ds > 1e-9 then
        nStep = nStep + 1
        maxStep = math.max(maxStep, ds)
        if ds > math.pi then back = back + 1 end
      end
      lastSpin = v.spin1
    end
    check(nStep >= 20 and nStep <= 40, string.format("五千格外：四帧才转一次（两秒 120 帧里转了 %d 次）", nStep))
    check(maxStep <= limit + 1e-6 and back == 0, string.format("每次转的角度不过相邻叶片夹角的四成（最大 %.2f、限 %.2f），没有倒着转的", maxStep, limit))
    R.as("client", function() cam.CFrame = CF(x + 40, gy + 20, z + 60) end)
  end
  -- 水面上
  local wx, wz = nil, nil
  for r = 200, 6000, 200 do
    for k = 0, 11 do
      local a = k * math.pi / 6
      local sx, sz = x + math.sin(a) * r, z + math.cos(a) * r
      if not wx and Map.height(sx, sz) < -2 then wx, wz = sx, sz end
    end
    if wx then break end
  end
  if wx then
    local eW = G.spawnAircraft("atk", "ah64e", CF(wx, 14, wz), nil, nil)
    R.run(0.5)
    local cam = R.workspace.CurrentCamera
    R.as("client", function() cam.CFrame = CF(wx + 40, 20, wz + 60) end)
    eW.model:SetAttribute("Rpm", 100)
    R.run(2)
    local vW = C.views[eW.model]
    local W = vW and vW.wash
    check(W ~= nil and W.water == true and W.pe.Lifetime.Max < 1 and W.pe.Acceleration.Y < 0, "水面上悬停：白的短水雾（半秒多就落回去）")
    if W then check(math.abs(W.part.CFrame.Position.Y - 0.56) < 0.5, "贴着水面") end
  else
    print("   （这张图基地附近六千格内没有水面，水雾那一项不查）")
  end
end

print("⑥ 别人的飞机：拖线、音爆")
do
  local x, z, gy = spot(0, 600)
  local cam = R.workspace.CurrentCamera
  R.as("client", function() cam.CFrame = CF(x, gy + 400, z + 300) end)
  local e = G.spawnAircraft("def", "f16", CF(x, gy + 400, z), nil, nil)
  R.run(1)
  local v = C.views[e.model]
  check(v ~= nil and v.M ~= nil, "客户端有这架 F-16 的视图")
  if v then
    local function trails()
      local n = 0
      for _, d in ipairs(v.M.model:GetDescendants()) do if d.ClassName == "Trail" and d.Name == "Vortex" and d.Enabled then n = n + 1 end end
      return n
    end
    local booms = 0
    local sfx0 = C.sfx
    C.sfx = function(def, pos, o) if def == "sonic" then booms = booms + 1 end return sfx0(def, pos, o) end
    local m1 = C.airMach1(e.def)
    -- 服务器那边不飞它（没有人开、电脑也没接管）：直接改视图的快照速度和朝向，看 AirFx 怎么画
    local t = 0
    local function fly(sec, velOf, cfOf)
      local n = math.floor(sec * 30)
      for _ = 1, n do
        t = t + 1 / 30
        v.fl = v.fl or {}
        v.fl.vel = velOf(t)
        if cfOf then v.cf = cfOf(t) end
        R.as("client", function() C.stepAirFx(1 / 30) end)
        R.as("client", function() C.stepAirFx(1 / 30) end)
      end
    end
    local base = CF(x, gy + 400, z)
    -- 平飞
    fly(1.5, function() return V3(0, 0, -400) end, function() return base end)
    check(trails() == 0, "平飞：没有拖线")
    -- 直线加速（一秒加 300 格 / 秒：比 9 g 还多的纵向加速度）
    local t0 = t
    fly(1.5, function(tt) return V3(0, 0, -400 - 300 * (tt - t0)) end, function() return base end)
    check(trails() == 0, "直线加速：不拖线（只算机翼法向的过载；原来算总加速度）")
    -- 拉杆：速度方向一秒转 40°（400 格 / 秒 → 向心加速度 280 格 / 秒²，十个 g）
    local t1 = t
    local function pull(tt)
      local a = math.rad(40) * (tt - t1)
      return V3(0, math.sin(a), -math.cos(a)) * 420, CF(x, gy + 400, z) * R.CFrame.Angles(a, 0, 0)
    end
    fly(1.2, function(tt) local vel = pull(tt) return vel end, function(tt) local _, cf = pull(tt) return cf end)
    check(trails() == 2, "拉大过载：两个翼尖拖出白线（原来别人的飞机读错了字段，一直没有）——" .. trails())
    -- 断了右翼：右边不拖
    AM.breakWing(v.M, "R")
    local t2 = t
    fly(0.6, function(tt) local vel = pull(tt) return vel end, function(tt) local _, cf = pull(tt) return cf end)
    check(trails() == 1, "断了一边机翼：那边不拖（" .. trails() .. "）")
    local _ = t2
    -- 音爆：一上来就看见它已经超音速 → 不放；慢下来再冲过去 → 放一声
    C.sfx = function(def, pos, o) if def == "sonic" then booms = booms + 1 end return sfx0(def, pos, o) end
    local e2 = G.spawnAircraft("def", "f15", CF(x + 300, gy + 500, z), nil, nil)
    R.run(1)
    local v2 = C.views[e2.model]
    if v2 and m1 then
      local m2 = C.airMach1(e2.def)
      local base2 = CF(x + 300, gy + 500, z)
      local function fly2(sec, spd)
        for _ = 1, math.floor(sec * 30) do
          v2.fl = v2.fl or {}
          v2.fl.vel = V3(0, 0, -spd)
          v2.cf = base2
          R.as("client", function() C.stepAirFx(1 / 30) end)
          R.as("client", function() C.stepAirFx(1 / 30) end)
        end
      end
      booms = 0
      fly2(1, m2 * 1.1)
      check(booms == 0, "第一次看见它就已经超音速：不补放音爆（" .. booms .. "）")
      fly2(1, m2 * 0.9)
      fly2(1, m2 * 1.05)
      check(booms == 1, "慢下来再冲过去：放一声（" .. booms .. "）")
      fly2(1, m2 * 1.08)
      check(booms == 1, "一直在音障上面不再响")
    end
    C.sfx = sfx0
  end
end
T.summary()

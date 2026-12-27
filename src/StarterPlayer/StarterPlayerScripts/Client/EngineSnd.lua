--!optimize 2
-- 全面大战场（客户端）——发动机、履带、旋翼、喷气机的声音（第一百零三包；用户 12-27「全面把这个游戏的特效和音效做到极致」）
--   原来所有坦克共用一条录音、所有喷气机共用一条三秒的循环、所有直升机共用一条，轮式车的是叠出来的。这里按动力分开，全是量过基频的真录音：
--   · 柴油机（现代坦克、步战车）：低转、高转两条录音交叉淡入，按转速算发火频率再除以录音的基频定放多快——音高跟着转速走，不是随便变速；
--     底下垫一条机车柴油机的低频；踩油门响、亮，松油门闷下去；换挡离合断开那一下听得出来
--   · 汽油机（二战的谢尔曼、三号、四号、虎……）：老汽油机的录音；燃气轮机（M1、T-80）：起动从低往上爬、恒速的尖啸 + 气流声
--   · 轮式：小一号的柴油机 + 轮胎声（柏油 / 土路两种）；履带：履带板的哗啦、负重轮的低隆隆、转弯时销子的吱呀，按路面软硬变
--   · 车里 / 炮长镜里换成驾驶室里录的那一套，车外的闷掉；开炮时让半秒（G.duckK）
--   · 上车先起动、下车音调往下掉着熄火
--   · 飞机：空腔里的轰鸣 + 低吼（加力）+ 涡轮的尖啸；直升机按「桨叶片数 × 转速」算拍打频率，两片桨的和多片桨的不一样
--   音量全按响度定（SoundLib 的循环都调到 −20 LUFS，lv(目标) 是倍数）。用户 12-02 / 12-03 两次说飞机发动机吵：自己的飞机全程压在 −34～−25
--   录音还没载上时各处照旧放原来的声音，载上了自己换过来
local RS = game:GetService("ReplicatedStorage")

local EngineSnd = {}

function EngineSnd.init(G)
  local SL = require(RS:WaitForChild("SoundLib"))
  local clamp, abs, sin, exp = math.clamp, math.abs, math.sin, math.exp
  local SS = game:GetService("SoundService")

  local function lv(db) return 10 ^ ((db + 20) / 20) end
  local function smooth(a, b, x)
    local k = clamp((x - a) / (b - a), 0, 1)
    return k * k * (3 - 2 * k)
  end
  local function has(...)
    local ok = true
    for _, k in ipairs({ ... }) do
      if not (G.needSound and G.needSound(k)) then ok = false end
    end
    return ok
  end

  ---------------------------------------------------------------- 自己载具的声音单独一组：车外的（进了车里闷）、车里的
  local grp = nil
  local function groups()
    if grp then return grp end
    local master = SS:FindFirstChild("Master")
    local function mk(name)
      local g = Instance.new("SoundGroup")
      g.Name = name
      g.Volume = 1
      local e = Instance.new("EqualizerSoundEffect")
      e.LowGain, e.MidGain, e.HighGain = 0, 0, 0
      e.Parent = g
      g.Parent = master or SS
      return g, e
    end
    grp = {}
    grp.out, grp.outEq = mk("OwnEngine")
    grp.cab, grp.cabEq = mk("OwnCab")
    return grp
  end
  G.ownSndGroups = groups   -- VehSnd.lua 的炮塔电机、维修声放车里那组

  -- 一层循环：base 是 −20 LUFS 的音量，set(响度倍数, 变速)；差一点点就不写（每帧几十个属性）
  local function loop(key, parent, group, at)
    if not (G.realLoop and has(key)) then return nil end
    local s = G.realLoop(key, parent or SS)
    if not s then return nil end
    local base = s.Volume
    s.Volume = 0
    if not group and parent and parent ~= SS and G.sndGroup then group = G.sndGroup("OutEngine") end   -- 挂在世界里的：车外的发动机组
    if group then s.SoundGroup = group end
    if at then
      local lp = SL[key].loop
      if type(lp) == "table" then pcall(function() s.TimePosition = lp[1] + (lp[2] - lp[1]) * at end) end
    end
    local L = { s = s, key = key, base = base, v = 0, p = 1 }
    function L.set(mult, speed)
      local v = math.min(10, base * math.max(0, mult))
      if abs(v - L.v) > 0.004 * math.max(base, 0.1) or (v == 0 and L.v ~= 0) then L.v = v s.Volume = v end
      if speed and abs(speed - L.p) > 0.0015 then
        L.p = speed
        s.PlaybackSpeed = clamp(speed, 0.05, 8)
      end
    end
    function L.kill() s:Destroy() end
    return L
  end
  local function once(key, sp, vol, group, delay)
    local c = G.realCut and G.realCut(key, sp, vol)
    if not (c and G.makeSound) then return nil end
    local function go()
      local s, len = G.makeSound(c, SS, {})
      if group then s.SoundGroup = group end
      game:GetService("Debris"):AddItem(s, len + 0.4)
      return s
    end
    if delay and delay > 0 then task.delay(delay, go) return true end
    return go()
  end
  G.ownOnce = once

  ---------------------------------------------------------------- 车的动力
  local PETROL = { sherman = true, pz3j = true, pz4h = true, tiger1 = true, m26 = true, t26 = true, m42 = true, brdm2 = true }
  local NOTURBO = { type59 = true, type69 = true, t3485 = true, t34m42 = true, su100 = true, kv1 = true, chiha = true, chinu = true }
  -- 发火频率：怠速 f0、满转 f1（赫兹）；turbo：增压器的啸声（二战、五十年代的没有）；k：整车响度（分贝）
  local CLS = setmetatable({}, { __mode = "k" })   -- 车型表 → 动力类别（不往车型表里写东西）
  local function classOf(d)
    if CLS[d] then return CLS[d] end
    local id, base = d.id, d.like
    local old = NOTURBO[id or ""] or NOTURBO[base or ""]
    local c
    if d.turbine then c = { n = "turb", f0 = 60, f1 = 110, k = 0 }
    elseif d.arch == "wheeled" then c = { n = "diesel", f0 = (d.mass or 20) > 14 and 74 or 86, f1 = (d.mass or 20) > 14 and 200 or 232, turbo = 1, wheel = true, k = (d.mass or 20) > 14 and -1 or -3 }
    elseif PETROL[id] or PETROL[base or ""] then c = { n = "petrol", f0 = 56, f1 = 146, k = 0 }
    elseif (d.mass or 40) < 26 then c = { n = "diesel", f0 = 76, f1 = 212, turbo = old and 0 or 0.8, k = -1 }
    elseif (d.mass or 40) > 55 then c = { n = "diesel", f0 = 62, f1 = 172, turbo = 1, k = 1 }
    else c = { n = "diesel", f0 = 70, f1 = 194, turbo = old and 0 or 0.9, k = 0 } end
    CLS[d] = c
    return c
  end
  G.engineClass = classOf   -- 测试用
  local F = {}
  for _, k in ipairs({ "engLo", "engHi", "engSub", "cabLo", "cabHi", "engGas" }) do F[k] = (SL[k] and SL[k].f0) or 100 end

  -- 开局先把会用到的载进来（坐上车那一刻就有）：进了战斗 / 试驾读条时
  local GROUND = { "engLo", "engHi", "engSub", "cabLo", "cabHi", "trkRattle", "trkRoll", "trkSqueak", "dirtSlide", "turretMot", "squeal", "groan", "dieselStart", "airBrake",
    "mslMotor", "fireBig", "fireCrk", "fixRatchet", "fixImpact", "fixHammer", "extinguish", "pressure", "tyreRoad", "tyreDirt" }
  local AIR = { "jetBody", "jetLow", "jetRumble", "turbine", "hueyLoop", "cockpitAir", "servo", "breathIn", "breathOut", "mslMotor" }
  local fetched = {}
  function G.engFetch(list)
    for _, k in ipairs(list == "air" and AIR or GROUND) do
      if not fetched[k] then fetched[k] = true has(k) end
    end
  end

  ---------------------------------------------------------------- 自己开的车
  local own = nil
  local dying = {}   -- 刚熄火的：音调往下掉、一秒里没声
  local HARD = {}
  for _, m in ipairs({ "Concrete", "Asphalt", "Cobblestone", "Limestone", "Rock", "Slate", "WoodPlanks", "Pavement", "Basalt" }) do
    local ok, e = pcall(function() return Enum.Material[m] end)
    if ok and e then HARD[e] = true end
  end
  local hardSurf = nil
  local function hardOf(sf)   -- 路面硬不硬（0 软、1 硬）：Drive 的 st.surf 是 G.driveSurf 里的那张表
    if not sf then return 0.4 end
    if not hardSurf then
      hardSurf = {}
      for m, t in pairs(G.driveSurf or {}) do
        local h = HARD[m] and 1 or ((m == Enum.Material.Ground) and 0.55 or 0.12)
        hardSurf[t] = math.max(hardSurf[t] or 0, h)
      end
    end
    return hardSurf[sf] or 0.45
  end

  function G.engOwnReady(d)
    local c = classOf(d)
    if c.n == "turb" then return has("turbine", "engSub") end
    if c.n == "petrol" then return has("engGas") end
    return has("engLo", "engHi")
  end
  function G.engOwnStop(broken)
    local o = own
    own = nil
    if not o then return end
    o.t1 = os.clock()
    o.dur = broken and 0.3 or 1.1
    table.insert(dying, o)
    if not broken and o.c.n == "turb" then once("turbStop", 1, lv(-26) / lv(-25), groups().out) end
  end
  function G.engOwnStart(d, quiet)
    G.engFetch()
    if not G.engOwnReady(d) then return false end
    local g = groups()
    local c = classOf(d)
    own = { d = d, c = c, t0 = os.clock(), L = {}, load = 0, ins = 0, spin = quiet and 1 or 0 }
    own.quiet = quiet == true
    -- 起动声：柴油机带一下、着了、冲上去；燃气轮机从低往上爬
    if not quiet then
      if c.n == "turb" then own.st = once("turbStart", 1, 1, g.out)
      else own.st = once("dieselStart", (c.wheel or (d.mass or 40) < 26) and 1.12 or ((c.n == "petrol") and 1.06 or 1), 1, g.out) end
    end
    return true
  end
  local function layer(o, key, group, at)
    if o.L[key] == nil and (o.tryT == nil or o.tryT[key] == nil or o.tryT[key] < os.clock()) then
      local l = loop(key, SS, group, at)
      if l then o.L[key] = l
      else
        o.tryT = o.tryT or {}
        o.tryT[key] = os.clock() + 1   -- 没载上：过一秒再看
      end
    end
    return o.L[key]
  end
  local function put(o, key, group, mult, speed)
    if mult < 0.0008 and not o.L[key] then return end
    local l = layer(o, key, group, math.random() * 0.6)
    if l then l.set(mult, speed) end
  end

  -- r 转速 0～1（怠速 0.2 上下）、thr 油门 0～1、spd 车速占极速几成；st 是 G.drive
  function G.engOwnStep(dt, r, thr, spd, st)
    local o = own
    if not o then return end
    local c, d, g = o.c, o.d, groups()
    local now = os.clock()
    local age = now - o.t0
    local wake = o.st and smooth(0.9, 2.4, age) or smooth(0, 0.8, age)   -- 起动声放到一半，运转声接上
    if thr > 0.1 then o.hurry = (o.hurry or 0) + dt * 1.4 end
    wake = math.max(wake, smooth(0, 1, o.hurry or 0))
    local cut = st and st.gb and (st.gb.cut or 0) > 0
    local wantLoad = cut and 0 or thr * clamp(1.05 - spd * 0.55, 0.35, 1)
    o.load += (wantLoad - o.load) * math.min(1, dt * (cut and 14 or 5))
    local load = o.load
    local inside = st and ((st.sight and true) or (G.interiorOn and G.interiorOn() and true)) or false
    o.ins += ((inside and 1 or 0) - o.ins) * math.min(1, dt * 9)
    local ins = o.ins
    local x = clamp((r - 0.18) / 0.82, 0, 1)
    -- 活的：怠速轻轻地不匀，踩着油门顶不上转速时抖一点
    local wob = 1 + 0.007 * math.noise(now * 2.3, 3.1) + 0.004 * math.noise(now * 9.1, 7.7) * (1 - x)
    local f = (c.f0 + (c.f1 - c.f0) * x) * wob * (0.55 + 0.45 * wake)
    local eng = lv(-29.5 + c.k + 4.5 * x + 4.5 * load) * wake
    local vOut, vIn = 1 - 0.62 * ins, ins
    if c.n == "turb" then
      -- 燃气轮机：尖啸（怠速也高）+ 排气的呼呼声 + 垫底的低频；转速先上去、车才动
      local sp = 0.62 + 0.36 * x + 0.05 * load
      put(o, "turbine", g.out, lv(-31 + 5 * x + 2.5 * load) * wake * vOut, sp * (0.6 + 0.4 * wake) * wob)
      put(o, "jetBody", g.out, lv(-33 + 5 * x + 4 * load) * wake * vOut, (0.62 + 0.3 * x) * wob)
      put(o, "engSub", g.out, lv(-33 + 3 * x + 4 * load) * wake, (0.78 + 0.5 * x) * wob)
      put(o, "cabLo", g.cab, lv(-32 + 4 * x) * wake * vIn, (0.8 + 0.45 * x) * wob)
    else
      local hi = smooth(0.3, 0.68, x)   -- 低转 → 高转两条录音（按能量交叉）
      local a, b = math.sqrt(1 - hi), math.sqrt(hi)
      if c.n == "petrol" then
        put(o, "engGas", g.out, eng * vOut * 1.05, f / F.engGas)
        put(o, "engLo", g.out, eng * vOut * 0.35 * b, f / F.engLo)
      else
        put(o, "engLo", g.out, eng * vOut * a, f / F.engLo)
        put(o, "engHi", g.out, eng * vOut * b * 0.92, f / F.engHi)
      end
      put(o, "cabLo", g.cab, eng * vIn * a * 0.9, f / F.cabLo)
      put(o, "cabHi", g.cab, eng * vIn * b * 0.8, f / F.cabHi)
      -- 垫底的低频：带着负载才顶出来（轮式的轻）
      put(o, "engSub", g.out, eng * (c.wheel and 0.3 or 0.55) * (0.5 + 0.6 * load), clamp(f / F.engSub, 0.62, 1.7))
      if (c.turbo or 0) > 0 then   -- 增压器：只在带负载、转速上去时有很细的一丝（11-22 用户嫌呼啸声怪：压到 −41 以下）
        put(o, "turbine", g.out, lv(-54 + 13 * smooth(0.25, 1, x) * clamp(load * 1.3, 0, 1)) * wake * vOut * c.turbo, 0.8 + 0.5 * x)
      end
    end
    -- 行走部分
    local air = st ~= nil and st.airS ~= nil
    local v = abs(st and st.speed or 0)          -- 格 / 秒
    local roll = air and 0 or smooth(0.3, 9, v)
    local sK = clamp(v / 46, 0, 1.3)              -- 46 格 / 秒 ≈ 60 公里 / 时
    o.hard = (o.hard or 0.4) + (hardOf(st and st.surf) - (o.hard or 0.4)) * math.min(1, dt * 3)
    local yaw = abs(st and st.yawRate or o.yawR or 0)
    if st and st.yaw then   -- 转得多快（弧度 / 秒）
      local dy = (st.yaw - (o.yaw0 or st.yaw) + math.pi) % (2 * math.pi) - math.pi
      o.yaw0 = st.yaw
      if dt > 0 then o.yawR = (o.yawR or 0) + (abs(dy) / dt - (o.yawR or 0)) * math.min(1, dt * 6) end
      yaw = o.yawR
    end
    o.turnK = clamp(yaw / 0.7, 0, 1)
    local slip = (st and not air) and abs(sin(st.slipA or 0)) * clamp(v / 20, 0, 1) or 0
    if c.wheel then
      local vb = lv(-40 + 14 * math.min(sK, 1)) * roll
      put(o, "tyreRoad", g.out, vb * (0.25 + 0.75 * o.hard) * (1 - 0.45 * ins), 0.72 + 0.5 * sK)
      put(o, "tyreDirt", g.out, vb * (1 - o.hard) * 1.1 * (1 - 0.45 * ins), 0.72 + 0.5 * sK)
    else
      local turn = o.turnK
      local moving = math.max(roll, air and 0 or smooth(0.12, 0.6, yaw) * 0.8)   -- 原地转向也哗啦
      local heavy = clamp(((d.mass or 40) - 15) / 40, 0, 1)
      put(o, "trkRattle", g.out, lv(-37 + 11.5 * math.min(sK, 1) + 3.5 * (o.hard - 0.4) + 2 * turn) * moving * (1 - 0.35 * ins), (0.74 + 0.62 * sK) * (1.12 - 0.16 * heavy))
      put(o, "trkRoll", g.out, lv(-34 + 9 * math.min(sK, 1) + 2.5 * heavy) * moving, (0.7 + 0.5 * sK) * (1.12 - 0.18 * heavy))
      put(o, "trkSqueak", g.out, lv(-47 + 6 * turn + 5 * math.min(sK, 1) + 3 * (o.hard - 0.4)) * moving * (1 - 0.6 * ins), 0.62 + 0.34 * sK)
    end
    put(o, "dirtSlide", g.out, smooth(0.08, 0.5, slip) * lv(-25), 0.85 + 0.35 * slip)
    -- 两组：进车里闷、开炮让一让；松油门高音收一点
    local dk = G.duckK and G.duckK() or 1
    local eo, ec = g.outEq, g.cabEq
    local lo, mi, h2 = 2.5 * ins + 1.5 * load * (1 - ins), -5 * ins - 1.5 * (1 - load) * (1 - ins), -19 * ins - 5 * (1 - load) * (1 - ins)
    if abs(eo.HighGain - h2) > 0.15 or abs(eo.LowGain - lo) > 0.15 then eo.LowGain, eo.MidGain, eo.HighGain = lo, mi, h2 end
    dk *= G.volK and G.volK.eng or 1
    if abs((o.dk or -1) - dk) > 0.01 then
      o.dk = dk
      g.out.Volume, g.cab.Volume = dk, dk
    end
    if ec.HighGain ~= -3 then ec.HighGain = -3 end
  end
  function G.engOwnState()   -- 测试用
    if not own then return nil end
    local t = { cls = own.c, load = own.load, ins = own.ins, L = {} }
    for k, l in pairs(own.L) do t.L[k] = { vol = l.s.Volume, base = l.base, speed = l.s.PlaybackSpeed } end
    return t
  end
  function G.engOwnTurn() return own and own.turnK or 0, own and own.load or 0 end

  ---------------------------------------------------------------- 别人的车：3D 的，挂在车的根部件上（View.lua 每帧调）
  --   最近的 8 辆出声：低转 / 高转 + 履带（轮式：轮胎）；900 格（320 米）以内听得到，近了很清楚——打坦克靠听就知道有车过来
  local RON, ROFF, MAXV = 880, 960, 8
  local others, nOther = {}, 0
  local function dropOther(v)
    local o = v.sndO
    if not o then return end
    for _, l in pairs(o.L) do l.kill() end
    v.sndO = nil
    if others[v] then others[v] = nil nOther -= 1 end
  end
  G.engOtherOff = dropOther
  local function farthest()
    local w, wd = nil, -1
    for v, o in pairs(others) do if o.dist > wd then w, wd = v, o.dist end end
    return w, wd
  end
  -- 返回 true：这辆归这里管（View 原来那套不用了）
  function G.engOther(v, d, dist, lit, dt)
    local o = v.sndO
    local root = v.root
    local on = lit and root ~= nil and root.Parent ~= nil and dist < (o and ROFF or RON)
    if not on then
      if o then   -- 熄火 / 开远了：半秒里没声再拆
        o.k -= dt * 2
        if o.k <= 0 or not (root and root.Parent) then dropOther(v) return true end
      else return G.engOwnReady(d) end
    end
    if not o then
      if not G.engOwnReady(d) then return false end
      if nOther >= MAXV then
        local w, wd = farthest()
        if not w or wd < dist + 60 then return true end
        dropOther(w)
      end
      o = { L = {}, k = 0, dist = dist, t = 0, r = 0.2, c = classOf(d), seed = math.random() * 50 }
      v.sndO = o
      others[v] = o
      nOther += 1
    end
    o.dist = dist
    if on then o.k = math.min(1, o.k + dt * 1.6) end
    o.t -= dt
    if o.t > 0 then return true end
    local step = (dist < 260) and 0.05 or 0.1
    o.t = step
    local c = o.c
    local vmax = math.max(d.speed or 30, 1)
    local v0 = abs(v.speed or 0)
    local sp = clamp(v0 / vmax, 0, 1)
    local acc = clamp(math.max(0, (v.accel or 0) * ((v.speed or 0) >= 0 and 1 or -1)) / 6, 0, 1)
    -- 转速：车速在各档里往上走（没有它的变速箱数据：按四档估）
    local gear = sp * 4 * 0.98
    local inG = (sp > 0.03) and (gear - math.floor(gear)) or 0
    local want = (sp > 0.03) and (0.34 + 0.42 * inG + 0.2 * acc) or (0.05 + 0.25 * acc)
    o.r += (want - o.r) * math.min(1, step * 4)
    local x = clamp(o.r, 0, 1)
    local now = os.clock()
    local wob = 1 + 0.01 * math.noise(now * 2.1 + o.seed, 1.7)
    local f = (c.f0 + (c.f1 - c.f0) * x) * wob
    local e = lv(-19 + c.k + 3.5 * x + 4 * acc) * o.k
    local function ly(key, mult, speed, mn, mx)
      local l = o.L[key]
      if not l then
        if mult < 0.01 then return end
        l = loop(key, root, nil, math.random() * 0.7)
        if not l then return end
        l.s.RollOffMode = Enum.RollOffMode.InverseTapered
        l.s.RollOffMinDistance, l.s.RollOffMaxDistance = mn, mx
        o.L[key] = l
      end
      l.set(mult, speed)
    end
    if c.n == "turb" then
      ly("turbine", lv(-20 + 4 * x + 2 * acc) * o.k, (0.62 + 0.36 * x) * wob, 26, 960)
      ly("engSub", lv(-20 + 3 * x + 3 * acc) * o.k, 0.78 + 0.5 * x, 26, 700)
    else
      local hi = smooth(0.3, 0.68, x)
      if c.n == "petrol" then ly("engGas", e, f / F.engGas, 24, 960)
      else
        ly("engLo", e * math.sqrt(1 - hi), f / F.engLo, 24, 960)
        ly("engHi", e * math.sqrt(hi) * 0.92, f / F.engHi, 24, 960)
      end
    end
    local sK = clamp(v0 / 46, 0, 1.2)
    local roll = smooth(0.3, 8, v0) * o.k
    if c.wheel then ly("tyreRoad", lv(-32 + 12 * math.min(sK, 1)) * roll, 0.72 + 0.5 * sK, 14, 380)
    else
      ly("trkRattle", lv(-26 + 9 * math.min(sK, 1)) * roll, 0.78 + 0.6 * sK, 20, 760)
      if dist < 420 then ly("trkRoll", lv(-24 + 7 * math.min(sK, 1)) * roll, 0.72 + 0.5 * sK, 18, 520) end
    end
    return true
  end
  function G.engOtherState()   -- 测试用
    local n, s = 0, 0
    for _, o in pairs(others) do n += 1 for _ in pairs(o.L) do s += 1 end end
    return n, s
  end

  ---------------------------------------------------------------- 自己开 / 坐的飞机
  local air = nil
  function G.airOwnStop()
    local a = air
    air = nil
    if not a then return end
    a.t1, a.dur, a.air = os.clock(), 0.8, true
    table.insert(dying, a)
  end
  local function bladeHz(d)
    local ro = d.rotor
    if not ro then return 19.3, 4 end
    local f = (ro.blades or 4) * (ro.rpm or 270) / 60
    local r2 = d.rotor2
    if r2 and r2.hub and ro.hub and abs(r2.hub.Z - ro.hub.Z) < 6 then f *= 1.15 end   -- 共轴双桨：上下两层桨叶交叉着拍
    return f, ro.blades or 4
  end
  G.rotorHz = bladeHz
  -- 旋翼：录音是 10.84 赫兹的两片桨；多片桨叠两份、错开半个桨叶周期（21.68 赫兹），再按真的频率变速
  local HP = 0.5 / ((SL.hueyLoop and SL.hueyLoop.f0) or 10.84)   -- 半个桨叶周期（录音里的秒）
  local function rotorLayers(o, parent, group, d, setup)
    if o.hu or not has("hueyLoop") then return o.hu ~= nil end
    local a = loop("hueyLoop", parent, group)
    if not a then return false end
    local hz, n = bladeHz(d)
    o.hu = a
    if setup then setup(a) end
    if n > 2 then
      -- 两份必须是同一条录音：错开的量才准
      local b = G.realLoop and { s = a.s:Clone() } or nil
      if b then
        b.s.Volume = 0
        if group then b.s.SoundGroup = group else b.s.SoundGroup = a.s.SoundGroup end
        b.s.Parent = a.s.Parent
        b.s:Play()
        o.hu2 = b
      end
      o.huK = hz / 21.68
    else o.huK = hz / 10.84 end
    o.huK = clamp(o.huK, 0.55, 1.5)
    o.syncT = 0
    return true
  end
  local function rotorSet(o, mult, k, now)
    if not o.hu then return end
    local sp = o.huK * k
    o.hu.set(mult * (o.hu2 and 0.75 or 1), sp)
    local b = o.hu2
    if b then
      b.s.Volume, b.s.PlaybackSpeed = o.hu.s.Volume, o.hu.s.PlaybackSpeed
      if now >= o.syncT then   -- 两份错开的量漂了才对一下（对一下会有很轻的一咔）
        o.syncT = now + 2.5
        local lp = o.hu.s.LoopRegion
        local ta, tb = o.hu.s.TimePosition, b.s.TimePosition
        local per = 2 * HP
        local e = ((tb - ta) % per) - HP
        if abs(e) > 0.016 and lp then
          local want = ta + HP
          if want > lp.Max then want -= (lp.Max - lp.Min) end
          pcall(function() b.s.TimePosition = want end)
        end
      end
    end
  end
  function G.airOwnReady(d)
    if d.kind == "jet" and not d.prop then return has("jetBody", "turbine") end
    if d.kind == "jet" then return has("engGas") end
    return has("hueyLoop")
  end
  function G.airOwnStart(d)
    G.engFetch("air")
    if not G.airOwnReady(d) then return false end
    air = { d = d, L = {}, t0 = os.clock(), ins = 0, tq = 0, ab = 0 }
    return true
  end
  -- q：油门 0～1.3（大于 1 是加力）；die 0～1 停车；rough 受伤 0～1；load 直升机扭矩；rpmK 旋翼转速占几成；cock 座舱视角
  function G.airOwnStep(dt, st, q, die, rough, load, rpmK, cock)
    local o = air
    if not o then return end
    local g = groups()
    local d = o.d
    local now = os.clock()
    local wake = smooth(0, 1.2, now - o.t0)
    o.ins += ((cock and 1 or 0) - o.ins) * math.min(1, dt * 6)
    local ins = o.ins
    local alive = 1 - die
    local shake = 1 - 0.12 * rough + 0.05 * rough * sin(now * 23)
    if d.kind == "jet" and not d.prop then
      o.tq += (math.min(q, 1) - o.tq) * math.min(1, dt * 3)
      local ab = clamp((q - 1.0) / 0.12, 0, 1)
      if ab > 0.5 and o.ab < 0.2 and not (o.abT and now - o.abT < 3) then   -- 点加力那一下：低低的一记
        o.abT = now
        once("hullBoom", 0.7, 0.55, g.out)
      end
      o.ab += (ab - o.ab) * math.min(1, dt * 4)
      local tq = o.tq
      local mach = clamp(((st.vel and st.vel.Magnitude) or 0) / 952, 0, 2)
      -- 比声速快：发动机的声音追不上来，只剩机身传过来的
      local out = (1 - 0.55 * ins) * (1 - 0.35 * smooth(0.95, 1.1, mach))
      local w = wake * alive
      put(o, "jetBody", g.out, lv(-35.5 + 6.5 * tq + 2 * o.ab) * w * out, (0.8 + 0.34 * tq + 0.05 * o.ab) * (1 - 0.45 * die) * shake)
      put(o, "jetRumble", g.out, lv(-39 + 6 * tq + 3 * o.ab) * w * out, (0.85 + 0.25 * tq) * (1 - 0.4 * die))
      put(o, "jetLow", g.out, lv(-28.5) * o.ab * w * (1 - 0.35 * ins), 0.9 + 0.12 * o.ab)
      put(o, "turbine", g.out, lv(-43.5 + 4.5 * tq) * w * (1 - 0.3 * ins), (0.7 + 0.34 * tq) * (1 - 0.6 * die) * shake)
      put(o, "cockpitAir", g.cab, lv(-34 + 6 * clamp(mach, 0, 1)) * ins * wake, 0.92 + 0.16 * clamp(mach, 0, 1.4))
    elseif d.kind == "jet" then   -- 螺旋桨的
      o.tq += (math.min(q, 1) - o.tq) * math.min(1, dt * 3)
      put(o, "engGas", g.out, lv(-33 + 5 * o.tq) * wake * alive * (1 - 0.4 * ins), (0.95 + 0.35 * o.tq) * (1 - 0.5 * die) * shake)
      put(o, "turbine", g.out, lv(-43 + 3 * o.tq) * wake * alive, 0.75 + 0.2 * o.tq)
    else
      if not o.hu then rotorLayers(o, SS, g.out, d) end
      local rk = clamp(rpmK, 0, 1.1)
      rotorSet(o, lv(-31 + 4.5 * load) * wake * smooth(0.05, 0.5, rk) * (1 - 0.35 * ins), math.max(rk, 0.12), now)
      put(o, "turbine", g.out, lv(-42 + 4 * load) * wake * alive * smooth(0.1, 0.8, rk) * (1 - 0.2 * ins), (0.74 + 0.2 * rk) * (1 - 0.5 * die) * shake)
      put(o, "cockpitAir", g.cab, lv(-37) * ins * wake, 0.9)
      put(o, "cabLo", g.cab, lv(-36 + 3 * load) * ins * wake * rk, 1.1)
    end
    local eo = g.outEq
    local h2, mi = -7 - 11 * ins, -1.5 - 3 * ins   -- 刺耳的高频一直压着（12-03「飞机发动机太吵」）
    if abs(eo.HighGain - h2) > 0.15 then eo.LowGain, eo.MidGain, eo.HighGain = 1.5 * ins, mi, h2 end
    local dk = G.duckK and G.duckK() or 1
    dk *= G.volK and G.volK.eng or 1
    if abs((o.dk or -1) - dk) > 0.01 then
      o.dk = dk
      g.out.Volume, g.cab.Volume = dk, dk
    end
  end
  function G.airOwnState()   -- 测试用
    if not air then return nil end
    local t = { ab = air.ab, L = {}, huK = air.huK }
    for k, l in pairs(air.L) do t.L[k] = { vol = l.s.Volume, base = l.base, speed = l.s.PlaybackSpeed } end
    if air.hu then t.L.hueyLoop = { vol = air.hu.s.Volume, base = air.hu.base, speed = air.hu.s.PlaybackSpeed, two = air.hu2 ~= nil } end
    return t
  end
  -- 别人的飞机（AirSound.lua）要的零件
  G.engLoop, G.engLv, G.engHas, G.rotorLayers, G.rotorSet = loop, lv, has, rotorLayers, rotorSet

  ---------------------------------------------------------------- 每帧：熄火的往下掉
  function G.stepEngineSnd()
    if #dying == 0 then return end
    local now = os.clock()
    for i = #dying, 1, -1 do
      local o = dying[i]
      local k = 1 - (now - o.t1) / o.dur
      if k <= 0 then
        for _, l in pairs(o.L) do l.kill() end
        if o.hu then o.hu.kill() end
        if o.hu2 then o.hu2.s:Destroy() end
        table.remove(dying, i)
      else
        for key, l in pairs(o.L) do
          l.v0, l.p0 = l.v0 or l.s.Volume, l.p0 or l.s.PlaybackSpeed
          local eng = key ~= "trkRattle" and key ~= "trkRoll" and key ~= "tyreRoad"
          l.s.Volume = l.v0 * k * k
          l.s.PlaybackSpeed = l.p0 * (eng and (0.42 + 0.58 * k) or 1)
        end
        if o.hu then
          o.huV = o.huV or o.hu.s.Volume
          o.hu.s.Volume = o.huV * k
          if o.hu2 then o.hu2.s.Volume = o.huV * k end
        end
      end
    end
  end
end

return EngineSnd

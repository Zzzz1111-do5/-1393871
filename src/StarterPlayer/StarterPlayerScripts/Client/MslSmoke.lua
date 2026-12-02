--!native
--!optimize 2
-- Roblox全面大战场（客户端）——导弹 / 火箭弹的尾焰、尾烟（用户 11-28「然后导弹尾烟不够真实」）
--   原来（Fx.lua）：每隔几十毫秒在弹尾放一颗实心的白球、补间放大变透明——飞得快的弹（一秒两三千格）球和球之间隔着几十上百格，
--   天上是一串断开的珠子；烟不胀开、不翻、不飘，颜色一样，硬邦邦一颗颗。现在照真的固体火箭发动机的烟：
--   · 尾焰：喷口一截白黄 → 橙的火舌（Trail，最长几格：跟着弹走，不随速度拖长），原来那颗发光球是喷口的亮点
--   · 烟带（Trail）：一帧一段连着画，再快也不断；刚出来细、密，带一点火光映的暖色，越老越宽、越淡、越灰。挂在天上多久按发动机（AirDefs smoke）：
--       low 低烟发动机（AIM-120、霹雳-15、AIM-9X）细、淡、一秒多就散；med 一般（R-27、霹雳-12、反坦克导弹）；
--       heavy 老式发动机 / 助推器（霹雳-2、AIM-54、陶、舰艇导弹的助推器）又粗又浓、挂六七秒
--   · 烟团（ParticleEmitter，自带的柔边烟贴图）：每帧在这一帧飞过的那一段里撒几团——小零件拉成那一段那么长，粒子在它里面随机出生，
--       所以再快也是连着的；一团团往外胀、慢慢转、顺风飘、往上浮一点，烟带外面一层翻滚的毛边。撒多少按飞了多远（不按时间），
--       每秒有上限（飞得快就稀一点），按 G.perfK、离镜头远近、同时在飘的总量少撒
--   · 助推 + 续航的发动机（AirDefs mt = "bs"）：前 35% 燃烧时间是助推段，烟和火舌都浓、长；续航段细一点、淡一点（另起一条烟带：
--       Trail 的宽度 / 透明度曲线一改，已经画出去的那一截也跟着变）；双脉冲第二次点火重新冒烟
--   · 发动机一关（烧完、还没点火的抛射弹）：火舌灭、不再冒烟，已经冒出去的烟照样慢慢散；弹打中了 / 没了也一样（小零件留到烟散完）
--   · 发射器一枚弹几个：飞过 500 格或者 1.2 秒换一个新的（旧的停在原地不挪，粒子到寿命才收——同 VfxLib 的规矩：长寿命的烟不跟着零件跑远）
--   用户 11-28「尾烟还是不像战雷」：战雷的导弹尾烟又浓又白、在天上挂很久（看得清整条弹道），被太阳照着，越老越宽、越淡、越灰——
--   · 挂得久：低烟 5 秒、一般 14 秒、浓烟 22 秒（原来 1.3 / 3.4 / 6.5 秒，烟还没看清就没了）
--   · 粗：出来就一两米、头一两秒胀开，浓烟挂到最后十来米粗（原来不到一米、最多三米——一两公里外看只剩一根发丝）
--   · 烟带两层（同一条中线）：里层浓、窄，外层宽、淡——里浓外淡叠出虚的边（原来一条硬边的平带子）
--   · 烟团大一点、活得跟烟带一样久，撒在烟带四周，一团团慢慢胀开、转、往上飘一点：烟带外面一层翻滚的毛边
--   用户 11-30「导弹不要带一个白色的光带」：烟带（Trail）是引擎画的一条面向镜头的平带子——边是硬的、宽窄浓淡一样、被太阳照着发白，
--   从发射一直拉到目标，看着就是一条白光带，不像烟。现在不画烟带了，整条烟都是烟团：
--   · 撒得密：一团出生就比相邻两团的间隔大（低烟 / 一般 / 浓烟 5 / 4.5 / 5 格一团，出生 3.6 / 5 / 7 格），一出来就胀开（0.3 秒胀到 1.8 倍），
--     团和团叠着连成一条软边的烟——不是一颗颗珠子，也不是一条带子
--   · 助推段浓、粗，续航段淡、细（各用自己的发射器）；喷口那一点暖色（火光映的），越老越灰
--   · 不卡：同时在飘的烟团上限 1400（多了按比例少撒），离镜头一千六百格外少撒六成、四千格外只撒一成半；画质低再少一半
--   贴图只用 Roblox 自带的（VfxLib.TX.SMOKE），不上传图片
local MslSmoke = {}

function MslSmoke.new(G, FXF, VL)
  local M = {}
  local V, RGB = Vector3.new, Color3.fromRGB
  local NSK, CSK = NumberSequenceKeypoint.new, ColorSequenceKeypoint.new
  local Debris = game:GetService("Debris")
  local SMOKE_TEX = (VL and VL.TX and VL.TX.SMOKE) or "rbxasset://textures/particles/smoke_main.dds"
  M.stat = { trails = 0, emitters = 0, emitted = 0, live = 0, holders = 0 }

  -- 三档（格；1 米 = 2.8 格）：w 烟多粗（发射器的小零件横截面）、gap 每飞几格撒一团（比出生的大小小：团和团叠着连起来）、
  --   nps 每秒最多几团、pl 烟团寿命、ps 烟团 出生 / 一会儿 / 最后 多大、ptr 烟团起始透明度（贴图本身 alpha 只到 0.33）；flame 火舌多长（× 弹径系数）
  --   低烟发动机（AIM-120、霹雳-15、AIM-9X）细、淡、两三秒就散；一般的（R-27、反坦克导弹）挂七八秒；浓烟（老式发动机、助推器）挂十几秒
  local CLS = {
    -- 12-02 用户「那个白色烟雾也弄的淡一点」：起始透明度都往上提（低烟 0.62 → 0.74、一般 0.22 → 0.45、浓烟 0.12 → 0.32）
    low = { w = 1.4, gap = 5, nps = 200, pl = { 2, 3.5 }, ps = { 3.6, 7.5, 12 }, ptr = 0.74, flame = 2.4 },
    med = { w = 2.4, gap = 4.5, nps = 330, pl = { 6, 9 }, ps = { 5, 13, 28 }, ptr = 0.45, flame = 3.4 },
    heavy = { w = 3.2, gap = 5, nps = 330, pl = { 10, 14 }, ps = { 7, 18, 38 }, ptr = 0.32, flame = 4.4 },
  }
  M.CLS = CLS
  local WARM, FRESH, MID, OLD = RGB(255, 226, 190), RGB(244, 244, 240), RGB(228, 228, 226), RGB(196, 198, 204)   -- 老了偏灰、带一点冷色

  local function holder(name)
    local p = Instance.new("Part")
    p.Name = name
    p.Size = V(0.2, 0.2, 0.2)
    p.Transparency = 1
    p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
    p.Parent = FXF
    M.stat.holders += 1
    return p
  end
  local function attachPair(h, half)
    local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
    a0.Position, a1.Position = V(-half, 0, 0), V(half, 0, 0)
    a0.Parent, a1.Parent = h, h
    return a0, a1
  end
  local function nsq(...)   -- (t, v, t, v …)
    local a, kp = { ... }, {}
    for i = 1, #a, 2 do kp[#kp + 1] = NSK(a[i], a[i + 1]) end
    return NumberSequence.new(kp)
  end
  local function csq(...)
    local a, kp = { ... }, {}
    for i = 1, #a, 2 do kp[#kp + 1] = CSK(a[i], a[i + 1]) end
    return ColorSequence.new(kp)
  end

  -- 火舌：喷口往后一截，最长 len 格，宽 fw（橙黄的火，不是白的：喷口那一点亮的是 Fx 的发光球）
  local function flameTrail(S, len, fw)
    local a0, a1 = attachPair(S.h, fw / 2)
    local tr = Instance.new("Trail")
    tr.Attachment0, tr.Attachment1 = a0, a1
    tr.FaceCamera = true
    tr.Lifetime = 0.12
    tr.MinLength = 0.1
    tr.MaxLength = len
    tr.Transparency = nsq(0, 0.05, 0.45, 0.3, 1, 1)
    tr.WidthScale = nsq(0, 1, 1, 0.22)
    tr.Color = csq(0, RGB(255, 236, 190), 0.35, RGB(255, 190, 100), 1, RGB(255, 120, 48))
    tr.LightEmission, tr.LightInfluence = 1, 0
    tr.Parent = S.h
    M.stat.trails += 1
    return tr
  end
  -- 烟团发射器（一个只在一段路上撒）：c 档、k 粗细倍数、tk 透明度往上加（续航段淡一点）
  local function puffEmitter(c, key, k, tk)
    local h = holder("MslSmokeE")
    local pe = Instance.new("ParticleEmitter")
    pe.Texture = SMOKE_TEX
    pe.Rate = 0
    pe.Lifetime = NumberRange.new(c.pl[1], c.pl[2])
    pe.Speed = NumberRange.new(0.4, 1.8)
    pe.SpreadAngle = Vector2.new(180, 180)
    pe.Drag = 0.8   -- 往外胀一点就停住（活十几秒也不会飘远）
    local acc = V(0, 0.5, 0)   -- 热烟往上浮一点
    if VL and VL.wind and VL.wind().Magnitude < 0.5 then acc += V(1.2, 0, 0.6) end   -- 地图没设风：补一点水平的
    pe.Acceleration = acc
    local s0, s1, s2 = c.ps[1] * k, c.ps[2] * k, c.ps[3] * k
    pe.Size = nsq(0, s0, 0.04, s0 * 1.8, 0.3, s1, 1, s2)   -- 一出来就胀开（真的烟出喷口就翻开）：相邻两团马上叠上
    local t0 = math.min(0.95, c.ptr + (tk or 0))
    pe.Transparency = nsq(0, t0, 0.5, t0 + (1 - t0) * 0.45, 1, 1)
    pe.Color = csq(0, WARM, 0.03, FRESH, 0.45, MID, 1, OLD)
    pe.Rotation = NumberRange.new(0, 360)
    pe.RotSpeed = NumberRange.new(-8, 8)
    pe.LightEmission, pe.LightInfluence = 0, 1   -- 烟受光照（夜里不自己发白）
    pe.EmissionDirection = Enum.NormalId.Top
    pcall(function()
      pe.Shape = Enum.ParticleEmitterShape.Box
      pe.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
    end)
    pcall(function() pe.WindAffectsDrag = true end)
    pe.Parent = h
    M.stat.emitters += 1
    return { h = h, pe = pe, t0 = os.clock(), path = 0, c = c, key = key, k = k }
  end
  local function retireEmitter(E)
    if not E then return end
    Debris:AddItem(E.h, E.c.pl[2] + 0.5)
  end

  -- 同时在飘的烟团（估个数：每帧按平均寿命衰减）——多了少撒
  local live, LIVE_MAX = 0, 1400
  M.LIVE_MAX = LIVE_MAX
  local cam = workspace.CurrentCamera

  -- s：Fx 的一枚弹（flying 项）；cf 弹的 CFrame（朝飞的方向）；back 弹尾离 cf 多远；on 发动机开着；cls 档；ph 1 一般 / "boost" / "sus"；
  --   d 弹径（格，火舌按它粗细）
  function M.step(s, cf, back, dt, on, cls, ph, d)
    local c = CLS[cls] or CLS.med
    local S = s.sm
    if not S then
      if not on then return end
      S = { h = holder("MslSmokeT"), last = nil }
      s.sm = S
    end
    local p = cf.Position - cf.LookVector * back
    S.h.CFrame = CFrame.new(p)
    live = live * math.exp(-dt / 8)   -- 烟团活几秒到十几秒
    M.stat.live = live
    -- 发动机关了：火舌灭、不再冒烟，已经冒出去的慢慢散
    if not on then
      if S.flame then S.flame.Enabled = false end
      if S.E then retireEmitter(S.E) S.E = nil end
      S.last = nil
      return
    end
    local fk = (ph == "boost") and 1.3 or ((ph == "sus") and 0.7 or 1)
    local dk = math.clamp((d or 0.8) / 0.8, 0.6, 2.2)
    if not S.flame then S.flame = flameTrail(S, c.flame * fk * dk, math.max(0.45, (d or 0.8) * 1.25)) end
    S.flame.Enabled = true
    S.flame.MaxLength = c.flame * fk * dk
    -- 导弹视角正跟着这一枚（MslCam.lua 记 s.camFollow）：不撒烟团——镜头贴在弹后面，等于钻在自己的烟里飞：
    --   画面上一条白带（12-02 用户「导弹视角里的白条」），几十团大烟叠在镜头前面也卡（「观看导弹的时候有点卡」）
    if s.camFollow then
      S.last = p
      return
    end
    -- 烟团：这一帧飞过的那一段
    if S.last then
      local seg = p - S.last
      local L = seg.Magnitude
      if L > 0.05 then
        local key = cls .. "_" .. tostring(ph or 1)
        local E = S.E
        if not E or E.key ~= key or E.path > 500 or os.clock() - E.t0 > 1.2 then   -- 换一个新的发射器（旧的停在原地）；助推 → 续航换一个细的、淡的
          retireEmitter(E)
          E = puffEmitter(c, key, (ph == "boost") and 1.15 or ((ph == "sus") and 0.75 or 1), (ph == "sus") and 0.15 or 0)
          S.E = E
        end
        E.path += L
        local want = L / (c.gap * E.k)   -- 细的续航段团小，间隔跟着小（照样连着）
        local pk = G.perfK or 1
        local k = math.clamp(pk, 0.4, 1.2) * ((pk < 0.7) and 0.5 or 1)   -- 画质低（自动降档、设置里选「低」）：再少一半
        if cam then
          local dist = (cam.CFrame.Position - p).Magnitude
          if dist > 4000 then k *= 0.15 elseif dist > 1600 then k *= 0.4 end   -- 远处一团只有几个像素：少撒，照样看得见一条
        end
        if live > LIVE_MAX then k *= LIVE_MAX / live end
        S.carry = (S.carry or 0) + math.min(want, c.nps * dt * 1.5 + 1) * k
        local n = math.floor(S.carry)
        if n > 0 then
          S.carry -= n
          local wb = c.w * E.k
          E.h.Size = V(wb, wb, math.max(L, 0.2))
          E.h.CFrame = CFrame.lookAt(S.last + seg / 2, p)
          E.pe:Emit(n)
          live += n
          M.stat.emitted += n
        end
      end
    end
    S.last = p
  end

  -- 弹没了（打中、自毁、出了范围）：不再冒烟，烟团留到散完再收（发射器的小零件按烟团寿命收）
  function M.stop(s)
    local S = s.sm
    if not S then return end
    s.sm = nil
    if S.flame then S.flame.Enabled = false end
    Debris:AddItem(S.h, 0.5)
    retireEmitter(S.E)
  end
  return M
end

return MslSmoke

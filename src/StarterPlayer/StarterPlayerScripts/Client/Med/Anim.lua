--!optimize 2
-- 「铁冠」客户端：骨骼动作播放器。数据是 ReplicatedStorage.MedAnim（tools/med/anim2lua.py 生成：每帧每根骨头相对静止姿势的旋转、位移）。
--   导入的模型（蒙皮 MeshPart + Bone）：开服时拿模型里骨头的静止位置跟数据里的静止姿势对一下，自动认出导入时的换算
--     （整体朝向、缩放 G，每根骨头的轴向差 O），之后每帧 Bone.Transform = O⁻¹ × Δ × O（不依赖 Studio 导入器具体怎么摆骨头）。
--   没导入模型（Studio 里刚打开、还没导）：用零件拼一个人（躯干、头、四肢、兵器），同一套动作数据自己算正向运动学摆零件——动作照样看得到。
--   一个人身上的层：脚下的走跑（idle / 走 / 小跑 / 冲刺按速度混合，同一个步伐相位，脚不打滑）→ 上半身换成拿兵器的姿势（扛矛……）→
--     动作层（出手、挡、挨打、倒下、拉弓）淡入淡出盖上去；倒下的停在最后一帧（尸体）。
local Anim = {}

function Anim.init(C)
  local RS = game:GetService("ReplicatedStorage")
  local DATA = require(RS:WaitForChild("MedAnim"))
  local D = C.D
  local CFn, V3 = CFrame.new, Vector3.new
  local IDENT = CFn()
  local sqrt, floor, min, max, byte, sub = math.sqrt, math.floor, math.min, math.max, string.byte, string.sub
  local FPS = DATA.fps or 24
  C.animData = DATA

  ---------------------------------------------------------------- 骨架
  local SK = {}
  for name, sk in pairs(DATA.sk) do
    local o = { name = name, bones = sk.bones, parent = sk.parent, idx = {}, restL = {}, restW = {}, n = #sk.bones }
    for i, b in ipairs(sk.bones) do
      o.idx[b] = i
      local r = sk.rest[i]
      o.restL[i] = CFn(r[1], r[2], r[3], r[4], r[5], r[6], r[7])
    end
    for i = 1, o.n do
      local p = sk.parent[i]
      o.restW[i] = (p > 0) and (o.restW[p] * o.restL[i]) or o.restL[i]
    end
    SK[name] = o
  end
  Anim.SK = SK

  -- 上半身（动作层只盖上半身时用）：spine_02 往上
  local UPPER = {}
  do
    local men = SK.men
    local up = { spine_02 = true }
    for i = 1, men.n do
      local p = men.parent[i]
      if up[men.bones[i]] or (p > 0 and UPPER[p]) then UPPER[i] = true end
    end
  end
  Anim.UPPER = UPPER

  ---------------------------------------------------------------- 解码（按需：第一次用到那个动作才解）
  local B = {}
  for i = 1, 64 do B[byte(D.B64, i)] = i - 1 end
  local function dec(s, p) return (B[byte(s, p)] * 64 + B[byte(s, p + 1)]) / 4095 end

  local cache = {}   -- [换算的 key][动作名] = 解好的
  local function decode(name, conv)
    local key = conv and conv.key or "raw"
    local cc = cache[key]
    if not cc then cc = {} cache[key] = cc end
    local hit = cc[name]
    if hit ~= nil then return hit or nil end
    local c = DATA.clips[name]
    if not c then cc[name] = false return nil end
    local sk = SK[c.sk]
    local k = conv and conv.k or 1
    local out = { name = name, n = c.n, len = (c.n - 1) / FPS, loop = c.loop, ev = c.ev or {}, speed = c.speed, sk = c.sk, f = {}, seat = nil }
    for b = 1, sk.n do
      local rs, ps, pr = c.rot[b], c.pos[b], c.pr[b]
      local tag, ptag = sub(rs, 1, 1), sub(ps, 1, 1)
      if not (tag == "I" and ptag == "N") then
        local nr = (tag == "A") and c.n or 1
        local np = (ptag == "A") and c.n or 1
        local n = max(nr, np)
        local frames = table.create and table.create(n) or {}
        local ob = conv and conv.ob[b]
        local oi = conv and conv.inv[b]
        for f = 1, n do
          local qx, qy, qz, qw = 0, 0, 0, 1
          if tag ~= "I" then
            local fi = (tag == "A") and f or 1
            local p = 2 + (fi - 1) * 6
            qx, qy, qz = dec(rs, p) * 2 - 1, dec(rs, p + 2) * 2 - 1, dec(rs, p + 4) * 2 - 1
            local w2 = 1 - qx * qx - qy * qy - qz * qz
            qw = (w2 > 0) and sqrt(w2) or 0
          end
          local tx, ty, tz = 0, 0, 0
          if ptag == "S" then
            tx, ty, tz = pr[1], pr[2], pr[3]
          elseif ptag == "A" then
            local p = 2 + (f - 1) * 6
            tx = pr[1] + dec(ps, p) * (pr[4] - pr[1])
            ty = pr[2] + dec(ps, p + 2) * (pr[5] - pr[2])
            tz = pr[3] + dec(ps, p + 4) * (pr[6] - pr[3])
          end
          local cf = CFn(tx * k, ty * k, tz * k, qx, qy, qz, qw)
          if ob then cf = oi * cf * ob end
          frames[f] = cf
        end
        out.f[b] = (n == 1) and frames[1] or frames
      end
    end
    if c.seat then
      out.seat = {}
      for f, s in ipairs(c.seat) do out.seat[f] = V3(s[1], s[2], s[3]) end
    end
    cc[name] = out
    return out
  end
  Anim.decode = decode

  function Anim.clip(name) return decode(name, nil) end
  function Anim.len(name)
    local c = DATA.clips[name]
    return c and (c.n - 1) / FPS or 0
  end
  function Anim.ev(name, e)
    local c = DATA.clips[name]
    return c and c.ev and c.ev[e]
  end
  function Anim.speed(name)
    local c = DATA.clips[name]
    return c and c.speed
  end
  Anim.seatUp = DATA.seatUp or 0.58

  -- 某个动作某根骨头在 t 秒的局部 Δ（已换算）
  local function sampleB(cl, b, t)
    local arr = cl.f[b]
    if arr == nil then return IDENT end
    if typeof(arr) == "CFrame" then return arr end
    local n = cl.n
    local fr = t * FPS
    local f0 = floor(fr)
    local a = fr - f0
    if cl.loop then
      f0 = f0 % (n - 1)
    else
      if f0 >= n - 1 then return arr[n] end
      if f0 < 0 then return arr[1] end
    end
    local c0, c1 = arr[f0 + 1], arr[f0 + 2] or arr[1]
    if a < 0.02 then return c0 end
    return c0:Lerp(c1, a)
  end
  Anim.sampleB = sampleB

  ---------------------------------------------------------------- 绑定导入的模型
  -- 返回 bind = { conv = {ob, inv, k, key}, base = CFrame（零件坐标里 glTF 原点在哪 + 朝向修正）, mp = 模板 MeshPart, sk }
  local function frameOf(u, v)
    local y = u.Unit
    local x = (v - y * v:Dot(y)).Unit
    local z = x:Cross(y)
    return CFrame.fromMatrix(V3(), x, y, z)
  end
  function Anim.bind(model, skName)
    local sk = SK[skName]
    if not sk then return nil, "没有骨架 " .. tostring(skName) end
    local mp
    local bones = {}
    for _, d in ipairs(model:GetDescendants()) do
      if d:IsA("MeshPart") and (string.match(d.Name, "^K_") or d.Name == "H_horse") then mp = d end
      if d:IsA("Bone") then bones[d.Name] = d end
    end
    if not mp then return nil, "模型里没有 K_ / H_horse 网格" end
    local lm = (skName == "men") and { "pelvis", "Head", "upperarm_l", "upperarm_r" } or { "Body", "Head", "FrontUpLeg.L", "FrontUpLeg.R" }
    for _, n in ipairs(lm) do
      if not bones[n] then return nil, "缺骨头 " .. n end
    end
    local pcf = mp.CFrame
    local function rp(n) return pcf:PointToObjectSpace(bones[n].WorldPosition) end
    local function gp(n) return sk.restW[sk.idx[n]].Position end
    local ug, vg = gp(lm[2]) - gp(lm[1]), gp(lm[3]) - gp(lm[4])
    local ur, vr = rp(lm[2]) - rp(lm[1]), rp(lm[3]) - rp(lm[4])
    if ug.Magnitude < 1e-4 or ur.Magnitude < 1e-4 then return nil, "骨头位置不对" end
    local Fg, Fr = frameOf(ug, vg), frameOf(ur, vr)
    local G = Fr * Fg:Inverse()          -- glTF 模型空间 → 零件空间（只转不缩）
    local k = ur.Magnitude / ug.Magnitude
    local t0 = rp(lm[1]) - G:VectorToWorldSpace(gp(lm[1]) * k)   -- glTF 原点（两脚中间地面）在零件空间哪
    local ob, inv = {}, {}
    local sig = {}
    for i, name in ipairs(sk.bones) do
      local bn = bones[name]
      if bn then
        local Rr = pcf:ToObjectSpace(bn.WorldCFrame).Rotation
        local Rg = G * sk.restW[i].Rotation
        local o = Rg:Inverse() * Rr
        -- 很接近单位的直接当单位（省两次乘法，也让不同兵种共用一份解码）
        local _, _, _, r00, r01, _, _, r11, _, _, _, r22 = o:GetComponents()
        if math.abs(r00 - 1) + math.abs(r11 - 1) + math.abs(r22 - 1) < 1e-3 then o = nil end
        ob[i] = o
        inv[i] = o and o:Inverse() or nil
        sig[#sig + 1] = o and string.format("%.2f%.2f%.2f%.2f", r00, r11, r22, r01) or "1"
      end
    end
    local fwdP = G:VectorToWorldSpace(V3(0, 0, 1))
    local upP = G:VectorToWorldSpace(V3(0, 1, 0))
    local backP = -fwdP
    local rightP = upP:Cross(backP)
    local fix = CFrame.fromMatrix(V3(), rightP, upP, backP):Inverse()
    local conv = { ob = ob, inv = inv, k = k, key = skName .. string.format("%.3f", k) .. table.concat(sig, ",") }
    -- g2m：glTF 模型空间（米 × k）→ 这个人自己的坐标（朝 −z）：世界 = 模型 CFrame × g2m × (p × k)
    return { conv = conv, base = fix * CFn(-t0), g2m = fix * G, mp = mp, sk = sk, skName = skName, k = k }
  end

  -- 复制出来的一个人：按数据里的骨头顺序找到 Bone
  function Anim.rigFrom(bind, clone)
    local bones = {}
    local mp
    for _, d in ipairs(clone:GetDescendants()) do
      if d:IsA("Bone") then bones[d.Name] = d end
      if d:IsA("MeshPart") and (string.match(d.Name, "^K_") or d.Name == "H_horse") then mp = d end
    end
    local refs = {}
    for i, name in ipairs(bind.sk.bones) do refs[i] = bones[name] or false end
    -- 骨头挂在别的零件下面（导入器把骨架放在另一个根零件里）：那些零件也要跟着搬
    local movers = {}
    for _, d in ipairs(clone:GetDescendants()) do
      if d:IsA("BasePart") then movers[#movers + 1] = d end
    end
    local offs = {}
    for i, p in ipairs(movers) do offs[i] = mp.CFrame:ToObjectSpace(p.CFrame) end
    return { kind = "bones", bind = bind, conv = bind.conv, sk = bind.sk, refs = refs, model = clone, mp = mp, movers = movers, offs = offs, last = {},
      base = bind.base, g2m = bind.g2m, k = bind.k }
  end

  ---------------------------------------------------------------- 没导入模型：零件拼的人
  -- 每块零件挂在一根骨头上（数据里的 glTF 坐标，米）：{骨头, 尺寸 x y z, 局部偏移, 颜色键, 形状}
  local MAN = {
    { "pelvis", 0.34, 0.24, 0.22, V3(0, 0.04, 0), "cloth" },
    { "spine_02", 0.38, 0.42, 0.24, V3(0, 0.12, 0), "cloth" },
    { "Head", 0.2, 0.24, 0.22, V3(0, 0.12, 0.01), "skin", "ball" },
    { "upperarm_l", 0.27, 0.1, 0.1, V3(0.135, 0, 0), "cloth2" }, { "lowerarm_l", 0.27, 0.085, 0.085, V3(0.135, 0, 0), "skin" },
    { "upperarm_r", 0.27, 0.1, 0.1, V3(-0.135, 0, 0), "cloth2" }, { "lowerarm_r", 0.27, 0.085, 0.085, V3(-0.135, 0, 0), "skin" },
    { "thigh_l", 0.13, 0.42, 0.13, V3(0, -0.2, 0), "legs" }, { "calf_l", 0.11, 0.42, 0.11, V3(0, -0.2, 0), "legs" },
    { "thigh_r", 0.13, 0.42, 0.13, V3(0, -0.2, 0), "legs" }, { "calf_r", 0.11, 0.42, 0.11, V3(0, -0.2, 0), "legs" },
    { "foot_l", 0.1, 0.08, 0.24, V3(0, -0.05, 0.06), "shoe" }, { "foot_r", 0.1, 0.08, 0.24, V3(0, -0.05, 0.06), "shoe" },
  }
  Anim.MAN = MAN
  -- 骨头的局部轴在数据里是 glTF 原样（Blender 骨头：y 沿骨头）——零件按「这根骨头到子骨头」的方向摆更稳：算一次每根骨头在静止时的世界朝向，零件用「世界轴对齐」的偏移
  local function restOffset(sk, b, off)
    -- off 是在角色空间（静止时）的偏移；换到骨头局部：W_b⁻¹ × (W_b 位置 + off)
    local W = sk.restW[b]
    return W:Inverse() * CFn(W.Position + off)
  end

  local FB_BASE = CFrame.Angles(0, math.pi, 0)   -- glTF 人朝 +z，Roblox 朝 −z
  function Anim.fallback(skName, look)
    local sk = SK[skName]
    local model = Instance.new("Model")
    model.Name = "Fallback"
    local parts, links = {}, {}
    local M = D.M
    local function add(b, size, offset, color, mat, shape)
      local bi = sk.idx[b]
      if not bi then return end
      local p = Instance.new("Part")
      p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, true
      p.Size = size * M
      p.Color = color
      p.Material = mat or Enum.Material.SmoothPlastic
      if shape == "ball" then p.Shape = Enum.PartType.Ball end
      if shape == "cyl" then p.Shape = Enum.PartType.Cylinder end
      p.Parent = model
      local rel = restOffset(sk, bi, offset)
      parts[#parts + 1] = p
      links[#links + 1] = { b = bi, off = CFn(rel.Position * M) * rel.Rotation }
      return p
    end
    look = look or {}
    if skName == "men" then
      local col = {
        cloth = look.team or Color3.fromRGB(120, 40, 30), cloth2 = look.cloth or Color3.fromRGB(120, 110, 90),
        skin = Color3.fromRGB(196, 150, 120), legs = look.legs or Color3.fromRGB(70, 60, 50), shoe = Color3.fromRGB(50, 36, 26),
      }
      for _, m in ipairs(MAN) do
        add(m[1], V3(m[2], m[3], m[4]), m[5], col[m[6]] or col.cloth, Enum.Material.SmoothPlastic, m[7])
      end
      if look.helm then add("Head", V3(0.25, 0.14, 0.27), V3(0, 0.22, 0), Color3.fromRGB(150, 152, 156), Enum.Material.Metal) end
      if look.weapon == "spear" or look.weapon == "lance" then
        local L = (look.weapon == "lance") and 3.6 or 2.5
        add("hand_r", V3(0.04, 0.04, L), V3(0, 0, L * 0.3), Color3.fromRGB(110, 80, 50), Enum.Material.Wood)
      elseif look.weapon == "sword" then
        add("hand_r", V3(0.05, 0.02, 0.9), V3(0, 0, 0.42), Color3.fromRGB(190, 192, 196), Enum.Material.Metal)
      elseif look.weapon == "bow" then
        add("hand_l", V3(0.04, 1.5, 0.04), V3(0, 0, 0), Color3.fromRGB(90, 60, 36), Enum.Material.Wood)
      end
      if look.shield then add("lowerarm_l", V3(0.62, 0.7, 0.05), V3(0.16, 0, -0.08), look.team or Color3.fromRGB(150, 30, 26), Enum.Material.Wood) end
    else
      local coat = Color3.fromRGB(96, 58, 34)
      local cap = look.team or Color3.fromRGB(150, 30, 26)
      add("Body", V3(0.62, 0.66, 1.9), V3(0, 0.02, 0), cap, Enum.Material.Fabric)
      add("Neck", V3(0.3, 0.75, 0.3), V3(0, 0.25, 0.2), coat)
      add("Head", V3(0.26, 0.3, 0.62), V3(0, 0.0, 0.25), coat)
      for _, leg in ipairs({ "FrontUpLeg.L", "FrontUpLeg.R", "BackUpLeg.L", "BackUpLeg.R" }) do add(leg, V3(0.16, 0.5, 0.16), V3(0, -0.22, 0), coat) end
      for _, leg in ipairs({ "FrontLowLeg.L", "FrontLowLeg.R", "BackLowLeg.L", "BackLowLeg.R" }) do add(leg, V3(0.11, 0.5, 0.11), V3(0, -0.22, 0), Color3.fromRGB(40, 30, 24)) end
      add("Tail1", V3(0.12, 0.6, 0.12), V3(0, -0.2, 0.1), Color3.fromRGB(30, 24, 20))
    end
    return { kind = "parts", sk = sk, conv = nil, model = model, parts = parts, links = links, k = M, base = FB_BASE, g2m = FB_BASE, world = {}, cfs = {} }
  end

  ---------------------------------------------------------------- 播放
  -- st（每个人的动作状态，Troops.lua 维护）：
  --   loco = { idle=, walk=, jog=, run=（动作名，没有的跳过）, phase, speed（米/秒）}；upper = 上半身换的动作名；
  --   act = { clip, t0, rate, upper（只盖上半身）, hold（停在最后一帧）}；prev = 上一个动作（淡出）；t = 现在（秒）
  local function smooth(a, b, x)
    local t = math.clamp((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)
  end
  local STRIDE = {}   -- 每个走跑动作一个循环走多远（米）
  for name, c in pairs(DATA.clips) do
    if c.speed then STRIDE[name] = c.speed * (c.n - 1) / FPS end
  end
  Anim.STRIDE = STRIDE

  -- 推进步伐相位（每帧调一次）：返回 w1（走→小跑）、w2（小跑→冲刺）、wIdle
  function Anim.advance(st, dt)
    local L = st.loco
    local v = L.speed or 0
    local w1 = L.jog and smooth(1.7, 3.8, v) or 0
    local w2 = L.run and smooth(5.0, 6.4, v) or 0
    local sW = STRIDE[L.walk] or 1.3
    local sJ = STRIDE[L.jog or L.walk] or 5
    local sR = STRIDE[L.run or L.jog or L.walk] or 5.5
    local stride = sW + (sJ - sW) * w1
    stride = stride + (sR - stride) * w2
    if L.minRate and v > 0.05 then v = max(v, stride * L.minRate) end
    L.phase = ((L.phase or 0) + v / stride * dt) % 1
    L.w1, L.w2 = w1, w2
    L.wIdle = 1 - smooth(0.05, 0.45, L.speed or 0)
  end

  -- 算出第 b 根骨头的局部 Δ
  local function locoB(st, conv, b)
    local L = st.loco
    local ph = L.phase or 0
    local cw = decode(L.walk, conv)
    local out
    if cw then
      out = sampleB(cw, b, ph * cw.len)
      if L.w1 > 0.001 then
        local cj = decode(L.jog, conv)
        if cj then out = out:Lerp(sampleB(cj, b, ph * cj.len), L.w1) end
      end
      if L.w2 > 0.001 then
        local cr = decode(L.run, conv)
        if cr then out = out:Lerp(sampleB(cr, b, ph * cr.len), L.w2) end
      end
    else
      out = IDENT
    end
    if L.wIdle > 0.001 then
      local ci = decode(L.idle, conv)
      if ci then
        local idle = sampleB(ci, b, (st.t + (st.seed or 0)) % max(ci.len, 0.01))
        out = (L.wIdle > 0.999) and idle or out:Lerp(idle, L.wIdle)
      end
    end
    return out
  end

  local function actW(a, t)
    if not a then return 0, 0 end
    local cl = a.cl
    local lt = (t - a.t0) * (a.rate or 1)
    if lt < 0 then return 0, 0 end
    local fin = a.fadeIn or 0.12
    local w = (fin > 0) and min(1, lt / fin) or 1
    if not a.hold and not cl.loop then
      local rem = cl.len - lt
      if rem < 0.18 then w = w * max(0, rem / 0.18) end
    end
    if a.fadeOut then w = w * a.fadeOut end
    return w, lt
  end

  -- 把 st 在 t 秒的姿势算出来，交给 write(b, cf)
  local ORDER_FULL = {}
  for name, sk in pairs(SK) do
    ORDER_FULL[name] = {}
    for i = 1, sk.n do ORDER_FULL[name][i] = i end
  end
  -- 远处只动大骨头（省）
  local LOD_BONES = {
    men = { [1] = ORDER_FULL.men },
    horse = { [1] = ORDER_FULL.horse },
  }
  do
    local function pick(skn, names)
      local sk = SK[skn]
      local out = {}
      for _, n in ipairs(names) do
        if sk.idx[n] then out[#out + 1] = sk.idx[n] end
      end
      return out
    end
    LOD_BONES.men[2] = pick("men", { "root", "pelvis", "spine_01", "spine_02", "spine_03", "Head", "upperarm_l", "lowerarm_l", "hand_l", "upperarm_r", "lowerarm_r", "hand_r", "thigh_l", "calf_l", "foot_l", "thigh_r", "calf_r", "foot_r", "bowstring", "arrow" })
    LOD_BONES.men[3] = pick("men", { "root", "pelvis", "spine_02", "Head", "upperarm_l", "lowerarm_l", "upperarm_r", "lowerarm_r", "thigh_l", "calf_l", "thigh_r", "calf_r" })
    LOD_BONES.horse[2] = pick("horse", { "Body", "Shoulders", "Neck", "Head", "Hips", "FrontUpLeg.L", "FrontLowLeg.L", "FrontUpLeg.R", "FrontLowLeg.R", "BackUpLeg.L", "BackLowLeg.L", "BackUpLeg.R", "BackLowLeg.R", "FrontFoot.L", "FrontFoot.R", "BackFoot.L", "BackFoot.R", "Tail1" })
    LOD_BONES.horse[3] = pick("horse", { "Body", "Neck", "Head", "FrontUpLeg.L", "FrontUpLeg.R", "BackUpLeg.L", "BackUpLeg.R", "FrontFoot.L", "FrontFoot.R", "BackFoot.L", "BackFoot.R" })
  end
  Anim.LOD_BONES = LOD_BONES

  -- 算姿势：返回写了几根骨头（性能统计）
  function Anim.pose(rig, st, lod)
    local conv = rig.conv
    local skn = rig.sk.name
    local list = LOD_BONES[skn][lod or 1] or ORDER_FULL[skn]
    local t = st.t
    local a, p = st.act, st.prev
    local wa, lta = actW(a, t)
    local wp, ltp = actW(p, t)
    local up = st.upper and decode(st.upper, conv)
    local upT = up and ((t + (st.seed or 0)) % max(up.len, 0.01)) or 0
    local acl = a and (wa > 0) and decode(a.clip, conv)
    local pcl = p and (wp > 0) and decode(p.clip, conv)
    local out = rig.pose or {}
    rig.pose = out
    local nlist = #list
    local ta = lta
    if acl and a.hold and ta > acl.len then ta = acl.len end
    local tp = ltp
    if pcl and p.hold and tp > pcl.len then tp = pcl.len end
    local solid = acl and wa > 0.999   -- 动作层完全盖住：不用再算底下的走跑
    for j = 1, nlist do
      local b = list[j]
      local isUp = (skn == "men") and UPPER[b]
      local cf
      if solid and (not a.upper or isUp) then
        cf = sampleB(acl, b, ta)
      else
        if up and isUp then cf = sampleB(up, b, upT) else cf = locoB(st, conv, b) end
        if pcl and (not p.upper or isUp) then cf = cf:Lerp(sampleB(pcl, b, tp), wp) end
        if acl and (not a.upper or isUp) then cf = cf:Lerp(sampleB(acl, b, ta), wa) end
      end
      out[b] = cf
    end
    return out, list
  end

  -- 写到模型上：骨头的直接写 Transform；零件拼的按正向运动学摆零件
  function Anim.write(rig, list, modelCF)
    local pose = rig.pose
    if rig.kind == "bones" then
      local refs = rig.refs
      local last = rig.last
      for j = 1, #list do
        local b = list[j]
        local bone = refs[b]
        local cf = pose[b]
        if bone and cf and last[b] ~= cf then
          bone.Transform = cf
          last[b] = cf
        end
      end
      return #list
    end
    -- 零件：先把整副骨架的世界位置算出来（数据坐标 × k），再摆零件
    local sk = rig.sk
    local W = rig.world
    local k = rig.k
    local root = modelCF * rig.base
    for b = 1, sk.n do
      local p = sk.parent[b]
      local rl = sk.restL[b]
      local rest = CFn(rl.Position * k) * rl.Rotation
      local d = pose[b] or IDENT
      local local_ = rest * CFn(d.Position * k) * d.Rotation
      W[b] = (p > 0) and (W[p] * local_) or (root * local_)
    end
    local cfs = rig.cfs
    for i, l in ipairs(rig.links) do cfs[i] = W[l.b] * l.off end
    if #rig.parts > 0 then workspace:BulkMoveTo(rig.parts, cfs, Enum.BulkMoveMode.FireCFrameChanged) end
    return #rig.parts
  end

  -- 骨头在世界里的位置（射箭出箭点、骑手座位……）：骨头的模型用 TransformedWorldCFrame，零件的用刚算的 W
  function Anim.boneWorld(rig, name)
    local b = rig.sk.idx[name]
    if not b then return nil end
    if rig.kind == "bones" then
      local bone = rig.refs[b]
      return bone and bone.TransformedWorldCFrame or nil
    end
    return rig.world[b]
  end
end

return Anim

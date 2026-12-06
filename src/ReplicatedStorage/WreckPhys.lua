--!native
--!optimize 2
-- 全面大战场（共用）——被打掉的飞机、断下来的机翼 / 桨叶怎么掉：一个小刚体（用户 12-02「目前飞机爆炸后不符合物理引擎」）
--   原来残骸是脚本摆的：机头一直死死对准速度方向（像在开着往下俯冲）、阻力只按速度一次方算（越掉越快、没有极限速度）、
--   砸到地上那一帧速度直接归零（三四百公里时速一下钉在地上）；碎片又是另一套重力。现在都按同一套物理：
--   · 重力：飞行用的 1 g（AirDefs.GRAV，27.5 格 / 秒²）；空气阻力按速度平方（各自的极限速度 vt：完整的机体俯冲快，
--     翻滚的碎块、桨叶慢）
--   · 还完整的机体有升力（cl·速度²，方向是机身「上方」垂直于来流的那部分）——飞行员昏迷的飞机先接着飘、没推力慢慢掉速、
--     机头往下栽（起伏着往下）；断了一边机翼的只剩一边升力：绕机身轴滚起来，升力跟着转——螺旋着往下钻
--   · 风标效应：机头被来流往速度方向扶（转动惯性 + 气动阻尼，不是一下对准）；空中炸开的没有气动外形，带着角速度翻滚
--   · 落地：机身外形的几个角点（机头、机尾、翼尖、机腹、背）谁先碰地谁先受冲量（法向冲量 + 库仑摩擦，带转动惯量）——
--     擦地弹起、翼尖先着地打横翻滚、肚皮着地滑出去；第一下重砸算撞毁（记下撞在哪、多快，结构碎了速度掉一大截），
--     之后在地上刨着滑、翻、慢慢停；停稳了算「躺下」
--   固定步长（1/240 秒）积分：同样的起始状态在哪台机器上算出来都一样（客户端各算各的残骸，大家看到的差不多）
local WP = {}
WP.H = 1 / 240          -- 一小步多长（秒）
WP.MAXSUB = 48          -- 一帧最多走几小步（帧率很低时不追到天荒地老）

local V3 = Vector3.new
local ZERO = Vector3.zero
local UP = Vector3.yAxis

-- 惯量（每单位质量）：长方体 sx × sy × sz（格）的主惯量倒数，机身坐标里
local function invInertia(sx, sy, sz)
  local ix = (sy * sy + sz * sz) / 12
  local iy = (sx * sx + sz * sz) / 12
  local iz = (sx * sx + sy * sy) / 12
  return V3(1 / math.max(ix, 1e-3), 1 / math.max(iy, 1e-3), 1 / math.max(iz, 1e-3))
end
WP.invInertia = invInertia

-- 新的一块：cf 起始位置姿态、v 速度、w 角速度（世界坐标，弧度 / 秒）、
--   o = { corners = { 机身坐标的角点… }, inertia = Vector3（sx, sy, sz：按这个长方体算转动惯量）, g, vt 极限速度, cl 升力系数,
--         kw 风标、kd 气动角阻尼、roll 滚转（±，按速度²）、yaw 偏航角加速度（直升机反扭矩，常数）、yawMax、wob 左右晃，
--         gk 重力倍数（直升机旋翼还在转：托着一点）、mu 摩擦、e 弹性、plow 在地上刨的阻力（每秒）、breakK 第一下重砸后剩几成速度 }
function WP.new(cf, v, w, o)
  local sz = o.inertia or V3(4, 4, 4)
  local b = {
    cf = cf, v = v or ZERO, w = w or ZERO, t = 0, acc = 0,
    corners = o.corners or { V3(0, 0, 0) }, inv = invInertia(sz.X, sz.Y, sz.Z),
    g = o.g or 27.5, kdrag = (o.g or 27.5) / math.max((o.vt or 300) ^ 2, 1), cl = o.cl or 0,
    kw = o.kw or 0, kd = o.kd or 0, roll = o.roll or 0, yaw = o.yaw or 0, yawMax = o.yawMax, wob = o.wob or 0,
    gk = o.gk or 1, gkTo = o.gkTo, gkT = o.gkT or 0, mu = o.mu or 0.55, e = o.e or 0.15, plow = o.plow or 0.6, breakK = o.breakK or 0.45,
    hard = o.hard or 14,   -- 法向速度超过这个（格 / 秒）算重砸
    rotor = o.rotor == true,   -- 直升机旋翼还在转（托着、反扭矩转着）：一碰地桨叶就打碎（下面 sub）
    contact = false, everContact = false, hit = nil, rest = false, restT = 0, slideT = 0,
  }
  return b
end

-- 世界坐标的向量乘惯量倒数（I⁻¹ x = R · diag(inv) · Rᵀ x）
local function iinv(b, cf, x)
  local xb = cf:VectorToObjectSpace(x)
  local inv = b.inv
  return cf:VectorToWorldSpace(V3(xb.X * inv.X, xb.Y * inv.Y, xb.Z * inv.Z))
end

-- 一小步：env = { height(x, z) → 地面高（格）, normal(x, z) → 地面法向（可选） }
local function sub(b, h, env)
  local cf, v, w = b.cf, b.v, b.w
  b.t += h
  local sp = v.Magnitude
  -- 重力（直升机旋翼还托着的：gk 慢慢变到 gkTo）
  local gk = b.gk
  if b.gkTo and b.gkT > 0 then gk = b.gk + (b.gkTo - b.gk) * math.min(1, b.t / b.gkT) end
  local a = V3(0, -b.g * gk, 0)
  local al = ZERO
  if sp > 0.05 then
    local vu = v / sp
    a -= v * (b.kdrag * sp)   -- 阻力：速度平方
    if b.cl > 0 then   -- 升力：机身「上方」垂直于来流的那部分
      local up = cf.UpVector
      local lp = up - vu * up:Dot(vu)
      local m = lp.Magnitude
      if m > 1e-3 then a += lp * (b.cl * sp * sp / m) end
    end
    local f = cf.LookVector
    if b.kw > 0 then al += f:Cross(vu) * (b.kw * sp * sp) end   -- 风标：机头往来流方向转
    if b.kd > 0 then al -= w * (b.kd * sp) end                   -- 气动角阻尼
    if b.roll ~= 0 then al += f * (b.roll * sp * sp) end         -- 只剩一边升力：绕机身轴滚
  end
  if b.yaw ~= 0 then   -- 直升机尾桨没了：反扭矩让机身越转越快（转到 yawMax 为止）
    local up = cf.UpVector
    local wy = w:Dot(up)
    if not b.yawMax or math.abs(wy) < b.yawMax then al += up * b.yaw end
  end
  if b.wob ~= 0 then al += cf.LookVector * (b.wob * math.sin(b.t * 3)) end   -- 左右晃
  v += a * h
  w += al * h
  -- 积分位置、姿态
  local p = cf.Position + v * h
  local wm = w.Magnitude
  local rot = cf.Rotation
  if wm > 1e-7 then rot = CFrame.fromAxisAngle(w / wm, wm * h) * rot end
  cf = CFrame.new(p) * rot
  -- 接地：每个角点
  local contact, maxPen, nrm0 = false, 0, nil
  for _, r in ipairs(b.corners) do
    local c = cf:PointToWorldSpace(r)
    local gy = env.height(c.X, c.Z)
    local pen = gy - c.Y
    if pen > 0 then
      contact = true
      local nrm = (env.normal and env.normal(c.X, c.Z)) or UP
      if pen > maxPen then maxPen, nrm0 = pen, nrm end
      local rr = c - cf.Position
      local vc = v + w:Cross(rr)
      local vn = vc:Dot(nrm)
      if vn < 0 then
        -- 第一下重砸：记下来（撞毁、爆炸在这里），结构碎了——速度、角速度掉一大截
        local hard = (-vn > b.hard) and not b.hit
        if hard then b.hit = { p = V3(c.X, gy, c.Z), n = nrm, v = v, vn = -vn, t = b.t } end
        local rn = rr:Cross(nrm)
        local k = 1 + nrm:Dot(iinv(b, cf, rn):Cross(rr))
        local j = -(1 + b.e) * vn / k
        v += nrm * j
        w += iinv(b, cf, rr:Cross(nrm * j))
        -- 摩擦：切向冲量不超过 μ × 法向冲量
        vc = v + w:Cross(rr)
        local vt = vc - nrm * vc:Dot(nrm)
        local vtm = vt.Magnitude
        if vtm > 1e-4 then
          local tdir = vt / vtm
          local rt = rr:Cross(tdir)
          local kt = 1 + tdir:Dot(iinv(b, cf, rt):Cross(rr))
          local jt = math.min(vtm / kt, b.mu * j)
          v -= tdir * jt
          w -= iinv(b, cf, rr:Cross(tdir * jt))
        end
        if hard then
          -- 结构碎了：顺着地面的速度剩多少看砸得多陡——擦着地（几度）几乎都留着、接着滑；三十度上下剩 breakK；
          --   一头扎下去（七八十度）只剩一两成（钻进地里、碎成一片）
          local vnn = nrm * v:Dot(nrm)
          local steep = math.clamp(b.hit.vn / math.max(b.hit.v.Magnitude, 1), 0, 1)
          local keep = (1 - (1 - b.breakK) * math.clamp(steep * 2.5, 0, 1)) * (1 - 0.7 * math.clamp((steep - 0.5) * 2, 0, 1))
          v = vnn + (v - vnn) * keep
          w *= 0.6
          -- 12-06 夜（用户「直升机坠毁很奇怪」）：砸扁了的机体不再弹（原来弹性照旧 0.12～0.15，转着的机身边角一碰地就把它撬起来，
          --   一架七吨的直升机能弹回十几米高、翻过来又翻回去，二十几秒都停不下来）
          b.e = math.min(b.e, 0.03)
        end
      end
    end
  end
  if contact and b.rotor then
    -- 直升机旋翼一碰地：桨叶打碎、主轴卡死——旋翼不再托着（重力回到 1 g）、反扭矩没了（不再越转越快）、不再左右晃；
    --   桨叶抽地把机身的转动吃掉一大半（原来落地以后反扭矩照旧加、旋翼照旧托着八成五，机身在地上一边打转一边被边角撬起来乱弹）
    b.rotor = false
    b.gk, b.gkTo, b.yaw, b.wob = 1, nil, 0, 0
    w *= 0.35
  end
  if contact then
    -- 推出地面（沿地面法向）、在地上刨着走：切向速度、角速度每秒掉一截
    local n = nrm0 or UP
    cf = cf + n * (maxPen * 0.85)
    local vnn = n * v:Dot(n)
    v = vnn + (v - vnn) * math.max(0, 1 - b.plow * h)
    w *= math.max(0, 1 - 1.2 * h)
    b.slideT += h
    b.everContact = true
  end
  b.contact = contact
  if contact then b.cn = nrm0 or UP end
  -- 停稳：贴着地、几乎不动了 0.6 秒，而且坡比摩擦角缓（陡坡上刚开始滑得慢，不能当停住了）
  local cn = b.cn or UP
  local tanS = math.sqrt(math.max(0, 1 - cn.Y * cn.Y)) / math.max(cn.Y, 0.05)
  if contact and v.Magnitude < 2.5 and w.Magnitude < 0.45 and tanS < b.mu * 0.95 then
    b.restT += h
    if b.restT > 0.6 then b.rest = true end
  else
    b.restT = 0
  end
  b.cf, b.v, b.w = cf, v, w
end

-- 走 dt 秒（按固定的小步；停稳了就不动）
function WP.step(b, dt, env)
  if b.rest then return end
  b.acc += math.max(0, dt)
  local n = 0
  while b.acc >= WP.H and n < WP.MAXSUB do
    sub(b, WP.H, env)
    b.acc -= WP.H
    n += 1
    if b.rest then b.acc = 0 break end
  end
  if n >= WP.MAXSUB then b.acc = 0 end
end

-- 地面法向：按高度函数差分（2 格）
function WP.normalFrom(height)
  return function(x, z)
    local d = 2
    local hx = height(x + d, z) - height(x - d, z)
    local hz = height(x, z + d) - height(x, z - d)
    local n = V3(-hx / (2 * d), 1, -hz / (2 * d))
    return n.Unit
  end
end

-- 飞机机体的角点（机身坐标：X 右、Y 上、−Z 机头）：机头、机尾、机腹、背、两边翼尖（断了的那边只到机身边上）
--   d：AirDefs 的一型；gone = { L = true / R = true }；直升机没有翼尖、加上短翼 / 起落架那一圈
function WP.aircraftShape(d, gone)
  gone = gone or {}
  local L = d.L or 20
  local H = d.H or 6
  local fus = d.fus or {}
  local fw = (fus.w or math.max(2, (d.W or 10) * 0.12)) * 0.5
  local fh = (fus.h or H * 0.45) * 0.5
  local nose, tail = -L * 0.5, L * 0.5
  local cs = {
    V3(0, 0, nose), V3(0, fh * 0.2, tail),
    V3(fw, -fh, -L * 0.25), V3(-fw, -fh, -L * 0.25), V3(fw, -fh, L * 0.25), V3(-fw, -fh, L * 0.25),
    V3(0, fh, 0), V3(0, H * 0.5, tail * 0.9),   -- 背、垂尾顶
  }
  local span
  if d.kind == "heli" then
    span = (d.W or 8) * 0.5
    table.insert(cs, V3(span, -fh * 0.6, 0))
    table.insert(cs, V3(-span, -fh * 0.6, 0))
  else
    local w = d.wing or {}
    span = (w.xt or (d.W or 20) * 0.5)
    local wz = ((w.zt0 or 0) + (w.zt1 or 0)) * 0.5
    local wy = w.y or 0
    if not gone.R then table.insert(cs, V3(span, wy, wz)) end
    if not gone.L then table.insert(cs, V3(-span, wy, wz)) end
  end
  -- 转动惯量按的长方体：机翼轻，翼展只算六成
  local inert = V3(math.max(fw * 2, span * 1.2), H, L)
  return cs, inert, span
end

-- 一块平板（断下来的机翼、桨叶）：长方体 sx × sy × sz 的八个角
function WP.boxCorners(s)
  local x, y, z = s.X * 0.5, s.Y * 0.5, s.Z * 0.5
  local cs = {}
  for _, a in ipairs({ -1, 1 }) do
    for _, b in ipairs({ -1, 1 }) do
      for _, c in ipairs({ -1, 1 }) do table.insert(cs, V3(a * x, b * y, c * z)) end
    end
  end
  return cs
end

-- 一个整数种子 → 0～1 的伪随机序列（残骸的翻滚、滚转方向按实体编号定：每台客户端算出来一样）
function WP.rng(seed)
  local s = (math.floor(math.abs(tonumber(seed) or 1)) % 2147483646) + 1
  return function()
    s = (s * 48271) % 2147483647
    return s / 2147483647
  end
end
function WP.seedOf(id)
  local s = 0
  for i = 1, #tostring(id) do s = (s * 31 + string.byte(tostring(id), i)) % 2147483647 end
  return s
end

return WP

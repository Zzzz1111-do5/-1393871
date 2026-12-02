--!optimize 2
-- Roblox全面大战场——地面载具相撞、翻车、摔落的数学（服务器、客户端共用；用户「把123做掉」第 3 项：坦克互相穿过去、穿过残骸，
--   没有撞击伤害，不会翻车，没有摔落伤害——照战雷做）
--   · 车的盒子：实体的命中盒 Root（W × H × L）投到水平面上的有向矩形 + 上下的范围（侧翻、俯仰着的车按转过的盒子投）；
--     两个盒子按分离轴（SAT）算叠了多深、往哪推——Drive.lua 自己开的车、AIVeh.lua 电脑车每一步都按它挡；Armor.lua 按它验撞车
--   · 质量（吨）：VehDefs 每一型的 mass（公开资料，拿不准的标「估」）
--   · 撞车：两车按质量分速度变化（完全非弹性 + 一点回弹）→ 伤行走部分、传动、发动机，震伤乘员，太猛整车完（Wt.lua G.wtImpact）
--   · 翻车：横向稳定角 atan((W / 2) / 重心高)（估，最低 45°）；地面把车身歪过它、撑够 TIP_HOLD 秒就翻；落地时车身和地面差的侧倾太大也翻
--   · 摔落：落地那一下顺着地面法线的速度（米 / 秒）→ 同撞车那一套伤法
--   单位：格（1 米 = 2.8 格）；车的「底座」系同 VehDefs（车底中心、X 右、Y 上、−Z 朝前）；车头朝向 yaw 同 Drive.lua（0 朝 −Z）
local C = {}
local M = 2.8
C.M = M
C.GRAV = 9.81 * M * 1.15   -- 同 Drive.lua 的 GRAV（格 / 秒²，比真的沉一点）：服务器验摔落按同一个重力

---------------------------------------------------------------- 盒子

-- 一个盒子（中心 cf、尺寸 size）投到水平面上：{ x, z 中心；fx, fz 前（单位向量）；rx, rz 右；hf, hr 前后 / 左右的半长；y0, y1 最低、最高 }。
--   侧翻、俯仰着的盒子按转过的样子投（前后、左右、上下的半长各是三条半边在那个方向上的投影之和：比真的轮廓大一点点，宁可早一点碰上）
function C.box(cf, size, pad)
  pad = pad or 0
  local p = cf.Position
  local R, U, B = cf.RightVector, cf.UpVector, cf.LookVector
  local hx, hy, hz = size.X / 2, size.Y / 2, size.Z / 2
  -- 水平的「前」：车头放平；车头差不多竖着（朝天 / 朝地）就拿车顶放平
  local fx, fz = B.X, B.Z
  local m = math.sqrt(fx * fx + fz * fz)
  if m < 0.2 then
    fx, fz = U.X, U.Z
    m = math.sqrt(fx * fx + fz * fz)
  end
  if m < 1e-6 then fx, fz, m = 0, -1, 1 end
  fx, fz = fx / m, fz / m
  local rx, rz = -fz, fx
  local function ext(ux, uz)
    return math.abs(R.X * ux + R.Z * uz) * hx + math.abs(U.X * ux + U.Z * uz) * hy + math.abs(B.X * ux + B.Z * uz) * hz
  end
  local hv = math.abs(R.Y) * hx + math.abs(U.Y) * hy + math.abs(B.Y) * hz
  local hf, hr = ext(fx, fz) + pad, ext(rx, rz) + pad
  return { x = p.X, z = p.Z, fx = fx, fz = fz, rx = rx, rz = rz, hf = hf, hr = hr, y0 = p.Y - hv, y1 = p.Y + hv, rc = math.sqrt(hf * hf + hr * hr) }
end

-- 车底在 (x, y, z)、车头朝 yaw 的车（d：VehDefs 的型号）平放着的盒子
function C.boxYaw(x, y, z, yaw, d, pad)
  pad = pad or 0
  local fx, fz = -math.sin(yaw), -math.cos(yaw)
  local hf, hr = d.L / 2 + pad, d.W / 2 + pad
  return { x = x, z = z, fx = fx, fz = fz, rx = -fz, rz = fx, hf = hf, hr = hr, y0 = y, y1 = y + d.H, rc = math.sqrt(hf * hf + hr * hr) }
end

-- 水平面上两个盒子叠了多深（> 0 叠着；≤ 0 没碰上，负的是分离轴上的缝——比真的距离小一点，不会多算）、
--   把 a 推出去的方向（从 b 指向 a 的单位向量，四条轴里叠得最浅的那一条）
function C.sat(a, b)
  local dx, dz = a.x - b.x, a.z - b.z
  local best, nx, nz = math.huge, 0, 0
  for i = 1, 4 do
    local ux, uz
    if i == 1 then ux, uz = a.fx, a.fz
    elseif i == 2 then ux, uz = a.rx, a.rz
    elseif i == 3 then ux, uz = b.fx, b.fz
    else ux, uz = b.rx, b.rz end
    local ra = a.hf * math.abs(a.fx * ux + a.fz * uz) + a.hr * math.abs(a.rx * ux + a.rz * uz)
    local rb = b.hf * math.abs(b.fx * ux + b.fz * uz) + b.hr * math.abs(b.rx * ux + b.rz * uz)
    local dist = dx * ux + dz * uz
    local o = ra + rb - math.abs(dist)
    if o < best then
      best = o
      if dist >= 0 then nx, nz = ux, uz else nx, nz = -ux, -uz end
    end
  end
  return best, nx, nz
end

-- 上下叠了多少（格）：不到 Y_TOL 不算碰（腾空从车顶上飞过去、车压在桥上）
function C.yOver(a, b) return math.min(a.y1, b.y1) - math.max(a.y0, b.y0) end

-- 中心在 (ax, az)、外接圆半径 ra 的盒子和盒子 b 离得够远：C.sat 肯定 ≤ −SKIN（12-02 卡顿排查：服务器纯脚本里 SAT 那两行占了一成半，
--   电脑车每一步对身边一百多格里的每辆车、每个残骸算好几遍，绝大多数隔得老远）。
--   为什么：盒子在任何一条轴上的投影半长都不超过它的外接圆半径；a 的前、右两条轴互相垂直，中心连线在其中一条上的投影 ≥ 中心距 / √2——
--   中心距 ≥ √2 ×（ra + rb + SKIN）时那条轴上叠的 ≤ −SKIN，四条轴取最浅的只会更小。resolve、sweep 里只有叠得比 −SKIN 深才管，
--   跳过的结果和算出来的一样（再多留 0.05 格，不在边上让浮点误差翻过去）
local function apart(ax, az, ra, b)
  local dx, dz = ax - b.x, az - b.z
  local s = ra + (b.rc or math.sqrt(b.hf * b.hf + b.hr * b.hr)) + C.SKIN + 0.05
  return dx * dx + dz * dz >= 2 * s * s
end
C.apart = apart

---------------------------------------------------------------- 挡

C.SKIN = 0.03     -- 推出来留一条缝（格）：不在「刚碰着 / 没碰着」之间来回跳
C.SEP_V = 7       -- 一开始就叠着（刚出生、被瞬移、别人开进来）：每秒最多往外挪几格（慢慢分开，不一下子弹出去）
C.Y_TOL = 0.6

-- 挪完这一步以后挡一下（Drive.lua 自己开的车、AIVeh.lua 电脑车）：
--   me = { x, y, z, yaw }（这一步挪到的地方）、old = { x, y, z, yaw }（这一步开始的地方）、d 车型、
--   obs = { { box = 盒子, share = 0～1 }, … }（share：叠着的时候这边让多少，残骸 1、别的车按质量分）、dt 这一步多长
--   · 原来没碰着、这一步撞进去的：推回到刚好碰着（顺着法线推——斜着蹭上去的，顺着边的那一份照样走：擦着滑过去；正面顶上就停住）
--   · 一开始就叠着的：往里走不让，往外随便走；另外每秒最多往外挪 SEP_V × share 格——永远走得开，不会卡死
-- 返回：挡完的 x, z，碰着的 { { o = 障碍, nx, nz（推的方向）, dep = 推之前叠了多深, fresh = 这一步新撞上的, pre = 一开始就叠着的 }, … }
function C.resolve(me, old, d, obs, dt)
  local px, pz = me.x, me.z
  local b0 = C.boxYaw(old.x, old.y, old.z, old.yaw, d)
  local ra = b0.rc   -- 自己的外接圆半径（这一步盒子的大小不变）
  local allow = {}
  for i, o in ipairs(obs) do
    local a = -C.SKIN
    if not apart(old.x, old.z, ra, o.box) and C.yOver(b0, o.box) > C.Y_TOL then
      local dep0 = C.sat(b0, o.box)
      if dep0 > C.SKIN then a = dep0 end
    end
    allow[i] = a
  end
  local hits, seen = {}, {}
  -- 一开始就叠着的：先往外挪一点（这一步能挪多少按 share）
  for i, o in ipairs(obs) do
    if allow[i] > C.SKIN then
      local b = C.boxYaw(px, me.y, pz, me.yaw, d)
      if C.yOver(b, o.box) > C.Y_TOL then
        local dep, nx, nz = C.sat(b, o.box)
        if dep > 0 then
          local s = math.min(dep, C.SEP_V * (o.share or 1) * dt)
          px, pz = px + nx * s, pz + nz * s
          allow[i] = math.max(C.SKIN, math.min(allow[i], dep - s))
          seen[i] = true
          table.insert(hits, { o = o, nx = nx, nz = nz, dep = dep, fresh = false, pre = true })
        end
      end
    end
  end
  for _ = 1, 3 do
    local moved = false
    for i, o in ipairs(obs) do
      local b = (not apart(px, pz, ra, o.box)) and C.boxYaw(px, me.y, pz, me.yaw, d) or nil
      if b and C.yOver(b, o.box) > C.Y_TOL then
        local dep, nx, nz = C.sat(b, o.box)
        if dep > allow[i] then
          if not seen[i] then
            seen[i] = true
            table.insert(hits, { o = o, nx = nx, nz = nz, dep = dep, fresh = allow[i] <= C.SKIN })
          end
          local push = dep - allow[i]
          px, pz = px + nx * push, pz + nz * push
          moved = true
        end
      end
    end
    if not moved then break end
  end
  return px, pz, hits
end

-- 往前看（电脑车绕开挡路的车）：从 (x, y, z) 朝 (hx, hz) 往前 ahead 格、比车宽一点的一条里有没有障碍；返回最近的那个离多远、是哪个
function C.sweep(x, y, z, hx, hz, d, ahead, obs, skip)
  local m = math.sqrt(hx * hx + hz * hz)
  if m < 1e-6 then return nil end
  hx, hz = hx / m, hz / m
  local b = { x = x + hx * ahead / 2, z = z + hz * ahead / 2, fx = hx, fz = hz, rx = -hz, rz = hx, hf = d.L / 2 + ahead / 2, hr = d.W / 2 + 1.5,
    y0 = y, y1 = y + d.H }
  local ra = math.sqrt(b.hf * b.hf + b.hr * b.hr)
  local best, bo = nil, nil
  for _, o in ipairs(obs) do
    if o ~= skip and not apart(b.x, b.z, ra, o.box) and C.yOver(b, o.box) > C.Y_TOL and C.sat(b, o.box) > 0 then
      local along = (o.box.x - x) * hx + (o.box.z - z) * hz
      if along > 0 and (not best or along < best) then best, bo = along, o end
    end
  end
  return best, bo
end

---------------------------------------------------------------- 质量

-- 质量（吨）：VehDefs 写了 mass 的用它；没写的（飞机、以后新加的车）按类别估
local CAT_T = { tank = 45, apc = 18, aa = 25, arty = 30, heli = 9, jet = 15 }
function C.mass(d)
  if not d then return 20 end
  if type(d.mass) == "number" and d.mass > 0 then return d.mass end
  return CAT_T[d.cat or ""] or CAT_T[d.kind or ""] or 20
end

---------------------------------------------------------------- 撞车

C.RESTI = 0.15     -- 回弹（估：钢车壳撞上去会弹开一点，不是粘在一起）
C.WRECK_K = 3      -- 残骸算几倍重（估：履带烧死、刹死在地上，推它比推一辆能滚的车费劲得多）
C.RAM_MIN = 3 * M  -- 接近速度到这么快（格 / 秒：3 米 / 秒 ≈ 11 公里 / 时）客户端才报撞车（再慢的只震一下镜头）
C.RAM_CD = 1.5     -- 同一对车多久只算一次撞（秒）：两边的客户端都会报，顶着推也不会一秒算几十次

-- 两车相撞：closing 接近速度（格 / 秒）、mA、mB 质量（吨）→ A、B 各自的速度变化（米 / 秒）
--   完全非弹性 + 回弹：Δv_A = (1 + e) · v · mB / (mA + mB)——重车撞轻车，轻车的速度一下子变很多（乘员撞晕），重车几乎不变
function C.ramDv(closing, mA, mB)
  local v = math.max(0, closing) / M
  local s = math.max(mA + mB, 1e-3)
  return (1 + C.RESTI) * v * mB / s, (1 + C.RESTI) * v * mA / s
end

-- 一下撞击 / 摔落里车身的速度变化 dv（米 / 秒）→ 伤哪儿、伤多少（模块、乘员满血都是 100；Wt.lua G.wtImpact 照它伤）：
--   tr 行走部分（履带、负重轮、悬挂；侧面撞只伤那一边）、tx 传动、en 发动机、cr 每个乘员（震伤，再乘 0.7～1.3 的随机）、kill 整车完
--   每项 { 从多少米 / 秒起伤, 每多 1 米 / 秒伤多少 }（估：照战雷——十来公里 / 时的碰撞只震一下；几十公里 / 时撞断履带、撞坏传动；
--   重车高速撞轻车，轻车的车组撞晕、撞死）
C.IMPACT = {
  ram = { tr = { 3, 22 }, tx = { 5, 20 }, en = { 6.5, 16 }, cr = { 4.5, 9 }, kill = 20 },
  -- 摔落（落地那一下顺着地面法线的速度；游戏里重力是 1.15 倍：8 米 / 秒 ≈ 从 2.8 米高掉下来、12 ≈ 6.4 米、21 ≈ 19.5 米）：
  --   8 起伤履带 / 悬挂、10 起伤传动、12 起震伤乘员和发动机，21 以上整车摔毁
  fall = { tr = { 8, 25 }, tx = { 10, 22 }, en = { 12, 18 }, cr = { 12, 12 }, kill = 21 },
}
function C.impactPlan(kind, dv)
  local P = C.IMPACT[kind] or C.IMPACT.ram
  local function f(t) return math.max(0, (dv - t[1]) * t[2]) end
  return { tr = f(P.tr), tx = f(P.tx), en = f(P.en), cr = f(P.cr), kill = dv >= P.kill }
end

---------------------------------------------------------------- 翻车

C.TIP_HOLD = 0.6   -- 车身歪过稳定角要撑这么久（秒）才翻：开过一个小坎、坡顶那一下不算
C.FLIP_T = 0.9     -- 翻过去要多久（秒）

-- 横向稳定角（度，估）：atan((W / 2) / 重心高)——翻的时候绕下坡那一侧的着地边（履带、轮胎的外沿，差不多就在车宽的边上）转；
--   重心高：大半重量在车体（发动机、传动、装甲、弹）0.58 × 车体高，车体以上（炮塔、上装、发射架）0.18 × 那一截。
--   主战坦克 55～63°、步战车 50° 上下、轮式车 45～50°。
--   TIP_MIN：再头重脚轻的车也要过 45° 才翻（估：上面只按车宽、重心高估，真车还有悬挂、轮胎的余量，司机也会顺着坡打方向；
--   阿哈加尔的路、一般的越野坡上量到的车身侧倾最大 44°——tools/mock/vehtip.lua；只把 BRDM-2、箭-1、铠甲这三型抬到 45°）
C.TIP_MIN = 45
function C.tipDeg(d)
  local hH = d.hullH or d.H * 0.55
  local hcg = 0.58 * hH + 0.18 * math.max(0, d.H - hH)
  return math.max(C.TIP_MIN, math.deg(math.atan((d.W * 0.5) / math.max(hcg, 0.5))))
end

-- 车身歪了多少（度）：重力在车身左右方向上的那一份比上下方向的那一份（侧倾为主；车头抬着、低着的时候大一点点）
function C.tiltDeg(cf)
  local R, U = cf.RightVector, cf.UpVector
  return math.deg(math.atan2(math.abs(R.Y), U.Y))
end

-- 车头朝 yaw 停在 (x, z) 的车压在地上歪多少（度）、要翻往哪边翻（+1 右、−1 左：低的那一边）——翻不翻按它（Drive.lua 每 0.1 秒量一次）：
--   车是两条履带 / 两排轮子撑着的：左右各取前、中、后三个着地点（± 0.35 L，横向 ± 0.45 W）的平均高度定侧倾，前后两对定俯仰——
--   比摆车身用的四个点（baseAt：只看车头、车尾、左右正中各一点）稳：一个小土包、坑边垫起一个角不会量成很大的侧倾
function C.tiltAt(Map, d, x, z, yaw)
  local fx, fz = -math.sin(yaw), -math.cos(yaw)
  local rx, rz = -fz, fx
  local hl, hw = d.L * 0.35, d.W * 0.45
  local function g(a, s) return Map.ground(x + fx * a + rx * s, z + fz * a + rz * s) end
  local lf, lm, lb = g(hl, -hw), g(0, -hw), g(-hl, -hw)
  local rf, rm, rb = g(hl, hw), g(0, hw), g(-hl, hw)
  local side = Vector3.new(rx * 2 * hw, (rf + rm + rb - lf - lm - lb) / 3, rz * 2 * hw).Unit
  local fwd = Vector3.new(fx * 2 * hl, (lf + rf - lb - rb) / 2, fz * 2 * hl).Unit
  local up = side:Cross(fwd).Unit
  return math.deg(math.atan2(math.abs(side.Y), up.Y)), (side.Y > 0) and -1 or 1
end

-- 翻倒的姿态：贴着地的车底 base（车底中心、Y 朝上），往 side（+1 右、−1 左）那一侧、绕那一侧的车底边转 phi（弧度；π/2 = 侧躺在地上）
function C.flipCF(base, d, side, phi)
  local b = d.W * 0.5
  return base * CFrame.new(side * b, 0, 0) * CFrame.Angles(0, 0, -side * phi) * CFrame.new(-side * b, 0, 0)
end

-- 落地那一下车身和地面差的侧倾（度）够大就翻：过了稳定角一定翻；砸得越狠（顺着地面法线的速度，米 / 秒），差得少一点也翻（估：最多少 10°）
function C.landTip(d, relDeg, impMs)
  return math.abs(relDeg) >= C.tipDeg(d) - 10 * math.clamp((impMs or 0) / 10, 0, 1)
end

---------------------------------------------------------------- 摔落

-- 服务器验摔落：这几秒车到过多高（drop 格，往下掉了多少）→ 落地最快多快（格 / 秒）；再加上车速顺着坡面的那一份、一点余量
function C.fallMax(drop, vPk)
  return math.sqrt(2 * C.GRAV * math.max(0, drop)) + 0.6 * (vPk or 0) + 6
end

return C

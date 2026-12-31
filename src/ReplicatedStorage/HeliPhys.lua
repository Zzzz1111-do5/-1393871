--!native
--!optimize 2
-- 全面大战场（共用）——直升机的飞行物理（纯 Lua、不碰 Roblox API：客户端 Fly.lua、AirDefs、测试都能 require）
--   用户 12-01：「把所有直升机改成用物理引擎 去公开资源找升力和尾桨升力 和自身重量 找出螺旋桨旋转加速度曲线 以及速度与升力的关系」
--   原来（Fly.lua heliPhysics）是手调的：拉力 = 重力 ×（1 + 总距 × 型号表的爬升率）× 平移升力 8% × 地效 10%，阻力按「桨盘倾到底正好飞到型号表的最大速度」反推，
--   旋翼转速 22% / 秒线性涨，机头转速直接取型号表的 yaw。现在这些都按受力、功率算，数从公开资料来：
--
--   一、每型的公开数据（下面 DATA；出处在表前面）：空重、正常 / 最大起飞重量、机内油、发动机台数和起飞功率、主减速器限制（查得到的）、
--     最大平飞速度、爬升率、升限。旋翼 / 尾桨的直径、片数、转速、弦长在 AirDefs 的 rotor / tail 里（当初就是照真机写的，这里按米、弧度 / 秒用）
--   二、升力（旋翼拉力）——叶素理论（桨叶每一小段按翼型算升力，沿半径积分；均匀入流、线性扭转的标准结果）：
--       C_T = (σ a / 2) · [ θ/3 · (1 + 3μ²/2) − λ/2 ]，T = C_T · ρ · A · (ΩR)²
--     σ 实度（片数 × 弦长 / (π R)）、a 翼型升力线斜率 5.73 / 弧度、θ 总距（0.75 半径处的桨距）、μ 前进比（桨盘平面内的速度 / 桨尖速度）、
--     λ 入流比（穿过桨盘往下的气流速度 / 桨尖速度）、Ω 旋翼角速度、R 半径、A 桨盘面积、ρ 空气密度。
--     拉力跟转速的平方成正比（转速掉 5% 拉力掉一成）；爬升时 λ 变大、同样的总距拉力变小（自带的垂直阻尼）；桨叶失速：C_T/σ 不超过 0.16（前飞时更低）
--   三、速度与升力的关系——动量理论（Glauert 前飞公式）：桨盘把空气往下推，推得越多越费功率
--       T = 2 ρ A · v_i · √( V_t² + (V_n + v_i)² )   （V_t 桨盘平面内的速度、V_n 沿桨轴的速度、v_i 诱导速度）
--     悬停 v_h = √(T / (2ρA))（英文维基 Momentum theory / Disk loading）；往前飞，单位时间流过桨盘的空气多了，同样的拉力要的 v_i 小——
--     诱导功率 κ·T·v_i 跟着降：这就是「平移升力」（有效平移升力出现在 16～24 节：英文维基 Translational lift），不用另乘系数；
--     垂直下降到 0～2 倍 v_h 之间动量理论不成立（涡环状态），用实测拟合的四次式；
--     贴地时地面挡住下洗（地效，Cheeseman & Bennett 1955，ARC R&M 3021）：v_i × [1 − (R/4z)² / (1 + (V_t/v_i)²)]，z 桨毂离地高——
--     轮子着地时省四分之一诱导功率，离地一个旋翼直径以上就没了
--   四、功率：需用功率 = T·(V_n + κ v_i)（爬升 / 克服阻力做的功 + 诱导）+ 桨叶型阻 ρ A (ΩR)³ σ C_d0 / 8 · (1 + 4.65 μ²) + 尾桨，再除以传动效率；
--     可用功率 = min(主减速器限制, 发动机起飞功率 × 空气密度比)。需用 > 可用：旋翼转速往下掉（I·Ω·dΩ/dt = 可用 − 需用），拉力跟着掉——
--     最大速度、爬升率、悬停升限、带多重都是算出来的（迎风阻力面积 f 按公开的最大平飞速度标定，别的不标）
--   五、尾桨升力（拉力）：主旋翼的扭矩 Q = 功率 / 角速度，机身受反扭矩；尾桨拉力 × 尾桨到旋翼轴的力臂 = 扭矩（悬停时尾桨要吃掉一成左右的功率：
--     英文维基 Tail rotor）。尾桨最大拉力也按叶素算（转速、空气密度一低就小）；最大拉力减去配平要的那份才是能用来转机头的——
--     悬停大功率时往反扭矩那边转得慢、顺着转得快；尾桨没了机身自己转；尾桨拉力还把飞机往一边推（悬停要压一点坡度顶住）。
--     共轴（卡-52）没有尾桨，靠上下旋翼扭矩差转；纵列（CH-47）靠前后旋翼横向周期变距；涵道尾桨按等效面积 2 倍算
--   六、旋翼转速（「螺旋桨旋转加速度曲线」）：I·Ω·dΩ/dt = 发动机给的功率 − 旋翼吃掉的功率。转动惯量 I 按洛克数算：
--     γ = ρ a c R⁴ / I_b ≈ 8（英文维基 Lock number：典型 8 上下）→ 每片桨 I_b = ρ a c R⁴ / 8，再加一成半桨毂、传动、尾桨。
--     地面慢车：发动机只给额定功率的 5% 上下，旋翼停在六七成转速（平桨距的型阻功率跟转速三次方成正比，在那儿平衡）；
--     推到飞行状态：发动机功率按加速性拉上来，转速按上面的方程追到 100%——开始快、越接近越慢（阻力矩涨得快），重的旋翼慢；
--     熄火：功率没了，下降的气流从下往上穿过桨盘带着它转（自转），放总距保转速、落地前拉总距用旋翼的动能缓冲
--
--   用法：HP.params(d)（d 是 AirDefs 的型号表）→ 这一型的物理参数（算一次存着）；HP.new(P) → 状态；HP.step(P, S, U, dt) → 这一步的受力；
--     HP.colFor(P, S, U, T) → 要这么大拉力总距杆放哪；HP.mass(P, …) → 现在多重；HP.perf(P) → 算出来的性能（资料卡、测试、AirDefs 的 vMax / climb）；
--     整架当刚体飞（第七十三包，Fly.lua 用这个）：HP.body → 状态，HP.instructor（教官：想要的姿态 / 升降 → 周期变距、总距、脚蹬）→ HP.bodyStep（受力、力矩、积分）——
--     见下面「刚体」「教官」两段；测试 tools/test/heli_body.luau（每一型试飞：悬停、平飞、最大速度、爬升、滚转、涡环、自转、超重、倒飞）
local HP = {}

HP.M = 2.8          -- 1 米多少格（AirDefs 载入时改成 AirDefs.M）
local G0 = 9.80665
local RHO0 = 1.225
local A_LIFT = 5.73   -- 翼型升力线斜率（每弧度）
local KAPPA = 1.15    -- 诱导功率修正（桨尖损失、入流不均匀）
local CD0 = 0.010     -- 桨叶型阻系数（κ 1.15、C_d0 0.010：悬停效率 0.6～0.7，英文维基 Helicopter rotor 说典型的 0.6 上下）
local K_MU = 4.65     -- 型阻功率随前进比：× (1 + K μ²)
local ETA = 0.95      -- 传动效率（主减、附件）
local LOCK = 8        -- 洛克数
local CTS_MAX = 0.16  -- 桨叶失速：C_T / σ 上限（悬停）
local CTS_TR = 0.22   -- 尾桨的（尾桨用高升力翼型、设计上比配平要的多留四五成：重载悬停时还转得动机头；第七十三包 0.16 → 0.22）
local TAU_VI = 0.18   -- 诱导速度跟上拉力变化的时间（动态入流）
HP.K = { KAPPA = KAPPA, CD0 = CD0, ETA = ETA, LOCK = LOCK, CTS_MAX = CTS_MAX }

local sqrt, abs, max, min, pi = math.sqrt, math.abs, math.max, math.min, math.pi
local function clamp(x, a, b) return (x < a) and a or ((x > b) and b or x) end
local function smooth01(x)
  x = clamp(x, 0, 1)
  return x * x * (3 - 2 * x)
end

---------------------------------------------------------------- 公开数据
-- 出处（2026-12-01 读的）：英文维基各型条目的 Specifications、德文维基各型条目的「Technische Daten」（两边不一样的取跟这个型号对得上的那个）。
--   m0 空重 kg；mN 正常起飞重量 kg（没查到的 = 空重 + 0.55 ×（最大 − 空重），标 est）；mMax 最大起飞重量 kg；fuel 机内油 kg（升 × 0.8；est = 估的）；
--   eng 发动机台数、kW 每台起飞功率；xms 主减速器 / 平功率限制 kW（公开查得到的才写；没写的双发 / 三发按总功率的 0.82、单发 0.9——
--     多发直升机的主减都按「坏一台还能飞」留了余量：AH-64A 0.84、UH-60L 0.90、CH-47F 0.79、AH-1W 0.60、UH-1N 0.69）；
--   flat：发动机的起飞功率能保持到海拔多少米（苏俄的高原型 TV3-117VM / VMA 到 3600 米；没写 = 从海平面起就随空气密度降）；
--   vmax 最大平飞 km/h（没写的用 AirDefs 的 vMax：那也是照真机写的）；roc 公开的爬升率 m/s、ceil 升限 m、hoge / hige 悬停升限 m（只拿来对照，不参与计算）；
--   R 旋翼半径 m、rpm 转速（只有模型的旋翼跟真机差得多的才写，别的用 AirDefs 的）；crew 机组人数（每人 90 kg）
local DATA = {
  -- 美国
  ah64a = { m0 = 5165, mN = 6552, mMax = 9525, fuel = 1140, eng = 2, kW = 1260, xms = 2109, vmax = 293, roc = 12.7, ceil = 6400 },   -- T700-GE-701；主减 2828 轴马力
  ah64d = { m0 = 5352, mN = 7480, mMax = 10433, fuel = 1140, eng = 2, kW = 1409, xms = 2109, vmax = 265, roc = 7.5, ceil = 5915 },   -- T700-GE-701C；带长弓雷达
  ah64dj = { like = "ah64d" },
  ah64e = { m0 = 5352, mN = 7480, mMax = 10433, fuel = 1140, eng = 2, kW = 1487, xms = 2535, vmax = 293, ceil = 6100, est = true },   -- T700-GE-701D；改进传动 3400 轴马力（空重按 D 型）
  uh60 = { m0 = 5224, mN = 7700, mMax = 9980, fuel = 1090, eng = 2, kW = 1409, xms = 2535, vmax = 296, roc = 11.43, ceil = 5840, crew = 3 },   -- UH-60L，T700-GE-701C，主减 3400 轴马力
  uh60ja = { like = "uh60", kW = 1342 },                                                                                               -- T700-IHI-401C
  mh60l = { like = "uh60", mN = 8300 },
  ch47 = { m0 = 11148, mN = 16500, mMax = 22680, fuel = 3100, eng = 2, kW = 3529, xms = 5593, vmax = 310, roc = 7.73, ceil = 6100, crew = 3, est = true },   -- CH-47F，T55-GA-714A，主减 7500 轴马力
  ch47j = { like = "ch47", m0 = 10185, kW = 2796 },                                                                                    -- 同 CH-47D，T55-712
  ah1w = { m0 = 4656, mN = 5900, mMax = 6690, fuel = 920, eng = 2, kW = 1260, xms = 1515, roc = 8.2, ceil = 3700, hoge = 915, est = true },   -- T700-GE-401；主减 2032 轴马力
  ah1z = { m0 = 5579, mN = 7000, mMax = 8391, fuel = 1250, eng = 2, kW = 1340, roc = 14.2, ceil = 6100, est = true },                   -- T700-GE-401C
  ah1s = { m0 = 2993, mN = 4300, mMax = 4536, fuel = 780, eng = 1, kW = 1342, xms = 962, vmax = 230, roc = 8.2, ceil = 3720, est = true },   -- T53-L-703，平功率 1290 轴马力；挂陶式 227 km/h
  uh1n = { m0 = 2722, mN = 4300, mMax = 4763, fuel = 650, eng = 2, kW = 671, xms = 930, vmax = 240, roc = 8.92, ceil = 5300, crew = 3, est = true },   -- PT6T-3 双发并车，平功率 1250 轴马力
  oh58d = { m0 = 1492, mN = 2300, mMax = 2495, fuel = 340, eng = 1, kW = 485, xms = 485, vmax = 241, roc = 8.13, ceil = 4570, est = true },   -- T703-AD-700（650 轴马力）；主减的限制没查到，按发动机起飞功率（不另打九折）
  rah66 = { m0 = 4218, mN = 5601, mMax = 7896, fuel = 870, eng = 2, kW = 1166, vmax = 324, roc = 7.2, ceil = 4570 },                    -- T800-LHT-801
  -- 苏 / 俄
  mi24 = { m0 = 8400, mN = 10900, mMax = 11500, fuel = 1700, eng = 2, kW = 1619, xms = 3238, flat = 2200, vmax = 335, roc = 12.5, ceil = 4500 },   -- 米-24D / V，TV3-117V
  mi28 = { m0 = 7890, mN = 10500, mMax = 11700, fuel = 1500, eng = 2, kW = 1636, xms = 3272, flat = 3600, vmax = 320, roc = 13.6, ceil = 5700, hoge = 3600 },   -- 米-28N，TV3-117VMA
  ka52 = { m0 = 7700, mN = 10400, mMax = 10800, fuel = 1450, eng = 2, kW = 1800, xms = 3600, flat = 2500, vmax = 310, roc = 12, ceil = 5500, hoge = 4000 },    -- VK-2500
  ka58 = { like = "ka52" },                                                                                                            -- 没有公开数据（概念机）：照卡-52
  mi8 = { m0 = 7100, mN = 11100, mMax = 13000, fuel = 1700, eng = 2, kW = 1454, xms = 2908, vmax = 250, ceil = 5000, crew = 3 },         -- 米-8MT，TV3-117MT
  mi171 = { m0 = 7489, mN = 11100, mMax = 13000, fuel = 1700, eng = 2, kW = 1640, xms = 3280, flat = 3600, vmax = 250, roc = 8, ceil = 6000, hoge = 4000, crew = 3 },   -- TV3-117VM
  -- 欧洲 / 日本
  tiger = { m0 = 3060, mN = 4860, mMax = 6100, fuel = 1080, eng = 2, kW = 958, vmax = 290, roc = 10.7, ceil = 4000 },                   -- 虎 UHT，MTR390-2C
  nh90 = { m0 = 6400, mN = 9100, mMax = 10600, fuel = 1900, eng = 2, kW = 1788, vmax = 300, roc = 11, ceil = 6000, hige = 2960, hoge = 2355, crew = 3, est = true },   -- RTM322-01/9
  oh1 = { m0 = 2450, mN = 3500, mMax = 4000, fuel = 800, eng = 2, kW = 660, vmax = 278, ceil = 4880, est = true },                      -- TS1-M-10
  -- 中国
  z8 = { m0 = 7550, mN = 10500, mMax = 12075, fuel = 3180, eng = 3, kW = 1140, vmax = 275, roc = 5, ceil = 3100, hige = 1950, crew = 3, est = true },   -- 超黄蜂的路子，涡轴-6
  z9w = { m0 = 2050, mN = 3300, mMax = 4100, fuel = 900, eng = 2, kW = 632, ceil = 4500, hige = 2600, hoge = 1600, est = true },        -- 直-9B 的数（武装型挂架阻力大，速度用型号表的）
  z9wa = { like = "z9w" },
  z10 = { m0 = 5100, mN = 5540, mMax = 7200, fuel = 950, eng = 2, kW = 1200, roc = 12, ceil = 6400, est = true },                       -- 涡轴-9C
  z10w = { like = "z10" },
  z20 = { m0 = 5000, mN = 7750, mMax = 10000, fuel = 1100, eng = 2, kW = 1600, vmax = 300, roc = 7.1, ceil = 6000, crew = 3, est = true },   -- 涡轴-10；公开的 360 km/h 多半是极限速度（巡航 290）
  z21 = { m0 = 6200, mN = 8200, mMax = 10000, fuel = 1100, eng = 2, kW = 1600, R = 8.0, rpm = 258, est = true },                                  -- 没有公开数据：按直-20 的动力、旋翼系统估
}
HP.DATA = DATA
-- 挂的东西多重（kg，每枚 / 每发，含挂架、发射筒摊的那份；公开的弹重）
local STORE_KG = { agm114 = 60, akd10 = 60, ataka = 62, shturm = 46, vikhr = 59, hot3 = 45, tow = 35, hj8 = 38,
  aim92 = 16, igla = 18, ty90 = 25, type91 = 17, r60 = 60, aim9l = 105, aim9x = 105,
  hydra = 12.3, hydra7 = 12.7, ffar = 11.5, s8 = 18.8, fl90 = 20, fab500 = 500, tk230 = 760, tkh = 400 }
local AMMO_KG = { m230 = 0.35, m230e = 0.35, m197 = 0.26, xm301 = 0.26, a42 = 0.85, zh23 = 0.34, yakb = 0.13, m296 = 0.12, m134 = 0.027 }
HP.STORE_KG = STORE_KG

local function dataOf(id, seen)
  local e = DATA[id]
  if not e then return nil end
  if e.like and not (seen and seen[id]) then
    seen = seen or {}
    seen[id] = true
    local b = dataOf(e.like, seen) or {}
    local t = {}
    for k, v in pairs(b) do t[k] = v end
    for k, v in pairs(e) do if k ~= "like" then t[k] = v end end
    return t
  end
  return e
end
HP.dataOf = dataOf

---------------------------------------------------------------- 大气、发动机
-- 国际标准大气的密度（kg/m³），h 海拔（米）
function HP.rho(h)
  h = clamp(h or 0, -500, 11000)
  return RHO0 * (1 - 2.25577e-5 * h) ^ 4.2559
end
-- 可用功率（瓦，发动机输出）：发动机功率随空气密度降，主减速器限制是平的（低空被它卡着，高了才是发动机不够）。engK：受伤 / 单发剩几成
--   xk：主减速器的限制放宽几倍（按住 W 拉到底时 1.1：短时超扭矩，真机的主减有几分钟的过载额度；平显扭矩变红）
function HP.avail(P, h, engK, xk)
  local p = P.pEng * P.kFlat * (HP.rho(h) / RHO0)
  local cap = P.pXms * (xk or 1)
  if p > cap then p = cap end
  return p * (engK or 1)
end
HP.OVER = 1.1

---------------------------------------------------------------- 入流（动量理论）
-- 给定拉力 T（牛）、密度、桨盘面积、沿桨轴的速度 vn（顺着拉力方向走为正 = 空气从上往下穿）、桨盘平面内的速度 vt → 诱导速度 v_i、悬停诱导速度 v_h
local function inflow(T, rho, A, vn, vt, vi0)
  if T <= 1 then return 0, 0 end
  local vh = sqrt(T / (2 * rho * A))
  local vi = (vi0 and vi0 > 0.05 * vh) and vi0 or vh
  for _ = 1, 14 do
    local den = sqrt(vt * vt + (vn + vi) * (vn + vi))
    local nv = vh * vh / max(den, 0.12 * vh)
    vi = vi + 0.5 * (nv - vi)
  end
  local x = vn / vh
  if x < 0 then   -- 下降：桨盘平面内速度小的时候（接近垂直下降）动量理论不成立，用实测拟合（涡环 / 湍流尾迹 / 风车刹车）
    local va
    if x > -2 then
      va = vh * (1 + x * (-1.125 + x * (-1.372 + x * (-1.718 + x * -0.655))))
    else
      va = -vn / 2 - sqrt(max(0, vn * vn / 4 - vh * vh))
    end
    local w = smooth01((vt / vh - 0.3) / 0.9)
    vi = va + (vi - va) * w
  end
  return vi, vh
end
HP.inflow = inflow
-- 地效：诱导速度乘几（z 桨毂离地高，米）
local function groundK(R, z, vt, vi)
  if not z or z > 4 * R then return 1 end
  local q = R / (4 * max(z, 0.5 * R))
  local sp = (vi > 0.1) and (vt / vi) or 100
  return 1 - q * q / (1 + sp * sp)
end
HP.groundK = groundK

---------------------------------------------------------------- 每型的物理参数
local cache = setmetatable({}, { __mode = "k" })
local function rotorOf(r, M)
  if not r then return nil end
  local hub = r.hub
  return { R = (r.r or 20) / M, Nb = r.blades or 4, rpm = r.rpm or 250, c = r.chord and (r.chord / M) or nil, dir = r.dir or 1,
    x = hub and hub.X / M or 0, y = hub and hub.Y / M or 0, z = hub and hub.Z / M or 0 }
end
function HP.params(d)
  local P = cache[d]
  if P then return P end
  local M = HP.M
  local D = dataOf(d.id or "") or {}
  local r1, r2, tr = rotorOf(d.rotor, M), rotorOf(d.rotor2, M), rotorOf(d.tail, M)
  r1 = r1 or { R = 7, Nb = 4, rpm = 280, dir = 1, x = 0, y = 2, z = 0 }
  P = { id = d.id, data = D }
  P.R = D.R or r1.R
  P.Nb = r1.Nb
  P.Om = (D.rpm or r1.rpm) * 2 * pi / 60
  P.vtip = P.Om * P.R
  P.dir = r1.dir   -- 1 俯视逆时针（机身的反扭矩往右转）、−1 顺时针
  P.A = pi * P.R * P.R
  local c = r1.c or (0.065 * P.R)
  P.sig = P.Nb * c / (pi * P.R)
  -- 型号表里的弦长是照模型量的，有的偏宽：按桨叶载荷核一下——正常起飞重量时 C_T/σ 在 0.075 上下（UH-60 0.073、米-24 0.074、AH-64 0.069），
  --   差出四分之一以上的用这个规矩算的实度（OH-58D 的模型桨叶宽了三成）
  do
    local mN = D.mN or ((D.m0 or 5000) + 0.55 * ((D.mMax or 9000) - (D.m0 or 5000)))
    local n = d.rotor2 and 2 or 1
    local sRule = mN * G0 / (0.075 * RHO0 * P.A * n * P.vtip * P.vtip)
    if abs(P.sig - sRule) > 0.25 * sRule then
      P.sig = sRule
      c = sRule * pi * P.R / P.Nb
    end
  end
  P.kInd = KAPPA
  P.layout = "single"
  if r2 then
    local sep = sqrt((r2.x - r1.x) ^ 2 + (r2.z - r1.z) ^ 2)
    if sep < 0.5 * P.R then
      -- 共轴：两副旋翼叠在一个桨盘上分担拉力——实度翻倍；上下有间距，诱导功率比「一个桨盘」省一成（干扰系数 1.28 / √2）
      P.layout = "coax"
      P.sig = P.sig * 2
      P.kInd = KAPPA * 0.905
    else
      -- 纵列：两个桨盘（重叠三成多：干扰多费一成四；前飞时后旋翼在前旋翼的尾流里，多费更多）
      P.layout = "tandem"
      P.A = P.A * 2
      P.kInd = KAPPA * 1.14
      P.kIndFF = KAPPA * 1.38
      P.sep = sep
    end
  end
  P.hubY = r1.y   -- 桨毂比机身原点高多少（地效算离地高）
  -- 重量、动力
  P.m0 = D.m0 or 5000
  P.mMax = D.mMax or (P.m0 * 1.8)
  P.mN = D.mN or (P.m0 + 0.55 * (P.mMax - P.m0))
  P.fuel = D.fuel or (0.12 * P.mMax)
  P.crew = (D.crew or 2) * 90
  P.pEng = (D.eng or 2) * (D.kW or 1200) * 1000
  P.pXms = D.xms and D.xms * 1000 or (P.pEng * (((D.eng or 2) >= 2) and 0.82 or 0.9))
  P.kFlat = D.flat and (RHO0 / HP.rho(D.flat)) or 1   -- 起飞功率保持到 flat 米：发动机的热力功率比额定的高这么多
  -- 旋翼转动惯量（洛克数）：每片 I_b = ρ a c R⁴ / γ；整个转动系统再加一成半
  P.Irot = 1.15 * P.Nb * RHO0 * A_LIFT * c * P.R ^ 4 / LOCK * ((P.layout == "single") and 1 or 2)
  -- 总距范围：0（零拉力）～ 悬停时拉到桨叶失速那个拉力要的桨距再多一成
  local ctMax = CTS_MAX * P.sig
  P.th0, P.th1 = 0, 1.1 * 3 * (2 * ctMax / (P.sig * A_LIFT) + sqrt(ctMax / 2) / 2)
  -- 尾桨
  if P.layout == "single" and tr then
    local T = { R = tr.R, Nb = tr.Nb, Om = tr.rpm * 2 * pi / 60 }
    T.fen = T.Nb >= 7   -- 涵道尾桨（七片以上的小风扇）
    T.A = pi * T.R * T.R * (T.fen and 2 or 1)   -- 涵道：等效面积按 2 倍
    T.sig = T.fen and min(0.55, T.Nb * 0.16 * T.R / (pi * T.R)) or (T.Nb * (tr.c or 0.18 * T.R) / (pi * T.R))
    T.l = max(sqrt((tr.x - r1.x) ^ 2 + (tr.z - r1.z) ^ 2), 0.6 * P.R)   -- 力臂：尾桨到旋翼轴
    P.tail = T
  end
  -- 机身：长（转动惯量、垂尾力臂）、迎风 / 垂直 / 侧面阻力面积；下洗打在机身上（带短翼的多一点）
  P.Lf = (d.L or 44) / M
  P.kz = 0.18 * P.Lf   -- 偏航回转半径
  P.lt = P.tail and P.tail.l or (0.45 * P.Lf)
  P.Sv = 0.03 * pi * P.R * P.R * ((P.layout == "coax") and 1.6 or 1)   -- 垂尾 + 尾梁的侧面积（共轴的是双垂尾）
  P.dl = d.stub and 0.05 or 0.035
  P.pAcc = 0.012 * P.pEng   -- 附件、液压、发电
  -- 迎风阻力面积：按公开的最大平飞速度标定（海平面、正常起飞重量、可用功率用满）
  P.vmaxPub = (D.vmax and D.vmax / 3.6) or ((d.vMax or 220) / M)
  P.f = 3
  P.fy, P.fz = 18, 18
  local lo, hi = 0.25, 14
  for _ = 1, 28 do
    local mid = (lo + hi) / 2
    P.f = mid
    P.fy, P.fz = 6 * mid, 6 * mid
    local need = HP.levelPower(P, P.mN, P.vmaxPub, 0)
    if need > HP.avail(P, 0) then hi = mid else lo = mid end
  end
  P.f = (lo + hi) / 2
  P.fy, P.fz = 6 * P.f, 6 * P.f
  P.fCal = lo > 0.26 and hi < 13.9   -- 标定落在范围里（不然公开的速度和功率对不上：用边上的值）
  -- 地面慢车：发动机给多少功率、旋翼停在几成转速（平桨距时型阻功率 ∝ 转速³）
  P.pIdle = 0.05 * P.pEng
  local p0 = RHO0 * P.A * P.vtip ^ 3 * P.sig * CD0 / 8
  P.p0 = p0
  P.omIdle = clamp(((P.pIdle * ETA - P.pAcc * 0.5) / (p0 * 1.12)) ^ (1 / 3), 0.5, 0.8)
  if HP.bodyParams then HP.bodyParams(P, d, c) end   -- 刚体那部分（下面「刚体」：桨毂力矩、挥舞滞后、转动惯量、平尾）
  cache[d] = P
  return P
end

---------------------------------------------------------------- 重量
-- 现在多重（kg）：空重 + 机组 + 机内油（fuel 几成）+ 挂着的（load[i] 武器键、stores[i] 还剩几枚）+ 炮弹
function HP.mass(P, fuelFrac, load, stores, gunId, gunAmmo, defSt)
  local m = P.m0 + P.crew + P.fuel * clamp(fuelFrac or 1, 0, 1)
  if load then
    for i, wid in pairs(load) do
      if wid then
        local n = stores and stores[i]
        if n == nil then n = (defSt and defSt[i] and defSt[i].n and defSt[i].n[wid]) or 1 end
        m = m + (STORE_KG[wid] or 30) * max(n or 0, 0)
      end
    end
  end
  if gunId and gunAmmo then m = m + (AMMO_KG[gunId] or 0.2) * max(gunAmmo, 0) end
  -- 封顶到最大起飞重量（第七十三包：游戏里的满挂比真机的最大起飞重量还重——AH-1W 默认挂 7.1 吨、真机最多 6.7 吨，悬停不住；
  --   真机这么挂要少带油）
  return min(m, P.mMax)
end

---------------------------------------------------------------- 定常飞行的功率（标定、性能表用）
-- 尾桨这一刻的最大拉力、配平扭矩 Q 要的拉力、吃掉的功率
local function tailTrim(P, rho, om, Q, V)
  local T = P.tail
  if not T then return 0, 0, 0 end
  local vt = T.Om * om * T.R
  local qA = rho * (pi * T.R * T.R) * vt * vt
  local tMax = CTS_TR * T.sig * qA * (T.fen and 1.6 or 1)
  -- 垂尾在前飞时分担反扭矩（70 米 / 秒时分担一半）
  local fin = clamp((V / 70) ^ 2 * 0.5, 0, 0.75)
  local need = Q * (1 - fin) / T.l
  local use = clamp(need, -0.35 * tMax, tMax)
  local vi = inflow(abs(use), rho, T.A, 0, V)
  local p = abs(use) * KAPPA * 1.08 * vi + rho * (pi * T.R * T.R) * vt ^ 3 * T.sig * CD0 * 1.3 / 8
  return use, tMax, p, need
end
HP.tailTrim = tailTrim
-- 型阻功率（μ 前进比、桨尖马赫数高了阻力发散）
local function profileP(P, rho, om, vt)
  local vtip = P.vtip * om
  local mu = vt / max(vtip, 1)
  local mdd = max(0, (vtip + vt) / 340 - 0.85)
  return rho * P.A * vtip ^ 3 * P.sig * CD0 / 8 * (1 + K_MU * mu * mu) * (1 + 30 * mdd * mdd)
end
-- 平飞（或者带爬升率 vc）需用功率（瓦，发动机输出）：m 重量、V 速度（米 / 秒）、h 海拔、z 离地（算地效，不给不算）
function HP.levelPower(P, m, V, h, vc, z)
  local rho = HP.rho(h)
  vc = vc or 0
  local W = m * G0
  local Vh = sqrt(max(V * V - vc * vc, 0))   -- 水平分量
  local q = 0.5 * rho
  local Dx = q * P.f * Vh * V          -- 迎风阻力的水平分量（近似：阻力沿速度方向）
  local Dy = q * (P.f * 0.4 + P.fy * 0.6) * abs(vc) * V * ((vc >= 0) and 1 or -1)
  local wake = 1 / (1 + (Vh / 20) ^ 2)
  local Tz = (W + Dy) / (1 - P.dl * wake)
  local T = sqrt(Tz * Tz + Dx * Dx)
  local sinA = Dx / T
  local cosA = Tz / T
  local vn = Vh * sinA + vc * cosA
  local vt = sqrt(max(V * V - vn * vn, 0))
  local vi = inflow(T, rho, P.A, vn, vt)
  if z then vi = vi * groundK(P.R, z, vt, vi) end
  local kI = P.kIndFF and (P.kInd + (P.kIndFF - P.kInd) * smooth01(vt / 25)) or P.kInd
  local pMain = T * (vn + kI * vi) + profileP(P, rho, 1, vt)
  local _, _, pTail = tailTrim(P, rho, 1, pMain / P.Om, V)
  return (pMain + pTail) / ETA + P.pAcc, T, vi
end
-- 算出来的性能（海平面，m 不给按正常起飞重量）：vmax 最大平飞、vy 最快爬升速度、roc 最大爬升率、vroc 垂直爬升率、
--   hoge / hige 悬停升限（米）、pHover 悬停要用掉可用功率的几成、dl 桨盘载荷 kg/m²
function HP.perf(P, m)
  m = m or P.mN
  local out = { m = m, dl = m / P.A }
  local av = HP.avail(P, 0)
  -- 最大平飞速度：需用功率随速度先降后升（悬停最费诱导功率，五六十节最省，再快迎风阻力上来）——从最省功率的那个速度往上二分；
  --   原来从 5 米 / 秒起二分、5 米 / 秒就超功率（重载悬停不了、但还能飞）的算成 0
  local vBest, pBest = 5, math.huge
  for v = 5, 80, 2.5 do
    local pw = HP.levelPower(P, m, v, 0)
    if pw < pBest then vBest, pBest = v, pw end
  end
  out.vBest = vBest
  if pBest > av then
    out.vmax = 0   -- 最省的速度都飞不平：超重 / 功率不够
  else
    local lo, hi = vBest, 140
    for _ = 1, 30 do
      local mid = (lo + hi) / 2
      if HP.levelPower(P, m, mid, 0) > av then hi = mid else lo = mid end
    end
    out.vmax = lo
  end
  local best, bv = -99, 0
  for v = 10, 70, 2 do
    local a, b = -20, 40
    for _ = 1, 22 do
      local mid = (a + b) / 2
      if HP.levelPower(P, m, sqrt(v * v + mid * mid), 0, mid) > av then b = mid else a = mid end
    end
    if a > best then best, bv = a, v end
  end
  out.roc, out.vy = best, bv
  local a, b = -5, 40
  for _ = 1, 24 do
    local mid = (a + b) / 2
    if HP.levelPower(P, m, abs(mid), 0, mid) > av then b = mid else a = mid end
  end
  out.vroc = a
  out.pHover = HP.levelPower(P, m, 0, 0) / av
  local function ceilOf(z)
    local l2, h2 = 0, 9000
    if HP.levelPower(P, m, 0, 0, 0, z) > HP.avail(P, 0) then return 0 end
    for _ = 1, 26 do
      local mid = (l2 + h2) / 2
      if HP.levelPower(P, m, 0, mid, 0, z) > HP.avail(P, mid) then h2 = mid else l2 = mid end
    end
    return l2
  end
  out.hoge = ceilOf(nil)
  out.hige = ceilOf(P.hubY + 1.5)
  return out
end

---------------------------------------------------------------- 每一步
-- 状态：om 旋翼转速（相对额定）、vi 诱导速度、pe 发动机这一刻的输出（瓦）、mode "off" / "idle" / "fly"、r 偏航角速度由外面管
function HP.new(P, mode)
  mode = mode or "idle"
  local S = { mode = mode, vi = 0, pe = 0, om = 0 }
  if mode == "idle" then S.om, S.pe = P.omIdle, P.pIdle
  elseif mode == "fly" then S.om, S.pe = 1, 0.5 * P.pEng end
  return S
end
-- 要这么大的拉力 T（牛），总距杆（0～1）放哪：照现在的转速、入流反算
function HP.colFor(P, S, U, T)
  local rho = HP.rho(U.h)
  local vtip = max(P.vtip * S.om, 1)
  local ct = T / (rho * P.A * vtip * vtip)
  local lam = (U.vn + S.vi) / vtip
  local mu = U.vt / vtip
  local th = 3 * (2 * ct / (P.sig * A_LIFT) + lam / 2) / (1 + 1.5 * mu * mu)
  return clamp((th - P.th0) / (P.th1 - P.th0), 0, 1)
end
-- U：m 重量 kg；col 总距杆 0～1；vn 沿桨轴的速度、vt 桨盘平面内的速度（米 / 秒）；V 空速；h 海拔、z 桨毂离地（米）；
--    r 偏航角速度、rCmd 想要的（弧度 / 秒，往左为正）；vlat 机身往右的速度；engK 发动机剩几成（0 = 熄火）；rotK 旋翼剩几成；tailOut 尾桨没了
-- 返回（写在 out 里）：T 拉力（牛，沿桨轴，已经扣了下洗打机身那份）、side 尾桨往右推的力（牛）、rdot 偏航角加速度、
--    preq / pav 需用 / 可用功率、tq 扭矩（需用 ÷ 可用）、om 转速、vi 诱导速度、ttr 尾桨拉力、ttrMax、stall 桨叶失速了
function HP.step(P, S, U, dt, out)
  out = out or {}
  local rho = HP.rho(U.h)
  local om = S.om
  local vtip = max(P.vtip * om, 1)
  local qA = rho * P.A * vtip * vtip
  local mu = U.vt / vtip
  -- 拉力（叶素）
  local th = P.th0 + (P.th1 - P.th0) * clamp(U.col or 0, 0, 1)
  local lam = (U.vn + S.vi) / vtip
  local ct = 0.5 * P.sig * A_LIFT * (th / 3 * (1 + 1.5 * mu * mu) - lam / 2)
  local ctMax = CTS_MAX * P.sig * (1 - 0.6 * min(mu, 0.5))
  local stall = ct > ctMax
  ct = clamp(ct, -0.15 * ctMax, ctMax)
  local T = ct * qA * (U.rotK or 1)
  -- 涡环（12-09）：下降速度在 0.3～1.6 倍悬停诱导速度、平飞速度又小——桨尖涡卷回桨盘，拉力一抖一抖、平均掉一成多（真机会突然掉高度、
  --   操纵变软；入流那边已经按实测拟合，这里补上抖动和那一截损失）。出来的办法：往前飞（平飞速度过 0.6 倍诱导速度）或者放总距往下冲出去
  local vrs = 0
  if T > 1 then
    local vh0 = sqrt(T / (2 * rho * P.A))
    local x = -U.vn / vh0
    vrs = smooth01((x - 0.3) / 0.35) * (1 - smooth01((x - 1.25) / 0.45)) * (1 - smooth01((U.vt - 0.25 * vh0) / (0.45 * vh0)))
    if vrs > 0.01 then
      S.vrsPh = (S.vrsPh or 0) + dt
      local ph = S.vrsPh
      T = T * (1 - vrs * (0.12 + 0.1 * math.sin(ph * 9.3) * math.sin(ph * 4.1 + 1.3)))
    end
  end
  -- 诱导速度：动量理论 + 地效，一阶滞后跟上
  local viT = 0
  if T > 1 then
    viT = inflow(T, rho, P.A, U.vn, U.vt, S.vi)
    viT = viT * groundK(P.R, U.z, U.vt, viT)
  end
  S.vi = S.vi + (viT - S.vi) * min(1, dt / TAU_VI)
  -- 主旋翼功率、扭矩
  local kI = P.kIndFF and (P.kInd + (P.kIndFF - P.kInd) * smooth01(U.vt / 25)) or P.kInd
  local pMain = T * (U.vn + kI * S.vi) + profileP(P, rho, om, U.vt)
  local Q = pMain / max(P.Om * om, 0.25 * P.Om)
  -- 偏航：反扭矩、尾桨（或者共轴的扭矩差、纵列的横向变距）、垂尾
  local m = max(U.m or P.mN, 500)
  local Izz = m * P.kz * P.kz
  local r = U.r or 0
  local V = U.V or 0
  local vfin = (U.vlat or 0) + r * P.lt   -- 垂尾那里往右的速度
  local nWv = -P.lt * 0.5 * rho * P.Sv * vfin * (1.2 * abs(vfin) + 2.5 * V)   -- 风标力矩（把机头转向来流）
  local rdotCmd = 4 * ((U.rCmd or 0) - r)
  local rdot, side, pTail, ttr, ttrMax = 0, 0, 0, 0, 0
  local T2 = P.tail
  if T2 then
    local vtT = T2.Om * om * T2.R
    local qT = rho * (pi * T2.R * T2.R) * vtT * vtT
    ttrMax = CTS_TR * T2.sig * qT * (T2.fen and 1.6 or 1)
    local cr = 0.25 * T2.sig * A_LIFT * rho * (pi * T2.R * T2.R) * vtT * P.lt * P.lt   -- 尾桨的偏航阻尼
    local fin = clamp((V / 70) ^ 2 * 0.5, 0, 0.75)
    local qNet = Q * (1 - fin)
    local need = (qNet + P.dir * (Izz * rdotCmd + cr * r - nWv)) / P.lt
    ttr = U.tailOut and 0 or clamp(need, -0.35 * ttrMax, ttrMax)
    if U.tailOut then cr = 0.15 * cr end
    rdot = (-P.dir * qNet + P.dir * ttr * P.lt - cr * r + nWv) / Izz
    side = P.dir * ttr
    local viTr = inflow(abs(ttr), rho, T2.A, 0, V)
    pTail = abs(ttr) * KAPPA * 1.08 * viTr + rho * (pi * T2.R * T2.R) * vtT ^ 3 * T2.sig * CD0 * 1.3 / 8
  else
    local nMax, c0
    if P.layout == "coax" then
      -- 上下旋翼差动总距：扭矩差能到总扭矩的五成多，外加桨距差本身的那份（拉力 × 半径的 2%）+ 方向舵（第七十三包：原来 0.24 Q，悬停转机头一秒才 6°；共轴转机头本来就灵）
      nMax = 0.55 * abs(Q) + 0.02 * max(T, 0) * P.R + 0.5 * rho * V * V * P.Sv * 0.9 * P.lt
      c0 = 0.9 * Izz
    else
      nMax = 0.11 * max(T, 0) * (P.sep or P.Lf * 0.6) * 0.5 * 2
      c0 = 1.1 * Izz
    end
    local need = Izz * rdotCmd + c0 * r - nWv
    local n = clamp(need, -nMax, nMax)
    rdot = (n - c0 * r + nWv) / Izz
    ttrMax = nMax
  end
  -- 发动机、旋翼转速
  local engK = U.engK or 1
  local pav = (S.mode == "off") and 0 or HP.avail(P, U.h, engK)                          -- 额定（扭矩 100%）
  local pmax = (U.over and S.mode ~= "off") and HP.avail(P, U.h, engK, HP.OVER) or pav    -- 按住 W：短时超扭矩
  local preq = (pMain + pTail) / ETA + P.pAcc
  local want
  if S.mode == "fly" and engK > 0 then
    -- 调速器：维持 100% 转速——照现在吃掉的功率给，转速低了多给
    want = clamp(preq + P.Irot * P.Om * P.Om * (1 - om) / 0.45, 0, pmax)
  elseif S.mode == "idle" and engK > 0 then
    want = min(P.pIdle, pav)
  else
    want = 0
  end
  -- 发动机的加速性：从地面慢车到最大功率大约 3 秒；已经在飞行转速上（燃气发生器转得快、数字调速器按总距提前给油）不到一秒；收油快
  local up = P.pEng / ((S.mode == "fly" and om > 0.9) and 0.9 or 3.0) * dt
  if want > S.pe then S.pe = min(want, S.pe + up) else S.pe = max(want, S.pe - 2.5 * up) end
  local pNet = S.pe * ETA - (S.pe > 0 and P.pAcc or 0) - pMain - pTail   -- 剩下的拿去加速旋翼（负的：旋翼在减速 / 靠气流带着转）
  local omd = pNet / (P.Irot * P.Om * P.Om * max(om, 0.05))
  S.om = clamp(om + omd * dt, 0, 1.12)
  S.omd = omd
  out.T = T * (1 - P.dl / (1 + (U.vt / 20) ^ 2))
  out.side, out.rdot = side, rdot
  out.preq, out.pav, out.tq = preq, pav, (pav > 1) and (preq / pav) or 0
  out.om, out.vi, out.ttr, out.ttrMax, out.stall, out.Q, out.pe, out.vrs = S.om, S.vi, ttr, ttrMax, stall, Q, S.pe, vrs
  return out
end
-- 机身阻力（牛，机体坐标：vx 往前、vy 往上、vz 往右的速度，米 / 秒）：每个方向按那个方向的速度平方（横流：迎角小的时候垂直那份 ∝ sin²，
--   原来按「总速度 × 分量」是线性的，机头压 10° 平飞就多出一倍阻力）
function HP.drag(P, h, vx, vy, vz)
  local q = 0.5 * HP.rho(h)
  return -q * P.f * vx * abs(vx), -q * P.fy * vy * abs(vy), -q * P.fz * vz * abs(vz)
end

---------------------------------------------------------------- 刚体（12-09 用户「直升机没有物理引擎」）
-- 上面那些只管旋翼（拉力多大、要多少功率、转速、尾桨）；这里把整架直升机当一个刚体：受力 → 加速度 → 速度 → 位置，力矩 → 角加速度 → 角速度 → 姿态。
--   原来（Fly.lua heliPhysics）姿态是二阶弹簧直接追准心要的倾角、拉力 = 重力 ×（1 + 总距 × 型号表的爬升率）× 手调的平移升力 / 地效
-- 坐标：位置、速度是米、米 / 秒（世界坐标同 Roblox：y 朝上）；姿态 R 是 3×3 旋转矩阵，按行存 9 个数，三列 = 机体的右 / 上 / 后
--   （同 Roblox CFrame 的 RightVector、UpVector、−LookVector：CFrame.new(x, y, z, R[1], …, R[9]) 就是这一架）；
--   机体角速度 w = { 俯仰（绕右轴，抬头为正）, 偏航（绕上轴，往左为正）, 滚转（绕后轴，往左为正）}（弧度 / 秒，同 CFrame.Angles 的转向）
-- ① 周期变距 → 桨盘相对桨轴倾斜（挥舞）：一阶滞后 τ = 16 / (γ Ω)（洛克数 γ：桨叶的气动力和惯性力之比，8 上下；Ω 30 弧度 / 秒 → 0.067 秒）；
--   最大 aMax（±12°）。前飞时桨盘自己往后倒（前行桨叶升力大往上挥）：后倒角 ≈ kBB × 前进比——速度稳定性：越飞越快机头越往上抬，
--   要一直往前推杆（教官替你推）；侧滑同理桨盘往来风的反方向倒（上反效应）
-- ② 拉力沿桨盘法线（大小照 HP.step：总距、转速、入流、地效、涡环、功率够不够），尾桨把机身往一边推（HP.step 的 side），
--   机身阻力（HP.drag，迎风 / 垂直 / 侧面三个面积），重力
-- ③ 桨毂力矩（每弧度桨盘倾斜）= 拉力 × 桨毂离重心的高 h + 桨毂刚度 K（铰外伸量 e：K = (片数 / 2) · e R · Ω² · S_β，S_β 一片桨的质量静矩 ≈ m_b R / 2，
--   m_b ≈ 27 kg/m² × 弦长 × 半径：UH-60 一片 116 kg）：跷跷板式（两片桨：AH-1S / W、UH-1N）K = 0，只靠拉力 × 高度——拉力一小（推杆过猛、低 g）
--   就没有操纵力矩；铰接式 e ≈ 4%；无铰 / 无轴承式 e ≈ 10%（虎、OH-1、RAH-66、AH-1Z：反应最快）。纵列（CH-47）俯仰靠前后旋翼差动总距：力矩大三倍
-- ④ 旋翼阻尼：机身一转桨盘要滞后 τ 才跟上 → 阻尼力矩 = 桨毂力矩 × τ × 角速度；平尾：迎角 × 动压 × 面积（桨盘面积的 1.6%）× 力臂（机身长一半）
--   ——速度稳定 + 俯仰阻尼；偏航照 HP.step（尾桨 / 共轴扭矩差 / 纵列横向变距 + 垂尾风标）
-- ⑤ 转动惯量：俯仰 m (0.14 L)²、滚转 m (0.065 L)²（UH-60 的公开数：俯仰 52000、滚转 6300 kg·m²；L 是型号表的机身长）
HP.HUB = {   -- 桨毂（没写的：两片桨跷跷板式，别的铰接式）；估的
  tiger = "hingeless", oh1 = "hingeless", rah66 = "hingeless", ah1z = "hingeless", oh58d = "hingeless",
}
local HUB_E = { teeter = 0, articulated = 0.04, hingeless = 0.1 }
HP.A_MAX = math.rad(12)   -- 周期变距能让桨盘倾多少
HP.K_BB = 0.3             -- 后倒：桨盘倾角 / 前进比（弧度）
local cos, sin, atan2, asin = math.cos, math.sin, math.atan2, math.asin
-- 刚体那部分参数（HP.params 里调）
local function bodyParams(P, d, c)
  local hub = HP.HUB[d.id or ""] or ((P.Nb <= 2) and "teeter" or "articulated")
  P.hub = hub
  local e = HUB_E[hub] or 0.04
  local mb = 27 * c * P.R
  P.Khub = (P.Nb / 2) * e * P.R * P.Om * P.Om * (mb * P.R / 2) * ((P.layout == "single") and 1 or 2)
  P.hHub = max(P.hubY, 1.0)
  P.tauF = 16 / (LOCK * P.Om)
  P.aMax = HP.A_MAX
  P.kBB = HP.K_BB
  P.kp, P.kr = 0.14 * P.Lf, 0.065 * P.Lf
  P.Sh = 0.016 * pi * P.R * P.R
  P.lh = 0.5 * P.Lf
  P.pitchK = (P.layout == "tandem") and 3 or 1
  -- 教官管总距用的增益：推一成总距功率涨多少（估：3 × 重量 × 悬停诱导速度 / 杆）→ 扭矩涨多少、旋翼转速变多快
  local vh = sqrt(P.mN * G0 / (2 * RHO0 * P.A))
  local dPdc = 3 * P.mN * G0 * vh
  P.dTq = dPdc / ETA / max(HP.avail(P, 0), 1)
  local kc = dPdc / (P.Irot * P.Om * P.Om)
  P.rpmKi, P.rpmKp = 1 / kc, 1.6 / kc
  -- 主轴往一边歪一点（真机的设计：主轴 / 尾桨装得高一点，悬停时尾桨那个侧推力的一半就抵消了，剩下的靠机身歪 2° 上下）
  P.cant = 0
  if P.tail then
    local pw = HP.levelPower(P, P.mN, 0, 0)
    local _, _, _, need = tailTrim(P, RHO0, 1, max(pw * ETA - P.pAcc, 0) / P.Om, 0)
    P.cant = -P.dir * 0.5 * asin(clamp(need / (P.mN * G0), 0, 0.2))
  end
end
HP.bodyParams = bodyParams

-- 新的刚体状态：p 位置（米）、R 姿态（9 个数，见上）、v 速度；mode 旋翼（HP.new：off / idle / fly）；om 旋翼转速（相对额定，给了就用它）
function HP.body(P, p, R, v, mode, om)
  local S = HP.new(P, mode)
  if om then S.om = om end
  return { p = { p[1], p[2], p[3] }, R = { R[1], R[2], R[3], R[4], R[5], R[6], R[7], R[8], R[9] }, v = { v[1], v[2], v[3] },
    w = { 0, 0, 0 }, af = 0, ar = 0, S = S, col = 0, T = 0, tq = 0 }
end
-- 现在的俯仰（抬头为正）、滚转（往右为正，±π）：同 Roblox CFrame:ToOrientation 的 x、−z
function HP.attitude(B)
  local R = B.R
  local pitch = asin(clamp(-R[6], -1, 1))   -- 往前的轴 = −后：y 分量 −R[6]
  local roll = atan2(-R[4], R[5])           -- 右轴的 y 分量往下 = 往右压坡度
  return pitch, roll
end

-- 桨盘法线（世界坐标）：机体的上轴先按主轴侧歪 cant、再按挥舞 af（往前倾为正）/ ar（往右倾为正）转
local function discN(P, B)
  local R = B.R
  local a2 = B.ar + (P.cant or 0)
  local ca, sa, cr, sr = cos(B.af), sin(B.af), cos(a2), sin(a2)
  local nbx, nby, nbz = sr, ca * cr, -sa * cr   -- 机体坐标（右, 上, 后）：往前倾 → 后轴的负方向
  return nbx * R[1] + nby * R[2] + nbz * R[3], nbx * R[4] + nby * R[5] + nbz * R[6], nbx * R[7] + nby * R[8] + nbz * R[9]
end
HP.discN = discN

-- 走一步。C：操纵 { cp 纵向周期变距 −1～1（+ 往前推）、cr 横向（+ 往右）、col 总距 0～1、rCmd 想要的偏航角速度（往左为正）}；
--   E：{ m 重量 kg、h 海拔（米）、z 桨毂离地（米，nil 不算地效）、engK 发动机剩几成、rotK 旋翼剩几成、tailOut 尾桨没了 }；
--   返回 out（HP.step 的那些 + F 合力 {x,y,z}（牛）、n 桨盘法线、vf / vu / vr 机体坐标的速度、Mh 桨毂力矩每弧度）
function HP.bodyStep(P, B, C, E, dt, out)
  out = out or {}
  local R, v, w, S = B.R, B.v, B.w, B.S
  local m = max(E.m or P.mN, 300)
  local rx, ry, rz = R[1], R[4], R[7]   -- 机体右轴（世界坐标）
  local ux, uy, uz = R[2], R[5], R[8]   -- 上
  local bx, by, bz = R[3], R[6], R[9]   -- 后
  local vf = -(v[1] * bx + v[2] * by + v[3] * bz)
  local vu = v[1] * ux + v[2] * uy + v[3] * uz
  local vr = v[1] * rx + v[2] * ry + v[3] * rz
  -- ① 桨盘倾斜
  local om = max(S.om, 0.05)
  local vtip = max(P.vtip * om, 1)
  local tauF = P.tauF / max(om, 0.3)
  local afT = clamp(C.cp or 0, -1, 1) * P.aMax - P.kBB * vf / vtip
  local arT = clamp(C.cr or 0, -1, 1) * P.aMax - P.kBB * vr / vtip
  local kf = min(1, dt / tauF)
  B.af = B.af + (afT - B.af) * kf
  B.ar = B.ar + (arT - B.ar) * kf
  local nx, ny, nz = discN(P, B)
  -- ② 旋翼（HP.step：拉力、功率、转速、尾桨、偏航角加速度）
  local V2 = v[1] * v[1] + v[2] * v[2] + v[3] * v[3]
  local vn = v[1] * nx + v[2] * ny + v[3] * nz
  local U = out.U or {}
  out.U = U
  U.m, U.col, U.vn, U.vt, U.V = m, clamp(C.col or 0, 0, 1), vn, sqrt(max(V2 - vn * vn, 0)), sqrt(V2)
  U.h, U.z, U.r, U.rCmd, U.vlat = E.h or 0, E.z, w[2], C.rCmd or 0, vr
  U.engK, U.rotK, U.tailOut, U.over = E.engK, E.rotK, E.tailOut, C.over
  HP.step(P, S, U, dt, out)
  local T = out.T
  local side = out.side or 0
  -- 力
  local dfx, dfy, dfz = HP.drag(P, U.h, vf, vu, vr)   -- 往前 / 上 / 右
  local Fx = nx * T + rx * (side + dfz) + ux * dfy - bx * dfx
  local Fy = ny * T + ry * (side + dfz) + uy * dfy - by * dfx - m * G0
  local Fz = nz * T + rz * (side + dfz) + uz * dfy - bz * dfx
  -- ③④ 力矩（机体坐标）
  local Mh = max(T, 0) * P.hHub + P.Khub * om * om
  local rho = HP.rho(U.h)
  local Mstab = 0
  if vf > 3 then
    local alpha = atan2(-vu, vf)
    -- 平尾的迎角稳定扣掉机身本身的不稳定（机身像个钝头体，迎角一大就往更大的方向翻）：净的一半不到；俯仰阻尼照平尾的
    local qS = 0.5 * rho * vf * vf * P.Sh * 1.5
    Mstab = -qS * clamp(alpha, -0.5, 0.5) * P.lh - 0.5 * rho * vf * P.Sh * 3.5 * P.lh * P.lh * w[1]
  end
  local Mx = (-Mh * B.af - Mh * tauF * w[1]) * P.pitchK + Mstab
  local Mz = -Mh * B.ar - Mh * tauF * w[3]
  local Ip, Ir = m * P.kp * P.kp, m * P.kr * P.kr
  -- 积分（半隐式：先速度后位置）
  local p = B.p
  v[1] = v[1] + Fx / m * dt
  v[2] = v[2] + Fy / m * dt
  v[3] = v[3] + Fz / m * dt
  p[1], p[2], p[3] = p[1] + v[1] * dt, p[2] + v[2] * dt, p[3] + v[3] * dt
  w[1] = w[1] + Mx / Ip * dt
  w[2] = w[2] + (out.rdot or 0) * dt
  w[3] = w[3] + Mz / Ir * dt
  HP.rotate(B, w[1] * dt, w[2] * dt, w[3] * dt)
  B.col, B.T, B.tq, B.side, B.pe, B.pav = U.col, T, out.tq or 0, side, out.pe or 0, out.pav or 0
  out.F = out.F or {}
  out.F[1], out.F[2], out.F[3] = Fx, Fy, Fz
  out.n = out.n or {}
  out.n[1], out.n[2], out.n[3] = nx, ny, nz
  out.vf, out.vu, out.vr, out.Mh = vf, vu, vr, Mh
  return out
end
-- 姿态绕机体轴转一下（ax 俯仰、ay 偏航、az 滚转，弧度：同 w 的方向），再正交化
function HP.rotate(B, ax, ay, az)
  local ang = sqrt(ax * ax + ay * ay + az * az)
  local R = B.R
  if ang > 1e-12 then
    local kx, ky, kz = ax / ang, ay / ang, az / ang
    local c, s = cos(ang), sin(ang)
    local t = 1 - c
    -- 罗德里格斯：机体坐标里的旋转矩阵 Q，R ← R·Q
    local q11, q12, q13 = t * kx * kx + c, t * kx * ky - s * kz, t * kx * kz + s * ky
    local q21, q22, q23 = t * kx * ky + s * kz, t * ky * ky + c, t * ky * kz - s * kx
    local q31, q32, q33 = t * kx * kz - s * ky, t * ky * kz + s * kx, t * kz * kz + c
    for i = 0, 2 do
      local a1, a2, a3 = R[i * 3 + 1], R[i * 3 + 2], R[i * 3 + 3]
      R[i * 3 + 1] = a1 * q11 + a2 * q21 + a3 * q31
      R[i * 3 + 2] = a1 * q12 + a2 * q22 + a3 * q32
      R[i * 3 + 3] = a1 * q13 + a2 * q23 + a3 * q33
    end
  end
  -- 正交化：上轴归一、后轴去掉上轴分量归一、右 = 上 × 后
  local ux, uy, uz = R[2], R[5], R[8]
  local l = sqrt(ux * ux + uy * uy + uz * uz)
  ux, uy, uz = ux / l, uy / l, uz / l
  local bx, by, bz = R[3], R[6], R[9]
  local d = bx * ux + by * uy + bz * uz
  bx, by, bz = bx - d * ux, by - d * uy, bz - d * uz
  l = sqrt(bx * bx + by * by + bz * bz)
  bx, by, bz = bx / l, by / l, bz / l
  R[1], R[4], R[7] = uy * bz - uz * by, uz * bx - ux * bz, ux * by - uy * bx
  R[2], R[5], R[8] = ux, uy, uz
  R[3], R[6], R[9] = bx, by, bz
end
-- 机头朝 yaw（同 Fly.lua：atan2(−看的方向.x, −看的方向.z)）、俯仰 pitch、往右滚 roll 的姿态（同 CFrame.Angles(0, yaw, 0) * CFrame.Angles(pitch, 0, −roll)）
function HP.Rof(yaw, pitch, roll)
  local cy, sy = cos(yaw), sin(yaw)
  local cp, sp = cos(pitch), sin(pitch)
  local cr, sr = cos(-roll), sin(-roll)
  -- Ry · Rx · Rz
  local a = { cy, 0, sy, 0, 1, 0, -sy, 0, cy }
  local b = { 1, 0, 0, 0, cp, -sp, 0, sp, cp }
  local c = { cr, -sr, 0, sr, cr, 0, 0, 0, 1 }
  local function mul(x, y)
    local o = {}
    for i = 0, 2 do
      for j = 1, 3 do o[i * 3 + j] = x[i * 3 + 1] * y[j] + x[i * 3 + 2] * y[3 + j] + x[i * 3 + 3] * y[6 + j] end
    end
    return o
  end
  return mul(mul(a, b), c)
end

---------------------------------------------------------------- 教官（战雷的「教官」：玩家给想要的姿态和升降，教官打周期变距、总距、脚蹬）
-- 只能用这架直升机真有的操纵力矩和功率：重的、跷跷板式的转得慢，功率不够的爬不上去，转速掉了拉力跟着掉——它只是替你算「这一下杆该放哪」
-- want = { pitch 想要的俯仰（抬头为正）、roll 想要的滚转（往右为正，±π）、r 想要的偏航角速度（往左为正）、
--          vy 想要的升降速度（米 / 秒），或者 colMax = true（总距拉到这台发动机给得出的最大：W 按住）、colDirect（0～1：直接给）、
--          qMax / pMax 俯仰 / 滚转角速度上限（弧度 / 秒）、tqMax 自动总距最多用到几成扭矩（默认 1.0）、
--          drift（或者 driftF / driftR 分开）0～1：低速收住飘移 }
-- E 同 bodyStep；返回 C（同一张表反复用）
function HP.instructor(P, B, E, want, dt, C)
  C = C or {}
  local R, w, S = B.R, B.w, B.S
  local m = max(E.m or P.mN, 300)
  local pitch, roll = HP.attitude(B)
  local om = max(S.om, 0.05)
  local vtip = max(P.vtip * om, 1)
  local tauF = P.tauF / max(om, 0.3)
  local Mh = max(max(B.T, 0) * P.hHub + P.Khub * om * om, 1)
  local Ip, Ir = m * P.kp * P.kp, m * P.kr * P.kr
  local v = B.v
  local vf = -(v[1] * R[3] + v[2] * R[6] + v[3] * R[9])
  local vr = v[1] * R[1] + v[2] * R[4] + v[3] * R[7]
  -- 配平：尾桨把机身往一边推（P.dir = 1 往右）——悬停要往另一边压一点坡度顶住（真机悬停也是歪着的，左轮先着地）
  local trimR = 0
  if B.T > 1 then trimR = (-asin(clamp((B.side or 0) / B.T, -0.25, 0.25)) - (P.cant or 0)) * clamp(R[5] * 2, 0, 1) end   -- 侧过 60° 以上不配（倒飞时没意义）
  -- 低速、玩家没给方向时收住飘移（want.drift 0～1）：往飘的反方向带一点杆（往右飘 → 往左压坡度；往前飘 → 抬头）
  --   （driftF / driftR 前后 / 左右分开给：玩家在往前推杆的时候只收左右的）
  local dF = want.driftF or want.drift or 0
  local dR = want.driftR or want.drift or 0
  local pitchW = (want.pitch or 0) + dF * clamp(vf * 0.05, -0.2, 0.2)
  local rollW = (want.roll or 0) + trimR + dR * clamp(-vr * 0.06, -0.2, 0.2)
  -- 俯仰：姿态差 → 想要的角速度 → 想要的角加速度 → 要的力矩 → 桨盘倾角 → 杆位（补上后倒）
  local qD = clamp(2.6 * (pitchW - pitch), -(want.qMax or 1.2), want.qMax or 1.2)
  local eR = rollW - roll
  if eR > pi then eR -= 2 * pi elseif eR < -pi then eR += 2 * pi end
  local pD = clamp(3.5 * eR, -(want.pMax or 2), want.pMax or 2)   -- 往右为正
  local wxDot = 7 * (qD - w[1])
  local wzDot = 10 * (-pD - w[3])
  local Mx = Ip * wxDot / P.pitchK + Mh * tauF * w[1]
  local Mz = Ir * wzDot + Mh * tauF * w[3]
  C.cp = clamp((-Mx / Mh + P.kBB * vf / vtip) / P.aMax, -1, 1)
  C.cr = clamp((-Mz / Mh + P.kBB * vr / vtip) / P.aMax, -1, 1)
  C.rCmd = want.r or 0
  C.over = want.colMax == true   -- 按住 W：主减速器短时超扭矩（HP.avail 的 xk）
  -- 总距
  local colWant
  if want.colDirect then
    colWant = want.colDirect
    B.iVy = 0
  else
    -- 升降速度：比例 + 积分（积分补上算不准的那点：地效、涡环、旋翼受伤……）；拉力沿桨盘法线（真的法线：机身姿态 + 挥舞，
    --   快速前飞时桨盘比机身多倾十几度，只按机身算会少给总距、一路掉高度）
    local nx, ny, nz = discN(P, B)
    local vy = v[2]
    local tgt = want.colMax and 40 or (want.vy or 0)
    local err = clamp(tgt - vy, -15, 15)
    local iv = B.iVy or 0
    if want.colMax then
      iv = 0
    elseif math.abs(err) < 1.5 and not (err > 0 and B.colLim) then   -- 快到了才积（大的变化靠比例；总距被卡着的时候不往上积——不然放开以后冲过头）
      iv = clamp(iv + 0.9 * err * dt, -3, 3)
    end
    B.iVy = iv
    -- 要的垂直加速度：往下最多 5 米 / 秒²（松开 W 时别一下把总距抽到底、再掉下去一大截），往上最多 6
    local vn = v[1] * nx + v[2] * ny + v[3] * nz
    local V2 = v[1] * v[1] + v[2] * v[2] + v[3] * v[3]
    local vt = sqrt(max(V2 - vn * vn, 0))
    -- （往下掉得快的时候往上给到 12：旋翼在大下降率里靠迎面的气流能拉出两倍重量，教官不替你省着）
    local aCmd = want.colMax and (1.6 * err) or clamp(1.6 * err + iv, -5, (vy < -6) and 12 or 6)
    local Treq = m * (G0 + aCmd) / max(ny, 0.35) / (1 - P.dl / (1 + (vt / 20) ^ 2))
    -- 桨盘侧过 70° 以上（大坡度、倒飞）：拉力已经托不住了，再拉总距只是把飞机往旁边 / 往下推——收到一成半重量（留着操纵力矩：
    --   跷跷板式的操纵力矩全靠拉力，留四成；低过载时跷跷板式会「打桅杆」，真机也不敢）
    local kUp = smooth01((ny - 0.1) / 0.4)
    Treq = kUp * Treq + (1 - kUp) * ((P.hub == "teeter") and 0.4 or 0.15) * m * G0
    local U = C.U or {}
    C.U = U
    U.h, U.vn, U.vt = E.h or 0, vn, vt
    colWant = HP.colFor(P, S, U, max(Treq, 0) / max(E.rotK or 1, 0.2))
  end
  local engOff = (S.mode == "off") or ((E.engK or 1) <= 0)
  local lim = false
  if not want.colDirect then
    -- 扭矩：自动总距不让发动机超过 tqMax（超了转速往下掉、拉力跟着掉）；按住 W 拉到底就是用到 tqMax。
    --   照「推一成总距扭矩涨多少」直接估出正好用到 tqMax 的那个总距（不是超了往回抽、抽多了再推——那样来回抖）
    if not engOff and (B.tq or 0) > 0 then
      local cT = B.col + ((want.tqMax or (want.colMax and HP.OVER) or 1.0) - B.tq) / (P.dTq * 1.3)
      if colWant > cT then colWant, lim = cT, true end
    end
    -- 转速：发动机给不够（熄火自转、超负荷）时，总距上限按转速的比例积分往下放、保住转速（熄火的保 100%，发动机在转的让它掉到 97%）；
    --   熄火自转快落地时按住 W 是玩家自己要拉平：拿旋翼的动能换拉力，转速掉就掉
    local omT = engOff and 1.0 or 0.97
    local cap = B.colCap or 1
    -- 发动机还在加速（猛拉总距的头一下：功率跟不上、转速先掉一点再回来）不算超负荷，不往下放；掉到 90% 以下照样放
    if engOff or (B.pe or 0) >= 0.97 * (B.pav or 0) or S.om < 0.9 then
      cap = cap + (P.rpmKi * (S.om - omT) + P.rpmKp * (S.omd or 0)) * dt
    end
    if not engOff and S.om > 0.985 then cap = cap + 0.5 * dt end   -- 发动机好好的、转速回来了：上限慢慢放开
    cap = clamp(min(cap, max(B.col, colWant) + 0.15), 0, 1)        -- 上限不甩在实际总距上面太远（真要它管的时候来得及）
    B.colCap = cap
    if colWant > cap and not (want.colMax and engOff) then colWant, lim = cap, true end
  end
  B.colLim = lim
  -- 总距杆有行程速度（一秒最多推拉一倍半多：飞行员从底到顶不到一秒）
  C.col = clamp(B.col + clamp(colWant - B.col, -1.6 * dt, 1.6 * dt), 0, 1)
  return C
end

return HP

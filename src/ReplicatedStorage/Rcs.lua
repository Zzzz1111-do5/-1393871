--!optimize 2
-- 全面大战场（共用）——雷达反射截面（RCS）模型。纯 Lua（Roblox 的 CFrame / Vector3 只在 RC.dirIn / RC.ofModel 里用），
--   客户端 Radar.lua（机载雷达、锁定）/ AaFcs.lua（防空车雷达）/ LoadoutWin.lua（挂载窗口）/ TechUI.lua（资料卡）、
--   服务器 Air.lua（雷达弹导引头）/ AIAir.lua（电脑战斗机）/ GroundRadar.lua（防空车锁定复核）、lune 测试 tools/test/rcs.luau 都用这一份。
--   用户 11-28「引入一下rcs这个概念」：原来是每型一个迎头值 × 一个通用的方位公式 + 每件外挂加一点（Radars.lua，按出发时的挂载方案算，
--     打光了 / 抛了副油箱也不变，电脑战斗机、地面防空雷达根本不看 RCS）。
--   用户 12-08「挂导弹要能影响隐身 你把rcs做的细节一点」：整套换成这里——
--   ① 机身：每型迎头值（干净构型、X 波段、平视；FRONT）+ 外形类别（CLS：三代 / 四代 / 减缩 / 隐身 / 飞翼 / 轰炸机 / 无人机 / 直升机 / 隐身直升机）：
--      · 水平一圈 7 个关键角（0 / 30 / 60 / 90 / 120 / 150 / 180°）比迎头大多少 dB，中间余弦平滑；
--      · 俯仰：越往上 / 往下看越大一点（gel），快到正上 / 正下方时是机翼、机身大平面的镜面反射（top / bot，宽 PW°）；
--      · 普通飞机正侧面一道镜面闪（机身侧面、垂尾：flash，宽 fw°，平视）；
--      · 隐身机的「平面对齐」：前缘、后缘都对齐到少数几个方向——每个方向的法线上一道很窄很强的尖峰（AF 的 le：前缘后掠角 → 机头左右各一道；
--        te：后缘 → 尾后左右各一道）；斜垂尾把侧闪从平视挪到侧面偏上（AF 的 cant：外倾角）；
--      · 再叠一层几 dB 的细纹（rip：多个散射点干涉，角度一变 RCS 就跳——同一架飞机机动时雷达上的回波忽强忽弱）。
--   ② 外挂（还挂着的，按服务器的 Stores 属性，不是出发时的方案）：每件按真弹的尺寸（AirDefs.W 的 shape：长 L、直径 d、弹翼 fin，单位格）——
--      迎头（导引头罩 + 弹翼前缘）≈ 3d² + 0.5·fin²、尾后（发动机喷口空腔）≈ 6d²、正侧面（圆柱的镜面，平滑过的）≈ 4·d·L²（米）；
--      副油箱头尾是光滑的整流罩（1.5d²）；火箭巢前后一排管口（5d²，打空了巢还在）。从上面看翼下 / 机腹的外挂被机翼挡住一大半。
--      挂架 + 发射导轨（PYLON）只要这个挂点配了东西就在：**打光了、抛了副油箱挂架照样在**；多联挂架（一个挂点两枚以上）另加挂架梁（RACK）。
--   ③ 弹舱：主弹舱开门（Bay 属性）——舱是个大空腔（门洞对着雷达时最大：从正下方看 ≈ 4 × 舱口面积），舱里的弹也露出一半；
--      侧弹舱（BayS）开门：两侧的舱口朝外下 45°；挂架把弹伸 / 转出舱外——那枚弹按外挂算。
--      歼-20 的侧弹舱是「闭门」的（AirDefs sideArm）：开门、转出、关门——门只在中间那一段开着，转出去以后门关上、弹挂在外面。
--   ④ 起落架放下（Gear：舱门、支柱、机轮）；⑤ 被打坏（WtaP：每块部件掉的血——蒙皮破了、吸波涂层没了，每块最多加 DMG m²）；
--   ⑥ 雷达波段：隐身外形主要对付 X 波段的火控雷达，波长长的（C / S / L 波段的搜索雷达）效果打折（CLS 的 band：同一架隐身机看起来大几倍），
--      Ku 波段（波长更短）小一点；普通飞机差不多（不乘）。外挂、挂架、舱、起落架、损伤不分波段。
--   距离：雷达方程——同一部雷达能发现的距离 ∝ RCS 的四次方根（RC.rangeK，对 5 m² 说的：雷达表 Radars.lua / GroundRadars.lua 的公里数都是对 5 m² 的战斗机迎头）
--   数都是公开说法的中间值、按外形估的（隐身机各家说法差一两个数量级；尖峰、侧闪的 dB 是按公开的 RCS 方位图的样子估的）——全部算「估」。
--   用法：S = RC.build(型号表, { key, load, stores, bay, bayS, gear, wtaP, W }) → RC.at(S, x, y, z, 波段)（x / y / z：「目标 → 雷达」的单位向量在目标机体坐标里，
--     x 右、y 上、z 前）；实体：RC.ofModel(模型, AirDefs)（按属性缓存）、RC.emAt(模型, 目标 CFrame, 雷达位置, 波段, AirDefs)；
--     RC.summary(S, 波段)（迎头 / 侧面 / 尾后 / 正下方 / 一圈平均）、RC.polar(S, n, 俯仰°, 波段)（挂载窗口的方位图）
local RC = {}
RC.M = 2.8          -- 1 米多少格（同 AirDefs.M）
RC.SIGMA0 = 5       -- 雷达表的作用距离是对这么大（m²，三代战斗机迎头）说的
RC.PW = 26          -- 正上 / 正下方平面镜面反射的宽度°
RC.RIP = 2          -- 细纹默认幅度 dB
RC.DMG = 0.15       -- 一块部件打烂了加多少 m²（蒙皮破洞、吸波涂层脱落）

local exp, sin, sqrt, abs, max, deg, rad, atan2, asin = math.exp, math.sin, math.sqrt, math.abs, math.max, math.deg, math.rad, math.atan2, math.asin
local function db(x) return 10 ^ (x / 10) end
local function clamp(x, a, b) if x < a then return a elseif x > b then return b end return x end
local function gauss(dx, w) local q = dx / w return exp(-q * q) end

---------------------------------------------------------------- ① 每型迎头（m²：干净构型、X 波段、平视；原 Radars.lua 的 RD.RCS 搬过来）
RC.FRONT = {
  -- 中国（多是估的）
  j6 = 4, j8 = 8, j10 = 1.5, j11 = 12, j15t = 10, j16 = 8, j20 = 0.01, j35 = 0.02, j36 = 0.002, h6k = 60, gj11 = 0.01, gj2 = 1,
  -- 美国、日本
  f16 = 1.2, f15 = 15, f14 = 25, f22 = 0.0003, f35 = 0.005, a10c = 20, b2 = 0.001, mq9 = 1,
  f117 = 0.003,   -- 12-19 F-117A：公开说法 0.001～0.01 m²（维基 0.001、古德尔 0.009、最常引的 0.003）
  -- 俄罗斯
  mig29 = 5, su27 = 15, su35 = 3, su57 = 0.3, su25 = 10, su15 = 10,
  -- 直升机（旋翼的回波大）
  z20 = 8, uh60 = 10, ch47 = 30, mi24 = 15, mi28 = 10, ka52 = 8, tiger = 3, ah1w = 3, ah1s = 3, oh1 = 1, ah64dj = 4, mi8 = 15, nh90 = 6,
  uh1n = 5, z8 = 20, ch47j = 30, uh60ja = 10,
  ah1z = 3, oh58d = 1.5, mh60l = 10, ah64a = 4, ah64d = 4,
  z10 = 3, z10w = 3, z21 = 4, z9w = 3, z9wa = 3, mi171 = 15, ka58 = 0.5,   -- 12-05 补（估）：武直-10 / 直-9 窄机身照 AH-1 / 虎，直-21 照 AH-64，米-171 照米-8，卡-58 是隐身外形的方案机
  rah66 = 0.1,   -- 科曼奇：隐身外形、内弹舱、旋翼桨毂整流罩（公开说法比 AH-64 小几百倍；这里照直升机的量级估）
}
RC.FRONT_DEF = { jet = 5, heli = 8 }   -- 表里没有的按种类
-- 科技树里借型号的版本迎头不一样的（老型号没上吸波涂料、进气道不一样；同 Radars.lua 的 RD.VAR）
RC.FRONT_VAR = { cn_j10a = 3, cn_j11 = 15, us_f16a = 1.5, ru_su27sm = 15, ru_su30sm = 12 }

---------------------------------------------------------------- 外形类别（dB，比迎头大多少）
--   az：水平 0 / 30 / 60 / 90 / 120 / 150 / 180°；top / bot：正上 / 正下方（平面镜面）；gel：俯仰 90° 时机身一般增大多少（按 |sin 俯仰| 线性）；
--   flash：正侧面镜面闪比 az[90°] 再大多少（宽 fw°，俯仰宽 8°）；spike / tspike：前缘 / 后缘尖峰（比迎头大多少，宽 sw°，俯仰宽 10°）；
--   cantDb：斜垂尾侧闪（比迎头大多少，方位 90°、俯仰 = 外倾角，各宽 4°；对面那块从下面看到的弱 6 dB）；rip：细纹幅度；
--   band：别的波段看它是 X 波段的几倍（没写的 1）
RC.CLS = {
  gen3 = { az = { 0, 3, 6, 12, 7, 4, 5 }, top = 15, bot = 17, gel = 3, flash = 8, fw = 4 },           -- 二、三代（歼-6、歼-8、苏-15）：机头进气 / 大垂尾
  gen4 = { az = { 0, 2, 5, 12, 6, 4, 4 }, top = 16, bot = 18, gel = 3, flash = 8, fw = 4 },           -- 四代（侧卫、F-15、F-14、米格-29、A-10、苏-25）
  red = { az = { 0, 3, 7, 15, 8, 6, 6 }, top = 18, bot = 20, gel = 4, flash = 9, fw = 4, rip = 2.5 }, -- 减缩过的四代（F-16C、歼-10、歼-16、苏-35：进气道遮挡、吸波涂料——迎头小得多，侧面没怎么变）
  stealth = { az = { 0, 3, 6, 14, 10, 8, 11 }, top = 28, bot = 30, gel = 6, flash = 4, fw = 3, spike = 22, tspike = 18, sw = 2.5, cantDb = 24, rip = 3,
    band = { Ku = 0.8, C = 2, S = 4, L = 10 } },                                                    -- 隐身战斗机（F-22、F-35、歼-20、歼-35、苏-57）
  wing = { az = { 0, 1, 3, 6, 4, 3, 6 }, top = 30, bot = 32, gel = 6, spike = 22, tspike = 20, sw = 2, rip = 3,
    band = { Ku = 0.8, C = 1.8, S = 3, L = 8 } },                                                   -- 飞翼 / 无尾（B-2、攻击-11、歼-36）：没有垂尾，侧面也小
  -- 多面体（F-117A，12-19）：全是斜着的平面——回波集中在很少几个很窄的方向（前缘 / 后缘的尖峰比曲面隐身机更尖），侧面的斜板把波打到天上 / 地上：
  --   正侧面跟迎头差不多（战雷解包的系数：迎头 0.00236、侧面 0.00283、尾后 0.0283——侧面 +0.8 dB、尾后 +10.8 dB）；肚皮是一整块平板，
  --   从正下方看镜面反射最大；专门对着 X 波段的火控雷达算的，波长长的搜索雷达打折打得比后来的曲面隐身机多（1999 年就是被米波雷达发现的）
  facet = { az = { 0, 1, 1, 1, 3, 7, 11 }, top = 26, bot = 34, gel = 6, flash = 2, fw = 2, spike = 24, tspike = 20, sw = 1.8, cantDb = 20, rip = 3.5,
    band = { Ku = 0.8, C = 2.5, S = 5, L = 14 } },
  bomber = { az = { 0, 2, 5, 12, 6, 4, 3 }, top = 14, bot = 15, gel = 3, flash = 8, fw = 5 },         -- 轰-6K
  uav = { az = { 0, 3, 6, 12, 6, 4, 5 }, top = 16, bot = 16, gel = 3, flash = 6, fw = 4 },            -- 翼龙 / MQ-9
  heli = { az = { 0, 1, 3, 6, 4, 2, 3 }, top = 12, bot = 10, gel = 2, flash = 5, fw = 6, rip = 1.5 }, -- 直升机：旋翼桨毂哪个方向都大，侧面机身
  hstealth = { az = { 0, 1, 3, 8, 5, 3, 5 }, top = 15, bot = 14, gel = 3, flash = 3, fw = 5, rip = 2,
    band = { Ku = 0.85, C = 1.5, S = 2.5, L = 5 } },                                                -- 隐身外形的直升机（科曼奇、卡-58）
}
-- 每型：外形类别 + 平面对齐的角度（估）。le 前缘后掠°（尖峰在机头左右各 le°）、te 后缘（尖峰在尾后左右各 te°）、cant 垂尾外倾°；
--   spike / tspike / cantDb 写了的盖掉类别的（苏-57 迎头本来就大，尖峰相对小）。没写的：固定翼 gen4、直升机 heli
RC.AF = {
  j6 = { cls = "gen3" }, j8 = { cls = "gen3" }, su15 = { cls = "gen3" },
  j10 = { cls = "red" }, j16 = { cls = "red" }, f16 = { cls = "red" }, su35 = { cls = "red" },
  j11 = { cls = "gen4" }, j15t = { cls = "gen4" }, f15 = { cls = "gen4" }, f14 = { cls = "gen4" }, mig29 = { cls = "gen4" }, su27 = { cls = "gen4" },
  su25 = { cls = "gen4" }, a10c = { cls = "gen4" },
  h6k = { cls = "bomber" }, gj2 = { cls = "uav" }, mq9 = { cls = "uav" },
  f22 = { cls = "stealth", le = { 42 }, te = { 17, 42 }, cant = 28 },   -- 前缘 42°、后缘前掠 17°（平尾后缘和机翼前缘平行：42°）、垂尾外倾 28°
  f35 = { cls = "stealth", le = { 34 }, te = { 14 }, cant = 20 },
  j20 = { cls = "stealth", le = { 45 }, te = { 18 }, cant = 25 },       -- 估：鸭翼和机翼前缘差不多平行
  j35 = { cls = "stealth", le = { 40 }, te = { 16 }, cant = 25 },       -- 估
  su57 = { cls = "stealth", le = { 42 }, te = { 14 }, cant = 26, spike = 15, tspike = 12, cantDb = 17 },
  b2 = { cls = "wing", le = { 33 }, te = { 33 } },                       -- 前缘 33°，锯齿后缘和前缘平行
  f117 = { cls = "facet", le = { 67.5 }, te = { 46, 60 }, cant = 40 },   -- 前缘 67.5°，W 形后缘：外段（升降副翼）46°、机尾两条边 60°；V 尾外倾 40°
  gj11 = { cls = "wing", le = { 45 }, te = { 45 } },                     -- 估
  j36 = { cls = "wing", le = { 45 }, te = { 45 } },                      -- 估
  rah66 = { cls = "hstealth" }, ka58 = { cls = "hstealth" },
}

---------------------------------------------------------------- ② 外挂、挂架
RC.STORE_DEF = {   -- 没有 shape 的按种类（米）
  aam = { L = 3.6, d = 0.18, fin = 0.5 }, agm = { L = 3.2, d = 0.3, fin = 0.7 }, bomb = { L = 3.0, d = 0.36, fin = 0.6 },
  rkt = { L = 1.8, d = 0.42, fin = 0 }, tank = { L = 4.5, d = 0.7, fin = 0 }, sam = { L = 1.6, d = 0.07, fin = 0.15 },
}
RC.PYLON = { n = 0.03, b = 2.0, t = 0.02 }   -- 挂架 + 发射导轨（m²）
RC.RACK = { n = 0.05, b = 1.5, t = 0.04 }    -- 多联挂架的挂架梁
-- 一件外挂：迎头 n、正侧面 b、尾后 t（m²）
function RC.storeSig(w)
  local k = (w and w.kind) or "aam"
  local df = RC.STORE_DEF[k] or RC.STORE_DEF.aam
  local sh = w and w.shape
  local L = (sh and sh.L and sh.L / RC.M) or df.L
  local d = (sh and sh.d and sh.d / RC.M) or df.d
  local fin = (sh and sh.fin and sh.fin / RC.M) or df.fin or 0
  local side = 4 * d * L * L
  if k == "tank" then return { n = 1.5 * d * d, b = side, t = 1.5 * d * d } end
  if k == "rkt" then return { n = 5 * d * d, b = side, t = 5 * d * d } end
  local f2 = 0.5 * fin * fin
  return { n = 3 * d * d + f2, b = side, t = 6 * d * d + f2 }
end
-- 外挂（圆柱）在视线下的 RCS：c = 视线和弹轴夹角的余弦（1 迎头、−1 尾后），y = 视线的上下分量（> 0 雷达在上面）
local function storeAt(s, c, y)
  local ax = (c >= 0) and s.n or s.t
  local off = deg(asin(clamp(c, -1, 1)))   -- 离正侧面几度
  local v = ax * c * c + s.b * (gauss(off, 12) + 0.03 * (1 - c * c))
  if s.under and y > 0 then v = v * (1 - 0.8 * y) end   -- 从上面看：翼下 / 机腹的被机翼、机身挡住
  return v
end
-- 舱口（开着门的空腔）：A 舱口面积（m²），c = 视线和舱口朝向的夹角余弦
local function cavAt(A, c) local q = max(0, c) return A * (0.25 + 4 * q * q) end

---------------------------------------------------------------- 细纹（确定的：同一个方位每次一样，测试好对）
local function hash(s)
  local h = 7
  for i = 1, #s do h = (h * 31 + string.byte(s, i)) % 1000003 end
  return h
end
local function ripple(ph, a, e)   -- a / e：弧度
  return 0.55 * sin(a * 23.7 + ph) + 0.3 * sin(a * 51.3 + 2 * ph + e * 17.1) + 0.15 * sin(e * 33 + 3 * ph)
end
local function lerp7(k, a)   -- a：0～180°
  local i = math.floor(a / 30)
  if i >= 6 then return k[7] end
  local t = (a - i * 30) / 30
  t = (1 - math.cos(t * math.pi)) / 2
  return k[i + 1] + (k[i + 2] - k[i + 1]) * t
end

---------------------------------------------------------------- 状态
-- 这一型（科技树版本优先）干净构型的迎头
function RC.frontOf(d, key)
  if not d then return RC.SIGMA0 end
  return (key and RC.FRONT_VAR[key]) or RC.FRONT[d.id or ""] or RC.FRONT_DEF[d.kind or "jet"] or RC.SIGMA0
end
function RC.clsOf(d)
  local af = d and RC.AF[d.id or ""]
  return (af and af.cls) or ((d and d.kind == "heli") and "heli" or "gen4")
end
-- 一架飞机这一刻的 RCS 状态。d：AirDefs 的型号表；o = {
--   key 科技树键、load { wid | false, … }（每个挂点配的什么，同 Load 属性）、stores { n, … }（每个挂点还剩几枚，同 Stores 属性；nil = 满挂）、
--   bay / bayS 主 / 侧弹舱门 0～1、gear 起落架 0～1、wtaP 部件血量串（WtAir 的 WtaP：每块一个 0～9）、W AirDefs.W }
function RC.build(d, o)
  o = o or {}
  local id = (d and d.id) or ""
  local af = RC.AF[id] or {}
  local cls = RC.clsOf(d)
  local base = RC.CLS[cls] or RC.CLS.gen4
  local P = {}
  for k, v in pairs(base) do P[k] = v end
  for _, k in ipairs({ "spike", "tspike", "cantDb" }) do if af[k] then P[k] = af[k] end end
  local S = { id = id, cls = cls, P = P, front = RC.frontOf(d, o.key), le = af.le, te = af.te, cant = af.cant,
    ph = (hash(id) % 6283) / 1000, ext = {}, bayM = nil, bayS = nil, gearK = 0, dmg = 0, nExt = 0, nBay = 0 }
  local W, load, left = o.W or {}, o.load, o.stores
  local mainSt, sideSt = {}, {}
  for i, stn in ipairs((d and d.st) or {}) do
    local wid = load and load[i]
    local w = (type(wid) == "string") and W[wid] or nil
    if w then
      local cap = (w.kind == "rkt") and 1 or ((stn.n and stn.n[wid]) or 1)   -- 满挂几件（火箭巢一个巢）
      local n = cap
      if left and left[i] ~= nil then
        if w.kind == "rkt" then n = 1                                         -- 火箭巢打空了巢还在
        else n = clamp(math.floor(left[i]), 0, cap) end
      end
      local sg = RC.storeSig(w)
      local pos = stn.pos
      local under = not (pos and pos.Y > 0.3)   -- 翼下、机腹（翼尖导轨、背上的不算被挡）
      if stn.bay then
        if n > 0 then
          local e = { n = sg.n, b = sg.b, t = sg.t, k = n, under = under }
          if stn.bay == "main" then table.insert(mainSt, e) else table.insert(sideSt, e) end
          S.nBay += n
        end
      else
        if n > 0 then
          table.insert(S.ext, { n = sg.n, b = sg.b, t = sg.t, k = n, under = under })
          S.nExt += n
        end
        table.insert(S.ext, { n = RC.PYLON.n, b = RC.PYLON.b, t = RC.PYLON.t, k = 1, under = under, pylon = true })   -- 挂架照算
        if cap > 1 then table.insert(S.ext, { n = RC.RACK.n, b = RC.RACK.b, t = RC.RACK.t, k = 1, under = under, pylon = true }) end
      end
    end
  end
  -- 弹舱（AirDefs 的 bays：z0 / z1 / w 格；侧弹舱左右各一个）
  local B = d and d.bays
  if B and B.main then
    local A = abs((B.main.z1 or 0) - (B.main.z0 or 0)) / RC.M * (B.main.w or 0) / RC.M
    S.bayM = { A = A, f = clamp(tonumber(o.bay) or 0, 0, 1), st = mainSt }
  end
  if B and B.sideR then
    local A = abs((B.sideR.z1 or 0) - (B.sideR.z0 or 0)) / RC.M * (B.sideR.w or 0) / RC.M
    S.bayS = { A = A, f = clamp(tonumber(o.bayS) or 0, 0, 1), st = sideSt, arm = d.sideArm ~= nil }
  end
  -- 起落架（直升机的固定起落架算在机身里）
  if d and d.kind ~= "heli" then
    S.gearK = clamp(tonumber(o.gear) or 0, 0, 1) * (((cls == "bomber") or (cls == "wing")) and 4 or 1.5)
  end
  -- 损伤
  if type(o.wtaP) == "string" then
    local s = 0
    for ch in string.gmatch(o.wtaP, "%d") do s += 1 - tonumber(ch) / 9 end
    S.dmg = s * RC.DMG
  end
  return S
end

---------------------------------------------------------------- 算
-- σ（m²）：x / y / z =「目标 → 雷达」的单位向量在目标机体坐标里（x 右、y 上、z 前）；band 雷达波段（"X" 默认）
function RC.at(S, x, y, z, band)
  if not S then return RC.SIGMA0 end
  local P = S.P
  local h = sqrt(x * x + z * z)
  local a = deg(atan2(abs(x), z))   -- 0 迎头 ～ 180 尾后
  local e = deg(atan2(y, h))        -- 俯仰：+ 雷达在上面
  local ay = abs(y)
  -- 机身：水平关键角 + 俯仰一般增大
  local lin = db(lerp7(P.az, a) + (P.gel or 0) * ay)
  -- 正上 / 正下方：机翼、机身大平面的镜面
  local ae = abs(e)
  if ae > 30 then
    local w = gauss(90 - ae, RC.PW)
    lin = lin * (1 - w) + db((e > 0) and P.top or P.bot) * w
  end
  -- 正侧面的镜面闪（平视）
  if P.flash and abs(a - 90) < 4 * (P.fw or 4) then
    lin += db(P.az[4] + P.flash) * gauss(a - 90, P.fw or 4) * gauss(e, 8)
  end
  -- 斜垂尾的侧闪（侧面偏上；对面那块从下面看到的弱 6 dB）
  local cant = S.cant
  if cant and P.cantDb and abs(a - 90) < 16 then
    lin += db(P.cantDb) * gauss(a - 90, 4) * (gauss(e - cant, 4) + 0.25 * gauss(e + cant, 4))
  end
  -- 平面对齐的尖峰：前缘（机头左右 le°）、后缘（尾后左右 te°）
  if S.le and P.spike then
    for _, s in ipairs(S.le) do lin += db(P.spike) * gauss(a - s, P.sw or 2.5) * gauss(e, 10) end
  end
  if S.te and P.tspike then
    for _, s in ipairs(S.te) do lin += db(P.tspike) * gauss(a - (180 - s), P.sw or 2.5) * gauss(e, 10) end
  end
  -- 细纹
  local r = P.rip or RC.RIP
  if r > 0 then lin = lin * db(r * ripple(S.ph, atan2(x, z), asin(clamp(y, -1, 1)))) end
  local bk = (band and P.band and P.band[band]) or 1
  local sig = S.front * lin * bk
  -- 外挂、挂架
  for _, s in ipairs(S.ext) do sig += storeAt(s, z, y) * s.k end
  -- 主弹舱：舱口朝下；开着门舱里的弹露出一半
  local bm = S.bayM
  if bm and bm.f > 0.02 then
    sig += cavAt(bm.A, -y) * bm.f
    for _, s in ipairs(bm.st) do sig += storeAt(s, z, y) * s.k * 0.5 * bm.f end
  end
  -- 侧弹舱：两侧舱口朝外下 45°；伸 / 转出去的弹按外挂（歼-20 闭门：门只在转出的中间那段开着）
  local bs = S.bayS
  if bs and bs.f > 0.02 then
    local open = bs.arm and (1 - abs(2 * bs.f - 1)) or bs.f
    if open > 0.01 then
      local c = 0.7071 * (abs(x) - y)   -- 离雷达近的那一侧的舱口
      sig += (cavAt(bs.A, c) + cavAt(bs.A, -0.7071 * (abs(x) + y))) * open
    end
    for _, s in ipairs(bs.st) do sig += storeAt(s, z, y) * s.k * bs.f end
  end
  -- 起落架、损伤
  if S.gearK > 0 then sig += S.gearK * (1 + 3 * max(0, -y)) end
  if S.dmg > 0 then sig += S.dmg * (1 + ay) end
  return sig
end
-- 方位 az°（0 迎头、90 右侧、180 尾后；负的左侧）、俯仰 el°（+ 雷达在上面）
function RC.atAE(S, az, el, band)
  local ar, er = rad(az), rad(el or 0)
  local ce = math.cos(er)
  return RC.at(S, sin(ar) * ce, sin(er), math.cos(ar) * ce, band)
end
-- 雷达方程：能发现的距离倍数（对 5 m²）
function RC.rangeK(sigma) return (max(sigma or RC.SIGMA0, 1e-6) / RC.SIGMA0) ^ 0.25 end
-- 界面上怎么写（m²）：小于 1 的两位有效数字（0.00035、0.15），100 以内一位小数，再大取整
function RC.fmt(s) return (s < 1) and string.format("%.2g", s) or ((s < 100) and string.format("%.1f", s) or string.format("%d", math.floor(s + 0.5))) end
-- 一段方位的平均（尖峰、细纹不要一个点说了算）
local function avg(S, a0, a1, el, n, band)
  local s = 0
  for i = 0, n - 1 do s += RC.atAE(S, a0 + (a1 - a0) * i / math.max(n - 1, 1), el, band) end
  return s / n
end
-- 资料卡 / 挂载窗口：平视的迎头（±5°）、侧面（两侧 80～100°）、尾后（175～185°）、正下方、水平一圈的平均（m²）
function RC.summary(S, band)
  return {
    front = avg(S, -5, 5, 0, 11, band),
    side = (avg(S, 80, 100, 0, 21, band) + avg(S, -100, -80, 0, 21, band)) / 2,
    rear = avg(S, 175, 185, 0, 11, band),
    below = RC.atAE(S, 0, -90, band),
    mean = avg(S, -180, 177, 0, 120, band),
  }
end
-- 水平一圈 n 个方位（从机头顺时针：右侧在 90°）的 σ，俯仰 el°
function RC.polar(S, n, el, band)
  local out = {}
  for i = 0, n - 1 do out[i + 1] = RC.atAE(S, i * 360 / n, el or 0, band) end
  return out
end

---------------------------------------------------------------- Roblox 端：实体（属性）→ 状态
-- 「目标 → 雷达」在目标机体坐标里：cf 目标的 CFrame，p 雷达的位置
function RC.dirIn(cf, p)
  local v = p - cf.Position
  local m = v.Magnitude
  if m < 1e-3 then return 0, 0, 1 end
  v = v / m
  return v:Dot(cf.RightVector), v:Dot(cf.UpVector), v:Dot(cf.LookVector)
end
function RC.parseLoad(s)
  if type(s) ~= "string" then return nil end
  local out, i = {}, 0
  for w in string.gmatch(s .. ",", "([^,]*),") do
    i += 1
    out[i] = (w ~= "") and w or false
  end
  return out
end
function RC.parseStores(s)   -- 服务器的 Stores：每个挂点一个字符，'0' 起
  if type(s) ~= "string" then return nil end
  local out = {}
  for i = 1, #s do out[i] = string.byte(s, i) - 48 end
  return out
end
local cache = setmetatable({}, { __mode = "k" })
-- 飞机实体的模型（属性 Model / TreeKey / Load / Stores / Bay / BayS / Gear / WtaP）→ 状态；属性没变用缓存。AD：AirDefs
function RC.ofModel(em, AD)
  if not em or not AD then return nil end
  local id = em:GetAttribute("Model")
  if type(id) ~= "string" then return nil end
  local tk, ld, sto = em:GetAttribute("TreeKey"), em:GetAttribute("Load"), em:GetAttribute("Stores")
  local bay, bays, gear, dmg = em:GetAttribute("Bay"), em:GetAttribute("BayS"), em:GetAttribute("Gear"), em:GetAttribute("WtaP")
  local c = cache[em]
  if c and c.id == id and c.tk == tk and c.ld == ld and c.sto == sto and c.bay == bay and c.bays == bays and c.gear == gear and c.dmg == dmg then
    return c.S
  end
  local d = AD.get and AD.get(id) or nil
  if not d then return nil end
  local S = RC.build(d, { key = (type(tk) == "string") and tk or nil, load = RC.parseLoad(ld), stores = RC.parseStores(sto),
    bay = bay, bayS = bays, gear = gear, wtaP = dmg, W = AD.W })
  cache[em] = { id = id, tk = tk, ld = ld, sto = sto, bay = bay, bays = bays, gear = gear, dmg = dmg, S = S }
  return S
end
-- 这一刻从 p（雷达）看 em（cf 是它的 CFrame）的 σ（m²）
function RC.emAt(em, cf, p, band, AD)
  local S = RC.ofModel(em, AD)
  if not S then return RC.SIGMA0 end
  local x, y, z = RC.dirIn(cf, p)
  return RC.at(S, x, y, z, band)
end

return RC

--!native
--!optimize 2
-- Roblox全面大战场（客户端）——飞机、直升机的零件模型和动画：按 AirDefs 的外形参数拼
--   固定翼：机身（椭球拼的前机身、中机身、尾锥、雷达罩）、座舱盖（玻璃，全程关着）和飞行员、进气道、发动机舱、尾喷口（调节片随加力张开）
--     和加力火焰（长度跟油门、带马赫环）、机翼（梯形，三角形楔块拼）、鸭翼 / 平尾（全动）、垂尾（全动或方向舵）、副翼、襟翼、升降副翼、
--     起落架（支柱、机轮、舱门，收放有动画）、尾钩、弹舱门（两扇向下打开）、侧弹舱（挂架连弹推出舱外）、折叠机翼（舰载机停在甲板上折起）、
--     挂架和挂的弹（导弹、炸弹、火箭巢，多联挂架按枚数摆；打掉一枚少一枚）、航行灯（左红右绿、尾白、防撞灯闪）、国籍标志、螺旋桨（无人机）
--   直升机：机身、串列座舱（武装直升机）、发动机舱、尾梁、垂尾、平尾、短翼和挂架、主旋翼（桨毂、桨叶、转起来是一圈模糊的桨盘、随驾驶杆倾斜）、
--     尾桨、机头炮塔（跟着准星转）、光电转塔、毫米波雷达罩、固定起落架、运输直升机的滑门（落地打开）、舱门机枪、支奴干的后跳板和纵列双旋翼
--   AM.build(d, team, load) 返回模型；AM.pose(M, cf, c) 按机体姿态和各通道（c：俯仰 pit、滚转 rol、偏航 yaw 操纵量 −1～1，油门 thr 0～130，
--     起落架 gear 0～1，襟翼 flap，弹舱 bay / bayS，座舱盖 can，尾钩 hook，折翼 fold，旋翼转角 spin1 / spin2 / spinT，转速 rpm，炮塔 ty / gp，
--     滑门 door，跳板 ramp）算出每个零件的位置，一次 BulkMoveTo
--   AM.setStores(M, str)：Stores 属性（每个挂点剩几枚）变了，藏掉打出去的弹
--   原模型（网页版的飞机直升机原样转的 models/air/<模型键>.glb，Studio 导入后 Imports.lua 收进 ReplicatedStorage.Imported.Air.<模型键>，
--     元数据 ImportedAir）：有就只换「蒙皮」——机身、机翼、尾翼、座舱盖、进气道、尾喷口、舵面、舱门、模型自带的起落架、旋翼都换成原模型（真实尺寸）；
--     挂架和弹、航行灯、加力火焰、模型没带的起落架照旧拼，挪到原模型上（挂架挂在机翼下表面、灯在翼尖 / 蒙皮上、火焰从原模型的尾喷口喷）
local AM = {}

local V = Vector3.new
local CF = CFrame.new
local RGB = Color3.fromRGB
local MAT = Enum.Material
local CYL, BALL = Enum.PartType.Cylinder, Enum.PartType.Ball
local ALONG_Z = CFrame.Angles(0, math.pi / 2, 0)    -- 圆柱的轴（X）转到 Z
local UPRIGHT = CFrame.Angles(0, 0, math.pi / 2)    -- 圆柱的轴转到 Y
local rad = math.rad

local SKIN = {
  atk = { jet = RGB(150, 157, 163), stealth = RGB(118, 124, 130), heli = RGB(104, 112, 100), drone = RGB(178, 182, 184) },
  def = { jet = RGB(128, 136, 142), stealth = RGB(96, 100, 106), heli = RGB(70, 76, 60), drone = RGB(150, 154, 158) },
}
local SKIN_ID = { h6k = RGB(196, 198, 196), b2 = RGB(66, 68, 72), a10c = RGB(112, 118, 120), j15t = RGB(164, 170, 172), ch47 = RGB(78, 84, 66), uh60 = RGB(58, 64, 52),
  z20 = RGB(100, 110, 104) }
local GLASS, GOLD, DARK, TIRE, STEEL, RADOME = RGB(36, 52, 62), RGB(150, 122, 62), RGB(36, 38, 40), RGB(26, 26, 28), RGB(84, 86, 88), RGB(200, 202, 196)

local RS = game:GetService("ReplicatedStorage")
local Tint = require(script.Parent:WaitForChild("Tint"))   -- 导入的贴图没出来时的底色（原贴图的平均色）
local TURN = require(RS:WaitForChild("ImportTurn")).TURN   -- 导入的每块网格被 Roblox 转了半圈：摆的时候转回来
local IA = nil   -- 原模型的元数据（tools/models/air2glb.py 生成）
do
  local ok, r = pcall(function() return require(RS:WaitForChild("ImportedAir", 3)) end)
  if ok and type(r) == "table" then IA = r end
end
-- 原模型自带的「转起来的桨盘」（半透明的一整块圆盘 / 方片，材质不透明度只有 0.08 / 0.25）：导进 Roblox 后不透明度丢了，
--   停着也是一整块实心圆盘（用户：挂载界面里螺旋桨位置对不上、而且是转起来的样子）——当成桨盘：停着不显示，转快了才淡淡地出现，桨叶同时变虚
local BLUR = {}   -- 模型键（不带版本号）→ { 块名 = true }；原来只有直-10 有（11-27 直-10 删了），以后带桨盘的模型照样往这里加
-- 原模型上切出来的活动部件（ImportedAir 的 surf）：按动法算转角。sg 已经把正方向统一成：舵面后缘往下、方向舵 / 全动垂尾后缘往右、
--   舱门和座舱盖打开、起落架收起；s 是哪一侧（1 右、−1 左）。操纵量 pit / rol / yaw 是 −1～1（抬头、右滚、右偏为正），flap 0～1
--   减速板（c.brk，B 键）：这些机型没有单独的减速板，照真飞机用舵面减速——副翼两边一起上翘、襟副翼往下、双垂尾的方向舵 / 全动垂尾往外撇
-- 歼-20 侧弹舱（照真机：挂架把霹雳-10 连发射轨转出舱外，舱门随即关上，近距格斗时保持隐身外形）：一个操纵量 bayS 走完三段——
--   0～0.3 开门、0.25～0.75 挂架转出、0.7～1 关门；收回时倒着走一遍（开门、转回、关门）
local Motion = require(script.Parent:WaitForChild("AirMotion"))   -- 看上去的动作（12-21 接 codex 的飞机更新）：桨盘倾、桨叶锥角、淡出的档
-- 桨盘跟着操纵倾（Motion.disk：转起来了才倾；纵列双旋翼蹬舵时后面那一盘往反方向倾）。写在模块这一层：AM.build 里的局部变量快到上限了
local function tiltDisk(d, key)
  local tandem, rear = d.style == "chinook", key == "spin2"
  return function(c) return Motion.disk(c, tandem, rear) end
end
AM.Motion = Motion   -- Fly.lua、AirFx.lua 从这里拿（Fly.init 的局部变量到上限了，那边不另 require）
local function sstep(x) x = math.clamp(x, 0, 1) return x * x * (3 - 2 * x) end
local function bayDoorC(u) return sstep(u / 0.3) * (1 - sstep((u - 0.7) / 0.3)) end
local function bayArmK(u) return sstep((u - 0.25) / 0.5) end
AM.bayDoorC, AM.bayArmK = bayDoorC, bayArmK
local SURF_F = {
  ail = function(c, s) return -s * (c.rol or 0) * rad(20) - (c.brk or 0) * rad(28) end,          -- 副翼：右滚时右边后缘往上；减速时两边一起往上
  flap = function(c) return (c.flap or 0) * rad(30) end,
  flaperon = function(c, s) return (c.flap or 0) * rad(20) - s * (c.rol or 0) * rad(15) + (c.brk or 0) * rad(22) end,   -- 襟副翼：放襟翼 + 差动滚转；减速时往下
  elevon = function(c, s) return math.clamp(-(c.pit or 0) * rad(15) - s * (c.rol or 0) * rad(15), -rad(25), rad(25)) end,   -- 升降副翼：抬头时后缘往上
  -- 无尾机最外一段（歼-36）：升降副翼兼管偏航——右偏时右边后缘往上、左边往下（差动阻力）；减速时两边一起往上
  elvy = function(c, s) return math.clamp(-(c.pit or 0) * rad(12) - s * (c.rol or 0) * rad(15) - s * (c.yaw or 0) * rad(16) - (c.brk or 0) * rad(20), -rad(30), rad(30)) end,
  stab = function(c, s) return -(c.pit or 0) * rad(18) - s * (c.rol or 0) * rad(6) end,          -- 全动平尾：带一点差动帮滚转
  elev = function(c) return -(c.pit or 0) * rad(20) end,
  can = function(c) return (c.pit or 0) * rad(16) end,                                          -- 鸭翼：抬头时前缘往上（后缘往下）
  rud = function(c, s) return (c.yaw or 0) * rad(25) + (s or 0) * (c.brk or 0) * rad(28) end,   -- 方向舵；双垂尾减速时两边往外撇（单垂尾 s = 0 不动）
  fin = function(c, s) return (c.yaw or 0) * rad(18) + (s or 0) * (c.brk or 0) * rad(22) end,   -- 全动垂尾：同上
  rv = function(c, s) return -(c.pit or 0) * rad(18) + s * (c.yaw or 0) * rad(15) end,          -- V 尾：抬头两边一起往上，偏航两边反着
  bay = function(c, _, A) return (c.bay or 0) * A end,
  bayS = function(c, _, A) return (c.bayS or 0) * A end,
  bayC = function(c, _, A) return bayDoorC(c.bayS or 0) * A end,   -- 侧弹舱「闭门」：开门、挂架转出、关门（歼-20）
  -- 座舱盖全程关着（用户 12-01「然后飞机座舱盖不要打开 全部全程关闭」「所有飞机的座舱都要全程关闭」）：在模型这一层锁死——
  --   不管谁传 can 进来（自己飞的、别人的、没人开的、机库里摆的、挂载界面的预览）都不掀；弹射时照旧整块抛掉（AM.eject）
  canopy = function() return 0 end,
  gear = function(c, _, A) return (1 - (c.gear or 1)) * A end,
  -- 起落架舱门（原模型蒙皮上切出来的，歼-20 j20_v4）：放起落架的前 1/4 先开门（之后支柱才放下，kf 关键帧照同一个节奏），收起的最后 1/4 才关上
  gdh = function(c, _, A) return math.clamp((c.gear or 1) * 4, 0, 1) * A end,
  abrk = function(c, _, A) return (c.brk or 0) * A end,   -- 减速板（歼-11 背上那块大的）：按减速量掀开
  slat = function(c) return (c.flap or 0) * rad(18) + math.max(0, c.pit or 0) * rad(12) end,   -- 前缘襟翼：放襟翼、拉杆（迎角大）时前缘往下垂
  lev = function(c) return (c.flap or 0) * rad(8) + (c.pit or 0) * rad(14) end,                 -- 苏-57 翼根的 LEVCON：跟着俯仰上下（抬头时前缘往下）
}
-- 推力矢量喷口（用户给的「F-15 SE Thrust Vector Nozzle」，models/air/tvc.glb，元数据 ImportedAir.m.tvc；用户：给飞机都用上这个推力矢量推嘴的动画）：
--   圆喷口的战斗机每个尾喷口装一只——外罩贴着原模型的喷口出口往后接，15 片调节片绕喉道处的铰链开合（慢车微张、军推收拢、加力张到最大，
--   原模型的变形动画就是这一开一合），整只绕喉道中心偏转：抬头时出口往上、右偏时出口往右、右滚时右边往上左边往下；加力火焰跟着出口走
local TVC_ON = { j15t = true, j16 = true, j20 = true, j35 = true, f35 = true }
-- 用户 11-24 夜「飞机尾部发动机实现动画」：别的圆喷口加力战斗机也装上这套调节片——只开合（慢车微张、军推收拢、加力张开），
--   不跟着杆偏转（这几型真机没有推力矢量）
local NOZ_ONLY = { j11 = true, j10 = true, j8 = true, f16 = true, f15 = true, f14 = true }
local TVC_P, TVC_Y, TVC_R = rad(16), rad(10), rad(7)
local function tvcOpen(t)
  if t <= 100 then return 0.45 - 0.3 * math.clamp(t / 100, 0, 1) end
  return 0.15 + 0.85 * math.min(1, (t - 100) / 25)
end
AM.tvcOpen = tvcOpen
-- 加力尾焰（用户 11-28「飞机尾喷的效果非常烂而且不是立体的」→「这个特效太卡通了吧」→「飞机尾焰也跟战雷区别很大」）——
--   试过的：一条条没贴图的光带（硬边的纸，侧面一看是扁的）、一层层发光椭球（立体但边硬、颜色平，像动画片）、一股柔光粒子（一颗颗亮点，
--   像喷火星，不像一股火）。现在照战雷的画法：几层贴了柔边圆点贴图（VfxLib 的 GLOW）的光带叠成一股火——
--   · 每层一条朝镜头的光带，贴图整张拉在带子上：正中最亮、往两头和两边慢慢淡掉。带子的正中放在喷口出口，前半截藏在喷口里，
--     露出来的后半截就是从喷口那么粗、往后收尖淡掉的火舌（边是虚的，没有硬边）
--   · 三层：外层焰身（最长、最宽、最透）、中层（短一点、亮一点）、焰芯（短、最亮；先进的发动机是蓝的）——叠出近处亮、往外往后淡
--   · 喷口一团朝镜头的柔光（AbGlow）：从正后方看（带子缩成一条线）也是一个亮的喷口
--   · 马赫环（AbDiamond）：同样的柔边光带，短短一截两头尖的纺锤，正中最亮（照 F-16 / F-15 / F-22、F100 / J58 试车台的照片：
--     第一颗离喷口约 0.6 D、间距 1.1～1.3 D、往后略密、变小变淡，D = 喷口直径）；夜里亮、白天淡；高空一颗颗拉开、变大（欠膨胀）
--   · 三种样子（PLUME_STYLE，按机型 AB_STYLE；用户 11-28「他先进的飞机尾喷不是这样的 没有那么明显的马赫环 都是淡淡的」
--     「然后部分飞机又是中心蓝色的火焰」「然后有的飞机那个马赫环是非常浓烈的」）：
--     blue 先进的发动机（F-22、F-35、F-15、F-16、歼-20、歼-35、苏-57、隐身机）：淡淡的，焰芯蓝，马赫环几乎看不出（夜里才看得出）；
--     strong 老式涡喷 / 早期涡扇（歼-6、歼-8、米格-29、F-14）：橙黄、又浓又长，马赫环一颗颗非常亮；classic 其余：橙黄、马赫环淡淡几颗
--   · 长短跟着加力（满加力外层露出来约四个喷口直径，夜里长一点）；军推以下不画（只有喷口里的热芯）；参数按档（加力 / 昼夜 / 高度 / 远近）
--     变了才改；近处每帧长短抖一点（只挪尾巴那头的挂点）；离镜头 700 格外只留外面两层
--   · 「发动机中心还有小小的热浪」：喷口正中往后一小股热气（HeatShimmer，见下面建零件那段）
--   第七十三包（用户 12-09「喷口尾焰不够真实」）：
--   · 湍流火（AbTurb）：顺着焰身往后冲的细丝火粒子（Roblox 自带的火焰贴图，随机转、白黄 → 橙红、一闪就散）——火舌里面在翻滚、边缘参差，
--     不再是一根边缘整齐的光棒
--   · 点着那一下：加力点火的瞬间喷口一团白光、火舌鼓一下（0.45 秒退回去）；火舌长短跟发动机真实的状态（Fly.lua 的 st.thrE：转速惯性、
--     加力点火延时、加力级慢慢推上去），推杆以后零点几秒才点着、从短到长
--   · 火光（AbLight）：喷口后面一盏橙色点光，夜里把机尾、平尾、挂的弹映成橙色，跟着火舌一跳一跳
--   · 昼夜：白天加力火半透明、淡（太阳底下是橙粉色的一股），夜里亮得多
--   · 老发动机冒烟（SMOKY，烟带见建零件那段）：军推附近拖一道灰黑的烟，开加力就没了
local DC = require(RS:WaitForChild("DayClock"))
local Lighting = game:GetService("Lighting")
local diaDay, diaDayT = 1, -math.huge
local function dayNow()   -- 0 夜里 ～ 1 白天（DayNight.lua 写的钟点；一秒查一次）
  local t = os.clock()
  if t - diaDayT > 1 then
    diaDayT = t
    diaDay = DC.dayK(Lighting.ClockTime)
  end
  return diaDay
end
local GLOW_TX = "rbxasset://textures/particles/explosion01_implosion_main.dds"   -- 白色柔边圆点（同 VfxLib 的 TX.GLOW）
local FIRE_TX = "rbxasset://textures/particles/fire_main.dds"   -- Roblox 自带火焰的贴图：边缘不规则，转着叠起来是一圈跳动的火
local SMOKE_TX = "rbxasset://textures/particles/smoke_main.dds"   -- 白色柔软的一团（同 VfxLib 的 TX.SMOKE）
-- 老发动机冒烟（第七十三包，用户 12-09「喷口尾焰不够真实」）：老式涡喷 / 早期涡扇军推附近拖一道灰黑的烟（燃烧不完全的碳烟；
--   米格-29 的 RD-33、苏-25 的 R-95Sh、歼-6 / 歼-8 的涡喷、轰-6 的 D-30 出了名的冒黑烟），开加力反而没了（加力把烟烧掉）、
--   慢车很淡；先进的发动机不冒。数是浓淡的倍数
local SMOKY = { j6 = 1, j8 = 0.9, su15 = 0.9, mig29 = 1, su25 = 0.8, h6k = 0.85, f14 = 0.45, j11 = 0.3 }
AM.SMOKY = SMOKY
local NK, CK = NumberSequenceKeypoint.new, ColorSequenceKeypoint.new
-- 三种样子：outer / mid / core 三层（L 露出来的长占外层的几成、W 宽（占 D）、tr 满加力时的透明度、c0 喷口那头的颜色、c1 尾巴的颜色、
--   le 叠加发光的比例、br 亮度）、glow 喷口的柔光、dia 马赫环（A / An 第一颗白天 / 夜里的不透明度、头尾颜色、W 宽、br 亮度）、
--   len 整股火长短的倍数、blast 喷到地上吹起的尘土 / 映的光的倍数（AirFx）
local PLUME_STYLE = {
  classic = {
    outer = { L = 1, W = 1.3, tr = 0.34, c0 = RGB(255, 168, 88), c1 = RGB(236, 92, 50), le = 0.75, br = 1.4 },
    mid = { L = 0.62, W = 0.96, tr = 0.3, c0 = RGB(255, 208, 136), c1 = RGB(255, 132, 68), le = 0.8, br = 1.5 },
    core = { L = 0.3, W = 0.62, tr = 0.2, c0 = RGB(255, 240, 214), c1 = RGB(255, 188, 128), le = 0.85, br = 1.8 },
    glow = { W = 1.45, tr = 0.5, col = RGB(255, 190, 122), br = 1.4 },
    dia = { A = 0.34, An = 0.52, col0 = RGB(255, 240, 210), col1 = RGB(255, 182, 124), W = 0.44, br = 1.3 },
    turb = { tr = 0.5, c0 = RGB(255, 226, 170), c1 = RGB(255, 150, 70), c2 = RGB(214, 84, 44), br = 2.6, W = 0.8 },
    light = RGB(255, 150, 72),
    len = 1, blast = 1,
  },
  strong = {
    outer = { L = 1, W = 1.36, tr = 0.24, c0 = RGB(255, 170, 80), c1 = RGB(240, 92, 40), le = 0.75, br = 1.6 },
    mid = { L = 0.66, W = 1.0, tr = 0.2, c0 = RGB(255, 214, 132), c1 = RGB(255, 136, 60), le = 0.8, br = 1.7 },
    core = { L = 0.32, W = 0.66, tr = 0.12, c0 = RGB(255, 246, 220), c1 = RGB(255, 196, 128), le = 0.85, br = 2 },
    glow = { W = 1.5, tr = 0.4, col = RGB(255, 196, 120), br = 1.6 },
    dia = { A = 0.9, An = 0.96, col0 = RGB(255, 250, 230), col1 = RGB(255, 198, 120), W = 0.56, br = 1.8, sp = 0.85 },   -- sp：间距倍数（老式涡喷的激波格子密）
    turb = { tr = 0.38, c0 = RGB(255, 232, 176), c1 = RGB(255, 152, 64), c2 = RGB(220, 86, 38), br = 3, W = 0.86 },
    light = RGB(255, 156, 70),
    len = 1.15, blast = 1.35,
  },
  blue = {
    outer = { L = 1, W = 1.22, tr = 0.62, c0 = RGB(255, 162, 130), c1 = RGB(240, 112, 90), le = 0.7, br = 1.2 },
    mid = { L = 0.6, W = 0.9, tr = 0.6, c0 = RGB(230, 172, 220), c1 = RGB(255, 150, 120), le = 0.7, br = 1.2 },
    core = { L = 0.36, W = 0.6, tr = 0.34, c0 = RGB(92, 136, 255), c1 = RGB(150, 152, 255), le = 0.65, br = 1.4 },
    glow = { W = 1.35, tr = 0.6, col = RGB(186, 184, 255), br = 1.2 },
    dia = { A = 0.14, An = 0.28, col0 = RGB(255, 226, 240), col1 = RGB(250, 176, 168), W = 0.4, br = 1.1 },
    turb = { tr = 0.72, c0 = RGB(236, 200, 246), c1 = RGB(255, 152, 128), c2 = RGB(226, 106, 92), br = 2.2, W = 0.74 },
    light = RGB(255, 168, 150),
    len = 0.9, blast = 0.8,
  },
}
-- 哪种样子（没写的：隐身机 blue，别的 classic）
local AB_STYLE = { f22 = "blue", f35 = "blue", f15 = "blue", f16 = "blue", j20 = "blue", j35 = "blue", j36 = "blue", su57 = "blue",
  j6 = "strong", j8 = "strong", mig29 = "strong", f14 = "strong" }
local DIA_N = 6   -- 每台发动机最多几颗马赫环
-- 从后面看喷口里焰芯的颜色（战雷视频：歼-8II 接近过曝的白黄；先进的发动机偏蓝白）
local REAR_CORE = { classic = RGB(255, 238, 196), strong = RGB(255, 244, 206), blue = RGB(214, 220, 255) }
AM.PLUME_STYLE, AM.AB_STYLE, AM.DIA_N = PLUME_STYLE, AB_STYLE, DIA_N
function AM.plumeStyle(d) return AB_STYLE[d.id] or (d.stealth and "blue") or "classic" end
-- 一台发动机的尾焰按档摆：P 这台的整套（P.D 喷口直径、P.style、P.layers 三层光带、P.glow 喷口柔光、P.dia 马赫环）；on 开着加力；ab 0～1；
--   dk 0 夜里 ～ 1 白天；hk 0～1 高度；near 离镜头近
local LAYERS = { "outer", "mid", "core" }
-- 画质低（自动画质降档、设置里选「低」：G.perfK < 0.7，AirFx 把 AM.lowQ 接到 G 上）：不画马赫环、喷口柔光少发一半、不放热浪
--   （用户 11-28「然后现在开飞机太卡了」：镜头就在喷口后面，几层发光的光带、柔光整屏叠着画）
AM.lowQ = function() return false end
local function plumePose(P, on, ab, dk, hk, near, lowQ, flash)
  local D = P.D
  local S = PLUME_STYLE[P.style] or PLUME_STYLE.classic
  flash = flash or 0
  local Lv = D * (1.6 + 2.4 * ab) * (1.08 - 0.08 * dk) * S.len                     -- 外层露出来多长
  P.Lv = Lv
  -- 加力小的时候淡；白天再淡一点（第七十三包：太阳底下加力火是半透明的橙粉，夜里才是亮得发白的一大团——原来昼夜一样实）
  local fade = (0.35 + 0.65 * ab) * (0.82 + 0.18 * (1 - dk))
  local night = 1 + 0.35 * (1 - dk)                                                 -- 夜里亮度往上提
  for _, name in ipairs(LAYERS) do
    local B, Ls = P.layers[name], S[name]
    local show = on and (near or name ~= "core")
    B.on = show
    B.bm.Enabled = show
    if show then
      local vis = Lv * Ls.L
      B.vis = vis
      B.a0.Position = V(0, 0, -vis * 0.9)   -- 带子的正中（贴图最亮）在喷口出口后面一点，前半截藏在喷口里
      B.a1.Position = V(0, 0, vis * 1.1)
      local w = D * Ls.W * (0.9 + 0.1 * ab) * (1 + 0.25 * flash)                    -- 点着那一下（flash）火舌鼓一下、发白
      B.bm.Width0, B.bm.Width1 = w, w
      B.bm.Transparency = NumberSequence.new(1 - math.min(1, (1 - Ls.tr) * fade * (1 + 0.5 * flash)))
      local c0 = (flash > 0) and Ls.c0:Lerp(Color3.new(1, 0.97, 0.9), 0.6 * flash) or Ls.c0
      B.bm.Color = ColorSequence.new({ CK(0, c0), CK(0.5, c0), CK(1, Ls.c1) })
      B.bm.LightEmission = Ls.le
      B.bm.Brightness = Ls.br * night * (1 + 0.6 * flash)
    end
  end
  -- 湍流火（第七十三包，用户 12-09「喷口尾焰不够真实」）：几层光带是平滑的渐变，看着像一根发光的棒子——真的加力火是燃气一团团翻滚、
  --   一跳一跳往后冲。顺着焰身往后喷一股带火焰贴图（Roblox 自带的细丝火）的粒子：每颗随机转、刚出来白黄、往后橙红、一闪就散，
  --   冲到焰身的八成五那么远——近处看得见火舌里面在翻滚，侧面看火舌的边是参差的、一跳一跳的（不再是一根边缘整齐的光棒）
  local tb = P.turb
  if tb then
    local show = on and near and not lowQ
    tb.Enabled = show
    if show then
      local Ts = S.turb
      local life = 0.085 + 0.035 * ab
      local reach = Lv * 0.85
      tb.Lifetime = NumberRange.new(life * 0.7, life * 1.25)
      tb.Speed = NumberRange.new(reach / life * 0.7, reach / life * 1.1)
      tb.SpreadAngle = Vector2.new(4 + 3 * (1 - ab), 4 + 3 * (1 - ab))
      local w = D * Ts.W * (1 + 0.3 * flash)
      tb.Size = NumberSequence.new({ NK(0, w * 0.6), NK(0.35, w), NK(1, w * 0.55) })
      local t0 = 1 - math.min(1, (1 - Ts.tr) * fade * (1 + 0.6 * flash))
      tb.Transparency = NumberSequence.new({ NK(0, t0 + (1 - t0) * 0.45), NK(0.12, t0), NK(0.55, t0 + (1 - t0) * 0.35), NK(1, 1) })
      tb.Color = ColorSequence.new({ CK(0, Ts.c0:Lerp(Color3.new(1, 1, 1), 0.5 * flash)), CK(0.45, Ts.c1), CK(1, Ts.c2) })
      tb.Brightness = Ts.br * night
      tb.Rate = math.floor((70 + 70 * ab) * (1 + flash) + 0.5)
    end
  end
  -- 火光（第七十三包）：喷口后面一盏橙色点光——夜里把机尾、平尾、腹鳍、挂的弹映成橙色，低空时地上一片橙（白天几乎看不出）
  local lt = P.light
  if lt then
    local lon = on and near and not lowQ
    lt.Enabled = lon
    if lon then
      P.lightAt.Position = V(0, 0, D * 1.1 + Lv * 0.12)
      lt.Range = math.clamp(D * (4 + 5 * ab) * (1 + 0.5 * (1 - dk)), 6, 48)
      P.lightB = (0.5 + 2.3 * ab) * (0.2 + 0.8 * (1 - dk)) * (1 + 1.5 * flash)
      lt.Brightness = P.lightB
      lt.Color = S.light or RGB(255, 150, 72)
    end
  end
  P.on, P.fade, P.lowQ, P.night, P.flash = on, fade, lowQ, night, flash
  -- 从后面看的焰盘：位置、大小、颜色按档（透明度每帧按镜头的角度，见 rearApply）
  --   ① 焰芯：喷口出口、0.78 个喷口直径、白黄（先进的发动机蓝白），几乎不透明 ② 火圈：1.45 D、橙（这一型中层火焰的尾色）、带火焰贴图
  --   ③ 余光：外层焰身 0.4 处、1.05 D、外层的尾色、淡
  if P.rear then
    local core = REAR_CORE[P.style] or REAR_CORE.classic
    -- w：镜头和喷流轴线夹角的余弦从 w[1]（全隐）到 w[2]（全显）——喷口出口的焰芯、火圈只要喷口朝着镜头就看得见（偏 70° 以内渐显、
    --   45° 以内全显：追尾镜头从喷口看过去偏二十八度左右）；往后那团余光离喷口远，斜着看会单独成一团，只在接近正后方时出来
    --   v4：焰盘靠喷口里的发光圆片（热芯：边是清楚的），这里只在上面加一层柔光（小、淡，焰芯正中「过曝」）；火圈收到 1.18 D（只比喷口
    --   大一圈：火舌从喷口边上舔出来，两个喷口不糊成一团）、铜橙色；黄的喷口柔光从后面看几乎让掉（rearApply）
    local blue = P.style == "blue"
    --   v6：火圈挪进喷口里（热芯圆片 -0.25 格和内壁圆片 -0.6 格之间）：正中被热芯挡住、外面被喷口壁挡住，从后面看只在
    --   焰芯和喷口边之间露出一圈跳动的火（战雷视频里白黄焰盘外面那圈铜橙色、一道道火痕）；斜着看喷口里看得见的那部分在烧
    local cfg = {
      { z = D * 0.1, s = D * 0.5, c = core, t = 0.35, br = (S.core.br or 1.8) + 0.4, w = { 0.34, 0.7 } },
      { z = -0.42, s = D * 1.0, c = blue and S.mid.c1 or RGB(255, 120, 45), t = blue and 0.35 or 0.12, br = S.mid.br or 1.5, w = { 0.3, 0.75 } },
      { z = Lv * 0.4, s = D * 1.05, c = S.outer.c1, t = 0.72, br = S.outer.br or 1.4, w = { 0.883, 0.985 } },
    }
    if P.aft then
      -- 喷口里是精细的后段模型（烧红的稳定器、尾锥、筒壁自己在发光）：焰芯那团柔光收小、调淡（只留正中一点过曝），火圈不画（原来靠它垫出一圈火）
      cfg[1].s, cfg[1].t = D * 0.4, 0.66
      cfg[2].off = true
    end
    for k, R in ipairs(P.rear) do
      local C = cfg[k]
      R.on = on and not C.off
      R.t, R.w = C.t, C.w
      if R.on then
        R.at.Position = V(0, 0, C.z)
        R.pe.Size = NumberSequence.new(C.s)
        R.pe.Color = ColorSequence.new(C.c)
        R.pe.Brightness = C.br
        R.pe.Rate = lowQ and ((k == 2) and 14 or 20) or ((k == 2) and 30 or 45)
      else
        R.pe.Enabled = false
      end
    end
    P.rk = nil   -- 按档改过了：透明度重新按镜头的角度算
  end
  -- 喷口的柔光：从正后方看也亮
  local Gs, Gl = S.glow, P.glow
  Gl.Enabled = on
  if on then
    local t0 = 1 - math.min(1, (1 - Gs.tr) * fade * (1 + 0.8 * flash))
    Gl.Size = NumberSequence.new(D * Gs.W * (1 + 0.6 * flash))                         -- 点着那一下喷口一团白光（「砰」地亮一下）
    Gl.Transparency = NumberSequence.new({ NK(0, t0), NK(1, t0 + (1 - t0) * 0.3) })
    Gl.Color = ColorSequence.new((flash > 0) and Gs.col:Lerp(Color3.new(1, 1, 1), 0.7 * flash) or Gs.col)
    Gl.Brightness = Gs.br * night * (1 + flash)
    Gl.Rate = lowQ and 18 or 40
  end
  -- 马赫环（12-03 用户「马赫环再优化一下」，照 F100 / F119 / J58 试车台和夜航加力的照片）：
  --   · 一颗 = 一个激波格子里最亮的那段：外面一层有颜色的柔光晕 + 里面一条细细的白芯（原来只有一条一样粗、一样亮的光带，看着是一串白团子）
  --   · 第一颗离喷口约 0.75 D，间距 1.05～1.25 D（加力越大越开、高空欠膨胀拉得更开），往后一颗比一颗稍长、稍细、更淡、更偏橙
  --   · 越靠火舌尾巴越淡，火舌外面不画（原来排到焰尾外 1.3 倍，火灭了还飘着几颗）
  --   · 近处每帧轻轻闪、前后挪一点（激波格子本来就在抖）：见 pose 里「火舌长短抖一点」那段
  local sp = S.dia.sp or 1
  local s = D * (1.05 + 0.2 * ab) * (1 + 0.6 * hk) * sp                             -- 间距：满加力 1.25 D，高空拉长
  local tau = (3 + 1.5 * (1 - dk)) * (0.45 + 0.55 * ab) * (1 - 0.35 * hk)            -- 往后几颗淡到 1/e
  local A0 = (S.dia.A * dk + S.dia.An * (1 - dk)) * (0.35 + 0.65 * ab ^ 0.8)         -- 第一颗的不透明度
  for k1, dm in ipairs(P.dia) do
    local k = k1 - 1
    local z = D * 0.75 * sp + s * k * (1 - 0.02 * k)
    local tail = 1 - math.clamp((z / math.max(Lv, 0.1) - 0.6) / 0.5, 0, 1) ^ 1.6       -- 火舌后半截慢慢淡掉
    local a = A0 * math.exp(-k / tau) * tail
    local show = on and near and not lowQ and a >= 0.04 and z <= Lv * 1.08
    dm.z, dm.a, dm.on = z, a, show
    dm.bm.Enabled = show
    if dm.core then dm.core.bm.Enabled = show end
    if show then
      local hl = D * (0.36 + 0.05 * k) * (1 + 0.3 * hk)                              -- 半长：往后一颗比一颗长
      dm.hl = hl
      dm.a0.Position, dm.a1.Position = V(0, 0, z - hl), V(0, 0, z + hl)
      local w = D * S.dia.W * (1 - 0.06 * k) * (1 + 0.25 * hk)
      dm.w = w
      dm.bm.Width0, dm.bm.Width1 = w, w
      dm.bm.Transparency = NumberSequence.new(1 - a)
      local col = S.dia.col0:Lerp(S.dia.col1, (k / (DIA_N - 1)) ^ 0.8)
      dm.bm.Color = ColorSequence.new(col)
      dm.bm.Brightness = (S.dia.br or 1.2) + 0.8 * (1 - dk)
      local C = dm.core
      if C then
        C.a0.Position, C.a1.Position = V(0, 0, z - hl * 0.72), V(0, 0, z + hl * 0.72)
        C.bm.Width0, C.bm.Width1 = w * 0.38, w * 0.38
        C.bm.Transparency = NumberSequence.new(1 - math.min(1, a * 1.15))
        C.bm.Color = ColorSequence.new(col:Lerp(Color3.new(1, 1, 1), 0.65))
        C.bm.Brightness = (S.dia.br or 1.2) + 0.6 + 0.8 * (1 - dk)
      end
    end
  end
end
-- 测试 / 截图用：每台发动机尾焰现在的样子
-- 按镜头和喷流轴线夹角的余弦 cz（1 正后方、0 正侧面）调「从后面看的焰盘」和光带、马赫环、喷口柔光的透明度（plumePose 之后、cz 变了才调）：
--   焰盘每一团按自己的范围（R.w）渐显；光带、马赫环在接近正后方（偏 28° 以内）顺着视线缩成一条线的时候淡下去；
--   喷口柔光（黄）在后面看时让给橙色的火圈（不然叠成一团白黄、看不出火圈）
local function smooth01(a, b, x)
  local t = math.clamp((x - a) / (b - a), 0, 1)
  return t * t * (3 - 2 * t)
end
local function rearApply(P, cz)
  local S = PLUME_STYLE[P.style] or PLUME_STYLE.classic
  local fade = P.fade or 1
  local rk = smooth01(0.883, 0.985, cz)
  for _, R in ipairs(P.rear or {}) do
    local k = smooth01(R.w[1], R.w[2], cz)
    local show = R.on and k > 0.02
    if R.pe.Enabled ~= show then R.pe.Enabled = show end
    if show then R.pe.Transparency = NumberSequence.new(1 - (1 - R.t) * fade * k) end
  end
  -- 光带：镜头越靠后（追尾镜头偏三十度上下）越淡，里面两层（白黄）淡得多、外层（橙红）淡得少——顺着火焰看过去几层叠在一起，
  --   原来叠成一根白柱子；战雷后上方看是白黄的喷口、往后是橙粉色的火舌
  local kb = smooth01(0.5, 0.95, cz)
  local BK = { outer = 0.25, mid = 0.5, core = 0.7 }
  for _, name in ipairs(LAYERS) do
    local B, Ls = P.layers[name], S[name]
    if B.on then
      local fl = P.flash or 0
      B.bm.Transparency = NumberSequence.new(1 - math.min(1, (1 - Ls.tr) * fade * (1 + 0.5 * fl) * (1 - BK[name] * kb) * (1 - 0.2 * rk)))
      -- 亮度也收：橙色 × 1.6 的亮度一叠就截成淡黄白（255, 170, 80 → 255, 255, 128）；从后面看保住橙色（夜里、点着那一下照旧提亮）
      B.bm.Brightness = Ls.br * (1 - 0.4 * kb) * (P.night or 1) * (1 + 0.6 * fl)
      -- 颜色：喷口那头往尾巴的颜色靠（从后上方看火舌是橙粉的，白黄只在喷口里）
      local c0 = Ls.c0:Lerp(Ls.c1, 0.55 * kb)
      if fl > 0 then c0 = c0:Lerp(Color3.new(1, 0.97, 0.9), 0.6 * fl) end
      B.bm.Color = ColorSequence.new({ CK(0, c0), CK(0.5, c0), CK(1, Ls.c1) })
    end
  end
  -- 马赫环：顺着火焰看过去一颗颗排成一串白团（追尾镜头）：往后看越正越淡
  for _, dm in ipairs(P.dia) do
    if dm.on then
      local k3 = (1 - 0.6 * kb) * (1 - 0.3 * rk)
      dm.vk = k3   -- 每帧闪的时候按它乘
      dm.bm.Transparency = NumberSequence.new(1 - dm.a * k3)
      if dm.core then dm.core.bm.Transparency = NumberSequence.new(1 - math.min(1, dm.a * 1.15) * k3) end
    end
  end
  local Gl = P.glow
  if Gl and P.on then
    local t0 = 1 - math.min(1, (1 - S.glow.tr) * fade * (1 + 0.8 * (P.flash or 0)) * (1 - 0.8 * smooth01(0.42, 0.8, cz)))
    Gl.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, t0), NumberSequenceKeypoint.new(1, t0 + (1 - t0) * 0.3) })
  end
end
AM.rearApply = rearApply   -- 测试用

function AM.plumeInfo(M)
  local out = {}
  for _, P in ipairs(M.plumes or {}) do
    local o = { D = P.D, style = P.style, on = P.layers.outer.on == true, core = P.layers.core.on == true, Lv = P.Lv, src = P.src,
      layers = P.layers, glow = P.glow, dia = {}, rear = P.rear, rk = P.rk, ph = P.ph, spark = P.spark, flash = P.flash }
    for _, dm in ipairs(P.dia) do
      if dm.on then table.insert(o.dia, { z = dm.z, a = dm.a, w = dm.w, wp = (dm.a0.WorldPosition + dm.a1.WorldPosition) / 2, bm = dm.bm }) end
    end
    table.insert(out, o)
  end
  return out
end
-- 原模型自己的尾喷口（tools/models/sf_gear.py 拆的：外筒 + 按方位分组的调节片；用户 11-26「很多飞机的发动机不止可以缩放 还可以3纬运动」）：
--   整个喷口绕喉道（外筒前沿的圆心 S.p）偏转，S.a 是喷口朝后的轴；S.tv = "3d" 全向（苏-57 的 AL-41F1），"pl" 只在外倾 S.cant 度的斜面里偏
--   （苏-35S 的 117S：两个喷口的斜面朝外各歪 32°，一起偏管俯仰、反着偏管滚转和偏航）；最大偏角 S.A 度。抬头出口往上、右偏出口往右、右滚右边往上
local NOZ_P, NOZ_R, NOZ_Y = rad(15), rad(8), rad(10)
local function nozVec(S, O)
  local P = V(S.p[1], S.p[2], S.p[3]) + O
  local A = V(S.a[1], S.a[2], S.a[3]).Unit
  local U = (V(0, 1, 0) - A * A.Y).Unit
  local Rt = U:Cross(A).Unit
  local side = (P.X >= 0) and 1 or -1
  local E = nil
  if S.tv == "pl" then
    local ca = rad(S.cant or 32)
    E = (U * math.cos(ca) + Rt * (side * math.sin(ca))).Unit
  end
  local mx = rad(S.A or 15)
  local PC, PCi = CF(P), CF(-P)
  return function(c)
    if not S.tv then return CF() end
    local D = U * ((c.pit or 0) * NOZ_P + side * (c.rol or 0) * NOZ_R) + Rt * ((c.yaw or 0) * NOZ_Y)
    if E then D = E * D:Dot(E) end
    local m = D.Magnitude
    if m < 1e-4 then return CF() end
    if m > mx then D, m = D * (mx / m), mx end
    return PC * CFrame.fromAxisAngle(A:Cross(D / m).Unit, m) * PCi
  end
end
-- 这个型号导入了原模型没有：{ key, info 元数据, folder 导入的块, plain 去掉原机涂装（我方没有模型、拿美军机代的）, O 模型坐标 → 机体坐标的平移 }
--   先找最新版（有舵面、舱门、座舱盖、起落架支柱这些活动部件，修过朝反的面，键名 <键>_v3），没导入就按 ImportedAir 的 old 表挨个找老版
--   （_v2 会动、有的面朝反了；不带后缀的一整块蒙皮、不会动）；
--   元数据里的块要全在（导入了一半、或者文件夹里是别的版本的块，就不用这一版）
local complete = {}   -- [文件夹] = 块齐不齐（每个文件夹只查一次）
--   只记「齐了」：进服时几千块是陆续复制过来的，先看的那一下块不齐就永远当成没导入，很多飞机就一直是零件拼的（用户：很多飞机找不到建模）
--   都复制过来了（块数到了服务器记的 N）还缺几小块的照样用（原模型里有不少 0.02 格的小碎块，Studio 导入时可能丢掉特别小、退化的网格；
--   原来缺一块就整架换成零件拼的）：缺的体积不到百分之三、块数不到四分之一，输出窗口说一声缺哪几块；缺得多（导入了一半、文件夹里是别的版本的块）才不用
local warnedMiss = {}
local function usable(info, f, key)
  if not (info and f) then return false end
  if complete[f] then return true end
  local n = f:GetAttribute("N")   -- 服务器记的块数（Imports.lua）
  if n and #f:GetChildren() < n then
    if f:GetAttribute("Art") and AM.wantArt then AM.wantArt(key, AM.artPri) end   -- 地点文件里带着的真模型（VehArt.lua）：去装，好了再重搭
    return false
  end
  local miss, missV, totV, total = {}, 0, 0, 0
  for name, p in pairs(info.parts) do
    local v = (p.s and p.s[1] * p.s[2] * p.s[3]) or 1
    totV += v
    total += 1
    if not f:FindFirstChild("A_" .. key .. "__" .. name) then
      table.insert(miss, name)
      missV += v
    end
  end
  if #miss > 0 then
    if not n then return false end   -- 不知道服务器那边有几块：可能还在复制，等等再看
    if #miss > total * 0.25 or missV > totV * 0.03 then return false end
    if not warnedMiss[f] then
      warnedMiss[f] = true
      table.sort(miss)
      warn("[全面大战场] 原模型 " .. key .. " 缺 " .. #miss .. " 块（照样用）：" .. table.concat(miss, "、", 1, math.min(#miss, 8)))
    end
  end
  complete[f] = true
  return true
end
local function tvcAsset()
  local info = IA and IA.m and IA.m.tvc
  local imp = RS:FindFirstChild("Imported")
  local air = imp and imp:FindFirstChild("Air")
  local f = air and air:FindFirstChild("tvc")
  if info and info.tvc and f and usable(info, f, "tvc") then return info, f end
  return nil
end
-- 发动机后段的精细模型（models/air/aft.glb，tools/models/aft_engine.py 程序生成，元数据 ImportedAir.m.aft）——用户 12-01
--   「发动机不要加那个红色的贴片了 非常出戏」「你需要把他当成一个非常精细的建模去做」「小件不够细节」
--   「他这个加热里面的纹路其实是发动机出火的位置以及部件被烧红的位置造成的」：
--   · 喷口：外罩 + 外调节片 12 片 + 内调节片 12 片（收敛 / 扩张两段），都带厚度，按油门绕各自的铰链开合（内片转角和开度成正比，外片按表）
--   · 喷口里面：一节节搭接的隔热屏、火焰稳定器（一圈 V 形槽 + 径向槽）、喷油杆、尾锥、支板、末级涡轮（跟着转速转）——带贴图的金属件，
--     不烧的时候看到的就是它们（原来是一片发红的圆片 + 十几个方块）
--   · 开加力：火贴着稳定器的槽烧——槽上一层黄白的发光壳（点着那一下烧白）、槽后面两圈往后拖的火（环形出生的柔光粒子）；
--     尾锥、隔热屏各一层烧红的壳（各是各的颜色和浓淡）；喷口里一盏橙色的灯照亮调节片的内壁（近处亮、往喷口边暗）。
--     军推以下只有尾锥一点暗红，别的都是冷的金属
--   · 热浪不做（用户 12-01「算了热浪不做了你把那个去掉吧」）：试过喷口后面放一只透明度大于 1 的玻璃锥体 + 全透明的 Highlight 只留折射，
--     撤了；模型里那只锥体（Haze）也不再生成。喷口正中照旧只有原来那一小股淡淡的热气（HeatShimmer）
--   哪些机型装整套喷口（TVC_ON / NOZ_ONLY：圆喷口、原模型的喷口是死的），别的只换喷口里面那一套（按原模型喷口的内径、深度缩放，塞进原模型的喷口里）；
--   没导入 aft.glb 的照旧（tvc.glb 的喷口 + 零件拼的涡轮）
local function aftAsset()
  local info = IA and IA.m and IA.m.aft
  local imp = RS:FindFirstChild("Imported")
  local air = imp and imp:FindFirstChild("Air")
  local f = air and air:FindFirstChild("aft")
  if info and info.aft and f and usable(info, f, "aft") then return info, f end
  return nil
end
-- 原模型里「起落架」那几块其实是机腹 / 翼下的蒙皮（转换脚本按最低的三角形挑的；这两架是按收起起落架的样子做的，机轮收在舱里、整架趴在地上）：
--   那几块当蒙皮一直画，整架抬高 lift 格（放下起落架时机身离地的高度，真机全高减模型高），用零件拼的起落架（用户：部分飞机没有起落架）
local NOGEAR = { a10 = 2.5, a10_v2 = 2.5, a10_v3 = 2.5, b2 = 4.8, b2_v2 = 4.8, b2_v3 = 4.8 }
AM.NOGEAR = NOGEAR
-- 原模型缺的零件，补成方块（元数据坐标：c 中心、s 大小，col 颜色）；见 AM.build 里用它的地方
local IMPFIX = {
  ah1s = { { c = { 3.185, 3.9, -5.625 }, s = { 2.75, 0.15, 0.5 }, col = { 139, 144, 121 } } },   -- 右边（+X）的短翼：照左边那根镜像（机身中线 x = +0.5）
}
-- 通用直升机（挂架是零件拼的）配原模型（用户 11-29「直升机挂载位置有问题」）：原模型的旋翼轴比 AirDefs 的 rotor.hub 靠前 5～9 格，
--   照 AirDefs 摆的挂架和弹就落在机身后半段、离机身还有一两格（UH-1N 整个悬空；UH-60 原模型自带 ESSS 外挂架和副油箱，又在下面多拼了一套）。
--   dz：前后挪多少（原模型旋翼轴 z − AirDefs hub z）；side：挂架贴着的机身侧面 |x|（tools/models/heli_pylons.py 在 GLB 上横着打射线量的，挂架那个高度）；
--   own：原模型自带外挂架（UH-60 的 ESSS），不另拼挂架。弹的位置在 ImportedAir 的 pyl 表（照这里算好的）
local UTILFIX = {
  uh60 = { own = true },
  uh1n = { side = 3.35, dz = -5.69 },
  mi8 = { side = 3.39, dz = -8.6 },
  z8 = { side = 4.6, dz = -4.85 },
  z9w = { side = 2.86, dz = -5.5 },   -- 直-9W：机舱下沿的武器横梁（原模型是民用海豚，没有）；直-9WA 借同一个模型
}
-- 原模型没有飞行员眼位（ImportedAir 的 pit 是 tools/models/air_anim.py 的 PIT 表生成的，这几个没量）：照原模型量的（用户 11-24：飞机座舱眼位修好）。
--   没有 pit 时座舱退回猜的眼位 V(0, H*0.35, -L*0.3)，UH-60 那个点在机舱顶上、旋翼旁边，AH-64 比座舱盖还高，轰-6K 在机身中段——
--   内饰拼在那里，屏幕被机身盖住（B 11-22 把挡屏幕的零件收起来了，但人其实坐在机舱外面）。
--   模型坐标（加 O 之前，同 ImportedAir 的 c），一个座位一个：并列座 1 左 2 右，串列座 1 前 2 后（Interior 的 spec.seat 挑）；
--   量法：沿座位那条线往下、往上打射线量座舱盖 / 舱顶和地板，眼睛在舱顶下 0.3～0.4 米；tools/mock/interior_view.cjs（GLBOP=1 GLBOFF=−眼位）看内饰装不装得下
local PIT_FIX = {
  a10_v3 = { { 0, 6.7, -14.5 } },                                -- 座舱盖（Body_3）顶 7.7、前风挡在 z −17.5
  ah64_v2 = { { 0, 6.10, -16.26 }, { 0, 7.36, -11.5 } },          -- 前座炮手、后座飞行员（后座高 0.45 米、靠后 1.7 米：同 InteriorDefs 串列座）
  uh60 = { { -1.4, 6.0, -16.0 }, { 1.4, 6.0, -16.0 } },           -- 驾驶舱顶棚 7.0、风挡上沿 z −17.5（直-20 借这个模型，坐左座）
  ch47 = { { -1.68, 7.4, -16.0 }, { 1.68, 7.4, -16.0 } },         -- 风挡 z −18～−17、地板 4.2
  h6k_v3 = { { -1.54, 10.6, -38.2 }, { 1.54, 10.6, -38.2 } },     -- 领航员的玻璃机头后面那一级台阶上；地板 7.8
  b2_v3 = { { -1.74, 6.9, -19.0 }, { 1.74, 6.9, -19.0 } },        -- 模型座舱里有一层 7.2～7.5 的板：眼睛放在它下面（不然从上面看它盖住仪表板）
}
AM.PIT_FIX = PIT_FIX

function AM.importedFor(d, pri)
  AM.artPri = pri
  local imp = RS:FindFirstChild("Imported")
  local air = imp and imp:FindFirstChild("Air")
  if not (IA and air) then return nil end
  local list = {}
  -- 自己的原模型（alias / old）找不到就用同族那一型的（AirDefs 的 like：AH-64DJ 借 AH-64E、CH-47J 借 CH-47）
  for _, id in ipairs({ d.id, d.like }) do
    if IA.alias and IA.alias[id] then table.insert(list, { IA.alias[id], id }) end
    local old = IA.old and IA.old[id]
    if type(old) == "string" then table.insert(list, { old, id })
    elseif type(old) == "table" then for _, k in ipairs(old) do table.insert(list, { k, id }) end end
  end
  local skins = imp:FindFirstChild("Skins")   -- 换涂装的那几套贴图（攻击-11、攻击-2、直-20）
  for _, it in ipairs(list) do
    local k = it[1]
    local plain = string.sub(k, -1) == "~"
    local key = plain and string.sub(k, 1, -2) or k
    local info = IA.m and IA.m[key]
    if info and not info.pit and PIT_FIX[key] then info.pit = PIT_FIX[key] end   -- 没量眼位的补上（座舱内饰、外模型里的飞行员都按它摆）
    -- 换涂装借外形的（攻击-11、攻击-2、直-20）：地点文件里带着它自己的一份（外形 + 自己的贴图）就用自己的
    local own = plain and air:FindFirstChild(it[2])
    if own and own:GetAttribute("Art") then
      if usable(IA.m[it[2]] or info, own, it[2]) then return { key = key, pre = "A_" .. it[2] .. "__", info = IA.m[it[2]], folder = own, plain = false, O = V(0, -d.gearH, 0), noGear = false } end
      return nil
    end
    local f = air:FindFirstChild(key)
    if f and f:GetAttribute("Art") and info and not usable(info, f, key) then return nil end   -- 在装了：不退回老版
    if usable(info, f, key) then
      local lift = NOGEAR[key]
      local wear = plain and skins and skins:FindFirstChild(it[2]) or nil   -- 有自己那套贴图就换贴图，不刷成一个颜色
      return { key = key, info = info, folder = f, plain = plain and not wear, wear = wear, O = V(0, -d.gearH + (lift or 0), 0), noGear = lift ~= nil }   -- 模型坐标的高度 0 是停在地上时的地面
    end
  end
  return nil
end
-- 原模型机身中线上 / 下表面在 z 处的高（模型坐标；元数据从 z0 起每格一个）
local function profAt(I, arr, z)
  local P = I.prof
  local a = P and P[arr]
  if not a or #a == 0 then return nil end
  return a[math.clamp(math.floor(z - P.z0) + 1, 1, #a)]
end
-- 夜航灯挪到原模型上：翼尖灯在翼尖（航行灯前段、频闪后段），垂尾灯在垂尾顶，防撞灯、着陆灯贴着机背 / 机腹
local function impLights(L0, imp, d)
  local I, oy = imp.info, imp.O.Y
  local L = table.clone(L0)
  if I.tip and (d.kind == "jet" or d.style == "attackheli") then
    local t = I.tip
    L.tip = V(t[1] + 0.2, t[2] + oy, t[3] + 0.28 * (t[4] - t[3]))
    if L.strobe then L.strobe = V(t[1] + 0.15, t[2] + oy, t[3] + 0.82 * (t[4] - t[3])) end
  end
  if I.tails and d.kind == "jet" and not d.flyingWing and not d.tailless then
    local p = I.tails.p
    L.tails = I.tails.twin and { V(p[1], p[2] + oy + 0.2, p[3]), V(-p[1], p[2] + oy + 0.2, p[3]) } or { V(0, p[2] + oy + 0.2, p[3] + 0.2) }
  end
  local function onSkin(pt, arr, dy)
    local y = pt and profAt(I, arr, pt.Z)
    return y and V(pt.X, y + oy + dy, pt.Z) or pt
  end
  L.top = onSkin(L.top, "top", 0.25)
  L.bottom = onSkin(L.bottom, "bot", -0.25)
  L.land = onSkin(L.land, "bot", -0.1)
  return L
end
-- 桨毂坐标系：Y 轴转到旋翼轴 a 上
local function axisY(a)
  local up = V(0, 1, 0)
  local dot = math.clamp(up:Dot(a), -1, 1)
  if dot > 0.9999 then return CFrame.new() end
  if dot < -0.9999 then return CFrame.Angles(math.pi, 0, 0) end
  return CFrame.fromAxisAngle(up:Cross(a).Unit, math.acos(dot))
end

-- 蒙皮的质感照微电影（用户 12-27「以及你做的载具和飞机的质感」）：Metal 是一面镜子，机身成了亮铁皮、颜色跟着天空变；
--   换成 Rubber——粗糙度 0.58、带一成八的金属光：军机那种半哑光的低可视漆。起落架镀铬的活塞杆照旧是亮金属
local SKINM = MAT.Rubber
local function skinMat(mat, c)
  if mat == MAT.Metal and c.R + c.G + c.B < 2.5 then return SKINM end   -- 只有镀铬的活塞杆留着金属
  return mat
end

local function newPart(m, size, color, mat, shape, tr, cls)
  local p = Instance.new(cls or "Part")
  if shape then p.Shape = shape end
  p.Size = V(math.max(size.X, 0.05), math.max(size.Y, 0.05), math.max(size.Z, 0.05))
  p.Color = color
  p.Material = skinMat(mat, color) or MAT.SmoothPlastic
  p.Transparency = tr or 0
  p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
  p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
  p.Parent = m
  return p
end

function AM.build(d, team, load)
  local wingOf = nil   -- [零件] = "L" / "R"：原模型外翼上的块
  local m = Instance.new("Model")
  m.Name = d.id
  local items = {}
  local M = { model = m, items = items, def = d, stores = {}, stPos = {}, pylons = {}, bayItems = {}, blades = {}, discs = {}, flames = {}, strobes = {}, lamps = {}, tvc = {}, team = team }
  local imp = AM.importedFor(d)
  M.imp = imp
  -- 正在拼哪一类零件（有原模型时只留下这几类，其余的是蒙皮、换成原模型）：gear 起落架、rotor 旋翼 / 螺旋桨、lamp 灯、store 挂架和弹、pilot 飞行员
  local TAG = nil
  local skin = SKIN_ID[d.id] or ((SKIN[team] or SKIN.atk)[(d.kind == "heli") and "heli" or (d.drone and "drone") or (d.stealth and "stealth") or "jet"])
  local skinD = skin:Lerp(Color3.new(0, 0, 0), 0.18)
  local skinL = skin:Lerp(Color3.new(1, 1, 1), 0.12)
  local glass = (d.id == "f22" or d.id == "f35") and GOLD or GLASS

  -- 加一个零件：kind b 跟机体、h 绕铰链转（f(c) 给角度）、m 平移（f(c) 给 CFrame）、r 旋翼 / 尾桨 / 螺旋桨、t 炮塔、ab 加力火焰
  local function add(p, cf, kind, extra)
    local it = extra or {}
    it.p, it.cf0, it.kind = p, cf, kind or "b"
    it.tag = TAG
    it.tr0 = p.Transparency
    if it.kind == "h" then
      it.H = CF(it.hp)
      it.off = CF(-it.hp) * cf
    end
    table.insert(items, it)
    return it
  end
  local function box(size, cf, color, mat, kind, extra, tr) return add(newPart(m, size, color or skin, mat or MAT.Metal, nil, tr), cf, kind, extra) end
  local function ball(size, cf, color, mat, kind, extra, tr)   -- 椭球（SpecialMesh 球形，按零件大小拉伸）
    local p = newPart(m, size, color or skin, mat or MAT.Metal, nil, tr)
    local sm = Instance.new("SpecialMesh")
    sm.MeshType = Enum.MeshType.Sphere
    sm.Parent = p
    return add(p, cf, kind, extra)
  end
  local function cylZ(len, dia, cf, color, mat, kind, extra, tr) return add(newPart(m, V(len, dia, dia), color or skin, mat or MAT.Metal, CYL, tr), cf * ALONG_Z, kind, extra) end
  local function cylY(len, dia, cf, color, mat, kind, extra, tr) return add(newPart(m, V(len, dia, dia), color or skin, mat or MAT.Metal, CYL, tr), cf * UPRIGHT, kind, extra) end
  local function cylX(len, dia, cf, color, mat, kind, extra, tr) return add(newPart(m, V(len, dia, dia), color or skin, mat or MAT.Metal, CYL, tr), cf, kind, extra) end
  local function neon(size, cf, color, kind, extra, shape)
    local p = newPart(m, size, color, MAT.Neon, shape or BALL)
    p.CastShadow = false
    return add(p, cf, kind, extra)
  end

  -- 三角形（两块楔块，在 a、b、c 三点决定的平面里，厚 th）；返回零件列表（同一组动画参数）
  local function tri(a, b, c, th, color, mat, kind, extra)
    local ab, ac, bc = b - a, c - a, c - b
    local abd, acd, bcd = ab:Dot(ab), ac:Dot(ac), bc:Dot(bc)
    if abd > acd and abd > bcd then c, a = a, c
    elseif acd > bcd and acd > abd then a, b = b, a end
    ab, ac, bc = b - a, c - a, c - b
    local right = ac:Cross(ab)
    if right.Magnitude < 1e-6 or bc.Magnitude < 1e-6 then return end
    right = right.Unit
    local up = bc:Cross(right).Unit
    local back = bc.Unit
    local height = math.abs(ab:Dot(up))
    local l0, l1 = math.abs(ab:Dot(back)), math.abs(ac:Dot(back))
    if height < 0.05 then return end
    if l0 > 0.05 then
      local w0 = newPart(m, V(th, height, l0), color or skin, mat or MAT.Metal, nil, nil, "WedgePart")
      add(w0, CFrame.fromMatrix((a + b) / 2, right, up, back), kind, extra and table.clone(extra))
    end
    if l1 > 0.05 then
      local w1 = newPart(m, V(th, height, l1), color or skin, mat or MAT.Metal, nil, nil, "WedgePart")
      add(w1, CFrame.fromMatrix((a + c) / 2, -right, up, -back), kind, extra and table.clone(extra))
    end
  end
  local function quad(a, b, c, e, th, color, mat, kind, extra)
    tri(a, b, c, th, color, mat, kind, extra)
    tri(a, c, e, th, color, mat, kind, extra)
  end

  ---------------------------------------------------------------- 翼面（梯形，一边）

  -- 梯形 T 在 s 侧（1 右、−1 左）：返回取点函数 P(u 展向 0 根～1 尖, v 弦向 0 前缘～1 后缘)
  local function trapPt(T, s)
    local dih = math.tan(rad(T.dihedral or 0))
    return function(u, v)
      local x = T.xr + (T.xt - T.xr) * u
      local z0 = T.zr0 + (T.zt0 - T.zr0) * u
      local z1 = T.zr1 + (T.zt1 - T.zr1) * u
      return V(s * x, T.y + (x - T.xr) * dih, z0 + (z1 - z0) * v)
    end
  end
  -- 舵面：后缘一条（v 从 v0 到 1，u 从 u0 到 u1）绕前边那条铰链线转；f(c, s) 给角度（正的是后缘往下）
  local function surface(T, s, u0, u1, v0, th, f, color, foldSide)
    local P = trapPt(T, s)
    local a, b = P(u0, v0), P(u1, v0)
    local axis = (b - a)
    if axis.Magnitude < 1e-3 then return end
    axis = axis.Unit * s   -- 两边都朝 +x：正角度后缘往下
    quad(a, P(u0, 1), P(u1, 1), b, th, color, MAT.Metal, "h", { hp = a, ax = axis, f = function(c) return f(c, s) end, fold = foldSide })
  end
  -- 主翼面（不动的部分）
  local function plate(T, s, u0, u1, v1, th, color, foldSide)
    local P = trapPt(T, s)
    quad(P(u0, 0), P(u0, v1), P(u1, v1), P(u1, 0), th, color, MAT.Metal, foldSide and "f" or "b", foldSide and { fold = foldSide } or nil)
  end

  ---------------------------------------------------------------- 挂的弹

  -- 一枚弹的零件：沿 −Z，cf 是弹体中心
  -- 挂的弹：按型号的外形（WeaponModels，和飞出去的弹、挂载编辑器里的一样）
  local WM = require(game:GetService("ReplicatedStorage"):WaitForChild("WeaponModels"))
  local function storeParts(w, cf, kind, extra)
    local list = {}
    for _, e in ipairs(WM.spec(w, false)) do
      table.insert(list, add(WM.part(e, m), cf * WM.offset(e), kind, extra and table.clone(extra)))
    end
    return list
  end
  -- 一个挂点挂 n 枚的摆法（相对挂点，弹体中心）
  local function layout(n, k, S, inBay, cluster)
    local L, dd = S.L, S.d
    if n == 1 then return V(0, -dd / 2, 0) end
    if n == 6 and cluster and not inBay then
      -- 六联装发射架（卡-52 短翼下的旋风 / 攻击：三列两层并排的一束）。用户 12-01「ka52挂载bug」：原来 6 枚落到下面「弹舱 3 排 × 2 列」那种摆法，
      --   八格长的弹前后排三排——前一排伸到机头旁边、后一排拖到尾梁旁边，悬在半空
      local i = k - 1
      local col, layer = i % 3, math.floor(i / 3)
      return V((col - 1) * dd * 1.6, -dd / 2 - layer * dd * 1.5, 0)
    end
    if n == 6 and not inBay then   -- 多联挂弹架挂 6 枚炸弹（F-16 / F-15 的 Mk 82、歼-8 的 250 公斤）：前后两组、每组三枚（左、右、下），不是前后排三排
      local i = k - 1
      local grp, j = math.floor(i / 3), i % 3
      local z = (grp - 0.5) * L * 1.05
      if j == 2 then return V(0, -dd * 1.45, z) end
      return V(((j == 0) and -1 or 1) * dd * 0.62, -dd / 2 - 0.1, z)
    end
    if n == 2 then return V(((k == 1) and -1 or 1) * dd * 0.68, -dd / 2 - 0.15, 0) end
    if n == 3 then
      if k == 3 then return V(0, -dd * 1.45, 0) end
      return V(((k == 1) and -1 or 1) * dd * 0.62, -dd / 2 - 0.1, 0)
    end
    if n == 4 then
      local col, row = (k - 1) % 2, math.floor((k - 1) / 2)
      return V((col - 0.5) * dd * 1.3, -dd / 2 - row * dd * 1.15, 0)
    end
    if n == 8 then   -- 旋转发射架：一圈 8 枚
      local a = (k - 1) / 8 * math.pi * 2
      return V(math.cos(a) * dd * 1.25, -dd * 1.4 + math.sin(a) * dd * 1.25, 0)
    end
    if n == 16 then   -- 前后两圈
      local ring = math.floor((k - 1) / 8)
      local a = ((k - 1) % 8) / 8 * math.pi * 2
      return V(math.cos(a) * dd * 1.25, -dd * 1.4 + math.sin(a) * dd * 1.25, (ring - 0.5) * L * 1.05)
    end
    -- 12 枚：弹舱里 3 排 × 2 列 × 2 层
    local i = k - 1
    local col, row, layer = i % 2, math.floor(i / 2) % 3, math.floor(i / 6)
    return V((col - 0.5) * dd * 1.6, -dd / 2 - layer * dd * 1.2, (row - 1) * L * 1.1)
  end
  local function buildStores()
    local AD = require(game:GetService("ReplicatedStorage"):WaitForChild("AirDefs"))
    local t0 = TAG
    TAG = "store"
    local adjs = imp and imp.info.pyl and (imp.info.pyl[d.id] or (d.like and imp.info.pyl[d.like]))
    for i, s in ipairs(d.st or {}) do
      local wid = load and load[i]
      M.stores[i] = {}
      -- 挂点在模型里的位置（机库整备的 3D 挂点标签、镜头按它；空着的也记）：原模型挪到它的机翼下面（挂架顶，同下面 adj 的挪法）
      do
        local adj0 = adjs and adjs[i]
        M.stPos[i] = adj0 and V(adj0[3], adj0[1] + imp.O.Y, adj0[2]) or s.pos
      end
      if wid then
        local w = AD.W[wid]
        local n = AD.count(s, wid)
        local S = w.shape or { L = 5, d = 0.6 }
        -- 原模型：挂点挪到原模型的机翼（短翼）下面——展向照型号表，前后挪到弦上，挂架顶贴着翼下表面（tools/models/air2glb.py 算好的）
        local pos, wy = s.pos, (d.wing and d.wing.y or 0) - 0.3
        local adj = adjs and adjs[i]
        if adj then
          -- 挂架（连发射导轨）高：真飞机 0.3～0.5 米，弹越粗挂架越高一点；直升机的发射架直接吊在短翼下（用户：飞机导弹挂架太长了——
          --   原来照型号表的高低差挂，进气道下的挂点吊下来三四格）
          local S0 = w.shape or { d = 0.6 }
          local hp = (d.kind == "heli") and math.clamp(0.2 + S0.d * 0.25, 0.25, 0.6) or math.clamp(0.35 + S0.d * 0.55, 0.6, 1.3)
          -- 12-18：nopyl——换成的新模型（mgg8 那一批）翼下的挂架去掉了：照普通挂点另画挂架
          if s.own and not imp.info.nopyl then hp = S0.d * 0.5 + 0.08 end   -- 原模型自己的挂架 / 导轨（米格-29、苏-25、苏-35）：弹顶着挂架底挂，不另画挂架
          local ys = adj[1] + imp.O.Y
          pos = V(adj[3], ys - hp, adj[2])
          wy = ys
        end
        local side = (pos.X >= 0) and 1 or -1
        local fold = (d.fold and math.abs(pos.X) > d.fold) and side or nil
        local bayK = s.bay and ((s.bay == "main") and "bay" or "bayS") or nil
        -- 外挂：挂架（翼下的竖板）
        if not s.bay and d.kind == "jet" and not (s.own and adj and not imp.info.nopyl) then
          local h = math.max(0.4, wy - pos.Y)
          local pyl = box(V(0.35, h, math.clamp(S.L * 0.38, 2.0, 5.5)), CF(pos.X, pos.Y + h / 2, pos.Z), skinD, MAT.Metal, fold and "f" or "b", fold and { fold = fold } or nil)
          table.insert(M.pylons, pyl)
          if n > 1 and w.kind ~= "rkt" then   -- 多联挂架的横梁
            box(V(S.d * 2.2, 0.3, S.L * 0.4), CF(pos.X, pos.Y - 0.15, pos.Z), skinD, MAT.Metal, fold and "f" or "b", fold and { fold = fold } or nil)
          end
        end
        local count = (w.kind == "rkt") and 1 or n
        local arm = (s.bay and s.bay ~= "main") and d.sideArm or nil
        for k = 1, count do
          local off = layout((w.kind == "rkt") and 1 or n, k, S, s.bay ~= nil, w.kind == "agm" or w.kind == "aam")
          local cf = CF(pos + off)
          local kind, extra = "b", nil
          if arm then   -- 侧弹舱转臂（歼-20）：弹收在舱里时发射轨朝着转轴；挂架绕转轴把弹转出舱外（舱门之后关上，见 bayDoorC）
            kind = "m"
            local sd = (pos.X >= 0) and 1 or -1
            local P = V(sd * arm.p.X, arm.p.Y, pos.Z)
            local dir = V(P.X - pos.X, P.Y - pos.Y, 0).Unit
            cf = CF(pos) * CFrame.Angles(0, 0, math.atan2(-dir.X, dir.Y))   -- 弹的 +Y（挂轨那面）朝转轴
            extra = { f = function(c) return CF(P) * CFrame.Angles(0, 0, -sd * arm.A * bayArmK(c.bayS or 0)) * CF(-P) end }
          elseif s.bay and s.bay ~= "main" then   -- 侧弹舱：挂架连弹推出舱外
            kind = "m"
            local out = (pos.X >= 0) and 1 or -1
            extra = { f = function(c) local k2 = c.bayS or 0 return CF(out * 1.1 * k2, -1.5 * k2, 0) end }
          elseif fold then
            kind, extra = "f", { fold = fold }
          end
          local list = storeParts(w, cf, kind, extra)
          for _, it in ipairs(list) do
            it.st, it.k = i, k
            it.bayK = bayK
            table.insert(M.stores[i], it)
          end
        end
      end
    end
    -- 侧弹舱的挂架（歼-20）：发射轨贴着弹背、两根转臂接到转轴，跟着弹一起转出去（弹打掉了挂架还在）
    local arm = d.sideArm
    for i2, s in ipairs(arm and d.st or {}) do
      if s.bay and s.bay ~= "main" then
        local wid = load and load[i2]
        local S = (wid and AD.W[wid] and AD.W[wid].shape) or { L = 8.2, d = 0.45 }
        local pos = s.pos
        local sd = (pos.X >= 0) and 1 or -1
        local P = V(sd * arm.p.X, arm.p.Y, pos.Z)
        local R = (V(P.X, P.Y, 0) - V(pos.X, pos.Y, 0)).Magnitude
        local dir = V(P.X - pos.X, P.Y - pos.Y, 0).Unit
        local cf0 = CF(pos) * CFrame.Angles(0, 0, math.atan2(-dir.X, dir.Y))   -- 同弹：+Y 朝转轴
        local f = function(c) return CF(P) * CFrame.Angles(0, 0, -sd * arm.A * bayArmK(c.bayS or 0)) * CF(-P) end
        local r0 = S.d / 2 + 0.06
        box(V(0.12, 0.1, S.L * 0.55), cf0 * CF(0, r0, 0), DARK, MAT.Metal, "m", { f = f })   -- 发射轨
        local len = R - r0 - 0.05
        for _, dz in ipairs({ -S.L * 0.2, S.L * 0.2 }) do
          box(V(0.09, len, 0.26), cf0 * CF(0, r0 + 0.05 + len / 2, dz), STEEL, MAT.Metal, "m", { f = f })   -- 转臂
        end
      end
    end
    TAG = t0
  end

  ---------------------------------------------------------------- 旋翼、尾桨、螺旋桨

  local function rotor(R, kind, spinKey, axis)
    local t0 = TAG
    TAG = "rotor"
    -- 桨毂坐标系：主旋翼轴是 Y；尾桨轴是 X（cant 往上斜）；螺旋桨轴是 Z
    local hub
    if axis == "y" then hub = CF(R.hub)
    elseif axis == "x" then hub = CF(R.hub) * CFrame.Angles(0, 0, rad(R.cant or 0)) * CFrame.Angles(0, 0, -math.pi / 2)   -- 把桨毂的 Y 轴转到 −X（尾桨在左边）
    else hub = CF(R.hub) * CFrame.Angles(math.pi / 2, 0, 0) end
    local dir = R.dir or 1
    local f = function(c) return (c[spinKey] or 0) * dir end
    local tiltF = (axis == "y") and tiltDisk(d, spinKey) or nil
    local n = R.blades
    local chord = R.chord or ((axis == "y") and 1.4 or 0.6)
    local th = (axis == "y") and 0.28 or 0.18
    -- 桨毂
    local hubD = (axis == "y") and 2.0 or 1.0
    add(newPart(m, V(hubD * 0.9, hubD, hubD), DARK, MAT.Metal, CYL), CF() * UPRIGHT, "r", { hub = hub, f = f, tilt = tiltF })
    for k = 1, n do
      local a = (k - 1) / n * math.pi * 2
      local scissor = (R.scissor and k % 2 == 0) and rad(-35) or 0
      -- 主桨叶和桨尖的黄条共用一个径向的铰（it.arm 方位、it.leaf 叶片自己的位置）：摆的时候中间夹上锥角——
      --   停着往下垂、转起来抬成浅锥、拉总距再抬一点（AM.pose 里的 coning；12-21 接 codex 的飞机更新。原来桨叶固定上翘 2.5°）
      local azimuth = CFrame.Angles(0, a + scissor, 0)
      local function blade(part, x)
        local leaf = CF(x, 0, 0) * CFrame.Angles(rad((axis == "y") and 6 or 4), 0, 0)
        local it = add(part, azimuth * leaf, "r", { hub = hub, f = f, tilt = tiltF })
        if axis == "y" then it.arm, it.leaf = azimuth, leaf end
        table.insert(M.blades, it)
      end
      blade(newPart(m, V(R.r, th, chord), DARK, MAT.SmoothPlastic), R.r / 2 + hubD * 0.3)
      if axis == "y" then blade(newPart(m, V(1.2, th + 0.02, chord + 0.02), RGB(220, 190, 60), MAT.SmoothPlastic), R.r + hubD * 0.3 - 0.6) end   -- 桨尖的黄色警示条
    end
    -- 转起来的桨盘（模糊的一圈）
    local disc = add(newPart(m, V(0.12, R.r * 2.05, R.r * 2.05), RGB(40, 42, 44), MAT.Glass, CYL, 1), CF(0, (axis == "y") and 0.25 or 0, 0) * UPRIGHT, "r", { hub = hub, f = function() return 0 end, tilt = tiltF })
    disc.p.CastShadow = false
    table.insert(M.discs, disc)
    TAG = t0
    return hub
  end

  ---------------------------------------------------------------- 起落架

  -- 用户 11-25「飞机很多起落架都很假」：原来是方条当支柱、一个黑圆柱套一个灰圆柱当轮子。照真飞机的样子拼：
  --   支柱是圆的、浅灰白漆（真飞机起落架多是白 / 浅灰），下半截是亮的镀铬活塞杆（油气减震器）；前面一副剪刀式扭力臂；
  --   斜撑杆从支柱中段撑到舱顶；轮叉、轮轴；机轮 = 黑轮胎 + 浅灰轮毂 + 深色刹车盘 + 轮毂盖；
  --   舱顶一块深色轮舱（放下时从舱门缝里看是黑的，不是一片蒙皮）；主起落架支柱外侧带一块随支柱收放的舱门
  local GEARW, CHROME, BRAKE = RGB(206, 208, 204), RGB(214, 220, 226), RGB(52, 50, 48)
  local function cylAlongY(len, dia, cf, col, mat, kind, extra)
    local p = newPart(m, V(len, dia, dia), col, mat, CYL)
    return add(p, cf * UPRIGHT, kind, extra)
  end
  local function rod(a, b, dia, col, mat, kind, extra)   -- 两点之间一根圆杆（斜撑、扭力臂）
    local mid, d = (a + b) / 2, b - a
    local p = newPart(m, V(d.Magnitude, dia, dia), col, mat, CYL)
    local cf = CFrame.lookAt(mid, mid + d) * CFrame.Angles(0, math.pi / 2, 0)   -- 圆柱的轴（X）转到连线方向
    return add(p, cf, kind, extra)
  end
  local function wheel(cf, r, w, kind, extra)
    local t0 = TAG
    TAG = "gear"
    local it = add(newPart(m, V(w, r * 2, r * 2), TIRE, MAT.Rubber, CYL), cf, kind, extra)   -- 轮胎
    add(newPart(m, V(w * 0.72, r * 2.02, r * 2.02), RGB(36, 36, 38), MAT.Rubber, CYL), cf, kind, extra and table.clone(extra))   -- 胎面（中间一圈略凸，侧面看出胎肩）
    add(newPart(m, V(w * 1.04, r * 1.18, r * 1.18), RGB(178, 180, 178), MAT.Metal, CYL), cf, kind, extra and table.clone(extra))   -- 轮毂
    add(newPart(m, V(w * 1.1, r * 0.82, r * 0.82), BRAKE, MAT.Metal, CYL), cf, kind, extra and table.clone(extra))   -- 刹车盘（轮毂里看得见的那圈深色）
    add(newPart(m, V(w * 1.16, r * 0.38, r * 0.38), RGB(150, 152, 150), MAT.Metal, CYL), cf, kind, extra and table.clone(extra))   -- 轮毂盖、轮轴头
    TAG = t0
    return it
  end
  -- 一根可收放的起落架：铰链在 top（机体坐标），收起绕 ax 转 ang（弧度，按 1 − gear）
  local function gearLeg(top, len, r, ax, ang, twin, bogie, fixed)
    local t0 = TAG
    TAG = "gear"
    -- 前四分之一行程舱门先开，腿再放；收的时候反过来（12-21 接 codex 的飞机更新：原来腿和舱门一起动，腿从还没开的舱门里穿出来）
    local f = fixed and function() return 0 end or function(c) return (1 - sstep(((c.gear or 1) - 0.23) / 0.77)) * ang end
    local ex = { hp = top, ax = ax, f = f }
    local function e() return table.clone(ex) end
    local sd = math.clamp(r * 0.42, 0.42, 1.3)   -- 支柱粗细按机轮大小
    local bottom = top - V(0, len, 0)
    local yUp = top.Y - len * 0.58                 -- 外筒下沿（往下是镀铬活塞杆）
    -- 外筒、活塞杆、外筒下沿的密封圈
    cylAlongY(top.Y - yUp, sd, CF(top.X, (top.Y + yUp) / 2, top.Z), GEARW, MAT.SmoothPlastic, "h", e())
    local pist = sd * 0.66
    local axY = bottom.Y + r * 0.1
    local pistop = (bogie or twin) and bottom.Y or axY
    local chrome = cylAlongY(yUp - pistop, pist, CF(top.X, (yUp + pistop) / 2, top.Z), CHROME, MAT.Metal, "h", e())
    chrome.p.Reflectance = 0.25
    cylAlongY(0.16, sd * 1.12, CF(top.X, yUp, top.Z), RGB(64, 66, 68), MAT.Metal, "h", e())
    -- 剪刀式扭力臂（前面）：上臂从外筒下沿斜下、下臂从轮叉斜上，交在前方一点
    local fz = -1   -- 前面（−z 是机头）
    local kneeY = (yUp + pistop) / 2
    local knee = V(top.X, kneeY, top.Z + fz * (sd * 0.9 + 0.25))
    rod(V(top.X, yUp - 0.05, top.Z + fz * sd * 0.45), knee, 0.16, GEARW, MAT.Metal, "h", e())
    rod(knee, V(top.X, pistop + 0.1, top.Z + fz * pist * 0.5), 0.16, GEARW, MAT.Metal, "h", e())
    -- 斜撑杆：从外筒中段撑到舱顶（收起方向的反面，放下时把支柱顶住）
    local up = ax:Cross(V(0, -1, 0)) * ((ang < 0) and -1 or 1)   -- 收起时支柱往哪边倒（绕 ax 转 ang）
    if up.Magnitude > 0.1 then
      local back = -up.Unit
      rod(V(top.X, top.Y - len * 0.38, top.Z), top + back * (len * 0.42) + V(0, -0.15, 0), sd * 0.42, GEARW, MAT.SmoothPlastic, "h", e())
    end
    -- 轮叉、轮轴、机轮。中间那根（前起落架）的这几件地上滑行时跟着转向（c.steer；上面的斜撑杆不动）
    ex.steer = top.X == 0 or nil
    if bogie then
      box(V(0.5, 0.5, r * 4.6), CF(bottom), STEEL, MAT.Metal, "h", e())
      for _, dz in ipairs({ -r * 1.2, r * 1.2 }) do
        box(V(r * 1.8, 0.28, 0.32), CF(bottom + V(0, 0, dz)), STEEL, MAT.Metal, "h", e())   -- 前后两根轮轴
        for _, dx in ipairs({ -0.7, 0.7 }) do wheel(CF(bottom + V(dx * r * 1.1, 0, dz)), r, r * 0.9, "h", e()) end
      end
    elseif twin then
      box(V(r * 2.2, 0.32, 0.4), CF(bottom), STEEL, MAT.Metal, "h", e())   -- 横轴
      for _, dx in ipairs({ -0.55, 0.55 }) do wheel(CF(bottom + V(dx * r * 1.2, 0, 0)), r, r * 0.8, "h", e()) end
    else
      local w = r * 0.9
      -- 单轮：轮叉从活塞杆下端两边夹住轮轴（前起落架那种），机轮在支柱正下方
      for sx = -1, 1, 2 do
        box(V(0.14, r * 0.9, 0.36), CF(top.X + sx * (w / 2 + 0.12), axY + r * 0.45, top.Z), GEARW, MAT.Metal, "h", e())
      end
      box(V(w + 0.38, 0.2, 0.4), CF(top.X, axY + r * 0.9, top.Z), GEARW, MAT.Metal, "h", e())
      wheel(CF(V(top.X, axY, top.Z)), r, w, "h", e())
    end
    TAG = t0
    -- 轮舱：舱顶往收起方向一块深色凹槽（不跟着转）
    if not fixed and up.Magnitude > 0.1 then
      local u = up.Unit
      local c = top + u * (len * 0.5) + V(0, 0.25, 0)
      local wv = (math.abs(u.X) > 0.5) and V(len * 0.95, 0.3, sd * 3 + r) or V(sd * 3 + r, 0.3, len * 0.95)
      local well = newPart(m, wv, RGB(30, 32, 34), MAT.SmoothPlastic)
      well.CastShadow = false
      local t1 = TAG
      TAG = "gear"
      add(well, CF(c), "b")
      TAG = t1
    end
  end

  ---------------------------------------------------------------- 灯

  -- 夜战的灯（位置照真飞机）：一盏灯 = 霓虹小球 + 光晕（BillboardGui：远处看是一个亮点、近处一团光）+ 小范围的点光源（照亮旁边的蒙皮）
  --   mode：nav 航行灯常亮、beacon 红色防撞灯一秒闪一下（phase 错开）、strobe 白色频闪双闪、land 着陆灯（随起落架，射灯）
  local NAV_R, NAV_G, NAV_W, BEACON, STROBE = RGB(255, 46, 36), RGB(60, 255, 120), RGB(255, 250, 236), RGB(255, 40, 30), RGB(236, 244, 255)
  local function lamp(pos, color, mode, size, range, kind, extra, phase)
    local t0 = TAG
    TAG = "lamp"
    local it = neon(V(size, size, size), CF(pos), color, kind, extra)
    TAG = t0
    it.p.CastShadow = false
    local bb = Instance.new("BillboardGui")
    bb.Name = "Glow"
    bb.Size = UDim2.new(size * 6, 5, size * 6, 5)   -- 尺寸一半按格（近处大）一半按像素（远处也看得见一个点）
    bb.LightInfluence = 0
    bb.MaxDistance = 6000
    bb.Adornee = it.p
    bb.Parent = it.p
    local halo = Instance.new("Frame")
    halo.AnchorPoint, halo.Position, halo.Size = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5), UDim2.fromScale(1, 1)
    halo.BackgroundColor3, halo.BackgroundTransparency, halo.BorderSizePixel = color, 0.78, 0
    halo.Parent = bb
    local core = Instance.new("Frame")
    core.AnchorPoint, core.Position, core.Size = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5), UDim2.fromScale(0.34, 0.34)
    core.BackgroundColor3, core.BackgroundTransparency, core.BorderSizePixel = color:Lerp(Color3.new(1, 1, 1), 0.55), 0.02, 0
    core.Parent = bb
    for _, f in ipairs({ halo, core }) do
      local c = Instance.new("UICorner")
      c.CornerRadius = UDim.new(0.5, 0)
      c.Parent = f
    end
    local pl
    if mode == "land" then
      pl = Instance.new("SpotLight")
      pl.Face, pl.Angle, pl.Range, pl.Brightness = Enum.NormalId.Front, 38, 160, 6
      bb.Enabled = false
    else
      pl = Instance.new("PointLight")
      pl.Range = range
      pl.Brightness = (mode == "strobe") and 5 or ((mode == "beacon") and 2.5 or 1.4)
    end
    pl.Color, pl.Shadows = color, false
    pl.Parent = it.p
    it.lamp, it.bb, it.pl, it.phase = mode, bb, pl, phase or 0
    table.insert(M.lamps, it)
    return it
  end
  -- 一架飞机的整套灯：tip 右翼尖航行灯（左边对称是红的）、strobe 右翼尖频闪、tails 尾部白灯、top / bottom 防撞灯、land 着陆灯
  --   fold：翼尖的灯跟着折叠的外翼走（舰载机停在甲板上折翼）
  local function navLights(L0)
    if imp then L0 = impLights(L0, imp, d) end
    local fk = L0.fold and "f" or nil
    lamp(L0.tip, NAV_G, "nav", 0.42, 9, fk, fk and { fold = 1 } or nil)
    lamp(V(-L0.tip.X, L0.tip.Y, L0.tip.Z), NAV_R, "nav", 0.42, 9, fk, fk and { fold = -1 } or nil)
    if L0.strobe then
      lamp(L0.strobe, STROBE, "strobe", 0.36, 22, fk, fk and { fold = 1 } or nil)
      lamp(V(-L0.strobe.X, L0.strobe.Y, L0.strobe.Z), STROBE, "strobe", 0.36, 22, fk, fk and { fold = -1 } or nil)
    end
    for _, t in ipairs(L0.tails or {}) do lamp(t, NAV_W, "nav", 0.36, 7) end
    if L0.top then lamp(L0.top, BEACON, "beacon", 0.48, 14, nil, nil, 0) end
    if L0.bottom then lamp(L0.bottom, BEACON, "beacon", 0.48, 14, nil, nil, 0.5) end
    if L0.land then
      local it = lamp(L0.land, NAV_W, "land", 0.5, 0)
      it.cf0 = CFrame.lookAt(L0.land, L0.land + V(0, -0.12, -1))   -- 射灯朝前、稍微往下
    end
  end
  -- 机徽（虚构阵营，评估后改的：原来是照解放军 / 美军的机徽画的）：队伍色菱形里一个白色小菱形；隐身机用低可视的深浅灰
  local function roundel(cf, r)
    local outer, inner = (team == "atk") and RGB(176, 40, 34) or RGB(40, 70, 140), RGB(232, 232, 232)
    if d.stealth then outer, inner = skinD, skinL end
    local rot = cf * CFrame.Angles(0, rad(45), 0)
    box(V(r * 1.5, 0.06, r * 1.5), rot, outer, MAT.SmoothPlastic)
    box(V(r * 0.7, 0.08, r * 0.7), rot, inner, MAT.SmoothPlastic)
  end
  local nPilot = 0
  local function pilot(cf, helmetColor)
    local t0 = TAG
    TAG = "pilot"
    nPilot += 1
    local neck = cf * CF(0, -0.2, 0.1)   -- 头绕脖子转
    local list = {
      add(newPart(m, V(1.5, 1.6, 1.1), RGB(70, 80, 60), MAT.Fabric), cf * CF(0, -0.9, 0.2)),
      add(newPart(m, V(0.95, 0.95, 0.95), RGB(230, 190, 150), MAT.SmoothPlastic, BALL), cf * CF(0, 0.25, 0), "b", { neck = neck }),
      add(newPart(m, V(1.12, 1.12, 1.12), helmetColor or RGB(230, 230, 220), MAT.SmoothPlastic, BALL), cf * CF(0, 0.38, 0.05), "b", { neck = neck }),
      add(newPart(m, V(0.8, 0.3, 0.2), DARK, MAT.Glass), cf * CF(0, 0.3, -0.5), "b", { neck = neck }),   -- 护目镜
    }
    for _, it in ipairs(list) do it.seat, it.ref = nPilot, cf end   -- 换原模型时照原模型座舱里的眼位重新摆
    TAG = t0
  end

  ---------------------------------------------------------------- 固定翼

  local function jet()
    local F = d.fus
    local L, w, h = F.len, F.w, F.h
    local y0 = F.y or 0
    local NL = { tails = {}, fold = d.fold ~= nil }   -- 夜航灯光的位置（下面一边建一边记，最后一起摆）
    local noseZ = -L / 2
    if d.flyingWing then
      ball(V(w, h, L), CF(0, y0, 0), skin)
      ball(V(w * 0.55, h * 0.9, L * 0.55), CF(0, y0 + h * 0.2, -L * 0.18), skin)
    else
      ball(V(w * 0.78, h * 0.86, L * 0.52), CF(0, y0, -L * 0.2), skin)   -- 前机身
      ball(V(w, h, L * 0.62), CF(0, y0, L * 0.06), skin)                  -- 中机身
      ball(V(w * 0.82, h * 0.78, L * 0.4), CF(0, y0, L * 0.3), skinD)      -- 尾锥
      box(V(w * 0.5, h * 0.32, L * 0.46), CF(0, y0 + h * 0.36, -L * 0.02), skin)   -- 背脊
      box(V(w * 0.86, h * 0.42, L * 0.5), CF(0, y0 - h * 0.22, L * 0.04), skin)    -- 平的机腹（弹舱、挂架）
      if d.intake == "nose" then   -- 机头进气（歼-6、米格-21 那一代）：机头是一圈进气口，里面黑的，中间一块分流板；空速管在机头上面
        cylZ(1.0, w * 0.9, CF(0, y0, noseZ + 0.5), skin)
        cylZ(0.3, w * 0.74, CF(0, y0, noseZ + 0.12), DARK, MAT.SmoothPlastic)
        box(V(0.16, h * 0.7, 0.6), CF(0, y0, noseZ + 0.35), skinD)
        cylZ(2.0, 0.16, CF(0, y0 + h * 0.36, noseZ - 0.4), STEEL, MAT.Metal)
      else
        ball(V(w * 0.52, h * 0.58, (d.nose or 8) * 2), CF(0, y0 - h * 0.05, noseZ + (d.nose or 8)), d.stealth and skin or RADOME)   -- 雷达罩
        if not d.stealth then cylZ(2.2, 0.18, CF(0, y0 - h * 0.05, noseZ - 0.6), STEEL, MAT.Metal) end   -- 空速管
      end
    end
    -- 座舱盖（全程关着；后铰链留着给弹射抛盖用）、飞行员
    local Cn = d.canopy
    if Cn then
      local hinge = V(0, Cn.y + Cn.h * 0.15, Cn.z + Cn.len * 0.5)
      local canF = function() return 0 end   -- 座舱盖全程关着（用户 12-01；原来停机时绕后铰链往上掀 0.85 弧度）
      local ex = { hp = hinge, ax = V(1, 0, 0), f = canF, canopy = true }   -- canopy：弹射时抛掉
      ball(V(Cn.w, Cn.h * 1.7, Cn.len), CF(0, Cn.y, Cn.z), glass, MAT.Glass, "h", table.clone(ex), 0.35)
      box(V(Cn.w * 0.9, 0.18, 0.35), CF(0, Cn.y + Cn.h * 0.62, Cn.z + Cn.len * 0.1), skinD, MAT.Metal, "h", table.clone(ex))   -- 盖框
      -- 双座（歼-16）：前座飞行员在座舱盖中点往前 17%（用户 11-22：「j16 驾驶位第一人称不能坐在后座」——原来前座摆在盖子正中，
      --   两个座位中间，第一人称眼位跟着它，看着像坐在后座）；后座武器官在中点往后 20%
      local fz = d.twoSeat and (Cn.z - Cn.len * 0.17) or (Cn.z + Cn.len * 0.05)
      pilot(CF(0, Cn.y - 0.2, fz), (team == "atk") and RGB(235, 235, 228) or RGB(110, 116, 96))
      if d.twoSeat then pilot(CF(0, Cn.y - 0.05, Cn.z + Cn.len * 0.2), (team == "atk") and RGB(235, 235, 228) or RGB(110, 116, 96)) end
      box(V(Cn.w * 0.6, 0.6, 1.2), CF(0, Cn.y - 0.3, Cn.z - Cn.len * 0.42), DARK, MAT.SmoothPlastic)   -- 平显
    end
    if d.drone and d.sat then ball(V(w * 1.05, h * 0.9, 7), CF(0, y0 + h * 0.3, noseZ + 5), skinL) end   -- 卫星通信天线的鼓包
    if d.drone then ball(V(1.6, 1.6, 1.6), CF(0, y0 - h * 0.55, noseZ + 6), DARK, MAT.Glass) end         -- 光电球
    -- 进气道
    if d.intake == "dsi" or d.intake == "caret" then
      for s = -1, 1, 2 do
        local x = s * (w * 0.5 + d.intakeW * 0.15)
        if d.intake == "dsi" then ball(V(d.intakeW * 1.3, h * 0.8, 9), CF(x, y0 + 0.1, d.intakeZ), skin) end
        box(V(d.intakeW, h * 0.75, 12), CF(x, y0 - 0.1, d.intakeZ + 6), skin)
        box(V(d.intakeW * 0.8, h * 0.6, 0.3), CF(x, y0 - 0.1, d.intakeZ - 0.1), DARK, MAT.SmoothPlastic)   -- 进气口
      end
    elseif d.intake == "box" then
      for s = -1, 1, 2 do
        local x = s * (d.nacelle and d.nacelle.x or w * 0.4)
        box(V(d.intakeW, h * 0.72, 12), CF(x, y0 - h * 0.42, d.intakeZ + 5), skin)
        box(V(d.intakeW * 0.86, h * 0.6, 0.3), CF(x, y0 - h * 0.42, d.intakeZ - 1.05), DARK, MAT.SmoothPlastic)
      end
    elseif d.intake == "dorsal" then
      box(V(d.intakeW * 1.6, h * 0.5, 12), CF(0, y0 + h * 0.55, d.intakeZ + 6), skin)
      box(V(d.intakeW * 1.4, h * 0.4, 0.3), CF(0, y0 + h * 0.55, d.intakeZ), DARK, MAT.SmoothPlastic)
    end
    if d.nacelle then   -- 发动机舱（歼-15、歼-16：两台发动机分开）
      for s = -1, 1, 2 do
        local Ez = d.eng[1].z
        cylZ(Ez - d.intakeZ, d.nacelle.w, CF(s * d.nacelle.x, y0 - h * 0.18, (Ez + d.intakeZ) / 2), skinD)
      end
    end
    -- 发动机吊舱（轰-6K 翼根、A-10 后机身上方）
    for _, pd in ipairs(d.pods or {}) do
      for s = -1, 1, 2 do
        cylZ(pd.len, pd.r * 2, CF(s * pd.x, pd.y, pd.z), skin)
        cylZ(0.4, pd.r * 1.7, CF(s * pd.x, pd.y, pd.z - pd.len / 2), DARK, MAT.SmoothPlastic)   -- 进气口
        cylZ(0.5, pd.r * 1.4, CF(s * pd.x, pd.y, pd.z - pd.len / 2 + 0.5), STEEL, MAT.Metal)    -- 风扇
        box(V(0.6, math.abs(pd.y) * 0.8 + 0.5, pd.len * 0.5), CF(s * pd.x, pd.y * 0.5, pd.z), skinD)   -- 挂架
      end
    end
    -- 尾喷口：收敛调节片随加力张开、加力火焰、马赫环
    -- 原模型：每台发动机配最近的喷口；两台发动机配到同一个喷口的（歼-6：原模型尾部只有一个圆喷管）只画一份
    --   （原来两份涡轮、尾焰一左一右叠在一个喷管里，看着是歪的）
    local function nozOf(E)
      local best, bd = nil, math.huge
      for _, nz in ipairs(imp.info.noz) do
        local dd = math.abs(nz[1] - E.x) + math.abs(nz[3] - E.z) * 0.1
        if dd < bd then best, bd = nz, dd end
      end
      return best
    end
    local engs = d.eng or {}
    if imp and imp.info.noz then
      local used, list = {}, {}
      for _, E in ipairs(engs) do
        local nz = (not E.prop) and nozOf(E) or nil
        if not (nz and used[nz]) then table.insert(list, E) end
        if nz then used[nz] = true end
      end
      engs = list
    end
    -- 发动机后段的精细模型（见 aftAsset 那段说明）：导入了才用
    local AI, AF = nil, nil
    if imp then AI, AF = aftAsset() end
    local AT = AI and AI.aft
    local function aftClone(name, size)   -- 复制一块
      local src = AF:FindFirstChild("A_aft__" .. name)
      if not (src and src:IsA("BasePart")) then return nil end
      local mp = Tint.fix(src:Clone(), src)
      mp.Anchored, mp.CanCollide, mp.CanQuery, mp.CanTouch, mp.CastShadow = true, false, false, false, false
      mp.Size = size
      mp.Parent = m
      return mp
    end
    local function aftPlain(mp)   -- 发光 / 玻璃的块不要贴图
      for _, sa in ipairs(mp:GetChildren()) do
        if sa:IsA("SurfaceAppearance") then sa:Destroy() end
      end
    end
    -- 一台发动机的后段。org 模型原点（内调节片铰链那一圈的圆心）在机体坐标的哪；k 喷口（外罩、调节片）的缩放；kr / kz 喷口里面那一套
    --   径向 / 顺轴的缩放（原模型喷口里自己有一层东西挡着的：顺轴压短，塞在它前面）；o.noz 装不装喷口；o.vec 喷口跟着杆偏（没有就不偏）；
    --   o.ab 有加力（稳定器、喷油杆）；o.cone 画尾锥（原模型自己有的不画）；o.hot 会烧红（不是冷喷口）。
    --   返回这台的状态表（烧红的块、火圈、灯后面往里加）
    local function aftBuild(org, k, kr, kz, o)
      local hinge, isCore = {}, {}
      for _, h in ipairs(AT.petals) do hinge[h.g] = h end
      for _, g in ipairs(AT.core) do isCore[g] = true end
      local A = { hot = {}, org = org, kr = kr, kz = kz, ph = math.random() * 6.28 }
      local vec = o.vec
      local oA = AT.oA
      local t0 = TAG
      for name, p in pairs(AI.parts) do
        local g = p.g
        if g == "Haze" then
          -- 老的 aft.glb 里那只热浪锥体（12-01 撤了，新的模型里没有）：不建
        elseif isCore[g] then
          local H = AT.hot[g]
          local skip = (not o.ab and (g == "Holder" or g == "HolderGlow" or g == "Spray" or g == "LinerGlow"))
            or (not o.cone and (g == "Cone" or g == "ConeGlow")) or (H ~= nil and not o.hot)
          local mp = (not skip) and aftClone(name, V(p.s[1] * kr, p.s[2] * kr, p.s[3] * kz)) or nil
          if mp then
            TAG = "eng"
            local pos = org + V(p.c[1] * kr, p.c[2] * kr, p.c[3] * kz)
            local cc0 = CF(pos) * TURN
            if H then   -- 烧红的块：发光材质，不烧的时候全透明（pose 里 aft 那段按油门改）
              aftPlain(mp)
              mp.Material, mp.Color, mp.Transparency = MAT.Neon, RGB(H.col[1], H.col[2], H.col[3]), 1
              add(mp, cc0, "b")
              A.hot[g] = { p = mp, a = H.a, col = mp.Color }
            elseif g == AT.spin then   -- 末级涡轮：跟着发动机转速转（Fly.lua 的 c.spinJ）
              local hubCF = CF(pos) * CFrame.Angles(math.pi / 2, 0, 0)
              add(mp, hubCF:Inverse() * cc0, "r", { hub = hubCF, f = function(c) return c.spinJ or 0 end })
            else
              add(mp, cc0, "b")
            end
          end
        elseif o.noz then
          local mp = aftClone(name, V(p.s[1], p.s[2], p.s[3]) * k)
          if mp then
            TAG = "tvc"
            local cc0 = CF(org + V(p.c[1], p.c[2], p.c[3]) * k) * TURN
            local H = hinge[g]
            local f = vec
            if H then   -- 调节片：绕自己的铰链开合（内片转角和开度成正比；外片的后缘跟着内片的后缘走，按表）
              local hp, ax = org + V(H.p[1], H.p[2], H.p[3]) * k, V(H.a[1], H.a[2], H.a[3])
              local HC, HCi = CF(hp), CF(-hp)
              local inner = H.k == "in"
              local lastU, lastC = nil, nil
              f = function(c)
                local u = tvcOpen(c.nozzlePower or c.thr or 0)
                if u ~= lastU then
                  local a
                  if inner then
                    a = (u - AT.u0) * AT.A
                  else
                    local x = math.clamp(u, 0, 1) * (#oA - 1)
                    local i = math.min(#oA - 2, math.floor(x))
                    a = oA[i + 1] + (oA[i + 2] - oA[i + 1]) * (x - i)
                  end
                  lastU, lastC = u, HC * CFrame.fromAxisAngle(ax, a) * HCi
                end
                return vec and (vec(c) * lastC) or lastC
              end
            end
            table.insert(M.tvc, add(mp, cc0, f and "m" or "b", { f = f, petal = H ~= nil }))
          end
        end
      end
      TAG = t0
      return A
    end
    for j, E in ipairs(engs) do
      if imp and imp.info.noz and not E.prop then   -- 原模型：火焰从原模型的尾喷口喷（tools/models/nozray.py 按模型量的出口、内径；deep 喷口里第一层挡着的有多深）
        local best = nozOf(E)
        if best then E = setmetatable({ x = best[1], y = best[2] + imp.O.Y, z = best[3], r = best[4], deep = best[5], cdeep = best[6] }, { __index = E }) end
      end
      local E0 = E   -- 原模型自己的喷口出口（下面推力矢量喷口会把 E 挪到它的出口）：发动机后段照这里摆
      local tvcVec = nil
      local IS = imp and imp.info.surf
      if IS and (IS.NozL or IS.NozR) and not E.prop then   -- 原模型自己的喷口能偏（sf_gear.py）：火焰、热芯跟着这一侧喷口的偏转走（喷口部件建好后才有 M.nozF）
        local nm = (E.x >= 0) and "NozR" or "NozL"
        if not IS[nm] then nm = IS.NozL and "NozL" or "NozR" end
        tvcVec = function(c) local f = M.nozF and M.nozF[nm] return f and f(c) or CF() end
      end
      local aft = nil   -- 这台发动机用上了精细的后段模型（aftBuild 的状态表）：喷口里不再垫发光圆片、不拼零件涡轮
      local hasAb = d.ab and not E.cold and not E.mild
      if AT and (TVC_ON[d.id] or NOZ_ONLY[d.id]) and not E.prop and not E.flat then
        -- 整套喷口：外罩和原模型的喷口一样粗、前沿贴着原模型的出口往后接；里面那一套伸进原模型的喷口里（原模型自己有一层挡着的就压短）
        local k = E.r / AT.r
        local side = (E.x >= 0) and 1 or -1
        local throat = V(E.x, E.y, E.z + AT.front * k)
        local vec = nil
        if TVC_ON[d.id] then
          vec = function(c)
            local th = -((c.pit or 0) * TVC_P + side * (c.rol or 0) * TVC_R)
            return CF(throat) * CFrame.Angles(th, (c.yaw or 0) * TVC_Y, 0) * CF(-throat)
          end
          tvcVec = vec
        end
        local kz = E.deep and math.clamp((AT.front * k + E.deep - 0.12) / AT.zb, k * 0.25, k) or k
        aft = aftBuild(throat, k, k, kz, { noz = true, vec = vec, ab = hasAb, cone = E.cdeep == nil, hot = not E.cold })
        E = setmetatable({ z = E.z + (AT.front + AT.exit) * k }, { __index = E })   -- 火焰从新喷口的出口喷
      elseif imp and (TVC_ON[d.id] or NOZ_ONLY[d.id]) and not E.prop and not E.flat then
        local TI, TF = tvcAsset()
        if TI then
          local T = TI.tvc
          local k = E.r / T.r                            -- 外罩和原模型的喷口一样粗
          local side = (E.x >= 0) and 1 or -1
          local throat = V(E.x, E.y, E.z + 0.42 * k)    -- 铰链那一圈：外罩前沿正好贴着原模型的出口
          local noVec = not TVC_ON[d.id]
          local function vec(c)
            if noVec then return CF() end
            local th = -((c.pit or 0) * TVC_P + side * (c.rol or 0) * TVC_R)
            return CF(throat) * CFrame.Angles(th, (c.yaw or 0) * TVC_Y, 0) * CF(-throat)
          end
          tvcVec = vec
          local hinge = {}
          for _, h in ipairs(T.petals) do hinge[h.g] = h end
          local t0 = TAG
          TAG = "tvc"
          for name, p in pairs(TI.parts) do
            local src = TF:FindFirstChild("A_tvc__" .. name)
            if src and src:IsA("BasePart") then
              local mp = Tint.fix(src:Clone(), src)
              mp.Anchored, mp.CanCollide, mp.CanQuery, mp.CanTouch, mp.CastShadow = true, false, false, false, false
              mp.Size = V(p.s[1], p.s[2], p.s[3]) * k
              if p.col and not mp:FindFirstChildOfClass("SurfaceAppearance") then mp.Color, mp.Material = RGB(p.col[1], p.col[2], p.col[3]), MAT.Rubber end   -- 12-27 烧过的喷管是暗的，不反镜面光
              mp.Parent = m
              local cc0 = CF(throat + V(p.c[1], p.c[2], p.c[3]) * k) * TURN
              local H = hinge[p.g]
              local f = vec
              if H then   -- 调节片：绕自己的铰链张开
                local hp, ax = throat + V(H.p[1], H.p[2], H.p[3]) * k, V(H.a[1], H.a[2], H.a[3])
                f = function(c) return vec(c) * CF(hp) * CFrame.fromAxisAngle(ax, tvcOpen(c.nozzlePower or c.thr or 0) * T.A) * CF(-hp) end
              end
              table.insert(M.tvc, add(mp, cc0, "m", { f = f, petal = H ~= nil }))
            end
          end
          TAG = t0
          E = setmetatable({ z = E.z + (0.42 + T.exit) * k }, { __index = E })   -- 火焰从推力矢量喷口的出口喷
        end
      end
      local base = CF(E.x, E.y, E.z)
      if E.fan then   -- 涡扇发动机进气口里的风扇（A-10）：跟着油门转，转快了是一圈模糊的盘
        rotor({ hub = V(E.x, E.y, E.z - E.fan), r = E.r * 1.2, blades = 14, chord = 0.32, dir = 1 }, "r", "spinF", "z")
      end
      if E.prop then   -- 推进式螺旋桨
        ball(V(E.r * 2.4, E.r * 2.4, 2.2), base * CF(0, 0, 0.4), skinD)
        local hub = rotor({ hub = V(E.x, E.y, E.z + 1.2), r = E.prop, blades = 3, chord = 0.55, dir = 1 }, "r", "spinP", "z")
        local _ = hub
      elseif E.flat then
        box(V(E.r * 2.6, E.r * 1.3, 3), base * CF(0, 0, -1.5), skinD, MAT.Metal, d.tvc and "h" or "b",
          d.tvc and { hp = V(E.x, E.y, E.z - 3), ax = V(1, 0, 0), f = function(c) return -(c.pit or 0) * rad(18) end } or nil)
        box(V(E.r * 2.2, E.r * 0.9, 0.2), base * CF(0, 0, 0.05), DARK, MAT.SmoothPlastic, d.tvc and "h" or "b",
          d.tvc and { hp = V(E.x, E.y, E.z - 3), ax = V(1, 0, 0), f = function(c) return -(c.pit or 0) * rad(18) end } or nil)
        -- 零件拼的二元矢量喷口（F-22 没导入原模型的时候）：喷口的壳绕铰链偏，热芯、加力火焰、马赫环也绕同一根铰链偏——
        --   原来壳偏了、火还朝正后方喷（codex 12-19 的提交 c1e1acb4 里修的，照搬过来）。导入了原模型的用原模型自己的喷口（上面 NozL / NozR）
        if d.tvc and not imp and not tvcVec then
          local pivot = V(E.x, E.y, E.z - 3)
          tvcVec = function(c) return CF(pivot) * CFrame.Angles(-(c.pit or 0) * rad(18), 0, 0) * CF(-pivot) end
        end
      else
        cylZ(3.2, E.r * 2.05, base * CF(0, 0, -1.6), E.cold and skinD or RGB(86, 82, 78), MAT.Metal)
        cylZ(0.2, E.r * 1.7, base * CF(0, 0, 0.02), DARK, MAT.SmoothPlastic)
        if d.ab then   -- 8 片调节片：加力时往外张
          for k = 0, 7 do
            local a = k / 8 * math.pi * 2
            local hp = (base * CF(0, 0, -0.2) * CFrame.Angles(0, 0, a) * CF(0, E.r * 0.98, 0)).Position
            local axis = (CF() * CFrame.Angles(0, 0, a) * V(1, 0, 0))
            box(V(E.r * 0.82, 0.12, 1.4), base * CFrame.Angles(0, 0, a) * CF(0, E.r * 0.95, 0.5), RGB(70, 66, 62), MAT.Metal, "h",
              { hp = hp, ax = axis, f = function(c) local t = c.nozzlePower or c.thr or 0 return -(t > 100 and rad(12) * math.min(1, (t - 100) / 25) or rad(-4) * (1 - t / 100)) end })   -- 调节片有作动的惯性（c.nozzlePower，AirMotion.lua）
          end
        end
      end
      -- 发动机后段（用户 11-24 夜：「飞机尾部发动机实现动画」）：从后面往喷口里看——
      --   ① 涡轮：十八片斜着的叶片 + 盘心，跟着发动机转速转（Fly.lua 的 c.spinJ：慢车也转，油门越大越快）
      --   ② 尾锥：涡轮后面的锥体
      --   ③ 加力燃烧室的火焰稳定器：内外两圈 V 形槽——不开加力是暗的金属色；一开加力这两圈先烧白（点火那一下），
      --      再变成橙红一直烧着（尾焰在它后面喷出来，见下面 ab 那段的 holder）
      --   二元喷口（F-22）、螺旋桨不画；位置按原模型自己的喷口出口（E0）往里
      if AT and not aft and not E.prop and not E.flat and d.kind == "jet" then
        -- 原模型自己的喷口留着，只换喷口里面那一套：筒壁比喷口内径小一圈（0.9），从出口往里 0.3 个半径开始；
        --   原模型喷口里自己有一层东西的（deep）：顺轴压短，塞在它前面
        local r0 = E0.r
        local kr = r0 * 0.9 / AT.rl
        local inset = r0 * 0.3
        local kz = kr
        if E0.deep then
          local room = E0.deep - 0.12
          inset = math.min(inset, math.max(0.02, room - AT.zb * kr * 0.25))
          kz = math.clamp((room - inset) / AT.zb, kr * 0.25, kr)
        end
        aft = aftBuild(V(E0.x, E0.y, E0.z - inset), kr, kr, kz, { noz = false, ab = hasAb, cone = E0.cdeep == nil, hot = not E0.cold })
      end
      if not aft and not E.prop and not E.flat and d.kind == "jet" then
        local r0, z0 = E0.r, E0.z
        -- 原模型喷口里自己有一层涡轮面 / 尾锥 / 堵头的（E0.deep：离出口多深，nozray.py 量的）：整套往外挪到它前面、按比例压短
        --   （原来一律摆在出口往里 1.75 个半径：浅的那几型被原模型自己的那层挡住看不见，或者叠在一起闪）
        local dk = E0.deep and math.clamp((E0.deep - 0.12) / (r0 * 1.75), 0.25, 1) or 1
        local t0 = TAG
        TAG = "eng"
        local hubCF = CF(E0.x, E0.y, z0 - r0 * 1.75 * dk) * CFrame.Angles(math.pi / 2, 0, 0)   -- 盘心坐标系：转轴是自己的 Y（顺着机身）
        local fJ = function(c) return c.spinJ or 0 end
        local ownCone = E0.cdeep ~= nil and E0.cdeep < r0 * 1.3 * dk   -- 原模型喷口正中自己有尾锥（轰-6K）：盘心、程序画的尾锥藏在它后面，不画
        if not ownCone then add(newPart(m, V(r0 * 0.5, 0.25, r0 * 0.5), RGB(48, 46, 44), MAT.Metal, CYL), UPRIGHT, "r", { hub = hubCF, f = fJ }) end
        local NB = 18
        for kb = 1, NB do
          local a = (kb - 1) / NB * math.pi * 2
          local cfb = CFrame.Angles(0, a, 0) * CF(r0 * 0.52, 0, 0) * CFrame.Angles(rad(38), 0, 0)   -- 叶片扭着装（斜对气流）
          local bp = newPart(m, V(r0 * 0.58, 0.05, r0 * 0.2), RGB(84, 80, 76), MAT.Metal)
          bp.CastShadow = false
          add(bp, cfb, "r", { hub = hubCF, f = fJ })
        end
        if not ownCone then
          local cone = cylZ(r0 * 0.7 * dk, r0 * 0.36, CF(E0.x, E0.y, z0 - r0 * 1.3 * dk), RGB(58, 56, 54), MAT.Metal)
          cone.p.CastShadow = false
        end
        for ring, rr in ipairs((d.ab and not E0.cold and not E0.mild) and { 0.62, 0.34 } or {}) do   -- 没有加力的（轰-6、A-10、无人机）没有火焰稳定器
          local n = (ring == 1) and 14 or 8
          for ks = 1, n do
            local a = (ks - 0.5) / n * math.pi * 2
            local len = 2 * math.pi * rr * r0 / n * 1.06
            local hp = newPart(m, V(len, r0 * 0.08, r0 * 0.12), RGB(46, 44, 42), MAT.Neon)
            hp.CastShadow = false
            local cf0 = CF(E0.x, E0.y, z0 - r0 * 0.85 * dk) * CFrame.Angles(0, 0, a) * CF(0, rr * r0, 0)
            table.insert(M.flames, add(hp, cf0, "ab", { holder = true }))
          end
        end
        TAG = t0
      end
      if not E.prop then
        -- 尾焰（用户：尾部喷口是一根光柱，不真实；后来又说上一版的尾喷非常怪——那版拖着几团玻璃球当热浪，看着像一串气泡）：
        --   ① 热芯：喷口里凹进去一点的发光圆片，慢车暗红、军推橙、加力黄白（从后面看喷口里是亮的）
        --   ② 加力火焰：两条从喷口往后拉的光带（Beam，正对镜头）——外层橙色，粗→细、实→透明，长度跟着加力；里层蓝白的焰芯短一些；
        --      每帧长短、粗细轻轻抖一点（火焰在跳）；军推以下不画火焰
        --   ③ 热浪（用户 11-18：热浪太假了——原来是喷口后面几团抖动的玻璃球，一个个球的轮廓看得出来）：改成锁在喷口上的一股很淡的气流粒子，
        --      往后拉长、变粗、散掉，受月光照（不自己发光）；油门过两成半才有、越大越浓，加力时接在火焰后面；离镜头远了关掉
        local hot = { base = base, r = E.r, cold = E.cold, mild = E.mild, vec = tvcVec }   -- mild：涡扇（A-10），热芯暗一点
        local function hotItem(extra) return setmetatable(extra, { __index = hot }) end
        if aft then
          -- 精细的后段模型（见 aftAsset 那段说明）：不垫发光圆片。一个看不见的小零件管这台发动机烧红的块、火圈、灯（pose 里 aft 那段按油门改）
          local lp = newPart(m, V(0.2, 0.2, 0.2), RGB(255, 255, 255), MAT.SmoothPlastic, nil, 1)
          lp.Name = "AftHot"
          lp.CastShadow = false
          if hasAb then
            local lt = Instance.new("PointLight")   -- 喷口里的火光：照亮调节片的内壁、筒壁
            lt.Name = "AftLight"
            lt.Color = RGB(255, 176, 96)
            lt.Range = math.clamp(E0.r * 8, 8, 18)
            lt.Brightness = 0
            lt.Shadows = false
            lt.Enabled = false
            lt.Parent = lp
            aft.light = lt
            -- 火贴着稳定器的槽烧：每一圈槽一个环形出生的柔光粒子，往后拖（锁在零件上：跟着飞机走）
            aft.rings = {}
            local t0 = TAG
            TAG = "eng"
            for i, rg in ipairs(AT.fire.rings) do
              local rr = rg.r * aft.kr
              local hp = newPart(m, V(rr * 2, 0.05, rr * 2), RGB(255, 255, 255), MAT.SmoothPlastic, nil, 1)
              hp.Name = "AftFire"
              hp.CastShadow = false
              local pe = Instance.new("ParticleEmitter")
              pe.Name = "AftFlame"
              pe.Texture = GLOW_TX
              pe.LockedToPart = true
              pe.Shape = Enum.ParticleEmitterShape.Disc
              pe.ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface
              pe.ShapeInOut = Enum.ParticleEmitterShapeInOut.Outward
              pe.ShapePartial = 1   -- 只在最外面一圈出生：一个环
              pe.EmissionDirection = Enum.NormalId.Top
              local w = rg.w * aft.kr
              local travel = (rg.z * aft.kz + AT.exit * aft.kr * 0.35) * ((i == 1) and 1 or 0.7)   -- 从槽烧到喉道一带
              local life = 0.09
              pe.Lifetime = NumberRange.new(life * 0.8, life * 1.2)
              pe.Speed = NumberRange.new(travel / life * 0.85, travel / life * 1.15)
              pe.SpreadAngle = Vector2.new(3, 3)
              pe.Size = NumberSequence.new({ NK(0, w * 4.2), NK(1, w * 8) })
              pe.Transparency = NumberSequence.new({ NK(0, 0.45), NK(0.5, 0.68), NK(1, 1) })
              pe.Color = ColorSequence.new({ CK(0, RGB(255, 238, 196)), CK(0.5, RGB(255, 186, 104)), CK(1, RGB(255, 128, 60)) })
              pe.LightEmission, pe.LightInfluence = 1, 0
              pe.Brightness = 1.5
              pe.Rotation = NumberRange.new(0, 360)
              pe.Rate = 0
              pe.Enabled = false
              pe.Parent = hp
              -- 零件的 +Y（粒子出生的那一面）朝机尾
              add(hp, CF(aft.org + V(0, 0, -rg.z * aft.kz)) * CFrame.Angles(math.pi / 2, 0, 0), "b")
              aft.rings[i] = { pe = pe, rate = (i == 1) and 280 or 140 }
            end
            TAG = t0
          end
          aft.mild = E.mild
          table.insert(M.flames, add(lp, CF(aft.org), "ab", hotItem({ aft = aft })))
        elseif false then
        -- 12-03 用户「飞机发动机的圆片火光去掉 b2火光不对」：喷口里的发光圆片（热芯、内壁）不再垫——从后面看是一片片发光的圆片 / 扁片，
        --   B-2 的四个扁喷口在机背上，垫出来的扁片浮在机翼上面。加力尾焰（下面的光带、柔光、马赫环）照旧
        local core = E.flat and neon(V(0.12, E.r * 0.85, E.r * 2.1), base, RGB(150, 40, 20), "ab", hotItem({ core = true }), Enum.PartType.Block)   -- 二元喷口：扁的
          or neon(V(0.12, E.r * 1.55, E.r * 1.55), base, RGB(150, 40, 20), "ab", hotItem({ core = true }), CYL)
        core.p.Transparency = 1
        table.insert(M.flames, core)
        -- 喷口内壁（战雷视频：歼-8II 从正后方开加力，白黄的焰盘外面一圈喷口内壁烧成暗铜橙色，一道道火痕）：热芯后面再垫一片大一点的
        --   铜橙色发光圆片（0.97 个喷口直径），从后面看焰盘外面露出一圈铜色的环；只在开加力时亮，从侧面看藏在喷口里
        if d.ab and not E.cold and not E.mild and not E.flat then
          local wall = neon(V(0.1, E.r * 1.94, E.r * 1.94), base, RGB(150, 62, 30), "ab", hotItem({ wall = true }), CYL)
          wall.p.Transparency = 1
          table.insert(M.flames, wall)
        end
        end
        if d.ab and not E.cold then
          -- 加力尾焰：几层柔边光带叠成的火、喷口的柔光、一串马赫环（见文件头「加力尾焰」）；挂在喷口出口的一个空零件上
          --   （推力矢量喷口跟着出口偏），+Z 朝后；每帧 plumePose 按档改参数（状态没变一个属性都不碰）
          local r = E.r
          local src = newPart(m, V(0.2, 0.2, 0.2), RGB(255, 255, 255), MAT.SmoothPlastic, nil, 1)
          src.Name = "AbPlume"
          src.CastShadow = false
          local function strip(name, zOff)   -- 一条贴了柔边圆点的光带（整张贴图拉在带子上：正中最亮）
            local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
            a0.Name, a1.Name = name .. "0", name .. "1"
            a0.Parent, a1.Parent = src, src
            local bm = Instance.new("Beam")
            bm.Name = name
            bm.Attachment0, bm.Attachment1 = a0, a1
            bm.Texture = GLOW_TX
            bm.TextureMode = Enum.TextureMode.Stretch
            bm.TextureLength = 1
            bm.TextureSpeed = 0
            bm.FaceCamera = true
            bm.Segments = 1
            bm.LightInfluence = 0
            bm.LightEmission = 1
            bm.ZOffset = zOff or 0
            bm.Enabled = false
            bm.Parent = src
            return { bm = bm, a0 = a0, a1 = a1 }
          end
          local P = { D = E.flat and r * 1.3 or r * 2, flat = E.flat, style = AM.plumeStyle(d), src = src, dia = {}, aft = aft ~= nil }   -- 二元喷口按等面积的圆：2.1r × 0.85r
          P.ph = j * 2.39996   -- 每台发动机自己的相位（黄金角）：双发的火各跳各的（原来两台一模一样地同步抖，一看就是假的；codex 12-19 的提交里的做法）
          P.layers = { outer = strip("AbFlame", 0), mid = strip("AbFlame", 0.05), core = strip("AbCore", 0.1) }
          local gl = Instance.new("ParticleEmitter")   -- 喷口的柔光：一直待在出口、朝着镜头
          gl.Name = "AbGlow"
          gl.Texture = GLOW_TX
          gl.LockedToPart = true
          gl.Speed = NumberRange.new(0)
          gl.Lifetime = NumberRange.new(0.08, 0.12)
          gl.Rotation = NumberRange.new(0, 360)
          gl.RotSpeed = NumberRange.new(0)
          gl.LightEmission, gl.LightInfluence = 1, 0
          gl.Rate = 0
          gl.Enabled = false
          gl.Parent = src
          P.glow = gl
          -- 从后面看的焰盘（用户 11-28 夜「然后 整个发动机的效果 从后往前看 都不还原」「飞机发动机效果 这个是一个大工程要认真做」）：
          --   追尾的镜头就在飞机后上方十来度，朝镜头的光带顺着视线缩成短短一截、只剩一团糊光。照战雷开发日志视频里歼-8II、单发机
          --   从正后方开加力的样子：喷口里一个接近过曝的白黄焰盘，外面一圈比喷口大、边缘一跳一跳的橙色火圈，再往后一团淡的余光——
          --   ① 焰芯（柔边圆点，喷口出口）② 火圈（火焰贴图、每颗随机转、一闪一闪）③ 余光（柔边圆点，焰身中段）；
          --   只在接近正后方时出来（十度以内全显、二十八度外全隐：原来沿轴线串四团，斜着看成了一串珠子），斜看照旧靠光带——见 rearApply
          P.rear = {}
          for k, tx in ipairs({ GLOW_TX, FIRE_TX, GLOW_TX }) do
            local at = Instance.new("Attachment")
            at.Name = "AbRear" .. k
            at.Parent = src
            local pe = Instance.new("ParticleEmitter")
            pe.Name = (k == 2) and "AbRearFire" or "AbRearGlow"
            pe.Texture = tx
            pe.LockedToPart = true
            pe.Speed = NumberRange.new(0)
            pe.Lifetime = (k == 2) and NumberRange.new(0.1, 0.16) or NumberRange.new(0.06, 0.1)
            pe.Rotation = NumberRange.new(0, 360)
            pe.RotSpeed = (k == 2) and NumberRange.new(-60, 60) or NumberRange.new(0)
            pe.LightEmission, pe.LightInfluence = 1, 0
            pe.Rate = 0
            pe.Enabled = false
            pe.Parent = at
            P.rear[k] = { at = at, pe = pe }
          end
          for k = 1, DIA_N do   -- 马赫环：外面一层有颜色的光晕 + 里面一条细的白芯（12-03「马赫环再优化一下」）
            P.dia[k] = strip("AbDiamond", 0.15)
            P.dia[k].core = strip("AbDiamondCore", 0.2)
          end
          -- 湍流火（第七十三包，见 plumePose「湍流火」）：顺着焰身往后冲的细丝火粒子，锁在喷口上（跟着飞机走）
          local tb = Instance.new("ParticleEmitter")
          tb.Name = "AbTurb"
          tb.Texture = FIRE_TX
          tb.LockedToPart = true
          tb.EmissionDirection = Enum.NormalId.Back   -- +Z：往机尾
          tb.Rotation = NumberRange.new(0, 360)
          tb.RotSpeed = NumberRange.new(-260, 260)
          tb.LightEmission, tb.LightInfluence = 1, 0
          tb.Rate = 0
          tb.Enabled = false
          tb.Parent = src
          P.turb = tb
          -- 火光（第七十三包）：喷口后面一盏点光（见 plumePose「火光」）
          local la = Instance.new("Attachment")
          la.Name = "AbLightAt"
          la.Parent = src
          local plt = Instance.new("PointLight")
          plt.Name = "AbLight"
          plt.Color = RGB(255, 150, 72)
          plt.Shadows = false
          plt.Brightness = 0
          plt.Range = 8
          plt.Enabled = false
          plt.Parent = la
          P.light, P.lightAt = plt, la
          add(src, base, "ab", hotItem({ plume2 = P }))
          M.plumes = M.plumes or {}
          table.insert(M.plumes, P)
          if aft then aft.plume = P end
        end
        -- 喷口正中一小股热浪（见文件头「发动机中心还有小小的热浪」）：顺着气流拉长的细丝，很淡；开不开加力都有
        if not E.cold then
          local hp = newPart(m, V(0.2, 0.2, 0.2), RGB(255, 255, 255), MAT.SmoothPlastic, nil, 1)
          hp.Name = "HeatSrc"
          hp.CastShadow = false
          local D0 = E.flat and E.r * 1.3 or E.r * 2
          local pe = Instance.new("ParticleEmitter")
          pe.Name = "HeatShimmer"
          pe.Texture = "rbxasset://textures/particles/smoke_main.dds"
          pe.LockedToPart = true
          pe.EmissionDirection = Enum.NormalId.Back   -- +Z：往机尾
          pe.Orientation = Enum.ParticleOrientation.VelocityParallel   -- 顺着气流
          pe.Squash = NumberSequence.new({ NumberSequenceKeypoint.new(0, -1.4), NumberSequenceKeypoint.new(1, -2.2) })   -- 顺着气流拉长（VelocityParallel 下要负的：12-02 火星横着的那个问题），一缕一缕，不是圆团
          pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, D0 * 0.22), NumberSequenceKeypoint.new(1, D0 * 0.5) })
          pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.93), NumberSequenceKeypoint.new(0.35, 0.9), NumberSequenceKeypoint.new(1, 1) })
          pe.Color = ColorSequence.new(RGB(214, 212, 208))
          pe.LightEmission, pe.LightInfluence = 0, 1
          pe.Lifetime = NumberRange.new(0.16, 0.26)
          pe.Speed = NumberRange.new(D0 * 9, D0 * 13)   -- 一两个喷口直径就散了
          pe.SpreadAngle = Vector2.new(5, 5)
          pe.Rate = 0
          pe.Enabled = false
          pe.Parent = hp
          -- 老发动机冒烟（见文件头 SMOKY）：两层烟带（Trail，对着镜头、跟着飞机拖出去，再快也连着）——里层窄、浓一点，外层宽、淡、带烟团贴图的毛边；
          --   越老越宽越淡，三秒多散掉。不带贴图的那层只当烟芯（导弹烟绳 MslSmoke 同样的叠法：一条平带子单独看像光带）
          local smk = nil
          local sk = SMOKY[d.id]
          if sk then
            smk = { k = sk, tr = {} }
            for li, L in ipairs({ { w = 1.3, ws = 0.4 }, { w = 2.6, ws = 0.3, tx = SMOKE_TX } }) do
              local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
              a0.Name, a1.Name = "Smk" .. li .. "a", "Smk" .. li .. "b"
              a0.Position, a1.Position = V(0, D0 * L.w / 2, 0), V(0, -D0 * L.w / 2, 0)   -- 两个挂点按最宽摆，宽度倍数归一（只能 0～1）
              a0.Parent, a1.Parent = hp, hp
              local tr = Instance.new("Trail")
              tr.Name = "EngSmoke"
              tr.Attachment0, tr.Attachment1 = a0, a1
              if L.tx then tr.Texture, tr.TextureMode, tr.TextureLength = L.tx, Enum.TextureMode.Wrap, D0 * 10 end
              tr.FaceCamera = true
              tr.Lifetime = 3.2
              tr.MinLength = 0.5
              tr.LightEmission, tr.LightInfluence = 0, 1
              tr.Color = ColorSequence.new(RGB(74, 70, 64), RGB(128, 124, 118))
              tr.WidthScale = NumberSequence.new({ NK(0, L.ws), NK(1, 1) })
              tr.Transparency = NumberSequence.new(1)
              tr.Enabled = false
              tr.Parent = hp
              smk.tr[li] = tr
            end
          end
          add(hp, base, "ab", hotItem({ haze = pe, hazeD = D0, smoke = smk }))
        end
        -- 热浪不画了（用户 11-18：飞机喷口有怪异的泡泡——气流粒子是一团团烟雾贴图，从后面看就是一串半透明的圆泡；
        --   之前的玻璃球也是这样）。Roblox 的粒子做不出空气的折射，假的只会像泡泡
      end
    end
    -- 机翼（舵面：后 22% 弦长；有折叠的在折叠线分开）
    local Wg = d.wing
    if Wg then
      local th = d.flyingWing and 1.2 or ((d.bomber or d.straight) and 0.9 or 0.55)
      local foldU = d.fold and math.clamp((d.fold - Wg.xr) / (Wg.xt - Wg.xr), 0.05, 0.95) or nil
      for s = -1, 1, 2 do
        local splitU = foldU or 0.5
        if foldU then
          plate(Wg, s, 0, foldU, 0.78, th, skin)
          plate(Wg, s, foldU, 1, 0.78, th, skin, s)
        else
          plate(Wg, s, 0, 1, 0.78, th, skin)
        end
        local K = rad(20)
        if d.elevon then   -- 无尾 / 三角翼：升降副翼（外段）、内段也跟着俯仰
          surface(Wg, s, 0.05, splitU, 0.78, th * 0.8, function(c, sd) return (-(c.pit or 0) * 0.8 - sd * (c.rol or 0) * 0.4) * K + (c.flap or 0) * rad(10) end, skinD)
          surface(Wg, s, splitU, 0.96, 0.78, th * 0.8, function(c, sd) return (-(c.pit or 0) - sd * (c.rol or 0)) * K end, skinD)
        else
          surface(Wg, s, 0.04, splitU, 0.78, th * 0.8, function(c, sd) return (c.flap or 0) * rad(32) - sd * (c.rol or 0) * rad(5) end, skinD)   -- 襟翼（襟副翼带一点滚转）
          surface(Wg, s, splitU, 0.95, 0.78, th * 0.8, function(c, sd) return -sd * (c.rol or 0) * K + (c.flap or 0) * rad(8) end, skinD, foldU and s or nil)   -- 副翼
        end
        if d.wingtipRudder then   -- 歼-50 翼尖全动舵面：偏航时上下张开
          local P = trapPt(Wg, s)
          local a, b = P(0.88, 0.1), P(1, 0.25)
          quad(a, P(0.88, 0.75), P(1, 0.8), b, th * 0.7, skinD, MAT.Metal, "h", { hp = a, ax = (P(0.88, 0.75) - a).Unit, f = function(c) return s * (c.yaw or 0) * rad(18) end })
        end
        if Wg.lerx then   -- 边条
          tri(V(s * w * 0.48, Wg.y + 0.2, Wg.zr0 - 9), V(s * Wg.xr, Wg.y, Wg.zr0), V(s * w * 0.48, Wg.y + 0.2, Wg.zr0 + 2), 0.4, skin)
        end
        if Wg.lambda then   -- λ 翼的折线前缘：外段补一块
          local P = trapPt(Wg, s)
          tri(P(0.45, 0), V(s * Wg.lambda.x, Wg.y, Wg.lambda.z - 6), P(0.75, 0.3), th, skin)
        end
      end
      -- 翼尖灯（航行灯在翼尖前段、频闪在后段，稍微探出翼尖）、国籍标志
      local P = trapPt(Wg, 1)
      NL.tip = P(1, 0.28) + V(0.25, 0, 0)
      NL.strobe = P(1, 0.82) + V(0.2, 0, 0)
      local pu = P(0.68, 0.45)
      roundel(CF(pu.X, pu.Y + th / 2 + 0.05, pu.Z), math.min(2.6, (Wg.xt - Wg.xr) * 0.1))
      roundel(CF(-pu.X, pu.Y + th / 2 + 0.05, pu.Z), math.min(2.6, (Wg.xt - Wg.xr) * 0.1))
    end
    if d.canard then
      local Cd = d.canard
      for s = -1, 1, 2 do
        local P = trapPt(Cd, s)
        local a, b = P(0, 0.4), P(1, 0.4)
        quad(P(0, 0), P(0, 1), P(1, 1), P(1, 0), 0.4, skin, MAT.Metal, "h", { hp = a, ax = (b - a).Unit * s, f = function(c) return (c.pit or 0) * rad(16) end })
      end
    end
    if d.htail then   -- 全动平尾（俯仰 + 差动滚转）
      local Ht = d.htail
      for s = -1, 1, 2 do
        local P = trapPt(Ht, s)
        local a, b = P(0, 0.35), P(1, 0.35)
        quad(P(0, 0), P(0, 1), P(1, 1), P(1, 0), 0.45, skin, MAT.Metal, "h",
          { hp = a, ax = (b - a).Unit * s, f = function(c) return (-(c.pit or 0) - s * (c.rol or 0) * 0.5) * rad(18) end })
      end
    end
    -- 垂尾（外倾；全动的整片转，否则后 30% 是方向舵）
    local Vt = d.vt
    if Vt then
      local xs = (Vt.x > 0) and { -1, 1 } or { 0 }
      for _, s in ipairs(xs) do
        local sx = (s == 0) and 1 or s
        local cant = rad(Vt.cant or 0)
        local y0f = Vt.y0 or (y0 + h * 0.3)
        local function pt(v, u)   -- v 0 根部～1 顶部，u 0 前缘～1 后缘
          local zA = Vt.zr0 + (Vt.zt0 - Vt.zr0) * v
          local zB = Vt.zr1 + (Vt.zt1 - Vt.zr1) * v
          local hh = Vt.h * v
          return V(s * Vt.x + sx * math.sin(cant) * hh * ((s == 0) and 0 or 1), y0f + math.cos(cant) * hh, zA + (zB - zA) * u)
        end
        local th = 0.45
        if Vt.allMove then
          local a, b = pt(0, 0.35), pt(1, 0.35)
          quad(pt(0, 0), pt(0, 1), pt(1, 1), pt(1, 0), th, skin, MAT.Metal, "h", { hp = a, ax = (b - a).Unit, f = function(c) return (c.yaw or 0) * rad(20) end })
        else
          quad(pt(0, 0), pt(0, 0.7), pt(1, 0.7), pt(1, 0), th, skin)
          local a, b = pt(0.05, 0.7), pt(1, 0.7)
          quad(a, pt(0.05, 1), pt(1, 1), b, th * 0.9, skinD, MAT.Metal, "h", { hp = a, ax = (b - a).Unit, f = function(c) return (c.yaw or 0) * rad(24) end })
        end
        local top = pt(1, 0.6)
        if Vt.endplate then box(V(1.2, 0.6, 3), CF(top), skinD) end
        table.insert(NL.tails, pt(1, 0.94) + V(0, 0.2, 0))   -- 尾部白灯：垂尾顶端后缘
        -- 尾翼上的队徽：队伍色小菱形（虚构阵营，评估后改的：原来攻方是八一标志）
        if not d.stealth then
          local k = Vt.h * 0.16
          box(V(0.06, k, k), CF(pt(0.6, 0.45)) * CF(s * 0.25, 0, 0) * CFrame.Angles(rad(45), 0, 0), (team == "atk") and RGB(176, 40, 34) or RGB(40, 70, 140), MAT.SmoothPlastic)
        end
      end
    end
    -- V 形 / 倒 V 形尾翼（无人机）：方向升降舵
    local VT = d.vtail
    if VT then
      for s = -1, 1, 2 do
        local ang = rad(VT.angle) * (VT.inverted and -1 or 1)
        local function pt(v, u)
          local zA = VT.z0 + 2 * v
          local zB = VT.z1
          local r = VT.h * v
          return V(s * math.sin(math.abs(ang)) * r, (F.y or 0) + 0.6 + math.cos(ang) * r * (VT.inverted and -1 or 1), zA + (zB - zA) * u)
        end
        quad(pt(0, 0), pt(0, 0.7), pt(1, 0.7), pt(1, 0), 0.35, skin)
        local a, b = pt(0.05, 0.7), pt(1, 0.7)
        quad(a, pt(0.05, 1), pt(1, 1), b, 0.3, skinD, MAT.Metal, "h", { hp = a, ax = (b - a).Unit, f = function(c) return ((c.yaw or 0) * s * -1 - (c.pit or 0)) * rad(18) end })
        table.insert(NL.tails, pt(1, 0.92))
      end
      if VT.ventral then box(V(0.3, 3.2, 3.5), CF(0, (F.y or 0) - 2.6, VT.z0 + 2.5), skin) end
    end
    -- 夜航灯光：没有垂尾的（飞翼）尾灯在后缘中间；防撞灯在机背（座舱后面）、机腹；着陆灯在前起落架舱前面
    if #NL.tails == 0 then table.insert(NL.tails, V(0, y0, L / 2 + 0.3)) end
    if NL.tip then
      if d.flyingWing then
        NL.top, NL.bottom = V(0, y0 + h * 0.66, -L * 0.04), V(0, y0 - h * 0.52, L * 0.04)
      else
        NL.top, NL.bottom = V(0, y0 + h * 0.52 + 0.25, L * 0.06), V(0, y0 - h * 0.43 - 0.25, L * 0.12)
      end
      if d.gear then NL.land = V(0, y0 - h * 0.46, d.gear.nose.z - 1.2) end
      navLights(NL)
    end
    -- 起落架、舱门
    local G = d.gear
    if G then
      local r = G.r
      local fixed = G.main.fixed
      local ntop = V(0, y0 - h * 0.38, G.nose.z)
      gearLeg(ntop, ntop.Y - (-d.gearH + r), r, V(1, 0, 0), rad(95), d.carrier, false, fixed)
      for s = -1, 1, 2 do   -- 前起落架舱门
        local hp = V(s * 0.9, y0 - h * 0.42, G.nose.z)
        box(V(0.12, 1.4, 4.2), CF(s * 0.95, y0 - h * 0.42 - 0.7, G.nose.z), skin, MAT.Metal, "h",   -- 放下时竖着开着，收起时往里合上
          { hp = hp, ax = V(0, 0, 1), f = function(c) return -s * (1 - math.min(1, (c.gear or 1) * 4)) * rad(85) end })
      end
      for s = -1, 1, 2 do
        local mx = s * G.main.x
        local topY = G.main.pod and (d.wing.y - 0.4) or ((math.abs(G.main.x) > w * 0.6) and (d.wing.y - 0.4) or (y0 - h * 0.35))
        local mtop = V(mx, topY, G.main.z)
        gearLeg(mtop, mtop.Y - (-d.gearH + r), r, V(0, 0, 1), -s * rad(88), false, G.main.bogie, fixed)
        if not fixed then
          local hp = V(mx - s * 0.4, topY - 0.1, G.main.z)
          box(V(2.6, 0.12, 3.6), CF(mx - s * 1.6, topY - 0.15, G.main.z), skin, MAT.Metal, "h",
            { hp = hp, ax = V(0, 0, 1), f = function(c) return s * math.min(1, (c.gear or 1) * 4) * rad(85) end })
        end
      end
      if G.hook then   -- 尾钩
        local hp = V(0, y0 - h * 0.4, G.hook)
        box(V(0.35, 0.35, 5.5), CF(0, y0 - h * 0.42, G.hook + 2.75), STEEL, MAT.Metal, "h", { hp = hp, ax = V(1, 0, 0), f = function(c) return (c.hook or 0) * rad(55) end })
        box(V(1.4, 0.4, 0.4), CF(0, y0 - h * 0.42, G.hook + 5.6), RGB(220, 190, 60), MAT.Metal, "h", { hp = hp, ax = V(1, 0, 0), f = function(c) return (c.hook or 0) * rad(55) end })
      end
    end
    -- 弹舱门：主弹舱两扇（外侧铰链往下开），侧弹舱一扇
    local B = d.bays
    if B and B.main then
      local bm = B.main
      local by = y0 - h * 0.44
      local len = bm.z1 - bm.z0
      local zc = (bm.z0 + bm.z1) / 2
      local halves = bm.twin and { -bm.twin, bm.twin } or { 0 }
      for _, cx in ipairs(halves) do
        local hw = (bm.twin and bm.w * 0.5 or bm.w) / 2
        box(V(hw * 2 - 0.3, 0.3, len), CF(cx, by + 0.6, zc), DARK, MAT.SmoothPlastic)   -- 舱里（暗）
        for s = -1, 1, 2 do
          local hp = V(cx + s * hw, by, zc)
          box(V(hw, 0.16, len), CF(cx + s * hw / 2, by - 0.05, zc), skin, MAT.Metal, "h",
            { hp = hp, ax = V(0, 0, 1), f = function(c) return s * (c.bay or 0) * rad(100) end })
        end
      end
    end
    if B and B.sideR then
      local bs = B.sideR
      for s = -1, 1, 2 do
        local len = bs.z1 - bs.z0
        local zc = (bs.z0 + bs.z1) / 2
        local hp = V(s * (bs.x + bs.w / 2), y0 - h * 0.3, zc)
        box(V(bs.w, 0.15, len), CF(s * bs.x, y0 - h * 0.34, zc), skin, MAT.Metal, "h",
          { hp = hp, ax = V(0, 0, 1), f = function(c) return s * (d.sideArm and bayDoorC(c.bayS or 0) or (c.bayS or 0)) * rad(105) end })
      end
    end
    if d.gunPos then   -- 炮口
      box(V(0.6, 0.6, 1.6), CF(d.gunPos), DARK, MAT.SmoothPlastic)
    end
  end

  ---------------------------------------------------------------- 直升机

  local function heli()
    local R = d.rotor
    local style = d.style
    local helmet = (team == "atk") and RGB(200, 204, 196) or RGB(84, 92, 70)
    if style == "attackheli" then
      local tw = d.tw
      ball(V(tw, 5.8, 20), CF(0, 0, -2.5), skin)
      ball(V(tw * 0.82, 4.4, 10), CF(0, -0.6, -11), skin)
      box(V(tw * 0.9, 2.2, 14), CF(0, -1.8, -2), skin)
      -- 串列座舱：前座射手、后座飞行员（后座高一截）
      ball(V(tw * 0.78, 3.6, 5.2), CF(0, 1.4, -9.8), GLASS, MAT.Glass, "b", nil, 0.3)
      ball(V(tw * 0.82, 4.0, 5.6), CF(0, 2.6, -5.0), GLASS, MAT.Glass, "b", nil, 0.3)
      pilot(CF(0, 1.1, -9.6), helmet)
      pilot(CF(0, 2.3, -4.8), helmet)
      -- 发动机舱、红外抑制排气口
      for s = -1, 1, 2 do
        cylZ(9, 2.6, CF(s * (tw * 0.55 + 0.6), 2.6, 1.5), skin)
        box(V(1.6, 1.6, 2.2), CF(s * (tw * 0.55 + 1.0), 2.6, 6.8), DARK, MAT.SmoothPlastic)
      end
      box(V(tw * 0.7, 2.6, 8), CF(0, 2.9, -0.5), skin)   -- 主减速器整流罩
      -- 尾梁、垂尾、平尾
      local tz = 6
      cylZ(d.boom, 2.4, CF(0, 1.6, tz + d.boom / 2), skin)
      cylZ(4, 1.6, CF(0, 1.9, tz + d.boom + 1.5), skin)
      local T = d.tail or { hub = V(0, 3.0, tz + d.boom + 1.5) }   -- 共轴双旋翼（卡-52）没有尾桨：只画垂尾、平尾
      quad(V(0, 1.8, T.hub.Z - 3), V(0, 1.8, T.hub.Z + 2.5), V(0, T.hub.Y + 3.5, T.hub.Z + 1.2), V(0, T.hub.Y + 3.5, T.hub.Z - 1.4), 0.5, skin)
      quad(V(0, 1.4, T.hub.Z - 4), V(0, 1.4, T.hub.Z - 1), V(4.4, 1.4, T.hub.Z - 0.6), V(4.4, 1.4, T.hub.Z - 2.6), 0.35, skin)
      quad(V(0, 1.4, T.hub.Z - 4), V(0, 1.4, T.hub.Z - 1), V(-4.4, 1.4, T.hub.Z - 0.6), V(-4.4, 1.4, T.hub.Z - 2.6), 0.35, skin)
      if d.tail then rotor(T, "r", "spinT", "x") end
      -- 短翼
      local S = d.stub
      for s = -1, 1, 2 do
        local x0, x1 = s * (tw * 0.45), s * (S.x + S.span)
        quad(V(x0, S.y, S.z - 1.8), V(x0, S.y, S.z + 1.8), V(x1, S.y, S.z + 1.4), V(x1, S.y, S.z - 1.2), 0.5, skin)
      end
      -- 机头炮塔、光电转塔
      local gp = d.gunPos
      if gp then   -- 没有机炮的（虎式 UHT、OH-1）不画炮塔
        ball(V(1.8, 1.6, 1.8), CF(gp), DARK, MAT.Metal, "t", { piv = gp, yawOnly = true })
        cylZ(5, 0.35, CF(gp) * CF(0, -0.1, -2.6), DARK, MAT.Metal, "t", { piv = gp })
        cylZ(1.4, 0.7, CF(gp) * CF(0, -0.1, -0.9), DARK, MAT.Metal, "t", { piv = gp })
      end
      if d.tads then
        local tp = V(0, -0.6, -15.4)
        box(V(2.0, 1.6, 1.4), CF(tp), skinD, MAT.Metal, "t", { piv = tp, yawOnly = true })
        ball(V(1.1, 1.1, 0.4), CF(tp) * CF(-0.6, 0, -0.7), DARK, MAT.Glass, "t", { piv = tp })
        ball(V(1.1, 1.1, 0.4), CF(tp) * CF(0.6, 0, -0.7), DARK, MAT.Glass, "t", { piv = tp })
      else
        ball(V(1.5, 1.5, 1.5), CF(0, -1.8, -15.2), DARK, MAT.Glass, "t", { piv = V(0, -1.8, -15.2), yawOnly = true })
      end
      -- 固定起落架：两个主轮 + 尾轮
      for s = -1, 1, 2 do
        local top = V(s * 2.4, -2.6, -6)
        box(V(0.4, 2.5, 0.4), CF(top + V(s * 0.5, -1.0, 0)) * CFrame.Angles(0, 0, s * 0.35), STEEL, MAT.Metal)
        wheel(CF(s * 3.0, -d.gearH + 0.9, -6), 0.9, 0.6)
      end
      box(V(0.3, 1.6, 0.3), CF(0, 0.6, T.hub.Z - 2.5), STEEL, MAT.Metal)
      wheel(CF(0, -0.4, T.hub.Z - 2.5), 0.6, 0.35)
      if d.longbow then cylY(1.4, 3.0, CF(R.hub + V(0, 1.6, 0)), skinD, MAT.SmoothPlastic, "r", { hub = CF(R.hub), f = function() return 0 end }) end
      navLights({ tip = V(S.x + S.span + 0.2, S.y + 0.1, S.z - 0.6), tails = { V(0, T.hub.Y + 3.5, T.hub.Z + 1.3) },
        top = V(0, 4.45, 3.8), bottom = V(0, -2.75, -1.5), land = V(0, -2.4, -12.2) })   -- 短翼翼尖航行灯、垂尾顶白灯、主减速器后面 / 机腹防撞灯、机头下着陆灯
      cylY(R.hub.Y - 3.5, 0.9, CF(R.hub.X, (R.hub.Y + 3.5) / 2, R.hub.Z), STEEL, MAT.Metal)   -- 旋翼轴
      rotor(R, "r", "spin1", "y")
      if d.rotor2 then   -- 共轴双旋翼的上面那副（反着转）
        cylY(d.rotor2.hub.Y - R.hub.Y, 0.7, CF(R.hub.X, (R.hub.Y + d.rotor2.hub.Y) / 2, R.hub.Z), STEEL, MAT.Metal)
        rotor(d.rotor2, "r", "spin2", "y")
      end
    elseif style == "utility" then
      local Cb = d.cabin
      local cw, ch, cl = Cb.w, Cb.h, Cb.len
      box(V(cw, ch * 0.8, cl * 0.8), CF(0, 0, -1), skin)
      ball(V(cw * 1.02, ch * 1.0, cl * 0.9), CF(0, 0.2, -1), skin)
      ball(V(cw * 0.9, ch * 0.85, 10), CF(0, -0.3, -cl * 0.45), skin)
      ball(V(cw * 0.86, ch * 0.62, 6.5), CF(0, 0.9, -cl * 0.47), GLASS, MAT.Glass, "b", nil, 0.3)   -- 座舱窗
      pilot(CF(-1.4, 0.4, -cl * 0.42), helmet)
      pilot(CF(1.4, 0.4, -cl * 0.42), helmet)
      for s = -1, 1, 2 do   -- 顶上两台发动机
        cylZ(8.5, 2.2, CF(s * 1.5, ch * 0.55, 2), skin)
        box(V(1.0, 1.0, 1.4), CF(s * 2.4, ch * 0.55, 6.6), DARK, MAT.SmoothPlastic)
      end
      box(V(cw * 0.5, 1.8, 10), CF(0, ch * 0.5, -1), skin)
      -- 两侧滑门：落地时往后滑开
      for s = -1, 1, 2 do
        box(V(0.2, ch * 0.75, 5.6), CF(s * (cw / 2 + 0.15), -0.2, -3.2), skinD, MAT.Metal, "m",
          { f = function(c) return CF(0, 0, (c.door or 0) * 5.4) end })
        box(V(0.08, 1.4, 1.6), CF(s * (cw / 2 + 0.26), 0.8, -3.2), GLASS, MAT.Glass, "m", { f = function(c) return CF(0, 0, (c.door or 0) * 5.4) end })   -- 门上的窗
        -- 舱门机枪（没有舱门机枪的不画：直-9W / 9WA 的 AirDefs 没写 door——原来照样取 d.door.z，零件拼的直-9 一搭就报错；武器测试场每一型都摆出来才看到）
        if d.door then
          local gpz = d.door.z
          box(V(0.25, 0.25, 3.6), CF(s * (cw / 2 + 0.9), 0.4, gpz) * CFrame.Angles(0, s * rad(90), 0), DARK, MAT.Metal)
          box(V(0.4, 1.4, 0.4), CF(s * (cw / 2 + 0.5), -0.3, gpz), STEEL, MAT.Metal)
        end
      end
      local tz = cl * 0.35
      local T = d.tail
      cylZ(T.hub.Z - tz, 2.6, CF(0, 1.4, (T.hub.Z + tz) / 2), skin)
      quad(V(0, 1.6, T.hub.Z - 4), V(0, 1.6, T.hub.Z + 1.5), V(0, T.hub.Y + 2.8, T.hub.Z + 1.5), V(0, T.hub.Y + 2.8, T.hub.Z - 1.2), 0.5, skin)
      for s = -1, 1, 2 do   -- 全动平尾（跟着俯仰）
        local a = V(0, 1.2, T.hub.Z - 1.2)
        quad(a, V(0, 1.2, T.hub.Z + 1.2), V(s * 4.6, 1.2, T.hub.Z + 1.2), V(s * 4.6, 1.2, T.hub.Z - 1.0), 0.3, skin, MAT.Metal, "h",
          { hp = a, ax = V(s, 0, 0) * s, f = function(c) return -(c.pit or 0) * rad(10) end })
      end
      rotor(T, "r", "spinT", "x")
      for s = -1, 1, 2 do
        box(V(0.4, 2.4, 0.4), CF(s * 3.0, -ch / 2 - 1.0, -7), STEEL, MAT.Metal)
        wheel(CF(s * 3.2, -d.gearH + 0.95, -7), 0.95, 0.7)
      end
      wheel(CF(0, -1.4, T.hub.Z - 6), 0.6, 0.4)
      -- 外挂架短翼（挂了东西才有；原模型没有短翼，这个照旧拼）
      TAG = "store"
      local UF = imp and UTILFIX[imp.key]
      for i, s in ipairs(d.st or {}) do
        if load and load[i] and not (UF and UF.own) then
          local sd = (s.pos.X >= 0) and 1 or -1
          local x = UF and UF.side and (UF.side + 2.2) or (cw / 2 + 2.2)   -- 内沿贴着机身侧面（往里伸 0.1）
          local p = box(V(4.6, 0.4, 2.6), CF(sd * x, s.pos.Y + 0.6, s.pos.Z + (UF and UF.dz or 0)), skinD)
          table.insert(M.pylons, p)
        end
      end
      TAG = nil
      navLights({ tip = V(cw / 2 + 0.15, ch * 0.42, -3), tails = { V(0, T.hub.Y + 2.9, T.hub.Z + 1.2) },
        top = V(0, ch * 0.5 + 1.25, 4.5), bottom = V(0, -ch / 2 - 0.2, -2), land = V(0, -ch / 2 - 0.15, -cl * 0.38) })   -- 座舱两侧航行灯、垂尾顶白灯、发动机后面 / 机腹防撞灯
      cylY(R.hub.Y - ch * 0.6, 0.9, CF(R.hub.X, (R.hub.Y + ch * 0.6) / 2, R.hub.Z), STEEL, MAT.Metal)
      rotor(R, "r", "spin1", "y")
    elseif style == "chinook" then
      local Cb = d.cabin
      local cw, ch = Cb.w, Cb.h
      box(V(cw, ch * 0.86, 38), CF(0, 0, 0), skin)
      ball(V(cw * 1.02, ch * 1.0, 40), CF(0, 0.3, 0), skin)
      ball(V(cw * 0.94, ch * 0.9, 10), CF(0, -0.1, -19.5), skin)
      ball(V(cw * 0.86, ch * 0.5, 6), CF(0, 1.6, -20.5), GLASS, MAT.Glass, "b", nil, 0.3)
      pilot(CF(-1.6, 1.0, -20), helmet)
      pilot(CF(1.6, 1.0, -20), helmet)
      box(V(cw * 0.6, 4, 7), CF(0, ch * 0.5, -15.5), skin)   -- 前塔
      box(V(cw * 0.7, 7.5, 12), CF(0, ch * 0.5 + 2, 15), skin)   -- 后塔（高）
      for s = -1, 1, 2 do
        cylZ(7.5, 2.6, CF(s * (cw * 0.5 + 0.8), ch * 0.4 + 1.5, 16), skin)   -- 发动机
        box(V(1.6, ch * 0.32, 30), CF(s * (cw / 2 + 0.7), -ch * 0.34, -1), skinD)   -- 侧面油箱整流罩
        for _, z in ipairs({ -11, 10 }) do
          box(V(0.45, 2.2, 0.45), CF(s * 3.6, -ch / 2 - 0.6, z), STEEL, MAT.Metal)
          wheel(CF(s * 3.8, -d.gearH + 1.0, z), 1.0, 0.75)
        end
      end
      -- 后跳板：落地放下
      local hp = V(0, -ch / 2 + 0.3, 19.2)
      box(V(cw * 0.86, 5.6, 0.45), CF(0, -ch / 2 + 0.3 + 2.8, 19.2), skinD, MAT.Metal, "h", { hp = hp, ax = V(1, 0, 0), f = function(c) return (c.ramp or 0) * rad(78) end })
      navLights({ tip = V(cw / 2 + 1.6, -ch * 0.3, -1), tails = { V(0, ch * 0.5 + 5.9, 21.2) },
        top = V(0, ch * 0.5 + 6.1, 13), bottom = V(0, -ch / 2 - 0.2, 0), land = V(0, -ch / 2 - 0.15, -18) })   -- 侧面油箱整流罩航行灯、后塔顶白灯和防撞灯、机腹防撞灯
      rotor(R, "r", "spin1", "y")
      rotor(d.rotor2, "r", "spin2", "y")
    end
  end

  if d.kind == "heli" then heli() else jet() end
  buildStores()
  -- 减速伞（机型表的 chute = { z、y 伞绳固定在哪, r 伞衣半径, len 伞绳多长 }：F-117A——没有襟翼、没有减速板，真机每次落地都放伞，
  --   黑色环缝伞、直径 5.5 米，伞舱在两片垂尾根中间）。c.chute 0～1（Fly.lua）：伞衣顺着伞绳往后放出去、到头张满，在尾流里轻轻晃；
  --   零件拼的（原模型里没有伞）：伞衣两层压扁的球、8 根伞绳
  if d.chute then
    local C = d.chute
    local t0 = TAG
    TAG = "chute"
    local at = V(0, C.y or 1.5, C.z)
    local R, Ln = C.r or 7.5, C.len or 32
    local function sway(c)
      local k = math.clamp(c.chute or 0, 0, 1)
      local t = os.clock()
      return CF(at) * CFrame.Angles(math.sin(t * 2.3) * 0.035 - 0.09, math.sin(t * 1.7 + 1) * 0.05, 0) * CF(0, 0, Ln * (k - 1)) * CF(-at)
    end
    local function on(c) return (c.chute or 0) > 0.05 end
    local function full(c) return (c.chute or 0) > 0.9 end
    for _, it in ipairs({
      ball(V(R * 2, R * 2, R * 0.9), CF(at + V(0, 0, Ln)), RGB(24, 24, 26), MAT.Fabric, "m", { f = sway, vis = on }),
      ball(V(R * 1.5, R * 1.5, R * 0.5), CF(at + V(0, 0, Ln - R * 0.32)), RGB(12, 12, 13), MAT.Fabric, "m", { f = sway, vis = on }),   -- 伞口里面
    }) do it.p.CastShadow = false end
    for i = 0, 7 do
      local a = i / 8 * math.pi * 2
      local rim = at + V(math.cos(a) * R * 0.95, math.sin(a) * R * 0.95, Ln - R * 0.18)
      local it = add(newPart(m, V((rim - at).Magnitude, 0.09, 0.09), RGB(206, 206, 196), MAT.Fabric, CYL), CFrame.lookAt((at + rim) / 2, rim) * ALONG_Z, "m",
        { f = sway, vis = full })
      it.p.CastShadow = false
    end
    TAG = t0
  end
  -- 原模型的活动部件：绕铰链转（S.a → S.b，模型坐标；cc0 是这块不转时的样子）
  local function addSurf(mp, cc0, S, I, O, g)
    if S.k == "gdoor" then   -- 起落架舱门、轮舱：不转，收到一半藏起来
      add(mp, cc0, "b", { vis = function(c) return (c.gear or 1) > 0.5 end })
      return
    end
    if S.k == "kf" then   -- 原模型动画里的部件（F-22A 的起落架、舱门、侧弹舱门和发射架）：按操纵量在动画的关键帧之间插值
      --   每帧 { dx, dy, dz, qx, qy, qz, qw }：绕支点 p 转 q、支点挪 d；ch 是 gear（0 收起～1 放下）或 bayS（0 关～1 开）
      local K = {}
      for i, k in ipairs(S.key) do K[i] = CFrame.new(k[1], k[2], k[3], k[4], k[5], k[6], k[7]) end
      local P = V(S.p[1], S.p[2], S.p[3]) + O
      local PC, PCi = CF(P), CF(-P)
      local n, ch, def = #K, S.ch, (S.ch == "gear") and 1 or 0
      local lastU, lastC = nil, nil
      local steerP = S.st and P or nil   -- 前起落架（sf_gear.py 的 st）：放下着地时跟着方向舵绕支柱转
      add(mp, cc0, "m", { kf = S.ch, f = function(c)
        local u = math.clamp(c[ch] or def, 0, 1)
        if u ~= lastU then   -- 操纵量没变就不重算（飞行中起落架一直收着）
          local x = u * (n - 1) + 1
          local i = math.min(n - 1, math.floor(x))
          lastU, lastC = u, PC * K[i]:Lerp(K[i + 1], x - i) * PCi
        end
        if steerP and u > 0.999 and (c.steer or 0) ~= 0 then return lastC * CF(steerP) * CFrame.Angles(0, -(c.steer or 0), 0) * CF(-steerP) end
        return lastC
      end, vis = S.hu and function(c) return (c.gear or 1) > ((S.hu < 1) and S.hu or 0.002) end or nil })
      -- hu：两套起落架网格的放下那套，gear 低于 hu 就藏起来（腿收到位以后关门那段藏掉，舱太浅的地方蒙皮盖不住；舱门收到底换成关好的门板 GearUp）
      return
    end
    if S.k == "noz" then   -- 原模型的喷口外筒：推力矢量偏转（借这个模型的、本身没有推力矢量的型号不偏：苏-27 借苏-35S 的模型）
      local f = d.tvc and nozVec(S, O) or function() return CF() end
      M.nozF = M.nozF or {}
      M.nozF[g or ""] = f
      add(mp, cc0, "m", { f = f })
      return
    end
    if S.k == "pet" then   -- 原模型喷口的调节片：跟着喷口偏，再绕自己前沿的铰链开合（慢车微张、军推收拢、加力张开；r0 是模型画出来那一刻的开度）
      local hp, ax = V(S.p[1], S.p[2], S.p[3]) + O, V(S.a[1], S.a[2], S.a[3]).Unit
      local H, Hi = CF(hp), CF(-hp)
      local sg, A, r0, nz = S.sg or 1, rad(S.A or 10), S.r0 or 0.3, S.n
      add(mp, cc0, "m", { f = function(c)
        local nf = M.nozF and M.nozF[nz]
        local base = nf and nf(c) or CF()
        return base * H * CFrame.fromAxisAngle(ax, sg * (tvcOpen(c.nozzlePower or c.thr or 0) - r0) * A) * Hi
      end })
      return
    end
    local f = SURF_F[S.k]
    local a, b = V(S.a[1], S.a[2], S.a[3]) + O, V(S.b[1], S.b[2], S.b[3]) + O
    if not f or (b - a).Magnitude < 1e-4 then add(mp, cc0, "b") return end
    local sg, s, A = S.sg or 1, S.s or 0, S.A or 0
    local ex = { hp = a, ax = (b - a).Unit, f = function(c) return sg * f(c, s, A) end }
    if S.k == "gear" then ex.vis = function(c) return (c.gear or 1) > 0.03 end end   -- 收到底就藏起来（收进去的部分别从蒙皮里穿出来）
    if S.k == "gear" and (S.s or 0) == 0 then ex.steer = true end   -- 前起落架（中间那根）：地上滑行时跟着方向舵左右转
    if S.k == "canopy" then ex.canopy = true end   -- 弹射时抛掉
    if S.fold then ex.fold = S.fold end   -- 歼-15 折叠外翼上的：跟着外翼折
    if S.tip then   -- 平尾外段上的：跟着平尾外段的铰链折
      local F = I.fold and I.fold.Tip
      if F then ex.fh, ex.fold = { x = F.x, y = F.y + O.Y, A = F.A }, S.tip end
    end
    add(mp, cc0, "h", ex)
  end
  if imp then
    -- 蒙皮换成原模型：零件拼的只留挂架和弹、灯、加力火焰，模型没带起落架的固定翼留零件拼的起落架
    local keepGear = d.kind == "jet" and (not imp.info.gear or imp.noGear)
    local pit = imp.info.pit   -- 原模型座舱里飞行员头的位置（一个座位一个）
    local n = 0
    for i = 1, #items do
      local it = items[i]
      local t = it.tag
      if it.kind == "ab" or t == "lamp" or t == "store" or t == "tvc" or t == "eng" or t == "chute" or (t == "gear" and keepGear) or (t == "pilot" and pit and pit[it.seat]) then
        if t == "pilot" then   -- 挪进原模型的座舱：眼位往下 0.3 格、往后 0.3 格是零件拼的那个参考点（头的中心偏下）
          local e = pit[it.seat]
          local mv = CF(V(e[1], e[2] - 0.3, e[3] + 0.3) + imp.O) * it.ref:Inverse()
          it.cf0 = mv * it.cf0
          if it.neck then it.neck = mv * it.neck end
        end
        n += 1
        items[n] = it
      else
        it.p:Destroy()
      end
    end
    for i = #items, n + 1, -1 do items[i] = nil end
    M.blades, M.discs = {}, {}
    M.impDisc = {}   -- 给导入的主桨补的桨盘（一根主轴一片）
    local I, O = imp.info, imp.O
    wingOf = {}
    for name, p in pairs(I.parts) do
      local src = imp.folder:FindFirstChild((imp.pre or ("A_" .. imp.key .. "__")) .. name)
      if src and src:IsA("BasePart") then
        local mp = Tint.fix(src:Clone(), src)
        mp.Anchored, mp.CanCollide, mp.CanQuery, mp.CanTouch = true, false, false, false
        mp.Size = V(p.s[1], p.s[2], p.s[3])
        local okT, tid = pcall(function() return mp.TextureID end)   -- 不是 MeshPart 的没有这个属性
        local bare = not mp:FindFirstChildOfClass("SurfaceAppearance") and (not okT or (tid or "") == "")
        if imp.wear and not bare then   -- 借别的飞机外形的：换上自己的涂装贴图（同一份网格、同一套贴图坐标）
          for _, sa in ipairs(mp:GetChildren()) do if sa:IsA("SurfaceAppearance") then sa:Destroy() end end
          local sa = imp.wear:Clone()
          sa.Name = "SurfaceAppearance"
          sa.Parent = mp
          mp.Material = SKINM
        elseif imp.plain then   -- 拿美军机代的：去掉原机涂装（国籍标志、舷号在底色贴图里），按我方蒙皮色
          for _, sa in ipairs(mp:GetChildren()) do if sa:IsA("SurfaceAppearance") then sa:Destroy() end end
          pcall(function() mp.TextureID = "" end)
          if not p.a then mp.Color, mp.Material = skin, SKINM end
        elseif p.col and bare then   -- 原模型这块本来就没贴图：照原材质颜色（Studio 导入不一定带过来）
          mp.Color = RGB(p.col[1], p.col[2], p.col[3])
          mp.Material = p.a and MAT.SmoothPlastic or SKINM
          if p.a then mp.Transparency = 1 - p.a end
        elseif not p.a and mp.Transparency < 0.1 and mp.Material ~= MAT.Neon and mp.Material ~= MAT.Glass then
          mp.Material = SKINM   -- 有贴图的：导入器给的塑料换成半哑光的蒙皮漆（自带粗糙度贴图的照它自己的）
        end
        local gl = I.glow and I.glow[name]
        if gl then   -- 自己发光的灯带（歼-20 机头两侧、两片垂尾上的绿色电致发光编队灯，tools/models/airpaint.py）：去掉贴图，Neon
          for _, sa in ipairs(mp:GetChildren()) do if sa:IsA("SurfaceAppearance") then sa:Destroy() end end
          pcall(function() mp.TextureID = "" end)
          mp.Color, mp.Material, mp.CastShadow = RGB(gl[1], gl[2], gl[3]), MAT.Neon, false
        end
        mp.Parent = m
        if p.w then wingOf[mp] = p.w end   -- 外翼上的块（tools/models/wingcut.py 切出来的）：断翼时藏掉、掉下去
        local c = V(p.c[1], p.c[2], p.c[3]) + O
        local cc0 = CF(c) * TURN   -- 这块在机体坐标里的样子（补回导入时转掉的半圈）
        local g = p.g
        local S = I.surf and I.surf[g]
        if imp.noGear and (g == "Gear" or (S and (S.k == "gear" or S.k == "gdoor"))) then   -- 不是真起落架（见 NOGEAR）：当蒙皮一直画
          add(mp, cc0, "b")
        elseif S then   -- 活动部件（舵面、弹舱门、座舱盖、起落架支柱）：绕原模型上切出来的铰链转
          addSurf(mp, cc0, S, I, O, g)
        elseif g == "GearUp" then   -- 两套起落架网格（tools/models/sf_gear.py）：收起后关好的门板，收到底才画
          add(mp, cc0, "b", { vis = function(cc) return (cc.gear or 1) <= 0.002 end })
        elseif g == "GearX" then   -- 舱里的作动筒、铰链座：收到底藏起来（关好的门板盖住）
          add(mp, cc0, "b", { vis = function(cc) return (cc.gear or 1) > 0.002 end })
        elseif g == "GearB" then   -- 前起落架往后拉的撑杆（真机收的时候折起来）：起落架一动就藏起来
          add(mp, cc0, "b", { vis = function(cc) return (cc.gear or 1) >= 0.98 end })
        elseif g == "Gear" then   -- 起落架：收起时藏起来
          add(mp, cc0, "b", { vis = function(cc) return (cc.gear or 1) > 0.5 end })
        elseif g == "Rotor" or g == "Rotor2" or g == "TRotor" then
          local R = I[string.lower(g)]
          local R0 = (g == "Rotor" and d.rotor) or (g == "Rotor2" and d.rotor2) or nil
          local hub = CF(V(R.p[1], R.p[2], R.p[3]) + O) * axisY(V(R.a[1], R.a[2], R.a[3]).Unit)
          local spinKey = (g == "Rotor" and "spin1") or (g == "Rotor2" and "spin2") or "spinT"
          local dir = R0 and R0.dir or 1
          local tilt = (g ~= "TRotor") and tiltDisk(d, spinKey) or nil
          local it = add(mp, hub:Inverse() * cc0, "r", { hub = hub, f = function(cc) return (cc[spinKey] or 0) * dir end, tilt = tilt })
          local bl = BLUR[string.gsub(imp.key, "_v%d+$", "")]   -- 按不带版本号的键查（同一个模型的各版本块名一样）
          if R0 and not M.impDisc[g] and not bl then
            -- 导入的主桨一般只有桨叶、没有转起来那一圈模糊的盘：一根主轴补一片（顺着原模型的桨轴，跟着桨盘一起倾；
            --   12-21 接 codex 的飞机更新——原来导入的直升机转快了只是桨叶变虚，没有桨盘）
            local span = R0.r * 2
            local dp = newPart(m, V(0.065, span, span), RGB(68, 71, 73), MAT.Glass, CYL, 1)
            dp.Name, dp.CastShadow = "RotorBlur", false
            M.impDisc[g] = add(dp, UPRIGHT, "r", { hub = hub, f = function() return 0 end, tilt = tilt })
            table.insert(M.discs, M.impDisc[g])
          end
          if bl and bl[name] then
            mp.CastShadow = false
            mp.Transparency = 1
            table.insert(M.discs, it)
          else
            table.insert(M.blades, it)
          end
        elseif (g == "Prop" or g == "PropHub") and I.prop then
          -- 推进式螺旋桨（用户 11-26「螺旋桨建模位置歪了 且发动机不会动」：原模型的桨叶、桨毂整流罩烘在机身网格里，一动不动；
          --   tools/models/propsplit.py 按连通块拆出来）：绕原模型的桨轴转（c.spinP，Fly.lua 按发动机转速算）；桨叶转快了变虚（下面 pblades）
          local R = I.prop
          local hub = CF(V(R.p[1], R.p[2], R.p[3]) + O) * axisY(V(R.a[1], R.a[2], R.a[3]).Unit)
          local it = add(mp, hub:Inverse() * cc0, "r", { hub = hub, f = function(cc) return cc.spinP or 0 end })
          if g == "Prop" then
            if imp.plain then mp.Color, mp.Material = RGB(58, 60, 62), MAT.SmoothPlastic end   -- 换涂装的（攻击-2）：桨叶照旧深灰，别刷成机身色
            M.pblades = M.pblades or {}
            table.insert(M.pblades, it)
          end
        elseif g == "Gun" or g == "GunY" then   -- 机头炮塔（阿帕奇、眼镜蛇、米-24、米-28N：tools/models/air2glb.py、sf_air.py 从原模型里拆出来的）：跟着瞄准转——炮绕耳轴方位 + 俯仰，炮塔座只转方位
          local G0 = I[string.lower(g)] or I.gun
          local piv = G0 and (V(G0.p[1], G0.p[2], G0.p[3]) + O) or c
          add(mp, cc0, "t", { piv = piv, yawOnly = g == "GunY" })
          if g == "Gun" then M.gunPiv = piv end   -- Fly.lua 按原模型的耳轴位置算炮塔的方位、俯仰（AirDefs 的 gunPos 是零件拼的模型的）
        elseif g == "FoldR" or g == "FoldL" then   -- 舰载机折叠的外翼：绕原模型的铰链（M.foldH）
          add(mp, cc0, "f", { fold = (g == "FoldR") and 1 or -1 })
        elseif g == "Pit" or g == "PitHud" then   -- 原模型自带的座舱（F-16）、原模型的平显：跟着机身；座舱视角里 Interior 按 pit 认（座舱不藏，平显换成会动的）
          add(mp, cc0, "b", { pit = g })
        elseif g == "TipR" or g == "TipL" then   -- 平尾外段：自己的铰链
          local F = I.fold and I.fold.Tip
          add(mp, cc0, "f", { fold = (g == "TipR") and 1 or -1, fh = F and { x = F.x, y = F.y + O.Y, A = F.A } or nil })
        else
          add(mp, cc0, "b")
        end
      end
    end
    if I.prop and M.pblades then   -- 螺旋桨转快了的桨盘：桨尖那么大的一圈很淡的模糊（同直升机的桨盘）
      local R = I.prop
      local hub = CF(V(R.p[1], R.p[2], R.p[3]) + O) * axisY(V(R.a[1], R.a[2], R.a[3]).Unit)
      local disc = add(newPart(m, V(0.08, (R.r or 2.5) * 2.02, (R.r or 2.5) * 2.02), RGB(40, 42, 44), MAT.Glass, CYL, 1), UPRIGHT, "r", { hub = hub, f = function() return 0 end })
      disc.p.CastShadow = false
      M.pdiscs = { disc }
    end
    -- 原模型缺的零件（用户 11-29「直升机挂载位置有问题」）：AH-1S 的原模型只有左边（−X）一根短翼，右边没有——右边的发射架挂在半空；
    --   照左边那根（tools/models/heli_pylons.py 在 models/air/ah1s.glb 上量的：x −3.56～−0.81、高 3.9、前后 −5.88～−5.38；这个模型的机身中线在 x = +0.5）
    --   镜像补一根（元数据坐标，颜色是原贴图的平均色）
    for _, f in ipairs(IMPFIX[imp.key] or {}) do
      box(V(f.s[1], f.s[2], f.s[3]), CF(V(f.c[1], f.c[2], f.c[3]) + O), RGB(f.col[1], f.col[2], f.col[3]), MAT.SmoothPlastic, "b")
    end
    -- 按型号补的（借别的型号原模型、多了点东西的；12-01 MH-60L DAP 左边短翼下的 M230 炮舱、炮管）：AirDefs 的 addParts，元数据坐标
    for _, f in ipairs(d.addParts or {}) do
      box(V(f.s[1], f.s[2], f.s[3]), CF(V(f.c[1], f.c[2], f.c[3]) + O), RGB(f.col[1], f.col[2], f.col[3]), MAT.Metal, "b")
    end
    for _, w in ipairs(I.wells or {}) do
      local wp = newPart(m, V(math.max(w.s[1] - 0.1, 0.1), math.max(w.s[2], 0.1), math.max(w.s[3] - 0.1, 0.1)), DARK, MAT.SmoothPlastic)
      wp.CastShadow = false
      add(wp, CF(V(w.c[1], w.c[2], w.c[3]) + O), "b")
    end
    -- 贴在蒙皮上的发光灯带（歼-16 的绿色编队灯：模型里没有，tools/models/airpaint.py 在模型表面量出来的位置）：薄薄一条 Neon
    for _, s in ipairs(I.strips or {}) do
      local n, dd = V(s.n[1], s.n[2], s.n[3]).Unit, V(s.d[1], s.d[2], s.d[3]).Unit
      local c = V(s.c[1], s.c[2], s.c[3]) + O + n * 0.03
      local sp = newPart(m, V(s.w, 0.05, s.l), RGB(s.col[1], s.col[2], s.col[3]), MAT.Neon)
      sp.CastShadow = false
      add(sp, CFrame.lookAt(c, c + dd, n), "b")
    end
    -- 发动机堵头（H-6、A-10：模型没做风扇、离远了喷管里的零件被 Roblox 减面减掉，从后往前看是空的）：喷口往里一点一块深色圆盘
    for _, pl in ipairs(I.plugs or {}) do
      local ax = V(pl.a[1], pl.a[2], pl.a[3]).Unit
      local c = V(pl.c[1], pl.c[2], pl.c[3]) + O
      local disc = newPart(m, V(0.12, pl.r * 2, pl.r * 2), RGB(24, 24, 26), MAT.SmoothPlastic, CYL)
      disc.CastShadow = false
      add(disc, CFrame.lookAt(c, c + ax) * CFrame.Angles(0, math.pi / 2, 0), "b")   -- 圆柱的轴是 X：转到顺着喷口
    end
    local F = I.fold and I.fold.Fold
    if F then M.foldH = { x = F.x, y = F.y + O.Y, A = F.A } end
    M.imported = imp.key
  end

  -- 断翼（用户 11-25「飞机如果断了机翼 那机翼应该要能掉下去」「机翼应该会消失才对」）：每块零件记它在哪边外翼上（it.wing = "L" / "R"）——
  --   原模型按 wingcut.py 切的（元数据 w）；挂在外翼下的弹、挂架、翼尖灯，零件拼的飞机的机翼零件按位置（翼展一半以外）
  do
    local wc = imp and imp.info.wcut
    local xr = (wc and wc.x) or ((not imp) and (d.W or 20) * 0.25) or nil
    M.wcut = wc
    M.wingX = xr
    for _, it in ipairs(items) do
      local w = wingOf and wingOf[it.p]
      if w then
        it.wing = w
      elseif xr and it.tag ~= "pilot" and it.kind ~= "ab" and it.cf0 then
        local x = it.cf0.Position.X
        if math.abs(x) > xr + 0.2 and (not imp or it.tag == "store" or it.tag == "lamp" or it.st or it.lamp) then it.wing = (x < 0) and "L" or "R" end
      end
    end
  end

  -- 血条、名字挂的点（机顶）
  local anchor = Instance.new("Part")
  anchor.Size, anchor.Transparency, anchor.Anchored = V(0.2, 0.2, 0.2), 1, true
  anchor.CanCollide, anchor.CanQuery, anchor.CanTouch = false, false, false
  anchor.Parent = m
  M.anchor = anchor
  M.plist, M.clist = {}, {}
  for i, it in ipairs(items) do M.plist[i] = it.p end
  M.n = #items
  M.blur = -1
  M.storeStr = nil
  return M
end

---------------------------------------------------------------- 挂的弹：打掉一枚藏一枚

function AM.setStores(M, str)
  if M.storeStr == str then return end
  M.storeStr = str
  for i, list in pairs(M.stores) do
    local n = str and (string.byte(str, i) or 48) - 48 or 99
    for _, it in ipairs(list) do it.gone = it.k > n end
  end
  M.bayVis = nil
end

---------------------------------------------------------------- 每帧：摆零件

local function foldCF(M, side, c)
  local d = M.def
  local H = M.foldH   -- 原模型：照原模型的铰链和折起的角度
  if H then return CF(side * H.x, H.y, 0) * CFrame.Angles(0, 0, side * (c.fold or 0) * H.A) * CF(-side * H.x, -H.y, 0) end
  local hx = side * d.fold
  local y = d.wing.y
  return CF(hx, y, 0) * CFrame.Angles(0, 0, side * (c.fold or 0) * rad(100)) * CF(-hx, -y, 0)
end

function AM.pose(M, cf, c, now, world)
  local plist, clist = M.plist, M.clist
  local cam = workspace.CurrentCamera
  local camD = cam and (cf.Position - cam.CFrame.Position).Magnitude or math.huge
  M.near = (world == nil) and cam ~= nil and camD < 700   -- 热浪只画近处的（挂载编辑器里不画）
  M.mid = (world == nil) and cam ~= nil and camD < 4000   -- 老发动机的烟：远一点也拖
  local fold = { [1] = nil, [-1] = nil }
  if M.def.fold then fold[1], fold[-1] = foldCF(M, 1, c), foldCF(M, -1, c) end
  -- 零件拼的主桨叶的锥角（it.arm / it.leaf）：停着往下垂、转起来抬成浅锥、拉总距再抬一点
  local coning = (M.def.rotor and not M.imported) and Motion.coning(M.def, c) or nil
  -- 弹舱里的弹：舱门开了才看得见
  local bayOpen, baySOpen = (c.bay or 0) > 0.15, (c.bayS or 0) > 0.15
  local vis = (bayOpen and "1" or "0") .. (baySOpen and "1" or "0")
  local visChanged = M.bayVis ~= vis
  M.bayVis = vis
  for i, it in ipairs(M.items) do
    local k = it.kind
    local base = cf
    if it.fh then   -- 自己有铰链的折叠面（原模型歼-15 的平尾外段）
      local h, sd = it.fh, it.fold
      base = cf * CF(sd * h.x, h.y, 0) * CFrame.Angles(0, 0, sd * (c.fold or 0) * h.A) * CF(-sd * h.x, -h.y, 0)
    elseif it.fold then base = cf * fold[it.fold] end
    local out
    if k == "b" then
      if it.neck then out = cf * it.neck * CFrame.Angles(0, c.hy or 0, 0) * CFrame.Angles(c.hp or 0, 0, 0) * it.neck:Inverse() * it.cf0   -- 飞行员的头：c.hy 左右、c.hp 上下（Fly.lua 算）
      else out = cf * it.cf0 end
    elseif k == "f" then out = base * it.cf0
    elseif k == "h" then
      if it.steer then out = base * it.H * CFrame.fromAxisAngle(it.ax, it.f(c)) * CFrame.Angles(0, -(c.steer or 0), 0) * it.off   -- 前轮转向（c.steer 往右为正）
      else out = base * it.H * CFrame.fromAxisAngle(it.ax, it.f(c)) * it.off end
    elseif k == "m" then out = cf * it.f(c) * it.cf0
    elseif k == "r" then
      local hub = cf * it.hub
      if it.tilt then hub = hub * it.tilt(c) end
      out = hub * CFrame.Angles(0, it.f(c), 0) * ((it.arm and coning) and (it.arm * coning * it.leaf) or it.cf0)
    elseif k == "t" then
      local yaw = -rad(c.ty or 0)
      local piv = CF(it.piv)
      if it.yawOnly then out = cf * piv * CFrame.Angles(0, yaw, 0) * CF(-it.piv) * it.cf0
      else out = cf * piv * CFrame.Angles(0, yaw, 0) * CFrame.Angles(rad(c.gp or 0), 0, 0) * CF(-it.piv) * it.cf0 end
    elseif k == "ab" then   -- 尾焰：喷口里的热芯、加力火焰的光带，都跟着油门；推力矢量喷口跟着出口偏
      local t = c.thr or 0
      local b0 = it.vec and (it.vec(c) * it.base) or it.base
      local ab = (t > 100) and math.min(1, (t - 100) / 25) or 0
      local r = it.r
      local tr = 1
      if it.holder then   -- 火焰稳定器：开加力那一下烧白，之后橙红；不开加力是暗的金属色
        out = cf * it.cf0
        tr = 0
        local on = ab > 0.01
        if on and not it.on then it.onT = now or 0 end
        it.on = on
        local col
        if on then
          local k = math.clamp(((now or 0) - (it.onT or 0)) / 0.35, 0, 1)
          col = RGB(255, 246, 230):Lerp(RGB(255, 132, 60), k):Lerp(RGB(255, 180, 110), 0.15 + 0.15 * math.sin((now or 0) * 31))
        else
          col = RGB(46, 44, 42):Lerp(RGB(120, 52, 30), math.clamp((t - 60) / 40, 0, 1))   -- 军推：烧得暗红
        end
        if it.p.Color ~= col then it.p.Color = col end
      elseif it.core then
        out = cf * b0 * CF(0, 0, -0.25) * ALONG_Z   -- 凹进喷口一点：从侧面看不见，从后面看喷口里发亮
        if it.mild then   -- 涡扇：喷口里只有暗暗的橙红（排气温度低）
          tr = math.clamp(0.98 - t / 100 * 0.32, 0.62, 0.98)
          local col = RGB(110, 36, 18):Lerp(RGB(196, 84, 36), math.clamp(t / 100, 0, 1))
          if it.p.Color ~= col then it.p.Color = col end
        elseif not it.cold then
          -- 军推以下暗红 → 橙；开加力烧得发橙粉色（用户 11-24 夜给的战雷米格-29 截图：从后面看喷口里是亮的橙粉色）
          tr = (ab > 0) and (0.04 + (1 - ab) * 0.18) or math.clamp(0.95 - t / 100 * 0.55, 0.4, 0.95)
          -- 11-28 夜：开加力是白黄（战雷视频里歼-8II 从后面看喷口里接近过曝的白黄；原来偏粉）
          local col = (ab > 0) and RGB(255, 170, 92):Lerp(RGB(255, 232, 178), math.min(1, ab * 1.4)) or RGB(150, 40, 20):Lerp(RGB(255, 118, 42), math.clamp(t / 100, 0, 1))
          if it.p.Color ~= col then it.p.Color = col end
        end
      elseif it.wall then   -- 喷口内壁（见上面建零件那段）：开加力烧成铜橙色，加力越大越亮；一闪一闪
        out = cf * b0 * CF(0, 0, -0.6) * ALONG_Z
        if ab > 0.01 then
          tr = 0.12 + (1 - ab) * 0.5
          local col = RGB(150, 58, 26):Lerp(RGB(196, 84, 36), ab):Lerp(RGB(210, 96, 40), 0.25 + 0.25 * math.sin((now or 0) * 23 + r))
          if it.p.Color ~= col then it.p.Color = col end
        end
      elseif it.aft then   -- 精细的后段模型：烧红的块、槽后面的火圈、喷口里的灯（见 aftAsset 那段说明）
        out = cf * it.cf0
        local A = it.aft
        local on = ab > 0.01
        if on and not A.on then A.onT = now or 0 end
        A.on = on
        local near = M.near == true
        -- 按档改（状态没变一个属性都不碰）：开着加力——加力 20 档、点着那一下 6 档、火光一跳一跳 4 档（近处才跳）；不开——油门每 5% 一档
        local key
        local fl, fk = 1, 1
        if on then
          fl = math.clamp(((now or 0) - (A.onT or 0)) / 0.35, 0, 1)
          local q = near and math.floor((math.sin((now or 0) * 29 + A.ph) + math.sin((now or 0) * 47 + A.ph * 1.7)) * 0.9 + 0.5) or 0   -- −2 ～ 2
          fk = 1 + q * 0.045
          key = math.floor(ab * 20 + 0.5) * 256 + math.floor(fl * 6 + 0.5) * 16 + (q + 2) * 2 + (near and 1 or 0)
        else
          key = -1 - math.floor(math.clamp((t - 55) / 45, 0, 1) * 9 + 0.5)
        end
        if key ~= A.key then
          A.key = key
          local lowQ = AM.lowQ()
          local Hh, Hc, Hl = A.hot.HolderGlow, A.hot.ConeGlow, A.hot.LinerGlow
          if on then
            if Hh then   -- 稳定器的槽：点着那一下烧白，之后黄白
              Hh.p.Transparency = 1 - Hh.a * math.min(1, (0.62 + 0.38 * ab) * fk)
              Hh.p.Color = RGB(255, 250, 240):Lerp(Hh.col, fl)
            end
            if Hc then
              Hc.p.Transparency = 1 - Hc.a * math.min(1, (0.5 + 0.5 * ab) * fk)
              Hc.p.Color = Hc.col
            end
            if Hl then Hl.p.Transparency = 1 - Hl.a * math.min(1, (0.3 + 0.7 * ab) * fk) end
          else
            if Hh then Hh.p.Transparency = 1 end
            if Hl then Hl.p.Transparency = 1 end
            if Hc then   -- 军推：尾锥一点暗红（涡扇更暗）
              local kq = math.clamp((t - 55) / 45, 0, 1) * (A.mild and 0.6 or 1)
              Hc.p.Transparency = 1 - 0.42 * kq
              Hc.p.Color = RGB(150, 50, 24)
            end
          end
          if A.light then
            local lon = on and near
            if A.light.Enabled ~= lon then A.light.Enabled = lon end
            if lon then A.light.Brightness = (1.4 + 3 * ab) * fk end
          end
          for _, rg in ipairs(A.rings or {}) do
            local ron = on and near and not lowQ
            if rg.pe.Enabled ~= ron then rg.pe.Enabled = ron end
            if ron then
              local rate = math.floor(rg.rate * (0.5 + 0.5 * ab) / 20 + 0.5) * 20
              if rg.rateNow ~= rate then
                rg.rateNow = rate
                rg.pe.Rate = rate
              end
            end
          end
        end
        tr = 1
      elseif it.haze then   -- 喷口正中的热浪：油门过三成才有、越大越多；离镜头远了、挂载编辑器里不放
        out = cf * b0 * CF(0, 0, it.hazeD * 0.15)
        local want = (M.near == true) and t > 30 and not AM.lowQ()   -- 发动机打坏、没油：Fly.lua 把油门当 0；画质低不放
        if it.haze.Enabled ~= want then it.haze.Enabled = want end
        if want then
          local rate = math.floor(18 + 30 * math.clamp((t - 30) / 95, 0, 1) + 0.5)
          if it.hazeRate ~= rate then
            it.hazeRate = rate
            it.haze.Rate = rate
          end
        end
        local S2 = it.smoke
        if S2 then   -- 老发动机冒烟（文件头 SMOKY）：军推附近最浓、慢车淡、开加力没了；四千格外不拖
          local abk = (t > 100) and math.min(1, (t - 100) / 25) or 0
          local k = (0.25 + 0.75 * math.clamp((t - 70) / 26, 0, 1)) * (1 - abk) * ((t > 20) and 1 or 0)
          local q = (M.mid and k > 0.04) and math.floor(k * 5 + 0.5) or 0
          if q ~= S2.q then
            S2.q = q
            for li, tr in ipairs(S2.tr) do
              local son = q > 0
              if tr.Enabled ~= son then tr.Enabled = son end
              if son then
                local a = ((li == 1) and 0.3 or 0.16) * S2.k * (q / 5)
                tr.Transparency = NumberSequence.new({ NK(0, 1), NK(0.02, 1 - a), NK(0.45, 1 - a * 0.55), NK(1, 1) })
              end
            end
          end
        end
      elseif it.plume2 then   -- 加力尾焰（见文件头「加力尾焰」）：空零件挂在喷口出口，参数按档改
        out = cf * b0 * CF(0, 0, 0.05)
        local P = it.plume2
        local on = ab > 0.02
        local dk = dayNow()
        local hk = math.clamp((cf.Position.Y / 2.8 - 1500) / 9000, 0, 1)   -- 高度（米，1 米 2.8 格，同 Fly.lua）：1500 米往上慢慢变
        local near = M.near == true
        local lowQ = AM.lowQ()
        -- 点着那一下（第七十三包）：加力点火的瞬间喷口「砰」地一团白光、火舌鼓一下，零点四五秒退回去（真机点加力的那一下）；
        --   火舌从短到长是油门的事：Fly.lua 的尾焰油门用的是发动机真实的状态（转速、加力点火延时、加力级慢慢推上去），不是油门杆
        -- 再点火（codex 12-19 的提交里的做法）：刚收了加力、喷口还烫着又推上去，那一下没有冷着点火亮（熄了不到 0.6 秒的按比例收，最少三成）
        if on and not P.wasOn then
          P.onT = now or 0
          P.spark = math.clamp(((now or 0) - (P.offT or -9)) / 0.6, 0.3, 1)
        elseif P.wasOn and not on then
          P.offT = now or 0
        end
        P.wasOn = on
        local flash = on and math.clamp(1 - ((now or 0) - (P.onT or -9)) / 0.45, 0, 1) * (P.spark or 1) or 0
        local fq = math.floor(flash * 4 + 0.5)
        local key = on and (math.floor(ab * 20 + 0.5) * 1024 + math.floor(dk * 4 + 0.5) * 128 + math.floor(hk * 4 + 0.5) * 8 + (near and 1 or 0) + (lowQ and 2 or 0) + fq * 21504) or -1
        if key ~= P.key then
          P.key = key
          plumePose(P, on, ab, dk, hk, near, lowQ, fq / 4)
        end
        -- 从后面看（追尾镜头就在后上方十来度）：按镜头和喷流轴线的夹角调焰盘、光带（rearApply）；出口零件 +Z 朝后，喷流方向 = −LookVector
        if on and near and P.rear then
          local camCF = workspace.CurrentCamera and workspace.CurrentCamera.CFrame
          local cz = 0
          if camCF then
            local toCam = camCF.Position - out.Position
            local dd = toCam.Magnitude
            if dd > 0.5 then cz = (toCam / dd):Dot(-out.LookVector) end
          end
          cz = math.floor(cz * 100 + 0.5) / 100   -- 一度上下一档：镜头不动的时候不改属性
          if cz ~= P.rk then
            P.rk = cz
            rearApply(P, cz)
          end
        elseif P.rear and P.rk ~= 0 then
          P.rk = 0
          for _, R in ipairs(P.rear) do if R.pe.Enabled then R.pe.Enabled = false end end
        end
        if on and near then   -- 近处：火舌长短抖一点（只挪尾巴那头的挂点）
          local fl = 1 + 0.05 * math.sin((now or 0) * 37 + P.D + (P.ph or 0)) + 0.03 * math.sin((now or 0) * 61 + (P.ph or 0) * 1.7)
          for _, name in ipairs(LAYERS) do
            local B = P.layers[name]
            if B.on then B.a1.Position = V(0, 0, B.vis * 1.1 * fl) end
          end
          if P.light and P.light.Enabled and P.lightB then   -- 火光跟着火舌一跳一跳（±两成）
            P.light.Brightness = P.lightB * (1 + 3 * (fl - 1))
          end
          -- 马赫环：每颗各闪各的（亮度 ±12%）、前后挪一点（±4% D），激波格子在抖；每台发动机相位不同（P.ph）
          --   点火前沿（codex 12-19 的提交 c1e1acb4：马赫环是喷流里的驻波，点着的那一下一道亮峰从喷口往后扫过去）：
          --   第 k 颗比前一颗晚 0.017 秒亮起来（0.05 秒渐显），前沿扫过的那一下比平时亮五成多、随即退回去；再点火（P.spark 小）亮得少
          local tnow = now or 0
          local ph = P.ph or 0
          local age = tnow - (P.onT or -9)
          local spark = P.spark or 1
          for k, dm in ipairs(P.dia) do
            if dm.on and dm.hl then
              local f = 0.88 + 0.12 * math.sin(tnow * 29 + k * 1.7 + ph) * math.sin(tnow * 13 + k + ph * 0.6)
              if age < 0.6 then   -- 点着以后零点几秒里才算（之后都是 1）
                local ak = age - 0.017 * (k - 1)
                local front = math.clamp(ak / 0.052, 0, 1)
                front = front * front * (3 - 2 * front)
                f = f * front * (1 + 0.57 * spark * math.exp(-math.max(ak, 0) * 18))
              end
              local dz = P.D * 0.04 * math.sin(tnow * 23 + k * 2.3 + ph)
              local z = dm.z + dz
              dm.a0.Position, dm.a1.Position = V(0, 0, z - dm.hl), V(0, 0, z + dm.hl)
              local a = math.min(1, dm.a * (dm.vk or 1) * f)
              dm.bm.Transparency = NumberSequence.new(1 - a)
              local C = dm.core
              if C then
                C.a0.Position, C.a1.Position = V(0, 0, z - dm.hl * 0.72), V(0, 0, z + dm.hl * 0.72)
                C.bm.Transparency = NumberSequence.new(1 - math.min(1, a * 1.15))
              end
            end
          end
        end
        tr = 1
      end
      if math.abs(it.p.Transparency - tr) > 0.01 then it.p.Transparency = tr end
    else out = cf * it.cf0 end
    clist[i] = out
    if it.vis then   -- 原模型的起落架：收起时藏起来
      local on = it.vis(c)
      if on ~= it.visOn then
        it.visOn = on
        it.p.Transparency = on and it.tr0 or 1
      end
    end
    if it.st and (visChanged or it.goneSeen ~= it.gone) then   -- 挂的弹：打掉的、弹舱关着的藏起来
      it.goneSeen = it.gone
      local hide = it.gone or (it.bayK == "bay" and not bayOpen) or (it.bayK == "bayS" and not baySOpen)
      it.p.Transparency = hide and 1 or it.tr0
    end
  end
  (world or workspace):BulkMoveTo(plist, clist, Enum.BulkMoveMode.FireCFrameChanged)
  -- 旋翼：越转越虚（Motion.blur 按转速分 48 档；12-21 接 codex 的飞机更新——原来过了 55% 一下从清清楚楚的桨叶切成半透明的玻璃片，
  --   起动、停车那十几秒看不出桨在加速）：慢的时候看得清往哪边转，快了桨叶淡下去、桨盘显出来。
  --   满转速时和原来一样：桨叶 0.72、桨盘 0.86（模型自带桨盘的那几型，桨盘的块在 M.discs 里、原来的透明度是 1）
  local blur = Motion.blur(c.rpm or 0, false)
  if blur ~= M.blur then
    M.blur = blur
    for _, it in ipairs(M.blades) do   -- 打掉藏起来的（tr0 = 1）照旧藏着
      local t0 = it.tr0 or 0
      it.p.Transparency = (t0 >= 1) and 1 or (t0 + (0.72 - t0) * blur)
    end
    for _, it in ipairs(M.discs) do it.p.Transparency = 1 - 0.14 * blur end
  end
  if M.pblades then   -- 原模型拆出来的螺旋桨：按螺旋桨自己的转速（c.rpmP，Fly.lua）变虚、出桨盘；机库里没开车（nil）就是清清楚楚的三片桨
    local pb = Motion.blur(c.rpmP or 0, true)
    if pb ~= M.pblur then
      M.pblur = pb
      for _, it in ipairs(M.pblades) do
        local t0 = it.tr0 or 0
        it.p.Transparency = (t0 >= 1) and 1 or (t0 + (0.68 - t0) * pb)
      end
      for _, it in ipairs(M.pdiscs or {}) do it.p.Transparency = 1 - 0.12 * pb end
    end
  end
  -- 灯：航行灯常亮；防撞灯一秒闪一下（机背、机腹错开半拍）；翼尖频闪双闪；着陆灯随起落架；被击毁 / 关灯（M.dark）全灭
  local gearDown = (c.gear or 0) > 0.6
  for _, it in ipairs(M.lamps) do
    local on = not M.dark and not it.wingGone   -- 断掉的那边翼尖灯跟着没了
    if on then
      if it.lamp == "beacon" then on = ((now + it.phase) % 1.0) < 0.12
      elseif it.lamp == "strobe" then local u = now % 1.3 on = u < 0.05 or (u > 0.16 and u < 0.21)
      elseif it.lamp == "land" then on = gearDown end
    end
    if it.on ~= on then
      it.on = on
      it.p.Transparency = on and 0 or (it.wingGone and 1 or 0.92)   -- 断掉那边的翼尖灯：整个没了
      if it.lamp ~= "land" then it.bb.Enabled = on end
      it.pl.Enabled = on
    end
  end
  M.anchor.CFrame = cf * CF(0, M.def.H * 0.7 + 2, 0)
end

---------------------------------------------------------------- 飞机动画第二批用（AirAnim.lua）：加跟着机体的零件、飞行员显隐、弹射、翼尖位置

-- 加一个跟着机体走的零件（翼尖涡流的拖尾架、凝结雾的发射点）：cf0 是机体坐标
function AM.attach(M, part, cf0)
  part.Parent = M.model
  local it = { p = part, cf0 = cf0, kind = "b", tr0 = part.Transparency }
  table.insert(M.items, it)
  M.plist[#M.items] = part
  M.n = #M.items
  return it
end

-- 飞行员显隐（座舱里没人时不画；弹射以后不再画）
function AM.setPilots(M, on)
  if M.ejected then on = false end
  if M.pilotsOn == on then return end
  M.pilotsOn = on
  for _, it in ipairs(M.items) do
    if it.tag == "pilot" then it.p.Transparency = on and it.tr0 or 1 end
  end
end

-- 机体坐标里第 seat 个座位的飞行员身子（没有座舱的返回 nil）
function AM.seatCF(M, seat)
  for _, it in ipairs(M.items) do
    if it.tag == "pilot" and it.seat == (seat or 1) and not it.neck then return it.cf0 end
  end
  return nil
end

-- 弹射：座舱盖、飞行员藏起来；返回座舱盖每块复制出来的零件和它现在的世界位置（AirAnim 让它们翻滚着飞走）
function AM.eject(M, cf)
  local caps = {}
  for i, it in ipairs(M.items) do
    if it.canopy and it.p.Transparency < 1 then
      local ok, q = pcall(function() return it.p:Clone() end)
      if ok and q then
        q.Anchored, q.CanCollide, q.CanQuery, q.CanTouch = true, false, false, false
        table.insert(caps, { p = q, cf = (M.clist and M.clist[i]) or (cf * it.cf0) })
      end
      it.p.Transparency = 1
      it.tr0 = 1
    end
  end
  M.ejected = true
  M.pilotsOn = nil
  AM.setPilots(M, false)
  return caps
end

-- 每台发动机的喷口出口（机体坐标，+z 朝机尾）和半径：发动机冒烟、起火从这里出来（WtAir.lua）。
--   原模型按它自己的喷口（ImportedAir 的 noz），零件拼的按 AirDefs 的 eng；都没有就机尾正中
function AM.nozzles(M)
  local d = M.def
  local out = {}
  if M.imp and M.imp.info.noz then
    local oy = M.imp.O.Y
    for _, nz in ipairs(M.imp.info.noz) do table.insert(out, { p = V(nz[1], nz[2] + oy, nz[3]), r = nz[4] or 0.6 }) end
  end
  if #out == 0 then
    for _, E in ipairs(d.eng or {}) do
      if E.x and E.z then table.insert(out, { p = V(E.x, E.y or 0, E.z), r = E.r or 0.6 }) end
    end
  end
  if #out == 0 then table.insert(out, { p = V(0, 0, (d.L or 20) * 0.4), r = 0.8 }) end
  return out
end

-- 断翼：side（"L" / "R"）那边外翼上的零件藏起来（原模型切出来的外翼块、挂在上面的弹和挂架、翼尖灯），断口补一块烧黑的截面；
--   返回藏掉的那些零件的复制品和它们现在的世界位置（WtAir.lua 让它们翻滚着掉下去）。再调一次同一边不重复
function AM.breakWing(M, side)
  M.wingGone = M.wingGone or {}
  if M.wingGone[side] then return {} end
  M.wingGone[side] = true
  local out = {}
  for i, it in ipairs(M.items) do
    if it.wing == side and not it.wingGone then
      it.wingGone = true
      it.trW = it.tr0
      if it.p.Transparency < 0.98 then
        local ok, q = pcall(function() return it.p:Clone() end)
        if ok and q then
          q.Anchored, q.CanCollide, q.CanQuery, q.CanTouch = true, false, false, false
          for _, ch in ipairs(q:GetChildren()) do
            if ch:IsA("Light") or ch:IsA("BillboardGui") or ch:IsA("Beam") or ch:IsA("Trail") or ch:IsA("ParticleEmitter") then ch:Destroy() end
          end
          table.insert(out, { p = q, cf = (M.clist and M.clist[i]) or it.p.CFrame })
        end
      end
      it.tr0 = 1
      it.p.Transparency = 1
      if it.bb then it.bb.Enabled = false end
      if it.pl then it.pl.Enabled = false end
    end
  end
  -- 断口：烧黑的一块截面（原模型按切面量的截面范围；零件拼的按翼根大概的厚度、弦长）
  local sx = (side == "L") and -1 or 1
  local wc = M.wcut and M.wcut[side]
  local O = (M.imp and M.imp.O) or V()
  local pos, size
  if wc and M.wcut.x then
    pos = V(sx * M.wcut.x, (wc[1] + wc[2]) / 2 + O.Y, (wc[3] + wc[4]) / 2)
    size = V(0.35, math.max(0.25, wc[2] - wc[1]), math.max(0.6, (wc[4] - wc[3]) * 0.85))
  elseif M.wingX then
    local w = M.def.wing or {}
    pos = V(sx * M.wingX, w.y or 0, (w.z0 and w.z1) and (w.z0 + w.z1) / 2 or 0)
    size = V(0.35, 0.6, math.max(1, (M.def.L or 20) * 0.22))
  end
  if pos then
    local stub = Instance.new("Part")
    stub.Name = "WingStub" .. side
    stub.Size = size
    stub.Color = RGB(34, 30, 28)
    stub.Material = MAT.CorrodedMetal
    stub.Anchored, stub.CanCollide, stub.CanQuery, stub.CanTouch = true, false, false, false
    stub.CastShadow = false
    local it = AM.attach(M, stub, CF(pos))
    it.stubOf = side
  end
  return out
end
-- 修好了（落地补给，Air.lua / WtAir.lua wtaRepair）：外翼回来，断口那块去掉
function AM.restoreWing(M, side)
  if not (M.wingGone and M.wingGone[side]) then return end
  M.wingGone[side] = nil
  for i = #M.items, 1, -1 do
    local it = M.items[i]
    if it.wing == side and it.wingGone then
      it.wingGone = nil
      it.tr0 = it.trW or 0
      it.p.Transparency = it.tr0
      it.visOn, it.goneSeen, it.on = nil, nil, nil   -- 下一帧按起落架、挂弹、灯的状态重新摆
      if it.pl then it.pl.Enabled = true end
    elseif it.stubOf == side then
      it.p:Destroy()
      table.remove(M.items, i)
    end
  end
  M.plist = {}
  for i, it in ipairs(M.items) do M.plist[i] = it.p end
  M.clist = {}
  M.n = #M.items
end

-- 左右翼尖后缘（机体坐标；翼尖涡流从这里拖出去）
function AM.tips(M)
  local d = M.def
  if M.imp and M.imp.info.tip then
    local t, oy = M.imp.info.tip, M.imp.O.Y
    return V(t[1], t[2] + oy, t[4]), V(-t[1], t[2] + oy, t[4])
  end
  local w = d.wing
  if not w or not w.xt then return nil end
  return V(w.xt, (w.y or 0), w.zt1 or 0), V(-w.xt, (w.y or 0), w.zt1 or 0)
end

return AM

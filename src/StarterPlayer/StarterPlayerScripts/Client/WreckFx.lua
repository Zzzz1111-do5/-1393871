--!native
--!optimize 2
-- Roblox全面大战场（客户端）——车被打爆（用户 11-25「载具爆炸效果不够猛画风不够战雷」；11-27「坦克爆炸照战雷做」「M3 上要丝滑」）：照真车殉爆的录像做，写实、不卡通
--   殉爆（服务器 Wt.lua destroy 的 why = "ammo"，View.lua 车变残骸那一帧调 G.wreckFx）：按车的编号从三种样子里挑一种（战雷 Drone Age：每次不一样，但所有人看到的一样）——
--     A「大火球」：白热闪光 → 翻滚的大火球（白热的芯、橙红的火）→ 裹着它往上翻的煤黑浓烟（蘑菇），一大把火星
--     B「座圈火柱」：火球小一点，一根火柱从炮塔座圈直冲上去
--     C「连爆」：两三下接连炸开（隔 0.15～0.3 秒，位置在车里错开）
--   之后：十来块真的钢板碎块（会落地、会弹的零件；抵掉一部分重力，能飞二三十格高、几十格远），烧红的一点亮、拖着黑烟（12-01 起不拖火尾），落地 4 秒后定住、留到残骸没了
--     （全局最多 40 块，满了先收最早定住的）；履带车再甩出一两个负重轮，在地上滚；地上一圈冲击波、贴地往外推的一圈土；地面烧焦一大块；
--     八九秒里车里剩下的弹一发一发殉爆（一闪、火星、一小团火、噼啪响，越来越稀）；舱口往外蹿火；车身大火、浓黑的烟柱顺风歪过去
--     （View.lua 的 fire / black 发射器：这里调粗调黑；烧四十秒火小下去、七十秒只剩一缕烟，见 View.lua）
--   烧毁（"fire"）：没有大火球，发动机舱窜火、黑烟柱、地面烧焦；乘员打光（"crew"）和别的：一缕黑烟
--   爆炸那几层全用 VfxLib 的发射器池（不每次新建发射器）；火（fire_main 本身暗褐）LightInfluence 0 + Brightness 3 才亮，
--   烟用 explosion01_smoke_main（本身深灰）、受光照、跟着风；火星是白点顺着速度拉成线（不用八角星）
--   离镜头远、机器跟不上（G.perfK）的少画；同时最多 3 处殉爆在冒碎块
--   11-27 审查：
--   · 预算（5）：殉爆第一秒所有发射器加起来（池里喷的 + 掀炮塔的火柱火星黑烟 + 碎块拖的火和烟 + 舱口火柱 + 炮塔身上的火和烟 + 车身大火）
--     压在 350 颗以内——掀炮塔那几层改走池（G.wreckTossFx / G.wreckLandFx），常喷的发射器少喷一点、用 VfxLib.rateK 记进全局预算。
--     规格写的是 300，11-27 复核时明确接受 350：最费的连爆炸三下实测三百出头（接连殉爆的头一两下落不落在第一秒里，上下差二三十颗）；
--     再砍就得砍火星、连爆、火柱，而用户 11-25 嫌过「载具爆炸效果不够猛」；M3 上贵的是贴脸的大块半透明（overdraw），不是这一秒
--     多出来的二三十颗小火星；全局 1800 / 2800 的上限照样管着（tools/mock/vfxreal.lua 按炸三下查 ≤ 350）
--   · 灯（6）：殉爆只点这里这一盏大灯（View 掀炮塔那盏去掉），白天最多亮 1.5 倍
--   · 碎块（13）：碰撞组——只跟地形、建筑碰，不碰角色和车
--   12-03（用户「现在爆炸的特效不够丰富 要炮弹击中先有火花 再有各种 以及拖着火光和火花四处炸射出去的一堆零件 要能在光电吊舱清晰看清」）：
--   · 殉爆分三拍：0 秒白闪 + 一大把火星先迸出来（往上一股、贴着车身往四周一圈）；LEAD 秒（0.06）以后大火球、贴地冲击波、扬尘，
--     钢板碎块和带火的碎块（Shards.lua）跟着火球一起炸出去；之后连爆、一发发殉爆照旧，殉爆的那几下也往外崩一两块带火的小碎块
--   · 烧着的钢板碎块再拖一道很短的火光（亮带）、一路掉火星——不是 12-01 去掉的那种火尾巴（火的颗粒留在原地拖成又粗又长的一条）
--   · 预算：殉爆第一秒从 ≤ 350 颗放宽到 ≤ 600 颗（实测连爆三下 560 上下）——多出来的两百来颗全是火星（钢板碎块、带火的碎块一路掉的，
--     一颗 0.06～0.34 格：屏幕上一两个像素，不费填充；11-27 审查压的是贴脸的大块半透明火、烟，那些一颗没多）、火苗每块每秒 5 颗；
--     火光是亮带（Trail），不算颗粒。全局 1800 / 2800 的上限、VfxLib.rateK 照样管着（粒子多了这些先少喷）
--   · 远处（吊舱、瞄准镜里；粒子离镜头远了引擎不画）：这里喷的每一层照旧喷——VfxLib 把离镜头 900 格以外的缩小了摆在镜头跟前画
--     （同一套粒子，近处什么样远处就什么样，见 VfxLib.lua 文件开头）；原来 6000 格以外整个不画，现在一万六千格以内都画。
--     远处另外补两样：残骸接着烧的火和黑烟（车身上常喷的发射器离远了引擎不画：这里一下下喷 wfFire / wfSmoke 到残骸收走）、
--     带火的碎块在 FarBoom.lua 那一层画亮点；车的替身头一秒多收起来（FarSee 的 veil：让火球盖住它）
local Debris = game:GetService("Debris")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")

local WreckFx = {}

function WreckFx.init(G)
  local V, CF, RGB = Vector3.new, CFrame.new, Color3.fromRGB
  local Map = require(RS:WaitForChild("Map"))
  local VL = G.vfx
  if not VL then error("WreckFx 要先有 Fx（VfxLib）") end
  local TX = VL.TX
  local seq, cs = VL.ns, VL.cs
  local upCF, lookCF = VL.upCF, VL.lookCF
  local UP = V(0, 1, 0)
  local DAY = { day = VL.DAY_MUL_BIG }   -- 殉爆的灯白天最多亮 1.5 倍
  -- 火团往哪边歪、边上那团摆哪（12-01「不规则的烟雾和火焰」）用特效自己的随机数（VfxLib：不动 math.random 的序列——殉爆的样子、
  --   碎块按它抽，模拟测试按它抽的结果不跟着变）；jit：方向往随机一侧歪 0～deg 度
  local xr, jit = VL.rand, VL.jitter
  -- 写实的颜色：火是白热 → 金黄 → 橙红，烟是煤黑 → 灰褐（不要纯黑、不要发紫）
  local FIRE_MID, FIRE_DARK = RGB(255, 158, 64), RGB(150, 52, 22)
  -- 火的中心偏白（用户 11-28「战雷的火中心偏白」）：刚喷出来（在火团中心）近乎白热，往外飘、变老才转金黄 → 橙 → 暗红
  local FIRE_WHITE, FIRE_PALE = RGB(255, 250, 238), RGB(255, 226, 158)

  local function holder(cf)
    local p = Instance.new("Part")
    p.Size, p.CFrame, p.Transparency = V(0.3, 0.3, 0.3), cf, 1
    p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
    p.Parent = G.fxFolder or workspace
    return p
  end
  -- 单独一个常喷的发射器（舱口火柱、碎块拖的火和烟这种要跟着东西、喷好几秒的）：o 的字段同 VfxLib（tex、life、spd、spread、size、tr、col、
  --   acc、drag、le、li、bright、rot、dir、vp、sq、wind）；rate 常喷、n 一次喷多少；secs 大概喷几秒（记进全局预算，粒子太多时 Rate 少给）
  local function emitter(h, o)
    local pe = Instance.new("ParticleEmitter")
    if o.rate and o.rate > 0 then
      local kb = VL.rateK(o.rate, o.secs or 3, o.life[2], o.prio or 2, o.wt)
      o.rate = o.rate * kb
    end
    VL.apply(pe, o)
    pe.Parent = h
    if o.n and o.n > 0 then pe:Emit(o.n) end
    return pe
  end
  local function lod(p)
    local t, d = VL.lod(p)
    local k = VL.perfK() * ((t == 2) and 0.65 or ((t >= 3) and 0.4 or 1))
    return k, d, t
  end
  local function N(x, k) return math.max(1, math.floor(x * k + 0.5)) end
  local SPK = {}   -- 火星（12-05「要有大量火星子」）：storm 殉爆那一下的全套、jet 一串连着的亮点、pop 车里的弹一发发殉爆时的一小把（定义在下面 LEAD 后面）
  local stat = { big = 0, chunks = 0, pops = 0, scorch = 0, jets = 0, wheels = 0, anchored = 0, style = {}, toss = 0, land = 0 }   -- 给测试看的（tools/mock/wreckfx.lua、vfxreal.lua）
  G.wreckStat = stat
  local function groundAt(p) return math.max(Map.height(p.X, p.Z), 0) end
  -- 残骸脚下是什么地（扬起的土按它上色）
  local function codeAt(p)
    local hs = G.groundUnder and G.groundUnder(p + V(0, 4, 0), 16)
    return G.groundCode and G.groundCode(hs) or "d"
  end

  ---------------------------------------------------------------- 碰撞组（审查 13）
  -- 碎块、负重轮现在飞得高、飞得远，物理在本地算：原来 CanCollide 一开，最容易推开、绊住本地玩家的角色。
  --   VfxChunk（碎块）只跟 Default（地形、房子、地图上的零件）碰；角色（所有玩家的）、车（View 的模型）的零件放进 VfxActor
  --   ——VfxActor 跟 Default、跟自己照样碰，只是不碰碎块。碎块之间也不碰（省物理）。
  --   PhysicsService 注册不了（老版本、客户端不让注册）就照旧：碎块照样碰所有东西（输出里留一条提示）
  --   服务器（Ents.lua）开服时也注册一遍：客户端不让注册、不让改的话，用服务器注册好、复制过来的那份
  local CHUNK_G, ACTOR_G = "VfxChunk", "VfxActor"
  local groupsOk = pcall(function()
    local PS = game:GetService("PhysicsService")
    local function reg(n)
      local okR, has = pcall(function() return PS:IsCollisionGroupRegistered(n) end)
      if not (okR and has) then PS:RegisterCollisionGroup(n) end
    end
    reg(CHUNK_G)
    reg(ACTOR_G)
    local okSet = pcall(function()
      PS:CollisionGroupSetCollidable(CHUNK_G, ACTOR_G, false)
      PS:CollisionGroupSetCollidable(CHUNK_G, CHUNK_G, false)
      PS:CollisionGroupSetCollidable(CHUNK_G, "Default", true)
      PS:CollisionGroupSetCollidable(ACTOR_G, "Default", true)
      PS:CollisionGroupSetCollidable(ACTOR_G, ACTOR_G, true)
    end)
    if not okSet and PS:CollisionGroupsAreCollidable(CHUNK_G, ACTOR_G) then error("碰撞组没设好") end
  end)
  G.wreckGroupsOk = groupsOk
  if not groupsOk then warn("[特效] 碎块的碰撞组注册不了（PhysicsService）：碎块照旧碰所有东西") end
  if groupsOk then
    local function actorPart(d)
      if d:IsA("BasePart") then pcall(function() if d.CollisionGroup ~= ACTOR_G then d.CollisionGroup = ACTOR_G end end) end
    end
    local function actorModel(m)
      if not m then return end
      for _, d in ipairs(m:GetDescendants()) do actorPart(d) end
      m.DescendantAdded:Connect(actorPart)
    end
    local function watchChar(pl)
      if pl.Character then actorModel(pl.Character) end
      pl.CharacterAdded:Connect(actorModel)
    end
    for _, pl in ipairs(Players:GetPlayers()) do watchChar(pl) end
    Players.PlayerAdded:Connect(watchChar)
    actorModel(G.viewFolder)   -- 车、机器人、工事的样子（View.lua 的 EntView）
  end
  local function chunkGroup(p)
    if groupsOk then pcall(function() p.CollisionGroup = CHUNK_G end) end
  end

  ---------------------------------------------------------------- 爆炸的各层（q = 火球半径 R / 14，主战坦克 1 上下；按 1.2 倍一档建发射器）
  -- 12-01（用户「目前爆炸感觉像一个球型 战雷的爆炸不是这样的」）：车上炸开的火不再是往四面八方胀的一个球——
  --   火球芯、翻滚的火从车身上扁扁的一片里往上冲（两边张开 42～45°，阻力小、冲得高），黑烟往上翻成一根烟柱、越高越大（蘑菇头）；
  --   飞机、直升机在半空炸开（airBlastFx）照旧往四面八方（var "A"）；闪光小一圈
  VL.def("wFlash", function(q)   -- A0 闪光
    local R = 14 * q
    -- 12-05（对着战雷官方演示视频逐帧量）：白闪头 0.2 秒几乎盖住三个车长——大一圈（R × 1.4～2.5 → 1.8～3.4）、长一点（0.14～0.2 → 0.16～0.24 秒）
    return { tex = TX.GLOW, life = { 0.16, 0.24 }, spd = { 0, 0 }, size = seq(0, R * 1.8, 1, math.min(R * 3.4, 98)), tr = seq(0, 0, 1, 1),
      col = cs(RGB(255, 250, 236), RGB(255, 200, 140)), le = 1, li = 0, bright = 6, z = 4, prio = 1 }
  end)
  VL.def("wCore", function(q, v)   -- A1 火球芯：从车身上往上冲（var A：半空炸开，往四面八方胀）
    local R = 14 * q
    local a = v == "A"
    -- 车上往上冲：阻力小一点、往上快一点，火冲出去的高度比一团火大，看着是一根往上冒的火柱（不是一个胀开的球）
    -- 12-02 用户（战雷截图）「爆炸窜出来的是大面积不规则的这种东西 应该不是烟」：主体是一大团翻滚的亮火云——
    --   一团团火从车身上一大片范围里往上、往外涌（散得开、速度不一），胀得大、亮得久（白黄的芯 → 橙 → 暗橙），慢慢淡掉，不是一根细火柱
    -- 12-05（用户「这个游戏还是不够还原」；对着战雷官方演示视频的殉爆镜头一帧帧量，示意图 tools/mock/boom_render.py 上对的）：
    --   战雷是白闪 0.2 秒 → 0.3～0.6 秒一大团黄褐色的火云（芯是白的）→ 0.7 秒上下整团转成深褐 / 黑的烟，慢慢散；座圈上留一根火柱接着烧。
    --   我们原来火云白亮一秒多（寿命 1.1～2.1 秒、几乎全加色、亮度 4：叠起来是一大团白），然后直接淡没了。
    --   现在（车上炸的那种；半空炸开的 var A 照旧）：寿命 0.9～1.6 秒，颜色白 → 淡黄（一成二）→ 黄褐（三成）→ 橙褐（一半）→ 深褐（七成）→ 灰褐，
    --   加色降到 0.55（再低就得算「受光照的层」：VfxLib 的规矩是加色 > 0.5 的不受光照）、亮度 3——后半段颜色暗了以后不再发亮，是压暗背景的深色团（加色高了叠在蓝天上发粉红）；烟的那一半交给 wChar（下面）接着慢慢散
    return { tex = TX.CORE, life = a and { 1.1, 2.1 } or { 0.9, 1.6 }, spd = a and { R * 0.5, R * 1.6 } or { R * 0.5, R * 2.0 }, spread = a and 180 or 62, drag = a and 4.5 or 2.4,
      acc = V(0, R * (a and 0.7 or 1.0), 0), rot = 70,
      size = a and seq(0, R * 0.7, 0.25, R * 1.5, 1, R * 1.9) or seq(0, R * 0.6, 0.25, R * 1.35, 1, R * 1.8), tr = seq(0, 0, 0.45, 0.12, 0.75, 0.45, 1, 1),   -- 11-28 夜「不要一下子就消失要慢慢消失」
      col = a and cs(0, FIRE_WHITE, 0.25, RGB(255, 240, 200), 0.5, RGB(255, 186, 90), 0.78, RGB(214, 104, 40), 1, RGB(120, 70, 44))
        or cs(0, FIRE_WHITE, 0.12, RGB(255, 236, 180), 0.32, RGB(236, 182, 86), 0.52, RGB(158, 108, 52), 0.72, RGB(74, 52, 36), 1, RGB(52, 44, 38)),
      le = a and 0.95 or 0.55, li = 0, bright = a and 4 or 3, z = 3, shape = a and { "Sphere", "Volume", "Outward" } or nil,
      box = a and V(R * 0.9, R * 0.9, R * 0.9) or V(R * 1.5, R * 0.5, R * 1.5), prio = 1 }
  end)
  VL.def("wHeart", function(q)   -- A1′ 白热的芯（用户 11-28「战雷的火中心偏白」）：火球正中几团叠加发光的白光，比火球芯活得久一点，慢慢转金黄、淡掉
    local R = 14 * q
    return { tex = TX.GLOW, life = { 0.32, 0.6 }, spd = { 0, R * 0.25 }, spread = 180, drag = 4, acc = V(0, R * 0.5, 0),   -- 12-05：0.55～0.95 → 0.32～0.6 秒（战雷的白芯半秒就收到座圈那根火柱里）
      size = seq(0, R * 0.8, 0.35, R * 1.35, 1, R * 1.1), tr = seq(0, 0.15, 0.55, 0.4, 1, 1),
      col = cs(0, RGB(255, 255, 250), 0.5, RGB(255, 244, 214), 1, RGB(255, 200, 120)), le = 1, li = 0, bright = 4, z = 3, prio = 1 }
  end)
  VL.def("wFire", function(q, v)   -- A2 翻滚的火：往上冲、被空气挡住、往上卷（var A：半空，往四面八方）
    local R = 14 * q
    local a = v == "A"
    return { tex = TX.FIRE, life = a and { 1.0, 2.0 } or { 0.7, 1.3 }, spd = a and { R * 0.8, R * 2.4 } or { R * 1.1, R * 3.0 }, spread = a and 180 or 42, drag = a and 4 or 2.8,   -- 12-05：车上炸的短一点
      acc = V(0, R * (a and 1.1 or 1.4), 0), rot = 70, box = (not a) and V(R * 0.9, R * 0.3, R * 0.9) or nil,
      size = seq(0, R * 0.5, 0.25, R * 1.1, 1, R * 0.7), tr = a and seq(0, 0.05, 0.5, 0.25, 1, 1) or seq(0, 0.05, 0.45, 0.3, 0.8, 0.85, 1, 1),
      col = a and cs(0, FIRE_WHITE, 0.2, FIRE_PALE, 0.5, FIRE_MID, 1, FIRE_DARK) or cs(0, FIRE_WHITE, 0.2, FIRE_PALE, 0.5, RGB(240, 160, 66), 1, RGB(112, 60, 28)),   -- 12-05：后半段不那么红（战雷是黄褐转深褐）
      le = 0.9, li = 0, bright = a and 3.5 or 3, z = 2, prio = 1 }
  end)
  -- 12-05：火云烧成的烟——跟火云同一片范围、差不多大的一团团深褐 / 黑烟，火云转暗的时候（0.3 秒起）淡入接上，五六秒慢慢散。
  --   （12-02 用户嫌过「坦克爆炸的烟雾过于大 过于规律」：这层不比火云大，从同一片扁的范围里各朝各的方向出来，颗数也少）
  VL.def("wChar", function(q)
    local R = 14 * q
    return { tex = TX.SOOT, life = { 3.5, 7 }, spd = { R * 0.4, R * 1.7 }, spread = 62, drag = 2.2, acc = V(0, R * 0.35 + 2, 0), wind = true, rot = 20, wup = true,
      box = V(R * 1.5, R * 0.5, R * 1.5),
      size = VL.nsE(0, R * 0.7, R * 0.15, 0.2, R * 1.4, R * 0.3, 1, R * 2.0, R * 0.4), tr = seq(0, 1, 0.08, 0.05, 0.5, 0.25, 0.8, 0.62, 1, 1),
      col = cs(0, RGB(70, 52, 40), 0.3, RGB(48, 44, 42), 1, RGB(112, 108, 104)), li = 1, z = 1, prio = 2 }
  end)
  -- 12-02 用户「坦克爆炸的烟雾过于大 过于规律」：黑烟收小一半（最后 R × 3.4 → 1.9）、活得短一点、速度和方向散得开（不再是一根整齐往上胀的烟柱），
  --   从车身上一片扁的范围里出来（不是一个点）；下面发射时再分成大小不一的几团、各自歪向一边
  VL.def("wSoot", function(q, v)   -- A3 黑烟：从火上面翻上去，越升越大、越淡，顺风歪（var A：半空，往四面八方）
    local R = 14 * q
    return { tex = TX.SOOT, life = { 5, 12 }, spd = { R * 0.2, R * 1.3 }, spread = (v == "A") and 180 or 58, drag = 1.9, acc = V(0, R * 0.3 + 2.5, 0), wind = true, rot = 22, wup = true,
      box = (v ~= "A") and V(R * 0.9, R * 0.3, R * 0.9) or nil,
      size = seq(0, R * 0.45, 0.2, R * 1.05, 1, R * 1.9), tr = seq(0, 1, 0.05, 0.12, 0.4, 0.26, 0.75, 0.62, 1, 1), col = cs(RGB(255, 255, 255)), z = 1, prio = 2 }
  end)
  VL.def("wEdge", function(q, v)   -- A3 外沿浅一点的烟
    local R = 14 * q
    return { tex = TX.SMOKE, life = { 5, 12 }, spd = { R * 0.3, R * 1.4 }, spread = (v == "A") and 180 or 65, drag = 1.9, acc = V(0, R * 0.3 + 2.5, 0), wind = true, rot = 22, wup = true,
      box = (v ~= "A") and V(R * 0.9, R * 0.3, R * 0.9) or nil,
      size = seq(0, R * 0.5, 0.2, R * 1.15, 1, R * 2.1), tr = seq(0, 1, 0.05, 0.16, 0.4, 0.34, 0.75, 0.66, 1, 1), col = cs(RGB(170, 164, 156), RGB(204, 200, 194)), z = 1, prio = 2 }   -- 12-02：外圈是浅灰白的烟（截图），不是黑的
  end)
  -- 12-02 用户「火花目前是横着出来的」：原来往上 ±70° 撒、速度慢——大半斜着往两边飞再掉下来，看着是横的；
  --   改成主要往上喷（±32°）、快，飞高了再拉着弧落下来
  VL.def("wSpark", function()   -- A4 火星：往上方撒，顺着飞的方向拉成线，带重力落
    return { tex = TX.GLOW, life = { 1.4, 3.4 }, spd = { 50, 140 }, spread = 38, drag = 0.7, acc = V(0, -32, 0),   -- 12-05：飞得久一点（原来 1～2.2 秒，飞到半空就没了）——拉着弧落回地面
      size = seq(0, 0.6, 1, 0.2), tr = seq(0, 0, 0.85, 0.15, 1, 1), col = cs(RGB(255, 232, 170), RGB(255, 150, 70)), le = 1, li = 0, bright = 3.5,
      vp = true, sq = seq(0, 2, 1, 0.8), prio = 3, wt = 0.35 }
  end, true)
  -- 12-03：殉爆那一刻贴着车身往四周迸的一圈火星（跟 wSpark 往上的那一股一起先出来，火球晚 LEAD 秒）
  VL.def("wSparkRing", function()
    return { tex = TX.GLOW, life = { 0.5, 1.2 }, spd = { 45, 115 }, dir = Enum.NormalId.Front, spread = { 180, 16 }, drag = 0.9, acc = V(0, -34, 0),
      size = seq(0, 0.5, 1, 0.12), tr = seq(0, 0, 0.8, 0.2, 1, 1), col = cs(RGB(255, 236, 180), RGB(255, 150, 70)), le = 1, li = 0, bright = 3.5,
      vp = true, sq = seq(0, 2.2, 1, 0.8), prio = 3, wt = 0.35 }
  end, true)
  -- 12-05 用户「火花不够」「要有大量火星子」——照战雷官方演示视频（开发日志 Sons of Attila 里「New ground vehicle explosion effects」的殉爆镜头）：
  --   炸开那一下四面八方迸出几十道拉得很长的白热亮线；接着两三秒里浓烟里外飘着几百颗一闪一闪的小火星，慢慢往下落；
  --   还有一串串连着的亮点（烧着的发射药一颗接一颗窜出去，走同一条弧线）。原来整下殉爆只有往上一股 28 颗 + 贴地一圈 16 颗。
  --   现在（全套，镜头 400 格内）：往上一股 110、长亮线 60、烟里的小火星分三拍 360、贴地一圈 36、六串亮点各二十来颗——七百来颗；
  --   舱口火柱旁边再加一股火星喷泉（座圈里的发射药接着烧：头两秒每秒 60 颗，六秒里越来越稀）。
  --   都是半格上下的亮点（占的屏幕小，不费）：记进 VfxLib 的预算时一颗只算 0.35 颗（wt），prio 3——同时活着的粒子多了最先少喷的还是它们
  VL.def("wStreak", function()   -- 迸出去的长亮线：快、短命、拉得很长
    return { tex = TX.GLOW, life = { 0.22, 0.6 }, spd = { 160, 340 }, spread = 80, drag = 1.7, acc = V(0, -24, 0),
      size = seq(0, 0.75, 1, 0.25), tr = seq(0, 0, 0.6, 0.15, 1, 1), col = cs(RGB(255, 246, 220), RGB(255, 176, 90)), le = 1, li = 0, bright = 4,
      vp = true, sq = seq(0, 2.8, 1, 1.8), prio = 3, wt = 0.35 }
  end, true)
  VL.def("wEmber", function(q)   -- 飘在烟里的小火星：从火球那一大团里往外散，被空气拖住、挂在半空慢慢落，一颗颗大小亮度不一样（一闪一闪）
    local R = 14 * q
    -- 初速 R 的一倍半到七倍、阻力 1.8：飞出去二三十到一百多格才慢下来——散在火球外面一大圈（闷在火球里的看不见），再以每秒六七格慢慢落
    return { tex = TX.GLOW, life = { 2.0, 5.0 }, spd = { R * 1.5, R * 7 }, spread = 86, drag = 1.8, acc = V(0, -9, 0), wind = true,
      box = V(R * 0.9, R * 0.35, R * 0.9), site = true,
      size = VL.nsE(0, 0.55, 0.18, 0.5, 0.4, 0.14, 1, 0.18, 0.06), tr = VL.nsE(0, 0.05, 0.02, 0.25, 0.2, 0.09, 0.8, 0.3, 0.13, 1, 1, 0),
      col = cs(0, RGB(255, 242, 206), 0.35, RGB(255, 190, 104), 1, RGB(255, 112, 44)), le = 1, li = 0, bright = 5,
      vp = true, sq = seq(0, 1.3, 0.25, 0.4, 1, 0.2), prio = 3, wt = 0.35 }
  end)
  VL.def("wJet", function()   -- 一串连着的亮点：一帧一颗、同一个方向同一个初速，排成一条弧线
    return { tex = TX.GLOW, life = { 1.1, 1.9 }, spd = { 95, 105 }, spread = 1.5, drag = 0.25, acc = V(0, -34, 0),
      size = seq(0, 1.1, 0.7, 0.8, 1, 0.4), tr = seq(0, 0, 0.75, 0.1, 1, 1), col = cs(RGB(255, 247, 224), RGB(255, 184, 96)), le = 1, li = 0, bright = 4.5,
      vp = true, sq = seq(0, 0.9, 1, 0.5), prio = 3, wt = 0.35 }
  end, true)
  VL.def("wPillar", function(q)   -- B 座圈火柱
    local R = 14 * q
    return { tex = TX.FIRE, life = { 0.9, 1.4 }, spd = { 40, 80 }, spread = 12, drag = 1.5, acc = V(0, 8, 0), rot = 80,
      size = seq(0, R * 0.35, 0.4, R * 0.7, 1, R * 0.2), tr = seq(0, 0.05, 0.6, 0.3, 1, 1), col = cs(0, FIRE_WHITE, 0.3, FIRE_PALE, 0.6, FIRE_MID, 1, FIRE_DARK),
      le = 0.95, li = 0, bright = 3, z = 2, prio = 1 }
  end)
  VL.def("wDust", function(q, v)   -- A8 贴地往外推的一圈土（按残骸脚下的地上色）
    local R = 14 * q
    local P = (G.groundPal and G.groundPal(v)) or { dust = RGB(132, 118, 98), dust2 = RGB(170, 160, 142), life = 1 }
    return { tex = TX.SMOKE, life = { 4 * P.life, 7 * P.life }, spd = { R * 1.2, R * 2.4 }, dir = Enum.NormalId.Front, spread = { 180, 3 }, drag = 2.4,
      acc = V(0, 1.0, 0), wind = true, rot = 10, size = seq(0, R * 0.4, 0.4, R * 1.5, 1, R * 2.2), tr = seq(0, 0.3, 0.5, 0.45, 1, 1), col = cs(P.dust, P.dust2), sq = seq(0, -0.5, 1, -0.5), prio = 2 }
  end)
  VL.def("wShock", function(q)   -- A8 贴地冲击波圈
    local R = 14 * q
    return { tex = TX.RING, life = { 0.45, 0.55 }, spd = { 0.05, 0.05 }, spread = 0, flat = true, size = seq(0, R * 0.5, 1, R * 5),
      tr = seq(0, 0.5, 1, 1), col = cs(RGB(240, 226, 200)), li = 1, z = 0, prio = 3 }
  end)
  -- A9 车里剩下的弹一发一发殉爆（var B：大的一下）
  VL.def("wPopFlash", function(_, v)
    local b = v == "B"
    return { tex = TX.GLOW, life = { 0.08, 0.13 }, spd = { 0, 0 }, size = b and seq(0, 9, 1, 13) or seq(0, 5, 1, 7), tr = seq(0, 0, 1, 1),
      col = cs(RGB(255, 246, 220), RGB(255, 190, 120)), le = 1, li = 0, bright = 5, z = 3, prio = 1 }
  end, true)
  VL.def("wPopSpark", function(_, v)
    return { tex = TX.GLOW, life = { 0.5, 1.3 }, spd = { 20, (v == "B") and 70 or 50 }, spread = 60, drag = 0.5, acc = V(0, -40, 0),
      size = seq(0, 0.4, 1, 0.1), tr = seq(0, 0, 1, 0.4), col = cs(RGB(255, 230, 160), RGB(255, 140, 60)), le = 1, li = 0, bright = 3,
      vp = true, sq = seq(0, 2, 1, 1), prio = 3, wt = 0.35 }
  end, true)
  VL.def("wPopFire", function(_, v)
    local b = v == "B"
    return { tex = TX.FIRE, life = { 0.4, 0.8 }, spd = { 6, b and 26 or 14 }, spread = 35, drag = 2.5, acc = V(0, 18, 0), rot = 60,
      size = b and seq(0, 4, 0.4, 7, 1, 1.5) or seq(0, 2.5, 0.4, 4, 1, 1), tr = seq(0, 0.05, 1, 1), col = cs(0, FIRE_WHITE, 0.35, FIRE_PALE, 1, FIRE_DARK),
      le = 0.9, li = 0, bright = 3, prio = 2 }
  end, true)
  VL.def("wPopSmoke", function(_, v)
    return { tex = TX.SOOT, life = { 2.5, 4.5 }, spd = { 4, 10 }, spread = 30, drag = 1.2, acc = V(0, 5, 0), wind = true, rot = 15,
      size = seq(0, 3, 1, (v == "B") and 14 or 9), tr = seq(0, 0.1, 1, 1), col = cs(RGB(255, 255, 255)), prio = 2 }
  end, true)
  -- 转盘车殉爆前先烧：里面噼啪的火星
  VL.def("wCrackle", function()
    return { tex = TX.GLOW, life = { 0.35, 0.9 }, spd = { 18, 46 }, spread = 70, drag = 0.6, acc = V(0, -40, 0), size = seq(0, 0.35, 1, 0.08),
      tr = seq(0, 0, 1, 0.4), col = cs(RGB(255, 236, 170), RGB(255, 150, 60)), le = 1, li = 0, bright = 3, vp = true, sq = seq(0, 2, 1, 1), prio = 3 }
  end, true)
  -- 烧毁：发动机舱窜一下火、冒一大团黑烟；乘员打光：一缕黑烟
  VL.def("wFireBurst", function()
    return { tex = TX.FIRE, life = { 0.6, 1.2 }, spd = { 6, 18 }, spread = 30, drag = 2, acc = V(0, 14, 0), rot = 60, size = seq(0, 3, 0.4, 7, 1, 2),
      tr = seq(0, 0.05, 1, 1), col = cs(0, FIRE_WHITE, 0.25, FIRE_PALE, 0.55, FIRE_MID, 1, FIRE_DARK), le = 0.9, li = 0, bright = 3, prio = 1 }
  end, true)
  VL.def("wFireSmoke", function()
    return { tex = TX.SOOT, life = { 4, 7 }, spd = { 6, 14 }, spread = 25, drag = 1.2, acc = V(0, 4, 0), wind = true, rot = 15,
      size = seq(0, 5, 1, 22), tr = seq(0, 0.05, 1, 1), col = cs(RGB(255, 255, 255)), prio = 2 }
  end, true)
  VL.def("wCrewSmoke", function()
    return { tex = TX.SOOT, life = { 3, 5 }, spd = { 3, 8 }, spread = 30, drag = 1.2, acc = V(0, 3, 0), wind = true, rot = 15,
      size = seq(0, 3, 1, 12), tr = seq(0, 0.15, 1, 1), col = cs(RGB(255, 255, 255)), prio = 2 }
  end, true)
  -- 掀炮塔（View.lua 的 tossFx / landFx，审查 5：原来每次新建 3～4 个发射器、一下喷 186 颗）：座圈里冲上去的一柱火、往四周上方撒的火星、
  --   一团黑烟；炮塔砸到地上：贴地一圈冲击波、一圈土、一把火星。var B：坦克（同时还有 WreckFx 的大火球：这几层少喷）
  VL.def("tFire", function()
    return { tex = TX.FIRE, life = { 0.35, 0.8 }, spd = { 28, 60 }, spread = 14, drag = 1.5, acc = V(0, 4, 0), rot = 80,
      size = seq(0, 3.5, 0.5, 7, 1, 2), tr = seq(0, 0.05, 1, 1), col = cs(0, RGB(255, 246, 200), 0.4, RGB(255, 160, 60), 1, RGB(120, 40, 20)),
      le = 1, li = 0, bright = 3, z = 2, prio = 1 }
  end, true)
  VL.def("tSpark", function()
    return { tex = TX.GLOW, life = { 0.8, 1.8 }, spd = { 30, 70 }, spread = 60, drag = 0.4, acc = V(0, -40, 0),
      size = seq(0, 0.45, 1, 0.12), tr = seq(0, 0, 0.8, 0.2, 1, 1), col = cs(RGB(255, 210, 120)), le = 1, li = 0, bright = 3,
      vp = true, sq = seq(0, 2, 1, 0.8), prio = 3, wt = 0.35 }
  end, true)
  VL.def("tSmoke", function()
    return { tex = TX.SOOT, life = { 2.5, 4.5 }, spd = { 14, 30 }, spread = 30, drag = 1.2, acc = V(0, 2, 0), wind = true, rot = 15,
      size = seq(0, 5, 1, 20), tr = seq(0, 0.05, 1, 1), col = cs(RGB(255, 255, 255)), prio = 2 }
  end, true)
  VL.def("tRing", function()
    return { tex = TX.RING, life = { 0.5, 0.6 }, spd = { 0.05, 0.05 }, spread = 0, flat = true, size = seq(0, 3, 1, 15),
      tr = seq(0, 0.35, 1, 1), col = cs(RGB(160, 146, 124)), li = 1, prio = 3 }
  end, true)
  VL.def("tDust", function(_, v)
    local P = (G.groundPal and G.groundPal(v)) or { dust = RGB(140, 124, 98), dust2 = RGB(170, 160, 142), life = 1 }
    return { tex = TX.SMOKE, life = { 1, 2.2 }, spd = { 8, 22 }, spread = 75, drag = 2.5, acc = V(0, -4, 0), wind = true, rot = 25,
      size = seq(0, 3, 1, 11), tr = seq(0, 0.3, 1, 1), col = cs(P.dust, P.dust2), prio = 2 }
  end, true)
  VL.def("tLandSpark", function()
    return { tex = TX.GLOW, life = { 0.3, 0.7 }, spd = { 20, 40 }, spread = 80, drag = 0.5, acc = V(0, -40, 0),
      size = seq(0, 0.35, 1, 0.1), tr = seq(0, 0, 1, 0.3), col = cs(RGB(255, 200, 120)), le = 1, li = 0, bright = 3,
      vp = true, sq = seq(0, 2, 1, 0.8), prio = 3, wt = 0.35 }
  end, true)
  -- p 座圈的位置；big 坦克（WreckFx 同时画殉爆的大火球：火柱、火星、黑烟都少一点）
  function G.wreckTossFx(p, big)
    local k, d = lod(p)
    if d > 4000 then return end
    VL.emit("tFire", 1, upCF(p, UP), N(big and 16 or 30, k))
    VL.emit("tSpark", 1, upCF(p, UP), N(big and 36 or 44, k))   -- 12-05「要有大量火星子」：原来 14 / 30
    VL.emit("tSmoke", 1, upCF(p, UP), N(big and 5 or 10, k))
    stat.toss += 1
  end
  -- 炮塔砸到地上
  function G.wreckLandFx(p)
    local k, d = lod(p)
    if d > 2500 then return end
    VL.emit("tRing", 1, upCF(p + V(0, 0.2, 0), UP), 1)
    VL.emit("tDust", 1, upCF(p, UP), N(14, k), codeAt(p))
    VL.emit("tLandSpark", 1, upCF(p, UP), N(34, k))   -- 12-05：原来 14
    stat.land += 1
  end

  -- 声音：闷响（服务器那声爆炸之外再叠一层低沉拖长的）、殉爆的噼啪
  local EXP = G.sndIds and G.sndIds.EXP or "rbxasset://sounds/impact_explosion_03.mp3"
  local function thump(p, d)
    if not G.sfx then return end
    local L = { { id = EXP, vol = 1.3, s = { 0.42, 0.48 }, eq = { 10, -4, -12 }, echo = { 0.35, 0.4, -6 } } }
    local RL = G.realLayer and G.realLayer("boomL", 0.78, 1.15)
    if RL then L = { RL, L[1] } end
    G.sfx(L, p, { delay = math.max(0, d - 250) / 960 + 0.04, rmin = 120, rmax = 6000, must = true })
  end
  local function pop(p, d, big)
    if not G.sfx or d > 1800 then return end
    local RL = G.realLayer and G.realLayer("boomS", big and 1.05 or (1.3 + math.random() * 0.3), big and 0.8 or 0.45)
    local L = RL and { RL } or { { id = EXP, vol = big and 0.8 or 0.45, s = big and { 1.0, 1.1 } or { 1.6, 2.1 }, reg = { 0.02, 0.6 } } }
    G.sfx(L, p, { delay = math.max(0, d - 250) / 960, rmin = 40, rmax = 2500 })
  end

  -- ① 闪光：白热的一团 + 照亮四周的大灯（Range 120，0.6 秒降到 0；离镜头 250 格内才要影子，同时只给 1 盏）——殉爆只点这一盏，白天最多 1.5 倍
  local function flashAt(p, R, d)
    if G.flash then G.flash(p + V(0, R * 0.3, 0), RGB(255, 190, 120), 120, 14, 0.6, { shadow = d < 250, day = VL.DAY_MUL_BIG }) end
    VL.emit("wFlash", R / 14, CF(p), 2)
  end
  -- ② 火球 + 浓烟 + 火星（样子 A / B / C）
  G.wreckStyleOverride = nil   -- 测试用：强制样子（"A" / "B" / "C"）
  G.wreckBlastsOverride = nil  -- 测试用：连爆炸几下（2 / 3；最费的是 3 下）
  -- noSpark：火星已经先喷过了（殉爆：火星先出、火球晚 LEAD 秒）
  local function fireball(p, R, k, style, L, noSpark)
    local q = R / 14
    local function blast(at, m)
      -- 12-01：火往上冲得远，颗数少一点也是一整股（殉爆第一秒的预算 ≤ 350 颗留出余量）
      -- 12-01 晚（用户「爆炸需要战雷那种不规则的烟雾和火焰 内心是白色的」）：火球芯、翻滚的火分成两团——主团（六成五）在座圈上往一边歪一点，
      --   边上一团（三成五）离开 0.3～0.5 R、往外歪，整团火一边鼓出来（原来从一点往正上方冲，一个对称的锥）；黑烟顺着主团歪的方向翻；
      --   白热的芯（wHeart）照旧在正中。颗数跟原来一样（分两处喷）
      local la = xr(0, 2 * math.pi)
      local up = jit((UP + V(math.cos(la), 0, math.sin(la)) * xr(0.1, 0.25)).Unit, 8)
      local sa = la + xr(1.6, 4.7)   -- 边上那团摆在主团歪的那边以外
      local out = V(math.cos(sa), 0, math.sin(sa))
      local side = at + out * (R * xr(0.3, 0.5)) + V(0, R * xr(0, 0.15), 0)
      local sup = jit((UP + out * 0.6).Unit, 12)
      VL.emit("wHeart", q, CF(at + V(0, R * 0.15, 0)), N(5 * m, k))
      -- 火云：主团 + 边上一团 + 两三团大小不一、方向各歪的小团——整团火一边鼓一边凹、不对称（12-02「大面积不规则」）
      VL.emit("wCore", q, upCF(at, up), N(10 * m, k))
      VL.emit("wCore", q * xr(0.8, 1.0), upCF(side, sup), N(6 * m, k))
      for _ = 1, 2 + ((math.random() < 0.5) and 1 or 0) do
        local oa = xr(0, 2 * math.pi)
        local o2 = at + V(math.cos(oa), 0, math.sin(oa)) * (R * xr(0.2, 0.6)) + V(0, R * xr(0, 0.3), 0)
        VL.emit("wCore", q * xr(0.55, 0.85), upCF(o2, jit((UP + V(math.cos(oa), 0, math.sin(oa)) * xr(0.2, 0.7)).Unit, 10)), N(4 * m, k))
      end
      VL.emit("wFire", q, upCF(at, up), N(12.5 * m, k))
      VL.emit("wFire", q, upCF(side, sup), N(6.5 * m, k))
      -- 烟只在火云外面一圈、浅灰白（截图），黑烟少很多
      VL.emit("wSoot", q * xr(0.6, 0.8), upCF(at + V(0, R * 0.3, 0), up), N(3 * m, k))
      VL.emit("wEdge", q, upCF(at + V(0, R * 0.2, 0), up), N(5 * m, k))
      VL.emit("wEdge", q * xr(0.6, 0.85), upCF(side + V(0, R * 0.1, 0), sup), N(3 * m, k))
      task.delay(0.28, function()   -- 12-05：火云烧成烟
        VL.emit("wChar", q, upCF(at + V(0, R * 0.3, 0), up), N(16 * m, k))
        VL.emit("wChar", q * xr(0.75, 0.95), upCF(side + V(0, R * 0.2, 0), sup), N(8 * m, k))
      end)
    end
    if style == "C" then   -- 连爆：两三下，隔 0.15～0.3 秒，位置在车里错开（后几下的闪光不另点大灯：一盏小的）
      local nb = G.wreckBlastsOverride or (2 + ((math.random() < 0.5) and 1 or 0))
      local t = 0
      for i = 1, nb do
        local off = V((math.random() - 0.5) * 0.6 * L, 0, (math.random() - 0.5) * 0.6 * L)
        if i == 1 then blast(p, 0.5) else
          t += 0.15 + math.random() * 0.15
          task.delay(t, function()
            blast(p + off, 0.5)
            VL.emit("wFlash", q * 0.7, CF(p + off), 1)
            if G.flash then G.flash(p + off + V(0, 3, 0), RGB(255, 186, 110), 40, 6, 0.3, DAY) end
          end)
        end
      end
    elseif style == "B" then   -- 座圈火柱：火球小一点，一根火柱往上冲
      blast(p, 0.7)
      VL.emit("wPillar", q, upCF(p + V(0, R * 0.2, 0), UP), N(40, k))
    else
      blast(p, 1)
    end
    if not noSpark then SPK.storm(p, R, k, 2, 0.5) end
  end

  -- ④ 地上：贴地冲击波圈、扬起一圈土
  local function groundRing(p, R, k)
    local gy = groundAt(p)
    local code = codeAt(p)
    VL.emit("wShock", R / 14, upCF(V(p.X, gy + 0.8, p.Z), UP), 1)
    VL.emit("wDust", R / 14, lookCF(V(p.X, gy + 0.8, p.Z), V(1, 0, 0)), N(16, k), code)
    -- 用户 11-28 夜「目前爆炸的效果你要给我做成3d的 然后 不要一下子就消失要慢慢消失 而且要有尘云」：车四周扬起一圈久留的尘云（同落地爆炸 Fx.lua 的 eCloud），
    --   火球上方错开几处翻起带光照的烟团（eBillow），一团团叠出有体积的蘑菇
    local S = R / 11.5
    -- 殉爆第一秒的预算（≤ 350 颗，vfxreal）：四周尘云、烟团各五处、每处两颗；烟团大小两档交替（原来随机：一炸要现建几档发射器）
    for i = 1, 5 do
      local a = (i / 5) * 2 * math.pi + math.random() * 0.6
      local rr = R * (0.6 + 0.5 * math.random())
      local qx, qz = p.X + math.cos(a) * rr, p.Z + math.sin(a) * rr
      VL.emit("eCloud", S * 0.9, upCF(V(qx, groundAt(V(qx, p.Y, qz)) + 1.5 * S, qz), UP), N(2, k), code)
    end
    for i = 1, 5 do   -- 12-01：一团团往上叠成一根烟柱（原来在火球四周随机一圈）
      local a = (i / 5) * 2 * math.pi + math.random() * 0.8
      local rr = R * 0.25 * (0.3 + 0.7 * math.random())
      VL.emit("eBillow", S * ((i % 2 == 0) and 0.85 or 1.1), upCF(p + V(math.cos(a) * rr, R * (0.5 + 0.45 * (i - 1) + 0.2 * math.random()), math.sin(a) * rr), UP), N(2, k), code .. "b")
    end
  end

  -- ④ 地面烧焦：软边的黑斑（烟的贴图染黑，平铺在地上）；跟着残骸，残骸没了它也没了
  local function scorch(base, L, W, parent)
    local gy = groundAt(base.Position)
    local D = math.max(L, W) * 1.5 * 1.2
    local p = Instance.new("Part")
    p.Size = V(D, 0.05, D)
    p.CFrame = CF(base.Position.X, gy + 0.06, base.Position.Z) * CFrame.Angles(0, math.random() * 6.28, 0)
    p.Transparency = 1
    p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
    for i = 1, 2 do
      local dc = Instance.new("Decal")
      dc.Face = Enum.NormalId.Top
      dc.Texture = TX.SMOKE
      dc.Color3 = RGB(0, 0, 0)
      dc.Transparency = (i == 1) and 0.05 or 0.35
      dc.Parent = p
    end
    p.Name = "Scorch"
    p.Parent = parent or G.fxFolder or workspace
    stat.scorch += 1
    return p
  end

  ---------------------------------------------------------------- ③ 钢板碎块、负重轮
  -- 真的零件：飞出去、落地弹、拖着火和烟。Workspace.Gravity 是默认的 196.2 格/秒²（约 7 g），原来往上 28～74 格/秒只飞得起 2～14 格——
  --   每块挂一个往上的恒力（VectorForce）抵掉一部分，等于重力 45 格/秒²：往上 40～70、往旁边 15～40 格/秒，能飞二三十格高、几十格远；
  --   落地就把恒力关了（按真重力停稳），4 秒后定住（锚定、不碰撞）留到残骸没了；全局最多 40 块（满了先收最早定住的）；
  --   碰撞组 VfxChunk：只跟地形、建筑碰，不碰角色和车；一直没落地的（掉海里、卡在半空）9 秒后淡掉
  --   拖的火和烟（审查 5）：大块的都拖，小块的四分之一拖；火 8 / 6、烟 4 / 2 颗每秒，记进全局预算
  local G_EFF = 45
  local CHUNK_MAX = 40
  local chunkList = {}   -- { p, f, sm, vf, t0, land, rest, owner, burnT }
  local function killChunk(c)
    if c.p.Parent then c.p:Destroy() end
    c.dead = true
  end
  local function cap(need)
    local live = 0
    for _, c in ipairs(chunkList) do if not c.dead then live += 1 end end
    while live + need > CHUNK_MAX do
      local old = nil
      for _, c in ipairs(chunkList) do
        if not c.dead and c.rest and (not old or c.rest < old.rest) then old = c end   -- 最早定住的
      end
      if not old then break end
      killChunk(old)
      stat.capKill = (stat.capKill or 0) + 1
      live -= 1
    end
    return math.max(0, CHUNK_MAX - live)
  end
  local function massOf(part)
    local ok, m = pcall(function() return part:GetMass() end)
    if ok and type(m) == "number" and m > 0 then return m end
    local s = part.Size
    return 7.8 * s.X * s.Y * s.Z * (part:IsA("WedgePart") and 0.5 or 1)
  end
  local function lift(c, geff)
    local a = Instance.new("Attachment")
    a.Parent = c
    local vf = Instance.new("VectorForce")
    vf.Attachment0 = a
    vf.RelativeTo = Enum.ActuatorRelativeTo.World
    vf.ApplyAtCenterOfMass = true
    vf.Force = V(0, massOf(c) * (workspace.Gravity - (geff or G_EFF)), 0)
    vf.Parent = c
    return vf
  end
  -- 碎块拖的黑烟（Trail，一直对着镜头；烧完（burnT）/ 落地以后不再拖新的，已经拖出来的照常淡掉）
  --   12-06（用户「爆炸零件拖拽的黑烟不连贯」）：原来是一条贴了烟团图的带子（按 4 格一段重复）——图一格一格铺、格和格之间是空的，
  --   拖出来是一串断开的黑珠子（导弹烟 12-05 也是这个毛病，见 MslSmoke 的烟绳）。现在同导弹烟绳：三层不贴图的带子一层套一层
  --   （沿弹道连续：中间三层都盖到、浓，往边上一层层淡），外面再叠一层带烟团贴图的毛边（Static：一团团钉在原地、比烟身宽两成、淡）；
  --   越往后越宽（出来不到一格、一秒三格多、最后六格）、越淡、越灰（12-01 那条照旧：头上不是亮橙白，从头到尾都是黑灰的烟）。
  --   带子的宽度倍数只能 0～1（官方文档）：两个附着点按最宽摆，各层倍数 = 宽 ÷ 最宽。
  --   返回最里那条；一整套的开关、清空、远处加粗用 G.wreckSmokeOn / G.wreckSmokeClear / G.wreckSmokeScale
  local ROPES = setmetatable({}, { __mode = "k" })   -- 最里那条 → { trails, a0, a1, w }
  local SMOKE_NEST = { 1, 0.66, 0.38 }
  local SMOKE_W = { 0, 0.7, 0.08, 1.5, 0.35, 3.2, 1, 6 }   -- 宽（格）随寿命
  local function smokeTrail(c, big)
    local k = big and 1.35 or 1
    local wMax = 6 * k * 1.2
    local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
    a0.Name, a1.Name = "SR0", "SR1"
    a0.Position, a1.Position = V(0, wMax / 2, 0), V(0, -wMax / 2, 0)
    a0.Parent, a1.Parent = c, c
    local life = big and 3.4 or 2.6
    local list = {}
    local function wseq(mult)
      local kp = {}
      for i = 1, #SMOKE_W, 2 do kp[#kp + 1] = NumberSequenceKeypoint.new(SMOKE_W[i], math.clamp(SMOKE_W[i + 1] * k * mult / wMax, 0, 1)) end
      return NumberSequence.new(kp)
    end
    local function add(ws, tr, col, tex, tl)
      local t = Instance.new("Trail")
      t.Name = "SmokeRope"
      t.Attachment0, t.Attachment1 = a0, a1
      if tex then
        t.Texture = tex
        pcall(function() t.TextureMode = Enum.TextureMode.Static end)   -- 一团团钉在世界里，不跟着碎块往前溜
        t.TextureLength = tl
      end
      t.FaceCamera = true
      t.Lifetime = life
      t.MinLength = 0.2
      t.WidthScale, t.Transparency, t.Color = ws, tr, col
      t.LightEmission, t.LightInfluence = 0, 1
      t.Parent = c
      list[#list + 1] = t
      return t
    end
    local col = cs(0, RGB(30, 28, 26), 0.45, RGB(52, 49, 46), 1, RGB(92, 89, 86))
    local core = nil
    for _, nest in ipairs(SMOKE_NEST) do   -- 烟身：每层四成上下不透明，三层叠在中间八成
      local t = add(wseq(nest), seq(0, 0.66, 0.08, 0.6, 0.5, 0.76, 1, 1), col)
      core = core or t
    end
    add(wseq(1.2), seq(0, 0.8, 0.15, 0.58, 0.6, 0.78, 1, 1), cs(0, RGB(46, 43, 40), 1, RGB(104, 100, 96)), TX.SOOT, 3.2 * k)   -- 毛边
    ROPES[core] = { trails = list, a0 = a0, a1 = a1, w = wMax }
    stat.trails = (stat.trails or 0) + #list
    return core
  end
  local function smokeOn(core, on)
    local Rp = core and ROPES[core]
    if not Rp then
      if core then core.Enabled = on end
      return
    end
    for _, t in ipairs(Rp.trails) do t.Enabled = on end
  end
  local function smokeClear(core)
    local Rp = core and ROPES[core]
    for _, t in ipairs(Rp and Rp.trails or { core }) do pcall(function() t:Clear() end) end
  end
  local function smokeScale(core, s)   -- 远处加粗：附着点挪开（只影响新拖出来的那一截）
    local Rp = core and ROPES[core]
    if not Rp then return end
    local h = Rp.w * s / 2
    Rp.a0.Position, Rp.a1.Position = V(0, h, 0), V(0, -h, 0)
  end
  G.wreckSmokeTrail = smokeTrail   -- 测试用；Shards.lua 的带火碎块也用这条烟
  G.wreckSmokeOn, G.wreckSmokeClear, G.wreckSmokeScale = smokeOn, smokeClear, smokeScale
  G.wreckSmokeParts = function(core) return core and ROPES[core] end   -- 测试用
  -- 烧着的碎块拖的火光（12-03）：一道很短的亮带（0.1 秒上下：飞得快时七八格长、往后收成尖、越往后越红越淡），烧完 / 落地就不再拖
  local function glowTrail(c, big)
    local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
    local w = big and 0.7 or 0.4
    a0.Position, a1.Position = V(0, w, 0), V(0, -w, 0)
    a0.Parent, a1.Parent = c, c
    local t = Instance.new("Trail")
    t.Name = "Glow"
    t.Attachment0, t.Attachment1 = a0, a1
    t.FaceCamera = true
    t.Lifetime = big and 0.12 or 0.09
    t.MinLength = 0.05
    t.WidthScale = seq(0, 1, 0.5, 0.55, 1, 0)
    t.Transparency = seq(0, 0.15, 0.5, 0.45, 1, 1)
    t.Color = cs(0, RGB(255, 240, 200), 0.35, RGB(255, 170, 70), 1, RGB(200, 60, 20))
    t.LightEmission, t.LightInfluence = 1, 0
    pcall(function() t.Brightness = 3 end)
    t.Parent = c
    stat.glows = (stat.glows or 0) + 1
    return t
  end
  -- v0：带着的速度（飞机在空中炸开：碎片顺着飞机原来的速度甩出去）；nil 就是原地炸
  --   12-02（用户「飞机爆炸后不符合物理引擎」）：空中炸开的碎块按飞机那套重力（1 g，同残骸、断翼）、带空气阻力（按速度平方，
  --   极限速度一百二十来格 / 秒：碎铁片翻着掉，很快被空气拽慢），原来按地上殉爆的 45 格 / 秒²、没有阻力；
  --   carry：落地撞毁时顺着撞的方向带出去的速度（地上那一套往上炸，再加上它）
  local AIR_G = (G.AD and G.AD.GRAV) or 27.5
  local AIR_K = AIR_G / (120 * 120)
  local function chunks(p, R, k, n, owner, wheels, v0, carry)
    n = N(n, k)
    local room = cap(n + (wheels or 0))
    n = math.min(n, room)
    for i = 1, n do
      local big = i <= 2
      local s = big and V(2.2 + math.random() * 1.4, 0.25, 1.6 + math.random()) or V(0.5 + math.random() * 1.2, 0.18 + math.random() * 0.2, 0.4 + math.random() * 0.9)
      local c = Instance.new((math.random() < 0.35) and "WedgePart" or "Part")
      c.Size = s
      c.CFrame = CF(p + V((math.random() - 0.5) * 3, 1 + math.random() * 2, (math.random() - 0.5) * 3)) * CFrame.Angles(math.random() * 6.28, math.random() * 6.28, math.random() * 6.28)
      c.Material = Enum.Material.CorrodedMetal
      c.Color = RGB(46, 43, 40):Lerp(RGB(70, 62, 52), math.random())
      c.Anchored, c.CanCollide, c.CanQuery, c.CanTouch, c.CastShadow = false, true, false, false, true
      chunkGroup(c)
      pcall(function() c.CustomPhysicalProperties = PhysicalProperties.new(7.8, 0.6, 0.15) end)   -- 钢：重、不怎么弹（模拟器没有这个类型）
      c.Parent = G.fxFolder or workspace
      local vf = lift(c, v0 and AIR_G or nil)
      -- 11-28 用户给了战雷殉爆的截图：烧着的碎块往四面八方甩出一道道弧、拖着浓黑的烟——飞得更高更远（往上 50～95、往旁边 18～55 格 / 秒）
      local ang = math.random() * 6.28
      local hs = 18 + math.random() * 37
      local lv = V(math.cos(ang) * hs, 50 + math.random() * 45, math.sin(ang) * hs)
      if v0 then   -- 空中：往四面八方炸开（不只往上半边），再加上飞机的速度
        lv = V(math.cos(ang) * hs, (math.random() - 0.4) * 70, math.sin(ang) * hs) + v0
      elseif carry then
        lv += carry * (0.7 + 0.6 * math.random())
      end
      local av = V((math.random() - 0.5) * 18, (math.random() - 0.5) * 18, (math.random() - 0.5) * 18)
      pcall(function() c.AssemblyLinearVelocity = lv end)
      pcall(function() c.AssemblyAngularVelocity = av end)
      -- 拖着的火和黑烟：一多半烧着（原来大块 + 四分之一），每块一条烟带（Trail：连成一整道弧，不是一团团的烟——颗粒不算进预算）
      --   + 头上的火、稀稀的几团烟（落地以后接着冒一会儿）
      local f, sm, tr, gl, sk
      local burnT = 2.5 + math.random() * 3
      -- 11-28 晚：原来大块 + 小块各 55% 的机会——运气不好十块里只有三块冒烟（殉爆改成一打中就炸以后测试里正好抽到这一回）；
      --   现在保底：大块、隔一块的小块一定烧，其余三成机会（十块里六七块拖着烟带甩出去）
      if big or i % 2 == 0 or math.random() < 0.3 then
        -- 12-01（用户「爆炸弹出来的零件的尾焰很出戏」）：原来碎块身上挂一团火，火的颗粒留在原地，飞起来拖成一条火尾巴（像流星）——
        --   改成钢板烧红的一点亮（颗粒跟着碎块走：LockedToPart，不拖尾），一两秒就暗；黑烟带照旧拖
        f = emitter(c, { tex = TX.GLOW, rate = big and 6 or 4, secs = math.min(burnT, 2), life = { 0.12, 0.22 }, spd = { 0, 0.3 }, spread = 0,
          size = seq(0, big and 0.9 or 0.55, 1, big and 0.5 or 0.3), tr = seq(0, 0.15, 1, 1), col = cs(RGB(255, 196, 120), RGB(255, 120, 50)),
          le = 1, li = 0, bright = 2.5, prio = 2 })
        pcall(function() f.LockedToPart = true end)
        sm = emitter(c, { tex = TX.SOOT, rate = big and 2 or 1, secs = 11, life = { 1.4, 2.6 }, spd = { 0.5, 2 }, spread = 30, acc = V(0, 3, 0), drag = 0.8, wind = true,
          size = seq(0, big and 1.6 or 1, 1, big and 6 or 4), tr = seq(0, 0.1, 1, 1), col = cs(RGB(255, 255, 255)), rot = 20, prio = 2 })
        tr = smokeTrail(c, big)
        -- 12-03（用户「拖着火光和火花四处炸射出去的一堆零件」）：再拖一道很短的火光（亮带）、一路掉火星（带着碎块三成的速度甩出去、
        --   各自往下落、顺着飞的方向拉成短线）。不是 12-01 去掉的那种火尾巴——那一版是火的颗粒留在原地，拖成又粗又长的一条
        gl = glowTrail(c, big)
        sk = emitter(c, { tex = TX.GLOW, rate = big and 9 or 6, secs = burnT, life = { 0.35, 0.9 }, spd = { 2, 10 }, spread = 180, drag = 0.5, acc = V(0, -36, 0),
          size = seq(0, 0.34, 0.5, 0.2, 1, 0.06), tr = seq(0, 0, 0.7, 0.15, 1, 1), col = cs(0, RGB(255, 244, 200), 0.4, RGB(255, 190, 90), 1, RGB(255, 96, 36)),
          le = 1, li = 0, bright = 3.5, vp = true, sq = seq(0, 1.6, 1, 0.6), prio = 3 })
        pcall(function() sk.VelocityInheritance = 0.3 end)
      end
      table.insert(chunkList, { p = c, f = f, sm = sm, tr = tr, gl = gl, sk = sk, vf = vf, t0 = os.clock(), owner = owner, burnT = burnT, air = v0 ~= nil, m = v0 and massOf(c) or nil })
      stat.chunks += 1
    end
    -- 负重轮（战雷 Drone Age：飞出去的零件里有主动轮、负重轮，拖着烟，落地还会滚）
    for _ = 1, math.min(wheels or 0, math.max(0, room - n)) do
      local w = Instance.new("Part")
      w.Shape = Enum.PartType.Cylinder
      w.Size = V(0.8, 2.2, 2.2)
      w.CFrame = CF(p + V((math.random() - 0.5) * 4, 0.5, (math.random() - 0.5) * 4)) * CFrame.Angles(0, math.random() * 6.28, 0)
      w.Material = Enum.Material.CorrodedMetal
      w.Color = RGB(40, 38, 36)
      w.Anchored, w.CanCollide, w.CanQuery, w.CanTouch, w.CastShadow = false, true, false, false, true
      chunkGroup(w)
      pcall(function() w.CustomPhysicalProperties = PhysicalProperties.new(7.8, 0.5, 0.25) end)
      w.Parent = G.fxFolder or workspace
      local vf = lift(w)
      local ang = math.random() * 6.28
      local hv = 20 + math.random() * 15
      pcall(function() w.AssemblyLinearVelocity = V(math.cos(ang) * hv, 22 + math.random() * 12, math.sin(ang) * hv) end)
      pcall(function() w.AssemblyAngularVelocity = V(0, 0, (math.random() - 0.5) * 30) end)
      local burnT = 3 + math.random() * 2
      local sm = emitter(w, { tex = TX.SOOT, rate = 4, secs = burnT + 1, life = { 1.6, 2.8 }, spd = { 0.5, 2 }, spread = 30, acc = V(0, 3, 0), drag = 0.8, wind = true,
        size = seq(0, 1.2, 1, 5), tr = seq(0, 0.1, 1, 1), col = cs(RGB(255, 255, 255)), rot = 20, prio = 2 })
      table.insert(chunkList, { p = w, sm = sm, vf = vf, t0 = os.clock(), owner = owner, burnT = burnT, wheel = true })
      stat.wheels += 1
    end
  end
  G.wreckChunks = function(p, R, k, n) return chunks(p, R, k, n, nil, 0) end   -- Fx.lua 的 boom（飞机、舰被打爆那一类）也用真碎块
  G.wreckChunkList = function() return chunkList end   -- 测试用
  G.wreckChunkMax = CHUNK_MAX
  -- 碎块每秒看 10 次：落地关恒力、4 秒后定住；火烧几秒灭、烟变稀；没落地的淡掉；残骸没了的收掉
  local chT = 0
  RunService.RenderStepped:Connect(function(dt)
    if #chunkList == 0 then return end
    chT += dt
    if chT < 0.1 then return end
    chT = 0
    local now = os.clock()
    for i = #chunkList, 1, -1 do
      local c = chunkList[i]
      local part = c.p
      if c.dead or not part.Parent then
        table.remove(chunkList, i)
      else
        local age = now - c.t0
        if c.f and age > c.burnT and c.f.Enabled then c.f.Enabled = false end
        if c.sk and c.sk.Enabled and (age > c.burnT or (c.land and now - c.land > 0.8)) then c.sk.Enabled = false end   -- 火星：烧完 / 落地一会儿就不掉了
        if c.gl and c.gl.Enabled and (age > c.burnT or c.land) then c.gl.Enabled = false end                              -- 火光亮带：烧完 / 落地不再拖
        if c.tr and c.tr.Enabled and (age > c.burnT + 1.5 or (c.land and now - c.land > 0.5)) then smokeOn(c.tr, false) end   -- 烧完 / 落地：不再拖新的烟
        if c.sm and not c.smThin and age > c.burnT + 1 then
          c.smThin = true
          c.sm.Rate = c.wheel and 0 or math.min(c.sm.Rate, 1.5)
        end
        if c.sm and age > 11 and c.sm.Enabled then c.sm.Enabled = false end
        if not c.land then
          local pos = part.Position
          local vel = V()
          pcall(function() vel = part.AssemblyLinearVelocity end)
          if c.air and c.vf and c.m then   -- 空中的碎块：重力抵到 1 g，再加按速度平方的空气阻力（每 0.1 秒按现在的速度重算）
            c.vf.Force = V(0, c.m * (workspace.Gravity - AIR_G), 0) - vel * (c.m * AIR_K * vel.Magnitude)
          end
          -- 落在房顶、车壳上的（不在地面）：慢下来半秒也算落地
          if age > 1 and vel.Magnitude < 3 then c.slow = (c.slow or 0) + 0.1 else c.slow = 0 end
          if (age > 0.3 and pos.Y < groundAt(pos) + 2.5 and vel.Y < 2) or c.slow >= 0.5 then
            c.land = now
            if c.vf then c.vf.Enabled = false end
            if Map.height(pos.X, pos.Z) < -0.5 then   -- 掉进海里：沉了
              killChunk(c)
            end
          elseif age > 9 and not c.fade then   -- 一直没落地（卡在半空）：淡掉
            c.fade = true
            TweenService:Create(part, TweenInfo.new(2.5), { Transparency = 1 }):Play()
            Debris:AddItem(part, 2.6)
          end
        elseif not c.rest and now - c.land > 4 then
          local sp = 0
          pcall(function() sp = part.AssemblyLinearVelocity.Magnitude end)
          if sp < 4 or now - c.land > 7 then
            c.rest = now
            part.Anchored = true
            part.CanCollide = false
            if c.vf then c.vf:Destroy() c.vf = nil end
            stat.anchored += 1
            if not c.owner then   -- 没有残骸跟着的（飞机、舰的碎块）：再留几秒淡掉
              task.delay(4, function()
                if part.Parent then TweenService:Create(part, TweenInfo.new(2.5), { Transparency = 1 }):Play() end
              end)
              Debris:AddItem(part, 6.6)
            end
          end
        elseif c.rest and c.owner and not c.owner.Parent then   -- 残骸没了：一起收掉
          killChunk(c)
        end
      end
    end
  end)

  -- ⑤ 车里剩下的弹一发一发殉爆（越来越稀）；舱口往外蹿火（前几秒）
  local function cookOff(v, base, L, W, H, k, d)
    local n = N(9, math.min(1, k + 0.2))
    local t = 0.35
    for i = 1, n do
      t += 0.25 + math.random() * 0.55 * (1 + i / n)
      task.delay(t, function()
        if not (v.M and v.M.model and v.M.model.Parent) then return end
        local q = base.Position + base.RightVector * ((math.random() - 0.5) * W * 0.6) + base.LookVector * ((math.random() - 0.5) * L * 0.6) + V(0, H * (0.75 + math.random() * 0.35), 0)
        local bigOne = (i % 4 == 0)
        local var = bigOne and "B" or nil
        if G.flash then G.flash(q, RGB(255, 186, 110), bigOne and 34 or 20, bigOne and 7 or 4, 0.18, DAY) end
        VL.emit("wPopFlash", 1, CF(q), 1, var)
        VL.emit("wPopSpark", 1, upCF(q, UP), bigOne and 48 or 24, var)   -- 12-05「要有大量火星子」：原来 22 / 10
        SPK.pop(q, k, bigOne)
        VL.emit("wPopFire", 1, upCF(q, UP), bigOne and 9 or 5, var)
        VL.emit("wPopSmoke", 1, upCF(q, UP), bigOne and 5 or 3, var)
        pop(q, d, bigOne)
        stat.pops += 1
        -- 12-03：远处那一层（吊舱里）也闪这一下；大的那几下、三成的小的往外崩一两块带火的小碎块
        local pev = G.farFx and G.farFx.pop(q) or nil
        if G.shards and (bigOne or math.random() < 0.3) then
          G.shards.burst(q, { n = bigOne and 2 or 1, v0 = 24, v1 = 58, burn = { 0.8, 2.2 }, size = 0.7, owner = v.M.model, keep = 5, ev = pev })
        end
      end)
    end
  end
  local function hatchJet(base, H, secs, strong)
    local p = base.Position + V(0, H + 0.5, 0)
    local h = holder(CFrame.lookAt(p, p + V(0, 1, 0)))
    -- 12-05：殉爆的那根（strong）照战雷的座圈火柱——一个车高上下、三四米粗的一团团火往上翻（原来 6 格粗、十来格高的一道细火）：
    --   每团 4.5 → 11 → 5 格、初速 22～44、活 0.6～1.15 秒（冲二三十格高）；柱顶接一股黑烟
    local f = emitter(h, { tex = TX.FIRE, rate = strong and 24 or 16, secs = secs + secs * 1.2 * 0.3, life = strong and { 0.6, 1.15 } or { 0.45, 0.9 },
      spd = { strong and 22 or 9, strong and 44 or 18 }, spread = strong and 16 or 14,
      dir = Enum.NormalId.Front, drag = 1.5, acc = V(0, 8, 0), size = strong and seq(0, 4.5, 0.4, 11, 1, 5) or seq(0, 2.6, 0.4, 4, 1, 1.5), tr = seq(0, 0.05, 0.7, 0.35, 1, 1),
      col = cs(0, FIRE_WHITE, 0.3, FIRE_PALE, 0.6, FIRE_MID, 1, FIRE_DARK), le = 0.95, li = 0, bright = 3.5, rot = 80, z = 2, prio = 1 })
    stat.jets += 1
    task.delay(secs, function() f.Rate = f.Rate * 0.3 end)
    task.delay(secs * 2.2, function() f.Enabled = false end)
    if strong then   -- 12-05「要有大量火星子」：座圈里的发射药接着烧——一股火星喷泉往上窜，头两秒最密，之后越来越稀
      local sp = emitter(h, { tex = TX.GLOW, rate = 60, secs = secs * 0.9, life = { 0.9, 2.2 }, spd = { 45, 125 }, spread = 30, dir = Enum.NormalId.Front,
        drag = 0.6, acc = V(0, -34, 0), size = seq(0, 0.5, 1, 0.14), tr = seq(0, 0, 0.8, 0.2, 1, 1), col = cs(RGB(255, 240, 196), RGB(255, 150, 66)),
        le = 1, li = 0, bright = 4, vp = true, sq = seq(0, 1.8, 1, 0.8), prio = 3, wt = 0.35 })
      task.delay(secs * 0.55, function() sp.Rate = sp.Rate * 0.5 end)
      task.delay(secs, function() sp.Rate = sp.Rate * 0.4 end)
      task.delay(secs * 1.7, function() sp.Enabled = false end)
      stat.fount = (stat.fount or 0) + 1
      local sm = emitter(h, { tex = TX.SOOT, rate = 5, secs = secs * 1.6, life = { 3, 5.5 }, spd = { 10, 20 }, spread = 16, dir = Enum.NormalId.Front,
        drag = 0.9, acc = V(0, 5, 0), wind = true, rot = 18, wup = true, size = seq(0, 6, 0.3, 13, 1, 22), tr = seq(0, 1, 0.12, 0.12, 0.6, 0.35, 1, 1),
        col = cs(RGB(72, 60, 50), RGB(110, 106, 102)), li = 1, prio = 2 })
      task.delay(secs * 1.6, function() sm.Enabled = false end)
    end
    -- 12-06 夜（用户「爆炸效果也有 bug」，查出来的一处）：柱顶那股黑烟最后一团要活 5.5 秒（发到 1.6 × secs 为止），
    --   原来这个挂点在 2.2 × secs + 1.2 秒就删——火柱烧到一半，上面的黑烟整团一下子没了。等最后一团烟自己散完再删
    Debris:AddItem(h, strong and (secs * 1.6 + 5.5 + 0.5) or (secs * 2.2 + 1.2))
  end

  -- ⑥ 车身的大火、烟柱：View.lua 的 fire / black 发射器（平时关着）调粗、调黑、升高、顺风；fire 的贴图本身暗：LightInfluence 0 + Brightness 3；
  --   black 换成深灰的烟贴图、受光照、跟着风。
  --   镜头 60 格内黑烟小一号（审查 7：原来是改 Size——Size 是整条曲线，一改连已经在飘的四十来颗一起缩放，走过那条线整根烟柱一下变小）：
  --   两个发射器，M.black 远处那根、M.blackN 小一号的那根，View.lua 按远近换着喷（G.wreckBlackRate：一个给 Rate、另一个 0）
  --   每辆车稳定时（View.lua 的节奏，用户 11-28「然后有浓烈的烟雾我持续冒」）：前 60 秒 fire 30 + black 8，60 秒后 14 + 7，150 秒以后 5 + 5 一直冒到残骸没了；
  --   同时冒浓烟的最多 10 处，再早的 black 2.5（还是一根烟柱）
  local function blackRate(M, r, near)
    if r ~= nil then M.blackRate = r end
    if near ~= nil then M.blackIsNear = near end
    local rr = M.blackRate or 0
    local b, bn = M.black, M.blackN
    local useN = M.blackIsNear == true and bn ~= nil
    if b and b.Rate ~= (useN and 0 or rr) then b.Rate = useN and 0 or rr end
    if bn and bn.Rate ~= (useN and rr or 0) then bn.Rate = useN and rr or 0 end
  end
  G.wreckBlackRate = blackRate
  -- 热像里的烟（12-28 第一百零九包，用户吊舱里实拍「烟雾…做的也不真实」：白热画面里残骸上面一大团死黑）：
  --   热像看的是温度，烟里那点碳挡不住长波红外——刚从火里出来的一截是热的（白热里亮、黑热里暗），往上几米就凉成和背景差不多的一层淡灰，看得见后面。
  --   离开热像原样换回来；开着的时候隔半秒再过一遍，新建的发射器也换
  local COOL = { whot = { RGB(236, 236, 236), RGB(120, 120, 120) }, bhot = { RGB(24, 24, 24), RGB(120, 120, 120) } }
  local kept, heatT = setmetatable({}, { __mode = "k" }), 0
  local function heat(pe, mode)
    local k = kept[pe]
    if not mode then
      if k then pe.Texture, pe.Color, pe.Transparency, pe.LightInfluence = k[1], k[2], k[3], k[4] end
      return
    end
    if k and k.mode == mode then return end
    k = k or { pe.Texture, pe.Color, pe.Transparency, pe.LightInfluence }
    k.mode = mode
    kept[pe] = k
    local kp = {}
    for i, q in ipairs(k[3].Keypoints) do kp[i] = NumberSequenceKeypoint.new(q.Time, 1 - (1 - q.Value) * ((q.Time < 0.12) and 0.8 or 0.34)) end
    pe.Texture, pe.LightInfluence = TX.SMOKE, 0
    pe.Color = cs(0, COOL[mode][1], 0.16, COOL[mode][2], 1, COOL[mode][2])
    pe.Transparency = NumberSequence.new(kp)
  end
  function G.thermalSmoke(mode)
    if G.simFx and G.simFx.thermal then G.simFx.thermal(mode) end
    local now = os.clock()
    if mode and now < heatT then return end
    heatT = now + 0.5
    if not mode then
      for pe in pairs(kept) do heat(pe, nil) end
      table.clear(kept)
      return
    end
    for _, v in pairs(G.views or {}) do
      local M = v.M
      if M and M.black then heat(M.black, mode) end
      if M and M.blackN then heat(M.blackN, mode) end
    end
    VL.each(function(pe, o) if o.tex == TX.SMOKE or o.tex == TX.SOOT then heat(pe, mode) end end)
  end
  local function prepBurn(M)
    local f, b = M.fire, M.black
    if f and not M.burnPrep then
      f.LightEmission, f.LightInfluence, f.Brightness = 0.9, 0, 3
    end
    if b and not M.burnPrep then
      b.Texture = TX.SOOT
      b.LightInfluence = 1
      b.Color = cs(RGB(255, 255, 255))
      b.Drag = 0.35
      pcall(function() b.WindAffectsDrag = true end)
      local ok, bn = pcall(function() return b:Clone() end)   -- 近处那根（小一号）：同一个零件上，平时不喷
      if ok and bn then
        bn.Name = "BlackNear"
        bn.Rate = 0
        bn.Parent = b.Parent
        M.blackN = bn
      end
    end
    M.burnPrep = true
  end
  G.wreckPrepBurn = prepBurn
  local function heavyBurn(M, strong)
    prepBurn(M)
    if strong and G.simFx and G.simFx.burn then task.delay(1.2, function() G.simFx.burn(M, 0.85) end) end   -- 火和黑烟换成流体模拟的一圈连续帧
    local f, b, bn = M.fire, M.black, M.blackN
    if f then
      f.Size = seq(0, strong and 6 or 4.5, 0.4, strong and 9 or 7, 1, 2)
      f.Lifetime = NumberRange.new(0.5, 1.0)
      f.Speed = NumberRange.new(5, 11)
      f.SpreadAngle = Vector2.new(25, 25)
      f.Acceleration = V(0, 7, 0)
      f.Transparency = seq(0, 0.05, 0.6, 0.35, 1, 1)
      f.Color = cs(0, FIRE_WHITE, 0.25, FIRE_PALE, 0.55, FIRE_MID, 1, FIRE_DARK)
      f.RotSpeed = NumberRange.new(-60, 60)
      f.Rotation = NumberRange.new(0, 360)
    end
    local acc = V(0, 2.4, 0)
    if VL.wind().Magnitude < 0.5 then acc = V(2.6, 2.4, 1.2) end   -- 地图没设风：照旧写死顺风歪过去
    -- 烟柱（11-28 用户「浓烈的烟雾我持续冒」）：粗一点、高一点（活 5.5～8.5 秒、往上冲得快一点，四五十米高的一根），越往上越大越淡、顺风歪
    local s0, s1, s2 = strong and 7 or 5, strong and 16 or 12, strong and 42 or 31   -- 11-28 晚：最上面 50 → 42 格（卡：烟团越大要画的像素越多）
    for _, e in ipairs({ b or false, bn or false }) do
      if e then
        local kk = (e == bn) and 0.7 or 1
        e.Lifetime = NumberRange.new(5.5, 8.5)
        e.Speed = NumberRange.new(9, 15)
        e.SpreadAngle = Vector2.new(12, 12)
        e.Acceleration = acc
        e.Size = seq(0, s0 * kk, 0.25, s1 * kk, 1, s2 * kk)
        e.Transparency = seq(0, 0.05, 0.3, 0.1, 0.75, 0.5, 1, 1)
        e.RotSpeed = NumberRange.new(-12, 12)
        e.Rotation = NumberRange.new(0, 360)
      end
    end
    if b then
      local r = b.Rate + ((bn and bn.Rate) or 0)
      local BR = G.wreckBurnRates   -- 殉爆、烧毁的：烟柱至少是头一分钟那一档（转盘车先烧那几秒是 6）
      if strong and BR then r = math.max(r, BR.black[1]) end
      blackRate(M, r)
    end
  end

  -- 样子 A / B / C：按车的编号定（大家看到的一样）
  local function styleOf(v)
    -- 编号先按字符串散列（同 WtDamage.cookSecs），再乘黄金分割常数取小数：相邻的编号也分得开，各个客户端算出来一样
    local h = 0
    for ch in tostring(v.id or ""):gmatch(".") do h = (h * 31 + string.byte(ch)) % 1000003 end
    local x = ((h * 2654435761) % 4294967296) / 4294967296
    return (x < 0.5 and "A") or (x < 0.78 and "B") or "C"
  end
  G.wreckStyleOf = styleOf

  -- 转盘车先烧的那两个舱口：炸开以后火小到四分之一、烟 2 颗每秒（只做一次）
  local function cookJetsDown(jets)
    if not jets or jets.done then return end
    jets.done = true
    for _, j in ipairs(jets) do
      if j.f.Parent then
        j.f.Rate = j.f.Rate * 0.25
        j.s.Rate = 2
      end
    end
  end
  -- 转盘车殉爆前先烧（用户 11-26「部分弹药架在下面的坦克被干掉炮塔飞起来吧 然后要先着火再飞」）：发射药一着火，
  --   车长、炮长两个舱口往上喷火（越烧越旺、越喷越高），里面噼啪乱响、火星乱溅，火光一闪一闪，黑烟往上冒；
  --   secs 秒后 View.lua 掀炮塔、G.wreckFx 画大火球（同一刻）——炸开那一刻舱口的火小到四分之一接着烧（这辆车不再另加 hatchJet）
  function G.wreckCook(v, base, secs)
    local d0 = v.def or {}
    local M = v.M or {}
    if not base then return end
    local L, W, H = d0.L or 20, d0.W or 10, d0.hullH or (d0.H or 8) * 0.6
    local tp = d0.turret and d0.turret.pivot
    local top = base.Position + V(0, (tp and tp.Y or H) + (d0.turret and 2.2 or 0.6), 0)
    local p = base.Position + V(0, H * 0.7, 0)
    local k, d = lod(p)
    if d > 4000 then return end   -- 太远：不接手（没设 v.cookJets）——View.lua 照别的残骸马上把车身的火、黑烟烧起来
    stat.cook = (stat.cook or 0) + 1
    prepBurn(M)
    v.cookJets = true
    -- 两个舱口：炮塔顶左右各一个（按车宽）
    local jets = {}
    for _, sx in ipairs({ -0.22, 0.2 }) do
      local q = top + base.RightVector * (W * sx) - base.LookVector * (L * 0.02)
      local h = holder(CFrame.lookAt(q, q + V(0, 1, 0)))
      local f = emitter(h, { tex = TX.FIRE, rate = 10, secs = secs + 5, life = { 0.35, 0.7 }, spd = { 6, 12 }, spread = 10, dir = Enum.NormalId.Front,
        drag = 1.4, acc = V(0, 8, 0), size = seq(0, 1.6, 0.4, 3, 1, 1), tr = seq(0, 0.05, 0.7, 0.35, 1, 1),
        col = cs(0, FIRE_WHITE, 0.3, FIRE_PALE, 0.6, FIRE_MID, 1, FIRE_DARK), le = 0.95, li = 0, bright = 3.5, rot = 80, z = 2, prio = 1 })
      local s2 = emitter(h, { tex = TX.SOOT, rate = 3, secs = secs + 5, life = { 2.5, 4 }, spd = { 5, 9 }, spread = 14, drag = 1, acc = V(0, 4, 0), wind = true,
        size = seq(0, 2, 1, 10), tr = seq(0, 0.1, 1, 1), col = cs(RGB(255, 255, 255)), rot = 15, prio = 2 })
      table.insert(jets, { h = h, f = f, s = s2, r = -1 })
      Debris:AddItem(h, secs + 5)
    end
    v.cookJetList = jets   -- 炸开那一刻（G.wreckFx）马上小下去，不等下面那圈 0.25 秒一看
    -- 越烧越旺：喷得越来越高、越来越密（每 0.25 秒看一次、变化过一成才写；原来每 0.1 秒改一遍）
    local t0 = os.clock()
    VL.rateK(2 * 30, secs, 0.7, 1)   -- 越烧越旺那段多出来的（平均每个舱口多 30 颗 / 秒）也记进全局预算
    task.spawn(function()
      while os.clock() - t0 < secs and not jets.done do
        local q = math.clamp((os.clock() - t0) / secs, 0, 1)
        for _, j in ipairs(jets) do
          local r = 10 + 46 * q
          if j.f.Parent and math.abs(r - j.r) > j.r * 0.1 then
            j.r = r
            j.f.Rate = r
            j.f.Speed = NumberRange.new(6 + 18 * q, 12 + 30 * q)
            j.f.Size = seq(0, 1.6 + 1.6 * q, 0.4, 3 + 4 * q, 1, 1.4)
            j.s.Rate = 3 + 6 * q
          end
        end
        task.wait(0.25)
      end
      cookJetsDown(jets)   -- 炸开那一下之后火小下去（大火由 heavyBurn 接着烧）；G.wreckFx 那边先到就已经小下去了
    end)
    -- 里面噼啪：零星的小殉爆（火星、闪一下、一声脆响），越到后面越密
    local t = 0.15
    while t < secs - 0.15 do
      local tt = t
      task.delay(tt, function()
        if not (M.model and M.model.Parent) then return end
        local q = top + base.RightVector * ((math.random() - 0.5) * W * 0.5) + V(0, -1 + math.random(), 0)
        VL.emit("wCrackle", 1, upCF(q, UP), N(14, k))
        if G.flash then G.flash(q, RGB(255, 170, 90), 18, 3, 0.12) end
        pop(q, d, false)
      end)
      t += 0.45 - 0.25 * (t / secs) + math.random() * 0.2
    end
    -- 车身也烧起来（View.lua 的 fire / black：先小、炸开以后 heavyBurn 调大）
    if M.fire then M.fire.Rate = 14 end
    if M.black then blackRate(M, 6) end
  end

  local liveBig = 0
  local LEAD = 0.06   -- 火星先出，大火球晚这么久（12-03「要炮弹击中先有火花 再有各种」）
  -- 一串连着的亮点：secs 秒里每帧往同一个方向喷一颗（初速几乎一样），在天上排成一条弧线
  -- 12-06 夜（用户「为什么那个爆炸的火花是一个动图 非常诡异」）：「一串连着的亮点」不再喷——一帧一颗、同一个方向同一个初速，
  --   排成一条整整齐齐往前走的点线，看着就是一张循环的动图。火星只留各自随机方向、速度、寿命的那几层（wSpark、wStreak、wEmber、wSparkRing）
  function SPK.jet() end
  -- 殉爆 / 大爆炸那一下的火星全套。R 火球半径、k 画质和远近的倍数、tl 远近档（1：400 格内全套；2：不要那几串亮点；3：只留往上的一股）、
  --   m 分量（1 = 殉爆）、H 车体多高（贴地那一圈喷在哪）
  function SPK.storm(p, R, k, tl, m, H)
    VL.emit("wSpark", 1, upCF(p, UP), N(110 * m, k))
    if tl > 2 then return end
    VL.emit("wStreak", 1, upCF(p, UP), N(60 * m, k))
    VL.emit("wSparkRing", 1, lookCF(p + V(0, (H or 6) * 0.15, 0), V(1, 0, 0)), N(36 * m, k))
    local q, at = R / 14, p + V(0, R * 0.2, 0)
    VL.emit("wEmber", q, upCF(at, UP), N(140 * m, k))   -- 小火星分三拍：跟着火球一层层往外冒，不是一下子全出来
    task.delay(LEAD + 0.1, function() VL.emit("wEmber", q, upCF(at, jit(UP, 14)), N(120 * m, k)) end)
    task.delay(0.36, function() VL.emit("wEmber", q, upCF(at + V(0, R * 0.25, 0), jit(UP, 18)), N(100 * m, k)) end)
    if tl > 1 then return end
    for _ = 1, math.max(1, math.floor(6 * m * math.min(1, k) + 0.5)) do
      task.delay(xr(0, 0.3), function() SPK.jet(p, jit(UP, 48), xr(80, 135), xr(0.3, 0.5)) end)
    end
  end
  -- 车里的弹一发发殉爆：每一下带一小把飘着的小火星，大的那几下再窜一串亮点
  function SPK.pop(q, k, big)
    VL.emit("wEmber", big and 0.5 or 0.32, upCF(q, UP), N(big and 40 or 20, k))
    if big then SPK.jet(q, jit(UP, 40), xr(70, 110), xr(0.16, 0.26)) end
  end
  G.wreckLead = LEAD
  -- 远处的残骸接着烧（12-03）：车身上常喷的那几个发射器（View.lua 的 fire / black）离镜头远了引擎不画——吊舱里看打爆的车没有火、没有烟柱。
  --   这里一下下喷（走发射器池，VfxLib 缩小了摆在镜头跟前画）：火苗一秒十来颗、黑烟一秒一两团，烧到残骸收走 / secs 秒；
  --   镜头离近了（不算远处了）就不喷——那时候车身上的发射器看得见了
  VL.def("wfFire", function(q)
    local R = 14 * q
    return { tex = TX.FIRE, life = { 0.5, 1.0 }, spd = { R * 0.35, R * 0.8 }, spread = 22, drag = 1.2, acc = V(0, R * 0.5, 0), rot = 70,
      size = seq(0, R * 0.3, 0.4, R * 0.5, 1, R * 0.14), tr = seq(0, 0.05, 0.6, 0.3, 1, 1), col = cs(0, FIRE_WHITE, 0.25, FIRE_PALE, 0.55, FIRE_MID, 1, FIRE_DARK),
      le = 0.9, li = 0, bright = 3.5, z = 1, box = V(R * 0.5, R * 0.1, R * 0.5), prio = 2, site = false }
  end)
  VL.def("wfSmoke", function(q)
    local R = 14 * q
    return { tex = TX.SOOT, life = { 5.5, 8.5 }, spd = { R * 0.55, R * 0.9 }, spread = 12, drag = 0.35, acc = V(0, 2.4, 0), wind = true, rot = 12, wup = true,
      size = seq(0, R * 0.42, 0.25, R * 0.95, 1, R * 2.5), tr = seq(0, 0.05, 0.3, 0.1, 0.75, 0.5, 1, 1), col = cs(RGB(255, 255, 255)), prio = 2, site = false }
  end)
  local farBurns = 0
  local function farBurn(model, p, R, secs)
    if not model or farBurns >= 8 then return end
    farBurns += 1
    stat.farBurn = (stat.farBurn or 0) + 1
    local q = math.clamp(R / 14, 0.8, 2)
    local cfF, cfS = upCF(p, UP), upCF(p + V(0, R * 0.3, 0), UP)
    task.spawn(function()
      local t0, i = os.clock(), 0
      while os.clock() - t0 < secs and model.Parent do
        if G.farFx and G.farFx.on(p) then
          i += 1
          VL.emit("wfFire", q, cfF, 3)
          if i % 2 == 0 then VL.emit("wfSmoke", q, cfS, 1) end
        end
        task.wait(0.3)
      end
      farBurns -= 1
    end)
  end
  -- 远处的这一处：给 FarBoom 登记（带火的碎块远处由它画亮点；那辆车的替身先收起来一秒多），残骸接着烧。
  --   返回那一处；不算远处返回 nil
  local function farKill(model, p, R)
    local FB = G.farFx
    if not FB then return nil end
    local ev = FB.blast(p, R, { wreck = true })
    if not ev then return nil end
    farBurn(model, p, R, 40)
    return ev
  end
  -- 带火的碎块（Shards.lua）：殉爆时跟着大火球一起往四面八方炸出去；far：远处那一层的那一处（那边只画亮点和亮线，多给几块）
  local function burning(p, R, model, far, n, o)
    local SH = G.shards
    if not SH then return end
    o = o or {}
    o.n, o.big = n or (far and 12 or 9), o.big or 2
    o.v0, o.v1 = o.v0 or 38, o.v1 or 98
    o.burn = o.burn or { 2.5, 6 }
    o.owner, o.ev, o.spread = model, far, o.spread or R * 0.2
    SH.burst(p, o)
  end
  -- v：View.lua 的车（v.M 模型、v.def 型号）；why：服务器的 WtWhy（"ammo" 殉爆、"fire" 烧毁、"crew" 乘员打光、nil 老式血量打光）；base：车底的 CFrame
  function G.wreckFx(v, why, base)
    local d0 = v.def or {}
    local M = v.M or {}
    if not base then return end
    local L, W, H = d0.L or 20, d0.W or 10, d0.hullH or (d0.H or 8) * 0.6
    local p = base.Position + V(0, H * 0.7, 0)
    local k, d, tl = lod(p)
    local ammo = why == "ammo" or (why == nil and d0.cat == "tank")
    -- 太远不画——除非算远处（VfxLib 把远处的粒子缩小了摆在镜头跟前画，12-03：原来 6000 格以外整个不画）
    if d > 6000 and not (G.farFx and G.farFx.on(p)) then return end
    if ammo then
      -- 火球半径（格）：用户 11-28 给了战雷殉爆的截图（离得近时火球占满大半个屏幕）——原来车长的 0.55 倍（主战坦克 11 格、约 4 米）太小，
      --   改成约一个车长（主战坦克 20 格上下、约 7 米）；各层的速度、大小都按它放大，颗数不变（第一秒的预算照旧）
      local R = math.clamp(math.max(L, W) * 1.0, 13, 28)
      stat.lastR = R
      local style = G.wreckStyleOverride or styleOf(v)
      stat.big += 1
      stat.style[style] = (stat.style[style] or 0) + 1
      stat.last = style
      -- 12-03（用户「要炮弹击中先有火花 再有各种 以及拖着火光和火花四处炸射出去的一堆零件」）：分三拍——
      --   ① 0 秒：白闪 + 一大把火星先迸出来（座圈往上一股 wSpark、贴着车身往四周一圈 wSparkRing）
      --   ② LEAD 秒（0.06，三四帧）：大火球、贴地冲击波和扬尘；钢板碎块、带火的碎块跟着火球一起炸出去
      --   ③ 之后：连爆的后几下（样子 C）、车里的弹一发发殉爆（cookOff：殉爆的那几下也往外崩带火的小碎块）
      flashAt(p, R, d)
      if tl <= 3 then SPK.storm(p, R, k, tl, 1, H) end   -- 12-05「要有大量火星子」：原来一股 28 颗 + 一圈 16 颗
      local far = farKill(M.model, p, R)   -- 算远处的：登记一下（碎块的亮点、收起替身）、残骸接着烧
      thump(p, d)
      local chunkOk = d < 1500 and liveBig < 3
      if chunkOk then
        liveBig += 1
        task.delay(16, function() liveBig -= 1 end)
      end
      local wheels = (d0.arch == "tracked") and (1 + ((style == "C") and 1 or 0)) or 0
      task.delay(LEAD, function()
        -- 12-28 体积烟火（SimFx.lua）：大火球用流体模拟的，接着弹药舱喷火柱；没有的话照旧粒子
        local gp = V(p.X, math.max((G.Map and G.Map.fxTop and G.Map.fxTop(p).Y) or 0, base.Position.Y - 1), p.Z)
        local sim = G.simFx and tl <= 3 and G.simFx.boom(gp + V(0, H * 0.35, 0), R * 0.82) or nil
        if sim then
          G.simFx.cook(gp + V(0, H * 0.8, 0), math.clamp(L / 19, 0.7, 1.5), { delay = 0.55, fadeIn = 0.35 })
        elseif tl <= 3 then fireball(p, R, k, style, L, true) end
        if tl <= 2 then groundRing(p, R, k) end
        if chunkOk then chunks(p, R, k, 14, M.model, wheels) end
        if far or tl <= 2 then burning(p, R, M.model, far) end
      end)
      if v.cookJets then cookJetsDown(v.cookJetList) else hatchJet(base, H, 3.5, true) end   -- 转盘车先烧的那两个舱口还在喷：小下去接着喷，不另加
      cookOff(v, base, L, W, H, k, d)
      if G.shake then
        local shR = 260
        if d < shR then G.shake(0.9 * (1 - d / shR)) end
      end
      heavyBurn(M, true)
      -- 车身大火先小一点（第一秒火球、碎块、舱口火柱都在喷），两秒半以后照 View.lua 的节奏烧到头一分钟那一档（G.wreckBurnRates.fire[1]）
      if M.fire then
        M.fire.Rate = 10
        task.delay(2.5, function()
          local full = (G.wreckBurnRates and G.wreckBurnRates.fire[1]) or 26
          if M.fire and M.fire.Parent and not v.burnt1 and M.fire.Rate < full then M.fire.Rate = full end
        end)
      end
    elseif why == "fire" then
      local q = base.Position - base.LookVector * L * 0.3 + V(0, H, 0)   -- 发动机舱在后面
      VL.emit("wFireBurst", 1, upCF(q, UP), N(18, k))
      VL.emit("wFireSmoke", 1, upCF(q, UP), N(10, k))
      if G.flash then G.flash(q, RGB(255, 170, 90), 30, 5, 0.4, DAY) end
      hatchJet(base, H, 2.5, false)
      heavyBurn(M, true)
      if G.farFx and G.farFx.on(q) then farBurn(M.model, q, 14, 40) end   -- 远处：接着烧的火和烟（车身上的发射器离远了引擎不画）
    else   -- 乘员打光：车停下、一缕黑烟
      VL.emit("wCrewSmoke", 1, upCF(p, UP), N(6, k))
      heavyBurn(M, false)
    end
    -- （烧着的车壳上方的热气不做：12-01 做过一版玻璃团往上飘，用户「坦克爆炸目前是在冒泡泡」，拆了——见 VfxLib.lua「热浪：不做」）
    -- 地面烧焦（殉爆、烧毁的）：跟着残骸的模型，残骸没了一起没
    if (ammo or why == "fire") and M.model then
      local ok = pcall(scorch, base, L, W, M.model)
      if not ok then scorch(base, L, W) end
    end
  end

  ---------------------------------------------------------------- 飞机、直升机被打掉（用户 11-28 夜「目前直升机爆炸效果也弄的跟坦克一样吧」）
  -- 用户又发了战雷 P-61 那段的截图：被 20 毫米机炮打中的轰炸机一团团火球连着炸开（白热的芯、橙红翻滚的火、外面裹着黑烟），
  --   机翼从中间断开，碎片四散、拖着一道道黑烟往下掉。服务器的 WreckWhy（Air.lua onDeath）说怎么没的：
  --   blast 空中炸开（这里 airBlastFx）→ 残骸带着一大团火往下掉 → 砸到地上照坦克殉爆（airCrashFx）；
  --   burn 着火掉、wing 断翼 / 旋翼没了、ko 飞行员昏迷、crash 撞地：空中不炸，落地照坦克殉爆
  local function wingSpan(d0)
    local w = d0.wing
    if w and w.xt then return w.xt * 2 end
    if d0.rotor and d0.rotor.r then return d0.rotor.r * 2 end
    return (d0.L or 20) * 0.8
  end

  -- 空中炸开：固定翼 4～5 团、直升机 3～4 团火球，沿着机身、机翼错开，0～0.5 秒里一团团炸开（跟着飞机往前挪一点，拉成一串）；
  --   每团是坦克殉爆那几层（白热的芯、火球芯、翻滚的火、黑烟、外沿的烟），黑烟留在空中慢慢散；四面八方一大把火星；
  --   十来块碎片带着飞机的速度甩出去、拖黑烟；固定翼一边外翼断开翻滚着掉、直升机桨叶甩飞（WtAir.lua G.airBreakApart）
  function G.airBlastFx(v, W)
    local d0 = v.def or {}
    local cf = v.cf
    if not cf then return end
    local p = cf.Position
    local k, d, tl = lod(p)
    local heli = d0.kind == "heli"
    local L = d0.L or 20
    local span = wingSpan(d0)
    local R = math.clamp(L * (heli and 0.55 or 0.45), 8, 16)   -- 一团火球的半径（格）
    local vel = (W and W.vel) or V()
    -- 12-03：带火的碎片带着飞机的速度甩出去（远处由 FarBoom 画亮点）；原来 7000 格以外不画，算远处的（VfxLib 缩小了画）照样画
    local far = G.farFx and G.farFx.blast(p, R, { wreck = true }) or nil
    if far or tl <= 2 then
      task.delay(LEAD, function()
        burning(p, R, nil, far, far and 10 or 6, { big = 1, v0 = 25, v1 = 80, axis = UP, deg = 180, carry = vel * 0.8, burn = { 2.5, 5 }, keep = 5 })
      end)
    end
    if d > 7000 and not far then return end
    stat.airBlast = (stat.airBlast or 0) + 1
    stat.lastAirBlastR = R
    flashAt(p, R * 1.5, d)
    thump(p, d)
    local nb = (heli and 3 or 4) + ((math.random() < 0.5) and 1 or 0)
    if tl >= 3 then nb = 2 end
    stat.lastAirBlastN = nb
    local t = 0
    for i = 1, nb do
      local wide = heli and (d0.W or 8) * 1.6 or span * 0.75   -- 直升机沿着机身（不按桨盘），固定翼沿着机翼
      local off = (i == 1) and V() or cf:VectorToWorldSpace(V((math.random() - 0.5) * wide, (math.random() - 0.5) * L * 0.15, (math.random() - 0.5) * L * 0.6))
      if i > 1 then t += 0.06 + math.random() * 0.12 end
      local tt = t
      local function go()
        local q = p + off + vel * tt * 0.7
        local m = (i == 1) and 0.8 or 0.5
        local qq = R * ((i == 1) and 1 or (0.7 + 0.35 * math.random())) / 14
        VL.emit("wHeart", qq, CF(q), N(3 * m, k))
        VL.emit("wCore", qq, CF(q), N(12 * m, k), "A")
        VL.emit("wFire", qq, CF(q), N(20 * m, k), "A")
        VL.emit("wSoot", qq, CF(q), N(14 * m, k), "A")
        VL.emit("wEdge", qq, CF(q), N(4 * m, k), "A")
        if i > 1 then
          VL.emit("wFlash", qq * 0.8, CF(q), 1)
          if G.flash then G.flash(q, RGB(255, 186, 110), 40, 6, 0.3, DAY) end
          pop(q, d, true)
        end
      end
      if tt <= 0 then go() else task.delay(tt, go) end
    end
    if VL.has("eSparkA") then VL.emit("eSparkA", R / 11.5, CF(p), N(30, k)) end
    if d < 1500 and liveBig < 3 then
      liveBig += 1
      task.delay(16, function() liveBig -= 1 end)
      chunks(p, R, k, heli and 8 or 10, nil, 0, vel)   -- 碎片带着飞机的全部速度（原来只给六成：一炸开就像被拽住）
    end
    if G.airBreakApart then pcall(G.airBreakApart, v, W) end
    if G.shake then
      local shR = 320
      if d < shR then G.shake(0.6 * (1 - d / shR)) end
    end
  end

  -- 砸到地上：照坦克殉爆（火球 A / B / C、闪光大灯、贴地冲击波和一圈土、四周尘云和立体烟团、碎块拖烟、机上的弹噼啪殉爆、地面烧焦、震屏），
  --   火球半径按机长 / 翼展（直升机、战斗机二十来格，同主战坦克）；残骸接着烧（大火、浓黑烟柱，同坦克残骸；airBurnStep 按时间调小）
  --   返回大火那一份（Fly.lua 的残骸每帧交给 airBurnStep）
  local BURN_T = { { 25, 26, 8 }, { 55, 14, 7 }, { 72, 5, 5 } }   -- 落地后几秒以内：火、烟每秒几颗；72 秒以后停，80 秒残骸收掉
  function G.airCrashFx(v, p, W)
    local d0 = v.def or {}
    local k, d, tl = lod(p)
    local L = d0.L or 20
    local span = wingSpan(d0)
    local R = math.clamp(math.max(L, span) * 0.55, 14, 28)   -- 直升机（机长 44 格）24 格、战斗机二十五到二十八格：同主战坦克殉爆那一档
    local style = G.wreckStyleOverride or styleOf(v)
    -- 12-03：算远处的登记一下（碎块的亮点、残骸接着烧）；带火的碎块顺着撞的方向往前甩
    local far = farKill(v.model, p, R)
    if far or tl <= 2 then
      local hv0 = W and W.hitV
      task.delay(LEAD, function()
        burning(p, R, v.model, far, far and 12 or 8, { carry = hv0 and V(hv0.X, 0, hv0.Z) * 0.3 or nil })
      end)
    end
    if d > 7000 and not far then return nil end
    stat.airCrash = (stat.airCrash or 0) + 1
    stat.crashIds = stat.crashIds or {}
    table.insert(stat.crashIds, tostring(v.id))   -- 测试用：哪一架砸的
    stat.lastAirCrashR = R
    stat.style[style] = (stat.style[style] or 0) + 1
    stat.last = style
    flashAt(p, R, d)
    if tl <= 3 then fireball(p, R, k, style, L) end
    if tl <= 2 then groundRing(p, R, k) end
    thump(p, d)
    if d < 1500 and liveBig < 3 then
      liveBig += 1
      task.delay(16, function() liveBig -= 1 end)
      local hv = W and W.hitV   -- 撞地那一刻的速度：碎块顺着往前甩（一头扎下去的、擦地滑的都往前）
      chunks(p, R, k, 12, v.model, 0, nil, hv and V(hv.X, 0, hv.Z) * 0.35 or nil)
    end
    local base = CF(p) * CFrame.Angles(0, (W and W.yaw) or 0, 0)
    if v.M and v.M.model then cookOff(v, base, L * 0.7, span * 0.5, 1.5, k, d) end
    if G.shake then
      local shR = 260
      if d < shR then G.shake(0.9 * (1 - d / shR)) end
    end
    pcall(scorch, base, L * 0.8, span * 0.8, v.model)
    if d > 4000 or not (v.model and v.model.Parent) then return nil end
    -- 残骸的大火、浓烟柱（同 heavyBurn 的样子）：挂在残骸模型上，残骸收掉一起没
    local h = holder(CFrame.lookAt(p + V(0, 1.5, 0), p + V(0, 3, 0)))
    h.Name = "CrashBurn"
    h.Parent = v.model
    local f = emitter(h, { tex = TX.FIRE, rate = BURN_T[1][2], secs = 25, life = { 0.5, 1.0 }, spd = { 5, 11 }, spread = 25, dir = Enum.NormalId.Front,
      drag = 1, acc = V(0, 7, 0), size = seq(0, 6, 0.4, 9, 1, 2), tr = seq(0, 0.05, 0.6, 0.35, 1, 1),
      col = cs(0, FIRE_WHITE, 0.25, FIRE_PALE, 0.55, FIRE_MID, 1, FIRE_DARK), le = 0.9, li = 0, bright = 3, rot = 60, z = 1, prio = 1 })
    local acc = V(0, 2.4, 0)
    if VL.wind().Magnitude < 0.5 then acc = V(2.6, 2.4, 1.2) end
    local b = emitter(h, { tex = TX.SOOT, rate = BURN_T[1][3], secs = 25, life = { 5.5, 8.5 }, spd = { 9, 15 }, spread = 12, dir = Enum.NormalId.Front,
      drag = 0.35, acc = acc, wind = true, size = seq(0, 7, 0.25, 16, 1, 42), tr = seq(0, 0.05, 0.3, 0.1, 0.75, 0.5, 1, 1),
      col = cs(RGB(255, 255, 255)), li = 1, rot = 12, prio = 2 })
    local lt = Instance.new("PointLight")
    lt.Color, lt.Range, lt.Brightness, lt.Shadows = RGB(255, 140, 60), 46, 3, false
    lt.Parent = h
    return { h = h, f = f, b = b, lt = lt, stage = 1 }
  end
  -- 落地烧了 t 秒：按 BURN_T 一档档调小（跨档才改 Rate）；火光一闪一闪
  function G.airBurnStep(B, t)
    if not B or not B.h.Parent then return end
    local st = #BURN_T + 1
    for i, row in ipairs(BURN_T) do
      if t < row[1] then st = i break end
    end
    if st ~= B.stage then
      B.stage = st
      local row = BURN_T[st]
      B.f.Rate = row and row[2] or 0
      B.b.Rate = row and row[3] or 0
    end
    local kf = (BURN_T[st] and BURN_T[st][2] or 0) / BURN_T[1][2]
    B.lt.Brightness = 3 * kf * (0.75 + 0.25 * math.sin(os.clock() * 13) + 0.1 * math.sin(os.clock() * 31))
  end
  G.airBurnRows = BURN_T   -- 测试用

  -- 预建（审查 12）：殉爆、掀炮塔那几层进局时分几帧建好（11-28 火球放大以后主战坦克的半径 17～24 格：q 1.2 / 1.44 两档），第一次殉爆不用现建；
  --   贴地那圈土按地面分（土、草、沙、石；雪山加雪）——地图进服以后才投出来的，换图（G.onMap）时补排新地面的（同 Fx.lua）
  do
    local list = {}
    local warmed = {}
    local function dustFor(code)
      if warmed[code] then return end
      warmed[code] = true
      for _, q in ipairs({ 1.2, 1.44 }) do list[#list + 1] = { "wDust", q, code } end
      list[#list + 1] = { "tDust", 1, code }
    end
    local function mapCodes() return Map.NAME == "snow" and { "d", "v", "r", "i" } or { "d", "v", "n", "r" } end
    for _, q in ipairs({ 1.2, 1.44 }) do
      for _, nm in ipairs({ "wFlash", "wHeart", "wSoot", "wEdge", "wPillar", "wShock" }) do list[#list + 1] = { nm, q } end
      list[#list + 1] = { "wChar", q, nil, 2 }
      list[#list + 1] = { "wCore", q, nil, 2 }   -- 12-01：火分主团、边上一团，同一帧两处喷
      list[#list + 1] = { "wFire", q, nil, 2 }
    end
    list[#list + 1] = { "wFlash", 1 }   -- 连爆后几下的小闪光（q × 0.7）
    for _, nm in ipairs({ "wSpark", "wSparkRing", "wStreak", "wCrackle", "wFireBurst", "wFireSmoke", "wCrewSmoke", "tFire", "tSpark", "tSmoke", "tRing", "tLandSpark" }) do list[#list + 1] = { nm, 1 } end
    list[#list + 1] = { "wJet", 1, nil, 4 }   -- 四串亮点同一帧各喷各的方向
    for _, q in ipairs({ 1.44, 0.48, 0.33 }) do list[#list + 1] = { "wEmber", q } end   -- 主战坦克殉爆那一档 + 一发发殉爆的两档
    for _, nm in ipairs({ "wPopFlash", "wPopSpark", "wPopFire", "wPopSmoke" }) do
      list[#list + 1] = { nm, 1 }
      list[#list + 1] = { nm, 1, "B" }
    end
    for _, code in ipairs(mapCodes()) do dustFor(code) end
    VL.prewarmLater(list)
    if G.onMap then
      G.onMap(function()
        list = {}
        for _, code in ipairs(mapCodes()) do dustFor(code) end
        if #list > 0 then VL.prewarmLater(list) end
      end)
    end
  end
end

return WreckFx

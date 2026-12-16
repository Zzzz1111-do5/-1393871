--!optimize 2
-- 全面大战场——科技树每辆车的改装
--   12-04（用户「每一个坦克的改造都开一个科技树 且要有合载具科技树一样的风格」「机制还原是基础」）：地面车的改装照战雷那一辆车——
--     哪几项、在哪一栏（机动 / 防护 / 火力）、第几级、一级里的先后、研究点和银狮的比例，都照战雷官方维基那一辆的改装表
--     （WtModTrees.lua：tools/wt/modtrees.py 生成；战雷里没有同名车的借最接近的一辆，连最接近的都没有的按战雷同类车的通用排法）。
--   战雷的规矩：
--     · 车买来是原厂状态：发动机功率、炮塔转速、高低机速度都比资料卡上的低，改装一项项装上才回到资料卡的数
--       （原厂 / 满改两套数照战雷资料卡：WtModTrees 的 hp / trav / elev，历史模式——功率原厂是满改的 0.885、炮塔水平 0.85、俯仰 0.80）
--     · 这辆车打仗挣的研究点给它正在研究的那项改装（Tech.lua；没选就自动挑下一项），研究完要用金币买下才装上
--     · 每一级买下 TIER_NEED 项开下一级
--     · 弹药：原厂只带战雷里原厂就有的那几种，别的弹一种一项改装（Ballistics.gunList / needMod）
--     · 维修、灭火原厂就能做：没有「改进型零备件」修得慢，没有「改进型灭火设备」灭火器只有一次；烟幕弹、发动机烟幕、夜视 / 热像、
--       激光测距、激光告警、炮火支援、乘员补充——战雷里是改装的，研究了才有
--   价钱：研究点 = 战雷那项的研究点 × （我们这辆车的研究点 ÷ 战雷那辆车的研究点），金币同理按购买价的比例——
--     我们科技树的车价跟战雷不是一个量级，照比例折过来，一辆车整套改装占车价的份额跟战雷一样（研究点约八成、金币约一半）
--   飞机 / 直升机：还是原来那套通用的（M.AIR），研究完直接装上
--   战雷没有公开对应的数、这里估的（各处标了「估」）：功率在滤清器 / 发动机两项之间怎么分、履带 / 传动 / 制动 / 悬挂各自多少、
--     火炮校正减多少散布、没有改进型零备件修得慢多少、每级要买几项才开下一级
local M = {}
local RS = game:GetService("ReplicatedStorage")
local VD = require(RS:WaitForChild("VehDefs"))
local BAL = require(RS:WaitForChild("Ballistics"))
local TR = require(RS:WaitForChild("WtModTrees"))
M.TREES = TR

M.CLS = { "mob", "pro", "fire" }
M.CLS_NAME = { mob = { "机动", "Mobility" }, pro = { "防护", "Protection" }, fire = { "火力", "Firepower" } }
M.TIER_NEED = 2   -- 估：战雷每辆车每一级各有自己的数（多数是一两项），维基上没有
M.BASE = { 1200, 1800, 2400, 3000 }   -- 飞机 / 直升机那套通用改装的研究点（第一级车；每高一级 × 1.5）
-- 战雷里发动机功率：原厂 = 满改 ÷ 1.13。分给「滤清器」「发动机」两项（估：怎么分没有公开的数；两项乘起来正好 1.13）
M.HP_FILTER, M.HP_ENGINE = 1.04, 1.0865
M.STOCK = { hp = 0.885, trav = 0.85, elev = 0.80 }   -- 战雷里没有对应车的：原厂是满改的几成（战雷各车都是这三个数）

-- 地面车的改装（键是战雷的改装 id）：zh / en 名字、dz / de 界面上写的一句、pic 图标、fx 效果（下面 M.fx 合）
--   效果的键：grip 履带 / 轮胎、susp 悬挂、brake 制动、filter / engine 功率那两项、trans 传动、parts 改进型零备件、fpe 改进型灭火设备、
--     crew 乘员补充、hdrive 水平驱动、vdrive 高低机、adj 火炮校正、arty 炮火支援、smoke 烟幕弹、ess 发动机烟幕、nvd 夜视 / 热像、
--     nvd2 夜视升级成热像、lrf 激光测距、rf 光学测距仪、lws 激光告警、dozer 推土铲、airstrike 空袭、optics 改进型光学设备、uav 侦察无人机、
--     kit 防护套件（下面 M.KIT：装甲、重量、功率）、net 伪装网
M.DEF = {
  new_tank_tracks = { zh = "履带", en = "Tracks", pic = "mTracks", fx = { grip = true }, dz = "转向更快，松软地面不易陷", de = "Faster turning, better off-road traction" },
  new_wheels = { zh = "轮胎", en = "Tires", pic = "mTires", fx = { grip = true }, dz = "转向更快，松软地面不易陷", de = "Faster turning, better off-road traction" },
  new_tank_suspension = { zh = "悬挂", en = "Suspension", pic = "mSusp", fx = { susp = true }, dz = "车体晃动小，行进间打得准", de = "Less hull rocking, better accuracy on the move" },
  new_car_suspension = { zh = "悬挂", en = "Suspension", pic = "mSusp", fx = { susp = true }, dz = "车体晃动小，行进间打得准", de = "Less hull rocking, better accuracy on the move" },
  new_tank_brakes = { zh = "制动系统", en = "Brake System", pic = "mBrake", fx = { brake = true }, dz = "刹车距离缩短", de = "Shorter braking distance" },
  new_tank_filter = { zh = "滤清器", en = "Filters", pic = "mFilter", fx = { filter = true }, dz = "发动机功率提高", de = "More engine power" },
  new_tank_transmission = { zh = "传动装置", en = "Transmission", pic = "mTrans", fx = { trans = true }, dz = "加速、原地转向更快", de = "Faster acceleration and pivot turning" },
  new_tank_engine = { zh = "发动机", en = "Engine", pic = "mEngine", fx = { engine = true }, dz = "发动机功率提高", de = "More engine power" },
  tank_tool_kit = { zh = "改进型零备件", en = "Improved Parts", pic = "mParts", fx = { parts = true }, dz = "战场维修更快", de = "Faster field repairs" },
  manual_extinguisher = { zh = "改进型灭火设备", en = "Improved FPE", pic = "mFpe", fx = { fpe = true }, dz = "灭火器多一次，灭火更快", de = "A second extinguisher charge, faster extinguishing" },
  tank_medical_kit = { zh = "乘员补充", en = "Crew Replenishment", pic = "mCrew", fx = { crew = true }, dz = "在己方占领的据点补回一名乘员", de = "Replace one crew member at a friendly capture point" },
  new_tank_horizontal_aiming = { zh = "水平驱动", en = "Horizontal Drive", pic = "mHdrive", fx = { hdrive = true }, dz = "炮塔转速提高", de = "Faster turret traverse" },
  new_tank_vertical_aiming = { zh = "高低机", en = "Elevation Mechanism", pic = "mVdrive", fx = { vdrive = true }, dz = "火炮俯仰速度提高", de = "Faster gun elevation" },
  tank_new_gun = { zh = "火炮校正", en = "Adjustment of Fire", pic = "mAdj", fx = { adj = true }, dz = "射击散布减小", de = "Tighter shot dispersion" },
  art_support = { zh = "炮火支援", en = "Artillery Support", pic = "mArty", fx = { arty = true }, dz = "可以呼叫炮火覆盖指定地点", de = "Call an artillery strike on a chosen point" },
  tank_smoke_screen_system_mod = { zh = "烟幕弹", en = "Smoke grenade", pic = "mSmoke", fx = { smoke = true }, dz = "可以使用烟幕弹发射器", de = "Enables the smoke grenade launchers" },
  tank_engine_smoke_screen_system = { zh = "发动机烟幕", en = "ESS", pic = "mEss", fx = { ess = true }, dz = "可以使用发动机烟幕", de = "Enables the engine smoke system" },
  night_vision_system = { zh = "夜视设备", en = "NVD", pic = "mNvd", fx = { nvd = true }, dz = "可以使用夜视 / 热成像", de = "Enables night vision and thermal sights" },
  night_vision_system_upgrade_nv_to_thermal = { zh = "夜视设备升级", en = "NVD upgrade", pic = "mNvd2", fx = { nvd2 = true }, dz = "炮长夜视仪换成热成像", de = "Gunner night sight replaced with a thermal imager" },
  modern_tank_laser_rangefinder = { zh = "激光测距仪", en = "Laser rangefinder", pic = "mLrf", fx = { lrf = true }, dz = "可以使用激光测距", de = "Enables the laser rangefinder" },
  tank_rangefinder = { zh = "测距仪", en = "Rangefinder", pic = "mRf", fx = { rf = true }, dz = "可以使用光学测距仪", de = "Enables the optical rangefinder" },
  modern_tank_stereo_rangefinder = { zh = "测距仪", en = "Rangefinder", pic = "mRf", fx = { rf = true }, dz = "可以使用光学测距仪", de = "Enables the optical rangefinder" },
  laser_rangefinder_lws = { zh = "激光告警 / 激光测距", en = "LWS/LR", pic = "mLws", fx = { lrf = true, lws = true }, dz = "可以使用激光测距和激光告警", de = "Enables the laser rangefinder and laser warning system" },
  laser_rangefinder_ircm_lws_t_90a = { zh = "激光告警 / 激光测距", en = "LWS/LR", pic = "mLws", fx = { lrf = true, lws = true }, dz = "可以使用激光测距和激光告警", de = "Enables the laser rangefinder and laser warning system" },
  laser_rangefinder_lws_sep = { zh = "激光告警 / 激光测距", en = "LWS/LR", pic = "mLws", fx = { lrf = true, lws = true }, dz = "可以使用激光测距和激光告警", de = "Enables the laser rangefinder and laser warning system" },
  tank_bulldozer_blade = { zh = "推土铲", en = "Dozer Blade", pic = "mDozer", fx = { dozer = true }, dz = "车首加装推土铲", de = "Dozer blade on the hull front" },
  airstrike = { zh = "空袭", en = "Airstrike", pic = "mAir", fx = { airstrike = true }, dz = "侦察到的敌人被队友击毁，出动飞机的点数降低", de = "Cheaper aircraft spawn for each scouted enemy an ally destroys" },
  improved_optics = { zh = "改进型光学设备", en = "Improved optics", pic = "mOptics", fx = { optics = true }, dz = "侦察距离增大", de = "Longer scouting range" },
  tank_support_ucav = { zh = "侦察无人机", en = "Scout UAV", pic = "mUav", fx = { uav = true }, dz = "可以放出侦察无人机", de = "Launch a scout UAV" },
  camouflage_net = { zh = "伪装网", en = "Camouflage net", pic = "mNet", fx = { net = true }, dz = "车体披挂伪装网", de = "Camouflage net on the hull" },
  -- 防护套件（M.KIT）
  abrams_protection_improvement = { zh = "TUSK", en = "TUSK", pic = "mKit", fx = { kit = "tusk" }, dz = "车体侧面加装爆反，车底加装防护", de = "Side ERA and belly protection" },
  mine_protection_improvement = { zh = "防雷套件", en = "Mine protection", pic = "mKit", fx = { kit = "mine" }, dz = "车底加装防雷装甲", de = "Add-on belly armor" },
  t_72a_1983_protection_improvement = { zh = "T-72A（1983）", en = "T-72A (1983)", pic = "mKit", fx = { kit = "t72a83" }, dz = "首上加焊 16 毫米钢板", de = "Add-on 16 mm plate on the upper glacis" },
  tank_additional_armor = { zh = "附加装甲", en = "Add-on Armor", pic = "mKit", fx = { kit = "tracks" }, dz = "车体挂备用履带板", de = "Spare track links as add-on armor" },
  bmp_2d_improvement = { zh = "BMP-2D", en = "BMP-2D", pic = "mKit", fx = { kit = "bmp2d" }, dz = "车体侧面加装附加装甲", de = "Add-on side armor" },
  bmpt_protection_improvement = { zh = "附加爆反套件", en = "Additional ERA Package", pic = "mKit", fx = { kit = "era" }, dz = "加装侧面爆反和格栅装甲", de = "Additional side ERA and slat armor" },
  t_80bvm_protection_improvement = { zh = "附加爆反套件", en = "Additional ERA Package", pic = "mKit", fx = { kit = "era" }, dz = "加装侧面爆反和格栅装甲", de = "Additional side ERA and slat armor" },
  t_90m_protection_improvement = { zh = "附加爆反套件", en = "Additional ERA Kit", pic = "mKit", fx = { kit = "era" }, dz = "加装侧面爆反和格栅装甲", de = "Additional side ERA and slat armor" },
  t_64b_protection_improvement = { zh = "T-64BV", en = "T-64BV", pic = "mKit", fx = { kit = "k1" }, dz = "加装「接触-1」爆反", de = "Kontakt-1 ERA installed" },
  t_80b_protection_improvement = { zh = "「接触-1」", en = "Kontakt-I", pic = "mKit", fx = { kit = "k1" }, dz = "加装「接触-1」爆反", de = "Kontakt-1 ERA installed" },
  t_72b3_2017_improvement = { zh = "T-72B3 UBH", en = "T-72B3 UBH", pic = "mKit", fx = { kit = "ubh" }, dz = "加强防护，换装 1130 马力发动机", de = "Improved protection and a 1,130 hp engine" },
  -- 换一型导弹（弹在 WtModTrees 那一行的 a 里）
  bmp_1p_turret_improvement = { zh = "BMP-1P", en = "BMP-1P", pic = "mAtgm", dz = "换装新一代反坦克导弹", de = "New-generation ATGM" },
  type_86_turret_improvement = { zh = "86 式后期型", en = "ZBD86 Late", pic = "mAtgm", dz = "换装新一代反坦克导弹", de = "New-generation ATGM" },
}
-- 防护套件：装甲各面加多少毫米（{ 动能弹, 破甲弹 }，加在 WtDamage.PROF 这一型的数上；估：战雷的套件是一块块真模型，这里按面折算）、
--   重了多少（加速乘 acc）、换发动机（hp：这一项把功率抬到资料卡上的满改值，M.fx 按原厂 / 满改的比例算）
M.KIT = {
  tusk = { armor = { hull = { s = { 20, 350 }, b = { 15, 15 } }, tur = { s = { 10, 150 } } }, acc = 0.97 },
  mine = { armor = { hull = { b = { 20, 20 } } }, acc = 0.99 },
  t72a83 = { armor = { hull = { f = { 30, 30 } } }, acc = 0.995 },
  tracks = { armor = { hull = { f = { 12, 12 } }, tur = { s = { 10, 10 } } }, acc = 0.99 },
  bmp2d = { armor = { hull = { s = { 15, 30 } } }, acc = 0.95 },
  era = { armor = { hull = { s = { 30, 400 } }, tur = { s = { 20, 200 }, r = { 5, 80 } } }, acc = 0.98 },
  k1 = { armor = { hull = { f = { 10, 350 }, s = { 5, 250 } }, tur = { f = { 10, 350 }, sf = { 5, 250 } } }, acc = 0.98 },
  ubh = { armor = { hull = { s = { 30, 400 } }, tur = { s = { 10, 150 } } }, acc = 1, hp = true },
}

M.AIR = {
  { key = "rad", cls = "mob", tier = 1, zh = "散热器", en = "Radiator", fx = { thr = 1.02 }, dz = "推力 +2%", de = "Thrust +2%" },
  { key = "fuse", cls = "pro", tier = 1, zh = "机身修理", en = "Fuselage repair", fx = { hp = 1.05 }, dz = "机身血量 +5%", de = "Airframe HP +5%" },
  { key = "comp", cls = "mob", tier = 2, zh = "压缩机", en = "Compressor", fx = { thr = 1.03 }, dz = "推力 +3%", de = "Thrust +3%" },
  { key = "wing", cls = "pro", tier = 2, zh = "机翼修理", en = "Wings repair", fx = { hp = 1.05 }, dz = "机身血量 +5%", de = "Airframe HP +5%" },
  { key = "engine", cls = "mob", tier = 3, zh = "发动机", en = "Engine", fx = { thr = 1.05 }, dz = "推力 +5%", de = "Thrust +5%" },
  { key = "flares", cls = "pro", tier = 3, zh = "干扰弹", en = "Countermeasures", fx = { flares = true }, dz = "可以带热焰弹", de = "Carry flares" },
  { key = "neweng", cls = "mob", tier = 4, zh = "新发动机", en = "New engines", fx = { thr = 1.04 }, dz = "推力 +4%", de = "Thrust +4%" },
  { key = "cover", cls = "pro", tier = 4, zh = "座舱装甲", en = "Cockpit armor", fx = { hp = 1.05 }, dz = "机身血量 +5%", de = "Airframe HP +5%" },
}

-- 火控的几代（真车的参数取个大概）：rangeT 测距要多久（秒；没有激光的是车长估距 / 合像测距仪对焦）、err 测距误差（比例）、
--   solve 弹道计算机出结果要多久、lead 提前量（0 没有、1 测距那一下按跟踪角速度算、2 随时算 = 动态提前量）、
--   sig 残余散布（密位：弹道表、横风、炮耳倾斜没修正的）、track 自动目标跟踪（测距锁住车，瞄准线自己跟着它）
M.FCS = {
  [0] = { zh = "光学瞄准镜（分划估距）", en = "Optical sight (stadia ranging)", rangeT = 2.6, err = 0.1, solve = 0, lead = 0, sig = 0.6 },
  [1] = { zh = "光学测距仪 + 机械弹道计算机", en = "Optical rangefinder + mechanical computer", rangeT = 2.0, err = 0.05, solve = 1.0, lead = 0, sig = 0.45 },
  [2] = { zh = "激光测距 + 模拟弹道计算机", en = "Laser rangefinder + analog computer", rangeT = 0.35, err = 0, solve = 0.6, lead = 1, sig = 0.3 },
  [3] = { zh = "数字火控 + 热像仪", en = "Digital FCS + thermal sight", rangeT = 0.2, err = 0, solve = 0.25, lead = 2, sig = 0.18 },
  [4] = { zh = "猎歼式数字火控（自动目标跟踪）", en = "Hunter-killer digital FCS (auto-tracker)", rangeT = 0.12, err = 0, solve = 0.1, lead = 2, sig = 0.12, track = true },
}
-- 原厂火控是哪一代：按年份（1965 年以前没有火控计算机，1978 年以后激光 + 计算机，1992 年以后数字火控，2006 年以后猎歼式）；
--   没有激光测距机的（豹 1、M60A1、BMP-1、T-64A）最多第一代；步战车没有猎歼式；没有坦克炮的（防空车、导弹车）nil
-- 按年份推错的：T-64B（1976）已经是 1G21 激光测距 + 1V517 弹道计算机（1A33 火控），74 式（1975）有红宝石激光测距 + 模拟弹道计算机——都是激光一代（2），
--   按年份会落到光学（1）（11-27 梳理瞄准镜时查出来的）
--   11-27 拆开重叠的版本：M1A2（1992）、M1A2 SEP（2000）有车长独立热像仪（CITV），是猎歼式（4），按年份会落到数字火控（3）
--   11-27：M60（1960）、M60A1（1962）照真车是 M17 合像测距仪 + 机械 / 模拟弹道计算机（M60A1 是 M16，一说 M19E1；常说的 M13 是 M48 的）——
--   光学测距 + 机械计算机（1），按年份（1965 年以前）会落到 0；两型一起改
M.GEN_FIX = { ru_t64b = 2, jp_type74 = 2, us_m1a2 = 4, us_m1a2sep = 4, us_m60 = 1, us_m60a1 = 1 }
function M.fcsGen(it)
  if not it or it.branch ~= "ground" then return nil end
  local d = VD.get(it.play or "")
  if not d or not d.weapons then return nil end
  local gun = false
  for _, w in ipairs(d.weapons) do if BAL.GUN[w] then gun = true break end end
  if not gun then return nil end
  local y = it.year or 2000
  local g = (y < 1965 and 0) or (y < 1978 and 1) or (y < 1992 and 2) or (y < 2006 and 3) or 4
  if M.GEN_FIX[it.key or ""] then g = M.GEN_FIX[it.key] end   -- 按年份推不对的几型（真车资料）
  if d.lrf == false then g = math.min(g, 1) end
  if d.cat ~= "tank" then g = math.min(g, 3) end
  return g
end
-- 原厂这一代 + 升级了几项 → 客户端用的参数
function M.fcsParams(gen, lvl)
  local B = M.FCS[gen or 2] or M.FCS[2]
  local P = table.clone(B)
  lvl = lvl or 0
  if lvl >= 1 then P.rangeT = P.rangeT * 0.6 P.err = P.err * 0.5 end   -- 测距：快四成、误差减半
  if lvl >= 2 then P.sig = P.sig * 0.6 P.solve = P.solve * 0.5 end   -- 弹道传感器（横风、药温、炮耳倾斜）：散布少四成、解算快一倍
  if lvl >= 3 then   -- 数字火控：提前量升一档；原厂已经是数字火控的再加自动目标跟踪
    P.lead = math.min(2, P.lead + 1)
    if gen and gen >= 3 then P.track = true end
  end
  return P
end
-- 这辆车的改装（地面车：战雷那辆车的改装表；飞机 / 直升机：通用那套）
local listCache = {}
local byKey = {}
local function build(it)
  local t = TR[it.key]
  if not t then return nil end
  local out = {}
  local sumRp, sumSl = 0, 0
  for _, r in ipairs(t.mods) do
    sumRp += r[5]
    sumSl += r[6]
  end
  for _, r in ipairs(t.mods) do
    local id = r[1]
    local def = M.DEF[id]
    local m = { key = id, cls = r[2], tier = r[3], col = r[4], rp0 = r[5], sl0 = r[6], w = r.w, a = r.a, sumRp = sumRp, sumSl = sumSl }
    if r.a and not def then   -- 一种弹 / 一条弹带 / 一型导弹
      local am = BAL.AMMO[r.a]
      local nm = (am and am.name) or r.a
      m.zh, m.en, m.shell = nm, nm, r.a
      m.fx = {}
    elseif def then
      m.zh, m.en, m.dz, m.de, m.pic = def.zh, def.en, def.dz, def.de, def.pic
      m.fx = def.fx or {}
      if r.a then m.shell = r.a end
    else
      m.zh, m.en, m.fx = id, id, {}
    end
    table.insert(out, m)
  end
  return out
end
function M.list(it)
  if not it then return M.AIR end
  if it.branch == "air" or it.branch == "heli" then return M.AIR end   -- 直升机用飞机那套改装
  local c = listCache[it.key]
  if c == nil then
    c = build(it) or false
    listCache[it.key] = c
    if c then
      local idx = {}
      for _, m in ipairs(c) do idx[m.key] = m end
      byKey[it.key] = idx
    end
  end
  return c or M.AIR
end
function M.tree(it) return it and TR[it.key] or nil end
function M.get(it, key)
  local L = M.list(it)
  local idx = it and byKey[it.key]
  if idx then return idx[key] end
  for _, m in ipairs(L) do if m.key == key then return m end end
  return nil
end
-- 研究点：战雷那项的研究点按「我们这辆车的研究点 ÷ 战雷那辆车的研究点」折（没有那辆车的价：整套改装按车价的八成、照各项的比例分）
function M.cost(it, m)
  if m.rp0 then
    local t = TR[it.key]
    local base = (it and it.rp) or 6000
    local k = (t and t.rp and t.rp > 0) and (base / t.rp) or (0.8 * base / math.max(m.sumRp, 1))
    return math.max(50, math.floor(m.rp0 * k / 10 + 0.5) * 10)
  end
  local base = M.BASE[m.tier] or 1000
  -- 12-16 科技树前面加了二战两级：按「代」算（原来的车照旧，二战的车更便宜，最低三成五）
  local tier = (it and it.rank) and (it.rank - 2) or 1
  return math.floor(base * math.max(0.35, 1 + 0.5 * (tier - 1)) / 50 + 0.5) * 50
end
-- 买下要多少金币（0：研究完直接装上——飞机那套）
function M.price(it, m)
  if not m.sl0 then return 0 end
  local t = TR[it.key]
  local base = (it and it.cost) or 3000
  local k = (t and t.rp and t.sl and t.sl > 0) and (base / t.sl) or (0.487 * base / math.max(m.sumSl, 1))
  return math.max(10, math.floor(m.sl0 * k / 10 + 0.5) * 10)
end
-- 这一级开了没有：上一级买下 TIER_NEED 项（上一级不够这么多项的按它有几项）
function M.tierOpen(it, done, tier)
  if tier <= 1 then return true end
  local n, all = 0, 0
  for _, m in ipairs(M.list(it)) do
    if m.tier == tier - 1 then
      all += 1
      if done and done[m.key] then n += 1 end
    end
  end
  if all == 0 then return M.tierOpen(it, done, tier - 1) end
  return n >= math.min(M.TIER_NEED, all)
end
-- 能不能研究：没装上、没研究过（res）、这一级开了
function M.canResearch(it, done, key, res)
  local m = M.get(it, key)
  if not m or (done and done[key]) or (res and res[key]) then return false end
  return M.tierOpen(it, done, m.tier)
end
-- 下一项（没选研究目标时自动挑）：级别低的先，同一级按机动、防护、火力
function M.nextKey(it, done, res)
  for tier = 1, 4 do
    for _, c in ipairs(M.CLS) do
      for _, m in ipairs(M.list(it)) do
        if m.tier == tier and m.cls == c and not (done and done[m.key]) and not (res and res[m.key]) and M.tierOpen(it, done, tier) then return m.key end
      end
    end
  end
  return nil
end
function M.count(it, done)
  local n, all = 0, 0
  for _, m in ipairs(M.list(it)) do
    all += 1
    if done and done[m.key] then n += 1 end
  end
  return n, all
end
-- 老存档里的改装（12-04 以前那套通用的十几项）对到现在这辆车的哪一项；对不上的不要
local OLD = {
  tracks = { "new_tank_tracks", "new_wheels" }, susp = { "new_tank_suspension", "new_car_suspension" }, filter = { "new_tank_filter" },
  trans = { "new_tank_transmission" }, engine = { "new_tank_engine" }, parts = { "tank_tool_kit" }, fpe = { "manual_extinguisher" },
  smoke = { "tank_smoke_screen_system_mod" }, tools = { "tank_medical_kit" }, hdrive = { "new_tank_horizontal_aiming" },
  fcs1 = { "modern_tank_laser_rangefinder", "laser_rangefinder_lws", "laser_rangefinder_ircm_lws_t_90a", "laser_rangefinder_lws_sep", "tank_rangefinder", "modern_tank_stereo_rangefinder" },
  fcs2 = { "tank_new_gun" }, fcs3 = { "new_tank_vertical_aiming" },
}
function M.migrate(it, old)
  if not it or it.branch ~= "ground" or not TR[it.key] then return old end
  local out = {}
  local shells = {}
  for _, m in ipairs(M.list(it)) do if m.shell then table.insert(shells, m) end end
  table.sort(shells, function(a, b) if a.tier ~= b.tier then return a.tier < b.tier end return a.col < b.col end)
  for k, v in pairs(old or {}) do
    if v == true then
      if M.get(it, k) then
        out[k] = true
      elseif OLD[k] then
        for _, nk in ipairs(OLD[k]) do if M.get(it, nk) then out[nk] = true break end end
      elseif k == "ammo2" and shells[1] then out[shells[1].key] = true
      elseif k == "ammo3" and shells[2] then out[shells[2].key] = true
      elseif k == "atgm2" then
        for _, m in ipairs(shells) do if m.shell == "m120f" then out[m.key] = true end end
      end
    end
  end
  return out
end
-- 装了的改装合起来的效果
--   地面车（照战雷那辆车的改装表）：
--     accel 加速倍数（= 功率比：原厂 0.885 → 满改 1；没有传动再 × 0.97、防护套件的重量）、turn 转向（没有履带 × 0.94、没有传动 × 0.96）、
--     brake 刹车（没有制动系统 × 0.8）、susp 悬挂装了没有、trav / elev 炮塔水平 / 俯仰转速（原厂 0.85 / 0.80 → 1）、disp 散布倍数（没有火炮校正 × 1.3）、
--     repK 修车时间倍数（没有改进型零备件 × 1.5）、repair / ext 能不能修 / 灭火（都能）、extN 灭火器几次（1 → 2）、extK 灭火时间倍数、
--     smoke / ess / arty / crewRep / lws：这一项在这辆车的改装表里的话，研究了才有；nvd：0 没有夜视 / 热像、1 只有微光（热像要升级）、2 都有；
--     lrf：激光测距能不能用；gen：火控是哪一代（没有激光测距的按光学算）；shells：研究了的弹 { [弹] = true }；kits：装了的防护套件
--   飞机：thr 推力、hp 血量、flares 热焰弹
function M.fx(it, done)
  done = done or {}
  local f = { speed = 1, accel = 1, turn = 1, trav = 1, elev = 1, brake = 1, disp = 1, repK = 1, thr = 1, hp = 1,
    repair = true, ext = true, extN = 2, extK = 1, smoke = true, ess = true, arty = true, crewRep = true, lws = true, lrf = true, nvd = 1, susp = true,
    flares = false, fcs = 0, gen = M.fcsGen(it) }
  local L = M.list(it)
  local t = it and TR[it.key]
  if L == M.AIR or not t then   -- 飞机 / 直升机（或者没有改装表的）：通用那套
    f.repair, f.ext = true, true
    for _, m in ipairs(L) do
      if done[m.key] then
        for k, v in pairs(m.fx) do
          if type(v) == "boolean" then f[k] = f[k] or v else f[k] = (f[k] or 1) * v end
        end
      end
    end
    return f
  end
  local has, got = {}, {}   -- 这辆车的改装表里有哪些效果、装上了哪些
  f.shells, f.kits = {}, {}
  for _, m in ipairs(L) do
    for k, v in pairs(m.fx) do
      has[k] = true
      if done[m.key] then got[k] = v end
    end
    if m.shell and done[m.key] then f.shells[m.shell] = true end
    if done[m.key] and m.fx.kit then table.insert(f.kits, m.fx.kit) end
  end
  local function on(k) return not has[k] or got[k] ~= nil end   -- 表里没有这一项：这辆车本来就有（或者本来就没有，别处管）
  -- 功率：原厂 / 满改照战雷资料卡；滤清器、发动机各抬一截，剩下的（T-72B3 UBH 换发动机）算在那项套件上
  local stock = (t.hp and t.hp[1] > 0) and (t.hp[2] / t.hp[1]) or M.STOCK.hp
  local kitHp = math.max(1, 1 / (stock * M.HP_FILTER * M.HP_ENGINE))
  local p = stock
  if on("filter") then p *= M.HP_FILTER end
  if on("engine") then p *= M.HP_ENGINE end
  local kitHasHp = false
  for _, m in ipairs(L) do if m.fx.kit and M.KIT[m.fx.kit] and M.KIT[m.fx.kit].hp then kitHasHp = true end end
  if kitHp > 1.01 then
    local gotHp = not kitHasHp
    for _, k in ipairs(f.kits) do if M.KIT[k] and M.KIT[k].hp then gotHp = true end end
    if gotHp then p *= kitHp end
  end
  f.power = math.min(1, p)
  f.accel = f.power * (on("trans") and 1 or 0.97)
  f.turn = (on("grip") and 1 or 0.94) * (on("trans") and 1 or 0.96)
  f.brake = on("brake") and 1 or 0.8
  f.susp = on("susp")
  f.trav = on("hdrive") and 1 or ((t.trav and t.trav[1] > 0) and (t.trav[2] / t.trav[1]) or M.STOCK.trav)
  f.elev = on("vdrive") and 1 or ((t.elev and t.elev[1] > 0) and (t.elev[2] / t.elev[1]) or M.STOCK.elev)
  f.disp = on("adj") and 1 or 1.3
  f.repK = on("parts") and 1 or 1.5
  f.extN = on("fpe") and 2 or 1
  f.extK = on("fpe") and 1 or 1.5
  f.smoke, f.ess, f.arty, f.crewRep, f.lws = on("smoke"), on("ess"), on("arty"), on("crew"), on("lws")
  f.nvd = (not on("nvd")) and 0 or ((has.nvd2 and got.nvd2 == nil) and 1 or 2)   -- 0 没有、1 只有微光 / 主动红外（热像要「夜视设备升级」）、2 这辆车有的都能用
  f.lrf = on("lrf")
  f.rf = on("rf")
  f.dozer, f.airstrike, f.optics, f.uav, f.net = got.dozer == true, got.airstrike == true, got.optics == true, got.uav == true, got.net == true
  for _, k in ipairs(f.kits) do
    local K = M.KIT[k]
    if K then f.accel *= (K.acc or 1) end
  end
  -- 火控：没有激光测距的按光学测距（第一代）；连光学测距仪都没研究的按分划估距（第零代）
  if f.gen then
    if not f.lrf then f.gen = math.min(f.gen, 1) end
    if has.rf and not f.rf then f.gen = 0 end
  end
  return f
end
-- 满改（试驾、电脑车要按满改算的地方）：这辆车所有改装都装上
function M.all(it)
  local d = {}
  for _, m in ipairs(M.list(it)) do d[m.key] = true end
  return d
end

return M

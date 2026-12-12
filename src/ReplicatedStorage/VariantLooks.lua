--!optimize 2
-- 全面大战场——同一个原模型的几型车，按公开资料各自微调外观（用户 11-29「很多载具用了同一建模 根据公开资料 对其进行微调建模微调 功能调整」）
--   共用模型的：M1 / IPM1 / M1A1 / M1A1 HC（m1a1i）、M1A2 / SEP / SEPv2 / SEPv3（m1a2dc）、豹 2A0 / 2A4 / 2A5 / 2A6（leo2a6）、
--   T-72 乌拉尔 / A / B / B3（t72b3）、T-80B / U / BVM（t80u）、59 / 69 式（type59）、74 / 74 式改（type74）、BMP-2 / 2M（bmp2）、M2A0 / A2 / A3（m2a3）……
--   客户端 VehModels.build 照这里改原模型，型号表 VehDefs 跟着改炮口距离、车顶机枪：
--   · gun = { len = 长, dia = 粗 }：主炮炮管（长条的那几块）沿炮管方向缩放 len、粗细缩放 dia（105 毫米比 120 毫米细、L/44 比 L/55 短一截）；
--       VehDefs 的炮口距离（d.gun.len）跟着乘 len——开炮的火光、炮弹出膛的位置都在新的炮口
--   · rws = "manual"：原模型的遥控武器站（CROWS）不画，车长舱口换成零件拼的手动 12.7 毫米机枪（同 99A 的车长重机枪）；
--       机枪一栏照真车：并列机枪留着，另加车顶重机枪
--   · hide = { 组名或块名 = true }：这几块不画
--   · add = { { g = 组, at = { x, y, z }, s = { x, y, z }, shape = "box" | "cylz" | "cyly", col = "dark" | { r, g, b }, mat = 材质名 }, … }：
--       零件拼的小件（坐标是原模型的「格」：X 右、Y 上、−Z 朝前；g = "turret" 跟着炮塔转、"gun" 跟着炮俯仰、"hull" 焊在车体上）
--   · tint = { r, g, b }：整车贴图乘的色调（0～255，只能往暗、往偏色调；机库里自己选了涂装的照涂装）
--   资料：各型的炮、年代涂装、外挂设备照公开资料（维基百科、战雷维基、各国军方公开照片），出处写在每一条后面
local L = {}

-- 色调（乘在原模型贴图上）：沙色的原模型乘成北约绿、灰绿的乘成苏军绿
local NATO_GREEN = { 150, 176, 120 }   -- 沙色（约 186, 166, 124）乘完约 110, 115, 58：1980 年代驻欧美军的林地绿 / 北约三色迷彩的主色
local SOVIET_GREEN = { 200, 232, 160 }   -- T-72B3 原模型的灰绿乘完偏 4BO 保护绿（苏军、冷战时期的单色绿）

-- T-72 乌拉尔 / A / B 炮右边的 L-2AG「月亮」红外探照灯（T-72B3 换了「松树-U」热像，探照灯拆了）：灯筒、灯罩、支架，跟着炮俯仰
local function irLight72()
  return {
    { g = "gun", at = { 2.15, 5.55, -4.55 }, s = { 1.25, 1.25, 1.25 }, shape = "cylz", col = "dark" },          -- 灯筒（约 0.45 米）
    { g = "gun", at = { 2.15, 5.55, -5.22 }, s = { 0.1, 1.12, 1.12 }, shape = "cylz", col = { 40, 46, 50 }, mat = "Glass" },   -- 灯罩
    { g = "gun", at = { 1.45, 5.3, -4.4 }, s = { 1.2, 0.22, 0.5 }, col = "dark" },                                -- 支架（连到炮盾）
  }
end

-- M1 / IPM1（1980 / 1984）：105 毫米 M68A1 线膛炮（L/52）——比 M1A1 的 120 毫米 M256（L/44）细、略长；驻欧部队涂北约三色迷彩（绿为主）
L.m1 = { gun = { len = 1.04, dia = 0.86 }, tint = NATO_GREEN }
L.m1ip = { gun = { len = 1.04, dia = 0.86 }, tint = NATO_GREEN }
-- M1A1（1985，科技树那一型）：120 毫米 M256；1980 年代驻欧的北约绿。M1A1 HC（海湾战争）、老的 M1A1（AIM）照原模型的沙色
L.m1a1base = { tint = NATO_GREEN }
-- M1A2（1992）、M1A2 SEP（1999）：车长位是 CWS 上的 M2 重机枪（车长在车里也能打），CROWS II 遥控武器站是 SEPv2（2008 年起）才装
L.m1a2base = { rws = "manual", tint = NATO_GREEN }
L.m1a2sep = { rws = "manual" }
-- M1A2 SEPv3（M1A2C，2017 年起）：驻欧装甲旅多是北约绿
L.m1a2sep3 = { tint = NATO_GREEN }
-- 豹 2A0 / 2A4 / 2A5（1979 / 1985 / 1995）：120 毫米 Rh-120 L/44（炮管 5.28 米），2A6 起换 L/55（6.6 米）——炮管短五分之一
L.leo2a0 = { gun = { len = 0.82 } }
L.leo2a4 = { gun = { len = 0.82 } }
L.leo2a5 = { gun = { len = 0.82 } }
-- T-72 乌拉尔（1973）/ T-72A（1979）/ T-72B（1985）：炮右边一盏 L-2AG 红外探照灯；苏军单色保护绿
L.t72ural = { add = irLight72(), tint = SOVIET_GREEN }
L.t72a = { add = irLight72(), tint = SOVIET_GREEN }
L.t72b = { add = irLight72(), tint = SOVIET_GREEN }
-- T-80B（1978）：炮右边一盏 L-4 红外探照灯（T-80U 起拆掉、换「窗帘」/ 热像）
L.t80b = { add = {
  { g = "gun", at = { 2.1, 5.3, -4.65 }, s = { 1.25, 1.25, 1.25 }, shape = "cylz", col = "dark" },
  { g = "gun", at = { 2.1, 5.3, -5.32 }, s = { 0.1, 1.12, 1.12 }, shape = "cylz", col = { 40, 46, 50 }, mat = "Glass" },
  { g = "gun", at = { 1.4, 5.0, -4.5 }, s = { 1.1, 0.22, 0.5 }, col = "dark" },
} }
-- 69-II 式（1982）：炮盾上面一个激光测距机盒子（59 式没有），59 式用的是体视测距 / 目测
L.type69 = { add = {
  { g = "gun", at = { 0.14, 5.85, -4.35 }, s = { 0.95, 0.6, 1.25 }, col = { 64, 70, 52 } },                      -- 测距机
  { g = "gun", at = { 0.14, 5.85, -5.0 }, s = { 0.1, 0.36, 0.36 }, shape = "cylz", col = { 30, 40, 48 }, mat = "Glass" },   -- 镜头
} }
-- 74 式改（G 型，1990 年代）：两侧加了侧裙板，盖住负重轮上半截（74 式没有）
L.type74g = { add = {
  { g = "hull", at = { 4.48, 2.85, -0.2 }, s = { 0.16, 1.5, 15.2 }, col = { 74, 82, 58 } },
  { g = "hull", at = { -4.48, 2.85, -0.2 }, s = { 0.16, 1.5, 15.2 }, col = { 74, 82, 58 } },
} }
-- BMP-2M（「护岸」炮塔模块，2010 年代）：炮塔两侧各一组两联「短号」反坦克导弹发射筒（BMP-2 是炮塔顶上一具「竞赛」）
local function kornet(side)
  local x = side * 3.38
  return {
    { g = "turret", at = { x, 5.62, 1.55 }, s = { 3.5, 0.5, 0.5 }, shape = "cylz", col = { 72, 80, 60 } },
    { g = "turret", at = { x, 6.12, 1.55 }, s = { 3.5, 0.5, 0.5 }, shape = "cylz", col = { 72, 80, 60 } },
    { g = "turret", at = { side * 3.1, 5.87, 2.1 }, s = { 0.3, 1.0, 1.1 }, col = "dark" },   -- 支架
    { g = "turret", at = { x, 5.87, -0.25 }, s = { 0.58, 1.08, 0.12 }, col = "dark" },        -- 前端盖板
  }
end
L.bmp2m = { add = {} }
for _, it in ipairs(kornet(1)) do table.insert(L.bmp2m.add, it) end
for _, it in ipairs(kornet(-1)) do table.insert(L.bmp2m.add, it) end
-- M2A0（1981）：MERDC 林地迷彩（绿为主）；M2A2（海湾战争）、M2A3 照原模型的沙色
L.m2a0 = { tint = NATO_GREEN }

-- 猎豹 1A1（1976）：12-02 换的新模型（gepard1a2.glb）炮舱外侧带「毒刺」发射箱——那是 1A2 的，1A1 藏掉（块名 Stinger_n，blveh.json 的 label）
L.gepard1a1 = { hide = { Stinger_1 = true, Stinger_2 = true, Stinger_3 = true, Stinger_4 = true } }

return { get = function(id) return L[id] end, all = L }

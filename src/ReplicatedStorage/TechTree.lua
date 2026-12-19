--!optimize 2
-- 全面大战场（共用）——科技树（用户 11-25：「从1960到现代的战机和坦克 科技树」「再去做一个中 德 美 日 俄系」，发了战雷科技树的截图）
--   五个系（中、德、美、日、俄）× 三棵树（地面：坦克等；空中：战机；直升机），按年代分九级、每级一行，按车种分列，同一列上下连线（前置）。
--   12-16（用户「你把坦克从2战开始吧 每个系」「从sketch上找 飞机也从二战开始」）：前面加了二战的两级——I 1936–1941、II 1942–1945；
--   原来的七级（1960–）顺延成 III–IX（下面每行的等级已经 +2）。经济上按「代」算的（击毁的金币、改装价）用 TT.tier：原来那七级照旧是 1–7，二战两级是 −1、0
--   玩法照战雷那一套（我们自己的数、自己的界面，不照搬名字和美术）：
--   · 研究：打仗挣研究点，记在「正在研究」的那一辆上，攒够这一辆的研究点就研究完；一级里研究完 RANK_NEED 辆才能研究下一级
--   · 购买：研究完以后花金币买下；买下的才能放进出击阵容
--   · 战斗等级 br（0.3 / 0.4 一档）：阵容的战斗等级 = 里面最高的那辆；分房按 ±1.0
--   · 每系每棵树只白送一辆起步车（研究完、买好），按规则现算（TT.starter，见下面「起步车」）；别的都要研究、购买
--   veh：游戏里开的型号（VehDefs / AirDefs 的 id）。base：还没有自己的模型和性能，先借这一辆的（界面上写「暂用 某某」，以后做了真模型就换成 veh）
local TT = {}

TT.NATIONS = { "cn", "de", "us", "jp", "ru" }
TT.NAT = {
  cn = { name = "中国", en = "China", col = Color3.fromRGB(196, 64, 52) },
  de = { name = "德国", en = "Germany", col = Color3.fromRGB(120, 120, 120) },
  us = { name = "美国", en = "USA", col = Color3.fromRGB(70, 110, 180) },
  jp = { name = "日本", en = "Japan", col = Color3.fromRGB(220, 220, 220) },
  ru = { name = "俄罗斯", en = "Russia", col = Color3.fromRGB(160, 60, 60) },
}
TT.BRANCHES = { "ground", "air", "heli" }
-- need：一级里研究完几辆才开下一级（没写按 TT.RANK_NEED）；直升机树车少（用户 11-25「直升机也做一下各个国家的」），研究完一架就开下一级
--   12-16 二战的车排在同一列的前面：第一列中型坦克 → 主战坦克，第二列重型坦克 → 第二条线的主战坦克，第三列轻型坦克 / 歼击车
TT.BRANCH = {
  ground = { name = "坦克", en = "Ground", cols = { { "中型 / 主战坦克", "Medium / MBT" }, { "重型 / 主战坦克 · 第二条线", "Heavy / MBT II" }, { "轻型 / 歼击车", "Light / TD" },
    { "步兵战车", "IFV" }, { "自行防空", "SPAA" } } },
  air = { name = "战机", en = "Aircraft", cols = { { "战斗机", "Fighters" }, { "重型 / 多用途", "Heavy / Multirole" }, { "攻击机 / 轰炸机", "Strike" } } },
  heli = { name = "直升机", en = "Helicopters", cols = { { "攻击直升机", "Attack" }, { "多用途 / 火力支援", "Utility" } }, need = { 1, 1, 1, 1, 1, 1, 1, 1 } },
}
-- 等级（行）：年代、研究要多少研究点、买要多少金币
--   12-16 前面加二战两级（研究、价格都便宜：新玩家一两局就能往上走）；III 级的年份从 1946 写起（五十年代引进的 T-34-85、59 式这些原来就在这一级）
TT.RANKS = {
  { roman = "I", years = "1936–1941", rp = 1500, cost = 600 },
  { roman = "II", years = "1942–1945", rp = 3500, cost = 1500 },
  { roman = "III", years = "1946–1967", rp = 6000, cost = 3000 },
  { roman = "IV", years = "1968–1975", rp = 18000, cost = 9000 },
  { roman = "V", years = "1976–1983", rp = 45000, cost = 25000 },
  { roman = "VI", years = "1984–1991", rp = 90000, cost = 60000 },
  { roman = "VII", years = "1992–2005", rp = 160000, cost = 120000 },
  { roman = "VIII", years = "2006–2015", rp = 240000, cost = 200000 },
  { roman = "IX", years = "2016–", rp = 320000, cost = 300000 },
}
TT.WW = 2   -- 前面二战的级数（原来的一级现在是 TT.WW + 1）
-- 一级里研究完几辆，才能研究下一级（这棵树的）
TT.RANK_NEED = { 2, 2, 3, 3, 3, 2, 2, 2 }
-- 「代」：原来七级时代的等级（击毁给的金币、改装价按它算，二战的车 −1、0；原来的车照旧 1–7，不因为前面加了两级变贵）
function TT.tier(it) return ((it and it.rank) or (TT.WW + 1)) - TT.WW end

-- 每一项：{ key, 中文名, 英文名, 年份, 等级, 列, 战斗等级, veh = 能开的型号 | base = 暂借的型号, model = 借同族的模型（性能是自己的） }
--   11-25 C 合并：用户 11-24 让删的九辆车（M10 布克、ZBD-05、BMP-3、ZSL-92B、ZTD-05、PTL-02、斯特赖克、M1117、M1150：车内是零件拼的）不在了——
--   原来借它们的、本身就是它们的，按年代和车种改借还在的真模型车：早期 T-55 一类借 M60A1、79 / 88B 借 M60A3、轻坦和歼击车借豹 1 / 1A5、
--   水陆和 BMP 一族借 BMP-1、轮式和导弹车借布雷德利（都写「暂用」，以后做了真模型再换）
--   同一列按顺序：上一项是下一项的前置
--   11-25 用户「内容还不齐，风格不统一」「找不到的你可以直接删掉」：没有原模型的都删了——借别的型号模型的暂用车 / 机
--   （狂风借 F-14、苏-25 借 A-10、59 式借 M60……）、零件拼的（PGZ-07、LD-2000、OH-1……）一共 116 项；留下的每一项要么有自己的原模型，
--   要么借同族、外形几乎一样的（M1 借 M1A1、苏-27 借歼-11、苏-30SM 借歼-16、F-15A / E 借 F-15C、F-2A 借 F-16）。以后找到原模型再加回来
--   11-27（用户「把重叠的版本拆开（M1A2 / SEP / SEPv3 等）」）：地面树写 base 的 18 项都拆成了自己的型号（veh + model：性能自己的、模型借同族的），
--   地面树没有 base 了；飞机那几项（F-16A、苏-27SM……）还写 base，另外拆
--   德国的固定翼一架都没找到（F-4F、狂风、台风、米格-29G、F-104G 都没有能用的模型），这棵树先空着；11-28 米格-29G 借俄系米格-29 的模型先放上
local G, A, H = "ground", "air", "heli"
local LIST = {
  cn = {
    [G] = {
      -- 12-16（用户「你把坦克从2战开始吧 每个系」「从sketch上找」）：二战的两级排在每一列最前面（Sketchfab 真模型，tools/models/blveh.json）
      --   一级 T-26（1938 年苏联援华，装甲兵团第 200 师；「轻型」一列打头），二级 M4A4（1944 年中国驻印军 / 远征军的美援谢尔曼：模型借美系的 M4，同族、外形几乎一样）
      { "cn_t26", "T-26 轻型坦克（援华）", "T-26 (Soviet aid)", 1938, 1, 3, 1.0, veh = "t26" },
      { "cn_m4a4", "M4A4 谢尔曼（驻印军）", "M4A4 Sherman (X Force)", 1944, 2, 1, 3.7, veh = "m4a4", model = "sherman" },
      -- 11-26（用户「给各系各阶段缺少的载具都从 sketchfeb 上搞出来」）：一、二级补上 59 式、69-II 式（Sketchfab 的真模型，tools/models/blveh.json type59），
      --   起步车照规则（最低一级、最早的）变成 59 式；96 式不再白送
      { "cn_59", "59式中型坦克", "Type 59", 1959, 3, 1, 6.7, veh = "type59" },
      { "cn_69", "69-II式中型坦克", "Type 69-II", 1982, 4, 1, 7.7, veh = "type69", model = "type59" },
      -- 11-27 拆开重叠的版本（用户「把重叠的版本拆开」「各维度还原一致」）：96 式、96A、99 式、86 式原来写 base（借 96B / 99A / BMP-1），
      --   现在各开各的型号、模型借同族的（科技树写「同族模型」）
      { "cn_96", "96式主战坦克", "Type 96", 1997, 7, 1, 9.3, veh = "ztz96base", model = "ztz96" },   -- 12-02 平衡 9.7 → 9.3：炮、装甲都比 9.7 的 T-72B 弱
      { "cn_96a", "96A式主战坦克", "Type 96A", 2006, 8, 1, 10.3, veh = "ztz96a", model = "ztz96" },
      { "cn_96b", "96B式主战坦克", "Type 96B", 2016, 9, 1, 11.0, veh = "ztz96" },   -- 12-02 平衡 10.7 → 11.0：出厂弹 730，10.7 里最强
      { "cn_99", "99式主战坦克", "Type 99", 2001, 7, 2, 10.7, veh = "ztz99base", model = "ztz99a" },
      { "cn_99a", "99A式主战坦克", "Type 99A", 2011, 8, 2, 11.7, veh = "ztz99a" },
      { "cn_86", "86式步兵战车", "Type 86", 1986, 6, 4, 7.0, veh = "type86", model = "bmp1" },   -- 11-29「步战车是否平衡」：同 BMP-1（6.7）一样的车，原来 7.7 高出一档
      -- 11-29（用户「做完这些再做个bmpt和中系步战车」）：08 式轮式步兵战车（改）——车体照真的 08 式，炮塔是模型作者原创的改型方案；武器照真车
      { "cn_zbl08g", "08式轮式步兵战车（改）", "Type 08 IFV (mod.)", 2010, 8, 4, 8.7, veh = "zbl08g" },   -- 11-29：红箭-73C 一枚待发、120 米 / 秒、650 毫米，比同 9.3 的陶式 2、短号弱一截：降到 8.7
      -- 11-29（同上，用户的差距清单「04 式改：ZBD-04AG 模型下好了，还没接进游戏」）：04 式履带步兵战车（改）——车体照真的 04A 式，炮塔是同一个模型作者原创的改型方案
      { "cn_zbd04g", "04式履带步兵战车（改）", "Type 04 IFV (mod.)", 2011, 8, 4, 9.3, veh = "zbd04g" },   -- 11-29：四枚红箭-73C 待发 + 火箭巢，同 M2A3、BMP-2M 一档（原来 9.7）
      -- 12-02（用户发了十个防空车 / 侦察车的 Sketchfab 模型：「加」「这几个都可以直接用 版权已解决 署名加作者就行」）：「自行防空」一列原来只有七级的 PGL-625——
      --   补 PGZ-95（五级）、PGZ-09（六级：就是 11-25 因为没有原模型删掉的 PGZ-07，型号键照旧 pgz07）、红旗-17（六级），FK-2000（七级）接在 PGL-625 后面
      { "cn_pgz95", "PGZ-95 弹炮结合", "PGZ-95", 1999, 7, 5, 8.7, veh = "pgz95" },
      { "cn_pgz09", "PGZ-09 自行高炮", "PGZ-09", 2009, 8, 5, 9.3, veh = "pgz07" },
      { "cn_hq17", "红旗-17", "HQ-17", 2015, 8, 5, 10.7, veh = "hq17" },
      { "cn_pgl625", "PGL-625 弹炮结合", "PGL-625", 2019, 9, 5, 11.0, veh = "pgl625" },   -- 25 毫米六管炮 + 4 枚防空导弹
      { "cn_fk2000", "FK-2000 弹炮结合", "FK-2000", 2021, 9, 5, 11.3, veh = "fk2000" },   -- 12-02：两门 30 炮 + 12 枚 FK-1000
      -- 11-28 用户「中国当年买过的坦克你也找模型」：九十年代初从俄罗斯引进评估的 T-80U（同俄系那辆：模型、性能都是它）；
      --   放在第二条线的最后（排在 99A 后面：上一项级别比它高，不连前置，单独研究）
      { "cn_t80u", "T-80U（引进）", "T-80U (imported)", 1993, 7, 2, 10.7, veh = "t80u", nostart = true },
      -- 11-28 同上：1950～1955 年从苏联买的 T-34-85（抗美援朝、建军初期的主力；Sketchfab 真模型 blveh.json t3485）。一级、第一列打头
      --   （排在列表最后：59 式那一列的前置不变）；nostart：比 59 式老，可起步车照旧是 59 式
      { "cn_t3485", "T-34-85（引进）", "T-34-85 (imported)", 1950, 3, 1, 5.7, veh = "t3485", nostart = true },
      -- 11-28 同上：五十年代初从苏联买的 SU-100 歼击车（Sketchfab 真模型 blveh.json su100；没有炮塔，炮左右各 8°）——「轻型 / 歼击车」一列原来空着
      { "cn_su100", "SU-100（引进）", "SU-100 (imported)", 1951, 3, 3, 6.0, veh = "su100", nostart = true },
    },
    [A] = {
      { "cn_j6", "歼-6", "J-6", 1962, 3, 1, 8.0, veh = "j6" },
      { "cn_j10a", "歼-10A", "J-10A", 2004, 7, 1, 12.0, base = "j10" },
      { "cn_j10c", "歼-10C", "J-10C", 2018, 9, 1, 13.3, veh = "j10" },
      { "cn_j8ii", "歼-8II", "J-8II", 1988, 6, 2, 10.7, veh = "j8" },
      { "cn_j11", "歼-11", "J-11", 1998, 7, 2, 12.3, base = "j11" },
      { "cn_j11b", "歼-11B", "J-11B", 2007, 8, 2, 12.7, veh = "j11" },
      { "cn_j16", "歼-16", "J-16", 2015, 8, 2, 13.3, veh = "j16" },
      { "cn_j15t", "歼-15T", "J-15T", 2019, 9, 2, 13.7, veh = "j15t" },
      { "cn_j20", "歼-20", "J-20", 2017, 9, 2, 14.0, veh = "j20" },
      { "cn_j35", "歼-35", "J-35", 2025, 9, 2, 14.0, veh = "j35" },
      { "cn_h6k", "轰-6K", "H-6K", 2011, 8, 3, 11.0, veh = "h6k" },
    },
    [H] = {   -- 中国：直-9W、直-9WA（攻击）；米-171、直-8（多用途，挂火箭巢）。直-20 借 UH-60 的模型，删了；
      --   直-10 11-27 删了（用户：「直-10（扒的）必须换」——原模型是 42manako 从《战地 3》扒的；Sketchfab 上的直-10 不是扒的就是 NC / 3D 仓库转贴，没有能收的）
      --   12-01（用户「然后做完去给中系补直升机」）：直-9W（哈飞按许可证造的海豚 2，helijah 的 AS365 海豚原模型，tools/models/sf_air.py z9w）、
      --   直-9WA（夜战型，同族模型）；米-171（陆航大量买的米-8 出口型，借米-8MT 的原模型）排在直-8 前面当它的前置
      { "cn_z9w", "直-9W", "Z-9W", 1994, 7, 1, 8.7, veh = "z9w" },
      { "cn_z9wa", "直-9WA", "Z-9WA", 2006, 8, 1, 9.7, veh = "z9wa", model = "z9w" },
      -- 直-10、直-10W：用户 12-01 给的模型文件（说已经拿到使用授权）；直-21：aidenblakeordonez 的模型（用户说认识作者、是他自己做的）
      { "cn_z10", "直-10", "Z-10", 2012, 8, 1, 10.3, veh = "z10" },
      { "cn_z10w", "直-10W", "Z-10W", 2016, 9, 1, 10.7, veh = "z10w" },
      { "cn_z21", "直-21", "Z-21", 2025, 9, 1, 11.3, veh = "z21" },
      { "cn_mi171", "米-171", "Mi-171", 1991, 6, 2, 7.7, veh = "mi171", model = "mi8" },
      { "cn_z8", "直-8", "Z-8", 1994, 7, 2, 8.3, veh = "z8" },
    },
  },
  de = {
    [G] = {
      -- 12-16（用户「你把坦克从2战开始吧 每个系」「从sketch上找」）：二战的两级排在每一列最前面（Sketchfab 真模型，tools/models/blveh.json）
      --   一级 III 号 J 型（5 厘米 L/60），二级 IV 号 H 型（7.5 厘米 L/48）接在它后面、虎式（8.8 厘米）打头第二列（重型 → 第二条线）
      { "de_pz3j", "III号坦克 J型", "Pz.Kpfw. III Ausf. J", 1941, 1, 1, 3.0, veh = "pz3j" },
      { "de_pz4h", "IV号坦克 H型", "Pz.Kpfw. IV Ausf. H", 1943, 2, 1, 4.0, veh = "pz4h" },
      { "de_tiger1", "虎式重型坦克（VI号 E型）", "Tiger (Pz.Kpfw. VI Ausf. E)", 1942, 2, 2, 5.7, veh = "tiger1" },
      { "de_leo1", "豹1", "Leopard 1", 1965, 3, 1, 7.0, veh = "leo1" },
      -- 11-27 拆开重叠的版本（用户「把重叠的版本拆开」「各维度还原一致」）：豹 1A1A1、豹 2A0、豹 2A5 原来写 base，现在各开各的型号、模型借同族的
      { "de_leo1a1a1", "豹1A1A1", "Leopard 1A1A1", 1975, 4, 1, 7.7, veh = "leo1a1a1", model = "leo1" },
      { "de_leo1a5", "豹1A5", "Leopard 1A5", 1987, 6, 1, 8.3, veh = "leo1a5", model = "leo1" },
      -- 11-28 用户「你把德国的各种载具全部补齐……包括坦克」：KPz 70（美德合作的 MBT-70，Sketchfab 真模型 blveh.json mbt70）——豹 2 的前身，
      --   排在豹 2A0 前面当它的前置（同战雷：KPz 70 → 豹 2）
      { "de_kpz70", "KPz 70", "KPz 70", 1969, 4, 2, 8.7, veh = "kpz70" },
      { "de_leo2a0", "豹2A0", "Leopard 2A0", 1979, 5, 2, 9.3, veh = "leo2a0", model = "leo2a6" },   -- 12-02 平衡 9.0 → 9.3：同 M1，装甲、机动都不比它差
      { "de_leo2a4", "豹2A4", "Leopard 2A4", 1985, 6, 2, 9.7, veh = "leo2a4", model = "leo2a6" },
      { "de_leo2a5", "豹2A5", "Leopard 2A5", 1995, 7, 2, 10.7, veh = "leo2a5", model = "leo2a6" },
      { "de_leo2a6", "豹2A6", "Leopard 2A6", 2001, 7, 2, 11.3, veh = "leo2a6" },
      { "de_leo2a7v", "豹2A7V", "Leopard 2A7V", 2020, 9, 2, 12.0, veh = "leo2a7v" },
      -- 11-28 用户「你把德国的各种载具全部补齐」：黄鼠狼 1A3 步兵战车（Sketchfab 真模型 blveh.json marder）——「步兵战车」一列原来空着
      { "de_marder1a3", "黄鼠狼 1A3", "Marder 1A3", 1988, 6, 4, 7.7, veh = "marder1a3" },
      { "de_gepard", "猎豹1A1", "Gepard 1A1", 1976, 5, 5, 8.3, veh = "gepard1a1" },
      { "de_gepard1a2", "猎豹1A2", "Gepard 1A2", 1998, 7, 5, 9.3, veh = "gepard1a2" },
    },
    [A] = {
      -- 11-28 用户「你把德国的各种载具全部补齐」：两德统一后联邦德国空军接收的米格-29G（原东德空军的 9.12A，换了北约的敌我识别、导航）——
      --   模型、性能借俄系的米格-29（9.12）
      { "de_mig29g", "米格-29G", "MiG-29G", 1990, 6, 1, 12.0, veh = "mig29" },
    },
    [H] = {   -- 德国：虎式 UHT（攻击）。NH90 TTH 是纯运输（没有武器），11-26 用户「很多运输型直升机可以去掉了 实战没有意义」删了
      { "de_tiger", "虎式 UHT", "Tiger UHT", 2005, 8, 1, 10.3, veh = "tiger" },
    },
  },
  us = {
    [G] = {
      -- 12-16（用户「你把坦克从2战开始吧 每个系」「从sketch上找」）：二战的两级排在每一列最前面（Sketchfab 真模型，tools/models/blveh.json）
      --   一级 M4 谢尔曼（1941 年定型；75 毫米 M3），二级 M26 潘兴（1945；90 毫米），后面接 M60
      { "us_m4", "M4 谢尔曼", "M4 Sherman", 1941, 1, 1, 3.7, veh = "sherman" },
      { "us_m26", "M26 潘兴", "M26 Pershing", 1945, 2, 1, 6.0, veh = "m26" },
      -- 11-27 拆开重叠的版本：M60、M60A1 RISE 原来写 base（借 M60A1），现在各开各的型号、模型借同族的（M60A3）
      { "us_m60", "M60 巴顿", "M60", 1960, 3, 1, 7.0, veh = "m60", model = "m60a3" },
      { "us_m60a1", "M60A1", "M60A1", 1962, 3, 1, 7.3, veh = "m60a1", model = "m60a3" },
      { "us_m60a1rise", "M60A1 RISE", "M60A1 RISE", 1977, 5, 1, 7.7, veh = "m60a1rise", model = "m60a3" },
      { "us_m60a3", "M60A3 TTS", "M60A3 TTS", 1979, 5, 1, 8.0, veh = "m60a3" },
      -- 11-27 拆开重叠的版本（用户「把重叠的版本拆开（M1A2 / SEP / SEPv3 等）」「各维度还原一致」）：M1 一族原来六项写 base（模型、性能都借 M1A1 / M1A2 SEPv2），
      --   现在各开各的型号（VehDefs：炮、弹、装甲、机动、观瞄照年代），模型借同族的（科技树上写「同族模型」）
      { "us_m1", "M1 艾布拉姆斯", "M1 Abrams", 1980, 5, 2, 9.3, veh = "m1", model = "m1a1" },
      { "us_m1ip", "M1IP", "IPM1", 1984, 6, 2, 9.7, veh = "m1ip", model = "m1a1" },
      -- 11-27 审查第 1 条：M1A1 原来开老的 m1a1（2003 年的 M829A3、ARAT / TUSK 改装页：比后面的 HC、M1A2、SEP 都强）——
      --   开自己的 m1a1base（1985 年的 M829 / M830 / M829A1、没有 ARAT），模型照旧是 M1A1 自己的（ImportedMeta 的 alias m1a1base → m1a1i）；
      --   老的 m1a1 留给老模式、老 AI 名单。不写 model（二审：写了 TechUI 会在卡片上标「同族模型」、详情写「模型暂用同族的 M1A1」，可那就是它自己的模型）
      { "us_m1a1", "M1A1", "M1A1", 1985, 6, 2, 10.3, veh = "m1a1base" },
      { "us_m1a1hc", "M1A1 HC", "M1A1 HC", 1988, 6, 2, 10.7, veh = "m1a1hc", model = "m1a1" },
      { "us_m1a2", "M1A2", "M1A2", 1992, 7, 2, 11.0, veh = "m1a2base", model = "m1a2" },
      { "us_m1a2sep", "M1A2 SEP", "M1A2 SEP", 2000, 7, 2, 11.3, veh = "m1a2sep", model = "m1a2" },
      { "us_m1a2sep2", "M1A2 SEPv2", "M1A2 SEPv2", 2008, 8, 2, 11.7, veh = "m1a2" },
      { "us_m1a2sep3", "M1A2 SEPv3", "M1A2 SEPv3", 2017, 9, 2, 12.0, veh = "m1a2sep3", model = "m1a2" },
      { "us_m551", "M551 谢里登", "M551 Sheridan", 1966, 3, 3, 6.3, veh = "m551" },
      -- 11-27 拆开重叠的版本：M2、M2A2 原来写 base（借 M2A3），现在各开各的型号（M242 25 毫米、陶式 / 陶式 2），模型借同族的
      { "us_m2", "M2 布雷德利", "M2 Bradley", 1981, 5, 4, 8.0, veh = "m2a0", model = "m2a3" },
      { "us_m2a2", "M2A2 布雷德利", "M2A2", 1988, 6, 4, 8.7, veh = "m2a2", model = "m2a3" },
      { "us_m2a3", "M2A3 布雷德利", "M2A3", 2000, 7, 4, 9.3, veh = "m2a3" },
      -- 12-02（同上，用户发的模型）：M42「清道夫」（一级，排在火神前面）、ADATS（四级，M113 底盘：加拿大 1989 年装备，美国试过没列装）、NASAMS（六级）
      { "us_m42", "M42「清道夫」", "M42 Duster", 1953, 3, 5, 6.0, veh = "m42" },
      { "us_m163", "M163 火神", "M163 VADS", 1968, 4, 5, 7.0, veh = "m163" },
      { "us_adats", "ADATS", "ADATS", 1989, 6, 5, 10.3, veh = "adats" },
      { "us_cram", "C-RAM 陆基密集阵", "C-RAM", 2005, 8, 5, 10.0, veh = "cram" },
      { "us_nasams", "NASAMS", "NASAMS", 2007, 8, 5, 11.3, veh = "nasams" },
      { "us_patriot", "爱国者", "Patriot", 2010, 8, 5, 11.3, veh = "patriot" },
      { "us_mshorad", "M-SHORAD", "M-SHORAD", 2020, 9, 5, 11.0, veh = "mshorad" },
    },
    [A] = {
      { "us_f16a", "F-16A 战隼", "F-16A", 1978, 5, 1, 12.0, base = "f16" },
      { "us_f16c", "F-16C 战隼", "F-16C", 1984, 6, 1, 13.0, veh = "f16" },
      { "us_f35a", "F-35A 闪电II", "F-35A", 2016, 9, 1, 14.0, veh = "f35" },
      { "us_f14a", "F-14A 雄猫", "F-14A Tomcat", 1974, 4, 2, 12.0, veh = "f14" },
      { "us_f15a", "F-15A 鹰", "F-15A Eagle", 1976, 5, 2, 12.3, base = "f15" },
      { "us_f15c", "F-15C 鹰", "F-15C Eagle", 1979, 5, 2, 12.7, veh = "f15" },
      { "us_f15e", "F-15E 攻击鹰", "F-15E Strike Eagle", 1988, 6, 2, 13.3, base = "f15" },
      { "us_f22a", "F-22A 猛禽", "F-22A Raptor", 2005, 7, 2, 14.0, veh = "f22" },
      { "us_a10a", "A-10A 雷电II", "A-10A Thunderbolt II", 1977, 5, 3, 10.7, base = "a10c" },
      { "us_f117a", "F-117A 夜鹰", "F-117A Nighthawk", 1983, 6, 3, 10.3, veh = "f117" },   -- 12-19：战雷里是 VI 级、地面历史模式 10.3
      { "us_b2", "B-2 幽灵", "B-2 Spirit", 1997, 7, 3, 12.0, veh = "b2" },
      { "us_a10c", "A-10C 雷电II", "A-10C Thunderbolt II", 2007, 8, 3, 11.3, veh = "a10c" },
      { "us_mq9", "MQ-9 死神", "MQ-9 Reaper", 2007, 8, 3, 11.0, veh = "mq9" },
    },
    [H] = {   -- 美国：AH-1W、AH-64A / D / E、RAH-66、AH-1Z（攻击）；UH-1N、UH-60、OH-58D、MH-60L DAP（多用途 / 火力支援）。CH-47 纯运输，11-26 删了（用户：运输直升机实战没有意义）
      { "us_ah1w", "AH-1W 超级眼镜蛇", "AH-1W SuperCobra", 1986, 6, 1, 9.3, veh = "ah1w" },
      -- 12-01（用户「给美再做些直升机」「黑鹰也做一下」）：攻击列补 AH-64A、RAH-66、AH-64D、AH-1Z（AH-64A / D 借 AH-64E 的原模型），
      --   多用途列补 OH-58D、MH-60L DAP（DAP 借 UH-60 的原模型）
      { "us_ah64a", "AH-64A 阿帕奇", "AH-64A Apache", 1986, 6, 1, 9.7, veh = "ah64a", model = "ah64e" },
      { "us_rah66", "RAH-66 科曼奇", "RAH-66 Comanche", 1996, 7, 1, 10.7, veh = "rah66" },
      { "us_ah64d", "AH-64D 长弓阿帕奇", "AH-64D Apache Longbow", 1997, 7, 1, 10.7, veh = "ah64d", model = "ah64e" },
      { "us_ah1z", "AH-1Z 蝰蛇", "AH-1Z Viper", 2010, 8, 1, 10.7, veh = "ah1z" },
      { "us_ah64e", "AH-64E 阿帕奇", "AH-64E Apache", 2012, 8, 1, 11.0, veh = "ah64e" },
      { "us_uh1n", "UH-1N 双休伊", "UH-1N Twin Huey", 1971, 4, 2, 7.0, veh = "uh1n" },
      { "us_uh60", "UH-60 黑鹰", "UH-60 Black Hawk", 1979, 5, 2, 8.0, veh = "uh60" },
      { "us_oh58d", "OH-58D 基奥瓦勇士", "OH-58D Kiowa Warrior", 1991, 6, 2, 8.7, veh = "oh58d" },
      { "us_mh60l", "MH-60L DAP 武装黑鹰", "MH-60L DAP", 1990, 6, 2, 9.3, veh = "mh60l", model = "uh60" },
    },
  },
  jp = {
    [G] = {
      -- 12-16（用户「你把坦克从2战开始吧 每个系」「从sketch上找」）：二战的两级排在每一列最前面（Sketchfab 真模型，tools/models/blveh.json）
      --   一级九七式中战车 Chi-Ha（57 毫米短炮），二级三式中战车 Chi-Nu（75 毫米），后面接 74 式
      { "jp_chiha", "九七式中战车 Chi-Ha", "Type 97 Chi-Ha", 1938, 1, 1, 1.3, veh = "chiha" },
      { "jp_chinu", "三式中战车 Chi-Nu", "Type 3 Chi-Nu", 1944, 2, 1, 3.3, veh = "chinu" },
      { "jp_type74", "74式主战坦克", "Type 74", 1975, 4, 1, 7.7, veh = "type74" },   -- 12-02 平衡 8.0 → 7.7：同 M60 / 豹 1 的炮、弹，装甲更薄
      { "jp_type74g", "74式改", "Type 74 (G)", 1993, 6, 1, 8.3, veh = "type74g" },   -- 12-02 平衡 8.7 → 8.3：同豹 1A5（一样的 105 炮、DM33）
      { "jp_type10", "10式主战坦克", "Type 10", 2012, 8, 2, 11.3, veh = "type10" },
      -- 11-27（用户「德国目前没飞机 包括很多缺的载具全部做一下」）：「轻型 / 歼击车」一列原来空着，补 87 式侦察警戒车（Sketchfab 真模型，
      --   tools/models/blveh.json type87rcv）；四级这样有两辆，研究六级的 10 式要两辆都研究完
      { "jp_type87rcv", "87式侦察警戒车", "Type 87 RCV", 1987, 6, 3, 7.3, veh = "type87rcv", scout = true },
    },
    [A] = {
      { "jp_f15j", "F-15J 鹰", "F-15J", 1981, 5, 1, 12.3, veh = "f15" },
      { "jp_f15jm", "F-15J（M）", "F-15J (M)", 2007, 8, 1, 13.0, base = "f15" },
      { "jp_f35a", "F-35A 闪电II", "F-35A", 2018, 9, 1, 14.0, veh = "f35" },
      { "jp_f2a", "F-2A", "F-2A", 2000, 7, 3, 12.3, base = "f16" },
    },
    [H] = {   -- 日本：AH-1S、AH-64DJ（攻击；AH-64DJ 借同族的模型）；UH-60JA（多用途，借同族的模型）。OH-1 没有能用的模型，删了；CH-47J 纯运输，11-26 删了
      { "jp_ah1s", "AH-1S 眼镜蛇", "AH-1S Cobra", 1979, 5, 1, 8.7, veh = "ah1s" },
      { "jp_ah64dj", "AH-64DJ", "AH-64DJ", 2006, 8, 1, 10.7, veh = "ah64dj", model = "ah64e" },
      { "jp_uh60ja", "UH-60JA", "UH-60JA", 1997, 7, 2, 8.3, veh = "uh60ja", model = "uh60" },
    },
  },
  ru = {
    [G] = {
      -- 12-16（用户「你把坦克从2战开始吧 每个系」「从sketch上找」）：二战的两级排在每一列最前面（Sketchfab 真模型，tools/models/blveh.json）
      --   一级 KV-1（1941，ZiS-5；重型 → 第二条线打头），二级 T-34（1942 年型）→ T-34-85（1944；模型同中系引进的那辆）接在第一列，
      --   SU-100（1945；模型同中系引进的那辆）打头「歼击车」一列（后面是三级的 BRDM-2 侦察车）
      { "ru_kv1", "KV-1（ZiS-5）", "KV-1 (ZiS-5)", 1941, 1, 2, 4.7, veh = "kv1" },
      { "ru_t34", "T-34（1942年型）", "T-34 (1942)", 1942, 2, 1, 4.0, veh = "t34m42" },
      { "ru_t3485", "T-34-85", "T-34-85", 1944, 2, 1, 5.7, veh = "t3485" },
      { "ru_su100", "SU-100", "SU-100", 1945, 2, 3, 6.0, veh = "su100" },
      { "ru_t72", "T-72 乌拉尔", "T-72 Ural", 1973, 4, 1, 8.0, veh = "t72ural", model = "t72b3", free = true },   -- T-55 / T-62 没有原模型（删了；11-27 又找了一遍：Sketchfab 上能下的不是扒的就是粗模）
      { "ru_t72a", "T-72A", "T-72A", 1979, 5, 1, 8.7, veh = "t72a", model = "t72b3" },
      { "ru_t72b", "T-72B", "T-72B", 1985, 6, 1, 9.7, veh = "t72b", model = "t72b3" },
      { "ru_t90a", "T-90A", "T-90A", 2004, 7, 1, 10.7, veh = "t90a", model = "t90m" },   -- 11-27 拆开重叠的版本：原来写 base 借 T-90M
      { "ru_t72b3", "T-72B3", "T-72B3", 2013, 8, 1, 11.0, veh = "t72b3" },
      { "ru_t90m", "T-90M 突破-3", "T-90M", 2020, 9, 1, 12.0, veh = "t90m" },
      { "ru_t64a", "T-64A", "T-64A", 1969, 4, 2, 8.3, veh = "t64a" },
      { "ru_t64b", "T-64B", "T-64B", 1976, 5, 2, 9.3, veh = "t64b" },
      { "ru_t80b", "T-80B", "T-80B", 1978, 5, 2, 9.7, veh = "t80b", model = "t80u" },
      { "ru_t80u", "T-80U", "T-80U", 1985, 6, 2, 10.7, veh = "t80u" },
      { "ru_t80bvm", "T-80BVM", "T-80BVM", 2018, 9, 2, 11.7, veh = "t80bvm", model = "t80u" },
      { "ru_bmp1", "BMP-1", "BMP-1", 1966, 3, 4, 6.7, veh = "bmp1" },
      { "ru_bmp2", "BMP-2", "BMP-2", 1980, 5, 4, 7.7, veh = "bmp2" },
      { "ru_bmp2m", "BMP-2M", "BMP-2M", 2000, 7, 4, 9.3, veh = "bmp2m", model = "bmp2" },
      -- 11-29（用户「做完这些再做个bmpt」「bmpt用这个」）：BMPT「终结者」坦克支援战车，T-90 底盘（2011 年起少量装备），步兵战车这一列接在 BMP-2M 后面
      { "ru_bmpt", "BMPT「终结者」", "BMPT Terminator", 2011, 9, 4, 10.7, veh = "bmpt" },   -- 战雷：VII 级、12.0；12-02 平衡 → 10.7：30 毫米炮打不动 12.0 的正面
      -- 11-27（用户「很多缺的载具全部做一下」、待办「各系各分支补 1 级车」）：「轻型 / 歼击车」一列原来空着、坦克几列没有 1 级——
      --   补 BRDM-2（1 级，Sketchfab 真模型，blveh.json brdm2）。它是装甲侦察车、不是坦克（scout）：起步车照旧是 T-64A
      --   （用户 11-26「每个系从只给一辆最基础的坦克开始」——一挺 14.5 毫米机枪的侦察车打不动任何坦克，新玩家开它没法玩）。
      --   「自行防空」补 9K31 箭-1（2 级，blveh.json strela1），接在铠甲前面
      { "ru_brdm2", "BRDM-2", "BRDM-2", 1963, 3, 3, 5.7, veh = "brdm2", scout = true },
      { "ru_strela1", "9K31「箭-1」", "9K31 Strela-1", 1968, 4, 5, 7.0, veh = "strela1" },
      { "ru_pantsir", "铠甲-S1", "Pantsir-S1", 2012, 8, 5, 10.7, veh = "pantsir" },
    },
    [A] = {   -- 用户 11-26 给的原模型：米格-29、苏-25、苏-35S、T-50、苏-57（bohmerang / Immersive3A）；苏-27 系借苏-35S 的模型（原来借歼-11 的，机身上是中国机徽）
      -- 苏-15TM（12-01 用户发的 Tim Samedov 的模型「这个也做进去」）：战雷 VI 级、9.7——国土防空军的截击机，排在米格-29 前面
      { "ru_su15tm", "苏-15TM", "Su-15TM", 1971, 5, 1, 9.7, veh = "su15" },
      { "ru_mig29", "米格-29（9.12）", "MiG-29 (9.12)", 1983, 6, 1, 12.0, veh = "mig29" },
      { "ru_su27", "苏-27", "Su-27", 1985, 6, 2, 12.7, veh = "su27" },
      { "ru_su27sm", "苏-27SM", "Su-27SM", 2004, 7, 2, 13.0, base = "su27" },
      { "ru_su30sm", "苏-30SM", "Su-30SM", 2012, 8, 2, 13.3, base = "j16" },
      { "ru_su35s", "苏-35S", "Su-35S", 2014, 8, 2, 13.7, veh = "su35" },
      { "ru_t50", "T-50（苏-57 原型机）", "T-50 (Su-57 prototype)", 2010, 9, 2, 14.0, veh = "t50" },
      { "ru_su57", "苏-57", "Su-57", 2020, 9, 2, 14.3, veh = "su57" },
      { "ru_su25", "苏-25「白嘴鸦」", "Su-25 Frogfoot", 1981, 5, 3, 10.3, veh = "su25" },
    },
    [H] = {   -- 俄罗斯：米-24、米-28N、卡-52（攻击）；米-8（运输）
      { "ru_mi24", "米-24V", "Mi-24V", 1976, 5, 1, 8.7, veh = "mi24" },
      { "ru_mi28", "米-28N", "Mi-28N", 2009, 8, 1, 10.3, veh = "mi28" },
      { "ru_ka52", "卡-52", "Ka-52", 2011, 8, 1, 10.7, veh = "ka52" },
      { "ru_ka58", "卡-58 黑色幽灵", "Ka-58 Black Ghost", 2019, 9, 1, 11.3, veh = "ka58" },   -- 12-01：aidenblakeordonez 的模型（用户说认识作者、是他自己做的）
      { "ru_mi8", "米-8MT", "Mi-8MT", 1967, 3, 2, 6.7, veh = "mi8" },
    },
  },
}

-- 起步车（用户 11-26：「不要一开始就给人解锁那么多坦克 就每个系从只给一辆最基础的坦克开始」）：每系每棵树只白送一辆，
--   按规则现算、不逐项写死（上面行里的 free = true 不再看）——以后加了更老的车，白送的自动换成它：
--   各列打头（没有前置）的车里，最低一级、年份最老的那一辆（再一样按战斗等级低的、列表里靠前的）；
--   地面树只在坦克那几列（主战、第二条线、轻型）里挑，一辆坦克都没有才看步战车、防空车；
--   轻型那一列里的侦察车（scout：BRDM-2、87 式侦察警戒车）不算坦克，不挑它；
--   直升机树、固定翼哪一列都行（11-26 纯运输直升机删了：起步的是最老、级别最低的那架——米-8MT、UH-1N、AH-1S、米-171（12-01 起；原来是直-8）、虎式）
--   11-28 用户「送就只送1级载具 飞机要拿金币买」：只有地面树的起步车白送（还得是一级），飞机、直升机树的不送了
local STARTER_COLS = { ground = { [1] = true, [2] = true, [3] = true } }
--   11-28「送就只送1级载具」：先找一级的坦克；没有一级坦克就找一级的步战车、防空车（俄系：T-72 乌拉尔是二级，白送一级的 BMP-1）；
--   整棵树连一辆一级车都没有（日系：最老的是二级的 74 式）才照旧送最老的那辆坦克——不然这个系一辆车都开不了
local function pickStarter(list, br)
  local pref = STARTER_COLS[br]
  local function best(ok)
    local b, bi
    for i, it in ipairs(list) do
      if it.prev == nil and ok(it) then
        local better = not b
        if b then
          if it.rank ~= b.rank then better = it.rank < b.rank
          elseif (it.year or 0) ~= (b.year or 0) then better = (it.year or 0) < (b.year or 0)
          elseif it.br ~= b.br then better = it.br < b.br
          else better = i < bi end
        end
        if better then b, bi = it, i end
      end
    end
    return b
  end
  if not pref then return best(function() return true end) end
  --   11-28：引进的车（nostart：T-34-85 这类比本国起步车更老的外国车）不当起步车——不然一加进来白送的就换了，已有存档里那辆白送车没了
  return best(function(it) return it.rank == 1 and pref[it.col] and not it.scout and not it.nostart end)
    or best(function(it) return it.rank == 1 and not it.scout and not it.nostart end)
    or best(function(it) return pref[it.col] and not it.scout and not it.nostart end)
    or best(function() return true end)
end
TT.pickStarter = pickStarter   -- 测试用：拿一份假的车单验证规则
-- 12-16 科技树前面加二战两级以前白送的起步车：老档读进来补记成研究完、买下（Tech.lua 读档；白送的车档里本来不记）
TT.OLD_START = { "cn_59", "de_leo1", "us_m60", "jp_type74", "ru_bmp1" }
TT.START = {}   -- [系][树] = 起步车的 key（这棵树空着就没有）

-- 展开：每项变成表，记前置（同一列的上一项）、研究点、价格
TT.byKey = {}
TT.list = {}   -- [系][树] = { 项, ... }（按列、按顺序）
for _, nat in ipairs(TT.NATIONS) do
  TT.START[nat] = {}
  TT.list[nat] = {}
  for _, br in ipairs(TT.BRANCHES) do
    local out, lastInCol = {}, {}
    for _, row in ipairs(LIST[nat][br]) do
      local it = { key = row[1], name = row[2], en = row[3], year = row[4], rank = row[5], col = row[6], br = row[7],
        veh = row.veh, base = row.base, model = row.model, scout = row.scout, nostart = row.nostart, nat = nat, branch = br }
      it.play = it.veh or it.base   -- 出车开哪一型
      it.stand = it.veh == nil      -- 暂用别的型号（模型和性能都借）
      -- model：性能是这一型自己的（VehDefs 里有它的炮、弹、装甲、机动），只是还没有它自己的模型，借同族那一型的真模型
      --   （用户 11-25「需要模型自己找」：T-80B 借 T-80U、豹 2A4 借 2A6、M60A1 借 M60A3 的模型；ImportedMeta 的 alias 把它指到那个模型）
      local prev = lastInCol[it.col]
      if prev and prev.rank > it.rank then prev = nil end   -- 写错顺序（上面比下面级别高）就不连
      it.prev = prev and prev.key or nil
      lastInCol[it.col] = it
      local R = TT.RANKS[it.rank]
      it.rp, it.cost = R.rp, R.cost
      it.free = false   -- 白送的只有起步车（下面按规则挑）
      table.insert(out, it)
      TT.byKey[it.key] = it
    end
    -- 只白送地面树的一级车（用户 11-28「送就只送1级载具 飞机要拿金币买」）：飞机、直升机树没有起步车，要拿金币买
    local st = (br == "ground") and pickStarter(out, br) or nil
    if st then
      st.free = true
      TT.START[nat][br] = st.key
    end
    TT.list[nat][br] = out
  end
end

-- 型号 → 科技树里第一个用它自己性能的项（沙盒、电脑车没有 TreeKey：观瞄 WtOptics 按它查年代、国家）
TT.byVeh = {}
for _, nat in ipairs(TT.NATIONS) do
  for _, br in ipairs(TT.BRANCHES) do
    for _, it in ipairs(TT.list[nat][br]) do
      if it.veh and TT.byVeh[it.veh] == nil then TT.byVeh[it.veh] = it end
    end
  end
end
-- 老的 m1a1（老模式、老 AI 名单还在开）11-27 起不是哪一项的 veh 了（科技树的 M1A1 开 m1a1base）：沙盒、电脑车按型号找年代、国家时照旧认 us_m1a1
--   （同一年、同一国：观瞄、火控代跟原来一样）
TT.byVeh.m1a1 = TT.byVeh.m1a1 or TT.byKey.us_m1a1

function TT.get(key) return TT.byKey[key] end
-- 这一系这棵树的起步车（白送的那一辆；树空着返回 nil）
function TT.starter(nat, br)
  local k = TT.START[nat] and TT.START[nat][br]
  return k and TT.byKey[k] or nil
end
-- 战斗等级的写法（10.0 → "10.0"）
function TT.brText(v) return string.format("%.1f", v or 0) end
-- 阵容的战斗等级：里面最高的那辆
function TT.lineupBr(keys)
  local m = 0
  for _, k in ipairs(keys or {}) do
    local it = TT.byKey[k]
    if it and it.br > m then m = it.br end
  end
  return m
end
-- 存档（每人）：res[key] = true 研究完、own[key] = true 买下、rp[key] = 攒了多少、cur[系 .. ":" .. 树] = 正在研究的 key
--   能不能研究这一辆：没研究完、前置研究完了、这一级开了（上一级研究完 RANK_NEED 辆）
function TT.rankOpen(save, nat, branch, rank)
  if rank <= 1 then return true end
  -- 12-16：科技树前面加二战两级以前就有的老档（Tech.lua 读档时记 wwOld）——原来的一级（现在的 III 级）照旧直接开着，
  --   不用回头先研究二战的车（老档里这一级以上研究到哪儿还接着研究）
  if save and save.wwOld and rank == TT.WW + 1 then return true end
  local B = TT.BRANCH[branch]
  local need = ((B and B.need) or TT.RANK_NEED)[rank - 1] or 2
  local n, cnt = 0, 0
  for _, it in ipairs(TT.list[nat][branch]) do
    if it.rank == rank - 1 then
      cnt += 1
      if (save.res or {})[it.key] or it.free then n += 1 end
    end
  end
  -- 上一级这棵树一辆都没有（直升机树车少，比如德国直接从五级的虎式开始）：再往上一级看，不把整棵树锁死；
  --   上一级只有一辆、要研究两辆的，研究完那一辆就算
  if cnt == 0 then return TT.rankOpen(save, nat, branch, rank - 1) end
  return n >= math.min(need, cnt)
end
-- 解锁这一级还差什么（界面上写，规则同 rankOpen）：返回 上一级研究完几辆、要几辆、看的是哪一级（上一级这棵树没车就再往上看）
function TT.rankNeed(save, nat, branch, rank)
  if save and save.wwOld and rank == TT.WW + 1 then return 0, 0, 1 end
  local B = TT.BRANCH[branch]
  for r = rank - 1, 1, -1 do
    local need = ((B and B.need) or TT.RANK_NEED)[r] or 2
    local n, cnt = 0, 0
    for _, it in ipairs(TT.list[nat][branch]) do
      if it.rank == r then
        cnt += 1
        if (save.res or {})[it.key] or it.free then n += 1 end
      end
    end
    if cnt > 0 then return n, math.min(need, cnt), r end
  end
  return 0, 0, 1
end
function TT.researched(save, key)
  local it = TT.byKey[key]
  return it ~= nil and (it.free or (save.res or {})[key] == true)
end
function TT.owned(save, key)
  local it = TT.byKey[key]
  return it ~= nil and (it.free or (save.own or {})[key] == true)
end
function TT.canResearch(save, key)
  local it = TT.byKey[key]
  if not it or TT.researched(save, key) then return false, "done" end
  if it.prev and not TT.researched(save, it.prev) then return false, "prev" end
  if not TT.rankOpen(save, it.nat, it.branch, it.rank) then return false, "rank" end
  return true
end

-- 真车的标准涂装（用户 11-25「很多车涂装纯米黄你给他改回原本颜色」）：还没有原模型、用零件拼的暂用车按这个上色，
--   不再按阵营一律刷沙色 / 林地绿。base 车体主色、dark 深色（迷彩深色块、阴影处）、light 浅色（迷彩浅色块、边角）；sRGB 0–255
--   解放军：早年 PLA 绿，2005 年以后的数码林地按绿褐近似；苏俄：4BO 绿，2010 年后偏卡其；
--   联邦国防军：1984 年以前 RAL 6014 黄橄榄，以后北约三色（RAL 6031 青铜绿 + 9021 焦油黑 + 8027 皮革棕）；
--   美军：1975 年以前 FS 34087 橄榄绿，1976–1990 MERDC / 北约林地三色，1991 年以后 CARC 686 沙色；陆上自卫队：橄榄绿 + 褐色两色
local PAINT = {
  cn = { { 2004, { 72, 86, 56 }, { 52, 62, 40 }, { 98, 108, 74 } }, { 9999, { 86, 96, 64 }, { 60, 58, 42 }, { 122, 120, 88 } } },
  ru = { { 2009, { 74, 88, 52 }, { 50, 60, 36 }, { 96, 108, 70 } }, { 9999, { 90, 92, 62 }, { 56, 58, 40 }, { 120, 118, 84 } } },
  de = { { 1983, { 92, 88, 62 }, { 64, 60, 42 }, { 118, 112, 82 } }, { 9999, { 64, 74, 58 }, { 36, 36, 34 }, { 82, 66, 50 } } },
  us = { { 1975, { 80, 84, 56 }, { 54, 58, 40 }, { 104, 104, 74 } }, { 1990, { 62, 72, 52 }, { 38, 38, 34 }, { 86, 72, 52 } },
    { 9999, { 176, 158, 116 }, { 128, 114, 84 }, { 198, 184, 146 } } },
  jp = { { 9999, { 82, 86, 60 }, { 80, 62, 46 }, { 106, 108, 80 } } },
}
function TT.paint(it)
  local list = it and PAINT[it.nat]
  if not list then return nil end
  for _, p in ipairs(list) do
    if (it.year or 0) <= p[1] then return { base = p[2], dark = p[3], light = p[4] } end
  end
  return nil
end

return TT

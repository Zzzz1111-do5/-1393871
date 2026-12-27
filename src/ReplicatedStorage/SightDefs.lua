--!optimize 2
-- 全面大战场（共用）——坦克炮长瞄准镜、车长望远镜的分划（用户 11-27：「坦克的开镜你直接去按照战雷的做」，发了一张截图「这个样子」，
--   「然后再做一个望远镜」；11-26 看了旧的红色分划嫌难看：「照真镜子重画：白天黑色细线、上方各弹种距离表尺 + 指示线、两边每格 4 密位、
--   左下 2.7 米测距曲线、按密位随倍率缩放」）。客户端 GunSight.lua 照这里画；这里只有数和算法（纯 Lua，模拟测试直接 require）。
--   · 全屏：不再套圆形目镜 / 热像的方框，画面铺满，分划是细线（白天黑色；黑热、夜视黑色；白热亮色；夜里白天通道开分划照明是暗红）
--   · 尺寸都按密位：一圈分成 6000（苏联、中国：「千分之一」≈ 1.047 毫弧度）或 6400（北约、日本 ≈ 0.982 毫弧度）；
--     屏幕上一密位多少像素按镜头视场算（GunSight），换倍率整套分划跟着放大缩小（真镜子是第一焦平面那样）
--   · 表尺（下坠刻度，截图里竖线左边那一列 4 8 12 …）：按「现在这一发弹」的真弹道（Ballistics.superElev）每 200 米一格、每 400 米写数（百米），
--     画在「比装定的距离多抬 / 少抬多少」的地方——装定 0 米时全在中心下面（截图那样）；装定 1200 米时「12」正好在中心，近的在上面、远的在下面。
--     装定距离：PageUp / PageDown 每次 100 米（手动），R 测距以后自动装定（没有激光测距机的是车长估距）
--   · 苏式光学（TSh、TPD）上方还有各弹种的距离表尺 + 一根指示线（真镜子摇表尺手轮挪这根线），左下 2.7 米高目标的测距曲线
local S = {}

S.UNIT = { east = 6000, west = 6400 }

-- 每一家分划（FAMILY）：
--   unit 密位制；center 瞄准标（chev 苏式 ^ 尖、box 方框、cross 十字留空、dot 十字 + 圆点）；
--   lat 横线上的刻度 { step 每格几密位、label 每几密位写数、ext 刻度画到几密位、gap 中心留空几密位 }；
--   vline 中心往下那根竖线（从几密位开始）；ladder 表尺（"left" 竖线左边一列刻度，"bars" 北约式横杠）；
--   top 上方各弹种表尺；stadia 测距曲线（目标高几米）；digital 镜下数字读数（距离、弹种、待发）
S.FAMILY = {
  -- 战雷的「默认网格瞄准镜」（Default grid sight）：战雷里每辆坦克默认都是这一套分划（各车不一样的是倍率、有没有激光测距、夜视 / 热像）。
  --   12-04 用户「不同坦克的各种ui 准心 开镜等 全部跟战雷对齐」「ui也要完美还原」——照战雷官方维基「User-made sighting reticles」
  --   （wiki.warthunder.com/cdk/creation_sight）列的默认参数 + 那一页上瞄准镜设置的官方截图（2560 × 1440）逐项量的尺寸，数在下面 S.WT。
  --   横线、竖线从中心穿过铺满全屏；横线上每 4 密位一格、每 8 密位写数；竖线左边是这一发弹的距离刻度（每 200 米一格、每 400 米写百米数）
  wt = { unit = 6000, center = "none", lat = { step = 4, label = 8, ext = 32, gap = 0 }, vline = 0, ladder = "wt", top = false, stadia = nil, digital = false,
    wt = true, zh = "瞄准镜", en = "Gunner sight" },
  -- 微电影里炮长镜那一套（12-27 用户「把宣传片的画质和开镜准心在游戏里实现」；照 tools/film/fx.py 的 ui_s04，尺寸在下面 S.FILM）：
  --   圆形目镜 + 荧光绿细线：中心一个点、左右两短横、下面一短竖；横的密位尺（格子跟着倍率挑）；下面一列这一发弹的距离横杠；
  --   目镜外的黑边上，左边方位 / 俯仰 / 倍率 / 光电通道 / 稳定，右边测距 / 弹种 / 待发，全是真读数
  film = { unit = 6000, center = "film", lat = { step = 1, label = 5, ext = 120, gap = 0 }, vline = 0, ladder = "wt", top = false, stadia = nil, digital = false,
    wt = true, film = true, zh = "炮长镜", en = "Gunner sight" },
  -- 苏式光学 TSh 系列（TSh-2B-32P、TSh-2B-41……：59 / 69 式、BMP-1 的 1PN22、BRDM-2 的 PP-61AM 照这个样子）
  tsh = { unit = 6000, center = "chev", lat = { step = 4, label = 8, ext = 32, gap = 3 }, vline = 3, ladder = "left", top = true, stadia = 2.7, digital = false,
    zh = "TSh 光学瞄准镜", en = "TSh optical sight" },
  -- 苏式测距瞄准镜 TPD-2 / TPD-K1（T-64A / B、T-72 乌拉尔 / A）：同 TSh 的分划，TPD-K1 有激光测距（镜下四位数）
  tpd = { unit = 6000, center = "chev", lat = { step = 4, label = 8, ext = 32, gap = 3 }, vline = 3, ladder = "left", top = true, stadia = 2.7, digital = "lrf",
    zh = "TPD 测距瞄准镜", en = "TPD rangefinder sight" },
  -- 苏式 / 中式数字火控（1G42、1G46、「松树-U」、96 / 99 式）：^ 尖 + 两边横线，镜下距离、弹种、待发；弹道计算机自动装定，没有下坠刻度
  sovmod = { unit = 6000, center = "chev", lat = { step = 4, label = 8, ext = 24, gap = 4 }, vline = 4, vlen = 10, ladder = nil, top = false, stadia = nil, digital = true,
    zh = "数字火控瞄准镜", en = "Digital FCS sight" },
  -- 北约早期弹道分划（M60 的 M105D、豹 1 的 TZF、M551、74 式早期）：细十字留空、中心往下一排各距离的横杠（北约式表尺）
  nato1 = { unit = 6400, center = "cross", lat = { step = 5, label = 10, ext = 30, gap = 2 }, vline = 2, ladder = "bars", top = false, stadia = nil, digital = false,
    zh = "弹道分划望远镜", en = "Ballistic telescope" },
  -- 北约激光测距 + 模拟计算机（M60A3 TTS、M1 / M1A1 的 GPS、豹 1A5、豹 2A4 的 EMES-15）：方框瞄准标、两边横线
  natolrf = { unit = 6400, center = "box", lat = { step = 5, label = 10, ext = 30, gap = 4 }, vline = 4, vlen = 14, ladder = nil, top = false, stadia = nil, digital = true,
    zh = "激光测距瞄准镜", en = "LRF sight" },
  -- 北约数字火控（M1A2 / SEP、豹 2A6 / 2A7V、勒克莱尔、10 式）：十字留空 + 圆点
  natodig = { unit = 6400, center = "dot", lat = { step = 5, label = 10, ext = 20, gap = 3 }, vline = 3, vlen = 12, ladder = nil, top = false, stadia = nil, digital = true,
    zh = "数字火控瞄准镜", en = "Digital FCS sight" },
  -- 12-16 二战的光学瞄准镜：德式 TZF（III / IV 号、虎式：尖三角瞄准标 + 两边刻度，同苏式 TSh 的老祖宗——TSh 本来就是照 TZF 学的）、
  --   美日的老式望远镜（M4 的 M70F、M26 的 M71C、日本战车的瞄准镜：细十字 + 一排落点横杠，同北约早期）
  tzf = { unit = 6400, center = "chev", lat = { step = 4, label = 8, ext = 32, gap = 3 }, vline = 3, ladder = "left", top = false, stadia = nil, digital = false,
    zh = "TZF 光学瞄准镜", en = "TZF optical sight" },
  ww2t = { unit = 6400, center = "cross", lat = { step = 5, label = 10, ext = 30, gap = 2 }, vline = 2, ladder = "bars", top = false, stadia = nil, digital = false,
    zh = "光学瞄准镜", en = "Telescopic sight" },
  -- 防空车（12-02 用户「防空车开镜是这样的」+ 截图）：一根横线、一根竖线都铺满全屏、从中心穿过不留空；横线上每 4 密位一格、
  --   每 8 密位写数（8 16 24 32，写在线上面），刻度上下都出头；没有瞄准标（中间是防空火控的导引头小圈）；顶上航向带是绿色的
  aa = { unit = 6000, center = "none", lat = { step = 4, label = 8, ext = 32, gap = 0 }, vline = 0, ladder = nil, top = false, stadia = nil, digital = false,
    aa = true, zh = "防空瞄准镜", en = "AA sight" },
}

-- 按科技树的键指定（先查它：同一个模型的不同版本——us_m2 和 m2a3、de_leo2a0 和 2a4、cn_96 和 96b——镜子不一样），再按型号，都没写的按 WtOptics.kit 推。
--   真车：TSh-2-22（59 式仿制）、TPD-2-49（T-64A、T-72 乌拉尔：镜内光学测距）、TPD-K1（T-72A / B：激光）、1G42（T-64B、T-80B）、1G46（T-80U、T-90A）、
--   松树-U（T-72B3、T-80BVM、T-90M）；1PN22（BMP-1、86 式）、BPK（BMP-2）；M105D（M60、M60A1）、TZF（豹 1）；GPS（M1 / IPM1 / M1A1）、
--   EMES-15（豹 2A0～A4）；74 式有红宝石激光测距 + 模拟计算机（激光一代）；87 式侦察警戒车没有激光（VehDefs NO_LRF）
S.TREE = {
  cn_59 = "tsh", cn_t3485 = "tsh", cn_su100 = "tsh", cn_86 = "tsh", ru_bmp1 = "tsh", ru_bmp2 = "tsh", ru_brdm2 = "tsh", ru_strela1 = "tsh",
  cn_69 = "tpd", ru_t64a = "tpd", ru_t72 = "tpd", ru_t72a = "tpd", ru_t72b = "tpd",
  ru_t64b = "sovmod", ru_t80b = "sovmod", ru_t80u = "sovmod", ru_t90a = "sovmod", ru_t72b3 = "sovmod", ru_t80bvm = "sovmod", ru_t90m = "sovmod",
  ru_bmp2m = "sovmod", ru_pantsir = "sovmod",
  cn_96 = "sovmod", cn_96a = "sovmod", cn_96b = "sovmod", cn_99 = "sovmod", cn_99a = "sovmod", cn_pgl625 = "sovmod",
  us_m60 = "nato1", us_m60a1 = "nato1", us_m60a1rise = "nato1", us_m551 = "nato1", us_m2 = "nato1", us_m2a2 = "nato1",
  us_m60a3 = "natolrf", us_m1 = "natolrf", us_m1ip = "natolrf", us_m1a1 = "natolrf", us_m1a1hc = "natolrf",
  us_m1a2 = "natodig", us_m1a2sep = "natodig", us_m1a2sep2 = "natodig", us_m1a2sep3 = "natodig", us_m2a3 = "natodig",
  de_leo1 = "nato1", de_kpz70 = "nato1", de_marder1a3 = "nato1", de_leo1a1a1 = "nato1", de_leo1a5 = "natolrf", de_leo2a0 = "natolrf", de_leo2a4 = "natolrf",
  de_leo2a5 = "natodig", de_leo2a6 = "natodig", de_leo2a7v = "natodig",
  jp_type74 = "natolrf", jp_type74g = "natolrf", jp_type10 = "natodig", jp_type87rcv = "nato1",
  -- 12-02 新加的防空车：中系数字火控（同 PGL-625）；M42 老式光学瞄准具、ADATS 激光测距、NASAMS 数字
  cn_pgz95 = "sovmod", cn_pgz09 = "sovmod", cn_hq17 = "sovmod", cn_fk2000 = "sovmod", us_m42 = "nato1", us_adats = "natolrf", us_nasams = "natodig",
  -- 12-16 二战的坦克：苏式（T-26 的 TOP、T-34 的 TMFD、KV-1）照 TSh；德式 TZF；美、日、中系的 M4A4 老式望远镜
  cn_t26 = "tsh", ru_kv1 = "tsh", ru_t34 = "tsh", ru_t3485 = "tsh", ru_su100 = "tsh",
  de_pz3j = "tzf", de_pz4h = "tzf", de_tiger1 = "tzf",
  us_m4 = "ww2t", us_m26 = "ww2t", cn_m4a4 = "ww2t", jp_chiha = "ww2t", jp_chinu = "ww2t",
}
S.VEH = {
  type59 = "tsh", t3485 = "tsh", su100 = "tsh", bmp1 = "tsh", bmp2 = "tsh", brdm2 = "tsh", strela1 = "tsh",
  type69 = "tpd", t64a = "tpd", t72ural = "tpd", t72a = "tpd", t72b = "tpd",
  t64b = "sovmod", t80b = "sovmod", t80u = "sovmod", t80bvm = "sovmod", t90m = "sovmod", t72b3 = "sovmod", ztz96 = "sovmod", ztz99a = "sovmod", bmp2m = "sovmod", pantsir = "sovmod",
  m60a1 = "nato1", m551 = "nato1", leo1 = "nato1", kpz70 = "nato1", type87rcv = "nato1",
  m60a3 = "natolrf", m1a1 = "natolrf", leo1a5 = "natolrf", leo2a4 = "natolrf", type74 = "natolrf", type74g = "natolrf",
  marder1a3 = "nato1", m1a2 = "natodig", leo2a6 = "natodig", leo2a7v = "natodig", leclerc = "natodig", type10 = "natodig", m2a3 = "natodig",
  pgz95 = "sovmod", pgz07 = "sovmod", hq17 = "sovmod", fk2000 = "sovmod", m42 = "nato1", adats = "natolrf", nasams = "natodig",   -- 12-02
  t26 = "tsh", kv1 = "tsh", t34m42 = "tsh", pz3j = "tzf", pz4h = "tzf", tiger1 = "tzf", sherman = "ww2t", m4a4 = "ww2t", m26 = "ww2t", chiha = "ww2t", chinu = "ww2t",   -- 12-16 二战
}

-- 战雷默认网格瞄准镜的尺寸（S.FAMILY.wt）。来源：官方文档的默认参数（括号里是参数名）+ 官方图上逐像素量的。
--   12-06 重量（用户「坦克炮瞄准镜不够还原」）：参照换成官方 2024 年「Customizable Tank Reticles」视频里的 Default grid sight（1600 × 860）
--   和官方维基《Optics》的十一张 1080p 截图。和 12-04 那一版（按文档页一张 1440p 的图量的）差在三处：
--     ① 那张图不是最低倍率——「屏高」这一类的尺寸在战雷里跟着倍率放大（当前倍率 ÷ 最低倍率 = k：距离刻度离中心多远、线多长、字多大、
--        测距读数的位置都乘 k；维基上 2.1 倍、3.5 倍的两张图量出来都对得上），我当成了不随倍率变、数又大了三成
--     ② 字是粗体、比原来大（数字本身高 0.0128 屏高；原来 0.0083、细体等宽字）
--     ③ 外框是圆的（下面 mask），不是四边渐黑的方框
--   「屏高」= 最低倍率时占屏幕高度的比例；密位的随视场走
S.WT = {
  mil = 6000,                    -- thousandth "ussr"
  hTick = { 3, 2 },              -- 横线上的刻度上下各出头几密位：写数的 3、不写数的 2（2024 视频：每密位 9.94 像素，出头 30 / 20 像素）
  hLabGap = 0.0105,              -- 刻度数字的底边离刻度顶多远（屏高；视频 9 像素）
  font = 0.0194,                 -- 刻度数字的字号（屏高；数字本身高 11 像素 = 0.0128 屏高，粗体）
  ladMinor = { -0.175, -0.1512 },    -- 距离刻度不写数的那根：两端离中心（屏高，左负；视频 -150.5 ～ -130 像素）
  ladMajor = { -0.1814, -0.1395 },   -- 写数的那根（-156 ～ -120 像素）
  ladLab = -0.186,               -- 数字右边缘（-160 像素）
  axis = { 0.0035, 0.0058 },     -- 中心竖线上同一距离的小刻度：半长（不写数 3 像素、写数 5 像素）
  rf = { x = 0.0067, y = -0.1227, font = 0.0247 },   -- 测距读数：左边缘离中心线 0.0067 屏高、中心在横线上方 0.1227 屏高；数字高 0.0163 屏高
  rfBar = { w = 0.05, h = 0.006, fill = { 0, 255, 0, 64 }, back = { 255, 255, 255, 64 } },   -- 测距进度条（rangefinderProgressBarColor1 / 2；宽高是估的）
  corr = { x = -0.203, y = -0.077, font = 0.0168 },   -- 装定距离的读数「距离: 800」：中心在中心左边 0.203、上面 0.077 屏高（维基《Optics》两张图一致）
  lineW = 1.3,                   -- 线宽：屏高 1080 时 1 像素、1440 时 2 像素（lineSizeMult 1）
  rmax = 6000,                   -- 距离刻度画到多远（米；截图上一直排到屏幕底，估）
  tape = { fade = 0.23, lab = 0.06 },   -- 顶上方位带：两头各 0.23 屏高（「Airborne radars」那张 1920 × 1080 的图上带子宽 ±250 像素；最外一成半淡出）；字之间至少 0.06 屏高
  -- 圆形的外框（镜筒的黑边）：{ 从多大半径开始暗, 到多大半径全黑 }（屏高），中间按 S 形变黑（量的那几个点和 smoothstep 差不到 0.04）
  --   old：老式光学瞄准镜（没有热像的车）——维基《Optics》历史模式的三张图：半径 560 像素（屏高 1080）以内是清楚的、760 像素以外全黑
  --   mod：带热像的新镜子——2024 视频（1600 × 860，半条对角线 908 像素）：640 像素开始暗、940 像素全黑（四个角是黑的，左右两边中间只暗一半）
  mask = { old = { 0.5185, 0.7037 }, mod = { 0.705, 1.035 } },   -- old 按屏高；mod 按半条对角线（12-06 夜：原来 0.744 / 1.093 屏高，窄屏上四个角暗不下来）
}

-- 微电影炮长镜的尺寸（像素，按画面宽 1920 / 高 1080 定的，别的窗口乘 k = min(宽 / 1920, 高 / 1080)）
S.FILM = {
  col = { 189, 255, 168 },       -- 荧光绿（片子里 0.74, 1.0, 0.66）
  dark = { 3, 4, 4 },            -- 目镜外的黑
  R = { h = 0.552, w = 0.31 },   -- 目镜半径：屏高的 0.552（上下稍微切掉一点，同片子），窄屏上不超过屏宽的 0.31（两边留出写读数的黑边）
  -- 目镜里往边上变暗：片子里是 1 - 0.62·smoothstep(0.62R, R)^1.5；用十六块转了角度的渐变叠出来，每块的不透明度
  --   A·smoothstep(x0·R, x1·R)^q（数值配的，任何方向差不到 0.01，看不出棱角）
  vig = { A = 0.2749, x0 = 0.5568, x1 = 0.9512, q = 2.2034 },
  dot = 1.7, bar = { 20, 54 }, vbar = { 20, 46 },   -- 中心：点的半径、左右横杠从多远到多远、下面竖杠
  scale = { 72, 400 },           -- 密位尺从多远画到多远
  tick = { 11, 6, 0.2 },         -- 大格、小格往上多高；往下出头是它的 0.2
  num = 13, numY = 19,           -- 格子下面的数：字号、中心在横线下面多远
  drop = { 13, 7 },              -- 距离横杠的半长（写数的、不写数的）
  box = { arm = 22, mx = 34, my = 30, from = 2.1 },   -- 目标框：四个角的边长、比车大多少、收拢前是几倍大
  ring = 46,                     -- 打激光时中心那个圈的半径
  colX = 1.4128,                 -- 两边读数离中心多远（目镜半径的倍数：片子里 842 / 596）
  row = { -188, -96, -4, 110, 144 },   -- 两边每一行标签的底边离中心多远
  lab = 17, val = 29, word = 27, tag = 21,   -- 字号：标签、数、字（弹种 / 待发）、单独一行的状态
}

-- 密位尺一格几密位、几格写一个数：格子之间至少 minPx 像素（低倍率 2 / 10，高倍率 1 / 5 或者 0.5 / 1）
function S.filmTicks(pxPerMil, minPx)
  for _, t in ipairs({ { 0.5, 2 }, { 1, 5 }, { 2, 5 }, { 5, 2 }, { 10, 5 }, { 20, 5 } }) do
    if t[1] * pxPerMil >= minPx then return t[1], t[2] end
  end
  return 50, 2
end

-- 倍率 → 镜头的视场（竖直方向，度）。战雷：水平视场 ≈ 73° ÷ 倍率（16:9；官方文档那几张截图量的——T-55A 3.5 倍每密位 5.47 像素（屏高 1080）
--   → 水平 20.8°，IT-1 8 倍 → 9.0°；估，差 1% 以内），竖直视场不随屏幕宽窄变。原来我们按「竖直 70° ÷ 倍率」，同样的倍率看着只有战雷的六成大
S.FOV1 = 73
function S.fovOf(mag)
  local h = math.rad(S.FOV1 / math.max(mag or 1, 0.5))
  return math.deg(2 * math.atan(math.tan(h / 2) * 9 / 16))
end
-- 反过来：视场 → 倍率（镜里写的「×3.5」）
function S.magOf(fov)
  local h = 2 * math.atan(math.tan(math.rad(fov) / 2) * 16 / 9)
  return S.FOV1 / math.max(math.deg(h), 0.01)
end

-- 分划用哪一套："film" 微电影里的炮长镜（所有坦克，12-27 起）；"wt" 战雷默认网格瞄准镜；"real" 按真车的镜子分家（TSh、TPD、数字火控、北约……，下面 TREE / VEH）。
--   "film" 和 "wt" 打法一样（画面跟着炮走、装定距离才抬炮……，Drive.lua 里都是按 ~= "real" 判的），只是镜里画的不一样
S.style = "film"

-- 这辆车用哪一家分划：kit = WtOptics.kit(...)（{ ret, east, gen … }），vid 型号，treeKey 科技树的键（可空），cat 车种（"aa" 防空车一律防空瞄准镜）
function S.familyOf(kit, vid, treeKey, cat)
  if cat == "aa" then return "aa", S.FAMILY.aa end
  if S.style == "film" then return "film", S.FAMILY.film end
  if S.style ~= "real" then return "wt", S.FAMILY.wt end
  local name = (treeKey and S.TREE[treeKey]) or (vid and S.VEH[vid])
  if not name then
    local ret = kit and kit.ret or "dig"
    local east = kit and kit.east == true
    if ret == "sov" then name = "tsh"
    elseif ret == "nato" then name = east and "tsh" or "nato1"
    elseif ret == "lrf" then name = east and "tpd" or "natolrf"
    else name = east and "sovmod" or "natodig" end
  end
  return name, S.FAMILY[name]
end

-- 一密位是多少弧度
function S.rad(unit) return 2 * math.pi / (unit or 6000) end

-- 表尺刻度：BAL = Ballistics 模块，a = 这发弹（Ballistics.AMMO 的一项），R0 = 装定距离（米），unit 密位制
--   返回 { { r = 米, y = 密位（往下为正）, label = "4" / nil（每 400 米写百米数） } … }；破甲 / 榴弹 3 公里内、穿甲 4 公里内
function S.ladder(BAL, a, R0, unit, rmaxAll)
  if not a or a.cls == "atgm" or a.cls == "can" then return {} end
  local rmax = rmaxAll or ({ ap = 4000, jet = 3000, heat = 3000, mpat = 3000, he = 4000 })[a.cls] or 3000
  local k = 1 / S.rad(unit)
  local th0 = (R0 and R0 >= 1) and BAL.superElev(a, R0, 0) or 0
  local out = {}
  for r = 200, rmax, 200 do
    local th = BAL.superElev(a, r, 0)
    table.insert(out, { r = r, y = (th - th0) * k, label = (r % 400 == 0) and tostring(r // 100) or nil })
  end
  return out
end

-- 上方各弹种表尺（苏式）：这门炮的每种弹一列（穿甲、破甲、榴弹……，不画导弹、霰弹、射流），同一个「多抬几密位」的比例尺——
--   指示线一根横着跨所有列，读哪一列就是那种弹装定了多远（真 TSh 镜子的表尺就是这么排的）
--   返回 { cols = { { key, cls, ticks = { { r, t（0 顶 … 1 底）, label } … } } … }, ind = 指示线位置（0…1），thMax }
function S.topScales(BAL, wid, curKey, R0, list)
  list = list or BAL.GUN[wid or ""]   -- list：这辆车这门炮现在能打的弹（没给照这门炮的整张表）
  if not list then return nil end
  local RMAX = { ap = 4000, heat = 3000, mpat = 3000, he = 4000 }
  local cols, thMax = {}, 0
  for _, key in ipairs(list) do
    local a = BAL.AMMO[key]
    local rm = a and RMAX[a.cls]
    if rm and #cols < 3 then
      local th = BAL.superElev(a, rm, 0)
      if th > thMax then thMax = th end
      table.insert(cols, { key = key, cls = a.cls, a = a, rmax = rm })
    end
  end
  if #cols == 0 or thMax <= 0 then return nil end
  for _, c in ipairs(cols) do
    c.ticks = {}
    for r = 0, c.rmax, 200 do
      local th = (r >= 1) and BAL.superElev(c.a, r, 0) or 0
      table.insert(c.ticks, { r = r, t = th / thMax, label = (r % 800 == 0 and r > 0) and tostring(r // 100) or nil })
    end
  end
  local cur = BAL.AMMO[curKey or ""]
  local ind = (cur and R0 and R0 >= 1) and (BAL.superElev(cur, R0, 0) / thMax) or 0
  return { cols = cols, ind = math.clamp(ind, 0, 1), thMax = thMax }
end

-- 测距曲线（2.7 米高的目标）：每个距离（百米）上目标有多高（密位）——量的时候把目标卡在底线和曲线之间
S.STADIA_R = { 4, 6, 8, 10, 15, 20, 30 }   -- 常用的 400 米～2 公里那段要有刻度（远了 2.7 米的车只剩一两个像素）
function S.stadiaMils(h, rHundreds, unit)
  return (h / (rHundreds * 100)) / S.rad(unit)
end

-- 车长望远镜（用户 11-27「再做一个望远镜」）：8 倍、视场约 8.75°（真的军用望远镜 8×30），6000 制密位分划（苏式 BPC 那种）
S.BINOC = { mag = 8, mags = { 2, 4, 6, 8, 10, 12 }, unit = 6000, lat = { step = 5, label = 10, ext = 40 }, vstep = 5, vext = 20, stadia = 2.7 }   -- 北约的车用 6400 制（GunSight 按 kit.east 换）；mags：滚轮换的倍率（用户 11-28「望远镜要能缩放」，举起来默认 mag）

-- 方位刻度（瞄准镜顶上）：镜头朝向（偏航，逆时针、从 −Z 起，弧度）→ 航向（顺时针从北，度，0 ~ 360）
function S.heading(yaw)
  local d = math.deg(yaw or 0) % 360
  return (360 - d) % 360
end
-- 刻度间隔：一度多少像素（pxPerDeg）→ 小刻度每几度、写数每几度（字之间至少 70 像素、小刻度至少 9 像素）
--   H：屏幕高（给了就按战雷的方位带排：字之间至少 0.1 屏高，放大的瞄准镜里每 2° 一个数、每 1° 一根刻度）
function S.tapeSteps(pxPerDeg, H)
  if H then
    -- 官方截图两种情况都对得上的规则：写数的间隔从 2 / 5 / 10 / 15 / 30 / 45 / 90 度里挑第一个「字之间 ≥ 0.06 屏高」的，小刻度是它的一半
    --   （飞机第三人称：每度 0.0148 屏高 → 每 5° 写数、2.5° 一根小刻度；坦克 3.5 倍瞄准镜：每度 0.0815 屏高 → 每 2° 写数、1° 一根小刻度）
    local major = 90
    for _, s in ipairs({ 2, 5, 10, 15, 30, 45, 90 }) do
      major = s
      if s * pxPerDeg >= H * S.WT.tape.lab then break end
    end
    return major / 2, major
  end
  local minor, major = 1, 5
  for _, s in ipairs({ 1, 2, 5, 10, 15, 30 }) do
    if s * pxPerDeg >= 9 then minor = s break end
    minor = s
  end
  for _, s in ipairs({ 1, 2, 5, 10, 15, 30, 45, 90 }) do
    if s >= minor and s % minor == 0 and s * pxPerDeg >= 70 then major = s break end
    major = s
  end
  return minor, major
end

return S

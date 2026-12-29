--!optimize 2
-- 全面大战场——各张图白天 / 黄昏 / 清晨 / 夜里的光照（服务器、客户端共用一份数）
--   用户 11-27：光影照战雷（Eagle's Shadow 那版）做——黄昏侧光暖、阴影软硬合适、远处有空气透视、雪地反光不过曝、夜里月光冷；
--   要在 Apple M3 上丝滑（后期效果只在用得上的时候开，见 DayNight.lua）。数照调研给的规格（2026-11-27「坦克对战：特效和光影改法规格」第 5 节）：
--   · 钢城（训练场、岛图照它）、沙海、雪山各一套，训练场白天大气淡一点；每套 day / dusk / dawn / night 四份，所有字段都参与混合：
--     先按 dayK（DayClock：0 夜里 ～ 1 白天）在 night、day 之间插，再按黄昏权重（twW，日落前后那一段）往 dusk（下午）/ dawn（上午）插
--   · 为什么这么调（规格 5.0）：
--     - 太阳硬、天光冷、Ambient 低：原来白天 OutdoorAmbient 104 加 EnvironmentDiffuseScale 1，天光算了两份，背光面、车底不够暗，画面平
--       （官方文档：调高 EnvironmentDiffuseScale 时要相应调低 Ambient、OutdoorAmbient）
--     - 大气：用户 11-22「视野给我改成无限远好了」压到 0.07～0.085（原来 0.17～0.21 几公里外就灰成一片）——这是用户要过的，不能悄悄推翻：
--       规格建议的白天 0.14～0.15、黄昏 0.18～0.19、霾 1.7～2.0（浓一倍）审查时退回来了：白天 0.07～0.09、黄昏 0.1、夜里照原来 0.085。
--       霾 Haze（文档：远处、地平线上都起作用，一样挡视线）11-22 那次也减了半（白天 0.7 → 0.3、夜里 1.1 → 0.5，a03a290 的 DayNight）——
--       复核时也退回那个量级：钢城白天 0.35、训练场 0.3、各图夜里 0.5；黄昏 / 清晨 0.6～0.8（原来没有单独一份，按昼夜混合约 0.4～0.75；
--       Haze > 0 太阳周围那圈金光 Glare 才有效）；沙海、雪山白天 0.8（用户 11-25 / 11-26 调过的是 0.9 / 1.0，没超）。
--       远处一层层淡下去（空气透视）就靠这点大气 + 地面上的远处景深（FarBlur，阿哈加尔 0.026、其他图 0.06，DayNight.lua）；
--       Offset 留住远处的轮廓（雪山 0.24：远山的山脊线不糊进天里）。颜色、Decay、Glare 照规格（各图一套）。
--       tools/mock/lightreal.lua 查着：每张图白天 Density ≤ 0.1；钢城、训练场白天霾 ≤ 0.4，各图夜里 ≤ 0.5，一天里任何时候 ≤ 0.8
--     - Glare 要 Haze > 0 才有效，Decay 要 Haze、Glare 都 > 0（夜里 Glare 0：Decay 不起作用，照样写一份免得插值跳）
--     - 泛光门槛白天不低于 1.2：只让亮度推过 2 的火球、闪光起光晕（太阳照着的墙、雪地不泛白）
--     - 阴影白天 0.14～0.18：战雷新阴影边缘平滑不抖，原来 0.12 太硬、会闪；黄昏 0.22～0.26、夜里 0.35～0.4（月光、灯光软）
--     - 曝光 +1 是两倍；雪地白天 −0.35（雪反照率 0.8 以上：压一档多才不过曝），夜里 +0.35～0.45
--   · 清晨（dawn）：规格只给了钢城（用黄昏那套，Top、大气颜色偏粉、Glare 0.7、Haze 2.0 晨雾、饱和 0.06）；沙海、雪山照同样的改法推的
--   · 纬度 LAT、全局风 WIND：服务器 World.lighting 按战场设，客户端 DayNight 按镜头在哪块（训练场 / 战场）再设一遍
local RGB = Color3.fromRGB

local L = {}

-- 参与混合的字段（DayNight 每次更新都按这张表插值）
L.KEYS = { "bright", "amb", "oamb", "top", "bot", "diff", "spec", "exp", "shadow", "dens", "off", "acol", "adec", "glare", "haze",
  "bloomI", "bloomS", "bloomT", "rays", "raysSpread", "ccB", "ccC", "ccS", "ccTint", "fogc", "fogs", "foge", "fogcA", "fogsA", "fogeA",
  "veil", "veilK", "bandUp", "bandK", "glow", "glowK", "cloud", "cloudCover", "cloudDens" }
-- 字段 → 设到哪（文档、测试用）
L.PROP = { bright = "Lighting.Brightness", amb = "Lighting.Ambient", oamb = "Lighting.OutdoorAmbient", top = "Lighting.ColorShift_Top",
  bot = "Lighting.ColorShift_Bottom", diff = "Lighting.EnvironmentDiffuseScale", spec = "Lighting.EnvironmentSpecularScale",
  exp = "Lighting.ExposureCompensation", shadow = "Lighting.ShadowSoftness", dens = "Atmosphere.Density", off = "Atmosphere.Offset",
  acol = "Atmosphere.Color", adec = "Atmosphere.Decay", glare = "Atmosphere.Glare", haze = "Atmosphere.Haze",
  bloomI = "NightBloom.Intensity", bloomS = "NightBloom.Size", bloomT = "NightBloom.Threshold", rays = "SunShafts.Intensity",
  raysSpread = "SunShafts.Spread", ccB = "NightGrade.Brightness", ccC = "NightGrade.Contrast", ccS = "NightGrade.Saturation",
  ccTint = "NightGrade.TintColor", fogc = "Lighting.FogColor", fogs = "Lighting.FogStart", foge = "Lighting.FogEnd" }

local function with(base, over)
  local t = {}
  for k, v in pairs(base) do t[k] = v end
  for k, v in pairs(over) do t[k] = v end
  return t
end

---------------------------------------------------------------- 钢城（规格 5.1；训练场、岛图也照它）
local CITY = {}
CITY.day = { bright = 3.0, amb = RGB(22, 24, 28), oamb = RGB(86, 92, 104), top = RGB(255, 243, 224), bot = RGB(44, 42, 38),
  diff = 0.75, spec = 0.8, exp = 0, shadow = 0.18, dens = 0.08, off = 0.14, acol = RGB(198, 210, 226), adec = RGB(104, 120, 148),
  glare = 0.25, haze = 0.35, bloomI = 0.5, bloomS = 24, bloomT = 1.25, rays = 0.04, raysSpread = 0.45,
  ccB = 0, ccC = 0.1, ccS = 0.05, ccTint = RGB(255, 251, 246) }
-- 黄昏：低太阳的暖侧光（Top 橙）、天光偏紫红、影子软一点，空气比白天浓一点（0.1）、太阳周围一大片金色（Glare 0.95、Haze 0.6），光束最明显
CITY.dusk = { bright = 2.2, amb = RGB(24, 20, 22), oamb = RGB(96, 80, 78), top = RGB(255, 158, 90), bot = RGB(50, 40, 48),
  diff = 0.55, spec = 0.7, exp = 0.12, shadow = 0.26, dens = 0.1, off = 0.1, acol = RGB(240, 166, 112), adec = RGB(128, 74, 82),
  glare = 0.95, haze = 0.6, bloomI = 0.75, bloomS = 30, bloomT = 1.05, rays = 0.14, raysSpread = 0.8,
  ccB = 0.01, ccC = 0.12, ccS = 0.12, ccTint = RGB(255, 238, 222) }
-- 夜里：冷蓝的月光（Top 138,156,206）、环境光压得很低，泛光门槛低（灯、火、曳光起光晕），调色去饱和、偏冷
CITY.night = { bright = 2.0, amb = RGB(8, 10, 14), oamb = RGB(34, 40, 56), top = RGB(138, 156, 206), bot = RGB(6, 8, 14),
  diff = 0.25, spec = 0.55, exp = 0.45, shadow = 0.4, dens = 0.085, off = 0.1, acol = RGB(42, 52, 74), adec = RGB(12, 14, 24),
  glare = 0, haze = 0.5, bloomI = 1.15, bloomS = 34, bloomT = 0.95, rays = 0, raysSpread = 0.45,
  ccB = 0, ccC = 0.12, ccS = -0.16, ccTint = RGB(214, 226, 255) }
-- 清晨：黄昏那套，太阳偏粉、天偏淡粉，一点晨雾（Haze 0.7，比黄昏多一点），颜色没黄昏那么浓
CITY.dawn = with(CITY.dusk, { top = RGB(255, 190, 150), acol = RGB(220, 180, 166), adec = RGB(120, 90, 100), glare = 0.7, haze = 0.7, ccS = 0.06 })

---------------------------------------------------------------- 训练场：白天大气淡一点、地面反光偏暖土色；黄昏、夜里同钢城
local RANGE = {
  day = with(CITY.day, { dens = 0.07, haze = 0.3, bot = RGB(52, 46, 38) }),
  dusk = CITY.dusk, dawn = CITY.dawn, night = CITY.night,
}


---------------------------------------------------------------- 雪山（规格 5.3）：雪把天光反上来（Bottom 冷蓝、影子里不发黑）；白天压一档曝光；夜里月光照雪、冷蓝
local SNOW = {}
SNOW.day = { bright = 3.1, amb = RGB(28, 32, 40), oamb = RGB(96, 110, 134), top = RGB(255, 250, 242), bot = RGB(92, 106, 130),
  diff = 0.9, spec = 0.95, exp = -0.35, shadow = 0.14, dens = 0.09, off = 0.24, acol = RGB(210, 224, 242), adec = RGB(112, 136, 172),
  glare = 0.4, haze = 0.8, bloomI = 0.55, bloomS = 24, bloomT = 1.2, rays = 0.07, raysSpread = 0.5,
  ccB = 0, ccC = 0.14, ccS = 0, ccTint = RGB(244, 249, 255) }
-- 高山晚霞：雪坡染成橙粉、背阴的一面冷紫
SNOW.dusk = { bright = 2.3, amb = RGB(26, 26, 36), oamb = RGB(118, 106, 136), top = RGB(255, 172, 124), bot = RGB(84, 86, 124),
  diff = 0.7, spec = 0.85, exp = -0.1, shadow = 0.22, dens = 0.1, off = 0.18, acol = RGB(242, 178, 152), adec = RGB(112, 100, 152),
  glare = 0.85, haze = 0.8, bloomI = 0.7, bloomS = 30, bloomT = 1.05, rays = 0.16, raysSpread = 0.8,
  ccB = 0.01, ccC = 0.14, ccS = 0.1, ccTint = RGB(255, 240, 236) }
SNOW.night = { bright = 2.0, amb = RGB(16, 20, 30), oamb = RGB(52, 62, 90), top = RGB(176, 196, 240), bot = RGB(20, 24, 38),
  diff = 0.3, spec = 0.6, exp = 0.45, shadow = 0.35, dens = 0.085, off = 0.16, acol = RGB(54, 66, 96), adec = RGB(14, 18, 30),
  glare = 0, haze = 0.5, bloomI = 1.0, bloomS = 32, bloomT = 0.95, rays = 0, raysSpread = 0.5,
  ccB = 0, ccC = 0.12, ccS = -0.1, ccTint = RGB(210, 224, 255) }
-- 清晨（照钢城的改法推）：日出前后的粉色高山（alpenglow）
SNOW.dawn = with(SNOW.dusk, { top = RGB(255, 198, 172), acol = RGB(228, 192, 192), adec = RGB(112, 106, 156), glare = 0.7, haze = 0.8, ccS = 0.06 })

---------------------------------------------------------------- 阿哈加尔
-- 暖色留给日照和沙地反光。背光面吃灰蓝色天光，白色物体不再被日光和全屏滤色反复染黄。
-- 沙子用哑光，降低高光溢出；远山靠距离雾分层，保留地平线和近处纹理。
local HOGGAR = {}
-- 12-28 第一百零九包（用户实拍「景观效果和宣传片差距很大」）：两张真机截图逐点量过，把 Roblox 这边的曝光规律对出来了——
--   画面亮度 = 材质色 × 响应（红 0.55、绿 0.65、蓝 1.05）× 光，**没有胶片那种压高光的曲线，过了 1 就直接切平**；原来几版都按有曲线算，
--   迎光的沙全顶到 (255, 229, 140)：一整片发亮的黄。照微电影成片里沙地的颜色（中间 (166,131,99)、最亮 (209,167,120)、背光 (109,87,70)）反过来配：
--   · 直射光降到一半多、天光提上来（直射 : 天光约 2.6 : 1，原来 9 : 1）：迎光坡 (212,169,122)、平地 (178,144,106)、背光坡 (140,116,89)、影子 (76,73,65)，哪儿都不切平，车的背光面也看得清
--   · 太阳三十度高（Config.DayNight.lockDay 8.0）：再低，体素地形一圈圈的棱就全照出来了
--   · 天换成 Roblox 官方的干净渐变天（L.SKY），配大气的尘霾（见 LEGACY_FOG 那一段）：地平线上是沙尘的土白，往上慢慢化成灰蓝，远处的沙丘一层层淡进去
HOGGAR.day = { bright = 3.0, amb = RGB(46, 45, 47), oamb = RGB(143, 144, 147), top = RGB(255, 228, 190), bot = RGB(112, 92, 72),
  diff = 0.28, spec = 0.32, exp = -0.08, shadow = 0.16, dens = 0.125, off = 0.1, acol = RGB(214, 201, 181), adec = RGB(150, 144, 136),
  glare = 0.36, haze = 1.75, bloomI = 0.24, bloomS = 24, bloomT = 1.5, rays = 0.05, raysSpread = 0.62,
  ccB = 0, ccC = 0.11, ccS = -0.04, ccTint = RGB(255, 251, 246),
  veil = RGB(132, 146, 160), veilK = 0.36, bandUp = 38, bandK = 0.93, glow = RGB(255, 240, 212), glowK = 1,
  cloud = RGB(232, 222, 208), cloudCover = 0.5, cloudDens = 0.22 }
-- 12-28 第一百一十包：Studio 里能现场烘焙时（workspace 属性 BakeArt），整张图是平滑的沙丘网格——没有体素那一圈圈的棱了，太阳敢压到微电影那样十七度高
--   （DayClock：7.3 点），沙脊一面亮一面暗、影子拖三倍车长。沙的底色在 DuneBake.lua / BakeArt.lua，配出来：迎光坡 (219,166,120)、平地 (171,132,99)、背光坡 (143,114,88)、影子 (98,86,73)。
--   真机亮度又对了一遍：Roblox 的沙子贴图自己有一成三不跟着调色走（贴图带透明度），所以体素沙调不出中性的颜色；沙丘网格换成自己的贴图就没有这一层
HOGGAR.low = with(HOGGAR.day, { bright = 3.0, oamb = RGB(166, 165, 166), top = RGB(255, 226, 190), haze = 1.25, glare = 0.22, dens = 0.115,
  acol = RGB(206, 198, 184), adec = RGB(150, 150, 150), rays = 0.07, cloudCover = 0, cloudDens = 0 })
HOGGAR.dusk = { bright = 2.45, amb = RGB(30, 28, 37), oamb = RGB(107, 94, 111), top = RGB(255, 158, 97), bot = RGB(106, 69, 52),
  diff = 0.46, spec = 0.34, exp = 0.04, shadow = 0.24, dens = 0.1, off = 0.08, acol = RGB(244, 150, 88), adec = RGB(156, 72, 50),
  glare = 0.8, haze = 0.8, bloomI = 0.32, bloomS = 22, bloomT = 1.35, rays = 0.105, raysSpread = 0.75,
  ccB = 0, ccC = 0.12, ccS = -0.02, ccTint = RGB(255, 244, 234),
  veil = RGB(168, 132, 122), veilK = 0.3, bandUp = 34, bandK = 0.9, glow = RGB(255, 206, 150), glowK = 1.15,
  cloud = RGB(250, 190, 150), cloudCover = 0.44, cloudDens = 0.34 }
HOGGAR.night = { bright = 1.9, amb = RGB(13, 15, 22), oamb = RGB(43, 48, 63), top = RGB(176, 188, 216), bot = RGB(16, 15, 19),
  diff = 0.25, spec = 0.42, exp = 0.35, shadow = 0.38, dens = 0.08, off = 0.1, acol = RGB(60, 56, 58), adec = RGB(20, 17, 16),
  glare = 0, haze = 0.45, bloomI = 0.46, bloomS = 24, bloomT = 1.16, rays = 0, raysSpread = 0.5,
  ccB = 0, ccC = 0.09, ccS = -0.12, ccTint = RGB(237, 242, 255),
  veil = RGB(20, 24, 34), veilK = 0.08, bandUp = 16, bandK = 0.8, glow = RGB(150, 166, 204), glowK = 0,
  cloud = RGB(66, 72, 88), cloudCover = 0.38, cloudDens = 0.43 }
HOGGAR.dawn = with(HOGGAR.dusk, { top = RGB(255, 199, 161), oamb = RGB(98, 101, 120), acol = RGB(230, 184, 150),
  adec = RGB(138, 96, 86), glare = 0.7, rays = 0.08, ccS = -0.03, ccTint = RGB(255, 247, 244), veil = RGB(158, 150, 158), glow = RGB(255, 222, 184), glowK = 0.95 })

-- 阿哈加尔的距离雾（12-01 夜，用户截图「远处一片蓝」「在1600米 能够看到全部的景象」）：这张图 65 公里见方，飞机在几公里高往外看几十公里。
--   Roblox 的大气（Atmosphere）没有「多远起雾、多远雾满」这种控制，而且是把远处的东西往「它背后那块天」上融——地平线以下背后是天空盒的
--   下半截（默认天空盒那里是深蓝色）：密度 0.1 时十来公里外的地形全融成一片深蓝，看着像海、像地图到了头。
--   这张图改用 Lighting 自己的距离雾（FogStart / FogEnd / FogColor，要把 Atmosphere 拿掉才生效——DayNight.lua 按 L.LEGACY_FOG 做）：
--   一公里多起雾、八十多公里雾满，雾的颜色自己定（白天是发白的淡蓝灰，和地平线上的天差不多）；远处地形（Client/HoggarFar.lua）
--   正好铺到雾满的地方、最外沿抬到镜头的高度：地一直淡到地平线，不露天空盒下半截
--   12-02 用户「我想看到颜色统一」（截图：交战区外面四五公里就发白）：白天起雾挪到 8000 格（约 2.9 公里，交战区边上）——
--   原来 1200 格起，五公里外已经掺了一成半淡蓝灰的雾；雾满还是 88000 格（地平线照样融进去），二三十公里外和原来差不多
--   12-27 晚用户「远近景画面立体感」（实机截图：脚下的沙和两公里外的沙一样黄、一样亮，一整片是平的）：在地面上时空气厚一些——
--     两百来米起一点一点变淡，一公里 6%、三公里两成多、五公里三分之一，十三公里化进地平线；颜色偏冷的灰白，近处暖、远处冷，沙脊一层层分得开。
--     （fogc / fogs / foge；地平线上再叠一层往上淡掉的薄霾：Client/HazeBand.lua）
--     飞起来以后照旧看得远、颜色统一：镜头越高越接近原来那套（fogcA / fogsA / fogeA，DayNight 按高度掺）
--     12-28：霾换成风沙天的土白（原来偏冷的灰白接着天蓝），和沙、和压低的太阳是一个色调；雾满的地方挪近一点（三万四千格）
HOGGAR.day.fogc, HOGGAR.day.fogs, HOGGAR.day.foge = RGB(209, 200, 186), 500, 34000
HOGGAR.dusk.fogc, HOGGAR.dusk.fogs, HOGGAR.dusk.foge = RGB(226, 168, 130), 500, 32000
HOGGAR.dawn.fogc, HOGGAR.dawn.fogs, HOGGAR.dawn.foge = RGB(220, 190, 172), 400, 28000
HOGGAR.night.fogc, HOGGAR.night.fogs, HOGGAR.night.foge = RGB(16, 18, 26), 900, 60000
HOGGAR.day.fogcA, HOGGAR.day.fogsA, HOGGAR.day.fogeA = RGB(202, 206, 208), 8000, 88000
HOGGAR.dusk.fogcA, HOGGAR.dusk.fogsA, HOGGAR.dusk.fogeA = RGB(232, 170, 128), 1200, 88000
HOGGAR.dawn.fogcA, HOGGAR.dawn.fogsA, HOGGAR.dawn.fogeA = RGB(226, 190, 170), 1200, 88000
HOGGAR.night.fogcA, HOGGAR.night.fogsA, HOGGAR.night.fogeA = RGB(16, 18, 26), 1200, 88000
for _, k in ipairs({ "fogc", "fogs", "foge", "fogcA", "fogsA", "fogeA" }) do HOGGAR.low[k] = HOGGAR.day[k] end

---------------------------------------------------------------- 赤桥雪谷（12-19：codex 的阿尔卑斯河谷，秋天）
-- 谷里是秋天的林子、草场，四周是雪山：太阳暖一点（codex 在 Blender 里就是一盏偏暖的日光，东南方三十多度高），背光面吃偏冷的天光；
--   雪只在山上——曝光不像雪山那样压一档多，只压一点（雪峰不过曝、谷里不发灰）。大气淡（0.075）：四公里宽的谷看得到对面，
--   十公里外的雪山靠大气一层层淡下去（山比地平线高，融进去的是天的颜色，不像阿哈加尔的平地融成一片蓝——用大气，不用距离雾）
--   12-19 晚（用户「codex 直接做了一个 roblox 版本的，你直接沿用那个吧」）：白天这一套换成 codex 在他的 Roblox 工程里调的
--   （VermilionPass_Ready.rbxl 的 Lighting / Atmosphere「Autumn haze」/ ColorCorrection「Late light」）：亮度 2.72、环境光 76,88,97、
--   天光 119,136,157、漫反射 0.54、高光 0.74、曝光 +0.02、阴影 0.22、大气颜色 195,222,247、衰减 231,186,150、偏移 0.138、眩光 0.136、
--   对比 0.093、饱和 0.13、色调 255,247,237。只有两项没照抄：他的大气密度 0.221、霾 1.02——两三公里外就灰成一片，
--   用户 11-22 要过「视野无限远」（各图白天密度 ≤ 0.1、霾 ≤ 0.8，tools/mock/lightreal.lua 查着），这里取到上限 0.1 / 0.8
local VERMILION = {}
VERMILION.day = { bright = 2.72, amb = RGB(76, 88, 97), oamb = RGB(119, 136, 157), top = RGB(255, 243, 224), bot = RGB(72, 68, 56),
  diff = 0.54, spec = 0.74, exp = 0.02, shadow = 0.22, dens = 0.1, off = 0.138, acol = RGB(195, 222, 247), adec = RGB(231, 186, 150),
  glare = 0.136, haze = 0.8, bloomI = 0.4, bloomS = 22, bloomT = 1.3, rays = 0.05, raysSpread = 0.5,
  ccB = 0, ccC = 0.093, ccS = 0.13, ccTint = RGB(255, 247, 237) }
-- 黄昏：雪峰染成橙粉（alpenglow），谷里先暗下来
VERMILION.dusk = with(SNOW.dusk, { bot = RGB(76, 66, 70), exp = 0.02, off = 0.16, ccS = 0.12 })
VERMILION.night = with(SNOW.night, { bot = RGB(16, 18, 26), exp = 0.42 })
VERMILION.dawn = with(VERMILION.dusk, { top = RGB(255, 198, 172), acol = RGB(228, 192, 192), adec = RGB(112, 106, 156), glare = 0.7, ccS = 0.07 })

---------------------------------------------------------------- 雾冠河谷（12-21：codex 的雨林河谷，清晨）
-- 白天这一套照 codex 的工程（Mistfall_Rainforest.rbxlx 的 Lighting / Atmosphere「Morning mist」/ ColorCorrection「Grade」）：
--   亮度 3.04、环境光 66,81,76、天光 121,147,156、色偏 39,23,7 / 5,12,7、漫反射 0.89、高光 1、曝光 +0.046、阴影 0.285、
--   大气颜色 200,223,218、衰减 170,180,146、偏移 0.123、眩光 0.225、泛光 0.165 / 26 / 1.58、光束 0.086 / 0.841、
--   对比 0.103、饱和 0.083、色调 255,250,234。同赤桥雪谷，两项没照抄：他的大气密度 0.259、霾 1.38（几百米外就白成一片）——
--   用户 11-22 要过「视野无限远」，取到上限 0.1 / 0.8；林子里的雾气靠他摆的那一百多团雾（Cloud forest 那一组零件）
local MISTFALL = {}
MISTFALL.day = { bright = 3.04, amb = RGB(66, 81, 76), oamb = RGB(121, 147, 156), top = RGB(39, 23, 7), bot = RGB(5, 12, 7),
  diff = 0.89, spec = 1, exp = 0.046, shadow = 0.285, dens = 0.1, off = 0.123, acol = RGB(200, 223, 218), adec = RGB(170, 180, 146),
  glare = 0.225, haze = 0.8, bloomI = 0.165, bloomS = 26, bloomT = 1.58, rays = 0.086, raysSpread = 0.841,
  ccB = 0.006, ccC = 0.103, ccS = 0.083, ccTint = RGB(255, 250, 234) }
MISTFALL.dusk = with(SNOW.dusk, { bot = RGB(40, 46, 40), exp = 0.05, off = 0.14, ccS = 0.1 })
MISTFALL.night = with(SNOW.night, { bot = RGB(10, 16, 14), exp = 0.42 })
MISTFALL.dawn = with(MISTFALL.dusk, { top = RGB(255, 204, 170), acol = RGB(226, 200, 190), adec = RGB(120, 120, 140), glare = 0.6, ccS = 0.07 })

---------------------------------------------------------------- 大厅的三处布景：机库厂房、停机坪、主菜单（12-27）
-- 只在本机画、和这一局的钟点没关系：原来照战场那一套和战场的钟点——白天太阳从头顶直下、厂房里一片黑，战场到了夜里机库也跟着黑，
--   主菜单那处夜里的废墟大白天也晒着太阳。现在各自钉一个钟点（L.CLOCK），一套光照（白天 / 夜里四份一样，怎么混都是它）：
--   · 厂房：上午八点前的太阳从 +X 那排高窗斜着照进来（二十来度高、偏一点 −Z）：车的右前方受光，地上一格格窗影，环境光托住墙不发黑
--   · 停机坪：同一个方向、高一点的太阳，影子长、远处的山在薄雾里一层层淡下去
--   · 主菜单：夜里，月光很弱，靠火堆的光；雾从二十格起、把废墟背后吞掉
--   三处都用距离雾（同阿哈加尔）：大气会把远处的东西往天空盒深蓝的下半截上融
local function still(v) return { day = v, dusk = v, dawn = v, night = v } end
local CLEAR = { cloud = RGB(244, 242, 238), cloudCover = 0.38, cloudDens = 0.43 }   -- 机库、停机坪也是晴天：云少
local HANGAR = still({ bright = 2.55, amb = RGB(82, 84, 90), oamb = RGB(120, 128, 140), top = RGB(255, 234, 204), bot = RGB(70, 65, 58),
  diff = 0.5, spec = 0.6, exp = 0.05, shadow = 0.2, dens = 0.1, off = 0.1, acol = RGB(206, 204, 196), adec = RGB(150, 140, 124),
  glare = 0, haze = 0.5, bloomI = 0.26, bloomS = 24, bloomT = 1.4, rays = 0.05, raysSpread = 0.6,
  ccB = 0, ccC = 0.11, ccS = -0.02, ccTint = RGB(255, 251, 244), fogc = RGB(206, 203, 194), fogs = 130, foge = 2600 })
local APRON = still({ bright = 2.9, amb = RGB(50, 54, 62), oamb = RGB(108, 118, 134), top = RGB(255, 238, 210), bot = RGB(86, 80, 68),
  diff = 0.55, spec = 0.6, exp = -0.04, shadow = 0.18, dens = 0.1, off = 0.1, acol = RGB(206, 208, 204), adec = RGB(150, 144, 130),
  glare = 0, haze = 0.5, bloomI = 0.22, bloomS = 20, bloomT = 1.5, rays = 0.04, raysSpread = 0.5,
  ccB = 0, ccC = 0.1, ccS = 0.02, ccTint = RGB(255, 252, 246), fogc = RGB(208, 211, 210), fogs = 260, foge = 3200 })
local MENU = still({ bright = 1.1, amb = RGB(20, 20, 25), oamb = RGB(34, 38, 50), top = RGB(150, 168, 212), bot = RGB(20, 14, 10),
  diff = 0.2, spec = 0.45, exp = 0.2, shadow = 0.35, dens = 0.08, off = 0.1, acol = RGB(44, 36, 34), adec = RGB(20, 16, 14),
  glare = 0, haze = 0.4, bloomI = 0.7, bloomS = 30, bloomT = 1.05, rays = 0, raysSpread = 0.5,
  ccB = 0, ccC = 0.14, ccS = -0.04, ccTint = RGB(255, 246, 236), fogc = RGB(34, 26, 24), fogs = 16, foge = 150 })

for _, P in ipairs({ HANGAR, APRON }) do for k, v in pairs(CLEAR) do P.day[k] = v end end   -- 四份是同一张表
-- 影片级机库（12-28 第一百一十四包，HangarArt.lua）：哪儿亮哪儿暗全算好写在材质染色里了，环境光各处一样亮、室内室外同一个数；太阳照旧带影子
L.HANGAR_ART = still({ bright = 2.4, amb = RGB(234, 235, 240), oamb = RGB(234, 235, 240), top = RGB(255, 226, 186), bot = RGB(0, 0, 0),
  diff = 0, spec = 0.55, exp = 0.05, shadow = 0.12, dens = 0.1, off = 0.1, acol = RGB(206, 204, 196), adec = RGB(150, 140, 124),
  glare = 0, haze = 0.5, bloomI = 0.3, bloomS = 24, bloomT = 1.3, rays = 0.06, raysSpread = 0.6,
  ccB = 0, ccC = 0.12, ccS = -0.02, ccTint = RGB(255, 251, 244), fogc = RGB(206, 203, 194), fogs = 150, foge = 2600 })
for k, v in pairs(CLEAR) do L.HANGAR_ART.day[k] = v end
L.LOOK = { range = RANGE, snow = SNOW, hoggar = HOGGAR, vermilion = VERMILION, mistfall = MISTFALL, hangar = HANGAR, apron = APRON, menu = MENU }
-- 12-28 第一百零九包：阿哈加尔换回大气。原来不用它，是因为默认天空盒的下半截是深蓝的、远处的地全融成一片蓝；换成 L.SKY 以后下半截是中性灰，
--   大气的霾在地平线上接得住。大气会跟着太阳方向变色、天和远处的地用的是同一层尘——距离雾做不到，罩天的光带（HazeBand）真机上也没画出来
L.LEGACY_FOG = { hangar = true, apron = true, menu = true }   -- 这些不用 Atmosphere、用 Lighting 的距离雾
L.CLOCK = { hangar = 7.72, apron = 8.05, menu = 21.4 }   -- 钉住的钟点（只是这三处画面用的，战场的钟点照走）
L.SUN_X = { hangar = 1, apron = 1 }   -- 太阳该在哪一边（+X）：Roblox 要是把太阳放到了另一边，DayNight 换成 24 − 钟点
-- 别的图：距离雾照原来（颜色同大气、九百格起、十万格满；有 Atmosphere 在，它基本不起作用）
for _, P in ipairs({ CITY, RANGE, SNOW, HOGGAR, VERMILION, MISTFALL, HANGAR, L.HANGAR_ART, APRON, MENU }) do
  for _, k in ipairs({ "day", "dusk", "dawn", "night", "low" }) do
    local v = P[k]
    if v then   -- low 只有阿哈加尔有
      if v.fogc == nil then v.fogc = v.acol end
      if v.fogs == nil then v.fogs = 900 end
      if v.foge == nil then v.foge = 100000 end
      if v.fogcA == nil then v.fogcA, v.fogsA, v.fogeA = v.fogc, v.fogs, v.foge end   -- 没写飞起来那一套的：和地面上一样
      -- 天上的尘、太阳的光（HazeBand.lua，只有用距离雾的图画）、云：没写的照原来
      if v.veil == nil then v.veil, v.veilK = v.fogc, 0 end
      if v.bandUp == nil then v.bandUp, v.bandK = 11, 0.86 end
      if v.glow == nil then v.glow, v.glowK = v.top, 0 end
      if v.cloud == nil then v.cloud = (k == "night") and RGB(66, 72, 88) or ((k == "day") and RGB(244, 242, 238) or RGB(247, 209, 186)) end
      if v.cloudCover == nil then v.cloudCover, v.cloudDens = 0.64, 0.56 end
    end
  end
end

-- 纬度（规格 5.0，可选）：太阳更低、影子更长，更像战雷的侧光；原来全图 23 度（中午太阳几乎在头顶，影子短、画面平）。
--   客户端 DayNight 先在 6 点、18 点各看一眼太阳高度：Roblox 换纬度要是连日出日落也挪了（昼夜按 6 点日出、18 点日落算），退回 LAT0
L.LAT = { snow = 58, range = 40, hoggar = -3, vermilion = 39, mistfall = 14.6, hangar = 0.5, apron = 0.5, menu = 23 }   -- 阿哈加尔：不是真纬度（23°）——沙脊斜着走，−3° 让上午的太阳从东偏北斜着照过去，明暗差最大（量过：同样高度，正东照 1.8 倍，斜着照 2.2 倍）；赤桥雪谷照 codex 的工程（39°）
L.LAT0 = 23
-- 天空盒：Roblox 官方那套干净的渐变天（新建地点默认就是它，公开素材，不用上传）——天顶深蓝、往下化成灰白，地平线以下是中性灰。
--   老的默认天（sky512）是假日蓝加一朵朵小白云，地平线以下深蓝。没写的图照旧
local PALE = { Bk = "rbxassetid://6444884337", Ft = "rbxassetid://6444884337", Lf = "rbxassetid://6444884337", Rt = "rbxassetid://6444884337",
  Up = "rbxassetid://6412503613", Dn = "rbxassetid://6444884785" }
local OLDSKY = {}
for _, k in ipairs({ "Bk", "Ft", "Lf", "Rt", "Up", "Dn" }) do OLDSKY[k] = "rbxasset://textures/sky/sky512_" .. string.lower(k) .. ".tex" end
L.SKY = { hoggar = PALE, range = PALE, hangar = PALE, apron = PALE, menu = PALE }
local PROP = { Bk = "Back", Ft = "Front", Lf = "Left", Rt = "Right", Up = "Up", Dn = "Down" }
local skyOn, skyIs = nil, nil   -- 现在哪个 Sky 上挂的是哪一套
L.BAKED = nil     -- 客户端 BakeArt.lua 烤好的天空：{ 哪张图 = { Bk = Content … } }
L.skyTurn = 0     -- 天空盒转几度（图里的太阳对上真的太阳）
function L.setSky(sky, key)   -- 天空的属性一写就重算环境光：换了区才写
  local B = L.BAKED and L.BAKED[key]
  if B then
    if skyOn == sky and skyIs == B then return end
    local ok = pcall(function()
      for k, c in pairs(B) do sky["Skybox" .. PROP[k] .. "Content"] = c end
      if L.skyTurn ~= 0 then sky.SkyboxOrientation = Vector3.new(0, L.skyTurn, 0) end
    end)
    if ok then
      skyOn, skyIs = sky, B
      return
    end
    L.BAKED = nil   -- 换不上：照旧用官方的
  end
  local S = L.SKY[key] or OLDSKY
  if skyIs == nil and sky.SkyboxBk == S.Bk and sky.SkyboxUp == S.Up then return end
  if skyOn == sky and skyIs == S then return end
  if skyIs ~= nil and L.skyTurn ~= 0 then pcall(function() sky.SkyboxOrientation = Vector3.zero end) end
  for k, id in pairs(S) do sky["Skybox" .. k] = id end
  skyOn, skyIs = sky, S
end
-- 太阳压低的那一套换上（能现场烘焙时：服务器 World.lua、客户端 BakeArt.lua 各叫一次）
function L.useLow()
  if L.LOOK.hoggar.low then L.LOOK.hoggar.day = L.LOOK.hoggar.low end
end
-- 全局风（格/秒，约 2～4 米/秒）：烟、尘、草跟着一个方向飘（粒子开 WindAffectsDrag 的才吃这个）；暴风雨（Warfx.lua）在这个基础上加大
L.WIND = { snow = Vector3.new(11, 0, -5), range = Vector3.new(4, 0, 2), hoggar = Vector3.new(-9, 0, 5), vermilion = Vector3.new(6, 0, 7), mistfall = Vector3.new(4, 0, 3),
  hangar = Vector3.new(0.6, 0, -1.2), apron = Vector3.new(4, 0, 2), menu = Vector3.new(3, 0, 0) }   -- 阿哈加尔：东北信风（哈麦丹风）往西南吹

-- 镜头在大厅的哪一处布景（Zones.lua：主菜单、厂房、停机坪沿 z 各隔三万格）；不在大厅返回 nil
function L.stageOf(Map, p)
  local Z = Map and Map.Zones
  if not (p and Z and Z.of and Z.HANGAR) or Z.of(p.X, p.Z) ~= "lobby" then return nil end
  local best, bd = nil, 1e9
  for k, cf in pairs({ hangar = Z.HANGAR, apron = Z.HANGAR_AIR, menu = Z.MENU }) do
    local d = math.abs(p.Z - cf.Position.Z)
    if d < bd then best, bd = k, d end
  end
  return best
end
-- 哪一套：p（镜头位置）在训练场那块（Zones.RANGE）是训练场，大厅里是那三处布景自己的，别处是这一局的战场
function L.keyFor(Map, p)
  local Z = Map and Map.Zones
  local st = L.stageOf(Map, p)
  if st then return st end
  if p and Z and Z.inRange and Z.inRange(p.X, p.Z) then return "range" end
  local id = Map and (Map.NAME or Map.id)
  if id and L.LOOK[id] then return id end
  return "hoggar"
end

local function smooth(a, b, v)
  local t = math.clamp((v - a) / (b - a), 0, 1)
  return t * t * (3 - 2 * t)
end
-- 黄昏 / 清晨的权重（太阳高度 alt：−1 半夜 ～ 1 正午）：日落前后（alt 0.05，约 17:48）最浓 0.85，alt 0.3（16:50）和 −0.2（18:46）是 0；
--   同 Warfx 云的颜色那一段（原来 alt −0.18 那里一刀切掉，插值跳一下：去掉）
function L.twW(alt)
  return math.clamp(1 - math.abs(alt - 0.05) / 0.25, 0, 1) * 0.85
end
-- 太阳本身的颜色（ColorShift_Top 照的是太阳或月亮）、光束：太阳落下去以后（alt < 0）就没有暖色的直射光了，
--   这两项的黄昏权重跟着太阳落山收掉（alt −0.12，约 18:28 收完）；不然日落后月亮从东边升起来照成橙色
function L.twTop(alt)
  return L.twW(alt) * smooth(-0.12, 0.02, alt)
end
-- 钟点 → 混合用的几个权重（DC = DayClock）
function L.weights(clock, DC)
  local alt = DC.sunAlt(clock)
  return DC.dayK(clock), L.twW(alt), L.twTop(alt), clock < 12
end

local function mix(a, b, t)
  if type(a) == "number" then return a + (b - a) * t end
  return a:Lerp(b, t)
end
-- 混合好的一套：key 哪张图，dayK 0 夜里 ～ 1 白天，tw 黄昏权重，twTop 太阳颜色、光束用的黄昏权重，dawn 上午（用清晨那份）；out 复用的表
function L.at(key, dayK, tw, twTop, dawn, out)
  local P = L.LOOK[key] or CITY
  local T = dawn and P.dawn or P.dusk
  local N, D = P.night, P.day
  out = out or {}
  for _, k in ipairs(L.KEYS) do
    local v = mix(N[k], D[k], dayK)
    local w = (k == "top" or k == "rays") and twTop or tw
    if w > 0 then v = mix(v, T[k], w) end
    out[k] = v
  end
  return out
end

return L

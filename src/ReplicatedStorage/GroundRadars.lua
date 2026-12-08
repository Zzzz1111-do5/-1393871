--!optimize 2
-- 全面大战场（共用）——地面防空车的雷达（用户 11-28 夜「然后 部分地面载具开雷达要会暴露自身位置」「然后地面载具也要有雷达探测能力和雷达图标哈」）
--   客户端 AaFcs.lua（防空火控：雷达屏、选目标、锁定）、WtFlight.lua（飞行员的告警器：开着雷达、罩着自己的敌方防空车）、
--   服务器 GroundRadar.lua（开关、锁定转告）都按这张表
--   12-02（用户「雷达开机要有一个扫描图 圆形的雷达图 不同雷达的能力要有不一样的区别 去查战雷的资料」「防空车拦截机制还原战雷 拦截导弹这些」）：
--     照战雷 wiki「SPAA radars and sensors」和各车的雷达页补全——搜索雷达（转一圈几秒、扫描线扫过才发现、俯仰覆盖、最近能发现多近）、
--     跟踪雷达（跟踪区 = 炮塔左右各几度、最近能锁多近、目标速度门），敌我识别，能不能看见 / 锁住导弹和炸弹（战雷 2025 年起防空车雷达能硬锁弹药）。
--     战雷的数：猎豹 搜索 15 公里 / 阿尔比斯跟踪 15 公里、左右各 100°、最近 75 米、目标至少 15 米 / 秒；通古斯卡 1RL144 搜索 20 公里（最近 500 米、360°）、
--       跟踪 16 公里、左右各 90°、至少 36 公里 / 时；铠甲-S1 搜索 50 公里（360° × 60°、2 秒一圈）、跟踪 30 公里、光电 23 公里；
--       M163 的 AN/VPS-2 只有跟踪（测距）、7 公里、最近 100 米、炮塔转到哪跟到哪；M-SHORAD 的 RPS-42 四块阵面 360°、30 公里、最近 100 米。
--     战雷里没有的（07 式、625、LD-2000、密集阵、爱国者）按公开资料估，写「估」
--   数照公开资料 / 战雷；游戏量程 = 真实公里（12-05 起同机载雷达 Radars.lua 不再按根号压缩：地图是真实比例，地空弹的射程 / 速度已经是战雷卡上的真实单位——
--     猎豹的雷达就是 15 公里、铠甲搜索 50 / 跟踪 30 公里，屏上写的公里数就是战雷的数）
--   字段：km 搜索雷达作用距离（公里；没有搜索雷达的写 nil）、tkm 跟踪雷达（能锁）的作用距离、rwr 敌方告警器上的代号、
--     notch 速度门（目标径向速度低于它、又贴着地面飞的看不见：悬停在地杂波里的直升机，格 / 秒）、name / en 雷达名字；
--     per 搜索雷达转一圈几秒（扫描线扫过才更新）；sec 扇区雷达（不转一圈，车头左右各几度来回扫：爱国者的相控阵）；
--     el 搜索的俯仰上限°（「360 × 15」：再高的看不见，跟踪雷达还跟得住）；smin 搜索最近（公里）；
--     arc 跟踪区：炮塔左右各几度（≥ 180 = 炮塔转到哪跟到哪）；tmin 跟踪最近（米）；vmin 跟踪 / 搜索的目标速度门（米 / 秒，贴地低于它被滤掉）；
--     iff 敌我识别（友机标一道横线、不能选不能锁）；mun 看得见、锁得住导弹 / 炸弹（拦截，战雷的「弹药」那一类）；
--     eo 光电 / 红外跟踪（公里：雷达关着也能锁，不发射、敌方告警器不响）
--     boot 开机预热几秒（12-02 用户「没有雷达开机关机这个机制」：按 0 开机先自检、发射机预热，这几秒里不发射、看不到目标；游戏里的数，越大越老越慢）；
--     short 雷达屏上面一行写的短型号
local GR = {}
GR.M = 2.8    -- 1 米多少格；游戏量程 = 真实公里 × 1000 × M（格）
GR.MUN_K = 0.45   -- 导弹、炸弹截面小：发现 / 锁定距离乘几
GR.LOW = 100      -- 贴地多少米以下算在地杂波里（速度门、多路径：战雷 wiki「about 100 m above ground」）

GR.DEF = {
  gepard1a1 = { boot = 3, short = "MPDR 12 / ALBIS", km = 15, tkm = 15, per = 1, el = 15, smin = 0.3, arc = 100, tmin = 75, vmin = 15, iff = true, mun = true, rwr = "GEP", notch = 22,
    name = "MPDR 12 搜索 / 阿尔比斯跟踪雷达", en = "MPDR 12 search / Albis tracking" },
  gepard1a2 = { boot = 3, short = "MPDR 12 / ALBIS", km = 15, tkm = 15, per = 1, el = 15, smin = 0.3, arc = 100, tmin = 75, vmin = 15, iff = true, mun = true, rwr = "GEP", notch = 20,
    name = "MPDR 12 搜索 / 阿尔比斯跟踪雷达（1A2 升级）", en = "MPDR 12 search / Albis tracking (1A2 upgrade)" },
  pgz07 = { boot = 3, short = "PGZ-09", km = 15, tkm = 12, per = 1, el = 25, smin = 0.3, arc = 110, tmin = 80, vmin = 15, iff = true, mun = true, rwr = "P07", notch = 22,
    name = "PGZ-09 搜索 / 跟踪雷达（估）", en = "PGZ-09 search / tracking radar (est.)" },   -- 12-02：型号键照旧 pgz07，车换成了 PGZ-09 的原模型、名字跟着改
  pgl625 = { boot = 3, short = "TYPE 625", km = 12, tkm = 10, per = 1, el = 25, smin = 0.3, arc = 110, tmin = 80, vmin = 15, iff = true, mun = true, rwr = "625", notch = 22,
    name = "625 式搜索 / 跟踪雷达（估）", en = "Type 625 search / tracking radar (est.)" },
  pantsir = { boot = 4, short = "1RS1 / 1RS2", km = 50, tkm = 30, per = 2, el = 60, smin = 0.5, arc = 90, tmin = 200, vmin = 10, iff = true, mun = true, eo = 23, rwr = "S1", notch = 18,
    name = "1RS1 搜索 / 1RS2 跟踪雷达", en = "1RS1 search / 1RS2 tracking radar" },
  ld2000 = { boot = 3, short = "LD-2000", km = 12, tkm = 9, per = 1, el = 30, smin = 0.3, arc = 110, tmin = 80, vmin = 15, iff = true, mun = true, eo = 8, rwr = "LD", notch = 22,
    name = "LD-2000 搜索 / 跟踪雷达（估）", en = "LD-2000 search / tracking radar (est.)" },
  mshorad = { boot = 2, short = "RPS-42", km = 30, tkm = 30, per = 1, el = 60, smin = 0.1, arc = 180, tmin = 100, vmin = 12, iff = true, mun = true, eo = 10, rwr = "MSH", notch = 18,
    name = "RPS-42 半球雷达（四块阵面）", en = "RPS-42 hemispheric radar (4 panels)" },
  cram = { boot = 2, short = "PHALANX Ku", km = 5.5, tkm = 5, per = 0.5, el = 85, smin = 0.1, arc = 180, tmin = 50, vmin = 20, iff = true, mun = true, rwr = "CRM", notch = 25,
    name = "密集阵 Ku 波段搜索 / 跟踪雷达（估）", en = "Phalanx Ku-band search / track radar (est.)" },
  patriot = { boot = 6, short = "AN/MPQ-65", km = 100, tkm = 70, sec = 60, per = 1.5, el = 70, smin = 1, arc = 60, tmin = 500, vmin = 10, iff = true, mun = true, rwr = "PAT", notch = 15,
    name = "AN/MPQ-65 相控阵雷达（扇区，估）", en = "AN/MPQ-65 phased-array radar (sector, est.)" },
  m163 = { boot = 2, short = "AN/VPS-2", km = nil, tkm = 7, arc = 180, tmin = 100, vmin = 30, iff = false, mun = false, rwr = "VUL", notch = 30,
    name = "AN/VPS-2 测距雷达（只测距、没有搜索）", en = "AN/VPS-2 ranging radar (range only)" },
  -- 12-02 F 第三十五包（用户发的十个防空车模型）：新加的五型。M42「清道夫」没有雷达（纯光学：不登记，火控照「没有雷达表」那一路）。
  --   这几型我手头没有战雷的数，都按公开资料估、写「估」——
  --   PGZ-95：CLC-1 搜索雷达 11 公里，跟踪靠光电（电视 / 红外 + 激光测距，约 6 公里：雷达关着也能锁）；
  --   红旗-17（道尔-M1 的路子）：搜索约 32 公里、相控阵跟踪约 22 公里，俯仰到 64°，最近 500 米，本来就是打精确制导弹药的；
  --   FK-2000：搜索 40 / 跟踪 30 公里（外贸宣传的数），带光电；ADATS：X 波段搜索 25 公里，跟踪是前视红外 / 电视（激光驾束，约 10 公里）；
  --   NASAMS：连里的 AN/MPQ-64「哨兵」（30 转 / 分，75 公里）经数据链传过来，导弹自己带主动雷达导引头——发射车朝哪都能打（arc 180）
  pgz95 = { boot = 3, short = "CLC-1", km = 11, tkm = 6, per = 1, el = 30, smin = 0.3, arc = 110, tmin = 80, vmin = 15, iff = true, mun = false, eo = 6, rwr = "P95", notch = 24,
    name = "CLC-1 搜索雷达 / 光电跟踪（估）", en = "CLC-1 search radar / EO tracker (est.)" },
  hq17 = { boot = 4, short = "HQ-17", km = 32, tkm = 22, per = 1, el = 64, smin = 0.5, arc = 60, tmin = 500, vmin = 10, iff = true, mun = true, rwr = "H17", notch = 16,
    name = "红旗-17 搜索 / 相控阵跟踪雷达（估）", en = "HQ-17 search / phased-array tracking radar (est.)" },
  fk2000 = { boot = 4, short = "FK-2000", km = 40, tkm = 30, per = 2, el = 60, smin = 0.5, arc = 90, tmin = 200, vmin = 10, iff = true, mun = true, eo = 20, rwr = "FK", notch = 16,
    name = "FK-2000 搜索 / 跟踪雷达（估）", en = "FK-2000 search / tracking radar (est.)" },
  adats = { boot = 3, short = "ADATS X", km = 25, tkm = 10, per = 1, el = 60, smin = 0.5, arc = 90, tmin = 300, vmin = 15, iff = true, mun = false, eo = 10, rwr = "ADT", notch = 20,
    name = "ADATS X 波段搜索雷达 / 光电跟踪（估）", en = "ADATS X-band search radar / EO tracker (est.)" },
  nasams = { boot = 5, short = "AN/MPQ-64F1", km = 75, tkm = 40, per = 2, el = 55, smin = 1, arc = 180, tmin = 500, vmin = 10, iff = true, mun = true, rwr = "NSM", notch = 15,
    name = "AN/MPQ-64F1「哨兵」雷达（连里的雷达车，数据链传过来；估）", en = "AN/MPQ-64F1 Sentinel (battery radar via datalink; est.)" },
}
-- 雷达波段 { 搜索, 跟踪 }（12-08 用户「挂导弹要能影响隐身 你把rcs做的细节一点」，Rcs.lua：隐身外形主要对付 X 波段，
--   S / L 波段的搜索雷达看隐身机大几倍、Ku 波段小一点）。猎豹的 MPDR-12 是 S 波段搜索、阿尔比斯 Ku 波段跟踪；爱国者 MPQ-53 / 65 是 C 波段；
--   NASAMS 的 MPQ-64 哨兵 X 波段；M-SHORAD 的 RPS-42 S 波段；密集阵 Ku 波段；ADATS X 波段（公开资料）。
--   铠甲 1RS1 搜索 / 1RS2 跟踪、红旗-17（道尔那一路）、FK-2000、07 式、625、LD-2000、95 式、M163 是估的
GR.BAND = {
  gepard1a1 = { "S", "Ku" }, gepard1a2 = { "S", "Ku" }, mshorad = { "S", "S" }, cram = { "Ku", "Ku" }, patriot = { "C", "C" },
  nasams = { "X", "X" }, adats = { "X", "X" },
  pantsir = { "S", "Ku" }, fk2000 = { "S", "Ku" }, hq17 = { "C", "Ku" }, pgz07 = { "X", "Ku" }, pgl625 = { "X", "Ku" }, ld2000 = { "X", "Ku" },
  pgz95 = { "X", "X" }, m163 = { "X", "X" },
}
-- 这一型的雷达（量程换成格）；没有雷达返回 nil
local cache = {}
function GR.of(id)
  if type(id) ~= "string" then return nil end
  local c = cache[id]
  if c ~= nil then return c or nil end
  local d = GR.DEF[id]
  if not d then cache[id] = false return nil end
  local M = GR.M
  c = {
    id = id, rwr = d.rwr, notch = d.notch or 22, name = d.name, en = d.en, km = d.km, tkm = d.tkm, boot = d.boot or 3, short = d.short or d.rwr,
    search = d.km ~= nil,
    range = d.km and math.floor(d.km * 1000 * M) or 0,              -- 搜索雷达看得到多远（格）
    track = math.floor((d.tkm or d.km or 1) * 1000 * M),            -- 能锁多远（格）
    per = d.per or 1, sec = d.sec, el = d.el or 30,
    smin = (d.smin or 0.3) * 1000 * M,                               -- 搜索最近（格）
    arc = d.arc or 180, tmin = (d.tmin or 100) * M,                  -- 跟踪区（炮塔左右各几度）、跟踪最近（格）
    vmin = (d.vmin or 15) * M,                                       -- 速度门（格 / 秒）
    iff = d.iff == true, mun = d.mun == true,
    eo = d.eo and math.floor(d.eo * 1000 * M) or nil,                -- 光电跟踪（格）
    band = (GR.BAND[id] and GR.BAND[id][1]) or "X",                  -- 搜索 / 跟踪雷达的波段（Rcs.lua 按它算隐身机的 RCS）
    tband = (GR.BAND[id] and GR.BAND[id][2]) or "X",
  }
  c.emit = math.max(c.range, c.track)   -- 敌方告警器收得到多远（开着雷达就在发射）
  cache[id] = c
  return c
end
-- 开着没有（车模属性 RadarOn：没写 = 开着，出车默认开；12-02 起按 0 开机先预热 boot 秒——预热这几秒 RadarOn = false、RadarBoot = 要预热几秒）
function GR.on(m) return m ~= nil and m:GetAttribute("RadarOn") ~= false end

return GR

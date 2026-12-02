-- 全面大战场（共用）——地面防空车的雷达（用户 11-28 夜「然后 部分地面载具开雷达要会暴露自身位置」「然后地面载具也要有雷达探测能力和雷达图标哈」）
--   客户端 AaFcs.lua（防空火控：只画雷达真的探测到的、雷达开关、雷达图标）、WtFlight.lua（飞行员的告警器：开着雷达、罩着自己的敌方防空车）、
--   服务器 GroundRadar.lua（开关、锁定转告）都按这张表
--   数照公开资料（搜索 / 跟踪雷达对战斗机的作用距离，拿不准的标「估」）；游戏量程同机载雷达（Radars.lua）：K·√真实公里（作战区只有十几公里，按根号压缩）
--   字段：km 搜索雷达作用距离（公里；没有搜索雷达的写 nil）、tkm 跟踪雷达（能锁）的作用距离、rwr 敌方告警器上的代号、
--     notch 速度门（目标径向速度低于它、又贴着地面飞的看不见：悬停在地杂波里的直升机，格 / 秒）、name / en 雷达名字
local GR = {}
GR.K = 3220   -- 同 Radars.lua RD.K：游戏量程 = K·√真实公里（格）

GR.DEF = {
  gepard1a1 = { km = 15, tkm = 15, rwr = "GEP", notch = 22, name = "MPDR 12 搜索 / 阿尔比斯跟踪雷达", en = "MPDR 12 search / Albis tracking" },
  gepard1a2 = { km = 15, tkm = 15, rwr = "GEP", notch = 20, name = "MPDR 12 搜索 / 阿尔比斯跟踪雷达（1A2 升级）", en = "MPDR 12 search / Albis tracking (1A2 upgrade)" },
  pgz07 = { km = 15, tkm = 12, rwr = "P07", notch = 22, name = "PGZ-09 搜索 / 跟踪雷达（估）", en = "PGZ-09 search / tracking radar (est.)" },
  pgl625 = { km = 12, tkm = 10, rwr = "625", notch = 22, name = "625 式搜索 / 跟踪雷达（估）", en = "Type 625 search / tracking radar (est.)" },
  pantsir = { km = 36, tkm = 24, rwr = "S1", notch = 18, name = "1RS1 搜索 / 1RS2 跟踪雷达", en = "1RS1 search / 1RS2 tracking radar" },
  ld2000 = { km = 15, tkm = 10, rwr = "LD", notch = 22, name = "LD-2000 搜索 / 跟踪雷达（估）", en = "LD-2000 search / tracking radar (est.)" },
  mshorad = { km = 20, tkm = 15, rwr = "MSH", notch = 18, name = "RPS-42 半球雷达", en = "RPS-42 hemispheric radar" },
  cram = { km = 5.5, tkm = 5, rwr = "CRM", notch = 25, name = "密集阵 Ku 波段搜索 / 跟踪雷达", en = "Phalanx Ku-band search / track radar" },
  patriot = { km = 100, tkm = 70, rwr = "PAT", notch = 15, name = "AN/MPQ-65 相控阵雷达", en = "AN/MPQ-65 phased-array radar" },
  m163 = { km = nil, tkm = 5, rwr = "VUL", notch = 30, name = "AN/VPS-2 测距雷达（只测距、没有搜索）", en = "AN/VPS-2 ranging radar (range only)" },
  -- 12-02（用户发的十个防空车模型）：PGZ-09 = 上面的 pgz07（型号键照旧）；M42 没有雷达（纯光学）
  pgz95 = { km = 11, tkm = 6, rwr = "P95", notch = 24, name = "CLC-1 搜索雷达 / 光电跟踪", en = "CLC-1 search radar / EO tracker" },
  hq17 = { km = 32, tkm = 22, rwr = "H17", notch = 16, name = "红旗-17 搜索 / 相控阵跟踪雷达（估）", en = "HQ-17 search / phased-array tracking radar (est.)" },
  fk2000 = { km = 40, tkm = 30, rwr = "FK", notch = 16, name = "FK-2000 搜索 / 跟踪雷达（估）", en = "FK-2000 search / tracking radar (est.)" },
  adats = { km = 25, tkm = 10, rwr = "ADT", notch = 20, name = "ADATS X 波段搜索雷达 / 光电跟踪", en = "ADATS X-band search radar / EO tracker" },
  nasams = { km = 75, tkm = 40, rwr = "NSM", notch = 15, name = "AN/MPQ-64F1「哨兵」雷达（连里的雷达车，数据链传过来）", en = "AN/MPQ-64F1 Sentinel (battery radar via datalink)" },
}
-- 这一型的雷达（量程换成格）；没有雷达返回 nil
local cache = {}
function GR.of(id)
  if type(id) ~= "string" then return nil end
  local c = cache[id]
  if c ~= nil then return c or nil end
  local d = GR.DEF[id]
  if not d then cache[id] = false return nil end
  c = {
    id = id, rwr = d.rwr, notch = d.notch or 22, name = d.name, en = d.en, km = d.km, tkm = d.tkm,
    search = d.km ~= nil,
    range = d.km and math.floor(GR.K * math.sqrt(d.km)) or 0,       -- 搜索雷达看得到多远（格）
    track = math.floor(GR.K * math.sqrt(d.tkm or d.km or 1)),       -- 能锁多远（格）
  }
  c.emit = math.max(c.range, c.track)   -- 敌方告警器收得到多远（开着雷达就在发射）
  cache[id] = c
  return c
end
-- 开着没有（车模属性 RadarOn：没写 = 开着，出车默认开）
function GR.on(m) return m ~= nil and m:GetAttribute("RadarOn") ~= false end

return GR

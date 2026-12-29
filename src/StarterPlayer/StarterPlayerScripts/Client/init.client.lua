--!native
--!optimize 2
-- Roblox全面大战场——客户端（StarterPlayerScripts.Client）
-- 各模块共用一个上下文 G：Fx 特效与音效 · MapUI 地图 · UI 界面 · Play 步兵操作 · View 实体的样子 · Drive 开载具（VehModels 拼车）·
--   FortView 地图自带工事的样子（纯载具对战里只当掩体）· Fly 飞机、直升机的样子和驾驶（AirModels 拼零件）· Hangar 挂载编辑器 ·
--   Optics 瞄准镜、望远镜的真模型（M1 车内座舱用）· Night 夜视仪（N）· Chute 跳伞的人头顶的降落伞 ·
--   Tablet 遥控无人机的战术平板（平板外壳、地面站遥测、重连提示）
--   （12-01 用户「删」：步兵那一套——第一人称持枪、改枪、手雷、翻越、倒地救援、小队、单兵平板、步兵小人、选阵营、瞄准镜、
--    操作地图工事、坐车后当乘客、夜间登陆简报——在纯载具对战里用不到，代码删了；服务器的 Bots / Revive / Squads / Tactical / Gunsmith 同）
--   Coach 新手指导（最下面按当前状态的几个键、F1 全部按键、第一次上某种载具的三步卡、目标方向箭头、队友和空车标记）
--   AirFx 飞机机动的云雾和音爆（翼尖涡流、高过载机翼水汽、跨音速蒸汽锥、过音障的音爆）
--   MslCam 导弹视角小窗（自己打出去的导弹 / 制导炸弹：右上角从弹上看目标，命中 / 未命中）
--   Juice 爽感（加分滚动、爆头、连杀横幅、受伤方向、低血量心跳）
--   Radar 战雷式机载雷达（雷达屏、置零 / 地杂波判定，雷达弹只能锁看得见的）
--   Bombsight 战雷式轰炸瞄准镜（F7）和 CCRP 目标点的画面（状态、按键、镜头在 Fly.lua）
--   Marks 炸弹落点标记（开飞机选中炸弹时地上的落点圈和光柱、扔出去的炸弹的落点）
--   Perf 性能面板（F7：帧率、各模块每帧毫秒、引擎统计）和自动画质多管的几样（地形草）
--   HudArt 驾驶界面的抗锯齿图标（HudIcons：每辆车侧面的全息图、六边形、炮弹……）解成 EditableImage
--   Shock 震荡（近处爆炸：耳鸣、别的声音发闷、画面一白一糊）
--   Coins 左上角的金币牌子（菜单里一直显示，打仗时金币变了亮几秒）
--   Armory 武器测试场（机库「武器测试场」：自己飞 / 走的镜头、准星打出游戏里所有能打的东西，三排靶子；服务器 Main/Armory.lua）
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local LocalizationService = game:GetService("LocalizationService")

local Lang = require(RS:WaitForChild("Lang"))
local G = { Config = require(RS:WaitForChild("Config")), Lang = Lang, Map = require(RS:WaitForChild("Map")), R = {}, S = nil }
G.Theme = require(RS:WaitForChild("Theme"))   -- 全游戏统一外观（颜色、字体、字号）：各界面从 G.Theme 取，规范在 docs/style.md
G.Kit = require(RS:WaitForChild("UiKit"))   -- 界面公用部件（钢板、图标、按钮、窗口框，12-27）
task.spawn(function()   -- 图标字体先确认一次能不能用（UiKit.lua K.start）
  local pl = game:GetService("Players").LocalPlayer
  local pg = pl and pl:WaitForChild("PlayerGui", 30)
  if pg then pcall(G.Kit.start, pg) end
end)
G.Kit.still = function() return G.reducedMotion ~= nil and G.reducedMotion() == true end   -- 设置里开了「减少动效」：进场不滑
do   -- 语言：按系统语言挑（Lang.pick：简中、繁中、英、日、韩、俄、德、法、西、葡；别的英文），设置里能换
  local ok, id = pcall(function() return LocalizationService.RobloxLocaleId end)
  G.lang = Lang.pick(ok and id or "en")
  G.langSys = G.lang   -- 设置里选「跟随系统」时回到这一种
end
-- 代码里的中英对照（11-28 多语言）：G.L(中文, 英文) 按现在的语言给——中文、英文原样，繁中、日韩俄德法西葡查译文包（Lang.pair）；
--   G.isZh()：现在是不是中文（简 / 繁），排版上中文、西文分开处理的地方用
function G.L(zh, en) return Lang.pair(G.lang, zh, en) end
function G.isZh() return Lang.isZh(G.lang) end
-- 多语言兜底（11-28）：德、俄、法、西、葡、日、韩的译文常比中英文长——界面上放不下的字自动缩小（TextScaled + 最大字号 = 原来的字号，
--   放得下就是原样）；中文、英文界面不动。只管有大小的普通标签：零大小 / 自动大小 / 截断的、头顶牌子里的不碰；缩过一次就一直按「放得下」排
task.spawn(function()
  local me = game:GetService("Players").LocalPlayer
  local pg = me and me:WaitForChild("PlayerGui", 30)
  if not pg then return end
  local function fit(o)
    if G.lang == "en" or Lang.isZh(G.lang) then return end
    if not (o:IsA("TextLabel") or o:IsA("TextButton")) then return end
    local okF = pcall(function() return o.TextFits end)   -- 读不到（测试台）就不管
    if not okF or o.TextScaled or o.AutomaticSize ~= Enum.AutomaticSize.None or o.TextTruncate ~= Enum.TextTruncate.None then return end
    if o:FindFirstChildOfClass("UITextSizeConstraint") or o:FindFirstAncestorOfClass("BillboardGui") then return end
    local done = false
    local function check()
      if done or o.TextScaled or o.Text == "" or o.TextFits ~= false then return end
      local a = o.AbsoluteSize
      if a.X < 24 or a.Y < 8 then return end
      done = true
      local c = Instance.new("UITextSizeConstraint")
      c.MaxTextSize = math.max(1, math.floor(o.TextSize + 0.5))
      c.MinTextSize = math.max(7, math.floor(o.TextSize * 0.6))
      c.Parent = o
      o.TextScaled = true
    end
    o:GetPropertyChangedSignal("TextFits"):Connect(check)
    o:GetPropertyChangedSignal("Text"):Connect(function() task.defer(check) end)
    o:GetPropertyChangedSignal("AbsoluteSize"):Connect(function() task.defer(check) end)
    task.defer(check)
  end
  pg.DescendantAdded:Connect(fit)
  for _, d in ipairs(pg:GetDescendants()) do fit(d) end
end)
-- 建国（沙盘指挥，用户 12-07）：模式是 rts（Config.Mode，Workspace 属性 GameMode 可改；12-08 起默认 wt）时交给 Client/Rts，下面原来的载具对战模块不加载
do
  local mode = workspace:GetAttribute("GameMode") or G.Config.Mode
  if mode == "med" then
    local ok, err = pcall(function() require(script:WaitForChild("Med")).init(G) end)
    if not ok then warn("[铁冠] 客户端启动出错：" .. tostring(err)) end
    return
  end
  if mode == "rts" then
    local ok, err = pcall(function() require(script:WaitForChild("Rts")).init(G) end)
    if not ok then warn("[沙盘建国] 建国模式（客户端）启动出错：" .. tostring(err)) end
    return
  end
end
local Remotes = RS:WaitForChild("Remotes")
for _, name in ipairs({ "State", "Act", "Shoot", "Msg", "Fx", "Drive", "Err", "Board" }) do
  G.R[name] = Remotes:WaitForChild(name)
end

-- 地图（用户 11-22：选地图）：服务器定了哪张，ReplicatedStorage 的 MapId 属性就是哪张——进服时已经定了就先换好再初始化各模块；
--   进服以后才定（自己在选地图界面点的）：换过来，再挨个通知存了地图数据的模块（G.onMap 登记：小地图、据点条、远海……）重算
local mapHooks = {}
function G.onMap(f) table.insert(mapHooks, f) end
do
  local mid = RS:GetAttribute("MapId")
  if type(mid) == "string" then G.Map.use(mid) end
  Lang.mapId = G.Map.id   -- 地图专用的说法（据点名……）
  if G.Config and G.Config.useMap then G.Config.useMap(G.Map.id) end   -- 跟着地图变的数（阶段表）
  local applied = G.Map.id   -- 各模块是按哪张初始化的（Studio 单机测试服务器、客户端共用一份 Map 表时 Map.id 可能已经先换了：按这个比）
  RS:GetAttributeChangedSignal("MapId"):Connect(function()
    local id = RS:GetAttribute("MapId")
    if type(id) ~= "string" or id == applied then return end
    if G.Map.use(id) then
      applied = id
      Lang.mapId = id
      if G.Config and G.Config.useMap then G.Config.useMap(id) end
      for _, f in ipairs(mapHooks) do
        local ok, err = pcall(f, id)
        if not ok then warn("[全面大战场] 换地图（" .. id .. "）出错：" .. tostring(err)) end
      end
    end
  end)
end

-- 逐帧回调计时（F7 性能面板 Perf.lua 读）：G.perfT[名字] = 这半秒累计的秒数；各模块自己的 RenderStepped 用 G.frameConn(名字, 函数) 连
G.perfT = {}
G.perfMax = {}   -- 这半秒里单次最长（一阵一阵卡的时候看是谁：用户 11-25「游戏一阵一阵卡，枪、坦克、飞机一阵一阵抽搐」）
-- 一帧的时间封顶（G.MAX_DT 秒）：逐帧的活——飞行、开车、镜头、特效——拿到的 dt 最多这么长。
--   12-02 凌晨用户截图（阿哈加尔开 F-35，没导入网格的新地点）：帧率 0、最慢一帧 6087 毫秒、脚本 2822 毫秒 / 帧。原因是「越卡越挪、越挪越卡」：
--   飞行物理把一帧的时间整段算进去（FlightModel 按 1/120 秒一小步补算：6 秒 = 731 小步，面板上 fly 149.7 毫秒就是它），
--   卡一下以后飞机一帧挪出去四五公里；镜头跟着跳，远处地形每帧整圈重排（「会动的零件 10977」「排着 3928 格」）、
--   流式加载每帧换一整片、景物整圈重扫——这一帧又是好几秒，下一帧再挪四五公里，永远缓不过来。
--   封顶以后：卡的那一帧里游戏只往前走 0.1 秒（低于 10 帧时成了慢动作），不再一步跨出去几公里；卡完了下一帧就恢复
G.MAX_DT = 0.1
local MAX_DT = G.MAX_DT
-- 调用栈压成一行：每层只留「脚本名:行号」，最多 5 层（报错的红条上看得到是谁调的——12-02 截图的红字只有
--   「DuneTile:80 … function cubic」，看不出是哪个模块传的坏坐标）。两种写法都认：
--   ScriptContext.Error 给的「ReplicatedStorage.DuneTile, line 80 - function cubic」、debug.traceback 的「ReplicatedStorage.DuneTile:80 function cubic」
local function shortTrace(tb)
  local out = {}
  for line in string.gmatch(tostring(tb or ""), "[^\n]+") do
    local path, ln = string.match(line, "([%w_%.]+), line (%d+)")
    if not path then path, ln = string.match(line, "([%w_%.]+):(%d+)") end
    if path then
      path = string.gsub(path, "%.lua$", "")   -- 模拟器里是文件路径（…/Pebbles.lua:279）
      out[#out + 1] = (string.match(path, "([%w_]+)$") or path) .. ":" .. ln
      if #out >= 5 then break end
    end
  end
  return table.concat(out, " < ")
end
G.shortTrace = shortTrace
local function errTrace(e) return tostring(e) .. "  @ " .. shortTrace(debug.traceback("", 2)) end
function G.perfWrap(name, f)
  return function(dt, ...)
    if type(dt) == "number" and dt > MAX_DT then dt = MAX_DT end
    local t0 = os.clock()
    -- 出了错：照样记时间、红条上写明是哪个回调（原来直接往外抛：这一帧它后面的活不干了，红条上也看不出是谁）
    local ok, err = xpcall(f, errTrace, dt, ...)
    local d = os.clock() - t0
    local T, M = G.perfT, G.perfMax
    T[name] = (T[name] or 0) + d
    if d > (M[name] or 0) then M[name] = d end
    if not ok then
      G.perfErr = (G.perfErr or 0) + 1
      if G.showError then G.showError("local " .. name .. ": " .. tostring(err)) else warn("[全面大战场] " .. name .. "：" .. tostring(err)) end
    end
  end
end
function G.frameConn(name, f) return RunService.RenderStepped:Connect(G.perfWrap(name, f)) end

-- 武器表（自己的枪装了配件以后的那份）：G.W[武器] = G.myW(武器)（GunKit.lua 按背包里工具的 Build 属性算，GunMods.apply）；
--   Play、Hud、FPSView 开枪、换弹、准星、后坐都按它（服务器 Weapons.lua 按同一套算的那份核对）
G.W = setmetatable({}, { __index = function(_, id)
  local f = G.myW
  if f then return f(id) end
  return G.Config.Weapons[id]
end })

-- 一个模块初始化出错、或者脚本没换全少了一个模块，不能把后面的都卡死（用户 11-20：deploy 进不去——原来出一个错就停在那里，部署界面都起不来）：
--   每个模块单独 pcall；等不到的模块等 10 秒就跳过；出的错打到输出窗口，等界面起来以后也显示在屏幕上方的红字里
local initErrs = {}
for _, name in ipairs({ "Stream", "FarLod", "HudArt", "WtIcons", "FuncIcons", "Fx", "SfxMix", "EngineSnd", "VehSnd", "VehCam", "MapUI", "UI", "Menu", "Play", "VehArt", "View", "FarSee", "FarBoom", "Drive", "Hatch", "Fly", "Hangar", "Night", "DayNight", "Chute", "Tablet", "FortView", "AaFcs", "Optics", "Scenery", "BigRocks", "DuneTiles", "BakeArt", "HoggarFar", "Pebbles", "VermilionView", "MistfallView", "Hud", "HazeBand", "Coach", "AirFx", "Nuke", "MslCam", "Juice", "SimFx", "KillFx", "Warfx", "VehHud", "ArmorFx", "LasHead", "WreckFx", "Shards", "TankHud", "WtHud", "WtTank", "WtBattle", "VehSpec", "VehProfile", "TechUI", "HangarArt", "ModTree", "TestLoad", "Armory", "WtAmmo", "WtSkin", "Workshop", "WtVoice", "WtComms", "WtCam", "Settings", "ArtyView", "Tracks", "WtVfx", "VehFx", "CmFx", "EnvFx", "Scars", "Opening", "WtMap", "OobWarn", "WtSpawn", "LoadoutWin", "CoinShop", "XrayOwn", "WtAir", "AirHud", "AirAudio", "AirSound", "Bombsight", "Radar", "AirMarks", "WtFlight", "MslMarks", "Marks", "Interior", "Shock", "DeathFx", "Coins", "UiSnd", "Perf" }) do
  local mod = script:WaitForChild(name, 10)
  if not mod then
    table.insert(initErrs, "缺少模块 " .. name .. "（脚本没换全？）")
  else
    local ok, err = pcall(function() require(mod).init(G) end)
    if not ok then table.insert(initErrs, name .. " 初始化出错：" .. tostring(err)) end
  end
end
for _, e in ipairs(initErrs) do
  warn("[全面大战场] " .. e)
  if G.showError then G.showError("local " .. e) end
end

task.delay(25, function()
  if not G.S then   -- 服务器的数据 25 秒还没到（服务器脚本多半停了：开发时看输出窗口）
    warn("[全面大战场] 服务器的数据 25 秒还没到——服务器脚本可能停了，看输出窗口")
    G.toast((G.L and G.L("连接服务器超时", "Connection to the server timed out")) or "Connection to the server timed out", "bad")
  end
end)

G.R.Err.OnClientEvent:Connect(function(msg) G.showError("server " .. tostring(msg)) end)
pcall(function()
  game:GetService("ScriptContext").Error:Connect(function(msg, trace)
    local line = shortTrace(trace)
    if line == "" then line = trace and string.match(trace, "[^\n]+") or "" end
    G.showError("local " .. tostring(msg) .. ((line ~= "") and ("  @ " .. line) or ""))
  end)
end)

local function safe(f)
  return function(...)
    local ok, err = pcall(f, ...)
    if not ok then G.showError("local " .. tostring(err)) end
  end
end
G.R.State.OnClientEvent:Connect(safe(function(s)
  if type(s) ~= "table" then return end
  G.S = s
  G.refresh()
end))
G.R.Msg.OnClientEvent:Connect(safe(function(kind, key, ...) G.onMsg(kind, key, ...) end))
G.R.Fx.OnClientEvent:Connect(safe(function(list) G.onFx(list) end))
G.R.Board.OnClientEvent:Connect(safe(function(d) G.onBoard(d) end))

local steps = { { "drive", function(dt) G.stepDrive(dt) end }, { "fly", function(dt) if G.stepFly then G.stepFly(dt) end end },
  { "sail", function(dt) if G.stepSail then G.stepSail(dt) end end }, { "view", function(dt) G.stepView(dt) end },
  { "pod", function() if G.stepFlyView then G.stepFlyView() end end },
  { "interior", function(dt) if G.stepInterior then G.stepInterior(dt) end end },   -- 载具内饰：要用 View 这一帧算好的车体、炮塔姿态，镜头最后定
  { "hatch", function(dt) if G.stepHatches then G.stepHatches(dt) end end },   -- 舱盖、车门开合，车长探身，上车的小人（Hatch.lua）：跟着 View 这一帧摆好的车
  { "xray", function(dt) if G.stepOwnXray then G.stepOwnXray(dt) end end },   -- 按住 X 透视自己的车（XrayOwn.lua）：零件跟 View 这一帧摆好的车（不晚一帧）
  { "play", function(dt) G.stepPlay(dt) end },
  { "fx", function(dt) G.stepFx(dt) end }, { "forts", function(dt) if G.stepForts then G.stepForts(dt) end end },
  { "ui", function(dt) G.stepUI(dt) end }, { "map", function() G.stepMap() end },
  { "hud", function(dt) if G.stepHud then G.stepHud(dt) end end },
  { "scenery", function(dt) if G.stepScenery then G.stepScenery(dt) end end },
  { "chute", function(dt) if G.stepChute then G.stepChute(dt) end end },
  { "tablet", function(dt) if G.stepTablet then G.stepTablet(dt) end end },
  { "menu", function(dt) if G.stepMenu then G.stepMenu(dt) end end },   -- 主菜单背后的场景（火光、镜头）
  { "coach", function(dt) if G.stepCoach then G.stepCoach(dt) end end },   -- 新手指导：按键提示、三步卡、目标箭头、队友 / 空车标记
  { "daynight", function(dt) if G.stepDayNight then G.stepDayNight(dt) end end },   -- 昼夜更替（DayNight.lua）
  { "airfx", function(dt) if G.stepAirFx then G.stepAirFx(dt) end end },   -- 飞机机动的翼尖涡流、机翼水汽、蒸汽锥、音爆
  { "mslcam", function(dt) if G.stepMslCam then G.stepMslCam(dt) end end },   -- 导弹视角小窗
  { "opening", function() if G.stepOpening then G.stepOpening() end end },   -- 开场镜头（Opening.lua）：跟车镜头这一帧摆好了再混
  { "mslmarks", function(dt) if G.stepMslMarks then G.stepMslMarks(dt) end end },   -- 开飞机时标敌方导弹（镜头这一帧都摆完了再投到画面上）
  { "vehsnd", function(dt) if G.stepVehSnd then G.stepVehSnd(dt) G.stepEngineSnd() end end },   -- 炮塔电机、履带吱呀、火、修车、憋气……（VehSnd.lua）；熄火的音调往下掉（EngineSnd.lua）
  { "uisnd", function(dt) if G.stepUiSnd then G.stepUiSnd(dt) end end },   -- 按钮、提示、环境声（UiSnd.lua）
  { "airsnd", function(dt) if G.stepAirSound then G.stepAirSound(dt) end end } }   -- 别的飞机的发动机声（镜头 = 听的人，这一帧摆完了）
RunService.RenderStepped:Connect(function(dt)
  if dt > MAX_DT then   -- 卡的那一帧：游戏只往前走 MAX_DT 秒（见上面 G.MAX_DT）
    G.longFrames = (G.longFrames or 0) + 1
    dt = MAX_DT
  end
  local T, M = G.perfT, G.perfMax
  for _, s in ipairs(steps) do
    local t0 = os.clock()
    local ok, err = xpcall(s[2], errTrace, dt)
    local d = os.clock() - t0
    T[s[1]] = (T[s[1]] or 0) + d
    if d > (M[s[1]] or 0) then M[s[1]] = d end
    if not ok then G.showError("local " .. s[1] .. ": " .. tostring(err)) end
  end
end)

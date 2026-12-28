--!native
--!optimize 2
-- Roblox全面大战场（客户端）——昼夜更替（用户：改成昼夜更替吧，一直黑天玩起来有点怪；11-18 又说把白天模式去掉、锁定晚上：Config.DayNight.lockNight；
--   11-25：「给沙漠地图做个昼夜更替」——又打开了）
--   钟点在 ReplicatedStorage/DayClock.lua（服务器、客户端同一套：照明弹只在夜里打也看它）：一圈 48 分钟——白天 7:00～17:00 二十八分钟、
--   黄昏四分钟、夜里 19:30～4:30 十二分钟、清晨四分钟；每局开局拨回早上 8 点；PvE 关卡按自己的钟点开局（夜战关卡钉在夜里）
--   用户 11-27：光影照战雷做（黄昏侧光暖、阴影软硬合适、远处空气透视、雪地反光不过曝、夜里月光冷），Apple M3 上要丝滑——
--   · 每张图一套光照（ReplicatedStorage/LightLooks.lua：钢城、沙海、雪山、训练场 × 白天 / 黄昏 / 清晨 / 夜里），所有字段都跟着太阳高度混合：
--     亮度、环境光、天光、太阳颜色、反光、曝光、阴影软硬、大气（浓度、Offset、颜色、霾、太阳周围的光）、泛光、太阳光束、调色；
--     镜头在训练场那块用训练场那套，别处用这一局的战场；纬度（太阳低一点、影子长一点）、全局风按图设
--   · 钟点跳了（每局开局拨回早上、PvE 关卡、测试拨钟）：几个混合权重一秒左右缓过去，不一下跳
--   · 后期效果只在用得上的时候开：太阳光束天黑了关（夜里本来就是 0）、机器跟不上（自动画质 G.perfK 低）也关；
--     远处景深（FarBlur）阿哈加尔地面 0.026、空中 0.015；其他区域地面 0.06、空中 0.035。低档和手机自动档关闭。
--   开飞机飞得越高大气越淡（用户：飞机视野有点近）。夜视仪（Night.lua）开着时在这上面加亮、变绿，白天开夜视只亮一点点
--   G.dayK()：0 夜里 ～ 1 白天；G.isNight()：天黑了（出生自动开夜视看这个）
local Lighting = game:GetService("Lighting")
local RS = game:GetService("ReplicatedStorage")

local DayNight = {}

function DayNight.init(G)
  local DC = require(RS:WaitForChild("DayClock"))
  local Map = require(RS:WaitForChild("Map"))
  -- 各图的光照参数（服务器 World.lighting 也用）：等不到就报错跳过（init.client.lua 每个模块单独 pcall），别把后面的模块卡死——
  --   等 10 秒（同 init.client.lua 等模块的规矩：用户 11-20 deploy 进不去那次立的；原来等 20 秒，后面的模块跟着多等）
  local llMod = RS:WaitForChild("LightLooks", 10)
  if not llMod then error("缺少 ReplicatedStorage.LightLooks（脚本没换全？）") end
  local LL = require(llMod)
  local RGB = Color3.fromRGB
  local function lc(a, b, t) return a:Lerp(b, t) end
  local function smooth(a, b, v) local t = math.clamp((v - a) / (b - a), 0, 1) return t * t * (3 - 2 * t) end

  -- 夜视增亮多少档曝光（用户 11-22：「夜视仪视角沙漠的地面全是白色的」）：草地、土地（亮度约 0.23）加 2.7 档；沙漠全是沙（约 0.5，亮一倍多），
  --   同样 +2.7 档沙地直接过曝成一片白（车里的昼光观瞄镜里就是一片黄）——少加 1.2 档；雪地比沙地还亮（反照率约 0.8）：加得更少。
  --   11-27 换成按图的光照（LightLooks）以后，夜里的基准曝光低了 0.1～0.2 档（钢城 / 训练场 0.55 → 0.45、沙海 0.55 → 0.35、雪山 0.62 → 0.45）：
  --   夜视画面要和原来一样亮——半夜开夜视的总曝光钉在原来的数（夜里基准 + 增亮：0.55 + 2.7、沙海 0.55 + 1.5、雪山 0.62 + 1.1），
  --   增亮 = 这个数减这张图夜里的基准（以后 LightLooks 再调夜里的曝光，夜视也不跟着变暗变亮）
  local NV_EV = { city = 0.55 + 2.7, range = 0.55 + 2.7, sands = 0.55 + 1.5, snow = 0.62 + 1.1, hoggar = 0.55 + 1.5, vermilion = 0.62 + 1.1, mistfall = 0.62 + 1.1 }   -- 阿哈加尔同沙海（12-02 测试员：原来没有这一项，退回钢城的 3.25，开夜视沙地过曝一片白）
  --   11-27 复核：月光也补回去——夜里的月光亮度 2.2 → 1.9～2.0、天光反照 EnvironmentDiffuseScale 0.35 → 0.25～0.3，只钉曝光的话
  --   月光照到的开阔地夜视里暗一点点；开夜视时这两样也按夜里的程度（1 − dayK）往改之前的数（各图都是 2.2 / 0.35）插回去
  local NV_BRIGHT, NV_DIFF = 2.2, 0.35
  local look = nil   -- 现在用哪一套（LightLooks.LOOK 的键）
  local atmKept = nil   -- 收到一边的 Atmosphere（阿哈加尔用 Lighting 的距离雾：见 LightLooks.LEGACY_FOG）
  local function nvEv()
    local P = LL.LOOK[look] or LL.LOOK.city
    return (NV_EV[look] or NV_EV.city) - P.night.exp
  end

  local dayK, clock = 0, 2.3
  -- 试驾一直是白天（用户 11-28 夜「然后训练场改成持续百天吧」——持续白天）：训练场服务器上 DayClock 本身就钉在白天（rangeClock）；
  --   别的服务器上试驾（战场这张雪山图上、老的训练场区块）这里换成同一个钟点，只换自己的画面（别人照旧是这一局的钟点）。算试驾的：
  --   坐在试驾的车 / 飞机里（G.inTestDrive）、镜头在训练场区块里、服务器刚开始给他出试驾的车（玩家属性 TestDriveAt：人先生出来、车后到——
  --   这一下按夜里算的话出生会自动打开夜视仪，坐进车又「天亮了：夜视仪收起」）。试驾完的那几秒（阵亡画面、收车）照旧白天，
  --   回到机库（镜头到了大厅那块）马上换回这一局的钟点
  local me = game:GetService("Players").LocalPlayer
  local Zones = Map.Zones
  local holdDay, tdT, tdV = 0, -1, false
  local function testDay()
    local t = os.clock()
    if t - tdT < 0.05 then return tdV end   -- 夜视、地图上的灯、云每帧都问：一帧算一次就够
    tdT = t
    local cam = workspace.CurrentCamera
    local p = cam and cam.CFrame.Position
    local on = (G.inTestDrive and G.inTestDrive()) == true or (p ~= nil and LL.keyFor(Map, p) == "range")
    if not on and me then
      local at = me:GetAttribute("TestDriveAt")
      on = type(at) == "number" and DC.serverNow() - at < 15
    end
    if on then holdDay = t + 4
    elseif p and Zones and Zones.of and Zones.of(p.X, p.Z) == "lobby" then holdDay = 0 end
    tdV = t < holdDay
    return tdV
  end
  G.testDay = testDay
  local function inLobby()
    local cam = workspace.CurrentCamera
    local p = cam and cam.CFrame.Position
    return p ~= nil and Zones ~= nil and Zones.of ~= nil and Zones.of(p.X, p.Z) == "lobby"
  end
  G.dayK = function()
    if testDay() then return DC.dayK(DC.RANGE_CLOCK or 11) end
    return dayK
  end
  G.isNight = function() return G.dayK() < 0.35 end
  G.clockNow = function() return clock end
  -- 天上画的是几点（云的颜色看这个）：机库、停机坪、主菜单钉着自己的钟点（LightLooks.CLOCK），和这一局的钟点没关系
  local stageClock = nil
  G.skyNow = function()
    if stageClock then return DC.dayK(stageClock), stageClock end
    return G.dayK(), clock
  end

  -- 灯光属性只有真变了才写（用户 11-18：一卡一卡的——原来每 0.1 秒把钟点、大气、调色全写一遍，钟点一动太阳就动，阴影、天空跟着重算）；
  --   跟属性现在的值比（不另记一份）：别处（服务器开服时设的那套）改过的也照样改回来
  local function put(obj, prop, v)
    local o = obj[prop]
    local t = typeof(v)
    if t == "number" and type(o) == "number" and math.abs(o - v) < 1e-3 then return end
    if t == "Color3" and typeof(o) == "Color3" and math.abs(o.R - v.R) + math.abs(o.G - v.G) + math.abs(o.B - v.B) < 2e-3 then return end
    obj[prop] = v
  end

  ---------------------------------------------------------------- 纬度自检（LightLooks.LAT）
  -- 昼夜、黄昏权重、夜视、地图上的灯、照明弹都按「6 点日出、18 点日落」算（DayClock.sunAlt）。换纬度要是连日出日落一起挪了
  --   （太阳按季节走的算法：高纬度的夏天 21 点才落山），夜里那套光照就会照在还挂在天上的太阳下——进图、换区块时
  --   在 12 点、6 点、18 点各看一眼太阳（同一帧里拨回来，画面上看不出），6 点、18 点离地平线超过 3°（sin ≈ 0.05）就不用这个纬度，
  --   退回原来的 23 度就停，打一条提示（不再往 0 度退：赤道上正午太阳在头顶，影子比 23 度还短，跟「太阳低、影子长」反着来；
  --   23 度是一直用到 11-27 的，昼夜那时就是对的）。读到的太阳方向没跟着钟点变（GetSunDirection 同一帧里不更新）是「判断不了」：
  --   照用这张图的纬度，等钟点自己走到 17 点 / 18 点（7 点 / 6 点）时再看一眼（watchSun：那时的读数隔了好几帧，是新的）
  local latSeen = {}   -- 纬度 → true / false / "?"（看过一次就记住：Roblox 的算法一局里不会变）
  local function sunY(c, lat)
    Lighting.GeographicLatitude = lat
    Lighting.ClockTime = c
    return Lighting:GetSunDirection().Y
  end
  local function latOk(lat, probe)
    if not probe and latSeen[lat] ~= nil then return latSeen[lat] end
    local c0, l0 = Lighting.ClockTime, Lighting.GeographicLatitude
    local ok, res = pcall(function()
      local f = probe or sunY
      local yN, yE, yW = f(12, lat), f(6, lat), f(18, lat)
      if math.abs(yN - yE) < 1e-3 and math.abs(yN - yW) < 1e-3 then return "?" end
      return math.abs(yE) < 0.05 and math.abs(yW) < 0.05
    end)
    if not probe then pcall(function() Lighting.ClockTime, Lighting.GeographicLatitude = c0, l0 end) end
    if not ok then res = "?" end
    if not probe then latSeen[lat] = res end
    return res
  end
  local warned = {}
  local function latWarn(want, why)
    if warned[want] then return end
    warned[want] = true
    warn("[全面大战场] 纬度 " .. tostring(want) .. "°：" .. why .. "，退回 " .. tostring(LL.LAT0)
      .. "°（太阳高一点、影子短一点；昼夜照旧按 6 点日出、18 点日落）。要换纬度改 ReplicatedStorage/LightLooks.lua 的 LAT")
  end
  local function pickLat(want, probe)
    if want == LL.LAT0 then return want end
    if latOk(want, probe) ~= false then return want end   -- true 看过了没问题；"?" 判断不了：照用这张图的纬度
    if not probe then latWarn(want, "6 点、18 点太阳不在地平线上（Roblox 按这个纬度把日出日落挪了）") end
    return LL.LAT0
  end
  G.dnLatPick = pickLat   -- 测试用：pickLat(想要的纬度, 假的太阳（钟点, 纬度）→ 太阳方向的 Y)

  -- 换一套（换图、在训练场和战场之间瞬移）：纬度、全局风跟着换。风只在这时写一次——暴风雨（Warfx.lua）在它的基础上往大了插：
  --   基数放在 G.windBase，暴风雨里换图、换区块时 Warfx 跟着重新取（原来只在暴风雨开始那一下记一次 GlobalWind：新的风被旧基数插出来的值盖掉）
  local lat = LL.LAT0
  local sunFlip, stageN = {}, 0   -- 大厅的布景：太阳在哪一边看过没有（true 换到另一边的钟点）；换过来以后更新了几次
  local function applyLook(key)
    look = key
    stageN = 0
    G.lightKey = key   -- 云量也按镜头所在的区域切换
    lat = pickLat(LL.LAT[key] or LL.LAT0)
    local w = LL.WIND[key]
    if w then
      G.windBase = w
      pcall(function() workspace.GlobalWind = w end)
    end
    pcall(function()
      local sky = Lighting:FindFirstChildOfClass("Sky")
      if sky then LL.setSky(sky, key) end
    end)
  end
  -- 钟点自己走到 6 点、18 点（日出、日落）时看一眼太阳：进图时判断不了的（"?"）在这儿补上。在写这一次的钟点之前读——
  --   ClockTime 还是上一次更新写的（隔了好几帧）；离地平线超过 4°（sin ≈ 0.07）就退回 23 度（一局只换这一次，打提示）。
  --   11-27 复核：每局开局拨回 8 点，18 点要到开局后二十六七分钟才到——真按纬度挪了日落的话，17～18 点黄昏那套光照已经照在还挂得老高的太阳上，
  --   18 点一判纬度一换，太阳在日落这个最显眼的时候跳一下。所以 17 点（还有 7 点）先看一眼：「6 点升 18 点落」的太阳（不管纬度怎么歪）
  --   离落山一小时最多 15° 高、也不会已经落下去；读到高过 20° 或者低过 −2°（按季节走的夏天 48° 那里约 27°）就早一个钟头退回，
  --   黄昏那套还没怎么上来（权重 0.14）。在这个范围里不算数（判不准），照旧等 6 点 / 18 点那一眼
  local function watchSun()
    if lat == LL.LAT0 or latSeen[lat] ~= "?" then return end
    local c = Lighting.ClockTime
    local horizon = math.abs(c - 6) <= 0.05 or math.abs(c - 18) <= 0.05
    local hourOff = math.abs(c - 7) <= 0.05 or math.abs(c - 17) <= 0.05
    if not horizon and not hourOff then return end
    if math.abs(Lighting.GeographicLatitude - lat) > 1e-3 then return end
    local ok, y = pcall(function() return Lighting:GetSunDirection().Y end)
    if not ok or type(y) ~= "number" then return end
    if horizon then
      if math.abs(y) <= 0.07 then
        latSeen[lat] = true
        return
      end
    elseif y <= 0.342 and y >= -0.035 then   -- sin 20°、sin −2°
      return
    end
    latSeen[lat] = false
    latWarn(lat, string.format("%.2f 点太阳离地平线 %.0f°（Roblox 按这个纬度把日出日落挪了）", c, math.deg(math.asin(math.clamp(y, -1, 1)))))
    lat = LL.LAT0
  end

  -- Roblox 画质 1～3 档、游戏低档、手机自动档不做泛光和远景模糊。运行中调整也立即更新。
  local lowGfx = false
  pcall(function()
    local cfg = UserSettings():GetService("UserGameSettings")
    local function readQuality()
      local n = tonumber(string.match(tostring(cfg.SavedQualityLevel), "(%d+)$"))
      lowGfx = n ~= nil and n > 0 and n <= 3
    end
    readQuality()
    cfg:GetPropertyChangedSignal("SavedQualityLevel"):Connect(readQuality)
  end)
  local function reducePostEffects()
    return lowGfx or (G.perfK or 1) < 0.7 or (G.mobile and (G.gfx == nil or G.gfx == "auto"))
  end

  ---------------------------------------------------------------- 每 0.1 秒更新一次
  local EASE = 0.8   -- 钟点跳了（每局开局拨回早上、PvE 关卡、测试拨钟）：混合权重按这个时间常数缓过去（秒）；平常钟点走得慢，只落后一点点
  local vk, vw, vt, eased = 0, 0, 0, false   -- 缓过的 dayK、黄昏权重、太阳颜色的黄昏权重
  local wasTd = false   -- 上一次是不是按试驾的白天画的
  local cur = {}   -- 混合好的这一套（复用的表）
  local acc = 1
  -- 镜子里的太阳（用户 12-19 截图：朝着太阳开镜，整个镜子一片淡黄，沙丘和车都看不见）：天上那张太阳贴图默认有 21° 宽（真太阳半度），
  --   开镜把视场收到十来度，太阳那片光就糊满了镜子。平时改成 11°；眼睛贴在镜子上时按视场再缩，光束关掉、泛光和太阳周围的光压到三成
  local SUN_DEG = 11
  local optic = false
  -- 眼睛适应亮处（12-28，只在用距离雾的沙漠图）：低太阳正对着镜头时整个画面压暗一点、背着太阳时提一点点，三分之一秒缓过去——
  --   迎着太阳冲锋和背着太阳守，看着是两种光
  local eyeEv = 0
  local heatOn = false   -- 眼前是不是热像（烟换个样子：WreckFx.lua）
  local function step(dt)
    acc += dt
    if acc < 0.1 then return end   -- 一秒十次就够顺
    local h = math.min(acc, 1)
    acc = 0
    clock = DC.clock()   -- 锁定晚上（lockNight）、PvE 钉住的钟点（DayFix）、跨局走的（DayT0）、训练场服务器的白天都在 DayClock 里
    -- 别的服务器上试驾：自己的画面换成训练场的白天（见上面 testDay；还在机库里等车出来的那一下不换，镜头跟着人到了车边才换）
    local td = testDay() and not inLobby()
    if td then clock = DC.RANGE_CLOCK or 11 end
    local alt = DC.sunAlt(clock)   -- 太阳高度（−1 半夜 ～ 1 正午）
    dayK = DC.dayK(clock)
    local tw, twT = LL.twW(alt), LL.twTop(alt)
    local cam = workspace.CurrentCamera
    local key = LL.keyFor(Map, cam and cam.CFrame.Position)
    if key ~= look then
      applyLook(key)
      eased = false   -- 换图、换区块是瞬移过去的：光照直接到位
    end
    if td ~= wasTd then   -- 试驾开始 / 回机库也是镜头瞬移过去的：光照直接到位，不在画面上慢慢亮起来
      wasTd = td
      eased = false
    end
    watchSun()
    -- 大厅的三处布景钉着自己的钟点。光从右边那排窗（+X）照进来才对：隔几次更新读一眼太阳，要是在另一边就换成下午对称的钟点
    local sc = LL.CLOCK and LL.CLOCK[key]
    if sc then
      stageN += 1
      local side = LL.SUN_X and LL.SUN_X[key]
      if side and sunFlip[key] == nil and stageN >= 5 then
        local d = G.sunDirNow and G.sunDirNow()
        if d then sunFlip[key] = d.X * side < 0.05 else sunFlip[key] = false end
      end
      if sunFlip[key] then sc = 24 - sc end
    end
    stageClock = sc
    if eased then
      local a = 1 - math.exp(-h / EASE)
      vk += (dayK - vk) * a
      vw += (tw - vw) * a
      vt += (twT - vt) * a
      if math.abs(dayK - vk) < 2e-3 then vk = dayK end
      if math.abs(tw - vw) < 2e-3 then vw = tw end
      if math.abs(twT - vt) < 2e-3 then vt = twT end
    else
      vk, vw, vt, eased = dayK, tw, twT, true
    end
    local v = LL.at(key, vk, vw, vt, clock < 12, cur)   -- 上午用清晨那份、下午用黄昏那份
    -- 开飞机飞得越高大气越淡、雾越远（用户：飞机视野有点近）
    local hk = (G.fly and cam) and smooth(150, 1800, cam.CFrame.Position.Y) or 0
    -- 夜视仪、热成像（G.nvLight），坦克瞄准镜、车里观瞄设备的夜视档（G.sightNv / G.opticNv：原来开着瞄准镜时夜视仪让出画面、增亮也跟着撤了，镜里的夜视档一片墨绿）
    local nv = G.nvLight == true or G.sightNv == true or G.opticNv == true
    local nk = 1 - vk
    local wk = (not sc and G.weather) and G.weather.k or 0   -- 暴风雨（Warfx.lua）：雾变近、大气变浑（大厅里不管战场的天气）
    -- 飞机吊舱的热成像（白热 / 黑热，Fly.lua eoApply 写 G.podIr）：12-02 用户「处理敌载具 路面就用灰色吧 这样看得清」——
    --   太阳压到很弱、环境光换成中性灰、天光反照 / 反光 / 光束关掉：地面整片均匀的灰（沙丘向阳背阴的明暗压平），
    --   车辆的白热高亮（Fly 的 EoHeat，不吃光照）在灰底上跳出来；曝光往下压，地面落在中灰（黑热的地面亮一点）
    local fl1 = G.fly
    local ir = (fl1 ~= nil and fl1.eo == true) and G.podIr or nil
    local sir = (not ir and (key == "hoggar" or key == "range")) and (G.sightIr or G.opticIr) or nil
    local heat = ir or G.sightIr or G.opticIr or nil
    if (heat or heatOn) and G.thermalSmoke then
      heatOn = heat ~= nil
      pcall(G.thermalSmoke, heat)
    end
    pcall(function()
      -- 太阳 / 月亮的位置分步挪：每格 0.02 小时（游戏里 1.2 分钟，现实里一两秒一格，影子挪 0.3°，看不出跳）——
      --   太阳一动整张阴影图都要重算，原来每 0.1 秒挪一下（用户 11-18「一卡一卡的」；11-25「特别卡」）
      put(Lighting, "ClockTime", math.floor((sc or clock) / 0.02 + 0.5) * 0.02)
      put(Lighting, "GeographicLatitude", lat)
      local amb, oamb, exp, bright, diff = v.amb, v.oamb, v.exp, v.bright, v.diff
      if nv then   -- 夜视：本地增亮（白天只亮一点点；沙漠、雪地少加，见 nvEv）；月光、天光反照补回改之前的（NV_BRIGHT）
        exp += nvEv() * nk + 0.25 * vk
        amb, oamb = lc(amb, RGB(52, 60, 56), nk), lc(oamb, RGB(96, 110, 100), nk)
        bright = bright + (NV_BRIGHT - bright) * nk
        diff = diff + (NV_DIFF - diff) * nk
      end
      do
        local want = 0
        if LL.LEGACY_FOG and LL.LEGACY_FOG[key] and not sc and cam and not optic and not nv and not ir and not sir and vk > 0.5 then
          local d = G.sunDirNow and G.sunDirNow()
          local c = d and d:Dot(cam.CFrame.LookVector) or 0
          want = -0.2 * smooth(0.7, 0.985, c) + 0.05 * smooth(0.1, 0.9, -c)
        end
        eyeEv += (want - eyeEv) * (1 - math.exp(-h / 0.35))
        if math.abs(want - eyeEv) < 0.004 then eyeEv = want end
        exp += eyeEv
      end
      put(Lighting, "Brightness", bright)
      -- 照明弹（Warfx.lua 的 G.illum）：附近有照明弹在烧，整片地亮起来——环境光往暖白抬、曝光加一点，跟着它一闪一闪
      local il = G.illum and G.illum.k or 0
      if il > 0.01 then
        local kk = math.min(il, 1)
        oamb = lc(oamb, RGB(176, 166, 148), 0.55 * kk)
        amb = lc(amb, RGB(84, 78, 70), 0.45 * kk)
        exp += 0.3 * il
      end
      if ir then
        bright, diff = 0.4, 0
        amb, oamb = RGB(90, 90, 90), RGB(128, 128, 128)
        exp = (ir == "bhot") and -0.2 or -0.5
        put(Lighting, "Brightness", bright)
      end
      -- 坦克的热像镜（Drive.lua 的 G.sightIr、车里的热像 Interior.lua 的 G.opticIr）：同一个道理（用户 12-02「处理敌载具 路面就用灰色吧 这样看得清」）。
      --   12-27 起阿哈加尔、训练场的太阳压低了，热像里沙丘向阳背阴差得太多、背阴一片黑：太阳压弱、天光拉满——地面整片灰，车照旧跳出来。
      --   按真机量出来的曝光规律配（LightLooks.HOGGAR.day）：白热里迎光 / 平地 / 背光约 92 / 78 / 64，黑热约 176 / 166 / 156
      if sir then
        bright, diff = 1.1, 0.8
        amb, oamb = RGB(90, 90, 90), RGB(255, 255, 255)
        exp = (sir == "bhot") and -0.9 or 0.3
        put(Lighting, "Brightness", bright)
      end
      put(Lighting, "Ambient", amb)
      put(Lighting, "OutdoorAmbient", oamb)
      put(Lighting, "ExposureCompensation", exp)
      put(Lighting, "ColorShift_Top", v.top)
      put(Lighting, "ColorShift_Bottom", v.bot)
      put(Lighting, "EnvironmentDiffuseScale", diff)
      put(Lighting, "EnvironmentSpecularScale", (ir or sir) and 0 or v.spec)
      -- 影子：白天收紧（边缘清楚又不抖）、黄昏软一点、夜里（月光、灯光）更软
      put(Lighting, "ShadowSoftness", v.shadow)
      -- 距离雾（LightLooks 的 fogc / fogs / foge）：有 Atmosphere 在时 Roblox 按大气算远处，这个基本不起作用；
      --   阿哈加尔（LL.LEGACY_FOG）把 Atmosphere 拿掉、就靠它——飞得高雾推远一点、暴风雨拉近
      --   12-27：地面上一套（厚，近景远景一层层分开），飞起来越高越接近另一套（A：看得远、颜色统一）；热像看得透霾，用飞起来那一套
      local fl0 = G.fly
      local podK = (fl0 ~= nil and fl0.eo == true) and 1 or 0
      local fogA = (ir or sir or podK == 1) and 1 or hk   -- 吊舱画面照旧（12-02「吊舱在白天看东西发白」）
      local fogC = (v.fogc or v.acol):Lerp(v.fogcA or v.fogc or v.acol, fogA)
      local fog0, fog1 = v.fogs or 900, v.foge or 100000
      fog0, fog1 = fog0 + ((v.fogsA or fog0) - fog0) * fogA, fog1 + ((v.fogeA or fog1) - fog1) * fogA
      put(Lighting, "FogColor", ir and RGB(128, 128, 128) or sir and RGB(172, 172, 172) or fogC)
      --   天上那层尘、太阳的光（HazeBand.lua）跟它一起给：飞起来越高越淡，热像、机库布景里没有
      G.hazeNow = { col = (LL.LEGACY_FOG and LL.LEGACY_FOG[key]) and fogC or v.acol, k = (LL.LEGACY_FOG and LL.LEGACY_FOG[key] and not LL.stageOf(Map, cam and cam.CFrame.Position) and not ir and not sir) and (1 - 0.45 * hk) * (1 - wk) * (1 - 0.7 * podK) or 0, day = vk,
        veil = v.veil, veilK = v.veilK * (1 - 0.7 * hk), bandUp = v.bandUp, bandK = v.bandK, glow = v.glow, glowK = v.glowK, optic = optic }
      G.cloudNow = v   -- 云的颜色、盖多少（Warfx.lua）
      -- 吊舱（光电）画面看的是几公里外，透过霾看得清（12-02 用户「吊舱在白天看东西发白」：阿哈加尔的距离雾在吊舱里把目标一片刷白）——雾推远
      put(Lighting, "FogStart", fog0 * (1 + 3 * podK))
      put(Lighting, "FogEnd", fog1 * (1 - 0.7 * wk) * (1 + 1.5 * podK))
    end)
    pcall(function()
      -- 阿哈加尔用距离雾，暂存本机的大气，换区时复用。
      local legacy = LL.LEGACY_FOG and LL.LEGACY_FOG[key] == true
      local atm = Lighting:FindFirstChildOfClass("Atmosphere")
      if legacy then
        if atm then
          atmKept = atm
          atm.Parent = nil
        end
        G.fogLegacy = true
        return
      end
      G.fogLegacy = false
      -- 阿哈加尔开服时不再下发大气。首次到训练场时本地创建，来回切换复用同一份。
      atm = atm or atmKept or Instance.new("Atmosphere")
      local dens = v.dens * (1 - 0.5 * hk)
      if nv then dens = math.max(0.035, dens * 0.6) end
      -- 热像看得透霾、天和远处的地是一片中性的灰；吊舱白天的画面看的是几公里外，霾收到三成多（用户 12-02「吊舱在白天看东西发白」）
      local fl0 = G.fly
      local th = ir or sir
      local see = th and 0.3 or ((fl0 ~= nil and fl0.eo == true) and 0.36 or 1)
      put(atm, "Density", (dens + 0.12 * wk) * see)
      put(atm, "Offset", v.off)
      put(atm, "Color", th and RGB(150, 150, 150) or v.acol)
      put(atm, "Decay", th and RGB(120, 120, 120) or v.adec)
      put(atm, "Glare", th and 0 or v.glare * (optic and 0.3 or 1))
      put(atm, "Haze", (v.haze * (1 - 0.5 * hk) + 1.2 * wk) * see)
      if not atm.Parent then atm.Parent = Lighting end
    end)
    pcall(function()
      local bloom = Lighting:FindFirstChild("NightBloom")
      if bloom then
        local on = not reducePostEffects()
        if bloom.Enabled ~= on then bloom.Enabled = on end
        put(bloom, "Intensity", v.bloomI * (optic and 0.3 or 1))
        put(bloom, "Threshold", v.bloomT + (optic and 0.3 or 0))
        put(bloom, "Size", v.bloomS)
      end
      local cc = Lighting:FindFirstChild("NightGrade")
      if cc then
        put(cc, "Brightness", v.ccB)
        put(cc, "Contrast", v.ccC)
        put(cc, "Saturation", v.ccS)
        put(cc, "TintColor", v.ccTint)
      end
      -- 太阳光束（对着太阳看时从云边、车边、山脊透出来的光）：太阳在天上才有，黄昏最明显；夜里是 0——整个关掉，省一遍后期；
      --   开着夜视只留三成；机器跟不上（自动画质降下来）、手机 / 低画质也关
      local rays = Lighting:FindFirstChild("SunShafts")
      if rays then
        local ri = v.rays * (nv and 0.3 or 1) * ((ir or sir) and 0 or 1)
        local on = ri > 0.004 and not optic and not reducePostEffects() and not G.mobile
        if rays.Enabled ~= on then rays.Enabled = on end
        if on then
          put(rays, "Intensity", ri)
          put(rays, "Spread", v.raysSpread)
        end
      end
    end)
  end
  -- 太阳光束（客户端自己的后期效果：每个人本地加，服务器的 Lighting 里没有）
  pcall(function()
    if not Lighting:FindFirstChild("SunShafts") then
      local r = Instance.new("SunRaysEffect")
      r.Name = "SunShafts"
      r.Intensity, r.Spread = 0, 0.6
      r.Enabled = false
      r.Parent = Lighting
    end
  end)
  G.stepDayNight = step
  step(1)
  -- 开主炮那一下（12-28）：炮口的火光把眼前打亮一瞬，七分之一秒退掉。单独一层调色，平时关着（不多画一遍后期）；连发的机炮不闪（Drive.lua 只给主炮叫）
  do
    local cc = Instance.new("ColorCorrectionEffect")
    cc.Name, cc.Enabled = "FirePulse", false
    cc.Parent = Lighting
    local k0, t0 = 0, 0
    function G.lightPulse(k)
      if reducePostEffects() or (G.podIr or G.nvLight == true) then return end
      k0, t0 = math.clamp(k or 1, 0, 1.4), os.clock()
      cc.Enabled = true
    end
    G.frameConn("FirePulse", function()
      if not cc.Enabled then return end
      local u = (os.clock() - t0) / 0.15
      if u >= 1 then cc.Enabled = false return end
      local a = k0 * (1 - u) * (1 - u)
      cc.Brightness, cc.Contrast, cc.TintColor = 0.11 * a, 0.08 * a, RGB(255, 255, 255):Lerp(RGB(255, 232, 200), math.min(1, a))
    end)
    G.firePulse = cc   -- 测试用
  end
  -- 太阳现在在哪（世界方向）：红外导引头会咬太阳（Fly.lua）；隔一会儿报给服务器——飞行中的红外弹也会被它引走（Air.lua irDistract；
  --   服务器不渲染，自己的 Lighting 不跟钟点走）。每两秒看一眼，方向转了 0.3° 以上、或者隔了 30 秒才报
  function G.sunDirNow()
    local ok, d = pcall(function() return Lighting:GetSunDirection() end)
    if not ok or typeof(d) ~= "Vector3" or d.Magnitude < 0.5 then return nil end
    return d.Unit
  end
  local sunSent, sunSentT, sunChkT = nil, -1e9, -1e9
  G.frameConn("SunReport", function()
    local t = os.clock()
    if t - sunChkT < 2 then return end
    sunChkT = t
    if stageClock then return end   -- 在机库、主菜单里：画面上的太阳钉着自己的钟点，不是战场的
    local d = G.sunDirNow()
    if not d or not (G.R and G.R.Act) then return end
    if sunSent and t - sunSentT < 30 and sunSent:Dot(d) > 0.99998 then return end
    sunSent, sunSentT = d, t
    pcall(function() G.R.Act:FireServer("sunDir", d) end)
  end)
  -- 测试用：现在用的哪一套、纬度、风、混合好的数、缓过的权重
  G.lightLook = function() return { key = look, lat = lat, wind = LL.WIND[look], v = cur, vk = vk, vw = vw, vt = vt } end

  -- 远处模糊（景深，用户 11-22：「视野给我改成无限远好了，然后远处模糊这样」）：近处清楚、越远越糊（Roblox 景深的对焦距离、清楚范围最多 200 + 50 格）；
  --   要看清远处的时候关掉：步兵开镜 / 举枪瞄准、望远镜、坦克瞄准镜、车里的观瞄设备、飞机光电吊舱、阵亡镜头（它自己有景深）；画面卡（自动画质低）也关
  local far = Instance.new("DepthOfFieldEffect")
  far.Name = "FarBlur"
  far.FocusDistance, far.InFocusRadius, far.NearIntensity, far.FarIntensity = 200, 50, 0, 0.026
  far.Enabled = false
  far.Parent = Lighting
  G.farBlur = far   -- 测试用
  local skyObj = nil
  G.frameConn("FarBlur", function()
    local dr, fl = G.drive, G.fly
    -- 眼睛在不在镜子上（步兵开镜、炮长镜、车长望远镜、车里的观瞄设备）：太阳跟着缩
    local op = G.scopeOn == true or G.interiorOptic ~= nil or (dr ~= nil and (dr.sight == true or dr.binoc == true))
    if op ~= optic then
      optic = op
      acc = 1
      step(0)
    end
    if not (skyObj and skyObj.Parent) then skyObj = Lighting:FindFirstChildOfClass("Sky") end
    if skyObj then
      local c0 = op and workspace.CurrentCamera or nil
      local want = c0 and math.clamp(c0.FieldOfView * 0.16, 0.7, SUN_DEG) or SUN_DEG
      local now = skyObj.SunAngularSize
      if now > want * 1.3 or now < want / 1.3 or (not op and now ~= want) then skyObj.SunAngularSize = want end   -- 换一档才写：天空的属性一写就重算一遍反光
    end
    local sharp = op or G.fpsAiming == true or (dr ~= nil and (dr.eo or dr.arty))
      or (fl ~= nil and fl.eo == true) or (G.killcamOn ~= nil and G.killcamOn()) or (G.perfK or 1) < 0.7
    -- 阿哈加尔的山脊已经有距离雾分层，减轻正常视角的模糊，低档和手机自动档省掉整屏景深。
    local want = not sharp and not reducePostEffects()
    -- 12-27 晚用户「瞄准镜…还有远近景画面立体感」：高倍镜对焦在远处，车前五十米以内的沙、草、自己的炮口是虚的；目标和它后面都清楚
    --   （Roblox 的景深对焦最远 200 + 50 格，正好只虚近处）。热像、夜视的屏幕没有这回事；画面卡时不开
    local lens = dr ~= nil and (dr.binoc == true or (dr.sight == true and (dr.mode or 1) == 1)) and not reducePostEffects() and (G.perfK or 1) >= 0.7
    local near = lens and ((dr.binoc == true) and 0.42 or 0.62) or 0
    if far.NearIntensity ~= near then far.NearIntensity = near end
    if lens then
      if far.FocusDistance ~= 200 then far.FocusDistance, far.InFocusRadius = 200, 50 end
      if far.FarIntensity ~= 0 then far.FarIntensity = 0 end
      if not far.Enabled then far.Enabled = true end
      return
    end
    local base = (look == "hoggar") and (fl and 0.015 or 0.026) or (fl and 0.035 or 0.06)
    -- 按住 X 看自己的车（XrayOwn 的 G.xrayFocus，11-28）：对焦到车上、远处虚掉一些，部件跳出来；松手渐渐回到平时的远处微糊
    local xr = G.xrayFocus
    if xr and xr.k > 0 and want then
      if not far.Enabled then far.Enabled = true end
      far.FocusDistance, far.InFocusRadius = xr.dist, xr.rad
      far.FarIntensity = base + (0.42 - base) * xr.k
      return
    end
    -- 机库、停机坪：对焦在车上，背后的墙、门外虚一点（HangarStage.lens）
    local hs = G.hangarStage
    if hs and hs.lens then
      local d, r, k = hs.lens()
      if d then
        if far.Enabled ~= want then far.Enabled = want end
        if math.abs(far.FocusDistance - d) > 0.2 then far.FocusDistance = d end
        if far.InFocusRadius ~= r then far.InFocusRadius = r end
        if math.abs(far.FarIntensity - k) > 0.001 then far.FarIntensity = k end
        return
      end
    end
    if far.FocusDistance ~= 200 then far.FocusDistance, far.InFocusRadius = 200, 50 end
    if far.Enabled ~= want then far.Enabled = want end
    if want and math.abs(far.FarIntensity - base) > 0.001 then far.FarIntensity = base end
  end)
end

return DayNight

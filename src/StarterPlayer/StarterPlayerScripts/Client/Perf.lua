--!optimize 2
-- 全面大战场（客户端）——性能面板（F7）与自动画质多管的几样（用户 11-19：游戏非常卡顿）
--   F7 或反引号键 ` 开关（开着挂炸弹的飞机时 F7 是轰炸瞄准镜，用 Ctrl + F7 或 `）：左边一块小面板，每半秒刷新——帧率（平均、这半秒里最慢的一帧）、自动画质档位 G.perfK、
--     客户端每个模块每帧用掉多少毫秒（init.client.lua 的逐帧步骤、各模块自己用 G.frameConn 连的逐帧回调）、
--     引擎的统计（Stats：实例、零件、会动的零件、物理每步、内存、网络收发，读得到的话还有渲染的 CPU / GPU 时间）、
--     载具这一帧摆了多少零件、地图光晕亮着几个——截图发过来就知道卡在哪
--   地形草叶一直关着（用户 11-21：直接把草删掉；原来自动画质按 G.perfK 开关它）；夜视的模糊在 Night.lua 按 perfK 关
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")

local Perf = {}

function Perf.init(G)
  local me = Players.LocalPlayer
  local okS, Stats = pcall(function() return game:GetService("Stats") end)
  if not okS then Stats = nil end
  local zh = G.isZh()   -- 多语言（11-28）：中文（简 / 繁）
  local function L(a, b) return G.L(a, b) end   -- 多语言（11-28）
  -- 模块名 → 面板上的名字
  local NAMES = {
    drive = L("开车", "drive"), fly = L("飞机", "fly"), sail = L("开船", "sail"), view = L("实体画面", "view"), play = L("步兵操作", "play"),
    fx = L("特效", "fx"), forts = L("工事", "forts"), gunner = L("炮位", "gunner"), ui = L("界面", "ui"), map = L("地图", "map"),
    operation = L("战役", "operation"), hud = L("战场界面", "hud"), scenery = L("景物", "scenery"), chute = L("伞", "chute"),
    tablet = L("平板", "tablet"), tacpad = L("战术平板", "tacpad"), menu = L("菜单", "menu"), coach = L("指导", "coach"),
    daynight = L("昼夜", "daynight"), airfx = L("机动云雾", "airfx"), mslcam = L("导弹小窗", "mslcam"),
    farTerrain = L("远处地形", "farTerrain"), pebbles = L("碎石", "pebbles"), duneTiles = L("沙丘网格", "duneTiles"), bigRocks = L("大石头", "bigRocks"),
    vermilion = L("雪谷的树石", "vermilion"), mistfall = L("河谷的草木", "mistfall"),
  }

  local gui = Instance.new("ScreenGui")
  gui.Name = "PerfPanel"
  gui.ResetOnSpawn = false
  gui.IgnoreGuiInset = true
  gui.DisplayOrder = 60
  gui.Enabled = false
  gui.Parent = me:WaitForChild("PlayerGui")
  -- 地形没烘焙时屏幕上方一行（12-02 用户「目前非常非常卡」「开飞机我会看见地图区块没加载出来」）：游戏文件里没烘焙地形，
  --   服务器开服以后边玩边写战场的体素（十来分钟，Studio 里服务器、客户端在同一台电脑上，一直卡；没写到的地方先用远处地形垫着）。
  --   写着的时候一直留着、带进度（workspace 属性 TerrainBusy / TerrainPct：Main/World.lua），写完收掉
  do
    local RunS = game:GetService("RunService")
    local studio = false
    pcall(function() studio = RunS:IsStudio() end)
    local ng, nl = nil, nil
    local function noteText(pct)
      local p = (type(pct) == "number") and (" " .. math.floor(pct) .. "%") or ""
      -- 12-02：Roblox 写地形慢得离谱（服务器读到 Terrain.SmoothVoxelsUpgraded 开着，或者开服前写起伏块平均一块超过 1.5 秒）——先说这个，
      --   它一开着，下面那些都没用（写地形慢几千倍，服务器一帧要几百毫秒）
      local svu, slow = workspace:GetAttribute("TerrainSVU") == true, workspace:GetAttribute("TerrainSlowMs")
      if studio and (svu or type(slow) == "number") then
        return L("Roblox 写地形慢得不正常" .. ((type(slow) == "number") and ("（一块 " .. slow .. " 毫秒）") or "") .. p
          .. "：多半是 Workspace → Terrain 的 SmoothVoxelsUpgraded 开着（Roblox 没做完的功能，开着写地形慢几千倍）。"
          .. "停止游戏 → 资源管理器里选中 Workspace 下面的 Terrain → 属性里取消勾选 SmoothVoxelsUpgraded → ⌘S 保存 → 再点「开始」",
          "Roblox is writing terrain abnormally slowly" .. ((type(slow) == "number") and (" (" .. slow .. " ms per chunk)") or "") .. p
          .. ": Workspace → Terrain → SmoothVoxelsUpgraded is probably on (unfinished Roblox feature, thousands of times slower). "
          .. "Stop, select Terrain under Workspace, untick SmoothVoxelsUpgraded in Properties, press Cmd+S, then Play.")
      end
      if studio then
        return L("这个游戏文件的地形没烘焙：服务器正在边玩边写战场地形" .. p .. "，写完以前会卡、远处的地面先用替身垫着。"
          .. "根治：装着「全面大战场」插件的 Studio 打开游戏文件会自动烘焙——等画面上方写「烘焙完了」，按 ⌘S 保存，再点「开始」（之后每次开始都不用再写）",
          "Terrain is not baked in this place file: the server is generating the battlefield while you play" .. p .. " — expect lag until it finishes. "
          .. "Fix: with the plugin installed, opening the file bakes it automatically; wait for the banner to say it is done, press Cmd+S, then Play.")
      end
      return L("战场地形生成中" .. p, "Generating battlefield terrain" .. p)
    end
    -- 12-04 用户「文字太尴尬了」：屏幕上只留一行短的「战场地形生成中 25%」；Studio 里那两大段怎么根治的说明只进输出窗口（一次）
    local warned = false
    local function shortText(pct)   -- 12-06「ai感强」：再短一点，像游戏里的加载提示
      local p = (type(pct) == "number") and (" " .. math.floor(pct) .. "%") or ""
      return L("地形载入", "Loading terrain") .. p
    end
    task.spawn(function()
      while true do
        local busy = workspace:GetAttribute("TerrainBusy") == true
        if busy and not ng then
          ng = Instance.new("ScreenGui")
          ng.Name = "TerrainNote"
          ng.ResetOnSpawn = false
          ng.IgnoreGuiInset = true
          ng.DisplayOrder = 3
          nl = Instance.new("TextLabel")
          -- 左上角菜单键右边一小行（原来在屏幕上方正中，压着顶栏下面的东西；右下角是小地图）
          nl.AnchorPoint = Vector2.new(1, 0)
          nl.Position = UDim2.new(1, -262, 0, 6)   -- 屏幕顶上靠右、让开右上角的小地图：左上角是档位 / 转速（坦克）、飞行参数表（飞机）、机库的顶栏和资料面板，都不压
          nl.Size = UDim2.fromOffset(200, 18)
          nl.BackgroundTransparency = 1   -- 12-04：只是一行灰白小字（原来深色底 + 琥珀字的一块牌子）
          nl.TextColor3 = Color3.fromRGB(190, 196, 198)
          nl.TextStrokeTransparency = 0.5
          nl.TextXAlignment = Enum.TextXAlignment.Right
          nl.Font = Enum.Font.Roboto
          nl.TextSize = 12
          nl.TextWrapped = true
          nl.Parent = ng
          ng.Parent = me:WaitForChild("PlayerGui")
        end
        if busy and nl then
          if studio and not warned then
            warned = true
            warn("[全面大战场] " .. noteText(nil))
          end
          -- 机库在地图名下面显示。窄屏顶上已经有比分条，全屏页面也不叠加这行字。
          local vp = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize
          ng.Enabled = vp ~= nil and vp.X >= 1180 and not G.mobile and G.S ~= nil and G.S.alive == true
            and G.S.phase ~= "end" and not G.preload and not (G.menuOpen and G.menuOpen())
            and not G.uiHidden   -- U 藏了界面（拍片）：这行字每秒自己重开一次，原来藏不住（12-19 测 F-117A 座舱时碰上）
          local t = shortText(workspace:GetAttribute("TerrainPct"))
          if nl.Text ~= t then nl.Text = t end
        elseif not busy and ng then
          ng:Destroy()
          ng, nl = nil, nil
        end
        task.wait(1)
      end
    end)
  end
  local box = Instance.new("TextLabel")
  box.Name = "Stats"
  box.Size = UDim2.fromOffset(360, 300)
  box.Position = UDim2.fromOffset(12, 140)
  box.BackgroundColor3 = Color3.new(0, 0, 0)
  box.BackgroundTransparency = 0.35
  box.BorderSizePixel = 0
  box.Font = Enum.Font.RobotoMono
  box.TextSize = 13
  box.TextColor3 = Color3.fromRGB(224, 232, 236)
  box.TextXAlignment = Enum.TextXAlignment.Left
  box.TextYAlignment = Enum.TextYAlignment.Top
  box.TextWrapped = true
  box.Text = ""
  box.Parent = gui
  local pad = Instance.new("UIPadding")
  pad.PaddingLeft, pad.PaddingTop, pad.PaddingRight = UDim.new(0, 8), UDim.new(0, 6), UDim.new(0, 8)
  pad.Parent = box
  G.perfPanel = gui   -- 测试用

  UIS.InputBegan:Connect(function(input, gp)
    -- 开着挂炸弹的飞机：F7 是战雷的轰炸瞄准镜（Fly.lua），这时 Ctrl + F7 开性能面板
    -- 反引号键（` ，1 左边那个；12-02：Mac 上 F7 要按着 Fn，用户截图性能面板不方便）也开关这块面板
    if not UIS:GetFocusedTextBox() and (input.KeyCode == Enum.KeyCode.Backquote or (input.KeyCode == Enum.KeyCode.F7 and not (G.flyWantsF7 and G.flyWantsF7()))) then
      gui.Enabled = not gui.Enabled
    end
  end)

  local function stat(k)
    if not Stats then return nil end
    local ok, v = pcall(function() return Stats[k] end)
    return (ok and type(v) == "number") and v or nil
  end
  local function f1(x) return string.format("%.1f", x) end

  -- 地形草叶（用户 11-21：坦克还是半截卡在下面，「你直接把草删掉好了」）：原来这里每半秒设一遍 Terrain.Decoration = false——
  --   Roblox 不许脚本改它（一改就报错，被 pcall 吞了），一直没生效；现在服务器写地形不用 Grass 材质（World.lua 的 writeChunk），草叶长不出来。
  --   原来自动画质卡了关草、流畅了再开也一起去掉了（同样改不了）

  local frames, acc, worst, puts0 = 0, 0, 0, 0
  local sendT = 0   -- 上次报客户端帧长以后过了多久
  local lowT, autoAt = 0, -1e9
  local dumpAt = nil   -- 自动弹出以后什么时候往输出窗口打一份面板
  local studio = false
  pcall(function() studio = RunService:IsStudio() end)
  RunService.RenderStepped:Connect(function(dt)
    frames += 1
    acc += dt or 0
    if (dt or 0) > worst then worst = dt end
    if acc < 0.5 then return end
    local T, n, a, w = G.perfT or {}, frames, acc, worst
    local MX = G.perfMax or {}
    G.perfT = {}
    G.perfMax = {}
    frames, acc, worst = 0, 0, 0
    local puts = G.viewPuts or 0
    local dPuts = puts - puts0
    puts0 = puts
    -- 后台还在写地形（没烘焙）：每秒把客户端每帧多长报给服务器（World.lua cliSlow：Studio 里客户端不到 25 帧，服务器就少写一点——
    --   客户端收到地形要建网格，服务器量不到这份开销）。只在 Studio 里；模拟测试（perfFixed）不报
    if studio and not G.perfFixed and workspace:GetAttribute("TerrainBusy") == true and G.R and G.R.Act then
      sendT += a
      if sendT >= 1 then
        sendT = 0
        local ms = a / math.max(n, 1) * 1000
        pcall(function() G.R.Act:FireServer("cliMs", ms) end)
      end
    end
    -- Studio 里帧率一直低（连着 6 秒不到 30 帧、人在战场上）：面板自己弹出来、说一声（12-01 用户「然后就是游戏现在非常的卡」——
    --   卡在哪要看这块面板上的数：脚本、渲染 CPU / GPU、绘制调用、服务器、后台写地形；Mac 上 F7 还要按 Fn，多半没人去按）。三分钟内不重复弹
    --   12-02 晚用户「把侧面那个统计数据的东西关掉」：不再自己弹（G.perfAutoOn 打开才弹；按 ` 或 F7 照样能开）
    if studio and G.perfAutoOn == true and not gui.Enabled and not G.perfFixed then   -- perfFixed：模拟测试（帧率不是真的）
      local fpsNow = n / math.max(a, 1e-3)
      local cam = workspace.CurrentCamera
      local zn = cam and G.Map and G.Map.Zones and G.Map.Zones.of(cam.CFrame.Position.X, cam.CFrame.Position.Z) or "battle"
      if fpsNow < 30 and zn ~= "lobby" then lowT += a else lowT = 0 end
      if lowT >= 6 and os.clock() - autoAt > 180 then
        autoAt, lowT = os.clock(), 0
        gui.Enabled = true
        G.perfAutoShown = (G.perfAutoShown or 0) + 1   -- 测试用
        if G.toast and G.T then G.toast(G.T("sys.perfAuto"), "info") end
        dumpAt = os.clock() + 1.6   -- 再过一会儿（面板的数填好了）把整块面板往输出窗口打一份：复制文字就能发，不用截图（三分钟最多一次，同弹出）
      end
    end
    if not gui.Enabled and not (G.settingsShown and G.settingsShown()) then return end
    local fps, worstMs = math.floor(n / a + 0.5), math.floor(w * 1000 + 0.5)
    if G.settingsFrameTime then G.settingsFrameTime(fps, worstMs) end
    if not gui.Enabled then return end
    local lines = {}
    lines[#lines + 1] = string.format(L("帧率 %d · 最慢一帧 %d 毫秒 · 画质 %.2f", "FPS %d · worst %d ms · quality %.2f"),
      fps, worstMs, G.perfK or 1)
    -- 脚本：每帧毫秒，大的在前
    local rows, tot = {}, 0
    for k, v in pairs(T) do
      rows[#rows + 1] = { k = NAMES[k] or k, v = v / n * 1000 }
      tot += v / n * 1000
    end
    table.sort(rows, function(x, y) return x.v > y.v end)
    lines[#lines + 1] = string.format(L("脚本 %s 毫秒/帧：", "scripts %s ms/frame:"), f1(tot))
    local part = {}
    for i = 1, math.min(9, #rows) do
      part[#part + 1] = rows[i].k .. " " .. f1(rows[i].v)
      if #part == 3 then
        lines[#lines + 1] = "  " .. table.concat(part, " · ")
        part = {}
      end
    end
    if #part > 0 then lines[#lines + 1] = "  " .. table.concat(part, " · ") end
    -- 尖峰：这半秒里单次最长的三个（一阵一阵卡的时候看这一行；用户 11-25）
    local spikes = {}
    for k, v in pairs(MX) do spikes[#spikes + 1] = { k = NAMES[k] or k, v = v * 1000 } end
    table.sort(spikes, function(x, y) return x.v > y.v end)
    if spikes[1] and spikes[1].v >= 2 then
      local sp = {}
      for i = 1, math.min(3, #spikes) do sp[#sp + 1] = spikes[i].k .. " " .. f1(spikes[i].v) end
      lines[#lines + 1] = L("单次最长 ", "spikes ") .. table.concat(sp, " · ") .. L(" 毫秒", " ms")
    end
    -- 引擎
    local inst, prim, mov, cont = stat("InstanceCount"), stat("PrimitivesCount"), stat("MovingPrimitivesCount"), stat("ContactsCount")
    if inst then
      lines[#lines + 1] = string.format(L("实例 %d · 零件 %d · 会动的 %d · 接触 %d", "instances %d · parts %d · moving %d · contacts %d"),
        inst, prim or 0, mov or 0, cont or 0)
    end
    local phys, hb = stat("PhysicsStepTimeMs"), stat("HeartbeatTimeMs")
    local mem = nil
    if Stats then
      local ok, v = pcall(function() return Stats:GetTotalMemoryUsageMb() end)
      if ok then mem = v end
    end
    if phys or mem then
      lines[#lines + 1] = string.format(L("物理 %s 毫秒 · 心跳 %s 毫秒 · 内存 %d MB", "physics %s ms · heartbeat %s ms · memory %d MB"),
        f1(phys or 0), f1(hb or 0), math.floor(mem or 0))
    end
    -- 内存按类（12-02：用户截图内存 6.4 GB，看不出是地形、贴图还是别的）：最大的五类
    if Stats and mem then
      local TAGS = {
        { "TerrainVoxels", "地形体素", "terrain voxels" }, { "GraphicsTerrain", "地形画面", "terrain gfx" },
        { "GraphicsTexture", "贴图", "textures" }, { "GraphicsMeshParts", "网格", "meshes" }, { "GraphicsParts", "零件画面", "part gfx" },
        { "GraphicsSolidModels", "合体零件", "solid models" }, { "GraphicsSpatialHash", "画面索引", "spatial hash" },
        { "GraphicsParticles", "粒子", "particles" }, { "PhysicsCollision", "碰撞", "collision" }, { "PhysicsParts", "物理零件", "physics parts" },
        { "Instances", "实例", "instances" }, { "LuaHeap", "Lua", "Lua" }, { "Signals", "信号", "signals" }, { "Gui", "界面", "GUI" },
        { "Sounds", "声音", "sounds" }, { "Animation", "动画", "animation" }, { "Navigation", "寻路", "navigation" }, { "Internal", "引擎内部", "internal" },
      }
      local rows = {}
      for _, t in ipairs(TAGS) do
        local ok, v = pcall(function() return Stats:GetMemoryUsageMbForTag(Enum.DeveloperMemoryTag[t[1]]) end)
        if ok and type(v) == "number" and v >= 1 then rows[#rows + 1] = { n = zh and t[2] or t[3], v = v } end
      end
      table.sort(rows, function(a, b) return a.v > b.v end)
      if #rows > 0 then
        local bits = {}
        for i = 1, math.min(6, #rows) do bits[#bits + 1] = string.format("%s %d", rows[i].n, math.floor(rows[i].v + 0.5)) end
        lines[#lines + 1] = L("内存分项（MB）", "memory (MB) ") .. table.concat(bits, " · ")
      end
    end
    local rx, tx = stat("DataReceiveKbps"), stat("DataSendKbps")
    if rx then lines[#lines + 1] = string.format(L("网络 收 %s KB/s · 发 %s KB/s", "network in %s KB/s · out %s KB/s"), f1(rx), f1(tx or 0)) end
    local rc, rg = stat("RenderCPUFrameTime"), stat("RenderGPUFrameTime")
    if rc or rg then
      local function ms(x) return f1((x or 0) < 1 and (x or 0) * 1000 or (x or 0)) end
      lines[#lines + 1] = string.format(L("渲染 CPU %s 毫秒 · GPU %s 毫秒", "render CPU %s ms · GPU %s ms"), ms(rc), ms(rg))
    end
    -- 画了多少（读得到的话）：绘制调用、三角形、影子那一遍的绘制调用——卡在显卡 / 渲染线程时看这一行
    local dc, tri, sdc = stat("SceneDrawcallCount"), stat("SceneTriangleCount"), stat("ShadowsDrawcallCount")
    if dc or tri then
      lines[#lines + 1] = zh and string.format("绘制调用 %d · 三角形 %d 万 · 影子的绘制调用 %d", dc or 0, math.floor((tri or 0) / 10000 + 0.5), sdc or 0)
        or string.format("draw calls %d · triangles %dk · shadow draw calls %d", dc or 0, math.floor((tri or 0) / 1000 + 0.5), sdc or 0)
    end
    -- 画质档位、地形材质是不是新版（12-02 用户「沙漠地图交战区发白」：Studio 的画质「自动」时卡了会降档，16 档以下体素地形的材质画得比零件简单、发白；
    --   地点文件里写的 Use2022Materials 没生效的话是旧版材质，地形的自定义颜色在原贴图上偏，也发白）——截图里看这一行就知道是哪个
    do
      local q, sq, m22 = nil, nil, nil
      pcall(function() q = settings().Rendering.QualityLevel end)
      pcall(function() sq = UserSettings():GetService("UserGameSettings").SavedQualityLevel end)
      pcall(function() m22 = game:GetService("MaterialService").Use2022Materials end)
      local qs = (q ~= nil) and tostring(q):gsub("^Enum%.%w+%.", "") or "?"
      local sqs = (sq ~= nil) and tostring(sq):gsub("^Enum%.%w+%.", "") or "?"
      lines[#lines + 1] = string.format(L("画质 %s（设置 %s）· 地形材质 %s", "quality %s (setting %s) · terrain materials %s"), qs, sqs,
        (m22 == true) and L("2022 新版", "2022") or ((m22 == false) and L("旧版（会发白）", "legacy (washed out)") or "?"))
    end
    -- 服务器（Studio 里和客户端在同一台电脑上）：这一秒平均一帧、最慢一帧多少毫秒；后台是不是还在写地形（没烘焙）
    local sm, sx = workspace:GetAttribute("SrvMs"), workspace:GetAttribute("SrvMax")
    if type(sm) == "number" then
      local bk = workspace:GetAttribute("TerrainBgK")
      lines[#lines + 1] = string.format(L("服务器 %s 毫秒/帧 · 最慢 %d 毫秒%s", "server %s ms/frame · worst %d ms%s"), f1(sm), tonumber(sx) or 0,
        (workspace:GetAttribute("TerrainBusy") == true) and (L(" · 后台在写地形（没烘焙", " · writing terrain (not baked")
          .. ((type(bk) == "number") and string.format(L("，每帧 %d 份", ", %d/frame"), bk) or "") .. L("）", ")")) or "")
    end
    -- 本游戏自己的
    lines[#lines + 1] = string.format(L("载具摆零件 %d/帧 · 光晕亮着 %d/%d", "vehicle parts moved %d/frame · glows %d/%d"),
      math.floor(dPuts / n + 0.5), G.glowLit or 0, G.glowCount and G.glowCount() or 0)
    do   -- 远处地形（阿哈加尔）、流式加载、本机摆的景物
      -- 远处地形的统计要把所有格子数一遍（12-02 测试员的 Script Profiler：面板开着时 27 秒里光这一项 66 毫秒）：两秒数一次
      local fs = nil
      if G.hoggarFarStats then
        local tnow = os.clock()
        if not G.perfFarStatsT or tnow - G.perfFarStatsT > 2 then
          G.perfFarStatsT, G.perfFarStats = tnow, G.hoggarFarStats()
        end
        fs = G.perfFarStats
      end
      local ab = G.voxRayAB and G.voxRayAB()
      if ab and ab.n > 0 then   -- 体素探测两种判法对一对（workspace 属性 VoxRayAB，测试员 12-02 建议）
        lines[#lines + 1] = string.format("vox probe A/B: %d probes, %d differ (%d while writing terrain) · ReadVoxels %.0f µs · ray %.0f µs",
          ab.n, ab.diff, ab.busyDiff, ab.tv / ab.n * 1e6, ab.tr / ab.n * 1e6)
      end
      local ss = G.streamStats and G.streamStats()
      local sc = G.sceneryStats
      local bits = {}
      if fs then
        bits[#bits + 1] = string.format(L("远处地形 %d 块零件（排着 %d 格、最细第 %d 圈）", "far terrain %d parts (queue %d, finest ring %d)"), fs.parts or 0, fs.queue or 0, fs.act or 0)
          -- 12-02：开着流式加载、内存紧了 Roblox 会卸掉送来的地形块（远处地形查出来按真高度垫上）——卸过就写出来，看得出是不是内存在紧
          .. (((fs.lost or 0) > 0) and string.format(L(" · 地形块被卸 %d 次（内存紧）", " · terrain chunks streamed out %d× (low memory)"), fs.lost) or "")
      end
      -- 光滑的沙丘网格、大石头的模型用上没有（12-01 夜：截图里看这两行就知道是没导入、导入不全，还是导入了没生效）
      local dtl = G.duneTiles
      if dtl and G.Map and G.Map.NAME == "hoggar" then
        if dtl.on then
          bits[#bits + 1] = string.format(L("沙丘网格：用上了，摆着 %d 块（排着 %d）%s", "dune meshes: ON, %d placed (queue %d)%s"), dtl.n or 0, dtl.queue or 0,
            (dtl.why and dtl.why ~= "好了") and (" · " .. tostring(dtl.why)) or "")
        else
          bits[#bits + 1] = L("沙丘网格：没用上——", "dune meshes: OFF — ") .. tostring(dtl.why or "?")
        end
        local br, faces = G.bigRocks, G.rockFaces
        if br and br.on then
          local lods = br.lods
          bits[#bits + 1] = L("大石头：", "rocks: ") .. L("模型", "models")
            .. string.format("  H %d / M %d / L %d", lods.H, lods.M, lods.L)
        elseif br and workspace:GetAttribute("HoggarRocks") == "mesh" then
          bits[#bits + 1] = L("大石头：", "rocks: ") .. tostring(br.why or "?")
        end
        if faces and (workspace:GetAttribute("HoggarMissingRocks") or "") ~= "" then
          bits[#bits + 1] = string.format(L("近景砂岩 %d / %d", "Sandstone detail %d / %d"), faces.n, faces.limit)
        end
      end
      if ss then bits[#bits + 1] = string.format(L("流式加载%s · 地图实例 %d · 在淡入 %d", "streaming %s · map instances %d · fading %d"), ss.on and L("开", "on") or L("关", "off"), ss.mapInst or 0, ss.fading or 0) end
      if sc then bits[#bits + 1] = string.format(L("景物 %d 件", "scenery %d"), sc.live or 0) end
      -- 赤桥雪谷本机画的（Client/VermilionView.lua）：一棵棵画着多少、远景块、雪山；模型导入了没有（mesh / prim）
      local vp = G.vpView
      if vp and vp.on then
        bits[#bits + 1] = string.format(L("雪谷：树 %d 棵、岩石 %d 块、远景林块 %d、雪山 %d 块（%s，排着 %d 格）", "valley: %d trees, %d rocks, %d forest tiles, %d mountain tiles (%s, queue %d)"),
          vp.trees or 0, vp.rocks or 0, (vp.tiles or 0) + (vp.far or 0), vp.mount or 0,
          (vp.mode == "mesh") and L("导入的模型", "imported meshes") or ((vp.mode == "prim") and L("没导入：零件拼的", "not imported: primitives") or L("等模型传到", "waiting for meshes")), vp.queue or 0)
      end
      -- 卡的那几帧（一帧超过 G.MAX_DT 秒）：游戏只按 0.1 秒往前走，这里数一共多少帧（12-02：不封顶的话卡一下飞机就挪出去几公里，越卡越挪）
      if (G.longFrames or 0) > 0 then
        bits[#bits + 1] = string.format(L("长帧 %d 次（超过 %d 毫秒的一帧只按 %d 毫秒算）", "long frames %d (a frame over %d ms counts as %d ms)"),
          G.longFrames, math.floor((G.MAX_DT or 0.1) * 1000 + 0.5), math.floor((G.MAX_DT or 0.1) * 1000 + 0.5))
      end
      -- 取地形高度的函数收到过非数的坐标（DuneTile.lua 的 D.bad：现在不报错了，按平均高度答）：几次、头一次是谁传的
      local HT = G.Map and G.Map.HT
      local bad = HT and HT.bad
      if type(bad) == "table" and (bad.n or 0) > 0 then
        local first = tostring(bad.first or "")
        local head, tb = string.match(first, "^(.-) | (.*)$")
        local who = (G.shortTrace and tb) and G.shortTrace((string.gsub(tb, " < ", "\n"))) or ""
        bits[#bits + 1] = string.format(L("坏坐标 %d 次 · 头一次 %s", "bad coords %d · first %s"), bad.n, (head or first) .. ((who ~= "") and (" @ " .. who) or ""))
      end
      for _, b in ipairs(bits) do lines[#lines + 1] = b end
    end
    lines[#lines + 1] = L("按 ` 键（Esc 下面那个）关掉这个面板", "press ` (below Esc) to hide this panel")
    box.Text = table.concat(lines, "\n")
    if dumpAt and os.clock() >= dumpAt then
      dumpAt = nil
      print("[全面大战场] 帧率低，性能面板（自动记一份，可以整段复制发给开发者）：\n" .. box.Text)
      G.perfDumped = (G.perfDumped or 0) + 1   -- 测试用
    end
    box.Size = UDim2.fromOffset(360, 18 + #lines * 16)
  end)
  -- 远处的房子、废车不投影子（11-29，照 Roblox 官方建议、战雷 / 3A 的远景不进阴影贴图；用户「地图不是很精细反而特别卡」）：
  --   服务器给每座建筑打了标签 Bld（World.building）。每秒按镜头距离挑一次：NEAR 以内投、FAR 以外不投，中间那段保持原样（不来回闪）；
  --   只改状态变了的那几座。原本就不投影子的零件（碰撞盒、灯）不动
  do
    local CS = game:GetService("CollectionService")
    local NEAR, FAR = 650, 760
    local reg = {}   -- [model] = { parts = { 零件… }, pos = Vector3, on = bool }
    local function add(m)
      if not m:IsA("Model") or reg[m] then return end
      local parts = {}
      for _, d in ipairs(m:GetDescendants()) do
        if d:IsA("BasePart") and d.CastShadow then table.insert(parts, d) end
      end
      local ok, pv = pcall(function() return m:GetPivot().Position end)
      reg[m] = { parts = parts, pos = ok and pv or Vector3.zero, on = true }
    end
    for _, m in ipairs(CS:GetTagged("Bld")) do add(m) end
    CS:GetInstanceAddedSignal("Bld"):Connect(function(m) task.defer(add, m) end)   -- 串流进来的：等零件都到了再记
    CS:GetInstanceRemovedSignal("Bld"):Connect(function(m) reg[m] = nil end)
    local acc = 0
    G.frameConn("shadowlod", function(dt)
      acc += dt or 0
      if acc < 1 then return end
      acc = 0
      local cam = workspace.CurrentCamera
      if not cam then return end
      local cp = cam.CFrame.Position
      for m, r in pairs(reg) do
        if not m.Parent then reg[m] = nil
        else
          local d = (r.pos - cp).Magnitude
          local want = (d < NEAR) or (r.on and d < FAR)
          if want ~= r.on then
            r.on = want
            for _, bp in ipairs(r.parts) do bp.CastShadow = want end
          end
        end
      end
    end)
    G.shadowLodStats = function()   -- 测试用
      local n, on = 0, 0
      for _, r in pairs(reg) do n += 1 if r.on then on += 1 end end
      return { models = n, on = on }
    end
  end
end

return Perf

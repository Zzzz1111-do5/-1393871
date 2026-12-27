--!native
--!optimize 2
-- Roblox全面大战场（客户端）——特效与音效：曳光、枪口火光、弹着点（钢甲火花、跳弹、土、沙、水）、飞行中的火箭弹 / 导弹 / 手雷（照服务器给的初速本地算弹道）、炮弹落下的呼啸、爆炸、溅水、
--   治疗光圈、修车火花、据点易手、被标记的敌人（头顶红菱形 + 地图红点）、震屏；音效用 Roblox 自带的声音变调（不用上传素材）
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local Fx = {}
-- 航炮、机关炮曳光弹的颜色（12-19 第九十八包：服务器给的 tc，WtDamage.AMMO 的曳光弹各自一种）——放在 Fx.init 外面（init 里的局部变量快到 200 的上限）
local TRC = { r = Color3.fromRGB(255, 72, 48), o = Color3.fromRGB(255, 142, 58), y = Color3.fromRGB(255, 208, 92), w = Color3.fromRGB(255, 238, 214) }

function Fx.init(G)
  local Config = G.Config
  local V = Vector3.new
  local RGB = Color3.fromRGB
  local cam = workspace.CurrentCamera
  local BALL, CYL = Enum.PartType.Ball, Enum.PartType.Cylinder
  local me = Players.LocalPlayer
  local AD = require(game:GetService("ReplicatedStorage"):WaitForChild("AirDefs"))
  local WM = require(game:GetService("ReplicatedStorage"):WaitForChild("WeaponModels"))
  local MapM = require(game:GetService("ReplicatedStorage"):WaitForChild("Map"))
  local HitSurf = require(game:GetService("ReplicatedStorage"):WaitForChild("HitSurf"))   -- 子弹打在什么上面（弹着点按它画）
  local VD = require(game:GetService("ReplicatedStorage"):WaitForChild("VehDefs"))   -- 车上机枪是 7.62 还是 12.7 毫米（炮口焰大小，11-29）

  local FXF = Instance.new("Folder")
  FXF.Name = "ClientFx"
  FXF.Parent = workspace
  G.fxFolder = FXF

  local function part(shape, size, cf, color, mat, tr)
    local p = Instance.new("Part")
    if shape then p.Shape = shape end
    p.Size, p.CFrame, p.Color = size, cf, color
    p.Material = mat or Enum.Material.Neon
    p.Transparency = tr or 0
    p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
    p.Parent = FXF
    return p
  end
  G.fxPart = part
  local function tween(o, t, props, style)
    local tw = TweenService:Create(o, TweenInfo.new(t, style or Enum.EasingStyle.Quad, Enum.EasingDirection.Out), props)
    tw:Play()
    return tw
  end
  -- 特效共用的底子（VfxLib.lua，11-27）：粒子发射器池、闪光灯池、弹坑焦痕池、余火池、远近分档
  --   等 10 秒等不到就报错跳过（init.client.lua 每个模块单独 pcall）：地点里少了 VfxLib（脚本没换全）不能把后面的模块全卡死（项目 11-20 的规矩）
  local vlMod = script.Parent:WaitForChild("VfxLib", 10)
  if not vlMod then error("缺少 Client.VfxLib（脚本没换全？）") end
  local VL = require(vlMod).new(G, FXF)
  -- 导弹 / 火箭弹的尾焰、尾烟（MslSmoke.lua，用户 11-28「然后导弹尾烟不够真实」）：连着的烟带 + 往外胀、顺风飘的烟团、喷口一截火舌；
  --   没有这个模块（脚本没换全）退回原来一颗颗的烟球
  local MS = nil
  do
    local msMod = script.Parent:FindFirstChild("MslSmoke")
    if msMod then
      local ok, r = pcall(require, msMod)
      if ok and type(r) == "table" and r.new then MS = r.new(G, FXF, VL) end
    end
  end
  G.mslSmoke = MS   -- 测试用
  G.vfx = VL
  -- 夜战：一闪的光（枪口焰、炮口、爆炸）——VfxLib 的 8 盏灯轮着用（挂在 Attachment 上，亮度按 Quad Out 降到 0），不每次新建零件、灯、补间；
  --   一卡一卡（用户 11-18）：同时最多 8 盏、投影子的只 1 盏（要了 o.shadow 才给），离镜头太远（光照范围外再 400 格）的不点；Range 最大 120
  local function flash(p, color, range, bright, t, o) return VL.flash(p, color, range, bright, t, o) end
  G.flash = flash
  -- 跟着一个零件走的光（导弹尾焰、热诱弹）
  local function glowOn(p, color, range, bright)
    local pl = Instance.new("PointLight")
    pl.Color, pl.Range, pl.Brightness, pl.Shadows = color, range, bright, false
    pl.Parent = p
    return pl
  end
  G.tween = tween

  ---------------------------------------------------------------- 音效

  local EXP = "rbxasset://sounds/impact_explosion_03.mp3"
  local TICK = "rbxasset://sounds/volume_slider.ogg"
  -- 真录音（SoundLib.lua，用户 11-21：声音要逼真）：开局预载，载上了的才用；载不下来（被删、私有、没网）照旧用下面叠出来的
  local SL = {}
  pcall(function() SL = require(game:GetService("ReplicatedStorage"):WaitForChild("SoundLib", 5)) or {} end)
  local REAL, REALLEN = {}, {}   -- [键] = { 载上了的 SoundId… }；[SoundId] = 秒
  -- 第一百零三包（用户 12-27「全面把这个游戏的特效和音效做到极致」）：录音多了四倍，分三批载——没写 late 的开局就载，late = 1 的接着载，
  --   late = 2 的（发动机、环境这些长录音）用到才载：G.needSound(键) 要一次，载好以前返回 false（EngineSnd / Ambience 每隔一会儿再问）
  do
    local asked = {}
    local function load(keys)
      local list, byId = {}, {}   -- byId[SoundId] = { 键… }：同一条录音可以给好几个键用（巴雷特单发：rifle、bmg50），一条只预载一次
      for _, key in ipairs(keys) do
        local cfg = SL[key]
        if cfg and not asked[key] then
          asked[key] = true
          for _, id in ipairs(cfg.ids or {}) do
            local sid = "rbxassetid://" .. tostring(id)
            if not byId[sid] then
              local s = Instance.new("Sound")
              s.SoundId = sid
              table.insert(list, s)
              byId[sid] = {}
              REALLEN[sid] = REALLEN[sid] or cfg.len or 3
            end
            table.insert(byId[sid], key)
          end
        end
      end
      if #list == 0 then return true end
      local ok = pcall(function()
        game:GetService("ContentProvider"):PreloadAsync(list, function(cid, status)
          if byId[cid] and status == Enum.AssetFetchStatus.Success then
            for _, key in ipairs(byId[cid]) do
              REAL[key] = REAL[key] or {}
              if not table.find(REAL[key], cid) then table.insert(REAL[key], cid) end
            end
          end
        end)
      end)
      for _, s in ipairs(list) do
        local okL, tl = pcall(function() return s.TimeLength end)
        if okL and tl and tl > 0 then REALLEN[s.SoundId] = tl end
        s:Destroy()
      end
      return ok
    end
    local first, second = {}, {}
    for key, cfg in pairs(SL) do
      if cfg.cuts and not cfg.ids then   -- cuts 里写的编号就是要载的
        cfg.ids = {}
        for _, c in ipairs(cfg.cuts) do if not table.find(cfg.ids, c[1]) then table.insert(cfg.ids, c[1]) end end
      end
      if not cfg.late then table.insert(first, key) elseif cfg.late == 1 then table.insert(second, key) end
    end
    task.spawn(function()
      G.realLoaded = load(first)
      load(second)
    end)
    function G.needSound(key)
      if REAL[key] and #REAL[key] > 0 then return true end
      if SL[key] and not asked[key] then task.spawn(load, { key }) end
      return false
    end
  end
  local function real(key)   -- 这个声音载上了的真录音（随机挑一个）和它的设置；没有就 nil
    local l = REAL[key]
    if not l or #l == 0 then
      if SL[key] and SL[key].late == 2 then G.needSound(key) end   -- 用到才载的：这次先没有，下次就有了
      return nil
    end
    return l[math.random(#l)], SL[key]
  end
  G.realSound = real
  G.realSoundState = function() return REAL end   -- 测试用
  -- 车外的声音组（B 第八十一包；用户「真实度更高」）：有位置的世界声音（爆炸、别人的炮 / 枪 / 发动机、别的飞机 AirSound）挂这一组，
  --   坐在车里（车内视角）、炮长镜里、飞机座舱里（含吊舱画面）整组发闷——高频、中频压下去、小一点（隔着装甲、座舱盖和头盔；战雷也是这样）。
  --   自己车开炮（车内那套录音）、装填、自己的机枪 / 航炮、自己的发动机、界面声不进这组（本来就在车里）。
  --   组挂在 SoundService.Master 下面（Settings 的总音量照样管：组的音量一层层相乘）
  --   Fx.init 的局部变量到了 Lua 的 200 个上限（第八十二包加东西时编译不过）：组、均衡器、在不在车里的状态都放在这一张表 SG 里
  local SG = { out = nil, eq = nil, master = nil, k = 0, mode = "veh", lastK = -1,
    IN = { veh = { mid = -6, high = -18, vol = 0.8 }, air = { mid = -8, high = -24, vol = 0.65 } } }   -- 车里 / 座舱里：中频、高频（分贝）、音量
  pcall(function()
    local m = SoundService:FindFirstChild("Master")
    if not m then
      m = Instance.new("SoundGroup")
      m.Name = "Master"
      m.Volume = 1   -- 声音组默认 0.5；Settings 起来以后按设置改
      m.Parent = SoundService
    end
    local o = Instance.new("SoundGroup")
    o.Name = "Outside"
    o.Volume = 1
    o.Parent = m
    local eq = Instance.new("EqualizerSoundEffect")
    eq.LowGain, eq.MidGain, eq.HighGain = 0, 0, 0
    eq.Parent = o
    SG.out, SG.eq, SG.master = o, eq, m
  end)
  local function outside(snd) if SG.out then pcall(function() snd.SoundGroup = SG.out end) end end
  G.sndOutside = outside
  -- 简单音效换成真录音：名字 → { SoundLib 的键, 速度倍数, 音量倍数 }
  local SNDREAL = { rifle = { "rifle", 1, 1 }, lmg = { "hmg", 1.1, 0.9 }, sniper = { "rifle", 0.85, 1.3 }, pistol = { "rifle", 1.25, 0.7 },
    boom = { "boomM", 1, 1 }, rocket = { "missile", 1.1, 0.9 }, mortar = { "boomS", 0.9, 1 } }
  local SND = {
    boom = { EXP, 0.9, 0.8, 1.0 }, rocket = { EXP, 0.35, 1.7, 2.0 }, rifle = { EXP, 0.16, 2.9, 3.3 }, lmg = { EXP, 0.18, 2.7, 3.0 },
    sniper = { EXP, 0.4, 1.9, 2.1 }, pistol = { EXP, 0.14, 3.3, 3.6 }, quiet = { TICK, 0.25, 0.7, 0.8 }, mortar = { EXP, 0.4, 1.2, 1.4 },
    hit = { TICK, 0.5, 2.5, 2.7 }, killding = { TICK, 0.7, 1.7, 1.8 }, heal = { TICK, 0.5, 1.6, 1.7 }, capture = { TICK, 0.9, 1.3, 1.3 },
    hurt = { "rbxasset://sounds/ouch.ogg", 0.45, 1, 1.1 }, splash = { "rbxasset://sounds/action_jump_land.mp3", 0.6, 0.5, 0.6 },
  }
  -- 几处声音「一秒最多响几下」的计数（RT.xxT 那一秒从哪开始、RT.xxN 这一秒响了几下）：并成一张表——Fx.init 的局部变量快 200 个了（Lua / Luau 的上限）
  local RT = { soundT = 0, soundN = 0, sfxT = 0, sfxN = 0, impSndT = 0, impSndN = 0, ricT = 0, ricN = 0, boomT = 0, boomN = 0, kinT = 0, kinN = 0 }
  function G.playSound(name, pos, speed)
    if G.mixPlay and G.mixPlay(name, pos, speed) then return end   -- SfxMix.lua：这几个名字也换成真录音
    local def = SND[name]
    if not def then return end
    local t = os.clock()
    if t - RT.soundT > 0.1 then RT.soundT, RT.soundN = t, 0 end
    RT.soundN += 1
    if RT.soundN > 8 then return end
    if pos and (pos - cam.CFrame.Position).Magnitude > 1800 then return end
    local snd = Instance.new("Sound")
    local rm = SNDREAL[name]
    local rid, rcfg = nil, nil
    if rm then rid, rcfg = real(rm[1]) end
    if rid then   -- 真录音
      snd.SoundId = rid
      snd.Volume = math.min(10, (rcfg.vol or 1) * rm[3])
      snd.PlaybackSpeed = speed or ((rcfg.s[1] + (rcfg.s[2] - rcfg.s[1]) * math.random()) * rm[2])
    else
      snd.SoundId = def[1]
      snd.Volume = def[2]
      snd.PlaybackSpeed = speed or (def[3] + (def[4] - def[3]) * math.random())
    end
    snd.RollOffMinDistance = 30
    snd.RollOffMaxDistance = 1600
    if pos then
      local p = part(nil, V(0.2, 0.2, 0.2), CFrame.new(pos), RGB(0, 0, 0), Enum.Material.SmoothPlastic, 1)
      outside(snd)
      snd.Parent = p
      snd:Play()
      Debris:AddItem(p, rid and 8 or 5)
    else
      snd.Parent = SoundService
      snd:Play()
      Debris:AddItem(snd, rid and 8 or 5)
    end
  end

  ---------------------------------------------------------------- 自动画质（用户：太卡了优化不到位、视野很短）
  -- 按实际帧率调「画多远、画多细」：每两秒算一次平均帧率，连着两次低于 50 帧就往下降一档（树林 Scenery、士兵 Soldier、爆炸粒子都乘 G.perfK），
  --   高于 58 帧慢慢升回去，最高 1.2（机器好的树林画得更远）。G.perfFixed 为真时不调（模拟测试）
  --   11-27（用户：M3 上要非常丝滑，目标 60 帧）：门槛从 40 / 57 提到 50 / 58——掉到五十几帧就开始少画，不等掉到 40
  G.perfK, G.frameRate = 1, 60   -- 帧率别叫 G.fps：那是 FPSView 的第一人称视图模型
  do
    local acc, n, low = 0, 0, 0
    RunService.RenderStepped:Connect(function(dt)
      acc += dt
      n += 1
      if acc < 2 then return end
      local fps = n / acc
      acc, n = 0, 0
      G.frameRate = fps
      if G.perfFixed then return end
      if G.gfxK then G.perfK = G.gfxK return end   -- 设置里定了画质（Settings.lua 的「画质」）：不自动调
      local k = G.perfK
      -- 12-02：自动调最低只到 1（标准）——用户一直说「优化不准降画质」，测试员在 Studio 里看到对局中自动降到 0.55：树林画得近了、
      --   烟火粒子少一半、太阳光束 / 景深 / 特效阴影 / 夜里的灯光晕全关了。现在掉帧只收回 1 以上多画的那一截；
      --   要更低只能玩家自己在设置里选（G.gfxK）
      if fps < 50 then
        low += 1
        if low >= 2 then k = math.max(1, k - ((fps < 28) and 0.15 or 0.08)) end
      else
        low = 0
        if fps > 58 then k = math.min(1.2, k + 0.04) end
      end
      G.perfK = math.floor(k * 100 + 0.5) / 100
    end)
  end

  ---------------------------------------------------------------- 武器音效：几层叠起来（Roblox 自带的声音只有十来个：爆炸、风、水、咔哒……
  --   content/sounds 里就这些，不用上传素材）——截一段、循环一小段、变速、加效果（失真、均衡、回声）做出不同武器的声音：
  --   航炮：循环爆炸声起爆的那一小段，一圈正好一发（射速快的连成「嗡——」，链式炮一下一下的）；火箭弹：短促的「噗」+ 呼的一下；
  --   导弹：低沉的点火声 + 跟着弹飞走的发动机呼啸（风声加失真）；炸弹：挂架弹开「咣」一声；爆炸按大小分（远处的晚一点到、高音被吃掉）
  local WIND = "rbxasset://sounds/action_falling.ogg"
  local THUD = "rbxasset://sounds/action_jump_land.mp3"
  local WATER = "rbxasset://sounds/impact_water.mp3"
  local LEN = { [EXP] = 2.59, [WIND] = 10, [TICK] = 0.85, [THUD] = 0.27, [WATER] = 2.38 }
  setmetatable(LEN, { __index = function(_, id) return REALLEN[id] end })   -- 真录音的长度（预载完按实际长度）
  -- 叠层的音效换成真录音：SFX 的名字 → { SoundLib 的键, 速度倍数, 音量倍数 }（别的照旧叠：落地、换挡、心跳、拉栓……）
  local SFXREAL = { tankGun = { "tankGun", 1, 1 }, rkt = { "missile", 1.15, 0.8 }, msl = { "missile", 1, 1 }, whiz = { "whiz", 1, 1 }, ric = { "ric", 1, 1 },
    shellRic = { "ric", 0.8, 1.4 }, ping = { "metalHit", 1.2, 0.8 }, clang = { "metalHit", 0.85, 1.1 }, sonic = { "sonic", 1, 1 },
    rifleMe = { "rifle", 1, 1.1 }, sniperMe = { "rifle", 0.85, 1.3 }, earRing = { "earRing", 1, 1 },
    headshot = { "headTing", 1, 1 } }   -- 爆头：铁砧的「叮」（12-02；原来是两声拉快的「嗒」）
  local function realLayer(key, sp, vol)
    local id, cfg = real(key)
    if not id then return nil end
    sp = sp or 1
    return { id = id, vol = (cfg.vol or 1) * (vol or 1), s = { cfg.s[1] * sp, cfg.s[2] * sp } }
  end
  G.realLayer = realLayer   -- 核爆（Nuke.lua）叠自己的声音用
  -- 真录音的一层，带这条录音自己的截取段（SoundLib 的 reg[编号]：起爆前一点点到下一个声音之前）
  local function realCut(key, sp, vol)
    local id, cfg = real(key)
    if not id then return nil end
    sp = sp or 1
    local L = { id = id, vol = (cfg.vol or 1) * (vol or 1), s = { cfg.s[1] * sp, cfg.s[2] * sp } }
    local n = tonumber(string.match(id, "%d+$"))
    if cfg.cuts then   -- 一条录音截了好几段的：随机挑一段（{ 编号, 起, 止, 淡出, 这条的音量倍数, 到最响那一下几秒 }）
      local c, m = nil, 0
      for _, x in ipairs(cfg.cuts) do
        if x[1] == n then
          m += 1
          if math.random(m) == 1 then c = x end
        end
      end
      if c then
        L.reg, L.fade, L.hit = { c[2], c[3] }, (c[4] or 0) >= 0.05 and c[4] or nil, c[6] or 0
        L.vol = L.vol * (c[5] or 1)
        L.eq, L.echo = cfg.eq, cfg.echo
        return L
      end
    end
    local r = cfg.reg and n and cfg.reg[n]
    if r then L.reg = { r[1], r[2] } L.fade = r[3] end   -- 第三个数：截到最后淡出几秒（截在一记的尾巴上不咔一下）
    L.hit = (cfg.hit and n and cfg.hit[n]) or 0   -- 截取起点到最响那一下多少秒（装填声按它对时间）
    L.eq, L.echo = cfg.eq, cfg.echo   -- 这条录音自己的均衡、回声（命中 / 击毁提示音那几层，SoundLib 写着）
    return L
  end
  G.realCut = realCut
  G.sndIds = { EXP = EXP, TICK = TICK, WIND = WIND, THUD = THUD, WATER = WATER }
  -- 发动机之类的循环真录音（Drive / Sail / Fly 用）：没载上返回 nil（照旧用叠出来的）
  function G.realLoop(key, parent)
    local id, cfg = real(key)
    if not id then return nil end
    local snd = Instance.new("Sound")
    snd.SoundId = id
    snd.Volume = cfg.vol or 1
    snd.Looped = true
    local lp = cfg.loops and cfg.loops[tonumber(string.match(id, "%d+$"))] or cfg.loop
    if type(lp) == "table" then
      snd.PlaybackRegionsEnabled = true
      snd.LoopRegion = NumberRange.new(lp[1], lp[2])
      if cfg.late then snd.TimePosition = lp[1] end   -- 从循环段开头放起（前面那截是起动、加速，不要）
    end
    if cfg.eq then
      local e = Instance.new("EqualizerSoundEffect")
      e.Name = "Tone"
      e.LowGain, e.MidGain, e.HighGain = cfg.eq[1], cfg.eq[2], cfg.eq[3]
      e.Parent = snd
    end
    if parent and parent ~= SoundService and (parent:IsA("BasePart") or parent:IsA("Attachment")) then outside(snd) end
    snd.Parent = parent
    snd:Play()
    return snd
  end
  local SFX = {
    -- 每层：id 采样、vol 音量、s 速度范围、reg 截取（采样里的秒）、loop 循环区间、eq {低, 中, 高} 分贝、dist 失真、echo {延迟, 反馈, 湿声分贝}、
    --   delay 晚几秒、fade 最后几秒淡出
    rkt = { { id = EXP, vol = 0.5, s = { 1.25, 1.4 }, reg = { 0.04, 0.34 }, eq = { 3, 0, -4 } },
      { id = WIND, vol = 10, s = { 1.7, 1.9 }, reg = { 2, 3.5 }, eq = { 0, 10, 3 }, fade = 0.4 } },
    msl = { { id = EXP, vol = 0.65, s = { 0.78, 0.86 }, reg = { 0.04, 1.2 }, eq = { 6, 0, -5 } },
      { id = WIND, vol = 10, s = { 1.05, 1.15 }, reg = { 3, 5.2 }, eq = { 4, 10, 0 }, dist = 0.5, fade = 0.8 } },
    bombRel = { { id = TICK, vol = 1, s = { 0.3, 0.34 } }, { id = THUD, vol = 0.8, s = { 0.5, 0.56 } } },
    -- 子弹从耳边飞过：一下尖的「嗖」（风声截短、拉快、削掉低音）+ 一声脆响
    whiz = { { id = WIND, vol = 7, s = { 2.6, 3.3 }, reg = { 2.1, 2.45 }, eq = { -12, 4, 8 } }, { id = TICK, vol = 0.45, s = { 3.6, 4.2 } } },
    -- 树倒（钢城，Scenery.lua）：树干「咔」地断开（放慢的脆响 + 一小截低沉的爆裂）、倒下去带风的呼一声、落地「嘭」的一下闷响
    treeFall = { { id = TICK, vol = 1.3, s = { 0.5, 0.58 }, eq = { 6, 2, -6 } },
      { id = EXP, vol = 0.3, s = { 2.0, 2.3 }, reg = { 0.02, 0.2 }, eq = { 4, 2, -10 }, delay = 0.02 },
      { id = WIND, vol = 4, s = { 0.85, 0.95 }, reg = { 2, 3.1 }, eq = { 2, 4, -6 }, delay = 0.25, fade = 0.6 },
      { id = THUD, vol = 1.8, s = { 0.4, 0.45 }, eq = { 10, -2, -18 }, delay = 1.25 } },
    -- 仙人掌被车压扁 / 碾碎（Scenery.lua，12-12）：闷的一下「噗嚓」——放慢的脆响、一小截削掉低音的爆裂、很轻的闷响
    cactusCrush = { { id = TICK, vol = 1.1, s = { 0.38, 0.44 }, eq = { 2, 4, -4 } },
      { id = EXP, vol = 0.22, s = { 1.5, 1.7 }, reg = { 0.02, 0.18 }, eq = { -4, 3, -2 } },
      { id = THUD, vol = 0.7, s = { 0.75, 0.85 }, eq = { 6, 0, -10 }, delay = 0.03 } },
    -- 音爆（AirFx.lua）：N 形波的头尾两声连着的低沉「嘭——嘭」，放慢、失真、削掉高音；远处的人按距离晚到
    sonic = { { id = EXP, vol = 1.2, s = { 0.5, 0.55 }, reg = { 0, 1.7 }, eq = { 10, 0, -16 }, dist = 0.55 },
      { id = EXP, vol = 1, s = { 0.47, 0.5 }, reg = { 0, 1.5 }, eq = { 10, -2, -18 }, dist = 0.55, delay = 0.14 } },
    -- 爽感（Juice.lua）：爆头——打在头盔上的一声脆「叮」；连杀——往上走的三声；低血量——一下一下的心跳
    headshot = { { id = TICK, vol = 1, s = { 3.3, 3.4 }, eq = { -10, 2, 6 } }, { id = TICK, vol = 0.7, s = { 4.7, 4.8 }, eq = { -10, 0, 8 }, delay = 0.035 } },
    streak = { { id = TICK, vol = 0.8, s = { 1.6, 1.6 } }, { id = TICK, vol = 0.8, s = { 2.0, 2.0 }, delay = 0.09 }, { id = TICK, vol = 0.9, s = { 2.5, 2.5 }, delay = 0.18 },
      { id = EXP, vol = 0.25, s = { 1.6, 1.7 }, reg = { 0.02, 0.3 }, eq = { 6, 0, -8 } } },
    heart = { { id = THUD, vol = 1.6, s = { 0.5, 0.52 }, eq = { 10, -4, -24 } }, { id = THUD, vol = 1.1, s = { 0.47, 0.49 }, eq = { 10, -4, -24 }, delay = 0.24 } },
    -- 击毁确认（KillFx.lua，用户 11-26「你自己设计一个击杀效果和音效」）：一记压得很低的「咚」（有分量）+ 一下短促的爆破起头（只留低音），
    --   接着两声往上走的金属「叮—叮」（第二声高一个四度、带一点回声尾巴）——干脆、清楚，不刺耳
    killConfirm = { { id = THUD, vol = 2.2, s = { 0.42, 0.44 }, eq = { 12, -4, -22 } },
      { id = EXP, vol = 0.22, s = { 1.55, 1.65 }, reg = { 0.02, 0.22 }, eq = { 8, -2, -14 } },
      { id = TICK, vol = 0.9, s = { 2.38, 2.38 }, eq = { -10, 2, 4 }, delay = 0.05 },
      { id = TICK, vol = 0.95, s = { 3.18, 3.18 }, eq = { -10, 2, 6 }, echo = { 0.09, 0.25, -12 }, delay = 0.13 } },
    -- 奖励到账：一串很轻的硬币声（三下由低到高，很快）
    coinSparkle = { { id = TICK, vol = 0.35, s = { 4.2, 4.3 }, eq = { -12, 0, 6 } }, { id = TICK, vol = 0.32, s = { 5.0, 5.1 }, eq = { -12, 0, 8 }, delay = 0.05 },
      { id = TICK, vol = 0.3, s = { 5.9, 6.0 }, eq = { -12, 0, 8 }, delay = 0.1 } },
    -- 阵亡（DeathFx.lua，GTA5 那一下「WASTED」）：放慢的低沉爆炸（只留低音、一点失真）+ 放慢的风声呼一下
    death = { { id = EXP, vol = 1.1, s = { 0.42, 0.45 }, reg = { 0, 2.4 }, eq = { 10, -3, -20 }, dist = 0.3 },
      { id = WIND, vol = 7, s = { 0.62, 0.66 }, reg = { 2, 4.2 }, eq = { 6, 4, -10 }, fade = 1.4 } },
    -- 自己开枪（耳边，用户 11-18：提高手感；原来是一层拉快的爆炸声，薄）：脆的一下（起爆那一截拉快）+ 低沉的一下（放慢、只留低音）
    --   + 枪机的咔哒 + 很短的回声尾巴；狙击枪更重、尾巴更长
    rifleMe = { { id = EXP, vol = 0.3, s = { 2.5, 2.8 }, reg = { 0.02, 0.3 }, eq = { -3, 2, 4 } },
      { id = EXP, vol = 0.3, s = { 1.28, 1.4 }, reg = { 0, 0.34 }, eq = { 9, -3, -12 } },
      { id = TICK, vol = 0.18, s = { 1.9, 2.2 }, eq = { -6, 2, 2 }, delay = 0.012 },
      { id = EXP, vol = 0.08, s = { 0.95, 1.05 }, reg = { 0.06, 1.0 }, eq = { 2, -2, -14 }, echo = { 0.13, 0.2, -14 }, delay = 0.03 } },
    sniperMe = { { id = EXP, vol = 0.5, s = { 1.9, 2.05 }, reg = { 0.02, 0.4 }, eq = { -2, 2, 4 } },
      { id = EXP, vol = 0.5, s = { 0.9, 0.98 }, reg = { 0, 0.55 }, eq = { 10, -2, -12 } },
      { id = TICK, vol = 0.25, s = { 1.2, 1.35 }, eq = { -4, 2, 0 }, delay = 0.5 },
      { id = EXP, vol = 0.16, s = { 0.7, 0.76 }, reg = { 0.05, 1.8 }, eq = { 4, -2, -14 }, echo = { 0.22, 0.3, -10 }, delay = 0.05 } },
    dry = { { id = TICK, vol = 0.6, s = { 1.45, 1.55 }, eq = { -6, 3, 0 } } },   -- 打空了扣扳机
    -- 装了消音器（改枪）：自己听到的是一声闷的「噗」加枪机的金属撞击声，没有尾音和回声
    rifleSdMe = { { id = EXP, vol = 0.16, s = { 3.2, 3.6 }, reg = { 0.02, 0.18 }, eq = { -8, 0, -6 } },
      { id = TICK, vol = 0.3, s = { 1.7, 2.0 }, eq = { -6, 2, 4 }, delay = 0.01 }, { id = TICK, vol = 0.14, s = { 2.6, 3.0 }, eq = { -8, 0, 6 }, delay = 0.03 } },
    sniperSdMe = { { id = EXP, vol = 0.3, s = { 2.2, 2.4 }, reg = { 0.02, 0.25 }, eq = { -4, 0, -8 } },
      { id = TICK, vol = 0.25, s = { 1.2, 1.35 }, eq = { -4, 2, 0 }, delay = 0.5 } },
    brass = { { id = TICK, vol = 0.07, s = { 3.3, 3.9 }, eq = { -14, 0, 4 } }, { id = TICK, vol = 0.05, s = { 3.6, 4.2 }, eq = { -14, 0, 4 }, delay = 0.09 } },   -- 弹壳落地
    -- 弹着点（用户：枪打在坦克上要有火花）：子弹打在钢甲上一声脆的「叮」+ 一下金属的「嚓」；重机枪、航炮打上去低一点、重一点的「当」；
    --   跳弹飞走一声尖细的「啾——」；打在土、石头上闷闷的一下
    ping = { { id = TICK, vol = 0.85, s = { 2.6, 3.3 }, eq = { -12, 2, 6 } }, { id = EXP, vol = 0.14, s = { 2.6, 3.0 }, reg = { 0.02, 0.16 }, eq = { -12, 0, 6 } } },
    clang = { { id = TICK, vol = 1, s = { 1.45, 1.8 }, eq = { -6, 3, 4 } }, { id = EXP, vol = 0.3, s = { 1.7, 1.95 }, reg = { 0.02, 0.22 }, eq = { -4, 2, 2 } } },
    ric = { { id = WIND, vol = 6, s = { 2.8, 3.5 }, reg = { 2.15, 2.5 }, eq = { -14, 6, 6 } } },
    thud = { { id = THUD, vol = 0.45, s = { 1.6, 2.1 }, eq = { 0, 0, -4 } } },
    -- 载具（用户 11-20：照 UE5 的水平升级）：落地——放慢的闷响 + 只留低音的一下轰；撞上东西——闷响 + 一截爆炸声的碎响 + 金属咔；
    --   换挡——咔哒一下（放慢、留低音）+ 很轻的闷响
    vehLand = { { id = THUD, vol = 1.2, s = { 0.42, 0.5 }, eq = { 10, -2, -14 } }, { id = EXP, vol = 0.35, s = { 0.55, 0.62 }, reg = { 0, 0.5 }, eq = { 10, -4, -16 } } },
    vehHit = { { id = THUD, vol = 1, s = { 0.55, 0.65 }, eq = { 8, 0, -8 } }, { id = EXP, vol = 0.3, s = { 1.1, 1.3 }, reg = { 0.02, 0.3 }, eq = { 2, 2, -2 } },
      { id = TICK, vol = 0.5, s = { 0.7, 0.8 }, eq = { 2, 4, -2 } } },
    gearShift = { { id = TICK, vol = 0.55, s = { 0.5, 0.56 }, eq = { 8, 0, -8 } }, { id = THUD, vol = 0.25, s = { 1.2, 1.3 }, eq = { 6, -2, -10 } } },
    -- 飞机接地：主轮一声吱（风声截短、拉快、只留中高音）+ 一下闷响；直升机滑橇：闷响 + 金属咔
    touchdown = { { id = WIND, vol = 5, s = { 2.4, 2.8 }, reg = { 2.2, 2.6 }, eq = { -14, 6, 4 } }, { id = THUD, vol = 0.8, s = { 0.6, 0.7 }, eq = { 8, -2, -10 } } },
    skidLand = { { id = THUD, vol = 1, s = { 0.5, 0.58 }, eq = { 9, -2, -12 } }, { id = TICK, vol = 0.4, s = { 0.8, 0.9 }, eq = { 2, 3, -4 } } },
    -- 船头砸浪：拍水声（放慢、留低音）+ 一下闷响
    bowSlam = { { id = WATER, vol = 0.9, s = { 0.55, 0.65 }, eq = { 6, 0, -6 } }, { id = THUD, vol = 0.5, s = { 0.5, 0.56 }, eq = { 8, -2, -12 } } },
    -- 坦克炮（用户：开火动画做的好一点）：起爆那一截拉快的脆响 + 放慢、失真、只留低音的轰隆 + 拖得很长的回声尾巴
    tankGun = { { id = EXP, vol = 0.9, s = { 1.5, 1.65 }, reg = { 0.02, 0.4 }, eq = { -2, 3, 4 } },
      { id = EXP, vol = 1.2, s = { 0.58, 0.64 }, reg = { 0, 2.2 }, eq = { 12, 0, -14 }, dist = 0.4 },
      { id = EXP, vol = 0.35, s = { 0.5, 0.55 }, reg = { 0.1, 2.4 }, eq = { 6, -2, -16 }, echo = { 0.3, 0.35, -8 }, delay = 0.08 } },
    -- 炮弹跳弹：钢甲上一声重的「当」+ 一下金属的「嚓」+ 尖啸着飞走
    shellRic = { { id = TICK, vol = 1, s = { 0.9, 1.05 }, eq = { -4, 4, 4 } }, { id = EXP, vol = 0.4, s = { 2.2, 2.5 }, reg = { 0.02, 0.2 }, eq = { -6, 2, 6 } },
      { id = WIND, vol = 8, s = { 2.2, 2.8 }, reg = { 2.1, 2.9 }, eq = { -14, 6, 8 }, delay = 0.03, fade = 0.2 } },
  }
  -- 导弹飞行中的发动机声：挂在弹上跟着飞走（燃烧完就停）
  local ROAR = { id = WIND, vol = 10, s = { 0.95, 1.05 }, loop = { 0.5, 9.5 }, eq = { 6, 10, -1 }, dist = 0.55 }

  local function makeSound(L, parent, o)
    local snd = Instance.new("Sound")
    snd.SoundId = L.id
    -- 震荡（Shock.lua）：近处刚炸过，别的声音发闷、变小（耳鸣本身 o.dry 不闷）
    local muf = (not o.dry and G.muffle) and G.muffle() or 0
    snd.Volume = math.min(10, L.vol * (o.vol or 1)) * (1 - 0.55 * muf)
    local sp = (L.s[1] + (L.s[2] - L.s[1]) * math.random()) * (o.speed or 1)
    snd.PlaybackSpeed = sp
    snd.RollOffMinDistance = L.rmin or o.rmin or 40   -- 一层自己的衰减距离（坦克炮：回声、远处那一记传得远）
    snd.RollOffMaxDistance = L.rmax or o.rmax or 1800
    if L.reg or L.loop then
      snd.PlaybackRegionsEnabled = true
      if L.reg then snd.PlaybackRegion = NumberRange.new(L.reg[1], L.reg[2]) end
      if L.loop then
        snd.Looped = true
        snd.LoopRegion = NumberRange.new(L.loop[1], L.loop[2])
      end
    end
    local hi = (L.eq and L.eq[3] or 0) + (o.hiCut or 0) + (L.hc or 0) - 34 * muf   -- L.hc：这一层自己再吃掉多少高音
    if L.eq or hi ~= 0 then
      local e = Instance.new("EqualizerSoundEffect")
      e.LowGain, e.MidGain, e.HighGain = L.eq and L.eq[1] or 0, L.eq and L.eq[2] or 0, math.max(-80, hi)
      e.Parent = snd
    end
    if L.dist then
      local e = Instance.new("DistortionSoundEffect")
      e.Level = L.dist
      e.Parent = snd
    end
    if L.echo then
      local e = Instance.new("EchoSoundEffect")
      e.Delay, e.Feedback, e.WetLevel, e.DryLevel = L.echo[1], L.echo[2], L.echo[3], 0
      e.Parent = snd
    end
    if parent ~= SoundService and not o.dry and not o.inside then outside(snd) end
    if o.group then snd.SoundGroup = o.group end
    snd.Parent = parent
    snd:Play()
    local len = L.loop and math.huge or ((L.reg and (L.reg[2] - L.reg[1]) or LEN[L.id] or 3) / sp + (L.echo and L.echo[1] * 8 or 0))
    if L.fade and len < math.huge then
      task.delay(math.max(0, len - L.fade), function() if snd.Parent then tween(snd, L.fade, { Volume = 0 }, Enum.EasingStyle.Linear) end end)
    end
    return snd, len
  end
  G.makeSound = makeSound

  -- 放一个叠层的声音：def 是 SFX 的名字或层表；pos 是世界坐标（nil：耳边）；o：vol 音量倍数、speed、delay 晚几秒、hiCut 高音衰减、rmax 传多远
  function G.sfx(def, pos, o)
    if type(def) == "string" and G.mixOf then def = G.mixOf(def, pos, o) or G.mixFall[def] or def end   -- 真录音叠的混音（SfxMix.lua）；没载上照旧
    if type(def) == "string" then
      local rm = SFXREAL[def]
      local L = rm and realLayer(rm[1], rm[2], rm[3])
      if L and def == "tankGun" and pos and (pos - cam.CFrame.Position).Magnitude < 30
        and ((G.interiorOn and G.interiorOn()) or (G.drive and G.drive.sight)) then
        L = realLayer("tankGunIn", 1, 1) or L   -- 自己在车里 / 炮长镜里开炮：车内的录音（闷、震）
      end
      def = L and { L } or SFX[def]
    end
    if not def then return end
    o = o or {}
    local t = os.clock()
    if t - RT.sfxT > 0.1 then RT.sfxT, RT.sfxN = t, 0 end
    if RT.sfxN >= 10 and not o.must then return end
    RT.sfxN += 1
    local function go()
      local holder = pos and part(nil, V(0.2, 0.2, 0.2), CFrame.new(pos), RGB(0, 0, 0), Enum.Material.SmoothPlastic, 1) or nil
      local longest = 0
      for _, L in ipairs(def) do
        local function one()
          local snd, len = makeSound(L, holder or SoundService, o)
          if not holder then Debris:AddItem(snd, len + 0.3) end
        end
        if L.delay then task.delay(L.delay, one) else one() end
        local sp = (L.s[1] + L.s[2]) / 2 * (o.speed or 1)
        longest = math.max(longest, (L.delay or 0) + (L.reg and (L.reg[2] - L.reg[1]) or LEN[L.id] or 3) / sp + (L.echo and L.echo[1] * 8 or 0))
      end
      if holder then Debris:AddItem(holder, longest + 0.5) end
    end
    if o.delay and o.delay > 0.03 then task.delay(o.delay, go) else go() end
  end

  -- 坦克炮的声音（用户 11-28 晚「坦克开炮声音 炮弹击中地面的声音和效果没有还原战雷」、11-29「坦克开炮声音和装填声音目前都不号（好）」；vfire 调）：
  --   照战雷那样几层叠，11-29 起全是下载下来量过包络、对过起爆点的 ProSoundEffects 录音（SoundLib.lua 写了每条截哪一段、为什么）：
  --   ① 炮声本体 tankGun：巴雷特 .50 单发放慢到 0.55 倍上下——炮口那一下的冲击和低频，放慢以后录音里的地面反射变成半秒上下的一声回响
  --   ② 炸裂 gunCrack：迫击炮爆炸开头一下尖的 + 一记沉的（只用只炸一下的两条；离得越远高音吃得越多，一两公里外听不见）
  --   ③ 低频冲击 gunSub：压力波那一记「咚」，近处最重（只截一记，后面再鼓起来的不要）
  --   ④ 回声 gunTail：撞到山、楼上滚回来的一长串低沉轰隆，比本体晚 0.15～0.4 秒，离得越远占得越多（雪山河谷两边是山）
  --   ⑤ 两百米起渐渐换成远处的 gunFar，一千五百米外只剩一记闷的「咚」+ 回声
  --   ①②③ 的最响那一下都在头 50 毫秒里（量过：本体 5 毫秒、炸裂 20～50 毫秒、低频截在起爆前一点点）：听着是一声，不是「砰、砰」
  --   口径越小放得越快越脆、越轻（k：120 / 125 毫米 = 1，105 毫米 0.86，76 毫米 0.71，57 毫米 0.62）；都按声速晚到（每秒 960 格 = 343 米）
  --   自己在车里 / 炮长镜里开炮（inside）：本体放得更慢、压掉高音（闷的一记「嗵」）+ 更重的低频 + 压掉高音的炸裂 + 0.3 秒后炮闩打开、
  --     药筒弹出来的咔嗒叮当 + 一点闷的回声；装填过程另有一套（G.tankReloadSnd）
  --   真录音一条都没载上：照旧放 SFX.tankGun 叠出来的
  local function tankGunSnd(M, dd, k, inside)
    k = math.clamp(k or 1, 0.6, 1.15)
    local sp = (1 / k) ^ 0.4
    local vk = 0.65 + 0.35 * k
    local far = math.clamp((dd - 600) / 3600, 0, 1)   -- 0 近（两百米内）→ 1 一千五百米外：一公里上下还听得见一点闷了的炸裂
    local hc = -math.min(26, dd / 55)
    local L = {}
    local function add(x, o2)
      if not x then return end
      for kk, v in pairs(o2) do x[kk] = v end
      L[#L + 1] = x
    end
    if inside then
      add(realCut("tankGunIn", sp, vk), { hc = -16, eq = { 4, -2, 0 }, rmin = 60, rmax = 600 })
      add(realCut("gunSub", sp, 1.4 * vk), { rmin = 80, rmax = 600 })
      add(realCut("gunCrack", sp, 0.45 * vk), { hc = -20, rmin = 60, rmax = 600 })
      add(realCut("gunMech", 1, 1), { delay = 0.3 + math.random() * 0.08, rmin = 30, rmax = 200 })
      add(realCut("gunTail", sp, 0.3), { hc = -12, delay = 0.25, rmin = 100, rmax = 800 })
    else
      if far < 1 then
        add(realCut("tankGun", sp, vk * (1 - 0.75 * far)), { hc = hc * 0.8, rmin = 90, rmax = 4200 })
        add(realCut("gunCrack", sp, 0.75 * vk * (1 - far)), { hc = hc, rmin = 70, rmax = 3200 })
        add(realCut("gunSub", sp, 0.9 * vk * (1 - 0.6 * far)), { rmin = 120, rmax = 3600 })
      end
      if far > 0 then add(realCut("gunFar", sp, 1.1 * far * vk), { hc = hc * 0.4, rmin = 400, rmax = 9000 }) end
      add(realCut("gunTail", sp, (0.4 + 0.6 * far) * vk), { hc = hc * 0.5, delay = 0.15 + 0.25 * math.random() + dd / 6000, rmin = 260, rmax = 9000 })
    end
    if #L == 0 then L = SFX.tankGun end
    if dd < 260 and G.duck then G.duck((1 - dd / 260) * k, dd / 960) end   -- 炮一响，发动机、环境声让半秒（SfxMix.lua）
    G.lastTankGun = L   -- 测试用
    G.sfx(L, M, { must = true, delay = dd / 960, rmax = 4000, inside = inside or nil })
  end
  G.tankGunSnd = tankGunSnd

  -- 装填声（用户 11-29「坦克开炮声音和装填声音目前都不号（好）」；VehHud 每帧按自己车主炮装填还剩几秒调）：
  --   战雷那样装填过程听得见，装好的那一刻炮闩关上「咔—嚓」一声（耳朵比看准星先知道装好了）：
  --   人工装填：剩 2.1 秒装填手从弹架上抽出一发（整个装填不到 3 秒的不放）、推弹入膛（撞底那一下在剩 0.75 秒）、炮闩关上（锁死那一下正好在装好的那一刻）
  --   自动装弹机（T-64 / 72 / 80 / 90、96 / 99 式、勒克莱尔、10 式、MBT-70、BMP-1 的 2A28）：剩 2.6 秒转盘 / 弹舱电机转一圈停下、推弹机推弹入膛、炮闩关上
  --   每一步按录音里最响那一下离截取起点多少秒（SoundLib 的 hit）往前推着放；车里（炮长镜、车内视角）在耳边，车外第三人称在炮塔那里、轻一点
  do
  local AUTOLOAD = { ztz99a = true, ztz99base = true, ztz96 = true, ztz96base = true, ztz96a = true, t90m = true, t90a = true, t80u = true, t80b = true,
    t80bvm = true, t64a = true, t64b = true, t72b3 = true, t72ural = true, t72a = true, t72b = true, leclerc = true, type10 = true, kpz70 = true,
    bmp1 = true, type86 = true }
  G.autoLoader = function(d) return d ~= nil and (AUTOLOAD[d.id or ""] == true or AUTOLOAD[d.like or ""] == true) end
  local RSTEPS = {
    man = { { "out", "relOut", 2.1, 0.9, 3.0 }, { "ram", "relRam", 0.75, 1, 1.4 }, { "close", "relClose", 0.0, 1, 0.8 } },
    auto = { { "motor", "relMotor", 2.6, 0.8, 3.4 }, { "ram", "relRam", 0.8, 0.9, 1.4 }, { "close", "relClose", 0.0, 1, 0.8 } },
  }   -- { 名字, SoundLib 键, 最响那一下在剩几秒, 音量, 整个装填至少多长才放 }
  local rel = { key = nil, last = 0, full = 0, done = {}, pick = {} }
  G.reloadSndState = rel   -- 测试用
  function G.tankReloadSnd(st, wid, w, left, full)
    if not (st and st.d and w and w.kind == "shell" and (w.mag or 1) == 1) then return end
    local d = st.d
    local key = tostring(d.id) .. "/" .. tostring(wid)
    if key ~= rel.key or left > rel.last + 0.25 then   -- 换了车 / 炮，或者刚开了一炮（还剩几秒跳上去了）：新的一轮
      rel.key = key
      table.clear(rel.done)
      table.clear(rel.pick)
      rel.full = math.max(full or 0, left)
    end
    rel.last = left
    if left <= -0.2 then return end
    local inside = (G.interiorOn and G.interiorOn() == true) or st.sight == true
    for _, S in ipairs(RSTEPS[G.autoLoader(d) and "auto" or "man"]) do
      local nm = S[1]
      if not rel.done[nm] then
        if rel.full < S[5] then
          rel.done[nm] = true   -- 装得比这一步还快（57 毫米那种）：这一步不放
        else
          local L = rel.pick[nm] or realCut(S[2], 1, S[4])
          rel.pick[nm] = L
          if not L then
            rel.done[nm] = true
          else
            local sp = (L.s[1] + L.s[2]) / 2
            if left <= S[3] + (L.hit or 0) / sp then
              rel.done[nm] = true
              if inside then
                G.sfx({ L }, nil, { must = true })
              else
                local base = st.root and st.root * CFrame.new(0, -(d.H or 0) / 2, 0)
                local p = base and ((d.turret and (base * CFrame.new(d.turret.pivot)).Position) or base.Position)
                if p then
                  L.vol = L.vol * 0.6
                  G.sfx({ L }, p, { must = true, rmin = 14, rmax = 160 })
                end
              end
            end
          end
        end
      end
    end
  end
  -- 每帧看自己开的车主炮还剩几秒装好（同 VehHud 的装填环；炮长镜、车内视角里 VehHud 那段不跑，这里自己读）
  G.frameConn("ReloadSnd", function()
    local st = G.myVeh
    if not (st and st == G.drive and st.d and st.next and st.d.weapons) then return end
    local wid = st.d.weapons[st.wi]
    local w = wid and VD.W[wid]
    if not w or w.kind ~= "shell" then return end
    local l = (st.next[wid] or 0) - os.clock()
    local vs = G.S and G.S.veh
    local ammo = vs and vs.ammo and vs.ammo[wid]
    local full = (ammo and ammo[1] == w.mag and l > w.rate) and (w.reload or w.rate) or w.rate
    G.tankReloadSnd(st, wid, w, l, full)
  end)
  end

  -- 航炮：每架开火的飞机一个循环声（自己开的在耳边，别人的在炮口那里）。
  --   12-01（用户「航炮声音也不一样」，照战雷）：高射速的（一秒 22 发以上：M61、GAU-8、GSh-6-23、GSh-30-2、加特林机枪……）放真的加特林连发录音
  --   （SoundLib.minigun：一秒 44 发上下）——按住循环录音里整数发的那一段，松开接着放最后一发起到回声完的那截；
  --   · 按这门炮的射速叠 1～3 份、各用一条录音、错开相位（M61 一秒 83 发 = 两份各 41 发；GSh-6-23 一秒 111 发 = 三份）
  --   · 口径大的放慢（更低沉：30 毫米的 GAU-8 两份、0.66 倍速；7.62 的加特林原速），低音多给一点
  --   录音没载上（没联网、被屏蔽）照旧：循环 Roblox 自带爆炸声起爆的那一小段，一圈 = 一发
  local guns = {}
  local function gunLayer(w)
    local per = w.rate or 0.05
    local sp = math.clamp(0.05 / per, 0.9, 2.6)   -- 射速快的放快一点：一圈里能装下起爆的那一下（M61 尖、GAU-8 粗、链式炮一下一下）
    local a = 0.044   -- 采样里起爆前一点点
    return { id = EXP, vol = 1, s = { sp, sp }, loop = { a, a + per * sp }, eq = { (per > 0.03) and 7 or 4, 0, (per < 0.02) and 2 or -3 } }
  end
  -- 这门炮用真录音怎么放：叠几份、放多快、低音加几分贝。录音一秒 44.5 发：n 份、每份 sp 倍速 → 一秒 n × 44.5 × sp 发；
  --   口径定「想要的速度」（20 毫米原速，30 毫米 0.72，机枪口径 1.08），在 1～3 份里挑放出来最接近这个速度的
  local MG_RPS = 44.5
  local function fastPlan(w)
    local rps = 1 / math.max(w.rate or 0.02, 0.005)
    local cal = w.cal or 0.16
    local want = math.clamp(1 - (cal - 0.16) * 6.5, 0.72, 1.08)
    local n, best = 1, math.huge
    for k = 1, 3 do
      local e = math.abs(math.log(rps / (k * MG_RPS) / want))
      if e < best - 1e-9 then n, best = k, e end
    end
    -- 放速下限：一般不低于想要的速度的八成；射速刚过门槛的炮（XM301 每秒 25 发，12-03 照真炮改成 1500 发 / 分）一份录音要放到 0.56 倍才对得上射速，
    --   放到 0.55 倍为止（再慢就不像炮了）
    local exact = rps / (n * MG_RPS)
    local sp = math.clamp(exact, math.max(0.55, math.min(exact, math.max(0.58, want * 0.8))), want * 1.2)
    return n, sp, math.clamp((cal - 0.14) * 60, 0, 6)
  end
  G.gunFastPlan = fastPlan   -- 测试用
  local function fastStart(w, p)   -- 开真录音的循环；录音没载上返回 nil
    local ids, cfg = REAL.minigun, SL.minigun
    if not ids or #ids == 0 or not cfg or not cfg.cut then return nil end
    local n, sp, low = fastPlan(w)
    local holder = p and part(nil, V(0.2, 0.2, 0.2), CFrame.new(p), RGB(0, 0, 0), Enum.Material.SmoothPlastic, 1) or nil
    if holder then holder.Name = "GunLoop" end
    local g = { real = true, holder = holder, voices = {}, sp = sp, n = n, low = low, vol = (holder and 1.0 or 0.5) / math.sqrt(n) }
    local r0 = math.random(#ids)
    for k = 1, n do
      local rid = ids[(r0 + k - 2) % #ids + 1]
      local cut = cfg.cut[tonumber(string.match(rid, "%d+$")) or 0]
      if not cut then
        for _, v in ipairs(g.voices) do v:Destroy() end
        if holder then holder:Destroy() end
        return nil
      end
      local v = Instance.new("Sound")
      v.Name = "GunLoop"
      v.SoundId = rid
      if holder then outside(v) end
      v.RollOffMinDistance, v.RollOffMaxDistance = 60, 3000
      v.PlaybackRegionsEnabled = true
      v.PlaybackRegion = NumberRange.new(0, cut.len)
      v.LoopRegion = NumberRange.new(cut.loop[1], cut.loop[2])
      v.Looped = true
      v.PlaybackSpeed = sp
      v.Volume = g.vol
      local eq = Instance.new("EqualizerSoundEffect")
      eq.LowGain, eq.MidGain, eq.HighGain = low, 0, holder and -2 or 0
      eq.Parent = v
      v.Parent = holder or SoundService
      -- 第一份从头放（录音开头是自然的头两发）；后面几份从循环段里错开 1/n 发的地方起
      local per = (cut.loop[2] - cut.loop[1]) / math.max(1, math.floor((cut.loop[2] - cut.loop[1]) * MG_RPS + 0.5))
      v.TimePosition = (k == 1) and 0 or (cut.loop[1] + per * (k - 1) / n)
      if w.spin then   -- 转管炮（12-19，AirDefs 的 spin）：炮管从慢转到满射速——声音也从低往上「嗡」地涨上去（服务器那边头几发同样慢）
        v.PlaybackSpeed = sp * 0.6
        TweenService:Create(v, TweenInfo.new(w.spin, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { PlaybackSpeed = sp }):Play()
      end
      v:Play()
      g.voices[k] = v
      if k == 1 then g.rid, g.cut = rid, cut end
    end
    return g
  end
  local function fastStop(g)   -- 松开：循环停，放最后一发起到回声完的那截，放完连同挂它的零件一起收掉
    local tl = g.voices[1]
    for k = 2, #g.voices do g.voices[k]:Destroy() end
    tl:Stop()
    tl.Looped = false
    tl.PlaybackRegion = NumberRange.new(g.cut.tail, g.cut.len)
    tl.Volume = g.vol * math.sqrt(g.n)
    tl.TimePosition = g.cut.tail
    tl:Play()
    local holder = g.holder
    task.delay((g.cut.len - g.cut.tail) / g.sp + 0.3, function()
      tl:Destroy()
      if holder then holder:Destroy() end
    end)
  end
  function G.gunLoop(key, gid, p, on)
    local w0 = AD.W[gid or ""]
    if on and w0 and (w0.rate or 0) >= 0.045 and G.gunClock(key, "ac", p, true, w0.rate, w0.cal) then
      on = false   -- 射得慢的（一秒不到 22 发：直升机的 M230、2A42、M197……）改成一发一发放真录音（下面 G.gunClock）：这一挺的循环声停掉
    elseif not on then
      G.gunClock(key, nil, nil, false)   -- 松开：一发一发放的那挺也停（最后一发的回声照样拖完）
    end
    local g = guns[key]
    if g and (not on or g.gid ~= gid) then
      if g.real then
        fastStop(g)
      else
        g.snd:Destroy()
        if g.holder then g.holder:Destroy() end
      end
      guns[key], g = nil, nil
    end
    if not on then return end
    local w = AD.W[gid or ""]
    if not w then return end
    if not g then
      g = fastStart(w, p)
      if not g then
        local holder = p and part(nil, V(0.2, 0.2, 0.2), CFrame.new(p), RGB(0, 0, 0), Enum.Material.SmoothPlastic, 1) or nil
        local snd = makeSound(gunLayer(w), holder or SoundService, { vol = holder and 0.9 or 0.42, rmin = 60, rmax = 3000 })
        g = { snd = snd, holder = holder }
      end
      g.gid = gid
      guns[key] = g
    elseif p and g.holder then
      g.holder.CFrame = CFrame.new(p)
    end
    g.till = (key == "me") and math.huge or (os.clock() + 0.25)   -- 别人的：0.25 秒没再收到炮弹就停（服务器每 0.1 秒发一发）
  end
  G.gunLoopState = function() return guns end   -- 测试用
  local function stepGuns()
    local t = os.clock()
    for k, g in pairs(guns) do
      if t > g.till then G.gunLoop(k, nil, nil, false) end
    end
  end

  ---------------------------------------------------------------- 车上的机枪、机关炮，慢的航炮（用户 11-28「机枪机炮的音效不太好听」，照战雷）
  --   原来每一发放一次「打一枪」的录音（重机枪单发拉快一点），一秒十来发叠在一起、又被每 0.1 秒 8 个的上限掐掉一些：节奏乱、声音薄；
  --   自己开车打的并列机枪放的还是步枪声，服务器回来的那一发又在枪口响一遍。现在（录音见 SoundLib 的 mg762、bmg50）：
  --   · 并列机枪 mg762：真录音的整段连发循环（一挺一个 Sound，循环其中整数发的那一段），松开放最后一发起到回声完的那截
  --   · 大口径机枪 mg127 / mg145、机关炮 ac：巴雷特 .50 单发一发一发按射速放（14.5 慢一成，机关炮按口径放慢、更低沉）；每打一发，
  --     前一发很快淡掉（只留开头那一下），最后一发不淡、回声拖完——松开扳机就是一声带回声的收尾；一挺 4 个 Sound 轮流用，不每发新建
  --   别人的：服务器每一发一个事件，同一挺按 key（机关炮：车的 id）或位置（14 格内、同一类）认，停了一阵算松开；网络一帧里挤进来的
  --     几发按射速一发一发排开放（最多欠 3 发，多的不补）。慢的航炮（服务器不是每发都发）按射速自己打拍子（G.gunClock）
  --   同时最多 GS_MAX 挺在响（满了顶掉离镜头最远的那挺），远过 GS_FAR 的不响；录音没载上返回 false（调用的照旧放原来的声音）
  local GS_MAX, GS_FAR, GS_N = 8, 1900, 4
  local GS_RATE = { mg762 = 0.08, mg127 = 0.11, mg145 = 0.1, ac = 0.2 }   -- 没带射速时按类别（VehDefs：coax 0.08、hmg 0.11、kpvt 0.1）
  local gsList, gsPool = {}, { shot = {}, loop = {} }
  G.gunSndState = function() return gsList end   -- 测试用
  local function shotTone(cls, cal)   -- 单发的速度（音高）、音量、低音（分贝）
    if cls == "mg127" then return 1, 1, 0 end
    if cls == "mg145" then return 0.9, 1.1, 1 end
    local c = cal or 0.18   -- 机关炮、航炮：VehDefs / AirDefs 的 cal（0.14 约 20 毫米 … 0.22 约 30 毫米）
    return math.clamp(0.95 - (c - 0.12) * 3.5, 0.55, 0.9), 1.25, 3
  end
  G.gunShotTone = shotTone   -- 测试用
  local function gsRelease(g)   -- 收回池里（打完了、回声也完了，或者被顶掉）
    for _, sd in ipairs(g.voices) do sd:Stop() end
    g.holder.CFrame = CFrame.new(0, -2600, 0)
    local i = table.find(gsList, g)
    if i then table.remove(gsList, i) end
    table.insert(gsPool[g.kind], g)
  end
  local function gsGet(kind, key, cls, p)
    for _, g in ipairs(gsList) do
      if g.kind == kind and g.cls == cls then
        if key ~= nil then
          if g.key == key then return g end
        elseif g.key == nil and g.p and p and (g.p - p).Magnitude < 14 then
          return g
        end
      end
    end
    local cp = cam.CFrame.Position
    local d = p and (p - cp).Magnitude or 0
    if d > GS_FAR then return nil end
    if #gsList >= GS_MAX then   -- 满了：顶掉最远的那挺（这一挺比它还远就不响）
      local far, fd = nil, -1
      for _, g in ipairs(gsList) do
        local gd = g.p and (g.p - cp).Magnitude or 0
        if gd > fd then far, fd = g, gd end
      end
      if not far or fd <= d then return nil end
      gsRelease(far)
    end
    local g = table.remove(gsPool[kind])
    if not g then
      g = { kind = kind, voices = {}, eqs = {},
        holder = part(nil, V(0.2, 0.2, 0.2), CFrame.new(0, -2600, 0), RGB(0, 0, 0), Enum.Material.SmoothPlastic, 1) }
      g.holder.Name = "GunSnd"
      for i = 1, (kind == "shot") and GS_N or 2 do   -- 单发：轮流用的 4 个；循环：循环那个 + 收尾那个
        local sd = Instance.new("Sound")
        sd.RollOffMinDistance, sd.RollOffMaxDistance = 40, 2600
        local eq = Instance.new("EqualizerSoundEffect")
        eq.LowGain, eq.MidGain, eq.HighGain = 0, 0, 0
        eq.Parent = sd
        sd.Parent = g.holder
        g.voices[i], g.eqs[i] = sd, eq
      end
    end
    local t = os.clock()
    g.key, g.cls, g.p, g.own = key, cls, p, nil
    g.i, g.pend, g.nextT, g.lastT, g.lastShot, g.till, g.on = 0, 0, 0, t, t, nil, false
    g.fade, g.live, g.vb, g.shots, g.tails = {}, {}, {}, 0, 0
    table.insert(gsList, g)
    return g
  end
  -- 远处的高音被吃掉、近处刚炸过发闷（Shock.lua 的 G.muffle）、自己在车里 / 炮长镜里打的闷一点：返回 高音分贝、音量倍数
  local function gsHi(g)
    local d = g.p and (g.p - cam.CFrame.Position).Magnitude or 0
    local muf = G.muffle and G.muffle() or 0
    local inside = (g.own and ((G.interiorOn and G.interiorOn()) or (G.drive and G.drive.sight))) and -6 or 0
    return math.max(-80, -math.min(18, d / 90) - 34 * muf + inside), 1 - 0.55 * muf
  end
  local function gsShoot(g, t)   -- 单发：轮到的那个 Sound 从头放；前一发开始淡掉
    local ids = REAL.bmg50
    if not ids or #ids == 0 then return end
    g.i = g.i % GS_N + 1
    local v, eq = g.voices[g.i], g.eqs[g.i]
    local id = ids[(g.i - 1) % #ids + 1]   -- 四条录音轮着（同一挺每一发不完全一样）
    if v.SoundId ~= id then v.SoundId = id end
    local hi, mv = gsHi(g)
    v:Stop()
    v.TimePosition = 0
    v.PlaybackSpeed = g.sp * (0.985 + 0.03 * math.random())
    v.Volume = math.min(10, g.vol * mv)
    eq.LowGain, eq.HighGain = g.low, hi
    v:Play()
    g.fade[g.i], g.live[g.i], g.vb[g.i] = nil, true, v.Volume
    local pi = (g.i - 2) % GS_N + 1   -- 前一发：只留开头那一下（最后一发没有后一发接它，回声拖完）
    if g.live[pi] and not g.fade[pi] then g.fade[pi] = t end
    g.lastShot = t
    g.shots += 1
  end
  local function gsLoopStart(g)   -- 并列机枪按下：随机挑一条连发录音，从头放（头两发是自然的起头），到循环段尾跳回循环段头
    local ids = REAL.mg762
    local cfg = SL.mg762
    if not ids or #ids == 0 or not cfg or not cfg.cut then return false end
    local rid = ids[math.random(#ids)]
    local num = tonumber(string.match(rid, "%d+$"))
    local cut = num and cfg.cut[num]
    if not cut then return false end
    g.rid, g.cut = rid, cut
    g.sp = math.clamp((60 / g.rate) / ((cfg.rpm and cfg.rpm[num]) or 750), 0.9, 1.12)   -- 按这挺枪的射速微调（7.62 并列机枪多在 650～800 发 / 分）
    g.vol = (cfg.vol or 1) * (g.own and 0.85 or 1)
    local v, eq = g.voices[1], g.eqs[1]
    local hi, mv = gsHi(g)
    v:Stop()
    v.SoundId = rid
    v.PlaybackRegionsEnabled = true
    v.PlaybackRegion = NumberRange.new(0, cut.len)
    v.LoopRegion = NumberRange.new(cut.loop[1], cut.loop[2])
    v.Looped = true
    v.PlaybackSpeed = g.sp
    v.Volume = math.min(10, g.vol * mv)
    eq.LowGain, eq.HighGain = 1, hi
    v.TimePosition = 0
    v:Play()
    g.on = true
    return true
  end
  local function gsLoopStop(g, t)   -- 松开：循环停，接着放同一条录音里最后一发起到回声完的那截
    g.on = false
    local v, tl, eq = g.voices[1], g.voices[2], g.eqs[2]
    v:Stop()
    local hi, mv = gsHi(g)
    tl:Stop()
    tl.SoundId = g.rid
    tl.Looped = false
    tl.PlaybackRegionsEnabled = true
    tl.PlaybackRegion = NumberRange.new(g.cut.tail, g.cut.len)
    tl.PlaybackSpeed = g.sp
    tl.Volume = math.min(10, g.vol * mv)
    eq.LowGain, eq.HighGain = 1, hi
    tl.TimePosition = g.cut.tail
    tl:Play()
    g.lastShot = t
    g.tails += 1
  end
  -- 机枪 / 机关炮开了一发（车上、工事上的；自己打的在 Drive.lua 本地马上放，服务器回来的那一发跳过）：
  --   key 哪一挺（自己的 "me:武器"、别人的机关炮 "v车 id"；nil 按位置认），cls 类别（VehDefs 的 snd：mg762 / mg127 / mg145；机关炮 "ac"），
  --   p 枪口，rate 射击间隔（秒），cal 口径（机关炮定音高），own 自己打的。放了（或者太远、挤不下不放）返回 true；录音没载上返回 false
  function G.gunSnd(key, cls, p, rate, cal, own)
    local loop = cls == "mg762"
    local need = REAL[loop and "mg762" or "bmg50"]
    if not need or #need == 0 or typeof(p) ~= "Vector3" then return false end
    local t = os.clock()
    local g = gsGet(loop and "loop" or "shot", key, cls, p)
    if not g then return true end   -- 太远、挤不下：不响（也不放原来那声）
    g.p, g.own, g.lastT = p, own, t
    g.holder.CFrame = CFrame.new(p)
    local grp = own and SG.master or SG.out
    if SG.out and g.grp ~= grp then
      g.grp = grp
      for _, v in ipairs(g.voices) do pcall(function() v.SoundGroup = grp end) end
    end
    g.rate = rate or g.rate or GS_RATE[cls] or 0.1
    if loop then
      g.timeout = own and (g.rate * 1.3 + 0.03) or math.max(0.16, g.rate * 1.6 + 0.05)   -- 别人的：网络一帧帧来，多等一点
      if not g.on and not gsLoopStart(g) then
        gsRelease(g)
        return false
      end
      return true
    end
    g.sp, g.vol, g.low = shotTone(cls, cal)
    if own then g.vol *= 0.85 end
    g.till = nil
    g.pend = math.min(g.pend + 1, 3)
    if t >= g.nextT then
      gsShoot(g, t)
      g.pend -= 1
      g.nextT = t + g.rate * 0.85
    end
    return true
  end
  -- 自己松开扳机（Drive.lua：这一帧没按住了）：并列机枪的循环马上停、放收尾（不等超时，不多响一两发）
  function G.gunSndOff(key)
    for _, g in ipairs(gsList) do
      if g.key == key and g.kind == "loop" and g.on then gsLoopStop(g, os.clock()) end
    end
  end
  -- 按射速自己打拍子（慢的航炮：服务器不是每一发都发事件）：on 时开着——自己的（key "me"，p nil 在耳边）一直开到 off，别人的 0.25 秒没再收到就停
  function G.gunClock(key, cls, p, on, rate, cal)
    if not on then
      for _, g in ipairs(gsList) do if g.key == key and g.till then g.till = 0 end end
      return true
    end
    if not (REAL.bmg50 and #REAL.bmg50 > 0) then return false end
    local t = os.clock()
    local g = gsGet("shot", key, cls, p)
    if not g then return true end
    g.p = p
    if p then g.holder.CFrame = CFrame.new(p) end
    g.rate = rate or 0.1
    g.sp, g.vol, g.low = shotTone(cls, cal)
    if key == "me" then g.vol *= 0.7 end
    if not g.till or g.till < t then g.nextT = t end   -- 刚按下：马上打第一发
    g.till = (key == "me") and math.huge or (t + 0.25)
    g.lastT = t
    return true
  end
  local function stepGunSnd()
    if #gsList == 0 then return end
    local t = os.clock()
    for i = #gsList, 1, -1 do
      local g = gsList[i]
      if not g.p then g.holder.CFrame = cam.CFrame end   -- 自己开的飞机：在耳边
      if g.kind == "shot" then
        if g.till then   -- 打拍子
          if t <= g.till and t >= g.nextT then
            gsShoot(g, t)
            g.nextT = math.max(g.nextT + g.rate, t - g.rate * 0.5)
          end
        elseif g.pend > 0 and t >= g.nextT then   -- 欠着的（一帧里挤进来的）
          gsShoot(g, t)
          g.pend -= 1
          g.nextT = t + g.rate * 0.85
        end
        local fl = math.clamp(g.rate * 1.8, 0.03, 0.22)   -- 淡掉要多久（四个 Sound 轮一圈之前淡完）
        for k = 1, GS_N do
          local f = g.fade[k]
          if f then
            local q = 1 - (t - f) / fl
            if q <= 0 then
              g.voices[k]:Stop()
              g.fade[k], g.live[k] = nil, false
            else
              g.voices[k].Volume = (g.vb[k] or g.vol) * q * q
            end
          end
        end
        local busy = (g.till and t <= g.till) or g.pend > 0
        if not busy and t - g.lastShot > 3.6 / g.sp then gsRelease(g) end   -- 打完了、最后一发的回声也完了
      else   -- 循环（并列机枪）
        if g.on and t - g.lastT > g.timeout then gsLoopStop(g, t) end
        if g.on then   -- 跟着距离、震荡变
          local hi, mv = gsHi(g)
          g.voices[1].Volume = math.min(10, g.vol * mv)
          g.eqs[1].HighGain = hi
        elseif t - g.lastShot > (g.cut.len - g.cut.tail) / g.sp + 0.3 then
          gsRelease(g)
        end
      end
    end
  end

  -- 镜头上的震屏和开枪后坐（用户 11-18：提高手感）
  --   Roblox 自带的镜头（步行时）每帧从「现在的朝向」接着算：往 cam.CFrame 上加的俯仰、偏航会一直留下。原来震屏每帧加全量，
  --   炸一下准星就被甩到别处（随机游走）；后坐每发一下子跳 1～1.7°、不回落，一梭子打完视线往上飘四五十度。现在分两份：
  --   · 一下就回来的（震屏、后坐的「踢」——弹簧，约 0.03 秒到顶、0.15 秒回到原处）：步行时每帧只加这一帧的增量，晃完视线回到原处；
  --     开车、开飞机是脚本镜头（每帧重新摆），照旧加全量。横滚每帧都被 Roblox 镜头摆正，加全量
  --   · 留下来的（后坐的上抬、左右飘）：几帧里平滑加上去（不是一下跳），要自己往下压枪
  do   -- 震屏、后坐的二十来个状态关在这个块里（B 第八十二包：Fx.init 的局部变量到了 Lua 的 200 个上限）；对外只有 G.shake、G.recoil 这些
  local trauma = 0
  function G.shake(a) if G.noShake then return end trauma = math.min(1, trauma + a) end   -- 设置里关了镜头晃动（Settings.lua）
  local pp, py, pr, vp, vy, vr = 0, 0, 0, 0, 0, 0   -- 踢：俯仰、偏航、横滚（弧度）和角速度
  local climbP, climbY = 0, 0                       -- 还没加上去的上抬、左右飘
  local aP, aY = 0, 0                               -- 步行时已经加进镜头朝向里的「一下就回来的」那份
  local SPR = 30                                    -- 弹簧角频率（临界阻尼）
  -- 什么时候加（用户 11-21：边走边开枪后坐力是往下的）：步行时在镜头模块之后、记录仪晃动（Bodycam，Camera + 5）之前加——
  --   原来在最后（Last）加，记录仪下一帧开头还原晃动时发现镜头被动过就不还原，它那份总是往下的低头晃动每帧都留在镜头里，
  --   边走边打一路往下压。开车、开飞机的脚本镜头每帧重新摆，还是要在最后加（IAShakeLate）
  local tP, tY, tR, live = 0, 0, 0, false
  pcall(function()
    RunService:BindToRenderStep("IAShakeLate", Enum.RenderPriority.Last.Value, function()
      if live and cam.CameraType == Enum.CameraType.Scriptable then cam.CFrame = cam.CFrame * CFrame.Angles(tP, tY, tR) end
    end)
  end)
  pcall(function()
    RunService:BindToRenderStep("IAShake", Enum.RenderPriority.Camera.Value + 2, function(dt)
      dt = math.min(dt, 0.1)
      live = false
      if trauma <= 0.002 and climbP == 0 and climbY == 0 and math.abs(pp) + math.abs(py) + math.abs(pr) + math.abs(vp) + math.abs(vy) + math.abs(vr) < 1e-5
        and aP == 0 and aY == 0 then
        pp, py, pr, vp, vy, vr = 0, 0, 0, 0, 0, 0
        return
      end
      live = true
      local n = math.max(1, math.ceil(dt / (1 / 240)))   -- 弹簧分小步算（帧率低时不发散）
      local h = dt / n
      for _ = 1, n do
        vp += (-SPR * SPR * pp - 2 * SPR * vp) * h
        vy += (-SPR * SPR * py - 2 * SPR * vy) * h
        vr += (-SPR * SPR * pr - 2 * SPR * vr) * h
        pp += vp * h
        py += vy * h
        pr += vr * h
      end
      local sP, sY, sR = 0, 0, 0
      if trauma > 0.002 then
        local s = trauma * trauma
        local t = os.clock() * 26
        sP, sY, sR = math.noise(t, 1.7) * 0.05 * s, math.noise(t, 5.3) * 0.05 * s, math.noise(t, 9.1) * 0.03 * s
        trauma = math.max(0, trauma - dt * 1.6)
      else
        trauma = 0
      end
      tP, tY, tR = pp + sP, py + sY, pr + sR
      local f = 1 - math.exp(-dt * 40)   -- 上抬几帧里加完（60 帧时一帧加一半）
      local cP, cY = climbP * f, climbY * f
      climbP -= cP
      climbY -= cY
      if math.abs(climbP) < 1e-6 then climbP = 0 end
      if math.abs(climbY) < 1e-6 then climbY = 0 end
      if cam.CameraType == Enum.CameraType.Scriptable then
        aP, aY = 0, 0   -- 脚本镜头：IAShakeLate 在最后加全量
      else
        cam.CFrame = cam.CFrame * CFrame.Angles(cP + tP - aP, cY + tY - aY, tR)
        aP, aY = tP, tY
        if math.abs(aP) < 1e-6 and math.abs(aY) < 1e-6 and trauma == 0 then aP, aY = 0, 0 end
      end
    end)
  end)
  -- 开枪的后坐：up 每发留下来的上抬（度）、side 左右飘、punch 一下就回来的踢、roll 踢的横滚；开镜（ads）上抬 × 0.45、踢 × 0.45
  --   （开着 3.5 倍镜，同样的角度看着大三倍多）；一梭子的头一发 × 0.55，越打越大，第五发起 × 1.15（点射稳、扫射飘）；
  --   左右飘按一梭子里慢慢摆（每梭子起点随机），不是每发乱跳
  local RC = { m4 = { up = 0.3, side = 0.12, punch = 1.0, roll = 0.5 }, sniper = { up = 1.8, side = 0.35, punch = 3.4, roll = 1.2 } }
  local burstN, lastShot, driftPh = 0, 0, 0
  function G.kick(w, ads, id)
    local d = w.dmg or 20
    local rc = w.rc or RC[id or ""] or { up = d * 0.012, side = d * 0.0045, punch = d * 0.04, roll = 0.5 }   -- w.rc：改枪按后坐力控制改过的
    local t = os.clock()
    if t - lastShot > (w.rate or 0.1) * 2.5 + 0.08 then
      burstN = 0
      driftPh = math.random() * 2 * math.pi
    end
    lastShot = t
    burstN += 1
    local k = math.min(1.15, 0.55 + 0.15 * (burstN - 1)) * (ads and 0.45 or 1)
    local r = math.rad
    climbP += r(rc.up) * k * (0.85 + math.random() * 0.3)
    climbY += r(rc.side) * k * (math.sin(driftPh + burstN * 0.55) * 0.8 + (math.random() - 0.5) * 0.9)
    local v0 = r(rc.punch) * (ads and 0.45 or 1) * SPR * math.exp(1)   -- 临界阻尼弹簧：初速 v0 的峰值 = v0 / (ω·e)
    vp += v0 * (0.9 + math.random() * 0.2)
    vy += v0 * 0.25 * (math.random() - 0.5)
    vr += r(rc.roll) * (ads and 0.5 or 1) * SPR * math.exp(1) * (math.random() - 0.5) * 2
  end
  end

  ---------------------------------------------------------------- 曳光、枪口火光

  -- 机枪曳光（用户 11-29「机枪弹到改成红色细长线条的那种吧然后移动速度快一点」）：红色的一道细长线，照真初速飞
  --   （原来是橙黄的粗短梭子、每秒 640～900 格，慢慢飘过去）。车上的机枪自己打是武器名（coax、hmg、pkt、kpvt），别人打的服务器给 fx（lmg）
  local MGRED = RGB(255, 44, 30)
  local TRACER = { m4 = RGB(255, 220, 140), rifle = RGB(255, 220, 140), lmg = MGRED, sniper = RGB(255, 245, 210),
    hmg = MGRED, coax = MGRED, pkt = MGRED, kpvt = MGRED }
  -- r 芯的半径、len 一道多长（格）、glow 外面那层淡红光晕的粗细、speed 每秒飞多少格（2.8 格 = 1 米：7.62 毫米约 820 米 / 秒、12.7 毫米约 850、
  --   14.5 毫米约 1000）；长度按一帧半飞的距离取，60 帧时一帧挪 38～47 格，前后两帧的线接得上、看着是一道光不是一颗颗点
  local MG762 = { r = 0.1, len = 56, glow = 0.42, speed = 2300, mg = true, bal = require(game:GetService("ReplicatedStorage"):WaitForChild("Ballistics")) }
  local HEAVY = { lmg = MG762, coax = MG762, pkt = MG762, hmg = { r = 0.13, len = 64, glow = 0.52, speed = 2400, mg = true },
    kpvt = { r = 0.14, len = 70, glow = 0.56, speed = 2800, mg = true } }
  -- 一卡一卡（用户 11-18）：几十个机器人一起开枪，每一发都新建曳光、枪口火、灯光、弹着点的灰——一秒几百个零件加补间。
  --   别人打的：枪口离镜头 900 格外、弹道也没从镜头 300 格内擦过的不画；350 格外的只画曳光（不点灯、没有枪口火球和弹着灰）；
  --   画全套的每秒最多 50 发（多出来的也只画曳光）。自己打的照旧全画
  local gunTok, gunTokT = 50, 0
  local impact, probeAt, wallTint   -- 弹着点（下面「弹着点」一节）
  -- 曳光池（11-27 审查 14：原来每发新建一个 Neon 零件 + 补间再 Debris，机枪扫射时这是「每帧新建实例」里剩下最大的一块）：
  --   按样子（武器：颜色、粗细；光晕、跳弹各一组）分组，每组最多 TR_CAP 根零件轮着用；飞的时候每帧一起挪（BulkMoveTo），
  --   飞到了挪回地底下藏着、还回组里。零件还是 ClientFx 的直接子零件：画中画（ScopePip）照样克隆它们画曳光（一组的零件不换样子，
  --   画中画里克隆的那份颜色、粗细才对得上）。
  --   11-27 复核：一组原来最多 32 根、满了顶掉最早的那根（快飞到目标的那根半路没了）——「lmg」一组挤着别人车上的并列机枪、大机枪（VehDefs 的
  --   coax / hmg 都是 fx = "lmg"）、工事和舰上的机枪、步兵机枪，「rifle」一组是所有机器人步兵：并列机枪每秒 12.5 发、打远处一挺就有十几根在飞，
  --   三挺就满了；自己打的也跟别人挤一组、会被顶掉。现在：一组最多 96 根（跳弹 16；上限只管同时在飞的根数，藏在地底下的零件不画）；
  --   自己打的单独一组（键后面加 _me：不会被别人的顶掉）；满了顶离镜头最远的那根（看得最不清楚的）
  local TR_HIDE = CFrame.new(0, -2600, 0)
  local TR_CAP = { ric = 16 }
  local TR_CAP0 = 96
  local trFree, trN, trAct = {}, {}, {}   -- 组 → 空着的零件；组 → 一共几根；正在飞的（按开始的先后）
  local trParts, trCfs = {}, {}
  G.tracerPool = function() return trFree, trN, trAct, TR_CAP0 end   -- 测试用
  -- 一根曳光：key 组、size、col、tr0 起始透明度（tr1 飞到时的透明度：跳弹越飞越淡）、p0 起点（零件中心）、du 方向、travel 中心走多远、dur 几秒
  --   arc：车上机枪的真弹道（12-02 晚，Ballistics.mgAt：{ p0 出膛点, u 出膛方向, m 弹, half 半长 }），尾巴跟着弹走、头在前面半根；
  --   wk：机枪曳光离镜头远了按屏幕像素加粗（{ r0 芯的粗细, len }；不到一个像素就看不见了——用户「机枪弹效果不明显」）
  local function streak(key, size, col, tr0, p0, du, travel, dur, tr1, arc, wk)
    local free = trFree[key]
    if not free then
      free = {}
      trFree[key], trN[key] = free, 0
    end
    local p = table.remove(free)
    if not p then
      if trN[key] >= (TR_CAP[key] or TR_CAP0) then   -- 这一组用满了：顶掉这一组离镜头最远的那根
        local cp = cam.CFrame.Position
        local far, fi, fd = nil, nil, -1
        for i, r in ipairs(trAct) do
          if r.key == key then
            local dd = (r.p.Position - cp).Magnitude
            if dd > fd then far, fi, fd = r, i, dd end
          end
        end
        if far then
          p = far.p
          table.remove(trAct, fi)
        end
      end
      if not p then
        p = part(nil, size, TR_HIDE, col, Enum.Material.Neon, tr0)
        p.Name = "Tracer"
        -- 用户 11-28「然后目前机枪打出去的子弹是长方柱」：原来就是一根方截面的霓虹长条（大机枪 0.32 × 0.32 × 30 格，外面再套一根方的光晕），
        --   镜头近的时候看得出四条棱、两头平的。套一个球形网格（SpecialMesh Sphere：跟着零件大小拉成细长的椭球）——截面是圆的、两头收尖，
        --   像战雷里一道发亮的曳光；光晕那根也是圆的、两头虚。网格画中画（ScopePip 克隆进视口框）照样画得出来（光带 Beam 画不出）
        local mesh = Instance.new("SpecialMesh")
        mesh.MeshType = Enum.MeshType.Sphere
        mesh.Parent = p
        trN[key] += 1
      end
    end
    if p.Size ~= size then p.Size = size end
    if p.Color ~= col then p.Color = col end
    if p.Transparency ~= tr0 then p.Transparency = tr0 end
    p.CFrame = CFrame.lookAt(p0, p0 + du)
    trAct[#trAct + 1] = { p = p, key = key, p0 = p0, du = du, travel = math.max(0, travel), dur = math.max(0.02, dur), t0 = os.clock(), tr0 = tr0, tr1 = tr1,
      arc = arc, wk = wk, k = 1 }
  end
  VL.onStep(function(_, now)
    if #trAct == 0 then return end
    local k, i = 0, 1
    local cm = workspace.CurrentCamera
    local camP = cm and cm.CFrame.Position or Vector3.zero
    -- 一个像素多宽（弧度）：曳光离镜头 d 格时芯至少画 1.6 个像素粗（开镜视场小，同样远画得细）
    local pxA = cm and (2 * math.tan(math.rad(cm.FieldOfView) * 0.5) / math.max(cm.ViewportSize.Y, 1)) or 0.0013
    while i <= #trAct do
      local r = trAct[i]
      local u = (now - r.t0) / r.dur
      k += 1
      trParts[k] = r.p
      if now - r.t0 > r.dur + 0.05 then   -- 飞到了（同原来多留 0.05 秒）：藏起来、还回组里
        trCfs[k] = TR_HIDE
        table.insert(trFree[r.key], r.p)
        table.remove(trAct, i)
      else
        u = math.min(1, u)
        local c, du = nil, r.du
        if r.arc then
          local A = r.arc
          local pos, vel = MG762.bal.mgAt(A.p0, A.u, A.m, r.dur * u)
          du = (vel.Magnitude > 1e-3) and vel.Unit or r.du
          c = pos + du * A.half
        else
          c = r.p0 + r.du * (r.travel * u)
        end
        trCfs[k] = CFrame.lookAt(c, c + du)
        local wk = r.wk
        if wk then
          local dk = math.clamp((c - camP).Magnitude * pxA * wk.px / wk.r0, 1, 60)
          if math.abs(dk - r.k) > r.k * 0.15 then
            r.k = dk
            r.p.Size = V(wk.r0 * dk, wk.r0 * dk, wk.len)
          end
        end
        if r.tr1 then
          local a = r.tr0 + (r.tr1 - r.tr0) * u
          if math.abs(a - r.p.Transparency) > 0.03 then r.p.Transparency = a end
        end
        i += 1
      end
    end
    for j = k + 1, #trParts do trParts[j], trCfs[j] = nil, nil end
    workspace:BulkMoveTo(trParts, trCfs, Enum.BulkMoveMode.FireCFrameChanged)
  end)
  local IMPK = { hmg = 2.2, coax = 1.9, pkt = 1.9, kpvt = 2.5, ciws = 2, agun = 2.2, ac = 2.3, sniper = 1.3, lmg = 1.6 }   -- 12-02 晚机枪的弹着点大一档（「机枪弹效果不明显」）   -- 弹着点的大小（按口径：步枪 1）
  -- h：打在什么上面（HitSurf 代号；别人打的服务器给，nil 是什么都没打中；自己打的不给，本地探一下）
  -- pel：霰弹的其余弹丸（只画曳光和弹着点，枪口火、枪声那一发已经有了）
  function G.gunFx(id, a, b, mine, h, quiet, pel, nosnd, sndKey, arc)   -- arc：车上机枪的真弹道 { u, tf, m }（12-02 晚）；nosnd：声音已经放过了（车上的机枪：G.gunSnd 连发循环 / 单发连放）；sndKey：VehDefs 的 snd（mg127 是 12.7 毫米）
    local d = b - a
    local L = d.Magnitude
    if L < 0.5 then return end
    local lite = false
    if not mine then
      local c = workspace.CurrentCamera and workspace.CurrentCamera.CFrame.Position or a
      local da = (a - c).Magnitude
      if da > 350 then
        local u = math.clamp((c - a):Dot(d) / (L * L), 0, 1)
        if da > 900 and (a + d * u - c).Magnitude > 300 then return end
        lite = true
      end
      local now = os.clock()
      gunTok = math.min(50, gunTok + (now - gunTokT) * 50)
      gunTokT = now
      if not lite then
        if gunTok >= 1 then gunTok -= 1 else lite = true end
      end
    end
    local col = TRACER[id] or RGB(255, 220, 140)
    local hv = HEAVY[id]
    local len = math.min(L, hv and hv.len or 14)
    local r = hv and hv.r or 0.12
    local speed = hv and hv.speed or 900
    -- 机枪的曳光离镜头远了不到一个像素（原来别人打的按最近距离最多加粗 3 倍，自己打的不加粗：打远处只看见枪口那一截）——
    --   12-02 晚用户「机枪弹效果…不明显」：每帧按离镜头多远加粗，芯至少 1.6 个像素、光晕 4 个像素（streak 的 wk）
    local du0 = d.Unit
    local tk = (TRACER[id] and id or "x") .. (mine and "_me" or "")   -- 自己打的单独一组（不被别人的顶掉）
    local tFly = L / speed
    local arcA, arcG, durA = nil, nil, nil
    if arc and typeof(arc.u) == "Vector3" and type(arc.tf) == "number" and type(arc.m) == "table" then   -- 真弹道：沿着弧线飞（往下掉、越飞越慢）
      tFly = math.max(0.02, arc.tf)
      local _, vEnd = MG762.bal.mgAt(a, arc.u, arc.m, tFly)
      durA = math.max(0.02, tFly - len / math.max(vEnd.Magnitude, 50))
      arcA = { p0 = a, u = arc.u, m = arc.m, half = len / 2 }
      arcG = { p0 = a, u = arc.u, m = arc.m, half = len * 0.4 }
      du0 = arc.u
    end
    local wkC = hv and hv.mg and { r0 = r, len = len, px = 1.6 } or nil
    -- 不是曳光弹（12-06 夜，arc.nt：弹带里几发才一颗曳光弹，照战雷那辆车的默认弹带）：没有那道光，只有枪口焰和落点
    local noTr = arc ~= nil and arc.nt == true
    if not noTr then
      streak(tk, V(r, r, len), col, hv and 0 or 0.1, a + du0 * (len / 2), du0, L - len, durA or tFly, nil, arcA, wkC)   -- 曳光（池里的零件，每帧挪）
    end
    if hv and not lite and not noTr then   -- 光晕：同一条线上粗一圈、淡
      local wkG = hv.mg and { r0 = hv.glow, len = len * 0.8, px = 4 } or nil
      streak(tk .. "_g", V(hv.glow, hv.glow, len * 0.8), col, 0.7, a + du0 * (len / 2), du0, L - len * 0.9, durA or tFly, nil, arcG, wkG)
    end
    if not lite and not quiet and not pel then   -- 消音器：没有枪口那团火
      if hv and hv.mg and G.mgMuzzle then   -- 车上、工事上的机枪：星形的炮口焰 + 硝烟（用户 11-29「机枪和机炮开火要有特效」）
        local big = id == "hmg" or id == "kpvt" or sndKey == "mg127"
        local sight = mine and G.drive ~= nil and G.drive.sight == true
        G.mgMuzzle(big and "h" or "r", a, du0, id .. (mine and "_me" or ""), sight)
      else
        VL.emit((id == "hmg") and "mzH" or "mzR", 1, CFrame.new(a), 1)   -- 枪口一闪（池化的白点，原来每发一个 Neon 球零件）
      end
      if id ~= "smgsd" and not quiet then flash(a, RGB(255, 196, 120), (hv and hv.mg) and 18 or 14, (hv and hv.mg) and 4 or 3.2, 0.07) end   -- 枪口焰照亮四周（消音的没有）
    end
    -- 弹着点（原来不管打中什么都是一小团灰，打到天上也有）：按打中的东西画，曳光飞到了才出；
    --   远处只画钢甲上的火花（看得见）。打中的零件记下来，飞到时按它现在的位置画（车在走，火花跟着车身）
    if not lite or (h and HitSurf.METAL[h]) then
      local du = d.Unit
      local res = (h or mine) and probeAt(b, du) or nil
      if mine and h == nil and res then h = HitSurf.of(res.Instance, res.Material) end
      if h then
        local hp, rel, nl = nil, nil, nil
        if res then
          hp = res.Instance
          rel, nl = hp.CFrame:PointToObjectSpace(res.Position), hp.CFrame:VectorToObjectSpace(res.Normal)
        end
        local k = IMPK[id] or 1
        local tint = res and wallTint(res.Instance, res.Material) or nil
        task.delay(tFly, function()
          local p, nrm = b, nil
          if hp and hp.Parent then p, nrm = hp.CFrame * rel, hp.CFrame:VectorToWorldSpace(nl) end
          impact(p, du, h, k, nrm, tint)
        end)
      end
    end
    if pel or nosnd then return end
    if mine and (id == "m4" or id == "sniper" or id == "rifle" or id == "qbz191") then   -- 自己开的：耳边叠层的枪声，弹壳过一会儿落地
      G.sfx(quiet and ((id == "sniper") and "sniperSdMe" or "rifleSdMe") or ((id == "sniper") and "sniperMe" or "rifleMe"), nil, { must = true })
      if math.random() < 0.35 then G.sfx("brass", nil, { delay = 0.35 + math.random() * 0.25 }) end
      return
    end
    local snd = (id == "smgsd" or quiet) and "quiet" or ((id == "sniper" or id == "lmg" or id == "pistol") and id or (id == "shotgun" and "sniper") or "rifle")   -- 装了消音器的：闷响；霰弹枪按狙击枪那一声（闷、重）
    G.playSound(snd, a)
  end

  ---------------------------------------------------------------- 爆炸、弹着点
  --   按武器分（服务器 G.explode 给类别 c）：gun 航炮 / 小口径炮弹、nade 手雷 / 炸药、shell 炮弹 / 地雷、rkt 火箭弹、msl 导弹、bomb 炸弹、
  --   flak 高炮空炸、wreck 车 / 飞机 / 舰被击毁；没给的按大小猜。
  --   用户 11-27「光影、炮弹爆炸、机枪打地、坦克爆炸、坦克开炮都要照战雷做」「M3 上要非常丝滑」（规格：战雷 Eagle's Shadow 那一版）——
  --   · 全用 VfxLib 的发射器池：每一层（贴图、颜色、大小曲线）按大小分档常驻一个发射器，挪过去 Emit；不每发新建零件和发射器
  --   · 烟、尘、土块受光照（LightInfluence 1：夜里不再自己发亮成灰白一团，黄昏带太阳的暖色，被火光照成橙色）；火、闪光自己发光
  --     （LightInfluence 0 + Brightness 推过泛光门槛，白天也有暖色光晕）
  --   · 火星、土块、碎屑是白色圆点染色、顺着速度拉成短线（VelocityParallel + Squash），不用八角星（sparkles）和白方块（SquareParticle）
  --   · smoke_main 一颗最多三分之一不透明：土柱、尘幕靠多叠几颗；黑烟用 explosion01_smoke_main（本身深灰）；烟尘跟着风（WindAffectsDrag）
  --   · 远近分档（VfxLib.lod，开镜按视场折算）：400 格内全画，1100 格内减半、不画碎屑，2500 格内只画闪光、火球、几团烟，再远只点灯
  local TX = VL.TX
  local nseq, cseq = VL.ns, VL.cs
  local upCF, lookCF = VL.upCF, VL.lookCF
  local NID = Enum.NormalId
  local UP = V(0, 1, 0)

  -- 地面（HitSurf 代号）：dust 尘土、dust2 散开以后、clod 土块碎石、life 尘土留多久、soot 弹坑焦痕、scorch 焦痕的透明度、
  --   gk 开炮掀起的尘土多少（沙、雪多，石头、木头少；草地 0.45：草皮压着，炮口冲击波掀不起多少土）、
  --   dustK 爆炸的尘量（11-27 审查 4：草地 0.9——榴弹、破甲弹、炸弹照样把草皮下面的土整块掀起来，钢城郊外、公园、训练场几乎全是草地，
  --   原来的 0.5 让最常见的地面上 125 毫米榴弹的土柱只剩一半）、spark 硬地（迸火星、跳弹）、snow 雪、ice 冰、grass 草
  local GPAL = {
    n = { dust = RGB(206, 182, 134), dust2 = RGB(230, 214, 180), clod = RGB(176, 150, 108), life = 1.4, soot = RGB(96, 80, 60), scorch = 0.35, gk = 1.4, dustK = 1 },
    d = { dust = RGB(124, 104, 80), dust2 = RGB(160, 142, 116), clod = RGB(58, 46, 34), life = 1.0, soot = RGB(34, 28, 22), scorch = 0.25, gk = 1.0, dustK = 1 },
    v = { dust = RGB(120, 110, 86), dust2 = RGB(150, 140, 116), clod = RGB(74, 86, 50), life = 0.8, soot = RGB(34, 28, 22), scorch = 0.25, gk = 0.45, dustK = 0.9, grass = true },
    -- 雪（11-28 晚用户「炮弹和炸弹炸到地面没有战雷那种效果 包括机枪打到地面也没有」——现在只剩雪山图：原来全是白的，白雪地上看不出来）：
    --   第二色带一点灰蓝的阴影、焦痕从 0.15 加深到 0.55（炸过的地方一块黑），翻出来的冻土另画（下面 EARTH）
    i = { dust = RGB(238, 242, 248), dust2 = RGB(196, 205, 218), clod = RGB(214, 222, 234), life = 1.3, soot = RGB(44, 38, 33), scorch = 0.55, gk = 1.5, dustK = 1, snow = true },
    j = { dust = RGB(222, 232, 242), dust2 = RGB(236, 242, 248), clod = RGB(210, 224, 236), life = 0.6, soot = RGB(58, 50, 44), scorch = 0.3, gk = 0.4, dustK = 0.4, ice = true },
    r = { dust = RGB(150, 148, 142), dust2 = RGB(186, 184, 178), clod = RGB(104, 102, 98), life = 0.8, soot = RGB(40, 38, 36), scorch = 0.5, gk = 0.35, dustK = 0.8, spark = true },
    c = { dust = RGB(162, 160, 154), dust2 = RGB(198, 196, 190), clod = RGB(124, 122, 116), life = 0.9, soot = RGB(40, 38, 36), scorch = 0.5, gk = 0.35, dustK = 0.8, spark = true },
    o = { dust = RGB(138, 112, 82), dust2 = RGB(170, 146, 114), clod = RGB(176, 140, 96), life = 0.7, soot = RGB(34, 28, 22), scorch = 0.3, gk = 0.3, dustK = 0.7 },
    g = { dust = RGB(200, 210, 210), dust2 = RGB(230, 236, 236), clod = RGB(214, 230, 232), life = 0.5, soot = RGB(40, 38, 36), scorch = 0.5, gk = 0.35, dustK = 0.5, spark = true },
    f = { dust = RGB(120, 104, 86), dust2 = RGB(150, 136, 116), clod = RGB(70, 58, 46), life = 0.6, soot = RGB(34, 28, 22), scorch = 0.3, gk = 0.6, dustK = 0.6 },
  }
  -- 没给材质：雪山按雪、沙漠按沙、别的按土
  local function codeOf(hs)
    if hs and GPAL[hs] then return hs end
    if MapM.NAME == "snow" then return "i" end
    return MapM.DESERT and "n" or "d"
  end
  local function palOf(hs) return GPAL[codeOf(hs)] end
  G.groundPal = palOf
  G.groundCode = codeOf
  -- 一处脚下是什么地（往下探 12 格；残骸、开炮的地面扬尘用）：返回 HitSurf 代号（钢甲上返回 nil）、地面点、射线结果
  local gProbe = RaycastParams.new()
  gProbe.FilterType = Enum.RaycastFilterType.Exclude
  local function groundUnder(p, depth)
    local ex = { FXF }
    if G.viewFolder then ex[#ex + 1] = G.viewFolder end
    if me.Character then ex[#ex + 1] = me.Character end
    gProbe.FilterDescendantsInstances = ex
    local res = workspace:Raycast(p, V(0, -(depth or 20), 0), gProbe)
    if not res then return nil end
    local hs = HitSurf.of(res.Instance, res.Material)
    if res.Material == Enum.Material.Water then hs = "w" end
    if G.fxGroundTest then hs = G.fxGroundTest end   -- 测试用（模拟器的地形射线一律给草地）
    -- 地表皮（赤桥雪谷，VermilionView.lua 的 G.skinLift）：射线打到的是沉在皮下面的体素，看得见的地面是皮——落点挪到皮上
    --   （掉下来的装甲板、栅栏照这个高度落地：照体素的就埋在皮底下了）
    local gpos = res.Position
    if G.skinLift and res.Instance:IsA("Terrain") then gpos = G.skinLift(gpos) end
    return hs, gpos, res
  end
  G.groundUnder = groundUnder
  -- 地面的朝向（地形按高度差分；焦痕贴着坡）
  local function groundNormal(x, z)
    local e = 1.5
    local hx = MapM.height(x + e, z) - MapM.height(x - e, z)
    local hz = MapM.height(x, z + e) - MapM.height(x, z - e)
    return V(-hx, 2 * e, -hz).Unit
  end

  ---------------------------------------------------------------- 弹着点（机枪、步枪、航炮打在东西上）
  -- 用户：枪打在坦克上要有火花。按打中的东西（HitSurf：别人打的服务器给，自己打的本地判）：
  --   钢甲（坦克、步战车、舰艇）——白热的一闪 + 一蓬往外溅的火星（细长、带重力、一下就灭）+ 一小缕青烟，三成子弹跳弹（擦着打的六成：
  --     一小段曳光斜着飞走），「叮」的一声（重机枪、航炮是低一点的「当」）；轻型车、飞机：火星少一点；炮弹直接命中（服务器的 spark）一大团；
  --   地面（11-27 照战雷按地面分）：土——一股土 + 深色碎渣；草地——淡一点的尘 + 草屑；沙——黄沙、细沙粒；雪——白色粉雪 + 冰晶；
  --     冰——一点白雾 + 冰屑（不迸火星）；石头、水泥、沥青——灰尘 + 碎石，一半迸几颗火星、三成一下白闪；木头——木屑；水——细水柱 + 水雾 + 近处一圈涟漪
  --   每种地面两套（步枪一套、12.7 毫米以上大一号：数量 ×1.5、大小 ×1.35、速度 ×1.3），每次打中不用改发射器的属性；
  --   250 格外只画一颗尘，钢甲的火花画到 900 格；每秒最多 40 处，同时活着的弹着点粒子最多 600 颗（VfxLib）
  local SPARK_C = cseq(RGB(255, 250, 225), RGB(255, 132, 36))
  local function impDef(name, o)
    o.cat = "imp"
    VL.def("Imp_" .. name, function() return o end, true)
  end
  impDef("spark", { tex = TX.GLOW, life = { 0.12, 0.36 }, spd = { 22, 60 }, spread = 62, size = nseq(0, 0.3, 0.6, 0.2, 1, 0.05),
    tr = nseq(0, 0, 0.7, 0.15, 1, 1), col = SPARK_C, acc = V(0, -70, 0), drag = 3.5, le = 1, li = 0, bright = 4, vp = true, sq = nseq(0, 2.6, 1, 1.4), z = 0.5, prio = 3 })
  impDef("spark2", { tex = TX.GLOW, life = { 0.18, 0.55 }, spd = { 26, 72 }, spread = 70, size = nseq(0, 0.5, 0.6, 0.32, 1, 0.08),
    tr = nseq(0, 0, 0.7, 0.15, 1, 1), col = SPARK_C, acc = V(0, -70, 0), drag = 3, le = 1, li = 0, bright = 5, vp = true, sq = nseq(0, 2.8, 1, 1.5), z = 0.5, prio = 3 })
  impDef("flash", { tex = TX.GLOW, life = { 0.05, 0.08 }, spd = { 0, 0 }, size = nseq(0, 1.3, 1, 2.4),
    tr = nseq(0, 0, 1, 1), col = cseq(RGB(255, 255, 240), RGB(255, 205, 130)), le = 1, li = 0, bright = 5, z = 1, prio = 1 })
  impDef("flash2", { tex = TX.GLOW, life = { 0.06, 0.1 }, spd = { 0, 0 }, size = nseq(0, 2.6, 1, 4.6),
    tr = nseq(0, 0, 1, 1), col = cseq(RGB(255, 255, 240), RGB(255, 200, 120)), le = 1, li = 0, bright = 6, z = 1, prio = 1 })
  impDef("flash3", { tex = TX.GLOW, life = { 0.08, 0.13 }, spd = { 0, 0 }, size = nseq(0, 5, 1, 10),
    tr = nseq(0, 0, 1, 1), col = cseq(RGB(255, 255, 245), RGB(255, 190, 100)), le = 1, li = 0, bright = 7, z = 1, prio = 1 })
  impDef("smoke", { tex = TX.SMOKE, life = { 0.5, 0.9 }, spd = { 1.5, 4 }, spread = 25, size = nseq(0, 0.5, 1, 2.4),
    tr = nseq(0, 0.55, 1, 1), col = cseq(RGB(150, 150, 146), RGB(118, 118, 116)), acc = V(0, 3, 0), drag = 2, rot = 30, wind = true, prio = 2 })
  -- 地面的尘（n 几颗、sz 三个关键点的大小、life、spd、spread、acc 竖直加速度、drag）
  local IMPD = {
    dirt = { code = "d", n = 3, sz = { 0.6, 2.0, 2.8 }, life = { 0.6, 1.2 }, spd = { 8, 18 }, spread = 22, acc = -8, drag = 2.5 },
    grass = { code = "v", n = 2, sz = { 0.5, 1.6, 2.2 }, life = { 0.5, 1.0 }, spd = { 6, 14 }, spread = 22, acc = -6, drag = 2.5 },
    sand = { code = "n", n = 3, sz = { 0.9, 2.6, 3.8 }, life = { 1.0, 1.8 }, spd = { 8, 20 }, spread = 26, acc = -5, drag = 2.5 },
    snow = { code = "i", n = 4, sz = { 0.8, 2.6, 3.6 }, life = { 1.2, 2.2 }, spd = { 6, 14 }, spread = 30, acc = -2.5, drag = 3 },
    ice = { code = "j", n = 1, sz = { 0.5, 1.0, 1.4 }, life = { 0.5, 0.9 }, spd = { 6, 14 }, spread = 24, acc = -6, drag = 2.5 },
    rock = { code = "r", n = 2, sz = { 0.5, 1.6, 2.2 }, life = { 0.5, 1.0 }, spd = { 7, 16 }, spread = 28, acc = -8, drag = 2.5 },
    wood = { code = "o", n = 1, sz = { 0.5, 1.0, 1.4 }, life = { 0.5, 0.8 }, spd = { 6, 14 }, spread = 24, acc = -8, drag = 2.5 },
  }
  -- 碎渣：白点染色、顺着飞的方向拉成短线（sq 0 的不拉：冰晶）
  local IMPB = {
    chips = { n = 5, col = RGB(58, 46, 34), sz = { 0.22, 0.1 }, life = { 0.35, 0.7 }, spd = { 18, 38 }, acc = -40, drag = 0.5, spread = 30, sq = 1.2 },
    grassBits = { n = 4, col = RGB(78, 96, 52), sz = { 0.25, 0.2 }, life = { 0.6, 1.0 }, spd = { 8, 18 }, acc = -12, drag = 3, spread = 35, sq = 1.2 },
    sandGrain = { n = 6, col = RGB(200, 176, 128), sz = { 0.12, 0.08 }, life = { 0.3, 0.6 }, spd = { 20, 40 }, acc = -40, drag = 0.5, spread = 28, sq = 1.2 },
    snowGlint = { n = 5, col = RGB(250, 252, 255), sz = { 0.1, 0.05 }, life = { 0.6, 1.2 }, spd = { 6, 16 }, acc = -6, drag = 1.5, spread = 40, sq = 0 },
    iceChips = { n = 6, col = RGB(225, 235, 245), sz = { 0.18, 0.1 }, life = { 0.35, 0.7 }, spd = { 20, 40 }, acc = -40, drag = 0.5, spread = 30, sq = 1.2 },
    gravel = { n = 5, col = RGB(104, 102, 98), sz = { 0.2, 0.1 }, life = { 0.35, 0.7 }, spd = { 18, 38 }, acc = -40, drag = 0.5, spread = 32, sq = 1.2 },
    splinter = { n = 6, col = RGB(176, 140, 96), sz = { 0.22, 0.12 }, life = { 0.4, 0.8 }, spd = { 16, 34 }, acc = -36, drag = 0.6, spread = 32, sq = 2 },
  }
  for name, o in pairs(IMPD) do
    VL.def("Imp_" .. name, function(_, v)
      local zs, vs = (v == "L") and 1.35 or 1, (v == "L") and 1.3 or 1
      local P = GPAL[o.code]
      return { tex = TX.SMOKE, life = o.life, spd = { o.spd[1] * vs, o.spd[2] * vs }, spread = o.spread, drag = o.drag, acc = V(0, o.acc, 0), wind = true, rot = 40,
        size = nseq(0, o.sz[1] * zs, 0.4, o.sz[2] * zs, 1, o.sz[3] * zs), tr = nseq(0, 0.25, 0.6, 0.55, 1, 1), col = cseq(P.dust, P.dust2), prio = 2, cat = "imp" }
    end, true)
  end
  for name, o in pairs(IMPB) do
    VL.def("Imp_" .. name, function(_, v)
      local zs, vs = (v == "L") and 1.35 or 1, (v == "L") and 1.3 or 1
      return { tex = TX.GLOW, life = o.life, spd = { o.spd[1] * vs, o.spd[2] * vs }, spread = o.spread, drag = o.drag, acc = V(0, o.acc, 0),
        size = nseq(0, o.sz[1] * zs, 1, o.sz[2] * zs), tr = nseq(0, 0, 0.8, 0.1, 1, 1), col = cseq(o.col), li = 1,
        vp = o.sq > 0, sq = (o.sq > 0) and nseq(0, o.sq, 1, o.sq * 0.7) or nil, prio = 3, cat = "imp" }
    end, true)
  end
  -- 机枪、机关炮打在土、沙、雪、草上（用户 11-29「机炮和机枪打到地面要有高高大大的烟雾粉尘 要很浓」）：原来一小股土、半秒一秒就散，
  --   远处打在哪看不出来。现在照战雷：先窜起一柱浓尘（往上冲、越往上越胀、冲到顶慢慢往下沉），底下铺一团贴地的尘云顺风散开，留三五秒；
  --   var：地面代号 + 口径档（1 步枪弹、2 重机枪、3 机关炮）；颜色按地面（GPAL，雪地是白的粉雪）。连射打在同一片地方：后面几发少喷（dustNear）
  do   -- 局部变量放块里：Fx.init 的局部变量到了 Luau 的 200 个上限（11-29 加尘柱时超了，整个特效模块编译不过）
    -- 机关炮那档（用户 11-29「机炮打到地面效果再强一点」）：尘柱高四成、留得久一点（原来 h 2.1、2.9～4.6 秒）
    local DCOL = { ["1"] = { h = 1, life = { 1.7, 2.8 } }, ["2"] = { h = 1.45, life = { 2.3, 3.6 } }, ["3"] = { h = 2.9, life = { 3.6, 5.6 } } }
    local function dustCols(v)
      local P = GPAL[v:sub(1, 1)] or GPAL.d
      local c0, c1 = P.dust, P.dust2
      if P.snow then c0, c1 = RGB(238, 242, 248), RGB(212, 220, 232) end
      return P, c0, c1, DCOL[v:sub(2, 2)] or DCOL["1"]
    end
    VL.def("Imp_col", function(_, v)
      local P, c0, c1, D = dustCols(v)
      local h = D.h
      -- 机关炮那档（11-29「高度够了宽度不够」「烟冒起的速度快一点」）：散开角 10° → 20°、底下的团大一圈；
      --   初速、阻力都乘 1.5（冲到顶的高度不变，冲上去快一半）
      local ac = v:sub(2, 2) == "3"
      local fk = ac and 1.5 or 1
      return { tex = TX.SMOKE, life = { D.life[1] * P.life, D.life[2] * P.life }, spd = { 15 * h * fk, 32 * h * fk }, spread = ac and 20 or 10, drag = 2.4 * fk,
        acc = V(0, -4, 0), wind = true, rot = 25, wup = true, size = nseq(0, (ac and 1.5 or 0.9) * h, 0.22, (ac and 3.3 or 2.7) * h, 1, 4.8 * h),
        tr = nseq(0, 0.04, 0.3, 0.14, 0.7, 0.52, 1, 1), col = cseq(c0, c1), prio = 2, cat = "imp" }
    end, true)
    VL.def("Imp_haze", function(_, v)
      local P, c0, c1, D = dustCols(v)
      local h = D.h
      local ac = v:sub(2, 2) == "3"   -- 机关炮那档：尘云往上冒得快（11-29「烟冒起的速度快一点」）
      return { tex = TX.SMOKE, life = { (2.6 + 0.6 * h) * P.life, (4.4 + 0.9 * h) * P.life }, spd = ac and { 6, 10 + 3 * h } or { 2, 4 + 3 * h }, spread = 75,
        drag = ac and 1.2 or 1.5, acc = V(0, ac and 4 or 0.5, 0), wind = true,
        rot = 8, wup = true, size = nseq(0, 1.4 * h, 0.3, 3.8 * h, 1, 6.4 * h), tr = nseq(0, 0.3, 0.12, 0.22, 0.6, 0.5, 1, 1), col = cseq(c0:Lerp(c1, 0.4), c1),
        prio = 2, cat = "imp" }
    end, true)
    -- 机关炮打在地上那一下的「冲」劲（用户 11-29「机炮打到地面效果再强一点」）：一股深色的土先往上冲出去、再往下掉（土块色起头，散开变成尘色）
    VL.def("Imp_soil", function(_, v)
      local P = GPAL[v] or GPAL.d
      local c0 = P.clod:Lerp(P.dust, 0.25)
      if P.snow then c0 = RGB(96, 86, 78):Lerp(RGB(232, 236, 242), 0.45) end   -- 脏雪：带一点翻出来的冻土
      return { tex = TX.SMOKE, life = { 1.0, 1.7 }, spd = { 38, 75 }, spread = 24, drag = 1.4, acc = V(0, -38, 0), rot = 30, wup = true,
        size = nseq(0, 1.2, 0.3, 3.4, 1, 5.5), tr = nseq(0, 0, 0.4, 0.15, 1, 1), col = cseq(c0, P.dust), prio = 2, cat = "imp" }
    end, true)
    -- 机关炮打在地上往四周炸开（11-29「宽度不够 也要四周炸开」）：贴着地往外一整圈推出去的土（Imp_ring，同大爆炸的 eRing 那样横着一圈），
    --   一圈土块往外甩、落地（Imp_ringClod）
    VL.def("Imp_ring", function(_, v)
      local P = GPAL[v] or GPAL.d
      local c0, c1 = P.dust, P.dust2
      if P.snow then c0, c1 = RGB(240, 243, 248), RGB(222, 228, 238) end
      return { tex = TX.SMOKE, life = { 1.8 * P.life, 3.2 * P.life }, spd = { 20, 38 }, dir = NID.Front, spread = { 180, 6 }, drag = 3.2, acc = V(0, 1.5, 0), wind = true,
        rot = 15, size = nseq(0, 1.4, 0.3, 4.2, 1, 7.5), tr = nseq(0, 0.15, 0.5, 0.45, 1, 1), col = cseq(c0, c1), prio = 2, cat = "imp" }
    end, true)
    VL.def("Imp_ringClod", function(_, v)
      local P = GPAL[v] or GPAL.d
      return { tex = TX.GLOW, life = { 0.7, 1.3 }, spd = { 16, 34 }, dir = NID.Front, spread = { 180, 28 }, drag = 0.4, acc = V(0, -32, 0),
        size = nseq(0, 0.45, 1, 0.28), tr = nseq(0, 0, 0.8, 0, 1, 1), col = cseq(P.clod), li = 1, vp = true, sq = nseq(0, 1.4, 1, 0.6), prio = 3, cat = "imp" }
    end, true)
    -- 0.5 秒内 5 格内已经扬过几处尘（机枪一梭子打在同一片）：返回少喷的系数（1、0.6、0.35）；记最近 16 处
    local dustSeen, dustI = {}, 0
    -- 机关炮连射打一片（用户 11-29「游戏有点卡」）：一秒十几发、每发几十颗大烟团，屏幕上叠几百层半透明——打在已经扬起来的尘里的后几发
    --   照样看不出来，按 0.8 秒内 9 格内已经扬过几处少喷（头一发照旧整团）；机枪、步枪照旧 0.5 秒 5 格
    local function dustNear(p, ac)
      local t = os.clock()
      local n = 0
      local win, rad = ac and 0.8 or 0.5, ac and 9 or 5
      for _, q in ipairs(dustSeen) do
        if t - q.t < win and (q.p - p).Magnitude < rad then n += 1 end
      end
      dustI = dustI % 16 + 1
      dustSeen[dustI] = { p = p, t = t }
      if ac then return (n == 0 and 1) or (n <= 2 and 0.55) or 0.3, n end
      return (n == 0 and 1) or (n <= 2 and 0.6) or 0.35, n
    end
    -- 一处扬尘：p 弹着点、nrm 地面朝向、up 掀起来的方向（越斜越往前倒）、code 地面代号、tier 口径档、far 远处（只要尘柱、少几颗）
    function G.groundDust(p, nrm, up, code, tier, far)
      local P = GPAL[code] or GPAL.d
      if P.ice or code == "f" or code == "w" then return end
      local ac = tier == "3"
      local k, nNear = dustNear(p, ac)
      local cd = nrm * 0.75 + up * 0.45
      cd = (cd.Magnitude > 1e-3) and cd.Unit or UP
      local base = (ac and 9) or ((tier == "2") and 5) or 4   -- 机关炮原来 6 团
      local dk = P.dustK or 1
      if far then
        VL.emit("Imp_col", 1, upCF(p + nrm * 0.2, cd), math.max(1, math.floor((ac and 3 or 2) * k * dk + 0.5)), code .. tier)
        return
      end
      VL.emit("Imp_col", 1, upCF(p + nrm * 0.2, cd), base * k * dk, code .. tier)
      if ac then   -- 机关炮：一股深色的土先冲出去再往下掉，土块甩出去一把；贴地往四周推出去一圈土、一圈土块
        VL.emit("Imp_soil", 1, upCF(p + nrm * 0.2, cd), 6 * k * dk, code)
        VL.emit("kClod", 1.1, upCF(p + nrm * 0.2, cd), 7 * k, code)
        local rc = lookCF(p + nrm * 0.5, nrm:Cross(V(0, 0, 1)).Magnitude > 0.1 and nrm:Cross(V(0, 0, 1)).Unit or V(1, 0, 0))
        if nNear <= 2 then   -- 四周那一圈：落在已经扬起来的尘里的（这一片第四发起）看不见，不喷
          VL.emit("Imp_ring", 1, rc, 10 * k * dk, code)
          VL.emit("Imp_ringClod", 1, rc, 8 * k, code)
        end
      end
      if nNear <= 2 then VL.emit("Imp_haze", 1, upCF(p + nrm * 0.4, nrm), (ac and 5 or 2) * dk, code .. tier) end
      G.groundDustN = (G.groundDustN or 0) + 1   -- 测试用
    end
  end
  -- 打在房子、石头、水泥、砖、工事、木头上（用户 11-28 夜「子弹打在物体上没有那种尘土飞扬的效果」）：原来只有两颗小灰团、
  --   半秒到一秒就散（木头一颗），墙上看不出打在哪。照战雷：一股浅色粉尘顺着墙面喷出来、散开、往下沉，留一两秒（Imp_wall）；
  --   外面一层薄雾慢慢散，留三四秒（Imp_wallHaze）；碎屑迸出去（Imp_wallChips）。颜色按打中的零件（wallTint）：
  --   c 水泥灰、b 砖红、p 白灰墙、k 深色石头 / 沥青、s 砂岩土黄、o 木屑；var 第二个字 L：大口径（重机枪、航炮）
  local WALLC = {
    c = { RGB(168, 164, 156), RGB(204, 200, 192) },
    b = { RGB(148, 102, 82), RGB(188, 152, 132) },
    p = { RGB(212, 208, 198), RGB(234, 232, 226) },
    k = { RGB(96, 92, 88), RGB(142, 138, 132) },
    s = { RGB(184, 162, 124), RGB(214, 198, 168) },
    o = { RGB(146, 114, 80), RGB(188, 160, 124) },
  }
  local function wallC(v) return WALLC[(v or "c"):sub(1, 1)] or WALLC.c end
  VL.def("Imp_wall", function(_, v)
    local big = v ~= nil and v:sub(2, 2) == "L"
    local C = wallC(v)
    local zs, vs = big and 1.4 or 1, big and 1.3 or 1
    return { tex = TX.SMOKE, life = { 1.1, 2.2 }, spd = { 7 * vs, 17 * vs }, spread = 30, drag = 3.2, acc = V(0, -3, 0), wind = true, rot = 30,
      size = nseq(0, 0.7 * zs, 0.35, 2.4 * zs, 1, 3.8 * zs), tr = nseq(0, 0.12, 0.5, 0.45, 1, 1), col = cseq(C[1], C[2]), prio = 2, cat = "imp" }
  end, true)
  VL.def("Imp_wallHaze", function(_, v)
    local big = v ~= nil and v:sub(2, 2) == "L"
    local C = wallC(v)
    local zs = big and 1.4 or 1
    return { tex = TX.SMOKE, life = { 2.6, 4.2 }, spd = { 1.5, 4.5 }, spread = 55, drag = 2, acc = V(0, -0.6, 0), wind = true, rot = 12,
      size = nseq(0, 1.4 * zs, 1, 4.8 * zs), tr = nseq(0, 0.55, 0.4, 0.7, 1, 1), col = cseq(C[2], C[2]:Lerp(RGB(230, 230, 230), 0.3)), prio = 3, cat = "imp" }
  end, true)
  VL.def("Imp_wallChips", function(_, v)
    local big = v ~= nil and v:sub(2, 2) == "L"
    local C = wallC(v)
    local vs = big and 1.3 or 1
    return { tex = TX.GLOW, life = { 0.35, 0.8 }, spd = { 20 * vs, 46 * vs }, spread = 34, drag = 0.5, acc = V(0, -45, 0),
      size = nseq(0, big and 0.3 or 0.22, 1, 0.1), tr = nseq(0, 0, 0.8, 0.1, 1, 1), col = cseq(C[1]:Lerp(RGB(40, 36, 32), 0.35)), li = 1,
      vp = true, sq = nseq(0, 1.3, 1, 0.9), prio = 3, cat = "imp" }
  end, true)
  -- 玻璃：一把亮晶晶的碎片
  VL.def("Imp_glass", function()
    return { tex = TX.GLOW, life = { 0.4, 0.9 }, spd = { 14, 34 }, spread = 40, drag = 0.6, acc = V(0, -50, 0), size = nseq(0, 0.18, 1, 0.08),
      tr = nseq(0, 0, 0.8, 0.2, 1, 1), col = cseq(RGB(225, 240, 250)), li = 1, vp = true, sq = nseq(0, 1.6, 1, 1), prio = 3, cat = "imp" }
  end, true)
  -- 打中的零件（或者地形的材质）是什么颜色的墙
  wallTint = function(inst, mat)
    local M = Enum.Material
    if not inst or inst:IsA("Terrain") then
      if mat == M.Sandstone or mat == M.Sand then return "s" end
      if mat == M.Brick then return "b" end
      if mat == M.Asphalt or mat == M.Basalt or mat == M.Slate then return "k" end
      return "c"
    end
    if not inst:IsA("BasePart") then return "c" end
    local m = inst.Material
    if m == M.Wood or m == M.WoodPlanks then return "o" end
    if m == M.Brick then return "b" end
    local c = inst.Color
    local lum = 0.3 * c.R + 0.59 * c.G + 0.11 * c.B
    if c.R > c.G * 1.25 and c.R > c.B * 1.3 and lum < 0.62 then return "b" end   -- 红褐：砖
    if lum > 0.68 then return "p" end
    if lum < 0.26 then return "k" end
    if c.R > c.B * 1.2 and c.G > c.B * 1.08 then return "s" end   -- 土黄
    return "c"
  end
  G.wallTint = wallTint   -- 测试用

  VL.def("Imp_spout", function(_, v)
    local zs = (v == "L") and 1.35 or 1
    return { tex = TX.SMOKE, life = { 0.35, 0.7 }, spd = (v == "L") and { 24, 40 } or { 16, 26 }, spread = 6, acc = V(0, -45, 0), drag = 1, rot = 20,
      size = nseq(0, 0.3 * zs, 0.5, 0.9 * zs, 1, 1.4 * zs), tr = nseq(0, 0.15, 0.7, 0.5, 1, 1), col = cseq(RGB(236, 243, 246), RGB(220, 230, 236)), prio = 2, cat = "imp" }
  end, true)
  impDef("mist", { tex = TX.SMOKE, life = { 0.4, 0.7 }, spd = { 2, 5 }, spread = 60, size = nseq(0, 0.8, 1, 2.4),
    tr = nseq(0, 0.5, 1, 1), col = cseq(RGB(230, 238, 242), RGB(215, 225, 232)), drag = 2, rot = 20, wind = true, prio = 3 })
  impDef("ripple", { tex = TX.RING, life = { 0.55, 0.65 }, spd = { 0.05, 0.05 }, spread = 0, flat = true, size = nseq(0, 0.4, 1, 3.5),
    tr = nseq(0, 0.35, 1, 1), col = cseq(RGB(230, 238, 242)), li = 1, prio = 3 })
  VL.prewarm({ "Imp_spark", "Imp_spark2", "Imp_flash", "Imp_flash2", "Imp_flash3", "Imp_smoke", "Imp_dirt", "Imp_sand", "Imp_rock", "Imp_chips" })
  -- 哪种地面用哪套尘、哪种碎渣
  local IMPNAME = { d = "dirt", v = "grass", n = "sand", i = "snow", j = "ice", r = "rock", c = "rock", g = "rock", o = "wood", f = "dirt" }
  local IMPBITS = { d = "chips", v = "grassBits", n = "sandGrain", i = "snowGlint", j = "iceChips", r = "gravel", c = "gravel", g = "gravel", o = "splinter" }
  -- 打在雪上再加的：雪底下的冻土屑（深色，白地上一眼看得见打在哪；11-28 晚）
  local IMPBITS2 = { i = "chips" }

  -- 弹着点打中的是什么零件、朝哪（沿弹道在落点前后各探 3 格）：客户端的样子（View 的文件夹）、特效、自己的角色不算
  local probe = RaycastParams.new()
  probe.FilterType = Enum.RaycastFilterType.Exclude
  probeAt = function(b, du)
    local ex = { FXF }
    if G.viewFolder then ex[#ex + 1] = G.viewFolder end
    if me.Character then ex[#ex + 1] = me.Character end
    probe.FilterDescendantsInstances = ex
    return workspace:Raycast(b - du * 3, du * 6, probe)
  end

  local function impactSound(p, d, kind, vol)
    if d > ((kind == "thud") and 90 or 260) then return end
    local t = os.clock()
    if t - RT.impSndT > 0.25 then RT.impSndT, RT.impSndN = t, 0 end
    if RT.impSndN >= 4 then return end
    RT.impSndN += 1
    G.sfx(kind, p, { vol = math.max(0.25, 1 - d / 320) * (vol or 1), rmin = 10, rmax = 320 })
  end

  -- 跳弹：一小段曳光从弹着点斜着飞走（每秒最多 12 道）
  local function ricochet(p, refl, k, d)
    local t = os.clock()
    if t - RT.ricT > 1 then RT.ricT, RT.ricN = t, 0 end
    if RT.ricN >= 12 then return end
    RT.ricN += 1
    local rd = refl + V((math.random() - 0.5) * 0.9, math.random() * 0.5, (math.random() - 0.5) * 0.9)
    rd = (rd.Magnitude > 1e-3) and rd.Unit or refl
    local len = 2.6 * math.min(k, 1.6)
    local dist = 50 + math.random() * 60
    local dur = dist / 280
    local r = 0.09 * math.min(k, 1.8)
    streak("ric", V(r, r, len), RGB(255, 205, 130), 0.05, p + rd * (len / 2), rd, dist - len, dur, 0.9)   -- 曳光池里的「跳弹」组，越飞越淡
    if d < 150 and math.random() < 0.35 then G.sfx("ric", p, { vol = 0.8, rmin = 10, rmax = 200 }) end
  end

  local impTok, impTokT = 40, 0
  -- p 弹着点、du 弹道方向、h 打在什么上面（HitSurf）、k 大小（步枪 1、重机枪 1.7、航炮 2、炮弹 3 上下）、nrm 表面朝向（没探到就当正对着打）
  impact = function(p, du, h, k, nrm, tint)
    -- 地表皮（赤桥雪谷）：打在地上的点是沉在皮下面的体素上的——沿着来的方向退回到皮上再画（不然尘土、碎屑从皮底下冒出来，小的整个埋住）
    if G.skinLift and not (h and HitSurf.METAL[h]) then p = G.skinLift(p, du) end
    if not h then return end
    local _, d, de = VL.lod(p)   -- de：开镜按视场折算的远近（看上去多远）；声音按真的距离
    if de > 900 then return end
    local t = os.clock()
    impTok = math.min(40, impTok + (t - impTokT) * 40)
    impTokT = t
    if impTok < 1 then return end
    impTok -= 1
    nrm = nrm or -du
    if HitSurf.METAL[h] then
      local steel = h == "a" or h == "s"
      local tier = (k >= 2.5 and 3) or (k >= 1.5 and 2) or 1
      local refl = du - 2 * du:Dot(nrm) * nrm
      local sd = nrm + refl * 0.7   -- 火星往外溅：在法线和反弹方向之间
      sd = (sd.Magnitude > 1e-3) and sd.Unit or nrm
      local far = de > 250 and 0.5 or 1
      VL.emit((tier > 1) and "Imp_spark2" or "Imp_spark", 1, upCF(p + nrm * 0.15, sd), (steel and 12 or 7) * math.min(k, 3) * far)
      VL.emit(((tier == 3) and "Imp_flash3") or ((tier == 2) and "Imp_flash2") or "Imp_flash", 1, upCF(p + nrm * 0.2, nrm), 1)
      if de < 300 then VL.emit("Imp_smoke", 1, upCF(p + nrm * 0.3, nrm), (tier == 3) and 4 or (steel and 1 or 2)) end
      if tier > 1 and d < 400 then flash(p + nrm * 0.6, RGB(255, 222, 165), 8 * k, 2.4, 0.06) end   -- 夜里照亮一下车身
      if steel and de < 600 then
        local graze = math.abs(du:Dot(nrm)) < 0.5
        if math.random() < (graze and 0.6 or 0.3) then ricochet(p, refl, k, d) end
      end
      impactSound(p, d, (tier > 1) and "clang" or "ping")
    elseif h == "w" then
      local big = (k >= 1.5) and "L" or nil
      VL.emit("Imp_spout", 1, upCF(p, UP), (6 + math.random() * 2) * (big and 1.3 or 1), big)
      VL.emit("Imp_mist", 1, upCF(p, UP), 2)
      if de < 150 then VL.emit("Imp_ripple", 1, upCF(p + V(0, 0.15, 0), UP), 1) end
    else
      -- 入射角（用户 11-25「不同角度不同材质不同弹种有不同效果」）：垂直打一股往上，越斜越顺着弹道往前掀；擦着地打（入射角大于七十度）前面再拖一道土
      local cosI = math.clamp(-du:Dot(nrm), 0, 1)
      local refl = du - 2 * du:Dot(nrm) * nrm
      local up = nrm * (0.35 + cosI) + refl * (1 - cosI) * 0.9
      up = (up.Magnitude > 1e-3) and up.Unit or nrm
      local cf = upCF(p + nrm * 0.1, up)
      local big = (k >= 1.5) and "L" or nil
      local cnt = big and 1.5 or 1
      local name = IMPNAME[h] or "dirt"
      -- 房子、石头、水泥、砖、工事、木头、玻璃：粉尘顺着墙面喷出来、散开往下沉，外面一层薄雾，碎屑（见上面 Imp_wall）
      if h == "r" or h == "c" or h == "o" or h == "g" then
        local wc = ((h == "o") and "o" or (tint ~= "o" and tint) or "c") .. (big and "L" or "")
        G.wallImpN = (G.wallImpN or 0) + 1   -- 测试用
        if de > 250 then   -- 远了：一团大一点的粉尘（远处打在墙上也看得见）
          VL.emit("Imp_wall", 1, cf, 2, wc:sub(1, 1) .. "L")
          return
        end
        VL.emit("Imp_wall", 1, cf, 4 * cnt, wc)
        if de < 220 then VL.emit("Imp_wallHaze", 1, cf, big and 2 or 1, wc) end
        VL.emit("Imp_wallChips", 1, cf, 6 * cnt, wc)
        if h == "g" then VL.emit("Imp_glass", 1, cf, 8 * cnt) end
        if h == "o" then VL.emit("Imp_splinter", 1, cf, IMPB.splinter.n * cnt, big) end
        if h == "r" or h == "c" then   -- 石头、水泥：一半迸几颗火星、三成一下白闪
          if math.random() < 0.5 then VL.emit("Imp_spark", 1, upCF(p + nrm * 0.1, up), 3 + math.random()) end
          if math.random() < 0.3 then VL.emit("Imp_flash", 1, upCF(p + nrm * 0.15, nrm), 1) end
        end
        impactSound(p, d, "thud")
        return
      end
      local tier = (k >= 1.9 and "3") or (big and "2") or "1"
      if de > 250 then   -- 远了：一颗尘 + 一柱高一点的尘（远处、开镜也看得出打在哪）
        VL.emit("Imp_" .. name, 1, cf, 1, big)
        G.groundDust(p, nrm, up, codeOf(h), tier, true)
        return
      end
      VL.emit("Imp_" .. name, 1, cf, (h == "f") and 1 or IMPD[name].n * cnt, big)
      G.groundDust(p, nrm, up, codeOf(h), tier, false)
      local bits = IMPBITS[h]
      if bits then VL.emit("Imp_" .. bits, 1, cf, IMPB[bits].n * cnt, big) end
      local bits2 = IMPBITS2[h]
      if bits2 then VL.emit("Imp_" .. bits2, 1, cf, 3 * cnt, big) end
      if cosI < 0.35 and (h == "d" or h == "n" or h == "i" or h == "v") then   -- 擦地：顺着弹道往前再拖一道
        local fw = (refl * 0.85 + nrm * 0.25)
        fw = (fw.Magnitude > 1e-3) and fw.Unit or up
        VL.emit("Imp_" .. name, 1, upCF(p + refl * (1.2 + k), fw), 2 * cnt, big)
      end
      if h == "r" or h == "c" or h == "g" then   -- 石头、水泥：一半迸几颗火星、三成一下白闪
        if math.random() < 0.5 then VL.emit("Imp_spark", 1, upCF(p + nrm * 0.1, up), 3 + math.random()) end
        if math.random() < 0.3 then VL.emit("Imp_flash", 1, upCF(p + nrm * 0.15, nrm), 1) end
      end
      if h ~= "f" then impactSound(p, d, "thud") end
    end
  end
  G.impact = impact   -- 测试用

  -- 爆炸声按大小：小的脆，大的低沉、带回声，炸弹再叠一层滚雷似的闷响；水里的加一声哗；远处的晚一点到（声速）、高音被吃掉
  local function boomSound(p, r, c, d, water, ground)
    if c == "gun" and d > 900 then return end
    local L
    if c == "gun" then L = { { id = EXP, vol = 0.32, s = { 1.6, 1.9 }, reg = { 0.04, 0.55 } } }
    elseif r < 9 or c == "nade" then L = { { id = EXP, vol = 0.75, s = { 1.12, 1.28 } } }
    elseif r < 18 then L = { { id = EXP, vol = 0.95, s = { 0.92, 1.02 }, echo = { 0.2, 0.22, -10 } } }
    elseif c ~= "bomb" and r < 28 then L = { { id = EXP, vol = 1.15, s = { 0.76, 0.84 }, eq = { 4, 0, -2 }, echo = { 0.26, 0.28, -8 } } }
    else
      L = { { id = EXP, vol = 1.4, s = { 0.58, 0.64 }, eq = { 8, 0, -4 }, echo = { 0.32, 0.35, -6 } },
        { id = EXP, vol = 0.9, s = { 0.4, 0.44 }, eq = { 10, -6, -14 }, delay = 0.1 } }
    end
    if water then L = { L[1], { id = WATER, vol = 0.9, s = { 0.62, 0.72 }, delay = 0.06 } } end
    if c ~= "gun" then   -- 真录音的爆炸：按大小挑（水里照旧叠一层水声）
      local RL = realLayer((r < 13 and "boomS") or (r < 26 and "boomM") or "boomL", (c == "bomb") and 0.92 or 1, 1)
      if RL then L = water and { RL, { id = WATER, vol = 0.9, s = { 0.62, 0.72 }, delay = 0.06 } } or { RL } end
      -- 炸在土里（不是钢甲上、半空、水里；用户 11-28 晚「炮弹击中地面的声音……没有还原战雷」）：爆炸声底下再叠一层土被掀起来、
      --   砸下来的声音（dirtBlast）；三百格（一百米）内半秒后碎土、石子哗啦啦落一地（debrisRain）
      if ground and not water and r >= 9 and c ~= "flak" then
        local DB = realCut("dirtBlast", (r >= 26) and 0.85 or 0.95, math.clamp(r / 16, 0.6, 1.3))
        if DB then L[#L + 1] = DB end
        if d < 300 then
          local DR = realCut("debrisRain", 1, math.clamp(r / 20, 0.4, 1) * (1 - d / 300))
          if DR then
            DR.delay = 0.45 + math.random() * 0.25
            L[#L + 1] = DR
          end
        end
      end
    end
    if water and G.realCut then   -- 掉水里：真的水柱声（SoundLib splashL / splashS）
      local W = realCut((r >= 9) and "splashL" or "splashS", 1, math.clamp(r / 18, 0.5, 1.3))
      if W then W.delay = 0.06 L[2] = W end
    end
    if c ~= "gun" and G.duck then
      local reach = 60 + r * 9
      if d < reach then G.duck((1 - d / reach) * math.clamp(r / 16, 0.4, 1), math.max(0, d - 250) / 960) end
    end
    local far = math.clamp((d - 300) / 2500, 0, 1)
    G.sfx(L, p, { delay = math.max(0, d - 250) / 960, hiCut = -16 * far, rmin = 40 + r * 6, rmax = (c == "bomb") and 9000 or 4500, must = r >= 18 })
  end

  ---------------------------------------------------------------- 爆炸的各层（S：画的大小，S = 0.4 r——r 是爆炸半径（格），见 boom 前面的 BX；按 1.2 倍一档建发射器）
  --   各层的大小、速度、往上浮、往下落都按 S 走（时间按装药的三次方根拉长一点）：同一个样子按 r 等比例放大——2000 磅（r 50）是 500 磅（r 30）的
  --   1.7 倍、125 毫米榴弹（r 9.6）的 5 倍。下面写的「几 r」都是这一档的爆炸半径 R = 2.5 S
  -- Roblox 一颗粒子最大 100 格（再大就被截掉）：大炸弹一颗颗到顶了，靠几团火、烟、土按 r 往外摆开（boom 里的火团、烟团、卫星团）撑大
  local function C100(x) return math.min(x, 100) end
  -- 大小带起伏（12-01「不规则的烟雾和火焰」）：VL.nsE(t0, v0, e0, …)——每颗粒子在「值 ± 起伏」里随机，一团团火、烟有大有小（VfxLib）
  -- E1 白闪（战雷 Eagle's Shadow：榴弹、燃烧弹命中一下很亮的白闪）；var H：破甲弹——更白、更尖、更短
  --   12-01：一下子的白光 1.8 → 3 r（原来 2.6 → 4.4 r 的一整团圆光，用户「像一个球型」）；白热的芯另有一层（eCore）留得久一点
  VL.def("eFlash", function(S, v)
    local h = v == "H"
    return { tex = TX.GLOW, life = h and { 0.05, 0.07 } or { 0.05, 0.08 }, spd = { 0, 0 }, size = h and nseq(0, C100(5.5 * S), 1, C100(9 * S)) or nseq(0, C100(4.5 * S), 1, C100(7.5 * S)),
      tr = nseq(0, 0, 1, 1), col = h and cseq(RGB(255, 252, 244), RGB(255, 220, 170)) or cseq(RGB(255, 250, 236), RGB(255, 206, 140)),
      le = 1, li = 0, bright = h and 8 or 7, z = 3, prio = 1 }
  end)
  -- E1' 白热的芯（12-01 用户「爆炸需要战雷那种不规则的烟雾和火焰 内心是白色的」）：起爆那一刻火的正中几团叠在一起的白光——
  --   从一个扁扁的小盒子里随机出生（一团团错开，整团边上不圆），比白闪留得久（榴弹 0.2～0.4 秒，2000 磅半秒多）：白 → 浅黄 → 金黄 → 橙，慢慢淡掉；
  --   外面一圈火团（eBurst：起头白黄、很快转橙 → 暗红 → 褐）从它边上翻出来——看着芯是白的、外面是橙红的火，再裹进黑烟。
  --   一颗 0.75 → 1.2 r（± 三成）；叠加发光、亮度 6（推过泛光门槛，白天也是白的），画在火团前面（z 4：刚掀起来的土柱挡不住它）
  VL.def("eCore", function(S)
    local R = 2.5 * S
    return { tex = TX.GLOW, life = { 0.18 + 0.004 * R, 0.32 + 0.006 * R }, spd = { 0.15 * R, 0.7 * R }, spread = 180, drag = 6, acc = V(0, 0.9 * R, 0),
      size = VL.nsE(0, 0.75 * R, 0.2 * R, 0.3, 1.05 * R, 0.3 * R, 1, 1.2 * R, 0.35 * R), tr = nseq(0, 0, 0.35, 0.04, 0.7, 0.45, 1, 1),
      col = cseq(0, RGB(255, 255, 252), 0.3, RGB(255, 246, 220), 0.6, RGB(255, 212, 136), 1, RGB(255, 150, 66)),
      le = 1, li = 0, bright = 6, z = 4, box = V(0.55 * R, 0.35 * R, 0.55 * R), prio = 1 }
  end)
  -- E2 半空的火球（高炮、导弹、炸弹在空中炸）：一团团火（boom 里一个主团 + 边上错开的一两团）各从一个小球里往外翻滚——
  --   白黄 → 金黄 → 橙红 → 暗褐；一颗 1.8 → 3.6 → 4.4 r（± 两成五），拼起来是一团不圆的火
  VL.def("eBall", function(S)
    -- 用户 11-28 夜「爆炸的效果……不要一下子就消失要慢慢消失」：原来 0.2～0.3 秒一闪就没，现在半秒到一秒多、翻滚着慢慢暗下去
    return { tex = TX.CORE, life = { 0.45 + 0.04 * math.max(0, S - 2), 0.85 + 0.07 * math.max(0, S - 2) }, spd = { 10 * math.max(1, S / 2.5) ^ 0.7, 30 * math.max(1, S / 2.5) ^ 0.7 },
      spread = 180, drag = 5, acc = V(0, 8 * S, 0), rot = 60,
      size = VL.nsE(0, 4.5 * S, 1.1 * S, 0.3, 9 * S, 2.2 * S, 1, 11 * S, 2.8 * S), tr = nseq(0, 0, 0.25, 0.05, 0.55, 0.3, 0.8, 0.65, 1, 1),
      col = cseq(0, RGB(255, 248, 228), 0.12, RGB(255, 222, 150), 0.35, RGB(255, 152, 64), 0.7, RGB(166, 66, 28), 1, RGB(62, 40, 28)),
      le = 0.85, li = 0, bright = 3, z = 2, shape = { "Sphere", "Volume", "Outward" }, box = V(3 * S, 3 * S, 3 * S), prio = 1 }
  end)
  -- E2' 落地炸的火（12-01 用户「目前爆炸感觉像一个球型 战雷的爆炸不是这样的」，又「爆炸需要战雷那种不规则的烟雾和火焰」）：
  --   火球（上面 eBall，往四面八方胀开）只留给半空炸；打在地上的是几团火（boom 里按 r 错开摆：主团在炸点，边上两到六团离开 0.3～0.65 r、
  --   各往外歪一点）从地面扁扁的一片里往上翻——一团团大小不一（± 两成五）、各朝各的方向，拼起来是一大团不规则的火
  --   （原来一股 32° 的火从一点往上喷，像一个竖着的锥）。起头白黄（正中还有 eCore 的白芯）、很快转橙 → 暗红 → 褐色的烟；
  --   一颗 1 → 2.4 → 3 r，冲出去 0.8～1.9 r 再慢慢往上浮；火的时间按装药的三次方根长一点（lk：2000 磅的火比榴弹烧得久），
  --   跟原来一样留半秒到一秒多、慢慢暗下去（11-28 夜「不要一下子就消失要慢慢消失」）
  VL.def("eBurst", function(S)
    local lk = math.clamp((S / 3.84) ^ 0.33, 0.9, 1.7)
    return { tex = TX.CORE, life = { 0.5 * lk, 1.0 * lk }, spd = { 6 * S, 15 * S }, spread = 40, drag = 3.2, acc = V(0, 6 * S, 0), rot = 60,
      size = VL.nsE(0, 2.5 * S, 0.6 * S, 0.3, 6 * S, 1.5 * S, 1, 7.5 * S, 1.9 * S), tr = nseq(0, 0, 0.3, 0.05, 0.6, 0.38, 0.85, 0.75, 1, 1),
      col = cseq(0, RGB(255, 246, 222), 0.12, RGB(255, 214, 140), 0.3, RGB(255, 156, 62), 0.55, RGB(178, 70, 30), 0.8, RGB(86, 48, 32), 1, RGB(48, 38, 32)),
      le = 0.85, li = 0, bright = 3, z = 2, box = V(1.4 * S, 0.4 * S, 1.4 * S), prio = 1 }
  end)
  -- E2'' 火舌（12-01「不规则的烟雾和火焰」）：几道细长的火从炸点往上、往四周甩出去（顺着飞的方向拉长：细丝状的火贴图），
  --   白黄 → 橙 → 暗红、零点几秒就没——火团边上一根根往外窜的火苗，整团火的边不是圆的。一道 0.35 → 0.75 r，冲出去 0.7～1.6 r
  VL.def("eTongue", function(S)
    local R = 2.5 * S
    return { tex = TX.FIRE, life = { 0.22, 0.45 }, spd = { 3.2 * R, 7 * R }, spread = 70, drag = 4.5, acc = V(0, 1.2 * R, 0),
      size = VL.nsE(0, 0.35 * R, 0.1 * R, 0.35, 0.75 * R, 0.2 * R, 1, 0.45 * R, 0.15 * R), tr = nseq(0, 0, 0.45, 0.1, 1, 1),
      col = cseq(0, RGB(255, 250, 232), 0.25, RGB(255, 206, 120), 0.6, RGB(240, 118, 40), 1, RGB(120, 48, 24)),
      le = 0.95, li = 0, bright = 3.5, z = 2, vp = true, sq = nseq(0, 2.2, 1, 1.2), prio = 2 }
  end)
  -- E3 黑褐土柱：土块色混一点尘土色起头（深），散开变浅；var：地面代号（+ g 偏灰：破甲弹）
  --   12-01（「根据爆炸半径做特效」）：冲到 3～8 r 高——往下拽的力也按 S（原来定的 −14：炸弹的土柱按速度放大了、往下拽的没跟着，高得没边）；
  --   一颗 1.2 → 3.6 → 6.4 r（± 两成）；大的留得久一点
  VL.def("eCol", function(S, v)
    local P = GPAL[v:sub(1, 1)] or GPAL.d
    local c0, c1, c2 = P.clod:Lerp(P.dust, 0.3), P.dust, P.dust2
    if P.snow then c0, c1, c2 = RGB(70, 61, 53), RGB(150, 146, 144), RGB(222, 228, 238) end   -- 脏雪：下面一截翻出来的冻土（11-28 晚加深）、上白
    if v:sub(2, 2) == "g" then
      local gr = RGB(140, 138, 134)
      c0, c1, c2 = c0:Lerp(gr, 0.35), c1:Lerp(gr, 0.35), c2:Lerp(gr, 0.35)
    end
    local lk = math.clamp((S / 3.84) ^ 0.25, 1, 1.5)
    return { tex = TX.SMOKE, life = { 2 * P.life * lk, 3.5 * P.life * lk }, spd = { 20 * S, 45 * S }, spread = 16, drag = 1.8, acc = V(0, -3.9 * S, 0), rot = 20, wup = true,   -- 12-07 用户「爆炸烟雾太大」：土柱落得快一点
      size = VL.nsE(0, 3 * S, 0.6 * S, 0.3, 9 * S, 1.8 * S, 1, 16 * S, 3.2 * S), tr = nseq(0, 0.15, 0.45, 0.25, 0.8, 0.65, 1, 1), col = cseq(0, c0, 0.4, c1, 1, c2), prio = 2 }
  end)
  -- E4 TNT 黑烟（贴图本身深灰，颜色填白）；var b：炸弹、导弹、残骸，留得久
  --   12-01：往外冲、往上浮按 S（原来定的 6～16 格 / 秒：2000 磅的黑烟跟榴弹的一样慢、团在一起）；一颗 2 → 5.2 → 8 r（± 两成）
  VL.def("eSoot", function(S, v)
    -- 12-07（用户「目前爆炸烟雾太大 火光留下就行」）：一颗缩到一半（2 → 3 → 5 r）、留三到五秒（炸弹、导弹四到七秒；原来六到十、十到十六秒）、起头淡一倍
    return { tex = TX.SOOT, life = (v == "b") and { 4, 7 } or { 3, 5 }, spd = { 1.6 * S, 4.4 * S }, spread = 24, drag = 1.2, acc = V(0, 0.8 * S, 0), wind = true, rot = 8, wup = true,
      size = VL.nsE(0, 3 * S, 0.6 * S, 0.4, 6.5 * S, 1.3 * S, 1, 10 * S, 2 * S), tr = nseq(0, 1, 0.05, 0.35, 0.4, 0.5, 0.75, 0.8, 1, 1), col = cseq(RGB(255, 255, 255)), prio = 2 }
  end)
  -- E4' 破甲弹：灰烟，不是黑的
  VL.def("eGrey", function(S)
    return { tex = TX.SMOKE, life = { 2.5, 4 }, spd = { 1.6 * S, 3.9 * S }, spread = 35, drag = 1.2, acc = V(0, 0.8 * S, 0), wind = true, rot = 8, wup = true,   -- 12-07：同 eSoot 缩小、缩短、淡
      size = VL.nsE(0, 3 * S, 0.6 * S, 0.4, 6 * S, 1.2 * S, 1, 9 * S, 1.8 * S), tr = nseq(0, 1, 0.05, 0.4, 0.45, 0.55, 0.8, 0.85, 1, 1), col = cseq(RGB(110, 106, 100), RGB(150, 146, 140)), prio = 2 }
  end)
  -- E4'' 立体翻卷的烟团（用户 11-28 夜「目前爆炸的效果你要给我做成3d的」）：原来一团烟就是从一个点喷几片大贴片，侧着、贴地看就是平的；
  --   现在火球上方几处（boom 里随机错开前后左右高低）各翻起一团：贴图本身有明暗的黑烟团、受场景光照（向阳一面亮）、一直正着朝天，
  --   一团团前后叠着往上翻、往外胀，看着是一大团有体积的烟；留七八秒到十几秒，后一半慢慢淡掉。var：地面代号（土色的掺一点）、b 炸弹 / 导弹留得久
  VL.def("eBillow", function(S, v)
    local P = GPAL[v:sub(1, 1)] or GPAL.d
    local long = v:sub(2, 2) == "b"
    local tint = P.dust2:Lerp(RGB(255, 255, 255), 0.55)
    if P.snow then tint = RGB(236, 236, 238) end
    -- 12-01：烟团往上翻（30°），出生的范围扁一点；原来从一个球里往四面八方 180° 胀开，整团烟看着是个球
    --   12-01 晚（「不规则的烟雾」）：一颗颗大小起伏 ± 两成五（一团团烟有大有小、边上不齐）；一颗 1.4 → 3.2 → 6 r
    -- 12-07（「爆炸烟雾太大」）：留三到五秒（炸弹、导弹四到六秒；原来七到十一、十到十六秒）、一颗 1 → 2.2 → 4 r、起头淡
    return { tex = TX.SOOT, life = long and { 4, 6 } or { 3, 5 }, spd = { 2 * S, 6 * S }, spread = 30, drag = 1.6, acc = V(0, 1.8 + 0.35 * S, 0), wind = true,
      rot = 6, wup = true, li = 1, le = 0,
      -- 12-05：出生的时候先藏着（原来一出生就三成不透明——炸开那一刻火球上方几十格凭空多出几团黑烟，示意图上看出来的）、头 6% 的寿命里淡入
      size = VL.nsE(0, 2 * S, 0.5 * S, 0.2, 4.5 * S, 1.1 * S, 1, 8 * S, 2 * S), tr = nseq(0, 1, 0.06, 0.35, 0.35, 0.45, 0.7, 0.75, 1, 1),
      col = cseq(0, RGB(255, 255, 255), 1, tint), box = V(2.4 * S, 1.2 * S, 2.4 * S), prio = 2 }
  end)
  -- E5 土块：白点染成土块色、顺着飞的方向拉成短线，按真重力的样子（−32 格/秒²）慢慢落；var：地面代号（+ D 脏雪块）
  --   甩出去的速度按 S 的平方根（抛出来的土块是这样：大坑的土块飞得远，但没有按半径放大那么多）；一块最大 4 格（炸弹的土块不是一座房子大）
  VL.def("eClod", function(S, v)
    local P = GPAL[v:sub(1, 1)] or GPAL.d
    local col = (v:sub(2, 2) == "D") and RGB(58, 50, 44) or P.clod
    return { tex = TX.GLOW, life = { 1.8, 3.6 }, spd = { 26 * S ^ 0.5, 60 * S ^ 0.5 }, spread = 25, drag = 0.3, acc = V(0, -32, 0),
      size = nseq(0, math.min(0.9 * S, 4), 1, math.min(0.5 * S, 2.2)), tr = nseq(0, 0, 0.85, 0, 1, 1), col = cseq(col), li = 1, vp = true, sq = nseq(0, 1.6, 1, 0.6), prio = 3 }
  end)
  -- E5' 土的喷溅（12-01）：战雷落地爆炸最显眼的是一道道深色的土往上、往外甩开，顺着飞的方向拉成条、落回地上；
  --   12-01 晚（「不规则」）：boom 里分两三道喷（各往一边歪 0～35°、一道比一道猛：每次喷之前按 emitK 改初速、张开角），不是一把对称的扇子；
  --   这一层只 boom 用、每次都给速度（emitK），这里的速度只是起头的值。var：地面代号
  VL.def("eSpray", function(S, v)
    local P = GPAL[v:sub(1, 1)] or GPAL.d
    local c0 = P.clod:Lerp(RGB(34, 30, 26), 0.3)
    if P.snow then c0 = RGB(92, 84, 78) end
    return { tex = TX.SMOKE, life = { 0.9, 1.8 }, spd = { 32 * S ^ 0.5, 70 * S ^ 0.5 }, spread = 16, drag = 0.9, acc = V(0, -36, 0),
      size = VL.nsE(0, 1.3 * S, 0.3 * S, 0.35, 2.6 * S, 0.6 * S, 1, 3.4 * S, 0.8 * S), tr = nseq(0, 0.05, 0.55, 0.25, 1, 1), col = cseq(c0, P.dust), li = 1,
      vp = true, sq = nseq(0, 2.4, 1, 1.4), prio = 2 }
  end)
  -- E6 冲击扬尘圈：贴地一整圈往外推（Sons of Attila 那层）、又宽又扁
  --   12-01：推出去 1.6～3.6 r（速度按 S；原来按 S 的平方根，2000 磅的扬尘圈只推出去 0.7～1.5 r）；一颗 1.6 → 8.4 r（± 两成）
  VL.def("eRing", function(S, v)
    local P = GPAL[v] or GPAL.d
    local lk = P.snow and 1.2 or ((v == "n") and 1.3 or 1)
    local c0, c1 = P.dust2, P.dust2:Lerp(RGB(200, 196, 188), 0.4)
    if P.snow then c0, c1 = RGB(240, 243, 248), RGB(222, 228, 238) end   -- 白色粉雪
    return { tex = TX.SMOKE, life = { 2.5 * P.life * lk, 4.5 * P.life * lk }, spd = { 13 * S, 29 * S }, dir = NID.Front, spread = { 180, 4 },   -- 12-07：扬尘圈小一点、散得快
      drag = 3.2, acc = V(0, 0.8, 0), wind = true, rot = 10, size = VL.nsE(0, 3 * S, 0.6 * S, 0.35, 8 * S, 1.6 * S, 1, 12 * S, 2.4 * S), tr = nseq(0, 0.5, 0.5, 0.65, 1, 1),
      col = cseq(c0, c1), sq = nseq(0, -0.5, 1, -0.5), prio = 2 }
  end)
  -- E7 久留尘云（Eagle's Shadow：落点升起一团尘云，慢慢沉降、顺风散开）；同时最多 8 团。一颗 4 → 13.6 r（± 两成），大的留得久一点
  VL.def("eCloud", function(S, v)
    local P = GPAL[v] or GPAL.d
    local lk = math.clamp((S / 3.84) ^ 0.2, 1, 1.35)
    -- 用户 11-28 夜「要有尘云」：更浓、留更久，慢慢沉、顺风散；12-07「目前爆炸烟雾太大」：留六到十一秒、一颗缩到四成多、淡一些
    local life = (v == "n") and { 8 * lk, 11 * lk } or (P.snow and { 7 * lk, 10 * lk } or { 6 * lk, 9 * lk })
    local c0, c1 = P.dust2:Lerp(RGB(150, 144, 134), 0.5), RGB(176, 170, 160)
    if v == "n" then c1 = P.dust2:Lerp(RGB(176, 170, 160), 0.5) end
    if P.snow then c0, c1 = RGB(232, 236, 244), RGB(214, 220, 230) end
    return { tex = TX.SMOKE, life = life, spd = { 3, 9 }, spread = 70, drag = 0.9, acc = V(0, 0.5, 0), wind = true, rot = 5, wup = true,
      size = VL.nsE(0, 5 * S, 1 * S, 0.35, 11 * S, 2.2 * S, 1, 15 * S, 3 * S), tr = nseq(0, 1, 0.08, 0.55, 0.5, 0.65, 0.8, 0.85, 1, 1), col = cseq(c0, c1), prio = 2 }
  end)
  -- 12-11 B 第七十八包（用户「画面等一系列的」）：还剩的两处实心白塑料球冒烟换成柔边烟团（同别处的烟：自带烟贴图、受光照、顺风飘）——
  --   canTrail 烟幕弹罐子飞的时候后面那一溜（原来 0.05 秒一颗 0.6 → 2.2 格的白球：一串珠子）；
  --   vlsCloud 舰艇垂发舱口往上翻的那一大团（原来六颗 5 → 22 格的白球，S 防空导弹 0.7）
  VL.def("canTrail", function()
    return { tex = TX.SMOKE, life = { 0.9, 1.5 }, spd = { 0.4, 1.6 }, spread = 180, drag = 2, acc = V(0, 0.8, 0), wind = true, rot = 10,
      size = nseq(0, 0.7, 1, 2.6), tr = nseq(0, 0.3, 1, 1), col = cseq(RGB(232, 232, 228)), prio = 2 }
  end, true)
  VL.def("vlsCloud", function(S)
    return { tex = TX.SMOKE, life = { 3, 4.5 }, spd = { 3 * S, 8 * S }, spread = 35, drag = 1.2, acc = V(0, 4 * S, 0), wind = true, rot = 6, wup = true,
      size = VL.nsE(0, 5 * S, 1 * S, 0.3, 12 * S, 2.4 * S, 1, 22 * S, 4 * S), tr = nseq(0, 0.25, 0.5, 0.5, 1, 1), col = cseq(RGB(232, 232, 228), RGB(206, 206, 204)),
      box = V(4 * S, 2 * S, 4 * S), prio = 2 }
  end)
  -- E8 硬地火星
  VL.def("eSpark", function(S)
    local r = 11.5 * S
    return { tex = TX.GLOW, life = { 0.3, 0.8 }, spd = { r * 2.5, r * 5 + 20 }, spread = 60, drag = 1, acc = V(0, -60, 0),
      size = nseq(0, 0.5, 1, 0.1), tr = nseq(0, 0, 1, 0.3), col = cseq(RGB(255, 236, 170), RGB(255, 150, 60)), le = 1, li = 0, bright = 3,
      vp = true, sq = nseq(0, 2.2, 1, 1), prio = 3 }
  end)
  -- 半空炸（高炮）的火星：往四面八方（不是 eSpark 的上半锥）
  VL.def("eSparkA", function(S)
    local r = 11.5 * S
    return { tex = TX.GLOW, life = { 0.3, 0.8 }, spd = { r * 2.5, r * 5 + 20 }, spread = 180, drag = 1, acc = V(0, -60, 0),
      size = nseq(0, 0.5, 1, 0.1), tr = nseq(0, 0, 1, 0.3), col = cseq(RGB(255, 236, 170), RGB(255, 150, 60)), le = 1, li = 0, bright = 3,
      vp = true, sq = nseq(0, 2.2, 1, 1), prio = 3 }
  end)
  -- 雪地的冰晶
  VL.def("eIce", function()
    return { tex = TX.GLOW, life = { 1, 2 }, spd = { 6, 20 }, spread = 70, drag = 2, acc = V(0, -4, 0),
      size = nseq(0, 0.12, 1, 0.08), tr = nseq(0, 0, 0.7, 0.2, 1, 1), col = cseq(RGB(250, 252, 255)), li = 1, prio = 3 }
  end, true)
  -- 榴弹打在车上：金属火星
  VL.def("eMetal", function()
    return { tex = TX.GLOW, life = { 0.3, 0.9 }, spd = { 40, 110 }, spread = 70, drag = 1.2, acc = V(0, -60, 0),
      size = nseq(0, 0.45, 1, 0.1), tr = nseq(0, 0, 1, 0.3), col = cseq(RGB(255, 240, 200), RGB(255, 150, 60)), le = 1, li = 0, bright = 4,
      vp = true, sq = nseq(0, 2.4, 1, 1), prio = 3 }
  end, true)
  -- 破甲弹：聚能射流打进去那一下，顺着来弹方向一道白热的细光
  VL.def("eJet", function(S)
    return { tex = TX.GLOW, life = { 0.07, 0.15 }, spd = { 70, 140 }, spread = 10, size = nseq(0, 4 * S, 1, 0.5 * S), tr = nseq(0, 0, 1, 0.5),
      col = cseq(RGB(255, 255, 250), RGB(255, 214, 150)), le = 1, li = 0, bright = 6, z = 2, vp = true, sq = nseq(0, 2.5, 1, 2.5), prio = 1 }
  end)
  -- 导弹、炸弹、残骸：贴地冲击波圈
  VL.def("eShock", function(S)
    local r = 11.5 * S
    return { tex = TX.RING, life = { 0.35 + r / 120, 0.4 + r / 100 }, spd = { 0.05, 0.05 }, spread = 0, flat = true,
      size = nseq(0, C100(r * 0.4), 1, C100(r * 4.5)), tr = nseq(0, 0.55, 1, 1), col = cseq(RGB(235, 220, 195)), li = 1, prio = 3 }
  end)
  -- 半空炸（高炮）：一团黑烟；var b 留得久
  VL.def("eAirSoot", function(S, v)
    local r = 11.5 * S
    local T = (v == "b") and 4 or 2   -- 12-07（「爆炸烟雾太大」）：原来 9 / 3.5 秒、一团胀到 1.9 r
    return { tex = TX.SOOT, life = { T * 0.5, T * 0.8 }, spd = { r * 0.3, r * 0.8 }, spread = 180, drag = 2, wind = true, rot = 15,
      size = nseq(0, r * 0.35, 0.3, r * 0.85, 1, r * 1.2), tr = nseq(0, 1, 0.06, 0.3, 0.6, 0.5, 1, 1), col = cseq(RGB(255, 255, 255)), prio = 2 }
  end)
  -- 海面：白色水柱、一圈水雾、平躺的一圈白沫
  VL.def("wCol", function(S)
    local r = 11.5 * S
    return { tex = TX.SMOKE, life = { 1.3, 2.2 + r / 40 }, spd = { r * 2, r * 4.2 }, spread = 12, drag = 0.6, acc = V(0, -r * 3, 0), rot = 25,
      size = nseq(0, r * 0.3, 0.35, r * 0.85, 1, r * 1.4), tr = nseq(0, 0.05, 0.6, 0.3, 1, 1), col = cseq(RGB(238, 244, 248), RGB(214, 226, 232)), prio = 2 }
  end)
  VL.def("wMist", function(S)
    local r = 11.5 * S
    return { tex = TX.SMOKE, life = { 1, 1.8 }, spd = { r * 1.2, r * 2.4 }, dir = NID.Front, spread = { 180, 10 }, drag = 1.6, wind = true,
      size = nseq(0, r * 0.35, 1, r * 1.3), tr = nseq(0, 0.25, 1, 1), col = cseq(RGB(238, 244, 248)), prio = 2 }
  end)
  VL.def("wRing", function(S)
    local r = 11.5 * S
    return { tex = TX.RING, life = { 2.2, 2.8 }, spd = { 0.05, 0.05 }, spread = 0, flat = true, size = nseq(0, r * 0.5, 1, r * 3.5),
      tr = nseq(0, 0.2, 1, 1), col = cseq(RGB(238, 244, 248)), li = 1, prio = 3 }
  end)
  -- 航炮、小口径炮弹（s = 杀伤半径 / 3.6）：白闪、一小团火、火星、一小团土、碎渣
  VL.def("acFlash", function(s)
    local r = 3.6 * s
    -- 12-01（「内心是白色的」）：小口径的这一团闪光也是白芯（原来起头就是淡黄），留得稍久一点（0.07～0.11 秒），外沿转金黄
    return { tex = TX.GLOW, life = { 0.07, 0.11 }, spd = { 0, 0 }, size = nseq(0, r * 0.9, 1, r * 1.4), tr = nseq(0, 0, 0.6, 0.15, 1, 1),
      col = cseq(0, RGB(255, 252, 240), 0.5, RGB(255, 228, 176), 1, RGB(255, 176, 100)), le = 1, li = 0, bright = 6, z = 2, prio = 1 }
  end)
  VL.def("acCore", function(s)
    return { tex = TX.CORE, life = { 0.14, 0.22 }, spd = { 2, 6 }, spread = 180, drag = 6, size = nseq(0, 1.5 * s, 1, 3 * s), tr = nseq(0, 0, 0.6, 0.3, 1, 1),
      col = cseq(0, RGB(255, 236, 196), 0.5, RGB(255, 160, 70), 1, RGB(120, 60, 30)), le = 0.85, li = 0, bright = 3, z = 1, prio = 1 }
  end)
  VL.def("acSpark", function()
    return { tex = TX.GLOW, life = { 0.25, 0.5 }, spd = { 18, 50 }, spread = 70, drag = 1, acc = V(0, -60, 0), size = nseq(0, 0.45, 1, 0.08),
      tr = nseq(0, 0, 1, 0.3), col = cseq(RGB(255, 230, 160), RGB(255, 150, 60)), le = 1, li = 0, bright = 3, vp = true, sq = nseq(0, 2, 1, 1), prio = 3 }
  end, true)
  VL.def("acDust", function(s, v)
    local P = GPAL[v] or GPAL.d
    local r = 3.6 * s
    return { tex = TX.SMOKE, life = { 0.9 * P.life, 1.6 * P.life }, spd = { r * 1.4, r * 3 }, spread = 28, drag = 2, acc = V(0, -12, 0), wind = true, rot = 30,
      size = nseq(0, r * 0.6, 1, r * 2), tr = nseq(0, 0.15, 1, 1), col = cseq(P.dust, P.dust2), prio = 2 }
  end)
  VL.def("acChips", function(s, v)
    local P = GPAL[v] or GPAL.d
    local r = 3.6 * s
    return { tex = TX.GLOW, life = { 0.6, 1.1 }, spd = { r * 2.5, r * 5 }, spread = 35, drag = 0.5, acc = V(0, -40, 0), size = nseq(0, 0.35, 1, 0.2),
      tr = nseq(0, 0, 0.8, 0, 1, 1), col = cseq(P.clod), li = 1, vp = true, sq = nseq(0, 1.2, 1, 0.8), prio = 3 }
  end)
  -- 弹掉进海里：一小柱水
  VL.def("splash", function()
    return { tex = TX.SMOKE, life = { 0.8, 1.3 }, spd = { 10, 22 }, spread = 14, acc = V(0, -40, 0), drag = 0.8, size = nseq(0, 1.5, 1, 4),
      tr = nseq(0, 0.15, 1, 1), col = cseq(RGB(236, 242, 246)), prio = 2 }
  end, true)

  -- 画多大（用户 12-01「根据爆炸半径做特效」）：按服务器发的爆炸半径 r（G.explode 算伤害的那个半径 = 武器的 splash，格；没发的按 12 s 推）——
  --   S = 0.4 r（半空炸 0.3 r：没有土和烟柱裹着，就一团火、一团烟）。原来按 s 再乘各类的 VIS（炮弹 3.8、导弹 3.4、炸弹 4.2），炮弹的 s 又是
  --   splash / 10、别的 r / 12，同样的半径画出来不一样大、炸弹到 3.2 封顶；现在一个比例：125 毫米榴弹 r 9.6（S 3.8，跟原来一样大）、
  --   航空火箭弹 r 12、小直径炸弹 r 18、500 磅 r 30（S 12）、2000 磅 r 50（S 20）——2000 磅每一层、每一团的摆放都是 500 磅的 1.7 倍、榴弹的 5 倍。
  --   各层（一颗粒子最多 100 格，到顶的靠多摆几团）：白闪 1.8～3 r；白热的芯 0.75～1.2 r；火团一颗 1～3 r、主团 + 边上 2～6 团离开 0.3～0.65 r；
  --   火舌冲出去 0.7～1.6 r；土柱冲到 3～8 r 高、一颗 6.4 r；土的喷溅两三道、各歪 0～35°；黑烟一颗 8 r；烟团 3～8 团叠成 0.6～2.2 r 高、
  --   往一边歪的一根；贴地扬尘圈推出去 1.6～3.6 r；尘云正中一团、四周一圈离开 0.75～1.25 r（炸弹、r ≥ 25 的里圈 1.3～1.7 r、外圈 2.4～2.8 r）；
  --   r > 17 的四周再掀起 1～4 团土和黑烟（0.6～1.05 r）；弹坑焦痕直径 1.1～1.45 r
  --   KR：手雷、炸药、高炮弹的 splash 是玩法上的范围（杀伤步兵、近炸引信），比装的那点药大得多——画的时候按 0.3 / 0.2 倍算；
  --   RMAX：炮弹封顶 26（155 毫米榴弹炮）；车载反坦克导弹 r 只有 3～4（串联破甲战斗部炸开照样不小），画的时候不小于 6
  -- BX：爆炸用的几个常数（Fx.init 的局部变量快到 Lua 一个函数 200 个的上限了，装在一张表里）——
  --   KR 各类画的时候半径乘几、RMAX 封顶、SSH 125 毫米榴弹（最常见）的 S（预建按它）、KF 灯和余火的大小 / 半径、RMIN 灯和余火最小多大、
  --   WPAT 几团烟、几道土各喷多少颗：按这一串轮着取（从随机的一处起头）——一团团多少不一，加起来跟平均的一样（粒子预算是定的）
  local BX = {
    KR = { nade = 0.3, flak = 0.2 }, RMAX = { shell = 26, nade = 12, flak = 6 }, SSH = 0.4 * 9.6,
    KF = { nade = 0.5, shell = 0.75, rkt = 0.8, msl = 0.9, bomb = 1, flak = 0.6, wreck = 0.8 }, RMIN = { shell = 5, rkt = 6, msl = 9, bomb = 24, wreck = 10 },
    WPAT = { 1.35, 0.65, 1.15, 0.85, 1.0 },
    LEAD = 0.045,   -- 12-03：火星先出，火、土、烟晚这么久（两三帧：看得出先后，又不觉得爆炸慢半拍）；G.fxLead 可以临时改（测试）
  }
  -- 大的（S > 5.5：r 14 以上）按 1.44 倍一档取（隔一档）：炸弹、导弹、炮兵的半径五花八门，一档一套发射器，档太多发射器池装不下
  --   （满了要借别的档、收别的层，回头又现建）；摆放、颗数照旧按 r 连续变，大小差不到两成看不出来（每颗粒子本身还有 ± 两成的起伏）
  function BX.snap(S)
    if S <= 5.5 then return S end
    return 1.44 ^ math.floor(math.log(S) / math.log(1.44) + 0.5)
  end
  local clouds = {}   -- 久留尘云的到期时间（同时最多 8 团）
  -- 斜着打进地里的弹：土柱往哪边掀（垂直落下的朝天，越斜越顺着来弹方向往前倒）
  local function tiltUp(dv)
    if typeof(dv) ~= "Vector3" or dv.Magnitude < 0.5 then return UP end
    local du = dv.Unit
    local cosI = math.clamp(-du.Y, 0, 1)
    local fwd = V(du.X, 0, du.Z)
    local u = V(0, 0.55 + cosI, 0) + ((fwd.Magnitude > 1e-3) and fwd.Unit or V()) * (1 - cosI) * 0.9
    return u.Unit
  end
  -- 12-03（用户「现在爆炸的特效不够丰富 要炮弹击中先有火花 再有各种 以及拖着火光和火花四处炸射出去的一堆零件」）：
  --   起爆那一刻先迸出去的一把火星（烧红的破片）——比火早 BX.LEAD 秒，往四周上方又快又直地窜出去、拉成细长的亮线，
  --   零点几秒到一秒多带着重力落下（榴弹十二三颗、炸弹二十六颗；破甲弹少四成）
  VL.def("eFrag", function(S)
    local R = 2.5 * S
    return { tex = TX.GLOW, life = { 0.35, 1.1 }, spd = { 4 * R + 30, 9 * R + 60 }, spread = 78, drag = 1.6, acc = V(0, -46, 0),
      size = nseq(0, 0.55, 1, 0.1), tr = nseq(0, 0, 0.8, 0.15, 1, 1), col = cseq(0, RGB(255, 248, 220), 0.35, RGB(255, 200, 100), 1, RGB(255, 110, 40)),
      le = 1, li = 0, bright = 4, vp = true, sq = nseq(0, 2.6, 1, 1), prio = 3 }
  end)
  -- 炮弹打在钢甲上（用户 11-21：打中目标，如果是金属也要有火花）：再迸一大把亮的火星（顺着飞的方向拉成线、带重力落下），一下白热的闪光
  -- 12-03 起分三拍（hotSparks）：
  --   0 秒       白闪 + 顺着装甲面法线迸的一大把（hsSpark）+ 贴着装甲面往四周溅开的一圈（hsRing）
  --   0.04 秒    几颗又大又慢、飞得久的火星拉着弧落下去（hsLong）+ 一小团灰褐的烟（hsPuff）；两三块带火的小碎块崩出去（Shards.lua）；
  --              榴弹、破甲弹的火和烟这时候才出来（boom 的第二拍）
  --   0.1 秒起   弹着点再滋两三下小火星（hsSpurt：烧红的钢渣）
  VL.def("hsRing", function()
    return { tex = TX.GLOW, life = { 0.25, 0.7 }, spd = { 35, 95 }, dir = NID.Front, spread = { 180, 9 }, drag = 1.2, acc = V(0, -50, 0),
      size = nseq(0, 0.5, 1, 0.1), tr = nseq(0, 0, 1, 0.3), col = cseq(RGB(255, 240, 196), RGB(255, 160, 70)), le = 1, li = 0, bright = 4,
      vp = true, sq = nseq(0, 2.4, 1, 1), prio = 3 }
  end, true)
  VL.def("hsLong", function()
    return { tex = TX.GLOW, life = { 1.0, 2.2 }, spd = { 22, 58 }, dir = NID.Front, spread = 50, drag = 0.35, acc = V(0, -42, 0),
      size = nseq(0, 0.6, 0.6, 0.4, 1, 0.12), tr = nseq(0, 0, 0.75, 0.1, 1, 1), col = cseq(0, RGB(255, 246, 210), 0.3, RGB(255, 196, 96), 1, RGB(255, 96, 36)),
      le = 1, li = 0, bright = 4, vp = true, sq = nseq(0, 1.8, 1, 0.5), prio = 3 }
  end, true)
  VL.def("hsPuff", function()
    return { tex = TX.SMOKE, life = { 1.0, 1.9 }, spd = { 4, 12 }, dir = NID.Front, spread = 40, drag = 2.2, acc = V(0, 2, 0), wind = true, rot = 25,
      size = nseq(0, 1.2, 0.4, 3.4, 1, 5.5), tr = nseq(0, 0.45, 0.5, 0.65, 1, 1), col = cseq(RGB(120, 110, 98), RGB(160, 154, 146)), prio = 2 }
  end, true)
  VL.def("hsSpurt", function()
    return { tex = TX.GLOW, life = { 0.3, 0.8 }, spd = { 10, 34 }, dir = NID.Front, spread = 55, drag = 0.6, acc = V(0, -48, 0),
      size = nseq(0, 0.38, 1, 0.08), tr = nseq(0, 0, 1, 0.3), col = cseq(RGB(255, 226, 150), RGB(255, 120, 44)), le = 1, li = 0, bright = 3.5,
      vp = true, sq = nseq(0, 1.8, 1, 0.8), prio = 3 }
  end, true)
  VL.def("hsSpark", function()
    return { tex = TX.GLOW, life = { 0.35, 1.1 }, spd = { 40, 120 }, spread = 65, dir = NID.Front, drag = 0.8, acc = V(0, -60, 0),
      size = nseq(0, 0.6, 1, 0.1), tr = nseq(0, 0, 1, 0.3), col = cseq(RGB(255, 236, 180), RGB(255, 160, 70)), le = 1, li = 0, bright = 4,
      vp = true, sq = nseq(0, 2.4, 1, 1), prio = 3 }
  end, true)
  VL.def("hsFlash", function(s)
    return { tex = TX.GLOW, life = { 0.08, 0.14 }, spd = { 0, 0 }, size = nseq(0, 3 * s, 1, 5.5 * s), tr = nseq(0, 0, 1, 1),
      col = cseq(RGB(255, 245, 220), RGB(255, 210, 150)), le = 1, li = 0, bright = 6, z = 2, prio = 1 }
  end)
  -- s：大小（服务器按口径：坦克炮 2.1 上下）。远近按看上去的远近（原来按真的距离 1500 格一刀切：开镜、吊舱里看远处打中的车什么都没有）；
  --   远处的粒子 VfxLib 缩小了摆在镜头跟前画（引擎离远了不画粒子）；带火的小碎块远处由 FarBoom.lua 画亮点
  G.hitSparkN = 0   -- 测试用
  local function hotSparks(p, n, s)
    local tl = VL.lod(p)
    local far = G.farFx and G.farFx.hit(p, n, s) or nil   -- 远处：白闪 + 火星画在「远处的车」那一层上面（车的替身盖着粒子）
    local SH = G.shards
    G.hitSparkN += 1
    if tl > 2 then   -- 看上去 1100 格以外：只留一下白闪；远处的照样崩两块带火的小碎块（亮点）
      if tl == 3 then VL.emit("hsFlash", s, lookCF(p + n * 0.3, n), 1) end
      if far and SH then
        task.delay(0.04, function()
          SH.burst(p + n * 0.5, { n = 2, axis = (n + UP * 0.7).Unit, deg = 55, v0 = 22, v1 = 55, burn = { 0.5, 1.3 }, size = 0.6, keep = 2, ev = far })
        end)
      end
      return
    end
    local K = VL.perfK() * ((tl == 2) and 0.5 or 1)
    local cf = lookCF(p + n * 0.3, n)
    -- ① 0 秒：白闪 + 顺着法线的一大把 + 贴着装甲面的一圈
    VL.emit("hsFlash", s, cf, 1)
    VL.emit("hsSpark", 1, cf, 22 * s * K)
    local tan = n:Cross((math.abs(n.Y) < 0.95) and UP or V(1, 0, 0)).Unit
    local q = p + n * 0.25
    VL.emit("hsRing", 1, CFrame.lookAt(q, q + tan, n), 12 * s * K)
    -- ② 0.04 秒：又大又慢的几颗、一小团烟、带火的小碎块
    local up = (n + UP * 0.7).Unit
    task.delay(0.04, function()
      VL.emit("hsLong", 1, lookCF(p + n * 0.3, up), (3 + 2.5 * s) * K)
      if tl == 1 then VL.emit("hsPuff", 1, cf, 2 + s) end
      if SH then
        SH.burst(p + n * 0.5, { n = (s >= 2) and 3 or 2, axis = up, deg = 55, v0 = 22, v1 = 55, burn = { 0.5, 1.3 }, size = 0.6, keep = 3, sparkK = 0.7, ev = far })
      end
    end)
    -- ③ 0.1 秒起：弹着点再滋两三下
    if tl == 1 then
      local t = 0.09
      for _ = 1, (s >= 2) and 3 or 2 do
        task.delay(t + VL.rand(0, 0.05), function()
          VL.emit("hsSpurt", 1, lookCF(p + n * 0.25, VL.jitter((n + UP * 0.4).Unit, 25)), (3 + 2 * s) * K)
        end)
        t += 0.07
      end
    end
  end
  G.hotSparks = hotSparks   -- 测试用

  -- 航炮、小口径炮弹（机炮榴弹）：白闪、一小团火、几颗火星、按地面一小团土 + 碎渣（水里一小柱水）；400 格内照亮一下
  -- 机关炮的榴弹炸在地上（用户 11-29「机炮打到地面效果再强一点」）：闪光、火球大三成、火球多一团留得久一点，土和碎土块多一倍，
  --   火星多一把，灯照得更远（原来 12 格、400 格内才点）
  local function gunBoom(p, r, hs, dv, water, air, metal, tl, K, d)
    local s = r / 3.6
    VL.emit("acFlash", s * 1.3, CFrame.new(p), 1)
    if tl <= 2 then VL.emit("acCore", s * 1.3, CFrame.new(p), 3) end
    if tl == 1 then VL.emit("acSpark", 1, upCF(p, UP), 8 * K) end
    if not air and not metal and tl <= 2 then
      if water then
        VL.emit("Imp_spout", 1, upCF(p, UP), 6 * K, "L")
      else
        local code = codeOf(hs)
        local cf = upCF(p, tiltUp(dv))
        VL.emit("acDust", s * 1.25, cf, 7 * K, code)
        if tl == 1 and d < 900 then VL.emit("acChips", s * 1.2, cf, 10 * K, code) end
        G.groundDust(p, UP, tiltUp(dv), code, "3", tl == 2)   -- 用户 11-29「机炮……打到地面要有高高大大的烟雾粉尘」
      end
    end
    if d < 700 then flash(p + V(0, 2, 0), RGB(255, 190, 110), 20, 4.5, 0.15) end
  end

  -- 车被打爆（服务器发的 c = "wreck"）：这一下是不是附近那辆车自己的殉爆——是的话 WreckFx 照这辆车的样子画殉爆的大火球（View 看到残骸那一帧），
  --   这里就只出声、震屏（原来两边各画一个大火球叠在一起，这一下几百颗、最大的九十多格）。11-27 审查 1：原来 30 格内有车（不管死活）就不画，
  --   老式扣血判毁（回机库判毁、战雷伤害出错回落）的步战车、悍马只剩一缕烟，车旁 30 格内的工事、坠毁的飞机也没了爆炸。现在三条都满足才跳过：
  --   · r 格内那辆车已经是残骸（Wreck 属性；属性和这条特效是服务器同一帧发的，属性先到）
  --   · WreckFx 会把它当殉爆画：WtWhy == "ammo"，或者没有 WtWhy（老式血量打光）的坦克
  --   · 是这一次的：View 还没处理到、处理了不到 2 秒，或者转盘车先烧完炸开的那一刻前后 2 秒（不是早就躺在那儿的老残骸）
  --   只看 r 格内离这一下最近的那辆车（11-27 复核：原来 30 格内任何一辆满足就算——殉爆那一刻旁边十几格的步战车被老式判毁，
  --   它自己那一下也被当成殉爆的、不画；服务器发的位置就在那辆车的车身 / 炮塔座圈上，最近的那辆就是它）
  local function ownCookOff(p, r)
    local now = os.clock()
    local bv, bem, bd = nil, nil, r
    for em, v in pairs(G.views or {}) do
      if v.kind == "veh" and v.hullF then
        local dd = (v.hullF.Position - p).Magnitude
        if dd < bd then bv, bem, bd = v, em, dd end
      end
    end
    if not bv then return false end
    local m = bv.em or bem
    if m and m:GetAttribute("Wreck") then
      local why = m:GetAttribute("WtWhy")
      if why == "ammo" or (why == nil and bv.def and bv.def.cat == "tank") then
        if not bv.wrecked or (bv.wreckT and now - bv.wreckT < 2) or (bv.cookT and math.abs(now - bv.cookT) < 2) then return true end
      end
    end
    return false
  end
  G.ownCookOff = ownCookOff   -- 测试用
  -- 同一处 0.6 秒内又来一个 c = "wreck" 的（老式判毁：Ents.lua 先发一个、Armor.lua / Air.lua 的 onDeath 又发一个）：只画一个、只响一声
  --   （同一批里的在 G.onFx 先挑了最大的那个；这里管跨批的）。own：这一下是不是附近那辆车自己的殉爆（ownCookOff，只出声不画）——
  --   11-27 复核：原来不分，殉爆那一下（不画）也登记了，0.6 秒内 15 格内另一辆车（非坦克）的爆炸被当成重复吞掉；现在只跟同一种的比
  local wreckSeen = {}
  local function wreckDup(p, own)
    local now = os.clock()
    for i = #wreckSeen, 1, -1 do
      local w = wreckSeen[i]
      if now - w.t > 0.6 then table.remove(wreckSeen, i)
      elseif w.own == own and (w.p - p).Magnitude < 15 then return true end
    end
    wreckSeen[#wreckSeen + 1] = { p = p, t = now, own = own }
    return false
  end
  -- hs 地面材质（钢甲：打在车上）、dv 来弹方向（服务器 G.explode 的 info）；am 炮弹的弹种（Ballistics 的 cls；火箭弹、导弹按战斗部，Ents.lua）：
  --   he / 没给：榴弹——白闪、火球、黑褐土柱、TNT 黑烟、土块、贴地扬尘圈、久留尘云、弹坑焦痕；
  --   heat / jet / atgm（破甲战斗部的炮射导弹、反坦克导弹、火箭弹）：破甲弹——闪光又白又尖、一道射流白光、火球小、土少偏灰、灰烟；
  --   mpat：在两者中间；can（霰弹）不炸；
  --   打在钢甲上：没有土柱、土块、扬尘、尘云、弹坑，火球小一点、黑烟多一点，迸一大把金属火星（穿甲弹打在钢甲上不是爆炸：spark 那边画火花）
  ---------------------------------------------------------------- 温压弹（用户 11-29「温压的爆炸效果是啥样的」：BMPT「攻击-T」的 9M120-1F）
  -- 现实里两段：先一小团炸药把燃料炸开成一团灰白的雾（一眨眼胀开、贴着地比高宽），零点一秒后整团同时点着——比普通高爆大一圈、
  --   白热转橙黄、翻滚着往上升的大火球，烧一秒多（普通高爆半秒）；贴地一圈很猛的冲击波把土推出去；火球升起来拖出一根黑烟柱、
  --   顶上散成一大团，火星一路往下掉；声音「啪」一下（扩散装药）再「轰」一声闷响（云爆）
  VL.def("tbMist", function(S)
    return { tex = TX.SMOKE, life = { 0.2, 0.3 }, spd = { 30 * S ^ 0.6, 60 * S ^ 0.6 }, spread = 180, drag = 9, acc = V(0, -2, 0), rot = 30,
      size = nseq(0, C100(3 * S), 0.4, C100(9 * S), 1, C100(11 * S)), tr = nseq(0, 0.2, 0.6, 0.3, 1, 1),
      col = cseq(RGB(218, 214, 204), RGB(184, 180, 170)), li = 1, le = 0, shape = { "Sphere", "Volume", "Outward" }, box = V(3 * S, 1.5 * S, 3 * S), prio = 1 }
  end)
  VL.def("tbFire", function(S)
    return { tex = TX.CORE, life = { 0.9 + 0.05 * S, 1.5 + 0.08 * S }, spd = { 8 * S ^ 0.7, 22 * S ^ 0.7 }, spread = 180, drag = 3.5, acc = V(0, 12 * S, 0), rot = 45,
      size = nseq(0, C100(6 * S), 0.25, C100(12 * S), 1, C100(15 * S)), tr = nseq(0, 0, 0.3, 0.04, 0.6, 0.3, 0.85, 0.65, 1, 1),
      col = cseq(0, RGB(255, 248, 220), 0.18, RGB(255, 200, 96), 0.5, RGB(242, 122, 42), 0.8, RGB(140, 52, 24), 1, RGB(60, 34, 22)),
      le = 0.9, li = 0, bright = 4, z = 2, shape = { "Sphere", "Volume", "Outward" }, box = V(7 * S, 3.5 * S, 7 * S), prio = 1 }
  end)
  VL.def("tbStem", function(S)
    return { tex = TX.SOOT, life = { 9, 14 }, spd = { 4 * S, 9 * S }, spread = 12, drag = 0.9, acc = V(0, 4 + 0.6 * S, 0), wind = true, rot = 10, wup = true,
      size = nseq(0, C100(4 * S), 0.3, C100(10 * S), 1, C100(18 * S)), tr = nseq(0, 1, 0.05, 0.1, 0.5, 0.25, 0.8, 0.6, 1, 1),
      col = cseq(0, RGB(255, 186, 120), 0.12, RGB(255, 255, 255), 1, RGB(236, 236, 236)), prio = 2 }
  end)
  VL.def("tbEmber", function(S)
    local r = 11.5 * S
    return { tex = TX.GLOW, life = { 1.4, 3.2 }, spd = { r * 1.2, r * 2.6 }, spread = 75, drag = 0.6, acc = V(0, -30, 0),
      size = nseq(0, 0.6, 1, 0.15), tr = nseq(0, 0, 0.7, 0.2, 1, 1), col = cseq(RGB(255, 222, 150), RGB(255, 120, 40)), le = 1, li = 0, bright = 3,
      vp = true, sq = nseq(0, 1.8, 1, 1), prio = 3 }
  end)
  do
    -- r：杀伤半径（格）；d：离镜头多远；air：半空炸；surf：脚下地面高；hs：打在什么上（钢甲上照样整团炸开：云雾是包着车炸的）
    function G.fxTb(p, r, d, hs, dv, air, water, surf)
      boomSound(p, 8, "msl", d, false, false)   -- 「啪」：扩散装药
      task.delay(0.12, function() boomSound(p, math.max(30, r * 2), "bomb", d, water and not air, not (air or water)) end)   -- 「轰」：云爆
      if d > 6000 and not (G.farFx and G.farFx.on(p)) then return end   -- 太远不画——除非算远处（VfxLib 缩小了摆在镜头跟前画，12-03）
      local S0 = math.clamp(r / 11.5, 0.8, 3.2)
      local S = S0 * 4.0
      local shR = r * 16 + 90
      local tl = VL.lod(p)
      local K = VL.perfK() * ((tl == 2) and 0.5 or 1)
      local function n(x) return math.max(1, x * K) end
      local code = codeOf(hs)
      local P = GPAL[code] or GPAL.d
      local up = tiltUp(dv)
      -- 第一段：灰白的燃料雾（远处看不清，不画）
      flash(p, RGB(255, 246, 228), 40, 6, 0.08)
      if tl <= 2 then
        VL.emit("eFlash", S * 0.35, CFrame.new(p), 1)
        VL.emit("tbMist", S, CFrame.new(p + V(0, 0.3 * S, 0)), n(10))
      end
      task.delay(0.12, function()
        -- 第二段：整团点着
        if d < shR then G.shake(math.clamp(r / 24, 0.3, 1) * (1 - d / shR)) end
        if G.concuss then G.concuss(d, r * 1.8, "bomb") end
        flash(p + V(0, 0.6 * S, 0), RGB(255, 176, 92), math.min(160, 50 + 6 * r), 14, 1.3, { day = VL.DAY_MUL_BIG })
        VL.emit("eFlash", S, CFrame.new(p), 2)
        VL.emit("tbFire", S, CFrame.new(p + V(0, 0.6 * S, 0)), (tl >= 3) and 4 or n(12))
        if tl >= 4 then return end
        if tl == 3 then
          VL.emit("eSoot", S, upCF(p, UP), 3, "b")
          return
        end
        -- 云雾边上几处跟着点着：一圈小火团（整团翻滚着烧的样子）
        local nb = 5
        for i = 1, nb do
          local a = (i / nb) * 2 * math.pi + math.random() * 0.7
          local rr = 2.6 * S * (0.6 + 0.4 * math.random())
          local q = p + V(math.cos(a) * rr, S * (0.2 + 0.5 * math.random()), math.sin(a) * rr)
          task.delay(0.03 + math.random() * 0.12, function() VL.emit("tbFire", S * 0.45, CFrame.new(q), n(3)) end)
        end
        VL.emit("tbEmber", S, upCF(p, up), n(18))
        if not air and not water then
          -- 贴地冲击波（比同样大的高爆猛：一圈冲击波 + 推出去的一整圈土）
          VL.emit("eShock", S * 1.3, upCF(V(p.X, surf + 1.2, p.Z), UP), 1)
          VL.emit("eRing", S * 1.15, lookCF(V(p.X, surf + 1, p.Z), V(1, 0, 0)), n(24 * P.dustK), code)
          VL.emit("eCol", S * 0.7, upCF(p, up), n(8 * P.dustK), code .. "g")
        elseif water then
          VL.emit("wRing", S, upCF(V(p.X, 0.6, p.Z), UP), 1)
          VL.emit("wMist", S, lookCF(V(p.X, 0.8, p.Z), V(1, 0, 0)), n(8))
        end
      end)
      if tl >= 3 then return end
      -- 火球升起来以后：黑烟柱 + 顶上一大团（蘑菇头），留十来秒
      task.delay(0.6, function()
        VL.emit("tbStem", S * 0.55, upCF(p + V(0, S, 0), UP), n(6))
        for i = 1, 4 do
          local a = (i / 4) * 2 * math.pi + math.random() * 0.8
          local q = p + V(math.cos(a) * S * 0.9, S * (2.2 + 0.6 * math.random()), math.sin(a) * S * 0.9)
          VL.emit("eBillow", S * 0.75, CFrame.new(q), n(2), code .. "b")
        end
      end)
      if not air and not water and p.Y - surf < 5 then
        VL.scorch(V(p.X, surf, p.Z), (10 + math.random() * 3) * S0 * 1.6, P.soot, P.scorch, groundNormal(p.X, p.Z))
        VL.burn(p, math.max(6, r * 0.9), 8)   -- 地上一片余火
      end
    end
  end
  -- rr（12-01）：服务器发的真的爆炸半径（G.explode 的 r，格）——画的大小按它（见上面 BX.KR）；没发的（残骸、导弹自毁、模拟测试）按 12 s
  G.boomInfo = {}   -- 测试用：最近一次落地 / 半空爆炸按的半径 rv、画的大小 S、整团往哪边歪 lean、远近档 tl
  local function boom(p, s, c, hs, dv, am, rr)
    s = s or 1
    local xr, jit, BI = VL.rand, VL.jitter, G.boomInfo   -- 特效自己的随机数、往随机一侧歪（VfxLib：不动 math.random 的序列）
    -- rs：按 s 推的半径——声音、震屏、耳鸣、算不算半空、温压弹、航炮弹、残骸照它（跟原来一样：这一回只改画的大小）
    local rs = 12 * s
    if am == "atgm" and not c then   -- 车载反坦克导弹（陶式、婴儿、短号：服务器的 boomKind 不认 atgm，杀伤半径只有 3～4 格）：
      c = "rkt"                      --   按破甲战斗部的火箭弹画、不小于破甲弹（原来按杀伤半径猜成了航炮弹的一小团火）
      rs = math.max(rs, 7.2)
    end
    if not c then c = (rs < 5 and "gun") or (rs < 13 and "shell") or (rs < 26 and "msl") or "bomb" end
    if am == "can" then return end
    local metal = hs ~= nil and HitSurf.METAL[hs] == true
    if metal and am == "ap" then return end
    -- 飞机、直升机撞地 / 相撞（服务器 crash()、空中相撞）：残骸自己照坦克殉爆炸（Fly.lua G.airWreckNear、WreckFx airCrashFx / airBlastFx）
    if c == "wreck" and G.airWreckNear and G.airWreckNear(p, 90) then return end
    local own = (c == "wreck") and ownCookOff(p, 30)
    if c == "wreck" and wreckDup(p, own) then return end
    local d = (p - cam.CFrame.Position).Magnitude
    local gy = MapM.height(p.X, p.Z)
    local water = gy < 0.3 and p.Y < 5 and not metal   -- 打在船身上（吃水线附近）算打在钢甲上，不是水柱
    local surf = (gy < 0.3) and 0 or math.max(gy, 0)
    if surf > 0 and G.groundSkin and MapM.skinTop then   -- 地表皮（赤桥雪谷）：贴地的那几层（焦痕、扬尘圈）照皮的高度摆；在桥面上的不动
      local st = MapM.skinTop(p.X, p.Z)
      if st and math.abs(st - surf) < 2 then surf = st end
    end
    local air = c == "flak" or ((not metal) and (p.Y - surf) > math.max(6, rs * 0.6))
    if c == "tb" then return G.fxTb(p, rs, d, hs, dv, air, water, surf) end   -- 温压弹：自己那一套（上面 G.fxTb）
    boomSound(p, rs, c, d, water and not air, not (metal or air or water))
    -- rv：画的大小按的爆炸半径（残骸、航炮弹照原来按 s：残骸不是按半径炸的，航炮弹有自己那一套 gunBoom）
    local rv = rs
    if c ~= "wreck" and c ~= "gun" then
      rv = ((type(rr) == "number" and rr > 0) and rr or rs) * (BX.KR[c] or 1)
      if am == "atgm" then rv = math.max(rv, 6) end
      rv = math.min(rv, BX.RMAX[c] or 80)
    end
    -- 太远不画——除非这一处算远处（VfxLib 把远处的粒子缩小了摆在镜头跟前画，12-03：原来炮弹 5000 格、航炮弹 1600 格以外整个不画，
    --   吊舱里六七公里外看自己的弹落下去什么都没有）
    if d > ((c == "gun") and 1600 or ((c == "bomb" or c == "wreck" or rv >= 25) and 9000 or 5000)) and not (G.farFx and G.farFx.on(p)) then return end
    if c ~= "gun" then   -- 离得近震一下
      local shR = rs * 12 + 60
      if d < shR then G.shake(math.clamp(rs / 32, 0.12, 0.85) * (1 - d / shR)) end
      if G.concuss then G.concuss(d, rs, c) end   -- 近处：耳鸣、发闷、一白一糊（Shock.lua）
    end
    -- 车殉爆（服务器 Wt.lua 殉爆那一下 s 4.2～4.6、老式判毁的坦克 s 2～2.4）：WreckFx.lua 照车的样子画火球、碎块、黑烟，这里只出声、震屏（见 ownCookOff）
    if own then return end
    local t = os.clock()
    if t - RT.boomT > 0.25 then RT.boomT, RT.boomN = t, 0 end
    RT.boomN += 1
    if c == "gun" then
      local tlg = VL.lod(p)
      gunBoom(p, rs, hs, dv, water, air, metal, tlg, VL.perfK() * ((RT.boomN > 6) and 0.5 or 1) * ((tlg == 2) and 0.5 or 1), d)
      return
    end
    local wreck = c == "wreck"
    -- S：画的大小（S = 0.4 r，半空 0.3 r，见上面 BX）；残骸照原来按 s、封顶 3.2
    local S = wreck and math.clamp(rs / 11.5, 0.4, 3.2) or BX.snap(0.4 * rv * (air and 0.75 or 1))
    local heat = am == "heat" or am == "jet" or am == "atgm"
    local mp = am == "mpat"
    local R = math.max(rv * (BX.KF[c] or 0.8), BX.RMIN[c] or 3)
    local long = c == "bomb" or c == "msl" or c == "wreck"
    local dirU = (typeof(dv) == "Vector3" and dv.Magnitude > 0.5) and -dv.Unit or UP   -- 迎着来弹的方向
    -- E10 光：照亮四周（VfxLib.flash 只点离镜头 range + 400 格以内的——远处、开镜看远处的落点不点灯，远处靠下面的白闪看落点）；
    --   白天最多亮 1.5 倍（同殉爆的大灯：Realistic 光照下白天再乘 2.5 一大片过曝）
    local dk = G.dayK and G.dayK() or 0
    flash(p + V(0, R * 0.5, 0), RGB(255, 170, 90), math.min(120, 30 + 4 * rv), 10, long and 0.8 or 0.5, { day = VL.DAY_MUL_BIG })   -- 慢一点灭（同火球）
    -- 残骸（车、工事被打爆，s 2～4.6）不是按爆炸半径炸的：下面按 r 摆的几团火、烟按它画的大小算（rs 十几到五十几格，按它摆会散成一地小火）
    if wreck then rv = 2.5 * S end
    -- 远近分档：VfxLib.lod 的 400 / 1100 / 2500 格按 r 放大缩小（√(r / 10)，0.75～2.2 倍）——2000 磅的烟柱两千格外照样画全，
    --   小的近一点就少画；同一时刻扎堆的（集束、齐射）、机器跟不上的少画
    local _, _, de = VL.lod(p)
    local g = wreck and 1 or math.clamp(math.sqrt(rv / 10), 0.75, 2.2)
    local tl = (de <= 400 * g and 1) or (de <= 1100 * g and 2) or (de <= 2500 * g and 3) or 4
    local K = VL.perfK() * ((RT.boomN > 6) and 0.5 or 1) * ((tl == 2) and 0.5 or 1)
    local function n(x) return x * K end
    local up = tiltUp(dv)
    -- 远处的这一处（12-03 用户「要能在光电吊舱清晰看清」）：火、烟、火星是真的粒子，VfxLib 缩小了摆在镜头跟前画（见 VfxLib.lua 文件开头）；
    --   这里只给 FarBoom 登记一下——带火的碎块远处由它画亮点（中间挡没挡着按这一处查）
    local farEv = G.farFx and G.farFx.blast(p, rv) or nil
    -- 带火的碎块（Shards.lua，12-03「拖着火光和火花四处炸射出去的一堆零件」）：跟着火一起炸出去——榴弹两三块、炸弹六到八块、残骸六块；
    --   打在车上顺着装甲面朝外崩；半空的往四面八方。近处是真零件（看上去 1100 格以内），远处那一层只画亮点和亮线
    local function bits()
      local SH = G.shards
      if not SH or water or c == "flak" or (rv < 7 and not wreck) then return end
      if not (farEv or tl <= 2) then return end
      local nb = wreck and 6 or math.clamp(math.floor(rv / 4.5), 2, 8)
      local o = { n = nb, big = (rv >= 20 or wreck) and 1 or 0, v0 = 30 + rv, v1 = math.min(150, 60 + 2.2 * rv), burn = { 1.2, 3.5 },
        size = (rv < 12 and not wreck) and 0.7 or 1, keep = 6, ev = farEv, spread = rv * 0.1 }
      if metal then o.axis, o.deg, o.n = (dirU + UP * 0.6).Unit, 65, math.min(nb, 4)
      elseif air then o.axis, o.deg, o.n = UP, 180, math.min(nb, 4) end
      SH.burst(p + UP * 1.2, o)
    end
    local lead = (G.fxLead ~= nil) and G.fxLead or BX.LEAD
    if tl == 4 then   -- 很远（开镜也看着很远）：夜里闪一下；大的留两团烟（看得见落点）
      if dk < 0.5 then VL.emit("eFlash", S, CFrame.new(p), 1, heat and "H" or nil) end
      if S >= 0.8 and not air then VL.emit(water and "wCol" or "eSoot", S, upCF(p, UP), 2) end
      if farEv then task.delay(lead, bits) end
      return
    end
    -- 这一下整团往哪边歪一点（12-01「不规则的烟雾和火焰」：火、烟顺着它偏，再加上各团自己乱歪，整团不对称）
    local la = xr(0, 2 * math.pi)
    local lean = V(math.cos(la), 0, math.sin(la)) * xr(0.12, 0.3)
    local fireUp = ((metal and dirU or up) + lean).Unit
    BI.rv, BI.S, BI.lean, BI.tl = rv, S, lean, tl
    -- 12-03（用户「要炮弹击中先有火花 再有各种」）分两拍：
    --   ① 0 秒：E1 白闪 + 火星先迸出去——地上：一把烧红的破片往四周上方窜（eFrag）；打在车上：金属火星迎着来弹溅（eMetal）；
    --      半空：往四面八方（eSparkA）；破甲弹、多用途弹：聚能射流那一道白光（eJet）
    --   ② lead 秒以后（rest）：白热的芯、火、土柱、土的喷溅、烟、扬尘圈、尘云、弹坑……（原来全在同一帧出来）；带火的碎块跟着火一起炸出去
    VL.emit("eFlash", S, CFrame.new(p), 1, heat and "H" or nil)
    if tl <= 2 then
      if air then
        VL.emit("eSparkA", S, CFrame.new(p), n(6 + rv / 2))
      elseif metal then
        VL.emit("eMetal", 1, upCF(p, dirU), n(20))   -- 再加上 spark 消息那边的 hotSparks（服务器炮弹打在钢甲上另发一条 spark）
        if heat then VL.emit("eJet", S, upCF(p, dirU), n(7)) end
      elseif not water then
        VL.emit("eFrag", S, upCF(p + up * 0.5, up), n(math.min(26, 6 + rv * 0.7) * ((heat and 0.6) or 1)))
        if (heat or mp) and not wreck then VL.emit("eJet", S, upCF(p, dirU), n(heat and 7 or 4)) end
      end
    end
    local function rest()
    -- E1' 白热的芯（12-01「内心是白色的」：一闪之后正中还亮着零点几秒的一团白，外面是火）
    VL.emit("eCore", S, upCF(air and p or (p + up * (0.12 * rv)), UP), (tl == 3) and 2 or math.max(2, n(math.min(6, 3 + rv / 12))))
    -- （热浪不做：12-01 做过一版玻璃团，用户「坦克爆炸目前是在冒泡泡」，拆了——见 VfxLib.lua「热浪：不做」）
    -- E2 火：几团错开、各朝各的方向（12-01「爆炸需要战雷那种不规则的烟雾和火焰」；原来落地是一股 32° 往上喷的火、半空是一个火球）
    local bk = ((heat and 0.75) or (mp and 0.85) or (metal and 0.8) or 1) * ((water and not air) and 0.6 or 1)
    local nf = (tl == 3) and 4 or math.max(3, n(4 * ((heat and 0.75) or 1)))   -- 主团几颗
    if air then   -- 半空炸：主团 + 边上一两团（各往一个方向错开 0.35～0.7 r），拼成一团不圆的火
      VL.emit("eBall", S * bk, CFrame.new(p), nf)
      if tl <= 2 then
        for _ = 1, (rv >= 10) and 2 or 1 do
          local o = V(xr(-1, 1), xr(-0.6, 0.8), xr(-1, 1))
          o = (o.Magnitude > 0.05) and o.Unit or UP
          VL.emit("eBall", S * bk, CFrame.new(p + o * (rv * xr(0.35, 0.7))), math.max(2, n(2)))
        end
      end
    else   -- 落地、打在车上、水面：主团在炸点，边上几团往外歪（大的第三团起晚几帧再拱出来）
      VL.emit("eBurst", S * bk, upCF(p + up * (0.08 * rv), jit(fireUp, 10)), nf)
      if tl <= 2 then
        local nl = metal and 1 or math.clamp(math.floor(1.5 + rv / 9), 2, 7)   -- 边上几团：榴弹 2、500 磅 4、2000 磅 6
        local sk = 1 + 0.4 * math.clamp((rv - 20) / 30, 0, 1)   -- 大炸弹摆得更开（一颗粒子到顶了，靠摆开撑大）
        local a0 = xr(0, 2 * math.pi)
        for i = 1, nl do
          local a = a0 + (i - 1) * 2 * math.pi / nl + xr(-0.5, 0.5)
          local out = V(math.cos(a), 0, math.sin(a))
          local q = p + out * (rv * xr(0.3, 0.65) * sk) + up * (rv * xr(0.05, 0.35))
          local cf = upCF(q, jit((fireUp + out * xr(0.3, 0.8)).Unit, 12))
          local cnt = math.max(2, n(2 + ((rv >= 20) and 1 or 0)))
          if i <= 2 then
            VL.emit("eBurst", S * bk, cf, cnt)
          else   -- 同一帧一层只在几处喷（VfxLib 文件开头 (b)）：后面几团隔几帧——火边上又鼓出来一团，像战雷大炸弹那样一团团往外拱
            task.delay(0.05 * (i - 2) + xr(0, 0.03), function() VL.emit("eBurst", S * bk, cf, cnt) end)
          end
        end
      end
      -- E2'' 火舌：几道细长的火往上、往四周甩出去（破甲弹、水面上少一半）
      if tl <= 2 then
        VL.emit("eTongue", S, upCF(p + up * (0.1 * rv), fireUp), math.max(2, n(math.min(12, 3 + rv / 5) * ((heat and 0.5) or 1) * ((water and 0.5) or 1))))
      end
    end
    local code = codeOf(hs)
    local P = GPAL[code]
    if tl == 3 then   -- 中远：闪光、白芯、主团火、几团烟
      if air then VL.emit("eAirSoot", S, CFrame.new(p), 2, long and "b" or nil)
      elseif water then VL.emit("wCol", S, upCF(p, UP), 3)
      else
        VL.emit(heat and "eGrey" or "eSoot", S, upCF(p, fireUp), 2, (long and not heat) and "b" or nil)
        if not metal and not wreck then VL.emit("eCol", S, upCF(p, up), 2, code .. ((heat or mp) and "g" or "")) end
      end
      return
    end
    if air then   -- 半空炸：黑烟两三团错开、各往一边飘、大小不一（高炮的就是这几团），不是一个圆球（火星 12-03 挪到第一拍先出）
      local ns = (rv >= 10) and 3 or 2
      local tot = 4 + rv / 4
      for i = 1, ns do
        local o = V(xr(-1, 1), xr(-0.4, 1), xr(-1, 1))
        o = (o.Magnitude > 0.05) and o.Unit or UP
        local q = (i == 1) and p or (p + o * (rv * xr(0.25, 0.55)))
        VL.emit("eAirSoot", S, CFrame.new(q), math.max(1, n(tot * ((i == 1) and 0.45 or (0.55 / (ns - 1))))), long and "b" or nil)
      end
      return
    end
    if water then   -- 海面：白色水柱 + 一圈水雾 + 平躺的一圈白沫
      VL.emit("wCol", S, upCF(p, UP), n((10 + rv / 2) * 1.2))
      VL.emit("wMist", S, lookCF(V(p.X, 0.8, p.Z), V(1, 0, 0)), n(8 + rv / 3))
      VL.emit("wRing", S, upCF(V(p.X, 0.6, p.Z), UP), 1)
      return
    end
    if metal then   -- 打在车上：黑烟（破甲弹灰烟）顺着歪的方向翻（金属火星、射流 12-03 挪到第一拍先出）
      VL.emit(heat and "eGrey" or "eSoot", S, upCF(p, jit(fireUp, 8)), n(heat and 2 or 4))   -- 12-07：原来 4 / 9 颗
      return
    end
    -- E3 土柱（车、飞机被打爆没有）、土的喷溅、射流、火星、冰晶
    if not wreck then
      local dkk = ((heat and 0.6) or (mp and 0.8) or 1) * P.dustK
      local fill = math.clamp(16 * S / 100, 1, 2)   -- 土柱一颗到顶了（16 S > 100 格）：多喷几颗，把按 r 放大的土柱填满
      VL.emit("eCol", S, upCF(p, jit(up, 8)), n(18 * dkk * fill), code .. ((heat or mp) and "g" or ""))
      -- 土的喷溅：两三道，各往一边歪 0～35°、一道比一道猛（emitK 按道改初速），一道道往上、往外甩开——不是一把对称的扇子；
      --   近处才画（远了看不出一条条）；破甲弹不画（射流往前，掀起的土少，粒子预算留给射流）
      if tl == 1 and not heat then
        local nj = (rv >= 8) and 3 or 2
        local tot = (12 + rv / 2) * ((mp and 0.8) or 1) * math.min(P.dustK, 1.2)
        local v1, v2 = 32 * math.sqrt(S), 70 * math.sqrt(S)
        local o = math.floor(xr(0, 5))
        for j = 1, nj do
          local k = xr(0.75, 1.25)
          VL.emitK("eSpray", S, upCF(p, jit(up, 35)), n(tot / nj * BX.WPAT[(j + o) % 5 + 1]), code, { v1 * k, v2 * k }, 16)
        end
      end
      if P.spark and d < 1500 then VL.emit("eSpark", S, upCF(p, up), n(8 + rv / 2)) end   -- （射流 12-03 挪到第一拍先出）
      if P.snow then
        VL.emit("eIce", 1, upCF(p, up), n(12))
        -- 雪底下的冻土（11-28 晚）：一股褐色的土跟着雪一起掀起来——白地上看得见炸在哪
        VL.emit("eCol", S, upCF(p, up), n(8 * ((heat and 0.6) or (mp and 0.8) or 1)), "d" .. ((heat or mp) and "g" or ""))
      end
    end
    -- E4 黑烟（破甲弹灰烟）：顺着这一下歪的方向往上翻
    --   12-07（用户「目前爆炸烟雾太大 火光留下就行」）：颗数减一半
    if heat then VL.emit("eGrey", S, upCF(p, jit(fireUp, 8)), n(1.8))
    else
      local sf = math.clamp(10 * S / 100, 1, 1.6)
      VL.emit("eSoot", S, upCF(p + up * (0.15 * rv), jit(fireUp, 8)), n((2.5 + rv / 16) * (mp and 0.75 or 1) * sf), long and "b" or nil)
    end
    -- E4'' 立体翻卷的烟团：3～8 团叠成往一边歪的一根（12-01「不规则的烟雾」：越高越往 lean 那边偏、离中心随机 0.1～0.5 r、
    --   一团团颗数不一、大小两档交替，往上翻得不齐；原来四团等间隔绕着中心一圈，一根规整的柱子）
    if not wreck and tl <= 2 and S >= 0.9 then
      local nb = math.clamp(math.floor(2 + rv / 14), 2, 4)   -- 12-07（「爆炸烟雾太大」）：原来 3～8 团
      local o = math.floor(xr(0, 5))
      for i = 1, nb do
        local f = (i - 1) / math.max(1, nb - 1)
        local h = rv * (0.6 + 1.6 * f) * xr(0.85, 1.15)
        local a = xr(0, 2 * math.pi)
        local off = rv * xr(0.1, 0.5) * (1 - 0.35 * f)
        local q = p + V(math.cos(a) * off, h, math.sin(a) * off) + lean * (h * 1.2)
        local cnt = math.max(1, n(((heat and 1) or 1.5) * BX.WPAT[(i + o) % 5 + 1]))
        VL.emit("eBillow", S * ((i % 2 == 0) and 0.8 or 1.05), upCF(q, UP), cnt, code .. (long and "b" or "-"))   -- 大小两档交替（随机档：一炸要现建三四档发射器）
      end
    end
    -- 大的（r > 17：小直径炸弹起）：四周再掀起几团土、黑烟，各往外歪——拼起来一大片往上、往外拱（战雷大炸弹那样一团团鼓出来，不是一个圆的）；
    --   一颗粒子 100 格封顶，靠一团团往外摆撑大：1～4 团，离炸点 0.6～1.05 r
    if not wreck and rv > 17 and tl <= 2 then
      local ns = math.clamp(math.floor((rv - 10) / 8), 1, 4)
      local Ss = math.min(S * 0.5, 6.5)
      local a0 = xr(0, 2 * math.pi)
      for i = 1, ns do
        local a = a0 + (i - 1) * 2 * math.pi / ns + xr(-0.4, 0.4)
        local out = V(math.cos(a), 0, math.sin(a))
        local rr2 = rv * xr(0.6, 1.05)
        local qx, qz = p.X + out.X * rr2, p.Z + out.Z * rr2
        local q = V(qx, math.max(MapM.height(qx, qz), 0) + 1.5, qz)
        VL.emit("eCol", Ss, upCF(q, jit((up + out * 0.5).Unit, 12)), math.max(2, n(9 * P.dustK)), code .. ((heat or mp) and "g" or ""))
        VL.emit("eSoot", Ss, upCF(q + V(0, 0.25 * rv, 0), jit(UP, 15)), 1, "b")
      end
    end
    -- E5 土块（车、飞机被打爆：真的钢板碎块，WreckFx.lua）
    if wreck then
      if G.wreckChunks and d < 1500 then G.wreckChunks(p, R, K, 6) end
    elseif tl == 1 then
      local cn = n(22 * ((heat and 0.45) or (mp and 0.75) or 1))
      local cu = jit(up, 10)
      if P.snow then   -- 雪块、冻土块一半一半（原来七三：白地上看不出土块）
        VL.emit("eClod", S, upCF(p, cu), cn * 0.5, code)
        VL.emit("eClod", S, upCF(p, cu), cn * 0.5, code .. "D")
      else
        VL.emit("eClod", S, upCF(p, cu), cn, code)
      end
    end
    -- E6 冲击扬尘圈（贴地往外推的一整圈；一颗到顶了的多几颗）
    if tl == 1 or S >= 1.3 then
      local rk = ((heat and 0.7) or (mp and 0.9) or 1) * (P.snow and 1.3 or ((code == "n") and 1.4 or 1)) * P.dustK
      VL.emit("eRing", S, lookCF(V(p.X, surf + 1, p.Z), V(1, 0, 0)), n(16 * rk * math.clamp(21 * S / 100, 1, 1.8)), code)
    end
    if (long or c == "rkt") and (wreck or rv >= 7) and tl == 1 then VL.emit("eShock", S, upCF(V(p.X, surf + 1.2, p.Z), UP), 1) end
    -- E7 久留尘云：慢慢沉降、顺风散开（同时最多 8 团，多了新来的不画这层）
    if not wreck and S >= 0.6 then
      local now = os.clock()
      for i = #clouds, 1, -1 do if clouds[i] < now then table.remove(clouds, i) end end
      if #clouds < 8 then
        local ck = ((heat and 0.6) or (mp and 0.8) or 1) * (P.snow and 1.3 or ((code == "n") and 1.4 or 1)) * P.dustK
        VL.emit("eCloud", S, upCF(V(p.X, surf + 2 * S, p.Z), UP), math.max(1, n(2 * ck)), code)   -- 12-07：原来 5 颗起
        -- 四周一圈也扬起来（用户 11-28 夜「要有尘云」）：贴着地往外几处各一团——榴弹、导弹离开 0.75～1.25 r；
        --   炸弹、r ≥ 25 的推得开：里圈 1.3～1.7 r、外圈 2.4～2.8 r（大炸弹的尘一直推到两三个半径外，整团照样是榴弹的好几倍）
        local big = c == "bomb" or rv >= 25
        local nr = (S >= 6) and 3 or 2   -- 12-07：原来 5 / 4 处
        for i = 1, nr do
          local a = (i / nr) * 2 * math.pi + xr(0, 0.6)
          local rr2 = big and (rv * ((i % 2 == 0) and xr(2.4, 2.8) or xr(1.3, 1.7))) or (rv * xr(0.75, 1.25))
          local qx, qz = p.X + math.cos(a) * rr2, p.Z + math.sin(a) * rr2
          local qy = math.max(MapM.height(qx, qz), 0)
          VL.emit("eCloud", S * (big and 0.8 or 0.6), upCF(V(qx, qy + 1.5 * S, qz), UP), math.max(1, n(1.5 * ck)), code)
        end
        clouds[#clouds + 1] = now + ((code == "n") and 11 or (P.snow and 10 or 9)) * math.clamp((S / 3.84) ^ 0.2, 1, 1.35)
      end
    end
    -- E9 弹坑焦痕（贴着地面，60 秒后 10 秒淡掉）：直径 1.1～1.45 r
    if not wreck and tl <= 2 and p.Y - surf < 4 then
      local D = rv * xr(1.1, 1.45) * ((heat and 0.7) or (mp and 0.85) or 1)
      VL.scorch(V(p.X, surf, p.Z), D, P.soot, P.scorch, groundNormal(p.X, p.Z))
    end
    -- 大的留一会儿余火和黑烟（弹坑、残骸在烧）
    if long and tl == 1 then VL.burn(p, R, (c == "bomb") and 7 or 5) end
    end   -- rest（第二拍）
    if lead > 0 then
      task.delay(lead, function()
        rest()
        bits()
      end)
    else
      rest()
      bits()
    end
  end
  G.boom = boom

  -- 弹在飞的时候先把它炸开要用的那几档建好（12-01：画的大小按爆炸半径以后，炸弹、导弹、火箭弹各是各的档——第一颗 2000 磅、第一发火箭弹
  --   落地要现建十几个发射器，那一下卡一下）：newShot 见到机载的炸弹、导弹、火箭弹，按型号的 splash 把落地爆炸那几层排进预建
  --   （VfxLib 一帧建 4 个，弹落地前早建好了）；同一档只排一次。heat：破甲战斗部的空地弹（杀伤半径 ≤ 10：地狱火、旋风……，Ents.lua rocketAm）；
  --   地面按这张图默认的（沙漠的沙、雪山的雪、别的土）
  do
    local warmedR = {}
    function G.boomWarm(r, c, heat)
      if type(r) ~= "number" or r <= 0 or not c then return end
      local rv = math.min(r * (BX.KR[c] or 1), BX.RMAX[c] or 80)
      local S = BX.snap(0.4 * rv)
      local code = codeOf(nil)
      local key = c .. "#" .. tostring((VL.tierOf(S))) .. code .. (heat and "H" or "")
      if warmedR[key] then return end
      warmedR[key] = true
      local long = c == "bomb" or c == "msl"
      local list = {}
      local function add(name, s, var, nn) list[#list + 1] = { name, s, var, nn } end
      add("eFlash", S, heat and "H" or nil)
      add("eCore", S)
      add("eFrag", S)
      add("eBurst", S * (heat and 0.75 or 1), nil, 3)
      add("eTongue", S)
      add("eCol", S, code .. (heat and "g" or ""))
      if heat then
        add("eGrey", S)
        add("eJet", S)
      else
        add("eSpray", S, code, 3)
        add("eSoot", S, long and "b" or nil)
      end
      local nb = math.clamp(math.floor(2 + rv / 14), 2, 4)   -- 12-07（「爆炸烟雾太大」）：原来 3～8 团   -- 烟团几团（同 boom）：大小两档交替，各建一半的处
      add("eBillow", S * 0.8, code .. (long and "b" or "-"), math.floor(nb / 2))
      add("eBillow", S * 1.05, code .. (long and "b" or "-"), nb - math.floor(nb / 2))
      add("eClod", S, code)
      add("eRing", S, code)
      add("eCloud", S, code)
      add("eCloud", S * ((c == "bomb" or rv >= 25) and 0.8 or 0.6), code, (S >= 6) and 5 or 4)
      if rv >= 7 then add("eShock", S) end
      if rv > 17 then   -- 四周的几团土、黑烟（同 boom）
        local Ss = math.min(S * 0.5, 6.5)
        local ns = math.clamp(math.floor((rv - 10) / 8), 1, 4)
        add("eCol", Ss, code, ns)
        add("eSoot", Ss, "b", ns)
      end
      VL.prewarmLater(list)
    end
  end

  ---------------------------------------------------------------- 穿甲弹（动能弹）打在地上
  -- 服务器 Ents.lua 的 gimp；用户 11-25「炮弹和导弹 子弹击中地面 不同角度不同材质不同弹种有不同效果」：不炸、没有火球——
  --   高速的弹芯把土石掀成一股窄而高的喷泉，顺着弹道往前溅；擦着地打（入射角大）犁出一道沟：顺着弹道一串土团，弹芯跳起来接着飞（一道曳光）；
  --   石头、水泥、玻璃上白热一闪、迸一大把火星；沙地黄沙大团、飘得久；雪地白色粉雪 + 冰晶（不迸火星）；冰面只有一点冰屑、容易跳弹（叮一声）；
  --   水面一柱细高的水。s 口径（坦克炮 2 上下、航炮 1）；一处最多 70 颗
  VL.def("kFount", function(s, v)
    local P = GPAL[v] or GPAL.d
    -- 11-28 晚（「炮弹击中地面的……效果没有还原战雷」）：大一圈、留久一点、起头更实（战雷里钢针扎进土里是一股又高又实的土）
    return { tex = TX.SMOKE, life = { 1.1 * P.life, 2.4 * P.life }, spd = { 16 * s, 34 * s }, spread = 14, drag = 1.5, acc = V(0, -36, 0), rot = 40,
      size = nseq(0, 1.0 * s, 0.35, 3.0 * s, 1, 5 * s), tr = nseq(0, 0.05, 0.55, 0.3, 1, 1), col = cseq(P.dust, P.dust2), prio = 2 }
  end)
  VL.def("kClod", function(s, v)
    local P = GPAL[v] or GPAL.d
    return { tex = TX.GLOW, life = { 0.8, 1.7 }, spd = { 14 * s, 30 * s }, spread = 26, drag = 0.4, acc = V(0, -32, 0),
      size = nseq(0, 0.3 + 0.18 * s, 1, 0.18 + 0.1 * s), tr = nseq(0, 0, 0.8, 0, 1, 1), col = cseq(P.clod), li = 1, vp = true, sq = nseq(0, 1.4, 1, 0.6), prio = 3 }
  end)
  VL.def("kRing", function(s, v)
    local P = GPAL[v] or GPAL.d
    return { tex = TX.SMOKE, life = { 1.2 * P.life, 2.6 * P.life }, spd = { 6 * s, 13 * s }, dir = NID.Front, spread = { 180, 6 }, drag = 2, acc = V(0, 1.2, 0),
      wind = true, rot = 20, size = nseq(0, 1.3 * s, 1, 5 * s), tr = nseq(0, 0.3, 1, 1), col = cseq(P.dust2), sq = nseq(0, -0.5, 1, -0.5), prio = 2 }
  end)
  VL.def("kHang", function(s, v)
    local P = GPAL[v] or GPAL.d
    return { tex = TX.SMOKE, life = { 6 * P.life, 10 * P.life }, spd = { 1, 3 }, spread = 60, drag = 1, wind = true, rot = 10,
      size = nseq(0, 2.5 * s, 1, 7.5 * s), tr = nseq(0, 0.45, 1, 1), col = cseq(P.dust2), prio = 2 }
  end)
  VL.def("kFurrow", function(s, v)
    local P = GPAL[v] or GPAL.d
    return { tex = TX.SMOKE, life = { 0.8 * P.life, 1.6 * P.life }, spd = { 7 * s, 16 * s }, spread = 18, drag = 1.6, acc = V(0, -40, 0), rot = 40,
      size = nseq(0, 0.7 * s, 0.4, 1.9 * s, 1, 3 * s), tr = nseq(0, 0.12, 0.6, 0.45, 1, 1), col = cseq(P.dust, P.dust2), prio = 2 }
  end)
  VL.def("kSpark", function()
    return { tex = TX.GLOW, life = { 0.2, 0.6 }, spd = { 40, 110 }, spread = 40, drag = 2.2, acc = V(0, -60, 0), size = nseq(0, 0.45, 1, 0.1),
      tr = nseq(0, 0, 1, 0.3), col = cseq(RGB(255, 246, 210), RGB(255, 150, 50)), le = 1, li = 0, bright = 4, vp = true, sq = nseq(0, 2.2, 1, 1), prio = 3 }
  end, true)
  VL.def("kFlash", function(s)
    return { tex = TX.GLOW, life = { 0.07, 0.12 }, spd = { 0, 0 }, size = nseq(0, 2.2 * s, 1, 4 * s), tr = nseq(0, 0, 1, 1),
      col = cseq(RGB(255, 255, 240), RGB(255, 205, 130)), le = 1, li = 0, bright = 5, z = 2, prio = 1 }
  end)
  VL.def("kIce", function()
    return { tex = TX.GLOW, life = { 1, 2 }, spd = { 6, 16 }, spread = 50, drag = 2, acc = V(0, -4, 0), size = nseq(0, 0.1, 1, 0.06),
      tr = nseq(0, 0, 0.7, 0.2, 1, 1), col = cseq(RGB(250, 252, 255)), li = 1, prio = 3 }
  end, true)
  VL.def("kWCol", function(s)
    return { tex = TX.SMOKE, life = { 0.9, 1.6 }, spd = { 22 * s, 40 * s }, spread = 6, drag = 0.8, acc = V(0, -90, 0), rot = 25,
      size = nseq(0, 0.6 * s, 0.4, 1.8 * s, 1, 3 * s), tr = nseq(0, 0.05, 0.6, 0.35, 1, 1), col = cseq(RGB(238, 244, 248), RGB(214, 226, 232)), prio = 2 }
  end)
  VL.def("kWRing", function(s)
    return { tex = TX.SMOKE, life = { 0.9, 1.6 }, spd = { 6 * s, 12 * s }, dir = NID.Front, spread = { 180, 10 }, drag = 1.6, wind = true,
      size = nseq(0, 0.8 * s, 1, 3.2 * s), tr = nseq(0, 0.3, 1, 1), col = cseq(RGB(238, 244, 248)), prio = 2 }
  end)
  -- 穿甲弹、钢针扎进地里的声音（用户 11-28 晚「炮弹击中地面的声音和效果没有还原战雷」）：一下脆的「砰」+ 掀起来的土噼里啪啦落下
  --   （真录音 dirtHit，口径大的沉一点；雪地闷一点），五十多米内再落一阵碎土（debrisRain）；石头上一声跳弹、冰面叮一声；
  --   一公里内都听得见，远的按声速晚到、吃掉高音——原来只是 Roblox 自带的爆炸声截一小段拉快（又薄又尖），250 米外就没声了。
  --   跟画面分开：远处画面只剩一小团土（LOD），声音照样放
  local function kinSound(p, d, s, code, P)
    if d > 2800 then return end
    local L
    local a = realCut("dirtHit", 1.12 - 0.06 * s, 0.55 + 0.2 * s)
    if a then
      a.hc = P.snow and -5 or 0
      L = { a }
      if d < 160 then
        local b = realCut("debrisRain", 1, 0.25 + 0.1 * s)
        if b then
          b.delay = 0.25 + math.random() * 0.15
          L[2] = b
        end
      end
    else
      L = { { id = EXP, vol = 0.5, s = { 1.45, 1.7 }, reg = { 0.03, 0.5 } } }
    end
    G.sfx(L, p, { rmin = 25 + 8 * s, rmax = 3000, delay = d / 960, hiCut = -math.min(22, d / 80) })
    if P.spark and d < 300 then G.sfx("shellRic", p, { vol = 0.8, rmax = 500 })
    elseif P.ice and d < 300 then G.sfx("ping", p, { vol = 0.7, rmax = 400 }) end
  end
  local function kineticHit(p, nrm, dv, hs, s)
    if typeof(p) ~= "Vector3" then return end
    s = math.clamp(tonumber(s) or 2, 1, 3)
    local tl, d, de = VL.lod(p)
    local t = os.clock()
    if t - RT.kinT > 0.25 then RT.kinT, RT.kinN = t, 0 end
    RT.kinN += 1
    if RT.kinN > 10 then return end   -- 一齐打过来的太多：后面的不画
    nrm = (typeof(nrm) == "Vector3" and nrm.Magnitude > 0.5) and nrm.Unit or UP
    local du = (typeof(dv) == "Vector3" and dv.Magnitude > 0.5) and dv.Unit or -nrm
    local code = (hs == "w") and "w" or codeOf(hs)
    if code ~= "w" then kinSound(p, d, s, code, GPAL[code] or GPAL.d) end
    if de > 3500 then return end
    if tl >= 3 then   -- 远：一小团土（开镜看得见打在哪）
      if tl == 3 then
        if code == "w" then VL.emit("kWCol", s, upCF(p, UP), 2) else VL.emit("kFount", s, upCF(p + nrm * 0.2, nrm), 2, code) end
      end
      return
    end
    local K = VL.perfK() * ((RT.kinN > 4) and 0.5 or 1) * ((tl == 2) and 0.5 or 1)
    if code == "w" then   -- 水面：一柱又细又高的水 + 一圈水雾
      VL.emit("kWCol", s, upCF(p, UP), (8 + 4 * s) * K)
      VL.emit("kWRing", s, lookCF(p + V(0, 0.5, 0), V(1, 0, 0)), (6 + 2 * s) * K)
      if d < 700 then G.sfx({ { id = WATER, vol = 0.8, s = { 0.85, 1.05 } } }, p, { rmin = 15, rmax = 700, delay = d / 960 }) end
      return
    end
    local P = GPAL[code]
    local hard = P.spark == true   -- 硬地（冰不算：不迸火星）
    local cosI = math.clamp(-du:Dot(nrm), 0, 1)       -- 1 垂直打下去，0 擦着地
    local refl = du - 2 * du:Dot(nrm) * nrm            -- 反弹方向
    local along = du - du:Dot(nrm) * nrm               -- 贴着地面往前
    if along.Magnitude > 1e-3 then along = along.Unit else along = nil end
    local up = nrm * (0.45 + cosI) + refl * (1 - cosI) * 1.1
    up = (up.Magnitude > 1e-3) and up.Unit or nrm
    local furrow = along ~= nil and cosI < 0.5
    -- 一处最多 70 颗：先算这一下要喷多少，多了按比例少喷
    local nF = (9 + 5 * s) * (P.ice and 0.4 or 1)
    local nC = (hard and 14 or 10) * s
    local plan = nF + ((tl == 1) and nC or 0) + (7 + 3 * s) + (2 + s) + (furrow and (4 + 2 * s) * (3 + s) * 0.8 or 0) + ((P.snow and tl == 1) and 8 or 0) + (hard and 14 * s or 0)
    local bk = math.min(1, 70 / plan)
    local function n(x) return x * K * bk end
    -- ① 喷泉：窄、高，往上冲（越斜越往前倒）
    VL.emitK("kFount", s, upCF(p + nrm * 0.2, up), n(nF), code, nil, 8 + 12 * cosI)
    if s <= 1.5 then G.groundDust(p, nrm, up, code, "3", tl == 2) end   -- 机关炮的穿甲弹打在地上：也窜一柱浓尘（用户 11-29）
    -- ② 土块、碎石（木头是木屑、雪地是雪块、冰面是冰屑）
    if tl == 1 then VL.emit("kClod", s, upCF(p + nrm * 0.2, up), n(nC), code) end
    if P.snow and tl == 1 then VL.emit("kIce", 1, upCF(p + nrm * 0.2, up), n(8)) end
    if P.snow then   -- 雪底下的冻土（11-28 晚）：一股深色的土跟着白雪一起掀起来、几块冻土块
      VL.emitK("kFount", s, upCF(p + nrm * 0.2, up), n(nF * 0.45), "d", nil, 8 + 12 * cosI)
      if tl == 1 then VL.emit("kClod", s, upCF(p + nrm * 0.2, up), n(nC * 0.5), "d") end
    end
    -- ③ 贴地一圈扬尘（往四周推开、慢慢散）、一团留着随风飘的灰
    VL.emit("kRing", s, lookCF(p + nrm * 0.8, V(1, 0, 0)), n(7 + 3 * s), code)
    VL.emit("kHang", s, upCF(p + nrm * 0.8, nrm), n(2 + s), code)
    -- ④ 擦着地打：犁出一道沟——顺着弹道往前一串土团，一团比一团小
    if furrow then
      local L = (6 + 5 * s) * (1 - cosI)
      local k = math.floor(3 + s)
      local fw = (along * 0.6 + nrm * 0.8).Unit
      for i = 1, k do
        local f = i / k
        VL.emit("kFurrow", s, upCF(p + along * (L * f) + nrm * 0.3, fw), n((4 + 2 * s) * (1.1 - f * 0.6)), code)
      end
    end
    -- ⑤ 硬地（石头、水泥、玻璃）：白热一闪，一大把火星往反弹方向溅
    if hard then
      local sd = nrm + refl
      sd = (sd.Magnitude > 1e-3) and sd.Unit or nrm
      VL.emit("kSpark", 1, upCF(p + nrm * 0.2, sd), n(14 * s))
      VL.emit("kFlash", s, CFrame.new(p + nrm * 0.3), 1)
      if d < 500 then flash(p + nrm, RGB(255, 222, 165), 10 * s, 3, 0.08) end
    end
    -- 弹芯跳起来接着飞（擦着地打的多；硬地、冰面更多）
    local ricP = ((hard and 0.75) or (P.ice and 0.6) or 0.35) * (1 - cosI)
    if d < 900 and math.random() < ricP then ricochet(p + nrm * 0.3, refl, s * 1.3, d) end
    -- ⑥ 一个小弹坑（翻出来的土；雪地是底下的冻土，冰面上只是一小块）：同榴弹的焦痕，60 秒后淡掉（声音在上面 kinSound）
    if tl <= 2 then
      VL.scorch(p + nrm * 0.02, (2.4 + 0.8 * s) * (P.ice and 0.6 or 1), P.soot, math.min(0.8, P.scorch + 0.12), nrm)
    end
    -- 离得近震一下
    if d < 45 then G.shake(0.12 * (1 - d / 45)) end
  end
  G.kineticHit = kineticHit

  -- 弹掉进海里：一小柱水
  local function splash(p)
    VL.emit("splash", 1, upCF(V(p.X, 0.5, p.Z), UP), 5)
    G.playSound("splash", p)
  end

  ---------------------------------------------------------------- 飞行中的弹（照服务器给的初速本地算，收到结束就删）

  local GRAV = V(0, -workspace.Gravity * 0.55, 0)
  local flying = {}
  -- 导弹的发动机声挂在弹上跟着飞走（同时最多 4 枚，离镜头远的不挂）
  local roars = 0
  local function addRoar(s, holder, p, k)
    if roars >= 4 or (p - cam.CFrame.Position).Magnitude > 2500 then return end
    roars += 1
    local ML = G.motorLayer and G.motorLayer(s)   -- 真的火箭发动机录音（SfxMix.lua）；没载上照旧是风声加失真
    s.roar = makeSound(ML or ROAR, holder, { vol = k or 1, rmin = ML and 60 or 50, rmax = ML and 3200 or 2600 })
  end
  local function stopRoar(s)
    if not s.roar then return end
    local snd = s.roar
    s.roar = nil
    roars -= 1
    tween(snd, 0.4, { Volume = 0 })
    Debris:AddItem(snd, 0.45)
  end
  -- 自己开的飞机打出去的：开火那一下 Fly.lua 已经在耳边放过了，这里不再放一遍
  local function mine(e) return G.fly ~= nil and e.by ~= nil and G.fly.id == e.by end
  -- 自己开的车打出去的（12-11 第七十八包：开车打的地狱火、陶式、毒刺、M270 的火箭弹也能按 L 跟着看）——只给导弹视角用：
  --   发射声、航炮循环声、炸弹落点这些照旧按 mine（自己的飞机那边自己放，车这边照常由这里放）
  local function mineVeh(e) return G.drive ~= nil and e.by ~= nil and G.drive.id == e.by end

  -- 导弹尾烟三档（AirDefs.smokeOf）：gap 多久一团、s0 / s1 起始 / 最后的大小、tr 起始透明度、life 留多久
  local MSL_SMOKE = {
    none = { gap = 1e9, s0 = 0, s1 = 0, tr = 1, life = 0.1, col = RGB(226, 226, 222) },   -- 无烟发动机：不冒烟
    low = { gap = 0.07, s0 = 0.9, s1 = 3.2, tr = 0.55, life = 1.3, col = RGB(226, 226, 222) },
    med = { gap = 0.04, s0 = 1.3, s1 = 5.5, tr = 0.32, life = 2.4, col = RGB(222, 222, 218) },
    heavy = { gap = 0.022, s0 = 2.0, s1 = 9.0, tr = 0.12, life = 4.5, col = RGB(214, 212, 206) },
  }
  -- 脱壳（钢针 / 脱壳穿甲弹打出去那一下）：弹托几瓣（钢针三瓣、旋转稳定的两瓣）出了炮口往外张开、翻着跟头飞开，
  --   阻力大，二三十米就慢下来往下掉，一秒多淡掉；同时最多 36 瓣在飞
  local petals = {}
  local function sabot(p, v, sb)
    if #petals > 36 then return end
    local dir = v.Unit
    local r1 = dir:Cross((math.abs(dir.Y) < 0.9) and V(0, 1, 0) or V(1, 0, 0)).Unit
    local r2 = dir:Cross(r1).Unit
    local n = (sb == "ds") and 2 or 3
    G.fxSabotSeen = (G.fxSabotSeen or 0) + n   -- 测试用：一共飞出去过几瓣
    local a0 = math.random() * math.pi * 2
    local fwd = math.min(v.Magnitude * 0.05, 260)
    for i = 1, n do
      local a = a0 + (i - 1) * (2 * math.pi / n)
      local rad = r1 * math.cos(a) + r2 * math.sin(a)
      local p0 = p + dir * 2.2 + rad * 0.2
      local q = part(nil, V(0.3, 0.16, 0.8), CFrame.lookAt(p0, p0 + dir), RGB(112, 116, 112), Enum.Material.Metal, 0)
      q.Name = "Sabot"
      table.insert(petals, { p = q, pos = p0, v = dir * fwd + rad * (60 + math.random() * 50), rot = CFrame.lookAt(V(), dir) * CFrame.Angles(0, 0, a),
        spin = V(8 + math.random() * 14, (math.random() - 0.5) * 6, (math.random() - 0.5) * 6), t = 0, life = 1.2 + math.random() * 0.4 })
    end
  end
  G.fxSabots = petals   -- 测试用
  local function stepPetals(dt)
    for i = #petals, 1, -1 do
      local P = petals[i]
      P.t += dt
      P.v = P.v * math.exp(-3.5 * dt) + V(0, -27.5 * 2.2, 0) * dt
      P.pos += P.v * dt
      P.rot = P.rot * CFrame.Angles(P.spin.X * dt, P.spin.Y * dt, P.spin.Z * dt)
      P.p.CFrame = CFrame.new(P.pos) * P.rot
      if P.t > P.life - 0.3 then P.p.Transparency = math.clamp((P.t - (P.life - 0.3)) / 0.3, 0, 1) end
      if P.t > P.life then
        P.p:Destroy()
        table.remove(petals, i)
      end
    end
  end
  -- 抛射的弹点火（服务器 shotIgn，或者时候到了还没收到）：发动机声、尾焰从这里开始，发动机的时间（双脉冲、助推段）从这里算
  -- 导弹尾焰（用户 12-01 晚「发射导弹……主要在视觉效果上」跟战雷区别很大；11-28 尾焰说过「发光的实心球太卡通」）：
  --   原来喷口是一颗实心的发光球。现在照战雷：喷口一个很亮的白芯（柔边光点，GLOW 贴图的粒子锁在喷口，一直对着镜头）+ 外面一圈暖色光晕，
  --   火舌照旧是 MslSmoke 的那截（白黄 → 橙）；那颗球只当挂灯光、声音、粒子的架子（不画）。
  --   点火那一下（导轨上发射：一出来；抛射的：掉一下以后）：一闪——大一圈的白光一瞬间收回去、灯光猛一亮，喷口往后喷一团烟（挂架、机翼底下罩一下）
  local FL = {}   -- 导弹尾焰（柔边光点 + 点火一闪）：收成一张表，Fx.init 的局部变量快 200 个了
  -- 12-06（用户「导弹火光不够还原」）：对着战雷官方演示视频（La Royale 更新「导弹飞行特效全部重做」那段 4K）量的：喷口是一个很亮的
  --   白黄色长圆亮芯（约 2 个弹径粗、4～5 个弹径长，不是一颗圆球），后面拖一长截被火光照成橙粉色的烟（约 3 个弹径粗、十几个弹径长），
  --   再慢慢过渡成灰白的烟；无烟发动机（AIM-9M、AIM-9X、ADATS……）没有那截烟，只剩短一点、淡一点的热燃气。
  --   亮芯、橙色那一截都是 Beam（两端固定在喷口后面，长度不随速度变；多远都画）；马赫环只给超音速的弹（战雷同样只给超音速导弹加）
  function FL.fx(holder, d, aw)
    d = math.max(0.35, d or 0.6)
    local smokeless = aw ~= nil and AD.smokeOf and AD.smokeOf(aw, 99) == "none"
    local function beam(name, z0, z1, w0, w1, tex, c0, c1, t0, t1, le)
      local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
      a0.Name, a1.Name = name .. "0", name .. "1"
      a0.Position, a1.Position = Vector3.new(0, 0, z0), Vector3.new(0, 0, z1)
      a0.Parent, a1.Parent = holder, holder
      local b = Instance.new("Beam")
      b.Name = name
      b.Attachment0, b.Attachment1 = a0, a1
      b.FaceCamera = true
      b.Segments = 1
      b.Width0, b.Width1 = w0, w1
      b.Texture = tex
      b.TextureMode = Enum.TextureMode.Stretch
      b.TextureLength = 1
      b.Color = ColorSequence.new(c0, c1)
      b.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, t0), NumberSequenceKeypoint.new(1, t1) })
      b.LightEmission, b.LightInfluence = le, 0
      b.Enabled = false
      b.Parent = holder
      return b
    end
    -- 亮芯：白黄的长圆（柔边圆点贴图拉长），喷口往后 4.5 个弹径
    local coreB = beam("FlameCore", -0.2 * d, 4.6 * d, 2.1 * d, 1.5 * d, VL.TX.GLOW, RGB(255, 252, 236), RGB(255, 222, 160), 0, 0.15, 1)
    -- 橙粉的那一截：有烟的十六个弹径（被火光照亮的烟），无烟的七个弹径、淡一半（只是热燃气）
    local plL = smokeless and 7 or 16
    local plumeB = beam("FlamePlume", 1.2 * d, plL * d, 2.4 * d, smokeless and 2.4 * d or 3.8 * d, VL.TX.GLOW,
      RGB(255, 196, 140), RGB(232, 140, 118), smokeless and 0.55 or 0.22, 1, smokeless and 0.75 or 0.5)
    local function em(size, col, tr, rate, life, le)
      local pe = Instance.new("ParticleEmitter")
      pe.Texture = VL.TX.GLOW
      pe.LockedToPart = true
      pe.Speed = NumberRange.new(0)
      pe.Lifetime = NumberRange.new(life, life * 1.3)
      pe.Rate = rate
      pe.Size = NumberSequence.new(size)
      pe.Color = ColorSequence.new(col)
      pe.Transparency = NumberSequence.new(tr)
      pe.LightEmission, pe.LightInfluence = le, 0
      pe.ZOffset = 0.5
      pe.Enabled = false
      pe.Parent = holder
      return pe
    end
    -- 马赫环（12-02 用户「导弹要有马赫环」）：喷口后面顺着尾焰一串四颗菱形亮斑，一颗比一颗小、淡（锁在喷口零件上，
    --   跟着弹走、不拖尾）；发动机关了一起灭
    local dia = {}
    local superK = (aw == nil) or ((aw.speed or 0) >= 600)   -- 反坦克导弹、亚音速的（陶式、霍特、红箭-8……）没有马赫环
    for i = 1, superK and 4 or 0 do
      local at = Instance.new("Attachment")
      at.Position = Vector3.new(0, 0, d * (0.9 + 1.25 * i))   -- 喷口零件的 +Z 朝后（顺着尾焰）
      at.Parent = holder
      local pe = Instance.new("ParticleEmitter")
      pe.Texture = VL.TX.GLOW
      pe.LockedToPart = true
      pe.Speed = NumberRange.new(0)
      pe.Lifetime = NumberRange.new(0.04, 0.06)
      pe.Rate = 45
      local sz = d * (1.5 - 0.22 * i)
      pe.Size = NumberSequence.new(sz)
      pe.Squash = NumberSequence.new(0.35)   -- 扁一点：顺着尾焰方向的菱形
      pe.Color = ColorSequence.new(RGB(255, 236, 214))
      pe.Transparency = NumberSequence.new(0.15 + 0.14 * i)
      pe.LightEmission, pe.LightInfluence = 1, 0
      pe.ZOffset = 0.6
      pe.Enabled = false
      pe.Parent = at
      dia[i] = pe
    end
    return {
      core = em(d * 2.4, RGB(255, 246, 226), 0.05, 50, 0.06, 1),     -- 白芯（亮芯 Beam 的头上再亮一点）
      halo = em(d * 5, RGB(255, 172, 92), 0.7, 30, 0.08, 0.9),       -- 暖色光晕（淡一点：长条的亮芯、橙色那一截是主体）
      coreB = coreB, plumeB = plumeB,
      flash = em(d * 16, RGB(255, 232, 200), 0.15, 0, 0.16, 1),       -- 点火那一闪（只 Emit 一下）
      fsz = d * 16,
      dia = dia,
    }
  end
  function FL.on(s, on)
    local f = s.flame
    if not f or s.flameShown == on then return end
    s.flameShown = on
    f.core.Enabled, f.halo.Enabled = on, on
    if f.coreB then f.coreB.Enabled, f.plumeB.Enabled = on, on end
    for _, pe in ipairs(f.dia or {}) do pe.Enabled = on end
  end
  function FL.ignite(s)
    local f = s.flame
    if not f then return end
    f.flash.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, f.fsz), NumberSequenceKeypoint.new(1, f.fsz * 0.35) })   -- 一闪：大一圈、一瞬间收回去
    f.flash:Emit(1)
    local pl = s.glow and s.glow:FindFirstChildOfClass("PointLight")
    if pl then
      pl.Brightness = 12
      tween(pl, 0.35, { Brightness = 4 })
    end
    -- 喷口往后一团烟（发射的那一下挂架、机翼底下罩一下：战雷里导轨上一出来就是一团白烟）；无烟发动机（12-06）不喷
    if s.glow and s.v.Magnitude > 1 and not (s.aw and AD.smokeOf and AD.smokeOf(s.aw, 0) == "none") then
      local pe = Instance.new("ParticleEmitter")
      pe.Texture = VL.TX.SMOKE
      pe.Lifetime = NumberRange.new(1.2, 2.4)
      pe.Speed = NumberRange.new(6, 14)
      pe.SpreadAngle = Vector2.new(35, 35)
      pe.Drag = 3
      pe.EmissionDirection = Enum.NormalId.Back
      pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, (s.d or 0.6) * 3), NumberSequenceKeypoint.new(1, (s.d or 0.6) * 9) })
      pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1) })
      pe.Color = ColorSequence.new(RGB(232, 230, 226))
      pe.LightInfluence = 1
      pe.Rate = 0
      pe.Parent = s.glow
      pe:Emit(7)
      task.delay(2.6, function() pe:Destroy() end)
    end
  end
  local function ejIgnite(s)
    if not s.ejUntil then return end
    s.ejDur, s.ejUntil, s.ejg = s.t, nil, nil
    if s.glow and not s.roar then addRoar(s, s.glow, s.p) end
    if not s.my then G.sfx("mslDrop", s.p) end   -- 自己打的：开火那一下 Fly.lua 已经放过；抛出去才点火的：没有挂架那一声
    FL.ignite(s)
  end
  -- 远处也看得见的导弹（12-03 用户「吊舱视角要能清晰看到导弹 尾焰 轨迹 自转等」）：尾焰、尾烟都是粒子，离镜头一千格上下引擎就不画了
  --   （见 VfxLib 开头的说明）——吊舱里看几公里外的导弹只剩一个不到几个像素的弹体。这里给每枚导弹加三样不靠粒子的东西：
  --   · 喷口亮点：一个一直朝着镜头的小圆点（BillboardGui，同坦克炮弹的曳光管），发动机烧着才亮；大小按尾焰在屏幕上该有多大算
  --     （吊舱放大了跟着变大），最小 4 个像素、最大 26；离镜头 500 格以内不画（近处有粒子的尾焰）
  --   · 烟绳（12-05 起，MslSmoke.rope：照战雷官方演示视频——又白又实的一条，越老越宽，挂十几二十秒，几公里外看得清）：
  --     原来这里是一条 0.4～0.8 米宽、两三成不透明的细线（而且「越往后越宽」的倍数大于 1，被引擎截掉了），远处等于看不见。
  --     发动机关了不再拖，已经拖出去的自己淡完；换了档（巡航弹助推完、助推 → 续航）另起一条；导弹视角跟着这一枚时不拖（镜头就在烟里）
  --   · 弹尾信标（陶式的氙灯、苏式 / 欧式指令弹的曳光管）：从后面 60° 以内看得见的一个小亮点，发动机烧完了照样亮到弹没了为止
  local FARM = {}
  local FAR_TRAIL = { none = { 0.2, 0.1, 1 }, low = { 1.0, 3, 0.80 }, med = { 1.6, 8, 0.70 }, heavy = { 2.2, 12, 0.62 } }   -- 宽（格）、留几秒、起始透明度
  local function farDot(parent, col, core)
    local bb = Instance.new("BillboardGui")
    bb.Name = "FarDot"
    bb.Size = UDim2.fromOffset(6, 6)
    bb.LightInfluence = 0
    bb.AlwaysOnTop = false
    bb.MaxDistance = 40000
    pcall(function() bb.Brightness = 3 end)
    bb.Adornee = parent
    bb.Enabled = false
    local f = Instance.new("Frame")
    f.AnchorPoint = Vector2.new(0.5, 0.5)
    f.Position = UDim2.fromScale(0.5, 0.5)
    f.Size = UDim2.fromScale(1, 1)
    f.BackgroundColor3 = col
    f.BackgroundTransparency = 0.25
    f.BorderSizePixel = 0
    local cr = Instance.new("UICorner")
    cr.CornerRadius = UDim.new(0.5, 0)
    cr.Parent = f
    local c2 = f:Clone()
    c2.Size = UDim2.fromScale(0.5, 0.5)
    c2.BackgroundColor3 = core
    c2.BackgroundTransparency = 0
    c2.Parent = f
    f.Parent = bb
    bb.Parent = parent
    return bb
  end
  function FARM.attach(s, glow, aw, fp)
    local F = { d = math.max(0.35, (aw and aw.shape and aw.shape.d) or 0.6) }
    F.flame = farDot(glow, RGB(255, 176, 96), RGB(255, 244, 224))
    if fp and fp.beacon then
      F.beacon = farDot(glow, (fp.beacon == "xenon") and RGB(210, 226, 255) or RGB(255, 96, 60), RGB(255, 244, 232))
      F.beacon.Name = "Beacon"
      F.beaconKind = fp.beacon
    end
    -- 烟绳（MslSmoke.rope）：FARM.step 里按这一刻的档建 / 换；没有 MslSmoke 模块时退回原来那条细线
    F.aw = aw
    F.lifeK = math.clamp(((aw and aw.burn) or 4) / 4, 0.45, 1)   -- 发动机烧得短的（反坦克导弹、两级弹的助推器）烟散得快
    if MS and MS.rope then
      s.far = F
      return
    end
    local cls = FAR_TRAIL[AD.smokeOf and AD.smokeOf(aw, 0) or "med"] or FAR_TRAIL.med
    local tp = part(BALL, V(0.2, 0.2, 0.2), glow.CFrame, RGB(0, 0, 0), Enum.Material.SmoothPlastic, 1)
    tp.Name = "MslFarTrail"
    local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
    a0.Position, a1.Position = V(0, cls[1] / 2, 0), V(0, -cls[1] / 2, 0)
    a0.Parent, a1.Parent = tp, tp
    local tr = Instance.new("Trail")
    tr.Attachment0, tr.Attachment1 = a0, a1
    tr.Lifetime = cls[2]
    tr.MinLength = 2
    tr.FaceCamera = true
    tr.LightEmission, tr.LightInfluence = 0, 1
    tr.Color = ColorSequence.new(RGB(226, 226, 222))
    tr.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, cls[3]), NumberSequenceKeypoint.new(0.6, cls[3] + (1 - cls[3]) * 0.5), NumberSequenceKeypoint.new(1, 1) })
    tr.WidthScale = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 2.4) })
    tr.Enabled = false
    tr.Parent = tp
    F.trailP, F.trail = tp, tr
    s.far = F
  end
  function FARM.step(s, burning, camP, pxA)
    local F = s.far
    local gp = s.glow and s.glow.Position or s.p
    local to = gp - camP
    local dist = to.Magnitude
    -- 喷口亮点
    local on = burning and dist > 500
    if F.flameOn ~= on then
      F.flameOn = on
      F.flame.Enabled = on
    end
    if on then
      local px = math.clamp(math.floor(F.d * 5 / math.max(dist * pxA, 1e-6) + 0.5), 4, 26)
      if px ~= F.flamePx then
        F.flamePx = px
        F.flame.Size = UDim2.fromOffset(px, px)
      end
    end
    -- 弹尾信标：从弹的后半球（60° 以内）才看得见
    if F.beacon then
      local vis = dist > 60 and s.v.Magnitude > 1 and (-to.Unit):Dot(-s.v.Unit) > 0.5
      if F.beaconKind == "xenon" then vis = vis and (os.clock() * 12) % 1 < 0.6 end   -- 氙灯：一闪一闪
      if F.beaconOn ~= vis then
        F.beaconOn = vis
        F.beacon.Enabled = vis
      end
      if vis then
        local px = math.clamp(math.floor(F.d * 2.2 / math.max(dist * pxA, 1e-6) + 0.5), 3, 12)
        if px ~= F.beaconPx then
          F.beaconPx = px
          F.beacon.Size = UDim2.fromOffset(px, px)
        end
      end
    end
    -- 烟绳：按这一刻的档（巡航弹助推完变低烟；有两段推力的过了第一段是续航：细一点）
    if MS and MS.rope then
      local aw = F.aw
      local tm = s.t - (s.ejDur or 0)
      local cls = AD.smokeOf(aw, tm)
      local thin = aw ~= nil and aw.thr ~= nil and #aw.thr >= 2 and tm > aw.thr[1][1]
      local R = F.rope
      -- 12-11 B 第七十八包（尾烟，用户 12-06「目前所有尾烟都有bug」）：
      --   · 换档（助推 → 续航、巡航弹助推完）原来是旧的一关、新的从这一帧起——中间空一帧飞过的那一截（一秒两千格的弹空三四十格）：
      --     现在旧的再画一帧接到换档的这一点才关（F.ropeOld），新的从这一点起，烟连着
      --   · 服务器校正差太远、一下跳过去（fixShot 的 s.snapN）：旧的停在原地关掉，新的从跳到的地方起——原来烟绳跟着跳，从旧位置拉一条笔直的烟过来
      --   · 导弹视角跟着这一枚（s.camFollow）：原来整条烟绳关掉——跟完以后天上那条烟缺一大截；现在照常画，只把离弹最近的一小截（0.35 秒）
      --     藏起来（镜头在弹后面贴着，那一截就是镜头前面的白条），不跟了恢复原样（整条按年龄画，跟的时候画出去的那段也回来）
      if F.ropeOld then MS.ropeEnd(F.ropeOld) F.ropeOld = nil end
      if F.snapN ~= s.snapN then
        F.snapN = s.snapN
        if R then MS.ropeEnd(R) end
        R = nil
        F.rope = nil
      end
      if burning and (not R or R.cls ~= cls or R.thin ~= thin) then
        if R and R.on then   -- 旧的这一帧再接到这一点，下一帧关
          R.h.CFrame = CFrame.new(gp)
          F.ropeOld = R
        else
          MS.ropeEnd(R)
        end
        R = (cls ~= "none") and MS.rope(cls, F.d, F.lifeK, thin) or nil   -- 无烟发动机（12-06）：不拖烟
        F.rope = R
      end
      if R then
        R.h.CFrame = CFrame.new(gp)
        MS.ropeOn(R, burning)
        if MS.ropeFollow then MS.ropeFollow(R, s.camFollow == true) end
      end
    elseif F.trailP then
      F.trailP.CFrame = s.glow and s.glow.CFrame or CFrame.new(s.p)
      if F.trailOn ~= burning then
        F.trailOn = burning
        F.trail.Enabled = burning
      end
    end
  end
  function FARM.stop(s)
    local F = s.far
    if F and F.rope and MS then
      if MS.ropeFollow then MS.ropeFollow(F.rope, false) end   -- 跟着看的那一枚打中了：藏起来的那一截露回来
      MS.ropeEnd(F.rope)
      F.rope = nil
    end
    if F and F.ropeOld and MS then
      MS.ropeEnd(F.ropeOld)
      F.ropeOld = nil
    end
    if F and F.trailP then
      F.trail.Enabled = false
      Debris:AddItem(F.trailP, F.trail.Lifetime + 0.3)
    end
    s.far = nil
  end
  G.fxFarMsl = FARM   -- 测试用
  G.fxMslFL = FL      -- 测试用（发射那一下按多大画：FL.samK）
  -- 车载反坦克导弹（VehDefs 的 kornet、konkurs、tow1……，机载武器表里没有）：借外形最像的机载型号画（XrRound.ATGM_LIKE，同 X 光回放）
  local XRm = nil
  do
    local ms = script.Parent and script.Parent:FindFirstChild("XrRound")
    if ms then
      local ok, r = pcall(require, ms)
      if ok and type(r) == "table" then XRm = r end
    end
  end
  local function newShot(e)
    local kind = e.kind
    local aw = e.w and AD.W[e.w]
    if not aw and kind == "missile" and e.w and XRm and XRm.ATGM_LIKE[e.w] then aw = AD.W[XRm.ATGM_LIKE[e.w]] end
    if aw and aw.splash and not aw.nuke then   -- 12-01：落地爆炸要用的那几档趁弹在飞先建好（上面 G.boomWarm；航炮弹不走这一套）
      local wk = aw.kind
      G.boomWarm(aw.splash, (wk == "bomb" and "bomb") or (wk == "rkt" and "rkt") or ((wk == "agm") and "msl") or nil,   -- 空空、地空弹多半在半空炸：不建落地那套
        wk == "agm" and aw.splash <= 10)
    end
    if kind == "shell" and e.f == "agun" and e.by and not mine(e) then G.gunLoop(e.by, e.w, e.p, true) end   -- 别人的航炮：炮口那里一个循环声
    if kind == "shell" and e.f == "agun" and G.airMuzzle then G.airMuzzle(e) end   -- 航炮的炮口焰、硝烟（12-19，自己的、别人的都画）
    if aw and (kind == "missile" or kind == "bomb") and typeof(e.v) == "Vector3" and e.v.Magnitude > 0.1 then   -- 机载导弹、炸弹：按型号的外形（折叠翼展开）
      local cf = CFrame.lookAt(e.p, e.p + e.v)
      local mdl = WM.make(FXF, aw, cf, true)
      local glow, flame = nil, nil
      if kind == "missile" then
        glow = part(BALL, V(1.1, 1.1, 1.1) * math.max(1, aw.shape and aw.shape.d * 1.6 or 1), CFrame.new(e.p), RGB(255, 200, 120), Enum.Material.Neon, 0)
        glowOn(glow, RGB(255, 180, 100), 22, 4)   -- 尾焰照亮弹体和周围
        if not aw.hyper then   -- 喷口的亮光：柔边光点（见 FL.fx），球本身不画
          glow.Transparency = 1
          flame = FL.fx(glow, aw.shape and aw.shape.d, aw)
        end
      end
      -- 大弹（爱国者 GEM-T，900 公斤）：发射那一声放慢、放响——更沉的轰鸣（12-09 第七十四包）
      local heavySnd = kind == "missile" and aw.wt and (aw.wt.kg or 0) >= 400
      if not mine(e) and not aw.hyper then G.sfx((kind == "missile" and not e.ej) and ((G.launchKind and G.launchKind(aw, heavySnd)) or "msl") or "bombRel", e.p, heavySnd and { speed = 0.72, vol = 1.6, must = true } or aw.snd) end   -- aw.snd：按型号的发射声（GMLRS 放慢放响）   -- 抛射的：先是挂架弹开的一声
      flying[e.id] = { wm = mdl, glow = glow, flame = flame, d = aw.shape and aw.shape.d, half = (aw.shape and aw.shape.L or 5) / 2, p = e.p, v = e.v, gb = kind == "bomb", t = 0, kind = kind, trailT = 0,
        burn = aw.burn or 4, aw = aw, cfs = table.create(#mdl.parts), tg = e.tg, w = e.w, my = mine(e), tm = e.tm,   -- my：自己打出去的（Marks.lua 给自己的炸弹标落点）；tm：哪一队的（12-02）
        -- 自转按真弹（AirDefs.FLIGHT，12-03 用户「我需要完美还原」；原来所有导弹一律转）：滚转弹体的（突击、攻击、旋风、短号、竞技、婴儿、
        --   红箭-8 / 73、米兰、HOT、毒刺、针）照各自的转速转（从后面看顺时针）；滚转稳定的（响尾蛇、雷达弹、地狱火、陶式……）不转；炸弹不转
        spin = nil, roll = 0 }
      do
        local fs = flying[e.id]
        local fp = AD.flightOf(e.w, aw)
        fs.fp = fp
        local lw = RT.lsrWait and RT.lsrWait[e.id]   -- 激光弹的状态比弹先到的（"shotLsr"）
        if lw then
          fs.lsr, fs.lsrP = lw.m, (typeof(lw.p) == "Vector3") and lw.p or nil
          RT.lsrWait[e.id] = nil
        end
        if kind == "missile" and (fp.roll or 0) > 0 then fs.spin = fp.roll * 2 * math.pi end
        if kind == "missile" and fp.helix then fs.helix, fs.helixPh = fp.helix, math.random() * 2 * math.pi end
        if kind == "missile" and glow then FARM.attach(fs, glow, aw, fp) end
      end
      if aw.hyper and glow then   -- 高超音速（惊雷-1）：先掉一下不点火；点火后一大团白热尾焰 + 一条很长的尾迹（速度太快，一颗颗烟球连不起来）
        local fs = flying[e.id]
        fs.hyper, fs.lit = true, false
        glow.Size = V(5, 5, 5)
        local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
        a0.Position, a1.Position = V(0, 1.6, 0), V(0, -1.6, 0)
        a0.Parent, a1.Parent = glow, glow
        local tr = Instance.new("Trail")
        tr.Attachment0, tr.Attachment1 = a0, a1
        tr.Lifetime = 3.2
        tr.MinLength = 2
        tr.FaceCamera = true
        tr.LightEmission = 0.6
        tr.Color = ColorSequence.new({ ColorSequenceKeypoint.new(0, RGB(255, 236, 200)), ColorSequenceKeypoint.new(0.15, RGB(255, 170, 90)), ColorSequenceKeypoint.new(1, RGB(210, 210, 214)) })
        tr.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.05), NumberSequenceKeypoint.new(0.3, 0.45), NumberSequenceKeypoint.new(1, 1) })
        VL.trailWide(tr, NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 3.2) }))   -- 越往后越宽（见 VfxLib.trailWide）
        tr.Enabled = false
        tr.Parent = glow
        fs.trail = tr
        glow.Transparency = 1
      end
      if e.ej and kind == "missile" then   -- 抛射：先往下掉、不喷火，点火（服务器 shotIgn，或者到时候了）才亮、才有发动机声
        local fs = flying[e.id]
        fs.ejUntil = os.clock() + e.ej + 0.25   -- 服务器的 shotIgn 丢了也照样点火
        fs.ejg = true
        if glow then glow.Transparency = 1 end
      elseif glow then
        addRoar(flying[e.id], glow, e.p)
        FL.ignite(flying[e.id])   -- 导轨上发射：一出来就点火，一闪
      end
      if (mine(e) or mineVeh(e)) and G.onMyShot then G.onMyShot(e) end   -- 自己打出去的（飞机、车）：按 L 跟踪（MslCam.lua）
      return
    end
    local body
    if kind == "shell" then   -- 炮弹：一道亮的曳光
      local big = e.f == "tank"
      -- 钢针（尾翼稳定脱壳穿甲弹的长杆，用户 11-28「钢针打出去的效果跟尾烟要有区别」）/ 旋转稳定的脱壳弹：弹芯又细又快，
      --   只看得见尾巴上一点红的曳光（不冒烟——冒烟的是导弹、火箭弹，MslSmoke.lua）；炮口外面弹托几瓣飞开（sabot 下面）
      local dart = big and (e.sb == "fs" or e.sb == "ds")
      -- 航炮、机关炮（12-19 第九十八包，战雷那样）：弹链里有曳光弹的，只有曳光弹那一发画一道光（服务器给 tr = false 的不画，
      --   原来每一发都是一道橙光）；曳光的颜色按弹（tc：红 / 橙 / 黄 / 白），粗细按口径（20 毫米细、30 毫米粗一点）
      local acW, acL, acCol = 0.22, 3.4, RGB(255, 168, 82)
      if not big then
        local aw0 = e.w and AD.W[e.w]
        local cal = (aw0 and aw0.cal) or 0.2
        acW = math.clamp(cal * 1.15, 0.16, 0.3)
        acL = 3.0 + cal * 3
        acCol = (e.tc and TRC[e.tc]) or acCol
      end
      body = part(CYL, dart and V(6, 0.12, 0.12) or (big and V(5, 0.45, 0.45) or V(acL, acW, acW)), CFrame.new(e.p),
        dart and RGB(255, 246, 228) or (big and RGB(255, 236, 190) or acCol), Enum.Material.Neon, (not big and e.tr == false) and 1 or 0)
      if dart then glowOn(body, RGB(255, 150, 110), 6, 1.2)
      elseif big then glowOn(body, RGB(255, 220, 170), 10, 2) end
      if dart and typeof(e.v) == "Vector3" and e.v.Magnitude > 1 then sabot(e.p, e.v, e.sb) end
      -- 坦克炮弹的曳光管（用户 11-22 晚：开镜开炮看得见炮弹从左上方落下去）：一两公里外弹体不到一个像素，
      --   曳光管是一个一直这么大的亮点（屏幕上几个像素，越远越看得见光点、看不出大小），被地形、车挡住就看不见；飞两三秒烧完
      if big and e.tr then
        local bb = Instance.new("BillboardGui")
        bb.Size = dart and UDim2.fromOffset(6, 6) or UDim2.fromOffset(9, 9)   -- 钢针的曳光小一点、偏红
        bb.LightInfluence = 0
        bb.AlwaysOnTop = false
        bb.MaxDistance = 20000
        pcall(function() bb.Brightness = 3 end)
        bb.Adornee = body
        local dotF = Instance.new("Frame")
        dotF.AnchorPoint = Vector2.new(0.5, 0.5)
        dotF.Position = UDim2.fromScale(0.5, 0.5)
        dotF.Size = UDim2.fromScale(1, 1)
        dotF.BackgroundColor3 = dart and RGB(255, 78, 50) or RGB(255, 132, 70)
        dotF.BorderSizePixel = 0
        local cr = Instance.new("UICorner")
        cr.CornerRadius = UDim.new(0.5, 0)
        cr.Parent = dotF
        local core = dotF:Clone()
        core.Size = UDim2.fromScale(0.45, 0.45)
        core.BackgroundColor3 = RGB(255, 236, 200)
        core.Parent = dotF
        dotF.Parent = bb
        bb.Parent = body
      end
      flying[e.id] = { body = body, p = e.p, v = e.v, g = e.g, gs = e.gs or 1, dr = e.dr, xd = e.xd, t = 0, kind = kind, trailT = 0, tracer = big and e.tr or nil,
        acW = (not big and e.tr ~= false) and acW or nil, acL = acL, acK = 1, big = big or nil }   -- big：坦克炮弹（擦身飞过的声音按它分大小）   -- 机关炮 / 航炮：每帧按离镜头多远加粗（stepShots；不画光的那几发不用）
      -- 钢针的尾迹（用户 11-28「然后钢针打出去的尾烟也改成战雷那样的」）：战雷里钢针飞过去，曳光剂烧出一道又细又直的淡白烟线，
      --   一两秒里慢慢变宽、淡掉、留在弹道上（打中了也不马上没）——不像导弹那样一团团往外翻、拖很久（MslSmoke.lua）。
      --   一条 Trail（引擎画的面向镜头的带子，一发一个），挂在一个跟着弹走的空零件上：弹没了带子停下来自己淡完；曳光管烧完（3 秒多）不再拖
      if dart and e.tr then
        local tc = part(nil, V(0.2, 0.2, 0.2), body.CFrame, RGB(255, 255, 255), Enum.Material.SmoothPlastic, 1)
        tc.Name = "DartTrail"
        local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
        a0.Position, a1.Position = V(0, 0.16, 0), V(0, -0.16, 0)
        a0.Parent, a1.Parent = tc, tc
        local tr = Instance.new("Trail")
        tr.Attachment0, tr.Attachment1 = a0, a1
        tr.FaceCamera = true
        tr.Lifetime = 1.6
        tr.MinLength = 0.2
        tr.Color = ColorSequence.new(RGB(236, 236, 232))
        tr.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.42), NumberSequenceKeypoint.new(0.2, 0.55), NumberSequenceKeypoint.new(1, 1) })
        VL.trailWide(tr, NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 3.8) }))   -- 越往后越宽（见 VfxLib.trailWide）
        tr.LightEmission, tr.LightInfluence = 0.15, 0.7
        tr.Parent = tc
        flying[e.id].trailP, flying[e.id].trail = tc, tr
        G.fxDartTrails = (G.fxDartTrails or 0) + 1   -- 测试用
      end
      if G.onTankShot and big then pcall(G.onTankShot, e, flying[e.id]) end   -- 测试用：火控测试看曳光弹在镜里怎么走
      return
    elseif kind == "grenade" then
      body = part(BALL, V(0.7, 0.7, 0.7), CFrame.new(e.p), RGB(70, 80, 60), Enum.Material.Metal, 0)
    elseif kind == "bomb" then   -- 机载炸弹：粗短的弹体，真实重力往下掉（服务器隔一会儿校一下）
      body = part(CYL, V(3.6, 1, 1), CFrame.new(e.p), RGB(70, 76, 66), Enum.Material.Metal, 0)
      flying[e.id] = { body = body, p = e.p, v = e.v, gb = true, t = 0, kind = kind, trailT = 0, tm = e.tm, tg = e.tg, w = e.w }
      return
    else
      local big = (e.w == "asm") and V(8, 1.3, 1.3) or ((e.w == "sam") and V(6, 1, 1)) or nil   -- 舰艇的反舰 / 防空导弹：大一号、灰白色
      body = part(CYL, big or V(2.2, 0.5, 0.5), CFrame.new(e.p), big and RGB(196, 198, 194) or RGB(80, 86, 70), Enum.Material.Metal, 0)
      local glow = part(BALL, big and V(1.8, 1.8, 1.8) or V(0.9, 0.9, 0.9), CFrame.new(e.p), RGB(255, 200, 120), Enum.Material.Neon, 0)
      if big then glowOn(glow, RGB(255, 190, 110), 26, 4) end
      glow.Name = "Glow"
      glow.Parent = body
    end
    flying[e.id] = { body = body, p = e.p, v = e.v, g = e.g, t = 0, kind = kind, trailT = 0, half = body.Size.X / 2 + 0.1, w = e.w,
      tm = e.tm, tg = e.tg, rk = (kind == "rocket" and aw and aw.rk) or nil }   -- rk：机载火箭弹的飞法（AirDefs.RKT，12-05）   -- tm：导弹 / 炸弹 / 火箭弹是哪一队的、tg：在追谁（防空车雷达分敌我、平显标来袭的敌方导弹，12-02）
    if (kind == "rocket" or kind == "missile") and not mine(e) then
      G.sfx((kind == "missile" and ((e.w == "asm" or e.w == "sam") and "msl" or "mslTube")) or "rkt", e.p, { vol = aw and 1 or 0.85 })
    end
    if kind == "missile" and (e.w == "asm" or e.w == "sam") then
      local g = body:FindFirstChild("Glow")
      if g then addRoar(flying[e.id], g, e.p, 1.2) end
    end
  end
  G.flyingShots = flying   -- 导弹视角小窗按弹的位置摆镜头
  local function endShot(id)
    local s = flying[id]
    if s and G.onShotEnd then G.onShotEnd(id, s) end
    if s then
      stopRoar(s)
      if MS and s.sm then MS.stop(s) end   -- 尾烟留到散完
      if s.body then s.body:Destroy() end
      if s.wm then for _, p in ipairs(s.wm.parts) do p:Destroy() end end
      if s.glow then s.glow:Destroy() end
      if s.trailP then   -- 钢针的尾迹：停在打中的地方，带子自己淡完再收
        s.trail.Enabled = false
        Debris:AddItem(s.trailP, (s.trail.Lifetime or 1.6) + 0.2)
      end
      if s.far then FARM.stop(s) end
      if s.rope then MS.ropeEnd(s.rope) end
      flying[id] = nil
    end
  end
  -- 核导弹的弹道（同服务器 Nuke.lua：三次贝塞尔曲线，进度 u = 0.55x + 0.45x²）：按收到 nukePath 以后过了多久算位置、速度
  local function pathAt(s)
    local P = s.path
    local x = math.clamp((os.clock() - s.pathT0) / s.pathTf, 0, 1)
    if s.pathB then return VD.rocketAt(P, s.pathTf, s.pathB, x) end   -- 火箭炮的火箭弹（M270，12-11 第七十五包）：同服务器 Ents.lua rkStep 的弧线、进度
    local u = 0.55 * x + 0.45 * x * x
    local a = 1 - u
    local pos = P[1] * (a * a * a) + P[2] * (3 * a * a * u) + P[3] * (3 * a * u * u) + P[4] * (u * u * u)
    local d = (P[2] - P[1]) * (3 * a * a) + (P[3] - P[2]) * (6 * a * u) + (P[4] - P[3]) * (3 * u * u)
    return pos, d * ((0.55 + 0.9 * x) / s.pathTf)
  end
  -- 炮弹擦身飞过（B 第八十二包；用户「真实度更高」）：别人的炮弹从镜头旁边飞过去——比声速快的（坦克炮的钢针、穿甲弹、榴弹，机关炮弹）
  --   一记短促的「啪」（弹头的激波）带一点「嗖」，比声速慢的只「嗖」；坦克炮弹 12 米、机关炮弹 5 米以内才响，越近越响，近的镜头一震（步兵还压制）。
  --   钢针一秒飞四千多格、一帧几十上百格：按这一帧飞过的那一段算离镜头最近的点，过了最近点才响（还在靠近的等下一帧）；自己车 / 飞机打的不响
  local shellPass   -- 下面 do 块里定义（Fx.init 的局部变量到了 200 个上限：帮手函数、常数都关在块里）
  do
  local SND_C = 340 * AD.M
  local PASS_R = { big = 12 * AD.M, small = 5 * AD.M }
  local function ownShot(s)
    local by = s.by
    if by == nil then return false end
    return (G.drive ~= nil and G.drive.id == by) or (G.fly ~= nil and G.fly.id == by)
  end
  function shellPass(s, camP)
    local p0, p1 = s.npP, s.p
    s.npP = p1
    if not p0 then return end
    local ab = p1 - p0
    local L2 = ab:Dot(ab)
    if L2 < 1e-4 then return end
    local u = (camP - p0):Dot(ab) / L2
    if u >= 1 then return end   -- 还在靠近：下一帧再看
    s.npDone = true             -- 最近点在这一帧里过了（或者一出来就在远离）：只判这一次
    if u <= 0 then return end
    local q = p0 + ab * u
    local d = (camP - q).Magnitude
    local big = s.big == true
    local R = big and PASS_R.big or PASS_R.small
    if d > R or ownShot(s) then return end
    local k = 1 - d / R
    local sup = s.v.Magnitude > SND_C * 1.05
    local L = {}
    L[1] = realLayer("whiz", big and (sup and 0.78 or 0.55) or 1.0, (big and 1.2 or 0.8) * (0.45 + 0.55 * k))
      or { id = WIND, vol = 7 * (0.45 + 0.55 * k), s = { 2.2, 2.6 }, reg = { 2.1, 2.45 }, eq = { -12, 4, 8 } }
    if sup then   -- 激波：一记短促的爆裂（大口径的低一点、重一点）
      L[2] = { id = TICK, vol = (big and 1.4 or 0.8) * (0.5 + 0.5 * k), s = big and { 1.6, 1.8 } or { 2.6, 3.0 }, eq = { -6, 4, 6 } }
      L[3] = { id = EXP, vol = (big and 0.45 or 0.2) * (0.4 + 0.6 * k), s = big and { 2.0, 2.2 } or { 3.0, 3.3 }, reg = { 0, 0.09 }, eq = { -4, 4, 6 } }
    end
    G.sfx(L, q, { must = true, pass = sup and "crack" or "whoosh", rmax = 400 })
    if k > 0.35 and G.shake then G.shake((big and 0.16 or 0.06) * k) end
    if G.suppress and not G.drive and not G.fly then G.suppress((big and 0.45 or 0.25) * k) end
    G.lastShellPass = { d = d, sup = sup, big = big, q = q, k = k }   -- 测试用
  end
  end
  local function stepShots(dt)
    local cm = workspace.CurrentCamera
    local camP = cm and cm.CFrame.Position or Vector3.zero
    local pxA = cm and (2 * math.tan(math.rad(cm.FieldOfView) * 0.5) / math.max(cm.ViewportSize.Y, 1)) or 0.0013   -- 一个像素多宽（弧度）
    for id, s in pairs(flying) do
      s.t += dt
      local xdStep = nil   -- 照真弹道飞的航炮弹（直升机机炮，12-03）：同服务器用 AirDefs.shellStep 走（这一步的位移在下面加）
      if s.xd then
        local np, nv = AD.shellStep(s.p, s.v, dt, s.dr, -GRAV.Y * (s.gs or 1))
        xdStep, s.v = np - s.p, nv
      elseif s.rk then   -- 机载火箭弹（12-05）：同服务器 Air.lua guideRocket——发动机加速、阻力、全重力
        local np, nv = AD.rocketStep(s.p, s.v, dt, s.rk, s.t - dt)
        xdStep, s.v = np - s.p, nv
      else
        if s.g then s.v += GRAV * (s.gs or 1) * dt end
        if s.dr then s.v -= s.v * math.min(0.5, s.dr * s.v.Magnitude * dt) end   -- 空气阻力（同服务器 Ents.lua，坦克炮弹）
      end
      if s.gb or s.ejg then s.v += V(0, -27.5, 0) * dt end   -- 机载炸弹、还没点火的抛射弹：AirDefs.GRAV（不用 gb：Marks.lua 按它画炸弹落点）
      -- 刚打出去、服务器的校正还没给出加减速（头两次校正之前）：照 AirDefs.motorAcc 自己往上加——弹离开挂架时是载机的速度，
      --   全靠发动机加上去（用户 11-30「导弹是要从 0 加速飞出去的」），不先按出架那一刻的速度匀速飘一截再被拽着追
      if s.aw and s.kind == "missile" and not s.acc and not s.ejUntil and not s.hyper and not s.path then
        local am = AD.motorAcc(s.aw, s.t - (s.ejDur or 0))
        if am > 0 and s.v.Magnitude > 0.01 then
          -- 12-05：同服务器 guideMissile——减掉阻力、不超过卡上的最大速度（导弹照战雷的推力飞以后，光加不减的话没等到校正就窜过头）
          local aw = s.aw
          local function nextSp(v)
            local sp = v + am * dt
            if aw.bleed and aw.speed then sp = sp - aw.bleed * aw.speed * (sp / aw.speed) ^ 2 * dt end
            if aw.cap then sp = math.min(sp, aw.speed) end
            return math.max(sp, 1)
          end
          s.v = s.v.Unit * nextSp(s.v.Magnitude)
          if s.vT then s.vT = s.vT.Unit * nextSp(s.vT.Magnitude) end
        end
      end
      if s.vT then   -- 导弹：服务器校过的速度按它最近的转弯角速度接着转（预测），本地的速度慢慢跟上去——不再一下拐个角
        if s.aT then   -- 服务器给了加速度：照它弯（只改方向，速度大小下面照加减速算）
          local sp = s.vT.Magnitude
          local nv = s.vT + s.aT * dt
          if nv.Magnitude > 1e-3 then s.vT = nv.Unit * sp end
        elseif s.om then s.vT = CFrame.fromAxisAngle(s.omAx, s.om * dt):VectorToWorldSpace(s.vT) end
        if s.acc then s.vT = s.vT.Unit * math.max(1, s.vT.Magnitude + s.acc * dt) end
        s.v = s.v:Lerp(s.vT, 1 - math.exp(-dt * (s.aT and 14 or 8)))   -- 有加速度预测得准：跟得紧一点
      end
      if s.pErr then   -- 位置差慢慢补（0.2 秒左右补完），不一下跳过去
        local c = s.pErr * (1 - math.exp(-dt * 7))
        s.p += c
        s.pErr -= c
        if s.pErr.Magnitude < 0.3 then s.pErr = nil end
      end
      s.p += xdStep or (s.v * dt)
      if s.path then
        local pv, vv = pathAt(s)
        s.p = pv
        if vv.Magnitude > 1 then s.v = vv end
      end
      if s.wm then   -- 按型号拼的弹：整枚一起挪，导弹尾焰烧完就灭、尾烟跟着淡
        local cf = CFrame.lookAt(s.p, s.p + ((s.v.Magnitude > 0.1) and s.v or V(0, -1, 0)))
        if s.helix and not s.ejUntil then   -- 绕瞄准线打螺旋（滚转弹体的指令 / 驾束弹）：半径从起始慢慢收到稳定值，整枚弹连尾焰、尾烟一起挪
          local hx = s.helix
          local th = s.t - (s.ejDur or 0)
          local r = (hx[2] + (hx[1] - hx[2]) * math.exp(-th / hx[3])) * AD.M * math.min(1, th / 0.35)
          local ph = s.helixPh + th * hx[4] * 2 * math.pi
          cf = cf * CFrame.new(math.cos(ph) * r, math.sin(ph) * r, 0)
        end
        if s.spin then   -- 自转（从后面看顺时针：绕弹轴转负角）
          s.roll = (s.roll + s.spin * dt) % (math.pi * 2)
          cf = cf * CFrame.Angles(0, 0, -s.roll)
        end
        for i, o in ipairs(s.wm.offs) do s.cfs[i] = cf * o end
        workspace:BulkMoveTo(s.wm.parts, s.cfs, Enum.BulkMoveMode.FireCFrameChanged)
        if s.ejUntil and os.clock() >= s.ejUntil then ejIgnite(s) end
        local tm = s.t - (s.ejDur or 0)   -- 抛射的弹：发动机从点火那一刻算
        local burning = s.aw and AD.motorOn(s.aw, tm) or (tm < s.burn)   -- 双脉冲第二次、巡航弹一直开
        if s.hyper then burning = s.lit end
        if s.pathB then burning = tm < (s.pathTb or 2) end   -- 火箭炮的火箭弹：助推段（服务器给的弧线进度里那一段）烧完就灭、不再冒烟，靠惯性飞
        if s.ejUntil then burning = false end   -- 抛射的弹：还没点火
        s.burning = burning   -- 发动机开没开（MslMarks：开飞机时按它标敌方导弹，灭了 3 秒不再标）
        if burning then s.burnT = s.t end
        if not burning and s.roar then stopRoar(s) end
        -- 喷口亮点先挪到这一帧的位置，再摆烟绳（12-11 第七十八包：原来反过来——烟绳按上一帧的喷口摆，起点落后弹一帧：
        --   一秒九百格的弹烟和喷口之间空十五格、地空弹空五十格；服务器校正跳过去的那一帧新烟绳也从旧位置起，下一帧拉一条直线过去）
        if s.glow then
          s.glow.CFrame = cf * CFrame.new(0, 0, s.half + (s.hyper and 2.5 or 0.5))
          if s.flame then FL.on(s, burning) else s.glow.Transparency = burning and 0 or 1 end
        end
        if s.far then FARM.step(s, burning, camP, pxA) end
        if s.hyper then   -- 高超音速：尾迹交给 Trail；俯冲时弹头烧得发红（等离子体）
          if s.trail then s.trail.Enabled = s.lit end
          if s.lit and s.v.Y < -1500 and not s.plasma and s.wm.parts[1] then
            s.plasma = true
            for _, q in ipairs(s.wm.parts) do q.Color = q.Color:Lerp(RGB(255, 140, 70), 0.55) q.Material = Enum.Material.Neon end
          end
        elseif s.kind == "missile" and MS then
          -- 尾烟按型号（MslSmoke.lua）：助推 + 续航的发动机前 35% 是助推段（浓、火舌长），续航段细、淡；双脉冲第二次点火另起一条
          local aw = s.aw
          local ph = 1
          if aw and not aw.cruise then
            local b = aw.burn or s.burn or 3
            if tm >= b then ph = "p2"
            elseif aw.mt == "bs" then ph = (tm < b * 0.35) and "boost" or "sus" end
          end
          MS.step(s, cf, s.half + 0.4, dt, burning, AD.smokeOf(aw, tm), ph, aw and aw.shape and aw.shape.d)
        elseif s.kind == "missile" and burning then
          -- 尾烟按型号（AirDefs 的 smoke；用户 11-24 夜：「不同导弹尾烟……都是不一样的」）：低烟发动机细、淡、散得快（AIM-120、AIM-9X、霹雳-15），
          --   老式发动机、助推器又粗又浓、挂在天上很久（AIM-54、57E6 的助推段、巡航弹起飞那一下）；发动机一关就不冒烟（只靠惯性滑翔）
          local sp = MSL_SMOKE[AD.smokeOf(s.aw, tm)] or MSL_SMOKE.med
          s.trailT += dt
          if s.trailT > sp.gap then
            s.trailT = 0
            local sm = part(BALL, V(sp.s0, sp.s0, sp.s0), cf * CFrame.new(0, 0, s.half + 1), sp.col, Enum.Material.SmoothPlastic, sp.tr)
            sm.Name = "MslSmoke"
            tween(sm, sp.life, { Size = V(sp.s1, sp.s1, sp.s1), Transparency = 1 })
            Debris:AddItem(sm, sp.life + 0.1)
          end
        end
        if not s.fbDone and G.mslFlyby then G.mslFlyby(s, camP) end   -- 别人的导弹、火箭弹从旁边飞过去（VehSnd.lua）
      elseif s.kind == "grenade" then
        s.body.CFrame = CFrame.new(s.p)
      elseif s.kind == "shell" or s.kind == "bomb" then
        if s.kind == "shell" and not s.npDone then shellPass(s, camP) end
        if s.kind == "bomb" and not s.bwDone and G.bombFall then G.bombFall(s, camP) end   -- 炸弹落下来的呼啸（VehSnd.lua）
        s.body.CFrame = CFrame.lookAt(s.p, s.p + s.v) * CFrame.Angles(0, math.pi / 2, 0)
        local aw = s.acW
        if aw then   -- 机关炮 / 航炮的曳光（12-02 晚用户「机炮弹道效果不明显」）：离镜头远了按像素加粗、拉长，至少 2 个像素粗
          local dk = math.clamp((s.p - camP).Magnitude * pxA * 2 / aw, 1, 60)
          if math.abs(dk - s.acK) > s.acK * 0.15 then
            s.acK = dk
            s.body.Size = V(s.acL * (1 + (dk - 1) * 0.6), aw * dk, aw * dk)
          end
        end
        if s.trailP then s.trailP.CFrame = s.body.CFrame end
        if s.tracer and not s.burnt and s.t > 3.2 then   -- 曳光管烧完了（约 3 秒、四五公里）
          s.burnt = true
          local g = s.body:FindFirstChildOfClass("BillboardGui")
          if g then g.Enabled = false end
          if s.trail then s.trail.Enabled = false end   -- 钢针的尾迹也不再拖
        end
      elseif s.kind == "smoke" then   -- 烟幕弹：小罐子，后面拖一点白烟（12-11：柔边烟团，每飞一格多撒一团；原来一串实心白球）
        s.body.CFrame = CFrame.new(s.p)
        s.trailT += dt
        local lp = s.trailP0 or s.p
        local dist = (s.p - lp).Magnitude
        if dist > 1.2 or s.trailT > 0.08 then
          s.trailT = 0
          s.trailP0 = s.p
          VL.emit("canTrail", 1, CFrame.new(lp:Lerp(s.p, 0.5)), math.clamp(math.floor(dist / 1.2 + 0.5), 1, 6))
        end
        if s.t > (s.life or 1) then endShot(id) end
      else
        local cf = CFrame.lookAt(s.p, s.p + s.v) * CFrame.Angles(0, math.pi / 2, 0)
        s.body.CFrame = cf
        local g = s.body:FindFirstChild("Glow")
        local back = s.half or 1.2
        if g then g.CFrame = CFrame.new(s.p - s.v.Unit * back) end
        if MS and (s.kind == "missile" or s.kind == "rocket") then
          -- 尾烟（MslSmoke.lua）：火箭弹的发动机烧一秒多就灭（后面靠惯性飞、不冒烟）；舰艇导弹先是助推器的浓烟，然后续航
          local ship = s.w == "asm" or s.w == "sam"
          local on = (s.kind ~= "rocket") or s.t < (s.rk and s.rk.burn or 1.2)
          s.burning = on
          if on then s.burnT = s.t end
          if s.rk and MS.rope then   -- 12-05：火箭弹拖一条细白烟（带子：多远都画、再快也连着），发动机一灭就不拖，拖出去的留在原地四秒散
            if not s.rope then s.rope = MS.rope("rkt", 0.6, 1) end
            s.rope.h.CFrame = CFrame.new(s.p - s.v.Unit * back)
            MS.ropeOn(s.rope, on)
          end
          local cls, ph = "med", 1
          if ship then
            cls = (s.t < 2.5) and "heavy" or ((s.w == "asm") and "low" or "med")
            ph = (s.t < 2.5) and "boost" or "sus"
          end
          MS.step(s, cf * CFrame.Angles(0, -math.pi / 2, 0), back + 0.3, dt, on, cls, ph, back * 0.4)
          if g then g.Transparency = on and 0 or 1 end
        else
          s.trailT += dt
          if s.trailT > 0.04 then   -- 尾烟（舰艇导弹的粗一些）
            s.trailT = 0
            local k = math.max(1, back / 1.6)
            local sm = part(BALL, V(1, 1, 1) * k, CFrame.new(s.p - s.v.Unit * (back + 0.3)), RGB(200, 200, 200), Enum.Material.SmoothPlastic, 0.3)
            tween(sm, 1.2 * k, { Size = V(3.5, 3.5, 3.5) * k, Transparency = 1 })
            Debris:AddItem(sm, 1.25 * k)
          end
        end
      end
      if s.t > ((s.kind == "bomb") and 40 or (s.hyper and 95 or ((s.kind == "shell") and 65 or 15))) then endShot(id) end   -- 炮弹：等服务器的 shotEnd（11-26 原来 15 秒就删，远的弹半路没了）
    end
  end
  -- 抛副油箱：照挂着的样子拼一个（WeaponModels 的外形），带着飞机的速度往下掉——空箱子阻力大很快慢下来，重心靠前机头往下栽、绕纵轴慢慢转；
  --   掉到海里溅一下、地上起一团土就没了
  local drops = {}
  local function tankDrop(e)
    local aw = e.w and AD.W[e.w]
    if not aw or typeof(e.cf) ~= "CFrame" then return end
    local mdl = WM.make(FXF, aw, e.cf, false)
    table.insert(drops, { wm = mdl, cf = e.cf, v = (typeof(e.v) == "Vector3") and e.v or V(), t = 0, spin = (math.random() - 0.5) * 2.4, cfs = table.create(#mdl.parts) })
    G.playSound("quiet", e.cf.Position, 0.6)
  end
  local function stepDrops(dt)
    for i = #drops, 1, -1 do
      local s = drops[i]
      s.t += dt
      s.v = (s.v + V(0, -27.5, 0) * dt) * (1 - 0.3 * dt)
      local p = s.cf.Position + s.v * dt
      s.cf = CFrame.new(p) * (s.cf - s.cf.Position) * CFrame.Angles(-0.8 * dt * math.min(1, s.t), 0, s.spin * dt)
      for k, o in ipairs(s.wm.offs) do s.cfs[k] = s.cf * o end
      workspace:BulkMoveTo(s.wm.parts, s.cfs, Enum.BulkMoveMode.FireCFrameChanged)
      local gy = math.max(AD.ground(MapM, p.X, p.Z), 0)   -- 甲板也算（落在航母上就没了）
      if p.Y <= gy + 0.5 or s.t > 30 then
        if p.Y <= gy + 2 then
          if gy <= 0.5 then splash(p) else
            local d = part(BALL, V(4, 4, 4), CFrame.new(p), RGB(168, 150, 122), Enum.Material.SmoothPlastic, 0.3)
            tween(d, 1.3, { Size = V(15, 15, 15), Transparency = 1 })
            Debris:AddItem(d, 1.35)
          end
        end
        for _, q in ipairs(s.wm.parts) do q:Destroy() end
        table.remove(drops, i)
      end
    end
  end
  -- 服务器校正：导弹拐弯、炸弹滑翔（本地只会直线 / 抛物线）
  local function fixShot(e)
    local s = flying[e.id]
    if s and e.lost then s.lost = true end   -- 数据链断了 / 导引头丢了目标（雷达屏上只剩预计命中点那个小圈，Radar.lua）
    if not s or s.path or typeof(e.p) ~= "Vector3" or typeof(e.v) ~= "Vector3" then return end
    -- 导弹拐弯不再一折一折（用户 11-27「导弹转弯貌似是一个个直角这样转弯的」）：原来每 0.3 秒把速度一下换成服务器的、位置拽过去六成，
    --   急转的时候就是一段段直线连着拐角。现在：两次校正之间速度转了多少 → 转弯角速度（omAx、om）和加减速（acc），下一次校正之前照着接着转；
    --   本地的速度、位置都是慢慢跟上去（stepShots）。差太远（掉线、刚出来）才一下跳过去
    local now = os.clock()
    -- 12-03 用户「按l跟着导弹的时候 导弹是一下一下往前走的 不顺滑」：服务器发来的是它发出那一刻的位置，到这边已经过了几十毫秒
    --   （网络单程 + 排队）——导弹一秒两千多格，等于每 0.1 秒把本地的弹往回拽一两百格，再追上去：跟着看就是一顿一顿往前走。
    --   现在服务器带上发出的时刻（ts），这里按速度、加速度往前推到「现在」再比
    local ep, ev = e.p, e.v
    if type(e.ts) == "number" then
      local age = math.clamp(workspace:GetServerTimeNow() - e.ts, 0, 0.35)
      if age > 0 then
        local a = (typeof(e.a) == "Vector3") and e.a or Vector3.zero
        ep = e.p + e.v * age + a * (0.5 * age * age)
        local nv = e.v + a * age
        if nv.Magnitude > 1 then ev = nv.Unit * e.v.Magnitude end
      end
    end
    -- 差太远才一下跳过去：「太远」按弹速算（0.35 秒的路程，至少 300 格）。12-05：导弹照战雷的速度飞（地空弹一秒三千多格），
    --   原来固定 300 格——不到 0.1 秒的路程，网络抖一下就跳，跳的那一帧方向也一起换，跟着看就是拐了个角
    if (s.p - ep).Magnitude > math.max(300, ev.Magnitude * 0.35) then
      s.p, s.v, s.pErr = ep, ev, nil
      s.snapN = (s.snapN or 0) + 1   -- 一下跳过去了：尾烟（烟绳、烟团）在这里断开重起，不从旧位置拉一条直线过来（FARM.step / MslSmoke.step）
    else
      s.pErr = ep - s.p
    end
    if s.vFix and s.tFix and now - s.tFix > 0.05 and ev.Magnitude > 1 and s.vFix.Magnitude > 1 then
      local dtF = now - s.tFix
      local c = math.clamp(s.vFix.Unit:Dot(ev.Unit), -1, 1)
      local ax = s.vFix:Cross(ev)
      if ax.Magnitude > 1e-6 and c < 0.99999 then
        s.omAx, s.om = ax.Unit, math.min(math.acos(c) / dtF, math.rad(120))
      else
        s.om = nil
      end
      s.acc = math.clamp((ev.Magnitude - s.vFix.Magnitude) / dtF, -2000, 2000)
    end
    s.vFix, s.tFix, s.vT = ev, now, ev
    -- 服务器按物理飞（11-29）：带来这一刻的加速度（横向过载 + 重力压下来的那份），下一次校正之前照它接着弯——比两次校正之间估的角速度准
    s.aT = (typeof(e.a) == "Vector3") and e.a or nil
  end
  -- 热诱弹（12-02 晚用户「热诱弹特效不明显」；原来一颗 1.4 格的亮球、1.8 秒就没了，拖三小团烟）：照战雷——
  --   每发一颗白热的亮球：芯 + 一圈一闪一闪的柔光（GLOW 贴图自己发光，白天也亮）+ 远处几个像素的亮点（BillboardGui，几公里外也看得见）；
  --   先冲出去 0.45 秒，再坠着烧三四秒；一路拖一道粗白烟（粒子留在原地，挂四五秒才散），一串热诱弹就是天上几道白烟弧
  local function flares(e)   -- 一组几发（按住 X 连续放：服务器每 0.25 秒一组 2 发）
    local v0 = (typeof(e.v) == "Vector3") and e.v or V()
    local back = (v0.Magnitude > 1) and -v0.Unit or V(0, 0, 1)
    local pk = math.clamp(G.perfK or 1, 0.5, 1)
    for i = 1, (e.n or 4) do
      local dir = (back * 0.4 + V((math.random() - 0.5) * 1.6, -0.4 - math.random() * 0.4, (math.random() - 0.5) * 1.6)).Unit
      local burn = 3.0 + math.random() * 0.9
      local f = part(BALL, V(1.8, 1.8, 1.8), CFrame.new(e.p), RGB(255, 246, 222), Enum.Material.Neon, 0)
      f.Name = "Flare"
      local at = Instance.new("Attachment")
      at.Parent = f
      local halo = Instance.new("ParticleEmitter")   -- 亮球外面一圈柔光，一闪一闪
      halo.Texture = TX.GLOW
      halo.Rate = 36
      halo.Lifetime = NumberRange.new(0.08, 0.14)
      halo.Speed = NumberRange.new(0)
      halo.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 9, 2.5), NumberSequenceKeypoint.new(1, 6, 1.5) })
      halo.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(1, 0.6) })
      halo.Color = ColorSequence.new(RGB(255, 238, 200))
      halo.LightEmission, halo.LightInfluence, halo.Brightness = 1, 0, 5
      halo.LockedToPart = true
      halo.Parent = at
      local sm = Instance.new("ParticleEmitter")     -- 一路拖的白烟
      sm.Texture = TX.SMOKE
      sm.Rate = 22 * pk
      sm.Lifetime = NumberRange.new(3.6, 5.2)
      sm.Speed = NumberRange.new(0, 1.5)
      sm.SpreadAngle = Vector2.new(180, 180)
      sm.Drag = 1
      sm.Acceleration = V(0, 1.2, 0)
      sm.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 2.4), NumberSequenceKeypoint.new(0.3, 5.5), NumberSequenceKeypoint.new(1, 10) })
      sm.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.5, 0.35), NumberSequenceKeypoint.new(1, 1) })
      sm.Color = ColorSequence.new(RGB(242, 242, 238))
      sm.LightEmission, sm.LightInfluence = 0, 1
      sm.Rotation, sm.RotSpeed = NumberRange.new(0, 360), NumberRange.new(-15, 15)
      sm.Parent = at
      local bb = Instance.new("BillboardGui")        -- 远处：几个像素的亮点（零件小到一个像素以下也看得见）
      bb.Size = UDim2.fromOffset(16, 16)
      bb.LightInfluence = 0
      bb.MaxDistance = 15000
      pcall(function() bb.Brightness = 3 end)
      local img = Instance.new("ImageLabel")
      img.BackgroundTransparency = 1
      img.Size = UDim2.fromScale(1, 1)
      img.Image = TX.GLOW
      img.ImageColor3 = RGB(255, 242, 214)
      img.Parent = bb
      bb.Adornee = f
      bb.Parent = f
      local p1 = e.p + v0 * 0.3 + dir * (34 + i * 7)
      local p2 = p1 + v0 * 0.06 + dir * 12 - V(0, 60 + math.random() * 25, 0)
      tween(f, 0.45, { CFrame = CFrame.new(p1) })
      task.delay(0.45, function()
        if f.Parent then tween(f, burn - 0.45, { CFrame = CFrame.new(p2), Size = V(1.1, 1.1, 1.1) }, Enum.EasingStyle.Linear) end
      end)
      if i <= 2 then tween(glowOn(f, RGB(255, 222, 160), 40, 6), burn, { Brightness = 0 }) end   -- 夜里热诱弹把飞机照亮
      task.delay(burn, function()   -- 烧完：亮球、柔光、亮点、拖烟一起停；已经拖出去的烟留着慢慢散
        if not f.Parent then return end
        halo.Enabled, sm.Enabled, bb.Enabled = false, false, false
        f.Transparency = 1
      end)
      Debris:AddItem(f, burn + 5.4)
    end
    -- 箔条（战雷：每组诱饵弹里都有，骗开了导引头的雷达弹；服务器 Air.lua 的 flare）：机尾后面一团闪着银光的碎屑云，慢慢散开飘落
    for k = 1, 2 do
      local q = e.p - v0 * 0.12 + V((math.random() - 0.5) * 8, -2 - math.random() * 4, (math.random() - 0.5) * 8)
      local ch = part(BALL, V(3, 3, 3), CFrame.new(q), RGB(214, 218, 224), Enum.Material.Foil, 0.45)
      ch.Name = "Chaff"
      tween(ch, 2.4, { CFrame = CFrame.new(q + v0 * 0.25 - V(0, 14, 0)), Size = V(16, 12, 16), Transparency = 1 })
      Debris:AddItem(ch, 2.45)
    end
    if not (G.mixPlay and G.mixPlay("flare", e.p)) then G.playSound("quiet", e.p, 1.6) end
  end
  -- 弹射座椅：座舱盖飞走、座椅带着一道火冲上去
  local function eject(e)
    local cap = part(nil, V(3, 1.2, 6), CFrame.new(e.p), RGB(40, 56, 66), Enum.Material.Glass, 0.3)
    tween(cap, 1.2, { CFrame = CFrame.new(e.p + V(math.random() * 20 - 10, 25, 30)) * CFrame.Angles(2, 1, 0.5), Transparency = 1 })
    Debris:AddItem(cap, 1.25)
    local fl = part(BALL, V(2, 2, 2), CFrame.new(e.p), RGB(255, 190, 90), Enum.Material.Neon, 0)
    tween(fl, 0.5, { CFrame = CFrame.new(e.p + V(0, 30, 0)), Transparency = 1, Size = V(4, 4, 4) })
    Debris:AddItem(fl, 0.55)
    if not (G.mixPlay and G.mixPlay("eject", e.p)) then G.playSound("rocket", e.p, 1.2) end
  end

  -- 一组新建的粒子（别的模块用：ShipView 垂发的箱口火、箱尾燃气）：o 的 tex、life、speed、spread、drag、acc、size {起, 止}、tr、color、glow、n、dir；
  --   11-27：烟、尘（glow ≤ 0.5）受光照（LightInfluence 1，原来没设、Instance.new 默认 0：夜里自己发亮成灰白一团），火、闪光自己发光；
  --   bright 亮度（火默认 3）、wind 顺风、sq 拉长 / 压扁、vp 顺着速度
  local SMOKE_TEX = TX.SMOKE
  local function emitter(holder, o)
    local pe = Instance.new("ParticleEmitter")
    pe.Texture = o.tex or SMOKE_TEX
    pe.Rate = 0
    pe.Lifetime = NumberRange.new(o.life[1], o.life[2])
    pe.Speed = NumberRange.new(o.speed[1], o.speed[2])
    pe.SpreadAngle = Vector2.new(o.spread, o.spread)
    pe.Drag = o.drag or 0
    pe.Acceleration = o.acc or V()
    pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, o.size[1]), NumberSequenceKeypoint.new(1, o.size[2]) })
    pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, o.tr or 0.3), NumberSequenceKeypoint.new(1, 1) })
    pe.Color = ColorSequence.new(o.color)
    pe.RotSpeed = NumberRange.new(-40, 40)
    pe.Rotation = NumberRange.new(0, 360)
    pe.LightEmission = o.glow or 0
    pe.LightInfluence = o.li or (((o.glow or 0) > 0.5) and 0 or 1)
    pe.Brightness = o.bright or ((pe.Texture == TX.FIRE) and 3 or 1)
    pe.EmissionDirection = o.dir or Enum.NormalId.Front
    if o.vp then
      pe.Orientation = Enum.ParticleOrientation.VelocityParallel
      pe.Rotation, pe.RotSpeed = NumberRange.new(0), NumberRange.new(0)
    end
    -- 12-02 用户「按理说应该是头朝外 而目前是横着的火星」：VelocityParallel 下粒子是横向那条边顺着速度——拉长要用负的 Squash（变宽），原来正的（变高）拉成了垂直于飞行方向的横条
    if o.sq then
      pcall(function()
        local sq = o.sq
        if o.vp and typeof(sq) == "NumberSequence" then
          local kp = {}
          for _, k in ipairs(sq.Keypoints) do kp[#kp + 1] = NumberSequenceKeypoint.new(k.Time, -k.Value, k.Envelope) end
          sq = NumberSequence.new(kp)
        end
        pe.Squash = sq
      end)
    end
    if o.wind then pcall(function() pe.WindAffectsDrag = true end) end
    pe.Parent = holder
    pe:Emit(math.max(1, math.floor(o.n * math.clamp(G.perfK or 1, 0.4, 1.2) + 0.5)))
    return pe
  end
  G.emitBurst = emitter

  ---------------------------------------------------------------- 车炮开火
  -- 用户 11-27「坦克开炮照战雷做」（截图：Eagle's Shadow 那版——比炮塔还大的橙黄火球 + 被冲击波往前、往两边推开的扇形尘幕）：
  --   L1 炮口一下白闪；L2 二次焰火球（直径 14～17 格、0.2 秒，从炮口前一段盒子里翻出来）；L3 顺着炮管的一道火舌；
  --   L4 只有带炮口制退器的炮才往两边横喷（120 / 125 滑膛炮没有；自行火炮、VehDefs 里写了 brake 的有）；L5 燃烧的药粒顺着炮管拉成细线；
  --   L6 垂直炮管一下撑开的激波圈（300 格内）；L7 跟着炮弹冲出去的一道推进剂烟（停在前面 13～38 格）；L8 炮口挂着慢慢往上飘的烟团；
  --   L9 炮口离地不到 14 格：往下探地面，按地面掀起扇形尘幕、升腾的尘团、砂砾、贴地冲击圈（水上是水雾、涟漪、白沫）；
  --   L10 照亮四周的光（自己开的炮、天黑了才投影子）；L11 声音、震屏、车体后坐照旧。
  --   口径系数 k = 炮管口径 / 0.42（120 / 125 毫米 = 1），全用 VfxLib 的池；离镜头远的按档少画（400 格内 ≤ 110 颗、1100 格内 ≤ 45、再远 ≤ 12）
  VL.def("mFlash", function(k)
    return { tex = TX.GLOW, life = { 0.05, 0.07 }, spd = { 0, 0 }, size = nseq(0, 5 * k, 1, 9 * k), tr = nseq(0, 0, 1, 1),
      col = cseq(RGB(255, 250, 236), RGB(255, 214, 150)), le = 1, li = 0, bright = 6, z = 3, prio = 1 }
  end)
  -- 11-28 夜用户发了战雷「全新炮口火光效果」的截图：炮口前一大团立体的火球，比炮塔还大——黄白的芯、橙红一团团翻滚、边上裹着暗红褐的烟。
  --   原来火球一团、0.16～0.24 秒、最大 17 格；现在大火球放大一圈（最大 22 格、0.2～0.32 秒），加白热的芯（mHeart）、
  --   沿炮管往前错开的三团翻滚火球（mLobe），外沿一圈暗烟（mSoot，转成灰色散掉）
  VL.def("mBall", function(k)
    return { tex = TX.CORE, life = { 0.2, 0.32 }, spd = { 10, 36 }, dir = NID.Front, spread = 40, drag = 8, rot = 120,
      size = nseq(0, 8 * k, 0.35, 17 * k, 1, 22 * k), tr = nseq(0, 0, 0.3, 0.05, 0.7, 0.4, 1, 1),
      col = cseq(0, RGB(255, 240, 200), 0.35, RGB(255, 176, 80), 0.7, RGB(214, 92, 38), 1, RGB(108, 46, 24)),
      le = 0.9, li = 0, bright = 3.8, z = 2, sq = nseq(0, 0, 1, -0.3), shape = { "Box", "Volume", "Outward" }, box = V(5 * k, 5 * k, 12 * k), prio = 1 }
  end)
  VL.def("mHeart", function(k)   -- 白热的芯：火球正中最亮的那一团（战雷截图里火球中心近乎白黄）
    return { tex = TX.GLOW, life = { 0.1, 0.16 }, spd = { 0, 6 }, dir = NID.Front, spread = 30, size = nseq(0, 7 * k, 0.4, 11 * k, 1, 9 * k),
      tr = nseq(0, 0.05, 0.6, 0.3, 1, 1), col = cseq(RGB(255, 255, 248), RGB(255, 236, 190)), le = 1, li = 0, bright = 6, z = 3, prio = 1 }
  end)
  VL.def("mLobe", function(k)   -- 一团团翻滚的火球（沿炮管往前错开三处，一团比一团大一点）
    return { tex = TX.CORE, life = { 0.18, 0.3 }, spd = { 6, 22 }, dir = NID.Front, spread = 70, drag = 7, rot = 120,
      size = nseq(0, 5 * k, 0.35, 11 * k, 1, 14 * k), tr = nseq(0, 0, 0.35, 0.08, 0.7, 0.45, 1, 1),
      col = cseq(0, RGB(255, 244, 210), 0.3, RGB(255, 186, 86), 0.65, RGB(222, 96, 36), 1, RGB(96, 40, 22)),
      le = 0.9, li = 0, bright = 3.8, z = 2, prio = 1 }
  end)
  -- 用户 11-29「你宣传片那个坦克的开炮特效游戏里能不能实现」：宣传图里炮口喷出一道很长、很亮的白热火舌，外面一大圈光晕，
  --   炮口一亮把雪地、车身照成暖色——加 mJet（拉长的白热火舌，顺着炮管冲出去十几格）、mHalo（一大圈淡的光晕），
  --   自己开炮那一下整个画面泛一层暖光（下面 gunPulse）；灯更亮、照得更远
  VL.def("mJet", function(k)
    return { tex = TX.CORE, life = { 0.07, 0.1 }, spd = { 110 * k, 150 * k }, dir = NID.Front, spread = 2, drag = 11,
      size = nseq(0, 4 * k, 0.45, 7 * k, 1, 6 * k), sq = nseq(0, 2.4, 1, 2.8), vp = true, tr = nseq(0, 0, 0.5, 0.12, 1, 1),
      col = cseq(0, RGB(255, 253, 244), 0.5, RGB(255, 222, 160), 1, RGB(255, 160, 80)), le = 1, li = 0, bright = 7, z = 3, prio = 1 }
  end)
  VL.def("mHalo", function(k)
    return { tex = TX.GLOW, life = { 0.1, 0.14 }, spd = { 0, 0 }, size = nseq(0, 15 * k, 1, 26 * k), tr = nseq(0, 0.3, 0.5, 0.55, 1, 1),
      col = cseq(RGB(255, 228, 184), RGB(255, 172, 96)), le = 1, li = 0, bright = 2.6, z = 4, prio = 1 }
  end)
  VL.def("mTongue", function(k)
    return { tex = TX.CORE, life = { 0.06, 0.09 }, spd = { 60, 90 }, dir = NID.Front, spread = 3, drag = 10, size = nseq(0, 4 * k, 1, 8 * k),
      tr = nseq(0, 0, 0.6, 0.2, 1, 1), col = cseq(RGB(255, 236, 190), RGB(255, 150, 60)), le = 1, li = 0, bright = 4, z = 2, vp = true, sq = nseq(0, 1.2, 1, 1.2), prio = 1 }
  end)
  VL.def("mBrake", function(k)
    return { tex = TX.CORE, life = { 0.07, 0.11 }, spd = { 40, 70 }, dir = NID.Front, spread = 6, drag = 9, size = nseq(0, 3 * k, 1, 7 * k),
      tr = nseq(0, 0, 0.6, 0.2, 1, 1), col = cseq(RGB(255, 226, 170), RGB(255, 140, 60)), le = 1, li = 0, bright = 4, z = 2, vp = true, sq = nseq(0, 1.5, 1, 1.5), prio = 1 }
  end)
  VL.def("mSpark", function()
    return { tex = TX.GLOW, life = { 0.2, 0.6 }, spd = { 80, 160 }, dir = NID.Front, spread = 9, drag = 2, acc = V(0, -28, 0),
      size = nseq(0, 0.35, 1, 0.1), tr = nseq(0, 0, 0.8, 0.3, 1, 1), col = cseq(RGB(255, 226, 160), RGB(255, 130, 50)), le = 1, li = 0, bright = 3,
      vp = true, sq = nseq(0, 2.4, 1, 1), prio = 3 }
  end, true)
  VL.def("mShock", function(k)
    return { tex = TX.RING, life = { 0.12, 0.16 }, spd = { 0.1, 0.1 }, dir = NID.Front, spread = 0, flat = true, size = nseq(0, 3 * k, 1, 28 * k),
      tr = nseq(0, 0.55, 1, 1), col = cseq(RGB(230, 224, 214)), li = 1, prio = 3 }
  end)
  -- 烟尘的变体：C 贴脸（镜头 40 格内：小一点、淡一点，少叠几层大的半透明），S 自己开镜（淡一点：挡视线 1.5～2.5 秒就够）
  do
  local function nearAdd(v) return (v and v:find("C", 1, true)) and 0.15 or ((v and v:find("S", 1, true)) and 0.15 or 0), (v and v:find("C", 1, true)) and 0.8 or 1 end
  VL.def("mTrail", function(k, v)
    local add, sz = nearAdd(v)
    return { tex = TX.SMOKE, life = { 2.2, 4 }, spd = { 40, 120 }, dir = NID.Front, spread = 7, drag = 4.5, acc = V(0, 1.2, 0), wind = true, rot = 25,
      size = nseq(0, 3 * k * sz, 0.4, 9 * k * sz, 1, 13 * k * sz), tr = VL.nsAdd({ 0, 0.35, 0.3, 0.5, 1, 1 }, add), col = cseq(RGB(210, 206, 198), RGB(176, 172, 164)), prio = 2 }
  end)
  VL.def("mSoot", function(k, v)   -- 火球外沿的暗烟：起头暗红褐（被火光照着）、慢慢变灰散开
    local add, sz = nearAdd(v)
    return { tex = TX.SOOT, life = { 0.7, 1.4 }, spd = { 12, 34 }, dir = NID.Front, spread = 55, drag = 5, acc = V(0, 2, 0), wind = true, rot = 30,
      size = nseq(0, 6 * k * sz, 0.4, 13 * k * sz, 1, 17 * k * sz), tr = VL.nsAdd({ 0, 0.35, 0.3, 0.45, 1, 1 }, add),
      col = cseq(0, RGB(255, 236, 220), 1, RGB(255, 255, 255)), li = 1, prio = 2 }
  end)
  VL.def("mHang", function(k, v)
    local add, sz = nearAdd(v)
    return { tex = TX.SMOKE, life = { 3.5, 6 }, spd = { 3, 12 }, dir = NID.Front, spread = 60, drag = 1.5, acc = V(0, 1.6, 0), wind = true, rot = 20,
      size = nseq(0, 5 * k * sz, 0.4, 13 * k * sz, 1, 18 * k * sz), tr = VL.nsAdd({ 0, 0.4, 1, 1 }, add), col = cseq(RGB(196, 192, 184), RGB(170, 166, 160)), prio = 2 }
  end)
  -- L9 地面扬尘：var = 地面代号（+ B 制退器：扇面更宽）（+ C / S 同上）
  local function dustVar(v)
    local P = GPAL[v:sub(1, 1)] or GPAL.d
    local add, sz = nearAdd(v)
    return P, v:find("B", 2, true) ~= nil, add, sz
  end
  VL.def("gFan", function(k, v)   -- 9a 贴地扇形尘幕：被冲击波往前、往两边推开的那一大片
    local P, brake, add, sz = dustVar(v)
    return { tex = TX.SMOKE, life = { 2.5 * P.life, 5 * P.life }, spd = { 30, 75 }, dir = NID.Front, spread = brake and { 95, 6 } or { 75, 5 }, drag = 4,
      acc = V(0, 0.8, 0), wind = true, rot = 15, size = nseq(0, 4 * k * sz, 0.35, 14 * k * sz, 1, 20 * k * sz), tr = VL.nsAdd({ 0, 0.45, 0.3, 0.55, 1, 1 }, add),
      col = cseq(0, P.dust, 0.4, P.dust2, 1, P.dust2), sq = nseq(0, -0.6, 1, -0.3), prio = 2 }
  end)
  VL.def("gRise", function(k, v)   -- 9b 升腾的尘团
    local P, _, add, sz = dustVar(v)
    return { tex = TX.SMOKE, life = { 4, 7 }, spd = { 10, 28 }, spread = 45, drag = 2, acc = V(0, 2, 0), wind = true, rot = 12,
      size = nseq(0, 6 * k * sz, 0.4, 16 * k * sz, 1, 24 * k * sz), tr = VL.nsAdd({ 0, 0.5, 1, 1 }, add), col = cseq(P.dust2:Lerp(RGB(255, 255, 255), 0.12)), prio = 2 }
  end)
  end
  VL.def("gGrit", function(_, v)   -- 9c 砂砾：土是一把深色的砂砾（fire_sparks），沙是细沙粒，雪、冰是冰晶
    local P = GPAL[v] or GPAL.d
    if P.snow or P.ice then
      return { tex = TX.GLOW, life = { 1, 2 }, spd = { 35, 70 }, dir = NID.Front, spread = { 60, 4 }, drag = 2.5, acc = V(0, -4, 0),
        size = nseq(0, 0.12, 1, 0.08), tr = nseq(0, 0, 0.7, 0.2, 1, 1), col = cseq(RGB(250, 252, 255)), li = 1, prio = 3 }
    elseif v == "n" then
      return { tex = TX.GLOW, life = { 0.4, 0.8 }, spd = { 35, 70 }, dir = NID.Front, spread = { 60, 4 }, drag = 2.5, acc = V(0, -30, 0),
        size = nseq(0, 0.12, 1, 0.08), tr = nseq(0, 0, 0.8, 0.2, 1, 1), col = cseq(RGB(200, 176, 128)), li = 1, prio = 3 }
    end
    return { tex = TX.GRIT, life = { 0.4, 0.8 }, spd = { 35, 70 }, dir = NID.Front, spread = { 60, 4 }, drag = 2.5, acc = V(0, -30, 0), rot = 90,
      size = nseq(0, 1.6, 1, 2.4), tr = nseq(0, 0, 0.7, 0.3, 1, 1), col = cseq(P.clod), li = 1, prio = 3 }
  end, true)
  VL.def("gRing", function(k, v)   -- 9d 贴地冲击圈（替掉原来的塑料圆柱）
    local P = GPAL[v] or GPAL.d
    return { tex = TX.RING, life = { 0.3, 0.4 }, spd = { 0.05, 0.05 }, spread = 0, flat = true, size = nseq(0, 6 * k, 1, 36 * k),
      tr = nseq(0, 0.6, 1, 1), col = cseq(P.dust2), li = 1, prio = 3 }
  end)
  VL.def("gGrass", function()
    return { tex = TX.GLOW, life = { 0.6, 1.0 }, spd = { 20, 40 }, dir = NID.Front, spread = { 60, 8 }, drag = 3, acc = V(0, -12, 0),
      size = nseq(0, 0.25, 1, 0.2), tr = nseq(0, 0, 0.8, 0.1, 1, 1), col = cseq(RGB(74, 86, 50)), li = 1, vp = true, sq = nseq(0, 1.2, 1, 1), prio = 3 }
  end, true)
  VL.def("gMist", function(k)   -- 水上：白色水雾、涟漪、平铺的白沫
    return { tex = TX.SMOKE, life = { 1.2, 2 }, spd = { 20, 40 }, dir = NID.Front, spread = { 75, 5 }, drag = 3, acc = V(0, 1, 0), wind = true, rot = 15,
      size = nseq(0, 3 * k, 0.4, 9 * k, 1, 13 * k), tr = nseq(0, 0.4, 1, 1), col = cseq(RGB(236, 242, 246)), prio = 2 }
  end)
  VL.def("gRipple", function(k)
    return { tex = TX.RING, life = { 1.1, 1.3 }, spd = { 0.05, 0.05 }, spread = 0, flat = true, size = nseq(0, 4 * k, 1, 40 * k),
      tr = nseq(0, 0.4, 1, 1), col = cseq(RGB(236, 242, 246)), li = 1, prio = 3 }
  end)
  VL.def("gFoam", function(k)
    return { tex = TX.SMOKE, life = { 2.5, 3.5 }, spd = { 2, 6 }, dir = NID.Front, spread = { 180, 2 }, drag = 1.5, wind = true, rot = 8,
      size = nseq(0, 4 * k, 1, 14 * k), tr = nseq(0, 0.3, 1, 1), col = cseq(RGB(240, 244, 246)), sq = nseq(0, -1, 1, -1), prio = 3 }
  end)
  -- 小口径（机炮、并列机枪、遥控武器站）：池化的白点闪一下（原来是 Neon 球零件）；机炮再加一小团火
  VL.def("mzR", function()
    return { tex = TX.GLOW, life = { 0.04, 0.045 }, spd = { 0, 0 }, size = nseq(0, 0.8, 1, 1.4), tr = nseq(0, 0.05, 1, 1),
      col = cseq(RGB(255, 230, 170), RGB(255, 186, 110)), le = 1, li = 0, bright = 4, z = 1, prio = 1 }
  end, true)
  VL.def("mzH", function()
    return { tex = TX.GLOW, life = { 0.05, 0.055 }, spd = { 0, 0 }, size = nseq(0, 1.4, 1, 2.4), tr = nseq(0, 0.05, 1, 1),
      col = cseq(RGB(255, 230, 170), RGB(255, 180, 100)), le = 1, li = 0, bright = 4, z = 1, prio = 1 }
  end, true)
  VL.def("mzA", function()
    return { tex = TX.GLOW, life = { 0.05, 0.055 }, spd = { 0, 0 }, size = nseq(0, 2, 1, 4), tr = nseq(0, 0.05, 1, 1),
      col = cseq(RGB(255, 236, 190), RGB(255, 176, 96)), le = 1, li = 0, bright = 4, z = 1, prio = 1 }
  end, true)
  VL.def("mzAc", function()
    return { tex = TX.CORE, life = { 0.06, 0.065 }, spd = { 0, 0 }, size = nseq(0, 1.5, 1, 3), tr = nseq(0, 0, 0.6, 0.3, 1, 1),
      col = cseq(RGB(255, 226, 170), RGB(255, 140, 60)), le = 1, li = 0, bright = 4, z = 1, prio = 1 }
  end, true)
  -- 车上的机枪、机炮的炮口焰（用户 11-29「机枪和机炮开火要有特效」：原来每发只闪上面那个白点，0.04～0.06 秒、1～4 格，看不出在开火）——
  --   照真机枪、机炮开火的样子：往前一道拉长的火舌 + 上下左右四根短刺（星形的炮口焰）+ 正中一团亮光；
  --   机炮再加一小团翻滚的火球、炮口制退器往两边的喷焰、几颗火星；硝烟一团团往前飘、慢慢升起散开（连射时连成一串）；
  --   机炮炮口离地近时掀一点尘土 / 雪（同坦克炮的 L9，小一号）。大小 k：7.62 毫米 1、12.7 / 14.5 毫米 1.6、机炮按口径 2.4～3.4
  VL.def("mzCone", function(k)   -- 往前的火舌（顺着速度拉长）
    return { tex = TX.CORE, life = { 0.035, 0.05 }, spd = { 26 * k, 40 * k }, dir = NID.Front, spread = 3, drag = 12,
      size = nseq(0, 0.3 * k, 1, 0.6 * k), sq = nseq(0, 1.8, 1, 2), vp = true, tr = nseq(0, 0, 0.6, 0.25, 1, 1),
      col = cseq(RGB(255, 250, 228), RGB(255, 172, 82)), le = 1, li = 0, bright = 5, z = 1, prio = 1 }
  end)
  VL.def("mzSpike", function(k)   -- 四根短刺：星形的炮口焰
    return { tex = TX.CORE, life = { 0.028, 0.04 }, spd = { 14 * k, 22 * k }, dir = NID.Front, spread = 2, drag = 14,
      size = nseq(0, 0.16 * k, 1, 0.34 * k), sq = nseq(0, 1.4, 1, 1.6), vp = true, tr = nseq(0, 0.05, 0.6, 0.3, 1, 1),
      col = cseq(RGB(255, 244, 212), RGB(255, 160, 70)), le = 1, li = 0, bright = 4.5, z = 1, prio = 1 }
  end)
  VL.def("mzCore", function(k)   -- 正中一团亮光
    return { tex = TX.GLOW, life = { 0.035, 0.05 }, spd = { 0, 0 }, size = nseq(0, 0.9 * k, 1, 1.5 * k), tr = nseq(0, 0.05, 1, 1),
      col = cseq(RGB(255, 236, 190), RGB(255, 184, 104)), le = 1, li = 0, bright = 4, z = 1, prio = 1 }
  end)
  VL.def("mzFire", function(k)   -- 机炮：一小团翻滚的火球
    return { tex = TX.CORE, life = { 0.06, 0.09 }, spd = { 3 * k, 8 * k }, dir = NID.Front, spread = 50, drag = 6, rot = 90,
      size = nseq(0, 0.35 * k, 0.4, 0.75 * k, 1, 0.9 * k), tr = nseq(0, 0, 0.4, 0.15, 1, 1),
      col = cseq(0, RGB(255, 242, 206), 0.4, RGB(255, 168, 74), 1, RGB(150, 64, 30)), le = 0.9, li = 0, bright = 3.6, z = 1, prio = 1 }
  end)
  VL.def("mzSmk", function(k, v)   -- 硝烟：往前飘、慢慢升起散开（开镜时淡一点，别糊住镜子）
    local add = (v == "S") and 0.2 or 0
    return { tex = TX.SMOKE, life = { 0.8, 1.6 }, spd = { 2 * k, 5 * k }, dir = NID.Front, spread = 25, drag = 3, acc = V(0, 1.2, 0), wind = true, rot = 20,
      size = nseq(0, 0.3 * k, 0.4, 1.0 * k, 1, 1.6 * k), tr = VL.nsAdd({ 0, 0.55, 0.3, 0.62, 1, 1 }, add),
      col = cseq(RGB(206, 202, 194), RGB(182, 178, 172)), prio = 2 }
  end)
  -- 11-29：Fx.init 的局部变量快到 200 个的上限（Luau 同样限 200，超了整个模块编译不过、什么特效都没有）——新加的几样包在 do 块里、经 G 用
  do
  local mzN = {}   -- [枪] = 打了几发（隔几发出一团硝烟、掀一次尘土）
  local function mgMuzzle(kind, p, dir, key, sight)
    local tl = VL.lod(p)
    if tl >= 3 then return end
    if typeof(dir) ~= "Vector3" or dir.Magnitude < 1e-3 then dir = V(0, 0, -1) else dir = dir.Unit end
    local k = (kind == "h") and 1.6 or 1
    local n = (mzN[key or "?"] or 0) + 1
    mzN[key or "?"] = n
    VL.emit("mzCore", k, CFrame.new(p), 1)
    VL.emit("mzCone", k, lookCF(p, dir), 1)
    if tl == 1 then   -- 星形：绕枪管的上、右各转 ±90° 喷一根短刺
      local up = UP - dir * dir:Dot(UP)
      up = (up.Magnitude > 1e-3) and up.Unit or V(1, 0, 0)
      local rt = dir:Cross(up)
      VL.emit("mzSpike", k, lookCF(p, up), 1)
      VL.emit("mzSpike", k, lookCF(p, -up), 1)
      VL.emit("mzSpike", k, lookCF(p, rt), 1)
      VL.emit("mzSpike", k, lookCF(p, -rt), 1)
    end
    if n % 2 == 0 then VL.emit("mzSmk", k, lookCF(p + dir * 0.4 * k, dir), 1, sight and "S" or nil) end
  end
  local function acMuzzle(p, dir, cal, key, close, sight)
    local tl = VL.lod(p)
    if typeof(dir) ~= "Vector3" or dir.Magnitude < 1e-3 then dir = V(0, 0, -1) else dir = dir.Unit end
    local k = math.clamp((tonumber(cal) or 0.2) / 0.2, 0.8, 1.4) * 2.4   -- 20 毫米 2.4、30 毫米 2.9、35 毫米 3.4
    VL.emit("mzA", 1, CFrame.new(p), 1)
    if tl >= 3 then return end
    local n = (mzN[key or "?"] or 0) + 1
    mzN[key or "?"] = n
    VL.emit("mzCore", k, CFrame.new(p), 1)
    VL.emit("mzCone", k, lookCF(p, dir), (tl == 1) and 2 or 1)
    VL.emit("mzFire", k, lookCF(p + dir * 0.3 * k, dir), (tl == 1) and 2 or 1)
    if tl == 1 then
      local up = UP - dir * dir:Dot(UP)
      up = (up.Magnitude > 1e-3) and up.Unit or V(1, 0, 0)
      local rt = dir:Cross(up)
      VL.emit("mzSpike", k, lookCF(p, up), 1)
      VL.emit("mzSpike", k, lookCF(p, -up), 1)
      -- 炮口制退器往两边、稍往后的喷焰（同坦克炮的 L4，小一号）
      for sx = -1, 1, 2 do
        VL.emit("mBrake", k * 0.22, lookCF(p - dir * 0.2, CFrame.fromAxisAngle(up, sx * math.rad(95)) * dir), 1)
      end
      VL.emit("mSpark", 1, lookCF(p, dir), 2 * VL.perfK())
      VL.emit("mzSmk", k, lookCF(p + dir * 0.5 * k, dir), 1, sight and "S" or nil)
      if n % 2 == 1 and not sight and G.muzzleDustSmall then G.muzzleDustSmall(p, dir) end   -- 离地近：掀一点尘土 / 雪（隔一发一次；开镜时不掀，别挡镜子）
    elseif n % 2 == 0 then
      VL.emit("mzSmk", k, lookCF(p + dir * 0.5 * k, dir), 1, sight and "S" or nil)
    end
  end
  G.muzzleSmall = function(kind, p, dir, key)   -- 测试、别的模块用：kind "r" 7.62 毫米、"h" 12.7 毫米、"a" 机炮
    if kind == "a" then acMuzzle(p, dir, 0.3, key) else mgMuzzle(kind, p, dir, key) end
  end
  -- 飞机航炮的炮口焰、硝烟（12-19 第九十八包：原来飞机开炮炮口什么也没有，只有曳光从机头冒出来）：
  --   每架飞机每 1/30 秒最多一次（M61 一秒一百发）——一团白热的光、顺着炮管的火舌，口径大的大；硝烟留在空中（飞机一下就飞过去了，
  --   长点射在身后拖出一道淡灰的烟）；转管炮烟多一点。夜里炮口那一下把机身照亮
  local airMzT = {}
  G.airMuzzle = function(e)
    local p, v = e.p, e.v
    if typeof(p) ~= "Vector3" or typeof(v) ~= "Vector3" or v.Magnitude < 1 then return end
    local key = e.by or "?"
    local t = os.clock()
    if t - (airMzT[key] or 0) < 1 / 30 then return end
    airMzT[key] = t
    local tl = VL.lod(p)
    if tl >= 3 then return end
    local aw0 = e.w and AD.W[e.w]
    local cal = (aw0 and aw0.cal) or 0.2
    local k = math.clamp(cal / 0.2, 0.8, 1.3) * 1.9
    local dir = v.Unit
    local m = p - dir * 2   -- 服务器从炮口往前 2 格出弹
    VL.emit("mzCore", k, CFrame.new(m), 1)
    VL.emit("mzCone", k, lookCF(m, dir), (tl == 1) and 2 or 1)
    if tl == 1 then VL.emit("mzFire", k * 0.8, lookCF(m + dir * 0.3 * k, dir), 1) end
    VL.emit("mzSmk", k * ((aw0 and aw0.spin) and 1.25 or 1), lookCF(m, dir), 1)
    flash(m, RGB(255, 196, 120), 14 + 8 * cal / 0.2, 3.5, 0.06)
  end
  G.mgMuzzle = mgMuzzle
  G.acMuzzle = acMuzzle
  end

  -- 炮的口径系数、有没有制退器（VehDefs 的 gun：cal 口径、brake 炮口制退器；自行火炮一般有制退器）
  local function gunInfo(e)
    local v = e.id and G.viewById and G.viewById(e.id)
    local gd = v and v.def and v.def.gun
    local k = math.clamp(((gd and tonumber(gd.cal)) or 0.42) / 0.42, 0.6, 1.15)
    return k, (gd ~= nil and gd.brake == true) or e.f == "arty"
  end
  G.gunInfo = gunInfo
  -- L9 地面扬尘：从炮口往下探 20 格找地面，炮口离地不到 14 格才画；强度 = 口径 × 地面系数 × 离地越低越大
  local function muzzleDust(M, F, k, brake, tl, close, sight, mult)
    local fh = V(F.X, 0, F.Z)
    if fh.Magnitude < 0.1 then return end   -- 炮口朝天
    fh = fh.Unit
    local hs, Gp = groundUnder(M, 20)
    if not Gp then return end
    local h = M.Y - Gp.Y
    if h >= 14 or (hs and HitSurf.METAL[hs]) then return end   -- 炮口下面是别的车、船甲板：不画
    local fade = math.clamp(1.25 - h / 16, 0.3, 1)
    local G2 = Gp + fh * 3 * k + V(0, 1.5, 0)
    if hs == "w" then
      VL.emit("gMist", k, lookCF(G2, fh), 14 * fade * mult)
      if tl == 1 then
        VL.emit("gRipple", k, upCF(Gp + V(0, 0.3, 0), UP), 1)
        VL.emit("gFoam", k, lookCF(Gp + V(0, 0.6, 0), fh), 6 * mult)
      end
      return
    end
    local code = codeOf(hs)
    local P = GPAL[code]
    local s = k * P.gk * fade * mult
    local flag = (close and "C") or (sight and "S") or ""
    local cf = lookCF(G2, fh)
    if tl >= 3 then
      VL.emit("gFan", k, cf, math.max(1, 2 * s), code .. flag)
      return
    end
    local nk = close and 0.6 or 1
    VL.emit("gFan", k, cf, (18 + math.random() * 8) * s * nk, code .. (brake and "B" or "") .. flag)
    if brake then VL.emit("gFan", k, lookCF(G2 - fh * 4 * k, -fh), 6 * s * nk, code .. "B" .. flag) end   -- 制退器往后也掀一点
    VL.emit("gRise", k, upCF(G2, (fh * 0.866 + UP * 0.5).Unit), (7 + math.random() * 3) * s * nk, code .. flag)
    if tl == 1 then
      VL.emit("gGrit", 1, cf, (6 + math.random() * 4) * s, code)
      VL.emit("gRing", k, upCF(Gp + V(0, 0.4, 0), UP), 1, code)
      if P.grass then VL.emit("gGrass", 1, cf, 4) end
    end
  end
  G.muzzleDustSmall = function(p, dir) muzzleDust(p, dir, 0.3, false, 1, false, false, 0.25) end
  -- 开炮那一下画面泛一层暖光（用户 11-29「你宣传片那个坦克的开炮特效」）：泛光（Bloom）+ 偏暖、亮一点的调色，0.3 秒涨落；
  --   两个后期效果平时关着（不花一点渲染），开炮才开 0.3 秒
  do
  local gpBloom, gpGrade, gpT0, gpAmp = nil, nil, -9, 0
  function G.gunPulse(amp)
    local L = game:GetService("Lighting")
    if not gpBloom or not gpBloom.Parent then
      gpBloom = Instance.new("BloomEffect")
      gpBloom.Name = "GunFlashBloom"
      gpBloom.Intensity, gpBloom.Size, gpBloom.Threshold = 0, 40, 0.92
      gpBloom.Enabled = false
      gpBloom.Parent = L
    end
    if not gpGrade or not gpGrade.Parent then
      gpGrade = Instance.new("ColorCorrectionEffect")
      gpGrade.Name = "GunFlashGrade"
      gpGrade.Enabled = false
      gpGrade.Parent = L
    end
    gpT0, gpAmp = os.clock(), math.max(amp, (os.clock() - gpT0 < 0.3) and gpAmp or 0)
  end
  G.frameConn("GunFlashPulse", function()
    if not gpBloom then return end
    local u = (os.clock() - gpT0) / 0.3
    if u >= 1 then
      if gpBloom.Enabled then gpBloom.Enabled = false end
      if gpGrade.Enabled then gpGrade.Enabled = false end
      return
    end
    local e = (1 - u) ^ 2 * gpAmp
    gpBloom.Enabled, gpGrade.Enabled = true, true
    gpBloom.Intensity = 0.9 * e
    gpGrade.Brightness = 0.07 * e
    gpGrade.TintColor = Color3.new(1, 1 - 0.06 * e, 1 - 0.15 * e)
  end)
  end
  -- 车上发射地空弹（12-02 用户「防空车导弹打出去的时候是能感觉到导弹的质量和加速感的」）：发射筒口一团往前涌、慢慢胀开的白烟，
  --   筒后面燃气往后冲出一道（后喷），贴地的话掀一圈尘——弹「推开空气离开发射架」的分量；放在 FL 表里（Fx.init 的局部变量快到上限）
  --   12-05（画面）：照战雷官方演示视频（Missile smoke trails）——地空弹起飞，发射车罩在一大团淡土色的烟尘里、几秒才散，弹越大越猛：
  --   按弹重分大小（毒刺十公斤、铠甲七十五公斤、红旗-17 一百六十多公斤：边长按立方根），烟团更多更大、发射车周围掀一圈尘
  FL.samLaunch = function(M, dir, tl, wid)
    if not VL then return end
    if not FL.samDefs then
      FL.samDefs = true
      local TX, ns, cs = VL.TX, VL.ns, VL.cs
      local FRONT = Enum.NormalId.Front
      VL.def("samPuff", function() return { tex = TX.SMOKE, life = { 2.6, 4.4 }, spd = { 5, 16 }, spread = 40, dir = FRONT, drag = 2.2, acc = V(0, 1.4, 0), wind = true,
        rot = 12, wup = true, size = ns(0, 1.6, 0.3, 4.2, 1, 8.5), tr = ns(0, 0.1, 0.5, 0.4, 1, 1), col = cs(RGB(236, 234, 230), RGB(190, 188, 184)), prio = 2 } end, true)
      VL.def("samBlast", function() return { tex = TX.SMOKE, life = { 1.4, 2.4 }, spd = { 22, 42 }, spread = 18, dir = FRONT, drag = 3.2, acc = V(0, 1, 0), wind = true,
        rot = 20, size = ns(0, 1.2, 0.4, 3.6, 1, 6.5), tr = ns(0, 0.2, 0.6, 0.55, 1, 1), col = cs(RGB(226, 222, 214), RGB(176, 170, 160)), prio = 2 } end, true)
      -- 12-09 第七十四包（爱国者）：封闭发射箱的易碎前盖被弹头冲碎——一把浅色的碎片往前崩、带重力掉下来；
      --   发射车罩着的那一大团白烟（慢、大、七八秒才散）
      VL.def("samCover", function() return { tex = TX.GLOW, life = { 0.7, 1.5 }, spd = { 45, 95 }, spread = 32, dir = FRONT, drag = 0.7, acc = V(0, -55, 0),
        rot = 260, size = ns(0, 0.42, 1, 0.3), tr = ns(0, 0, 0.75, 0.1, 1, 1), col = cs(RGB(236, 230, 214), RGB(200, 192, 176)), li = 0.9, prio = 2 } end, true)
      VL.def("samCloud", function() return { tex = TX.SMOKE, life = { 6.0, 9.0 }, spd = { 3, 9 }, spread = 70, dir = FRONT, drag = 1.4, acc = V(0, 0.9, 0), wind = true,
        rot = 6, wup = true, size = ns(0, 3.5, 0.25, 8.5, 1, 14), tr = ns(0, 0.35, 0.3, 0.55, 1, 1), col = cs(RGB(232, 229, 222), RGB(198, 194, 186)), prio = 2 } end, true)
    end
    if tl > 3 then return end
    local n = (tl <= 1) and 1 or 0.6
    local aw = wid and AD.W[wid]
    local k = math.clamp((((aw and aw.wt and aw.wt.kg) or 60) / 75) ^ (1 / 3), 0.8, 2.2)
    FL.samK = k   -- 测试用：这一发按多大画的
    VL.emit("samPuff", k, lookCF(M + dir * 1.5 * k, dir), math.floor(10 * n * k + 0.5))
    VL.emit("samBlast", k, lookCF(M - dir * 2.5 * k, -dir), math.floor(8 * n * k + 0.5))
    -- 大弹（爱国者 GEM-T 900 公斤，12-09 第七十四包）：封闭的发射箱——弹头冲碎前盖（碎片往前崩）、燃气从箱尾喷出来顶到地上，
    --   四面掀起一大片尘，整辆发射车罩在白烟里好几秒（真车发射的录像就是这样）。箱尾在箱口往后一个弹长
    local heavy = aw and aw.wt and (aw.wt.kg or 0) >= 400
    if heavy then
      local Lb = ((aw.shape and aw.shape.L) or 14) + 1.8
      local rear = M - dir * Lb
      VL.emit("samCover", 1, lookCF(M + dir * 0.6, dir), (tl <= 1) and 16 or 9)
      VL.emit("samBlast", k * 1.2, lookCF(rear, -dir), math.floor(9 * n * k + 0.5))
      if tl <= 2 then
        VL.emit("samCloud", k, lookCF(rear + V(0, 2, 0), UP), math.floor(5 * n + 0.5))
        VL.emit("samCloud", k, lookCF(M - dir * Lb * 0.5, UP), math.floor(3 * n + 0.5))
        for i = 0, 5 do   -- 箱尾正下方：燃气顶到地上朝四面掀尘
          local a = i * math.pi / 3
          muzzleDust(rear, V(math.cos(a), 0, math.sin(a)), 1.1 * k, false, tl, false, false, 0.9 * k)
        end
      end
      flash(M, RGB(255, 214, 150), 70, 9, 0.35)
      flash(rear, RGB(255, 190, 120), 50, 6, 0.3)
    end
    if tl <= 2 then
      if math.abs(dir.Y) > 0.8 then   -- 竖着发射的（红旗-17）：后喷朝下 / 朝天，贴着地朝四面各掀一下
        for i = 0, 3 do
          local a = i * math.pi / 2
          muzzleDust(M, V(math.cos(a), 0, math.sin(a)), 0.7 * k, false, tl, false, false, 0.5 * k)
        end
      else
        muzzleDust(M - dir * 2, -dir, 0.9 * k, false, tl, false, false, 0.8 * k)   -- 后喷那一边
        muzzleDust(M, dir, 0.6 * k, false, tl, false, false, 0.4 * k)              -- 往前也带起一点
      end
    end
  end
  -- 火箭炮发射（M270 的 GMLRS，12-11 第七十五包）：照真车发射的录像——箱口一团火光、白烟往前涌；发射箱前后是通的，燃气从箱尾喷出来、
  --   顶到车后面的地上朝四面掀起一大片土；发射车罩在越积越厚的白灰色烟云里（一发接一发，一层压一层），很久才散。
  --   烟、尘那几层同地空弹（FL.samLaunch 里定义的），大小按 GMLRS（300 公斤：k 约 1.6）
  FL.mlrsLaunch = function(M, dir, tl)
    if not VL then return end
    FL.samLaunch(M, dir, 99)   -- 那几层烟、尘第一次用时在里面建（tl > 3 不画，只建）
    if tl > 3 then return end
    local n = (tl <= 1) and 1 or 0.6
    local k = 1.6
    local Lb = 10.5   -- 箱口到箱尾（发射箱长，模型上量的）
    local rear = M - dir * Lb
    VL.emit("samPuff", k, lookCF(M + dir * 2 * k, dir), math.floor(8 * n + 0.5))
    VL.emit("samBlast", k * 1.25, lookCF(rear, -dir), math.floor(11 * n + 0.5))
    if tl <= 2 then
      -- 箱尾往后下方的燃气顶到地上：朝四面掀尘（箱尾正下方的地上，最多 20 格深）、一团慢慢胀开的烟云
      local _, gp = groundUnder(rear, 20)
      local at = gp or (rear - V(0, 4.5, 0))
      for i = 0, 5 do
        local a = i * math.pi / 3
        muzzleDust(rear, V(math.cos(a), 0, math.sin(a)), 1.2, false, tl, false, false, 1.0)
      end
      VL.emit("samCloud", k * 0.8, lookCF(at + V(0, 3, 0), UP), math.floor(4 * n + 0.5))
      VL.emit("samCloud", k * 0.8, lookCF(M - dir * Lb * 0.5, UP), math.floor(2 * n + 0.5))
    end
    flash(M, RGB(255, 214, 150), 60, 8, 0.3)
    flash(rear, RGB(255, 190, 120), 45, 6, 0.3)
    FL.mlrsN = (FL.mlrsN or 0) + 1   -- 测试用
  end
  local function vfire(e)
    local big = e.f == "tank" or e.f == "arty"
    local dir = (typeof(e.d) == "Vector3" and e.d.Magnitude > 0.01) and e.d.Unit or V(0, 0, -1)
    local M = e.p
    if typeof(M) ~= "Vector3" then return end
    local tl, dd = VL.lod(M)
    if not big then   -- 小口径：炮口焰（机炮：火舌、火球、制退器喷焰、硝烟、尘土；机枪：星形的炮口焰、硝烟）+ 灯 + 枪声
      local f = e.f
      local mine0 = G.drive ~= nil and G.drive.id ~= nil and G.drive.id == e.id
      local sight0 = mine0 and G.drive.sight == true
      local key = tostring(e.id or "?") .. ":" .. tostring(e.g or "")
      if f == "ac" or f == "agun" or f == "ciws" then
        G.acMuzzle(M + dir * 0.3, dir, e.c, key, dd < 40, sight0)
      elseif f == "msl" then
        if tl <= 2 then G.muzzleSmall("a", M + dir * 0.6, dir, key) end
        FL.samLaunch(M, dir, tl, e.w)
      elseif f == "mlrs" then   -- 火箭炮（M270，12-11 第七十五包）
        FL.mlrsLaunch(M, dir, tl)
      elseif tl <= 2 then
        G.mgMuzzle((VD.W[e.w or ""] and VD.W[e.w or ""].snd == "mg127") and "h" or "r", M + dir * 0.3, dir, key, sight0)
      end
      flash(M + dir, RGB(255, 190, 110), (f == "ac" or f == "agun") and 22 or 16, (f == "ac" or f == "agun") and 6 or 4, 0.1)
      -- 声音（用户 11-28「机枪机炮的音效不太好听」）：机关炮 / 高炮一发一发放 .50 真录音、按口径放慢（G.gunSnd，同一辆车的同一门接成一串）；
      --   自己开的车打的已经在 Drive.lua 本地放过（不等服务器那一来一回）；车上发导弹的那一声在新弹出现时放（newShot），这里不再放机枪声
      local f = e.f
      local myV = G.drive ~= nil and G.drive.id ~= nil and G.drive.id == e.id
      if f == "ac" or f == "agun" then
        if not myV and not G.gunSnd(e.id and ("v" .. tostring(e.id) .. ":" .. tostring(e.g or "")) or nil, "ac", M, e.r, e.c) then G.playSound("lmg", M) end
      elseif f ~= "msl" and f ~= "mlrs" then
        G.playSound("lmg", M)
      end
      if G.vehRecoil and e.id and f ~= "mlrs" then G.vehRecoil(e.id, e.g, e.w) end   -- 火箭炮没有炮管后坐
      return
    end
    local k, brake = gunInfo(e)
    local arty = e.f == "arty"
    local mine = G.drive ~= nil and G.drive.id ~= nil and G.drive.id == e.id
    local close = dd < 40
    local sight = mine and G.drive.sight == true
    local pk = VL.perfK()
    local look = lookCF(M, dir)
    local dk = G.dayK and G.dayK() or 0
    -- L10 光（自己开的炮、天黑才投影子）；白天最多亮 1.5 倍（同榴弹、殉爆的大灯：白天再乘 2.5 一大片过曝）
    flash(M + dir * 5 * k, RGB(255, 178, 96), math.min(140, 80 * k), 13, 0.16, { shadow = mine and dk < 0.5, day = VL.DAY_MUL_BIG })
    -- 自己开的炮（第三人称、车外）、离镜头 60 格内别人开的炮：画面泛一层暖光（宣传图那样，11-29）
    if (mine and not sight and not (G.interiorOn and G.interiorOn())) or (not mine and dd < 60) then G.gunPulse(mine and 1 or (1 - dd / 60) * 0.6) end
    if tl == 4 and dk < 0.5 then VL.emit("mFlash", k, CFrame.new(M), 1) end   -- 很远：夜里只闪一下（白天不画）
    if tl <= 3 then   -- L1 白闪、L2 火球（白热的芯 + 大火球 + 往前错开的三团）
      VL.emit("mFlash", k, CFrame.new(M), 1)
      VL.emit("mFlash", k, CFrame.new(M + dir * 4 * k), 1)
      VL.emit("mHalo", k, CFrame.new(M + dir * 8 * k), 1)   -- 一大圈光晕（宣传图那样，11-29）
      VL.emit("mJet", k, lookCF(M + dir * 2 * k, dir), (tl == 1) and 3 or 2)   -- 顺着炮管冲出去的白热火舌
      VL.emit("mHeart", k, lookCF(M + dir * 5 * k, dir), (tl == 1) and 2 or 1)
      VL.emit("mBall", k, lookCF(M + dir * 7 * k, dir), (tl == 1 and 8) or (tl == 2 and 5) or 4)
      if tl <= 2 then
        local bu = UP - dir * dir:Dot(UP)
        bu = (bu.Magnitude > 1e-3) and bu.Unit or V(1, 0, 0)
        local br = dir:Cross(bu)
        for i, dz in ipairs({ 6, 12, 18 }) do
          local j = (math.random() - 0.5) * 2 * k
          local q = M + dir * dz * k + br * j + bu * ((math.random() - 0.3) * 1.5 * k)
          VL.emit("mLobe", k, lookCF(q, dir), (tl == 1) and 3 or 2)
        end
      end
    end
    if tl <= 2 then
      local nk = close and 0.6 or 1
      local vC = (close and "C") or (sight and "S") or nil
      VL.emit("mTongue", k, look, 2)
      if brake then   -- L4 制退器往两边横喷（稍往后）：绕炮管自己的「上」转 ±95°（原来绕世界的竖轴：自行火炮仰 45° 时喷流往前上方去了）
        local bu = UP - dir * dir:Dot(UP)   -- 炮管的上：竖直方向去掉顺着炮管的那一份（炮口朝天时随便取一个）
        bu = (bu.Magnitude > 1e-3) and bu.Unit or V(1, 0, 0)
        for sx = -1, 1, 2 do
          VL.emit("mBrake", k, lookCF(M - dir * 0.3, CFrame.fromAxisAngle(bu, sx * math.rad(95)) * dir), 2)
        end
      end
      VL.emit("mSpark", 1, look, ((tl == 1) and 20 or 6) * pk)
      if tl == 1 and dd < 300 then VL.emit("mShock", k, lookCF(M + dir * 2 * k, dir), 1) end
      -- 烟：近处推进剂烟 14、烟团 6（自行火炮多三成，贴脸少四成）；中距离（1100 格内，整炮 ≤ 45 颗）5 / 2
      local sK = (arty and 1.3 or 1) * pk * nk
      VL.emit("mTrail", k, look, ((tl == 1) and 14 or 4) * sK, vC)
      VL.emit("mHang", k, lookCF(M + dir * 2 * k, dir), ((tl == 1) and 6 or 2) * sK, vC)
      VL.emit("mSoot", k, lookCF(M + dir * 9 * k, dir), ((tl == 1) and 5 or 2) * sK, vC)
      muzzleDust(M, dir, k, brake and tl == 1, tl, close, sight, ((tl == 1) and 1 or 0.4) * pk)
    elseif tl == 3 then
      VL.emit("mHang", k, look, 2)
      muzzleDust(M, dir, k, false, tl, false, false, pk)
    end
    -- L11 声音（tankGunSnd）：炸裂 + 本体 + 低频冲击 + 回声，远了换成一记闷响；自己在车里 / 炮长镜里是车内的；车体后坐、离得近震屏
    tankGunSnd(M, dd, k, mine and (sight or (G.interiorOn ~= nil and G.interiorOn() == true)))
    if G.vehRecoil and e.id then G.vehRecoil(e.id, e.g, e.w) end
    if dd < 200 then G.shake(0.38 * (1 - dd / 200)) end
  end
  G.vfire = vfire   -- 测试用

  -- 跳弹（用户：跳弹也做出来）：服务器判了打得太斜、弹头滑开——迸一串火星（顺着跳出去的方向拉成一溜）、一点白烟、「当」一声 + 尖啸飞走；
  --   飞着的曳光改走跳出去的方向（服务器给新的位置和速度）
  VL.def("ricSpark", function()
    return { tex = TX.GLOW, life = { 0.25, 0.7 }, spd = { 50, 110 }, dir = NID.Front, spread = 16, acc = V(0, -50, 0), drag = 0.5,
      size = nseq(0, 0.55, 1, 0.2), tr = nseq(0, 0, 1, 0.3), col = cseq(RGB(255, 236, 180), RGB(255, 170, 80)), le = 1, li = 0, bright = 4,
      vp = true, sq = nseq(0, 2.2, 1, 1), prio = 3 }
  end, true)
  VL.def("ricSpark2", function()
    return { tex = TX.GLOW, life = { 0.2, 0.5 }, spd = { 15, 45 }, dir = NID.Front, spread = 70, acc = V(0, -60, 0), drag = 0.5,
      size = nseq(0, 0.4, 1, 0.15), tr = nseq(0, 0, 1, 0.3), col = cseq(RGB(255, 200, 120), RGB(255, 150, 70)), le = 1, li = 0, bright = 3,
      vp = true, sq = nseq(0, 2, 1, 1), prio = 3 }
  end, true)
  VL.def("ricSmoke", function()
    return { tex = TX.SMOKE, life = { 0.8, 1.6 }, spd = { 3, 9 }, dir = NID.Front, spread = 50, drag = 2, wind = true, rot = 30,
      size = nseq(0, 1.2, 1, 5), tr = nseq(0, 0.45, 1, 1), col = cseq(RGB(200, 196, 190)), prio = 2 }
  end, true)
  VL.def("ricGlint", function()
    return { tex = TX.GLOW, life = { 0.1, 0.13 }, spd = { 0, 0 }, size = nseq(0, 1.6, 1, 3.5), tr = nseq(0, 0, 1, 1),
      col = cseq(RGB(255, 246, 220), RGB(255, 214, 150)), le = 1, li = 0, bright = 6, z = 2, prio = 1 }
  end, true)
  G.ricochetCount = 0   -- 测试用
  local function shellRicochet(e)
    if typeof(e.p) ~= "Vector3" then return end
    G.ricochetCount += 1
    local out = (typeof(e.v) == "Vector3" and e.v.Magnitude > 0.1) and e.v.Unit or UP
    local n = (typeof(e.n) == "Vector3") and e.n or out
    local tl = VL.lod(e.p)
    if tl <= 3 then
      local cf = lookCF(e.p, out)
      VL.emit("ricGlint", 1, CFrame.new(e.p + n * 0.3), 1)
      VL.emit("ricSpark", 1, cf, (tl == 1) and 40 or 16)
      if tl <= 2 then
        VL.emit("ricSpark2", 1, cf, 18)
        VL.emit("ricSmoke", 1, cf, 6)
      end
    end
    flash(e.p, RGB(255, 220, 160), 20, 6, 0.15)
    G.sfx("shellRic", e.p, { must = true, rmax = 700 })
    local s = e.id and flying[e.id]
    if s and typeof(e.v) == "Vector3" then s.p, s.v = e.p, e.v end
  end

  -- 烟幕弹：从每根发射筒飞出去（小抛物线），0.9 秒后落地起一大团烟（持续 life 秒）
  local smokeLaunch
  do
  local smokeN = 0
  smokeLaunch = function(e)
    for _, it in ipairs(e.list or {}) do
      local a, b = it.a, it.b
      local T0 = 0.9
      local v = (b - a) / T0 - GRAV * 0.5 * T0
      smokeN += 1
      local body = part(CYL, V(0.7, 0.32, 0.32), CFrame.new(a), RGB(70, 80, 64), Enum.Material.Metal, 0)
      flying["sm" .. smokeN] = { body = body, p = a, v = v, g = true, gs = 1, t = 0, kind = "smoke", trailT = 0, life = T0 }
    end
    if not (G.mixPlay and G.mixPlay("smokeShot", e.list and e.list[1] and e.list[1].a)) then G.playSound("rocket", e.list and e.list[1] and e.list[1].a or nil, 2.4) end
  end
  end
  -- 烟幕挡热像（12-02 晚，测试员对照战雷、用户转来：「热像：烟幕挡不住」——热像里车是一层高亮，粒子挡不住它）：
  --   记下每团烟（位置、半径、什么时候散），开着热像时（镜头下面有热像的高亮）在烟团中间放一个不透明的灰球——高亮按深度被它挡住，
  --   跟服务器 G.smokeBlocks 同一个大小（长到 2.5 秒才满、最后 6 秒慢慢变小）；关了热像就收掉，平时看不见
  local smokeList = {}
  local smokeOcc = {}   -- [烟团] = 球
  local function smokeR(sm, t)
    if t >= sm.t1 or t < sm.t0 then return 0 end
    return sm.r * math.clamp((t - sm.t0) / 2.5, 0.25, 1) * (0.4 + 0.6 * math.clamp((sm.t1 - t) / 6, 0, 1))
  end
  VL.onStep(function(_, now)
    if #smokeList == 0 then return end
    local cm = workspace.CurrentCamera
    local thermal = false
    if cm then
      for _, h in ipairs(cm:GetChildren()) do
        if h:IsA("Highlight") and h.Enabled and h.FillTransparency < 0.5 then thermal = true break end
      end
    end
    for i = #smokeList, 1, -1 do
      local sm = smokeList[i]
      local r = smokeR(sm, now)
      local o = smokeOcc[sm]
      if now >= sm.t1 then
        if o then o:Destroy() smokeOcc[sm] = nil end
        table.remove(smokeList, i)
      elseif thermal and r > 0 then
        if not o then
          o = part(BALL, V(1, 1, 1), CFrame.new(sm.p), RGB(150, 150, 150), Enum.Material.SmoothPlastic, 0)
          o.Name = "SmokeIrOcc"
          smokeOcc[sm] = o
        end
        local dd = r * 2 * 0.75
        if math.abs(o.Size.X - dd) > 0.5 then o.Size = V(dd, dd, dd) end
      elseif o then
        o:Destroy()
        smokeOcc[sm] = nil
      end
    end
  end)
  -- 线段 a→b 穿不穿过一团烟（同服务器 Armor.lua G.smokeBlocks 一样的大小）：远处车辆那一层（FarSee）按它藏——
  --   12-06 夜用户「为什么开镜能看穿障碍物后的载具」：远处的车是界面层上的替身，画在所有东西上面，烟幕里的车原来照样看得见
  function G.smokeBlocksC(a, b)
    if #smokeList == 0 then return false end
    local t = os.clock()
    local ab = b - a
    local L2 = ab:Dot(ab)
    for _, sm in ipairs(smokeList) do
      local r = smokeR(sm, t)
      if r > 0 then
        local k = (L2 > 0) and math.clamp((sm.p - a):Dot(ab) / L2, 0, 1) or 0
        if (a + ab * k - sm.p).Magnitude < r * 0.85 then return true end
      end
    end
    return false
  end
  function G.smokeAddC(p, r, life)   -- 发动机烟幕一团团（ArmorFx essPuff，服务器同 Armor.lua ESS：半径 9、30 秒）
    local t0 = os.clock()
    table.insert(smokeList, { p = p, r = r, t0 = t0, t1 = t0 + life })
  end
  local function smokeCloud(e)
    if typeof(e.p) == "Vector3" then
      local t0 = os.clock()
      table.insert(smokeList, { p = e.p, r = e.r or 20, t0 = t0, t1 = t0 + (e.life or 30) })
    end
    local holder = part(nil, V(0.2, 0.2, 0.2), CFrame.new(e.p), RGB(0, 0, 0), Enum.Material.SmoothPlastic, 1)
    local life = e.life or 30
    for i = 1, 2 do
      local pe = Instance.new("ParticleEmitter")
      pe.Texture = SMOKE_TEX
      pe.Rate = (i == 1) and 8 or 4
      pe.Lifetime = NumberRange.new(6, 10)
      pe.Speed = NumberRange.new(1, 4)
      pe.SpreadAngle = Vector2.new(180, 180)
      pe.Acceleration = V(0, 0.6, 0)
      pe.Drag = 1.2
      pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 8), NumberSequenceKeypoint.new(0.3, (e.r or 20) * 1.1), NumberSequenceKeypoint.new(1, (e.r or 20) * 1.5) })
      pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(0.7, 0.35), NumberSequenceKeypoint.new(1, 1) })
      pe.Color = ColorSequence.new((i == 1) and RGB(226, 228, 226) or RGB(190, 194, 192))
      pe.LightInfluence = 0.8
      pe.Parent = holder
      pe:Emit(18)
      task.delay(math.max(1, life - 8), function() pe.Rate = 0 end)
    end
    if not (G.mixPlay and G.mixPlay("smokePop", e.p)) then G.playSound("splash", e.p, 1.6) end
    if G.pipSmoke then G.pipSmoke(e.p, e.r or 20, life + 6) end   -- 瞄准镜画中画里补几团灰球（不然开镜能看穿烟）
    Debris:AddItem(holder, life + 12)
  end

  -- 垂发：舱口一团火光、往上翻的一大团白烟（防空导弹的小一点）
  local function vls(e)
    local s = e.sam and 0.7 or 1
    -- 船上掀开那一格垂发的舱盖 / 发射箱箱口崩盖子、箱尾喷气（ShipView.lua）
    local v = e.id and G.viewById and G.viewById(e.id)
    if v and v.ext and v.ext.launch then G.try_(v.ext.launch, v, e) end
    local fl = part(BALL, V(3, 3, 3) * s, CFrame.new(e.p), RGB(255, 214, 140), Enum.Material.Neon, 0)
    tween(fl, 0.3, { Size = V(9, 9, 9) * s, Transparency = 1 })
    Debris:AddItem(fl, 0.35)
    flash(e.p + V(0, 3, 0), RGB(255, 196, 120), 50 * s, 8, 0.5)
    VL.emit("vlsCloud", s, CFrame.new(e.p + V(0, 2 * s, 0)), 9)   -- 往上翻的一大团白烟（12-11：柔边烟团，原来六颗实心白球）
    if not (G.mixPlay and G.mixPlay("vls", e.p)) then G.playSound("rocket", e.p, 0.9) end
    local d = (e.p - cam.CFrame.Position).Magnitude
    if d < 200 then G.shake(0.25 * (1 - d / 200)) end
  end

  -- 炮弹：落地前一秒多传来呼啸声
  local function shell(e)
    local t = e.t or 3
    task.delay(math.max(0, t - 1.3), function() if not (G.mixPlay and G.mixPlay("incoming", e.p)) then G.playSound("rocket", e.p, 0.6) end end)
  end

  ---------------------------------------------------------------- 被标记的敌人

  local spots
  do
  local spotMarks = {}
  -- 被标记的敌人（用户 11-27「如果发现了敌载具可以进行全队标记 你仿照战雷就行」）：服务器每半秒发一次位置——
  --   车 / 飞机的红菱形按服务器给的实体编号挂在那辆车上（跟着它走，不再半秒一跳一跳）；远处也画（原来 2500 格外就不画了）；
  --   人照旧摆在那个位置上
  local spotGui = Instance.new("Folder")
  spotGui.Name = "SpotMarks"
  spotGui.Parent = me:WaitForChild("PlayerGui")
  -- 被标记的那辆车挂红菱形的零件：客户端这辆车的视图（View.lua）上挂血条的锚点 / 模型里的零件；没有视图就用服务器复制过来的实体根零件
  local function hostFor(id)
    local v = id and G.viewById and G.viewById(id)
    if v then
      local a = v.anchor or (v.model and (v.model.PrimaryPart or v.model:FindFirstChildWhichIsA("BasePart", true)))
      if a then return a, v.model end
    end
    local ents = id and workspace:FindFirstChild("Ents")
    if ents then
      for _, m in ipairs(ents:GetChildren()) do
        if m:GetAttribute("EntId") == id and m.PrimaryPart then return m.PrimaryPart, m end
      end
    end
    return nil
  end
  spots = function(list, ids)
    for _, m in ipairs(spotMarks) do m:Destroy() end
    spotMarks = {}
    local camP = workspace.CurrentCamera and workspace.CurrentCamera.CFrame.Position
    for i, p in ipairs(list or {}) do
      local bb = Instance.new("BillboardGui")
      bb.Size = UDim2.fromOffset(40, 34)
      bb.AlwaysOnTop = true
      bb.MaxDistance = 1e5
      local root, host = hostFor(ids and ids[i] or nil)
      if root then
        local ok, _, size = pcall(function() return host:GetBoundingBox() end)
        local h = (ok and size) and size.Y or 8
        bb.Adornee = root
        bb.StudsOffsetWorldSpace = V(0, h * 0.6 + 3, 0)
        bb.Parent = spotGui
        table.insert(spotMarks, bb)
      else
        local a = part(nil, V(0.2, 0.2, 0.2), CFrame.new(p + V(0, 6, 0)), RGB(0, 0, 0), Enum.Material.SmoothPlastic, 1)
        bb.Parent = a
        table.insert(spotMarks, a)
      end
      -- 战雷那样（用户 12-01「头顶标记也和战雷对齐」）：被发现的敌人头顶一个红色的兵种图标（WtIcons.lua：轻坦 / 中坦 / 防空车 / 飞机……），
      --   下面写多远；人（没有兵种）还是红菱形
      -- 兵种按服务器实体（workspace.Ents 里带 Model 属性的那个；客户端的外观模型没有这个属性）
      local em = nil
      local ents = ids and ids[i] and workspace:FindFirstChild("Ents")
      if ents then
        for _, m in ipairs(ents:GetChildren()) do
          if m:GetAttribute("EntId") == ids[i] then em = m break end
        end
      end
      local cls = em and G.unitClass and G.unitClass(em) or nil
      if cls and cls ~= "inf" and G.unitGlyph then
        local gl = G.unitGlyph(bb, cls, 20, RGB(255, 60, 50), "SpotGlyph")
        gl.AnchorPoint = Vector2.new(0.5, 0)
        gl.Position = UDim2.new(0.5, 0, 0, 0)
      else
        local l = Instance.new("TextLabel")
        l.Size = UDim2.fromOffset(16, 16)
        l.Position = UDim2.new(0.5, -8, 0, 2)
        l.BackgroundTransparency = 1
        l.Text = "◆"
        l.TextScaled = true
        l.TextColor3 = RGB(255, 60, 50)
        l.TextStrokeTransparency = 0.5
        l.Parent = bb
      end
      if camP then
        local dl = Instance.new("TextLabel")
        dl.Name = "SpotDist"
        dl.Size = UDim2.new(1, 0, 0, 12)
        dl.Position = UDim2.new(0, 0, 0, 21)
        dl.BackgroundTransparency = 1
        dl.Font = Enum.Font.RobotoMono
        dl.TextSize = 11
        dl.TextColor3 = RGB(255, 110, 100)
        dl.TextStrokeTransparency = 0.4
        local m = (((root and root.Position) or p) - camP).Magnitude / 2.8
        dl.Text = (m >= 1000) and string.format("%.1f km", m / 1000) or string.format("%d m", math.floor(m + 0.5))
        dl.Parent = bb
      end
    end
    if G.mapSpots then G.mapSpots(list) end
  end
  end

  ---------------------------------------------------------------- 服务器发来的特效

  -- 子弹擦身（用户：感受不到激烈对抗）：敌人的枪弹从离头 7 格以内飞过——嗖的一声，屏幕边缘发暗、微微模糊（压制，Hud.lua G.suppress），越近越重
  local function nearMiss(e)
    if typeof(e.a) ~= "Vector3" or typeof(e.b) ~= "Vector3" then return end
    if e.t and e.t == me:GetAttribute("Side") then return end   -- 自己人的
    local ch = me.Character
    local head = ch and ch:FindFirstChild("Head")
    if not head then return end
    local p = head.Position
    local ab = e.b - e.a
    local L2 = ab:Dot(ab)
    if L2 < 4 then return end
    local u = math.clamp((p - e.a):Dot(ab) / L2, 0, 1)
    if u < 0.04 then return end   -- 枪口就在身边（贴脸开枪的不算擦身）
    local q = e.a + ab * u
    local d = (q - p).Magnitude
    if d > 7 then return end
    local function crack()
      if G.sfx then G.sfx("whiz", q, { vol = 1.15 - d / 9, rmax = 60 }) end
      if G.suppress then G.suppress(math.clamp(1 - d / 7, 0.2, 1) * 0.32) end
    end
    -- 车上机枪的弹在飞（12-06 夜）：子弹飞到耳边那一刻才响（原来开枪那一刻就响，几百米外打过来的也是）
    local m = e.fly and MG762.bal.MG[e.m or ""]
    if m then
      local tp = MG762.bal.mgTof(m, (q - e.a).Magnitude / MG762.bal.S)
      if tp > 0.03 then task.delay(tp, crack) return end
    end
    crack()
  end
  -- 车上机枪（12-06 夜，服务器 Weapons.lua G.mgShot 改成子弹真的在飞、飞到才判）：服务器开火那一刻不知道打在哪，只发出膛点、方向、弹种——
  --   这里照同一条弧线（Ballistics.mgArc：初速、阻力、重力）在自己这边的世界里打射线算落点、飞行时间、打在什么上面（车按真外形：WtTank 的 G.rayThrough），
  --   开火的那辆车（vid）自己的命中盒和模型不算。离镜头很远、整条弹道也没从镜头旁边过的不算（同 gunFx 的「不画」）：省射线
  RT.mgP = RaycastParams.new()
  RT.mgP.FilterType = Enum.RaycastFilterType.Exclude
  function RT.mgResolve(e)
    local A = MG762.bal
    local m = A.MG[e.m or ""] or A.MG.coax
    local a, u = e.a, e.u
    if typeof(a) ~= "Vector3" or typeof(u) ~= "Vector3" or u.Magnitude < 0.5 then return false end
    u = u.Unit
    local cm = workspace.CurrentCamera
    local c = cm and cm.CFrame.Position or a
    if (a - c).Magnitude > 900 then
      local Lm = m.maxM * A.S
      local sA = math.clamp((c - a):Dot(u), 0, Lm)
      local tA = A.mgTof(m, sA / A.S)
      if (a + u * sA - Vector3.new(0, 0.5 * A.G * tA * tA, 0) - c).Magnitude > 300 then return false end
    end
    local ex = { FXF }
    local v = e.vid and G.viewById and G.viewById(e.vid)
    if v then
      if v.em then ex[#ex + 1] = v.em end
      if v.model then ex[#ex + 1] = v.model end
    end
    if G.boundsFolder and G.boundsFolder.Parent then ex[#ex + 1] = G.boundsFolder end
    RT.mgP.FilterDescendantsInstances = ex
    local res, tf, endP = A.mgArc(a, u, m, function(o, d)
      local r = G.rayThrough and G.rayThrough(o, d, RT.mgP, ex) or workspace:Raycast(o, d, RT.mgP)
      if not r and G.rayFar then r = G.rayFar(o, d, RT.mgP) end
      return r
    end)
    e.b = res and res.Position or endP
    e.tf = tf
    e.h = (res and res.Instance) and HitSurf.of(res.Instance, res.Material) or nil
    return true
  end

  function G.onFx(list)
    -- 同一批里同一处的几个 c = "wreck"（老式判毁：Ents.lua 发一个、Armor.lua / Air.lua 的 onDeath 又发一个）：只画最大的那个
    local wl = nil
    for _, e in ipairs(list) do
      if type(e) == "table" and e.k == "boom" and e.c == "wreck" and typeof(e.p) == "Vector3" then
        wl = wl or {}
        wl[#wl + 1] = e
      end
    end
    if wl and #wl > 1 then
      for i, a in ipairs(wl) do
        for j, b in ipairs(wl) do
          if i ~= j and (a.p - b.p).Magnitude < 15 and ((b.s or 1) > (a.s or 1) or ((b.s or 1) == (a.s or 1) and j < i)) then
            a.dupW = true
            break
          end
        end
      end
    end
    for _, e in ipairs(list) do
      local k = e.k
      if k == "gun" then
        if e.mi and e.id then   -- 舰艇的近防炮：那一座转向目标（ShipView.lua）
          local v = G.viewById and G.viewById(e.id)
          if v and v.ext and v.ext.ciws then G.try_(v.ext.ciws, v, e.mi, e.b) end
        end
        if e.ent then   -- 机器人开的枪：小兵后坐、枪口焰，曳光从它的枪口出来（Soldier.lua）
          if G.vehRecoil then G.vehRecoil(e.ent) end
          local mz = G.botMuzzle and G.botMuzzle(e.ent)
          if mz and (mz - e.a).Magnitude < 8 then e.a = mz end
        end
        if e.by ~= me.UserId then
          -- 车上机枪（fly：子弹在飞）：落点自己算；离得太远、弹道也不从旁边过的只放声音、雷达闪
          local seen = true
          if e.fly then
            local okR, r = pcall(RT.mgResolve, e)
            seen = okR and r == true
          end
          if seen then nearMiss(e) end
          -- 车上、工事上的机枪（服务器 botShot 带 s = VehDefs 的 snd）：连发循环 / 单发连放（G.gunSnd），放了就不再放原来那一声
          local snd = e.s and not e.pel and typeof(e.a) == "Vector3" and G.gunSnd(nil, e.s, e.a) or nil
          if seen and typeof(e.b) == "Vector3" then
            G.gunFx(e.w, e.a, e.b, false, e.h, e.q, e.pel, snd, e.s,
              (typeof(e.u) == "Vector3" and type(e.tf) == "number" and MG762.bal.MG[e.m or ""]) and { u = e.u, tf = e.tf, m = MG762.bal.MG[e.m], nt = e.nt == true } or nil)
          end
          if G.radarShot then G.radarShot(e.a, e.t, e.q) end   -- 雷达：敌人开枪的地方闪一下（Hud.lua）
        end
      elseif k == "boom" then
        if not e.dupW then boom(e.p, e.s, e.c, e.h, e.d, e.am, e.r) end   -- r：真的爆炸半径（12-01，画的大小按它）
      elseif k == "tree" or k == "treeReset" then   -- 钢城的树倒了 / 新一局立回去（服务器 Trees.lua；Scenery.lua 画）
        if G.onTreeFx then G.onTreeFx(e) end
      elseif k == "gimp" then kineticHit(e.p, e.n, e.d, e.h, e.s)   -- 穿甲弹打在地上（Ents.lua）
      elseif k == "spark" then   -- 炮弹、航炮直接打在车、船、飞机上：钢甲上一大团火花（Ents.lua）
        if typeof(e.p) == "Vector3" then
          local n = (typeof(e.n) == "Vector3" and e.n.Magnitude > 0.5) and e.n.Unit or V(0, 1, 0)
          impact(e.p, -n, e.h or "a", (e.s or 1) * 1.6, n)
          if (e.s or 1) >= 1.5 then hotSparks(e.p, n, e.s) end   -- 炮弹打在钢甲上：再迸一大把亮的火星（12-03 起分三拍）
        end
      elseif k == "shot" then
        newShot(e)
        local fs = flying[e.id]
        if fs then fs.by = e.by end   -- 谁打的（飞机的吊舱页面算自己投的弹的 TTI）
      elseif k == "nukeIgn" then   -- 核导弹助推器点火（服务器 Nuke.lua）
        local fs = flying[e.id]
        if fs then
          fs.lit = true
          if fs.glow then addRoar(fs, fs.glow, e.p, 1.6) end
        end
        if G.nukeEvent then (G.try_ or pcall)(G.nukeEvent, e) end
      elseif k == "nukePath" then   -- 核导弹点火后的弹道（按同一条曲线算，不用校正）
        local fs = flying[e.id]
        if fs and typeof(e.a) == "Vector3" and typeof(e.d) == "Vector3" then
          fs.path, fs.pathT0, fs.pathTf, fs.lit = { e.a, e.b, e.c, e.d }, os.clock(), e.tf or 5, true
        end
      elseif k == "rkPath" then   -- 火箭炮的火箭弹（M270 的 GMLRS，12-11 第七十五包）：照服务器同一条弧线画（VehDefs.rocketAt），不用校正；落地前 1.3 秒落点那里一声呼啸
        local fs = flying[e.id]
        local tf = tonumber(e.tf) or 5
        if fs and typeof(e.a) == "Vector3" and typeof(e.d) == "Vector3" then
          local xb = tonumber(e.xb) or 0.3
          fs.path, fs.pathT0, fs.pathTf, fs.pathB, fs.pathTb = { e.a, e.b, e.c, e.d }, os.clock(), tf, xb, tf * xb
        end
        if typeof(e.d) == "Vector3" then
          local at = e.d
          task.delay(math.max(0, tf - 1.3), function() if not (G.mixPlay and G.mixPlay("incoming", at)) then G.playSound("rocket", at, 0.6) end end)
        end
      elseif k == "nuke" or k == "nukeWarn" or k == "nukeDive" or k == "nukeBomber" then
        if G.nukeEvent then (G.try_ or pcall)(G.nukeEvent, e) end
      elseif k == "shotEnd" then endShot(e.id)
      elseif k == "shotFix" then fixShot(e)
      elseif k == "shotIgn" then   -- 抛射的弹点火了：喷火、拖烟，发动机的时间从这里算
        local s = flying[e.id]
        if s then ejIgnite(s) end
      elseif k == "dazzle" then   -- 光电对抗干扰了来袭的弹（服务器 Kit.lua）：「窗帘-1」的干扰灯闪一下更亮（光晕放大、往前的光加强，0.8 秒回去）
        local v = G.viewById and G.viewById(e.id)
        local mdl = v and v.model
        if mdl then
          for _, x in ipairs(mdl:GetDescendants()) do
            if x.Name == "ShtoraHalo" and x.Enabled then
              x.Size = NumberSequence.new(3.4)
              task.delay(0.8, function() if x.Parent then x.Size = NumberSequence.new(1.9) end end)
            elseif x.Name == "ShtoraLight" and x.Enabled then
              x.Brightness, x.Range = 4, 30
              task.delay(0.8, function() if x.Parent then x.Brightness, x.Range = 1.6, 18 end end)
            end
          end
        end
      elseif k == "shotAct" then   -- 主动雷达弹导引头开机（服务器 Air.lua arhStep）：雷达屏上数据链虚线变实线
        local fs = flying[e.id]
        if fs then fs.act, fs.lost = true, false end
      elseif k == "shotLsr" then   -- 激光弹的状态（服务器 Air.lua lsrSet）：iog 惯性飞向 p / trk 跟着光斑 / lost 丢了（平显、吊舱页面上那一行）
        local fs = flying[e.id]
        if fs then
          fs.lsr, fs.lsrP = e.m, (typeof(e.p) == "Vector3") and e.p or fs.lsrP
        else   -- 弹还没传到本机（发射那一下两条消息前后脚）：先记着，弹一出现就补上
          RT.lsrWait = RT.lsrWait or {}
          for id2, w2 in pairs(RT.lsrWait) do if os.clock() - w2.t > 5 then RT.lsrWait[id2] = nil end end
          RT.lsrWait[e.id] = { m = e.m, p = e.p, t = os.clock() }
        end
      elseif k == "flares" then
        flares(e)
        if G.flyOnFlares then G.flyOnFlares(e) end   -- 我的红外导引头正咬着它：看会不会被诱弹拉走（Fly.lua）
      elseif k == "eject" then eject(e)
      elseif k == "shell" then shell(e)
      elseif k == "splash" then splash(e.p)
      elseif k == "mortarFire" then G.playSound("mortar", e.p)
      elseif k == "heal" then
        local r = part(CYL, V(0.3, 4, 4), CFrame.new(e.p - V(0, 2.5, 0)) * CFrame.Angles(0, 0, math.pi / 2), RGB(90, 255, 120), Enum.Material.Neon, 0.3)
        tween(r, 0.8, { Size = V(0.3, 28, 28), Transparency = 1 })
        Debris:AddItem(r, 0.85)
        G.playSound("heal", e.p)
      elseif k == "repair" then
        local sp = part(BALL, V(0.6, 0.6, 0.6), CFrame.new(e.p + V(math.random() - 0.5, 2, math.random() - 0.5) * 3), RGB(255, 220, 120), Enum.Material.Neon, 0)
        tween(sp, 0.3, { Size = V(0.1, 0.1, 0.1), Transparency = 1 })
        Debris:AddItem(sp, 0.35)
      elseif k == "capture" then G.playSound("capture")
      elseif k == "spots" then spots(e.list, e.ids)
      elseif k == "ramp" then G.playSound("splash")
      elseif k == "vfire" then vfire(e)
      elseif k == "ricochet" then shellRicochet(e)
      elseif k == "vls" then vls(e)
      elseif k == "smokeLaunch" then smokeLaunch(e)
      elseif k == "smokeCloud" then smokeCloud(e)
      elseif k == "tankDrop" then tankDrop(e)
      elseif G.fxExtra and G.fxExtra[k] then G.fxExtra[k](e)   -- 别的模块登记的（战术平板的空投、空袭：TacPad.lua）
      end
    end
  end

  -- 预建（审查 12：层第一次用到才现建，第一炮、第一次扫射一帧里新建十几个发射器会顿一下）：进局时把开炮（口径系数 k≈1）、
  --   榴弹（S = 1）、穿甲弹打地、机枪打地常用的那几层排进 VfxLib，一帧建 4 个（几十帧建完；殉爆那几层 WreckFx.lua 自己排）。
  --   按地面分的层按这张图的地面代号排；11-27 复核：原来只按 Fx 初始化那一刻的图排——地图是进服以后才投出来的（雪山、沙海），
  --   那张图的地面（雪 i、冰 j、沙 n）那几层没预建，第一炮、第一发还是现建：换图（G.onMap）时把新地面的补排上
  do
    local warmed = {}   -- 哪些地面代号排过了
    local function mapCodes()
      local codes = { "d", "v", "r" }
      if MapM.DESERT then codes[#codes + 1] = "n" end
      if MapM.NAME == "snow" then codes[#codes + 1] = "i" codes[#codes + 1] = "j" end
      return codes
    end
    local list = {}
    local function add(name, s, var, n) list[#list + 1] = { name, s, var, n } end
    add("mFlash", 1, nil, 2)   -- 炮口、炮口前各一颗：两处
    add("mHeart", 1)
    add("mLobe", 1, nil, 3)   -- 往前错开的三团：三处
    add("mBrake", 1, nil, 2)   -- 制退器左右：两处
    for _, nm in ipairs({ "mBall", "mTongue", "mShock", "mSpark", "eBall", "eGrey", "eSpark", "eSparkA", "eIce", "eMetal", "eJet", "eShock",
      "acFlash", "acCore", "acSpark", "mzR", "mzH", "mzA", "mzAc", "hsSpark", "hsRing", "hsLong", "hsPuff", "hsSpurt", "kSpark", "kIce", "Imp_mist", "Imp_ripple",
      "splash" }) do add(nm, 1) end
    add("hsFlash", 2.1)   -- 坦克炮弹打在钢甲上（大小按口径 2.1）
    add("kFlash", 2.1)    -- 穿甲弹打在硬地上
    for _, v in ipairs({ false, "C", "S" }) do
      add("mTrail", 1, v or nil)
      add("mHang", 1, v or nil)
      add("mSoot", 1, v or nil)
    end
    -- 子弹打在墙上（Imp_wall 那几层）：常见的水泥、白墙、砖、木头，大口径
    for _, c in ipairs({ "c", "p", "b", "o", "k", "s" }) do
      add("Imp_wall", 1, c)
      add("Imp_wallChips", 1, c)
    end
    for _, c in ipairs({ "cL", "pL", "bL" }) do add("Imp_wall", 1, c) end
    for _, c in ipairs({ "c", "p", "b" }) do add("Imp_wallHaze", 1, c) end
    add("Imp_glass", 1)
    add("eFlash", 1)
    add("eFlash", 1, "H")
    -- 125 毫米榴弹（最常见：r 9.6，S = BX.SSH）、坦克破甲弹（r 6）那几档；12-01 起画的大小按爆炸半径（见 boom 前面的 BX），
    --   白热的芯 eCore、火舌 eTongue 是新加的层；落地的火一炸在三处喷（主团 + 边上两团），建三处
    local SSH = BX.SSH
    add("eFlash", SSH)
    add("eFlash", 0.4 * 6, "H")
    add("eCore", SSH)
    add("eCore", 0.4 * 6)
    add("eFrag", SSH)   -- 12-03：先迸出去的那把火星
    add("eFrag", 0.4 * 6)
    add("eTongue", SSH)
    add("eTongue", 0.4 * 6)
    add("eBall", SSH)
    add("eBurst", 1)
    add("eBurst", SSH, nil, 3)
    add("eBurst", SSH * 0.8, nil, 3)   -- 打在车上、破甲弹、多用途弹（× 0.75～0.85 都落在这一档）
    add("eSoot", SSH)
    add("eSoot", SSH, "b")
    add("eSoot", 1)
    add("eSoot", 1, "b")
    add("eAirSoot", 1)
    add("Imp_spout", 1)
    add("Imp_spout", 1, "L")
    local function perCode(c)
      if warmed[c] then return end
      warmed[c] = true
      for _, f in ipairs({ "", "C", "S" }) do
        add("gFan", 1, c .. f)
        add("gRise", 1, c .. f)
      end
      add("gFan", 1, c .. "B")
      add("gGrit", 1, c)
      add("gRing", 1, c)
      add("eCol", 1, c)
      add("eCol", 1, c .. "g")
      add("eClod", 1, c)
      add("eRing", 1, c)
      add("eCloud", 1, c)
      add("eBillow", 1, c .. "-", 3)   -- 立体烟团：一炸三四处
      add("eBillow", 1, c .. "b", 3)
      -- 125 毫米榴弹（最常见）那一档（S = SSH，11-28 夜「导弹和炮弹在地面爆炸的效果太小了」放大以后原来按 S = 1 预建的用不上，
      --   第一发现建十几个发射器——那一下卡一下）；土的喷溅一炸分三道（12-01），建三处
      local Ssh = SSH
      add("eCol", Ssh, c)
      add("eClod", Ssh, c)
      add("eSpray", 1, c)
      add("eSpray", Ssh, c, 3)
      add("eRing", Ssh, c)
      add("eCloud", Ssh, c)
      add("eCloud", Ssh * 0.6, c, 4)   -- 四周一圈
      add("eBillow", Ssh * 0.8, c .. "-", 3)
      add("eBillow", Ssh * 1.05, c .. "-", 3)
      add("acDust", 1, c)
      add("acChips", 1, c)
      for _, nm in ipairs({ "kFount", "kClod", "kRing", "kHang" }) do add(nm, 2.1, c) end
      add("kFurrow", 2.1, c, 5)   -- 擦地犁沟：一串五团，五处
      local nm = IMPNAME[c]
      if nm then
        add("Imp_" .. nm, 1)
        add("Imp_" .. nm, 1, "L")
      end
      local bits = IMPBITS[c]
      if bits then
        add("Imp_" .. bits, 1)
        add("Imp_" .. bits, 1, "L")
      end
      if c == "i" then add("eClod", 1, "iD") end
    end
    for _, c in ipairs(mapCodes()) do perCode(c) end
    add("gGrass", 1)
    VL.prewarmLater(list)
    if G.onMap then
      G.onMap(function()
        list = {}
        for _, c in ipairs(mapCodes()) do perCode(c) end
        if #list > 0 then VL.prewarmLater(list) end
      end)
    end
  end

  G.sndInsideState = function() return { k = SG.k, mode = SG.mode, out = SG.out, eq = SG.eq, master = SG.master } end   -- 测试用
  function G.stepFx(dt)
    if SG.out then   -- 车里 / 炮长镜 / 座舱（含吊舱）：车外组发闷，出来放开（0.15 秒上下过渡）
      local mode = nil
      local inner = G.interiorOn and G.interiorOn() == true
      if G.fly and (inner or G.fly.eo) then mode = "air"
      elseif inner or (G.drive and G.drive.sight) then mode = "veh" end
      if mode then SG.mode = mode end
      SG.k = SG.k + ((mode and 1 or 0) - SG.k) * math.min(1, (dt or 1 / 60) * 7)
      if math.abs(SG.k - SG.lastK) >= 0.002 then
        SG.lastK = SG.k
        local P, k = SG.IN[SG.mode], SG.k
        SG.eq.MidGain, SG.eq.HighGain = P.mid * k, P.high * k
        SG.out.Volume = 1 - (1 - P.vol) * k
      end
    end
    VL.step(dt or 1 / 60)
    stepShots(dt or 1 / 60)
    stepGuns()
    stepGunSnd()
    if #drops > 0 then stepDrops(dt or 1 / 60) end
    if #petals > 0 then stepPetals(dt or 1 / 60) end
  end
end

return Fx

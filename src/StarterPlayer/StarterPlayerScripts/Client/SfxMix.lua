--!optimize 2
-- 全面大战场（客户端）——音效的混音表（第一百零三包；用户 12-27「全面把这个游戏的特效和音效做到极致」）
--   原来导弹离架、火箭弹、诱弹、炸弹脱钩、撞车、落地、换挡、倒树、塌房、爆反、主动防护……不是 Roblox 自带的爆炸 / 风 / 咔哒叠出来的，就是同一条录音反复用。
--   这里每个名字写一张层表：{ SoundLib 的键, 速度倍数, 音量倍数, 选项 }，全是下载下来量过的真录音，每次随机挑一条、音高小幅变，连着听不重样。
--   选项：delay 晚几秒、eq / hc 均衡、rmin / rmax 传多远、near 只有这么近才放这一层、far 只有这么远才放、p 几成几率、lo 音量到这么大才放（撞得狠才有的那层）
--   · G.sfx("名字", 位置, o) 先来这里（G.mixOf）；第一层的录音没载上就返回 nil，Fx.lua 照旧放原来叠出来的，不会没声音
--   · G.playSound 的几个老名字（capture、quiet、heal……）走 G.mixPlay
--   · G.duck(多狠, 晚几秒)：自己开炮、近处爆炸时，发动机、环境声让半秒——炮声才有分量（战雷的混音也是这样）；G.duckK() 这一刻让到几成
--   · 同一个名字离得远了按声速晚到（sos），高音按距离吃掉
local SfxMix = {}

function SfxMix.init(G)
  local clamp = math.clamp
  local C = 960   -- 声速（格 / 秒；343 米 / 秒 × 2.8）
  local stat = { hit = {}, miss = {} }

  local MIX = {
    -- 界面（UiSnd.lua、各处的 uiClick）
    uiHover = { { "uiHover", 1, 1 } }, uiClick = { { "uiClick", 1, 1 } }, uiTab = { { "uiTab", 1, 1 } }, uiBack = { { "uiBack", 1, 1 } },
    uiErr = { { "uiErr", 1, 1 } }, uiOpen = { { "uiOpen", 1, 1 } }, uiOk = { { "uiOk", 1, 1 }, { "uiClick", 0.8, 0.7, { delay = 0.045 } } },
    uiBuy = { { "uiOk", 0.92, 1.1 }, { "coins", 1.05, 0.55, { delay = 0.06 } } },
    uiDeploy = { { "uiDeploy", 1, 1 }, { "relClose", 1.1, 0.35 } },
    battleStart = { { "stinger", 1, 1 }, { "farBoom", 0.9, 1.2, { delay = 0.5 } } },
    stingerEnd = { { "stinger", 0.86, 0.85 } },
    countdown = { { "uiTab", 0.72, 1.6 } },
    dry = { { "uiBack", 0.86, 1.5 }, { "uiClick", 0.8, 0.8, { delay = 0.02 } } },   -- 扣了没响 / 拨不动
    radio = { { "radioIn", 1, 1 }, { "radioHiss", 1, 0.6, { delay = 0.12 } } },     -- 队友呼叫、车组通话前的电台接通
    -- 上车：舱盖扣上、开关拨开
    mountVeh = { { "relClose", 0.88, 0.5 }, { "uiOk", 0.86, 1, { delay = 0.55 } } },
    mountAir = { { "airframe", 1.12, 0.8 }, { "uiOk", 1, 1.1, { delay = 0.3 } }, { "uiTab", 1, 1.2, { delay = 0.52 } } },
    -- 占下据点：深的一记 + 一声卡扣（不用合成的「嘀」）
    capture = { { "stinger", 1.22, 0.42 }, { "uiOk", 1.05, 1.1, { delay = 0.02 } }, { "uiOk", 1.3, 0.9, { delay = 0.16 } } },

    -- 导弹离架：点火那一下 + 呼啸走远（按声速晚到）
    msl = { sos = true, { "mslIgn", 1, 1, { rmin = 90, rmax = 5600 } }, { "rackClunk", 1, 0.9, { near = 80, rmin = 12, rmax = 200 } } },
    mslDrop = { sos = true, { "mslIgn", 1.04, 1, { rmin = 90, rmax = 5600 } } },
    -- 筒射的（反坦克导弹、单兵防空弹）：先「噗」一声抛出来，再点火
    mslTube = { sos = true, { "tubeThump", 1, 1, { rmin = 50, rmax = 2600 } }, { "rktTail", 0.96, 0.85, { delay = 0.07, rmin = 60, rmax = 3600 } },
      { "mslIgn", 1.22, 0.4, { delay = 0.09, rmin = 60, rmax = 3600 } }, { "hullBoom", 1.2, 0.4, { near = 120, rmin = 14, rmax = 260 } } },
    -- 几百公斤的大弹（爱国者、红旗、制导火箭弹）：一声拖得很长的轰鸣
    mslBig = { sos = true, { "mslBig", 1, 1, { rmin = 170, rmax = 9800 } }, { "tubeThump", 0.66, 1.2, { near = 900, rmin = 60, rmax = 1600 } },
      { "gunSub", 0.86, 0.5, { near = 700, rmin = 70, rmax = 1400 } } },
    rkt = { sos = true, { "rktPuff", 1, 1, { rmin = 50, rmax = 2600 } }, { "rktTail", 1, 1, { delay = 0.02, rmin = 60, rmax = 3400 } } },
    vls = { sos = true, { "mslIgn", 0.82, 1.3, { rmin = 110, rmax = 6500 } }, { "tubeThump", 0.7, 1, { rmin = 60, rmax = 2200 } } },
    bombRel = { { "rackClunk", 0.92, 1, { rmin = 20, rmax = 500 } }, { "airframe", 0.86, 0.5, { delay = 0.03, near = 80 } } },
    flare = { { "rktPuff", 1.45, 0.42, { hc = -3, rmin = 30, rmax = 1500 } }, { "flareHiss", 1, 1, { delay = 0.015, rmin = 34, rmax = 1700 } },
      { "flareHiss", 1.12, 0.7, { delay = 0.13, rmin = 34, rmax = 1700 } } },
    smokeShot = { { "tubeThump", 1.12, 1 }, { "tubeThump", 1.2, 0.8, { delay = 0.06 } }, { "tubeThump", 1.05, 0.9, { delay = 0.13 } }, { "rktTail", 1.35, 0.22, { delay = 0.05 } } },
    smokePop = { { "rktPuff", 0.86, 0.5, { rmin = 30, rmax = 900 } }, { "pressure", 1.05, 1, { delay = 0.05, rmin = 24, rmax = 420 } } },
    eject = { { "rktPuff", 0.8, 1.2 }, { "mslIgn", 1.3, 0.7, { delay = 0.05 } }, { "hullHit", 1.2, 0.5 } },
    incoming = { { "mslPass", 0.62, 1.5, { rmin = 60, rmax = 1400, hc = -4 } } },
    mslPass = { { "mslPass", 1, 1, { rmin = 60, rmax = 900 } } },

    -- 车体：撞、落、换挡；撞得狠的多一层「哗啦」
    vehLand = { { "bottomOut", 1, 1 }, { "hullBoom", 0.92, 0.9 }, { "hullHit", 0.8, 0.4, { lo = 0.8, delay = 0.03 } } },
    vehHit = { { "hullHit", 1, 1 }, { "hullBoom", 0.96, 0.85 }, { "hullCrash", 1, 0.75, { lo = 0.85, delay = 0.015 } } },
    gearShift = { { "gearClunk", 1, 1 } },
    turretLand = { sos = true, { "hullCrash", 0.82, 1.15, { rmin = 60, rmax = 3000 } }, { "hullBoom", 0.8, 1.5, { rmin = 60, rmax = 2400 } },
      { "rubble", 0.96, 0.7, { delay = 0.18, near = 700, rmin = 26, rmax = 700 } } },
    touchdown = { { "tyreChirp", 1, 1 }, { "tyreChirp", 1.1, 0.75, { delay = 0.085 } }, { "airframe", 1, 1, { delay = 0.045 } } },
    skidLand = { { "airframe", 0.88, 1.2 }, { "hullBoom", 1.25, 0.35 } },
    -- 自己的车挨了一发：车里听到整个壳子一响
    ownPen = { { "hullCrash", 0.92, 0.7 }, { "tankRing", 0.9, 1.3 }, { "hullBoom", 0.86, 1.2 } },
    ownRic = { { "tankRing", 1, 1.1 }, { "ricMetal", 0.9, 0.9 }, { "hullBoom", 1.05, 0.6 } },
    ownNp = { { "tankRing", 0.94, 1.2 }, { "hullHit", 1.1, 0.6 }, { "hullBoom", 0.95, 0.8 } },

    -- 弹打在钢上
    ric = { { "ricMetal", 1, 0.85 } },
    shellRic = { sos = true, { "ricMetal", 0.84, 1.4, { rmin = 60, rmax = 1400 } }, { "tankRing", 0.88, 1, { near = 400, rmin = 30, rmax = 700 } }, { "ric", 0.82, 0.7, { delay = 0.03, near = 500 } } },
    -- 爆反：装药一声脆的爆裂 + 钢板被掀开；主动防护：发射筒一响，几十毫秒后在半空炸开
    era = { sos = true, { "boomS", 1.12, 0.9, { rmin = 60, rmax = 3200 } }, { "gunCrack", 1.1, 0.8, { rmin = 40, rmax = 1600 } },
      { "hullCrash", 1.12, 0.5, { delay = 0.02, near = 700, rmin = 26, rmax = 700 } } },
    apsPop = { { "tubeThump", 1.3, 1, { rmin = 40, rmax = 1400 } }, { "rktPuff", 1.3, 0.6, { rmin = 30, rmax = 900 } } },
    apsBoom = { sos = true, { "boomS", 1.25, 0.9, { rmin = 60, rmax = 2600 } }, { "gunCrack", 1.25, 0.6, { rmin = 40, rmax = 1200 } } },

    -- 倒树、仙人掌、石头
    treeFall = { { "woodCrack", 1, 1, { rmin = 26, rmax = 700 } }, { "woodCrack", 0.82, 0.7, { delay = 0.14, rmin = 26, rmax = 700 } },
      { "leaves", 1, 1, { delay = 0.35, rmin = 22, rmax = 420 } }, { "woodLand", 0.9, 1, { delay = 1.2, rmin = 24, rmax = 600 } },
      { "hullBoom", 0.82, 0.55, { delay = 1.21, near = 260, rmin = 24, rmax = 400 } } },
    cactusCrush = { { "pulp", 1, 1 }, { "pulp", 0.86, 0.6, { delay = 0.09 } }, { "woodCrack", 1.4, 0.25, { delay = 0.02 } } },
    stoneHit = { { "stone", 1, 1 } },
    -- 房子塌：低的一记、墙和顶砸下来、碎块哗啦啦
    collapse = { sos = true, { "collapse", 0.92, 1, { rmin = 90, rmax = 5200 } }, { "hullBoom", 0.62, 1.6, { rmin = 90, rmax = 3600 } },
      { "collapse", 1, 0.7, { delay = 0.55, near = 1600, rmin = 80, rmax = 3000 } }, { "rubble", 1, 1, { delay = 0.9, near = 700, rmin = 40, rmax = 900 } } },
    splash = { { "splashS", 1, 1, { rmin = 30, rmax = 900 } } },
    brass = { { "casing", 1, 1 } },

    -- 车组、维修
    extinguish = { { "extinguish", 1, 1 }, { "pressure", 1.1, 0.5, { delay = 0.5 } } },
    fixDone = { { "fixRatchet", 1.1, 0.8 }, { "relClose", 1, 0.4, { delay = 0.55 } } },
    heal = { { "fixRatchet", 1, 1 } },
    airBrake = { { "airBrake", 1, 1 } }, groan = { { "groan", 1, 1 } }, squeal = { { "squeal", 1, 1 } },
  }
  -- G.playSound 的老名字：没给位置 / 给了位置分开（quiet：耳边的是拨开关，有位置的是副油箱脱钩）
  local PLAY = {
    quiet = { "uiTab", "bombRel" }, capture = { "capture", "capture" }, splash = { "splash", "splash" }, heal = { "heal", "heal" },
    flare = { "flare", "flare" }, eject = { "eject", "eject" }, smokeShot = { "smokeShot", "smokeShot" }, smokePop = { "smokePop", "smokePop" },
    vls = { "vls", "vls" }, incoming = { "incoming", "incoming" },
  }

  local function camPos()
    local c = workspace.CurrentCamera
    return c and c.CFrame.Position or Vector3.zero
  end

  -- 名字 → 层表（第一层的录音没载上返回 nil：Fx.lua 照旧放叠出来的）
  function G.mixOf(name, pos, o)
    local M = MIX[name]
    if not (M and G.realCut) then return nil end
    local d = pos and (pos - camPos()).Magnitude or 0
    local vol = o and o.vol or 1
    local late = M.sos and math.max(0, d - 120) / C or 0
    local air = -math.min(22, d / 130)   -- 远处的高音被空气吃掉
    local out = {}
    for i, m in ipairs(M) do
      local x = m[4]
      if not x or ((not x.near or d <= x.near) and (not x.far or d >= x.far) and (not x.lo or vol >= x.lo) and (not x.p or math.random() < x.p)) then
        local L = G.realCut(m[1], m[2], m[3])
        if L then
          if x then
            L.eq = x.eq or L.eq
            L.rmin, L.rmax = x.rmin, x.rmax
          end
          local hc = (x and x.hc or 0) + ((pos and d > 60) and air or 0)
          if hc < -0.5 then L.hc = hc end
          local dl = (x and x.delay or 0) + late
          if dl > 0 then L.delay = dl end
          out[#out + 1] = L
        elseif i == 1 then
          stat.miss[name] = (stat.miss[name] or 0) + 1
          return nil
        end
      end
    end
    if #out == 0 then return nil end
    stat.hit[name] = (stat.hit[name] or 0) + 1
    return out
  end
  function G.mixPlay(name, pos, speed)
    local P = PLAY[name]
    if not P then return false end
    if (name == "splash" and speed and speed < 0.6) or (name == "capture" and speed and speed > 1.5) then return false end   -- 放慢的落地声、加快的告警声：不是这个意思
    local nm = pos and P[2] or P[1]
    local L = G.mixOf(nm, pos, nil)
    if not L then return false end
    G.sfx(L, pos, { rmin = 30, rmax = 1600 })
    return true
  end
  G.mixHas = function(name) return MIX[name] ~= nil end
  -- 录音还没载上（刚进游戏那几秒、没下载成）：新名字退回哪个老声音
  G.mixFall = { mslBig = "msl", mslDrop = "msl", mslTube = "rkt" }
  G.mixState = function() return stat, MIX end   -- 测试用

  -- 离架声按弹挑：几百公斤的大弹、筒射的小弹（四十公斤以下、或者写了 tube）、别的照一般导弹
  function G.launchKind(aw, heavy)
    if not aw then return "msl" end
    local kg = tonumber(aw.wt and aw.wt.kg) or tonumber(aw.kg) or 0
    if heavy or kg >= 260 then return "mslBig" end
    if aw.tube or (kg > 0 and kg <= 40) then return "mslTube" end
    return "msl"
  end
  -- 飞着的导弹的发动机声：大弹放慢（更沉）
  function G.motorLayer(s)
    local id, cfg = nil, nil
    if G.realSound then id, cfg = G.realSound("mslMotor") end
    if not id then return nil end
    local kg = tonumber(s and s.aw and s.aw.wt and s.aw.wt.kg) or 90
    local sp = clamp(1.25 - 0.14 * math.log(math.max(kg, 10) / 20), 0.72, 1.3)
    return { id = id, vol = (cfg.vol or 1) * 2.6, s = { sp * 0.98, sp * 1.02 }, loop = { cfg.loop[1], cfg.loop[2] }, reg = { cfg.loop[1], cfg.loop[2] }, eq = { 3, 4, 4 } }
  end

  ---------------------------------------------------------------- 声音组：设置里能分开调（Settings.lua 的 发动机 / 界面 / 环境）
  --   OutEngine 挂在 Outside 下面（进车里照样闷），Ui、Ambience 挂在 Master 下面；自己的发动机两组在 EngineSnd.lua
  G.volK = { eng = 1, ui = 1, amb = 1 }
  local GRP = { OutEngine = { "Outside", "eng" }, Ui = { nil, "ui" }, Ambience = { nil, "amb" } }
  local made = {}
  function G.sndGroup(name)
    local g = made[name]
    if g and g.Parent then return g end
    local def = GRP[name]
    if not def then return nil end
    local SS = game:GetService("SoundService")
    local root = SS:FindFirstChild("Master")
    local par = def[1] and root and root:FindFirstChild(def[1]) or root or SS
    g = Instance.new("SoundGroup")
    g.Name = name
    g.Volume = G.volK[def[2]] or 1
    g.Parent = par
    made[name] = g
    return g
  end
  function G.setVolK(k, v)
    G.volK[k] = clamp(tonumber(v) or 1, 0, 1)
    for name, def in pairs(GRP) do
      if def[2] == k and made[name] then made[name].Volume = G.volK[k] end
    end
  end

  ---------------------------------------------------------------- 让一让（开炮、近处爆炸的那半秒）
  local duck = { k = 0, t = 0, hold = 0 }
  function G.duck(k, delay)
    k = clamp(tonumber(k) or 0, 0, 1)
    if k < 0.05 then return end
    local function on()
      local now = os.clock()
      if k >= G.duckRaw() then duck.k, duck.t = k, now end
    end
    if delay and delay > 0.03 then task.delay(delay, on) else on() end
  end
  function G.duckRaw()   -- 0（没有）～1；头 0.12 秒压到底，接着 0.7 秒慢慢放回来
    local a = os.clock() - duck.t
    if a < 0.12 then return duck.k end
    return duck.k * math.max(0, 1 - (a - 0.12) / 0.7)
  end
  function G.duckK() return 1 - 0.62 * G.duckRaw() end   -- 音量乘几成（最狠压到 0.38）

  -- 战雷式的「自己挨了一下」：车里听到壳子响（服务器 wtHurt；跳弹 / 没打穿 / 打穿不一样）
  local lastHurt = 0
  G.R.Drive.OnClientEvent:Connect(function(m)
    if type(m) ~= "table" then return end
    if m.op == "wtHurt" and G.drive then
      local now = os.clock()
      if now - lastHurt < 0.12 then return end
      lastHurt = now
      if m.r == "ram" or m.r == "fall" or m.r == "fire" then return end   -- 撞、摔、烧：别处有自己的声音
      G.sfx((m.r == "pen") and "ownPen" or ((m.r == "ric") and "ownRic" or "ownNp"), nil, { vol = (m.r == "pen") and 1 or 0.85, must = true })
    elseif m.op == "wtFireOut" and G.drive then
      if m.ext then G.sfx("extinguish", nil, { must = true }) end
    elseif m.op == "wtFixed" and G.drive then
      G.sfx("fixDone", nil, { must = true })
    end
  end)
end

return SfxMix

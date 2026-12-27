--!native
--!optimize 2
-- Roblox全面大战场——战雷式的车辆伤害（服务器；用户 11-24「把整个游戏做成战雷」，四项全勾：乘员和模块伤害 + X 光回放也要）
--   规则在 ReplicatedStorage/WtDamage.lua（装甲毫米、穿深、车里的乘员和模块摆在哪）；这里按它算：
--   · 炮弹打中车（Ents.lua stepShots）：按打中的面、入射角、弱点算等效厚度，和这一发的穿深比——跳弹 / 未击穿 / 击穿
--     击穿：弹芯 / 金属射流顺着弹道往里钻（打到的乘员、模块重伤），再一锥破片（每片伤第一个碰到的）；杀爆弹打穿了在里面炸一团
--   · 火箭弹、导弹直接命中按破甲弹算；别的爆炸（炮弹、炸弹、地雷、溅射）按离车多近伤车外的履带、炮管，太近、太大才伤里面
--   · 乘员各自有血：驾驶员没了开不动、炮长没了打不了炮、装填手没了装填慢；关键位空了几秒后别的乘员顶上去（照战雷）
--   · 模块：发动机 / 传动 / 履带坏了动不了，炮管 / 炮闩坏了打不了，炮塔驱动坏了转得慢；发动机、油箱中弹会起火（烧乘员），
--     弹药架中弹会殉爆（东方坦克的转盘一炸就掀炮塔；M1 的炮塔尾舱有泄压板：弹炸了、人没事）
--   · 车被击毁：乘员剩不到一半、或者殉爆；原来的血量（e.hp）只跟着乘员算个比例给界面看
--   · 车里的人能按键维修（坏的模块修到能用，十几秒）、灭火（灭火器有冷却）——客户端 WtHud / Drive 发 ACT.wtFix / ACT.wtExt
--   给开炮的人发 { op = "wtHit" }（命中提示 + X 光回放），给车里的人发 { op = "wtHurt" }（车组 / 模块面板闪一下）
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Wt = {}

function Wt.init(G)
  local W = require(RS:WaitForChild("WtDamage"))
  local PH = require(RS:WaitForChild("WtPhys"))   -- 车里的物理（12-01）：击穿以后弹芯、射流、破片怎么走、伤谁（见 inside）
  local Config = G.Config
  local V = Vector3.new
  local CF = CFrame.new
  local now = os.clock
  local M = W.M
  -- 破片伤乘员：两片就重伤到不行（原来 46：三片才倒，用户 11-28 夜「会有一个坦克打穿10炮都打不死的情况」——模拟器量的豹 2A7V 平均 7.5 发、
  --   豹 2 / M1 一族一成多十发还活着）；overpress 击穿以后车里的冲击、灼热（弹道两米以内的乘员都挨，见 inside）
  local CREW_DMG = { core = 160, spall = 58, blast = 90, overpress = 24 }
  local MOD_DMG = { core = 130, spall = 34, blast = 70 }
  local REPLACE_T = 6     -- 关键位空了多少秒后别人顶上
  -- 维修要几秒（12-27 照战雷：看坏了哪几件、坏成什么样；原来不管坏多少都是 12 秒）：4 秒起，坏了的一件件加；
  --   科技树改装（WtMods，Tech.lua 出车时写的 e.wtFx）有零备件、乘员会修的快；少一个乘员慢 15%
  local FIX_W = { trackL = 3, trackR = 3, engine = 6, trans = 5, barrel = 6, breech = 6, tdrive = 4, edrive = 4, optics = 3 }
  local function repK(e) return (e.wtFx and e.wtFx.repK) or 1 end
  local function fixTime(e)
    local sum, dead = 4, 0
    for _, c in ipairs(e.wt.mods) do
      if c.hp < c.max * 0.6 then sum += (FIX_W[c.it.k] or 2.5) * (1 - math.max(c.hp, 0) / c.max) end
    end
    for _, c in ipairs(e.wt.crew) do if c.hp <= 0 then dead += 1 end end
    return math.clamp(sum, 5, 22) * repK(e) * (1 + 0.15 * dead)
  end
  -- 停稳了没有（Armor.lua G.vehNote：一秒里最快的那一下，格 / 秒）：战雷也是停着才修得动
  local function stopped(e, t) return t - (e.vPkT or -9) > 1.5 or (e.vPk or 0) < 1.2 end
  -- 车组自己接断了的履带走到哪了（只有车里的人看得见，左上提示、修理声）：p 0～1，nil 没在接
  local function setTrk(e, p, n)
    if not e.model or (p == nil and not e.trkOn) then return end
    e.trkOn = p ~= nil
    e.model:SetAttribute("WtTrk", p)
    e.model:SetAttribute("WtTrkN", p and n or nil)
  end
  local EXT_CD = 20       -- 灭火器冷却
  local AMMO_FIRE = 8     -- 弹药架起火：几秒内不灭就殉爆（用户 11-28「弹药架起火如果不及时灭火修要爆炸」）

  local function baseOf(e) return e.root.CFrame * CF(0, -e.def.H / 2, 0) end

  ---------------------------------------------------------------- 建车时：每个乘员、模块一份血

  function G.wtSetup(e)
    local d = e.def
    if not d or not (d.cat == "tank" or d.cat == "apc" or d.cat == "aa" or d.cat == "arty") then return end
    local lay = W.layout(d)
    local S = { crew = {}, mods = {}, byK = {}, fireT = nil, fixT = nil, extT = 0, seat = {} }
    for _, it in ipairs(lay.list) do
      local c = { it = it, hp = it.hp, max = it.hp }
      if it.kind == "crew" then
        c.role, c.seat = it.role, it.role
        table.insert(S.crew, c)
        S.seat[it.role] = c
      else
        table.insert(S.mods, c)
      end
      S.byK[it.k] = c
    end
    S.total = #S.crew
    e.wt = S
    e.wtMaxHp = e.hp
    G.wtPush(e)
  end

  -- 模块的状态：2 好、1 坏了（还能凑合）、0 毁了
  local function modState(c)
    if c.hp <= 0 then return 0 end
    return (c.hp < c.max * 0.55) and 1 or 2
  end
  local function crewState(c)
    if c.hp <= 0 then return 0 end
    return (c.hp < 55) and 1 or 2
  end
  local function alive(S)
    local n = 0
    for _, c in ipairs(S.crew) do if c.hp > 0 then n += 1 end end
    return n
  end
  local function seatOk(S, role)
    local c = S.seat[role]
    return c ~= nil and c.hp > 0
  end
  local function ok(S, k) local c = S.byK[k] return c == nil or c.hp > 0 end
  -- 这个座位的人还在不在（Armor.lua：BMPT 的两个榴弹手管两具榴弹发射器）；没有这个座位的车算在
  function G.wtSeatOk(e, role)
    local S = e and e.wt
    if not S or not S.seat[role] then return true end
    return seatOk(S, role)
  end

  -- 能不能开、能不能打主炮、炮塔转多快、装填慢多少
  local function effects(e)
    local S = e.wt
    local mob = seatOk(S, "drv") and ok(S, "engine") and ok(S, "trans") and ok(S, "trackL") and ok(S, "trackR")
    -- 双重控制（战雷 BMPT 的 Dual control，VehDefs dualCtl）：炮长没了车长直接接着打、炮塔照常转
    local gnrOk = seatOk(S, "gnr") or (e.def.dualCtl == true and seatOk(S, "cmd"))
    local gun = gnrOk and ok(S, "breech") and ok(S, "barrel")
    if not S.seat.gnr then gun = ok(S, "breech") and ok(S, "barrel") and alive(S) > 0 end   -- 没有炮长位的车（轻型车）：剩人就能打
    -- 方向机、高低机（用户 11-28「方向机也要能被打坏」）：照战雷历史模式——受损（橙、红）不影响，打坏（黑）就完全不动：
    --   方向机坏了炮塔转不动（客户端、电脑开的车改成转车体瞄），高低机坏了炮管俯仰定住；修好就恢复。原来打坏了还能 1/4 速度转、受损也慢，打坏了像没坏
    local trav = 1
    local td = S.byK.tdrive
    if td and td.hp <= 0 then trav = 0 end
    if trav > 0 and not gnrOk and S.seat.gnr then trav = math.min(trav, 0.5) end
    local ed = S.byK.edrive
    S.elev = not (ed and ed.hp <= 0)
    local rel = 1
    if S.seat.ldr and not seatOk(S, "ldr") then rel = 1.6 end   -- 装填手没了：别人凑合装填
    if S.fixT then gun = false end                              -- 修车的时候不能开炮
    S.mob, S.gun, S.trav, S.rel = mob, gun, trav, rel
  end

  -- 状态写成属性（客户端：左下车组 / 模块面板、开不了车、打不了炮、炮塔转得慢）
  function G.wtPush(e)
    local S = e.wt
    if not S or not e.model then return end
    effects(e)
    local cs = {}
    for _, c in ipairs(S.crew) do table.insert(cs, crewState(c) .. c.seat) end
    local ms = {}
    for _, c in ipairs(S.mods) do table.insert(ms, tostring(modState(c))) end
    local m = e.model
    m:SetAttribute("WtC", table.concat(cs, ","))
    m:SetAttribute("WtM", table.concat(ms))
    m:SetAttribute("WtF", S.fireT ~= nil)
    m:SetAttribute("WtAF", S.ammoFireT ~= nil)   -- 弹药架起火（客户端 WtVfx：舱口喷火）
    m:SetAttribute("WtAFLeft", S.ammoBoomT and math.max(0, math.ceil(S.ammoBoomT - now())) or nil)   -- 还有几秒殉爆（车里的人看倒计时）
    m:SetAttribute("WtMob", S.mob)
    m:SetAttribute("WtGun", S.gun)
    m:SetAttribute("WtTrav", S.trav)
    m:SetAttribute("WtElev", S.elev ~= false)   -- 高低机好着（false：炮管俯仰定住）
    m:SetAttribute("WtFix", S.fixT and math.clamp((S.fixP or 0) / (S.fixN or 12), 0, 1) or nil)
    m:SetAttribute("WtFixN", S.fixT and S.fixN or nil)   -- 一共要几秒（客户端写还剩几秒）
    -- 原来的血量（界面上的血条、名牌）：按活着的乘员算个比例
    if e.alive and e.wtMaxHp then
      e.hp = math.max(1, e.wtMaxHp * alive(S) / math.max(1, S.total))
      m:SetAttribute("Hp", math.floor(e.hp))
    end
  end
  G.wtCanMove = function(e) return not e.wt or e.wt.mob ~= false end
  -- 观瞄（11-26）：电脑开的车观瞄受损 / 打坏了打得不准、发现得慢——返回散布倍数（1 好、1.8 受损、3 打坏）
  G.wtOptK = function(e)
    local c = e and e.wt and e.wt.byK.optics
    if not c then return 1 end
    local s = modState(c)
    return (s == 0) and 3 or ((s == 1) and 1.8 or 1)
  end
  G.wtCanFire = function(e, wid)
    local S = e.wt
    if not S then return true end
    local VD = require(RS:WaitForChild("VehDefs"))
    local w = VD.W[wid]
    if w and (w.kind == "shell" or w.kind == "arty" or w.kind == "sam" or w.kind == "atgm") then return S.gun ~= false end
    return alive(S) > 0 and not S.fixT
  end
  G.wtReloadK = function(e) return (e.wt and e.wt.rel) or 1 end

  ---------------------------------------------------------------- 伤、死、毁

  local function msgTo(e, payload)
    for _, P in ipairs({ e.driver, table.unpack(e.pass or {}) }) do
      if P and P.pl then G.R.Drive:FireClient(P.pl, payload) end
    end
  end

  local function destroy(e, src, why)
    if not e.alive then return end
    e.wtWhy = why
    e.model:SetAttribute("WtWhy", why)   -- 客户端 View：殉爆才掀炮塔
    local base = baseOf(e)
    if why == "ammo" then   -- 殉爆：一大团火（客户端 View / WreckFx 画残骸、掀炮塔、炮管崩飞，这里多一声大的）
      -- 用户 11-28 晚「坦克被穿透关键部位要直接爆 炮塔炮管子都要崩飞」：打中就炸（原来转盘车先烧两三秒再炸——11-26「要先着火再飞」那一版；
      --   弹药架起火没灭的那条路照旧是先烧 8 秒再炸），哪种坦克都掀炮塔、炮管单独崩飞（View.lua）
      local tp = e.def.turret and e.def.turret.pivot or V(0, e.def.hullH or 4, 0)
      local at = (base * CF(tp)).Position
      G.fx({ k = "boom", p = at, s = 4.6, c = "wreck" })
    end
    e.wtLastDriver = e.driver   -- 车毁了以后车里的人就下车了：击杀信息、「你被击毁」那一发的 X 光要发给他们
    e.wtLastPass = e.pass and table.clone(e.pass) or nil
    G.wtRaw = true
    G.damageEnt(e, 1e9, src)
    G.wtRaw = false
  end

  -- 一个零件挨了 amt：返回 这一下有没有变状态（乘员：重伤 / 阵亡；模块：坏 / 毁）
  local function hurt(e, c, amt, out, src)
    if not c or c.hp <= 0 then return end
    local s0 = (c.it.kind == "crew") and crewState(c) or modState(c)
    c.hp = math.max(0, c.hp - amt)
    local s1 = (c.it.kind == "crew") and crewState(c) or modState(c)
    if s1 ~= s0 then table.insert(out, { k = c.it.k, kind = c.it.kind, s = s1, seat = c.seat }) end
    if c.it.troop and e.pass and #e.pass > 0 then   -- 打进载员舱：伤里面坐着的人
      local Q = e.pass[math.random(1, #e.pass)]
      if Q and Q.char then G.hurtChar(Q.char, amt * 0.9, src) end
    end
  end

  -- 关键位空了：过几秒别人顶上（炮长位：装填手 → 车长；驾驶员位：车长 → 装填手；驾驶员、炮长之间不互换，免得来回换）
  local ORDER = { gnr = { "ldr", "cmd" }, drv = { "cmd", "ldr" } }
  local function scheduleSwap(e)
    local S = e.wt
    for role, from in pairs(ORDER) do
      if S.seat[role] and S.seat[role].hp <= 0 and not S.swap then
        for _, r2 in ipairs(from) do
          local c = S.seat[r2]
          if c and c.hp > 0 then
            S.swap = { role = role, from = r2, t = now() + REPLACE_T }
            msgTo(e, { op = "wtSwap", role = role, from = r2, t = REPLACE_T })
            break
          end
        end
      end
    end
  end

  -- 泄压板（M1 炮塔尾舱）：弹炸 / 烧起来都从炮塔顶上的泄压板往上泄——一道几米高的火柱烧六七秒（客户端 WtVfx 看属性 WtBlow），
  --   乘员没事，尾舱的弹没了（只剩车体里的两成）
  local function blowout(e, c, res)
    c.hp = 0
    res.blow = true
    G.fx({ k = "boom", p = res.wp or e.root.CFrame.Position, s = 2.0, c = "shell" })
    e.wtBlowN = (e.wtBlowN or 0) + 1
    e.model:SetAttribute("WtBlow", e.wtBlowN)
    local VD = require(RS:WaitForChild("VehDefs"))
    for wid, st in pairs(e.wst or {}) do
      local w = VD.W[wid]
      if w and w.kind == "shell" then st.reserve = math.floor(st.reserve * 0.2) end
    end
  end

  -- 这一下伤完以后：殉爆、乘员不够、起火
  local function after(e, src, res, flags)
    local S = e.wt
    if flags.ammo then
      local c = S.byK.ammo
      if c and c.it.blow and flags.ammoK == "ammo" then   -- M1 炮塔尾舱的弹：泄压板往上泄，人没事，尾舱的弹没了、烧一阵
        blowout(e, c, res)
      else
        res.kill, res.why = true, "ammo"
        destroy(e, src, "ammo")
        return
      end
    end
    if alive(S) * 2 < S.total or alive(S) == 0 then
      -- 这一下有超压（12-01）：击毁原因记「超压」（击杀信息、命中提示、X 光标题写出来）；残骸照乘员打光那样（不掀炮塔，客户端只认 ammo）
      local why = flags.ovp and "ovp" or "crew"
      res.kill, res.why = true, why
      destroy(e, src, why)
      return
    end
    -- 弹药架起火（11-26「弹药舱燃烧」）：发射药烧起来——带泄压板的尾舱照旧往上泄（人没事、这一架弹没了）；
    --   别的：舱口往外喷火（比普通起火凶：烧乘员快），AMMO_FIRE 秒内不灭（Y 灭火器）就殉爆——用户 11-28「弹药架起火如果不及时灭火修要爆炸」
    --   （原来烧完没灭只有四成会炸）。剩几秒写在车的 WtAFLeft 属性上（车里的人看倒计时，WtHud）
    if flags.ammoFire and not flags.ammo then
      local c = S.byK[flags.ammoFire]
      if c and c.it.blow then
        blowout(e, c, res)
      elseif not S.ammoFireT then
        local t = now()
        S.fireT = S.fireT or t
        S.ammoFireT = t
        S.ammoBoomT = t + AMMO_FIRE
        S.fireUntil = math.max(S.fireUntil or 0, S.ammoBoomT + 1)
        res.fire, res.ammoFire = true, true
      end
    end
    if flags.fire and not S.fireT then
      S.fireT = now()
      S.fireUntil = now() + 10 + math.random() * 14
      res.fire = true
    end
    scheduleSwap(e)
    G.wtPush(e)
  end

  -- 各弹种打进车里的效果不一样（用户：「不光不同动画还要不同效果」）——弹种见 xrSub：
  --   core 弹芯 / 射流走多深（× 表里的长度）、cd 弹芯伤害倍数、half 破片锥半角倍数、n 破片数倍数、sd 每片伤害倍数、amk 打到弹药架的殉爆倍数、fk 起火倍数
  --   fs 长杆：钻得深、破片锥窄而密；ds 脱壳穿甲：短一点、锥宽一点；ap 全口径：顶进来一块装甲塞子、破片锥宽而重；
  --   aphe 穿甲爆破：钻进去一米多就炸（一团里的乘员、模块都伤，殉爆、起火多）；heat / tandem 射流：细、破片少，但油料弹药一碰就着；
  --   ac 机炮机枪：小；hesh 碎甲：不用打穿，装甲内壁崩下来一大锥碎片（没有弹芯）
  local SUBFX = {
    fs = { core = 1.15, cd = 1.0, half = 1.0, n = 1.3, sd = 0.9, amk = 1.0, fk = 1.0 },     -- 11-28 夜：锥宽 0.8 → 1.0、片数 1.15 → 1.3（打穿以后伤得到人）
    ds = { core = 0.9, cd = 1.0, half = 1.25, n = 1.1, sd = 1.0, amk = 1.0, fk = 1.0 },
    ap = { core = 0.7, cd = 1.3, half = 1.6, n = 1.25, sd = 1.15, amk = 1.1, fk = 1.0, plug = true },
    aphe = { core = 0.55, cd = 1.2, half = 1.2, n = 0.6, sd = 1.0, amk = 1.25, fk = 1.3, burst = 1.2 },
    heat = { core = 1.0, cd = 1.1, half = 0.6, n = 0.6, sd = 0.85, amk = 1.3, fk = 1.7 },
    tandem = { core = 1.0, cd = 1.15, half = 0.7, n = 0.75, sd = 0.9, amk = 1.3, fk = 1.7 },
    ac = { core = 0.8, cd = 0.7, half = 0.9, n = 1.0, sd = 0.7, amk = 0.8, fk = 0.8 },
    he = { core = 1, cd = 1, half = 1, n = 1, sd = 1, amk = 1, fk = 1.3 },
    hesh = { core = 0, cd = 0, half = 2.4, n = 1.6, sd = 1.25, amk = 0.9, fk = 1.0, scab = true },
  }
  local FX0 = { core = 1, cd = 1, half = 1, n = 1, sd = 1, amk = 1, fk = 1 }
  G.wtSubFx = SUBFX   -- 测试用
  G.wtAmmoOf = W.ammoOf   -- Ents.lua：跳开的弹是不是穿甲弹（弹跳陷阱）

  -- 一个零件被打到：弹药架殉爆 / 起火、发动机油箱起火的机会（k 这一下多狠、fk 起火倍数、amk 殉爆倍数；同弹种的 SUBFX）
  --   原来是 inside 里的小函数 hitAmmo；12-01 挪出来，近炸的破片（nearBlast）也用
  local function rollAmmo(e, c, k, fk, amk, flags)
    if not c then return end
    k = k * amk
    if c.it.k == "ammo" or c.it.k == "ammoH" then
      local VD = require(RS:WaitForChild("VehDefs"))
      local left, full = 0, 0
      for wid, st in pairs(e.wst or {}) do
        local w = VD.W[wid]
        if w and w.kind == "shell" then left += st.mag + st.reserve full += (w.mag or 1) + (w.reserve0 or w.reserve or 30) end
      end
      local frac = (full > 0) and math.clamp(left / full, 0.15, 1) or 1   -- 带的弹越少越不容易殉爆（战雷的「少带弹」）
      local rl, rf = nil, nil
      if G.wtRackLeft then rl, rf = G.wtRackLeft(e, c.it.k) end   -- ④ 这一块弹架（待发 / 车体）现在有几发：空了打中也不炸
      if rl then frac = (rl <= 0) and 0 or math.clamp(rl / rf, 0.15, 1) end
      -- 用户 11-28 晚「坦克被穿透关键部位要直接爆」：弹芯 / 射流直接钻进弹架（k ≥ 0.7 的那一下）——架上有弹就一定殉爆，不看少带弹
      --   （原来按 0.7 × 带的弹多少：少带弹的车弹芯穿过弹架也常常只是起火）；破片、爆炸照旧按机会，没炸就起火（倒计时殉爆）
      if k >= 0.7 * amk - 1e-6 and frac > 0 then flags.ammo, flags.ammoK = true, c.it.k
      elseif math.random() < k * frac then flags.ammo, flags.ammoK = true, c.it.k
      elseif frac > 0 and math.random() < k * frac * 0.9 then flags.ammoFire = flags.ammoFire or c.it.k end   -- 没炸：发射药烧起来（弹药架起火，11-26）
    end
    if (c.it.k == "engine" and math.random() < 0.28 * (k / 0.5) * fk) or ((c.it.k == "fuelL" or c.it.k == "fuelR") and math.random() < 0.4 * (k / 0.5) * fk) then
      flags.fire = true
    end
  end
  -- 打到车里的这一件：记下它在哪个舱（超压只算打进去的舱；战雷：只打到炮闩不算）
  local function reach(comps, it)
    if comps and it and it.comp and it.comp ~= "ext" and it.k ~= "breech" then comps[it.comp] = true end
  end

  -- 击穿以后：车里按物理走（WtPhys.lua，用户 12-01「给炮弹 导弹 机炮引入物理引擎在打到坦克内部的时候」）——
  --   弹芯 / 射流 / 破片 / 装甲塞子 / 弹体碎片 / 碎甲片各按质量、速度一段段飞，穿过乘员、模块按留下的动能伤它
  --   （发动机、炮闩这种实心的会把破片吃掉），打到内壁穿出去 / 弹开 / 嵌住 / 撞碎往回崩；穿甲爆破弹飞够延时距离炸开，
  --   杀爆弹打穿了在里面炸。原来那套（写死长度的直线弹芯 + 一锥固定长度、只伤第一个碰到的破片射线）去掉了；
  --   各弹种的伤害倍数（SUBFX 的 cd 弹芯 / sd 破片 / amk 殉爆 / fk 起火、n 片数 / half 锥角）照旧乘。
  --   p、dir 底座系；pen 打到时的穿深、eff 这块板的等效厚度（毫米）；vImp 撞击速度（米 / 秒）；sub 弹种（xrSub）；返回 WtPhys 的结果
  --   （r.burst.p：穿甲爆破弹 / 杀爆弹在车里炸开的那一点，底座系）
  --   comps（同另一边 12-01 的超压）：给了就记下弹芯、破片、炸开打到了哪几个舱（超压只算这些舱）；heCrew：这一发的乘员伤亡由超压算
  --   （装药知道的杀爆弹）——车里炸开那一团就不再伤人（只伤模块），免得算两遍、也不会隔着舱伤人；破片照样伤人
  local function inside(e, a, p, dir, pen, eff, vImp, out, flags, src, seed, sub, comps, heCrew)
    local d, S = e.def, e.wt
    local yaw = e.ty or 0
    local fx = SUBFX[sub or ""] or FX0
    local hitAmmo = function(c, k, fk) rollAmmo(e, c, k, fk or fx.fk, fx.amk, flags) end
    local r = PH.run({ d = d, yaw = yaw, p = p, dir = dir, sub = sub, a = a, fx = fx, pen = pen, eff = eff, v = vImp, seed = seed })
    -- 舱和舱之间的隔板（动力舱 / 战斗室、炮塔尾舱……；12-01 和超压那边合）：车里的空间是一整块，破片会从动力舱一路飞进战斗室——
    --   一条路径第一下打到的东西在哪个舱，这条路径就只伤这个舱里的（弹芯、射流照样穿过隔板）；车里炸开那一团只伤炸点那个舱的
    --   （炸点那个舱 = 主弹芯第一下打到的那件的舱；没有就按离炸点最近的那件）。超压只算这些舱（reach）
    local firstComp, burstComp = {}, nil
    do
      local hs = table.clone(r.hits)
      table.sort(hs, function(x, y) return (x.t or 0) < (y.t or 0) end)
      for _, h in ipairs(hs) do
        local cp = h.it.comp
        if h.pid and cp and cp ~= "ext" and not firstComp[h.pid] then firstComp[h.pid] = cp end
      end
      if r.main and firstComp[r.main] then burstComp = firstComp[r.main] end
      if not burstComp and r.burst and r.burst.p then
        local best = math.huge
        for _, h in ipairs(hs) do
          if h.cls == "blast" and h.it.comp and h.it.comp ~= "ext" then
            local dd = (W.center(d, yaw, h.it) - r.burst.p).Magnitude
            if dd < best then best, burstComp = dd, h.it.comp end
          end
        end
      end
    end
    local function sameComp(h)
      local cp = h.it.comp
      if not cp or cp == "ext" then return true end
      if h.cls == "blast" then return burstComp == nil or cp == burstComp end
      if h.cls == "core" or h.cls == "jet" or h.cls == "press" then return true end
      local f = h.pid and firstComp[h.pid]
      return f == nil or f == cp
    end
    for _, h in ipairs(r.hits) do
      local c = S.byK[h.it.k]
      if c and c.hp > 0 and sameComp(h) then
        local crew = h.it.kind == "crew"
        if h.cls == "blast" then
          -- 车里炸开的那一团（穿甲爆破弹、杀爆弹）：越近越重；穿甲爆破弹伤人照原来 × 1.6；弹药架、油箱离得近的容易着
          --   装药知道的杀爆弹（heCrew）：人交给超压（按舱、按压力），这里只伤模块
          if not (crew and heCrew) then
            hurt(e, c, (crew and CREW_DMG.blast * ((sub == "aphe") and 1.6 or 1) or MOD_DMG.blast) * h.k, out, src)
          end
          if not crew then hitAmmo(c, (sub == "aphe") and 0.45 or 0.5) end
          reach(comps, h.it)
        elseif h.cls == "press" then
          -- 击穿以后车里的冲击、灼热（战雷的「装甲后效应」）：主弹芯 / 射流走过的那条折线两米以内的乘员都挨一下
          if crew then hurt(e, c, CREW_DMG.overpress * h.k, out, src) end
        else
          local main = (h.cls == "core" or h.cls == "jet")
          hurt(e, c, (crew and PH.crewDmg(h.dE) or PH.modDmg(h.dE)) * (main and fx.cd or fx.sd), out, src)
          if not crew then
            -- 打进弹药架、油箱、发动机：按留下的动能——弹芯 / 射流留下的够量（≥ 15 千焦）照旧一定殉爆（用户 11-28 晚「打穿关键部位要直接爆」）；
            --   破片 6 千焦上下约 0.4（同原来每片的 0.4），越大越容易；射流后面那些烫的碎屑更容易点着
            local k = (main and PH.detK(h.dE) >= 1) and 0.7 or math.min(0.69, PH.detK(h.dE))
            local hot = h.pid and r.paths[h.pid] and r.paths[h.pid].hot
            hitAmmo(c, k, hot and fx.fk * 1.3 or nil)
          end
          reach(comps, h.it)
        end
      end
    end
    return r
  end

  -- 车外的零件（履带、炮管）：没击穿也能打坏——打中的点在它盒子里（稍放宽）
  local function external(e, p, amt, out, src)
    local d, S = e.def, e.wt
    for _, c in ipairs(S.mods) do
      if c.it.ext and W.inside(d, e.ty or 0, p, c.it, 0.6) then hurt(e, c, amt, out, src) end
    end
  end

  ---------------------------------------------------------------- 超压（用户 12-01「加一个战雷那种的负压系统」；规矩、数据、出处见 WtDamage.lua「杀爆、超压」）
  -- tnt 装药（公斤 TNT）、ep 炸点（底座系）、comps 爆炸进了哪几个舱（{ crew = true, … }；nil 只算外面露着的人）：
  --   这些舱里的乘员、敞篷车外面露着的乘员按到炸点的距离算冲击波峰值压力——≥ 100 千帕阵亡，30～100 千帕伤一部分；
  --   进了载员舱：后面坐着的人（玩家）按载员舱中间离炸点多远挨（同一个压力 → 伤害）。返回挨了的人数
  local function overpress(e, tnt, ep, comps, out, src)
    local d, S = e.def, e.wt
    local yaw = e.ty or 0
    local n = 0
    for _, c in ipairs(S.crew) do
      if c.hp > 0 and ((comps and comps[c.it.comp]) or W.exposed(d, c.it)) then
        local dmg = W.opDmg(W.opKpa(tnt, (W.center(d, yaw, c.it) - ep).Magnitude / M))
        if dmg > 0 then
          hurt(e, c, dmg, out, src)
          n += 1
        end
      end
    end
    local tr = comps and comps.troop and S.byK.troops
    if tr and e.pass and #e.pass > 0 then
      local dmg = W.opDmg(W.opKpa(tnt, (W.center(d, yaw, tr.it) - ep).Magnitude / M))
      if dmg > 0 then
        for _, Q in ipairs(e.pass) do
          if Q and Q.char then G.hurtChar(Q.char, math.min(dmg, 1e4), src) n += 1 end
        end
      end
    end
    G.wtOvpN = (G.wtOvpN or 0) + n   -- 测试用
    return n
  end
  -- 炸开的那一处只通到哪些舱：正炸在单独隔开的舱上（尾舱、M1 的装甲弹箱 / 油箱，WtDamage.sealedAt）只算那个舱；
  --   炸在无人炮塔（BMPT 的模块）上，还得炸得开下面的车顶（WtDamage.moduleRoof）才算进了战斗室。返回过滤过的 comps
  local function gate(d, yaw, zone, at, pen, comps)
    if not comps then return nil end
    local sealed = W.sealedAt(d, yaw, at)
    if sealed then return { [sealed] = comps[sealed] } end
    local roof = (zone == "tur") and W.moduleRoof(d)
    if roof and pen < roof then comps.crew = nil end
    return comps
  end
  -- X 光（客户端 WtHud 画两个红球，同战雷的命中回放）：100 千帕、30 千帕的半径（格）、炸点（底座系）
  local function ovpInfo(tnt, ep)
    local function r1(v) return math.floor(v * 10 + 0.5) / 10 end
    return { r1 = r1(W.opR(tnt, W.OP.kill) * M), r2 = r1(W.opR(tnt, W.OP.hurt) * M), e = { r1(ep.X), r1(ep.Y), r1(ep.Z) }, tnt = r1(tnt * 10) / 10 }
  end

  -- 近炸（炸弹、炮兵、榴弹落在旁边、直接砸在车上的炸弹……G.explode → damageEnt → wtGeneric）按战雷的高爆效应：
  --   离炸点最近、正对它的那块装甲（W.blastAt）——高爆穿深（W.heAt：贴着炸满值，离远了降）炸得开、或者破片（W.fragPen）打得穿，
  --   破片从缺口一锥钻进去（炸开的 40°、只有破片的 25° 少一点），打到哪个舱哪个舱挨超压；炸不开、打不穿：只有敞篷车外面的人挨
  --   返回 { breach = "he" / "frag" / nil, ovp 挨超压的人数, g 几何（pc、dir、zone、face）, heP, frP, T 这块装甲, n 破片数 }
  local function nearBlast(e, tnt, ep, out, flags, src, seed)
    local d, S = e.def, e.wt
    local yaw = e.ty or 0
    local g = W.blastAt(d, yaw, ep)
    local T = W.armor(d, g.zone, g.face, "ke") * (g.weak or 1)
    local heP, frP = W.heAt(tnt, g.rM), W.fragPen(tnt, g.rM)
    local breach = (heP >= T and heP > 0) and "he" or ((frP >= T and frP > 0) and "frag" or nil)
    local comps = {}
    local nF = 0
    if breach then
      local c3 = W.cbrt(tnt)
      local he = breach == "he"
      nF = he and math.clamp(math.floor(8 + 4 * c3 + 0.5), 8, 24) or math.clamp(math.floor(3 + 2 * c3 + 0.5), 3, 10)
      local k = he and 1 or 0.6
      local o = g.pc + g.dir * 0.1
      for i, rv in ipairs(W.cone(g.dir, he and 40 or 25, nF, seed)) do
        local h = W.trace(d, yaw, o, rv, (1.6 + (i % 4) * 0.4) * M, true)[1]
        if h then
          local c = S.byK[h.it.k]
          hurt(e, c, ((h.it.kind == "crew") and CREW_DMG.spall or MOD_DMG.spall) * k, out, src)
          rollAmmo(e, c, 0.4 * k, 1, 1, flags)
          reach(comps, h.it)
        end
      end
      comps = gate(d, yaw, g.zone, g.pc, math.max(heP, frP), comps)
    end
    local n = overpress(e, tnt, ep, comps, out, src)
    return { breach = breach, ovp = n, g = g, heP = heP, frP = frP, T = T, n = nF }
  end
  -- Ents.lua 的 G.explode：这一次爆炸的装药（不知道的 nil：照老办法按伤害占满血的几成算）
  function G.wtBlastOf(w)
    local tnt = W.tntOf(w)
    if not tnt or tnt <= 0 then return nil end
    return { tnt = tnt, w = w }
  end

  local function sendHit(e, s, res, out, extra)
    local P = s.src and s.src.P
    if P then   -- 谁打中过它几发（WtMatch.lua 击毁奖励的「一发击毁」）
      e.wtHitsBy = e.wtHitsBy or {}
      e.wtHitsBy[P] = (e.wtHitsBy[P] or 0) + 1
    end
    local payload = { op = "wtHit", id = e.id, veh = e.def.id, r = res.r, kill = res.kill, why = res.why, fire = res.fire, blow = res.blow,
      parts = out, pen = res.pen and math.floor(res.pen) or nil, arm = res.eff and math.floor(res.eff) or nil, ang = res.ang and math.floor(res.ang) or nil,
      dist = res.dist and math.floor(res.dist) or nil, xr = extra, tk = e.treeKey, ovp = res.ovp or nil, lb = res.lb }   -- tk：科技树出的车（界面写科技树里的名字）；ovp：这一发有人挨了超压（12-01）；lb 打在哪块板上（Lang 的 wt.pl.<lb>）
    if P and P.pl and G.P[P.pl] == P then G.R.Drive:FireClient(P.pl, payload) end
    if not res.kill then
      msgTo(e, { op = "wtHurt", r = res.r, parts = out, fire = res.fire, from = s.src and s.src.name, xr = extra, ovp = res.ovp or nil })
    else   -- 被击毁的那一发：车里的人看「被 XX 的 YY 击毁」和这一发的 X 光（战雷的击毁回放）
      local kveh = P and P.vehicle and P.vehicle.def and P.vehicle.def.id or nil
      local kill = table.clone(payload)
      kill.op, kill.from, kill.kveh = "wtKilled", (P and P.pl and P.pl.DisplayName) or (s.src and s.src.name), kveh
      kill.kk = P and P.vehicle and P.vehicle.treeKey or nil
      kill.kid = (P and P.vehicle and P.vehicle.id) or s.byEnt or nil   -- 击杀镜头（⑮，DeathFx.lua）看这辆
      for _, Q in ipairs({ e.wtLastDriver or e.driver, table.unpack(e.wtLastPass or e.pass or {}) }) do
        if Q and Q.pl then G.R.Drive:FireClient(Q.pl, kill) end
      end
    end
    G.wtHits = (G.wtHits or 0) + 1   -- 测试用
    G.wtLast = payload
  end

  -- 弹孔（用户 11-25「全部都做」⑨）：客户端 View.lua 在命中点贴一个焦黑的孔（击穿）/ 灰坑（没击穿）/ 擦痕（跳弹），跟着车体 / 炮塔走
  --   坐标按车自己的：车体上的按底座系，炮塔上的按炮塔系（W.toTur）——特效晚到零点几秒，车开着也贴得准
  local function hole(e, res, vel, r, zone)
    local n = res.Normal
    if typeof(n) ~= "Vector3" or n.Magnitude < 0.1 then n = -vel end
    local base = baseOf(e)
    local lp, ln, ld = base:PointToObjectSpace(res.Position), base:VectorToObjectSpace(n), base:VectorToObjectSpace(vel)
    local tur = zone == "tur" and e.def.turret ~= nil
    if tur then
      local yaw = e.ty or 0
      lp, ln, ld = W.toTur(e.def, lp, yaw), W.toTurDir(ln, yaw), W.toTurDir(ld, yaw)
    end
    local function a3(v3) return { math.floor(v3.X * 100) / 100, math.floor(v3.Y * 100) / 100, math.floor(v3.Z * 100) / 100 } end
    G.fx({ k = "wtHole", id = e.id, lp = a3(lp), ln = a3(ln), ld = a3(ld), r = r, z = tur or nil })
  end

  -- X 光回放的弹种（客户端 WtHud 按它放不同的慢放；用户待办「不同弹种击中的 X 光效果不一样」）：表里写了 sub 就用它，没写按参数推：
  --   heat 破甲 / tandem 串联破甲 / he 杀爆 / hesh 碎甲 / ac 机炮机枪的小弹 / ds 脱壳穿甲（每公里掉 50 毫米以上的老弹）/
  --   fs 长杆尾翼稳定脱壳穿甲（弹芯长）/ ap 全口径穿甲 / aphe 穿甲爆破（带炸药，穿进去延时爆）
  --   12-01 挪到 WtDamage.subOf（客户端的穿深指示也按它定跳弹门槛，两边要一样）
  local xrSub = W.subOf

  -- 真外形（12-01，WtDamage.hitPlate）：一段弹道（世界坐标：起点、整段向量；extra 往后再多看几格）打这辆车的哪块装甲板，没打着装甲（命中盒里的空当）nil。
  --   w：这一发的武器表（按它的弹种算板厚、跳弹门槛）；返回的板另外带 wp / wn：打中的点、板朝外的法线（世界坐标）
  --   （同客户端的穿深指示：都走 WtDamage.plateWorld）
  function G.wtShapeRay(e, origin, vec, w, extra)
    local d = e and e.def
    if not d or not e.root then return nil end
    local a = W.ammoOf(w)
    return W.plateWorld(d, e.root.CFrame, e.ty or 0, origin, vec, a.t, xrSub(a), nil, extra)
  end

  -- 炮弹、火箭弹、导弹直接打在车上：返回 "ric"（调用方按原来那套弹开）、true（这一发管完了，别再按血量扣）、nil（不是这套管的车）
  -- 炮管挨打（用户 11-29「机炮和坦克炮和导弹是能打烂炮管的 打烂炮管要有单独特效 需要维修」）：打在炮管的命中盒（Armor.lua 的 GunHit）上——
  --   坦克炮弹、导弹、火箭弹一发打烂；20 毫米以上的机关炮弹三发上下（头一发就受损）；更小的只迸火星。烂了不能开炮（effects 的 gun）；
  --   客户端画炮管炸开（barrelHit）、那一截焦黑撕裂、往下耷拉、冒一阵烟（View.lua 按 BarrelHitZ）；按 Y 修好（要研究「零件」）
  function G.wtBarrelHit(e, s, res)
    local S = e and e.wt
    if not S or not e.alive then return false end
    local c = S.byK.barrel
    local w = s and s.w
    local big = (s and (s.kind == "rocket" or s.kind == "missile")) or (w and (w.fx == "tank" or w.kind == "atgm" or (w.cal or 0) >= 0.7)) or false
    local ac = (not big) and w ~= nil and w.kind == "shell" and (w.cal or 0) >= 0.18
    local along = nil
    if e.gunHit and res and typeof(res.Position) == "Vector3" then
      local lp = e.gunHit.CFrame:PointToObjectSpace(res.Position)
      if e.ghOff then along = math.clamp(-e.ghOff.Z - lp.Z, 0.2, math.max(0.2, -e.ghOff.Z + e.ghLen / 2))   -- 发射箱（VehDefs gun.hit）：盒子不是从耳轴前 1.2 格起的
      else along = math.clamp(1.2 + e.ghLen / 2 - lp.Z, 1.2, 1.2 + e.ghLen) end   -- 打在离炮耳轴多远（格）
    end
    local out = {}
    local was = c ~= nil and c.hp > 0
    if was then
      local amt = (big and c.max * 1.5) or (ac and c.max * 0.4) or 0
      if amt > 0 then hurt(e, c, amt, out, s and s.src) end
    end
    local kill = was and c.hp <= 0
    if kill and along then e.model:SetAttribute("BarrelHitZ", math.floor(along * 10 + 0.5) / 10) end
    if #out > 0 then G.wtPush(e) end
    G.fx({ k = "barrelHit", id = e.id, p = res and res.Position, n = res and res.Normal, kill = kill or nil, big = big or nil })
    if s and #out > 0 then sendHit(e, s, { r = "np", dist = s.p0 and res and math.floor((s.p0 - res.Position).Magnitude / M) or nil }, out, nil) end
    G.barrelHits = (G.barrelHits or 0) + 1   -- 测试用
    return true
  end

  -- 12-01（真外形）：打在哪块板上按 WtDamage.hitPlate——Ents.lua stepShots 顺着这一步的弹道算好了（res.plate：位置、法线就是那块板的）；
  --   直接调的（测试、老代码只给了打中的点）顺着来向在那一点前后找；那一条线上没有装甲（盒子里的空当）返回 nil（不归这里管）。
  --   板厚、入射角、等效厚度、跳弹机会都是那块真板子的（WtDamage 文件头：平着正对打过来还是表里那个数）；先穿过了履带的按间隔装甲扣穿深（W.spaced）；
  --   只打在履带上（车底下、贴着履带擦过去）：履带挨一下，这一发就停在那里，不算击穿
  function G.wtShellHit(e, s, res)
    local S = e and e.wt
    if not S or not e.alive or not res then return nil end
    -- 自己人的车（电脑打的、误伤关着：G.ffOk）：弹打在车上停住（不穿过去），不伤——原来照样伤乘员、模块，只是判不了毁（车组死光的车还在跑）
    if s.src and s.src.team == e.team then
      if not (G.ffOk and G.ffOk(e, s.src)) then return true end
      if G.ffNote then G.ffNote(s.src) end   -- 误伤：打的人看「误伤友军」（乘员、模块是这里直接伤的，不走 damageEnt）
    end
    if res.Instance and res.Instance.Name == "GunHit" then return G.wtBarrelHit(e, s, res) end   -- 打在伸出去的炮管上
    local d = e.def
    local base = baseOf(e)
    local vel = s.vel.Magnitude > 1e-3 and s.vel.Unit or (e.root.CFrame.Position - res.Position).Unit
    local dir = base:VectorToObjectSpace(vel)
    local yaw = e.ty or 0
    local H = (type(res) == "table") and res.plate or nil   -- res 可能是 Roblox 原生的 RaycastResult（取 .plate 会报错；12-02 测试员查的）
    if not H then
      local R = math.max(d.L, d.W, d.H) + 4
      H = G.wtShapeRay(e, res.Position - vel * R, vel * (R * 2), s.w)
      if not H then return nil end
      res = { Instance = res.Instance, Position = H.wp, Normal = H.wn, Material = res.Material, plate = H }
    end
    local p = H.p
    local distM = ((s.p0 or res.Position) - res.Position).Magnitude / M
    local pen, a = W.pen(s.w, distM)
    if s.penK then pen = pen * s.penK end   -- 跳开过的穿甲弹（Ents.lua 弹跳陷阱）：按剩下的速度降
    local zone, face = H.zone, H.face
    local ang, mm, eff = H.ang, H.mm, H.eff   -- 碎甲弹的倾角影响小得多：hitPlate 按弹种（sub = hesh）算好了
    if e.wtArmorAdd then   -- 防护套件（WtMods.KIT，12-04）：这一面加的毫米数，按同一个入射角折成等效厚度
      local az = e.wtArmorAdd[zone]
      local av = az and (az[face] or (face == "sf" and az.s) or nil)
      if av then
        local addMm = (a.t == "ce") and av[2] or av[1]
        local k = (mm and mm > 0 and eff) and (eff / mm) or 1
        mm, eff = (mm or 0) + addMm, (eff or 0) + addMm * k
      end
    end
    local sub = xrSub(a)
    -- 装药（12-01 超压，WtDamage「杀爆、超压」）：杀爆弹（碎甲弹不算：它靠内壁崩落）贴着装甲炸——高爆穿深比这一面的厚度（W.effective 对 he 不看入射角），
    --   破片打得穿的薄皮也算炸进去了（小口径榴弹的破片比高爆效应钻得深）；破甲弹、穿甲爆破弹的装药另算（下面击穿那段）
    local tnt = W.tntOf(s.w)
    if tnt and tnt <= 0 then tnt = nil end
    local heOn = tnt ~= nil and a.t == "he" and sub ~= "hesh"
    if heOn then pen = math.max(pen, W.fragPen(tnt, 0)) end
    if zone == "trk" then
      local out = {}
      external(e, p, (a.t == "he") and 60 or 45, out, s.src)
      hole(e, res, vel, "np", "hull")
      local rr = { r = "np", dist = distM, pen = pen, eff = eff, ang = ang }
      sendHit(e, s, rr, out, nil)
      after(e, s.src, rr, {})
      return true
    end
    local ek = (s.kind == "shell") and G.eraShell and G.eraShell(e, s, res.Position)   -- 爆反挡了这一发（Era.lua 已经引爆了那块）
    if not ek and s.kind ~= "shell" and G.eraBlast then   -- 火箭弹、导弹：顺着来向找爆反块
      local m = G.eraBlast(res.Position, s.w, s.vel)
      ek = m and m[e] or nil
    end
    if ek then   -- 爆反（12-02 晚用户「爆反机制不太真实 它按理说可以打穿的」）：照型号减掉一截穿深（毫米，TankMods.ERA 的 ce / ct / kem），
      --   不再按比例砍（原来单装药破甲弹只剩三成、穿甲弹七八成）——穿深够的照样打穿后面的装甲
      local K = e.era and e.era.kind or {}
      local cut = 0
      if a.t == "ce" then cut = a.tandem and (K.ct or 0) or (K.ce or 400)
      elseif a.t == "ke" then cut = K.kem or 0 end
      pen = math.max(0, pen - cut)
    end
    -- 来的路上穿过栅栏（Kit.lua，用户 11-29「很多坦克带的栏栅可以被打掉的」）：那一段挨打 / 掉；破甲类提前起爆，穿深打折
    local sk = G.kitSlatShell and G.kitSlatShell(e, s, res)
    if sk then pen = pen * sk end
    local ck = G.kitCopeShell and G.kitCopeShell(e, s, res)   -- 从上面砸下来的：炮塔顶的笼子（「帽子」，Kit.lua）
    if ck then pen = pen * ck end
    local out = {}
    -- 先穿过了履带（间隔装甲，WtDamage.spaced）：履带挨一下；动能弹掉履带那几毫米，破甲弹在履带上就起爆、隔着空当打侧面
    if H.trk then
      external(e, H.trkP, 45, out, s.src)
      pen = W.spaced(H, pen, a.t)
    end
    local rr = { dist = distM, pen = pen, eff = eff, ang = ang, lb = H.label }
    local seed = math.floor((res.Position.X * 13 + res.Position.Z * 7 + now() * 97) % 100000) + 1
    local xr = { p = { p.X, p.Y, p.Z }, d = { dir.X, dir.Y, dir.Z }, ty = yaw, seed = seed, half = a.spall or 18, n = a.n or 0,
      core = 0, zone = zone, face = face, sub = sub, tan = a.tandem or nil, bl = a.blast,
      nv = { math.floor(H.n.X * 1000) / 1000, math.floor(H.n.Y * 1000) / 1000, math.floor(H.n.Z * 1000) / 1000 }, lb = H.label, trk = H.trk or nil,
      -- 12-03 用户「导弹炮弹打中的x光里 我也要该型号武器的建模打进去的动画」：哪一发（客户端 XrRound 按它拼出这一型的弹 / 导弹飞进来）
      am = s.w and s.w.ammo or nil, wid = s.w and (s.w.id or W.widOf(s.w.base or s.w) or (s.w.base and s.w.base.id)) or nil, wk = s.kind }
    local rp = H.rp
    if rp > 0 and math.random() < rp then
      hole(e, res, vel, a.t == "ce" and "np" or "ric", zone)
      if a.t == "ce" then   -- 破甲弹太斜：引信不发火 / 射流打不进
        rr.r = "np"
        external(e, p, 30, out, s.src)
        sendHit(e, s, rr, out, xr)
        after(e, s.src, rr, {})
        return true
      end
      rr.r = "ric"
      sendHit(e, s, rr, out, xr)
      return "ric"
    end
    if pen < eff then
      rr.r = "np"
      hole(e, res, vel, "np", zone)
      external(e, p, (a.t == "he") and 60 or 45, out, s.src)
      local flags = {}
      if a.t == "he" and a.blast then   -- 杀爆弹没打穿：冲击波伤车外的零件，装甲很薄时也震伤里面的人
        for _, c in ipairs(S.mods) do
          if c.it.ext and (W.center(d, yaw, c.it) - p).Magnitude < a.blast * M then hurt(e, c, 40, out, s.src) end
        end
        -- 装药知道的（12-01）照战雷：装甲没炸开，车里的人没事——只有敞篷 / 没装甲的车外面露着的人按冲击波压力挨（W.OPEN）；
        --   不知道装药的照老办法（装甲薄于 20 毫米震伤炸点附近的人）
        if not heOn and mm < 20 then for _, c in ipairs(S.crew) do if (W.center(d, yaw, c.it) - p).Magnitude < a.blast * M * 0.5 then hurt(e, c, 35, out, s.src) end end end
      end
      if tnt and (a.t == "he" or a.t == "ce") and sub ~= "hesh" and overpress(e, tnt, p, nil, out, s.src) > 0 then
        flags.ovp, rr.ovp, xr.ovp = true, true, ovpInfo(tnt, p)
      end
      if a.t == "ce" then   -- 破甲 / 射流弹没打穿：射流钻进装甲里一小截就没劲了（客户端画一小段亮光、一团火花）
        G.fx({ k = "wtJet", p = res.Position, d = vel, len = 0.5 * M, pen = false, big = a.jet or nil })
      end
      after(e, s.src, rr, flags)   -- 12-01：先判（超压可能把敞篷车的人打光了），再发命中——命中提示、X 光写得出「已击毁」
      sendHit(e, s, rr, out, xr)
      return true
    end
    rr.r = "pen"
    hole(e, res, vel, "pen", zone)
    external(e, p, 60, out, s.src)
    local flags = {}
    local vImp = (s.vel and s.vel.Magnitude or 0) / M   -- 撞击速度（米 / 秒，飞了一路掉过速的）
    local fxs = SUBFX[sub] or FX0
    local comps = tnt and {} or nil   -- 弹芯 / 破片 / 炸开打到了哪几个舱（超压只算这些舱）
    local ph = inside(e, a, p, dir, pen, eff, vImp, out, flags, s.src, seed, sub, comps, heOn)
    local burstAt = (sub == "aphe") and ph and ph.burst and ph.burst.p or nil   -- 穿甲爆破弹在车里炸开的那一点（底座系）
    -- 超压（12-01，战雷：只有炸药的高爆效应算）：杀爆弹炸开了这块装甲——炸点就是命中点；破甲弹的装药也炸得开这块（薄皮车：高爆穿深 ≥ 这一面）——同样；
    --   穿甲爆破弹在车里炸开、装药够 170 克 TNT——炸点在车里。都不是的：敞篷车外面露着的人照样挨（车外炸）
    local ovpAt = nil
    if heOn or (tnt and a.t == "ce" and W.hePen(tnt) >= mm) then ovpAt = p
    elseif tnt and sub == "aphe" and burstAt and tnt >= W.OP.apheMin then ovpAt = burstAt end
    if ovpAt == p then comps = gate(d, yaw, zone, p, pen, comps) end
    if tnt and sub ~= "hesh" then
      local at = ovpAt or p
      if overpress(e, tnt, at, ovpAt and comps or nil, out, s.src) > 0 then flags.ovp, rr.ovp, xr.ovp = true, true, ovpInfo(tnt, at) end
    end
    xr.core = (a.core or 0) * math.clamp(0.55 + (pen - eff) / 350, 0.55, 1.5) * fxs.core
    -- 车里的物理（WtPhys）：客户端 X 光按同样的输入重算一遍，画出来的弹芯、破片路径和这里算伤害的一模一样（数照原样给，不取整）
    xr.ph = { pen = pen, eff = eff, v = vImp, fn = fxs.n, fh = fxs.half, p0 = a.p0, t = a.t }
    local mp = ph and ph.main and ph.paths[ph.main]
    if mp and #mp.pts >= 2 then xr.core = (mp.pts[2] - mp.pts[1]).Magnitude / M end   -- 弹芯 / 射流真走的第一段有多长（米）
    if a.t == "ce" then   -- 金属射流：从命中点顺着来向钻进车里（客户端 WtHud 画一道白热的射流、一圈火花；X 光里画成亮青白线）
      xr.jet = true
      xr.big = a.jet or nil   -- 专门的金属射流弹：X 光动画里射流更粗、熔珠更多
      G.fx({ k = "wtJet", p = res.Position, d = vel, len = xr.core * M, pen = true, big = a.jet or nil })
    end
    rr.wp = res.Position
    after(e, s.src, rr, flags)
    sendHit(e, s, rr, out, xr)
    return true
  end

  -- 别的伤害（炸弹、炮弹落在旁边、地雷、溅射、航炮扫射……）：Ents.lua damageEnt 交到这里，不直接扣血。
  --   按这一下占这类车满血的几成（frac）分到车外的零件（履带、炮管）和里面（乘员、发动机），够大就整车完
  function G.wtGeneric(e, amt, src, pos)
    local S = e.wt
    if not S or not e.alive or amt <= 0 then return end
    local cat = Config.VehicleCats[e.def.cat]
    local frac = amt / math.max(1, (cat and cat.hp) or 1000)
    -- 这一下是知道装药的爆炸（Ents.lua G.explode 设的 G.wtBlast，12-01）：里面按战雷的高爆效应、破片、超压算（nearBlast），不再按「伤害占满血几成」
    local B = G.wtBlast
    local tnt = (B and pos and B.tnt) or nil
    if frac < 0.015 and not tnt then return end
    local out = {}
    local d = e.def
    local yaw = e.ty or 0
    local p = pos and baseOf(e):PointToObjectSpace(pos) or nil
    -- 车外：离炸点近的履带、炮管
    if frac >= 0.015 then
      for _, c in ipairs(S.mods) do
        if c.it.ext then
          local near = p and (W.center(d, yaw, c.it) - p).Magnitude < 4 * M or (not p and math.random() < 0.5)
          if near then hurt(e, c, 220 * frac, out, src) end
        end
      end
    end
    if tnt and p then
      -- 战雷式近炸：重装甲炸不开、破片打不穿就只伤车外；炸开 / 打穿了破片钻进去，进了哪个舱哪个舱的人挨超压；敞篷车外面的人直接挨
      local flags = {}
      local seed = math.floor((pos.X * 13 + pos.Z * 7 + now() * 97) % 100000) + 1
      local nb = nearBlast(e, tnt, p, out, flags, src, seed)
      local rr = { r = nb.breach and "pen" or "blast", pen = math.max(nb.heP, nb.frP), eff = nb.T }
      if nb.ovp > 0 then flags.ovp, rr.ovp = true, true end
      if #out > 0 or flags.ammo or flags.ammoFire or flags.fire then
        after(e, src, rr, flags)
        local g = nb.g
        local xr = nil
        if nb.breach or rr.ovp then   -- X 光：炸点那一侧的装甲上一团（客户端按杀爆画），两个红球是超压的范围
          xr = { p = { g.pc.X, g.pc.Y, g.pc.Z }, d = { g.dir.X, g.dir.Y, g.dir.Z }, ty = yaw, seed = seed, half = (nb.breach == "he") and 40 or 25,
            n = nb.n, core = 0, zone = g.zone, face = g.face, sub = "he", bl = math.clamp(1.2 * W.cbrt(tnt), 1, 6),
            near = math.floor(g.rM * 10 + 0.5) / 10, ovp = rr.ovp and ovpInfo(tnt, p) or nil }
        end
        sendHit(e, { src = src }, rr, out, xr)
      end
      if frac >= 1.2 and e.alive then destroy(e, src, "crew") end   -- 一下打满一个多满血（重磅炸弹直接砸中）：整车完
      return
    end
    -- 里面（不知道装药的老办法）：薄皮车按比例伤，重装甲车只有很大的一下（frac 过半）才震伤里面
    local P0 = W.prof(d)
    local roof = (P0.hull.t and P0.hull.t[1]) or 20
    local inK = (roof < 25) and 1 or math.clamp((frac - 0.35) * 1.6, 0, 1)
    if inK > 0 then
      local flags = {}
      for _, c in ipairs(S.crew) do if math.random() < 0.6 then hurt(e, c, 160 * frac * inK, out, src) end end
      for _, c in ipairs(S.mods) do
        if not c.it.ext and math.random() < 0.5 then
          hurt(e, c, 180 * frac * inK, out, src)
          if (c.it.k == "ammo" or c.it.k == "ammoH") and math.random() < 0.25 * inK then flags.ammo, flags.ammoK = true, c.it.k end
          if c.it.k == "engine" and math.random() < 0.2 * inK then flags.fire = true end
        end
      end
      local rr = { r = "pen" }
      after(e, src, rr, flags)
      if #out > 0 then
        if not rr.kill then msgTo(e, { op = "wtHurt", r = "blast", parts = out, fire = rr.fire }) end
        local P = src and src.P
        if P and P.pl and G.P[P.pl] == P then G.R.Drive:FireClient(P.pl, { op = "wtHit", id = e.id, veh = d.id, r = "blast", kill = rr.kill, why = rr.why, fire = rr.fire, parts = out }) end
      end
    elseif #out > 0 then
      G.wtPush(e)
      msgTo(e, { op = "wtHurt", r = "blast", parts = out })
    end
    if frac >= 1.2 and e.alive then destroy(e, src, "crew") end   -- 一下打满一个多满血（重磅炸弹直接砸中）：整车完
  end

  -- 撞车、摔落（用户「把123做掉」③，Armor.lua 验过以后调）：这一下车身的速度变化 dv（米 / 秒）按 VehCollide.impactPlan 伤——
  --   行走部分（履带、负重轮、悬挂：侧面撞的只伤那一边，正面 / 后面撞两边各七成，摔下来两边一样）、传动、发动机、每个乘员震伤（0.7～1.3 倍随机）；
  --   乘员剩不到一半（after）、或者 dv 过了 kill 就整车完。kind："ram" / "fall"；src：撞它的那一边（摔落、撞残骸是 nil）；pos：撞在哪（世界坐标）
  --   给车里的人发 wtHurt（r = ram / fall：「撞车：左履带损毁 · 驾驶员重伤」）；撞车的那一方（真人）发 wtHit（命中提示「撞击」）
  local VCm = require(RS:WaitForChild("VehCollide"))
  function G.wtImpact(e, dv, src, kind, pos)
    if not e or not e.alive or type(dv) ~= "number" or dv ~= dv or dv <= 0 then return nil end
    local plan = VCm.impactPlan(kind, dv)
    local S = e.wt
    if not S then   -- 不是战雷式伤害的车：按满血的几成扣（乘员那一项当整车）
      local cat = Config.VehicleCats[e.def and e.def.cat or ""]
      local amt = (plan.kill and 1e6) or ((plan.cr + plan.tx * 0.5) / 100 * ((cat and cat.hp) or 1000) * 0.5)
      if amt > 0 then
        G.wtRaw = true
        pcall(G.damageEnt, e, amt, src)
        G.wtRaw = false
      end
      return nil
    end
    local out = {}
    if plan.tr > 0 then
      local side = nil
      if kind == "ram" and typeof(pos) == "Vector3" then   -- 撞在侧面（不在车头、车尾那一截）：只伤那一边
        local lp = baseOf(e):PointToObjectSpace(pos)
        if math.abs(lp.Z) < e.def.L * 0.3 and math.abs(lp.X) > e.def.W * 0.25 then side = (lp.X > 0) and "trackR" or "trackL" end
      end
      if side then hurt(e, S.byK[side], plan.tr, out, src)
      else
        local k = (kind == "ram") and 0.7 or 1
        hurt(e, S.byK.trackL, plan.tr * k, out, src)
        hurt(e, S.byK.trackR, plan.tr * k, out, src)
      end
    end
    if plan.tx > 0 then hurt(e, S.byK.trans, plan.tx, out, src) end
    if plan.en > 0 then hurt(e, S.byK.engine, plan.en, out, src) end
    if plan.cr > 0 then
      for _, c in ipairs(S.crew) do hurt(e, c, plan.cr * (0.7 + 0.6 * math.random()), out, src) end
    end
    local res = { r = kind }
    -- 车里的人先知道（撞毁了车里的人就下车了：Armor.lua 的 onDeath）
    if #out > 0 then msgTo(e, { op = "wtHurt", r = kind, parts = out }) end
    if plan.kill then
      res.kill, res.why = true, "crew"
      destroy(e, src, "crew")
    else
      after(e, src, res, {})   -- 乘员剩不到一半整车完；状态写回属性、关键位空了换人
    end
    local P = src and src.P
    if kind == "ram" and P and P.pl and G.P[P.pl] == P and (#out > 0 or res.kill) then
      G.R.Drive:FireClient(P.pl, { op = "wtHit", id = e.id, veh = e.def.id, r = "ram", kill = res.kill, why = res.why, parts = out, tk = e.treeKey })
    end
    G.wtImpacts = (G.wtImpacts or 0) + 1   -- 测试用
    G.wtImpactLast = { id = e.id, kind = kind, dv = dv, parts = out, kill = res.kill }
    return out, res
  end

  ---------------------------------------------------------------- 每 0.25 秒：起火、维修、换位

  local acc = 0
  RunService.Heartbeat:Connect(function(dt)
    acc += dt
    if acc < 0.25 then return end
    local step = acc
    acc = 0
    local t = now()
    for _, e in ipairs(G.vehicles or {}) do
      local S = e.wt
      if S and e.alive then
        local changed = false
        if S.fireT then   -- 着火：每秒有机会烧伤一个乘员、烧发动机；烧够了自己灭
          local af = S.ammoFireT ~= nil   -- 弹药架起火：烧得凶，乘员挨烧快
          if math.random() < (af and 0.6 or 0.18) * step then
            local c = S.crew[math.random(1, #S.crew)]
            local out = {}
            hurt(e, c, af and 26 or 18, out, e.lastHitBy)
            if #out > 0 then msgTo(e, { op = "wtHurt", r = "fire", parts = out, fire = true }) end
          end
          local eng = S.byK.engine
          if eng and eng.hp > 0 and not af then eng.hp = math.max(0, eng.hp - 4 * step) end
          if af and S.ammoBoomT and t >= S.ammoBoomT then
            -- 弹药架起火没及时灭：殉爆（弹架打空了不炸，火照旧烧）
            S.ammoFireT, S.ammoBoomT = nil, nil
            local rl = G.wtRackLeft and select(1, G.wtRackLeft(e, "ammo"))
            if rl == nil or rl > 0 then
              destroy(e, e.lastHitBy, "ammo")
              changed = false
            end
          end
          if e.alive and t > (S.fireUntil or 0) then
            S.fireT = nil
            S.ammoFireT, S.ammoBoomT = nil, nil
            msgTo(e, { op = "wtFireOut" })
          end
          changed = true
          if e.alive and (alive(S) * 2 < S.total or alive(S) == 0) then destroy(e, e.lastHitBy, "fire") end
        end
        local still = stopped(e, t)
        S.still = still and (S.still or 0) + step or 0
        if S.fixT then
          if still then S.fixP = (S.fixP or 0) + step end   -- 车停稳了才往前走
          if (S.fixP or 0) >= (S.fixN or 12) then   -- 修好：坏了、毁了的模块都修到能用（六成），乘员救不回来
            S.fixT = nil
            for _, c in ipairs(S.mods) do if c.hp < c.max * 0.6 then c.hp = c.max * 0.6 end end
            msgTo(e, { op = "wtFixed" })
          end
          changed = true
        elseif S.byK.trackL or S.byK.trackR then
          -- 履带断了：停稳三秒，车组自己下去接（12-27 照战雷：官方更新说明「Track repairs begin automatically … if the vehicle remains
          --   stationary for a few seconds」）；比按 Y 修慢四成，炮照打；着火先不接。电脑开的车同样（原来断了就一直停在那）
          local l, r = S.byK.trackL, S.byK.trackR
          local n = ((l and l.hp <= 0) and 1 or 0) + ((r and r.hp <= 0) and 1 or 0)
          if n == 0 then
            if S.trkP then S.trkP = nil setTrk(e, nil) end
          elseif not S.fireT and S.still >= 3 then
            local need = (4 + 3 * n) * 1.4 * repK(e)
            S.trkP = (S.trkP or 0) + step
            if S.trkP >= need then
              S.trkP = nil
              for _, c in ipairs({ l, r }) do if c.hp < c.max * 0.6 then c.hp = c.max * 0.6 end end
              setTrk(e, nil)
              msgTo(e, { op = "wtFixed", trk = true })
              changed = true
            elseif e.driver and e.driver.pl then setTrk(e, S.trkP / need, need) end
          elseif e.trkOn then setTrk(e, nil) end
        end
        if S.swap and t >= S.swap.t then   -- 别的乘员顶上关键位
          local sw = S.swap
          S.swap = nil
          local c = S.seat[sw.from]
          if c and c.hp > 0 and S.seat[sw.role] and S.seat[sw.role].hp <= 0 then
            local dead = S.seat[sw.role]
            S.seat[sw.role], S.seat[sw.from] = c, dead
            c.seat, dead.seat = sw.role, sw.from
            msgTo(e, { op = "wtSwapped", role = sw.role, from = sw.from })
          end
          scheduleSwap(e)
          changed = true
        end
        if changed and e.alive then G.wtPush(e) end
      end
    end
  end)

  -- 车里的人：维修（Y 一下，停稳了修，期间不能开炮）、灭火（有冷却）
  local function myVeh(P)
    local e = P and P.vehicle
    if e and e.wt and e.alive and (e.driver == P or table.find(e.pass or {}, P)) then return e end
    return nil
  end
  function G.ACT.wtFix(P)
    local e = myVeh(P)
    if not e then return end
    local S = e.wt
    if S.fixT then S.fixT = nil G.wtPush(e) return end   -- 再按一次取消
    local any = false
    for _, c in ipairs(S.mods) do if c.hp < c.max * 0.6 then any = true end end
    if not any then G.msg(P.pl, "info", "wt.noFix") return end
    S.fixT = now()
    S.fixN = fixTime(e)
    S.fixP = math.min(S.trkP or 0, 3)   -- 履带已经接了一半的接着算
    S.trkP = nil
    setTrk(e, nil)
    G.wtPush(e)
  end
  function G.ACT.wtExt(P)
    local e = myVeh(P)
    if not e then return end
    local S = e.wt
    if not S.fireT then return end
    -- 12-04 照战雷：灭火器原厂一次，研究了「改进型灭火设备」两次（e.extLeft，Tech.lua applyFx 写；在己方据点里补回来）；
    --   没走科技树出来的车（e.extLeft 是 nil）照原来只看冷却
    if e.extLeft and e.extLeft <= 0 then G.msg(P.pl, "bad", "wt.extNone") return end
    if now() < (S.extT or 0) then G.msg(P.pl, "bad", "wt.extCd", math.ceil(S.extT - now())) return end
    S.fireT, S.ammoFireT, S.ammoBoomT = nil, nil, nil
    S.extT = now() + EXT_CD
    if e.extLeft then
      e.extLeft -= 1
      if e.model then e.model:SetAttribute("ExtN", e.extLeft) end
    end
    msgTo(e, { op = "wtFireOut", ext = true })
    if G.fx then G.fx({ k = "ext", id = e.id }) end   -- 谁都看得见：动力舱、舱口喷出来的灭火剂（客户端 VehFx.lua）
    G.wtPush(e)
  end

  ---------------------------------------------------------------- 配弹、待发弹架（用户 11-25「全部都做」④）
  --   战雷：出车前选每种弹带几发（少带弹 = 少殉爆）；待发弹架（自动装弹机的转盘、西方坦克的炮塔尾舱）里的弹装得快，
  --   打空了装填手从车体弹架里拿、慢很多；不开炮的时候装填手把待发弹架补满。弹架打空了，打中它也不会殉爆。
  --   e.amL[wid] = { 弹种 = 几发 }（加起来 = st.mag + st.reserve）；e.rdy / e.rdyCap 待发弹架；属性 AmL、Rdy、RdyCap、RdyK 给客户端
  local BALs = require(RS:WaitForChild("Ballistics"))
  local VDa = require(RS:WaitForChild("VehDefs"))
  local SPLIT = { 5, 3, 2, 1, 1 }   -- 默认配弹：第一种五成多，往后越来越少
  local function mainGun(e)
    for _, wid in ipairs(e.def.weapons or {}) do
      local w = VDa.W[wid]
      if w and w.kind == "shell" and BALs.GUN[wid] and e.wst and e.wst[wid] then return wid, w, e.wst[wid] end
    end
    return nil
  end
  local function pushAmmo(e)
    if not e.model then return end
    -- 每件能换弹的武器（主炮的弹种、BMPT「攻击-T」的两种导弹）都写进 AmL（弹种的键不重复）
    local bits = {}
    for _, wid in ipairs(e.def.weapons or {}) do
      local L = BALs.GUN[wid] and e.amL and e.amL[wid]
      if L then for _, k in ipairs(BALs.gunList(wid, e.def.id)) do table.insert(bits, k .. ":" .. (L[k] or 0)) end end
    end
    if #bits > 0 then e.model:SetAttribute("AmL", table.concat(bits, ",")) end
    if e.rdyCap then
      e.model:SetAttribute("Rdy", e.rdy)
      e.model:SetAttribute("RdyCap", e.rdyCap)
      e.model:SetAttribute("RdyK", (e.rdy > 0) and 1 or e.rdyEmptyK)
    end
  end
  -- 防护套件（WtMods.KIT，12-04）：这辆车装了哪几套——装甲各面加的毫米数记在车上（e.wtArmorAdd[区][面] = { 动能, 破甲 }），
  --   算等效厚度的地方（下面 armorOf）加上去；属性 Kits 给客户端（穿深指示、X 光资料卡）
  local WMk = require(RS:WaitForChild("WtMods"))
  function G.wtKitArmor(e, kits)
    if not kits or #kits == 0 then e.wtArmorAdd = nil return end
    local add = {}
    for _, k in ipairs(kits) do
      local K = WMk.KIT[k]
      for zone, faces in pairs((K and K.armor) or {}) do
        add[zone] = add[zone] or {}
        for face, v in pairs(faces) do
          local a = add[zone][face] or { 0, 0 }
          add[zone][face] = { a[1] + v[1], a[2] + v[2] }
        end
      end
    end
    e.wtArmorAdd = add
    if e.model then e.model:SetAttribute("Kits", table.concat(kits, ",")) end
  end
  -- 这辆车研究过哪几种弹（Ballistics.usable / canUse 的 got）：没走科技树出来的车（e.wtFx 是 nil）不限；走科技树的按研究了的那几项改装
  function G.wtGot(e)
    local fx = e and e.wtFx
    if not fx then return nil end
    return fx.shells or {}
  end
  -- P：出车的人（他在机库里配的弹，P.wtAmmo[科技树的键 / 型号]）；nil 按默认配
  --   每件能换弹的武器各配一份（11-29：BMPT「攻击-T」四发里几发串联、几发温压，同战雷）；待发弹架只管主炮
  local function ammoInitOne(e, P, wid, main)
    local w, st = VDa.W[wid], e.wst[wid]
    if not (w and st and BALs.GUN[wid]) then return end
    local cap = (w.mag or 1) + (w.reserve or 0)
    -- 科技树改装（12-04 照战雷）：这辆车的这门炮打哪几种弹照战雷那辆车的弹药表，要研究的那几种研究了才带得上（e.wtFx.shells）；
    --   没走科技树出来的车（电脑车、老模式：e.wtFx 是 nil）整张表都能带
    local usable = BALs.usable(wid, e.def.id, G.wtGot(e))
    local key = e.treeKey or e.def.id
    local want = P and P.wtAmmo and P.wtAmmo[key]
    local L = {}
    local sum = 0
    if type(want) == "table" then
      for _, k in ipairs(usable) do
        local n = math.max(0, math.floor(tonumber(want[k]) or 0))
        n = math.min(n, cap - sum)
        L[k] = n
        sum += n
      end
    end
    if sum <= 0 then   -- 没配过：按默认比例配满（首发弹最多，别的照弹药表的顺序，烟幕弹最后：Ballistics.loadOrder）
      local order = BALs.loadOrder(wid, e.def.id, G.wtGot(e)) or usable
      local tw = 0
      for i = 1, #order do tw += SPLIT[i] or 1 end
      sum = 0
      for i, k in ipairs(order) do
        L[k] = math.floor(cap * (SPLIT[i] or 1) / tw)
        sum += L[k]
      end
      L[order[1]] += cap - sum
      sum = cap
    end
    e.amL = e.amL or {}
    e.amL[wid] = L
    e.amL0 = e.amL0 or {}
    e.amL0[wid] = table.clone(L)   -- 配好的数（据点补给按它补；每件武器一份）
    st.mag = math.min(w.mag or 1, sum)
    st.reserve = sum - st.mag
    if not main then return end
    local lay = W.prof(e.def).lay
    if lay == "e3" or lay == "w4" or lay == "b3" then
      local auto = lay == "e3" or lay == "b3"
      e.rdyCap = e.def.rdyN or (auto and 22 or 15)   -- 转盘 / 尾舱自动装弹机 22 发左右（勒克莱尔 22）；西方坦克炮塔尾舱的待发弹 15 发左右
      e.rdyEmptyK = auto and 3 or 1.7                  -- 打空了：自动装弹机的车靠人从车体里拿（很慢）；装填手从车体弹架拿（慢七成）
      e.rdy = math.min(e.rdyCap, st.reserve)
    end
  end
  function G.wtAmmoInit(e, P)
    if not e or not e.alive or not e.wst then return end
    local mainW = mainGun(e)
    for _, wid in ipairs(e.def.weapons or {}) do
      if BALs.GUN[wid] then ammoInitOne(e, P, wid, wid == mainW) end
    end
    pushAmmo(e)
  end
  -- Armor.lua 开火：这种弹还有吗（打光了换还有的那一种；一发都没有返回 false）
  function G.wtAmmoTake(e, wid, am)
    local L = e.amL and e.amL[wid]
    local vid, got = e.def.id, G.wtGot(e)
    local list = BALs.gunList(wid, vid)
    if not L or not list then return am end
    am = am or BALs.default(wid, vid, got)
    local function usable(k) return table.find(list, k) ~= nil and BALs.canUse(wid, vid, got, k) end
    if (L[am] or 0) <= 0 or not usable(am) then
      local alt = nil
      for _, k in ipairs(list) do if usable(k) and (L[k] or 0) > 0 then alt = k break end end
      if not alt then return false end
      am = alt
    end
    L[am] -= 1
    pushAmmo(e)
    return am
  end
  -- Armor.lua 开完一炮：下一发从哪拿——待发弹架还有就照常装，空了慢 rdyEmptyK 倍
  function G.wtRackK(e)
    if not e.rdyCap then return 1 end
    e.lastShot = now()
    local k = 1
    if e.rdy > 0 then e.rdy -= 1 else k = e.rdyEmptyK end
    pushAmmo(e)
    return k
  end
  -- 据点补给补回来的弹（⑧）：补给哪一种——离配好的数差得最多的那种
  function G.wtAmmoRefill(e, wid, add)
    local L = e.amL and e.amL[wid]
    if not L then return end
    -- 一发一发补给离配好的数差得最多的那种（BMPT 的四枚导弹：打了一串联一温压，补回来还是一串联一温压）
    local L0 = (e.amL0 and e.amL0[wid]) or {}
    for _ = 1, math.max(0, math.floor(add or 0)) do
      local best, bk = -math.huge, nil
      local gl = BALs.gunList(wid, e.def.id)
      for _, k in ipairs(gl) do
        if L[k] ~= nil and (L0[k] or 0) - L[k] > best then best, bk = (L0[k] or 0) - L[k], k end
      end
      bk = bk or gl[1]
      L[bk] = (L[bk] or 0) + 1
    end
    pushAmmo(e)
  end
  -- 车体弹架往待发弹架补（不开炮的时候）：据点补给那个每秒的循环里调
  local function rackStep(e)
    if not e.rdyCap or e.rdy >= e.rdyCap then return end
    local wid, w, st = mainGun(e)
    if not wid then return end
    local hull = st.reserve - e.rdy
    local t = now()
    if hull <= 0 or t - (e.lastShot or -99) < (w.rate or 6) * 1.5 or t < (e.rdyNext or 0) then return end
    e.rdy += 1
    e.rdyNext = t + (w.rate or 6) * ((e.rdyEmptyK >= 3) and 2 or 1.2)
    pushAmmo(e)
  end
  -- 这一块弹架里现在有几发、满的时候几发（打中弹架算殉爆用）
  local function rackLeft(e, k)
    if not e.rdyCap then return nil end
    local wid, w, st = mainGun(e)
    if not wid then return nil end
    if k == "ammo" then return e.rdy, e.rdyCap end
    local full = (w.mag or 1) + (w.reserve or 0) - e.rdyCap
    return math.max(0, st.reserve - e.rdy), math.max(1, full)
  end
  G.wtRackLeft = rackLeft
  -- 机库里配弹（客户端 WtAmmo.lua）：key 科技树的键（或型号），counts = { 弹种 = 几发 }；这一局内记着，下次出这辆车用
  function G.ACT.wtAmmoSet(P, key, counts)
    if type(key) ~= "string" or type(counts) ~= "table" then return end
    local c = {}
    local n = 0
    for k, v in pairs(counts) do
      if type(k) == "string" and BALs.AMMO[k] and type(v) == "number" then c[k] = math.clamp(math.floor(v), 0, 1000) n += 1 end   -- 1000：BMPT 的弹带一共 850 发
      if n > 12 then break end
    end
    P.wtAmmo = P.wtAmmo or {}
    P.wtAmmo[key] = c
  end

  ---------------------------------------------------------------- 据点里补给（用户 11-25「全部都做」⑧）
  --   战雷：停在自己这队占着的据点里，弹药一发一发补回来、阵亡的乘员一个个补上。这里：车停着（一秒里挪不到 3 格）、
  --   在己方占着的据点圈里（占领圈的 1.6 倍）——每 4 秒补一发炮弹（机枪、机关炮一次补一个弹匣），每 10 秒补一个阵亡的乘员
  local SUP = { r = 1.6, ammoT = 4, crewT = 10, still = 3 }
  local VDs = require(RS:WaitForChild("VehDefs"))
  local function inOwnPoint(e, p)
    local CC = Config.Capture or { r = 70, height = 45 }
    local R2 = (CC.r * SUP.r) ^ 2
    for _, s in pairs(G.points or {}) do
      if s.owner == e.team and not s.locked then
        local dx, dz = p.X - s.x, p.Z - s.z
        if dx * dx + dz * dz < R2 and math.abs(p.Y - (s.y or p.Y)) < (CC.height or 45) then return true end
      end
    end
    return false
  end
  -- 补回来的乘员坐到空着的位子上（之前别人顶上去了的，就补顶上去那个人原来的位子）
  local function seatFor(S, c)
    for _, x in ipairs(S.crew) do
      local r = x.role
      local cur = S.seat[r]
      if not cur or cur.hp <= 0 or cur == c then return r end
    end
    return c.role
  end
  -- 车上属性 WtRearm = 1：正停在自己的据点里、弹还没补满（客户端 WtTank 底下一直写「补给中」；12-01 夜：原来只在补进来那一下弹一行提示）
  local function setRearm(e, on)
    local m = e.model
    if m and (m:GetAttribute("WtRearm") == 1) ~= on then m:SetAttribute("WtRearm", on and 1 or nil) end
  end
  local function ammoShort(e)
    for wid, st in pairs(e.wst or {}) do
      local w = VDs.W[wid]
      if w and st.mag + st.reserve < (w.mag or 0) + (w.reserve or 0) then return true end
    end
    return false
  end
  local function supplyStep(e)
    local p = e.root.CFrame.Position
    local moved = e.supP and (p - e.supP).Magnitude or 99
    e.supP = p
    if moved > SUP.still or not inOwnPoint(e, p) then e.supA, e.supC = nil, nil setRearm(e, false) return end
    setRearm(e, ammoShort(e))
    local t = now()
    e.supA = e.supA or (t + SUP.ammoT)
    e.supC = e.supC or (t + SUP.crewT)
    local gotAmmo, gotCrew = false, nil
    if t >= e.supA then
      e.supA = t + SUP.ammoT
      for wid, st in pairs(e.wst or {}) do
        local w = VDs.W[wid]
        if w then
          local full = (w.mag or 0) + (w.reserve or 0)
          if st.mag + st.reserve < full then
            local add = (w.kind == "shell" and (w.mag or 1) <= 1) and 1 or (w.mag or 1)   -- 主炮一发一发，机枪 / 机关炮一个弹匣
            local before = st.mag + st.reserve
            st.reserve = math.min(full - st.mag, st.reserve + add)
            if G.wtAmmoRefill then G.wtAmmoRefill(e, wid, st.mag + st.reserve - before) end   -- ④ 配弹：按弹种记的也补（补进来几发记几发）
            if G.loadVisRefill then G.loadVisRefill(e, wid) end   -- 发射架上看得见的弹（M270 发射箱、M-SHORAD 的毒刺 / 地狱火）：打空了的马上装上、车模复原
            gotAmmo = true
          end
        end
      end
    end
    local S = e.wt
    -- 12-04 照战雷：乘员补充是一项改装——研究了才能在据点里补人，一条命补一个（e.crewRepN）；没走科技树出来的车照原来一个个补
    local fxC = e.wtFx
    local crewOk = not (fxC and fxC.shells) or (fxC.crewRep and (e.crewRepN or 0) < 1)
    if fxC and e.extLeft and fxC.extN and e.extLeft < fxC.extN and t >= e.supC then   -- 灭火器在据点里补满
      e.extLeft = fxC.extN
      if e.model then e.model:SetAttribute("ExtN", e.extLeft) end
    end
    if S and t >= e.supC and crewOk then
      e.supC = t + SUP.crewT
      for _, c in ipairs(S.crew) do
        if c.hp <= 0 then
          e.crewRepN = (e.crewRepN or 0) + 1
          c.hp = c.max
          local r = seatFor(S, c)
          c.seat = r
          S.seat[r] = c
          gotCrew = r
          break
        end
      end
      if gotCrew then G.wtPush(e) end
    end
    if gotAmmo or gotCrew then msgTo(e, { op = "wtSupply", ammo = gotAmmo or nil, crew = gotCrew }) end
  end
  -- 据点补给只在开战以后；待发弹架回补（④）开战以后、还有试驾的车什么时候都补——真游戏开着匹配，机库里试驾时这一局还在「匹配中」，
  --   原来试驾打空待发弹架（15 / 22 发）以后一直不回补，后面每一发都按从车体弹架拿的慢速装（试驾审查 3；同 a03a290 放开试驾开火那几处）
  task.spawn(function()
    while true do
      task.wait(1)
      local battle = G.round and G.round.phase == "battle" and G.points
      for _, e in ipairs(G.ents) do
        if not battle and e.model and e.model:GetAttribute("WtRearm") ~= nil then e.model:SetAttribute("WtRearm", nil) end   -- 不在开战阶段了：补给提示收掉
        if (battle or e.testDrive) and e.alive and e.wst and e.root and not e.air and not e.sea and (e.cat == "armor" or e.cat == "light") then
          if battle then
            local okS, err = pcall(supplyStep, e)
            if not okS then warn("[战雷] 据点补给出错：" .. tostring(err)) end
          end
          pcall(rackStep, e)   -- ④ 不开炮的时候补待发弹架
        end
      end
    end
  end)
end

return Wt

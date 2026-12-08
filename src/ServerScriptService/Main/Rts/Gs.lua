--!optimize 2
-- 大战略（服务器）——一局：时间、经济（资源、民用工厂建设、军用工厂生产线、效率）、人力、政治点数、法令、科技、国策、网络和命令。
--   部队、战斗、战争在 GsWar.lua；电脑在 GsAI.lua。设计见 docs/gs_design.md。
--   一个服务器同一时间一局（单人对电脑为主）；首都里点「大战略」开局（或者回到正在打的那一局）。
--   每个钟头：部队移动、战斗（GsWar）；每天 0 点：资源、建设、生产、科技、国策、人力、政治点数、训练、补员、电脑、投降检查
local Gs = {}

function Gs.init(S)
  local RS = game:GetService("ReplicatedStorage")
  local Players = game:GetService("Players")
  local RunService = game:GetService("RunService")
  local G = require(RS:WaitForChild("GsDefs"))
  local GM = require(RS:WaitForChild("GsMap"))
  local floor, max, min = math.floor, math.max, math.min

  local X = { on = false, G = G, GM = GM }
  S.gs = X
  X.S = S

  -- 远程事件：Gs（服务器 → 客户端）、GsCmd（客户端 → 服务器）
  local folder = RS:FindFirstChild("RtsRemotes")
  if not folder then
    folder = Instance.new("Folder")
    folder.Name = "RtsRemotes"
    folder.Parent = RS
  end
  local R = {}
  for _, name in ipairs({ "Gs", "GsCmd" }) do
    local r = folder:FindFirstChild(name)
    if not r then
      r = Instance.new("RemoteEvent")
      r.Name = name
      r.Parent = folder
    end
    R[name] = r
  end
  X.R = R

  local function ev(e) X.events[#X.events + 1] = e end
  X.ev = ev

  ---------------------------------------------------------------- 开一局

  -- cfg = { seed, player = Player 或 nil, name, color = {r, g, b}, camp = "west" / "east" }（玩家国家的名字、颜色、阵营用首都的）
  function X.start(cfg)
    cfg = cfg or {}
    local seed = tonumber(cfg.seed) or Random.new(os.time() % 100000):NextInteger(1, 90000)
    local m = GM.new(seed)
    X.map = m
    X.seed = seed
    X.hour = 0
    X.speed = 2
    X.paused = true
    X.events = {}
    X.wars = {}
    X.divs = {}
    X.nextDiv = 1
    X.battles = {}
    X.provCtrl, X.provOwner = {}, {}
    X.forts = {}
    X.stl = {}   -- 地区的动态数据（建筑等级）
    X.N = {}
    X.over = nil
    X.provDirty, X.stlDirty, X.goneDivs = {}, {}, {}
    if X.onStart then X.onStart() end
    -- 地区
    for _, st in ipairs(m.S) do
      X.stl[st.id] = { civ = st.civ, mil = st.mil, infra = st.infra, aa = st.aa, owner = st.nation }
      for _, p in ipairs(st.provs) do
        X.provOwner[p] = st.nation
        X.provCtrl[p] = st.nation
      end
    end
    -- 两个阵营：西半边的国家倾向北约、东半边倾向华约；各自最大的那国当盟主，再拉最近的两国；剩下的中立
    local cx = {}
    for _, ns in ipairs(m.NS) do
      local sx, n = 0, 0
      for _, s in ipairs(ns.states) do sx += m.S[s].ci n += 1 end
      cx[ns.id] = sx / max(1, n)
    end
    local function sizeOf(nid)
      local c = 0
      for _, s in ipairs(m.NS[nid].states) do c += #m.S[s].provs end
      return c
    end
    local leaders = {}
    for _, side in ipairs({ "west", "east" }) do
      local best, bs = nil, -1
      for _, ns in ipairs(m.NS) do
        local isW = cx[ns.id] < m.W / 2
        if (side == "west") == isW and sizeOf(ns.id) > bs then bs, best = sizeOf(ns.id), ns.id end
      end
      leaders[side] = best
    end
    local campOf = {}
    for side, lid in pairs(leaders) do
      campOf[lid] = side
      -- 最近的两个同一半边的国家
      local list = {}
      for _, ns in ipairs(m.NS) do
        if ns.id ~= lid and not campOf[ns.id] and ((cx[ns.id] < m.W / 2) == (side == "west")) then
          list[#list + 1] = { id = ns.id, d = math.abs(cx[ns.id] - cx[lid]) + math.abs(m.S[ns.seed].cj - m.S[m.NS[lid].seed].cj) }
        end
      end
      table.sort(list, function(a, b) return a.d < b.d end)
      for i = 1, min(2, #list) do campOf[list[i].id] = side end
    end
    -- 玩家：自己阵营那半边里一个中等大小、不是盟主的国家
    local pcamp = (cfg.camp == "east") and "east" or "west"
    local pnat = nil
    do
      local cands = {}
      for _, ns in ipairs(m.NS) do
        if ns.id ~= leaders.west and ns.id ~= leaders.east and ((cx[ns.id] < m.W / 2) == (pcamp == "west")) then
          cands[#cands + 1] = { id = ns.id, s = sizeOf(ns.id) }
        end
      end
      table.sort(cands, function(a, b) if a.s ~= b.s then return a.s > b.s end return a.id < b.id end)
      pnat = (cands[floor(#cands / 2) + 1] or cands[1] or { id = 3 }).id
      if cfg.player then campOf[pnat] = pcamp end
    end
    -- 名字：地图按每个国家的语言取好了（GsNames）；玩家自己的国家用首都的名字，地名换成东方式（客户端收到 init 照样换一遍）
    local names = table.clone(G.NATION_NAMES)
    local rng = Random.new(seed)
    if cfg.player and m.setCulture then m.setCulture(pnat, "east") end
    for _, ns in ipairs(m.NS) do
      local nid = ns.id
      local isP = cfg.player ~= nil and nid == pnat
      local nm = ns.name or table.remove(names, rng:NextInteger(1, #names))
      local col = G.NATION_COLORS[((nid - 1) % #G.NATION_COLORS) + 1]
      if isP then
        nm = (cfg.name and cfg.name ~= "") and cfg.name or nm
        if type(cfg.color) == "table" then col = cfg.color end
      end
      local n = {
        id = nid, name = nm, color = col, culture = ns.culture, camp = campOf[nid] or "neutral", leader = (leaders.west == nid or leaders.east == nid),
        player = isP and cfg.player or nil, ai = (not isP) and { persona = ({ "rush", "tech", "raid" })[((nid - 1) % 3) + 1] } or nil,
        capState = ns.capState, capProv = ns.capProv, dead = false,
        pp = 30, stab = 62, ws = 22, lawC = 2, lawE = 1, man = 0, manK = 1,
        techs = {}, slots = {}, nslots = G.RESEARCH_SLOTS, research = 0, techBoost = {},
        eqGen = { inf = 1, sup = 1, art = 1, at = 1, aa = 1, recon = 1 }, bat = { inf = true, art = true, at = true, aa = true,
          recon = true, eng = true, med = true, log = true, sart = true, sat = true, saa = true },
        effCap = G.EFF_CAP, consK = 1, resK = 1, prodK = 0, ground = {}, ppDay = 0,
        focus = nil, focusDone = {},
        cons = {}, lines = {}, stock = {}, tpls = {}, nextTpl = 1, training = {},
        justify = nil, stats = { lost = 0, killed = 0, captured = 0 }, war = false,
      }
      X.N[nid] = n
      -- 开局就有的技术：现代国家都有步战车、坦克；大国多一项火控
      for _, t in ipairs({ "mech1", "mbt1" }) do X.applyTech(n, t, true) end
      if sizeOf(nid) >= 28 then X.applyTech(n, "art1", true) end
      -- 预设编制
      for _, tp in ipairs(G.TEMPLATES) do
        if not tp.need or n.techs[tp.need] then X.addTemplate(n, { name = tp.name, cols = tp.cols, sup = tp.sup }) end
      end
      n.tplInit = true
      X.recalc(n)
      n.man = floor(n.manCap * 0.55)
    end
    X.player = pnat
    X.leaders = leaders
    if cfg.player then X.viewers[cfg.player] = true end
    -- 初始的仓库、生产线、部队（GsWar）
    for _, n in pairs(X.N) do
      if X.setupArmy then X.setupArmy(n) end
      X.defaultLines(n)
      n.vp0 = X.vpOf(n.id)
    end
    X.on = true
    ev({ k = "start" })
    X.pushInit()
    return pnat
  end

  ---------------------------------------------------------------- 计算：工厂、资源、人力

  -- 一个地区现在给谁干活：首府省的控制者（被占的只给五成）
  function X.stateCtrl(sid)
    local st = X.map.S[sid]
    return X.provCtrl[st.capProv]
  end
  function X.recalc(n)
    local civ, mil, pop = 0, 0, 0
    local res = { oil = 0, steel = 0, alu = 0, rare = 0 }
    for _, st in ipairs(X.map.S) do
      local dyn = X.stl[st.id]
      local ctrl = X.stateCtrl(st.id)
      if ctrl == n.id then
        local k = (dyn.owner == n.id) and 1 or 0.5
        civ += dyn.civ * k
        mil += dyn.mil * k
        local rk = (0.7 + dyn.infra * G.RES_PER_INFRA) * n.resK * k
        for r, v in pairs(st.res) do res[r] += v * rk end
        if dyn.owner == n.id then pop += st.pop end
      end
    end
    n.civ, n.mil = floor(civ), floor(mil)
    n.res = res
    n.pop = pop
    local law = G.LAW_CONS[n.lawC]
    n.manCap = floor(pop * 1000 * law.man * n.manK)
  end
  -- 胜利点：这一国开局有的、现在还自己控制着的
  function X.vpOf(nid)
    local v = 0
    for p, pr in ipairs(X.map.P) do
      if X.provOwner[p] == nid and X.provCtrl[p] == nid then v += pr.vp or 0 end
    end
    return v
  end
  -- 能盖的建筑位（地区建筑位 − 已有的工厂）
  function X.freeSlots(sid)
    local st, dyn = X.map.S[sid], X.stl[sid]
    local q = 0
    for _, n in pairs(X.N) do
      for _, c in ipairs(n.cons) do
        if c.sid == sid and G.BLD[c.kind].slot then q += 1 end
      end
    end
    return st.slots - dyn.civ - dyn.mil - q
  end

  ---------------------------------------------------------------- 科技

  function X.techCost(n, key)
    local t = G.TECH[key]
    local y = G.dateOf(X.hour or 0)
    local ahead = max(0, t.year - y)
    return t.days * (1 + G.AHEAD_PENALTY * ahead)
  end
  function X.canResearch(n, key)
    local t = G.TECH[key]
    if not t or n.techs[key] then return false, "done" end
    for _, r in ipairs(t.req or {}) do if not n.techs[r] then return false, r end end
    for _, e in ipairs(t.excl or {}) do
      if n.techs[e] then return false, e end
      for _, s in ipairs(n.slots) do if s.key == e then return false, e end end
    end
    for _, s in ipairs(n.slots) do if s.key == key then return false, "busy" end end
    return true
  end
  function X.applyTech(n, key, silent)
    local t = G.TECH[key]
    if not t or n.techs[key] then return end
    n.techs[key] = true
    local e = t.eff or {}
    for eq, g in pairs(e.eq or {}) do n.eqGen[eq] = max(n.eqGen[eq] or 0, g) end
    for _, b in ipairs(e.bat or {}) do n.bat[b] = true end
    if e.effCap then n.effCap += e.effCap end
    if e.cons then n.consK += e.cons end
    if e.res then n.resK += e.res end
    if e.prodK then n.prodK += e.prodK end
    if e.research then n.research += e.research end
    if e.manpower then n.manK += e.manpower end
    for k, v in pairs(e.ground or {}) do n.ground[k] = (n.ground[k] or 0) + v end
    if not silent then ev({ k = "tech", n = n.id, t = key }) end
    if X.onTech then X.onTech(n, key) end
  end
  function X.startResearch(n, slot, key)
    slot = floor(tonumber(slot) or 0)
    if slot < 1 or slot > n.nslots then return false end
    local ok = X.canResearch(n, key)
    if not ok then return false end
    local cur = n.slots[slot]
    n.slots[slot] = { key = key, prog = (cur and cur.key == key) and cur.prog or 0 }
    -- 国策给的「下一项这一类的研究先给 X%」
    local t = G.TECH[key]
    local b = n.techBoost[t.cat]
    if b and b > 0 then
      n.slots[slot].prog += X.techCost(n, key) * b
      n.techBoost[t.cat] = nil
    end
    return true
  end
  local function researchDay(n)
    for i = 1, n.nslots do
      local s = n.slots[i]
      if s and s.key then
        s.prog += 1 + n.research
        if s.prog >= X.techCost(n, s.key) then
          local key = s.key
          n.slots[i] = nil
          X.applyTech(n, key)
        end
      end
    end
  end

  ---------------------------------------------------------------- 国策

  -- 「加入北约 / 华约」：本来就在这个阵营里的国家算已经做完（后面的国策照样能点）
  local function focusDone(n, k)
    if n.focusDone[k] then return true end
    local f = G.FOCUS[k]
    return f ~= nil and f.eff ~= nil and f.eff.camp ~= nil and f.eff.camp ~= "neutral" and f.eff.camp == n.camp
  end
  X.focusDone = focusDone
  function X.canFocus(n, key)
    local f = G.FOCUS[key]
    if not f or focusDone(n, key) then return false end
    if n.focus then return false end
    for _, r in ipairs(f.req or {}) do if not focusDone(n, r) then return false end end
    if f.any then
      local ok = false
      for _, r in ipairs(f.any) do if focusDone(n, r) then ok = true end end
      if not ok then return false end
    end
    for _, e in ipairs(f.excl or {}) do if focusDone(n, e) or (n.focus and n.focus.key == e) then return false end end
    -- 打着仗不能换阵营
    if f.eff and f.eff.camp and n.war then return false end
    return true
  end
  function X.startFocus(n, key)
    if not X.canFocus(n, key) then return false end
    n.focus = { key = key, prog = 0 }
    return true
  end
  -- 在国内有空位的地区加工厂（先首都、再大的地区）
  local function addFactories(n, kind, count)
    local list = {}
    for _, st in ipairs(X.map.S) do
      if X.stl[st.id].owner == n.id and X.stateCtrl(st.id) == n.id then list[#list + 1] = st end
    end
    table.sort(list, function(a, b)
      if (a.id == n.capState) ~= (b.id == n.capState) then return a.id == n.capState end
      if a.slots ~= b.slots then return a.slots > b.slots end
      return a.id < b.id
    end)
    for _ = 1, count do
      for _, st in ipairs(list) do
        if X.freeSlots(st.id) > 0 then
          X.stl[st.id][kind] += 1
          X.stlDirty[st.id] = true
          break
        end
      end
    end
  end
  function X.applyFocus(n, key)
    local f = G.FOCUS[key]
    n.focusDone[key] = true
    local e = f.eff or {}
    if e.civ then addFactories(n, "civ", e.civ) end
    if e.mil then addFactories(n, "mil", e.mil) end
    if e.infra then
      local list = {}
      for _, st in ipairs(X.map.S) do
        if X.stl[st.id].owner == n.id and X.stl[st.id].infra < 5 then list[#list + 1] = st.id end
      end
      table.sort(list, function(a, b) return X.stl[a].infra < X.stl[b].infra end)
      for i = 1, min(e.infra, #list) do
        X.stl[list[i]].infra += 1
        X.stlDirty[list[i]] = true
      end
    end
    if e.pp then n.pp += e.pp end
    if e.ppDay then n.ppDay += e.ppDay end
    if e.slots then n.nslots = min(6, n.nslots + e.slots) end
    if e.research then n.research += e.research end
    if e.man then n.man += e.man * 1000 end
    if e.manK then n.manK += e.manK end
    if e.stab then n.stab = min(100, n.stab + e.stab) end
    if e.ws then n.ws = min(100, n.ws + e.ws) end
    if e.eff then n.effCap += e.eff end
    if e.res then n.resK += e.res end
    if e.tech then n.techBoost[e.tech.cat] = (n.techBoost[e.tech.cat] or 0) + e.tech.k end
    for k, v in pairs(e.ground or {}) do n.ground[k] = (n.ground[k] or 0) + v end
    if e.camp and n.camp ~= e.camp then
      n.camp = e.camp
      ev({ k = "camp", n = n.id, c = e.camp })
      -- 加入的阵营正在打仗：跟着参战
      if X.joinCampWars then X.joinCampWars(n) end
    end
    ev({ k = "focus", n = n.id, f = key })
    X.recalc(n)
  end
  local function focusDay(n)
    local f = n.focus
    if not f then return end
    f.prog += 1
    if f.prog >= G.FOCUS[f.key].days then
      n.focus = nil
      X.applyFocus(n, f.key)
    end
  end

  ---------------------------------------------------------------- 建设

  -- kind：civ / mil / infra / aa（地区 sid）、fort（省 pid）
  function X.canBuild(n, kind, id)
    local b = G.BLD[kind]
    if not b then return false end
    if b.prov then
      local pr = X.map.P[id or -1]
      if not pr or X.provOwner[id] ~= n.id or X.provCtrl[id] ~= n.id then return false end
      local q = 0
      for _, c in ipairs(n.cons) do if c.kind == kind and c.pid == id then q += 1 end end
      return (X.forts[id] or 0) + q < b.max
    end
    local st = X.map.S[id or -1]
    if not st or X.stl[id].owner ~= n.id or X.stateCtrl(id) ~= n.id then return false end
    if b.slot then return X.freeSlots(id) > 0 end
    local q = 0
    for _, c in ipairs(n.cons) do if c.kind == kind and c.sid == id then q += 1 end end
    return (X.stl[id][kind] or 0) + q < b.max
  end
  function X.queueBuild(n, kind, id)
    if #n.cons >= 30 or not X.canBuild(n, kind, id) then return false end
    local c = { kind = kind, prog = 0 }
    if G.BLD[kind].prov then c.pid = id else c.sid = id end
    n.cons[#n.cons + 1] = c
    return true
  end
  local function consDay(n)
    local law = G.LAW_ECO[n.lawE]
    local free = n.civ - math.ceil(n.civ * law.cons)
    n.civFree = max(0, free)
    local k = law.build * n.consK
    local left = n.civFree
    local i = 1
    while i <= #n.cons and left > 0 do
      local c = n.cons[i]
      local use = min(G.MAX_FACT_PROJ, left)
      left -= use
      c.fac = use
      -- 被占了：停在那里
      local okC = (c.sid and X.stateCtrl(c.sid) == n.id) or (c.pid and X.provCtrl[c.pid] == n.id)
      if okC then
        local infra = c.sid and X.stl[c.sid].infra or X.stl[X.map.P[c.pid].state].infra
        c.prog += use * G.CP_PER_CIV * k * (0.8 + infra * 0.05)
        if c.prog >= G.BLD[c.kind].cost then
          table.remove(n.cons, i)
          if c.pid then
            X.forts[c.pid] = (X.forts[c.pid] or 0) + 1
            X.provDirty[c.pid] = true
            ev({ k = "built", n = n.id, b = c.kind, p = c.pid })
          else
            X.stl[c.sid][c.kind] += 1
            X.stlDirty[c.sid] = true
            ev({ k = "built", n = n.id, b = c.kind, s = c.sid })
          end
          X.recalc(n)
          i -= 1
        end
      end
      i += 1
    end
    for j = i, #n.cons do n.cons[j].fac = 0 end
  end

  ---------------------------------------------------------------- 生产

  function X.addLine(n, eq)
    if not G.EQ[eq] or #n.lines >= 20 then return false end
    if (n.eqGen[eq] or 0) < 1 then return false end
    n.lines[#n.lines + 1] = { eq = eq, fac = 0, eff = G.EFF_START, prog = 0 }
    return true
  end
  function X.setLine(n, idx, fac)
    local ln = n.lines[floor(tonumber(idx) or 0)]
    if not ln then return false end
    fac = math.clamp(floor(tonumber(fac) or 0), 0, G.MAX_FACT_LINE)
    local used = 0
    for _, o in ipairs(n.lines) do if o ~= ln then used += o.fac end end
    ln.fac = min(fac, max(0, n.mil - used))
    return true
  end
  function X.removeLine(n, idx)
    idx = floor(tonumber(idx) or 0)
    if not n.lines[idx] then return false end
    table.remove(n.lines, idx)
    return true
  end
  function X.defaultLines(n)
    local share = { inf = 0.3, sup = 0.1, art = 0.15, at = 0.1, aa = 0.05, ifv = 0.15, mbt = 0.15 }
    local left = n.mil
    for _, eq in ipairs(G.EQ_ORDER) do
      local s = share[eq]
      if s and (n.eqGen[eq] or 0) >= 1 then
        X.addLine(n, eq)
        local f = min(left, max(1, floor(n.mil * s + 0.5)))
        n.lines[#n.lines].fac = f
        left -= f
      end
    end
    if left > 0 and n.lines[1] then n.lines[1].fac = min(G.MAX_FACT_LINE, n.lines[1].fac + left) end
  end
  -- 仓库：stock[类][代] = 件数
  function X.stockAdd(n, eq, gen, cnt)
    local s = n.stock[eq]
    if not s then s = {} n.stock[eq] = s end
    s[gen] = (s[gen] or 0) + cnt
  end
  function X.stockCount(n, eq)
    local c = 0
    for _, v in pairs(n.stock[eq] or {}) do c += v end
    return c
  end
  -- 从仓库拿 cnt 件（先拿新的）：返回拿到几件、平均第几代
  function X.stockTake(n, eq, cnt)
    local s = n.stock[eq]
    if not s or cnt <= 0 then return 0, 1 end
    local got, gsum = 0, 0
    for g = 3, 1, -1 do
      local have = s[g] or 0
      if have > 0 and got < cnt then
        local t = min(have, cnt - got)
        s[g] = have - t
        got += t
        gsum += g * t
      end
    end
    return got, (got > 0) and (gsum / got) or 1
  end
  local function prodDay(n)
    -- 资源：按生产线顺序分（前面的先拿）
    local pool = {}
    for r, v in pairs(n.res) do pool[r] = v end
    local law = G.LAW_ECO[n.lawE]
    local lawC = G.LAW_CONS[n.lawC]
    local stabK = 0.75 + 0.25 * n.stab / 100
    local used = 0
    n.resNeed = { oil = 0, steel = 0, alu = 0, rare = 0 }
    for _, ln in ipairs(n.lines) do
      local fac = min(ln.fac, max(0, n.mil - used))
      used += fac
      local def = G.EQ[ln.eq]
      local ratio = 1
      for r, per in pairs(def.res or {}) do
        local need = per * fac
        n.resNeed[r] += need
        if need > 0 then
          local got = min(need, pool[r] or 0)
          pool[r] = (pool[r] or 0) - got
          ratio = min(ratio, got / need)
        end
      end
      ln.short = ratio < 0.999 or nil
      local gen = max(1, n.eqGen[ln.eq] or 1)
      ln.gen = gen
      local ic = fac * G.IC_PER_MIL * ln.eff * (1 + n.prodK) * law.mil * lawC.out * stabK * (0.3 + 0.7 * ratio)
      local cost = def.ic * (1 + (gen - 1) * 0.25)
      ln.prog += ic
      if ln.prog >= cost then
        local cnt = floor(ln.prog / cost)
        ln.prog -= cnt * cost
        X.stockAdd(n, ln.eq, gen, cnt)
        ln.made = (ln.made or 0) + cnt
      end
      ln.out = ic / cost   -- 每天几件
      -- 效率往上限长
      if fac > 0 then
        ln.eff = min(n.effCap, ln.eff + G.EFF_GROW * max(0.05, 1 - ln.eff / n.effCap))
      end
    end
    n.milUsed = used
  end

  ---------------------------------------------------------------- 法令、政治

  function X.setLaw(n, kind, i)
    i = floor(tonumber(i) or 0)
    local list = (kind == "cons") and G.LAW_CONS or ((kind == "eco") and G.LAW_ECO or nil)
    if not list or not list[i] then return false end
    local cur = (kind == "cons") and n.lawC or n.lawE
    if cur == i then return false end
    local L = list[i]
    if n.pp < G.LAW_COST then return false, "pp" end
    if L.needWs and n.ws < L.needWs then return false, "ws" end
    if L.war and not n.war then return false, "war" end
    n.pp -= G.LAW_COST
    if kind == "cons" then n.lawC = i else n.lawE = i end
    X.recalc(n)
    return true
  end
  local function politicsDay(n)
    n.pp = min(2000, n.pp + G.PP_DAY + n.ppDay)
    -- 人力：池子往上限涨（每天上限的 0.6%）
    local inUse = X.manInUse and X.manInUse(n) or 0
    local room = n.manCap - inUse - n.man
    if room > 0 then n.man += min(room, max(100, n.manCap * 0.006)) end
    -- 战争支持度：打着仗慢慢往上走；稳定度慢慢回到 60
    if n.war then n.ws = min(100, n.ws + 0.05) end
    if n.stab < 60 then n.stab += 0.02 elseif n.stab > 60 then n.stab -= 0.01 end
  end

  ---------------------------------------------------------------- 一天、一个钟头

  function X.day()
    for _, n in pairs(X.N) do
      if not n.dead then
        X.recalc(n)
        consDay(n)
        prodDay(n)
        researchDay(n)
        focusDay(n)
        politicsDay(n)
      end
    end
    if X.warDay then X.warDay() end
    if X.aiDay then X.aiDay() end
  end
  function X.tickHour()
    X.hour += 1
    if X.warHour then X.warHour() end
    if X.hour % 24 == 0 then X.day() end
  end

  ---------------------------------------------------------------- 网络：发给客户端

  -- 开局 / 进来的时候发一整份；之后每 0.25 秒发变了的（日期、省的控制者、部队、战斗），自己国家的细节每 0.5 秒
  local function nationPub(n)
    return { id = n.id, name = n.name, color = n.color, culture = n.culture, camp = n.camp, leader = n.leader or nil, dead = n.dead or nil,
      capProv = n.capProv, player = n.player and n.player.UserId or nil, war = n.war or nil, civ = n.civ, mil = n.mil,
      divs = n.divCount or 0, vp = n.vpNow or nil }
  end
  function X.initMsg(pl)
    local nats = {}
    for nid, n in pairs(X.N) do nats[nid] = nationPub(n) end
    local stl = {}
    for sid, d in pairs(X.stl) do stl[sid] = { d.civ, d.mil, d.infra, d.aa, d.owner } end
    local you = 0
    for nid, n in pairs(X.N) do if n.player == pl then you = nid end end
    -- 要塞：稀疏的省号表过远程事件会丢，改成 { 省, 级 } 的列表
    local forts = {}
    for p, lv in pairs(X.forts) do forts[#forts + 1] = { p, lv } end
    return { k = "init", seed = X.seed, hour = X.hour, speed = X.speed, paused = X.paused, nats = nats, ctrl = X.provCtrl, owner = X.provOwner,
      stl = stl, forts = forts, you = you, wars = X.warsPub and X.warsPub() or {}, over = X.over, tension = floor(X.tension or 0),
      leaders = X.leaders }
  end
  -- 看着大战略的玩家（点了「大战略」、还没回首都的）：只给他们发（在首都、沙盘里的人不收这边的数据）
  X.viewers = {}
  function X.viewerList()
    local out = {}
    for p2 in pairs(X.viewers) do
      if p2.Parent then out[#out + 1] = p2 else X.viewers[p2] = nil end
    end
    return out
  end
  function X.pushInit(pl)
    if pl then
      R.Gs:FireClient(pl, X.initMsg(pl))
    else
      for _, p2 in ipairs(X.viewerList()) do R.Gs:FireClient(p2, X.initMsg(p2)) end
    end
  end
  -- 自己国家的细节（面板用）
  function X.meMsg(n)
    local slots = {}
    for i = 1, n.nslots do
      local s = n.slots[i]
      slots[i] = s and { s.key, floor(s.prog), floor(X.techCost(n, s.key)) } or false
    end
    local lines = {}
    for i, ln in ipairs(n.lines) do
      lines[i] = { ln.eq, ln.fac, floor(ln.eff * 1000) / 1000, ln.gen or 1, floor((ln.out or 0) * 100) / 100, ln.short and 1 or 0 }
    end
    local cons = {}
    for i, c in ipairs(n.cons) do cons[i] = { c.kind, c.sid or 0, c.pid or 0, floor(c.prog), c.fac or 0 } end
    local stock = {}
    for eq in pairs(G.EQ) do stock[eq] = X.stockCount(n, eq) end
    local tpls = {}
    for tid, tp in pairs(n.tpls) do tpls[tostring(tid)] = { name = tp.name, cols = tp.cols, sup = tp.sup } end
    local training = {}
    for i, tr in ipairs(n.training) do training[i] = { tr.tid, floor(tr.prog), tr.days, tr.wait and 1 or 0 } end
    local techs = {}
    for k in pairs(n.techs) do techs[#techs + 1] = k end
    local fdone = {}
    for k in pairs(n.focusDone) do fdone[#fdone + 1] = k end
    local own, paths = {}, {}
    if X.ownDivs then own, paths = X.ownDivs(n) end
    return { k = "me", hour = X.hour, pp = floor(n.pp), stab = floor(n.stab), ws = floor(n.ws), man = floor(n.man), manCap = n.manCap,
      civ = n.civ, mil = n.mil, civFree = n.civFree or 0, milUsed = n.milUsed or 0, res = n.res, resNeed = n.resNeed, lawC = n.lawC, lawE = n.lawE,
      slots = slots, techs = techs, focus = n.focus and { n.focus.key, n.focus.prog } or false, fdone = fdone, lines = lines, cons = cons,
      stock = stock, tpls = tpls, training = training, eqGen = n.eqGen, bat = n.bat, effCap = n.effCap, justify = n.justify and { n.justify.t, n.justify.prog } or false,
      nslots = n.nslots, research = n.research, consK = n.consK, prodK = n.prodK, ppDay = n.ppDay, stats = n.stats, war = n.war,
      techBoost = n.techBoost, tension = floor(X.tension or 0), own = own, paths = paths, surrender = floor((n.surrender or 0) * 100),
      lawCost = G.LAW_COST }
  end

  ---------------------------------------------------------------- 命令（客户端 → 服务器）

  local CMD = {}
  X.CMD = CMD
  local function myNation(pl)
    for _, n in pairs(X.N) do if n.player == pl and not n.dead then return n end end
    return nil
  end
  X.myNation = myNation
  CMD.speed = function(pl, n, sp)
    sp = floor(tonumber(sp) or 0)
    if sp >= 1 and sp <= #G.SPEED then X.speed = sp X.paused = false else X.paused = not X.paused end
  end
  CMD.pause = function(pl, n, v) X.paused = (v == true) or (v == nil and not X.paused) end
  CMD.build = function(pl, n, kind, id) return X.queueBuild(n, tostring(kind), floor(tonumber(id) or 0)) end
  CMD.unbuild = function(pl, n, i)
    i = floor(tonumber(i) or 0)
    if n.cons[i] then table.remove(n.cons, i) end
  end
  CMD.consUp = function(pl, n, i)
    i = floor(tonumber(i) or 0)
    if i > 1 and n.cons[i] then n.cons[i], n.cons[i - 1] = n.cons[i - 1], n.cons[i] end
  end
  CMD.addLine = function(pl, n, eq) return X.addLine(n, tostring(eq)) end
  CMD.setLine = function(pl, n, i, fac) return X.setLine(n, i, fac) end
  CMD.delLine = function(pl, n, i) return X.removeLine(n, i) end
  CMD.research = function(pl, n, slot, key) return X.startResearch(n, slot, tostring(key)) end
  CMD.focus = function(pl, n, key) return X.startFocus(n, tostring(key)) end
  CMD.law = function(pl, n, kind, i) return X.setLaw(n, tostring(kind), i) end

  R.GsCmd.OnServerEvent:Connect(function(pl, op, a, b, c, d)
    if type(op) ~= "string" then return end
    local f = CMD[op] or (X.CMD2 and X.CMD2[op])
    if not f then return end
    if op == "begin" or op == "resync" or op == "leave" then
      local ok, err = pcall(f, pl, nil, a, b, c, d)
      if not ok then S.report("大战略命令 " .. op, err) end
      return
    end
    if not X.on then return end
    local n = myNation(pl)
    if not n then return end
    local ok, err = pcall(f, pl, n, a, b, c, d)
    if not ok then S.report("大战略命令 " .. op, err) end
  end)
  -- 开局（首都里点「大战略」）：已经有一局了就接着这一局（重新发一整份）
  local CMD2 = {}
  X.CMD2 = CMD2
  -- a = "new"：不管有没有，重新开一局（结算页的「再来一局」）
  CMD2.begin = function(pl, _, a)
    X.viewers[pl] = true
    if X.on and myNation(pl) and a ~= "new" and not X.over then
      X.pushInit(pl)
      return
    end
    local cap = S.capFor and S.capFor(pl) or nil
    -- 别人正在打（人还在、没打完）：不重开他那一局，挑一个电脑国家给这个人（先挑同阵营的、不是盟主的、师多的）一起打
    local host = X.player and X.N[X.player]
    if X.on and not X.over and host and host.player and host.player.Parent and host.player ~= pl then
      local camp = cap and cap.camp or "west"
      local best, bs = nil, -1
      for _, n in pairs(X.N) do
        if not n.dead and n.ai and not n.leader then
          local sc = ((n.camp == camp) and 1000 or 0) + (n.divCount or 0)
          if sc > bs or (sc == bs and n.id < best.id) then bs, best = sc, n end
        end
      end
      if best then
        best.player = pl
        best.ai = nil
        if cap and cap.name and cap.name ~= "" then best.name = cap.name end
        ev({ k = "joined", n = best.id })
        X.pushInit()
        return
      end
    end
    local color = nil
    if cap and S.D and S.D.NATION_COLORS then
      local c = S.D.NATION_COLORS[cap.color or 1]
      if c then color = { c[1], c[2], c[3] } end
    end
    -- X.nextSeed：测试用（固定种子）；平时是空的，按时间随机一张图
    X.start({ seed = X.nextSeed, player = pl, name = cap and cap.name or pl.Name, camp = cap and cap.camp or "west", color = color })
  end
  CMD2.resync = function(pl)
    if X.on then
      X.viewers[pl] = true
      X.pushInit(pl)
    end
  end
  CMD2.leave = function(pl)
    -- 回首都：不再给他发；没人看着了就暂停（这一局留在服务器上，再点「大战略」接着打）
    X.viewers[pl] = nil
    if #X.viewerList() == 0 then X.paused = true end
  end

  ---------------------------------------------------------------- 循环

  local acc, pubAcc, meAcc = 0, 0, 0
  local viewAcc = 0
  function X.update(dt)
    if not X.on then return end
    -- 看着的人都走了（退出游戏）：暂停，别空跑
    viewAcc += dt
    if viewAcc > 1 then
      viewAcc = 0
      if not S.noLoop and #X.viewerList() == 0 then X.paused = true end
    end
    if not X.paused and not X.over then
      acc += dt
      local per = G.SPEED[X.speed] or 0.25
      local n = 0
      while acc >= per and n < 24 do
        acc -= per
        n += 1
        X.tickHour()
      end
      if acc > per * 4 then acc = 0 end
    end
    pubAcc += dt
    meAcc += dt
    if pubAcc >= 0.25 then
      pubAcc = 0
      if X.publish then X.publish() end
    end
    if meAcc >= 0.5 then
      meAcc = 0
      for _, n in pairs(X.N) do
        if n.player and n.player.Parent and X.viewers[n.player] then R.Gs:FireClient(n.player, X.meMsg(n)) end
      end
    end
  end
  RunService.Heartbeat:Connect(function(dt)
    if S.noLoop then return end
    local ok, err = xpcall(X.update, debug.traceback, math.min(dt, 0.25))
    if not ok then S.report("大战略", err) end
  end)

  -- 部队、战斗、战争；电脑（叫 attach 不叫 init：模拟器把最后一个 init 的参数记成服务器的上下文）
  for _, name in ipairs({ "GsWar", "GsAI" }) do
    local ok, err = pcall(function() require(script.Parent:WaitForChild(name)).attach(X) end)
    if not ok then warn("[大战略] 模块 " .. name .. " 初始化出错：" .. tostring(err)) end
  end
end

return Gs

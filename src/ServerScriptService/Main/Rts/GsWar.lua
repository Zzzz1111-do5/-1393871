--!optimize 2
-- 大战略（服务器）——部队、战斗、补给、战争：
--   编制（战斗营 + 支援连）、训练（开训时扣人力；练好了从仓库领装备，够四成才出营）、补员（每天从仓库、人力池补缺编）；
--   师在省之间走（A* 走省的相邻图；时间 = 距离 × 地形 ÷ 速度，基础设施快一点）；前面的省有敌军 = 进攻（每个钟头结算一次），
--   没人的敌省 = 走进去占领；组织度打光：守方撤到后面没有敌军的己方省，没处撤（被包围）就全军覆没；
--   补给：从首都沿己方 / 盟友控制的省连不通的地方 = 被切断（不回组织度、不补员、每天掉兵力）；
--   战争：准备战争理由 → 宣战（两边的阵营一起参战）；胜利点丢太多 / 首都丢了 → 投降，地盘给打下它的国家；仗打完，占着的地方还回去
local GsWar = {}

function GsWar.attach(X)
  local G = X.G
  local floor, max, min, sqrt = math.floor, math.max, math.min, math.sqrt
  local rng = Random.new(2468)
  local ev = X.ev
  -- 主要兵种的编号（地图上画哪个 3D 小模型）= G.LINE_ORDER 里的位置
  local KIND_IDX = {}
  for i, k in ipairs(G.LINE_ORDER) do KIND_IDX[k] = i end

  ---------------------------------------------------------------- 省 → 省里的师（搬家时更新）

  local byProv = {}
  X.byProv = byProv
  local function idxAdd(d)
    local l = byProv[d.prov]
    if not l then
      l = {}
      byProv[d.prov] = l
    end
    l[#l + 1] = d
  end
  local function idxDel(d)
    local l = byProv[d.prov]
    if not l then return end
    for i = #l, 1, -1 do
      if l[i] == d then
        table.remove(l, i)
        break
      end
    end
  end
  local function setProv(d, p)
    idxDel(d)
    d.prov = p
    idxAdd(d)
  end
  X.setProv = setProv
  -- 开一局：清掉上一局的
  X.onStart = function()
    table.clear(byProv)
    X.supplied = {}
    X.tension = 0
    X.atWarEver = {}
  end

  ---------------------------------------------------------------- 编制

  local function validTpl(n, cols, sup)
    if type(cols) ~= "table" or #cols == 0 or #cols > G.COLS then return nil end
    local out = { cols = {}, sup = {} }
    local nLine = 0
    for c = 1, #cols do
      local col = cols[c]
      if type(col) ~= "table" or #col > G.ROWS then return nil end
      local oc = {}
      for _, k in ipairs(col) do
        k = tostring(k)
        local b = G.BAT[k]
        if not b or not b.line or not n.bat[k] then return nil end
        oc[#oc + 1] = k
        nLine += 1
      end
      if #oc > 0 then out.cols[#out.cols + 1] = oc end
    end
    if nLine == 0 then return nil end
    if type(sup) == "table" then
      local seen = {}
      for i, k in ipairs(sup) do
        if i > G.SUP_SLOTS then break end
        k = tostring(k)
        local b = G.BAT[k]
        if b and b.support and n.bat[k] and not seen[k] then
          seen[k] = true
          out.sup[#out.sup + 1] = k
        end
      end
    end
    return out
  end
  X.validTpl = validTpl
  function X.addTemplate(n, t)
    local v = validTpl(n, t.cols, t.sup)
    if not v then return nil end
    local cnt = 0
    for _ in pairs(n.tpls) do cnt += 1 end
    if cnt >= 16 then return nil end
    local tid = n.nextTpl
    n.nextTpl += 1
    n.tpls[tid] = { id = tid, name = string.sub(tostring(t.name or "新编制"), 1, 30), cols = v.cols, sup = v.sup }
    return tid
  end
  -- 新研究出来的营：开局之后研究到的，预设编制补上（开局时 Gs.start 自己加预设编制）
  X.onTech = function(n, key)
    if not n.tplInit then return end
    for _, tp in ipairs(G.TEMPLATES) do
      if tp.need == key then
        local have = false
        for _, o in pairs(n.tpls) do if o.name == tp.name then have = true end end
        if not have then X.addTemplate(n, { name = tp.name, cols = tp.cols, sup = tp.sup }) end
      end
    end
  end

  ---------------------------------------------------------------- 师

  local function allTplBats(tp)
    local list = {}
    for _, col in ipairs(tp.cols) do for _, k in ipairs(col) do list[#list + 1] = k end end
    return list
  end
  -- 师的数值（编制 + 手里装备的代 + 国家的加成）
  local function refreshBase(d)
    local n = X.N[d.nat]
    local tp = n and n.tpls[d.tid]
    if not tp then return end
    local s = G.divStats(tp, d.eqGen)
    local gm = n.ground
    s.soft *= 1 + (gm.soft or 0)
    s.hard *= 1 + (gm.hard or 0)
    s.def *= 1 + (gm.def or 0)
    s.brk *= 1 + (gm.brk or 0)
    s.org += gm.org or 0
    s.speed *= 1 + (gm.speed or 0)
    d.base = s
    d.maxOrg = s.org
    d.maxHp = s.hp
    d.need = s.eq
    d.maxMan = s.man
  end
  X.refreshBase = refreshBase
  -- 兵力 = 满编兵力 × 人、装备里缺得多的那个比例
  local function eqFrac(d)
    local tot, have = 0, 0
    for e, c in pairs(d.need or {}) do
      tot += c
      have += min(c, d.eq[e] or 0)
    end
    return (tot > 0) and (have / tot) or 1
  end
  local function refreshHp(d)
    d.hp = d.maxHp * min(d.man / max(1, d.maxMan), eqFrac(d))
  end
  X.refreshHp = refreshHp
  -- 主要兵种：编制里最多的那种营（坦克、步战车多算一点）
  local function mainKind(tp)
    local cnt, best, bn = {}, "inf", 0
    for _, k in ipairs(allTplBats(tp)) do
      cnt[k] = (cnt[k] or 0) + 1
      local w = cnt[k] + ((k == "armor") and 0.5 or 0) + ((k == "mech") and 0.3 or 0)
      if w > bn then bn, best = w, k end
    end
    return best
  end
  X.mainKind = mainKind

  -- 部署一个师：full = 满编（开局）；否则从仓库领装备（领到多少算多少，人力开训时扣过了）
  function X.spawnDiv(n, tid, prov, full)
    local tp = n.tpls[tid]
    if not tp then return nil end
    local id = X.nextDiv
    X.nextDiv += 1
    local d = { id = id, nat = n.id, tid = tid, prov = prov, path = {}, prog = 0, eq = {}, eqGen = table.clone(n.eqGen), entrench = 0, still = 0,
      kind = mainKind(tp) }
    refreshBase(d)
    for e, c in pairs(d.need) do
      if full then
        d.eq[e] = c
        d.eqGen[e] = n.eqGen[e] or 1
      else
        local got, g = X.stockTake(n, e, c)
        d.eq[e] = got
        d.eqGen[e] = (got > 0) and g or (n.eqGen[e] or 1)
      end
    end
    d.man = d.maxMan
    refreshBase(d)
    refreshHp(d)
    d.org = d.maxOrg * (full and 1 or 0.6)
    n.divNo = (n.divNo or 0) + 1
    d.name = string.format("第 %d %s", n.divNo, tp.name)
    X.divs[id] = d
    idxAdd(d)
    return d
  end
  function X.manInUse(n)
    local c = 0
    for _, d in pairs(X.divs) do if d.nat == n.id then c += d.man end end
    for _, tr in ipairs(n.training) do c += tr.man end
    return c
  end

  -- 开局的部队：大国多；多是步兵师，几个机械化、装甲师；摆在跟别国接壤的省（每四个放一个在首都）
  function X.setupArmy(n)
    local provs = {}
    for p in ipairs(X.map.P) do if X.provOwner[p] == n.id then provs[#provs + 1] = p end end
    local count = 4 + floor(#provs / 3)
    local border = {}
    for _, p in ipairs(provs) do
      for _, q in ipairs(X.map.P[p].nbl) do
        if X.provOwner[q] ~= n.id then
          border[#border + 1] = p
          break
        end
      end
    end
    table.sort(border, function(a, b)
      local va, vb = X.map.P[a].vp or 0, X.map.P[b].vp or 0
      if va ~= vb then return va > vb end
      return a < b
    end)
    local tids = {}
    for tid, tp in pairs(n.tpls) do
      if not tids[tp.name] or tid < tids[tp.name] then tids[tp.name] = tid end
    end
    local first = nil
    for tid in pairs(n.tpls) do if not first or tid < first then first = tid end end
    for i = 1, count do
      local tname = "步兵师"
      local r = (i * 37 + n.id * 11) % 100
      if r < 16 and tids["机械化师"] then tname = "机械化师" elseif r < 26 and tids["装甲师"] then tname = "装甲师" end
      local p = border[((i - 1) % max(1, #border)) + 1] or n.capProv
      if i % 4 == 0 then p = n.capProv end
      X.spawnDiv(n, tids[tname] or first, p, true)
    end
    -- 仓库：备一点（满编需要的三成半）
    for _, d in pairs(X.divs) do
      if d.nat == n.id then
        for e, c in pairs(d.need) do X.stockAdd(n, e, 1, floor(c * 0.35)) end
      end
    end
  end

  ---------------------------------------------------------------- 训练、补员（每天）

  function X.train(n, tid, cnt)
    tid = floor(tonumber(tid) or 0)
    local tp = n.tpls[tid]
    if not tp then return false end
    cnt = math.clamp(floor(tonumber(cnt) or 1), 1, 10)
    local s = G.divStats(tp, n.eqGen)
    local added = 0
    for _ = 1, cnt do
      if #n.training >= 24 or n.man < s.man then break end
      n.man -= s.man
      n.training[#n.training + 1] = { tid = tid, prog = 0, days = s.train, man = s.man }
      added += 1
    end
    return added > 0
  end
  local function deploySpot(n)
    if X.provCtrl[n.capProv] == n.id then return n.capProv end
    local best, bv = nil, -1
    for p, pr in ipairs(X.map.P) do
      if X.provCtrl[p] == n.id and X.provOwner[p] == n.id and (pr.vp or 0) > bv then bv, best = pr.vp or 0, p end
    end
    return best
  end
  X.deploySpot = deploySpot
  local function trainDay(n)
    local i = 1
    while i <= #n.training do
      local tr = n.training[i]
      tr.prog = min(tr.days, tr.prog + 1)
      if tr.prog >= tr.days then
        local tp = n.tpls[tr.tid]
        local spot = deploySpot(n)
        if not tp or not spot then
          table.remove(n.training, i)
          n.man += tr.man
          i -= 1
        else
          -- 练好了：仓库里的装备够四成才出营（不够就等着，界面上显示「缺装备」）
          local s = G.divStats(tp, n.eqGen)
          local tot, have = 0, 0
          for e, c in pairs(s.eq) do
            tot += c
            have += min(c, X.stockCount(n, e))
          end
          tr.wait = nil
          if tot == 0 or have / tot >= 0.4 then
            table.remove(n.training, i)
            local d = X.spawnDiv(n, tr.tid, spot, false)
            if d then ev({ k = "deployed", n = n.id, id = d.id, p = spot }) end
            i -= 1
          else
            tr.wait = true
          end
        end
      end
      i += 1
    end
  end
  local function supplied(d)
    local set = X.supplied[d.nat]
    if not set then return true end
    if set[d.prov] then return true end
    for _, q in ipairs(X.map.P[d.prov].nbl) do if set[q] then return true end end
    return false
  end
  local function reinforceDay(n)
    for _, d in pairs(X.divs) do
      if d.nat == n.id then
        local changed = false
        if d.oos then
          -- 被切断：每天掉 2% 的人和装备
          d.man = max(0, d.man - d.maxMan * 0.02)
          for e, c in pairs(d.need) do d.eq[e] = max(0, (d.eq[e] or 0) - c * 0.02) end
          changed = true
        else
          local rate = G.REINFORCE * (d.battle and 0.5 or 1)
          for e, c in pairs(d.need) do
            local miss = c - (d.eq[e] or 0)
            if miss > 0.5 then
              local want = min(miss, math.ceil(c * rate))
              local got, g = X.stockTake(n, e, floor(want + 0.5))
              if got > 0 then
                local old = d.eq[e] or 0
                d.eqGen[e] = ((d.eqGen[e] or 1) * old + g * got) / (old + got)
                d.eq[e] = old + got
                changed = true
              end
            end
          end
          local missM = d.maxMan - d.man
          if missM > 0.5 and n.man > 0 then
            local t = min(missM, d.maxMan * rate, n.man)
            d.man += t
            n.man -= t
            changed = true
          end
        end
        if changed then
          refreshBase(d)
          refreshHp(d)
        end
      end
    end
  end

  ---------------------------------------------------------------- 补给

  -- 从首都（首都丢了：手里胜利点最高的省）沿自己 / 盟友控制的省走得通的省
  local function supplyDay()
    local P = X.map.P
    for nid, n in pairs(X.N) do
      local set = {}
      if not n.dead then
        local hub = n.capProv
        if X.provCtrl[hub] ~= nid then
          hub = nil
          local bv = -1
          for p, pr in ipairs(P) do
            if X.provCtrl[p] == nid and (pr.vp or 0) > bv then bv, hub = pr.vp or 0, p end
          end
        end
        if hub then
          local q, h = { hub }, 1
          set[hub] = true
          while h <= #q do
            local cur = q[h]
            h += 1
            for _, r in ipairs(P[cur].nbl) do
              if not set[r] then
                local c = X.provCtrl[r]
                if c == nid or X.allied(c, nid) then
                  set[r] = true
                  q[#q + 1] = r
                end
              end
            end
          end
        end
      end
      X.supplied[nid] = set
    end
    for _, d in pairs(X.divs) do d.oos = (not supplied(d)) or nil end
  end
  X.supplyDay = supplyDay

  ---------------------------------------------------------------- 战争、外交

  -- war = { a = { [nid] = true }, b = { … }, t = 开始的钟头 }
  function X.atWar(a, b)
    if a == b or not a or not b then return false end
    for _, w in ipairs(X.wars) do
      if (w.a[a] and w.b[b]) or (w.b[a] and w.a[b]) then return true end
    end
    return false
  end
  function X.allied(a, b)
    if a == b then return true end
    local na, nb = X.N[a], X.N[b]
    if not na or not nb then return false end
    return na.camp ~= "neutral" and na.camp == nb.camp
  end
  local function campMembers(camp, exclude)
    local out = {}
    if camp == "neutral" then return out end
    for nid, n in pairs(X.N) do
      if not n.dead and n.camp == camp and nid ~= exclude then out[#out + 1] = nid end
    end
    table.sort(out)
    return out
  end
  local function refreshWarFlags()
    for _, n in pairs(X.N) do n.war = false end
    for _, w in ipairs(X.wars) do
      for nid in pairs(w.a) do X.N[nid].war = true end
      for nid in pairs(w.b) do X.N[nid].war = true end
    end
  end
  -- 宣战：两边的阵营一起；已经有一场「我方阵营 对 他们」的仗就并进去
  function X.declare(a, b)
    local na, nb = X.N[a], X.N[b]
    if not na or not nb or na.dead or nb.dead or a == b or X.allied(a, b) or X.atWar(a, b) then return false end
    local war, mySide = nil, nil
    for _, w in ipairs(X.wars) do
      if not war then
        for _, side in ipairs({ "a", "b" }) do
          local mine = false
          for nid in pairs(w[side]) do if X.allied(nid, a) then mine = true end end
          if mine and not w[side][b] then
            war, mySide = w, side
            break
          end
        end
      end
    end
    if war then
      local other = (mySide == "a") and "b" or "a"
      war[mySide][a] = true
      war[other][b] = true
      for _, m in ipairs(campMembers(nb.camp, b)) do if not war[mySide][m] then war[other][m] = true end end
    else
      war = { a = { [a] = true }, b = { [b] = true }, t = X.hour }
      for _, m in ipairs(campMembers(na.camp, a)) do war.a[m] = true end
      for _, m in ipairs(campMembers(nb.camp, b)) do if not war.a[m] then war.b[m] = true end end
      X.wars[#X.wars + 1] = war
    end
    refreshWarFlags()
    na.ws = min(100, na.ws + 8)
    nb.ws = min(100, nb.ws + 20)   -- 挨打的那边：同仇敌忾
    X.tension = min(100, (X.tension or 0) + 10)
    ev({ k = "war", a = a, b = b })
    X.warsDirty = true
    return true
  end
  -- 新加入阵营的：阵营正在打的仗跟着打（打着仗的国家不能换阵营，见 Gs.canFocus）
  X.joinCampWars = function(n)
    for _, w in ipairs(X.wars) do
      local side = nil
      for nid in pairs(w.a) do if nid ~= n.id and X.allied(nid, n.id) then side = "a" end end
      for nid in pairs(w.b) do if nid ~= n.id and X.allied(nid, n.id) then side = side or "b" end end
      if side then
        local other = (side == "a") and "b" or "a"
        if not w[other][n.id] then w[side][n.id] = true end
      end
    end
    refreshWarFlags()
    X.warsDirty = true
  end
  function X.justify(n, t)
    t = floor(tonumber(t) or 0)
    local nt = X.N[t]
    if not nt or nt.dead or t == n.id or X.allied(n.id, t) or X.atWar(n.id, t) or n.justify then return false end
    if n.pp < G.JUSTIFY_COST then return false end
    n.pp -= G.JUSTIFY_COST
    n.justify = { t = t, prog = 0 }
    X.tension = min(100, (X.tension or 0) + 3)
    ev({ k = "justify", n = n.id, t = t })
    return true
  end
  function X.warsPub()
    local out = {}
    for i, w in ipairs(X.wars) do
      local a, b = {}, {}
      for nid in pairs(w.a) do a[#a + 1] = nid end
      for nid in pairs(w.b) do b[#b + 1] = nid end
      table.sort(a)
      table.sort(b)
      out[i] = { a = a, b = b, t = w.t }
    end
    return out
  end

  local killDiv
  -- 投降：地盘给打下它的（每个地区给控制着它首府的敌国；还在它自己手里的给打下它最多省份的敌国）
  local function capitulate(n)
    n.dead = true
    ev({ k = "capitulate", n = n.id })
    for _, d in pairs(X.divs) do
      if d.nat == n.id then
        X.divs[d.id] = nil
        idxDel(d)
        X.goneDivs[#X.goneDivs + 1] = d.id
      end
    end
    for _, tr in ipairs(n.training) do n.man += tr.man end
    n.training = {}
    n.justify = nil
    local cnt = {}
    for p in ipairs(X.map.P) do
      local c = X.provCtrl[p]
      if X.provOwner[p] == n.id and c ~= n.id and X.atWar(c, n.id) then cnt[c] = (cnt[c] or 0) + 1 end
    end
    local top, tn = nil, -1
    for nid, c in pairs(cnt) do
      if c > tn or (c == tn and nid < top) then top, tn = nid, c end
    end
    if not top then
      for _, w in ipairs(X.wars) do
        local side = w.a[n.id] and w.b or (w.b[n.id] and w.a or nil)
        if side then
          for nid in pairs(side) do
            if not X.N[nid].dead and (not top or nid < top) then top = nid end
          end
        end
      end
    end
    for _, st in ipairs(X.map.S) do
      if X.stl[st.id].owner == n.id then
        local c = X.provCtrl[st.capProv]
        local newOwner = (c ~= n.id and X.N[c] and not X.N[c].dead) and c or top
        if newOwner then
          X.stl[st.id].owner = newOwner
          for _, p in ipairs(st.provs) do
            X.provOwner[p] = newOwner
            if X.provCtrl[p] == n.id or not X.atWar(X.provCtrl[p], newOwner) then X.provCtrl[p] = newOwner end
            X.provDirty[p] = true
          end
          X.stlDirty[st.id] = true
        end
      end
    end
    -- 从所有战争里拿掉；哪一边没人了：这场仗打完
    for i = #X.wars, 1, -1 do
      local w = X.wars[i]
      w.a[n.id], w.b[n.id] = nil, nil
      local aliveA, aliveB = false, false
      for nid in pairs(w.a) do if not X.N[nid].dead then aliveA = true end end
      for nid in pairs(w.b) do if not X.N[nid].dead then aliveB = true end end
      if not aliveA or not aliveB then
        table.remove(X.wars, i)
        ev({ k = "peace" })
      end
    end
    refreshWarFlags()
    -- 不再打仗的双方：占着的地方还回去
    for p in ipairs(X.map.P) do
      local o, c = X.provOwner[p], X.provCtrl[p]
      if o ~= c and not X.atWar(o, c) then
        X.provCtrl[p] = o
        X.provDirty[p] = true
      end
    end
    -- 部队在不打仗了的别国地盘上：回家
    for _, d in pairs(X.divs) do
      local c = X.provCtrl[d.prov]
      if c ~= d.nat and not X.allied(c, d.nat) and not X.atWar(c, d.nat) then
        local home = deploySpot(X.N[d.nat])
        if home then setProv(d, home) end
        d.path, d.prog, d.attacking, d.retreat = {}, 0, nil, nil
      end
    end
    X.warsDirty = true
    for _, o in pairs(X.N) do X.recalc(o) end
    if n.id == X.player then
      if not X.over then
        X.over = { result = "lose", n = n.id }
        ev({ k = "over", r = "lose" })
      end
    else
      -- 玩家赢：对面阵营的盟主投降了，或者跟玩家打过仗的国家投降之后玩家已经没仗打了
      local pn = X.player and X.N[X.player]
      if pn and pn.player and not pn.dead and not X.over and X.atWarEver[n.id] then
        local enemyLeader = X.leaders and X.leaders[(pn.camp == "east") and "west" or "east"]
        if n.id == enemyLeader or not pn.war then
          X.over = { result = "win", n = n.id }
          ev({ k = "over", r = "win" })
        end
      end
    end
  end
  X.capitulate = capitulate

  function X.warDay()
    supplyDay()
    local pn = X.player and X.N[X.player]
    for _, n in pairs(X.N) do
      if not n.dead then
        trainDay(n)
        reinforceDay(n)
        if n.justify then
          local j = n.justify
          if X.N[j.t].dead or X.allied(n.id, j.t) or X.atWar(n.id, j.t) then n.justify = nil
          else j.prog = min(G.JUSTIFY_DAYS, j.prog + 1) end
        end
        -- 记下跟玩家打过仗的（玩家赢的判定）
        if pn and X.atWar(pn.id, n.id) then X.atWarEver[n.id] = true end
      end
    end
    -- 世界紧张度：慢慢往上涨
    X.tension = min(100, (X.tension or 0) + 0.25)
    -- 投降：投降进度 = 开局的胜利点里丢了几成（首都丢了再加一成）
    for _, n in pairs(X.N) do
      if not n.dead then
        local v = X.vpOf(n.id)
        n.vpNow = v
        local capLost = X.provCtrl[n.capProv] ~= n.id
        n.surrender = math.clamp(1 - v / max(1, n.vp0 or 1) + (capLost and 0.1 or 0), 0, 1)
        if n.war and n.surrender >= G.CAPITULATE then capitulate(n) end
      end
    end
    -- 被切断耗光了的师：没了
    local dead = {}
    for _, d in pairs(X.divs) do if d.hp <= 0.5 then dead[#dead + 1] = d end end
    table.sort(dead, function(a, b) return a.id < b.id end)
    for _, d in ipairs(dead) do killDiv(d, nil) end
    for _, n in pairs(X.N) do n.divCount = 0 end
    for _, d in pairs(X.divs) do X.N[d.nat].divCount += 1 end
    -- 国家的加成会变：部队的数值每天重算一次
    for _, d in pairs(X.divs) do
      refreshBase(d)
      refreshHp(d)
      d.org = min(d.org, d.maxOrg)
    end
  end

  ---------------------------------------------------------------- 寻路、移动

  -- 能进这个省吗：自己的、盟友的、正在打的敌人的（打进去）；中立的、没开战的进不去
  local function passable(nid, p)
    local c = X.provCtrl[p]
    if c == nid or X.allied(nid, c) then return true end
    return X.atWar(nid, c)
  end
  X.passable = passable
  local function hostile(nid, p) return X.atWar(nid, X.provCtrl[p]) end
  X.hostile = hostile
  local function hasEnemy(nid, p)
    for _, d in ipairs(byProv[p] or {}) do
      if not d.retreat and X.atWar(nid, d.nat) then return true end
    end
    return false
  end
  X.hasEnemy = hasEnemy
  local function enemiesIn(nid, p)
    local out = {}
    for _, d in ipairs(byProv[p] or {}) do
      if not d.retreat and X.atWar(nid, d.nat) then out[#out + 1] = d end
    end
    return out
  end
  X.enemiesIn = enemiesIn
  local function stepCost(a, b)
    local t = G.TERRAIN[X.map.P[b].terrain] or G.TERRAIN.plains
    return X.map.provDist(a, b) * t.move
  end
  -- A*（省的相邻图）：从 from 到 to 的省列表（不含 from）；走不通返回 nil
  function X.findPath(nid, from, to)
    if from == to then return {} end
    if not passable(nid, to) then return nil end
    local P = X.map.P
    local open, came, g = { from }, {}, { [from] = 0 }
    local inOpen = { [from] = true }
    local tx, tz = P[to].x, P[to].z
    local function hcost(p) return sqrt((P[p].x - tx) ^ 2 + (P[p].z - tz) ^ 2) end
    local f = { [from] = hcost(from) }
    local guard = 0
    while #open > 0 and guard < 4000 do
      guard += 1
      local bi, bf = 1, math.huge
      for i, p in ipairs(open) do
        if f[p] < bf then bf, bi = f[p], i end
      end
      local cur = table.remove(open, bi)
      inOpen[cur] = nil
      if cur == to then
        local path = {}
        local c = to
        while c ~= from do
          table.insert(path, 1, c)
          c = came[c]
        end
        return path
      end
      for _, q in ipairs(P[cur].nbl) do
        if passable(nid, q) then
          local ng = g[cur] + stepCost(cur, q) + (hostile(nid, q) and 30 or 0)
          if not g[q] or ng < g[q] then
            g[q] = ng
            f[q] = ng + hcost(q)
            came[q] = cur
            if not inOpen[q] then
              open[#open + 1] = q
              inOpen[q] = true
            end
          end
        end
      end
    end
    return nil
  end
  -- 给一个师下命令：走到 to（路上的敌省一个个打下来）
  function X.orderDiv(d, to)
    if d.retreat then return false end
    local path = X.findPath(d.nat, d.prov, to)
    if not path then return false end
    -- 正在往同一个省走：接着走，不从头算
    if not (d.path[1] and path[1] == d.path[1]) then d.prog = 0 end
    d.path = path
    if d.attacking and d.attacking ~= path[1] then d.attacking = nil end
    return true
  end
  function X.order(n, ids, to)
    to = floor(tonumber(to) or 0)
    if not X.map.P[to] then return 0 end
    local okN = 0
    for _, id in ipairs(type(ids) == "table" and ids or {}) do
      local d = X.divs[tonumber(id) or -1]
      if d and d.nat == n.id and X.orderDiv(d, to) then okN += 1 end
    end
    return okN
  end
  -- 占领
  local function capture(d, p)
    local old = X.provCtrl[p]
    if old == d.nat then return end
    X.provCtrl[p] = d.nat
    X.provDirty[p] = true
    local n = X.N[d.nat]
    n.stats.captured += 1
    ev({ k = "captured", p = p, n = d.nat, from = old })
    -- 地区首府易手：两边重算工厂、资源
    local st = X.map.S[X.map.P[p].state]
    if st.capProv == p then
      if X.N[old] then X.recalc(X.N[old]) end
      X.recalc(n)
      X.stlDirty[st.id] = true
    end
  end
  -- 撤退：往己方（或盟友）控制、没有敌军、没在打仗的相邻省（四周己方的省越多越好）；没有 = 被包围
  local function retreatTo(d)
    local best, bs = nil, -1e9
    for _, q in ipairs(X.map.P[d.prov].nbl) do
      local c = X.provCtrl[q]
      if (c == d.nat or X.allied(c, d.nat)) and not hasEnemy(d.nat, q) then
        local s = X.battles[q] and -6 or 0
        for _, r in ipairs(X.map.P[q].nbl) do
          local cr = X.provCtrl[r]
          if cr == d.nat or X.allied(cr, d.nat) then s += 1 end
        end
        if s > bs or (s == bs and q < best) then bs, best = s, q end
      end
    end
    return best
  end
  local function startRetreat(d, q)
    d.retreat = true
    d.path = { q }
    d.prog = 0
    d.attacking = nil
  end

  ---------------------------------------------------------------- 战斗

  -- 一个师这个钟头打出去多少（对一个目标）
  local function shotsOf(d, t, attacking, terr, cross)
    local b = d.base
    local strK = d.hp / max(1, d.maxHp)
    local orgK = 0.75 + 0.25 * max(0, d.org) / max(1, d.maxOrg)
    local s = (b.soft * (1 - t.base.hardness) + b.hard * t.base.hardness) * (0.4 + 0.6 * strK) * orgK
    s *= 1 + (b.eff.initiative or 0)
    if attacking then s *= terr.atk end
    if attacking and cross then s *= G.RIVER_ATK end
    if d.oos then s *= 0.6 end
    -- 装甲（地形打折）比对面的穿深厚：打出去多一截
    if b.armor * terr.armorK > t.base.pierce then s *= 1 + G.ARMOR_BONUS end
    return s
  end
  local function block(d, attacking, terr, fort)
    local b = d.base
    local strK = d.hp / max(1, d.maxHp)
    if attacking then return b.brk * (0.4 + 0.6 * strK) end
    return b.def * (0.4 + 0.6 * strK) * terr.def * (1 + d.entrench * G.ENTRENCH_MAX) * (1 + (fort or 0) * 0.12)
  end
  local function damage(t, shots, blockV, attacker, terr)
    local blocked = min(shots, blockV)
    local open = max(0, shots - blockV)
    local hits = blocked * G.HIT_BLOCKED + open * G.HIT_OPEN
    local protected = t.base.armor * terr.armorK > attacker.base.pierce
    local k = protected and 0.5 or 1
    t.org = max(0, t.org - hits * G.ORG_DMG * k)
    local hpD = hits * G.HP_DMG * k * (1 - (t.base.eff.hpLoss or 0))
    -- 兵力损失：人、装备按比例丢
    local frac = min(1, hpD / max(1, t.maxHp))
    t.man = max(0, t.man - t.maxMan * frac)
    for e, c in pairs(t.need) do t.eq[e] = max(0, (t.eq[e] or 0) - c * frac) end
    refreshHp(t)
  end
  local function frontline(list, width)
    table.sort(list, function(a, b)
      local va, vb = a.org * a.hp, b.org * b.hp
      if va ~= vb then return va > vb end
      return a.id < b.id
    end)
    local out, w = {}, 0
    for _, d in ipairs(list) do
      local dw = d.base.width
      if #out == 0 or w + dw <= width * 1.2 then
        out[#out + 1] = d
        w += dw
      end
    end
    return out
  end
  -- 战斗预判（电脑决定打不打）：照每个钟头的战斗公式算两边排得上的师的组织度各要几个钟头打光；
  --   返回「进攻方撑的钟头 ÷ 守方撑的钟头」（> 1 = 守方先崩）
  function X.predict(att, defn, p, nd)
    if #defn == 0 then return 99 end
    if #att == 0 then return 0 end
    local terr = G.TERRAIN[X.map.P[p].terrain] or G.TERRAIN.plains
    local fort = X.forts[p] or 0
    local width = terr.width + G.WIDTH_EXTRA * min(2, max(0, (nd or 1) - 1))
    local fa = frontline(table.clone(att), width)
    local fd = frontline(table.clone(defn), width)
    local rc = X.map.riverCross
    local function side(shooters, targets, attacking)
      -- shooters 打 targets：平均分到每个目标；返回目标那边每个钟头掉的组织度、组织度总量
      local per = {}
      for _, t in ipairs(targets) do per[t] = 0 end
      for _, s in ipairs(shooters) do
        local cross = attacking and rc[s.prov] and rc[s.prov][p] or nil
        for _, t in ipairs(targets) do per[t] += shotsOf(s, t, attacking, terr, cross) / #targets end
      end
      local avgPierce = 0
      for _, s in ipairs(shooters) do avgPierce += s.base.pierce / #shooters end
      local dmg, org = 0, 0
      for _, t in ipairs(targets) do
        local bv = block(t, not attacking, terr, attacking and fort or 0)
        local sh = per[t]
        local hits = min(sh, bv) * G.HIT_BLOCKED + max(0, sh - bv) * G.HIT_OPEN
        local k = (t.base.armor * terr.armorK > avgPierce) and 0.5 or 1
        dmg += hits * G.ORG_DMG * k
        org += max(0, t.org)
      end
      return dmg, org
    end
    local dmgD, orgD = side(fa, fd, true)
    local dmgA, orgA = side(fd, fa, false)
    local tD = orgD / max(0.001, dmgD)
    local tA = orgA / max(0.001, dmgA)
    return tA / max(0.01, tD)
  end
  killDiv = function(d, byNat)
    if not X.divs[d.id] then return end
    X.divs[d.id] = nil
    idxDel(d)
    X.goneDivs[#X.goneDivs + 1] = d.id
    local n = X.N[d.nat]
    if n then n.stats.lost += 1 end
    if byNat and X.N[byNat] then X.N[byNat].stats.killed += 1 end
    ev({ k = "divLost", n = d.nat, id = d.id, p = d.prov })
  end
  local function battleHour(p, bt)
    local P = X.map.P
    local terr = G.TERRAIN[P[p].terrain] or G.TERRAIN.plains
    local fort = X.forts[p] or 0
    -- 进攻方：从相邻的省往这里打的
    local att, dirs, nd = {}, {}, 0
    for _, q in ipairs(P[p].nbl) do
      for _, d in ipairs(byProv[q] or {}) do
        if d.attacking == p and not d.retreat and d.org > 0 then
          att[#att + 1] = d
          if not dirs[q] then
            dirs[q] = true
            nd += 1
          end
        end
      end
    end
    if #att == 0 then return "def" end
    local defn = {}
    for _, d in ipairs(byProv[p] or {}) do
      if not d.retreat then
        for _, a in ipairs(att) do
          if X.atWar(a.nat, d.nat) then
            defn[#defn + 1] = d
            break
          end
        end
      end
    end
    if #defn == 0 then return "att" end
    for _, d in ipairs(att) do d.battle = p end
    for _, d in ipairs(defn) do d.battle = p end
    local width = terr.width + G.WIDTH_EXTRA * min(2, nd - 1)
    local fa, fd = frontline(att, width), frontline(defn, width)
    -- 两边同时打（先算完再扣）
    local hits = {}
    local rc = X.map.riverCross
    for _, a in ipairs(fa) do
      local t = fd[rng:NextInteger(1, #fd)]
      hits[#hits + 1] = { t = t, s = shotsOf(a, t, true, terr, rc[a.prov] and rc[a.prov][p]), by = a, atk = false }
    end
    for _, d in ipairs(fd) do
      local t = fa[rng:NextInteger(1, #fa)]
      hits[#hits + 1] = { t = t, s = shotsOf(d, t, false, terr), by = d, atk = true }
    end
    for _, h in ipairs(hits) do
      damage(h.t, h.s, block(h.t, h.atk, terr, h.atk and 0 or fort), h.by, terr)
    end
    bt.an, bt.dn = fa[1].nat, fd[1].nat
    -- 兵力打光 = 覆没；组织度打光：守方撤（没处撤 = 被包围、覆没），攻方停下
    for _, d in ipairs(fd) do
      if d.hp <= 0.5 then killDiv(d, fa[1].nat)
      elseif d.org <= G.RETREAT_ORG then
        local q = retreatTo(d)
        if q then
          startRetreat(d, q)
          ev({ k = "retreat", id = d.id, p = p })
        else
          ev({ k = "encircled", id = d.id, p = p, n = d.nat })
          killDiv(d, fa[1].nat)
        end
      end
    end
    for _, a in ipairs(fa) do
      if a.hp <= 0.5 then killDiv(a, fd[1].nat)
      elseif a.org <= G.RETREAT_ORG then
        a.attacking = nil
        a.path = {}
        a.prog = 0
      end
    end
    -- 战斗条：两边还剩的（组织度 × 兵力）
    local sa, sd = 0, 0
    for _, d in ipairs(att) do if X.divs[d.id] then sa += d.org * d.hp end end
    for _, d in ipairs(defn) do if X.divs[d.id] and not d.retreat then sd += d.org * d.hp end end
    bt.ratio = sa / max(1, sa + sd)
    return nil
  end

  ---------------------------------------------------------------- 每个钟头

  function X.warHour()
    local P = X.map.P
    local list = {}
    for _, d in pairs(X.divs) do
      d.battle = nil
      list[#list + 1] = d
    end
    table.sort(list, function(a, b) return a.id < b.id end)
    -- 1) 走：前面的省有敌军 = 进攻（停在原地打）；没人的敌省 = 走进去占领；自己的 / 盟友的省 = 走过去
    for _, d in ipairs(list) do
      local nxt = d.path[1]
      if nxt and X.divs[d.id] then
        d.still = 0
        d.entrench = 0
        if d.retreat and hostile(d.nat, nxt) then
          -- 撤退的路被切断了：换一个方向，没有就是被包围
          local q = retreatTo(d)
          if q then
            startRetreat(d, q)
          else
            ev({ k = "encircled", id = d.id, p = d.prov, n = d.nat })
            killDiv(d, X.provCtrl[nxt])
          end
        elseif not d.retreat and hostile(d.nat, nxt) and hasEnemy(d.nat, nxt) then
          d.prog = 0
          if d.org > d.maxOrg * 0.1 then
            d.attacking = nxt
            if not X.battles[nxt] then
              X.battles[nxt] = { p = nxt, t0 = X.hour, ratio = 0.5 }
              ev({ k = "battle", p = nxt, n = d.nat })
            end
          else
            -- 组织度太低打不了：原地等着回（命令留着）
            d.attacking = nil
          end
        elseif passable(d.nat, nxt) then
          d.attacking = nil
          local t = G.TERRAIN[P[nxt].terrain] or G.TERRAIN.plains
          local infra = X.stl[P[nxt].state].infra
          local sp = d.base.speed * (0.82 + infra * 0.06) / t.move
          if d.retreat then sp *= 1.25 end
          sp *= 0.6 + 0.4 * max(0, d.org) / max(1, d.maxOrg)   -- 组织度低走得慢
          if d.oos then sp *= 0.7 end
          d.prog += sp
          local dist = X.map.provDist(d.prov, nxt)
          if d.prog >= dist then
            if hostile(d.nat, nxt) then
              if hasEnemy(d.nat, nxt) then
                -- 这个钟头刚有敌军进来：打
                d.prog = 0
                d.attacking = nxt
              else
                capture(d, nxt)
                setProv(d, nxt)
                table.remove(d.path, 1)
                d.prog = 0
              end
            else
              setProv(d, nxt)
              table.remove(d.path, 1)
              d.prog = 0
            end
            if d.retreat and #d.path == 0 then d.retreat = nil end
          end
        else
          -- 前面的省走不了了（停战、中立）：停下
          d.path = {}
          d.prog = 0
          d.attacking = nil
          d.retreat = nil
        end
      elseif X.divs[d.id] then
        d.attacking = nil
        d.retreat = nil
        d.still = (d.still or 0) + 1
        d.entrench = min(1, d.still / (G.ENTRENCH_DAYS * 24) * (1 + (d.base.eff.entrench or 0)))
      end
    end
    -- 2) 战斗
    local bl = {}
    for p in pairs(X.battles) do bl[#bl + 1] = p end
    table.sort(bl)
    for _, p in ipairs(bl) do
      local bt = X.battles[p]
      local res = battleHour(p, bt)
      if res then
        X.battles[p] = nil
        ev({ k = "battleEnd", p = p, w = res })
        if res == "att" then
          -- 守军没了：进攻方接着往里走（算已经走了一半）
          for _, q in ipairs(P[p].nbl) do
            for _, d in ipairs(byProv[q] or {}) do
              if d.attacking == p then
                d.attacking = nil
                d.prog = X.map.provDist(d.prov, p) * 0.5
              end
            end
          end
        end
      end
    end
    -- 3) 组织度：不在打仗的回（被切断的回得很慢、撤退的回得慢）
    for _, d in ipairs(list) do
      if X.divs[d.id] and not d.battle then
        local k = 1 + (d.base.eff.orgRegen or 0)
        if d.retreat then k *= 0.3 end
        if d.oos then k *= 0.25 end
        d.org = min(d.maxOrg, d.org + G.ORG_REGEN * k)
      end
    end
    -- 4) 自己站在敌占省里、又没在撤退（撤退慢了、同一个钟头两边都进来）：
    --    有没撤退的敌军 → 这边撤（没处撤 = 覆没）；没有 → 这个省收回来
    for _, d in ipairs(list) do
      if X.divs[d.id] and not d.retreat and not d.attacking and #d.path == 0 then
        local c = X.provCtrl[d.prov]
        if c ~= d.nat and X.atWar(d.nat, c) then
          if hasEnemy(d.nat, d.prov) then
            local q = retreatTo(d)
            if q then startRetreat(d, q) else killDiv(d, c) end
          else
            capture(d, d.prov)
          end
        end
      end
    end
  end

  ---------------------------------------------------------------- 同步：部队、省、战斗（每 0.25 秒）

  -- 一个师 14 字节：编号、国家、在哪个省、往哪个省、走了几成、组织度、兵力、主要兵种、状态位
  --   状态位：1 进攻、2 撤退、4 在打仗、8 在走、16 被切断
  local REC = "<I4BI2I2BBBBB"
  X.DIV_REC = REC
  local sentDiv = {}   -- [Player] = { [id] = rec }
  local lastNatDay = -1
  local function divRec(d)
    local nxt = d.path[1] or 0
    local frac = 0
    if nxt ~= 0 then frac = math.clamp(floor(d.prog / max(1, X.map.provDist(d.prov, nxt)) * 255), 0, 255) end
    local fl = 0
    if d.attacking then fl += 1 end
    if d.retreat then fl += 2 end
    if d.battle then fl += 4 end
    if nxt ~= 0 then fl += 8 end
    if d.oos then fl += 16 end
    return string.pack(REC, d.id, d.nat, d.prov, nxt, frac, math.clamp(floor(d.org / max(1, d.maxOrg) * 255), 0, 255),
      math.clamp(floor(d.hp / max(1, d.maxHp) * 255), 0, 255), KIND_IDX[d.kind] or 1, fl)
  end
  X.divRec = divRec
  function X.publish()
    local recs = {}
    for id, d in pairs(X.divs) do recs[id] = divRec(d) end
    local provs = {}
    for p in pairs(X.provDirty) do provs[#provs + 1] = { p, X.provCtrl[p], X.provOwner[p], X.forts[p] or 0 } end
    table.clear(X.provDirty)
    local stl = {}
    for sid in pairs(X.stlDirty) do
      local d = X.stl[sid]
      stl[#stl + 1] = { sid, d.civ, d.mil, d.infra, d.aa, d.owner }
    end
    table.clear(X.stlDirty)
    local battles = {}
    for p, bt in pairs(X.battles) do battles[#battles + 1] = { p, floor((bt.ratio or 0.5) * 100), bt.an or 0, bt.dn or 0 } end
    local nats, wars = nil, nil
    local day = floor(X.hour / 24)
    if X.warsDirty or day ~= lastNatDay then
      lastNatDay = day
      nats = {}
      for nid, n in pairs(X.N) do
        nats[tostring(nid)] = { camp = n.camp, dead = n.dead or nil, war = n.war or nil, divs = n.divCount or 0, civ = n.civ, mil = n.mil, vp = n.vpNow,
          vp0 = n.vp0 }
      end
    end
    if X.warsDirty then wars = X.warsPub() end
    X.warsDirty = false
    local evs = X.events
    X.events = {}
    X.goneDivs = {}
    for _, pl in ipairs(X.viewerList()) do
      local s = sentDiv[pl]
      if not s then
        s = {}
        sentDiv[pl] = s
      end
      local parts = {}
      for id, rec in pairs(recs) do
        if s[id] ~= rec then
          s[id] = rec
          parts[#parts + 1] = rec
        end
      end
      local goneL = {}
      for id in pairs(s) do
        if not recs[id] then
          s[id] = nil
          goneL[#goneL + 1] = id
        end
      end
      local msg = { k = "upd", hour = X.hour, speed = X.speed, paused = X.paused, tension = floor(X.tension or 0),
        provs = (#provs > 0) and provs or nil, stl = (#stl > 0) and stl or nil,
        divs = (#parts > 0) and table.concat(parts) or nil, gone = (#goneL > 0) and goneL or nil, battles = battles, nats = nats, wars = wars,
        ev = (#evs > 0) and evs or nil, over = X.over }
      X.R.Gs:FireClient(pl, msg)
    end
    for pl in pairs(sentDiv) do
      if not pl.Parent then sentDiv[pl] = nil end
    end
  end
  -- 新进来 / 重发一整份：部队也从头发
  local pushInit0 = X.pushInit
  X.pushInit = function(pl)
    if pl then sentDiv[pl] = {} else table.clear(sentDiv) end
    pushInit0(pl)
  end
  -- 自己的师：名字、编制（界面的列表）、走的路（地图上的箭头）
  function X.ownDivs(n)
    local own, paths = {}, {}
    for id, d in pairs(X.divs) do
      if d.nat == n.id then
        own[tostring(id)] = { d.name, d.tid }
        if #d.path > 0 then paths[tostring(id)] = d.path end
      end
    end
    return own, paths
  end
  -- 点一个师看细节（界面的师面板）
  function X.divInfo(d)
    local n = X.N[d.nat]
    local tp = n and n.tpls[d.tid]
    local b = d.base
    local eq = {}
    for e, c in pairs(d.need) do eq[e] = { floor(d.eq[e] or 0), c, floor((d.eqGen[e] or 1) * 10) / 10 } end
    return { k = "div", id = d.id, name = d.name, nat = d.nat, tpl = tp and tp.name or "?", tid = d.tid, prov = d.prov, path = d.path,
      org = floor(d.org * 10) / 10, maxOrg = floor(d.maxOrg * 10) / 10, hp = floor(d.hp * 10) / 10, maxHp = b.hp, man = floor(d.man), maxMan = d.maxMan,
      soft = floor(b.soft), hard = floor(b.hard), def = floor(b.def), brk = floor(b.brk), armor = floor(b.armor), pierce = floor(b.pierce),
      hardness = floor(b.hardness * 100), width = b.width, speed = floor(b.speed * 10) / 10, entrench = floor(d.entrench * 100), eq = eq,
      oos = d.oos or nil, retreat = d.retreat or nil, attacking = d.attacking }
  end

  ---------------------------------------------------------------- 命令

  local C2 = X.CMD
  C2.tplSave = function(pl, n, tid, name, cols, sup)
    tid = floor(tonumber(tid) or 0)
    local v = validTpl(n, cols, sup)
    if not v then return false end
    if tid > 0 and n.tpls[tid] then
      local tp = n.tpls[tid]
      tp.name = string.sub(tostring(name or tp.name), 1, 30)
      tp.cols, tp.sup = v.cols, v.sup
      for _, d in pairs(X.divs) do
        if d.nat == n.id and d.tid == tid then
          d.kind = mainKind(tp)
          refreshBase(d)
          refreshHp(d)
          d.org = min(d.org, d.maxOrg)
        end
      end
      return true
    end
    return X.addTemplate(n, { name = name, cols = v.cols, sup = v.sup }) ~= nil
  end
  C2.tplDel = function(pl, n, tid)
    tid = floor(tonumber(tid) or 0)
    for _, d in pairs(X.divs) do if d.nat == n.id and d.tid == tid then return false end end
    n.tpls[tid] = nil
    return true
  end
  C2.train = function(pl, n, tid, cnt) return X.train(n, tid, cnt) end
  C2.untrain = function(pl, n, i)
    i = floor(tonumber(i) or 0)
    local tr = n.training[i]
    if tr then
      n.man += tr.man
      table.remove(n.training, i)
    end
  end
  C2.move = function(pl, n, ids, p) return X.order(n, ids, p) end
  C2.stop = function(pl, n, ids)
    for _, id in ipairs(type(ids) == "table" and ids or {}) do
      local d = X.divs[tonumber(id) or -1]
      if d and d.nat == n.id and not d.retreat then d.path, d.prog, d.attacking = {}, 0, nil end
    end
  end
  C2.divInfo = function(pl, n, id)
    local d = X.divs[tonumber(id) or -1]
    if d then X.R.Gs:FireClient(pl, X.divInfo(d)) end
  end
  C2.justify = function(pl, n, t) return X.justify(n, t) end
  C2.declare = function(pl, n, t)
    t = floor(tonumber(t) or 0)
    local j = n.justify
    if not j or j.t ~= t or j.prog < G.JUSTIFY_DAYS then return false end
    n.justify = nil
    return X.declare(n.id, t)
  end
end

return GsWar

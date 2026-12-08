--!optimize 2
-- 大战略（服务器）——电脑国家，每天想一次：
--   经济：建设队列（先民用工厂、再军用工厂；打仗了修边境要塞）、生产线按缺口分工厂、研究、国策、法令；
--   军队：征兵（人力、装备撑得住就练）、编制升级（有自行火炮了换上）；
--   前线：每个师分到一段前线（自己的边境省，没有就去盟友的前线），兵力占优就打相邻的敌省，空的敌省派人去占；
--   外交：世界紧张度够了，盟主对另一个阵营的盟主准备战争理由、宣战；好战的电脑欺负弱小的中立邻国
--   性格（persona）：rush 猛攻（多军工、多打）、tech 科技（多民用、多研究）、raid 偷袭（打弱的）
local GsAI = {}

function GsAI.attach(X)
  local G = X.G
  local floor, max, min = math.floor, math.max, math.min

  local PERSONA = {
    rush = { civTo = 0.45, attackRatio = 1.15, research = { "doc", "armor", "inf", "art", "ind", "elec" }, doc = "docA1",
      focus = { "reform", "mobil", "armorF", "plan", "heavy", "milInd", "combined", "reserve", "elite", "stance", "artF", "doctrine", "infraF",
        "survey", "autom", "rare", "arsenal", "lab", "univ", "chips", "frontier" } },
    tech = { civTo = 0.62, attackRatio = 1.5, research = { "ind", "elec", "doc", "armor", "inf", "art" }, doc = "docB1",
      focus = { "plan", "lab", "heavy", "infraF", "univ", "chips", "frontier", "survey", "milInd", "rare", "autom", "arsenal", "reform", "artF",
        "doctrine", "stance", "mobil", "armorF", "combined", "reserve", "elite" } },
    raid = { civTo = 0.52, attackRatio = 1.3, research = { "doc", "art", "inf", "armor", "ind", "elec" }, doc = "docC1",
      focus = { "plan", "reform", "heavy", "artF", "mobil", "milInd", "infraF", "doctrine", "survey", "reserve", "combined", "stance", "rare",
        "autom", "arsenal", "armorF", "elite", "lab", "univ", "chips", "frontier" } },
  }
  -- 外交那一支：在阵营里的往「战争准备 → 举国一致」走；中立的走「不结盟 → 全民国防」
  local DIPLO_CAMP = { "warPrep", "unity" }
  local DIPLO_NEUTRAL = { "nonAl", "defense", "unity" }

  local function persona(n) return PERSONA[n.ai and n.ai.persona or "rush"] or PERSONA.rush end
  local function day() return floor(X.hour / 24) end

  ---------------------------------------------------------------- 经济

  local function ownStates(n)
    local out = {}
    for _, st in ipairs(X.map.S) do
      if X.stl[st.id].owner == n.id and X.stateCtrl(st.id) == n.id then out[#out + 1] = st end
    end
    return out
  end
  local function aiBuild(n, pe)
    local law = G.LAW_ECO[n.lawE]
    local free = n.civ - math.ceil(n.civ * law.cons)
    local want = max(1, math.ceil(free / G.MAX_FACT_PROJ)) + 1
    if #n.cons >= want then return end
    local states = ownStates(n)
    table.sort(states, function(a, b)
      local fa, fb = X.freeSlots(a.id), X.freeSlots(b.id)
      if fa ~= fb then return fa > fb end
      return a.id < b.id
    end)
    local civShare = n.civ / max(1, n.civ + n.mil)
    local d = day()
    for _ = 1, want - #n.cons do
      local kind
      -- 开头一年多半盖民用工厂（滚雪球），之后、打仗了盖军用
      if (d < 420 and civShare < pe.civTo and not n.war) or civShare < 0.3 then kind = "civ" else kind = "mil" end
      local placed = false
      for _, st in ipairs(states) do
        if X.canBuild(n, kind, st.id) then
          placed = X.queueBuild(n, kind, st.id)
          break
        end
      end
      if not placed then
        -- 建筑位满了：修基础设施（资源多的地区先修）、首都防空
        local best, bv = nil, -1
        for _, st in ipairs(states) do
          local r = 0
          for _, v in pairs(st.res) do r += v end
          local v = r + st.slots * 0.5 - X.stl[st.id].infra * 3
          if X.canBuild(n, "infra", st.id) and v > bv then bv, best = v, st.id end
        end
        if best then X.queueBuild(n, "infra", best)
        elseif X.canBuild(n, "aa", n.capState) then X.queueBuild(n, "aa", n.capState) end
      end
    end
    -- 打仗了：前线的省修要塞（最多 3 级）
    if n.war and #n.cons < want + 2 then
      for _, p in ipairs(n.aiFront or {}) do
        if (X.forts[p] or 0) < 3 and X.canBuild(n, "fort", p) then
          X.queueBuild(n, "fort", p)
          break
        end
      end
    end
  end

  -- 生产线：每类装备的缺口（部队缺编 + 训练中的师要的 + 备两成）× 单价 → 按比例分军用工厂
  local function aiProduce(n)
    local need = {}
    for _, d in pairs(X.divs) do
      if d.nat == n.id then
        for e, c in pairs(d.need) do need[e] = (need[e] or 0) + max(0, c - (d.eq[e] or 0)) + c * 0.15 end
      end
    end
    for _, tr in ipairs(n.training) do
      local tp = n.tpls[tr.tid]
      if tp then
        local s = G.divStats(tp, n.eqGen)
        for e, c in pairs(s.eq) do need[e] = (need[e] or 0) + c end
      end
    end
    -- 备着下一批要练的（最常用的编制 × 2）
    local tid = n.aiTpl
    if tid and n.tpls[tid] then
      local s = G.divStats(n.tpls[tid], n.eqGen)
      for e, c in pairs(s.eq) do need[e] = (need[e] or 0) + c * 2 end
    end
    local weight, tot = {}, 0
    for e, c in pairs(need) do
      local def = G.EQ[e]
      if def and (n.eqGen[e] or 0) >= 1 then
        local w = max(0, c - X.stockCount(n, e)) * def.ic
        if w > 0 then
          weight[e] = w
          tot += w
        end
      end
    end
    if tot <= 0 then
      weight = { inf = 1, art = 0.5, at = 0.3, sup = 0.3 }
      tot = 2.1
    end
    -- 现有的线保留（效率不丢），按需要重新分工厂；缺的类别新开线
    local fac = {}
    local left = n.mil
    local order = {}
    for e in pairs(weight) do order[#order + 1] = e end
    table.sort(order, function(a, b)
      if weight[a] ~= weight[b] then return weight[a] > weight[b] end
      return a < b
    end)
    for _, e in ipairs(order) do
      local f = min(left, floor(n.mil * weight[e] / tot + 0.5))
      if f < 1 and left > 0 then f = 1 end
      fac[e] = f
      left -= f
    end
    if left > 0 and order[1] then fac[order[1]] += left end
    -- 同类的线按顺序分（一条最多 15 座，不够再开一条）；用不上的线停工（不删，效率留着）
    local have = {}
    for _, ln in ipairs(n.lines) do
      have[ln.eq] = have[ln.eq] or {}
      table.insert(have[ln.eq], ln)
      ln.fac = 0
    end
    for _, e in ipairs(order) do
      local f = fac[e] or 0
      local lines = have[e] or {}
      local i = 1
      while f > 0 do
        local ln = lines[i]
        if not ln then
          if not X.addLine(n, e) then break end
          ln = n.lines[#n.lines]
          ln.fac = 0
        end
        ln.fac = min(G.MAX_FACT_LINE, f)
        f -= ln.fac
        i += 1
      end
    end
    -- 停工的空线太多：删掉
    for i = #n.lines, 1, -1 do
      if n.lines[i].fac == 0 and #n.lines > 10 then table.remove(n.lines, i) end
    end
  end

  local function aiResearch(n, pe)
    for slot = 1, n.nslots do
      if not n.slots[slot] then
        local pick = nil
        -- 学说：先走性格那条路
        if not n.techs[pe.doc] and X.canResearch(n, pe.doc) then pick = pe.doc end
        if not pick then
          for _, cat in ipairs(pe.research) do
            local best, by = nil, 9999
            for _, k in ipairs(G.TECH_LIST) do
              local t = G.TECH[k]
              if t.cat == cat and X.canResearch(n, k) and t.year < by then by, best = t.year, k end
            end
            if best and G.TECH[best].year <= G.dateOf(X.hour) + 1 then
              pick = best
              break
            end
          end
        end
        if not pick then
          for _, k in ipairs(G.TECH_LIST) do
            if X.canResearch(n, k) then
              pick = k
              break
            end
          end
        end
        if pick then X.startResearch(n, slot, pick) end
      end
    end
  end

  local function aiFocus(n, pe)
    if n.focus then return end
    -- 外交那一支插在前面几个之后：先「外交方针」，然后看在不在阵营
    local list = {}
    for i, k in ipairs(pe.focus) do
      list[#list + 1] = k
      if i == 2 then list[#list + 1] = "stance" end
      if i == 4 then
        for _, k2 in ipairs((n.camp == "neutral") and DIPLO_NEUTRAL or DIPLO_CAMP) do list[#list + 1] = k2 end
      end
    end
    for _, k in ipairs(list) do
      if X.canFocus(n, k) and not (G.FOCUS[k].eff and G.FOCUS[k].eff.camp) then
        X.startFocus(n, k)
        return
      end
    end
    for _, k in ipairs(G.FOCUS_LIST) do
      if X.canFocus(n, k) and not (G.FOCUS[k].eff and G.FOCUS[k].eff.camp) then
        X.startFocus(n, k)
        return
      end
    end
  end

  local function aiLaws(n)
    if n.pp < G.LAW_COST + 10 then return end
    -- 人力不够了：征兵法往上
    local manLow = n.man < 15000
    if (manLow or n.war) and n.lawC < #G.LAW_CONS then
      local L = G.LAW_CONS[n.lawC + 1]
      if (not L.needWs or n.ws >= L.needWs) and (not L.war or n.war) then
        if X.setLaw(n, "cons", n.lawC + 1) then return end
      end
    end
    if n.lawE < #G.LAW_ECO then
      local L = G.LAW_ECO[n.lawE + 1]
      if (not L.needWs or n.ws >= L.needWs) and (not L.war or n.war) then X.setLaw(n, "eco", n.lawE + 1) end
    end
  end

  ---------------------------------------------------------------- 军队

  -- 编制：有自行火炮了，机械化、装甲师加一列自行火炮（牵引炮换掉）；有无人机了加无人机连
  local function aiTemplates(n)
    for tid, tp in pairs(n.tpls) do
      local changed = false
      local cols = {}
      local hasSpg = false
      local mobile = tp.name == "机械化师" or tp.name == "装甲师"
      for c, col in ipairs(tp.cols) do
        cols[c] = {}
        for r, k in ipairs(col) do
          local nk = k
          if k == "art" and n.bat.spg and mobile then nk = "spg" end
          if nk == "spg" then hasSpg = true end
          cols[c][r] = nk
          if nk ~= k then changed = true end
        end
      end
      if mobile and n.bat.spg and not hasSpg and #cols < G.COLS then
        cols[#cols + 1] = (tp.name == "装甲师") and { "spg" } or { "spg", "spg" }
        changed = true
      end
      local sup = table.clone(tp.sup)
      if n.bat.drone and #sup < G.SUP_SLOTS then
        local has = false
        for _, k in ipairs(sup) do if k == "drone" then has = true end end
        if not has then
          sup[#sup + 1] = "drone"
          changed = true
        end
      end
      if changed then X.CMD.tplSave(nil, n, tid, tp.name, cols, sup) end
    end
  end
  local function tplByName(n, name)
    local best = nil
    for tid, tp in pairs(n.tpls) do
      if tp.name == name and (not best or tid < best) then best = tid end
    end
    return best
  end
  local function aiTrain(n, pe)
    -- 现有的师缺装备缺得多：先补现有的，不练新的
    local miss, need = 0, 0
    for _, d in pairs(X.divs) do
      if d.nat == n.id then
        for e, c in pairs(d.need) do
          need += c * ((G.EQ[e] and G.EQ[e].ic) or 1)
          miss += max(0, c - (d.eq[e] or 0)) * ((G.EQ[e] and G.EQ[e].ic) or 1)
        end
      end
    end
    if need > 0 and miss / need > 0.12 then return end
    -- 要多少个师：看军用工厂、人力撑得住多少；打仗了多要
    local divs = n.divCount or 0
    local want = floor(8 + n.mil * 0.8 + (n.war and 6 or 0) + (X.tension or 0) / 100 * 6)
    if divs + #n.training >= want then return end
    -- 仓库撑不住：先不练（训练中的已经够多了）
    if #n.training >= max(2, floor(n.mil / 6)) then return end
    local pick = "步兵师"
    local r = (day() * 7 + n.id * 13) % 10
    if (n.eqGen.mbt or 0) >= 1 and r < ((pe == PERSONA.rush) and 3 or 2) and n.mil >= 10 then pick = "装甲师"
    elseif (n.eqGen.ifv or 0) >= 1 and r < 4 and n.mil >= 8 then pick = "机械化师" end
    local tid = tplByName(n, pick) or tplByName(n, "步兵师")
    n.aiTpl = tplByName(n, "步兵师")
    if tid then X.train(n, tid, 1) end
  end

  ---------------------------------------------------------------- 前线

  -- 一个省「多危险」：相邻的敌军（或者没开战的别国）有多少
  local function enemyPowerAround(n, p)
    local s = 0
    for _, q in ipairs(X.map.P[p].nbl) do
      for _, d in ipairs(X.byProv[q] or {}) do
        if X.atWar(n.id, d.nat) and not d.retreat then s += d.org * d.hp / 100 end
      end
    end
    return s
  end
  local function defenseOf(list, p)
    local terr = G.TERRAIN[X.map.P[p].terrain] or G.TERRAIN.plains
    local s = 0
    for _, d in ipairs(list) do
      s += (d.base.def * terr.def * (1 + d.entrench * G.ENTRENCH_MAX) + d.base.soft * 0.5) * (d.hp / max(1, d.maxHp)) * (0.3 + 0.7 * d.org / max(1, d.maxOrg))
    end
    return s * (1 + (X.forts[p] or 0) * 0.12)
  end

  local function aiArmy(n, pe)
    local P = X.map.P
    -- 前线：自己控制、挨着敌军控制的省；没有就是盟友的前线；不打仗：挨着最可能打起来的邻国
    local front, frontSet = {}, {}
    local function addFront(p)
      if not frontSet[p] then
        frontSet[p] = true
        front[#front + 1] = p
      end
    end
    if n.war then
      for p in ipairs(P) do
        if X.provCtrl[p] == n.id then
          for _, q in ipairs(P[p].nbl) do
            if X.hostile(n.id, q) then
              addFront(p)
              break
            end
          end
        end
      end
      if #front == 0 then
        for p in ipairs(P) do
          local c = X.provCtrl[p]
          if c ~= n.id and X.allied(c, n.id) then
            for _, q in ipairs(P[p].nbl) do
              if X.hostile(n.id, q) then
                addFront(p)
                break
              end
            end
          end
        end
      end
    end
    if #front == 0 then
      -- 和平时：边境（挨着不是盟友的国家；准备战争理由的对象优先）
      local tgt = n.justify and n.justify.t
      for p in ipairs(P) do
        if X.provCtrl[p] == n.id then
          for _, q in ipairs(P[p].nbl) do
            local c = X.provCtrl[q]
            if c ~= n.id and not X.allied(c, n.id) and (not tgt or c == tgt) then
              addFront(p)
              break
            end
          end
        end
      end
      if #front == 0 and tgt then
        for p in ipairs(P) do
          if X.provCtrl[p] == n.id then
            for _, q in ipairs(P[p].nbl) do
              if X.provCtrl[q] ~= n.id and not X.allied(X.provCtrl[q], n.id) then
                addFront(p)
                break
              end
            end
          end
        end
      end
    end
    n.aiFront = front
    if #front == 0 then return end
    local mine = {}
    for _, d in pairs(X.divs) do if d.nat == n.id then mine[#mine + 1] = d end end
    table.sort(mine, function(a, b) return a.id < b.id end)
    if #mine == 0 then return end
    -- 每个前线省要几个师：按危险程度分（至少一个）
    local threat, tsum = {}, 0
    for _, p in ipairs(front) do
      local t = 1 + enemyPowerAround(n, p) + ((P[p].vp or 0) > 0 and 0.5 or 0)
      threat[p] = t
      tsum += t
    end
    local quota = {}
    for _, p in ipairs(front) do quota[p] = max(1, floor(#mine * threat[p] / tsum + 0.5)) end
    -- 已经在前线的师留着；多出来的、在后方的派去缺人的前线省
    local at = {}
    for _, d in ipairs(mine) do
      local p = d.path[#d.path] or d.prov
      at[p] = (at[p] or 0) + 1
    end
    for _, d in ipairs(mine) do
      if not d.retreat and not d.battle and not d.attacking then
        local p = d.path[#d.path] or d.prov
        local over = (not frontSet[p]) or (at[p] > quota[p] + 1)
        if over then
          -- 找最缺人的前线省（近的优先）
          local best, bv = nil, -1e9
          for _, f in ipairs(front) do
            local lack = quota[f] - (at[f] or 0)
            if lack > 0 then
              local dx, dz = P[f].x - P[d.prov].x, P[f].z - P[d.prov].z
              local v = lack * 400 - math.sqrt(dx * dx + dz * dz)
              if v > bv then bv, best = v, f end
            end
          end
          if best and best ~= p and X.orderDiv(d, best) then
            at[p] -= 1
            at[best] = (at[best] or 0) + 1
          end
        end
      end
    end
    -- 空着的前线省（挨着敌省却一个师都没有）：从富余最多的前线省调一个过去（一天最多调 6 个）
    local moved = 0
    for _, f in ipairs(front) do
      if (at[f] or 0) == 0 and moved < 6 then
        local donor, dv = nil, 0
        for _, g in ipairs(front) do
          local surplus = (at[g] or 0) - (quota[g] or 1)
          if (at[g] or 0) >= 2 and surplus >= dv then
            local dx, dz = P[f].x - P[g].x, P[f].z - P[g].z
            local v = surplus + 1 - math.sqrt(dx * dx + dz * dz) / 2000
            if v > dv or not donor then dv, donor = v, g end
          end
        end
        if donor then
          for _, d in ipairs(X.byProv[donor] or {}) do
            if d.nat == n.id and not d.retreat and not d.battle and not d.attacking and #d.path == 0 then
              if X.orderDiv(d, f) then
                at[donor] -= 1
                at[f] = 1
                moved += 1
              end
              break
            end
          end
        end
      end
    end
    if not n.war then return end
    -- 进攻：前线省里组织度、兵力够的师，打相邻的敌省（空的直接占；有人的先预判这一仗）
    local busy = {}
    local function ready(d)
      return d.nat == n.id and not d.retreat and #d.path == 0 and d.org > d.maxOrg * 0.8 and d.hp > d.maxHp * 0.6 and not d.oos
    end
    for _, p in ipairs(front) do
      local here = {}
      for _, d in ipairs(X.byProv[p] or {}) do
        if ready(d) then here[#here + 1] = d end
      end
      if #here > 0 then
        -- 目标：相邻敌省里最弱的（空的最先）
        local tgt, tv = nil, math.huge
        for _, q in ipairs(P[p].nbl) do
          if X.hostile(n.id, q) and not busy[q] then
            local en = X.enemiesIn(n.id, q)
            local v = defenseOf(en, q) - (P[q].vp or 0) * 3
            if v < tv then tv, tgt = v, q end
          end
        end
        if tgt then
          local en = X.enemiesIn(n.id, tgt)
          if #en == 0 then
            -- 空的：派一个去（周围还有敌军就留一个守）
            local d = here[#here]
            if #here > 1 or enemyPowerAround(n, p) < 0.5 then X.orderDiv(d, tgt) end
          else
            -- 有人：相邻的己方省里准备好的师一起上（排得上宽度的再多带几个当预备队），先预判这一仗
            local group, dirs = {}, {}
            local nd = 0
            local function addDir(q)
              if not dirs[q] then
                dirs[q] = true
                nd += 1
              end
            end
            for _, d in ipairs(here) do
              group[#group + 1] = d
              addDir(p)
            end
            for _, q2 in ipairs(P[tgt].nbl) do
              if q2 ~= p and frontSet[q2] then
                for _, d in ipairs(X.byProv[q2] or {}) do
                  if ready(d) then
                    group[#group + 1] = d
                    addDir(q2)
                  end
                end
              end
            end
            local terr = G.TERRAIN[P[tgt].terrain] or G.TERRAIN.plains
            local maxW = (terr.width + G.WIDTH_EXTRA * min(2, nd - 1)) * 1.6
            table.sort(group, function(a, b)
              local va, vb = a.base.soft + a.base.hard + a.base.brk, b.base.soft + b.base.hard + b.base.brk
              if va ~= vb then return va > vb end
              return a.id < b.id
            end)
            local w, cut = 0, {}
            for _, d in ipairs(group) do
              if w + d.base.width <= maxW or #cut == 0 then
                cut[#cut + 1] = d
                w += d.base.width
              end
            end
            group = cut
            local ratio = X.predict(group, en, tgt, nd)
            if ratio >= pe.attackRatio then
              -- 每个省至少留一个守着（除了这个目标，那个省不挨着别的敌省就不用留）
              local left = {}
              for _, d in ipairs(group) do
                left[d.prov] = (left[d.prov] or 0) + 1
              end
              for _, d in ipairs(group) do
                local other = false
                for _, q3 in ipairs(P[d.prov].nbl) do
                  if q3 ~= tgt and X.hostile(n.id, q3) and X.hasEnemy(n.id, q3) then other = true end
                end
                if left[d.prov] > 1 or not other then
                  X.orderDiv(d, tgt)
                  left[d.prov] -= 1
                end
              end
              busy[tgt] = true
            end
          end
        end
      end
    end
  end

  ---------------------------------------------------------------- 外交

  local function neighbors(n)
    local set = {}
    for p in ipairs(X.map.P) do
      if X.provCtrl[p] == n.id then
        for _, q in ipairs(X.map.P[p].nbl) do
          local c = X.provCtrl[q]
          if c ~= n.id then set[c] = true end
        end
      end
    end
    return set
  end
  local function aiDiplomacy(n, pe)
    if n.justify then
      -- 理由准备好了：宣战
      local j = n.justify
      if j.prog >= G.JUSTIFY_DAYS then
        n.justify = nil
        X.declare(n.id, j.t)
      end
      return
    end
    if n.pp < G.JUSTIFY_COST + 20 then return end
    local d = day()
    -- 盟主：紧张度够了，对另一个阵营的盟主
    if n.leader and n.camp ~= "neutral" and (X.tension or 0) >= 45 and d >= 120 then
      local other = X.leaders[(n.camp == "west") and "east" or "west"]
      local on = other and X.N[other]
      if on and not on.dead and on.camp ~= n.camp and not X.atWar(n.id, other) then
        X.justify(n, other)
        return
      end
    end
    -- 扩张：偷袭 / 猛攻性格的、紧张度高了，挑兵比自己少得多的邻国（中立的，或者另一个阵营的——那就是阵营大战）；
    --   不打仗的时候每 60 天想一次，打着仗的时候少想（别两线作战）
    local hungry = (pe == PERSONA.raid and d >= 180) or (pe == PERSONA.rush and d >= 240) or ((X.tension or 0) >= 90 and d >= 300)
    if hungry and ((d + n.id * 17) % (n.war and 200 or 100) == 0) then
      local nb = neighbors(n)
      local best, bv = nil, 0
      for c in pairs(nb) do
        local o = X.N[c]
        if o and not o.dead and not X.allied(n.id, c) and not X.atWar(n.id, c) then
          -- 两边都算上盟友（宣战的时候两边的阵营一起参战）
          local mine, tot = 0, 0
          for _, o2 in pairs(X.N) do
            if not o2.dead then
              if X.allied(o2.id, n.id) then mine += o2.divCount or 0 end
              if X.allied(o2.id, c) then tot += o2.divCount or 0 end
            end
          end
          local v = mine / max(1, tot)
          if v > 2 and v > bv then bv, best = v, c end
        end
      end
      if best then X.justify(n, best) end
    end
  end

  ---------------------------------------------------------------- 每天

  function X.aiDay()
    local d = day()
    for _, n in pairs(X.N) do
      if not n.dead and n.ai then
        local pe = persona(n)
        local ok, err = pcall(function()
          aiBuild(n, pe)
          if d % 3 == 0 or d < 2 then aiProduce(n) end
          aiResearch(n, pe)
          aiFocus(n, pe)
          aiLaws(n)
          if d % 10 == 0 then aiTemplates(n) end
          aiTrain(n, pe)
          aiArmy(n, pe)
          aiDiplomacy(n, pe)
        end)
        if not ok then X.S.report("大战略电脑", err) end
      end
    end
  end
end

return GsAI

--!optimize 2
-- 大战略——地图：按种子算出一块原创的大陆（服务器、客户端各算一遍，一模一样），不走网络。
--   240 × 160 个格（一格 8 格宽 = 8 公里），地图中心在 (OX, *, OZ)：离沙盘（原点）、首都（z = 5000）都远，三块地形互不挡。
--   步骤：陆地（分形噪声 + 四边往下沉，只留最大的一块）→ 高度、湿度、山脊 → 每格的地形 →
--   省份（泊松撒种子、带一点噪声的最短路往外长：边界弯弯曲曲、每个省连成一片）→ 地区（三到六个省一组）→ 国家（十二个，轮流往外长、大小差不多）→
--   每个地区的等级、建筑位、人口、资源、开局的工厂和基础设施；首都、大城市、胜利点；名字
local RM = require(script.Parent:WaitForChild("RtsMap"))
local G = require(script.Parent:WaitForChild("GsDefs"))
local Names = require(script.Parent:WaitForChild("GsNames"))
local hash2, vnoise = RM.hash2, RM.vnoise
local floor, abs, sqrt, max, min = math.floor, math.abs, math.sqrt, math.max, math.min

local M = {}
M.W, M.H, M.CELL = 240, 160, 8
M.OX, M.OZ = 0, -7000
M.SEA = 21          -- 海面
M.BASE = 22.5       -- 平地
M.BOTTOM = -12      -- 地形底（写体素到这里）

local function fbm(x, z, s, oct)
  local a, f, sum, norm = 1, 1, 0, 0
  for o = 1, oct do
    sum += vnoise(x * f, z * f, s + o * 101) * a
    norm += a
    a *= 0.5
    f *= 2.03
  end
  return sum / norm
end
M.fbm = fbm
-- 边界的弯（第七十包）：按位置的二维噪声，弯的长度约 40 格、最多挪约 3.5 格。
--   客户端画国界、省界的线按它挪（不再是格子抽稀出来的直线段，整张图不像泰森多边形）；地面颜色的归属、鼠标点选按它反着挪，三样对得上
function M.warp(x, z)
  return (fbm(x / 42, z / 42, 501, 2) - 0.5) * 7, (fbm(x / 42, z / 42, 503, 2) - 0.5) * 7
end

-- 一个 [0,1) 的随机数（种子 + 两个整数）
local function rnd(seed, a, b) return hash2(a, b, seed) end

function M.new(seed)
  seed = math.floor(tonumber(seed) or 1) % 100000
  local W, H = M.W, M.H
  local N = W * H
  local m = { seed = seed, W = W, H = H, CELL = M.CELL, OX = M.OX, OZ = M.OZ }
  local function idx(i, j) return j * W + i + 1 end
  m.idx = idx
  local function ij(k) return (k - 1) % W, floor((k - 1) / W) end
  m.ij = ij

  ---------------------------------------------------------------- 陆地
  local raw = table.create and table.create(N, 0) or {}
  local samples = {}
  for j = 0, H - 1 do
    for i = 0, W - 1 do
      local nx, nz = i / (W - 1) * 2 - 1, j / (H - 1) * 2 - 1
      local e = fbm(i / 34, j / 34, seed, 5)
      local fall = max(abs(nx) ^ 2.6 * 0.95, abs(nz) ^ 2.6 * 1.1)
      local v = e - fall * 0.62
      raw[idx(i, j)] = v
      if (i + j) % 5 == 0 then samples[#samples + 1] = v end
    end
  end
  table.sort(samples)
  local thr = samples[floor(#samples * 0.42) + 1]
  local land = {}
  for k = 1, N do land[k] = raw[k] > thr end
  -- 边上一圈全是海
  for i = 0, W - 1 do land[idx(i, 0)] = false land[idx(i, H - 1)] = false end
  for j = 0, H - 1 do land[idx(0, j)] = false land[idx(W - 1, j)] = false end
  -- 只留最大的一块陆地（小岛变海：现在还没有海军）
  do
    local comp = {}
    local best, bestN = 0, 0
    local cid = 0
    for k = 1, N do
      if land[k] and not comp[k] then
        cid += 1
        local stack, n = { k }, 0
        comp[k] = cid
        while #stack > 0 do
          local c = table.remove(stack)
          n += 1
          local ci, cj = ij(c)
          for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
            local ni, nj = ci + d[1], cj + d[2]
            if ni >= 0 and nj >= 0 and ni < W and nj < H then
              local nk = idx(ni, nj)
              if land[nk] and not comp[nk] then comp[nk] = cid stack[#stack + 1] = nk end
            end
          end
        end
        if n > bestN then best, bestN = cid, n end
      end
    end
    for k = 1, N do if land[k] and comp[k] ~= best then land[k] = false end end
    m.landCells = bestN
  end
  m.land = land

  ---------------------------------------------------------------- 高度、湿度、山脊 → 每格的地形
  local h, cls = {}, {}
  for j = 0, H - 1 do
    for i = 0, W - 1 do
      local k = idx(i, j)
      if land[k] then
        local ridge = 1 - abs(fbm(i / 26, j / 26, seed + 11, 4) * 2 - 1)
        local up = max(0, raw[k] - thr)
        local relief = fbm(i / 9, j / 9, seed + 23, 3)
        local mtn = (ridge > 0.8 and up > 0.05) and (ridge - 0.8) * 5 or 0
        local hh = M.BASE + up * 18 + relief * 2.4 + mtn * 22
        h[k] = hh
        local moist = fbm(i / 30, j / 30, seed + 37, 4)
        local dry = fbm(i / 44, j / 44, seed + 53, 3) + (j / H - 0.5) * 0.35
        local c
        if mtn > 0.55 then c = "mountain"
        elseif mtn > 0.12 or up > 0.32 then c = "hills"
        elseif dry > 0.66 and moist < 0.5 then c = "desert"
        elseif moist > 0.62 and up < 0.08 then c = "marsh"
        elseif moist > 0.53 then c = "forest"
        else c = "plains" end
        cls[k] = c
      else
        h[k] = M.SEA - 2 - max(0, thr - raw[k]) * 30
        cls[k] = "sea"
      end
    end
  end
  m.h, m.cls = h, cls

  ---------------------------------------------------------------- 省份：撒种子（彼此至少隔 D 格）、带噪声的最短路往外长
  local D = 7.6
  local cand = {}
  for k = 1, N do
    if land[k] then cand[#cand + 1] = k end
  end
  -- 按散列排一个固定的乱序
  local key = {}
  for _, k in ipairs(cand) do key[k] = rnd(seed, k, 7) end
  table.sort(cand, function(a, b) return key[a] < key[b] end)
  local BUCK = D
  local bw = floor(W / BUCK) + 1
  local bucket = {}
  local seeds = {}
  for _, k in ipairs(cand) do
    local i, j = ij(k)
    local bi, bj = floor(i / BUCK), floor(j / BUCK)
    local ok = true
    for dj = -1, 1 do
      for di = -1, 1 do
        local b = bucket[(bj + dj) * bw + (bi + di)]
        if b then
          for _, s in ipairs(b) do
            local si, sj = ij(s)
            if (si - i) ^ 2 + (sj - j) ^ 2 < D * D then ok = false break end
          end
        end
        if not ok then break end
      end
      if not ok then break end
    end
    if ok then
      seeds[#seeds + 1] = k
      local bk = bj * bw + bi
      bucket[bk] = bucket[bk] or {}
      table.insert(bucket[bk], k)
    end
  end
  -- 多源最短路（二叉堆）：一步的代价 = 距离 ×（1 + 噪声）——边界自然弯曲；山地贵一点（省份沿山脊分开）
  local prov = {}
  local dist = {}
  local heap, hn = {}, 0
  local function push(d, k, p)
    hn += 1
    local n = hn
    heap[n] = { d, k, p }
    while n > 1 do
      local pa = floor(n / 2)
      if heap[pa][1] <= heap[n][1] then break end
      heap[pa], heap[n] = heap[n], heap[pa]
      n = pa
    end
  end
  local function pop()
    local top = heap[1]
    heap[1] = heap[hn]
    heap[hn] = nil
    hn -= 1
    local n = 1
    while true do
      local l, r = n * 2, n * 2 + 1
      local s = n
      if l <= hn and heap[l][1] < heap[s][1] then s = l end
      if r <= hn and heap[r][1] < heap[s][1] then s = r end
      if s == n then break end
      heap[s], heap[n] = heap[n], heap[s]
      n = s
    end
    return top
  end
  for p, k in ipairs(seeds) do
    dist[k] = 0
    push(0, k, p)
  end
  local NB8 = { { 1, 0, 1 }, { -1, 0, 1 }, { 0, 1, 1 }, { 0, -1, 1 }, { 1, 1, 1.414 }, { -1, 1, 1.414 }, { 1, -1, 1.414 }, { -1, -1, 1.414 } }
  while hn > 0 do
    local t = pop()
    local d, k, p = t[1], t[2], t[3]
    if not prov[k] and dist[k] == d then
      prov[k] = p
      local i, j = ij(k)
      for _, o in ipairs(NB8) do
        local ni, nj = i + o[1], j + o[2]
        if ni >= 0 and nj >= 0 and ni < W and nj < H then
          local nk = idx(ni, nj)
          if land[nk] and not prov[nk] then
            local cost = o[3] * (0.75 + 0.5 * rnd(seed, nk, 19)) * ((cls[nk] == "mountain") and 1.6 or 1)
            local nd = d + cost
            if not dist[nk] or nd < dist[nk] then
              dist[nk] = nd
              push(nd, nk, p)
            end
          end
        end
      end
    end
  end
  m.prov = prov
  -- 每个省：格子、中心、面积、地形（格子里最多的）、沿海、相邻的省
  local P = {}
  for p = 1, #seeds do
    P[p] = { id = p, cells = {}, sx = 0, sz = 0, nb = {}, coastal = false, tcount = {} }
  end
  for k = 1, N do
    local p = prov[k]
    if p then
      local pr = P[p]
      local i, j = ij(k)
      pr.cells[#pr.cells + 1] = k
      pr.sx += i
      pr.sz += j
      pr.tcount[cls[k]] = (pr.tcount[cls[k]] or 0) + 1
      for _, o in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
        local ni, nj = i + o[1], j + o[2]
        local nk = idx(ni, nj)
        if ni < 0 or nj < 0 or ni >= W or nj >= H or not land[nk] then
          pr.coastal = true
        else
          local q = prov[nk]
          if q and q ~= p then pr.nb[q] = true end
        end
      end
    end
  end
  for _, pr in ipairs(P) do
    local n = #pr.cells
    pr.area = n
    local cx, cz = pr.sx / max(1, n), pr.sz / max(1, n)
    -- 中心：离重心最近的、在省里的格
    local best, bd = pr.cells[1], 1e18
    for _, k in ipairs(pr.cells) do
      local i, j = ij(k)
      local dd = (i - cx) ^ 2 + (j - cz) ^ 2
      if dd < bd then bd, best = dd, k end
    end
    local ci, cj = ij(best)
    pr.ck = best
    pr.ci, pr.cj = ci, cj
    pr.x = M.OX + (ci + 0.5 - W / 2) * M.CELL
    pr.z = M.OZ + (cj + 0.5 - H / 2) * M.CELL
    pr.y = h[best]
    local tb, tn = "plains", -1
    for t, c in pairs(pr.tcount) do
      if c > tn or (c == tn and t < tb) then tb, tn = t, c end
    end
    pr.terrain = tb
    local list = {}
    for q in pairs(pr.nb) do list[#list + 1] = q end
    table.sort(list)
    pr.nbl = list
    pr.sx, pr.sz, pr.tcount = nil, nil, nil
  end
  m.P = P

  ---------------------------------------------------------------- 地区：三到六个省一组
  local stateOf = {}
  local S = {}
  local order = {}
  for p = 1, #P do order[p] = p end
  table.sort(order, function(a, b) return rnd(seed, a, 29) < rnd(seed, b, 29) end)
  for _, p0 in ipairs(order) do
    if not stateOf[p0] then
      local sid = #S + 1
      local st = { id = sid, provs = { p0 } }
      S[sid] = st
      stateOf[p0] = sid
      local target = 3 + floor(rnd(seed, sid, 31) * 3.2)
      local q = { p0 }
      local qi = 1
      while qi <= #q and #st.provs < target do
        local cur = q[qi]
        qi += 1
        for _, nbp in ipairs(P[cur].nbl) do
          if not stateOf[nbp] and #st.provs < target then
            stateOf[nbp] = sid
            st.provs[#st.provs + 1] = nbp
            q[#q + 1] = nbp
          end
        end
      end
    end
  end
  -- 太小的（一两个省）并进旁边最小的地区
  for _, st in ipairs(S) do
    if #st.provs <= 2 and not st.merged then
      local best, bn = nil, 1e9
      for _, p in ipairs(st.provs) do
        for _, q in ipairs(P[p].nbl) do
          local o = S[stateOf[q]]
          if o ~= st and not o.merged and #o.provs < bn then best, bn = o, #o.provs end
        end
      end
      if best and bn <= 5 then
        for _, p in ipairs(st.provs) do
          best.provs[#best.provs + 1] = p
          stateOf[p] = best.id
        end
        st.provs = {}
        st.merged = true
      end
    end
  end
  -- 重新编号（去掉并掉的）
  local S2 = {}
  local remap = {}
  for _, st in ipairs(S) do
    if not st.merged and #st.provs > 0 then
      local nid = #S2 + 1
      remap[st.id] = nid
      st.id = nid
      S2[nid] = st
    end
  end
  for p = 1, #P do stateOf[p] = remap[stateOf[p]] P[p].state = stateOf[p] end
  S = S2
  -- 地区的中心、相邻地区
  for _, st in ipairs(S) do
    local sx, sz, n = 0, 0, 0
    st.nb = {}
    for _, p in ipairs(st.provs) do
      local pr = P[p]
      sx += pr.ci * pr.area
      sz += pr.cj * pr.area
      n += pr.area
      for _, q in ipairs(pr.nbl) do
        local o = stateOf[q]
        if o ~= st.id then st.nb[o] = true end
      end
    end
    st.area = n
    local cx, cz = sx / n, sz / n
    -- 地区首府：离中心最近的省
    local best, bd = st.provs[1], 1e18
    for _, p in ipairs(st.provs) do
      local dd = (P[p].ci - cx) ^ 2 + (P[p].cj - cz) ^ 2
      if dd < bd then bd, best = dd, p end
    end
    st.capProv = best
    st.ci, st.cj = cx, cz
    local list = {}
    for o in pairs(st.nb) do list[#list + 1] = o end
    table.sort(list)
    st.nbl = list
  end
  m.S = S

  ---------------------------------------------------------------- 国家：十二个，最远点撒种子，轮流往外长（最小的先长）
  local NN = min(G.NATIONS, #S)
  local nseed = {}
  do
    local first = 1
    local bestV = -1
    for _, st in ipairs(S) do
      local v = rnd(seed, st.id, 41)
      if v > bestV then bestV, first = v, st.id end
    end
    nseed[1] = first
    while #nseed < NN do
      local best, bd = nil, -1
      for _, st in ipairs(S) do
        local dmin = 1e18
        for _, s in ipairs(nseed) do
          local o = S[s]
          dmin = min(dmin, (o.ci - st.ci) ^ 2 + (o.cj - st.cj) ^ 2)
        end
        if dmin > bd then bd, best = dmin, st.id end
      end
      nseed[#nseed + 1] = best
    end
  end
  local natOf = {}
  local NS = {}
  for n, s in ipairs(nseed) do
    natOf[s] = n
    NS[n] = { id = n, states = { s }, seed = s, weight = (n <= 2) and 1.7 or (0.8 + rnd(seed, n, 43) * 0.6) }
  end
  local left = #S - NN
  local guard = 0
  while left > 0 and guard < 100000 do
    guard += 1
    -- 按「大小 ÷ 权重」最小的国家先长
    local pick, pv = nil, 1e18
    for _, ns in ipairs(NS) do
      if not ns.stuck then
        local v = #ns.states / ns.weight
        if v < pv then pv, pick = v, ns end
      end
    end
    if not pick then break end
    -- 它边上没主的地区里离它的种子最近的
    local best, bd = nil, 1e18
    local so = S[pick.seed]
    for _, s in ipairs(pick.states) do
      for _, o in ipairs(S[s].nbl) do
        if not natOf[o] then
          local st = S[o]
          local dd = (st.ci - so.ci) ^ 2 + (st.cj - so.cj) ^ 2
          if dd < bd then bd, best = dd, o end
        end
      end
    end
    if best then
      natOf[best] = pick.id
      pick.states[#pick.states + 1] = best
      left -= 1
    else
      pick.stuck = true
    end
  end
  -- 被围死、没长到的（极少）：给旁边的国家
  for _, st in ipairs(S) do
    if not natOf[st.id] then
      for _, o in ipairs(st.nbl) do
        if natOf[o] then
          natOf[st.id] = natOf[o]
          table.insert(NS[natOf[o]].states, st.id)
          break
        end
      end
      natOf[st.id] = natOf[st.id] or 1
    end
  end
  for _, st in ipairs(S) do st.nation = natOf[st.id] end
  m.NS = NS

  ---------------------------------------------------------------- 语言（第七十包，GsNames）：按首都绕大陆中心的方位角排一圈，环形分八种语言
  --   （相邻的国家多半相近）；起点按种子转。国名、地区名、城市名都按这个国家的语言取
  local namer = Names.new(seed, function(a, b, s) return hash2(a, b, s) end)
  do
    local order = {}
    for _, ns in ipairs(NS) do
      local st = S[ns.seed]
      order[#order + 1] = { id = ns.id, a = math.atan2(st.cj - H / 2, st.ci - W / 2) }
    end
    table.sort(order, function(a, b) if a.a ~= b.a then return a.a < b.a end return a.id < b.id end)
    local ring = Names.RING
    local off = floor(rnd(seed, 3, 771) * #ring)
    for i, o in ipairs(order) do
      local ns = NS[o.id]
      ns.culture = ring[(floor((i - 1) * #ring / #order) + off) % #ring + 1]
      ns.name, ns.root = namer.nation(ns.culture, ns.id)
      ns.adm = namer.adm(ns.id)
    end
  end
  -- 地区名：东方式一半跟首府同名（「临江」→「临江府」），一半另起；别的语言是一个地区名
  local function stateName(ns, st, city)
    if ns.culture == "east" and hash2(st.id, 773, seed) < 0.5 and city:sub(-3) ~= ns.adm and namer.take(city .. ns.adm) then return city .. ns.adm end
    return namer.region(ns.culture, st.id, ns.adm)
  end

  ---------------------------------------------------------------- 地区的等级、人口、资源、开局建筑；首都、城市、胜利点；名字
  local SLOTS = { 4, 7, 11, 15, 20 }
  for _, st in ipairs(S) do
    local r = rnd(seed, st.id, 61)
    local cat = (r < 0.38) and 1 or ((r < 0.68) and 2 or ((r < 0.87) and 3 or ((r < 0.97) and 4 or 5)))
    local isCap = NS[st.nation].seed == st.id
    if isCap then cat = 5 end
    st.cat = cat
    st.slots = SLOTS[cat]
    st.pop = floor((300 + cat * 520 + rnd(seed, st.id, 63) * 600) * (#st.provs / 4))   -- 千人
    -- 资源：地图上几片「矿区」噪声
    local res = {}
    local ci, cj = st.ci, st.cj
    local function field(s, sc, th, amt)
      local v = fbm(ci / sc, cj / sc, seed + s, 3)
      if v > th then return floor((v - th) / (1 - th) * amt + 1) end
      return 0
    end
    res.oil = field(71, 22, 0.6, 22)
    res.steel = field(73, 18, 0.55, 20)
    res.alu = field(79, 20, 0.54, 16)
    res.rare = field(83, 16, 0.6, 12)
    -- 山多的地区多钢铁、荒漠多石油
    local mtn, des = 0, 0
    for _, p in ipairs(st.provs) do
      if P[p].terrain == "mountain" or P[p].terrain == "hills" then mtn += 1 end
      if P[p].terrain == "desert" then des += 1 end
    end
    res.steel += mtn * 2
    res.oil += des * 3
    st.res = res
    st.civ = min(st.slots, floor(st.slots * (0.32 + rnd(seed, st.id, 65) * 0.2) + 0.5))
    st.mil = min(st.slots - st.civ, floor(st.slots * (0.16 + rnd(seed, st.id, 67) * 0.14) + 0.5))
    st.infra = min(5, 1 + floor(rnd(seed, st.id, 69) * 2.2) + ((cat >= 4) and 1 or 0) + (isCap and 1 or 0))
    st.aa = isCap and 2 or 0
    st.isCap = isCap
    -- 首府、胜利点；名字（首府城市、地区）
    local cp = P[st.capProv]
    cp.cityName = namer.city(NS[st.nation].culture, st.id)
    st.name = stateName(NS[st.nation], st, cp.cityName)
    cp.city = cat >= 3
    cp.vp = ({ 1, 3, 5, 8, 12 })[cat]
    if isCap then cp.vp = 20 cp.capital = true end
    if cat >= 4 or isCap then cp.terrain = "urban" end
    for _, p in ipairs(st.provs) do
      if p ~= st.capProv then P[p].vp = (rnd(seed, p, 95) < 0.25) and 1 or 0 end
    end
  end
  for _, ns in ipairs(NS) do
    ns.capState = ns.seed
    ns.capProv = S[ns.seed].capProv
  end
  -- 换一个国家的语言（玩家自己的国家用东方式）：国名、它开局的地区名、城市名重取。
  --   服务器、客户端要按同样的先后调（取名器记着用过的名字）：服务器开局时调，客户端收到 init 按国号从小到大对一遍
  function m.setCulture(nid, cul)
    local ns = NS[nid]
    if not ns or ns.culture == cul or not Names.C[cul] then return false end
    ns.culture = cul
    ns.name, ns.root = namer.nation(cul, nid + 100)
    ns.adm = namer.adm(nid + 100)
    for _, sid in ipairs(ns.states) do
      local st = S[sid]
      local cp = P[st.capProv]
      cp.cityName = namer.city(cul, st.id + 1000)
      st.name = stateName(ns, st, cp.cityName)
    end
    return true
  end
  m.provOfCell = function(i, j)
    if i < 0 or j < 0 or i >= W or j >= H then return nil end
    return prov[idx(i, j)]
  end
  -- 世界坐标 → 格
  function m.toCell(x, z)
    return floor((x - M.OX) / M.CELL + W / 2), floor((z - M.OZ) / M.CELL + H / 2)
  end
  function m.cellCenter(i, j)
    return M.OX + (i + 0.5 - W / 2) * M.CELL, M.OZ + (j + 0.5 - H / 2) * M.CELL
  end
  -- 一点的地面高度（格中心的高度，双线性插一下）
  function m.height(x, z)
    local fx, fz = (x - M.OX) / M.CELL + W / 2 - 0.5, (z - M.OZ) / M.CELL + H / 2 - 0.5
    local i0, j0 = floor(fx), floor(fz)
    local tx, tz = fx - i0, fz - j0
    local function hv(i, j)
      i = max(0, min(W - 1, i))
      j = max(0, min(H - 1, j))
      return max(h[idx(i, j)], M.SEA)
    end
    local a, b = hv(i0, j0), hv(i0 + 1, j0)
    local c, d = hv(i0, j0 + 1), hv(i0 + 1, j0 + 1)
    return (a + (b - a) * tx) + ((c + (d - c) * tx) - (a + (b - a) * tx)) * tz
  end
  -- 两个相邻省之间走一趟的「公里」（中心到中心）
  function m.provDist(a, b)
    local pa, pb = P[a], P[b]
    return sqrt((pa.x - pb.x) ^ 2 + (pa.z - pb.z) ^ 2) * G.KM_PER_STUD
  end

  ---------------------------------------------------------------- 河：从山里（和一部分丘陵）往低处流，到海或者汇进别的河
  -- m.river[k] = 这一格的河有多大（上游有几个源头）；m.riverNext[k] = 往下游的下一格（流进海的那格记海里的那格）；
  -- m.rivers = { { cells = { 源头 … }, mouth = 入海的海格 或 nil, join = 汇进去的那格 或 nil } … }；
  -- m.riverCross[p][q] = 从 p 往 q 打要过河（两省中心连线中间那一段压着河）
  local river, rnext, rivers = {}, {}, {}
  do
    local D8 = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }
    local cand = {}
    for k = 1, N do
      if land[k] and (cls[k] == "mountain" or (cls[k] == "hills" and rnd(seed, k, 205) < 0.25)) then cand[#cand + 1] = k end
    end
    table.sort(cand, function(a, b)
      local ra, rb = rnd(seed, a, 201), rnd(seed, b, 201)
      if ra ~= rb then return ra < rb end
      return a < b
    end)
    local taken = {}
    local function crowded(k, r)
      local ci, cj = ij(k)
      for dj = -r, r do
        for di = -r, r do
          local ni, nj = ci + di, cj + dj
          if ni >= 0 and nj >= 0 and ni < W and nj < H and taken[idx(ni, nj)] then return true end
        end
      end
      return false
    end
    for _, s0 in ipairs(cand) do
      if #rivers >= 16 then break end
      if not crowded(s0, 9) then
        local path, seen = { s0 }, { [s0] = true }
        local cur, ok, join, mouth = s0, false, nil, nil
        for _ = 1, 500 do
          local ci, cj = ij(cur)
          -- 往最低的邻格走（容许一点点往上：平地里蜿蜒），斜着走稍微贵一点
          local best, bh = nil, h[cur] + 0.35
          for _, d in ipairs(D8) do
            local ni, nj = ci + d[1], cj + d[2]
            if ni >= 0 and nj >= 0 and ni < W and nj < H then
              local nk = idx(ni, nj)
              if not seen[nk] then
                local hv = land[nk] and (h[nk] + rnd(seed, nk, 203) * 0.5 + ((d[1] ~= 0 and d[2] ~= 0) and 0.15 or 0)) or -1e3
                if hv < bh then bh, best = hv, nk end
              end
            end
          end
          if not best then break end
          seen[best] = true
          if not land[best] then
            ok, mouth = true, best
            break
          end
          if river[best] then
            ok, join = true, best
            break
          end
          path[#path + 1] = best
          cur = best
        end
        if ok and #path >= 9 then
          for i, k in ipairs(path) do
            river[k] = 0
            taken[k] = true
            rnext[k] = path[i + 1] or join or mouth or 0
          end
          rivers[#rivers + 1] = { cells = path, join = join, mouth = mouth }
        end
      end
    end
    -- 流量：每个源头顺着往下游走一遍，经过的格 +1（汇进去的河让下游变宽）
    for _, rv in ipairs(rivers) do
      local k, guard = rv.cells[1], 0
      while k and k ~= 0 and land[k] and guard < 4000 do
        river[k] = (river[k] or 0) + 1
        k = rnext[k]
        guard += 1
      end
    end
  end
  m.river, m.riverNext, m.rivers = river, rnext, rivers
  local cross = {}
  for p, pr in ipairs(P) do
    cross[p] = {}
    for _, q in ipairs(pr.nbl) do
      local qr = P[q]
      local hit = false
      for t = 1, 9 do
        local f = 0.1 + 0.8 * (t - 1) / 8
        local i = floor(pr.ci + 0.5 + (qr.ci - pr.ci) * f)
        local j = floor(pr.cj + 0.5 + (qr.cj - pr.cj) * f)
        if river[idx(i, j)] then
          hit = true
          break
        end
      end
      cross[p][q] = hit or nil
    end
  end
  m.riverCross = cross

  ---------------------------------------------------------------- 铁路：相邻地区的首府之间走最省的路，先连成一棵树（全大陆连通），再加几条近的成环
  -- m.rails = { { 省 a, 省 b } … }（相邻两省之间的一段）；m.railSet[小 × 10000 + 大] = true
  local function provPath(a, b, allow)
    local dist, prev = { [a] = 0 }, {}
    local open = { a }
    while #open > 0 do
      local bi, bd = 1, math.huge
      for i, p in ipairs(open) do
        if dist[p] < bd then bd, bi = dist[p], i end
      end
      local cur = table.remove(open, bi)
      if cur == b then break end
      for _, q in ipairs(P[cur].nbl) do
        if allow[q] then
          local t = G.TERRAIN[P[q].terrain] or G.TERRAIN.plains
          local nd = dist[cur] + sqrt((P[q].x - P[cur].x) ^ 2 + (P[q].z - P[cur].z) ^ 2) * t.move
          if not dist[q] or nd < dist[q] then
            if not dist[q] then open[#open + 1] = q end
            dist[q], prev[q] = nd, cur
          end
        end
      end
    end
    if not dist[b] then return nil end
    local path, c = { b }, b
    while c ~= a do
      c = prev[c]
      table.insert(path, 1, c)
    end
    return path, dist[b]
  end
  local cands = {}
  for _, st in ipairs(S) do
    for _, o in ipairs(st.nbl) do
      if o > st.id then
        local allow = {}
        for _, p in ipairs(st.provs) do allow[p] = true end
        for _, p in ipairs(S[o].provs) do allow[p] = true end
        local path, d = provPath(st.capProv, S[o].capProv, allow)
        if path then cands[#cands + 1] = { a = st.id, b = o, path = path, d = d } end
      end
    end
  end
  table.sort(cands, function(x, y)
    if x.d ~= y.d then return x.d < y.d end
    return x.a * 1000 + x.b < y.a * 1000 + y.b
  end)
  local parent = {}
  for _, st in ipairs(S) do parent[st.id] = st.id end
  local function find(x)
    while parent[x] ~= x do x = parent[x] end
    return x
  end
  local railSet, rails = {}, {}
  local function addPath(path)
    for i = 1, #path - 1 do
      local a, b = path[i], path[i + 1]
      local key = min(a, b) * 10000 + max(a, b)
      if not railSet[key] then
        railSet[key] = true
        rails[#rails + 1] = { min(a, b), max(a, b) }
      end
    end
  end
  local extra = 0
  for _, e in ipairs(cands) do
    local ra, rb = find(e.a), find(e.b)
    if ra ~= rb then
      parent[ra] = rb
      addPath(e.path)
    elseif extra < floor(#S * 0.25) and e.d < 220 then
      extra += 1
      addPath(e.path)
    end
  end
  m.rails, m.railSet = rails, railSet
  return m
end

return M

--!optimize 2
-- 建国（服务器）——地面寻路：8 方向网格 A*（八方向距离估价、不切角、建筑挡格），找到的格子再拉直成几个拐点；
--   请求排队，每一步最多花 PATH_MS 毫秒（至少算一条），算不完的下一步接着排。到不了的终点（河里、楼里、隔开的一块）改成最近能到的格
local Path = {}

local PATH_MS = 6          -- 每一步最多花多少毫秒寻路
local MAX_EXPAND = 9000    -- 一条最多展开多少格（找不到就走到最接近的那格）：真游戏里一条最慢十来毫秒

function Path.init(S)
  local D = S.D
  local N = D.N
  local floor, abs, min = math.floor, math.abs, math.min
  local SQ2 = 1.41421356

  local gS, came, stamp, closed = {}, {}, {}, {}
  local gen = 0
  -- 二叉堆（f 值、格）
  local hf, hk = {}, {}
  local hn = 0
  local function hpush(f, k)
    hn += 1
    local i = hn
    while i > 1 do
      local p = floor(i / 2)
      if hf[p] <= f then break end
      hf[i], hk[i] = hf[p], hk[p]
      i = p
    end
    hf[i], hk[i] = f, k
  end
  local function hpop()
    local topK = hk[1]
    local lf, lk = hf[hn], hk[hn]
    hn -= 1
    local i = 1
    while true do
      local c = i * 2
      if c > hn then break end
      if c < hn and hf[c + 1] < hf[c] then c += 1 end
      if hf[c] >= lf then break end
      hf[i], hk[i] = hf[c], hk[c]
      i = c
    end
    if hn > 0 then hf[i], hk[i] = lf, lk end
    return topK
  end

  local function map() return S.map end
  -- 这一格地面单位能不能站（静态能走、没有建筑）
  function S.cellFree(k)
    local m = S.map
    return m.pass[k] == 1 and S.occ[k] == nil
  end
  local cellFree = S.cellFree

  -- 最近的能站的格（同一个连通块；region = nil 不管块）
  function S.nearestFree(i, j, region, maxR)
    local m = map()
    maxR = maxR or 30
    local function ok(ii, jj)
      if ii < 0 or jj < 0 or ii >= N or jj >= N then return false end
      local k = jj * N + ii + 1
      return cellFree(k) and (region == nil or m.region[k] == region)
    end
    if ok(i, j) then return i, j end
    for r = 1, maxR do
      local best, bd = nil, 1e9
      for dj = -r, r do
        for di = -r, r do
          if abs(di) == r or abs(dj) == r then
            if ok(i + di, j + dj) then
              local d = di * di + dj * dj
              if d < bd then bd, best = d, { i + di, j + dj } end
            end
          end
        end
      end
      if best then return best[1], best[2] end
    end
    return nil
  end

  -- 两点之间地面能不能直着走（格子超覆盖：经过的每一格都能站、相邻两格高差不大）
  function S.losClear(x0, z0, x1, z1)
    local m = map()
    local i0, j0 = D.toCell(x0, z0)
    local i1, j1 = D.toCell(x1, z1)
    local di, dj = i1 - i0, j1 - j0
    local n = math.max(abs(di), abs(dj))
    if n == 0 then return true end
    local steps = n * 2
    local pk = j0 * N + i0 + 1
    local cellH = m.cellH
    for s = 1, steps do
      local t = s / steps
      local x = x0 + (x1 - x0) * t
      local z = z0 + (z1 - z0) * t
      local i, j = D.toCell(x, z)
      if i < 0 or j < 0 or i >= N or j >= N then return false end
      local k = j * N + i + 1
      if k ~= pk then
        if not cellFree(k) then return false end
        if abs(cellH[k] - cellH[pk]) > 5 then return false end
        pk = k
      end
    end
    return true
  end

  local DIRS
  local function astar(sk, gk)
    local m = map()
    DIRS = DIRS or m.DIRS
    local mask, BIT, occ = m.mask, m.BIT, S.occ
    gen += 1
    hn = 0
    local gi, gj = (gk - 1) % N, floor((gk - 1) / N)
    local function hcost(k)
      local i, j = (k - 1) % N, floor((k - 1) / N)
      local dx, dy = abs(i - gi), abs(j - gj)
      return (dx + dy) + (SQ2 - 2) * min(dx, dy)
    end
    stamp[sk] = gen
    gS[sk] = 0
    came[sk] = 0
    closed[sk] = 0
    hpush(hcost(sk) * 1.25, sk)
    local bestK, bestH = sk, hcost(sk)
    local expanded = 0
    while hn > 0 do
      local k = hpop()
      if closed[k] ~= gen then
        closed[k] = gen
        if k == gk then bestK = k break end
        expanded += 1
        if expanded > MAX_EXPAND then break end
        local h = hcost(k)
        if h < bestH then bestH, bestK = h, k end
        local i, j = (k - 1) % N, floor((k - 1) / N)
        local mk = mask[k] * 8
        local g0 = gS[k]
        for d = 1, 8 do
          if BIT[mk + d] then
            local dd = DIRS[d]
            local ni, nj = i + dd[1], j + dd[2]
            local nk = nj * N + ni + 1
            local free = occ[nk] == nil
            if free and d > 4 then
              free = occ[j * N + ni + 1] == nil and occ[nj * N + i + 1] == nil
            end
            if free and closed[nk] ~= gen then
              local ng = g0 + ((d > 4) and SQ2 or 1)
              if stamp[nk] ~= gen or ng < gS[nk] then
                stamp[nk] = gen
                gS[nk] = ng
                came[nk] = k
                hpush(ng + hcost(nk) * 1.25, nk)   -- 估价加一点权：少展开很多格，路长不了几格
              end
            end
          end
        end
      end
    end
    -- 从 bestK 倒着走回起点
    local cells = {}
    local k = bestK
    local guard = 0
    while k and k ~= 0 and guard < 4000 do
      cells[#cells + 1] = k
      if k == sk then break end
      k = came[k]
      guard += 1
    end
    local out = {}
    for a = #cells, 1, -1 do out[#out + 1] = cells[a] end
    return out, bestK == gk, expanded
  end

  -- 格子路径 → 拐点（世界坐标）；第一个点是起点所在的格（不放进去）
  local function smooth(cells, sx, sz, gx, gz, reached)
    local pts = {}
    if #cells == 0 then return pts end
    local function cc(k)
      local i, j = (k - 1) % N, floor((k - 1) / N)
      return D.cellCenter(i, j)
    end
    local ax, az = sx, sz
    local last = #cells
    local a = 1
    while a < last do
      -- 从 a 往后找最远的一格还能直着走过去的
      local far = a + 1
      local b = last
      -- 先试终点（常见：一路畅通）
      local bx, bz = cc(cells[b])
      if S.losClear(ax, az, bx, bz) then
        far = b
      else
        for c = a + 1, last do
          local cx, cz = cc(cells[c])
          if S.losClear(ax, az, cx, cz) then far = c else break end
        end
      end
      local fx, fz = cc(cells[far])
      pts[#pts + 1] = { fx, fz }
      ax, az = fx, fz
      a = far
    end
    -- 最后一点换成真正的终点（在同一格里、能直着到）
    if reached and #pts > 0 then
      local lp = pts[#pts]
      if S.losClear(lp[1], lp[2], gx, gz) then lp[1], lp[2] = gx, gz end
    elseif #pts == 0 and reached then
      pts[1] = { gx, gz }
    end
    return pts
  end

  -- 马上算一条（电脑摆兵、测试用）；返回拐点表、到没到得了
  function S.findPath(sx, sz, gx, gz)
    local m = map()
    local si, sj = D.toCell(sx, sz)
    local gi, gj = D.toCell(gx, gz)
    if not D.inMap(si, sj) or not D.inMap(gi, gj) then return nil end
    local sk = sj * N + si + 1
    if not cellFree(sk) then
      local ni, nj = S.nearestFree(si, sj, nil, 4)
      if not ni then return nil end
      si, sj = ni, nj
      sk = sj * N + si + 1
    end
    local reg = m.region[sk]
    local gk = gj * N + gi + 1
    local exact = true
    if not cellFree(gk) or m.region[gk] ~= reg then
      local ni, nj = S.nearestFree(gi, gj, reg, 40)
      if not ni then return nil end
      gi, gj = ni, nj
      gk = gj * N + gi + 1
      gx, gz = D.cellCenter(gi, gj)
      exact = false
    end
    if sk == gk then return { { gx, gz } }, exact end
    -- 一路畅通：不用 A*
    if S.losClear(sx, sz, gx, gz) then return { { gx, gz } }, exact end
    local cells, reached = astar(sk, gk)
    local pts = smooth(cells, sx, sz, gx, gz, reached)
    return pts, exact and reached
  end

  -- 排队算：u.pathReq 是最新的那次请求，算好时还是它才用（中途又下了命令就丢掉）
  local queue = {}
  S.pathQueue = queue
  function S.requestPath(u, gx, gz, cb)
    local req = { u = u, gx = gx, gz = gz, cb = cb }
    u.pathReq = req
    -- 近处、直着能到：当场给
    local dx, dz = gx - u.x, gz - u.z
    if dx * dx + dz * dz < 64 * 64 and S.losClear(u.x, u.z, gx, gz) then
      u.path, u.pi, u.pathReq = { { gx, gz } }, 1, nil
      if cb then cb(true) end
      return
    end
    queue[#queue + 1] = req
  end
  function S.pathStep()
    if #queue == 0 then return end
    local t0 = os.clock()
    local done = 0
    while #queue > 0 do
      local req = table.remove(queue, 1)
      local u = req.u
      if not u.dead and u.pathReq == req then
        local pts, ok = S.findPath(u.x, u.z, req.gx, req.gz)
        u.pathReq = nil
        if pts and #pts > 0 then
          u.path, u.pi = pts, 1
        else
          u.path = nil
        end
        if req.cb then req.cb(pts ~= nil, ok) end
      end
      done += 1
      if (os.clock() - t0) * 1000 > PATH_MS and done >= 1 then break end
    end
  end
end

return Path

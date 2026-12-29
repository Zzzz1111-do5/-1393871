--!native
--!optimize 2
-- 全面大战场（客户端）——平滑沙丘，不用导入（12-28 第一百一十包）
--   用户「景观效果和宣传片差距很大」：近处是体素地面，坡上一圈圈的棱；远处是零件拼的三角面。这里照同一份高度（DuneTile）把整张图的沙丘
--   现场拼成一块块光滑的网格、烤成静态的 MeshPart（ReplicatedStorage/Bake.lua），交给 DuneTiles.lua 当成导入过的那套摆——
--   交战区里也盖在上面（体素沉下去一点，只管碰撞），从脚下到天边是同一张没有棱角的面。
--   · 一种粗细只拼一张可改的网格，每一块只换顶点的位置、法线、颜色，烤一块换一块：可改网格的内存预算（一台机器八份上下）只占三四份
--   · 四种粗细：FI 96 × 96（镜头周围，用到哪块烤哪块）、HI 64 × 64、LO 20 × 20、XL 8 × 8（这三种开局烤齐，各 121 块）
--   · 顶点颜色管大片的深浅：沙脊亮一点、洼地里粗沙多发灰、背风坡偏金黄、几百格一片的斑驳；沙纹是一张贴图（BakeArt.lua 给）
--   DB.start(G)：开始烤（DuneTiles 叫）；DB.sets：烤齐了才有；DB.fine(块号)：细的那种，没烤好返回 nil、排上队
local DB = { sets = nil, why = nil, n = 0, total = 0, surf = nil }

local RS = game:GetService("ReplicatedStorage")
local V, V2 = Vector3.new, Vector2.new
local floor, clamp, max, min, sqrt, abs = math.floor, math.clamp, math.max, math.min, math.sqrt, math.abs
local TILE_UV = 51.2      -- 沙纹那张图铺多少格（2048 的整数分之一：块和块接得上）
DB.TILE_UV = TILE_UV
DB.BASE = Color3.fromRGB(189, 156, 133)   -- 底色（顶点色平均乘 0.93，摊上沙纹那一层以后平均 (176,145,124)：按真机亮度模型配到微电影的沙色）

local Bake, DT, H, N, CELL, PS, PN = nil, nil, nil, nil, nil, nil, nil
local TV, TW = nil, nil   -- 每个高度结点的深浅、冷暖（0～1）
local PAL = {}            -- 用到的颜色先建好（深浅 32 档 × 冷暖 8 档），不一个顶点建一个 Color3

---------------------------------------------------------------- 大片的深浅（整块地块算一次，各种粗细的网格都从这里取：接缝上颜色一样）
local function lattice(n, seed)
  local t = table.create(n * n, 0)
  local s = seed
  for i = 1, n * n do
    s = (s * 48271) % 2147483647
    t[i] = s / 2147483647
  end
  return function(u, v)   -- u、v：0～1（绕回来），平滑插值
    local x, y = u * n, v * n
    local i, j = floor(x), floor(y)
    local a, b = x - i, y - j
    a, b = a * a * (3 - 2 * a), b * b * (3 - 2 * b)
    local i0, i1, j0, j1 = (i % n) * n, ((i + 1) % n) * n, j % n + 1, (j + 1) % n + 1
    return (t[i0 + j0] * (1 - b) + t[i0 + j1] * b) * (1 - a) + (t[i1 + j0] * (1 - b) + t[i1 + j1] * b) * a
  end
end
local function tints(tick)
  TV, TW = table.create(N * N, 0), table.create(N * N, 0)
  local big, mid, fine = lattice(20, 7), lattice(58, 31), lattice(128, 77)
  for i = 0, N - 1 do
    local r, ru, rd, r3u, r3d = i * N, ((i + 1) % N) * N, ((i - 1) % N) * N, ((i + 4) % N) * N, ((i - 4) % N) * N
    for j = 0, N - 1 do
      local j1, jr, jl = j + 1, (j + 1) % N + 1, (j - 1) % N + 1
      local h = H[r + j1]
      local gx, gz = H[ru + j1] - H[rd + j1], H[r + jr] - H[r + jl]
      local slope = sqrt(gx * gx + gz * gz) / (2 * CELL)
      local crest = clamp((h - 0.25 * (H[ru + j1] + H[rd + j1] + H[r + jr] + H[r + jl])) / 5, -1, 1)
      local hollow = clamp((0.25 * (H[r3u + j1] + H[r3d + j1] + H[r + (j + 4) % N + 1] + H[r + (j - 4) % N + 1]) - h) / 45, -1, 1)
      local u, v = i / N, j / N
      local n = (big(u, v) - 0.5) * 0.9 + (mid(u, v) - 0.5) * 0.7 + (fine(u, v) - 0.5) * 0.5
      TV[r + j1] = clamp(0.56 + 0.34 * n + 0.17 * crest - 0.20 * max(hollow, 0) + 0.10 * clamp((slope - 0.30) * 4, 0, 1), 0, 1)
      TW[r + j1] = clamp(0.52 + 0.45 * (mid(v, u) - 0.5) + 0.22 * crest - 0.42 * max(hollow, 0) + 0.30 * clamp((slope - 0.26) * 4, 0, 1), 0, 1)
    end
    if i % 8 == 7 then tick() end
  end
  for a = 0, 31 do
    for b = 0, 7 do
      local v, w = 0.845 + 0.155 * (a / 31), b / 7
      -- 冷的那头发灰、暖的那头偏金黄（平均还是 1）
      PAL[a * 8 + b + 1] = Color3.new(min(1, v * (0.985 + 0.022 * w)), min(1, v * (0.992 + 0.010 * w)), min(1, v * (1.035 - 0.075 * w)))
    end
  end
end

---------------------------------------------------------------- 一种粗细的网格
local function newGrid(n, skirt, tick)
  local em = Bake.newMesh()
  if not em then return nil end
  local W = n + 1
  local cell = PS / n
  local vid, nid, uid, cid = {}, {}, {}, {}
  local up, white = V(0, 1, 0), Color3.new(1, 1, 1)
  local function add(i, k, y)
    local q = #vid + 1
    vid[q] = em:AddVertex(V(PS / 2 - i * cell, y, PS / 2 - k * cell))
    nid[q] = em:AddNormal(up)
    uid[q] = em:AddUV(V2(i * cell / TILE_UV, k * cell / TILE_UV))
    cid[q] = em:AddColor(white, 1)
    return q
  end
  local function tri(a, b, c)
    local f = em:AddTriangle(vid[a], vid[b], vid[c])
    em:SetFaceNormals(f, { nid[a], nid[b], nid[c] })
    em:SetFaceUVs(f, { uid[a], uid[b], uid[c] })
    em:SetFaceColors(f, { cid[a], cid[b], cid[c] })
  end
  for i = 0, n do
    for k = 0, n do add(i, k, 0) end
    tick()
  end
  local border = {}   -- 裙边：四条边上的顶点各往下挂一个（档和档接缝上的细缝从这儿挡住）
  for i = 0, n do border[#border + 1] = { i, 0 } end
  for k = 1, n do border[#border + 1] = { n, k } end
  for i = n - 1, 0, -1 do border[#border + 1] = { i, n } end
  for k = n - 1, 1, -1 do border[#border + 1] = { 0, k } end
  local low = {}
  for q, b in ipairs(border) do low[q] = add(b[1], b[2], -skirt) end
  for i = 0, n - 1 do
    for k = 0, n - 1 do
      local a, b, c, d = i * W + k + 1, i * W + k + 2, (i + 1) * W + k + 1, (i + 1) * W + k + 2
      tri(a, b, c)
      tri(c, b, d)
    end
    tick()
  end
  for q = 1, #border do
    local p = q % #border + 1
    local a, b = border[q][1] * W + border[q][2] + 1, border[p][1] * W + border[p][2] + 1
    tri(a, b, low[q])
    tri(b, low[p], low[q])
  end
  tick()
  return { em = em, n = n, W = W, cell = cell, skirt = skirt, vid = vid, nid = nid, cid = cid, border = border, low = low,
    pos = table.create(#vid, up), nrm = table.create(#vid, up), col = table.create(#vid, white), batch = nil }
end

-- 每边取样的几何：周期三次样条（同 DuneTile.lua 的 cubic，一行一列分开算）——第几个高度结点、四个权、四个导数权
local function axis(base, n, cell)
  local t = table.create(n + 1)
  for s = 0, n do
    local u = (base + s * cell) / CELL
    local i = floor(u)
    local f = u - i
    local f2 = f * f
    t[s + 1] = { i, ((-f + 2) * f - 1) * f * 0.5, ((3 * f - 5) * f2 + 2) * 0.5, ((-3 * f + 4) * f + 1) * f * 0.5, (f - 1) * f2 * 0.5,
      ((-3 * f + 4) * f - 1) * 0.5, (9 * f - 10) * f * 0.5, ((-9 * f + 8) * f + 1) * 0.5, (3 * f - 2) * f * 0.5, f }
  end
  return t
end
-- 把第 (pi, pk) 块的高低、法线、颜色填进这张网格；返回包围盒中心高、包围盒多高
local function fill(g, pi, pk, tick)
  local n, W = g.n, g.W
  local ax, az = axis(pi * PS, n, g.cell), axis(pk * PS, n, g.cell)
  local j0, j9 = az[1][1] - 1, az[n + 1][1] + 2
  local nj = j9 - j0 + 1
  local hh = table.create(W * W, 0)
  local pos, nrm, col = g.pos, g.nrm, g.col
  local lo, hi = math.huge, -math.huge
  local A, D = table.create(nj, 0), table.create(nj, 0)   -- 这一行上每一列结点的高、沿 X 的坡
  local jj = table.create(nj, 0)
  for c = 1, nj do jj[c] = (j0 + c - 1) % N + 1 end
  local px0, pz0, cell = PS / 2, PS / 2, g.cell
  for i = 0, n do
    local a = ax[i + 1]
    local r0, r1, r2, r3 = ((a[1] - 1) % N) * N, (a[1] % N) * N, ((a[1] + 1) % N) * N, ((a[1] + 2) % N) * N
    local w0, w1, w2, w3, d0, d1, d2, d3, fu = a[2], a[3], a[4], a[5], a[6], a[7], a[8], a[9], a[10]
    for c = 1, nj do
      local j = jj[c]
      local h0, h1, h2, h3 = H[r0 + j], H[r1 + j], H[r2 + j], H[r3 + j]
      A[c] = w0 * h0 + w1 * h1 + w2 * h2 + w3 * h3
      D[c] = d0 * h0 + d1 * h1 + d2 * h2 + d3 * h3
    end
    local x = px0 - i * cell
    for k = 0, n do
      local b = az[k + 1]
      local c = b[1] - j0
      local b0, b1, b2, b3 = b[2], b[3], b[4], b[5]
      local a0, a1, a2, a3 = A[c], A[c + 1], A[c + 2], A[c + 3]
      local y = b0 * a0 + b1 * a1 + b2 * a2 + b3 * a3
      if y < lo then lo = y end
      if y > hi then hi = y end
      local gx = (b0 * D[c] + b1 * D[c + 1] + b2 * D[c + 2] + b3 * D[c + 3]) / CELL
      local gz = (b[6] * a0 + b[7] * a1 + b[8] * a2 + b[9] * a3) / CELL
      local q = i * W + k + 1
      hh[q] = y
      local m = 1 / sqrt(gx * gx + gz * gz + 1)
      nrm[q] = V(gx * m, m, gz * m)   -- 整块转了半圈：X、Z 反号，坡的法线正好是 (+gx, 1, +gz)
      -- 颜色：结点上的深浅、冷暖双线性取过来
      local c1, c2, fv = jj[c + 1], jj[c + 2], b[10]
      local s00, s01, s10, s11 = (1 - fu) * (1 - fv), (1 - fu) * fv, fu * (1 - fv), fu * fv
      local tv = TV[r1 + c1] * s00 + TV[r1 + c2] * s01 + TV[r2 + c1] * s10 + TV[r2 + c2] * s11
      local tw = TW[r1 + c1] * s00 + TW[r1 + c2] * s01 + TW[r2 + c1] * s10 + TW[r2 + c2] * s11
      col[q] = PAL[(tv * 31 + 0.5) // 1 * 8 + (tw * 7 + 0.5) // 1 + 1]
    end
    if i % 12 == 11 then tick() end
  end
  lo -= g.skirt
  local cy = (lo + hi) * 0.5
  for i = 0, n do
    local x = px0 - i * cell
    local r = i * W + 1
    for k = 0, n do pos[r + k] = V(x, hh[r + k] - cy, pz0 - k * cell) end
  end
  for q, b in ipairs(g.border) do
    local t, s = b[1] * W + b[2] + 1, g.low[q]
    pos[s] = V(px0 - b[1] * cell, lo - cy, pz0 - b[2] * cell)   -- 裙边底下一圈拉平：包围盒正好是 PS × PS
    nrm[s], col[s] = nrm[t], col[t]
  end
  tick()
  return cy, hi - lo
end
local function push(g, tick)
  local em = g.em
  if g.batch == nil then g.batch = (pcall(function() em:BatchSetValues(g.vid, g.pos) end)) end   -- 新接口：一次全写；老版本没有就一个个来
  if g.batch then
    em:BatchSetValues(g.vid, g.pos)
    em:BatchSetValues(g.nid, g.nrm)
    em:BatchSetValues(g.cid, g.col)
  else
    for q, v in ipairs(g.vid) do
      em:SetPosition(v, g.pos[q])
      em:SetNormal(g.nid[q], g.nrm[q])
      em:SetColor(g.cid[q], g.col[q])
      if q % 1500 == 0 then tick() end
    end
  end
end
local function bakeTile(g, pi, pk, tick)
  local cy, sy = fill(g, pi, pk, tick)
  push(g, tick)
  local p = Bake.part(g.em)
  if not p then return nil end
  p.Name = "Dune"
  p.Anchored = true
  p.CanCollide, p.CanQuery, p.CanTouch = false, false, false
  p.CastShadow = false
  p.Material = Enum.Material.Sand
  p.Color = DB.BASE
  p.Size = V(PS, sy, PS)
  if DB.surf then DB.surf:Clone().Parent = p end
  DB.n += 1
  return { part = p, size = V(PS, sy, PS), cy = cy, pool = {}, baked = true }
end

---------------------------------------------------------------- 开始烤
local fineRec, fineQ, fineOn, G0 = {}, {}, false, nil
function DB.start(G)
  if DB.started then return end
  DB.started = true
  G0 = G
  Bake = require(RS:WaitForChild("Bake"))
  DT = require(RS:WaitForChild("DuneTile"))
  H, N, PS, PN = DT.H, DT.N, DT.PS, DT.PN
  CELL = DT.L / N
  DB.total = PN * PN * 3
  local t0 = os.clock()
  local function ticker(k)   -- 每帧最多占几毫秒：加载画面盖着、机库里多占一点
    local at = os.clock()
    return function()
      local lim = (G.preload and 0.012 or 0.004) * k
      if os.clock() - at > lim then
        task.wait()
        at = os.clock()
      end
    end
  end
  task.spawn(function()
    local ok, err = pcall(function()
      tints(ticker(1))
      local out, left, bad = {}, 3, nil
      for _, s in ipairs({ { "HI", 64, 14 }, { "LO", 20, 90 }, { "XL", 8, 240 } }) do
        task.spawn(function()
          local okS, errS = pcall(function()
            local tick = ticker(0.5)
            local g = newGrid(s[2], s[3], tick)
            if not g then error(Bake.fail or "可改网格建不出来", 0) end
            local set = {}
            for pi = 0, PN - 1 do
              for pk = 0, PN - 1 do
                if bad then break end
                local r = bakeTile(g, pi, pk, tick)
                if not r then error(Bake.fail or "烤不出来", 0) end
                set[pi * PN + pk] = r
                tick()
              end
            end
            out[s[1]] = set
            g.em:Destroy()
          end)
          if not okS then bad = bad or errS end
          left -= 1
        end)
      end
      while left > 0 do task.wait() end
      if bad then error(bad, 0) end
      DB.sets = out
    end)
    if ok then
      print(string.format("[全面大战场] 平滑沙丘烤好了：三种粗细各 %d 块，用了 %.1f 秒", PN * PN, os.clock() - t0))
    else
      DB.why = tostring(err)
      warn("[全面大战场] 平滑沙丘没烤成（" .. DB.why .. "）：地面照原来的画")
    end
  end)
end

-- 沙纹贴图好了：已经烤好的、摆出来的都换上（BakeArt.lua 叫）
function DB.dress(sa)
  DB.surf = sa
  local function put(rec)
    if rec and rec.part and not rec.part:FindFirstChildOfClass("SurfaceAppearance") then
      sa:Clone().Parent = rec.part
      for _, p in ipairs(rec.pool) do sa:Clone().Parent = p end
      for p in pairs(rec.out or {}) do sa:Clone().Parent = p end
    end
  end
  for _, set in pairs(DB.sets or {}) do for _, rec in pairs(set) do put(rec) end end
  for _, rec in pairs(fineRec) do put(rec) end
end

-- 镜头跟前的细网格：第 u 块（列 × PN + 行）；没烤好返回 nil，排上队烤（先叫的先烤）
function DB.fine(u)
  local r = fineRec[u]
  if r then return r end
  if r == false or not DB.sets then return nil end
  if not table.find(fineQ, u) then
    table.insert(fineQ, u)
    if #fineQ > 40 then table.remove(fineQ, 1) end
  end
  if not fineOn then
    fineOn = true
    task.spawn(function()
      local tick
      do
        local at = os.clock()
        tick = function()
          if os.clock() - at > ((G0 and G0.preload) and 0.010 or 0.0025) then
            task.wait()
            at = os.clock()
          end
        end
      end
      local ok, err = pcall(function()
        DB.fg = DB.fg or newGrid(96, 14, tick)
        if not DB.fg then error(Bake.fail or "可改网格建不出来", 0) end
        while #fineQ > 0 do
          local q = table.remove(fineQ)   -- 最后叫的在最跟前
          if fineRec[q] == nil then
            fineRec[q] = bakeTile(DB.fg, q // PN, q % PN, tick) or false
            tick()
          end
        end
      end)
      if not ok then DB.whyFine = tostring(err) end
      fineOn = false
    end)
  end
  return nil
end

-- 测试用：直接给一块的顶点（不烤）
DB._ = { axis = axis, fill = fill, newGrid = newGrid, tints = tints, setup = function(B, D)
  Bake, DT = B, D
  H, N, PS, PN, CELL = D.H, D.N, D.PS, D.PN, D.L / D.N
end, PAL = PAL, tint = function() return TV, TW end }

return DB

--!native
--!optimize 2
-- 全面大战场——载具细节零件（12-29 第一百一十六包，用户「把地面模型给我优化做到极致 所有现实中的那种细节」）
--   所有地面载具共用一份零件库（models/art/kit_veh.art：螺栓、把手、工具、拖缆索眼、潜望镜、备用履带板、帆布包……八九十种，tools/models/vehkit.py），
--   每辆车的包里只带一张摆法表（tools/models/vehdet.py：哪个零件、装在哪个组、朝哪、染什么漆色）和一些线（焊缝、钢缆、管线）。这里照表拼成几块网格。
--   KM.open(buffer) → { ni, nl, k, g, t, s, cf…（零件）, lk, lg, lt, lr, lp（线） }；KM.build(kit, D, tick, emit)：每个「组 × 漆色」拼一块（超过一万九千面就再开一块），emit(组号, 漆色号（0 = 本来的颜色）, q, c, s)
--   q 和 MeshCodec 的 MC.piece 一样（相对 c、绕 Y 转了半圈），直接喂 MC.build2。
local KM = {}
local V3, V2 = Vector3.new, Vector2.new
local MAX = 19800

function KM.open(b)
  if not b or buffer.len(b) < 10 or buffer.readstring(b, 0, 3) ~= "DT1" then return nil end
  local ru8, ru16 = buffer.readu8, buffer.readu16
  local ni, nl, np = ru16(b, 4), ru16(b, 6), ru16(b, 8)
  local p = 10
  local function bytes(n)
    local t = table.create(n)
    for i = 0, n - 1 do t[i + 1] = ru8(b, p + i) end
    p += n
    return t
  end
  local function shorts(n)   -- 低字节一层、高字节一层，带符号
    local t = table.create(n)
    for i = 0, n - 1 do
      local v = ru8(b, p + i) + ru8(b, p + n + i) * 256
      t[i + 1] = (v >= 32768) and v - 65536 or v
    end
    p += 2 * n
    return t
  end
  local D = { ni = ni, nl = nl }
  D.k, D.g, D.t, D.s = bytes(ni), bytes(ni), bytes(ni), bytes(ni)
  local a, c, e = shorts(ni), shorts(ni), shorts(ni)
  local x, y, z = shorts(ni), shorts(ni), shorts(ni)
  local cf = table.create(ni)
  for i = 1, ni do
    local qx, qy, qz = a[i] / 32767, c[i] / 32767, e[i] / 32767
    cf[i] = CFrame.new(x[i] / 1000, y[i] / 1000, z[i] / 1000, qx, qy, qz, math.sqrt(math.max(0, 1 - qx * qx - qy * qy - qz * qz)))
  end
  D.cf = cf
  D.lk, D.lg, D.lt, D.lr, D.ln = bytes(nl), bytes(nl), bytes(nl), bytes(nl), bytes(nl)
  x, y, z = shorts(np), shorts(np), shorts(np)
  local nu, nv = bytes(np), bytes(np)
  D.lp, D.lnv = table.create(nl), table.create(nl)
  local o = 0
  for l = 1, nl do
    local n = D.ln[l]
    local P, N = table.create(n), table.create(n)
    local sx, sy, sz = 0, 0, 0
    for i = 1, n do   -- 一条线里后一点记的是和前一点的差
      sx, sy, sz = sx + x[o + i], sy + y[o + i], sz + z[o + i]
      P[i] = V3(sx / 1000, sy / 1000, sz / 1000)
      local u, w = (nu[o + i] - 128) / 127, (nv[o + i] - 128) / 127
      local h = 1 - math.abs(u) - math.abs(w)
      if h < 0 then u, w = (1 - math.abs(w)) * ((u >= 0) and 1 or -1), (1 - math.abs(u)) * ((w >= 0) and 1 or -1) end
      N[i] = V3(u, h, w).Unit
    end
    D.lp[l], D.lnv[l] = P, N
    o += n
  end
  return D
end

-- 线的截面（同 vehdet.py 的 strip）：焊缝一道鼓起的窄条，板缝一条平带，别的是六边的圆管
local WELD = { { -1.0, -0.10 }, { -0.55, 0.50 }, { 0.55, 0.50 }, { 1.0, -0.10 } }
local WELDN = { { -0.75, 0.66 }, { -0.35, 0.94 }, { 0.35, 0.94 }, { 0.75, 0.66 } }
local SEAM, SEAMN = { { -1, 0 }, { 1, 0 } }, { { 0, 1 }, { 0, 1 } }
local TUBE = {}
for i = 0, 6 do
  local t = i * math.pi / 3 - math.pi / 2
  TUBE[i + 1] = { math.cos(t), math.sin(t) }
end

function KM.build(kit, D, tick, emit)
  tick = tick or function() end
  local m, K, REG, TEX = kit.mesh, kit.kit, kit.reg, kit.tex
  local X, Y, Z, NX, NY, NZ, TU, TV, W, F = m.X, m.Y, m.Z, m.NX, m.NY, m.NZ, m.TU, m.TV, m.W, m.F
  -- 分堆：组 × 漆色
  local B, order = {}, {}
  local function bucket(g, t)
    local id = g * 256 + t
    local q = B[id]
    if not q then
      q = { g = g, t = t, it = {}, ln = {} }
      B[id] = q
      order[#order + 1] = q
    end
    return q
  end
  for i = 1, D.ni do
    local r = K[D.k[i] + 1]
    if r then
      if r[2] > 0 then table.insert(bucket(D.g[i], D.t[i]).it, { i, r[1], r[2] }) end
      if r[4] > 0 then table.insert(bucket(D.g[i], 0).it, { i, r[3], r[4] }) end
    end
  end
  for l = 1, D.nl do table.insert(bucket(D.lg[l], kit.lines[D.lk[l] + 1].paint and D.lt[l] or 0).ln, l) end
  for _, q in ipairs(order) do
    local P, nrm, uv, vi, wi = {}, {}, {}, {}, {}
    local np, nc, n = 0, 0, 0
    local lx, ly, lz, hx, hy, hz = math.huge, math.huge, math.huge, -math.huge, -math.huge, -math.huge
    local function flush()
      if n == 0 then return end
      local cx, cy, cz = (lx + hx) / 2, (ly + hy) / 2, (lz + hz) / 2
      for i = 1, np do
        local v = P[i]
        P[i] = V3(cx - v.X, v.Y - cy, cz - v.Z)
      end
      emit(q.g, q.t, { pos = P, nrm = nrm, uv = uv, vi = vi, wi = wi, nf = n // 3 }, V3(cx, cy, cz), V3(math.max(hx - lx, 0.02), math.max(hy - ly, 0.02), math.max(hz - lz, 0.02)))
      P, nrm, uv, vi, wi = {}, {}, {}, {}, {}
      np, nc, n = 0, 0, 0
      lx, ly, lz, hx, hy, hz = math.huge, math.huge, math.huge, -math.huge, -math.huge, -math.huge
    end
    local function point(v)
      np += 1
      P[np] = v
      if v.X < lx then lx = v.X end
      if v.X > hx then hx = v.X end
      if v.Y < ly then ly = v.Y end
      if v.Y > hy then hy = v.Y end
      if v.Z < lz then lz = v.Z end
      if v.Z > hz then hz = v.Z end
      return np
    end
    for _, r in ipairs(q.it) do
      if n / 3 + r[3] > MAX then flush() end
      local cf, s = D.cf[r[1]], D.s[r[1]] / 100
      local mp, mc = {}, {}
      for f = r[2], r[2] + r[3] - 1 do
        local o = f * 3
        local w1, w2, w3 = F[o + 1], F[o + 2], F[o + 3]
        local a, b, c = W[w1], W[w2], W[w3]
        if a ~= b and b ~= c and c ~= a then
          for i = o + 1, o + 3 do
            local w = F[i]
            local k = mc[w]
            if not k then
              nc += 1
              k = nc
              mc[w] = k
              local v = cf:VectorToWorldSpace(V3(NX[w], NY[w], NZ[w]))
              nrm[k] = V3(-v.X, v.Y, -v.Z)
              uv[k] = V2(TU[w], TV[w])
            end
            local p = W[w]
            local v = mp[p]
            if not v then
              v = point(cf * V3(X[p] * s, Y[p] * s, Z[p] * s))
              mp[p] = v
            end
            n += 1
            vi[n], wi[n] = v, k
          end
        end
      end
      tick()
    end
    for _, l in ipairs(q.ln) do
      local L = kit.lines[D.lk[l] + 1]
      local pts, ns, r = D.lp[l], D.lnv[l], D.lr[l] / 10000 * 2.8
      local reg = REG[L.name]
      local x0, y0, w, h = reg[1], reg[2], reg[3], reg[4]
      local prof, pn = TUBE, TUBE
      if L.name == "weld" then prof, pn = WELD, WELDN elseif L.name == "seam" then prof, pn = SEAM, SEAMN end
      local c, np0 = #prof - 1, #pts
      local vh = h - 4
      if prof == TUBE and not L.wrap then vh = math.min(vh, 2 * math.pi * r / 2.8 * 1000) end
      -- 每一点的截面
      local ring, rn = table.create(np0), table.create(np0)
      for i = 1, np0 do
        local d = pts[math.min(i + 1, np0)] - pts[math.max(i - 1, 1)]
        d = (d.Magnitude > 1e-6) and d.Unit or V3(0, 0, 1)
        local a = ns[i]:Cross(d)
        a = (a.Magnitude > 1e-6) and a.Unit or V3(1, 0, 0)
        local b = d:Cross(a)
        local A, N = table.create(c + 1), table.create(c + 1)
        for j = 1, c + 1 do
          A[j] = pts[i] + a * (prof[j][1] * r) + b * (prof[j][2] * r)
          N[j] = a * pn[j][1] + b * pn[j][2]
        end
        ring[i], rn[i] = A, N
      end
      local u = 2
      for i = 1, np0 - 1 do
        local len = (pts[i + 1] - pts[i]).Magnitude / 2.8 * 1000
        local cut = math.max(1, math.ceil(len / (w - 6)))
        for s = 0, cut - 1 do
          if n / 3 + c * 2 > MAX then flush() end
          local a, b, ln = s / cut, (s + 1) / cut, len / cut
          if u + ln > w - 2 then u = (ln > w * 0.5) and 2 or 2 + ((i - 1) * 37 + s * 11) % 7 * (w - 6 - ln) / 8 end
          local v0, c0 = np, nc
          for e = 0, 1 do
            local f = (e == 0) and a or b
            for j = 1, c + 1 do
              point(ring[i][j]:Lerp(ring[i + 1][j], f))
              nc += 1
              local nn = rn[i][j]:Lerp(rn[i + 1][j], f)
              nn = (nn.Magnitude > 1e-6) and nn.Unit or V3(0, 1, 0)
              nrm[nc] = V3(-nn.X, nn.Y, -nn.Z)
              uv[nc] = V2((x0 + u + e * ln) / TEX, (y0 + 2 + vh * (j - 1) / c) / TEX)
            end
          end
          for j = 1, c do   -- 截面绕着走的方向和前进方向定了正面：从外面看是逆时针
            local A1, B1 = j, c + 1 + j
            for _, t in ipairs({ { A1, A1 + 1, B1 + 1 }, { A1, B1 + 1, B1 } }) do
              local g1, g2, g3 = P[v0 + t[1]], P[v0 + t[2]], P[v0 + t[3]]
              local gn = (g2 - g1):Cross(g3 - g1)
              local on = nrm[c0 + t[1]]
              local ok = gn.X * -on.X + gn.Y * on.Y + gn.Z * -on.Z >= 0
              for e = 1, 3 do
                local z = ok and t[e] or t[4 - e]
                n += 1
                vi[n], wi[n] = v0 + z, c0 + z
              end
            end
          end
          u += ln
        end
      end
      tick()
    end
    flush()
  end
end

return KM

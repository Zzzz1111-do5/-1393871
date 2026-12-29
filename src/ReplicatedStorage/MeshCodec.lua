--!native
--!optimize 2
-- 全面大战场——解压放在脚本里的网格（tools/models/meshcodec.py 压的，格式 MC1 见那里），拼成可改的网格
--   MC.open(buffer, tick) → { nv, nf, size, center, pos = { Vector3 }, nrm, uv, idx }：pos 相对包围盒中心；turn = true 时绕 Y 转半圈（同 Roblox 导入时转的那半圈：摆的地方照旧乘 TURN）
--   MC.build(em, m, tick) → 往一张空的可改网格里填；有「一次加一批」的新接口就用，快好几倍
local MC = {}
local V, V2 = Vector3.new, Vector2.new

function MC.open(b, tick, turn)
  if not b or buffer.len(b) < 36 or buffer.readstring(b, 0, 3) ~= "MC1" then return nil end
  tick = tick or function() end
  local ru8, rf = buffer.readu8, buffer.readf32
  local fl = ru8(b, 3)
  local nv, nf = buffer.readu32(b, 4), buffer.readu32(b, 8)
  local ex, ey, ez = rf(b, 24), rf(b, 28), rf(b, 32)
  local lo = V(rf(b, 12), rf(b, 16), rf(b, 20))
  local p = 36
  local hasN, hasT = fl % 2 == 1, fl >= 2
  local tu, tv, su, sv = 0, 0, 1, 1
  if hasT then
    tu, tv, su, sv = rf(b, p), rf(b, p + 4), rf(b, p + 8) / 65535, rf(b, p + 12) / 65535
    p += 16
  end
  local pos, nrm, uv = table.create(nv), hasN and table.create(nv) or nil, hasT and table.create(nv) or nil
  local s = turn and -1 or 1
  local kx, ky, kz = ex / 65535 * s, ey / 65535, ez / 65535 * s
  local ox, oy, oz = -ex * 0.5 * s, -ey * 0.5, -ez * 0.5 * s
  local x, y, z = 0, 0, 0
  local p1, p2, p3 = p, p + 2 * nv, p + 4 * nv
  p += 6 * nv
  for i = 0, nv - 1 do
    x = (x + ru8(b, p1 + i) + ru8(b, p1 + nv + i) * 256) % 65536
    y = (y + ru8(b, p2 + i) + ru8(b, p2 + nv + i) * 256) % 65536
    z = (z + ru8(b, p3 + i) + ru8(b, p3 + nv + i) * 256) % 65536
    pos[i + 1] = V(x * kx + ox, y * ky + oy, z * kz + oz)
    if i % 2048 == 2047 then tick() end
  end
  if nrm then
    local a, c = 0, 0
    for i = 0, nv - 1 do
      a = (a + ru8(b, p + i)) % 256
      c = (c + ru8(b, p + nv + i)) % 256
      local u, w = ((a >= 128) and a - 256 or a) / 127, ((c >= 128) and c - 256 or c) / 127
      local h = 1 - math.abs(u) - math.abs(w)
      if h < 0 then
        local u0 = u
        u = (1 - math.abs(w)) * ((u >= 0) and 1 or -1)
        w = (1 - math.abs(u0)) * ((w >= 0) and 1 or -1)
      end
      local k = 1 / math.sqrt(u * u + h * h + w * w)
      nrm[i + 1] = V(u * s * k, h * k, w * s * k)
      if i % 2048 == 2047 then tick() end
    end
    p += 2 * nv
  end
  if uv then
    local q1, q2 = p, p + 2 * nv
    local a, c = 0, 0
    for i = 0, nv - 1 do
      a = (a + ru8(b, q1 + i) + ru8(b, q1 + nv + i) * 256) % 65536
      c = (c + ru8(b, q2 + i) + ru8(b, q2 + nv + i) * 256) % 65536
      uv[i + 1] = V2(a * su + tu, c * sv + tv)
      if i % 2048 == 2047 then tick() end
    end
    p += 4 * nv
  end
  local n3 = nf * 3
  local idx = table.create(n3)
  local hw = 0
  for i = 0, n3 - 1 do
    local v = hw - ru8(b, p + i) - ru8(b, p + n3 + i) * 256
    idx[i + 1] = v + 1
    if v >= hw then hw = v + 1 end
    if i % 4096 == 4095 then tick() end
  end
  return { nv = nv, nf = nf, size = V(ex, ey, ez), center = lo + V(ex, ey, ez) * 0.5, pos = pos, nrm = nrm, uv = uv, idx = idx }
end

local batchOk = nil   -- 有没有「一次加一批」（真机上试一次就知道）
function MC.build(em, m, tick)
  tick = tick or function() end
  local pos, nrm, uv, idx = m.pos, m.nrm, m.uv, m.idx
  if batchOk == nil then
    batchOk = (pcall(function()
      local A = Enum.MeshAttribute
      return em.BatchAdd ~= nil and em.BatchSetFaceAttributes ~= nil and A.Vertex ~= nil and A.Face ~= nil
    end))
  end
  if batchOk then
    local ok = pcall(function()
      local A = Enum.MeshAttribute
      local vid = em:BatchAdd(A.Vertex, pos)
      tick()
      local faces = table.create(m.nf)
      for f = 1, m.nf do
        local o = f * 3
        faces[f] = { vid[idx[o - 2]], vid[idx[o - 1]], vid[idx[o]] }
      end
      tick()
      local fid = em:BatchAdd(A.Face, faces)
      tick()
      for _, a in ipairs({ { A.Normal, nrm }, { A.UV, uv } }) do
        if a[2] then
          local id = em:BatchAdd(a[1], a[2])
          local t = table.create(m.nf)
          for f = 1, m.nf do
            local o = f * 3
            t[f] = { id[idx[o - 2]], id[idx[o - 1]], id[idx[o]] }
          end
          em:BatchSetFaceAttributes(fid, t)
          tick()
        end
      end
    end)
    if ok then return true end
    batchOk = false
    pcall(function() em:Clear() end)
  end
  local vid, nid, uid = table.create(m.nv), nrm and table.create(m.nv), uv and table.create(m.nv)
  for i = 1, m.nv do
    vid[i] = em:AddVertex(pos[i])
    if nid then nid[i] = em:AddNormal(nrm[i]) end
    if uid then uid[i] = em:AddUV(uv[i]) end
    if i % 512 == 0 then tick() end
  end
  for f = 1, m.nf do
    local o = f * 3
    local a, b, c = idx[o - 2], idx[o - 1], idx[o]
    local id = em:AddTriangle(vid[a], vid[b], vid[c])
    if nid then em:SetFaceNormals(id, { nid[a], nid[b], nid[c] }) end
    if uid then em:SetFaceUVs(id, { uid[a], uid[b], uid[c] }) end
    if f % 512 == 0 then tick() end
  end
  return true
end

-- ── MC2：整辆车的网格（tools/models/meshpack.py 压的，格式、推法见那里；两边一步一步算法一样，差一点点就全错位）──
--   MC.open2(buffer, tick) → m = { nu, nw, nf, X, Y, Z（位置，格）, NX, NY, NZ（法线）, TU, TV（贴图坐标）, W（角 → 位置号）, F（面的三个角号，连着排） }，都从 1 数起
local function sgn(v) return (v >= 0) and 1 or -1 end
function MC.open2(b, tick)
  if not b or buffer.len(b) < 36 or buffer.readstring(b, 0, 3) ~= "MC2" then return nil end
  tick = tick or function() end
  local ru8, rf, floor, abs, sqrt = buffer.readu8, buffer.readf32, math.floor, math.abs, math.sqrt
  local fl = ru8(b, 3)
  local side = (fl % 2 == 1) and 1 or -1
  local wI, wR = fl // 2 % 2 == 1, fl // 4 % 2 == 1   -- 面号、位置号太大：多一层字节
  local nu, nw, nf = buffer.readu32(b, 4), buffer.readu32(b, 8), buffer.readu32(b, 12)
  local x0, y0, z0, step, uvq = rf(b, 16), rf(b, 20), rf(b, 24), rf(b, 28), rf(b, 32)
  local n3 = nf * 3
  local pI = 36
  local pR = pI + (wI and 3 or 2) * n3
  local pX = pR + (wR and 3 or 2) * nw
  local pY, pZ = pX + 2 * nu, pX + 4 * nu
  local pN1 = pX + 6 * nu
  local pN2, pT1, pT2 = pN1 + 2 * nw, pN1 + 4 * nw, pN1 + 6 * nw
  local function un(p, n, i)   -- 第 i 个带正负的差（低字节层、高字节层）
    local v = ru8(b, p + i) + ru8(b, p + n + i) * 256
    return (v % 2 == 0) and v * 0.5 or -(v + 1) * 0.5
  end
  local X, Y, Z = table.create(nu), table.create(nu), table.create(nu)
  local TU, TV, NA, NB, W = table.create(nw), table.create(nw), table.create(nw), table.create(nw), table.create(nw)
  local F = table.create(n3)
  local EW, EP = {}, {}      -- 边（两个小号大号拼一个数）→ 对面那个角 / 位置
  local M = 1048576
  local hw, hp = 0, 0        -- 用到过几个角、几个位置
  local c = { 0, 0, 0 }
  for f = 0, nf - 1 do
    local o = f * 3
    local h = hw
    for k = 0, 2 do
      local v = h - ru8(b, pI + o + k) - ru8(b, pI + n3 + o + k) * 256
      if wI then v -= ru8(b, pI + 2 * n3 + o + k) * 65536 end
      c[k + 1] = v
      F[o + k + 1] = v + 1
      if v >= h then h = v + 1 end
    end
    local fresh = hw
    for k = 1, 3 do
      local d = c[k]
      if d >= hw then
        local a, e = c[k % 3 + 1], c[(k + 1) % 3 + 1]
        local ka, ke = a < hw, e < hw
        local ref = ru8(b, pR + d) + ru8(b, pR + nw + d) * 256
        if wR then ref += ru8(b, pR + 2 * nw + d) * 65536 end
        local pa, pe = ka and W[a + 1] or 0, ke and W[e + 1] or 0      -- 位置号（从 1 数起）
        local p
        if ref == 0 then
          local g0, g1, g2 = 0, 0, 0
          local q = (ka and ke) and EP[(pa < pe) and pa * M + pe or pe * M + pa] or nil
          if q then g0, g1, g2 = X[pa] + X[pe] - X[q], Y[pa] + Y[pe] - Y[q], Z[pa] + Z[pe] - Z[q]
          elseif ka then g0, g1, g2 = X[pa], Y[pa], Z[pa]
          elseif ke then g0, g1, g2 = X[pe], Y[pe], Z[pe]
          elseif hp > 0 then g0, g1, g2 = X[hp], Y[hp], Z[hp] end
          p = hp + 1
          X[p], Y[p], Z[p] = g0 + un(pX, nu, hp), g1 + un(pY, nu, hp), g2 + un(pZ, nu, hp)
          hp = p
        else
          p = hp - ref + 1
        end
        W[d + 1] = p
        hw += 1
        -- 贴图坐标：先推，再加差
        local h0, h1, done = 0, 0, false
        local q = (ka and ke) and EW[(a < e) and a * M + e or e * M + a] or nil
        if q then
          local q0 = W[q + 1]
          local xq, yq, zq = X[q0], Y[q0], Z[q0]
          local e0, e1, e2 = X[pa] - xq, Y[pa] - yq, Z[pa] - zq
          local f0, f1, f2 = X[pe] - xq, Y[pe] - yq, Z[pe] - zq
          local g0, g1, g2 = X[p] - xq, Y[p] - yq, Z[p] - zq
          local ee, ff, ef = e0 * e0 + e1 * e1 + e2 * e2, f0 * f0 + f1 * f1 + f2 * f2, e0 * f0 + e1 * f1 + e2 * f2
          local ge, gf = g0 * e0 + g1 * e1 + g2 * e2, g0 * f0 + g1 * f1 + g2 * f2
          local dt = ee * ff - ef * ef
          if dt > ee * ff * 1e-4 and dt > 0 then
            local al, be = (ge * ff - gf * ef) / dt, (gf * ee - ge * ef) / dt
            if abs(al) < 64 and abs(be) < 64 then
              local tu, tv = TU[q + 1], TV[q + 1]
              h0 = tu + al * (TU[a + 1] - tu) + be * (TU[e + 1] - tu)
              h1 = tv + al * (TV[a + 1] - tv) + be * (TV[e + 1] - tv)
              done = true
            end
          end
        end
        if not done and ka and ke then
          local xa, ya, za = X[pa], Y[pa], Z[pa]
          local e0, e1, e2 = X[pe] - xa, Y[pe] - ya, Z[pe] - za
          local g0, g1, g2 = X[p] - xa, Y[p] - ya, Z[p] - za
          local ee = e0 * e0 + e1 * e1 + e2 * e2
          if ee > 0 then
            local al = (g0 * e0 + g1 * e1 + g2 * e2) / ee
            local r0, r1, r2 = e1 * g2 - e2 * g1, e2 * g0 - e0 * g2, e0 * g1 - e1 * g0
            local be = sqrt(r0 * r0 + r1 * r1 + r2 * r2) / ee * side
            local ta, tb = TU[a + 1], TV[a + 1]
            local u0, u1 = TU[e + 1] - ta, TV[e + 1] - tb
            if abs(al) < 64 and abs(be) < 64 then
              h0 = ta + al * u0 - be * u1
              h1 = tb + al * u1 + be * u0
              done = true
            end
          end
        end
        if not done then
          if ka then h0, h1 = TU[a + 1], TV[a + 1]
          elseif ke then h0, h1 = TU[e + 1], TV[e + 1]
          elseif d > 0 then h0, h1 = TU[d], TV[d] end
        end
        TU[d + 1] = floor(h0 + 0.5) + un(pT1, nw, d)
        TV[d + 1] = floor(h1 + 0.5) + un(pT2, nw, d)
      end
    end
    local c0, c1, c2 = c[1], c[2], c[3]
    local p0, p1, p2 = W[c0 + 1], W[c1 + 1], W[c2 + 1]
    if hw > fresh then      -- 新角的法线：这个面自己的法线（八面体展开）+ 差
      local xa, ya, za = X[p0], Y[p0], Z[p0]
      local e0, e1, e2 = X[p1] - xa, Y[p1] - ya, Z[p1] - za
      local g0, g1, g2 = X[p2] - xa, Y[p2] - ya, Z[p2] - za
      local x, y, z = e1 * g2 - e2 * g1, e2 * g0 - e0 * g2, e0 * g1 - e1 * g0
      local s = abs(x) + abs(y) + abs(z)
      local u, w = 0, 0
      if s >= 1e-12 then
        u, w = x / s, z / s
        if y < 0 then u, w = (1 - abs(w)) * sgn(u), (1 - abs(u)) * sgn(w) end
      end
      u, w = floor(u * 511 + 0.5), floor(w * 511 + 0.5)
      for d = fresh, hw - 1 do
        NA[d + 1] = u + un(pN1, nw, d)
        NB[d + 1] = w + un(pN2, nw, d)
      end
    end
    EW[(c0 < c1) and c0 * M + c1 or c1 * M + c0] = c2
    EW[(c1 < c2) and c1 * M + c2 or c2 * M + c1] = c0
    EW[(c2 < c0) and c2 * M + c0 or c0 * M + c2] = c1
    EP[(p0 < p1) and p0 * M + p1 or p1 * M + p0] = p2
    EP[(p1 < p2) and p1 * M + p2 or p2 * M + p1] = p0
    EP[(p2 < p0) and p2 * M + p0 or p0 * M + p2] = p1
    if f % 256 == 255 then tick() end
  end
  EW, EP = nil, nil
  for i = 1, nu do X[i], Y[i], Z[i] = X[i] * step + x0, Y[i] * step + y0, Z[i] * step + z0 end
  tick()
  local NX, NY, NZ = NA, NB, table.create(nw)
  for i = 1, nw do
    local u, w = NA[i] / 511, NB[i] / 511
    local y = 1 - abs(u) - abs(w)
    if y < 0 then u, w = (1 - abs(w)) * sgn(u), (1 - abs(u)) * sgn(w) end
    local k = 1 / sqrt(u * u + y * y + w * w)
    NX[i], NY[i], NZ[i] = u * k, y * k, w * k
    TU[i], TV[i] = TU[i] * uvq, TV[i] * uvq
    if i % 4096 == 0 then tick() end
  end
  return { nu = nu, nw = nw, nf = nf, X = X, Y = Y, Z = Z, NX = NX, NY = NY, NZ = NZ, TU = TU, TV = TV, W = W, F = F }
end

-- 从整辆车里取一块（几段面 + 几个重复件的摆法）→ { pos 位置, vi 面 → 位置号, nrm, uv, wi 面 → 角号, nf }，相对 c、绕 Y 转了半圈（同导入的网格：摆的时候 ImportTurn 转回来）
--   runs = { { 起面（从 0 数）, 几面 } … }；inst = { { 起面, 几面, 旋转平移（CFrame） } … }
function MC.piece(m, runs, inst, c, tick)
  tick = tick or function() end
  local V3, V2 = Vector3.new, Vector2.new
  local pos, nrm, uv, vi, wi = {}, {}, {}, {}, {}
  local X, Y, Z, NX, NY, NZ, TU, TV, W, F = m.X, m.Y, m.Z, m.NX, m.NY, m.NZ, m.TU, m.TV, m.W, m.F
  local cx, cy, cz = c.X, c.Y, c.Z
  local np, nc, n = 0, 0, 0
  -- 位置缩到一起的面（成了一条线）不要；同一处正反两张面（单层薄板补的背面）各用各的顶点；第三张一样的不要——可改网格收不收这种面，官方没写
  local seen = {}
  local function take(f0, nf, cf, mp, mb, mc)
    for f = f0, f0 + nf - 1 do
      local o = f * 3
      local w1, w2, w3 = F[o + 1], F[o + 2], F[o + 3]
      local a, b, e = W[w1], W[w2], W[w3]
      if a ~= b and b ~= e and e ~= a then
        local lo, hi = math.min(a, b, e), math.max(a, b, e)
        local key = (lo * 131072 + (a + b + e - lo - hi)) * 131072 + hi
        local k = cf and 0 or (seen[key] or 0)
        if not cf then seen[key] = k + 1 end
        if k < 2 then
          local M = (k == 0) and mp or mb
          for i = o + 1, o + 3 do
            local w = F[i]
            local q = mc[w]
            if not q then
              nc += 1
              q = nc
              mc[w] = q
              local x = NX[w]
              if cf then
                local r = cf:VectorToWorldSpace(V3(x, NY[w], NZ[w]))
                nrm[q] = V3(-r.X, r.Y, -r.Z)
              else
                nrm[q] = V3(-x, NY[w], -NZ[w])
              end
              uv[q] = V2(TU[w], TV[w])
            end
            local p = W[w]
            local v = M[p]
            if not v then
              np += 1
              v = np
              M[p] = v
              if cf then
                local r = cf * V3(X[p], Y[p], Z[p])
                pos[v] = V3(cx - r.X, r.Y - cy, cz - r.Z)
              else
                pos[v] = V3(cx - X[p], Y[p] - cy, cz - Z[p])
              end
            end
            n += 1
            vi[n], wi[n] = v, q
          end
        end
      end
      if f % 1024 == 1023 then tick() end
    end
  end
  local mp, mb, mc = {}, {}, {}
  for _, r in ipairs(runs) do take(r[1], r[2], nil, mp, mb, mc) end
  for _, r in ipairs(inst or {}) do take(r[1], r[2], r[3], {}, {}, {}) end
  return { pos = pos, nrm = nrm, uv = uv, vi = vi, wi = wi, nf = n // 3 }
end

-- MC.piece 的结果 → 填进一张空的可改网格（位置不重复，法线、贴图坐标按角给）
local batch2 = nil
function MC.build2(em, q, tick, noUv)
  tick = tick or function() end
  local pos, nrm, uv, vi, wi, nf = q.pos, q.nrm, (not noUv) and q.uv or nil, q.vi, q.wi, q.nf
  local function tri(id, ix)
    local t = table.create(nf)
    for f = 1, nf do
      local o = f * 3
      t[f] = { id[ix[o - 2]], id[ix[o - 1]], id[ix[o]] }
    end
    tick()
    return t
  end
  if batch2 ~= false then
    local ok, err = pcall(function()
      local A = Enum.MeshAttribute
      local vid = em:BatchAdd(A.Vertex, pos)
      local fid = em:BatchAdd(A.Face, tri(vid, vi))
      tick()
      em:BatchSetFaceAttributes(fid, tri(em:BatchAdd(A.Normal, nrm), wi))
      tick()
      if uv then em:BatchSetFaceAttributes(fid, tri(em:BatchAdd(A.UV, uv), wi)) end
      tick()
    end)
    if ok then batch2 = true return true end
    batch2 = false
    warn("[全面大战场] 成批拼网格不行，改一个个加：" .. tostring(err))
    pcall(function() em:Clear() end)
  end
  local vid, nid, uid = table.create(#pos), table.create(#nrm), uv and table.create(#uv)
  for i, p in ipairs(pos) do vid[i] = em:AddVertex(p) if i % 1024 == 0 then tick() end end
  for i, p in ipairs(nrm) do nid[i] = em:AddNormal(p) if uid then uid[i] = em:AddUV(uv[i]) end if i % 1024 == 0 then tick() end end
  for f = 1, nf do
    local o = f * 3
    pcall(function()   -- 哪张面加不上就跳过哪张
      local id = em:AddTriangle(vid[vi[o - 2]], vid[vi[o - 1]], vid[vi[o]])
      em:SetFaceNormals(id, { nid[wi[o - 2]], nid[wi[o - 1]], nid[wi[o]] })
      if uid then em:SetFaceUVs(id, { uid[wi[o - 2]], uid[wi[o - 1]], uid[wi[o]] }) end
    end)
    if f % 512 == 0 then tick() end
  end
  return true
end

return MC

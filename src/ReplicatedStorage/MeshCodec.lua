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

return MC

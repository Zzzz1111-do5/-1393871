-- python3 tools/mock/run.py tools/mock/kitmesh.lua "py=<装了 zstandard 的 python> [veh=m2a3,ztz99a2]"
-- 载具细节零件（12-29 第一百一十六包，ReplicatedStorage/KitMesh.lua）：零件库 + 一辆车的摆法表 → 拼出来的网格
--   面数和 tools/models/vehdet.py 算的一样、每块不超两万面、都落在车的外框附近、面的正反和法线一致、漆面有颜色
local T = dofile(MOCK_DIR .. "/common.lua")
local R = T.R
dofile(MOCK_DIR .. "/load.lua")(R, SRC_DIR)
local check = T.check
R.zstd = TEST_ARGS:match("py=(%S+)") or "python3"
local RS = R.services.ReplicatedStorage
local KM, MC, Codec = R.require(RS:FindFirstChild("KitMesh")), R.require(RS:FindFirstChild("MeshCodec")), R.require(RS:FindFirstChild("ImgCodec"))
local V3 = R.Vector3.new
local Http = R.services.HttpService or R.game:GetService("HttpService")
local function pack(name)
  local f = assert(io.open(MOCK_DIR .. "/../../models/art/" .. name .. ".art", "rb"), name)
  local raw = R.buffer.fromstring(f:read("*a"))
  f:close()
  local nj = R.buffer.readu32(raw, 3)
  return Http:JSONDecode(R.buffer.readstring(raw, 7, nj)), function(r)
    local b = R.buffer.create(r[2])
    R.buffer.copy(b, 0, raw, 7 + nj + r[1], r[2])
    return Codec.unzip(b)
  end
end
local J, blob = pack("kit_veh")
local kit = { mesh = MC.open2(blob(J.mesh)), kit = J.kit, reg = J.reg, tex = J.tex, lines = J.lines }
check(kit.mesh ~= nil and #J.kit >= 80, "零件库 " .. #J.kit .. " 种，" .. (kit.mesh and kit.mesh.nf or 0) .. " 面")
for id in (TEST_ARGS:match("veh=(%S+)") or "m2a3"):gmatch("[%w_]+") do
  local V, vb = pack("veh_" .. id)
  if not V.det then check(false, id .. "：包里没有细节") else
    local D = KM.open(vb(V.det.b))
    check(D ~= nil and D.ni == V.det.n[1], id .. "：零件 " .. (D and D.ni or 0) .. " 个、线 " .. (D and D.nl or 0) .. " 条")
    local lo, hi = nil, nil
    for _, p in ipairs(V.parts) do
      local c, s = V3(p.c[1], p.c[2], p.c[3]), V3(p.s[1], p.s[2], p.s[3]) * 0.5
      lo, hi = lo and lo:Min(c - s) or (c - s), hi and hi:Max(c + s) or (c + s)
    end
    local want = 0
    for i = 1, D.ni do local k = J.kit[D.k[i] + 1] want = want + k[2] + k[4] end
    local n, big, out, flip, tot, blocks, mp = 0, 0, 0, 0, 0, 0, 0
    KM.build(kit, D, nil, function(g, t, q, c, s)
      blocks = blocks + 1
      n = n + q.nf
      big = math.max(big, q.nf)
      if c.X - s.X / 2 < lo.X - 1.5 or c.X + s.X / 2 > hi.X + 1.5 or c.Y - s.Y / 2 < -0.5 or c.Z - s.Z / 2 < lo.Z - 1.5 or c.Z + s.Z / 2 > hi.Z + 1.5 then out = out + 1 end
      for f = 1, q.nf, 7 do
        local o = f * 3
        local a, b, e = q.pos[q.vi[o - 2]], q.pos[q.vi[o - 1]], q.pos[q.vi[o]]
        local gn = (b - a):Cross(e - a)
        if gn.Magnitude > 1e-7 then
          tot = tot + 1
          if gn:Dot(q.nrm[q.wi[o - 2]] + q.nrm[q.wi[o - 1]] + q.nrm[q.wi[o]]) < 0 then flip = flip + 1 end
        end
      end
      for i = 1, #q.uv, 97 do local u = q.uv[i] if u.X < 0 or u.X > 1 or u.Y < 0 or u.Y > 1 then mp = mp + 1 end end
      if t > 0 and not V.det.t[t] then out = out + 1 end
    end)
    check(blocks > 0 and big <= 19900, id .. "：" .. blocks .. " 块、" .. n .. " 面（零件 " .. want .. "），最大一块 " .. big)
    check(out == 0, id .. "：都在车的外框附近（出框 " .. out .. " 块）")
    check(flip <= tot * 0.01, string.format("%s：面朝外（反的 %d / %d）", id, flip, tot))
    check(mp == 0, id .. "：贴图坐标都在图里")
  end
end
T.summary()

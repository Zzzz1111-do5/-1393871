-- python3 tools/mock/run.py tools/mock/vehart.lua "py=<装了 zstandard 的 python>"
-- 真模型现场装配（12-28 第一百一十一包）：地点文件里带着压好的包（models/art/*.art）→ 开服时每个型号放一个空文件夹 → 客户端头一次要用时要数据、解开、烤好、放进去 →
--   VehModels / AirModels 当成导入过的拼；大小、位置和原模型的元数据对得上，车轮两边都朝外，爆反砖拿得出来，已经摆出来的车自己换上。
--   贴图解压在这里跳过（ImgCodec 另外在真 Luau 里和 Python 对过答案）
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check
R.bakeOk, R.surfaceOk = true, true
R.zstd = TEST_ARGS:match("py=(%S+)") or "python3"
T.mapName, T.wtMode, T.matchMode, T.farMesh = "hoggar", true, true, true
R.workspace:SetAttribute("FarMeshCfg", "7,6,10")
R.workspace:SetAttribute("DuneTilesCfg", "2,3,5")
local KEYS = { "kit_veh", "veh_type59", "veh_pantsir", "veh_t72b3", "veh_ztz99a2", "air_z10", "air_x47b_v4", "air_gj11", "sto_stores" }
do   -- 地点文件里的 ServerStorage.Art（tools/build_rbxlx.py 同样切成一段段 Base64）
  local A64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
  local function b64(s)
    local out, sub, byte = {}, string.sub, string.byte
    for i = 1, #s, 3 do
      local a, b, c = byte(s, i, i + 2)
      local v = a * 65536 + (b or 0) * 256 + (c or 0)
      local p, q, r, t = math.floor(v / 262144) + 1, math.floor(v / 4096) % 64 + 1, math.floor(v / 64) % 64 + 1, v % 64 + 1
      out[#out + 1] = sub(A64, p, p) .. sub(A64, q, q) .. (b and sub(A64, r, r) or "=") .. (c and sub(A64, t, t) or "=")
    end
    return table.concat(out)
  end
  local dir = R.Instance.new("Folder")
  dir.Name = "Art"
  for _, k in ipairs(KEYS) do
    local f = assert(io.open(MOCK_DIR .. "/../../models/art/" .. k .. ".art", "rb"), k)
    local s = b64(f:read("*a"))
    f:close()
    local d = R.Instance.new("Folder")
    d.Name = k
    for i = 1, math.ceil(#s / 190000) do
      local v = R.Instance.new("StringValue")
      v.Name, v.Value, v.Parent = tostring(i), s:sub((i - 1) * 190000 + 1, i * 190000), d
    end
    d.Parent = dir
  end
  dir.Parent = R.services.ServerStorage
end
local G = T.boot()
G.fortsHold, G.navyNoAI, G.aiVehOff = true, true, true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 1200)
local ws, RS = R.workspace, R.services.ReplicatedStorage
local V3 = R.Vector3
print("① 服务器")
T.runUntil(function() return RS:FindFirstChild("ArtGet") ~= nil end, 10)
check(RS:FindFirstChild("ArtGet") ~= nil, "ArtGet 开了")
local fT = RS.Imported.Veh:FindFirstChild("type59")
check(fT and fT:GetAttribute("Art") == true and #fT:GetChildren() == 0, "每个型号先放一个空文件夹")
print("② 客户端装配")
R.require(R.services.StarterPlayer.StarterPlayerScripts.Client.BakeArt)
local A = R.require(RS.SkyArt)
for k in pairs(A) do A[k] = "" end
R.require(RS.SandArt).ripple = ""
local Codec = R.require(RS.ImgCodec)
local small = { w = 16, h = 16 }
Codec.planes = function() return { small, small, small } end
Codec.color = function() return R.buffer.create(16 * 16 * 4), 16, 16 end
Codec.normal, Codec.gray = Codec.color, Codec.color
local me = T.join("P1", 9931, true)
T.runUntil(function() return G.round ~= nil and G.P[me] ~= nil and G.P[me].data ~= nil end, 30)
local C = T.C
T.leaveMenu()
R.run(1)
local cl = T.CS or R.services.StarterPlayer.StarterPlayerScripts.Client
local VM, AM = R.require(cl.VehModels), R.require(cl.AirModels)
local VD, AD = R.require(RS.VehDefs), R.require(RS.AirDefs)
local IM, IA = R.require(RS.ImportedMeta), R.require(RS.ImportedAir)
-- 原来的元数据：每组的外框（装完以后块表就换掉了，先记下）
local function boxes(parts)
  local o = {}
  for _, p in pairs(parts) do
    if p.k ~= "int" and p.k ~= "cav" and p.k ~= "inside" and p.k ~= "era" and not p.old and not p.det then   -- det：后加的细节零件（天线会高出去）
      local c, s = V3.new(p.c[1], p.c[2], p.c[3]), V3.new(p.s[1], p.s[2], p.s[3]) * 0.5
      local g = (p.g == "Las" or p.g == "LasH") and "Turret" or p.g   -- 99A 的激光装置是打包时从炮塔上拆出来的
      local b = o[g]
      if b then b[1], b[2] = b[1]:Min(c - s), b[2]:Max(c + s) else o[g] = { c - s, c + s } end
    end
  end
  return o
end
local want = { type59 = boxes(IM.m.type59.parts), pantsir = boxes(IM.m.pantsir.parts), t72b3 = boxes(IM.m.t72b3.parts), ztz99a2 = boxes(IM.m.ztz99a2.parts), z10 = boxes(IA.m.z10.parts), x47b_v4 = boxes(IA.m.x47b_v4.parts) }
-- 在客户端那一侧跑一段（测试脚本自己算服务器侧），把返回值拿回来
local function cli(f)
  local out = nil
  local co = R.newThread(function() out = table.pack(pcall(f)) end, "client")
  local ok, err = coroutine.resume(co)
  if not ok then error(err, 2) end
  T.runUntil(function() return out ~= nil end, 30)
  if not out[1] then error(out[2], 2) end
  return table.unpack(out, 2, out.n)
end
local function wait(kind, key, s)
  return T.runUntil(function() return C.artState()[kind .. "_" .. key] == "好了" end, s or 240)
end
for _, it in ipairs({ { "type59" }, { "pantsir" }, { "t72b3" }, { "ztz99a", "ztz99a2" } }) do
  local id = it[2] or it[1]
  local d = VD.get(it[1])
  check(cli(function() return VM.importedFor(d) end) == nil, id .. "：头一次要还没有，去装")
  check(wait("veh", id), id .. "：" .. tostring(C.artState()["veh_" .. id]))
  local key, info = cli(function() return VM.importedFor(d) end)
  check(key == id, id .. "：装好了当成导入过的用")
  local got, worst, wg = boxes(info.parts), 0, "?"
  for g, b in pairs(want[id]) do
    local q = got[g]
    if not q then worst, wg = 99, g else
      local e = math.max((q[1] - b[1]).Magnitude, (q[2] - b[2]).Magnitude)
      if e > worst then worst, wg = e, g end
    end
  end
  check(worst < 0.35, string.format("%s：每组的外框和原模型对得上（最多差 %.3f 格，%s）", id, worst, wg))
  local M = cli(function() return VM.build(d, "atk") end)
  local n, sa = 0, 0
  for _, it in ipairs(M.parts) do
    if it[1]:GetAttribute("Art") then
      n = n + 1
      if it[1]:FindFirstChildOfClass("SurfaceAppearance") then sa = sa + 1 end
    end
  end
  check(M.imported == id and n > 3 and sa >= n * 0.6, string.format("%s：拼好了，真网格 %d 块、带贴图 %d 块", id, n, sa))
  -- 顶点真的落在元数据写的外框里（烤的时候转半圈、摆的时候转回来）；车轮朝外那面在外面
  local bad, side, wn = 0, 0, 0
  for _, it in ipairs(M.parts) do
    local p = it[1]
    local mesh = p:GetAttribute("Art") and R.bakedOf[p] or nil
    if mesh and it[2] == "hull" then
      local lo, hi = nil, nil
      for _, v in ipairs(mesh.pos) do local q = it[3] * v lo, hi = lo and lo:Min(q) or q, hi and hi:Max(q) or q end
      local b = want[id].Body
      if (b[1] - lo).Magnitude > 60 or lo.Y < b[1].Y - 0.3 or hi.Y > b[2].Y + 0.3 or lo.Z < b[1].Z - 0.3 or hi.Z > b[2].Z + 0.3 then bad = bad + 1 end
    end
  end
  check(bad == 0, id .. "：车体的顶点都在外框里（出框的 " .. bad .. " 块）")
  -- 借另一边网格的车轮：同一份网格绕竖轴转了半圈（外面还朝外），位置在自己的轮心上
  local flips, ref = 0, {}
  for nm, p in pairs(info.parts) do
    if p.fl then
      flips = flips + 1
      local a = RS.Imported.Veh[id]:FindFirstChild("V_" .. id .. "__" .. nm)
      for _, x in ipairs(M.parts) do
        if x[1].Name == a.Name then
          local lv = x[3]:VectorToWorldSpace(V3.new(1, 0, 0))
          ref[#ref + 1] = math.abs(lv.X - 1) < 1e-6 and (x[3].Position - (V3.new(p.c[1], p.c[2], p.c[3]) - V3.new(info.wheels[p.g].c[1], info.wheels[p.g].c[2], info.wheels[p.g].c[3]))).Magnitude < 1e-3
        end
      end
    end
  end
  local okf = true
  for _, v in ipairs(ref) do okf = okf and v end
  if flips > 0 then check(okf and #ref == flips, id .. "：借另一边网格的车轮 " .. flips .. " 块，朝向、位置对") end
  local TL = R.require(RS.TrackLoops)[id]
  if TL then
    local lk = TL.link
    check(lk ~= nil and lk.L > 0.3 and lk.L < 1.6 and RS.Imported.Veh[id]:FindFirstChild("V_" .. id .. "__Link") ~= nil, string.format("%s：带着一节真的履带板（%.2f 格）", id, lk and lk.L or 0))
    for _, x in ipairs(M.parts) do if x[1].Name:match("__Link") then check(false, "履带板模板不该拼到车上") end end
    local sh = C.tracksShape and C.tracksShape(id)
    if sh and sh.offR then
      -- 贴地那一段：板的底面（模板里 y = lk.y）正好落在轮廓最低处往外 IN 的那一层，左右对称
      local yb = math.huge
      for i = 1, sh.N do yb = math.min(yb, sh.y[i]) end
      local f = R.CFrame.fromMatrix(V3.new(0, yb, 0), V3.new(1, 0, 0), V3.new(0, -1, 0))
      local a, b = (f * sh.offR).Position, (f * sh.offL).Position
      check(math.abs(a.Y - lk.c.Y) < 1e-3 and math.abs(b.Y - lk.c.Y) < 1e-3 and math.abs(a.X + b.X) < 1e-3, id .. "：履带板贴地那段的高度和原来的履带一样，左右对称")
    end
  end
  -- 细节零件（KitMesh.lua）：漆面的染了色、帆布工具这些不染，跟着自己那一组
  local nd, tinted, nat = 0, 0, 0
  for _, x in ipairs(M.parts) do
    if x[1]:GetAttribute("Det") then
      nd = nd + 1
      if x[1]:GetAttribute("KitTint") then tinted = tinted + 1 elseif x[1]:GetAttribute("KitNat") then nat = nat + 1 end
      if not x[1]:FindFirstChildOfClass("SurfaceAppearance") then nd = -99 end
    end
  end
  if id == "ztz99a2" then
    check(nd >= 6 and tinted > 0 and nat > 0 and tinted + nat == nd, string.format("%s：细节零件 %d 块（漆面 %d、本色 %d）", id, nd, tinted, nat))
    -- 炮塔顶的激光压制装置：底座、机头各成一组，被照到就转过去
    local las, lah = 0, 0
    for _, x in ipairs(M.parts) do if x[2] == "las" then las = las + 1 elseif x[2] == "lah" then lah = lah + 1 end end
    check(M.laspiv ~= nil and M.lahpiv ~= nil and las > 0 and lah > 0, string.format("99A：激光装置的底座 %d 块、机头 %d 块", las, lah))
    if C.lasStep then
      local v, tF = { M = M }, R.CFrame.new(100, 5, 100)
      v.lasAt, v.lasTill = V3.new(400, 60, 100), 1e18
      local bF, hF, mv
      cli(function() for _ = 1, 90 do bF, hF, mv = C.lasStep(v, M, tF, 1 / 30, false, false) end end)
      local to = (V3.new(400, 60, 100) - hF.Position).Unit
      check(hF.LookVector:Dot(to) > 0.995 and not mv, string.format("99A：被右边的激光照到，三秒内机头对准（差 %.1f 度）", math.deg(math.acos(math.min(1, hF.LookVector:Dot(to))))))
      check(math.abs(bF.LookVector.Y) < 1e-6, "99A：底座只绕竖轴转")
    else check(false, "LasHead 没装上") end
  end
  if id == "t72b3" then   -- 原来和车身粘在一块的车轮：打包时拆开了，转得起来
    local nw, road = 0, 0
    for _, w in pairs(info.wheels) do nw = nw + 1 if w.r > 1 and w.c[2] < 1.4 then road = road + 1 end end
    check(nw >= 16 and road == 12 and #M.wheels == nw, string.format("T-72B3：拆出来 %d 个轮子（负重轮 %d 个），车模上有 %d 个会转的", nw, road, #M.wheels))
    local ek = nil
    for _, p in pairs(info.parts) do if p.k == "era" then ek = p.ek break end end
    T.runUntil(function() return #cli(function() return M.eraSpawn(ek) end) > 0 end, 30)
    check(ek ~= nil and #cli(function() return M.eraSpawn(ek) end) > 0, "爆反砖拿得出来（第 " .. tostring(ek) .. " 块）")
  end
end
print("③ 飞机")
do
  local d = AD.get("z10")
  if d then
    cli(function() return AM.importedFor(d) end)
    check(wait("air", "z10"), "武直十：" .. tostring(C.artState().air_z10))
    local M = cli(function() return AM.build(d, "atk", nil) end)
    check(M.imported == "z10" and M.imp ~= nil, "武直十拼好了")
  else print("  （没有 z10 这个型号）") end
  local g = AD.get("gj11")
  cli(function() return AM.importedFor(g) end)
  check(wait("air", "gj11"), "攻击-11 用自己的一份：" .. tostring(C.artState().air_gj11))
  local imp = cli(function() return AM.importedFor(g) end)
  check(imp ~= nil and imp.pre == "A_gj11__" and imp.wear == nil and imp.info.parts ~= IA.m.x47b_v4.parts, "攻击-11 的块表是自己的，别的照 X-47B")
  local M = cli(function() return AM.build(g, "atk", nil) end)
  check(M.imp ~= nil, "攻击-11 拼好了")
  cli(function() AM.pose(M, R.CFrame.new(0, 50, 0), { gear = 1, thr = 0 }, 0) end)
end
do   -- 机载弹
  local WM = R.require(RS.WeaponModels)
  T.runUntil(function() return C.artState().sto_stores == "好了" end, 30)
  local n = 0
  for _ in pairs(R.require(RS.StoreMeta)) do n = n + 1 end
  local ok = 0
  for id in pairs(R.require(RS.StoreMeta)) do if WM.impStore(id) then ok = ok + 1 end end
  check(ok >= 50, string.format("机载弹：%d 种里 %d 种有真模型（%s）", n, ok, tostring(C.artState().sto_stores)))
end
print("④ 已经摆出来的车自己换上")
do
  local st = C.artState()
  T.act("testDrive", "ru_t72b3")
  local P = G.P[me]
  T.runUntil(function() return P.vehicle ~= nil and P.vehicle.testDrive end, 240)
  if P.vehicle then
    check(T.runUntil(function()
      for _, v in pairs(C.views or {}) do if v.kind == "veh" and v.M and v.M.imported == "t72b3" then return true end end
      return false
    end, 20) or C.views == nil, "试驾的 T-72B3 是真模型")
  end
end
print("⑤ 报错")
local errs = {}
for _, e in ipairs(R.errors or {}) do errs[#errs + 1] = tostring(e) end
check(#errs == 0, "没有报错（" .. #errs .. "）" .. (errs[1] and ("：" .. errs[1]:sub(1, 400)) or ""))
local _, s = C.artState()
print(string.format("  （装了 %d 辆，模拟器里一辆 %.1f 秒）", s.n, s.t / math.max(s.n, 1)))
print(T.fails == 0 and "全部通过" or (T.fails .. " 项不对"))
TEST_CODE = T.fails == 0 and 0 or 1

-- 阿哈加尔第三版的客户端（模拟器）：python3 tools/mock/run.py tools/mock/hoggarclient.lua [noimp=1 不假装导入]
--   假装导入过 models/terrain/dune_arrakis.glb（沙丘地块的光滑网格）、models/rocks/rocks.glb（大石头），开服、进一个玩家、点坦克试驾：
--   ① 远处地形：DuneTiles 用上了，三档各铺多少块、位置都对；HoggarFar 一圈圈的楔形一块不拼，只剩最外面封口的平板
--   ② 大石头：BigRocks 交战区和界外一圈的石头都摆上了（一块不少），近的用近档、远的用远档；交战区外远处的岩体按大小收（12-06）
--   ③ 仙人掌 / 枯树：身边的画出来了（零件拼的），服务器说哪棵倒了本机跟着倒
--   ④ 没有报错
--   noimp=1：两样都没导入——DuneTiles、BigRocks 都不画（服务器摆圆球），HoggarFar 照旧用楔形拼
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check
local V3 = R.Vector3.new
local NOIMP = TEST_ARGS:match("noimp=1") ~= nil
local KEY = "de_leo2a6"

T.mapName = "hoggar"
T.wtMode = true
T.matchMode = true
T.farMesh = true
R.workspace:SetAttribute("FarMeshCfg", "7,6,10")
if not NOIMP then
  local RSx = R.services.ReplicatedStorage
  T.preBoot = function()
    local RM = R.require(RSx:FindFirstChild("RockMeta"))
    local m = R.Instance.new("Model")
    m.Name = "rocks"
    for _, d in pairs(RM) do
      for tag, L in pairs(d.lods) do
        local p = R.Instance.new("MeshPart")
        p.Name = "P_" .. d.key .. "__" .. tag
        p.Size = V3(L.s[1], L.s[2], L.s[3]) * 0.28
        p.Parent = m
      end
    end
    m.Parent = R.workspace
    local META = R.require(RSx:FindFirstChild("ImportedDune"))
    local dm = R.Instance.new("Model")
    dm.Name = "dune_arrakis"
    for set, tag in pairs({ HI = "H", LO = "L", XL = "X" }) do
      for pi = 0, META.PN - 1 do
        for pk = 0, META.PN - 1 do
          local mm = META[set][pi * META.PN + pk]
          local p = R.Instance.new("MeshPart")
          p.Name = "P_dune__" .. tag .. "_" .. pi .. "_" .. pk
          p.Size = V3(META.PS, mm[2], META.PS) * 0.28
          p.Parent = dm
        end
      end
    end
    dm.Parent = R.workspace
  end
end
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 1200)
T.runUntil(function() return G.battleRange ~= nil end, 60)
local Map = G.Map
local RS = R.services.ReplicatedStorage
local imp = RS:FindFirstChild("Imported")
if not NOIMP then
  local d = imp and imp:FindFirstChild("Terrain") and imp.Terrain:FindFirstChild("dune")
  check(d ~= nil and #d:GetChildren() == 363 and d:GetAttribute("N") == 363, "服务器把地形网格收进 Imported.Terrain.dune（" .. tostring(d and #d:GetChildren()) .. " 块，记了 N）")
  local rk = imp and imp:FindFirstChild("Rocks")
  check(rk ~= nil and #rk:GetChildren() == 7, "石头收进 Imported.Rocks（" .. tostring(rk and #rk:GetChildren()) .. " 种）")
end

local me = T.join("P1", 9931, true)
T.runUntil(function() return G.round ~= nil and G.P[me] ~= nil and G.P[me].data ~= nil end, 30)
local P = G.P[me]
local C = T.C
T.leaveMenu()
R.run(1)
T.act("testDrive", KEY)
local okIn = T.runUntil(function() return P.vehicle ~= nil and P.vehicle.testDrive end, 240)
check(okIn, "坐进试驾的坦克")
R.run(6)
local cam = R.workspace.CurrentCamera
local cp = cam.CFrame.Position
print(string.format("   镜头在 (%.0f, %.0f, %.0f)，脚下地面 %.0f", cp.X, cp.Y, cp.Z, Map.height(cp.X, cp.Z)))

print("① 远处地形")
local dt = C.duneTiles
local fs = C.hoggarFarStats and C.hoggarFarStats() or {}
if NOIMP then
  check(dt ~= nil and dt.on == false, "没导入：DuneTiles 不画（" .. tostring(dt and dt.why) .. "）")
  check((fs.cells or 0) > 200, "HoggarFar 照旧用楔形拼（" .. tostring(fs.cells) .. " 格）")
else
  T.runUntil(function() return dt and dt.on and dt.center and dt.queue == 0 end, 30)
  local n = { HI = 0, LO = 0, XL = 0 }
  local bad = 0
  local META = R.require(RS:FindFirstChild("ImportedDune"))
  local DT = Map.HT.DUNE
  local CORE = Map.HT.CORE
  for _, c in pairs(dt.cells) do
    if c.part then
      n[c.set] = n[c.set] + 1
      local m = META[c.set][((c.i + DT.OPX) % META.PN) * META.PN + ((c.k + DT.OPZ) % META.PN)]
      local inCore = (c.i * META.PS >= CORE.x0) and ((c.i + 1) * META.PS <= CORE.x1) and (c.k * META.PS >= CORE.z0) and ((c.k + 1) * META.PS <= CORE.z1)
      local pos = c.part.CFrame.Position
      local wantY = Map.HT.DUNE_BASE + m[1] - (inCore and 5 or 0)
      if math.abs(pos.X - (c.i + 0.5) * META.PS) > 0.5 or math.abs(pos.Z - (c.k + 0.5) * META.PS) > 0.5 or math.abs(pos.Y - wantY) > 0.01
        or math.abs(c.part.Size.X - META.PS) > 0.5 or math.abs(c.part.Size.Y - m[2]) > 0.5 or c.part.CanCollide or c.part.CanQuery then bad = bad + 1 end
    end
  end
  check(dt.on and n.HI == 121 and n.LO == 720 and n.XL == 4488, string.format("DuneTiles 用上了：H %d 块、L %d 块、X %d 块（该 121 / 720 / 4488）", n.HI, n.LO, n.XL))
  check(bad == 0, "每块的位置、大小都对（体素那一块里沉 5 格），不挡人、不挡射线（不对的 " .. bad .. " 块）")
  T.runUntil(function() return (C.hoggarFarStats().cells or 0) == 0 and C.hoggarFarStats().queue == 0 end, 30)
  fs = C.hoggarFarStats()
  check((fs.cells or 0) == 0 and (fs.far or 0) > 300, string.format("HoggarFar：一圈圈的楔形一块不拼（%s 格），只剩最外面封口的平板（%s 块）", tostring(fs.cells), tostring(fs.far)))
  R.run(4)
  fs = C.hoggarFarStats()
  -- 零件 = 远场的平板 + 地平线那一圈幕 + 池子里留的（楔形最多 400 块；12-01 夜起远场铺到 44 格、多了幕，原来查的是总数 < 3000）
  local spare = (fs.parts or 0) - (fs.far or 0) - (fs.rim or 0)
  check(spare < 1200, string.format("池子里闲着的楔形零件收掉了（零件 %s 块 = 平板 %s + 幕 %s + 闲着的 %d；池子里 %s）",
    tostring(fs.parts), tostring(fs.far), tostring(fs.rim), spare, tostring(fs.free)))
end

print("② 大石头")
local br = C.bigRocks
if NOIMP then
  check(br ~= nil and br.on == false, "没导入：BigRocks 不画（" .. tostring(br and br.why) .. "）")
else
  -- 12-06：交战区和界外 2600 格以内的（q.col）一直画着、一块不少；交战区外远处的岩体按大小收（占地半径 × 450 格，2400～42000，一成滞回）
  local nCol = 0
  for _, q in ipairs(Map.ROCKS) do if q.col then nCol = nCol + 1 end end
  T.runUntil(function() return br and br.on and br.n >= nCol and br.queue == 0 end, 30)
  R.run(1)
  local camP = nil
  R.as("client", function() camP = R.workspace.CurrentCamera.CFrame.Position end)
  local miss, farOn, farBad = 0, 0, 0
  for _, q in ipairs(Map.ROCKS) do
    local on = br.has and br.has(q.id)
    if q.col then
      if not on then miss = miss + 1 end
    elseif on then
      farOn = farOn + 1
      local d = (V3(q.x, q.gy, q.z) - camP).Magnitude - q.r
      if d > math.max(2400, math.min(42000, q.r * 450)) * 1.1 + 60 then farBad = farBad + 1 end
    end
  end
  check(br.on and miss == 0, string.format("交战区和界外一圈的石头都摆上了（%d 块，少了 %d；一共 %d 块石头）", nCol, miss, #Map.ROCKS))
  check(farBad == 0, string.format("远处的岩体按大小收：画着的 %d 块都在收起的距离以内（超了的 %d）", farOn, farBad))
  check(br.lods.H + br.lods.M + br.lods.L == br.n and br.lods.L > br.lods.H, string.format("近的近档、远的远档（H %d、M %d、L %d）", br.lods.H, br.lods.M, br.lods.L))
  local f = R.workspace:FindFirstChild("BigRocks")
  local nP, bad = 0, 0
  for _, p in ipairs(f and f:GetChildren() or {}) do
    nP = nP + 1
    if p.CanCollide or p.CanQuery then bad = bad + 1 end
  end
  check(nP == br.n and bad == 0, "每块一个零件，不挡人、不挡射线（" .. nP .. " 块）")
  -- 离镜头最近的那块：700 格以内的用近档
  local best, bd = nil, 1e9
  for _, q in ipairs(Map.ROCKS) do
    local d = (V3(q.x, q.gy, q.z) - cp).Magnitude - q.r
    if d < bd then best, bd = q, d end
  end
  print(string.format("   离镜头最近的石头 %s（%.0f 格）", best.k, bd))
end

print("③ 仙人掌、枯树")
local ss = C.sceneryStats or {}
local near = Map.treesNear(cp.X, cp.Z, 600)
print(string.format("   镜头 600 格以内 %d 棵；景物：%s", #near, (function() local t = {} for k, v in pairs(ss) do if type(v) == "number" then table.insert(t, k .. " " .. v) end end table.sort(t) return table.concat(t, "、") end)()))
local sf = R.workspace:FindFirstChild("Scenery")
local cyl, ball = 0, 0
for _, p in ipairs(sf and sf:GetChildren() or {}) do
  if p.CFrame.Position.Y > -5000 then
    if p.Shape == R.Enum.PartType.Cylinder then cyl = cyl + 1 elseif p.Shape == R.Enum.PartType.Ball then ball = ball + 1 end
  end
end
check(#near == 0 or cyl > 0, string.format("身边的仙人掌 / 枯树画出来了（圆柱 %d 块、球 %d 块）", cyl, ball))
if #near > 0 then
  local t1 = near[1]
  G.treeFell(t1, 0, 1, "test")
  R.run(1)
  local down = C.treeDownList and C.treeDownList() or {}
  check(down[t1.id] ~= nil, "服务器说倒了一棵：本机跟着倒（" .. tostring(t1.k) .. "）")
end

-- dump=<文件>：镜头、车、本机画的石头（哪一种、哪一档、在哪）、仙人掌 / 枯树的每块零件——tools/mock/groundview_render.py 画成图（地面上看过去的样子）
local DUMP = TEST_ARGS:match("dump=(%S+)")
if DUMP then
  local f = assert(io.open(DUMP, "w"))
  local cf = cam.CFrame
  local lv = cf.LookVector
  f:write(string.format("cam %.2f %.2f %.2f %.4f %.4f %.4f\n", cp.X, cp.Y, cp.Z, lv.X, lv.Y, lv.Z))
  local e = P.vehicle
  if e and e.root then
    local c = { e.root.CFrame:GetComponents() }
    f:write("veh " .. table.concat(c, " ") .. string.format(" %.2f %.2f %.2f\n", e.root.Size.X, e.root.Size.Y, e.root.Size.Z))
  end
  if br and br.on then
    local tagOf = {}
    -- BigRocks 自己记着每块用的哪一档：照镜头的距离算一遍（同它的规则，不带滞回）
    for _, q in ipairs(Map.ROCKS) do
      local d = (V3(q.x, q.gy, q.z) - cp).Magnitude - q.r
      f:write(string.format("rock %s %s %.2f %.2f %.2f %.4f %.3f\n", q.k, (d < 700) and "H" or ((d < 2600) and "M" or "L"), q.x, q.y, q.z, q.yaw, q.s))
    end
  end
  for _, p in ipairs(sf and sf:GetChildren() or {}) do
    if p.CFrame.Position.Y > -5000 then
      local c = { p.CFrame:GetComponents() }
      local shape = (p.Shape == R.Enum.PartType.Cylinder) and "cyl" or ((p.Shape == R.Enum.PartType.Ball) and "ball" or "box")
      f:write("sc " .. shape .. " " .. table.concat(c, " ") .. string.format(" %.3f %.3f %.3f %.3f %.3f %.3f\n", p.Size.X, p.Size.Y, p.Size.Z, p.Color.R, p.Color.G, p.Color.B))
    end
  end
  f:close()
  print("   写了 " .. DUMP)
end

print("④ 报错")
local errs = R.errors or {}
check(#errs == 0, "没有报错（" .. #errs .. "）" .. (errs[1] and ("：" .. tostring(errs[1]):sub(1, 600)) or ""))
if T.fails > 0 then TEST_CODE = 1 end
print(T.fails == 0 and "全部通过" or ("不对 " .. T.fails .. " 条"))

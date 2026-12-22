-- 远处地形预览（不开服，十几秒）：python3 tools/mock/run.py tools/mock/farview.lua x=0 z=15477 agl=1200 [y=<绝对高度>] [yaw=0] [pitch=-12]
--     [busy=1 体素还没写（没烘焙）] [stream=1] [steps=40] [fly=<格/秒>,<秒>：先朝机头飞这么久再停下看] [out=<文件>] [cfg=圈数,半边格数]
--   只载地形函数（HoggarTerrain）和客户端的 HoggarFar，按给的镜头把一圈圈楔形零件拼出来，把每块零件（CFrame、大小、颜色）写到 out
--   （默认 scratchpad 里的 farview.txt），再用 tools/mock/farview_render.py（Blender）画成图——看得见断层、窟窿、远处铺没铺到天边。
--   用户 12-01 截图：试驾的飞机脚下地形一层层错开、露着蓝缝，远处一片蓝；「在1600米 能够看到全部的景象」
--   同时在这里量：圈和圈的接缝上两边差多高（最大 / 平均）、有没有窟窿（该有格子的地方没有）
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
dofile(MOCK_DIR .. "/load.lua")(R, SRC_DIR)
local V3, CF = R.Vector3.new, R.CFrame
local RS = R.services.ReplicatedStorage
local function arg(k, d) local v = (" " .. TEST_ARGS):match("%s" .. k .. "=([%-%d%.]+)") return v and tonumber(v) or d end
local OUT = TEST_ARGS:match("out=(%S+)") or (os.getenv("FARVIEW_OUT") or "/tmp/farview.txt")
local CFG = TEST_ARGS:match("cfg=(%d+,%d+)")
local BUSY = TEST_ARGS:match("busy=1") ~= nil
local STREAM = TEST_ARGS:match("stream=1") ~= nil
local STEPS = arg("steps", 60)

local Map = R.require(RS:FindFirstChild("Map"))
Map.use("hoggar")
local HT = Map.HT
local SPS = R.services.StarterPlayer:FindFirstChild("StarterPlayerScripts")
local Client = SPS:FindFirstChild("Client")
local HF = R.require(Client:FindFirstChild("HoggarFar"))
if CFG then R.workspace:SetAttribute("FarMeshCfg", CFG) end
if BUSY then R.workspace:SetAttribute("TerrainBusy", true) end
-- 太阳（明暗修匀按它；同 farview_render.py：仰角 sunel、方位 sunaz，默认 52° / 215°）、环境光比直射 shadea（预览里 Blender 那套光大约 0.47）
do
  local el, az = math.rad(arg("sunel", 52)), math.rad(arg("sunaz", 215))
  R.workspace:SetAttribute("FarSunDir", V3(math.cos(el) * math.sin(az), math.sin(el), -math.cos(el) * math.cos(az)))
  local a = TEST_ARGS:match("shadea=([%d%.]+)")
  if a then R.workspace:SetAttribute("FarShadeA", tonumber(a)) end
end

local x, z = arg("x", 0), arg("z", 15477)
local g0 = Map.height(x, z)
local y = arg("y", nil) or (g0 + arg("agl", 1200))
local yaw, pitch = math.rad(arg("yaw", 0)), math.rad(arg("pitch", -12))
local function look(p)
  local dir = V3(-math.sin(yaw) * math.cos(pitch), math.sin(pitch), -math.cos(yaw) * math.cos(pitch))
  return CF.lookAt(p, p + dir)
end
local cam = R.workspace.CurrentCamera
local G = { Map = Map, streaming = STREAM, onMap = function() end, perfK = 1 }
-- tiles=1：假装导入过沙丘地块的网格（models/terrain/dune_arrakis.glb）——零件照导入以后的样子摆进 ReplicatedStorage.Imported.Terrain.dune
--   （tilesrot=<度>：假装导入时整个模型绕竖轴转过这么多度、缩到一半大：DuneTiles 不看导入的位置、朝向、大小，摆出来应该一样）
--   tcfg=H,L,X：三档各铺到镜头外几块（默认照游戏里的 5,14,36）
local TILES = TEST_ARGS:match("tiles=1") ~= nil
if TILES then
  local META = R.require(RS:FindFirstChild("ImportedDune"))
  local imp = R.Instance.new("Folder") imp.Name = "Imported" imp.Parent = RS
  local ter = R.Instance.new("Folder") ter.Name = "Terrain" ter.Parent = imp
  local dune = R.Instance.new("Folder") dune.Name = "dune" dune.Parent = ter
  local rot = CF.Angles(0, math.rad(arg("tilesrot", 0)), 0)
  local sc = (arg("tilesrot", 0) ~= 0) and 0.5 or 1
  local n = 0
  local function put(name, pos, size)
    local p = R.Instance.new("Part")
    p.Name = name
    p.Size = size * sc
    p.CFrame = CF.new(rot * (pos * sc)) * rot
    p.Parent = dune
    n = n + 1
  end
  for set, tag in pairs({ HI = "H", LO = "L", XL = "X" }) do
    for pi = 0, META.PN - 1 do
      for pk = 0, META.PN - 1 do
        local m = META[set][pi * META.PN + pk]
        put("P_dune__" .. tag .. "_" .. pi .. "_" .. pk, V3((pi + 0.5) * META.PS, m[1], (pk + 0.5) * META.PS), V3(META.PS, m[2], META.PS))
      end
    end
  end
  dune:SetAttribute("N", n)
  local tcfg = TEST_ARGS:match("tcfg=(%d+,%d+,%d+)")
  if tcfg then R.workspace:SetAttribute("DuneTilesCfg", tcfg) end
end
local DTm = nil
R.as("client", function()
  cam.CFrame = look(V3(x, y, z))
  if TILES then
    DTm = R.require(Client:FindFirstChild("DuneTiles"))
    DTm.init(G)
  end
  HF.init(G)
end)
local function stats() return G.hoggarFarStats() end
local function settle(maxSteps)
  for i = 1, maxSteps do
    R.run(0.12, 1 / 30)
    local s = stats()
    local tq = (G.duneTiles and G.duneTiles.queue) or 0
    if s.queue == 0 and s.act <= s.target and i > 12 and tq == 0 and (not TILES or (G.duneTiles and G.duneTiles.on and G.duneTiles.center)) then return i end
  end
  return maxSteps
end
-- 先朝机头飞一段（看飞着的时候圈挪、粗细切换以后的样子）
local flyV, flyT = TEST_ARGS:match("fly=([%d%.]+),([%d%.]+)")
local p = V3(x, y, z)
local n0 = settle(STEPS)
if flyV then
  flyV, flyT = tonumber(flyV), tonumber(flyT)
  local dt = 1 / 30
  local dir = look(p).LookVector
  local hd = V3(dir.X, 0, dir.Z).Unit
  for _ = 1, math.floor(flyT / dt) do
    p = p + hd * (flyV * dt)
    R.as("client", function() cam.CFrame = look(p) end)
    R.step(dt)
  end
end
local s = stats()
print(string.format("镜头 (%.0f, %.0f, %.0f)，脚下地面 %.0f（离地 %.0f）；拼了 %d 步：格子 %d（各圈 %s）+ 远场 %s 块（半边 %s 格，收口到 %s、从 %s 起抬）、零件 %d、排着的 %d、最细第 %d 圈（要 %d）、要收的 %d",
  p.X, p.Y, p.Z, Map.height(p.X, p.Z), p.Y - Map.height(p.X, p.Z), n0, s.cells, table.concat(s.levels, "/"), tostring(s.far), tostring(s.farN),
  s.rimY and string.format("%.0f", s.rimY) or "—", s.r1 and string.format("%.0f", s.r1) or "—", s.parts, s.queue, s.act, s.target, s.dying))

-- 接缝：每一圈（比最细那圈粗的）中间那个洞的四条边上，粗的这圈的面和细的那圈的面在同一点差多高
local CORE = HT.CORE
local function inCore(px, pz) return px > CORE.x0 and px < CORE.x1 and pz > CORE.z0 and pz < CORE.z1 end
local function cellH(lev, px, pz)
  local c = lev.c
  local cell = lev.cells[(math.floor(px / c) + 1048576) * 2097152 + (math.floor(pz / c) + 1048576)]
  if not (cell and cell.built) then return nil end
  if lev.far then   -- 远场：一格一块斜板
    local pl = cell.pl
    if not pl then return nil end
    return pl[1] + pl[2] * (px - (cell.i + 0.5) * c) + pl[3] * (pz - (cell.k + 0.5) * c)
  end
  if not cell.h then return nil end
  local u, v = (px - cell.i * c) / c, (pz - cell.k * c) / c
  local h = cell.h
  if cell.d == 0 then
    if u >= v then return h[1] + u * (h[2] - h[1]) + v * (h[4] - h[2]) end
    return h[1] + v * (h[3] - h[1]) + u * (h[4] - h[3])
  end
  if u + v <= 1 then return h[1] + u * (h[2] - h[1]) + v * (h[3] - h[1]) end
  return h[4] + (1 - u) * (h[3] - h[4]) + (1 - v) * (h[2] - h[4])
end
print("接缝（细的那圈外沿，往里 / 往外各挪 0.01 格量两边的面）：")
local worst = 0
for L = s.act, s.NL do
  local f, cz = G.hoggarFarLevel(L), G.hoggarFarLevel(L + 1)
  if f.ox and cz.ox then
    local c = f.c
    local x0, x1 = (f.ox - f.n) * c, (f.ox + f.n) * c
    local z0, z1 = (f.oz - f.n) * c, (f.oz + f.n) * c
    local n, sum, mx, up, holes, thick = 0, 0, 0, 0, 0, cz.far and 420 or (1 + 0.12 * cz.c)
    local function probe(px, pz, ox2, oz2)
      local e = 0.01
      local hin = cellH(f, px - ox2 * e, pz - oz2 * e)
      local hout = cellH(cz, px + ox2 * e, pz + oz2 * e)
      if not inCore(px, pz) then
        if hin == nil or hout == nil then holes = holes + 1 return end
        local d = hout - hin
        n = n + 1
        sum = sum + math.abs(d)
        if math.abs(d) > mx then mx = math.abs(d) end
        if d > thick or -d > (1 + 0.12 * c) then up = up + 1 end   -- 高的那一边的板厚盖不住：露缝
      end
    end
    local stepS = c / 2
    for q = x0 + stepS / 2, x1, stepS do probe(q, z0, 0, -1) probe(q, z1, 0, 1) end
    for q = z0 + stepS / 2, z1, stepS do probe(x0, q, -1, 0) probe(x1, q, 1, 0) end
    print(string.format("   第 %d 圈（%d 格）↔ %s：量了 %d 处，差最大 %.1f、平均 %.2f 格；板厚盖不住（露缝）%d 处；窟窿 %d 处", L, c,
      cz.far and "远场" or ("第 " .. (L + 1) .. " 圈"), n, mx, n > 0 and sum / n or 0, up, holes))
    worst = math.max(worst, mx)
  end
end

-- 写出每块零件
local folder = R.workspace:FindFirstChild("HoggarFar")
local f = assert(io.open(OUT, "w"))
f:write(string.format("cam %.3f %.3f %.3f %.6f %.6f\n", p.X, p.Y, p.Z, yaw, pitch))
f:write(string.format("core %.1f %.1f %.1f %.1f\n", CORE.x0, CORE.x1, CORE.z0, CORE.z1))
-- 沙丘地块的网格：摆了哪些格、哪一档、沉了多少（渲染那边照同一张高度表把网格建出来）
if G.duneTiles and G.duneTiles.on then
  local cnt, bad = { HI = 0, LO = 0, XL = 0 }, 0
  local META = R.require(RS:FindFirstChild("ImportedDune"))
  local DT = HT.DUNE
  local TURN = R.require(RS:FindFirstChild("ImportTurn")).TURN
  for _, c in pairs(G.duneTiles.cells) do
    if c.part then
      cnt[c.set] = cnt[c.set] + 1
      local m = META[c.set][((c.i + DT.OPX) % META.PN) * META.PN + ((c.k + DT.OPZ) % META.PN)]
      local inCore = (c.i * META.PS >= CORE.x0) and ((c.i + 1) * META.PS <= CORE.x1) and (c.k * META.PS >= CORE.z0) and ((c.k + 1) * META.PS <= CORE.z1)
      local cf = c.part.CFrame
      local sz = c.part.Size
      local sink = HT.DUNE_BASE + m[1] - cf.Position.Y
      f:write(string.format("t %d %d %s %.2f\n", c.i, c.k, c.set, sink))
      -- 位置（体素那一块里沉 5 格）、大小、朝向（只补导入转掉的半圈）
      local okPos = math.abs(cf.Position.X - (c.i + 0.5) * META.PS) < 0.5 and math.abs(cf.Position.Z - (c.k + 0.5) * META.PS) < 0.5
        and math.abs(sink - (inCore and 5 or 0)) < 0.01
      local okSize = math.abs(sz.X - META.PS) < 0.5 and math.abs(sz.Z - META.PS) < 0.5 and math.abs(sz.Y - m[2]) < 0.5
      local okRot = ((cf - cf.Position):Inverse() * TURN).LookVector:Dot(V3(0, 0, -1)) > 0.9999
      -- 网格的顶点就在地形函数上：这一块西北角（网格的角）的高 = 函数在那一点的高
      if not (okPos and okSize and okRot) then bad = bad + 1 end
    end
  end
  print(string.format("沙丘地块的网格：摆了 H %d 块、L %d 块、X %d 块（位置 / 大小 / 朝向不对的 %d 块）；%s", cnt.HI, cnt.LO, cnt.XL, bad, tostring(G.duneTiles.why)))
elseif TILES then
  print("沙丘地块的网格没用上：" .. tostring(G.duneTiles and G.duneTiles.why))
end
local nP = 0
for _, w in ipairs(folder and folder:GetChildren() or {}) do
  local cf = w.CFrame
  if cf.Position.Y > -50000 then
    local sz = w.Size
    local m = w:FindFirstChildOfClass("SpecialMesh")
    local sc = m and m.Scale or V3(1, 1, 1)
    local c = w.Color
    local a = { cf:GetComponents() }
    f:write(((w.ClassName == "WedgePart" or m) and "w" or "b") .. string.format(" %.3f %.3f %.3f %.6f %.6f %.6f %.6f %.6f %.6f %.6f %.6f %.6f %.3f %.3f %.3f %.3f %.3f %.3f\n",
      a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8], a[9], a[10], a[11], a[12], sz.X * sc.X, sz.Y * sc.Y, sz.Z * sc.Z, c.R, c.G, c.B))
    nP = nP + 1
  end
end
f:close()
print(string.format("写了 %d 块零件 → %s", nP, OUT))
local errs = R.errors or {}
if #errs > 0 then print("报错：" .. tostring(errs[1]):sub(1, 600)) end

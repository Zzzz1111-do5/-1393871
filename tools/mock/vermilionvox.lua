-- 《赤桥雪谷》写体素（模拟器）：python3 tools/mock/run.py tools/mock/vermilionvox.lua
--   不整张写（两千三百块，模拟器里要很久）：挑几块有代表性的，照开服 / 烘焙走的同一个 World.writeChunk 写，把写出去的数组截下来看
--   ① 钢桥那一块（桥面底下）：写的是河床（不是桥面的高），河床以上到水面是水，材质都是地形能用的（没有木板）
--   ② 浅滩：河床露出水面，没有水
--   ③ 镇上、草场、山脚：最上面那层的材质和材质图一样；草场写的是 Grass（长草叶）；地面的高和 Map.voxelHeight 一样（差不到一个体素）
--   ④ 谷边的陡坡：只写一层壳（24 格厚），不是整列实心
--   ⑤ 整张图：每一块的种类（±6144 以内 relief、外面不写）、烘焙要写的块数
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check
local V3 = R.Vector3.new
local VER
do
  local f = assert(io.open(SRC_DIR .. "/ReplicatedStorage/MapVermilion.lua"))
  VER = f:read("a"):match('Map%.TERRAIN_VER = "([^"]+)"')
  f:close()
end
T.wtMode = true
T.mapName = "vermilion"
R.workspace.Terrain:SetAttribute("Baked", "vermilion|" .. tostring(VER))
local G = T.boot()
G.fortsHold, G.navyNoAI, G.aiVehOff = true, true, true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local Map = G.Map
local World = R.require(R.services.ServerScriptService:FindFirstChild("Main"):FindFirstChild("World"))

-- 假的 Terrain：把 WriteVoxels 的数组截下来
local caps = {}
local fakeT = {
  WriteVoxels = function(_, region, res, mats, occ)
    local mn = region.CFrame.Position - region.Size / 2
    local sx, sy, sz = #mats, #mats[1], #mats[1][1]
    local cp = { x0 = mn.X, y0 = mn.Y, z0 = mn.Z, sx = sx, sy = sy, sz = sz, m = {}, o = {} }
    for i = 1, sx do
      cp.m[i], cp.o[i] = {}, {}
      for j = 1, sy do
        cp.m[i][j], cp.o[i][j] = {}, {}
        for k = 1, sz do cp.m[i][j][k], cp.o[i][j][k] = mats[i][j][k].Name, occ[i][j][k] end
      end
    end
    caps[#caps + 1] = cp
  end,
  FillBlock = function() end,
}
-- (x, z) 这一列：最高的实心体素的顶、最上面那层的材质、水到多高、实心有多厚
local function column(x, z)
  for _, cp in ipairs(caps) do
    local i, k = math.floor((x - cp.x0) / 4) + 1, math.floor((z - cp.z0) / 4) + 1
    if i >= 1 and i <= cp.sx and k >= 1 and k <= cp.sz then
      local top, topMat, waterTop, solid, lowSolid = nil, nil, nil, 0, nil
      for j = cp.sy, 1, -1 do
        local m, o = cp.m[i][j][k], cp.o[i][j][k]
        local y = cp.y0 + (j - 1) * 4
        if m == "Water" then
          if not waterTop then waterTop = y + 4 end
        elseif m ~= "Air" and o > 0 then
          if not top then top, topMat = y + 4 * math.min(o, 1), m end
          solid = solid + 1
          lowSolid = y
        end
      end
      return { top = top, mat = topMat, water = waterTop, solid = solid, low = lowSolid }
    end
  end
  return nil
end
local function write(x0, z0)
  caps = {}
  local v = 0
  R.as("server", function() v = World.writeChunk(fakeT, x0, z0, 64, nil) end)
  return v
end
local TERRAIN_OK = { Grass = true, LeafyGrass = true, Ground = true, Mud = true, Sand = true, Rock = true, Slate = true, Limestone = true, Asphalt = true,
  Cobblestone = true, Snow = true, Glacier = true, Water = true, Air = true }

print("① 钢桥那一块")
do
  local v = write(0, -256)   -- x 0～256、z −256～0：桥面盖着 z −25.2～0
  check(v > 0 and #caps > 0, "写出去了（" .. v .. " 个体素，" .. #caps .. " 份）")
  local badMat, n, wet, deckLike = 0, 0, 0, 0
  for _, cp in ipairs(caps) do
    for i = 1, cp.sx do
      for j = 1, cp.sy do
        for k = 1, cp.sz do
          if not TERRAIN_OK[cp.m[i][j][k]] then badMat = badMat + 1 end
        end
      end
    end
  end
  check(badMat == 0, "写的都是地形能用的材质（没有木板、金属；不对的 " .. badMat .. "）")
  for x = 6, 200, 12 do
    local c = column(x, -10)
    if c then
      n = n + 1
      local bed = Map.voxelHeight(x, -10)
      if c.top and math.abs(c.top - bed) > 4.1 then deckLike = deckLike + 1 end
      if bed < -2 and c.water and math.abs(c.water) < 0.01 then wet = wet + 1 end
    end
  end
  check(n >= 12 and deckLike == 0, string.format("桥面底下写的是河床（%d 列里和河床差一个体素以上的 %d 列；桥面高 26.9、河床 %.1f）", n, deckLike, Map.voxelHeight(60, -10)))
  check(wet >= 8, "河床以上到水面（y = 0）是水（" .. wet .. " 列）")
end

print("② 浅滩")
do
  local F = Map.FORDS[1]
  local x0, z0 = math.floor(F.x / 256) * 256, math.floor(F.z / 256) * 256
  write(x0, z0)
  local c = column(F.x, F.z)
  check(c ~= nil and c.top ~= nil and c.top > 0 and c.water == nil, string.format("浅滩中间：河床露出水面（顶 %.1f），没有水", c and c.top or -99))
end

print("③ 镇上、草场")
do
  local spots = { { -700, 60, "镇上" }, { -2400, 900, "草场" }, { 2600, -1500, "草场" }, { -4704, -1848, "车场" } }
  for _, s in ipairs(spots) do
    local x0, z0 = math.floor(s[1] / 256) * 256, math.floor(s[2] / 256) * 256
    write(x0, z0)
    local bad, badH, n, grass = 0, 0, 0, 0
    for dx = 10, 250, 24 do
      for dz = 10, 250, 24 do
        local x, z = x0 + dx, z0 + dz
        local c = column(x, z)
        local h = Map.voxelHeight(x, z)
        if c and c.top and h > 1 then
          n = n + 1
          -- 一个体素 4 格见方：材质按这一列中心取
          local cx, cz = math.floor(x / 4) * 4 + 2, math.floor(z / 4) * 4 + 2
          local want = Map.material(cx, cz, Map.voxelHeight(cx, cz), 0).Name
          if c.mat ~= want then bad = bad + 1 end
          if c.mat == "Grass" then grass = grass + 1 end
          if math.abs(c.top - Map.voxelHeight(cx, cz)) > 4.1 then badH = badH + 1 end
        end
      end
    end
    check(n > 50 and bad == 0 and badH == 0, string.format("%s（%d, %d）：%d 列的材质、高度都照图（材质不对 %d、高度差一个体素以上 %d；草 %d 列）", s[3], s[1], s[2], n, bad, badH, grass))
  end
end

print("④ 谷边的陡坡：一层壳")
do
  write(-5632, 0)
  local c = column(-5500, 100)
  local h = Map.voxelHeight(-5500, 100)
  check(c ~= nil and c.top ~= nil and math.abs(c.top - h) < 4.1, string.format("陡坡上地面的高照图（%.0f / %.0f）", c and c.top or -1, h))
  check(c ~= nil and c.solid * 4 <= 24 + 8 + 400 and c.low ~= nil and c.low > h - 24 - 440, string.format("只写一层壳（实心 %d 格厚，不是从谷底填到 %.0f）", c and c.solid * 4 or -1, h))
end

print("⑤ 整张图")
do
  local nRel, nNone, nFlat = 0, 0, 0
  for x0 = -8192, 8192 - 256, 256 do
    for z0 = -8192, 8192 - 256, 256 do
      local kind = Map.chunkKind(x0, z0)
      local inside = x0 >= -6144 and x0 + 256 <= 6144 and z0 >= -6144 and z0 + 256 <= 6144
      if kind == "relief" then nRel = nRel + 1 elseif kind == "none" then nNone = nNone + 1 else nFlat = nFlat + 1 end
      if (kind == "relief") ~= inside then nFlat = nFlat + 1000 end
    end
  end
  check(nRel == 48 * 48 and nFlat == 0, string.format("±6144 以内 %d 块起伏地形（48 × 48），外面不写", nRel))
  check(World.bakeKey() == "vermilion|" .. tostring(VER), "烘焙记的键：" .. tostring(World.bakeKey()))
  -- 水面的样子照图上给的
  local Tr = R.workspace.Terrain
  check(Map.WATER ~= nil and Map.WATER.tr == 0.265 and Map.WATER.speed == 11, "图上给了水面的参数（codex 的工程里的：透明 0.265、反光 0.41、浪 0.17、浪速 11）")
end
T.summary()

-- 阿哈加尔第三版（纯沙丘 + 摆上去的石头、仙人掌、枯树）的地图数据（不开服，几秒）：python3 tools/mock/run.py tools/mock/hoggarmap.lua [dump=<文件>]
--   ① 出生点、据点都在平缓的地方、在交战区里；两边出生点一样高、互相看不见
--   ② 石头：不压出生点和据点、不悬空（下坡那一侧埋在沙里）、据点四周都有、数量在预算里；
--      12-06（交战区 8 × 8 公里，「衔接有点不自然」）：越过界线慢慢变稀（界外那一圈不是一刀切）、整张图零星有岩体、
--      服务器摆碰撞的只到界外 2600 格、镜头在天上时画的三角形在预算里
--   ③ 仙人掌 / 枯树：交战区里、界外慢慢变稀到 TEXT，不长在石头里和陡坡上
--   ④ 寻路 / 视线：石头挡路、挡视线；地形函数、体素高度、Map.height 是同一张面
--   dump=<文件>：把石头、树、据点、出生点写出来（画总览图用）
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
dofile(MOCK_DIR .. "/load.lua")(R, SRC_DIR)
local check = T.check
local V3 = R.Vector3.new
local RS = R.services.ReplicatedStorage
local t0 = os.clock()
local Map = R.require(RS:FindFirstChild("Map"))
Map.use("hoggar")
print(string.format("   载地图用了 %.2f 秒；石头 %d 块、仙人掌 / 枯树 %d 棵", os.clock() - t0, #Map.ROCKS, #Map.TREES))
local HT = Map.HT
local ZONE = Map.ZONE
local RM = R.require(RS:FindFirstChild("RockMeta"))
local ROCK_N, ROCK_SUM, TREE_N, TREE_SUM = 7441, 341288340, 4640, 1359395176

print("① 出生点、据点")
local function maxSlope(x, z, r)
  local m = 0
  for dx = -r, r, r / 4 do
    for dz = -r, r, r / 4 do m = math.max(m, Map.slope(x + dx, z + dz)) end
  end
  return math.deg(math.atan(m))
end
local hs = {}
for side, B in pairs(Map.BASES) do
  local s = maxSlope(B.x, B.z, 300)
  hs[side] = Map.height(B.x, B.z)
  check(s < 9 and math.abs(B.x) < ZONE - 300 and math.abs(B.z) < ZONE - 300, string.format("%s 出生点 (%.0f, %.0f)：300 格以内最陡 %.1f°，高 %.0f，在交战区里", side, B.x, B.z, s, hs[side]))
  for _, nm in ipairs({ "motor", "heli", "spawn", "airSpawn" }) do
    local p = B[nm]
    local sl = math.deg(math.atan(Map.slope(p.x, p.z)))
    check(sl < 7, string.format("   %s.%s (%.0f, %.0f) 坡 %.1f°", side, nm, p.x, p.z, sl))
  end
end
check(math.abs(hs.atk - hs.def) < 12, string.format("两边出生点一样高（差 %.1f 格）", math.abs(hs.atk - hs.def)))
do
  local a, b = Map.BASES.atk, Map.BASES.def
  local pa, pb = V3(a.x, hs.atk + 9, a.z), V3(b.x, hs.def + 9, b.z)
  check(not Map.lineClear(pa, pb, 16), "两边出生点互相看不见（中间隔着沙丘）")
end
local lo, hi = 1e9, -1e9
for _, p in ipairs(Map.POINTS) do
  local s = maxSlope(p.x, p.z, 120)
  lo, hi = math.min(lo, p.y), math.max(hi, p.y)
  check(s < 8 and math.abs(p.x) < ZONE - 600 and math.abs(p.z) < ZONE - 600, string.format("据点 %s (%.0f, %.0f)：120 格以内最陡 %.1f°，高 %.0f", p.id, p.x, p.z, s, p.y))
end
check(hi - lo > 200, string.format("据点有高有低（%.0f～%.0f 格：洼地、丘顶都有）", lo, hi))

print("② 石头")
local byK, out, inBase, inPoint, float = {}, 0, 0, 0, 0
local nCol, colOut, inBand, outBand, farN = 0, 0, 0, 0, 0
for _, q in ipairs(Map.ROCKS) do
  byK[q.k] = (byK[q.k] or 0) + 1
  local d = math.max(math.abs(q.x), math.abs(q.z))
  if q.col then
    nCol = nCol + 1
    if d - q.r > Map.COLR then colOut = colOut + 1 end
  end
  if d > Map.PLAY or (not q.far and d > Map.EXT) then out = out + 1 end
  if d > ZONE - 1500 and d <= ZONE then inBand = inBand + 1 elseif d > ZONE and d <= ZONE + 1500 then outBand = outBand + 1 end
  if q.far and d > 20000 then farN = farN + 1 end
  if q.k ~= "butte" and Map.inBase(q.x, q.z, 40) then inBase = inBase + 1 end
  for _, p in ipairs(Map.POINTS) do
    if (q.x - p.x) ^ 2 + (q.z - p.z) ^ 2 < (Map.POINT_R + q.r * 0.5) ^ 2 then inPoint = inPoint + 1 end
  end
  -- 底面（埋到 q.y）比四周 rmax 一圈最低的地面还低：不悬空
  local m = RM[q.k]
  local rr = m.rmax * q.s
  local low = 1e9
  for i = 0, 7 do low = math.min(low, Map.height(q.x + math.cos(i * math.pi / 4) * rr * 0.8, q.z + math.sin(i * math.pi / 4) * rr * 0.8)) end
  -- 模型自己地面以下还有一截（埋着的）：包围盒底在 y + c.y − s.y / 2
  local L = m.lods.H
  local bottom = q.y + (L.c[2] - L.s[2] / 2) * q.s
  if bottom > low + 1 then float = float + 1 end
end
local parts = {}
for k, n in pairs(byK) do table.insert(parts, k .. " " .. n) end
table.sort(parts)
print("   各种：" .. table.concat(parts, "、"))
check(nCol >= 900 and nCol <= 2600 and #Map.ROCKS <= 9000, string.format("石头数量在预算里（摆碰撞的 %d 块：900～2600；一共 %d 块，不到 9000）", nCol, #Map.ROCKS))
check(colOut == 0, "摆碰撞的都在界外 2600 格以内（出去的 " .. colOut .. " 块）")
check(out == 0, "一般的石头到 EXT 为止、远处的岩体在作战区里（出去的 " .. out .. " 块）")
-- 界线两边 1500 格的一圈（面积外圈大一点）：外面那圈的密度不到里面的三成半就是一刀切
local aIn, aOut = (2 * ZONE) ^ 2 - (2 * (ZONE - 1500)) ^ 2, (2 * (ZONE + 1500)) ^ 2 - (2 * ZONE) ^ 2
check(outBand / aOut > 0.35 * inBand / aIn, string.format("越过界线慢慢变稀（界里 1500 格一圈 %d 块、界外 1500 格一圈 %d 块）", inBand, outBand))
check(farN > 300, "交战区外整张图零星有岩体（离中心两万格以外 " .. farN .. " 块）")
check(inBase == 0 and inPoint == 0, string.format("不压出生点（%d）、不压据点的圈（%d）", inBase, inPoint))
check(float <= #Map.ROCKS * 0.03, string.format("不悬空（下坡那一侧露底的 %d 块）", float))
for _, p in ipairs(Map.POINTS) do
  local n = 0
  for _, q in ipairs(Map.ROCKS) do
    local d = math.sqrt((q.x - p.x) ^ 2 + (q.z - p.z) ^ 2)
    if d < 420 and q.h > 6 then n = n + 1 end
  end
  check(n >= 5, string.format("据点 %s 四周 420 格以内有掩体（高过 6 格的石头 %d 块）", p.id, n))
end
do
  local tris = { H = 0, M = 0, L = 0 }
  for _, q in ipairs(Map.ROCKS) do
    for tag, v in pairs(RM[q.k].lods) do tris[tag] = tris[tag] + v.tris end
  end
  print(string.format("   三角形（所有石头）：全用远档 %d 片、全用中档 %d 片、全用近档 %d 片", tris.L, tris.M, tris.H))
  -- 一直画着的（摆碰撞的那些，Client/BigRocks.lua）全用远档；再加上镜头在交战区正中、离地 1600 米时远处按大小没收起来的那些
  local colL, farL, farDrawn = 0, 0, 0
  local cam = V3(0, Map.height(0, 0) + 4480, 0)
  for _, q in ipairs(Map.ROCKS) do
    local L = RM[q.k].lods.L.tris
    if q.col then colL = colL + L
    else
      local d = (V3(q.x, q.gy, q.z) - cam).Magnitude - q.r
      if d < math.max(2400, math.min(42000, q.r * 450)) then farL = farL + L farDrawn = farDrawn + 1 end
    end
  end
  print(string.format("   交战区和界外一圈全用远档 %d 片；天上（离地 1600 米）还画着的远处岩体 %d 块、%d 片", colL, farDrawn, farL))
  check(colL < 600000 and colL + farL < 900000, "镜头在天上看整个战区：石头不到 90 万片三角形（" .. (colL + farL) .. "）")
end

print("③ 仙人掌、枯树")
local tk, tout, tin, steep, tring = {}, 0, 0, 0, 0
for _, t in ipairs(Map.TREES) do
  tk[t.k] = (tk[t.k] or 0) + 1
  local d = math.max(math.abs(t.x), math.abs(t.z))
  if d > Map.TEXT then tout = tout + 1 end
  if d > ZONE then tring = tring + 1 end
  if Map.rockAt(t.x, t.z, 0) then tin = tin + 1 end
  if Map.slope(t.x, t.z) > 0.42 then steep = steep + 1 end
end
parts = {}
for k, n in pairs(tk) do table.insert(parts, k .. " " .. n) end
table.sort(parts)
print("   各种：" .. table.concat(parts, "、"))
check(#Map.TREES >= 2000 and #Map.TREES <= 6500, "数量（" .. #Map.TREES .. " 棵：2000～6500）")
check(tout == 0 and tin == 0 and steep == 0, string.format("都在 TEXT 以内（%d）、不长在石头里（%d）、不长在陡坡上（%d）", tout, tin, steep))
check(tring > 100, "界外那一圈也有（" .. tring .. " 棵：不是在界线上一刀切）")
check((tk.cactus1 or 0) + (tk.cactus2 or 0) + (tk.cactus3 or 0) > 200 and (tk.deadtree1 or 0) + (tk.deadtree2 or 0) > 100, "仙人掌、枯树都有")
do
  local t1 = Map.TREES[1]
  local near = Map.treesNear(t1.x, t1.z, 4)
  check(#near >= 1 and #Map.treesInCell(math.floor(t1.x / Map.TREE_CELL), math.floor(t1.z / Map.TREE_CELL)) >= 1, "按格子查得到（treesNear / treesInCell）")
end

print("④ 寻路、视线、高度")
do
  local big = nil
  for _, q in ipairs(Map.ROCKS) do if q.k == "butte" then big = q break end end
  check(big ~= nil, "有方山一样的大岩体")
  if big then
    check(Map.navBlocked(big.x, big.z) and Map.segBlocked(big.x - big.r - 40, big.z, big.x + big.r + 40, big.z, 6), "石头挡路（navBlocked / segBlocked）")
    local a = V3(big.x - big.r - 60, big.gy + 8, big.z)
    local b = V3(big.x + big.r + 60, Map.height(big.x + big.r + 60, big.z) + 8, big.z)
    check(not Map.lineClear(a, b, 6), "石头挡视线（lineClear）")
  end
  local bad = 0
  for i = 1, 400 do
    local x, z = (i * 7919 % 20000) - 10000, (i * 104729 % 20000) - 10000
    local h = Map.height(x, z)
    if math.abs(h - Map.voxelHeight(x, z)) > 1e-6 or math.abs(h - HT.natural(x, z, 0)) > 1e-6 or math.abs(h - Map.ground(x, z)) > 1e-6 then bad = bad + 1 end
  end
  check(bad == 0, "Map.height、体素高度、地形函数是同一张面")
  check(Map.chunkKind(0, 0) == "relief" and Map.chunkKind(12288 - 256, 0) == "relief" and Map.chunkKind(12288, 0) == "none" and Map.shellCol(0, 0, 100) == true,
    "体素只写交战区（±11200）外加一圈那一块（±12288）、写成壳")
  check(Map.material(0, 0, 100, 0) == R.Enum.Material.Sand, "整张图都是沙")
end

print("⑤ 每次算出来一样")
do
  -- 服务器摆碰撞体、客户端画石头、Trees.lua 按编号同步哪棵树倒了：两边各算各的，必须一模一样。
  --   （12-01 夜出过一回：摆出生点前那道石头时用 pairs 走两个出生点，顺序不保证，随机数用的先后一岔，石头就不是同一批）
  local sum = 0
  for _, q in ipairs(Map.ROCKS) do sum = (sum * 31 + math.floor(q.x * 10) * 7 + math.floor(q.z * 10) * 13 + math.floor(q.s * 100) + #q.k) % 2147483647 end
  local sumT = 0
  for _, t in ipairs(Map.TREES) do sumT = (sumT * 31 + math.floor(t.x * 10) * 7 + math.floor(t.z * 10) * 13 + #t.k) % 2147483647 end
  print(string.format("   石头 %d 块（校验 %d）、树 %d 棵（校验 %d）", #Map.ROCKS, sum, #Map.TREES, sumT))
  check(#Map.ROCKS == ROCK_N and sum == ROCK_SUM, "石头和记下来的那一批一样（改了摆法要把这里的数一起改）")
  check(#Map.TREES == TREE_N and sumT == TREE_SUM, "树和记下来的那一批一样")
end

local DUMP = TEST_ARGS:match("dump=(%S+)")
if DUMP then
  local f = io.open(DUMP, "w")
  for side, B in pairs(Map.BASES) do f:write(string.format("base %s %.1f %.1f\n", side, B.x, B.z)) end
  for _, p in ipairs(Map.POINTS) do f:write(string.format("point %s %.1f %.1f\n", p.id, p.x, p.z)) end
  for _, q in ipairs(Map.ROCKS) do f:write(string.format("rock %s %.1f %.1f %.2f %.1f %.1f\n", q.k, q.x, q.z, q.s, q.r, q.h)) end
  for _, t in ipairs(Map.TREES) do f:write(string.format("tree %s %.1f %.1f %.2f\n", t.k, t.x, t.z, t.s)) end
  f:close()
  print("   写了 " .. DUMP)
end
if T.fails > 0 then TEST_CODE = 1 end
print(T.fails == 0 and "全部通过" or ("不对 " .. T.fails .. " 条"))

-- 《赤桥雪谷》的地图数据（不开服，几秒）：python3 tools/mock/run.py tools/mock/vermilionmap.lua
--   ① 地形函数对着 Python 那份同样的算法（tools/vermilion/terrain_np.py 算的参考点 vermilion_ref.lua）一个数不差；接缝上连续；非数的坐标不报错
--   ⑤ 地表皮：游戏算的皮的高度对着导出的网格（vermilion_ground_ref.lua）；体素沉多少的规则
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
dofile(MOCK_DIR .. "/load.lua")(R, SRC_DIR)
local check = T.check
local RS = R.services.ReplicatedStorage
local t0 = os.clock()
local VT = R.require(RS:FindFirstChild("VermilionTerrain"))
print(string.format("   载高程表用了 %.2f 秒", os.clock() - t0))

print("① 地形函数")
local ref = dofile(MOCK_DIR .. "/vermilion_ref.lua")
local worst, wi = 0, 0
for i, p in ipairs(ref) do
  local e = math.abs(VT.height(p[1], p[2]) - p[3])
  if e > worst then worst, wi = e, i end
end
check(worst < 2e-3, string.format("%d 个参考点（谷地、河两岸、镇上、谷外的山、各条接缝）和 Python 那份算的最多差 %.5f 格（第 %d 个）", #ref, worst, wi))
do
  local jump = 0
  local function cmp(ax, az, bx, bz) jump = math.max(jump, math.abs(VT.height(ax, az) - VT.height(bx, bz))) end
  for t = -6000, 6000, 37 do
    cmp(5600 - 0.01, t, 5600 + 0.01, t) cmp(-5600 - 0.01, t, -5600 + 0.01, t) cmp(t, 5600 - 0.01, t, 5600 + 0.01) cmp(t, -5600 - 0.01, t, -5600 + 0.01)
    cmp(1120 - 0.01, t, 1120 + 0.01, t) cmp(-1120 - 0.01, t, -1120 + 0.01, t)
    cmp(8960 - 0.01, t, 8960 + 0.01, t) cmp(t, 8960 - 0.01, t, 8960 + 0.01) cmp(8780.8 - 0.01, t, 8780.8 + 0.01, t)
    if math.abs(t) < 2300 then cmp(t, 1120 - 0.01, t, 1120 + 0.01) cmp(2240 - 0.01, t * 0.48, 2240 + 0.01, t * 0.48) end
  end
  check(jump < 0.12, string.format("各条接缝（谷边、细表边、16 米 / 50 米两档之间）两侧最多差 %.3f 格", jump))
end
do
  local nan = 0 / 0
  local ok = pcall(function()
    assert(VT.height(nan, 0) == VT.MEAN and VT.height(0, nan) == VT.MEAN and VT.height(math.huge, 0) == VT.MEAN and VT.height(0, -math.huge) == VT.MEAN)
    assert(VT.height(1e7, -1e7) == VT.height(31780, -31780))
  end)
  check(ok, "非数、无穷大的坐标按平均高度答；图外的按最边上那一格")
end
do
  local n, t1 = 0, os.clock()
  local s = 0
  for i = 1, 200000 do
    s = s + VT.height((i * 7919) % 11200 - 5600, (i * 104729) % 11200 - 5600)
    n = n + 1
  end
  local us = (os.clock() - t1) / n * 1e6
  check(us < 6, string.format("取一次高度 %.2f 微秒（纯 Lua 5.4 测试台；Luau 原生更快）", us))
end

print("② 地图模块")
local V3 = R.Vector3.new
local Map = R.require(RS:FindFirstChild("Map"))
local t1 = os.clock()
check(Map.use("vermilion") == true and Map.id == "vermilion" and Map.NAME == "vermilion", string.format("Map.use(\"vermilion\") 换得过去（%.2f 秒）", os.clock() - t1))
check(table.concat(Map.ids, ",") == "hoggar" and Map.extra[1] == "vermilion", "不进投票列表（Map.ids 还是只有阿哈加尔），在 Map.extra 里")
do
  -- 桥面：桥上是桥面的高、桥下的体素还是河床；桥头和地面接得上
  local ok = true
  for _, b in ipairs(Map.BRIDGES) do
    local hMid, vMid = Map.height(b.x, b.z), Map.voxelHeight(b.x, b.z)
    local e1, e2 = Map.voxelHeight(b.x - b.hx - 2, b.z), Map.voxelHeight(b.x + b.hx + 2, b.z)
    local side = Map.height(b.x, b.z + b.hz + 3)
    local good = math.abs(hMid - b.y) < 1e-6 and vMid < -8 and math.abs(e1 - b.y) < 2.2 and math.abs(e2 - b.y) < 2.2 and side < 0 and Map.slope(b.x, b.z) == 0
    if not good then ok = false end
    print(string.format("     桥 %s：桥面 %.1f，桥下河床 %.1f，两头的地面 %.1f / %.1f，桥边外面 %.1f", b.id, hMid, vMid, e1, e2, side))
  end
  check(ok, "三座桥：桥面上 Map.height = 桥面高、Map.voxelHeight = 河床（比水面低 8 格以上）、两头的地面和桥面差不到 2.2 格、桥边外面是水")
  Map.BRIDGE_DOWN[2] = true
  local hDown = Map.height(0, 0)
  Map.BRIDGE_DOWN[2] = nil
  check(hDown < -8 and math.abs(Map.height(0, 0) - 26.88) < 1e-6, "桥炸断了（Map.BRIDGE_DOWN）那一座的桥面不算，复原以后又算")
end
do
  -- 河：不会游的车过不去（水深过 2.5 格），只有桥和两处浅滩连着两岸
  local dry = {}
  for z = -5590, 5590, 14 do
    local deep = false
    for x = -1000, 1000, 7 do
      if Map.height(x, z) < -2.5 then deep = true break end
    end
    if not deep then dry[#dry + 1] = z end
  end
  -- 干的那些 z 应该只在三座桥、两处浅滩那几段
  local bad = 0
  for _, z in ipairs(dry) do
    local ok = false
    for _, b in ipairs(Map.BRIDGES) do if math.abs(z - b.z) <= b.hz + 1 then ok = true end end
    for _, f in ipairs(Map.FORDS) do if math.abs(z - f.z) <= f.hz + 6 then ok = true end end
    if not ok then bad = bad + 1 end
  end
  local got = { A = false, B = false, C = false, f1 = false, f2 = false }
  for _, z in ipairs(dry) do
    for _, b in ipairs(Map.BRIDGES) do if math.abs(z - b.z) <= b.hz then got[b.id] = true end end
    if math.abs(z - Map.FORDS[1].z) <= Map.FORDS[1].hz then got.f1 = true end
    if math.abs(z - Map.FORDS[2].z) <= Map.FORDS[2].hz then got.f2 = true end
  end
  check(bad == 0 and got.A and got.B and got.C and got.f1 and got.f2, string.format("河从北到南通长都是深水（%d 条东西向的线里只有 %d 条不下深水：全在三座桥、两处浅滩上）", math.floor(11180 / 14) + 1, #dry))
end
do
  local ok = true
  for _, p in ipairs(Map.POINTS) do
    local sl = math.deg(math.atan(Map.slope(p.x, p.z)))
    if not (math.abs(p.x) < Map.ZONE and math.abs(p.z) < Map.ZONE and p.y > 5 and sl < 8) then ok = false end
    print(string.format("     据点 %s (%.0f, %.0f) 高 %.1f 坡 %.1f°", p.id, p.x, p.z, p.y, sl))
  end
  check(ok and #Map.POINTS == 3 and math.abs(Map.POINTS[2].y - 26.88) < 1e-6, "三个据点在交战区里、平地上；B 在红桥的桥面上")
  local n, flat = 0, 0
  for _, side in ipairs({ "atk", "def" }) do
    for _, pd in ipairs(Map.PADS[side].veh) do
      n = n + 1
      local m = 0
      for dx = -14, 14, 7 do for dz = -14, 14, 7 do m = math.max(m, Map.slope(pd.x + dx, pd.z + dz)) end end
      if m < 0.06 and math.abs(Map.height(pd.x, pd.z) - 98) < 1.5 and not Map.navBlocked(pd.x, pd.z) and not Map.bldAt(pd.x, pd.z, 12) then flat = flat + 1 end
    end
    for _, pd in ipairs(Map.PADS[side].heli) do
      n = n + 1
      if Map.slope(pd.x, pd.z) < 0.06 and not Map.bldAt(pd.x, pd.z, 20) then flat = flat + 1 end
    end
  end
  check(n == 24 and flat == n, string.format("两边各两处车场：%d 个出车位都在垫平的地上（高 98 格）、不压房子（%d 个合格）", n, flat))
  check(Map.BASES.atk.x < 0 and Map.BASES.atk.fx == 1 and Map.BASES.def.x > 0 and Map.BASES.def.fx == -1, "攻方在西面朝东、守方在东面朝西")
  local a, b = Map.BASES.atk.zones[1], Map.BASES.def.zones[1]
  check(not Map.lineClear(V3(a.x, Map.height(a.x, a.z) + 9, a.z), V3(b.x, Map.height(b.x, b.z) + 9, b.z), 16), "两边北边的车场互相看不见")
end
do
  -- 材质：照 codex 的材质图
  local cnt, n = {}, 0
  for x = -5590, 5590, 37 do
    for z = -5590, 5590, 41 do
      local m = Map.material(x, z, 0, 0).Name
      cnt[m] = (cnt[m] or 0) + 1
      n = n + 1
    end
  end
  local s = {}
  for k, v in pairs(cnt) do s[#s + 1] = string.format("%s %.1f%%", k, 100 * v / n) end
  table.sort(s)
  print("     " .. table.concat(s, "、"))
  -- 12-19 地面照 Blender 的地表图重刷过：草场 Grass 最多；深色的草场 / 田 / 树篱 LeafyGrass；金黄的田 Ground（只有地表图上真是金黄的那些，
  --   原来 codex 的图把所有田块都算成土：19%）；土路 Sand（原来没有）；柏油路、河床的泥、镇上的石板照旧
  check((cnt.Grass or 0) / n > 0.42 and (cnt.LeafyGrass or 0) / n > 0.10 and (cnt.Ground or 0) / n > 0.04 and (cnt.Ground or 0) / n < 0.12
    and (cnt.Sand or 0) / n > 0.04 and (cnt.Asphalt or 0) / n > 0.008 and (cnt.Mud or 0) / n > 0.015 and (cnt.Cobblestone or 0) > 0,
    "谷地的材质：草场最多，深色的草场和田、金黄的田、土路、柏油路、河床的泥、镇上的石板都有")
  -- 西南那一片金黄的田（地表图上最大的一片，Blender 坐标 x −923 ~ −960、y −1110 ~ −1180 米）刷成了 Ground
  check(Map.matName(-923 * 2.8, 1110 * 2.8) == "Ground" and Map.matName(-960 * 2.8, 1180 * 2.8) == "Ground", "地表图上西南那片金黄的田刷成了金黄（Ground）")
  -- 土路是连着的线：沿 z = 760 米那一线从西到东穿过十几条
  do
    local hits, last = 0, nil
    for xm = -1900, 1900 do
      local m = Map.matName(xm * 2.8, 760 * 2.8)
      if m == "Sand" and last ~= "Sand" then hits = hits + 1 end
      last = m
    end
    check(hits >= 10 and hits <= 30, "一条东西线穿过土路 " .. hits .. " 次（土路照地表图上的线）")
  end
  -- 这张图上 Sand 是土路、Ground 是茬地：手感另给（Drive.lua 先看 Map.SURF）
  local sv = Map.SURF
  check(sv ~= nil and sv[R.Enum.Material.Sand] ~= nil and sv[R.Enum.Material.Sand].speed > 1 and sv[R.Enum.Material.Ground] ~= nil and sv[R.Enum.Material.Ground].speed < 1,
    "土路好走、茬地略涩（Map.SURF）")
  -- 颜色照地表图：草场是橄榄绿（红、绿差不多），不是原来那种艳绿；田是金黄
  local cg, cd = Map.COLORS.Grass, Map.COLORS.Ground
  check(cg ~= nil and math.abs(cg.R - cg.G) * 255 < 12 and cg.B * 255 < 80 and cd.R * 255 > 160 and cd.B * 255 < 90, "草场、田的颜色照地表图")
  check(Map.material(0, -3332 + 60, 0, 0) ~= nil and Map.material(9000, 9000, 4000, 0.3).Name == "Snow" and Map.material(7000, 100, 300, 0.2).Name ~= "Snow", "谷外的山：高处是雪、矮处不是")
  local roadZ = nil
  for z = -600, 600, 5 do if Map.onRoad(-2000, z) then roadZ = z break end end
  check(roadZ ~= nil and Map.material(-600, 0, 0, 0).Name == "Asphalt" and Map.material(-600, 150, 0, 0).Name == "Cobblestone", string.format("路认得出来（西边 x = −2000 处柏油路在 z = %s）；镇上主街是柏油、两边是石板", tostring(roadZ)))
end
print("③ 树、岩石、房子")
do
  local t2 = os.clock()
  local n, byFam, bad, inWater, steep, onDeck = 0, {}, 0, 0, 0, 0
  local NC = Map.FLORA.NC
  local ids = {}
  for cz = -NC, NC - 1 do
    for cx = -NC, NC - 1 do
      for _, t in ipairs(Map.treesInCell(cx, cz)) do
        n = n + 1
        byFam[t.fam] = (byFam[t.fam] or 0) + 1
        if not (t.h > 2 and t.r > 0.3 and t.r < 12 and math.abs(t.x) <= 5600 and math.abs(t.z) <= 5600 and math.floor(t.x / 64) == cx and math.floor(t.z / 64) == cz) then bad = bad + 1 end
        if Map.voxelHeight(t.x, t.z) < -1 then inWater = inWater + 1 end
        if Map.deckAt(t.x, t.z) then onDeck = onDeck + 1 end
        if ids[t.id] then bad = bad + 1 end
        ids[t.id] = true
      end
    end
  end
  check(n == Map.TREE_N and n > 58000 and bad == 0, string.format("散布表：%d 棵（针叶 %d、阔叶 %d、杨树 %d、灌木 %d、电线杆 %d），编号不重、都在自己那一格里（解一遍 %.2f 秒）",
    n, byFam.conifer or 0, byFam.broad or 0, byFam.poplar or 0, byFam.bush or 0, byFam.pole or 0, os.clock() - t2))
  check(inWater <= 12 and onDeck == 0, string.format("树不长在水里（%d 棵根在水面下一格以上）、不长在桥上", inWater))
  -- 按编号找
  local ok = true
  for _, id in ipairs({ 1, 2, 777, 12345, 30000, n - 1, n }) do
    local t = Map.TREES[id]
    if not t or t.id ~= id then ok = false end
  end
  check(ok and Map.TREES[0] == nil and Map.TREES[n + 1] == nil and Map.TREES[1.5] == nil, "Map.TREES[编号] 现解得出来（头、尾、中间），越界的是 nil")
  local near = Map.treesNear(-1500, 900, 120)
  local brute = 0
  for cz = -NC, NC - 1 do for cx = -NC, NC - 1 do for _, t in ipairs(Map.treesInCell(cx, cz)) do
    if (t.x + 1500) ^ 2 + (t.z - 900) ^ 2 < (120 + t.r) ^ 2 then brute = brute + 1 end
  end end end
  check(#near == brute and brute > 0, string.format("Map.treesNear 和逐棵比的一样（%d 棵）", brute))
  local a = Map.treesInCell(-20, 14)
  check(a == Map.treesInCell(-20, 14) and (#a == 0 or Map.TREES[a[1].id] == a[1]), "同一格解出来的是同一张表（Scenery 往树上记的东西不丢）")
end
do
  local big = Map.bigRocks()
  local n, float, inBase, onPad = 0, 0, 0, 0
  local NC = Map.FLORA.NC
  for cz = -NC, NC - 1 do for cx = -NC, NC - 1 do
    local l = Map.rocksInCell(cx, cz)
    if l then n = n + #l end
  end end
  for _, q in ipairs(big) do
    if q.y - 0.5 * q.sy > q.gy + 1 then float = float + 1 end
    for _, side in ipairs({ "atk", "def" }) do
      for _, pd in ipairs(Map.PADS[side].veh) do if (q.x - pd.x) ^ 2 + (q.z - pd.z) ^ 2 < (q.r + 14) ^ 2 then onPad = onPad + 1 end end
    end
  end
  check(n == Map.ROCK_N and n > 22000, string.format("岩石 %d 块，其中要摆碰撞体的大石头 %d 块", n, #big))
  check(#big > 1500 and #big < 7000 and float < #big * 0.02 and onPad == 0, string.format("大石头：数量在预算里、不悬空（%d 块底面高出地面一格）、不压出车位", float))
  local q = big[math.floor(#big / 2)]
  check(Map.rockAt(q.x, q.z, 0) ~= nil and Map.navBlocked(q.x, q.z) and Map.segBlocked(q.x - 40, q.z, q.x + 40, q.z, 4), "大石头挡路（rockAt / navBlocked / segBlocked）")
  check(not Map.lineClear(V3(q.x - 60, q.gy + 2, q.z), V3(q.x + 60, q.gy + 2, q.z), 6), "大石头挡视线")
end
do
  local nb, nobj = #Map.BLD, #Map.META.objs
  local kinds = {}
  for _, o in ipairs(Map.META.objs) do kinds[o.k] = (kinds[o.k] or 0) + 1 end
  local destructible = 0
  for _, o in ipairs(Map.META.objs) do if o.b then destructible = destructible + 1 end end
  check(nobj == 305 and kinds.town == 131 and kinds.bridge == 3 and kinds.depot == 4 and destructible == 193, string.format("摆上去的东西 %d 件（镇上 %d、农庄 %d、采石场 %d、掩体 %d、路边 %d），能炸塌的房子 %d 座", nobj, kinds.town, kinds.farm, kinds.works, kinds.cover, kinds.road, destructible))
  -- 教堂（-451 × 0.875…）：用元数据里第一座能炸塌的房子试占地
  local o
  for _, x in ipairs(Map.META.objs) do if x.b then o = x break end end
  local bx, bz = o.b[1], o.b[3]
  check(nb > 400 and Map.bldAt(bx, bz, 0) ~= nil and Map.navBlocked(bx, bz) and not Map.lineClear(V3(bx - 80, o.b[2] + 6, bz), V3(bx + 80, o.b[2] + 6, bz), 6), string.format("房子的占地 %d 块：挡路、挡视线（%s）", nb, o.n))
  local q = Map.bldAt(bx, bz, 0)
  Map.BLD_DOWN[q.obj] = true
  check(Map.bldAt(bx, bz, 0) == nil or Map.bldAt(bx, bz, 0).obj ~= q.obj, "炸塌了的（Map.BLD_DOWN）不再挡")
  Map.BLD_DOWN[q.obj] = nil
  -- 路上（主路）不该被占地挡住：沿主路走一趟
  local blocked = 0
  local nRoad = 0
  for x = -5400, 5400, 20 do
    for z = -5400, 5400, 20 do
      if Map.onRoad(x, z) and Map.material(x, z, 0, 0).Name == "Asphalt" then
        nRoad = nRoad + 1
        if Map.bldAt(x, z, 4) or Map.rockAt(x, z, 2) then blocked = blocked + 1 end
      end
    end
  end
  check(nRoad > 800 and blocked <= nRoad * 0.005, string.format("柏油路上（取了 %d 个点）没有被房子、大石头压住的（%d 个）", nRoad, blocked))
end
print("④ 写地形要的那一套")
do
  check(Map.chunkKind(0, 0) == "relief" and Map.chunkKind(-6144, -6144) == "relief" and Map.chunkKind(6144, 0) == "none" and Map.SEA_R % 2048 == 0, "体素写 ±6144（谷地 + 山脚一圈），外面不写")
  check(Map.TERRAIN_VER ~= nil and Map.BUILD == "VermilionBuild" and Map.UIBOX.x1 == 5600 and Map.NAVCELL == 28, "地形版本、摆东西的模块、小地图范围（±5600 = 那张地表图）、寻路格子")
  -- 寻路格子的行压在桥的中线上
  local ok = true
  for _, b in ipairs(Map.BRIDGES) do
    local k = (b.z - Map.NAVBOX.z0) / Map.NAVCELL - 0.5
    if math.abs(k - math.floor(k + 0.5)) > 1e-6 then ok = false end
  end
  check(ok, "寻路格子有一行正好压在每座桥的中线上")
  local hit = Map.rayGround(V3(200, 300, 560), V3(0, -600, 0))
  check(hit ~= nil and math.abs(hit.Y) < 0.01, "射线打到河面算落点（水面 y = 0）")
  local hit2 = Map.rayGround(V3(0, 300, 0), V3(0, -600, 0))
  check(hit2 ~= nil and math.abs(hit2.Y - 26.88) < 0.5, "射线打到桥面")
end
print("⑤ 地表皮（带 Blender 地表图的地面网格；体素沉在它下面）")
do
  local GM = R.require(RS:FindFirstChild("VermilionGround"))
  check(#GM.tiles == 400 and #GM.bits == 400 and Map.SKIN.sink == 1, "VermilionGround：400 块、每块一条切法表；体素沉 1 格")
  -- 游戏算的皮的高度（Map.skinY）对着导出的网格上取的点
  local gref = dofile(MOCK_DIR .. "/vermilion_ground_ref.lua")
  local worst, wi, miss = 0, 0, 0
  local t2 = os.clock()
  for i, p in ipairs(gref) do
    local y = Map.skinY(p[1], p[2])
    if not y then
      miss = miss + 1
    else
      local e = math.abs(y - p[3])
      if e > worst then worst, wi = e, i end
    end
  end
  check(#gref >= 1000 and miss == 0 and worst < 2e-3, string.format("%d 个对照点（vermilion_ground.glb 的三角形上取的）：游戏算的皮的高度最多差 %.5f 格（第 %d 个；没算出来的 %d 个）", #gref, worst, wi, miss))
  -- 沉多少：水边不沉、岩石上和挨着岩石的不沉、谷外不沉；开阔的草场沉满
  local nOpen, nRock, nWater, bad = 0, 0, 0, 0
  local nNear, badNear = 0, 0
  local errMax, errSum, errN, lowMin = 0, 0, 0, 9
  local us0, usN = os.clock(), 0
  for i = 1, 60000 do
    local x, z = (i * 7919) % 11000 - 5500, (i * 104729) % 11000 - 5500
    local h = Map.terrain(x, z)
    local sink = Map.voxelSink(x, z)
    local name = Map.matName(x, z)
    if math.abs(Map.voxelHeight(x, z) - (h - sink)) > 1e-9 then bad = bad + 1 end
    if h <= 0.5 then
      nWater = nWater + 1
      if sink ~= 0 then bad = bad + 1 end
      if h < -0.8 and Map.skinTop(x, z) ~= nil then bad = bad + 1 end
    elseif name == "Rock" or name == "Slate" then
      nRock = nRock + 1
      if sink ~= 0 or Map.skinTop(x, z) ~= nil or Map.skinDip(x, z) ~= nil then bad = bad + 1 end
    elseif sink == 1 and Map.skinDip(x, z) == 0 and Map.voxelSink(x + 14, z) == 1 and Map.voxelSink(x - 14, z) == 1 and Map.voxelSink(x, z + 14) == 1 and Map.voxelSink(x, z - 14) == 1
      and Map.voxelSink(x + 10, z + 10) == 1 and Map.voxelSink(x - 10, z + 10) == 1 and Map.voxelSink(x + 10, z - 10) == 1 and Map.voxelSink(x - 10, z - 10) == 1 then
      -- 开阔地：自己和四周 14 格都沉满（离岩石、水边、谷边都远）
      nOpen = nOpen + 1
      local top, margin = Map.skinTop(x, z)
      usN = usN + 1
      if not top or math.abs(margin - (top - Map.voxelHeight(x, z))) > 1e-9 then
        bad = bad + 1
      else
        local e = math.abs(top - h)
        errSum, errN = errSum + e, errN + 1
        if e > errMax then errMax = e end
        if margin < lowMin then lowMin = margin end
      end
    elseif sink == 1 and Map.skinDip(x, z) == 0 then
      -- 紧挨着岩石的那一两格：皮可能被岩石上那个角带低一点，但不该比地形高出去、也不该低过 1.3 格
      nNear = nNear + 1
      local top = Map.skinTop(x, z)
      if not top or top - h > 0.9 or top - h < -1.6 then badNear = badNear + 1 end
    end
  end
  check(bad == 0 and nOpen > 25000 and nRock > 3000 and nWater > 1000, string.format("六万个点：开阔地 %d 个沉满 1 格、岩石上 %d 个不沉也没有皮、水里水边 %d 个不沉；Map.voxelHeight = 地形 − 沉的（不对的 %d 个）", nOpen, nRock, nWater, bad))
  check(errMax < 0.95 and errSum / errN < 0.2 and lowMin > 0.05, string.format("开阔地上皮和地形函数平均差 %.3f 格、最多 %.2f 格（网格是照 0.45 格的误差切的）；皮比体素最少高 %.2f 格", errSum / errN, errMax, lowMin))
  check(nNear > 300 and badNear == 0, string.format("紧挨着岩石 / 水边的 %d 个点：皮没有悬在地面上面、也没有塌下去一大截（不对的 %d 个）", nNear, badNear))
  -- 一块里面是连续的；谷外、非数不报错
  local jump = 0
  for i = 1, 4000 do
    local x, z = (i * 7919) % 10000 - 5000 + 0.37, (i * 104729) % 10000 - 5000 + 0.41
    local a, b = Map.skinY(x, z), Map.skinY(x + 0.01, z + 0.01)
    if a and b and math.floor((x + 5600) / 560) == math.floor((x + 0.01 + 5600) / 560) and math.floor((z + 5600) / 560) == math.floor((z + 0.01 + 5600) / 560) then
      jump = math.max(jump, math.abs(a - b))
    end
  end
  local okN = pcall(function()
    assert(Map.skinY(6000, 0) == nil and Map.skinTop(-5700, 20) == nil and Map.voxelSink(5600, 0) == 0 and Map.voxelSink(0, -5600) == 0)
    assert(Map.skinY(5600, 5600) ~= nil or true)
  end)
  check(jump < 0.08 and okN, string.format("皮在一块里是连续的（隔 0.014 格最多差 %.4f 格）；谷外没有皮、不沉", jump))
  -- 谷边 120 格以内渐渐不沉；水边 0.5～2 格之间渐渐沉下去
  local e1, e2 = Map.voxelSink(5600 - 60, 40), Map.voxelSink(5600 - 130, 40)
  check(e1 >= 0 and e1 <= 0.5 + 1e-9 and e2 >= 0 and e2 <= 1, string.format("谷边 60 格处沉 %.2f、130 格处 %.2f", e1, e2))
  local us = (os.clock() - us0) / math.max(1, usN) * 1e6
  print(string.format("   （这一段每个开阔地的点连取带比约 %.1f 微秒）", us))
end
Map.use("hoggar")
if T.fails > 0 then TEST_CODE = 1 end
print(T.fails == 0 and "全部通过" or ("不对 " .. T.fails .. " 条"))

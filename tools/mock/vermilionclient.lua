-- 《赤桥雪谷》的客户端（模拟器）：python3 tools/mock/run.py tools/mock/vermilionclient.lua [noimp=1 不假装导入]
--   假装导入过 models/vermilion/ 下的七个文件，开服、进一个玩家，把镜头摆到林子里：
--   ① VermilionView 用上了：树 / 岩石的原型、远景林块（谷里 400 块里近的收起来、远的摆着；谷外的一直摆着）、雪山 437 块；
--      雪山那一圈 HoggarFar 不再拼（G.farTiles）
--   ② 一棵棵画的：近处细的、远一点中等的、再远轮廓；每棵的位置、大小照散布表（宽高各自的倍数）；岩石的位置、大小、朝向
--   ③ 倒树：服务器说哪棵倒了本机跟着倒（转过去）、灌木压扁；自己的车撞上先在本机倒；新一局立回去
--   ④ 桥断了：本机的 Map.BRIDGE_DOWN 跟着；小地图上那一道变红
--   ⑤ 小地图：烘好的 16 张图铺在谷地那一块；Scenery.lua 在这张图上一层都不摆
--   ⑥ 河水声：离河近了在放、位置在水面上；走远、飞高了停
--   ⑦ 没有报错
--   noimp=1：都没导入——树画成圆柱、石头画成方块，只画近处；没有远景块、雪山（HoggarFar 照旧拼）
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check
local V3, CF = R.Vector3.new, R.CFrame.new
local NOIMP = TEST_ARGS:match("noimp=1") ~= nil
local VER
do
  local f = assert(io.open(SRC_DIR .. "/ReplicatedStorage/MapVermilion.lua"))
  VER = f:read("a"):match('Map%.TERRAIN_VER = "([^"]+)"')
  f:close()
end

T.wtMode = true
T.mapName = "vermilion"
R.workspace.Terrain:SetAttribute("Baked", "vermilion|" .. tostring(VER))
T.preBoot = function()
  if NOIMP then return end
  local RSx = R.services.ReplicatedStorage
  local META = R.require(RSx:FindFirstChild("VermilionMeta"))
  local FL = R.require(RSx:FindFirstChild("VermilionFlora"))
  local FM = R.require(RSx:FindFirstChild("VermilionFar"))
  local m = R.Instance.new("Model")
  m.Name = "vermilion"
  local function mp(name, tex)
    local p = R.Instance.new("MeshPart")
    p.Name = name
    p.Size = V3(1, 1, 1)
    if tex then p.TextureID = tex end
    p.Parent = m
  end
  for _, o in ipairs(META.objs) do
    for _, p in ipairs(o.p) do mp("B_vp" .. p[1] .. "__" .. p[2]) end
  end
  for i = 0, #FL.species do
    local sp = FL.species[i]
    if sp then
      mp("N_" .. sp.key .. "__Body")
      if sp.fam ~= "pole" then
        mp("N_" .. sp.key .. "_m__Body")
        mp("N_" .. sp.key .. "_p__Body")
      end
    end
  end
  for i = 0, 7 do mp("N_vprk" .. i .. "__Body") end
  for _, t in ipairs(FL.tiles) do mp("P_vpf__" .. t[1]) end
  for _, t in ipairs(FM.tiles) do mp("P_vpm__" .. t[1]) end
  for i, t in ipairs(R.require(RSx:FindFirstChild("VermilionGround")).tiles) do mp("P_vpg__" .. t[1], "rbxassetid://" .. (9100 + i)) end
  for r = 0, 3 do
    for c = 0, 3 do mp("N_vpsat" .. r .. c .. "__Body", "rbxassetid://" .. (9000 + r * 4 + c)) end
  end
  m.Parent = R.workspace
end
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local RS = R.services.ReplicatedStorage
local me = T.join("P1", 9941, true)
T.runUntil(function() return G.round ~= nil and G.P[me] ~= nil end, 30)
local C = T.C
local Map = C.Map
local FL = R.require(RS:FindFirstChild("VermilionFlora"))
local st = C.vpView
local cam = R.workspace.CurrentCamera

print("① 用上了")
check(st ~= nil and st.on == true, "VermilionView 在这张图上开着")
check(Map.VERMILION == true and Map.id == "vermilion", "客户端的图也是赤桥雪谷")
-- 镜头摆到一片林子里（西北边的山坡脚下），贴着地
local function setCam(x, z, up)
  local y = Map.height(x, z) + (up or 12)
  R.as("client", function() cam.CFrame = CF(x, y, z) end)
  st.camAt = V3(x, y, z)   -- 人还在机库里，镜头每帧被机库的镜头占着：VermilionView 照这个位置画
  return V3(x, y, z)
end
-- 找树多的一格
local bestC, bestN = nil, 0
for cz = -40, 40, 3 do
  for cx = -60, -20, 3 do
    local n = #Map.treesInCell(cx, cz)
    if n > bestN then bestC, bestN = { cx, cz }, n end
  end
end
local cp = setCam((bestC[1] + 0.5) * 64, (bestC[2] + 0.5) * 64, 10)
print(string.format("   镜头在 (%.0f, %.0f, %.0f)：这一格 %d 棵", cp.X, cp.Y, cp.Z, bestN))
R.run(2.5)
T.runUntil(function() return st.mode ~= nil and st.queue == 0 and st.trees > 0 end, 60, 0.1)
R.run(2)
if NOIMP then
  check(st.mode == "prim", "没导入：树用零件拼（" .. tostring(st.mode) .. "）")
  check(st.tiles == 0 and st.far == 0 and st.mount == 0, "没有远景林块、雪山的网格")
  check(C.farTiles == nil, "雪山照旧由 HoggarFar 拼")
else
  check(st.mode == "mesh", "导入了：用原型的网格（" .. tostring(st.mode) .. "）")
  local nOuter, nValley = 0, 0
  for _, t in ipairs(FL.tiles) do if t[2] == 1 then nOuter = nOuter + 1 else nValley = nValley + 1 end end
  check(st.far == nOuter and nOuter > 100, string.format("谷外山坡上的林块一直摆着（%d / %d 块）", st.far, nOuter))
  local FMx = R.require(RS:FindFirstChild("VermilionFar"))
  check(st.mount == #FMx.tiles and st.mount == 437, "雪山 " .. tostring(st.mount) .. " 块都摆上了")
  local ft = C.farTiles
  check(ft ~= nil and ft.on == true, "告诉 HoggarFar：雪山这一圈归网格画（G.farTiles）")
  if ft then
    check(ft.covers(8192, 0, 10240, 2048) == true and ft.covers(-18432, -18432, -16384, -16384) == true, "±18432 以内、体素外面的格：归网格")
    check(ft.covers(0, 0, 2048, 2048) == false and ft.covers(4096, 4096, 6144, 6144) == false, "体素那一块（±6144）里的格：不归它（HoggarFar 照旧垫替身）")
    check(ft.covers(18432, 0, 20480, 2048) == false and ft.covers(16384, 0, 20480, 2048) == false, "±18432 以外 / 骑在边上的格：照旧由 HoggarFar 拼")
  end
  -- 谷里的块：近的收起来、远的摆着
  local tiles = C.vpViewTiles()
  local near, shownFar, shownNear, hasParts = 0, 0, 0, 0
  for _, t in pairs(tiles) do
    if #t.parts > 0 then hasParts = hasParts + 1 end
    if t.near then
      near = near + 1
      if t.shown then shownNear = shownNear + 1 end
    elseif t.shown then shownFar = shownFar + 1 end
  end
  check(near >= 4 and near <= 30, "镜头周围 " .. near .. " 块换成一棵棵画")
  check(shownNear == 0, "近的块的远景网格收起来了（还摆着的 " .. shownNear .. "）")
  check(shownFar == 400 - near, string.format("远的块都摆着远景网格（%d / %d）", shownFar, 400 - near))
  -- 远景块的位置、大小照表
  local f = R.workspace:FindFirstChild("VermilionView")
  local byPos, bad, nForest = {}, 0, 0
  for _, t in ipairs(FL.tiles) do
    local k = string.format("%.0f_%.0f_%.0f", t[5], t[6], t[7])
    byPos[k] = byPos[k] or {}
    table.insert(byPos[k], t)
  end
  for _, p in ipairs(f and f:GetChildren() or {}) do
    if p.Name == "Forest" or p.Name == "ForestFar" then
      local pos = p.Position
      if pos.Y > -8000 then
        nForest = nForest + 1
        local ok = false
        for _, t in ipairs(byPos[string.format("%.0f_%.0f_%.0f", pos.X, pos.Y, pos.Z)] or {}) do
          if math.abs(p.Size.X - t[8]) <= 0.1 and math.abs(p.Size.Y - t[9]) <= 0.1 then ok = true end
        end
        if not ok or p.CanCollide or p.CanQuery then bad = bad + 1 end
      end
    end
  end
  check(bad == 0 and nForest > 400, string.format("摆着的林块位置、大小都照表（%d 块，不对的 %d）", nForest, bad))
  -- 两档：离镜头 2800 格以内的块摆细的那档，更远的摆粗的；一块同时只摆一档
  local nRich, nLight, both, wrong = 0, 0, 0, 0
  for _, t in pairs(tiles) do
    if not t.near and t.shown then
      local onR, onL = 0, 0
      for _, e in ipairs(t.parts) do if e.on then onR = onR + 1 end end
      for _, e in ipairs(t.lparts) do if e.on then onL = onL + 1 end end
      if onR > 0 and onL > 0 then both = both + 1 end
      if onR > 0 then nRich = nRich + 1 elseif onL > 0 then nLight = nLight + 1 end
      local dx = math.max(t.x0 - cp.X, 0, cp.X - t.x1)
      local dz = math.max(t.z0 - cp.Z, 0, cp.Z - t.z1)
      local d = math.sqrt(dx * dx + dz * dz)
      if #t.parts > 0 and #t.lparts > 0 then
        if (d < 2500 and onR == 0) or (d > 3500 and onL == 0) then wrong = wrong + 1 end
      end
    end
  end
  check(nRich >= 20 and nLight >= 100 and both == 0 and wrong == 0, string.format("远景网格分两档：近的 %d 块摆细的、远的 %d 块摆粗的（两档都摆着的 %d、摆错档的 %d）", nRich, nLight, both, wrong))
end

print("② 一棵棵画的")
local SP = FL.species
local function protoOf(it, key)
  local sp = SP[it.sp]
  if key == sp.key then return sp.near elseif key == sp.key .. "_m" then return sp.mid else return sp.far end
end
do
  local cells = C.vpViewCells()
  local lv = { 0, 0, 0 }
  local nT, nR, badPos, badSize, badLvl, bush, checked = 0, 0, 0, 0, 0, 0, 0
  local camP = cp
  for _, c in pairs(cells) do
    for _, it in ipairs(c.trees or {}) do
      if it.vp then
        nT = nT + 1
        local sp = SP[it.sp]
        local d = (V3(c.x, c.y, c.z) - camP).Magnitude
        local lvl = (it.vk == sp.key) and 1 or ((it.vk == sp.key .. "_m") and 2 or 3)
        if it.fam == "bush" then bush = bush + 1
        elseif it.fam ~= "pole" then
          lv[lvl] = lv[lvl] + 1
          -- 档和距离对得上（留一成余量）
          if (lvl == 1 and d > 200 * 1.25) or (lvl == 3 and d < 620 * 0.8) then badLvl = badLvl + 1 end
        end
        if not NOIMP and it.fam ~= "bush" and checked < 4000 then
          checked = checked + 1
          local P = protoOf(it, it.vk)
          -- 位置：树根 + 转过 yaw 的（包围盒中心 × 这一棵的倍数）；大小：原型 × 倍数
          local cy, sy = math.cos(it.yaw), math.sin(it.yaw)
          local ox, oy, oz = P.c[1] * it.fx, P.c[2] * it.fy, P.c[3] * it.fx
          local want = V3(it.x + ox * cy + oz * sy, it.y + oy, it.z - ox * sy + oz * cy)
          if (it.vp.Position - want).Magnitude > 0.05 then badPos = badPos + 1 end
          local s = it.vp.Size
          if math.abs(s.X - P.s[1] * it.fx) > 0.02 or math.abs(s.Y - P.s[2] * it.fy) > 0.02 or math.abs(s.Z - P.s[3] * it.fx) > 0.02 then badSize = badSize + 1 end
        end
      end
    end
    for _, q in ipairs(c.rocks or {}) do
      if q.vp then nR = nR + 1 end
    end
  end
  check(nT == st.trees and nT > 300, string.format("画着 %d 棵树 / 灌木 / 电线杆（记数 %d）、%d 块岩石", nT, st.trees, nR))
  check(lv[1] > 0 and lv[2] > 0 and lv[3] > lv[1], string.format("近处细的 %d 棵、中等 %d 棵、轮廓 %d 棵；灌木 %d 丛", lv[1], lv[2], lv[3], bush))
  check(badLvl == 0, "档和远近对得上（不对的 " .. badLvl .. "）")
  if not NOIMP then
    check(badPos == 0 and badSize == 0 and checked > 200, string.format("每棵的位置、大小照散布表（查了 %d 棵：位置不对 %d、大小不对 %d）", checked, badPos, badSize))
    -- 岩石：大小 = 原型 × 三个方向各自的倍数
    local badR, nr = 0, 0
    for _, c in pairs(cells) do
      for _, q in ipairs(c.rocks or {}) do
        if q.vp then
          nr = nr + 1
          local P = FL.rockProto[q.k]
          local s = q.vp.Size
          if math.abs(s.X - P.s[1] * q.sx / 2.8) > 0.02 or math.abs(s.Y - P.s[2] * q.sy / 2.8) > 0.02 or math.abs(s.Z - P.s[3] * q.sz / 2.8) > 0.02 then badR = badR + 1 end
          if (q.vp.Position - V3(q.x, q.y, q.z)).Magnitude > math.max(q.sx, q.sy, q.sz) * 0.2 + 0.5 then badR = badR + 1 end
        end
      end
    end
    check(nr == st.rocks and badR == 0, string.format("岩石 %d 块：大小、位置照散布表（不对的 %d）", nr, badR))
  end
  -- 不挡人、不挡射线
  local f = R.workspace:FindFirstChild("VermilionView")
  local solid = 0
  for _, p in ipairs(f and f:GetChildren() or {}) do
    if p.CanCollide or p.CanQuery then solid = solid + 1 end
  end
  check(solid == 0, "本机画的东西都不挡人、不挡射线（挡的 " .. solid .. "）")
  -- 镜头升到三千格高：近的块都换回远景网格，一棵棵的收掉
  if not NOIMP then
    setCam(cp.X, cp.Z, 3000)
    R.run(1)
    T.runUntil(function() return st.queue == 0 end, 30, 0.1)
    R.run(1)
    check(st.trees == 0 and st.rocks == 0, string.format("镜头升到高空：一棵棵的都收了（树 %d、石 %d），整个谷是远景块", st.trees, st.rocks))
    local allShown = true
    for _, t in pairs(C.vpViewTiles()) do if not t.shown or t.near then allShown = false end end
    check(allShown, "四百块远景网格都摆着")
    setCam(cp.X, cp.Z, 10)
    R.run(1)
    T.runUntil(function() return st.queue == 0 and st.trees > 0 end, 30, 0.1)
    R.run(2)
  end
end

print("③ 倒树")
do
  local cells = C.vpViewCells()
  local tree, bushI = nil, nil
  for _, c in pairs(cells) do
    for _, it in ipairs(c.trees or {}) do
      if it.vp and it.fam == "conifer" and not tree then tree = it end
      if it.vp and it.fam == "bush" and not bushI then bushI = it end
    end
  end
  check(tree ~= nil, "找到一棵画着的针叶树（" .. tostring(tree and tree.k) .. "）")
  -- 树身朝上多少：导入的网格看零件的上方向；没导入时树是一根圆柱（轴是零件的 X）
  local function upOf(it)
    local cf = it.vp.CFrame
    return NOIMP and cf.RightVector.Y or cf.UpVector.Y
  end
  if tree then
    local up0 = upOf(tree)
    R.as("client", function() C.onTreeFx({ k = "tree", id = tree.id, d = 0.6 }) end)
    R.run(0.5)
    local mid = upOf(tree)
    R.run(2.5)
    local up1 = upOf(tree)
    local state = C.plantState(tree.id)
    check(state == "down" and C.treeIsDown(tree.id), "服务器说它倒了：本机记上了")
    check(math.abs(up0) > 0.99 and mid < up0 and mid > up1 and up1 < 0.2, string.format("从立着（%.2f）一点点倒下去（%.2f → %.2f）", up0, mid, up1))
    -- 根还在原地：倒下去是绕树根转的
    local P = protoOf(tree, tree.vk)
    local dist = (tree.vp.Position - V3(tree.x, tree.y, tree.z)).Magnitude
    check(dist < P.s[2] * tree.fy * 0.7 + 3, "绕着树根倒（树身中心离根 " .. string.format("%.0f", dist) .. " 格）")
  end
  if bushI then
    local h0 = bushI.vp.Size.Y
    R.as("client", function() C.onTreeFx({ k = "tree", id = bushI.id, d = 1.2 }) end)
    R.run(0.3)
    check(bushI.vp.Size.Y < h0 * 0.3 and math.abs(bushI.vp.CFrame.UpVector.Y) > 0.99, string.format("灌木不倒：压扁（高 %.1f → %.1f）", h0, bushI.vp.Size.Y))
  end
  -- 自己的车撞上：本机先倒
  local t2 = nil
  for _, c in pairs(cells) do
    for _, it in ipairs(c.trees or {}) do
      if it.vp and it.fam ~= "bush" and not C.treeIsDown(it.id) and not t2 then t2 = it end
    end
  end
  if t2 then
    R.as("client", function() C.treeKnock(t2, V3(1, 0, 0), "veh") end)
    check(C.treeIsDown(t2.id), "自己的车撞上：本机先倒（不等服务器）")
  end
  R.as("client", function() C.onTreeFx({ k = "treeReset" }) end)
  R.run(0.3)
  check(tree and not C.treeIsDown(tree.id) and math.abs(upOf(tree)) > 0.99, "新一局：都立回去")
  -- 后进来的人：照 workspace 属性补（直接摆成倒着的）
  if tree then
    R.workspace:SetAttribute("TreesDown", tostring(tree.id) .. ":35")
    R.run(2.5)
    check(C.treeIsDown(tree.id) and upOf(tree) < 0.2, "属性 TreesDown 里有的：摆成倒着的")
    R.workspace:SetAttribute("TreesDown", "")
    R.as("client", function() C.onTreeFx({ k = "treeReset" }) end)
  end
end

print("④ 桥断了")
do
  check(math.abs(Map.height(0, 0) - 26.88) < 0.01, "钢桥桥面是地面")
  local bm = C.mapBridgeMarks and C.mapBridgeMarks[2]
  R.as("server", function() G.vpBridgeCollapse(2, nil) end)
  R.run(1)
  check(Map.BRIDGE_DOWN[2] == true and Map.height(0, 0) < -5, "服务器说钢桥断了：本机的桥面也不算地面了")
  if bm then
    local c = bm.BackgroundColor3
    check(c.R > 0.8 and c.G < 0.3 and bm:FindFirstChild("Gap") and bm.Gap.Visible, "小地图上那一道变红、中间断开")
  else
    check(false, "小地图上有三座桥的记号")
  end
  R.as("server", function() G.emit("roundStart") end)
  R.run(1.5)
  check(Map.BRIDGE_DOWN[2] == nil and math.abs(Map.height(0, 0) - 26.88) < 0.01, "新一局修好：本机也跟着")
end

print("⑤ 小地图、别的模块")
do
  if not NOIMP then
    T.runUntil(function() return C.mapSatBaked and C.mapSatBaked() end, 20, 0.5)
    check(C.mapSatBaked and C.mapSatBaked(), "小地图用上了烘好的那张地表图")
    local n, bad = 0, 0
    for _, d in ipairs(me.PlayerGui:GetDescendants()) do
      if d.Name == "SatBaked" then
        n = n + 1
        local sz = d.Size
        if math.abs(sz.X.Scale - 0.25) > 0.01 or d.Position.X.Scale < -0.01 or d.Position.X.Scale > 0.76 then bad = bad + 1 end
      end
    end
    check(n == 16 and bad == 0, string.format("16 张图铺满谷地那一块（%d 张，不对的 %d）", n, bad))
  end
  local zones, fords = 0, 0
  for _, d in ipairs(me.PlayerGui:GetDescendants()) do
    if string.sub(d.Name, 1, 5) == "Zone_" then zones = zones + 1 end
    if d.Name == "Ford" then fords = fords + 1 end
  end
  check(zones == 4 and fords == 6, string.format("小地图上有四处出生区、两处浅滩的记号（%d、%d）", zones, fords))
  local ss = C.sceneryStats
  check(ss ~= nil and (ss.live or 0) == 0, "Scenery.lua 在这张图上一棵都不摆（归 VermilionView）")
  check(C.lightKey == nil or C.lightKey == "vermilion", "光照用的是这张图的那一套（" .. tostring(C.lightKey) .. "）")
end

print("⑤b 地表皮（带 Blender 地表图的地面）")
do
  local GM = R.require(RS:FindFirstChild("VermilionGround"))
  local f = R.workspace:FindFirstChild("VermilionView")
  -- 一块开阔的草场
  local sx, sz
  for gx = -3000, 3000, 131 do
    for gz = -3000, 3000, 117 do
      if not sx and Map.height(gx, gz) > 8 and Map.slope(gx, gz) < 0.1 and Map.voxelSink(gx, gz) == 1 and Map.voxelSink(gx + 20, gz) == 1 and Map.voxelSink(gx - 20, gz) == 1
        and Map.voxelSink(gx, gz + 20) == 1 and Map.voxelSink(gx, gz - 20) == 1 then sx, sz = gx, gz end
    end
  end
  local d = { L = 24, W = 12 }
  if NOIMP then
    check(st.ground == 0 and C.groundSkin == nil, "没导入：不铺地表皮（G.groundSkin 没有）")
    -- 没有皮：车照体素摆（体素比算的地面低 1 格）
    local L = C.terrainLift(d, V3(sx, Map.height(sx, sz), sz), 0)
    check(L ~= nil and math.abs(L + 1) < 0.35, string.format("没有皮：车跟着沉下去的体素（比算的地面低 %.2f 格）", -(L or 0)))
    local gp = C.markGround(sx, Map.height(sx, sz), sz)
    check(gp ~= nil and math.abs(gp.Y - (Map.height(sx, sz) - 1)) < 0.35, "履带印落在体素上")
    check(C.skinLift(V3(sx, 5, sz)) == V3(sx, 5, sz), "G.skinLift 不动")
  else
    local n, bad = 0, 0
    local byName = {}
    for _, t in ipairs(GM.tiles) do byName[string.format("%.1f_%.1f", t[2], t[4])] = t end
    for _, p in ipairs(f and f:GetChildren() or {}) do
      if p.Name == "Ground" then
        n = n + 1
        local t = byName[string.format("%.1f_%.1f", p.Position.X, p.Position.Z)]
        if not t or math.abs(p.Size.X - t[5]) > 0.1 or math.abs(p.Position.Y - t[3]) > 0.1 or p.CanCollide or p.CanQuery or p.Material ~= T.Enum.Material.Grass or p.TextureID == "" then bad = bad + 1 end
      end
    end
    check(st.ground == 400 and n == 400 and bad == 0 and C.groundSkin == true, string.format("400 块地面都铺上了：位置大小照表、不碰撞不挡射线、草地材质、带着贴图（%d 块，不对的 %d）", n, bad))
    -- 车落在皮上：五个点上「皮的高度 − 算的地面」的平均
    local exp, k = 0, 0
    for _, o in ipairs({ { 0, 0 }, { 0.35, 0 }, { -0.35, 0 }, { 0, 0.35 }, { 0, -0.35 } }) do
      local px, pz = sx + o[2] * d.W, sz - o[1] * d.L
      local top = Map.skinTop(px, pz)
      if top then exp = exp + top - Map.height(px, pz) k = k + 1 end
    end
    local L = C.terrainLift(d, V3(sx, Map.height(sx, sz), sz), 0)
    check(k == 5 and L ~= nil and math.abs(L - exp / 5) < 1e-6 and math.abs(L) < 0.6, string.format("车落在皮上（比算的地面高 %.3f 格；不是跟着沉下去 1 格的体素）", L or -9))
    local gp, gn, gm = C.markGround(sx, Map.height(sx, sz), sz)
    check(gp ~= nil and math.abs(gp.Y - (Map.skinTop(sx, sz) + 0.04)) < 1e-6 and gn.Y > 0.9 and gm ~= nil, "履带印落在皮上（高出皮 0.04 格）")
    -- 打在体素上的点挪到皮上
    local top = Map.skinTop(sx, sz)
    local a = C.skinLift(V3(sx, top - 1, sz))
    local b = C.skinLift(V3(sx, top - 1, sz), V3(0.6, -0.8, 0))
    check(math.abs(a.Y - top) < 1e-6 and a.X == sx and math.abs(b.X - (sx - 0.75)) < 0.05 and math.abs(b.Y - Map.skinTop(b.X, b.Z)) < 1e-6, "打在体素上的弹着点挪回皮上（斜着打的沿弹道退）")
    check(C.skinLift(V3(sx, top - 6, sz)).Y == top - 6 and C.skinLift(V3(sx, top + 3, sz)).Y == top + 3, "离皮远的点、皮上面的点不动")
    local _, gpos = C.groundUnder(V3(sx, top + 6, sz), 20)
    check(gpos ~= nil and math.abs(gpos.Y - top) < 1e-6, "G.groundUnder（掉下来的装甲板落地的高度）给的是皮的高度")
    -- 焦痕：服务器写 VpScorch，这边在皮上画；新一局清掉
    R.as("server", function() R.workspace:SetAttribute("VpScorch", string.format("3:2:%d,%d,9.4;%d,%d,6.0", sx, sz, sx + 60, sz)) end)
    R.run(0.3)
    local ns = 0
    for _, p in ipairs(f:GetChildren()) do if p.Name == "Scorch" then ns = ns + 1 end end
    check(st.scorch == 2 and ns == 4, string.format("两处焦痕画上了（%d 处、%d 片）", st.scorch, ns))
    R.as("server", function() R.workspace:SetAttribute("VpScorch", string.format("3:3:%d,%d,9.4;%d,%d,6.0;%d,%d,7.0", sx, sz, sx + 60, sz, sx, sz + 60)) end)
    R.run(0.3)
    check(st.scorch == 3, "又来一处：只添新的（" .. st.scorch .. " 处）")
    R.as("server", function() R.workspace:SetAttribute("VpScorch", "") end)
    R.run(0.3)
    check(st.scorch == 0, "新一局：焦痕收掉")
  end
end

print("⑥ 河水声")
do
  local RV = st.river
  check(RV ~= nil, "有河水声那一块")
  -- 找一处水面（z = −1000 那一线从西往东找河）
  local wx, wz = nil, -1000
  for x = -600, 600, 8 do
    if Map.terrain(x, wz) < -1 then wx = x break end
  end
  check(wx ~= nil, "z = −1000 那一线找得到河（x = " .. tostring(wx) .. "）")
  if RV and wx then
    -- 站在离水边 40 格的岸上
    setCam(wx - 40, wz, 6)
    R.run(4)
    local p = RV.part
    check(p ~= nil and RV.a ~= nil and RV.a.IsPlaying and RV.b.IsPlaying, "离河近：两层流水声在放")
    if p then
      local q = p.CFrame.Position
      local dx, dz = q.X - (wx - 40), q.Z - wz
      check(Map.terrain(q.X, q.Z) < -0.6, string.format("声音的位置在水面上（%.0f, %.0f，河床 %.1f）", q.X, q.Z, Map.terrain(q.X, q.Z)))
      check(math.sqrt(dx * dx + dz * dz) <= RV.r + 1, string.format("在镜头附近（离镜头 %.0f 格）", math.sqrt(dx * dx + dz * dz)))
      check(RV.a.Volume > 0.2 and RV.a.Volume <= RV.vol + 1e-6 and RV.a.Looped and not p.CanCollide and p.Transparency == 1,
        string.format("音量 %.2f（上限 %.2f）、循环、零件看不见不碰撞", RV.a.Volume, RV.vol))
    end
    -- 走到水里：声音就在脚下
    setCam(wx + 6, wz, 4)
    R.run(1.5)
    if RV.part then
      local q = RV.part.CFrame.Position
      check(math.abs(q.X - (wx + 6)) < 1 and math.abs(q.Z - wz) < 1, "镜头在水面上方：声音就在脚下")
    end
    -- 走远（镇子西边八百格的山坡）/ 飞高：慢慢没了、停掉
    setCam(wx - 900, wz, 6)
    R.run(6)
    check(RV.want == 0 and RV.k == 0 and not RV.a.IsPlaying, string.format("离河远了：停了（音量系数 %.2f）", RV.k))
    setCam(wx - 40, wz, 900)
    R.run(6)
    check(RV.k == 0 and not RV.a.IsPlaying, "飞在河上面九百格：听不见")
  end
end

print("⑦ 没有报错")
T.summary()

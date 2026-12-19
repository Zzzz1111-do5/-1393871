-- 《赤桥雪谷》开服（服务器这一半）：python3 tools/mock/run.py tools/mock/vermilion.lua [mesh=1 假装导入过七个模型文件] [nav=1 连寻路一起测，慢]
--   ① 开服定这张图：三百来件建筑 / 桥 / 掩体各一个模型（没导入：碰撞体自己显出来；导入了：原网格 + 看不见的碰撞体），大石头的碰撞体、路灯
--   ② 房子炸得塌（Battle.lua）：掉血、塌了以后 Map.BLD_DOWN、不再挡视线；新一局复原
--   ③ 桥炸得断：掉血、断了以后桥面不算地面、桥上的车一起毁、属性告诉客户端、残骸；新一局修好
--   ④ 树撞得倒、炸得倒、打得断（Trees.lua 照这张图的散布表）
--   ⑤ 出车位：每边两处车场各五个地面位、一个直升机位；指定出生区出车
--   ⑥ 占点：三个点开局中立、两边都能占；出生点单子里有空中出生点
--   ⑦ 路灯天黑了亮；⑧ 没有报错
--   地图数据本身（高度、桥面、浅滩、散布表）在 tools/mock/vermilionmap.lua（不开服，几秒）；写地形在 tools/mock/vermilionvox.lua
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check
local V3, CF = R.Vector3.new, R.CFrame.new
local MESH = TEST_ARGS:match("mesh=1") ~= nil
local NAV = TEST_ARGS:match("nav=1") ~= nil
local VER
do
  local f = assert(io.open(SRC_DIR .. "/ReplicatedStorage/MapVermilion.lua"))
  VER = f:read("a"):match('Map%.TERRAIN_VER = "([^"]+)"')
  f:close()
end

T.wtMode = true
T.mapName = "vermilion"
R.workspace.Terrain:SetAttribute("Baked", "vermilion|" .. tostring(VER))   -- 地形当成烘焙好的（写地形另有测试）
local nFake = 0
T.preBoot = function()
  if not MESH then return end
  -- 假装导入过 models/vermilion/ 下的六个文件：同名的 MeshPart 放在 Workspace（开服时 Imports.lua 按名字收）
  local RSx = R.services.ReplicatedStorage
  local META = R.require(RSx:FindFirstChild("VermilionMeta"))
  local FL = R.require(RSx:FindFirstChild("VermilionFlora"))
  local FM = R.require(RSx:FindFirstChild("VermilionFar"))
  local m = R.Instance.new("Model")
  m.Name = "vermilion"
  local function mp(name)
    local p = R.Instance.new("MeshPart")
    p.Name = name
    p.Size = V3(1, 1, 1)
    p.Parent = m
    nFake = nFake + 1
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
  for _, t in ipairs(R.require(RSx:FindFirstChild("VermilionGround")).tiles) do mp("P_vpg__" .. t[1]) end
  for r = 0, 3 do
    for c = 0, 3 do mp("N_vpsat" .. r .. c .. "__Body") end
  end
  m.Parent = R.workspace
end
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local Map = G.Map
local RS = R.services.ReplicatedStorage
local SS = R.services.ServerStorage
local META = R.require(RS:FindFirstChild("VermilionMeta"))

print("① 开服")
check(G.mapId == "vermilion" and Map.VERMILION == true, "开的是赤桥雪谷（" .. tostring(G.mapId) .. "）")
check(G.terrainBaked == true, "地点文件里烘好了这张图的地形：开服不写")
check(G.fobParts and (G.fobParts.atk or 0) == 0 and (G.fobParts.def or 0) == 0, "两边不另盖基地（出生区是图上的车场）")
local sc = R.workspace:FindFirstChild("Map") and R.workspace.Map:FindFirstChild("Scenery")
local sf = sc and sc:FindFirstChild("Vermilion")
check(sf ~= nil, "这张图的东西都在 Map.Scenery.Vermilion 里")
local info = G.vpInfo or {}
local nObj, nBld, nCol = 0, 0, 0
for _, o in ipairs(META.objs) do
  nObj = nObj + 1
  nCol = nCol + #o.c
  if o.b then nBld = nBld + 1 end
end
check(info.objs == nObj and nObj == 305, string.format("摆了 %s 件（元数据 %d 件）", tostring(info.objs), nObj))
check(info.colliders == nCol and info.blds == nBld and nBld == 193, string.format("碰撞体 %s 个、能炸塌的 %s 座", tostring(info.colliders), tostring(info.blds)))
check(info.lamps == #META.lamps and info.lamps == 75, "路灯 " .. tostring(info.lamps) .. " 盏")
local nBig = #Map.bigRocks()
local rf = sf and sf:FindFirstChild("Rocks")
check(info.rocks == nBig and rf ~= nil and #rf:GetChildren() == nBig, string.format("大石头的碰撞体 %s 块（散布表里该摆 %d 块）", tostring(info.rocks), nBig))
-- 每件：模型里的零件、碰撞体
local models = G.vpModels or {}
local badM, vis, solid, meshes = 0, 0, 0, 0
for oi, o in ipairs(META.objs) do
  local m = models[oi]
  if not m or m.Parent == nil then
    badM = badM + 1
  else
    for _, p in ipairs(m:GetChildren()) do
      if p.Name == "Collision" then
        if p.CanCollide and p.CanQuery and p.Anchored then solid = solid + 1 end
        if p.Transparency < 0.5 then vis = vis + 1 end
      elseif p.ClassName == "MeshPart" then
        meshes = meshes + 1
        if p.CanCollide or p.CanQuery then badM = badM + 1 end
      end
    end
  end
end
check(badM == 0 and solid == nCol, string.format("每件一个模型，碰撞体都挡车挡弹（%d / %d）", solid, nCol))
if MESH then
  check(nFake > 1600, "假装导入了 " .. nFake .. " 块网格")
  check(info.meshes == 626 and info.missing == 0 and meshes == 626, string.format("建筑的网格都用上了（%s 块，缺 %s）", tostring(info.meshes), tostring(info.missing)))
  check(vis == 0, "导入了模型：碰撞体全透明（看得见的 " .. vis .. " 个）")
  check(info.rockMesh == nBig, "大石头的碰撞体用的是石头自己的网格（" .. tostring(info.rockMesh) .. " 块）")
  check(R.workspace:GetAttribute("VpFlora") == true and R.workspace:GetAttribute("VpForest") == true and R.workspace:GetAttribute("VpFar") == true,
    "告诉客户端：树 / 远景林块 / 雪山的模型都导入了")
  -- 网格的位置、大小照元数据（中心、大小；补回导入时转掉的半圈）
  local o1, m1 = META.objs[1], models[1]
  local mp = m1 and m1:FindFirstChild("B_vps__" .. o1.p[1][2])
  check(mp ~= nil and (mp.Position - V3(o1.p[1][3], o1.p[1][4], o1.p[1][5])).Magnitude < 0.01 and math.abs(mp.Size.X - o1.p[1][6]) < 0.01,
    "石拱桥的网格摆在元数据写的位置、大小")
  local imp = RS:FindFirstChild("Imported")
  local tf = imp and imp:FindFirstChild("Terrain")
  local nf = tf and tf:FindFirstChild("vpf") and tf.vpf:GetAttribute("N")
  local nm = tf and tf:FindFirstChild("vpm") and tf.vpm:GetAttribute("N")
  local FMx = R.require(RS:FindFirstChild("VermilionFar"))
  local FLx = R.require(RS:FindFirstChild("VermilionFlora"))
  local nv, nw, no = 0, 0, 0
  for _, t in ipairs(FLx.tiles) do
    if t[2] == 0 then nv = nv + 1 elseif t[2] == 2 then nw = nw + 1 else no = no + 1 end
  end
  check(nf == #FLx.tiles and nv >= 380 and nw >= 380 and no > 100 and nm == #FMx.tiles and nm == 437,
    string.format("远景林块 %d 块（谷里细的 %d、粗的 %d、谷外 %d）、雪山 437 块收进 Imported.Terrain.vpf / vpm（带着块数：%s / %s）", #FLx.tiles, nv, nw, no, tostring(nf), tostring(nm)))
  -- 零件每个方向最大 2048 格：雪山的块（原来有一百来块上下跨两三千格）都切到这以内了
  local tooBig = 0
  for _, t in ipairs(FMx.tiles) do
    if math.max(t[5], t[6], t[7]) > 2048 then tooBig = tooBig + 1 end
  end
  check(tooBig == 0, "雪山的每一块三个方向都不超过 2048 格（超的 " .. tooBig .. " 块）")
else
  check(info.meshes == 0 and vis == nCol, string.format("没导入模型：碰撞体自己显出来（看得见的 %d / %d）", vis, nCol))
  check(R.workspace:GetAttribute("VpFlora") == false, "告诉客户端：树的模型没导入（VpFlora = false）")
end
-- 据点：旗杆不在路中间 / 桥面正中
do
  local pm = G.pointModels or {}
  local okP = true
  for _, p in ipairs(Map.POINTS) do
    local m = pm[p.id]
    local pole = m and m:FindFirstChild("Pole")
    local ring = m and m:FindFirstChild("Ring")
    if not (pole and ring) then okP = false
    else
      if math.abs(ring.Position.X - p.x) > 0.5 or math.abs(ring.Position.Z - p.z) > 0.5 then okP = false end
      if math.abs(pole.Position.Z - p.z) < 20 then okP = false end
    end
    local bags = 0
    for _, c in ipairs(m and m:GetChildren() or {}) do
      if c.ClassName == "Part" and c.Name == "Part" and c.CanCollide then bags = bags + 1 end
    end
    if bags > 0 then okP = false end
  end
  check(okP, "三个据点：圈在正中，旗杆挪到路边 / 桥墩上，不摆沙袋圈")
end

print("② 房子炸得塌")
R.run(1.5)
local blds = G.buildings or {}
check(#blds == nBld, string.format("Battle.lua 认出 %d 座能炸塌的（该 %d 座）", #blds, nBld))
do
  -- 挑镇上一座房子
  local b = nil
  for _, x in ipairs(blds) do
    local oi = x.m:GetAttribute("CityIdx")
    if oi and META.objs[oi].k == "town" and string.sub(META.objs[oi].n, 1, 4) == "home" and x.hp0 >= 700 then b = x break end   -- 民房（钟楼贴着教堂，占地叠着）
  end
  check(b ~= nil, "有一座镇上的房子（血 " .. tostring(b and b.hp0) .. "）")
  if b then
    local oi = b.m:GetAttribute("CityIdx")
    local c = b.center
    local before = Map.bldAt(c.X, c.Z, 0)
    check(before ~= nil and before.obj == oi, "塌之前这块地上有它的占地（寻路、视线算它）")
    local bomb = { kind = "bomb", dmg = 1100, splash = 30 }
    local n = 0
    while not b.down and n < 12 do
      G.onExplode(c, bomb, nil)
      n = n + 1
    end
    R.run(0.2)
    check(b.down and n >= 1 and n <= 4, string.format("挨了 %d 颗 500 磅炸弹塌了", n))
    check(b.m.Parent ~= nil and b.m:IsDescendantOf(SS), "房子收起来了（碰撞体跟着没了）")
    check(Map.BLD_DOWN[oi] == true and Map.bldAt(c.X, c.Z, 0) == nil, "塌了以后这块地不再算它的占地")
    check(b.ruin ~= nil and b.ruin.Parent ~= nil, "原地一摊废墟")
    G.emit("roundStart")
    R.run(0.5)
    check(not b.down and b.m:IsDescendantOf(R.workspace) and Map.BLD_DOWN[oi] == nil and Map.bldAt(c.X, c.Z, 0) ~= nil and b.hp == b.hp0, "新一局复原")
  end
end

print("③ 桥炸得断")
local BR = G.vpBridges or {}
check(BR[1] and BR[2] and BR[3], "三座桥都认出来了")
check(R.workspace:GetAttribute("VpBridgeDown") == "" and R.workspace:GetAttribute("VpBridgeHp") == "100,100,100", "开局三座桥都好着（属性）")
do
  local b = BR[2]
  local D = b.D
  check(math.abs(Map.height(0, 0) - D.y) < 0.01, string.format("钢桥桥面是地面（高 %.2f）", Map.height(0, 0)))
  -- 桥上停一辆车、桥头岸上停一辆
  local VD = R.require(RS:FindFirstChild("VehDefs"))
  local d = VD.get("t72b3")
  local onDeck = G.newVehicle("atk", "t72b3", CF(40, D.y + d.H / 2, 0))
  local ashore = G.newVehicle("def", "t72b3", CF(D.hx + 120, Map.height(D.hx + 120, 0) + d.H / 2, 0))
  if onDeck then G.moveEnt(onDeck, CF(40, D.y + d.H / 2, 0)) end
  if ashore then G.moveEnt(ashore, CF(D.hx + 120, Map.height(D.hx + 120, 0) + d.H / 2, 0)) end
  check(onDeck ~= nil and ashore ~= nil and onDeck.alive and ashore.alive, "桥上、桥头各停一辆车")
  -- 桥上再停一辆和炸桥的人同一队的、上一下还是被队友蹭的（原来按队友伤害挡掉了：桥断了车还悬在缺口上）
  local onDeck2 = G.newVehicle("def", "t72b3", CF(-60, D.y + d.H / 2, 4))
  if onDeck2 then
    G.moveEnt(onDeck2, CF(-60, D.y + d.H / 2, 4))
    onDeck2.lastHitBy = { team = "def", name = "队友" }
  end
  -- 手雷不算、炮弹只磨一点、炸弹才管用
  local hp0 = b.hp
  G.onExplode(V3(0, D.y, 0), { kind = "throw", dmg = 400, splash = 14 }, nil)
  check(b.hp == hp0, "手雷炸不动桥")
  G.onExplode(V3(0, D.y, 0), { kind = "shell", dmg = 400, splash = 14 }, nil)
  check(b.hp < hp0 and b.hp > hp0 - 100, string.format("炮弹只磨掉一点（%.0f）", hp0 - b.hp))
  G.onExplode(V3(0, D.y + 400, 0), { kind = "bomb", dmg = 2600, splash = 48 }, nil)
  local hp1 = b.hp
  check(hp1 > hp0 - 100, "离桥四百格高空炸的不算")
  local n = 0
  local src = { team = "def", name = "测试" }
  while not b.down and n < 12 do
    G.onExplode(V3(60, D.y, 6), { kind = "bomb", dmg = 2600, splash = 48 }, src)
    n = n + 1
  end
  R.run(0.3)
  check(b.down and n == 3, string.format("三颗 2000 磅炸弹炸断（用了 %d 颗）", n))
  check(Map.BRIDGE_DOWN[2] == true and Map.height(0, 0) < -5, string.format("断了以后桥面不算地面（这里现在是河床 %.1f）", Map.height(0, 0)))
  check(R.workspace:GetAttribute("VpBridgeDown") == "2" and R.workspace:GetAttribute("VpBridgeHp") == "100,0,100", "属性告诉客户端（VpBridgeDown = " .. tostring(R.workspace:GetAttribute("VpBridgeDown")) .. "）")
  check(b.m:IsDescendantOf(SS) and b.ruin ~= nil and b.ruin:IsDescendantOf(R.workspace.Map), "整座桥收起来，换成残骸（在 workspace.Map 里：车撞得到桥墩）")
  local np, piers, lowest = 0, 0, 1e9
  for _, p in ipairs(b.ruin and b.ruin:GetChildren() or {}) do
    np = np + 1
    if p.Size.Y > 30 then piers = piers + 1 end
    lowest = math.min(lowest, p.Position.Y)
  end
  check(np >= 12 and piers >= 3, string.format("残骸 %d 块（墩台 %d 个还立着）", np, piers))
  check(onDeck and not onDeck.alive, "桥上的车跟着桥一起毁了")
  check(onDeck2 and not onDeck2.alive, "和炸桥的人同一队的那辆也毁了（不按队友伤害挡掉）")
  check(ashore and ashore.alive, "桥头岸上的车没事")
  -- 桥断着：悬在缺口上面的车（塌的那一下没收到的 / 后来摆上去的）一秒之内也毁掉；站在原来桥底下岸坡上的车不算
  do
    local hov = G.newVehicle("def", "t72b3", CF(30, D.y + d.H / 2, -4))
    local bx = -D.hx + 40
    local bank = G.newVehicle("def", "t72b3", CF(bx, Map.height(bx, 0) + d.H / 2, 0))
    if hov then G.moveEnt(hov, CF(30, D.y + d.H / 2, -4)) end
    if bank then G.moveEnt(bank, CF(bx, Map.height(bx, 0) + d.H / 2, 0)) end
    check(Map.height(bx, 0) > 2 and Map.height(bx, 0) < D.y - 4, string.format("原来桥底下的岸坡（x = %.0f）是陆地、比桥面低（%.1f）", bx, Map.height(bx, 0)))
    -- 岸坡上再停一辆、垫高 9 格（真人的车底会被残骸、地形修正垫高）：下面是陆地，也不算悬空
    local bx2 = D.hx - 40
    local bank2 = G.newVehicle("def", "t72b3", CF(bx2, Map.height(bx2, 0) + 9 + d.H / 2, 0))
    if bank2 then G.moveEnt(bank2, CF(bx2, Map.height(bx2, 0) + 9 + d.H / 2, 0)) end
    R.run(1.6)
    check(hov and not hov.alive, "悬在缺口上面的车一秒多以后毁了")
    check(bank and bank.alive, "站在岸坡上的车没事")
    check(bank2 and bank2.alive, "岸坡上垫高了几格的车也没事（下面是陆地）")
    if bank and bank.alive then G.removeEnt(bank) end
    if bank2 and bank2.alive then G.removeEnt(bank2) end
  end
  check((G.navPatches or 0) >= 1 or not G.navReady, "寻路把这一块重算（G.navPatch）")
  -- B 点在桥中间：桥断了圈放大到两岸桥头
  local ringB = G.pointModels and G.pointModels.B and G.pointModels.B:FindFirstChild("Ring")
  check(Map.pointR("B") == 300 and Map.pointR("A") == nil, "桥断了：B 的圈放大到 300 格（两岸桥头都在圈里），A、C 照旧")
  check(ringB ~= nil and math.abs(ringB.Size.Y - 600) < 0.1 and ringB.Position.Y < 5, "地上那个圈跟着放大、落到水面上")
  if ashore and ashore.alive then
    ashore.counts = ashore.counts or 1
    G.moveEnt(ashore, CF(D.hx + 20, Map.height(D.hx + 20, 0) + d.H / 2, 0))
    local a0, d0 = G.countAt(0, 0, D.y, Map.POINT_R)
    local a1, d1 = G.countAt(0, 0, D.y, Map.pointR("B"))
    check(a0 + d0 == 0 and d1 > 0, "停在东岸桥头的车：原来的圈数不到，放大以后数得到")
  end
  -- 断了的桥不再挨炸
  local falls = G.vpBridgeFalls
  G.onExplode(V3(60, D.y, 6), { kind = "bomb", dmg = 2600, splash = 48 }, src)
  check(G.vpBridgeFalls == falls, "断了的桥不再算")
  -- 别的桥没事
  check(not BR[1].down and not BR[3].down and math.abs(Map.height(0, BR[1].D.z) - BR[1].D.y) < 0.01, "另外两座桥照旧能走")
  G.emit("roundStart")
  R.run(0.5)
  check(not b.down and Map.BRIDGE_DOWN[2] == nil and math.abs(Map.height(0, 0) - D.y) < 0.01 and b.m:IsDescendantOf(R.workspace) and b.hp == b.hp0,
    "新一局修好：桥面回来、血回满")
  do
    local ringB = G.pointModels and G.pointModels.B and G.pointModels.B:FindFirstChild("Ring")
    check(Map.pointR("B") == nil and ringB ~= nil and math.abs(ringB.Size.Y - Map.POINT_R * 2) < 0.1 and ringB.Position.Y > D.y, "B 的圈回到桥面上、原来的大小")
  end
  check(R.workspace:GetAttribute("VpBridgeDown") == "" and R.workspace:GetAttribute("VpBridgeHp") == "100,100,100", "属性也回来了")
  if ashore and ashore.alive then G.removeEnt(ashore) end
  -- 石拱桥、木栈桥各炸一次（残骸生成不出错），再修好
  for _, i in ipairs({ 1, 3 }) do
    local ok = G.vpBridgeCollapse(i, nil)
    local ruin = BR[i].ruin
    check(ok and ruin ~= nil and #ruin:GetChildren() >= 4, string.format("%s 炸断：残骸 %d 块", BR[i].D.name, ruin and #ruin:GetChildren() or 0))
  end
  check(R.workspace:GetAttribute("VpBridgeDown") == "1,3", "属性：1,3")
  G.emit("roundStart")
  R.run(0.5)
  check(R.workspace:GetAttribute("VpBridgeDown") == "", "又修好了")
end

print("④ 树撞得倒、炸得倒、打得断")
do
  check(Map.TREE_N > 59000 and Map.TREES[1] ~= nil and Map.TREES[Map.TREE_N] ~= nil and Map.TREES[Map.TREE_N + 1] == nil, "树表按编号取（" .. Map.TREE_N .. " 棵）")
  -- 找一片林子里的一棵树
  local t0 = nil
  for id = 20000, 20400 do
    local t = Map.TREES[id]
    if t and t.fam ~= "bush" and t.fam ~= "pole" then t0 = t break end
  end
  check(t0 ~= nil, "找到一棵树（" .. tostring(t0 and t0.k) .. "，高 " .. string.format("%.0f", t0 and t0.h or 0) .. " 格）")
  if t0 then
    check(G.treeFell(t0, 1, 0, "veh") == true and G.treeIsDown(t0.id), "车撞：倒了")
    check(G.treeFell(t0, 1, 0, "veh") == false, "倒了的再撞没反应")
    -- 炸：半径里的树往外倒
    local c = V3(t0.x + 60, Map.ground(t0.x + 60, t0.z) + 1, t0.z + 60)
    local near = Map.treesNear(c.X, c.Z, 20)
    local nb = 0
    for _, t in ipairs(near) do if not G.treeIsDown(t.id) then nb = nb + 1 end end
    G.onExplode(c, { kind = "bomb", dmg = 1100, splash = 30 }, nil)
    local nd = 0
    for _, t in ipairs(Map.treesNear(c.X, c.Z, 20)) do if G.treeIsDown(t.id) then nd = nd + 1 end end
    check(nb == 0 or nd >= nb, string.format("炸弹：二十格里的 %d 棵都倒了（%d）", nb, nd))
    -- 炮弹飞过树干：打断
    local t1 = nil
    for id = 30000, 30600 do
      local t = Map.TREES[id]
      if t and t.fam == "conifer" and not G.treeIsDown(t.id) then t1 = t break end
    end
    if t1 then
      G.treeSeg(nil, V3(t1.x - 30, t1.y + 6, t1.z), V3(t1.x + 30, t1.y + 6, t1.z))
      check(G.treeIsDown(t1.id), "炮弹穿过树干：打断")
    end
    -- 电线杆也算
    local pole = nil
    for id = Map.TREE_N, Map.TREE_N - 3000, -1 do
      local t = Map.TREES[id]
      if t and t.fam == "pole" then pole = t break end
    end
    check(pole ~= nil and pole.k == "vppole", "散布表里有电线杆")
    if pole then check(G.treeFell(pole, 0, 1, "veh") == true, "电线杆撞得倒") end
    R.run(1.5)
    local attr = R.workspace:GetAttribute("TreesDown")
    check(type(attr) == "string" and attr:find(tostring(t0.id) .. ":", 1, true) ~= nil, "倒了的记在 workspace 属性 TreesDown 上（后进来的人照它摆）")
    G.emit("roundStart")
    R.run(1.5)
    check(not G.treeIsDown(t0.id), "新一局都立回去")
  end
end

print("⑤ 出车位")
do
  local cnt = { atk = { veh = { 0, 0 }, heli = { 0, 0 } }, def = { veh = { 0, 0 }, heli = { 0, 0 } } }
  local badPad = 0
  for _, p in ipairs(G.pads or {}) do
    local c = cnt[p.team]
    if c and p.zone and (p.kind == "veh" or p.heli) then
      local kd = p.heli and "heli" or "veh"
      c[kd][p.zone] = c[kd][p.zone] + 1
      local pos = p.base.Position
      if math.abs(pos.Y - Map.height(pos.X, pos.Z)) > 1.5 then badPad = badPad + 1 end
      -- 车头朝战场：攻方（西）朝东、守方（东）朝西
      local lv = p.base.LookVector
      if (p.team == "atk" and lv.X < 0.9) or (p.team == "def" and lv.X > -0.9) then badPad = badPad + 1 end
    end
  end
  check(cnt.atk.veh[1] == 5 and cnt.atk.veh[2] == 5 and cnt.def.veh[1] == 5 and cnt.def.veh[2] == 5, "每边两处车场各五个地面车位")
  check(cnt.atk.heli[1] == 1 and cnt.atk.heli[2] == 1 and cnt.def.heli[1] == 1 and cnt.def.heli[2] == 1, "每处一个直升机位")
  check(badPad == 0, "车位都在地面上、车头朝战场")
  -- 指定出生区（Tech.lua padFor 第四个参数）
  if G.treePadFor then
    local p1 = G.treePadFor("atk", false, false, 1)
    local p2 = G.treePadFor("atk", false, false, 2)
    check(p1 and p1.zone == 1 and p2 and p2.zone == 2, "指定北 / 南出生区：给的就是那一处的车位")
  end
end

print("⑥ 占点、出生点")
do
  T.runUntil(function() return G.round ~= nil end, 30)
  local me = T.join("P1", 9701, false)
  T.runUntil(function() return G.P[me] ~= nil end, 10)
  local P = G.P[me]
  P.team = "atk"
  local S = G.roundState and G.roundState(P) or nil
  local pts = G.pointState and G.pointState() or nil
  local okN = true
  local list = pts or (S and S.points) or {}
  for _, s in ipairs(list) do
    if s.owner ~= nil and s.owner ~= "none" and s.owner ~= "" then okN = false end
  end
  check(#Map.POINTS == 3, "三个据点 A / B / C")
  if #list > 0 then check(okN, "开局三个点都没人占（统治）") end
  if G.spawnList then
    local sl = G.spawnList("atk", P)
    local air, base = false, false
    for _, s in ipairs(sl) do
      if s.id == "baseAir" then air = true end
      if s.id == "base" then base = true end
    end
    check(base and air, "出生点单子里有本方车场、空中出生点（出飞机要的）")
  end
  check(G.Config.Stages and #G.Config.Stages == 1 and #G.Config.Stages[1].points == 3, "这张图只有一个阶段、三个点一直开着")
  check(G.conquest and G.conquest() == true and G.wtMission() == "dom" and R.workspace:GetAttribute("WtMission") == "dom", "任务是统治（界面上写「统治」），不是突破")
  local act = 0
  for _, p in ipairs(Map.POINTS) do
    local m = G.pointModels and G.pointModels[p.id]
    if G.pointActive(p.id) and m and m.Parent ~= nil and m:GetAttribute("Owner") == "none" then act = act + 1 end
  end
  check(act == 3, "A、B、C 三个点都开着、开局都没人占（" .. act .. " 个）")
end

print("⑦ 路灯")
do
  local lf = sf and sf:FindFirstChild("Lamps")
  local function lit()
    local n = 0
    for _, p in ipairs(lf and lf:GetChildren() or {}) do
      local l = p:FindFirstChildOfClass("PointLight")
      if l and l.Enabled then n = n + 1 end
    end
    return n
  end
  R.workspace:SetAttribute("DayFix", 12)
  G.vpLampStep()
  local day = lit()
  R.workspace:SetAttribute("DayFix", 23)
  G.vpLampStep()
  local night = lit()
  check(day == 0 and night == 75, string.format("白天不亮（%d）、夜里全亮（%d）", day, night))
  check(R.workspace:GetAttribute("VpLamps") == true, "属性 VpLamps 跟着")
  R.workspace:SetAttribute("DayFix", nil)
end

if NAV then
  print("⑨ 寻路（慢）")
  -- 前面炸过桥、又修好了：那几块的流场后台重算（G.navPatch），等它算完再量
  T.runUntil(function() return G.navReady and G.navPatched == G.navPatches end, 6000, 0.5)
  check(G.navReady == true and G.navPatched == G.navPatches, "流场算好了")
  local west = V3(-900, 0, 0)
  local d0 = G.navDist(west, "B")
  check(d0 ~= nil and d0 > 800 and d0 < 1300, "西岸到 B（桥中间）：" .. tostring(d0 and math.floor(d0)))
  local dC0 = G.navDist(west, "C")
  G.vpBridgeCollapse(2, nil)
  T.runUntil(function() return G.navPatched == G.navPatches end, 4000, 0.5)
  local d1 = G.navDist(west, "B")
  local east = V3(900, 0, 0)
  local e1 = G.navDist(east, "B")
  check(d1 ~= nil and d1 < d0 - 150 and e1 ~= nil and math.abs(e1 - d1) < 120,
    string.format("钢桥断了：两岸的车各去自己那一头的桥头（西岸 %s、东岸 %s，原来到桥中间 %d）", tostring(d1 and math.floor(d1)), tostring(e1 and math.floor(e1)), math.floor(d0)))
  -- 电脑车守 B（AIVeh.lua）：桥断着的时候守在自己那一岸的桥头（圈里、引桥的路面上），不往河里拱；桥修好了回桥面上守——
  --   挑的位置在桥的中线附近，车整个在桥面里；在桥上往桥边开会在桥边停住（不会半个车身探出去歪到桥外面）
  do
    local VD = R.require(RS:FindFirstChild("VehDefs"))
    local vd = VD.get("t72b")
    local pB
    for _, q in ipairs(Map.POINTS) do if q.id == "B" then pB = q end end
    local DECK = Map.BRIDGES[2]
    local function newAi(team, x, z, look)
      local e = G.newVehicle(team, "t72b", G.vehBaseAt(vd, x, z, look))
      e.ai = { state = "go", goal = "B", land = "main", home = e.root.CFrame.Position, hold = nil, tgt = nil, seekT = 1e12, aimT = 0,
        stuckT = 0, lastP = e.root.CFrame.Position, sideT = 0, holdT = R.clock() + 1e6, crew = { name = "AI" }, v = 0, shotN = 0, lastShot = -9, scootT = 0 }
      e.model:SetAttribute("AI", true)
      return e
    end
    local function drive(e, sec)
      for _ = 1, sec * 10 do
        if e.alive then G.aiVehThink(e, 0.1) end
        R.run(0.1)
      end
    end
    local function flatD(a, x, z) return math.sqrt((a.X - x) ^ 2 + (a.Z - z) ^ 2) end
    local function level(e) return e.root.CFrame.UpVector.Y end
    local w = newAi("atk", -520, 6, V3(1, 0, 0))
    local e2 = newAi("def", 520, -6, V3(-1, 0, 0))
    drive(w, 1)
    drive(e2, 1)
    local hw, he = w.ai.hold, e2.ai.hold
    check(hw ~= nil and Map.isLand(hw.X, hw.Z) and hw.X < -DECK.hx - 8 and math.abs(hw.Z) <= 13 and flatD(hw, pB.x, pB.z) <= 300,
      string.format("桥断着：西边来的车守在西岸桥头的路上（守的位置 %.0f, %.0f，离 B %.0f 格，在陆地上）", hw and hw.X or 0, hw and hw.Z or 0, hw and flatD(hw, pB.x, pB.z) or -1))
    check(he ~= nil and Map.isLand(he.X, he.Z) and he.X > DECK.hx + 8 and math.abs(he.Z) <= 13 and flatD(he, pB.x, pB.z) <= 300,
      string.format("东边来的守在东岸桥头（%.0f, %.0f，离 B %.0f 格）", he and he.X or 0, he and he.Z or 0, he and flatD(he, pB.x, pB.z) or -1))
    for _ = 1, 30 do
      if w.ai.state == "hold" and e2.ai.state == "hold" and math.abs(w.ai.v) < 0.1 and math.abs(e2.ai.v) < 0.1 then break end
      drive(w, 1)
      drive(e2, 1)
    end
    local pw, pe = w.root.CFrame.Position, e2.root.CFrame.Position
    check(w.ai.state == "hold" and flatD(pw, pB.x, pB.z) <= 300 and Map.terrain(pw.X, pw.Z) > 0.4 and level(w) > 0.97,
      string.format("西边那辆开到了、停在圈里的岸上（%.0f, %.0f，状态 %s，车身正着 %.2f）", pw.X, pw.Z, tostring(w.ai.state), level(w)))
    check(e2.ai.state == "hold" and flatD(pe, pB.x, pB.z) <= 300 and Map.terrain(pe.X, pe.Z) > 0.4 and level(e2) > 0.97,
      string.format("东边那辆也是（%.0f, %.0f，状态 %s）", pe.X, pe.Z, tostring(e2.ai.state)))
    -- 修好：守的位置回到桥中间的小圈里（90 格），在桥的中线附近；车开上桥面、停稳、车身是正的
    G.vpBridgeRestore(2)
    T.runUntil(function() return G.navPatched == G.navPatches end, 4000, 0.5)
    drive(w, 3)
    local hw2 = w.ai.hold
    check(hw2 ~= nil and flatD(hw2, pB.x, pB.z) <= 115 and Map.deckAt(hw2.X, hw2.Z) ~= nil and math.abs(hw2.Z) <= 8.5,
      string.format("桥修好了：守的位置重挑到桥面的中线附近（%.0f, %.0f，离 B %.0f 格）", hw2 and hw2.X or 0, hw2 and hw2.Z or 0, hw2 and flatD(hw2, pB.x, pB.z) or -1))
    local worstZ, worstUp = 0, 1
    for _ = 1, 45 do
      drive(w, 1)
      local q = w.root.CFrame.Position
      if Map.deckAt(q.X, q.Z) or math.abs(q.X) < DECK.hx then
        worstZ = math.max(worstZ, math.abs(q.Z))
        worstUp = math.min(worstUp, level(w))
      end
      if w.ai.state == "hold" and math.abs(w.ai.v) < 0.1 and flatD(q, hw2.X, hw2.Z) < 26 then break end
    end
    drive(w, 6)   -- 停稳以后再等几秒（原来是到了以后掉头时开出桥边的）
    pw = w.root.CFrame.Position
    worstZ = math.max(worstZ, math.abs(pw.Z))
    check(w.ai.state == "hold" and Map.deckAt(pw.X, pw.Z) ~= nil and math.abs(pw.Y - Map.height(pw.X, pw.Z)) < 6 and flatD(pw, pB.x, pB.z) <= 115,
      string.format("车开上了桥面、停在小圈里（%.0f, %.0f, 高 %.1f；桥面 %.1f）", pw.X, pw.Z, pw.Y, Map.height(pw.X, pw.Z)))
    check(worstZ <= DECK.hz - 6 and worstUp > 0.97 and level(w) > 0.97,
      string.format("一路都在桥面里面、车身是正的（离中线最远 %.1f 格，桥面半宽 %.1f；车身最歪 %.2f）", worstZ, DECK.hz, worstUp))
    -- 在桥上硬往桥边开（钉一个桥外面的位置）：到桥边停住，车身中心离桥边至少半个车宽、车身是正的
    local k = newAi("atk", -150, 0, V3(1, 0, 0))
    k.ai.pin, k.ai.hold = true, V3(-110, 0, 70)
    local maxZ, minUp = 0, 1
    for _ = 1, 20 do
      drive(k, 1)
      local q = k.root.CFrame.Position
      maxZ = math.max(maxZ, q.Z)
      minUp = math.min(minUp, level(k))
    end
    local pk = k.root.CFrame.Position
    check(maxZ <= DECK.hz - (vd.W or 10) * 0.5 and Map.deckAt(pk.X, pk.Z) ~= nil and minUp > 0.97,
      string.format("硬往桥边开：在桥边停住（最远到 z = %.1f，桥边 %.1f；车身最歪 %.2f）", maxZ, DECK.hz, minUp))
    -- 停在桥边、面朝外：换个要去的地方还转得过来（原来面朝水就一直卡着）
    k.ai.hold = V3(-200, 0, 0)
    k.ai.state = "go"
    drive(k, 25)
    pk = k.root.CFrame.Position
    check(flatD(pk, -200, 0) < 30 and Map.deckAt(pk.X, pk.Z) ~= nil, string.format("停在桥边的车还能掉头开走（现在在 %.0f, %.0f）", pk.X, pk.Z))
    if k.alive then G.removeEnt(k) end
    -- 从桥旁边的低处往桥面底下开：上不去（不会凭空跳到桥面上）——两栖车在河里游到桥底下、坦克在桥北边的岸坡上
    do
      local bd = VD.get("bmp2")
      local sw = G.newVehicle("atk", "bmp2", G.vehBaseAt(bd, 0, -DECK.hz - 60, V3(0, 0, 1)))
      sw.ai = { state = "go", goal = "B", land = "main", home = sw.root.CFrame.Position, hold = V3(0, 0, 0), pin = true, tgt = nil, seekT = 1e12, aimT = 0,
        stuckT = 0, lastP = sw.root.CFrame.Position, sideT = 0, holdT = R.clock() + 1e6, crew = { name = "AI" }, v = 0, shotN = 0, lastShot = -9, scootT = 0 }
      local y0 = sw.root.CFrame.Position.Y
      local topY, maxZs = y0, -1e9
      for _ = 1, 15 do
        drive(sw, 1)
        local q = sw.root.CFrame.Position
        topY = math.max(topY, q.Y)
        maxZs = math.max(maxZs, q.Z)
      end
      check(bd.amphib == true and y0 > -3 and y0 < 6 and Map.terrain(0, -DECK.hz - 60) < -8,
        string.format("两栖车（BMP-2）浮在河面上（车身中心高 %.1f，河床 %.1f——不沉在水底）", y0, Map.terrain(0, -DECK.hz - 60)))
      check(topY < 6 and maxZs < -DECK.hz - bd.L * 0.4 and sw.root.CFrame.UpVector.Y > 0.97,
        string.format("游到桥底下：车头没探进桥面那一块就停了，没跳上桥面、没翘头（最高 %.1f，桥面 %.1f；最远到 z = %.1f，桥边 %.1f；车身 %.2f）",
          topY, DECK.y, maxZs, -DECK.hz, sw.root.CFrame.UpVector.Y))
      if sw.alive then G.removeEnt(sw) end
      local gx = -200
      local t2 = newAi("atk", gx, -DECK.hz - 30, V3(0, 0, 1))
      t2.ai.pin, t2.ai.hold = true, V3(gx, 0, 0)
      local g0 = Map.terrain(gx, -DECK.hz - 30)
      local top2, maxZ2 = -1e9, -1e9
      for _ = 1, 12 do
        drive(t2, 1)
        local q = t2.root.CFrame.Position
        top2 = math.max(top2, q.Y - vd.H / 2)
        maxZ2 = math.max(maxZ2, q.Z)
      end
      check(g0 < DECK.y - 8 and top2 < g0 + 6 and maxZ2 < -DECK.hz - vd.L * 0.4,
        string.format("坦克在桥北边的岸坡上（地面 %.1f）往桥底下开：车头没探进去就停了（车底最高 %.1f，桥面 %.1f；最远 z = %.1f）", g0, top2, DECK.y, maxZ2))
      if t2.alive then G.removeEnt(t2) end
    end
    -- 再炸断：桥上那辆跟着毁（别处测过）；东边那辆还在东岸桥头——位置还在陆地上、还在大圈里，不用重挑
    G.vpBridgeCollapse(2, nil)
    T.runUntil(function() return G.navPatched == G.navPatches end, 4000, 0.5)
    drive(e2, 3)
    local he2 = e2.ai.hold
    check(he2 ~= nil and Map.isLand(he2.X, he2.Z) and he2.X > DECK.hx, string.format("又断了：东边那辆还守在东岸桥头（%.0f, %.0f）", he2 and he2.X or 0, he2 and he2.Z or 0))
    if w.alive then G.removeEnt(w) end
    if e2.alive then G.removeEnt(e2) end
  end
  -- 从西岸去东岸的点（C 在东岸）：得绕别的桥 / 浅滩
  local dC1 = G.navDist(west, "C")
  check(dC1 ~= nil and dC0 ~= nil and dC1 >= dC0 - 1, "到 C 还走得到（绕别的桥 / 浅滩）：" .. tostring(dC1 and math.floor(dC1)))
  -- 三座桥都断了：两处浅滩还过得去（西岸的车到得了东岸的 C、东岸的车到得了西岸的 A）
  G.vpBridgeCollapse(1, nil)
  G.vpBridgeCollapse(3, nil)
  T.runUntil(function() return G.navPatched == G.navPatches end, 6000, 0.5)
  local wC, eA = G.navDist(west, "C"), G.navDist(east, "A")
  check(wC ~= nil and eA ~= nil and wC >= dC0 - 1, string.format("三座桥都断了：还能从浅滩过河（西岸到 C %s、东岸到 A %s；桥好着时西岸到 C %d）",
    tostring(wC and math.floor(wC)), tostring(eA and math.floor(eA)), math.floor(dC0)))
  G.emit("roundStart")
  T.runUntil(function() return G.navPatched == G.navPatches end, 6000, 0.5)
  local d2 = G.navDist(west, "B")
  check(d2 ~= nil and math.abs(d2 - d0) < 1, "修好以后又走得通（" .. tostring(d2 and math.floor(d2)) .. "）")
end

print("⑦b 弹坑：地表皮盖着的地方不挖体素、记一笔焦痕")
do
  local FD = R.require(RS:FindFirstChild("FortDefs"))
  local SRC = { team = "atk", name = "test" }
  -- 一块开阔的草场（沉满 1 格、坡缓、周围没有房子树）
  local spot
  for gx = -3000, 3000, 131 do
    for gz = -3000, 3000, 117 do
      local h = Map.height(gx, gz)
      if not spot and h > 8 and Map.slope(gx, gz) < 0.1 and Map.voxelSink(gx, gz) == 1 and not Map.bldAt(gx, gz, 40) and #Map.treesNear(gx, gz, 40) == 0 and not Map.onRoad(gx, gz) then
        local clearP = true
        for i = 0, 7 do
          local res = R.workspace:Raycast(V3(gx + math.cos(i * 0.785) * 20, h + 40, gz + math.sin(i * 0.785) * 20), V3(0, -60, 0))
          if res and res.Instance and res.Instance.ClassName ~= "Terrain" then clearP = false end
        end
        if clearP then spot = V3(gx, h, gz) end
      end
    end
  end
  check(spot ~= nil, "找到一块开阔的草场")
  if spot then
    local c0, f0 = #G.craters, #R.terrainFills
    local _, n0 = G.scorchList()
    G.explode(spot + V3(0, 0.5, 0), FD.W.how155, SRC)
    R.run(1.2)
    local list, n1 = G.scorchList()
    local attr = R.workspace:GetAttribute("VpScorch")
    if MESH then
      check(R.workspace:GetAttribute("VpGround") == true, "告诉客户端：带地表图的地面导入了（VpGround）")
      check(#G.craters == c0 and #R.terrainFills == f0, string.format("皮盖着的草场上炸一发 155：体素没挖（坑 %d → %d，地形操作 %d → %d）", c0, #G.craters, f0, #R.terrainFills))
      check(n1 == n0 + 1 and #list >= 1 and math.abs(list[#list].x - spot.X) < 0.01 and type(attr) == "string" and string.match(attr, "^%d+:%d+:") ~= nil,
        "记了一笔焦痕、写在 VpScorch 上（" .. tostring(attr) .. "）")
      G.explode(spot + V3(1.5, 0.5, 1), FD.W.how155, SRC)
      R.run(0.6)
      local _, n2 = G.scorchList()
      check(n2 == n1, "同一处再炸不再记")
      -- 岩石上（皮不盖）：照旧挖体素
      local rock
      for gx = -5200, 5200, 97 do
        for gz = -5200, 5200, 89 do
          if not rock and Map.matName(gx, gz) == "Rock" and Map.voxelSink(gx, gz) == 0 and Map.height(gx, gz) > 8 and Map.slope(gx, gz) < 0.3 and not Map.rockAt(gx, gz, 30) and #Map.treesNear(gx, gz, 30) == 0 then
            rock = V3(gx, Map.height(gx, gz), gz)
          end
        end
      end
      if rock then
        local c1 = #G.craters
        G.explode(rock + V3(0, 0.5, 0), FD.W.how155, SRC)
        R.run(1.2)
        check(#G.craters == c1 + 1, "岩石地上（皮不盖的地方）照旧挖坑")
      end
      -- 新一局：焦痕清掉、局号加一
      local gen0 = tonumber(string.match(attr or "", "^(%d+):")) or -1
      G.emit("roundStart")
      R.run(0.3)
      local list3, n3 = G.scorchList()
      check(#list3 == 0 and n3 == 0 and (R.workspace:GetAttribute("VpScorch") or "") == "", "新一局：焦痕清掉（VpScorch 清空，原来第 " .. gen0 .. " 局）")
    else
      check(R.workspace:GetAttribute("VpGround") == false, "没导入带地表图的地面：VpGround = false")
      check(#G.craters == c0 + 1 and n1 == n0, "没导入皮：照旧挖体素（看得见的就是体素），不记焦痕")
      local cr = G.craters[#G.craters]
      check(cr ~= nil and math.abs(cr.s - (spot.Y - 1)) < 0.01, "坑从体素的地面（比算的地面低 1 格）往下挖")
    end
  end
end

print("⑧ 没有报错")
T.summary()

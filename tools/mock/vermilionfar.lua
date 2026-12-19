-- 《赤桥雪谷》谷外的远景和 Client/HoggarFar.lua（楔形零件拼的远处地形）怎么分工：
--   python3 tools/mock/run.py tools/mock/vermilionfar.lua [noimp=1 不假装导入]
--   导入了雪山的 437 块网格（P_vpm__…）：那一圈（±6144 ~ ±18432）归网格画，HoggarFar 一格都不在里面拼；再往外（网格以外）照旧拼、地面接得上
--   noimp=1：没导入——谷外整个由 HoggarFar 照地形函数拼（山有高度、不是一片平地），每块零件不超过 2048 格、不碰撞
--   两种都查：谷地那一块（体素）里近处不拼；没有报错
-- 模拟器里 Lua 5.4 算得慢：圈数、每圈格数调小（workspace 属性 FarMeshCfg = "圈数,半边格数,远场半边格数"）
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check
local V3 = R.Vector3.new
local NOIMP = TEST_ARGS:match("noimp=1") ~= nil
local VER
do
  local f = assert(io.open(SRC_DIR .. "/ReplicatedStorage/MapVermilion.lua"))
  VER = f:read("a"):match('Map%.TERRAIN_VER = "([^"]+)"')
  f:close()
end

T.wtMode = true
T.mapName = "vermilion"
T.farMesh = true
R.workspace.Terrain:SetAttribute("Baked", "vermilion|" .. tostring(VER))
T.preBoot = function()
  if NOIMP then return end
  local RSx = R.services.ReplicatedStorage
  local FL = R.require(RSx:FindFirstChild("VermilionFlora"))
  local FM = R.require(RSx:FindFirstChild("VermilionFar"))
  local m = R.Instance.new("Model")
  m.Name = "vermilion"
  local function mp(name)
    local p = R.Instance.new("MeshPart")
    p.Name = name
    p.Size = V3(1, 1, 1)
    p.Parent = m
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
  m.Parent = R.workspace
end
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
R.workspace:SetAttribute("FarMeshCfg", "7,6,10")
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 9951, true)
T.runUntil(function() return G.round ~= nil and G.P[me] ~= nil end, 30)
local C = T.C
local Map = C.Map
local HT = Map.HT
local CORE = HT.CORE
local st = C.vpView
check(C.hoggarFarStats ~= nil, "客户端开了远处地形（HoggarFar）")
check(st ~= nil and st.on == true, "VermilionView 开着")

-- 镜头：机库的镜头每帧都在摆，测试的镜头挂在最后一个（RenderStepped 按连接先后跑）
local cam = R.workspace.CurrentCamera
local camAt = nil
R.as("client", function()
  R.RenderStepped:Connect(function()
    if camAt then cam.CFrame = camAt end
  end)
end)
local function folder() return R.workspace:FindFirstChild("HoggarFar") end
local function settle(maxT)
  R.run(1, 1 / 30)
  T.runUntil(function() local x = C.hoggarFarStats() return x.queue == 0 and x.act <= x.target end, maxT or 900)
end
local function stats()
  local s = C.hoggarFarStats()
  return string.format("格子 %d（各圈 %s）、远场 %d、零件 %d、排着的 %d、最细第 %d 圈（要 %d）、出错 %d",
    s.cells, table.concat(s.levels, "/"), s.far, s.parts, s.queue, s.act, s.target, s.errs or 0), s
end

print("① 镜头在谷地上空（红桥上方一千格）")
local h0 = Map.height(0, 0)
camAt = R.CFrame.lookAt(V3(0, h0 + 1000, 0), V3(3000, h0, -3000))
st.camAt = V3(0, h0 + 1000, 0)
R.run(2.5)
T.runUntil(function() return st.mode ~= nil end, 60, 0.1)
if NOIMP then
  check(st.mode == "prim" and C.farTiles == nil, "没导入：没有雪山网格，谷外归 HoggarFar（" .. tostring(st.mode) .. "）")
else
  T.runUntil(function() return C.farTiles ~= nil and C.farTiles.on == true end, 60, 0.1)
  check(st.mode == "mesh" and C.farTiles ~= nil and C.farTiles.on == true, "导入了：雪山那一圈归网格（G.farTiles 开着）")
  check(st.mount == 437, "雪山 437 块都摆上了（" .. tostring(st.mount) .. "）")
end
settle(900)
local line, s = stats()
print("   " .. line)
local f = folder()
check(f ~= nil and f.Parent == R.workspace, "镜头在战场：远处地形摆出来了")
check((s.errs or 0) == 0, "拼的时候没出错（" .. tostring(s.errs) .. "）")
check(s.queue == 0, "该拼的都拼完了")

-- 每块零件：不超过 2048 格、不碰撞、不挡射线、锚住
local bad, n = 0, 0
for _, p in ipairs(f and f:GetChildren() or {}) do
  n = n + 1
  local sz = p.Size
  if sz.X > 2048.01 or sz.Y > 2048.01 or sz.Z > 2048.01 or p.CanCollide or p.CanQuery or p.CanTouch or not p.Anchored then bad = bad + 1 end
end
check(bad == 0, string.format("每块都不超过 2048 格、不碰撞、不挡射线、锚住（%d 块里不合格 %d）", n, bad))

-- 一格格看：在哪儿拼了
local function eachCell(fn)
  for L = 1, s.FL do
    local lev = C.hoggarFarLevel(L)
    for _, cell in pairs(lev.cells) do
      if cell.built and not cell.dying then
        local c = lev.c
        fn(L, cell, cell.i * c, cell.k * c, c)
      end
    end
  end
end
local RING0, RING1 = 6144, 18432
local inRing, outRing, inCoreNear, total = 0, 0, 0, 0
local covered = 0
eachCell(function(L, cell, x0, z0, c)
  total = total + 1
  local x1, z1 = x0 + c, z0 + c
  -- 整格在雪山网格那一圈里（不碰谷地、不出圈）
  local inside = x0 >= -RING1 and x1 <= RING1 and z0 >= -RING1 and z1 <= RING1
  local inValley = x0 >= -RING0 and x1 <= RING0 and z0 >= -RING0 and z1 <= RING0
  local touchValley = x1 > -RING0 and x0 < RING0 and z1 > -RING0 and z0 < RING0
  if inside and not touchValley then inRing = inRing + 1 end
  if not inside then outRing = outRing + 1 end
  if inValley and cell.sunk ~= "far" then inCoreNear = inCoreNear + 1 end
  if C.farTiles and C.farTiles.on and C.farTiles.covers(x0, z0, x1, z1) then covered = covered + 1 end
end)
print(string.format("   拼了 %d 格：雪山那一圈里 %d、圈外 %d、谷地里（不算替身）%d", total, inRing, outRing, inCoreNear))
if NOIMP then
  check(inRing > 20, "没导入：雪山那一圈由 HoggarFar 拼（" .. inRing .. " 格）")
else
  check(inRing == 0 and covered == 0, string.format("导入了：雪山那一圈里一格都不拼（圈里 %d 格、归网格的 %d 格）", inRing, covered))
end
check(outRing > 0, "网格以外（±18432 外面）照旧拼着（" .. outRing .. " 格）")
check(inCoreNear == 0, "谷地那一块（体素）里近处不拼（" .. inCoreNear .. "）")

-- 拼出来的地面：照地形函数（山是有高度的，不是一片平地）
if NOIMP then
  local worst, nP, hiMax = 0, 0, -1e9
  for _, pt in ipairs({ { 9000, 0 }, { -9000, 2000 }, { 0, 12000 }, { 3000, -13000 }, { 14000, 14000 }, { -15000, -9000 } }) do
    local g = C.farGround(pt[1], pt[2])
    local hh = HT.sample(pt[1], pt[2])
    if g then
      nP = nP + 1
      worst = math.max(worst, math.abs(g - hh))
      hiMax = math.max(hiMax, g)
    end
  end
  -- 粗的圈（格子 1024 ~ 2048 格）一格里是斜面，陡山上和地形函数差几百格是正常的：只查「有地面、是山不是平地」
  check(nP == 6, "谷外六处都有地面（" .. nP .. "）")
  check(hiMax > 800, string.format("拼出来的是山（最高的一处 %.0f 格；和地形函数最多差 %.0f 格——粗格子的斜面）", hiMax, worst))
else
  -- 网格以外还有地面；网格那一圈里 HoggarFar 没有（归网格）
  local outN, outHit = 0, 0
  -- （这里远场调小了：半边 10 格 = 20480 格；正式是 44 格 = 九万格）
  for _, pt in ipairs({ { 19500, 0 }, { 0, -19500 }, { -19400, 19400 }, { 19600, 9000 } }) do
    outN = outN + 1
    if C.farGround(pt[1], pt[2]) ~= nil then outHit = outHit + 1 end
  end
  check(outHit == outN, string.format("网格外面的远场都有地面（%d / %d）", outHit, outN))
  -- 网格那一圈里 HoggarFar 自己没有地面（G.farGround 给 nil）：飞机撞地照地形函数算（雪山网格就是照地形函数切的）
  local inHit = 0
  for _, pt in ipairs({ { 9000, 0 }, { -9000, 2000 }, { 0, 12000 }, { 14000, 14000 } }) do
    if C.farGround(pt[1], pt[2]) ~= nil then inHit = inHit + 1 end
  end
  check(inHit == 0, "网格那一圈里 HoggarFar 不给地面（撞地照地形函数；" .. inHit .. "）")
end

print("② 贴着地（坦克）在村子边上")
local gx, gz = 600, -800
local gh = Map.height(gx, gz)
camAt = R.CFrame.lookAt(V3(gx, gh + 8, gz), V3(gx + 400, gh + 20, gz - 800))
st.camAt = V3(gx, gh + 8, gz)
settle(900)
line, s = stats()
print("   " .. line)
check((s.errs or 0) == 0 and s.queue == 0, "贴地：拼完了、没出错")
local nearIn = 0
eachCell(function(L, cell, x0, z0, c)
  local x1, z1 = x0 + c, z0 + c
  if x0 >= CORE.x0 and x1 <= CORE.x1 and z0 >= CORE.z0 and z1 <= CORE.z1 and cell.sunk ~= "far" then nearIn = nearIn + 1 end
end)
check(nearIn == 0, "谷地（体素）里近处的格子不拼（" .. nearIn .. "）")
if not NOIMP then
  local cov2 = 0
  eachCell(function(L, cell, x0, z0, c)
    if C.farTiles.covers(x0, z0, x0 + c, z0 + c) then cov2 = cov2 + 1 end
  end)
  check(cov2 == 0, "贴地：归网格的那一圈里还是一格不拼（" .. cov2 .. "）")
end

print("③ 飞到雪山上空（谷外一万格）")
local ax, az = 11000, -3000
local ah = HT.sample(ax, az)
camAt = R.CFrame.lookAt(V3(ax, ah + 1500, az), V3(0, 0, 0))
st.camAt = V3(ax, ah + 1500, az)
settle(900)
line, s = stats()
print("   " .. line)
check((s.errs or 0) == 0 and s.queue == 0, "雪山上空：拼完了、没出错")
if NOIMP then
  local g = C.farGround(ax, az)
  check(g ~= nil and math.abs(g - ah) < 400, string.format("脚下有地面（拼的 %.0f、地形函数 %.0f）", g or -1, ah))
else
  local cov3, tot3 = 0, 0
  eachCell(function(L, cell, x0, z0, c)
    tot3 = tot3 + 1
    if C.farTiles.covers(x0, z0, x0 + c, z0 + c) then cov3 = cov3 + 1 end
  end)
  check(cov3 == 0, string.format("脚下是雪山网格：HoggarFar 在那一圈里不拼（%d 格里 %d 格）", tot3, cov3))
  check(st.mount == 437, "雪山网格都还在（" .. tostring(st.mount) .. "）")
end

print("④ 没有报错")
T.summary()

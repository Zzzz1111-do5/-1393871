-- 训练场的远处地形（12-01 用户「这个目前远处地型裁剪的太狠了看起来很出戏」）：python3 tools/mock/run.py tools/mock/rangefar.lua
--   训练场的体素只到 ±12288，外面原来是一圈跟着镜头的平地、镜头外三万格就没了：试飞一升高，十来公里外地就断了、露出天。
--   现在镜头进了训练场，Client/HoggarFar.lua 换成训练场那一套（MapRange.FAR_T：缓丘、再往外一圈山）接着拼：
--   ① 大厅里：照战场中间先拼着、收起来
--   ② 试飞的高度到了训练场：换成训练场的地形、摆出来；体素那片（±12288）里不拼；每块零件合规
--   ③ 体素那片外面一直有地面：往外一万四到三万格都拼着；贴着体素那片外面低飞，脚下画出来的高度和训练场的高度函数差得不多
--      （客户端按画出来的撞地，服务器按高度函数、放宽 60 格）
--   ④ 高度函数：±12288 以内一点没变（体素照旧），外面缓丘、作战区再往外是山
--   ⑤ 颜色照体素地形的草地色；回大厅换回战场那一套、收起来；没有报错
--   模拟器里 Lua 5.4 算得慢：圈数、每圈格数调小（workspace 属性 FarMeshCfg = "圈数,半边格数"）
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3 = T.R, T.V3
local check = T.check

T.wtMode = true
T.mapName = "hoggar"
T.farMesh = true
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
R.workspace:SetAttribute("FarMeshCfg", "7,6,18")   -- 12-01 夜：圈数最多 7（一个零件最大 2048 格），第三个数是远场半边格数
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 9171, true)
local C = T.C
check(C.hoggarFarStats ~= nil, "客户端开了远处地形")
local RS = R.services.ReplicatedStorage
local RM = R.require(RS:FindFirstChild("MapRange"))
local cam = R.workspace.CurrentCamera
local camAt = nil
R.as("client", function()
  R.RenderStepped:Connect(function()
    if camAt then cam.CFrame = camAt end
  end)
end)
local function folder() return R.workspace:FindFirstChild("HoggarFar") end
local function stats()
  local s = C.hoggarFarStats()
  return string.format("[%s] 格子 %d（各圈 %s）、零件 %d、排着的 %d、最细第 %d 圈（要 %d）", tostring(s.zone), s.cells, table.concat(s.levels, "/"),
    s.parts, s.queue, s.act, s.target), s
end

print("① 大厅里")
T.runUntil(function() local s = C.hoggarFarStats() return s.cells >= 50 end, 300)
local line, s = stats()
print("   " .. line)
check(s.zone == "battle" and (folder() == nil or folder().Parent == nil), "镜头在大厅：照战场中间先拼着、收起来（" .. tostring(s.zone) .. "）")

print("② 训练场上空（试飞的高度）")
local cx, cz = RM.X, RM.Z
local y0 = RM.ground(cx, cz) + 1500
camAt = R.CFrame.lookAt(V3(cx, y0, cz + 6000), V3(cx, y0 - 600, cz - 20000))
R.run(1, 1 / 30)
T.runUntil(function() local x = C.hoggarFarStats() return x.zone == "range" and x.queue == 0 and x.cells > 0 and x.act <= x.target end, 900)
line, s = stats()
print("   " .. line)
local f = folder()
check(s.zone == "range", "换成了训练场的地形（" .. tostring(s.zone) .. "）")
check(f ~= nil and f.Parent == R.workspace and s.cells > 0, "摆出来了（" .. s.cells .. " 格）")
local bad, n = 0, 0
for _, p in ipairs(f and f:GetChildren() or {}) do
  n = n + 1
  local sz = p.Size
  if sz.X > 2048.01 or sz.Y > 2048.01 or sz.Z > 2048.01 or p.CanCollide or p.CanQuery or p.CanTouch or not p.Anchored then bad = bad + 1 end
end
check(n == s.parts and n > 0 and bad == 0, string.format("零件 %d 块都合规（不超过 2048 格、不碰撞、不挡射线、锚住；不合格 %d）", n, bad))
local CO = RM.FAR_T.CORE
local inCore = 0
for L = 1, s.NL do
  local lev = C.hoggarFarLevel(L)
  for _, cell in pairs(lev.cells) do
    local c = lev.c
    local x0, z0 = cell.i * c, cell.k * c
    if not cell.dying and x0 >= CO.x0 and x0 + c <= CO.x1 and z0 >= CO.z0 and z0 + c <= CO.z1 and cell.sunk ~= "far" then inCore = inCore + 1 end
  end
end
check(inCore == 0, "体素那片（±12288）里近处的几圈不拼（远处的几圈只拼替身；" .. inCore .. "）")

print("③ 体素那片外面一直有地面")
-- 往外几处都拼着地面（测试把圈数、格数调小了：最粗一圈到镜头 ±49152，往外三万格以内）
local miss = 0
for _, d in ipairs({ 14000, 20000, 30000 }) do
  for _, dir in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 0.7, 0.7 } }) do
    local qx, qz = cx + dir[1] * d, cz + dir[2] * d
    local inVox = qx > CO.x0 and qx < CO.x1 and qz > CO.z0 and qz < CO.z1   -- 斜着一万四还在体素那片里（那里是体素、不拼）：不算
    if not inVox and C.farGround(qx, qz) == nil then
      miss = miss + 1
      print(string.format("   没有地面：(%.0f, %.0f)（离训练场中心 %d 格）", dir[1] * d, dir[2] * d, d))
    end
  end
end
check(miss == 0, "往外一万四到三万格都拼着地面（没有的 " .. miss .. " 处）")
-- 贴着体素那片外面低飞：脚下那一片（细的几圈）画出来的高度和训练场的高度函数差得不多——客户端按画出来的撞地，服务器按高度函数、放宽 60 格
local gx, gz = cx + 15500, cz + 800
local gh = RM.ground(gx, gz)
camAt = R.CFrame.lookAt(V3(gx, gh + 60, gz), V3(gx + 800, gh + 20, gz - 400))
R.run(1, 1 / 30)
T.runUntil(function() local x = C.hoggarFarStats() return x.queue == 0 and x.act == 1 end, 900)
line, s = stats()
print("   " .. line)
check(s.act == 1, "低飞：最细的一圈（32 格）拼上了")
local worst, cnt = 0, 0
for i = -6, 6 do
  for k = -6, 6 do
    local x, z = gx + i * 40, gz + k * 40
    local fg = C.farGround(x, z)
    if fg then
      cnt = cnt + 1
      worst = math.max(worst, math.abs(fg - RM.ground(x, z)))
    end
  end
end
check(cnt == 169, "低飞：脚下每个点都有画出来的地面（" .. cnt .. " / 169）")
check(worst < 30, string.format("低飞：脚下画出来的高度和训练场的高度函数差不到 30 格（最多差 %.1f 格）", worst))

print("④ 高度函数")
local same = true
for _, q in ipairs({ { 0, 0 }, { -12000, 12000 }, { 12280, -12280 }, { -9600, -3000 }, { 3000, 3000 } }) do
  if math.abs(RM.farRelief(q[1], q[2])) > 1e-9 then same = false end
end
check(same, "±12288 以内远处起伏是 0（体素那片照旧）")
local hillMax, mtnMax = 0, 0
for a = 0, 31 do
  local ang = a / 32 * math.pi * 2
  for _, r in ipairs({ 15000, 17000, 19000 }) do
    hillMax = math.max(hillMax, RM.farRelief(math.cos(ang) * r, math.sin(ang) * r))
  end
  for _, r in ipairs({ 50000, 60000, 80000 }) do
    mtnMax = math.max(mtnMax, RM.farRelief(math.cos(ang) * r, math.sin(ang) * r))
  end
end
print(string.format("   作战区里的缓丘最高 %.0f 格，外面的山最高 %.0f 格", hillMax, mtnMax))
check(hillMax > 60 and hillMax < 320, "作战区里是缓丘（几十到两三百格）")
check(mtnMax > 1200, "作战区再往外是山（上千格）")

print("⑤ 颜色、回大厅")
local grassN = 0
for _, p in ipairs(f and f:GetChildren() or {}) do
  if p.CFrame.Position.Y > -1000 and p.Material == R.Enum.Material.Grass then grassN = grassN + 1 end
end
check(grassN > 0, "有草地的块（" .. grassN .. "）")
camAt = R.CFrame.new(-200000, 1000, 0)
R.run(1.5, 1 / 30)
line, s = stats()
print("   " .. line)
check(s.zone == "battle" and (folder() == nil or folder().Parent == nil), "回大厅：换回战场那一套、收起来（" .. tostring(s.zone) .. "）")
check(s.errs == 0, "没有出错（" .. s.errs .. "）")
local errs = R.errors or {}
check(#errs == 0, "没有报错（" .. #errs .. "）" .. (errs[1] and ("：" .. tostring(errs[1]):sub(1, 300)) or ""))
if T.fails > 0 then TEST_CODE = 1 end
print(T.fails == 0 and "全部通过" or ("不对 " .. T.fails .. " 条"))

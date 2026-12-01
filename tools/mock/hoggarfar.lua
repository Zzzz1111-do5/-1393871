-- 阿哈加尔的远处地形（Client/HoggarFar.lua：楔形零件拼的三角形，一圈套一圈；12-01 用户截图「远处全是色块、漏出天」）：
--   python3 tools/mock/run.py tools/mock/hoggarfar.lua
--   ① 大厅里（镜头在 x = −200000）：收起来（不画），照战场中间先拼着
--   ② 到了战场外圈：周围都拼上了；每块零件不超过 2048 格（Roblox 上限）、不碰撞、不挡射线、锚住；坦克战场那一块（体素）里不拼
--   ③ 贴着地飞（直升机）：最细的一圈（32 格）拼到了；画出来的地面（G.farGround）和地形函数差得不多；近处有材质、投影子；碎石还在
--   ④ 一路往前飞：脚下一直有地面（没有窟窿）；拼出来的格子没有缝（相邻两格共用的点一样高）
--   ⑤ 一下子换到很远的地方（出生）：先粗后细，很快脚下就有；回大厅收起来；没有报错
--   模拟器里 Lua 5.4 算得慢：圈数、每圈格数调小（workspace 属性 FarMeshCfg = "圈数,半边格数"）
local T = dofile(MOCK_DIR .. "/common.lua")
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
R.workspace:SetAttribute("FarMeshCfg", "7,8,12")   -- 第三个数：远场半边格数（12-01 夜：远场改成一格一块斜板，正式是 40 / 32 格）
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 9101, true)
local C = T.C
check(C.hoggarFarStats ~= nil, "客户端开了远处地形")
local cam = R.workspace.CurrentCamera
local camAt = nil
-- 菜单、机库的镜头每帧都在摆：测试的镜头挂在最后一个（RenderStepped 按连接先后跑）
R.as("client", function()
  R.RenderStepped:Connect(function()
    if camAt then cam.CFrame = camAt end
  end)
end)
local function folder() return R.workspace:FindFirstChild("HoggarFar") end
local function stats()
  local s = C.hoggarFarStats()
  return string.format("格子 %d（各圈 %s）、零件 %d（空着的 %d）、排着的 %d、拼过 %d、最细第 %d 圈（要 %d）、要收的 %d",
    s.cells, table.concat(s.levels, "/"), s.parts, s.free, s.queue, s.built, s.act, s.target, s.dying), s
end
local HT = C.Map.HT
local CORE = HT.CORE

print("① 大厅里")
T.runUntil(function() local s = C.hoggarFarStats() return s.cells >= 100 end, 300)
local line, s = stats()
print("   " .. line)
check(s.cells >= 100, "照战场中间先拼了（" .. s.cells .. " 格）")
check(folder() == nil or folder().Parent == nil, "镜头在大厅：收起来（不画）")

print("② 战场外圈")
camAt = R.CFrame.lookAt(V3(15000, 600, 2000), V3(15000, 100, -6000))
R.run(1, 1 / 30)
T.runUntil(function() local x = C.hoggarFarStats() return x.queue == 0 and x.act <= x.target end, 900)
line, s = stats()
print("   " .. line)
local f = folder()
check(f ~= nil and f.Parent == R.workspace, "到了战场：摆出来")
check(s.queue == 0 and s.act <= s.target, "该拼的都拼完了、细到要的那一圈（第 " .. s.act .. " 圈）")
local bad, n, big = 0, 0, 0
for _, p in ipairs(f and f:GetChildren() or {}) do
  n = n + 1
  local sz = p.Size
  if sz.X > 2048.01 or sz.Y > 2048.01 or sz.Z > 2048.01 or p.CanCollide or p.CanQuery or p.CanTouch or not p.Anchored then bad = bad + 1 end
  if p:FindFirstChildOfClass("SpecialMesh") then big = big + 1 end
end
check(n == s.parts and n > 0, string.format("零件数对得上（%d / %d）", n, s.parts))
check(bad == 0, "每块都不超过 2048 格、不碰撞、不挡射线、锚住（不合格 " .. bad .. "）")
-- 坦克战场里（体素）：近处的几圈不拼；离镜头远的几圈拼一份替身（12-01：Roblox 远了不画体素，原来那片是窟窿）——
--   替身只在远的几圈（内圈半边 ≥ 3000 格），而且不冒出地面（替身格子的顶点都不比地形函数高）
-- 服务器还在后台写体素时（workspace 属性 TerrainBusy）那一块里整片是沉下去的垫底；这里查的是写完以后：等它写完
--   （模拟器里后台写得慢，两分钟还没写完就直接算写完——客户端每帧看这个属性）
if R.workspace:GetAttribute("TerrainBusy") then
  T.runUntil(function() return not R.workspace:GetAttribute("TerrainBusy") end, 120)
  if R.workspace:GetAttribute("TerrainBusy") then R.workspace:SetAttribute("TerrainBusy", nil) end
  R.run(1, 1 / 30)
  T.runUntil(function() local x = C.hoggarFarStats() return x.queue == 0 and x.act <= x.target end, 900)
  line, s = stats()
  print("   体素写完以后：" .. line)
end
local inCore, standIn, poke = 0, 0, 0
local pokeMax = 0
for L = 1, s.NL do
  local lev = C.hoggarFarLevel(L)
  local inner = (L > 1) and (C.hoggarFarLevel(L - 1).n * C.hoggarFarLevel(L - 1).c) or 0
  for _, cell in pairs(lev.cells) do
    local c = lev.c
    local x0, z0 = cell.i * c, cell.k * c
    if not cell.dying and x0 >= CORE.x0 and x0 + c <= CORE.x1 and z0 >= CORE.z0 and z0 + c <= CORE.z1 and not R.workspace:GetAttribute("TerrainBusy") then
      if cell.sunk == "far" and inner >= 3000 then
        standIn = standIn + 1
        if cell.built and cell.h then
          local hs = { { x0, z0 }, { x0 + c, z0 }, { x0, z0 + c }, { x0 + c, z0 + c } }
          for j = 1, 4 do
            -- 正好在体素那一块边线上的顶点不沉（跟外面的格子共用、要接得上：那儿本来就是体素和远处网格的交界），不算
            local onEdge = hs[j][1] <= CORE.x0 or hs[j][1] >= CORE.x1 or hs[j][2] <= CORE.z0 or hs[j][2] >= CORE.z1
            local over = cell.h[j] - C.Map.height(hs[j][1], hs[j][2])
            if not onEdge and over > 0.5 then
              poke = poke + 1
              pokeMax = math.max(pokeMax, over)
            end
          end
        end
      else
        inCore = inCore + 1
      end
    end
  end
end
check(inCore == 0, "体素那一块里近处的几圈不拼（" .. inCore .. "）")
check(standIn > 0 and poke == 0, string.format("远处的几圈在体素那一块里拼了替身（%d 格），都不冒出地面（冒出来的顶点 %d 个，最多高出 %.1f 格）", standIn, poke, pokeMax))
-- 远处：镜头往外看几万格都有地面
local farMiss = 0
for _, d in ipairs({ 4000, 9000, 14000 }) do
  for _, dir in ipairs({ { 1, 0 }, { 0, 1 }, { 0, -1 }, { 0.7, 0.7 } }) do
    if C.farGround(15000 + dir[1] * d, 2000 + dir[2] * d) == nil then farMiss = farMiss + 1 end
  end
end
check(farMiss == 0, "往外几千到一万多格都有地面（没有的 " .. farMiss .. " 处）")

print("③ 贴着地飞")
local gx, gz = 15300, 1500
local gh = C.Map.height(gx, gz)
camAt = R.CFrame.lookAt(V3(gx, gh + 60, gz), V3(gx + 400, gh + 20, gz - 800))
R.run(1, 1 / 30)
T.runUntil(function() local x = C.hoggarFarStats() return x.queue == 0 and x.act == 1 end, 900)
line, s = stats()
print("   " .. line)
check(s.act == 1, "最细的一圈（32 格）拼上了")
-- 画出来的地面和地形函数：脚下一片按格点比
local worst, below, cnt = 0, 0, 0
for i = -6, 6 do
  for k = -6, 6 do
    local x, z = gx + i * 23.7, gz + k * 23.7
    local fg = C.farGround(x, z)
    if fg then
      cnt = cnt + 1
      local d = fg - C.Map.height(x, z)
      if d < below then below = d end
      if math.abs(d) > worst then worst = math.abs(d) end
    end
  end
end
print(string.format("   画出来的地面 − 地形函数：最多差 %.1f 格，最低低 %.1f 格（%d 个点）", worst, -below, cnt))
check(cnt == 169, "脚下每个点都有画出来的地面（" .. cnt .. " / 169）")
check(below > -25, "画出来的地面不会比地形函数低很多（最多低 " .. string.format("%.1f", -below) .. " 格）")
-- 拼出来的格子：相邻两格共用的点一样高（没有缝）
local lev1 = C.hoggarFarLevel(1)
local seam = 0
for _, cell in pairs(lev1.cells) do
  if cell.built and not cell.sunk then
    local right = lev1.cells[(cell.i + 1 + 1048576) * 2097152 + (cell.k + 1048576)]
    if right and right.built and not right.sunk then
      if math.abs(cell.h[2] - right.h[1]) > 1e-6 or math.abs(cell.h[4] - right.h[3]) > 1e-6 then seam = seam + 1 end
    end
  end
end
check(seam == 0, "相邻的格子共用的点一样高（不一样的 " .. seam .. "）")
local mats, shadow = {}, 0
f = folder()
for _, p in ipairs(f and f:GetChildren() or {}) do
  if p.CFrame.Position.Y > -1000 then
    mats[p.Material.Name] = (mats[p.Material.Name] or 0) + 1
    if p.CastShadow then shadow = shadow + 1 end
  end
end
local ml = {}
for k, v in pairs(mats) do table.insert(ml, k .. " " .. v) end
table.sort(ml)
print("   材质：" .. table.concat(ml, "、"))
check(shadow > 0, "近处投影子（" .. shadow .. " 块）")
-- 地上的碎石（Client/Pebbles.lua）：镜头贴着地时周围撒着
T.runUntil(function() local p = C.pebbleStats and C.pebbleStats() return p and p.queue == 0 and p.cells > 100 end, 120)
local pb = C.pebbleStats and C.pebbleStats() or {}
print(string.format("   碎石：格子 %s、石子 %s、零件池 %s", tostring(pb.cells), tostring(pb.shown), tostring(pb.pool)))
check((pb.cells or 0) > 100 and (pb.shown or 0) > 0 and (pb.pool or 0) <= 2600, "贴着地：周围撒着碎石")

print("④ 一路往前飞")
local holes = 0
for _ = 1, 20 do
  gx = gx + 120
  gh = C.Map.height(gx, gz)
  camAt = R.CFrame.lookAt(V3(gx, gh + 60, gz), V3(gx + 400, gh + 20, gz - 800))
  R.run(0.5, 1 / 30)
  if C.farGround(gx, gz) == nil then holes = holes + 1 end
end
line, s = stats()
print("   " .. line)
check(holes == 0, "往前飞十秒：脚下一直有地面（没有的帧 " .. holes .. "）")

print("⑤ 一下子换个地方、回大厅、报错")
camAt = R.CFrame.lookAt(V3(-40000, 2400, 30000), V3(-40000, 1800, 26000))
R.run(0.3, 1 / 30)
T.runUntil(function() return C.farGround(-40000, 30000) ~= nil end, 60)
check(C.farGround(-40000, 30000) ~= nil, "换到四万格外：很快脚下就有地面（先拼粗的）")
T.runUntil(function() local x = C.hoggarFarStats() return x.queue == 0 and x.act <= x.target end, 900)
line, s = stats()
print("   " .. line)
check(s.parts < 20000, "零件总数不多（" .. s.parts .. "）")
camAt = nil
T.runUntil(function() return folder() == nil or folder().Parent == nil end, 10)
check(folder() == nil or folder().Parent == nil, "回大厅：收起来")
s = C.hoggarFarStats()
check(s.errs == 0, "没有出错（" .. s.errs .. "）")
local errs = R.errors or {}
check(#errs == 0, "没有报错（" .. #errs .. "）" .. (errs[1] and ("：" .. tostring(errs[1]):sub(1, 300)) or ""))
if T.fails > 0 then TEST_CODE = 1 end
print(T.fails == 0 and "全部通过" or ("不对 " .. T.fails .. " 条"))

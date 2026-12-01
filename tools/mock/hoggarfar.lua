-- 阿哈加尔的远处地形网格（Client/HoggarFar.lua，12-01 用户「整个做到65kmx65km」「我永远看不到地图的边界」）：python3 tools/mock/run.py tools/mock/hoggarfar.lua
--   ① 大厅里（镜头在 x = −200000）：网格收起来（不画），照战场中间先算着
--   ② 到了战场外圈（坦克战场那一块外面）：周围一圈块都有了；每个 MeshPart 不超过 2048 × 2048 × 2048（Roblox 上限）、不碰撞、不挡射线
--   ③ 贴着地飞（直升机）：脚下那块拆成小块（格点 8、16 格，按材质分开、投影子），远处的稀；换的时候旧的那份一直在（没有窟窿）
--   ④ 可改的网格用完都复制成固定大小的、删掉了（Roblox 客户端可改网格的内存只够八份左右）；没有报错
--   模拟器里 Lua 5.4 算得慢：K、半径调小（workspace 属性 FarMeshCfg）
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check

T.wtMode = true
T.mapName = "hoggar"
T.farMesh = true
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
R.workspace:SetAttribute("FarMeshCfg", "16,7000,8192")
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 9101, true)
local C = T.C
check(C.hoggarFarStats ~= nil, "客户端开了远处地形网格")
local cam = R.workspace.CurrentCamera
local camAt = nil
-- 菜单、机库的镜头每帧都在摆：测试的镜头挂在最后一个（RenderStepped 按连接先后跑）
R.as("client", function()
  R.RenderStepped:Connect(function()
    if camAt then cam.CFrame = camAt end
  end)
end)
local function folder() return R.workspace:FindFirstChild("HoggarFar") end

print("① 大厅里")
T.runUntil(function() local s = C.hoggarFarStats() return s.tiles >= 4 end, 240)
local s = C.hoggarFarStats()
print(string.format("   块 %d、网格 %d、零件 %d、三角形 %d、排着的活 %d、做完 %d、失败 %d", s.tiles, s.nodes, s.parts, s.tris, s.queue, s.built, s.fails))
check(s.tiles >= 4, "照战场中间先算了几块（" .. s.tiles .. "）")
check(R.workspace:FindFirstChild("HoggarFar") == nil, "镜头在大厅：网格收起来（不画）")
local live0 = R.editLive or 0   -- 别的模块（瞄具、座舱……）留着的可改网格

print("② 战场外圈")
camAt = R.CFrame.lookAt(V3(15000, 600, 2000), V3(15000, 100, -6000))
R.run(1, 1 / 30)
print("   镜头：" .. tostring(cam.CFrame.Position) .. "（" .. tostring(C.Map.Zones.of(cam.CFrame.Position.X, cam.CFrame.Position.Z)) .. "）")
T.runUntil(function() local x = C.hoggarFarStats() return x.tiles >= 40 and x.queue == 0 end, 600)
s = C.hoggarFarStats()
print(string.format("   块 %d、网格 %d、零件 %d、三角形 %d、排着的活 %d、做完 %d、失败 %d", s.tiles, s.nodes, s.parts, s.tris, s.queue, s.built, s.fails))
local f = folder()
check(f ~= nil and f.Parent == R.workspace, "到了战场：网格摆出来")
check(s.tiles >= 40 and s.fails == 0, string.format("周围一圈块都有了（%d 块），没有失败", s.tiles))
local bad, n, nearCore = 0, 0, 0
local HT = C.Map.HT
for _, p in ipairs(f and f:GetChildren() or {}) do
  n = n + 1
  local sz = p.Size
  if sz.X > 2048.01 or sz.Y > 2048.01 or sz.Z > 2048.01 or p.CanCollide or p.CanQuery or p.CanTouch or not p.Anchored then bad = bad + 1 end
  local c = p.CFrame.Position
  if c.X > HT.CORE.x0 + 1 and c.X < HT.CORE.x1 - 1 and c.Z > HT.CORE.z0 + 1 and c.Z < HT.CORE.z1 - 1 and not R.workspace:GetAttribute("TerrainBusy") then nearCore = nearCore + 1 end
end
local nb, badB = 0, 0
for _, p in ipairs(f and f:GetChildren() or {}) do
  if p.Name == "FarBlock" then
    nb = nb + 1
    if p.Size.X > 2048 or p.Size.Y > 2048 or p.Size.Z > 2048 or p.CanCollide or p.CanQuery then badB = badB + 1 end
  end
end
n = n - nb
check((s.blocks or 0) > 0 and nb == s.blocks and badB == 0, string.format("网格外面一圈远处的色块（%d 块；不合格 %d）：飞得高也看得到整张图", nb, badB))
check(n == s.parts and n > 0, string.format("零件数对得上（%d / %d）", n, s.parts))
check(bad == 0, "每块都不超过 2048 格、不碰撞、不挡射线、锚住（不合格 " .. bad .. "）")
check(nearCore == 0, "体素写完了：坦克战场那一块里没有网格（" .. nearCore .. "）")
check((R.editLive or 0) <= live0, "可改的网格都删了（还剩 " .. tostring(R.editLive) .. " 份，原来别的模块的 " .. live0 .. " 份）")

print("③ 贴着地飞")
local gx, gz = 15300, 1500
local gh = C.Map.height(gx, gz)
camAt = R.CFrame.lookAt(V3(gx, gh + 60, gz), V3(gx + 400, gh + 20, gz - 800))
local before = s.nodes
R.run(1, 1 / 30)
T.runUntil(function() local x = C.hoggarFarStats() return x.nodes > before + 6 and x.queue == 0 end, 900)
s = C.hoggarFarStats()
print(string.format("   块 %d、网格 %d、零件 %d、三角形 %d、排着的活 %d、做完 %d、失败 %d", s.tiles, s.nodes, s.parts, s.tris, s.queue, s.built, s.fails))
check(s.nodes > s.tiles, string.format("脚下的块拆成了小块（网格 %d > 块 %d）", s.nodes, s.tiles))
local mats, shadow = {}, 0
f = folder()
for _, p in ipairs(f and f:GetChildren() or {}) do
  if p.Name ~= "FarBlock" then
    mats[p.Material.Name] = (mats[p.Material.Name] or 0) + 1
    if p.CastShadow then shadow = shadow + 1 end
  end
end
local ml = {}
for k, v in pairs(mats) do table.insert(ml, k .. " " .. v) end
table.sort(ml)
print("   材质：" .. table.concat(ml, "、"))
check(shadow > 0 and (#ml >= 2), "近处按材质分开、投影子（投影子的 " .. shadow .. " 块）")
-- 地上的碎石（Client/Pebbles.lua）：镜头贴着地时周围撒着
T.runUntil(function() local p = C.pebbleStats and C.pebbleStats() return p and p.queue == 0 and p.cells > 100 end, 120)
local pb = C.pebbleStats and C.pebbleStats() or {}
print(string.format("   碎石：格子 %s、石子 %s、零件池 %s", tostring(pb.cells), tostring(pb.shown), tostring(pb.pool)))
check((pb.cells or 0) > 100 and (pb.shown or 0) > 0 and (pb.pool or 0) <= 2600, "贴着地：周围撒着碎石")
check((R.editLive or 0) <= live0, "可改的网格都删了（还剩 " .. tostring(R.editLive) .. " 份，原来别的模块的 " .. live0 .. " 份）")
-- 一路往前飞：每一帧镜头脚下都有网格（旧的那份一直摆着，新的算好了才换）
local holes = 0
for step = 1, 20 do
  gx = gx + 150
  gh = C.Map.height(gx, gz)
  camAt = R.CFrame.lookAt(V3(gx, gh + 60, gz), V3(gx + 400, gh + 20, gz - 800))
  R.run(0.5, 1 / 30)
  local ix, iz = math.floor(gx / 2048), math.floor(gz / 2048)
  local any = false
  for _, p in ipairs(folder() and folder():GetChildren() or {}) do
    local c, sz = p.CFrame.Position, p.Size
    if p.Name ~= "FarBlock" and math.abs(c.X - gx) <= sz.X / 2 + 1 and math.abs(c.Z - gz) <= sz.Z / 2 + 1 then any = true break end
  end
  if not any then holes = holes + 1 end
end
check(holes == 0, "往前飞十秒：脚下一直有网格（没有的帧 " .. holes .. "）")

print("④ 回大厅、报错")
camAt = nil
T.runUntil(function() return folder() == nil end, 10)
check(folder() == nil, "回大厅：网格收起来")
s = C.hoggarFarStats()
check(s.fails == 0 and s.budgetHit == 0, "没有失败、没有碰到内存预算（失败 " .. s.fails .. "）")
local errs = R.errors or {}
check(#errs == 0, "没有报错（" .. #errs .. "）" .. (errs[1] and ("：" .. tostring(errs[1]):sub(1, 300)) or ""))
local ok = T.summary and T.summary() or nil
if T.fails > 0 then TEST_CODE = 1 end
print(T.fails == 0 and "全部通过" or ("不对 " .. T.fails .. " 条"))

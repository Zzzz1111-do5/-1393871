-- 远处地形「太阳挪了只重新上色」（12-02 卡顿排查）：python3 tools/mock/run.py tools/mock/farshade.lua
--   太阳每转过 4° 左右，拼好的格子原来整格重拼一遍（重算三角形、改尺寸、挪位置）；现在只重新上色（HoggarFar.lua 的 cellRecolor）——
--   ① 太阳挪了：走的是只上色那条路（recolors 涨了），零件的位置、大小一点没动
--   ② 颜色和整格重拼出来的一模一样（把所有格子再整格拼一遍，逐块零件比颜色）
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
R.workspace:SetAttribute("FarMeshCfg", "7,8,12")
R.workspace:SetAttribute("FarSunDir", V3(0.3, 0.8, 0.2))
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 9102, true)
local C = T.C
local cam = R.workspace.CurrentCamera
local camAt = R.CFrame.lookAt(V3(14000, 2200, 3000), V3(14000, 400, -6000))
R.as("client", function()
  R.RenderStepped:Connect(function() if camAt then cam.CFrame = camAt end end)
end)
-- 拼满：队列清空
T.runUntil(function() local s = C.hoggarFarStats() return s.cells > 50 and s.queue == 0 end, 120)
R.run(1)
local s0 = C.hoggarFarStats()
check(s0.cells > 50 and s0.queue == 0, "拼满了（" .. s0.cells .. " 格）")
local folder = R.workspace:FindFirstChild("HoggarFar")
local function snap()
  local t = {}
  for _, p in ipairs(folder:GetChildren()) do
    if p:IsA("BasePart") then
      local cf, sz, c = p.CFrame, p.Size, p.Color
      t[p] = { x = cf.Position.X, y = cf.Position.Y, z = cf.Position.Z, sx = sz.X, sy = sz.Y, sz = sz.Z, r = c.R, g = c.G, b = c.B }
    end
  end
  return t
end
local A = snap()
-- ① 太阳挪 10°
R.workspace:SetAttribute("FarSunDir", V3(0.45, 0.78, 0.1))
local r0 = s0.recolors or 0
T.runUntil(function() local s = C.hoggarFarStats() return (s.recolors or 0) > r0 + s0.cells * 0.9 and s.queue == 0 end, 120)
R.run(0.5)
local s1 = C.hoggarFarStats()
local B = snap()
local moved, recol = 0, 0
for p, a in pairs(A) do
  local b = B[p]
  if b then
    if math.abs(a.x - b.x) + math.abs(a.y - b.y) + math.abs(a.z - b.z) > 1e-6 or math.abs(a.sx - b.sx) + math.abs(a.sy - b.sy) + math.abs(a.sz - b.sz) > 1e-6 then moved = moved + 1 end
    if math.abs(a.r - b.r) + math.abs(a.g - b.g) + math.abs(a.b - b.b) > 1e-6 then recol = recol + 1 end
  end
end
check((s1.recolors or 0) - r0 >= s0.cells * 0.9, string.format("① 太阳挪了：只重新上色的格子 %d 个（一共 %d 格）", (s1.recolors or 0) - r0, s0.cells))
check(recol > 0, "① 颜色变了（" .. recol .. " 块零件）")
check(moved == 0, "① 零件的位置、大小一点没动（动了 " .. moved .. " 块）")
-- ② 再整格拼一遍，颜色应该和只上色的一样
C.hoggarFarRebuildAll()
T.runUntil(function() return C.hoggarFarStats().queue == 0 end, 120)
R.run(0.5)
local D = snap()
local diff, n = 0, 0
for p, b in pairs(B) do
  local d = D[p]
  if d then
    n = n + 1
    if math.abs(b.r - d.r) + math.abs(b.g - d.g) + math.abs(b.b - d.b) > 1e-6 then diff = diff + 1 end
  end
end
check(n > 100 and diff == 0, string.format("② 整格重拼出来的颜色一样（比了 %d 块，不一样的 %d 块）", n, diff))
local errs = R.errors or {}
check(#errs == 0, "没有报错（" .. #errs .. "）" .. (errs[1] and ("：" .. tostring(errs[1]):sub(1, 300)) or ""))
if T.fails > 0 then TEST_CODE = 1 end
T.summary()

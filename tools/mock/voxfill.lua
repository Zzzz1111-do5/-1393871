-- 服务器后台写体素地形时（地点文件没烘焙：workspace 属性 TerrainBusy）远处地形在体素区里怎么垫（Client/HoggarFar.lua voxProbe / voxState）
--   12-02 用户「开飞机我会看见地图区块没加载出来」：原来写着的时候整片体素区底下垫一层沉下去的替身，没写到的块看着就是一块块凹坑。
--   python3 tools/mock/run.py tools/mock/voxfill.lua
--   ① 体素区上空、地形还在写、一块都没写好：镜头底下的格子照真高度画（sunk = false），没有沉下去的替身
--   ② 镜头底下那几块写好了（模拟器：在那里写体素）：几秒内那几块让给体素（不拼）；离得远、还没写的照旧真高度
--   ③ 写完了（TerrainBusy 没了）：体素区里只剩离得远的沉下去的替身，没有照真高度画的格子
--   ④ 开着流式加载：送到的块让给体素，没送到的照真高度垫；⑤ 内存紧、送到的块又被卸掉：复查出来、照真高度垫上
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
T.runUntil(function() return G.worldReady end, 900)
-- 后台写地形停掉（模拟器里慢、写到哪不好控制）：这里自己定「写了哪些块」
local World = R.require(R.services.ServerScriptService:FindFirstChild("Main"):FindFirstChild("World"))
World.bgGen = World.bgGen + 1
T.runUntil(function() return R.workspace:GetAttribute("TerrainBusy") == nil end, 300)
T.join("P1", 9101, true)
local C = T.C
local cam = R.workspace.CurrentCamera
local camAt = nil
R.as("client", function()
  R.RenderStepped:Connect(function()
    if camAt then cam.CFrame = camAt end
  end)
end)
local HT = C.Map.HT
local CORE = HT.CORE
local function inCore(cell, c)
  local x0, z0 = cell.i * c, cell.k * c
  return x0 >= CORE.x0 and x0 + c <= CORE.x1 and z0 >= CORE.z0 and z0 + c <= CORE.z1
end
-- 体素区里的格子：照真高度画的（sunk == false）、沉下去的替身（"far"）各几格；某个点上面有没有格子
local function census(px, pz)
  local nTrue, nFar, under = 0, 0, {}
  for L = 1, 7 do
    local lev = C.hoggarFarLevel(L)
    if lev and lev.cells then
      for _, cell in pairs(lev.cells) do
        if not cell.dying and inCore(cell, lev.c) then
          if cell.sunk == false then nTrue = nTrue + 1 elseif cell.sunk == "far" then nFar = nFar + 1 end
          if px then
            local x0, z0 = cell.i * lev.c, cell.k * lev.c
            if px >= x0 and px < x0 + lev.c and pz >= z0 and pz < z0 + lev.c then table.insert(under, { L = L, sunk = cell.sunk }) end
          end
        end
      end
    end
  end
  return nTrue, nFar, under
end
local function settle()
  R.run(1, 1 / 30)
  T.runUntil(function() local s = C.hoggarFarStats() return s.queue == 0 end, 900)
end

print("① 地形在写、一块都没写好")
R.voxBoxes = {}
R.workspace:SetAttribute("TerrainBusy", true)
camAt = R.CFrame.lookAt(V3(300, 1500, 300), V3(300, 100, -3000))
settle()
local nT, nF, under = census(300, 300)
print(string.format("   体素区里照真高度画的 %d 格、沉下去的替身 %d 格；镜头底下：%d 格", nT, nF, #under))
check(nT > 50, "体素区里的格子照真高度画（" .. nT .. " 格）")
local bad = 0
for _, u in ipairs(under) do if u.sunk ~= false then bad = bad + 1 end end
check(#under >= 1 and bad == 0, "镜头底下没有沉下去的替身（" .. #under .. " 格，" .. bad .. " 格是沉的）")

print("② 镜头底下的 3 × 3 块写好了")
for cx = 0, 2 do
  for cz = 0, 2 do
    local x0, z0 = cx * 256, cz * 256
    local lo, hi = math.huge, -math.huge
    for i = 0, 4 do
      for k = 0, 4 do
        local h = C.Map.height(x0 + i * 64, z0 + k * 64)
        lo, hi = math.min(lo, h), math.max(hi, h)
      end
    end
    R.voxBox(V3(x0, math.floor((lo - 24) / 4) * 4, z0), V3(x0 + 256, math.ceil((hi + 8) / 4) * 4, z0 + 256))
  end
end
R.run(6, 1 / 30)
settle()
nT, nF, under = census(384, 384)
print(string.format("   体素区里照真高度画的 %d 格、沉下去的替身 %d 格；写好的那一片中间：%d 格", nT, nF, #under))
local trueThere = 0
for _, u in ipairs(under) do if u.sunk == false then trueThere = trueThere + 1 end end
check(trueThere == 0, "写好的块里不再照真高度画（还有 " .. trueThere .. " 格）")
check(nT > 50, "别处还没写的照旧照真高度画（" .. nT .. " 格）")

print("③ 写完了")
R.workspace:SetAttribute("TerrainBusy", nil)
settle()
nT, nF = census()
print(string.format("   体素区里照真高度画的 %d 格、沉下去的替身 %d 格", nT, nF))
check(nT == 0, "写完了：体素区里没有照真高度画的格子（" .. nT .. "）")
check(nF > 0, "离得远的照旧垫沉下去的替身（" .. nF .. " 格）")
print("④ 开着流式加载（地形写完了）：送到的块让给体素，没送到的照真高度垫")
C.streaming = true
settle()
R.run(3, 1 / 30)
settle()
nT, nF, under = census(384, 384)
local there = 0
for _, u in ipairs(under) do if u.sunk == false then there = there + 1 end end
print(string.format("   体素区里照真高度画的 %d 格、沉下去的替身 %d 格；送到的那一片中间照真高度画的 %d 格", nT, nF, there))
check(nT > 50 and there == 0, "没送到的照真高度画（" .. nT .. " 格），送到的那一片不画（" .. there .. "）")

print("⑤ 内存紧、那几块被卸掉了：几秒内复查出来、照真高度垫上")
R.voxBoxes = {}
R.run(6, 1 / 30)
settle()
nT, nF, under = census(384, 384)
there = 0
for _, u in ipairs(under) do if u.sunk == false then there = there + 1 end end
print(string.format("   卸掉的那一片中间照真高度画的 %d 格（一共 %d 格）", there, #under))
check(#under >= 1 and there == #under, "卸掉的块又照真高度垫上了（" .. there .. " / " .. #under .. "）")
C.streaming = false

local errs = R.errors or {}
check(#errs == 0, "没有报错（" .. #errs .. "）" .. (errs[1] and ("：" .. tostring(errs[1]):sub(1, 300)) or ""))
if T.fails > 0 then TEST_CODE = 1 end
print(T.fails == 0 and "全部通过" or ("不对 " .. T.fails .. " 条"))

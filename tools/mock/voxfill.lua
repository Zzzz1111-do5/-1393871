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

print("⑥ 整片体素区都送到了（六千多块）、镜头旁边两千来格外那几块被卸掉：一两秒内查出来、照真高度垫上")
--   （12-02：原来写好了的块六千多块轮着复查、一秒 40 块，一圈两分多钟；镜头 VOX_D 以内不垫替身，那几块就一直露着空。现在镜头附近的每帧先查几块）
do
  local CH = 256
  local all = 0
  R.voxBoxes = {}
  for cx = math.floor(CORE.x0 / CH), math.ceil(CORE.x1 / CH) - 1 do
    for cz = math.floor(CORE.z0 / CH), math.ceil(CORE.z1 / CH) - 1 do
      R.voxBoxes[cx * 100000 + cz] = { { cx * CH, -4000, cz * CH, cx * CH + CH, 6000, cz * CH + CH } }
      all = all + 1
    end
  end
  local VD = C.hoggarFarVoxDone
  T.runUntil(function() local n = VD and VD() or 0 return n >= all end, 60, 1 / 30)
  settle()
  local nOk = VD and VD() or 0
  check(nOk >= all, string.format("整片都送到了（%d / %d 块）", nOk, all))
  local nT0 = census()
  -- 镜头 (300, 1500, 300)；卸掉 (9..11, 0..2) 这 3 × 3 块：中心 (2560, 384)，离镜头两千两百多格（VOX_D 3000 以内，不垫替身的那一圈）
  for cx = 9, 11 do
    for cz = 0, 2 do R.voxBoxes[cx * 100000 + cz] = nil end
  end
  local t0 = R.clock()
  local tFound = nil
  local _, _, lost0 = VD()
  local ok = T.runUntil(function()
    local _, _, lost = VD()
    if not tFound and lost >= lost0 + 9 then tFound = R.clock() - t0 end
    local _, _, u = census(2560, 384)
    if #u == 0 then return false end
    for _, x in ipairs(u) do if x.sunk ~= false then return false end end
    return true
  end, 20, 1 / 30)
  local dt = R.clock() - t0
  local _, _, u = census(2560, 384)
  local _, _, nearLost = VD()
  print("   镜头附近那一轮查出来卸了的块：" .. tostring(nearLost) .. "；九块都查出来用了 " .. tostring(tFound and string.format("%.1f", tFound) or "?") .. " 秒")
  print(string.format("   卸掉以后 %.1f 秒（模拟，每秒 30 帧）那一片中间照真高度画上了（%d 格；体素区里本来照真高度画的 %d 格）", dt, #u, nT0))
  check(ok and dt < 6, string.format("镜头附近卸掉的块几秒内就垫上了（%.1f 秒；原来六千多块轮着查，轮一圈两分多钟）", dt))
end

print("⑦ 镜头附近一块整块被炸低 14 格（核爆坑那么深；Map.height 不知道有坑）：不能当成「被卸了」、在坑上盖一块原高度的板")
do
  local VD = C.hoggarFarVoxDone
  local PL = C.Map.PLAIN or 12
  -- 找镜头 (300, 300) 附近、取样点高出最低处 20 格以上的一块（低洼处见 ⑧）
  local pick = nil
  for r = 1, 6 do
    for cx = 1 - r, 1 + r do
      for cz = 1 - r, 1 + r do
        if not pick and not (cx >= 9 and cx <= 11 and cz >= 0 and cz <= 2) then
          local h = C.Map.height(cx * 256 + 224, cz * 256 + 224)
          if h > PL + 24 then pick = { cx, cz, h } end
        end
      end
    end
  end
  if pick then
    local cx, cz, h = pick[1], pick[2], pick[3]
    R.voxBoxes[cx * 100000 + cz] = { { cx * 256, -4000, cz * 256, cx * 256 + 256, h - 14, cz * 256 + 256 } }
    local _, _, lost0 = VD()
    R.run(4, 1 / 30)
    settle()
    local _, _, lost1 = VD()
    local _, _, u = census(cx * 256 + 128, cz * 256 + 128)
    local lid = 0
    for _, x in ipairs(u) do if x.sunk == false then lid = lid + 1 end end
    print(string.format("   块 (%d, %d)：取样点地面 %.0f、坑底 %.0f；四秒里查出「卸了」的 %d 块，坑上照真高度画的格子 %d", cx, cz, h, h - 14, lost1 - lost0, lid))
    check(lost1 == lost0 and lid == 0, "炸低的块照旧当成在（没当成卸了，坑上没盖板）")
    R.voxBoxes[cx * 100000 + cz] = { { cx * 256, -4000, cz * 256, cx * 256 + 256, 6000, cz * 256 + 256 } }
  else
    check(false, "镜头附近找不到取样点比最低处高 24 格以上的块")
  end
end

print("⑧ 后台还在写地形：低洼处的块只垫了一层薄底（World.lua underlay：顶在最低处往下 8 格）——不能当成写好了")
do
  local PL = C.Map.PLAIN or 12
  local pick = nil
  for r = 1, 30 do
    for cx = 1 - r, 1 + r do
      for cz = 1 - r, 1 + r do
        if not pick and (math.abs(cx - 1) == r or math.abs(cz - 1) == r) then
          local x, z = cx * 256 + 224, cz * 256 + 224
          if x > CORE.x0 + 256 and x < CORE.x1 - 256 and z > CORE.z0 + 256 and z < CORE.z1 - 256 then
            local h = C.Map.height(x, z)
            if h < PL + 16 then pick = { cx, cz, h } end
          end
        end
      end
    end
  end
  if pick then
    local cx, cz, h = pick[1], pick[2], pick[3]
    -- 镜头挪到这一块上空（贴着 VOX_D 以内看），这一块只剩垫底那层
    camAt = R.CFrame.lookAt(V3(cx * 256 + 128 - 600, 1500, cz * 256 + 128 - 600), V3(cx * 256 + 128, h, cz * 256 + 128))
    R.workspace:SetAttribute("TerrainBusy", true)
    R.voxBoxes[cx * 100000 + cz] = { { cx * 256, PL - 12, cz * 256, cx * 256 + 256, PL - 8, cz * 256 + 256 } }
    R.run(4, 1 / 30)
    settle()
    local _, _, u = census(cx * 256 + 224, cz * 256 + 224)
    local tru = 0
    for _, x in ipairs(u) do if x.sunk == false then tru = tru + 1 end end
    print(string.format("   块 (%d, %d)：取样点地面 %.0f（最低处 %d）；只有垫底那层时上面照真高度画的格子 %d / %d", cx, cz, h, PL, tru, #u))
    check(#u >= 1 and tru == #u, "只垫了底的块当成没写好、照真高度垫着（" .. tru .. " / " .. #u .. "）")
    R.workspace:SetAttribute("TerrainBusy", nil)
  else
    print("   （交战区里找不到取样点低于最低处 + 16 的块，这一项不测）")
  end
end

print("⑨ 只送到了镜头身边一片（别的几千块都还没到）、飞着进了新的一片：刚到的块一两秒内让给体素（不和照真高度画的远处地形叠着）")
--   （12-02：原来「找新到的」那一轮在几千块没到的里面转，近的每 4 秒排到前面一次，刚到的要等好几秒；这几秒里远处地形照真高度画的格子和体素叠在一起）
do
  camAt = R.CFrame.lookAt(V3(300, 1500, 300), V3(300, 100, -3000))
  R.voxBoxes = {}
  for cx = -5, 7 do
    for cz = -5, 7 do
      if (cx * 256 + 128 - 300) ^ 2 + (cz * 256 + 128 - 300) ^ 2 < 1500 ^ 2 then
        R.voxBoxes[cx * 100000 + cz] = { { cx * 256, -4000, cz * 256, cx * 256 + 256, 6000, cz * 256 + 256 } }
      end
    end
  end
  C.hoggarFarVoxReset()   -- 像刚进图：一块都没认过（找新到的那一轮要在六千多块里转）
  R.run(8, 1 / 30)   -- 近的认出「到了」，远的几千块还在一轮轮找
  settle()
  local _, todo = C.hoggarFarVoxDone()
  -- 镜头旁边两千两百格外的 3 × 3 块（9..11, 0..2）刚送到
  for cx = 9, 11 do
    for cz = 0, 2 do R.voxBoxes[cx * 100000 + cz] = { { cx * 256, -4000, cz * 256, cx * 256 + 256, 6000, cz * 256 + 256 } } end
  end
  local t0 = R.clock()
  local ok = T.runUntil(function()
    local _, _, u = census(2560, 384)
    for _, x in ipairs(u) do if x.sunk == false then return false end end
    return true
  end, 20, 1 / 30)
  local dt = R.clock() - t0
  print(string.format("   还没到的块 %s 个；刚到的那一片 %.1f 秒后不再照真高度画（让给体素）", tostring(todo), dt))
  check(ok and dt < 3, string.format("刚到的块一两秒内让给体素（%.1f 秒）", dt))
end
C.streaming = false

local errs = R.errors or {}
check(#errs == 0, "没有报错（" .. #errs .. "）" .. (errs[1] and ("：" .. tostring(errs[1]):sub(1, 300)) or ""))
if T.fails > 0 then TEST_CODE = 1 end
print(T.fails == 0 and "全部通过" or ("不对 " .. T.fails .. " 条"))

-- 真弹 3D 模型（WeaponModels + StoreMeta；快测试，不开服）：python3 tools/mock/run.py tools/mock/storemodels.lua
--   用户 12-01 晚「挂弹和发射导弹和观察导弹视角……主要在视觉效果上」：models/stores/stores.glb（tools/models/stores2glb.py）导入以后
--   ① 表上每一型都在武器表里（AirDefs.W），每块有位置、颜色、Roblox 材质
--   ② 导入了（Imported.Stores.<型号> 里各块都在）：WM.spec 用真模型——块数同表、各块按弹长等比缩放、位置照表、颜色材质照表、
--      朝向乘 TURN（导入时转了半圈）；WM.make 拼出来的零件颜色、材质对，玻璃罩半透明
--   ③ 同族借用：AIM-9M 用 AIM-9L 的、R-27ER 用 R-27R 的（按自己的弹长缩放）
--   ④ 块不全（只导了一部分）：照旧零件拼；没导入：照旧零件拼；Sketchfab 那份合集有的型号优先用合集
local R = dofile(MOCK_DIR .. "/rbx.lua")
dofile(MOCK_DIR .. "/load.lua")(R, SRC_DIR)
local RS = R.services.ReplicatedStorage
local V3 = R.Vector3.new
local fails = 0
local function check(ok, what)
  print((ok and "  通过 " or "  不对 ") .. what)
  if not ok then fails = fails + 1 end
end
local AD = R.require(RS:FindFirstChild("AirDefs"))
local SM = R.require(RS:FindFirstChild("StoreMeta"))
local WM = R.require(RS:FindFirstChild("WeaponModels"))

print("① 表")
do
  local n, bad = 0, {}
  for k, m in pairs(SM) do
    n = n + 1
    if not AD.W[k] then bad[#bad + 1] = k .. " 不在武器表里" end
    if not (m.L and m.L > 0 and #m.parts >= 1) then bad[#bad + 1] = k .. " 没有尺寸 / 块" end
    for _, p in ipairs(m.parts) do
      if not (p.n and p.o and p.c and p.m) then bad[#bad + 1] = k .. " 一块缺东西" end
      local ok = pcall(function() return R.Enum.Material[p.m] end)
      if not ok then bad[#bad + 1] = k .. " 材质 " .. tostring(p.m) end
    end
  end
  check(n >= 50 and #bad == 0, n .. " 型都在武器表里、每块有位置颜色材质" .. ((#bad > 0) and ("：" .. table.concat(bad, "；")) or ""))
end

-- 假装导入了：Imported.Stores.<型号> 里按表放 MeshPart（大小随便给：游戏里按导入的大小 × 缩放）
local imported = R.Instance.new("Folder")
imported.Name = "Imported"
imported.Parent = RS
local stores = R.Instance.new("Folder")
stores.Name = "Stores"
stores.Parent = imported
local function fakeImport(key, skip)
  local f = R.Instance.new("Folder")
  f.Name = key
  f.Parent = stores
  for i, p in ipairs(SM[key].parts) do
    if i ~= skip then
      local mp = R.Instance.new("MeshPart")
      mp.Name = "X_" .. key .. "__" .. p.n
      mp.Size = V3(0.4 + i * 0.1, 0.4, 2 + i)
      mp.Parent = f
    end
  end
  return f
end

print("② 导入了：用真模型")
do
  fakeImport("r73")
  local w = AD.W.r73
  local spec = WM.spec(w, false)
  local m = SM.r73
  local k = (w.shape and w.shape.L or m.L) / m.L
  check(#spec == #m.parts and spec[1].t == "mesh", string.format("R-73：%d 块真模型（表上 %d 块）", #spec, #m.parts))
  local okPos, okCol = true, true
  for i, e in ipairs(spec) do
    local p = m.parts[i]
    local o = e.cf.Position
    if math.abs(o.X - p.o[1] * k) > 1e-4 or math.abs(o.Y - p.o[2] * k) > 1e-4 or math.abs(o.Z - p.o[3] * k) > 1e-4 then okPos = false end
    if not e.col or math.abs(e.col.R * 255 - p.c[1]) > 0.6 then okCol = false end
  end
  check(okPos, string.format("各块照表摆（× 弹长比 %.3f）", k))
  check(okCol, "颜色照表")
  -- 朝向：导入时转了半圈，乘 TURN（绕 Y 半圈）补回——块的 LookVector 朝 +Z
  check(spec[1].cf.LookVector.Z > 0.99, "朝向乘了 TURN（导入时转了半圈）")
  local folder = R.Instance.new("Folder")
  local mdl = WM.make(folder, w, R.CFrame.new(), false)
  local glass, colOk = 0, true
  for i, part in ipairs(mdl.parts) do
    local p = m.parts[i]
    if math.abs(part.Color.R * 255 - p.c[1]) > 0.6 then colOk = false end
    if p.m == "Glass" and part.Transparency > 0 then glass = glass + 1 end
  end
  check(#mdl.parts == #m.parts and colOk, "WM.make 拼出来的零件：块数、颜色对")
  local hasGlass = false
  for _, p in ipairs(m.parts) do if p.m == "Glass" then hasGlass = true end end
  check(not hasGlass or glass > 0, "导引头玻璃罩半透明")
end

print("③ 同族借用")
do
  fakeImport("aim9l")
  local s9m = WM.spec(AD.W.aim9m, false)
  check(#s9m == #SM.aim9l.parts and s9m[1].t == "mesh", "AIM-9M 用 AIM-9L 的模型")
  fakeImport("r27r")
  local s27 = WM.spec(AD.W.r27er, false)
  local k = AD.W.r27er.shape.L / SM.r27r.L
  check(#s27 == #SM.r27r.parts and math.abs(s27[1].size.Z - (2 + 1) * k) < 1e-4, string.format("R-27ER 用 R-27R 的、按自己的弹长缩放（× %.2f）", k))
end

print("④ 没导全 / 没导入")
do
  fakeImport("mk82", 1)   -- 少一块
  local s = WM.spec(AD.W.mk82, false)
  check(s[1].t ~= "mesh", "只导了一部分：照旧零件拼（" .. #s .. " 个零件）")
  local s2 = WM.spec(AD.W.pl15, false)
  check(s2[1].t ~= "mesh", "没导入：照旧零件拼")
end

print(fails == 0 and "\n全部通过" or ("\n" .. fails .. " 项不对"))
TEST_CODE = (fails == 0) and 0 or 1

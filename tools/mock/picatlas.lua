-- 界面图的图集（用户 11-30「进了游戏，那个科技树里面载具图片显示不出来」）：python3 tools/mock/run.py tools/mock/picatlas.lua
--   当成上线的游戏（不是 Studio、EditableImage 用不了）：
--   ① 没导入 models/ui/picatlas.glb：科技树的车图装不上（调用的地方退回白色剪影），输出窗口提示去导入
--   ② 导入了（晚到也行：过几秒再看）：科技树车图、驾驶界面图标、弹药栏弹种图（彩色 / 去色、2 倍 / 1 倍）都从图集里截一块显示——
--      ImageLabel.Image = 那张图集的贴图、ImageRectOffset / ImageRectSize = 位置表里的那块，一个 EditableImage 都不建
--   ③ 平铺用的（夜视噪点）单独一张贴图、不截块（ScaleType.Tile 不认 ImageRect）
--   ②前 地点里留着上一版导入的图集（没有位置表记号 PicAtlas.sig 那一块）：不用它、提示重导；记号那一块到了才用
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3 = T.R, T.V3
local check = T.check
R.notStudio = true
R.noEditable = true

local G = T.boot()
G.fortsHold = true
G.aiVehOff = true
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 8711, true)
local C = T.C
local RS = R.services.ReplicatedStorage
local PA = R.require(RS:FindFirstChild("PicAtlas"))
check(PA and PA.n and PA.n >= 2 and PA.veh and PA.hud and PA.ammo and PA.ammoG and PA.ammo1, "有位置表（PicAtlas：" .. tostring(PA and PA.n) .. " 张图集）")

local function label()
  local l
  R.as("client", function() l = R.Instance.new("ImageLabel") end)
  return l
end
local function on(fn, ...)
  local args = table.pack(...)
  local r
  R.as("client", function() r = fn(table.unpack(args, 1, args.n)) end)
  return r
end

print("① 没导入图集、EditableImage 用不了")
local l0 = label()
check(on(C.vehPicOn, l0, false, "t72b3") ~= true, "科技树车图装不上（退回剪影）")
local warned = false
for i = 1, #R.warns do   -- 进游戏时驾驶界面 / 机库先用到图标，提示可能那时就出了
  if tostring(R.warns[i]):find("picatlas.glb", 1, true) then warned = true end
end
check(warned, "输出窗口提示去导入 picatlas.glb")

print("② 导入了图集（晚到）")
local imp = RS:FindFirstChild("Imported") or R.Instance.new("Folder")
imp.Name = "Imported"
imp.Parent = RS
local sc = imp:FindFirstChild("Scenery") or R.Instance.new("Folder")
sc.Name = "Scenery"
sc.Parent = imp
for k = 0, PA.n - 1 do
  local f = R.Instance.new("Folder")
  f.Name = "uiatlas" .. k
  local p = R.Instance.new("MeshPart")
  p.Name = "N_uiatlas" .. k .. "__Body"
  p.TextureID = "rbxassetid://7700" .. k
  p.Parent = f
  f.Parent = sc
end
-- 先当成「地点里留着上一版的图集」：图集那几张都在，就是没有位置表记号那一块（N_uiatlassig<sig>__Body）
check(type(PA.sig) == "string" and #PA.sig >= 6, "位置表带记号（" .. tostring(PA.sig) .. "）")
R.run(3.5)
local lOld = label()
check(on(C.vehPicOn, lOld, false, "t72b3") ~= true and on(C.picAtlasOK) ~= true, "旧图集（没有这一版的记号）：不用它（不然车图串位）")
R.run(9)
on(C.picAtlasOK)
local warnedOld = false
for i = 1, #R.warns do
  if tostring(R.warns[i]):find("是旧的", 1, true) then warnedOld = true end
end
check(warnedOld, "过几秒输出窗口提示图集是旧的、去重导")
do
  local f = R.Instance.new("Folder")
  f.Name = "uiatlassig" .. PA.sig
  local p = R.Instance.new("MeshPart")
  p.Name = "N_uiatlassig" .. PA.sig .. "__Body"
  p.Parent = f
  f.Parent = sc
end
R.run(3.5)   -- 没导入齐的时候 3 秒才再看一次
local function rectOf(l) return l.Image, l.ImageRectOffset, l.ImageRectSize end
local function want(grp, name)
  local e = PA[grp][name]
  return "rbxassetid://7700" .. e[1], e[2], e[3], e[4], e[5]
end
local function same(l, grp, name)
  local id, x, y, w, h = want(grp, name)
  local img, off, sz = rectOf(l)
  return img == id and off.X == x and off.Y == y and sz.X == w and sz.Y == h, string.format("%s (%d, %d) %d × %d", img, off.X, off.Y, sz.X, sz.Y)
end

local l1 = label()
local ok1 = on(C.vehPicOn, l1, false, "t72b3")
local s1, d1 = same(l1, "veh", "veh_t72b3")
check(ok1 == true and s1, "科技树车图（T-72B3）从图集截一块：" .. d1)
local l2 = label()
local ok2 = on(C.vehPicOn, l2, true, "ah64e")
local s2, d2 = same(l2, "veh", "air_ah64")
check(ok2 == true and s2, "直升机的车图（AH-64）：" .. d2)
local l3 = label()
local ok3 = on(C.hudIconOn, l3, "veh_t72b3")
local s3, d3 = same(l3, "hud", "veh_t72b3")
check(ok3 == true and s3, "驾驶界面的全息图标：" .. d3)
local ic = on(C.hudIcon, "veh_t72b3")
check(ic and ic.w == PA.hud.veh_t72b3[4] and ic.h == PA.hud.veh_t72b3[5], "图标的长宽照旧给（界面按它排）")

-- 弹种图：模块到了就能用（不用排队解）
T.runUntil(function() return on(C.ammoPicState) == "ready" end, 20)
check(on(C.ammoPicState) == "ready", "弹药栏：弹种图可以用（" .. tostring(on(C.ammoPicState)) .. "）")
local an = on(C.ammoPicName, "ammo", "bm42")
check(an ~= nil, "弹种 3BM42 有图：" .. tostring(an))
if an then
  local r2, r1g = on(C.ammoPic, an, false, 2), on(C.ammoPic, an, true, 1)
  check(type(r2) == "table" and type(r1g) == "table", "2 倍彩色、1 倍去色都直接有（不用排队解）")
  local l4 = label()
  check(on(C.ammoPicOn, l4, an, true, 1) == true, "装上 1 倍去色的")
  local s4, d4 = same(l4, PA.ammo1G[an] and "ammo1G" or "ammoG", an)
  check(s4, "弹种图（1 倍去色）从图集截一块：" .. d4)
end

print("③ 平铺用的单独一张")
local l5 = label()
check(on(C.hudIconOn, l5, "noiseTex") == true, "夜视噪点装上了")
local img5, off5, sz5 = rectOf(l5)
check(img5 == "rbxassetid://7700" .. PA.hud.noiseTex[1] and sz5.X == 0 and sz5.Y == 0, string.format("整张贴图、不截块（%s，%d × %d）", img5, sz5.X, sz5.Y))
-- 前面截过块的 ImageLabel 再装平铺的：截块要清掉
on(C.hudIconOn, l1, "noiseTex")
local _, _, szR = rectOf(l1)
check(szR.X == 0 and szR.Y == 0, "换成整张的图时截块清掉")
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | ", 1, math.min(#R.errors, 3)))
T.summary()

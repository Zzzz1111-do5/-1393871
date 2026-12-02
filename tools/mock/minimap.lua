-- 小地图的卫星图（用户 11-29「Studio 可以运行小地图，但是进游戏小地图就会变成紫色黑色的色块」）：
--   python3 tools/mock/run.py tools/mock/minimap.lua [live] [nobake]
--   ① 导入了 models/snow/minimap.glb（16 块 N_msat<行><列>__Body，带贴图）：小地图铺 16 张普通图片（ImageLabel.Image = 贴图编号），
--      卫星图就绪、色块收起，小地图不建 EditableImage（Studio 里也一样；别的模块——驾驶界面的图标——照旧）
--   ② live（当成上线的游戏）+ nobake（没导入）：一张 EditableImage 都不建（画不出来就是紫黑块），色块留着
--   ③ 晚到的导入：先没有，过一会儿块传下来了——自动换上烘好的图
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3 = T.R, T.V3
local check = T.check
local live = TEST_ARGS:match("live") ~= nil
local nobake = TEST_ARGS:match("nobake") ~= nil
if live then R.notStudio = true end

local function putBaked()
  local RS = R.services.ReplicatedStorage
  local imp = RS:FindFirstChild("Imported") or R.Instance.new("Folder")
  imp.Name = "Imported"
  imp.Parent = RS
  local sc = imp:FindFirstChild("Scenery") or R.Instance.new("Folder")
  sc.Name = "Scenery"
  sc.Parent = imp
  for r = 0, 3 do
    for c = 0, 3 do
      local f = R.Instance.new("Folder")
      f.Name = "msat" .. r .. c
      local p = R.Instance.new("MeshPart")
      p.Name = "N_msat" .. r .. c .. "__Body"
      p.TextureID = "rbxassetid://9000" .. r .. c
      p.Parent = f
      f.Parent = sc
    end
  end
end

local G = T.boot()
G.fortsHold = true
G.aiVehOff = true
if not nobake then putBaked() end
local me = T.join("P1", 8701, true)
local C = T.C
R.run(6)
local function bakedLabels()
  local n, ids = 0, {}
  local root = C.mapRoot
  for _, d in ipairs(root and root:GetDescendants() or {}) do
    if d.ClassName == "ImageLabel" and d.Name == "SatBaked" then
      n = n + 1
      ids[d.Image] = true
    end
  end
  return n, ids
end
print("① 开局" .. (live and "（上线的游戏）" or "（Studio）") .. (nobake and "，没导入 minimap.glb" or "，导入了 minimap.glb"))
local n, ids = bakedLabels()
local ok, ready = C.mapSatState()
if not nobake then
  check(C.mapSatBaked() == true, "用的是烘好的卫星图")
  check(n == 16 and ids["rbxassetid://9000" .. "00"] and ids["rbxassetid://9000" .. "33"], "铺了 16 张图（贴图编号照导入的块）：" .. n)
  check(ready == true, "卫星图就绪（色块收起）")
  check(ok == nil, "小地图没建 EditableImage（MapUI 一张都没试着建）")
else
  check(C.mapSatBaked() == false and n == 0, "没导入：没有烘好的图")
  if live then
    check(ok == nil, "上线的游戏：小地图一张 EditableImage 都不建（MapUI 没试着建）")
    check(ready ~= true, "卫星图没就绪：照旧是色块")
  else
    check(ok == true, "Studio：照旧现画（建了 EditableImage）")
  end
  print("③ 过一会儿导入的块传下来了")
  putBaked()
  R.run(4)
  n = bakedLabels()
  local _, ready2 = C.mapSatState()
  check(C.mapSatBaked() == true and n == 16 and ready2 == true, "自动换上烘好的图（" .. n .. " 张）")
end
T.summary()

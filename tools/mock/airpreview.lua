-- 在项目模拟器中装入独立展示地点同一批模块，按实际按钮切机、切推力、切镜头。
local T = dofile(MOCK_DIR.."/common.lua")
local R = T.R
local L = dofile(MOCK_DIR.."/luau.lua")
R.transform = function(src, path) return (L.compile(src, path)) end
local RS = R.services.ReplicatedStorage
local p = R.addPlayer("Preview", 102)
R.localPlayer = p
local preview = R.scriptFrom("LocalScript", "Review", MOCK_DIR.."/../air/Preview.client.lua", p)
for name in ("Config Theme AirDefs ImportedAir ImportedTint DayClock ImportTurn WeaponModels CarrierMeta FlightModel"):gmatch("%S+") do
  R.scriptFrom("ModuleScript", name, SRC_DIR.."/ReplicatedStorage/"..name..".lua", RS)
end
for name in ("AirModels AirFx Afterburner AirMotion Tint"):gmatch("%S+") do
  R.scriptFrom("ModuleScript", name, SRC_DIR.."/StarterPlayer/StarterPlayerScripts/Client/"..name..".lua", preview)
end
local still = R.Instance.new("Folder")
still.Name, still.Parent = "StudioStill", R.workspace
R.runScript(preview, "client")
R.run(0.2)
local function click(text)
  local b = p.PlayerGui:FindFirstChild(text, true)
  assert(b, text)
  R.as("client",function() b.Activated:Fire() end)
end
if #R.errors == 0 then
  assert(not R.workspace:FindFirstChild("StudioStill"), "试飞后仍显示预置模型")
  local panel = p.PlayerGui.FlightReview:FindFirstChildWhichIsA("Frame")
  local function togglePanel()
    R.as("client", function() R.services.UserInputService.InputBegan:Fire({ KeyCode = T.Enum.KeyCode.H }, false) end)
    R.run(0.04)
  end
  togglePanel()
  assert(not panel.Visible, "H 没有隐藏试飞控制栏")
  togglePanel()
  assert(panel.Visible, "H 没有恢复试飞控制栏")
  local seen = {}
  local AD = R.require(RS.AirDefs)
  R.run(5.0, 1/15)
  local hot = 0
  for _, obj in ipairs(R.workspace:GetDescendants()) do
    if obj.Name == "AbShear" and obj.Enabled then hot = hot + 1 end
  end
  T.check(hot == 4, "进入展示后两台发动机都有加力")
  for i=1,44 do
    local n = 0
    for id in pairs(AD.D) do
      if R.workspace:FindFirstChild(id) then seen[id] = true n = n + 1 end
    end
    assert(n == 1, "每次只保留一架飞机")
    click("镜头  ·  斜后")
    click("动力  ·  循环演示")
    click("光照  ·  黄昏")
    click("放起落架")
    R.run(0.23, 0.06)
    click("下一架")
    R.run(0.1, 0.05)
    if #R.errors > 0 then break end
  end
  local count = 0
  for _ in pairs(seen) do count = count + 1 end
  T.check(count == 44, "遍历全部机型 "..count)
end
T.summary()

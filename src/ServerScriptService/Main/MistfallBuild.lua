--!optimize 2
-- 全面大战场（服务器）——《雾冠河谷》的场景（Map.BUILD = "MistfallBuild"，World.build 调）
--   用户 12-21「看最新提交 新版本然后完善」：codex 的雨林河谷（Mistfall_Rainforest）接进游戏。
--   地点文件是拿 codex 的工程当底并出来的（tools/build.luau map=mistfall codex=…）：Workspace.Rainforest 里是 codex 摆的三万来个零件
--   （树、灌木、石灰岩、瀑布、河床），整体往下挪了 20 格（水面到 y = 0），都不碰撞、不挡射线——只管看。
--   这里照 MistfallMeta.col（codex 自己标了碰撞的零件里撞不倒的那 2125 个：石灰岩、大树的树干、瀑布边的石柱）摆看不见的碰撞体：
--   大小、朝向同原来的零件，挡车、挡弹、挡镜头（都在 workspace.Map 底下，Drive.lua 的射线打得到）。
--   小树、椰树（710 棵）不摆碰撞体：撞得倒、打得断，归 Trees.lua（Map.TREES），倒下去的样子归 Client/MistfallView.lua。
--   地点文件里没有 codex 的零件时（拿主地点文件硬开这张图、测试台）：碰撞体自己显出来（灰绿的石头、褐色的树干），起码看得见挡着什么
local RS = game:GetService("ReplicatedStorage")
local MistfallBuild = {}
local V, CF, RGB, MAT = Vector3.new, CFrame.new, Color3.fromRGB, Enum.Material
local fromO = CFrame.fromOrientation

-- 种 → 没有 codex 的零件时显出来的颜色、弹着点按什么材质出
local LOOK = {
  [1] = { RGB(140, 144, 122), MAT.Limestone, "Stone" },
  [2] = { RGB(92, 72, 52), MAT.Wood, "Trunk" },
  [3] = { RGB(104, 84, 58), MAT.Wood, "Sapling" },
  [4] = { RGB(128, 104, 76), MAT.Wood, "Palm" },
  [5] = { RGB(128, 134, 116), MAT.Limestone, "Pillar" },
}

function MistfallBuild.build(World, root, G)
  local META = require(RS:WaitForChild("MistfallMeta"))
  local codexMap = workspace:FindFirstChild("Rainforest")
  local CODEX = codexMap ~= nil and workspace:GetAttribute("MfCodex") == true
  local info = { codex = CODEX, solid = 0, kinds = { 0, 0, 0, 0, 0 } }
  G.mfInfo = info
  local sf = Instance.new("Folder")
  sf.Name = "Mistfall"
  sf.Parent = root
  local solid = Instance.new("Folder")
  solid.Name = "Solid"
  solid.Parent = sf
  local t0 = os.clock()
  for i, c in ipairs(META.col) do
    local L = LOOK[c[1]] or LOOK[1]
    local p = Instance.new("Part")
    p.Name = L[3] .. "_" .. i
    if c[11] == 2 then p.Shape = Enum.PartType.Cylinder end
    p.Size = V(c[5], c[6], c[7])
    p.CFrame = CF(c[2], c[3], c[4]) * fromO(c[8], c[9], c[10])
    p.Anchored = true
    p.CanCollide, p.CanQuery, p.CanTouch = true, true, false
    p.CastShadow = false
    p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
    p.Material = L[2]
    p.Color = L[1]
    p.Transparency = CODEX and 1 or 0
    p.Parent = solid
    info.solid += 1
    info.kinds[c[1]] += 1
    if i % 400 == 0 and os.clock() - t0 > 0.02 then
      task.wait()
      t0 = os.clock()
    end
  end
  pcall(function()
    workspace:SetAttribute("MfCodex", CODEX)
    workspace:SetAttribute("MfSolid", info.solid)
  end)
  if not CODEX then
    warn("[雾冠河谷] 这个地点文件里没有 codex 的雨林（Workspace.Rainforest）：只看得到石头、树干的碰撞体，没有树冠、灌木、瀑布。"
      .. "这张图要用 tools/build.luau map=mistfall codex=<目录> 出的地点文件（TotalBattlefield_Mistfall.rbxl）")
  end
  print(string.format("[雾冠河谷] 碰撞体 %d 个（石灰岩 %d、大树 %d、石柱 %d）、撞得倒的树 %d 棵；%s", info.solid,
    info.kinds[1], info.kinds[2], info.kinds[5], #(META.trees or {}), CODEX and "看得见的是 codex 的零件" or "没有 codex 的零件，碰撞体自己显出来"))
end

return MistfallBuild

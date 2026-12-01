-- 全面大战场（客户端）——阿哈加尔谷外的火山岩柱、方山（MapHoggar 的 Map.SPIRES）
--   用户 12-01：「在飞机交战的区域 非常大的区域内 我永远看不到地图的边界 且完全不影响我对地图内容的识别的判断
--   不会出现雪山图那样 非常烂的streaming 我从远到近看居然会看出来区别」——
--   · 开图时本机一次摆好全部（几百块零件，一帧就完；只在本机、不经服务器，不受串流影响）：远处、近处都是同一批零件，没有远近两套替身，
--     不会一块块冒出来，也没有导入网格那种远处自动降面（Roblox 的圆柱是基本体，远近一个样）
--   · 每座几层同心圆柱，尺寸和 MapHoggar 的高度函数一样大（飞机撞山、激光测距、炮弹落点都照它算，和看到的一致）
--   · 火山颈：底下两层赭红的碎石坡，中间黑褐的玄武岩柱（一圈细一点的竖柱当柱状节理的棱），顶上一个小尖；
--     方山：崖脚的碎石坡（砂岩色）、红褐的崖、顶上一层深色的盖岩
--   不挡人、不挡射线、不投影子（远景不进阴影贴图，省显卡）
local HoggarFar = {}

function HoggarFar.init(G)
  local Map = G.Map
  local V, CF, RGB = Vector3.new, CFrame.new, Color3.fromRGB
  local UP = CFrame.Angles(0, 0, math.pi / 2)   -- 圆柱的轴在 X：立起来
  local folder = nil
  local nParts = 0

  local function cylP(parent, h, dia, cf, col, mat)
    local p = Instance.new("Part")
    p.Shape = Enum.PartType.Cylinder
    p.Anchored = true
    p.CanCollide, p.CanQuery, p.CanTouch = false, false, false
    p.CastShadow = false
    p.Locked = true
    p.Size = V(math.min(h, 2048), math.min(dia, 2048), math.min(dia, 2048))
    p.CFrame = cf * UP
    p.Color, p.Material = col, mat
    p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
    p.Parent = parent
    nParts += 1
    return p
  end

  local PLUG = {
    { RGB(122, 90, 66), Enum.Material.Rock },        -- 碎石坡（下）
    { RGB(110, 80, 60), Enum.Material.Rock },        -- 碎石坡（上）
    { RGB(58, 50, 47), Enum.Material.Basalt },       -- 岩柱
    { RGB(64, 55, 51), Enum.Material.Basalt },
    { RGB(74, 63, 58), Enum.Material.Basalt },       -- 顶上的尖
  }
  local MESA = {
    { RGB(150, 108, 76), Enum.Material.Sandstone },  -- 崖脚的碎石坡
    { RGB(104, 74, 56), Enum.Material.Rock },        -- 崖
    { RGB(56, 48, 45), Enum.Material.Basalt },       -- 盖岩
  }

  local function build()
    if folder then folder:Destroy() end
    folder = nil
    nParts = 0
    if Map.NAME ~= "hoggar" or not Map.SPIRES or #Map.SPIRES == 0 then return end
    local f = Instance.new("Folder")
    f.Name = "HoggarFar"
    local base = (Map.PLAIN or 12) - 3   -- 埋进沙原几格（看不到底边）
    for _, S in ipairs(Map.SPIRES) do
      local R = Random.new(S.sd or 1)
      local pal = (S.k == "mesa") and MESA or PLUG
      for i, T in ipairs(S.tiers) do
        local r, top = T[1], T[2]
        local y0 = (i == 1) and base or (S.tiers[i - 1][2] - 3)
        local h = top - y0
        if h > 1 then
          local c = pal[math.min(i, #pal)]
          cylP(f, h, r * 2, CF(S.x, y0 + h / 2, S.z), c[1], c[2])
          -- 柱状节理：岩柱那两层贴一圈细一点的竖柱（高矮不一，外缘和这一层齐：不超出高度函数）
          if S.k == "plug" and (i == 3 or i == 4) then
            local n = 8
            for q = 1, n do
              local a = q / n * math.pi * 2 + R:NextNumber(0, 0.5)
              local rr = r * R:NextNumber(0.22, 0.34)
              local hh = h * R:NextNumber(0.7, 1.0)
              local d = r - rr
              cylP(f, hh, rr * 2, CF(S.x + math.cos(a) * d, y0 + hh / 2, S.z + math.sin(a) * d), c[1]:Lerp(RGB(40, 34, 32), R:NextNumber(0, 0.4)), c[2])
            end
          end
          -- 方山的崖面：几道竖着的冲沟（深一点的竖条，贴在崖里面）
          if S.k == "mesa" and i == 2 then
            for q = 1, 10 do
              local a = R:NextNumber(0, math.pi * 2)
              local rr = r * R:NextNumber(0.04, 0.08)
              local d = r - rr * 0.9
              cylP(f, h * R:NextNumber(0.5, 0.95), rr * 2, CF(S.x + math.cos(a) * d, y0 + h * 0.45, S.z + math.sin(a) * d), RGB(88, 62, 48), Enum.Material.Rock)
            end
          end
        end
      end
    end
    f.Parent = workspace
    folder = f
  end

  G.onMap(function() build() end)
  build()
  G.hoggarFarStats = function() return { parts = nParts, spires = Map.SPIRES and #Map.SPIRES or 0 } end   -- 测试、性能面板看
end

return HoggarFar

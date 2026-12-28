--!native
--!optimize 2
-- Roblox全面大战场（客户端）——地图上的石头：按离镜头的距离摆出来（只在本机，不挡子弹、不挡人和车）
--   用户：花草树木删掉，用 Roblox 自带的草更合适——树林、灌木、草丛、花丛不再摆（下面 LAYERS 只留 rock），草地上是地形自带的会动的草；
--   下面的说明是原来摆树林时写的，树的代码留着（LAYERS 里加回 "tree" 等就恢复）
--   长在哪由 Flora.lua 按格子算（每个人看到的一样）；这里管「画多少、画哪一版」：
--     针叶树近处（130 格内）是完整的树、中距离（210 格内）是作者给的简化版、再远到 1300 格是公告板（两片交叉的贴图；松树借冷杉的）；
--     阔叶树、枯树 540 格内、灌木倒木 300 格内、石头 480 格内；草丛 115 格内、花丛 135 格内；按画质设置整体放远 / 拉近（画质 6 时乘 0.9）
--     这样密林里原模型一共约两百万个三角形
--   模型：Studio 里导入了 models/scenery/scenery.glb（Imports.lua 收进 ReplicatedStorage.Imported.Scenery.<键>）就用原模型，
--     没导入用零件拼的（树干 + 几团球形树冠、石块；草不拼——地形草已经开了）
--   性能：同一种、同一档大小的模型放进对象池反复用（离开范围的挪到地下藏起来），一次 BulkMoveTo 挪完；每帧算格子、换模型都有上限
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local Tint = require(script.Parent:WaitForChild("Tint"))   -- 导入的贴图没出来时的底色（原贴图的平均色）
local TURN = require(RS:WaitForChild("ImportTurn")).TURN   -- 导入的每块网格被 Roblox 转了半圈（ImportTurn.lua）：摆的时候转回来

local Scenery = {}

function Scenery.init(G)
  local Flora = require(RS:WaitForChild("Flora"))
  local META = require(RS:WaitForChild("SceneryMeta"))
  -- 冬季树包（雪山地图：WinterMeta，models/scenery/winter.glb）：同样的格式，并进来（键 wt*、ws*、snowtex、slushtex 不和原来的重名）
  pcall(function()
    local wm = require(RS:WaitForChild("WinterMeta", 2))
    for k, v in pairs(wm) do if META[k] == nil then META[k] = v end end
  end)
  -- 椰枣树（阿哈加尔，12-01）：没有导入的模型，零件拼（树干三截、微微弯，一圈下垂的羽状叶，中间一团芽）；远处换两块零件的替身（palm_p）
  META.palm = META.palm or { kind = "palm", h = 38, r = 10, parts = {} }
  -- 仙人掌、枯树、枯灌木（阿哈加尔第三版，12-01 夜，用户「有点可以交互的仙人掌和枯木就行」）：零件拼——圆柱和球（引擎自己就是光滑的面，没有棱角），
  --   不用导入模型；撞得倒、炸得倒、打得断（Map.TREES + Trees.lua）。远处换一两块零件的替身（<键>_p）。高同 MapHoggar 的 TH
  META.cactus1 = META.cactus1 or { kind = "cactus", h = 30, r = 6, parts = {} }      -- 柱状的大仙人掌：一根主干、两三条往上拐的臂
  META.cactus2 = META.cactus2 or { kind = "cactus", h = 24, r = 6, parts = {} }      -- 从根上分出来的一丛柱子
  META.cactus3 = META.cactus3 or { kind = "cactus", h = 9, r = 5, parts = {} }       -- 一丛矮胖的圆筒
  META.deadtree1 = META.deadtree1 or { kind = "deadtree", h = 22, r = 9, parts = {} }
  META.deadtree2 = META.deadtree2 or { kind = "deadtree", h = 16, r = 7, parts = {} }
  META.deadbush = META.deadbush or { kind = "deadtree", h = 6, r = 4, parts = {} }
  -- 12-28 第一百零八包（用户「整体画质做的不够好…和3a差距很大」）：近处的仙人掌一根根都带棱（真的巨人柱那样：一圈竖棱、棱沟里暗），
  --   颜色是蒙着沙的灰橄榄绿；棱离远了看不出来，三百来格以外换原来那种光面的（_m，零件少十倍）
  for _, k in ipairs({ "cactus1", "cactus2", "cactus3" }) do META[k .. "_m"] = META[k] end
  local V = Vector3.new
  local CF = CFrame.new
  local RGB = Color3.fromRGB
  local cam = workspace.CurrentCamera
  local CELL = Flora.CELL
  local HIDE = CF(0, -6000, 0)

  local folder = Instance.new("Folder")
  folder.Name = "Scenery"
  folder.Parent = workspace
  G.sceneryFolder = folder

  -- 画质（1～10；自动按 6）：距离整体乘 0.65～1.1
  local quality = 6
  pcall(function()
    local lvl = UserSettings():GetService("UserGameSettings").SavedQualityLevel
    local n = tonumber(string.match(tostring(lvl), "(%d+)$"))
    if n then quality = n end
  end)
  local K = 0.6 + quality * 0.05
  -- wnear：雪山的冬季树多远以内画整棵（树枝几层叶片卡片），再远到 far 只画一层「Planes」（整棵树的轮廓片，一块零件）——
  --   同战雷、3A 的植被远近分档（近处全模型、远处替身）；雪山 12500 棵树，原来一直整棵画到 far
  local D = { near = 130 * K, mid = 210 * K, far = 1300 * K, broad = 540 * K, bush = 300 * K, rock = 480 * K, grass = 115 * K, flower = 135 * K,
    wnear = 380 * K }
  -- 沙漠图（阿哈加尔）树少（一千来棵）：远处的替身画到两千多格（用户 12-01「我从远到近看居然会看出来区别」：开飞机远远看过去绿洲就有椰枣林，
  --   飞近了不是一片空地上突然冒出来），近处整棵也画得远一点
  do
    local MapX = G.Map or require(RS:WaitForChild("Map"))
    if MapX and MapX.DESERT then
      D.far = 2600 * K
      D.broad = 760 * K
      -- 12-01 用户「然后范围调大」：沙漠上没有遮挡，石头 430 格、枯灌木 270 格才摆出来太近（坦克开过去、直升机飞过去一路都在冒）——各放远五成
      D.rock = 720 * K
      D.bush = 450 * K
    end
  end
  -- 没有远景版本的针叶树：远处借身高差不多的冷杉公告板（松树 50 格高 → fir2_f，小冷杉 → fir5_f）
  local FAR_PROXY = { pine = "fir2_f", nfir = "fir5_f" }
  local LAYER_R = { tree = D.far, bush = D.bush, rock = D.rock, grass = D.grass, flower = D.flower }
  G.sceneryDist = D

  -- 这一株在这个距离画哪一版（nil = 不画）
  local function want(k, d)
    local m = META[k]
    if not m then return nil end
    local kind = m.kind
    if kind == "conifer" or kind == "young" then
      if d < D.near then return k end
      if d < D.mid then return META[k .. "_m"] and (k .. "_m") or k end
      local f = META[k .. "_f"] and (k .. "_f") or FAR_PROXY[k]
      if f then return (d < D.far) and f or nil end
      return (d < D.broad) and k or nil
    elseif kind == "broad" or kind == "dead" then
      if d < D.broad then return k end
      -- 钢城的树（撞得倒的那些，Map.TREES）：阔叶树没有作者给的远景版本，再远到 D.far 的八成画一棵零件拼的（树干 + 一团树冠），远处的林子、行道树不会一下没了
      if kind == "broad" and G.Map and G.Map.TREES and d < D.far * 0.8 then return "broad_p" end
      return nil
    elseif kind == "winter" then   -- 冬天的树（雪山）：近处整棵，再远只画轮廓片（_p），far 以外不画
      if d < D.wnear then return k end
      return (d < D.far) and (k .. "_p") or nil
    elseif kind == "bush" or kind == "log" then return (d < D.bush) and k or nil
    elseif kind == "rock" or kind == "outcrop" then return (d < D.rock) and k or nil
    elseif kind == "grass" then return (d < D.grass) and k or nil
    elseif kind == "flower" then return (d < D.flower) and k or nil
    elseif kind == "palm" then
      if d < D.broad then return k end
      return (d < D.far) and "palm_p" or nil
    elseif kind == "cactus" or kind == "deadtree" then
      if kind == "cactus" and d > D.near * 2.4 and d < D.broad then return k .. "_m" end
      if d < D.broad then return k end
      if k == "deadbush" then return nil end
      return (d < D.far) and (k .. "_p") or nil
    end
    return nil
  end

  ---------------------------------------------------------------- 模板：导入的原模型，或者零件拼的

  local templates = {}   -- [键] = { { p = 零件, rel = 相对这株原点的 CFrame }, … }（false = 这种不画）
  local function importedFolder()
    local imp = RS:FindFirstChild("Imported")
    return imp and imp:FindFirstChild("Scenery")
  end
  local function prepPart(p, shadow)
    p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
    p.CastShadow = shadow
  end
  -- 零件拼的：按种类、高、冠幅
  local TRUNK, NEEDLE, LEAF, BUSHC, ROCK = RGB(86, 66, 50), RGB(34, 58, 36), RGB(64, 96, 48), RGB(58, 84, 46), RGB(112, 110, 104)
  local function ball(list, d, c, color, mat)
    local p = Instance.new("Part")
    p.Shape = Enum.PartType.Ball
    p.Size = V(d, d, d)
    p.Color = color
    p.Material = mat or Enum.Material.Grass
    p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
    table.insert(list, { p = p, rel = CF(c) })
  end
  local function trunk(list, h, dia, color)
    local p = Instance.new("Part")
    p.Shape = Enum.PartType.Cylinder
    p.Size = V(h, dia, dia)
    p.Color = color or TRUNK
    p.Material = Enum.Material.Wood
    table.insert(list, { p = p, rel = CF(0, h / 2, 0) * CFrame.Angles(0, 0, math.pi / 2) })
  end
  -- 圆柱的轴是零件的 X：中心在 mid、轴朝 dir（单位向量）。自己拿叉积配另外两根轴——不用 CFrame.lookAt：朝正上方看时它和默认的「上」平行，结果不保证
  local function alongX(mid, dir)
    local ref = (math.abs(dir.Y) > 0.9) and V(1, 0, 0) or V(0, 1, 0)
    local zAxis = dir:Cross(ref).Unit
    return CFrame.fromMatrix(mid, dir, zAxis:Cross(dir), zAxis)
  end
  local function fallback(k)
    local base = string.gsub(k, "_[mf]$", "")
    local m = META[base] or META[k]
    if not m then return false end
    local list = {}
    local h, r = m.h, m.r
    local kind = m.kind
    if kind == "conifer" or kind == "young" then
      trunk(list, h * 0.35, math.max(0.8, h * 0.035))
      for i = 0, 3 do   -- 下面大、上面小的几团：冷杉的样子
        local t = i / 3
        ball(list, r * 1.5 * (1 - t * 0.72), V(0, h * (0.32 + t * 0.48), 0), NEEDLE)
      end
    elseif kind == "broad" then
      trunk(list, h * 0.5, math.max(0.9, h * 0.03))
      ball(list, r * 1.3, V(0, h * 0.62, 0), LEAF)
      ball(list, r * 0.95, V(r * 0.35, h * 0.78, r * 0.2), LEAF)
      ball(list, r * 0.85, V(-r * 0.3, h * 0.74, -r * 0.25), LEAF)
    elseif kind == "dead" then
      trunk(list, h * 0.9, math.max(0.7, h * 0.025), RGB(96, 84, 72))
    elseif kind == "winter" then   -- 冬天的树（没导入 winter.glb）：深色树干 + 几团挂着雪的灰白树冠
      trunk(list, h * 0.6, math.max(0.8, h * 0.03), RGB(70, 62, 56))
      ball(list, r * 1.2, V(0, h * 0.62, 0), RGB(206, 210, 214), Enum.Material.Snow)
      ball(list, r * 0.85, V(r * 0.3, h * 0.8, r * 0.15), RGB(188, 192, 196), Enum.Material.Snow)
    elseif kind == "bush" then
      ball(list, r * 1.3, V(0, r * 0.45, 0), BUSHC)
      ball(list, r * 0.9, V(r * 0.4, r * 0.35, 0), BUSHC)
    elseif kind == "log" then
      local p = Instance.new("Part")
      p.Shape = Enum.PartType.Cylinder
      p.Size = V(r * 1.8, 1.6, 1.6)
      p.Color, p.Material = TRUNK, Enum.Material.Wood
      table.insert(list, { p = p, rel = CF(0, 0.8, 0) })
    elseif kind == "rock" or kind == "outcrop" then
      local n = (kind == "outcrop") and 3 or 1
      for i = 1, n do
        local p = Instance.new("Part")
        p.Size = V(r * 1.1, h * 0.9, r * 0.9) * ((i == 1) and 1 or 0.7)
        p.Color, p.Material = ROCK, Enum.Material.Rock
        table.insert(list, { p = p, rel = CF((i - 1) * r * 0.5, h * 0.4, (i % 2) * r * 0.3) * CFrame.Angles(0.2 * i, i, 0.15) })
      end
    elseif kind == "palm" then
      -- 树干：三截，一截比一截歪一点（椰枣树的干是弯的），往上细一点
      local seg = h * 0.3
      local x, y = 0, 0
      for i = 1, 3 do
        local lean = 0.06 * i
        local p = Instance.new("Part")
        p.Shape = Enum.PartType.Cylinder
        p.Size = V(seg + 0.6, 1.6 - i * 0.14, 1.6 - i * 0.14)
        p.Color, p.Material = RGB(112, 88, 64), Enum.Material.Wood
        table.insert(list, { p = p, rel = CF(x + math.sin(lean) * seg / 2, y + seg / 2, 0) * CFrame.Angles(0, 0, math.pi / 2 - lean) })
        x += math.sin(lean) * seg
        y += math.cos(lean) * seg
      end
      -- 叶冠：一圈九片羽状叶（又长又窄的薄片，往外伸、往下垂），中间一团芽
      local top = V(x, y, 0)
      for i = 1, 9 do
        local a = i / 9 * math.pi * 2
        local L = r * 1.1
        local p = Instance.new("Part")
        p.Size = V(L, 0.3, 2.2)
        p.Color = (i % 2 == 0) and RGB(70, 96, 46) or RGB(88, 110, 54)
        p.Material = Enum.Material.Grass
        table.insert(list, { p = p, rel = CF(top) * CFrame.Angles(0, a, 0) * CFrame.Angles(0, 0, -0.45 - (i % 3) * 0.12) * CF(L / 2, 0, 0) })
      end
      ball(list, 2.8, top + V(0, 0.4, 0), RGB(74, 86, 44), Enum.Material.Grass)
    elseif kind == "cactus" then
      -- 蒙着沙的灰橄榄绿；棱沟里暗。底下那一截发黄发灰（老皮）
      local GREEN, GREEN2, GROOVE, OLD = RGB(108, 112, 80), RGB(98, 103, 74), RGB(70, 76, 52), RGB(118, 106, 80)
      local ribs = string.sub(k, -2) ~= "_m"   -- 近处带棱
      local UPV = V(0, 1, 0)
      local function rod(mid, dir, len, dia, color, mat)
        local p = Instance.new("Part")
        p.Shape = Enum.PartType.Cylinder
        p.Size = V(len, dia, dia)
        p.Color, p.Material = color, mat or Enum.Material.Concrete
        p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
        table.insert(list, { p = p, rel = alongX(mid, dir) })
      end
      -- 一根柱子：底在 base、往 dir（单位向量）长 len，粗 dia；n 道棱
      local function col(base, dir, len, dia, color, n)
        color = color or GREEN
        local mid = base + dir * (len / 2)
        if not ribs then
          rod(mid, dir, len, dia, color)
          ball(list, dia, base + dir * len, color, Enum.Material.Concrete)
          return
        end
        rod(mid, dir, len, dia * 0.86, GROOVE)
        local side = (math.abs(dir.Y) > 0.9) and V(1, 0, 0) or UPV
        local u = dir:Cross(side).Unit
        local w = u:Cross(dir)
        n = n or 9
        for i = 1, n do
          local a = i / n * math.pi * 2
          local out = u * math.cos(a) + w * math.sin(a)
          rod(mid + out * (dia * 0.4), dir, len, dia * 0.21, (i % 3 == 0) and GREEN2 or color)
        end
        ball(list, dia * 0.95, base + dir * len, color, Enum.Material.Concrete)
      end
      local kk = string.gsub(k, "_m$", "")
      if kk == "cactus1" then
        col(V(0, 0, 0), UPV, h - 1.5, 3.2, GREEN, 11)
        rod(V(0, h * 0.045, 0), UPV, h * 0.09, 3.35, OLD)
        -- 臂：从主干斜着伸出去一小截，拐个弯往上长；长短、高低各不一样
        for i, a in ipairs({ { 0.4, 0.42, 0.36 }, { 3.4, 0.55, 0.27 }, { 1.9, 0.3, 0.2 } }) do
          local out = V(math.cos(a[1]), 0.22, math.sin(a[1])).Unit
          local y0 = h * a[2]
          local reach = 3.9 + i * 0.4
          local tip = V(0, y0, 0) + out * reach
          rod(V(0, y0, 0) + out * (reach / 2), out, reach, 2.05, GREEN2)
          ball(list, 2.2, tip, GREEN2, Enum.Material.Concrete)
          col(tip, (UPV + V(out.X, 0, out.Z) * 0.07).Unit, h * a[3], 2.25, GREEN2, 8)
        end
      elseif kk == "cactus2" then
        for i, a in ipairs({ { 0, 0, 1.0 }, { 0.9, 2.6, 0.78 }, { 2.7, 2.9, 0.62 }, { 4.3, 2.4, 0.86 }, { 5.4, 3.2, 0.5 } }) do
          local out = V(math.cos(a[1]), 0, math.sin(a[1]))
          local dir = (UPV + out * ((i == 1) and 0 or 0.16)).Unit
          col(out * a[2] * ((i == 1) and 0 or 1), dir, h * a[3] - 1.2, 2.5, (i % 2 == 0) and GREEN2 or GREEN, 8)
        end
      else
        for i, a in ipairs({ { 0, 0, 1.0, 5.2 }, { 1.2, 4.6, 0.7, 4.4 }, { 3.3, 4.2, 0.82, 4.8 }, { 4.9, 5.0, 0.55, 4.0 } }) do
          local out = V(math.cos(a[1]), 0, math.sin(a[1]))
          col(out * a[2] * ((i == 1) and 0 or 1), UPV, math.max(1.5, h * a[3] - a[4] / 2), a[4], (i % 2 == 0) and GREEN2 or GREEN, 12)
        end
      end
    elseif kind == "deadtree" then
      local BARK, BARK2 = RGB(128, 113, 96), RGB(104, 91, 78)   -- 晒得发灰的枯木
      -- 一截枝：从 base 往 dir 长 len，粗 dia
      local function limb(base, dir, len, dia, color)
        local p = Instance.new("Part")
        p.Shape = Enum.PartType.Cylinder
        p.Size = V(len, dia, dia)
        p.Color, p.Material = color or BARK, Enum.Material.Wood
        local mid = base + dir * (len / 2)
        table.insert(list, { p = p, rel = alongX(mid, dir) })
        return base + dir * len
      end
      local function dirOf(az, up) return V(math.cos(az) * math.cos(up), math.sin(up), math.sin(az) * math.cos(up)) end
      if k == "deadbush" then
        for i = 1, 7 do
          limb(V(0, 0, 0), dirOf(i * 0.9 + (i % 3) * 0.3, 0.55 + (i % 4) * 0.2), h * (0.75 + (i % 3) * 0.14), 0.4, (i % 2 == 0) and BARK2 or BARK)
        end
      else
        -- 主干两截（歪一点、上面细），顶上分两三杈，每杈再分小枝
        local lean = (k == "deadtree1") and 0.1 or 0.22
        local top1 = limb(V(0, -0.5, 0), dirOf(0.7, math.pi / 2 - lean), h * 0.42, math.max(1.3, h * 0.085))
        local top2 = limb(top1, dirOf(2.6, math.pi / 2 - lean * 1.6), h * 0.24, math.max(1.0, h * 0.06))
        local forks = (k == "deadtree1") and { { 0.3, 0.75, 0.36 }, { 2.3, 0.6, 0.34 }, { 4.4, 0.85, 0.3 } } or { { 1.0, 0.55, 0.42 }, { 3.9, 0.7, 0.38 } }
        for i, f in ipairs(forks) do
          local tip = limb(top2, dirOf(f[1], f[2]), h * f[3], 0.75, BARK2)
          limb(tip, dirOf(f[1] + 0.7, f[2] - 0.25), h * 0.2, 0.42, BARK2)
          limb(tip, dirOf(f[1] - 0.6, f[2] + 0.2), h * 0.17, 0.4, BARK)
          if i == 1 then limb(top1, dirOf(f[1] + 2.2, 0.5), h * 0.26, 0.6, BARK2) end
        end
      end
    elseif kind == "flower" and k == "flowers" then
      for i = 1, 6 do
        ball(list, 0.55, V(math.cos(i * 1.7) * r * 0.5, 0.7, math.sin(i * 2.3) * r * 0.5), RGB(236, 204, 40), Enum.Material.SmoothPlastic)
      end
    else
      return false   -- 草丛：零件拼不出来（地形草已经有了）
    end
    return list
  end
  -- 树叶、灌木的叶片卡片能不能镂空（用户 11-29 截图：雪地上一团团黑的「晶体」、天上一大片——冬季树包的叶片卡片整片画成了实心）：
  --   原模型的叶片材质是 glTF 的 MASK（镂空），Studio 导入成 SurfaceAppearance 时 AlphaMode 不是 Transparency，透明的地方照样画出来。
  --   AlphaMode 不对先试着改成 Transparency（Roblox 文档：叶子这种硬边的镂空用 Transparency、零件 Transparency = 0——走镂空，便宜）；
  --   改不了、或者贴图加载失败（Tint 报的）：不用导入的树，换零件拼的雪松（不难看、也不卡）。重新导入 11-29 的 winter.glb（叶片换成 BLEND）就好了
  local FOLIAGE = { winter = true, bush = true }
  local foliageBad, foliageWarned = false, false
  local function foliageWarn(why)
    if foliageWarned then return end
    foliageWarned = true
    warn("[全面大战场] 冬季树包（winter.glb）的叶片" .. why .. "：先用零件拼的树。重新「导入 3D」一次 models/scenery/winter.glb（11-29 版，叶片材质换成了 BLEND）就能用回原模型")
  end
  local function alphaOk(p)
    local sa = p:FindFirstChildOfClass("SurfaceAppearance")
    if sa then
      if sa.AlphaMode ~= Enum.AlphaMode.Transparency then
        pcall(function() sa.AlphaMode = Enum.AlphaMode.Transparency end)
      end
      return sa.AlphaMode == Enum.AlphaMode.Transparency
    end
    local ok, tid = pcall(function() return p.TextureID end)
    return ok and (tid or "") ~= ""   -- MeshPart 的 TextureID：贴图的透明通道直接镂空
  end
  -- 导入的原模型：各块按元数据里的中心找回这株的原点（only：只要这一块，冬季树远处的轮廓片）
  local function fromImport(k, only)
    local f = importedFolder()
    local src = f and f:FindFirstChild(k)
    local m = META[k]
    if not src or not m then return nil end
    local parts = {}
    for _, p in ipairs(src:GetChildren()) do
      if p:IsA("BasePart") and (not only or string.match(p.Name, "__([%w_]+)$") == only) then table.insert(parts, p) end
    end
    if #parts == 0 then return nil end
    if FOLIAGE[m.kind] then
      if foliageBad then return nil end
      for _, p in ipairs(parts) do
        if not alphaOk(p) then
          foliageBad = true
          foliageWarn("镂空不起作用（导入时 AlphaMode 没设成 Transparency）")
          return nil
        end
      end
    end
    -- 各块照元数据里的中心摆（相对这株的原点），再补回导入时转掉的半圈（ImportTurn.lua）——不用导入零件自己的位置和朝向
    local byName = {}
    for _, pm in ipairs(m.parts) do byName[pm.name] = pm end
    local list = {}
    for _, p in ipairs(parts) do
      local pm = byName[string.match(p.Name, "__([%w_]+)$") or ""]
      if pm then table.insert(list, { p = p, rel = CF(pm.c[1], pm.c[2], pm.c[3]) * TURN }) end
    end
    if #list == 0 then return nil end
    return list
  end
  local function template(k)
    local t = templates[k]
    if t == nil then
      if k == "broad_p" then   -- 远处的阔叶树：树干 + 一团树冠（两块零件）
        t = {}
        trunk(t, 24, 1.6)
        ball(t, 30, V(0, 30, 0), LEAF, Enum.Material.LeafyGrass)
      elseif k == "palm_p" then   -- 远处的椰枣树：树干 + 一块扁的叶冠（两块零件）
        t = {}
        trunk(t, 33, 1.3, RGB(112, 88, 64))
        local p = Instance.new("Part")
        p.Shape = Enum.PartType.Cylinder
        p.Size = V(4, 20, 20)
        p.Color, p.Material = RGB(80, 102, 50), Enum.Material.Grass
        table.insert(t, { p = p, rel = CF(0, 33, 0) * CFrame.Angles(0, 0, math.pi / 2) })
      elseif string.match(k, "^(.-)_p$") and META[string.match(k, "^(.-)_p$")] and (META[string.match(k, "^(.-)_p$")].kind == "cactus"
        or META[string.match(k, "^(.-)_p$")].kind == "deadtree") then
        -- 远处的仙人掌 / 枯树：一根柱子（仙人掌矮的那种一个扁球），枯树再加一根斜枝
        local m = META[string.match(k, "^(.-)_p$")]
        t = {}
        if m.kind == "cactus" then
          if m.h < 12 then ball(t, m.h * 1.1, V(0, m.h * 0.4, 0), RGB(98, 103, 74), Enum.Material.Concrete)
          else trunk(t, m.h, 3.4, RGB(98, 103, 74)) end
        else
          trunk(t, m.h * 0.8, math.max(1.2, m.h * 0.07), RGB(120, 106, 90))
          local p = Instance.new("Part")
          p.Shape = Enum.PartType.Cylinder
          p.Size = V(m.h * 0.45, 0.8, 0.8)
          p.Color, p.Material = RGB(104, 90, 76), Enum.Material.Wood
          table.insert(t, { p = p, rel = CF(m.h * 0.14, m.h * 0.72, 0) * CFrame.Angles(0, 0, 0.9) })
        end
      else
        local base = string.match(k, "^(.-)_p$")
        if base and META[base] and META[base].kind == "winter" then   -- 冬季树远处：只要轮廓片；没有就一团挂雪的树冠（一块零件）
          t = fromImport(base, "Planes")
          if not t then
            local m = META[base]
            t = {}
            ball(t, m.r * 1.3, V(0, m.h * 0.58, 0), RGB(200, 204, 208), Enum.Material.Snow)
          end
        else
          t = fromImport(k) or fallback(k)
        end
      end
      templates[k] = t
    end
    return t
  end
  G.sceneryImported = function() local f = importedFolder() return f ~= nil and #f:GetChildren() > 0 end

  ---------------------------------------------------------------- 对象池（同一种、同一档大小）

  local pools = {}   -- [键 .. "#" .. 档] = { 实例, … }
  local nLive, nMade = 0, 0
  -- 同一种按大小分档放进对象池（一档一个缩放）：0.45～1.15 每 0.1 一档（钢城的行道树小，原来最小 0.85 一档，画出来比撞的范围大）
  local function bucketOf(s) return math.clamp(math.floor((s - 0.45) / 0.1 + 0.5), 0, 7) end
  local function newInst(k, b)
    local t = template(k)
    if not t then return nil end
    local s = 0.45 + b * 0.1
    local kind = META[k] and META[k].kind or ""
    local shadow = (kind == "conifer" or kind == "broad" or kind == "winter" or kind == "rock" or kind == "outcrop" or kind == "palm") and quality >= 7
      or ((kind == "cactus" or kind == "deadtree") and quality >= 4)   -- 太阳压低以后影子拖得老长：沙漠上就这么几棵，没影子像贴上去的
    local inst = { k = k, b = b, parts = {}, rels = {} }
    for i, it in ipairs(t) do
      local p = Tint.fix(it.p:Clone(), it.p)
      prepPart(p, shadow)
      p.Size = it.p.Size * s
      local r = it.rel
      inst.parts[i] = p
      inst.rels[i] = CF(r.Position * s) * (r - r.Position)
      p.CFrame = HIDE
      p.Parent = folder
    end
    nMade += 1
    return inst
  end
  local moveP, moveC = {}, {}
  local function queueMove(inst, cf)
    for i, p in ipairs(inst.parts) do
      moveP[#moveP + 1] = p
      moveC[#moveC + 1] = cf * inst.rels[i]
    end
  end
  local function take(k, s)
    local b = bucketOf(s)
    local key = k .. "#" .. b
    local pool = pools[key]
    local inst = pool and table.remove(pool)
    if not inst then inst = newInst(k, b) end
    if inst then nLive += 1 end
    return inst
  end
  local function give(inst)
    local key = inst.k .. "#" .. inst.b
    pools[key] = pools[key] or {}
    table.insert(pools[key], inst)
    queueMove(inst, HIDE)
    nLive -= 1
  end

  ---------------------------------------------------------------- 格子

  local cells = {}   -- [格子键] = { cx, cz, [层] = { 株, … } }
  local function cellKey(cx, cz) return cx * 100003 + cz end
  -- 用户：花草树木删掉——树、灌木、草丛、花丛都不摆了，只留石头；地形自带的草叶后来也去掉了（用户 11-21：直接把草删掉——World.lua 写地形不用 Grass 材质；Terrain.Decoration 脚本改不了）
  -- 钢城（用户 11-26「要有可以撞倒的树，也可以被打倒」）：树层回来了，只摆 Map.TREES 里的（撞倒、炸倒的按服务器同步的状态画成倒着的）
  local LAYERS = { "rock" }
  local function layersFor()
    LAYERS = (G.Map and G.Map.TREES) and { "rock", "tree" } or { "rock" }
    -- 赤桥雪谷（12-19）：树、灌木、岩石归 Client/VermilionView.lua 画（九万来件，按 200 米一块换远景网格、每棵自己的宽高）——这里一层都不摆
    --   雾冠河谷（12-21）：树、灌木、石头是地点文件里 codex 摆的零件（Map.OWN_FLORA）——同样一层都不摆
    if G.Map and (G.Map.VERMILION or G.Map.OWN_FLORA) then LAYERS = {} end
  end
  layersFor()
  local maxR = 0
  for _, l in ipairs(LAYERS) do maxR = math.max(maxR, LAYER_R[l] or 0) end

  local lastPos, timer = nil, 0
  -- 自动画质（Fx.lua 的 G.perfK）：卡了树林画得近一点，流畅了再放远；变了就整片重挑一次
  local D0, curK = {}, 1
  for name, r in pairs(D) do D0[name] = r end
  local function applyK(k)
    curK = k
    for name, r in pairs(D0) do D[name] = r * k end
    LAYER_R.tree, LAYER_R.bush, LAYER_R.rock, LAYER_R.grass, LAYER_R.flower = D.far, D.bush, D.rock, D.grass, D.flower
    maxR = 0
    for _, l in ipairs(LAYERS) do maxR = math.max(maxR, LAYER_R[l] or 0) end
    lastPos = nil
  end
  local stats = { cells = 0, items = 0, live = 0, made = 0, genMs = 0 }
  G.sceneryStats = stats
  -- byKey / tris（每一版摆了多少株、原模型一共多少三角形：调距离、测试看）谁读才现算（12-02 卡顿排查）——
  --   原来每次更新（飞着的时候一秒十几次）都把所有格子再走一遍算它；性能面板不读这两项
  local function countKinds()
    local byKey, tris = {}, 0
    for _, c in pairs(cells) do
      for _, layer in ipairs(LAYERS) do
        for _, it in ipairs(c[layer] or {}) do
          if it.cur then
            byKey[it.cur] = (byKey[it.cur] or 0) + 1
            tris += (META[it.cur] and META[it.cur].tris or 0)
          end
        end
      end
    end
    return byKey, tris
  end
  setmetatable(stats, { __index = function(t, k)
    if k == "byKey" or k == "tris" then
      local b, tr = countKinds()
      rawset(t, "byKey", b)
      rawset(t, "tris", tr)
      return rawget(t, k)
    end
    return nil
  end })
  -- 由近到远的格子偏移（按格子中心的距离排好；半径变了才重排）：原来每次更新现建五千多个小表再整体排序
  local offs, offsRc = nil, -1
  local function offsetsFor(rc)
    if offsRc == rc then return offs end
    local list = {}
    for dz = -rc, rc do
      for dx = -rc, rc do list[#list + 1] = { dx, dz, dx * dx + dz * dz } end
    end
    table.sort(list, function(a, b) return a[3] < b[3] end)
    offs, offsRc = list, rc
    return list
  end
  local gen = 0   -- 第几次更新（格子上记着最近一次在范围里是哪一次：不再每次新建一张「这次见过哪些格子」的表）

  -- 车压着的草、花、灌木、石头不画（用户：坦克都卡在地底下——草丛一丛 2～3.5 格高、石头半埋，原来照样从车身里长出来，
  --   履带、车体下半截全被盖住，夜视里看着就像车陷在地里）。车的占地（长宽各放 3 格）按车头方向算；树不管（车从树林穿过去照旧）
  local FLAT_KIND = { grass = true, flower = true, bush = true, log = true, rock = true, outcrop = true }
  local flats = {}
  local function collectFlats(cp)
    table.clear(flats)
    for _, v in pairs(G.views or {}) do
      local d = v.def
      if v.kind == "veh" and d and v.cf and d.L and d.W then
        local p = v.cf.Position
        if math.abs(p.X - cp.X) < maxR and math.abs(p.Z - cp.Z) < maxR then
          local lv = v.cf.LookVector
          local fx, fz = lv.X, lv.Z
          local m = math.sqrt(fx * fx + fz * fz)
          if m > 1e-3 then fx, fz = fx / m, fz / m else fx, fz = 0, -1 end
          table.insert(flats, { x = p.X, z = p.Z, fx = fx, fz = fz, hl = d.L / 2 + 3, hw = d.W / 2 + 3, r = math.sqrt(d.L * d.L + d.W * d.W) / 2 + 9 })
        end
      end
    end
  end
  local function underVeh(it)
    if #flats == 0 then return false end
    local m = META[it.k]
    if not m or not FLAT_KIND[m.kind] then return false end
    local rr = math.min(4, (m.r or 2) * (it.s or 1) * 0.5)
    for _, f in ipairs(flats) do
      local dx, dz = it.x - f.x, it.z - f.z
      if math.abs(dx) < f.r and math.abs(dz) < f.r then
        local along = dx * f.fx + dz * f.fz
        local side = dx * f.fz - dz * f.fx
        if math.abs(along) < f.hl + rr and math.abs(side) < f.hw + rr then return true end
      end
    end
    return false
  end
  G.sceneryUnderVeh = underVeh

  -- 镜头的速度（每帧平滑着估）：开飞机一秒几百上千格时，摆树、石头的中心往前挪（用户 11-28「飞机飞太快 地图加载跟不上
  --   做一个流体预加载 根据飞机的速度和方向」）——前面的格子先算、先摆，身后飞过去的先收；每秒 120 格以下（车、人）不挪
  local camVel = V(0, 0, 0)
  local LEAD_V, LEAD_K, LEAD_MAX = 120, 0.8, 600
  local function leadOf()
    local vh = V(camVel.X, 0, camVel.Z)
    local spd = vh.Magnitude
    if spd <= LEAD_V then return V(0, 0, 0) end
    return vh.Unit * math.min((spd - LEAD_V) * LEAD_K, LEAD_MAX)
  end
  G.sceneryLead = function() return leadOf(), camVel end   -- 测试用
  -- 放大看远处的那一点（光电吊舱、瞄准镜变焦：用户 11-28「吊舱ui和战雷对其 加一个LOD」）：那一点四周一圈的格子也摆，
  --   挑版本按「离镜头的距离 ÷ 倍率」——放大 12 倍看 6 公里外，那片树按 500 格的样子画（不再是一片光秃秃、或者一排公告板）
  local focus = nil   -- { p = 世界坐标, zoom = 倍率 }
  G.sceneryFocus = function(p, zoom)
    if typeof(p) == "Vector3" and (zoom or 1) >= 1.5 then focus = { p = p, zoom = zoom } else focus = nil end
  end

  -- 一次更新：镜头附近的格子按距离挑版本；超出范围的收回池里
  local fadeOn = false   -- 头一遍（进场时身边的一圈一次摆满）不淡，之后新摆出来的才淡入
  local function update(budgetMs)
    local cp = cam.CFrame.Position + leadOf()
    local t0 = os.clock()
    collectFlats(cp)
    local ccx, ccz = math.floor(cp.X / CELL), math.floor(cp.Z / CELL)
    local rc = math.ceil(maxR / CELL) + 1
    local changes = 0
    gen += 1
    local myGen = gen
    -- 由近到远：先摆近的（预算用完了远处下次再说）。放大看（瞄准镜、吊舱）时照原来的办法现排（要按放大后的远近插队），
    --   平时按排好的偏移走（offsetsFor）
    local useOrder = focus ~= nil
    local order = {}
    local inOrder = {}
    local fp, fz, FR = nil, 1, 0   -- 放大看的那一点、倍率、范围（下面逐株算远近也要用）
    if useOrder then
    for dz = -rc, rc do
      for dx = -rc, rc do
        local x0, z0 = (ccx + dx) * CELL, (ccz + dz) * CELL
        local ex = math.max(x0 - cp.X, 0, cp.X - (x0 + CELL))
        local ez = math.max(z0 - cp.Z, 0, cp.Z - (z0 + CELL))
        local d = math.sqrt(ex * ex + ez * ez)
        if d < maxR then
          table.insert(order, { ccx + dx, ccz + dz, d })
          inOrder[cellKey(ccx + dx, ccz + dz)] = #order
        end
      end
    end
    -- 放大看的那一点：四周 FR 格以内的格子按「离镜头的距离 ÷ 倍率」算远近（排进同一个由近到远的队）
    if focus then
      fp, fz = focus.p, focus.zoom
      FR = math.clamp(maxR * 0.5, 240, 700)
      local fcx, fcz = math.floor(fp.X / CELL), math.floor(fp.Z / CELL)
      local fr = math.ceil(FR / CELL) + 1
      for dz = -fr, fr do
        for dx = -fr, fr do
          local x0, z0 = (fcx + dx) * CELL, (fcz + dz) * CELL
          local ex = math.max(x0 - fp.X, 0, fp.X - (x0 + CELL))
          local ez = math.max(z0 - fp.Z, 0, fp.Z - (z0 + CELL))
          if ex * ex + ez * ez < FR * FR then
            local cx0, cz0 = x0 + CELL / 2 - cam.CFrame.Position.X, z0 + CELL / 2 - cam.CFrame.Position.Z
            local dEff = math.sqrt(cx0 * cx0 + cz0 * cz0) / fz
            local key = cellKey(fcx + dx, fcz + dz)
            local j = inOrder[key]
            if j then
              order[j][3] = math.min(order[j][3], dEff)
            elseif dEff < maxR then
              table.insert(order, { fcx + dx, fcz + dz, dEff })
              inOrder[key] = #order
            end
          end
        end
      end
    end
    table.sort(order, function(a, b) return a[3] < b[3] end)
    end
    local offL = (not useOrder) and offsetsFor(rc) or nil
    for oi = 1, useOrder and #order or #offL do
      local cx, cz, dCell
      if useOrder then
        local o = order[oi]
        cx, cz, dCell = o[1], o[2], o[3]
      else
        local o = offL[oi]
        cx, cz = ccx + o[1], ccz + o[2]
        local x0, z0 = cx * CELL, cz * CELL
        local ex = math.max(x0 - cp.X, 0, cp.X - (x0 + CELL))
        local ez = math.max(z0 - cp.Z, 0, cp.Z - (z0 + CELL))
        dCell = math.sqrt(ex * ex + ez * ez)
      end
      if dCell < maxR then
      local key = cellKey(cx, cz)
      local c = cells[key]
      if not c then
        c = { cx = cx, cz = cz }
        cells[key] = c
      end
      c.gen = myGen
      for _, layer in ipairs(LAYERS) do
        if dCell < LAYER_R[layer] then
          local list = c[layer]
          if not list and os.clock() - t0 < budgetMs / 1000 then
            local g0 = os.clock()
            list = Flora.cell(cx, cz, layer)
            stats.genMs += (os.clock() - g0) * 1000
            c[layer] = list
            stats.items += #list
          end
          if list then
            for _, it in ipairs(list) do
              local dx, dz = it.x - cp.X, it.z - cp.Z
              local dy = (it.y - cp.Y) * 0.5   -- 天上往下看：高度算一半（飞机上看地面不至于全变公告板）
              local d = math.sqrt(dx * dx + dz * dz + dy * dy)
              if fp and (it.x - fp.X) ^ 2 + (it.z - fp.Z) ^ 2 < FR * FR then d = math.min(d, d / fz) end   -- 放大看的那一片
              local w = want(it.k, d)
              if w and underVeh(it) then w = nil end   -- 车压着：先收起来，车开走了下一次更新再摆回去
              if w ~= it.cur then
                if changes < 400 then
                  if it.inst then give(it.inst) it.inst = nil end
                  if w then
                    local inst = take(w, it.s)
                    if inst then
                      queueMove(inst, G.treeItemCF and G.treeItemCF(it) or (CF(it.x, it.y, it.z) * CFrame.Angles(0, it.yaw, 0)))
                      it.inst = inst
                      -- 从没有到有（走到跟前才摆出来的）：淡入，不整个蹦出来（用户 12-01「我需要平滑的streaming 而不是移动到一块突然蹦出来一个东西」；
                      --   Client/Stream.lua 的 G.fadeIn）；换远近版本的（原来就画着）不淡——不然中间闪一下
                      if it.cur == nil and fadeOn and G.fadeIn then G.fadeIn(inst.parts) end
                    end
                  end
                  it.cur = w
                  changes += 1
                end
              end
            end
          end
        elseif c[layer] then   -- 这一层超出范围：全收回
          for _, it in ipairs(c[layer]) do
            if it.inst then give(it.inst) it.inst = nil end
            it.cur = nil
          end
        end
      end
      end   -- if dCell < maxR
    end
    -- 远得不在范围里的格子：收回、扔掉（再回来重新算）
    for key, c in pairs(cells) do
      if c.gen ~= myGen then
        for _, layer in ipairs(LAYERS) do
          for _, it in ipairs(c[layer] or {}) do if it.inst then give(it.inst) it.inst = nil end end
        end
        cells[key] = nil
      end
    end
    if #moveP > 0 then
      workspace:BulkMoveTo(moveP, moveC, Enum.BulkMoveMode.FireCFrameChanged)
      table.clear(moveP)
      table.clear(moveC)
    end
    local n = 0
    for _ in pairs(cells) do n += 1 end
    stats.cells, stats.live, stats.made = n, nLive, nMade
    stats.byKey, stats.tris = nil, nil   -- 按版本数（摆出来多少株、多少三角形）：谁读才现算（上面 countKinds）
    if changes == 0 then fadeOn = true end   -- 身边这一圈摆齐了：之后再摆出来的是走过去才进范围的
    return changes
  end
  G.sceneryUpdate = update

  ---------------------------------------------------------------- 远景树林（用户 11-29「我能不能把视距调整到能看到远方的细节但是不卡」）
  --   上面的格子系统只把树画到 D.far（约一千三百格），再远的山坡一片光秃秃。这里把更远的树也摆上，只用轮廓片（冬季树的 Planes，
  --   一棵一块零件、同一种共用网格，一百来个三角形以内）——不卡的办法是不逐棵算：按 FC 格的大格子成片摆 / 收，
  --   整格都在 D.far 以外的整格摆上；只有跨着 D.far 那一圈的格子一棵棵看（D.far 以内归上面的格子系统画）。
  --   多远照设置里的「视距」（Settings.lua 的 G.viewDist：标准 = 不画、远 4500、很远 9000），再乘自动画质（G.perfK）；
  --   镜头挪了 48 格以上或者过了半秒才更新一次，一次最多新摆 FAR_BUDGET 棵（飞到新的地方分几帧摆满，不一下子卡）
  local FC, FAR_BUDGET = 512, 500
  local farIdx = nil   -- { map = Map.TREES, cells = { [大格子键] = { cx, cz, list = { 树, … } } } }
  local farOn = {}     -- [大格子键] = true：这一格的远景摆着（至少摆了一部分）
  local farLast, farT, farN = nil, 0, 0
  local function farIndex()
    local M = G.Map
    local TR = M and M.TREES
    if not TR then return nil end
    if farIdx and farIdx.map == TR then return farIdx end
    local idx = { map = TR, cells = {} }
    for _, t in pairs(TR) do
      local m = type(t) == "table" and t.k and META[t.k]
      if m and m.kind == "winter" then   -- 只有冬季树有远处的轮廓片（_p）
        local cx, cz = math.floor(t.x / FC), math.floor(t.z / FC)
        local key = cellKey(cx, cz)
        local c = idx.cells[key]
        if not c then
          c = { cx = cx, cz = cz, list = {} }
          idx.cells[key] = c
        end
        table.insert(c.list, t)
      end
    end
    farIdx = idx
    return idx
  end
  local function farHideCell(key)
    local c = farIdx and farIdx.cells[key]
    for _, t in ipairs(c and c.list or {}) do
      if t.finst then
        give(t.finst)
        t.finst = nil
        farN -= 1
      end
    end
    farOn[key] = nil
  end
  local function farReset()
    for key in pairs(farOn) do farHideCell(key) end
    farIdx, farLast = nil, nil
  end
  local function farStep(dt)
    farT += dt
    local R = (G.viewDist or 0) * math.clamp(G.perfK or 1, 0.55, 1.2)
    local near = D.far
    local idx = (R > near) and farIndex() or nil
    if farIdx and farIdx ~= idx then   -- 视距改成「标准」、换了地图：全收
      farReset()
      if not idx then return end
      idx = farIndex()
    end
    if not idx then return end
    local cp = cam.CFrame.Position + leadOf()   -- 同上面的格子系统（飞得快往前挪）
    if farLast and (cp - farLast).Magnitude < 48 and farT < 0.5 then return end
    farT, farLast = 0, cp
    local fp, FR = focus and focus.p, math.clamp(maxR * 0.5, 240, 700)   -- 放大看的那一片归上面的格子系统（画细的版本）
    local want = {}
    local rc = math.ceil(R / FC) + 1
    local ccx, ccz = math.floor(cp.X / FC), math.floor(cp.Z / FC)
    for dz = -rc, rc do
      for dx = -rc, rc do
        local key = cellKey(ccx + dx, ccz + dz)
        local c = idx.cells[key]
        if c then
          local x0, z0 = c.cx * FC, c.cz * FC
          local ex = math.max(x0 - cp.X, 0, cp.X - (x0 + FC))
          local ez = math.max(z0 - cp.Z, 0, cp.Z - (z0 + FC))
          local dmin = math.sqrt(ex * ex + ez * ez)
          if dmin < R then want[key] = dmin end
        end
      end
    end
    for key in pairs(farOn) do
      if not want[key] then farHideCell(key) end
    end
    local budget = FAR_BUDGET
    for key, dmin in pairs(want) do
      local c = idx.cells[key]
      local all = dmin >= near and not (fp and dmin < (fp - cp).Magnitude + FR + FC * 1.5)   -- 整格在 D.far 以外（也不挨着放大看的那片）：不用一棵棵算
      for _, t in ipairs(c.list) do
        local show = all
        if not all then
          local dx, dz, dy = t.x - cp.X, t.z - cp.Z, (t.y - cp.Y) * 0.5
          show = (dx * dx + dz * dz + dy * dy) >= near * near
          if show and fp and (t.x - fp.X) ^ 2 + (t.z - fp.Z) ^ 2 < FR * FR then show = false end
        end
        if show then
          if not t.finst and budget > 0 then
            local inst = take(t.k .. "_p", t.s or 1)
            if inst then
              queueMove(inst, G.treeItemCF and G.treeItemCF(t) or (CF(t.x, t.y, t.z) * CFrame.Angles(0, t.yaw or 0, 0)))
              t.finst = inst
              farN += 1
              budget -= 1
            end
          end
        elseif t.finst then
          give(t.finst)
          t.finst = nil
          farN -= 1
        end
      end
      farOn[key] = true
    end
    if budget <= 0 then farLast = nil end   -- 这一轮没摆完：下一帧接着摆
    if #moveP > 0 then
      workspace:BulkMoveTo(moveP, moveC, Enum.BulkMoveMode.FireCFrameChanged)
      table.clear(moveP)
      table.clear(moveC)
    end
  end
  G.sceneryFar = function() return farN, (G.viewDist or 0) * math.clamp(G.perfK or 1, 0.55, 1.2) end   -- 测试用：远景摆了几棵、画到多远

  -- 叶片贴图加载失败（Tint 报的：导入时没传上去、还在审核）：已经摆出去的导入树全换成零件拼的——模板、对象池清掉，下一次更新重摆
  --   （不然 Tint 给叶片卡片上平均色，一棵树就是一团实心的深色卡片）
  local function resetFoliage()
    local function foliageKey(k)
      local base = k and (string.match(k, "^(.-)_p$") or k)
      local m = base and META[base]
      return m ~= nil and FOLIAGE[m.kind] == true
    end
    for _, c in pairs(cells) do
      for _, layer in ipairs(LAYERS) do
        for _, it in ipairs(c[layer] or {}) do
          if it.inst and foliageKey(it.cur) then
            for _, p in ipairs(it.inst.parts) do p:Destroy() end
            it.inst, it.cur = nil, nil
            nLive -= 1
          end
        end
      end
    end
    for key, pool in pairs(pools) do
      if foliageKey(string.match(key, "^(.-)#")) then
        for _, inst in ipairs(pool) do for _, p in ipairs(inst.parts) do p:Destroy() end end
        pools[key] = nil
      end
    end
    for k in pairs(templates) do if foliageKey(k) then templates[k] = nil end end
    lastPos = nil
  end
  Tint.onBad(function(name)
    if foliageBad or not string.match(name, "^N_w[ts]%d+__") then return end
    foliageBad = true
    foliageWarn("贴图加载失败（导入时没传上去、或者还在审核）")
    resetFoliage()
  end)
  G.sceneryFoliageBad = function() return foliageBad end   -- 测试用

  ---------------------------------------------------------------- 倒下的树（钢城 Map.TREES；服务器 Trees.lua 记谁倒了、往哪边倒）
  --   服务器发 fx { k = "tree", id, d 往哪边倒（方位角）}：这棵从直立往那边倒下去（1.3 秒，越倒越快，落地弹一下），倒完躺着（枝叶撑着，八十多度）；
  --   后进来的人按 workspace 属性 TreesDown（"编号:方位角度数,…"）直接摆成倒着的；fx treeReset（新一局）全部立回去。
  --   自己开的车撞上（Drive.lua 调 G.treeKnock）：先在本地倒（不等服务器，撞上那一下就倒），再告诉服务器
  local down = {}        -- [编号] = { yaw = 往哪边倒（弧度，0 朝 +Z）, t0 = 开始倒的时刻（os.clock）}
  local falling = {}     -- 正在倒的（每帧挪）
  local FALL_T, LIE = 1.3, math.rad(84)
  local function fallAngle(dn)
    local u = (os.clock() - dn.t0) / FALL_T
    if u >= 1 then
      local b = u - 1   -- 落地弹一下
      if b < 0.35 then return LIE - math.sin(b / 0.35 * math.pi) * math.rad(5) end
      return LIE
    end
    return LIE * u * u   -- 越倒越快
  end
  local UPV = V(0, 1, 0)
  function G.treeItemCF(it)
    local base = CF(it.x, it.y, it.z)
    local dn = it.id and down[it.id]
    if not dn then return base * CFrame.Angles(0, it.yaw, 0) end
    if dn.gone then return HIDE end   -- 打爆了的仙人掌：整棵藏起来（碎块是 cactusBurst 另外撒的）
    local dir = V(math.sin(dn.yaw), 0, math.cos(dn.yaw))
    local axis = UPV:Cross(dir)   -- 绕它转：树顶往 dir 那边倒
    return base * CFrame.fromAxisAngle(axis, fallAngle(dn)) * CFrame.Angles(0, it.yaw, 0)
  end
  function G.treeIsDown(id) return down[id] ~= nil end
  -- 仙人掌的三种没法（12-12 用户「仙人掌交互逻辑很奇怪」：原来车轻轻蹭一下也当场炸成满天飞的绿块、整棵没了）——服务器 Trees.lua 定是哪种（fx 的 g）：
  --   · 推倒（g 空）：从根上折断往一边倒下去、躺着（同树，下面 fall）；断口崩出几块、根上一小团土（cactusSnap）
  --   · 压扁 / 碾碎（g = 2）：车压上矮的一丛、开上躺着的大仙人掌——贴地往两边挤出来一把碎块、一团带绿的土，原地留一摊压扁的肉（cactusCrush）
  --   · 炸开（g = 1；机枪打爆的 g = 3 小一号）：炮弹、近处的爆炸——一把肉块往四周、往上飞（cactusBurst）
  -- 碎块（有物理，落地滚几下，两三秒后淡掉）
  local GREEN_SKIN, GREEN_PULP = RGB(84, 118, 66), RGB(150, 170, 96)
  local function chunk(fx, c, s0, vel, spin)
    local p = Instance.new("Part")
    local big = (0.5 + math.random() * 1.1) * s0
    if math.random() < 0.5 then
      p.Shape = Enum.PartType.Cylinder
      p.Size = V(big * (1.2 + math.random()), big, big)
    else
      p.Shape = Enum.PartType.Ball
      p.Size = V(big, big, big)
    end
    p.Color = (math.random() < 0.35) and GREEN_PULP or RGB(84 + math.random(0, 16), 118 + math.random(0, 14), 66)   -- 外皮绿、里面的肉浅一点
    p.Material = Enum.Material.Grass
    p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false
    p.CFrame = CF(c) * CFrame.Angles(math.random() * 6.3, math.random() * 6.3, 0)
    p.Parent = fx
    pcall(function()
      p.AssemblyLinearVelocity = vel
      p.AssemblyAngularVelocity = V(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * (spin or 14)
    end)
    return p
  end
  local function fxFolder(name, life)
    local fx = Instance.new("Folder")
    fx.Name = name
    fx.Parent = folder
    task.delay(life - 1.2, function()
      for _, q in ipairs(fx:GetChildren()) do
        if q:IsA("BasePart") and q.Transparency < 1 and not q.Anchored then
          pcall(function() game:GetService("TweenService"):Create(q, TweenInfo.new(0.8), { Transparency = 1 }):Play() end)
        end
      end
    end)
    game:GetService("Debris"):AddItem(fx, life)
    return fx
  end
  local function dustAt(fx, pos, s0, green)
    if not G.emitBurst then return end
    local holder = Instance.new("Part")
    holder.Anchored, holder.CanCollide, holder.CanQuery, holder.CanTouch = true, false, false, false
    holder.Transparency = 1
    holder.Size = V(0.2, 0.2, 0.2)
    holder.CFrame = CF(pos)
    holder.Parent = fx
    pcall(G.emitBurst, holder, { life = { 1.0, 2.0 }, speed = { 3, 9 }, spread = 80, drag = 2.5, acc = V(0, 1.5, 0), size = { 2.5 * s0, 7 * s0 },
      tr = 0.4, color = RGB(176, 162, 124), n = 8, dir = Enum.NormalId.Top, wind = true })
    if green then
      pcall(G.emitBurst, holder, { life = { 0.4, 0.8 }, speed = { 4, 10 }, spread = 85, drag = 3, size = { 1.2 * s0, 3 * s0 },
        tr = 0.5, color = RGB(120, 150, 90), n = 6, dir = Enum.NormalId.Top })
    end
  end
  -- 躺着的仙人掌沿地面的一点：离根 u 个树高（往 yaw 那边躺）
  local function lyingPoint(t, yaw, u, up)
    return V(t.x + math.sin(yaw) * t.h * u, t.y + (up or 1) * (t.s or 1), t.z + math.cos(yaw) * t.h * u)
  end
  -- 炸开：k 大小（机枪打爆的 0.6）；lyingYaw 躺着的被炸（碎块沿躺着的那一条撒）
  local function cactusBurst(t, yaw, k, lyingYaw)
    k = k or 1
    local s0 = t.s or 1
    local h = t.h or 20
    local c0 = V(t.x, t.y + h * 0.45, t.z)
    local push = V(math.sin(yaw), 0, math.cos(yaw))   -- 打过来的方向：碎块多往这边飞
    local n = math.clamp(math.floor((6 + h * 0.35) * (0.5 + 0.5 * k)), 5, 16)
    local fx = fxFolder("CactusBurst", 3.6)
    for _ = 1, n do
      local c
      if lyingYaw then c = lyingPoint(t, lyingYaw, 0.1 + math.random() * 0.8, 1 + math.random() * 1.5)
      else c = c0 + V((math.random() - 0.5) * 3, (math.random() - 0.3) * h * 0.7, (math.random() - 0.5) * 3) end
      local out = V(math.random() - 0.5, 0, math.random() - 0.5)
      if out.Magnitude < 1e-3 then out = push end
      -- 12-12：速度收了三成（原来最快往上 46 格 / 秒，像炸弹）
      local v = (out.Unit * (10 + math.random() * 18) + push * (6 + math.random() * 10) + V(0, 10 + math.random() * 20, 0)) * k
      chunk(fx, c, s0, v)
    end
    dustAt(fx, lyingYaw and lyingPoint(t, lyingYaw, 0.45, 1) or V(t.x, t.y + h * 0.3, t.z), s0, true)
    if G.sfx then G.sfx("treeFall", c0, { rmax = 500 }) end
    G.cactusBursts = (G.cactusBursts or 0) + 1   -- 测试用
  end
  -- 推倒的那一下：根上的断口崩出三四块（贴地、往倒的那边）、一小团土
  local function cactusSnap(t, yaw)
    local s0 = t.s or 1
    local push = V(math.sin(yaw), 0, math.cos(yaw))
    local fx = fxFolder("CactusSnap", 3.2)
    for _ = 1, 3 + math.random(0, 2) do
      local c = V(t.x, t.y + (0.6 + math.random() * 1.4) * s0, t.z) + V((math.random() - 0.5) * 2, 0, (math.random() - 0.5) * 2) * s0
      local side = V(-push.Z, 0, push.X) * ((math.random() - 0.5) * 6)
      chunk(fx, c, s0 * 0.7, push * (3 + math.random() * 5) + side + V(0, 3 + math.random() * 4, 0), 8)
    end
    dustAt(fx, V(t.x, t.y + 0.8, t.z), s0 * 0.8, false)
    G.cactusSnaps = (G.cactusSnaps or 0) + 1   -- 测试用
  end
  -- 压扁 / 碾碎：贴地往两边挤出来一把碎块，原地留一摊压扁的肉（贴着地的几片扁的，二十秒后淡掉）
  local function cactusCrush(t, yaw, lyingYaw)
    local s0 = t.s or 1
    local fx = fxFolder("CactusCrush", 22)
    local along = lyingYaw and V(math.sin(lyingYaw), 0, math.cos(lyingYaw)) or nil
    local function spot()
      if lyingYaw then return lyingPoint(t, lyingYaw, 0.1 + math.random() * 0.8, 0.8) end
      local a = math.random() * 6.283
      local r = math.random() * (t.r or 3) * 0.8
      return V(t.x + math.cos(a) * r, t.y + 0.8 * s0, t.z + math.sin(a) * r)
    end
    for _ = 1, 6 + math.random(0, 3) do
      local c = spot()
      local out
      if along then
        out = V(-along.Z, 0, along.X) * ((math.random() < 0.5) and -1 or 1)   -- 从躺着的那一条往两边挤
      else
        out = V(c.X - t.x, 0, c.Z - t.z)
        if out.Magnitude < 1e-3 then out = V(math.random() - 0.5, 0, math.random() - 0.5) end
      end
      chunk(fx, c, s0 * 0.8, out.Unit * (5 + math.random() * 7) + V(0, 3 + math.random() * 5, 0), 10)
    end
    -- 一摊压扁的肉：几片扁的贴地（不动、不挡东西），二十秒后淡掉
    for _ = 1, 4 do
      local c = spot()
      local p = Instance.new("Part")
      p.Size = V((1.4 + math.random() * 1.6) * s0, 0.18, (1.0 + math.random() * 1.2) * s0)
      p.Color = (math.random() < 0.4) and GREEN_PULP or GREEN_SKIN
      p.Material = Enum.Material.Grass
      p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
      p.CFrame = CF(c.X, t.y + 0.35, c.Z) * CFrame.Angles((math.random() - 0.5) * 0.3, math.random() * 6.283, (math.random() - 0.5) * 0.3)
      p.Parent = fx
      task.delay(18, function()
        pcall(function() game:GetService("TweenService"):Create(p, TweenInfo.new(3), { Transparency = 1 }):Play() end)
      end)
    end
    dustAt(fx, lyingYaw and lyingPoint(t, lyingYaw, 0.45, 0.8) or V(t.x, t.y + 0.8, t.z), s0, true)
    if G.sfx then G.sfx("cactusCrush", V(t.x, t.y + 2, t.z), { rmax = 300 }) end
    G.cactusCrushes = (G.cactusCrushes or 0) + 1   -- 测试用
  end
  local function isCactus(t) return type(t.k) == "string" and string.sub(t.k, 1, 6) == "cactus" end
  -- 特效出错不能连累倒树本身：包一层，第一次出错在输出里说一声
  local fxWarned = false
  local function fxTry(f, ...)
    local ok, err = pcall(f, ...)
    if not ok and not fxWarned then
      fxWarned = true
      warn("[仙人掌] 碎块特效出错（倒照样倒）：" .. tostring(err))
    end
  end
  -- 倒一棵 / 没一棵：g 空 = 推倒（树、大仙人掌），1 炸开、2 压扁 / 碾碎、3 小一号的炸开（只有仙人掌）；animate 播不播（后进来补的不播）
  local function fall(id, yaw, animate, g)
    local M = G.Map
    if M and (M.VERMILION or M.OWN_FLORA) then return end   -- 赤桥雪谷的树归 VermilionView.lua（倒树也是它画）；雾冠河谷的树是 codex 的零件
    local t = M and M.TREES and M.TREES[id]
    if not t then return end
    local dn = down[id]
    local cac = isCactus(t)
    if not cac then g = nil end
    if dn and (dn.gone or not g) then return end   -- 已经没了；或者已经躺着、这回只是再推一下
    if g then
      local lyingYaw = dn and dn.yaw or nil   -- 原来躺着：碎块沿躺着的那一条
      down[id] = { yaw = yaw, t0 = os.clock() - 10, gone = true }
      falling[id] = nil
      if animate then
        if g == 2 then fxTry(cactusCrush, t, yaw, lyingYaw)
        else fxTry(cactusBurst, t, yaw, (g == 3) and 0.6 or 1, lyingYaw) end
      end
      if t.inst then
        queueMove(t.inst, G.treeItemCF(t))
        workspace:BulkMoveTo(moveP, moveC, Enum.BulkMoveMode.FireCFrameChanged)
        table.clear(moveP)
        table.clear(moveC)
      end
      return
    end
    down[id] = { yaw = yaw, t0 = animate and os.clock() or (os.clock() - 10) }
    if animate then
      falling[id] = t
      if cac then fxTry(cactusSnap, t, yaw) end
      if G.sfx then G.sfx("treeFall", V(t.x, t.y + 4, t.z), { rmax = 700 }) end
    elseif t.inst then
      queueMove(t.inst, G.treeItemCF(t))
    end
  end
  -- 这一棵现在什么样：nil 立着、"down" 躺着（第二个返回值：倒下去多久了、往哪躺）、"gone" 没了
  function G.plantState(id)
    local dn = down[id]
    if not dn then return nil end
    if dn.gone then return "gone" end
    return "down", os.clock() - dn.t0, dn.yaw
  end
  G.treeFallT = FALL_T
  -- 自己的车撞上：本地先倒（大仙人掌推倒、矮的一丛压扁），再告诉服务器（服务器看车在不在旁边，认了就广播给所有人）；
  --   crush：开上了躺着的仙人掌（Drive.lua 看倒完了才调）
  function G.treeKnock(t, dir, why, crush)
    if not t then return end
    local dn = down[t.id]
    if dn and dn.gone then return end
    if crush then
      if not dn or not isCactus(t) then return end
      fall(t.id, dn.yaw, true, 2)
    else
      if dn then return end
      fall(t.id, math.atan2(dir.X, dir.Z), true, (t.k == "cactus3") and 2 or nil)
    end
    pcall(function() G.R.Act:FireServer("treeHit", t.id, dir.X, dir.Z, crush == true) end)
    local _ = why
  end
  function G.onTreeFx(e)
    if e.k == "treeReset" then
      table.clear(falling)
      local M = G.Map
      for id in pairs(down) do
        down[id] = nil
        local t = M and M.TREES and M.TREES[id]
        if t and t.inst then queueMove(t.inst, G.treeItemCF(t)) end
      end
    elseif type(e.id) == "number" and type(e.d) == "number" then
      fall(e.id, e.d, true, type(e.g) == "number" and e.g or nil)
    end
  end
  -- 后进来的、漏了消息的：按属性补上（直接倒着摆，不播动画）
  local function syncAttr()
    local str = workspace:GetAttribute("TreesDown")
    if type(str) ~= "string" then return end
    for item in string.gmatch(str, "[^,]+") do
      local id, deg, g = string.match(item, "^(%d+):(%-?%d+):?(%d*)$")
      local n = tonumber(id)
      g = tonumber(g)
      if n and (not down[n] or (g and not down[n].gone)) then fall(n, math.rad(tonumber(deg) or 0), false, g) end
    end
  end
  -- 12-12：属性和 fx 是同一帧写的，属性先到的话按属性直接摆成倒着的 / 没了的，fx 再到就当已经倒过了——倒下去的动画、碎块都没了
  --   （别人撞的、电脑车撞的仙人掌有时一下子就不见了）。属性变了等 1.5 秒再补（fx 先播），进来时那一次照旧马上摆
  local syncQueued = false
  workspace:GetAttributeChangedSignal("TreesDown"):Connect(function()
    if syncQueued then return end
    syncQueued = true
    task.delay(1.5, function()
      syncQueued = false
      pcall(syncAttr)
    end)
  end)
  task.defer(function() pcall(syncAttr) end)
  local function stepFalls()
    if next(falling) == nil then return end
    for id, t in pairs(falling) do
      local dn = down[id]
      if not dn then falling[id] = nil
      else
        if t.inst then queueMove(t.inst, G.treeItemCF(t)) end
        if os.clock() - dn.t0 > FALL_T + 0.5 then falling[id] = nil end
      end
    end
    if #moveP > 0 then
      workspace:BulkMoveTo(moveP, moveC, Enum.BulkMoveMode.FireCFrameChanged)
      table.clear(moveP)
      table.clear(moveC)
    end
  end
  G.treeDownList = function() return down end   -- 测试用

  ---------------------------------------------------------------- 远海
  -- 地形的海水只灌到 ±Map.R；再往外是跟着镜头走的一圈平面（11 × 11 块，每块 2048 格，镜头外一万格以上，盖过雾的尽头 8500）：飞到哪都看得到海一直铺到天边，
  --   不用在服务器上摆一大片（用户：海洋过于小了）。块按 2048 的格子对齐，地形海水那一片里的不摆（不和地形水面打架）
  local Map = G.Map
  -- 21 × 21 块：镜头外两万一千格（用户 11-22：视野改成无限远，大气放淡以后原来一万五千格的边看得出来；地形海水铺到 ±SEA_R 以后，这圈平面只在作战区边上才看得到）
  local OS, ON = 2048, (Map.FAR_N or 10)   -- 阿哈加尔 FAR_N = 14：镜头外三万格（客户端地形网格画到三万格，再往外是这圈平地 + 雾）
  local ocean = Instance.new("Folder")
  ocean.Name = "Ocean"
  ocean.Parent = workspace
  local tiles = {}
  for i = 1, (2 * ON + 1) ^ 2 do
    local p = Instance.new("Part")
    p.Name = "Sea"
    p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
    p.Size = V(OS, 1, OS)
    p.Material = Enum.Material.SmoothPlastic   -- 原来是半透明玻璃：要折射，铺满半个屏幕最费（用户：太卡了）；夜里不透明的看着一样
    p.Color = RGB(24, 84, 102)   -- 往地形海水的颜色靠（Terrain.WaterColor 30, 112, 136 透过深水看暗一些）
    p.Reflectance = 0.22
    p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
    p.CFrame = CF(0, -60000, 0)
    p.Parent = ocean
    tiles[i] = p
  end
  local seaKey = nil
  local shown, moveL, moveCF = {}, {}, {}
  -- 地形已经铺了的那片（这些格里的平面沉到底下，不和地形打架）：格子下标 [i0, i1] × [k0, k1]（含）
  local HI0, HI1, HK0, HK1, SEA_Y = 0, -1, 0, -1, -0.6
  local zoneNow = nil
  -- 镜头在哪块（Zones.lua，用户 11-26 晚「每个地图单独一个区块」）：战场照这张图的远处（海 / 沙 / 草地）；
  --   训练场是它自己的草地（顶面同训练场平地，开服先铺好的那片里沉下去）；大厅（主菜单、机库厂房、停机坪）一圈平地沉在三处场景的地面底下
  --   （不和场景的地面同高、抢深度：下面 lobby 那段）
  -- 换地图：海岛是海水（地形海水占了 [−RI, RI) 这些格：近海 ±R 深水 + 外面 ±SEA_R 一圈薄水，World.lua）；
  --   沙海（Map.DESERT）也没有海：地形一直写到 ±SEA_R（外面一圈平地），再往外这圈平面是沙地，顶面和平原一样高
  local function oceanStyle(zn)
    zoneNow = zn or "battle"
    local desert = Map.DESERT
    local far = Map.FAR   -- 钢城：一圈草地（MapCity 的 FAR：颜色、材质、高度）
    local RI = math.floor((Map.SEA_R or Map.R or 4096) / OS)
    HI0, HI1, HK0, HK1 = -RI, RI - 1, -RI, RI - 1
    local CL = Map.COLL   -- 阿哈加尔：体素只写坦克战场那一块（Map.COLL），平地只在那一块里沉下去
    if CL then
      HI0, HI1 = math.floor(CL.x0 / OS), math.ceil(CL.x1 / OS) - 1
      HK0, HK1 = math.floor(CL.z0 / OS), math.ceil(CL.z1 / OS) - 1
    end
    SEA_Y = (far and far.y) or (Map.DESERT and ((Map.PLAIN or 12) - 0.5) or -0.6)
    if zoneNow == "range" and Map.Range then
      local Rg = Map.Range
      far, desert = Rg.FAR, false
      SEA_Y = far.y
      local C0 = Rg.CORE
      HI0, HI1 = math.floor((Rg.X + C0.u0) / OS), math.floor((Rg.X + C0.u1) / OS) - 1
      HK0, HK1 = math.floor((Rg.Z + C0.w0) / OS), math.floor((Rg.Z + C0.w1) / OS) - 1
    elseif zoneNow == "lobby" then
      far, desert = { color = RGB(70, 82, 54), mat = "Grass" }, false
      -- 大厅三处场景（Zones.HANGAR 厂房 / HANGAR_AIR 停机坪 / MENU 主菜单）的地面现在都在 900 格高；这圈平地沉到最低那处底下 15 格（顶面 885）。
      --   原来 899.5（块厚 1，顶面正好 900）：和厂房水泥地、停机坪、主菜单地面的顶面重合，整片地面抢深度、一闪一闪
      --   （用户 11-27「开始游戏的那个仓库有些频闪」），还把厂房的检修地沟口盖住了。885 在地沟底板（底 892）、
      --   停机坪外圈那块地（底 897.9）底下；停机坪远处那道山（底 880）照旧插在地里。
      --   三处取最低的（频闪审查 3）：以后哪处挪了高度，这圈平地跟着沉在它底下（tools/mock/hangarzfight.lua ④、range.lua ⑥ 查）
      local Zn = Map.Zones
      local ly = nil
      for _, k in ipairs({ "HANGAR", "HANGAR_AIR", "MENU" }) do
        local cf = Zn and Zn[k]
        if cf then ly = math.min(ly or math.huge, cf.Position.Y) end
      end
      SEA_Y = (ly or 900) - 15.5
      HI0, HI1, HK0, HK1 = 0, -1, 0, -1
    end
    local sand = (Map.DESERT and Map.COLORS and Map.COLORS.Sand) or RGB(176, 142, 100)
    for _, p in ipairs(tiles) do
      if far then
        p.Color, p.Material, p.Reflectance, p.Name = far.color, Enum.Material[far.mat] or Enum.Material.Grass, 0, "FarLand"
      else
        p.Color = desert and sand or (Map.SEA_FAR_COLOR or RGB(24, 84, 102))   -- 海（图上给了 SEA_FAR_COLOR 就用它；雪山 11-29 起是雪原，走上面 Map.FAR）
        p.Material = desert and Enum.Material.Sand or Enum.Material.SmoothPlastic
        p.Reflectance = desert and 0 or 0.22
        p.Name = desert and "FarSand" or "Sea"
      end
    end
    seaKey = nil
  end
  oceanStyle()
  local function stepOcean()
    local c = cam.CFrame.Position
    local zn = Map.Zones and Map.Zones.of(c.X, c.Z) or "battle"
    if zn ~= zoneNow then oceanStyle(zn) end
    -- 远处地形（Client/HoggarFar.lua）在画的时候（阿哈加尔战场、训练场）：这一圈（2048 格一块、跟着镜头铺 ±3 万格）整个压在它底下，
    --   从来看不见，却是八百多块半个屏幕大的平板（12-02 卡顿排查）——全挪到底下不画；大厅那圈（厂房外的地面）照旧
    if zoneNow ~= "lobby" and G.hoggarFarCovers and G.hoggarFarCovers() then
      if seaKey ~= "parked" then
        seaKey = "parked"
        for n, t in ipairs(tiles) do
          moveL[n] = t
          moveCF[n] = CF(0, -60000, 0)
          shown[n] = false
        end
        workspace:BulkMoveTo(moveL, moveCF, Enum.BulkMoveMode.FireCFrameChanged)
      end
      return
    end
    local gx, gz = math.floor(c.X / OS), math.floor(c.Z / OS)
    local key = gx * 65536 + gz
    if key == seaKey then return end
    seaKey = key
    -- 一直挂在 Ocean 下面，一次 BulkMoveTo 挪完（原来过一块就把几百块零件摘下、挂上，开飞机每过两千格画面顿一下）；
    --   落在地形海水那片里的沉到底下（不和地形水面打架）
    local n = 0
    for i = gx - ON, gx + ON do
      for k = gz - ON, gz + ON do
        n += 1
        local inT = i >= HI0 and i <= HI1 and k >= HK0 and k <= HK1
        moveL[n] = tiles[n]
        moveCF[n] = CF((i + 0.5) * OS, inT and -60000 or SEA_Y, (k + 0.5) * OS)
        shown[n] = not inT
      end
    end
    workspace:BulkMoveTo(moveL, moveCF, Enum.BulkMoveMode.FireCFrameChanged)
  end
  G.oceanTiles = function()
    local n = 0
    for i = 1, #tiles do if shown[i] then n += 1 end end
    return n
  end

  -- 换地图：石头全收回重算（Flora 按新地图的高度、坡度、路摆），远处那圈换成海或沙
  local function resetCells()
    for key, c in pairs(cells) do
      for _, layer in ipairs(LAYERS) do
        for _, it in ipairs(c[layer] or {}) do if it.inst then give(it.inst) it.inst = nil end end
      end
      cells[key] = nil
    end
    if #moveP > 0 then
      workspace:BulkMoveTo(moveP, moveC, Enum.BulkMoveMode.FireCFrameChanged)
      table.clear(moveP)
      table.clear(moveC)
    end
    lastPos = nil
  end
  if G.onMap then
    G.onMap(function()
      if Flora.reset then Flora.reset() end
      farReset()
      resetCells()
      layersFor()
      maxR = 0
      for _, l in ipairs(LAYERS) do maxR = math.max(maxR, LAYER_R[l] or 0) end
      oceanStyle(zoneNow)
    end)
  end

  -- 每帧：镜头挪了 10 格以上、或者过了 0.3 秒，更新一次（每次最多 4 毫秒算格子、400 处换模型）
  local prevCp = nil
  function G.stepScenery(dt)
    do   -- 镜头的位置不是正常的数（NaN、无穷大）：这一帧不动（格子号算出来也是非数，往表里一存就报错）
      local c0 = cam.CFrame.Position
      local cs = c0.X + c0.Y + c0.Z
      if cs - cs ~= 0 then return end
    end
    stepOcean()
    stepFalls()
    local pk = G.perfK or 1
    if math.abs(pk - curK) > 0.01 then applyK(pk) end
    timer += dt
    local cp = cam.CFrame.Position
    if prevCp and (dt or 0) > 1e-4 then
      local v = (cp - prevCp) / dt
      if v.Magnitude > 4000 then v = V(0, 0, 0) end   -- 镜头一下跳过去（出生、换载具、试驾）：不算速度
      camVel = camVel:Lerp(v, math.min(1, dt * 3))
    end
    prevCp = cp
    farStep(dt or 0)
    if (lastPos and (cp - lastPos).Magnitude < 10 and timer < 0.3) then return end
    if timer < 0.08 then return end
    timer = 0
    lastPos = cp
    update(4)
  end
  local _ = Players
end

return Scenery

-- 全面大战场（客户端）——沙丘地块的光滑网格（用户 12-01：Sketchfab 上 Rostenbach 的「Dune - Arrakis (WIP)」，CC BY 4.0——
--   「你就把这个地形当成8x8平方公里 然后 复制套用得了」）
--   地形函数（HoggarTerrain）在坦克交战区外面一圈以外整片是沙丘地块一块接一块平铺（DuneTile.lua）。在 Studio 里「导入 3D」导入过
--   models/terrain/dune_arrakis.glb（同一份高度切出来的 11 × 11 块网格，每块 2048 格见方；细 24 × 24 格、粗 8 × 8 格两档）的话，
--   这里按镜头在哪把网格一块块摆出来：镜头周围 ±5 块（一万格）摆细的，再往外到 ±30 块（六万格，距离雾已经七成）摆粗的——
--   光滑的面、引擎自己的沙子材质和阴影，不再是一片片平的三角面。没导入：这个模块什么都不做，照旧由 HoggarFar 用零件拼同一张面。
--   · 网格是普通的 MeshPart（每块不超过 2048 格）：不靠放大，不会被新版 Studio 按包围盒裁掉
--   · 导入时的朝向、比例不用管：GLB 里带了四个小方块（原点、+X、+Y、+Z 各 1000 格处），这里照它们算出每块该怎么转、多大；
--     Roblox 导入时把每块网格各自掉个头（ImportTurn.lua，别的导入模型都是这么补的），这里一样补回半圈
--   · 只摆整格都在「纯沙丘」那一片里的（离战场中心 12288 格以外）；里面过渡的那一圈、坦克战场还是体素 / HoggarFar
--   · 不挡人、不挡射线、不碰撞：飞机撞地照地形函数（同一张面）
--   G.duneTiles：{ on, covers(x0, z0, x1, z1) }——HoggarFar 看它：这一格归网格画的就不拼
local DuneTiles = {}

function DuneTiles.init(G)
  local RS = game:GetService("ReplicatedStorage")
  local RunService = game:GetService("RunService")
  local Map = G.Map
  local V, CF = Vector3.new, CFrame.new
  local floor, abs, max, min = math.floor, math.abs, math.max, math.min
  local META = require(RS:WaitForChild("ImportedDune"))
  local TURN = require(RS:WaitForChild("ImportTurn")).TURN   -- 导入的每块网格被 Roblox 在自己的坐标里转了半圈（ImportTurn.lua）：摆的时候转回来
  local PS, PN = META.PS, META.PN
  local R_HI, R_LO = 5, 30          -- 细的 / 粗的铺到镜头外几块
  local PER_FRAME = 70              -- 一帧最多摆几块

  local state = { on = false, cells = {}, n = 0, why = "没导入" }
  G.duneTiles = state
  function state.covers() return false end

  -- 导入进来的零件（Imports.lua 收进 ReplicatedStorage.Imported.Terrain.dune）
  local function scan()
    local imp = RS:FindFirstChild("Imported")
    local f = imp and imp:FindFirstChild("Terrain")
    local d = f and f:FindFirstChild("dune")
    if not d then return nil, "没导入" end
    local O, X, Y, Z = d:FindFirstChild("T_dune__AxisO"), d:FindFirstChild("T_dune__AxisX"), d:FindFirstChild("T_dune__AxisY"), d:FindFirstChild("T_dune__AxisZ")
    if not (O and X and Y and Z) then return nil, "少了记朝向的小方块（T_dune__AxisO / X / Y / Z）" end
    local ex, ey, ez = X.Position - O.Position, Y.Position - O.Position, Z.Position - O.Position
    if ex.Magnitude < 1e-3 or ey.Magnitude < 1e-3 or ez.Magnitude < 1e-3 then return nil, "记朝向的小方块叠在一起了" end
    ex, ey, ez = ex.Unit, ey.Unit, ez.Unit
    if abs(ex:Dot(ey)) > 0.05 or abs(ex:Dot(ez)) > 0.05 or ex:Cross(ey):Dot(ez) < 0.9 then return nil, "导入时被镜像 / 拉歪了" end
    local Minv = CFrame.fromMatrix(V(0, 0, 0), ex, ey, ez):Inverse()   -- 导入以后的世界 → 模型自己的轴
    local sets = { HI = {}, LO = {} }
    local miss = 0
    for name, tag in pairs({ HI = "H", LO = "L" }) do
      for pi = 0, PN - 1 do
        for pk = 0, PN - 1 do
          local p = d:FindFirstChild("T_dune__" .. tag .. "_" .. pi .. "_" .. pk)
          local m = META[name][pi * PN + pk]
          if p and p:IsA("BasePart") and m then
            local rot = p.CFrame.Rotation
            local Q = Minv * rot                      -- 这样转，零件里的网格就回到「模型的 X / Y / Z = 世界的 X / Y / Z」
            local A = rot:Inverse() * Minv:Inverse()  -- 模型的轴在零件自己的坐标里朝哪（导入只会整 90° 地换轴）
            local ax, ay, az = A.XVector, A.YVector, A.ZVector
            local size = V(abs(ax.X) * PS + abs(ay.X) * m[2] + abs(az.X) * PS, abs(ax.Y) * PS + abs(ay.Y) * m[2] + abs(az.Y) * PS,
              abs(ax.Z) * PS + abs(ay.Z) * m[2] + abs(az.Z) * PS)
            sets[name][pi * PN + pk] = { part = p, rot = Q * TURN, size = size, cy = m[1], pool = {} }
          else
            miss += 1
          end
        end
      end
    end
    if miss > 0 then return nil, "少了 " .. miss .. " 块（重新导入一遍 models/terrain/dune_arrakis.glb）" end
    return sets
  end
  local sets, why = scan()
  state.why = why or "好了"
  if not sets then
    if why ~= "没导入" then warn("[全面大战场] 沙丘地块的网格用不了：" .. tostring(why) .. "——照旧用零件拼") end
    return
  end

  local folder = Instance.new("Folder")
  folder.Name = "DuneTiles"
  folder.Parent = workspace
  local SANDC = Color3.fromRGB(255, 205, 120)   -- 顶点色是相对的深浅（最亮 1 / 1.07）：零件颜色 = 沙子的颜色 × 1.07
  local function HT() return Map.HT end
  local function pure(i, k)   -- 这一格（2048 见方）整格都在纯沙丘那一片里
    local T = HT()
    if not (T and T.DUNE1) or Map.NAME ~= "hoggar" then return false end
    local e = T.DUNE1
    return i * PS >= e or (i + 1) * PS <= -e or k * PS >= e or (k + 1) * PS <= -e
  end
  local function ck(i, k) return (i + 4096) * 8192 + (k + 4096) end
  local cells = state.cells   -- [ck] = { i, k, set, rec, part }
  local center = nil          -- 现在铺的中心（格子号）
  local queue = {}
  local hidden = true

  local function drop(c)
    if c.part then
      table.insert(c.rec.pool, c.part)
      c.part.Parent = nil
      c.part = nil
      state.n -= 1
    end
  end
  local function place(c)
    local rec = c.rec
    local p = table.remove(rec.pool)
    if not p then
      p = rec.part:Clone()
      p.Name = "Dune"
      p.Anchored = true
      p.CanCollide, p.CanQuery, p.CanTouch = false, false, false
      p.Material = Enum.Material.Sand
      p.Color = SANDC
      pcall(function() p.Locked = true end)
    end
    local base = (HT() and HT().DUNE_BASE) or 12
    p.Size = rec.size
    p.CastShadow = c.set == "HI"
    p.CFrame = CF((c.i + 0.5) * PS, base + rec.cy, (c.k + 0.5) * PS) * rec.rot
    p.Parent = folder
    c.part = p
    state.n += 1
  end
  -- 镜头换了一格：该有哪些块、各用哪一档；多的收、少的排上（近的先）
  local function plan(ci, ck0)
    center = { ci, ck0 }
    state.center = center
    local want = {}
    for i = ci - R_LO, ci + R_LO do
      for k = ck0 - R_LO, ck0 + R_LO do
        if pure(i, k) then
          want[ck(i, k)] = (max(abs(i - ci), abs(k - ck0)) <= R_HI) and "HI" or "LO"
        end
      end
    end
    table.clear(queue)
    for key, c in pairs(cells) do
      local w = want[key]
      if w == nil then
        drop(c)
        cells[key] = nil
      else
        if w ~= c.set then   -- 换档：新的摆上再收旧的（work 里）
          c.next = w
          queue[#queue + 1] = c
        elseif not c.part then
          queue[#queue + 1] = c
        end
        want[key] = nil
      end
    end
    for key, w in pairs(want) do
      local i, k = key // 8192 - 4096, key % 8192 - 4096
      local c = { i = i, k = k, set = w, rec = sets[w][(i % PN) * PN + (k % PN)] }
      cells[key] = c
      queue[#queue + 1] = c
    end
    for _, c in ipairs(queue) do c.pri = max(abs(c.i - ci), abs(c.k - ck0)) end
    table.sort(queue, function(a, b) return a.pri > b.pri end)   -- 从尾巴拿：近的在后面
  end
  local function clear()
    for key, c in pairs(cells) do
      drop(c)
      cells[key] = nil
    end
    table.clear(queue)
    center = nil
    state.center = nil
  end
  function state.covers(x0, z0, x1, z1)
    if not center or hidden then return false end
    local i0, i1 = floor(x0 / PS + 1e-6), floor((x1 - 1e-3) / PS)
    local k0, k1 = floor(z0 / PS + 1e-6), floor((z1 - 1e-3) / PS)
    for i = i0, i1 do
      for k = k0, k1 do
        if not pure(i, k) or max(abs(i - center[1]), abs(k - center[2])) > R_LO then return false end
      end
    end
    return true
  end
  state.on = true
  state.sets = sets

  local acc = 0
  RunService.Heartbeat:Connect((G.perfWrap or function(_, f) return f end)("duneTiles", function(dt)
    acc += dt
    local cam = workspace.CurrentCamera
    if not cam then return end
    if acc >= 0.2 then
      acc = 0
      local p = cam.CFrame.Position
      local zn = Map.Zones and Map.Zones.of(p.X, p.Z) or "battle"
      local show = zn == "battle" and Map.NAME == "hoggar"
      if show ~= not hidden then
        hidden = not show
        folder.Parent = show and workspace or nil
        if not show then clear() end
      end
      if show then
        local ci, ck0 = floor(p.X / PS), floor(p.Z / PS)
        if not center or center[1] ~= ci or center[2] ~= ck0 then plan(ci, ck0) end
      end
    end
    local n = 0
    while #queue > 0 and n < PER_FRAME do
      local c = table.remove(queue)
      if cells[ck(c.i, c.k)] == c then
        if c.next then
          drop(c)
          c.set, c.next = c.next, nil
          c.rec = sets[c.set][(c.i % PN) * PN + (c.k % PN)]
        end
        if not c.part then place(c) end
        n += 1
      end
    end
    state.queue = #queue
  end))
  if G.onMap then G.onMap(function() clear() end) end
  print("[全面大战场] 沙丘地块的网格导入了：远处的沙丘用光滑网格画（细 121 块、粗 121 块）")
end

return DuneTiles

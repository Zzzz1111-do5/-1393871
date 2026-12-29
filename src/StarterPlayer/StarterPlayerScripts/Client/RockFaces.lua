--!native
--!optimize 2
-- 没有导入岩石模型时，给附近的简化岩石加上砂岩棱面。只画本地外观，整块准备好后才替换。
-- 每块 7 段 ×（两层侧壁各四个楔形 + 顶盖两个），按大小和距离挑选，至多 14 块，移出范围后复用。
local RockFaces = {}
local tri = require(script.Parent:WaitForChild("TrianglePair"))
local V, max, min = Vector3.new, math.max, math.min
local SIDES = 7

-- 每个编号固定一套轮廓。底圈埋进斜坡，腰部突出，顶部向一侧收窄，岩柱比矮石收得更多。
local function build(slot, q, color)
  local r, h = max(4, q.r), max(3, q.h)
  local tall = h > r * 1.3 + 2
  local function noise(s)
    local n = math.sin(q.id * 78.233 + s * 12.9898) * 43758.5453
    return n - math.floor(n)
  end
  local origin = V(q.x, q.gy, q.z)
  local tilt = V(noise(1) - 0.5, 0, noise(2) - 0.5) * (r * 0.47)
  local crown = origin + tilt + V(0, h, 0)
  local slab = q.k == "slab" or q.k == "butte" or q.k == "column"
  local rake = 0.08 + noise(4) * 0.17
  local lean = 2 * math.pi * noise(5)
  local foot, waist, rim = {}, {}, {}
  local topR = (tall and 0.4 or (slab and 0.61 or 0.34)) + 0.17 * noise(3)
  for i = 1, SIDES do
    local a = q.yaw + (i + (noise(10 + i) - 0.5) * 0.42) * math.pi * 2 / SIDES
    local d = V(math.cos(a), 0, math.sin(a)) * r
    -- 同一面顺着岩层倾斜，一边形成陡壁，另一边形成风化缓坡。方山和矮崖留出较平的顶。
    local slope = math.cos(a - lean) * rake
    local belt = 0.2 + 0.3 * noise(40 + i) + slope
    local lip = (slab and 0.91 or 0.77) + (noise(60 + i) - 0.5) * 0.21 + slope * (slab and 0.25 or 0.82)
    foot[i] = origin + d * (1.01 + 0.21 * noise(20 + i)) - V(0, r * 0.62, 0)
    waist[i] = origin + d * (0.83 + 0.28 * noise(30 + i)) + V(0, min(h, r) * belt, 0)
    rim[i] = crown + d * (topR + 0.18 * noise(50 + i)) - V(0, h * max(0.015, 1 - lip), 0)
  end
  local count = 0
  local function wedge(cf, height, length, tint)
    count += 1
    local p = slot.parts[count]
    if not p then
      p = Instance.new("WedgePart")
      p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
      p.Material = Enum.Material.Sandstone
      p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
      p.Parent = slot.folder
      slot.parts[count] = p
    end
    p.Size, p.CFrame, p.Color = V(0.05, max(0.05, height), max(0.05, length)), cf, tint
  end
  local function face(a, b, c, tint)
    local first, height, len1, second, len2 = tri(a, b, c, 0)
    if not first then return end
    wedge(first, height, len1, tint)
    wedge(second, height, len2, tint)
  end
  local base = color:Lerp(Color3.fromRGB(93, 69, 56), 0.14)
  local sun = color:Lerp(Color3.fromRGB(223, 180, 133), 0.16)
  for i = 1, SIDES do
    local j = (i % SIDES) + 1
    local wall = base:Lerp(sun, 0.38 + 0.44 * noise(70 + i))
    face(foot[i], foot[j], waist[i], base)
    face(waist[i], waist[j], foot[j], base:Lerp(wall, 0.42))
    face(waist[i], waist[j], rim[j], wall)
    face(waist[i], rim[i], rim[j], wall)
    face(rim[i], rim[j], crown, sun)
  end
  return count == SIDES * 10
end

local function limit(G)
  local k = G.perfK or 1
  if k < 0.7 then return 0 end
  if G.mobile and (not G.gfx or G.gfx == "auto") then return 3 end
  if k < 1 then return 5 end
  return k >= 1.15 and 14 or 10
end

local function sourceFolder()
  local map = workspace:FindFirstChild("Map")
  local scene = map and map:FindFirstChild("Scenery")
  local region = scene and scene:FindFirstChild("Hoggar")
  return region and region:FindFirstChild("Rocks")
end

function RockFaces.init(G)
  local Map = G.Map
  local active, free, queue = {}, {}, {}
  local state = { n = 0, pool = 0, limit = 0 }
  G.rockFaces = state
  local function release(p)
    local slot = active[p]
    if slot.cap then slot.cap.LocalTransparencyModifier = 0 end
    p.LocalTransparencyModifier = 0
    slot.cap, slot.folder.Parent = nil, nil
    active[p] = nil
    free[#free + 1] = slot
    state.n -= 1
  end
  local function clear()
    for p in pairs(active) do release(p) end
    table.clear(queue)
  end
  local function visible(p) return (p.LocalTransparencyModifier or 0) == 0 and p.Transparency < 1 end   -- 写进地形的石头（圆球只当碰撞体）不管
  local function scan(pos, folder, cap)
    table.clear(queue)
    for _, p in ipairs(folder:GetChildren()) do
      local id = p:GetAttribute("RockIndex")
      local q = id and Map.ROCKS[id]
      if q then
        local delta = V(q.x, q.gy + q.h * 0.45, q.z) - pos
        local score = max(q.r, q.h * 0.5) / max(1, delta.Magnitude)
        -- 给上一轮选中的岩石留出余量，镜头在交界来回移动时保持同一块。
        if active[p] then score *= 1.22 end
        if score >= 0.022 then
          local top = folder:FindFirstChild(p.Name .. "b")
          if active[p] or (visible(p) and (not top or visible(top))) then
            queue[#queue + 1] = { p = p, q = q, score = score, top = top }
          end
        end
      end
    end
    table.sort(queue, function(a, b) return a.score > b.score end)
    local keep = {}
    for i = 1, min(cap, #queue) do
      local e = queue[i]
      if active[e.p] and active[e.p].cap == e.top then keep[e.p] = true end
    end
    for p in pairs(active) do if not keep[p] then release(p) end end
    for i = #queue, 1, -1 do
      if i > cap or keep[queue[i].p] then table.remove(queue, i) end
    end
  end
  local elapsed = 1
  local function step(dt)
    elapsed += dt
    if elapsed >= 0.3 then
      elapsed = 0
      local cam = workspace.CurrentCamera
      local pos = cam and cam.CFrame.Position
      local cap = limit(G)
      state.limit = cap
      local show = cap > 0 and pos and Map.NAME == "hoggar" and Map.ROCKS and pos.Magnitude < math.huge
        and (not Map.Zones or Map.Zones.of(pos.X, pos.Z) == "battle")
        and (workspace:GetAttribute("HoggarMissingRocks") or "") ~= ""
      local folder = show and sourceFolder()
      if not folder then clear() return end
      scan(pos, folder, cap)
    end
    -- 每帧至多做一整块。服务器物体流出、换图或关闭细节时恢复原状，流式淡入期间不接管。
    if #queue == 0 or state.n >= state.limit then return end
    local e = table.remove(queue, 1)
    if not e.p.Parent or e.p.Parent ~= sourceFolder() or not visible(e.p) then return end
    if e.top and (not e.top.Parent or not visible(e.top)) then return end
    local slot = table.remove(free)
    if not slot then
      slot = { folder = Instance.new("Folder"), parts = {} }
      state.pool += 1
    end
    if not build(slot, e.q, e.p.Color) then
      free[#free + 1] = slot
      return
    end
    slot.folder.Name = "RockFaces_" .. e.q.id
    slot.folder.Parent = workspace
    slot.cap = e.top
    active[e.p] = slot
    state.n += 1
    e.p.LocalTransparencyModifier = 1
    if e.top then e.top.LocalTransparencyModifier = 1 end
  end
  if G.onMap then G.onMap(clear) end
  return step
end

return RockFaces

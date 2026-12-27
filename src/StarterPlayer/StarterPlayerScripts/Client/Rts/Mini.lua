--!optimize 2
-- 建国（客户端）——小地图（右栏最上面）：64 × 64 格的地形底色（水、陡坡、林地、矿、路、城镇，压暗的卫星图颜色），
--   没去过的地方压黑；自己绿、盟友浅绿、敌人红、中立灰的点和建筑方块；镜头看到的那一块地面画成一个四边形；
--   左键点 / 拖：镜头过去；右键：选着的单位走过去；提示的地方闪一圈
local Mini = {}

function Mini.init(C)
  local UIS = game:GetService("UserInputService")
  local D, RM = C.D, C.RM
  local T = C.Theme.C
  local U2, RGB = UDim2.new, Color3.fromRGB
  local floor, max, atan2, deg = math.floor, math.max, math.atan2, math.deg
  local cam = workspace.CurrentCamera
  local GN = 64
  local HALF, MAP = D.HALF, D.MAP

  local holder
  local cells = {}
  local base = {}
  local explored = {}
  local dots, dotN = {}, 0
  local lines = {}
  local function ensure()
    if holder then return true end
    holder = C.miniHolder
    if not holder then return false end
    holder.ClipsDescendants = true
    holder.Active = true
    return true
  end

  local function toUV(x, z) return (x + HALF) / MAP, (z + HALF) / MAP end
  local function fromUV(u, v) return u * MAP - HALF, v * MAP - HALF end

  -- 地形底色
  local function paint(map)
    if not ensure() then return end
    for _, f in pairs(cells) do f:Destroy() end
    table.clear(cells)
    table.clear(base)
    table.clear(explored)
    local N = D.N
    local step = N / GN
    for gj = 0, GN - 1 do
      for gi = 0, GN - 1 do
        -- 这一块里最「显眼」的东西定颜色：水 > 矿 > 林 > 陡坡 > 路 > 地面（按高低调亮）
        local water, ore, tree, cliff, road, hs, n = 0, 0, 0, 0, 0, 0, 0
        for dj = 0, step - 1, 1 do
          for di = 0, step - 1, 1 do
            local i, j = floor(gi * step + di), floor(gj * step + dj)
            local k = map.idx(i, j)
            local kd = map.kind[k]
            if kd == 1 then water += 1 elseif kd == 2 then cliff += 1 elseif kd == 3 then tree += 1 end
            if map.oreMax[k] > 0 then ore += 1 end
            if map.road[k] then road += 1 end
            hs += map.cellH[k]
            n += 1
          end
        end
        local h = hs / n
        local col
        if water > n * 0.4 then col = RGB(46, 74, 70)
        elseif ore > n * 0.3 then col = RGB(170, 138, 72)
        elseif tree > n * 0.35 then col = RGB(58, 74, 48)
        elseif cliff > n * 0.3 then col = RGB(104, 100, 94)
        elseif road > n * 0.3 then col = RGB(84, 84, 86)
        else
          local x, z = fromUV((gi + 0.5) / GN, (gj + 0.5) / GN)
          if RM.sdRect(x, z, RM.TOWN_HX, RM.TOWN_HZ, 30) < 0 then col = RGB(128, 124, 118)
          else col = RGB(96, 104, 66):Lerp(RGB(150, 140, 110), math.clamp((h - 20) / 26, 0, 1)) end
        end
        local f = Instance.new("Frame")
        f.BorderSizePixel = 0
        f.Size = U2(1 / GN, 1, 1 / GN, 1)
        f.Position = U2(gi / GN, 0, gj / GN, 0)
        f.BackgroundColor3 = col:Lerp(RGB(0, 0, 0), 0.78)
        f.Parent = holder
        local k = gj * GN + gi + 1
        cells[k], base[k] = f, col
      end
    end
  end
  C.on("worldReady", function(map) paint(map) end)

  -- 看过的地方（自己和盟友的单位、建筑周围）
  local function reveal(x, z, r)
    local u, v = toUV(x, z)
    local ci, cj = floor(u * GN), floor(v * GN)
    local rr = math.ceil(r / (MAP / GN))
    for dj = -rr, rr do
      for di = -rr, rr do
        if di * di + dj * dj <= rr * rr + rr then
          local i, j = ci + di, cj + dj
          if i >= 0 and j >= 0 and i < GN and j < GN then
            local k = j * GN + i + 1
            if not explored[k] and cells[k] then
              explored[k] = true
              cells[k].BackgroundColor3 = base[k]
            end
          end
        end
      end
    end
  end

  -- 点、方块
  local function dot(i)
    local d = dots[i]
    if d then return d end
    d = Instance.new("Frame")
    d.BorderSizePixel = 0
    d.ZIndex = 3
    d.Parent = holder
    dots[i] = d
    return d
  end
  local function lineAt(i)
    local l = lines[i]
    if l then return l end
    l = Instance.new("Frame")
    l.BorderSizePixel = 0
    l.BackgroundColor3 = RGB(255, 255, 255)
    l.BackgroundTransparency = 0.35
    l.AnchorPoint = Vector2.new(0.5, 0.5)
    l.ZIndex = 4
    l.Parent = holder
    lines[i] = l
    return l
  end
  local function colOf(nid)
    local r = C.rel(nid)
    if r == "self" then return T.GOOD elseif r == "ally" then return T.GOOD:Lerp(RGB(255, 255, 255), 0.35)
    elseif r == "enemy" then return T.BAD end
    return T.NEUTRAL
  end

  -- 闪一圈
  function C.ping(x, z, col)
    if not ensure() then return end
    local u, v = toUV(x, z)
    local f = Instance.new("Frame")
    f.BackgroundTransparency = 1
    f.AnchorPoint = Vector2.new(0.5, 0.5)
    f.Position = U2(u, 0, v, 0)
    f.Size = U2(0, 8, 0, 8)
    f.ZIndex = 5
    f.Parent = holder
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(1, 0)
    c.Parent = f
    local s = Instance.new("UIStroke")
    s.Color = col or T.BAD
    s.Thickness = 1.5
    s.Parent = f
    local TS = game:GetService("TweenService")
    TS:Create(f, TweenInfo.new(1.2, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Size = U2(0, 44, 0, 44) }):Play()
    TS:Create(s, TweenInfo.new(1.2), { Transparency = 1 }):Play()
    game:GetService("Debris"):AddItem(f, 1.3)
  end

  -- 点小地图
  local dragging = false
  local function mapPoint(pos)
    local ap, as = holder.AbsolutePosition, holder.AbsoluteSize
    local u = (pos.X - ap.X) / as.X
    local v = (pos.Y - ap.Y) / as.Y
    if u < 0 or v < 0 or u > 1 or v > 1 then return nil end
    return fromUV(u, v)
  end
  local function hook()
    if not ensure() or holder:GetAttribute("Hooked") then return end
    holder:SetAttribute("Hooked", true)
    holder.InputBegan:Connect(function(io)
      if io.UserInputType == Enum.UserInputType.MouseButton1 then
        local x, z = mapPoint(Vector2.new(io.Position.X, io.Position.Y + game:GetService("GuiService"):GetGuiInset().Y * 0))
        if x then dragging = true C.camTo(x, z) end
      elseif io.UserInputType == Enum.UserInputType.MouseButton2 then
        local x, z = mapPoint(Vector2.new(io.Position.X, io.Position.Y))
        if x and C.myUnitIds then
          local ids = C.myUnitIds()
          if #ids > 0 then C.cmd("move", ids, x, z, false) C.ping(x, z, T.GOOD) end
        end
      end
    end)
    holder.InputChanged:Connect(function(io)
      if dragging and io.UserInputType == Enum.UserInputType.MouseMovement then
        local x, z = mapPoint(Vector2.new(io.Position.X, io.Position.Y))
        if x then C.camTo(x, z) end
      end
    end)
    UIS.InputEnded:Connect(function(io)
      if io.UserInputType == Enum.UserInputType.MouseButton1 then dragging = false end
    end)
  end

  local acc, revAcc = 0, 0
  C.step("mini", 75, function(dt)
    if not (C.phase == "play" or C.phase == "over") or not C.worldReady or C.scene ~= "match" then return end
    if not ensure() then return end
    hook()
    acc += dt
    revAcc += dt
    if revAcc >= 0.5 then
      revAcc = 0
      -- 侦察卫星过顶：整张图都看过了
      if C.meState and C.meState.sat then reveal(0, 0, MAP) end
      for _, v in pairs(C.units) do
        local r = C.rel(v.owner)
        if (r == "self" or r == "ally") and v.cur then reveal(v.cur.p.X, v.cur.p.Z, v.def.sight) end
      end
      for _, b in pairs(C.blds) do
        local r = C.rel(b.owner)
        if (r == "self" or r == "ally") and b.x then reveal(b.x, b.z, max(30, b.def.sight)) end
      end
    end
    if acc < 0.15 then return end
    acc = 0
    dotN = 0
    -- 建筑
    for _, b in pairs(C.blds) do
      if b.x and b.key ~= "civ" then
        local u, v = toUV(b.x, b.z)
        local k = floor(v * GN) * GN + floor(u * GN) + 1
        if explored[k] or C.rel(b.owner) == "self" then
          dotN += 1
          local d = dot(dotN)
          d.Visible = true
          local w = max(3, b.w * 8 / MAP * holder.AbsoluteSize.X)
          d.Size = U2(0, w, 0, max(3, b.d * 8 / MAP * holder.AbsoluteSize.Y))
          d.AnchorPoint = Vector2.new(0.5, 0.5)
          d.Position = U2(u, 0, v, 0)
          d.BackgroundColor3 = colOf(b.owner)
          d.BackgroundTransparency = 0.05
        end
      end
    end
    -- 单位
    for _, un in pairs(C.units) do
      if un.cur then
        local u, v = toUV(un.cur.p.X, un.cur.p.Z)
        dotN += 1
        local d = dot(dotN)
        d.Visible = true
        local s = (un.def.armor == "inf") and 2 or 3
        d.Size = U2(0, s, 0, s)
        d.AnchorPoint = Vector2.new(0.5, 0.5)
        d.Position = U2(u, 0, v, 0)
        d.BackgroundColor3 = colOf(un.owner)
        d.BackgroundTransparency = 0
      end
    end
    for i = dotN + 1, #dots do dots[i].Visible = false end
    -- 镜头看到的那一块：屏幕四个角打到地面的点连起来
    if C.groundAt then
      local vs = cam.ViewportSize
      local corners = { Vector2.new(0, 0), Vector2.new(vs.X - 320, 0), Vector2.new(vs.X - 320, vs.Y), Vector2.new(0, vs.Y) }
      local pts = {}
      for i, c in ipairs(corners) do
        local g = C.groundAt(c)
        if g then
          local u, v = toUV(g.X, g.Z)
          local as = holder.AbsoluteSize
          pts[i] = Vector2.new(u * as.X, v * as.Y)
        end
      end
      for i = 1, 4 do
        local a, b = pts[i], pts[(i % 4) + 1]
        local l = lineAt(i)
        if a and b then
          local d = b - a
          l.Visible = true
          l.Size = U2(0, d.Magnitude, 0, 1)
          l.Position = U2(0, (a.X + b.X) / 2, 0, (a.Y + b.Y) / 2)
          l.Rotation = deg(atan2(d.Y, d.X))
        else
          l.Visible = false
        end
      end
    end
  end)
end

return Mini

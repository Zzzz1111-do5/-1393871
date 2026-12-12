--!optimize 2
-- 「铁冠」客户端：选兵团、下命令（照即时战术游戏的通行操作，原创实现）。
--   左键点自己的兵团 = 选中（Shift 加选），左键拖框 = 框选，点空地 = 取消；Ctrl + A 全选。
--   右键点地面 = 走过去（保持现在的阵型和相对位置）；右键点敌人 = 进攻；右键双击 = 跑步 / 冲锋；
--   右键按住拖一条线 = 按这条线摆阵（线就是第一排、朝线的前方，选中的几个兵团按左右顺序分这条线）。
--   R 下一条命令跑步、H / Backspace 原地停、F 弓手自由射击开 / 关、空格 暂停（单人时）。
local Input = {}

function Input.init(C)
  local UIS = game:GetService("UserInputService")
  local D = C.D
  local M = D.M
  local V3, V2, CFn = Vector3.new, Vector2.new, CFrame.new
  local sqrt, min, max, atan2 = math.sqrt, math.min, math.max, math.atan2
  local K = Enum.KeyCode
  local MB1, MB2 = Enum.UserInputType.MouseButton1, Enum.UserInputType.MouseButton2

  C.sel = {}
  C.runNext = false

  local function mine(u) return u and u.side == C.humanSide and u.alive > 0 and u.state ~= "rout" and u.state ~= "gone" end

  ---------------------------------------------------------------- 屏幕 ↔ 世界
  -- 鼠标那一点打到地面哪：沿视线往前走，走到地面以下再二分（不靠地形碰撞，模拟器里也能用）
  function C.groundAt(sx, sy)
    local cam = workspace.CurrentCamera
    if not cam or not C.map then return nil end
    local ray = cam:ViewportPointToRay(sx, sy)
    local o, d = ray.Origin, ray.Direction.Unit
    local prev = 0
    local t = 0
    for _ = 1, 600 do
      t = t + max(2, t * 0.02)
      local p = o + d * t
      if p.Y < C.map.h(p.X, p.Z) then
        local a, b = prev, t
        for _ = 1, 14 do
          local m = (a + b) / 2
          local q = o + d * m
          if q.Y < C.map.h(q.X, q.Z) then b = m else a = m end
        end
        local q = o + d * ((a + b) / 2)
        return V3(q.X, C.map.h(q.X, q.Z), q.Z)
      end
      prev = t
      if t > 6000 then break end
    end
    return nil
  end

  local function screenOf(x, z, up)
    local cam = workspace.CurrentCamera
    local y = (C.map and C.map.h(x, z) or 0) + (up or 4)
    local p, on = cam:WorldToViewportPoint(V3(x, y, z))
    return V2(p.X, p.Y), on and p.Z > 0
  end
  C.screenOf = screenOf

  -- 鼠标下面是哪个兵团：先看兵团标志，再看每个人（离鼠标 26 像素内最近的）
  function C.unitAt(sx, sy)
    if not C.units then return nil end
    local best, bd = nil, 30
    local mp = V2(sx, sy)
    for _, u in pairs(C.units) do
      if u.alive > 0 and u.state ~= "gone" then
        local x, z = C.unitPos(u)
        if x then
          local sp, on = screenOf(x, z, 9)
          if on then
            local d = (sp - mp).Magnitude
            if d < bd then best, bd = u, d end
          end
        end
      end
    end
    local best2, bd2 = nil, 22
    for _, u in pairs(C.units) do
      if u.alive > 0 then
        for _, s in ipairs(u.soldiers) do
          if s.alive and s.has then
            local sp, on = screenOf(s.x, s.z, 3)
            if on then
              local d = (sp - mp).Magnitude
              if d < bd2 then best2, bd2 = u, d end
            end
          end
        end
      end
    end
    return best2 or best
  end

  ---------------------------------------------------------------- 选中
  function C.select(ids, add)
    if not add then C.sel = {} end
    for _, id in ipairs(ids) do
      local u = C.units and C.units[id]
      if mine(u) then
        if add and C.sel[id] and #ids == 1 then C.sel[id] = nil else C.sel[id] = true end
      end
    end
    C.emit("sel")
  end
  local function selList()
    local out = {}
    for id in pairs(C.sel) do
      if mine(C.units[id]) then out[#out + 1] = id end
    end
    table.sort(out)
    return out
  end
  C.selList = selList

  ---------------------------------------------------------------- 命令
  local function order(ids, o)
    if #ids == 0 then return end
    C.cmd("order", ids, o)
    C.emit("ordered", ids, o)
  end
  C.order = order

  -- 右键点地面：选中的兵团整体平移过去，朝向 = 从现在的中心指向目标点（短距离保持原朝向）
  local function moveTo(p, run)
    local ids = selList()
    if #ids == 0 then return end
    local cx, cz, n = 0, 0, 0
    local pos = {}
    for _, id in ipairs(ids) do
      local x, z = C.unitPos(C.units[id])
      if x then
        pos[id] = { x, z }
        cx, cz, n = cx + x, cz + z, n + 1
      end
    end
    if n == 0 then return end
    cx, cz = cx / n, cz / n
    local dx, dz = p.X - cx, p.Z - cz
    local dist = sqrt(dx * dx + dz * dz)
    for _, id in ipairs(ids) do
      local q = pos[id]
      if q then
        local x, z = p.X + (q[1] - cx), p.Z + (q[2] - cz)
        local dir = (dist > 10 * M) and atan2(-dx, -dz) or nil
        order({ id }, { k = "move", x = x, z = z, dir = dir, run = run })
      end
    end
  end

  -- 右键拖线摆阵：从 a 到 b 是第一排，朝向是这条线的「前方」（顺着拖的方向往右转 90° 的反面——从左往右拖就朝前）
  local function lineOrder(a, b, run)
    local ids = selList()
    if #ids == 0 then return end
    local lx, lz = b.X - a.X, b.Z - a.Z
    local len = sqrt(lx * lx + lz * lz)
    if len < 1 then return end
    local ux, uz = lx / len, lz / len
    -- 前方 = 线方向左转 90°：(uz, -ux)…… 选让朝向背离自己阵地那边
    local nx, nz = uz, -ux
    local face = atan2(-nx, -nz)
    -- 选中的兵团按在这条线方向上的位置从左到右排，按人数分长度
    local list = {}
    local total = 0
    for _, id in ipairs(ids) do
      local u = C.units[id]
      local x, z = C.unitPos(u)
      if x then
        local w = max(4, u.alive) * u.def.space
        list[#list + 1] = { id = id, proj = (x - a.X) * ux + (z - a.Z) * uz, w = w }
        total = total + w
      end
    end
    table.sort(list, function(p, q) return p.proj < q.proj end)
    local gap = 3 * M
    local usable = max(len - gap * (#list - 1), len * 0.5)
    local s0 = 0
    for _, e in ipairs(list) do
      local seg = usable * e.w / total
      local mid = s0 + seg / 2
      s0 = s0 + seg + gap
      local x, z = a.X + ux * mid, a.Z + uz * mid
      order({ e.id }, { k = "move", x = x, z = z, dir = face, width = seg, run = run })
    end
    C.emit("lineOrder", a, b)
  end
  C.lineOrder = lineOrder

  local function attack(target, run)
    local ids = selList()
    order(ids, { k = "attack", target = target.id, run = run })
  end

  ---------------------------------------------------------------- 鼠标
  local l0, r0, rg0, lastR = nil, nil, nil, 0
  C.dragBox = nil
  C.dragLine = nil
  UIS.InputBegan:Connect(function(inp, gpe)
    if gpe then return end
    if C.phase ~= "deploy" and C.phase ~= "battle" then return end
    if inp.UserInputType == MB1 then
      l0 = V2(inp.Position.X, inp.Position.Y)
    elseif inp.UserInputType == MB2 then
      r0 = V2(inp.Position.X, inp.Position.Y)
      rg0 = C.groundAt(r0.X, r0.Y)
    elseif inp.UserInputType == Enum.UserInputType.Keyboard then
      local kc = inp.KeyCode
      if kc == K.R then
        C.runNext = not C.runNext
        C.emit("runNext", C.runNext)
      elseif kc == K.H or kc == K.Backspace then
        order(selList(), { k = "halt" })
      elseif kc == K.F then
        local ids = selList()
        local on = true
        for _, id in ipairs(ids) do
          if C.units[id].fire then on = false end
        end
        order(ids, { k = "fire", on = on })
      elseif kc == K.G then
        -- 游击开关（标枪兵、骑射手：敌人逼近自己往后撤）
        local ids = selList()
        local on = true
        for _, id in ipairs(ids) do
          local u = C.units[id]
          if u and u.def.skirmish and u.skirm then on = false end
        end
        order(ids, { k = "skirm", on = on })
      elseif kc == K.Space then
        C.cmd("pause")
      elseif kc == K.A and (UIS:IsKeyDown(K.LeftControl) or UIS:IsKeyDown(K.RightControl)) then
        local ids = {}
        for id, u in pairs(C.units or {}) do
          if mine(u) then ids[#ids + 1] = id end
        end
        C.select(ids, false)
      end
    end
  end)

  UIS.InputChanged:Connect(function(inp)
    if inp.UserInputType ~= Enum.UserInputType.MouseMovement then return end
    local p = V2(inp.Position.X, inp.Position.Y)
    if l0 and (p - l0).Magnitude > 8 then C.dragBox = { l0, p } end
    if r0 and rg0 and (p - r0).Magnitude > 10 then
      local g = C.groundAt(p.X, p.Y)
      if g then C.dragLine = { rg0, g } end
    end
    C.hover = C.unitAt(p.X, p.Y)
  end)

  UIS.InputEnded:Connect(function(inp, gpe)
    if inp.UserInputType == MB1 and l0 then
      local p = V2(inp.Position.X, inp.Position.Y)
      local shift = UIS:IsKeyDown(K.LeftShift) or UIS:IsKeyDown(K.RightShift)
      if C.dragBox then
        local a, b = C.dragBox[1], C.dragBox[2]
        local x0, x1 = min(a.X, b.X), max(a.X, b.X)
        local y0, y1 = min(a.Y, b.Y), max(a.Y, b.Y)
        local ids = {}
        for id, u in pairs(C.units or {}) do
          if mine(u) then
            local x, z = C.unitPos(u)
            if x then
              local sp, on = screenOf(x, z, 4)
              if on and sp.X >= x0 and sp.X <= x1 and sp.Y >= y0 and sp.Y <= y1 then ids[#ids + 1] = id end
            end
          end
        end
        C.select(ids, shift)
      elseif not gpe then
        local u = C.unitAt(p.X, p.Y)
        if u and mine(u) then C.select({ u.id }, shift)
        elseif not shift then C.select({}, false) end
      end
      l0 = nil
      C.dragBox = nil
    elseif inp.UserInputType == MB2 and r0 then
      local p = V2(inp.Position.X, inp.Position.Y)
      local now = os.clock()
      local dbl = (now - lastR) < 0.35
      lastR = now
      local run = dbl or C.runNext
      if C.dragLine then
        lineOrder(C.dragLine[1], C.dragLine[2], run)
      elseif not gpe then
        local u = C.unitAt(p.X, p.Y)
        if u and u.side ~= C.humanSide and C.phase == "battle" then
          attack(u, run)
        else
          local g = C.groundAt(p.X, p.Y)
          if g then moveTo(g, run) end
        end
      end
      if C.runNext then
        C.runNext = false
        C.emit("runNext", false)
      end
      r0, rg0 = nil, nil
      C.dragLine = nil
    end
  end)

  ---------------------------------------------------------------- 摆阵线的预览（拖着的时候地上画几条线）
  local fold = Instance.new("Folder")
  fold.Name = "MedOrderPreview"
  fold.Parent = workspace
  local pool = {}
  local function bar(i)
    local p = pool[i]
    if not p then
      p = Instance.new("Part")
      p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
      p.Material = Enum.Material.Neon
      p.Transparency = 0.35
      p.Parent = fold
      pool[i] = p
    end
    return p
  end
  C.step("orderPreview", 60, function()
    local n = 0
    local dl = C.dragLine
    if dl and next(C.sel) then
      local a, b = dl[1], dl[2]
      local lx, lz = b.X - a.X, b.Z - a.Z
      local len = sqrt(lx * lx + lz * lz)
      if len > 1 then
        local ux, uz = lx / len, lz / len
        local nx, nz = uz, -ux
        local col = D.rgb(D.SIDES[C.humanSide or 1].rgb2)
        for k = 0, 1 do
          n = n + 1
          local p = bar(n)
          local off = k * 4
          local mid = V3((a.X + b.X) / 2 - nx * off, 0, (a.Z + b.Z) / 2 - nz * off)
          local y = C.map.h(mid.X, mid.Z) + 0.6
          p.Size = V3(len, 0.25, (k == 0) and 0.8 or 0.35)
          p.CFrame = CFrame.lookAt(V3(mid.X, y, mid.Z), V3(mid.X + nx, y, mid.Z + nz)) * CFrame.Angles(0, math.pi / 2, 0)
          p.Color = col
        end
        -- 朝向箭头
        n = n + 1
        local p = bar(n)
        local mid = V3((a.X + b.X) / 2 + nx * 6, 0, (a.Z + b.Z) / 2 + nz * 6)
        local y = C.map.h(mid.X, mid.Z) + 0.6
        p.Size = V3(0.8, 0.25, 9)
        p.CFrame = CFrame.lookAt(V3(mid.X, y, mid.Z), V3(mid.X + nx, y, mid.Z + nz))
        p.Color = col
      end
    end
    for i = n + 1, #pool do
      if pool[i].Parent then pool[i].CFrame = CFn(0, -9999, 0) end
    end
  end)
end

return Input

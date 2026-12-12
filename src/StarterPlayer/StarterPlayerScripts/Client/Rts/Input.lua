--!optimize 2
-- 建国（客户端）——选中和下命令（电脑键鼠；手机操作在 Touch.lua，第八十六包起这里的点选、框选、下令、各种模式拆成函数两边共用）：
--   左键点选（单位按屏幕上离得最近的、建筑按鼠标下那一格）、拖框多选（只选自己的单位）、双击选屏幕上同一种的、Shift 加选 / 减选；
--   右键：敌人 → 攻击；油井 / 半血以下的敌方建筑（工程兵）→ 占领；自己的建筑（工程兵）→ 修；矿（采矿车）→ 去那片采；地面 → 移动；
--     选着工厂右键地面 → 集结点；
--   F 攻击移动（下一下左键）、X 停、G 驻守、V 建设车展开、H 回指挥中心、空格 跳到最近的提示、Ctrl + 数字 编队、数字 选编队（连按两下跳过去）、Esc 取消；
--   第六十七包：Q 技能（冲刺、急速射、烟幕、诱饵弹、布雷直接放；无人机点地面；爆破点敌方建筑）、E 卸载（车、直升机、碉堡）、T 对地面开炮（迫击炮、火炮、火箭炮）、
--     选着步兵右键自己的运兵车 / 运输直升机 = 上车，右键自己的碉堡 = 进驻；
--   摆建筑：建好的建筑点一下进摆放模式，绿 / 红格子跟着鼠标，左键摆、右键 / Esc 取消；围墙按住拖一排
local Input = {}

function Input.init(C)
  local UIS = game:GetService("UserInputService")
  local D = C.D
  local V, CF = Vector3.new, CFrame.new
  local MAT = Enum.Material
  local floor, max, min, abs = math.floor, math.max, math.min, math.abs
  local cam = workspace.CurrentCamera
  local N, CELL = D.N, D.CELL
  local KC = Enum.KeyCode

  C.occ = {}   -- 格 → 建筑 id（客户端自己记：摆放预览、点选建筑）
  local function idx(i, j) return j * N + i + 1 end
  local function occSet(v, id)
    for j = v.j, v.j + v.d - 1 do
      for i = v.i, v.i + v.w - 1 do
        if D.inMap(i, j) then
          local k = idx(i, j)
          if id then C.occ[k] = id elseif C.occ[k] == v.id then C.occ[k] = nil end
        end
      end
    end
  end
  C.on("bldNew", function(v) occSet(v, v.id) end)
  C.on("bldGone", function(v) occSet(v, nil) end)
  C.on("matchStart", function() table.clear(C.occ) C.clearSel() end)

  ---------------------------------------------------------------- 选中

  C.groups = {}
  local function selList()
    local us, b = {}, nil
    for id in pairs(C.sel) do
      if id > 0 then
        local v = C.units[id]
        if v then us[#us + 1] = v else C.sel[id] = nil end
      else
        b = C.blds[-id]
        if not b then C.sel[id] = nil end
      end
    end
    table.sort(us, function(a, b2) return a.id < b2.id end)
    return us, b
  end
  C.selList = selList
  local function myUnits()
    local out = {}
    for _, v in ipairs((selList())) do
      if v.owner == C.you then out[#out + 1] = v.id end
    end
    return out
  end
  C.myUnitIds = myUnits
  local function refreshRings()
    for id, v in pairs(C.units) do
      local on = C.sel[id] == true
      local rel = C.rel(v.owner)
      C.setRing(v, on, (rel == "enemy") and C.Theme.C.BAD or ((rel == "neutral") and C.Theme.C.NEUTRAL or C.Theme.C.GOOD))
    end
    for id, v in pairs(C.blds) do C.setBldOutline(v, C.sel[-id] == true) end
    C.emit("sel")
  end
  function C.clearSel()
    table.clear(C.sel)
    refreshRings()
  end
  function C.select(ids, add)
    if not add then table.clear(C.sel) end
    for _, id in ipairs(ids) do C.sel[id] = true end
    refreshRings()
  end
  C.on("unitGone", function() C.emit("sel") end)

  -- 屏幕上一点下面的单位（屏幕距离最近、在它的半径里）
  local function unitAt(pos)
    local best, bd = nil, 1e9
    for _, v in pairs(C.units) do
      if v.cur and not v.temp then
        local h = (v.def.armor == "inf") and 1 or (v.def.air and 0.5 or 1.4)
        local sp, on = cam:WorldToViewportPoint(v.cur.p + V(0, h, 0))
        if on then
          local d = (Vector2.new(sp.X, sp.Y) - pos).Magnitude
          local rpx = max(10, (v.def.radius or 1) * 600 / max(sp.Z, 1))
          if d < rpx and d < bd then bd, best = d, v end
        end
      end
    end
    return best
  end
  local function bldAt(pos)
    local g = C.groundAt and C.groundAt(pos)
    if not g then return nil, nil end
    local i, j = D.toCell(g.X, g.Z)
    if not D.inMap(i, j) then return nil, g end
    local id = C.occ[idx(i, j)]
    return id and C.blds[id] or nil, g
  end
  C.unitAt, C.bldAt = unitAt, bldAt

  ---------------------------------------------------------------- 命令

  -- 地上一下标记（绿：移动，红：攻击，琥珀：攻击移动 / 集结点）
  local function marker(p, col)
    local r = Instance.new("Part")
    r.Shape = Enum.PartType.Cylinder
    r.Size = V(0.06, 1.5, 1.5)
    r.Color = col
    r.Material = MAT.SmoothPlastic
    r.Transparency = 0.2
    r.Anchored, r.CanCollide, r.CanQuery, r.CanTouch, r.CastShadow = true, false, false, false, false
    r.CFrame = CF(p + V(0, 0.2, 0)) * CFrame.Angles(0, 0, math.pi / 2)
    r.Parent = workspace
    game:GetService("TweenService"):Create(r, TweenInfo.new(0.45, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), { Size = V(0.06, 5, 5), Transparency = 1 }):Play()
    game:GetService("Debris"):AddItem(r, 0.5)
  end
  C.marker = marker

  -- 右键：按鼠标下面的东西决定做什么（界面上也用它显示「攻击 / 占领 / 采矿 / 移动」）
  local function actionAt(pos)
    local us, b = selList()
    local mine = {}
    for _, v in ipairs(us) do if v.owner == C.you then mine[#mine + 1] = v end end
    if #mine == 0 then
      if b and b.owner == C.you and b.def.makes then return "rally" end
      return nil
    end
    local u = unitAt(pos)
    if u and u.owner ~= C.you then
      if C.rel(u.owner) == "enemy" then return "attack", u end
    end
    -- 选着步兵、点自己的运兵车 / 运输直升机：上车
    local infN = 0
    for _, v in ipairs(mine) do if v.def.armor == "inf" then infN += 1 end end
    if u and u.owner == C.you and u.def.cargo and infN > 0 and not C.sel[u.id] then return "board", u end
    local bb, g = bldAt(pos)
    if bb and bb.owner == C.you and bb.def.cargo and infN > 0 then return "garrison", bb end
    if bb then
      local hasEng = false
      for _, v in ipairs(mine) do if v.def.engineer then hasEng = true end end
      if bb.key == "oil" and bb.owner ~= C.you and hasEng then return "capture", bb end
      if C.rel(bb.owner) == "enemy" then
        if hasEng and bb.hp <= 0.5 and not bb.def.civ then return "capture", bb end
        return "attack", bb
      end
      if bb.owner == C.you and hasEng and bb.hp < 1 then return "repair", bb end
    end
    if g and C.map then
      local i, j = D.toCell(g.X, g.Z)
      if D.inMap(i, j) and C.map.oreMax[idx(i, j)] > 0 then
        for _, v in ipairs(mine) do if v.def.harvester then return "harvest", nil, g end end
      end
    end
    return "move", nil, g
  end
  C.actionAt = actionAt

  local function issue(pos, am)
    local act, t, g = actionAt(pos)
    local ids = myUnits()
    if act == "attack" then
      C.cmd("attack", ids, t.def.w and -t.id or t.id)
      marker(t.cur and t.cur.p or t.origin.Position, C.Theme.C.BAD)
    elseif act == "capture" or act == "repair" then
      C.cmd("attack", ids, -t.id)
      marker(t.origin.Position, C.Theme.C.WARN)
    elseif act == "board" or act == "garrison" then
      -- 只叫步兵上去，别的单位跟过去
      local inf, rest = {}, {}
      for _, id in ipairs(ids) do
        local v = C.units[id]
        if v and v.def.armor == "inf" then inf[#inf + 1] = id elseif v then rest[#rest + 1] = id end
      end
      C.cmd("board", inf, (act == "garrison") and -t.id or t.id)
      local p = (act == "garrison") and t.origin.Position or (t.cur and t.cur.p)
      if #rest > 0 and p then C.cmd("move", rest, p.X, p.Z, false) end
      if p then marker(p, C.Theme.C.GOOD) end
    elseif act == "harvest" then
      C.cmd("harvest", ids, g.X, g.Z)
      local rest = {}
      for _, id in ipairs(ids) do local v = C.units[id] if v and not v.def.harvester then rest[#rest + 1] = id end end
      if #rest > 0 then C.cmd("move", rest, g.X, g.Z, false) end
      marker(g, C.Theme.C.WARN)
    elseif act == "rally" then
      local _, b = selList()
      local gg = C.groundAt(pos)
      if b and gg then
        C.cmd("rally", b.id, gg.X, gg.Z)
        marker(gg, C.Theme.C.WARN)
      end
    elseif act == "move" and g then
      C.cmd("move", ids, g.X, g.Z, am == true)
      marker(g, am and C.Theme.C.WARN or C.Theme.C.GOOD)
    end
    C.emit("ordered", act)
  end

  ---------------------------------------------------------------- 摆建筑（预览：绿可以、红不行）

  C.place = nil
  local ghost = Instance.new("Folder")
  ghost.Name = "RtsGhost"
  ghost.Parent = workspace
  local cellPool = {}
  local function rectGap(ai0, aj0, ai1, aj1, bi0, bj0, bi1, bj1)
    local dx = max(0, ai0 - bi1 - 1, bi0 - ai1 - 1)
    local dz = max(0, aj0 - bj1 - 1, bj0 - aj1 - 1)
    return max(dx, dz)
  end
  -- 本地先判一遍（服务器摆的时候再判）：每一格能不能摆（返回总的、每格的）
  function C.canPlaceLocal(key, i0, j0)
    local def = D.B[key]
    local map = C.map
    if not def or not map then return false, {} end
    local w, d = def.w, def.d
    local cells = {}
    local okAll = true
    local lo, hi = 1e9, -1e9
    for j = j0, j0 + d - 1 do
      for i = i0, i0 + w - 1 do
        local ok = i >= 2 and j >= 2 and i < N - 2 and j < N - 2
        if ok then
          local k = idx(i, j)
          ok = map.pass[k] == 1 and map.kind[k] == 0 and map.oreMax[k] == 0 and C.occ[k] == nil
          local h = map.cellH[k]
          if h < lo then lo = h end
          if h > hi then hi = h end
        end
        cells[#cells + 1] = { i, j, ok }
        if not ok then okAll = false end
      end
    end
    if hi - lo > 4.5 then okAll = false end
    local near = false
    for _, b in pairs(C.blds) do
      if b.owner == C.you and (not b.def.wall or def.wall) and b.key ~= "oil" then
        if rectGap(i0, j0, i0 + w - 1, j0 + d - 1, b.i, b.j, b.i + b.w - 1, b.j + b.d - 1) <= D.BUILD_RANGE then near = true break end
      end
    end
    if not near then okAll = false end
    return okAll, cells, near
  end
  local function ghostCells(cells)
    for k, c in ipairs(cells) do
      local p = cellPool[k]
      if not p then
        p = Instance.new("Part")
        p.Size = V(CELL - 0.5, 0.12, CELL - 0.5)
        p.Material = MAT.SmoothPlastic
        p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
        p.Parent = ghost
        cellPool[k] = p
      end
      local x, z = D.cellCenter(c[1], c[2])
      local y = C.map and C.map.height(x, z) or 24
      p.CFrame = CF(x, y + 0.25, z)
      p.Color = c[3] and C.Theme.C.GOOD or C.Theme.C.BAD
      p.Transparency = 0.45
    end
    for k = #cells + 1, #cellPool do cellPool[k].Transparency = 1 end
  end
  function C.startPlace(key)
    C.place = { key = key }
    C.mode = nil
  end
  function C.cancelPlace()
    C.place = nil
    for _, p in ipairs(cellPool) do p.Transparency = 1 end
    if C.ghostModel then C.ghostModel:Destroy() C.ghostModel = nil end
  end
  local function placeCell(pos, key)
    local g = C.groundAt(pos)
    if not g then return nil end
    local def = D.B[key]
    local i = floor((g.X + D.HALF) / CELL - def.w / 2 + 0.5)
    local j = floor((g.Z + D.HALF) / CELL - def.d / 2 + 0.5)
    return i, j
  end

  ---------------------------------------------------------------- 技能（第六十七包）

  -- 选中的自己的单位里，最多的那一种技能（有就返回它）
  function C.selAbility(us)
    local cnt, best, bn = {}, nil, 0
    for _, v in ipairs(us or (selList())) do
      local k = v.owner == C.you and v.def.ability
      if k and D.ABIL[k] then
        cnt[k] = (cnt[k] or 0) + 1
        if cnt[k] > bn then bn, best = cnt[k], k end
      end
    end
    return best
  end
  -- Q：自己放的直接放；无人机进「点地面」，爆破进「点敌方建筑」
  function C.useAbility()
    local us = selList()
    local kind = C.selAbility(us)
    if not kind then return end
    local A = D.ABIL[kind]
    local ids = {}
    for _, v in ipairs(us) do
      if v.owner == C.you and v.def.ability == kind then ids[#ids + 1] = v.id end
    end
    if #ids == 0 then return end
    if A.k == "self" then
      C.cmd("ability", ids)
      C.emit("ordered", "ability")
    else
      C.mode, C.modeArg, C.modeIds = "ability", kind, ids
    end
  end
  local function hasArcSel()
    for _, v in ipairs((selList())) do
      if v.owner == C.you then
        for _, wk in ipairs(v.def.weapons or {}) do
          local w = D.W[wk]
          if w and w.arc and w.ground then return true end
        end
      end
    end
    return false
  end

  ---------------------------------------------------------------- 鼠标

  local down = nil      -- 左键按下：{ pos, t }
  local lastClick = { t = 0, id = nil }
  C.mode = nil          -- "am" 攻击移动 / "support"（C.modeArg = 哪个支援技能）
  C.box = nil           -- 拖框：{ a, b }（界面画）
  local wallDrag = nil

  local function overUI(gp)
    return gp == true
  end
  -- 第八十六包：左键（手机：点一下）在各种模式下做的事——摆建筑、攻击移动、支援技能、炮击地面、技能；做了返回 true。
  --   touch = 手机点的：围墙不拖，点一下摆一段
  local function modeClick(pos, touch)
    if C.place then
      local key = C.place.key
      local i, j = placeCell(pos, key)
      if i then
        if D.B[key].wall and not touch then
          wallDrag = { i = i, j = j }
        else
          local ok = C.canPlaceLocal(key, i, j)
          if ok then
            C.cmd("place", key, i, j)
            C.cancelPlace()
          else
            C.emit("placeFail")
          end
        end
      end
      return true
    end
    if C.mode == "am" then
      issue(pos, true)
      C.mode = nil
      return true
    end
    if C.mode == "support" then
      local g = C.groundAt(pos)
      if g then
        C.cmd("support", C.modeArg, g.X, g.Z)
        marker(g, C.Theme.C.BAD)
      end
      C.mode = nil
      return true
    end
    if C.mode == "fireAt" then
      local g = C.groundAt(pos)
      if g then
        C.cmd("fireAt", myUnits(), g.X, g.Z)
        marker(g, C.Theme.C.BAD)
      end
      C.mode = nil
      return true
    end
    if C.mode == "ability" then
      local kind = C.modeArg
      local A = D.ABIL[kind or ""]
      if A and A.k == "point" then
        local g = C.groundAt(pos)
        if g then
          C.cmd("ability", C.modeIds or myUnits(), g.X, g.Z)
          marker(g, C.Theme.C.WARN)
        end
      elseif A and A.k == "bld" then
        local b = bldAt(pos)
        if b and C.rel(b.owner) == "enemy" then
          C.cmd("ability", C.modeIds or myUnits(), 0, 0, -b.id)
          marker(b.origin.Position, C.Theme.C.BAD)
        end
      end
      C.mode, C.modeArg, C.modeIds = nil, nil, nil
      return true
    end
    return false
  end
  C.modeClick = modeClick
  UIS.InputBegan:Connect(function(io, gp)
    if C.phase ~= "play" or C.scene ~= "match" then return end
    local t = io.UserInputType
    if t == Enum.UserInputType.MouseButton1 then
      if overUI(gp) then return end
      local pos = Vector2.new(io.Position.X, io.Position.Y)
      if modeClick(pos, false) then return end
      down = { pos = pos, t = os.clock() }
    elseif t == Enum.UserInputType.MouseButton2 then
      if C.place then C.cancelPlace() return end
      if C.mode then C.mode = nil return end
      if overUI(gp) then return end
      issue(Vector2.new(io.Position.X, io.Position.Y), UIS:IsKeyDown(KC.LeftControl))
    elseif t == Enum.UserInputType.Keyboard then
      if UIS:GetFocusedTextBox() then return end
      local k = io.KeyCode
      local ctrl = UIS:IsKeyDown(KC.LeftControl) or UIS:IsKeyDown(KC.RightControl)
      local num = nil
      for n = 1, 9 do if k == KC[({ "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine" })[n]] then num = n end end
      if num then
        if ctrl then
          C.groups[num] = myUnits()
          C.emit("group", num)
        else
          local g = C.groups[num]
          if g then
            local alive = {}
            for _, id in ipairs(g) do if C.units[id] then alive[#alive + 1] = id end end
            C.groups[num] = alive
            C.select(alive)
            if C.lastGroup == num and os.clock() - (C.lastGroupT or 0) < 0.4 and #alive > 0 then
              local v = C.units[alive[1]]
              if v and v.cur then C.camTo(v.cur.p.X, v.cur.p.Z) end
            end
            C.lastGroup, C.lastGroupT = num, os.clock()
          end
        end
      elseif k == KC.Escape then
        if C.prefsOpen and C.prefsOpen() then C.closePrefs()
        elseif C.place then C.cancelPlace() elseif C.mode then C.mode = nil else C.clearSel() end
      elseif k == KC.F then
        if #myUnits() > 0 then C.mode = "am" end
      elseif k == KC.X then
        C.cmd("stop", myUnits())
      elseif k == KC.G then
        C.cmd("guard", myUnits())
      elseif k == KC.V then
        C.cmd("deploy", myUnits())
      elseif k == KC.Q then
        C.useAbility()
      elseif k == KC.E then
        local ids = myUnits()
        if #ids > 0 then C.cmd("unload", ids) end
        local _, b = selList()
        if b and b.owner == C.you and b.def.cargo then C.cmd("unloadB", b.id) end
      elseif k == KC.T then
        if hasArcSel() then C.mode = "fireAt" end
      elseif k == KC.H then
        for _, b in pairs(C.blds) do
          if b.owner == C.you and b.key == "hq" then C.camTo(b.x, b.z) break end
        end
      elseif k == KC.Space then
        if C.lastAlert then C.camTo(C.lastAlert.X, C.lastAlert.Z) end
      end
    end
  end)

  -- 第八十六包：拖框选、点选拆出来（鼠标、手机共用）。add = 加选（Shift / 手机的「加选」）
  function C.boxSelect(a, b, add)
    local x0, x1 = min(a.X, b.X), max(a.X, b.X)
    local y0, y1 = min(a.Y, b.Y), max(a.Y, b.Y)
    local ids = {}
    for id, v in pairs(C.units) do
      if v.owner == C.you and v.cur and not v.temp then
        local sp, on = cam:WorldToViewportPoint(v.cur.p + V(0, 0.8, 0))
        if on and sp.X >= x0 and sp.X <= x1 and sp.Y >= y0 and sp.Y <= y1 then ids[#ids + 1] = id end
      end
    end
    C.select(ids, add)
    return #ids
  end
  function C.clickSelect(pos, add)
    local u = unitAt(pos)
    if u then
      local now = os.clock()
      if lastClick.id == u.id and now - lastClick.t < 0.35 and u.owner == C.you then
        -- 双击：屏幕上同一种的都选上
        local ids = {}
        for id, v in pairs(C.units) do
          if v.owner == C.you and v.key == u.key and v.cur and not v.temp then
            local _, on = cam:WorldToViewportPoint(v.cur.p)
            if on then ids[#ids + 1] = id end
          end
        end
        C.select(ids, add)
      elseif add and u.owner == C.you then
        if C.sel[u.id] then C.sel[u.id] = nil refreshRings() else C.select({ u.id }, true) end
      else
        C.select({ u.id })
      end
      lastClick = { t = now, id = u.id }
      return
    end
    local b = bldAt(pos)
    if b and not b.def.civ then
      C.select({ -b.id })
      return
    end
    if not add then C.clearSel() end
  end
  C.issueAt = issue
  UIS.InputEnded:Connect(function(io, gp)
    if C.phase ~= "play" or C.scene ~= "match" then return end
    if io.UserInputType ~= Enum.UserInputType.MouseButton1 then return end
    local pos = Vector2.new(io.Position.X, io.Position.Y)
    if wallDrag and C.place then
      -- 围墙：从按下的那格拉到松开的那格，一格一段（横或竖，取长的那个方向）
      local i1, j1 = placeCell(pos, C.place.key)
      if i1 then
        local di, dj = i1 - wallDrag.i, j1 - wallDrag.j
        local n = max(abs(di), abs(dj))
        local si = (abs(di) >= abs(dj)) and ((di > 0) and 1 or -1) or 0
        local sj = (abs(dj) > abs(di)) and ((dj > 0) and 1 or -1) or 0
        for s = 0, min(n, 14) do
          local i, j = wallDrag.i + si * s, wallDrag.j + sj * s
          if C.canPlaceLocal("wall", i, j) then C.cmd("place", "wall", i, j) end
        end
      end
      wallDrag = nil
      return
    end
    local d = down
    down = nil
    C.box = nil
    if not d then return end
    local shift = UIS:IsKeyDown(KC.LeftShift) or UIS:IsKeyDown(KC.RightShift)
    if (pos - d.pos).Magnitude > 6 then
      C.boxSelect(d.pos, pos, shift)
      return
    end
    C.clickSelect(pos, shift)
  end)

  UIS.InputChanged:Connect(function(io)
    if io.UserInputType == Enum.UserInputType.MouseMovement and down and not C.place then
      local pos = Vector2.new(io.Position.X, io.Position.Y)
      if (pos - down.pos).Magnitude > 6 then C.box = { a = down.pos, b = pos } end
    end
  end)
  pcall(function()
    UIS.WindowFocusReleased:Connect(function() C.windowFocused = false end)
    UIS.WindowFocused:Connect(function() C.windowFocused = true end)
  end)

  -- 每帧：摆放预览跟着鼠标、右键会做什么（界面在鼠标旁边写两个字）
  C.step("input", 10, function()
    if C.phase ~= "play" or C.scene ~= "match" then return end
    local m = (C.isTouch and C.touchPos) or UIS:GetMouseLocation()   -- 只有触屏：摆放预览跟着最后一下手指（Touch.lua）
    if C.place and C.map then
      local key = C.place.key
      local i, j = placeCell(m, key)
      if i then
        local ok, cells = C.canPlaceLocal(key, i, j)
        ghostCells(cells)
        C.place.ok, C.place.i, C.place.j = ok, i, j
      end
      C.hoverAct = nil
    else
      local act = nil
      if next(C.sel) then act = actionAt(m) end
      if C.mode == "am" then C.hoverAct = "am"
      elseif C.mode == "support" then C.hoverAct = "support"
      elseif C.mode == "fireAt" then C.hoverAct = "fireAt"
      elseif C.mode == "ability" then C.hoverAct = "ability"
      else C.hoverAct = act end
    end
  end)
end

return Input

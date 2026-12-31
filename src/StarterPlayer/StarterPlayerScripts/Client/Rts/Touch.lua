--!optimize 2
-- 沙盘建国（客户端）——手机操作（第八十六包；设计里第③步「手机操作（框选、编组、攻击移动大按钮）」）。原来只有键鼠：手机上右键、拖框、快捷键都没有，玩不了。
--   手指（UIS.TouchStarted / Moved / Ended，一根根自己算；从按钮上按下去的不管）：
--     一根手指拖：平移镜头（按住的那块地跟着手指走：两次打地面求差）；「框选」开着时拖一个框选自己的单位
--     两根手指：捏合推拉、拧转镜头、一起挪也平移
--     点一下（不到 0.45 秒、没挪 12 像素）：
--       沙盘：摆建筑 / 攻击移动 / 支援技能 / 炮击 / 技能这些模式先吃掉（同左键，围墙一次一段）；
--             选着自己的单位：点敌人 = 攻击、点油井（工程兵）= 占领、点自己的运兵车 / 碉堡（步兵）= 上车、点矿（采矿车）= 采……（同右键）；
--             点自己的单位 / 建筑 = 改选它；点地面 = 走过去；什么都没选：点到什么选什么（选着工厂点地面 = 集结点）；连点两下同一种 = 选屏幕上同一种的
--       首都：摆放中就摆在点的地方，不然选中点到的楼
--   左边一列按钮（只在有触屏的设备上）：沙盘——框选（开关）· 加选（开关）· 全选部队 · 取消选中 · 回基地 · 取消（摆建筑 / 各种模式时才有）；
--     首都——摆放时一个「取消」。选中单位的命令（攻击移动、停止、驻守、展开、技能、卸载、炮击）左下面板本来就是按钮
local Touch = {}

function Touch.init(C)
  local Players = game:GetService("Players")
  local UIS = game:GetService("UserInputService")
  local Th = C.Theme
  local T, S = Th.C, Th.S
  local L = C.G.L or function(zh) return zh end
  local U2 = UDim2.new
  local cam = workspace.CurrentCamera
  local pg = Players.LocalPlayer:WaitForChild("PlayerGui")
  local K = C.ui
  local sin, cos, atan2, pi = math.sin, math.cos, math.atan2, math.pi

  local okT, touchOn = pcall(function() return UIS.TouchEnabled end)
  local okM, mouseOn = pcall(function() return UIS.MouseEnabled end)
  C.hasTouch = okT and touchOn == true
  C.isTouch = C.hasTouch and not (okM and mouseOn == true)   -- 只有触屏（手机、平板）：提示换成「点」
  C.touchBox, C.touchAdd = false, false

  local function live() return C.scene == "capital" or C.phase == "play" or C.phase == "over" end
  local function inMatch() return C.scene == "match" and C.phase == "play" end

  ---------------------------------------------------------------- 镜头

  local function limits()
    if C.scene == "capital" and C.capCam then return C.capCam.minD, C.capCam.maxD end
    return 34, 520
  end
  -- 平移：按住的那块地跟着手指（两点各打一次地面，差多少挪多少）；打不到地面按距离估
  local function pan(from, to)
    local S0 = C.cam
    if not S0 then return end
    local g0 = C.groundAt and C.groundAt(from)
    local g1 = C.groundAt and C.groundAt(to)
    if g0 and g1 then
      S0.tfx -= g1.X - g0.X
      S0.tfz -= g1.Z - g0.Z
    else
      local d = to - from
      local k = S0.dist / 1400
      local fx, fz = -sin(S0.yaw), -cos(S0.yaw)
      local rx, rz = cos(S0.yaw), -sin(S0.yaw)
      S0.tfx -= (rx * d.X - fx * d.Y) * k
      S0.tfz -= (rz * d.X - fz * d.Y) * k
    end
  end
  local function zoom(ratio)
    local S0 = C.cam
    if not S0 or ratio <= 0 then return end
    local lo, hi = limits()
    S0.tdist = math.clamp(S0.tdist * ratio, lo, hi)
  end
  local function turn(da)
    local S0 = C.cam
    if not S0 then return end
    S0.tyaw += da
  end
  C.touchPan, C.touchZoom, C.touchTurn = pan, zoom, turn

  ---------------------------------------------------------------- 点一下

  local function myIds()
    return (C.myUnitIds and C.myUnitIds()) or {}
  end
  local function tapMatch(pos)
    if C.modeClick and C.modeClick(pos, true) then return end
    local u = C.unitAt and C.unitAt(pos)
    local bb = C.bldAt and C.bldAt(pos)
    if #myIds() > 0 then
      local act = C.actionAt and C.actionAt(pos)
      if act and act ~= "move" then C.issueAt(pos, false) return end   -- 攻击、占领、上车、进驻、采矿、修
      if (u and u.owner == C.you) or (bb and bb.owner == C.you) then C.clickSelect(pos, C.touchAdd) return end
      C.issueAt(pos, false)   -- 地面：走过去
      return
    end
    if not u and not bb and C.actionAt and C.actionAt(pos) == "rally" then C.issueAt(pos, false) return end
    C.clickSelect(pos, C.touchAdd)
  end
  local function tap(pos)
    if C.scene == "capital" then
      if C.capTapAt then C.capTapAt(pos) end
    elseif inMatch() then
      tapMatch(pos)
    end
  end
  C.touchTap = tap

  ---------------------------------------------------------------- 手指

  local touches, order = {}, {}
  local pinch = nil
  local function key(io) return io end
  local function v2(io) return Vector2.new(io.Position.X, io.Position.Y) end
  local function two()
    local a, b = nil, nil
    for _, io in ipairs(order) do
      local t = touches[io]
      if t then
        if not a then a = t elseif not b then b = t break end
      end
    end
    return a, b
  end
  local function pinchState()
    local a, b = two()
    if not (a and b) then return nil end
    local d = b.pos - a.pos
    return { dist = d.Magnitude, ang = atan2(d.Y, d.X), mid = (a.pos + b.pos) / 2 }
  end
  local function started(io, gp)
    if not live() or gp then return end
    local p = v2(io)
    touches[key(io)] = { start = p, pos = p, t0 = os.clock(), moved = false, multi = false }
    order[#order + 1] = key(io)
    C.touchPos, C.touchActive = p, true
    local n = 0
    for _ in pairs(touches) do n += 1 end
    if n >= 2 then
      for _, t in pairs(touches) do t.multi = true end
      pinch = pinchState()
      C.box = nil
    end
  end
  local function moved(io)
    local t = touches[key(io)]
    if not t then return end
    local p = v2(io)
    local prev = t.pos
    t.pos = p
    C.touchPos = p
    if (p - t.start).Magnitude > 12 then t.moved = true end
    local n = 0
    for _ in pairs(touches) do n += 1 end
    if n >= 2 then
      local ps = pinchState()
      if ps and pinch and pinch.dist > 1 and ps.dist > 1 then
        zoom(pinch.dist / ps.dist)
        local da = ps.ang - pinch.ang
        if da > pi then da -= 2 * pi elseif da < -pi then da += 2 * pi end
        turn(-da)
        pan(pinch.mid, ps.mid)
      end
      pinch = ps
      return
    end
    if not t.moved then return end
    if C.touchBox and inMatch() and not t.multi then
      C.box = { a = t.start, b = p }
    else
      pan(prev, p)
    end
  end
  local function ended(io)
    local k = key(io)
    local t = touches[k]
    touches[k] = nil
    for i = #order, 1, -1 do if order[i] == k then table.remove(order, i) end end
    local n = 0
    for _ in pairs(touches) do n += 1 end
    if n < 2 then pinch = nil end
    if n == 0 then C.touchActive = false end
    if not t then return end
    if t.multi then return end
    if not t.moved and os.clock() - t.t0 < 0.45 then
      tap(t.pos)
    elseif t.moved and C.touchBox and inMatch() then
      C.box = nil
      if C.boxSelect then C.boxSelect(t.start, t.pos, C.touchAdd) end
    end
  end
  pcall(function()
    UIS.TouchStarted:Connect(function(io, gp) local ok, err = pcall(started, io, gp) if not ok then C.showError("手机操作：" .. tostring(err)) end end)
    UIS.TouchMoved:Connect(function(io) local ok, err = pcall(moved, io) if not ok then C.showError("手机操作：" .. tostring(err)) end end)
    UIS.TouchEnded:Connect(function(io) local ok, err = pcall(ended, io) if not ok then C.showError("手机操作：" .. tostring(err)) end end)
  end)
  C.touchStarted, C.touchMoved, C.touchEnded = started, moved, ended   -- 测试用

  ---------------------------------------------------------------- 左边一列按钮

  local gui = Instance.new("ScreenGui")
  gui.Name = "RtsTouch"
  gui.ResetOnSpawn = false
  gui.IgnoreGuiInset = true
  gui.DisplayOrder = 8
  gui.Enabled = false
  gui.Parent = pg
  if not K then return end
  local col = K.frame(gui, U2(0, 104, 0, 300), U2(0, 10, 0.5, -150), T.PANEL, 1)
  local sc = Instance.new("UIScale")
  sc.Parent = col
  local list = Instance.new("UIListLayout")
  list.Padding = UDim.new(0, 8)
  list.SortOrder = Enum.SortOrder.LayoutOrder
  list.Parent = col
  local btns = {}
  local function mk(id, text, order, toggle, f)
    local b = K.button(col, text, U2(1, 0, 0, 42), U2())
    b.LayoutOrder = order
    b.TextSize = S.body
    local u = nil
    if toggle then
      u = K.frame(b, U2(1, 0, 0, 2), U2(0, 0, 1, -2), T.WARN, 0)
      u.Visible = false
    end
    b.MouseButton1Click:Connect(function()
      local ok, err = pcall(f)
      if not ok then C.showError("手机按钮：" .. tostring(err)) end
    end)
    btns[id] = { b = b, u = u }
    return b
  end
  mk("box", L("框选", "Box"), 1, true, function() C.touchBox = not C.touchBox end)
  mk("add", L("加选", "Add"), 2, true, function() C.touchAdd = not C.touchAdd end)
  mk("all", L("全选部队", "All army"), 3, false, function()
    local ids = {}
    for id, v in pairs(C.units) do
      local def = v.def
      if v.owner == C.you and not v.temp and def and #def.weapons > 0 and not def.harvester and not def.deploys then ids[#ids + 1] = id end
    end
    C.select(ids)
  end)
  mk("clear", L("取消选中", "Deselect"), 4, false, function() C.clearSel() end)
  mk("home", L("回基地", "Home"), 5, false, function()
    for _, b in pairs(C.blds) do
      if b.owner == C.you and b.key == "hq" then C.camTo(b.x or (b.origin and b.origin.Position.X), b.z or (b.origin and b.origin.Position.Z)) return end
    end
  end)
  mk("cancel", L("取消", "Cancel"), 0, false, function()
    if C.scene == "capital" then
      if C.capCancelPlace then C.capCancelPlace() end
    else
      if C.place and C.cancelPlace then C.cancelPlace() end
      C.mode, C.modeArg, C.modeIds = nil, nil, nil
    end
  end)
  C.touchBtns = btns

  C.step("touch", 12, function()
    local show = C.hasTouch and live() and not (C.modalOpen and C.modalOpen())
    gui.Enabled = show and true or false
    if not show then return end
    local vs = cam.ViewportSize
    sc.Scale = math.clamp(math.min(vs.X / 1280, vs.Y / 720), 0.7, 1.3)
    local match = C.scene == "match"
    local playing = inMatch()
    local placing = (match and (C.place ~= nil or C.mode ~= nil)) or (C.scene == "capital" and C.capPlace ~= nil)
    btns.cancel.b.Visible = placing
    for _, id in ipairs({ "box", "add", "all", "clear", "home" }) do btns[id].b.Visible = playing end
    btns.box.u.Visible = C.touchBox
    btns.add.u.Visible = C.touchAdd
  end)
end

return Touch

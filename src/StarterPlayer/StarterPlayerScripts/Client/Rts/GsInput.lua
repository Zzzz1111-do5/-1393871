--!optimize 2
-- 大战略（客户端）——操作：
--   鼠标：悬停的省描一圈白边、旁边说明；左键点自己的部队牌 = 选中那一叠（Shift 加选），拖框 = 框选自己的师，
--     点地图 = 看那个省 / 地区（左下面板；建设模式下 = 在那里盖）；右键 = 选中的师走过去（敌省 = 进攻），建设模式下右键退出
--   键盘：空格 暂停 / 继续 · + − 或 1～5 速度 · F 国策 R 研究 P 生产 B 建设 T 军队 G 外交 L 法令 · Esc 关窗 / 退出建设 / 取消选中 ·
--     H 镜头回首都 · Ctrl + A 选中全部自己的师
--   镜头：Cam.lua（WASD / 屏幕边 / 中键拖 平移，滚轮推拉，大战略里不转向）
local GsInput = {}

function GsInput.init(C)
  local Players = game:GetService("Players")
  local UIS = game:GetService("UserInputService")
  local G = C.GD
  local S = C.gs
  local Th = C.Theme
  local T = Th.C
  local U2, RGB = UDim2.new, Color3.fromRGB
  local cam = workspace.CurrentCamera
  local pg = Players.LocalPlayer:WaitForChild("PlayerGui")

  local function active() return C.scene == "strat" and C.gsWorldReady == true and S.on end
  local function typing() return UIS:GetFocusedTextBox() ~= nil end

  -- 框选的框
  local boxGui = Instance.new("ScreenGui")
  boxGui.Name = "GsSelBox"
  boxGui.ResetOnSpawn = false
  boxGui.IgnoreGuiInset = true
  boxGui.DisplayOrder = 8
  boxGui.Parent = pg
  local box = Instance.new("Frame")
  box.BackgroundColor3 = T.GOOD
  box.BackgroundTransparency = 0.88
  box.BorderSizePixel = 0
  box.Visible = false
  box.Parent = boxGui
  local bs = Instance.new("UIStroke")
  bs.Color = T.GOOD
  bs.Transparency = 0.2
  bs.Parent = box

  ---------------------------------------------------------------- 选中

  local function selectIds(ids, add)
    if not add then table.clear(C.gsSel) end
    for _, id in ipairs(ids) do C.gsSel[id] = true end
    C.emit("gsSel")
  end
  C.gsSelectIds = selectIds
  -- 点省：左下面板 + 那个省描黄边
  function C.gsSelectProv(p)
    C.gsProvSel = p
    if C.gsShowProv then C.gsShowProv(p) end
    if C.gsOutline then
      if p and S.map then C.gsOutline("sel", { p }, RGB(232, 190, 96), 0.05) else C.gsOutline("sel", nil) end
    end
  end
  -- 点部队牌
  function C.gsClickGroup(g)
    if not active() then return end
    local shift = UIS:IsKeyDown(Enum.KeyCode.LeftShift) or UIS:IsKeyDown(Enum.KeyCode.RightShift)
    if g.nat == S.you then
      local ids = {}
      for _, d in ipairs(g.list or {}) do ids[#ids + 1] = d.id end
      -- Shift：这一叠已经全选中了就取消
      if shift then
        local all = true
        for _, id in ipairs(ids) do if not C.gsSel[id] then all = false end end
        if all then
          for _, id in ipairs(ids) do C.gsSel[id] = nil end
          C.emit("gsSel")
          return
        end
      end
      selectIds(ids, shift)
    else
      -- 别国的：有选中的就是往那里打；没有就看那个省
      if next(C.gsSel) and g.prov then
        C.gsMoveTo(g.prov)
      else
        C.gsSelectProv(g.prov)
      end
    end
  end
  function C.gsRightGroup(g)
    if not active() or not next(C.gsSel) then return end
    C.gsMoveTo(g.prov)
  end
  -- 下命令：选中的师走到 p
  local pingF = Instance.new("Folder")
  pingF.Name = "GsPing"
  pingF.Parent = workspace
  local pings = {}
  function C.gsMoveTo(p)
    if not p then return end
    local ids = {}
    for id in pairs(C.gsSel) do
      local d = S.divs[id]
      if d and d.nat == S.you then ids[#ids + 1] = id end
    end
    if #ids == 0 then return end
    table.sort(ids)
    C.gsCmd("move", ids, p)
    -- 目标那里闪一圈
    local pos = C.gsProvPos(p)
    local hostile = C.gsAtWar(S.you, S.ctrl[p] or 0)
    local r = Instance.new("Part")
    r.Anchored, r.CanCollide, r.CanQuery, r.CanTouch, r.CastShadow = true, false, false, false, false
    r.Size = Vector3.new(0.2, 0.2, 0.2)
    r.Transparency = 1
    r.CFrame = CFrame.new(pos + Vector3.new(0, 0.6, 0))
    r.Parent = pingF
    local ok, a = pcall(function()
      local ad = Instance.new("CylinderHandleAdornment")
      ad.Radius = 4
      ad.InnerRadius = 3.4
      ad.Height = 0.2
      ad.CFrame = CFrame.Angles(math.pi / 2, 0, 0)
      ad.Color3 = hostile and RGB(226, 96, 72) or RGB(132, 210, 112)
      ad.Transparency = 0.1
      ad.Adornee = r
      ad.Parent = r
      return ad
    end)
    pings[#pings + 1] = { p = r, a = ok and a or nil, t = 0 }
  end

  ---------------------------------------------------------------- 鼠标

  local function provUnderMouse()
    if not C.groundAt then return nil end
    local g = C.groundAt(UIS:GetMouseLocation())
    if not g then return nil end
    return C.gsProvAt(g.X, g.Z)
  end
  C.gsProvUnderMouse = provUnderMouse
  local downAt = nil
  local function overUI() return C.gsOverUI and C.gsOverUI() end
  UIS.InputBegan:Connect(function(io, gp)
    if not active() then return end
    local t = io.UserInputType
    if t == Enum.UserInputType.MouseButton1 then
      if gp or overUI() then return end
      downAt = io.Position and Vector2.new(io.Position.X, io.Position.Y) or UIS:GetMouseLocation()
    elseif t == Enum.UserInputType.MouseButton2 then
      if gp or overUI() then return end
      if C.gsBuildKind then
        C.gsBuildKind = nil
        C.emit("gsBuildMode", nil)
        return
      end
      if next(C.gsSel) then
        local p = provUnderMouse()
        if p then C.gsMoveTo(p) end
      end
    elseif t == Enum.UserInputType.Keyboard then
      if typing() then return end
      local kc = io.KeyCode
      local ctrl = UIS:IsKeyDown(Enum.KeyCode.LeftControl) or UIS:IsKeyDown(Enum.KeyCode.RightControl)
      if kc == Enum.KeyCode.Space then
        C.gsCmd("pause")
      elseif kc == Enum.KeyCode.Equals or kc == Enum.KeyCode.KeypadPlus then
        C.gsCmd("speed", math.min(#G.SPEED, (S.speed or 2) + 1))
      elseif kc == Enum.KeyCode.Minus or kc == Enum.KeyCode.KeypadMinus then
        C.gsCmd("speed", math.max(1, (S.speed or 2) - 1))
      elseif kc == Enum.KeyCode.One then C.gsCmd("speed", 1)
      elseif kc == Enum.KeyCode.Two then C.gsCmd("speed", 2)
      elseif kc == Enum.KeyCode.Three then C.gsCmd("speed", 3)
      elseif kc == Enum.KeyCode.Four then C.gsCmd("speed", 4)
      elseif kc == Enum.KeyCode.Five then C.gsCmd("speed", 5)
      elseif kc == Enum.KeyCode.A and ctrl then
        local ids = {}
        for id, d in pairs(S.divs) do if d.nat == S.you then ids[#ids + 1] = id end end
        selectIds(ids, false)
      elseif kc == Enum.KeyCode.F then C.gsOpenPanel("focus")
      elseif kc == Enum.KeyCode.R then C.gsOpenPanel("tech")
      elseif kc == Enum.KeyCode.P then C.gsOpenPanel("prod")
      elseif kc == Enum.KeyCode.B then C.gsOpenPanel("cons")
      elseif kc == Enum.KeyCode.T then C.gsOpenPanel("army")
      elseif kc == Enum.KeyCode.G then C.gsOpenPanel("dip")
      elseif kc == Enum.KeyCode.L then C.gsOpenPanel("law")
      elseif kc == Enum.KeyCode.H then
        local n = S.nats[S.you]
        if n and n.capProv then
          local pos = C.gsProvPos(n.capProv)
          C.camTo(pos.X, pos.Z, 520)
        end
      elseif kc == Enum.KeyCode.Escape then
        if C.gsEditor and C.gsEditor.root.Visible then C.gsEditor.root.Visible = false
        elseif C.gsBuildKind then
          C.gsBuildKind = nil
          C.emit("gsBuildMode", nil)
        elseif C.gsPanel then C.gsOpenPanel(nil)
        elseif next(C.gsSel) then selectIds({}, false)
        else C.gsSelectProv(nil) end
      end
    end
  end)
  UIS.InputEnded:Connect(function(io)
    if io.UserInputType ~= Enum.UserInputType.MouseButton1 or not downAt then return end
    local a = downAt
    downAt = nil
    box.Visible = false
    if not active() then return end
    local b = UIS:GetMouseLocation()
    local shift = UIS:IsKeyDown(Enum.KeyCode.LeftShift) or UIS:IsKeyDown(Enum.KeyCode.RightShift)
    if (b - a).Magnitude > 8 then
      -- 框选
      local x0, x1 = math.min(a.X, b.X), math.max(a.X, b.X)
      local y0, y1 = math.min(a.Y, b.Y), math.max(a.Y, b.Y)
      local ids = {}
      for id, d in pairs(S.divs) do
        if d.nat == S.you then
          local pos = C.gsDivPos(d)
          local sp, on = cam:WorldToViewportPoint(pos)
          if on and sp.X >= x0 and sp.X <= x1 and sp.Y >= y0 and sp.Y <= y1 then ids[#ids + 1] = id end
        end
      end
      selectIds(ids, shift)
      return
    end
    -- 点一下
    local p = provUnderMouse()
    if C.gsBuildKind then
      if p then
        local k = C.gsBuildKind
        local def = G.BLD[k]
        local sid = S.map.P[p].state
        C.gsCmd("build", k, def.prov and p or sid)
        if not (UIS:IsKeyDown(Enum.KeyCode.LeftShift) or UIS:IsKeyDown(Enum.KeyCode.RightShift)) then
          C.gsToast(def.name .. " · " .. S.map.S[sid].name, T.GOOD, k)
        end
      end
      return
    end
    if not shift then selectIds({}, false) end
    C.gsSelectProv(p)
  end)

  ---------------------------------------------------------------- 每帧：悬停、框、建设模式的描边、命令闪圈

  local lastHover = nil
  local buildSig = nil
  C.step("gsInput", 45, function(dt)
    for i = #pings, 1, -1 do
      local pg2 = pings[i]
      pg2.t += dt
      if pg2.t > 0.8 then
        pg2.p:Destroy()
        table.remove(pings, i)
      elseif pg2.a then
        local k = pg2.t / 0.8
        pg2.a.Radius = 4 + k * 8
        pg2.a.InnerRadius = 3.4 + k * 8
        pg2.a.Transparency = 0.1 + 0.9 * k
      end
    end
    if not active() then
      lastHover = nil
      C.gsHover = nil
      box.Visible = false
      return
    end
    -- 悬停
    local p = nil
    if not overUI() then p = provUnderMouse() end
    C.gsHover = p
    if p ~= lastHover then
      lastHover = p
      if C.gsOutline then
        if p and p ~= C.gsProvSel then C.gsOutline("hover", { p }, RGB(240, 240, 232), 0.35) else C.gsOutline("hover", nil) end
      end
    end
    -- 框
    if downAt then
      local b = UIS:GetMouseLocation()
      if (b - downAt).Magnitude > 8 then
        box.Visible = true
        box.Position = U2(0, math.min(downAt.X, b.X), 0, math.min(downAt.Y, b.Y))
        box.Size = U2(0, math.abs(b.X - downAt.X), 0, math.abs(b.Y - downAt.Y))
      end
    end
    -- 建设模式：能盖的地区描绿边
    local sig = C.gsBuildKind and (C.gsBuildKind .. ":" .. S.seq) or nil
    if sig ~= buildSig then
      buildSig = sig
      if C.gsOutline then
        if C.gsBuildKind and S.map then
          local list = {}
          for pid in ipairs(S.map.P) do
            if S.ctrl[pid] == S.you and S.owner[pid] == S.you then list[#list + 1] = pid end
          end
          C.gsOutline("build", list, RGB(132, 210, 112), 0.25)
        else
          C.gsOutline("build", nil)
        end
      end
    end
  end)

  -- 铺好地图：镜头放到自己的首都上面
  C.on("gsWorldReady", function()
    local n = S.nats[S.you]
    local p = n and n.capProv
    if p and C.camJump then
      local pos = C.gsProvPos(p)
      C.camJump(pos.X, pos.Z)
      if C.cam then
        C.cam.dist, C.cam.tdist = 760, 760
        C.cam.yaw, C.cam.tyaw = 0, 0
        C.cam.fy = pos.Y
      end
    end
  end)
  C.on("gsInit", function()
    lastHover = nil
    buildSig = nil
    C.gsBuildKind = nil
    C.gsSelectProv(nil)
  end)
end

return GsInput

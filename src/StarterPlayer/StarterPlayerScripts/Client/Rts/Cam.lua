--!optimize 2
-- 建国（客户端）——指挥镜头：俯看沙盘，WASD / 方向键 / 屏幕边上 / 按住中键拖 平移，Q E 转，滚轮推拉（往鼠标指着的地方推），
--   H 回指挥中心；离得越近镜头越低（看得到车的侧面），越远越像俯视地图。所有移动都带一点缓动。
--   首都场景（C.scene == "capital"）同一套操作，只是范围是首都那一块地、推拉近一点（C.capCam 由 Capital.lua 给）
local Cam = {}

function Cam.init(C)
  local UIS = game:GetService("UserInputService")
  local D = C.D
  local rad, cos, sin, exp, abs = math.rad, math.cos, math.sin, math.exp, math.abs
  local V = Vector3.new
  local cam = workspace.CurrentCamera

  local S = { fx = 0, fz = 0, fy = 30, dist = 170, yaw = rad(45), tfx = 0, tfz = 0, tdist = 170, tyaw = rad(45) }
  C.cam = S
  local MIN_D, MAX_D = 34, 520
  -- 这个场景里镜头能不能动：首都里一直能；沙盘上打着、打完都能
  -- 大战略（C.scene == "strat"）：范围是那块大陆（C.stratCam 由 GsWorld.lua 给），拉得远得多，不转向（北朝上）
  local function live() return C.scene == "capital" or C.scene == "strat" or C.phase == "play" or C.phase == "over" end
  local function limits()
    if C.scene == "capital" and C.capCam then return C.capCam.minD, C.capCam.maxD end
    if C.scene == "strat" and C.stratCam then return C.stratCam.minD, C.stratCam.maxD end
    return MIN_D, MAX_D
  end
  local keys = {}
  local mid = nil   -- 中键拖动起点

  function C.camTo(x, z, dist)
    S.tfx, S.tfz = x, z
    if dist then S.tdist = dist end
  end
  function C.camJump(x, z)
    S.fx, S.fz, S.tfx, S.tfz = x, z, x, z
  end
  -- 镜头看向自己的出生点（朝着地图中间）
  C.on("matchStart", function()
    local n = C.nations[C.you]
    local st = n and C.map and C.map.starts[n.start]
    if st then
      local dir = st.dirs[1]
      S.yaw = math.atan2(-dir[1], -dir[2]) + math.pi   -- 镜头在基地后面、朝中间看
      S.tyaw = S.yaw
      C.camJump(st.x + dir[1] * 40, st.z + dir[2] * 40)
      S.dist, S.tdist = 190, 190
    end
  end)

  local function typing() return UIS:GetFocusedTextBox() ~= nil end
  UIS.InputBegan:Connect(function(io, gp)
    if io.UserInputType == Enum.UserInputType.Keyboard then
      if typing() then return end
      keys[io.KeyCode] = true
      if not live() or C.scene == "strat" then return end
      if io.KeyCode == Enum.KeyCode.Q then S.tyaw += rad(45)
      elseif io.KeyCode == Enum.KeyCode.E then S.tyaw -= rad(45) end
    elseif io.UserInputType == Enum.UserInputType.MouseButton3 then
      mid = io.Position
    end
  end)
  UIS.InputEnded:Connect(function(io)
    if io.UserInputType == Enum.UserInputType.Keyboard then keys[io.KeyCode] = nil
    elseif io.UserInputType == Enum.UserInputType.MouseButton3 then mid = nil end
  end)
  UIS.InputChanged:Connect(function(io, gp)
    if not live() then return end
    if io.UserInputType == Enum.UserInputType.MouseWheel then
      if gp and C.mouseOverUI and C.mouseOverUI() then return end
      if C.scene == "capital" and C.capOverUI and C.capOverUI() then return end
      if C.scene == "strat" and C.gsOverUI and C.gsOverUI() then return end
      local z = io.Position.Z
      local before = S.tdist
      local lo, hi = limits()
      S.tdist = math.clamp(S.tdist * (0.86 ^ z), lo, hi)
      -- 推近：往鼠标指着的地方挪
      if z > 0 and C.groundAt then
        local p = C.groundAt(UIS:GetMouseLocation())
        if p then
          local k = (1 - S.tdist / before) * 0.6
          S.tfx += (p.X - S.tfx) * k
          S.tfz += (p.Z - S.tfz) * k
        end
      end
    elseif io.UserInputType == Enum.UserInputType.MouseMovement and mid then
      local d = io.Delta
      local k = S.dist / 520
      local fx, fz = -sin(S.yaw), -cos(S.yaw)
      local rx, rz = cos(S.yaw), -sin(S.yaw)
      S.tfx -= (rx * d.X - fx * d.Y) * k * 1.4
      S.tfz -= (rz * d.X - fz * d.Y) * k * 1.4
    end
  end)

  -- 屏幕上一点对应的地面（射线打地形；打不到就和地面高度那一层平面求交）
  function C.groundAt(pos)
    local ray = cam:ViewportPointToRay(pos.X, pos.Y)
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Include
    params.FilterDescendantsInstances = { workspace.Terrain }
    local r = workspace:Raycast(ray.Origin, ray.Direction * 3000, params)
    if r then return r.Position end
    local y = (C.scene == "capital" and C.capCam and C.capCam.gy) or (C.scene == "strat" and C.stratCam and C.stratCam.height(S.fx, S.fz))
      or (C.map and C.map.height(S.fx, S.fz)) or 24
    if abs(ray.Direction.Y) < 1e-4 then return nil end
    local t = (y - ray.Origin.Y) / ray.Direction.Y
    if t < 0 then return nil end
    return ray.Origin + ray.Direction * t
  end

  C.step("cam", 20, function(dt)
    if not live() then return end
    cam.CameraType = Enum.CameraType.Scriptable
    -- 平移：键盘 + 屏幕边
    local mx, mz = 0, 0
    if not typing() then
      if keys[Enum.KeyCode.W] or keys[Enum.KeyCode.Up] then mz -= 1 end
      if keys[Enum.KeyCode.S] or keys[Enum.KeyCode.Down] then mz += 1 end
      if keys[Enum.KeyCode.A] or keys[Enum.KeyCode.Left] then mx -= 1 end
      if keys[Enum.KeyCode.D] or keys[Enum.KeyCode.Right] then mx += 1 end
    end
    if C.edgeScroll ~= false and UIS.MouseEnabled and C.windowFocused ~= false then
      local m = UIS:GetMouseLocation()
      local vs = cam.ViewportSize
      if m.X <= 3 then mx -= 1 elseif m.X >= vs.X - 4 then mx += 1 end
      if m.Y <= 3 then mz -= 1 elseif m.Y >= vs.Y - 4 then mz += 1 end
    end
    if mx ~= 0 or mz ~= 0 then
      local sp = (220 + S.dist * 1.6) * dt
      local fx, fz = -sin(S.yaw), -cos(S.yaw)
      local rx, rz = cos(S.yaw), -sin(S.yaw)
      S.tfx += (rx * mx - fx * mz) * sp
      S.tfz += (rz * mx - fz * mz) * sp
    end
    if C.scene == "capital" and C.capCam then
      local cc = C.capCam
      S.tfx = math.clamp(S.tfx, cc.x - cc.half, cc.x + cc.half)
      S.tfz = math.clamp(S.tfz, cc.z - cc.half, cc.z + cc.half)
    elseif C.scene == "strat" and C.stratCam then
      local sc = C.stratCam
      S.tfx = math.clamp(S.tfx, sc.x0, sc.x1)
      S.tfz = math.clamp(S.tfz, sc.z0, sc.z1)
      S.tyaw = 0
    else
      local B = D.HALF - 30
      S.tfx = math.clamp(S.tfx, -B, B)
      S.tfz = math.clamp(S.tfz, -B, B)
    end
    -- 缓动
    local k = 1 - exp(-dt * 9)
    S.fx += (S.tfx - S.fx) * k
    S.fz += (S.tfz - S.fz) * k
    S.dist += (S.tdist - S.dist) * (1 - exp(-dt * 7))
    S.yaw += (S.tyaw - S.yaw) * (1 - exp(-dt * 8))
    local gy = (C.scene == "capital" and C.capCam and C.capCam.gy) or (C.scene == "strat" and C.stratCam and C.stratCam.height(S.fx, S.fz))
      or (C.map and C.map.height(S.fx, S.fz)) or 30
    S.fy += (gy - S.fy) * (1 - exp(-dt * 4))
    -- 越近越低：远处 62°，近处 40°
    local lo, hi = limits()
    local z01 = (S.dist - lo) / (hi - lo)
    local pitch = rad(40 + 22 * math.sqrt(math.clamp(z01, 0, 1)))
    -- 大战略：近处 46°、远处 74°（拉远了接近俯视的地图）
    if C.scene == "strat" then pitch = rad(46 + 28 * math.sqrt(math.clamp(z01, 0, 1))) end
    local focus = V(S.fx, S.fy, S.fz)
    local off = V(sin(S.yaw) * cos(pitch), sin(pitch), cos(S.yaw) * cos(pitch)) * S.dist
    cam.FieldOfView = 38
    cam.CFrame = CFrame.lookAt(focus + off, focus)
    pcall(function() cam.Focus = CFrame.new(focus) end)
    C.camDist = S.dist
    C.camFocus = focus
  end)
end

return Cam

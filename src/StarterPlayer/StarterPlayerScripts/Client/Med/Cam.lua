--!optimize 2
-- 「铁冠」客户端：指挥镜头。WASD / 方向键平移、Q / E 转、滚轮拉近拉远、按住中键拖着转；拉得越近镜头越平（能贴到士兵跟前看他们打），越远越往下俯视。
local Cam = {}

function Cam.init(C)
  local UIS = game:GetService("UserInputService")
  local D = C.D
  local V3 = Vector3.new
  local sin, cos, exp = math.sin, math.cos, math.exp
  local K = Enum.KeyCode

  local s = { x = 0, z = 520, yaw = 0, dist = 230, tx = 0, tz = 520, tyaw = 0, tdist = 230, pitchAdj = 0, tpitchAdj = 0 }
  C.camS = s
  local MIN, MAX = 14, 1100

  -- 俯角跟距离走：近处 10° 左右（平视），远处 62°
  local function pitchFor(d)
    local t = math.clamp((math.log(d) - math.log(MIN)) / (math.log(MAX) - math.log(MIN)), 0, 1)
    return math.rad(9 + 53 * t ^ 0.8)
  end

  function C.focusOn(x, z, dist)
    s.tx, s.tz = x, z
    if dist then s.tdist = dist end
  end
  function C.camFace(yaw) s.tyaw = yaw end

  local mid = false
  local lastMouse = nil
  UIS.InputBegan:Connect(function(inp, gpe)
    if inp.UserInputType == Enum.UserInputType.MouseButton3 then
      mid = true
      lastMouse = inp.Position
    end
  end)
  UIS.InputEnded:Connect(function(inp)
    if inp.UserInputType == Enum.UserInputType.MouseButton3 then mid = false end
  end)
  UIS.InputChanged:Connect(function(inp, gpe)
    if inp.UserInputType == Enum.UserInputType.MouseWheel and not gpe then
      local z = inp.Position.Z
      s.tdist = math.clamp(s.tdist * ((z > 0) and 0.84 or 1.19), MIN, MAX)
    elseif inp.UserInputType == Enum.UserInputType.MouseMovement and mid and lastMouse then
      local d = inp.Position - lastMouse
      lastMouse = inp.Position
      s.tyaw = s.tyaw - d.X * 0.006
      s.tpitchAdj = math.clamp(s.tpitchAdj + d.Y * 0.004, -0.5, 0.6)
    end
  end)

  local function down(k) return UIS:IsKeyDown(k) end

  C.step("cam", 50, function(dt)
    local cam = workspace.CurrentCamera
    if not cam then return end
    cam.CameraType = Enum.CameraType.Scriptable
    if C.typing then return end
    -- 键盘
    local fx, fz = -sin(s.yaw), -cos(s.yaw)
    local rx, rz = cos(s.yaw), -sin(s.yaw)
    local mx, mz = 0, 0
    if down(K.W) or down(K.Up) then mx, mz = mx + fx, mz + fz end
    if down(K.S) or down(K.Down) then mx, mz = mx - fx, mz - fz end
    if down(K.D) or down(K.Right) then mx, mz = mx + rx, mz + rz end
    if down(K.A) or down(K.Left) then mx, mz = mx - rx, mz - rz end
    local sp = (0.9 * s.dist + 40) * (down(K.LeftShift) and 2.2 or 1)
    s.tx = math.clamp(s.tx + mx * sp * dt, -D.HALF, D.HALF)
    s.tz = math.clamp(s.tz + mz * sp * dt, -D.HALF, D.HALF)
    if down(K.Q) then s.tyaw = s.tyaw + 1.6 * dt end
    if down(K.E) then s.tyaw = s.tyaw - 1.6 * dt end
    if down(K.Z) then s.tdist = math.clamp(s.tdist * (1 - 1.4 * dt), MIN, MAX) end
    if down(K.X) then s.tdist = math.clamp(s.tdist * (1 + 1.4 * dt), MIN, MAX) end
    -- 平滑跟过去
    local k = 1 - exp(-dt * 9)
    s.x = s.x + (s.tx - s.x) * k
    s.z = s.z + (s.tz - s.z) * k
    s.yaw = s.yaw + (s.tyaw - s.yaw) * k
    s.dist = s.dist + (s.tdist - s.dist) * (1 - exp(-dt * 7))
    s.pitchAdj = s.pitchAdj + (s.tpitchAdj - s.pitchAdj) * k
    local h = C.map and C.map.h(s.x, s.z) or 0
    local pitch = math.clamp(pitchFor(s.dist) + s.pitchAdj, math.rad(4), math.rad(80))
    -- 看的点：近处看人腰那么高
    local focusY = h + math.clamp(s.dist * 0.04, 3, 10)
    local focus = V3(s.x, focusY, s.z)
    local back = V3(-fx * cos(pitch), sin(pitch), -fz * cos(pitch))
    local pos = focus + back * s.dist
    -- 镜头不钻地
    local gh = C.map and C.map.h(pos.X, pos.Z) or 0
    if pos.Y < gh + 4 then pos = V3(pos.X, gh + 4, pos.Z) end
    cam.CFrame = CFrame.lookAt(pos, focus)
    cam.FieldOfView = 52
    if C.dof then
      C.dof.FocusDistance = s.dist
      C.dof.InFocusRadius = math.max(60, s.dist * 1.4)
      C.dof.FarIntensity = (s.dist < 120) and 0.22 or 0.08
    end
  end)

  -- 开一场：镜头在自己那边的阵后面，朝对面
  C.on("battle", function(st)
    local side = st.humanSide or 1
    local dz = C.map.deploy[side]
    local face = dz.face
    s.yaw, s.tyaw = face, face
    local fx, fz = -sin(face), -cos(face)
    s.x, s.z = dz.x - fx * 60, dz.z - fz * 60
    s.tx, s.tz = s.x, s.z
    s.dist, s.tdist = 260, 260
  end)
end

return Cam

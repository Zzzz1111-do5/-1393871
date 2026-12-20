-- 独立 Studio 展示地点。这里的航线和操纵输入是编排的，模型与渲染函数直接取自游戏。
-- 打开时保留可旋转的静态零件。开始试飞后由原项目的渲染模块接管。
local still = workspace:FindFirstChild("StudioStill")
if still then still:Destroy() end
local RS = game:GetService("ReplicatedStorage")
local Run = game:GetService("RunService")
local Light = game:GetService("Lighting")
for _, effectName in ipairs({"StillHaze", "StillBloom"}) do
  local effect = Light:FindFirstChild(effectName)
  if effect then effect:Destroy() end
end
local player = game:GetService("Players").LocalPlayer
local UIS = game:GetService("UserInputService")
local AD = require(RS:WaitForChild("AirDefs"))
local FM = require(RS:WaitForChild("FlightModel"))
local Theme = require(RS:WaitForChild("Theme"))
local AM = require(script:WaitForChild("AirModels"))
local Motion = require(script:WaitForChild("AirMotion"))
local G = { views = {}, perfK = 1 }
require(script:WaitForChild("AirFx")).init(G)
local V, CF, A, rgb = Vector3.new, CFrame.new, CFrame.Angles, Color3.fromRGB
local sin, cos, pi, clamp = math.sin, math.cos, math.pi, math.clamp
local ids = { "j20", "f22", "f14", "j36", "su35", "ka52", "ch47", "mq9", "a10c" }
local rest, featured = {}, {}
for _, id in ipairs(ids) do featured[id] = true end
for id in pairs(AD.D) do if not featured[id] then rest[#rest+1] = id end end
table.sort(rest)
for _, id in ipairs(rest) do ids[#ids+1] = id end

local function make(class, parent, args)
  local obj = Instance.new(class)
  for key, value in pairs(args) do obj[key] = value end
  obj.Parent = parent
  return obj
end
-- 只在这个独立地点布光，不修改实际游戏的昼夜、相机或地图。
Light.ClockTime, Light.Brightness, Light.GlobalShadows = 17.75, 2.28, true
Light.OutdoorAmbient, Light.Ambient = rgb(115, 129, 149), rgb(64, 70, 87)
make("Atmosphere", Light, { Density = 0.32, Offset = 0.24, Haze = 1.55, Glare = 0.29,
  Color = rgb(212, 224, 235), Decay = rgb(161, 144, 122) })
make("BloomEffect", Light, { Intensity = 0.37, Size = 29, Threshold = 1.34 })
local scene = make("Folder", workspace, { Name = "Coast" })
local function feature(size, cf, col, mat)
  return make("Part", scene, { Size = size, CFrame = cf, Color = col, Anchored = true,
    CanCollide = false, CanQuery = false, CanTouch = false, Material = mat, CastShadow = false })
end
for x = -1, 1 do
  for z = -1, 1 do
    feature(V(2048, 4, 2048), CF(2048*x, -5, 2048*z), rgb(42, 82, 100), Enum.Material.SmoothPlastic).Reflectance = 0.12
  end
end
for i=1,64 do
  local a = 2*pi*i/64
  local r = i%3 == 0 and (265 + 164*cos(i)) or (1445 + 361*sin(2.35*i))
  local h, w = 44 + 185*(0.5 + 0.5*sin(i*4.63)), 316 + 142*cos(3.24*i)
  local island = feature(V(w, 2*h, w*1.53), CF(r*cos(a), -0.56*h, r*sin(a))*A(0,a*1.7,0),
    i%2 == 0 and rgb(78, 98, 91) or rgb(74, 91, 92), Enum.Material.Slate)
  make("SpecialMesh", island, { MeshType = Enum.MeshType.Sphere })
end

local C, F, S = Theme.C, Theme.F, Theme.S
local ui = make("ScreenGui", player:WaitForChild("PlayerGui"), { Name = "FlightReview", ResetOnSpawn = false })
local panel = make("Frame", ui, { Size = UDim2.fromOffset(734, 97), AnchorPoint = Vector2.new(0.5, 1),
  Position = UDim2.new(0.5, 0, 1, -20), BorderSizePixel = 0, BackgroundColor3 = C.PANEL, BackgroundTransparency = 0.08 })
local scale = make("UIScale", panel, { Scale = 1 })
local function label(x, w, text, font, size, color)
  return make("TextLabel", panel, { BackgroundTransparency = 1, Font = font, TextSize = size, TextColor3 = color,
    Text = text, TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.fromOffset(w, 36), Position = UDim2.fromOffset(x, 4) })
end
local name = label(16, 250, "", F.title, S.title, C.TEXT)
local status = label(273, 316, "", F.bold, S.body, C.HUD)
local readout = label(630, 98, "", F.mono, S.body, C.MUTE)
local line = make("Frame", panel, { BorderSizePixel = 0, BackgroundColor3 = C.HUD, Position = UDim2.fromOffset(15, 41), Size = UDim2.fromOffset(3, 2) })
local function button(x,w,text,callback,focus)
  local b = make("TextButton", panel, { Name = text, Text = text, Font = F.bold, TextSize = S.body,
    TextColor3 = focus and C.BG or C.TEXT, BorderSizePixel = 0, BackgroundColor3 = focus and C.TEXT or C.RAISE,
    Position = UDim2.fromOffset(x, 52), Size = UDim2.fromOffset(w, 34) })
  b.Activated:Connect(callback)
  return b
end
local index, power, lens, light = 1, 1, 1, 1
local v, em, engine, d, clock, track, gear, gearDown, spins
local function choose(nextIndex)
  if em then G.views[em] = nil v.M.model:Destroy() em:Destroy() end
  index = (nextIndex - 1) % #ids + 1
  d = AD.get(ids[index])
  local model = AM.build(d, "atk", {})
  model.model.Parent = workspace
  em = make("Model", workspace, { Name = "ReviewTarget" })
  v = { M = model, cf = CF(0,220,0), c = {}, kind = "air", def = d, em = em }
  G.fly, G.views[em] = { em = em }, v
  engine = { N = 0.76, abT = 0, abf = 0, abLit = false }
  spins = {}
  clock, track, gear, gearDown = 0, 0, 0, false
  local kind = d.rotor and "旋翼" or d.prop and "推进桨" or d.ab and "加力喷气" or "普通喷气"
  name.Text = string.upper(d.id) .. "    /    " .. kind
  readout.Text = string.format("%02d / %02d",index,#ids)
end
local powerNames = { "循环演示", "巡航", "满推", "断油" }
local viewNames = { "斜后", "喷口", "俯视", "前侧" }
local timeNames = { "黄昏", "夜间", "白天" }
local pwr, camSwitch, daySwitch, gearSwitch
local function prev() choose(index-1) end
local function nextModel() choose(index+1) end
local function togglePower()
  power = power % #powerNames + 1
  pwr.Text = "动力  ·  "..powerNames[power]
end
local function toggleView()
  lens = lens%4 + 1
  camSwitch.Text = "镜头  ·  "..viewNames[lens]
end
local function toggleTime()
  light = light%3 + 1
  Light.ClockTime = ({17.75, 21, 13.5})[light]
  daySwitch.Text = "光照  ·  "..timeNames[light]
end
local function toggleGear() gearDown = not gearDown end
button(15, 89, "上一架", prev)
button(111, 89, "下一架", nextModel)
pwr = button(207, 145, "动力  ·  循环演示", togglePower, true)
camSwitch = button(359, 127, "镜头  ·  斜后", toggleView)
daySwitch = button(493, 114, "光照  ·  黄昏", toggleTime)
gearSwitch = button(614, 105, "放起落架", toggleGear)
local function hidePanel() panel.Visible = not panel.Visible end
local keys = { [Enum.KeyCode.H] = hidePanel, [Enum.KeyCode.Left] = prev, [Enum.KeyCode.Right] = nextModel, [Enum.KeyCode.P] = togglePower,
  [Enum.KeyCode.V] = toggleView, [Enum.KeyCode.L] = toggleTime, [Enum.KeyCode.G] = toggleGear }
UIS.InputBegan:Connect(function(input, used)
  if not used and keys[input.KeyCode] then keys[input.KeyCode]() end
end)
choose(1)
-- 直接从加力段开始。切换其他机型时仍从低推力开始。
clock, track = 3.6, 0.504
engine.N, engine.abT, engine.abf, engine.abLit = 1, 2.0, 1, true

Run.RenderStepped:Connect(function(dt)
  local cam = workspace.CurrentCamera
  if not cam then return end
  scale.Scale = math.min(1, (cam.ViewportSize.X-16)/734)
  dt = math.min(dt, 0.1)
  clock = clock + dt
  local t = clock % 14
  local cycle = Motion.smooth((t-0.8)/1.8) * (1-Motion.smooth((t-9)/1.8))
  local high = power == 1 and cycle or power == 3 and 1 or 0
  local off = power == 4
  local thr = off and 0 or 67 + high * (d.ab and 63 or 33)
  local c, pilot = v.c, G.fly
  local pull = Motion.smooth((t-3.9)/1.8)*(1-Motion.smooth((t-6.9)/1.9))
  local speed = (d.vMil or d.vMax or 280) * (0.66 + (d.ab and 0.61 or 0.31)*high)
  track = track + dt * (d.rotor and 0.087 or 0.14)
  local pos = V(845*cos(track), 228+25*sin(2*track), -845*sin(track))
  local route = CF(pos)*A(0,track,0)
  v.cf = route*A(0.04*sin(clock*0.55) + 0.07*pull, 0, 0.15 + 0.50*pull + 0.09*sin(clock*0.77))
  local spread = math.max(d.L, d.W, d.rotor and d.rotor.r*2 or 0)
  local bank = 0.15 + 0.50*pull + 0.09*sin(clock*0.77)
  local frame = route*A(0, 0, bank*0.72 - 0.13)
  local offset = V(1.29 + 0.11*sin(clock*0.34),0.69,1.46)
  local focusZ = d.ab and (d.W > d.L*1.05 and 0.18 or 0.24) or (d.rotor2 and 0.12 or 0.035)
  local fov = d.ab and 27 or (d.rotor2 and 35 or 31)
  local radius = spread
  if lens == 2 then
    frame, radius = v.cf, d.L
    offset, focusZ, fov = V(0.52,0.305,1.29), 0.573, 28
    if d.rotor or d.prop then
      offset, focusZ, fov = V(0.82, 0.47, 0.98), 0.067, 37
    end
  elseif lens == 3 then
    frame, offset, fov = v.cf, V(0.03,2.02,0.21), d.ab and 47 or 39
  elseif lens == 4 then
    frame, offset, focusZ, fov = route, V(-1.57,0.52,-1.18), 0.01, 27
  end
  local aspect = cam.ViewportSize.X / math.max(1, cam.ViewportSize.Y)
  local lift = panel.Visible and (lens == 3 and 0.155 or 0.078) or 0.01
  local aim = frame * V(0, -lift*radius, focusZ*d.L)
  cam.CameraType = Enum.CameraType.Scriptable
  cam.CFrame = CFrame.lookAt(frame * (offset*radius), aim, frame.UpVector)
  cam.Focus = CF(aim)
  cam.FieldOfView = clamp(fov * math.max(1, 1.53/math.max(0.38, aspect)), 15, 105)
  gear = gear + clamp((gearDown and 1 or 0)-gear,-dt/2.5,dt/2.5)
  gearSwitch.Text = d.rotor and "固定起落架" or gearDown and "收起落架" or "放起落架"
  pilot.vel, pilot.spd, pilot.gLoad = v.cf.LookVector*speed, speed, 1+5.8*pull
  pilot.flapK = gear
  pilot.fm = { sweep = high }
  c.thr, c.gear, c.flap, c.brk = thr, d.rotor and 1 or gear, gear, (power == 1 and t > 10.2 and t < 12.9) and 1 or 0
  c.pit, c.rol, c.yaw, c.col = 0.68*pull + 0.15*sin(clock), 0.37*cos(clock*0.9), 0.24*sin(clock*0.85), 0.55*high
  local engineDef = d.ab and FM.get(d.id)
  if engineDef then
    FM.engine(engine, engineDef, dt, thr, off)
    c.jetPower = off and 0 or engine.N*100 + engine.abf*30
  elseif d.ab then c.jetPower = thr end
  c.rpm = d.rotor and math.min(100, 12 + clock*32) or c.jetPower or thr
  c.rpmP = (spins.prop or 0) + clamp((off and 8 or 32 + thr*0.68) - (spins.prop or 0), -dt*30, dt*49)
  spins.prop, c.rpmF = c.rpmP, off and 0 or 20+0.8*thr
  Motion.step(v, dt, pilot, false, off, 1)
  local function turn(key, rate, blades)
    spins[key] = Motion.spin(spins[key], rate, blades, dt)
    c[key] = spins[key]
  end
  if d.rotor then
    turn("spin1",c.rpm*d.rotor.rpm*pi/3000*0.64,d.rotor.blades)
    if d.rotor2 then turn("spin2",c.rpm*d.rotor2.rpm*pi/3000*0.64,d.rotor2.blades) end
    if d.tail then turn("spinT",c.rpm*d.tail.rpm*pi/3000*0.18,d.tail.blades) end
  elseif d.prop then turn("spinP",c.rpmP*Motion.profile(d).prop/100,3)
  else
    turn("spinJ",(0.12+math.min(c.rpm,110)/100)*7.6,18)
    if d.fanEng then turn("spinF",c.rpmF*0.1125,14) end
  end
  AM.pose(v.M, v.cf, c, clock)
  G.stepAirFx(dt)
  local mode = off and "断油滑行" or (c.jetPower or 0) > 100.65 and "加力" or high > 0.9 and "高功率" or "巡航"
  status.Text = string.format("%s    %3d%%     /     %s", mode,math.floor(c.rpm+0.5),v.M.imported and "导入模型" or "零件模型")
  line.Size = UDim2.fromOffset(math.max(2,704*math.min(1,c.rpm/(d.ab and 130 or 100))),2)
end)

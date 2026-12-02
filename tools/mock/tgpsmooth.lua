-- Pod tracking under coarse, uneven network updates. Run with tools/mock/run.py.
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V, CF, Enum = T.R, T.V3, T.CF, T.Enum
-- This regression exercises rendering and input, so the terrain bake is skipped.
local runScript = R.runScript
R.runScript = function(script, ...)
  local terrain = R.services.ReplicatedStorage:FindFirstChild("MapHoggar")
  if terrain and not terrain:GetAttribute("CameraFixture") then
    local source, count = terrain.Source:gsub("local function natH%(x, z%)", "local function natH(x, z) do return PLAIN end", 1)
    if count == 0 then   -- 阿哈加尔第三版（12-01 夜）：高度函数换了名字（整张图一张面：heightAt）
      source, count = terrain.Source:gsub("local function heightAt%(x, z%)", "local function heightAt(x, z) do return PLAIN end", 1)
    end
    assert(count == 1)
    terrain.Source = source
    terrain:SetAttribute("CameraFixture", true)
  end
  local world = script:FindFirstChild("World")
  if world then
    local source, count = world.Source:gsub("function World.build%(G%)", "function World.build(G) do G.worldReady = true return end", 1)
    assert(count == 1)
    world.Source = source
  end
  return runScript(script, ...)
end
T.mapName = "hoggar"
T.wtMode, T.matchMode = true, true
local G = T.boot()
G.fortsHold, G.aiVehOff = true, true
G.Config.Bots.minPerTeam = 0
G.Map.height, G.Map.ground = function() return 0 end, function() return 0 end
R.terrainHeight = G.Map.height
local me = T.join("P1", 7631, true)
local C, P = T.C, G.P[me]
R.run(0.3)
T.act("testDrive", "us_ah64e")
T.runUntil(function() return C.fly and C.fly.pilot end, 30)
T.check(C.fly ~= nil, "正常试飞入口进入阿帕奇")
if not C.fly then T.summary() return end
local st = C.fly
local own = P.vehicle
local origin = st.cf.Position + V(0, 900, 0)
G.moveEnt(own, CF(origin))
local hold = R.Heartbeat:Connect(function()
  st.cf, st.vel, st.hv = CF(origin), V(), V()
  st.ground, st.hover, st.rpm = false, true, 100
end)
local anchor = origin + V(0, -300, -1800)
local tank = G.newVehicle("def", "t72b3", CF(anchor))
local model, root = tank.model, tank.root
local start = root.CFrame
R.run(0.25)
T.tap(Enum.KeyCode.P)
R.run(0.2)
st.tgp = { p = root.CFrame.Position, maskT = 0 }
R.run(0.1)
T.tap(Enum.KeyCode.Y)
R.run(0.1)
T.check(st.tgp and st.tgp.em == model, "通过吊舱锁定键锁住载具")
if not (st.tgp and st.tgp.em == model) then T.summary() return end
st.zoom = 30
R.run(1)
local camera = R.workspace.CurrentCamera
local box = me.PlayerGui:FindFirstChild("TrackBox", true)
local function pixelError()
  local view = C.views[model]
  if not view then return math.huge, math.huge end
  local p = camera:WorldToViewportPoint(view.cf.Position)
  local vp = camera.ViewportSize
  local center = ((p.X - vp.X / 2) ^ 2 + (p.Y - vp.Y / 2) ^ 2) ^ 0.5
  local frame = box and ((p.X - box.Position.X.Offset) ^ 2 + (p.Y - box.Position.Y.Offset) ^ 2) ^ 0.5 or math.huge
  return center, frame
end
local gaps = { 0.08, 0.14, 0.07, 0.11 }
local onlyRate = tonumber(TEST_ARGS:match("hz=(%d+)"))
for _, hz in ipairs(onlyRate and { onlyRate } or { 30, 60, 120 }) do
  local dt = 1 / hz
  local t, nextUpdate, packet = 0, 0, 0
  local maxCenter, maxBox = 0, 0
  while t < 2.8 do
    if t >= nextUpdate then
      packet = packet + 1
      nextUpdate = t + gaps[(packet - 1) % #gaps + 1]
      local x = t < 1.2 and t * 65 or (t < 1.7 and 78 or 78 - (t - 1.7) * 55)
      root.CFrame = start + V(x, 0, math.sin(t) * 18)
    end
    R.run(dt, dt)
    if t > 0.4 then
      local c, b = pixelError()
      maxCenter, maxBox = math.max(maxCenter, c), math.max(maxBox, b)
    end
    t = t + dt
  end
  T.check(st.tgp and st.tgp.em == model and maxCenter < 0.5 and maxBox < 0.5,
    string.format("%d FPS，30 倍镜，启停转弯和不等间隔更新，准心偏差 %.2f 像素，框偏差 %.2f 像素", hz, maxCenter, maxBox))
end
-- The server still receives the current simulation position.
T.check(st.tgp and (st.tgp.p - root.CFrame.Position).Magnitude < 0.01, "推演瞄准点仍跟着载具当前的位置")
st.zoom, st.zoomS, st.fov = 2, 2, 35
camera.FieldOfView = 35
R.run(0.1)
T.check(C.views[model].farPut == false, "远处锁定载具逐帧摆放")
local last = C.views[model].cf.Position
T.tap(Enum.KeyCode.Y)
R.run(0.1)
T.check(st.tgp and not st.tgp.em and (st.tgp.p - last).Magnitude < 0.1, "解锁后停在最后看到的位置")
-- Acquire the vehicle from its visible pose while its server root is ahead.
root.CFrame = root.CFrame + V(15, 0, 0)
st.tgp = { p = C.views[model].cf.Position, maskT = 0 }
R.run(1 / 60)
T.tap(Enum.KeyCode.Y)
R.run(1 / 60)
T.check(st.tgp and st.tgp.em == model, "重新锁定屏幕上显示的载具")
R.mouseDelta = R.Vector2.new(10, 0)
R.run(1 / 60)
T.check(st.tgp == nil or st.tgp.em == nil, "鼠标移开立即交还手动操控")
st.tgp = { p = root.CFrame.Position, em = model, id = tank.id, maskT = 0 }
R.run(0.1)
last = C.views[model].cf.Position
G.removeEnt(tank)
R.run(0.1)
T.check(st.tgp and not st.tgp.em and (st.tgp.p - last).Magnitude < 0.1, "目标移除后平稳停在最后显示的位置")
T.tap(Enum.KeyCode.P)
T.check(not st.eo, "退出吊舱")
hold:Disconnect()
T.check(#R.errors == 0, "无运行时错误")
T.summary()

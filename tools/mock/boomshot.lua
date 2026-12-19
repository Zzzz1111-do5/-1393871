-- 一次坦克殉爆的画面导出来（模拟器，不是游戏截图）：
--   python3 tools/mock/run.py tools/mock/boomshot.lua out=<文件.json> [veh=t90m] [why=ammo] [dist=150] [secs=12] [at=0.04,0.15,0.45,1.1,3,9]
--   这边没有 Roblox 的渲染器，特效长什么样看不到。这个脚本把一辆坦克被打爆那十几秒里的东西记下来：
--     · 每个粒子发射器每一次喷（什么时候、在哪、朝哪、几颗、当时的全部参数——Emit 和常喷的 Rate 都算）
--     · 每盏点光源每一帧多亮
--     · at= 那几个时刻（从炸开那一下算起，秒）附近所有零件的形状 / 位置 / 颜色（车、掀飞的炮塔、碎块、周围的东西）
--     · 碎块、负重轮是物理零件，模拟器里不会动：记下出生的位置和速度，出图的时候按抛物线摆（重力照 WreckFx 的 45 格 / 秒²）
--   tools/mock/boom_render.py 照 Roblox 粒子的规则（寿命、初速、散开角、阻力、加速度、大小 / 透明度 / 颜色曲线、发光混合）重放、画成图。
--   贴图是照自带贴图的样子仿的，车是模拟器里零件拼的替身——看的是火球多大、什么颜色、烟怎么起、什么时候出什么，不是游戏里的一帧。
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3, CF = T.R, T.V3, T.CF
local VEH = TEST_ARGS:match("veh=(%w+)") or "t90m"
local WHY = TEST_ARGS:match("why=(%a+)") or "ammo"
local OUT = TEST_ARGS:match("out=(%S+)")
local DIST = tonumber(TEST_ARGS:match("dist=([%d%.]+)") or "") or 150
local SECS = tonumber(TEST_ARGS:match("secs=([%d%.]+)") or "") or 12
local AT = {}
for s in (TEST_ARGS:match("at=([%d%.,]+)") or "0.04,0.15,0.45,1.1,3,9"):gmatch("[%d%.]+") do AT[#AT + 1] = tonumber(s) end
table.sort(AT)
if not OUT then error("要给 out=<文件.json>") end

local G = T.boot()
G.Config.Wt = G.Config.Wt or {}
G.Config.Wt.wreckKeep = 600
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
if G.botsClear then G.botsClear() end
local me = T.join("P1", 8301, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 30)
local P = G.P[me]
P.team = "def"
me.Team = G.TEAM.def
me.Neutral = false
me:SetAttribute("Side", "def")
G.pushOne(P)
R.run(1)
local C = T.C
if C.menuShown and C.menuShown() then C.menuEnter() end
T.actAs(me, "deploy", "rifle", "camp")
R.run(1.5)
local VD = R.require(R.services.ReplicatedStorage:FindFirstChild("VehDefs"))
local WD = R.require(R.services.ReplicatedStorage:FindFirstChild("WtDamage"))
local Map = G.Map
local def = VD.get(VEH)
local cam = R.workspace.CurrentCamera
local hp = cam.CFrame.Position
local function spot(r)
  for k = 0, 35 do
    local a = k / 36 * math.pi * 2
    local x, z = hp.X + math.cos(a) * r, hp.Z + math.sin(a) * r
    if Map.isLand(x, z) and Map.slope(x, z) < 0.12 then return x, z end
  end
  return hp.X + r, hp.Z
end
local bx, bz = spot(DIST)
local e = G.newVehicle("atk", VEH, G.vehBaseAt(def, bx, bz, V3(0, 0, -1)))
R.run(1.5)
local st = C.wreckStat
local fxF = R.workspace:FindFirstChild("ClientFx")
local gy = Map.height(bx, bz)
local center = V3(bx, gy, bz)

------------------------------------------------------------ 写 JSON
local function num(v)
  if v ~= v or v == math.huge or v == -math.huge then return "0" end
  if v == math.floor(v) and math.abs(v) < 1e9 then return string.format("%d", v) end
  return (string.format("%.4f", v):gsub("0+$", ""):gsub("%.$", ""))
end
local function arr(t)
  local o = {}
  for i = 1, #t do o[i] = num(t[i]) end
  return "[" .. table.concat(o, ",") .. "]"
end
local function str(s) return '"' .. tostring(s):gsub('[\\"]', ""):gsub("%c", " ") .. '"' end
local function cfArr(cf) return arr({ cf:GetComponents() }) end
local function nseq(s)
  local o = {}
  for _, k in ipairs(s.Keypoints) do o[#o + 1] = k.Time; o[#o + 1] = k.Value; o[#o + 1] = k.Envelope or 0 end
  return arr(o)
end
local function cseq(s)
  local o = {}
  for _, k in ipairs(s.Keypoints) do o[#o + 1] = k.Time; o[#o + 1] = k.Value.R; o[#o + 1] = k.Value.G; o[#o + 1] = k.Value.B end
  return arr(o)
end
local function try(f, d)
  local ok, v = pcall(f)
  if ok and v ~= nil then return v end
  return d
end

------------------------------------------------------------ 记粒子
local tNow = 0
local props, propIdx = {}, {}
local events = {}
local ballId = {}   -- 物理零件（碎块、负重轮）→ 编号
local function worldOf(o)   -- 发射器挂在哪：零件（出生在它的体积里）或者附着点（一个点）
  local p = o.Parent
  if not p then return nil end
  if p:IsA("BasePart") then return p.CFrame, p.Size, p end
  if p:IsA("Attachment") then
    local pp = p.Parent
    local base = (pp and pp:IsA("BasePart")) and pp.CFrame or CF()
    return base * p.CFrame, V3(0, 0, 0), pp
  end
  return nil
end
local function propOf(o)
  local s = table.concat({
    '{"name":', str(o.Name), ',"host":', str(o.Parent and o.Parent.Name or ""), ',"tex":', str(o.Texture),
    ',"life":', arr({ o.Lifetime.Min, o.Lifetime.Max }), ',"speed":', arr({ o.Speed.Min, o.Speed.Max }),
    ',"spread":', arr({ o.SpreadAngle.X, o.SpreadAngle.Y }), ',"size":', nseq(o.Size), ',"tr":', nseq(o.Transparency),
    ',"col":', cseq(o.Color), ',"rot":', arr({ o.Rotation.Min, o.Rotation.Max }), ',"rs":', arr({ o.RotSpeed.Min, o.RotSpeed.Max }),
    ',"acc":', arr({ o.Acceleration.X, o.Acceleration.Y, o.Acceleration.Z }), ',"drag":', num(o.Drag), ',"dir":', str(o.EmissionDirection.Name),
    ',"le":', num(o.LightEmission), ',"li":', num(o.LightInfluence), ',"bright":', num(o.Brightness), ',"zo":', num(o.ZOffset),
    ',"ori":', str(o.Orientation.Name), ',"squash":', nseq(o.Squash), ',"shape":', str(o.Shape.Name), ',"style":', str(o.ShapeStyle.Name),
    ',"inout":', str(o.ShapeInOut.Name), ',"partial":', num(o.ShapePartial), ',"locked":', o.LockedToPart and "1" or "0",
    ',"ts":', num(o.TimeScale), ',"wind":', o.WindAffectsDrag and "1" or "0", "}" })
  local i = propIdx[s]
  if not i then
    props[#props + 1] = s
    i = #props
    propIdx[s] = i
  end
  return i
end
local function logEmit(o, n, rate)
  if n <= 0 or rawget(o, "_dead") or not o:IsDescendantOf(R.workspace) then return end
  local cf, sz, host = worldOf(o)
  if not cf or (cf.Position - center).Magnitude > 600 then return end
  local c = { cf:GetComponents() }
  local bid = 0
  local h = host
  while h and bid == 0 do
    bid = ballId[h] or 0
    h = h.Parent
  end
  events[#events + 1] = arr({ tNow, propOf(o) - 1, n, rate and 1 or 0, bid, c[1], c[2], c[3], c[4], c[5], c[6], c[7], c[8], c[9], c[10], c[11], c[12], sz.X, sz.Y, sz.Z })
end
R.peLog = function(o, n) logEmit(o, n, false) end
local acc = {}
local function sampleRates(dt)
  for pe in pairs(R.pes) do
    if not rawget(pe, "_dead") and pe.Enabled and pe.Rate > 0 then
      local a = (acc[pe] or 0) + pe.Rate * dt
      local n = math.floor(a)
      acc[pe] = a - n
      if n > 0 then logEmit(pe, n, true) end
    end
  end
end

------------------------------------------------------------ 物理零件（碎块、负重轮）、它们拖的烟带、灯、场景
local balls, trails = {}, {}
local function scanBalls()
  if not fxF then return end
  for _, p in ipairs(fxF:GetDescendants()) do
    if p:IsA("BasePart") and not ballId[p] and not p.Anchored then
      local v = try(function() return p.AssemblyLinearVelocity end, V3(0, 0, 0))
      if v.Magnitude > 1 then
        local w = try(function() return p.AssemblyAngularVelocity end, V3(0, 0, 0))
        local c = p.Color
        balls[#balls + 1] = table.concat({ '{"t":', num(tNow), ',"cf":', cfArr(p.CFrame), ',"v":', arr({ v.X, v.Y, v.Z }), ',"w":', arr({ w.X, w.Y, w.Z }),
          ',"z":', arr({ p.Size.X, p.Size.Y, p.Size.Z }), ',"c":', arr({ c.R * 255, c.G * 255, c.B * 255 }), ',"k":', str((p.ClassName == "Part") and p.Shape.Name or p.ClassName),
          ',"m":', str(p.Material.Name), "}" })
        ballId[p] = #balls
        for _, d in ipairs(p:GetDescendants()) do
          if d:IsA("Trail") and d.Enabled then
            local a0, a1 = d.Attachment0, d.Attachment1
            local w0 = (a0 and a1) and (a0.Position - a1.Position).Magnitude or 1
            trails[#trails + 1] = table.concat({ '{"ball":', num(#balls), ',"life":', num(d.Lifetime), ',"w":', num(w0), ',"ws":', nseq(d.WidthScale),
              ',"tr":', nseq(d.Transparency), ',"col":', cseq(d.Color), ',"tex":', str(d.Texture), ',"le":', num(d.LightEmission), "}" })
          end
        end
      end
    end
  end
end
local lights = {}
local function scanLights()
  local function one(root)
    if not root then return end
    for _, d in ipairs(root:GetDescendants()) do
      if d:IsA("PointLight") and d.Enabled and d.Brightness > 0.02 then
        local p = d.Parent
        local pos = p and (p:IsA("Attachment") and p.WorldPosition or (p:IsA("BasePart") and p.Position)) or nil
        if pos and (pos - center).Magnitude < 600 then
          local c = d.Color
          lights[#lights + 1] = arr({ tNow, pos.X, pos.Y, pos.Z, d.Range, d.Brightness, c.R, c.G, c.B })
        end
      end
    end
  end
  one(fxF)
  one(e.model)
  for em, vv in pairs(C.views or {}) do
    if em == e.model and vv.M and vv.M.model then one(vv.M.model) end
  end
end
local camMoved = nil
local scenes = {}
local function scene(tRel)
  local parts = {}
  for _, p in ipairs(R.workspace:GetDescendants()) do
    if p:IsA("BasePart") and p.Transparency < 0.97 and not ballId[p] then
      local ok, pos = pcall(function() return p.Position end)
      if ok and (pos - center).Magnitude < 420 then
        local mesh = p:FindFirstChildOfClass("SpecialMesh")
        local k = p.ClassName
        if k == "Part" then k = p.Shape.Name end
        local c = p.Color
        parts[#parts + 1] = table.concat({ '{"k":', str(k), ',"z":', arr({ p.Size.X, p.Size.Y, p.Size.Z }), ',"f":', cfArr(p.CFrame),
          ',"c":', arr({ math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5) }), ',"t":', num(p.Transparency),
          ',"m":', str(p.Material.Name), mesh and (',"mesh":' .. str(mesh.MeshType.Name)) or "",
          ((pos - center).Magnitude < 60) and ',"near":1' or "", "}" })
      end
    end
  end
  scenes[#scenes + 1] = '{"t":' .. num(tRel) .. ',"parts":[' .. table.concat(parts, ",") .. "]}"
  return #parts
end

------------------------------------------------------------ 打爆、一帧一帧记
-- 镜头摆到车旁边（进局以后模拟器的镜头停在几百格高的地方：离得远特效按远近分档少画——400 格内才是全套）
local camCF = R.CFrame.lookAt(center + V3(-128, 30, 62), center + V3(0, 9, 0))
local function holdCam() cam.CFrame = camCF end
local DT = 1 / 60
local function step()
  holdCam()
  R.step(DT)
  if (cam.CFrame.Position - camCF.Position).Magnitude > 1 then camMoved = (camMoved or 0) + 1 end
  holdCam()
  tNow = tNow + DT
  sampleRates(DT)
  scanBalls()
  scanLights()
end
holdCam()
R.step(DT)
holdCam()
local big0 = st and st.big or 0
e.model:SetAttribute("WtWhy", WHY)
e.wtWhy = WHY
G.wtRaw = true
G.damageEnt(e, 1e9, nil)
G.wtRaw = false
local tBoom = nil
for _ = 1, math.ceil(20 / DT) do   -- 转盘弹药的车先烧几秒再炸：等到大火球那一下
  step()
  if st and st.big > big0 then tBoom = tNow break end
end
if not tBoom then
  tBoom = tNow
  print("没等到大火球（" .. WHY .. "）：按现在算")
end
local ai = 1
local n0 = 0
while tNow - tBoom < SECS do
  step()
  while AT[ai] and tNow - tBoom >= AT[ai] do
    n0 = scene(AT[ai])
    ai = ai + 1
  end
end
R.peLog = nil

local hull = nil
for em, vv in pairs(C.views or {}) do
  if em == e.model and vv.hullF then hull = vv.hullF end
end
local f = assert(io.open(OUT, "w"))
f:write('{"veh":', str(VEH), ',"why":', str(WHY), ',"style":', str(st and st.last or ""), ',"tBoom":', num(tBoom), ',"secs":', num(SECS), ',"gy":', num(gy),
  ',"center":', arr({ center.X, center.Y, center.Z }), ',"hull":', hull and cfArr(hull) or "null", ',"L":', num(def.L), ',"W":', num(def.W),
  ',"cam":', cfArr(cam.CFrame), ',"gravity":', num(R.workspace.Gravity), ',"geff":45',
  ',"props":[', table.concat(props, ","), '],"events":[', table.concat(events, ","), '],"lights":[', table.concat(lights, ","),
  '],"balls":[', table.concat(balls, ","), '],"trails":[', table.concat(trails, ","), '],"scenes":[', table.concat(scenes, ","), "]}")
f:close()
print(string.format("%s（%s，样子 %s）：炸开在第 %.2f 秒；发射器配置 %d 种、喷了 %d 次、灯 %d 笔、物理零件 %d 块（烟带 %d 条）、场景 %d 张（最后一张 %d 个零件）",
  VEH, WHY, tostring(st and st.last), tBoom, #props, #events, #lights, #balls, #trails, #scenes, n0))
if camMoved then print("注意：镜头被别的脚本挪开过 " .. camMoved .. " 帧（远近分档可能按别的距离算了）") end
print("写到 " .. OUT)

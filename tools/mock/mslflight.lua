-- 每型导弹照真弹飞（模拟器）：python3 tools/mock/run.py tools/mock/mslflight.lua
--   用户 12-03「你去查询一下每个导弹的轨迹」「吊舱视角要能清晰看到导弹 尾焰 轨迹 自转等」「激光制导导弹跟战雷一样 整套机制」「我需要完美还原」
--   ① 数据（AirDefs.FLIGHT）：滚转弹体的照真转速、滚转稳定的不转；指令 / 驾束弹有螺旋；陶式有氙灯信标；地狱火抬高弹道
--   ② 画出来：突击转着飞、绕瞄准线打螺旋（半径慢慢收）；空空弹不转；远处有喷口亮点、烟线，发动机烧完亮点灭；信标从后面看得见
--   ③ 地狱火抬高弹道：打五公里外的照射点——中段比直线高出一截、末段压下来、打中照射点；近距离不抬
--   ④ 激光告警：照射自带告警器的车（T-90A）一照上就报；没有告警器的车（T-72B3）不报
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3, CF, Enum = T.R, T.V3, T.CF, T.Enum
local check = T.check
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 6611, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 60)
local P = G.P[me]
P.team = "def"
me.Team = G.TEAM.def
me.Neutral = false
me:SetAttribute("Side", "def")
G.pushOne(P)
R.run(1)
local C = T.C
G.allowInfantry = true
if C.menuShown and C.menuShown() then C.menuEnter() end
T.runUntil(function() return G.round.phase == "battle" end, 120)
T.actAs(me, "deploy", "rifle", "base")
R.run(2)
local AD = R.require(R.services.ReplicatedStorage:FindFirstChild("AirDefs"))
local VD = R.require(R.services.ReplicatedStorage:FindFirstChild("VehDefs"))
local M = AD.M

print("① 数据：每型怎么飞")
local F = AD.flightOf
check(F("agm114").roll == 0 and F("agm114").loft == 9 and AD.W.agm114.loft == 9, "地狱火：滚转稳定、抬高弹道 9°")
check(F("aim9l").roll == 0 and F("aim120").roll == 0 and F("r73").roll == 0 and F("pl15").roll == 0, "空空弹（响尾蛇、AIM-120、R-73、霹雳-15）滚转稳定：不转")
check(F("malyutka").roll == 8.5 and F("hj73").roll == 8.5, "婴儿 / 红箭-73：每秒 8.5 圈")
check(F("milan").roll == 12 and F("konkurs").roll == 6, "米兰每秒 12 圈、竞技 6 圈")
check(F("aim92").roll > 5 and F("igla").roll > 5 and F("sfim92").roll > 5, "毒刺、针：滚转弹体")
check(F("tow").roll == 0 and F("tow").beacon == "xenon" and F("tow2").beacon == "xenon", "陶式：不转、弹尾氙灯信标")
check(F("shturm").helix ~= nil and F("ataka").helix ~= nil and F("vikhr").helix ~= nil and F("kornet").helix ~= nil, "突击、攻击、旋风、短号：绕瞄准线打螺旋")
check(F("vikhr").beacon == nil and F("kornet").beacon == nil, "驾束弹没有弹尾信标")
check(F("hydra").roll >= 10 and F("s8").roll >= 10, "火箭弹靠尾翼转起来")

local gy = math.max(G.Map.ground(0, 0), 0)
local p0 = V3(0, gy + 900, 0)
local heli = G.spawnAircraft("def", "ah64e", CF(p0.X, p0.Y, p0.Z), nil, P)
P.char:PivotTo(CF(p0.X + 4, p0.Y, p0.Z))
T.act("enterVeh", heli.id)
R.run(0.3)
local st = C.fly
check(st ~= nil and st.pilot, "坐进 AH-64")
if not st then T.summary() return end
st.ground = false
local hold = R.Heartbeat:Connect(function()
  if C.fly then
    C.fly.cf = R.CFrame.lookAt(p0, p0 + V3(0, 0, -1))
    C.fly.vel, C.fly.hv, C.fly.vy = V3(0, 0, 0), V3(0, 0, 0), 0
  end
end)
R.run(0.5)
local cam = R.services.Workspace.CurrentCamera
local function fire(w, aimPt, vel, from)
  return G.launch({ kind = "missile", pos = from or (p0 + V3(0, -6, -30)), vel = vel or V3(0, 0, -200), w = w, src = { P = P, team = "def", name = "P1" }, ignore = { heli.model },
    life = 40, step = G.airGuideMissile, age = 0, byEnt = heli.id, aimPt = aimPt })
end

print("② 画出来：自转、螺旋、远处的亮点和烟线、信标")
do
  local s1 = fire(AD.W.shturm, p0 + V3(0, -300, -9000))
  local s2 = fire(AD.W.aim9l, p0 + V3(200, 0, -30000))
  R.run(0.25)
  local f1, f2 = C.flyingShots[s1.id], C.flyingShots[s2.id]
  check(f1 ~= nil and f1.spin ~= nil and math.abs(f1.spin / (2 * math.pi) - 8) < 0.01, string.format("突击每秒 %.1f 圈", f1 and (f1.spin or 0) / (2 * math.pi) or 0))
  check(f2 ~= nil and f2.spin == nil, "响尾蛇不转")
  check(f1 ~= nil and f1.helix ~= nil, "突击带螺旋")
  -- 螺旋：弹体中心离真弹道的距离（模型第一块零件的位置 − s.p，去掉沿弹轴的那份）
  local function offAxis(f)
    local c = V3(0, 0, 0)
    for _, q in ipairs(f.wm.parts) do c = c + q.Position end
    c = c / #f.wm.parts
    local d = c - f.p
    local u = f.v.Unit
    return (d - u * d:Dot(u)).Magnitude
  end
  R.run(0.5)
  f1 = C.flyingShots[s1.id]
  local o1 = f1 and offAxis(f1) or 0
  check(o1 > 1.5 and o1 < 6, string.format("出筒半秒多：离瞄准线 %.1f 格（约 %.1f 米）", o1, o1 / M))
  R.run(6)
  f1 = C.flyingShots[s1.id]
  local o2 = f1 and offAxis(f1) or 0
  check(f1 == nil or (o2 < o1 * 0.6 and o2 > 0.3), string.format("飞了六秒：螺旋收小了（%.1f 格）", o2))
  -- 远处的亮点、烟线
  local s3 = fire(AD.W.agm114, p0 + V3(0, -850, -16000))
  R.run(0.3)
  local f3 = C.flyingShots[s3.id]
  local far = f3 and f3.far
  check(far ~= nil and far.flame ~= nil and far.rope ~= nil and #far.rope.trails >= 1, "导弹带着远处用的喷口亮点、烟绳（12-05：MslSmoke.rope 换掉了原来那条细线）")
  if far and far.rope then
    local okW = true
    for _, tr in ipairs(far.rope.trails) do
      for _, k in ipairs(tr.WidthScale.Keypoints) do if k.Value > 1 + 1e-6 then okW = false end end
    end
    check(okW and far.rope.cls == AD.smokeOf(AD.W.agm114, 0), "烟绳按这一型的烟（" .. tostring(far.rope.cls) .. "），宽度倍数都不超过 1")
  end
  if far then
    local dist = (f3.p - cam.CFrame.Position).Magnitude
    check(dist < 500 and far.flame.Enabled == false, string.format("离镜头近（%.0f 格）：不画亮点（有粒子的尾焰）", dist))
    T.runUntil(function() local f = C.flyingShots[s3.id] return f == nil or (f.p - cam.CFrame.Position).Magnitude > 700 end, 6)
    f3 = C.flyingShots[s3.id]
    if f3 then
      R.run(0.1)
      local burning = f3.t < (AD.W.agm114.burn or 3)
      check(f3.far.flame.Enabled == burning and (not burning or f3.far.flame.Size.X.Offset >= 4), string.format("飞远了（%.0f 格）、发动机%s：亮点%s", (f3.p - cam.CFrame.Position).Magnitude,
        burning and "烧着" or "烧完了", f3.far.flame.Enabled and "亮着（" .. f3.far.flame.Size.X.Offset .. " 像素）" or "灭了"))
      check(f3.far.rope.on == burning and f3.far.rope.trails[1].Enabled == burning, "烟绳跟着发动机开关")
      T.runUntil(function() local f = C.flyingShots[s3.id] return f == nil or f.t > (AD.W.agm114.burn or 3) + 0.5 end, 8)
      f3 = C.flyingShots[s3.id]
      if f3 then check(f3.far.flame.Enabled == false and f3.far.rope.on == false, "发动机烧完：亮点灭、不再拖烟") end
    end
  end
  -- 信标：陶式从后面看得见
  local s4 = fire(AD.W.tow, p0 + V3(0, -200, -9000))
  R.run(1.0)
  local f4 = C.flyingShots[s4.id]
  check(f4 ~= nil and f4.far ~= nil and f4.far.beacon ~= nil, "陶式带弹尾信标")
  if f4 and f4.far and f4.far.beacon then
    local seen = false
    for _ = 1, 12 do
      R.run(1 / 30, 1 / 30)
      if f4.far.beacon.Enabled then seen = true end
    end
    check(seen, "从后面看：信标亮（一闪一闪）")
  end
  s1.life, s2.life, s3.life, s4.life = 0, 0, 0, 0
  R.run(0.3)
end

print("③ 地狱火抬高弹道")
do
  local tgt = V3(0, G.Map.ground(0, -5000 * M) + 2, -5000 * M)
  local from = p0 + V3(0, -6, -30)
  local s = fire(AD.W.agm114, tgt, V3(0, 0, -60), from)
  local apex, hitP, minD = -math.huge, nil, math.huge
  local lineLen = (tgt - from).Magnitude
  local u = (tgt - from).Unit
  local diveAng = nil
  local boom0 = G.explode
  G.explode = function(p, w2, ...)
    if w2 == AD.W.agm114 then hitP = p end
    return boom0(p, w2, ...)
  end
  local function laseAt(p) R.as("server", function() G.airLase(heli, p, nil) end) end   -- 激光弹要一直照着才制导
  for i = 1, 40 * 30 do
    if i % 5 == 1 then laseAt(tgt) end
    R.run(1 / 30, 1 / 30)
    if hitP or not s.pos then break end
    local d = s.pos - from
    local along = d:Dot(u)
    local above = (d - u * along).Y   -- 比发射点到目标的直线高出多少
    if along > 0 and along < lineLen then apex = math.max(apex, above) end
    local left = (tgt - s.pos).Magnitude
    if left < 900 and left > 300 and s.vel and s.vel.Magnitude > 1 then
      local los = -math.deg(math.asin(u.Y))
      diveAng = -math.deg(math.asin(s.vel.Unit.Y)) - los   -- 末段比直线陡多少度
    end
    minD = math.min(minD, left)
  end
  G.explode = boom0
  check(apex > 60 * M and apex < 700 * M, string.format("中段比直线最多高出 %.0f 米", apex / M))
  check(hitP ~= nil and (hitP - tgt).Magnitude < 30, string.format("打中照射点（差 %.1f 格）", hitP and (hitP - tgt).Magnitude or minD))
  check(diveAng ~= nil and diveAng > 4, string.format("末段压下来：比直瞄陡 %.1f°", diveAng or 0))
  -- 近距离不抬
  local tgt2 = V3(0, G.Map.ground(0, -900 * M) + 2, -900 * M)
  local s2 = fire(AD.W.agm114, tgt2, V3(0, 0, -60), from)
  local apex2 = -math.huge
  local u2, len2 = (tgt2 - from).Unit, (tgt2 - from).Magnitude
  for i = 1, 15 * 30 do
    if i % 5 == 1 then laseAt(tgt2) end
    R.run(1 / 30, 1 / 30)
    if not s2.pos or s2.t > 14 then break end
    local d = s2.pos - from
    local along = d:Dot(u2)
    if along > 0 and along < len2 then apex2 = math.max(apex2, (d - u2 * along).Y) end
    if (tgt2 - s2.pos).Magnitude < 40 then break end
  end
  check(apex2 < 40 * M, string.format("九百米的近距离不抬高（最多高出直线 %.0f 米）", math.max(apex2, 0) / M))
  s2.life = 0
  R.run(0.3)
end

print("④ 激光告警：一照上就报（自带告警器的车）")
do
  local function tankAt(id, x, z)
    local d = VD.get(id)
    return G.newVehicle("atk", id, G.vehBaseAt(d, x, z, V3(0, 0, 1)))
  end
  local t90 = tankAt("t90a", 0, -1500)   -- 离得近一点、往下看得陡（三十度）：中间的沙丘挡不住激光
  local t72 = tankAt("t72b3", 200, -1500)
  R.run(0.5)
  check(t90 ~= nil and t72 ~= nil, "放了一辆 T-90A、一辆 T-72B3")
  if t90 and t72 then
    check(G.kitLwsOf(t90) ~= nil, "T-90A 自带激光告警（战雷资料卡 Support systems：LWS）")
    local kit72 = t72.def.kit
    check(G.kitLwsOf(t72) == nil or (kit72 and kit72.ew ~= nil), "T-72B3 没有激光告警（没装改装件时）")
    local n0 = G.lwsPings or 0
    R.as("server", function() G.airLase(heli, t72.root.CFrame.Position, t72.id) end)
    R.run(0.2)
    local n1 = G.lwsPings or 0
    if G.kitLwsOf(t72) == nil then check(n1 == n0, "照 T-72B3：不告警") end
    heli.lasePingT = 0
    R.as("server", function() G.airLase(heli, t90.root.CFrame.Position, t90.id) end)
    R.run(0.2)
    check((G.lwsPings or 0) == n1 + 1, "照 T-90A：马上告警（导弹还没发）")
    heli.lasePingT = 0
    R.as("server", function() G.airLase(heli, t90.root.CFrame.Position, t90.id) end)
    R.run(0.2)
    check((G.lwsPings or 0) == n1 + 1 and heli.lase ~= nil, "连着照：2.5 秒里只报一次")
    -- 没报车的 id、照在车旁边的地面点：也算照到它
    t90.lwsPingT, heli.lasePingT = 0, 0
    local rp = t90.root.CFrame.Position
    local near = V3(rp.X + 6, math.max(rp.Y, G.Map.ground(rp.X + 6, rp.Z + 4) + 3), rp.Z + 4)   -- 车旁的点（比地面高一点：模拟器的地形射线粗，贴着地面的点会被判成挡住）
    R.as("server", function() G.airLase(heli, near, nil) end)
    R.run(0.2)
    local inList = false
    for _, v in ipairs(G.vehicles or {}) do if v == t90 then inList = true end end
    check((G.lwsPings or 0) == n1 + 2, string.format("照射点落在车旁几格：也告警（服务器记着照射点 %s、车在 G.vehicles 里 %s、离照射点 %.1f 格）", tostring(heli.lase ~= nil),
      tostring(inList), (t90.root.CFrame.Position - near).Magnitude))
  end
end
hold:Disconnect()
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "))
T.summary()

-- 《赤桥雪谷》真人开车过桥（客户端 Drive.lua，模拟器）：python3 tools/mock/run.py tools/mock/vermilionbridge.lua [only=gap 只跑 ⑤]
--   桥的栏杆、桁架没有做成碰撞体（炮弹要能从杆件中间穿过去），车靠 Drive.lua 里「桥面上车角不探出桥边」那一条留在桥上：
--   ① 顺着桥开：一路在桥面上、车底贴着桥面，开得到对岸（桥头接着岸，不拦）
--   ② 在桥上对着桥边开（正对着 / 斜着）：到桥边停住——四个车角都还在桥面里，车身是正的（原来只看车身中心，半个车身悬在桥外）
--   ③ 停在桥边：倒车退得回来
--   ④ 三座桥都试一遍（石拱桥、钢桥、木栈桥，宽窄不一样）
--   ⑤ 桥炸断以后：从岸上往缺口开，顺着原来桥底下的岸坡下到水边停住（不会开进深水）
--   （模拟器的射线是一个个零件挨着试的，带着客户端开车很慢：这一项要跑半小时上下）
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3, CF = T.R, T.V3, T.CF
local Enum = R.Enum
local check = T.check
local VER
do
  local f = assert(io.open(SRC_DIR .. "/ReplicatedStorage/MapVermilion.lua"))
  VER = f:read("a"):match('Map%.TERRAIN_VER = "([^"]+)"')
  f:close()
end

T.mapName = "vermilion"
R.workspace.Terrain:SetAttribute("Baked", "vermilion|" .. tostring(VER))
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local KEY = "t72b3"
T.fakeImport(KEY)
local me = T.join("P1", 9971, true)
T.runUntil(function() return G.round ~= nil end, 30)
-- 这张图的地形是烘好的，开服一下就好：T.boot 还没来得及关匹配（G.matchOff），第一局就开在「匹配中」了——直接转进准备阶段
if G.round.phase == "queue" then G.round.phase, G.round.t0, G.round.prepEnds = "prep", R.clock(), R.clock() + 3 end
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
T.actAs(me, "deploy", "rifle", "base")
T.runUntil(function() return P.alive and P.char ~= nil end, 15)
T.runUntil(function() return G.round.phase == "battle" end, 200)
R.run(1)
check(P.alive and P.char ~= nil, "人出生了（" .. tostring(P.team) .. "，这一局 " .. tostring(G.round.phase) .. "）")
local RS = R.services.ReplicatedStorage
local VD = R.require(RS:FindFirstChild("VehDefs"))
local Map = G.Map
local CMap = C.Map
local def = VD.get(KEY)
check(def ~= nil and Map.VERMILION == true, "开的是赤桥雪谷，有 " .. KEY)

-- 车摆在钢桥西头的引桥上，人坐进去
local B2 = Map.BRIDGES[2]
local sx, sz = -B2.hx - 60, 0
local e = G.newVehicle("def", KEY, G.vehBaseAt(def, sx, sz, V3(1, 0, 0)))
R.run(0.5)
if me.Character then me.Character:PivotTo(CF(sx, Map.height(sx, sz) + 3, sz + def.W / 2 + 4)) end
R.run(0.3)
T.act("enterVeh", e.id)
R.run(1.2)
local st = C.drive
check(P.vehicle == e and st ~= nil, "坐进了 T-72B3（P.vehicle " .. tostring(P.vehicle and P.vehicle.def and P.vehicle.def.id) .. "，客户端 " .. tostring(st ~= nil) .. "）")
if not st then T.summary() return end

-- 朝 (dx, dz) 的车头角（Drive：车头 = (−sin yaw, 0, −cos yaw)）
local function yawTo(dx, dz) return math.atan2(-dx, -dz) end
local function place(x, z, yaw)
  R.as("client", function()
    local y = CMap.ground(x, z)
    st.pos = V3(x, y, z)
    st.yaw, st.travel = yaw, yaw
    st.speed, st.slL, st.yr = 0, 0, 0
    st.airS, st.sus, st.gY0, st.gVy, st.dropT = nil, nil, nil, 0, nil
    st.surf, st.surfT = nil, 0
  end)
  G.moveEnt(e, CF(x, Map.ground(x, z) + def.H / 2, z) * R.CFrame.Angles(0, yaw, 0))
  R.run(0.3)
end
-- 四个车角（照车头方向、车长车宽）
local function corners()
  local p, yaw = st.pos, st.yaw
  local fx, fz = -math.sin(yaw), -math.cos(yaw)
  local rx, rz = -fz, fx
  local out = {}
  for _, a in ipairs({ { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }) do
    out[#out + 1] = { p.X + fx * a[1] * def.L * 0.45 + rx * a[2] * def.W * 0.5, p.Z + fz * a[1] * def.L * 0.45 + rz * a[2] * def.W * 0.5 }
  end
  return out
end
local function allOnDeck(D)
  local worst = 0
  for _, c in ipairs(corners()) do
    worst = math.max(worst, math.abs(c[2] - D.z) - D.hz)
  end
  return worst <= 0.6, worst
end
local function drive(key, sec)
  T.key(key, true)
  R.run(sec)
  T.key(key, false)
  R.run(0.6)
end
local function upY() return e.root.CFrame.UpVector.Y end

local ONLY = TEST_ARGS:match("only=(%w+)")   -- only=gap：只跑 ③（带客户端开车在模拟器里慢，单改那一段的时候用）
if not ONLY then
print("① 顺着钢桥从西岸开到东岸")
place(sx, sz, yawTo(1, 0))
local maxOff, minUp, offDeck = 0, 1, 0
T.key(Enum.KeyCode.W, true)
for _ = 1, 400 do
  R.run(0.1)
  local p = st.pos
  if math.abs(p.X) < B2.hx then
    maxOff = math.max(maxOff, math.abs(p.Z))
    if not Map.deckAt(p.X, p.Z) then offDeck = offDeck + 1 end
    minUp = math.min(minUp, upY())
  end
  if p.X > B2.hx + 40 then break end
end
T.key(Enum.KeyCode.W, false)
R.run(1)
check(st.pos.X > B2.hx + 20, string.format("开到了东岸（x = %.0f，桥东头 %.0f）", st.pos.X, B2.hx))
check(offDeck == 0 and maxOff < 6 and minUp > 0.98, string.format("一路在桥面上、车身是正的（离中线最远 %.1f 格；车身最歪 %.3f）", maxOff, minUp))
local py = e.root.CFrame.Position.Y - def.H / 2
check(math.abs(py - Map.height(st.pos.X, st.pos.Z)) < 4, string.format("车底贴着地面（车底 %.1f、地面 %.1f）", py, Map.height(st.pos.X, st.pos.Z)))

print("② 在桥上对着桥边开")
for _, D in ipairs(Map.BRIDGES) do
  -- 正对着南边的桥边
  place(D.x - 60, D.z, yawTo(0, 1))
  drive(Enum.KeyCode.W, 6)
  local ok, worst = allOnDeck(D)
  local p = st.pos
  check(Map.deckAt(p.X, p.Z) ~= nil and ok and upY() > 0.98,
    string.format("%s：正对着桥边开，停在桥边里面（车身中心 z 偏 %.1f、桥面半宽 %.1f；车角最多探出 %.1f 格；车身 %.3f）", D.name, p.Z - D.z, D.hz, worst, upY()))
  check(math.abs((e.root.CFrame.Position.Y - def.H / 2) - D.y) < 3, string.format("%s：还在桥面的高度（车底 %.1f、桥面 %.1f）", D.name, e.root.CFrame.Position.Y - def.H / 2, D.y))
  -- 倒车退回来
  local z0 = st.pos.Z
  drive(Enum.KeyCode.S, 3)
  check(math.abs(st.pos.Z - D.z) < math.abs(z0 - D.z) - 2, string.format("%s：倒车退得回来（z 偏 %.1f → %.1f）", D.name, z0 - D.z, st.pos.Z - D.z))
  -- 斜着（往东北 35°）冲桥边
  place(D.x - 80, D.z, yawTo(0.82, -0.57))
  drive(Enum.KeyCode.W, 7)
  ok, worst = allOnDeck(D)
  p = st.pos
  check(Map.deckAt(p.X, p.Z) ~= nil and ok and upY() > 0.98,
    string.format("%s：斜着冲桥边也停在里面（车身中心 z 偏 %.1f；车角最多探出 %.1f 格；车身 %.3f）", D.name, p.Z - D.z, worst, upY()))
end

print("②′ 从桥旁边的岸坡上往桥底下开")
do
  -- 钢桥北边、西岸的坡上（地面比桥面低十几格）：往南对着桥开——车头不探进桥面那一块（不然车头照桥面的高度翘起来），停在桥边外面
  local gx = -200
  place(gx, -B2.hz - 45, yawTo(0, 1))
  local g0 = CMap.height(gx, -B2.hz - 45)
  local minUp2, topY2 = 1, -1e9
  T.key(Enum.KeyCode.W, true)
  for _ = 1, 60 do
    R.run(0.1)
    minUp2 = math.min(minUp2, upY())
    topY2 = math.max(topY2, e.root.CFrame.Position.Y - def.H / 2)
  end
  T.key(Enum.KeyCode.W, false)
  R.run(0.6)
  local q = st.pos
  check(g0 < B2.y - 8, string.format("那儿的地面比桥面低（%.1f / %.1f）", g0, B2.y))
  check(q.Z < -B2.hz - def.L * 0.4 and topY2 < B2.y - 5 and minUp2 > 0.85,
    string.format("停在桥边外面、没跳上桥面、没翘头（车身中心 z = %.1f，桥边 %.1f；车底最高 %.1f；车身最歪 %.2f）", q.Z, -B2.hz, topY2, minUp2))
end

end

print("③ 桥炸断以后往缺口开")
place(-B2.hx - 80, 0, yawTo(1, 0))
G.vpBridgeCollapse(2, nil)
R.run(1.5)
check(CMap.BRIDGE_DOWN[2] == true, "客户端也知道钢桥断了")
-- 桥面没了：桥头外面是原来桥底下的岸坡（下到水边），车能顺着坡开下去，到水边停住——不会开进深水
local minH = 1e9
T.key(Enum.KeyCode.W, true)
for _ = 1, 140 do
  R.run(0.1)
  minH = math.min(minH, CMap.height(st.pos.X, st.pos.Z))
end
T.key(Enum.KeyCode.W, false)
R.run(0.6)
local p = st.pos
check(p.X < -120 and minH > -2.6,
  string.format("往缺口开：顺着岸坡下到水边停住，没开进深水（停在 x = %.0f，那儿地面 %.1f；一路最低 %.1f）", p.X, CMap.height(p.X, p.Z), minH))
R.run(3)
check(P.vehicle == e and e.alive, string.format("车停在岸坡上好好的（没被当成悬在缺口上的车收掉；车底高 %.1f、地面 %.1f）",
  e.root.CFrame.Position.Y - def.H / 2, Map.height(e.root.CFrame.Position.X, e.root.CFrame.Position.Z)))

print("④ 没有报错")
T.summary()

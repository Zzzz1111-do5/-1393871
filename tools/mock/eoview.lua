-- 按 P 的光电视角（Client/Fly.lua setEO，12-01 用户「按p的视野和功能也没有实现」）：python3 tools/mock/run.py tools/mock/eoview.lua [id=z20]
--   开一架直升机悬在半空，前方一千五百格放一辆敌方坦克：
--   ① 按 P：进光电视角，一进去就是 4 倍（视场 17° 上下，不再是 1 倍 = 画面没变）；直升机自己的界面收起来
--   ② Z 一档档：4 → 8 → 16 → 30 → 4 倍；滚轮细调不小于 2 倍
--   ③ 十字对着坦克按 Y：锁车跟踪（POINT，st.tgp.em）——坦克开走、直升机挪动，镜头一直对着它；再按 Y 回到地面点（AREA）
--   ④ 十字挪到空地：瞄准点就定在地上那一点（AREA），直升机挪了照样看着那一点；悬停时按 Z 只变焦、直升机不往下掉
--   ⑤ V 换电视 / 白热 / 黑热；P 退出；没有报错
--   12-01 并入另一个会话的吊舱瞄准（Fly.lua 的 PD / st.tgp）：原来这里自己的一套 st.eoTrack 删了，锁车 / 地面点都按它的来
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check

local G = T.boot()
T.runUntil(function() return G.worldReady end, 120)
G.fortsHold = true
G.Config.Bots.minPerTeam = 0
local me = T.join("P1", 7601, true)
T.runUntil(function() return G.round and G.round.phase == "battle" end, 200)
local P = G.P[me]
local mySide = "atk"
P.team = mySide
me.Team = G.TEAM[mySide]
me.Neutral = false
me:SetAttribute("Side", mySide)
G.pushOne(P)
R.run(1)
local C = T.C
T.act("deploy", "rifle", G.Map.LANDONLY and "baseAir" or "af2")
R.run(2)
check(P.alive and me.Character ~= nil, "出生了")
local foeSide = "def"
local id = TEST_ARGS:match("id=(%w+)") or "z20"
local p0 = me.Character.HumanoidRootPart.Position
local x, z = p0.X, p0.Z
local cf = CF(x, math.max(G.Map.ground(x, z), 0) + 160, z)   -- 朝 −Z
local VD = R.require(R.services.ReplicatedStorage:FindFirstChild("VehDefs"))
local ft = G.Config.Vehicles[foeSide].tank[1]
-- 坦克摆在前方 1500 格：12-06 起石头摆法变了，挑一处四周 70 格没有石头、和直升机之间视线不被石头挡着的地方（原来正好摆在一块大圆石上）
local tx, tz = x - 160, z - 1500
do
  local Mp = G.Map
  local best = nil
  for k = 0, 40 do
    local a = k * 2.4
    local rr = (k == 0) and 0 or (40 + k * 18)
    local cx, cz = tx + math.cos(a) * rr, tz + math.sin(a) * rr
    local clear = not (Mp.rockAt and Mp.rockAt(cx, cz, 70))
    if clear and Mp.lineClear then
      clear = Mp.lineClear(V3(x, math.max(Mp.ground(x, z), 0) + 160, z), V3(cx, Mp.ground(cx, cz) + 6, cz), 8)
    end
    if clear then best = { cx, cz } break end
  end
  if best then tx, tz = best[1], best[2] end
end
local tank = G.newVehicle(foeSide, ft, G.vehBaseAt(VD.get(ft), tx, tz, V3(0, 0, 1)))
local e = G.spawnAircraft(mySide, id, cf, nil, P)
me.Character:PivotTo(cf * CF(4, 0, 0))
T.act("enterVeh", e.id)
R.run(0.3)
local st = C.fly
check(st ~= nil and st.pilot, "坐进 " .. id)
if st then
  st.ground = false
  st.rpm = 100
  st.hover = true
  st.hv = V3(0, 0, 0)
  st.vel = V3(0, 0, 0)
end
R.run(1.5)
local cam = R.workspace.CurrentCamera

print("① 按 P")
T.tap(R.Enum.KeyCode.P)
R.run(1)
st = C.fly
check(st and st.eo == true, "进了光电视角")
-- 12-06 夜照战雷：一进去是这一型光学的最小倍率（倍率范围按机型，C.podZr）；进去不会自己稳定
local zr = C.podZr()
check(st and math.abs(st.zoom - zr[1]) < 0.01, string.format("一进去是这型光学的最小倍率（%s，范围 %s～%s）", tostring(st and st.zoom), tostring(zr[1]), tostring(zr[2])))
check(st and st.tgp == nil, "进去没有自己稳定（吊舱跟着机体走）")
print(string.format("   视场 %.1f°", cam.FieldOfView))
check(cam.FieldOfView < 70 / zr[1] + 2, "画面真的放大了（视场 " .. string.format("%.1f", cam.FieldOfView) .. "°）")

print("② Z：在最小、最大倍率之间跳（战雷的变焦键；滚轮连续变）")
local seq = {}
for _ = 1, 4 do
  T.tap(R.Enum.KeyCode.Z)
  R.run(0.05)
  table.insert(seq, tostring(st.zoom))
end
print("   " .. table.concat(seq, " → "))
check(table.concat(seq, ",") == table.concat({ zr[2], zr[1], zr[2], zr[1] }, ","), "Z：最小 ↔ 最大（" .. table.concat(seq, " → ") .. "）")

print("③ 锁定跟踪坦克")
local function lookAt(p)
  local eye = cam.CFrame.Position
  local d = (p - eye).Unit
  st.eoYaw = math.atan2(-d.X, -d.Z)
  st.eoPitch = math.asin(d.Y)
  if st.tgp then st.tgpSlew = true else C.podRelFrom(d) end   -- 同挪鼠标：稳定着挪稳定点；没稳定挪的是相对机头的角度
end
local troot = tank and tank.root
check(troot ~= nil, "前方有一辆敌方坦克")
if troot then
  lookAt(troot.Position)
  R.run(0.3)
  lookAt(troot.Position)
  R.run(0.3)
  check(st.aimEnt ~= nil, "十字对着坦克：认出是一辆车（POINT）")
  T.tap(R.Enum.KeyCode.Y)
  R.run(0.2)
  check(st.tgp ~= nil and st.tgp.em ~= nil, "按 Y：锁车跟踪这辆坦克（POINT）")
  -- 坦克往旁边开两百格、直升机往前挪一百格：镜头照样对着它
  troot.CFrame = troot.CFrame + V3(200, 0, 60)
  st.cf = st.cf + V3(0, 0, -100)
  R.run(1)
  local dirT = (troot.Position - cam.CFrame.Position).Unit
  local off = math.deg(math.acos(math.max(-1, math.min(1, cam.CFrame.LookVector:Dot(dirT)))))
  print(string.format("   镜头和坦克方向差 %.2f°", off))
  check(off < 1.5, "坦克开走、直升机挪动：镜头一直对着它")
  T.tap(R.Enum.KeyCode.Y)
  R.run(0.2)
  check(st.tgp == nil, "再按 Y：放开（战雷：跟着车再按瞄准具稳定 = 解除稳定）")
end

print("④ 地面点（AREA）")
-- 挑一块从直升机上看得见的空地（12-01 夜：第三版地图是三百米高的沙丘，固定挑「右前方九百格」那一点可能在丘背后——
--   十字对着它打到的是前面的坡；也别挑在石头上）
local gp = nil
do
  local eye = st.cf.Position
  local function clear(b)
    for i = 1, 30 do
      local q = eye + (b - eye) * (i / 31)
      if G.Map.height(q.X, q.Z) > q.Y - 4 then return false end
    end
    return true
  end
  for _, o in ipairs({ { 300, -900 }, { 200, -700 }, { -300, -800 }, { 400, -600 }, { 0, -600 }, { -200, -500 }, { 150, -400 }, { -150, -350 }, { 0, -300 } }) do
    local gx, gz = x + o[1], z + o[2]
    local c = V3(gx, G.Map.ground(gx, gz), gz)
    if clear(c) and not (G.Map.rockAt and G.Map.rockAt(gx, gz, 60)) then
      gp = c
      break
    end
  end
end
check(gp ~= nil, "找到一块看得见的空地")
if not gp then gp = V3(x + 300, G.Map.ground(x + 300, z - 900), z - 900) end
lookAt(gp)
R.run(0.3)
lookAt(gp)
R.run(0.1)
T.tap(R.Enum.KeyCode.Y)   -- 战雷：十字对着空地按瞄准具稳定 → 相对地面稳定在这一点
R.run(0.2)
check(st.tgp ~= nil and st.tgp.em == nil and (st.tgp.p - gp).Magnitude < 60,
  string.format("十字对着空地按 Y：稳定在地上那一点（离它 %.0f 格）", st.tgp and (st.tgp.p - gp).Magnitude or -1))
local pt0 = st.tgp and st.tgp.p
st.cf = st.cf + V3(150, 0, 0)
R.run(1)
if pt0 then
  local dirP = (pt0 - cam.CFrame.Position).Unit
  local off = math.deg(math.acos(math.max(-1, math.min(1, cam.CFrame.LookVector:Dot(dirP)))))
  check(off < 1.5, string.format("直升机挪了：照样看着那一点（差 %.2f°）", off))
end
local y0 = st.cf.Position.Y
T.key(R.Enum.KeyCode.Z, true)
R.run(1.0)
T.key(R.Enum.KeyCode.Z, false)
R.run(0.2)
local dy = st.cf.Position.Y - y0
check(dy > -3, string.format("悬停时按住 Z 只变焦，直升机不往下掉（高度变了 %.1f 格）", dy))

print("⑤ 界面、模式、退出")
local gui = me.PlayerGui
local warn = nil
for _, d in ipairs(gui:GetDescendants()) do
  if d:IsA("TextLabel") and d.Name == "TgpWarn" then warn = d end
end
check(warn ~= nil, "吊舱画面里有转角 / 遮挡 / 距离的警告那一行（TgpWarn）")
local m0 = st.eoMode or 1
T.tap(R.Enum.KeyCode.V)
R.run(0.1)
check((st.eoMode or 1) ~= m0, "V 换电视 / 白热 / 黑热（" .. tostring(m0) .. " → " .. tostring(st.eoMode) .. "）")
T.tap(R.Enum.KeyCode.P)
R.run(0.5)
check(st.eo == false, "P 退出")
local errs = R.errors or {}
check(#errs == 0, "没有报错（" .. #errs .. "）" .. (errs[1] and ("：" .. tostring(errs[1]):sub(1, 300)) or ""))
if T.fails > 0 then TEST_CODE = 1 end
print(T.fails == 0 and "全部通过" or ("不对 " .. T.fails .. " 条"))

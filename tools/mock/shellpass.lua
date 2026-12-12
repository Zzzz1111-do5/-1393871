-- 炮弹擦身飞过（模拟器，开服）：python3 tools/mock/run.py tools/mock/shellpass.lua
--   B 第八十二包（Fx.lua shellPass；用户「真实度更高」）：
--   ① 敌方坦克炮弹（钢针，比声速快）从镜头 6 米外横着飞过：「啪」（crack），镜头一震；声音在弹道上离镜头最近的那一点
--   ② 比声速慢的坦克炮弹：只「嗖」（whoosh）
--   ③ 坦克炮弹 20 米外飞过：不响；机关炮弹 8 米外不响、3 米外响
--   ④ 背着镜头飞走的（一出来就在远离）：不响
--   ⑤ 坐在坦克里：自己车打的不响；别人的照样响（镜头是车的镜头）
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3, CF, Enum = T.R, T.V3, T.CF, T.Enum
local check = T.check

local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
if G.botsClear then G.botsClear() end
local me = T.join("P1", 8182, true)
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
R.run(1.5)
local RS = R.services.ReplicatedStorage
local AD = R.require(RS:FindFirstChild("AirDefs"))
local VD = R.require(RS:FindFirstChild("VehDefs"))
local Map = G.Map
local M = AD.M
local cam = R.workspace.CurrentCamera

-- 记下擦身的声音、震屏
local passes, shakes = {}, {}
local sfx0, shake0 = C.sfx, C.shake
C.sfx = function(def, pos, o)
  if o and o.pass then passes[#passes + 1] = { pos = pos, kind = o.pass, n = type(def) == "table" and #def or 0 } end
  return sfx0(def, pos, o)
end
C.shake = function(a) shakes[#shakes + 1] = a return shake0(a) end

local hrp = me.Character and me.Character:FindFirstChild("HumanoidRootPart")
local hp = hrp and hrp.Position or V3(Map.CAMP.x, 0, Map.CAMP.z)
R.run(0.2)

local function shell(from, vel, fx, extra)
  local s = { kind = "shell", pos = from, vel = vel, w = { fx = fx or "tank", dmg = 1, splash = 0 }, src = { team = "atk", name = "AI" }, ignore = {}, life = 4 }
  for k, v in pairs(extra or {}) do s[k] = v end
  return G.launch(s)
end
-- 横着（+X）从镜头正上方 off 格飞过（镜头按这一刻的位置；从上面过，不会打到自己的人 / 车）
local function across(off, spd, fx, extra, run)
  run = run or 500
  local at = cam.CFrame.Position
  local n0 = #passes
  local s = shell(at + V3(-run, off, 0), V3(spd, 0, 0), fx, extra)
  R.run(run / spd + 0.6)
  for _, x in ipairs(G.shots) do if x == s then x.life = 0 end end
  R.run(0.2)
  return passes[n0 + 1], #passes - n0
end
local V_APFSDS, V_SLOW = 1700 * M, 250 * M

print("① 敌方钢针从 6 米外飞过")
local sh0 = #shakes
local c1 = cam.CFrame.Position
local p1, n1 = across(6 * M, V_APFSDS)
check(p1 ~= nil and n1 == 1, string.format("响了一次（%d 次）", n1))
check(p1 ~= nil and p1.kind == "crack" and p1.n >= 3, string.format("比声速快：「啪」（%s，%d 层）", p1 and p1.kind or "无", p1 and p1.n or 0))
check(p1 ~= nil and p1.pos ~= nil and math.abs(p1.pos.X - c1.X) < 30 and math.abs(p1.pos.Y - (c1.Y + 6 * M)) < 3,
  string.format("声音在弹道上离镜头最近的那一点（x 偏 %.0f 格）", p1 and p1.pos and (p1.pos.X - c1.X) or -1))
local lp = C.lastShellPass
check(lp ~= nil and math.abs(lp.d - 6 * M) < 2 and lp.big, string.format("最近 %.1f 米、坦克炮弹", lp and lp.d / M or -1))
check(#shakes > sh0, "离得近：镜头一震")

print("② 比声速慢的")
local p2 = across(4 * M, V_SLOW)
check(p2 ~= nil and p2.kind == "whoosh" and p2.n == 1, string.format("只「嗖」（%s）", p2 and p2.kind or "无"))

print("③ 远近")
local p3, n3 = across(20 * M, V_APFSDS)
check(p3 == nil and n3 == 0, "坦克炮弹 20 米外：不响")
local p4, n4 = across(8 * M, 1000 * M, "ac")
check(p4 == nil and n4 == 0, "机关炮弹 8 米外：不响")
local p5 = across(3 * M, 1000 * M, "ac")
check(p5 ~= nil and p5.kind == "crack", string.format("机关炮弹 3 米外：响（%s）", p5 and p5.kind or "无"))

print("④ 背着镜头飞走的")
local n0 = #passes
local s6 = shell(cam.CFrame.Position + V3(3, 4, 0), V3(V_APFSDS, 0, 0))
R.run(1.2)
for _, x in ipairs(G.shots) do if x == s6 then x.life = 0 end end
check(#passes == n0, "一出来就在远离：不响")

print("⑤ 坐在坦克里：自己打的不响，别人的照样响")
local VEH = "m1a2"
local def = VD.get(VEH)
local bx, bz = hp.X + 16, hp.Z
for k = 0, 23 do
  local a = k / 24 * math.pi * 2
  local x, z = hp.X + math.cos(a) * 20, hp.Z + math.sin(a) * 20
  if Map.isLand(x, z) and Map.slope(x, z) < 0.2 then bx, bz = x, z break end
end
local tank = G.newVehicle("def", VEH, G.vehBaseAt(def, bx, bz, V3(0, 0, -1)))
if hrp then me.Character:PivotTo(CF(bx + def.W / 2 + 4, Map.height(bx, bz) + 3, bz)) end
R.run(0.5)
T.act("enterVeh", tank.id)
R.run(1.5)
check(C.drive ~= nil and C.drive.id == tank.id, "坐进 M1A2")
if C.drive then
  local _, n7 = across(4 * M, V_APFSDS, "tank", { byEnt = tank.id })
  check(n7 == 0, "自己车打的：不响")
  local p8 = across(4 * M, V_APFSDS)
  check(p8 ~= nil and p8.kind == "crack", "别人的：照样响")
end

C.sfx, C.shake = sfx0, shake0
T.summary()

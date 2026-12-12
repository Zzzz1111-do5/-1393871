-- 科技树暂用车换真模型（用户 11-25「需要模型自己找」）：python3 tools/mock/run.py tools/mock/wtreal.lua
--   ① 数据：T-80U / T-80B / T-80BVM、BMP-1、豹 2A6 / 2A4、豹 1 / 1A5、M60A3 / M60A1 十型——型号、炮、弹（弹道 + 穿深）、装甲、名字齐全；
--      原模型元数据（ImportedMeta 的 alias 指到真模型，炮塔转轴、炮耳轴照模型）；T-80U 的接触-5 爆反块（EraMeta）
--   ② 科技树：这几族不再借 T-90M / M1A2 / M10 / BMP-3；同族老型号「性能自己的、模型借同族的」（model）；别的还写「暂用」
--   ③ 试驾每一型：坐进去的就是这一型（TreeKey、型号对得上），T-80U 车上有爆反块
--   ④ 对着靶车开一炮（T-80U、BMP-1、M60A3）：服务器走战雷伤害，用的是这一型的弹
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3, Enum = T.R, T.V3, T.Enum
local check = T.check

T.wtMode = true
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local RS = R.services.ReplicatedStorage
local TT = R.require(RS:FindFirstChild("TechTree"))
local VD = R.require(RS:FindFirstChild("VehDefs"))
local B = R.require(RS:FindFirstChild("Ballistics"))
local WD = R.require(RS:FindFirstChild("WtDamage"))
local IM = R.require(RS:FindFirstChild("ImportedMeta"))
local TM = R.require(RS:FindFirstChild("TankMods"))
local Lang = R.require(RS:FindFirstChild("Lang"))

print("① 数据")
local MODEL = { t80u = "t80u", t80b = "t80u", t80bvm = "t80u", bmp1 = "bmp1", leo2a6 = "leo2a6", leo2a4 = "leo2a6",
  leo1 = "leo1", leo1a5 = "leo1", m60a3 = "m60a3", m60a1 = "m60a3",
  -- E 11-25（用户「坦克单独找建模很多坦克没有建模」）：M551 换真模型，T-72 乌拉尔 / A / B 改借 T-72B3 的模型
  m551 = "m551", t72ural = "t72b3", t72a = "t72b3", t72b = "t72b3", leo2a7v = "leo2a7v", type10 = "type10",
  -- D 第二批（用户 11-25「还有很多没有建模」）：T-64A / T-64B、74 式 / 74 式改
  t64a = "t64", t64b = "t64", type74 = "type74", type74g = "type74",
  gepard1a1 = "gepard1a2", gepard1a2 = "gepard1a2", bmp2 = "bmp2", bmp2m = "bmp2",   -- 猎豹 12-02 换成 OUTPISTON 的模型（gepard1a2.glb；原来的 gepard 留给没重导的地点）
  -- 11-27 拆开重叠的版本（用户「把重叠的版本拆开（M1A2 / SEP / SEPv3 等）」）：科技树原来写 base 的地面车有了自己的型号，模型借同族的
  m1 = "m1a1i", m1ip = "m1a1i", m1a1hc = "m1a1i", m1a2base = "m1a2dc", m1a2sep = "m1a2dc", m1a2sep3 = "m1a2dc",
  m60 = "m60a3", m60a1rise = "m60a3", leo1a1a1 = "leo1", leo2a0 = "leo2a6", leo2a5 = "leo2a6",
  ztz96base = "ztz96", ztz96a = "ztz96", ztz99base = "ztz99a2", type86 = "bmp1", t90a = "t90m", m2a0 = "m2a3", m2a2 = "m2a3",
  m1a1base = "m1a1i", m2a3 = "m2a3" }   -- 11-27 审查：科技树的 M1A1 开 m1a1base；M2A3 换了 M242 + M919（穿深表 WtDamage.WPN.m242m919）
local bad = {}
local function near(a, b) return a and b and (a - b).Magnitude < 0.02 end
for id, key in pairs(MODEL) do
  local d = VD.get(id)
  if not d then table.insert(bad, id .. " 没有型号") else
    local w1 = d.weapons[1]
    if not VD.W[w1] then table.insert(bad, id .. " 炮 " .. tostring(w1)) end
    local list = B.GUN[w1]
    if d.cat == "tank" then
      if not list then table.insert(bad, id .. " 弹种表 " .. tostring(w1)) end
      for _, am in ipairs(list or {}) do
        if not B.AMMO[am] then table.insert(bad, id .. " 弹道 " .. am) end
        if not WD.AMMO[am] then table.insert(bad, id .. " 穿深 " .. am) end
      end
    elseif not WD.WPN[w1] then table.insert(bad, id .. " 穿深 " .. w1) end
    if not WD.PROF[id] then table.insert(bad, id .. " 装甲") end
    if IM.alias[id] ~= key then table.insert(bad, id .. " 元数据 alias " .. tostring(IM.alias[id])) end
    local info = IM.m[key]
    if not (info and info.tur and info.gun and info.credit) then table.insert(bad, id .. " 元数据 " .. key)
    else
      local tur = V3(info.tur[1], info.tur[2], info.tur[3])
      if not near(d.turret.pivot, tur) then table.insert(bad, id .. " 炮塔转轴没照模型") end
      if not near(d.gun.pivot, V3(info.gun[1], info.gun[2], info.gun[3]) - tur) then table.insert(bad, id .. " 炮耳轴没照模型") end
    end
    if not (Lang.zh["veh." .. id] and Lang.en["veh." .. id]) then table.insert(bad, id .. " 名字") end
  end
end
check(#bad == 0, "这几型的炮、弹、装甲、名字、原模型元数据齐全" .. (#bad > 0 and ("：" .. table.concat(bad, " ", 1, math.min(10, #bad))) or ""))
local L = TM.eraOf("t80u")
check(L ~= nil and L.b ~= nil and #L.b >= 10, "T-80U 原模型上量了爆反块（" .. tostring(L and L.b and #L.b) .. " 块）")
-- 同一族的两型不共用嵌套的表（variant 深拷）：改一型的武器表不会改到另一型
check(VD.get("t80b").turret ~= VD.get("t80u").turret and VD.get("t80b").weapons ~= VD.get("t80u").weapons, "同族两型各有一份炮塔、武器表")
check(VD.get("t80u").weapons[1] == "gun125u" and VD.get("t80b").weapons[1] == "gun125b" and VD.get("t80bvm").weapons[1] == "gun125r", "T-80 一族各打各的弹（3BM42 / 3BM22 / 3BM60）")
-- 车炮的穿深表按武器认（VehDefs.W 没有 id：WtDamage 反查键）：73 毫米 PG-15V 300 毫米破甲、30 毫米脱壳穿甲弹 70 毫米，不再落到通用 40 毫米榴弹
local p73 = WD.pen(VD.W.gun73, 0.3)
local p30 = WD.pen(VD.W.ac30, 0.3)
check(p73 >= 290 and p30 >= 60, string.format("车炮穿深按武器认（73 毫米 %d、30 毫米 %d 毫米）", math.floor(p73), math.floor(p30)))

print("② 科技树")
local want = {
  ru_t80u = { "t80u" }, ru_bmp1 = { "bmp1" }, de_leo2a6 = { "leo2a6" }, de_leo1 = { "leo1" }, us_m60a3 = { "m60a3" },
  ru_t80b = { "t80b", "t80u" }, ru_t80bvm = { "t80bvm", "t80u" }, de_leo2a4 = { "leo2a4", "leo2a6" }, de_leo1a5 = { "leo1a5", "leo1" }, us_m60a1 = { "m60a1", "m60a3" },
  ru_t64a = { "t64a" }, ru_t64b = { "t64b" }, jp_type74 = { "type74" }, jp_type74g = { "type74g" }, de_leo2a7v = { "leo2a7v" },
  de_gepard = { "gepard1a1" }, de_gepard1a2 = { "gepard1a2" }, ru_bmp2 = { "bmp2" }, ru_bmp2m = { "bmp2m", "bmp2" },
  us_m1 = { "m1", "m1a1" }, us_m1ip = { "m1ip", "m1a1" }, us_m1a1hc = { "m1a1hc", "m1a1" },
  us_m1a2 = { "m1a2base", "m1a2" }, us_m1a2sep = { "m1a2sep", "m1a2" }, us_m1a2sep3 = { "m1a2sep3", "m1a2" },
  us_m60 = { "m60", "m60a3" }, us_m60a1rise = { "m60a1rise", "m60a3" }, de_leo1a1a1 = { "leo1a1a1", "leo1" },
  de_leo2a0 = { "leo2a0", "leo2a6" }, de_leo2a5 = { "leo2a5", "leo2a6" },
  cn_96 = { "ztz96base", "ztz96" }, cn_96a = { "ztz96a", "ztz96" }, cn_99 = { "ztz99base", "ztz99a" }, cn_86 = { "type86", "bmp1" },
  ru_t90a = { "t90a", "t90m" }, us_m2 = { "m2a0", "m2a3" }, us_m2a2 = { "m2a2", "m2a3" },
  -- 11-27 审查第 1 条：原来开老的 m1a1（M829A3、ARAT）；二审：模型就是 M1A1 自己的，不写 model（写了科技树标「同族模型」）
  us_m1a1 = { "m1a1base" },
}
local tb = {}
for k, w in pairs(want) do
  local it = TT.get(k)
  if not it or it.play ~= w[1] or it.stand or it.model ~= w[2] then table.insert(tb, k .. "→" .. tostring(it and it.play) .. "/" .. tostring(it and it.model)) end
end
check(#tb == 0, "这几族开的是自己的型号（同族老型号借同族的模型）" .. (#tb > 0 and ("：" .. table.concat(tb, " ")) or ""))
-- 11-27（用户「把重叠的版本拆开」）：原来写 base 的地面车（86 式借 BMP-1、M60 借 M60A1、M1 借 M1A1……）都拆开了（上面 want 里），
--   地面树一项「暂用」都没有了；59 式 11-26 有了自己的原模型（原来这一条写「59 式借 M60、删了」，11-26 以后就过不了）
local st = {}
for _, nat in ipairs(TT.NATIONS) do
  for _, it in ipairs(TT.list[nat].ground) do
    if it.stand or it.base then table.insert(st, it.key) end
  end
end
check(#st == 0 and TT.get("cn_86").play == "type86" and TT.get("us_m60").play == "m60" and TT.get("us_m1").play == "m1" and TT.get("cn_59") ~= nil and TT.get("cn_59").play == "type59",
  "地面树没有暂用车了（86 式、M60、M1……开自己的型号）；59 式开自己的型号" .. (#st > 0 and ("：" .. table.concat(st, " ")) or ""))
check(VD.get("t64a").weapons[1] == "gun125a" and B.GUN.gun125a[1] == "bm15" and WD.AMMO.bm15 ~= nil and not VD.get("t64a").lrf and VD.get("t64b").lrf,
  "T-64A 打 3BM15、没有激光测距；T-64B 有")
-- 电脑车（11-27 审查第 9 条：variants.lua 原来只比了数据，没真调）：Tech.lua 的 G.treePickAi 拿 AIVeh 的 usable 筛科技树——
--   这一局的战斗等级定在每一项自己的等级上，看它挑不挑得到这一型（还没有人进服：按两队默认的国家挑）
do
  local TEAM = { cn = "atk", ru = "atk", us = "def", de = "def", jp = "def" }
  local br0 = G.treeRoundBr
  local miss, n = {}, 0
  for k in pairs(want) do
    local it = TT.get(k)
    local d = it and VD.get(it.play)
    if d and (d.cat == "tank" or d.cat == "apc") then
      n = n + 1
      G.treeRoundBr = function() return it.br end
      local ok, got = pcall(G.treePickAi, TEAM[it.nat], d.cat, function(id) return G.aiVehUsable(id) and id == it.play end)
      -- 挑到同一车型就算对（12-02：中、俄两系的 T-80U 是同一个车型 t80u，一队里两系都在时随机挑到哪一系的都对——原来只认这一项，时过时不过）
      if not (ok and got and got.play == it.play) then table.insert(miss, k .. "（" .. tostring(ok and (got and got.key) or got) .. "）") end
    end
  end
  G.treeRoundBr = br0
  check(G.treePickAi ~= nil and G.aiVehUsable ~= nil and n >= 25 and #miss == 0,
    string.format("电脑车按科技树挑得到拆出来的型号（%d 项，真调 G.treePickAi + AIVeh 的 usable）", n) .. (#miss > 0 and ("：挑不到 " .. table.concat(miss, " ")) or ""))
end

print("③ 试驾每一型")
local me = T.join("P1", 9601, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 60)
local P = G.P[me]
P.team = "atk"
me.Team = G.TEAM.atk
me.Neutral = false
me:SetAttribute("Side", "atk")
G.pushOne(P)
T.leaveMenu()
T.runUntil(function() return G.round.phase == "battle" end, 200, 1 / 10)
R.run(1)
local C = T.C
local function drive(key)
  T.act("testDrive", key)
  T.runUntil(function() return P.alive and P.vehicle ~= nil end, 20)
  return P.vehicle
end
local function leave()
  if P.vehicle then T.remoteAs(me, "Drive", { op = "exit", hangar = true }) end
  T.runUntil(function() return not P.alive end, 15)
  R.run(1.5)
end
local function nearestDummy(e)
  local best, bd
  for _, x in ipairs(G.vehicles or {}) do
    if x.alive and x.testDummy then
      local dd = (x.root.Position - e.root.Position).Magnitude
      if not bd or dd < bd then best, bd = x, dd end
    end
  end
  return best, bd
end
local function fireAt(e)
  T.runUntil(function() return C.drive ~= nil end, 8)
  local sd = C.drive
  local x = nearestDummy(e)
  if not (sd and x) then return false, "没坐上 / 没靶车" end
  local cam = R.workspace.CurrentCamera
  local tc = x.root.Position + V3(0, 0.6, 0)
  local function aim(n)
    for _ = 1, n do
      local dd = (tc - cam.CFrame.Position).Unit
      sd.camYaw = math.atan2(-dd.X, -dd.Z)
      sd.camPitch = math.asin(dd.Y)
      R.run(0.4)
    end
  end
  aim(14)
  -- 12-04 照战雷历史模式：炮只按装定的距离抬（不再「准星打到哪就自动按那个距离抬炮」）——先把瞄准距离拨到靶车的距离再打
  --   （BMP-1 的 73 毫米炮初速低，不装定打两三百米外会落在车前面）
  if C.driveRange then
    local distM = (tc - cam.CFrame.Position).Magnitude / 2.8
    R.as("client", function() C.driveRange(distM) end)
    aim(8)
  end
  local h0 = G.wtHits or 0
  if ONLY then
    local x2 = nearestDummy(e)
    print(string.format("  靶车 %s（%s），本车 %s，炮塔 ty %.2f gp %.2f", tostring(x2 and x2.root.Position), tostring(x2 and x2.def.id), tostring(e.root.Position), sd.ty or 0, sd.gp or 0))
  end
  R.as("client", function() C.driveTryFire() end)
  for _ = 1, 300 do
    R.run(1 / 60)
    if (G.wtHits or 0) > h0 then break end
  end
  R.run(0.5)
  return (G.wtHits or 0) > h0, G.wtLast
end
local KEYS = { "ru_bmp1", "ru_t80u", "ru_t80b", "de_leo2a6", "de_leo2a4", "de_leo1", "us_m60a3", "ru_t64a", "jp_type74",   -- BMP-1 放最前：后面几型打过靶车以后靶车位置会变
  "us_m1", "ru_t90a" }   -- 11-27 拆出来的：M1 打 105 毫米 M774；T-90A 坐进去是自己的型号
local FIRE = { ru_t80u = true, ru_bmp1 = true, us_m60a3 = true, ru_t64a = true, us_m1 = true }
-- 只跑一型（排查用）：python3 tools/mock/run.py tools/mock/wtreal.lua only=ru_bmp1
local ONLY = TEST_ARGS:match("only=([%w_]+)")
if ONLY then KEYS, FIRE = { ONLY }, { [ONLY] = true } end
if ONLY then   -- 打印每一发的出膛位置、方向
  local launch0 = G.launch
  G.launch = function(sh, ...)
    if sh and sh.kind == "shell" then print(string.format("  出膛 %s 速度 %s", tostring(sh.pos), tostring(sh.vel))) end
    return launch0(sh, ...)
  end
end
for _, key in ipairs(KEYS) do
  local it = TT.get(key)
  local e = drive(key)
  local ok = e ~= nil and e.def and e.def.id == it.play and e.model:GetAttribute("TreeKey") == key
  check(ok, it.name .. "：坐进去的是 " .. tostring(e and e.def and e.def.id) .. "（应为 " .. it.play .. "）")
  if e and key == "ru_t80u" then
    check(e.era ~= nil and (e.era.n or 0) >= 10, "T-80U 车上的爆反块起作用（" .. tostring(e.era and e.era.n) .. " 块）")
  end
  -- 11-27：借来的模型上后来才有的块不起作用（VehDefs 的 noEra；原来 T-80B 带 22 格接触-5、M1 带 ARAT）
  if e and (key == "ru_t80b" or key == "us_m1") then
    check(e.era == nil and (e.model:GetAttribute("Era") or 0) == 0, it.name .. "：车上没有起作用的爆反块（" .. tostring(e.era and e.era.n) .. "）")
  end
  if e and FIRE[key] then
    local hit, last = fireAt(e)
    check(hit, it.name .. "：对靶车开一炮，服务器走了战雷伤害" .. (last and ("（" .. tostring(last.r) .. "，穿深 " .. tostring(last.pen and math.floor(last.pen)) .. " 毫米）") or ""))
  end
  leave()
  check(not P.alive and not P.inTest, it.name .. "：下车回机库")
end
print("⑤ 歼-6（11-25 用户：「这个j6很奇怪」——原来借歼-8II 的模型和性能）")
local AD = R.require(RS:FindFirstChild("AirDefs"))
local IA = R.require(RS:FindFirstChild("ImportedAir"))
local Hud = R.require(RS:FindFirstChild("HudIcons"))
local j6 = AD.get("j6")
check(j6 ~= nil and j6.gun == "nr30" and AD.W.nr30 ~= nil and AD.W.pl2 ~= nil, "歼-6 型号、三门 30 毫米炮、霹雳-2 都有")
local j6k = IA.alias.j6   -- 11-25 断翼：外翼切成单独的块，版本号加一（j6 → j6_v2），老版本留在 old 里
local j6m = j6k and IA.m[j6k]
check(j6k ~= nil and j6k:match("^j6") ~= nil and j6m ~= nil and j6m.credit ~= nil and j6m.surf and j6m.surf.StabL and j6m.surf.Rud and j6m.wcut ~= nil,
  "原模型元数据：alias（" .. tostring(j6k) .. "）、署名、全动平尾和方向舵的铰链、外翼切面")
local oldj6 = IA.old and IA.old.j6
check(type(oldj6) == "table" and table.concat(oldj6, ","):find("j6", 1, true) ~= nil and IA.m.j6 ~= nil, "老版本 j6 留着（没重导的照旧用）")
local itj6 = TT.get("cn_j6")
check(itj6.play == "j6" and not itj6.stand, "科技树的歼-6 开自己的型号（不再写「暂用」）")
check(Lang.zh["veh.j6"] == "歼-6" and Lang.zh["aw.nr30"] ~= nil and Lang.zh["aw.pl2"] ~= nil, "名字：型号、炮、导弹")
check(Hud.air_j6 ~= nil and Hud.air_j8 ~= nil and Hud.air_f16 ~= nil, "侧影图标：歼-6（还有原来缺的歼-8II、F-16C）")
local ej = drive("cn_j6")
check(ej ~= nil and ej.def and ej.def.id == "j6" and ej.model:GetAttribute("TreeKey") == "cn_j6", "试驾歼-6：坐进去的是 " .. tostring(ej and ej.def and ej.def.id))
if ej then
  R.run(2)
  local v = ej.vel and ej.vel.Magnitude or 0
  check(v > 100, string.format("在天上飞着（%.0f 格/秒）", v))
end
leave()
check(not P.alive and not P.inTest, "歼-6：下飞机回机库")

check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 800))
T.summary()

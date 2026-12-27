-- 武器测试场（模拟器）：python3 tools/mock/run.py tools/mock/armory.lua
--   用户 12-01「然后我需要一个训练场测试 我可以用我的准心发射所有可发射物 然后所有坦克 飞机 直升机排成三排 来测试不同角度的效果」——
--   服务器 Main/Armory.lua、客户端 Client/Armory.lua、武器表和靶子表 ArmoryDefs.lua、机库 TechUI「武器测试场」
--   ① Studio 一个服务器全包、战场的图上没在打一局（真游戏开着匹配：「匹配中」的机库）：机库右边「武器测试场」——盖上加载画面，
--      靶子摆好了才掀开；人没出生、机库收起、镜头是测试场的、在战场这张图上（同试驾的挑法）
--   ② 三排：地面车、固定翼、直升机——科技树里每一型都在（同一型号只摆一辆）、树外能生成的也在、没有重复；
--      同一排两辆隔得开（怎么转都碰不到）、相邻两辆朝向差 30°；不还手、没人开、头上写名字；摆靶子花了多少（真 CPU 时间）
--   ③ 准星打出去（真游戏那一套，同一个 G.launch / 导引）：坦克尾翼稳定脱壳穿甲弹打坦克（战雷式命中判定：击穿 / 没击穿都有回放）、
--      反坦克导弹顺着准星线打坦克、制导炸弹炸车、空空导弹打停着的飞机、按住连发机关炮、榴弹炮落在准星那一点
--   ④ 朝向：Y 换成「正面朝我」（靶子车头对着镜头）、T 整体再转 30°
--   ⑤ R 重摆：打过的、打掉的换新的，没挨过打的不动
--   ⑥ 按住 H 回机库：机库回来、20 秒后靶场收掉（靶子一辆不剩）；全程没有脚本报错
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check
local V3 = T.V3

T.mapName = "hoggar"
T.wtMode = true
T.matchMode = true
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 1200)
T.runUntil(function() return G.battleRange ~= nil end, 60)
check(type(G.ACT.armoryEnter) == "function" and type(G.armoryOf) == "function", "服务器有武器测试场（Main/Armory.lua）")
local RS = R.services.ReplicatedStorage
local TT = R.require(RS:FindFirstChild("TechTree"))
local VD = R.require(RS:FindFirstChild("VehDefs"))
local AD = R.require(RS:FindFirstChild("AirDefs"))
local AR = R.require(RS:FindFirstChild("ArmoryDefs"))

-- 摆靶子的真 CPU 时间（模拟器里脚本的 os.clock 是模拟的钟：服务器按「每帧最多 4 毫秒」摆，这里量真花了多少）
local spawnCpu, spawnN, spawnMax = 0, 0, 0
for _, k in ipairs({ "spawnGroundVeh", "spawnAircraft" }) do
  local f0 = G[k]
  G[k] = function(...)
    local c0 = os.clock()
    local a, b = f0(...)
    local d = os.clock() - c0
    spawnCpu, spawnN = spawnCpu + d, spawnN + 1
    if d > spawnMax then spawnMax = d end
    return a, b
  end
end
-- 爆炸数（榴弹炮、炸弹落地）
local booms = {}
do
  local f0 = G.explode
  G.explode = function(pos, w, src, ...)
    booms[#booms + 1] = { p = pos, w = w and w.id, t = R.clock() }
    return f0(pos, w, src, ...)
  end
end

local me = T.join("P1", 9931, true)
T.runUntil(function() return G.round ~= nil and G.P[me] ~= nil and G.P[me].data ~= nil end, 30)
local P = G.P[me]
local C = T.C
T.leaveMenu()
T.runUntil(function() return T.findNamed("HangarArmory") ~= nil end, 60, 0.1)
R.run(1)
check(G.round.phase == "queue", "在匹配中的机库（战场这张图上没在打一局）：" .. tostring(G.round.phase))

local function loadOn()
  local g = me.PlayerGui:FindFirstChild("TestLoad")
  return g ~= nil and g.Enabled == true
end

print("① 机库「武器测试场」：加载画面盖着摆靶子，摆好了才掀开")
local btn = T.findNamed("HangarArmory")
check(btn ~= nil, "机库右边有「武器测试场」")
if not btn then T.summary() return end
check(btn.Text == C.T("arm.btn"), "按钮上写着：" .. tostring(btn.Text))
local cpu0 = os.clock()
T.press(btn)
T.runUntil(loadOn, 5, 0.05)
check(loadOn(), "马上盖上了加载画面")
local okIn = T.runUntil(function() return G.armoryOf(P) ~= nil end, 240, 0.05)
check(okIn, "进了武器测试场（服务器有这个人的会话）")
local F = G.armoryField()
check(F ~= nil and F.where == "battle", "靶场在战场这张图上（同试驾：没在打一局）：" .. tostring(F and F.where))
if not F then T.summary() return end
T.runUntil(function() return #F.queue == 0 and not loadOn() end, 240, 0.05)
local cpuIn = os.clock() - cpu0
check(not loadOn(), "靶子摆好、加载画面掀开了")
check(C.armoryOn and C.armoryOn() == true, "客户端在测试场里（G.armoryOn）")
check(not P.alive and P.vehicle == nil, "人没出生、不在车里（自由观察）")
local hangar = me.PlayerGui:FindFirstChild("TechHangar")
local hroot = hangar and hangar:FindFirstChild("Root")
check(T.findNamed("HangarTest") == nil, "机库收起来了（「试驾」看不见）")
local cam = R.workspace.CurrentCamera
local camD = (cam.CFrame.Position - F.start.Position).Magnitude
check(camD < 40, string.format("镜头在测试场的起点（离起点 %.0f 格）", camD))
check(C.inTestDrive and C.inTestDrive() == true, "算试驾（一直白天、不报主战场的事）")
print(string.format("   找地方 + 写地形 + 摆靶子 + 客户端搭模型：模拟器真 CPU %.1f 秒（找地方用了 %.1f 秒游戏时间、写地形 + 送过去 %.1f 秒、摆好靶子 %.1f 秒）",
  cpuIn, G.armoryScanT or -1, G.testPrepT or -1, G.armoryReadyT or -1))
print(string.format("   靶场中心 (%.0f, %.0f, %.0f)，地面起伏 %s 格", F.site.c.X, F.site.c.Y, F.site.c.Z, tostring(F.site.relief and math.floor(F.site.relief) or "?")))

print("② 三排：科技树每一型 + 树外能生成的，不重复、隔得开、朝向错开")
local rows = { {}, {}, {} }
for _, s in ipairs(F.slots) do table.insert(rows[s.row], s) end
local KIND = { "ground", "air", "heli" }
local ROWNAME = { "地面车", "固定翼", "直升机" }
for ri, br in ipairs(KIND) do
  local inTree, want = {}, 0
  for _, nat in ipairs(TT.NATIONS) do
    for _, it in ipairs(TT.list[nat][br]) do
      if not inTree[it.play] then
        inTree[it.play] = true
        want = want + 1
      end
    end
  end
  local got, dup, missing, extra = {}, 0, {}, 0
  for _, s in ipairs(rows[ri]) do
    if got[s.id] then dup = dup + 1 end
    got[s.id] = true
    if not inTree[s.id] then extra = extra + 1 end
  end
  for id in pairs(inTree) do if not got[id] then missing[#missing + 1] = id end end
  -- 树外的：VehDefs / AirDefs 里有、科技树里没有的
  local outside = 0
  if br == "ground" then
    for id in pairs(VD.D) do if not inTree[id] then outside = outside + 1 end end
  else
    for id, d in pairs(AD.D) do
      local k = (d.kind == "heli") and "heli" or "air"
      if k == br and not inTree[id] then
        local inOther = false
        for _, b2 in ipairs({ "air", "heli" }) do
          for _, nat in ipairs(TT.NATIONS) do
            for _, it in ipairs(TT.list[nat][b2]) do if it.play == id then inOther = true end end
          end
        end
        if not inOther then outside = outside + 1 end
      end
    end
  end
  print(string.format("   第 %d 排 %s：%d 型（科技树里 %d 型 + 树外 %d 型）", ri, ROWNAME[ri], #rows[ri], want, extra))
  check(#missing == 0, ROWNAME[ri] .. "：科技树里每一型都在（缺 " .. table.concat(missing, " ") .. "）")
  check(dup == 0, ROWNAME[ri] .. "：同一型号只摆一辆（重复 " .. dup .. "）")
  check(#rows[ri] == want + outside and extra == outside, string.format("%s：一共 %d = 科技树 %d + 树外 %d", ROWNAME[ri], #rows[ri], want, outside))
end
local alive, kinds, bad = 0, { 0, 0, 0 }, 0
for _, s in ipairs(F.slots) do
  local e = s.e
  if e and e.alive then
    alive = alive + 1
    kinds[s.row] = kinds[s.row] + 1
    if not (e.testDummy and e.noScore and e.armSlot == s and e.driver == nil and e.model:GetAttribute("ArmTarget") == true) then bad = bad + 1 end
    if (s.row == 1) == (e.air == true) then bad = bad + 1 end
  end
end
check(alive == #F.slots, string.format("每一格都摆出来了：%d / %d（地面 %d、固定翼 %d、直升机 %d）", alive, #F.slots, kinds[1], kinds[2], kinds[3]))
check(bad == 0, "都是靶子：不给分、没人开、电脑车不打（" .. bad .. " 个不对）")
-- 隔得开：同一排相邻两辆的距离 ≥ 两辆的半对角线之和（怎么转都碰不到）；相邻两辆朝向差 30°
local tight, yawBad = 0, 0
for ri = 1, 3 do
  local L = rows[ri]
  for i = 2, #L do
    local a, b = L[i - 1], L[i]
    local d = (V3(a.pos.X, 0, a.pos.Z) - V3(b.pos.X, 0, b.pos.Z)).Magnitude
    if d < a.r + b.r then tight = tight + 1 end
    if a.e and b.e and a.e.alive and b.e.alive then
      local la, lb = a.e.root.CFrame.LookVector, b.e.root.CFrame.LookVector
      local fa, fb = V3(la.X, 0, la.Z).Unit, V3(lb.X, 0, lb.Z).Unit
      local ang = math.deg(math.acos(math.max(-1, math.min(1, fa:Dot(fb)))))
      if math.abs(ang - 30) > 3 then yawBad = yawBad + 1 end
    end
  end
end
check(tight == 0, "同一排相邻两辆隔得开（挤着的 " .. tight .. " 对）")
check(yawBad == 0, "相邻两辆朝向差 30°（不对的 " .. yawBad .. " 对）")
print(string.format("   排长：地面 %.0f 格、固定翼 %.0f 格、直升机 %.0f 格", G.armoryPlan().rows[1].len, G.armoryPlan().rows[2].len, G.armoryPlan().rows[3].len))
print(string.format("   摆靶子（服务器 G.spawnGroundVeh / G.spawnAircraft，模拟器里的 Lua 5.4）：%d 辆一共 %.2f 秒，平均 %.1f 毫秒、最慢 %.1f 毫秒",
  spawnN, spawnCpu, spawnCpu / math.max(1, spawnN) * 1000, spawnMax * 1000))
local tags = me.PlayerGui:FindFirstChild("ArmoryLabels")
local nTag = tags and #tags:GetChildren() or 0
check(nTag >= alive - 2, "靶子头上写名字（" .. nTag .. " 个）")
local tagOk = false
for _, bb in ipairs(tags and tags:GetChildren() or {}) do
  local n = bb:FindFirstChild("Name")
  if n and n.Text ~= "" and not n.Text:find("^tree%.") and not n.Text:find("^veh%.") then tagOk = true break end
end
check(tagOk, "名字是科技树里的名字（不是代码名）")
-- 有靶场时一秒（30 帧）花多少真 CPU（服务器 + 客户端 + 模拟器）
local c1 = os.clock()
R.run(2)
local perSecOn = (os.clock() - c1) / 2

-- 镜头摆到 at、对着 tgt（直接改客户端镜头的位置、朝向，等一帧让准星探一下）
local S = C.armoryState()
local function aimAt(at, tgt)
  S.pos = at
  local lv = (tgt - at).Unit
  S.yaw = math.atan(-lv.X, -lv.Z)
  S.pitch = math.asin(math.max(-1, math.min(1, lv.Y)))
  R.run(0.25)
end
local function slotOf(row, pred)
  for _, s in ipairs(F.slots) do
    if s.row == row and s.e and s.e.alive and (not pred or pred(s)) then return s end
  end
end
local right = F.site.right
local function front(s, dist, h)   -- 靶子前面（第一排那一侧）dist 格、离地 h 格
  local p = s.e.root.CFrame.Position - right * dist
  return V3(p.X, G.Map.height(p.X, p.Z) + h, p.Z)
end
local function fireKey(key)   -- 在客户端那边点（远程事件只能从客户端的线程发）
  R.as("client", function() C.armorySelect(key) end)
  R.run(0.05)
  R.as("client", function() C.armoryFire() end)
end
local function keyWhere(pred)
  for _, E in ipairs(AR.list().entries) do if pred(E) then return E.key end end
end
local BAL = R.require(RS:FindFirstChild("Ballistics"))

print("③ 准星打出去")
-- 坦克炮：尾翼稳定脱壳穿甲弹打一辆主战坦克
local apKey = keyWhere(function(E) return E.grp == "tank" and E.am and BAL.kindOf(E.am) == "apfsds" end)
local tank = slotOf(1, function(s) local d = VD.get(s.id) return d and d.cat == "tank" end)
check(apKey ~= nil and tank ~= nil, "有尾翼稳定脱壳穿甲弹（" .. tostring(apKey) .. "）、有一辆坦克靶子（" .. tostring(tank and tank.id) .. "）")
if apKey and tank then
  aimAt(front(tank, 140, 8), tank.e.root.CFrame.Position + V3(0, 1, 0))
  check(S.tgt == tank.e.id, "准星下是这辆坦克（客户端认出来，名字写在准星下面：" .. tostring(S.aimEm and S.aimEm.Name) .. "）")
  local hits0, sent0 = G.wtHits or 0, #R.sent
  fireKey(apKey)
  T.runUntil(function() return (G.wtHits or 0) > hits0 end, 4, 0.05)
  check((G.wtHits or 0) > hits0, "打中了：战雷式命中判定（Wt.lua wtShellHit）")
  local wtHit = nil
  for i = sent0 + 1, #R.sent do
    local x = R.sent[i]
    if x.name == "Drive" and type(x.args[1]) == "table" and x.args[1].op == "wtHit" then wtHit = x.args[1] end
  end
  check(wtHit ~= nil and wtHit.id == tank.e.id, "打的人收到命中提示 / X 光回放（" .. tostring(wtHit and wtHit.r) .. "，穿深 " .. tostring(wtHit and wtHit.pen) .. " 毫米、等效 " .. tostring(wtHit and wtHit.arm) .. " 毫米）")
  check(tank.hit == true, "这一格记成打过（R 重摆会换它）")
end
-- 反坦克导弹（顺着准星线）：打另一辆车
local atgmKey = "v:kornet:m133"   -- 12-04：「短号」发射架有两型导弹了（9M133 / 9M133FM-3），一型一项
local tank2 = slotOf(1, function(s) local d = VD.get(s.id) return d and d.cat == "tank" and s ~= tank and s.i > 10 end)
check(AR.list().byKey[atgmKey] ~= nil and tank2 ~= nil, "有「短号」反坦克导弹、第二辆坦克")
if tank2 and AR.list().byKey[atgmKey] then
  aimAt(front(tank2, 300, 10), tank2.e.root.CFrame.Position + V3(0, 1, 0))
  local hits0 = G.wtHits or 0
  local alive0 = tank2.e.alive
  fireKey(atgmKey)
  local ok = T.runUntil(function() return (G.wtHits or 0) > hits0 or not tank2.e or not tank2.e.alive end, 8, 0.05)
  check(ok and alive0, "导弹顺着准星线飞过去、打中了（" .. string.format("%.1f", R.clock()) .. "）")
  check(tank2.hit == true, "第二辆记成打过")
end
-- 制导炸弹：炸一辆轻车
local bombKey = "a:gbu12"
local light = slotOf(1, function(s) local d = VD.get(s.id) return d and (d.cat == "apc" or d.cat == "aa") end)
check(AR.list().byKey[bombKey] ~= nil and light ~= nil, "有 GBU-12、有一辆轻型车靶子")
if light and AR.list().byKey[bombKey] then
  aimAt(front(light, 220, 90), light.e.root.CFrame.Position)
  local b0 = #booms
  fireKey(bombKey)
  T.runUntil(function() return #booms > b0 end, 10, 0.05)
  local near = false
  for i = b0 + 1, #booms do
    local d = (booms[i].p - light.pos).Magnitude
    print(string.format("   炸点离靶子 %.0f 格", d))
    if d < 40 then near = true end
  end
  check(near, "炸弹落在靶子边上（40 格以内）")
  check(light.hit == true or (light.e and not light.e.alive), "靶子挨炸了")
end
-- 空空导弹：打停着的飞机（镜头挪到第一、二排中间，从上往下看那架飞机）
local aamKey = "a:aim9x"
local jet = slotOf(2)
check(AR.list().byKey[aamKey] ~= nil and jet ~= nil, "有 AIM-9X、有一架固定翼靶子（" .. tostring(jet and jet.id) .. "）")
if jet and AR.list().byKey[aamKey] then
  aimAt(front(jet, 90, 50), jet.e.root.CFrame.Position)
  check(S.tgt == jet.e.id, "准星下是这架飞机")
  local hp0 = jet.e.hp
  fireKey(aamKey)
  T.runUntil(function() return jet.hit == true or not jet.e or not jet.e.alive end, 8, 0.05)
  check(jet.hit == true, string.format("空空导弹打中了停着的飞机（血 %s → %s，%s）", tostring(hp0), tostring(jet.e and math.floor(jet.e.hp)), (jet.e and not jet.e.alive) and "打掉了" or "还在"))
end
-- 按住连发：机关炮（2A42）一秒多
local acKey = "v:ac2a42"
local victim = slotOf(1, function(s) return s ~= tank and s ~= tank2 and s ~= light and s.i > 30 end)
if victim and AR.list().byKey[acKey] then
  aimAt(front(victim, 160, 8), victim.e.root.CFrame.Position)
  R.as("client", function() C.armorySelect(acKey) end)
  R.run(0.05)
  local n0 = G.armoryShots or 0
  T.mouse(true)
  R.run(1.5)
  T.mouse(false)
  R.run(0.3)
  local n = (G.armoryShots or 0) - n0
  check(n >= 8 and n <= 18, "按住左键 1.5 秒：机关炮连发 " .. n .. " 发（射速 0.109 秒一发）")
  local n1 = G.armoryShots or 0
  R.run(0.5)
  check((G.armoryShots or 0) == n1, "松开就停")
  check(victim.hit == true, "机关炮打中了")
end
-- 榴弹炮：落在准星那一点（瞄地面）
local howKey = "v:how155"
local far = slotOf(1, function(s) return s.i > 50 and s.e and s.e.alive end)
if far and AR.list().byKey[howKey] then
  local gp = far.pos - right * 60   -- 靶子前面 60 格的空地（旁边那辆车在排上，别瞄到它的命中盒上）
  aimAt(front(far, 200, 60), V3(gp.X, G.Map.height(gp.X, gp.Z), gp.Z))
  check(S.aimPt ~= nil and S.tgt == nil, "准星对着地面")
  local b0 = #booms
  fireKey(howKey)
  T.runUntil(function() return #booms > b0 end, 15, 0.1)
  local d = #booms > b0 and (V3(booms[#booms].p.X, 0, booms[#booms].p.Z) - V3(gp.X, 0, gp.Z)).Magnitude or -1
  check(#booms > b0 and d < 40, string.format("榴弹炮弹落在准星那一点附近（%.0f 格，散布照车上的算法）", d))
end
local hitN = 0
for _, s in ipairs(F.slots) do if s.hit or not (s.e and s.e.alive) then hitN = hitN + 1 end end
print(string.format("   一共打了 %d 发，打过 / 打掉的靶子 %d 个", G.armoryShots or 0, hitN))

print("④ 朝向：Y 换「正面朝我」、T 整体转 30°")
local probe = slotOf(3, function(s) return not s.hit end)
aimAt(front(probe, 400, 40), probe.e.root.CFrame.Position)
T.tap(T.Enum.KeyCode.Y)
R.run(0.6)
check(F.mode == "front", "朝向换成正面朝我：" .. tostring(F.mode))
local camP = cam.CFrame.Position
local lv = probe.e.root.CFrame.LookVector
local to = V3(camP.X - probe.e.root.CFrame.Position.X, 0, camP.Z - probe.e.root.CFrame.Position.Z).Unit
check(V3(lv.X, 0, lv.Z).Unit:Dot(to) > 0.98, "靶子机头 / 车头对着镜头")
local g1 = slotOf(1, function(s) return not s.hit end)
local lv0 = g1.e.root.CFrame.LookVector
T.tap(T.Enum.KeyCode.T)
R.run(0.6)
local lv1 = g1.e.root.CFrame.LookVector
local turned = math.deg(math.acos(math.max(-1, math.min(1, V3(lv0.X, 0, lv0.Z).Unit:Dot(V3(lv1.X, 0, lv1.Z).Unit)))))
check(F.rot == 30 and math.abs(turned - 30) < 3, string.format("整体转了 30°（这辆转了 %.0f°）", turned))
T.tap(T.Enum.KeyCode.U)
R.run(0.4)
local tur = g1.e.def.turret and g1.e.model:GetAttribute("Ty")
check(F.tur == 45 and (not g1.e.def.turret or math.abs((tur or 0) - 45) < 1 or (g1.e.def.turret.arc ~= nil)), "U：炮塔转 45°（Ty = " .. tostring(tur) .. "）")

print("⑤ R 重摆：打过的、打掉的换新的，没挨过打的不动")
local keep = slotOf(3, function(s) return not s.hit end)
local keepE = keep and keep.e
local nDirty = 0
for _, s in ipairs(F.slots) do if s.hit or not (s.e and s.e.alive) then nDirty = nDirty + 1 end end
local sent0 = #R.sent
T.tap(T.Enum.KeyCode.R)
T.runUntil(function() return #F.queue == 0 end, 20, 0.05)
R.run(0.5)
local resetN = nil
for i = sent0 + 1, #R.sent do
  local x = R.sent[i]
  if x.name == "Msg" and x.args[2] == "arm.reset" then resetN = x.args[3] end
end
check(resetN == nDirty, "重摆了 " .. tostring(resetN) .. " 个（打过 / 打掉的 " .. nDirty .. " 个）")
local allOk, stillHit = true, 0
for _, s in ipairs(F.slots) do
  if not (s.e and s.e.alive) then allOk = false end
  if s.hit then stillHit = stillHit + 1 end
end
check(allOk and stillHit == 0, "全部摆回来了、都是新的（还记着打过的 " .. stillHit .. " 个）")
check(keep and keep.e == keepE, "没挨过打的那辆还是原来那辆（不重搭模型）")
local nVeh = 0
for _, e in ipairs(G.vehicles) do if not e.alive then nVeh = nVeh + 1 end end
check(nVeh == 0, "车表里没有留下收走的死车（" .. nVeh .. " 辆）")

print("⑥ 按住 H 回机库：靶场 20 秒后收掉")
T.key(T.Enum.KeyCode.H, true)
R.run(1.3)
T.key(T.Enum.KeyCode.H, false)
T.runUntil(function() return G.armoryOf(P) == nil end, 5, 0.05)
R.run(1)
check(G.armoryOf(P) == nil and not C.armoryOn(), "退出了测试场")
T.runUntil(function() return T.findNamed("HangarTest") ~= nil end, 10, 0.1)
check(T.findNamed("HangarTest") ~= nil and T.findNamed("HangarArmory") ~= nil, "机库回来了（「试驾」「武器测试场」都在）")
local tagsLeft = tags and #tags:GetChildren() or 0
check(tagsLeft == 0, "靶子头上的名字收掉了（" .. tagsLeft .. "）")
T.runUntil(function() return G.armoryField() == nil end, 30, 0.2)
check(G.armoryField() == nil, "没人了：靶场收掉")
local left = 0
for _, e in ipairs(G.ents) do if e.alive and e.model:GetAttribute("ArmTarget") then left = left + 1 end end
check(left == 0, "靶子一辆不剩（" .. left .. "）")
local c2 = os.clock()
R.run(2)
local perSecOff = (os.clock() - c2) / 2
print(string.format("   模拟器一秒（30 帧，服务器 + 客户端）真 CPU：有靶场 %.2f 秒、收掉以后 %.2f 秒", perSecOn, perSecOff))
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 800))
T.summary()

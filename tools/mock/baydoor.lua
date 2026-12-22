-- 弹舱门跟 RCS（模拟器）：python3 tools/mock/run.py tools/mock/baydoor.lua
--   用户 12-08「挂导弹要能影响隐身 你把rcs做的细节一点」：开着门的弹舱是个大空腔（Rcs.lua），原来选中弹舱里的弹门就一直开着——改成照真机
--   ① 歼-20 选着主弹舱里的霹雳-15：门关着（Bay 0），从正前方看 RCS 跟干净的一样小
--   ② 按一下 F：门先开（没开到位不出弹），开到位放弹；开门的时候正前方看 RCS 大两百倍、正下方大几倍（本来就是整片机腹）
--   ③ 放完一秒多门关上，RCS 回到小的
--   ④ 侧弹舱的霹雳-10：导引头关着不转出去（BayS 0）；R 开导引头 → 挂架把弹转出去（歼-20 闭门：门开、转出、门关），弹挂在外面 RCS 变大；关了导引头收回来
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check

local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 6502, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 60)
local P = G.P[me]
P.team = "atk"
me.Team = G.TEAM.atk
me.Neutral = false
me:SetAttribute("Side", "atk")
G.pushOne(P)
R.run(1)
local C = T.C
local CFr = R.CFrame
T.actAs(me, "deploy", "rifle", "base")
R.run(2)
T.runUntil(function() return G.round.phase == "battle" end, 120)
local RS = R.services.ReplicatedStorage
local AD = R.require(RS:FindFirstChild("AirDefs"))
local RC = AD.Rcs
check(RC ~= nil and RC.emAt ~= nil, "AirDefs.Rcs 在（Rcs.lua）")
local gy = math.max(G.Map.ground(0, 0), 0)
local p0 = V3(0, gy + 1500, 0)
local jet = G.spawnAircraft("atk", "j20", CF(p0.X, p0.Y, p0.Z), nil, P)
P.char:PivotTo(CF(p0.X + 4, p0.Y, p0.Z))
T.act("enterVeh", jet.id)
R.run(0.3)
local st = C.fly
check(st ~= nil and st.pilot, "坐进歼-20")
if not st then T.summary() return end
st.ground, st.gear, st.gearWant = false, 0, 0
local hold = R.Heartbeat:Connect(function()
  if C.fly then
    C.fly.cf = CFr.lookAt(p0, p0 + V3(0, 0, -1))
    C.fly.vdir, C.fly.spd, C.fly.vel = V3(0, 0, -1), 0, V3(0, 0, -200)
  end
end)
local em = jet.model
-- 从正前方 / 正下方 20 公里看这架的 σ（服务器同步过来的属性：Bay / BayS / Stores / Load）
local function sigFront() return RC.emAt(em, jet.root.CFrame, jet.root.CFrame.Position + V3(0, 0, -20000), "X", AD) end
local function sigBelow() return RC.emAt(em, jet.root.CFrame, jet.root.CFrame.Position + V3(0, -20000, 0), "X", AD) end
local function slotOf(wid)
  for i, w in ipairs(st.wl) do if w == wid then return i end end
  return nil
end
local function myShots()
  local n = 0
  for _, s in ipairs(G.shots or {}) do if s.byEnt == jet.id and s.kind == "missile" then n = n + 1 end end
  return n
end

print("① 选着主弹舱里的霹雳-15：门关着")
local iP15 = slotOf("pl15")
check(iP15 ~= nil, "挂着霹雳-15（" .. table.concat(st.wl, " ") .. "）")
if iP15 then st.wi = iP15 end
R.run(1.2)
local f0, b0 = sigFront(), sigBelow()
check((st.bay or 0) < 0.05 and (em:GetAttribute("Bay") or 0) < 0.05, string.format("选着弹舱里的弹，门关着（客户端 %.2f、属性 %s）", st.bay or -1, tostring(em:GetAttribute("Bay"))))
check(f0 < 0.05, string.format("从正前方看 RCS %.4f m²（隐身）", f0))

print("② 按一下发射：先开门，开到位再放弹")
local n0 = myShots()
T.key(T.Enum.KeyCode.F, true)
R.run(1 / 30)
T.key(T.Enum.KeyCode.F, false)
R.run(0.1)
check(myShots() == n0 and st.bayReq ~= nil and (st.bay or 0) < 0.9, string.format("刚按下：门正在开（%.2f），弹还没出去", st.bay or -1))
local firedAt, bayAtFire, sigOpenF, sigOpenB = nil, nil, nil, nil
local t = 0
T.runUntil(function()
  t = t + 1 / 30
  if not sigOpenB and (em:GetAttribute("Bay") or 0) > 0.8 then sigOpenF, sigOpenB = sigFront(), sigBelow() end
  if myShots() > n0 and not firedAt then firedAt, bayAtFire = t, st.bay end
  return firedAt ~= nil and sigOpenB ~= nil
end, 3)
check(firedAt ~= nil and firedAt > 0.2 and firedAt < 1.2 and (bayAtFire or 0) >= 0.9,
  string.format("门开到位（%.2f）才放：按下 %.2f 秒后出弹", bayAtFire or -1, (firedAt or -1) + 0.13))
check(sigOpenB ~= nil and sigOpenB > b0 * 5 and sigOpenF > f0 * 20,   -- 正下方本来就是整片机腹（几 m²），开门再大几倍；正前方大两百倍
  string.format("门开着：正下方 RCS %.4f → %.2f m²、正前方 %.4f → %.3f m²", b0, sigOpenB or -1, f0, sigOpenF or -1))

print("③ 放完门关上")
T.runUntil(function() return (st.bay or 1) < 0.05 and (em:GetAttribute("Bay") or 1) < 0.05 end, 3)
check((st.bay or 1) < 0.05, string.format("放完一秒多门关上（%.2f）", st.bay or -1))
local f2 = sigFront()
check(f2 < 0.05, string.format("关上以后 RCS 又小了（正前方 %.4f m²）", f2))

print("④ 侧弹舱的霹雳-10：导引头开了才转出去")
local iP10 = slotOf("pl10")
check(iP10 ~= nil, "挂着霹雳-10")
if iP10 then
  st.wi = iP10
  st.lock, st.lockT = nil, 0
  R.run(1.5)
  check((st.bayS or 0) < 0.05, string.format("导引头关着：侧弹舱收着（%.2f）", st.bayS or -1))
  local fs0 = sigFront()
  C.flySeeker(true)
  T.runUntil(function() return (st.bayS or 0) > 0.98 and (em:GetAttribute("BayS") or 0) > 0.98 end, 3)
  check((st.bayS or 0) > 0.98, string.format("开了导引头：挂架把弹转出去（%.2f）", st.bayS or -1))
  local fs1 = sigFront()
  check(fs1 > fs0 * 5, string.format("弹挂在机身外面：正前方 RCS %.4f → %.3f m²", fs0, fs1))
  C.flySeeker(false)
  T.runUntil(function() return (st.bayS or 1) < 0.05 end, 3)
  check((st.bayS or 1) < 0.05, string.format("关了导引头：收回来（%.2f）", st.bayS or -1))
end
hold:Disconnect()
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | ", 1, math.min(#R.errors, 3)))
T.summary()

-- 击毁效果、音效、奖励（用户 11-26「击杀敌坦克准心莫名其妙会变成正方形 很难看 你自己设计一个击杀效果和音效以及奖励」）：
--   python3 tools/mock/run.py tools/mock/killfx.lua [shot=<目录>]
--   ① 命中标记、击毁确认是细条拼的（不再用「✕」字：字体里没有这个字形就画成方框）
--   ② 打掉一辆敌车：准星上击毁确认（斜杠 + 扩散的环 + 收拢的折角）、击毁音效（killConfirm 叠层）
--   ③ 奖励：服务器当场发金币（存档里真的加了）、报这一辆的研究点和 SP；准星右边一列「击毁 · 车名」+SP +金币 +研究点
local T = dofile(MOCK_DIR .. "/common.lua")
local R = T.R
local check = T.check

T.wtMode = true
T.matchMode = true
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.Config.Bots.minPerTeam = 0
G.Config.Match.wait = 4
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 9701, true)
T.runUntil(function() return G.round ~= nil end, 30)
local P = G.P[me]
local C = T.C
T.leaveMenu()
R.run(1)
local key = G.treeLineup(P)[1]
T.act("matchJoin", key)
T.runUntil(function() return G.round.phase == "prep" end, 15)
R.run(1)
T.runUntil(function() return T.findNamed("SpawnGo") ~= nil end, 10)   -- 局内是战雷的出击页（WtSpawn.lua）
T.press(T.findNamed("SpawnGo"))
T.runUntil(function() return P.vehicle ~= nil end, 10)
T.runUntil(function() return G.round.phase == "battle" end, 60, 1 / 10)
-- 等电脑车上场，挑一辆敌车
local victim = nil
T.runUntil(function()
  for _, e in ipairs(G.aiVehicles or {}) do if e.alive and e.team ~= P.team then victim = e return true end end
  return false
end, 60, 1 / 10)
check(victim ~= nil, "有一辆敌车（" .. tostring(victim and victim.def and victim.def.id) .. "）")
if not victim then T.summary() return end

print("① 打中：标记是细条拼的")
R.as("client", function() C.hitMarker("hit") end)
R.run(0.05)
local st = C.killFxState()
check(st.shown and not st.kill, "命中标记出来了（不是击毁）")
check(#T.texts("✕") == 0, "界面上没有「✕」字")

print("② 打掉它")
local coins0 = (P.data and P.data.coins) or 0
G.wtRaw = true
G.damageEnt(victim, 1e6, { P = P, team = P.team, name = me.Name })
G.wtRaw = nil
R.run(0.4)
st = C.killFxState()
check(st.kill and st.shown, "准星上是击毁确认")
local rs = C.killRewardState()
check(rs.shown, "准星右边出奖励一列")
check(rs.veh ~= "", "写着打掉的是哪一辆（" .. tostring(rs.veh) .. "）")
check(rs.coins:match("^%+%d+$") ~= nil and tonumber(rs.coins:sub(2)) > 0, "金币 " .. tostring(rs.coins))
check(rs.rp:match("^%+%d+$") ~= nil and tonumber(rs.rp:sub(2)) > 0, "研究点 " .. tostring(rs.rp))
check(rs.sp:match("^%+%d+$") ~= nil, "SP " .. tostring(rs.sp))
local gained = ((P.data and P.data.coins) or 0) - coins0
check(gained > 0 and ("+" .. gained) == rs.coins, string.format("金币当场到账：%d（界面写 %s）", gained, rs.coins))
check(#T.texts("✕") == 0, "击毁时也没有「✕」字（原来那个方框）")
local shotDir = TEST_ARGS and TEST_ARGS:match("shot=(%S+)")
if shotDir then
  R.run(0.25)
  local dump = dofile(MOCK_DIR .. "/uidump.lua")
  dump(T, me, shotDir .. "/killfx.json", true)
end
R.run(5)
check(not C.killRewardState().shown and not C.killFxState().shown, "几秒后都淡掉了")

print("④ 声音（12-02「击中和击杀音效太ai了 没有设计感」：SoundLib 真录音叠层）")
local RS = R.services.ReplicatedStorage
local SL = R.require(RS:FindFirstChild("SoundLib"))
local REAL = C.realSoundState()
local SKEYS = { "hitBody", "hitTink", "headTing", "killBoom", "killSub", "killClang", "killRing", "killTing", "coins" }
local keyOf = {}
local function loadAll()
  for _, k in ipairs(SKEYS) do
    check(SL[k] ~= nil and #SL[k].ids > 0, "SoundLib 有 " .. k)
    local l = {}
    for _, id in ipairs(SL[k].ids) do l[#l + 1] = "rbxassetid://" .. id keyOf[l[#l]] = keyOf[l[#l]] or {} keyOf[l[#l]][k] = true end
    REAL[k] = l
  end
end
loadAll()
local SN = C.killSndState()
local function ids(L)
  local out = {}
  for _, x in ipairs(type(L) == "table" and L or {}) do out[#out + 1] = x end
  return out
end
local function from(x, k) return x and keyOf[x.id] and keyOf[x.id][k] end
R.run(1)
R.as("client", function() C.killFxMark("hit") end)
local L1 = ids(SN.last)
check(#L1 == 2 and from(L1[1], "hitBody") and from(L1[2], "hitTink"), "打中：盾牌那一下「啪」+ 工字钢「叮」两层")
check(L1[2] and L1[2].reg and math.abs(L1[2].reg[2] - 0.12) < 1e-6 and L1[2].eq and L1[2].eq[1] <= -20, "「叮」只截头 0.12 秒、切掉低音")
local v1 = L1[1] and L1[1].vol
SN.last = nil
R.run(0.02)
R.as("client", function() C.killFxMark("hit") end)
check(SN.last == nil, "同一下（20 毫秒内）不再响第二声")
R.run(0.08)
R.as("client", function() C.killFxMark("hit") end)
local L2 = ids(SN.last)
check(#L2 == 2 and v1 and L2[1].vol < v1 * 0.8, string.format("机枪连着打中：后面的轻三成（%.2f → %.2f）", v1 or -1, L2[1] and L2[1].vol or -1))
R.run(0.5)
R.as("client", function() C.killFxMark("vkill") end)
local LK = ids(SN.last)
local has = {}
for _, x in ipairs(LK) do for k in pairs(keyOf[x.id] or {}) do has[k] = (has[k] or 0) + 1 end end
check(#LK == 5 and has.killBoom and has.killSub and has.killClang and has.killRing, "击毁车辆：金属罐「咚」+ 低频 +「哐」+ 工字钢「铛——」+ 铁砧（" .. #LK .. " 层）")
local ting = LK[5]
check(ting and from(ting, "killTing") and math.abs((ting.delay or 0) - 0.07) < 1e-6, "铁砧「叮」晚 70 毫秒")
check(ting and math.abs((ting.s[1] + ting.s[2]) / 2 - 0.728) < 0.01, "铁砧放慢到 0.728 倍（工字钢主音往上一个五度）")
local ring = LK[4]
check(ring and ring.echo and ring.reg and ring.reg[2] >= 0.99, "工字钢余振截满 1 秒、带一点回声")
R.run(1)
R.as("client", function() C.killFxMark("headkill") end)
local LI = ids(SN.last)
local hasI = {}
for _, x in ipairs(LI) do for k in pairs(keyOf[x.id] or {}) do hasI[k] = true end end
check(#LI == 5 and not hasI.killBoom and hasI.hitBody, "打死步兵轻一档：没有金属罐那一记，盾牌那一下放慢当「噗」")
check(LI[2] and LI[2].s[2] < 1, "「噗」放慢了（" .. tostring(LI[2] and LI[2].s[2]) .. "）")
R.as("client", function() C.streakSnd() end)
local LS = ids(SN.last)
check(#LS == 2 and from(LS[1], "killTing") and LS[1].delay > 0.1 and LS[2].delay > LS[1].delay, "连杀：铁砧接着往上两声")
local sp1, sp2 = LS[1] and (LS[1].s[1] + LS[1].s[2]) / 2, LS[2] and (LS[2].s[1] + LS[2].s[2]) / 2
check(sp1 and math.abs(sp1 - 0.973) < 0.01 and math.abs(sp2 - 1.214) < 0.01, string.format("八度、大十度（%.3f、%.3f 倍）", sp1 or -1, sp2 or -1))
R.as("client", function() C.killRewardShow({ veh = "T-72", sp = 100, coins = 50, rp = 30 }) end)
local LC = ids(SN.last)
check(#LC == 1 and from(LC[1], "coins") and math.abs(LC[1].delay - 0.28) < 1e-6, "奖励到账：硬币撒在水泥地上（晚 0.28 秒）")
-- 录音一条都没载上：退回原来叠出来的（不会没声音）
for _, k in ipairs(SKEYS) do REAL[k] = nil end
R.run(1)
R.as("client", function() C.killFxMark("vkill") end)
check(SN.last == "killConfirm", "录音没载上：击毁退回原来的 killConfirm")
R.as("client", function() C.streakSnd() end)
check(SN.last == "streak", "录音没载上：连杀退回原来的 streak")
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "))
T.summary()

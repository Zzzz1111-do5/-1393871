-- 直升机科技树（用户 11-25「直升机也做一下各个国家的」）：python3 tools/mock/run.py tools/mock/helitree.lua
--   ① 五国都有直升机树：每一架型号是直升机、有名字，挂的武器、机炮都有定义和名字
--   ② 车少的树不锁死：直升机树没有白送的（11-28 用户「送就只送1级载具 飞机要拿金币买」）；德国虎式、日本 AH-1S 前面隔着空级也能研究；研究完一架就开下一级
--     （11-26 用户「很多运输型直升机可以去掉了 实战没有意义」：纯运输的 CH-47、CH-47J、NH90 删了，挂火箭的多用途机留着）
--   ③ 出击：直升机停在本队的直升机坪上（不是跑道），落在地上
local T = dofile(MOCK_DIR .. "/common.lua")
local R = T.R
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
local AD = R.require(RS:FindFirstChild("AirDefs"))
local Lang = R.require(RS:FindFirstChild("Lang"))

print("① 五国都有直升机树")
local bad, n = {}, 0
for _, nat in ipairs(TT.NATIONS) do
  local L = TT.list[nat].heli
  if not L or #L < 1 then table.insert(bad, nat .. " 没有直升机") end   -- 德国删了 NH90 只剩虎式（低级别的正在补）
  for _, it in ipairs(L or {}) do
    n = n + 1
    local d = AD.get(it.play)
    if not d or d.kind ~= "heli" then table.insert(bad, it.key .. " 型号 " .. tostring(it.play)) end
    if not (Lang.zh["veh." .. it.play] and Lang.en["veh." .. it.play]) then table.insert(bad, it.key .. " 名字") end
    for _, s in ipairs(d and d.st or {}) do
      for _, w in ipairs(s.opts or {}) do
        if not AD.W[w] then table.insert(bad, it.play .. " 挂点 " .. s.name .. " 武器 " .. w) end
        if not Lang.zh["aw." .. w] then table.insert(bad, "aw." .. w .. " 没名字") end
      end
    end
    if d and d.gun and not (AD.W[d.gun] and Lang.zh["aw." .. d.gun]) then table.insert(bad, it.play .. " 炮 " .. d.gun) end
    for _, p in ipairs(d and d.presets or {}) do
      for _, w in pairs(p.map or {}) do if not AD.W[w] then table.insert(bad, it.play .. " 预设 " .. p.key .. " " .. w) end end
    end
  end
end
check(#bad == 0 and n >= 12, "每一架：型号是直升机、有名字、挂的武器都有（" .. n .. " 架）" .. (#bad > 0 and ("：" .. table.concat(bad, " ", 1, math.min(12, #bad))) or ""))
do   -- 纯运输（没有一个挂点）的不在树里
  local unarmed = {}
  for _, nat in ipairs(TT.NATIONS) do
    for _, it in ipairs(TT.list[nat].heli or {}) do
      local d = AD.get(it.play)
      if d and #(d.st or {}) == 0 then table.insert(unarmed, it.key) end
    end
  end
  check(#unarmed == 0 and TT.get("us_ch47") == nil and TT.get("jp_ch47j") == nil and TT.get("de_nh90") == nil,
    "纯运输直升机（CH-47、CH-47J、NH90）删了，树里每一架都挂得了武器" .. (#unarmed > 0 and ("（还有 " .. table.concat(unarmed, " ") .. "）") or ""))
end
check(AD.W.vikhr.guide == "laser" and AD.W.ataka.guide == "cmd" and Lang.zh["guide.cmd"] ~= nil, "导引方式：旋风激光驾束、攻击无线电指令")
check(AD.get("ka52").rotor2 ~= nil and AD.get("ka52").tail == nil, "卡-52 共轴双旋翼、没有尾桨")

print("② 车少的树不锁死")
local save = { res = {}, own = {}, rp = {}, cur = {} }
-- 11-28（用户「送就只送1级载具 飞机要拿金币买」）起直升机树没有白送的：要研究、拿金币买
local freeHeli = {}
for _, nat in ipairs(TT.NATIONS) do
  for _, it in ipairs(TT.list[nat].heli or {}) do if it.free then table.insert(freeHeli, it.key) end end
end
check(#freeHeli == 0, "直升机树没有白送的（" .. table.concat(freeHeli, " ") .. "）")
do   -- 12-01：中国攻击直升机一列、俄罗斯卡-58
  local okCn = TT.get("cn_z9w") and TT.get("cn_z9wa") and TT.get("cn_z10") and TT.get("cn_z10w") and TT.get("cn_z21") and TT.get("ru_ka58")
  check(okCn ~= nil and AD.get("ka58").rotor2 ~= nil and AD.get("ka58").tail == nil and AD.get("z9wa").like == "z9w" and AD.get("mi171").like == "mi8",
    "中国：直-9W → 直-9WA → 直-10 → 直-10W → 直-21、米-171 → 直-8；俄罗斯：卡-58（共轴双旋翼）")
end
do
  local before = TT.canResearch(save, "us_ah1w")
  save.res.us_uh60 = true
  check(not before and TT.canResearch(save, "us_ah1w") == true, "美国：研究完三级的 UH-60 才开四级的 AH-1W（白送的 UH-1N 在二级）")
  save.res.us_uh60 = nil
end
save.res.jp_ah1s = true
check(TT.rankOpen(save, "jp", "heli", 5) == true and TT.canResearch(save, "jp_uh60ja") == true, "日本：研究完三级的 AH-1S，四级一架都没有，五级照样开（隔着空级不锁死）；UH-60JA 能直接研究")
save.res.jp_ah1s = nil
local okMi28 = TT.canResearch(save, "ru_mi28")
save.res.ru_mi24 = true
check(not okMi28 and TT.canResearch(save, "ru_mi28") == true, "研究完米-24（三级），隔着空级的米-28（六级）才开")
check(TT.rankOpen(save, "us", "ground", 3) == false, "坦克树照旧：二级（M163）没研究不开三级")

print("③ 出击：停在直升机坪上")
local me = T.join("P1", 9801, true)
T.runUntil(function() return G.round and G.round.phase == "prep" end, 60)
local P = G.P[me]
P.team = "def"
me.Team = G.TEAM.def
me.Neutral = false
me:SetAttribute("Side", "def")
G.pushOne(P)
T.leaveMenu()
R.run(1)
T.act("treeNat", "us")
R.run(0.3)
do   -- 直升机要研究、买下才能上阵容（11-28 起不白送）：这里直接记成研究完、买下
  local t = G.treeOf(P)
  t.res.us_uh1n, t.own.us_uh1n = true, true
end
T.act("treeLineup", "us", { "us_uh1n" })
R.run(0.3)
check(G.treeLineup(P)[1] == "us_uh1n", "阵容里是 UH-1N（" .. tostring(G.treeLineup(P)[1]) .. "）")
T.runUntil(function() return G.round.phase == "battle" end, 200, 1 / 10)
do   -- 用户 11-25：第一辆必须是地面车、飞机要攒 SP——这里测直升机本身，当作已经开地面车攒够了
  local s0 = G.wtState(P)
  s0.ground, s0.sp = true, 5000
end
T.act("deployVeh", "us_uh1n")
T.runUntil(function() return P.alive and P.vehicle ~= nil end, 20)
local e = P.vehicle
check(e ~= nil and e.def and e.def.id == "uh1n" and e.def.kind == "heli", "坐进 UH-1N 了（" .. tostring(e and e.def and e.def.id) .. "）")
if e then
  local pos = e.root.CFrame.Position
  local bd = math.huge
  for _, p in ipairs(G.pads or {}) do
    if p.heli and p.team == P.team then
      local dv = p.base.Position - pos
      bd = math.min(bd, math.sqrt(dv.X * dv.X + dv.Z * dv.Z))
    end
  end
  check(bd < 30, string.format("停在本队的直升机坪上（离最近的坪 %.1f 格）", bd))
  check(e.onGround == true, "在地上")
end
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 600))
T.summary()

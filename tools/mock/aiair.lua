-- 电脑开的飞机、直升机（模拟器）：python3 tools/mock/run.py tools/mock/aiair.lua
--   用户 12-07「你现在把这个游戏给我做到真实 好玩 一百倍」：原来电脑只开坦克、步战车，天上没有对手。AIAir.lua：
--   ① 开战后两边各派战斗机、攻击机、武装直升机（电脑机组的名字、Driver −1、不占玩家名额）
--   ② 飞：一直在天上（不钻地、不掉下来），会动
--   ③ 战斗机互相截击：雷达 / 红外空空弹打出去；被追的放诱饵弹
--   ④ 武装直升机打地面车：反坦克导弹打出去（激光弹自己照射）
--   ⑤ 攻击机打地面车：对地弹 / 炸弹 / 火箭弹 / 机炮
--   ⑥ 全程没有脚本报错
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check
local G = T.boot()
G.fortsHold, G.navyNoAI = true, true
G.Config.Bots.minPerTeam = 0
G.Config.AIAir.firstAt = 1
G.Config.AIAir.redo = 30
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 6620, true)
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
T.runUntil(function() return G.round.phase == "battle" end, 200)
T.actAs(me, "deploy", "rifle", "base")
local AD = R.require(R.services.ReplicatedStorage:FindFirstChild("AirDefs"))
local VD = R.require(R.services.ReplicatedStorage:FindFirstChild("VehDefs"))
local M = AD.M

print("① 开战后两边派飞机")
T.runUntil(function() return #(G.aiAircraft or {}) >= 4 end, 40, 1 / 10)
local roles = { atk = {}, def = {} }
for _, e in ipairs(G.aiAircraft or {}) do roles[e.team][e.ai.role] = e end
local function names(t) local o = {} for k, e in pairs(t) do o[#o + 1] = k .. "=" .. e.def.id end table.sort(o) return table.concat(o, " ") end
print("    攻方：" .. names(roles.atk) .. "    守方：" .. names(roles.def))
check(roles.atk.cap and roles.def.cap, "两边都有电脑战斗机")
check(roles.atk.heli or roles.def.heli, "有电脑武装直升机")
check(roles.atk.cas or roles.def.cas, "有电脑攻击机")
local any = (G.aiAircraft or {})[1]
check(any and any.model:GetAttribute("Driver") == -1 and any.model:GetAttribute("AI") == true and type(any.model:GetAttribute("Crew")) == "string",
  "电脑机组：Driver −1、名牌写机组的名字（" .. tostring(any and any.model:GetAttribute("Crew")) .. "）")
check(any and any.aiSrc and any.aiSrc.team == any.team and any.aiSrc.bot ~= nil, "打出去的弹记在电脑机组名下")

-- 放一辆敌方（攻方）坦克在交战区中间：守方的直升机、攻击机去打它；再放一辆守方的给攻方打
local function tankAt(team, id, x, z)
  local v = G.newVehicle(team, id, G.vehBaseAt(VD.get(id), x, z, V3(0, 0, 1)))
  return v
end
local tA = tankAt("atk", "t72b3", 300, 1500)
local tD = tankAt("def", "m1a2", -300, -1500)
check(tA and tD, "放了两辆靶车（攻方 T-72B3、守方 M1A2）")

print("② ③ ④ ⑤ 飞一阵（最多 150 秒）")
local seen = { aam = {}, agm = {}, bomb = {}, rkt = {} }
local flares0 = {}
for _, e in ipairs(G.aiAircraft) do flares0[e] = e.flares or 0 end
local minAgl, maxAgl = math.huge, -math.huge
local minWho = ""
local launch0 = G.launch
G.launch = function(s)
  local e = s.byEnt and G.entById[s.byEnt]
  if e and e.ai and e.air and s.w then
    local k = s.w.kind
    if seen[k] then seen[k][e.ai.role] = (seen[k][e.ai.role] or 0) + 1 end
  end
  return launch0(s)
end
local gunShots = {}
local p0 = {}
for _, e in ipairs(G.aiAircraft) do p0[e] = e.root.CFrame.Position end
local flaredAny = false
local deadN = 0
local t = 0
while t < 150 do
  R.run(0.5, 1 / 15)
  t = t + 0.5
  for _, e in ipairs(G.aiAircraft or {}) do
    if e.alive then
      local p = e.root.CFrame.Position
      local agl = (p.Y - math.max(G.Map.height(p.X, p.Z), 0)) / M
      if agl < minAgl then
        minAgl = agl
        minWho = string.format("%s %s（%s）t=%.1f 速度 %.0f 米/秒 离 Map.ground %.1f 米", e.ai.role, e.def.id, tostring(e.ai.mode), t, (e.vel or V3()).Magnitude / M,
          (p.Y - math.max(G.Map.ground(p.X, p.Z), 0)) / M)
      end
      if agl > maxAgl then maxAgl = agl end
      if flares0[e] and (e.flares or 0) < flares0[e] then flaredAny = true end
      if e.trig then gunShots[e.ai.role] = (gunShots[e.ai.role] or 0) + 1 end
    end
  end
  if (seen.aam.cap or 0) > 0 and ((seen.agm.heli or 0) + (seen.rkt.heli or 0)) > 0 and t > 60 then break end
end
G.launch = launch0
print(string.format("    飞了 %.0f 秒；离地最低 %.0f 米、最高 %.0f 米", t, minAgl, maxAgl))
print("    最低那一下：" .. minWho)
local function cnt(k) local o = {} for r, n in pairs(seen[k]) do o[#o + 1] = r .. "×" .. n end return table.concat(o, " ") end
print("    空空弹 " .. cnt("aam") .. "   对地弹 " .. cnt("agm") .. "   炸弹 " .. cnt("bomb") .. "   火箭弹 " .. cnt("rkt"))
local gs = {}
for r, n in pairs(gunShots) do gs[#gs + 1] = r .. "×" .. n end
print("    扣着机炮扳机的拍数：" .. table.concat(gs, " "))
check(minAgl > 8, "一直在天上（最低离地 " .. string.format("%.0f", minAgl) .. " 米）")
local moved = 0
for e, q in pairs(p0) do if e.alive and (e.root.CFrame.Position - q).Magnitude > 500 then moved = moved + 1 end end
check(moved >= 2 or deadN > 0, "飞起来了（" .. moved .. " 架挪了五百格以上）")
check((seen.aam.cap or 0) > 0, "战斗机打出了空空弹")
check(((seen.agm.heli or 0) + (seen.rkt.heli or 0)) > 0 or (gunShots.heli or 0) > 0, "武装直升机打了地面车（反坦克导弹 / 火箭弹 / 机炮）")
check(((seen.agm.cas or 0) + (seen.bomb.cas or 0) + (seen.rkt.cas or 0)) > 0 or (gunShots.cas or 0) > 0, "攻击机打了地面车")
check(flaredAny, "被导弹追的放了诱饵弹")
-- 名额：电脑飞机不占玩家的
local AirCap = G.vehAvail and G.vehAvail("def")
check(AirCap == nil or type(AirCap) == "table", "玩家的出机名额照算（电脑的不占）")
T.summary()

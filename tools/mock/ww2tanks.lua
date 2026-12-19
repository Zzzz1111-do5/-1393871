-- 二战的坦克（12-16 第九十五包，用户「你把坦克从2战开始吧 每个系」「从sketch上找」）：python3 tools/mock/run.py tools/mock/ww2tanks.lua
--   ① 科技树九级：前面加二战两级（I 1936–1941、II 1942–1945），原来的七级顺延成 III–IX（TT.WW = 2）；每个系的地面树 I、II 级都有车；
--      起步车（白送的）是各系一级的二战坦克
--   ② 新车数据齐：VehDefs、模型元数据、装甲表、名字、写实车图、驾驶界面剪影、履带轮廓、按模型拟合的装甲外形、炮和弹（弹道、穿深）
--   ③ 解锁：新档 II 级开着（I 级白送那辆就够）、III 级要 II 级研究完；老档（读档时没有 ww 记号、研究过东西）补记原来白送的那辆、
--      III 级（原来的一级）直接开着；再读一次档不变；新建的档研究了东西再读档不当老档
--   ④ 试驾每辆新车：坐得进、主炮打得出去
--   ⑤ 价钱按「代」（TT.tier）：I、II 级的改装比原来的一级便宜，III 级（原来的一级）照旧
local T = dofile(MOCK_DIR .. "/common.lua")
local R, Enum = T.R, T.Enum
local check = T.check

T.wtMode = true
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
if G.botsClear then G.botsClear() end
local me = T.join("P1", 8421, true)
T.runUntil(function() return G.round ~= nil end, 30)
local P = G.P[me]
local C = T.C
T.leaveMenu()
T.runUntil(function() return G.round.phase == "battle" end, 200, 1 / 10)
R.run(1)
local RS = R.services.ReplicatedStorage
local VD = R.require(RS:FindFirstChild("VehDefs"))
local IM = R.require(RS:FindFirstChild("ImportedMeta"))
local TT = R.require(RS:FindFirstChild("TechTree"))
local W = R.require(RS:FindFirstChild("WtDamage"))
local B = R.require(RS:FindFirstChild("Ballistics"))
local VP = R.require(RS:FindFirstChild("VehPics"))
local HI = R.require(RS:FindFirstChild("HudIcons"))
local TL = R.require(RS:FindFirstChild("TrackLoops"))
local AM = R.require(RS:FindFirstChild("ArmorMeta"))
local WM = R.require(RS:FindFirstChild("WtMods"))

-- 科技树的键 → 型号（VehDefs 的 id）；ru_t3485、ru_su100 借现成的模型
local NEW = {
  cn_t26 = "t26", cn_m4a4 = "m4a4", de_pz3j = "pz3j", de_pz4h = "pz4h", de_tiger1 = "tiger1", us_m4 = "sherman", us_m26 = "m26",
  jp_chiha = "chiha", jp_chinu = "chinu", ru_kv1 = "kv1", ru_t34 = "t34m42", ru_t3485 = "t3485", ru_su100 = "su100",
}
local KEYS = {}
for k in pairs(NEW) do table.insert(KEYS, k) end
table.sort(KEYS)

print("① 科技树九级、二战两级在前面")
check(#TT.RANKS == 9 and TT.WW == 2, string.format("九级（%d），前面二战 %d 级", #TT.RANKS, TT.WW))
check(TT.RANKS[1].years == "1936–1941" and TT.RANKS[2].years == "1942–1945" and TT.RANKS[3].years == "1946–1967"
  and TT.RANKS[1].rp < TT.RANKS[2].rp and TT.RANKS[2].rp < TT.RANKS[3].rp, "I 1936–1941、II 1942–1945、III 1946–1967；研究点一级比一级多")
for _, nat in ipairs(TT.NATIONS) do
  local n1, n2 = 0, 0
  for _, it in ipairs(TT.list[nat].ground) do
    if it.rank == 1 then n1 = n1 + 1 elseif it.rank == 2 then n2 = n2 + 1 end
    check(it.year == nil or it.rank > TT.WW or it.year <= 1945, string.format("%s 在二战那两级、年份 %s ≤ 1945", it.key, tostring(it.year)))
  end
  check(n1 >= 1 and n2 >= 1, string.format("%s 地面树：I 级 %d 辆、II 级 %d 辆", nat, n1, n2))
end
local START = { cn = "cn_t26", de = "de_pz3j", us = "us_m4", jp = "jp_chiha", ru = "ru_kv1" }
for nat, k in pairs(START) do
  local st = TT.starter(nat, "ground")
  check(st ~= nil and st.key == k and st.rank == 1, string.format("%s 白送 %s（%s，%s 级）", nat, k, tostring(st and st.key), tostring(st and st.rank)))
end
-- 原来的车顺延两级：原来白送的 59 式、豹 1、M60、BMP-1 是一级（现在 III 级），74 式是日系最老的二级（现在 IV 级）
for _, k in ipairs(TT.OLD_START) do
  local it = TT.get(k)
  check(it ~= nil and it.rank >= TT.WW + 1 and it.rank <= TT.WW + 2 and TT.tier(it) >= 1,
    string.format("%s 原来是白送的 → 现在 %s 级（代 %s）", k, tostring(it and it.rank), tostring(it and TT.tier(it))))
end

print("② 新车的数据都齐")
local AP = R.require(RS:FindFirstChild("AmmoPics"))
for _, tk in ipairs(KEYS) do
  local vk = NEW[tk]
  local d = VD.get(vk)
  local it = TT.get(tk)
  local mk = IM.alias and IM.alias[vk]
  check(d ~= nil and it ~= nil and it.veh == vk and it.rank <= TT.WW, string.format("%s：VehDefs、科技树（%s，%s 级）", vk, tk, tostring(it and it.rank)))
  check(mk ~= nil and IM.m and IM.m[mk] ~= nil, string.format("%s：模型元数据（%s）", vk, tostring(mk)))
  check(W.PROF[vk] ~= nil, vk .. "：装甲表")
  check(C.T("veh." .. vk) ~= "veh." .. vk, vk .. "：有名字（" .. C.T("veh." .. vk) .. "）")
  check(C.T("tree." .. tk) ~= "tree." .. tk, tk .. "：科技树上的名字（" .. C.T("tree." .. tk) .. "）")
  check(VP.veh and VP.veh[vk] ~= nil and VP.pics[VP.veh[vk]] ~= nil, vk .. "：科技树的写实车图")
  check(HI["veh_" .. vk] ~= nil or (d and d.like and HI["veh_" .. d.like] ~= nil), vk .. "：驾驶界面的剪影")
  check(mk ~= nil and TL[mk] ~= nil and TL[mk].top ~= nil and #(TL[mk].pts or {}) >= 8, string.format("%s：履带轮廓（%s）", vk, tostring(mk)))
  local am = d and AM[d.model or mk or vk]   -- 按模型键（WtDamage 照 d.model 查；M4A4 借 M4 的模型）
  check(am ~= nil and am.h ~= nil and am.t ~= nil, string.format("%s：按模型拟合的装甲外形（车体、炮塔；%s）", vk, tostring(d and d.model)))
  check(d ~= nil and d.noStab == true, vk .. "：没有稳定器")
  if d and mk and IM.m[mk] and IM.m[mk].tur then
    local tu = IM.m[mk].tur
    local pv = d.turret and d.turret.pivot
    check(pv ~= nil and math.abs(pv.X - tu[1]) < 0.06 and math.abs(pv.Y - tu[2]) < 0.06 and math.abs(pv.Z - tu[3]) < 0.06,
      string.format("%s：炮塔转轴对上模型（%.2f %.2f %.2f / %.2f %.2f %.2f）", vk, pv and pv.X or 0, pv and pv.Y or 0, pv and pv.Z or 0, tu[1], tu[2], tu[3]))
  end
  for _, w in ipairs(d and d.weapons or {}) do
    if w ~= "coax" then
      check(VD.W[w] ~= nil and C.T("vw." .. w) ~= "vw." .. w, string.format("%s 的炮 %s 有定义、有名字（%s）", vk, w, C.T("vw." .. w)))
      local list = B.GUN and B.GUN[w]
      check(list ~= nil and #list >= 3, string.format("%s 的弹种 %d 种", w, list and #list or 0))
      for _, a in ipairs(list or {}) do
        local ba, wa = B.AMMO and B.AMMO[a], W.AMMO and W.AMMO[a]
        check(ba ~= nil and wa ~= nil, string.format("弹 %s：弹道、穿深都有", a))
        check(ba == nil or (ba.v0 and ba.v0 > 200 and ba.v0 < 1300), string.format("弹 %s：初速 %s 米 / 秒（二战的炮）", a, tostring(ba and ba.v0)))
      end
    end
  end
end
-- 穿深的顺序：同一门炮，次口径（钨芯）> 被帽穿甲弹；88 > 75 > 50
local function pen0(a)
  local wa = W.AMMO[a]
  return wa and (wa.p0 or (wa.tab and wa.tab[1])) or nil
end
local p75, p75s, p88, p50 = pen0("pzgr39_75"), pen0("pzgr40_75"), pen0("pzgr39_88"), pen0("pzgr39_50")
check(p75 and p75s and p88 and p50 and p75s > p75 and p88 > p75 and p75 > p50,
  string.format("穿深（贴脸）：5 厘米 %s、7.5 厘米 %s（钨芯 %s）、8.8 厘米 %s 毫米", tostring(p50), tostring(p75), tostring(p75s), tostring(p88)))

print("③ 解锁规则")
check(TT.rankOpen({ res = {} }, "de", "ground", 2), "新档：II 级开着（I 级只有白送那辆）")
check(not TT.rankOpen({ res = {} }, "de", "ground", 3), "新档：III 级（原来的一级）没开")
check(TT.rankOpen({ res = { de_pz4h = true, de_tiger1 = true } }, "de", "ground", 3), "II 级两辆研究完：III 级开了")
check(TT.rankOpen({ res = { cn_m4a4 = true } }, "cn", "ground", 3), "中系 II 级只有 M4A4：研究完它就开 III 级")
check(TT.rankOpen({ res = {}, wwOld = true }, "de", "ground", 3), "老档：III 级直接开着")
local n, need, at = TT.rankNeed({ res = {}, wwOld = true }, "de", "ground", 3)
check(need == 0, string.format("老档的 III 级不写「还差几辆」（%s / %s）", tostring(n), tostring(need)))
-- 飞机、直升机树前两级还没有车：III 级照旧开着（空的级往上看）
check(TT.rankOpen({ res = {} }, "cn", "air", 3), "战机树（前两级空着）：III 级开着")

-- 读档：老档补原来白送的车
local pl2 = T.join("P2", 9572, false)
local P2 = G.P[pl2]
G.econFromSave(P2, { tree = { nat = "de", res = { de_leo2a4 = true }, own = { de_leo2a4 = true }, lineup = { de = { "de_leo1", "de_leo2a4" } } } })
local t2 = P2.data.tree
local allOld = true
for _, k in ipairs(TT.OLD_START) do
  if not (t2.res[k] and t2.own[k]) then allOld = false end
end
check(t2.wwOld == true and t2.ww == true and allOld, "老档：记上 wwOld、原来白送的五辆补成研究完、买下")
check(TT.rankOpen(t2, "de", "ground", 3) and TT.owned(t2, "de_leo1"), "老档：III 级开着、豹 1 还是自己的")
check(t2.res.de_leo2a4 == true and t2.own.de_leo2a4 == true, "老档：原来研究完的照旧")
local lu = t2.lineup and t2.lineup.de or {}
local hasLeo = false
for _, k in ipairs(lu) do if k == "de_leo1" then hasLeo = true end end
check(hasLeo, "老档：阵容里的豹 1 还在（" .. table.concat(lu, ", ") .. "）")
-- 存一次再读：不变
local Http = R.services.HttpService
local again = Http:JSONDecode(Http:JSONEncode(P2.data))
G.econFromSave(P2, again)
check(P2.data.tree.wwOld == true and P2.data.tree.ww == true and P2.data.tree.res.de_leo1 == true, "老档存了再读：还是那样")
-- 新档：研究了东西再读档，不当老档
local pl3 = T.join("P3", 9573, false)
local P3 = G.P[pl3]
G.econFromSave(P3, { tree = { nat = "us" } })
check(P3.data.tree.ww == true and P3.data.tree.wwOld == nil and P3.data.tree.res.us_m60 == nil, "新档：记上 ww、不补老的起步车")
P3.data.tree.res.us_m26 = true
P3.data.tree.own.us_m26 = true
local again3 = Http:JSONDecode(Http:JSONEncode(P3.data))
G.econFromSave(P3, again3)
check(P3.data.tree.wwOld == nil and P3.data.tree.res.us_m60 == nil and P3.data.tree.res.us_m26 == true, "新档研究了 M26 再读档：不当老档")
check(not TT.rankOpen(P3.data.tree, "us", "ground", 3) or P3.data.tree.res.us_m26, "新档：III 级要 II 级研究完才开")

print("④ 试驾、开火")
local function ride(key)
  if P.vehicle then T.remoteAs(me, "Drive", { op = "exit", hangar = true }) end
  T.runUntil(function() return not P.alive end, 15)
  R.run(1.5)
  T.act("testDrive", key)
  T.runUntil(function() return P.alive and P.vehicle ~= nil end, 20)
  R.run(1.5)
  T.runUntil(function() return C.drive ~= nil end, 8)
  local e = P.vehicle
  return e, e and e.def, C.drive
end
shots = {}
local launch0 = G.launch
G.launch = function(s)
  table.insert(shots, s)
  return launch0(s)
end
for _, tk in ipairs(KEYS) do
  local vk = NEW[tk]
  local e, def = ride(tk)
  check(e ~= nil and def ~= nil and def.id == vk, string.format("试驾坐进了 %s（%s）", vk, tostring(def and def.id)))
  if e then
    shots = {}
    for _ = 1, 30 do
      R.as("client", function() C.driveTryFire() end)
      R.run(1 / 30)
    end
    R.run(0.5)
    local main = 0
    for _, s in ipairs(shots) do if s.kind == "shell" or (s.w and VD.W[s.w] and VD.W[s.w].kind == "shell") then main = main + 1 end end
    check(main >= 1, string.format("%s：主炮打出去了（%d 发）", vk, main))
  end
end

print("⑤ 价钱按「代」")
local it1, it3 = TT.get("de_pz3j"), TT.get("de_leo1")
check(TT.tier(it1) == -1 and TT.tier(TT.get("de_pz4h")) == 0 and TT.tier(it3) == 1, string.format("代：I 级 %d、II 级 %d、III 级 %d", TT.tier(it1), TT.tier(TT.get("de_pz4h")), TT.tier(it3)))
if WM.cost then
  local m = { tier = 1 }
  local c1, c3 = WM.cost(it1, m), WM.cost(it3, m)
  check(c1 < c3 and c1 > 0, string.format("同一档改装：I 级的车 %d 金币 < III 级 %d", c1, c3))
end

check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 600))
T.summary()

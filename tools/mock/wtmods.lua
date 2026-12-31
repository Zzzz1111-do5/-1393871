-- 每辆车的改装（模拟器）：python3 tools/mock/run.py tools/mock/wtmods.lua
--   用户 12-04「每一个坦克的改造都开一个科技树 且要有合载具科技树一样的风格」「机制还原是基础」：地面车的改装照战雷那一辆车的改装表
--   （WtMods / WtModTrees / WtShells：哪几项、在哪一栏第几级、弹药哪几种原厂就有哪几种要研究），研究完要买下才装上。
--   ① 数据：每辆地面车都有自己的改装树（栏、级、价钱、名字齐全；弹的改装指到这辆车打得了的弹）；几辆车对一下战雷的排法
--   ② 效果：原厂功率 / 炮塔转速 / 俯仰是资料卡的 0.885 / 0.85 / 0.80，装满回到 1；T-72B3 的 UBH 换发动机；原厂只带原厂弹
--   ③ 原厂车出击：车上的属性（加速、炮塔、研究过的弹、灭火器一次）、没有烟幕弹、能修（慢）、没研究的弹打不出去
--   ④ 一局结束：改装拿研究点——研究完了（还没买），不算装上
--   ⑤ 买下：金币不够被拒；够了扣钱、装上；每一级买下两项开下一级
--   ⑥ 装上以后重新出击：属性变了、烟幕弹有了、研究了的弹打得出去
--   ⑦ 改装界面（ModTree.lua）：三栏四级的卡片树、点一张看详情、「研究」「购买」
--   ⑧ 乘员：一局攒经验、升级给技能点、点「装填」，重新出车装填快了（CrewRel）
--   ⑨ 老存档：12-04 以前那套通用改装对到现在这辆车的对应项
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
local WM = R.require(RS:FindFirstChild("WtMods"))
local WC = R.require(RS:FindFirstChild("WtCrew"))
local BAL = R.require(RS:FindFirstChild("Ballistics"))
local VD = R.require(RS:FindFirstChild("VehDefs"))
local function near(a, b, tol) return type(a) == "number" and math.abs(a - b) <= (tol or 0.002) end
local function find(t, v) for i, x in ipairs(t or {}) do if x == v then return i end end return nil end

print("① 数据")
local bad, nGround, nMods = {}, 0, 0
for key, it in pairs(TT.byKey) do
  local list = WM.list(it)
  if it.branch == "ground" then
    nGround = nGround + 1
    local tr = WM.tree(it)
    if not tr then
      table.insert(bad, key .. " 没有改装树")
    else
      if #list ~= #tr.mods then table.insert(bad, key .. " 项数不对") end
      local d = VD.get(it.play)
      for _, m in ipairs(list) do
        nMods = nMods + 1
        if not (m.zh and m.en and m.fx and m.cls and m.tier and m.tier >= 1 and m.tier <= 4) then table.insert(bad, key .. ":" .. m.key .. " 缺字段") end
        if WM.cost(it, m) <= 0 or WM.price(it, m) <= 0 then table.insert(bad, key .. ":" .. m.key .. " 价钱") end
        if not m.shell and not WM.DEF[m.key] then table.insert(bad, key .. ":" .. m.key .. " 没登记") end
        if m.shell then
          local gl = BAL.gunList(m.w, d.id)
          if not (BAL.AMMO[m.shell] and gl and find(gl, m.shell)) then table.insert(bad, key .. ":" .. m.key .. " 的弹 " .. tostring(m.shell) .. " 这辆车打不了") end
          if BAL.needMod(d.id, m.shell) ~= m.key then table.insert(bad, key .. ":" .. m.shell .. " 没记成要研究") end
        end
      end
    end
  elseif #list < 6 then
    table.insert(bad, key .. " 改装太少")
  end
end
check(#bad == 0, string.format("%d 辆地面车都有自己的改装树（一共 %d 项），栏 / 级 / 价钱 / 名字齐全，弹的改装指到这辆车打得了的弹%s", nGround, nMods,
  (#bad > 0) and ("：" .. table.concat(bad, "；", 1, math.min(8, #bad))) or ""))
-- 对一下战雷的排法：T-72B3 二十二项，火力第一级有 3BM42、第三级 9M119M1、第四级 3BM60；防护第四级有 UBH
local itB3 = TT.get("ru_t72b3")
local function at(it, key) local m = WM.get(it, key) return m and (m.cls .. m.tier) or "?" end
check(#WM.list(itB3) == 22 and at(itB3, "125mm_ussr_APDS_FS_ammo_pack") == "fire1" and WM.get(itB3, "125mm_ussr_APDS_FS_ammo_pack").shell == "bm42"
  and at(itB3, "125mm_ussr_ATGM_ammo_pack") == "fire3" and at(itB3, "125mm_ussr_3BM42_APDS_FS_ammo_pack") == "fire4" and at(itB3, "t_72b3_2017_improvement") == "pro4"
  and at(itB3, "new_tank_tracks") == "mob1" and at(itB3, "art_support") == "fire4",
  "T-72B3：22 项；3BM42 火力 I、9M119M1 火力 III、3BM60 火力 IV、UBH 防护 IV、履带 机动 I、炮火支援 火力 IV")
local itM1 = TT.get("us_m1a2")
check(at(itM1, "120mm_DM_HEAT_FS_ammo_pack") == "fire1" and at(itM1, "120mm_M829A_APDS_FS_ammo_pack") == "fire4" and at(itM1, "modern_tank_laser_rangefinder") == "fire3"
  and at(itM1, "night_vision_system") == "fire4" and at(itM1, "tank_smoke_screen_system_mod") == "fire2",
  "M1A2：M830A1 火力 I、M829A2 火力 IV、激光测距 火力 III、夜视 火力 IV、烟幕弹 火力 II")
-- 原厂的弹（战雷：T-72B3 原厂只有 3BK18M 破甲弹和 3OF26 榴弹；M1A2 是 M830、M829；豹 2A4 只有 DM12）
local function stock(vid, wid) return table.concat(BAL.usable(wid, vid, {}), ",") end
check(stock("t72b3", "gun125r") == "bk18m,of26" and stock("m1a2base", "gun120a2") == "m830,m829" and stock("leo2a4", "gun120l44") == "dm12",
  "原厂的弹：T-72B3 " .. stock("t72b3", "gun125r") .. "、M1A2 " .. stock("m1a2base", "gun120a2") .. "、豹 2A4 " .. stock("leo2a4", "gun120l44"))
check(BAL.AMMO.bm60.v0 == 1660 and BAL.AMMO.m829a2.v0 == 1680 and BAL.AMMO.dm53.v0 == 1750, "弹的初速照战雷资料卡：3BM60 1660、M829A2 1680、DM53（L/55）1750 米 / 秒")
local it96 = TT.get("cn_96")
check(WM.nextKey(it96, {}, {}) == "new_tank_tracks", "原厂车先研究第一级的机动（履带）：" .. tostring(WM.nextKey(it96, {}, {})))
check(not WM.tierOpen(it96, { new_tank_tracks = true }, 2) and WM.tierOpen(it96, { new_tank_tracks = true, tank_tool_kit = true }, 2), "第一级买下两项才开第二级")

print("② 效果")
local fx0 = WM.fx(it96, {})
local tr96 = WM.tree(it96)
check(near(fx0.power, tr96.hp[2] / tr96.hp[1], 0.001) and near(fx0.power, 0.885, 0.002) and near(fx0.trav, tr96.trav[2] / tr96.trav[1]) and near(fx0.elev, tr96.elev[2] / tr96.elev[1]),
  string.format("96 式原厂：功率 ×%.3f（%d / %d 马力）、炮塔 ×%.3f、俯仰 ×%.3f", fx0.power, tr96.hp[2], tr96.hp[1], fx0.trav, fx0.elev))
check(fx0.repair and fx0.ext and fx0.extN == 1 and near(fx0.repK, 1.5) and not fx0.smoke and not fx0.arty and not fx0.crewRep and next(fx0.shells) == nil,
  "原厂：能修（慢五成）、灭火器一次、没有烟幕弹 / 炮火支援 / 乘员补充、没有研究过的弹")
local fxA = WM.fx(it96, WM.all(it96))
check(near(fxA.power, 1, 0.001) and near(fxA.accel, 1, 0.001) and fxA.trav == 1 and fxA.elev == 1 and fxA.turn == 1 and fxA.brake == 1 and fxA.disp == 1 and fxA.repK == 1 and fxA.extN == 2
  and fxA.smoke and fxA.arty and fxA.crewRep, string.format("装满：功率 ×%.3f、加速 ×%.3f、炮塔 / 俯仰 / 转向 / 刹车 / 散布 ×1、灭火器两次、烟幕弹 / 炮火支援 / 乘员补充都有", fxA.power, fxA.accel))
local fxF = WM.fx(it96, { new_tank_filter = true })
check(near(fxF.power, 0.885 * WM.HP_FILTER, 0.002), string.format("只装滤清器：功率 ×%.3f", fxF.power))
-- T-72B3：原厂 743 马力（V-84 的 840 × 0.885），滤清器 + 发动机到 840，UBH 换 V-92S2F 到 1130
local trB3 = WM.tree(itB3)
local fb0 = WM.fx(itB3, {})
local fb1 = WM.fx(itB3, { new_tank_filter = true, new_tank_engine = true })
local fb2 = WM.fx(itB3, { new_tank_filter = true, new_tank_engine = true, t_72b3_2017_improvement = true })
check(near(fb0.power * trB3.hp[1], 743, 2) and near(fb1.power * trB3.hp[1], 840, 4) and near(fb2.power, 1, 0.002),
  string.format("T-72B3：原厂 %.0f 马力、滤清器 + 发动机 %.0f、再装 UBH %.0f", fb0.power * trB3.hp[1], fb1.power * trB3.hp[1], fb2.power * trB3.hp[1]))
check(#fb2.kits == 1 and fb2.kits[1] == "ubh", "UBH 记成防护套件")
-- 夜视 / 测距：M1A2 原厂没有夜视、没有激光测距（火控按光学测距算）
local fm0 = WM.fx(itM1, {})
local fm1 = WM.fx(itM1, { night_vision_system = true, modern_tank_laser_rangefinder = true })
check(fm0.nvd == 0 and fm0.lrf == false and (fm0.gen or 9) <= 1 and fm1.nvd == 2 and fm1.lrf == true and (fm1.gen or 0) >= 3,
  string.format("M1A2 原厂：没有夜视、没有激光测距（火控第 %s 代）；研究了：夜视 %d、火控第 %s 代", tostring(fm0.gen), fm1.nvd, tostring(fm1.gen)))
-- 飞机还是通用那套
local itAir
for _, it in pairs(TT.byKey) do if it.branch == "air" then itAir = it break end end
check(itAir ~= nil and WM.list(itAir) == WM.AIR and WM.price(itAir, WM.AIR[1]) == 0, "飞机还是通用那套改装（研究完直接装上）")

print("③ 原厂车出击")
local me = T.join("P1", 9301, true)
local msgs = {}
local msg0 = G.msg
G.msg = function(pl, kind, key, ...) if pl == me then table.insert(msgs, tostring(key)) end return msg0(pl, kind, key, ...) end
local function said(k) for _, x in ipairs(msgs) do if x == k then return true end end return false end
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 60)
local P = G.P[me]
P.team = "atk"
me.Team = G.TEAM.atk
me.Neutral = false
me:SetAttribute("Side", "atk")
G.pushOne(P)
T.act("redeem", "Zhengyongshuo")
R.run(1)
T.act("treeLineup", "cn", { "cn_96" })
R.run(1)
T.leaveMenu()
T.runUntil(function() return G.round.phase == "battle" end, 200, 1 / 10)
R.run(1)
local t = G.treeOf(P)
t.mods = t.mods or {}
t.mods.cn_96 = { done = {}, res = {}, rp = 0 }   -- 兑换码不送改装：从原厂开始
G.treePublish(P)
local function deploy(key)
  T.act("deployVeh", key)
  T.runUntil(function() return P.alive and P.vehicle ~= nil end, 20)
  return P.vehicle
end
local shots = {}
local launch0 = G.launch
G.launch = function(s) table.insert(shots, s) return launch0(s) end
local C
local function fireWith(am)
  T.runUntil(function() C = R.Gs.client or T.C return C.drive ~= nil end, 8)
  shots = {}
  T.remoteAs(me, "Drive", { op = "fire", w = P.vehicle.def.weapons[1], am = am, dir = P.vehicle.root.CFrame.LookVector, ty = P.vehicle.ty or 0, gp = P.vehicle.gp or 0 })
  R.run(0.3)
  for _, s in ipairs(shots) do if s.w and s.w.ammo then return s.w.ammo end end
  return nil
end
local e = deploy("cn_96")
check(e ~= nil and e.wtFx ~= nil, "出击了，车上记着改装效果" .. (e and "" or ("（没出来：" .. table.concat(msgs, " ") .. "）")))
if e then
  local m = e.model
  check(m:GetAttribute("ModSpd") == 1 and near(m:GetAttribute("ModAcc"), fx0.accel, 0.01) and near(m:GetAttribute("ModTrav"), fx0.trav, 0.01) and near(m:GetAttribute("ModElev"), fx0.elev, 0.01),
    string.format("原厂：车速 ×1、加速 ×%.3f、炮塔 ×%.3f、俯仰 ×%.3f", m:GetAttribute("ModAcc") or 0, m:GetAttribute("ModTrav") or 0, m:GetAttribute("ModElev") or 0))
  check(m:GetAttribute("ModShells") == "" and m:GetAttribute("ExtN") == 1 and m:GetAttribute("ModSmoke") == 0 and m:GetAttribute("ModArty") == 0,
    "原厂：没有研究过的弹、灭火器一次、没有烟幕弹、不能叫炮火支援")
  check((e.smokeLeft or 0) == 0, "原厂：烟幕弹 0 发（" .. tostring(e.smokeLeft) .. "）")
  local L = e.amL and e.amL.gun125c96
  check(L and (L.heat125 or 0) > 0 and (L.he125 or 0) > 0 and (L.dtw125 or 0) == 0, "原厂带的弹：破甲弹、榴弹，没有穿甲弹（要研究）")
  R.run(1)
  local a1 = fireWith("dtw125")
  check(a1 == "heat125", "没研究的穿甲弹打不出去：打出去的是默认的破甲弹（" .. tostring(a1) .. "）")
  -- 打坏一个模块，按维修：原厂也能修
  local S = e.wt
  if S and S.mods and S.mods[1] then
    S.mods[1].hp = 0
    msgs = {}
    G.ACT.wtFix(P)
    check(S.fixT ~= nil and not said("wt.needParts"), "原厂也能修（没有改进型零备件只是慢）")
    S.fixT = nil
  else
    check(false, "车上有战雷式模块（e.wt）")
  end
  -- 灭火器：原厂一次
  if S then
    S.fireT = os.clock()
    G.ACT.wtExt(P)
    check(S.fireT == nil and e.extLeft == 0, "灭火器用了一次，没了（剩 " .. tostring(e.extLeft) .. "）")
    S.fireT, S.extT = os.clock(), 0
    msgs = {}
    G.ACT.wtExt(P)
    check(S.fireT ~= nil and said("wt.extNone"), "第二次：灭火器已用完")
    S.fireT = nil
  end
  msgs = {}
  G.ACT.wtArty(P, e.root.Position + T.V3(0, 0, -600))
  check(said("wt.artyNeed"), "没研究炮火支援：叫不了（" .. table.concat(msgs, " ") .. "）")
end

print("④ 一局结束：改装拿研究点")
P.score, P.kills = 500, 2
P.treeUsedKeys = P.treeUsedKeys or {}
check(P.treeUsedKeys.cn_96 == true, "记着这一局开过 96 式")
msgs = {}
local rp = G.treeAward(P, true)
local md = t.mods and t.mods.cn_96
local costTr = WM.cost(it96, WM.get(it96, "new_tank_tracks"))
check(rp > 0 and md and md.cur == "new_tank_tracks" and (md.rp > 0 or md.res.new_tank_tracks), string.format("挣了 %d 研究点：记在 96 式正在研究的「履带」上（%d / %d）", rp, md.rp or 0, costTr))
-- 再给够研究点：头一项研究完、接着研究下一项；研究完的还没买，不算装上
msgs = {}
G.treeAddModRp(P, "cn_96", costTr * 2)
local nRes = 0
for _ in pairs(md.res or {}) do nRes = nRes + 1 end
check(nRes >= 1 and md.res.new_tank_tracks == true and WM.count(it96, md.done) == 0 and said("tree.modRes"), string.format("再给 %d 研究点：研究完 %d 项、都还没买（%s）", costTr * 2, nRes, table.concat(msgs, " ")))
R.run(0.5)
local txt = ""
R.as("client", function() txt = T.C.treeResultText and T.C.treeResultText() or "" end)
check(txt:find("研究点 %+") ~= nil and txt:find("改装 %+") ~= nil and txt:find("乘员经验 %+") ~= nil, "结算页明细：" .. txt)

print("⑤ 买下")
local first = "new_tank_tracks"
check(md.res[first] == true, "履带研究完了（头一项）")
local mTr = WM.get(it96, first)
local price = WM.price(it96, mTr)
local inf0 = G.Config.Economy and G.Config.Economy.infinite
if G.Config.Economy then G.Config.Economy.infinite = false end
P.data.coins = price - 1
msgs = {}
G.ACT.treeModBuy(P, "cn_96", first)
check(not md.done[first] and said("eco.poor"), "金币差一个：买不了")
P.data.coins = price + 500
msgs = {}
G.ACT.treeModBuy(P, "cn_96", first)
check(md.done[first] == true and md.res[first] == nil and P.data.coins == 500 and said("tree.modDone"), "金币够：扣了 " .. price .. "、装上了")
msgs = {}
G.ACT.treeMod(P, "cn_96", "new_tank_filter")   -- 第三级：还没开
check(said("tree.modLocked") and md.cur ~= "new_tank_filter", "没开的级别不能选来研究")
if G.Config.Economy then G.Config.Economy.infinite = inf0 end

print("⑧ 乘员（先点技能，下面重新出车一起查）")
local cr = G.treeCrewOf(P, "cn_96")
check(cr ~= nil and (cr.xp or 0) > 0 and (P.treeCrewGain or {}).cn_96 ~= nil, "一局结束：96 式那一位的乘员攒了经验（" .. tostring(cr and cr.xp) .. "）")
if cr then
  cr.xp = WC.xpFor(3)
  local slot
  for i, k in ipairs(G.treeLineup(P)) do if k == "cn_96" then slot = i end end
  for _ = 1, 3 do G.ACT.crewUp(P, "cn", slot, "load") end
  check(cr.sk.load == 3 and WC.free(cr) == 3, "点了三级「装填」（剩 " .. WC.free(cr) .. " 点）")
  msgs = {}
  G.ACT.crewUp(P, "cn", slot, "load")
  check(cr.sk.load == 3 and said("tree.crewNoPts"), "点数不够：被拒")
end

print("⑥ 装上以后重新出击")
for _, k in ipairs({ "tank_tool_kit", "new_tank_suspension", "new_tank_brakes", "manual_extinguisher", "new_tank_horizontal_aiming", "tank_smoke_screen_system_mod",
  "125mm_china_APDS_FS_ammo_pack", "new_tank_filter", "new_tank_engine", "new_tank_transmission", "art_support" }) do
  if WM.get(it96, k) then md.done[k] = true else print("   （96 式没有这一项：" .. k .. "）") end
end
md.res = {}
G.treePublish(P)
if G.wtState then G.wtState(P).sp = 5000 end
if P.vehicle then T.remoteAs(me, "Drive", { op = "exit", hangar = true }) end
T.runUntil(function() return not P.alive end, 15)
R.run(3)
local e2 = deploy("cn_96")
if e2 then
  local m = e2.model
  check(near(m:GetAttribute("ModAcc"), 1, 0.01) and m:GetAttribute("ModTrav") == 1 and m:GetAttribute("ModBrake") == 1 and near(m:GetAttribute("ModElev"), fx0.elev, 0.01),
    string.format("滤清器、发动机、传动、水平驱动、制动装上了：加速 ×%.2f、炮塔 ×%.2f、刹车 ×%.1f；高低机没装：俯仰 ×%.2f", m:GetAttribute("ModAcc") or 0,
      m:GetAttribute("ModTrav") or 0, m:GetAttribute("ModBrake") or 0, m:GetAttribute("ModElev") or 0))
  check((e2.smokeLeft or 0) > 0 and m:GetAttribute("ModSmoke") == 1, "烟幕弹有了（" .. tostring(e2.smokeLeft) .. " 发）")
  check(m:GetAttribute("ModShells") == "dtw125" and e2.extLeft == 2, "研究过的弹：" .. tostring(m:GetAttribute("ModShells")) .. "；灭火器两次")
  check(math.abs((m:GetAttribute("CrewRel") or 1) - 0.88) < 0.001 and math.abs((e2.crewRel or 1) - 0.88) < 0.001, "乘员三级装填：装填时间 ×" .. tostring(m:GetAttribute("CrewRel")))
  local L = e2.amL and e2.amL.gun125c96
  check(L and (L.dtw125 or 0) > 0, "带上了穿甲弹（" .. tostring(L and L.dtw125) .. " 发）")
  R.run(1)
  local a2 = fireWith("dtw125")
  check(a2 == "dtw125", "研究了的穿甲弹打得出去（" .. tostring(a2) .. "）")
  msgs = {}
  G.ACT.wtArty(P, e2.root.Position + T.V3(0, 0, -600))
  check(not said("wt.artyNeed"), "研究了炮火支援：能叫（" .. table.concat(msgs, " ") .. "）")
else
  check(false, "重新出击了：" .. table.concat(msgs, " "))
end

print("⑦ 改装界面")
C = T.C
R.run(0.5)
md.cur, md.rp = nil, 0
md.done.new_tank_vertical_aiming = nil
md.res.modern_tank_laser_rangefinder = WM.get(it96, "modern_tank_laser_rangefinder") and true or nil
G.treePublish(P)
R.run(0.3)
R.as("client", function() C.openMods(it96) end)
R.run(0.5)
local mp = C.modsGui
local cells, byName = 0, {}
local function scan()
  cells, byName = 0, {}
  for _, c in ipairs(mp and mp:GetDescendants() or {}) do
    if c.Name:match("^Mod_") then
      cells = cells + 1
      byName[c.Name:sub(5)] = c
    else
      byName["#" .. c.Name] = c
    end
  end
end
scan()
check(mp and mp.Parent.Enabled and cells == #WM.list(it96), "改装树开着：" .. cells .. " 张卡（96 式 " .. #WM.list(it96) .. " 项）")
check(byName["#Head_mob"] and byName["#Head_pro"] and byName["#Head_fire"] and byName["#Tier_1"] and byName["#Tier_4"], "三栏（机动 / 防护 / 火力）、四级的色带")
local cTr, cVa = byName.new_tank_tracks, byName.new_tank_vertical_aiming
check(cTr and cTr:GetAttribute("St") == "own" and cVa and cVa:GetAttribute("St") == "can", "履带：装上了；高低机：能研究")
local lay = C.modTreeLayout
check(lay and lay.pos.new_tank_tracks.y < lay.pos.new_tank_suspension.y and lay.cols.mob < lay.cols.pro and lay.cols.pro < lay.cols.fire, "第一级在上、往下是第二级；机动、防护、火力从左到右")
if cVa then T.press(cVa) end
R.run(0.3)
scan()
local nameL, btn = byName["#Name"], byName["#Research"]
check(nameL and nameL.Text == "高低机" and btn ~= nil, "点「高低机」：右边写名字、有「研究」（" .. tostring(nameL and nameL.Text) .. "）")
if btn then T.press(btn) end
R.run(0.5)
check(md.cur == "new_tank_vertical_aiming", "点「研究」：成了研究目标（" .. tostring(md.cur) .. "）")
scan()
check(byName.new_tank_vertical_aiming and byName.new_tank_vertical_aiming:GetAttribute("St") == "cur", "卡片变成「研究中」")
-- 研究完了没买的：选中它有「购买」
if md.res.modern_tank_laser_rangefinder then
  P.data.coins = 1e7
  me:SetAttribute("Coins", 1e7)
  R.as("client", function() C.modTreeSelect("modern_tank_laser_rangefinder") end)
  R.run(0.3)
  scan()
  local buy = byName["#Buy"]
  check(buy ~= nil, "研究完了的「激光测距仪」：有「购买」")
  if buy then T.press(buy) end
  R.run(0.5)
  check(md.done.modern_tank_laser_rangefinder == true, "点「购买」：装上了")
end
-- 弹的详情：穿甲弹写各距离的穿深
R.as("client", function() C.modTreeSelect("125mm_china_APDS_FS_ammo_pack") end)
R.run(0.3)
scan()
check(byName["#Pen1"] and byName["#Pen1"].Text == "466" and byName["#Pen6"] and byName["#Pen6"].Text == "434", "「Type 1985-I」的详情：10 米穿深 466、2000 米 434（" ..
  tostring(byName["#Pen1"] and byName["#Pen1"].Text) .. " / " .. tostring(byName["#Pen6"] and byName["#Pen6"].Text) .. "）")
local cl = byName["#Close"]
if cl then T.press(cl) end
R.run(0.2)
check(mp.Parent.Enabled == false, "点 ✕ 关上")

print("⑨ 老存档")
local old = { tracks = true, parts = true, fpe = true, hdrive = true, ammo2 = true, engine = true, smoke = true, fcs1 = true, nope = true }
local mg = WM.migrate(it96, old)
check(mg.new_tank_tracks and mg.tank_tool_kit and mg.manual_extinguisher and mg.new_tank_horizontal_aiming and mg.new_tank_engine and mg.tank_smoke_screen_system_mod
  and mg["125mm_china_APDS_FS_ammo_pack"] and mg.nope == nil, "老的履带 / 零件 / 灭火器 / 炮塔驱动 / 第二种弹 / 发动机 / 烟幕弹对到现在的对应项，不认识的不要")
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 600))
T.summary()

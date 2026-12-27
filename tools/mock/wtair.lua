-- 战雷式飞机受伤（模拟器）：python3 tools/mock/run.py tools/mock/wtair.lua
--   ① 坐进歼-20：部件血齐全（WtaP 九九九……）、左下损伤图出来
--   ② 打左翼外侧：左翼断了（WtaWing = L），飞控那边知道（G.wtaFlight），打的人收到命中提示
--   ③ 打机身中后段：发动机受损推力打折；打中段：油箱漏油（WtaLeak）、多烧油
--   ④ 打座舱：飞行员昏迷（WtaKO），4 秒后算打下来
--   12-01 晚（「飞机……各种机制都跟战雷区别很大 去找信息一比一还原」）：
--   ⑤ 双发（歼-20 两台涡扇）：左右两台各一块血，打坏左发还剩一半推力（WtaEng 0.5），损伤图写「左发打坏」
--   ⑥ 机炮连着打太久：过热（GunHot）、卡壳几秒打不了（GunJam），过了才能再打
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check

local G = T.boot()
G.fortsHold = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 8501, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 30)
local P = G.P[me]
P.picked = true
local C = T.C
if C.menuShown and C.menuShown() then C.menuEnter() end
T.actAs(me, "deploy", "rifle", "base")
R.run(1.5)
T.runUntil(function() return G.round.phase == "battle" end, 90)
check(P.alive, "出生了")
local AD = R.require(R.services.ReplicatedStorage:FindFirstChild("AirDefs"))
local d = AD.get("j20")
local hrp = P.char:FindFirstChild("HumanoidRootPart")
local x, z = hrp.Position.X + 60, hrp.Position.Z
local gy = G.airSurface(x, z)
G.wtaNoRepair = true   -- 飞机停在自己营地边上：落地补给会把打坏的部件修回来（Air.lua），这个测试只测挨打
local e = G.spawnAircraft(P.team, "j20", CF(x, gy + d.gearH + 0.5, z), nil, P)
check(e ~= nil and e.wta ~= nil, "放了一架歼-20，有部件血")
if not e then T.summary() return end
P.char:PivotTo(CF(x + 20, gy + 3.5, z))
R.run(0.3)
T.act("enterVeh", e.id)
R.run(1.2)
local st = C.fly
check(st ~= nil and P.vehicle == e, "坐进了驾驶座")
print("① 部件血：WtaP " .. tostring(e.model:GetAttribute("WtaP")))
check(e.model:GetAttribute("WtaP") == "99999999", "八个部件都满（左翼、右翼、尾翼、左发、右发、油箱、飞行员、操纵面：歼-20 双发，两台分开）")
local hud = nil
for _, dd in ipairs(me.PlayerGui:GetDescendants()) do if dd.Name == "WtAirDamage" then hud = dd end end
check(hud ~= nil and T.visible(hud), "左下飞机损伤图")
-- 12-06（用户「飞机小图标太假」）：损伤图是歼-20 原模型的俯视剪影（AirTop.lua），一块一块：机身、左右翼、尾翼、两台发动机、座舱……
R.run(0.3)
local art = C.wtaArt and C.wtaArt()
local names = {}
for k in pairs(art and art.L or {}) do table.insert(names, k) end
table.sort(names)
check(art ~= nil and art.ok and art.key == "j20_v6", "损伤图用的是歼-20 原模型的俯视剪影（" .. tostring(art and art.key) .. "：" .. table.concat(names, " ") .. "）")
local need = { "fuse", "wingL", "wingR", "tail", "engL", "engR", "pilot", "ctrlL", "ctrlR" }
local miss = {}
for _, k in ipairs(need) do if not (art and art.L[k]) then table.insert(miss, k) end end
check(#miss == 0, "机身、左右翼、尾翼、两台发动机、座舱、舵面都有（缺 " .. table.concat(miss, " ") .. "）")
local okImg = art and art.L.fuse and art.L.fuse.im:GetAttribute("AirTop") == "j20_v6/fuse" and art.L.fuse.im.Visible
check(okImg == true, "每层是一张图（ImageLabel，AirTop = j20_v6/fuse）")

-- 打的人：另一队一个假的玩家（只要 P / pl 给命中提示）
local foe = { P = { pl = me, team = (P.team == "atk") and "def" or "atk" }, team = (P.team == "atk") and "def" or "atk" }
local function hitAt(lx, ly, lz, frac)
  G.wtPos = e.root.CFrame * V3(lx, ly, lz)
  G.damageEnt(e, e.wta.maxHp * frac, foe)
  G.wtPos = nil
  R.run(0.3)
end
print("② 打左翼外侧")
hitAt(-d.W * 0.4, 0, 0, 0.45)
print("  左翼 " .. e.wta.p.wingL .. "，WtaWing " .. tostring(e.model:GetAttribute("WtaWing")))
check(e.wta.p.wingL <= 0 and e.model:GetAttribute("WtaWing") == "L", "左翼断了")
local fl = C.wtaFlight and C.wtaFlight(st.em)
check(fl ~= nil and fl.wing == "L", "飞控知道断了左翼")
-- 用户 11-25「飞机如果断了机翼 那机翼应该要能掉下去」「机翼应该会消失才对」：模型上那截外翼藏掉、甩出去一截往下掉
R.run(0.5)
local M = st.v and st.v.M or nil
if not M then for _, v in pairs(C.views or {}) do if v.kind == "air" and v.M and v.root and st.em and v.root:IsDescendantOf(st.em) then M = v.M end end end
if not M then for em2, v in pairs(C.views or {}) do if em2 == st.em and v.M then M = v.M end end end
local nWing, nHid, nRight = 0, 0, 0
for _, it in ipairs(M and M.items or {}) do
  if it.wing == "L" then
    nWing = nWing + 1
    if it.p.Transparency >= 0.99 then nHid = nHid + 1 end
  elseif it.wing == "R" and it.p.Transparency < 0.99 and not it.wingGone then nRight = nRight + 1 end
end
check(M ~= nil and nWing > 0 and nHid == nWing, string.format("左边外翼从模型上消失（%d / %d 块藏了）", nHid, nWing))
check(nRight > 0, "右翼还在（" .. nRight .. " 块）")
local stub = M and M.model and M.model:FindFirstChild("WingStubL")
check(stub ~= nil, "断口有一块烧黑的截面")
local dbr = R.workspace:FindFirstChild("WingDebris")
local dp = dbr and dbr:FindFirstChildWhichIsA("BasePart")   -- 量零件本身（模型的 Pivot 不跟着 BulkMoveTo 动）
local y0 = dp and dp.Position.Y
check(C.wtaDebris and C.wtaDebris() > 0 and dbr ~= nil, "断下来的那截外翼甩出去了（" .. tostring(C.wtaDebris and C.wtaDebris()) .. " 截）")
R.run(1.5)
local y1 = dp and dp.Parent and dp.Position.Y
check(y0 and y1 and y1 < y0 - 2, string.format("往下掉（%.1f → %.1f）", y0 or 0, y1 or 0))
e.hp = e.wta.maxHp   -- 后面接着打：机身血补满（不然先炸了）
print("③ 发动机、油箱")
hitAt(0, 0, d.L * 0.17, 0.15)   -- 机身中后段（发动机：机身后一半里靠前的那段）
local eng = e.model:GetAttribute("WtaEng")
check(math.min(e.wta.p.engL, e.wta.p.engR) < 100 and eng ~= nil and eng < 1, "发动机受损：推力系数 " .. tostring(eng))
hitAt(0, 0, 0, 0.1)
local leak = e.model:GetAttribute("WtaLeak")
check(leak ~= nil and leak > 0, "油箱打漏：每秒多漏 " .. tostring(leak))
e.hp = e.wta.maxHp
-- ② 打断的左翼接回去：断翼 4 秒还没摔就算打下来（WtAir），后面 ⑤⑥ 要十几秒——原来 ⑥ 开火没几秒飞机就被这条判没了，机炮热不起来、打座舱也打不着
e.wta.p.wingL = 100
e.wta.wing, e.wta.wingT = nil, nil   -- 接回去的那一条（落地修好时清）在修理里，这个测试关了修理（G.wtaNoRepair）：直接清
R.run(0.3)
check(e.alive, "左翼接回去了（后面几项要十几秒，别让断翼那条先把飞机判没了）")
print("⑤ 双发：打坏左发还剩一半推力")
e.wta.p.engL, e.wta.p.engR = 100, 100
for _ = 1, 8 do
  if e.wta.p.engL <= 0 then break end
  hitAt(-d.W * 0.05, 0, d.L * 0.17, 0.12)   -- 机身后段偏左：左发
  e.hp = e.wta.maxHp
end
local eng2 = e.model:GetAttribute("WtaEng")
print(string.format("  左发 %d、右发 %d，推力系数 %s", e.wta.p.engL, e.wta.p.engR, tostring(eng2)))
check(e.wta.p.engL <= 0 and e.wta.p.engR >= 70 and math.abs((eng2 or 0) - 0.5) < 1e-6, "打坏左发、右发没事：还剩一半推力")
local tipTxt = ""
for _, dd in ipairs(me.PlayerGui:GetDescendants()) do if dd:IsA("TextLabel") and dd.Parent and dd.Parent.Name == "WtAirDamage" then tipTxt = tipTxt .. dd.Text end end
check(string.find(tipTxt, C.T("wta.tEngLDead"), 1, true) ~= nil, "损伤图写着「左发打坏」")
do   -- 剪影上左发那一块变红、右发还是好的颜色
  R.run(1.2)   -- 挨打那一下白光闪完
  local a2 = C.wtaArt and C.wtaArt()
  local cl = a2 and a2.L.engL and a2.L.engL.im.ImageColor3
  local cr = a2 and a2.L.engR and a2.L.engR.im.ImageColor3
  check(cl ~= nil and cr ~= nil and cl.R > cl.G + 0.2 and math.abs(cr.R - cr.G) < 0.15,
    string.format("剪影上左发变红（%.2f %.2f %.2f）、右发没事（%.2f %.2f %.2f）", cl and cl.R or -1, cl and cl.G or -1, cl and cl.B or -1, cr and cr.R or -1, cr and cr.G or -1, cr and cr.B or -1))
end
e.wta.p.engL = 100
e.wta.fireT = nil
e.hp = e.wta.maxHp
print("⑥ 机炮过热卡壳")
do
  local g0 = e.def.gun
  e.def.gun = g0 or "gsh30"   -- 歼-20 真机没有机炮：测试里临时挂一门 GSh-30（同苏-27 一族）
  e.gunAmmo = 5000
  -- 飞机停在地上：真把 30 毫米榴弹打出去，弹落在跟前的地上，溅射十几秒就把自己炸了（后面打座舱那条也跟着不对）——这里只测热量、卡壳，弹不真飞
  local launch0 = G.launch
  G.launch = function(s) return s end
  print(string.format("   开火前：活着 %s、有人开 %s、阶段 %s", tostring(e.alive), tostring(e.driver ~= nil), tostring(G.round and G.round.phase)))
  e.trig = true
  local jammed, hot, ammoAtJam = false, false, nil
  for _ = 1, 140 do   -- 最多连着打 14 秒
    R.run(0.1)
    if (e.model:GetAttribute("GunHot") or 0) >= 1 then hot = true end
    if e.model:GetAttribute("GunJam") then jammed = true ammoAtJam = e.gunAmmo break end
  end
  check(hot, "连着打几秒：机炮过热（GunHot ≥ 1）")
  check(jammed, "再打下去：卡壳（GunJam " .. tostring(e.model:GetAttribute("GunJam")) .. " 秒）")
  if jammed then
    R.run(2)
    check(e.gunAmmo == ammoAtJam, "卡壳的时候扣着扳机也打不出来")
    R.run(5)
    check(e.model:GetAttribute("GunJam") == nil, "过了几秒卡壳清掉")
    R.run(0.5)
    check(e.gunAmmo < ammoAtJam, "又能打了")
  end
  e.trig = false
  e.def.gun = g0
  G.launch = launch0
  R.run(0.2)
end
e.hp = e.wta.maxHp
print("④ 打座舱：飞行员昏迷")
hitAt(0, 0.5, -d.L * 0.42, 0.45)
check(e.model:GetAttribute("WtaKO") == true, "飞行员昏迷（飞行员 " .. e.wta.p.pilot .. "）")
R.run(5)
check(not e.alive, "昏迷 4 秒后算打下来")
T.summary()

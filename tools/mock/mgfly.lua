-- 车上机枪的弹在飞（12-06 夜，用户「现在机枪弹道不太真实 不太还原」）：python3 tools/mock/run.py tools/mock/mgfly.lua
--   ① 每辆车的机枪照战雷那一辆车（WtMg.lua ← 官方维基；VehDefs.wOf）：射速、弹带、备弹、换弹、默认弹带里哪几发是曳光弹
--   ② 弹带曳光顺序（Ballistics.mgTracer）
--   ③ 服务器：子弹飞到才判（Weapons.lua G.mgShot）——600 米外的目标，开火那一刻不掉血，飞了约一秒才掉；
--      朝着目标现在的位置打、目标横着跑：打不中（要打提前量）；按飞行时间打提前量：打中
--   ④ 客户端：别人车上的机枪弹自己算落点（Fx.lua RT.mgResolve），不是曳光弹的不画那道光
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check

local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local RS = R.services.ReplicatedStorage
local VD = R.require(RS:FindFirstChild("VehDefs"))
local BAL = R.require(RS:FindFirstChild("Ballistics"))

print("① 每辆车的机枪照战雷那一辆车（VehDefs.wOf）")
local function near(a, b, eps) return math.abs(a - b) <= (eps or 1e-6) end
local m1 = VD.wOf(VD.get("m1a2"), "coax")
check(m1 ~= VD.W.coax and m1.base == VD.W.coax, "M1A2 的并列机枪是它自己的一张表（base 指回原来的）")
check(near(m1.rate, 60 / 940) and m1.mag == 200 and m1.trc == ".T" and m1.wtName == "7.62 mm M240",
  string.format("M1A2：%s，%.0f 发 / 分，一条 %d 发，弹带 %s", tostring(m1.wtName), 60 / m1.rate, m1.mag, tostring(m1.trc)))
local l6 = VD.wOf(VD.get("leo2a6"), "coax")
check(near(l6.rate, 0.05) and l6.wtName == "7.62 mm MG3A1", string.format("豹 2A6：%s，%.0f 发 / 分", tostring(l6.wtName), 60 / l6.rate))
local t72 = VD.wOf(VD.get("t72b"), "coax")
check(near(t72.rate, 60 / 700) and t72.mag == 250 and near(t72.reload, 10.4), string.format("T-72B：%s，%.0f 发 / 分，一条 %d 发，换弹 %.1f 秒", tostring(t72.wtName), 60 / t72.rate, t72.mag, t72.reload))
local t10 = VD.wOf(VD.get("type10"), "coax")
check(t10.trc == "..T", "10 式：74 式机枪三发一颗曳光（" .. tostring(t10.trc) .. "）")
local hm = VD.wOf(VD.get("m1a2"), "hmg")
check(hm.trc == "T..T" and near(hm.rate, 60 / 575), string.format("M1A2 的 M2HB：%.0f 发 / 分，弹带 %s", 60 / hm.rate, tostring(hm.trc)))
check(VD.wOf(VD.get("brdm2"), "kpvt") == VD.W.kpvt, "BRDM-2（战雷里没有）：照原来的 KPVT")
check(VD.wOf(VD.get("m1a2"), "gun120") == VD.W.gun120 or VD.wOf(VD.get("m1a2"), VD.get("m1a2").weapons[1]) == VD.W[VD.get("m1a2").weapons[1]], "炮不变（只改机枪）")

print("② 弹带曳光顺序（Ballistics.mgTracer）")
local function seq(trc, n)
  local s = ""
  for i = 1, n do s = s .. (BAL.mgTracer(trc, i) and "T" or ".") end
  return s
end
check(seq(".T", 6) == ".T.T.T", "「AP/T」：" .. seq(".T", 6))
check(seq("..T", 6) == "..T..T", "「AP/AP/T」：" .. seq("..T", 6))
check(seq("T..T", 8) == "T..TT..T", "「API-T/I/AP/API-T」：" .. seq("T..T", 8))
check(seq(nil, 4) == ".T.T", "没有数据的按两发一颗（估）：" .. seq(nil, 4))

print("③ 服务器：子弹飞到才判")
-- 场地：海面上空（没有地形、房子挡着；同 hitreg.lua）
local O = V3(2000, 80, 4000)
local m = BAL.MG.coax
local distM = 600
local D = distM * BAL.S
local tf = BAL.mgTof(m, distM)
local drop = 0.5 * BAL.G * tf * tf
print(string.format("   600 米：飞 %.2f 秒、往下掉 %.1f 格", tf, drop))
local e = G.newEnt({ kind = "bot", team = "def", cat = "inf", hp = 5000, size = V3(2.2, 5.6, 1.6), cf = CF(O.X, O.Y, O.Z - D) })
local src = { team = "atk", name = "测试" }
local W = VD.W.coax
local function shoot(at)
  -- 往上抬一点抵掉下坠，不加散布
  local aim = (at + V3(0, drop, 0)) - O
  G.mgShot(O, aim.Unit, W, src, {}, "coax", 0, 0, { tr = true })
end
shoot(e.root.CFrame.Position)
check(e.hp == 5000, "开火那一刻没掉血（" .. tostring(e.hp) .. "）")
check(G.mgFlying and G.mgFlying() == 1, "这颗弹在飞（" .. tostring(G.mgFlying and G.mgFlying()) .. "）")
R.run(tf * 0.6, 1 / 60)
check(e.hp == 5000, string.format("飞了 %.2f 秒（还没到）：没掉血（%s）", tf * 0.6, tostring(e.hp)))
R.run(tf * 0.4 + 0.2, 1 / 60)
check(e.hp < 5000, string.format("飞到了（%.2f 秒）：掉血 %s → %s", tf + 0.2, "5000", tostring(e.hp)))
check(G.mgFlying() == 0, "打中了就不飞了")

-- 横着跑的目标（每秒 8 米 = 22.4 格）：照现在的位置打——飞一秒它已经走了八米，打不中；打提前量才打中
local function runAndShoot(lead)
  local hp0 = e.hp
  local x0 = O.X - 40
  G.moveEnt(e, CF(x0, O.Y, O.Z - D))
  local speed = 22.4
  local fired = false
  local t = 0
  while t < tf + 0.6 do
    local p = e.root.CFrame.Position
    if not fired and t >= 0.2 then
      fired = true
      shoot(p + (lead and V3(speed * tf, 0, 0) or V3(0, 0, 0)))
    end
    G.moveEnt(e, CF(p.X + speed / 60, O.Y, O.Z - D))
    R.run(1 / 60, 1 / 60)
    t = t + 1 / 60
  end
  return hp0 - e.hp
end
local lost0 = runAndShoot(false)
check(lost0 == 0, "目标横着跑、照它现在的位置打：打空了（掉血 " .. lost0 .. "）")
local lost1 = runAndShoot(true)
check(lost1 > 0, "打提前量（按飞行时间）：打中了（掉血 " .. lost1 .. "）")

print("④ 客户端：别人车上的机枪弹自己算落点、不是曳光弹不画那道光")
local p1 = T.join("P1", 9101, true)
R.run(1)
local C = T.C
local pool = C.tracerPool and select(3, C.tracerPool())
local function active() return pool and #pool or 0 end
local camP = O + V3(0, 6, 30)
R.as("client", function() R.workspace.CurrentCamera.CFrame = R.CFrame.lookAt(camP, O + V3(0, 0, -100)) end)
local a0 = active()
local okF, errF, ev1 = nil, nil, nil
R.as("client", function()
  ev1 = { k = "gun", w = "lmg", a = O, u = V3(0, 0, -1), m = "coax", fly = true, tr = true, t = "def", s = "mg762" }
  okF, errF = pcall(C.onFx, { ev1 })
end)
check(okF == true, "曳光弹：客户端照弧线算落点不报错" .. (okF and "" or ("：" .. tostring(errF))))
check(ev1 and R.typeof(ev1.b) == "Vector3" and type(ev1.tf) == "number" and ev1.tf > 0,
  string.format("算出了落点（飞 %.2f 秒、%.0f 格）", ev1 and ev1.tf or -1, (ev1 and R.typeof(ev1.b) == "Vector3") and (ev1.b - O).Magnitude or -1))
local a1 = active()
local okN = nil
R.as("client", function()
  okN = pcall(C.onFx, { { k = "gun", w = "lmg", a = O, u = V3(0, 0, -1), m = "coax", fly = true, nt = true, t = "def", s = "mg762" } })
end)
local a2 = active()
check(okN == true, "不是曳光弹：不报错")
check(a1 > a0, string.format("曳光弹画了光（在飞的曳光 %d → %d）", a0, a1))
check(a2 == a1, string.format("不是曳光弹的没画光（%d → %d）", a1, a2))
-- 离镜头很远、弹道也不从旁边过的：不算落点（省射线），也不报错
local ev3 = { k = "gun", w = "lmg", a = O + V3(5000, 0, 0), u = V3(1, 0, 0), m = "coax", fly = true, t = "def", s = "mg762" }
R.as("client", function() pcall(C.onFx, { ev3 }) end)
check(ev3.b == nil, "很远、不从旁边过的：不算落点")
T.summary()

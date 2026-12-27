-- 空空弹的飞行参数（快测试，不开服）：python3 tools/mock/run.py tools/mock/mslbalance.lua
--   12-01 夜这里查的是手调的「分级平衡表」（AirDefs.BAL）；12-05 用户「导弹还原不对 跟战雷全部对齐」以后，速度 / 过载 / 制导时间照战雷资料卡、
--   推力和阻力按公开资料和卡上的数反推（WtMissiles，tools/wt/missiles.py）——各型谁强谁弱就是战雷卡上的样子，不再另外按分级调。这里查：
--   ① 每一型空空弹都有卡和飞行参数；最大速度、过载、制导时间就是卡上的数
--   ② 发动机时间对得上公开数据（Mk 36 5.2 秒、R-60 3 秒、AIM-9B 那一代 2.2 秒、AIM-7F 助推 4.5 + 续航 11 秒、AIM-54 27 秒）
--   ③ 0.9 马赫平飞打出去：最快不超过卡上的最大速度；低空到不了卡上的数的（中距弹的 4 马赫是高空的）也都过了 1.6 马赫
--   ④ 中距弹飞得比格斗弹远（20 秒）；AIM-54 起步最慢、烧得久——40 秒时比 AIM-120 快也远；霹雳-15 / K-77M 第二脉冲以后比 AIM-120 快
--   ⑤ 推力矢量：R-73 刚出架（第 1 秒、还慢）能拉的过载是 AIM-9M 的两倍以上；烧完就只剩气动的
--   ⑥ 同族：AIM-9M 和 9L、AIM-7M 和 7F 同一台发动机同一个弹体
--   飞法同服务器 Air.lua guideMissile 的能量那几行（AirDefs.motorAcc、阻力 k·v²、封顶）；不转弯、不算重力（平飞）
local R = dofile(MOCK_DIR .. "/rbx.lua")
dofile(MOCK_DIR .. "/load.lua")(R, SRC_DIR)
local RS = R.services.ReplicatedStorage
local AD = R.require(RS:FindFirstChild("AirDefs"))
local fails = 0
local function check(ok, what)
  print((ok and "  通过 " or "  不对 ") .. what)
  if not ok then fails = fails + 1 end
end
local M = AD.M
local MACH = 340 * M
local WM = AD.WM

-- 平飞打出去：记最快、各时刻飞了多远、第 1 秒 / 烧完以后能拉几 G
local function fly(w, m0, secs)
  local spd, t, x, vmax = m0 * MACH, 0, 0, 0
  local dt = 1 / 60
  local at, g1, gAfter = {}, nil, nil
  while t < math.min(secs or 40, w.life) do
    local motor = AD.motorOn(w, t)
    if motor then spd = spd + AD.motorAcc(w, t) * dt end
    spd = spd - w.bleed * w.speed * (spd / w.speed) ^ 2 * dt
    spd = math.min(spd, w.speed)
    vmax = math.max(vmax, spd)
    x = x + spd * dt
    t = t + dt
    local aero = w.g * math.min(1, (spd / w.vG) ^ 2)
    if not g1 and t >= 1 then g1 = aero + ((w.tvc and motor) and w.tvc or 0) end
    if not gAfter and not motor and t > w.burn then gAfter = aero end
    for _, s in ipairs({ 10, 20, 40 }) do
      if not at[s] and t >= s then at[s] = { x = x / M / 1000, m = spd / MACH } end
    end
  end
  return { peak = vmax / MACH, at = at, g1 = g1 or 0, gAfter = gAfter or 0 }
end

local aam = {}
for id, w in pairs(AD.W) do if w.kind == "aam" then aam[id] = w end end

print("① 每一型空空弹都有战雷的卡和飞行参数")
do
  local miss, bad = {}, {}
  for id, w in pairs(aam) do
    local c, k = WM.C[id], WM.K[id]
    if not (c and k and w.wt == c and w.thr and w.k and w.vG) then
      miss[#miss + 1] = id
    else
      if math.abs(w.speed - c.v * M) > 1e-6 * w.speed or w.g ~= c.g or w.life ~= c.gt then bad[#bad + 1] = id end
    end
  end
  table.sort(miss)
  table.sort(bad)
  check(#miss == 0, "空空弹都有卡、推力段、阻力" .. ((#miss > 0) and ("：缺 " .. table.concat(miss, " ")) or ""))
  check(#bad == 0, "最大速度 / 过载 / 制导时间 = 卡上的数" .. ((#bad > 0) and ("：" .. table.concat(bad, " ")) or ""))
end

print("② 发动机时间对得上公开数据")
local W = AD.W
check(W.aim9l.burn == 5.2 and W.aim9m.burn == 5.2 and #W.aim9l.thr == 1, "AIM-9L / 9M：Mk 36 单推力 5.2 秒")
check(W.r60.burn == 3.0 and W.pl2.burn == 2.2, "R-60M 3 秒、霹雳-2（AIM-9B 那一代）2.2 秒")
check(#W.aim7f.thr == 2 and W.aim7f.thr[1][1] == 4.5 and W.aim7f.thr[2][1] == 11 and W.aim7f.thr[1][2] > W.aim7f.thr[2][2] * 3,
  string.format("AIM-7F：Mk 58 助推 %.1f 秒 + 续航 %.0f 秒（助推的推力是续航的 %.1f 倍）", W.aim7f.thr[1][1], W.aim7f.thr[2][1], W.aim7f.thr[1][2] / W.aim7f.thr[2][2]))
check(W.aim54.burn == 27 and #W.aim54.thr == 1, "AIM-54：Mk 47 单推力 27 秒（烧得最久）")
do
  local longest, lid = 0, nil
  for id, w in pairs(aam) do if w.burn > longest then longest, lid = w.burn, id end end
  check(lid == "aim54", "烧得最久的是 AIM-54（" .. tostring(lid) .. " " .. longest .. " 秒）")
end
check(W.pl15.pulse ~= nil and W.k77m.pulse ~= nil and W.aim120.pulse == nil, "霹雳-15、K-77M 双脉冲；AIM-120 没有")

print("③ 0.9 马赫平飞打出去的最快速度")
local res = {}
do
  local over, slow = {}, {}
  local HELI = { aim92 = true, igla = true, ty90 = true, type91 = true }
  for id, w in pairs(aam) do
    local r = fly(w, HELI[id] and 0.1 or 0.9)
    res[id] = r
    if r.peak > w.speed / MACH + 1e-6 then over[#over + 1] = id end
    if r.peak < 1.6 then slow[#slow + 1] = string.format("%s %.2f", id, r.peak) end
  end
  check(#over == 0, "都不超过卡上的最大速度" .. table.concat(over, " "))
  check(#slow == 0, "都过了 1.6 马赫" .. table.concat(slow, "；"))
  local function p(id) return res[id].peak end
  print(string.format("   红外：霹雳-2 %.2f、R-60M %.2f、霹雳-5B %.2f、AIM-9L %.2f、R-73 %.2f、霹雳-8B %.2f、AIM-9X %.2f 马赫", p("pl2"), p("r60"), p("pl5"), p("aim9l"), p("r73"), p("pl8"), p("aim9x")))
  print(string.format("   雷达：R-98 %.2f、AIM-7F %.2f、R-27R %.2f、R-27ER %.2f、霹雳-12 %.2f、AIM-120 %.2f、R-77 %.2f、AIM-54 %.2f、霹雳-15 %.2f、K-77M %.2f 马赫",
    p("r98mr"), p("aim7f"), p("r27r"), p("r27er"), p("pl12"), p("aim120"), p("r77"), p("aim54"), p("pl15"), p("k77m")))
  check(math.abs(p("pl2") - 1.7) < 0.01 and math.abs(p("aim9l") - 2.5) < 0.06, "霹雳-2 到卡上的 1.7 马赫、AIM-9L 到卡上的 2.5 马赫上下")
  check(p("aim120") > 2.4 and p("aim120") < 4 and p("r27er") > p("r27r") + 0.3, "AIM-120 低空两马赫半以上（卡上的 4 马赫是高空的）；R-27ER 比 R-27R 快")
end

print("④ 飞多远")
do
  local function x(id, s) return res[id].at[s] and res[id].at[s].x or 0 end
  local bvr, wvr = { "aim120", "pl12", "r27er", "r77", "aim7f" }, { "aim9l", "r73", "r60", "pl5", "pl8" }
  local worstB, bestW = 1e9, 0
  for _, id in ipairs(bvr) do worstB = math.min(worstB, x(id, 20)) end
  for _, id in ipairs(wvr) do bestW = math.max(bestW, x(id, 20)) end
  check(worstB > bestW, string.format("20 秒：中距弹最近的（%.1f 公里）也比格斗弹最远的（%.1f 公里）远", worstB, bestW))
  local slowest, sid = 1e9, nil
  for _, id in ipairs({ "aim120", "pl12", "r27er", "r77", "aim7f", "aim54", "r27r" }) do
    if x(id, 10) < slowest then slowest, sid = x(id, 10), id end
  end
  check(sid == "aim54", string.format("头 10 秒 AIM-54 飞得最近（%.1f 公里：起步慢）", slowest))
  -- 低空打的 AIM-54 不占便宜（空气密、弹粗），但烧得久：40 秒时别的中距弹早就滑着掉速了，它还比 AIM-120 快、总路程也追上来了
  check(res.aim54.at[40].m > res.aim120.at[40].m + 0.2 and x("aim54", 40) > x("aim120", 40),
    string.format("40 秒：AIM-54 %.2f 马赫、%.1f 公里；AIM-120 %.2f 马赫、%.1f 公里", res.aim54.at[40].m, x("aim54", 40), res.aim120.at[40].m, x("aim120", 40)))
  check(res.pl15.at[20].m > res.aim120.at[20].m and res.k77m.at[20].m > res.aim120.at[20].m,
    string.format("第 20 秒：霹雳-15 %.2f、K-77M %.2f 马赫（第二脉冲），AIM-120 %.2f", res.pl15.at[20].m, res.k77m.at[20].m, res.aim120.at[20].m))
end

print("⑤ 推力矢量")
check((W.r73.tvc or 0) > 0 and (W.aim9x.tvc or 0) > 0 and (W.pl10.tvc or 0) > 0 and W.aim9m.tvc == nil, "R-73、AIM-9X、霹雳-10 有燃气舵；AIM-9M 没有")
check(res.r73.g1 > res.aim9m.g1 * 2, string.format("刚出架第 1 秒：R-73 拉得动 %.0f G，AIM-9M %.0f G", res.r73.g1, res.aim9m.g1))
check(res.r73.gAfter <= W.r73.g + 1e-6, string.format("烧完只剩气动的（%.0f G，不超过卡上的 %d G）", res.r73.gAfter, W.r73.g))

print("⑥ 同族")
local function same(a, b)
  local A, B = W[a], W[b]
  if A.burn ~= B.burn or #A.thr ~= #B.thr or A.k ~= B.k then return false end
  for i, seg in ipairs(A.thr) do if seg[2] ~= B.thr[i][2] then return false end end
  return true
end
check(same("aim9l", "aim9m"), "AIM-9M 和 9L：同一台发动机、同一个弹体")
check(same("aim7f", "aim7m"), "AIM-7M 和 7F：同一台发动机、同一个弹体")
check(W.r98mt.k > W.r98mr.k, "R-98MT 的红外罩阻力比雷达罩大一点")

print(fails == 0 and "全部通过" or ("不对 " .. fails .. " 处"))
if fails > 0 then os.exit(1) end

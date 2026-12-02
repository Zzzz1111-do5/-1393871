-- 空空弹能量、机动的平衡（快测试，不开服）：python3 tools/mock/run.py tools/mock/mslbalance.lua
--   用户 12-01 夜「给导弹机动性和能量配合现实中的数据和游戏分级做一个平衡」（AirDefs.BAL；只管飞行性能，导引头 / 锁定 / 制导不动）：
--   ① 每一型空空弹都在平衡表里（真实单位：马赫、秒）
--   ② 对得上公开数据：发动机时间（Mk 36 约 5.2 秒、R-60 约 3 秒、AIM-9B 那一代约 2.2 秒、AIM-7F 助推 4.5 秒、AIM-120 助推约 2 秒、R-27ER 助推约 2 秒、
--      AIM-54 烧得最久）、过载（战雷资料卡 / 公开资料）、0.9 马赫平飞打出去到顶的马赫数（表里每行注释写的目标，差 0.05 以内）
--   ③ 分级：同一类弹（喷气机挂的红外 / 雷达、直升机筒射的），按最早挂它的那一型的分级排——差一档以上（≥ 0.7）的，分级高的不能被分级低的
--      在「射程、中段速度、过载」三样上全面压过（同一档里真弹本来就有强有弱，不管）
--   ④ 推力矢量：R-73 刚出架（第 1 秒、还慢）能拉的过载是 AIM-9M 的两倍以上；烧完就没了（只剩气动的）
--   ⑤ 同族：AIM-9M 和 9L 同弹体（9M 少烟药略弱一点）、AIM-7M 和 7F 同发动机同弹体、R-98MT 红外罩阻力大一点
--   飞法同服务器 Air.lua guideMissile 的能量那几行（发动机 AirDefs.motorAcc、阻力 ∝ v²、烧完掉到 out 以下没能量）；不转弯、不算重力（平飞）
local R = dofile(MOCK_DIR .. "/rbx.lua")
dofile(MOCK_DIR .. "/load.lua")(R, SRC_DIR)
local RS = R.services.ReplicatedStorage
local AD = R.require(RS:FindFirstChild("AirDefs"))
local TT = R.require(RS:FindFirstChild("TechTree"))
local fails = 0
local function check(ok, what)
  print((ok and "  通过 " or "  不对 ") .. what)
  if not ok then fails = fails + 1 end
end
local M = AD.M
local MACH = 340 * M

-- 平飞：0.9 马赫（直升机筒射的从悬停 0.1 马赫）打出去，记到顶、各距离的速度、飞多远没能量、第 1 秒能拉几 G
local function fly(w, m0)
  local spd, t, x, vmax = m0 * MACH, 0, 0, 0
  local dt = 1 / 60
  local at, g1, gAfter = {}, nil, nil
  while t < (w.life or 8) do
    local motor = AD.motorOn(w, t)
    if motor then spd = spd + AD.motorAcc(w, t) * dt end
    spd = spd - (w.bleed or 0.12) * w.speed * (spd / w.speed) ^ 2 * dt
    spd = math.min(spd, w.speed * 1.3)
    vmax = math.max(vmax, spd)
    x = x + spd * dt
    t = t + dt
    local aero = (w.g or 30) * (spd / w.speed) ^ 2
    if not g1 and t >= 1 then g1 = aero + ((w.tvc and motor) and w.tvc or 0) end
    if not gAfter and not motor and t > (w.burn or 3) then gAfter = { aero = aero, tot = aero + ((w.tvc and AD.motorOn(w, t)) and w.tvc or 0) } end
    for _, km in ipairs({ 3, 8, 15 }) do
      if not at[km] and x >= km * 1000 * M then at[km] = spd / MACH end
    end
    if not motor and spd < w.speed * (w.out or 0.3) then break end
  end
  return { peak = vmax / MACH, reach = x / M / 1000, m3 = at[3] or 0, m8 = at[8] or 0, m15 = at[15] or 0, g1 = g1 or 0, gAfter = gAfter }
end

local aam = {}
for id, w in pairs(AD.W) do if w.kind == "aam" then aam[id] = w end end

print("① 每一型空空弹都在平衡表里")
do
  local miss = {}
  for id in pairs(aam) do if not AD.BAL[id] then miss[#miss + 1] = id end end
  table.sort(miss)
  check(#miss == 0, "空空弹都写了（马赫、发动机、助推、掉速、过载）" .. ((#miss > 0) and ("：缺 " .. table.concat(miss, " ")) or ""))
  local bad = {}
  for id, b in pairs(AD.BAL) do
    local w = aam[id]
    if not w then bad[#bad + 1] = id .. " 不是空空弹"
    elseif math.abs(w.speed - b.M * MACH) > 0.5 or w.burn ~= b.burn or w.g ~= b.g or w.dv ~= b.dv then bad[#bad + 1] = id .. " 没盖上" end
  end
  table.sort(bad)
  check(#bad == 0, "表里的数盖到了武器上（额定速度 = 马赫 × 340 米 × " .. M .. " 格）" .. ((#bad > 0) and ("：" .. table.concat(bad, "；")) or ""))
end

local R0 = {}
for id, w in pairs(aam) do R0[id] = fly(w, (w.eject == "tube") and 0.1 or 0.9) end

print("② 对得上公开数据")
do
  local W = AD.W
  local function boost(w) return (w.bf or 0.35) * w.burn end
  check(math.abs(W.aim9l.burn - 5.2) < 0.01 and math.abs(W.aim9m.burn - 5.2) < 0.01 and math.abs(W.aim9x.burn - 5.2) < 0.01,
    "AIM-9L / 9M / 9X：Mk 36 发动机烧 5.2 秒")
  check(math.abs(W.r60.burn - 3) < 0.01 and math.abs(W.pl2.burn - 2.2) < 0.01, "R-60 烧 3 秒、霹雳-2（仿 AIM-9B）烧 2.2 秒")
  check(math.abs(boost(W.aim7f) - 4.5) < 0.1 and W.aim7f.burn > 10, string.format("AIM-7F：Mk 58 助推 %.1f 秒（文件 4.5）+ 续航（游戏里共 %.1f 秒）", boost(W.aim7f), W.aim7f.burn))
  check(boost(W.aim120) >= 1.4 and boost(W.aim120) <= 2.1 and W.aim120.burn - boost(W.aim120) >= 5, string.format("AIM-120：助推 %.1f 秒 + 续航 %.1f 秒（公开 1.4–2 + 5–6）", boost(W.aim120), W.aim120.burn - boost(W.aim120)))
  check(boost(W.r27er) >= 1.8 and boost(W.r27er) <= 2.5 and W.r27er.burn >= 8.5, string.format("R-27ER：助推 %.1f 秒 + 续航 %.1f 秒（2 + 7）", boost(W.r27er), W.r27er.burn - boost(W.r27er)))
  local longest = true
  for id, w in pairs(aam) do if id ~= "aim54" and (w.burn or 0) >= W.aim54.burn then longest = false end end
  check(longest and W.aim54.mt == "single", string.format("AIM-54：单推力烧得最久（%.0f 秒；真弹约 30 秒，按游戏射程比例缩）", W.aim54.burn))
  local G = { aim9l = 30, aim9m = 30, r60 = 30, pl5 = 30, r73 = 40, pl8 = 40, aim9x = 50, r74 = 50, aim120 = 35, pl12 = 38, r77 = 50,
    r27r = 30, r27er = 30, aim54 = 17, aim7f = 25, aim7m = 25, r98mr = 14, pl2 = 11 }
  local bad = {}
  for id, g in pairs(G) do if W[id].g ~= g then bad[#bad + 1] = string.format("%s %s（应 %d）", id, tostring(W[id].g), g) end end
  table.sort(bad)
  check(#bad == 0, "过载照战雷资料卡 / 公开资料（9L / 9M / R-60M / 霹雳-5B 30、R-73 / 霹雳-8B 40、9X / R-74 / R-77 50、AIM-120 35、霹雳-12 38、R-27 30、AIM-54 17、AIM-7 25）"
    .. ((#bad > 0) and ("：" .. table.concat(bad, "；")) or ""))
  -- 0.9 马赫平飞打出去到顶（直升机的从悬停）：表里每行注释的目标
  local PEAK = { pl2 = 1.85, r60 = 2.05, pl5 = 2.15, aim9l = 2.20, aim9m = 2.18, pl8 = 2.30, r73 = 2.25, aim9x = 2.40, r74 = 2.40, pl10 = 2.45,
    igla = 1.65, type91 = 1.75, ty90 = 1.80, aim92 = 2.0,
    r98mr = 2.3, aspide = 2.5, aim7f = 2.65, aim7m = 2.65, r27r = 2.9, r27er = 3.3, pl12 = 3.1, aim120 = 3.25, r77 = 3.2, aim54 = 2.55, pl15 = 3.45, k77m = 3.5 }
  local off = {}
  for id, m in pairs(PEAK) do
    if math.abs(R0[id].peak - m) > 0.05 then off[#off + 1] = string.format("%s %.2f（应 %.2f）", id, R0[id].peak, m) end
  end
  table.sort(off)
  check(#off == 0, "到顶的马赫数对得上（红外 1.85–2.45、雷达 2.3–3.5，比资料上的高空马赫低一成）" .. ((#off > 0) and ("：" .. table.concat(off, "；")) or ""))
  check(R0.aim54.peak < R0.aim120.peak and R0.aim54.m8 > 2 and R0.aim54.reach > R0.aim120.reach, string.format("AIM-54 起步慢（到顶 %.2f 马赫）但飞得最远之一（%.1f 公里，AIM-120 %.1f）",
    R0.aim54.peak, R0.aim54.reach, R0.aim120.reach))
  check(R0.r77.reach < R0.aim120.reach and W.r77.g > W.aim120.g, string.format("R-77 格栅舵：过载比 AIM-120 大（%d / %d）、射程近（%.1f / %.1f 公里）",
    W.r77.g, W.aim120.g, R0.r77.reach, R0.aim120.reach))
  check(R0.aim7f.m8 > R0.r27r.m8 and R0.r27r.peak > R0.aim7f.peak, string.format("AIM-7F 长续航：8 公里处 %.2f 马赫（R-27R %.2f）；R-27R 助推猛、到顶快（%.2f / %.2f）",
    R0.aim7f.m8, R0.r27r.m8, R0.r27r.peak, R0.aim7f.peak))
end

print("③ 分级")
do
  -- 每型弹：最早挂它的那一型的分级（喷气机挂的看喷气机，筒射的看直升机）
  local brOf = {}
  for _, nat in ipairs(TT.NATIONS) do
    for _, branch in ipairs(TT.BRANCHES) do
      for _, it in ipairs(TT.list[nat][branch]) do
        local id = it.play
        local d0 = id and AD.D[id]
        if d0 then
          local d = AD.get(id, it.key)
          for _, s in ipairs(d.st or {}) do
            for _, o in ipairs(s.opts or {}) do
              local w = aam[o]
              if w and ((w.eject == "tube") == (d0.kind == "heli")) and (not brOf[o] or it.br < brOf[o]) then brOf[o] = it.br end
            end
          end
        end
      end
    end
  end
  local function cls(id) local w = aam[id] return (w.eject == "tube") and "筒射" or ((w.seeker == "radar" or id:match("^r98")) and "雷达" or "红外") end
  local rows = {}
  for id in pairs(aam) do if brOf[id] then rows[#rows + 1] = id end end
  table.sort(rows, function(a, b) if cls(a) ~= cls(b) then return cls(a) < cls(b) end if brOf[a] ~= brOf[b] then return brOf[a] < brOf[b] end return a < b end)
  for _, id in ipairs(rows) do
    local r, w = R0[id], aam[id]
    print(string.format("     %s %4.1f %-7s 到顶 %.2f 马赫  %s %.2f  射程 %4.1f 公里  过载 %2d%s  第 1 秒 %4.1f G", cls(id), brOf[id], id, r.peak,
      (cls(id) == "雷达") and "8 公里处" or "3 公里处", (cls(id) == "雷达") and r.m8 or r.m3, r.reach, w.g, w.tvc and ("+" .. w.tvc) or "   ", r.g1))
  end
  -- 真弹本来就强、问题在挂它的那一型分级偏低的：不改导弹数据，单独列出来（告诉用户，要不要调那一型的分级用户定）
  local BR_NOTE = {
    ["aim92>igla"] = "OH-58D 基奥瓦勇士（8.7，12-01 另一个对话加的）挂毒刺：毒刺真弹就比针-V 快（750 / 570 米每秒）、射程远——是这架的分级偏低，不是导弹数据",
  }
  local bad = {}
  for _, a in ipairs(rows) do
    for _, b in ipairs(rows) do
      if cls(a) == cls(b) and brOf[b] - brOf[a] >= 0.65 and BR_NOTE[a .. ">" .. b] then
        print("     提醒：" .. a .. "（" .. brOf[a] .. "）全面压过 " .. b .. "（" .. brOf[b] .. "）——" .. BR_NOTE[a .. ">" .. b])
      elseif cls(a) == cls(b) and brOf[b] - brOf[a] >= 0.65 then   -- a 低一档以上、b 高
        local ra, rb = R0[a], R0[b]
        local mid = (cls(a) == "雷达") and "m8" or "m3"
        local ga, gb = aam[a].g + (aam[a].tvc or 0), aam[b].g + (aam[b].tvc or 0)
        if ra.reach >= rb.reach * 0.99 and ra[mid] >= rb[mid] * 0.99 and ga >= gb then
          bad[#bad + 1] = string.format("%s（%.1f）全面压过 %s（%.1f）", a, brOf[a], b, brOf[b])
        end
      end
    end
  end
  check(#bad == 0, "分级高一档以上的，没有被分级低的在射程、中段速度、过载上全面压过" .. ((#bad > 0) and ("：" .. table.concat(bad, "；")) or ""))
  local function top(c, hi)
    local best = nil
    for _, id in ipairs(rows) do if cls(id) == c and brOf[id] >= hi and (not best or R0[id].reach > R0[best].reach) then best = id end end
    return best
  end
  local far = true
  for _, id in ipairs(rows) do
    if cls(id) == "雷达" and brOf[id] < 14 and (R0[id].reach >= R0[top("雷达", 14)].reach or R0[id].m15 >= math.min(R0.pl15.m15, R0.k77m.m15)) then far = false end
  end
  check(far, string.format("最高一档（14.0 以上）的雷达弹射程最远、15 公里处还最快（霹雳-15 %.2f、K-77M %.2f 马赫：双脉冲；AIM-54 %.2f、R-27ER %.2f）",
    R0.pl15.m15, R0.k77m.m15, R0.aim54.m15, R0.r27er.m15))
  check(R0.pl2.reach < R0.r60.reach and R0.r60.reach < R0.pl5.reach and R0.pl5.reach < R0.aim9l.reach and R0.aim9l.reach <= R0.r73.reach and R0.r73.reach < R0.aim9x.reach,
    string.format("红外弹射程按代排：霹雳-2 %.1f < R-60 %.1f < 霹雳-5B %.1f < AIM-9L %.1f ≤ R-73 %.1f < AIM-9X %.1f 公里",
      R0.pl2.reach, R0.r60.reach, R0.pl5.reach, R0.aim9l.reach, R0.r73.reach, R0.aim9x.reach))
end

print("④ 推力矢量")
do
  local r73, r9m, r9x = R0.r73, R0.aim9m, R0.aim9x
  check(r73.g1 > r9m.g1 * 2, string.format("R-73 刚出架（第 1 秒）能拉 %.0f G，AIM-9M %.0f G（燃气舵：离轴发射拐得过来）", r73.g1, r9m.g1))
  check(r9x.g1 >= r73.g1, string.format("AIM-9X（14.0）刚出架 %.0f G，不比 R-73（12.0）差", r9x.g1))
  check(r73.gAfter and math.abs(r73.gAfter.tot - r73.gAfter.aero) < 1e-6, "烧完了推力矢量就没了（只剩气动的）")
  local tv = 0
  for _, w in pairs(aam) do if w.tvc then tv = tv + 1 end end
  check(tv == 4 and AD.W.r73.tvc and AD.W.r74.tvc and AD.W.aim9x.tvc and AD.W.pl10.tvc, "有燃气舵的就四型：R-73、R-74、AIM-9X、霹雳-10")
end

print("⑤ 同族")
do
  local W = AD.W
  check(W.aim9m.speed == W.aim9l.speed and W.aim9m.burn == W.aim9l.burn and W.aim9m.dv < W.aim9l.dv, "AIM-9M 同 9L 的弹体、发动机，少烟药冲量略小")
  check(W.aim7m.same == "aim7f" and W.aim7m.dv == W.aim7f.dv and W.aim7m.burn == W.aim7f.burn and W.aim7m.g == W.aim7f.g, "AIM-7M 同 7F 的发动机、弹体（改的是导引头）")
  check(W.r98mt.bleed > W.r98mr.bleed and W.r98mt.dv == W.r98mr.dv, "R-98MT 红外罩（半球形）比 R-98MR 雷达罩阻力大一点")
end

print(fails == 0 and "\n全部通过" or ("\n" .. fails .. " 项不对"))
TEST_CODE = (fails == 0) and 0 or 1

--!nocheck
-- 跟战雷对表（用户 12-01「部分飞机给机动性进行一点点微调 和推力的微调」「我需要完全按照战雷的规则来」）：lune run tools/test/wtperf.luau [型号键…] [noplay]
--   每个科技树里的喷气机，用 FlightModel 自己的物理按战雷资料卡的口径算一遍，跟战雷 wiki 的数比：
--   战雷的口径（游戏本地化文本 menu.csv 的说明，datamine lang.vromfs.bin_u/lang/menu.csv「shop/max_climbSpeed/tooltip」「shop/turn_time/tooltip」）：
--     · 爬升率：干净构型、满内油、海平面的最大爬升率；
--     · 盘旋时间：1000 米高度、速度和高度都不变的 360° 持续盘旋最短要几秒；
--     · 极速：给定高度（多数 1～1.4 万米）的平飞最大速度。
--   战雷的数：wiki.warthunder.com/unit/<下表的 id>（2026-12-01 取的）里的「Flight performance」，RB（历史模式）白板 / 满改两档。
--   我们这边：重量 = 空重 + 满内油（FM.AC 的 m0 + fi，干净构型；Fly.lua 起飞就是这个式子再加挂载），满改 = 推力 ×（散热器 1.02 × 压缩机 1.03 ×
--     发动机 1.05 × 新发动机 1.04，WtMods.AIR），跟战雷满改比。
--   算的：极速（FM.vTop：海平面 / 战雷给的高度）、海平面稳定爬升（每个速度解爬升角，T − D0 − K(W cosγ)²/qS = W sinγ）、
--     1000 米持续盘旋（FM.em 扫速度取最大转弯角速度）——这三样是物理本身（AI、整备资料卡也按这个）；
--     「玩家」：键盘满杆盘旋（Fly.lua 的输入：stick、lin、guard、pathFollow 航迹跟机头），坡度由「飞行员」调到保持高度，飞 100 秒，
--     最后 15 秒的转弯角速度（航迹跟机头帮着转，掉的速度由推力补——玩家实际拿到的）；它主要看拉杆的俯仰角速度 qmax × PQ_K，
--     所以「战雷比例的 qmax」= F-16C 的 0.55 × 战雷 F-16C 盘旋时间 ÷ 这一型的战雷盘旋时间（玩家盘旋的快慢按战雷的排序）。
--   查（「不对」就是超了）：
--     ① 爬升：白板 / 战雷白板、满改 / 战雷满改两个比值的几何平均在 0.88～1.12；
--     ② 持续盘旋（物理）：战雷盘旋时间 ÷ 我们的，跟全队的中位数差不超过 12%（全队整体比战雷灵约三成：用户 11-28 要的转弯机动性 AGILE
--        和偏乐观的诱导阻力是全队一起的，没动；单个飞机的相对强弱照战雷）；
--     ③ 玩家盘旋：qmax 跟「战雷比例的 qmax」差不超过 6%；
--     ④ 海平面 / 1000 米极速：战雷给的是低空的（A-10、苏-25），差不超过 8%；
--     12-01 微调完还差得多的写在下面 KNOWN 里（为什么、允许到多少），比那个再差就算不对——以后谁改了参数让它们更偏，这里会报出来。
--   noplay：不跑玩家盘旋的模拟（快一点）；why：把 KNOWN 里的原因也打出来
--   试改（不动文件）：OVR="su27.Ta=*0.93;ru_su27sm.qmax=0.48" lune run tools/test/wtperf.luau——FM.AC / FM.VAR 那一行的量，=*k 是乘、=v 是改成
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local FM = luau.load(fs.readFile(process.env.FM_PATH or "src/ReplicatedStorage/FlightModel.lua"), { debugName = "FlightModel" })()
for item in string.gmatch(process.env.OVR or "", "[^;]+") do
  local k, f, op, v = string.match(item, "^%s*([%w_]+)%.([%w_]+)=(%*?)([%d%.%-]+)%s*$")
  local row = k and (FM.VAR[k] or FM.AC[k])
  if row then
    local cur = row[f]
    if cur == nil and FM.VAR[k] then cur = FM.AC[FM.VAR[k].base][f] end
    row[f] = (op == "*") and cur * tonumber(v) or tonumber(v)
    print(string.format("试改 %s.%s：%s → %s", k, f, tostring(cur), tostring(row[f])))
  else
    print("试改看不懂：" .. item)
  end
end
local G0, DEG, RAD = FM.G, 180 / math.pi, math.pi / 180
local MODK = 1.02 * 1.03 * 1.05 * 1.04   -- WtMods.AIR 满改的推力
local QREF, TTREF = 0.55, 21.2           -- 「战雷比例的 qmax」：F-16C 的 qmax、战雷 F-16C 白板盘旋时间（秒）

-- 战雷 wiki（RB 历史模式）：{ 科技树键, FM 键（FM.get 的第一个参数）, wiki id, 名字, 极速高度 m, 极速 km/h 白板, 满改, 爬升 m/s 白板, 满改, 盘旋 s 白板, 满改 }
local WT = {
  { "cn_j6", "j6", "mig-19s", "MiG-19S", 10000, 1435, 1451, 156.7, 190.0, 25.6, 24.0 },   -- 歼-6 是米格-19S 的仿制（战雷的 J-6A 是带雷达的甲型，盘旋 33.7 s）
  { "cn_j10a", "j10", "j_10a", "J-10A", 12000, 2008, 2146, 216.6, 270.0, 21.3, 19.7 },
  { "cn_j10c", "j10", "j_10c", "J-10C", 12000, 2039, 2203, 241.2, 295.0, 21.6, 20.0 },
  { "cn_j8ii", "j8", "j_8b", "J-8B", 12000, 2207, 2300, 160.1, 200.0, 28.9, 27.0 },   -- 歼-8II 量产型（歼-8B），两台涡喷-13A-II
  { "cn_j11", "j11", "j_11", "J-11", 12000, 2352, 2491, 160.7, 210.0, 26.1, 24.5 },
  { "cn_j11b", "j11", "j_11b", "J-11B", 12000, 2335, 2498, 182.9, 235.0, 25.6, 24.2 },
  { "cn_j16", "j16", "j_16", "J-16", 12000, 2353, 2513, 200.2, 255.0, 23.8, 22.5 },
  { "cn_j15t", "j15t", "j_15t", "J-15T", 12000, 2323, 2498, 188.5, 240.0, 25.3, 24.0 },
  { "ru_mig29", "mig29", "mig_29_9_12", "MiG-29 (9-12)", 14000, 2306, 2452, 261.8, 320.0, 21.4, 19.8 },
  { "de_mig29g", "mig29", "mig_29_9_12g", "MiG-29G", 14000, 2306, 2452, 257.2, 315.0, 21.3, 19.6 },
  { "us_f16a", "f16", "f_16a_block_10", "F-16A", 10973, 2072, 2156, 251.3, 305.0, 21.2, 19.5 },
  { "us_f16c", "f16", "f_16c_block_50", "F-16C Block 50", 10973, 2074, 2170, 249.3, 300.0, 21.2, 19.5 },
  { "us_f14a", "f14", "f_14a_early", "F-14A Early", 12192, 2191, 2221, 170.7, 204.0, 25.3, 24.0 },
  { "us_f15a", "f15", "f_15a", "F-15A", 10668, 2529, 2592, 265.2, 330.0, 22.0, 20.5 },
  { "us_f15c", "f15", "f_15c_msip2", "F-15C MSIP II", 10668, 2533, 2610, 218.9, 280.0, 23.7, 22.0 },
  { "us_f15e", "f15", "f_15e", "F-15E", 10668, 2644, 2718, 257.9, 325.0, 22.5, 21.0 },
  { "jp_f15j", "f15", "f_15j", "F-15J", 10668, 2530, 2592, 247.3, 310.0, 23.4, 21.9 },
  { "jp_f15jm", "f15", "f_15j_kai", "F-15J(M)", 10668, 2515, 2592, 246.9, 310.0, 23.5, 21.9 },
  { "jp_f2a", "f16", "f_2a", "F-2A", 10973, 1892, 1970, 231.8, 280.0, 19.8, 18.2 },
  { "us_a10a", "a10c", "a_10a_early", "A-10A", 0, 657, 676, 19.4, 25.5, 30.8, 29.0 },
  { "us_a10c", "a10c", "a_10c", "A-10C", 0, 657, 676, 19.4, 25.5, 30.8, 29.0 },
  { "us_f117a", "f117", "f_117", "F-117", 0, 973, 1050, 24.1, 34.0, 42.9, 40.0 },   -- 12-19（wiki 2.63 版的卡：海平面极速、爬升、盘旋）
  { "ru_su27", "su27", "su_27", "Su-27", 12000, 2359, 2498, 174.0, 225.0, 25.1, 23.5 },
  { "ru_su27sm", "su27", "su_27sm", "Su-27SM", 12000, 2343, 2498, 182.8, 235.0, 24.0, 22.5 },
  { "ru_su30sm", "j16", "su_30sm", "Su-30SM", 12000, 2172, 2304, 158.8, 205.0, 25.6, 24.0 },
  { "ru_su25", "su25", "su_25", "Su-25", 1000, 961, 979, 62.7, 80.0, 29.1, 27.0 },
}
-- 科技树里战雷没有的（歼-20、歼-35、轰-6K、F-35A、F-22A、B-2、MQ-9、苏-35S、T-50、苏-57）：只打出来，不比
local NOWT = { { "cn_j20", "j20" }, { "cn_j35", "j35" }, { "cn_h6k", "h6k" }, { "us_f35a", "f35" }, { "us_f22a", "f22" }, { "us_b2", "b2" },
  { "us_mq9", "mq9" }, { "ru_su35s", "su35" }, { "ru_t50", "t50" }, { "ru_su57", "su57" } }
-- 一点点微调（12-01）以后还偏的：允许到多少、为什么（climb 爬升几何平均上限、climbLo 下限、turn 盘旋比跟中位数的差（−0.2 = 慢两成也行）、speed 极速差上限）
local KNOWN = {
  cn_j11 = { climb = 1.25, why = "侧卫一族只把装机推力打了九二折；战雷的歼-11 早期型比它的苏-27 重 0.6 吨（我们同一个重量）" },
  cn_j11b = { climb = 1.22, why = "战雷把涡扇-10A 只当 AL-31F 再好 5%，我们按额定 132 千牛（九二折）" },
  ru_su27sm = { climb = 1.21, why = "AL-31F-M1 同上：战雷的苏-27SM 爬升只比苏-27 好 5%" },
  ru_su27 = { climb = 1.16, why = "侧卫一族只把装机推力打了九二折（再砍就不是一点点了）" },
  us_f15c = { climb = 1.2, why = "F-15C / F-15J 用同一个飞行模型（F-15J 1.05）；战雷的 F-15C MSIP II 比 F-15J 重 1.1 吨" },
  us_a10a = { climb = 1.6, speed = 0.1, why = "战雷的 A-10 比真机还弱（满油爬升 19.4 m/s，真机初始爬升约 30 m/s；海平面 657 km/h，真机干净构型 706）：推力九二折、阻力加一成七就停了" },
  us_a10c = { climb = 1.6, speed = 0.1, why = "同 A-10A" },
  ru_su25 = { climb = 1.22, turn = 0.15, why = "战雷的苏-25 比我们重 0.9 吨（满油）；推力九折、升力和诱导阻力都收了以后爬升还高两成、还灵一点点" },
  cn_j10a = { turn = -0.2, why = "战雷的歼-10A 比歼-10C 轻 0.77 吨（我们两型空重一样），所以它在战雷里转得跟歼-10C 一样好" },
  us_f15e = { turn = -0.2, climbLo = 0.9, why = "我们的内油含保形油箱的 4.3 吨（满油 24.7 吨），战雷只算 6.1 吨内油" },
}

local want, PLAY, PRINTWHY = {}, true, false
for i = 1, #process.args do
  local a = process.args[i]
  if a == "noplay" then PLAY = false elseif a == "why" then PRINTWHY = true else want[a] = true end
end
local function pick(k) return next(want) == nil or want[k] end

-- 推力乘 k 的一份（满改）；F-14 的后掠缓存按 key 分开
local function withThrust(D, k)
  local E = setmetatable({ key = D.key .. "*" .. k, Tm = D.Tm * k, Ta = D.Ta * k }, { __index = D })
  if D.prop then E.prop = setmetatable({ P = D.prop.P * k, Tst = D.prop.Tst * k }, { __index = D.prop }) end
  return E
end
local function climb(D, m)
  local W = m * G0
  local best = 0
  for V = 40, 450, 2 do
    local e = FM.em(D, m, V, 0, nil)
    local rho, sos = FM.atmo(0)
    local E = FM.sweep(D, V / sos)
    local qS = 0.5 * rho * V * V * E.S
    local ex = e.T - e.D0
    local lo, hi = 0, 1
    if ex >= W then lo = 1
    else
      for _ = 1, 40 do
        local s = (lo + hi) / 2
        if ex - E.Kc * (W * math.sqrt(1 - s * s)) ^ 2 / qS - W * s > 0 then lo = s else hi = s end
      end
    end
    best = math.max(best, V * lo)
  end
  return best
end
local function turnTime(D, m)
  local best = 0
  for V = 50, 420, 1 do best = math.max(best, FM.em(D, m, V, 1000, nil).ws) end
  return (best > 0) and (2 * math.pi / best) or 999
end
local function bankOf(F)
  local rX, rY, rZ, uX, uY = FM.axes(F)
  return math.atan2(-rY, uY)
end
-- 玩家键盘满杆盘旋（见上面）：返回最后 15 秒的平均转弯角速度换成一圈的秒数、那时的速度 km/h、速度变化 m/s²
local function playTurn(D, m)
  local h0, V0 = 1000, 120
  local a = FM.trimLevel(D, m, V0, (FM.atmo(h0)))
  local c, sn = math.cos(a), math.sin(a)
  local F = FM.new(D, { 1, 0, 0, 0, c, -sn, 0, sn, c }, 0, 0, -V0, 130)
  local env = { m = m, h = h0, pathFollow = true }
  local inp = { mode = "stick", sx = 0, sy = 1, sz = 0, thr = 130, lin = true, guard = true }
  local phiT, dt, t, T = 0, 1 / 60, 0, 100
  local acc, cnt, last, v1, v2 = 0, 0, nil, nil, nil
  while t < T do
    phiT = math.clamp(phiT + (0.02 * F.vy + 0.004 * (env.h - h0)) * dt * 3, 0, 88 * RAD)
    inp.sx = math.clamp(3 * (phiT - bankOf(F)) - 0.25 * F.p, -1, 1)
    local _, dy = FM.step(F, D, dt, inp, env)
    env.h += dy
    t += dt
    local hd = math.atan2(F.vx, -F.vz)
    if t > T - 15 then
      local V = math.sqrt(F.vx * F.vx + F.vy * F.vy + F.vz * F.vz)
      if last then
        local d = hd - last
        while d > math.pi do d -= 2 * math.pi end
        while d < -math.pi do d += 2 * math.pi end
        acc += d
        cnt += dt
      end
      v1 = v1 or V
      v2 = V
    end
    last = hd
  end
  local w = math.abs(acc / math.max(cnt, 1e-6))
  return 2 * math.pi / math.max(w, 1e-6), v2 * 3.6, (v2 - v1) / 15
end
local function cfg(treeKey, fk)
  return FM.get(fk, treeKey)
end

local bad = 0
local function check(ok, msg)
  if not ok then
    bad += 1
    print("    不对 " .. msg)
  end
end
local function pct(a, b) return string.format("%+4.0f%%", (a / b - 1) * 100) end

print(string.format("%-10s %-14s %6s | %5s %5s %5s %5s | %5s %5s %5s %5s %5s | %5s %5s %5s %5s | %10s %4s %5s %5s | %4s %4s",
  "科技树", "战雷", "满油kg", "海平面", "高空", "战雷", "差", "爬升", "战雷", "满改", "战雷", "几何", "盘旋", "战雷", "满改", "战雷", "玩家@km/h", "qmax", "战雷比", "差", "滚转", "玩家"))
local rows = {}
for _, w in ipairs(WT) do
  local key, fk = w[1], w[2]
  if pick(key) then
    local D = cfg(key, fk)
    local m = D.m0 + D.fi
    local thr = (D.Ta > D.Tm) and 130 or 100
    local Dm = withThrust(D, MODK)
    local r = { key = key, w = w, D = D, m = m }
    r.vsl = FM.vTop(D, m, thr, 0) * 3.6
    r.valt = FM.vTop(D, m, thr, w[5]) * 3.6
    r.roc, r.rocM = climb(D, m), climb(Dm, m)
    r.tt, r.ttM = turnTime(D, m), turnTime(Dm, m)
    r.geo = math.sqrt((r.roc / w[8]) * (r.rocM / w[9]))
    r.ttRel = math.sqrt((w[10] / r.tt) * (w[11] / r.ttM))   -- 战雷盘旋时间 ÷ 我们的（白板、满改几何平均）：> 1 是我们转得快
    r.qWT = QREF * TTREF / w[10]
    if PLAY then r.play, r.playV, r.playDV = playTurn(D, m) end
    table.insert(rows, r)
  end
end
-- 全队（有战雷数的）盘旋比的中位数
local rel = {}
for _, r in ipairs(rows) do table.insert(rel, r.ttRel) end
table.sort(rel)
local med = (#rel > 0) and rel[math.floor((#rel + 1) / 2)] or 1
for _, r in ipairs(rows) do
  local w, D = r.w, r.D
  print(string.format("%-10s %-14s %6.0f | %5.0f %5.0f %5.0f %5s | %5.0f %5.0f %5.0f %5.0f %5.2f | %5.1f %5.1f %5.1f %5.1f | %10s %4.2f %5.2f %5s | %4d %4d",
    r.key, w[4], r.m, r.vsl, r.valt, w[6], pct(r.valt, w[6]), r.roc, w[8], r.rocM, w[9], r.geo, r.tt, w[10], r.ttM, w[11],
    r.play and string.format("%.1f@%.0f", r.play, r.playV) or "-", D.qmax, r.qWT, pct(D.qmax, r.qWT), D.pmax, math.floor(math.min(D.pmax, FM.ROLL_CMD) + 0.5)))
  local kn = KNOWN[r.key] or {}
  local hi, lo = kn.climb or 1.12, kn.climbLo or 0.88
  check(r.geo >= lo and r.geo <= hi, string.format("%s 爬升（白板 %.0f / 战雷 %.1f、满改 %.0f / %.1f，几何平均 %.2f，要 %.2f～%.2f）", r.key, r.roc, w[8], r.rocM, w[9], r.geo, lo, hi))
  local dt = r.ttRel / med - 1
  local tHi, tLo = 0.12, -0.12
  if kn.turn then if kn.turn > 0 then tHi = kn.turn else tLo = kn.turn end end
  check(dt <= tHi and dt >= tLo, string.format("%s 持续盘旋 %.1f s（战雷 %.1f；比值 %.2f，全队中位数 %.2f，差 %+.0f%%）", r.key, r.tt, w[10], r.ttRel, med, dt * 100))
  check(math.abs(D.qmax / r.qWT - 1) <= 0.06, string.format("%s 玩家拉杆 qmax %.2f（战雷比例 %.3f）", r.key, D.qmax, r.qWT))
  if w[5] <= 1000 then
    local v = (w[5] == 0) and r.vsl or r.valt
    check(math.abs(v / w[6] - 1) <= (kn.speed or 0.08), string.format("%s %d 米极速 %.0f km/h（战雷 %d）", r.key, w[5], v, w[6]))
  end
  if kn.why and PRINTWHY then print("    （已知偏差：" .. kn.why .. "）") end
end
print(string.format("全队持续盘旋：战雷盘旋时间 ÷ 我们的，中位数 %.2f（> 1 是比战雷转得快）", med))
if next(want) == nil then
  print("战雷没有的（只打出来）：")
  for _, e in ipairs(NOWT) do
    local D = cfg(e[1], e[2])
    local m = D.m0 + D.fi
    local thr = (D.Ta > D.Tm) and 130 or 100
    print(string.format("%-10s %6.0f kg | 海平面 %5.0f km/h · 1.1 万米 %5.0f | 爬升 %5.1f m/s | 盘旋 %5.1f s | qmax %.2f | 滚转 %d（玩家 %d）",
      e[1], m, FM.vTop(D, m, thr, 0) * 3.6, FM.vTop(D, m, thr, 11000) * 3.6, climb(D, m), turnTime(D, m), D.qmax, D.pmax, math.floor(math.min(D.pmax, FM.ROLL_CMD) + 0.5)))
  end
end
print(bad == 0 and "全部通过" or ("不对 " .. bad .. " 条"))

-- 撞车、翻车、摔落的数学（模拟器，快：不开服，一两秒）：python3 tools/mock/run.py tools/mock/vehcollide.lua
--   用户「把123做掉」③（坦克互相穿过去、穿过残骸，没有撞击伤害、不会翻车、没有摔落伤害）——ReplicatedStorage/VehCollide.lua：
--   ① 有向盒子 + 分离轴：正面叠多深、推的方向；斜着摆的、侧翻的盒子投到地上多大；分开的算缝
--   ② 挡车（resolve）：正面开向残骸停在刚好碰着、一直不叠进去；斜着蹭上去顺着边滑过去；一开始就叠着的往里不让走、往外能走、
--      站着也会慢慢分开；两个障碍夹着也不叠进去；原地转向转进去的推出来
--   ③ 质量：每一型都有、在 2～80 吨里；主战坦克比步战车重、步战车比轻车重
--   ④ 撞车分速度变化：一样重各一半；重车撞轻车轻车变得多、重车几乎不变；残骸算三倍重
--   ⑤ 伤法的门槛：十来公里 / 时的碰撞不伤；两辆主战坦克三十公里 / 时对撞伤履带不伤人；主战坦克五十公里 / 时撞悍马把车组撞死、
--      自己没事；摔落 7 米 / 秒不伤、9 伤履带、13 伤传动和人、22 摔毁
--   ⑥ 横向稳定角：每一型在 45～65°（TIP_MIN 45°），主战坦克都在 50° 以上，按车宽、重心高估出来不到 45° 的只有头重脚轻的轮式车；
--      歪多少（tiltDeg、tiltAt）、往哪边翻；
--      翻倒的姿态（flipCF：侧躺、车侧贴着地）；落地翻车的门槛
local R = dofile(MOCK_DIR .. "/rbx.lua")
dofile(MOCK_DIR .. "/load.lua")(R, SRC_DIR)
pcall(function() io.stdout:setvbuf("line") end)
local RS = R.services.ReplicatedStorage
local VC = R.require(RS:FindFirstChild("VehCollide"))
local VD = R.require(RS:FindFirstChild("VehDefs"))
local V3, CF, Angles = R.Vector3.new, R.CFrame.new, R.CFrame.Angles
local fails = 0
local function check(ok, what)
  print((ok and "  通过 " or "  不对 ") .. what)
  if not ok then fails = fails + 1 end
  return ok
end
local function near(a, b, tol) return math.abs(a - b) <= (tol or 1e-3) end
local D = { L = 20, W = 10, H = 7, hullH = 4, arch = "tracked" }   -- 一辆 20 × 10 × 7 格的「车」

print("① 有向盒子、分离轴")
do
  local a = VC.boxYaw(0, 0, 0, 0, D)
  local b = VC.boxYaw(0, 0, -18, 0, D)
  local dep, nx, nz = VC.sat(a, b)
  check(near(dep, 2) and near(nx, 0) and near(nz, 1), string.format("前后叠 2 格：深 %.3f，推的方向 (%.2f, %.2f) 朝后", dep, nx, nz))
  local c = VC.boxYaw(0, 0, -23, 0, D)
  check(near(VC.sat(a, c), -3), string.format("分开 3 格：%.3f（负的是缝）", VC.sat(a, c)))
  -- 转了 90° 的车横在前面（它的车宽 10 顺着 z：占 z −17～−7）：a 的车头在 z = −10，叠 3 格
  local e = VC.boxYaw(0, 0, -12, math.rad(90), D)
  check(near(VC.sat(a, e), 3), string.format("横在前面的车：叠 %.3f 格", VC.sat(a, e)))
  -- 侧翻的车（绕车身纵轴转 90°）：投到地上左右的半宽是原来的半高，上下的半高是原来的半宽
  local rolled = VC.box(CF(0, 5, 0) * Angles(0, 0, math.pi / 2), V3(D.W, D.H, D.L))
  check(near(rolled.hr, D.H / 2) and near(rolled.hf, D.L / 2) and near(rolled.y1 - rolled.y0, D.W), string.format("侧翻的车：地上 %.1f × %.1f、高 %.1f",
    rolled.hf * 2, rolled.hr * 2, rolled.y1 - rolled.y0))
  local pitched = VC.box(CF(0, 3.5, 0) * Angles(math.rad(20), 0, 0), V3(D.W, D.H, D.L))
  check(pitched.hf > D.L / 2 and pitched.hf < D.L / 2 + 3, string.format("车头抬 20°：前后半长 %.2f（比 10 稍大，宁可早碰上）", pitched.hf))
  local top = VC.boxYaw(0, 8, 0, 0, D)
  check(VC.yOver(a, top) < VC.Y_TOL, "上下不叠（从车顶上过去）：不算碰")
end

print("② 挡车")
do
  local wreck = { box = VC.boxYaw(0, 0, -40, 0, D), share = 1 }
  -- 正面开过去：每帧往前 0.5 格（30 格 / 秒）
  local x, z, maxDep, firstHit, hitsN = 0, 0, -1, nil, 0
  for i = 1, 120 do
    local nz0 = z - 0.5
    local px, pz, hits = VC.resolve({ x = x, y = 0, z = nz0, yaw = 0 }, { x = x, y = 0, z = z, yaw = 0 }, D, { wreck }, 1 / 60)
    x, z = px, pz
    if #hits > 0 then
      hitsN = hitsN + 1
      firstHit = firstHit or { i = i, fresh = hits[1].fresh }
    end
    local dep = VC.sat(VC.boxYaw(x, 0, z, 0, D), wreck.box)
    if dep > maxDep then maxDep = dep end
  end
  check(maxDep <= 0.001, string.format("正面开向残骸：一直没叠进去（最深 %.4f 格）", maxDep))
  check(near(z, -20 + VC.SKIN, 0.01), string.format("停在刚好碰着的地方（车头离残骸 %.3f 格）", z + 20))
  check(firstHit ~= nil and firstHit.fresh == true, "撞上那一下算「新撞上的」（报撞车、震一下）")
  -- 斜着蹭上去：长长的一堵「车」在右边，车往右前方 20° 斜着走
  local wall = { box = VC.boxYaw(12, 0, -40, 0, { L = 90, W = 10, H = 7 }), share = 1 }
  x, z = 0, 0
  local maxD2 = -1
  local a = math.rad(20)
  for _ = 1, 120 do
    local px, pz = VC.resolve({ x = x + math.sin(a) * 0.5, y = 0, z = z - math.cos(a) * 0.5, yaw = 0 }, { x = x, y = 0, z = z, yaw = 0 }, D, { wall }, 1 / 60)
    x, z = px, pz
    local dep = VC.sat(VC.boxYaw(x, 0, z, 0, D), wall.box)
    if dep > maxD2 then maxD2 = dep end
  end
  check(maxD2 <= 0.001 and near(x, 2 - VC.SKIN, 0.01), string.format("斜着蹭上去：贴着它（横向停在 %.3f）、没叠进去", x))
  check(z < -55, string.format("顺着边滑过去了（往前走了 %.1f 格；不挡的话 %.1f）", -z, 60 * math.cos(a)))
  -- 一开始就叠着：车身右边 5 格叠在别的车里
  local other = { box = VC.boxYaw(5, 0, 0, 0, D), share = 0.5 }
  local px = VC.resolve({ x = 0.5, y = 0, z = 0, yaw = 0 }, { x = 0, y = 0, z = 0, yaw = 0 }, D, { other }, 1 / 60)
  check(px <= 0.001, string.format("叠着的时候往里开不让（x 0 → 想 0.5 → %.3f）", px))
  px = VC.resolve({ x = -0.5, y = 0, z = 0, yaw = 0 }, { x = 0, y = 0, z = 0, yaw = 0 }, D, { other }, 1 / 60)
  check(px <= -0.5, string.format("往外开随便走（x → %.3f）", px))
  x = 0
  local t = 0
  while t < 5 do
    x = VC.resolve({ x = x, y = 0, z = 0, yaw = 0 }, { x = x, y = 0, z = 0, yaw = 0 }, D, { other }, 1 / 30)
    t = t + 1 / 30
    if VC.sat(VC.boxYaw(x, 0, 0, 0, D), other.box) <= VC.SKIN + 1e-6 then break end
  end
  check(t < 2, string.format("站着不动也慢慢分开（叠 5 格、让一半：%.2f 秒分开）", t))
  -- 两辆车并排停着，中间的空当只比车宽多 1 格：对准了直着开过去（一下也不碰）；偏了 0.8 格（车角对着右边那辆的车尾）就顶在它车尾上停住
  local L1 = { box = VC.boxYaw(-10.5, 0, -30, 0, D), share = 1 }
  local R1 = { box = VC.boxYaw(10.5, 0, -30, 0, D), share = 1 }
  local function through(x0)
    local xx, zz, maxD, nHit = x0, 0, -1, 0
    for _ = 1, 150 do
      local nx2, nz2, hits = VC.resolve({ x = xx, y = 0, z = zz - 0.4, yaw = 0 }, { x = xx, y = 0, z = zz, yaw = 0 }, D, { L1, R1 }, 1 / 60)
      xx, zz = nx2, nz2
      nHit = nHit + #hits
      local me = VC.boxYaw(xx, 0, zz, 0, D)
      maxD = math.max(maxD, (VC.sat(me, L1.box)), (VC.sat(me, R1.box)))
    end
    return zz, maxD, nHit
  end
  local z1, m1, h1 = through(0.3)
  check(z1 < -55 and h1 == 0 and m1 < 0, string.format("对准了从两辆车中间的窄缝开过去：一下也没碰（z %.1f）", z1))
  local z2, m2, h2 = through(0.8)
  check(m2 <= 0.001 and z2 < -55 and h2 > 0, string.format("偏了 0.8 格（车角擦着右边那辆的车尾角）：被它拨进空当里过去了（z %.1f）、没叠进去", z2))
  local z3, m3 = through(2.5)
  check(m3 <= 0.001 and near(z3, -10 + VC.SKIN, 0.01), string.format("偏了 2.5 格（车头一截对着它的车尾）：顶住停下（z %.2f）、没叠进去（最深 %.4f）", z3, m3))
  -- 原地转向：车尾转进旁边的车里，推出来
  local side = { box = VC.boxYaw(10.2, 0, 8, 0, D), share = 1 }
  local rx, rz, hits = VC.resolve({ x = 0, y = 0, z = 0, yaw = math.rad(10) }, { x = 0, y = 0, z = 0, yaw = 0 }, D, { side }, 1 / 60)
  check(#hits == 1 and VC.sat(VC.boxYaw(rx, 0, rz, math.rad(10), D), side.box) <= 0.001, string.format("原地转 10°、车角转进旁边的车：推出来 (%.2f, %.2f)", rx, rz))
end

print("③ 质量")
do
  local n, bad = 0, {}
  for id, d in pairs(VD.D) do
    n = n + 1
    local m = d.mass
    if type(m) ~= "number" or m < 2 or m > 80 or VD.MASS[id] == nil or VC.mass(d) ~= m then bad[#bad + 1] = id .. "=" .. tostring(m) end
  end
  check(#bad == 0, string.format("%d 型车都有质量（2～80 吨，登记在 VehDefs.MASS）%s", n, (#bad > 0) and ("：缺 / 不对 " .. table.concat(bad, " ")) or ""))
  local leo, bmp, hum = VD.get("leo2a6").mass, VD.get("bmp2").mass, VD.get("hmmwv").mass
  check(leo > 50 and bmp > 10 and bmp < 20 and hum < 7, string.format("豹 2A6 %.1f 吨 > BMP-2 %.1f > 悍马 %.1f", leo, bmp, hum))
end

print("④ 撞车分速度变化")
do
  local a, b = VC.ramDv(10 * VC.M, 40, 40)
  check(near(a, 5.75, 0.01) and near(b, 5.75, 0.01), string.format("一样重 10 米 / 秒撞上：各变 %.2f、%.2f 米 / 秒（含 0.15 回弹）", a, b))
  local hv, lt = VC.ramDv(10 * VC.M, 60, 7)
  check(lt > 9 and hv < 1.5, string.format("60 吨撞 7 吨：轻的变 %.2f、重的只变 %.2f", lt, hv))
  local me, wr = VC.ramDv(10 * VC.M, 40, 40 * VC.WRECK_K)
  check(me > 8 and wr < 3, string.format("撞残骸（算三倍重）：自己变 %.2f（残骸 %.2f，它不再伤）", me, wr))
end

print("⑤ 伤法的门槛")
do
  local leo, hum = VD.get("leo2a6"), VD.get("hmmwv")
  local function any(p) return p.tr > 0 or p.tx > 0 or p.en > 0 or p.cr > 0 or p.kill end
  local d1 = VC.ramDv(11 / 3.6 * VC.M, leo.mass, leo.mass)
  check(not any(VC.impactPlan("ram", d1)), string.format("两辆豹 2 十一公里 / 时碰一下（Δv %.1f 米 / 秒）：不伤", d1))
  local d2 = VC.ramDv(30 / 3.6 * VC.M, leo.mass, leo.mass)
  local p2 = VC.impactPlan("ram", d2)
  check(p2.tr > 25 and p2.tx == 0 and p2.cr < 5 and not p2.kill, string.format("三十公里 / 时对撞（Δv %.1f）：伤履带 %.0f、传动 %.0f、乘员 %.0f", d2, p2.tr, p2.tx, p2.cr))
  local dl, dh = VC.ramDv(50 / 3.6 * VC.M, hum.mass, leo.mass)
  local pl, ph = VC.impactPlan("ram", dl), VC.impactPlan("ram", dh)
  check(pl.cr * 0.7 >= 55 and pl.tr >= 100 and pl.tx >= 100, string.format("豹 2 五十公里 / 时撞悍马：悍马 Δv %.1f，乘员每人 %.0f（×0.7～1.3：都重伤以上）、履带 / 传动打烂", dl, pl.cr))
  check(not any(ph), string.format("豹 2 自己 Δv %.2f：没事（重车撞轻车伤得少）", dh))
  local _, d3 = VC.ramDv(80 / 3.6 * VC.M, leo.mass, hum.mass)
  check(VC.impactPlan("ram", d3).kill, string.format("悍马八十公里 / 时撞上停着的豹 2：Δv %.1f，悍马整车完", d3))
  check(not any(VC.impactPlan("fall", 7)), "摔落 7 米 / 秒（约 2.2 米高）：不伤")
  local f9 = VC.impactPlan("fall", 9)
  check(f9.tr > 0 and f9.tx == 0 and f9.cr == 0, string.format("9 米 / 秒（约 3.6 米）：只伤履带 / 悬挂 %.0f", f9.tr))
  local f13 = VC.impactPlan("fall", 13)
  check(f13.tr >= 100 and f13.tx > 0 and f13.cr > 0 and f13.en > 0 and not f13.kill, string.format("13 米 / 秒（约 7.5 米）：履带 %.0f、传动 %.0f、发动机 %.0f、乘员 %.0f", f13.tr, f13.tx, f13.en, f13.cr))
  check(VC.impactPlan("fall", 22).kill, "22 米 / 秒（约 21 米）：摔毁")
  check(near(VC.fallMax(40, 0), math.sqrt(2 * VC.GRAV * 40) + 6, 1e-6), string.format("服务器验摔落：从 40 格（14 米）掉下来最快 %.1f 格 / 秒（含余量）", VC.fallMax(40, 0)))
end

print("⑥ 横向稳定角、翻倒")
do
  local bad, floor = {}, {}
  for id, d in pairs(VD.D) do
    local t = VC.tipDeg(d)
    if t < VC.TIP_MIN or t > 65 then bad[#bad + 1] = string.format("%s %.1f", id, t) end
    if d.cat == "tank" and (d.mass or 0) > 30 and t < 50 then bad[#bad + 1] = string.format("主战坦克 %s 只有 %.1f", id, t) end
    if t <= VC.TIP_MIN + 1e-9 then floor[#floor + 1] = id end
  end
  check(#bad == 0, string.format("每一型 %d～65°、主战坦克都 ≥ 50°", VC.TIP_MIN) .. ((#bad > 0) and ("：" .. table.concat(bad, "；")) or ""))
  table.sort(floor)
  local allWheeled = #floor > 0
  for _, id in ipairs(floor) do if VD.get(id).arch ~= "wheeled" then allWheeled = false end end
  check(allWheeled and #floor <= 4, string.format("按车宽、重心高估出来不到 %d° 的只有头重脚轻的轮式车（%s），抬到 %d°", VC.TIP_MIN, table.concat(floor, "、"), VC.TIP_MIN))
  print(string.format("    豹 2A6 %.1f°、M1A2 %.1f°、T-72B3 %.1f°、BMP-2 %.1f°、悍马 %.1f°、BRDM-2 %.1f°、铠甲 %.1f°", VC.tipDeg(VD.get("leo2a6")),
    VC.tipDeg(VD.get("m1a2")), VC.tipDeg(VD.get("t72b3")), VC.tipDeg(VD.get("bmp2")), VC.tipDeg(VD.get("hmmwv")), VC.tipDeg(VD.get("brdm2")), VC.tipDeg(VD.get("pantsir"))))
  check(near(VC.tiltDeg(Angles(0, 0, math.rad(30))), 30, 1e-3), "侧倾 30° 的车身：歪 30°")
  check(VC.tiltDeg(Angles(math.rad(35), 0, 0)) < 1e-3, "只是车头抬 35°：不算歪（不往侧面翻）")
  -- 一块平的斜坡：往 +X 越来越高（30°）
  local k = math.tan(math.rad(30))
  local Plane = { ground = function(x, _) return x * k end }
  local t1, s1 = VC.tiltAt(Plane, D, 0, 0, 0)
  check(near(t1, 30, 0.01) and s1 == -1, string.format("车头朝 −Z 横在 30° 的坡上：歪 %.2f°，往左（低的那边，−X）翻", t1))
  local t2 = VC.tiltAt(Plane, D, 0, 0, math.rad(-90))
  check(t2 < 0.01, string.format("顺着坡往上开：歪 %.3f°", t2))
  local t3, s3 = VC.tiltAt(Plane, D, 0, 0, math.pi)
  check(near(t3, 30, 0.01) and s3 == 1, string.format("掉头横在坡上：歪 %.2f°、往右翻", t3))
  -- 翻倒的姿态：绕右边的车底边转 90°——车底朝左、车顶朝右，车的右侧贴在地上
  local base = CF(0, 0, 0)
  local f = VC.flipCF(base, D, 1, math.pi / 2)
  local root = f * CF(0, D.H / 2, 0)
  local bx = VC.box(root, V3(D.W, D.H, D.L))
  check(math.abs(f.UpVector.Y) < 1e-6 and near(f.RightVector.Y, -1, 1e-6), "侧躺：车顶朝水平、右侧朝下")
  check(near(bx.y0, 0, 1e-6) and near(bx.y1, D.W, 1e-6), string.format("贴着地（盒子最低 %.3f、最高 %.3f = 车宽）", bx.y0, bx.y1))
  check(near(root.Position.X, D.W / 2 + D.H / 2, 1e-6), string.format("倒在右边（中心挪到 x = %.2f）", root.Position.X))
  local f0 = VC.flipCF(base, D, -1, 0)
  check((f0.Position - base.Position).Magnitude < 1e-9, "转 0°：还是原来的样子")
  local leo = VD.get("leo2a6")
  check(not VC.landTip(leo, 30, 6) and VC.landTip(leo, VC.tipDeg(leo) - 3, 12) and VC.landTip(leo, VC.tipDeg(leo) + 1, 0),
    "落地翻车：侧倾差 30° 不翻；差到稳定角就翻；砸得狠差少一点也翻")
end

print(fails == 0 and "全部通过" or ("不对 " .. fails .. " 处"))
TEST_CODE = (fails == 0) and 0 or 1

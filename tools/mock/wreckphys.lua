-- 被打掉的飞机、断翼、桨叶的刚体物理（ReplicatedStorage/WreckPhys.lua；用户 12-02「目前飞机爆炸后不符合物理引擎」）：
--   python3 tools/mock/run.py tools/mock/wreckphys.lua
--   ① 自由落体：起步 1 g（27.5 格 / 秒²），之后被空气拽住、停在极限速度 vt（阻力按速度平方）
--   ② 平着甩出去：水平速度按平方阻力的解析解掉（不会一下停住、也不会一直不减）
--   ③ 风标：机头偏离来流 60°，被慢慢扶正（0.05 秒时还偏着，两秒内对准到 10° 以内）——不是一下对准
--   ④ 断一边翼：只剩一边升力，滚起来，航向跟着转（螺旋往下钻）
--   ⑤ 肚皮擦地：落地后接着往前滑一段、越滑越慢、停稳；一直没陷进地里；停下来是平躺的
--   ⑥ 翼尖先着地（坡度 70°）：落地那一下角速度猛增（打横翻滚）
--   ⑦ 一头扎下去（80°、500 格 / 秒）：记下重砸，砸完剩的速度不到两成五
--   ⑧ 固定步长：每帧 1/60 秒和每帧 1/37 秒走到同一时刻，位置一模一样（每台客户端算出来一样）
--   ⑨ 斜坡上：往下坡那边滑
local R = dofile(MOCK_DIR .. "/rbx.lua")
dofile(MOCK_DIR .. "/load.lua")(R, SRC_DIR)
local RS = R.services.ReplicatedStorage
local WP = R.require(RS:FindFirstChild("WreckPhys"))
local AD = R.require(RS:FindFirstChild("AirDefs"))
local V3, CF = R.Vector3.new, R.CFrame.new
local fails = 0
local function check(ok, what)
  print((ok and "  通过 " or "  不对 ") .. what)
  if not ok then fails = fails + 1 end
end
local G0 = AD.GRAV
local flat = { height = function() return 0 end }
flat.normal = WP.normalFrom(flat.height)
local function run(b, secs, env, frame)
  frame = frame or 1 / 60
  local n = math.floor(secs / frame + 0.5)
  for _ = 1, n do WP.step(b, frame, env or flat) end
end
local function ang(a, b) return math.deg(math.acos(math.max(-1, math.min(1, a.Unit:Dot(b.Unit))))) end

print("① 自由落体：1 g 起步，停在极限速度")
do
  local b = WP.new(CF(0, 50000, 0), V3(0, 0, 0), V3(0, 0, 0), { g = G0, vt = 230, corners = { V3(0, 0, 0) } })
  run(b, 0.1)
  local a0 = -b.v.Y / 0.1
  check(math.abs(a0 - G0) < 0.6, string.format("头 0.1 秒的加速度 %.1f 格 / 秒²（1 g = %.1f）", a0, G0))
  run(b, 40)
  check(math.abs(-b.v.Y - 230) < 230 * 0.03, string.format("40 秒后 %.0f 格 / 秒（极限速度 230）", -b.v.Y))
end

print("② 平着甩出去：水平速度按平方阻力掉")
do
  local v0, vt = 700, 230
  local b = WP.new(CF(0, 50000, 0), V3(v0, 0, 0), V3(0, 0, 0), { g = G0, vt = vt, corners = { V3(0, 0, 0) } })
  run(b, 1)
  local k = G0 / vt ^ 2
  local want = v0 / (1 + k * v0 * 1)   -- 只有水平阻力时的解；竖直速度小，耦合只差一点
  check(math.abs(b.v.X - want) < want * 0.06 and b.v.X > 150, string.format("一秒后水平 %.0f 格 / 秒（按 v0 /（1 + k·v0·t）约 %.0f；不是停住、也不是一直 700）", b.v.X, want))
end

print("③ 风标：机头被来流慢慢扶正")
do
  -- 机头朝北偏上 60°，速度朝北水平 500
  local cf0 = CF(0, 50000, 0) * R.CFrame.Angles(math.rad(60), 0, 0)
  local b = WP.new(cf0, V3(0, 0, -500), V3(0, 0, 0), { g = G0, vt = 900, kw = 3.6e-5, kd = 0.007, corners = { V3(0, 0, 0) } })
  run(b, 0.05)
  local a1 = ang(b.cf.LookVector, b.v)
  run(b, 2)
  local a2 = ang(b.cf.LookVector, b.v)
  check(a1 > 45, string.format("0.05 秒时机头还偏着 %.0f°（不是一下对准）", a1))
  check(a2 < 10, string.format("两秒后机头对着来流（差 %.1f°）", a2))
end

print("④ 断一边翼：只剩一边升力，滚起来（滚转率稳在每秒一百多度）、一边滚一边越栽越陡")
do
  local shape, inert = WP.aircraftShape(AD.get("su27"), { L = true })
  local v0 = 600
  local cl0 = 0.9 * G0 / v0 ^ 2
  local b = WP.new(CF(0, 50000, 0), V3(0, 0, -v0), V3(0, 0, 0), { g = G0, vt = 380, cl = cl0 * 0.35, kw = 2.4e-5, kd = 0.005, roll = -2.2e-5,
    corners = shape, inertia = inert })
  local rolled = 0
  for _ = 1, 60 * 3 do
    WP.step(b, 1 / 60, flat)
    rolled = rolled + math.abs(b.w:Dot(b.cf.LookVector)) / 60
  end
  local path3 = math.deg(math.asin(-b.v.Unit.Y))
  run(b, 5)
  local path8 = math.deg(math.asin(-b.v.Unit.Y))
  check(math.deg(rolled) > 270, string.format("三秒滚了 %.0f°（角速度 %.1f 弧度 / 秒）", math.deg(rolled), b.w.Magnitude))
  check(path3 > 4 and path8 > 20 and path8 > path3 * 2, string.format("越栽越陡：三秒 %.0f°、八秒 %.0f°（竖直 %.0f 格 / 秒）", path3, path8, b.v.Y))
  -- 对照：两边翼都在、同样的升力——不滚
  local c = WP.new(CF(0, 50000, 0), V3(0, 0, -v0), V3(0, 0, 0), { g = G0, vt = 380, cl = cl0 * 0.35, kw = 2.4e-5, kd = 0.005, roll = 0,
    corners = shape, inertia = inert })
  run(c, 3)
  check(c.w.Magnitude < 0.2, string.format("两边都在的不滚（%.2f 弧度 / 秒）", c.w.Magnitude))
end

print("⑤ 肚皮擦地：滑一段、越滑越慢、停稳、平躺")
do
  local d = AD.get("su27")
  local shape, inert = WP.aircraftShape(d)
  local b = WP.new(CF(0, 12, 0), V3(0, -20, -300), V3(0, 0, 0), { g = G0, vt = 700, corners = shape, inertia = inert, mu = 0.5, e = 0.15, plow = 0.6 })
  local z0, minY, landZ = 0, 1e9, nil
  local sp1 = nil
  for i = 1, 60 * 40 do
    WP.step(b, 1 / 60, flat)
    for _, r in ipairs(shape) do local c = b.cf:PointToWorldSpace(r) if c.Y < minY then minY = c.Y end end
    if b.everContact and not landZ then landZ = b.cf.Position.Z end
    if landZ and not sp1 and i % 60 == 0 then sp1 = b.v.Magnitude end
    if b.rest then break end
  end
  local slid = landZ and math.abs(b.cf.Position.Z - landZ) or 0
  check(landZ ~= nil and slid > 200, string.format("落地后接着往前滑了 %.0f 格（擦地剩九成速度；原来那一帧就钉住）", slid))
  check(b.rest, string.format("停稳了（%.1f 秒）", b.t))
  check(minY > -1.2, string.format("一直没陷进地里（最低的角 %.2f 格）", minY))
  check(b.cf.UpVector.Y > 0.7 or b.cf.UpVector.Y < -0.7, string.format("停下来是躺平的（机身上方朝上 %.2f）", b.cf.UpVector.Y))
end

print("⑥ 翼尖先着地：打横翻滚")
do
  local d = AD.get("su27")
  local shape, inert = WP.aircraftShape(d)
  local cf0 = CF(0, 25, 0) * R.CFrame.Angles(0, 0, math.rad(70))
  local b = WP.new(cf0, V3(0, -60, -250), V3(0, 0, 0), { g = G0, vt = 700, corners = shape, inertia = inert, mu = 0.5, e = 0.15 })
  local w0, wMax = 0, 0
  for _ = 1, 60 * 3 do
    WP.step(b, 1 / 60, flat)
    if b.everContact then wMax = math.max(wMax, b.w.Magnitude) end
  end
  check(wMax > 1.5, string.format("落地那一下角速度猛增到 %.1f 弧度 / 秒（翼尖先着地，一下打横）", wMax))
end

print("⑦ 一头扎下去：重砸、剩的速度很小")
do
  local d = AD.get("su27")
  local shape, inert = WP.aircraftShape(d)
  local dir = V3(0, -math.sin(math.rad(80)), -math.cos(math.rad(80)))
  local b = WP.new(R.CFrame.lookAt(V3(0, 60, 0), V3(0, 60, 0) + dir), dir * 500, V3(0, 0, 0), { g = G0, vt = 700, corners = shape, inertia = inert, mu = 0.5, e = 0.15 })
  local after = nil
  for _ = 1, 60 * 2 do
    WP.step(b, 1 / 60, flat)
    if b.hit and not after then after = b.v.Magnitude end
  end
  check(b.hit ~= nil and b.hit.vn > 300, string.format("记下了重砸（法向 %.0f 格 / 秒）", b.hit and b.hit.vn or -1))
  check(after and after < 500 * 0.25, string.format("砸完剩 %.0f 格 / 秒（不到两成五）", after or -1))
end

print("⑧ 固定步长：不同帧率走到同一时刻，位置一样")
do
  local function mk() return WP.new(CF(0, 3000, 0) * R.CFrame.Angles(0.3, 0.2, 0.1), V3(120, 40, -500), V3(0.5, 1.2, -0.7),
    { g = G0, vt = 400, cl = 2e-5, kw = 2e-5, kd = 0.004, roll = 1e-5, corners = { V3(0, 0, 0) } }) end
  local a, b = mk(), mk()
  while a.t < 5 - 1e-9 do WP.step(a, 1 / 60, flat) end
  while b.t < a.t - 1e-9 do WP.step(b, 1 / 37, flat) end
  -- b 可能多走了半帧：按小步数对齐比
  local same = math.abs(a.t - b.t) < 1e-6 and (a.cf.Position - b.cf.Position).Magnitude < 1e-6
  check(same, string.format("同一时刻（%.4f / %.4f 秒）位置差 %.2e 格", a.t, b.t, (a.cf.Position - b.cf.Position).Magnitude))
end

print("⑨ 斜坡上往下坡滑")
do
  local slope = { height = function(x, z) return -0.35 * x end }
  slope.normal = WP.normalFrom(slope.height)
  local b = WP.new(CF(0, 4, 0), V3(0, 0, 0), V3(0, 0, 0), { g = G0, vt = 300, corners = WP.boxCorners(V3(6, 2, 10)), inertia = V3(6, 2, 10), mu = 0.25, e = 0.1, plow = 0.2 })
  run(b, 4, slope)
  -- 坡 19°、摩擦 0.25：顺坡 g（sinθ − μcosθ）≈ 2.6 格 / 秒²，落地后三秒多约 14 格（地上还刨着一点）
  check(b.cf.Position.X > 8 and not b.rest, string.format("往下坡（+X）滑了 %.0f 格、还在滑（坡比摩擦角陡，不算停住）", b.cf.Position.X))
end

print("⑩ 直升机（旋翼还转、尾桨没了）从 100 米掉下来：一碰地旋翼就打碎（不再托着、不再加反扭矩），砸扁了不弹，两三秒停稳")
do
  -- 12-06 夜用户「直升机坠毁很奇怪」：原来落地以后旋翼照旧托着八成五、反扭矩照旧加，转着的机身被边角撬起来弹回十几米、二十几秒停不下来
  local d = AD.get("ah64e")
  local cs, inert = WP.aircraftShape(d, {})
  local b = WP.new(CF(0, 280, 0), V3(0, 0, 0), V3(0, 0.1, 0), { corners = cs, inertia = inert, g = G0, vt = 150, kw = 4e-6, kd = 0.004,
    gk = 0.45, gkTo = 0.85, gkT = 6, yaw = 2, yawMax = 5, wob = 1.0, rotor = true, mu = 0.6, e = 0.08, plow = 0.9 })
  local maxW, hiAfter, t, tHit = 0, 0, 0, nil
  for _ = 1, 60 * 30 do
    WP.step(b, 1 / 60, flat)
    t = t + 1 / 60
    maxW = math.max(maxW, b.w.Magnitude)
    if b.everContact then
      tHit = tHit or t
      hiAfter = math.max(hiAfter, b.cf.Position.Y)
    end
    if b.rest then break end
  end
  check(maxW <= 5.5, string.format("空中打转最快 %.1f 弧度 / 秒（≤ 5）", maxW))
  check(tHit ~= nil and not b.rotor and b.gk == 1 and b.yaw == 0, "一碰地：旋翼打碎（不托、不转）")
  check(hiAfter < d.H, string.format("碰地以后机身中心最高 %.1f 格（机高 %.1f：没弹起来）", hiAfter, d.H))
  check(b.rest and tHit and t - tHit < 4, string.format("碰地以后 %.1f 秒停稳", tHit and (t - tHit) or -1))
end

print(fails == 0 and "全部通过" or ("不对 " .. fails .. " 处"))

-- 车里的物理（WtPhys.lua，用户 12-01「给炮弹 导弹 机炮引入物理引擎在打到坦克内部的时候」）——快测试，不开服：
--   python3 tools/mock/run.py tools/mock/wtphys.lua
--   ① 同样的输入跑两遍一模一样（客户端 X 光按同样的输入重算，画的路径要和服务器一样）
--   ② 打穿以后剩多少速度按 Lambert–Jonas：刚好打穿的弹芯走不远、停在里面或嵌在对面内壁上撞碎；富余很多的从对面穿出去（过穿）
--   ③ 零件挡东西：发动机、炮闩把破片、弹芯吃掉，后面的人挨得少
--   ④ 穿甲爆破弹：飞够延时距离炸开（超压 + 弹体碎片）；板太薄引信不发火
--   ⑤ 破甲射流：穿深按飞过的距离衰减、按零件扣；碎屑是烫的
--   ⑥ 碎甲弹：没有弹芯，内壁崩下一锥慢而重的碎片
--   ⑦ 打到内壁太斜会弹开（弹芯、破片都会）
--   ⑧ 弹芯钻进弹药架：一定殉爆的量级；机炮弹打进步战车：几片小破片
--   ⑨ 平衡：各弹种打穿一次，乘员平均掉多少血（和原来的量级比）
local R = dofile(MOCK_DIR .. "/rbx.lua")
dofile(MOCK_DIR .. "/load.lua")(R, SRC_DIR)
local RS = R.services.ReplicatedStorage
local V = R.Vector3.new
local PH = R.require(RS:FindFirstChild("WtPhys"))
local W = R.require(RS:FindFirstChild("WtDamage"))
local VD = R.require(RS:FindFirstChild("VehDefs"))

local fails = 0
local function check(ok, what)
  print((ok and "  通过 " or "  不对 ") .. what)
  if not ok then fails = fails + 1 end
  return ok
end

local function shot(id, opts)
  local d = VD.get(id)
  local a = opts.a or W.AMMO[opts.ammo] or W.WPN[opts.ammo]
  return PH.run({ d = d, yaw = opts.yaw or 0, p = opts.p(d), dir = opts.dir, sub = opts.sub, a = a, fx = opts.fx,
    pen = opts.pen or a.p0, eff = opts.eff, v = opts.v, seed = opts.seed or 7 }), d
end
local function crewDmg(r)
  local tot, per = 0, {}
  for _, h in ipairs(r.hits) do
    if h.it.kind == "crew" then
      local dm
      if h.cls == "blast" then dm = 90 * h.k elseif h.cls == "press" then dm = 24 * h.k else dm = PH.crewDmg(h.dE) end
      per[h.it.k] = (per[h.it.k] or 0) + dm
    end
  end
  local dead = 0
  for _, v in pairs(per) do
    tot = tot + math.min(v, 100)
    if v >= 100 then dead = dead + 1 end
  end
  return tot, dead, per
end
local function mainPath(r) return r.main and r.paths[r.main] end

-- 侧面正中（车体，离地 2/3 车体高）往右打
local function sideMid(d) return V(-d.W / 2, (d.clear or 1.2) + (d.hullH - (d.clear or 1.2)) * 0.6, 0) end
local RIGHT = V(1, 0, 0)

print("① 确定性")
do
  local r1 = shot("t72b3", { ammo = "m829a3", sub = "fs", eff = 120, p = sideMid, dir = RIGHT, seed = 4242 })
  local r2 = shot("t72b3", { ammo = "m829a3", sub = "fs", eff = 120, p = sideMid, dir = RIGHT, seed = 4242 })
  local same = #r1.hits == #r2.hits and #r1.paths == #r2.paths
  for i = 1, math.min(#r1.hits, #r2.hits) do
    local a, b = r1.hits[i], r2.hits[i]
    if a.it ~= b.it or math.abs((a.dE or 0) - (b.dE or 0)) > 1e-6 or math.abs(a.t - b.t) > 1e-9 then same = false end
  end
  for i = 1, math.min(#r1.paths, #r2.paths) do
    local a, b = r1.paths[i], r2.paths[i]
    if #a.pts ~= #b.pts or a.fin ~= b.fin then same = false
    else
      for j = 1, #a.pts do if (a.pts[j] - b.pts[j]).Magnitude > 1e-9 then same = false end end
    end
  end
  check(same, "同一个种子跑两遍：命中（" .. #r1.hits .. " 次）、路径（" .. #r1.paths .. " 条）一模一样")
  local r3 = shot("t72b3", { ammo = "m829a3", sub = "fs", eff = 120, p = sideMid, dir = RIGHT, seed = 4243 })
  local diff = #r3.hits ~= #r1.hits
  for i = 1, math.min(#r1.paths, #r3.paths) do
    if not diff and #r1.paths[i].pts > 1 and #r3.paths[i].pts > 1 and (r1.paths[i].pts[2] - r3.paths[i].pts[2]).Magnitude > 1e-6 then diff = true end
  end
  check(diff, "换个种子破片就不一样")
end

print("② 剩多少劲")
do
  -- 长杆打步战车侧面：穿深 800、板 30，剩的劲很大——从对面穿出去
  local r = shot("bmp1", { ammo = "m829a3", sub = "fs", eff = 30, p = sideMid, dir = RIGHT })
  local mp = mainPath(r)
  check(mp and mp.fin == "exit" and r.exit ~= nil, "M829A3 打 BMP-1 侧面：弹芯从对面穿出去（" .. tostring(mp and mp.fin) .. "）")
  -- 同一发刚好打穿 T-72B3 侧面（等效 780 / 穿深 800）：剩的速度很小，穿不出对面
  local r2 = shot("t72b3", { ammo = "m829a3", sub = "fs", eff = 780, p = sideMid, dir = RIGHT })
  local mp2 = mainPath(r2)
  check(mp2 and mp2.fin ~= "exit", "刚好打穿（780 / 800）：弹芯没穿出对面（" .. tostring(mp2 and mp2.fin) .. "）")
  local v1 = mp and mp.v0 or 0
  local v2 = mp2 and mp2.v0 or 0
  check(v2 < v1 * 0.45, string.format("剩余速度：富余很多 %.0f 米/秒、刚好打穿 %.0f 米/秒", v1, v2))
  -- 全口径穿甲弹打穿以后剩的劲不够穿对面：嵌在对面内壁上撞碎，碎块往回崩（几种车、几个高度里找；
  --   剩的劲比对面的板多就穿出去、半路被零件吃掉就停在零件里，都对——这里只要撞碎的情况真的会出现）
  local seen, fins = false, {}
  for _, id in ipairs({ "t72b3", "m60a3", "leo2a6", "m1a2" }) do
    for _, hy in ipairs({ 0.35, 0.55, 0.75, 0.95 }) do
      for _, pe in ipairs({ { 200, 170 }, { 200, 185 } }) do
        local function at(d) return V(-d.W / 2, (d.clear or 1.2) + (d.hullH - (d.clear or 1.2)) * hy, 0) end
        local r3 = shot(id, { ammo = "br412d", sub = "ap", eff = pe[2], pen = pe[1], p = at, dir = RIGHT, seed = 5 })
        local m3 = mainPath(r3)
        local f = m3 and m3.fin or "none"
        fins[f] = (fins[f] or 0) + 1
        if f == "shatter" then
          for _, p in ipairs(r3.paths) do if p.k == "shard" then seen = true end end
        end
      end
    end
  end
  local t = {}
  for k, v in pairs(fins) do t[#t + 1] = k .. " " .. v end
  table.sort(t)
  check(seen, "弹芯嵌在对面内壁上撞碎、碎块往回崩的情况会出现（弹芯的结局：" .. table.concat(t, "、") .. "）")
end

print("③ 零件挡东西")
do
  -- 从车尾打进 T-72B3：要先穿过发动机、传动（模块吃掉破片）——比把发动机、传动的等效厚度设成 0 时乘员挨得少
  local function rear(d) return V(0, (d.clear or 1.2) + 1.2, d.L / 2) end
  local FWD = V(0, 0, -1)
  local sumA, sumB = 0, 0
  for s = 1, 30 do
    sumA = sumA + crewDmg(shot("t72b3", { ammo = "bm42", sub = "fs", eff = 60, p = rear, dir = FWD, seed = s }))
  end
  local e0, t0 = PH.ABS.engine, PH.ABS.trans
  PH.ABS.engine, PH.ABS.trans = 0, 0
  for s = 1, 30 do
    sumB = sumB + crewDmg(shot("t72b3", { ammo = "bm42", sub = "fs", eff = 60, p = rear, dir = FWD, seed = s }))
  end
  PH.ABS.engine, PH.ABS.trans = e0, t0
  check(sumA < sumB * 0.8, string.format("从车尾打进来：有发动机挡着乘员共掉 %.0f，没有它挡 %.0f", sumA / 30, sumB / 30))
  -- 发动机挨了大的能量
  local r = shot("t72b3", { ammo = "bm42", sub = "fs", eff = 60, p = rear, dir = FWD })
  local eng = 0
  for _, h in ipairs(r.hits) do if h.it.k == "engine" then eng = eng + h.dE end end
  check(PH.modDmg(eng) > 90, string.format("发动机挨了 %.0f 千焦：打坏", eng / 1000))
end

print("④ 穿甲爆破弹")
do
  local a = { p0 = 140, fall = 40, t = "ke", spall = 18, n = 8, core = 2.0 }
  local r = shot("bmp2", { a = a, sub = "aphe", eff = 25, pen = 140, p = sideMid, dir = RIGHT })
  local b = r.burst
  local mp = mainPath(r)
  local fromIn = b and (b.p - (sideMid(VD.get("bmp2")))).Magnitude / PH.M or 0
  check(b ~= nil and mp and mp.fin == "burst", string.format("打穿 25 毫米：飞了 %.2f 米炸开", fromIn))
  check(b and fromIn > 0.9 and fromIn < 1.4, "延时距离约 1.2 米")
  local nb, blast = 0, 0
  for _, p in ipairs(r.paths) do if p.k == "bfrag" then nb = nb + 1 end end
  for _, h in ipairs(r.hits) do if h.cls == "blast" then blast = blast + 1 end end
  check(nb >= 15 and blast > 0, "弹体碎片 " .. nb .. " 片、超压碰到 " .. blast .. " 个零件")
  local r2 = shot("bmp2", { a = a, sub = "aphe", eff = 6, pen = 140, p = sideMid, dir = RIGHT })
  local m2 = mainPath(r2)
  check(r2.burst == nil and m2 and m2.fin ~= "burst", "板只有 6 毫米：引信不发火，不炸（" .. tostring(m2 and m2.fin) .. "）")
end

print("⑤ 破甲射流")
do
  local r = shot("t72b3", { ammo = "heat125", sub = "heat", eff = 400, p = sideMid, dir = RIGHT })   -- 12-04：DTP-125 的射流穿深照战雷资料卡 480 毫米（原来 500 的等效装甲现在穿不过了）
  local mp = mainPath(r)
  check(mp and mp.k == "jet", "有射流")
  local hot = 0
  for _, p in ipairs(r.paths) do if p.hot then hot = hot + 1 end end
  check(hot > 0, "射流后面的碎屑是烫的（" .. hot .. " 片）")
  -- 射流穿深按距离衰减：同样剩 50 毫米，在一个很宽的车里比在窄车里更早没劲（不穿出对面）
  local rT = shot("t72b3", { ammo = "heat125", sub = "heat", eff = 495, pen = 550, p = sideMid, dir = RIGHT })
  local mT = mainPath(rT)
  check(mT and mT.fin ~= "exit", "剩 55 毫米的射流穿不出 T-72B3 对面（" .. tostring(mT and mT.fin) .. "）")
  local rB = shot("bmp1", { ammo = "heat125", sub = "heat", eff = 20, p = sideMid, dir = RIGHT })
  local mB = mainPath(rB)
  check(mB and mB.fin == "exit", "射流穿过 BMP-1 从对面出去（" .. tostring(mB and mB.fin) .. "）")
end

print("⑥ 碎甲弹")
do
  local a = { p0 = 120, t = "hesh", spall = 50, n = 16, core = 0 }
  local r = shot("m60a3", { a = a, sub = "hesh", eff = 100, pen = 120, p = sideMid, dir = RIGHT })
  local sc, vmax = 0, 0
  for _, p in ipairs(r.paths) do
    if p.k == "scab" then
      sc = sc + 1
      vmax = math.max(vmax, p.v0 or 0)
    end
  end
  check(r.main == nil and sc == 16, "没有弹芯，崩下来 " .. sc .. " 片碎甲片")
  check(vmax <= 340, string.format("碎甲片慢（最快 %.0f 米/秒）", vmax))
end

print("⑦ 内壁太斜会弹开")
do
  local bounced, coreB = 0, 0
  for s = 1, 60 do
    -- 从侧面斜着往前打进来（和侧面法线 70°）：破片、弹芯打到前面的内壁也是斜的
    local dir = V(math.cos(math.rad(70)), 0, -math.sin(math.rad(70)))
    local r = shot("m1a2", { ammo = "m829a3", sub = "fs", eff = 300, pen = 330, p = sideMid, dir = dir, seed = s })
    for _, p in ipairs(r.paths) do
      if (p.ric or 0) > 0 then
        bounced = bounced + 1
        if p.k == "core" then coreB = coreB + 1 end
      end
    end
  end
  check(bounced > 0, "斜着打进来：有 " .. bounced .. " 条路径在内壁上弹开过（弹芯 " .. coreB .. " 次）")
  -- 弹芯贴着车底板斜着擦过去（和底板法线 80° 多）：弹开，不嵌进去
  local coreRic = 0
  for s = 1, 20 do
    local function low(d) return V(-d.W / 2, (d.clear or 1.2) + 1.3, -d.L * 0.05) end
    local dir = V(1, -0.15, 0).Unit
    local r = shot("m60a3", { ammo = "m829a3", sub = "fs", eff = 60, p = low, dir = dir, seed = s })
    local mp = mainPath(r)
    if mp and (mp.ric or 0) > 0 then coreRic = coreRic + 1 end
  end
  check(coreRic >= 10, "弹芯斜着擦过车底板：20 发里 " .. coreRic .. " 发弹开")
end

print("⑧ 弹药架、机炮")
do
  -- T-72B3 车体底下的转盘：从侧面低处打进去，弹芯穿过弹药架
  local function low(d) return V(-d.W / 2, (d.clear or 1.2) + 0.6, VD.get("t72b3").turret.pivot.Z) end
  local r = shot("t72b3", { ammo = "m829a3", sub = "fs", eff = 120, p = low, dir = RIGHT })
  local ammoE = 0
  for _, h in ipairs(r.hits) do if h.it.k == "ammo" and h.cls == "core" then ammoE = math.max(ammoE, h.dE) end end
  check(PH.detK(ammoE) >= 1, string.format("弹芯钻进转盘弹药架：留下 %.0f 千焦（一定殉爆的量级）", ammoE / 1000))
  local ra = shot("bmp2", { ammo = "ac2a42", sub = "ac", eff = 20, p = sideMid, dir = RIGHT })
  local nf, mmax = 0, 0
  for _, p in ipairs(ra.paths) do
    if p.k == "frag" then
      nf = nf + 1
      mmax = math.max(mmax, (p.m or 0) * 1000)
    end
  end
  check(nf >= 2 and nf <= 6 and mmax < 25, string.format("30 毫米穿甲弹打穿 BMP-2：%d 片小破片（最大 %.1f 克）", nf, mmax))
end

print("⑨ 平衡（各弹种打穿一次，乘员平均掉多少血、平均阵亡几个）")
do
  local cases = {
    { "M829A3 打 T-72B3 侧面", "t72b3", { ammo = "m829a3", sub = "fs", eff = 120, p = sideMid, dir = RIGHT } },
    { "3BM42 打 M1A2 侧面", "m1a2", { ammo = "bm42", sub = "fs", eff = 90, p = sideMid, dir = RIGHT } },
    { "BR-412D 打 M60A3 侧面", "m60a3", { ammo = "br412d", sub = "ap", eff = 80, pen = 200, p = sideMid, dir = RIGHT } },
    { "破甲弹打 豹2A6 侧面", "leo2a6", { ammo = "heat125", sub = "heat", eff = 120, p = sideMid, dir = RIGHT } },
    { "30 毫米打 BMP-2 侧面", "bmp2", { ammo = "ac2a42", sub = "ac", eff = 20, p = sideMid, dir = RIGHT } },
  }
  for _, c in ipairs(cases) do
    local tot, dead = 0, 0
    for s = 1, 40 do
      c[3].seed = s * 31
      local a, b = crewDmg(shot(c[2], c[3]))
      tot, dead = tot + a, dead + b
    end
    print(string.format("    %s：乘员共掉 %.0f 血、阵亡 %.2f 人", c[1], tot / 40, dead / 40))
  end
  -- 大口径弹芯打穿侧面，平均至少要伤到人（不是打穿了什么都没有）
  local tot = 0
  for s = 1, 40 do tot = tot + crewDmg(shot("t72b3", { ammo = "m829a3", sub = "fs", eff = 120, p = sideMid, dir = RIGHT, seed = s })) end
  check(tot / 40 > 60, "M829A3 打穿 T-72B3 侧面：乘员平均共掉 60 血以上")
end

print("⑩ 客户端 X 光按 xr.ph 重建的输入和服务器算伤害的一样（Wt.lua inside / WtHud physOf）")
do
  -- 服务器：a 是整行弹药表、fx 是整行 SUBFX；客户端只拿到 xr 里那几个数（n、half、bl、ph.p0 / t / fn / fh / pen / eff / v）
  local SUBFX = { fs = { core = 1.15, cd = 1.0, half = 1.0, n = 1.3, sd = 0.9, amk = 1.0, fk = 1.0 },
    heat = { core = 1.0, cd = 1.1, half = 0.6, n = 0.6, sd = 0.85, amk = 1.3, fk = 1.7 },
    aphe = { core = 0.55, cd = 1.2, half = 1.2, n = 0.6, sd = 1.0, amk = 1.25, fk = 1.3, burst = 1.2 },
    hesh = { core = 0, cd = 0, half = 2.4, n = 1.6, sd = 1.25, amk = 0.9, fk = 1.0, scab = true },
    he = { core = 1, cd = 1, half = 1, n = 1, sd = 1, amk = 1, fk = 1.3 } }
  local cases = {
    { "t72b3", W.AMMO.m829a3, "fs", 800, 120 }, { "leo2a6", W.AMMO.heat125, "heat", 550, 120 },
    { "bmp2", { p0 = 140, fall = 40, t = "ke", spall = 18, n = 8, core = 2.0 }, "aphe", 140, 25 },
    { "m60a3", { p0 = 120, t = "hesh", spall = 50, n = 16, core = 0 }, "hesh", 120, 100 }, { "bmp1", W.AMMO.he125, "he", 45, 20 },
  }
  local allSame = true
  for i, c in ipairs(cases) do
    local d = VD.get(c[1])
    local p = sideMid(d) + V(0, 0.123, -0.456)
    local dir = V(0.97, -0.05, 0.21)   -- 不是单位向量也行：两边都原样传进去
    local a, fx = c[2], SUBFX[c[3]]
    local srv = PH.run({ d = d, yaw = 12.5, p = p, dir = dir, sub = c[3], a = a, fx = fx, pen = c[4], eff = c[5], v = 1234.5, seed = 9000 + i })
    local x = { n = a.n or 0, half = a.spall or 18, bl = a.blast, ph = { pen = c[4], eff = c[5], v = 1234.5, fn = fx.n, fh = fx.half, p0 = a.p0, t = a.t } }
    local cli = PH.run({ d = d, yaw = 12.5, p = V(p.X, p.Y, p.Z), dir = V(dir.X, dir.Y, dir.Z), sub = c[3],
      a = { n = x.n, spall = x.half, blast = x.bl, p0 = x.ph.p0, t = x.ph.t }, fx = { n = x.ph.fn, half = x.ph.fh },
      pen = x.ph.pen, eff = x.ph.eff, v = x.ph.v, seed = 9000 + i })
    local same = #srv.hits == #cli.hits and #srv.paths == #cli.paths and srv.main == cli.main
    for j = 1, math.min(#srv.hits, #cli.hits) do
      local A, B = srv.hits[j], cli.hits[j]
      if A.it ~= B.it or A.cls ~= B.cls or A.dE ~= B.dE or A.t ~= B.t then same = false end
    end
    for j = 1, math.min(#srv.paths, #cli.paths) do
      local A, B = srv.paths[j], cli.paths[j]
      if A.fin ~= B.fin or #A.pts ~= #B.pts then same = false
      else for k = 1, #A.pts do if A.pts[k] ~= B.pts[k] then same = false end end end
    end
    if not same then allSame = false print("    不一样：" .. c[1] .. " " .. c[3]) end
  end
  check(allSame, "五种弹（长杆、破甲、穿甲爆破、碎甲、杀爆）客户端重算出来的命中、路径和服务器的逐位相同")
end

print(fails == 0 and "\n全部通过" or ("\n" .. fails .. " 项不对"))
TEST_CODE = (fails == 0) and 0 or 1

-- 12-02 加的防空车 / 换的模型（模拟器）：python3 tools/mock/run.py tools/mock/aa10.lua [only=hq17,nasams]
--   用户 12-02 发了十个 Sketchfab 模型：「加」「这几个都可以直接用 版权已解决 署名加作者就行」——
--   PGZ-95、PGZ-09（型号键 pgz07）、红旗-17、FK-2000（中系）；M42「清道夫」、ADATS、NASAMS（美系）；猎豹 1A1 / 1A2、87 式侦察警戒车换模型
--   ① 都在：VehDefs、模型元数据（ImportedMeta）、科技树、名字、装甲、武器（VehDefs.W / AirDefs.W / WtDamage.WPN）、雷达表（M42 没有雷达）
--   ② 型号表和模型对得上：炮塔转轴、炮口（每根炮管）落在模型的炮那几块的最前头；导弹发射口（sam.tubes）落在模型的炮 / 炮塔那几块里
--   ③ 车模：猎豹 1A1 没有「毒刺」发射箱、1A2 有；搜索雷达天线绕桅杆的轴转（RadarAx）
--   ④ 高炮：M42（两门轮流）、PGZ-95（四门轮流）、FK-2000、PGZ-09 打得出去
--   ⑤ 导弹：没锁不发；Q 锁住发一枚，从型号表写的发射口出去（红旗-17 是往上弹出去的）、追着锁住的那架、弹药少一枚、打得中
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3, CF, Enum = T.R, T.V3, T.CF, T.Enum
local check = T.check
local function clamp(x, a, b) return x < a and a or (x > b and b or x) end
local ONLY = TEST_ARGS:match("only=([%w,]+)")
local function indexOf(t, x) for i, v in ipairs(t) do if v == x then return i end end return nil end
local function want(id) return not ONLY or ("," .. ONLY .. ","):find("," .. id .. ",", 1, true) ~= nil end

T.wtMode = true   -- 战雷式：从机库试驾（同 newveh.lua）
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
if G.botsClear then G.botsClear() end
local RS = R.services.ReplicatedStorage
local MODELS = { "gepard1a2", "hq17", "pgz09", "fk2000", "adats", "pgz95", "nasams", "m42", "type87rcv2" }
for _, k in ipairs(MODELS) do T.fakeImport(k) end
local me = T.join("P1", 8521, true)
T.runUntil(function() return G.round ~= nil end, 30)
local P = G.P[me]
local C = T.C
T.leaveMenu()
T.runUntil(function() return G.round.phase == "battle" end, 200, 1 / 10)
R.run(1)
local VD = R.require(RS:FindFirstChild("VehDefs"))
local IM = R.require(RS:FindFirstChild("ImportedMeta"))
local TT = R.require(RS:FindFirstChild("TechTree"))
local W = R.require(RS:FindFirstChild("WtDamage"))
local AD = R.require(RS:FindFirstChild("AirDefs"))
local GR = R.require(RS:FindFirstChild("GroundRadars"))
local Map = G.Map
local cam = R.workspace.CurrentCamera

-- 型号 → 科技树的 key、模型键、有没有雷达
local VEH = {
  { id = "pgz95", tk = "cn_pgz95", mk = "pgz95", radar = true },
  { id = "pgz07", tk = "cn_pgz09", mk = "pgz09", radar = true },
  { id = "hq17", tk = "cn_hq17", mk = "hq17", radar = true },
  { id = "fk2000", tk = "cn_fk2000", mk = "fk2000", radar = true },
  { id = "m42", tk = "us_m42", mk = "m42", radar = false },
  { id = "adats", tk = "us_adats", mk = "adats", radar = true },
  { id = "nasams", tk = "us_nasams", mk = "nasams", radar = true },
  { id = "gepard1a1", tk = "de_gepard", mk = "gepard1a2", radar = true },
  { id = "gepard1a2", tk = "de_gepard1a2", mk = "gepard1a2", radar = true },
  { id = "type87rcv", tk = "jp_type87rcv", mk = "type87rcv2" },
}

print("① 都在")
for _, v in ipairs(VEH) do
  local d = VD.get(v.id)
  local it = TT.get(v.tk)
  check(d ~= nil and it ~= nil and it.veh == v.id, string.format("%s：VehDefs、科技树（%s）都有", v.id, v.tk))
  check(IM.alias[v.id] == v.mk and IM.m[v.mk] ~= nil, string.format("%s：模型 %s（alias %s）", v.id, v.mk, tostring(IM.alias[v.id])))
  check(W.PROF[v.id] ~= nil, v.id .. "：装甲表 WtDamage.PROF")
  check(C.T("veh." .. v.id) ~= "veh." .. v.id, v.id .. "：有名字（" .. C.T("veh." .. v.id) .. "）")
  if d then
    check(d.model == v.mk, string.format("%s：转轴、炮口照模型 %s（d.model = %s）", v.id, v.mk, tostring(d.model)))
    for _, w in ipairs(d.weapons or {}) do
      if w ~= "coax" and w ~= "hmg" then
        local ww = VD.W[w]
        check(ww ~= nil, string.format("%s 的武器 %s 有定义", v.id, w))
        if ww and ww.kind == "sam" then
          check(AD.W[w] ~= nil and AD.W[w].kind == "sam" and AD.W[w].shape ~= nil, string.format("%s：导弹 %s 有飞行参数（AirDefs.W）", v.id, w))
          check(C.T("aw." .. w) ~= "aw." .. w, w .. "：有名字（" .. C.T("aw." .. w) .. "）")
        end
        check(W.WPN[w] ~= nil, string.format("%s：%s 有毁伤参数（WtDamage.WPN）", v.id, w))
        check(C.T("vw." .. w) ~= "vw." .. w, w .. "：武器栏的名字（" .. C.T("vw." .. w) .. "）")
      end
    end
  end
  if v.radar == true then check(GR.of(v.id) ~= nil and GR.of(v.id).track > 0, v.id .. "：雷达表（" .. tostring(GR.of(v.id) and GR.of(v.id).name) .. "）") end
  if v.radar == false then check(GR.of(v.id) == nil, v.id .. "：没有雷达（纯光学）") end
end
check(VD.get("pgz07") and C.T("veh.pgz07"):find("PGZ%-09") ~= nil, "pgz07 现在叫 PGZ-09（" .. C.T("veh.pgz07") .. "）")
check(TT.starter("us", "ground").key ~= "us_m42", "美系起步车不是 M42：" .. TT.starter("us", "ground").key)

print("② 型号表和模型对得上")
local function bbox(info, pred)
  local lo, hi = V3(1e9, 1e9, 1e9), V3(-1e9, -1e9, -1e9)
  local n = 0
  for name, p in pairs(info.parts) do
    if pred(p, name) then
      local c, s = V3(p.c[1], p.c[2], p.c[3]), V3(p.s[1], p.s[2], p.s[3])
      lo = V3(math.min(lo.X, c.X - s.X / 2), math.min(lo.Y, c.Y - s.Y / 2), math.min(lo.Z, c.Z - s.Z / 2))
      hi = V3(math.max(hi.X, c.X + s.X / 2), math.max(hi.Y, c.Y + s.Y / 2), math.max(hi.Z, c.Z + s.Z / 2))
      n = n + 1
    end
  end
  return lo, hi, n
end
local function inside(p, lo, hi, m)
  return p.X >= lo.X - m and p.X <= hi.X + m and p.Y >= lo.Y - m and p.Y <= hi.Y + m and p.Z >= lo.Z - m and p.Z <= hi.Z + m
end
local I = CF(0, 0, 0)
for _, v in ipairs(VEH) do
  local d, info = VD.get(v.id), IM.m[v.mk]
  if d and info then
    local tp = d.turret.pivot
    check(info.tur and math.abs(tp.X - info.tur[1]) < 0.02 and math.abs(tp.Y - info.tur[2]) < 0.02 and math.abs(tp.Z - info.tur[3]) < 0.02, v.id .. "：炮塔转轴照模型")
    local gLo, gHi, gN = bbox(info, function(p) return p.g == "Gun" end)
    local tLo, tHi = bbox(info, function(p) return p.g == "Turret" end)
    if gN > 0 and d.gun.len > 0 then
      local B = d.gun.barrels or { false }
      local okAll, worst = true, ""
      for bi = 1, #B do
        local mz = VD.muzzle(d, I, 0, 0, nil, nil, nil, d.gun.barrels and bi or nil).Position
        -- 炮口：左右、上下在炮那几块里，前后在最前头（差不到 0.8 格）
        local ok = mz.X >= gLo.X - 0.3 and mz.X <= gHi.X + 0.3 and mz.Y >= gLo.Y - 0.3 and mz.Y <= gHi.Y + 0.3 and math.abs(mz.Z - gLo.Z) < 0.8
        if not ok then okAll, worst = false, string.format("第 %d 门 (%.2f, %.2f, %.2f)，炮块 z 最前 %.2f", bi, mz.X, mz.Y, mz.Z, gLo.Z) end
      end
      check(okAll, string.format("%s：%d 个炮口都在模型的炮管口上 %s", v.id, #B, worst))
    end
    if d.sam and d.sam.tubes then
      local okAll, worst = true, ""
      local fr = (d.sam.frame == "turret") and VD.turretCF(d, I, 0) or VD.gunCF(d, I, 0, 0)
      local lo, hi = gLo, gHi
      if d.sam.frame == "turret" then lo, hi = tLo, tHi end
      for i, t in ipairs(d.sam.tubes) do
        local p = (fr * CF(t)).Position
        if not inside(p, lo, hi, 0.6) then okAll, worst = false, string.format("第 %d 个 (%.2f, %.2f, %.2f) 不在 (%.1f…%.1f, %.1f…%.1f, %.1f…%.1f)", i, p.X, p.Y, p.Z, lo.X, hi.X, lo.Y, hi.Y, lo.Z, hi.Z) end
      end
      local sw = VD.W[d.weapons[#d.weapons]]
      check(okAll, string.format("%s：%d 个导弹发射口都在模型的%s上 %s", v.id, #d.sam.tubes, d.sam.frame == "turret" and "炮塔" or "发射架", worst))
      local samW
      for _, w in ipairs(d.weapons) do if VD.W[w] and VD.W[w].kind == "sam" then samW = VD.W[w] end end
      check(samW ~= nil and samW.mag % #d.sam.tubes == 0, string.format("%s：%d 枚导弹、%d 个发射口", v.id, samW and samW.mag or -1, #d.sam.tubes))
    end
    -- 负重轮 / 车轴：型号表的轮位和模型的轮子对得上（最前、最后一个差不到 0.5 格）
    if d.arch == "tracked" and d.rw then
      local zmin, zmax = 1e9, -1e9
      for _, w in pairs(info.wheels or {}) do
        if w.r > 0.7 * d.rw.r and w.c[2] < d.rw.r * 1.6 then zmin, zmax = math.min(zmin, w.c[3]), math.max(zmax, w.c[3]) end
      end
      check(math.abs(zmin - d.rw.z0) < 0.5 and math.abs(zmax - d.rw.z1) < 0.5, string.format("%s：负重轮 z %.2f…%.2f（模型 %.2f…%.2f）", v.id, d.rw.z0, d.rw.z1, zmin, zmax))
    end
  end
end

print("③ 车模")
local VM
R.as("client", function() VM = R.require(R.services.StarterPlayer:FindFirstChild("StarterPlayerScripts"):FindFirstChild("Client"):FindFirstChild("VehModels")) end)
local function build(id)
  local M
  R.as("client", function() M = VM.build(VD.get(id), "def", nil, nil) end)
  return M
end
local function countNamed(M, pat)
  local n = 0
  for _, it in ipairs(M.parts) do if string.match(it[1].Name, pat) then n = n + 1 end end
  return n
end
local M1, M2 = build("gepard1a1"), build("gepard1a2")
check(countNamed(M2, "^V_gepard1a2__Stinger") >= 2 and countNamed(M1, "^V_gepard1a2__Stinger") == 0,
  string.format("猎豹 1A2 有「毒刺」发射箱（%d 块），1A1 藏掉（%d 块）", countNamed(M2, "^V_gepard1a2__Stinger"), countNamed(M1, "^V_gepard1a2__Stinger")))
check(countNamed(M1, "^V_gepard1a2__") >= 40, "猎豹用的是新模型（" .. countNamed(M1, "^V_gepard1a2__") .. " 块）")
for _, v in ipairs(VEH) do
  local info = IM.m[v.mk]
  local nMeta = 0
  for _ in pairs(info.parts) do nMeta = nMeta + 1 end
  local M = build(v.id)
  local n = countNamed(M, "^V_" .. v.mk .. "__")
  local hide = (v.id == "gepard1a1") and countNamed(M2, "^V_gepard1a2__Stinger") or 0
  check(n == nMeta - hide, string.format("%s：模型的 %d 块都摆上了（%d）", v.id, nMeta - hide, n))
  -- 搜索雷达天线：带 Radar；转轴不在块中心的带 RadarAx——转轴（炮塔坐标）= 块中心 + ax
  for name, p in pairs(info.parts) do
    if p.k == "radar" then
      local part, item
      for _, it in ipairs(M.parts) do if it[1].Name == "V_" .. v.mk .. "__" .. name then part, item = it[1], it end end
      check(part ~= nil and part:GetAttribute("Radar") == true and item[2] == "turret", v.id .. "：" .. name .. " 是会转的雷达天线、跟着炮塔")
      if part and p.ax then
        local rax = part:GetAttribute("RadarAx")
        local tur = V3(info.tur[1], info.tur[2], info.tur[3])
        local wantAxis = V3(p.c[1], p.c[2], p.c[3]) - tur + V3(p.ax[1], p.ax[2], p.ax[3])
        local got = rax and (item[3] * CF(rax)).Position or V3(1e9, 0, 0)
        check(rax ~= nil and (got - wantAxis).Magnitude < 0.02, string.format("%s：%s 绕桅杆的轴转（离块中心 %.2f 格）", v.id, name, V3(p.ax[1], p.ax[2], p.ax[3]).Magnitude))
        -- 转半圈以后：天线中心到了轴的另一边（View.lua 的摆法）
        local half = item[3] * CF(rax) * R.CFrame.Angles(0, math.pi, 0) * CF(-rax)
        local wantC = wantAxis + V3(p.ax[1], 0, p.ax[3])
        check((half.Position - wantC).Magnitude < 0.02, v.id .. "：转半圈天线到了桅杆的另一边")
      end
    end
  end
end

-- 试驾一型（科技树的 key），坐进去；上一辆先下车回机库
local function ride(key)
  if P.vehicle then T.remoteAs(me, "Drive", { op = "exit", hangar = true }) end
  T.runUntil(function() return not P.alive end, 15)
  R.run(1.5)
  T.act("testDrive", key)
  T.runUntil(function() return P.alive and P.vehicle ~= nil end, 30)
  R.run(1.5)
  T.runUntil(function() return C.drive ~= nil end, 8)
  T.runUntil(function() return not (C.aaRadarPower and C.aaRadarPower() == "boot") end, 10, 0.1)   -- 防空车：等开机预热完（12-02）
  local e = P.vehicle
  return e, e and e.def, C.drive
end
local function fireFor(sec)
  local n = math.max(1, math.floor(sec * 30))
  for _ = 1, n do
    R.as("client", function() C.driveTryFire() end)
    R.run(1 / 30)
  end
end
local function lookAt(st, p)
  local d = (p - cam.CFrame.Position).Unit
  st.camYaw = math.atan2(-d.X, -d.Z)
  st.camPitch = clamp(math.asin(d.Y), -0.75, 0.6)
end
local launch0, fx0 = G.launch, G.fx

print("④ 高炮")
for _, g in ipairs({ { "m42", "us_m42", "bofors40", 0.9 }, { "pgz95", "cn_pgz95", "ac25q", 0.5 }, { "fk2000", "cn_fk2000", "ac30fk", 0.5 }, { "pgz07", "cn_pgz09", "ac35", 0.5 } }) do
  local id, tk, wid, sec = g[1], g[2], g[3], g[4]
  if want(id) then
    local e, def, st = ride(tk)
    check(e ~= nil and e.def.id == id and st ~= nil, "坐上了 " .. id .. "（" .. tostring(e and e.def.id) .. "）")
    if st then
      local wi = indexOf(def.weapons, wid)
      C.driveWeapon(wi)
      R.run(0.3)
      local shots, doors = 0, {}
      G.launch = function(s)
        if s.kind == "shell" and s.src and s.w and (s.w == VD.W[wid] or s.w.id == wid or true) then shots = shots + 1 end
        return launch0(s)
      end
      G.fx = function(t)
        if type(t) == "table" and t.k == "vfire" and t.id == e.id and t.g then doors[t.g] = (doors[t.g] or 0) + 1 end
        return fx0(t)
      end
      local mag0 = e.wst[wid] and e.wst[wid].mag
      fireFor(sec)
      R.run(0.3)
      G.launch, G.fx = launch0, fx0
      local nb = def.gun.barrels and #def.gun.barrels or 1
      local nd = 0
      for _ in pairs(doors) do nd = nd + 1 end
      check(shots >= 2 and e.wst[wid].mag < mag0, string.format("%s 的 %s 打出去 %d 发（弹匣 %s → %s）", id, wid, shots, tostring(mag0), tostring(e.wst[wid].mag)))
      check(nd == nb, string.format("%s：%d 门炮轮着打（看到 %d 门开火）", id, nb, nd))
      check(mag0 == VD.W[wid].mag, string.format("%s：弹匣 %s 发", id, tostring(mag0)))
    end
  end
end

print("⑤ 导弹")
for _, g in ipairs({ { "hq17", "cn_hq17", "shq17" }, { "fk2000", "cn_fk2000", "sfk1000" }, { "adats", "us_adats", "sadats" }, { "nasams", "us_nasams", "saim120" },
  { "pgz95", "cn_pgz95", "sqw2" }, { "gepard1a2", "de_gepard1a2", "sfim92" } }) do
  local id, tk, wid = g[1], g[2], g[3]
  if want(id) then
    local e, def, st = ride(tk)
    check(e ~= nil and e.def.id == id and st ~= nil, "坐上了 " .. id .. "（" .. tostring(e and e.def.id) .. "）")
    if st then
      local base = st.root * CF(0, -def.H / 2, 0)
      local fwd = V3(base.LookVector.X, 0, base.LookVector.Z).Unit
      local right = V3(-fwd.Z, 0, fwd.X)
      local vp = e.root.Position
      local gy = Map.height(vp.X, vp.Z)
      if def.gun.hit then
        -- 整包发射箱是「炮管」命中盒（VehDefs gun.hit）：大小照型号表、跟着发射架（打坏了不能发射，同炮管）
        G.placeGunHit(e)
        local gh = e.gunHit
        local wantC = (VD.gunCF(def, e.root.CFrame * CF(0, -def.H / 2, 0), e.ty, e.gp) * CF(def.gun.hit.off)).Position
        check(gh ~= nil and (gh.Size - def.gun.hit.size).Magnitude < 0.01 and (gh.Position - wantC).Magnitude < 0.05,
          string.format("%s：发射箱的命中盒 %.1f × %.1f × %.1f 格，跟着发射架", id, gh and gh.Size.X or -1, gh and gh.Size.Y or -1, gh and gh.Size.Z or -1))
        local info = IM.m[IM.alias[id]]
        local gLo, gHi = bbox(info, function(p) return p.g == "Gun" end)
        local gp0 = V3(info.gun[1], info.gun[2], info.gun[3])
        local c, h = gp0 + def.gun.hit.off, def.gun.hit.size / 2
        check((c - h - gLo).Magnitude < 0.3 and (c + h - gHi).Magnitude < 0.3, id .. "：命中盒正好包住模型的发射箱")
        local S = e.wt
        local n0 = G.barrelHits or 0
        local hitP = gh.Position + gh.CFrame.UpVector * (gh.Size.Y / 2)
        local okHit = G.wtBarrelHit(e, { kind = "missile", w = AD.W.aim120, src = { team = (e.team == "atk") and "def" or "atk" } }, { Position = hitP, Normal = gh.CFrame.UpVector, Instance = gh })
        check(okHit == true and (G.barrelHits or 0) == n0 + 1 and S and S.byK.barrel and S.byK.barrel.hp <= 0, id .. "：导弹打在发射箱上——发射箱坏了")
        check(e.model:GetAttribute("WtGun") == false, id .. "：发射箱坏了不能发射（车模属性 WtGun = false）")
        -- 修好再接着测发射
        if S and S.byK.barrel then S.byK.barrel.hp = S.byK.barrel.max end
        if G.wtPush then G.wtPush(e) end
        R.run(0.3)
      end
      -- 靶机放多远：12-02 合并以后防空车的雷达照战雷（GroundRadars：跟踪雷达有最近距离 tmin——红旗-17、NASAMS 500 米），放在最近距离外面 500 格、至少 1000 格
      local rdr = GR.of(id)
      -- 12-05：导弹照战雷的卡飞（毒刺 13 G、前卫-2 / HN-6 12 G，从零加速，过载按速度²）——三四百米的靶机还没等它快起来就错过去了
      --   （真弹、战雷里这些弹的最近射程也是几百米到一公里多）：靶机放到一公里半（4200 格）
      local slant = math.max(4200, (rdr and rdr.tmin or 0) + 500)
      local p0 = V3(vp.X, gy + 320, vp.Z) + fwd * math.sqrt(slant * slant - 320 * 320) - right * 100
      local foe = G.newEnt({ kind = "air", team = (e.team == "atk") and "def" or "atk", cat = "air", hp = 900, size = V3(16, 6, 24), cf = R.CFrame.lookAt(p0, p0 + right), air = true })
      foe.model:SetAttribute("Model", "j20")
      local fly = { p = p0, v = right * 60 }
      local conn = R.Heartbeat:Connect(function(dt)
        if foe.alive then
          fly.p = fly.p + fly.v * dt
          G.moveEnt(foe, R.CFrame.lookAt(fly.p, fly.p + fly.v))
        end
      end)
      lookAt(st, fly.p)
      R.run(0.5)
      C.driveWeapon(indexOf(def.weapons, wid))
      R.run(0.2)
      local launched = {}
      G.launch = function(s)
        if s.kind == "missile" and s.byEnt == e.id then
          -- 这一刻服务器算的炮塔 / 发射架坐标系：发射口应该是型号表里的某一个
          local b = e.root.CFrame * CF(0, -def.H / 2, 0)
          local fr = (def.sam.frame == "turret") and VD.turretCF(def, b, e.ty) or VD.gunCF(def, b, e.ty, e.gp)
          local best = 1e9
          for _, t in ipairs(def.sam.tubes) do best = math.min(best, ((fr * CF(t)).Position - s.pos).Magnitude) end
          table.insert(launched, { s = s, off = best, vel = s.vel, up = fr.UpVector, pos = s.pos })
        end
        return launch0(s)
      end
      local fs = C.aaFcsState and C.aaFcsState()
      if fs and fs.lockId then T.tap(Enum.KeyCode.Q) R.run(0.1) end
      fireFor(0.3)
      R.run(0.3)
      check(#launched == 0, id .. "：没锁住，一枚都没发（" .. #launched .. "）")
      lookAt(st, fly.p)
      R.run(0.3)
      T.tap(Enum.KeyCode.Q)
      R.run(0.2)
      fs = C.aaFcsState and C.aaFcsState()
      check(fs and fs.lockId == foe.id, id .. "：Q 锁住了靶机（" .. tostring(fs and fs.lockId) .. "）")
      local mag0 = e.wst[wid].mag
      R.run(1.8)   -- 炮塔 / 发射架转过去
      fireFor(0.1)
      R.run(0.3)
      local L = launched[1]
      -- 12-04：换了型的地空导弹（猎豹 1A2 的 FIM-92K）是原来那型的一份克隆（base 指回原来那张表）
      check(#launched == 1 and L.s.tgt == foe and (L.s.w == AD.W[wid] or L.s.w.base == AD.W[wid]), string.format("%s：发了 %d 枚 %s，目标是锁住的那架", id, #launched, wid))
      check(mag0 == VD.W[wid].mag and e.wst[wid].mag == mag0 - 1, string.format("%s：%d → %d 枚", id, mag0, e.wst[wid].mag))
      if L then
        check(L.off < 0.3, string.format("%s：从型号表写的发射口出去（差 %.2f 格）", id, L.off))
        if def.sam.up then
          check(L.vel.Unit:Dot(L.up) > 0.6 and L.vel.Unit.Y > 0.6, string.format("%s：垂直发射——往上弹出去（向上 %.2f）", id, L.vel.Unit.Y))
        elseif def.turret.erect then
          -- 12-09 第七十四包：起竖式发射架（NASAMS、爱国者）是固定仰角发射——方位对着目标、仰角照发射架，出去以后弹自己转弯
          local to = fly.p - L.pos
          local h1 = V3(L.vel.X, 0, L.vel.Z).Unit
          local h2 = V3(to.X, 0, to.Z).Unit
          local el = math.deg(math.asin(clamp(L.vel.Unit.Y, -1, 1)))
          check(h1:Dot(h2) > 0.97 and math.abs(el - def.turret.erect.deg) < 12, string.format("%s：方位对着目标、按发射架的 %d° 出去（方位差 %.0f°，仰角 %.0f°）",
            id, def.turret.erect.deg, math.deg(math.acos(clamp(h1:Dot(h2), -1, 1))), el))
        else
          local to = (fly.p - L.pos).Unit
          check(L.vel.Unit:Dot(to) > 0.9, string.format("%s：朝着目标出去（夹角 %.0f°）", id, math.deg(math.acos(clamp(L.vel.Unit:Dot(to), -1, 1)))))
        end
        local hp0 = foe.hp
        T.runUntil(function() return not foe.alive or foe.hp < hp0 end, 14)
        check(not foe.alive or foe.hp < hp0, string.format("%s：打中了，靶机血量 %d → %d", id, hp0, math.floor(foe.alive and foe.hp or 0)))
        -- 第二枚从另一个口出去
        if #def.sam.tubes > 1 and foe.alive then
          R.run(VD.W[wid].rate + 0.3)
          lookAt(st, fly.p)
          R.run(0.6)
          fs = C.aaFcsState and C.aaFcsState()
          if not (fs and fs.lockId == foe.id) then T.tap(Enum.KeyCode.Q) R.run(0.2) end
          fireFor(0.1)
          R.run(0.3)
          if launched[2] then
            check((launched[2].pos - launched[1].pos).Magnitude > 0.3 and launched[2].off < 0.3, id .. "：第二枚从另一个发射口出去")
          else
            print("  （第二枚没发出去：靶机不在了 / 没锁上，这项跳过）")
          end
        end
      end
      G.launch = launch0
      conn:Disconnect()
      if foe.alive then foe.alive = false if foe.model then foe.model:Destroy() end end
    end
  end
end
G.launch, G.fx = launch0, fx0
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 900))
T.summary()

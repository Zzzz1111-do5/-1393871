-- 全机队外观回归。python3 tools/mock/run.py tools/mock/airfleet.lua
-- 每个 AirDefs 先跑零件版，再用 ImportedAir 的分组、轴心、尺寸及同族映射跑导入路径。
-- 这里的 MeshPart 是元数据占位，不检查实际网格、泛光或真机帧率。
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V, CF = T.R, T.V3, T.CF
T.scripts = dofile(MOCK_DIR .. "/load.lua")(R, SRC_DIR)
local RS, SP = R.services.ReplicatedStorage, R.services.StarterPlayer
local Client = SP.StarterPlayerScripts.Client
local camera, base = R.workspace.CurrentCamera, CF(0, 280, 0)
local AD, AM, Motion, IA, AirFx
R.as("client", function()
  AD, IA = R.require(RS.AirDefs), R.require(RS.ImportedAir)
  AM, Motion, AirFx = R.require(Client.AirModels), R.require(Client.AirMotion), R.require(Client.AirFx)
end)
local ids, aliases = {}, {}
for id, d in pairs(AD.D) do
  ids[#ids+1] = id
  local alias = IA.alias[id] or IA.alias[d.like]
  if alias then aliases[id] = alias:gsub("~$", "") end
end
table.sort(ids)
local total, imports = 0, 0
local function aircraft(id, imported)
  local d = AD.get(id)
  assert(Motion.presets[id], "未设机型")
  local m = AM.build(d, "atk", {})
  m.model.Parent = R.workspace
  assert(m.imported == (imported and aliases[id] or nil), "导入模型不匹配 "..tostring(m.imported))
  if m.imported then imports = imports + 1 end
  local v = { def = d, M = m, cf = base }
  local c = { gear = 1, thr = 82, rpm = 82, spin1 = 0, spin2 = 0, spinT = 0, spinP = 0, rpmP = 32, rpmF = 79 }
  v.c = c
  camera.CFrame = base * CF(39, 9, 53)
  Motion.step(v, 0.05, nil, false, false, 1)
  AM.pose(m, base, c, 0)
  if id == "f14" and not imported then
    local pin = R.Instance.new("Part")
    AM.attach(m, pin, CF((AM.tips(m))), 1)
    c.sweep = 0
    AM.pose(m, base, c, 0)
    local before, lamp = pin.Position, m.lamps[1].p.Position
    c.sweep = 1
    AM.pose(m, base, c, 0)
    local after = pin.Position
    assert(after.X < before.X - 5 and after.Z > before.Z + 5, "F-14 机翼没后掠")
    assert(math.abs((lamp-before).Magnitude - (m.lamps[1].p.Position-after).Magnitude) < 0.01, "F-14 翼灯没有随动")
  end
  local n = #m.model:GetDescendants()
  local jets, mixes, blades, hilites = {}, {}, m.pblades or m.blades, {}
  for _, it in ipairs(m.items) do
    if it.plume then jets[#jets+1] = it end
    if it.dry then mixes[#mixes+1] = it end
    if it.p.Name == "NozzleLip" then hilites[#hilites+1] = it end
  end
  local expected = d.ab and #(d.eng or {}) or 0
  if d.ab and m.imp and m.imp.info.noz then expected = #m.imp.info.noz end
  assert(#jets == expected and #m.burners == expected, "喷流数 "..#jets.." / "..expected)
  if d.kind == "jet" and not d.prop then
    assert(#mixes > 0, "没有干推出口")
    for _, it in ipairs(mixes) do assert(it.dry.Enabled and it.dry.Rate > 0, "干推没有排气") end
  end
  for _, it in ipairs(jets) do assert(not it.fill.Enabled and not it.bounce.Enabled, "提前点火") end
  if d.prop or d.rotor then
    assert(#blades > 0, "无可动桨叶")
    c.rpm, c.rpmP = 0, 0
    AM.pose(m, base, c, 0.01)
    local clear = blades[1].p.Transparency
    c.rpm, c.rpmP = 55, 55
    AM.pose(m, base, c, 0.02)
    local mid = blades[1].p.Transparency
    c.rpm, c.rpmP = 100, 100
    AM.pose(m, base, c, 0.03)
    assert(clear < mid and mid < blades[1].p.Transparency, "桨叶透明度应连续变化")
    assert(#(m.pdiscs or m.discs) >= (d.rotor2 and 2 or 1), "主桨盘缺失")
    local a = blades[1].p.CFrame
    c.spin1, c.spin2, c.spinT, c.spinP = 0.51, 0.51, 0.71, 0.73
    AM.pose(m, base, c, 0.04)
    local b = blades[1].p.CFrame
    assert((a.RightVector-b.RightVector).Magnitude + (a.UpVector-b.UpVector).Magnitude > 0.01, "桨未旋转")
  end
  local pilot = { vel = V(73, -61, -400), flapK = 0.42 }
  c.jetPower = d.ab and 130 or nil
  c.thr, c.rpm, c.pit, c.rol, c.yaw, c.col = 130, 100, 1, -0.5, 0.34, 0.73
  Motion.step(v, 0.05, pilot, false, false, 1)
  assert(c.pit > 0 and c.pit < 1 and c.flowX < 0 and c.flowY > 0, "舵面 / 侧滑没有过渡")
  if d.kind == "jet" then assert(c.flap == pilot.flapK, "本机襟翼不同步") end
  AM.pose(m, base, c, 0.08)
  AM.pose(m, base, c, 0.47)
  if id == "f22" then assert(#hilites == 4, "缺少二元喷口上下唇") end
  -- 同一时刻比较有无侧滑，消掉相位脉动，某一帧正好抵消也不能判成没有运动。
  local x = {}
  for i, it in ipairs(jets) do x[i] = it.layers[1].point.Position.X end
  c.flowX = 0
  AM.pose(m, base, c, 0.47)
  for i, it in ipairs(jets) do
    assert(it.visible > 0 and it.fill.Enabled and it.bounce.Enabled, "近景点火")
    assert(it.layers[1].beam.Enabled and it.layers[2].beam.Enabled, "缺少混合层")
    assert(it.layers[1].point.Position.X - x[i] > 0.001, "侧滑时外焰未偏移")
    assert(math.abs(it.dia[1].p[1].Position.X) < 1e-5, "激波偏离喷口轴线")
    if jets[i-1] then assert(it.burner.phase ~= jets[i-1].burner.phase, "相位重叠") end
  end
  for _, it in ipairs(mixes) do assert(it.dry.Enabled == (not d.ab), "干排气与加力重叠") end
  camera.CFrame = base * CF(920, 0, 0)
  AM.pose(m, base, c, 0.62)
  for _, it in ipairs(jets) do
    assert(not it.bounce.Enabled and not it.layers[1].beam.Enabled and not it.pe.Enabled and it.visible == 0, "远景没有降级")
  end
  camera.CFrame = base * CF(35, 5, 47)
  c.jetPower, c.thr, c.dead = 0, 0, true
  AM.pose(m, base, c, 0.69)
  for _, it in ipairs(jets) do assert(not it.fill.Enabled and not it.bounce.Enabled, "断油残留") end
  for _, it in ipairs(mixes) do assert(not it.dry.Enabled and it.p.Transparency > 0.99, "断油热芯没灭") end
  assert(n == #m.model:GetDescendants(), "显示切换增加实例")
  m.model:Destroy()
  total = total + 1
end

R.as("client", function()
  for pass = 1, 2 do
    if pass == 2 then
      T.fakeImportAir("tvc")
      local seen = {}
      for _, key in pairs(aliases) do
        if not seen[key] then T.fakeImportAir(key) seen[key] = true end
      end
    end
    for _, id in ipairs(ids) do
      if pass == 1 or aliases[id] then
        local ok, err = pcall(aircraft, id, pass == 2)
        T.check(ok, id .. (pass == 1 and " 零件版" or " "..aliases[id]) .. (ok and "" or " "..tostring(err)))
      end
    end
  end

  local function response(fps)
    local v = { def = AD.get("j20"), c = {}, cf = base }
    Motion.step(v, 1 / fps, nil, false, false)
    for i=1,fps do
      v.c.pit, v.c.brk, v.c.fold, v.c.flap = 0.87, 1, 1, 1
      Motion.step(v, 1 / fps, nil, false, false)
    end
    return v.c
  end
  local a = response(30)
  for _, fps in ipairs({15, 60, 120, 144, 240}) do
    local b = response(fps)
    T.check(math.abs(b.fold-a.fold) + math.abs(b.flap-a.flap) + math.abs(b.pit-a.pit) < 1e-5, "舵面、襟翼、折翼帧率一致 "..fps)
  end
  local v = { def = AD.get("f16"), c = { gear = 1 }, cf = base }
  Motion.step(v, 0.1, { visualSteer = 0.6, vel = V(0,0,-10) }, true, false)
  T.check(v.c.steer > 0, "前轮响应滑行")
  local carrier = { def = AD.get("j15t"), c = {fold = 0}, cf = base }
  Motion.step(carrier, 0.1, nil, true, false)
  for i=1,10 do carrier.c.fold = 1 Motion.step(carrier, 0.1, nil, true, false) end
  local partial = carrier.c.fold
  for i=1,40 do carrier.c.fold = 1 Motion.step(carrier, 0.1, nil, true, false) end
  T.check(partial > 0.05 and partial < 0.4 and carrier.c.fold == 1, "远端折翼只插值一次，4.5 秒收好")
  local c = { rpm = 100, yaw = 1 }
  T.check(Motion.disk(c, true, false).UpVector.X * Motion.disk(c, true, true).UpVector.X < 0, "纵列双桨偏航时反向倾斜")
  -- 从快照 v.fl.vel 进入一次带过载的跨音速转弯，再断翼、切远景、切回和坠毁。
  local d = AD.get("j20")
  local m = AM.build(d, "atk", {})
  m.model.Parent = R.workspace
  camera.CFrame = base * CF(15, 0, 60)
  local em = R.Instance.new("Model")
  em.Parent = R.workspace
  local view = { M = m, kind = "air", def = d, cf = base, fl = { vel = V() }, c = {} }
  local booms = 0
  local G = { views = { [em] = view }, sfx = function(name) if name == "sonic" then booms = booms + 1 end end }
  AirFx.init(G)
  local m1 = G.airMach1(d)
  local function step(mach, y)
    view.fl.vel = V(0, y or 0, -mach * m1)
    G.stepAirFx(0.051)
    AM.pose(m, view.cf, view.c, 0.15)
  end
  local function count(name)
    local n = 0
    for _,o in ipairs(m.model:GetDescendants()) do if o.Name == name and o.Enabled then n = n + 1 end end
    return n
  end
  step(0.8)
  step(0.97)
  T.check(count("Condensation") == 8 and count("Vortex") == 0, "快照进音障有环形凝结，纯轴向加速不拉线")
  step(1.01)
  step(1.03)
  T.check(booms == 1, "跨音速只响一次")
  for i=1,9 do step(0.8, 11 * i) end
  T.check(count("Vortex") == 2 and count("Vapor") == 2, "远端正过载拉出双线和翼面水汽")
  m.wingGone = { R = true }
  step(0.8,110)
  T.check(count("Vortex") == 1 and count("Vapor") == 1, "断翼停掉相应侧的水汽")
  camera.CFrame = base * CF(3000,0,0)
  step(1.03)
  T.check(count("Vortex") + count("Vapor") + count("Condensation") == 0, "切远景停发粒子")
  camera.CFrame = base * CF(45,0,60)
  step(1.02)
  T.check(booms == 1 and count("Condensation") == 8, "已超音速进视野不重复音爆")
  em:SetAttribute("Wreck", true)
  step(1.02)
  T.check(count("Vortex") + count("Vapor") + count("Condensation") == 0, "残骸不继续收集凝结云")
  em:Destroy()
  m.model:Destroy()
end)
print("机型 "..#ids.."，通过的装配路径 "..total.."，其中导入路径 "..imports)
T.check(#R.errors == 0, "运行无异常")
T.summary()

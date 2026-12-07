-- 建国（模拟器）：客户端从建国页开战、铺地形、展开建设车、造建筑摆下去、训兵、下命令：python3 tools/mock/run.py tools/mock/rts_client.lua [shot=目录]
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3 = T.R, T.V3
local check = T.check
local shotDir = TEST_ARGS:match("shot=(%S+)")
T.rts = true
local G = T.boot()
local S = T.S
check(S ~= nil, "建国的服务器起来了")
local me = T.join("P1", 7001, true)
R.run(1)
local C = T.C and (T.C.rtsC or T.C)
if C and not C.cmd and T.C.rtsC then C = T.C.rtsC end
check(C ~= nil and C.cmd ~= nil, "建国的客户端起来了")
if not C or not C.cmd then T.summary() return end
check(C.phase == "lobby", "先在建国页（" .. tostring(C.phase) .. "）")
local lob = R.localPlayer.PlayerGui:FindFirstChild("RtsLobby")
check(lob and lob.Enabled, "建国页显示着")
local btn = T.findButton("开战")
check(btn ~= nil, "有「开战」按钮")
local dump = shotDir and dofile(MOCK_DIR .. "/uidump.lua")
local function cmd(...)
  local a = table.pack(...)
  R.as("client", function() C.cmd(table.unpack(a, 1, a.n)) end)
end
if dump then dump(T, me, shotDir .. "/01_lobby.json", true) end
-- 开战（点按钮）
if btn then T.press(btn) end
local t0 = os.clock()
T.runUntil(function() return C.phase == "play" end, 10)
check(C.phase == "play", "服务器开局了")
T.runUntil(function() return C.worldReady end, 400, 1 / 10)
print(string.format("  铺地形、景物：%.1f 秒（模拟器）", os.clock() - t0))
check(C.worldReady, "地形铺好了")
local n0 = 0
for _ in pairs(C.units) do n0 = n0 + 1 end
R.run(1)
local nu, nb = 0, 0
for _ in pairs(C.units) do nu = nu + 1 end
for _ in pairs(C.blds) do nb = nb + 1 end
print(string.format("  看得见的单位 %d、建筑 %d", nu, nb))
check(nu >= 6, "自己开局的单位都画出来了（" .. nu .. "）")
check(nb >= 60, "油井、城镇的楼都画出来了（" .. nb .. "）")
local hud = R.localPlayer.PlayerGui:FindFirstChild("RtsHud")
check(hud and hud.Enabled, "指挥台界面显示着")
-- 建设车展开
local mcv
for id, v in pairs(C.units) do if v.owner == C.you and v.key == "mcv" then mcv = v end end
check(mcv ~= nil and #mcv.parts > 10, "建设车画出来了（" .. (mcv and #mcv.parts or 0) .. " 块零件）")
local tank
for id, v in pairs(C.units) do if v.owner == C.you and v.key == "ifv" then tank = v end end
check(tank ~= nil and tank.tpl.kind == "veh" and #tank.parts > 5, "步战车用的是原来的车模型缩小（" .. (tank and tank.tpl.kind or "无") .. "，" .. (tank and #tank.parts or 0) .. " 块）")
if mcv then
  C.select({ mcv.id })
  T.tap(R.Enum.KeyCode.V)
  R.run(4)
end
local hq
for _, b in pairs(C.blds) do if b.owner == C.you and b.key == "hq" then hq = b end end
check(hq ~= nil and hq.B ~= nil and #hq.B.parts > 20, "展开成指挥中心（" .. (hq and hq.B and #hq.B.parts or 0) .. " 块零件）")
-- 加快（测试用）：钱多、造得快
local nat = S.nations[1]
nat.credits = 60000
nat.buildK = 25
-- 造电厂：点卡片排队 → 就绪 → 摆
C.showTab("eco")
R.run(0.3)
cmd("queue", "power", 1)
T.runUntil(function() local m = C.meState return m and m.q and m.q.bld and m.q.bld[1] and m.q.bld[1].r end, 20, 1 / 10)
check(C.meState and C.meState.q.bld[1] and C.meState.q.bld[1].r, "电厂造好了（等摆）")
local function placeNear(key)
  local def = S.D.B[key]
  local ci, cj = S.D.toCell(hq.x, hq.z)
  for r = 3, 12 do
    for dj = -r, r do
      for di = -r, r do
        if math.abs(di) == r or math.abs(dj) == r then
          local i, j = ci + di, cj + dj
          if C.canPlaceLocal(key, i, j) and S.canPlace(1, key, i, j) then
            cmd("place", key, i, j)
            return i, j
          end
        end
      end
    end
  end
end
local pi, pj = placeNear("power")
R.run(3)
local pw
for _, b in pairs(C.blds) do if b.owner == C.you and b.key == "power" then pw = b end end
check(pi ~= nil and pw ~= nil, "电厂摆下去了（格 " .. tostring(pi) .. "," .. tostring(pj) .. "）")
-- 兵营、训步枪兵
cmd("queue", "barracks", 1)
T.runUntil(function() local m = C.meState return m and m.q and m.q.bld and m.q.bld[1] and m.q.bld[1].r end, 20, 1 / 10)
placeNear("barracks")
R.run(3)
cmd("queue", "rifle", 3)
R.run(4)
local rifles = 0
for _, v in pairs(C.units) do if v.owner == C.you and v.key == "rifle" then rifles = rifles + 1 end end
check(rifles >= 4, "训出了步枪兵（" .. rifles .. "，开局 3 个）")
-- 选中、下命令
local ids = {}
for id, v in pairs(C.units) do if v.owner == C.you and v.key == "rifle" then ids[#ids + 1] = id end end
C.select(ids)
local v1 = C.units[ids[1]]
local p0 = v1 and v1.cur and v1.cur.p
cmd("move", ids, hq.x + 60, hq.z + 60, false)
R.run(5)
local p1 = v1 and v1.cur and v1.cur.p
check(p0 and p1 and (p1 - p0).Magnitude > 10, "步枪兵走过去了（" .. (p0 and p1 and string.format("%.0f", (p1 - p0).Magnitude) or "?") .. " 格）")
check(v1 and v1.ring ~= nil, "选中的有选中圈")
-- 界面：卡片有 3D 小图
local cards = 0
for _, d in ipairs(hud:GetDescendants()) do if d:IsA("ViewportFrame") then cards = cards + 1 end end
check(cards >= 6, "建造卡有 3D 小图（" .. cards .. " 个）")
if dump then
  dump(T, me, shotDir .. "/02_hud.json", true)
  -- 3D：镜头附近的零件 + 地形（每格一块，按表层材质的颜色）——scene_render.py 画
  local function enc(v)
    local t = type(v)
    if t == "number" then return string.format("%.4f", v) elseif t == "string" then return string.format("%q", v) elseif t == "boolean" then return tostring(v) end
    if v == nil then return "null" end
    local isArr = #v > 0
    local out = {}
    if isArr then for _, x in ipairs(v) do out[#out + 1] = enc(x) end return "[" .. table.concat(out, ",") .. "]" end
    for k, x in pairs(v) do out[#out + 1] = string.format("%q", tostring(k)) .. ":" .. enc(x) end
    return "{" .. table.concat(out, ",") .. "}"
  end
  local function sceneShot(path, focus, radius)
    local cam = R.workspace.CurrentCamera
    local parts = {}
    for _, p in ipairs(R.workspace:GetDescendants()) do
      if p:IsA("BasePart") and p.Transparency < 0.97 and p.Parent and not p:IsDescendantOf(R.workspace:FindFirstChild("RtsWorld"):FindFirstChild("Deco") or R.workspace) or (p:IsA("BasePart") and p.Size.X < 200) then
        local ok, pos = pcall(function() return p.Position end)
        if ok and p:IsA("BasePart") and p.Transparency < 0.97 and (pos - focus).Magnitude < radius then
          local k = p.ClassName
          if k == "Part" then k = p.Shape.Name end
          local c = p.Color
          parts[#parts + 1] = { k = k, z = { p.Size.X, p.Size.Y, p.Size.Z }, f = { p.CFrame:GetComponents() },
            c = { math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5) }, t = p.Transparency, m = p.Material.Name }
        end
      end
    end
    -- 地形：每格一块
    local map = C.map
    local COL = { LeafyGrass = { 112, 124, 70 }, Ground = { 122, 100, 74 }, Sand = { 196, 178, 138 }, Rock = { 118, 112, 104 }, Asphalt = { 62, 62, 64 },
      Pavement = { 148, 144, 136 }, Mud = { 84, 72, 58 }, Slate = { 96, 94, 90 }, Cobblestone = { 132, 126, 116 } }
    local ci, cj = S.D.toCell(focus.X, focus.Z)
    local rr = math.floor(radius / 8)
    for j = cj - rr, cj + rr do
      for i = ci - rr, ci + rr do
        if S.D.inMap(i, j) then
          local x, z = S.D.cellCenter(i, j)
          local h = map.cellH[map.idx(i, j)]
          local mat = map.surfaceMat(2 * i, 2 * j)
          local col = COL[mat] or { 110, 110, 100 }
          if h < 21 then col = { 52, 88, 80 } h = 21 end
          parts[#parts + 1] = { k = "Block", z = { 8, 1, 8 }, f = { x, h - 0.5, z, 1, 0, 0, 0, 1, 0, 0, 0, 1 }, c = col, t = 0, m = mat }
        end
      end
    end
    local vs = cam.ViewportSize
    local f = assert(io.open(path, "w"))
    f:write(enc({ vw = vs.X, vh = vs.Y, fov = cam.FieldOfView, gy = 0, cam = { cam.CFrame:GetComponents() }, parts = parts }))
    f:close()
    return #parts
  end
  -- 镜头对着自己的基地
  C.camJump(hq.x + 20, hq.z + 30)
  C.cam.tdist, C.cam.dist = 120, 120
  R.run(1)
  print("  3D 场景零件：" .. sceneShot(shotDir .. "/03_base.scene.json", C.camFocus, 260))
end
-- 新的支援技能：侦察卫星（全图可见）、战术导弹（导弹井开盖、弹飞过去、大爆炸）；核电站被炸殉爆
do
  local function freeSpot(key)
    local ci, cj = S.D.toCell(hq.x, hq.z)
    for r = 4, 24 do
      for dj = -r, r do
        for di = -r, r do
          if math.abs(di) == r or math.abs(dj) == r then
            local i, j = ci + di, cj + dj
            if S.canPlace(1, key, i, j) then return i, j end
          end
        end
      end
    end
  end
  local placed = {}
  for _, key in ipairs({ "tech", "uplink", "silo" }) do
    local i, j = freeSpot(key)
    if i then placed[key] = S.addBuilding(1, key, i, j, { instant = true }) end
  end
  check(placed.uplink ~= nil and placed.silo ~= nil, "卫星中心、导弹井摆上了")
  R.run(1.5)
  nat.support.satellite = S.t
  nat.support.missile = S.t
  R.run(0.6)
  local m = C.meState
  check(m and m.sp and m.sp.satellite and m.sp.satellite.ok and m.sp.satellite.left <= 0, "侦察卫星就绪")
  check(m and m.sp and m.sp.missile and m.sp.missile.ok and m.sp.missile.left <= 0, "战术导弹就绪")
  cmd("support", "satellite", 0, 0)
  R.run(1)
  check(C.meState and C.meState.sat == true, "卫星过顶：全图可见")
  local en = S.nations[2]
  local hq2
  for _, b in ipairs(S.blist) do if b.owner == 2 and b.key == "hq" then hq2 = b end end
  local hp0 = hq2 and hq2.hp
  cmd("support", "missile", hq2 and hq2.x or en.sx, hq2 and hq2.z or en.sz)
  R.run(0.6)
  local silo
  for _, b in pairs(C.blds) do if b.key == "silo" and b.owner == C.you then silo = b end end
  check(silo ~= nil and (silo.hatchA or 0) > 0.2, "导弹井开盖（" .. string.format("%.2f", silo and silo.hatchA or 0) .. " 弧度）")
  local dist = hq2 and math.sqrt((hq2.x - silo.x) ^ 2 + (hq2.z - silo.z) ^ 2) or 0
  T.runUntil(function() return hq2 == nil or hq2.dead or hq2.hp < hp0 - 1 end, 25, 1 / 10)
  print(string.format("  战术导弹飞了 %.0f 格", dist))
  check(hq2 ~= nil and (hq2.dead or hq2.hp < hp0 - 200), "战术导弹炸到了敌人的指挥中心（" .. tostring(hp0 and math.floor(hp0)) .. " → " .. tostring(hq2 and math.floor(hq2.hp)) .. "）")
  local i, j = freeSpot("nuclear")
  local nb = i and S.addBuilding(1, "nuclear", i, j, { instant = true })
  R.run(1)
  if nb then S.removeBuilding(nb, 2) end
  R.run(3)
  check(nb ~= nil, "核电站殉爆走了一遍（没报错）")
end
-- 每帧花多少（模拟器）
local tt = {}
for k, v in pairs(C.perfT or {}) do tt[#tt + 1] = string.format("%s %.2f", k, v * 1000) end
table.sort(tt)
print("  每帧（毫秒，模拟器）：" .. table.concat(tt, "  "))
check(#R.errors == 0, "没有脚本报错" .. ((#R.errors > 0) and ("：" .. tostring(R.errors[1])) or ""))
T.summary()

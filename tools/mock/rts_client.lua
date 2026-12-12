-- 建国（模拟器）：客户端进服在首都（建国、盖楼）→ 出征 → 铺地形、展开建设车、造建筑摆下去、训兵、下命令、支援技能 → 打完带回首都 → 回首都：
--   python3 tools/mock/run.py tools/mock/rts_client.lua [shot=目录]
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
check(C.phase == "lobby", "开服在大厅阶段（" .. tostring(C.phase) .. "）")
-- 第八十三包：建国单独成游戏「沙盘建国」——进游戏先是标题页（游戏名 + 铺首都的进度），首都铺好再淡出
local titleGui = R.localPlayer.PlayerGui:FindFirstChild("RtsTitle")
check(titleGui ~= nil and titleGui.Enabled, "进游戏先是标题页")
local titleName = false
if titleGui then
  for _, d in ipairs(titleGui:GetDescendants()) do
    if d.ClassName == "TextLabel" and d.Text == "沙盘建国" then titleName = true end
  end
end
check(titleName, "标题页写着游戏名「沙盘建国」")
local dump = shotDir and dofile(MOCK_DIR .. "/uidump.lua")
local function cmd(...)
  local a = table.pack(...)
  R.as("client", function() C.cmd(table.unpack(a, 1, a.n)) end)
end
local function capCmd(...)
  local a = table.pack(...)
  R.as("client", function() C.capCmd(table.unpack(a, 1, a.n)) end)
end
-- 3D 场景（scene_render.py 画）：镜头附近的零件 + 地形（每格一块，按表层材质的颜色）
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
-- ground(i, j) → 地形块的中心 x、z、高、颜色
local function sceneShot(path, focus, radius, ground, step)
  local cam = R.workspace.CurrentCamera
  local parts = {}
  for _, p in ipairs(R.workspace:GetDescendants()) do
    -- 选中圈（看不见的薄片上挂一个挖空的圆柱装饰）：渲染器不会画环，拆成 24 小段
    local ring = p:IsA("BasePart") and p:FindFirstChildOfClass("CylinderHandleAdornment")
    if ring and ring.Visible and (p.Position - focus).Magnitude < radius then
      local rm, w = (ring.Radius + ring.InnerRadius) / 2, ring.Radius - ring.InnerRadius
      local c = ring.Color3
      for i = 0, 23 do
        local a = i * math.pi * 2 / 24
        local cf = R.CFrame.new(p.Position + R.Vector3.new(math.cos(a) * rm, 0, math.sin(a) * rm)) * R.CFrame.Angles(0, -a, 0)
        parts[#parts + 1] = { k = "Block", z = { w, ring.Height, rm * math.pi * 2 / 24 * 1.08 }, f = { cf:GetComponents() }, pl = true,
          c = { math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5) }, t = ring.Transparency, m = "SmoothPlastic" }
      end
    end
    if p:IsA("BasePart") and p.Transparency < 0.97 then
      local ok, pos = pcall(function() return p.Position end)
      if ok and (pos - focus).Magnitude < radius and p.Size.X < 400 and p.Size.Z < 400 then
        local k = p.ClassName
        if k == "Part" then k = p.Shape.Name end
        local c = p.Color
        parts[#parts + 1] = { k = k, z = { p.Size.X, p.Size.Y, p.Size.Z }, f = { p.CFrame:GetComponents() }, pl = true,
          c = { math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5) }, t = p.Transparency, m = p.Material.Name }
      end
    end
  end
  step = step or 8
  for gx = focus.X - radius, focus.X + radius, step do
    for gz = focus.Z - radius, focus.Z + radius, step do
      local h, col, mat = ground(gx, gz)
      if h then parts[#parts + 1] = { k = "Block", z = { step, 1, step }, f = { gx, h - 0.5, gz, 1, 0, 0, 0, 1, 0, 0, 0, 1 }, c = col, t = 0, m = mat or "Ground" } end
    end
  end
  local vs = cam.ViewportSize
  local f = assert(io.open(path, "w"))
  f:write(enc({ vw = vs.X, vh = vs.Y, fov = cam.FieldOfView, gy = focus.Y, real = true, cam = { cam.CFrame:GetComponents() }, parts = parts }))
  f:close()
  return #parts
end

---------------------------------------------------------------- 首都

T.runUntil(function() return C.cap ~= nil and C.capReady end, 200, 0.1)
check(C.cap ~= nil, "首都的存档到了（新档）")
check(C.capReady and C.scene == "capital", "进服就在首都")
T.runUntil(function() return titleGui == nil or not titleGui.Enabled end, 6, 0.1)
check(titleGui ~= nil and not titleGui.Enabled, "首都铺好以后标题页淡出了")
local CD = C.CD
local capRoot = R.workspace:FindFirstChild("RtsCapital")
local bldFolder = capRoot and capRoot:FindFirstChild("Blds")
check(bldFolder and #bldFolder:GetChildren() == #C.cap.blds, "首都的楼都拼出来了（" .. (bldFolder and #bldFolder:GetChildren() or 0) .. " 座）")
local lob = R.localPlayer.PlayerGui:FindFirstChild("RtsLobby")
check(lob and lob.Enabled, "新玩家：建国窗弹出来了")
local found = T.findButton("^建国$")
check(found ~= nil, "有「建国」按钮")
if dump then dump(T, me, shotDir .. "/00_nation.json", true) end
for _, d in ipairs(lob:GetDescendants()) do
  if d.ClassName == "TextBox" then d.Text = "沙盘测试国" end
end
if found then T.press(found) end
T.runUntil(function() return C.cap and C.cap.name ~= "" end, 10, 0.1)
check(C.cap.name == "沙盘测试国", "国名存进首都（" .. tostring(C.cap.name) .. "）")
local capHud = R.localPlayer.PlayerGui:FindFirstChild("RtsCapitalHud")
check(capHud and capHud.Enabled, "首都的指挥台界面显示着")
-- 盖一座公寓楼（点卡片进摆放、再直接发命令：模拟器里不好点地面）
local nB0 = #C.cap.blds
R.as("client", function() C.capStartPlace("housing") end)
R.run(0.5)
check(C.capPlace and C.capPlace.key == "housing", "点了建造卡就进摆放")
capCmd("build", "housing", 8, 8)
T.runUntil(function() return #C.cap.blds == nB0 + 1 end, 10, 0.1)
check(#C.cap.blds == nB0 + 1, "首都盖了公寓楼")
R.run(2)
check(#bldFolder:GetChildren() == #C.cap.blds, "新楼也拼出来了（升起来的动画走完）")
capCmd("build", "house", 17, 9)
R.run(0.5)
check(#C.cap.blds == nB0 + 1, "压在大道上的不让盖")
R.as("client", function() C.capSetSel(C.cap.blds[1].id) end)
R.run(0.3)
check(T.findButton("^出征$") ~= nil, "有「出征」按钮")
if dump then
  dump(T, me, shotDir .. "/01_capital.json", true)
  -- 首都的 3D：镜头对着国家大厦
  local CDm = C.CD
  local cols = { Grass = { 86, 98, 62 }, LeafyGrass = { 82, 94, 58 }, Sand = { 172, 160, 130 }, Rock = { 112, 108, 102 }, Ground = { 104, 90, 72 } }
  R.run(1)
  print("  首都 3D 场景零件：" .. sceneShot(shotDir .. "/02_capital.scene.json", C.camFocus or V3(CDm.OX, CDm.GY, CDm.OZ), 230, function(x, z)
    local h = C.capH(x, z)
    if h < 21 then return 21, { 52, 88, 80 }, "Glass" end
    local inPlot = math.max(math.abs(x - CDm.OX), math.abs(z - CDm.OZ)) <= CDm.HALF + 4
    return h, inPlot and cols.Grass or cols.LeafyGrass, "Grass"
  end, 8))
end
-- 三代装备（首都科技树）的模型都拼得起来：两个阵营 × 三代 × 五种 × 两型
do
  local bad, nModels, total = {}, 0, 0
  R.as("client", function()
    for _, camp in ipairs({ "west", "east" }) do
      for g = 1, 3 do
        for _, slot in ipairs(CD.GEN_SLOTS) do
          for uid = 0, 1 do
            local okP, m = pcall(function() return C.unitPreview(slot, camp, uid, { [slot] = g }) end)
            local n = 0
            if okP and m then
              for _, d in ipairs(m:GetDescendants()) do if d:IsA("BasePart") then n = n + 1 end end
              m:Destroy()
            end
            nModels = nModels + 1
            total = total + n
            if not okP or n < 6 then bad[#bad + 1] = camp .. "/" .. g .. "/" .. slot .. "/" .. uid .. "(" .. tostring(okP and n or m) .. ")" end
          end
        end
      end
    end
  end)
  check(#bad == 0, "三代装备的模型都拼得起来（" .. nModels .. " 个，" .. total .. " 块" .. ((#bad > 0) and ("；不行的：" .. table.concat(bad, " ")) or "") .. "）")
end
-- 第六十七包：所有兵种（新的步兵、侦察车、导弹车、火炮、近防炮、侦察 / 运输直升机、无人机、攻击机、轰炸机）两个阵营各两型都拼得起来
do
  local bad, nModels, total = {}, 0, 0
  R.as("client", function()
    for _, camp in ipairs({ "west", "east" }) do
      for key in pairs(S.D.U) do
        for uid = 0, 1 do
          local okP, m = pcall(function() return C.unitPreview(key, camp, uid) end)
          local n = 0
          if okP and m then
            for _, d in ipairs(m:GetDescendants()) do if d:IsA("BasePart") then n = n + 1 end end
            m:Destroy()
          end
          nModels = nModels + 1
          total = total + n
          if not okP or n < 6 then bad[#bad + 1] = camp .. "/" .. key .. "/" .. uid .. "(" .. tostring(okP and n or m) .. ")" end
        end
      end
    end
  end)
  check(#bad == 0, "所有兵种的模型都拼得起来（" .. nModels .. " 个，" .. total .. " 块" .. ((#bad > 0) and ("；不行的：" .. table.concat(bad, " ")) or "") .. "）")
end
-- 出征
T.press(T.findButton("^出征$"))
R.run(0.3)
local btn = T.findButton("^开战$")
check(btn ~= nil, "出征窗有「开战」")
if dump then dump(T, me, shotDir .. "/03_sortie.json", true) end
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
-- 第八十五包：第一局（新档，没打过）新手引导默认开着：左上角「目标」第一步选中建设车
local guideGui = R.localPlayer.PlayerGui:FindFirstChild("RtsGuide")
local function guideTitle()
  for _, d in ipairs(guideGui and guideGui:GetDescendants() or {}) do
    if d.ClassName == "TextLabel" and d.TextSize == 15 then return d.Text end
  end
  return ""
end
check(guideGui ~= nil and guideGui.Enabled and C.guideStep and C.guideStep() == 1, "第一局有新手引导（第 " .. tostring(C.guideStep and C.guideStep()) .. " 步）")
check(string.find(guideTitle(), "选中建设车", 1, true) ~= nil, "第一步：选中建设车（" .. guideTitle() .. "）")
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
T.runUntil(function() return C.guideStep and C.guideStep() == 3 end, 6, 0.1)
check(C.guideStep and C.guideStep() == 3, "引导：选中、展开都打了勾，到了第三步造发电厂（" .. guideTitle() .. "）")
do
  local c = C.uiCards and C.uiCards.power
  check(c ~= nil and c.btn:FindFirstChild("GuideMark") ~= nil and C.tab == "eco", "引导：发电厂那张卡描了一圈、页签翻到了经济")
end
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
-- 精炼厂（第八十五包：引导第四步）
cmd("queue", "refinery", 1)
T.runUntil(function() local m = C.meState return m and m.q and m.q.bld and m.q.bld[1] and m.q.bld[1].r end, 20, 1 / 10)
placeNear("refinery")
R.run(3)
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
T.runUntil(function() return C.guideStep and C.guideStep() == 8 end, 10, 0.1)
check(C.guideStep and C.guideStep() == 8, "引导：发电厂、精炼厂、兵营、训兵、下命令都打了勾，到了第八步造车辆厂和坦克（" .. guideTitle() .. "）")
check(v1 and v1.ring ~= nil, "选中的有选中圈")
do
  local a = v1 and v1.ring and v1.ring:FindFirstChildOfClass("CylinderHandleAdornment")
  check(a ~= nil and a.InnerRadius > 0 and a.InnerRadius < a.Radius and a.Adornee == v1.ring and v1.ring.Transparency == 1,
    "选中圈是一道细环（挖空的圆柱装饰），不是实心圆盘")
end
-- 界面：卡片有 3D 小图
local cards = 0
for _, d in ipairs(hud:GetDescendants()) do if d:IsA("ViewportFrame") then cards = cards + 1 end end
check(cards >= 6, "建造卡有 3D 小图（" .. cards .. " 个）")
if dump then
  dump(T, me, shotDir .. "/04_hud.json", true)
  -- 镜头对着自己的基地
  C.camJump(hq.x + 20, hq.z + 30)
  C.cam.tdist, C.cam.dist = 120, 120
  R.run(1)
  local map = C.map
  local COL = { LeafyGrass = { 90, 100, 62 }, Ground = { 108, 94, 74 }, Sand = { 178, 164, 132 }, Rock = { 112, 108, 100 }, Asphalt = { 62, 62, 64 },
    Pavement = { 148, 144, 136 }, Mud = { 84, 72, 58 }, Slate = { 96, 94, 90 }, Cobblestone = { 132, 126, 116 } }
  print("  3D 场景零件：" .. sceneShot(shotDir .. "/05_base.scene.json", C.camFocus, 260, function(x, z)
    local i, j = S.D.toCell(x, z)
    if not S.D.inMap(i, j) then return nil end
    local h = map.cellH[map.idx(i, j)]
    local mname = map.surfaceMat(2 * i, 2 * j)
    local col = COL[mname] or { 110, 110, 100 }
    if h < 21 then col = { 52, 88, 80 } h = 21 mname = "Glass" end
    return h, col, (mname == "LeafyGrass") and "Grass" or mname
  end, 8))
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
---------------------------------------------------------------- 打完：带回首都、回首都

do
  local fundsBefore = C.cap.funds
  local function copy(t) local o = {} for i, v in ipairs(t) do o[i] = v end return o end
  for _, b in ipairs(copy(S.blist)) do if b.owner == 2 then S.removeBuilding(b, 1) end end
  for _, u in ipairs(copy(S.ulist)) do if u.owner == 2 then S.removeUnit(u, 1) end end
  T.runUntil(function() return C.phase == "over" end, 15, 0.1)
  check(C.phase == "over", "赢了，一局打完")
  R.run(1)
  local okText = false
  for _, t in ipairs(T.texts("带回首都")) do okText = true end
  check(okText, "结算页写着带回首都的资金、科技点")
  if dump then dump(T, me, shotDir .. "/06_over.json", true) end
  local home = T.findButton("^回首都$")
  check(home ~= nil, "结算页有「回首都」")
  if home then T.press(home) end
  T.runUntil(function() return C.scene == "capital" and C.capReady and C.phase == "lobby" end, 200, 0.1)
  check(C.scene == "capital" and C.capReady, "回到首都，城重新拼好了")
  check(C.phase == "lobby", "服务器回到大厅阶段")
  check(C.cap.st and C.cap.st.games == 1 and C.cap.st.wins == 1, "战绩记上了（一局一胜）")
  check(C.cap.funds > fundsBefore + 2000, "奖励进了国库（" .. math.floor(fundsBefore) .. " → " .. math.floor(C.cap.funds) .. "）")
  check(R.workspace:FindFirstChild("RtsWorld") == nil or #R.workspace.RtsWorld:GetChildren() == 0, "沙盘的景物收掉了")
  local hud = R.localPlayer.PlayerGui:FindFirstChild("RtsHud")
  check(hud == nil or not hud.Enabled, "沙盘的指挥台界面关了")
end
-- 每帧花多少（模拟器）
local tt = {}
for k, v in pairs(C.perfT or {}) do tt[#tt + 1] = string.format("%s %.2f", k, v * 1000) end
table.sort(tt)
print("  每帧（毫秒，模拟器）：" .. table.concat(tt, "  "))
check(#R.errors == 0, "没有脚本报错" .. ((#R.errors > 0) and ("：" .. tostring(R.errors[1])) or ""))
T.summary()

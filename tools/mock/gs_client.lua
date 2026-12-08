-- 大战略（模拟器）：客户端——首都里点「大战略」→ 开局、铺地图（地形按国色、省界国界、城市、林子）→ 部队牌 → 选中、下命令（箭头）→
--   界面各页（国策、研究、生产、建设、军队 + 编制编辑、外交、法令）点得动、服务器收到 → 悬停说明、点省 → 回首都
--   python3 tools/mock/run.py tools/mock/gs_client.lua [shot=目录]（截图：<目录>/gs_*.json 界面、gs_*.scene.json 3D）
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3 = T.R, T.V3
local check = T.check
local shotDir = TEST_ARGS:match("shot=(%S+)")
T.rts = true
T.boot()
local S = T.S
local X = S and S.gs
check(X ~= nil and X.start ~= nil, "大战略的服务器起来了")
if not X then T.summary() return end
local errs0 = #R.errors
local me = T.join("P1", 7001, true)
R.run(1)
local C = T.C and (T.C.rtsC or T.C)
if C and not C.cmd and T.C.rtsC then C = T.C.rtsC end
check(C ~= nil and C.gsBegin ~= nil, "大战略的客户端模块起来了")
if not C or not C.gsBegin then T.summary() return end
local dump = shotDir and dofile(MOCK_DIR .. "/uidump.lua")

-- 有字的按钮（卡片上的字在按钮里面的 TextLabel 上）
local function findByLabel(pattern)
  for _, d in ipairs(me.PlayerGui:GetDescendants()) do
    if d.ClassName == "TextButton" and T.visible(d) then
      if d.Text ~= "" and d.Text:find(pattern) then return d end
      for _, c in ipairs(d:GetChildren()) do
        if c.ClassName == "TextLabel" and c.Text:find(pattern) then return d end
      end
    end
  end
end
local function press(pattern)
  local b = findByLabel(pattern)
  if b then T.press(b) end
  R.run(0.2)
  return b
end
local function asClient(f, ...)
  local a = table.pack(...)
  R.as("client", function() f(table.unpack(a, 1, a.n)) end)
end

---------------------------------------------------------------- 首都 → 大战略

T.runUntil(function() return C.cap ~= nil and C.capReady end, 200, 0.1)
check(C.capReady and C.scene == "capital", "进服在首都")
local lob = me.PlayerGui:FindFirstChild("RtsLobby")
for _, d in ipairs(lob and lob:GetDescendants() or {}) do
  if d.ClassName == "TextBox" then d.Text = "大战略测试国" end
end
local nb = T.findButton("^建国$")
if nb then T.press(nb) end
T.runUntil(function() return C.cap and C.cap.name ~= "" end, 10, 0.1)
local sb = T.findButton("^大战略$")
check(sb ~= nil, "首都右栏有「大战略」按钮")
if not sb then T.summary() return end
local t0 = os.clock()
R.voxelMats = {}   -- 首都的地形里有 Grass（城里的草地）：只看大战略写的
T.press(sb)
T.runUntil(function() return C.scene == "strat" and C.gsWorldReady end, 300, 0.25)
check(C.scene == "strat" and C.gsWorldReady, string.format("点了就开局、切到大战略、地图铺好了（模拟器 %.1f 秒）", os.clock() - t0))
local GS = C.gs
local n = X.player and X.N[X.player]
check(n and n.player == me and GS.you == X.player, "玩家有自己的国家：" .. tostring(n and n.name) .. "（国名用首都的：" .. tostring(n and n.name == "大战略测试国") .. "）")
check(GS.map and #GS.map.P == #X.map.P, "客户端按种子算出同一张图（" .. (GS.map and #GS.map.P or 0) .. " 个省）")
check(not (C.capReady) and R.workspace:FindFirstChild("RtsCapital") == nil, "首都的东西收掉了")

-- 地形、线、城市、林子
local wf = R.workspace:FindFirstChild("GsWorld")
local function count(f, name)
  local c = 0
  for _, d in ipairs(f and f:GetDescendants() or {}) do if (not name or d.Name == name) and d:IsA("BasePart") then c = c + 1 end end
  return c
end
local nProv = count(wf and wf:FindFirstChild("ProvLines"))
local nNat = count(wf and wf:FindFirstChild("NatLines"))
local nBld = count(wf and wf:FindFirstChild("Deco"), "Bld")
local nAll = count(wf)
print(string.format("  地图零件：共 %d（省界 %d、国界 %d、城市的楼 %d）；写体素 %d 个", nAll, nProv, nNat, nBld, R.voxelsWritten or 0))
check(nProv > 200 and nNat > 50 and nBld > 40, "省界、国界、城市都有")
check(nAll < 14000, "零件不太多（" .. nAll .. "）")
local mats = R.voxelMats or {}
check((mats.Water or 0) > 0 and (mats.Mud or 0) > 0 and (mats.Ground or 0) > 0 and not mats.Grass, "地形：海水、各国的材质（没有会长草叶的 Grass）")
-- 第七十包：一国一种天然材质（没有混凝土、铺路砖、砖墙、木板、卵石）；地形颜色 = 自然色和国色按镜头远近插
local seenMat, badMat = {}, 0
local FAKE = { Concrete = true, Pavement = true, Brick = true, WoodPlanks = true, Cobblestone = true, Grass = true }
for nid in pairs(GS.nats) do
  local mt = C.gsNatMat(nid).Name
  if seenMat[mt] or FAKE[mt] then badMat = badMat + 1 end
  seenMat[mt] = true
end
check(badMat == 0, "十二国各一种天然的地形材质（不对的 " .. badMat .. "）")
local function cdist(a, b) return math.abs(a.R - b.R) + math.abs(a.G - b.G) + math.abs(a.B - b.B) end
local col1 = R.workspace.Terrain:GetMaterialColor(C.gsNatMat(1))
check(cdist(col1, C.gsNatTerrainColor(1, C.gsTint)) < 0.02, string.format("1 号国的地形颜色按镜头远近（国色浓淡 %.2f）", C.gsTint or -1))
asClient(function() C.cam.dist, C.cam.tdist = 250, 250 end)
R.run(0.4)
local tNear, cNear = C.gsTint, R.workspace.Terrain:GetMaterialColor(C.gsNatMat(1))
asClient(function() C.cam.dist, C.cam.tdist = 1900, 1900 end)
R.run(0.4)
local tFar, cFar = C.gsTint, R.workspace.Terrain:GetMaterialColor(C.gsNatMat(1))
local nc = C.gsColor(1)
check(tNear < 0.05 and tFar > 0.95 and cdist(cFar, nc) < cdist(cNear, nc), string.format("拉近是自然色、拉远是国色（%.2f → %.2f）", tNear or -1, tFar or -1))
local labels = wf and wf:FindFirstChild("Labels")
check(labels and #labels:GetChildren() >= 10, "城市名牌（" .. (labels and #labels:GetChildren() or 0) .. "）")

---------------------------------------------------------------- 跑起来：部队牌

X.paused = false
X.speed = 3
R.run(2)
local groups = C.gsGroups
local own, other = 0, 0
for _, g in pairs(groups) do if g.nat == GS.you then own = own + 1 else other = other + 1 end end
check(own > 0 and other > 10, "部队牌：自己的 " .. own .. " 叠、别国的 " .. other .. " 叠")
local ctrF = me.PlayerGui:FindFirstChild("GsCounters")
check(ctrF and #ctrF:GetChildren() >= own + other, "牌子在 PlayerGui 里（能点）")
check(GS.hour > 0 and GS.me ~= nil, "日期在走（" .. C.gsDate() .. "）、自己国家的细节到了")
-- 拉近了有 3D 小模型
asClient(function()
  local cp = C.gsProvPos(n.capProv)
  C.camJump(cp.X, cp.Z)
  C.cam.dist, C.cam.tdist = 260, 260
end)
R.run(0.5)
local models = 0
for _, g in pairs(groups) do if g.model then models = models + 1 end end
check(models > 0, "拉近了：部队牌旁边有 3D 小模型（" .. models .. " 个）")

-- 选中自己的一叠、往相邻的自己的省走
local g0 = nil
for _, g in pairs(groups) do if g.nat == GS.you and not g.moving and (not g0 or g.prov < g0.prov) then g0 = g end end
asClient(function() C.gsClickGroup(g0) end)
R.run(0.2)
local nsel = 0
for _ in pairs(C.gsSel) do nsel = nsel + 1 end
check(nsel == #g0.list, "点自己的部队牌：选中这一叠（" .. nsel .. " 个师）")
local selP = T.findButton("^停下$")
check(selP ~= nil, "右下：选中的师面板")
local to = nil
for _, q in ipairs(X.map.P[g0.prov].nbl) do if X.provCtrl[q] == X.player and not to then to = q end end
if to then
  asClient(function() C.gsMoveTo(to) end)
  R.run(1.2)
  local ok = 0
  for id in pairs(C.gsSel) do
    local d = X.divs[id]
    if d and ((d.path[1] == to) or d.prov == to) then ok = ok + 1 end
  end
  check(ok == nsel, "右键：选中的师都往 " .. to .. " 号省走（" .. ok .. "/" .. nsel .. "）")
  local ar = R.workspace:FindFirstChild("GsArrows")
  check(ar and #ar:GetChildren() > 0, "地图上画了行军箭头")
end
-- 点省：左下面板
asClient(function() C.gsSelectProv(n.capProv) end)
R.run(0.3)
check(#T.texts("胜利点") > 0 and findByLabel("^%+民用工厂$") ~= nil, "点自己的省：左下面板（胜利点、建筑、能直接盖）")
local cons0 = #n.cons
press("^%+民用工厂$")
R.run(0.6)
check(#n.cons == cons0 + 1, "左下面板点「+民用工厂」：排进建设队列")

---------------------------------------------------------------- 各页

X.paused = true
local function openP(id)
  asClient(function() C.gsOpenPanel(id) end)
  R.run(0.4)
end
-- 国策
openP("focus")
check(#T.texts("国家发展纲要") > 0, "国策：树出来了")
if dump then dump(T, me, shotDir .. "/gs_focus.json", true) end
press("国家发展纲要")
R.run(0.4)
check(n.focus and n.focus.key == "plan", "点国策：开始做「国家发展纲要」")
-- 研究
openP("tech")
check(#T.texts("^空$") > 0, "研究：空的研究格")
press("^模块化步枪$")
R.run(0.4)
local hasInf = false
for i = 1, n.nslots do if n.slots[i] and n.slots[i].key == "inf1" then hasInf = true end end
check(hasInf, "点研究卡：放进空的研究格")
if dump then dump(T, me, shotDir .. "/gs_tech.json", true) end
-- 生产
openP("prod")
check(#T.texts("军用工厂") > 0 and #T.texts("步兵武器") > 0, "生产：生产线列出来了")
local nl = #n.lines
local f1 = n.lines[1].fac
press("^−$")
R.run(0.6)
check(n.lines[1].fac == f1 - 1, "生产线点「−」：少排一座工厂（" .. f1 .. " → " .. n.lines[1].fac .. "）")
press("^%+$")
R.run(0.6)
check(n.lines[1].fac == f1, "再点「+」：排回去（" .. n.lines[1].fac .. "）")
press("^%+ 生产线$")
press("^反坦克导弹$")
R.run(0.6)
check(#n.lines == nl + 1, "新开一条生产线")
-- 建设
openP("cons")
check(#T.texts("民用工厂") > 0, "建设：队列")
press("^军用工厂$")
R.run(0.3)
check(C.gsBuildKind == "mil", "建设：选了「军用工厂」进建设模式")
local outl = R.workspace.GsWorld:FindFirstChild("Outline_build")
check(outl and #outl:GetChildren() > 0, "建设模式：能盖的地方描绿边")
asClient(function() C.gsBuildKind = nil C.emit("gsBuildMode", nil) end)
-- 军队
openP("army")
check(#T.texts("步兵师") > 0, "军队：编制列表")
local tr0 = #n.training
press("^训练$")
R.run(0.6)
check(#n.training == tr0 + 1, "点「训练」：开训一个师")
if dump then dump(T, me, shotDir .. "/gs_army.json", true) end
-- 编制编辑
press("^新编制$")
R.run(0.3)
check(C.gsEditor.root.Visible, "新编制：编辑窗打开")
if dump then dump(T, me, shotDir .. "/gs_editor.json", true) end
local nt = 0
for _ in pairs(n.tpls) do nt = nt + 1 end
press("^保存$")
R.run(0.6)
local nt2 = 0
for _ in pairs(n.tpls) do nt2 = nt2 + 1 end
check(nt2 == nt + 1, "保存：多了一个编制")
-- 外交
openP("dip")
check(#T.texts("世界紧张度") > 0, "外交：各国列表")
local jb = T.findButton("^战争理由$")
check(jb ~= nil, "有不在同一阵营的国家可以准备战争理由")
if jb then
  n.pp = 200
  T.press(jb)
  R.run(0.6)
  check(n.justify ~= nil, "点「战争理由」：开始准备")
end
-- 法令
openP("law")
check(#T.texts("征兵法") > 0 and #T.texts("现行") >= 2, "法令：两种法令、现行的标出来")
n.pp = 200
press("部分动员")
R.run(0.6)
check(n.lawE == 2, "点「部分动员」：经济法换了")
openP(nil)

-- 悬停说明
asClient(function()
  C.gsTip = function() return "测试说明" end
end)
R.run(0.4)
check(#T.texts("测试说明") > 0, "鼠标旁的说明框")
asClient(function() C.gsTip = nil end)

---------------------------------------------------------------- 截图

if dump then
  X.paused = false
  R.run(1.5)
  asClient(function()
    local cp = C.gsProvPos(n.capProv)
    C.camJump(cp.X, cp.Z)
    C.cam.dist, C.cam.tdist = 900, 900
  end)
  R.run(0.6)
  dump(T, me, shotDir .. "/gs_overview.json", true)
  -- 3D：镜头附近的零件 + 地形（每 8 格一块，颜色 = 控制它的国家的材质颜色；海 = 水色）
  local function enc(v)
    local t = type(v)
    if t == "number" then return string.format("%.3f", v) elseif t == "string" then return string.format("%q", v) elseif t == "boolean" then return tostring(v) end
    if v == nil then return "null" end
    local isArr = #v > 0
    local out = {}
    if isArr then for _, x in ipairs(v) do out[#out + 1] = enc(x) end return "[" .. table.concat(out, ",") .. "]" end
    for k, x in pairs(v) do out[#out + 1] = string.format("%q", tostring(k)) .. ":" .. enc(x) end
    return "{" .. table.concat(out, ",") .. "}"
  end
  local function shot(path, radius, step)
    local cam = R.workspace.CurrentCamera
    local focus = C.camFocus
    local parts = {}
    local function addPart(p)
      if p:IsA("BasePart") and p.Transparency < 0.97 and p.Name ~= "Ocean" then
        local pos = p.Position
        if (pos - focus).Magnitude < radius then
          local k = p.ClassName
          if k == "Part" then k = p.Shape.Name end
          local c = p.Color
          parts[#parts + 1] = { k = k, z = { p.Size.X, p.Size.Y, p.Size.Z }, f = { p.CFrame:GetComponents() }, pl = true,
            c = { math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5) }, t = p.Transparency, m = p.Material.Name }
        end
      end
    end
    for _, d in ipairs(R.workspace:GetDescendants()) do addPart(d) end
    -- 地形：高度网格（每 step 格一个点；和写体素同一套规则：国家的材质、雪顶、沙滩、沼泽水洼、海）——渲染器按三角面平滑着色
    local n = math.floor(2 * radius / step) + 1
    local x0, z0 = focus.X - radius, focus.Z - radius
    -- 高度：海里是海底（渲染器按水面那条等高线把三角形切开：岸线是平滑的）；wd：海 = 水深、陆 = −1、沼泽水洼 = −2
    local hs, mi, wd, pal, palIdx = {}, {}, {}, {}, {}
    local terr = R.workspace.Terrain
    local seaY = nil
    for j = 0, n - 1 do
      for i = 0, n - 1 do
        local h, mat, kind, depth = C.gsSurface(x0 + i * step, z0 + j * step)
        local idx = palIdx[mat]
        if not idx then
          local c = (mat == "Water") and terr.WaterColor or terr:GetMaterialColor(R.Enum.Material[mat])
          pal[#pal + 1] = { mat, math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5) }
          idx = #pal
          palIdx[mat] = idx
        end
        if kind == "sea" then seaY = h end
        hs[#hs + 1] = (kind == "sea") and (h - depth) or h
        mi[#mi + 1] = idx
        wd[#wd + 1] = (kind == "sea") and depth or ((kind == "puddle") and -2 or -1)
      end
    end
    local vs = cam.ViewportSize
    local f = assert(io.open(path, "w"))
    f:write(enc({ vw = vs.X, vh = vs.Y, fov = cam.FieldOfView, gy = focus.Y, real = true, fogD = 4200, cam = { cam.CFrame:GetComponents() }, parts = parts,
      terrain = { x0 = x0, z0 = z0, step = step, n = n, h = hs, m = mi, w = wd, pal = pal, sea = seaY } }))
    f:close()
    return #parts, n * n
  end
  print(string.format("  3D（远）零件 %d、地形点 %d", shot(shotDir .. "/gs_far.scene.json", 1400, 12)))
  asClient(function()
    local cp = C.gsProvPos(n.capProv)
    C.camJump(cp.X, cp.Z)
    C.cam.dist, C.cam.tdist = 240, 240
  end)
  R.run(0.8)
  dump(T, me, shotDir .. "/gs_near.json", true)
  print(string.format("  3D（近）零件 %d、地形点 %d", shot(shotDir .. "/gs_near.scene.json", 420, 4)))
end

---------------------------------------------------------------- 回首都

local hb = T.findButton("^回首都$")
check(hb ~= nil, "顶栏有「回首都」")
if hb then T.press(hb) end
T.runUntil(function() return C.scene == "capital" and C.capReady end, 120, 0.2)
check(C.scene == "capital" and C.capReady, "回到首都，首都重新铺好")
check(X.paused == true and X.on, "这一局在服务器上暂停着留着")
local gw = R.workspace:FindFirstChild("GsWorld")
check(gw and #gw:GetChildren() == 0, "大战略的地图收掉了")
-- 再点大战略：接着这一局
local sb2 = T.findButton("^大战略$")
if sb2 then T.press(sb2) end
T.runUntil(function() return C.scene == "strat" and C.gsWorldReady end, 300, 0.25)
check(C.scene == "strat" and C.gsWorldReady and X.player and X.N[X.player].player == me, "再点「大战略」：接着刚才那一局")

local newErr = #R.errors - errs0
check(newErr == 0, "没有脚本报错（" .. newErr .. "）")
for i = errs0 + 1, math.min(#R.errors, errs0 + 8) do print("    " .. tostring(R.errors[i])) end
T.summary()

-- 铁冠（模拟器）：开一场仗，客户端从头跑到尾：python3 tools/mock/run.py tools/mock/med_client.lua [max=150]
--   造一个「导入过」的民兵模型（MeshPart + 照 MedAnim 静止姿势搭的骨头，模拟导入器：米 → 格 ×(1/0.28)、整体转 180°、原点不在零件中心），
--   看：认出骨架（缩放 3.57、朝向）、骨头的世界位置和自己按动作数据算的正向运动学对得上；没导入的兵种用零件拼的人也在动；
--   大厅 → 布阵 → 开打 → 近战事件触发动作（出手 / 挡 / 倒下）→ 箭在飞 → 兵团卡、头顶小旗在刷新 → 打完出结算；没有脚本报错
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check
local V3, CF = T.V3, T.CF
local MAXT = tonumber(TEST_ARGS:match("max=(%d+)")) or 150
T.med = true
local K = 1 / 0.28
T.preBoot = function()
  local RSx = R.services.ReplicatedStorage
  local AN = R.require(RSx:FindFirstChild("MedAnim"))
  local sk = AN.sk.men
  local m = R.Instance.new("Model")
  m.Name = "levy_a"
  local mp = R.Instance.new("MeshPart")
  mp.Name = "K_levy_a"
  mp.Size = V3(2, 6.4, 1.2)
  mp.CFrame = CF(300, 5, -200) * R.CFrame.Angles(0, 0.7, 0)
  mp.Parent = m
  local rootCF = CF(0.2, -3.25, 0.1) * R.CFrame.Angles(0, math.pi, 0)
  local bones = {}
  for i, name in ipairs(sk.bones) do
    local r = sk.rest[i]
    local b = R.Instance.new("Bone")
    b.Name = name
    local cf = R.CFrame.new(r[1] * K, r[2] * K, r[3] * K, r[4], r[5], r[6], r[7])
    local p = sk.parent[i]
    if p == 0 then
      b.CFrame = rootCF * cf
      b.Parent = mp
    else
      b.CFrame = cf
      b.Parent = bones[p]
    end
    bones[i] = b
  end
  m.Parent = R.workspace
end
local G = T.boot()
local S = T.S
-- 事件编号两边对得上（客户端 Troops 的表和服务器 S.KIND）
do
  local src = io.open(SRC_DIR .. "/StarterPlayer/StarterPlayerScripts/Client/Med/Troops.lua"):read("a")
  local list = src:match("local KIND = (%b{})")
  local names = {}
  for n in list:gmatch('"(%w+)"') do names[#names + 1] = n end
  local ok = true
  for k, v in pairs(S.KIND or {}) do
    if names[v] ~= k then ok = false print("  事件编号不一致：", k, v, names[v]) end
  end
  check(ok and #names > 10, "客户端事件编号跟服务器一致")
end
check(S ~= nil, "服务器起来了")
local imp = R.services.ReplicatedStorage:FindFirstChild("Imported")
check(imp and imp:FindFirstChild("Med") and imp.Med:FindFirstChild("levy_a") ~= nil, "导入的民兵模型收进了 Imported.Med.levy_a")
local pl = T.join("Lord", 1, true)
local C = T.C and (T.C.medC or (T.C.buildTroops and T.C))
check(C ~= nil, "客户端起来了")
if not C then T.summary() return end
C.noTerrain = true
check(T.visible and #T.texts("开 战") >= 1, "大厅有「开战」按钮（房主）")
R.as("client", function() C.cmd("setup", { side = 1, level = 2, size = 1 }) end)
R.run(0.3)
R.as("client", function() C.cmd("begin") end)
R.run(1.0)
check(S.phase == "deploy", "服务器进了布阵")
check(C.phase == "deploy" and C.units ~= nil, "客户端收到布阵、建好了兵团")
local nU, nS, nBones, nParts = 0, 0, 0, 0
local boneSoldier
for _, u in pairs(C.units or {}) do
  nU = nU + 1
  for _, s in ipairs(u.soldiers) do
    nS = nS + 1
    if s.rig.kind == "bones" then
      nBones = nBones + 1
      boneSoldier = boneSoldier or s
    else
      nParts = nParts + 1
    end
  end
end
print(string.format("兵团 %d、士兵 %d（导入的骨骼模型 %d、零件拼的 %d）", nU, nS, nBones, nParts))
check(nU == #S.D.ARMY * 2, "兵团数对")
check(nS == #S.soldiers, "士兵数跟服务器一样")
check(nBones > 0 and nParts > 0, "导入的民兵用骨骼模型、别的用零件拼的")
local bind = C.template("levy_a")
check(bind and math.abs(bind.k - K) < 0.01, string.format("认出缩放（%.3f 格 / 米）", bind and bind.k or -1))
local nId = 0
if bind then
  for i, o in pairs(bind.conv.ob) do if o then nId = nId + 1 end end
end
check(bind and nId == 0, "每根骨头的轴向跟数据一致（导入只差整体转向）")
-- 开打
R.as("client", function() C.cmd("ready") end)
T.runUntil(function() return S.phase == "battle" end, 8, 0.1)
check(S.phase == "battle", "开打了")
-- 全军进攻最近的敌兵团（跑步）
local function attackAll()
  R.as("client", function()
    local ids = {}
    for id, u in pairs(C.units) do if u.side == 1 and u.alive > 0 then ids[#ids + 1] = id end end
    C.select(ids, false)
    for _, id in ipairs(ids) do
      local u = C.units[id]
      local x, z = C.unitPos(u)
      local best, bd
      for _, e in pairs(C.units) do
        if e.side == 2 and e.alive > 0 then
          local ex, ez = C.unitPos(e)
          if ex then
            local d = (ex - x) ^ 2 + (ez - z) ^ 2
            if not bd or d < bd then best, bd = e, d end
          end
        end
      end
      if best then C.order({ id }, { k = "attack", target = best.id, run = true }) end
    end
  end)
end
attackAll()
local sawAtk, sawDie, sawArrow, maxBones = false, false, false, 0
local handErr = nil
local errs0 = #R.errors
local t0 = os.clock()
local lastOrder = 0
local tt = 0
while tt < MAXT and S.phase == "battle" do
  R.run(0.1, 0.1)
  tt = tt + 0.1
  if tt - lastOrder > 20 then lastOrder = tt attackAll() end
  for _, s in pairs(C.sold) do
    local a = s.st.act
    if a then
      if a.clip:match("^atk") or a.clip == "spear_thrust" then sawAtk = true end
      if a.clip:match("^die") or a.clip:match("^knock") then sawDie = true end
    end
  end
  if C.stats.bones > maxBones then maxBones = C.stats.bones end
  -- 骨骼模型：手的世界位置 = 自己按数据算的正向运动学
  if boneSoldier and boneSoldier.alive and boneSoldier.mcf and not handErr and tt > 2 then
    local rig = boneSoldier.rig
    local sk = rig.sk
    local W = {}
    for b = 1, sk.n do
      local rl = sk.restL[b]
      local rest = R.CFrame.new(rl.Position * rig.k) * rl.Rotation
      local d = (rig.pose and rig.pose[b]) or R.CFrame.new()
      local loc = rest * d
      local p = sk.parent[b]
      W[b] = (p > 0) and (W[p] * loc) or loc
    end
    local hb = sk.idx.hand_r
    local want = boneSoldier.mcf * rig.g2m * W[hb].Position
    local got = rig.refs[hb].TransformedWorldCFrame.Position
    handErr = (want - got).Magnitude
  end
end
print(string.format("客户端跑了 %.0f 秒游戏时间（CPU %.1f 秒），一帧最多写 %d 根骨头；服务器：斩 %d/%d、放箭 %d/%d", tt, os.clock() - t0, maxBones,
  S.stats[1].killed, S.stats[2].killed, S.stats[1].shot, S.stats[2].shot))
sawArrow = (S.stats[1].shot + S.stats[2].shot) > 0
check(handErr ~= nil and handErr < 0.05, string.format("骨骼模型的手跟动作数据对得上（差 %.4f 格）", handErr or -1))
check(sawAtk, "近战出手播了攻击动作")
check(sawDie, "有人倒下（倒地动作停在最后一帧）")
check(sawArrow, "有人放箭")
check(maxBones > 200, "每帧在写骨头 / 摆零件（" .. maxBones .. "）")
local cards = T.texts("/ ")
check(#cards >= 5, "底下的兵团卡在（" .. #cards .. " 张）")
-- 收尾：把敌人全打死，看结算
for _, s in ipairs(S.soldiers) do
  if s.u.side == 2 and s.alive then S.kill(s, nil) end
end
T.runUntil(function() return C.phase == "over" end, 5, 0.1)
check(C.phase == "over", "打完了（客户端收到结算）")
check(#T.texts("大 捷") >= 1, "结算：大捷")
R.as("client", function() C.cmd("again") end)
R.run(0.5)
check(C.phase == "lobby", "回到大厅")
check(#R.errors == errs0, "没有脚本报错" .. ((#R.errors > errs0) and ("：" .. tostring(R.errors[errs0 + 1])) or ""))
T.summary()

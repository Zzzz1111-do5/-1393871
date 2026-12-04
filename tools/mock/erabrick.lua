-- 爆反逐块切割（模拟器）：python3 tools/mock/run.py tools/mock/erabrick.lua
--   用户 12-03「精准识别我们的坦克的建模等每一块爆反等精确位置然后把那一块建模单独截取 然后做出爆反效果」：
--   tools/models/erasplit.py 把 T-72B3、T-90M、T-80U、BMPT、M1A2 SEPv2 原模型上的爆反一块块切成单独的网格块
--   ① 数据对得上：EraMeta 里自带的每一行都带块号 / 组，ImportedMeta 里有那一块（Body_E<n> / Turret_E<n>）、那一组（…_G<组>），被切过的原块有剩余块顶替
--   ② 服务器：对着某一块打一发破甲弹只炸那一块；相邻的块还在
--   ③ 客户端（导入了切过的模型）：平时只多几块合成的组；一块被炸——那一组换成一块块的、被炸的那块不在、底下留熏黑；同组再炸一块只藏那一块；
--      飞出去的是那一块本身（G.eraBrickFx）
--   ④ 真车没有爆反的同模型型号（T-72A）：切出来的爆反块不画
--   ⑤ 没重新导入（Studio 里还是切之前的旧块）：照旧画旧块，炸了补焦黑的残壳，不报错
--   ⑥ 爆反位置串：新写法 "+"，只数不是自带的格；老串作废照出厂
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check

T.wtMode = true
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
if G.botsClear then G.botsClear() end
local me = T.join("P1", 8437, true)
T.runUntil(function() return G.round ~= nil end, 30)
T.leaveMenu()
T.runUntil(function() return G.round.phase == "battle" end, 200, 1 / 10)
R.run(1)
local RS = R.services.ReplicatedStorage
local VD = R.require(RS:FindFirstChild("VehDefs"))
local TM = R.require(RS:FindFirstChild("TankMods"))
local IM = R.require(RS:FindFirstChild("ImportedMeta"))
local EM = R.require(RS:FindFirstChild("EraMeta"))
local e0 = #R.errors
local C = R.Gs.client or T.C

print("① 数据：每块自带的爆反都有自己的网格块、所在的组")
local WANT = { t72b3 = 81, t90m = 50, t80u = 45, bmpt = 36, m1a2dc = 64 }
for key, want in pairs(WANT) do
  local L, info = EM[key], IM.m[key]
  local n, bad, groups = 0, {}, {}
  local seen = {}
  for i, b in ipairs(L and L.b or {}) do
    local own = false
    for _, z in ipairs(L.own or {}) do if z == b[17] then own = true end end
    if own then
      n = n + 1
      local ek, eg = b[19], b[20]
      local pre = (b[1] == "t") and "Turret" or "Body"
      local bp = ek and info.parts[pre .. "_E" .. tostring(ek)]
      local gp = eg and info.parts[pre .. "_G" .. tostring(eg)]
      local nl = math.sqrt(b[5] * b[5] + b[6] * b[6] + b[7] * b[7])
      if not (type(ek) == "number" and type(eg) == "string" and bp and bp.k == "era" and bp.ek == ek and bp.eg == eg and gp and gp.k == "erag"
        and math.abs(nl - 1) < 0.01 and b[11] > 0.3 and b[12] > 0.3 and not seen[ek]) then
        bad[#bad + 1] = i
      end
      if ek then seen[ek] = true end
      if eg then groups[eg] = (groups[eg] or 0) + 1 end
    end
  end
  local ng, big = 0, 0
  for _, c in pairs(groups) do ng = ng + 1 big = math.max(big, c) end
  check(n == want and #bad == 0, string.format("%s：自带 %d 块（应为 %d），每块都有网格块和组（不对的 %d 块）；%d 组，最大的一组 %d 块", key, n, want, #bad, ng, big))
  -- 被切过的原块：有剩余块（…x）顶替，或者整块都是爆反（由组顶替）
  local repOk, nrep = true, 0
  for name, p in pairs(info.parts) do
    if p.k == "erag" then
      for _, old in ipairs(p.rep or {}) do
        nrep = nrep + 1
        local x = info.parts[old .. "x"]
        if x and not (x.rep and x.rep[1] == old) then repOk = false end
        if not info.parts[old] then repOk = false end   -- 原块的元数据留着（没重新导入的照旧用）
      end
      if not p.rep or #p.rep == 0 then repOk = false end
    end
  end
  check(repOk and nrep > 0, key .. "：切过的原块都有顶替它的新块，原块的元数据留着")
end
-- 99A、96 的模型上没有爆反块的网格：还是按网格估的（没有块号）
for _, key in ipairs({ "ztz99a2", "ztz96" }) do
  local any = false
  for _, b in ipairs(EM[key].b) do if b[19] then any = true end end
  check(not any, key .. "：模型上没有一块块的爆反网格，还是按网格估（没切）")
end

print("② 服务器：对着一块打，只炸那一块")
local Map = G.Map
local tp = Map.POINTS and Map.POINTS[1] or { x = 0, z = 0 }
local bx, bz = tp.x + 60, tp.z + 60
T.fakeImport("t72b3")
local d = VD.get("t72b3")
local ve = G.newVehicle("atk", "t72b3", G.vehBaseAt(d, bx, bz, V3(0, 0, -1)))
R.run(0.5)
local E = ve and ve.era
check(E ~= nil and E.n >= 81, "T-72B3 带爆反（" .. tostring(E and E.n) .. " 格）")
local function cfOf(e, i)
  local base = e.root.CFrame * CF(0, -e.def.H / 2, 0)
  return TM.blockCF(e.era.L, e.era.L.b[i], base, e.ty or 0, 1)
end
local function firstOf(e, zone, skip)
  for i, b in ipairs(e.era.L.b) do
    if b[17] == zone and b[19] and not e.era.dead[i] and i ~= skip then return i end
  end
end
local rpg = { kind = "rkt", dmg = 110, splash = 4 }
-- 镜头挪到车旁边（离得远了客户端不画飞出去的块）
local cam = R.services.Workspace.CurrentCamera
if cam then cam.CFrame = CF(ve.root.CFrame.Position + V3(18, 8, -22)) end
local gi = E and firstOf(ve, "gl")
local eg = gi and E.L.b[gi][20]
if gi then
  local cf = cfOf(ve, gi)
  local left0 = E.left
  local m = G.eraBlast(cf.Position + cf.ZVector * 2.5, rpg, -cf.ZVector)
  R.run(0.2)
  check(m and m[ve] ~= nil and E.dead[gi] == true and left0 - E.left == 1, "对着首上第 " .. gi .. " 格打一发火箭弹：炸掉的就是这一格，只炸一格")
  local ex = ve.model:GetAttribute("EraX")
  check(ex == tostring(gi), "模型属性 EraX = " .. tostring(ex))
end

print("③ 客户端：那一组换成一块块的，被炸的那块飞出去")
R.run(1.0)
local v = C.viewById and C.viewById(ve.id)
local M = v and v.M
check(M ~= nil and M.eraG ~= nil and M.eraSpawn ~= nil, "车模建好了，认得切出来的爆反")
if M and M.eraG and gi then
  local ng = 0
  for _ in pairs(M.eraG) do ng = ng + 1 end
  check(ng >= 7 and ng <= 12, "平时只多几块合成的组（" .. ng .. " 组）")
  local Gp = M.eraG[eg]
  local inGroup, shown, hiddenMerged = 0, 0, true
  for i, ce in pairs(M.era) do
    if ce.eg == eg then
      inGroup = inGroup + 1
      local vis = false
      for _, p in ipairs(ce.parts) do if p.Transparency < 0.5 then vis = true end end
      if vis then shown = shown + 1 end
    end
  end
  for _, mp in ipairs(Gp and Gp.parts or {}) do if mp.Transparency < 0.5 then hiddenMerged = false end end
  check(Gp and Gp.split == true and hiddenMerged, "被炸的那一组（" .. tostring(eg) .. "）：合成的那块藏起来了")
  check(M.era[gi].blown == true and #M.era[gi].parts == 0 and shown == inGroup - 1, string.format("这一组 %d 块里剩下的 %d 块各自画出来，被炸的那块不在", inGroup, shown))
  -- 别的组没动：合成块还在、没拆开
  local otherSplit = 0
  for g2, x in pairs(M.eraG) do if g2 ~= eg and x.split then otherSplit = otherSplit + 1 end end
  check(otherSplit == 0, "别的组没拆开")
  check((C.eraBrickFx or 0) >= 1 and (C.eraFxCount or 0) >= 1, "飞出去的是那一块本身（" .. tostring(C.eraBrickFx) .. " 次）")
  -- 同组再炸一块：只藏那一块
  local g2i = nil
  for i, b in ipairs(E.L.b) do
    if b[20] == eg and not E.dead[i] then g2i = i break end
  end
  local nParts = #M.parts
  if g2i then
    local cf = cfOf(ve, g2i)
    G.eraBlast(cf.Position + cf.ZVector * 2.5, rpg, -cf.ZVector)
    R.run(0.6)
    local hid = true
    for _, p in ipairs(M.era[g2i].parts) do if p.Transparency < 0.5 then hid = false end end
    check(E.dead[g2i] == true and M.era[g2i].blown == true and hid, "同组再炸第 " .. g2i .. " 格：只把那一块藏起来")
    check(#M.parts - nParts <= 6, "没有再整组重建（零件只多了那一块的残片 " .. (#M.parts - nParts) .. " 个）")
  end
  -- 侧裙的块（后面是车体侧面的橡胶裙板）：换一组打
  local si = firstOf(ve, "sk")
  if si then
    local cf = cfOf(ve, si)
    G.eraBlast(cf.Position + cf.ZVector * 2.5, rpg, -cf.ZVector)
    R.run(0.6)
    local sg = E.L.b[si][20]
    check(E.dead[si] == true and M.eraG[sg] and M.eraG[sg].split == true and M.era[si].blown == true, "侧面第 " .. si .. " 格（" .. tostring(sg) .. " 组）也照样拆开")
  end
end

print("④ 真车没有爆反的同模型型号不画这些块")
local dA = VD.get("t72a")
if dA then
  local va = G.newVehicle("def", "t72a", G.vehBaseAt(dA, bx + 40, bz, V3(0, 0, -1)))
  R.run(1.0)
  local vv = C.viewById and C.viewById(va.id)
  local MA = vv and vv.M
  local n = 0
  for _, it in ipairs(MA and MA.parts or {}) do
    if string.find(it[1].Name, "__Body_G", 1, true) or string.find(it[1].Name, "__Turret_G", 1, true) or string.find(it[1].Name, "_E%d") then n = n + 1 end
  end
  local ng = 0
  for _ in pairs(MA and MA.eraG or {}) do ng = ng + 1 end
  check(MA ~= nil and va.era == nil and n == 0 and ng == 0, "T-72A：没有爆反，车模上也不画 T-72B3 的那些块（画了 " .. n .. " 块）")
  G.removeEnt(va)
end
-- T-80B（借 T-80U 的模型）：侧裙板本身那几组照画（不然裙板缺一截），炮塔、首上的爆反不画
T.fakeImport("t80u")
local dB = VD.get("t80b")
if dB then
  local vb = G.newVehicle("def", "t80b", G.vehBaseAt(dB, bx + 80, bz, V3(0, 0, -1)))
  R.run(1.0)
  local vv = C.viewById and C.viewById(vb.id)
  local MB = vv and vv.M
  local sk, other = 0, 0
  for _, it in ipairs(MB and MB.parts or {}) do
    local nm = it[1].Name
    if string.find(nm, "__Body_Gsk", 1, true) then sk = sk + 1
    elseif string.find(nm, "__Body_G", 1, true) or string.find(nm, "__Turret_G", 1, true) then other = other + 1 end
  end
  check(MB ~= nil and sk == 2 and other == 0, string.format("T-80B：侧裙板照画（%d 组），炮塔 / 首上的爆反不画（%d 块）", sk, other))
  G.removeEnt(vb)
end

print("⑤ 没重新导入（只有切之前的旧块）：照旧")
do
  local key = "bmpt"
  local info = IM.m[key]
  local imp = RS:FindFirstChild("Imported")
  local vf = imp:FindFirstChild("Veh")
  local old = vf:FindFirstChild(key)
  if old then old:Destroy() end
  local f = R.Instance.new("Folder")
  f.Name = key
  local n = 0
  for name, p in pairs(info.parts) do
    if p.k ~= "era" and p.k ~= "erag" and not (string.sub(name, -1) == "x" and p.rep) then
      local b = R.Instance.new("MeshPart")
      b.Name = "V_" .. key .. "__" .. name
      b.Size = V3(p.s[1], p.s[2], p.s[3])
      b.Parent = f
      n = n + 1
    end
  end
  f.Parent = vf
  local dP = VD.get("bmpt")
  local vp = G.newVehicle("atk", "bmpt", G.vehBaseAt(dP, bx - 40, bz, V3(0, 0, -1)))
  R.run(1.0)
  local vv = C.viewById and C.viewById(vp.id)
  local MP = vv and vv.M
  local hasOld = false
  for _, it in ipairs(MP and MP.parts or {}) do if it[1].Name == "V_bmpt__Body_2" then hasOld = true end end
  local ng = 0
  for _ in pairs(MP and MP.eraG or {}) do ng = ng + 1 end
  check(MP ~= nil and hasOld and ng == 0, "BMPT 只有旧块：照旧画旧的 Body_2（带着爆反），没有合成的组")
  local EP = vp.era
  local si = EP and firstOf(vp, "sk")
  if si then
    local cf = cfOf(vp, si)
    local n0 = #MP.parts
    G.eraBlast(cf.Position + cf.ZVector * 2.5, rpg, -cf.ZVector)
    R.run(0.6)
    check(EP.dead[si] == true and MP.era[si].blown == true and #MP.parts > n0, "炸掉一块：照老办法罩一层焦黑的残壳（多了 " .. (#MP.parts - n0) .. " 个零件）")
  end
end

print("⑥ 爆反位置串")
do
  local L = TM.eraOf("m1a2")
  local opt, cells = nil, {}
  for i, b in ipairs(L.b) do
    if not TM.own(L, b) then opt = opt or i cells[i] = true break end
  end
  local s = TM.epOf("m1a2", cells)
  local back = TM.epCells("m1a2", s)
  local same = back ~= nil and back[opt] == true
  local nb = 0
  for _ in pairs(back or {}) do nb = nb + 1 end
  check(string.sub(s, 1, 1) == "+" and same and nb == 1, "新写法来回一致：" .. s)
  check(TM.epCells("m1a2", "AAAB") == nil and TM.epCells("m1a2", "-") == nil, "老的串（没有 +）作废")
  local on = TM.cellsOn("m1a2", { ep = "AAAB" })
  local def = TM.cellsOn("m1a2", {})
  local eq = true
  for i in pairs(on) do if not def[i] then eq = false end end
  for i in pairs(def) do if not on[i] then eq = false end end
  check(eq, "老的串照出厂贴")
  local m2 = TM.clean("m1a2", { ep = s })
  check(m2.ep == s, "整理以后不变：" .. tostring(m2.ep))
end

R.run(0.5)
local errs = {}
for i = e0 + 1, #R.errors do errs[#errs + 1] = tostring(R.errors[i]) end
check(#errs == 0, "没有报错：" .. table.concat(errs, " | "))
T.summary()

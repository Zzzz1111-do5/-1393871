-- 美国直升机（用户 12-01「给美再做些直升机」「黑鹰也做一下」）：python3 tools/mock/run.py tools/mock/usheli.lua
--   ① 科技树：美国直升机树有 AH-64A、RAH-66、AH-64D、AH-1Z（攻击），OH-58D、MH-60L DAP（多用途）；型号表里都有、有名字，挂的武器、机炮都有名字
--   ② 假装导入了原模型：AH-1Z / OH-58D / RAH-66 用自己的原模型，AH-64A / D 借 AH-64E、DAP 借 UH-60；AH-1Z / RAH-66 机头炮塔拆出来了
--      （炮的耳轴 gunPiv）；DAP 补画了左边短翼下的 M230 炮舱（addParts）
--   ③ 每一型出击、坐进去：机炮打得出去（DAP、OH-58D 的固定炮顺着机头打、从短翼 / 挂架那里出膛；炮塔炮朝准心），挂的第一样弹打得出去
--   ③b AH-1Z 炮塔随动：拧开以后按转速追回鼠标环；平显上有鼠标环、炮塔十字（12-03）
--   ④ OH-58D 开吊舱：镜头在桅顶瞄准球那里（旋翼上面）
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3, CF, Enum = T.R, T.V3, T.CF, T.Enum
local check = T.check

local IDS = { "ah64a", "rah66", "ah64d", "ah1z", "oh58d", "mh60l" }
local G = T.boot()
G.fortsHold = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
local RS = R.services.ReplicatedStorage
local IA = R.require(RS:FindFirstChild("ImportedAir"))
local AD = R.require(RS:FindFirstChild("AirDefs"))
local TT = R.require(RS:FindFirstChild("TechTree"))
local keyOf = {}
for _, id in ipairs(IDS) do
  local d = AD.get(id)
  local k = d and (IA.alias[id] or (d.like and IA.alias[d.like]))
  if k then
    keyOf[id] = (k:gsub("~$", ""))
    T.fakeImportAir(keyOf[id])
  end
end
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 8803, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 60)
local P = G.P[me]
P.team = "atk"
me.Team = G.TEAM.atk
me.Neutral = false
me:SetAttribute("Side", "atk")
G.pushOne(P)
R.run(1)
local C = T.C
G.allowInfantry = true
if C.menuShown and C.menuShown() then C.menuEnter() end
T.actAs(me, "deploy", "rifle", "base")
R.run(2)
check(P.alive and me.Character ~= nil, "出生了")
if not me.Character then T.summary() return end

print("① 科技树、名字")
for _, id in ipairs(IDS) do
  local d = AD.get(id)
  local it = TT.byVeh and TT.byVeh[id]
  check(d ~= nil and d.kind == "heli", id .. "：型号表里有、是直升机")
  check(it ~= nil and it.nat == "us" and it.branch == "heli", id .. "：在美国直升机树里（" .. tostring(it and it.key) .. "）")
  local nm = C.T("veh." .. id)
  check(nm ~= nil and nm ~= "veh." .. id, id .. "：有名字（" .. tostring(nm) .. "）")
  if d then
    local ws = { d.gun }
    for _, s in ipairs(d.st or {}) do for _, w in ipairs(s.opts or {}) do table.insert(ws, w) end end
    for _, w in ipairs(ws) do
      check(AD.W[w] ~= nil and C.T("aw." .. w) ~= "aw." .. w, id .. "：武器 " .. w .. " 有定义、有名字（" .. tostring(C.T("aw." .. w)) .. "）")
    end
  end
end

print("② 原模型")
local AM = R.require(R.services.StarterPlayer:FindFirstChild("StarterPlayerScripts"):FindFirstChild("Client"):FindFirstChild("AirModels"))
for _, id in ipairs(IDS) do
  local d = AD.get(id)
  local load = {}
  for i, s in ipairs(d.st or {}) do load[i] = s.opts[1] end
  local M = AM.build(d, "atk", load)
  check(M and M.imported == keyOf[id], id .. "：用原模型 " .. tostring(keyOf[id]) .. "（" .. tostring(M and M.imported) .. "）")
  if id == "ah1z" or id == "rah66" then
    check(M and M.gunPiv ~= nil, id .. "：机头炮塔拆出来了（炮的耳轴 " .. tostring(M and M.gunPiv) .. "）")
  end
  if id == "mh60l" then
    local n = 0
    for _, p in ipairs(M and M.model and M.model:GetDescendants() or {}) do
      if p:IsA("BasePart") and p.Material == Enum.Material.Metal and math.abs(p.Color.R * 255 - 52) < 2 and math.abs(p.Color.G * 255 - 54) < 2 then n = n + 1 end
    end
    check(n >= 2, "MH-60L DAP：补画了 M230 炮舱（" .. n .. " 块）")
  end
  local nst = 0
  for _, list in pairs(M and M.stores or {}) do if #list > 0 then nst = nst + 1 end end
  check(nst == #(d.st or {}), string.format("%s：%d 个挂点都挂上了弹（%d）", id, #(d.st or {}), nst))
  if M and M.model then M.model:Destroy() end
end

print("③ 出击、开炮、打弹")
local shots = {}
local launch0 = G.launch
G.launch = function(s)
  s.pos0, s.vel0 = s.pos, s.vel   -- 发射那一刻的位置、速度（检查的时候炮弹早飞出去几百格了）
  table.insert(shots, s)
  return launch0(s)
end
local A2 = G.Map.AFIELD2
for n, id in ipairs(IDS) do
  local d = AD.get(id)
  local x, z = A2.x + 260 + n * 70, A2.z - A2.wid / 2 - 220
  local gy = G.airSurface(x, z)
  local load = {}
  for i, s in ipairs(d.st or {}) do load[i] = s.opts[1] end
  local e = G.spawnAircraft("atk", id, CF(x, gy + 6, z), load, P)
  check(e ~= nil, id .. "：出击了")
  if e then
    me.Character:PivotTo(CF(x + 24, gy + 3.5, z))
    R.run(0.2)
    T.act("enterVeh", e.id)
    R.run(1)
    local st = C.fly
    check(P.vehicle == e and st ~= nil and st.d.id == id, id .. "：坐进去了")
    if st then
      -- 机炮：按住扳机 0.5 秒
      e.testDrive = true   -- 试驾（没开战也能打：服务器看 testDrive，客户端看模型的 TestDrive 属性）
      e.model:SetAttribute("TestDrive", true)
      local n0 = #shots
      e.aim = (e.root.CFrame * CF(0, -6, -400)).Position
      e.trig = true
      R.run(0.5)
      e.trig = false
      local gs = {}
      for i = n0 + 1, #shots do if shots[i].kind == "shell" and shots[i].w and shots[i].w.id == d.gun then table.insert(gs, shots[i]) end end
      check(#gs > 0, string.format("%s：机炮 %s 打出去了 %d 发", id, d.gun, #gs))
      if #gs > 0 then
        local s = gs[1]
        local fwd = e.root.CFrame.LookVector
        local dir = s.vel0.Unit
        local w = AD.W[d.gun]
        local o = s.pos0 - dir * 2   -- 出膛的位置（服务器从炮口往前 2 格放第一发）
        local lo = e.root.CFrame:PointToObjectSpace(o)
        if not w.turret then
          check(dir:Dot(fwd) > 0.97, string.format("%s：固定炮顺着机头打（偏 %.1f°）", id, math.deg(math.acos(math.min(1, dir:Dot(fwd))))))
          check((lo - d.gunPos).Magnitude < 4, string.format("%s：从 %s 那里出膛（离炮口 %.1f 格）", id, id == "mh60l" and "左边短翼下的炮舱" or "挂架上的机枪吊舱", (lo - d.gunPos).Magnitude))
        else
          local want = (e.aim - o).Unit
          check(dir:Dot(want) > 0.98, string.format("%s：炮塔朝准心打（偏 %.1f°）", id, math.deg(math.acos(math.min(1, dir:Dot(want))))))
        end
      end
      -- 第一个挂点的弹
      local wid = d.st and d.st[1] and d.st[1].opts[1]
      if wid then
        for i, w in ipairs(st.wl or {}) do if w == wid then st.wi = i end end
        local n1 = #shots
        st.missile = true
        R.run(0.15)
        st.missile = false
        R.run(0.4)
        local got = 0
        for i = n1 + 1, #shots do if shots[i].w and shots[i].w.id == wid then got = got + 1 end end
        check(got > 0, string.format("%s：挂的 %s 打出去了（%d）", id, wid, got))
      end
      if id == "ah1z" and st.ty then   -- 12-03「给直升机加一个鼠标环 机枪随动」：炮塔按转速追鼠标环，不是一下子对上
        local want = st.ty
        st.ty = want - 80
        R.run(0.2)
        local back = st.ty - (want - 80)
        check(back > 8 and back < 30, string.format("AH-1Z：炮塔被拧开 80° 以后 0.2 秒转回来 %.0f°（每秒约 90°，不是一下子）", back))
        R.run(1.2)
        check(math.abs(st.ty - want) < 3, string.format("1.4 秒后追上鼠标环（差 %.1f°）", math.abs(st.ty - want)))
        local gx, mr
        for _, dd in ipairs(me.PlayerGui:GetDescendants()) do
          if dd.Name == "HeliGunRet" then gx = dd end   -- 12-03 起直升机的鼠标环、机炮准星由战雷式平显画（WtFlight）
          if dd.Name == "HeliAim" then mr = dd end
        end
        check(gx and gx.Visible and mr and mr.Visible, "平显上有鼠标环和机炮准星（落在弹着点上）")
      end
      if id == "oh58d" then
        print("④ OH-58D 吊舱从桅顶瞄准球看出去")
        C.flyEO(true)
        R.run(0.3)
        local cam = R.services.Workspace.CurrentCamera
        local lc = e.root.CFrame:PointToObjectSpace(cam.CFrame.Position)
        check((lc - d.eoPos).Magnitude < 2.5 and lc.Y > d.rotor.hub.Y, string.format("OH-58D：吊舱镜头在旋翼上面的瞄准球那里（高 %.1f，旋翼 %.1f）", lc.Y, d.rotor.hub.Y))
        C.flyEO(false)
        R.run(0.2)
      end
      T.remoteAs(me, "Drive", { op = "exit" })   -- 下来，走去坐下一架
      R.run(0.5)
    end
  end
end
G.launch = launch0

T.summary()

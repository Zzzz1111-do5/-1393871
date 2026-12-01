-- 发动机后段的精细模型（models/air/aft.glb，AirModels.lua aftAsset / aftBuild）装得对不对（模拟器）：
--   python3 tools/mock/run.py tools/mock/aftnoz.lua [ids=f16,j16,…]
--   用户 12-01「发动机不要加那个红色的贴片了 非常出戏」「你需要把他当成一个非常精细的建模去做」
--   「他这个加热里面的纹路其实是发动机出火的位置以及部件被烧红的位置造成的」「我这版里面没有热浪」。
--   假装 Studio 里导入了原模型和 aft.glb，每型放一架，让客户端拼出来，直接拿 AM.pose 摆油门看：
--   ① 整套喷口的机型（F-16C、歼-16、歼-20、F-15C）：每台发动机 外罩 1 + 调节片 24，内调节片开加力往外张；喷口里面那一套都在原模型喷口里、
--      在原模型自己那层东西前面；不再有发光圆片（热芯、内壁）、零件拼的涡轮
--   ② 只换喷口里面那一套的机型（米格-29、苏-57、歼-6）：没有外罩 / 调节片；同样塞在原模型喷口里
--   ③ 没有加力的（轰-6K、A-10C）：没有火焰稳定器、喷油杆；原模型自己有尾锥的（轰-6K）不另画尾锥
--   ④ 烧红的块：军推以下稳定器、筒壁全透明，尾锥一点暗红；开加力稳定器黄白、筒壁 / 尾锥烧红，喷口里的灯亮、两圈火在发粒子
--   ⑤ 热浪：油门过三成是玻璃材质、透明度大于 1（只剩折射）、Highlight 开着，绕轴在转；开加力时接在火舌后面，镜头在正后方时收掉
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check

local FULL = { f16 = true, j16 = true, j20 = true, f15 = true }   -- 整套喷口
local NOAB = { h6k = true, a10c = true }
local IDS = { "f16", "j16", "j20", "f15", "mig29", "su57", "j6", "h6k", "a10c" }
local ids0 = TEST_ARGS:match("ids=([%w_,]+)")
if ids0 then
  IDS = {}
  for s in ids0:gmatch("[^,]+") do IDS[#IDS + 1] = s end
end

local G = T.boot()
G.fortsHold = true
G.Config.Bots.minPerTeam = 0
local RS = R.services.ReplicatedStorage
local IA = R.require(RS:FindFirstChild("ImportedAir"))
local keyOf = {}
for _, id in ipairs(IDS) do
  local k = IA.alias[id]
  if k then
    keyOf[id] = (k:gsub("~$", ""))
    T.fakeImportAir(keyOf[id])
  end
end
local nAft = T.fakeImportAir("aft")
check(nAft > 30, "元数据里有后段模型（" .. nAft .. " 块）")
local AT = IA.m.aft.aft
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 8621, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 30)
local P = G.P[me]
P.picked = true
local C = T.C
if C.menuShown and C.menuShown() then C.menuEnter() end
T.actAs(me, "deploy", "rifle", "base")
R.run(1.5)
T.runUntil(function() return G.round.phase == "battle" end, 90)
local AD = R.require(RS:FindFirstChild("AirDefs"))
local AM = C.airModels
check(AM ~= nil and AM.pose ~= nil, "客户端的 AirModels 拿得到")
local hrp = P.char:FindFirstChild("HumanoidRootPart")
local cam = R.workspace.CurrentCamera

local function viewOf(em)
  for em2, v in pairs(C.views or {}) do if em2 == em and v.M then return v end end
end

local dx = 0
for _, id in ipairs(IDS) do
  local d = AD.get(id)
  local key = keyOf[id]
  print(string.format("—— %s（原模型 %s，%s）", id, tostring(key), FULL[id] and "整套喷口" or "只换喷口里面"))
  if not d or not key then
    check(false, id .. " 没有定义或原模型")
  else
    dx = dx + 120
    local x, z = hrp.Position.X + 80 + dx, hrp.Position.Z + 120
    local gy = G.airSurface(x, z)
    local e = G.spawnAircraft(P.team, id, CF(x, gy + d.gearH + 0.5, z), nil, P)
    R.run(1.2)
    local v = e and viewOf(e.model)
    check(v ~= nil and v.M ~= nil, id .. "：客户端拼出来了")
    if v and v.M then
      local M = v.M
      local cf = v.cf
      local inv = cf:Inverse()
      local O = M.imp and M.imp.O or V3(0, 0, 0)
      local I = M.imp and M.imp.info or {}
      local nozs = {}
      for _, nz in ipairs(I.noz or {}) do nozs[#nozs + 1] = { x = nz[1], y = nz[2], z = nz[3], r = nz[4], deep = nz[5], cdeep = nz[6] } end
      local function mpos(p) return inv * p.Position - O end   -- 原模型坐标
      local function nearestNoz(q)
        local best, bd = nil, math.huge
        for _, n in ipairs(nozs) do
          local dd = math.sqrt((q.X - n.x) ^ 2 + (q.Y - n.y) ^ 2)
          if dd < bd then best, bd = n, dd end
        end
        return best, bd
      end
      local nEng = #nozs
      local now = 100
      local function pose(thr, camOff)
        local base = cf * CF(nozs[1].x, nozs[1].y + O.Y, nozs[1].z)
        cam.CFrame = R.CFrame.lookAt((base * CF(camOff)).Position, base.Position)
        now = now + 0.5
        AM.pose(M, cf, { thr = thr, gear = 1, spinJ = now * 3 }, now)
      end
      local SIDE, REAR = V3(60, 6, 4), V3(0.5, 2, 70)
      pose(95, SIDE)
      -- 收集后段模型的块
      local got, old, haze, ctl = {}, {}, {}, {}
      for _, it in ipairs(M.items) do
        local n = tostring(it.p and it.p.Name or "")
        local g = n:match("^A_aft__(%a+)%d*_%d+$")
        if g then
          got[g] = got[g] or {}
          table.insert(got[g], it)
        end
        if it.core then old[#old + 1] = "热芯圆片" end
        if it.wall then old[#old + 1] = "内壁圆片" end
        if it.holder then old[#old + 1] = "零件拼的稳定器" end
        if it.ghaze then haze[#haze + 1] = it end
        if it.aft then ctl[#ctl + 1] = it end
      end
      local function cnt(g) return got[g] and #got[g] or 0 end
      check(cnt("Liner") == nEng and cnt("Turbine") == nEng and cnt("Struts") == nEng, string.format("%s：每个喷口里一套筒壁 / 支板 / 涡轮（%d 个喷口，筒壁 %d）", id, nEng, cnt("Liner")))
      check(#old == 0, id .. "：不再垫发光圆片、不拼零件稳定器" .. ((#old > 0) and ("（还有 " .. table.concat(old, "、", 1, math.min(#old, 4)) .. "）") or ""))
      check(#ctl == nEng, string.format("%s：每台一个管烧红的零件（%d）", id, #ctl))
      -- ① ② 喷口
      if FULL[id] then
        check(cnt("Shroud") == nEng and cnt("OF") == nEng * 12 and cnt("IP") == nEng * 12,
          string.format("%s：每台外罩 1 + 外调节片 12 + 内调节片 12（%d / %d / %d）", id, cnt("Shroud"), cnt("OF"), cnt("IP")))
        check(#M.tvc == nEng * 25, string.format("%s：喷口的块都记着（%d）", id, #M.tvc))
        local pet = got.IP and got.IP[1]
        if pet then
          local function axisDist() local q = mpos(pet.p) local _, rr = nearestNoz(q) return rr end
          pose(95, SIDE)
          local r0 = axisDist()
          pose(130, SIDE)
          local r1 = axisDist()
          print(string.format("  内调节片离喷口轴：军推 %.3f → 满加力 %.3f 格", r0, r1))
          check(r1 > r0 + 0.02, id .. "：开加力内调节片往外张")
        end
      else
        check(cnt("Shroud") == 0 and cnt("OF") == 0 and cnt("IP") == 0, id .. "：原模型自己的喷口留着（没有外罩、调节片）")
      end
      -- 喷口里面那一套：在原模型喷口里、在它自己那层东西前面
      local bad = {}
      for _, g in ipairs({ "Liner", "Holder", "Spray", "Cone", "Struts", "Turbine", "HolderGlow", "ConeGlow", "LinerGlow" }) do
        for _, it in ipairs(got[g] or {}) do
          local q = mpos(it.p)
          local n, rr = nearestNoz(q)
          local half = math.max(it.p.Size.X, it.p.Size.Y) / 2
          if rr > 0.12 * n.r then bad[#bad + 1] = string.format("%s 偏离喷口轴 %.2f", g, rr) end
          if half > n.r * 1.02 then bad[#bad + 1] = string.format("%s 比喷口粗（半径 %.2f，喷口 %.2f）", g, half, n.r) end
          local front = q.Z - it.p.Size.Z / 2   -- 最靠里的那一头
          if n.deep and n.z - front > n.deep then bad[#bad + 1] = string.format("%s 伸到原模型自己那层后面（往里 %.2f，那层 %.2f）", g, n.z - front, n.deep) end
          if not FULL[id] and q.Z + it.p.Size.Z / 2 > n.z + 0.02 then bad[#bad + 1] = string.format("%s 露到喷口外面 %.2f", g, q.Z + it.p.Size.Z / 2 - n.z) end
        end
      end
      check(#bad == 0, id .. "：喷口里面那一套都在原模型喷口里" .. ((#bad > 0) and ("（" .. table.concat(bad, "；", 1, math.min(#bad, 4)) .. "）") or ""))
      -- ③ 有没有加力
      if NOAB[id] then
        check(cnt("Holder") == 0 and cnt("Spray") == 0 and cnt("HolderGlow") == 0 and cnt("LinerGlow") == 0, id .. "：没有加力——没有火焰稳定器、喷油杆")
      else
        check(cnt("Holder") == nEng and cnt("Spray") == nEng and cnt("HolderGlow") == nEng and cnt("LinerGlow") == nEng, string.format("%s：每台有火焰稳定器、喷油杆和烧红的壳（%d）", id, cnt("Holder")))
      end
      local ownCone = nozs[1].cdeep ~= nil
      check(cnt("Cone") == (ownCone and 0 or nEng), string.format("%s：尾锥 %d 个%s", id, cnt("Cone"), ownCone and "（原模型自己有尾锥，不另画）" or ""))
      -- 涡轮在转
      do
        local tb = got.Turbine and got.Turbine[1]
        if tb then
          pose(60, SIDE)
          local a0 = inv * tb.p.CFrame
          pose(60, SIDE)
          local a1 = inv * tb.p.CFrame
          check((a0.Position - a1.Position).Magnitude < 0.01 and a0.RightVector:Dot(a1.RightVector) < 0.999, id .. "：涡轮绕喷口的轴转")
        end
      end
      -- ④ 烧红的块
      if not NOAB[id] then
        local A = ctl[1].aft
        local hg, lg, cg = got.HolderGlow[1].p, got.LinerGlow[1].p, got.ConeGlow and got.ConeGlow[1] and got.ConeGlow[1].p
        pose(40, SIDE)
        check(hg.Transparency == 1 and lg.Transparency == 1 and (cg == nil or cg.Transparency == 1), id .. "：慢车——喷口里都是冷的金属（烧红的壳全透明）")
        pose(98, SIDE)
        check(hg.Transparency == 1 and lg.Transparency == 1, id .. "：军推——稳定器、筒壁不亮")
        if cg then check(cg.Transparency < 0.75 and cg.Transparency > 0.4, string.format("%s：军推——尾锥一点暗红（透明度 %.2f）", id, cg.Transparency)) end
        check(A.light ~= nil and A.light.Enabled == false, id .. "：军推——喷口里的灯关着")
        for _ = 1, 3 do pose(130, SIDE) end
        print(string.format("  满加力：稳定器 %.2f、筒壁 %.2f、尾锥 %s，灯 %.1f，火圈 %s / %s 颗每秒", hg.Transparency, lg.Transparency, cg and string.format("%.2f", cg.Transparency) or "—",
          A.light.Brightness, tostring(A.rings[1].pe.Rate), tostring(A.rings[2] and A.rings[2].pe.Rate)))
        check(hg.Material == R.Enum.Material.Neon and hg.Transparency < 0.2, string.format("%s：满加力——稳定器的槽烧得黄白（透明度 %.2f）", id, hg.Transparency))
        check(lg.Transparency < 0.6 and (cg == nil or cg.Transparency < 0.45), id .. "：满加力——筒壁、尾锥烧红")
        check(A.light.Enabled and A.light.Brightness > 3, id .. "：满加力——喷口里的灯亮着")
        check(#A.rings == 2 and A.rings[1].pe.Enabled and A.rings[1].pe.Rate >= 200 and A.rings[1].pe.Shape == R.Enum.ParticleEmitterShape.Disc and A.rings[1].pe.LockedToPart,
          id .. "：满加力——稳定器两圈槽后面拖着火（环形出生的粒子，锁在飞机上）")
        pose(60, SIDE)
        check(hg.Transparency == 1 and not A.light.Enabled and not A.rings[1].pe.Enabled, id .. "：收了加力——灭了")
      else
        local A = ctl[1].aft
        check(A.light == nil and A.rings == nil, id .. "：没有加力——没有灯、火圈")
      end
      -- ⑤ 热浪
      if d.kind == "jet" then
        check(#haze == nEng, string.format("%s：每个喷口一只热浪的锥体（%d）", id, #haze))
        local hz = haze[1]
        if hz then
          local Hz = hz.ghaze
          pose(10, SIDE)
          check(hz.p.Transparency == 1 and not Hz.hl.Enabled, id .. "：油门三成以下没有热浪")
          pose(80, SIDE)
          local c0 = M.clist and M.clist[1] and nil
          check(hz.p.Material == R.Enum.Material.Glass and hz.p.Transparency > 1.5 and Hz.hl.Enabled and Hz.hl.FillTransparency == 1 and Hz.hl.OutlineTransparency == 1,
            string.format("%s：八成油门——玻璃锥体只剩折射（透明度 %.2f），Highlight 开着", id, hz.p.Transparency))
          local len80 = hz.p.Size.Z
          check(len80 > nozs[1].r * 2 * 3 and hz.p.Size.X < nozs[1].r * 2 * 2.2, string.format("%s：热浪长 %.1f 格、粗 %.1f 格（喷口直径 %.1f）", id, len80, hz.p.Size.X, nozs[1].r * 2))
          if not NOAB[id] then
            pose(130, SIDE)
            check(hz.p.Transparency > 2.5 and Hz.hl.Enabled, string.format("%s：开加力从侧面看——热浪还在（透明度 %.2f）", id, hz.p.Transparency))
            pose(130, REAR)
            check(hz.p.Transparency == 1 and not Hz.hl.Enabled, id .. "：开加力从正后方看——热浪收掉（不挡着火）")
            pose(80, REAR)
            check(hz.p.Transparency > 1.5 and Hz.hl.Enabled, id .. "：不开加力从正后方看——热浪照旧")
          end
        end
      end
    end
    if e and e.model then
      if G.removeVehicle then pcall(G.removeVehicle, e) else e.model:Destroy() end
    end
    R.run(0.3)
  end
end
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "))
T.summary()

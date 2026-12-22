-- 车灯贴车身 + 履带印（模拟器）：python3 tools/mock/run.py tools/mock/treadmarks.lua
--   用户 12-12「坦克灯光位置不对 履带印子太假」
--   ① 车灯：有原模型的车（假装导入）前灯贴在车头表面上——拿 ArmorMeta 拟合的车体外形量：灯往车里挪 0.3 格在车体里、往外挪 0.3 格在车体外
--      （原来按方盒子摆：斜车头前面悬空、有的陷进车身）；尾灯贴在车尾；履带车的灯在履带顶上面、在两边（不在中线上）
--   ② 履带印：坦克往前开 60 格，两条履带各铺一串；每段 2.4 格、一段接一段（前一段的尾 = 后一段的头）、贴地、按坡摆；
--      左右两串隔着两条履带的中距；宽 = 履带宽
--   ③ 拐弯：一节节连着的弧，中间不断、不跳
--   ④ 导入了花纹薄片（Imported.Scenery.tread，models/ui/tread.glb）：新铺的用薄片（克隆的 MeshPart、刚铺时不透明）；没导入用纯色薄片
--   ⑤ 30 秒后全淡没、收到远处；别人的车开到 170 格外不铺
--   ⑥（同一包「有点卡」）别人的车 200 格外两帧一摆、镜头背后 60 格外三帧一摆，近处的每帧摆
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check

local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
local RS = R.services.ReplicatedStorage
T.runUntil(function() return G.worldReady end, 900)
if G.botsClear then G.botsClear() end
-- { 车（VehDefs）, 原模型（ImportedMeta / ArmorMeta） }
local CARS = { { "t72b3", "t72b3" }, { "t90m", "t90m" }, { "leo2a6", "leo2a6" }, { "m1a2", "m1a2dc" }, { "type10", "type10" },
  { "jltv", "jltv" }, { "zbl08g", "zbl08g" } }
for _, c in ipairs(CARS) do T.fakeImport(c[2]) end
T.join("P1", 8101, true)
R.run(2)
local C = T.C
local VD = R.require(RS:FindFirstChild("VehDefs"))
local AM = R.require(RS:FindFirstChild("ArmorMeta"))
local TL = R.require(RS:FindFirstChild("TrackLoops"))
local cam = R.workspace.CurrentCamera
local Map = G.Map
local cp = cam.CFrame.Position

local function insideHull(am, p)
  for _, poly in ipairs(am.h) do
    local ok = true
    for i = 1, #poly, 6 do
      if poly[i] * p.X + poly[i + 1] * p.Y + poly[i + 2] * p.Z > poly[i + 3] + 1e-3 then ok = false break end
    end
    if ok then return true end
  end
  return false
end

print("① 车灯贴在车身上")
do
  local x0, z0 = cp.X + 40, cp.Z
  for i, c in ipairs(CARS) do
    local key, mk = c[1], c[2]
    local def = VD.get(key)
    local am = AM[mk]
    local xx = x0 + (i - 1) * 25
    local en = def and G.newVehicle("def", key, G.vehBaseAt(def, xx, z0, V3(0, 0, -1)))
    for _ = 1, 20 do cam.CFrame = CF(xx + 12, Map.height(xx, z0) + 8, z0 + 12) R.run(1 / 20) end
    local vv = en and C.views and C.views[en.model]
    local M = vv and vv.M
    if not (M and M.lamps and am) then
      check(false, key .. "：拼出来了、有车灯、有外形数据")
    else
      check(M.imported == mk, key .. "：用的是原模型（" .. tostring(M.imported) .. "）")
      local offOf = {}
      for _, it in ipairs(M.parts) do offOf[it[1]] = it[3] end
      local nF, nB, okF, okB, bad = 0, 0, 0, 0, {}
      for _, p in ipairs(M.lamps) do
        local off = offOf[p]
        if off then
          local o = off.Position
          local front = o.Z < 0
          local inner = o + V3(0, 0, front and 0.3 or -0.3)
          local outer = o + V3(0, 0, front and -0.3 or 0.3)
          local onSkin = insideHull(am, inner) and not insideHull(am, outer)
          local side = math.abs(o.X) > 0.8
          local high = def.arch ~= "tracked" or (am.ys == nil) or o.Y > am.ys
          if front then nF = nF + 1 else nB = nB + 1 end
          if onSkin and side and high then
            if front then okF = okF + 1 else okB = okB + 1 end
          else
            table.insert(bad, string.format("%s(%.2f, %.2f, %.2f)%s%s%s", front and "前" or "后", o.X, o.Y, o.Z,
              onSkin and "" or " 不贴表面", side and "" or " 在中线", high and "" or " 在履带顶下面"))
          end
        end
      end
      check(nF == 2 and nB == 2 and okF == 2 and okB == 2, string.format("%s（%s）：两盏前灯贴车头、两盏尾灯贴车尾（前 %d / %d、后 %d / %d）%s",
        key, def.arch, okF, nF, okB, nB, #bad > 0 and ("：" .. table.concat(bad, "；")) or ""))
    end
    if en then G.removeEnt(en) end
    R.run(0.2)
  end
end

-- 开车：从 (x, z) 朝 dir 开，每帧挪一点，镜头跟着
local KEY = "t72b3"
local def = VD.get(KEY)
local x0, z0 = cp.X + 60, cp.Z + 40
local e = G.newVehicle("def", KEY, G.vehBaseAt(def, x0, z0, V3(0, 0, -1)))
local camOff = V3(18, 10, 14)
local function follow(pos) cam.CFrame = R.CFrame.lookAt(pos + camOff, pos) end
for _ = 1, 20 do follow(V3(x0, Map.height(x0, z0), z0)) R.run(1 / 20) end
local function drive(path, far)   -- path：{ {x, z, dirX, dirZ}… }，一帧一个点
  for _, q in ipairs(path) do
    G.moveEnt(e, G.vehBaseAt(def, q[1], q[2], V3(q[3], 0, q[4])) * CF(0, def.H / 2, 0))   -- Root = 底座往上半个车高（同 Armor.rootFromBase）
    if far then cam.CFrame = CF(q[1] + 400, Map.height(q[1], q[2]) + 40, q[2] + 400) else follow(V3(q[1], Map.height(q[1], q[2]), q[2])) end
    R.run(1 / 30)
  end
end
local function liveMarks(since)
  local list, seg = C.trackMarkList()
  local out = {}
  for _, m in ipairs(list) do
    if m.t > (since or 0) and m.p.Position.Y > -1000 then table.insert(out, m) end
  end
  return out, seg
end
local function ends(m)   -- 段的头、尾（薄片沿 LookVector 摆；转了 90° 的薄片沿 RightVector）
  local p = m.p
  local cf = p.CFrame
  local along, L = cf.LookVector, p.Size.Z
  if p.Size.X > p.Size.Z then along, L = cf.RightVector, p.Size.X end
  return cf.Position - along * (L / 2), cf.Position + along * (L / 2), L
end

print("② 往前开 60 格：两条履带各一串")
local t0 = R.clock()
do
  local path = {}
  for k = 1, 120 do table.insert(path, { x0, z0 - k * 0.5, 0, -1 }) end
  drive(path)
  local ms, SEG = liveMarks(t0)
  local TLk = TL[KEY]
  local trackX = (TLk.xi + TLk.xo) / 2
  local tw = TLk.xo - TLk.xi
  local L, Rt = {}, {}
  for _, m in ipairs(ms) do
    if m.p.Position.X < x0 then table.insert(L, m) else table.insert(Rt, m) end
  end
  check(#L >= 20 and #Rt >= 20, string.format("两条履带各铺了一串（左 %d 段、右 %d 段，开了 60 格、一段 %.1f 格）", #L, #Rt, SEG))
  local function chain(list, name)
    table.sort(list, function(a, b) return a.p.Position.Z > b.p.Position.Z end)
    local worstGap, worstLen, worstH, sumX = 0, 0, 0, 0
    for j, m in ipairs(list) do
      local a, b, len = ends(m)
      local segL = len - (m.kind == "tex" and 0.12 or 0.1)
      worstLen = math.max(worstLen, math.abs(segL - SEG))
      if j > 1 then
        local _, pb = ends(list[j - 1])
        worstGap = math.max(worstGap, (pb - a).Magnitude)
      end
      local q = m.p.Position
      local gp = C.markGround(q.X, q.Y + 3, q.Z)
      local gy = gp and gp.Y or Map.height(q.X, q.Z)
      worstH = math.max(worstH, math.abs(q.Y - gy))
      sumX = sumX + math.abs(q.X - x0)
      local _ = b
    end
    check(worstLen < 0.05, string.format("%s：每段都是 %.1f 格（最多差 %.3f）", name, SEG, worstLen))
    check(worstGap < 0.2, string.format("%s：一段接一段，前一段的尾就是后一段的头（最大缝 %.2f 格）", name, worstGap))
    check(worstH < 0.3, string.format("%s：贴着地面（段中间离地最多 %.2f 格）", name, worstH))
    local mx = sumX / math.max(1, #list)
    check(math.abs(mx - trackX) < 0.35, string.format("%s：在履带底下（离车中线 %.2f 格，履带中线 %.2f）", name, mx, trackX))
    local w = list[1] and list[1].p.Size.X or 0
    if list[1] and list[1].p.Size.X > list[1].p.Size.Z then w = list[1].p.Size.Z end
    local want = (list[1] and list[1].kind == "tex") and tw or tw * 0.86
    check(math.abs(w - want) < 0.05, string.format("%s：宽 %.2f 格（履带宽 %.2f）", name, w, tw))
  end
  chain(L, "左边")
  chain(Rt, "右边")
  local plain = 0
  for _, m in ipairs(ms) do if m.kind == "plain" and m.p.ClassName == "Part" then plain = plain + 1 end end
  check(plain == #ms, string.format("没导入花纹薄片：用纯色薄片（%d / %d 段）", plain, #ms))
  local m1 = ms[#ms]
  check(m1 and math.abs(m1.p.Transparency - 0.5) < 0.01, string.format("纯色薄片刚铺时半透明（%.2f）", m1 and m1.p.Transparency or -1))
end

print("③ 拐弯：一节节连着的弧")
local zA = z0 - 60
local t1 = R.clock()
do
  local R0 = 20
  local cx, cz = x0 - R0, zA   -- 往左拐 90°：圆心在左边
  local path = {}
  for k = 1, 150 do
    local a = (k / 150) * (math.pi / 2)
    local px, pz = cx + R0 * math.cos(a), cz - R0 * math.sin(a)
    table.insert(path, { px, pz, -math.sin(a), -math.cos(a) })
  end
  drive(path)
  local ms = liveMarks(t1)
  local starts = {}
  for _, m in ipairs(ms) do local a = ends(m) table.insert(starts, a) end
  local linked = 0
  for _, m in ipairs(ms) do
    local _, b = ends(m)
    for _, a in ipairs(starts) do
      if (a - b).Magnitude < 0.2 then linked = linked + 1 break end
    end
  end
  check(#ms >= 18 and linked >= #ms - 2, string.format("拐弯铺了 %d 段，%d 段的尾巴接着下一段的头（每条履带最后一段后面还没有）", #ms, linked))
  local maxTurn = 0
  local list, _ = C.trackMarkList()
  local prev = {}
  for _, m in ipairs(list) do
    if m.t > t1 and m.p.Position.Y > -1000 then
      local a, b = ends(m)
      local mid = (a + b) / 2
      local s = math.sqrt((mid.X - cx) ^ 2 + (mid.Z - cz) ^ 2) > R0 and 1 or -1
      local dir = (b - a).Unit
      if prev[s] then maxTurn = math.max(maxTurn, math.deg(math.acos(math.max(-1, math.min(1, prev[s]:Dot(dir)))))) end
      prev[s] = dir
    end
  end
  check(maxTurn < 15, string.format("弧是一节节顺下来的：相邻两段最多拐 %.1f°", maxTurn))
end

print("④ 导入了花纹薄片")
do
  local imp = RS:FindFirstChild("Imported")
  local sc = imp:FindFirstChild("Scenery") or R.Instance.new("Folder")
  sc.Name = "Scenery"
  sc.Parent = imp
  local f = R.Instance.new("Folder")
  f.Name = "tread"
  local mp = R.Instance.new("MeshPart")
  mp.Name = "N_tread__Body"
  mp.Size = V3(1, 0.01, 3)
  mp.Parent = f
  f.Parent = sc
  R.run(5.5)   -- 没找到时 5 秒再看一次
  local t2 = R.clock()
  local zB = zA - 20
  local path = {}
  for k = 1, 60 do table.insert(path, { x0 - 20 - k * 0.5, zB, -1, 0 }) end
  -- 先接着拐完的地方往西开（拐完朝 −X）
  drive(path)
  local ms = liveMarks(t2)
  local tex, opaque = 0, 0
  for _, m in ipairs(ms) do
    if m.kind == "tex" and m.p.ClassName == "MeshPart" then tex = tex + 1 end
    if m.p.Transparency < 0.05 then opaque = opaque + 1 end
  end
  check(#ms > 0 and tex == #ms, string.format("新铺的用花纹薄片（%d / %d 段是克隆的 MeshPart）", tex, #ms))
  check(#ms > 0 and opaque == #ms, string.format("花纹薄片刚铺时不透明（%d / %d）", opaque, #ms))
  local m = ms[1]
  check(m and math.abs(m.p.Size.Y - 0.02) < 1e-3, "薄片 0.02 格厚")
end

print("⑤ 淡出、开远了不铺")
do
  local list = C.trackMarkList()
  local before = 0
  for _, m in ipairs(list) do if m.p.Position.Y > -1000 then before = before + 1 end end
  -- 15 秒：开始淡、还在
  R.run(15)
  local fading, still = 0, 0
  for _, m in ipairs(list) do
    if m.p.Position.Y > -1000 then
      still = still + 1
      if m.p.Transparency > m.tr0 + 0.005 then fading = fading + 1 end
    end
  end
  check(still > 0 and fading > 0, string.format("铺下 15 秒：还在（%d 段），开始淡了（%d 段）", still, fading))
  R.run(20)
  local left = 0
  for _, m in ipairs(list) do if m.p.Position.Y > -1000 or m.p.Transparency < 1 then left = left + 1 end end
  check(before > 0 and left == 0, string.format("30 秒以后全淡没、收到远处（原来 %d 段，剩 %d 段）", before, left))
  -- 别人的车开到 170 格外：不铺
  local t3 = R.clock()
  local path = {}
  local xs = x0 - 50
  for k = 1, 60 do table.insert(path, { xs - k * 0.5, zA - 20, -1, 0 }) end
  drive(path, true)
  local ms = liveMarks(t3)
  check(#ms == 0, string.format("镜头在 500 多格外：不铺（铺了 %d 段）", #ms))
end


print("⑥ 减负：中等距离的车两帧一摆、镜头背后的三帧一摆，近处的每帧摆")
do
  local cpos = cam.CFrame.Position
  local look = R.CFrame.lookAt(cpos, cpos + V3(1, 0, 0)).LookVector   -- 镜头朝 +X
  cam.CFrame = R.CFrame.lookAt(cpos, cpos + look)
  local spots = { near = cpos + look * 40, mid = cpos + look * 260, back = cpos - look * 110 }
  local cars, first, moved = {}, {}, {}
  for k, p in pairs(spots) do
    cars[k] = G.newVehicle("def", KEY, G.vehBaseAt(def, p.X, p.Z, V3(0, 0, -1)))
  end
  for _ = 1, 30 do cam.CFrame = R.CFrame.lookAt(cpos, cpos + look) R.run(1 / 30) end
  local last = {}
  for k, en in pairs(cars) do
    local vv = C.views and C.views[en.model]
    first[k] = vv and vv.plist and vv.plist[1]
    last[k] = first[k] and first[k].CFrame
    moved[k] = 0
  end
  for f = 1, 12 do
    for k, en in pairs(cars) do
      local p = spots[k] + V3(0, 0, -0.4 * f)
      G.moveEnt(en, G.vehBaseAt(def, p.X, p.Z, V3(0, 0, -1)) * CF(0, def.H / 2, 0))
    end
    cam.CFrame = R.CFrame.lookAt(cpos, cpos + look)
    R.run(1 / 30)
    for k in pairs(cars) do
      local part = first[k]
      if part and last[k] and (part.CFrame.Position - last[k].Position).Magnitude > 1e-4 then moved[k] = moved[k] + 1 end
      last[k] = part and part.CFrame
    end
  end
  local function me(k) local vv = C.views[cars[k].model] return vv and vv.midEvery end
  check(moved.near >= 11, string.format("40 格、镜头前面：每帧摆（12 帧里摆了 %d 帧，一档 %s）", moved.near, tostring(me("near"))))
  check(moved.mid >= 5 and moved.mid <= 7, string.format("260 格、镜头前面：两帧一摆（12 帧里摆了 %d 帧，一档 %s）", moved.mid, tostring(me("mid"))))
  check(moved.back >= 3 and moved.back <= 5, string.format("110 格、镜头背后：三帧一摆（12 帧里摆了 %d 帧，一档 %s）", moved.back, tostring(me("back"))))
  for _, en in pairs(cars) do G.removeEnt(en) end
end

T.summary()

-- 加力尾焰里的马赫环（激波钻石，模拟器）：python3 tools/mock/run.py tools/mock/abdia.lua [out=<目录>]
--   用户 11-27「去网上找飞机尾喷口马赫环照片然后自己做」：不开服，直接 require 客户端的 AirModels 拼飞机、按油门摆好，检查——
--   ① 军推没有马赫环、没有火焰（只有加力才有）；没有硬边的环 / 管子零件（以前「一节一节的马赫环」）
--   ② 满加力：每台发动机一串，第一颗亮核离喷口 0.3～1 个喷口直径 D，间距 0.9～1.4 D，比焰身窄，越往后越淡
--   ③ 半加力比满加力少、淡；夜里比白天多
--   ④ 像战雷、不卡通（用户 11-28「飞机尾喷的效果非常烂而且不是立体的」「这个特效太卡通了吧」「飞机尾焰也跟战雷区别很大」）：
--      焰身、焰芯、马赫环都是贴了柔边圆点贴图的光带（整张贴图拉在带子上、不滚动：正中最亮、四边虚），焰身带子的正中在喷口出口
--      （前半截藏在喷口里）；喷口一团朝镜头的柔光（正后方看也亮）；没有硬边的发光零件
--   ⑤ 推力矢量喷口（歼-20）抬头偏转：一串钻石跟着焰身一起偏
--   ⑥ 离镜头 700 格外不画马赫环、焰芯（外面两层还在）
--   零件拼的（没有原模型）、原模型（喷口位置按 ImportedAir 的 noz）、二元喷口（F-22）都走一遍；out= 每种状态导出一份 JSON，
--   tools/mock/abdia_view.cjs 照 Roblox 的画法画成图（和真机照片并排看）
local T = dofile(MOCK_DIR .. "/common.lua")
local R = T.R
local V3, CF = R.Vector3.new, R.CFrame.new
local check = T.check
local function mclamp(v, a, b) if v < a then return a elseif v > b then return b end return v end
T.scripts = dofile(MOCK_DIR .. "/load.lua")(R, SRC_DIR)
local OUT = TEST_ARGS:match("out=(%S+)")
local RS = R.services.ReplicatedStorage
local Lighting = R.game:GetService("Lighting")
local IA = R.require(RS:FindFirstChild("ImportedAir"))
for _, id in ipairs({ "j20", "f16", "f22" }) do T.fakeImportAir((IA.alias[id]:gsub("~$", ""))) end
T.fakeImportAir("tvc")
local Client = R.services.StarterPlayer:FindFirstChild("StarterPlayerScripts"):FindFirstChild("Client")
local AM, AD
R.as("client", function()
  AD = R.require(RS:FindFirstChild("AirDefs"))
  AM = R.require(Client:FindFirstChild("AirModels"))
end)
local cam = R.workspace.CurrentCamera
local BASE = CF(0, 300, 0)

-- 拼一架：imp = false 时把导入的原模型藏起来（零件拼的那条路）
local function build(id, imp)
  local air = RS:FindFirstChild("Imported"):FindFirstChild("Air")
  local key = IA.alias[id] and (IA.alias[id]:gsub("~$", ""))
  local f = key and air:FindFirstChild(key)
  if f and not imp then f.Parent = nil end
  local M
  R.as("client", function() M = AM.build(AD.get(id), "atk", {}) end)
  if f and not imp then f.Parent = air end
  M.model.Parent = R.workspace
  return M
end
-- 摆好：thr 油门、clock 钟点、camL 镜头（飞机坐标，机头朝 −Z）、pit 俯仰杆
local function pose(M, o)
  Lighting.ClockTime = o.clock or 14
  R.run(1.2)   -- AirModels 一秒查一次钟点
  cam.CFrame = R.CFrame.lookAt(BASE * (o.camL or V3(40, 2, 30)), BASE.Position)
  local c = { thr = o.thr, rpm = math.min(o.thr, 105), gear = 0, spinJ = 0, pit = o.pit or 0 }
  for _ = 1, 4 do R.as("client", function() AM.pose(M, BASE, c, R.clock()) end) R.run(1 / 30) end
end
-- 每台发动机的那串（AirModels.plumeInfo）：{ D 喷口直径, n 亮着几颗, z 每颗离喷口多远, w 宽, a 不透明度, wp 世界位置, on 焰身开着, core 焰芯开着, Lv 焰长, src 挂点 }
local function chains(M)
  local out = {}
  for _, I in ipairs(AM.plumeInfo(M)) do
    local ch = { D = I.D, n = #I.dia, z = {}, w = {}, a = {}, wp = {}, on = I.on, core = I.core, Lv = I.Lv, src = I.src, info = I }
    for _, dm in ipairs(I.dia) do
      table.insert(ch.z, dm.z)
      table.insert(ch.w, dm.w)
      table.insert(ch.a, dm.a)
      table.insert(ch.wp, dm.wp)
    end
    table.insert(out, ch)
  end
  return out
end
local function partsNamed(M, pat)
  local n = 0
  for _, d in ipairs(M.model:GetDescendants()) do if d:IsA("BasePart") and d.Name:match(pat) and d.Transparency < 0.95 then n = n + 1 end end
  return n
end

-- JSON（给 abdia_view 画）：零件、开着的光带、粒子，坐标都换到飞机坐标里
local function num(x) return string.format("%.4f", x) end
local function c3(col) return string.format("[%d,%d,%d]", math.floor(col.R * 255 + 0.5), math.floor(col.G * 255 + 0.5), math.floor(col.B * 255 + 0.5)) end
local function seq(s, f)
  local o = {}
  for _, k in ipairs(s.Keypoints or {}) do o[#o + 1] = "[" .. num(k.Time) .. "," .. f(k.Value) .. "]" end
  return "[" .. table.concat(o, ",") .. "]"
end
local function v3s(p) return "[" .. num(p.X) .. "," .. num(p.Y) .. "," .. num(p.Z) .. "]" end
local function cfs(cf)
  local t = { cf:GetComponents() }
  for i = 1, 12 do t[i] = num(t[i]) end
  return "[" .. table.concat(t, ",") .. "]"
end
local function dump(M, id, o, name)
  if not OUT then return end
  local inv = BASE:Inverse()
  local parts, beams, pes = {}, {}, {}
  for _, p in ipairs(M.model:GetDescendants()) do
    if p:IsA("BasePart") and p.Transparency < 0.99 then
      local shape = "Block"
      if p.ClassName == "WedgePart" then shape = "Wedge" elseif p.ClassName == "MeshPart" then shape = "Mesh" elseif p.ClassName == "Part" then shape = p.Shape.Name end
      local mesh = p:FindFirstChildOfClass("SpecialMesh")
      if mesh and mesh.MeshType == R.Enum.MeshType.Sphere then shape = "Sphere" end
      parts[#parts + 1] = string.format('{"n":"%s","s":"%s","z":%s,"cf":%s,"k":%s,"m":"%s","t":%s}', p.Name, shape, v3s(p.Size), cfs(inv * p.CFrame), c3(p.Color),
        p.Material.Name, num(p.Transparency))
    elseif p.ClassName == "Beam" and p.Enabled and p.Attachment0 and p.Attachment1 then
      beams[#beams + 1] = string.format('{"n":"%s","a0":%s,"a1":%s,"w0":%s,"w1":%s,"col":%s,"tr":%s,"le":%s,"li":%s,"br":%s,"seg":%d,"fc":%s}',
        p.Name, v3s(inv * p.Attachment0.WorldPosition), v3s(inv * p.Attachment1.WorldPosition), num(p.Width0), num(p.Width1), seq(p.Color, c3), seq(p.Transparency, num),
        num(p.LightEmission), num(p.LightInfluence), num(p.Brightness), p.Segments, tostring(p.FaceCamera))
    elseif p.ClassName == "ParticleEmitter" and p.Enabled and p.Rate > 0 and p.Parent:IsA("BasePart") then
      pes[#pes + 1] = string.format('{"n":"%s","cf":%s,"sp":[%s,%s],"life":[%s,%s],"rate":%s,"size":%s,"tr":%s,"col":%s,"le":%s,"spread":%s,"dir":"%s"}',
        p.Name, cfs(inv * p.Parent.CFrame), num(p.Speed.Min), num(p.Speed.Max), num(p.Lifetime.Min), num(p.Lifetime.Max), num(p.Rate), seq(p.Size, num), seq(p.Transparency, num),
        seq(p.Color, c3), num(p.LightEmission), num(p.SpreadAngle.X), p.EmissionDirection.Name)
    end
  end
  local noz = {}
  for _, n in ipairs(AM.nozzles(M)) do noz[#noz + 1] = string.format('{"p":%s,"r":%s}', v3s(n.p), num(n.r)) end
  local imp = M.imp
  local f = io.open(OUT .. "/" .. name .. ".json", "w")
  f:write(string.format('{"id":"%s","key":%s,"O":%s,"thr":%s,"clock":%s,"cam":%s,"noz":[%s],"parts":[%s],"beams":[%s],"pes":[%s]}',
    id, imp and ('"' .. imp.key .. '"') or "null", imp and v3s(imp.O) or "[0,0,0]", num(o.thr), num(o.clock or 14), v3s(o.camL or V3(40, 2, 30)),
    table.concat(noz, ","), table.concat(parts, ","), table.concat(beams, ","), table.concat(pes, ",")))
  f:close()
end
if OUT then os.execute('mkdir -p "' .. OUT .. '"') end

for _, spec in ipairs({ { "j20", false, "歼-20（零件拼的）" }, { "j20", true, "歼-20（原模型、推力矢量喷口）" }, { "f16", true, "F-16（原模型）" }, { "f22", true, "F-22（二元喷口）" },
  { "j8", false, "歼-8（老式涡喷：马赫环浓）" }, { "j10", false, "歼-10（一般）" } }) do
  local id, imp, label = spec[1], spec[2], spec[3]
  print("—— " .. label)
  local M = build(id, imp)
  local tag = id .. (imp and "_imp" or "_parts")
  check(imp == (M.imported ~= nil), label .. "：拼法对（原模型 " .. tostring(M.imported) .. "）")
  -- ① 军推
  pose(M, { thr = 100 })
  dump(M, id, { thr = 100 }, tag .. "_mil_day")
  local mil = 0
  for _, ch in ipairs(chains(M)) do mil = mil + ch.n end
  check(mil == 0, label .. "：军推没有马赫环（" .. mil .. " 颗）")
  local milOn = 0
  for _, ch in ipairs(chains(M)) do if ch.on then milOn = milOn + 1 end end
  check(milOn == 0, label .. "：军推没有加力火焰")
  -- ② 满加力、白天
  pose(M, { thr = 125 })
  dump(M, id, { thr = 125 }, tag .. "_ab_day")
  local day = chains(M)
  check(#day >= 1, label .. "：每台加力发动机一串（" .. #day .. " 串）")
  local nDay = 0
  for i, ch in ipairs(day) do
    nDay = math.max(nDay, ch.n)
    local D = ch.D
    local okSp, okW, okA = true, true, true
    for k = 2, ch.n do
      local sp = (ch.z[k] - ch.z[k - 1]) / D
      if sp < 0.9 or sp > 1.4 then okSp = false end
      if ch.a[k] > ch.a[k - 1] + 1e-6 then okA = false end
    end
    for k = 1, ch.n do if ch.w[k] > D * 0.7 then okW = false end end
    local z1 = ch.n > 0 and (ch.z[1] / D) or -1
    if i == 1 then
      print(string.format("  满加力白天：%d 颗，第一颗亮核离喷口 %.2f D、间距 %.2f D，亮核不透明度 %s", ch.n, z1, ch.n > 1 and (ch.z[2] - ch.z[1]) / D or 0,
        table.concat((function() local t = {} for k = 1, ch.n do t[k] = string.format("%.2f", ch.a[k]) end return t end)(), " ")))
    end
    -- 用户 11-28「他先进的飞机尾喷……没有那么明显的马赫环 都是淡淡的」「有的飞机那个马赫环是非常浓烈的」：按机型三种样子
    local sty = AM.plumeStyle(AD.get(id))
    if i == 1 then print("  样子：" .. sty) end
    if sty == "blue" then
      check(ch.n >= 1 and ch.n <= 4 and ch.a[1] <= 0.2, string.format("%s 第 %d 串：先进的发动机，白天马赫环淡淡几颗（%d 颗、第一颗 %.2f）", label, i, ch.n, ch.a[1] or 0))
    elseif sty == "strong" then
      check(ch.n >= 5 and ch.a[1] >= 0.5, string.format("%s 第 %d 串：老式发动机，马赫环又多又亮（%d 颗、第一颗 %.2f）", label, i, ch.n, ch.a[1] or 0))
    else
      check(ch.n >= 3 and ch.a[1] >= 0.15 and ch.a[1] <= 0.4, string.format("%s 第 %d 串：一般的，白天淡淡几颗（%d 颗、第一颗 %.2f）", label, i, ch.n, ch.a[1] or 0))
    end
    check(z1 >= 0.3 and z1 <= 1.0, string.format("%s 第 %d 串：第一颗亮核离喷口 %.2f D（0.3～1）", label, i, z1))
    check(okSp, label .. "：间距 0.9～1.4 D")
    check(okW, label .. "：比焰身窄（亮核宽不到 0.7 D）")
    check(okA, label .. "：越往后越淡")
  end
  check(partsNamed(M, "^MachRing$") == 0 and partsNamed(M, "^AbTube$") == 0, label .. "：没有硬边的环 / 管子零件")
  -- ④ 像战雷、不卡通：柔边贴图的光带 + 喷口柔光，没有硬边的发光零件
  local soft, nStrip, hard, glowOk = true, 0, 0, false
  for _, d in ipairs(M.model:GetDescendants()) do
    if d:IsA("BasePart") and (d.Name == "AbFlame" or d.Name == "AbDiamond") then hard = hard + 1 end
    if d.ClassName == "Beam" and (d.Name == "AbFlame" or d.Name == "AbCore" or d.Name == "AbDiamond") then
      nStrip = nStrip + 1
      if not d.Texture:find("implosion", 1, true) or d.TextureSpeed ~= 0 or d.TextureMode ~= R.Enum.TextureMode.Stretch or not d.FaceCamera then soft = false end
    end
    if d.ClassName == "ParticleEmitter" and d.Name == "AbGlow" and d.Enabled and d.LockedToPart then glowOk = true end
  end
  check(soft and nStrip > 0 and hard == 0, string.format("%s：焰身、焰芯、马赫环都是柔边贴图的光带（%d 条，硬边零件 %d）", label, nStrip, hard))
  check(glowOk, label .. "：喷口一团朝镜头的柔光（正后方看也亮）")
  local L1 = day[1].info.layers.outer
  check(L1.a0.Position.Z < 0 and L1.a1.Position.Z > 0, string.format("%s：焰身带子的正中在喷口出口（%.1f → %.1f 格，前半截藏在喷口里）", label, L1.a0.Position.Z, L1.a1.Position.Z))
  local nOn = 0
  for _, ch in ipairs(day) do if ch.on and ch.core then nOn = nOn + 1 end end
  check(nOn == #day, label .. "：每台都有焰身、焰芯（" .. nOn .. " / " .. #day .. " 台）")
  check(day[1].Lv > day[1].D * 3, string.format("%s：满加力焰身露出来 %.1f D（三个喷口直径以上）", label, day[1].Lv / day[1].D))
  -- ③ 半加力、夜里
  pose(M, { thr = 112 })
  dump(M, id, { thr = 112 }, tag .. "_half_day")
  local half = chains(M)[1]
  check(half.n >= 1 and half.n <= day[1].n and half.a[1] < day[1].a[1], string.format("%s：半加力 %d 颗、第一颗 %.2f（满加力 %d 颗、%.2f）", label, half.n, half.a[1] or 0, day[1].n, day[1].a[1]))
  pose(M, { thr = 125, clock = 1 })
  dump(M, id, { thr = 125, clock = 1 }, tag .. "_ab_night")
  local night = chains(M)[1]
  check(night.n >= day[1].n and night.a[1] > day[1].a[1], string.format("%s：夜里比白天多、亮（%d / %d 颗，%.2f / %.2f）", label, night.n, day[1].n, night.a[1] or 0, day[1].a[1] or 0))
  -- 正后方看：椭球本来就是立体的，不用像光带那样淡掉
  local nz = AM.nozzles(M)[1].p
  pose(M, { thr = 125, camL = V3(nz.X, nz.Y + 0.3, nz.Z + 80) })
  dump(M, id, { thr = 125, camL = V3(nz.X, nz.Y + 0.3, nz.Z + 80) }, tag .. "_ab_rear")
  check(chains(M)[1].n > 0, label .. "：镜头从正后方看也有（立体的，不用淡掉）")
  -- ⑦ 从后面看（用户 11-28 夜「整个发动机的效果 从后往前看 都不还原」「飞机发动机效果 这个是一个大工程要认真做」）：
  --    照战雷视频里歼-8II 从正后方开加力——喷口里白黄的焰芯，外面一圈铜橙色的喷口内壁、火圈在喷口里面跳（焰芯、喷口边之间露出来）；
  --    追尾镜头（后上方）顺着火焰看过去：里面两层（白黄）比外层（橙红）淡得多、亮度收（不叠成白柱子）、颜色往尾巴的橙粉靠，马赫环淡；
  --    侧面看照旧（焰盘不出来、光带不变）
  local function alphaOf(bm) return 1 - bm.Transparency.Keypoints[1].Value end
  pose(M, { thr = 125 })   -- 默认镜头在右后方：侧面
  local I0 = AM.plumeInfo(M)[1]
  local sOut, sCore, sBr = alphaOf(I0.layers.outer.bm), alphaOf(I0.layers.core.bm), I0.layers.outer.bm.Brightness
  local sRear = 0
  for _, Rr in ipairs(I0.rear or {}) do if Rr.pe.Enabled then sRear = sRear + 1 end end
  local sDia = (#I0.dia > 0) and I0.dia[1].a or nil
  local nzA = AM.nozzles(M)[1].p
  pose(M, { thr = 125, camL = V3(nzA.X, nzA.Y + 8, nzA.Z + 30) })   -- 后上方（追尾镜头那样，偏 15°）
  local I1 = AM.plumeInfo(M)[1]
  local bOut, bCore, bBr = alphaOf(I1.layers.outer.bm), alphaOf(I1.layers.core.bm), I1.layers.outer.bm.Brightness
  local rOut, rCore = bOut / math.max(sOut, 1e-6), bCore / math.max(sCore, 1e-6)
  print(string.format("  后上方 / 侧面：外层 %.2f、焰芯 %.2f；外层亮度 %.2f → %.2f", rOut, rCore, sBr, bBr))
  check(sRear == 0, label .. "：侧面看焰盘不出来（" .. sRear .. "）")
  check(rCore < 0.45 and rOut > 0.5 and rCore < rOut, string.format("%s：后上方看里面两层淡得多、外层留着（焰芯 %.2f、外层 %.2f）", label, rCore, rOut))
  check(bBr < sBr * 0.75, string.format("%s：后上方看亮度收（%.2f → %.2f，橙色不截成白）", label, sBr, bBr))
  local cOut = I1.layers.outer.bm.Color.Keypoints[1].Value
  local Ls = AM.PLUME_STYLE[I1.style].outer
  check(cOut.G < Ls.c0.G - 0.05, string.format("%s：后上方看焰身颜色往尾巴的橙红靠（绿 %.2f < %.2f）", label, cOut.G, Ls.c0.G))
  local rr = I1.rear or {}
  check(#rr == 3 and rr[1].pe.Enabled and rr[2].pe.Enabled, label .. "：后上方看焰芯、火圈出来")
  check(rr[2] and rr[2].at.Position.Z < 0, string.format("%s：火圈在喷口里（%.2f 格：焰芯外面、喷口边里面露出来一圈）", label, rr[2] and rr[2].at.Position.Z or 0))
  if sDia and #I1.dia > 0 then
    local dA = alphaOf(I1.dia[1].bm)
    check(dA < sDia * 0.6, string.format("%s：后上方看马赫环淡（%.2f → %.2f，不排成一串白团）", label, sDia, dA))
  end
  if id ~= "f22" then   -- 圆喷口：喷口内壁（铜橙色的发光圆片）开加力才亮
    local function walls()
      local n = 0
      for _, d in ipairs(M.model:GetDescendants()) do
        if d:IsA("BasePart") and d.Material == R.Enum.Material.Neon and d.Transparency < 0.6 and d.Size.Y > d.Size.X * 5 then
          local c = d.Color
          if c.R > 0.55 and c.G > 0.18 and c.G < 0.45 and c.B < 0.25 then n = n + 1 end
        end
      end
      return n
    end
    local nWall = walls()
    pose(M, { thr = 100 })
    local nWallMil = walls()
    -- 12-03 用户「飞机发动机的圆片火光去掉」：喷口里的发光圆片（热芯、铜色内壁）不再画
    check(nWall == 0 and nWallMil == 0, string.format("%s：喷口里不再垫发光圆片（加力 %d 片、军推 %d 片）", label, nWall, nWallMil))
  end
  -- ⑤ 推力矢量
  if id == "j20" and imp then
    pose(M, { thr = 125, camL = V3(40, 2, 30), pit = 0 })
    local ch0 = chains(M)[1]
    local a0 = (ch0.wp[ch0.n] - ch0.wp[1]).Unit
    pose(M, { thr = 125, camL = V3(40, 2, 30), pit = 1 })
    local ch1 = chains(M)[1]
    local a1 = (ch1.wp[ch1.n] - ch1.wp[1]).Unit
    local f1 = ch1.src.CFrame.ZVector   -- 焰身的轴（挂点 +Z 朝后）
    local ang = math.deg(math.acos(mclamp(a0:Dot(a1), -1, 1)))
    print(string.format("  抬头：钻石串偏了 %.1f°，跟焰身同轴（夹角 %.2f°）", ang, math.deg(math.acos(mclamp(a1:Dot(f1), -1, 1)))))
    check(ang > 5 and a1:Dot(f1) > 0.9995, "推力矢量喷口偏转：马赫环跟着焰身一起偏")
  end
  -- ⑥ 远处
  pose(M, { thr = 125, camL = V3(900, 0, 0) })
  local far, farCore, farEnv = 0, 0, 0
  for _, ch in ipairs(chains(M)) do
    far = far + ch.n
    if ch.core then farCore = farCore + 1 end
    if ch.on then farEnv = farEnv + 1 end
  end
  check(far == 0 and farCore == 0 and farEnv >= 1, string.format("%s：离镜头 700 格外不画马赫环（%d 颗）、焰芯（%d），焰身还在（%d）", label, far, farCore, farEnv))
  M.model:Destroy()
end
-- ⑧～⑩ 12-19 从 codex 的提交 c1e1acb4（它是在 11-27 的老代码上做的）里接过来的三点：
--   ⑧ 零件拼的二元矢量喷口（F-22 没导入原模型）：抬头时火焰、马赫环跟着喷口的壳一起偏（原来壳偏了、火还朝正后方）
--   ⑨ 双发各跳各的：两台发动机的相位不同，同一时刻火舌的长短不一样
--   ⑩ 点火前沿：点着的那一下马赫环从喷口往后一颗颗亮起来（第一颗先亮、扫过时比平时亮），零点几秒后回到平时；
--      刚收了加力马上再点（喷口还烫）没有冷着点火亮
print("⑧ 零件拼的二元矢量喷口跟着偏")
do
  local M = build("f22", false)
  pose(M, { thr = 125, clock = 1, pit = 0 })
  local I0 = AM.plumeInfo(M)[1]
  local f0, p0 = I0.src.CFrame.ZVector, I0.src.Position
  pose(M, { thr = 125, clock = 1, pit = 1 })
  local I1 = AM.plumeInfo(M)[1]
  local f1, p1 = I1.src.CFrame.ZVector, I1.src.Position
  local ang = math.deg(math.acos(mclamp(f0:Dot(f1), -1, 1)))
  print(string.format("  抬头：焰身的轴偏了 %.1f°、出口挪了 %.2f 格（往%s）", ang, (p1 - p0).Magnitude, (p1.Y > p0.Y) and "上" or "下"))
  check(ang > 15 and ang < 21, string.format("抬满杆：火焰跟着喷口的壳偏 18°（%.1f°）", ang))
  check(p1.Y > p0.Y + 0.3, "抬头时出口往上（同喷口的壳）")
  local ch = chains(M)[1]
  if ch.n >= 2 then
    local a1 = (ch.wp[ch.n] - ch.wp[1]).Unit
    check(a1:Dot(f1) > 0.9995, "马赫环跟焰身同轴")
  end
  pose(M, { thr = 125, clock = 1, pit = 0 })
  local back = math.deg(math.acos(mclamp(AM.plumeInfo(M)[1].src.CFrame.ZVector:Dot(f0), -1, 1)))
  check(back < 0.1, "松杆回正")
  M.model:Destroy()
  -- 导入了原模型的照旧用原模型自己的喷口（不叠两次）
  local Mi = build("f22", true)
  pose(Mi, { thr = 125, clock = 1, pit = 0 })
  local g0 = AM.plumeInfo(Mi)[1].src.CFrame.ZVector
  pose(Mi, { thr = 125, clock = 1, pit = 1 })
  local gi = math.deg(math.acos(mclamp(AM.plumeInfo(Mi)[1].src.CFrame.ZVector:Dot(g0), -1, 1)))
  print(string.format("  导入了原模型的：抬头焰身偏 %.1f°（原模型自己的喷口管）", gi))
  check(gi < 21, "导入了原模型的：没有偏两次")
  Mi.model:Destroy()
end
print("⑨ 双发各跳各的")
do
  local M = build("j20", false)
  pose(M, { thr = 125, clock = 1 })
  local I = AM.plumeInfo(M)
  check(#I == 2 and I[1].ph ~= nil and I[2].ph ~= nil and math.abs(I[1].ph - I[2].ph) > 0.5, string.format("两台发动机的相位不同（%.2f / %.2f）", I[1] and I[1].ph or -1, I[2] and I[2].ph or -1))
  local c = { thr = 125, rpm = 105, gear = 0, spinJ = 0, pit = 0 }
  local diff, dDia, n = 0, 0, 0
  for _ = 1, 30 do
    R.as("client", function() AM.pose(M, BASE, c, R.clock()) end)
    local J = AM.plumeInfo(M)
    diff = math.max(diff, math.abs(J[1].layers.outer.a1.Position.Z - J[2].layers.outer.a1.Position.Z))
    if #J[1].dia > 0 and #J[2].dia > 0 then
      dDia = math.max(dDia, math.abs(J[1].dia[1].bm.Transparency.Keypoints[1].Value - J[2].dia[1].bm.Transparency.Keypoints[1].Value))
    end
    n = n + 1
    R.run(1 / 30)
  end
  print(string.format("  一秒里两台火舌尾巴最多差 %.2f 格、第一颗马赫环的透明度最多差 %.3f", diff, dDia))
  check(diff > 0.2, "同一时刻两台的火舌长短不一样（不同步抖）")
  check(dDia > 0.005, "两台的马赫环也各闪各的")
  M.model:Destroy()
end
print("⑩ 点火前沿")
do
  local M = build("j8", false)   -- 老式涡喷：马赫环又多又亮，看得清
  local function alphas()
    local out = {}
    local I = AM.plumeInfo(M)[1]
    for k, dm in ipairs(I.dia) do out[k] = 1 - dm.bm.Transparency.Keypoints[1].Value end
    return out, I
  end
  pose(M, { thr = 125, clock = 1 })
  R.run(1)
  local c = { thr = 125, rpm = 105, gear = 0, spinJ = 0, pit = 0 }
  R.as("client", function() AM.pose(M, BASE, c, R.clock()) end)
  local steady = alphas()
  check(#steady >= 4, "夜里满加力数得出四颗以上（" .. #steady .. "）")
  -- 收到军推、等喷口凉下来，再点
  c.thr = 100
  for _ = 1, 8 do R.as("client", function() AM.pose(M, BASE, c, R.clock()) end) R.run(1 / 30) end
  check(#(alphas()) == 0, "军推：没有马赫环")
  R.run(2)
  c.thr = 125
  local t0 = R.clock()
  local first, peak1, lit = {}, 0, {}
  for f = 0, 60 do
    R.as("client", function() AM.pose(M, BASE, c, R.clock()) end)
    local a, I = alphas()
    if f == 0 then
      first = a
      check((I.spark or 0) > 0.99, string.format("凉透了再点：点火亮度满的（%.2f）", I.spark or -1))
    end
    for k = 1, #a do
      if not lit[k] and a[k] > (steady[k] or 0) * 0.5 then lit[k] = R.clock() - t0 end
    end
    peak1 = math.max(peak1, a[1] or 0)
    R.run(1 / 120)
  end
  local a1 = alphas()
  print(string.format("  点着那一帧第一颗 %.2f、第四颗 %.2f；亮到一半：第一颗 %.3f 秒、第四颗 %.3f 秒；第一颗最亮 %.2f（平时 %.2f）；半秒后 %.2f",
    first[1] or -1, first[4] or -1, lit[1] or -1, lit[4] or -1, peak1, steady[1], a1[1] or -1))
  check((first[1] or 1) < steady[1] * 0.2 and (first[4] or 1) < 0.02, "点着的那一帧马赫环还没亮起来")
  check(lit[1] ~= nil and lit[4] ~= nil and lit[4] > lit[1] + 0.03, "从喷口往后一颗颗亮（第四颗比第一颗晚）")
  check(lit[4] ~= nil and lit[4] < 0.2, "0.2 秒以内扫到第四颗")
  check(peak1 > steady[1] * 1.15, "前沿扫过时第一颗比平时亮")
  check(math.abs((a1[1] or 0) - steady[1]) < steady[1] * 0.2, "半秒后回到平时的亮度")
  -- 刚收了加力马上再点
  c.thr = 100
  R.as("client", function() AM.pose(M, BASE, c, R.clock()) end)
  R.run(0.15)
  c.thr = 125
  R.as("client", function() AM.pose(M, BASE, c, R.clock()) end)
  local _, I2 = alphas()
  check((I2.spark or 1) < 0.5 and (I2.spark or 0) >= 0.3, string.format("熄了 0.15 秒再点：没有冷着点火亮（%.2f）", I2.spark or -1))
  M.model:Destroy()
end
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "))
if OUT then print("JSON 写在 " .. OUT) end
T.summary()

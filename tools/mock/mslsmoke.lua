-- 导弹尾烟（模拟器，不用开服）：python3 tools/mock/run.py tools/mock/mslsmoke.lua
--   用户 11-28「然后导弹尾烟不够真实」：Client/MslSmoke.lua——连着的烟带（Trail）+ 往外胀、顺风飘的烟团（每帧在这一帧飞过的那一段里撒）+ 喷口火舌
--   ① 一枚浓烟弹一秒飞 1680 格（600 米 / 秒）飞 3 秒：每一帧都撒到（不再隔几十格一颗球），撒的总数有上限；发射器的小零件拉成这一帧那一段那么长；
--      发射器飞过 500 格换一个新的（旧的停在原地）
--   ② 低烟发动机比浓烟的细、淡、留得短、撒得少
--   ③ 助推 → 续航：另起一条烟带（细一点、淡一点），旧的那条多开一帧接上
--   ④ 发动机一关：火舌灭、烟带不长了、不再撒；⑤ 弹没了：烟留到散完才收（小零件过几秒才删）
--   用户 11-28「尾烟还是不像战雷」：浓烟挂二十来秒、一般的十几秒；烟带两层（里浓外淡、外层宽一倍）叠出虚的边
--   用户 11-30「导弹不要带一个白色的光带」：不再画烟带（Trail 平带子），整条烟都是烟团——只剩火舌一条 Trail；
--   ⑦ 团和团叠着：出生的大小比间隔大（连成一条软边的烟，不是一颗颗珠子）
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check

do   -- 不开服：自己装上 Luau → Lua 5.4 的转换（同 load.lua）
  local L = dofile(MOCK_DIR .. "/luau.lua")
  R.transform = function(src, path) return L.compile(src, path) end
end
local folder = R.Instance.new("Folder")
folder.Name = "ClientFx"
folder.Parent = R.services.Workspace
local ms = R.scriptFrom("ModuleScript", "MslSmoke", SRC_DIR .. "/StarterPlayer/StarterPlayerScripts/Client/MslSmoke.lua", R.services.ReplicatedStorage)
local MSL = R.require(ms)
local G = { perfK = 1 }
local M = MSL.new(G, folder, nil)
local cam = R.services.Workspace.CurrentCamera
if cam then cam.CFrame = CF(V3(0, 30, 400)) end

local function count(cls, name)
  local n = 0
  for _, d in ipairs(folder:GetDescendants()) do
    if d.ClassName == cls and (name == nil or d.Name == name) then n = n + 1 end
  end
  return n
end
-- 镜头跟着弹（300 格后面）：11-28 起四千格外只剩烟带、不撒烟团，镜头不动的话弹飞远了就不撒了；camFix 给了就钉在那里（量远处的）
local camFix = nil
local function fly(s, v, secs, cls, ph, on, from)
  local p = from or V3(0, 300, 0)
  local dir = V3(1, 0.05, -0.2).Unit
  local frames, hit = 0, 0
  for _ = 1, math.floor(secs * 60 + 0.5) do
    p = p + dir * v / 60
    if cam then cam.CFrame = camFix or CF(p - dir * 300 + V3(0, 40, 0)) end
    local e0 = M.stat.emitted
    M.step(s, R.CFrame.lookAt(p, p + dir), 2, 1 / 60, on ~= false, cls, ph, 1.0)
    frames = frames + 1
    if M.stat.emitted > e0 then hit = hit + 1 end
  end
  return p, frames, hit
end

print("① 浓烟弹，600 米 / 秒，3 秒")
local s = {}
local e0, em0 = M.stat.emitted, M.stat.emitters
local p1, frames, hit = fly(s, 1680, 3, "heavy", 1)
local n = M.stat.emitted - e0
print(string.format("   撒了 %d 团（%d 帧里 %d 帧撒到）；发射器 %d 个；Trail %d 条", n, frames, hit, M.stat.emitters - em0, count("Trail")))
check(s.sm ~= nil and count("Trail") == 1, "没有烟带（白色的光带），只剩火舌一条 Trail（" .. count("Trail") .. "）")
check(hit >= frames - 2, "几乎每一帧都撒到（连着的，不再隔几十格一颗球）")
check(n >= 600 and n <= 1700, "撒得密、总数有上限（" .. n .. "）")
check(M.stat.emitters - em0 >= 8, "飞过 500 格换一个发射器（" .. (M.stat.emitters - em0) .. " 个）")
local E = s.sm and s.sm.E
check(E ~= nil and math.abs(E.h.Size.Z - 28) < 1.5, string.format("发射器的小零件拉成这一帧那一段（%.1f 格）", E and E.h.Size.Z or -1))
local pe = E and E.pe
check(pe ~= nil and pe.Lifetime.Min >= 9 and pe.LightInfluence == 1 and pe.LightEmission == 0, string.format("浓烟的烟团挂 %.0f 秒以上、受光照、不自己发光", pe and pe.Lifetime.Min or 0))
local fl = s.sm and s.sm.flame
check(fl ~= nil and fl.MaxLength > 0 and fl.MaxLength < 12 and fl.LightEmission == 1, "火舌最长几格（不随速度拖长）、自己发光")

print("② 低烟发动机：细、淡、留得短、撒得少")
local s2 = {}
local e1 = M.stat.emitted
fly(s2, 1680, 3, "low", 1, true, V3(0, 600, 0))
local n2 = M.stat.emitted - e1
local pl = s2.sm and s2.sm.E and s2.sm.E.pe
check(pl ~= nil and pl.Lifetime.Max < pe.Lifetime.Min and pl.Transparency.Keypoints[1].Value > pe.Transparency.Keypoints[1].Value, string.format("留得短（%.1f 秒）、更淡", pl and pl.Lifetime.Max or 0))
local lifeL, lifeH = (M.CLS.low.pl[1] + M.CLS.low.pl[2]) / 2, (M.CLS.heavy.pl[1] + M.CLS.heavy.pl[2]) / 2
check(n2 * lifeL < n * lifeH * 0.4, string.format("烟少（%d 团 × %.1f 秒 / 浓烟 %d 团 × %.1f 秒）", n2, lifeL, n, lifeH))

print("③ 助推 → 续航")
local s3 = {}
local p3 = fly(s3, 1200, 0.6, "med", "boost", true, V3(0, 900, 0))
local Eb = s3.sm.E
fly(s3, 1200, 2 / 60, "med", "sus", true, p3)
local Es = s3.sm.E
check(Eb ~= nil and Es ~= nil and Eb ~= Es, "续航段换一个发射器")
local sb, ss = Eb.pe.Size.Keypoints[1].Value, Es.pe.Size.Keypoints[1].Value
check(ss < sb and Es.pe.Transparency.Keypoints[1].Value > Eb.pe.Transparency.Keypoints[1].Value, string.format("续航段的烟团小一点（%.2f / %.2f 格）、淡一点", ss, sb))

print("④ 发动机一关")
local e2 = M.stat.emitted
fly(s, 1680, 0.5, "heavy", 1, false, p1)
check(M.stat.emitted == e2, "不再撒烟团")
check(not fl.Enabled, "火舌灭了")

print("⑥ 四千格外：少撒（远处一团几个像素），照样有一条")
do
  local s6 = {}
  camFix = CF(V3(0, 1200, 0))
  local e6 = M.stat.emitted
  fly(s6, 1200, 0.5, "heavy", 1, true, V3(9000, 1200, 0))
  camFix = nil
  local n6 = M.stat.emitted - e6
  check(n6 > 0 and n6 < 40, string.format("离镜头九千格的浓烟弹：半秒撒 %d 团（少，但不是没有）", n6))
  M.stop(s6)
end

print("⑦ 团和团叠着：出生的大小比间隔大")
for _, cls in ipairs({ "low", "med", "heavy" }) do
  local c = M.CLS[cls]
  check(c.ps[1] > c.gap * 0.35 and c.ps[1] * 1.8 > c.gap, string.format("%s：出生 %.1f 格、一会儿胀到 %.1f 格，间隔 %.1f 格", cls, c.ps[1], c.ps[1] * 1.8, c.gap))
end

print("⑤ 弹没了：烟团留到散完才收")
local Ek = s.sm and s.sm.E
local lastE = nil
for _, d in ipairs(folder:GetChildren()) do if d.Name == "MslSmokeE" then lastE = d end end
M.stop(s)
check(s.sm == nil and lastE ~= nil and lastE.Parent ~= nil, "发射器先留着（烟还在飘）")
R.run(8)
check(lastE.Parent ~= nil, "八秒后还在（烟挂得久）")
R.run(10)
check(lastE.Parent == nil, "过了烟的寿命收掉")

print("⑧ 烟绳（12-05：照战雷官方演示视频——又白又实的一条，越老越宽，挂十几二十秒；多远都画）")
do
  local function maxOf(seq) local m = -1 for _, k in ipairs(seq.Keypoints) do m = math.max(m, k.Value) end return m end
  local function minOf(seq) local m = 9 for _, k in ipairs(seq.Keypoints) do m = math.min(m, k.Value) end return m end
  local function gap(Rp)
    local a = {}
    for _, d in ipairs(Rp.h:GetChildren()) do if d.ClassName == "Attachment" then a[#a + 1] = d end end
    return (#a == 2) and (a[1].Position - a[2].Position).Magnitude or -1
  end
  local med = M.rope("med", 0.6, 1)
  local okW, widest, lit, lifeMax = true, 0, true, 0
  local bodyNoTex, lumpTex, through = true, true, 1
  for i, tr in ipairs(med.trails) do
    if maxOf(tr.WidthScale) > 1 + 1e-6 or minOf(tr.WidthScale) < 0 then okW = false end
    widest = math.max(widest, maxOf(tr.WidthScale))
    if tr.LightEmission ~= 0 or tr.LightInfluence ~= 1 or tr.FaceCamera ~= true then lit = false end
    lifeMax = math.max(lifeMax, tr.Lifetime)
    if i <= med.nBody then
      if tr.Texture ~= "" and tr.Texture ~= nil then bodyNoTex = false end   -- 烟身不带贴图：沿弹道连续（带贴图的一格一格之间是空的——一串珠子）
      through = through * minOf(tr.Transparency)                              -- 四层叠起来中间还透多少
    elseif tr.Texture == "" or tr.Texture == nil then
      lumpTex = false
    end
  end
  check(med.nBody == 4 and #med.trails == 8, "一般的发动机：烟身四层套着 + 毛边四层（" .. #med.trails .. " 条带子）")
  check(bodyNoTex and lumpTex, "烟身不带贴图（连续的，不是一串珠子），毛边带烟团贴图")
  check(okW and math.abs(widest - 1) < 1e-6, "宽度倍数都在 0～1（官方文档的范围），最宽的那层到 1")
  check(math.abs(gap(med) - med.wMax) < 1e-6 and med.wMax >= 28 and med.wMax <= 34, string.format("两个附着点按最宽摆：%.1f 格（毛边最后 %.1f 米宽）", gap(med), med.wMax / 2.8))
  check(1 - through >= 0.85, string.format("新烟是实的：四层叠起来中间 %.0f%% 不透明", (1 - through) * 100))
  -- 烟身的粗细照官方视频：出喷口不到一米、一秒两米多、最后八九米
  local B = M.ROPE.med.body
  check(B.w[2] / 2.8 > 0.6 and B.w[2] / 2.8 < 1.0 and B.w[6] / 2.8 > 2.0 and B.w[#B.w] / 2.8 > 8 and B.w[#B.w] / 2.8 < 10,
    string.format("烟身：出喷口 %.1f 米、一秒 %.1f 米、最后 %.1f 米", B.w[2] / 2.8, B.w[6] / 2.8, B.w[#B.w] / 2.8))
  check(lit, "受光照、不自己发亮（不是光带），一直对着镜头")
  check(lifeMax == 14, string.format("挂 %d 秒", lifeMax))
  check(med.on == false and med.trails[1].Enabled == false, "建出来先关着")
  M.ropeOn(med, true)
  check(med.trails[1].Enabled == true and med.trails[8].Enabled == true, "发动机烧着：开")
  local heavy, low = M.rope("heavy", 0.6, 1), M.rope("low", 0.6, 1)
  check(#heavy.trails == 8 and math.abs(heavy.wMax - med.wMax * 1.5) < 1e-6 and heavy.life == 20, string.format("浓烟：宽 1.5 倍（%.1f 格）、挂 %d 秒", heavy.wMax, heavy.life))
  local lowThrough = 1
  for _, tr in ipairs(low.trails) do lowThrough = lowThrough * minOf(tr.Transparency) end
  check(#low.trails == 2 and 1 - lowThrough < 0.35 and low.life == 3 and low.wMax < 5, string.format("低烟发动机：两层淡的（中间 %.0f%% 不透明）、细（%.1f 格）、三秒就散", (1 - lowThrough) * 100, low.wMax))
  local thin = M.rope("med", 0.6, 1, true)
  check(math.abs(thin.wMax - med.wMax * 0.7) < 1e-6 and minOf(thin.trails[1].Transparency) > minOf(med.trails[1].Transparency), "续航段：细三成、淡一点")
  local big, short = M.rope("med", 1.2, 1), M.rope("med", 0.6, 0.5)
  check(math.abs(big.wMax - med.wMax * 2) < 1e-6, "弹粗一倍，烟也粗一倍")
  check(math.abs(short.life - 7) < 1e-6, "发动机烧得短的：烟散得快（留一半时间）")
  local hMed = med.h
  M.ropeEnd(med)
  check(med.on == false and med.trails[1].Enabled == false and hMed.Parent ~= nil, "发动机关了：不再拖，已经拖出去的留在原地")
  R.run(13)
  check(hMed.Parent ~= nil, "十三秒后带子还在淡（挂 14 秒）")
  R.run(3)
  check(hMed.Parent == nil, "淡完了收掉")
  for _, x in ipairs({ heavy, low, thin, big, short }) do M.ropeEnd(x) end
end
T.summary()

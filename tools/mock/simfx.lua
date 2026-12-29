-- python3 tools/mock/run.py tools/mock/simfx.lua "py=<装了 zstandard 的 python>"
-- 体积烟火（12-28 第一百一十二包，SimFx.lua）：地点文件里的连续帧（models/fx/*.fx）→ 要数据、解开、烤好 → 落地爆炸、殉爆、烧着的残骸用广告牌放：
--   一格一格往前走、交叉淡化时叠起来的浓淡不跳、放完收走、按太阳在镜头哪边挑一套；残骸的火和烟换成一圈循环的，热像里换回粒子。图的解压跳过（另外在真 Luau 里对过）
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check
R.bakeOk, R.surfaceOk = true, true
R.zstd = TEST_ARGS:match("py=(%S+)") or "python3"
T.mapName, T.wtMode, T.matchMode, T.farMesh = "hoggar", true, true, true
R.workspace:SetAttribute("FarMeshCfg", "7,6,10")
R.workspace:SetAttribute("DuneTilesCfg", "2,3,5")
local heads = {}
do   -- 只要头上那段 JSON（格子、时间、几张）；图的数据换成一小段假的
  local dir = R.Instance.new("Folder")
  dir.Name = "Art"
  for _, k in ipairs({ "boom", "wreck", "cookoff", "muzzle", "smoke", "trail", "wash" }) do
    local f = assert(io.open(MOCK_DIR .. "/../../models/fx/" .. k .. ".fx", "rb"), k)
    heads[k] = f:read("*a")
    f:close()
    local d = R.Instance.new("Folder")
    d.Name, d.Parent = "fx_" .. k, dir
    local v = R.Instance.new("StringValue")
    v.Name, v.Value, v.Parent = "1", "AAAA", d
  end
  dir.Parent = R.services.ServerStorage
end
local G = T.boot()
G.fortsHold, G.navyNoAI, G.aiVehOff = true, true, true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 1200)
local ws, RS = R.workspace, R.services.ReplicatedStorage
local V3 = R.Vector3
T.runUntil(function() return RS:FindFirstChild("ArtGet") ~= nil end, 10)
RS.ArtGet.OnServerInvoke = function(_, name)
  local s = heads[name:sub(4)]
  return s and R.buffer.fromstring(s) or nil
end
R.require(R.services.StarterPlayer.StarterPlayerScripts.Client.BakeArt)
local A = R.require(RS.SkyArt)
for k in pairs(A) do A[k] = "" end
R.require(RS.SandArt).ripple = ""
local Codec = R.require(RS.ImgCodec)
local small = { w = 16, h = 16 }
Codec.planes = function() return { small, small, small, small } end
Codec.unzip = function(b) return b end
for _, k in ipairs({ "color", "normal", "gray", "colorA" }) do Codec[k] = function() return R.buffer.create(16 * 16 * 4), 16, 16 end end
local me = T.join("P1", 9931, true)
T.runUntil(function() return G.round ~= nil and G.P[me] ~= nil and G.P[me].data ~= nil end, 30)
local C, P = T.C, G.P[me]
T.leaveMenu()
R.run(1)
T.act("testDrive", "de_leo2a6")
T.runUntil(function() return P.vehicle ~= nil and P.vehicle.testDrive end, 240)
print("① 装")
local S = C.simFx
check(S ~= nil, "有 G.simFx")
T.runUntil(function() return S.why == "好了" and S.ready("boom") end, 90)
check(S.ready("boom") and S.ready("wreck") and S.ready("cookoff") and S.ready("muzzle") and S.ready("smoke") and S.ready("trail") and S.ready("wash"), "七样都装好了：" .. tostring(S.why))
print("② 落地爆炸")
local cam = ws.CurrentCamera
local function cli(f)
  local out = nil
  local ok, err = coroutine.resume(R.newThread(function() out = table.pack(pcall(f)) end, "client"))
  if not ok then error(err, 2) end
  T.runUntil(function() return out ~= nil end, 30)
  if not out[1] then error(out[2], 2) end
  return table.unpack(out, 2, out.n)
end
local n0 = S.count()
local cp = cam.CFrame.Position
local e = cli(function() return S.boom(V3.new(cp.X + 200, cp.Y - 5, cp.Z), 10) end)
check(e ~= nil and S.count() == n0 + 1, "放了一处")
local g = e.g
check(g.Size.X.Scale > 30 and g.Size.X.Scale < 60 and g.Size.Y.Scale > g.Size.X.Scale, string.format("画面框 %.0f × %.0f 格（火球半径 10）", g.Size.X.Scale, g.Size.Y.Scale))
local seen, bad, jump, last, nf = {}, 0, 0, nil, 0
for _ = 1, 400 do
  R.run(1 / 60)
  if not e.o then break end
  nf = nf + 1
  local a, b = e.im[1].l, e.im[2].l
  seen[a.ImageRectOffset.X .. "," .. a.ImageRectOffset.Y .. "," .. tostring(e.im[1].c)] = true
  for _, l in ipairs({ a, b }) do if l.ImageTransparency < -1e-6 or l.ImageTransparency > 1 + 1e-6 then bad = bad + 1 end end
  local cov = 1 - (1 - 0.7 * (1 - a.ImageTransparency)) * (1 - 0.7 * (1 - b.ImageTransparency))      -- 两张叠起来（按七成浓的烟）
  if last and math.abs(cov - last) > 0.06 and nf > 3 then jump = jump + 1 end
  last = cov
end
local ns = 0
for _ in pairs(seen) do ns = ns + 1 end
check(e.o == nil and S.count() == n0, string.format("%.1f 秒放完、收走", nf / 30))
check(ns >= 24, "一格一格往前走（第一张图换过 " .. ns .. " 格）")
check(bad == 0 and jump == 0, string.format("交叉淡化浓淡不跳（跳了 %d 次）、透明度都在 0～1", jump))
print("③ 太阳在镜头哪边")
R.sunDir = function() return V3.new(0.843, 0.299, -0.447) end
R.run(4.2)
do
  local sd = R.services.Lighting:GetSunDirection()
  local function at(x, z) local q = cli(function() return S.play("boom", V3.new(cp.X + x, cp.Y, cp.Z + z), 1, {}) end) local r, f = q.row, q.flip S.stop(q) return r, f end
  local r0 = at(sd.X * 300, sd.Z * 300)
  local r1 = at(-sd.X * 300, -sd.Z * 300)
  local r2, f2 = at(sd.Z * 300, -sd.X * 300)
  local r3, f3 = at(-sd.Z * 300, sd.X * 300)
  check(r0 == 3 and r1 == 1 and r2 == 2 and r3 == 2 and f2 ~= f3, string.format("迎着太阳用逆光那套、背着太阳用顺光那套、两侧用侧光（一边翻过来）：%d %d %d %d", r0, r1, r2, r3))
end
print("④ 真的炸一下")
do
  local m0 = S.count()
  R.run(3)
  local x, z = cp.X + 260, cp.Z + 40
  local y = G.Map.height(x, z)
  m0 = S.count()
  G.fx({ k = "boom", p = V3.new(x, y + 0.3, z), s = 0.8, r = 9, c = "shell", am = "he" })
  R.run(0.4)
  check(S.count() > m0, "炮弹落地走体积烟火（" .. m0 .. " → " .. S.count() .. "）")
end
do   -- 防空导弹发射：车后滚起来的灰烟、沙尘
  local cf = cam.CFrame
  local P = V3.new(cf.Position.X + 90, cf.Position.Y - 6, cf.Position.Z)
  local e = cli(function() return S.launch(P, V3.new(0, -0.4, 1), 0.6) end)
  R.run(0.1)
  check(e ~= nil and e.i >= 4, "发射：跳过前面的火，从灰烟那一段放起（第 " .. tostring(e and e.i) .. " 帧）")
  S.stop(e)
end
do   -- 坦克开炮
  local cf = cam.CFrame
  local M = cf.Position + cf.LookVector * 60
  local function shot(d) local e = cli(function() return S.muzzle(M, d.Unit, 1) end) local r, f = e.row, e.flip local off = e.g.StudsOffset S.stop(e) return r, f, off, e end
  local r1, _, o1 = shot(cf.LookVector)
  local r2, f2, o2 = shot(cf.RightVector)
  local r3, f3, o3 = shot(-cf.RightVector)
  check(r1 == 1 and r2 == 3 and r3 == 3 and f2 == false and f3 == true, string.format("开炮：从炮后面看用第 1 套、正侧面用第 3 套，朝左的翻过来（%d %d %d）", r1, r2, r3))
  check(math.abs(o1.X) < 0.1 and math.abs(o2.X - 15.7) < 0.2 and math.abs(o3.X + 15.7) < 0.2, string.format("火球在炮口前面（正侧面画面正中离炮口 %.1f 格）", o2.X))
end
print("⑤ 烧着的残骸")
do
  local v = nil
  for _, q in pairs(C.views or {}) do if q.kind == "veh" and q.M and q.M.model then v = q break end end
  check(v ~= nil, "找一辆车")
  if v and v.M.fire then
    local b = cli(function() return S.burn(v.M, 0.85) end)
    check(b ~= nil and v.M.fire.Enabled == false and v.M.black.Enabled == false, "火、黑烟的发射器关掉，换成一圈循环的")
    R.run(6)
    check(b.o ~= nil, "一直烧着（6 秒后还在）")
    cli(function() S.thermal(true) end)
    R.run(0.2)
    check(v.M.fire.Enabled == true and b.im[1].l.ImageTransparency == 1, "热像里换回粒子")
    cli(function() S.thermal(false) end)
    check(v.M.fire.Enabled == false, "关掉热像又换回来")
  else print("  （这辆车没有火的发射器）") end
end
print("⑥ 烟幕弹")
do
  R.run(2)
  local c0 = cam.CFrame.Position
  local p = V3.new(c0.X + 150, c0.Y - 4, c0.Z)
  local e = cli(function() return S.smoke(p, 20, 16) end)
  local lf = e.J.lf
  check(e ~= nil and lf == 28 and #e.J.rows == 4, "放了一团（四套：两个模样 × 两种光）")
  local n, past, bad, wrap, lastI, solid = 0, false, 0, 0, -1, 0
  while e.o and n < 900 do
    R.run(1 / 30)
    n = n + 1
    if e.o then
      local a, b = e.im[1], e.im[2]
      local i = math.max(a.i or -1, b.i or -1)
      if i >= lf then past = true end
      if past and math.min(a.i, b.i) < lf - 1 then bad = bad + 1 end
      if past and i < lastI then wrap = wrap + 1 end
      lastI = i
      if n > 60 and n < 200 and 1 - (1 - 0.7 * (1 - a.l.ImageTransparency)) * (1 - 0.7 * (1 - b.l.ImageTransparency)) > 0.69 then solid = solid + 1 end
    end
  end
  check(past and bad == 0 and wrap >= 1, string.format("头五秒放完就在后半圈里转（绕回来 %d 次，没跳回开头）", wrap))
  check(solid > 130, "中间一直是实的（" .. solid .. " / 139 帧）")
  check(math.abs(n / 30 - 16) < 1.5, string.format("%.1f 秒散掉", n / 30))
  local q = cli(function() return S.smoke(c0, 20, 16) end)
  R.run(0.3)
  check(q.im[1].l.ImageTransparency == 1 and q.im[2].l.ImageTransparency == 1, "镜头在烟里：这张广告牌不画")
  S.stop(q)
end
print("⑦ 车身后的扬尘")
do
  local v = nil
  for _, q in pairs(C.views or {}) do if q.kind == "veh" and q.M and q.M.model and q.hullF then v = q break end end
  local sp0 = v.speed
  R.run(8)
  local n0 = S.count()
  v.speed = 45
  check(cli(function() return S.trail(v, 0.9) end) == true and S.count() == n0 + 1, "跑起来：身后多一条")
  local e = S.live[#S.live]
  for _ = 1, 60 do v.speed = 45 S.trail(v, 0.9) R.run(1 / 30) end
  local a = 1 - math.min(e.im[1].l.ImageTransparency, e.im[2].l.ImageTransparency)
  check(a > 0.45 and e.g.Size.X.Scale > 100, string.format("淡进来（%.2f），画面框 %.0f × %.0f 格", a, e.g.Size.X.Scale, e.g.Size.Y.Scale))
  for _ = 1, 120 do v.speed = 0 S.trail(v, 0) R.run(1 / 30) end
  check(e.o == nil and S.count() == n0, "停下来：慢慢淡掉、收走")
  v.speed = sp0
end
print("⑧ 直升机吹起来的一圈")
do
  local pt = R.Instance.new("Part")
  pt.Parent = ws
  local W = { part = pt }
  local c0 = cam.CFrame.Position
  local p = V3.new(c0.X + 200, c0.Y - 5, c0.Z)
  local n0 = S.count()
  check(cli(function() return S.wash(W, 0.9, p, 18) end) == true and S.count() == n0 + 1, "贴着地悬停：起一圈")
  local e = S.live[#S.live]
  for _ = 1, 60 do S.wash(W, 0.9, p, 18) R.run(1 / 30) end
  check(1 - math.min(e.im[1].l.ImageTransparency, e.im[2].l.ImageTransparency) > 0.45 and e.g.Size.X.Scale > 140, string.format("淡进来，画面框 %.0f × %.0f 格", e.g.Size.X.Scale, e.g.Size.Y.Scale))
  for _ = 1, 100 do S.wash(W, 0, p, 18) R.run(1 / 30) end
  check(e.o == nil and S.count() == n0, "拉起来：淡掉、收走")
end
print("⑨ 报错")
local errs = {}
for _, x in ipairs(R.errors or {}) do errs[#errs + 1] = tostring(x) end
check(#errs == 0, "没有报错（" .. #errs .. "）" .. (errs[1] and ("：" .. errs[1]:sub(1, 400)) or ""))
print(T.fails == 0 and "全部通过" or (T.fails .. " 项不对"))
TEST_CODE = T.fails == 0 and 0 or 1

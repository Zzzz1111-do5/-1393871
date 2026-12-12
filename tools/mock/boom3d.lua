-- 爆炸立体、慢慢散、带尘云（模拟器）：python3 tools/mock/run.py tools/mock/boom3d.lua
--   用户 11-28 夜「目前爆炸的效果你要给我做成3d的 然后 不要一下子就消失要慢慢消失 而且要有尘云」：
--   ① 立体：火球上方错开几处各翻起一团带光照的烟（eBillow，前后左右高低都分开），烟团一直正着朝天（FacingCameraWorldUp）、受场景光照
--   ② 慢慢消失：火球留半秒以上（原来 0.2～0.3 秒一闪就没）；烟、尘留十秒以上，到一半时还看得见（透明度 < 0.5）
--   ③ 尘云：落点正中一团、四周一圈各一团（原来只在正中一团）
--   榴弹（125 毫米）、导弹、2000 磅炸弹各炸一次；没有报错
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R, V3 = T.R, T.V3
local check = T.check

local G = T.boot()
G.fortsHold = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 6102, true)
T.runUntil(function() return G.round ~= nil and G.P[me] ~= nil end, 30)
local C = T.C
C.fxLead = 0   -- 12-03 起爆炸分两拍（火星先出、火晚 0.045 秒：tools/mock/blastfx.lua 测先后）；这里只数一次爆炸喷了哪些层，不分拍
T.leaveMenu()
R.run(1)
local tp = G.Map.POINTS and G.Map.POINTS[1] or { x = 0, z = 0 }
local cam = R.services.Workspace.CurrentCamera
local function ground(dx, dz)
  local x, z = tp.x + dx, tp.z + dz
  return V3(x, math.max(G.Map.ground(x, z), 0) + 0.5, z)
end
cam.CFrame = R.CFrame.lookAt(ground(0, 0) + V3(0, 40, 160), ground(0, 0))
local e0 = #R.errors
local function shot(at, s, c)
  C.vfx.logOn = true
  C.vfx.log = {}
  R.as("client", function() C.boom(at, s, c) end)
  local log = C.vfx.log
  C.vfx.log = {}
  C.vfx.logOn = false
  return log
end
local function trAt(site, t)
  local pe = site and site:FindFirstChildOfClass("ParticleEmitter")
  if not pe then return nil end
  local kp = pe.Transparency.Keypoints
  for i = 1, #kp - 1 do
    local a, b = kp[i], kp[i + 1]
    if t >= a.Time and t <= b.Time then
      local u = (b.Time > a.Time) and (t - a.Time) / (b.Time - a.Time) or 0
      return a.Value + (b.Value - a.Value) * u
    end
  end
  return kp[#kp].Value
end
for _, it in ipairs({ { "shell", 1, "榴弹 125 毫米", 0 }, { "msl", 1.3, "导弹", 400 }, { "bomb", 2.5, "2000 磅炸弹", -400 } }) do
  local c, s, nm, dx = it[1], it[2], it[3], it[4]
  local at = ground(dx, 0)
  local log = shot(at, s, c)
  local bil, cloud, ballLife, longLife, midTr = {}, {}, 9, 0, 1
  local wup, lit = true, true
  for _, x in ipairs(log) do
    if x.name == "eBillow" then
      table.insert(bil, x.pos)
      local pe = x.site and x.site:FindFirstChildOfClass("ParticleEmitter")
      if pe and pe.Orientation ~= R.Enum.ParticleOrientation.FacingCameraWorldUp then wup = false end
      if (x.li or 0) < 0.99 then lit = false end
    elseif x.name == "eCloud" then
      table.insert(cloud, x.pos)
    elseif x.name == "eBall" or x.name == "eBurst" then   -- 12-01：落地的火是往上喷的 eBurst
      ballLife = math.min(ballLife, x.life[1])
    end
    if x.name == "eBillow" or x.name == "eSoot" or x.name == "eCloud" then
      if x.life[2] > longLife then longLife = x.life[2] end
      local tr = trAt(x.site, 0.5)
      if tr and tr < midTr then midTr = tr end
    end
  end
  local yMin, yMax, hMax = math.huge, -math.huge, 0
  for _, q in ipairs(bil) do
    yMin, yMax = math.min(yMin, q.Y), math.max(yMax, q.Y)
    hMax = math.max(hMax, math.sqrt((q.X - at.X) ^ 2 + (q.Z - at.Z) ^ 2))
  end
  local cMax = 0
  for _, q in ipairs(cloud) do cMax = math.max(cMax, math.sqrt((q.X - at.X) ^ 2 + (q.Z - at.Z) ^ 2)) end
  print(string.format("   %s：烟团 %d 处（高低差 %.0f 格、离中心最远 %.0f 格）、尘云 %d 处（最远 %.0f 格）、火球留 %.2f 秒、烟尘最长 %.0f 秒、一半时透明度 %.2f",
    nm, #bil, (#bil > 0) and (yMax - yMin) or 0, hMax, #cloud, cMax, ballLife, longLife, midTr))
  check(#bil >= 3 and (yMax - yMin) >= 2 and hMax >= 1.5, nm .. "：几团烟错开前后左右高低（立体）")
  check(wup and lit, nm .. "：烟团一直正着朝天、受场景光照")
  check(ballLife >= 0.45, nm .. "：火球留半秒以上（原来 0.2 秒一闪）")
  check(longLife >= 10 and midTr < 0.5, nm .. "：烟尘留十秒以上，到一半还看得见")
  check(#cloud >= 4 and cMax >= 2, nm .. "：尘云正中一团、四周一圈")
  R.run(0.5)
end
R.run(25)
check(#R.errors == e0, "没有报错：" .. table.concat(R.errors, " | ", e0 + 1):sub(1, 600))
T.summary()

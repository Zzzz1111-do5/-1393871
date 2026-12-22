-- 流式加载的平滑出现（模拟器）：python3 tools/mock/run.py tools/mock/streamfade.lua
--   用户 12-01「把流逝加载开开 然后范围调大 然后 我需要平滑的streaming 而不是移动到一块突然蹦出来一个东西」
--   ① 开着 streaming：客户端知道，淡入时间 G.streamFadeT ≈ 0.9 秒
--   ② 一栋楼流进来（模拟器里往 workspace.Map 放一个 Model）：看得见的零件、贴花到的那一下全透明（LocalTransparencyModifier = 1，
--     零件自己的 Transparency 不动），一步步淡到 0；看不见的碰撞盒不碰；带 NoFade 的不淡
--   ③ 淡入是分步的（不是每帧改）：一个零件整个淡入过程里 LocalTransparencyModifier 最多改 8 次
--   ④ 淡到一半这栋楼又流出去了（Parent = nil）：不报错，后面到的照样淡
--   ⑤ 没开 streaming：什么都不淡（东西本来就都在）——另起一局查
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check
local ON = TEST_ARGS:match("off=1") == nil

R.workspace.StreamingEnabled = ON
local G = T.boot()
G.fortsHold = true
G.navyNoAI = true
G.aiVehOff = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 8311, true)
R.run(1)
local C = T.C
local map = R.workspace:FindFirstChild("Map")
check(map ~= nil, "有 workspace.Map")

local function house(name)
  local m = R.Instance.new("Model")
  m.Name = name
  local parts = {}
  for i = 1, 3 do
    local p = R.Instance.new("Part")
    p.Name = "Wall" .. i
    p.Anchored = true
    p.Size = V3(20, 12, 2)
    p.CFrame = CF(300 + i * 4, 30, 300)
    p.Transparency = (i == 3) and 0.4 or 0
    p.Parent = m
    parts[i] = p
  end
  local col = R.Instance.new("Part")
  col.Name = "Collision"
  col.Anchored = true
  col.Transparency = 1
  col.Parent = m
  local dec = R.Instance.new("Decal")
  dec.Parent = parts[1]
  local nf = R.Instance.new("Part")
  nf.Name = "Marker"
  nf.Anchored = true
  nf:SetAttribute("NoFade", true)
  nf.Parent = m
  return m, parts, col, dec, nf
end

if not ON then
  print("⑤ 没开 streaming：不淡")
  check(C.streaming == false and (C.streamFadeT or 0) == 0, "客户端知道没开，淡入时间 0")
  local m, parts = house("H0")
  R.as("server", function() m.Parent = map end)
  R.run(0.05)
  check(parts[1].LocalTransparencyModifier == 0 and parts[3].LocalTransparencyModifier == 0, "新放的楼马上就是原样")
  local errs = R.errors or {}
  check(#errs == 0, "没有报错（" .. #errs .. "）" .. (errs[1] and ("：" .. tostring(errs[1]):sub(1, 300)) or ""))
  if T.fails > 0 then TEST_CODE = 1 end
  print(T.fails == 0 and "全部通过" or ("不对 " .. T.fails .. " 条"))
  return
end

print("① 开着 streaming")
check(C.streaming == true and C.streamFadeT > 0.5 and C.streamFadeT < 1.5, "客户端知道开着，淡入 " .. tostring(C.streamFadeT) .. " 秒")
check(C.streamFadeNow ~= nil, "有淡入这一套")
-- 刚进服那几秒到的不淡
do
  local m, parts = house("HEarly")
  R.as("server", function() m.Parent = map end)
  R.run(0.05)
  check(parts[1].LocalTransparencyModifier == 0, "刚进服那几秒到的不淡（人还在加载画面后面）")
  m:Destroy()
end
C.streamFadeNow()

print("② 一栋楼流进来：淡入")
local m, parts, col, dec, nf = house("H1")
local sets = 0
parts[1]:GetPropertyChangedSignal("LocalTransparencyModifier"):Connect(function() sets = sets + 1 end)
R.as("server", function() m.Parent = map end)
R.run(1 / 60)
check(parts[1].LocalTransparencyModifier == 1 and parts[2].LocalTransparencyModifier == 1 and parts[3].LocalTransparencyModifier == 1, "到的那一下三面墙全透明")
check(parts[1].Transparency == 0 and parts[3].Transparency == 0.4, "零件自己的透明度没动（0 / 0.4）")
check(dec.LocalTransparencyModifier == 1, "墙上的贴花一起")
check(col.LocalTransparencyModifier == 0, "看不见的碰撞盒不碰")
check(nf.LocalTransparencyModifier == 0, "带 NoFade 的不淡")
R.run(C.streamFadeT * 0.5)
local mid = parts[1].LocalTransparencyModifier
check(mid > 0.15 and mid < 0.85, string.format("淡到一半：%.2f", mid))
check(math.abs(parts[2].LocalTransparencyModifier - mid) < 1e-6 and math.abs(dec.LocalTransparencyModifier - mid) < 1e-6, "同一批一起淡")
local st = C.streamStats()
check(st.fading == 4 and st.faded >= 4, string.format("正在淡的 %d 件（墙 3 + 贴花 1）", st.fading))
R.run(C.streamFadeT * 0.5 + 0.3)
check(parts[1].LocalTransparencyModifier == 0 and parts[3].LocalTransparencyModifier == 0 and dec.LocalTransparencyModifier == 0, "淡入完：原样")
check(C.streamStats().fading == 0, "没有还在淡的")
print("③ 分步改，不是每帧改")
check(sets >= 4 and sets <= 8, "一面墙整个淡入过程改了 " .. sets .. " 次")

print("④ 淡到一半又流出去")
local m2, parts2 = house("H2")
R.as("server", function() m2.Parent = map end)
R.run(0.3)
R.as("server", function() m2.Parent = nil end)
R.run(1.2)
local m3, parts3 = house("H3")
R.as("server", function() m3.Parent = map end)
R.run(1 / 60)
check(parts3[1].LocalTransparencyModifier == 1, "后面到的照样从全透明开始")
R.run(1.3)
check(parts3[1].LocalTransparencyModifier == 0 and C.streamStats().fading == 0, "照样淡入完")

-- ⑥ 本机按距离摆的石头（Client/Scenery.lua）：走过去才摆出来的也淡入（G.fadeIn；跟开没开流式加载无关）
do
  print("⑥ 走过去才摆出来的石头也淡入")
  check(C.fadeIn ~= nil and C.sceneryUpdate ~= nil, "有 G.fadeIn、G.sceneryUpdate")
  local cam = R.workspace.CurrentCamera
  local folder = R.workspace:FindFirstChild("Scenery")
  local function settle()
    for _ = 1, 40 do
      local n = 0
      R.as("client", function() n = C.sceneryUpdate(200) end)
      if n == 0 then break end
    end
  end
  local function count()
    local vis, fading = 0, 0
    for _, p in ipairs(folder and folder:GetChildren() or {}) do
      if p:IsA("BasePart") and p.Position.Y > -3000 then
        vis = vis + 1
        if p.LocalTransparencyModifier > 0 then fading = fading + 1 end
      end
    end
    return vis, fading
  end
  settle()
  R.run(1.5)
  local v0, f0 = count()
  check(f0 == 0, string.format("站着不动：摆着 %d 块，没有在淡的（%d）", v0, f0))
  local got = false
  local base = cam.CFrame.Position
  for i = 1, 8 do
    local p = base + V3(700 * i, 0, 500 * i)
    -- 阿哈加尔第三版（纯沙丘）：不按坡度撒小石头了，本机摆的是 Map.TREES 里的仙人掌 / 枯树——挪到一棵树旁边去
    local TR = G.Map.TREES
    if TR and #TR > 0 then
      local t = TR[1 + (i * 97) % #TR]
      p = V3(t.x + 40, 0, t.z + 30)
    end
    local gy = G.Map.height(p.X, p.Z)
    R.as("client", function() cam.CFrame = CF(p.X, math.max(gy, 0) + 30, p.Z) end)
    local nNew = 0
    R.as("client", function() nNew = C.sceneryUpdate(200) end)
    local v1, f1 = count()
    if nNew > 0 and v1 > 0 then
      got = true
      check(f1 > 0, string.format("挪到第 %d 处：新摆出来的在淡入（摆着 %d 块、在淡 %d 块）", i, v1, f1))
      settle()
      R.run(1.6)
      local v2, f2 = count()
      check(f2 == 0 and v2 > 0, string.format("一秒多以后都淡入完了（摆着 %d 块、还在淡 %d 块）", v2, f2))
      break
    end
  end
  check(got, "挪了几处总有一处摆出了新的石头 / 仙人掌")
end

local errs = R.errors or {}
check(#errs == 0, "没有报错（" .. #errs .. "）" .. (errs[1] and ("：" .. tostring(errs[1]):sub(1, 300)) or ""))
if T.fails > 0 then TEST_CODE = 1 end
print(T.fails == 0 and "全部通过" or ("不对 " .. T.fails .. " 条"))

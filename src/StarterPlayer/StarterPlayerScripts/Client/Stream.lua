--!native
--!optimize 2
-- 全面大战场（客户端）——流式加载（Workspace.StreamingEnabled）的配套：用户 11-24 晚「streaming 优化」「各种 3A 游戏的那种优化」
--   地点文件里开了 streaming（tools/build_rbxlx.py、tools/build.luau 写的 Workspace 属性）以后，客户端只有身边一片（StreamingTargetRadius 以内）的
--   地图零件和地形；远处的地形照样画得出来（低细节），可是客户端的射线打不到它——激光测距、瞄准点、标点、舰炮的落点都会打空。
--   这里给一个统一的射线：先照常打 workspace:Raycast，打空了、又开着 streaming、射线朝下：按 Map.rayGround（地形本来就是按 Map.height 写的）找落点，
--   返回一个跟 RaycastResult 一样用的表（Position / Normal / Distance / Instance = Terrain / Material）
--   一直要在的东西（实体代理 Ents、玩家角色、舰队、据点）服务器设成 Persistent（Ents.lua、World.lua、Round.lua），不受这里管
--   G.streaming：这局开没开（地点文件决定，脚本改不了）；G.rayFar(起点, 向量, RaycastParams[, 朝上也算])；G.terrainBlocks(甲, 乙) 远处的地形挡不挡视线；
--   G.streamStats() 性能面板看；新流进来的东西淡入（下面「平滑出现」，用户 12-01）
local RS = game:GetService("ReplicatedStorage")

local Stream = {}

function Stream.init(G)
  local Map = G.Map or require(RS:WaitForChild("Map"))
  local on = false
  pcall(function() on = workspace.StreamingEnabled == true end)
  G.streaming = on
  local fallbacks = 0   -- 打空了按地形算出来的次数（性能面板、测试看）

  -- 地形的法线：高度的梯度
  local function normalAt(x, z)
    local e = 2
    local hx = (Map.height(x + e, z)) - (Map.height(x - e, z))
    local hz = (Map.height(x, z + e)) - (Map.height(x, z - e))
    return Vector3.new(-hx, 2 * e, -hz).Unit
  end

  --   any：朝上、水平的也按地形算（激光测距按一下打一次：往上坡打要测得到）；每帧都打的瞄准射线不给——朝天打空了还一步步走，白费时间
  -- 每帧都打的瞄准射线打空了要沿着射线一步步算地形高度（一次一百多次 Map.height）：用户 11-25「特别卡」「坦克一直在抽搐」——
  --   开服后远处的地形还在后台铺，坦克往远处瞄，每帧两三条都打空、都走一遍；改成每帧最多走 3 次（多的这一帧当打空），步子放大到全长的 1/64
  local frameN, frameUsed = 0, 0
  G.frameConn("stream", function() frameN += 1 end)
  local usedAt = -1
  function G.rayFar(o, v, params, any)
    local res = workspace:Raycast(o, v, params)
    if res or not G.streaming or (v.Y >= 0 and not any) then return res end
    if usedAt ~= frameN then usedAt, frameUsed = frameN, 0 end
    if not any and frameUsed >= 3 then return nil end
    frameUsed += 1
    local p, dist = Map.rayGround(o, v, (not any) and math.clamp(v.Magnitude / 64, 10, 80) or nil)
    if not p then return nil end
    fallbacks += 1
    local okM, mat = pcall(Map.material, p.X, p.Z, p.Y, 0)
    return { Position = p, Normal = normalAt(p.X, p.Z), Distance = dist, Instance = workspace.Terrain,
      Material = (okM and typeof(mat) == "EnumItem") and mat or Enum.Material.Ground, far = true }
  end

  -- 两点之间的视线被不被远处的地形挡住（普通射线打空以后再问这个）：没加载的山也算——飞机 HUD 挑一万多格外的敌机（TankHud.lua）。
  --   近处（3000 格以内）的地形一定加载着，普通射线已经算过了；只看远的，免得按公式算的地形和真地形差一两格、贴地的视线被误判挡住
  function G.terrainBlocks(from, to)
    if not G.streaming then return false end
    local v = to - from
    local L = v.Magnitude
    if L < 3000 then return false end
    local _, dist = Map.rayGround(from, v, math.clamp(L / 120, 8, 80))
    return dist ~= nil and dist < L - 6
  end

  ---------------------------------------------------------------- 平滑出现
  -- 用户 12-01「我需要平滑的streaming 而不是移动到一块突然蹦出来一个东西」：开着流式加载时，地图上的东西（房子、沙袋、残骸、电线杆……
  --   workspace.Map 里的）是服务器一批批送来的，到了就整个出现在眼前。这里让每一件刚到的东西淡入：
  --   · 到的那一下先全透明（LocalTransparencyModifier = 1：只改本机怎么画，不动零件自己的透明度，射线、碰撞照旧），
  --     FADE_T 秒里分 FADE_STEPS 步淡到原样（不是每帧改——一栋房子上百个零件，一步改一遍）；同一拍到的算一批，一起淡
  --   · 远处的楼、大块地面本来就有简化的替身垫着（Client/FarLod.lua）：真的淡入完了替身才收（G.streamFadeT），中间不露空
  --   · 本来就看不见的（碰撞盒、边界墙）不管；刚进服那几秒到的不淡（人还在加载画面 / 机库里）；带 NoFade 属性的不淡
  --   实体（车、飞机、人）、特效、远景替身不在 workspace.Map 里，不归这里管（实体是 Persistent，一直在）
  local FADE_T, FADE_STEPS = 0.9, 6
  G.streamFadeT = on and FADE_T or 0
  local fadeN, fadeLive = 0, 0   -- 一共淡入过多少件、现在正在淡的有多少件（性能面板、测试看）
  local now = os.clock
  local batches = {}   -- { t0 = 到的时刻, list = { 零件 / 贴花 }, v = 现在的 LocalTransparencyModifier }
  local cur = nil
  local function fadeAdd(inst, t)
    if not cur or t - cur.t0 > 0.12 then
      cur = { t0 = t, list = {}, v = 1 }
      batches[#batches + 1] = cur
    end
    inst.LocalTransparencyModifier = 1
    cur.list[#cur.list + 1] = inst
    fadeN += 1
    fadeLive += 1
  end
  -- 别的模块自己摆出来的东西（Client/Scenery.lua 的石头、灌木、椰枣树：走到跟前才摆）也用这一套淡入：G.fadeIn(零件表)。
  --   没开流式加载时照样有（石头、灌木是本机按距离摆的，跟流式加载无关）
  function G.fadeIn(list)
    local t = now()
    for _, p in ipairs(list) do
      if p.Transparency < 0.98 then fadeAdd(p, t) end
    end
  end
  local acc = 0
  local STEP_T = FADE_T / FADE_STEPS
  G.frameConn("streamFade", function(dt)
    if #batches == 0 then return end
    acc += dt or 0.016
    if acc < STEP_T * 0.5 then return end   -- 一步之内看两次：批和批到的时刻不一样，各走各的步
    acc = 0
    local t = now()
    for i = #batches, 1, -1 do
      local b = batches[i]
      local k = (t - b.t0) / FADE_T
      local v = (k >= 1) and 0 or (1 - math.floor(k * FADE_STEPS) / FADE_STEPS)
      if v ~= b.v then
        b.v = v
        for _, p in ipairs(b.list) do
          if p.Parent then p.LocalTransparencyModifier = v end
        end
      end
      if k >= 1 then
        fadeLive -= #b.list
        table.remove(batches, i)
        if b == cur then cur = nil end
      end
    end
  end)
  if on then
    local quietUntil = now() + 6
    local function add(inst)
      local isPart = inst:IsA("BasePart")
      if not (isPart or inst:IsA("Decal")) then return end
      if isPart and inst.Transparency >= 0.98 then return end
      local t = now()
      if t < quietUntil or inst:GetAttribute("NoFade") then return end
      fadeAdd(inst, t)
    end
    local watched = nil
    local function watch()
      local map = workspace:FindFirstChild("Map")
      if not map or map == watched then return end
      watched = map
      map.DescendantAdded:Connect(function(inst)
        local ok, err = pcall(add, inst)
        if not ok and G.reportError then G.reportError("流式淡入", err) end
      end)
    end
    watch()
    workspace.ChildAdded:Connect(function(c) if c.Name == "Map" then watch() end end)
    G.streamFadeNow = function() quietUntil = 0 end   -- 测试用：不等进服那几秒
  end

  ---------------------------------------------------------------- 地形没烘焙的提示（只在 Studio 里）
  -- 用户 12-01「然后就是游戏现在非常的卡」「移动到一块突然蹦出来一个东西」：地点文件里的地形没烘焙（或者烘的是旧版本）时，
  --   服务器开服以后在后台写十几二十分钟地形（workspace 属性 TerrainBusy）——Studio 里服务器、客户端在同一台电脑上，这期间一直卡，
  --   地面一块块冒出来。Output 里每 30 秒有一行，但没人看：进了战场以后在屏幕上说一声（每 90 秒一次，写完就不说了）
  do
    local RunService = game:GetService("RunService")
    local okS, studio = pcall(function() return RunService:IsStudio() end)
    if okS and studio then
      task.spawn(function()
        task.wait(12)
        local said = 0
        while said < 6 do
          if workspace:GetAttribute("TerrainBusy") ~= true then break end
          local cam = workspace.CurrentCamera
          local zn = cam and Map.Zones and Map.Zones.of(cam.CFrame.Position.X, cam.CFrame.Position.Z) or "battle"
          if zn == "battle" and G.toast and G.T and G.unbakedToast == true then   -- 12-06：右上角已经写着「地形载入 %」，屏幕中间不再每 90 秒弹一条红字（G.unbakedToast = true 才弹）
            G.toast(G.T("sys.unbaked"), "bad")
            said += 1
            G.unbakedSaid = said   -- 测试用
            task.wait(90)
          else
            task.wait(3)
          end
        end
      end)
    end
  end

  function G.streamStats()
    local map = workspace:FindFirstChild("Map")
    local n = 0
    if map then n = #map:GetDescendants() end
    return { on = G.streaming, mapInst = n, fallbacks = fallbacks, faded = fadeN, fading = fadeLive }
  end
end

return Stream

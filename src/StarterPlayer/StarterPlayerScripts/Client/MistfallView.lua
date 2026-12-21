--!optimize 2
-- 全面大战场（客户端）——《雾冠河谷》本机这一侧（12-21；Map.id == "mistfall" 时才干活）
--   看得见的东西是地点文件里 codex 摆的零件（Workspace.Rainforest），这里只管声音：
--   · 河水声：镜头离水面近了有流水声（同赤桥雪谷的做法：Roblox 自带的风声采样截一段、削掉低音，两层叠着）
--   · 瀑布声：离瀑布落水的地方（MistfallMeta.falls，十五处）近了多一层低沉的轰响，越近越响
--   嫌吵：G.mfView.river.vol / falls.vol 改小，0 就没有
local RunService = game:GetService("RunService")
local RS = game:GetService("ReplicatedStorage")
local MistfallView = {}
local V, CF = Vector3.new, CFrame.new
local sin, cos, sqrt, max, min = math.sin, math.cos, math.sqrt, math.max, math.min

function MistfallView.init(G)
  local Map = G.Map
  local st = { on = false, river = { r = 240, vol = 0.55, k = 0, want = 0, t = 0 }, falls = { r = 460, vol = 0.8, k = 0, want = 0 } }
  G.mfView = st
  local folder, META = nil, nil
  local function layer(parent, id, lo, hi, speed, eq, far)
    local s = Instance.new("Sound")
    s.Name = "Water"
    s.SoundId = id
    s.Looped = true
    s.Volume = 0
    s.PlaybackSpeed = speed
    s.RollOffMode = Enum.RollOffMode.InverseTapered
    s.RollOffMinDistance, s.RollOffMaxDistance = 70, far
    pcall(function()
      s.PlaybackRegionsEnabled = true
      s.LoopRegion = NumberRange.new(lo, hi)
    end)
    local e = Instance.new("EqualizerSoundEffect")
    e.LowGain, e.MidGain, e.HighGain = eq[1], eq[2], eq[3]
    e.Parent = s
    if G.sndOutside then pcall(G.sndOutside, s) end
    s.Parent = parent
    return s
  end
  local function emitter(name)
    local p = Instance.new("Part")
    p.Name = name
    p.Anchored, p.Transparency = true, 1
    p.CanCollide, p.CanQuery, p.CanTouch = false, false, false
    p.Size = V(1, 1, 1)
    p.Parent = folder
    return p
  end
  local function fade(Q, dt)
    Q.k += (Q.want - Q.k) * min(1, dt * 1.5)
    if Q.k < 0.01 and Q.want == 0 then
      Q.k = 0
      if Q.a and Q.a.IsPlaying then
        Q.a:Stop()
        Q.b:Stop()
      end
      return false
    end
    return true
  end
  local function step(cp, now, dt)
    local ids = G.sndIds
    if not (ids and ids.WIND) then return end
    local RV, FA = st.river, st.falls
    if now - RV.t > 0.4 then
      RV.t = now
      -- 离镜头最近的水面：脚下就是的话就是脚下，不然周围三圈各 12 个方向找
      local bx, bz, bd = nil, nil, 1e9
      if Map.terrain(cp.X, cp.Z) < -0.6 then
        bx, bz, bd = cp.X, cp.Z, 0
      else
        for ring = 1, 3 do
          local r = ring * RV.r / 3
          for k = 0, 11 do
            local a = k * math.pi / 6 + ring * 0.26
            local x, z = cp.X + sin(a) * r, cp.Z + cos(a) * r
            if not bx and Map.terrain(x, z) < -0.6 then bx, bz, bd = x, z, r end
          end
          if bx then break end
        end
      end
      if bx and RV.vol > 0 then
        local up = max(cp.Y, 0)
        RV.want = math.clamp(1 - (sqrt(bd * bd + up * up) - 50) / (RV.r - 50), 0, 1)
        RV.pos = V(bx, 1, bz)
      else
        RV.want = 0
      end
      -- 最近的瀑布
      local best, bp = 1e9, nil
      for _, f in ipairs(META.falls) do
        local d = (V(f[1], f[2], f[3]) - cp).Magnitude
        if d < best then best, bp = d, f end
      end
      if bp and best < FA.r and FA.vol > 0 then
        FA.want = math.clamp(1 - (best - 60) / (FA.r - 60), 0, 1)
        FA.pos = V(bp[1], bp[2] + 6, bp[3])
      else
        FA.want = 0
      end
      st.nearFall = bp and best or nil
    end
    if fade(RV, dt) then
      if not RV.part then
        RV.part = emitter("RiverSound")
        RV.a = layer(RV.part, ids.WIND, 2.0, 5.2, 1.35, { -20, -3, 3 }, RV.r * 1.6)
        RV.b = layer(RV.part, ids.WIND, 2.6, 4.9, 0.8, { -12, 0, -6 }, RV.r * 1.6)
      end
      if RV.pos then RV.part.CFrame = CF(RV.pos) end
      RV.a.Volume, RV.b.Volume = RV.k * RV.vol, RV.k * RV.vol * 0.75
      if not RV.a.IsPlaying then
        RV.a:Play()
        RV.b:Play()
      end
    end
    if fade(FA, dt) then
      if not FA.part then
        FA.part = emitter("FallsSound")
        FA.a = layer(FA.part, ids.WIND, 1.2, 5.6, 0.62, { 2, -2, -14 }, FA.r * 1.5)   -- 低沉的轰响
        FA.b = layer(FA.part, ids.WIND, 2.2, 5.0, 1.1, { -16, -2, 2 }, FA.r * 1.5)    -- 水砸下来的哗哗声
      end
      if FA.pos then FA.part.CFrame = CF(FA.pos) end
      FA.a.Volume, FA.b.Volume = FA.k * FA.vol, FA.k * FA.vol * 0.6
      if not FA.a.IsPlaying then
        FA.a:Play()
        FA.b:Play()
      end
    end
  end
  local function stopAll()
    for _, Q in ipairs({ st.river, st.falls }) do
      Q.k, Q.want = 0, 0
      if Q.a and Q.a.IsPlaying then
        Q.a:Stop()
        Q.b:Stop()
      end
    end
  end
  RunService.Heartbeat:Connect((G.perfWrap or function(_, f) return f end)("mistfall", function(dt)
    local on = Map.id == "mistfall"
    if on ~= st.on then
      st.on = on
      if on then
        META = META or require(RS:WaitForChild("MistfallMeta"))
        if not folder then
          folder = Instance.new("Folder")
          folder.Name = "MistfallView"
          folder.Parent = workspace
        end
      else
        stopAll()
      end
    end
    if not on then return end
    local cam = workspace.CurrentCamera
    if not cam then return end
    pcall(step, cam.CFrame.Position, os.clock(), (type(dt) == "number" and dt > 0) and min(dt, 0.1) or 1 / 60)
  end))
end

return MistfallView

--!optimize 2
-- 全面大战场（客户端）——炮塔顶上的激光压制装置（99A 的 JD-3；用户 12-29「99a那个激光照射能动」）
--   原来和炮塔焊死成一块；现在拆成两组（tools/models/vehart.py 的 MOVE）：底座绕竖轴转（las）、机头俯仰（lah），转轴在元数据 las = { p 底座, g 机头 }（VehArt.lua 从包里带出来）。
--   · 自己开的：跟着乘员看的方向转（镜头朝哪它朝哪，转速有限、起停有缓冲）；
--   · 别人的：慢慢地左右搜索，停一停、看一看，换个方向；
--   · 被敌方激光照到（测距、照射、驾束弹：服务器 Kit.lua 广播 lased）：快速甩过去对准激光来的方向，盯四五秒；
--   · 压制成功（服务器广播 dazzle）：镜头亮起来，一道很淡的绿光照向来袭方向，一秒多就收。
--   G.lasStep(v, M, tF, dt, own, far) → 底座、机头的 CFrame，还在不在转（View.lua 每帧摆零件时叫）
local LasHead = {}

function LasHead.init(G)
  local CF, V = CFrame.new, Vector3.new
  local FAST, SLOW, SCAN = 170, 75, 26      -- 告警、跟着看、搜索时的转速（度 / 秒）
  local LO, HI = -8, 60                      -- 机头俯仰的上下限
  G.fxExtra = G.fxExtra or {}

  local function turn(cur, want, rate, dt)   -- 转角走近路；快到了慢下来，不是一下子停死
    local d = (want - cur + 180) % 360 - 180
    local k = rate * math.clamp(math.abs(d) / 9, 0.12, 1) * dt
    return cur + math.clamp(d, -k, k), math.abs(d)
  end

  G.lasStep = function(v, M, tF, dt, own, far)
    local base = tF * CF(M.laspiv)
    if v.wrecked then   -- 车没了：停在最后的样子，机头耷拉下来
      v.lasP = (v.lasP or 0) + (LO - (v.lasP or 0)) * math.min(1, dt * 2)
      local bF = base * CFrame.Angles(0, -math.rad(v.lasY or 0), 0)
      return bF, bF * CF(M.lahpiv) * CFrame.Angles(math.rad(v.lasP), 0, 0), false
    end
    local now = os.clock()
    v.lasY, v.lasP = v.lasY or 0, v.lasP or 0
    local wy, wp, rate = v.lasWy or 0, v.lasWp or 0, SCAN
    local dir = nil
    if v.lasAt and now < (v.lasTill or 0) then
      dir, rate = v.lasAt - base.Position, FAST
    elseif own then
      local cam = workspace.CurrentCamera
      if cam then dir, rate = cam.CFrame.LookVector, SLOW end
    elseif not far and now >= (v.lasNext or 0) then   -- 换个方向搜索
      v.lasNext = now + 2.5 + math.random() * 4.5
      wy, wp = (math.random() - 0.5) * 210, math.random() * 14 - 2
    end
    if dir and dir.Magnitude > 1e-3 then
      local l = tF:VectorToObjectSpace(dir.Unit)
      if V(l.X, 0, l.Z).Magnitude > 0.05 then wy = math.deg(math.atan2(l.X, -l.Z)) end
      wp = math.deg(math.asin(math.clamp(l.Y, -1, 1)))
    end
    wp = math.clamp(wp, LO, HI)
    v.lasWy, v.lasWp = wy, wp
    local dy, dp
    v.lasY, dy = turn(v.lasY, wy, rate, dt)
    v.lasP, dp = turn(v.lasP, wp, rate * 0.6, dt)
    local bF = base * CFrame.Angles(0, -math.rad(v.lasY), 0)
    return bF, bF * CF(M.lahpiv) * CFrame.Angles(math.rad(v.lasP), 0, 0), dy > 0.05 or dp > 0.05
  end

  -- 被激光照到：甩过去对准（服务器 Kit.lua lwsPing）
  G.fxExtra.lased = function(e)
    local v = e.id and G.viewById and G.viewById(e.id)
    if v and v.M and v.M.laspiv and typeof(e.p) == "Vector3" then
      v.lasAt, v.lasTill = e.p, os.clock() + 4.8
    end
  end

  -- 压制：镜头亮、一道淡淡的绿光（空气里的尘照出来的，看得见一点就够，不是科幻片的光剑）
  local old = G.fxExtra.dazzle
  G.fxExtra.dazzle = function(e)
    local v = e.id and G.viewById and G.viewById(e.id)
    local M = v and v.M
    if not (M and M.laspiv and v.tF) then
      if old then old(e) end
      return
    end
    task.spawn(function()
      local host = Instance.new("Part")
      host.Anchored, host.CanCollide, host.CanQuery, host.CanTouch = true, false, false, false
      host.Transparency, host.Size = 1, V(0.1, 0.1, 0.1)
      host.Parent = G.fxFolder or workspace
      local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
      a0.Parent, a1.Parent = host, host
      local lamp = Instance.new("PointLight")
      lamp.Color, lamp.Range, lamp.Brightness, lamp.Shadows = Color3.fromRGB(150, 255, 190), 9, 0, false
      lamp.Parent = host
      local bm = Instance.new("Beam")
      bm.Attachment0, bm.Attachment1 = a0, a1
      bm.Width0, bm.Width1, bm.FaceCamera, bm.Segments = 0.22, 1.6, true, 1
      bm.Color = ColorSequence.new(Color3.fromRGB(150, 255, 196))
      bm.LightEmission, bm.LightInfluence = 1, 0
      bm.Parent = host
      local t0 = os.clock()
      while os.clock() - t0 < 1.35 do
        local x = (os.clock() - t0) / 1.35
        local k = math.min(1, x * 9) * (1 - math.clamp((x - 0.72) / 0.28, 0, 1)) * (0.82 + 0.18 * math.sin(x * 90))
        if not v.tF or v.wrecked then break end
        local bF = v.tF * CF(M.laspiv) * CFrame.Angles(0, -math.rad(v.lasY or 0), 0)
        local hF = bF * CF(M.lahpiv) * CFrame.Angles(math.rad(v.lasP or 0), 0, 0)
        host.CFrame = hF * CF(0, 0, -(M.lasMuz or 0.62))
        a1.Position = V(0, 0, -420)
        lamp.Brightness = 2.2 * k
        bm.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1 - 0.34 * k), NumberSequenceKeypoint.new(0.25, 1 - 0.12 * k), NumberSequenceKeypoint.new(1, 1) })
        task.wait()
      end
      host:Destroy()
    end)
  end
end

return LasHead

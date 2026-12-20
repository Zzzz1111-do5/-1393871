-- Roblox全面大战场（客户端）——飞机机动的云雾和音爆（用户：飞机机动的云雾效果和音爆）
--   翼尖涡流：过载 3 g 以上两个翼尖各拖一条细白线（Trail），拉得越狠越浓、越长
--   机翼水汽：过载 4.5 g 以上机翼上表面冒一层贴着翼面的白雾（粒子锁在机翼上，一出来就散），越狠越厚
--   蒸汽锥：速度到音障附近（这个游戏的速度比例里，带加力的战斗机军推速度的 1.18 倍算音速）机身中段一圈白雾
--   音爆：从音障下面冲过去的那一下——开飞机的人听到闷闷的一声、镜头震一下；外面的人按距离晚到（声速 340 米 / 秒），两声连着的「嘭——嘭」
--   自己开的用本地算的过载和速度（Fly.lua 的 st.gLoad、st.spd），别人的按位置变化估（View 的 v.fl.vel，平滑过）；只管 2500 格以内的
local RS = game:GetService("ReplicatedStorage")

local AirFx = {}

function AirFx.init(G)
  local AD = require(RS:WaitForChild("AirDefs"))
  local AM = require(script.Parent:WaitForChild("AirModels"))
  local Motion = require(script.Parent:WaitForChild("AirMotion"))
  local smooth = Motion.smooth
  local V = Vector3.new
  local CF = CFrame.new
  local RGB = Color3.fromRGB
  local GR = AD.GRAV or 27.5
  local SOUND = 340 * (AD.M or 2.8)   -- 声速（格 / 秒）
  local SMOKE = "rbxasset://textures/particles/smoke_main.dds"
  local NEAR = 2500
  -- 不同机型共用 33 档浓度。同一画质下不用在每帧分配序列。
  local fade = {}
  local nk = NumberSequenceKeypoint.new
  for level = 0, 32 do
    local a = level / 32
    fade[level] = NumberSequence.new({
      nk(0, 1 - 0.2 * a), nk(0.085, 1 - 0.64 * a), nk(0.26, 1 - 0.4 * a), nk(0.7, 1 - 0.135 * a), nk(1, 1)
    })
  end
  local state = setmetatable({}, { __mode = "k" })   -- [视图] = 这架飞机的拖线、水汽、蒸汽锥和估的过载

  -- 这个游戏的「音障」：飞机的速度按真实的一半左右算，带加力的战斗机推满加力才过得去
  local function mach1(d) return (d.ab and d.vMil) and d.vMil * 1.18 or nil end
  G.airMach1 = mach1

  local function mount(M, cf0, size, side)
    local p = Instance.new("Part")
    p.Name = "FxMount"
    p.Size = size or V(0.2, 0.2, 0.2)
    p.Transparency = 1
    p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
    AM.attach(M, p, cf0, side)
    return p
  end
  local function mist(parent, size, life)
    local pe = Instance.new("ParticleEmitter")
    pe.Name = "Vapor"
    pe.Texture = SMOKE
    pe.Color = ColorSequence.new(RGB(238, 242, 246))
    pe.LightEmission, pe.LightInfluence = 0.25, 0.8
    pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, size[1]), NumberSequenceKeypoint.new(1, size[2]) })
    pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.55), NumberSequenceKeypoint.new(1, 1) })
    pe.Lifetime = NumberRange.new(life[1], life[2])
    pe.Speed = NumberRange.new(0.5, 2)
    pe.EmissionDirection = Enum.NormalId.Top
    pe.LockedToPart = true   -- 贴着机翼（不锁就被几百格每秒的飞机甩成一长条）
    pe.Rotation = NumberRange.new(0, 360)
    pe.RotSpeed = NumberRange.new(-40, 40)
    pe.Rate = 0
    pe.Enabled = false
    pe.Parent = parent
    return pe
  end

  -- 第一次用到时挂上：翼尖两条拖线、两边机翼上表面的水汽、机身中段的蒸汽锥
  local function build(v)
    local M, d = v.M, v.def
    local S = { M = M, vapor = {}, ring = {}, width = math.clamp(d.W / 36, 0.7, 1.7) }
    local tR, tL = AM.tips(M)
    S.trails = {}
    if tR and tL then
      for _, tip in ipairs({ tR, tL }) do
        local p = mount(M, CF(tip), nil, tip.X > 0 and 1 or -1)
        local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
        a0.Position, a1.Position = V(0, 0.16 * S.width, 0), V(0, -0.16 * S.width, 0)
        a0.Parent, a1.Parent = p, p
        local tr = Instance.new("Trail")
        tr.Name = "Vortex"
        tr.Attachment0, tr.Attachment1 = a0, a1
        tr.Lifetime, tr.MaxLength = 0.4, d.L * 5.2
        tr.MinLength = 0.2
        tr.FaceCamera = true
        tr.LightEmission, tr.LightInfluence = 0.35, 0.7
        tr.Color = ColorSequence.new(RGB(240, 244, 248))
        tr.Transparency = fade[0]
        tr.WidthScale = NumberSequence.new({ nk(0, 0.19), nk(0.12, 0.42), nk(0.66, 0.76), nk(1, 1) })
        tr.Enabled = false
        tr.Parent = p
        table.insert(S.trails, tr)
      end
      -- 机翼上表面：翼根到翼尖八成、翼尖往前一截（弦长按机身长估）
      local chord = d.L * 0.18
      for _, tip in ipairs({ tR, tL }) do
        local half = math.abs(tip.X) * 0.4
        local c = V(tip.X * 0.5, tip.Y + 0.6, tip.Z - chord * 0.6)
        local p = mount(M, CF(c), V(half * 2, 0.4, chord), tip.X > 0 and 1 or -1)
        table.insert(S.vapor, mist(p, { 1.48 * S.width, 3.24 * S.width }, { 0.105, 0.21 }))
      end
    end
    if mach1(d) then
      -- 发射点组成截面环。水汽一边径向膨胀一边向后流，勾出空心的锥面。
      local p = mount(M, CF(0, 0, -d.L * 0.055), V(math.max(d.W * 0.1, 2), d.H * 0.39, 0.74))
      S.cone = mist(p, { 1.8 * S.width, 4.6 * S.width }, { 0.07, 0.14 })
      S.hub = p
    end
    S.n = 1
    return S
  end

  local function ring(S, d)
    local scale = S.width
    for i = 1, 8 do
      local angle = i * math.pi / 4
      local ray = V(math.cos(angle), math.sin(angle), 0)
      local origin = ray * (1.66 * scale)
      local a = Instance.new("Attachment")
      a.Name = "SonicArc"
      a.CFrame = CFrame.lookAt(origin, origin + ray + V(0, 0, 1.72))
      a.Parent = S.hub
      local pe = mist(a, { 2.65 * scale, 5.73 * scale }, { 0.115, 0.173 })
      pe.Name = "Condensation"
      pe.EmissionDirection = Enum.NormalId.Front
      pe.SpreadAngle = Vector2.new(8, 7)
      pe.Speed = NumberRange.new(d.L * 1.12, d.L * 1.69)
      pe.Transparency = NumberSequence.new({ nk(0, 0.96), nk(0.29, 0.73), nk(1, 1) })
      S.ring[i] = pe
    end
  end

  local function spray(pe, rate, clear)
    rate = math.floor(rate + 0.5)
    if pe.Enabled ~= (rate > 0) then pe.Enabled = rate > 0 end
    if pe.Rate ~= rate then pe.Rate = rate end
    if clear then pe:Clear() end
  end
  local function stop(S)
    for _, tr in ipairs(S.trails) do tr.Enabled = false tr:Clear() end
    for _, pe in ipairs(S.vapor) do spray(pe, 0, true) end
    if S.cone then spray(S.cone, 0, true) end
    for _, pe in ipairs(S.ring) do spray(pe, 0, true) end
    S.active, S.prevV, S.prevPos, S.sup, S.n = false, nil, nil, nil, 1
  end

  local function wing(S, i, load, show, quality)
    local tr = S.trails[i]
    if not tr then return end
    local strength = show and smooth((load - 2.93) / 3.14) or 0
    local level = math.floor(32 * math.sqrt(strength) * quality + 0.5)
    if tr.Enabled ~= (level > 0) then tr.Enabled = level > 0 end
    if tr.Transparency ~= fade[level] then
      tr.Transparency, tr.Lifetime = fade[level], 0.21 + 0.60 * level / 32
    end
    if not show then tr:Clear() end
    local cloud = show and smooth((load - 4.47) / 2.34) or 0
    spray(S.vapor[i], 161 * cloud * quality, not show)
  end

  local acc = 0
  function G.stepAirFx(dt)
    acc += dt
    if acc < 0.05 then return end
    local step = acc
    acc = 0
    local cam = workspace.CurrentCamera
    local cp = cam.CFrame.Position
    local st = G.fly
    for em, v in pairs(G.views or {}) do
      local d, S = v.def, state[v]
      if v.kind == "air" and v.M and d and d.kind == "jet" and em.Parent and not em:GetAttribute("Wreck") then
        local cf = v.cf or v.root.CFrame
        local pos = cf.Position
        local dist = (pos - cp).Magnitude
        if dist < NEAR then
          if not S or S.M ~= v.M then S = build(v) state[v] = S end
          local own = st and st.em == em and st
          local vel = (v.fl and v.fl.vel) or v.vel or V()
          local jump = S.prevPos and (pos - S.prevPos).Magnitude > math.max(150, step * (d.vMax or 800) * 1.85)
          if jump or step > 0.45 then stop(S) end
          S.active, S.prevPos = true, pos
          local n, spd
          if own then
            n, spd = own.gLoad or 1, own.spd or 0
            S.prevV = nil
          else
            -- 远端的快照速度在 v.fl.vel。只取机翼法向分量，油门加速不应凭空拉出白线。
            spd = vel.Magnitude
            if S.prevV then
              local a = (vel - S.prevV) / step + V(0, GR, 0)
              local load = math.clamp(a:Dot(cf.UpVector) / GR, -3, 10)
              S.n = S.n + (load - S.n) * (1 - math.exp(-step / 0.19))
            end
            S.prevV, n = vel, S.n
          end
          local quality = math.clamp(G.perfK or 1, 0.3, 1) * (1 - smooth((dist - 740) / 1760))
          local fly = spd > (d.stall or 60) * 1.2 and not jump and not (own and own.ground)
          local gone, c = v.M.wingGone, v.c
          local open = not c or (c.fold or 0) < 0.025
          wing(S, 1, n, fly and open and not (gone and gone.R), quality)
          wing(S, 2, n, fly and open and not (gone and gone.L), quality)
          local m1 = mach1(d)
          if m1 then
            local m = spd / m1
            local band = smooth((m - 0.94) / 0.052) * (1 - smooth((m - 1.008) / 0.057)) * quality
            if not fly then band = 0 end
            if band > 0.02 and #S.ring == 0 and dist < 920 then ring(S, d) end
            spray(S.cone, 112 * band, jump)
            for _, pe in ipairs(S.ring) do spray(pe, dist < 920 and 27 * band or 0, jump) end
            -- 第一次看见、传送或切换机模时建立基线，不能把已超音速当作刚突破。
            if S.sup == nil then S.sup = m >= 1 end
            if m >= 1 and not S.sup then
              S.sup = true
              if not jump then
                if quality > 0.1 then S.cone:Emit(math.floor(32 * quality)) end
                if own then
                  if G.sfx then G.sfx("sonic", nil, { vol = 0.5, hiCut = -12 }) end   -- 座舱里：闷闷的一声
                  if G.shake then G.shake(0.25) end
                elseif G.sfx then
                  G.sfx("sonic", pos, { delay = (pos - cp).Magnitude / SOUND, rmin = 300, rmax = 6000 })   -- 外面：按距离晚到
                end
              end
            elseif m < 0.97 then
              S.sup = false
            end
          end
        elseif S and S.active then
          stop(S)
        end
      elseif S and S.active then
        stop(S)
      end
    end
  end
end

return AirFx

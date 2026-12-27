--!optimize 2
-- 「铁冠」客户端：箭（按服务器给的落点和飞行时间画抛物线，落地扎在地上留一阵）、兵器相撞的火星、冲锋撞上的尘土、声音（只放镜头附近的）。
--   声音只用 Roblox 自带的（rbxasset://sounds/…：老剑的挥砍、出鞘、落地闷响），不靠外部素材 ID。
local Fx = {}

function Fx.init(C)
  local D = C.D
  local M = D.M
  local V3, CFn = Vector3.new, CFrame.new
  local max, random = math.max, math.random
  local folder = Instance.new("Folder")
  folder.Name = "MedFx"
  folder.Parent = workspace

  ---------------------------------------------------------------- 箭
  local ARROW = V3(0.09, 0.09, 2.7)
  local function newArrow()
    local p = Instance.new("Part")
    p.Size = ARROW
    p.Color = Color3.fromRGB(70, 52, 36)
    p.Material = Enum.Material.Wood
    p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
    p.Parent = folder
    -- 白羽毛
    local f = Instance.new("Part")
    f.Size = V3(0.28, 0.04, 0.5)
    f.Color = Color3.fromRGB(230, 226, 214)
    f.Material = Enum.Material.Fabric
    f.Anchored, f.CanCollide, f.CanQuery, f.CanTouch, f.CastShadow = true, false, false, false, false
    f.Parent = p
    return { p = p, f = f }
  end
  local flying, stuck, pool = {}, {}, {}
  local MAXSTUCK = 650
  local FAR = CFn(0, -5000, 0)

  local function hAt(x, z) return C.map and C.map.h(x, z) or 0 end

  C.on("arrow", function(s, x, z, T, t0)
    if not s or not C.map then return end
    local a = table.remove(pool) or newArrow()
    local sx, sz = s.x or x, s.z or z
    local y0 = hAt(sx, sz) + 1.6 * M
    local y1 = hAt(x, z)
    flying[#flying + 1] = { a = a, p0 = V3(sx, y0, sz), p1 = V3(x, y1, z), T = max(0.3, T), t0 = t0, apex = 9.8 * T * T / 8 * M * 0.85 }
    if s.has then C.sound("loose", V3(sx, y0, sz), 0.35, 1.5 + random() * 0.3) end
  end)

  local function stick(fa, endCF)
    local a = fa.a
    a.p.CFrame = endCF
    a.f.CFrame = endCF * CFn(0, 0, 1.1)
    stuck[#stuck + 1] = a
    if #stuck > MAXSTUCK then
      local old = table.remove(stuck, 1)
      old.p.CFrame = FAR
      old.f.CFrame = FAR
      pool[#pool + 1] = old
    end
  end

  local parts, cfs = {}, {}
  C.step("fx", 40, function(dt)
    if #flying == 0 then return end
    local rt = C.serverNow() - D.DELAY
    table.clear(parts)
    table.clear(cfs)
    local keep = {}
    for _, fa in ipairs(flying) do
      local u = (rt - fa.t0) / fa.T
      if u >= 1 then
        -- 落地：沿最后的方向扎进地里一截
        local dir = (fa.p1 - fa.p0)
        local hv = V3(dir.X, 0, dir.Z)
        local vdown = V3(0, -fa.apex * 4 / fa.T, 0) * 0.6
        local look = (hv.Unit * hv.Magnitude / fa.T + vdown)
        local cf = CFrame.lookAt(fa.p1, fa.p1 + look.Unit) * CFn(0, 0, -0.6)
        stick(fa, cf)
      elseif u > 0 then
        local p = fa.p0:Lerp(fa.p1, u) + V3(0, 4 * fa.apex * u * (1 - u), 0)
        local du = 0.01
        local p2 = fa.p0:Lerp(fa.p1, u + du) + V3(0, 4 * fa.apex * (u + du) * (1 - u - du), 0)
        local cf = CFrame.lookAt(p, p2)
        parts[#parts + 1] = fa.a.p
        cfs[#cfs + 1] = cf
        parts[#parts + 1] = fa.a.f
        cfs[#cfs + 1] = cf * CFn(0, 0, 1.1)
        keep[#keep + 1] = fa
      else
        keep[#keep + 1] = fa
      end
    end
    flying = keep
    if #parts > 0 then workspace:BulkMoveTo(parts, cfs, Enum.BulkMoveMode.FireCFrameChanged) end
  end)

  C.on("battle", function()
    for _, fa in ipairs(flying) do fa.a.p.CFrame = FAR fa.a.f.CFrame = FAR pool[#pool + 1] = fa.a end
    for _, a in ipairs(stuck) do a.p.CFrame = FAR a.f.CFrame = FAR pool[#pool + 1] = a end
    flying, stuck = {}, {}
  end)

  ---------------------------------------------------------------- 火星、尘土
  local holder = Instance.new("Part")
  holder.Name = "FxHolder"
  holder.Transparency = 1
  holder.Size = V3(1, 1, 1)
  holder.Anchored, holder.CanCollide, holder.CanQuery, holder.CanTouch = true, false, false, false
  holder.Parent = folder
  local att = Instance.new("Attachment")
  att.Parent = holder
  local sparks = Instance.new("ParticleEmitter")
  sparks.Enabled = false
  sparks.LightEmission = 1
  sparks.Color = ColorSequence.new(Color3.fromRGB(255, 220, 150), Color3.fromRGB(255, 140, 60))
  sparks.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.18), NumberSequenceKeypoint.new(1, 0) })
  sparks.Lifetime = NumberRange.new(0.12, 0.3)
  sparks.Speed = NumberRange.new(10, 24)
  sparks.SpreadAngle = Vector2.new(180, 180)
  sparks.Acceleration = V3(0, -40, 0)
  sparks.Drag = 3
  sparks.Parent = att
  local dust = Instance.new("ParticleEmitter")
  dust.Enabled = false
  dust.Color = ColorSequence.new(Color3.fromRGB(150, 134, 108))
  dust.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.55), NumberSequenceKeypoint.new(1, 1) })
  dust.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 3), NumberSequenceKeypoint.new(1, 9) })
  dust.Lifetime = NumberRange.new(1.4, 2.4)
  dust.Speed = NumberRange.new(2, 6)
  dust.SpreadAngle = Vector2.new(70, 70)
  dust.Rotation = NumberRange.new(0, 360)
  dust.RotSpeed = NumberRange.new(-30, 30)
  dust.Drag = 1.5
  dust.Parent = att

  local function near(p, r)
    local cam = workspace.CurrentCamera
    return cam and (cam.CFrame.Position - p).Magnitude < (r or 260)
  end

  C.on("clash", function(s, shield)
    if not s or not s.has then return end
    local p = V3(s.x, hAt(s.x, s.z) + 1.3 * M, s.z)
    if not near(p) then return end
    holder.CFrame = CFn(p)
    sparks:Emit(shield and 4 or 9)
    C.sound(shield and "shield" or "clash", p, 0.55, 0.9 + random() * 0.25)
  end)
  C.on("strike", function(s)
    if not s or not s.has then return end
    local p = V3(s.x, hAt(s.x, s.z) + 1.2 * M, s.z)
    if near(p, 180) and random() < 0.35 then C.sound("swing", p, 0.3, 0.95 + random() * 0.2) end
  end)
  C.on("died", function(s)
    if not s or not s.has then return end
    local p = V3(s.x, hAt(s.x, s.z) + 0.5, s.z)
    if near(p, 200) then C.sound("fall", p, 0.5, 0.8 + random() * 0.3) end
  end)
  C.on("charge", function(u)
    if not u or not C.unitPos then return end
    local x, z = C.unitPos(u)
    if not x then return end
    local p = V3(x, hAt(x, z) + 1, z)
    holder.CFrame = CFn(p)
    dust:Emit(14)
    if near(p, 400) then C.sound("fall", p, 0.9, 0.55) end
  end)

  ---------------------------------------------------------------- 声音（只用自带的）
  local SND = {
    clash = "rbxasset://sounds/swordslash.wav",
    swing = "rbxasset://sounds/swordlunge.wav",
    shield = "rbxasset://sounds/unsheath.wav",
    loose = "rbxasset://sounds/swordlunge.wav",
    fall = "rbxasset://sounds/action_jump_land.mp3",
  }
  -- 声音挂在原点一块不动的零件下面（附件的 Position 就是世界坐标）
  local sholder = Instance.new("Part")
  sholder.Name = "SoundHolder"
  sholder.Transparency = 1
  sholder.Size = V3(1, 1, 1)
  sholder.CFrame = CFn()
  sholder.Anchored, sholder.CanCollide, sholder.CanQuery, sholder.CanTouch = true, false, false, false
  sholder.Parent = folder
  local spool = {}
  local nextS = 1
  for i = 1, 14 do
    local a = Instance.new("Attachment")
    a.Parent = sholder
    local s = Instance.new("Sound")
    s.RollOffMaxDistance = 320
    s.RollOffMinDistance = 18
    s.Parent = a
    spool[i] = { a = a, s = s }
  end
  local lastT = {}
  function C.sound(kind, pos, vol, pitch)
    if C.volume == 0 then return end
    local now = os.clock()
    if lastT[kind] and now - lastT[kind] < 0.05 then return end
    lastT[kind] = now
    local e = spool[nextS]
    nextS = (nextS % #spool) + 1
    e.a.Position = pos
    e.s.SoundId = SND[kind] or SND.clash
    e.s.Volume = (vol or 0.5) * (C.volume or 1)
    e.s.PlaybackSpeed = pitch or 1
    e.s.TimePosition = 0
    e.s:Play()
  end
end

return Fx

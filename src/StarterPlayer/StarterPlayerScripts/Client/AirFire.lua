--!optimize 2
-- 全面大战场（客户端）——飞机着火、冒烟、漏油的样子（用户 12-02「目前飞机爆炸后不符合物理引擎」「包括着火啥的」「跟战雷做到一样」）
--   原来是挂在机身上的普通粒子：粒子出生在世界里、留在原地，飞机一秒飞几百格，每帧只留下一团——火是一颗颗断开的火球、
--   烟是一串珠子，飞得越快越稀。战雷的样子：着火的那台发动机 / 油箱上一条贴着机身往后吹的火舌（速度越快吹得越长），
--   火舌后面一条又粗又长的黑烟带，越往后越宽、越淡，在空中挂十几秒；发动机打坏是一条灰烟、漏油是一条白色油雾。
--   这里：
--   · 火舌 = 锁在挂点上的粒子（LockedToPart：跟着飞机走，不留在原地）+ 一道柔光芯（GLOW 贴图的 Beam，连续、不断成一团团）；
--     往挂点的「后面」吹（活着的飞机就是机尾方向；翻滚着掉的残骸由 Fly.lua 把挂点转到速度的反方向）；按空速调长短
--   · 烟带 = Trail（两头附着点之间一条一直对着镜头的带子，按每帧的位置连成一整条——多快都不断），贴图是 SOOT / SMOKE 团块，
--     越往后越宽、越淡；黑烟 12 秒、灰烟 7 秒、油雾 3 秒；黑烟再撒几团立体的烟（按速度加密，离开飞机以后鼓起来）
--   · 火光：橙色点光，一闪一闪
--   用法：local F = AirFire.new(G)；F.fire(挂点, 半径) / F.trail(挂点, "smoke" | "haze" | "dark" | "leak", 半径)；
--     返回 { on = function(self, 开不开), speed = function(self, 空速格/秒) }
local AirFire = {}

function AirFire.new(G)
  local F = {}
  local V = Vector3.new
  local RGB = Color3.fromRGB
  local NSK, CSK = NumberSequenceKeypoint.new, ColorSequenceKeypoint.new
  local TX = (G.vfx and G.vfx.TX) or {
    GLOW = "rbxasset://textures/particles/explosion01_implosion_main.dds",
    CORE = "rbxasset://textures/particles/explosion01_core_main.dds",
    FIRE = "rbxasset://textures/particles/fire_main.dds",
    SMOKE = "rbxasset://textures/particles/smoke_main.dds",
    SOOT = "rbxasset://textures/particles/explosion01_smoke_main.dds",
  }
  local function ns(...)
    local a, k = { ... }, {}
    for i = 1, #a, 2 do table.insert(k, NSK(a[i], a[i + 1])) end
    return NumberSequence.new(k)
  end
  local function cs(...)
    local a, k = { ... }, {}
    for i = 1, #a, 2 do table.insert(k, CSK(a[i], a[i + 1])) end
    return ColorSequence.new(k)
  end
  local function att(parent, pos, name)
    local a = Instance.new("Attachment")
    a.Name = name or "AirFireAtt"
    a.Position = pos or V()
    a.Parent = parent
    return a
  end
  local FIRE_COL = cs(0, RGB(255, 246, 214), 0.18, RGB(255, 206, 110), 0.45, RGB(255, 132, 44), 0.8, RGB(186, 58, 20), 1, RGB(70, 30, 18))

  -- 火舌：r 着火那块的大小（喷口半径、油箱一截的半宽，格）
  function F.fire(parent, r)
    r = math.max(0.5, r or 1)
    local o = { list = {}, r = r, len = 6 * r, on0 = false }
    local a0 = att(parent, V(0, 0, 0), "FireRoot")
    -- 柔光芯：一道往后的 Beam（两头附着点之间），GLOW 贴图拉长——连续、亮，根部白黄、往后橙红、变细、变透明
    local a1 = att(parent, V(0, 0, o.len), "FireTip")
    local bm = Instance.new("Beam")
    bm.Attachment0, bm.Attachment1 = a0, a1
    bm.Texture = TX.GLOW
    bm.TextureMode = Enum.TextureMode.Stretch
    bm.TextureLength, bm.TextureSpeed = 1, 0
    bm.FaceCamera = true
    bm.LightEmission, bm.LightInfluence = 1, 0
    bm.Width0, bm.Width1 = r * 2.4, r * 0.7
    bm.Segments = 6
    bm.Color = cs(0, RGB(255, 236, 190), 0.4, RGB(255, 150, 60), 1, RGB(200, 60, 20))
    bm.Transparency = ns(0, 0.15, 0.55, 0.35, 1, 1)
    bm.Enabled = false
    bm.Parent = parent
    -- 翻卷的火：锁在挂点上的粒子往后吹（跟着飞机走），根部大、往后缩小变红变暗
    local function pe(tex, rate, life, size, bright, spread, rot)
      local p = Instance.new("ParticleEmitter")
      p.Texture = tex
      p.Rate = rate
      p.Lifetime = NumberRange.new(life[1], life[2])
      p.Speed = NumberRange.new(o.len / life[2] * 0.8, o.len / life[1] * 0.8)
      p.EmissionDirection = Enum.NormalId.Back
      p.SpreadAngle = Vector2.new(spread, spread)
      p.Size = size
      p.Transparency = ns(0, 0.08, 0.6, 0.3, 1, 1)
      p.Color = FIRE_COL
      p.LightEmission, p.LightInfluence = 1, 0
      pcall(function() p.Brightness = bright end)
      p.Rotation = NumberRange.new(0, 360)
      p.RotSpeed = NumberRange.new(-rot, rot)
      p.ZOffset = 0.5
      pcall(function() p.LockedToPart = true end)
      p.Enabled = false
      p.Parent = parent
      return p
    end
    local p1 = pe(TX.FIRE, 70, { 0.22, 0.42 }, ns(0, r * 2.2, 0.35, r * 3.0, 1, r * 1.0), 3, 10, 90)
    local p2 = pe(TX.CORE, 34, { 0.18, 0.34 }, ns(0, r * 1.6, 0.5, r * 2.4, 1, r * 0.8), 2.5, 14, 60)
    local p3 = pe(TX.GLOW, 40, { 0.1, 0.2 }, ns(0, r * 1.8, 1, r * 0.6), 4, 6, 0)   -- 根部白热的一团
    p3.Color = cs(0, RGB(255, 252, 236), 1, RGB(255, 190, 110))
    local lt = Instance.new("PointLight")
    lt.Color, lt.Range, lt.Brightness, lt.Shadows = RGB(255, 140, 60), 18 + r * 8, 0, false
    lt.Parent = parent
    o.list = { bm, p1, p2, p3 }
    o.a1, o.p = a1, { p1, p2, p3 }
    o.light = lt
    function o.on(self, on)
      if on == self.on0 then return end
      self.on0 = on
      for _, x in ipairs(self.list) do x.Enabled = on end
      self.light.Brightness = on and 3 or 0
    end
    -- 空速（格 / 秒）：火舌被吹得多长（慢的时候四五倍半径、三四百格 / 秒拉到十几倍）；火光一闪一闪
    function o.speed(self, sp, t)
      local len = self.r * math.clamp(4 + (sp or 0) * 0.03, 4, 18)
      if math.abs(len - self.len) > 0.3 then
        self.len = len
        self.a1.Position = V(0, 0, len)
        for _, p in ipairs(self.p) do
          local lo, hi = p.Lifetime.Min, p.Lifetime.Max
          p.Speed = NumberRange.new(len / hi * 0.8, len / lo * 0.8)
        end
      end
      if self.on0 then
        local k = 0.75 + 0.3 * math.sin((t or os.clock()) * 17 + self.r) + 0.15 * math.sin((t or os.clock()) * 41)
        self.light.Brightness = 3 * k
      end
    end
    return o
  end

  local function trailWide(tr, seq)   -- Trail 的 WidthScale 只能 0～1（见 VfxLib.trailWide 的说明）：附着点拉开到最宽，倍数归一
    local kp, mx = seq.Keypoints, 1
    for _, k in ipairs(kp) do mx = math.max(mx, k.Value) end
    if mx > 1 then
      local a0, a1 = tr.Attachment0, tr.Attachment1
      local mid = (a0.Position + a1.Position) / 2
      a0.Position, a1.Position = mid + (a0.Position - mid) * mx, mid + (a1.Position - mid) * mx
      local out = {}
      for i, k in ipairs(kp) do out[i] = NumberSequenceKeypoint.new(k.Time, k.Value / mx) end
      seq = NumberSequence.new(out)
    end
    tr.WidthScale = seq
  end
  -- 烟带：kind = smoke 着火的浓黑烟 / dark 打坏、熄火的深灰烟 / haze 轻伤的淡灰烟 / leak 漏油的白雾
  local KIND = {
    smoke = { tex = "SOOT", col = cs(0, RGB(34, 31, 28), 0.5, RGB(52, 48, 44), 1, RGB(92, 88, 84)), life = 12, w = 2.2, ws = ns(0, 0.7, 0.06, 1.3, 0.4, 3.2, 1, 6.5),
      tr = ns(0, 0.35, 0.04, 0.12, 0.5, 0.4, 0.85, 0.75, 1, 1), puff = true },
    dark = { tex = "SOOT", col = cs(0, RGB(60, 58, 55), 1, RGB(110, 108, 104)), life = 7, w = 1.6, ws = ns(0, 0.6, 0.1, 1.1, 1, 4.5),
      tr = ns(0, 0.45, 0.06, 0.3, 0.6, 0.65, 1, 1) },
    haze = { tex = "SMOKE", col = cs(0, RGB(196, 198, 200), 1, RGB(220, 222, 224)), life = 5, w = 1.3, ws = ns(0, 0.6, 0.1, 1, 1, 4),
      tr = ns(0, 0.6, 0.08, 0.45, 0.6, 0.75, 1, 1) },
    leak = { tex = "SMOKE", col = cs(0, RGB(240, 244, 248), 1, RGB(250, 252, 255)), life = 3, w = 0.9, ws = ns(0, 0.5, 0.15, 1, 1, 3.4),
      tr = ns(0, 0.5, 0.1, 0.35, 0.6, 0.7, 1, 1) },
  }
  function F.trail(parent, kind, r)
    local K = KIND[kind] or KIND.smoke
    r = math.max(0.4, r or 1)
    local w = K.w * r
    local a0 = att(parent, V(0, w * 0.5, 0), "TrailA")
    local a1 = att(parent, V(0, -w * 0.5, 0), "TrailB")
    local t = Instance.new("Trail")
    t.Attachment0, t.Attachment1 = a0, a1
    t.Texture = TX[K.tex] or TX.SMOKE
    pcall(function() t.TextureMode = Enum.TextureMode.Wrap end)
    t.TextureLength = w * 4
    t.FaceCamera = true
    t.Lifetime = K.life
    t.MinLength = 0.2
    trailWide(t, K.ws)   -- 越往后越宽（黑烟到 6.5 倍）：12-05 以前倍数大于 1 被引擎截掉，烟带一直是出口那么细
    t.Transparency = K.tr
    t.Color = K.col
    t.LightEmission, t.LightInfluence = 0, 1
    t.Enabled = false
    t.Parent = parent
    local o = { list = { t }, on0 = false, trail = t }
    if K.puff then   -- 浓黑烟：再撒几团立体的烟（世界里、离开飞机以后慢慢鼓起来；按速度加密，烟团之间不留大空）
      local p = Instance.new("ParticleEmitter")
      p.Texture = TX.SOOT
      p.Rate = 6
      p.Lifetime = NumberRange.new(5, 9)
      p.Speed = NumberRange.new(0.5, 2)
      p.SpreadAngle = Vector2.new(180, 180)
      p.Drag = 0.4
      p.Acceleration = V(0, 1.2, 0)
      p.Size = ns(0, w * 0.9, 0.3, w * 2.6, 1, w * 5.5)
      p.Transparency = ns(0, 0.2, 0.5, 0.55, 1, 1)
      p.Color = cs(0, RGB(255, 255, 255), 1, RGB(255, 255, 255))
      p.LightInfluence = 1
      p.Rotation = NumberRange.new(0, 360)
      p.RotSpeed = NumberRange.new(-12, 12)
      p.Enabled = false
      p.Parent = parent
      o.puff = p
      table.insert(o.list, p)
    end
    function o.on(self, on)
      if on == self.on0 then return end
      self.on0 = on
      for _, x in ipairs(self.list) do x.Enabled = on end
    end
    function o.speed(self, sp)
      if self.puff then
        local rate = math.clamp((sp or 0) / 18, 4, 32)
        if math.abs(self.puff.Rate - rate) > 1 then self.puff.Rate = rate end
      end
    end
    return o
  end
  return F
end

return AirFire

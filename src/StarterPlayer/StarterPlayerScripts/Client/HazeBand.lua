--!optimize 2
-- 沙漠的天：一层尘 + 太阳周围的光
--   12-27 晚（用户「远近景画面立体感」）：贴着地平线的一层薄霾，沙丘的黄不再直接顶着天的蓝。
--   12-28 第一百零八包（用户「整体画质做的不够好」「要那种震撼3a拟真坦克对战的感觉」）：真机截图量出来天是 (121,189,220) 的假日蓝，
--     和战场不是一个世界。换成整片天：
--     · veil 罩在整片天上的一层灰蓝，把默认天空盒的艳蓝压下去；
--     · band 从地平线往上四十来度的一道尘：地平线上是霾的土白，越往上越淡、越灰；
--     · glow 太阳周围两圈光：里面一圈亮、外面一大圈淡，朝着太阳看逆光的味道就出来了。
--   都用光带（Beam）画，不用界面板：光带和烟、火、尘的粒子一起按远近排先后，挂在三万格外的一定先画——近处的烟、爆炸盖在天前面，
--     不会被这层霾盖掉（原来那版是 BillboardGui，和粒子的先后 Roblox 不保证）。每条的零件就摆在它自己的正中间，按零件排也对。
--   它们有深度：沙丘、石头、车、飞机挡在前面；三万格外的地本来就化进雾里，接得上。一帧只写三个零件的位置。
--   颜色、浓淡、多高都在 LightLooks（veil / veilK / bandUp / bandK / glow / glowK），DayNight 每次更新放进 G.hazeNow；
--   只有用距离雾的图（阿哈加尔）有，别的图是 Atmosphere 自己算。飞起来越高越淡（高空的天本来就蓝）。
local HazeBand = {}

function HazeBand.init(G)
  local V, CF = Vector3.new, CFrame.new
  local clamp, rad, tan, abs = math.clamp, math.rad, math.tan, math.abs
  local D = 30000            -- 尘挂多远（格）
  local DVEIL = 31000        -- 罩着整片天的那层再远一点：先画
  local DGLOW = 29000        -- 太阳的光在尘前面
  local DOWNDEG = 2.2        -- 地平线以下再盖多少度
  local GLOW = "rbxasset://textures/particles/explosion01_implosion_main.dds"   -- 柔边的圆点

  local folder = Instance.new("Folder")
  folder.Name = "SkyDress"

  -- 一条竖着的光带：零件在正中，两个挂点一上一下（H 高、W 宽，格）
  local function ribbon(name, tex)
    local p = Instance.new("Part")
    p.Name = name
    p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
    p.Transparency, p.Size = 1, V(1, 1, 1)
    local a0, a1 = Instance.new("Attachment"), Instance.new("Attachment")
    a0.Name, a1.Name = "Top", "Foot"
    a0.Parent, a1.Parent = p, p
    local b = Instance.new("Beam")
    b.Name = name
    b.Attachment0, b.Attachment1 = a0, a1
    b.CurveSize0, b.CurveSize1, b.Segments = 0, 0, 1
    b.FaceCamera = true
    b.LightInfluence = 0
    b.LightEmission = 0
    b.TextureSpeed = 0
    if tex then
      b.Texture = tex
      b.TextureMode = Enum.TextureMode.Stretch
      b.TextureLength = 1
    end
    b.Enabled = false
    b.Parent = p
    p.Parent = folder
    local R = { part = p, beam = b, a0 = a0, a1 = a1, w = 0, h = 0 }
    function R.size(w, h)   -- 差一成才改
      if abs(w - R.w) > R.w * 0.1 then
        R.w = w
        b.Width0, b.Width1 = w, w
      end
      if abs(h - R.h) > R.h * 0.02 then
        R.h = h
        a0.Position, a1.Position = V(0, h / 2, 0), V(0, -h / 2, 0)
      end
    end
    function R.on(x) if b.Enabled ~= x then b.Enabled = x end end
    return R
  end
  local veil, band = ribbon("SkyVeil"), ribbon("HazeBand")
  local glowA, glowB = ribbon("SunGlowWide", GLOW), ribbon("SunGlow", GLOW)
  glowA.beam.LightEmission, glowB.beam.LightEmission = 0.85, 1

  -- 尘的浓淡：越靠地平线越浓（照参考图配的曲线），颜色从地平线的霾一路化到罩天的灰蓝
  local lastKey = nil
  local function dress(h, up)
    local key = string.format("%.2f %.2f %.2f %.1f %s %s", h.k, h.bandK, h.veilK, up, tostring(h.col), tostring(h.veil))
    if key == lastKey then return end
    lastKey = key
    local top, foot = D * tan(rad(up)), D * tan(rad(DOWNDEG))
    local hz = top / (top + foot)   -- 地平线在这条带从上往下的几成
    local pts = {}
    local peak = clamp(h.bandK * h.k, 0, 1)
    for i = 0, 10 do
      local e = up * (1 - i / 10)   -- 仰角
      local t = hz * (1 - tan(rad(e)) / tan(rad(up)))
      pts[#pts + 1] = NumberSequenceKeypoint.new(clamp(t, 0, 1), 1 - peak * (1 - e / up) ^ 1.25)
    end
    pts[#pts + 1] = NumberSequenceKeypoint.new(1, 1 - peak)
    band.beam.Transparency = NumberSequence.new(pts)
    local mid = h.veil:Lerp(h.col, 0.55)
    band.beam.Color = ColorSequence.new({ ColorSequenceKeypoint.new(0, h.veil:Lerp(h.col, 0.3)), ColorSequenceKeypoint.new(hz * 0.72, mid),
      ColorSequenceKeypoint.new(hz * 0.93, mid:Lerp(h.col, 0.7)), ColorSequenceKeypoint.new(1, h.col) })
    veil.beam.Color = ColorSequence.new(h.veil)
    veil.beam.Transparency = NumberSequence.new(clamp(1 - h.veilK * h.k, 0, 1))
  end
  local lastGlow = nil
  local function shine(h, k)
    local key = string.format("%.2f %s", k, tostring(h.glow))
    if key == lastGlow then return end
    lastGlow = key
    local c = ColorSequence.new(h.glow)
    glowA.beam.Color, glowB.beam.Color = c, c
    glowA.beam.Transparency = NumberSequence.new(clamp(1 - 0.34 * k, 0, 1))
    glowB.beam.Transparency = NumberSequence.new(clamp(1 - 0.5 * k, 0, 1))
  end

  local sunDir, sunT, lastH = nil, -1, nil
  G.frameConn("HazeBand", function()
    local h, cam = G.hazeNow, workspace.CurrentCamera
    local on = h ~= nil and h.k > 0.02 and cam ~= nil
    if not on then
      veil.on(false) band.on(false) glowA.on(false) glowB.on(false)
      if folder.Parent then folder.Parent = nil end
      return
    end
    if folder.Parent ~= workspace then folder.Parent = workspace end
    local cf = cam.CFrame
    local C, lv = cf.Position, cf.LookVector
    local vp = cam.ViewportSize
    local asp = clamp(vp.X / math.max(vp.Y, 1), 0.4, 4)
    local th = tan(rad(cam.FieldOfView) / 2)
    local up = h.bandUp or 11
    if h ~= lastH then dress(h, up) end   -- DayNight 一秒更新十次，中间这些帧不用重算
    -- 罩天的一层：跟着镜头，比屏幕大三成
    if h.veilK * h.k > 0.01 then
      veil.part.CFrame = cf * CF(0, 0, -DVEIL)
      veil.size(2 * DVEIL * th * asp * 1.35, 2 * DVEIL * th * 1.35)
      veil.on(true)
    else veil.on(false) end
    -- 地平线往上的尘：镜头朝哪边就竖在哪边（竖直的面，镜头俯仰、滚转不影响）
    local flat = V(lv.X, 0, lv.Z)
    if flat.Magnitude > 0.12 then
      local top, foot = D * tan(rad(up)), D * tan(rad(DOWNDEG))
      band.part.CFrame = CF(C + flat.Unit * D + V(0, (top - foot) / 2, 0))
      -- 抬头 / 低头看时同样的横向视角盖得更宽：按俯仰放宽
      band.size(clamp(2 * D * th * asp * 1.6 / math.max(flat.Magnitude, 0.3), D * 0.1, D * 8), top + foot)
      band.on(true)
    else band.on(false) end
    -- 太阳
    local t = os.clock()
    if t - sunT > 0.5 and G.sunDirNow then
      sunT = t
      sunDir = G.sunDirNow()
      lastH = nil
    end
    local gk = (h.glowK or 0) * h.k * (h.optic and 0.25 or 1)
    if sunDir and gk > 0.02 and sunDir.Y > -0.06 and sunDir:Dot(lv) > -0.2 then
      if h ~= lastH then shine(h, gk * clamp((sunDir.Y + 0.06) / 0.1, 0, 1)) end
      local at = CF(C + sunDir * DGLOW)
      glowA.part.CFrame, glowB.part.CFrame = at, at
      glowA.size(DGLOW * 2.0, DGLOW * 2.0)
      glowB.size(DGLOW * 0.62, DGLOW * 0.62)
      glowA.on(true) glowB.on(true)
    else glowA.on(false) glowB.on(false) end
    lastH = h
  end)
  G.hazeBand = { folder = folder, veil = veil, band = band, glow = glowB, glowWide = glowA }   -- 测试用
end

return HazeBand

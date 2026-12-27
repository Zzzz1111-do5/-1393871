--!optimize 2
-- 地平线上的一层薄霾（12-27 晚用户「远近景画面立体感」）
--   沙漠里远处的地和天不是一刀切开的：贴着地平线总有一层灰白的尘，往上七八度慢慢淡成蓝天。原来沙丘的黄直接顶着天的蓝，看着像贴上去的。
--   做法：镜头正前方、三万格外挂一块很宽的板（BillboardGui，永远平行于屏幕），正中压在地平线上，下沿的颜色 = 距离雾的颜色，往上按曲线淡掉。
--   它有深度：近处的沙丘、石头、车挡在它前面；三万格外的地本来就已经化进雾里，接得上。一帧只写一次位置
--   颜色、浓淡跟 DayNight 的距离雾走（G.hazeNow）；只有用距离雾的图（阿哈加尔）有，别的图是 Atmosphere 自己算
local HazeBand = {}

function HazeBand.init(G)
  local D = 30000                          -- 挂多远（格）
  local UPDEG, DOWNDEG = 11, 2.2           -- 往上、往下各盖多少度
  local up, down = D * math.tan(math.rad(UPDEG)), D * math.tan(math.rad(DOWNDEG))
  local part = Instance.new("Part")
  part.Name = "HazeBand"
  part.Anchored, part.CanCollide, part.CanQuery, part.CanTouch, part.CastShadow = true, false, false, false, false
  part.Transparency, part.Size = 1, Vector3.new(1, 1, 1)
  local bb = Instance.new("BillboardGui")
  bb.Name = "HazeBand"
  bb.AlwaysOnTop, bb.LightInfluence, bb.ResetOnSpawn = false, 0, false
  local lastW = D * 5
  bb.Size = UDim2.fromScale(lastW, up + down)   -- 单位是格
  bb.Adornee = part
  bb.Enabled = false
  local f = Instance.new("Frame")
  f.Name = "Haze"
  f.AnchorPoint, f.Position, f.Size, f.BorderSizePixel = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5), UDim2.fromScale(1, 1), 0
  f.Parent = bb
  local g = Instance.new("UIGradient")
  g.Rotation = 90
  g.Parent = f
  -- 从上往下：没有 → 地平线最浓 → 地平线以下一样浓
  local lastK = nil
  local function setK(k)
    if lastK and math.abs(lastK - k) < 0.02 then return end
    lastK = k
    local hz = up / (up + down)   -- 地平线在这块板从上往下的几成
    local pts = {}
    for i = 0, 8 do
      local u = i / 8
      pts[#pts + 1] = NumberSequenceKeypoint.new(hz * u, 1 - k * u ^ 1.7)
    end
    pts[#pts + 1] = NumberSequenceKeypoint.new(1, 1 - k)
    g.Transparency = NumberSequence.new(pts)
  end
  part.Parent = workspace.CurrentCamera
  bb.Parent = G.Players and G.Players.LocalPlayer:FindFirstChildOfClass("PlayerGui") or game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")
  local lastC, lastRoll = nil, 0
  G.frameConn("HazeBand", function()
    local h, cam = G.hazeNow, workspace.CurrentCamera
    local on = h ~= nil and h.k > 0.02 and cam ~= nil
    if on then
      local cf = cam.CFrame
      local lv = cf.LookVector
      local flat = Vector3.new(lv.X, 0, lv.Z)
      if flat.Magnitude < 0.12 then on = false   -- 几乎垂直看天 / 看地：没有地平线
      else
        if part.Parent ~= cam then part.Parent = cam end
        part.CFrame = CFrame.new(cf.Position + flat.Unit * D + Vector3.new(0, (up - down) / 2, 0))
        -- 飞机滚转：板跟着地平线歪（转轴在板的正中，离地平线差一点点，滚得多的时候把板压低一点不值当）
        local roll = math.deg(math.atan2(cf.RightVector.Y, cf.UpVector.Y))
        roll = math.floor(roll * 2 + 0.5) / 2
        if roll ~= lastRoll then
          lastRoll = roll
          f.Rotation = roll
        end
        -- 开高倍镜时板在屏幕上会放大到十几万像素宽：按视场收窄，比屏幕宽一半就够
        local vp = cam.ViewportSize
        local w = math.clamp(D * 2 * math.tan(math.rad(cam.FieldOfView) / 2) * (vp.X / math.max(vp.Y, 1)) * 1.6, D * 0.1, D * 5)
        if w > lastW or w < lastW * 0.6 then
          lastW = w * 1.2
          bb.Size = UDim2.fromScale(lastW, up + down)
        end
        setK(0.86 * h.k)
        if h.col ~= lastC then
          lastC = h.col
          f.BackgroundColor3 = h.col
        end
      end
    end
    if bb.Enabled ~= on then bb.Enabled = on end
  end)
  G.hazeBand = { part = part, gui = bb, frame = f }   -- 测试用
end

return HazeBand

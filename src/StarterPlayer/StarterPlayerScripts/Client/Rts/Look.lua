--!optimize 2
-- 建国（客户端）——光照、昼夜、移轴景深（微缩沙盘感）：
--   一局从下午打起（大厅里能选），每分钟走 0.6 个钟头：五分钟左右黄昏、八九分钟入夜；夜里城里、基地亮灯（C.night 0～1，路灯、窗户跟着它）
--   景深：焦点永远是镜头看着的那一块地面，近处（画面下沿）和远处（画面上沿）轻轻糊一点（12-07 晚用户「过于卡通风」：原来糊得很重，
--     像拍玩具模型，减到只剩一点纵深）；调色往写实走：降饱和、泛光只留给真亮的灯和火、太阳影子更硬、远处雾气更厚（空气透视）、天光偏中性的灰
--   首都：按你那边的真实时间走（晚上去看，城里的窗户、路灯都亮着）；C.capClock 有值就用它（测试、以后的设置）
local Look = {}

function Look.init(C)
  local Lighting = game:GetService("Lighting")
  local RGB = Color3.fromRGB
  local floor, max = math.floor, math.max

  local function fx(class, name)
    local o = Lighting:FindFirstChild(name)
    if not o then
      o = Instance.new(class)
      o.Name = name
      o.Parent = Lighting
    end
    return o
  end
  -- 原来的载具对战放在 Lighting 里的后期（地点文件里的）：关掉，用这里的
  for _, o in ipairs(Lighting:GetChildren()) do
    if o:IsA("PostEffect") and not string.match(o.Name, "^Rts") then pcall(function() o.Enabled = false end) end
  end
  local atmo = Lighting:FindFirstChildOfClass("Atmosphere") or fx("Atmosphere", "RtsAtmo")
  local bloom = fx("BloomEffect", "RtsBloom")
  local cc = fx("ColorCorrectionEffect", "RtsCC")
  local rays = fx("SunRaysEffect", "RtsRays")
  local dof = fx("DepthOfFieldEffect", "RtsDof")
  bloom.Intensity, bloom.Size, bloom.Threshold = 0.22, 16, 2.2
  rays.Intensity, rays.Spread = 0.018, 0.55
  dof.FarIntensity, dof.NearIntensity = 0.16, 0.2
  pcall(function()
    Lighting.GlobalShadows = true
    Lighting.EnvironmentDiffuseScale = 1
    Lighting.EnvironmentSpecularScale = 1
    Lighting.ShadowSoftness = 0.12
  end)
  C.settings = C.settings or { dof = true }

  -- 一天里的几个点：亮度、天光、调色、曝光、雾的颜色
  local KEYS = {
    { h = 0, b = 0.3, amb = RGB(58, 62, 78), tint = RGB(186, 196, 224), exp = 0.45, atmo = RGB(52, 56, 70), haze = 1.4 },
    { h = 4.6, b = 0.3, amb = RGB(58, 62, 78), tint = RGB(186, 196, 224), exp = 0.45, atmo = RGB(52, 56, 70), haze = 1.4 },
    { h = 6.2, b = 1.4, amb = RGB(122, 108, 104), tint = RGB(255, 222, 200), exp = 0.15, atmo = RGB(200, 160, 132), haze = 1.6 },
    { h = 8.5, b = 2.8, amb = RGB(118, 120, 124), tint = RGB(255, 251, 246), exp = 0, atmo = RGB(182, 186, 190), haze = 1.7 },
    { h = 16, b = 2.8, amb = RGB(120, 120, 120), tint = RGB(255, 249, 240), exp = 0, atmo = RGB(186, 186, 184), haze = 1.7 },
    { h = 18.2, b = 1.5, amb = RGB(130, 106, 94), tint = RGB(255, 214, 184), exp = 0.1, atmo = RGB(214, 150, 110), haze = 1.8 },
    { h = 19.6, b = 0.7, amb = RGB(82, 80, 98), tint = RGB(214, 212, 232), exp = 0.3, atmo = RGB(96, 90, 112), haze = 1.6 },
    { h = 21, b = 0.3, amb = RGB(58, 62, 78), tint = RGB(186, 196, 224), exp = 0.45, atmo = RGB(52, 56, 70), haze = 1.4 },
    { h = 24, b = 0.3, amb = RGB(58, 62, 78), tint = RGB(186, 196, 224), exp = 0.45, atmo = RGB(52, 56, 70), haze = 1.4 },
  }
  local function at(h)
    for i = 1, #KEYS - 1 do
      local a, b = KEYS[i], KEYS[i + 1]
      if h >= a.h and h <= b.h then
        local t = (h - a.h) / max(0.001, b.h - a.h)
        t = t * t * (3 - 2 * t)
        return {
          b = a.b + (b.b - a.b) * t, amb = a.amb:Lerp(b.amb, t), tint = a.tint:Lerp(b.tint, t), exp = a.exp + (b.exp - a.exp) * t,
          atmo = a.atmo:Lerp(b.atmo, t), haze = a.haze + (b.haze - a.haze) * t,
        }
      end
    end
    return KEYS[1]
  end
  local RATE = 0.6 / 60   -- 每秒走多少个钟头
  C.clockNow = function()
    local t = (C.phase == "play" or C.phase == "over") and C.serverNow() or 0
    return ((C.clock0 or 15) + t * RATE) % 24
  end
  local function capClock()
    if C.capClock then return C.capClock end
    local ok, t = pcall(os.date, "*t")
    if ok and type(t) == "table" and t.hour then return t.hour + (t.min or 0) / 60 + (t.sec or 0) / 3600 end
    return 16.4
  end
  local lastNight = -1
  C.night = 0
  C.step("look", 60, function(dt)
    local h = C.clockNow()
    -- 大战略：一直是下午三点多的光（太阳低一点，山的起伏、楼的影子看得出来；游戏里的日期另算）
    if C.scene == "strat" then h = 15.3 elseif C.scene == "capital" then h = capClock() elseif C.phase == "lobby" then h = 16.4 end
    local k = at(h)
    pcall(function()
      Lighting.ClockTime = h
      Lighting.Brightness = k.b
      Lighting.OutdoorAmbient = k.amb
      Lighting.Ambient = k.amb:Lerp(RGB(0, 0, 0), 0.45)
      Lighting.ExposureCompensation = k.exp
      Lighting.GeographicLatitude = 34
    end)
    cc.TintColor = k.tint
    cc.Contrast = 0.12
    cc.Saturation = -0.14
    atmo.Color = k.atmo
    atmo.Decay = k.atmo:Lerp(RGB(60, 66, 74), 0.45)
    atmo.Density = 0.32
    atmo.Offset = 0.08
    atmo.Haze = k.haze
    atmo.Glare = 0.06
    -- 大战略：薄一点的空气透视（远处的地图淡一点、偏冷），调色偏暖、对比稍高、饱和度只压一点（国色要看得出来）
    if C.scene == "strat" then
      atmo.Density = 0.2
      atmo.Offset = 0.12
      atmo.Color = RGB(198, 206, 214)
      atmo.Decay = RGB(104, 112, 124)
      atmo.Glare = 0
      atmo.Haze = 1.1
      cc.TintColor = RGB(255, 250, 242)
      cc.Contrast = 0.1
      cc.Saturation = -0.06
      pcall(function()
        Lighting.ShadowSoftness = 0.22
        Lighting.EnvironmentSpecularScale = 0.6
      end)
    end
    -- 夜里亮灯：18.6 点开始亮、20 点全亮；4.6 点开始灭、6 点全灭
    local n
    if h >= 20 or h < 4.6 then n = 1
    elseif h >= 18.6 then n = (h - 18.6) / 1.4
    elseif h < 6 then n = 1 - (h - 4.6) / 1.4
    else n = 0 end
    C.night = n
    local q = floor(n * 10 + 0.5)
    if q ~= lastNight then
      lastNight = q
      for _, l in ipairs(C.lamps or {}) do
        l.light.Brightness = 1.6 * n
        l.part.Material = (n > 0.3) and Enum.Material.Neon or Enum.Material.SmoothPlastic
        l.part.Color = (n > 0.3) and RGB(255, 214, 150) or RGB(220, 214, 196)
      end
      C.emit("night", n)
    end
    -- 移轴景深：焦点 = 镜头到它看着的那点地面的距离
    local on = C.settings.dof ~= false and C.scene ~= "strat" and (C.scene == "capital" or C.phase ~= "lobby")
    dof.Enabled = on
    if on and C.camDist then
      dof.FocusDistance = C.camDist
      dof.InFocusRadius = max(30, C.camDist * 0.7)
      dof.NearIntensity = 0.2
      dof.FarIntensity = 0.16
    end
    rays.Enabled = h > 6 and h < 18.5
  end)
end

return Look

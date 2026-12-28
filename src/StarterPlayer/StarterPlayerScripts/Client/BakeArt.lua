--!native
--!optimize 2
-- 全面大战场（客户端）——打开就有的微电影天空、沙纹（12-28 第一百一十包；用户「景观效果和宣传片差距很大」）
--   服务器开服时试过这台机器能不能「现场烘焙」（ReplicatedStorage/Bake.lua，只在 Studio 里开），能就把 workspace 属性 BakeArt 设成 true，这里再动手：
--   · 天空：微电影那张真实的天（SkyArt，六个面各 1024 点），解压、烤好、换上（LightLooks.setSky 认 L.BAKED）。
--     图里太阳摆在七点十八分的太阳位置上；真机上要是差着几度，转天空盒对上
--   · 沙纹：一张四边接得上的风纹高度图（SandArt）→ 现算法线图、颜色图，拼成一套表面给 DuneBake 的沙丘网格
--   解压是纯计算，摊在很多帧里做（机库、加载画面里多占一点），十来秒内陆续换上；哪一步不成都照旧用官方的渐变天、材质自带的沙子
local BakeArt = {}

function BakeArt.init(G)
  local Map = G.Map
  local st = { sky = "没开", sand = "没开" }
  G.bakeArt = st   -- 性能面板（F7）看
  local RS = game:GetService("ReplicatedStorage")
  local Lighting = game:GetService("Lighting")
  local Bake = require(RS:WaitForChild("Bake"))
  local Codec = require(RS:WaitForChild("ImgCodec"))
  local LL = require(RS:WaitForChild("LightLooks"))
  local clamp, sqrt = math.clamp, math.sqrt

  local function ticker()
    local at = os.clock()
    return function()
      if os.clock() - at > ((G.preload and 0.012) or (G.lightKey == "hoggar" and 0.003) or 0.007) then   -- 在机库、加载画面里多占一点，战场上少占
        task.wait()
        at = os.clock()
      end
    end
  end

  ---------------------------------------------------------------- 天空
  local SUN_AZ = 27.9   -- 贴图里太阳的方位（从 +X 往 −Z，度；tools/models/skyart.py 的 AZ）
  local function sky()
    st.sky = "在解"
    local A = require(RS:WaitForChild("SkyArt"))
    local tick = ticker()
    local out = {}
    for _, k in ipairs({ "Lf", "Ft", "Rt", "Bk", "Up", "Dn" }) do
      local b = Codec.open(A[k])
      local P = b and Codec.planes(b, tick)
      if not P then st.sky = "解不开" return end
      local px, w, h = Codec.rgba(P, tick)
      out[k] = Bake.image(w, h, px)
      if not out[k] then st.sky = "烤不成：" .. tostring(Bake.fail) return end
      task.wait()
    end
    LL.BAKED = { hoggar = out }
    st.sky = "好了"
    local s = Lighting:FindFirstChildOfClass("Sky")
    if s then
      LL.setSky(s, G.lightKey or "hoggar")
      -- 太阳的方位对一下：进了战场（钟点钉在 7.3）隔一会儿看一眼，对过一次就不看了
      task.spawn(function()
        repeat task.wait(2) until G.lightKey == "hoggar" and math.abs(Lighting.ClockTime - 7.3) < 0.1
        if not LL.BAKED then return end
        local ok, d = pcall(function() return Lighting:GetSunDirection() end)
        if ok and typeof(d) == "Vector3" and d.Y > 0.05 and math.abs(d.X) + math.abs(d.Z) > 0.1 then
          local off = (math.deg(math.atan2(-d.Z, d.X)) - SUN_AZ + 180) % 360 - 180
          st.off = off
          if math.abs(off) > 2 then
            LL.skyTurn = off
            pcall(function() s.SkyboxOrientation = Vector3.new(0, off, 0) end)
          end
        end
      end)
    end
  end

  ---------------------------------------------------------------- 沙纹
  local STEEP = 0.0115                       -- 高度图一级灰差算多陡（一道沙纹最陡处七八度）
  local SAND = { 176, 145, 124 }             -- 摊上去的颜色（平均；同 DuneBake.BASE × 顶点色的平均）
  local COVER = 0.5                          -- 这一层盖住多少（剩下的透出底色 × 顶点色：大片的深浅从那里来）
  local function sand()
    st.sand = "在解"
    local A = require(RS:WaitForChild("SandArt"))
    local tick = ticker()
    local b = Codec.open(A.ripple)
    local P = b and Codec.planes(b, tick)
    if not P then st.sand = "解不开" return end
    local H = P[1]
    local w, h, d = H.w, H.h, H.d
    local ri16, wu32 = buffer.readi16, buffer.writeu32
    local nb, cb = buffer.create(w * h * 4), buffer.create(w * h * 4)
    local s = STEEP / 32
    local seed = 20261228
    local a = (COVER * 255 + 0.5) // 1 * 16777216
    for y = 0, h - 1 do
      local r, u, dn = y * w * 2, ((y - 1) % h) * w * 2, ((y + 1) % h) * w * 2
      for x = 0, w - 1 do
        local c = ri16(d, r + x * 2)
        local gx = (ri16(d, r + ((x + 1) % w) * 2) - ri16(d, r + ((x - 1) % w) * 2)) * s
        local gy = (ri16(d, dn + x * 2) - ri16(d, u + x * 2)) * s
        seed = (seed * 16807) % 2147483647
        local g1 = seed % 256 - 127.5
        local g2 = (seed // 256) % 256 - 127.5
        gx += g1 * 0.0002   -- 沙粒
        gy += g2 * 0.0002
        local m = 127 / sqrt(gx * gx + gy * gy + 1)
        -- 法线图（绿色朝上：OpenGL 那种）：往 +X 高起来 → 法线偏 −X；图上越往下是 +Z
        wu32(nb, (y * w + x) * 4, (128 - gx * m) // 1 + ((128 + gy * m) // 1) * 256 + ((128 + m) // 1) * 65536 + 4278190080)
        -- 颜色：纹顶亮一点、纹谷里粗沙深一点，加细颗粒
        local k = 1 + clamp((c / 32 - 128) / 34, -2, 2) * 0.045 + g1 * 0.00045
        local cr, cg, cbb = SAND[1] * k, SAND[2] * k, SAND[3] * (k * 0.9 + 0.1)
        wu32(cb, (y * w + x) * 4, clamp(cr, 0, 255) // 1 + (clamp(cg, 0, 255) // 1) * 256 + (clamp(cbb, 0, 255) // 1) * 65536 + a)
      end
      if y % 4 == 3 then tick() end
    end
    local col, nrm, rough = Bake.image(w, h, cb), Bake.image(w, h, nb), Bake.flat(236)
    if not (col and nrm) then st.sand = "烤不成：" .. tostring(Bake.fail) return end
    local sa = Bake.surface({ ColorMap = col, NormalMap = nrm, RoughnessMap = rough })
    if not sa then st.sand = "拼不成表面：" .. tostring(Bake.fail) return end
    sa.Name = "Surf"
    st.sand = "好了"
    G.sandSurf = sa
    require(script.Parent:WaitForChild("DuneBake")).dress(sa)
  end

  ---------------------------------------------------------------- 石头（RockBake.lua）：服务器已经按真外形摆了看不见的碰撞体，这里出画面
  local function rocks()
    if workspace:GetAttribute("RockArt") ~= true then return end
    local RB = require(RS:WaitForChild("RockBake"))
    if RB.client(ticker()) then
      st.rocks = "好了"
      return
    end
    -- 本机没烤成：把服务器那份碰撞体（中档的真外形）亮出来顶着
    st.rocks = "烤不成：" .. tostring(RB.why)
    local Surf = require(script.Parent:WaitForChild("Surf"))
    local function show(p)
      if p:IsA("MeshPart") and string.sub(p.Name, 1, 5) == "Rock_" then
        p.Transparency = 0
        p.Material = Enum.Material.Sandstone
        Surf.dress(p, "sandstone", Color3.fromRGB(180, 142, 106))
      end
    end
    for _, p in ipairs(workspace:GetDescendants()) do show(p) end
    workspace.DescendantAdded:Connect(show)
  end

  local begun = false
  local function go()
    if begun or workspace:GetAttribute("BakeArt") ~= true or not Map.BAKE_ART then return end
    begun = true
    if LL.useLow then LL.useLow() end   -- 太阳压到十七度：光照换成配它的那一套
    st.busy = true
    task.spawn(function()
      -- 沙丘网格先烤（DuneTiles / DuneBake 那边）：最显眼的先出来
      local DB = require(script.Parent:WaitForChild("DuneBake"))
      local t0 = os.clock()
      while not DB.sets and not DB.why and os.clock() - t0 < 25 do task.wait(0.1) end
      for _, f in ipairs({ sand, rocks, sky }) do
        local ok, err = pcall(f)
        if not ok then warn("[全面大战场] 现场烘焙出错：" .. tostring(err)) end
      end
      st.busy = false
    end)
  end
  go()
  workspace:GetAttributeChangedSignal("BakeArt"):Connect(go)
end

return BakeArt

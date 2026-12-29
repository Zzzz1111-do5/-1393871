--!optimize 2
-- 全面大战场（客户端）——影片级机库（12-28 第一百一十四包；用户「我需要一款各方面细节顶级的游戏」「各个细节在画面……ui上和3a差距较大」）
--   一进游戏第一眼就是它。形状还是 HangarSet.lua 那间修理厂房，换掉的是材质、道具和光：
--   · 水泥地、砖墙、墙裙、瓦楞板……用扫描的真材质（Poly Haven，CC0）平铺；油桶、弹药箱、工具车、焊机、压缩机、发电机是扫描的真东西
--   · 光照：引擎里没有光照贴图。每个面切成几格见方的小块，Cycles 算好每一小块收到多少光（天光、灯、太阳照进来以后来回反弹的光），
--     写进材质的染色（SurfaceAppearance.Color 是乘上去的）；太阳直射那一份不算进去、留给引擎，车的影子、窗格子的影子才是真的
--   · 环境光调成各处一样亮（LightLooks.HANGAR_ART）：哪儿亮哪儿暗全在染色里
--   数据 models/art/set_hangar.art（tools/models/hangarbake.py），跟真模型一样由 ArtServe.lua 发；没开现场烘焙、装不成的时候照旧是零件拼的那间
local HangarArt = {}

function HangarArt.init(G)
  local RS = game:GetService("ReplicatedStorage")
  local Http = game:GetService("HttpService")
  local Bake = require(RS:WaitForChild("Bake"))
  local Codec = require(RS:WaitForChild("ImgCodec"))
  local MC = require(RS:WaitForChild("MeshCodec"))
  local LL = require(RS:WaitForChild("LightLooks"))
  local Zones = require(RS:WaitForChild("Zones"))
  local Set = require(script.Parent:WaitForChild("HangarSet"))
  local Stage = require(script.Parent:WaitForChild("HangarStage"))
  local V, CF, RGB = Vector3.new, CFrame.new, Color3.fromRGB
  local AT = Zones.HANGAR
  local S = { why = "没开" }
  G.hangarArt = S

  local function load()
    local RF = RS:WaitForChild("ArtGet", 20)
    local raw = RF and RF:InvokeServer("set_hangar")
    if typeof(raw) ~= "buffer" or buffer.len(raw) < 16 or buffer.readstring(raw, 0, 3) ~= "VA1" then return "没要到数据" end
    local tick = Bake.ticker(G, 3.5)
    local nj = buffer.readu32(raw, 3)
    local J = Http:JSONDecode(buffer.readstring(raw, 7, nj))
    local function blob(r)
      local b = buffer.create(r[2])
      buffer.copy(b, 0, raw, 7 + nj + r[1], r[2])
      return Codec.unzip(b)
    end
    local root = Instance.new("Model")
    root.Name = "HangarStage"
    -- 材质
    local surf = {}
    for i, q in ipairs(J.img) do
      local px, w, h = Codec.color(Codec.planes(blob(q.c), tick), tick)
      local c = Bake.image(w, h, px)
      px, w, h = Codec.normal(Codec.planes(blob(q.n), tick), tick)
      local n = Bake.image(w, h, px)
      px, w, h = Codec.gray(Codec.planes(blob(q.r), tick)[1], tick)
      local r = Bake.image(w, h, px)
      px, w, h = Codec.gray(Codec.planes(blob(q.m), tick)[1], tick)
      local m = Bake.image(w, h, px)
      if not (c and n and r and m) then return "贴图烤不成：" .. tostring(Bake.fail) end
      local sa = Bake.surface({ ColorMap = c, NormalMap = n, RoughnessMap = r, MetalnessMap = m })
      if not sa then return "表面拼不成：" .. tostring(Bake.fail) end
      sa.Name = "SurfaceAppearance"
      surf[i] = sa
    end
    -- 网格：一块块烤（引擎在后台做，最多四块一起）
    local bad, going = nil, 0
    local function piece(mesh, p, done)
      local q = MC.piece(mesh, p.f, nil, V(p.c[1], p.c[2], p.c[3]), tick)
      local em = Bake.newMesh()
      if not em then bad = "可改网格要不到：" .. tostring(Bake.fail) return end
      MC.build2(em, q, tick, false)
      while going >= 4 do task.wait() end
      going += 1
      task.spawn(function()
        local mp = Bake.part(em, nil, Enum.RenderFidelity.Precise)
        pcall(function() em:Destroy() end)
        going -= 1
        if not mp then bad = "网格烤不成：" .. tostring(Bake.fail) return end
        mp.Name = p.n
        mp.Anchored, mp.CanCollide, mp.CanQuery, mp.CanTouch = true, false, false, false
        done(mp)
      end)
    end
    local function skin(mp, at, r, g, b)
      local sa = surf[at + 1]:Clone()
      sa.Color = RGB(r, g, b)
      sa.Parent = mp
    end
    local mesh = MC.open2(blob(J.mesh), tick)
    if not mesh then return "网格解不开" end
    for _, p in ipairs(J.parts) do
      piece(mesh, p, function(mp)
        mp.CFrame = AT * CF(p.c[1], p.c[2], p.c[3])
        mp.Color = RGB(p.col[1], p.col[2], p.col[3])
        skin(mp, p.at, p.col[1], p.col[2], p.col[3])
        mp.Parent = root
      end)
      if bad then return bad end
    end
    mesh = MC.open2(blob(J.mesh2), tick)
    local proto = {}
    for i, p in ipairs(J.models) do
      piece(mesh, p, function(mp) proto[i] = mp end)
      if bad then return bad end
    end
    while going > 0 do task.wait() end
    if bad then return bad end
    raw, mesh = nil, nil
    for k, q in ipairs(J.place) do   -- { 第几种, x, y, z, 绕竖轴几度, 三个方向的倍数, 颜色 }
      local p, base = J.models[q[1] + 1], proto[q[1] + 1]
      local mp = base:Clone()
      local s = V(q[6], q[7], q[8])
      mp.Name = "Prop"
      mp.Size = base.Size * s
      mp.CFrame = AT * CF(q[2], q[3], q[4]) * CFrame.Angles(0, math.rad(q[5]), 0) * CF(V(p.c[1], p.c[2], p.c[3]) * s)
      mp.Color = RGB(q[9], q[10], q[11])
      skin(mp, p.at, q[9], q[10], q[11])
      mp.Parent = root
      if k % 8 == 0 then tick() end
    end
    for _, mp in pairs(proto) do mp:Destroy() end
    -- 照旧用零件的：墙背后挡太阳的、窗格子、玻璃、灯管、地上的软污渍
    for i, q in ipairs(J.keep) do
      local p = Instance.new("Part")
      if q.t ~= "Block" then p.Shape = Enum.PartType[q.t] end
      p.Name = q.k
      p.Size = V(q.s[1], q.s[2], q.s[3])
      p.CFrame = AT * CF(table.unpack(q.cf))
      p.Color = RGB(q.c[1], q.c[2], q.c[3])
      p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
      p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
      p.Transparency = q.tr
      p.CastShadow = q.k == "hull" or q.k == "part"
      if q.k == "glass" then p.Material = Enum.Material.Glass
      elseif q.k == "neon" then p.Material = Enum.Material.Neon
      elseif q.k == "part" then p.Material = Enum.Material[q.m] or Enum.Material.Metal
      else p.Material = Enum.Material.SmoothPlastic end
      if q.d then
        local d = Instance.new("Decal")
        d.Face = Enum.NormalId[q.d.face]
        d.Texture, d.Transparency = q.d.tex, q.d.tr
        d.Color3 = Color3.new(q.d.c[1], q.d.c[2], q.d.c[3])
        d.Parent = p
      end
      p.Parent = root
      if i % 40 == 0 then tick() end
    end
    Set.artExtras(root, AT)   -- 门外的院子、光柱、光里的灰、照着车的几盏灯
    LL.LOOK.hangar = LL.HANGAR_ART
    Stage.useArt(root)
    S.n = #J.parts + #J.place
    return nil
  end

  local begun = false
  local function go()
    if begun or workspace:GetAttribute("BakeArt") ~= true then return end
    begun = true
    task.spawn(function()
      S.why = "在装"
      local t0 = os.clock()
      local ok, why = pcall(load)
      if ok and why == nil then
        S.why, S.t = "好了", os.clock() - t0
      else
        S.why = tostring(why)
        warn("[全面大战场] 影片级机库 " .. S.why .. "（照旧用零件拼的）")
      end
    end)
  end
  go()
  workspace:GetAttributeChangedSignal("BakeArt"):Connect(go)
end

return HangarArt

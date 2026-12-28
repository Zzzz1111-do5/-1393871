--!optimize 2
-- 全面大战场（客户端）——真模型现场装配（12-28 第一百一十一包）：打开地点文件就有微电影那套贴图的坦克、飞机，不用导入、不用上传
--   服务器 ArtServe.lua 存着压好的包；这里头一次要用哪个型号就去要，解开（MeshCodec 的 MC2、ImgCodec 的 IC1）、烤成静态网格和表面（Bake.lua），
--   放进 ReplicatedStorage.Imported.Veh / Air 的那个空文件夹，名字和手动导入的一样——VehModels / AirModels 当成导入过的用。
--   · 一次装一辆，解压是纯计算，摊在很多帧里做：机库里一两秒一辆，战场上少占一点
--   · 先后：自己开的 / 机库里正看着的 → 出击阵容 → 战场上碰见的（先要的先装）
--   · 爆反砖（一块块的，挨打炸掉时才用）等整车装完再烤
--   G.artState() → { 型号 = "在装" / "好了" / 不成的原因 }、装了几辆、一辆平均多久（性能面板 F7 看）；G.onArt(f)：装好一辆叫一声 f(kind, key)
local VehArt = {}

function VehArt.init(G)
  local RS = game:GetService("ReplicatedStorage")
  local Bake = require(RS:WaitForChild("Bake"))
  local Codec = require(RS:WaitForChild("ImgCodec"))
  local MC = require(RS:WaitForChild("MeshCodec"))
  local VM = require(script.Parent:WaitForChild("VehModels"))
  local AM = require(script.Parent:WaitForChild("AirModels"))
  local Http = game:GetService("HttpService")
  local V, CF = Vector3.new, CFrame.new
  local META = { veh = "ImportedMeta", air = "ImportedAir" }
  local PRE = { veh = "V_", air = "A_" }

  local state, queue, hooks = {}, {}, {}   -- state[包名] = "排着" / "在装" / "好了" / 原因
  local stat = { n = 0, t = 0, last = nil }
  G.artState = function() return state, stat end
  G.onArt = function(f) hooks[#hooks + 1] = f end
  G.artBusy = function() return stat.now end

  -- 摆法表（MeshCodec 的重复件）：第几条 → { 起面, 几面, CFrame }
  local function insts(b, n)
    local ru32, ru16, ri16, rf = buffer.readu32, buffer.readu16, buffer.readi16, buffer.readf32
    local out = table.create(n)
    for i = 0, n - 1 do
      local x, y, z = ri16(b, 6 * n + i * 2) / 32767, ri16(b, 8 * n + i * 2) / 32767, ri16(b, 10 * n + i * 2) / 32767
      local w = math.sqrt(math.max(0, 1 - x * x - y * y - z * z))
      out[i + 1] = { ru32(b, i * 4), ru16(b, 4 * n + i * 2), CF(rf(b, 12 * n + i * 4), rf(b, 16 * n + i * 4), rf(b, 20 * n + i * 4), x, y, z, w) }
    end
    return out
  end

  local function load(name, kind, key, folder)
    local RF = RS:WaitForChild("ArtGet", 15)
    if not RF then return "服务器没开" end
    local raw = RF:InvokeServer(name)
    if typeof(raw) ~= "buffer" or buffer.len(raw) < 16 or buffer.readstring(raw, 0, 3) ~= "VA1" then return "没要到数据" end
    local tick = Bake.ticker(G, 3)
    local nj = buffer.readu32(raw, 3)
    local J = Http:JSONDecode(buffer.readstring(raw, 7, nj))
    local function blob(r)
      local b = buffer.create(r[2])
      buffer.copy(b, 0, raw, 7 + nj + r[1], r[2])
      return Codec.unzip(b)
    end
    -- 表面：一两三张图集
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
      px = nil
      if not (c and n and r and m) then return "贴图烤不成：" .. tostring(Bake.fail) end
      local sa = Bake.surface({ ColorMap = c, NormalMap = n, RoughnessMap = r, MetalnessMap = m })
      if not sa then return "表面拼不成：" .. tostring(Bake.fail) end
      sa.Name = "SurfaceAppearance"
      surf[i] = sa
    end
    -- 网格
    local mesh = MC.open2(blob(J.mesh), tick)
    if not mesh then return "网格解不开" end
    local ins = J.inst and insts(blob(J.inst), J.ni) or {}
    raw = nil
    local pre = (kind == "sto") and "" or (PRE[kind] .. key .. "__")   -- 机载弹那一包：块名本来就是全的
    local made, parts, bad, going = {}, {}, nil, 0
    local function meta(p, over)   -- 包里的一块 → ImportedMeta / ImportedAir 那种写法
      local q = { g = p.g, c = p.c, s = p.s, a = p.a, col = p.col }
      for k, v in pairs(p.p or {}) do q[k] = v end
      for k, v in pairs(over or {}) do q[k] = v end
      return q
    end
    local function one(p)
      local list = nil
      if p.i then
        list = table.create(p.i[2])
        for j = 1, p.i[2] do list[j] = ins[p.i[1] + j] end
      end
      local q = MC.piece(mesh, p.f, list, V(p.c[1], p.c[2], p.c[3]), tick)
      local em = Bake.newMesh()
      if not em then bad = "可改网格要不到：" .. tostring(Bake.fail) return end
      MC.build2(em, q, tick, p.at == nil)
      while going >= 4 do task.wait() end   -- 烤是引擎在后台做的：最多四块一起
      going += 1
      task.spawn(function()
        local mp = Bake.part(em, nil, Enum.RenderFidelity.Automatic)
        pcall(function() em:Destroy() end)
        going -= 1
        if not mp then bad = "网格烤不成：" .. tostring(Bake.fail) return end
        mp.Name = pre .. p.n
        mp:SetAttribute("Art", true)
        mp.Anchored, mp.CanCollide, mp.CanQuery, mp.CanTouch = true, false, false, false
        if p.at then   -- 零件颜色给贴图的平均色：贴图盖着看不见，舱盖这些取色的（Hatch.lua）照它
          mp.Color = p.col and Color3.fromRGB(p.col[1], p.col[2], p.col[3]) or Color3.new(1, 1, 1)
          surf[p.at + 1]:Clone().Parent = mp
        end
        made[p.n] = mp
      end)
    end
    local bricks = {}
    for _, p in ipairs(J.parts) do
      parts[p.n] = meta(p)
      if p.p and p.p.k == "era" then bricks[#bricks + 1] = p else one(p) end
      if bad then return bad end
    end
    while going > 0 do task.wait() end
    if bad then return bad end
    if kind == "sto" then   -- 机载弹（WeaponModels.lua impStore）：X_<型号>__<块> → Imported.Stores.<型号>
      local n = 0
      for nm, mp in pairs(made) do
        local k = string.match(nm, "^X_([%w_]-)__")
        if k then
          local f = folder:FindFirstChild(k)
          if not f then
            f = Instance.new("Folder")
            f.Name = k
            f.Parent = folder
          end
          mp.Parent = f
          n += 1
        end
      end
      if n == 0 then return "一块都没有" end
      return nil
    end
    -- 一样的车轮：正主那几块克隆过去（另一边的转半圈，块上记 fl）
    for w, r in pairs(J.wheel or {}) do
      local ref, lo, hi = {}, nil, nil
      for _, p in ipairs(J.parts) do
        if p.g == r.r then
          ref[#ref + 1] = p
          local c, s = V(p.c[1], p.c[2], p.c[3]), V(p.s[1], p.s[2], p.s[3]) * 0.5
          lo, hi = lo and lo:Min(c - s) or (c - s), hi and hi:Max(c + s) or (c + s)
        end
      end
      for i, p in ipairs(ref) do
        local o = V(p.c[1], p.c[2], p.c[3]) - (lo + hi) * 0.5
        if r.fl then o = V(-o.X, o.Y, -o.Z) end
        local nm = w .. "_a" .. i
        local mp = made[p.n]:Clone()
        mp.Name = pre .. nm
        made[nm] = mp
        parts[nm] = meta(p, { g = w, fl = r.fl, c = { r.c[1] + o.X, r.c[2] + o.Y, r.c[3] + o.Z } })
      end
    end
    -- 换上：元数据里这一型的块表换成包里的（按组并过的），块放进文件夹，N 改成真的
    local M = require(RS:WaitForChild(META[kind]))
    local info = M.m[key]
    if not info then   -- 换涂装借外形的（攻击-11、攻击-2、直-20）：别的都照借的那一型
      info = setmetatable({}, { __index = M.m[J.src] })
      M.m[key] = info
    end
    info.parts = parts
    if J.wheels then info.wheels = J.wheels end   -- 原来和车身粘在一块的车轮，打包时拆开了（vehart.py unfuse）：转、颠照它
    local trk = {}
    for _, p in ipairs(J.parts) do if p.trk then trk[#trk + 1] = p.n end end
    if kind == "veh" then   -- 会转的履带（Tracks.lua）：原来那几块并过、改了名；带着一节真的履带板
      pcall(function()
        local T = require(RS:WaitForChild("TrackLoops"))[key]
        if not T then return end
        if #trk > 0 then T.trk = trk end
        local p = parts.Link
        if J.link and p then T.link = { L = J.link.L, x = J.link.x, y = J.link.y, z = J.link.z, c = V(p.c[1], p.c[2], p.c[3]), s = V(p.s[1], p.s[2], p.s[3]) } end
      end)
    end
    local n = 0
    for _, mp in pairs(made) do
      mp.Parent = folder
      n += 1
    end
    folder:SetAttribute("N", n)
    -- 爆反砖：慢慢烤，烤好一块放一块
    if #bricks > 0 then
      task.spawn(function()
        made = {}
        for _, p in ipairs(bricks) do
          one(p)
          if bad then break end
        end
        while going > 0 do task.wait() end
        for _, mp in pairs(made) do mp.Parent = folder end
        mesh = nil
      end)
    end
    return nil
  end

  local running = false
  local function run()
    if running then return end
    running = true
    task.spawn(function()
      while #queue > 0 do
        -- 挑最急的（同样急的先来先装）
        local bi = 1
        for i, q in ipairs(queue) do if q.pri > queue[bi].pri then bi = i end end
        local q = table.remove(queue, bi)
        state[q.name] = "在装"
        stat.now = q.name
        local t0 = os.clock()
        local ok, why = pcall(load, q.name, q.kind, q.key, q.folder)
        if ok and why == nil then
          state[q.name] = "好了"
          stat.n += 1
          stat.t += os.clock() - t0
          stat.last = os.clock() - t0
          for _, f in ipairs(hooks) do
            local okH, err = pcall(f, q.kind, q.key)
            if not okH then warn("[全面大战场] 真模型装好以后：" .. tostring(err)) end
          end
        else
          state[q.name] = tostring(why)
          warn("[全面大战场] 真模型 " .. q.name .. " 装不成：" .. tostring(why) .. "（照旧用零件拼的）")
        end
        stat.now = nil
        task.wait()
      end
      running = false
    end)
  end

  -- 要一个型号：pri 越大越急（3 自己开的 / 机库里看着的，2 出击阵容，1 别的）
  local want
  want = function(kind, key, pri)
    local name = kind .. "_" .. key
    pri = pri or 1
    if state[name] then
      if state[name] == "排着" then
        for _, q in ipairs(queue) do if q.name == name and pri > q.pri then q.pri = pri end end
      end
      return
    end
    local imp = RS:FindFirstChild("Imported")
    local d = imp and imp:FindFirstChild((kind == "veh") and "Veh" or "Air")
    local f = d and d:FindFirstChild(key)
    if kind == "sto" then   -- 机载弹：用户自己导入过就不管
      f = imp and imp:FindFirstChild("Stores")
      if not f or #f:GetChildren() > 0 or RS:GetAttribute("ArtStores") ~= true then state[name] = "不用" return end
    elseif not f or f:GetAttribute("Art") ~= true then return end
    if kind == "air" and key ~= "aft" and key ~= "tvc" then   -- 发动机后段、调节片（AirModels 的 aft / tvc）：飞机都要用，先装
      want("air", "aft", pri + 0.5)
      want("air", "tvc", pri + 0.5)
      want("sto", "stores", pri + 0.6)   -- 翼下挂的弹
    end
    state[name] = "排着"
    queue[#queue + 1] = { name = name, kind = kind, key = key, folder = f, pri = pri }
    run()
  end
  G.wantArt = want
  -- 这一型的真模型还在装（加载画面等它；装不成的不等）
  G.artPending = function(d)
    if not d then return false end
    local imp = RS:FindFirstChild("Imported")
    if not imp then return false end
    local got
    if d.kind == "jet" or d.kind == "heli" then got = AM.importedFor(d, 4) else got = VM.importedFor(d, 4) end
    if got then return false end
    for _, s in pairs(state) do if s == "排着" or s == "在装" then return true end end
    return false
  end
  -- 不在战场上（机库、科技树）看见的都算急的
  --   机库里一辆辆翻着看：最后点的那辆先装
  local seq = 0
  local function pri()
    if G.lightKey == "hoggar" and not G.preload then return 1 end
    seq += 1
    return 3 + seq * 1e-4
  end
  VM.wantArt = function(key, p) want("veh", key, p or pri()) end
  AM.wantArt = function(key, p) want("air", key, p or pri()) end
  -- 自己坐进去的那辆：插队
  task.spawn(function()
    while true do
      task.wait(0.5)
      local v = G.myVeh
      local d = v and v.def
      if d and #queue > 0 then
        pcall(function()
          if d.kind == "jet" or d.kind == "heli" then AM.importedFor(d, 4) else VM.importedFor(d, 4) end
        end)
      end
    end
  end)
end

return VehArt

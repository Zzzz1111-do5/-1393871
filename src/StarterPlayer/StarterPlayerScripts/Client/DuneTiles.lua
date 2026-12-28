--!native
--!optimize 2
-- 全面大战场（客户端）——整张图的远处地形：沙丘地块的光滑网格
--   用户 12-01：Sketchfab 上 Rostenbach 的「Dune - Arrakis (WIP)」（CC BY 4.0）——「你就把这个地形当成8x8平方公里 然后 复制套用得了」
--   「总之在能渲染非常远的基础上我不想看到任何棱角」「地形保持纯沙丘，全图一套光滑网格，远近一致」
--   地形函数（HoggarTerrain）整张图就是沙丘地块一块接一块平铺（DuneTile.lua）。在 Studio 里「导入 3D」导入过
--   models/terrain/dune_arrakis.glb（同一份高度切出来的 11 × 11 块网格，每块 2048 格见方，带光滑的法线；三档：H 24 × 24 格、L 8 × 8、X 4 × 4）
--   的话，这里跟着镜头把网格一块块摆出来：镜头周围 ±5 块（一万格）用 H，到 ±14 块（2.9 万格）用 L，再往外到 ±36 块（7.4 万格，
--   距离雾已经八成多）用 X——同一块网格重复摆，引擎合并着画（实例化），三角形一共五十多万。再往外到雾里那一圈由 HoggarFar 的平板封口。
--   没导入：这个模块不画，照旧由 HoggarFar 用零件拼同一张面（平的三角面，有棱角）——Studio 里屏幕上方提醒一行
--   · 普通的 MeshPart（每块正好 2048 格，不靠放大）：不会被新版 Studio 按包围盒裁掉
--   · 摆法同别的导入模型（Scenery / VehModels）：不看导入零件自己的位置、朝向、大小——大小照 ImportedDune 的数给，朝向只补
--     Roblox 导入时把每块网格各自转掉的那半圈（ImportTurn.lua）
--   · 坦克交战区（体素那一块，±10240）里也摆，沉下去 5 格：近处体素盖着它；远处体素不画（或者流式加载还没送到）的地方它顶上，不露空
--   · 不挡人、不挡射线、不碰撞：飞机撞地照地形函数（同一张面）
--   12-28 第一百一十包：没导入也行——Studio 里能现场烘焙时（workspace 属性 BakeArt，见 ReplicatedStorage/Bake.lua）由 DuneBake.lua 照同一份高度现拼现烤，
--     摆法一样，多两件事：交战区里不沉下去、盖在体素上面（体素那边沉了 DuneDrop 格，只管碰撞；看得见的地面、车、印子都照 Map.height：G.groundSkin、Map.skinTop），
--     镜头周围三乘三块再换成更细的（FI）
--   G.duneTiles：{ on, covers(x0, z0, x1, z1), center, edge, n, queue, why }——HoggarFar 看它：这一格归网格画的就不拼
local DuneTiles = {}

function DuneTiles.init(G)
  local RS = game:GetService("ReplicatedStorage")
  local RunService = game:GetService("RunService")
  local Map = G.Map
  local V, CF = Vector3.new, CFrame.new
  local floor, abs, max, min = math.floor, math.abs, math.max, math.min
  local META = require(RS:WaitForChild("ImportedDune"))
  local TURN = require(RS:WaitForChild("ImportTurn")).TURN   -- 导入的每块网格被 Roblox 在自己的坐标里转了半圈（ImportTurn.lua）：摆的时候转回来
  local PS, PN = META.PS, META.PN
  local R_HI, R_LO, R_XL = 5, 14, 36   -- 三档各铺到镜头外几块
  local PER_FRAME = 60                 -- 一帧最多摆几块
  local SINK = 5                       -- 体素那一块里沉下去多少（网格是一格格平的面，凹处比真的地面高出一两格；弹坑最深 5.5 格）
  local SETS = { { "HI", "H" }, { "LO", "L" }, { "XL", "X" } }
  do   -- 测试台：workspace 属性 DuneTilesCfg = "H,L,X"（铺的块数调小了跑得快）
    local cfg = workspace:GetAttribute("DuneTilesCfg")
    if type(cfg) == "string" then
      local a, b, c = cfg:match("^(%d+),(%d+),(%d+)$")
      if a then R_HI, R_LO, R_XL = tonumber(a), tonumber(b), tonumber(c) end
    end
  end

  local DB = require(script.Parent:WaitForChild("DuneBake"))
  local canBake = true
  local function baking() return canBake and Map.BAKE_ART == true and workspace:GetAttribute("BakeArt") == true end
  local state = { on = false, cells = {}, n = 0, why = "没导入", edge = 0, queue = 0 }
  G.duneTiles = state
  function state.covers() return false end

  -- 导入进来的零件（Imports.lua 收进 ReplicatedStorage.Imported.Terrain.dune；文件夹的属性 N = 一共几块：等都传到了再用）
  local function scan()
    local imp = RS:FindFirstChild("Imported")
    local f = imp and imp:FindFirstChild("Terrain")
    local d = f and f:FindFirstChild("dune")
    if not d and baking() then   -- 没导入、能现场烤
      DB.start(G)
      if DB.why then return nil, "现场烘焙没成：" .. DB.why end
      if not DB.sets then return nil, string.format("现场在烤（%d / %d 块）", DB.n, DB.total) end
      state.have = { H = PN * PN, L = PN * PN, X = PN * PN }
      return { HI = DB.sets.HI, LO = DB.sets.LO, XL = DB.sets.XL, baked = true }
    end
    if not d then return nil, "没导入" end
    local nWant = d:GetAttribute("N")
    if type(nWant) == "number" and #d:GetChildren() < nWant then return nil, "还在传（" .. #d:GetChildren() .. " / " .. nWant .. "）" end
    local sets = {}
    local have, full = {}, {}
    for _, st in ipairs(SETS) do
      local name, tag = st[1], st[2]
      sets[name] = {}
      local n = 0
      for pi = 0, PN - 1 do
        for pk = 0, PN - 1 do
          local p = d:FindFirstChild("P_dune__" .. tag .. "_" .. pi .. "_" .. pk)
          local m = META[name] and META[name][pi * PN + pk]
          if p and p:IsA("BasePart") and m then
            sets[name][pi * PN + pk] = { part = p, size = V(PS, m[2], PS), cy = m[1], pool = {} }
            n += 1
          end
        end
      end
      have[tag] = n
      full[name] = n == PN * PN
    end
    state.have = have
    local cnt = string.format("细 %d / 中 %d / 粗 %d，各该 %d 块", have.H or 0, have.L or 0, have.X or 0, PN * PN)
    -- 12-01 夜：原来 363 块少一块就整个不用（一下子退回零件拼的）。导入时 Studio 要一块块上传，中途断了、漏了几块是常事——
    --   现在三档里只要有一档齐了就用：缺的那一档拿齐的顶（细的缺了用中的，中的缺了用粗的，粗的缺了用中的）
    if not (full.HI or full.LO or full.XL) then
      return nil, "导入的不全（" .. cnt .. "）——重新导入一遍 models/terrain/dune_arrakis.glb"
    end
    local use = {
      HI = (full.HI and "HI") or (full.LO and "LO") or "XL",
      LO = (full.LO and "LO") or (full.XL and "XL") or "HI",
      XL = (full.XL and "XL") or (full.LO and "LO") or "HI",
    }
    local out = { HI = sets[use.HI], LO = sets[use.LO], XL = sets[use.XL] }
    local part = not (full.HI and full.LO and full.XL)
    -- 只有细的那一档：远处也用它的话六百万片三角形——铺的范围收到 ±18 块（3.7 万格，再远的归 HoggarFar 的平板）
    out.onlyFine = use.XL == "HI"
    return out, nil, part and ("只导入了一部分（" .. cnt .. "）：缺的那一档拿别的档顶着，重新导入一遍就全了") or nil
  end

  local sets = nil
  local folder = nil
  local SANDC = Color3.fromRGB(222, 189, 138)
  local SANDC0 = SANDC   -- 服务器设的原色
  -- 远处的沙色和近处统一（同 HoggarFar.lua sandFar：默认「交战区沙色」−20 时乘 FAR_K，12-02「我想看到颜色统一」）
  -- 12-02 晚用户又发截图说「颜色不一样」：交战区的体素（有沙纹、碎石那片）约 (227, 185, 86)，外面零件拼的那片 (248, 206, 98)——
  --   外面还亮一成、偏白一点；照这个比例再压（0.94, 0.84, 0.63 → 0.85, 0.745, 0.545）
  local FAR_K = { 0.85, 0.745, 0.545 }
  -- 12-06（用户「指的是交战区内外地图颜色」）：「交战区沙色」只调里面的体素，外面固定（同 HoggarFar.lua sandFar）
  local function sandFar()
    return Color3.new(math.clamp(SANDC0.R * FAR_K[1], 0, 1), math.clamp(SANDC0.G * FAR_K[2], 0, 1), math.clamp(SANDC0.B * FAR_K[3], 0, 1))
  end
  local function HT() return Map.HT end
  local OPX, OPZ = 0, 0
  local CI0, CI1, CK0, CK1 = 0, -1, 0, -1   -- 体素那一块占哪几格（整格在里面的）
  local BASE = 12
  local function setup()
    local T = HT()
    local DT = T and T.DUNE
    OPX, OPZ = (DT and DT.OPX) or 0, (DT and DT.OPZ) or 0
    BASE = (T and T.DUNE_BASE) or 12
    local C = T and T.CORE
    if C then
      CI0, CI1 = math.ceil(C.x0 / PS), floor(C.x1 / PS) - 1
      CK0, CK1 = math.ceil(C.z0 / PS), floor(C.z1 / PS) - 1
    end
    local c = Map.COLORS and Map.COLORS.Sand
    if typeof(c) == "Color3" then SANDC0 = c end
    SANDC = sandFar()
  end
  local function usable() return Map.NAME == "hoggar" and HT() ~= nil and HT().DUNE ~= nil and (HT().DUNE1 or 1) <= 0 end
  local function ck(i, k) return (i + 4096) * 8192 + (k + 4096) end
  local cells = state.cells   -- [ck] = { i, k, set, rec, part }
  local center = nil          -- 现在铺的中心（格子号）
  local queue = {}
  local hidden = true

  local function unit(i, k) return ((i + OPX) % PN) * PN + ((k + OPZ) % PN) end
  local function recOf(set, i, k)
    if set == "FI" then return DB.fine(unit(i, k)) or sets.HI[unit(i, k)] end
    return sets[set][unit(i, k)]
  end
  local function drop(c)
    if c.part then
      table.insert(c.rec.pool, c.part)
      c.part.Parent = nil
      c.part = nil
      state.n -= 1
    end
  end
  local function place(c)
    local rec = c.rec
    local p = table.remove(rec.pool)
    if not p then
      p = rec.part:Clone()
      if rec.baked then
        rec.out = rec.out or {}
        rec.out[p] = true   -- 摆过的都记着：沙纹贴图后到的话给它们补上
      end
      p.Name = "Dune"
      p.Anchored = true
      p.CanCollide, p.CanQuery, p.CanTouch = false, false, false
      p.CastShadow = false
      p.Material = Enum.Material.Sand
      p.Size = rec.size
      pcall(function() p.Locked = true end)
      pcall(function() p.DoubleSided = true end)   -- 裙边从两边都看得见（档和档的接缝靠它挡）
    end
    if not rec.baked and p.Color ~= SANDC then p.Color = SANDC end
    local inCore = c.i >= CI0 and c.i <= CI1 and c.k >= CK0 and c.k <= CK1
    p.CFrame = CF((c.i + 0.5) * PS, BASE + rec.cy - (inCore and state.sink or 0), (c.k + 0.5) * PS) * TURN
    p.Parent = folder
    c.part = p
    state.n += 1
  end
  local function lodOf(d) return (d <= R_HI) and "HI" or ((d <= R_LO) and "LO" or "XL") end
  -- 镜头换了一格：该有哪些块、各用哪一档；多的收、少的排上（近的先）
  local function plan(ci, ck0)
    center = { ci, ck0 }
    state.center = center
    table.clear(queue)
    for key, c in pairs(cells) do
      local d = max(abs(c.i - ci), abs(c.k - ck0))
      if d > R_XL then
        drop(c)
        cells[key] = nil
      else
        local w = (c.set == "FI" and d <= 1) and "FI" or lodOf(d)
        c.next = nil   -- 上次调档还没轮到，镜头又回来了：取消过时的请求
        if w ~= c.set then   -- 换档：新的摆上再收旧的（work 里）
          c.next = w
          queue[#queue + 1] = c
        elseif not c.part then
          queue[#queue + 1] = c
        end
      end
    end
    for i = ci - R_XL, ci + R_XL do
      for k = ck0 - R_XL, ck0 + R_XL do
        local key = ck(i, k)
        if not cells[key] then
          local w = lodOf(max(abs(i - ci), abs(k - ck0)))
          local c = { i = i, k = k, set = w, rec = recOf(w, i, k) }
          cells[key] = c
          queue[#queue + 1] = c
        end
      end
    end
    for _, c in ipairs(queue) do c.pri = max(abs(c.i - ci), abs(c.k - ck0)) end
    table.sort(queue, function(a, b) return a.pri > b.pri end)   -- 从尾巴拿：近的在后面
  end
  local function clear()
    for key, c in pairs(cells) do
      drop(c)
      cells[key] = nil
    end
    table.clear(queue)
    center = nil
    state.center = nil
  end
  local function covers(x0, z0, x1, z1)
    if not center or hidden then return false end
    local i0, i1 = floor(x0 / PS + 1e-6), floor((x1 - 1e-3) / PS)
    local k0, k1 = floor(z0 / PS + 1e-6), floor((z1 - 1e-3) / PS)
    return i0 >= center[1] - R_XL and i1 <= center[1] + R_XL and k0 >= center[2] - R_XL and k1 <= center[2] + R_XL
  end

  -- 现在摆着的那块网格在 (x, z) 处多高（跟前的 FI 96 格、HI 64 格；再远的不管，返回 nil）：照拼的时候同一种切法（DuneBake.lua：对角线从 (i, k+1) 到 (i+1, k)）
  local CUT = { FI = 96, HI = 64 }
  local function surfaceAt(x, z)
    local i, k = floor(x / PS), floor(z / PS)
    local c = cells[ck(i, k)]
    local n = c and c.part and CUT[c.set]
    if not n then return nil end
    local s = PS / n
    local u, v = (x - i * PS) / s, (z - k * PS) / s
    local a, b = min(floor(u), n - 1), min(floor(v), n - 1)
    u, v = u - a, v - b
    local x0, z0 = i * PS + a * s, k * PS + b * s
    local h = Map.height
    if u + v < 1 then
      local o = h(x0, z0)
      return o + (h(x0 + s, z0) - o) * u + (h(x0, z0 + s) - o) * v
    end
    local o = h(x0 + s, z0 + s)
    return o + (h(x0, z0 + s) - o) * (1 - u) + (h(x0 + s, z0) - o) * (1 - v)
  end
  state.top = surfaceAt   -- 测试用

  -- Studio 里：没导入（远处是零件拼的，有棱角）、网格精度不是 Precise——只在输出窗口说一声
  --   （12-04 用户「文字太尴尬了」：原来在屏幕上方挂一大行 15 秒；用户每次都是新打开的游戏文件，每次都看见）
  local hinted = {}
  local function hint(text)
    if not text or hinted[text] or not RunService:IsStudio() then return end
    hinted[text] = true
    warn("[全面大战场] " .. text)
  end

  local function start()
    setup()
    if sets.onlyFine then R_LO, R_XL = math.min(R_LO, 10), math.min(R_XL, 18) end
    folder = Instance.new("Folder")
    folder.Name = "DuneTiles"
    folder.Parent = nil
    state.covers = covers
    state.on = true
    state.sets = sets
    -- 现场烤的：体素沉下去了就平着地形函数摆；没沉（地点文件里早就烘好了地形）就抬高半格多，盖住体素坡上的棱
    local drop = tonumber(workspace:GetAttribute("DuneDrop")) or 0
    state.sink = sets.baked and ((drop >= 0.7) and -0.02 or -0.6) or SINK
    if sets.baked and Map.SKIN then Map.SKIN.lift, Map.SKIN.drop, Map.SKIN.at = -state.sink, drop, surfaceAt end
    state.edge = R_XL * PS
    state.why = "好了"
    -- 网格精度：三档是自己做的，要 Precise（Roblox 不再按距离减面）；P_ 开头的网格插件会自动改，没装插件的在这里提醒
    local okF, fid = pcall(function() return sets.HI[0].part.RenderFidelity end)
    if okF and fid ~= Enum.RenderFidelity.Precise and not sets.baked then
      warn("[全面大战场] 沙丘地形网格的精度（RenderFidelity）是 " .. tostring(fid) .. "，不是 Precise：远处的沙丘可能被引擎再减面。"
        .. "在 Studio 资源管理器里选中导入的 dune_arrakis 模型里的全部零件，属性面板 RenderFidelity 改成 Precise，保存")
    end
    if sets.baked then return end
    print("[全面大战场] 沙丘地形的光滑网格导入了：整张图的远处地形用它画（H / L / X 三档各 121 块，铺到镜头外 " .. R_XL * PS .. " 格）")
  end

  local acc, scanT, scanN = 0, 2, 0   -- 一进来就先看一次
  RunService.Heartbeat:Connect((G.perfWrap or function(_, f) return f end)("duneTiles", function(dt)
    acc += dt
    if not sets then
      -- 还没用上：隔一会儿再看（进服时几百块零件是陆续传到的；训练场 / 别的图不看）
      scanT += dt
      if scanT < ((scanN < 30) and 2 or 15) then return end
      scanT = 0
      scanN += 1
      if not usable() then return end
      local s, why, note = scan()
      state.why = why or note or "好了"
      if s then
        sets = s
        start()
        hint(note and ("远处地形的光滑网格" .. note) or nil)
        if note then warn("[全面大战场] 沙丘地形的网格" .. note) end
      elseif baking() then
        if DB.why then sets, canBake = nil, false end   -- 烤不成：以后只看导入的
      elseif scanN == 4 or (scanN > 4 and why ~= state.hinted) then
        -- 没导入 / 还在传 / 不全：屏幕上方一直留一行（只在 Studio 里），原因变了跟着改
        state.hinted = why
        hint("远处地形的光滑网格没用上（" .. tostring(why) .. "）：现在远处是零件拼的，有棱角。"
          .. "在 Studio 里「导入 3D」导入 models/terrain/dune_arrakis.glb（导进 Workspace），保存后再点开始")
        if scanN >= 4 and why ~= "没导入" then warn("[全面大战场] 沙丘地形的网格用不了：" .. tostring(why)) end
      end
      return
    end
    local cam = workspace.CurrentCamera
    if not cam then return end
    if acc >= 0.2 then
      acc = 0
      local p = cam.CFrame.Position
      local ps = p.X + p.Y + p.Z
      if ps - ps ~= 0 then return end   -- 镜头的位置不是正常的数（NaN、无穷大）：这一拍不动
      local zn = Map.Zones and Map.Zones.of(p.X, p.Z) or "battle"
      local show = zn == "battle" and usable()
      state.want = show   -- 进图前先加载（TestLoad.lua）看：镜头这一带用不用网格铺（不用的不等）
      if show ~= not hidden then
        hidden = not show
        folder.Parent = show and workspace or nil
        if sets.baked then G.groundSkin = show or nil end
        if not show then clear() else setup() end
      end
      if show then
        local ci, ck0 = floor(p.X / PS), floor(p.Z / PS)
        -- 镜头在格线两边小幅摆动时不反复换掉整圈网格。保留原来的三圈半径和每帧上限。
        if center then
          local band = 0.5 + min(0.08, 64 / PS)
          if abs(p.X / PS - center[1] - 0.5) < band then ci = center[1] end
          if abs(p.Z / PS - center[2] - 0.5) < band then ck0 = center[2] end
        end
        if not center or center[1] ~= ci or center[2] ~= ck0 then plan(ci, ck0) end
        -- 镜头跟前三乘三块换成细的（贴着地面时；飞高了看不出来）：没烤好先用着原来的，烤好了再换
        if sets.baked and p.Y - Map.height(p.X, p.Z) < (G.fly and 80 or 900) then
          for a = -1, 1 do
            for b = -1, 1 do
              local c = cells[ck(center[1] + a, center[2] + b)]
              if c and c.part and c.set == "HI" and not c.next and DB.fine(unit(c.i, c.k)) then
                c.next = "FI"
                queue[#queue + 1] = c
              end
            end
          end
        end
      end
    end
    local n = 0
    local per = G.preload and PER_FRAME * 6 or PER_FRAME   -- 进图前先加载（盖着加载画面，TestLoad.lua）：这几秒只管快摆完
    while #queue > 0 and n < per do
      local c = table.remove(queue)
      if cells[ck(c.i, c.k)] == c then
        if c.next then
          local old, oldRec = c.part, c.rec
          c.part = nil
          c.set, c.next = c.next, nil
          c.rec = recOf(c.set, c.i, c.k)
          if old then state.n -= 1 end
          place(c)
          if old then
            table.insert(oldRec.pool, old)
            old.Parent = nil
          end
        elseif not c.part then
          place(c)
        end
        n += 1
      end
    end
    state.queue = #queue
  end))
  if G.onMap then G.onMap(function() if sets then clear() hidden = true if sets.baked then G.groundSkin = nil end if folder then folder.Parent = nil end end end) end
end

return DuneTiles

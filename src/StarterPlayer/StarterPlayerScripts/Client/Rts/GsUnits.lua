--!optimize 2
-- 大战略（客户端）——地图上的部队：
--   计数牌：同一个省、同一个国家的师合成一块牌（国色条、几个师、主要兵种一个字、组织度 / 兵力两根细条；选中的白框、敌人红框、
--     在打仗的红点、被切断的琥珀底条）；在路上的师一个一块，沿着两个省之间的线滑过去；点牌子选中（GsInput）；
--   拉近了（镜头 < 650）：牌子旁边站一个 3D 小模型（步兵三个人、车一辆；用沙盘的单位模型，跟阵营），朝着走的方向；
--   箭头：自己的师要走的路（绿；往敌省打的那一段红），选中的更亮；
--   战斗：打仗的省一圈红光、上面一根两色的条（进攻方 / 守方剩的），时不时一团火光
local GsUnits = {}

function GsUnits.init(C)
  local Players = game:GetService("Players")
  local G = C.GD
  local S = C.gs
  local Th = C.Theme
  local T, F = Th.C, Th.F
  local V, CF, RGB, U2 = Vector3.new, CFrame.new, Color3.fromRGB, UDim2.new
  local MAT = Enum.Material
  local floor, min, max, exp = math.floor, math.min, math.max, math.exp
  local pg = Players.LocalPlayer:WaitForChild("PlayerGui")

  local folder = Instance.new("Folder")
  folder.Name = "GsUnits"
  folder.Parent = workspace
  -- 牌子要能点：放在 PlayerGui 里（Adornee 指着地图上的点）
  local guiF = Instance.new("Folder")
  guiF.Name = "GsCounters"
  guiF.Parent = pg

  C.gsSel = C.gsSel or {}
  local KIND = G.LINE_ORDER   -- 1 步兵 2 机械化 3 装甲 4 炮兵 5 自行火炮 6 火箭炮 7 反坦克 8 防空

  local function part(parent, size, cf, color, mat, shape)
    local p = Instance.new("Part")
    if shape then p.Shape = shape end
    p.Size, p.CFrame, p.Color = size, cf, color
    p.Material = mat or MAT.SmoothPlastic
    p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
    p.CastShadow = false
    p.Parent = parent
    return p
  end

  ---------------------------------------------------------------- 位置

  -- 省里部队站的位置：画了城市的省（地区首府：首都或三级以上）挪到城南边外面（别压着城、城名在北边）；
  --   城的半径同 GsWorld 的 city()：3 + √楼数 × 1.9
  local CITY_N = { 3, 5, 8, 12, 16 }
  local function provPos(p)
    local pos = C.gsProvPos(p)
    local pr = S.map and S.map.P[p]
    local st = pr and S.map.S[pr.state]
    if st and st.capProv == p and (pr.capital or st.cat >= 3) then
      local n = (CITY_N[st.cat] or 5) + (pr.capital and 6 or 0)
      local x, z = pos.X, pos.Z + 3 + math.sqrt(n) * 1.9 + 5
      return Vector3.new(x, C.gsHeight(x, z), z)
    end
    return pos
  end
  -- 一个师现在该在哪（在路上的：两个省中心之间按走了几成插）
  local function divPos(d)
    local a = provPos(d.prov)
    if d.nxt and d.nxt ~= 0 and d.moving and not d.attacking then
      local b = provPos(d.nxt)
      local p = a:Lerp(b, d.frac or 0)
      return V(p.X, C.gsHeight(p.X, p.Z), p.Z), (b - a)
    end
    if d.attacking and d.nxt and d.nxt ~= 0 then
      -- 进攻的：往目标那边挪一小步（看得出往哪打）
      local b = provPos(d.nxt)
      local p = a:Lerp(b, 0.18)
      return V(p.X, C.gsHeight(p.X, p.Z), p.Z), (b - a)
    end
    return a, nil
  end
  C.gsDivPos = divPos

  ---------------------------------------------------------------- 3D 小模型

  -- 模板：沙盘的单位模型（C.unitPreview），按比例放大，记下每块零件相对「底面中心」的 CFrame；
  --   摆的时候每块零件 = 底面中心的位置 × 相对的 CFrame（不靠 Model:PivotTo / GetPivot，模型的支点在哪都不影响）
  local tplCache = {}
  local tplF = Instance.new("Folder")
  tplF.Name = "GsTpl"
  local function partsOf(m)
    local list = {}
    for _, p in ipairs(m:GetDescendants()) do if p:IsA("BasePart") then list[#list + 1] = p end end
    return list
  end
  local function bottomCenter(parts)
    local x0, y0, z0, x1, z1 = 1e9, 1e9, 1e9, -1e9, -1e9
    for _, p in ipairs(parts) do
      local pos, sz = p.Position, p.Size
      local r = max(sz.X, sz.Z) / 2
      x0, x1 = min(x0, pos.X - r), max(x1, pos.X + r)
      z0, z1 = min(z0, pos.Z - r), max(z1, pos.Z + r)
      y0 = min(y0, pos.Y - sz.Y / 2)
    end
    return CF((x0 + x1) / 2, y0, (z0 + z1) / 2)
  end
  local function campOf(nid)
    local n = S.nats[nid]
    local c = n and n.camp
    if c == "west" or c == "east" then return c end
    return (nid % 2 == 1) and "west" or "east"
  end
  local function modelFor(kind, nid)
    local camp = campOf(nid)
    local key = kind .. "/" .. camp
    local t = tplCache[key]
    if t == nil then
      t = false
      local b = G.BAT[KIND[kind] or "inf"]
      local ukey = b and b.model or "rifle"
      local ok, m = pcall(function() return C.unitPreview and C.unitPreview(ukey, camp, 1) end)
      if ok and m then
        local isInf = (C.D.U[ukey] and C.D.U[ukey].armor == "inf")
        local model = Instance.new("Model")
        local s = isInf and 2.6 or 1.7   -- 第六十九包：原来 4 / 2.4，拉近了大得盖住城市
        local copies = isInf and 3 or 1
        local list = {}
        for i = 1, copies do
          local c = (i == 1) and m or m:Clone()
          local ps = partsOf(c)
          local base = bottomCenter(ps)
          -- 步兵三个人站成一个小三角
          local a = i * 2.1
          local off = isInf and CF(math.cos(a) * 0.55 * s, 0, math.sin(a) * 0.55 * s) or CF()
          for _, p in ipairs(ps) do
            local rel = base:ToObjectSpace(p.CFrame)
            list[#list + 1] = { p = p, rel = off * (CF(rel.Position * s) * (rel - rel.Position)) }
            p.Size = p.Size * s
            p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
            p.CastShadow = false
          end
          for _, sm in ipairs(c:GetDescendants()) do
            if sm:IsA("SpecialMesh") then
              if sm.MeshType == Enum.MeshType.FileMesh then sm.Scale = sm.Scale * s end
              sm.Offset = sm.Offset * s
            end
          end
          c.Parent = model
        end
        for i, e in ipairs(list) do e.p.Name = "g" .. i end
        model.Parent = tplF
        t = { model = model, list = list }
      end
      tplCache[key] = t
    end
    return t or nil
  end
  -- 一份模型：克隆模板、按名字找回每块零件
  local function newModel(tpl)
    local m = tpl.model:Clone()
    local byName = {}
    for _, p in ipairs(partsOf(m)) do byName[p.Name] = p end
    local parts = {}
    for i, e in ipairs(tpl.list) do
      local p = byName["g" .. i]
      if p then parts[#parts + 1] = { p = p, rel = e.rel } end
    end
    m.Parent = folder
    return { model = m, parts = parts }
  end
  local function placeModel(inst, base)
    for _, e in ipairs(inst.parts) do e.p.CFrame = base * e.rel end
  end

  ---------------------------------------------------------------- 计数牌

  local groups = {}   -- key → { anchor, bb, ... }
  -- 牌子：上面一行 XX（师）；国色细条 + 北约兵种符号框 + 几个师；下面组织度、兵力两根细条
  local CW, CH = 74, 38
  local function newCounter(key)
    local g = { key = key }
    g.anchor = part(folder, V(0.2, 0.2, 0.2), CF(), RGB(0, 0, 0))
    g.anchor.Transparency = 1
    g.anchor.Name = "Anchor"
    local bb = Instance.new("BillboardGui")
    bb.Name = "Counter"
    bb.Size = U2(0, CW, 0, CH)
    bb.StudsOffsetWorldSpace = V(0, 3.6, 0)
    bb.AlwaysOnTop = true
    bb.LightInfluence = 0
    bb.Active = true
    bb.Adornee = g.anchor
    bb.ResetOnSpawn = false
    bb.Parent = guiF
    -- 一层透明的底：远近缩放放在它上面（UIScale 管它和里面的一切）
    local rootF = Instance.new("Frame")
    rootF.Name = "Root"
    rootF.BackgroundTransparency = 1
    rootF.BorderSizePixel = 0
    rootF.Size = U2(0, CW, 0, CH)
    rootF.Parent = bb
    local scale = Instance.new("UIScale")
    scale.Parent = rootF
    g.scale = scale
    local btn = Instance.new("TextButton")
    btn.Name = "Plate"
    btn.AutoButtonColor = false
    btn.Text = ""
    btn.Size = U2(0, CW, 0, 22)
    btn.Position = U2(0, 0, 0, 9)
    btn.BackgroundColor3 = RGB(34, 37, 40)
    btn.BackgroundTransparency = 0.08
    btn.BorderSizePixel = 0
    btn.Parent = rootF
    local sh = Instance.new("UIGradient")
    sh.Rotation = 90
    sh.Color = ColorSequence.new(RGB(255, 255, 255), RGB(160, 160, 160))
    sh.Parent = btn
    local stroke = Instance.new("UIStroke")
    stroke.Thickness = 1
    stroke.Color = T.LINE
    stroke.Transparency = 0.75
    stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    stroke.Parent = btn
    local strip = Instance.new("Frame")
    strip.BorderSizePixel = 0
    strip.Size = U2(0, 4, 1, 0)
    strip.Parent = btn
    local num = Instance.new("TextLabel")
    num.BackgroundTransparency = 1
    num.Position = U2(0, 40, 0, 0)
    num.Size = U2(1, -45, 1, 0)
    num.Font = F.mono
    num.TextSize = 13
    num.TextXAlignment = Enum.TextXAlignment.Right
    num.TextColor3 = T.TEXT
    num.Parent = btn
    local dot = Instance.new("Frame")
    dot.BorderSizePixel = 0
    dot.Size = U2(0, 5, 0, 5)
    dot.Position = U2(1, -3, 0, -3)
    dot.BackgroundColor3 = RGB(226, 82, 64)
    dot.Visible = false
    dot.Parent = btn
    -- 两根细条：组织度、兵力
    local function bar(y, col)
      local bg = Instance.new("Frame")
      bg.BorderSizePixel = 0
      bg.BackgroundColor3 = RGB(0, 0, 0)
      bg.BackgroundTransparency = 0.3
      bg.Position = U2(0, 0, 0, y)
      bg.Size = U2(0, CW, 0, 2)
      bg.Parent = rootF
      local f = Instance.new("Frame")
      f.BorderSizePixel = 0
      f.BackgroundColor3 = col
      f.Size = U2(1, 0, 1, 0)
      f.Parent = bg
      return f
    end
    g.orgBar = bar(32, RGB(126, 170, 100))
    g.hpBar = bar(35, RGB(190, 184, 170))
    g.bb, g.btn, g.stroke, g.strip, g.num, g.dot = bb, btn, stroke, strip, num, dot
    btn.MouseButton1Click:Connect(function()
      if C.gsClickGroup then C.gsClickGroup(g) end
    end)
    btn.MouseButton2Click:Connect(function()
      if C.gsRightGroup then C.gsRightGroup(g) end
    end)
    groups[key] = g
    return g
  end
  -- 兵种符号（换了主要兵种 / 关系才重画）
  -- 兵种符号：框里填这个国家的国色（压暗一点）、符号白色（第七十包：原来一律深灰底、按关系上色——满地图一个样）；
  --   跟自己的关系看牌子外圈的颜色
  local function setSymbol(g, kind, natCol)
    local sig = kind .. ":" .. tostring(natCol)
    if g.symSig == sig then return end
    g.symSig = sig
    if g.sym then g.sym:Destroy() end
    if C.gsIcon then
      g.sym = C.gsIcon.unit(g.btn, KIND[kind] or "inf", 28, 16, U2(0, 8, 0, 3), RGB(240, 238, 230),
        { fill = natCol:Lerp(RGB(0, 0, 0), 0.22), echelon = "XX", t = 1 })
    end
  end
  local function dropGroup(key)
    local g = groups[key]
    if not g then return end
    g.anchor:Destroy()
    g.bb:Destroy()
    if g.model then g.model.model:Destroy() end
    groups[key] = nil
  end
  C.gsGroups = groups

  ---------------------------------------------------------------- 每帧：分组、摆位置、刷牌子

  local function relColor(nid)
    local r = C.gsRel(nid)
    if r == "self" then return T.GOOD elseif r == "enemy" then return T.BAD elseif r == "ally" then return RGB(170, 196, 150) end
    return T.MUTE
  end
  local acc = 0
  C.step("gsUnits", 40, function(dt)
    if C.scene ~= "strat" or not C.gsWorldReady then
      if next(groups) then
        for k in pairs(groups) do dropGroup(k) end
      end
      return
    end
    -- 分组：停着的（含进攻的）按 省 + 国家；在路上的一个师一组
    local want = {}
    for id, d in pairs(S.divs) do
      local key
      if d.moving and not d.attacking and d.nxt ~= 0 then key = "m" .. id else key = "s" .. d.prov .. ":" .. d.nat end
      local w = want[key]
      if not w then
        w = { list = {}, nat = d.nat, prov = d.prov, moving = key:sub(1, 1) == "m" }
        want[key] = w
      end
      table.insert(w.list, d)
    end
    for k in pairs(groups) do if not want[k] then dropGroup(k) end end
    -- 同一个省里几个国家的牌子：左右错开
    local slot = {}
    local camD = C.camDist or 600
    local near = camD < 650
    local k = 1 - exp(-dt * 10)
    for key, w in pairs(want) do
      local g = groups[key] or newCounter(key)
      g.list, g.nat, g.prov, g.moving = w.list, w.nat, w.prov, w.moving
      local d0 = w.list[1]
      local pos, dir = divPos(d0)
      if not w.moving then
        local s = slot[w.prov] or 0
        slot[w.prov] = s + 1
        if s > 0 then pos += V(((s % 2 == 1) and 1 or -1) * (4 + floor((s - 1) / 2) * 4), 0, 3) end
      end
      -- 平滑地挪过去
      local cur = g.pos or pos
      g.pos = cur:Lerp(pos, (g.pos and k) or 1)
      g.anchor.CFrame = CF(g.pos)
      -- 牌子
      local n = #w.list
      local orgS, hpS, battle, oos, sel, retreat = 0, 0, false, false, false, false
      local kinds = {}
      for _, d in ipairs(w.list) do
        orgS += d.org or 0
        hpS += d.hp or 0
        if d.battle or d.attacking then battle = true end
        if d.oos then oos = true end
        if d.retreat then retreat = true end
        if C.gsSel[d.id] then sel = true end
        kinds[d.kind] = (kinds[d.kind] or 0) + 1
      end
      local mk, mn = 1, -1
      for kk, c in pairs(kinds) do
        if c > mn or (c == mn and kk > mk) then mk, mn = kk, c end
      end
      g.kind = mk
      g.strip.BackgroundColor3 = C.gsColor(w.nat)
      g.num.Text = tostring(n)
      g.orgBar.Size = U2(math.clamp(orgS / n, 0, 1), 0, 1, 0)
      g.hpBar.Size = U2(math.clamp(hpS / n, 0, 1), 0, 1, 0)
      g.dot.Visible = battle and (os.clock() % 0.8 < 0.55)
      local rc = relColor(w.nat)
      setSymbol(g, mk, C.gsColor(w.nat))
      g.stroke.Color = sel and RGB(255, 255, 255) or rc
      g.stroke.Transparency = sel and 0 or 0.3
      g.stroke.Thickness = sel and 2 or 1
      g.btn.BackgroundColor3 = oos and RGB(72, 54, 22) or (retreat and RGB(56, 40, 36) or RGB(34, 37, 40))
      g.num.TextColor3 = (C.gsRel(w.nat) == "self") and T.TEXT or T.MUTE
      -- 3D 小模型（拉近了才有）
      if near then
        if not g.model or g.modelKind ~= mk then
          if g.model then g.model.model:Destroy() end
          local tpl = modelFor(mk, w.nat)
          g.model = tpl and newModel(tpl) or nil
          g.modelKind = mk
          g.placed = nil
        end
        if g.model then
          local yaw = g.yaw or 0
          if dir and dir.Magnitude > 0.1 then
            local want2 = math.atan2(-dir.X, -dir.Z)
            local dyaw = (want2 - yaw + math.pi) % (2 * math.pi) - math.pi
            yaw += dyaw * min(1, dt * 4)
          end
          g.yaw = yaw
          -- 停着的不用每帧摆
          local sig = floor(g.pos.X * 10) .. "," .. floor(g.pos.Z * 10) .. "," .. floor(yaw * 100)
          if sig ~= g.placed then
            g.placed = sig
            placeModel(g.model, CF(g.pos) * CFrame.Angles(0, yaw, 0))
          end
        end
      elseif g.model then
        g.model.model:Destroy()
        g.model = nil
      end
      -- 远了牌子小一点
      local sc = math.clamp(1.15 - camD / 3000, 0.75, 1.1)
      g.bb.Size = U2(0, CW * sc, 0, CH * sc)
      g.scale.Scale = sc
    end
    acc += dt
  end)

  ---------------------------------------------------------------- 箭头（自己的师要走的路）

  local arrowF = Instance.new("Folder")
  arrowF.Name = "GsArrows"
  arrowF.Parent = workspace
  local lastSig = ""
  local ARROW_MOVE, ARROW_ATK = RGB(150, 196, 126), RGB(212, 92, 70)
  local function seg(a, b, col, w, tr)
    local mid = (a + b) / 2
    local len = (b - a).Magnitude
    if len < 0.1 then return end
    local p = part(arrowF, V(w, 0.18, len + w * 0.8), CFrame.lookAt(mid, b), col, MAT.SmoothPlastic)
    p.Transparency = tr
  end
  -- 箭头：两块楔子侧躺、对拼成一个平放的等腰三角，尖朝路的方向
  local function head(at, from, col, tr)
    local dir = (at - from)
    if dir.Magnitude < 0.1 then return end
    local u = dir.Unit
    local L, hw = 4.6, 2.4
    local base = CFrame.lookAt(at - u * (L / 2), at + u)
    for _, sgn in ipairs({ 1, -1 }) do
      local w = Instance.new("WedgePart")
      w.Anchored, w.CanCollide, w.CanQuery, w.CanTouch = true, false, false, false
      w.Size = V(0.3, hw, L)
      w.Color = col
      w.Material = MAT.SmoothPlastic
      w.Transparency = tr
      w.CastShadow = false
      w.CFrame = base * CFrame.Angles(0, 0, sgn * math.pi / 2) * CF(0, hw / 2, 0)
      w.Parent = arrowF
    end
  end
  local function rebuildArrows()
    arrowF:ClearAllChildren()
    local me = S.me
    if not me or not me.paths then return end
    for sid, path in pairs(me.paths) do
      local d = S.divs[tonumber(sid)]
      if d and #path > 0 then
        local sel = C.gsSel[d.id]
        local pts = { (divPos(d)) + V(0, 1.2, 0) }
        for _, p in ipairs(path) do pts[#pts + 1] = provPos(p) + V(0, 1.2, 0) end
        -- 走的路：自己 / 盟友的地方灰绿，往敌省打的那一段红；选中的不透明、粗一点
        for i = 1, #pts - 1 do
          local hostile = C.gsAtWar(S.you, S.ctrl[path[i]] or 0)
          local col = hostile and ARROW_ATK or ARROW_MOVE
          seg(pts[i], pts[i + 1], col, sel and 1.2 or 0.8, sel and 0.02 or 0.3)
        end
        local lastHostile = C.gsAtWar(S.you, S.ctrl[path[#path]] or 0)
        head(pts[#pts], pts[#pts - 1], lastHostile and ARROW_ATK or ARROW_MOVE, sel and 0.02 or 0.3)
      end
    end
  end
  local arrowAcc = 0
  C.step("gsArrows", 41, function(dt)
    if C.scene ~= "strat" or not C.gsWorldReady then
      if #arrowF:GetChildren() > 0 then arrowF:ClearAllChildren() end
      lastSig = ""
      return
    end
    arrowAcc += dt
    if arrowAcc < 0.3 then return end
    arrowAcc = 0
    local me = S.me
    local parts = {}
    for sid, path in pairs(me and me.paths or {}) do
      local d = S.divs[tonumber(sid)]
      if d then
        parts[#parts + 1] = sid .. ":" .. table.concat(path, ",") .. ":" .. floor((d.frac or 0) * 10) .. (C.gsSel[d.id] and "s" or "")
      end
    end
    table.sort(parts)
    local sig = table.concat(parts, ";")
    if sig ~= lastSig then
      lastSig = sig
      rebuildArrows()
    end
  end)

  ---------------------------------------------------------------- 战斗

  local battleF = Instance.new("Folder")
  battleF.Name = "GsBattles"
  battleF.Parent = workspace
  local bviews = {}
  local function newBattle(p)
    local b = { p = p }
    local pos = provPos(p)
    b.ring = part(battleF, V(0.2, 0.2, 0.2), CF(pos + V(0, 0.4, 0)), RGB(0, 0, 0))
    b.ring.Transparency = 1
    local ok = pcall(function()
      local a = Instance.new("CylinderHandleAdornment")
      a.Radius = 9
      a.InnerRadius = 8.2
      a.Height = 0.3
      a.CFrame = CFrame.Angles(math.pi / 2, 0, 0)
      a.Color3 = RGB(206, 78, 60)
      a.Transparency = 0.45
      a.AlwaysOnTop = false
      a.Adornee = b.ring
      a.Parent = b.ring
      b.adorn = a
    end)
    if not ok then b.adorn = nil end
    local bb = Instance.new("BillboardGui")
    bb.Size = U2(0, 92, 0, 18)
    bb.StudsOffsetWorldSpace = V(0, 10, 0)
    bb.AlwaysOnTop = true
    bb.LightInfluence = 0
    bb.Adornee = b.ring
    bb.Parent = guiF
    -- 左边：交叉的两把剑（两道斜线 + 护手）
    local plate = Instance.new("Frame")
    plate.BorderSizePixel = 0
    plate.BackgroundColor3 = RGB(20, 22, 24)
    plate.BackgroundTransparency = 0.12
    plate.Size = U2(0, 18, 0, 18)
    plate.Parent = bb
    if C.gsIcon then
      local col = RGB(222, 96, 74)
      C.gsIcon.line(plate, 4, 4, 14, 14, 1.6, col)
      C.gsIcon.line(plate, 14, 4, 4, 14, 1.6, col)
      C.gsIcon.line(plate, 3, 11, 7, 15, 1.4, col)
      C.gsIcon.line(plate, 15, 11, 11, 15, 1.4, col)
    end
    local bg = Instance.new("Frame")
    bg.BorderSizePixel = 0
    bg.Position = U2(0, 22, 0, 6)
    bg.Size = U2(0, 70, 0, 6)
    bg.BackgroundColor3 = RGB(0, 0, 0)
    bg.BackgroundTransparency = 0.2
    bg.Parent = bb
    local fa = Instance.new("Frame")
    fa.BorderSizePixel = 0
    fa.Position = U2(0, 1, 0, 1)
    fa.Size = U2(0.5, -1, 1, -2)
    fa.Parent = bg
    local fd = Instance.new("Frame")
    fd.BorderSizePixel = 0
    fd.AnchorPoint = Vector2.new(1, 0)
    fd.Position = U2(1, -1, 0, 1)
    fd.Size = U2(0.5, -1, 1, -2)
    fd.Parent = bg
    b.bb, b.fa, b.fd = bb, fa, fd
    b.nextFx = os.clock() + math.random() * 0.6
    bviews[p] = b
    return b
  end
  local function dropBattle(p)
    local b = bviews[p]
    if not b then return end
    b.ring:Destroy()
    b.bb:Destroy()
    bviews[p] = nil
  end
  -- 一团火光：亮的小球胀大、淡掉；一团烟：灰的球慢慢胀大、往上飘、淡掉（拉近了才放）
  local flashes = {}
  local smokes = {}
  local function smoke(pos)
    local s = part(battleF, V(2, 2, 2), CF(pos), RGB(92, 90, 86), MAT.SmoothPlastic, Enum.PartType.Ball)
    s.Transparency = 0.45
    smokes[#smokes + 1] = { p = s, t = 0, y0 = pos.Y, x = pos.X, z = pos.Z }
  end
  local function flash(pos)
    local s = part(battleF, V(1.2, 1.2, 1.2), CF(pos), RGB(255, 176, 96), MAT.Neon, Enum.PartType.Ball)
    s.Transparency = 0.1
    local l = Instance.new("PointLight")
    l.Color = RGB(255, 170, 90)
    l.Range = 14
    l.Brightness = 2
    l.Parent = s
    flashes[#flashes + 1] = { p = s, l = l, t = 0 }
  end
  C.step("gsBattles", 42, function(dt)
    if C.scene ~= "strat" or not C.gsWorldReady then
      for p in pairs(bviews) do dropBattle(p) end
      for _, f in ipairs(flashes) do f.p:Destroy() end
      table.clear(flashes)
      for _, sm in ipairs(smokes) do sm.p:Destroy() end
      table.clear(smokes)
      return
    end
    for p in pairs(bviews) do if not S.battles[p] then dropBattle(p) end end
    local now = os.clock()
    local near = (C.camDist or 600) < 700
    for p, bt in pairs(S.battles) do
      local b = bviews[p] or newBattle(p)
      local r = math.clamp(bt.ratio or 0.5, 0.02, 0.98)
      b.fa.Size = U2(r, -1, 1, -2)
      b.fd.Size = U2(1 - r, -1, 1, -2)
      b.fa.BackgroundColor3 = C.gsColor(bt.an)
      b.fd.BackgroundColor3 = C.gsColor(bt.dn)
      if b.adorn then b.adorn.Transparency = 0.2 + 0.25 * (0.5 + 0.5 * math.sin(now * 5)) end
      if near and now >= b.nextFx then
        b.nextFx = now + 0.35 + math.random() * 0.7
        local c = provPos(p)
        local a = math.random() * 6.283
        local rr = 2 + math.random() * 7
        local x, z = c.X + math.cos(a) * rr, c.Z + math.sin(a) * rr
        local gy = C.gsHeight(x, z)
        if math.random() < 0.55 then flash(V(x, gy + 0.8, z)) end
        smoke(V(x + 1, gy + 1.5, z))
      end
    end
    for i = #smokes, 1, -1 do
      local sm = smokes[i]
      sm.t += dt
      local k = sm.t / 2.4
      if k >= 1 then
        sm.p:Destroy()
        table.remove(smokes, i)
      else
        local sz = 2 + k * 5
        sm.p.Size = V(sz, sz * 0.8, sz)
        sm.p.CFrame = CF(sm.x + k * 2, sm.y0 + k * 5, sm.z)
        sm.p.Transparency = 0.45 + 0.55 * k
      end
    end
    for i = #flashes, 1, -1 do
      local f = flashes[i]
      f.t += dt
      local k = f.t / 0.7
      if k >= 1 then
        f.p:Destroy()
        table.remove(flashes, i)
      else
        local s = 1.2 + k * 3.4
        f.p.Size = V(s, s, s)
        f.p.Transparency = 0.1 + 0.9 * k
        f.l.Brightness = 2 * (1 - k)
      end
    end
  end)
  C.on("gsInit", function()
    for k in pairs(groups) do dropGroup(k) end
    for p in pairs(bviews) do dropBattle(p) end
    arrowF:ClearAllChildren()
    lastSig = ""
    table.clear(C.gsSel)
  end)
end

return GsUnits

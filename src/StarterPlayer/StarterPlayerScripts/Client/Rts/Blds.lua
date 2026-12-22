--!optimize 2
-- 建国（客户端）——建筑：模型在 BldArt.lua 里拼（两个阵营两种建筑语言，城里的民房按地图给的样式和层数拼），这里管活的部分：
--   刚摆下在脚手架里从地里升起来（大的有塔吊），完工脚手架收掉；夜里窗户随机亮灯、路灯和探照灯亮；
--   打坏了冒烟、着火；被拆了塌下去、炸几下、留一堆瓦砾；
--   会动的：雷达天线转、卫星中心的大锅慢慢转、油井磕头机点头、导弹井发射时两扇井盖掀开、防御塔的炮塔跟着目标转
local Blds = {}

function Blds.init(C)
  local D, RM = C.D, C.RM
  local V, CF, RGB = Vector3.new, CFrame.new, Color3.fromRGB
  local MAT = Enum.Material
  local floor, max, min, sin, cos, pi, abs = math.floor, math.max, math.min, math.sin, math.cos, math.pi, math.abs
  local CELL = D.CELL
  local hash2 = RM.hash2

  local folder = Instance.new("Folder")
  folder.Name = "RtsBuildings"
  folder.Parent = workspace
  local views = C.blds

  local Art = C.Art
  local WIN_ON = { RGB(255, 214, 150), RGB(255, 226, 176), RGB(255, 200, 130) }

  ---------------------------------------------------------------- 建、摆、动

  local function relColor(nid)
    local r = C.rel(nid)
    local T = C.Theme.C
    if r == "self" or r == "ally" then return T.GOOD elseif r == "enemy" then return T.BAD end
    return T.NEUTRAL
  end
  local function nationColor(nid)
    local n = C.nations[nid]
    if not n then return RGB(200, 200, 196) end
    local c = D.NATION_COLORS[n.color or 1] or D.NATION_COLORS[1]
    return RGB(c[1], c[2], c[3])
  end

  local function build(v)
    local key = v.key
    local w, d = v.w * CELL, v.d * CELL
    local x, z = D.bldCenter(key, v.i, v.j)
    if v.w ~= D.B[key].w or v.d ~= D.B[key].d then x, z = -D.HALF + (v.i + v.w / 2) * CELL, -D.HALF + (v.j + v.d / 2) * CELL end
    local map = C.map
    local y = 0
    local n = 0
    for j = v.j, v.j + v.d - 1 do
      for i = v.i, v.i + v.w - 1 do
        if D.inMap(i, j) then y += map.cellH[map.idx(i, j)] n += 1 end
      end
    end
    y = (n > 0) and (y / n) or RM.GROUND
    local rot = (v.rot or (v.owner ~= 0 and C.nations[v.owner] and C.nations[v.owner].start and (C.nations[v.owner].start == 2 or C.nations[v.owner].start == 3))) and pi or 0
    if key == "airfield" or key == "refinery" or key == "factory" or key == "barracks" then rot = 0 end   -- 门、停机位朝向跟服务器的规则一致
    local origin = CF(x, y, z) * CFrame.Angles(0, rot, 0)
    local camp = C.campOf(v.owner)
    local B = Art.newB(origin, Art.PAL[camp] or Art.PAL.west, nationColor(v.owner), v.i * 131 + v.j * 17, camp)
    local ok, err = pcall(Art.build, B, key, v.w, v.d, { kind = v.civ or "house", fl = v.fl or 2 })
    if not ok then C.showError("建筑模型 " .. key .. "：" .. tostring(err)) end
    -- 还在建的：围一圈脚手架（大的加一台塔吊），楼在里面升起来，完工收掉
    if v.r and v.r > 0 and key ~= "civ" and key ~= "oil" and not D.B[key].wall then
      local ok2, list = pcall(Art.scaffold, B, w - 1, d - 1, max(3, (B.top or 6) + 0.6))
      if ok2 then B.scaf = list end
    end
    B.model.Name = key
    B.model.Parent = folder
    v.B = B
    v.x, v.z, v.y = x, z, y
    v.origin = origin
    v.rotY = rot
    v.riseTotal = v.r
    v.ty = v.ty or 0
    v.dirtyNight = true
  end

  -- 脚手架收掉
  local function dropScaffold(v)
    local B = v.B
    if not (B and B.scaf) then return end
    B.scaf = nil
    local keep = {}
    for _, e in ipairs(B.parts) do
      if e.grp == "scaf" then e.p:Destroy() else keep[#keep + 1] = e end
    end
    B.parts = keep
    -- 完工：脚下扬一圈土
    if C.boomAt and v.key ~= "wall" then C.boomAt(v.origin.Position + V(0, 0.4, 0), "gun", 3 + v.w) end
  end

  -- 建造卡、选中面板的 3D 小图：在原点拼一座
  function C.bldPreview(key, camp)
    local def = D.B[key]
    if not def then return nil end
    camp = camp or C.camp or "west"
    local B = Art.newB(CF(), Art.PAL[camp] or Art.PAL.west, nationColor(C.you), 7, camp)
    local ok, err = pcall(Art.build, B, key, def.w, def.d)
    if not ok then C.showError("建筑小图 " .. key .. "：" .. tostring(err)) end
    for _, l in ipairs(B.lights) do l.light:Destroy() end
    for _, o in ipairs(B.model:GetDescendants()) do
      if o:IsA("ParticleEmitter") or o:IsA("Fire") or o:IsA("Light") or o:IsA("Smoke") then o:Destroy() end
    end
    return B.model
  end

  local function setPose(v, yOff)
    local B = v.B
    if not B then return end
    local o = v.origin * CF(0, yOff, 0)
    local pl, cl = {}, {}
    local tb = B.turPiv and (o * B.turPiv * CFrame.Angles(0, (v.tyCur or 0) - (v.rotY or 0), 0) * B.turPiv:Inverse()) or o
    local ha = v.hatchA or 0
    for _, e in ipairs(B.parts) do
      if e.p.Parent then
        pl[#pl + 1] = e.p
        local g = e.grp
        if g == "tur" then cl[#cl + 1] = tb * e.off
        elseif g == "spin" and B.spinPiv then cl[#cl + 1] = o * B.spinPiv * CFrame.Angles(0, v.spinA or 0, 0) * B.spinPiv:Inverse() * e.off
        elseif g == "nod" and B.spinPiv then cl[#cl + 1] = o * B.spinPiv * CFrame.Angles(v.spinA or 0, 0, 0) * B.spinPiv:Inverse() * e.off
        elseif g == "hatch" and B.hatchPiv then
          -- 井盖：两扇各绕自己外侧的边掀起来
          local sgn = (e.off.Position.X < B.hatchPiv.Position.X) and -1 or 1
          local hinge = B.hatchPiv * CF(e.off.Position.X - B.hatchPiv.Position.X + sgn * e.p.Size.X / 2, 0, 0)
          cl[#cl + 1] = o * hinge * CFrame.Angles(0, 0, -sgn * ha) * hinge:Inverse() * e.off
        elseif g == "scaf" then cl[#cl + 1] = v.origin * e.off   -- 脚手架不跟着升
        else cl[#cl + 1] = o * e.off end
      end
    end
    if #pl > 0 then workspace:BulkMoveTo(pl, cl, Enum.BulkMoveMode.FireCFrameChanged) end
  end

  -- 夜里的窗户、灯
  local function applyNight(v)
    local B = v.B
    if not B then return end
    local n = C.night or 0
    local lit = B.lit or 0.75
    local glass = B.pal and B.pal.glass or RGB(52, 64, 70)
    for i, p in ipairs(B.wins) do
      if p.Size.Y >= 0.4 then   -- 小的是边灯（一直亮），大的是窗
        if n > 0.25 and hash2(v.id or 0, i, 55) < lit then
          p.Material = MAT.Neon
          p.Color = WIN_ON[(i % #WIN_ON) + 1]:Lerp(RGB(60, 40, 20), 0.35)
        else
          p.Material = MAT.Glass
          p.Color = glass
        end
      end
    end
    for _, l in ipairs(B.lights) do l.light.Brightness = l.bright * n end
  end
  C.on("night", function()
    for _, v in pairs(views) do applyNight(v) end
  end)

  -- 冒烟、着火
  local function damageFx(v)
    local B = v.B
    if not B then return end
    local want = (v.hp < 0.25) and 2 or ((v.hp < 0.55) and 1 or 0)
    if v.dmgLv == want then return end
    v.dmgLv = want
    if v.smokePart then v.smokePart:Destroy() v.smokePart = nil end
    if want == 0 or v.key == "civ" then return end
    local p = Instance.new("Part")
    p.Size = V(0.2, 0.2, 0.2)
    p.Transparency = 1
    p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
    p.CFrame = v.origin * CF(B.smokeAt)
    p.Parent = B.model
    local pe = Instance.new("ParticleEmitter")
    pe.Texture = "rbxasset://textures/particles/explosion01_smoke_main.dds"
    pe.Rate = (want == 2) and 9 or 4
    pe.Lifetime = NumberRange.new(3, 5)
    pe.Speed = NumberRange.new(2, 4)
    pe.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.2), NumberSequenceKeypoint.new(1, 5.5) })
    pe.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.4), NumberSequenceKeypoint.new(1, 1) })
    pe.Color = ColorSequence.new(RGB(46, 44, 42))
    pe.Acceleration = V(1.2, 1.2, 0)
    pe.Parent = p
    if want == 2 then
      local f = Instance.new("Fire")
      f.Size, f.Heat = 3, 4
      f.Color, f.SecondaryColor = RGB(255, 140, 50), RGB(200, 60, 20)
      f.Parent = p
    end
    v.smokePart = p
  end

  -- 塌：零件往下沉、歪、变黑，炸几下；留一堆瓦砾
  local function collapse(v)
    local B = v.B
    if not B then return end
    v.dead = true
    local TS = game:GetService("TweenService")
    for i, e in ipairs(B.parts) do
      local p = e.p
      if p.Parent then
        local tilt = CFrame.Angles((hash2(i, 1, 41) - 0.5) * 0.9, 0, (hash2(i, 2, 42) - 0.5) * 0.9)
        local sink = max(1, (B.top or 6) * (0.6 + hash2(i, 3, 43) * 0.5))
        pcall(function()
          TS:Create(p, TweenInfo.new(1.6 + hash2(i, 4, 44), Enum.EasingStyle.Quad, Enum.EasingDirection.In),
            { CFrame = p.CFrame * CF(0, -sink, 0) * tilt, Color = p.Color:Lerp(RGB(26, 24, 22), 0.7) }):Play()
        end)
      end
    end
    if C.boomAt then
      local w = v.w * CELL
      for k = 1, min(5, 1 + v.w) do
        task.delay((k - 1) * 0.22, function()
          C.boomAt(v.origin * V((hash2(k, v.id, 45) - 0.5) * w * 0.7, 2, (hash2(v.id, k, 46) - 0.5) * w * 0.7), (k == 1) and "bomb" or "shell", (k == 1) and 24 or 12)
        end)
      end
    end
    local m = B.model
    task.delay(25, function() if m then m:Destroy() end end)
    -- 瓦砾
    task.delay(1.4, function()
      if not m.Parent then return end
      for k = 1, 6 + v.w * 2 do
        local p = Instance.new("Part")
        local s = 0.8 + hash2(k, v.id, 47) * 2
        p.Size = V(s * 1.4, s * 0.6, s)
        p.Color = RGB(70, 66, 60):Lerp(RGB(30, 28, 26), hash2(v.id, k, 48))
        p.Material = MAT.Slate
        p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch = true, false, false, false
        local w = v.w * CELL
        p.CFrame = v.origin * CF((hash2(k, v.id, 49) - 0.5) * w * 0.8, s * 0.2, (hash2(v.id, k, 50) - 0.5) * w * 0.8) * CFrame.Angles(hash2(k, 1, 51), hash2(k, 2, 52) * 6, hash2(k, 3, 53))
        p.Parent = m
      end
    end)
  end

  ---------------------------------------------------------------- 服务器来的建筑

  local function apply(rec)
    local v = views[rec.id]
    local key = D.B_LIST[rec.b]
    if not key then return end
    if v and (v.key ~= key or v.i ~= rec.i or v.j ~= rec.j) then
      if v.B then v.B.model:Destroy() end
      views[rec.id] = nil
      v = nil
    end
    local new = (v == nil)
    if new then
      v = { id = rec.id, key = key, def = D.B[key], i = rec.i, j = rec.j, w = rec.w, d = rec.d, civ = rec.civ, fl = rec.fl, rot = rec.rot }
      views[rec.id] = v
    end
    local oldOwner = v.owner
    v.owner = rec.n
    v.hp = rec.hp or 1
    v.r = rec.r
    v.repairing = rec.rp
    v.primary = rec.pr
    v.rallyX, v.rallyZ = rec.rx, rec.rz
    if rec.ty then v.tyTarget = rec.ty end
    if new and C.map then
      build(v)
      if v.r and v.r > 0 then v.riseTotal = max(v.r, 0.5) end
      applyNight(v)
      C.emit("bldNew", v)
    elseif oldOwner ~= v.owner and v.B then
      -- 换了主人（油井被占）：旗换色
      if v.B.flag then v.B.flag.Color = nationColor(v.owner) end
      C.emit("bldOwner", v)
    end
    damageFx(v)
  end
  function C.onBld(m)
    if type(m) ~= "table" then return end
    if C.scene ~= "match" then return end   -- 在首都：沙盘上的建筑不画（点了观战会从头再发一遍）
    if m.full then
      for id, v in pairs(views) do
        if v.B then v.B.model:Destroy() end
        views[id] = nil
      end
    end
    for _, rec in ipairs(m.list or {}) do apply(rec) end
    for _, id in ipairs(m.gone or {}) do
      local v = views[id]
      if v then
        views[id] = nil
        C.sel[-id] = nil
        if v.outline then v.outline:Destroy() end
        if v.quiet then
          if v.B then v.B.model:Destroy() end
        else
          collapse(v)
        end
        C.emit("bldGone", v)
      end
    end
  end
  -- 卖掉的（安静收走，不塌）
  C.on("fx", function(list)
    for _, e in ipairs(list) do
      if e.k == "sold" then
        local v = views[e.id]
        if v then v.quiet = true end
      elseif e.k == "bdie" and e.q == 1 then
        local v = views[e.id]
        if v then v.quiet = true end
      elseif e.k == "support" and e.w == "missile" then
        -- 打战术导弹的那一国：编号最小的那座发射井开盖（服务器也从第一座打）
        local best
        for _, v in pairs(views) do
          if v.key == "silo" and v.owner == e.n and not v.dead and (best == nil or v.id < best.id) then best = v end
        end
        if best then best.hatchUntil = os.clock() + 7 end
      end
    end
  end)

  -- 选中的框
  function C.setBldOutline(v, on)
    if on then
      if v.outline then return end
      local m = Instance.new("Model")
      local w, d = v.w * CELL, v.d * CELL
      local col = relColor(v.owner)
      for _, s in ipairs({ { V(w, 0.12, 0.25), V(0, 0, d / 2) }, { V(w, 0.12, 0.25), V(0, 0, -d / 2) }, { V(0.25, 0.12, d), V(w / 2, 0, 0) }, { V(0.25, 0.12, d), V(-w / 2, 0, 0) } }) do
        local p = Instance.new("Part")
        p.Size = s[1]
        p.Color = col
        p.Material = MAT.SmoothPlastic
        p.Transparency = 0.2
        p.Anchored, p.CanCollide, p.CanQuery, p.CanTouch, p.CastShadow = true, false, false, false, false
        p.CFrame = CF(v.x, v.y + 0.45, v.z) * CF(s[2])
        p.Parent = m
      end
      m.Parent = folder
      v.outline = m
    elseif v.outline then
      v.outline:Destroy()
      v.outline = nil
    end
  end

  ---------------------------------------------------------------- 每帧

  C.step("blds", 35, function(dt)
    if not C.map then return end
    local t = os.clock()
    for _, v in pairs(views) do
      local B = v.B
      if B and not v.dead then
        local need = false
        local yOff = 0
        -- 升起来（在脚手架里）
        if v.r and v.r > 0 and v.riseTotal then
          v.r = max(0, v.r - dt)
          yOff = -(B.top or 6) * (v.r / v.riseTotal)
          need = true
          v.wasRising = true
        elseif v.wasRising then
          v.wasRising = false
          need = true
          dropScaffold(v)
        elseif B.scaf and not (v.r and v.r > 0) then
          dropScaffold(v)
        end
        -- 导弹井：发射前后井盖掀开
        if B.hatchPiv then
          local want = (v.hatchUntil and t < v.hatchUntil) and 1.95 or 0
          local cur = v.hatchA or 0
          if abs(want - cur) > 0.001 then
            v.hatchA = cur + math.clamp(want - cur, -dt * 1.3, dt * 1.3)
            need = true
          end
        end
        -- 炮塔跟着目标转（服务器给的世界朝向）
        if B.turPiv and v.tyTarget then
          local cur = v.tyCur or v.tyTarget
          local dd = (v.tyTarget - cur + pi) % (2 * pi) - pi
          if abs(dd) > 0.002 or v.tyCur == nil then
            v.tyCur = cur + dd * min(1, dt * 8)
            need = true
          end
        end
        if B.spinPiv and not (v.r and v.r > 0) then
          if v.key == "radar" then v.spinA = (v.spinA or 0) + dt * 1.6
          elseif v.key == "uplink" then v.spinA = sin(t * 0.12 + v.id) * 1.4   -- 大锅慢慢跟着卫星转
          elseif v.key == "oil" then v.spinA = (v.owner ~= 0) and sin(t * 1.8 + v.id) * 0.28 or 0
          elseif v.key == "ew" then v.spinA = (v.spinA or 0) + dt * 0.9 end   -- 电子战中心的干扰天线慢慢转
          need = true
        end
        if need then setPose(v, yOff) end
      end
    end
  end)
  local function clearAll()
    for id, v in pairs(views) do
      if v.B then v.B.model:Destroy() end
      if v.outline then v.outline:Destroy() end
      views[id] = nil
    end
  end
  C.on("matchStart", clearAll)
  C.on("scene", function(s)
    if s ~= "match" then clearAll() end
  end)
  -- 地形写好以后才建（模型要贴着地面）：早到的先记着，地图有了再建
  C.on("worldReady", function()
    for _, v in pairs(views) do
      if not v.B then
        build(v)
        applyNight(v)
        damageFx(v)
      end
    end
  end)
end

return Blds

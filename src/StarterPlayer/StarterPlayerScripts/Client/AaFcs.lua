--!native
--!optimize 2
-- Roblox全面大战场（客户端）——防空火控显示（用户 11-22：「高射炮加一个电子屏标记点位然后打」）
--   开防空车（Drive.lua：Cat = aa 的车、用炮的）、操作高炮工事（Gunner.lua：aaa）时每帧调 G.aaFcs(o)：
--   ① 雷达发现的每个目标：方框四角（离得越近框越大）、底下写型号和距离；屏幕外的在屏幕边上画个箭头指过去
--   ② 指定目标（锁定的、R 选中的，都没有就是准星附近 25° 里最近的）：框变琥珀色，算出提前量点（炮弹飞过去的时间里目标飞到哪、
--      炮弹往下掉多少都算上），画一个圈、从目标连一根线过去，写着弹丸飞行时间；准星压在圈上（2° 以内）圈变绿——这时开火就是按提前量打
--   ③ Q 雷达锁定 / 解锁：锁住以后炮塔自己跟着提前量点转（准星不用跟），框变红、写「锁定」
--   返回 { aimPt = 炮该指的点（锁定、或者准星压在圈上时；已经含弹道下坠，Drive 那边别再加）, locked, onTarget }
--
--   12-02（用户「雷达开机要有一个扫描图 圆形的雷达图 不同雷达的能力要有不一样的区别 去查战雷的资料」「防空车拦截机制还原战雷 拦截导弹这些」
--     「包括敌导弹要有标识」）——照战雷 wiki「SPAA radars and sensors」重做雷达：
--   · 雷达屏（左边一块圆屏，战雷的 PPI）：正北朝上，车在中间；四道距离环（量程 ÷ 4 一道）、每 30° 一道淡线；扫描线按这部雷达转一圈的时间
--     （GroundRadars per：猎豹 1 秒、铠甲 2 秒）转，**扫过去才发现 / 更新**——亮点停在扫到时的位置，一圈里慢慢变暗；扇区雷达（爱国者）
--     在车头左右来回扫；炮塔指向一根琥珀线；跟踪区（炮塔左右各 arc 度、跟踪距离以内）是一片暗扇面；P 换量程（全量程 / ½ / ¼）
--   · 目标：敌机红点（快的画成顺着飞的方向的一道）、敌方导弹 / 炸弹 / 火箭弹橙色小菱形（GroundRadars mun：雷达看得见弹药，截面小、
--     发现 / 锁定距离 × MUN_K）、有敌我识别的雷达把友机画成蓝点、下面一道横线（不能选、不能锁）；选中的两边两道竖线，锁定的套实心方框
--   · 发现：搜索雷达的作用距离、最近距离、俯仰覆盖（「360 × 15」：再高的扫不到）、视线（山挡着）、贴地（< 100 米）又径向速度低于速度门的滤掉
--   · R 选目标：在跟踪区里的雷达目标里轮着选；Q 锁定：锁选中的，没选就锁准星附近 4° 里第一个跟得住的（战雷：炮手视角按锁定键扫准星那里）——
--     锁得住要：跟踪距离里、离得够远（tmin）、在跟踪区里、视线没挡、不是贴地慢速；雷达关着有光电 / 红外跟踪的（eo）照样锁（不发射、敌方不告警）
--   · 锁着：跟踪点有误差——离跟踪距离上限越近锁定框越抖（战雷「lock-on scope shakes」）；目标贴地 100 米以下多路径把跟踪往地下拽
--     （提前量跟着偏低，太低了几秒就丢）；跟踪雷达分辨不开挨得很近的两个目标，会跳到另一个上（友机也会）；跟不住了先按记忆外推两秒
--     （方框漂着、闪），还是跟不住就丢锁；目标被打掉马上解锁
local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local RS = game:GetService("ReplicatedStorage")

local AaFcs = {}

function AaFcs.init(G)
  local me = Players.LocalPlayer
  local RGB = Color3.fromRGB
  local V = Vector3.new
  local UD2 = UDim2.new
  local TAU = math.pi * 2
  local function T(k, ...) return G.T and G.T(k, ...) or k end
  local function L(cn, en) return G.L(cn, en) end   -- 多语言（11-28）
  local AD = nil
  pcall(function() AD = require(RS:WaitForChild("AirDefs", 5)) end)
  -- 地面防空车的雷达（用户 11-28 夜「然后 部分地面载具开雷达要会暴露自身位置」「然后地面载具也要有雷达探测能力和雷达图标哈」）：
  --   开着（0 开关；开着在发射，敌方飞行员的告警器看得到你）才发现得了；关着雷达：不标框、不算提前量，有光电跟踪的还能锁。
  --   没有雷达表的（高炮工事 Gunner.lua、没登记的车）照旧：射程里的都标、一直更新
  local GR = require(RS:WaitForChild("GroundRadars"))
  local LOW = GR.LOW * GR.M   -- 贴地多少格以下算在地杂波里

  local HOST, AMBER, LOCKC, GOOD, INK = RGB(255, 84, 70), RGB(255, 196, 60), RGB(255, 60, 60), RGB(110, 255, 140), RGB(230, 236, 232)
  local MUNC, FRIEND = RGB(255, 140, 40), RGB(120, 190, 255)
  local SCOPE, SCOPE_D = RGB(80, 200, 110), RGB(60, 150, 80)
  local FONT, FONTB = Enum.Font.RobotoMono, Enum.Font.BuilderSansMedium

  local gui = Instance.new("ScreenGui")
  gui.Name = "AaFcs"
  gui.ResetOnSpawn = false
  gui.IgnoreGuiInset = true
  gui.DisplayOrder = 4
  gui.Enabled = false
  gui.Parent = me:WaitForChild("PlayerGui")

  local function frame(parent, size, pos, col, tr, anchor)
    local f = Instance.new("Frame")
    f.Size, f.Position = size, pos or UD2()
    f.AnchorPoint = anchor or Vector2.new(0, 0)
    f.BackgroundColor3, f.BackgroundTransparency, f.BorderSizePixel = col or INK, tr or 0, 0
    f.Parent = parent
    return f
  end
  local function label(parent, size, pos, ts, col, anchor, font)
    local l = Instance.new("TextLabel")
    l.Size, l.Position = size, pos or UD2()
    l.AnchorPoint = anchor or Vector2.new(0, 0)
    l.BackgroundTransparency = 1
    l.TextSize, l.TextColor3, l.Font = ts or 12, col or INK, font or FONT
    l.TextStrokeTransparency, l.TextStrokeColor3 = 0.5, RGB(0, 0, 0)
    l.Text = ""
    l.Parent = parent
    return l
  end
  local function round(f)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0.5, 0)
    c.Parent = f
    return f
  end
  local function stroke(f, col, th)
    local s = Instance.new("UIStroke")
    s.Color, s.Thickness = col, th or 1.5
    s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    s.Parent = f
    return s
  end
  local function angDiff(a, b)   -- a − b 落到 −π～π
    return (a - b + math.pi) % TAU - math.pi
  end
  local function bearingOf(q) return math.atan2(q.X, -q.Z) end   -- 方位（弧度）：0 正北（−Z）、顺时针为正（东 +X）

  local lockId, lastT, active   -- 锁定的那个、上一次调用的时间、开着没有（下面雷达开关、Q 锁定都看）
  ---------------------------------------------------------------- 目标框（四角）、屏幕边的箭头
  local boxes = {}
  local function box(i)
    local b = boxes[i]
    if b then return b end
    b = { f = frame(gui, UD2(0, 40, 0, 40), nil, INK, 1, Vector2.new(0.5, 0.5)), c = {} }
    for _, k in ipairs({ { 0, 0 }, { 1, 0 }, { 0, 1 }, { 1, 1 } }) do
      table.insert(b.c, frame(b.f, UD2(0.3, 0, 0, 2), UD2(k[1], 0, k[2], 0), HOST, 0, Vector2.new(k[1], k[2])))
      table.insert(b.c, frame(b.f, UD2(0, 2, 0.3, 0), UD2(k[1], 0, k[2], 0), HOST, 0, Vector2.new(k[1], k[2])))
    end
    -- 敌方弹药（导弹 / 炸弹）：框中间一个小菱形（战雷来袭导弹的标识）
    b.dm = frame(b.f, UD2(0, 9, 0, 9), UD2(0.5, 0, 0.5, 0), MUNC, 0, Vector2.new(0.5, 0.5))
    b.dm.Rotation = 45
    b.dm.Visible = false
    b.t = label(b.f, UD2(0, 200, 0, 14), UD2(0.5, 0, 1, 4), 12, HOST, Vector2.new(0.5, 0))
    b.tag = label(b.f, UD2(0, 80, 0, 14), UD2(0.5, 0, 0, -4), 12, LOCKC, Vector2.new(0.5, 1), FONTB)
    boxes[i] = b
    return b
  end
  local function boxColor(b, col)
    if b.col == col then return end
    b.col = col
    for _, f in ipairs(b.c) do f.BackgroundColor3 = col end
    b.t.TextColor3 = col
  end
  local arrows = {}
  local function arrow(i)
    local a = arrows[i]
    if a then return a end
    a = label(gui, UD2(0, 22, 0, 22), nil, 20, HOST, Vector2.new(0.5, 0.5), FONTB)
    a.Text = "▲"
    arrows[i] = a
    return a
  end

  ---------------------------------------------------------------- 提前量：圈、连线、飞行时间
  local lead = round(frame(gui, UD2(0, 20, 0, 20), nil, INK, 1, Vector2.new(0.5, 0.5)))
  local leadS = stroke(lead, AMBER, 2)
  local leadDot = round(frame(lead, UD2(0, 4, 0, 4), UD2(0.5, 0, 0.5, 0), AMBER, 0, Vector2.new(0.5, 0.5)))
  local leadLine = frame(gui, UD2(0, 10, 0, 1), nil, AMBER, 0.35, Vector2.new(0.5, 0.5))
  local leadT = label(gui, UD2(0, 120, 0, 14), nil, 12, AMBER, Vector2.new(0, 0.5))
  local status = label(gui, UD2(0, 520, 0, 16), UD2(0.5, 0, 0.5, 78), 13, INK, Vector2.new(0.5, 0), FONTB)
  status.Name = "AaStatus"

  ---------------------------------------------------------------- 雷达屏（战雷的 PPI：圆形、正北朝上）
  local PR = 104
  local ppi = round(frame(gui, UD2(0, PR * 2, 0, PR * 2), UD2(0, 18, 0.5, -PR - 6), RGB(4, 14, 8), 0.18))
  ppi.Name = "AaRadar"
  stroke(ppi, SCOPE, 1.5)
  for i = 1, 3 do   -- 四道距离环（外沿是第四道）
    local r = PR * i / 4
    local c = round(frame(ppi, UD2(0, r * 2, 0, r * 2), UD2(0.5, 0, 0.5, 0), INK, 1, Vector2.new(0.5, 0.5)))
    stroke(c, SCOPE_D, 1)
  end
  local function ray(col, tr, th, len)   -- 从圆心出去的一道（Rotation 就是方位°：0 朝上 = 正北）
    local f = frame(ppi, UD2(0, th or 1, 0, len or PR), UD2(0.5, 0, 0.5, 0), col, tr or 0, Vector2.new(0.5, 1))
    return f
  end
  for k = 0, 11 do
    local f = ray(SCOPE_D, 0.72, 1, PR - 2)
    f.Rotation = k * 30
  end
  local nTag = label(ppi, UD2(0, 16, 0, 14), UD2(0.5, 0, 0, -16), 12, SCOPE, Vector2.new(0.5, 0), FONTB)
  nTag.Text = "N"
  -- 跟踪区：一片暗扇面（一道道细线拼的）+ 两条边
  local FAN_N = 40
  local fan = {}
  for i = 1, FAN_N do
    local f = ray(RGB(30, 90, 45), 0.82, 3, PR)
    f.Visible = false
    fan[i] = f
  end
  local fanL, fanR = ray(SCOPE, 0.35, 1, PR), ray(SCOPE, 0.35, 1, PR)
  -- 扫描线（后面拖三道淡的）
  local sweepTrail = {}
  for i = 1, 3 do sweepTrail[i] = ray(RGB(120, 255, 150), 0.55 + i * 0.12, 2, PR - 3) end
  local sweep = ray(RGB(140, 255, 170), 0.1, 2, PR - 3)
  sweep.Name = "AaSweep"
  local gunLine = ray(AMBER, 0.1, 2, PR * 0.85)
  gunLine.Name = "AaGun"
  local hullTick = frame(ppi, UD2(0, 6, 0, 6), nil, INK, 0.2, Vector2.new(0.5, 0.5))
  round(frame(ppi, UD2(0, 6, 0, 6), UD2(0.5, 0, 0.5, 0), RGB(120, 200, 255), 0, Vector2.new(0.5, 0.5)))
  local ppiMode = label(ppi, UD2(0, 120, 0, 14), UD2(0, 2, 0, 2), 11, SCOPE, nil, FONTB)
  ppiMode.TextXAlignment = Enum.TextXAlignment.Left
  local ppiScale = label(ppi, UD2(0, 80, 0, 14), UD2(1, -2, 0, 2), 11, SCOPE, Vector2.new(1, 0), FONTB)
  ppiScale.TextXAlignment = Enum.TextXAlignment.Right
  local ppiT = label(ppi, UD2(0, 260, 0, 14), UD2(0, 0, 1, 4), 11, RGB(120, 255, 150), nil)
  ppiT.TextXAlignment = Enum.TextXAlignment.Left
  local ppiKeys = label(ppi, UD2(0, 300, 0, 14), UD2(0, 0, 1, 18), 11, RGB(150, 170, 160), nil)
  ppiKeys.TextXAlignment = Enum.TextXAlignment.Left
  local dots, dotCorner, iffs = {}, {}, {}
  local function dot(i)
    local d = dots[i]
    if d then return d end
    d = frame(ppi, UD2(0, 6, 0, 6), nil, HOST, 0, Vector2.new(0.5, 0.5))
    d.Name = "AaBlip"
    local c = Instance.new("UICorner")   -- 圆点的圆角单独记着（弹药画菱形、快的画一道时拿掉）：Roblox 的实例上不能挂自己的字段
    c.CornerRadius = UDim.new(0.5, 0)
    c.Parent = d
    dots[i], dotCorner[i] = d, c
    return d
  end
  local function iffMark(i)
    local d = iffs[i]
    if d then return d end
    d = frame(ppi, UD2(0, 9, 0, 1), nil, FRIEND, 0, Vector2.new(0.5, 0.5))
    iffs[i] = d
    return d
  end
  local selL = frame(ppi, UD2(0, 2, 0, 12), nil, AMBER, 0, Vector2.new(0.5, 0.5))
  local selR = frame(ppi, UD2(0, 2, 0, 12), nil, AMBER, 0, Vector2.new(0.5, 0.5))
  local lockSq = frame(ppi, UD2(0, 14, 0, 14), nil, INK, 1, Vector2.new(0.5, 0.5))
  lockSq.Name = "AaLockSq"
  stroke(lockSq, LOCKC, 2)

  ---------------------------------------------------------------- 雷达图标：开 / 关、搜索 / 跟踪（雷达屏上面一行）
  local radIcon = label(gui, UD2(0, PR * 2 + 120, 0, 16), UD2(0, 18, 0.5, -PR - 28), 13, RGB(120, 255, 150), nil, FONTB)
  radIcon.Name = "AaRadarIcon"
  radIcon.TextXAlignment = Enum.TextXAlignment.Left
  local radOff = label(ppi, UD2(1, -10, 0, 34), UD2(0.5, 0, 0.5, 0), 12, RGB(150, 160, 155), Vector2.new(0.5, 0.5), FONTB)
  radOff.Name = "AaRadarOff"
  radOff.TextWrapped = true
  local rad = { vid = nil, em = nil, want = nil, wantT = 0, los = {}, blip = {}, sweepB = 0, secPh = 0, scale = 1,
    selId = nil, mem = nil, jumpAcc = 0, lowT = 0, lastP = nil, lastV = nil, pingT = 0, why = nil }
  local function radarOf(o) return o.vid and GR.of(o.vid) or nil end
  local function radarOn(o)
    if rad.want ~= nil and os.clock() - rad.wantT < 1.5 then return rad.want end   -- 刚按了开关、服务器的属性还没回来
    return GR.on(o.em)
  end
  local losP = RaycastParams.new()
  losP.FilterType = Enum.RaycastFilterType.Include
  losP.FilterDescendantsInstances = { workspace.Terrain }
  -- 视线（山、地形挡着看不到）：一个目标 0.2 秒算一次
  local function losOk(id, a, b)
    local c = rad.los[id]
    local t = os.clock()
    if c and t - c.t < 0.2 then return c.ok end
    local dv = b - a
    local hit = workspace:Raycast(a + V(0, 2, 0), dv, losP)
    local ok = (hit == nil) or ((hit.Position - a).Magnitude > dv.Magnitude - 30)
    rad.los[id] = { t = t, ok = ok }
    return ok
  end
  local function recent() return active and os.clock() - lastT <= 0.3 end
  G.aaFcsActive = function() return recent() end   -- Drive.lua：火控开着时 R / Q 不再是激光测距 / 换弹种
  -- 雷达开关：0（用户 11-29「不要用到alt建」：原来 Alt+R；同飞机的雷达开关，开车时 0 没别的用处）
  UIS.InputBegan:Connect(function(io, gp)
    if gp or io.KeyCode ~= Enum.KeyCode.Zero then return end
    if not recent() or not rad.vid or not GR.of(rad.vid) then return end
    local v = not radarOn({ em = rad.em })
    rad.want, rad.wantT = v, os.clock()
    if G.R and G.R.Act then pcall(function() G.R.Act:FireServer("gRadar", v) end) end
    if G.sfx then pcall(G.sfx, "uiClick") end
  end)
  G.aaRadarSet = function(v)   -- 测试用（同按 0）
    rad.want, rad.wantT = v, os.clock()
    if G.R and G.R.Act then pcall(function() G.R.Act:FireServer("gRadar", v) end) end
  end

  ---------------------------------------------------------------- 目标：飞机（每架按位置差估速度）、敌方弹药
  local track = {}
  lockId, lastT, active = nil, 0, false
  local cur = nil   -- 这一帧的指定目标
  local list = {}   -- 这一帧的全部目标
  local MUN_NAME = { missile = { "导弹", "MISSILE" }, bomb = { "炸弹", "BOMB" }, rocket = { "火箭弹", "ROCKET" } }
  local function collect(side)
    local out = {}
    local now = os.clock()
    local ents = workspace:FindFirstChild("Ents")
    if ents then
      for _, m in ipairs(ents:GetChildren()) do
        if m:GetAttribute("Kind") == "air" and (m:GetAttribute("Hp") or 1) > 0 then
          local r = m:FindFirstChild("Root")
          if r then
            local id = m:GetAttribute("EntId") or m.Name
            local p = r.Position
            local tr = track[id]
            if not tr then
              tr = {}
              track[id] = tr
            end
            -- 速度：只在服务器真挪了它时按两次挪之间的时间算、按时间平滑（View.lua G.velTrack；原来每帧差分 × 0.3，锁定圈一跳一跳）
            if G.velTrack then G.velTrack(tr, p, now, 1500)
            else tr.p, tr.t, tr.v = p, now, tr.v or V() end
            tr.seen = now
            table.insert(out, { id = id, m = m, p = p, v = tr.v or V(), model = m:GetAttribute("Model"), friend = m:GetAttribute("Team") == side })
          end
        end
      end
    end
    -- 敌方的导弹、炸弹、火箭弹（Fx.lua 画着的弹：开炮时服务器带了是哪一队的 tm）
    for sid, s in pairs(G.flyingShots or {}) do
      if MUN_NAME[s.kind] and s.tm ~= nil and s.tm ~= side and s.p then
        table.insert(out, { id = "s" .. tostring(sid), p = s.p, v = s.v or V(), mun = s.kind, w = s.w, friend = false })
      end
    end
    for id, tr in pairs(track) do if now - (tr.seen or 0) > 2 then track[id] = nil end end
    return out
  end
  -- 炮弹从 o 以速度 s 打出去、重力 g（向下）：打中速度 v 的目标该瞄哪（含下坠的抬高），飞行时间
  local function intercept(o, p, v, s, g)
    local t = (p - o).Magnitude / s
    for _ = 1, 4 do t = ((p + v * t) - o).Magnitude / s end
    local hit = p + v * t
    return hit, hit + V(0, 0.5 * g * t * t, 0), t
  end
  local function typeName(t)
    if t.mun then
      local nm = MUN_NAME[t.mun]
      local wn = t.w and T("aw." .. t.w)
      if not wn or wn == "aw." .. tostring(t.w) then wn = t.w and string.upper(t.w) or "" end
      return L(nm[1], nm[2]) .. " " .. wn
    end
    local model = t.model
    local d = AD and AD.get and model and AD.get(model)
    local nm = model and T("veh." .. model) or nil
    if not nm or nm == "veh." .. tostring(model) then nm = (d and d.kind == "heli") and L("直升机", "HELO") or L("飞机", "AIR") end
    return nm
  end
  local function find(id)
    if not id then return nil end
    for _, t in ipairs(list) do if t.id == id then return t end end
    return nil
  end

  ---------------------------------------------------------------- 发现 / 跟踪的条件
  local ctx = { o = nil, rd = nil, rOn = false, turB = 0, hullB = 0 }
  -- 搜索雷达这一扫看不看得见（距离、最近、俯仰覆盖、贴地慢速、视线）
  local function searchOk(t)
    local rd = ctx.rd
    local reach = rd.range * (t.mun and GR.MUN_K or 1)
    if t.dist > reach or t.dist < rd.smin then return false end
    if t.elev > rd.el or t.elev < -10 then return false end
    if rd.sec and math.abs(angDiff(t.bear, ctx.hullB)) > math.rad(rd.sec) then return false end
    if t.agl < LOW and t.vr < rd.vmin then return false end
    return losOk(t.id, ctx.o.origin, t.p)
  end
  -- 跟踪雷达（或光电）锁不锁得住：返回 ok、为什么不行
  local function trackOk(t)
    local rd = ctx.rd
    if not rd then return t.dist <= (ctx.o.range or 2000) * 1.6, "range" end
    local eoOnly = not ctx.rOn
    if eoOnly and not rd.eo then return false, "off" end
    local reach = (eoOnly and rd.eo or rd.track) * (t.mun and GR.MUN_K or 1)
    if t.dist > reach then return false, "range" end
    if t.dist < rd.tmin then return false, "min" end
    if rd.arc < 180 and math.abs(angDiff(t.bear, ctx.turB)) > math.rad(rd.arc) then return false, "arc" end
    if not eoOnly and t.agl < LOW and t.vr < rd.vmin then return false, "clutter" end
    if not losOk(t.id, ctx.o.origin, t.p) then return false, "los" end
    return true
  end
  local WHY = {
    off = { "雷达关着：按 0 打开雷达才能锁定", "Radar is off: press 0 to switch it on before locking" },
    range = { "超出跟踪距离", "Beyond tracking range" },
    min = { "太近了，跟踪雷达锁不住", "Too close for the tracking radar" },
    arc = { "不在跟踪区里（炮塔转过去）", "Outside the tracking zone (turn the turret)" },
    clutter = { "贴地、速度太慢：被地杂波滤掉", "Low and slow: lost in ground clutter" },
    los = { "被地形挡住了", "Blocked by terrain" },
    multipath = { "贴地太低：多路径把跟踪拽进地里", "Too low: multipath dragged the track into the ground" },
    none = { "准星附近没有能锁的目标", "Nothing lockable near the crosshair" },
  }
  local function why(k) local w = WHY[k] or WHY.none return L(w[1], w[2]) end
  -- 能不能选 / 锁这个（友机：有敌我识别的不行）
  local function pickable(t) return not (t.friend and ctx.rd and ctx.rd.iff) end
  -- 在跟踪区里（选目标只在这里面轮）
  local function inZone(t)
    local rd = ctx.rd
    if not rd then return true end
    local reach = (ctx.rOn and rd.track or (rd.eo or 0)) * (t.mun and GR.MUN_K or 1)
    if t.dist > reach then return false end
    return rd.arc >= 180 or math.abs(angDiff(t.bear, ctx.turB)) <= math.rad(rd.arc)
  end
  local function fresh(t)
    if not ctx.rd then return true end   -- 没有雷达表：一直看得到
    local b = rad.blip[t.id]
    return b ~= nil and os.clock() - b.t <= ctx.rd.per * 1.3 + 0.3
  end

  local function lockTarget(t)
    lockId = t.id
    rad.mem, rad.jumpAcc, rad.lowT = nil, 0, 0
    rad.lastP, rad.lastV = t.p, t.v
    if G.sfx then pcall(G.sfx, "uiClick") end
  end
  -- Q：锁定 / 解锁
  local function doLock()
    if lockId then
      lockId, rad.mem = nil, nil
      if G.sfx then pcall(G.sfx, "uiClick") end
      return
    end
    local rd = ctx.rd
    if rd and not ctx.rOn and not rd.eo then
      if G.toast then G.toast(why("off"), "info") end
      return
    end
    -- 选中的（R）优先
    local sel = find(rad.selId)
    if sel and pickable(sel) then
      local ok, w = trackOk(sel)
      if ok then lockTarget(sel) return end
      if G.toast then G.toast(why(w), "info") end
      return
    end
    -- 准星附近 4° 里第一个跟得住的（炮手视角按锁定键：跟踪雷达扫准星那里）
    local look = ctx.look
    local best, bestA, w0 = nil, math.rad(4), nil
    for _, t in ipairs(list) do
      if pickable(t) then
        local a = math.acos(math.clamp((t.p - ctx.o.origin).Unit:Dot(look), -1, 1))
        if a < bestA then
          local ok, w = trackOk(t)
          if ok then best, bestA = t, a else w0 = w0 or w end
        end
      end
    end
    if best then lockTarget(best) return end
    -- 退一步：没对准，但准星 25° 里有指定的目标（老规矩：准星附近最近的那架）
    if cur and pickable(cur) then
      local ok, w = trackOk(cur)
      if ok then lockTarget(cur) return end
      w0 = w0 or w
    end
    if G.toast then G.toast(why(w0 or "none"), "info") end
  end
  -- R：在跟踪区里的雷达目标里轮着选（从炮塔左边往右）
  local function doSelect()
    local cands = {}
    for _, t in ipairs(list) do
      if t.dist and pickable(t) and fresh(t) and inZone(t) then table.insert(cands, t) end
    end
    if #cands == 0 then
      rad.selId = nil
      if G.toast then G.toast(L("跟踪区里没有雷达目标（转炮塔、等扫描线扫过去）", "No radar target in the tracking zone (turn the turret, wait for the sweep)"), "info") end
      return
    end
    table.sort(cands, function(a, b) return angDiff(a.bear, ctx.turB) < angDiff(b.bear, ctx.turB) end)
    local nxt = cands[1]
    for i, t in ipairs(cands) do
      if t.id == rad.selId then nxt = cands[i % #cands + 1] break end
    end
    rad.selId = nxt.id
    if G.sfx then pcall(G.sfx, "uiClick") end
  end
  UIS.InputBegan:Connect(function(io, gp)
    if gp or not recent() then return end
    local k = io.KeyCode
    if k == Enum.KeyCode.Q then doLock()
    elseif k == Enum.KeyCode.R and ctx.rd then doSelect()
    elseif k == Enum.KeyCode.P and ctx.rd then   -- 量程：全量程 → ½ → ¼
      rad.scale = (rad.scale >= 4) and 1 or rad.scale * 2
      if G.sfx then pcall(G.sfx, "uiClick") end
    end
  end)
  G.aaRadarSelect, G.aaRadarLock = doSelect, doLock   -- 测试用（同按 R / Q）
  G.aaRadarDbg = function() return { sweepB = rad.sweepB, blip = rad.blip, list = list } end   -- 测试用
  G.aaRadarTrackOk = function(id)   -- 测试用：这一个现在锁不锁得住、为什么
    local t = find(id)
    if not t then return false, "gone" end
    return trackOk(t)
  end

  function G.aaFcsHide()
    if gui.Enabled then gui.Enabled = false end
    active = false
    lockId, rad.selId, rad.mem = nil, nil, nil
    cur = nil
  end
  G.aaFcsState = function() return { lockId = lockId, target = cur, active = active, selId = rad.selId, mem = rad.mem ~= nil, scale = rad.scale } end   -- 测试用

  -- o = { origin（炮口 / 炮耳轴，世界坐标）, speed（弹速，格 / 秒）, g（弹道重力，格 / 秒²）, range（格）, look（准星方向）, side, hullYaw（车头方位，弧度）, gunYaw（炮指的方位，弧度）, vid, em }
  function G.aaFcs(o)
    local cam = workspace.CurrentCamera
    if not cam then return {} end
    local tnow = os.clock()
    local dt = math.clamp(tnow - (lastT or tnow), 0, 0.25)
    active, lastT = true, tnow
    gui.Enabled = true
    local vp = cam.ViewportSize
    list = collect(o.side)
    local look = o.look or cam.CFrame.LookVector
    -- 雷达：这辆车有没有、开着没有
    local rd = radarOf(o)
    rad.vid, rad.em = o.vid, o.em
    local rOn = rd ~= nil and radarOn(o)
    if rad.want ~= nil and GR.on(o.em) == rad.want then rad.want = nil end
    local hullB, turB = -(o.hullYaw or 0), -(o.gunYaw or o.hullYaw or 0)   -- 车头、炮塔的方位（hullYaw / gunYaw 是 atan2(−x, −z)）
    ctx.o, ctx.rd, ctx.rOn, ctx.turB, ctx.hullB, ctx.look = o, rd, rOn, turB, hullB, look
    local Map = G.Map
    for _, t in ipairs(list) do
      local q = t.p - o.origin
      t.dist = q.Magnitude
      t.bear = bearingOf(q)
      t.elev = (t.dist > 1) and math.deg(math.asin(math.clamp(q.Y / t.dist, -1, 1))) or 0
      t.agl = (Map and Map.height) and (t.p.Y - math.max(Map.height(t.p.X, t.p.Z), 0)) or 999
      t.vr = (t.dist > 1) and math.abs(t.v:Dot(q / t.dist)) or 0
      t.inRange = t.dist < o.range
    end
    -- 扫描线：转一圈 per 秒（扇区雷达在车头左右来回扫）；这一帧扫过的方位里、看得见的目标更新亮点
    local scopeOn = rd ~= nil and rOn and rd.search
    if scopeOn then
      local b0 = rad.sweepB
      local swept
      if rd.sec then
        rad.secPh += dt / rd.per
        local u = rad.secPh % 2
        local f = (u < 1) and u or (2 - u)
        local b1 = hullB + math.rad(rd.sec) * (2 * f - 1)
        local r0, r1 = angDiff(b0, hullB), angDiff(b1, hullB)
        local lo, hi = math.min(r0, r1) - 0.03, math.max(r0, r1) + 0.03
        swept = function(t) local r = angDiff(t.bear, hullB) return r >= lo and r <= hi end
        rad.sweepB = b1
      else
        local db = dt * TAU / rd.per
        swept = function(t) return (t.bear - b0) % TAU <= db end
        rad.sweepB = (b0 + db) % TAU
      end
      local minGap = rd.per * 0.4   -- 一圈只更新一次（扇区雷达来回扫的两头不连着更新两次）
      for _, t in ipairs(list) do
        local b = rad.blip[t.id]
        if swept(t) and not (b and tnow - b.t < minGap) and searchOk(t) then rad.blip[t.id] = { t = tnow, p = t.p, v = t.v } end
      end
    end
    for id, b in pairs(rad.blip) do if tnow - b.t > 8 then rad.blip[id] = nil end end
    for _, t in ipairs(list) do t.det = (rd == nil) or (rOn and fresh(t)) end
    if rad.selId then   -- 选中的过时了 / 出了跟踪区：不选了
      local s = find(rad.selId)
      if not s or not (s.det and inZone(s)) then rad.selId = nil end
    end
    -- 锁着的：跟得住就更新跟踪点（带误差），跟不住先按记忆外推两秒，还是不行就丢；目标没了马上解锁
    local locked, lockP, lockV = nil, nil, nil
    if lockId then
      local t = find(lockId)
      if not t then
        lockId, rad.mem = nil, nil
      else
        local ok, w = trackOk(t)
        if ok and not t.mun and t.agl < LOW * 0.25 then   -- 贴地太低：多路径几秒就把跟踪拽进地里
          rad.lowT += dt
          if rad.lowT > 2.5 then ok, w = false, "multipath" end
        else
          rad.lowT = 0
        end
        if ok then
          rad.mem = nil
          -- 误差：离跟踪距离上限越近越抖；贴地 100 米以下多路径往下拽
          local reach = (rd and (rOn and rd.track or rd.eo) or (o.range * 1.6)) * (t.mun and GR.MUN_K or 1)
          local ph = (string.byte(tostring(t.id), -1) or 7) * 0.37
          local amp = 0.0015 * t.dist * (1 + 4 * (t.dist / math.max(reach, 1)) ^ 4)
          local jit = V(math.sin(tnow * 1.7 + ph), 0.6 * math.sin(tnow * 2.3 + ph * 1.3), math.sin(tnow * 1.9 + ph * 0.7)) * (amp * 0.6)
          local down = 0
          if rd and not t.mun and t.agl < LOW then down = (1 - t.agl / LOW) * t.agl * (0.55 + 0.35 * math.sin(tnow * 2.1 + ph)) end
          lockP, lockV = t.p + jit - V(0, down, 0), t.v
          rad.lastP, rad.lastV = lockP, lockV
          rad.why = (down > 6) and "multipath" or nil
          locked = t
          -- 挨得很近的另一个（方向差 < 1.5°、距离差 < 250 格）：跟踪雷达分辨不开，每秒三成五跳过去（友机也会）
          local near = nil
          for _, t2 in ipairs(list) do
            if t2 ~= t and math.abs(t2.dist - t.dist) < 250 then
              local a = math.acos(math.clamp((t2.p - o.origin).Unit:Dot((t.p - o.origin).Unit), -1, 1))
              if a < math.rad(1.5) then near = t2 break end
            end
          end
          if near then
            rad.jumpAcc += dt
            if rad.jumpAcc >= 1 then
              rad.jumpAcc -= 1
              if math.random() < 0.35 then
                lockId = near.id
                if G.toast then G.toast(near.friend and L("跟踪跳到了友机上！", "Track jumped to a FRIENDLY!") or L("跟踪跳到了另一个目标", "Track jumped to another target"), "info") end
              end
            end
          else
            rad.jumpAcc = 0
          end
        else
          if not rad.mem then rad.mem = { t0 = tnow, p = rad.lastP or t.p, v = rad.lastV or t.v, why = w } end
          if tnow - rad.mem.t0 > 2 then
            if G.toast then G.toast(L("目标丢失：", "Track lost: ") .. why(rad.mem.why), "info") end
            lockId, rad.mem = nil, nil
          else
            local age = tnow - rad.mem.t0
            lockP, lockV = rad.mem.p + rad.mem.v * age, rad.mem.v
            locked = t
          end
        end
      end
    end
    -- 指定目标：锁定的；R 选中的；都没有就挑准星附近 25° 里离得最近的（雷达看得见的敌方目标）
    local best, bestK = nil, math.huge
    for _, t in ipairs(list) do
      if t.inRange and t.det and not t.friend then
        local ang = math.deg(math.acos(math.clamp((t.p - o.origin).Unit:Dot(look), -1, 1)))
        if ang < 25 then
          local k = ang * 30 + t.dist * 0.01
          if k < bestK then best, bestK = t, k end
        end
      end
    end
    local sel = find(rad.selId)
    cur = locked or sel or best
    local curP, curV = cur and cur.p, cur and cur.v
    if locked then curP, curV = lockP, lockV end
    -- 锁着（雷达在发射、目标是飞机）：半秒报一次服务器（转告那架的飞行员：告警器上这辆车变虚线、嘀嘀响）
    if locked and rd and rOn and not locked.mun and not rad.mem and (tnow - rad.pingT) > 0.5 then
      rad.pingT = tnow
      if G.R and G.R.Act then pcall(function() G.R.Act:FireServer("gRadarLock", locked.id) end) end
    end
    local res = { locked = locked ~= nil, mem = rad.mem ~= nil }
    -- 方框、屏幕边箭头（雷达看得见的敌方目标、锁着的那个）
    local nb, na = 0, 0
    for _, t in ipairs(list) do
      local show = (t.det and not t.friend) or t == locked
      if show and t.dist < o.range * 1.6 then
        local pDraw = (t == locked and lockP) or t.p
        local sp, on = cam:WorldToViewportPoint(pDraw)
        if on and sp.Z > 0 then
          nb += 1
          local b = box(nb)
          local px = math.clamp(2400 / math.max(sp.Z, 1) * (70 / cam.FieldOfView), 26, 70)
          if t.mun then px = math.max(px, 30) end
          b.f.Size = UD2(0, px, 0, px)
          b.f.Position = UD2(0, sp.X, 0, sp.Y)
          b.f.Visible = true
          local col = (t == locked) and LOCKC or ((t == cur) and AMBER or (t.mun and MUNC or HOST))
          if not t.inRange then col = RGB(170, 120, 110) end
          boxColor(b, col)
          b.dm.Visible = t.mun ~= nil
          b.t.Text = string.format("%s  %.1f km", typeName(t), t.dist / 2.8 / 1000)
          if t == locked then
            b.tag.Text = rad.mem and L("记忆", "MEM") or L("锁定", "LOCK")
            b.tag.Visible = (tnow % 0.6) < (rad.mem and 0.3 or 0.42)
            b.f.Visible = not rad.mem or (tnow % 0.4) < 0.25   -- 跟不住：方框漂着、闪
          elseif t.mun then
            b.tag.Text = L("来袭", "INBOUND")
            b.tag.TextColor3 = MUNC
            b.tag.Visible = true
          else
            b.tag.Visible = false
          end
          if t == locked then b.tag.TextColor3 = LOCKC end
        elseif t.inRange then
          na += 1
          local a = arrow(na)
          local q = cam.CFrame:PointToObjectSpace(pDraw)
          local ang = math.atan2(q.X, q.Y)   -- 屏幕上往哪边（0 = 上）
          local cx, cy = vp.X / 2, vp.Y / 2
          local r = math.min(vp.X, vp.Y) * 0.42
          a.Position = UD2(0, cx + math.sin(ang) * r, 0, cy - math.cos(ang) * r)
          a.Rotation = math.deg(ang)
          a.TextColor3 = (t == locked) and LOCKC or (t.mun and MUNC or HOST)
          a.Visible = true
        end
      end
    end
    for i = nb + 1, #boxes do boxes[i].f.Visible = false end
    for i = na + 1, #arrows do arrows[i].Visible = false end
    -- 提前量（锁着的按跟踪点：抖、多路径偏低都会带到提前量上）
    lead.Visible, leadLine.Visible, leadT.Visible = false, false, false
    if cur and (cur.inRange or cur == locked) then
      local hit, aim, tof = intercept(o.origin, curP, curV, o.speed, o.g or 0)
      local sp, on = cam:WorldToViewportPoint(hit)
      local onT = false
      do
        local toA = (hit - o.origin).Unit
        local ang = math.deg(math.acos(math.clamp(toA:Dot(look), -1, 1)))
        onT = ang < 2
      end
      if on and sp.Z > 0 then
        lead.Visible = true
        lead.Position = UD2(0, sp.X, 0, sp.Y)
        local col = locked and LOCKC or (onT and GOOD or AMBER)
        leadS.Color, leadDot.BackgroundColor3 = col, col
        local tp, on2 = cam:WorldToViewportPoint(curP)
        if on2 and tp.Z > 0 then
          local dx, dy = sp.X - tp.X, sp.Y - tp.Y
          local len = math.sqrt(dx * dx + dy * dy)
          if len > 14 then
            leadLine.Visible = true
            leadLine.Position = UD2(0, (sp.X + tp.X) / 2, 0, (sp.Y + tp.Y) / 2)
            leadLine.Size = UD2(0, len - 12, 0, 1)
            leadLine.Rotation = math.deg(math.atan2(dy, dx))
            leadLine.BackgroundColor3 = col
          end
        end
        leadT.Visible = true
        leadT.Position = UD2(0, sp.X + 14, 0, sp.Y)
        leadT.Text = string.format("%.1fs", tof)
        leadT.TextColor3 = col
      end
      res.target, res.tof = cur, tof
      res.onTarget = onT
      if locked or onT then res.aimPt = aim end
      local keys = rd and L(" · R 选目标 · P 量程", " · R select · P scale") or ""
      if locked then
        local note = rad.mem and (L(" · 跟不住：", " · losing track: ") .. why(rad.mem.why)) or ((rad.why == "multipath") and L(" · 贴地多路径：跟踪偏低", " · low-level multipath: track low") or "")
        status.Text = string.format(L("%s %s · %.1f 公里 · 炮塔自动跟踪 · 左键开火 · Q 解锁", "%s %s · %.1f km · turret tracking · LMB fire · Q unlock"),
          (rd and not rOn) and L("光电锁定", "EO LOCK") or L("雷达锁定", "RADAR LOCK"), typeName(cur), cur.dist / 2.8 / 1000) .. note
        status.TextColor3 = LOCKC
      elseif onT then
        status.Text = L("准星压在提前量圈上：开火 · Q 雷达锁定", "On the lead circle: fire · Q radar lock") .. keys
        status.TextColor3 = GOOD
      else
        status.Text = L("准星对准提前量圈开火 · Q 雷达锁定", "Put the pipper on the lead circle · Q radar lock") .. keys
        status.TextColor3 = AMBER
      end
    else
      local n, nm = 0, 0
      for _, t in ipairs(list) do if t.inRange and t.det and not t.friend then n += 1 if t.mun then nm += 1 end end end
      if rd and not rOn then
        status.Text = L("雷达关着（不会被敌机告警器发现）· 按 0 打开", "Radar off (enemy RWRs can't see you) · press 0 to switch on")
        status.TextColor3 = RGB(170, 176, 172)
      elseif nm > 0 then
        status.Text = string.format(L("来袭弹药 %d 发！· 准星转过去 · R 选目标 · Q 锁定", "%d INBOUND munition(s)! · swing toward them · R select · Q lock"), nm)
        status.TextColor3 = MUNC
      else
        status.Text = (n > 0) and string.format(L("射程内敌机 %d 架 · 准星转过去", "%d hostile aircraft in range · swing toward them"), n) or L("搜索中：射程内没有敌机", "Searching: no aircraft in range")
        status.TextColor3 = INK
      end
    end
    -- 雷达屏（正北朝上）
    local Rmax = (rd and rd.search and rd.range) or (rd and rd.track) or (o.range * 1.5)
    local R = Rmax / rad.scale
    local function scr(bear, dist)
      local k = math.min(dist / R, 1) * (PR - 6)
      return PR + math.sin(bear) * k, PR - math.cos(bear) * k
    end
    sweep.Visible = scopeOn
    for i, f in ipairs(sweepTrail) do
      f.Visible = scopeOn
      if scopeOn then
        local lag = (rd.sec and 0 or math.rad(4 * i))
        f.Rotation = math.deg(rad.sweepB - lag)
      end
    end
    if scopeOn then sweep.Rotation = math.deg(rad.sweepB) end
    gunLine.Rotation = math.deg(turB)
    do
      local hx, hy = PR + math.sin(hullB) * (PR - 3), PR - math.cos(hullB) * (PR - 3)
      hullTick.Position = UD2(0, hx, 0, hy)
    end
    -- 跟踪区：炮塔左右各 arc 度、跟踪距离以内的暗扇面（≥ 180：一整圈）
    local showFan = rd ~= nil and (rOn or rd.eo ~= nil)
    if showFan then
      local reachT = (rOn and rd.track or rd.eo) / R
      local len = math.min(reachT, 1) * (PR - 2)
      local arc = math.rad(math.min(rd.arc, 180))
      for i, f in ipairs(fan) do
        local a = turB - arc + (i - 0.5) / FAN_N * 2 * arc
        f.Rotation = math.deg(a)
        f.Size = UD2(0, math.max(3, 2 * len * arc / FAN_N + 1), 0, len)
        f.Visible = true
      end
      fanL.Visible, fanR.Visible = rd.arc < 180, rd.arc < 180
      fanL.Rotation, fanR.Rotation = math.deg(turB - arc), math.deg(turB + arc)
      fanL.Size, fanR.Size = UD2(0, 1, 0, len), UD2(0, 1, 0, len)
    else
      for _, f in ipairs(fan) do f.Visible = false end
      fanL.Visible, fanR.Visible = false, false
    end
    radOff.Visible = rd ~= nil and not scopeOn
    radOff.Text = (rd and rOn and not rd.search) and L("只有测距雷达：炮手视角准星压住按 Q 锁", "Ranging radar only: put the crosshair on it, Q to lock")
      or ((rd and rd.eo) and L("雷达关（光电还能锁）", "RADAR OFF (EO can still lock)") or L("雷达关", "RADAR OFF"))
    -- 目标：亮点停在扫到时的位置，一圈里慢慢变暗；锁着的跟着跟踪点走
    local nd, ni = 0, 0
    selL.Visible, selR.Visible, lockSq.Visible = false, false, false
    for _, t in ipairs(list) do
      local b = rd and rad.blip[t.id]
      local p, age
      if t == locked then p, age = lockP, 0
      elseif rd == nil then p, age = t.p, 0
      elseif t.det and b then p, age = b.p, tnow - b.t end
      if p then
        local q = p - o.origin
        local dist = V(q.X, 0, q.Z).Magnitude
        if dist <= R then
          local x, y = scr(bearingOf(q), dist)
          nd += 1
          local d = dot(nd)
          local tr = rd and math.clamp(age / (rd.per * 1.3 + 0.3), 0, 0.75) or 0
          d.Position = UD2(0, x, 0, y)
          d.BackgroundTransparency = tr
          local col = (t == locked) and LOCKC or ((t == cur) and AMBER or (t.friend and FRIEND or (t.mun and MUNC or HOST)))
          d.BackgroundColor3 = col
          local spd = t.v.Magnitude
          local corner = dotCorner[nd]
          if t.mun then   -- 弹药：小菱形
            d.Size, d.Rotation = UD2(0, 6, 0, 6), 45
            corner.Parent = nil
          elseif spd > 150 * 2.8 then   -- 快的：顺着飞的方向一道
            d.Size, d.Rotation = UD2(0, 2, 0, 11), math.deg(bearingOf(t.v))
            corner.Parent = nil
          else
            d.Size, d.Rotation = UD2(0, 6, 0, 6), 0
            corner.Parent = d
          end
          d.Visible = true
          if t.friend and rd and rd.iff then   -- 敌我识别：友机下面一道横线
            ni += 1
            local m = iffMark(ni)
            m.Position = UD2(0, x, 0, y + 7)
            m.Visible = true
          end
          if t.id == rad.selId and t ~= locked then
            selL.Position, selR.Position = UD2(0, x - 8, 0, y), UD2(0, x + 8, 0, y)
            selL.Visible, selR.Visible = true, true
          end
          if t == locked then
            lockSq.Position = UD2(0, x, 0, y)
            lockSq.Visible = not rad.mem or (tnow % 0.4) < 0.25
          end
        end
      end
    end
    for i = nd + 1, #dots do dots[i].Visible = false end
    for i = ni + 1, #iffs do iffs[i].Visible = false end
    local nDet = 0
    for _, t in ipairs(list) do if t.det and not t.friend then nDet += 1 end end
    ppiMode.Text = (not rd) and L("火控", "FCS") or (locked and (rad.mem and "TRK MEM" or "TRK") or (scopeOn and "SRC" or (rd.search and "OFF" or "RNG")))
    ppiMode.TextColor3 = locked and LOCKC or SCOPE
    ppiScale.Text = string.format("%.1f km", R / 2.8 / 1000)
    ppiT.Text = (scopeOn or rd == nil) and string.format(L("搜索 %.1f 公里 · 目标 %d", "SEARCH %.1f km · TGT %d"), Rmax / 2.8 / 1000, nDet) or ""
    ppiKeys.Text = rd and L("0 雷达 · R 选目标 · Q 锁定 · P 量程", "0 radar · R select · Q lock · P scale") or L("Q 锁定", "Q lock")
    -- 雷达图标：开（搜索 / 跟踪，绿 / 红）、关（灰）；写这部雷达的名字和开关键
    if rd then
      local nm = G.L(rd.name, rd.en)
      if not rOn then
        radIcon.Text = L("○ 雷达关 · 0 打开 · ", "○ RADAR OFF · 0 · ") .. nm
        radIcon.TextColor3 = RGB(150, 160, 155)
      elseif locked then
        radIcon.Text = L("◉ 雷达 · 跟踪（敌机告警器在响）· ", "◉ RADAR · TRACK (enemy RWR alerted) · ") .. nm
        radIcon.TextColor3 = LOCKC
      else
        radIcon.Text = L("◉ 雷达 · 搜索（开着会暴露位置）· ", "◉ RADAR · SEARCH (emitting, reveals you) · ") .. nm
        radIcon.TextColor3 = RGB(120, 255, 150)
      end
      radIcon.Visible = true
    else
      radIcon.Visible = false
    end
    res.radarOn, res.det = rOn, nDet   -- 测试用
    G.aaFcsLast = res
    return res
  end

  -- 下车、换车、死了（Drive / Gunner 不调了）：收起来、解锁
  G.frameConn("AaFcs", function()
    if active and os.clock() - lastT > 0.3 then G.aaFcsHide() end
  end)
end

return AaFcs

--!optimize 2
-- 沙盘建国（客户端）——第一局的新手引导（第八十五包：「把那个完善好作为一个新的游戏」——新玩家进第一局不知道先干什么）。
--   左上角（顶栏下面）一块「目标」：现在这一步做什么、怎么做（一行按键提示）、第几步；做到了绿字「完成」停一下再换下一步。
--   不挡操作、不暂停：玩家照样自己打，做到了就自动打勾，跳着做也行（后面的步骤先做完了就直接跳过去）。
--   该点的建造卡描一圈琥珀（规范：琥珀 = 注意 / 进行中），页签自动翻到那一页；第一、二步在建设车头上画一个细圈。
--   什么时候有：出征窗的「新手引导」开着（没打过一局的默认开）；X 关掉这一局的引导
local Guide = {}

function Guide.init(C)
  local Players = game:GetService("Players")
  local D, Th = C.D, C.Theme
  local T, F, S, A = Th.C, Th.F, Th.S, Th.A
  local L = C.G.L or function(zh) return zh end
  local U2 = UDim2.new
  local cam = workspace.CurrentCamera
  local pg = Players.LocalPlayer:WaitForChild("PlayerGui")
  local K = C.ui
  if not K then return end

  local gui = Instance.new("ScreenGui")
  gui.Name = "RtsGuide"
  gui.ResetOnSpawn = false
  gui.IgnoreGuiInset = true
  gui.DisplayOrder = 6
  gui.Enabled = false
  gui.Parent = pg

  local box = K.frame(gui, U2(0, 340, 0, 92), U2(0, 12, 0, 46), T.PANEL, A.panel)
  K.stroke(box, A.line)
  local sc = Instance.new("UIScale")
  sc.Parent = box
  K.text(box, L("目标", "Objective"), S.tiny, F.cond, T.MUTE, nil, U2(0, 14, 0, 8), U2(0, 120, 0, 15))
  local stepN = K.text(box, "", S.tiny, F.mono, T.MUTE, Enum.TextXAlignment.Right, U2(1, -84, 0, 8), U2(0, 50, 0, 15))
  local closeB = K.button(box, "×", U2(0, 22, 0, 20), U2(1, -28, 0, 5))
  closeB.TextSize = S.body
  local title = K.text(box, "", S.body, F.body, T.TEXT, nil, U2(0, 14, 0, 26), U2(1, -28, 0, 20))
  title.TextTruncate = Enum.TextTruncate.AtEnd
  local hint = K.text(box, "", S.small, F.cond, T.MUTE, nil, U2(0, 14, 0, 49), U2(1, -28, 0, 34))
  hint.TextWrapped = true
  hint.TextYAlignment = Enum.TextYAlignment.Top
  local bar = K.frame(box, U2(0, 0, 0, 2), U2(0, 0, 1, -2), T.WARN, 0)
  -- 建设车头上的细圈（世界里的点投到屏幕上）
  local ring = K.frame(gui, U2(0, 46, 0, 46), U2(), T.WARN, 1)
  ring.AnchorPoint = Vector2.new(0.5, 0.5)
  ring.Visible = false
  do
    local cr = Instance.new("UICorner")
    cr.CornerRadius = UDim.new(0.5, 0)
    cr.Parent = ring
    local st = Instance.new("UIStroke")
    st.Color = T.WARN
    st.Thickness = 1.5
    st.Parent = ring
  end

  ---------------------------------------------------------------- 看局面

  local function mine(t, key)
    for _, v in pairs(t) do
      if v.owner == C.you and v.key == key and not v.dead then return v end
    end
    return nil
  end
  -- 盖好了的（v.r：服务器发来的还要升多久，脚手架里的不算）
  local function hasBld(key)
    for _, v in pairs(C.blds) do
      if v.owner == C.you and v.key == key and (v.r or 0) <= 0.01 then return true end
    end
    return false
  end
  local movedN = 0   -- 一次给几个单位下过「走」
  do
    local cmd0 = C.cmd
    C.cmd = function(op, a, ...)
      if (op == "move") and type(a) == "table" and #a > movedN then movedN = #a end
      return cmd0(op, a, ...)
    end
  end
  -- 后来造出来的单位（「训练 3 个步枪兵」数这个）：引导第一帧记下开局就有的 id，之后自己的新 id 按种类记一笔（死了也算造过）
  local baseIds, newIds = nil, {}
  local function trackNew()
    if not baseIds then
      baseIds = {}
      for id, v in pairs(C.units) do
        if v.owner == C.you then baseIds[id] = true end
      end
      return
    end
    for id, v in pairs(C.units) do
      if v.owner == C.you and not baseIds[id] then
        local t = newIds[v.key]
        if not t then t = {} newIds[v.key] = t end
        t[id] = true
      end
    end
  end
  local function trained(key)
    local n = 0
    for _ in pairs(newIds[key] or {}) do n += 1 end
    return n
  end

  -- 第八十五包的九步：每一步 t 标题、h 怎么做、done 做到了没有、card 该点的建造卡（可以是函数）、unit 头上画圈的单位
  local STEPS = {
    { t = L("选中建设车", "Select the construction vehicle"), h = L("左键点开局中间那辆大车（按住左键拖一个框也行）", "Left-click the big truck in the middle (or drag a box)"),
      ht = L("点一下开局中间那辆大车", "Tap the big truck in the middle"),
      unit = "mcv",
      done = function()
        for id in pairs(C.sel) do
          local v = C.units[id]
          if v and v.owner == C.you and v.key == "mcv" then return true end
        end
        return hasBld("hq")
      end },
    { t = L("把它展开成指挥中心", "Deploy it into a headquarters"), h = L("选着建设车按 V，或者点左下的「展开」", "With it selected press V, or click Deploy at the bottom left"),
      ht = L("选着建设车，点左下的「展开」", "With it selected, tap Deploy at the bottom left"),
      unit = "mcv", done = function() return mine(C.blds, "hq") ~= nil end },
    { t = L("造一座发电厂", "Build a power plant"), h = L("右边建造卡「发电厂」→ 造好了再点它 → 在指挥中心旁边的空地上点一下", "Click the Power Plant card, click it again when ready, then click open ground"),
      ht = L("点右边的「发电厂」→ 造好了再点它 → 点指挥中心旁边的空地", "Tap Power Plant, tap it again when ready, then tap open ground"),
      card = "power", done = function() return hasBld("power") end },
    { t = L("造一座精炼厂", "Build a refinery"), h = L("精炼厂会送一辆采矿车，自己去矿区挖矿、运回来换成钱", "It comes with a harvester that mines ore and brings back money"),
      card = "refinery", done = function() return hasBld("refinery") end },
    { t = L("造一座兵营", "Build barracks"), h = L("「军事」页的兵营：有了它才能训练步兵", "Barracks (Military tab) train infantry"),
      card = "barracks", done = function() return hasBld("barracks") end },
    { t = L("训练 3 个步枪兵", "Train 3 riflemen"), h = L("「步兵」页点「步枪兵」，按住 Shift 点一下排 5 个", "Infantry tab → Rifleman; Shift-click queues 5"),
      ht = L("「步兵」页点三下「步枪兵」", "Infantry tab → tap Rifleman three times"),
      card = "rifle", done = function() return trained("rifle") >= 3 end },
    { t = L("拖框选几个兵，右键地面让他们过去", "Box-select troops, right-click the ground to move"), h = L("左键按住拖框 · 右键点地面 · F 再点地面 = 攻击移动（路上见敌人就打）", "Drag to select · right-click to move · F then click = attack-move"),
      tt = L("选几个兵，点地面让他们过去", "Select troops, tap the ground to move them"),
      ht = L("左边「框选」开着拖一个框（或者「全选部队」）· 再点地面 ·「攻击移动」再点地面 = 路上见敌人就打", "Turn on Box and drag (or All army) · tap the ground · A-move then tap = attack on the way"),
      done = function() return movedN >= 3 end },
    { t = L("造车辆厂，出一辆主战坦克", "Build a factory and a tank"), h = L("车辆厂在「军事」页；坦克在「车辆」页", "Factory: Military tab · Tank: Vehicles tab"),
      card = function() return hasBld("factory") and "mbt" or "factory" end, done = function() return mine(C.units, "mbt") ~= nil end },
    { t = L("打掉敌人的一座建筑", "Destroy an enemy building"), h = L("敌人在河对面（小地图上红色的）· 选中部队右键点敌人的建筑", "The enemy is across the river (red on the minimap) · right-click their buildings"),
      ht = L("敌人在河对面（小地图上红色的）· 选着部队点敌人的建筑", "The enemy is across the river (red on the minimap) · tap their buildings with troops selected"),
      done = function() local st = C.meState and C.meState.st return st ~= nil and (st.killedB or 0) >= 1 end },
  }

  ---------------------------------------------------------------- 卡片描边

  local cardHl = nil
  local function tabOf(key)
    for _, t in ipairs(D.TABS) do
      for _, k in ipairs(D.B_ORDER[t.id] or D.U_ORDER[t.id] or {}) do
        if k == key then return t.id end
      end
    end
    return nil
  end
  local function clearCard()
    if cardHl then cardHl:Destroy() cardHl = nil end
  end
  local shownCard, shownTab = nil, nil
  local function markCard(key)
    if key == shownCard and cardHl and cardHl.Parent then return end
    clearCard()
    shownCard = key
    if not key then return end
    local tab = tabOf(key)
    if tab and C.showTab and tab ~= shownTab and C.tab ~= tab then C.showTab(tab) end   -- 只翻一次：玩家自己翻走了不再翻回来
    shownTab = tab
    local c = C.uiCards and C.uiCards[key]
    if not c then return end
    local f = Instance.new("Frame")
    f.Name = "GuideMark"
    f.BackgroundTransparency = 1
    f.Size = U2(1, 0, 1, 0)
    f.ZIndex = 5
    local st = Instance.new("UIStroke")
    st.Color = T.WARN
    st.Thickness = 2
    st.Parent = f
    f.Parent = c.btn
    cardHl = f
  end

  ---------------------------------------------------------------- 一步一步

  local idx, doneAt, on = 1, nil, false
  local function enter(i)
    idx = i
    doneAt = nil
    shownCard, shownTab = nil, nil
    local s = STEPS[i]
    if not s then return end
    title.Text = (C.isTouch and s.tt) or s.t
    title.TextColor3 = T.TEXT
    hint.Text = (C.isTouch and s.ht) or s.h
    stepN.Text = string.format("%d / %d", i, #STEPS)
    Th.tween(bar, { Size = U2((i - 1) / #STEPS, 0, 0, 2) }, Th.T and Th.T.num or 0.22)
  end
  local function finish()
    on = false
    gui.Enabled = false
    clearCard()
    ring.Visible = false
    C.guideDone = true
  end
  closeB.MouseButton1Click:Connect(finish)

  C.on("matchStart", function()
    on = (C.you or 0) ~= 0 and C.guideOn == true
    C.guideDone = false
    movedN = 0
    baseIds = nil
    table.clear(newIds)
    if on then enter(1) end
  end)
  C.on("matchOver", function() if on then finish() end end)
  C.on("scene", function(s) if s ~= "match" then gui.Enabled = false clearCard() ring.Visible = false end end)
  function C.guideStep() return on and idx or nil end

  C.step("guide", 78, function()
    local show = on and C.scene == "match" and C.phase == "play" and C.worldReady == true
    gui.Enabled = show
    if not show then return end
    local vs = cam.ViewportSize
    sc.Scale = math.clamp(math.min(vs.X / 1920, vs.Y / 1080) * 1.05, 0.6, 1.15)
    trackNew()
    local s = STEPS[idx]
    if not s then finish() return end
    if doneAt then
      -- 「完成」停 1.2 秒；后面几步已经做到了的一起跳过去
      if os.clock() - doneAt > 1.2 then
        local j = idx + 1
        while STEPS[j] and select(2, pcall(STEPS[j].done)) == true do j += 1 end
        if not STEPS[j] then
          title.Text = L("教学完成：打掉敌人所有的建筑就赢了", "Tutorial complete: destroy every enemy building to win")
          title.TextColor3 = T.GOOD
          hint.Text = L("H 回到指挥中心 · 数字键编队（Ctrl + 数字存）· Q 单位技能 · 右下角支援技能", "H: home · Ctrl+number: group · Q: ability · support powers at the bottom right")
          stepN.Text = ""
          Th.tween(bar, { Size = U2(1, 0, 0, 2) }, 0.22)
          clearCard()
          ring.Visible = false
          idx = #STEPS + 1
          task.delay(12, function() if idx > #STEPS then finish() end end)
          return
        end
        enter(j)
      end
      return
    end
    local ok, d = pcall(s.done)
    if ok and d then
      doneAt = os.clock()
      title.Text = ((C.isTouch and s.tt) or s.t) .. L("　完成", "  done")
      title.TextColor3 = T.GOOD
      clearCard()
      ring.Visible = false
      return
    end
    -- 该点的卡
    local ck = s.card
    if type(ck) == "function" then ck = ck() end
    markCard(ck)
    -- 头上的细圈
    ring.Visible = false
    if s.unit then
      local v = mine(C.units, s.unit)
      local p = v and v.cur and v.cur.p
      if p then
        local sp, vis = cam:WorldToViewportPoint(p)
        if vis then
          local pulse = 1 + 0.12 * math.sin(os.clock() * 4)
          ring.Size = U2(0, 46 * pulse, 0, 46 * pulse)
          ring.Position = U2(0, sp.X, 0, sp.Y)
          ring.Visible = true
        end
      end
    end
  end)
end

return Guide

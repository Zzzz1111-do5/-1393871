--!native
--!optimize 2
-- Roblox全面大战场——实体与伤害
--   实体（机器人、载具、舰艇、工事、登陆艇）：服务器上一个 Model + 锚定的隐形命中盒 Root，类型、队伍、血量写在属性里；
--     客户端按属性克隆模板、平滑地跟着 Root 走（View.lua）；伤害按目标类别（inf 步兵、light 轻型车、armor 装甲、air 飞机、ship 舰艇、fort 工事）乘武器的倍数
--   飞行中的弹：火箭弹、手雷、防空导弹（追踪）、迫击炮弹、炮弹——每一步射线检测，落地 / 打中就爆炸
--   爆炸：半径内按距离衰减，打实体和玩家角色（不伤自己人）
local Ents = {}

function Ents.init(G)
  local Config, Map = G.Config, G.Map
  local V = Vector3.new
  local GRAV = V(0, -workspace.Gravity * 0.55, 0)   -- 弹道用的重力（比角色的轻一点，火箭弹、手雷飞得远一点）
  local AirDefsX = require(game:GetService("ReplicatedStorage"):WaitForChild("AirDefs"))   -- shellStep：照真弹道飞的航炮弹（s.xd）
  local HitSurf = require(game:GetService("ReplicatedStorage"):WaitForChild("HitSurf"))
  -- 碰撞组（客户端殉爆飞出去的钢板碎块用，WreckFx.lua，11-27 审查 13）：VfxChunk 只跟地形、建筑（Default）碰，不碰角色和车（VfxActor）。
  --   客户端自己也注册（谁先都行）；这里注册好的会复制到客户端（万一客户端不让注册、不让改）。服务器上没有零件放进这两个组，不影响别的
  pcall(function()
    local PS = game:GetService("PhysicsService")
    for _, n in ipairs({ "VfxChunk", "VfxActor" }) do
      if not PS:IsCollisionGroupRegistered(n) then PS:RegisterCollisionGroup(n) end
    end
    PS:CollisionGroupSetCollidable("VfxChunk", "VfxActor", false)
    PS:CollisionGroupSetCollidable("VfxChunk", "VfxChunk", false)
  end)

  local folder = Instance.new("Folder")
  folder.Name = "Ents"
  folder.Parent = workspace
  G.entFolder = folder

  -- 流式加载（地点文件里 Workspace.StreamingEnabled 开着时；用户 11-24 晚「streaming 优化」）：客户端只收到身边一片的地图零件和地形。
  --   一直要在的（雷达、标记、瞄准、队友、敌舰都要看全图的）设成 Persistent：实体代理（一个隐形的命中盒 Root，很轻）、玩家角色、舰队、据点；
  --   玩家出生到远处、遥控无人机飞远，先请服务器把那一片送过去（RequestStreamAroundAsync / AddReplicationFocus）。没开 streaming 时这些都不起作用
  G.streaming = false
  pcall(function() G.streaming = workspace.StreamingEnabled == true end)
  function G.persist(model)
    if model then pcall(function() model.ModelStreamingMode = Enum.ModelStreamingMode.Persistent end) end
  end
  function G.streamAround(pl, pos, timeout)
    if not G.streaming or not pl or typeof(pos) ~= "Vector3" then return end
    local ch = pl.Character
    local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
    if hrp and (hrp.Position - pos).Magnitude < 400 then return end   -- 就在身边（最小半径 512 以内本来就在）：不用等
    pcall(function() pl:RequestStreamAroundAsync(pos, timeout or 3) end)
  end
  function G.streamFocus(pl, part, on)
    if not G.streaming or not pl or not part then return end
    pcall(function()
      if on then pl:AddReplicationFocus(part) else pl:RemoveReplicationFocus(part) end
    end)
  end

  local ents, byId, nextId = {}, {}, 0
  G.ents, G.entById = ents, byId

  -- 新实体：def = { kind（编号，客户端按它挑模板）, team, cat（伤害类别）, hp, size（命中盒）, cf, owner（开的人）, air, sea }
  function G.newEnt(def)
    nextId += 1
    local id = "e" .. nextId
    local m = Instance.new("Model")
    m.Name = id
    local root = Instance.new("Part")
    root.Name = "Root"
    root.Anchored = true
    -- 挡人改在客户端按真正的模型做（View.lua 的 solidSet）：服务器的方盒按型号表的长宽高，跟外形对不上（用户：模型的实体和模型对不上），只管挨打
    root.CanCollide = false
    root.CanTouch = false
    root.CanQuery = true
    root.Transparency = 1
    root.Size = def.size or V(4, 5, 4)
    root.CFrame = def.cf or CFrame.new()
    root.Parent = m
    m.PrimaryPart = root
    m:SetAttribute("EntId", id)
    m:SetAttribute("Kind", def.kind)
    m:SetAttribute("Team", def.team)
    m:SetAttribute("Cat", def.cat)
    m:SetAttribute("Hp", def.hp)
    m:SetAttribute("MaxHp", def.hp)
    G.persist(m)   -- 全图都要看得见（雷达、标记、队友、瞄准）：不随 streaming 流出去
    local e = { id = id, model = m, root = root, kind = def.kind, team = def.team, cat = def.cat or "light", hp = def.hp or 100, maxHp = def.hp or 100,
      air = def.air, sea = def.sea, alive = true, born = os.clock(), data = def.data or {} }
    for k, v in pairs(def.extra or {}) do e[k] = v end
    m.Parent = folder
    table.insert(ents, e)
    byId[id] = e
    return e
  end

  function G.moveEnt(e, cf)
    e.root.CFrame = cf
  end

  function G.removeEnt(e)
    if not byId[e.id] then return end
    byId[e.id] = nil
    for i, x in ipairs(ents) do
      if x == e then table.remove(ents, i) break end
    end
    e.alive = false
    if e.model then e.model:Destroy() end
  end

  -- 打中的零件属于哪个实体（往上找带 EntId 的 Model）
  function G.entOf(inst)
    local m = inst
    while m and m ~= workspace do
      if m:IsA("Model") then
        local id = m:GetAttribute("EntId")
        if id then return byId[id] end
      end
      m = m.Parent
    end
    return nil
  end

  -- 打实体：amt 已经乘过倍数；src = { P, name, team }；head：打在小兵头上
  --   给开枪的真人的命中提示（客户端的命中叉、加分、连杀）：hit / head、打死 kill / headkill、打掉车船 vkill、工事 fkill
  -- 误伤（用户 12-01 晚「坦克对战机制不够还原」：战雷里自己人也打得坏——打坏、打掉自己人扣分、扣 SP；Config.Wt.ff 开关）：
  --   只算真人打的（电脑车开炮不看前面有没有自己人，让它误伤只会乱）；自己打不着自己；试驾场的靶车、无敌的不算。
  --   原来一律不伤，可是炮弹直接打中自己人的车（Wt.lua）照样伤乘员、模块、只是判不了毁——车组死光的车还在跑；现在两边一致
  function G.ffOk(e, src)
    local W = G.Config.Wt
    if not (W and W.on and W.ff) then return false end
    local P = src and src.P
    if not (P and P.pl and G.P[P.pl] == P) then return false end
    if not e or e == P.vehicle or e.driver == P or e.noScore or e.invuln then return false end
    return true
  end
  local ffSaid = {}   -- 误伤提示：每人 3 秒最多一条
  function G.ffNote(src)
    local pl = src and src.P and src.P.pl
    if not pl then return end
    if os.clock() - (ffSaid[pl] or -1e9) > 3 then
      ffSaid[pl] = os.clock()
      G.msg(pl, "bad", "wt.ffHit")
    end
  end
  function G.damageEnt(e, amt, src, head)
    if not e or not e.alive or amt <= 0 then return end
    local ff = false
    if src and src.team == e.team then
      if not G.ffOk(e, src) then return end
      ff = true
      G.ffNote(src)
    end
    if e.invuln then return end
    if src then e.lastHitT = os.clock() end   -- 回机库（Tech.lua treeLeave）：刚挨过打的不让悄悄走，照判毁算（打的人拿分）
    local dk = G.dmgK and G.dmgK[e]   -- 爆反挡下的这一发（Era.lua）：直接命中、爆炸都只剩几成
    if dk then amt *= dk end
    -- 战雷式飞机（WtAir.lua）：按打在哪伤机翼、尾翼、发动机、油箱、飞行员（机身血照扣）
    if e.wta and not G.wtRaw and G.wtaHit then
      local ok, err = pcall(G.wtaHit, e, amt, src, G.wtPos)
      if not ok then warn("[战雷飞机] " .. tostring(err)) end
    end
    -- 战雷式伤害的车（Wt.lua）：不直接扣血，按这一下的大小分到车外的履带炮管、里面的乘员模块；
    --   炮弹 / 火箭弹直接打中的那一下已经按穿深算过（G.wtSkip：同一发的溅射不再算它）；G.wtRaw 是 Wt.lua 自己判了击毁
    if e.wt and not G.wtRaw and G.wtGeneric then
      if G.wtSkip == e then return end
      local ok, err = pcall(G.wtGeneric, e, amt, src, G.wtPos)
      if ok then return end
      warn("[战雷伤害] " .. tostring(err))   -- 出错时这一下照老办法扣血，别让车打不死
    end
    e.hp -= amt
    e.lastHitBy = src
    e.model:SetAttribute("Hp", math.max(0, math.floor(e.hp)))
    if src and src.P and src.P.pl then
      local k
      if e.hp <= 0 then
        k = (e.cat == "inf") and (head and "headkill" or "kill") or ((e.cat == "fort") and "fkill" or "vkill")
      else
        k = head and "head" or "hit"
      end
      G.R.Msg:FireClient(src.P.pl, "hit", k)
    end
    if e.onHit then G.try("挨打", e.onHit, e, amt, src) end
    if e.hp <= 0 then
      e.alive = false
      -- 步兵倒下不炸（客户端画倒地）；战雷式伤害的车（Wt.lua 给了 wtWhy）照真车：殉爆那一下 Wt.lua 自己炸（大的），
      --   乘员打光、烧毁的不炸——客户端 WreckFx 画窜火、冒烟（11-25「载具爆炸效果不够猛画风不够战雷」：不再每辆都一样地炸一下）
      --   飞机、直升机也不当场炸（用户 11-27「飞机被干掉后不要立马爆炸」）：客户端的残骸（Fly.lua wreckMove）着火往下掉、砸到地上才炸
      if e.cat ~= "inf" and e.cat ~= "air" and not e.wtWhy then G.fx({ k = "boom", p = e.root.CFrame.Position, s = (e.cat == "ship") and 3 or 2, c = "wreck" }) end
      if src and src.P and G.P[src.P.pl] == src.P and e.cat ~= "inf" and e.cat ~= "fort" and not e.noScore and not ff then G.addScore(src.P, Config.Score.vehicleKill) end
      if ff then G.emit("teamKill", e, src) end   -- 误伤打掉了自己人：WtMatch 扣 SP、两边各一条提示   -- 试驾场的靶车（Tech.lua）不给分
      G.emit("entDied", e, src)   -- 战雷式对局（WtMatch.lua）：车主的阵容记「已毁」、打掉它的人记击毁 / 击落
      if e.onDeath then G.try("被毁", e.onDeath, e, src) else G.removeEnt(e) end
    end
  end

  -- 武器对某类目标的倍数
  local function mult(w, cat) return (w.vs and w.vs[cat]) or 1 end
  G.mult = mult

  -- 一个零件的伤害类别：玩家角色是 inf；实体按 cat；hitPos 打中的点（机器人上半截 headTop 格算爆头）
  local function hitThing(inst, w, dmg, src, headMul, hitPos)
    local e = G.entOf(inst)
    if e then
      -- 机枪扫射久了能打掉爆反（Era.lua；炮弹那边 G.eraShell 已经算过）：G.shotDir 是这一枪的方向（Weapons.lua botShot 写的）
      if e.era and hitPos and G.eraChip and w and w.kind ~= "shell" then G.eraChip(e, hitPos, w, dmg, G.shotDir) end
      if e.slat and hitPos and G.kitSlatChip and w and w.kind ~= "shell" then G.kitSlatChip(e, hitPos, w, dmg, G.shotDir) end   -- 机枪扫栅栏（Kit.lua）
      local k = 1
      local hb = e.hit or e.root   -- 小兵的命中零件随姿势变（Bots.lua）
      local head = e.headTop ~= nil and hitPos ~= nil and hitPos.Y > hb.CFrame.Position.Y + hb.Size.Y / 2 - e.headTop
      if head then k = headMul or 1 end
      local p0 = G.wtPos
      G.wtPos = hitPos or p0   -- 战雷式：打在哪（飞机的机翼 / 尾翼、坦克的零件）
      G.damageEnt(e, dmg * mult(w, e.cat) * k, src, head and (headMul or 1) > 1)
      G.wtPos = p0
      return true
    end
    local char = inst:FindFirstAncestorOfClass("Model")
    while char and not char:FindFirstChildOfClass("Humanoid") do char = char:FindFirstAncestorOfClass("Model") end
    if char then
      local k = (inst.Name == "Head") and (headMul or 1) or 1
      return G.hurtChar(char, dmg * mult(w, "inf") * k, src, inst)
    end
    return false
  end
  G.hitThing = hitThing

  -- 爆炸的样子（客户端 Fx 按它画、按它出声）：gun 航炮 / 小口径炮弹，nade 手雷、炸药，shell 炮弹、地雷，rkt 火箭弹，msl 导弹，
  --   bomb 炸弹，flak 高炮空炸；w.boom 直接指定
  local function boomKind(w)
    if w.tb then return "tb" end   -- 温压战斗部（9M120-1F：Ballistics 的 hef）：客户端画燃料雾 + 云爆火球（Fx.lua G.fxTb）
    if w.boom then return w.boom end
    local k = w.kind
    if k == "bomb" or w.id == "pgm" or w.id == "cluster" then return "bomb" end
    if w.id == "gunrun" then return "gun" end
    if k == "aam" or k == "agm" or k == "missile" or k == "sam" or k == "lock" then return "msl" end
    if k == "rkt" or k == "proj" then return "rkt" end
    if k == "flak" then return "flak" end
    if k == "throw" or k == "place" then return "nade" end
    if k == "shell" or k == "arty" or k == "mortar" or w.trig then return "shell" end
    return nil
  end
  G.boomKind = boomKind

  -- 炸点脚下是什么（没给 info 的：导引弹、炮兵的炮弹、地雷、空袭……）：往下探几格，打在地上 / 房子上才给材质；来向取 G.blastDir
  local gProbe = RaycastParams.new()
  gProbe.FilterType = Enum.RaycastFilterType.Exclude
  local function groundInfo(pos)
    local res = workspace:Raycast(pos + Vector3.new(0, 2.5, 0), Vector3.new(0, -9, 0), gProbe)
    if not res then return nil end
    local hs = HitSurf.of(res.Instance, res.Material)
    if not hs or HitSurf.METAL[hs] then return nil end
    local bd = G.blastDir
    return { h = hs, d = (typeof(bd) == "Vector3" and bd.Magnitude > 1) and bd.Unit or nil }
  end
  G.groundInfo = groundInfo

  -- 爆炸：半径 splash 内按距离线性衰减（中心全伤，边上三成）
  -- info（可选）：{ h = 地面材质（HitSurf 代号）, d = 来弹方向, am = 炮弹弹种（he / heat / mpat） }——客户端按它画不同颜色的土柱、往哪边掀、
  --   榴弹 / 破甲弹各是什么样（用户 11-25「不同角度不同材质不同弹种有不同效果」）；没给的往脚下探
  function G.explode(pos, w, src, scale, info)
    if w and w.nuke and G.nukeAt then return G.nukeAt(pos, w, src) end   -- 核导弹撞到地面 / 房子：照样核爆（Nuke.lua）
    local r = w.splash or 8
    local ownK = false
    if G.kitSlatBlast and (w.dmg or 0) >= 40 then G.kitSlatBlast(pos, r, w.dmg) end   -- 榴弹、炸弹在旁边炸：掀掉附近的栅栏段（Kit.lua）
    if G.eraSplash then G.eraSplash(pos, w, r) end   -- 也引爆附近的爆反块（Era.lua）
    if not G.dmgK and G.eraBlast then
      local m = G.eraBlast(pos, w, G.blastDir)
      if m then G.dmgK, ownK = m, true end
    end
    if not w.noFx then   -- noFx：只算伤害（穿甲弹打在地上：客户端画 gimp，不是爆炸）
      if not info then info = groundInfo(pos) end
      -- r：真的爆炸半径（格，就是上面算伤害的这个）——客户端按它画火、烟、土的大小（用户 12-01「根据爆炸半径做特效」）；
      --   s 照旧（声音、震屏按它；s 跟半径不是一个比例：没给 scale 的 r / 12，炮弹 splash / 10，地雷、高炮、空袭各给各的）
      G.fx({ k = "boom", p = pos, s = scale or (r / 12), r = r, c = boomKind(w), h = info and info.h or nil, d = info and info.d or nil, am = info and info.am or nil })
    end
    for _, P in pairs(G.P) do
      local char = P.char
      local hrp = char and char:FindFirstChild("HumanoidRootPart")
      if hrp and P.alive and not G.inVeh(P) then   -- 在车里的人由车挨炸（遥控无人机的人在地上，照样挨炸）
        local d = (hrp.Position - pos).Magnitude
        if d < r then
          G.boomAt = pos   -- 受伤方向按炸点（Round.lua 的 hurtChar）
          G.hurtChar(char, w.dmg * mult(w, "inf") * (1 - 0.7 * d / r), src)
          G.boomAt = nil
        end
      end
    end
    -- 战雷式伤害的车（Wt.lua，用户 12-01「加一个战雷那种的负压系统」）：这一次爆炸的装药（TNT 当量，G.wtBlastOf）——
    --   G.wtGeneric 按它算高爆效应、破片、超压；算完放回原来的（出错也放回：不然后面别的伤害会被当成这次爆炸）
    local B0 = G.wtBlast
    G.wtBlast = G.wtBlastOf and G.wtBlastOf(w) or nil
    local okE, errE = pcall(function()
      for _, e in ipairs(table.clone(ents)) do
        if e.alive then
          local d
          if e.ship then   -- 长条的舰艇：按到船体方块的距离（按中心减四成长度算的话，船头外一百多格的落点也算炸着）
            local l = e.root.CFrame:PointToObjectSpace(pos)
            local hs = e.root.Size / 2
            local dx, dy, dz = math.max(0, math.abs(l.X) - hs.X), math.max(0, math.abs(l.Y) - hs.Y), math.max(0, math.abs(l.Z) - hs.Z)
            d = math.sqrt(dx * dx + dy * dy + dz * dz)
          else
            d = (e.root.CFrame.Position - pos).Magnitude - math.max(e.root.Size.X, e.root.Size.Z) * 0.4
          end
          if d < r then
            G.wtPos = pos   -- 战雷式伤害按炸点离哪个零件近（Wt.lua）
            G.damageEnt(e, w.dmg * mult(w, e.cat) * (1 - 0.7 * math.max(0, d) / r), src)
            G.wtPos = nil
          end
        end
      end
    end)
    G.wtBlast = B0
    if not okE then error(errE, 0) end
    -- 防空车拦截（12-02）：爆炸波及半径里的敌方导弹、炸弹、火箭弹打掉（地空导弹近炸、高炮空爆弹；G.munBlast 在下面「飞行中的弹」）
    -- 近炸的地空弹在离目标 9 格上下引爆、来袭弹一步还能挪 4 格：按整个杀伤半径算（原来 0.7 倍，接近速度一千多格每秒时常常擦边漏掉）
    if G.munBlast and src and src.team then G.munBlast(pos, math.max(4, r), src.team, src) end
    if G.onExplode then G.onExplode(pos, w, src) end
    if ownK then G.dmgK = nil end
  end

  ---------------------------------------------------------------- 飞行中的弹

  local shots = {}   -- { pos, vel, w, src, grav, fuse, target, t, ignore, kind }
  G.shots = shots

  -- 防空车拦截（用户 12-02「防空车拦截机制还原战雷 拦截导弹这些」，照战雷：防空车的炮弹 / 地空导弹打得下来袭的导弹、炸弹、火箭弹）：
  --   G.killShot(s, p, src) 记下「被打掉了」，下一步 stepShots 收掉（客户端 shotEnd），空中一小团火，打的人收到「拦截」；
  --   炮弹每一步按相对运动算离敌方弹药最近多远：< MUN_HIT 格（直接命中）就打掉，近炸 / 空爆的炮弹（w.prox）< MUN_PROX 格；
  --   爆炸波及半径里的敌方弹药也打掉（G.munBlast，G.explode 调）。核弹不算（不拦截）
  local MUN = { missile = true, bomb = true, rocket = true }
  G.MUN_KINDS = MUN
  local MUN_HIT, MUN_PROX = 2.4, 6
  local function munOf(s, team)
    return MUN[s.kind] == true and not s.killed and not s.gone and not (s.w and s.w.nuke) and s.src ~= nil and s.src.team ~= team
  end
  function G.killShot(s, p, src)
    if not s or s.killed or s.gone then return false end
    s.killed, s.killP = true, p or s.pos
    G.fx({ k = "boom", p = s.killP, s = 0.45, r = 4, c = "msl" })
    G.munKills = (G.munKills or 0) + 1   -- 测试用
    local P = src and src.P
    if P and P.pl then G.msg(P.pl, "info", "aa.munKill") end
    return true
  end
  function G.munBlast(pos, r, team, src)
    local n = 0
    for _, s in ipairs(shots) do
      if munOf(s, team) and (s.pos - pos).Magnitude <= r and G.killShot(s, s.pos, src) then n += 1 end
    end
    return n
  end
  -- 这一步炮弹（位置 a、位移 step）和弹药 m（这一步位移 m.vel·dt）离得最近多远、在哪：按相对运动算（都在动，只看步头会穿过去）
  local function munHit(sh, step, dt, list)
    local best, bestD, bestP = nil, math.huge, nil
    local R = (sh.w and sh.w.prox) and MUN_PROX or MUN_HIT
    for _, m in ipairs(list) do
      if munOf(m, sh.src.team) then
        local rel0 = sh.pos - m.pos
        local dv = step - m.vel * dt
        local tt = math.clamp(-rel0:Dot(dv) / math.max(dv:Dot(dv), 1e-6), 0, 1)
        local d = (rel0 + dv * tt).Magnitude
        if d < R and d < bestD then best, bestD, bestP = m, d, m.pos + m.vel * (dt * tt) end
      end
    end
    return best, bestP
  end
  -- 地空导弹打导弹 / 炸弹（防空火控锁着的是「s<弹号>」）：给导引（Air.lua guideMissile）一个替身目标——它只读 alive、root 的 CFrame / Size / Parent、vel；
  --   每一步跟着那发弹走，弹没了替身也「死」（导弹按弧线掉下去）
  local proxies = {}
  function G.shotProxy(id, team)
    local n = type(id) == "string" and tonumber(string.match(id, "^s(%d+)$")) or nil
    if not n then return nil end
    local px = proxies[n]
    if px and px.alive then return px end
    for _, s in ipairs(shots) do
      if s.id == n and munOf(s, team) then
        px = { id = id, alive = true, air = true, mun = true, cat = "mun", team = s.src.team, shot = s, vel = s.vel,
          root = { Parent = workspace, CFrame = CFrame.new(s.pos), Size = Vector3.new(2, 2, 6) } }
        proxies[n] = px
        return px
      end
    end
    return nil
  end
  local params = RaycastParams.new()
  params.FilterType = Enum.RaycastFilterType.Exclude
  params.IgnoreWater = false

  -- 火箭弹、导弹的弹种（给客户端画爆炸用，11-27 审查 10）：破甲战斗部的按破甲弹画（白尖的闪、射流、灰烟、土少），别的照旧按榴弹（爆破）画
  --   炮弹带的 cls 照给；坦克炮里打出去的炮射导弹按 Ballistics 的 cls（9M119M「反射」：atgm）；车载反坦克导弹（陶式、婴儿、短号）atgm；
  --   步兵的火箭筒（RPG-7、AT4）heat；直升机的反坦克导弹（杀伤半径 ≤ 10 的空地弹：地狱火、AKD-10、攻击、突击、旋风、HOT、陶式）heat；
  --   大的空地导弹（Kh-29、小牛、KD-88、反辐射）、反舰弹、航空火箭弹、炸弹、防空导弹不给（爆破战斗部）
  local BAL = require(game:GetService("ReplicatedStorage"):WaitForChild("Ballistics"))
  local function rocketAm(s)
    if s.cls then return s.cls end
    local w = s.w or {}
    local a = w.ammo and BAL.AMMO and BAL.AMMO[w.ammo]
    if a and a.cls then return a.cls end
    if w.kind == "atgm" then return "atgm" end
    if w.kind == "proj" then return "heat" end
    if w.kind == "agm" and (w.splash or 99) <= 10 and not w.nuke then return "heat" end
    return nil
  end
  G.rocketAm = rocketAm   -- 测试用

  -- 坦克炮（全口径炮弹）、反坦克导弹 / 火箭弹（破甲战斗部）直接打中飞机、直升机：一发打下来
  --   （用户 11-28「然后坦克炮打到直升机为什么直升机还有可能活」）——原来照血算：120 毫米炮一发 640 × 对空 0.8 = 512，
  --   直升机 900～1350 血，打在机身中段（发动机、油箱那块）只掉一半血、部件也没打断，照样飞走；战雷里坦克炮弹（榴弹、破甲弹、穿甲弹都一样）
  --   打中直升机就是散架掉下去。航炮、高炮这些小口径照旧按血、按部件（WtAir.lua）一下一下算；近炸、溅射照旧按 G.explode
  local function heavyOnAir(s)
    local w = s.w or {}
    if s.kind == "shell" then return w.fx == "tank" or (w.cal or 0) >= 0.25 end
    if s.kind == "rocket" or s.kind == "missile" then
      local am = rocketAm(s)
      return am == "heat" or am == "atgm"
    end
    return false
  end
  local function airOneShot(s, inst)
    local e = inst and G.entOf(inst)
    if not (e and e.alive and e.air) or not heavyOnAir(s) then return false end
    if s.src and s.src.team == e.team and not G.ffOk(e, s.src) then return false end   -- 自己人：误伤关着 / 电脑打的不伤（damageEnt 也拦）
    G.wtRaw = true   -- 直接判毁（不再走 WtAir 的部件、机身血）
    local ok, err = pcall(G.damageEnt, e, 1e9, s.src)
    G.wtRaw = nil
    if not ok then G.reportError("坦克炮打飞机", err) end
    if not e.alive then G.airOneShots = (G.airOneShots or 0) + 1 end   -- 测试用
    return not e.alive
  end
  G.airOneShot = airOneShot

  -- 战雷式的车（Wt.lua，有 e.wt；打爆了的残骸也算）按真外形挨打（12-01，WtDamage.hitPlate）：射线先碰到车的命中盒（Root、车体 / 炮塔命中盒 HullHit / TurHit）
  --   不算打中——顺着这一段弹道看打没打着装甲板：
  --   · 打着了：返回一份「打在那块板上」的结果（Position / Normal 是那块板的，plate 带着这块板给 Wt.lua 用）；
  --   · 没打着（盒子里的空当：车体顶上炮塔旁边、首上前面、炮塔颊板旁边……）：这辆车的这几个盒子都不算（炮管的 GunHit 照算），这一段剩下的路接着往后找；
  --   · 慢的弹（火箭弹、导弹一步才几格）这一步停在盒子里、板还在前面：记着这辆车（s.wtPend）——下一步起点在盒子里，射线碰不到它的盒子了，先按真外形查它。
  --   ignore：本来就不算的（开炮的自己）；w：这一发的武器表（按弹种算板厚、跳弹门槛）
  local castP = RaycastParams.new()
  castP.FilterType = Enum.RaycastFilterType.Exclude
  castP.IgnoreWater = false
  -- 坦克交战区四周看不见的墙（HoggarBuild 的 Bounds/Bound）：拦车用的，碰撞开着——Roblox 里 CanCollide 开着的零件 CanQuery 关了也不管用，
  --   射线照样打得到：从交战区边上往外打的炮弹、子弹、导弹打到它就停了（12-02 模拟器的射线照真 Roblox 改了以后测出来的：
  --   靠边的防空车打不着外面的飞机）。打到它就从墙后面接着打（车照样被它拦住：开车的射线另算）
  local function isBound(inst) return inst ~= nil and inst.Name == "Bound" and inst.Parent ~= nil and inst.Parent.Name == "Bounds" end
  local function rayPast(origin, vec, prm)
    local res = workspace:Raycast(origin, vec, prm)
    if not (res and isBound(res.Instance)) then return res end
    local L = vec.Magnitude
    local dir = vec / L
    for _ = 1, 4 do
      local used = (res.Position - origin):Dot(dir) + 0.2
      if used >= L then return nil end
      res = workspace:Raycast(origin + dir * used, dir * (L - used), prm)
      if not (res and isBound(res.Instance)) then return res end
    end
    return nil
  end
  G.rayPast = rayPast
  local function wtVeh(inst)
    if not inst or inst.Name == "GunHit" then return nil end
    local e = G.entOf(inst)
    return (e and e.wt and e.def and G.wtShapeRay and G.vehHitParts) and e or nil
  end
  local function reach(e) return math.max(e.def.L, e.def.W, e.def.H) * 1.5 + 6 end
  local function plateRes(e, H, inst, mat)
    return { Instance = inst or e.root, Position = H.wp, Normal = H.wn, Material = mat or Enum.Material.Metal, plate = H, Distance = H.dist }
  end
  function G.castThrough(origin, vec, params, ignore, w, pend)
    local res = rayPast(origin, vec, params)
    local best, bestE = nil, nil
    if pend then
      for i = #pend, 1, -1 do
        local e = pend[i]
        local H = (e.model and e.model.Parent) and G.wtShapeRay(e, origin, vec, w) or nil
        if H then
          if not best or H.dist < best.dist then best, bestE = H, e end
        elseif not (e.model and e.model.Parent and G.wtShapeRay(e, origin, vec, w, reach(e))) then
          table.remove(pend, i)   -- 出了它的盒子、前面也没有它的板了
        end
      end
    end
    local skip = nil
    for _ = 1, 8 do
      if not res or not res.Instance then break end
      if best and (res.Position - origin).Magnitude > best.dist then break end   -- 记着的那辆车的板更近
      local e = wtVeh(res.Instance)
      if not e then break end
      local H = G.wtShapeRay(e, origin, vec, w)
      if H then
        res = plateRes(e, H, res.Instance, res.Material)
        break
      end
      if pend and G.wtShapeRay(e, origin, vec, w, reach(e)) and not table.find(pend, e) then table.insert(pend, e) end
      skip = skip or table.clone(ignore or {})
      for _, q in ipairs(G.vehHitParts(e)) do table.insert(skip, q) end
      castP.FilterDescendantsInstances = skip
      res = rayPast(origin, vec, castP)
    end
    -- 记着的那辆车的板和这一段射线打着的东西，哪个近算哪个
    if best then
      -- 12-02 测试员抓到：res 可能是 Roblox 原生的 RaycastResult，取 .plate 直接报错（慢弹跟着一辆车、这一步先打到地形时，每一拍都报、
      --   整个实体循环卡住）。两种结果都有 Distance（plateRes 里是板的距离），射线都从 origin 打
      local dr = res and res.Distance
      if not dr or best.dist < dr then res = plateRes(bestE, best) end
    end
    return res
  end

  local shotN = 0
  -- 车上武器表（VehDefs.W）没有 id：反查键（12-03 导弹自转：客户端 Fx 要知道车载反坦克导弹是哪一型，借外形最像的机载型号画、转着飞）
  local vehWid = nil
  local function shotWid(s)
    local w = s.w
    if not w then return nil end
    if w.id then return w.id end
    if s.kind == "shell" then return nil end   -- 炮弹不发（客户端按 w 找机载武器，炮的键跟机载的撞名会认错）
    if not vehWid then
      vehWid = {}
      local ok, VD = pcall(function() return require(game:GetService("ReplicatedStorage"):WaitForChild("VehDefs")) end)
      if ok and type(VD) == "table" and VD.W then for k, t in pairs(VD.W) do vehWid[t] = k end end
    end
    return vehWid[w] or (w.base and vehWid[w.base]) or nil
  end
  function G.launch(s)
    s.t = 0
    s.p0 = s.p0 or s.pos   -- 出膛点：战雷式伤害按飞了多远算穿深（Wt.lua）
    shotN += 1
    s.id = shotN
    table.insert(shots, s)
    G.fx({ k = "shot", id = s.id, p = s.pos, v = s.vel, kind = s.kind, g = s.grav and true or false, gs = s.gscale, tg = s.tgId or (s.target and s.target.id) or nil,
      f = s.w and s.w.fx or nil, w = shotWid(s), by = s.byEnt, dr = s.drag, xd = s.xd, tr = s.tracer, tc = s.tc, ej = s.ejT, sb = s.sab,
      tm = (MUN[s.kind] and s.src) and s.src.team or nil })   -- tm：导弹、炸弹、火箭弹是哪一队的（防空车雷达分敌我、平显标来袭的敌方导弹，12-02）   -- sb 脱壳弹（fs 钢针 / ds）   -- dr 空气阻力、tr 曳光（坦克炮弹，Ballistics.lua；航炮、机关炮弹带里的曳光弹 true、别的 false：客户端只画曳光弹那道光，12-19）、tc 曳光颜色；ej 抛射：几秒后才点火
    return s
  end

  -- 迫击炮弹、炮弹：flight 秒后落在 pos（落点已经算好散布）
  function G.shell(pos, w, src, flight, from)
    G.fx({ k = "shell", p = pos, t = flight, a = from })
    task.delay(flight, function()
      -- 落下来的方向（客户端土柱往前掀）：从炮位那边、五十多度往下砸
      local bd
      if typeof(from) == "Vector3" then
        local hz = Vector3.new(pos.X - from.X, 0, pos.Z - from.Z)
        if hz.Magnitude > 1 then bd = (hz.Unit + Vector3.new(0, -1.4, 0)).Unit * 100 end
      end
      G.blastDir = bd
      local info = groundInfo(pos)   -- 炮兵、迫击炮的都是榴弹
      if info then info.am = "he" end
      local ok, err = pcall(G.explode, pos, w, src, nil, info)
      G.blastDir = nil
      if not ok then G.reportError("炮弹落地", err) end
    end)
  end

  -- 火箭炮的火箭弹（M270 的 GMLRS，12-11 第七十五包）：从箱口 o 顺着发射箱方向 d0 出去，照 VehDefs.rocketPath 的弧线飞到 tgt——
  --   每步先把位置摆到弧线上、速度设成到下一步位置的差（同 Nuke.lua 的核导弹；弧线、总时间发给客户端 rkPath，客户端照同一个式子画，
  --   不用一帧帧校正），stepShots 接着照速度打射线：打着车、房子、地面照常炸（车按战雷式伤害，地上按材质）。飞完弧线还没碰到东西
  --   （落点按地形高度算，差一点点）就顺着最后的方向接着飞到碰上为止（最多 2 秒）。kind = missile：防空车、C-RAM 的雷达看得见、打得下来
  local VDr = nil
  local function rkStep(s, dt)
    s.age = (s.age or 0) + dt
    if s.rkDone then return false end
    local x0, x1 = (s.age - dt) / s.rkTf, s.age / s.rkTf
    local p0 = VDr.rocketAt(s.rkP, s.rkTf, s.rkXb, math.max(0, x0))
    if x1 >= 1 then
      local _, v1 = VDr.rocketAt(s.rkP, s.rkTf, s.rkXb, 1)
      s.pos, s.vel = p0, v1
      s.rkDone = true
      s.life = s.t + 2
      return false
    end
    local p1 = VDr.rocketAt(s.rkP, s.rkTf, s.rkXb, x1)
    s.pos = p0
    s.vel = (p1 - p0) / math.max(dt, 1e-3)
    return false
  end
  G.rkStep = rkStep   -- 测试用
  function G.mlrsFire(o, d0, tgt, w, src, ignore, byEnt)
    VDr = VDr or require(game:GetService("ReplicatedStorage"):WaitForChild("VehDefs"))
    local P, tf, xb = VDr.rocketPath(o, d0, tgt)
    local _, v0 = VDr.rocketAt(P, tf, xb, 0)
    local s = G.launch({ kind = "missile", pos = o, vel = v0, w = w, src = src, ignore = ignore or {}, life = tf + 2,
      step = rkStep, age = 0, byEnt = byEnt, rkP = P, rkTf = tf, rkXb = xb, rkTgt = tgt })
    G.fx({ k = "rkPath", id = s.id, a = P[1], b = P[2], c = P[3], d = P[4], tf = tf, xb = xb })
    return s
  end

  local function stepShots(dt)
    -- 这一帧在飞的敌方弹药（炮弹扫过它们就打掉）：没有就不查
    local muns = nil
    for _, s in ipairs(shots) do
      if MUN[s.kind] and not s.killed and not (s.w and s.w.nuke) then
        muns = muns or {}
        muns[#muns + 1] = s
      end
    end
    for i = #shots, 1, -1 do
      local s = shots[i]
      s.t += dt
      local done = false
      if s.killed then   -- 被防空车打掉了（G.killShot）：收掉
        done = true
      elseif G.apsCheck and (s.kind == "rocket" or s.kind == "missile") and not s.efp and G.apsCheck(s, dt) then   -- efp：陶 2B 往下打的自锻弹丸，拦不了   -- 被坦克的主动防御打掉了（Aps.lua）
        done = true
      elseif s.step then   -- 自己带导引的弹（机载导弹、制导炸弹、火箭弹）：每步先由它改速度；返回 true 是已经炸了
        G.blastDir = s.vel   -- 导引弹自己引爆时（step 里调 G.explode）爆反按这个来向找块
        local ok, r = pcall(s.step, s, dt)
        G.blastDir = nil
        if not ok then G.reportError("导引", r) done = true elseif r then done = true end
      elseif s.target then   -- 追踪：导弹朝目标拐（过载有限）
        local tg = s.target
        if tg.alive then
          local want = (tg.root.CFrame.Position - s.pos).Unit * s.vel.Magnitude
          s.vel = s.vel:Lerp(want, math.clamp(dt * 3.2, 0, 1))
          if (tg.root.CFrame.Position - s.pos).Magnitude < 12 then
            G.blastDir = s.vel
            G.explode(s.pos, s.w, s.src)
            G.blastDir = nil
            done = true
          end
        end
      end
      -- 炮弹扫过来袭的敌方弹药：打掉（防空车拦截，12-02）——这一发也就没了
      if not done and muns and s.kind == "shell" and s.src and s.src.team then
        local m, mp = munHit(s, s.vel * dt, dt, muns)
        if m and G.killShot(m, mp, s.src) then done = true end
      end
      -- 近炸 / 定时引信的坦克炮弹（12-04 照战雷的弹药：HE-VT、HE-TF——DTB12-125、3OF82、DM11、M1147……）：从敌方飞机 / 直升机旁边
      --   proxAir 格以内飞过就炸（引信的作用半径战雷资料卡上没有，估 3 米多）
      if not done and s.kind == "shell" and s.w and s.w.proxAir and s.src and s.src.team then
        local a, st0 = s.pos, s.vel * dt
        local L = st0.Magnitude
        if L > 1e-3 then
          local u = st0 / L
          for _, x in ipairs(G.ents) do
            if x.alive and x.air and x.root and x.team ~= s.src.team then
              local c = x.root.CFrame.Position
              local tt = math.clamp((c - a):Dot(u), 0, L)
              local pp = a + u * tt
              if (c - pp).Magnitude <= s.w.proxAir + x.root.Size.Magnitude * 0.25 then
                G.blastDir = s.vel
                G.explode(pp, s.w, s.src)
                G.blastDir = nil
                G.proxBursts = (G.proxBursts or 0) + 1   -- 测试用
                done = true
                break
              end
            end
          end
        end
      end
      if not done then
        local step
        if s.xd then   -- 照真弹道飞的航炮弹（Air.lua 的直升机机炮，12-03）：阻力按解析解积分（AirDefs.shellStep），步长大小不影响弹道
          local np, nv = AirDefsX.shellStep(s.pos, s.vel, dt, s.drag, -GRAV.Y * (s.gscale or 1))
          step = np - s.pos
          s.vel = nv
        else
          if s.grav then s.vel += GRAV * (s.gscale or 1) * dt end
          -- 空气阻力（坦克炮弹，Ballistics.lua：a = −k·v·|v|，k 每格）：脱壳穿甲弹每公里掉五六十米 / 秒，破甲弹掉一百多
          if s.drag then s.vel -= s.vel * math.min(0.5, s.drag * s.vel.Magnitude * dt) end
          step = s.vel * dt
        end
        if G.treeSeg and s.kind ~= "grenade" then G.treeSeg(s, s.pos, s.pos + step) end   -- 钢城：炮弹、火箭弹、导弹飞过树干就打断（Trees.lua）
        params.FilterDescendantsInstances = s.ignore or {}
        local res
        if s.kind == "grenade" or not G.castThrough then
          res = workspace:Raycast(s.pos, step, params)
        else   -- 战雷式的车按真外形：命中盒里的空当穿过去（G.castThrough，上面）
          s.wtPend = s.wtPend or {}
          -- 一发弹出错不拖垮整拍（原来报错以后这一拍后面的弹、替身、实体全不走，每拍都卡在同一发上）：这一发收掉、报一次
          local okC, rc = pcall(G.castThrough, s.pos, step, params, s.ignore, s.w, s.wtPend)
          if okC then res = rc else G.reportError("弹道", rc) res = nil s.badCast = true end
        end
        local ricE = res and s.kind == "shell" and not s.ricocheted and res.Instance and G.entOf(res.Instance) or nil
        local RIC = G.Config.Ricochet
        local bounced = false
        -- 战雷式伤害的车（Wt.lua）：炮弹、火箭弹、导弹直接打中——按穿深、角度判跳弹 / 未击穿 / 击穿，里面伤哪个乘员模块
        -- 跳开过的穿甲弹（s.trapOk）照样能再打中（弹跳陷阱：炮盾下沿滑进车顶、首上弹到炮塔座圈、弹到旁边的车）
        local wtE = res and (s.kind == "shell" or s.kind == "rocket" or s.kind == "missile") and (not s.ricocheted or s.trapOk) and res.Instance and G.entOf(res.Instance) or nil
        if wtE and not (wtE.wt and wtE.alive and G.wtShellHit) then wtE = nil end
        if wtE and s.kind == "rocket" and G.kitRocket and G.kitRocket(s, res) then wtE, done = nil, true end   -- 栅栏装甲卡住火箭弹的引信：哑火（Kit.lua）
        local wtR = nil
        if wtE then
          ricE = nil
          local ok, r = pcall(G.wtShellHit, wtE, s, res)
          if not ok then G.reportError("战雷伤害", r) else wtR = r end
        end
        if wtR == "ric" then
          local vd = s.vel.Unit
          local n = res.Normal
          local refl = vd - 2 * vd:Dot(n) * n
          refl = (refl + V((math.random() - 0.5) * 0.16, math.random() * 0.08, (math.random() - 0.5) * 0.16)).Unit
          local keep = (RIC and RIC.keep) or 0.5
          s.vel = refl * s.vel.Magnitude * keep
          s.pos = res.Position + n * 0.5
          s.ricocheted = true
          s.life = s.t + ((RIC and RIC.life) or 1.2)
          -- 弹跳陷阱（用户 12-01 晚「坦克对战机制不够还原」：战雷里跳开的弹接着飞，还能打穿别处）：穿甲弹（动能）跳开以后照样能打中，
          --   穿深按剩下的速度降（德马尔公式：穿深 ∝ 速度^1.43；剩一半速度 → 三成七）；最多跳两次。破甲弹、榴弹跳开是引信没发火 / 擦过去，不再伤
          s.ricN = (s.ricN or 0) + 1
          local am = G.wtAmmoOf and G.wtAmmoOf(s.w)
          s.trapOk = s.kind == "shell" and am ~= nil and am.t == "ke" and s.ricN <= 2
          s.penK = (s.penK or 1) * keep ^ 1.43
          -- 跳开的弹还在这辆车的命中盒里（下一步射线碰不到它的盒子）：记着它，从首上滑开撞到炮塔上的照样算碰到
          if s.wtPend and not table.find(s.wtPend, wtE) then table.insert(s.wtPend, wtE) end
          G.fx({ k = "ricochet", id = s.id, p = s.pos, v = s.vel, n = n })
          G.ricochets = (G.ricochets or 0) + 1
          bounced = true
        elseif wtR then
          -- 这一发打在车上算完了：钢甲上一团火花，溅射照样伤周围的人（不再算这辆车）
          local hs = res.Instance and HitSurf.of(res.Instance, res.Material)
          if hs and HitSurf.METAL[hs] then
            G.fx({ k = "spark", p = res.Position, n = res.Normal, h = hs, s = math.clamp((s.w.cal or 0.25) * 5, 1, 3) })
          end
          -- 溅射出错也要把 wtSkip 放掉：不然这辆车之后再也不掉血
          G.wtSkip = wtE
          -- 打在钢甲上：爆炸带上材质、来向、弹种（客户端画「打在车上」：没有土柱、弹坑；穿甲弹不画爆炸，11-27；火箭弹、导弹按战斗部：rocketAm）
          local mInfo = (hs and HitSurf.METAL[hs]) and { h = hs, d = s.vel.Unit, am = rocketAm(s) } or nil
          local okE, errE = pcall(function()
            if s.kind == "shell" then
              s.w.splashW = s.w.splashW or { dmg = (s.w.dmg or 100) * 0.3, splash = s.w.splash, vs = s.w.vs,
                boom = (s.w.fx == "agun" or s.w.fx == "ac" or s.w.fx == "lmg") and "gun" or "shell", he = s.w }   -- he：原来那一发（超压按它的装药，12-01）
              G.explode(res.Position, s.w.splashW, s.src, (s.w.splash or 6) / 10, mInfo)
            else
              G.explode(res.Position, s.w, s.src, nil, mInfo)
            end
          end)
          G.wtSkip = nil
          if not okE then G.reportError("战雷伤害溅射", errE) end
          done = true
        end
        if ricE and RIC and ricE.alive and RIC.a0[ricE.cat] then
          -- 跳弹（用户：跳弹也做出来）：炮弹打在坦克、装甲车上，入射方向和装甲面的法线夹角越大越容易滑开（a0 度起有可能、a1 度一定）
          local vd = s.vel.Unit
          local ang = math.deg(math.acos(math.clamp(math.abs(vd:Dot(res.Normal)), 0, 1)))
          local k = math.clamp((ang - RIC.a0[ricE.cat]) / math.max(1, RIC.a1[ricE.cat] - RIC.a0[ricE.cat]), 0, 1)
          if k > 0 and math.random() < k then
            local n = res.Normal
            local refl = vd - 2 * vd:Dot(n) * n
            refl = (refl + V((math.random() - 0.5) * 0.16, math.random() * 0.08, (math.random() - 0.5) * 0.16)).Unit
            s.vel = refl * s.vel.Magnitude * RIC.keep
            s.pos = res.Position + n * 0.5
            s.ricocheted = true
            s.life = s.t + RIC.life
            if RIC.dmg > 0 then G.damageEnt(ricE, s.w.dmg * RIC.dmg, s.src) end
            G.fx({ k = "ricochet", id = s.id, p = s.pos, v = s.vel, n = n })
            local P = s.src and s.src.P
            if P and P.pl then G.msg(P.pl, "ric", "hit.ric") end
            local D = ricE.driver
            if D and D.pl then G.msg(D.pl, "ric", "hit.ricIn") end
            G.ricochets = (G.ricochets or 0) + 1   -- 测试用
            bounced = true
          end
        end
        if bounced or done then
          -- 刚跳开：位置、速度上面已经改好了（或者战雷式伤害那边已经算完了这一发）
        elseif res and s.ricocheted then   -- 跳开过的弹：再碰到东西就没了（不炸、不伤），碰的地方迸一点火星
          G.fx({ k = "spark", p = res.Position, n = res.Normal, h = "m", s = 1 })
          done = true
        elseif res and s.kind == "shell" then   -- 炮弹：直接命中算足伤害，再炸一圈（三成）
          if s.w.smokeShell and G.smokeAt then G.smokeAt(res.Position, s.w.smokeShell) end   -- 烟幕弹（12-04 照战雷：M416、3D3、XM410E1）：落点起一团烟
          local hitE = res.Instance and G.eraShell and G.entOf(res.Instance)
          local ek = hitE and G.eraShell(hitE, s, res.Position)   -- 重型爆反挡穿甲弹（Era.lua）
          if ek then G.dmgK = { [hitE] = ek } end
          if res.Instance and not airOneShot(s, res.Instance) then hitThing(res.Instance, s.w, s.w.dmg, s.src, 1, res.Position) end
          -- 炮弹、航炮直接打在车、船、飞机上：钢甲上迸一团白热的火花（客户端 Fx 的 spark；大小按口径：坦克炮 2 倍，航炮 1.25 倍）
          local hs = res.Instance and HitSurf.of(res.Instance, res.Material)
          if hs and HitSurf.METAL[hs] then
            G.fx({ k = "spark", p = res.Position, n = res.Normal, h = hs, s = math.clamp((s.w.cal or 0.25) * 5, 1, 3) })
          end
          s.w.splashW = s.w.splashW or { dmg = s.w.dmg * 0.3, splash = s.w.splash, vs = s.w.vs, tb = s.w.tb,
            boom = (s.w.fx == "agun" or s.w.fx == "ac" or s.w.fx == "lmg") and "gun" or "shell", he = s.w }   -- 航炮、高炮、小口径：小火光；坦克、舰炮：炮弹（he：超压按原来那一发的装药）
          -- 打在地上 / 房子上（不是钢甲）：用户 11-25「炮弹和导弹 子弹击中地面 不同角度不同材质不同弹种有不同效果」——
          --   穿甲弹（动能弹，s.cls = ap）不炸：客户端 gimp 按材质、入射角掀土 / 迸火星；榴弹、破甲弹照样炸，爆炸带上材质和来向
          local ground = not (hs and HitSurf.METAL[hs])
          if ground and s.cls == "ap" then
            G.fx({ k = "gimp", p = res.Position, n = res.Normal, d = s.vel.Unit, h = hs or "d", c = "ap", s = math.clamp((s.w.cal or 0.25) * 5, 1, 3) })
            local wq = s.w.splashQ
            if not wq then
              wq = table.clone(s.w.splashW)
              wq.noFx = true
              s.w.splashQ = wq
            end
            G.explode(res.Position, wq, s.src, (s.w.splash or 6) / 10)
          else
            G.explode(res.Position, s.w.splashW, s.src, (s.w.splash or 6) / 10, { h = hs or "d", d = s.vel.Unit, am = s.cls })   -- 钢甲上也带（11-27）
          end
          if ek then G.dmgK = nil end
          done = true
        elseif res and s.kind == "rocket" and G.kitRocket and G.kitRocket(s, res) then
          -- 火箭弹打在坦克的栅栏装甲上、引信被卡坏：哑火（Kit.lua），不炸
          done = true
        elseif res and s.kind ~= "grenade" then
          -- 火箭弹、导弹：爆反按来向找块，这一发的爆炸和直接命中都按它打折（G.dmgK 在两下之间都留着）
          local m = G.eraBlast and G.eraBlast(res.Position, s.w, s.vel)
          if m then G.dmgK = m end
          if res.Instance then airOneShot(s, res.Instance) end   -- 反坦克导弹 / 火箭弹直接打中飞机、直升机：一发打下来（上面 airOneShot）
          local hs2 = res.Instance and HitSurf.of(res.Instance, res.Material)
          -- 按材质、来向、战斗部画（钢甲上也带：客户端画打在车上的那一套）；11-27 审查 10：带上弹种（rocketAm）——炮射导弹、反坦克导弹、
          --   火箭筒这些破甲战斗部的客户端按破甲弹画，原来一律画成榴弹
          local amR = rocketAm(s)
          local info = hs2 and { h = hs2, d = s.vel.Unit, am = amR } or nil
          if not info and amR then
            info = groundInfo(res.Position) or {}
            info.am = amR
          end
          G.explode(res.Position, s.w, s.src, nil, info)
          if res.Instance and s.kind == "rocket" then hitThing(res.Instance, s.w, s.w.dmg * 0.3, s.src) end   -- 直接命中多一点
          if m then G.dmgK = nil end
          done = true
        elseif res and s.kind == "grenade" then   -- 手雷：落地弹一下、滚一点，等引信
          s.pos = res.Position + res.Normal * 0.6
          s.vel = (s.vel - 1.6 * s.vel:Dot(res.Normal) * res.Normal) * 0.35
        else
          s.pos += step
        end
        if not done and s.fuse and s.t >= s.fuse then
          G.explode(s.pos, s.w, s.src)
          done = true
        end
        -- 炮弹飞出地图、钻到地底下（射线漏掉的）：收掉——11-26 炮弹改成飞到落地（life 60 秒），别在界外一直飞
        if not done and s.kind == "shell" then
          local rx, rz, zn = s.pos.X, s.pos.Z, "battle"
          if Map.Zones then rx, rz, zn = Map.Zones.rel(s.pos.X, s.pos.Z) end
          local lim = (Map.Zones and Map.Zones.land(zn, Map) or Map.R or 12288) * 1.3   -- 地形范围再往外三成（再往外没有地可落；训练场按它自己的）
          if math.abs(rx) > lim or math.abs(rz) > lim or s.pos.Y < Map.height(s.pos.X, s.pos.Z) - 40 then done = true end
        end
        if not done and (s.t > (s.life or 8) or (s.pos.Y < -1.5 and Map.height(s.pos.X, s.pos.Z) < -1.5)) then   -- 掉进海里：水面上溅起水花（海加深以后不能等沉到海底）
          if s.kind ~= "grenade" then G.fx({ k = "splash", p = V(s.pos.X, 0, s.pos.Z) }) end
          done = true
        end
      end
      if s.badCast then done = true end   -- 这一发的射线出错（上面 pcall 接住的）：收掉
      if done then
        s.gone = true
        table.remove(shots, i)
        G.fx({ k = "shotEnd", id = s.id })
      end
    end
    for n, px in pairs(proxies) do   -- 地空导弹的替身目标跟着那发弹走
      local s = px.shot
      if s.killed or s.gone then
        px.alive = false
        proxies[n] = nil
      else
        px.root.CFrame = CFrame.new(s.pos)
        px.vel = s.vel
      end
    end
  end

  function G.entsStep(dt)
    stepShots(dt)
    for _, e in ipairs(table.clone(ents)) do
      if e.alive and e.step then G.try("实体 " .. e.kind, e.step, e, dt) end
    end
  end

  -- 圈里的机器人、地面载具（占领用）：返回攻方数、守方数
  function G.countAt(x, z, y, r)
    local a, d = 0, 0
    local r2 = r * r
    for _, e in ipairs(ents) do
      if e.alive and e.counts and not e.air and not e.sea then
        local p = e.root.CFrame.Position
        local dx, dz = p.X - x, p.Z - z
        if dx * dx + dz * dz < r2 and math.abs(p.Y - y) < 45 then
          if e.team == "atk" then a += (e.counts or 1) else d += (e.counts or 1) end
        end
      end
    end
    return a, d
  end
end

return Ents

--!native
--!optimize 2
-- 全面大战场（客户端）——别的飞机（别人开的、电脑开的，敌我都算）的发动机声（B 第八十包；用户 12-11「按照你的想法 让这个游戏更好」「真实度更高」）
--   原来只有自己开的飞机有发动机声（Fly.lua 的 engSnd，不分方位），别的飞机从头顶飞过去一点声音都没有。现在：
--   · 喷气机：喷气发动机的轰鸣，油门越大越响越尖，开加力再响一截；直升机：旋翼声，转速掉了音调往下走；螺旋桨的（MQ-9、攻击-2）：低沉的嗡嗡声
--   · 声速（340 米 / 秒）：这一刻听到的，是飞机几秒前在那儿发出来的。每架飞机记十几秒的位置，解出「从那儿走到我耳朵正好花了这么久」的那一点，
--     声源就放在那一点——飞机从头顶过去，声音像是从它屁股后面追着来；一公里外的晚三秒才听见；超音速冲过来的先看见、过去了才轰地一下听见
--   · 多普勒：按那一刻飞机（还有自己）的速度在连线上的分量——迎面来音调高、飞走了往下沉。真的变得太狠（喷气机迎面能高三四倍），
--     取 0.35 次方、夹在 0.65～1.7 倍之间
--   · 远处的高音被空气吃掉：均衡器按声源的距离削高频、中频
--   · 刚开始画的飞机（之前早就在飞，比如从远处飞进来）：当它之前照最早那一段的速度直着飞，照样解得出声源——不会刚出现时哑几秒
--   · 发动机打坏 / 没油 / 关车：照停之前的声音，几秒里音量和音调一起往下掉（转速慢慢停下来）
--   · 同时最多 8 架出声（挑听着最响的）；喷气机 3 公里、直升机 2.5、螺旋桨 1.8 公里以内才挂上声音，走远一点才拆
--   Fly.lua 的 viewKind.air.step 每帧调 G.airSoundStep(v, own, dead, c) 记位置和油门；init.client 每帧最后一步 G.stepAirSound(dt) 摆声源、调音量音高
local RS = game:GetService("ReplicatedStorage")

local AirSound = {}

function AirSound.init(G)
  local AD = require(RS:WaitForChild("AirDefs"))
  local clamp = math.clamp
  local C = 340 * AD.M        -- 声速（格 / 秒）
  local DT_S = 0.05           -- 位置每 0.05 秒记一个
  local NH = 280              -- 记 14 秒（3 公里外的声音要走 8.8 秒）
  local MAXN = 8              -- 同时最多几架出声
  local GAIN = 0.75
  -- 声音的样子：SoundLib 的键、开始衰减 / 衰减到没有的距离（格）、进多近挂上 / 出多远拆、音量、音高的倍数
  local KIND = {
    jet = { key = "jetEngine", min = 220, max = 8400, on = 8400, off = 9200, vol = 1, pitch = 1 },
    heli = { key = "heliRotor", min = 170, max = 7000, on = 7000, off = 7700, vol = 1.1, pitch = 1 },
    prop = { key = "jetEngine", min = 120, max = 5000, on = 5000, off = 5600, vol = 0.75, pitch = 0.55 },
  }
  -- 第一百零三包（12-27「音效做到极致」）：载上了 EngineSnd 那套就按层来——主层（r.snd）+ 两三条副层（r.sub）：
  --   喷气机：屁股后面是低沉的轰鸣（jetBody + 加力的 jetLow），冲着你来的时候是压气机的尖啸（turbine）、轰鸣小一截，飞过头顶那一下由尖转沉（真的喷气机就是这样）；
  --     一公里半外只剩一团隆隆声（jetRumble）；直升机：按桨叶片数 × 转速放的拍打声（多片桨叠两份）+ 近处的涡轮声；螺旋桨的：活塞机的嗡嗡声
  --   主层还是照下面那套算声速延迟、多普勒、远处削高音；副层跟着它走
  local MAIN = { jet = "jetBody", heli = "hueyLoop", prop = "engGas" }
  local SUB = { jet = { "turbine", "jetRumble", "jetLow" }, heli = { "turbine" }, prop = {} }
  local LV = { jet = -14.5, heli = -15, prop = -20 }   -- 主层在 min 距离以内的响度
  local function layered(kind) return G.engHas ~= nil and G.engHas(MAIN[kind]) end

  local recs = {}   -- [飞机的 view] = 记录
  local folder = nil
  local function holder()
    if folder and folder.Parent then return folder end
    folder = Instance.new("Folder")
    folder.Name = "AirSound"
    folder.Parent = workspace
    return folder
  end
  local function kindOf(d)
    if d and (d.rotor or d.kind == "heli") then return "heli" end
    if d and d.prop then return "prop" end
    return "jet"
  end
  local function dropSound(r)
    if r.part then r.part:Destroy() end
    r.part, r.snd, r.eq, r.sub, r.rot, r.lay, r.main, r.eq2 = nil, nil, nil, nil, nil, nil, nil, nil
  end

  -- 每架别人的飞机每帧（Fly.lua viewKind.air.step）：记位置（0.05 秒一个）、油门、转速、发动机死没死
  function G.airSoundStep(v, own, dead, c)
    local r = recs[v]
    if own then   -- 自己开 / 坐着的：Fly.lua 自己的发动机声管
      if r then
        dropSound(r)
        recs[v] = nil
      end
      return
    end
    local now = os.clock()
    local pos = v.cf and v.cf.Position
    if not pos then return end
    if not r then
      r = { v = v, t = table.create(NH, 0), p = table.create(NH, Vector3.zero), head = 0, n = 0, lastT = -1, kind = kindOf(v.def), fade = 0, born = now }
      recs[v] = r
    end
    r.seen, r.dead, r.cur = now, dead == true, pos
    r.thr, r.rpm = (c and c.thr) or 0, (c and c.rpm) or 0
    -- 刚开始画的头零点几秒画面还停在第一个快照上（G.follow 的插值要等第二个快照）：这几帧不记，不然像是它先在原地停了一下
    if now - r.born >= 0.35 and now - r.lastT >= DT_S then
      -- 一下挪得太远（重生、传送）：以前的位置不算了
      if r.n > 0 and (pos - r.p[r.head]).Magnitude > math.max(600, 2 * C * (now - r.lastT)) then r.n = 0 end
      r.lastT = now
      r.head = r.head % NH + 1
      r.t[r.head], r.p[r.head] = now, pos
      if r.n < NH then r.n += 1 end
    end
  end

  -- 这一刻到我耳朵的声音是哪一刻、在哪儿发的：g(t) = 声速 × (现在 − t) − |位置(t) − 我|，从最新往前找第一个 g ≥ 0，两点之间插值。
  --   比声速慢的飞机 g 往前单调增，一定找得到；超音速冲着我来的还没追上：找不到——这时候听不见。返回 声源位置、那一刻的速度、晚了几秒
  local function solve(r, L, now)
    local prevT, prevP = now, r.cur
    local gPrev = -(prevP - L).Magnitude
    local i = r.head
    for _ = 1, r.n do
      local t, p = r.t[i], r.p[i]
      local g = C * (now - t) - (p - L).Magnitude
      if g >= 0 then
        local f = g / math.max(g - gPrev, 1e-6)
        local dtS = prevT - t
        local vel = (dtS > 0.02) and (prevP - p) / dtS or ((r.v.fl and r.v.fl.vel) or Vector3.zero)
        return p:Lerp(prevP, f), vel, (now - t) - dtS * f
      end
      prevT, prevP, gPrev = t, p, g
      i = (i - 2) % NH + 1
    end
    -- 记的位置还不够早（刚开始画这架飞机，它之前早就在飞）：当它之前照最早那一段的速度直着飞过来。
    --   最早那一点 p0（A 秒前）、往前再推 τ 秒：声速 × (A + τ) = |p0 − v0 τ − 我|，两边平方解二次方程，取最小的正根。
    --   超音速冲过来的（a < 0）这时候没有正根：照样听不见
    if r.n > 0 then
      local i0 = (r.head - r.n) % NH + 1
      local t0, p0 = r.t[i0], r.p[i0]
      local v0 = r.v.fl and r.v.fl.vel   -- 快照算的速度（服务器那边真的速度）
      if not v0 and r.n >= 2 then   -- 没有的话：最早到最新这一段的平均
        local dk = r.t[r.head] - t0
        if dk > 0.1 then v0 = (r.p[r.head] - p0) / dk end
      end
      v0 = v0 or Vector3.zero
      local A = now - t0
      local w = p0 - L
      local a = C * C - v0:Dot(v0)
      local b = 2 * (C * C * A + w:Dot(v0))
      local c = C * C * A * A - w:Dot(w)
      local tau = nil
      if math.abs(a) < 1e-6 then
        if b > 0 then tau = -c / b end
      else
        local disc = b * b - 4 * a * c
        if disc >= 0 then
          local sq = math.sqrt(disc)
          local x1, x2 = (-b - sq) / (2 * a), (-b + sq) / (2 * a)
          local lo, hi = math.min(x1, x2), math.max(x1, x2)
          tau = (lo >= 0 and lo) or (hi >= 0 and hi) or nil
        end
      end
      if tau and tau <= 20 then return p0 - v0 * tau, v0, A + tau end
    end
    return nil
  end

  -- 发动机这一刻：音量（0～1.2）、音高（倍）
  local function engine(r)
    if r.kind == "heli" then
      local k = clamp((r.rpm or 0) / 100, 0, 1.1)
      if k < 0.05 then return 0, 0.6 end
      return 0.55 + 0.3 * k, 0.6 + 0.4 * k
    end
    local tq = clamp((r.thr or 0) / 100, 0, 1.3)
    if tq < 0.01 then return 0, 0.75 end
    if r.kind == "prop" then return 0.45 + 0.35 * math.min(tq, 1), 0.85 + 0.3 * math.min(tq, 1) end
    local ab = math.max(0, tq - 1) / 0.3   -- 加力（油门 100～130）
    return 0.5 + 0.4 * math.min(tq, 1) + 0.3 * ab, 0.75 + 0.4 * math.min(tq, 1) + 0.08 * ab
  end

  local Lp, Lv = nil, Vector3.zero   -- 听的人（镜头）上一帧的位置、速度
  local stat = { n = 0, cand = 0 }

  function G.stepAirSound(dt)
    local now = os.clock()
    local cam = workspace.CurrentCamera
    if not cam then return end
    local L = cam.CFrame.Position
    if Lp and dt and dt > 0 then
      local mv = L - Lp
      if mv.Magnitude > 600 then Lv = Vector3.zero else Lv = Lv:Lerp(mv / dt, 1 - math.exp(-dt * 6)) end
    end
    Lp = L
    local cand = {}
    for v, r in pairs(recs) do
      local K = KIND[r.kind]
      if now - (r.seen or 0) > 0.6 then   -- 这架不再画了（打下来了、被收走了、出了视野）：声音拆掉
        dropSound(r)
        recs[v] = nil
      else
        local vol, pitch = engine(r)
        -- 发动机停了（打坏、没油、关车：Fly.lua 这时把油门记成 0）：照停之前的声音，音量和音调几秒里一起往下掉（转速慢慢停下来），不是一下没声
        local running = vol > 0 and not r.dead
        if running then r.lastV, r.lastP = vol, pitch end
        r.fade = r.fade + ((running and 1 or 0) - r.fade) * math.min(1, dt * (running and 2.5 or (r.dead and 0.7 or 1.2)))
        if not running then vol, pitch = r.lastV or 0, (r.lastP or 1) * (0.55 + 0.45 * r.fade) end
        local curD = (r.cur - L).Magnitude
        if curD > (r.snd and K.off or K.on) or (r.fade < 0.01 and not running) then
          if r.snd then dropSound(r) end
          r.out = nil
        else
          local pe, vel, delay = solve(r, L, now)
          r.pe, r.vel, r.delay, r.vol0, r.pitch0 = pe, vel, delay, vol, pitch
          local de = pe and (pe - L).Magnitude or curD
          r.de = de
          r.loud = pe and (vol * K.vol * r.fade * K.min / math.max(de, K.min)) or 0
          table.insert(cand, r)
        end
      end
    end
    table.sort(cand, function(a, b) return a.loud > b.loud end)
    stat.cand = #cand
    local n = 0
    for i, r in ipairs(cand) do
      local K = KIND[r.kind]
      if i > MAXN then
        if r.snd then dropSound(r) end
      else
        if r.snd and not r.lay and layered(r.kind) then dropSound(r) end   -- 新录音载上了：换过来
        local lay = not r.snd and layered(r.kind)
        if not r.snd and (r.retryT or 0) <= now and G.realLoop and not lay and not (G.realSound and G.realSound(K.key)) then
          r.retryT = now + 2   -- 录音还没载上（开局在后台下）：两秒后再看
        elseif not r.snd and (r.retryT or 0) <= now and G.realLoop then
          local part = Instance.new("Part")
          part.Name = "AirEngine"
          part.Anchored, part.CanCollide, part.CanQuery, part.CanTouch, part.CastShadow = true, false, false, false, false
          part.Transparency, part.Size = 1, Vector3.new(1, 1, 1)
          part.CFrame = CFrame.new(r.pe or r.cur)
          part.Parent = holder()
          local snd = nil
          if lay then
            if r.kind == "heli" then
              r.rot = {}
              if G.rotorLayers(r.rot, part, nil, r.v.def or {}, function(a)
                a.s.RollOffMode = Enum.RollOffMode.InverseTapered
                a.s.RollOffMinDistance, a.s.RollOffMaxDistance = K.min, K.max
              end) then snd = r.rot.hu.s end
            else
              r.main = G.engLoop(MAIN[r.kind], part, nil, math.random() * 0.7)
              snd = r.main and r.main.s
            end
            if snd then
              r.lay, r.sub = true, {}
              for _, k in ipairs(SUB[r.kind]) do
                local l = G.engLoop(k, part, nil, math.random() * 0.7)
                if l then
                  l.s.RollOffMode = Enum.RollOffMode.InverseTapered
                  l.s.RollOffMinDistance, l.s.RollOffMaxDistance = (k == "jetRumble") and K.min * 1.5 or K.min, (k == "turbine") and 2600 or K.max
                  r.sub[k] = l
                end
              end
            end
          else
            snd = G.realLoop(K.key, part)
          end
          if snd then
            snd.Volume = 0
            snd.RollOffMode = Enum.RollOffMode.InverseTapered
            snd.RollOffMinDistance, snd.RollOffMaxDistance = K.min, K.max
            if not lay then pcall(function() snd.TimePosition = math.random() * 2 end) end   -- 几架同型号的别齐着响
            local eq = Instance.new("EqualizerSoundEffect")
            eq.LowGain, eq.MidGain, eq.HighGain = 0, -2, -8
            eq.Parent = snd
            r.part, r.snd, r.eq = part, snd, eq
            r.eq2 = nil
            if r.rot and r.rot.hu2 then   -- 多片桨叠的第二份：一样削高音
              r.eq2 = eq:Clone()
              r.eq2.Parent = r.rot.hu2.s
            end
            r.pitchS = nil
          else
            part:Destroy()
            r.retryT = now + 2   -- 录音还没载上：两秒后再试
          end
        end
        if r.snd then
          n += 1
          if r.pe then
            r.part.CFrame = CFrame.new(r.pe)
            -- 多普勒：声源往我这边的速度 vs、我往声源那边的速度 vl
            local u = L - r.pe
            local d = u.Magnitude
            local dop = 1
            if d > 1 then
              u = u / d
              local vs = math.min(r.vel:Dot(u), C * 0.92)
              local vl = math.max(Lv:Dot(-u), -C * 0.9)
              dop = clamp(((C + vl) / (C - vs)) ^ 0.35, 0.65, 1.7)
            end
            r.dop = dop
            local want = r.pitch0 * K.pitch * dop
            r.pitchS = r.pitchS and (r.pitchS + (want - r.pitchS) * math.min(1, dt * 8)) or want
            local dM = d / AD.M
            if r.lay then
              local lv = G.engLv
              local dk = G.duckK and G.duckK() or 1
              local vm = r.vel.Magnitude
              local front = (d > 1 and vm > 30) and r.vel:Dot(u) / vm or 0   -- 1 冲着我来、−1 屁股对着我
              local n1 = clamp(r.vol0, 0, 1.25) * r.fade * dk
              if r.kind == "heli" then
                G.rotorSet(r.rot, lv(LV.heli) * (0.55 + 0.55 * n1) * r.fade * dk, clamp(r.pitchS, 0.3, 1.7), now)
                local tb = r.sub.turbine
                if tb then tb.set(lv(-27) * n1, 0.9 * r.pitchS) end
              else
                local ab = r.kind == "jet" and clamp((r.vol0 - 0.9) / 0.3, 0, 1) or 0
                local rear = clamp(0.5 - 0.5 * front, 0, 1)
                r.main.set(lv(LV[r.kind]) * n1 * (0.42 + 0.72 * rear) * (1 + 0.35 * ab), (r.kind == "jet" and 0.86 or 0.8) * r.pitchS)
                local tb, rb, lw = r.sub.turbine, r.sub.jetRumble, r.sub.jetLow
                if tb then tb.set(lv(-20) * n1 * clamp(0.25 + 0.75 * front, 0.12, 1), 0.82 * r.pitchS) end
                if rb then rb.set(lv(-17) * n1 * clamp((dM - 300) / 1200, 0.12, 1) * (0.6 + 0.4 * rear), 0.95 * r.pitchS) end
                if lw then lw.set(lv(-12) * r.fade * dk * ab * (0.35 + 0.65 * rear), 0.95 * r.pitchS) end
              end
            else
            r.snd.PlaybackSpeed = r.pitchS
            r.snd.Volume = r.vol0 * K.vol * r.fade * GAIN
            end
            r.eq.HighGain = -8 - math.min(22, dM / 130)   -- 一公里削到 −16 分贝，三公里到底（−30）
            r.eq.MidGain = -2 - math.min(9, dM / 380)
            if r.eq2 then r.eq2.HighGain, r.eq2.MidGain = r.eq.HighGain, r.eq.MidGain end
          else
            r.snd.Volume = 0   -- 超音速冲过来的：声音还没到
            if r.main then r.main.v = 0 end
            if r.sub then for _, l in pairs(r.sub) do l.set(0) end end
            if r.rot and r.rot.hu2 then r.rot.hu2.s.Volume = 0 r.rot.hu.v = 0 end
          end
        end
      end
    end
    stat.n = n
  end

  -- 测试用
  function G.airSoundState()
    local out = { n = stat.n, cand = stat.cand, list = {} }
    for v, r in pairs(recs) do
      out.list[#out.list + 1] = { v = v, id = v.id, kind = r.kind, playing = r.snd ~= nil, pe = r.pe, cur = r.cur, delay = r.delay, de = r.de, dop = r.dop,
        vol = r.snd and r.snd.Volume or 0, speed = r.snd and r.snd.PlaybackSpeed or 0, high = r.eq and r.eq.HighGain or nil, fade = r.fade,
        roll = r.snd and { r.snd.RollOffMode, r.snd.RollOffMinDistance, r.snd.RollOffMaxDistance } or nil, part = r.part }
    end
    return out
  end
  G.airSoundSpeed = C
end

return AirSound

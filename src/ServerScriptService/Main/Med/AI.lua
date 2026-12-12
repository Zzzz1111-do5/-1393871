--!optimize 2
-- 「铁冠」服务器：电脑将领（每秒想一次）。
--   弓手：站在自己步兵线后面放箭，射程外就往前挪到射程、不越过步兵线；敌人贴上来就往后撤。
--   步兵：弓箭占优时先原地等对面挨箭；对面逼近或者弓箭不占优就整条线压上去，每个兵团找横向最近的敌兵团打。
--   矛兵：对面骑兵冲过来时原地正面迎着（自动蹲下顶矛）。
--   骑兵：先绕到侧翼；对面弓手没人护着就冲弓手，对面步兵跟我方步兵绞在一起了就冲它的侧后；冲进去打一阵（12 秒）退出来重整再冲。
--   主帅：待在中军后面 40 米；敌人摸到跟前就亲自上。
local AI = {}

function AI.init(S)
  local D = S.D
  local M = D.M
  local sqrt, abs, min, random = math.sqrt, math.abs, math.min, math.random
  local mem = {}   -- [兵团 id] = 记的东西（骑兵冲锋阶段……）

  local function alive(u) return u.alive > 0 and u.state ~= "rout" and u.state ~= "gone" end

  function S.aiStep(side, level)
    level = level or 1
    local mine, foes = {}, {}
    for _, u in ipairs(S.units) do
      if alive(u) then
        if u.side == side then mine[#mine + 1] = u else foes[#foes + 1] = u end
      end
    end
    if #mine == 0 or #foes == 0 then return end
    local fx, fz, n = 0, 0, 0
    for _, u in ipairs(foes) do
      local cx, cz = S.center(u)
      fx, fz, n = fx + cx, fz + cz, n + 1
    end
    fx, fz = fx / n, fz / n
    local mx, mz, mn = 0, 0, 0
    local myArch, foeArch = 0, 0
    local frontZ = nil   -- 我方步兵线离敌人最近的那一排（沿南北）
    local toward = (side == 1) and -1 or 1   -- 往敌人去是 z 变小（一方）还是变大
    for _, u in ipairs(mine) do
      local cx, cz = S.center(u)
      mx, mz, mn = mx + cx, mz + cz, mn + 1
      if u.def.weapon == "bow" then myArch = myArch + u.alive end
      if not u.def.mounted and u.def.weapon ~= "bow" then
        if not frontZ or (cz - frontZ) * toward > 0 then frontZ = cz end
      end
    end
    for _, u in ipairs(foes) do
      if u.def.weapon == "bow" then foeArch = foeArch + u.alive end
    end
    mx, mz = mx / mn, mz / mn
    local closest = math.huge
    for _, u in ipairs(foes) do
      local _, cz = S.center(u)
      closest = min(closest, abs(cz - (frontZ or mz)))
    end
    local archAdv = myArch > foeArch * 1.15
    -- 等多久再压上去：弓箭占优就多等等（难度高的电脑更沉得住气）
    local waitT = archAdv and (100 + 40 * level) or 25
    local advance = (S.t > waitT) or (closest < 75 * M) or (not archAdv and S.t > 15)

    local function nearestFoe(u, filter)
      local cx, cz = S.center(u)
      local best, bd = nil, math.huge
      for _, f in ipairs(foes) do
        if not filter or filter(f) then
          local x, z = S.center(f)
          local d = (x - cx) ^ 2 + (z - cz) ^ 2
          if d < bd then best, bd = f, d end
        end
      end
      return best, sqrt(bd)
    end

    for _, u in ipairs(mine) do
      local m = mem[u.id] or {}
      mem[u.id] = m
      local def = u.def
      local cx, cz = S.center(u)
      if def.weapon == "bow" then
        local t, d = nearestFoe(u)
        -- 敌人贴上来了（30 米）：往后撤到步兵线后面
        if t and d < 30 * M and u.state ~= "melee" then
          S.order(side, { u.id }, { k = "move", x = cx, z = cz - toward * 40 * M, dir = u.dir, run = true })
        elseif u.ammo > 0 and t then
          if d <= def.range * M * 0.95 then
            if u.order.k ~= "attack" or u.order.target ~= t.id then
              S.order(side, { u.id }, { k = "attack", target = t.id })
            end
          else
            -- 往前挪到射程，但不越过步兵线前 15 米
            local tx, tz = S.center(t)
            local dx, dz = tx - cx, tz - cz
            local dd = sqrt(dx * dx + dz * dz)
            local step = min(dd - def.range * M * 0.85, 60 * M)
            local nx, nz = cx + dx / dd * step, cz + dz / dd * step
            if frontZ and (nz - frontZ) * toward > 15 * M then nz = frontZ + toward * 15 * M end
            if u.order.k ~= "move" or abs((u.order.z or 0) - nz) > 10 * M then
              S.order(side, { u.id }, { k = "move", x = nx, z = nz, dir = S.angOf(dx, dz) })
            end
          end
        elseif t and d < 25 * M then
          S.order(side, { u.id }, { k = "attack", target = t.id })
        end
      elseif def.mounted and not def.general then
        -- 骑兵
        m.phase = m.phase or "flank"
        local target
        -- 首选：没人护的弓手
        for _, f in ipairs(foes) do
          if f.def.weapon == "bow" then
            local x, z = S.center(f)
            local guarded = false
            for _, g in ipairs(foes) do
              if g ~= f and g.def.weapon ~= "bow" then
                local gx, gz = S.center(g)
                if (gx - x) ^ 2 + (gz - z) ^ 2 < (35 * M) ^ 2 then guarded = true end
              end
            end
            if not guarded then target = f break end
          end
        end
        -- 其次：在跟我方步兵打的敌步兵（冲它侧后）
        if not target then
          for _, f in ipairs(foes) do
            if f.state == "melee" and not f.def.mounted and (f.def.antiCav or 0) == 0 then target = f break end
          end
        end
        if not target and advance then
          for _, f in ipairs(foes) do
            if f.state == "melee" and not f.def.mounted then target = f break end
          end
        end
        if m.phase == "charge" then
          if u.state == "melee" then
            m.meleeT = (m.meleeT or 0) + 1
            if m.meleeT > 12 + random(0, 4) and u.alive / u.n0 > 0.3 then
              -- 打一阵退出来：往自己这边退 60 米重整
              m.phase = "reform"
              m.meleeT = 0
              S.order(side, { u.id }, { k = "move", x = cx, z = cz - toward * 60 * M, dir = u.dir, run = true })
            end
          elseif u.order.k ~= "attack" then
            m.phase = "flank"
          end
        elseif m.phase == "reform" then
          if u.order.k == "hold" then m.phase = "flank" end
        elseif target then
          -- 先绕到目标的侧面（离它横向 70 米、纵向平齐），再冲
          local tx, tz = S.center(target)
          local sideSign = (cx < tx) and -1 or 1
          local wx, wz = tx + sideSign * 70 * M, tz
          local dw = sqrt((wx - cx) ^ 2 + (wz - cz) ^ 2)
          if m.phase == "flank" and dw > 30 * M and sqrt((tx - cx) ^ 2 + (tz - cz) ^ 2) > 60 * M then
            if u.order.k ~= "move" or abs((u.order.x or 0) - wx) > 20 * M then
              S.order(side, { u.id }, { k = "move", x = wx, z = wz, run = true })
            end
          else
            m.phase = "charge"
            m.meleeT = 0
            S.order(side, { u.id }, { k = "attack", target = target.id, run = true })
          end
        end
      elseif def.general then
        -- 主帅：中军后面
        local t, d = nearestFoe(u)
        if t and d < 30 * M then
          if u.order.k ~= "attack" then S.order(side, { u.id }, { k = "attack", target = t.id, run = true }) end
        else
          local gx, gz = mx, (frontZ or mz) - toward * 40 * M
          if (gx - cx) ^ 2 + (gz - cz) ^ 2 > (25 * M) ^ 2 and u.order.k ~= "move" then
            S.order(side, { u.id }, { k = "move", x = gx, z = gz, dir = u.dir })
          end
        end
      else
        -- 步兵
        -- 矛兵：骑兵冲过来就停下转过去迎着
        local cav, dcav = nearestFoe(u, function(f) return f.def.mounted and f.running end)
        if def.antiCav > 0 and cav and dcav < 70 * M and u.state ~= "melee" then
          local tx, tz = S.center(cav)
          local want = S.angOf(tx - cx, tz - cz)
          if u.order.k ~= "hold" or abs(S.wrap(u.dir - want)) > 0.5 then
            S.order(side, { u.id }, { k = "move", x = cx, z = cz, dir = want })
          end
        elseif advance then
          -- 找横向最近的敌兵团（同一条线上一对一）
          local best, bd = nil, math.huge
          for _, f in ipairs(foes) do
            local x, z = S.center(f)
            local d = abs(x - cx) * 1.6 + abs(z - cz) * 0.6
            if f.def.weapon == "bow" then d = d * 1.3 end
            if d < bd then best, bd = f, d end
          end
          if best and (u.order.k ~= "attack" or u.order.target ~= best.id) and u.state ~= "melee" then
            local tx, tz = S.center(best)
            local dist = sqrt((tx - cx) ^ 2 + (tz - cz) ^ 2)
            S.order(side, { u.id }, { k = "attack", target = best.id, run = dist < 45 * M })
          end
        end
      end
    end
  end
end

return AI

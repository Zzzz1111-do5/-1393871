-- 装甲按真外形（12-01，用户「把123做掉」的 1、2：炮弹打在车的真外形上、装甲是一块块斜着的板）：快测，不开服（一两秒）：
--   python3 tools/mock/run.py tools/mock/armorshape.lua [v]（v：每辆车的平衡表全打出来）
--   ① 科技树里每一辆地面车都有外形（ArmorMeta 拟合的，模型对不上的按型号表参数化），车体、炮塔都打得着
--   ② 命中盒里的空当打不着：车体顶上炮塔旁边（Root 顶上两个角那一条）、首上前面（车头上方那一条）
--   ③ 平着正对打（正面 / 侧面 / 后面 / 正上方）等效厚度 = 原来表里那个数（平衡不变），动能弹、破甲弹都是
--   ④ 从上往下 30° 打首上：等效厚度变小；水平斜 30° 打车头：变大（入射角大了）——物理上对的方向
--   ⑤ 炮塔转 90°：正前方打过来打的是炮塔侧面了，板的法线跟着转
--   ⑥ 首下、座圈、炮盾比旁边弱（系数照旧 0.55 / 0.55 / 0.75；座圈有这一型的座圈表 W.ringOf 的按它），车长塔是小盒子（厚度 W.cupMm）
--   ⑦ 履带当间隔装甲：隔着履带打侧面，动能弹掉履带那几毫米、破甲弹掉得多（射流隔着空当）
--   ⑧ 服务器（Wt.lua G.wtShapeRay / G.wtShellHit）和客户端的穿深指示（WtTank：W.plateWorld）同一条射线算出来一样；
--      服务器打在空当里的不算打中（wtShellHit 返回 nil），打在板上走战雷伤害
--   ⑨ 平衡表：每辆坦克平着正对 / 水平斜 20° / 从上往下 30° 打车头、炮塔正面——等效厚度、长杆弹跳弹机会；查没有「平着打一律跳弹」、没有「纸糊」
local T = dofile(MOCK_DIR .. "/common.lua")
local R = T.R
dofile(MOCK_DIR .. "/load.lua")(R, SRC_DIR)
local check = T.check
local V3, CF = R.Vector3.new, R.CFrame.new
local RS = R.services.ReplicatedStorage
local W = R.require(RS:FindFirstChild("WtDamage"))
local VD = R.require(RS:FindFirstChild("VehDefs"))
local TT = R.require(RS:FindFirstChild("TechTree"))
local BAL = R.require(RS:FindFirstChild("Ballistics"))
local AM = R.require(RS:FindFirstChild("ArmorMeta"))
local VERB = TEST_ARGS:match("%f[%w]v%f[%W]") ~= nil

local function near(a, b, tol) return math.abs(a - b) <= (tol or 0.75) end
local function clone(t)
  local o = {}
  for k, v in pairs(t) do o[k] = v end
  return o
end
local function ray(d, o, dir, yaw, t, sub)
  return W.hitPlate(d, yaw or 0, o, dir.Unit, 400, t or "ke", sub)
end
-- 平着正对车头中线往下找：先打着的「首上」那一发（入射角 ≥ 40° 的才算斜的首上）
local function ufpShot(d)
  local cl, hH = d.clear or 1.2, d.hullH or d.H * 0.55
  for k = 0, 30 do
    local y = hH + 0.3 - k * (hH - cl) / 30
    local H = ray(d, V3(0, y, -d.L / 2 - 30), V3(0, 0, 1))
    if H and H.label == "ufp" and H.theta >= 40 then return H, y end
  end
  return nil
end

-- 科技树里的地面车（按型号去重）
local ids, seen = {}, {}
for _, nat in ipairs(TT.NATIONS) do
  for _, it in ipairs(TT.list[nat].ground) do
    if not seen[it.play] then
      seen[it.play] = true
      ids[#ids + 1] = it.play
    end
  end
end
table.sort(ids)
local tanks = {}
for _, id in ipairs(ids) do
  local d = VD.get(id)
  if d and d.cat == "tank" then tanks[#tanks + 1] = id end
end

print("① 科技树里每一辆地面车都有外形（" .. #ids .. " 型，坦克 " .. #tanks .. " 型）")
do
  local bad, param, fit = {}, {}, 0
  for _, id in ipairs(ids) do
    local d = VD.get(id)
    local sh = d and W.shape(d)
    local hullN, turN = 0, 0
    for _, p in ipairs(sh and sh.polys or {}) do
      if p.tur then turN = turN + 1 else hullN = hullN + 1 end
    end
    local hit = d and ray(d, V3(0, (d.clear or 1.2) + ((d.hullH or d.H * 0.55) - (d.clear or 1.2)) * 0.6, -d.L / 2 - 30), V3(0, 0, 1))
    local hitT = true
    if d and d.turret and not d.turret.arc then
      local tp = d.turret.pivot
      local tb = (sh.tb or 0)
      hitT = false
      for _, dy in ipairs({ 0.8, 1.2, 0.5, 1.6, 0.3, 2.4, 3.2 }) do   -- 2.4、3.2：炮塔在驾驶室后面的卡车（NASAMS 发射车），从正前方只打得着高出驾驶室的那截
        local H = ray(d, V3(tp.X, tp.Y + tb + dy, -d.L / 2 - 30), V3(0, 0, 1))
        if H and H.zone == "tur" then hitT = true break end
      end
    end
    if not (sh and hullN >= 1 and (turN == 1 or not d.turret) and hit and hit.zone == "hull" and hitT) then
      bad[#bad + 1] = string.format("%s（车体 %d 炮塔 %d 打车头 %s 打炮塔 %s）", id, hullN, turN, hit and hit.zone or "空", tostring(hitT))
    end
    if sh and sh.param then param[#param + 1] = id elseif sh then fit = fit + 1 end
    if d and d.model and AM[d.model] then
      if sh.param then bad[#bad + 1] = id .. "：ArmorMeta 有 " .. d.model .. " 却按参数化" end
    end
  end
  print("  按模型拟合 " .. fit .. " 型；按型号表参数化：" .. table.concat(param, " "))
  check(#bad == 0, "每一型都有车体、炮塔的多面体，平着打车头、炮塔都打得着" .. ((#bad > 0) and ("：" .. table.concat(bad, "；")) or ""))
  -- 没登记的型号、零件拼的车也有外形（参数化）：PGZ-07、LD-2000，原来车上没有炮塔的 SU-100、BMPT 无人模块、轮式、两栖、自行防空
  local extra = {}
  for _, id in ipairs({ "pgz07", "ld2000", "su100", "bmpt", "brdm2", "zbl08g", "pantsir", "patriot", "m270", "hmmwv" }) do
    local d = VD.get(id)
    local sh = d and W.paramShape(d)
    local H = sh and d and W.hitPlate(d, 0, V3(0, (d.hullH or 4) * 0.8, -d.L / 2 - 30), V3(0, 0, 1), 400, "ke")
    if not (sh and H) then extra[#extra + 1] = id end
  end
  check(#extra == 0, "参数化外形（没有 ArmorMeta 时退回的）每一型都打得着：" .. ((#extra > 0) and table.concat(extra, " ") or "SU-100、BMPT、轮式、两栖、防空都行"))
end

print("② 命中盒里的空当打不着")
do
  local bad1, bad2, boxes = {}, {}, {}
  for _, id in ipairs(tanks) do
    local d = VD.get(id)
    -- 车体顶上、炮塔旁边：Root 顶上两个角那一条（离顶、离侧面各 0.25 格），从车头前面顺着车身打到车尾后面——
    --   车体、炮塔的多面体都碰不着（炮塔顶边上真有车长塔 / 机枪座的小盒子，碰着了只记一笔）
    for _, s in ipairs({ -1, 1 }) do
      local H = ray(d, V3(s * (d.W / 2 - 0.25), d.H - 0.25, -d.L / 2 - 20), V3(0, 0, 1))
      if H and (H.label == "cup" or H.label == "sight") then boxes[#boxes + 1] = id .. (s > 0 and "右" or "左")
      elseif H then bad1[#bad1 + 1] = string.format("%s%s 打着 %s", id, s > 0 and "右" or "左", H.label) end
    end
    -- 首上前面：贴着首上、离板面 0.4 格，顺着首上往前下方（朝车头、车头外面）打——这一条全在首上前面的空中（原来整块盒子都算实心）
    local H0 = ufpShot(d)
    if H0 then
      local n = H0.n
      local s = V3(0, n.Z, -n.Y).Unit
      local o = H0.p + n * 0.4
      local H2 = W.hitPlate(d, 0, o, s, 14, "ke")
      if H2 then bad2[#bad2 + 1] = string.format("%s 打着 %s（%.1f, %.1f, %.1f）", id, H2.label, H2.p.X, H2.p.Y, H2.p.Z) end
      if math.abs(o.X) > d.W / 2 or o.Y < 0 or o.Y > d.H or math.abs(o.Z) > d.L / 2 then bad2[#bad2 + 1] = id .. " 起点不在 Root 里" end
    end
  end
  check(#bad1 == 0, "车体顶上炮塔旁边（Root 顶上两个角那一条）车体、炮塔都碰不着：" .. ((#bad1 > 0) and table.concat(bad1, "；") or (#tanks .. " 型坦克都穿过去了"))
    .. ((#boxes > 0) and ("（碰着炮塔顶边上的小盒子：" .. table.concat(boxes, " ") .. "）") or ""))
  check(#bad2 == 0, "首上前面（离首上 0.4 格、顺着首上往车头打）打不着：" .. ((#bad2 > 0) and table.concat(bad2, "；") or (#tanks .. " 型坦克都穿过去了")))
  -- 原来整个 Root 方盒都算打中：同一条线在老的盒子判法里是打着的
  local d = VD.get("t72b3")
  local o = V3(d.W / 2 - 0.25, d.H - 0.25, -d.L / 2 - 20)
  local inBox = math.abs(o.X) < d.W / 2 and o.Y > 0 and o.Y < d.H
  check(inBox, "（那一条确实在服务器的命中盒 Root 里面：原来会算打中）")
end

print("③ 平着正对打：等效厚度 = 表里那个数（原来的平衡）")
do
  local n, bad = 0, {}
  local P0 = {}
  for _, id in ipairs(tanks) do
    local d = VD.get(id)
    local P = W.prof(d)
    local cl, hH = d.clear or 1.2, d.hullH or d.H * 0.55
    local function want(H, t)
      local z = (H.zone == "tur" and P.tur) or P.hull
      local f = H.face
      if f == "b" then f = (H.zone == "tur") and "s" or "t" end
      local a = z[f] or z.s or z.f
      return a and ((t == "ce") and (a[2] or a[1]) or a[1]) * H.weak
    end
    local dirs = {
      { V3(0, 0, 1), "f", function(u, v) return V3(u, v, -d.L / 2 - 30) end },
      { V3(-1, 0, 0), "s", function(u, v) return V3(d.W / 2 + 30, v, u * 0.6) end },
      { V3(1, 0, 0), "s", function(u, v) return V3(-d.W / 2 - 30, v, u * 0.6) end },
      { V3(0, 0, -1), "r", function(u, v) return V3(u, v, d.L / 2 + 30) end },
      { V3(0, -1, 0), "t", function(u, v) return V3(u, d.H + 30, v * 0.9 - 3) end },
    }
    for _, dd in ipairs(dirs) do
      for _, u in ipairs({ -2.5, -1, 0, 1.2, 2.4 }) do
        for k = 1, 6 do
          local v = cl + (hH + 2.6 - cl) * (k - 0.5) / 6
          for _, t in ipairs({ "ke", "ce" }) do
            local H = ray(d, dd[3](u, v), dd[1], 0, t)
            local face = H and ((H.face == "sf") and "s" or H.face)
            if H and face == dd[2] and H.zone ~= "trk" and H.label ~= "cup" and H.label ~= "sight" then
              n = n + 1
              local w = want(H, t)
              if not (w and near(H.eff, w, 0.75)) then
                bad[#bad + 1] = string.format("%s %s %s %s 等效 %.1f 表 %s", id, t, H.label, dd[2], H.eff, tostring(w))
              end
            end
          end
        end
      end
    end
    -- 记一下表里的数（⑨ 用）
    P0[id] = P
  end
  check(n > 400 and #bad == 0, string.format("%d 发平着正对（正面 / 两侧 / 后面 / 正上方，动能 + 破甲）等效厚度都等于表里的数（× 弱点系数）", n)
    .. ((#bad > 0) and ("：" .. table.concat(bad, "；", 1, math.min(#bad, 6))) or ""))
end

print("④ 从上往下 30° 打首上变薄、水平斜 30° 打车头变厚（物理上对的方向）")
do
  -- 同一块板（法线一样）上比：俯 30° 打过去中间被炮盾、车长塔挡住的不算（换一块板了）
  local okP, okY, nP, cP, cY, bad = 0, 0, 0, 0, 0, {}
  local function same(a, b) return a and b and a.zone == b.zone and a.n:Dot(b.n) > 0.9999 end
  for _, id in ipairs(tanks) do
    local d = VD.get(id)
    local H0 = ufpShot(d)
    if H0 then
      nP = nP + 1
      local p, n0 = H0.p, H0.n
      local eff0, ang0 = H0.eff, H0.ang
      local dp = V3(0, -math.sin(math.rad(30)), math.cos(math.rad(30)))
      local Hp = ray(d, p - dp * 40, dp)
      if same(Hp, H0) then
        cP = cP + 1
        if Hp.eff < eff0 - 1 and Hp.ang < ang0 then okP = okP + 1 else bad[#bad + 1] = string.format("%s 俯 30° %.0f → %.0f", id, eff0, Hp.eff) end
      end
      -- 水平斜 30°：首上的板正对着前方（法线没有左右分量）的一定变厚；左右两半各斜一点的（M60、T-34 那种）往哪边斜看入射角——
      --   入射角大了就厚、小了就薄（同一块板，厚度跟着入射角走）
      local dy = V3(math.sin(math.rad(30)), 0, math.cos(math.rad(30)))
      local Hy = ray(d, p - dy * 40, dy)
      if same(Hy, H0) then
        cY = cY + 1
        local flat = math.abs(n0.X) < 0.05
        -- （入射角 83° 以上等效厚度封顶不再长：W.effective 的余弦不小于 0.12，原来就这样）
        local capped = ang0 >= 83
        local okDir = (Hy.eff - eff0) * (Hy.ang - ang0) >= 0 and (not flat or (Hy.ang > ang0 and (Hy.eff > eff0 + 1 or (capped and Hy.eff >= eff0))))
        if okDir then okY = okY + 1 else bad[#bad + 1] = string.format("%s 斜 30° %.0f → %.0f（入射角 %.0f → %.0f）", id, eff0, Hy.eff, ang0, Hy.ang) end
      end
    end
  end
  check(nP >= #tanks - 2 and cP >= nP * 0.8 and cY >= nP * 0.8 and okP == cP and okY == cY,
    string.format("%d / %d 型坦克找到斜的首上；同一块板上俯 30° 打 %d / %d 型变薄、水平斜 30° 打 %d / %d 型按入射角变（正对前方的首上都变厚）", nP, #tanks, okP, cP, okY, cY)
    .. ((#bad > 0) and ("：" .. table.concat(bad, "；", 1, math.min(#bad, 6))) or ""))
  local d = VD.get("t72b3")
  local H0 = ufpShot(d)
  local dy = V3(math.sin(math.rad(30)), 0, math.cos(math.rad(30)))
  local Hy = H0 and ray(d, H0.p - dy * 40, dy)
  local dp = V3(0, -math.sin(math.rad(30)), math.cos(math.rad(30)))
  local Hp = H0 and ray(d, H0.p - dp * 40, dp)
  if H0 and Hy and Hp then
    print(string.format("  T-72B3 首上：平着 %.0f°/%.0f 毫米，水平斜 30° %.0f°/%.0f，俯 30° %.0f°/%.0f", H0.ang, H0.eff, Hy.ang, Hy.eff, Hp.ang, Hp.eff))
  end
end

print("⑤ 炮塔转 90°：正前方打过来是炮塔侧面了")
do
  local ok, n, bad = 0, 0, {}
  for _, id in ipairs(tanks) do
    local d = VD.get(id)
    if d.turret and not d.turret.arc then
      local sh = W.shape(d)
      local tp = d.turret.pivot
      local y = tp.Y + (sh.tb or 0) + 1.0
      local o = V3(tp.X + 0.6, y, -d.L / 2 - 30)
      local H0 = ray(d, o, V3(0, 0, 1), 0)
      local H9 = ray(d, o, V3(0, 0, 1), 90)
      if H0 and H0.zone == "tur" then
        n = n + 1
        -- 炮塔系的法线：转 0° 打着的那块朝前（−Z 为主），转 90° 打着的那块朝侧面（±X 为主）——板跟着炮塔转过去了
        local q0, q9 = H0.qn, H9 and H9.qn
        if H0.face == "f" and q0 and math.abs(q0.Z) >= math.abs(q0.X) and H9 and H9.zone == "tur" and q9 and math.abs(q9.X) > math.abs(q9.Z) then ok = ok + 1
        else bad[#bad + 1] = string.format("%s 0° %s / 90° %s", id, H0.label, H9 and H9.label or "空") end
      end
    end
  end
  check(n >= #tanks - 2 and ok >= n - 1, string.format("%d / %d 型：转 0° 打的是炮塔朝前的板，转 90° 同一条线打的是炮塔侧面朝外的板", ok, n)
    .. ((#bad > 0) and ("：" .. table.concat(bad, "；")) or ""))
  -- 炮塔往左转 90° 以后正前方打的那块 = 不转时从右边打同一点的那块（炮塔系里同一块板、同一个点）
  local d = VD.get("m1a2")
  local tp = d.turret.pivot
  local Hs = ray(d, V3(d.W / 2 + 30, tp.Y + 1.0, tp.Z - 0.5), V3(-1, 0, 0), 0)
  local Hf = ray(d, V3(tp.X - 0.5, tp.Y + 1.0, -d.L / 2 - 30), V3(0, 0, 1), -90)
  check(Hs and Hf and Hs.zone == "tur" and Hf.zone == "tur" and Hs.label == Hf.label and Hs.qn:Dot(Hf.qn) > 0.9999 and (Hs.q - Hf.q).Magnitude < 1e-6,
    "M1A2：炮塔往左转 90° 后正前方打的那块 = 不转时从右边打的那块（" .. tostring(Hs and Hs.label) .. " / " .. tostring(Hf and Hf.label) .. "）")
end

print("⑥ 首下、座圈、炮盾弱，车长塔是小盒子")
do
  local lfp, ring, mant, cup, nT = 0, 0, 0, 0, 0
  local bad = {}
  for _, id in ipairs(tanks) do
    local d = VD.get(id)
    local P = W.prof(d)
    local sh = W.shape(d)
    nT = nT + 1
    local cl = d.clear or 1.2
    -- 首下：车头最下面那一截
    local found = false
    for k = 0, 12 do
      local H = ray(d, V3(0, cl + 0.15 + k * 0.12, -d.L / 2 - 30), V3(0, 0, 1))
      if H and H.label == "lfp" then
        found = true
        if near(H.weak, 0.55, 1e-6) and near(H.eff, P.hull.f[1] * 0.55, 1) then lfp = lfp + 1
        else bad[#bad + 1] = id .. " 首下 " .. string.format("%.2f %.0f", H.weak, H.eff) end
        break
      end
    end
    if not found then bad[#bad + 1] = id .. " 找不到首下" end
    if d.turret and not d.turret.arc then
      local tp = d.turret.pivot
      -- 座圈：炮塔多面体最下面 0.45 格那一圈（从正面打，左右挪着找先打着炮塔的那一发）
      for _, dx in ipairs({ 1.6, -1.6, 2.4, -2.4, 0.9, -0.9, 3.0, -3.0 }) do
        local H = ray(d, V3(tp.X + dx, tp.Y + (sh.tb or 0) + 0.2, -d.L / 2 - 30), V3(0, 0, 1))
        if H and H.zone == "tur" then
          -- 有座圈表（W.ringOf，另一边 12-01 的「座圈单独一区」）的按座圈自己的厚度（面 ring、系数 1）；没有的照原来打 0.55 折
          local rg = W.ringOf(d)
          if H.label == "ring" and ((rg and H.face == "ring" and near(H.weak, 1, 1e-6)) or (not rg and near(H.weak, 0.55, 1e-6))) then ring = ring + 1 end
          break
        end
      end
      -- 炮盾：炮盾的中心正对着打
      local m = sh.mant
      if m then
        local H = ray(d, V3(tp.X + (m[1] + m[4]) / 2, tp.Y + (m[2] + m[5]) / 2, -d.L / 2 - 30), V3(0, 0, 1))
        if H and H.label == "mant" and near(H.weak, 0.75, 1e-6) and near(H.eff, P.tur.f[1] * 0.75, 1) then mant = mant + 1
        elseif VERB then print("    " .. id .. " 炮盾中心打着 " .. tostring(H and H.label)) end
      end
      -- 车长塔：第一个小盒子的中心（炮塔系）平着打
      local b = sh.boxes[1]
      if b then
        local q = V3((b[1] + b[4]) / 2, (b[2] + b[5]) / 2, (b[3] + b[6]) / 2)
        local H = W.hitPlate(d, 0, tp + q - V3(0, 0, 30), V3(0, 0, 1), 60, "ke")
        if H and (H.label == "cup" or H.label == "sight") and near(H.mm, W.cupMm(d, "ke"), 0.01) then cup = cup + 1
        elseif VERB then print("    " .. id .. " 车长塔打着 " .. tostring(H and H.label)) end
      end
    end
  end
  check(lfp == nT, string.format("首下：%d / %d 型平着正对打等效 = 车体正面 × 0.55", lfp, nT) .. ((#bad > 0) and ("：" .. table.concat(bad, "；")) or ""))
  check(ring >= nT * 0.6, string.format("座圈（炮塔最下面一圈）：%d / %d 型打着了（有座圈表的按座圈厚度，没有的系数 0.55）", ring, nT))
  check(mant >= nT * 0.6, string.format("炮盾：%d / %d 型正对炮盾中心打着了炮盾、等效 = 炮塔正面 × 0.75", mant, nT))
  check(cup >= nT * 0.6, string.format("车长塔 / 镜座（小盒子）：%d / %d 型打得着、厚度按 cupMm", cup, nT))
  -- 驾驶员窗口一带：T-72B3 首上后沿正中（驾驶员的位置），从前上方 20° 打下来
  local d = VD.get("t72b3")
  local dv = W.shape(d).drv
  local dd = V3(0, -math.sin(math.rad(20)), math.cos(math.rad(20)))
  local tgt = dv and V3((dv[1] + dv[2]) / 2, (d.hullH or 4) - 0.2, (dv[3] + dv[4]) / 2)
  local Hd = dv and ray(d, tgt - dd * 40, dd)
  check(Hd and Hd.label == "drv" and near(Hd.weak, 0.7, 1e-6), "T-72B3 驾驶员窗口一带（首上后沿正中）：系数 0.7（" .. tostring(Hd and Hd.label) .. "）")
end

print("⑦ 履带当间隔装甲：隔着履带打侧面，破甲弹掉得多")
do
  local ok, n, bad = 0, 0, {}
  for _, id in ipairs(tanks) do
    local d = VD.get(id)
    local o = V3(d.W / 2 + 30, (d.clear or 1.2) + 0.5, 0.3)
    local Hk = ray(d, o, V3(-1, 0, 0), 0, "ke")
    local Hc = ray(d, o, V3(-1, 0, 0), 0, "ce")
    if Hk and Hc then
      n = n + 1
      local pk, pc = W.spaced(Hk, 500, "ke"), W.spaced(Hc, 500, "ce")
      if Hc.trk and Hc.label == "hsideTrk" and near(pk, 500 - Hk.trkMm, 0.01) and pc < 500 - Hc.trkMm - 20 and Hc.gap > 0.1 then ok = ok + 1
      else bad[#bad + 1] = string.format("%s %s 动能 %.0f 破甲 %.0f 空当 %.2f", id, Hc.label, pk, pc, Hc.gap or -1) end
    end
  end
  check(n == #tanks and ok == n, string.format("%d / %d 型：隔着履带打侧面——动能弹 500 → 少履带那 %d 毫米，破甲弹掉得多（射流隔着空当）", ok, n, W.TRK_MM.tank)
    .. ((#bad > 0) and ("：" .. table.concat(bad, "；")) or ""))
  local d = VD.get("t72b3")
  local H = ray(d, V3(d.W / 2 + 30, d.clear + 0.5, 0.3), V3(-1, 0, 0), 0, "ce")
  if H and H.trk then
    print(string.format("  T-72B3 侧面（履带）：板 %.0f 毫米，空当 %.2f 米，500 毫米破甲弹剩 %.0f；动能弹剩 %.0f", H.mm, H.gap, W.spaced(H, 500, "ce"), W.spaced(H, 500, "ke")))
  end
  -- 车底下贴着履带擦过去（车底和地面之间）：只打着履带，不算打进车里
  local Hb = ray(d, V3(d.W / 2 + 30, 0.4, 0.3), V3(-1, 0, 0))
  check(Hb and Hb.zone == "trk", "车底下贴地横着打过去：只打在履带上（" .. tostring(Hb and Hb.zone) .. "）")
end

print("⑧ 服务器和客户端同一条射线算出来一样；服务器打在空当里的不算打中")
do
  -- 服务器那边：Wt.lua（只拿它的函数，不开服；需要的几样 G 先垫上）
  local Main = R.services.ServerScriptService:FindFirstChild("Main")
  local Wt = R.require(Main:FindFirstChild("Wt"))
  local Config = R.require(RS:FindFirstChild("Config"))
  local fx = {}
  local G = { ACT = {}, Config = Config, P = {}, R = { Drive = { FireClient = function() end } } }
  G.fx = function(m) fx[#fx + 1] = m end
  G.damageEnt = function(e) e.alive = false end
  Wt.init(G)
  -- 同一型号的武器表：服务器 Armor.lua weaponOf 那样拷一份写 ammo；客户端 WtTank 的 wq = { ammo, id, kind }
  local nA, badA = 0, {}
  for wid, list in pairs(BAL.GUN) do
    local w = VD.W[wid]
    if w then
      for _, k in ipairs(list) do
        local sw = clone(w)
        sw.ammo, sw.base = k, w
        local cw = { ammo = k, id = wid, kind = w.kind }
        nA = nA + 1
        if W.ammoOf(sw) ~= W.ammoOf(cw) then badA[#badA + 1] = wid .. ":" .. k end
      end
    end
  end
  check(#badA == 0, nA .. " 种炮弹：服务器的武器表、客户端的穿深指示认的是同一条弹药表项" .. ((#badA > 0) and ("：" .. table.concat(badA, " ")) or ""))
  local seed = 12345
  local function rnd() seed = (seed * 16807) % 2147483647 return seed / 2147483647 end
  local same, total, diff = 0, 0, {}
  for _, id in ipairs({ "t72b3", "m1a2", "leo2a6", "bmp2", "su100", "ztz99a", "t90m", "pgz07" }) do
    local d = VD.get(id)
    local wid = d.weapons[1]
    local k = (BAL.GUN[wid] or {})[1]
    local w = VD.W[wid]
    local sw = clone(w)
    sw.ammo, sw.base = k, w
    local cw = { ammo = k, id = wid, kind = w.kind }
    local root = R.make("Part")
    root.Size = V3(d.W, d.H, d.L)
    local yaw = 37.5
    root.CFrame = CF(120, 30 + d.H / 2, -80) * R.CFrame.Angles(0.05, math.rad(20), -0.03)
    local e = { def = d, ty = yaw, root = root }
    for _ = 1, 60 do
      local tgt = root.CFrame:PointToWorldSpace(V3((rnd() - 0.5) * d.W, (rnd() - 0.5) * d.H, (rnd() - 0.5) * d.L))
      local from = tgt + V3((rnd() - 0.5) * 2, (rnd() - 0.2) * 0.6, (rnd() - 0.5) * 2).Unit * 300
      local v = (tgt - from) * 1.2
      local Hs = G.wtShapeRay(e, from, v, sw)
      local _, a = W.pen(cw, 0)
      local Hc = W.plateWorld(d, root.CFrame, yaw, from, v, a.t, W.subOf(a))   -- 客户端 WtTank 的 G.rayThrough / 穿深指示就是这样算的
      total = total + 1
      local eq = (Hs == nil and Hc == nil) or (Hs and Hc and Hs.label == Hc.label and Hs.zone == Hc.zone and near(Hs.dist, Hc.dist, 1e-6)
        and near(Hs.eff, Hc.eff, 1e-6) and near(Hs.rp, Hc.rp, 1e-9) and (Hs.wp - Hc.wp).Magnitude < 1e-6)
      if eq then same = same + 1 else diff[#diff + 1] = id end
    end
  end
  check(same == total, string.format("%d / %d 条随机射线（8 型车、斜着停、炮塔转 37.5°）：服务器 G.wtShapeRay 和客户端 W.plateWorld 打着同一块板、等效厚度一样", same, total)
    .. ((#diff > 0) and ("：" .. table.concat(diff, " ")) or ""))
  -- 服务器的战雷伤害：打在空当里（车体顶上炮塔旁边）不算打中；打在首上上走战雷伤害
  local d = VD.get("t72b3")
  local model = R.make("Model")
  local root = R.make("Part")
  root.Size = V3(d.W, d.H, d.L)
  root.CFrame = CF(0, d.H / 2, 0)
  root.Parent = model
  local e = { id = "e1", def = d, ty = 0, alive = true, root = root, model = model, team = "atk", hp = 1000, pass = {} }
  G.wtSetup(e)
  local w = VD.W[d.weapons[1]]
  local sw = clone(w)
  sw.ammo, sw.base = "bm42", w
  local hits0 = G.wtHits or 0
  local function shell(pos, dir) return { w = sw, vel = dir * 1500, p0 = pos - dir * 600, kind = "shell", src = { name = "t" } } end
  local pos = V3(d.W / 2 - 0.25, d.H - 0.25, -d.L / 2)
  local r1 = G.wtShellHit(e, shell(pos, V3(0, 0, 1)), { Position = pos, Normal = V3(0, 0, -1), Instance = root })
  check(r1 == nil and (G.wtHits or 0) == hits0, "服务器：顺着车体顶上炮塔旁边打过去（盒子里的空当）——wtShellHit 不管（返回 nil、不算命中）")
  local H0 = ufpShot(d)
  local r2 = G.wtShellHit(e, shell(H0.p - V3(0, 0, 2), V3(0, 0, 1)), { Position = H0.p - V3(0, 0, 2), Normal = V3(0, 0, -1), Instance = root })
  local last = G.wtLast
  check((r2 == true or r2 == "ric") and (G.wtHits or 0) == hits0 + 1 and last and last.lb == "ufp" and last.xr and last.xr.lb == "ufp",
    "服务器：打在首上走战雷伤害，命中消息带着板的名字（" .. tostring(last and last.lb) .. "）、X 光带着板的法线")
  if last and last.xr then
    local p = last.xr.p
    check(math.abs(p[3] - H0.p.Z) < 0.05 and math.abs(p[2] - H0.p.Y) < 0.05, string.format("X 光的命中点是那块板上的点（%.2f, %.2f, %.2f）", p[1], p[2], p[3]))
  end
end

print("⑨ 平衡表：平着正对 / 水平斜 20° / 从上往下 30°（车头首上、炮塔正面；等效毫米、长杆弹跳弹机会）")
do
  local paper, always, rows = {}, {}, 0
  for _, id in ipairs(tanks) do
    local d = VD.get(id)
    local P = W.prof(d)
    local sh = W.shape(d)
    local line = {}
    local function three(H0, tag)
      if not H0 then line[#line + 1] = tag .. " -" return end
      local p = H0.p
      local out = {}
      for _, dd in ipairs({ V3(0, 0, 1), V3(math.sin(math.rad(20)), 0, math.cos(math.rad(20))), V3(0, -math.sin(math.rad(30)), math.cos(math.rad(30))) }) do
        local H = ray(d, p - dd * 40, dd, 0, "ke", "fs")
        out[#out + 1] = H and string.format("%s %.0f° %.0f/%.0f%%", H.label, H.ang, H.eff, H.rp * 100) or "空"
        if H == nil then break end
        if dd.Y == 0 and dd.X == 0 then
          if H.rp >= 0.95 then always[#always + 1] = id .. tag end
          local ref = ((H.zone == "tur") and P.tur.f[1] or P.hull.f[1]) * H.weak
          if H.eff < ref * 0.5 then paper[#paper + 1] = id .. tag end
        end
      end
      line[#line + 1] = tag .. " " .. table.concat(out, " | ")
    end
    three((ufpShot(d)), "首上")
    local T0 = nil
    if d.turret and not d.turret.arc then
      local tp = d.turret.pivot
      for _, dx in ipairs({ 1.4, -1.4, 2.0, -2.0 }) do
        local H = ray(d, V3(tp.X + dx, tp.Y + (sh.tb or 0) + 1.0, -d.L / 2 - 30), V3(0, 0, 1))
        if H and H.zone == "tur" and H.label == "tf" then T0 = H break end
      end
    end
    three(T0, "  炮塔")
    rows = rows + 1
    if VERB or id == "m1a2" or id == "t72b3" or id == "leo2a6" or id == "t90m" or id == "ztz99a" or id == "type59" then
      print(string.format("  %-10s %s", id, table.concat(line, "   ")))
    end
  end
  check(#always == 0, "没有平着正对打首上 / 炮塔正面就一律跳弹的（长杆弹）" .. ((#always > 0) and ("：" .. table.concat(always, " ")) or ""))
  check(#paper == 0, "没有平着正对打比表里的数薄一半以上的「纸糊」正面" .. ((#paper > 0) and ("：" .. table.concat(paper, " ")) or ""))
  -- M1A2 那种 80° 上下的首上：长杆弹平着打一半左右跳开（不是一律跳）、老的全口径穿甲弹几乎一律跳
  local d = VD.get("m1a2")
  local H0 = ufpShot(d)
  local rpFs = H0 and W.ricochet("ke", H0.ang, "fs")
  local rpAp = H0 and W.ricochet("ke", H0.ang, "ap")
  check(H0 and H0.ang > 78 and rpFs > 0.1 and rpFs < 0.8 and rpAp >= 0.95,
    string.format("M1A2 首上 %.1f°：长杆弹跳弹 %.0f%%、全口径穿甲弹 %.0f%%", H0 and H0.ang or -1, (rpFs or 0) * 100, (rpAp or 0) * 100))
end

-- 客户端每帧都调：一万发不该太慢（模拟器里 Vector3 是表，真游戏里快得多）
do
  local d = VD.get("m1a2")
  local out = {}
  local t0 = os.clock()
  for i = 1, 10000 do
    W.hitPlate(d, (i * 7) % 360, V3((i % 9) - 4, 4.5, -60), V3(0, 0, 1), 200, "ke", "fs", out)
  end
  local dt = os.clock() - t0
  check(dt < 6, string.format("一万发 hitPlate %.2f 秒（模拟器；每发 %.0f 微秒）", dt, dt * 100))
end

T.summary()

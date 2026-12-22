-- 武器音效、爆炸效果测试（模拟器）：python3 tools/mock/run.py tools/mock/boom.lua [v]
--   用户：所有飞机开火声音都是枪声；导弹、炮弹爆炸效果都很小，要按不同武器改
--   ① 爆炸按武器分：航炮一点火光，炮弹、导弹、炸弹一档比一档大（火球、尘土柱、烟柱）；海面上是水柱；半空是一团火 + 黑烟
--   ② 服务器的爆炸带类别（炸弹 bomb、导弹 msl、炮弹 shell、航炮 gun、被击毁 wreck）
--   ③ 自己开飞机：航炮按住一直响（循环起爆那一小段，一圈一发）、松开停；火箭弹、导弹各一种声音，不是步枪的声音
--   ④ 别人开的飞机：航炮声在炮口那里，停火 0.25 秒后停；导弹的发动机声挂在弹上跟着飞，烧完停；扔炸弹「咣」一声
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3, CF, Enum = T.R, T.V3, T.CF, T.Enum
local check = T.check

local G = T.boot()
G.fortsHold = true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 120)
local me = T.join("P1", 6101, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 30)
local P = G.P[me]
P.team = "atk"
me.Team = G.TEAM.atk
me.Neutral = false
me:SetAttribute("Side", "atk")
G.pushOne(P)
R.run(1)
local C = T.C
C.fxLead = 0   -- 12-03 起爆炸分两拍（火星先出、火晚 0.045 秒：tools/mock/blastfx.lua 测先后）；这里只数一次爆炸喷了哪些层，不分拍
-- 出生点（11-27 审查 15a）：老测试用的是岛图的名字（af2 机场岛）——现在的图（沙海、钢城）走 Map.BASES，出生点叫 base / baseAir（Round.lua）
if C.menuShown and C.menuShown() then C.menuEnter() R.run(0.5) end
T.act("deploy", "rifle", "base")
R.run(2)
check(P.alive, "出生了")
local FXF = R.services.Workspace:FindFirstChild("ClientFx")
local SS = R.services.SoundService
local EXP = "rbxasset://sounds/impact_explosion_03.mp3"

-- 一件事之后客户端特效文件夹里新出来的零件（声音挂在新零件上），和这一下喷了哪几层（11-27 起特效走 VfxLib 的发射器池：C.vfx.log）
--   余火（VfxLib 的余火池 VL.burn：炸弹、导弹坑里烧一会儿）不进喷的记录：按 stat.burners 多了几处算（审查 15a）
local function fresh(f)
  local before = {}
  for _, c in ipairs(FXF:GetChildren()) do before[c] = true end
  C.vfx.logOn = true
  C.vfx.log = {}
  local b0 = C.vfx.stat.burners
  f()
  local out = { log = C.vfx.log, burn = C.vfx.stat.burners - b0 }
  C.vfx.log = {}
  for _, c in ipairs(FXF:GetChildren()) do if not before[c] then out[#out + 1] = c end end
  return out
end
-- 几层粒子、最大的一颗多大、用了哪些贴图、有没有平躺的圈、土块（白点染色拉成线）几层、火球最大多大；新零件上的声音
local function stats(list, c0)
  local n, big, tex, flat, sounds, clod, core, ext = 0, 0, {}, false, {}, 0, 0, 0
  for _, x in ipairs(list.log or {}) do
    n = n + 1
    tex[x.tex] = true
    if x.big > big then big = x.big end
    -- 整团多大（一颗粒子 100 格封顶：大炸弹靠四周再炸开几团）：离爆心最远那一层的位置 + 它最大一颗的一半
    if c0 and x.pos and not x.flat then
      local dx, dz = x.pos.X - c0.X, x.pos.Z - c0.Z
      local e = math.sqrt(dx * dx + dz * dz) + x.big / 2
      if e > ext then ext = e end
    end
    if x.flat then flat = true end
    if x.tex == "explosion01_implosion_main" and x.le <= 0.5 and x.vp then clod = clod + 1 end
    if x.tex == "explosion01_core_main" and x.big > core then core = x.big end
  end
  for _, h in ipairs(list) do
    for _, x in ipairs(h:GetChildren()) do
      if x.ClassName == "Sound" then sounds[#sounds + 1] = x end
    end
  end
  return { n = n, big = big, tex = tex, flat = flat, sounds = sounds, clod = clod, core = core, burn = list.burn or 0, ext = ext }
end
local function texList(t)
  local o = {}
  for k in pairs(t) do o[#o + 1] = k end
  table.sort(o)
  return table.concat(o, ",")
end

local hrp = me.Character:FindFirstChild("HumanoidRootPart")
local base = hrp.Position
local function ground(dx, dz)
  local x, z = base.X + dx, base.Z + dz
  return V3(x, G.Map.ground(x, z) + 0.5, z)
end
-- 镜头放在人旁边（模拟器的镜头不跟人走）
local cam = R.services.Workspace.CurrentCamera
cam.CFrame = R.CFrame.lookAt(base + V3(0, 30, 120), base)

print("① 爆炸按武器分大小")
local S = {}
for _, it in ipairs({ { "gun", 0.3, 0 }, { "shell", 0.5, 60 }, { "msl", 1.3, -60 }, { "bomb", 2.5, 120 } }) do
  local c, s, dx = it[1], it[2], it[3]
  local at = ground(dx, -30)
  local list = fresh(function() R.as("client", function() C.boom(at, s, c) end) end)
  S[c] = stats(list, at)
  print(string.format("    %-5s 粒子 %2d 组、最大一颗 %5.1f 格、整团半径 %5.1f 格、贴图 %s、声音 %d 个", c, S[c].n, S[c].big, S[c].ext, texList(S[c].tex), #S[c].sounds))
end
-- 11-29 起机炮弹落地扬的土又高又大（扬尘最大一颗 18～20 格）：这里只看火——火最大不超过 4 格、整团不超过 24 格
check(S.gun.n >= 2 and S.gun.big < 24 and S.gun.core <= 4, string.format("航炮弹：一点火光、几颗火星、一团土，火最大 %.1f 格（没有大火球）", S.gun.core))
check(S.shell.tex.explosion01_core_main and S.shell.clod > 0 and S.shell.tex.smoke_main and not S.shell.tex.SquareParticle, "炮弹：火球、土块（白点拉成线，不是方块）、尘土和烟")
check(S.shell.ext > S.gun.ext and S.msl.ext > S.shell.ext * 1.5 and S.bomb.ext > S.msl.ext * 1.4,
  string.format("一档比一档大（整团半径：航炮 %.0f < 炮弹 %.0f < 导弹 %.0f < 炸弹 %.0f）", S.gun.ext, S.shell.ext, S.msl.ext, S.bomb.ext))
-- 用户 11-28 夜「导弹和炮弹在地面爆炸的效果太小了 战雷山非常大的接近一个坦克爆炸的效果了 然后当量大的空头炸弹比坦克的爆炸效果大好几倍」：
--   坦克殉爆的大火球九十来格（WreckFx，半径四十多格）——125 毫米榴弹（s 1）火球四十格以上、整团接近它；2000 磅炸弹（杀伤半径 48 格，s 4）
--   整团半径是坦克殉爆的好几倍
do
  local at1 = ground(0, -90)
  local L1 = fresh(function() R.as("client", function() C.boom(at1, 1, "shell") end) end)
  local s125 = stats(L1, at1)
  local at2 = ground(240, -90)
  local L2 = fresh(function() R.as("client", function() C.boom(at2, 4, "bomb") end) end)
  local s2000 = stats(L2, at2)
  print(string.format("    125 毫米榴弹：火球 %.0f 格、整团半径 %.0f 格；2000 磅炸弹：整团半径 %.0f 格（%d 组）", s125.core, s125.ext, s2000.ext, s2000.n))
  -- 12-01（用户「目前爆炸感觉像一个球型 战雷的爆炸不是这样的」）：落地的火是往上喷的一股（一颗颗小一点、飞得远），整团照样接近坦克殉爆
  check(s125.core >= 24 and s125.ext >= 40, string.format("榴弹接近坦克殉爆（往上喷的火一颗最大 %.0f 格、整团半径 %.0f 格）", s125.core, s125.ext))
  local burst, ball = nil, false
  for _, x in ipairs(L1 and L1.log or {}) do
    if x.name == "eBurst" then burst = x end
    if x.name == "eBall" then ball = true end
  end
  check(burst ~= nil and not ball and burst.spread and burst.spread.X <= 45,
    string.format("落地的火往上喷（张开 %s°），不是往四面八方胀的火球", tostring(burst and burst.spread and burst.spread.X)))
  check(s2000.ext >= 130 and s2000.ext >= s125.ext * 2.5, string.format("大炸弹大好几倍（整团半径 %.0f 格，榴弹 %.0f）", s2000.ext, s125.ext))
end
check(S.msl.flat and S.bomb.flat and S.bomb.tex.explosion01_shockwave_main, "导弹、炸弹在地上：贴地一圈冲击波")
check(S.bomb.tex.fire_main or S.bomb.burn > 0, "炸弹炸完弹坑里还烧一会儿（余火池 " .. tostring(S.bomb.burn) .. " 处）")
check(S.bomb.big >= 60, string.format("炸弹的烟尘柱够大（%.0f 格，约 %.0f 米）", S.bomb.big, S.bomb.big / 2.8))

-- 12-01（用户「然后 根据爆炸半径做特效 爆炸需要战雷那种不规则的烟雾和火焰 内心是白色的」）：
--   ⑴ 画的大小按服务器发的真的爆炸半径 r（Ents.lua G.explode 多发一个 r，下面 ③ 查）：同样的 r，炮弹、导弹画出来一样大（原来炮弹 × 3.8、导弹 × 3.4，
--      s 的算法也不一样）；r 大的各层、整团都大；手雷、高炮弹的半径是玩法上的（杀伤步兵、近炸引信），画小
--   ⑵ 正中一团白热的芯（eCore：起头白色、自己发光），外面的火团起头白黄、转橙红
--   ⑶ 落地的火分几团、各朝各的方向，加几道火舌；土分几道喷；整团往一边歪；大的火边上晚几帧又鼓出来几团
print("①' 按爆炸半径画；火、烟不规则；正中白热的芯")
do
  local BI = C.boomInfo
  -- 下面的 L 是 fresh() 的结果：喷的记录在 L.log（数组部分是新出来的零件）
  local function big(L, name)
    local b = 0
    for _, x in ipairs(L.log) do if x.name == name and x.big > b then b = x.big end end
    return b
  end
  local function first(L, name) for _, x in ipairs(L.log) do if x.name == name then return x end end end
  local function ups(L, name)
    local nn, ang, u0 = 0, 0, nil
    for _, x in ipairs(L.log) do
      if x.name == name then
        nn = nn + 1
        if not u0 then u0 = x.up else ang = math.max(ang, math.deg(math.acos(math.max(-1, math.min(1, x.up:Dot(u0)))))) end
      end
    end
    return nn, ang
  end
  local function at(dx, dz)
    local p = ground(dx, dz)
    cam.CFrame = R.CFrame.lookAt(p + V3(0, 30, 120), p)
    return p
  end
  local a1 = at(-150, -260)
  local Ls = fresh(function() R.as("client", function() C.boom(a1, 0.96, "shell", "d", nil, "he", 9.6) end) end)
  local rvS, SS, leanS = BI.rv, BI.S, BI.lean
  local a2 = at(-60, -260)
  local Lm = fresh(function() R.as("client", function() C.boom(a2, 0.8, "msl", "d", nil, nil, 9.6) end) end)
  local rvM, SM = BI.rv, BI.S
  check(rvS == 9.6 and rvM == 9.6 and math.abs(SS - SM) < 1e-6 and big(Ls, "eBurst") == big(Lm, "eBurst") and big(Ls, "eCore") == big(Lm, "eCore"),
    string.format("同样 r 9.6：炮弹、导弹画一样大（S %.2f / %.2f；火团 %.1f / %.1f 格、白芯 %.1f / %.1f 格）", SS or -1, SM or -1, big(Ls, "eBurst"), big(Lm, "eBurst"), big(Ls, "eCore"), big(Lm, "eCore")))
  -- 大的火边上的后几团晚几帧才喷（boom 里 task.delay）：每炸一个先跑半秒，别让上一个晚到的几团记进下一个
  R.run(0.5)
  local a3 = at(60, -300)
  local L5 = fresh(function() R.as("client", function() C.boom(a3, 2.5, "bomb", "d", nil, nil, 30) end) end)
  local s5 = stats(L5, a3)
  R.run(0.5)
  local a4 = at(330, -300)
  local L20 = fresh(function() R.as("client", function() C.boom(a4, 4.2, "bomb", "d", nil, nil, 50) end) end)
  local s20 = stats(L20, a4)
  R.run(0.5)
  print(string.format("    500 磅（r 30）：白芯 %.0f 格、火团 %.0f 格、整团半径 %.0f 格（%d 组）；2000 磅（r 50）：白芯 %.0f、火团 %.0f、整团半径 %.0f（%d 组）",
    big(L5, "eCore"), big(L5, "eBurst"), s5.ext, s5.n, big(L20, "eCore"), big(L20, "eBurst"), s20.ext, s20.n))
  -- 整团半径 = 摆得最远的那团 + 它一半大（尘云一颗 100 格封顶：两个都加 50 格，比例比 50 / 30 小）
  check(big(L20, "eCore") >= big(L5, "eCore") * 1.3 and big(L5, "eCore") >= big(Ls, "eCore") * 2.5 and s20.ext >= s5.ext * 1.2,
    "按半径放大：2000 磅的白芯比 500 磅大三成以上、整团大两成以上，500 磅的白芯是榴弹的两倍半以上")
  local a5 = at(-240, -260)
  R.as("client", function() C.boom(a5, 14 / 12, "nade", "d", nil, nil, 14) end)
  local rvN = BI.rv
  local sky = base + V3(0, 260, 0)
  cam.CFrame = R.CFrame.lookAt(sky + V3(0, 0, 150), sky)
  R.as("client", function() C.boom(sky, 0.7, "flak", nil, nil, nil, 11) end)
  local rvF = BI.rv
  check(rvN < 5 and rvF < 3, string.format("手雷（r 14）、高炮弹（r 11）的半径是玩法上的：画的时候按 %.1f / %.1f 格", rvN or -1, rvF or -1))
  -- ⑵ 白热的芯
  for _, it in ipairs({ { Ls, "榴弹" }, { L5, "500 磅" } }) do
    local core, fire = first(it[1], "eCore"), first(it[1], "eBurst")
    check(core and core.col.R > 0.98 and core.col.G > 0.98 and core.col.B > 0.95 and core.le >= 1 and core.li == 0 and core.bright >= 5
      and fire and fire.col.R > 0.98 and fire.col.G > 0.9,
      string.format("%s：正中白热的芯（起头 %.2f,%.2f,%.2f、亮度 %s），火团起头白黄", it[2], core and core.col.R or 0, core and core.col.G or 0, core and core.col.B or 0, tostring(core and core.bright)))
  end
  -- ⑶ 不规则
  local nF, aF = ups(Ls, "eBurst")
  local nJ, aJ = ups(Ls, "eSpray")
  check(nF >= 3 and aF >= 10, string.format("落地的火分几团、各朝各的方向（%d 团，朝向最多差 %.0f°）", nF, aF))
  check(nJ >= 2 and aJ >= 5, string.format("土分几道喷（%d 道，朝向最多差 %.0f°）", nJ, aJ))
  local tg = first(Ls, "eTongue")
  check(tg and tg.vp and tg.tex == "fire_main" and tg.li == 0, "火舌：细丝状的火顺着飞的方向拉长、自己发光")
  check(leanS and leanS.Magnitude >= 0.12, string.format("整团往一边歪（%.2f）", leanS and leanS.Magnitude or 0))
  local a6 = at(600, -300)
  C.vfx.logOn = true
  C.vfx.log = {}
  R.as("client", function() C.boom(a6, 2.5, "bomb", "d", nil, nil, 30) end)
  R.run(0.4)
  local nLate = 0
  for _, x in ipairs(C.vfx.log) do if x.name == "eBurst" then nLate = nLate + 1 end end
  C.vfx.log = {}
  check(nLate >= 5, string.format("500 磅的火：主团 + 边上四团（后两团晚几帧拱出来），一共 %d 团", nLate))
  cam.CFrame = R.CFrame.lookAt(base + V3(0, 30, 120), base)
end

-- 声音：近处的不晚到，按大小变调（炸弹低沉两层、航炮弹脆）
local function speeds(list)
  local o = {}
  for _, s in ipairs(list) do if s.SoundId == EXP then o[#o + 1] = s.PlaybackSpeed end end
  return o
end
local bombSp, gunSp = speeds(S.bomb.sounds), speeds(S.gun.sounds)
R.run(0.3)
local bombAll = 0
for _, h in ipairs(FXF:GetChildren()) do for _, x in ipairs(h:GetChildren()) do if x.ClassName == "Sound" and x.SoundId == EXP and x.PlaybackSpeed < 0.7 then bombAll = bombAll + 1 end end end
check(#gunSp >= 1 and gunSp[1] > 1.4, "航炮弹的爆炸声脆（变调 " .. tostring(gunSp[1]) .. "）")
check(#bombSp >= 1 and bombSp[1] < 0.7 and bombAll >= 2, string.format("炸弹的爆炸声低沉（变调 %.2f），还叠一层滚雷似的闷响（%d 层）", bombSp[1] or 0, bombAll))

print("② 海面上是水柱；半空炸是一团火和黑烟（没有土、没有贴地的圈）")
local sea = nil
for d = 800, 20000, 400 do
  local x, z = base.X, base.Z + d
  if G.Map.height(x, z) < -3 then sea = V3(x, 0.5, z) break end
end
-- 现在的图（沙海、钢城）没有海：找不到就跳过海面那两条（打印出来，不算不对）
if not sea then print("    这张图没有海（往外找了两万格）：跳过「海面：水柱」「海面爆炸哗的一声」两条") end
if sea then
  cam.CFrame = R.CFrame.lookAt(sea + V3(0, 40, 200), sea)
  local w = stats(fresh(function() R.as("client", function() C.boom(sea, 1.3, "shell") end) end))
  local white = false
  check(w.flat and w.clod == 0, "海面：水柱、水雾、平躺的一圈白沫，没有土块（贴图 " .. texList(w.tex) .. "）")
  local hasWater = false
  for _, s in ipairs(w.sounds) do if s.SoundId:find("impact_water") then hasWater = true end end
  R.run(0.2)
  for _, h in ipairs(FXF:GetChildren()) do for _, x in ipairs(h:GetChildren()) do if x.ClassName == "Sound" and x.SoundId:find("impact_water") then hasWater = true end end end
  check(hasWater, "海面爆炸有哗的一声水响")
end
local sky = base + V3(0, 260, 0)
cam.CFrame = R.CFrame.lookAt(sky + V3(0, 0, 150), sky)
local a = stats(fresh(function() R.as("client", function() C.boom(sky, 0.7, "flak") end) end))
check((a.tex.explosion01_smoke_main or a.tex.smoke_main) and a.clod == 0 and not a.flat, "半空（高炮）：一团火、一团黑烟，没有土块和贴地的圈")
cam.CFrame = R.CFrame.lookAt(base + V3(0, 30, 120), base)

print("③ 服务器的爆炸带类别")
local got = {}
local onFx0 = C.onFx
C.onFx = function(list)
  for _, e in ipairs(list) do if e.k == "boom" then got[#got + 1] = e end end
  return onFx0(list)
end
local mk82 = { kind = "bomb", dmg = 1100, splash = 30 }
G.explode(ground(0, -400), mk82, nil)
G.explode(ground(30, -400), { kind = "agm", dmg = 900, splash = 10 }, nil)
G.explode(ground(60, -400), { kind = "shell", dmg = 600, splash = 6 }, nil)
G.explode(ground(90, -400), { dmg = 20, splash = 3, boom = "gun" }, nil, 0.3)
R.run(0.3)
local kinds = {}
for _, e in ipairs(got) do kinds[#kinds + 1] = tostring(e.c) end
local ks = table.concat(kinds, ",")
check(ks:find("bomb") and ks:find("msl") and ks:find("shell") and ks:find("gun"), "客户端收到的爆炸带类别：" .. ks)
-- 12-01（用户「根据爆炸半径做特效」）：还带真的爆炸半径 r（就是算伤害的 splash；s 照旧给声音、震屏）
do
  local want, rs, okR = { bomb = 30, msl = 10, shell = 6, gun = 3 }, {}, #got >= 4
  for _, e in ipairs(got) do
    rs[#rs + 1] = tostring(e.c) .. "=" .. tostring(e.r)
    if want[e.c] and e.r ~= want[e.c] then okR = false end
  end
  check(okR, "客户端收到的爆炸带真的爆炸半径：" .. table.concat(rs, ","))
end
C.onFx = onFx0

print("④ 自己开飞机：航炮按住响、松开停；火箭弹、导弹各一种声音")
local calls = {}
local sfx0 = C.sfx
C.sfx = function(def, pos, o)
  calls[#calls + 1] = (type(def) == "string") and def or "爆炸"
  return sfx0(def, pos, o)
end
local A2 = G.Map.AFIELD2
local x, z = A2.x + 300, A2.z - A2.wid / 2 - 200
local gy = G.airSurface(x, z)
local e = G.spawnAircraft("atk", "ah64e", CF(x, gy + 6, z), C.AD.presetLoad(C.AD.get("ah64e"), "mix"), P)   -- 混挂：外侧导弹、内侧火箭巢（原来是直-10，11-27 删了）
check(e ~= nil, "放了一架阿帕奇（航炮、火箭巢、导弹）")
if e then
  me.Character:PivotTo(CF(x + 20, gy + 3.5, z))
  R.run(0.3)
  T.act("enterVeh", e.id)
  R.run(1)
  local st = C.fly
  check(st ~= nil and P.vehicle == e, "坐进了直升机")
  T.runUntil(function() return G.round.phase == "battle" end, 60)
  check(G.round.phase == "battle", "开战了（开战以后才能开火）")
  if st then
    local function loopSnd()
      for _, s in ipairs(SS:GetChildren()) do if s.ClassName == "Sound" and s.Looped then return s end end
    end
    T.tap(Enum.KeyCode.One)
    R.run(0.2)
    T.mouse(true)
    R.run(0.6)
    local s = loopSnd()
    local w = C.AD and C.AD.W[e.def.gun] or nil
    check(s ~= nil and s.SoundId == EXP and s.PlaybackRegionsEnabled, "按住开火：航炮循环声响着（" .. tostring(e.def.gun) .. "）")
    if s then
      local per = (s.LoopRegion.Max - s.LoopRegion.Min) / s.PlaybackSpeed
      local rate = w and w.rate or 0.1
      check(math.abs(per - rate) < 0.002, string.format("循环一圈 %.3f 秒 = 一发（射速 %.3f 秒一发）", per, rate))
    end
    local a0 = e.gunAmmo
    R.run(1)
    check(e.gunAmmo < a0, string.format("服务器那边真在打（炮弹 %d → %d）", a0, e.gunAmmo))
    T.mouse(false)
    R.run(0.3)
    check(loopSnd() == nil, "松开就停")
    -- 火箭巢、导弹
    local function pick(kind)
      for i, wid in ipairs(st.wl) do
        local ww = C.AD and C.AD.W[wid]
        if ww and ww.kind == kind then return i end
      end
    end
    local ri, mi = pick("rkt"), pick("agm")
    calls = {}
    if ri then
      T.tap(({ Enum.KeyCode.One, Enum.KeyCode.Two, Enum.KeyCode.Three, Enum.KeyCode.Four })[ri])
      R.run(0.2)
      T.key(Enum.KeyCode.F, true)   -- 挂载按 F 发（左键是机炮，keen-heisenberg 改的键位）
      R.run(0.5)
      T.key(Enum.KeyCode.F, false)
      R.run(0.3)
    end
    local nR = 0
    for _, c in ipairs(calls) do if c == "rkt" then nR = nR + 1 end end
    check(ri and nR >= 2, "火箭弹：按住连发，每发「噗」一声 + 呼的一下（" .. nR .. " 次）")
    calls = {}
    if mi then
      T.tap(({ Enum.KeyCode.One, Enum.KeyCode.Two, Enum.KeyCode.Three, Enum.KeyCode.Four })[mi])
      R.run(0.2)
      T.key(Enum.KeyCode.F, true)
      R.run(0.1)
      T.key(Enum.KeyCode.F, false)
      R.run(0.5)
    end
    local nM, dup = 0, 0
    for _, c in ipairs(calls) do if c == "msl" then nM = nM + 1 end end
    check(mi and nM == 1, "导弹：低沉的点火声 + 呼啸，只放一遍（服务器发回来的不再放，" .. nM .. " 次）")
  end
end
C.sfx = sfx0

print("⑤ 别人开的飞机：航炮声在炮口、停火就停；导弹发动机声跟着弹飞、烧完停；扔炸弹「咣」一声")
local pos = base + V3(0, 200, -300)
cam.CFrame = R.CFrame.lookAt(pos + V3(0, 0, 200), pos)
local function oneShot(id)
  R.as("client", function() C.onFx({ { k = "shot", id = id, p = pos, v = V3(0, 0, -900), kind = "shell", f = "agun", w = "gsh30", by = "plane_x", g = true, gs = 0.08 } }) end)
end
local gl = fresh(function() oneShot(90001) end)
local hold = nil
for _, h in ipairs(gl) do for _, x in ipairs(h:GetChildren()) do if x.ClassName == "Sound" and x.Looped then hold = h end end end
check(hold ~= nil, "别人的航炮：炮口那里一个循环声")
for i = 1, 5 do oneShot(90001 + i) R.run(0.1) end
check(hold and hold.Parent ~= nil, "一直在打就一直响")
R.run(0.45)
check(hold and hold.Parent == nil, "停火 0.25 秒后停")
local ml = fresh(function()
  R.as("client", function() C.onFx({ { k = "shot", id = 91001, p = pos, v = V3(0, 0, -300), kind = "missile", w = "pl10", by = "plane_x" } }) end)
end)
local roar = nil
for _, h in ipairs(ml) do for _, x in ipairs(h:GetChildren()) do if x.ClassName == "Sound" and x.Looped and x.SoundId:find("action_falling") then roar = x end end end
check(roar ~= nil, "导弹的发动机声挂在弹的尾焰上（风声加失真）")
local burn = C.AD and C.AD.W.pl10.burn or 3.5
R.run(burn + 0.8)
check(roar and roar.Parent == nil, string.format("发动机烧完（%.1f 秒）声音就停", burn))
R.as("client", function() C.onFx({ { k = "shotEnd", id = 91001 } }) end)
local bl = fresh(function()
  R.as("client", function() C.onFx({ { k = "shot", id = 91002, p = pos, v = V3(0, -4, -200), kind = "bomb", w = "mk82", by = "plane_y" } }) end)
end)
local clunk = false
for _, h in ipairs(bl) do for _, x in ipairs(h:GetChildren()) do if x.ClassName == "Sound" and x.SoundId:find("volume_slider") and x.PlaybackSpeed < 0.4 then clunk = true end end end
check(clunk, "扔炸弹：挂架弹开「咣」一声")
R.as("client", function() C.onFx({ { k = "shotEnd", id = 91002 } }) end)

T.summary()

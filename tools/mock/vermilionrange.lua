-- 训练场开在《赤桥雪谷》上（Config.RangeMap = "vermilion"；SnowRange.lua 按地形挑射击位、靶车、空中靶区）。
--   python3 tools/mock/run.py tools/mock/vermilionrange.lua [lanes=16] [hoggar=1]
--   不开服，直接拿地图模块算（一两分钟）：
--   ① 16 条靶道的射击位：在干地上（不在河里）、不压房子、身边没有石头和树、不陡，彼此隔开
--   ② 每条靶道的靶车：在干地上、不压房子、不压石头、从射击位看得见、彼此隔开 35 米；每条至少摆得出三辆
--   ③ 来回开的靶车：两头也在干地上
--   ④ 空中靶区（飞机试驾的地面靶）：靶区里六个靶位都在干地上、不压房子
--   ⑤ 直升机坪、跑道起点：在干地上
--   hoggar=1：同一套检查拿阿哈加尔跑（那张图上也用这套算法：新加的「干地 / 不压石头 / 身边没树」别把原来摆得出的靶道弄没了）
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
dofile(MOCK_DIR .. "/load.lua")(R, SRC_DIR)
local check = T.check
local RS = R.services.ReplicatedStorage
local V3 = R.Vector3.new
local HOGGAR = TEST_ARGS:match("hoggar=1") ~= nil
local NL = tonumber(TEST_ARGS:match("lanes=(%d+)") or "16") or 16
local ID = HOGGAR and "hoggar" or "vermilion"

local Config = R.require(RS:FindFirstChild("Config"))
local Map = R.require(RS:FindFirstChild("Map"))
check(Config.RangeMap == "vermilion", "训练场服务器开的图是赤桥雪谷（Config.RangeMap = " .. tostring(Config.RangeMap) .. "）")
check(Map.use(ID) == true and Map.id == ID, "换到 " .. ID)
local Lang = R.require(RS:FindFirstChild("Lang"))
do
  local zh, en = Lang.t("zh", "place.here.range"), Lang.t("en", "place.here.range")
  check(type(zh) == "string" and zh:find("赤桥雪谷") ~= nil and type(en) == "string" and en:find("Vermilion") ~= nil,
    "机库里写的是「" .. tostring(zh) .. "」/「" .. tostring(en) .. "」")
end
local SR = R.require(R.services.ServerScriptService:FindFirstChild("Main"):FindFirstChild("SnowRange"))
local M = 2.8
local RANGE = { { 300, -40 }, { 500, 60 }, { 700, -70, 70 }, { 1000, 30 }, { 1300, 60, 90 }, { 1600, -110 }, { 2000, 50 } }   -- 同 Tech.lua
local AIRGROUND = { { 0, -150 }, { 40, -50 }, { -30, 60 }, { 60, 160 }, { 500, 0 }, { 520, 120 } }                              -- 同 Tech.lua

local ground = Map.ground or Map.height
local function g(x, z) local h = ground(x, z) return h end
local function dry(x, z)
  if Map.isLand and not Map.isLand(x, z) then return false end
  if Map.inWater and Map.inWater(x, z) then return false end
  return true
end
local function inBld(x, z, pad) return Map.bldAt ~= nil and Map.bldAt(x, z, pad or 0) ~= nil end
local function onRock(x, z, pad) return Map.rockAt ~= nil and Map.rockAt(x, z, pad or 0) ~= nil end
local buf = {}
local function trees(x, z, r)
  if not (Map.TREES and Map.treesNear) then return 0 end
  return #Map.treesNear(x, z, r, buf)
end
local function fmt(p) return string.format("(%d, %d)", math.floor(p.X + 0.5), math.floor(p.Z + 0.5)) end

local rng, done, err = nil, false, nil
local lanes, tgts = {}, {}
local t0 = os.clock()
R.task.spawn(function()
  local ok, e = pcall(function()
    rng = SR.new(Map)
    if not rng then return end
    for i = 1, math.min(NL, rng.LANES) do
      local p, dir = rng.lane(i)
      lanes[i] = { p = p, dir = dir }
      tgts[i] = rng.targets(i, RANGE)
    end
  end)
  if not ok then err = e end
  done = true
end)
T.runUntil(function() return done end, 3000, 0.05)
check(done and not err, "算靶道没有报错" .. (err and ("：" .. tostring(err)) or ""))
check(rng ~= nil, "这张图摆得出训练场（有基地、有前进基地的平地）")
if not rng then T.summary() return end
print(string.format("   算 %d 条靶道和靶车用了 %.1f 秒（测试台；真机快得多）", #lanes, os.clock() - t0))

print("① 射击位")
do
  local wet, bld, rock, tree, steep, close = {}, {}, {}, {}, {}, {}
  for i, L in ipairs(lanes) do
    local x, z = L.p.X, L.p.Z
    if not dry(x, z) then wet[#wet + 1] = i .. fmt(L.p) end
    if inBld(x, z, 10) then bld[#bld + 1] = i .. fmt(L.p) end
    if onRock(x, z, 8) then rock[#rock + 1] = i .. fmt(L.p) end
    if trees(x, z, 10) > 0 then tree[#tree + 1] = i .. fmt(L.p) end
    if Map.slope and Map.slope(x, z) > 0.25 then steep[#steep + 1] = i .. fmt(L.p) .. string.format(" 坡 %.2f", Map.slope(x, z)) end
    for j = 1, i - 1 do
      local d = (lanes[j].p - L.p).Magnitude
      if d < 40 then close[#close + 1] = j .. "-" .. i .. string.format(" %.0f 格", d) end
    end
  end
  local row = {}
  for i, L in ipairs(lanes) do row[#row + 1] = i .. fmt(L.p) .. string.format("高%.0f", L.p.Y) end
  print("   " .. table.concat(row, "  "))
  check(#wet == 0, "都在干地上（在水里的：" .. table.concat(wet, " ") .. "）")
  check(#bld == 0, "不压房子（压着的：" .. table.concat(bld, " ") .. "）")
  check(#rock == 0, "不压石头（压着的：" .. table.concat(rock, " ") .. "）")
  check(#tree == 0, "身边 10 格没有树（有的：" .. table.concat(tree, " ") .. "）")
  check(#steep == 0, "不陡（陡的：" .. table.concat(steep, " ") .. "）")
  check(#close == 0, "两个射击位不挤在一起（挤的：" .. table.concat(close, " ") .. "）")
  local dy = 0
  for _, L in ipairs(lanes) do dy = math.max(dy, math.abs(L.p.Y - g(L.p.X, L.p.Z))) end
  check(dy < 0.01, "高度就是地面的高度")
end

print("② 靶车")
do
  local wet, bld, rock, blind, close, few = {}, {}, {}, {}, {}, {}
  local total, moving, far = 0, 0, 0
  local counts = {}
  for i, L in ipairs(lanes) do
    local eye = L.p + V3(0, rng.EYE, 0)
    local list = tgts[i] or {}
    counts[#counts + 1] = i .. ":" .. #list
    if #list < 3 then few[#few + 1] = i .. "(" .. #list .. ")" end
    for a, t in ipairs(list) do
      total = total + 1
      far = math.max(far, t.dist or 0)
      local x, z = t.pos.X, t.pos.Z
      local tag = i .. "#" .. a .. fmt(t.pos)
      if not dry(x, z) then wet[#wet + 1] = tag end
      if inBld(x, z, 8) then bld[#bld + 1] = tag end
      if onRock(x, z, 5) then rock[#rock + 1] = tag end
      if not Map.lineClear(eye, V3(x, g(x, z) + rng.AIM, z), 16) then blind[#blind + 1] = tag end
      for b = 1, a - 1 do
        local d = (list[b].pos - t.pos).Magnitude
        if d < 35 * M - 1 then close[#close + 1] = tag .. string.format(" 离上一辆 %.0f 格", d) end
      end
      if t.swing then
        moving = moving + 1
        local right = V3(-L.dir.Z, 0, L.dir.X)
        for _, sg in ipairs({ 1, -1 }) do
          local q = t.pos + right * (t.swing * M * sg)
          if not dry(q.X, q.Z) then wet[#wet + 1] = tag .. "的一头" .. fmt(q) end
          if inBld(q.X, q.Z, 8) then bld[#bld + 1] = tag .. "的一头" .. fmt(q) end
        end
      end
    end
  end
  print(string.format("   每条靶道几辆：%s；一共 %d 辆，来回开的 %d 辆，最远 %.0f 米", table.concat(counts, " "), total, moving, far))
  check(#wet == 0, "都在干地上，来回开的两头也是（在水里的：" .. table.concat(wet, " ") .. "）")
  check(#bld == 0, "不压房子（压着的：" .. table.concat(bld, " ") .. "）")
  check(#rock == 0, "不压石头（压着的：" .. table.concat(rock, " ") .. "）")
  check(#blind == 0, "从射击位都看得见（看不见的：" .. table.concat(blind, " ") .. "）")
  check(#close == 0, "彼此隔开 35 米（太近的：" .. table.concat(close, " ") .. "）")
  check(#few == 0, "每条靶道至少三辆（不够的：" .. table.concat(few, " ") .. "）")
end

print("③ 空中靶区、直升机坪、跑道")
do
  local c = rng.airTarget()
  local bad = {}
  for k, o in ipairs(AIRGROUND) do
    local x, z = c.X + o[2] * M, c.Z - o[1] * M
    if not dry(x, z) then bad[#bad + 1] = k .. "在水里" .. fmt(V3(x, 0, z)) end
    if inBld(x, z, 8) then bad[#bad + 1] = k .. "压着房子" .. fmt(V3(x, 0, z)) end
  end
  print("   空中靶区的中心 " .. fmt(c) .. string.format("，地面高 %.0f", c.Y))
  check(#bad == 0, "六个地面靶位都在干地上、不压房子（" .. table.concat(bad, " ") .. "）")
  local hb = {}
  for k = 0, 5 do
    local p = rng.heliPad(k)
    if not dry(p.X, p.Z) or inBld(p.X, p.Z, 6) then hb[#hb + 1] = k .. fmt(p) end
  end
  check(#hb == 0, "六个直升机位在干地上、不压房子（" .. table.concat(hb, " ") .. "）")
  local rb = {}
  for k = 0, 3 do
    local p = rng.runwayStart(k)
    if not dry(p.X, p.Z) or inBld(p.X, p.Z, 6) then rb[#rb + 1] = k .. fmt(p) end
    local s = rng.runwaySide(k)
    if not dry(s.X, s.Z) then rb[#rb + 1] = "边" .. k .. fmt(s) end
  end
  check(#rb == 0, "跑道上的起飞位、跑道边的位置在干地上（" .. table.concat(rb, " ") .. "）")
  local sc = rng.skyCenter(V3(c.X + 300, 0, c.Z - 900))
  local alt = rng.skyAlt(V3(sc.X, g(sc.X, sc.Z), sc.Z), rng.SKY_R * M, 420 * M)
  check(alt >= 420 * M, string.format("靶机绕的圈比圈上最高的地形高（离圈心地面 %.0f 格）", alt))
end
check(#R.errors == 0, "没有报错：" .. table.concat(R.errors, " | "):sub(1, 600))
T.summary()

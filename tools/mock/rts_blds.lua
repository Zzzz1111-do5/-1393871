-- 建国（模拟器）：每种建筑两个阵营各拼一座（加城里的十种民房），查零件数、会动的部件、脚手架、报错；
--   shot=目录 时按页（经济 / 城市 / 军事 / 防御 / 民房）写 3D 场景，scene_render.py 画成图看样子：
--   python3 tools/mock/run.py tools/mock/rts_blds.lua shot=/tmp/x   然后   python3 -I tools/mock/scene_render.py /tmp/x/eco_west.scene.json eco_west.png
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check
local shotDir = TEST_ARGS:match("shot=(%S+)")
local only = TEST_ARGS:match("only=(%S+)")          -- only=solar,east：只拼这一座（镜头贴近看）
T.rts = true
T.boot()
T.join("P1", 7001, true)
R.run(1)
local C = T.C and (T.C.rtsC or T.C)
check(C ~= nil and C.Art ~= nil, "建筑美术模块起来了")
if not (C and C.Art) then T.summary() return end
local Art, D = C.Art, C.D
local V, CF, RGB = R.Vector3.new, R.CFrame.new, R.Color3.fromRGB
local CELL = D.CELL

local function enc(v)
  local t = type(v)
  if t == "number" then return string.format("%.4f", v) elseif t == "string" then return string.format("%q", v) elseif t == "boolean" then return tostring(v) end
  if v == nil then return "null" end
  local out = {}
  if #v > 0 then for _, x in ipairs(v) do out[#out + 1] = enc(x) end return "[" .. table.concat(out, ",") .. "]" end
  for k, x in pairs(v) do out[#out + 1] = string.format("%q", tostring(k)) .. ":" .. enc(x) end
  return "{" .. table.concat(out, ",") .. "}"
end
local function partRec(p)
  local k = p.ClassName
  if k == "Part" then k = p.Shape.Name end
  local c = p.Color
  -- pl：画在地面之后（带影子），地面自己在最底层
  return { k = k, z = { p.Size.X, p.Size.Y, p.Size.Z }, f = { p.CFrame:GetComponents() }, pl = true,
    c = { math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5) }, t = p.Transparency, m = p.Material.Name }
end

-- 一排建筑：从 x0 往 +X 摆，正面朝 +Z（镜头在前右上方）
local function row(list, camp, z0, out, stats)
  local x = 0
  local models = {}
  for _, it in ipairs(list) do
    local key, w, d, civ = it[1], it[2], it[3], it[4]
    local W = w * CELL
    local cx = x + W / 2
    local B = Art.newB(CF(cx, 0, z0), Art.PAL[camp], RGB(70, 110, 160), 7 + #models * 13, camp)
    local ok, err = pcall(Art.build, B, key, w, d, civ)
    check(ok, string.format("%s（%s）拼得起来%s", key, camp, ok and "" or ("：" .. tostring(err))))
    if ok then
      local n = #B.parts
      stats[#stats + 1] = string.format("%s %d", civ and (key .. ":" .. civ.kind) or key, n)
      local need = (key == "wall" or key == "cwall") and 4 or ((w * d <= 1) and 8 or (civ and 10 or 14))
      check(n >= need, string.format("%s（%s）有细节（%d 块）", civ and civ.kind or key, camp, n))
      check((B.top or 0) > 0.5, (civ and civ.kind or key) .. " 有高度（top " .. tostring(B.top) .. "）")
      local def = D.B[key]
      if def and def.turret then check(B.turPiv ~= nil and #B.tur > 0, key .. "（" .. camp .. "）炮塔会转（" .. #B.tur .. " 块）") end
      if key == "radar" or key == "uplink" or key == "oil" then check(B.spinPiv ~= nil and #B.spin > 0, key .. " 有会动的部件") end
      if key == "silo" then check(B.hatchPiv ~= nil, "导弹井有井盖") end
      for _, e in ipairs(B.parts) do
        if e.p.Transparency < 0.97 then
          local r = partRec(e.p)
          -- 画图用：地下那一截切掉（这个画法没有深度测试，地下的部分会画在地面上面）；只管没转过的方块
          local f = r.f
          if r.k == "Block" and math.abs(f[4] - 1) < 1e-6 and math.abs(f[8] - 1) < 1e-6 and math.abs(f[12] - 1) < 1e-6 then
            local y0, y1 = f[2] - r.z[2] / 2, f[2] + r.z[2] / 2
            if y1 <= 0.02 then r = nil
            elseif y0 < 0 then r.z[2] = y1 f[2] = y1 / 2 end
          end
          if r then out[#out + 1] = r end
        end
      end
      models[#models + 1] = B
    end
    x = x + W + 10
  end
  return x - 10
end

local function shot(name, list, camp)
  local parts, stats = {}, {}
  local L = row(list, camp, 0, parts, stats)
  print(string.format("  %s：%s", name, table.concat(stats, " · ")))
  if not shotDir then return end
  -- 地面
  -- 地面：最底层一整块（楼都画在它上面，带影子）
  parts[#parts + 1] = { k = "Block", z = { L + 160, 1, 180 }, f = { L / 2, -0.5, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1 }, c = { 112, 116, 92 }, t = 0, m = "Ground" }
  local tgt = V(L / 2, 3, 0)
  local dist = math.max(only and 36 or 55, L * 0.9)
  local eye = tgt + V(dist * 0.30, dist * 0.50, dist * 0.80)
  local cam = R.CFrame.lookAt(eye, tgt)
  local f = assert(io.open(shotDir .. "/" .. name .. ".scene.json", "w"))
  f:write(enc({ vw = 1600, vh = 700, fov = 30, gy = 0, real = true, cam = { cam:GetComponents() }, parts = parts }))
  f:close()
end

local function keysOf(tab)
  local out = {}
  for _, k in ipairs(D.B_ORDER[tab]) do out[#out + 1] = { k, D.B[k].w, D.B[k].d } end
  return out
end
-- units=1：兵种一览（第六十七包）——每类一排、两个阵营各一张：真模型按游戏里的比例摆
if TEST_ARGS:match("units=1") then
  local function lineup(name, keys, camp)
    local parts = {}
    local x = 0
    for i, key in ipairs(keys) do
      local okP, m = pcall(function() return C.unitPreview(key, camp, i) end)
      check(okP and m ~= nil, key .. "（" .. camp .. "）的模型拼得起来")
      if okP and m then
        local ok2, cf, size = pcall(function() return m:GetBoundingBox() end)
        if not ok2 then cf, size = CF(), V(4, 2, 4) end
        local w = math.max(size.X, size.Z, 2)
        local dx = x + w / 2 - cf.Position.X
        local air = D.U[key].air
        local dy = -(cf.Position.Y - size.Y / 2) + ((air and air ~= "jet") and 3 or 0)
        for _, d in ipairs(m:GetDescendants()) do
          if d:IsA("BasePart") and d.Transparency < 0.97 then
            local r = partRec(d)
            r.f[1] = r.f[1] + dx
            r.f[2] = r.f[2] + dy
            parts[#parts + 1] = r
          end
        end
        m:Destroy()
        x = x + w + (name:match("^units_inf") and 1.2 or 3)
      end
    end
    local L = x
    print(string.format("  %s：%d 种，%d 块", name, #keys, #parts))
    if not shotDir then return end
    parts[#parts + 1] = { k = "Block", z = { L + 120, 1, 120 }, f = { L / 2, -0.5, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1 }, c = { 112, 116, 92 }, t = 0, m = "Ground" }
    local inf = name:match("^units_inf") ~= nil
    local tgt = V(L / 2, inf and 1 or 2, 0)
    local dist = inf and math.max(12, L * 0.8) or math.max(30, L * 0.95)
    local eye = tgt + V(0, dist * 0.42, dist * 0.9)
    local cam = R.CFrame.lookAt(eye, tgt)
    local f = assert(io.open(shotDir .. "/" .. name .. ".scene.json", "w"))
    f:write(enc({ vw = 1600, vh = 600, fov = 30, gy = 0, real = true, cam = { cam:GetComponents() }, parts = parts }))
    f:close()
  end
  for _, camp in ipairs({ "west", "east" }) do
    lineup("units_inf_" .. camp, D.U_ORDER.inf, camp)
    local veh = {}
    for _, k in ipairs(D.U_ORDER.veh) do if k ~= "harvester" and k ~= "mcv" then veh[#veh + 1] = k end end
    lineup("units_veh_" .. camp, veh, camp)
    local air = {}
    for _, k in ipairs(D.U_ORDER.air) do air[#air + 1] = k end
    lineup("units_air_" .. camp, air, camp)
  end
  check(#R.errors == 0, "没有脚本报错" .. ((#R.errors > 0) and ("：" .. tostring(R.errors[1])) or ""))
  T.summary()
  return
end
if only then
  local key, camp = only:match("^([^,]+),?(%a*)$")
  camp = (camp ~= "" and camp) or "west"
  local def = D.B[key]
  if def then shot("only_" .. key .. "_" .. camp, { { key, def.w, def.d } }, camp)
  else shot("only_civ_" .. key, { { "civ", 3, 3, { kind = key, fl = 3 } } }, camp) end
  T.summary()
  return
end
-- 一页拆成几张（每张最多 4 座，镜头近一点看得清）
local function shots(name, list, camp)
  local n = math.ceil(#list / 4)
  for k = 1, n do
    local sub = {}
    for i = (k - 1) * 4 + 1, math.min(#list, k * 4) do sub[#sub + 1] = list[i] end
    shot(name .. k, sub, camp)
  end
end
for _, camp in ipairs({ "west", "east" }) do
  local eco = keysOf("eco")
  table.insert(eco, 1, { "hq", D.B.hq.w, D.B.hq.d })
  -- 首都才有的：国家大厦、公园
  shots("capital_" .. camp, { { "palace", 4, 4 }, { "park", 2, 2 } }, camp)
  shots("eco_" .. camp, eco, camp)
  shots("city_" .. camp, keysOf("city"), camp)
  shots("mil_" .. camp, keysOf("mil"), camp)
  local def = keysOf("def")
  def[#def + 1] = { "oil", 2, 2 }
  shots("def_" .. camp, def, camp)
end
-- 城里的民房：十种
local civs = {}
for i, kind in ipairs({ "house", "shop", "office", "tower", "church", "hall", "gas", "warehouse", "school", "apart" }) do
  local w = (kind == "hall" or kind == "warehouse" or kind == "school" or kind == "church") and 3 or 2
  civs[#civs + 1] = { "civ", w, (kind == "warehouse" or kind == "school") and 3 or 2, { kind = kind, fl = 1 + (i % 4) } }
end
shots("civ", civs, "west")

-- 脚手架：建一座带脚手架的，收掉以后零件里没有脚手架
do
  local B = Art.newB(CF(0, 0, 400), Art.PAL.west, RGB(70, 110, 160), 3, "west")
  Art.build(B, "factory", 4, 3)
  local n0 = #B.parts
  local list = Art.scaffold(B, 4 * CELL - 1, 3 * CELL - 1, B.top + 0.6)
  check(#list > 10 and #B.parts == n0 + #list, "脚手架搭起来了（" .. #list .. " 块，含塔吊）")
end
check(#R.errors == 0, "没有脚本报错" .. ((#R.errors > 0) and ("：" .. tostring(R.errors[1])) or ""))
T.summary()

-- 座舱盖、滑门、后跳板全程关着（模拟器）：python3 tools/mock/run.py tools/mock/canopy.lua [ids=f16,j20,…]
--   用户 12-01「然后飞机座舱盖不要打开 全部全程关闭」「所有飞机的座舱都要全程关闭」——原来停稳、收了油门座舱盖就掀开，
--   运输直升机落地就拉开滑门、放下后跳板。现在：
--   ① 原模型切出来的座舱盖（ImportedAir 的 surf，k = canopy）、零件拼的座舱盖：摆姿势时传 can = 1 进去也不转（AirModels 在模型这一层锁死）
--   ② 停在地上、没人开的飞机：客户端这一架的姿势里 can = 0（不看服务器发来的 Can）
--   ③ 停在地上的运输直升机：滑门 door、后跳板 ramp 都是 0
local T = dofile(MOCK_DIR .. "/common.lua")
local R, V3, CF = T.R, T.V3, T.CF
local check = T.check

-- 有座舱盖铰链的原模型（F-16C、歼-20、苏-57、米格-29、歼-11、歼-10C）、零件拼的（歼-16 这里故意不导入原模型）、带滑门 / 跳板的直升机
local IDS = { "f16", "j20", "su57", "mig29", "j11", "j10", "j16", "uh60", "ch47" }
local RAW = { j16 = true }   -- 不假装导入：走零件拼的那一套
local ids0 = TEST_ARGS:match("ids=([%w_,]+)")
if ids0 then
  IDS = {}
  for s in ids0:gmatch("[^,]+") do IDS[#IDS + 1] = s end
end

local G = T.boot()
G.fortsHold = true
G.Config.Bots.minPerTeam = 0
local RS = R.services.ReplicatedStorage
local IA = R.require(RS:FindFirstChild("ImportedAir"))
local keyOf = {}
for _, id in ipairs(IDS) do
  local k = IA.alias[id]
  if k and not RAW[id] then
    keyOf[id] = (k:gsub("~$", ""))
    T.fakeImportAir(keyOf[id])
  end
end
T.runUntil(function() return G.worldReady end, 900)
local me = T.join("P1", 8611, true)
T.runUntil(function() return G.round and (G.round.phase == "prep" or G.round.phase == "battle") end, 30)
local P = G.P[me]
P.picked = true
local C = T.C
if C.menuShown and C.menuShown() then C.menuEnter() end
T.actAs(me, "deploy", "rifle", "base")
R.run(1.5)
T.runUntil(function() return G.round.phase == "battle" end, 90)
local AD = R.require(RS:FindFirstChild("AirDefs"))
local hrp = P.char:FindFirstChild("HumanoidRootPart")

local function viewOf(em)
  for em2, v in pairs(C.views or {}) do if em2 == em and v.M then return v end end
end

local dx = 0
for _, id in ipairs(IDS) do
  local d = AD.get(id)
  print(string.format("—— %s（%s）", id, keyOf[id] and ("原模型 " .. keyOf[id]) or "零件拼的"))
  if not d then
    check(false, id .. " 没有定义")
  else
    dx = dx + 110
    local x, z = hrp.Position.X + 80 + dx, hrp.Position.Z + 100
    local gy = G.airSurface(x, z)
    local e = G.spawnAircraft(P.team, id, CF(x, gy + d.gearH + 0.5, z), nil, P)
    R.run(2.5)   -- 停稳、收着油门：原来这时候座舱盖掀开、滑门拉开
    local v = e and viewOf(e.model)
    check(v ~= nil and v.M ~= nil, id .. "：客户端拼出来了")
    if v and v.M then
      local M = v.M
      if keyOf[id] then check(M.imported == keyOf[id], string.format("%s：用的是原模型（%s）", id, tostring(M.imported))) end
      -- ① 座舱盖那几块：传 can = 1 也不转
      local n, moved = 0, 0
      for _, it in ipairs(M.items) do
        if it.canopy and it.f then
          n = n + 1
          local a = it.f({ can = 1, thr = 0, gear = 1 })
          if type(a) == "number" and math.abs(a) > 1e-6 then moved = moved + 1 end
        end
      end
      if not d.heli then
        check(n > 0, string.format("%s：有座舱盖的块（%d 块）", id, n))
        check(moved == 0, string.format("%s：传 can = 1 进去座舱盖也不掀（转了的 %d 块）", id, moved))
      end
      -- ② ③ 这一架现在的姿势
      local c = v.c or {}
      check((c.can or 0) == 0, string.format("%s：停着没人开，姿势里 can = %s", id, tostring(c.can)))
      if d.sideDoor then check((c.door or 0) == 0, string.format("%s：落地了滑门也关着（door = %s）", id, tostring(c.door))) end
      if d.ramp then check((c.ramp or 0) == 0, string.format("%s：落地了后跳板也收着（ramp = %s）", id, tostring(c.ramp))) end
    end
  end
end

local errs = R.errors or {}
check(#errs == 0, "没有报错（" .. #errs .. "）" .. (errs[1] and ("：" .. tostring(errs[1]):sub(1, 300)) or ""))
if T.fails > 0 then TEST_CODE = 1 end
print(T.fails == 0 and "全部通过" or ("不对 " .. T.fails .. " 条"))

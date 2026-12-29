-- python3 tools/mock/run.py tools/mock/hangarart.lua "py=<装了 zstandard 的 python>"
-- 影片级机库（12-28 第一百一十四包，HangarArt.lua）：地点文件里的 set_hangar → 烤好、摆好、换掉零件拼的那间；停着的车还在、光照换成这一套、大小位置和原来的厂房对得上
local T = dofile(MOCK_DIR .. "/common.lua")
pcall(function() io.stdout:setvbuf("line") end)
pcall(function() io.stdout:setvbuf("line") end)
local R = T.R
local check = T.check
R.bakeOk, R.surfaceOk = true, true
R.zstd = TEST_ARGS:match("py=(%S+)") or "python3"
T.mapName, T.wtMode, T.matchMode, T.farMesh = "hoggar", true, true, true
R.workspace:SetAttribute("FarMeshCfg", "7,6,10")
R.workspace:SetAttribute("DuneTilesCfg", "2,3,5")
local KEYS = { "set_hangar" }
do   -- 地点文件里的 ServerStorage.Art（tools/build_rbxlx.py 同样切成一段段 Base64）
  local A64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
  local function b64(s)
    local out, sub, byte = {}, string.sub, string.byte
    for i = 1, #s, 3 do
      local a, b, c = byte(s, i, i + 2)
      local v = a * 65536 + (b or 0) * 256 + (c or 0)
      local p, q, r, t = math.floor(v / 262144) + 1, math.floor(v / 4096) % 64 + 1, math.floor(v / 64) % 64 + 1, v % 64 + 1
      out[#out + 1] = sub(A64, p, p) .. sub(A64, q, q) .. (b and sub(A64, r, r) or "=") .. (c and sub(A64, t, t) or "=")
    end
    return table.concat(out)
  end
  local dir = R.Instance.new("Folder")
  dir.Name = "Art"
  for _, k in ipairs(KEYS) do
    local f = assert(io.open(MOCK_DIR .. "/../../models/art/" .. k .. ".art", "rb"), k)
    local s = b64(f:read("*a"))
    f:close()
    local d = R.Instance.new("Folder")
    d.Name = k
    for i = 1, math.ceil(#s / 190000) do
      local v = R.Instance.new("StringValue")
      v.Name, v.Value, v.Parent = tostring(i), s:sub((i - 1) * 190000 + 1, i * 190000), d
    end
    d.Parent = dir
  end
  dir.Parent = R.services.ServerStorage
end
local G = T.boot()
G.fortsHold, G.navyNoAI, G.aiVehOff = true, true, true
G.Config.Bots.minPerTeam = 0
T.runUntil(function() return G.worldReady end, 1200)
local ws, RS = R.workspace, R.services.ReplicatedStorage
local V3 = R.Vector3
R.require(R.services.StarterPlayer.StarterPlayerScripts.Client.BakeArt)
local A = R.require(RS.SkyArt)
for k in pairs(A) do A[k] = "" end
R.require(RS.SandArt).ripple = ""
local Codec = R.require(RS.ImgCodec)
local small = { w = 16, h = 16 }
Codec.planes = function() return { small, small, small, small } end
Codec.color = function() return R.buffer.create(16 * 16 * 4), 16, 16 end
Codec.normal, Codec.gray, Codec.colorA = Codec.color, Codec.color, Codec.color
local LL = R.require(RS.LightLooks)
local look0 = LL.LOOK.hangar
local me = T.join("P1", 9931, true)
T.runUntil(function() return G.round ~= nil and G.P[me] ~= nil and G.P[me].data ~= nil end, 30)
local C = T.C
local cl = T.CS or R.services.StarterPlayer.StarterPlayerScripts.Client
local Stage = R.require(cl.HangarStage)
print("① 装")
T.runUntil(function() return C.hangarArt ~= nil and C.hangarArt.why ~= "没开" and C.hangarArt.why ~= "在装" end, 240)
check(C.hangarArt and C.hangarArt.why == "好了", "机库：" .. tostring(C.hangarArt and C.hangarArt.why))
R.run(1)
print("② 换上")
local m = nil
for _, q in ipairs(ws:GetChildren()) do if q.Name == "HangarStage" then check(m == nil, "只有一间") m = q end end
check(m ~= nil and Stage.active() == true, "机库开着，厂房在场景里")
if m then
  local Zones = R.require(RS.Zones)
  local o = Zones.HANGAR.Position
  local n, prop, hull, sa, lo, hi, far = 0, 0, 0, 0, nil, nil, 0
  for _, p in ipairs(m:GetDescendants()) do
    if p:IsA("MeshPart") and p:FindFirstChildOfClass("SurfaceAppearance") then
      sa = sa + 1
      if p.Name == "Prop" then prop = prop + 1 else n = n + 1 end
      local a, b = p.Position - o - p.Size * 0.5, p.Position - o + p.Size * 0.5
      lo = lo and lo:Min(a) or a
      hi = hi and hi:Max(b) or b
      if p.Name == "Prop" and p.Position.Y - o.Y < -1 then far = far + 1 end
    elseif p.Name == "hull" then hull = hull + 1 end
  end
  print(string.format("  厂房网格 %d 块、道具 %d 件、挡太阳的 %d 块；外框 (%.0f %.0f %.0f) ～ (%.0f %.0f %.0f)", n, prop, hull, lo.X, lo.Y, lo.Z, hi.X, hi.Y, hi.Z))
  check(n > 100 and prop > 180 and hull > 30, "三样都有")
  check(math.abs(lo.X + 97) < 3 and math.abs(hi.X - 97) < 3 and math.abs(lo.Z + 126) < 5 and hi.Z > 154 and hi.Z < 168 and hi.Y > 60 and hi.Y < 82, "外框和原来的厂房一样大")
  check(far == 0, "道具没有沉到地下的")
  local s = Stage.model()
  check(s ~= nil and s.Parent == m, "停着的车挪过来了")
  local yard = 0
  for _, p in ipairs(m:GetDescendants()) do if p.Name == "Yard" then yard = yard + 1 end end
  check(yard >= 20, "门外的院子还在（" .. yard .. " 块）")
end
check(LL.LOOK.hangar ~= look0 and LL.LOOK.hangar == LL.HANGAR_ART, "光照换成这一套")
print("③ 看飞机再切回来")
R.as("client", function() Stage.mode("air") end)
R.run(0.5)
check(m.Parent == nil, "停机坪：厂房收起来")
R.as("client", function() Stage.mode("ground") end)
R.run(0.5)
check(m.Parent == ws, "切回来还是影片级的那间")
print("④ 报错")
local errs = {}
for _, x in ipairs(R.errors or {}) do errs[#errs + 1] = tostring(x) end
check(#errs == 0, "没有报错（" .. #errs .. "）" .. (errs[1] and ("：" .. errs[1]:sub(1, 400)) or ""))
print(T.fails == 0 and "全部通过" or (T.fails .. " 项不对"))
TEST_CODE = T.fails == 0 and 0 or 1

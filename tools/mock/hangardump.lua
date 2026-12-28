-- 把机库厂房 / 停机坪的布景（HangarSet.lua）导成 JSON，给 tools/models/hangarbake.py 重新上材质、算光照：
--   python3 tools/mock/run.py tools/mock/hangardump.lua "out=<文件.json> [set=ground|air]"
local T = dofile(MOCK_DIR .. "/common.lua")
local R = T.R
local out = assert(TEST_ARGS:match("out=(%S+)"), "要 out=")
local which = TEST_ARGS:match("set=(%a+)") or "ground"
local G = T.boot()
T.runUntil(function() return G.worldReady end, 1200)
local Set = R.require(R.services.StarterPlayer.StarterPlayerScripts.Client.HangarSet)
local m = R.Instance.new("Model")
R.as("client", function() Set[which](m, R.CFrame.new()) end)
local function n(x) return string.format("%.5g", x) end
local function c3(c) return string.format("[%s,%s,%s]", n(c.R), n(c.G), n(c.B)) end
local L = {}
for _, p in ipairs(m:GetDescendants()) do
  if p:IsA("BasePart") then
    local k = { p.CFrame:GetComponents() }
    for i = 1, 12 do k[i] = n(k[i]) end
    local ex = {}
    for _, q in ipairs(p:GetChildren()) do
      if q:IsA("SpecialMesh") then ex[#ex + 1] = '"egg":1'
      elseif q:IsA("Decal") and not q:IsA("Texture") then ex[#ex + 1] = string.format('"decal":{"tex":"%s","face":"%s","c":%s,"tr":%s}', q.Texture, q.Face.Name, c3(q.Color3), n(q.Transparency))
      elseif q:IsA("PointLight") or q:IsA("SpotLight") or q:IsA("SurfaceLight") then
        ex[#ex + 1] = string.format('"light":{"k":"%s","r":%s,"b":%s,"c":%s,"a":%s,"f":"%s"}', q.ClassName, n(q.Range), n(q.Brightness), c3(q.Color), n(q:IsA("PointLight") and 360 or q.Angle), q:IsA("PointLight") and "" or q.Face.Name)
      end
    end
    L[#L + 1] = string.format('{"n":"%s","t":"%s","s":[%s,%s,%s],"cf":[%s],"c":%s,"m":"%s","tr":%s,"sh":%d%s}', p.Name, p:IsA("WedgePart") and "Wedge" or (p:IsA("Part") and p.Shape.Name or p.ClassName),
      n(p.Size.X), n(p.Size.Y), n(p.Size.Z), table.concat(k, ","), c3(p.Color), p.Material.Name, n(p.Transparency), p.CastShadow and 1 or 0, (#ex > 0) and ("," .. table.concat(ex, ",")) or "")
  end
end
local f = assert(io.open(out, "w"))
f:write("[\n" .. table.concat(L, ",\n") .. "\n]")
f:close()
print("导出 " .. #L .. " 个零件")
print("全部通过")

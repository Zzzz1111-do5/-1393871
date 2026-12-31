--!optimize 2
-- 写实的表面（12-28 第一百零八包，用户「不是积木的问题 导入模型他整体画质观感也不够好 和3a差距很大」）
--   导入的模型大多只带一张颜色贴图，没有法线、粗糙度：近看石头是一块白一块黑，烧毁的车是一整块平的黑。
--   Roblox 官方文档「Materials」页列着全部内置材质的贴图编号（颜色 / 法线 / 金属 / 粗糙度，Roblox 自己传的，任何游戏都能用）——
--   这里运行时用 AssetService:CreateSurfaceAppearanceAsync 拼成一套套表面，给导入的石头、残骸换上。不上传、不用重新导入。
--   · Surf.dress(零件, 哪一套, 颜色)：这一套还没建好就先记着，建好了自动补上；建不成（老版本、没网）就照旧用模型自己的贴图
--   · 一套只建一次，到处用同一套（省显存：七种石头原来各一张贴图，现在共用一套）
--   别给会改颜色的车身（换涂装、伪装）用：那些照原来的贴图
local Surf = {}

-- 官方文档 Materials → Asset and property reference 那张表（2026-12-18 版）
Surf.SETS = {
  sandstone = { c = 9920628274, n = 9439605275, r = 9439605506 },                    -- 砂岩（侧面：一层层的岩层）
  rust = { c = 9920589327, n = 9439548484, m = 9439548749, r = 9439556441 },         -- 锈蚀的铁
  rock = { c = 9920587470, n = 9439538417, r = 9439545859 },
}

local made = {}      -- [哪一套] = SurfaceAppearance / false（建不成）
local waiting = {}   -- [哪一套] = { { 零件, 颜色 } … }
Surf.stat = { made = 0, fail = 0, dressed = 0 }

local function put(p, sa, tint, key)
  local cur = p:FindFirstChild("Surf")
  if cur and cur:GetAttribute("K") == key then   -- 已经是这一套（池子里拿出来的）：只换颜色
    if tint then pcall(function() cur.Color = tint end) end
    return
  end
  for _, x in ipairs(p:GetChildren()) do
    if x:IsA("SurfaceAppearance") then x:Destroy() end
  end
  local s = sa:Clone()
  s.Name = "Surf"
  s:SetAttribute("K", key)
  if tint then pcall(function() s.Color = tint end) end
  s.Parent = p
  Surf.stat.dressed += 1
end

local function make(key)
  local T = Surf.SETS[key]
  waiting[key] = waiting[key] or {}
  task.spawn(function()
    local ok, sa = pcall(function()
      local function id(n) return n and Content.fromUri("rbxassetid://" .. string.format("%d", n)) or nil end
      return game:GetService("AssetService"):CreateSurfaceAppearanceAsync({ ColorMap = id(T.c), NormalMap = id(T.n), RoughnessMap = id(T.r), MetalnessMap = id(T.m) })
    end)
    if ok and typeof(sa) == "Instance" then
      made[key] = sa
      Surf.stat.made += 1
      for _, w in ipairs(waiting[key]) do
        if w[1] and w[1].Parent then put(w[1], sa, w[2], key) end
      end
    else
      made[key] = false
      Surf.stat.fail += 1
    end
    waiting[key] = nil
  end)
end

-- 先建着（进图前叫一声，摆出来的时候就有了）
function Surf.warm(key)
  if made[key] == nil and not waiting[key] and Surf.SETS[key] then make(key) end
end
function Surf.ready(key) return made[key] and true or false end
-- 给一块导入的零件换上这一套（返回换上了没有）
function Surf.dress(p, key, tint)
  local sa = made[key]
  if sa then
    put(p, sa, tint, key)
    return true
  end
  if sa == false or not Surf.SETS[key] then return false end
  Surf.warm(key)
  if waiting[key] then
    table.insert(waiting[key], { p, tint })
  elseif made[key] then   -- 建的时候没有等（同一帧就好了）
    put(p, made[key], tint, key)
    return true
  end
  return false
end

return Surf

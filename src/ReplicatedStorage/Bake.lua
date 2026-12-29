--!optimize 2
-- 全面大战场——现场烘焙（12-28 第一百一十包）
--   Roblox 2026 年开放的 AssetService:CreateDataModelContentAsync：把脚本里拼的网格、画的图片「烤」成静态内容，跟上传过的素材一样用
--   （有远近档、不占可改网格的内存预算），只在这一局里有效、不用上传。用来打开地点文件就有：微电影的天空、整张图的平滑沙丘、沙纹。
--   · 只在 Studio 里开。上线的游戏要先在游戏设置里打开「Mesh / Image APIs」，而且 Roblox 的规矩是别把没审核过的素材藏在脚本里带上线——
--     要上线，这些得传成账号里的正式素材（模型、贴图走上传；这里只当 Studio 里的预览）。没开的时候一切照旧（零件拼的远山、体素地面、官方渐变天）
--   · 每一步都判空、都包着 pcall：哪一步不成就返回 nil，用的人走原来那条路
local RunService = game:GetService("RunService")
local AS = game:GetService("AssetService")
local Bake = { made = { mesh = 0, image = 0 }, fail = nil }

local function baked(obj)
  local res, content = AS:CreateDataModelContentAsync(Content.fromObject(obj))
  if res ~= Enum.CreateContentResult.Success then error("CreateDataModelContentAsync：" .. tostring(res), 0) end
  return content
end
local function note(why)
  if not Bake.fail then Bake.fail = tostring(why) end
  return nil
end

-- 一张图（宽、高、每点四字节的 buffer）→ Content；不成返回 nil
function Bake.image(w, h, buf)
  local img = nil
  local ok, r = pcall(function()
    img = AS:CreateEditableImage({ Size = Vector2.new(w, h) })
    if not img then error("可改图片的内存预算满了", 0) end
    img:WritePixelsBuffer(Vector2.zero, Vector2.new(w, h), buf)
    return baked(img)
  end)
  if img then pcall(function() img:Destroy() end) end
  if not ok then return note(r) end
  Bake.made.image += 1
  return r
end

-- 一整张单色的小图（粗糙度之类）
function Bake.flat(v)
  local b = buffer.create(8 * 8 * 4)
  for i = 0, 63 do buffer.writeu32(b, i * 4, v + v * 256 + v * 65536 + 4278190080) end
  return Bake.image(8, 8, b)
end

-- 可改的网格 → 静态的 MeshPart（可改的那份还能接着改、接着烤下一块）；不成返回 nil
function Bake.part(em, fid, look)   -- fid：碰撞精度（默认方盒：只看不撞的）；look：远近档（默认一直用原网格）
  local ok, p = pcall(function()
    local mp = AS:CreateMeshPartAsync(baked(em), { CollisionFidelity = fid or Enum.CollisionFidelity.Box, RenderFidelity = look or Enum.RenderFidelity.Precise })
    if mp.MeshSize.Magnitude < 1e-3 then error("烤出来的网格是空的", 0) end
    return mp
  end)
  if not ok then return note(p) end
  Bake.made.mesh += 1
  return p
end

function Bake.newMesh()
  local ok, em = pcall(function() return AS:CreateEditableMesh() end)
  if not ok or not em then return note(ok and "可改网格的内存预算满了" or em) end
  return em
end

-- 一套表面（颜色、法线、粗糙度）；不成返回 nil
function Bake.surface(maps)
  local ok, sa = pcall(function() return AS:CreateSurfaceAppearanceAsync(maps) end)
  if ok and typeof(sa) == "Instance" then return sa end
  return note(sa)
end

-- 解压、拼网格都是纯计算：摊在很多帧里做。Bake.ticker(G, 急不急) → tick()：干一小段叫一次，这一帧的份额用完就让到下一帧。
--   几样活一起干时合着算一份（不会各占各的把一帧撑爆）；有更急的在干，不急的只拿两成
local frame, spent, lines = 0, 0, {}
if RunService:IsClient() then
  RunService.Heartbeat:Connect(function()
    frame += 1
    spent = 0
  end)
end
function Bake.ticker(G, pri)
  local at = os.clock()
  local me = { pri = pri or 1, t = at }
  lines[me] = true
  return function()
    local now = os.clock()
    spent += now - at
    at, me.t = now, now
    local cap = (G.preload and 0.014) or ((G.lightKey == "hoggar") and 0.0035) or 0.010   -- 加载画面、机库里多占一点，战场上少占
    for o in pairs(lines) do
      if now - o.t > 1 then lines[o] = nil   -- 干完了的（一秒没动静）
      elseif o.pri > me.pri then cap = math.min(cap, 0.002) end
    end
    if spent > cap then
      task.wait()
      at = os.clock()
      me.t = at
    end
  end
end

-- 这台机器上能不能用：真的烤一片三角形、一张小图试试（开服时服务器试一次，写在 workspace 属性 BakeArt 上）
function Bake.test()
  if workspace:GetAttribute("BakeArtOff") == true then return false, "关掉了（workspace 属性 BakeArtOff）" end
  if not RunService:IsStudio() then return false, "上线的游戏里不用" end
  local em = Bake.newMesh()
  if not em then return false, Bake.fail end
  local p = nil
  local ok, err = pcall(function()
    local a, b, c = em:AddVertex(Vector3.new(-1, 0, -1)), em:AddVertex(Vector3.new(-1, 0.5, 1)), em:AddVertex(Vector3.new(1, 0, -1))
    em:AddTriangle(a, b, c)
    p = Bake.part(em)
  end)
  pcall(function() em:Destroy() end)
  if p then pcall(function() p:Destroy() end) end
  if not ok or not p then return false, Bake.fail or tostring(err) end
  if not Bake.flat(128) then return false, Bake.fail end
  return true
end

return Bake

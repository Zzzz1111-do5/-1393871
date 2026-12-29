--!optimize 2
-- 全面大战场——实物扫描的大石头，不用导入（12-28 第一百一十包）：models/rocks/rocks.glb 的网格压在 RockArt.lua 里，现场拼、现场烤（Bake.lua，只在 Studio 里开）
--   · 服务器（World.lua 开服时）：RB.server() 烤七种的中档当碰撞体（真的外形，不是圆球）；都成了就不再把石头写进体素（Map.rockVoxOn = false）
--   · 客户端（BakeArt.lua）：RB.client() 烤三档二十一块，放进本机的 ReplicatedStorage.Imported.Rocks——BigRocks.lua 当成导入过的照旧摆
local RS = game:GetService("ReplicatedStorage")
local RB = { tmpl = nil, why = nil }

local function make(name, fid, tick)
  local Bake = require(RS:WaitForChild("Bake"))
  local MC = require(RS:WaitForChild("MeshCodec"))
  local A = require(RS:WaitForChild("RockArt"))
  local m = MC.open(require(RS:WaitForChild("ImgCodec")).open(A[name]), tick, true)
  if not m then return nil, "解不开" end
  local em = Bake.newMesh()
  if not em then return nil, Bake.fail end
  local ok, err = pcall(MC.build, em, m, tick)
  local p = ok and Bake.part(em, fid) or nil
  pcall(function() em:Destroy() end)
  if not p then return nil, ok and Bake.fail or tostring(err) end
  return p
end

function RB.server()
  local RM = require(RS:WaitForChild("RockMeta"))
  local out = {}
  for k, m in pairs(RM) do
    local p, why = make(k .. "_M", Enum.CollisionFidelity.Default)
    if not p then
      RB.why = why
      return nil
    end
    p.Name = "P_" .. m.key .. "__M"
    out[k] = { p = p, lod = m.lods.M }
  end
  RB.tmpl = out
  return out
end

function RB.client(tick)
  local RM = require(RS:WaitForChild("RockMeta"))
  local done = {}
  for k, m in pairs(RM) do
    local f = Instance.new("Folder")
    f.Name = m.key
    for _, tag in ipairs({ "H", "M", "L" }) do
      local p, why = make(k .. "_" .. tag, nil, tick)
      if not p then
        RB.why = why
        return false
      end
      p.Name = "P_" .. m.key .. "__" .. tag
      p.Parent = f
      tick()
    end
    f:SetAttribute("N", 3)
    done[#done + 1] = f
  end
  local imp = RS:FindFirstChild("Imported") or Instance.new("Folder")
  imp.Name = "Imported"
  local r = imp:FindFirstChild("Rocks") or Instance.new("Folder")
  r.Name = "Rocks"
  for _, f in ipairs(done) do f.Parent = r end
  r.Parent = imp
  imp.Parent = RS
  return true
end

return RB

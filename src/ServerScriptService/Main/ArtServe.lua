--!optimize 2
-- 全面大战场（服务器）——真模型的数据（12-28 第一百一十一包，用户「你做的载具和飞机的质感」「我需要一款各方面细节顶级的游戏」）
--   地点文件的 ServerStorage.Art 里放着一辆辆压好的包（tools/models/vehart.py：微电影那套贴图 + 原模型，一辆几百 KB）；客户端 VehArt.lua 要哪辆发哪辆——
--   包只在服务器这边存一份，不往每个人电脑上全复制。
--   只在能现场烘焙时用（ReplicatedStorage/Bake.lua：只在 Studio 里开，上线要传成正式素材）；用户自己导入过的型号照旧用导入的。
--   每个型号先在 ReplicatedStorage.Imported.Veh / Air 里放一个空文件夹（属性 Art，N 写得很大 = 「块还没到齐」）：客户端头一次要用时就去要数据，
--   到齐了把 N 改成真的块数，View.lua / Fly.lua 原来那套「原模型后来才到就重搭」自己会换上。服务器这边有这个文件夹，挂点就按原模型的位置发弹（Air.lua impStations）
local Art = {}

function Art.init(G)
  local RS, SS = game:GetService("ReplicatedStorage"), game:GetService("ServerStorage")
  local dir = SS:FindFirstChild("Art")
  if not dir or #dir:GetChildren() == 0 then return end
  local function read(name)
    local f = dir:FindFirstChild(name)
    if not f then return nil end
    local t = {}
    for i = 1, #f:GetChildren() do
      local v = f:FindFirstChild(tostring(i))
      if not v then return nil end
      t[i] = v.Value
    end
    return game:GetService("EncodingService"):Base64Decode(buffer.fromstring(table.concat(t)))
  end
  Art.read = read   -- 测试用

  local function publish()
    local imp = RS:FindFirstChild("Imported")
    if not imp then return end
    local n = 0
    for _, f in ipairs(dir:GetChildren()) do
      local kind, key = string.match(f.Name, "^(%a+)_(.+)$")
      local d = (kind == "veh" or kind == "air") and imp:FindFirstChild((kind == "veh") and "Veh" or "Air")   -- fx_… 是特效的连续帧（SimFx.lua）
      if d and key then
        local old = d:FindFirstChild(key)
        if not old or #old:GetChildren() == 0 then
          local b = old or Instance.new("Folder")
          b.Name = key
          b:SetAttribute("Art", true)
          b:SetAttribute("N", 1000000)
          b.Parent = d
          n += 1
        end
      end
    end
    RS:SetAttribute("ArtStores", dir:FindFirstChild("sto_stores") ~= nil)   -- 机载弹的真模型（VehArt.lua 要的时候装）
    local rf = Instance.new("RemoteFunction")
    rf.Name = "ArtGet"
    rf.OnServerInvoke = function(_, name)
      if type(name) ~= "string" or #name > 40 then return nil end
      local ok, b = pcall(read, name)
      if not ok then warn("[全面大战场] 真模型 " .. name .. " 读不出来：" .. tostring(b)) end
      return ok and b or nil
    end
    rf.Parent = RS
    print("[全面大战场] 地点文件里带着 " .. n .. " 种真模型（要用的时候现场装配）")
  end

  task.spawn(function()
    local t0 = os.clock()
    while workspace:GetAttribute("BakeArt") == nil and not G.worldReady and os.clock() - t0 < 60 do task.wait(0.1) end
    local yes = workspace:GetAttribute("BakeArt")
    if yes == nil then   -- 这张图没有沙丘那一套（没试过）：自己试一次
      local ok, r = pcall(function() return require(RS:WaitForChild("Bake")).test() end)
      yes = ok and r == true
    end
    if yes then publish() end
  end)
end

return Art

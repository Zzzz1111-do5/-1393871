--!optimize 2
-- Roblox全面大战场——收导入的模型：Studio 里「导入 3D」导入 models/veh/<模型键>.glb（地面载具）、models/air/<模型键>.glb（飞机直升机）、
--   models/ship/<型号>.glb（舰艇）、models/optics/<键>.glb（瞄准镜、手持装备）、models/scenery/scenery.glb（花草树木，一个文件全有）、
--   models/bld/buildings.glb（地图建筑：民房、水泥楼、机库、塔台、营房、库房……一个文件全有，块叫 B_<键>__Body_<号>，收进 Imported.Bld）、
--   models/snow/<键>.glb（雪山地图谷外的山体，块叫 P_<键>__c<号>，收进 Imported.Peaks.<键>）以后，
--   MeshPart 叫 V_<模型键>__<块>（Body_1、Turret_2、Gun_1、W01_1……）/ N_<键>__<块>（Bark、Leaves、Body：地图上的树、灌木、石头、草丛、花丛）/
--   A_<模型键>__<块>（Body_1、Gear_1、Rotor_1……）/ S_<型号>__<块>（Hull_1、T1_1……）/ O_<键>__<块>，不管导进来放在 Workspace、ReplicatedStorage 还是 ServerStorage，
--   开服时按名字收进 ReplicatedStorage.Imported.Veh / Air / Ship / Optics.<模型键>（第一人称的 M4，models/fps_m4.glb 的 FPS_M4_* 收进 Imported.FPS_M4），
--   导入一次存成 models/imported/*.rbxm 的话，tools/build.luau 生成地图文件时把它放进 ServerStorage.ImportedModels，以后的版本都带着；
--   客户端（VehModels.lua、AirModels.lua）拼的时候看这里有没有，有就换上原模型；导入时自带的空 Model / 文件夹顺手删掉
local RS = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Imports = {}

function Imports.init(G)
  -- 第八十三包：「沙盘建国」（建国单独成的游戏，G.rts）也走这里收原模型——输出窗口写它自己的名字；
  --   发动机后段（aft.glb）只关系到开飞机时看得见的喷口，沙盘上缩到四分之一看不出来：建国里不提醒
  local TAG = G.rts and "[沙盘建国]" or "[全面大战场]"
  local function folder(parent, name)
    local f = parent:FindFirstChild(name)
    if not f then
      f = Instance.new("Folder")
      f.Name = name
      f.Parent = parent
    end
    return f
  end

  local imported = folder(RS, "Imported")
  -- V 地面载具、A 飞机直升机、S 舰艇、O 瞄准镜望远镜和手持装备（models/optics/<键>.glb，块叫 O_<键>__<块名>）、
  --   W 机载导弹炸弹（models/wpn/missiles.glb，块叫 W_<型号>__Body_1；WeaponModels 有就用它）
  --   X 真弹 3D 模型（models/stores/stores.glb，tools/models/stores2glb.py；块叫 X_<型号>__<材质>_<号>，收进 Imported.Stores.<型号>；WeaponModels 按 StoreMeta 拼）
  local dest = { V = folder(imported, "Veh"), A = folder(imported, "Air"), S = folder(imported, "Ship"), O = folder(imported, "Optics"), N = folder(imported, "Scenery"),
    W = folder(imported, "Wpn"), B = folder(imported, "Bld"), P = folder(imported, "Peaks"), T = folder(imported, "Terrain"), R = folder(imported, "Rocks"), X = folder(imported, "Stores") }
  -- 阿哈加尔第三版（12-01 夜）的两样，零件都是 P_ 开头（Studio 里的插件见了 P_ 开头的网格自动把精度改成 Precise：这两样各档是自己做的，
  --   不要 Roblox 再按距离减面）：
  --   · 地形网格 models/terrain/dune_arrakis.glb：沙丘地块切的 11 × 11 块、三档，块叫 P_dune__H_<列>_<行> / __L_… / __X_…
  --     → Imported.Terrain.dune（客户端 DuneTiles.lua 在本机一块块摆）
  --   · 大石头 models/rocks/rocks.glb：七种、每种三档，块叫 P_rk<键>__H / __M / __L → Imported.Rocks.rk<键>
  --     （服务器 HoggarBuild.lua 拿中档当碰撞体，客户端 BigRocks.lua 画）
  local n, keys, airKeys, shipKeys = 0, {}, {}, {}
  local emptied = {}
  -- 同名的块导了不止一次（重新导入前没删旧的：用户 11-29 命令栏打不开，删旧零件那一行跑不了）：用最后导入的那份，旧的删掉——
  --   不然同一辆车两套零件都收进来，客户端拼车时挑到哪份算哪份（新导的舱盖、叶片材质用不上），复制到每个人电脑上的零件也翻倍。
  --   Studio 新导入的在 Workspace，所以按 ServerStorage → ReplicatedStorage → Workspace 的顺序收，同一处后面的（后导入的）顶替前面的
  local dup = 0
  local function put(d, f)
    local old = f:FindFirstChild(d.Name)
    if old and old ~= d then
      old:Destroy()
      dup += 1
    end
    d.Parent = f
  end
  -- 赤桥雪谷用 codex 的工程时 Workspace.VermilionPass 里有四十五万个零件（codex 拼的整张图，不是导入的模型）：不翻它
  --   雾冠河谷（12-21）同样：Workspace.Rainforest 里三万来个零件（workspace 属性 MfCodex 记着这是 codex 的图）
  local roots = { ServerStorage, RS }
  local codexMap = workspace:FindFirstChild("VermilionPass")
  local codexMap2 = workspace:GetAttribute("MfCodex") == true and workspace:FindFirstChild("Rainforest") or nil
  if codexMap or codexMap2 then
    for _, ch in ipairs(workspace:GetChildren()) do
      if ch ~= codexMap and ch ~= codexMap2 then roots[#roots + 1] = ch end
    end
  else
    roots[#roots + 1] = workspace
  end
  for _, root in ipairs(roots) do
    local list = root:GetDescendants()
    if root ~= ServerStorage and root ~= RS and root ~= workspace then table.insert(list, 1, root) end   -- 直接摆在 Workspace 下面的零件自己也算
    for _, d in ipairs(list) do
      if d:IsA("BasePart") and not d:IsDescendantOf(imported) then
        -- 块名里允许有减号（赤桥雪谷谷外的远景林块按格子号起名，有负的：P_vpf__o06_-1）
        local kind, key = string.match(d.Name, "^([VASONWBPTX])_([%w_]-)__[%w_%-]+$")
        if not kind and string.match(d.Name, "^FPS_M4_%w+$") then   -- 第一人称的 M4（models/fps_m4.glb）：收进 Imported.FPS_M4（FPSView 在那里找）
          local parent = d.Parent
          d.Anchored = true
          d.CanCollide, d.CanQuery, d.CanTouch = false, false, false
          put(d, folder(imported, "FPS_M4"))
          if parent and parent ~= workspace and parent ~= RS and parent ~= ServerStorage then emptied[parent] = true end
        elseif kind == "P" then   -- 雪山的山体（12-01 雪山图删了）：不再放进 ReplicatedStorage（几千块网格不往每个人电脑上传），收进 ServerStorage 搁着
          local parent = d.Parent
          d.Anchored = true
          d.CanCollide, d.CanQuery, d.CanTouch = false, false, false
          -- 赤桥雪谷（12-19）：远景林块 P_vpf__…（models/vermilion/vermilion_forest.glb）、谷外的雪山 P_vpm__…（vermilion_far.glb）
          --   → Imported.Terrain.vpf / vpm（客户端 VermilionView.lua 在本机摆）
          if key == "dune" or key == "vpf" or key == "vpm" then put(d, folder(dest.T, key))
          elseif string.sub(key, 1, 2) == "rk" then put(d, folder(dest.R, key))
          else put(d, folder(folder(ServerStorage, "UnusedImported"), "Peaks_" .. key)) end
          if parent and parent ~= workspace and parent ~= RS and parent ~= ServerStorage then emptied[parent] = true end
        elseif kind == "O" or kind == "N" or kind == "W" or kind == "B" or kind == "T" or kind == "X" then   -- B：地图建筑（World.lua 开服时摆）；P：雪山的山体（models/snow/<键>.glb，客户端 SnowPeaks.lua 在本机摆）   -- 瞄准镜、花草树木、导弹炸弹：只收好，不算进装备模型（花草树木的键里有下划线：fir1_m、grass_s）
          local parent = d.Parent
          d.Anchored = true
          d.CanCollide, d.CanQuery, d.CanTouch = false, false, false
          put(d, folder(dest[kind], key))
          if parent and parent ~= workspace and parent ~= RS and parent ~= ServerStorage then emptied[parent] = true end
        elseif key then
          local parent = d.Parent
          d.Anchored = true
          d.CanCollide, d.CanQuery, d.CanTouch = false, false, false
          put(d, folder(dest[kind], key))
          n += 1
          if kind == "V" then keys[key] = true elseif kind == "A" then airKeys[key] = true else shipKeys[key] = true end
          if parent and parent ~= workspace and parent ~= RS and parent ~= ServerStorage then emptied[parent] = true end
        end
      end
    end
  end
  -- 换涂装的那几套贴图（攻击-11、攻击-2、直-20 借 X-47B、MQ-9、UH-60 的外形；tools/build_rbxlx.py 写进地点文件）→ Imported.Skins.<型号>
  do
    local im = ServerStorage:FindFirstChild("ImportedModels")
    local sk = im and im:FindFirstChild("Skins")
    if sk and not imported:FindFirstChild("Skins") then sk.Parent = imported end
  end
  if dup > 0 then
    print(TAG .. " 有 " .. dup .. " 块零件重复导入过：用了最后导入的那份（旧的在这次运行里去掉了，地点文件里的不动）")
  end
  -- 导入时外面包着的 Model（V_<键>、Vehicles）：里面空了就删
  for p in pairs(emptied) do
    local cur = p
    while cur and cur.Parent and cur ~= workspace and cur ~= RS and cur ~= ServerStorage and #cur:GetDescendants() == 0 do
      local up = cur.Parent
      cur:Destroy()
      cur = up
    end
  end
  -- 收完还留在 Workspace 里的导入模型（名字对不上：models/ 最外面那批老 GLB、导入时被改了名的……）：这次运行里挪进 ServerStorage，
  --   不画、不算物理（用户 11-29「训练场天上有一堆乱七八糟的建模」「卡的要死」：导入时摆在镜头前、半空里的整车整楼一直画着）。
  --   只挪里面全是网格零件、没有脚本 / 人物 / 出生点的；地点文件里的不动，输出窗口列出来
  do
    local moved = {}
    local holder = nil
    for _, ch in ipairs(workspace:GetChildren()) do
      if (ch:IsA("Model") or ch:IsA("Folder")) and not ch:IsA("Terrain") and ch.Name ~= "VermilionPass"
        and not (ch.Name == "Rainforest" and workspace:GetAttribute("MfCodex") == true) then
        local meshes, bad = 0, false
        for _, x in ipairs(ch:GetDescendants()) do
          if x:IsA("MeshPart") then meshes += 1
          elseif x:IsA("LuaSourceContainer") or x:IsA("Humanoid") or x:IsA("SpawnLocation") or x:IsA("Camera") then bad = true break end
        end
        if meshes > 0 and not bad then
          if not holder then
            holder = ServerStorage:FindFirstChild("ImportLeftovers") or Instance.new("Folder")
            holder.Name = "ImportLeftovers"
            holder.Parent = ServerStorage
          end
          table.insert(moved, ch.Name .. "（" .. meshes .. " 块）")
          ch.Parent = holder
        end
      end
    end
    if #moved > 0 then
      warn(TAG .. " Workspace 里这些导入的模型游戏用不上（零件名字不是 V_ / A_ / B_ … 开头），这次运行先收起来不画："
        .. table.concat(moved, "、") .. "。在 Studio 里把它们删掉就不会再出现在天上、拖慢游戏")
    end
  end
  local function sorted(t)
    local list = {}
    for k in pairs(t) do table.insert(list, k) end
    table.sort(list)
    return list
  end
  G.importedVeh, G.importedAir, G.importedShip = sorted(keys), sorted(airKeys), sorted(shipKeys)
  -- 每个模型的文件夹记下有几块（属性 N）：进服时几千块是陆续复制到客户端的，客户端等这些块都到了再用，
  --   不然先到的半架飞机 / 半辆车会一直缺块，或者一直当成「没导入」用零件拼的（用户：很多飞机找不到建模）
  for _, root in ipairs({ dest.V, dest.A, dest.S, dest.O, dest.N, dest.P, dest.T, dest.R, imported:FindFirstChild("FPS_M4") }) do
    if root then
      if root.Name == "FPS_M4" then root:SetAttribute("N", #root:GetChildren())
      else for _, f in ipairs(root:GetChildren()) do if f:IsA("Folder") then f:SetAttribute("N", #f:GetChildren()) end end end
    end
  end
  if n > 0 then
    print(TAG .. " 用上了导入的装备模型：" .. table.concat(G.importedVeh, "、") .. ((#G.importedAir > 0) and ("；飞机直升机：" .. table.concat(G.importedAir, "、")) or "")
      .. ((#G.importedShip > 0) and ("；舰艇：" .. table.concat(G.importedShip, "、")) or "") .. "（" .. n .. " 块）")
  end
  -- 飞机：每一型找不找得到原模型（照客户端 AirModels.importedFor 的顺序：新版 → 老版），没导入的、缺块的在输出窗口列出来，
  --   看得出该补导哪个文件（用户：很多飞机找不到建模）。缺的体积不到百分之三、块数不到四分之一的客户端照样用
  local okM, IA = pcall(function() return require(RS:WaitForChild("ImportedAir", 5)) end)
  local okD, AD = pcall(function() return require(RS:WaitForChild("AirDefs", 5)) end)
  if okM and okD and type(IA) == "table" and type(AD) == "table" and IA.m then
    local none, partial = {}, {}
    local function file(k) return (string.gsub(string.gsub(k, "~$", ""), "_v%d+$", "")) .. ".glb" end   -- 仓库里的文件名不带版本（j20.glb 里是 A_j20_v3__…）
    local ids = {}
    for id in pairs(AD.D or {}) do table.insert(ids, id) end
    table.sort(ids)
    for _, id in ipairs(ids) do
      local keys = {}
      local like = AD.D[id] and AD.D[id].like   -- 借同族原模型的（AH-64DJ → AH-64E）
      for _, k0 in ipairs({ id, like }) do
        if IA.alias and IA.alias[k0] then table.insert(keys, IA.alias[k0]) end
        local old = IA.old and IA.old[k0]
        if type(old) == "string" then table.insert(keys, old) elseif type(old) == "table" then for _, k in ipairs(old) do table.insert(keys, k) end end
      end
      local best = nil
      for _, k in ipairs(keys) do
        k = string.gsub(k, "~$", "")
        local f, info = dest.A:FindFirstChild(k), IA.m[k]
        if f and info then
          local miss, total, mv, tv = 0, 0, 0, 0
          for name, p in pairs(info.parts) do
            local v = (p.s and p.s[1] * p.s[2] * p.s[3]) or 1
            total += 1
            tv += v
            if not f:FindFirstChild("A_" .. k .. "__" .. name) then miss += 1 mv += v end
          end
          local ok = miss == 0 or (miss <= total * 0.25 and mv <= tv * 0.03)
          if ok then best = nil break end
          best = best or string.format("%s（%s 缺 %d / %d 块）", id, file(k), miss, total)
        end
      end
      if best then table.insert(partial, best)
      else
        local any = false
        for _, k in ipairs(keys) do if dest.A:FindFirstChild((string.gsub(k, "~$", ""))) then any = true end end
        if not any and #keys > 0 then table.insert(none, id .. "（" .. file(keys[1]) .. "）") end
      end
    end
    -- 发动机后段的精细模型（models/air/aft.glb，12-01）：不是哪一型飞机的蒙皮，上面那张表里没有——单独说一声用没用上
    --   （用户 12-01 换了脚本说「跟之前的发动机建模和尾焰也没变啊」：没导入这个文件的话喷口照旧，要让人一眼看得出来）
    local aftInfo = IA.m.aft
    if aftInfo and aftInfo.parts and not G.rts then
      local f = dest.A:FindFirstChild("aft")
      local total, miss, lost = 0, 0, {}
      for name in pairs(aftInfo.parts) do
        total += 1
        if not (f and f:FindFirstChild("A_aft__" .. name)) then
          miss += 1
          if #lost < 6 then table.insert(lost, name) end
        end
      end
      if not f then
        warn(TAG .. " 发动机后段的新模型还没导入：喷口、喷口里面都还是老样子——Studio「导入 3D」导入 models/air/aft.glb（导进 Workspace 就行），保存，再开始游戏")
      elseif miss > 0 then
        warn(string.format(TAG .. " 发动机后段的模型 aft.glb 缺 %d / %d 块（%s%s）：%s", miss, total, table.concat(lost, "、"), (miss > #lost) and "……" or "",
          (miss > total * 0.25) and "缺得太多，游戏不用它——删掉这些 A_aft__ 开头的零件重新导入一次" or "缺得不多，照样用"))
      else
        print(TAG .. " 发动机后段的新模型用上了（aft.glb，" .. total .. " 块）：圆喷口的战斗机换整套喷口，别的喷气机换喷口里面")
      end
    end
    if #none > 0 then print(TAG .. " 这些飞机还没导入原模型，用零件拼的：" .. table.concat(none, "、") .. "——Studio「导入 3D」导入 models/air/ 下对应的文件") end
    if #partial > 0 then warn(TAG .. " 这些飞机的原模型缺块太多，用零件拼的（重新导入一次）：" .. table.concat(partial, "、")) end
  end
end

return Imports

--!optimize 2
-- 全面大战场（客户端）——驾驶界面的图标（用户 11-19：「像素感太强，我要 3A 级别的 UI」「每个坦克侧面截个图，做成全息颜色的 icon，
--   下面显示血量，全息微微带着光晕」）
--   ReplicatedStorage.HudIcons（tools/models/hudicons.py 生成）里是每辆地面载具从原模型正侧面拍的全息图（灰度 + 柔光晕）和
--   界面图形（六边形、炮弹、机枪弹、烟幕弹、「∧」、小炮弹，4 倍超采样画的，边缘不起锯齿），这里解成 EditableImage：
--   G.hudIcon(名字) → { content = Content（给 ImageLabel.ImageContent）, w, h }；用不了（游戏设置 → 安全里没打开 Mesh / Image API）返回 nil，
--   界面退回方块拼的。图是白的 / 灰的，界面上用 ImageColor3 染色（全息绿、挨打红）。第一次用到时解（一张一两毫秒），之后缓存
local RS = game:GetService("ReplicatedStorage")

local HudArt = {}

function HudArt.init(G)
  local AS = game:GetService("AssetService")
  local data = nil
  local B64 = {}
  do
    local chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    for i = 1, 64 do B64[string.byte(chars, i)] = i - 1 end
  end
  local function unb64(s)   -- → 二进制字符串（同 FPSView）
    local parts, chunk, cn = {}, {}, 0
    local pad = 0
    if string.sub(s, -1) == "=" then pad = (string.sub(s, -2, -2) == "=") and 2 or 1 end
    for i = 1, #s, 4 do
      local a, b, c, d = string.byte(s, i, i + 3)
      local x = B64[a] * 262144 + B64[b] * 4096 + (B64[c] or 0) * 64 + (B64[d] or 0)
      chunk[cn + 1] = math.floor(x / 65536) % 256
      chunk[cn + 2] = math.floor(x / 256) % 256
      chunk[cn + 3] = x % 256
      cn += 3
      if cn >= 3000 then
        parts[#parts + 1] = string.char(table.unpack(chunk, 1, cn))
        cn = 0
      end
    end
    if cn > 0 then parts[#parts + 1] = string.char(table.unpack(chunk, 1, cn)) end
    local out = table.concat(parts)
    if pad > 0 then out = string.sub(out, 1, #out - pad) end
    return out
  end

  ---------------------------------------------------------------- 烘好的图集（用户 11-30「进了游戏，那个科技树里面载具图片显示不出来」）
  --   这里的三套图（驾驶界面图标 HudIcons、科技树 / 机库的写实车图 VehPics、弹药栏的弹种图 AmmoPics）原来都现解成 EditableImage——
  --   上线的游戏里 EditableImage 要账号实名 + 游戏设置 → 安全里开「允许网格 / 图像 API」，客户端还有内存上限（Studio 都不管），
  --   解不出来科技树就只剩白色剪影 / 空着。tools/models/picatlas.py 把三套图拼成 1024² 的图集写进 models/ui/picatlas.glb
  --   （N_uiatlas<张>__Body，Studio「导入 3D」时贴图上传成普通图片，Imports.lua 收进 Imported.Scenery），位置表在 ReplicatedStorage.PicAtlas：
  --   导入了就一直用它（Studio 里也是）——ImageLabel.Image = 那张图集、ImageRectOffset / ImageRectSize 截出这一幅，不建 EditableImage；
  --   没导入：照旧现解（Studio、开了 API 的游戏能用），解不出输出窗口提示去导入 picatlas.glb
  local atlasMap, atlasIds, atlasNext, atlasCache = nil, nil, 0, {}
  local warnedAtlas = false
  local warnedStale, atlasStaleT = false, nil
  local function atlasTex(key)
    local imp = RS:FindFirstChild("Imported")
    local sc = imp and imp:FindFirstChild("Scenery")
    local f = sc and sc:FindFirstChild(key)
    local p = f and f:FindFirstChildWhichIsA("BasePart")
    if not p then return nil end
    local id = nil
    local sa = p:FindFirstChildOfClass("SurfaceAppearance")
    if sa then
      pcall(function() id = sa.ColorMap end)
      if (id or "") == "" then pcall(function() id = sa.ColorMapContent.Uri end) end
    end
    if (id or "") == "" and p:IsA("MeshPart") then
      pcall(function() id = p.TextureID end)
      if (id or "") == "" then pcall(function() id = p.TextureContent.Uri end) end
    end
    if (id or "") == "" then return nil end
    return id
  end
  -- 图集导入齐了没有（一张不少）：齐了记住；没齐过 3 秒再看（Imported 是开局从服务器复制过来的，可能晚到）
  local function atlasOK()
    if atlasIds then return true end
    if atlasIds == false and os.clock() < atlasNext then return false end
    if not atlasMap then
      local m = RS:FindFirstChild("PicAtlas")
      local ok, d = pcall(function() return m and require(m) end)
      atlasMap = (ok and type(d) == "table") and d or { n = 0 }
    end
    local ids = {}
    for k = 0, (atlasMap.n or 0) - 1 do
      local id = atlasTex("uiatlas" .. k)
      if not id then
        atlasIds, atlasNext = false, os.clock() + 3
        return false
      end
      ids[k] = id
    end
    -- 导入的图集是不是位置表这一版（12-01 夜）：picatlas.py 每次重排，各幅图的位置都变——地点里留着上一版导入的图集，照新位置表
    --   截出来的就是别的图（科技树里车图串位）。位置表带一个记号 sig，图集里多一小块 N_uiatlassig<sig>__Body（Imports.lua 收成
    --   Imported.Scenery.uiatlassig<sig>）：图集到齐了却没有这一块 = 旧图集，当没导入（Studio 里照旧现解），过一会儿提示重导
    if atlasMap.sig and (atlasMap.n or 0) > 0 then
      local imp = RS:FindFirstChild("Imported")
      local sc = imp and imp:FindFirstChild("Scenery")
      if not (sc and sc:FindFirstChild("uiatlassig" .. tostring(atlasMap.sig))) then
        atlasStaleT = atlasStaleT or os.clock()
        if not warnedStale and os.clock() - atlasStaleT > 8 then   -- 晚到几秒的不算（Imported 是开局从服务器复制过来的）
          warnedStale = true
          warn("[全面大战场] 地点里导入的界面图集（picatlas.glb）是旧的，和这一版脚本的位置表对不上——先不用它（不然科技树的车图、图标会串位）。"
            .. "在 Studio 里重新「导入 3D」导入 models/ui/picatlas.glb（导进 Workspace），保存再发布")
        end
        atlasIds, atlasNext = false, os.clock() + 3
        return false
      end
    end
    if (atlasMap.n or 0) == 0 then
      atlasIds, atlasNext = false, math.huge
      return false
    end
    atlasIds = ids
    return true
  end
  G.picAtlasOK = atlasOK   -- 测试用
  -- 图集里的一幅：{ atlas = { id, x, y, w, h, full }, w, h }；没导入 / 没这幅 nil
  local function atlasGet(grp, name)
    if not name or not atlasOK() then return nil end
    local ck = grp .. "/" .. name
    local c = atlasCache[ck]
    if c ~= nil then return c or nil end
    local tb = atlasMap[grp]
    local e = tb and tb[name]
    if not e then
      atlasCache[ck] = false
      return nil
    end
    c = { atlas = { id = atlasIds[e[1]], x = e[2], y = e[3], w = e[4], h = e[5], full = e[6] == 1 }, w = e[4], h = e[5] }
    atlasCache[ck] = c
    return c
  end
  -- 把一幅图装到 ImageLabel 上（图集里截一块，或者现解的 EditableImage）
  local function putPic(label, pc)
    if pc.atlas then
      local a = pc.atlas
      label.Image = a.id
      if a.full then   -- 平铺用的（单独一张）：整张
        label.ImageRectOffset, label.ImageRectSize = Vector2.zero, Vector2.zero
      else
        label.ImageRectOffset, label.ImageRectSize = Vector2.new(a.x, a.y), Vector2.new(a.w, a.h)
      end
    else
      label.ImageRectOffset, label.ImageRectSize = Vector2.zero, Vector2.zero
      label.ImageContent = pc.content
    end
  end
  local function noAtlasWarn()
    if warnedAtlas then return end
    warnedAtlas = true
    warn("[全面大战场] 界面图（科技树的车图、弹药栏的弹种图、驾驶界面的图标）用不了 EditableImage（上线的游戏要在游戏设置 → 安全里打开「允许网格 / 图像 API」），"
      .. "也没导入烘好的图集：Studio「导入 3D」导入 models/ui/picatlas.glb，保存再发布")
  end

  local cache = {}
  local broken = false   -- EditableImage 用不了：不再试
  local function decode(t)
    local w, h = t.w, t.h
    local raw = unb64(t.d)
    local buf = buffer.create(w * h * 4)   -- 新建的是全 0（透明）
    local la = t.f == "la"
    local o, i, n = 0, 1, #raw
    while i <= n do
      local b = string.byte(raw, i)
      if b == 0 then
        o += string.byte(raw, i + 1)   -- 一串透明的：跳过
        i += 2
      else
        local l, a
        if la then
          l, a = math.floor(b / 16) * 17, (b % 16) * 17
        else
          l, a = 255, b
        end
        local p = o * 4
        buffer.writeu8(buf, p, l)
        buffer.writeu8(buf, p + 1, l)
        buffer.writeu8(buf, p + 2, l)
        buffer.writeu8(buf, p + 3, a)
        o += 1
        i += 1
      end
    end
    local img = AS:CreateEditableImage({ Size = Vector2.new(w, h) })
    img:WritePixelsBuffer(Vector2.zero, Vector2.new(w, h), buf)
    return { img = img, content = Content.fromObject(img), w = w, h = h }
  end

  function G.hudIcon(name)
    local at = atlasGet("hud", name)
    if at then return at end
    local c = cache[name]
    if c ~= nil then return c or nil end
    if broken then return nil end
    if not data then
      local ok, d = pcall(function() return require(RS:WaitForChild("HudIcons", 5)) end)
      data = (ok and type(d) == "table") and d or {}
    end
    local t = data[name]
    if not t then
      cache[name] = false
      return nil
    end
    local ok, res = pcall(decode, t)
    if not ok then
      broken = true
      cache[name] = false
      noAtlasWarn()
      return nil
    end
    cache[name] = res
    return res
  end

  -- 给一个 ImageLabel 装上图标：成功返回 true（失败时 ImageLabel 不动，调用的地方显示方块拼的）
  function G.hudIconOn(label, name)
    local ic = G.hudIcon(name)
    if not ic then return false end
    local ok = pcall(putPic, label, ic)
    if ok then label:SetAttribute("Icon", name) end   -- 测试的截图工具（tools/mock/hudshot.lua）认图用
    return ok
  end

  ---------------------------------------------------------------- 写实车图（用户 11-25「主页和科技树的载具图用实拍图吧 然后角度要像战雷那样」）
  --   ReplicatedStorage.VehPics（tools/models/vehpics.py）：原模型按战雷科技树那个角度拍的彩色图，每张自己的调色板（带透明度），透明串只记个数；
  --   G.vehPic(图名) → { content, w, h }；G.vehPicOn(ImageLabel, 树枝, 型号……)：按型号找图（地面车查 veh 表，飞机、直升机查 air 表），
  --   装上就把 ImageColor3 还成白（不染色）；没有图、EditableImage 用不了返回 false（调用的地方退回白色剪影）
  local picData, picCache = nil, {}
  -- 解成像素（RGBA buffer）：gray 去色（弹药栏打空了的那格用：调色板每一色换成它的亮度）；
  --   调色板里透明度 0 的颜色也照写（弹种图的透明边外扩了两圈边缘色：缩小显示时双线性插值不把边混黑）
  local function picPixels(t, W, H, gray)
    local pal = unb64(t.p)
    local raw = unb64(t.d)
    local buf = buffer.create(W * H * 4)
    local o, i, n, last = 0, 1, #raw, W * H
    local rle = t.f == "r"   -- 弹种图：255 + 个数 = 上一个像素再重复几个（车图没有这一码，255 是第 255 色）
    while i <= n do
      local b = string.byte(raw, i)
      if b == 0 then
        o += string.byte(raw, i + 1)
        i += 2
      elseif rle and b == 255 then
        local k = string.byte(raw, i + 1)
        if o < 1 or o + k > last then error("重复码越界") end
        local q = (o - 1) * 4
        local r, g, bl, a = buffer.readu8(buf, q), buffer.readu8(buf, q + 1), buffer.readu8(buf, q + 2), buffer.readu8(buf, q + 3)
        for _ = 1, k do
          local p = o * 4
          buffer.writeu8(buf, p, r)
          buffer.writeu8(buf, p + 1, g)
          buffer.writeu8(buf, p + 2, bl)
          buffer.writeu8(buf, p + 3, a)
          o += 1
        end
        i += 2
      else
        if o >= last then error("像素比图大") end
        local q = (b - 1) * 4 + 1
        local r, g, bl, a = string.byte(pal, q, q + 3)
        r, g, bl = r or 0, g or 0, bl or 0
        if gray then
          local l = math.floor(r * 0.299 + g * 0.587 + bl * 0.114 + 0.5)
          r, g, bl = l, l, l
        end
        local p = o * 4
        buffer.writeu8(buf, p, r)
        buffer.writeu8(buf, p + 1, g)
        buffer.writeu8(buf, p + 2, bl)
        buffer.writeu8(buf, p + 3, a or 255)
        o += 1
        i += 1
      end
    end
    return buf
  end
  local function picImage(buf, W, H)
    local img = AS:CreateEditableImage({ Size = Vector2.new(W, H) })
    img:WritePixelsBuffer(Vector2.zero, Vector2.new(W, H), buf)
    return { img = img, content = Content.fromObject(img), w = W, h = H }
  end
  local function picDecode(t, W, H, gray)
    return picImage(picPixels(t, W, H, gray), W, H)
  end
  local function loadPics()   -- 型号 → 图名的对照表也在这个模块里：EditableImage 用不了（broken）也要加载（图集按图名找）
    if picData then return end
    local ok, d = pcall(function() return require(RS:WaitForChild("VehPics", 5)) end)
    picData = (ok and type(d) == "table") and d or { pics = {} }
  end
  function G.vehPic(name)
    local at = atlasGet("veh", name)
    if at then return at end
    local c = picCache[name]
    if c ~= nil then return c or nil end
    if broken then return nil end
    loadPics()
    local t = picData.pics and picData.pics[name]
    if not t then
      picCache[name] = false
      return nil
    end
    local ok, res = pcall(picDecode, t, picData.w or 240, picData.h or 120)
    if not ok then
      picCache[name] = false
      noAtlasWarn()
      return nil
    end
    picCache[name] = res
    return res
  end
  -- 型号 → 图名（地面车 veh、飞机 / 直升机 air）
  function G.vehPicName(air, id)
    loadPics()
    local tb = picData and (air and picData.air or picData.veh)
    return tb and tb[id] or nil
  end
  function G.vehPicOn(label, air, ...)
    for _, id in ipairs({ ... }) do
      local name = id and G.vehPicName(air, id)
      if name then pcall(function() label:SetAttribute("PicName", name) end) end   -- 界面截图预览（tools/mock/hud_render.py）按它画车图
      local pc = name and G.vehPic(name)
      if pc then
        local ok = pcall(putPic, label, pc)
        if ok then
          label.ImageColor3 = Color3.new(1, 1, 1)
          label:SetAttribute("Icon", "pic_" .. name)
          return true
        end
      end
    end
    return false
  end

  ---------------------------------------------------------------- 写实弹种图（用户 11-27「我需要你完全按照战雷的风格去做设计 而不是这种卡通风格……更拟真」）
  --   ReplicatedStorage.AmmoPics（tools/models/ammopics.py）：每种弹、机枪 / 机炮 / 导弹、弹药栏的工具一张 Blender 按真弹建模渲的图
  --   （横放、弹头朝右），两套：pics 显示尺寸的 2 倍、pics1 1 倍（弹药栏按格子实际几个像素选，k = 2 / 1）；编码同车图，同一套解法
  --   （透明边外扩的边缘色照写，不写黑）。
  --   11-27 美术审查之后：
  --   · 模块在这里 task.defer 提前 require（427 KB 的模块原来第一次出弹药栏那一帧才 require，前面还 WaitForChild 最多等 5 秒——
  --     模块到之前每一帧都再开一个 WaitForChild）：只等一次，没到之前 G.ammoPicState() 是 "loading"，弹药栏先空着图
  --   · 解码不在 G.ammoPic 里顺手做：G.ammoPicPump() 每调一次最多解一张（弹药栏上车时按格子排队，每帧解一张、去色的也提前解好），
  --     不再一帧里解十来张、建十来个 EditableImage
  --   · 只有 CreateEditableImage 出错才算「用不了」（apBroken）；换车时 G.ammoPicRetry() 再试一次；
  --     一张解不出（数据坏了）只记这一张失败——弹药栏看到有一格失败就整排退回剪影（不会一排里写实图、剪影混着）
  --   G.ammoPicName("ammo" | "w" | "tool", 键) → 图名（模块还没到：nil）；G.ammoPicFade(图名)：药筒伸出图外、左边要渐隐的；
  --   G.ammoPicWant(图名, 去色, k)：排进解码队列；G.ammoPic(图名, 去色, k) → { content, w, h }（解好了）/ false（解不出、没这张）/ nil（还没解）；
  --   G.ammoPicOn(ImageLabel, 图名, 去色, k)：装上返回 true；解不出 false；还没解 nil
  local apData, apState, apCache, apBroken = nil, nil, {}, false
  local apQueue = {}
  local function apStart()
    if apState then return end
    apState = "loading"
    task.spawn(function()
      local ok, d = pcall(function() return require(RS:WaitForChild("AmmoPics", 15)) end)
      if ok and type(d) == "table" and type(d.pics) == "table" then
        apData, apState = d, "ready"
      else
        apData, apState = { pics = {} }, "failed"
      end
    end)
  end
  task.defer(apStart)   -- 进游戏就开始加载（不等第一次上车）
  -- "loading" 还在加载 / "ready" 能用 / "failed" 没有模块 / "broken" 用不了 EditableImage（游戏设置没开 Mesh / Image API）
  function G.ammoPicState()
    apStart()
    if apState == "ready" and apBroken and not atlasOK() then return "broken" end
    return apState
  end
  -- 图集里的弹种图：2 倍 ammo / 1 倍 ammo1（没打 1 倍的用 2 倍那幅），去色的在 …G
  local function ammoAtlas(name, gray, k)
    local g = gray and "G" or ""
    return (k == 1 and atlasGet("ammo1" .. g, name)) or atlasGet("ammo" .. g, name)
  end
  function G.ammoPicName(kind, key)
    local tb = key and apState == "ready" and apData[kind]
    return tb and tb[key] or nil
  end
  function G.ammoPicFade(name)
    local tb = name and apState == "ready" and apData.fade
    return (tb and tb[name]) == true
  end
  local function ckey(name, gray, k) return name .. ((k == 1) and "@1" or "") .. (gray and "#g" or "") end
  local function decodeOne(name, gray, k)
    local ck = ckey(name, gray, k)
    if apCache[ck] ~= nil then return end
    local set = (k == 1) and apData.pics1 or apData.pics
    local t = (set or {})[name] or ((k == 1) and apData.pics[name]) or nil   -- 没打 1 倍的：用 2 倍那张
    if not t then
      apCache[ck] = false
      return
    end
    local okP, buf = pcall(picPixels, t, t.w, t.h, gray)
    if not okP then   -- 数据坏了：只这一张失败
      apCache[ck] = false
      return
    end
    local okI, res = pcall(picImage, buf, t.w, t.h)
    if not okI then   -- CreateEditableImage 出错：用不了（换车时再试一次）
      apBroken = true
      noAtlasWarn()
      return
    end
    apCache[ck] = res
  end
  function G.ammoPicWant(name, gray, k)
    if not name then return end
    if ammoAtlas(name, gray, k) then return end   -- 图集里有：不用解
    local ck = ckey(name, gray, k)
    if apCache[ck] ~= nil then return end
    for _, q in ipairs(apQueue) do if q[4] == ck then return end end
    table.insert(apQueue, { name, gray, k, ck })
  end
  -- 解一张（弹药栏每帧调一次）：返回还剩几张没解
  function G.ammoPicPump()
    if apState ~= "ready" or apBroken then return #apQueue end
    while #apQueue > 0 do
      local q = table.remove(apQueue, 1)
      if apCache[q[4]] == nil then
        decodeOne(q[1], q[2], q[3])
        break
      end
    end
    return #apQueue
  end
  function G.ammoPic(name, gray, k)
    if not name then return false end
    local at = ammoAtlas(name, gray, k)
    if at then return at end
    local c = apCache[ckey(name, gray, k)]
    if c == nil then return nil end
    return c
  end
  function G.ammoPicRetry()
    if not apBroken then return end
    apBroken = false
    for ck, v in pairs(apCache) do if v == false then apCache[ck] = nil end end
  end
  function G.ammoPicOn(label, name, gray, k)
    local pc = G.ammoPic(name, gray, k)
    if not pc then return pc end
    local ok = pcall(putPic, label, pc)
    if not ok then return false end
    label.ImageColor3 = Color3.new(1, 1, 1)
    label:SetAttribute("AmmoPic", gray and (name .. "#g") or name)   -- 界面截图预览（tools/mock/hud_render.py）按它画图
    label:SetAttribute("AmmoPicK", (k == 1) and 1 or 2)             -- 哪一套（1 倍 / 2 倍）
    return true
  end

  ---------------------------------------------------------------- 飞机动作栏的立体弹图标（12-02 用户「我不要这种图标」→「像战雷那样的立体弹」）
  --   ReplicatedStorage.ActionPics（tools/models/actionicons_pack.py）：wAam / wAgm / wRkt / wBomb / wFlare / mg 六张，编码同弹种图；
  --   G.actionPicOn(ImageLabel, 名字, 去色)：装上返回 true；没有模块、解不出、EditableImage 用不了返回 false（动作栏退回原来的白色图标）
  --   12-03：图集 models/ui/actpics.glb（N_uiact0__Body，同 storepics.glb）导入了就截图集（上线的游戏 EditableImage 不一定能用），
  --   去色那张是图集里的 <名字>_g；没导入照旧现解。功能格的立体图（fRadar、fPod……，FuncIcons.lua）也走这里
  --   12-04：后加的图标在第二张图集 models/ui/actpics2.glb（N_uiact1__Body；位置表第三项写着图集名）——第一张不动，导入过的不用重导
  local actData, actCache, actAtlasId, actAtlasNext = nil, {}, {}, {}
  local function actAtlas(sheet)
    sheet = sheet or actData.sheet or "uiact0"
    if actAtlasId[sheet] then return actAtlasId[sheet] end
    if os.clock() < (actAtlasNext[sheet] or 0) then return nil end
    local id = atlasTex(sheet)
    if id then actAtlasId[sheet] = id else actAtlasNext[sheet] = os.clock() + 3 end
    return id
  end
  function G.actionPicOn(label, name, gray)
    if actData == nil then
      local ok, d = pcall(function() return require(RS:WaitForChild("ActionPics", 2)) end)
      actData = (ok and type(d) == "table" and type(d.pics) == "table") and d or false
    end
    if not actData then return false end
    local ck = name .. (gray and "#g" or "")
    local at = actData.atlas and actData.atlas[name .. (gray and "_g" or "")]
    local aid = at and actAtlas(at[3])
    if aid then
      local S = actData.size or 72
      local ok = pcall(putPic, label, { atlas = { id = aid, x = at[1], y = at[2], w = S, h = S } })
      if ok then
        label.ImageColor3 = Color3.new(1, 1, 1)
        label:SetAttribute("ActionPic", ck)
        return true
      end
    end
    local pc = actCache[ck]
    if pc == nil then
      local t = actData.pics[name]
      pc = false
      if t then
        local okP, buf = pcall(picPixels, t, t.w, t.h, gray)
        if okP then
          local okI, res = pcall(picImage, buf, t.w, t.h)
          if okI then pc = res end
        end
      end
      actCache[ck] = pc
    end
    if not pc then return false end
    local ok = pcall(putPic, label, pc)
    if not ok then return false end
    label.ImageColor3 = Color3.new(1, 1, 1)
    label:SetAttribute("ActionPic", ck)
    return true
  end

  ---------------------------------------------------------------- 挂载表的写实挂弹图（用户 12-01「主页飞机挂载ui复刻这个 导弹也要用这个角度 实拍图」）
  --   ReplicatedStorage.StorePics（tools/models/storepics.py）：每种挂弹一张 Blender 按真弹尺寸建模渲的圆形小图（弹头迎着镜头、略偏一点），
  --   编码同弹种图（调色板 + 透明串 + 重复码）。图集是单独一张 models/ui/storepics.glb（N_uistore0__Body，不动原来的 picatlas.glb：
  --   没重新导入的老图集照样对得上）：导入了就截图集，没导入现解成 EditableImage；都不行返回 nil（挂载表退回方块拼的正面图）
  --   G.storePic(武器型号) → { atlas | content, w, h }；G.storePicOn(ImageLabel, 武器型号) → 装上了 true
  local spData, spCache, spAtlasId, spAtlasNext = nil, {}, nil, 0
  local function spLoad()
    if spData then return spData end
    local ok, d = pcall(function() return require(RS:WaitForChild("StorePics", 5)) end)
    spData = (ok and type(d) == "table" and type(d.pics) == "table") and d or { pics = {}, w = {}, atlas = {} }
    return spData
  end
  -- 图集导入了没有（没导入过 3 秒再看：Imported 是开局从服务器复制过来的，可能晚到）
  local function spAtlas()
    if spAtlasId then return spAtlasId end
    if os.clock() < spAtlasNext then return nil end
    local id = atlasTex(spLoad().sheet or "uistore0")
    if id then spAtlasId = id else spAtlasNext = os.clock() + 3 end
    return id
  end
  function G.storePicName(wid)
    local d = spLoad()
    return wid and d.w and d.w[wid] or nil
  end
  function G.storePic(wid)
    local d = spLoad()
    local name = G.storePicName(wid)
    if not name then return nil end
    local S = d.size or 64
    local at = d.atlas and d.atlas[name]
    local aid = at and spAtlas()
    if aid then return { atlas = { id = aid, x = at[1], y = at[2], w = S, h = S }, w = S, h = S } end
    local c = spCache[name]
    if c ~= nil then return c or nil end
    if broken then return nil end
    local t = d.pics[name]
    if not t then
      spCache[name] = false
      return nil
    end
    local okP, buf = pcall(picPixels, t, S, S, false)
    if not okP then
      spCache[name] = false
      return nil
    end
    local okI, res = pcall(picImage, buf, S, S)
    if not okI then   -- EditableImage 用不了（上线的游戏没开权限）：不再试，提示去导入图集
      broken = true
      noAtlasWarn()
      return nil
    end
    spCache[name] = res
    return res
  end
  function G.storePicOn(label, wid)
    local pc = G.storePic(wid)
    if not pc then return false end
    local ok = pcall(putPic, label, pc)
    if not ok then return false end
    label.ImageColor3 = Color3.new(1, 1, 1)
    label:SetAttribute("StorePic", G.storePicName(wid))   -- 测试、界面截图预览认图用
    return true
  end

  ---------------------------------------------------------------- 飞机俯视图（用户 12-06「飞机小图标太假」）
  --   ReplicatedStorage.AirTop（tools/models/airtop.py）：每架飞机的原模型从正上方投影、按零件分层的白色蒙版（左下损伤图，WtAir.lua）、
  --   兵种图标（WtIcons.lua：cls/fighter16 ……）、自己那架的整机剪影（TankHud.lua 圆形小地图正中：<模型键>/self）。
  --   图集 models/ui/airtop.glb（N_uiairtop<张>__Body + 记号块 N_uiairtopsig<sig>__Body）导入了就截图集；没导入 / 导入的是旧的，现解成 EditableImage；
  --   都不行返回 false（调用的地方退回原来方块拼的）
  --   G.airTop() → 整张表（没有模块 nil）；G.airTopKey(飞机定义) → 用哪个模型键（AirDefs 的 id / like / base 照 ImportedAir.alias）；
  --   G.airTopOn(ImageLabel, 名字) → 装上了 true（名字：<模型键>/<层>、<模型键>/self、cls/<兵种><16 | 32>）
  local atData, atCache, atIds, atNext = nil, {}, nil, 0
  local function atLoad()
    if atData == nil then
      local ok, d = pcall(function() return require(RS:WaitForChild("AirTop", 2)) end)
      atData = (ok and type(d) == "table" and type(d.at) == "table" and type(d.m) == "table") and d or false
    end
    return atData or nil
  end
  function G.airTop() return atLoad() end
  local iaMod = nil
  function G.airTopKey(d)
    local A = atLoad()
    if not (A and type(d) == "table") then return nil end
    if iaMod == nil then
      local ok, m = pcall(function() return require(RS:WaitForChild("ImportedAir", 2)) end)
      iaMod = (ok and type(m) == "table") and m or false
    end
    local al = iaMod and iaMod.alias or {}
    for _, id in ipairs({ d.id or false, d.like or false, d.base or false }) do
      local k = id and al[id]
      if type(k) == "string" then
        if string.sub(k, -1) == "~" then k = string.sub(k, 1, -2) end
        if A.m[k] then return k end
      end
    end
    return nil
  end
  -- 图集导入了没有、是不是这一版（记号块 uiairtopsig<sig>）；没有过 3 秒再看（Imported 是开局从服务器复制过来的，可能晚到）
  local function atAtlas()
    if atIds then return atIds end
    if os.clock() < atNext then return nil end
    local A = atLoad()
    if not A then return nil end
    local imp = RS:FindFirstChild("Imported")
    local sc = imp and imp:FindFirstChild("Scenery")
    local ok = sc ~= nil and sc:FindFirstChild("uiairtopsig" .. tostring(A.sig)) ~= nil
    local ids = {}
    if ok then
      for k = 0, (A.sheets or 1) - 1 do
        local id = atlasTex("uiairtop" .. k)
        if not id then
          ok = false
          break
        end
        ids[k] = id
      end
    end
    if not ok then
      atNext = os.clock() + 3
      return nil
    end
    atIds = ids
    return ids
  end
  -- 4 位不透明度游程码：0x00 n 透明 n 个、0x0F n 不透明 n 个、别的一个字节一个半透明像素（值 / 15）；颜色都是白的（ImageColor3 染）
  local function atPixels(s, w, h)
    local raw = unb64(s)
    local buf = buffer.create(w * h * 4)
    local o, i, n, last = 0, 1, #raw, w * h
    local function put(a)
      local p = o * 4
      buffer.writeu8(buf, p, 255)
      buffer.writeu8(buf, p + 1, 255)
      buffer.writeu8(buf, p + 2, 255)
      buffer.writeu8(buf, p + 3, a)
      o += 1
    end
    while i <= n and o < last do
      local b = string.byte(raw, i)
      if b == 0 then
        o += string.byte(raw, i + 1)
        i += 2
      elseif b == 15 then
        for _ = 1, string.byte(raw, i + 1) do put(255) end
        i += 2
      else
        put(b * 17)
        i += 1
      end
    end
    return buf
  end
  function G.airTopOn(label, name)
    local A = atLoad()
    local e = A and A.at[name]
    if not e then return false end
    local ids = atAtlas()
    if ids and ids[e[1]] then
      local ok = pcall(putPic, label, { atlas = { id = ids[e[1]], x = e[2], y = e[3], w = e[4], h = e[5] } })
      if ok then
        label:SetAttribute("AirTop", name)   -- 测试、界面截图预览（tools/mock/hud_render.py）认图用
        return true
      end
    end
    local pc = atCache[name]
    if pc == nil then
      pc = false
      local s = A.d and A.d[name]
      if s and not broken then
        local okP, buf = pcall(atPixels, s, e[4], e[5])
        if okP then
          local okI, res = pcall(picImage, buf, e[4], e[5])
          if okI then
            pc = res
          else   -- EditableImage 用不了（上线的游戏没开权限）：不再试，提示去导入图集
            broken = true
            noAtlasWarn()
          end
        end
      end
      atCache[name] = pc
    end
    if not pc then return false end
    local ok = pcall(putPic, label, pc)
    if ok then label:SetAttribute("AirTop", name) end
    return ok
  end
end

return HudArt

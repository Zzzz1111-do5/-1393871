# 战雷 / 3A 游戏的优化做法，和本游戏照着改了什么（11-29）

用户 11-29：「导入建模后游戏里卡的要死」「目前游戏地图不是很精细反而特别卡」「你去调研战雷以及各种3a游戏的具体优化方案吧」。

## 一、调研

### 战雷（Dagor 引擎，官方开发日志能查到的）
- 地面细节：位移贴图 + 曲面细分，只在镜头附近把地面几何细分出来（远处不细分）。
  见 [Dagor 5.0 新地形技术](https://warthunder.com/en/news/5341-development-dagor-engine-5-0-new-landscape-creation-technology-en)、
  [位移贴图：泥地和水坑](https://warthunder.com/en/news/5310-development-dagor-engine-5-0-displacement-mapping-mud-and-puddles-en)。
- 地面上的小物件（碎石、草）在显卡上现生成（Dagor 6.0），不占磁盘、不拖慢加载。
- 树、房子这些「渲染实例」各档画质的可见距离统一（2021 年起，掩护物不因画质低而消失）；低画质省的是草、碎石、云、反射这些不影响玩法的东西。
  见 [战雷设置指南（第三方）](https://www.switchbladegaming.com/game-settings/war-thunder-best-settings/)。

### 3A 通用
- **远景替身 / HLOD**：远处把一片东西合成一个粗模，或者换成贴图替身（impostor），不画原模型。
  见 [GDC：HLOD 能不能救你的游戏](https://www.gdcvault.com/play/1034762/Can-HLOD-save-your-game)。
- **天边的远山烘进天空盒**：远到没有视差的山、建筑画进天空盒或全景图，几乎不花钱。
  见 [Skybox（维基百科）](https://en.wikipedia.org/wiki/Skybox_(video_games))。
- **植被在显卡上按密度图摆**：地平线 Zero Dawn 场景里同时十万多个物件，显卡平均只花约 0.25 毫秒。
  见 [GDC 2017：地平线 Zero Dawn 的显卡程序化摆放](https://www.guerrilla-games.com/read/gpu-based-procedural-placement-in-horizon-zero-dawn)。
- **草的远近分档**：对马岛的草远处减少根数、把叶片加宽，过渡时挪顶点、不突变。
  见 [GDC：对马岛的程序化草](https://gdcvault.com/play/1027214/contactUs)。
- **遮挡剔除**：巫师 3 用 Umbra 自动算可见性，比手放遮挡体省人力。
  见 [巫师 3 的可见性和流式加载](https://fr.slideshare.net/Umbra3/solving-visibility-and-streaming-in-the-the-witcher-3-wild-hunt-with-umbra-3)。

### Roblox 自己的规则（官方文档）
- **预算**：基准设备上控制在 1000 次绘制调用以内、100 万个三角形以内。
  见 [Design for performance](https://create.roblox.com/docs/performance-optimization/design)。
- **合并绘制**：同一个网格资源反复复制，引擎自动合并成一次绘制；同一个模型重复导入会拿到不同的资源编号，就合并不了。
  见 [Improve performance](https://create.roblox.com/docs/performance-optimization/improve)。
- **阴影**：投影子开销大，远处和小零件关掉 CastShadow。
- **网格精度**：RenderFidelity 的 Automatic 按离镜头的距离分档（250 格内最细、500 格外最粗），Precise 一直最细，
  Performance「尽量保画质、为了帧数必要时牺牲外观」。见 [RenderFidelity](https://create.roblox.com/docs/reference/engine/enums/RenderFidelity)。
  （11-29 第六包更正：上一版照「植被用 Performance」把山体、树、房子全改了，山成了一块块棱角，见下面「四」）
- **半透明**：半透明零件单独算一笔开销，能少就少。
  见 [MicroProfiler 标签表](https://create.roblox.com/docs/performance-optimization/microprofiler/tag-table)。
- **剔除**：引擎自动做视锥剔除和遮挡剔除（遮挡剔除 2024 年底上线）。
  见 [遮挡剔除公告](https://devforum.roblox.com/t/studio-beta-introducing-occlusion-culling/3250604)。
- **叶子这种硬边镂空**：SurfaceAppearance.AlphaMode = Transparency，零件 Transparency = 0，走镂空，便宜。
  见 [PBR 贴图（SurfaceAppearance）](https://create.roblox.com/docs/art/modeling/surface-appearance)。
- **云**：引擎自带的云比自己拿透明片拼的云便宜（论坛经验）。
  见 [Dynamic Skies 讨论](https://devforum.roblox.com/t/dynamic-skies-are-getting-cloudy/869476)。
- **远处的模型**：Model.LevelOfDetail = StreamingMesh / SLIM 会在串流半径外画粗模（要开 StreamingEnabled、地点发布过）。
  见 [ModelLevelOfDetail](https://create.roblox.com/docs/reference/engine/enums/ModelLevelOfDetail)。

## 二、对照本游戏（雪山图）

- **山体**：谷外 27 座山加起来约 197 万个三角形，其中岩石扫描山（rockscan）一座就有 77.7 万，远超 100 万的预算。原来内圈的山全投影子。
- **树**：12500 棵冬季树，原来每棵整棵画到 1170 格外。
- **叶片**：冬季树包的叶片材质是 glTF 的 MASK（镂空），导进 Roblox 后 AlphaMode 不是 Transparency，叶片卡片画成了实心的深色一团。
  这就是截图里雪地上的黑色「晶体」，和天上那一大片。体积云是 BLEND，所以导进来是对的。
- **云**：体积云 150 团，每团 3～6 朵、每朵 57 片透明切片，摆到 14000 格。
- **重复导入**：命令栏打不开，删旧零件那一行跑不了，同一辆车两套零件都收了进来。

## 三、这次改了什么（11-29）

| 做法（出处） | 本游戏 | 用户要不要动手 |
|---|---|---|
| 远景不进阴影贴图（战雷 / 3A） | 山体一律不投影子 | 不用 |
| 植被远近分档（3A 替身） | 冬季树近处（约 340 格）整棵，再远只画一层轮廓片，零件数少一半以上 | 不用 |
| 叶片镂空（Roblox 文档） | 运行时把叶片的 AlphaMode 改成 Transparency；改不了、或者贴图加载失败，就换零件拼的雪松，不再画成实心的卡片 | 不用；想要原模型叶子：重导 scenery/winter.glb |
| 少用半透明（Roblox 文档） | 体积云 150 → 80 团，最远 14000 → 10000 格（第六包整个去掉了，见「四」） | 不用 |
| 网格精度 Performance（Roblox 文档） | 插件在 Studio 里把山体、树、房子的网格改成 Performance（第六包改回来了，见「四」） | 更新一次插件 |
| 重复资源去重（Roblox 文档） | 开服时同名零件只留最后导入的那份；名字对不上、留在 Workspace 里的导入模型先收起来不画 | 不用 |

后面还能做的：
- 把岩石扫描山减面到原来的五分之一、icy 减到四成（Blender 做，用户要重导 snow/ 下两个文件）。
- 远山烘进天空盒。
- 房子用 SLIM 远景（要地点发布过、开着 Team Create）。

## 四、11-29 第六包：画质要高、还要更流畅

用户 11-29：「这些低画质山看起来太难受了 而且天上有时候还会有建模 然后开镜又开始自动旋转了 然后游戏还是卡的不行」「我想要游戏画质更高 现在画质不咋样 然后 游戏要更流畅」。

| 问题 | 原因 | 改法 |
|---|---|---|
| 山一块块棱角 | 上一版插件把山体网格改成 Performance（为了帧数牺牲外观）；而且这几座山离交战区 5～16 公里，就算 Automatic 也一直是最粗的一级 | 插件把谷外雪山改成 Precise（一直最细：19 座 icy 各 5.8 万、7 座 wmsnow 各 1.4 万个三角形，共约 120 万个、不投影子）；岩石扫描山（一座 77.7 万个三角形）Automatic；房子、树改回 Automatic |
| 天上一块块的「建模」 | 雪山上空几百朵透明切片拼的云（一朵三个方向各 19 片），别的图五百多个半透明球拼的积云：侧着看、贴图没加载出来时就是一块块片和球 | 两套都去掉，只留 Roblox 自带的体积云（Terrain.Clouds，跟着太阳受光、能钻进去），盖得多一点、厚一点补上 |
| 卡 | 透明的切片、球一层层叠着画（几千层透明的排序、填满屏幕）是显卡最贵的一样 | 同上：去掉 |
| 白天下过暴风雨，云一直是深灰蓝 | 暴风雨按开局那一刻的夜色插颜色，雨停回到夜色 | 钟点给的颜色再按暴风雨压暗 |
| 地图「望不到头」（用户「战雷怎么做到那么大那么精致的地图还不卡的」「那你就这么做」） | 战雷 / 3A：几十公里外没有视差的山画进天空盒 | tools/snow/skyfar.py 用本仓库的山体模型在 Blender 里摆八道雪原上的山脉（3.6～9.5 万格外）、加天空渐变和大气雾，烘成天空盒六个面（models/snow/skyfar.glb，0.3 MB）；白天挂上，夜里照旧银河。真山体一座几万个三角形，这些一个都不花 |
| 开镜「自己转」 | 猎歼式火控按 R 测距、激光打在车上自动跟踪，瞄准线跟着那辆车转；鼠标一帧挪 8 以上才解除，微调解不掉 | 鼠标累计挪 2 以上、按方向键就解除；第一次锁上提示 |

Studio 里测试时的画质还看 Studio 自己的设置：File → Studio Settings → Rendering 里的 Editor Quality Level（Automatic 在场景重的时候会降档：远处更粗、影子更少），
想看最好的效果设到 Level 21，卡就往下调几档（见 [Studio 画质设置讨论](https://devforum.roblox.com/t/basic-guide-improving-view-quality-level-in-roblox-studio/436414)）。


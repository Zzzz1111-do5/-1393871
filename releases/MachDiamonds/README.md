# 全面大战场 · 飞机马赫环

加力尾焰由游戏的发动机输出驱动。推满油门后，先升转，再点火。第一道亮峰从喷口向后传，稳定时各颗亮核留在原位轻微跳动。双发有独立相位，收油后喷口短暂余红，断油和发动机损坏时立即熄灭。机身的音障凝结云与音爆仍由原来的飞行特效处理。

[播放或下载 F-15C 动画预览](Preview.mp4?raw=1) · 11.5 秒，脚本数据离线渲染。

## 打开游戏

三个文件按用途选一个即可。完整地点和全量更新包的构建标识为 `12-19 20:48 c1e1acb`。

| 使用场景 | 文件 | 操作 |
| --- | --- | --- |
| 直接试玩 | [RobloxTotalBattlefield.zip](RobloxTotalBattlefield.zip?raw=1) | 解压后用 Roblox Studio 打开里面的 .rbxlx，按 F5。 |
| 在已有模型的工程中只换飞机特效 | [MachDiamonds.rbxmx](MachDiamonds.rbxmx?raw=1) | 按下方步骤只替换客户端的三个模块。 |
| 已经在用全量脚本更新流程 | [ScriptsUpdate.zip](ScriptsUpdate.zip?raw=1) | 解压后按仓库的 ScriptsUpdate 流程更新全部脚本。保存好本地自定义代码。 |

完整地点保留仓库原有场景设置和零件版飞机。单独导入过的外观模型保存在使用者的 Studio 工程内。仓库根目录同名的两个未压缩文件保留旧构建。

## 在已有工程中只换三个模块

1. 停止运行，另存工程副本。以下步骤适用于该仓库的全面大战场，三个模块依赖它的飞行系统。
2. 把补丁文件从本地插入临时空文件夹，里面应有 `Afterburner`、`AirModels`、`Fly` 三个 ModuleScript。
3. 在 `StarterPlayer → StarterPlayerScripts → Client` 下换入这三个模块。每个名字保留一份，旧模块移出 Client。保留其余脚本和导入模型。若有自行改动过的同名模块，可按源码提交合并修改。
4. 开始测试。驾驶带加力的飞机，从侧后方观察，持续推过军推，等转速升高并点火。缓慢收油，再从正后方、斜后方看喷口。游戏里用的是原有油门与 Rpm 通道，没有新增网络事件。

## 验证

在仓库根目录运行以下模拟测试，需要 Python 3 和 Lua 5.4 动态库。

```sh
python3 tools/mock/run.py tools/mock/abdia.lua
python3 tools/mock/run.py tools/mock/afterburner.lua
python3 tools/mock/run.py tools/mock/airnoz.lua
python3 tools/mock/run.py tools/mock/jeteng.lua
```

这次四组专项测试共 182 项通过。覆盖军推、点火、熄火、双发、昼夜、高度、视角、距离、热态复燃、扁喷口投影、推力矢量和不同帧率。近景约 700 格内才显示激波，距离越远光晕和粒子越早淡出。

模拟测试无法验证 Studio 渲染、真机帧率或所有设备的泛光强度。全项目另有可在旧版复现的地图变量检查、停机位生成、雷达显示和旧版导弹小窗测试问题。本次保留原有功能。

## 预览素材

预览使用客户端脚本逐帧导出的动画和仓库中的两项模型，采用离线灯光、粒子和云层。前段慢动作在画面上单独标出。

- F-15A Eagle，mgg8，[模型来源](https://sketchfab.com/3d-models/f-15a-eagle-usaf-76-0020-duxford-524f9394057e46ec8424d4a356f794b7)，CC0。
- F-15 SE Thrust Vector Nozzle，ACshibu，[模型来源](https://sketchfab.com/3d-models/f-15-se-thrust-vector-nozzle-46f9e71656f84a509eca268aaddf2cbc)，[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)，按喷口尺寸缩放并驱动调节片动画。

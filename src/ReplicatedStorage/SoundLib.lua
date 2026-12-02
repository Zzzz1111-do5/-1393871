--!optimize 2
-- 全面大战场——真录音（用户 11-21：声音要逼真，「你来处理声音找音源」）
--   都是 Roblox 创作者商店里公开的音频（任何游戏都能直接用，不用自己上传），挑的是认证创作者上传、名字写清楚是什么的：
--   · ProSoundEffects：Roblox 2022 年买下授权、免费给所有游戏用的专业音效库（步枪、爆炸、子弹呼啸、跳弹、金属撞击、音爆）
--   · Red Bear Community（认证群组）：炮弹和航弹爆炸（坦克炮 11-29 换成了 ProSoundEffects 的）
--   · 其他认证创作者：坦克发动机、喷气发动机、休伊直升机旋翼、舰船发动机、导弹发射、12.7 毫米机枪
--   Fx.lua 开局预载：哪个载不下来（被删、被设成私有、没网）就退回原来用 Roblox 自带声音叠出来的那个，不会没声音
--   每项：ids 几个录音（每次随机挑一个）、vol 音量、s 播放速度范围、loop 循环（true 整段循环；{ 起, 止 } 只循环这一段）、len 大概多长（秒）、src 出处
return {
	-- 坦克炮（用户 11-29「坦克开炮声音和装填声音目前都不号（好）」——整套重做，全换成能下载下来量过的 ProSoundEffects 录音，Fx.lua tankGunSnd）：
	--   原来的毛病（下载 Ogg、按 1.5 千赫以上 / 160 赫兹以下两段包络量的）：炸裂层四条迫击炮爆炸里有两条（Mortar Explosion 2、5）0.34 秒后又炸一下，
	--   高频那一下只比头一下低 3～5 分贝——一炮听着像「砰、砰」两声；低频冲击、回声截得太长，一记接一记地「咚、咚」；
	--   车外本体那条（Red Bear Community 的录音，名字像游戏里扒的）下载不下来、量不了起爆点，跟别的层对不齐。
	--   reg：每条录音截哪一段 { 起, 止, 最后淡出几秒 }（秒，录音自己的时间）；hit：从截取起点到最响那一下多少秒（装填声按它对时间）
	--   本体 tankGun：巴雷特 M82 .50 单发（起爆 5 毫秒到顶，30～250 赫兹占一半多）放慢到 0.55 倍上下：炮口那一下的冲击、低频都在，
	--     录音里 0.26～0.34 秒那一下地面反射放慢以后变成半秒上下的一声回响；只截开头 1.3～1.4 秒（后面是底噪），最后半秒淡出
	--     （第 4 条 0.14 秒就有一下很响的反射、第 8 条 0.18 秒又是一下脆的：不用）
	tankGun = { ids = { 9118173739, 9118173999, 9118173988 }, vol = 2.2, s = { 0.53, 0.58 }, len = 1.4,
		reg = { [9118173739] = { 0, 1.4, 0.5 }, [9118173999] = { 0, 1.4, 0.5 }, [9118173988] = { 0, 1.3, 0.5 } },
		src = "ProSoundEffects：Rifle Single Shots 1、2、3（Barrett M82 .50 Cal, Single Shots）" },
	--   车里（自己在炮长镜 / 车内开炮）：同三条放得更慢、Fx 再压掉高音——闷、沉的一记「嗵」
	tankGunIn = { ids = { 9118173739, 9118173999, 9118173988 }, vol = 2.1, s = { 0.46, 0.5 }, len = 1.4,
		reg = { [9118173739] = { 0, 1.4, 0.6 }, [9118173999] = { 0, 1.4, 0.6 }, [9118173988] = { 0, 1.3, 0.6 } },
		src = "ProSoundEffects：Rifle Single Shots 1、2、3" },
	--   炸裂 gunCrack：迫击炮爆炸开头那一下尖的（1～4 千赫，50 毫秒）+ 紧跟的一记沉的（四五十赫兹）——只用只炸一下的 1、3（3 截到 0.5 秒）
	gunCrack = { ids = { 9116973350, 9116973611 }, vol = 1.4, s = { 0.86, 0.94 }, len = 0.6,
		reg = { [9116973350] = { 0, 0.56, 0.15 }, [9116973611] = { 0, 0.5, 0.2 } },
		src = "ProSoundEffects：Mortar Explosion 1、3" },
	--   低频冲击 gunSub：压力波那一记「咚」——Big Low-End Impacts 1、3、4 各截一记（起爆前一点点起、1.5 秒左右、后 0.6 秒淡出，后面再鼓起来的那几下不要）
	gunSub = { ids = { 9113435763, 9113436052, 9113436063 }, vol = 1.3, s = { 0.95, 1.02 }, len = 1.5,
		reg = { [9113435763] = { 0.06, 1.5, 0.6 }, [9113436052] = { 0.2, 1.6, 0.6 }, [9113436063] = { 0.15, 1.5, 0.6 } },
		src = "ProSoundEffects：Big Low-End Impacts 1、3、4" },
	--   回声 gunTail：炮声撞到山、楼上滚回来的一长串低沉轰隆——Thunder Distant Boom Thud Rapid Hits 13（0.5～3 秒、八九十赫兹）、
	--     Thunder Cracks Big Rumbling Blasts Booming 2（0.25 秒起、一秒以后剩低沉的滚动）；最后一秒淡出
	gunTail = { ids = { 9120017668, 9120016021 }, vol = 1.3, s = { 0.92, 1.04 }, len = 3.4,
		reg = { [9120017668] = { 0.4, 3.6, 1 }, [9120016021] = { 0.2, 3.8, 1.2 } },
		src = "ProSoundEffects：Thunder Distant Boom Thud Rapid Hits 13、Thunder Cracks Big Rumbling Blasts Booming 2" },
	--   远处 gunFar：一两公里外听到的一记闷闷的「咚」——Artillery Distant 2 最后那一记（1.25 秒起、七八十赫兹、三秒多散完）、Artillery Distant 3 第一记
	gunFar = { ids = { 9113169432, 9113169435 }, vol = 1.8, s = { 0.95, 1.05 }, len = 3.4,
		reg = { [9113169432] = { 1.18, 4.6, 1 }, [9113169435] = { 0.82, 1.36, 0.2 } },
		src = "ProSoundEffects：Artillery Distant 2、Artillery Distant 3（Deep Booms, Fire and Deep Explosions）" },
	--   车里的炮闩、抛壳 gunMech：开炮后炮闩自己打开、药筒弹出来的金属咔嗒、叮当（Howitzer Tank 12、9：Interior, Loading Shell, Large Metal Clunks, Springy Ring Off）
	gunMech = { ids = { 9114842503, 9114842256 }, vol = 3, s = { 0.9, 1 }, len = 1.4,
		reg = { [9114842503] = { 0.02, 1.15, 0.3 }, [9114842256] = { 0, 1.6, 0.4 } },
		src = "ProSoundEffects：Howitzer Tank 12、Howitzer Tank 9" },
	-- 装填（Fx.lua G.tankReloadSnd：自己车的主炮按装填剩下几秒放；车里响、车外第三人称轻一点）：
	--   relOut 装填手从弹架上抽出一发（金属磕碰、闷的一下：Mortar Shells — Removed from Case, Dull, Heavy Metal Movements）
	relOut = { ids = { 9116974551, 9116974550, 9116974042 }, vol = 1.6, s = { 0.82, 0.9 }, len = 0.8,
		reg = { [9116974551] = { 0.13, 0.7, 0.2 }, [9116974550] = { 0.08, 0.7, 0.2 }, [9116974042] = { 0.26, 1.2, 0.3 } },
		hit = { [9116974551] = 0.04, [9116974550] = 0.05, [9116974042] = 0.2 },
		src = "ProSoundEffects：Mortar Shells 8、6、1" },
	--   relRam 推弹入膛：弹往膛里一滑、到底「咚」一下（Mortar Load — Canister Drop, Metallic Slide, Barrel Impact：截滑进去那段到撞底那一下）
	relRam = { ids = { 9116973855, 9116974047 }, vol = 1.7, s = { 0.86, 0.94 }, len = 0.9,
		reg = { [9116973855] = { 0.38, 1.24, 0.15 }, [9116974047] = { 0.12, 1.03, 0.15 } },
		hit = { [9116973855] = 0.53, [9116974047] = 0.5 },
		src = "ProSoundEffects：Mortar Load 1、3" },
	--   relClose 炮闩关上「咔—嚓」：重型闩锁机构一开一合的头一组（小的一声、一下、锁死那一下最响；放慢一点更沉）——锁死那一下对在装好的那一刻
	relClose = { ids = { 9116545827, 9116545335, 9116545605, 9116545245 }, vol = 2, s = { 0.78, 0.86 }, len = 0.9,
		reg = { [9116545827] = { 1.04, 1.75, 0.2 }, [9116545335] = { 1.48, 2.2, 0.2 }, [9116545605] = { 1.17, 1.8, 0.2 }, [9116545245] = { 2.12, 2.9, 0.25 } },
		hit = { [9116545827] = 0.38, [9116545335] = 0.4, [9116545605] = 0.38, [9116545245] = 0.32 },
		src = "ProSoundEffects：Metal Clunks Heavy Latch Mechanism 8、3、6、1（Heavy Latch Mechanism, Slight Spring Ring, Weapon Arming）" },
	--   relMotor 自动装弹机：转盘 / 弹舱电机转一圈、停下来那一下（Hydraulic Pallet Lift 10、14：Motor Whine, Stop Impact；Servo Shut Off Giant Machine 4、1）
	relMotor = { ids = { 9114854551, 9114854729, 9125925576, 9125925375 }, vol = 1.3, s = { 0.8, 0.9 }, len = 1.8,
		reg = { [9114854551] = { 0.12, 2, 0.3 }, [9114854729] = { 0.08, 1.6, 0.3 }, [9125925576] = { 0.08, 2.0, 0.4 }, [9125925375] = { 0.08, 2.0, 0.4 } },
		src = "ProSoundEffects：Hydraulic Pallet Lift 10、14，Servo Shut Off Giant Machine Mechanical Quick 4、1" },
	-- 炮弹打在地上（Fx.lua kineticHit、boomSound）：
	--   dirtHit 穿甲弹、钢针扎进土里：一下脆的「砰」+ 掀起来的土噼里啪啦落下（Dirt Explosion：Sharp Bang, Fallout；短的这三条）
	dirtHit = { ids = { 9114086657, 9114086949, 9114086583 }, vol = 1.4, s = { 0.98, 1.1 }, len = 1.9,
		src = "ProSoundEffects：Dirt Explosion 1、1、4（Sharp Bang, Blast, Fallout）" },
	--   dirtBlast 榴弹、炸弹炸在土里：爆炸声底下叠一层土被掀起来、砸下来的声音（Dirt Explosion 长的这三条）
	dirtBlast = { ids = { 9114086405, 9114086424, 9114087096 }, vol = 1.3, s = { 0.88, 0.98 }, len = 3.6,
		src = "ProSoundEffects：Dirt Explosion 1、2、3（Sharp Bang, Blast, Fallout）" },
	--   debrisRain 近处炸完半秒，碎土、石子哗啦啦落一地（Debris Rain：Short Gravel and Dirt Falls）
	debrisRain = { ids = { 9114034406, 9114034463, 9114034537 }, vol = 0.9, s = { 0.95, 1.05 }, len = 3.8,
		src = "ProSoundEffects：Debris Rain 1–3（Short Gravel and Dirt Falls）" },
	-- 爆炸：大（航弹、导弹）、中（坦克炮弹、火箭弹）、小（手雷、迫击炮、小口径）
	boomL = { ids = { 18245339193, 9117876720 }, vol = 2, s = { 0.92, 1.02 }, len = 7,
		src = "Red Bear Community：500lb_bomb_explosion_close_03；ProSoundEffects：Power Explosions Big Heavy Searing Boom 1" },
	boomM = { ids = { 18245316227, 9114362266, 9114362264 }, vol = 1.6, s = { 0.95, 1.08 }, len = 6,
		src = "Red Bear Community：Shell_explosion_large_mid_02；ProSoundEffects：Explosions 4、Explosions 5" },
	boomS = { ids = { 9119236749, 9119236757 }, vol = 1.3, s = { 0.95, 1.1 }, len = 3,
		src = "ProSoundEffects：Small Explosion 1、Small Explosion 2" },
	-- 枪
	rifle = { ids = { 9118173739, 9118173999, 9118173988, 9118173992 }, vol = 0.9, s = { 0.96, 1.06 }, len = 3,
		src = "ProSoundEffects：Rifle Single Shots 1–4" },
	hmg = { ids = { 90006135469253, 133704528245805 }, vol = 1, s = { 0.95, 1.05 }, len = 2.5,
		src = "Obamacaremathlab：50 Caliber heavy machine gun fire once (2)、50 Caliber HMG fire once sound effect (3)" },
	-- 车上的机枪、机关炮（用户 11-28「机枪机炮的音效不太好听」，照战雷；Fx.lua G.gunSnd）：
	--   并列机枪（7.62）：M4A1 的整段连发录音（描述写着「Crack of Automatic Fire……Bigger Low End」的两条，录音里约 740 / 757 发 / 分）——
	--   按住时循环其中整数发的那一段（cut.loop：起止都在两发之间的过零点，接缝不响），松开放最后一发起到回声完（cut.tail 起、cut.len 止）；
	--   rpm 录音里的射速（按这挺枪的射速微调播放速度）。分析：下载 Ogg、按包络找每发的起点、自相关定射速、48 kHz 上对过零点
	mg762 = { ids = { 9113185032, 9113183802 }, vol = 1, s = { 1, 1 }, len = 5.4,
		rpm = { [9113185032] = 740, [9113183802] = 757 },
		cut = { [9113185032] = { loop = { 0.16081, 0.73119 }, tail = 0.87009, len = 3.69 },
			[9113183802] = { loop = { 0.3622, 1.59109 }, tail = 1.948, len = 5.36 } },
		src = "ProSoundEffects：Assault Rifle 18、Assault Rifle 19（M4A1 Carbine, Crack of Automatic Fire, Series of Bursts, Bigger Low End）" },
	--   大口径机枪、机关炮、慢的航炮：巴雷特 M82 的单发（.50 BMG，和 M2 重机枪同一种 12.7×99 毫米弹；开头一下很冲、0.1 秒后是回声，
	--   30～300 赫兹占一半多）——一发一发按射速放，口径越大放得越慢越低沉；同上面 rifle 那四条
	bmg50 = { ids = { 9118173739, 9118173999, 9118173988, 9118173992 }, vol = 1, s = { 0.98, 1.02 }, len = 3.4,
		src = "ProSoundEffects：Rifle Single Shots 1–4（Barrett M82 .50 Cal, Single Shots）" },
	-- 高射速航炮（M61、GAU-8、GSh-6-23、GSh-30-2、加特林机枪……；用户 12-01「航炮声音也不一样」，照战雷——战雷的航炮是一声连成片的
	--   「嗡——」/「brrrt」，松开有一截回声；原来这里循环的是 Roblox 自带爆炸声起爆的那一小段，像电锯）：加特林的整段连发录音
	--   （一秒 44 发上下，带金属的回响）——按住时循环其中整数发的那一段，松开放最后一发起到回声完的那截（cut，同 mg762）；rps 录音里一秒几发。
	--   Fx.lua G.gunLoop：按这门炮的射速叠 1～3 份、错开相位（83 发 / 秒的 M61 = 两份各 41 发 / 秒），口径大的放慢（GAU-8 更低沉）。
	--   分析同 mg762：下载 Ogg、按包络找连发那一段、自相关定周期（40 个周期上对准）、48 kHz 上对过零点
	minigun = { ids = { 9116922771, 9116922863, 9116922884 }, vol = 1, s = { 1, 1 }, len = 6.1,
		rps = { [9116922771] = 44.28, [9116922863] = 44.78, [9116922884] = 44.25 },
		cut = { [9116922771] = { loop = { 0.57244, 2.765 }, tail = 3.74058, len = 6.04 },
			[9116922863] = { loop = { 0.55219, 2.72335 }, tail = 3.61215, len = 5.83 },
			[9116922884] = { loop = { 0.57225, 3.34683 }, tail = 3.77258, len = 5.96 } },
		src = "ProSoundEffects：Minigun Metallic Reflections 1–3" },
	missile = { ids = { 509177476, 101663861280893 }, vol = 1.3, s = { 0.95, 1.05 }, len = 5,
		src = "ZuluCenturion：SeaRAM missile launch；ii1_z：ATGM Launch (Stugna-P) Missile" },
	-- 子弹从耳边飞过、跳弹、打在金属上、音爆
	whiz = { ids = { 9113634361, 9113634444 }, vol = 0.8, s = { 0.95, 1.1 }, len = 1, src = "ProSoundEffects：Bullet Whiz 1、Bullet Whiz 2" },
	ric = { ids = { 9118168320, 9118168273, 9118168291 }, vol = 0.9, s = { 0.92, 1.08 }, len = 1, src = "ProSoundEffects：Rico Bullet Whiz 1–3" },
	metalHit = { ids = { 9116684733, 9116684830 }, vol = 0.9, s = { 0.9, 1.1 }, len = 1, src = "ProSoundEffects：Metal Impacts 1、Metal Impacts 3" },
	-- 命中 / 击毁的提示音（用户 12-02「击中和击杀音效太ai了 没有设计感」——原来打中是 Roblox 自带的音量滑块「嗒」拉快两倍半，
	--   击毁是同一个「嗒」拉快成两声往上的「叮」，开飞机打下来是两声正弦波「嘀嘀」：一听就是合成的）。
	--   全换成下载下来量过的 ProSoundEffects 录音（包络、起音、频段、泛音都量过），KillFx.lua 按用途叠层；eq { 低, 中, 高 } 分贝、echo 同 Fx.lua 的 SFX：
	--   · 打中：一记短促厚实的「啪」（hitBody：金属盾牌挨的一拳，起音 2～8 毫秒、0.15 秒散完、400～1500 赫兹为主）
	--     + 一下清脆的「叮」（hitTink：大锤砸 5 英尺工字钢那一下的头 0.12 秒，拉快 1.28 倍——主音 1555 赫兹到两千赫上下，切掉低音）——
	--     合起来 0.13 秒；机枪连着打中，后面几下轻一点（KillFx）
	--   · 爆头：再加铁砧的「叮」（headTing：3.2 千赫干净的余振，0.4 秒散完）
	--   · 击毁车辆、工事：金属罐里录的一记深沉的「咚」（killBoom，80～180 赫兹）+ 低频冲击（killSub，Big Low-End 3 只截一记）
	--     + 铁皮柜挨撞的「哐」（killClang，200 赫兹的共鸣）+ 工字钢的长余振「铛——」（killRing，1144 / 1555 / 2080 赫兹三个泛音）
	--     + 晚 70 毫秒铁砧往上一个五度的「叮」（killTing：放慢到 0.728 倍，主音 3203 → 2332 赫兹 = 工字钢 1555 的 1.5 倍；
	--       铁砧 1568 赫兹那个泛音放慢以后是 1141，正好落在工字钢的 1144 上，不打架）
	--   · 打死步兵：轻一档——没有金属罐那一记，盾牌那一下放慢当「噗」，余振短一点
	--   · 连杀（Juice 的横幅）：接着往上——铁砧再高到工字钢的八度、大十度（streak：同一条录音变速）
	--   · 奖励到账：几枚硬币撒在水泥地上的「叮叮当当」（coins，截头 0.6 秒）
	hitBody = { ids = { 9119073329, 9119073088, 9119073599, 9119073845 }, vol = 0.55, s = { 1.12, 1.2 }, len = 0.3, eq = { -6, 0, 2 },
		src = "ProSoundEffects：Shield Impacts 8、6、12、16（Crashes - Metal：Shield Impacts, Punches）" },
	hitTink = { ids = { 9125672731, 9125672726, 9125672562 }, vol = 0.33, s = { 1.25, 1.31 }, len = 1.5, eq = { -20, 0, 0 },
		reg = { [9125672731] = { 0, 0.12, 0.08 }, [9125672726] = { 0, 0.12, 0.08 }, [9125672562] = { 0, 0.12, 0.08 } },
		src = "ProSoundEffects：Metal Impact Sledge Hammer Hits On 5 Ft I-Beam 14、13、9（Impact, Metal Ring Off）" },
	headTing = { ids = { 9113133597, 9113133466 }, vol = 0.5, s = { 0.96, 1.0 }, len = 0.75, eq = { -20, 0, 0 },
		reg = { [9113133597] = { 0, 0.4, 0.22 }, [9113133466] = { 0, 0.4, 0.22 } },
		src = "ProSoundEffects：Anvil Hits Ringing Metal Clinks Blacksmith 6、4（Sharp Dinging Impact）" },
	killBoom = { ids = { 9116887596 }, vol = 0.25, s = { 0.96, 1.0 }, len = 2.05, eq = { 2, 0, -6 }, reg = { [9116887596] = { 0.245, 1.05, 0.45 } },
		src = "ProSoundEffects：Metal Tank Impact 1（Recorded from Inside, Drum Banging and Booming）" },
	killSub = { ids = { 9113436052 }, vol = 0.4, s = { 0.98, 1.02 }, len = 7, eq = { 3, -3, -20 }, reg = { [9113436052] = { 0.235, 0.85, 0.4 } },
		src = "ProSoundEffects：Big Low-End Impacts 3（Resonant Hit）" },
	killClang = { ids = { 9125667969 }, vol = 0.45, s = { 1.03, 1.07 }, len = 2.26, eq = { -8, 2, 0 }, reg = { [9125667969] = { 0.225, 0.8, 0.35 } },
		src = "ProSoundEffects：Metal File Cabinet Body Impact Ringy Resonance 8" },
	killRing = { ids = { 9125672731 }, vol = 0.42, s = { 0.995, 1.005 }, len = 1.5, eq = { -20, 0, 0 }, echo = { 0.09, 0.22, -14 },
		reg = { [9125672731] = { 0, 1.0, 0.5 } }, src = "ProSoundEffects：Metal Impact Sledge Hammer Hits On 5 Ft I-Beam 14" },
	killTing = { ids = { 9113133597 }, vol = 0.45, s = { 0.726, 0.73 }, len = 0.75, eq = { -20, 0, 0 }, reg = { [9113133597] = { 0, 0.45, 0.3 } },
		src = "ProSoundEffects：Anvil Hits Ringing Metal Clinks Blacksmith 6" },
	-- 防空车雷达开机 / 关机（AaFcs.lua，12-02 用户「没有雷达开机关机这个机制」）：开机——巨型伺服电机接合的「咔嗒、哐」接着 216 赫兹的电机嗡声
	--   慢慢散（天线转起来；截 2.5 秒、最后一秒淡出）；关机——电机减速断电的呼——咔（1 秒）
	radarUp = { ids = { 9114583503, 9114583506 }, vol = 0.5, s = { 1.0, 1.06 }, len = 4.9,
		reg = { [9114583503] = { 0.1, 2.6, 1.0 }, [9114583506] = { 0.3, 2.8, 1.0 } },
		src = "ProSoundEffects：Giant Servo Motor Powering Up 2、1（Engaging and Disengaging, Clicking Clunks）" },
	radarDown = { ids = { 9117870863 }, vol = 1.1, s = { 0.96, 1.04 }, len = 1.02,
		src = "ProSoundEffects：Power Down 4（Decelerating Motor, Airy Humming, Clicking）" },
	coins = { ids = { 9113849651, 9113849910 }, vol = 0.5, s = { 1.0, 1.08 }, len = 1.4, eq = { -12, 0, 0 },
		reg = { [9113849651] = { 0, 0.62, 0.25 }, [9113849910] = { 0, 0.6, 0.2 } },
		src = "ProSoundEffects：Coin Throws 3、4（Concrete, Quarters, Pennies, Multiple Coins）" },
	sonic = { ids = { 9119382258, 9119382493 }, vol = 2, s = { 0.95, 1.02 }, len = 6, src = "ProSoundEffects：Sonic Boom 1" },
	-- 近处爆炸以后的耳鸣（Shock.lua）：创作者商店里没有认证创作者的耳鸣，挑了名字写清楚、自带淡出的这一条；载不下来就不响
	earRing = { ids = { 9069161602 }, vol = 0.7, s = { 0.98, 1.02 }, len = 8, src = "Lvaic：Ear Ringing (Fade)" },
	-- 发动机（循环）：自己开的车 / 飞机 / 船，速度和音量跟着转速、油门、负载变
	tankEngine = { ids = { 8213083943 }, vol = 0.9, s = { 1, 1 }, loop = true, len = 7, src = "Tankentwerfer：medium tank engine idle loop" },
	jetEngine = { ids = { 81983731621096 }, vol = 0.8, s = { 1, 1 }, loop = true, len = 3, src = "JunkersJu87B_2Stuk：Jet engine loop" },
	heliRotor = { ids = { 18630771616, 18630809102 }, vol = 0.9, s = { 1, 1 }, loop = true, len = 10,
		src = "ChuckNorrisBR1：Helicopter Bell UH-1H \"Huey\" rotor sound, looped" },
	shipEngine = { ids = { 82255182471237 }, vol = 0.8, s = { 1, 1 }, loop = true, len = 10, src = "iris's workshop：Ship Engine" },
	-- 坦克发动机分层（用户 11-24：「坦克的发动机声音、加速声音」做成战雷那样）：同一个作者的一套——怠速循环（上面的 tankEngine）、
	--   行驶循环、加速、起动、熄火；Drive.lua 按转速、负载交叉淡入淡出，起步 / 猛踩油门叠一声加速
	tankDrive = { ids = { 8213082259 }, vol = 0.9, s = { 1, 1 }, loop = true, len = 29, src = "Tankentwerfer：medium tank engine driving loop" },
	tankAccel = { ids = { 8213068475 }, vol = 1, s = { 0.96, 1.04 }, len = 3, src = "Tankentwerfer：medium tank engine accelerate" },
	tankStart = { ids = { 8213060841 }, vol = 1, s = { 1, 1 }, len = 4, src = "Tankentwerfer：medium tank engine start up" },
	tankStop = { ids = { 8213085433 }, vol = 1, s = { 1, 1 }, len = 2, src = "Tankentwerfer：medium tank engine shut off" },
	tankTracks = { ids = { 135855037438124 }, vol = 0.8, s = { 1, 1 }, loop = true, len = 3, src = "JunkersJu87B_2Stuka：Tank tracks moving sound [LOOP]" },
	-- 纯音（1000 赫兹，5 秒，循环）：飞机的导引头声、告警音（AirAudio.lua）、M1 燃气轮机的尖啸（Drive.lua）按 PlaybackSpeed 调音高（1 = 1000 赫兹）
	toneSine = { ids = { 87992832353391 }, vol = 1, s = { 1, 1 }, loop = true, len = 5, src = "dragonballz_1995：sine_1000hz" },
	toneSquare = { ids = { 95787800165497 }, vol = 1, s = { 1, 1 }, loop = true, len = 5, src = "dragonballz_1995：square_no_alias_1000hz" },
	toneSaw = { ids = { 122140586645742 }, vol = 1, s = { 1, 1 }, loop = true, len = 5, src = "dragonballz_1995：sawtooth_1000hz" },
}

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
	--   · 击毁（车辆、飞机、工事；没有步兵）：金属罐里录的一记深沉的「咚」（killBoom，80～180 赫兹）+ 低频冲击（killSub，Big Low-End 3 只截一记）
	--     + 铁皮柜挨撞的「哐」（killClang，200 赫兹的共鸣）+ 工字钢的长余振「铛——」（killRing，1144 / 1555 / 2080 赫兹三个泛音）
	--     + 晚 70 毫秒铁砧往上一个五度的「叮」（killTing：放慢到 0.728 倍，主音 3203 → 2332 赫兹 = 工字钢 1555 的 1.5 倍；
	--       铁砧 1568 赫兹那个泛音放慢以后是 1141，正好落在工字钢的 1144 上，不打架）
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
	-- 〔第一百零三包：全套真录音〕（用户 12-27「全面把这个游戏的特效和音效做到极致」）：界面、发动机、履带、炮塔电机、导弹 / 火箭点火、碰撞、倒树、塌房、火、环境声——
	--   原来这些不是没有声音，就是拿 Roblox 自带的爆炸 / 风 / 咔哒叠出来的。全是 ProSoundEffects 的录音，下载下来量过才用：
	--   · 音量按实测响度定（K 计权，同一类一样响；vol 是乘到目标响度的倍数，cuts 第五个数把几条录音拉平）；循环的 vol 都调到 −20 LUFS，EngineSnd / Ambience 里再乘比例
	--   · cuts：{ 编号, 起, 止, 最后淡出几秒, 这一条的音量倍数, 起点到最响那一下几秒 }——一条录音可以截好几段，每次随机挑一段
	--   · loop / loops：循环段的起止（按自相关对过，接缝不响）；f0：这一段的基频（赫兹），发动机按转速算要放多快
	--   · late：1 开局晚一批再载，2 用到才载（发动机、环境这些长录音；G.needSound）
	-- ── 界面（UiSnd.lua）：继电器、拨动开关、旋钮这些真的小开关——不用合成的「嘀」 ──
	uiHover = { vol = 0.123, s = { 1, 1.08 }, len = 0.1,   -- 鼠标移到按钮上：继电器轻轻一跳
		cuts = { { 9118138193, 0, 0.084, 0.03, 1.29, 0.013 }, { 9118138684, 0, 0.074, 0.03, 0.98, 0.025 }, { 9118138906, 0, 0.107, 0.04, 0.86, 0.025 } },
		src = "ProSoundEffects：Relay Clicks 6、Relay Clicks 14、Relay Clicks 18" },
	uiClick = { vol = 0.368, s = { 0.94, 1.02 }, len = 0,   -- 按一下：开关
		cuts = { { 9119717523, 0, 0.045, 0.01, 1, 0.009 }, { 9119717529, 0, 0.045, 0.01, 1, 0.009 } },
		src = "ProSoundEffects：Switch Click On Or Off Toggle Button 2、Switch Click On Or Off Toggle Button 1" },
	uiTab = { vol = 0.554, s = { 0.96, 1.03 }, len = 0.1,   -- 换页、选中：金属拨杆
		cuts = { { 9120091514, 0, 0.057, 0.02, 1.13, 0.007 }, { 9120091513, 0, 0.066, 0.02, 1.05, 0.007 }, { 9120101200, 0.004, 0.078, 0.02, 0.87, 0.011 } },
		src = "ProSoundEffects：Toggle Switch Metal Industrial Equipment 6、Toggle Switch Metal Industrial Equipment 5、Toggle Switch Metal Industrial Equipment 1" },
	uiBack = { vol = 0.64, s = { 0.94, 1 }, len = 0.1,   -- 返回、关窗：闷的一下
		cuts = { { 9119717971, 0, 0.084, 0.03, 1, 0.01 }, { 9119717950, 0.018, 0.106, 0.03, 1, 0.01 } },
		src = "ProSoundEffects：Switch Clicks Metallic Dull Pops 9、Switch Clicks Metallic Dull Pops 7" },
	uiErr = { vol = 0.334, s = { 0.8, 0.86 }, len = 0.1,   -- 做不了：空气开关跳闸，沉、短
		cuts = { { 9113807715, 0.349, 0.452, 0.03, 0.97, 0.012 }, { 9113807612, 0.251, 0.323, 0.02, 1.03, 0.013 } },
		src = "ProSoundEffects：Circuit Breaker 3、Circuit Breaker 1" },
	uiOpen = { vol = 0.292, s = { 1, 1.06 }, len = 0.2,   -- 面板拉开：很轻的一下布料滑动
		cuts = { { 9120704940, 0.012, 0.247, 0.1, 1.3, 0.067 }, { 9120705181, 0.033, 0.244, 0.1, 0.84, 0.079 } },
		src = "ProSoundEffects：Whooshes Fast Wipes Quick Airy Slices 1、Whooshes Fast Wipes Quick Airy Slices 5" },
	uiOk = { vol = 0.674, s = { 0.9, 0.96 }, len = 0.1,   -- 装上、确认：金属卡扣到位
		cuts = { { 9120101490, 0.037, 0.12, 0.03, 1.01, 0.012 }, { 9120101508, 0.007, 0.108, 0.03, 0.96, 0.037 }, { 9120101823, 0.027, 0.096, 0.02, 1.04, 0.011 } },
		src = "ProSoundEffects：Toggle Switch Metal Industrial Equipment 4、Toggle Switch Metal Industrial Equipment 6、Toggle Switch Metal Industrial Equipment 7" },
	uiDeploy = { vol = 0.417, s = { 0.96, 1 }, len = 0.7,   -- 加入战斗：一记低沉的冲击
		cuts = { { 9125484743, 0.018, 0.723, 0.3, 0.94, 0.046 }, { 9125484871, 0.015, 0.616, 0.25, 1.01, 0.057 }, { 9125484526, 0.029, 0.552, 0.25, 1.06, 0.058 } },
		src = "ProSoundEffects：Deep Hits Big Reverberant Booms Rumbling Tai" },
	stinger = { vol = 0.781, s = { 0.94, 0.98 }, len = 1.1,   -- 开战：深的一记，尾巴长
		cuts = { { 9125484367, 0.01, 1.127, 0.5, 1.12, 0.046 }, { 9125484511, 0.065, 0.863, 0.4, 0.91, 0.108 } },
		src = "ProSoundEffects：Deep Hits Big Reverberant Booms Rumbling Tai" },
	radioIn = { vol = 0.276, s = { 0.96, 1 }, len = 0.3, eq = { -20, 0, -4 }, late = 1,   -- 电台接通的一声
		cuts = { { 9117060548, 0, 0.3, 0.05, 1, 0.003 } },
		src = "ProSoundEffects：Nasa Transmission Beep 4" },
	radioHiss = { vol = 0.079, s = { 0.96, 1.04 }, len = 0.5, eq = { -20, 0, -6 }, late = 1,   -- 电台底噪
		cuts = { { 9118026602, 0.03, 0.5, 0.2, 1.05, 0.069 }, { 9118026930, 0.1, 0.55, 0.2, 0.96, 0.028 } },
		src = "ProSoundEffects：Radio Static 1、Radio Static 5" },
	-- ── 车辆的磕碰、机构 ──
	hullHit = { vol = 0.473, s = { 0.86, 0.98 }, len = 0.9, late = 1,   -- 车体撞上东西：厚铁皮
		cuts = { { 9116889113, 0.211, 0.748, 0.2, 0.89, 0.017 }, { 9116888605, 0.116, 0.411, 0.12, 0.91, 0.021 }, { 9114205987, 1.608, 2.512, 0.4, 1.4, 0.012 } },
		src = "ProSoundEffects：Metal Tank Impact 1、Dumpster Impact 1" },
	hullCrash = { vol = 0.603, s = { 0.86, 0.96 }, len = 1.4, late = 1,   -- 撞得狠
		cuts = { { 9114206541, 2.518, 3.593, 0.4, 0.95, 0.06 }, { 9114205394, 2.906, 4.297, 0.6, 0.77, 0.034 }, { 9114206542, 2.799, 4.091, 0.5, 2.13, 0.036 } },
		src = "ProSoundEffects：Dumpster Impact 1、Dumpster Impact 2" },
	hullBoom = { vol = 1.773, s = { 0.84, 0.96 }, len = 0.8, late = 1,   -- 几十吨的车落地、撞击底下那一记
		cuts = { { 9114204771, 0, 0.721, 0.3, 0.97, 0.016 }, { 9114204770, 0, 0.782, 0.3, 1.04, 0.015 } },
		src = "ProSoundEffects：Dumpster Booms Hit Side 2、Dumpster Booms Hit Side 1" },
	bottomOut = { vol = 1.232, s = { 0.84, 0.96 }, len = 0.7, late = 1,   -- 悬挂压到底
		cuts = { { 9126155907, 0, 0.54, 0.2, 0.91, 0.004 }, { 9126155942, 0.128, 0.875, 0.3, 1.13, 0.265 } },
		src = "ProSoundEffects：Vehicle Bottom Out Undercarriage Scrape Bump" },
	gearClunk = { vol = 0.314, s = { 0.84, 0.94 }, len = 0.5, late = 1,   -- 换挡：传动里咯噔一下
		cuts = { { 9125662444, 0.549, 1, 0.2, 1.07, 0.041 }, { 9125662144, 0.549, 1, 0.2, 0.94, 0.032 } },
		src = "ProSoundEffects：Metal Bump Shaking Fuselage Rattling Impacts" },
	airBrake = { vol = 0.619, s = { 0.98, 1.06 }, len = 2, late = 2,   -- 气刹放气
		cuts = { { 9113052976, 0.442, 2.427, 0.9, 1, 0.044 } },
		src = "ProSoundEffects：Air Burst Bus Brake 2" },
	squeal = { vol = 0.11, s = { 0.62, 0.8 }, len = 0.7, eq = { -10, 0, -6 }, late = 2,   -- 履带销子、负重轮干磨的吱一声
		cuts = { { 9116870200, 1.99, 2.27, 0.08, 1.17, 0.078 }, { 9116869811, 2.13, 2.4, 0.08, 1.17, 0.066 }, { 9116893799, 0.97, 1.7, 0.3, 1.01, 0.087 }, { 9116893519, 1.4, 1.6, 0.08, 0.81, 0.063 } },
		src = "ProSoundEffects：Metal Squeak Creak Short Quick Rusty Valve 7、Metal Squeak Creak Short Quick Rusty Valve 2、Metal Tank Scrape 3、Metal Tank Scrape 1" },
	groan = { vol = 0.406, s = { 0.9, 1.05 }, len = 0.8, late = 2,   -- 急刹：制动器低沉的一声哼
		cuts = { { 9120367399, 0.8, 1.25, 0.15, 0.96, 0.181 }, { 9120367386, 0.5, 1.3, 0.25, 0.75, 0.422 }, { 9120367738, 0.5, 1.05, 0.2, 2.93, 0.125 } },
		src = "ProSoundEffects：Vehicle Brake Squeaks Ronks 7、Vehicle Brake Squeaks Ronks 6、Vehicle Brake Squeaks Ronks 8" },
	dieselStart = { vol = 0.516, s = { 0.86, 0.9 }, len = 5.2, eq = { 3, 0, -3 }, late = 2,   -- 柴油机起动：起动机带一下、着了、转速冲上去再落回来
		cuts = { { 9125350177, 0, 5.2, 2.2, 1, 0.605 } },
		src = "ProSoundEffects：2003 Dodge Ram Truck Start Med Cu Long Idle" },
	turbStart = { vol = 0.22, s = { 0.9, 0.94 }, len = 7, eq = { 2, 0, -6 }, late = 2,   -- 燃气轮机起动：从低往上爬
		cuts = { { 9116933389, 1.2, 8.2, 2.6, 1, 4.5 } },
		src = "ProSoundEffects：Mini Jet Car 2" },
	turbStop = { vol = 0.412, s = { 0.92, 0.96 }, len = 7.5, eq = { 2, 0, -6 }, late = 2,   -- 燃气轮机停车：一路往下掉
		cuts = { { 9116936257, 0.7, 8.2, 3, 1, 1.333 } },
		src = "ProSoundEffects：Mini Jet Car 11" },
	extinguish = { vol = 0.36, s = { 0.92, 0.98 }, len = 1.6, late = 2,   -- 灭火瓶喷
		cuts = { { 9114437277, 0.005, 1.614, 0.6, 1, 0.033 } },
		src = "ProSoundEffects：Fire Extinguisher 2" },
	pressure = { vol = 1.01, s = { 0.96, 1.04 }, len = 3.7, late = 2,   -- 泄压
		cuts = { { 9116495722, 0.008, 3.681, 1.4, 1, 0.054 } },
		src = "ProSoundEffects：Medium Pressure Air Release 2" },
	fixRatchet = { vol = 0.262, s = { 0.92, 1.02 }, len = 1.3, late = 2,   -- 棘轮扳手
		cuts = { { 9118047781, 0.24, 1.5, 0.1, 1, 0.043 } },
		src = "ProSoundEffects：Ratchet Wrench Gear Winding 3" },
	fixImpact = { vol = 0.143, s = { 0.9, 0.98 }, len = 0.9, late = 2,   -- 风炮
		cuts = { { 9117707273, 0.12, 0.98, 0.1, 1, 0.323 } },
		src = "ProSoundEffects：Pneumatic Impact Wrench Drill On Off 8" },
	fixHammer = { vol = 0.142, s = { 0.8, 0.92 }, len = 0.6, late = 2,   -- 锤子敲履带销
		cuts = { { 9116652339, 0.32, 0.95, 0.1, 2.59, 0.01 }, { 9114753087, 2.42, 2.8, 0.1, 0.74, 0.023 } },
		src = "ProSoundEffects：Metal Hits 13、Hammer Hits Metal 3" },
	breathIn = { vol = 0.349, s = { 0.96, 1.04 }, len = 0.7, late = 2,   -- 大过载：憋着吸一口
		cuts = { { 9117407031, 0.25, 0.98, 0.15, 1, 0.182 } },
		src = "ProSoundEffects：Plastic Bag Breathing 3" },
	breathOut = { vol = 0.213, s = { 0.96, 1.04 }, len = 0.9, late = 2,   -- 大过载：用力吐气
		cuts = { { 9117407031, 1.53, 2.4, 0.2, 1, 0.078 } },
		src = "ProSoundEffects：Plastic Bag Breathing 3" },
	tyreChirp = { vol = 0.929, s = { 1, 1.15 }, len = 0.5, late = 1,   -- 轮胎擦一下
		cuts = { { 9126104015, 2.12, 2.62, 0.2, 1.16, 0.031 }, { 9126104015, 1.48, 1.75, 0.1, 0.89, 0.005 } },
		src = "ProSoundEffects：Tire Chirp Engine Car In Short Punchy Skids" },
	airframe = { vol = 0.763, s = { 0.9, 1 }, len = 0.8, late = 1,   -- 起落架压下去、机身一沉
		cuts = { { 9125662149, 0.717, 1.473, 0.3, 0.76, 0.039 }, { 9125662444, 0.549, 1.204, 0.3, 0.99, 0.041 }, { 9125662114, 0.748, 1.382, 0.3, 2.04, 0.03 } },
		src = "ProSoundEffects：Metal Bump Shaking Fuselage Rattling Impacts" },
	-- ── 武器 ──
	mslIgn = { vol = 1.024, s = { 0.94, 1.04 }, len = 3.4, late = 1,   -- 导弹点火离架
		cuts = { { 9114554564, 0, 3.4, 1.6, 1.08, 0.008 }, { 9114554567, 0.802, 3.47, 1.2, 1.04, 0.003 }, { 9114554766, 0.947, 3.913, 1.4, 0.9, 0.02 } },
		src = "ProSoundEffects：Gas Fire Explosion 2、Gas Fire Explosion 3、Gas Fire Explosion 4" },
	mslBig = { vol = 7.407, s = { 0.94, 1 }, len = 4.9, late = 1,   -- 大弹（防空导弹、地地火箭）：发射那一声
		cuts = { { 9125975411, 0.33, 5.2, 2.2, 1.16, 0.078 }, { 9125975400, 0.76, 5.4, 2.2, 0.94, 0.042 }, { 9125975391, 0.93, 5.8, 2.4, 0.94, 0.056 } },
		src = "ProSoundEffects：Spaceship Blast Off Big Low End Blast And Aw" },
	rktPuff = { vol = 0.66, s = { 0.72, 0.8 }, len = 0.3, eq = { 4, 0, 0 }, late = 1,   -- 火箭弹出管那一下
		cuts = { { 9114443964, 0.385, 0.544, 0.05, 1.99, 0.036 }, { 9114443884, 0.264, 0.405, 0.05, 2.5, 0.027 }, { 9114442751, 0.248, 0.502, 0.1, 0.62, 0.035 } },
		src = "ProSoundEffects：Fire Whoosh 2、Fire Whoosh 1" },
	rktTail = { vol = 0.687, s = { 1.05, 1.18 }, len = 1.5, late = 1,   -- 火箭弹呼的一声走了
		cuts = { { 9114431341, 0.143, 1.6, 0.9, 0.98, 0.074 }, { 9114429164, 1.785, 3.2, 0.9, 0.87, 0.072 }, { 9114431677, 0.878, 2.3, 0.9, 1.25, 0.265 } },
		src = "ProSoundEffects：Fire Burst 1、Fire Burst 4、Fire Burst 2" },
	tubeThump = { vol = 0.431, s = { 0.86, 0.94 }, len = 0.2, eq = { 6, 0, -4 }, late = 1,   -- 发射筒抛出来那一记闷响
		cuts = { { 9114361763, 1.385, 1.559, 0.06, 1, 0.009 } },
		src = "ProSoundEffects：Explosion Oxyacetylene Gas 1" },
	flareHiss = { vol = 0.566, s = { 0.94, 1.06 }, len = 0.7, late = 1,   -- 热诱弹烧着
		cuts = { { 9114439262, 0.974, 1.311, 0.15, 1.12, 0.059 }, { 9114443405, 0.34, 1.018, 0.35, 1.03, 0.098 }, { 9114444845, 0.376, 0.757, 0.18, 0.97, 0.024 }, { 9114441876, 0.554, 1.156, 0.3, 0.92, 0.134 } },
		src = "ProSoundEffects：Fire Whoosh 1" },
	rackClunk = { vol = 0.888, s = { 0.9, 1 }, len = 0.5, late = 1,   -- 挂架弹钩打开
		cuts = { { 9125662149, 0.717, 1.2, 0.2, 0.73, 0.039 }, { 9116545827, 1.36, 1.75, 0.2, 2.71, 0.058 } },
		src = "ProSoundEffects：Metal Bump Shaking Fuselage Rattling Impacts、?" },
	mslPass = { vol = 0.637, s = { 0.96, 1.06 }, len = 2.5, late = 1,   -- 导弹从旁边窜过去
		cuts = { { 9125445871, 0.692, 2.419, 0.7, 0.97, 0.162 }, { 9125445790, 0.682, 2.572, 0.8, 1.06, 0.114 }, { 9125445726, 0.525, 3, 1.1, 0.98, 0.173 } },
		src = "ProSoundEffects：Comet Pass By Intense Fiery Whoosh By Sizzli" },
	bombWhistle = { vol = 0.285, s = { 0.52, 0.56 }, len = 5.5, eq = { -20, 0, -8 }, late = 2,   -- 炸弹落下来的哨音
		cuts = { { 9114447096, 0.3, 5.8, 0.5, 1, 0.058 } },
		src = "ProSoundEffects：Fireworks Fast 1" },
	tankRing = { vol = 0.698, s = { 0.92, 1.02 }, len = 0.4, late = 1,   -- 弹打在车体上：里面听到的一记空响
		cuts = { { 9119915230, 0, 0.372, 0.12, 1, 0.002 } },
		src = "ProSoundEffects：Tank Impact 1" },
	ricMetal = { vol = 0.77, s = { 0.92, 1.06 }, len = 0.5, late = 1,   -- 打在钢板上弹开
		cuts = { { 9118168612, 0.181, 0.623, 0.15, 0.95, 0.01 }, { 9118168610, 0.18, 0.703, 0.2, 1.12, 0.023 }, { 9118168949, 0.18, 0.626, 0.15, 1.25, 0.01 }, { 9118168943, 0.18, 0.693, 0.2, 0.81, 0.011 }, { 9118168962, 0.18, 0.478, 0.1, 1.03, 0.01 } },
		src = "ProSoundEffects：Ricochet Metal 1、Ricochet Metal 2、Ricochet Metal 3、Ricochet Metal 4、Ricochet Metal 5" },
	casing = { vol = 0.367, s = { 0.8, 0.95 }, len = 0.1, late = 1,   -- 弹壳落地
		cuts = { { 9113630796, 0.274, 0.424, 0.05, 1.22, 0.01 }, { 9113630797, 1.436, 1.521, 0.03, 1.05, 0.009 }, { 9113630658, 0.79, 0.883, 0.03, 0.93, 0.012 }, { 9113630931, 0.638, 0.712, 0.03, 0.89, 0.009 } },
		src = "ProSoundEffects：Bullet Casings Drop 3、Bullet Casings Drop 2、Bullet Casings Drop 1、Bullet Casings Drop 5" },
	-- ── 树、石头、房子、水 ──
	woodCrack = { vol = 0.898, s = { 0.7, 0.84 }, len = 0.3, eq = { 3, 0, -3 }, late = 1,   -- 树干断
		cuts = { { 9126239555, 1.169, 1.443, 0.1, 0.69, 0.074 }, { 9120259134, 1.603, 1.7, 0.03, 1.56, 0.013 }, { 9120258937, 0.927, 1.079, 0.05, 0.94, 0.011 }, { 9120258942, 1.784, 1.91, 0.04, 1.73, 0.011 } },
		src = "ProSoundEffects：Wood Crack Thick Splintering Bursts Creaking、Tree Branches Breaking Snapping Cracking 5、Tree Branches Breaking Snapping Cracking 2、Tree Branches Breaking Snapping Cracking 4" },
	leaves = { vol = 4.619, s = { 0.92, 1 }, len = 2.1, late = 1,   -- 树冠扫下来
		cuts = { { 9114518577, 0.37, 2.5, 1.1, 1, 0.376 } },
		src = "ProSoundEffects：Foliage Rustle 2" },
	woodLand = { vol = 1.021, s = { 0.72, 0.84 }, len = 0.7, eq = { 6, 0, -3 }, late = 1,   -- 树砸在地上
		cuts = { { 9114516625, 1.3, 2, 0.3, 0.75, 0.03 }, { 9114516775, 1.11, 1.5, 0.15, 2.03, 0.022 } },
		src = "ProSoundEffects：Foliage Drop 11、Foliage Drop 15" },
	pulp = { vol = 0.986, s = { 0.66, 0.8 }, len = 0.5, eq = { 2, 2, -4 }, late = 1,   -- 仙人掌压碎
		cuts = { { 9116334009, 0.38, 0.62, 0.1, 0.8, 0.025 }, { 9116334157, 3.9, 4.3, 0.15, 1.15, 0.036 }, { 9116333375, 0.63, 1.12, 0.2, 1.23, 0.026 } },
		src = "ProSoundEffects：Machete Cutting Cactus 202、Machete Cutting Cactus 302、Machete Cutting Cactus 201" },
	collapse = { vol = 0.858, s = { 0.84, 0.94 }, len = 2.7, late = 1,   -- 墙、顶塌下来
		cuts = { { 9120479801, 0.304, 2.988, 1.2, 0.72, 0.042 }, { 9120479831, 2.129, 3.255, 0.5, 0.98, 0.002 }, { 9114221131, 0.75, 2.92, 0.9, 4.18, 0.263 } },
		src = "ProSoundEffects：Wall Crash 1、Wall Crash 2、Earthquake Debris 1" },
	rubble = { vol = 0.507, s = { 0.9, 1 }, len = 2.7, late = 1,   -- 碎块哗啦啦落一地
		cuts = { { 9114221729, 0.55, 3.2, 1, 0.87, 0.294 }, { 9114220496, 2.05, 4.3, 1, 1.22, 0.066 } },
		src = "ProSoundEffects：Earthquake Debris 1" },
	stone = { vol = 2.375, s = { 0.8, 0.95 }, len = 0.2, late = 1,   -- 石头磕碰
		cuts = { { 9118632847, 0.8, 0.983, 0.06, 1.08, 0.032 }, { 9118633288, 0, 0.234, 0.08, 0.94, 0.014 } },
		src = "ProSoundEffects：Rock Impacts Deep Crunchy Hits 2、Rock Impacts Deep Crunchy Hits 7" },
	splashS = { vol = 1.21, s = { 0.92, 1.02 }, len = 1.6, late = 1,   -- 掉进水里
		cuts = { { 9120585252, 0.133, 1.707, 0.7, 0.83, 0.023 }, { 9116326030, 0.157, 1.739, 0.7, 1.33, 0.011 } },
		src = "ProSoundEffects：Water Splash Big Water Splash Dive In 1、Logs And Boards Splash Thrown In Water 1" },
	splashL = { vol = 3.168, s = { 0.86, 0.96 }, len = 3.5, late = 1,   -- 水柱
		cuts = { { 9120548819, 0.12, 3.6, 1.6, 0.74, 0.49 }, { 9118707475, 0.85, 3, 1, 2.49, 0.795 } },
		src = "ProSoundEffects：Water Explosion Bubbling Surf 1、Rolling Water Explosion Soft Long Airy 2" },
	farBoom = { vol = 0.613, s = { 0.72, 0.9 }, len = 1.9, eq = { 0, -6, -20 }, late = 1,   -- 几公里外的爆炸：只剩一记低的
		cuts = { { 9114362114, 0, 1.3, 0.4, 1.39, 0.063 }, { 9114361853, 0, 1.4, 0.4, 1.84, 0.027 }, { 9114362625, 0, 1.9, 0.6, 1.64, 0.038 }, { 9113169264, 0.57, 1.9, 0.7, 0.6, 0.042 } },
		src = "ProSoundEffects：Explosions 8、Explosions 2、Artillery Distant 1" },
	-- ── 循环：发动机 ──
	engLo = { ids = { 9112736299 }, vol = 0.575, s = { 1, 1 }, loop = { 5.78996, 12.55596 }, f0 = 96.5, late = 2,   -- 柴油机低转（基频 96 赫兹）
		src = "ProSoundEffects：1995 Peterbilt Semi Truck 1" },
	engHi = { ids = { 9112736261 }, vol = 0.41, s = { 1, 1 }, loop = { 47.3891, 58.01535 }, f0 = 196, late = 2,   -- 同一台高转（196 赫兹）
		src = "ProSoundEffects：1995 Peterbilt Semi Truck 2" },
	engSub = { ids = { 9112768762 }, vol = 1.987, s = { 1, 1 }, loop = { 14.237, 20.23194 }, f0 = 79, late = 2,   -- 机车柴油机怠速（79 赫兹）：垫在底下的低频
		src = "ProSoundEffects：Diesel Train 1" },
	cabLo = { ids = { 9112735637 }, vol = 0.886, s = { 1, 1 }, loop = { 9.8384, 17.61031 }, f0 = 80.5, late = 2,   -- 驾驶室里听的柴油机低转（80 赫兹）
		src = "ProSoundEffects：1982 Diesel Dump Truck 2" },
	cabHi = { ids = { 9112735637 }, vol = 0.373, s = { 1, 1 }, loop = { 59.23987, 61.34258 }, f0 = 171, late = 2,   -- 驾驶室里听的高转（170 赫兹）
		src = "ProSoundEffects：1982 Diesel Dump Truck 2" },
	engGas = { ids = { 9112919271 }, vol = 1.914, s = { 1, 1 }, loop = { 4.53988, 18.74979 }, f0 = 94, late = 2,   -- 老汽油机（94 赫兹）：二战坦克
		src = "ProSoundEffects：1934 Rolls- Royce 1" },
	turbine = { ids = { 9116930984 }, vol = 0.611, s = { 1, 1 }, loop = { 11.58994, 21.70154 }, late = 2,   -- 小型燃气轮机恒速：尖啸 + 气流
		src = "ProSoundEffects：Mini Jet Car 1" },
	trkRattle = { ids = { 9112778413 }, vol = 1.314, s = { 1, 1 }, loop = { 5.09079, 15.36281 }, late = 2,   -- 铁轮、铁件的哗啦：履带板
		src = "ProSoundEffects：Ferguson Wagon 1" },
	trkRoll = { ids = { 9114206844 }, vol = 0.786, s = { 1, 1 }, loop = { 4.09, 6.92975 }, late = 2,   -- 空心铁箱滚动的低隆隆：负重轮压履带
		src = "ProSoundEffects：Dumpster Rumble Recorded From Inside 1" },
	trkSqueak = { ids = { 9114168641 }, vol = 1.614, s = { 1, 1 }, loop = { 8.58977, 13.8131 }, late = 2,   -- 滚轮吱呀
		src = "ProSoundEffects：Drawbridge Bounce Bridge Metal 4" },
	tyreRoad = { ids = { 9112886486 }, vol = 0.486, s = { 1, 1 }, loop = { 1.54117, 17.92579 }, late = 2,   -- 轮胎滚动
		src = "ProSoundEffects：Tire Constant 2" },
	tyreDirt = { ids = { 9126157444 }, vol = 1.711, s = { 1, 1 }, loop = { 2.442, 12.67896 }, late = 2,   -- 轮胎压碎石、土路
		src = "ProSoundEffects：Vehicle Gravel Tires Crunch Constant Over Ro" },
	dirtSlide = { ids = { 9119186275 }, vol = 0.922, s = { 1, 1 }, loop = { 3.53985, 5.37052 }, late = 2,   -- 在土上横着滑
		src = "ProSoundEffects：Skids Tire Screeches On Dirt Pavement 4" },
	turretMot = { ids = { 9114841206 }, vol = 0.913, s = { 1, 1 }, loop = { 9.84035, 11.04412 }, late = 2,   -- 炮塔方向机
		src = "ProSoundEffects：Howitzer Tank 4" },
	servo = { ids = { 9113391927 }, vol = 2.208, s = { 1, 1 }, loop = { 2.14038, 6.87219 }, late = 2,   -- 襟翼、起落架的电动机构
		src = "ProSoundEffects：Beechcraft Debonair Prop Plane Flaps 3" },
	hueyLoop = { ids = { 9113417082, 9113417561 }, vol = 1.193, s = { 1, 1 }, loops = { [9113417082] = { 7.64106, 9.48604 }, [9113417561] = { 9.3916, 11.23652 } }, f0 = 10.84, late = 2,   -- 直升机近处悬停，1.845 秒正好 20 下桨叶
		src = "ProSoundEffects：Bell Huey Helicopter Hover Away To Distant 1、Bell Huey Helicopter Hover Hovering Fly By 3" },
	jetBody = { ids = { 9126142726 }, vol = 0.437, s = { 1, 1 }, loop = { 4.13983, 13.4986 }, late = 2,   -- 空腔里的轰鸣（170 赫兹上下）：喷流的主体
		src = "ProSoundEffects：Tubular Whoosh Explosion Long Constant Roar" },
	jetLow = { ids = { 9112774088 }, vol = 0.286, s = { 1, 1 }, loop = { 6.68652, 10.45667 }, late = 2,   -- 大推力起飞的低吼（50～135 赫兹）：加力
		src = "ProSoundEffects：Douglas DC- 8 Jet 1" },
	jetRumble = { ids = { 9119413402 }, vol = 2.948, s = { 1, 1 }, loop = { 6.14, 22.89404 }, late = 2,   -- 火箭发动机的隆隆声：远处的喷气机
		src = "ProSoundEffects：Spaceship Interior Rocket Engine Constant 2" },
	mslMotor = { ids = { 9119414082 }, vol = 1.518, s = { 1, 1 }, loop = { 2.09021, 10.47967 }, late = 2,   -- 火箭发动机恒定燃烧
		src = "ProSoundEffects：Spaceship Interior Rocket Engine Constant 2" },
	cockpitAir = { ids = { 9112812185 }, vol = 0.751, s = { 1, 1 }, loop = { 5.33594, 15.96652 }, late = 2,   -- 座舱里的风和空调
		src = "ProSoundEffects：Landing Craft Interior 1" },
	-- ── 循环：火、环境 ──
	fireBig = { ids = { 9112906846 }, vol = 7.263, s = { 1, 1 }, loop = { 1.74, 14.85163 }, late = 2,   -- 大火烧着、风扯着火
		src = "ProSoundEffects：Wind Whipped Fire 1" },
	fireCrk = { ids = { 9112780462 }, vol = 8.643, s = { 1, 1 }, loop = { 2.04137, 24.4805 }, eq = { -24, 0, 2 }, late = 2,   -- 火里噼啪
		src = "ProSoundEffects：Fireplace Constant Burning Flame 4" },
	ambHangar = { ids = { 9112890492 }, vol = 0.577, s = { 1, 1 }, loop = { 9.23965, 30.62065 }, late = 2,   -- 机库：厂房的底噪
		src = "ProSoundEffects：Ups Sorting Facility 2" },
	ambVent = { ids = { 9120407189 }, vol = 0.654, s = { 1, 1 }, loop = { 5.33913, 24.42158 }, late = 2,   -- 机库：通风机
		src = "ProSoundEffects：Ventilator Deep Rumble Airy Churn And Tone 2" },
	ambDesert = { ids = { 9114057128 }, vol = 8.256, s = { 1, 1 }, loop = { 3.83958, 66.71535 }, late = 2,   -- 沙漠风
		src = "ProSoundEffects：Desert Wind Whistley Light Gusts 2" },
	ambMount = { ids = { 9112832297 }, vol = 3.683, s = { 1, 1 }, loop = { 4.04027, 16.61512 }, late = 2,   -- 山谷、鸟
		src = "ProSoundEffects：Mountain Birds 2" },
	ambJungle = { ids = { 9114892930 }, vol = 8.61, s = { 1, 1 }, loop = { 4.0401, 21.79727 }, late = 2,   -- 雨林、虫鸟
		src = "ProSoundEffects：Jungle Birds Ambience 3" },
	ambNight = { ids = { 9112764573 }, vol = 5.383, s = { 1, 1 }, loop = { 2.09042, 28.48523 }, late = 2,   -- 夜里的虫
		src = "ProSoundEffects：Crickets Night 3" },
	ambGust = { vol = 0.22, s = { 0.86, 1 }, len = 4, late = 2,   -- 一阵风
		cuts = { { 9120698415, 0.45, 4.4, 1.6, 1, 0.695 } },
		src = "ProSoundEffects：Whoosh By Howling Wind Light Rumbling 12" },
	-- 〔第一百零三包完〕
}

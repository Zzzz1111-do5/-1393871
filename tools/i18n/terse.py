# 界面文字改成只写状态的短句（用户 12-04「不要有任何的出戏文字表达 机制还原是基础 ui还原是最重要的」）：
#   python3 -I tools/i18n/terse.py        把下面 R 表里的键在 Lang.lua 里换成新的中 / 英文（键不存在、有重复的报出来，不动文件）
#   改完跑 tools/i18n/extract.py、build.py：别的语言里这几条的旧译文按英文原文对不上了，退回英文，等补译（tr/ 里加新行）
# 写法：状态词 / 短句；不解释机制、不提别的游戏、不写「估」、不写出处、不写开发口吻（服务器、刚开服、导入的模型……）
import os, re, sys

ROOT = os.getcwd()
LANG = os.path.join(ROOT, 'src', 'ReplicatedStorage', 'Lang.lua')

R = {
    # ---- 空战
    'air.ovrOn': ('迎角限制器 关', 'AoA limiter off'),
    'air.ovrOnTvc': ('迎角限制器 关', 'AoA limiter off'),
    'air.ovrMech': ('无迎角限制器', 'No AoA limiter'),
    'air.bombN1': ('投弹：单投', 'Bomb series: 1'),
    'air.bombN2': ('投弹：双投', 'Bomb series: 2'),
    'air.bombN0': ('投弹：齐投', 'Bomb series: all'),
    'air.poiSet': ('目标点已设定', 'Target point set'),
    'air.radarLostNotch': ('雷达丢失锁定', 'Radar lock lost'),
    'air.restWait': ('{1} 秒后开始补给', 'Rearming starts in {1} s'),
    'air.restRoll': ('己方机场 · 停稳后补给', 'Friendly airfield · stop to rearm'),
    'air.restFix': ('补给中 {1}%', 'Rearming {1}%'),
    'air.restNo': ('此处无法补给', 'Cannot rearm here'),
    'air.needRadar': ('需要雷达锁定', 'Radar lock required'),
    'air.madDog': ('未锁定发射', 'Launched without lock'),
    'air.gunJam': ('机炮过热 · {1} 秒', 'Gun overheated · {1} s'),
    'air.hoverOn': ('悬停 开', 'Hover on'),
    'air.hoverOff': ('悬停 关', 'Hover off'),
    'air.irOn': ('热成像', 'Thermal view'),
    'air.bsHint': ('F7 退出 · F 投弹 · Shift+B 投弹数量 · 中键 目标点 · Z 变焦', 'F7 exit · F drop · Shift+B series · MMB target point · Z zoom'),
    # ---- 开车
    'drv.hintSmoke': ('[M] 烟幕弹 ×{1}', '[M] Smoke ×{1}'),
    'drv.xrayInside': ('车内视角无法透视', 'X-ray unavailable from inside'),
    'drv.trackOn': ('自动跟踪 开', 'Auto-tracker on'),
    'drv.noNv': ('无夜视设备', 'No night vision device'),
    # ---- 吊舱
    'eo.sayHold': ('保持照射直至命中', 'Keep lasing until impact'),
    'eo.sayPoint': ('点跟踪 · 左键 投放 · Y 解除', 'Point track · click release · Y unlock'),
    'eo.sayArea': ('区域跟踪 · Y 锁定目标', 'Area track · Y lock target'),
    'eo.sayMask': ('视线受阻', 'Line of sight blocked'),
    'eo.point': ('点跟踪', 'Point track'),
    'eo.area': ('区域跟踪', 'Area track'),
    'eo.noPoint': ('区域跟踪', 'Area track'),
    'eo.lost': ('跟踪丢失', 'Track lost'),
    # ---- 地面车、改装件
    'veh.samNeedLock': ('需要雷达锁定', 'Radar lock required'),
    'veh.atgmElev': ('超出发射俯仰范围', 'Outside launch elevation limits'),
    'veh.essOn': ('发动机烟幕 开', 'Engine smoke on'),
    'veh.aglArc': ('超出射界', 'Outside firing arc'),
    'veh.flipHangar': ('车辆倾覆 · 按住 H 返回机库', 'Vehicle overturned · hold H to return to hangar'),
    'veh.flipExit': ('车辆倾覆 · 按 F 离开', 'Vehicle overturned · F to leave'),
    'kit.irJam': ('红外干扰生效', 'IR jammer effective'),
    'kit.copeDud': ('来袭弹未引爆', 'Incoming round failed to detonate'),
    'aa.munKill': ('拦截成功', 'Target intercepted'),
    'aps.hit': ('主动防护系统拦截 · 剩 {1} 发', 'APS intercept · {1} left'),
    'nvg.dawn': ('夜视仪 关', 'Night vision off'),
    # ---- 战斗规则
    'wt.needParts': ('无法维修：未研究「零件」', 'Cannot repair: Parts not researched'),
    'wt.needFpe': ('无法灭火：未研究「灭火器」', 'Cannot extinguish: FPE not researched'),
    'wt.tipFixing': ('维修中 {1}% · Y 取消', 'Repairing {1}% · Y cancel'),
    'wt.tipFix': ('按 Y 维修', 'Press Y to repair'),
    'wt.tipAmmoFire': ('弹药架起火 · {1} 秒内按 Y 灭火', 'Ammo rack fire · extinguish (Y) within {1} s'),
    'wt.noGun': ('主炮无法射击', 'Main gun inoperable'),
    'wt.lineupFull': ('出击阵容已满', 'Lineup is full'),
    'wt.noBackup': ('{1} 没有备用载具', 'No backup for {1}'),
    'wt.needSp': ('重生点数不足：需要 {1}，现有 {2}', 'Not enough spawn points: need {1}, have {2}'),
    'wt.groundFirst': ('首次出击须选择地面载具', 'First spawn must be a ground vehicle'),
    'wt.noScout': ('该载具无法侦察', 'This vehicle cannot scout'),
    'wt.scoutAgain': ('目标已被侦察 · {1} 秒', 'Target already scouted · {1} s'),
    'wt.tipRearm': ('补给中', 'Resupplying'),
    'wt.ffKill': ('击毁友军 {1}：−{2} SP', 'Friendly {1} destroyed: −{2} SP'),
    'wt.scoutKill': ('侦察助攻：{1} 被击毁', 'Scouting assist: {1} destroyed'),
    'wt.artyFar': ('超出火炮支援范围（{1} 米）', 'Out of artillery range ({1} m)'),
    'wt.xr.fs': ('长杆穿甲弹 · 穿深 {1} / 等效 {2} 毫米', 'Long-rod APFSDS · pen {1} / effective {2} mm'),
    'wt.xr.ap': ('全口径穿甲弹 · 穿深 {1} / 等效 {2} 毫米', 'AP · pen {1} / effective {2} mm'),
    'wt.xr.aphe': ('穿甲爆破弹 · 穿深 {1} / 等效 {2} 毫米', 'APHE · pen {1} / effective {2} mm'),
    'wt.xr.he': ('高爆弹 · 穿深 {1} / 等效 {2} 毫米', 'HE · pen {1} / effective {2} mm'),
    'wt.xr.hesh': ('碎甲弹 · 当量 {1} / 等效 {2} 毫米', 'HESH · equivalent {1} / effective {2} mm'),
    'wt.xr.tandem': ('串联破甲弹 · 穿深 {1} / 等效 {2} 毫米', 'Tandem HEAT · pen {1} / effective {2} mm'),
    'wta.e.overspeed': ('超速：机翼损毁', 'Overspeed: wing lost'),
    'wta.e.overG': ('过载：机翼损毁', 'Over-G: wing lost'),
    'wta.e.gearOff': ('超速：起落架损毁', 'Overspeed: landing gear lost'),
    'wta.tWing': ('机翼折断', 'Wing lost'),
    'wta.tEngDead': ('发动机损毁', 'Engine destroyed'),
    'wta.tEng': ('发动机受损', 'Engine damaged'),
    'wta.tEngLDead': ('左发动机损毁', 'Left engine destroyed'),
    'wta.tEngRDead': ('右发动机损毁', 'Right engine destroyed'),
    'wta.tTail': ('尾翼损毁', 'Tail destroyed'),
    'wta.tTailRotor': ('尾桨损毁', 'Tail rotor destroyed'),
    'wta.tCtrl': ('操纵面受损', 'Control surfaces damaged'),
    'wtm.mi.break': ('突破', 'Breakthrough'),
    'wtm.mi.dom': ('统治', 'Domination'),
    'wtm.mi.conq': ('征服', 'Conquest'),
    'wtm.lineupTitle': ('选择出击载具', 'Choose a vehicle'),
    # ---- 核打击
    'nuke.cd': ('核打击冷却中：{1} 秒', 'Nuclear strike cooldown: {1} s'),
    'nuke.launchedSub': ('惊雷-1 · {1} 秒后命中', 'Thunderclap-1 · impact in {1} s'),
    'nuke.incomingSub': ('敌方核导弹 · {1} 秒后命中', 'Enemy nuclear missile · impact in {1} s'),
    'nuke.fallout': ('辐射区', 'Radiation zone'),
    'nuke.bomberFoeSub': ('{1} 携带核弹', '{1} is carrying a nuclear weapon'),
    'hud.redeployTip': ('按 H 重新部署', 'Press H to redeploy'),
    # ---- 机库、科技树、试驾、测试场、地图
    'tree.loadSaved': ('{1}：挂载已保存', '{1}: loadout saved'),
    'tree.airMax': ('出击阵容最多 {1} 个飞行单位', 'Lineup allows up to {1} aircraft'),
    'tree.brHigh': ('战斗等级 {1} 过高：本局 {2}，上限 {3}', 'BR {1} too high: battle {2}, max {3}'),
    'tree.modDone': ('{1}：「{2}」研究完成', '{1}: {2} researched'),
    'tree.modLocked': ('未解锁：先研究上一级的两项改装', 'Locked: research two modifications of the previous tier'),
    'tree.crewLv': ('第 {1} 位乘员升至 {2} 级', 'Crew {1} reached level {2}'),
    'tree.testOn': ('试驾：{1}', 'Test drive: {1}'),
    'tree.testOnAir': ('试飞：{1}', 'Test flight: {1}'),
    'tree.testInAir': ('试飞：{1}', 'Test flight: {1}'),
    'tree.testOnPad': ('试飞：{1}', 'Test flight: {1}'),
    'tree.testOnSnow': ('试驾：{1}', 'Test drive: {1}'),
    'tree.rangeBusy': ('试驾场地准备中', 'Test range is being prepared'),
    'tree.snowBusy': ('试驾场地准备中', 'Test range is being prepared'),
    'tree.rangeMatch': ('本次在训练场试驾', 'Test drive on the training range'),
    'tree.testMatch': ('战斗即将开始：试驾结束', 'Battle is starting: test drive over'),
    'arm.queued': ('匹配中：先取消匹配', 'In queue: cancel matchmaking first'),
    'arm.busyZone': ('武器测试场准备中', 'Weapons range is being prepared'),
    'arm.busySnow': ('武器测试场准备中', 'Weapons range is being prepared'),
    'arm.inZone': ('本次在训练场', 'Using the training range'),
    'arm.moved': ('武器测试场已迁移：请重新进入', 'Weapons range moved: enter again'),
    'arm.match': ('战斗即将开始：武器测试结束', 'Battle is starting: weapons test over'),
    'arm.building': ('武器测试场准备中', 'Weapons range is being prepared'),
    'arm.on': ('武器测试场 · 地面 {1} · 固定翼 {2} · 直升机 {3}', 'Weapons range · ground {1} · fixed-wing {2} · helicopters {3}'),
    'arm.needGround': ('需要瞄准地面', 'Aim at the ground'),
    'arm.where.battle': ('{1}', '{1}'),
    'arm.where.zone': ('训练场', 'Training range'),
    'map.gotoNote': ('点击前往该地图', 'Click to travel to this map'),
    'map.switchNew': ('正在前往「{1}」……', 'Travelling to {1}…'),
    'map.sub': ('投票选择地图，票数最多的开战', 'Vote for the map; the most voted one is played'),
    'map.voteIdle': ('首票后 {1} 秒开战', 'Battle starts {1} s after the first vote'),
    'wsk.note': ('涂装只改变外观', 'Camouflage is cosmetic only'),
    'tech.radar.det': ('搜索距离 {2} km · 锁定距离 {3} km', 'Search {2} km · lock {3} km'),
    'tech.radar.stt': ('仅单目标跟踪', 'Single-target track only'),
    'tech.radar.iff': ('敌我识别：有', 'IFF: yes'),
    'tech.radar.noIff': ('敌我识别：无', 'IFF: no'),
    'tech.rcs': ('雷达反射截面约 {1} m²', 'RCS about {1} m²'),
    'rd.m.rws': ('边搜索边测距', 'Range while search'),
    'rd.m.tws': ('边扫描边跟踪', 'Track while scan'),
    'rd.m.acm': ('近距格斗', 'Air combat manoeuvring'),
    'rd.isOff': ('雷达 关', 'Radar off'),
    'rd.lockFar': ('超出锁定距离（{1} km）', 'Beyond lock range ({1} km)'),
    'rd.whyFov': ('目标超出雷达视场', 'Target outside radar field of view'),
    'rd.whyNotch': ('目标处于多普勒盲区', 'Target in the Doppler notch'),
    'rd.whyClutter': ('目标被地杂波遮蔽', 'Target masked by ground clutter'),
    'rd.iffFriend': ('友机', 'Friendly'),
    'hangar.weight': ('重量 {1}', 'Weight {1}'),
    'ui.holdHangar': ('按住 H 返回机库', 'Hold H to return to hangar'),
    # ---- 改装件说明（原来带出处、「估」、大段解释）
    'gar.opt.era': ('标配', 'Stock'),
    'gar.zoneOwn': ('标配', 'Stock'),
    'gar.d.era': ('爆炸反应装甲。被破甲弹、导弹命中的模块引爆并抵消大部分射流；重型模块对穿甲弹也有削弱。引爆过的模块不再提供防护。',
                  'Explosive reactive armour. A block hit by a shaped charge detonates and defeats most of the jet; heavy blocks also degrade kinetic rounds. A spent block gives no protection.'),
    'gar.d.none': ('不安装主动防护系统。', 'No active protection system.'),
    'gar.d.hk': ('硬杀伤主动防护系统：在车体外拦截来袭的火箭弹与导弹。无法拦截炮弹和攻顶弹药。',
                 'Hard-kill active protection system: intercepts incoming rockets and missiles away from the hull. Cannot stop shells or top-attack munitions.'),
    'gar.d.gau8': ('炮塔顶部加装 30 毫米转管机炮，按 3 切换。', 'A 30 mm rotary cannon on the turret roof. Press 3 to select.'),
    'gar.d.eraZones': ('选择爆炸反应装甲的安装区域：炮塔正面、炮塔侧面、首上、侧裙板。', 'Choose where explosive reactive armour is fitted: turret front, turret sides, upper glacis, side skirts.'),
    'gar.d.shtora': ('「窗帘-1」光电对抗系统：激光告警接收机与红外干扰机。受激光照射时自动施放烟幕，并干扰半自动指令制导的反坦克导弹。',
                     'Shtora-1 electro-optical countermeasures: laser warning receivers and IR jammers. Deploys smoke automatically when lased and jams SACLOS anti-tank missiles.'),
    'gar.d.fy2': ('FY-2 爆炸反应装甲。对单级破甲战斗部效果显著，对串联战斗部效果有限，对穿甲弹无效。',
                  'FY-2 explosive reactive armour. Effective against single shaped charges, limited against tandem warheads, no effect on kinetic rounds.'),
    'gar.d.fy4': ('FY-4 重型爆炸反应装甲。可同时削弱破甲战斗部与长杆穿甲弹。', 'FY-4 heavy explosive reactive armour. Degrades both shaped charges and long-rod penetrators.'),
    'gar.d.arat': ('ARAT-1 爆炸反应装甲（M19 模块）。用于防御单级破甲战斗部。', 'ARAT-1 explosive reactive armour (M19 tiles). Protects against single shaped charges.'),
    'gar.d.arat2': ('ARAT-2 爆炸反应装甲（M32 模块），叠装在 M19 外侧，用于防御串联战斗部。', 'ARAT-2 explosive reactive armour (M32 tiles) over the M19 tiles. Protects against tandem warheads.'),
    'gar.d.gl5': ('GL5 主动防护系统：四个发射单元与四部毫米波雷达，方位 360°、俯仰 20° 以内拦截来袭弹药。',
                  'GL5 active protection system: four launchers and four millimetre-wave radars intercept threats through 360° in azimuth and up to 20° in elevation.'),
    'gar.d.trophy': ('Trophy 主动防护系统：炮塔两侧各一个可旋转的发射器，雷达 360° 覆盖。加装后炮塔转速下降。',
                     'Trophy active protection system: a rotating launcher on each side of the turret with 360° radar coverage. Reduces turret traverse speed.'),
    'gar.d.arenam': ('竞技场-M 主动防护系统：炮塔周围的对抗弹向上抛射，在来袭弹药上方起爆。覆盖前方 270°、俯仰 20° 以内。',
                     'Arena-M active protection system: countermeasures are thrown upward and detonate above the incoming round. Covers the frontal 270°, up to 20° in elevation.'),
    'gar.d.lws': ('激光告警接收机：受激光照射时报警、指示方位，并自动施放烟幕。', 'Laser warning receiver: alerts and gives the bearing when lased, and deploys smoke automatically.'),
    'gar.d.jd3': ('JD-3 激光对抗系统：激光告警、激光压制与自动烟幕。', 'JD-3 laser countermeasure system: laser warning, laser dazzler and automatic smoke.'),
    'gar.d.slat': ('格栅装甲：装在车体后部、侧后部与炮塔尾部，可使单级破甲战斗部的引信失效。对导弹和炮弹无效。',
                   'Slat armour on the hull rear, rear sides and turret bustle. Can defeat the fuze of single shaped charges. No effect on missiles or shells.'),
    'gar.d.belly': ('车底防雷板：减轻地雷与车底爆炸造成的损伤。', 'Belly armour plate: reduces damage from mines and under-hull blasts.'),
    'gar.d.plow': ('全宽扫雷犁：开辟 4.2 米宽的通路。按 J 放下 / 升起。', 'Full-width mine plough: clears a 4.2 m lane. Press J to lower / raise.'),
    'gar.d.mcs': ('多光谱伪装网：降低可见光、红外与雷达特征，缩短被发现的距离。', 'Multispectral camouflage net: lowers visual, infrared and radar signature and shortens detection range.'),
    'gar.d.ep': ('逐格选择爆炸反应装甲的安装位置。标配的模块无法拆除。', 'Place explosive reactive armour tile by tile. Stock tiles cannot be removed.'),
    # ---- 系统提示、教程小字（原来带开发口吻：Studio、服务器、输出窗口……）
    'save.off': ('存档服务不可用：本局进度无法保存', 'Save service unavailable: progress will not be saved'),
    'save.fail': ('存档失败，稍后自动重试', 'Save failed; retrying shortly'),
    'place.noBattle': ('当前没有可加入的对战', 'No battle available to join'),
    'sys.unbaked': ('地形生成中，可能出现卡顿', 'Terrain is being generated; performance may drop'),
    'sys.perfAuto': ('帧率过低：已打开性能面板（` 键关闭）', 'Low frame rate: performance panel opened (` to close)'),
    'hud.tip.2': ('跟随屏幕上的目标标记前往据点，进入据点范围即可占领。', 'Follow the objective markers; enter a capture zone to capture it.'),
    'hud.tip.3': ('载具被击毁后返回机库，选择下一辆载具出击。', 'When your vehicle is destroyed you return to the hangar; choose the next one.'),
    'hud.tip.4': ('按 Tab 查看战况，按 M 查看地图。', 'Press Tab for the scoreboard and M for the map.'),
    'coach.common': ('Tab 战况 · M 地图 · H 重新部署 · N 夜视 · V 视角 · F1 按键', 'Tab scoreboard · M map · H redeploy · N night vision · V view · F1 controls'),
    'coach.redeploy': ('重新部署', 'Redeploy'),
    'coach.hangar': ('长按：返回机库', 'Hold: return to hangar'),
    'coach.bail': ('离开飞机', 'Leave the aircraft'),
    'coach.spool': ('旋翼加速中', 'Rotor spooling up'),
    'shop.thanks': ('充值成功：{1} 金币已到账', 'Purchase complete: {1} coins added'),
    'shop.saveFail': ('金币暂未入账，系统将自动重试', 'Coins not credited yet; the system will retry'),
    'pass.thanks': ('已解锁：{1}', 'Unlocked: {1}'),
    'eco.needVeh': ('未解锁（{1} 金币）', 'Locked ({1} coins)'),
    'wtt.rackOut': ('待发弹架已空', 'Ready rack empty'),
}


def lua_q(s):
    return '"' + s.replace('\\', '\\\\').replace('"', '\\"').replace('\n', '\\n') + '"'


def main():
    s = open(LANG, encoding='utf-8').read()
    bad = []
    n = 0
    for k, (zh, en) in R.items():
        pat = re.compile(r'^add\("' + re.escape(k) + r'",\s*"(?:[^"\\]|\\.)*",\s*\n?\s*"(?:[^"\\]|\\.)*"\)', flags=re.M)
        ms = pat.findall(s)
        if len(ms) != 1:
            bad.append('%s（找到 %d 处）' % (k, len(ms)))
            continue
        new = 'add(%s, %s, %s)' % (lua_q(k), lua_q(zh), lua_q(en))
        if ms[0] != new:
            s = pat.sub(lambda _m: new, s)
            n += 1
    if bad:
        print('这些键对不上，没动文件：' + '、'.join(bad))
        sys.exit(1)
    open(LANG, 'w', encoding='utf-8').write(s)
    print('换了 %d 条（表里一共 %d 条）' % (n, len(R)))


if __name__ == '__main__':
    main()

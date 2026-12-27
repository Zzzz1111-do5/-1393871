"""把 fontsource 按 unicode 分片的 woff2 合成只含所需字的 TTF（字幕、镜内文字、片名用）。
FILM=.. python fonts.py"""
import os, re, glob, io
from fontTools.ttLib import TTFont
from fontTools import subset
from fontTools.merge import Merger
F = os.environ["FILM"]; SRC = F+"/assets/font/dl/x"; OUT = F+"/assets/font"
TEXT = """出发前，我数了一遍。三辆车，九个人。猎鹰，山鹰洞幺，已过线。猎鹰收到。保持联络。十一点方向……有反光。停！伏击！倒车，放烟！洞两履带断了！动不了了！
十一点，坦克，穿甲弹——好！放！六辆……不，八辆。车长，撤不撤？不撤。洞两还在后面。猎鹰，猎鹰！请求空中支援！……没人回话。山鹰，抬头。山鹰，跟我上！天黑前，我又数了一遍。九个人。一个都没少。
全面大战场没有人，单独作战。拂晓黎明黄昏无名沙海·：:「」『』“”（）()[]【】、,.;；!?？…—-–+±°×/%#&@*=<>|_ 炮长镜昼光夜视热像倍率方位俯仰测距弹种穿甲破榴待发装填稳定目标锁定米密位开火车体炮塔左右前后高低单位激光就绪正常告警
呼叫请求支援收到明白完毕洞幺两三四五六七八九十百千万零一二年月日时分秒旁白飞行员二号车飞豹直升机歼轰投放弹舱开敌我距离速度高度航向坐标区域战场实机画面模型在搜索游玩加入战斗立即此刻未来英雄集结即刻开战游戏上线"""
CH = sorted(set(TEXT.replace("\n", "")) | set(map(chr, range(32, 127))) | set("ⅠⅡⅢ①②③●○■□▲△▼▽◆◇←→↑↓"))
def build(fam, wt, name):
    d = f"{SRC}/fontsource-{fam}-6.0.0/package/files"; got = {}; parts = []
    for p in sorted(glob.glob(f"{d}/{fam}-*-{wt}-normal*.woff2")):
        f = TTFont(p); cm = f.getBestCmap(); w = [c for c in CH if ord(c) in cm and c not in got]
        if not w: continue
        for c in w: got[c] = p
        o = subset.Options(); o.layout_features = []; o.hinting = False; o.notdef_outline = True; o.flavor = None; o.drop_tables += ["GSUB", "GPOS", "GDEF", "vhea", "vmtx", "VORG", "BASE", "STAT", "meta", "DSIG"]
        s = subset.Subsetter(o); s.populate(unicodes=[ord(c) for c in w]); s.subset(f); f.flavor = None; q = f"/tmp/_{name}_{len(parts)}.ttf"; f.save(q); parts.append(q)
    m = Merger().merge(parts); m.save(f"{OUT}/{name}.ttf"); [os.remove(q) for q in parts]; miss = [c for c in CH if c not in got]; print(name, "字", len(got), "片", len(parts), "缺", "".join(miss), os.path.getsize(f"{OUT}/{name}.ttf"))
if __name__ == "__main__":
    for a in (("noto-sans-sc", 400, "sans400"), ("noto-sans-sc", 500, "sans500"), ("noto-sans-sc", 700, "sans700"), ("noto-sans-sc", 900, "sans900"), ("noto-serif-sc", 600, "serif600"), ("noto-serif-sc", 900, "serif900")): build(*a)

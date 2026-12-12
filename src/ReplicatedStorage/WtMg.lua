-- 自动生成（tools/wt/mgtable.py，数据是战雷官方维基各车型页：tools/wt/units.json）——不要手改，改生成器再跑
-- 每辆车（VehDefs 的 id）每挺机枪（coax 并列、hmg 车长的大口径、pkt BMPT 的并列）照战雷那一辆车：
--   n 型号、rof 射速（发 / 分）、belt 一条弹带几发、rounds 一共带几发、rl 换弹带（秒：基础乘员、王牌乘员）、
--   tr 默认弹带每一发是不是曳光弹（T 是、. 不是，按顺序循环）、fill 默认弹带、pen 10 / 100 / 500 / 1000 / 1500 / 2000 米的穿深（毫米）
--   用法：VehDefs.wOf(d, wid)（射速、弹带、备弹、换弹）、Ballistics.mgTracer（哪几发画曳光）
return {
  adats = {
    coax = { n = "12.7 mm M3P", rof = 1100, belt = 100, rounds = 600, rl = { 10.4, 8 }, tr = "T..T", fill = "API-T/I/AP/API-T", pen = { 31, 29, 21, 14, 9, 6 } },
    hmg = { n = "12.7 mm M3P", rof = 1100, belt = 100, rounds = 600, rl = { 10.4, 8 }, tr = "T..T", fill = "API-T/I/AP/API-T", pen = { 31, 29, 21, 14, 9, 6 } },
  },
  bmp1 = {
    coax = { n = "7.62 mm PKT", rof = 700, belt = 1000, rounds = 2000, rl = { 10.4, 8 }, tr = ".T", fill = "AP-I/API-T", pen = { 13, 12, 7, 3, 2, 0 } },
  },
  bmp2 = {
    coax = { n = "7.62 mm PKT", rof = 700, belt = 250, rounds = 2000, rl = { 10.4, 8 }, tr = ".T", fill = "AP-I/API-T", pen = { 13, 12, 7, 3, 2, 0 } },
  },
  bmp2m = {
    coax = { n = "7.62 mm PKTM", rof = 700, belt = 250, rounds = 2000, rl = { 10.4, 8 }, tr = ".T", fill = "AP-I/API-T", pen = { 13, 12, 7, 3, 2, 0 } },
  },
  bmpt = {
    pkt = { n = "7.62 mm PKT", rof = 700, belt = 250, rounds = 2000, rl = { 10.4, 8 }, tr = ".T", fill = "AP-I/API-T", pen = { 13, 12, 7, 3, 2, 0 } },
  },
  kpz70 = {
    coax = { n = "7.62 mm MG3A1", rof = 1200, belt = 200, rounds = 6000, rl = { 10.4, 8 }, tr = ".T", fill = "AP/T", pen = { 13, 12, 7, 3, 2, 0 } },
  },
  leo1 = {
    coax = { n = "7.62 mm MG3A1", rof = 1200, belt = 200, rounds = 5400, rl = { 10.4, 8 }, tr = ".T", fill = "AP/T", pen = { 13, 12, 7, 3, 2, 0 } },
  },
  leo1a1a1 = {
    coax = { n = "7.62 mm MG3A1", rof = 1200, belt = 200, rounds = 4400, rl = { 10.4, 8 }, tr = ".T", fill = "AP/T", pen = { 13, 12, 7, 3, 2, 0 } },
  },
  leo1a5 = {
    coax = { n = "7.62 mm MG3A1", rof = 1200, belt = 200, rounds = 4600, rl = { 10.4, 8 }, tr = ".T", fill = "AP/T", pen = { 13, 12, 7, 3, 2, 0 } },
  },
  leo2a0 = {
    coax = { n = "7.62 mm MG3A1", rof = 1200, belt = 200, rounds = 4600, rl = { 10.4, 8 }, tr = ".T", fill = "AP/T", pen = { 13, 12, 7, 3, 2, 0 } },
  },
  leo2a4 = {
    coax = { n = "7.62 mm MG3A1", rof = 1200, belt = 200, rounds = 4600, rl = { 10.4, 8 }, tr = ".T", fill = "AP/T", pen = { 13, 12, 7, 3, 2, 0 } },
  },
  leo2a5 = {
    coax = { n = "7.62 mm MG3A1", rof = 1200, belt = 200, rounds = 4400, rl = { 10.4, 8 }, tr = ".T", fill = "AP/T", pen = { 13, 12, 7, 3, 2, 0 } },
  },
  leo2a6 = {
    coax = { n = "7.62 mm MG3A1", rof = 1200, belt = 200, rounds = 4400, rl = { 10.4, 8 }, tr = ".T", fill = "AP/T", pen = { 13, 12, 7, 3, 2, 0 } },
  },
  leo2a7v = {
    coax = { n = "7.62 mm MG3A1", rof = 1200, belt = 200, rounds = 4400, rl = { 10.4, 8 }, tr = ".T", fill = "AP/T", pen = { 13, 12, 7, 3, 2, 0 } },
  },
  m1 = {
    coax = { n = "7.62 mm M240", rof = 940, belt = 200, rounds = 10000, rl = { 10.4, 8 }, tr = ".T", fill = "AP/T", pen = { 13, 12, 7, 3, 2, 0 } },
    hmg = { n = "12.7 mm M2HB", rof = 575, belt = 100, rounds = 900, rl = { 10.4, 8 }, tr = "T..T", fill = "API-T/I/AP/API-T", pen = { 31, 29, 21, 14, 9, 6 } },
  },
  m1a1base = {
    coax = { n = "7.62 mm M240", rof = 940, belt = 200, rounds = 10000, rl = { 10.4, 8 }, tr = ".T", fill = "AP/T", pen = { 13, 12, 7, 3, 2, 0 } },
    hmg = { n = "12.7 mm M2HB", rof = 575, belt = 100, rounds = 900, rl = { 10.4, 8 }, tr = "T..T", fill = "API-T/I/AP/API-T", pen = { 31, 29, 21, 14, 9, 6 } },
  },
  m1a1hc = {
    coax = { n = "7.62 mm M240", rof = 940, belt = 200, rounds = 10000, rl = { 10.4, 8 }, tr = ".T", fill = "AP/T", pen = { 13, 12, 7, 3, 2, 0 } },
    hmg = { n = "12.7 mm M2HB", rof = 575, belt = 100, rounds = 900, rl = { 10.4, 8 }, tr = "T..T", fill = "API-T/I/AP/API-T", pen = { 31, 29, 21, 14, 9, 6 } },
  },
  m1a2 = {
    coax = { n = "7.62 mm M240", rof = 940, belt = 200, rounds = 10000, rl = { 10.4, 8 }, tr = ".T", fill = "AP/T", pen = { 13, 12, 7, 3, 2, 0 } },
    hmg = { n = "12.7 mm M2HB", rof = 575, belt = 400, rounds = 800, rl = { 10.4, 8 }, tr = "T..T", fill = "API-T/I/AP/API-T", pen = { 31, 29, 21, 14, 9, 6 } },
  },
  m1a2base = {
    coax = { n = "7.62 mm M240", rof = 940, belt = 200, rounds = 10000, rl = { 10.4, 8 }, tr = ".T", fill = "AP/T", pen = { 13, 12, 7, 3, 2, 0 } },
    hmg = { n = "12.7 mm M2HB", rof = 575, belt = 100, rounds = 900, rl = { 10.4, 8 }, tr = "T..T", fill = "API-T/I/AP/API-T", pen = { 31, 29, 21, 14, 9, 6 } },
  },
  m1a2sep = {
    coax = { n = "7.62 mm M240", rof = 940, belt = 200, rounds = 10000, rl = { 10.4, 8 }, tr = ".T", fill = "AP/T", pen = { 13, 12, 7, 3, 2, 0 } },
    hmg = { n = "12.7 mm M2HB", rof = 575, belt = 100, rounds = 900, rl = { 10.4, 8 }, tr = "T..T", fill = "API-T/I/AP/API-T", pen = { 31, 29, 21, 14, 9, 6 } },
  },
  m1a2sep3 = {
    coax = { n = "7.62 mm M240", rof = 940, belt = 200, rounds = 10000, rl = { 10.4, 8 }, tr = ".T", fill = "AP/T", pen = { 13, 12, 7, 3, 2, 0 } },
    hmg = { n = "12.7 mm M2HB", rof = 575, belt = 400, rounds = 800, rl = { 10.4, 8 }, tr = "T..T", fill = "API-T/I/AP/API-T", pen = { 31, 29, 21, 14, 9, 6 } },
  },
  m1ip = {
    coax = { n = "7.62 mm M240", rof = 940, belt = 200, rounds = 10000, rl = { 10.4, 8 }, tr = ".T", fill = "AP/T", pen = { 13, 12, 7, 3, 2, 0 } },
    hmg = { n = "12.7 mm M2HB", rof = 575, belt = 100, rounds = 900, rl = { 10.4, 8 }, tr = "T..T", fill = "API-T/I/AP/API-T", pen = { 31, 29, 21, 14, 9, 6 } },
  },
  m2a0 = {
    coax = { n = "7.62 mm M240", rof = 940, belt = 200, rounds = 4400, rl = { 10.4, 8 }, tr = ".T", fill = "AP/T", pen = { 13, 12, 7, 3, 2, 0 } },
  },
  m2a2 = {
    coax = { n = "7.62 mm M240", rof = 940, belt = 200, rounds = 4400, rl = { 10.4, 8 }, tr = ".T", fill = "AP/T", pen = { 13, 12, 7, 3, 2, 0 } },
  },
  m2a3 = {
    coax = { n = "7.62 mm M240", rof = 940, belt = 200, rounds = 4400, rl = { 10.4, 8 }, tr = ".T", fill = "AP/T", pen = { 13, 12, 7, 3, 2, 0 } },
  },
  m551 = {
    coax = { n = "7.62 mm M73", rof = 500, belt = 250, rounds = 3000, rl = { 10.4, 8 }, tr = ".T", fill = "AP/T", pen = { 13, 12, 7, 3, 2, 0 } },
    hmg = { n = "12.7 mm M2HB", rof = 575, belt = 100, rounds = 1000, rl = { 10.4, 8 }, tr = "T..T", fill = "API-T/I/AP/API-T", pen = { 31, 29, 21, 14, 9, 6 } },
  },
  m60 = {
    coax = { n = "7.62 mm M73", rof = 500, belt = 250, rounds = 6000, rl = { 10.4, 8 }, tr = ".T", fill = "AP/T", pen = { 13, 12, 7, 3, 2, 0 } },
    hmg = { n = "12.7 mm M85", rof = 625, belt = 180, rounds = 900, rl = { 10.4, 8 }, tr = "....T", fill = "AP-I/AP-I/AP-I/AP-I/API-T", pen = { 28, 26, 18, 11, 7, 4 } },
  },
  m60a1 = {
    coax = { n = "7.62 mm M73", rof = 500, belt = 250, rounds = 6000, rl = { 10.4, 8 }, tr = ".T", fill = "AP/T", pen = { 13, 12, 7, 3, 2, 0 } },
    hmg = { n = "12.7 mm M85", rof = 625, belt = 180, rounds = 900, rl = { 10.4, 8 }, tr = "....T", fill = "AP-I/AP-I/AP-I/AP-I/API-T", pen = { 28, 26, 18, 11, 7, 4 } },
  },
  m60a1rise = {
    coax = { n = "7.62 mm M240", rof = 940, belt = 200, rounds = 6000, rl = { 10.4, 8 }, tr = ".T", fill = "AP/T", pen = { 13, 12, 7, 3, 2, 0 } },
    hmg = { n = "12.7 mm M85", rof = 625, belt = 180, rounds = 900, rl = { 10.4, 8 }, tr = "....T", fill = "AP-I/AP-I/AP-I/AP-I/API-T", pen = { 28, 26, 18, 11, 7, 4 } },
  },
  m60a3 = {
    coax = { n = "7.62 mm M240", rof = 940, belt = 200, rounds = 6000, rl = { 10.4, 8 }, tr = ".T", fill = "AP/T", pen = { 13, 12, 7, 3, 2, 0 } },
    hmg = { n = "12.7 mm M85", rof = 625, belt = 180, rounds = 900, rl = { 10.4, 8 }, tr = "....T", fill = "AP-I/AP-I/AP-I/AP-I/API-T", pen = { 28, 26, 18, 11, 7, 4 } },
  },
  marder1a3 = {
    coax = { n = "7.62 mm MG3A1", rof = 1200, belt = 200, rounds = 4400, rl = { 10.4, 8 }, tr = ".T", fill = "AP/T", pen = { 13, 12, 7, 3, 2, 0 } },
  },
  strela1 = {
    coax = { n = "7.62 mm PKMB", rof = 700, belt = 250, rounds = 1000, rl = { 10.4, 8 }, tr = ".T", fill = "AP-I/API-T", pen = { 13, 12, 7, 3, 2, 0 } },
  },
  t3485 = {
    coax = { n = "7.62 mm DT", rof = 600, belt = 63, rounds = 1890, rl = { 10.4, 8 }, tr = ".T", fill = "AP-I/API-T", pen = { 13, 12, 7, 3, 2, 0 } },
  },
  t64a = {
    coax = { n = "7.62 mm PKT", rof = 700, belt = 250, rounds = 2000, rl = { 10.4, 8 }, tr = ".T", fill = "AP-I/API-T", pen = { 13, 12, 7, 3, 2, 0 } },
  },
  t64b = {
    coax = { n = "7.62 mm PKT", rof = 700, belt = 250, rounds = 1250, rl = { 10.4, 8 }, tr = ".T", fill = "AP-I/API-T", pen = { 13, 12, 7, 3, 2, 0 } },
    hmg = { n = "12.7 mm NSVT", rof = 700, belt = 150, rounds = 300, rl = { 6.5, 5 }, tr = "T.T.", fill = "API-T/IAI/API-T/AP-I(c)", pen = { 34, 32, 24, 17, 12, 8 } },
  },
  t72a = {
    coax = { n = "7.62 mm PKT", rof = 700, belt = 250, rounds = 2000, rl = { 10.4, 8 }, tr = ".T", fill = "AP-I/API-T", pen = { 13, 12, 7, 3, 2, 0 } },
    hmg = { n = "12.7 mm NSVT", rof = 700, belt = 60, rounds = 300, rl = { 6.5, 5 }, tr = "T.T.", fill = "API-T/IAI/API-T/AP-I(c)", pen = { 34, 32, 24, 17, 12, 8 } },
  },
  t72b = {
    coax = { n = "7.62 mm PKT", rof = 700, belt = 250, rounds = 2000, rl = { 10.4, 8 }, tr = ".T", fill = "AP-I/API-T", pen = { 13, 12, 7, 3, 2, 0 } },
    hmg = { n = "12.7 mm NSVT", rof = 700, belt = 60, rounds = 300, rl = { 6.5, 5 }, tr = "T.T.", fill = "API-T/IAI/API-T/AP-I(c)", pen = { 34, 32, 24, 17, 12, 8 } },
  },
  t72b3 = {
    coax = { n = "7.62 mm PKTM", rof = 700, belt = 250, rounds = 2000, rl = { 10.4, 8 }, tr = ".T", fill = "AP-I/API-T", pen = { 13, 12, 7, 3, 2, 0 } },
    hmg = { n = "12.7 mm 6P49", rof = 700, belt = 60, rounds = 300, rl = { 6.5, 5 }, tr = "T.T.", fill = "API-T/IAI/API-T/AP-I(c)", pen = { 34, 32, 24, 17, 12, 8 } },
  },
  t72ural = {
    coax = { n = "7.62 mm PKT", rof = 700, belt = 250, rounds = 2000, rl = { 10.4, 8 }, tr = ".T", fill = "AP-I/API-T", pen = { 13, 12, 7, 3, 2, 0 } },
    hmg = { n = "12.7 mm NSVT", rof = 700, belt = 60, rounds = 300, rl = { 6.5, 5 }, tr = "T.T.", fill = "API-T/IAI/API-T/AP-I(c)", pen = { 34, 32, 24, 17, 12, 8 } },
  },
  t80b = {
    coax = { n = "7.62 mm PKT", rof = 700, belt = 250, rounds = 1250, rl = { 10.4, 8 }, tr = ".T", fill = "AP-I/API-T", pen = { 13, 12, 7, 3, 2, 0 } },
    hmg = { n = "12.7 mm NSVT", rof = 700, belt = 100, rounds = 300, rl = { 6.5, 5 }, tr = "T.T.", fill = "API-T/IAI/API-T/AP-I(c)", pen = { 34, 32, 24, 17, 12, 8 } },
  },
  t80bvm = {
    coax = { n = "7.62 mm PKTM", rof = 700, belt = 250, rounds = 1250, rl = { 10.4, 8 }, tr = ".T", fill = "AP-I/API-T", pen = { 13, 12, 7, 3, 2, 0 } },
    hmg = { n = "12.7 mm NSVT", rof = 700, belt = 100, rounds = 300, rl = { 6.5, 5 }, tr = "T.T.", fill = "API-T/IAI/API-T/AP-I(c)", pen = { 34, 32, 24, 17, 12, 8 } },
  },
  t80u = {
    coax = { n = "7.62 mm PKT", rof = 700, belt = 250, rounds = 1250, rl = { 10.4, 8 }, tr = ".T", fill = "AP-I/API-T", pen = { 13, 12, 7, 3, 2, 0 } },
    hmg = { n = "12.7 mm NSVT", rof = 700, belt = 100, rounds = 500, rl = { 6.5, 5 }, tr = "T.T.", fill = "API-T/IAI/API-T/AP-I(c)", pen = { 34, 32, 24, 17, 12, 8 } },
  },
  t90a = {
    coax = { n = "7.62 mm PKT", rof = 700, belt = 250, rounds = 2000, rl = { 10.4, 8 }, tr = ".T", fill = "AP-I/API-T", pen = { 13, 12, 7, 3, 2, 0 } },
    hmg = { n = "12.7 mm 6P49", rof = 700, belt = 150, rounds = 300, rl = { 6.5, 5 }, tr = "T.T.", fill = "API-T/IAI/API-T/AP-I(c)", pen = { 34, 32, 24, 17, 12, 8 } },
  },
  t90m = {
    coax = { n = "7.62 mm PKT", rof = 700, belt = 250, rounds = 2000, rl = { 10.4, 8 }, tr = ".T", fill = "AP-I/API-T", pen = { 13, 12, 7, 3, 2, 0 } },
    hmg = { n = "12.7 mm 6P49MT", rof = 700, belt = nil, rounds = 300, rl = nil, tr = "T.T.", fill = "API-T/IAI/API-T/AP-I(c)", pen = { 34, 32, 24, 17, 12, 8 } },
  },
  type10 = {
    coax = { n = "7.62 mm Type 74", rof = 700, belt = 250, rounds = 3000, rl = { 10.4, 8 }, tr = "..T", fill = "AP/AP/T", pen = { 13, 12, 7, 3, 2, 0 } },
    hmg = { n = "12.7 mm M2HB", rof = 575, belt = 100, rounds = 1000, rl = { 10.4, 8 }, tr = "T..T", fill = "API-T/I/AP/API-T", pen = { 31, 29, 21, 14, 9, 6 } },
  },
  type59 = {
    coax = { n = "7.62 mm Type 59", rof = 600, belt = 250, rounds = 3000, rl = { 10.4, 8 }, tr = ".T", fill = "AP-I/API-T", pen = { 13, 12, 7, 3, 2, 0 } },
    hmg = { n = "12.7 mm Type 54", rof = 600, belt = 50, rounds = 500, rl = { 10.4, 8 }, tr = "T.T.", fill = "API-T/IAI/API-T/AP-I(c)", pen = { 34, 32, 24, 17, 12, 8 } },
  },
  type69 = {
    coax = { n = "7.62 mm Type 59", rof = 600, belt = 250, rounds = 3500, rl = { 10.4, 8 }, tr = ".T", fill = "AP-I/API-T", pen = { 13, 12, 7, 3, 2, 0 } },
    hmg = { n = "12.7 mm Type 54", rof = 600, belt = 50, rounds = 500, rl = { 10.4, 8 }, tr = "T.T.", fill = "API-T/IAI/API-T/AP-I(c)", pen = { 34, 32, 24, 17, 12, 8 } },
  },
  type74 = {
    coax = { n = "7.62 mm Type 74", rof = 700, belt = 250, rounds = 4500, rl = { 10.4, 8 }, tr = "..T", fill = "AP/AP/T", pen = { 13, 12, 7, 3, 2, 0 } },
    hmg = { n = "12.7 mm M2HB", rof = 575, belt = 100, rounds = 600, rl = { 10.4, 8 }, tr = "T..T", fill = "API-T/I/AP/API-T", pen = { 31, 29, 21, 14, 9, 6 } },
  },
  type74g = {
    coax = { n = "7.62 mm Type 74", rof = 700, belt = 250, rounds = 4500, rl = { 10.4, 8 }, tr = "..T", fill = "AP/AP/T", pen = { 13, 12, 7, 3, 2, 0 } },
    hmg = { n = "12.7 mm M2HB", rof = 575, belt = 100, rounds = 600, rl = { 10.4, 8 }, tr = "T..T", fill = "API-T/I/AP/API-T", pen = { 31, 29, 21, 14, 9, 6 } },
  },
  type86 = {
    coax = { n = "7.62 mm Type 86", rof = 700, belt = 250, rounds = 2000, rl = { 10.4, 8 }, tr = ".T", fill = "AP-I/API-T", pen = { 13, 12, 7, 3, 2, 0 } },
  },
  type87rcv = {
    coax = { n = "7.62 mm Type 74", rof = 700, belt = 250, rounds = 4000, rl = { 10.4, 8 }, tr = "..T", fill = "AP/AP/T", pen = { 13, 12, 7, 3, 2, 0 } },
  },
  zbd04g = {
    coax = { n = "5.8 mm QJT", rof = 800, belt = 200, rounds = 2000, rl = { 10.4, 8 }, tr = ".T", fill = "AP/T", pen = { 13, 12, 7, 3, 2, 0 } },
  },
  zbl08g = {
    coax = { n = "5.8 mm QJT", rof = 800, belt = 200, rounds = 2000, rl = { 10.4, 8 }, tr = ".T", fill = "AP/T", pen = { 13, 12, 7, 3, 2, 0 } },
  },
  ztz96 = {
    coax = { n = "7.62 mm Type 86", rof = 700, belt = 250, rounds = 2500, rl = { 10.4, 8 }, tr = ".T", fill = "AP-I/API-T", pen = { 13, 12, 7, 3, 2, 0 } },
    hmg = { n = "12.7 mm QJC88A", rof = 600, belt = 150, rounds = 600, rl = { 6.5, 5 }, tr = "T.T.", fill = "API-T/IAI/API-T/AP-I(c)", pen = { 34, 32, 24, 17, 12, 8 } },
  },
  ztz96a = {
    coax = { n = "7.62 mm Type 86", rof = 700, belt = 250, rounds = 2500, rl = { 10.4, 8 }, tr = ".T", fill = "AP-I/API-T", pen = { 13, 12, 7, 3, 2, 0 } },
    hmg = { n = "12.7 mm QJC88A", rof = 600, belt = 150, rounds = 600, rl = { 6.5, 5 }, tr = "T.T.", fill = "API-T/IAI/API-T/AP-I(c)", pen = { 34, 32, 24, 17, 12, 8 } },
  },
  ztz96base = {
    coax = { n = "7.62 mm Type 86", rof = 700, belt = 250, rounds = 2500, rl = { 10.4, 8 }, tr = ".T", fill = "AP-I/API-T", pen = { 13, 12, 7, 3, 2, 0 } },
    hmg = { n = "12.7 mm QJC88A", rof = 600, belt = 150, rounds = 600, rl = { 6.5, 5 }, tr = "T.T.", fill = "API-T/IAI/API-T/AP-I(c)", pen = { 34, 32, 24, 17, 12, 8 } },
  },
  ztz99a = {
    coax = { n = "5.8 mm QJT", rof = 800, belt = 200, rounds = 2600, rl = { 10.4, 8 }, tr = ".T", fill = "AP/T", pen = { 13, 12, 7, 3, 2, 0 } },
    hmg = { n = "12.7 mm QJC88A", rof = 600, belt = 150, rounds = 600, rl = { 6.5, 5 }, tr = "T.T.", fill = "API-T/IAI/API-T/AP-I(c)", pen = { 34, 32, 24, 17, 12, 8 } },
  },
  ztz99base = {
    coax = { n = "7.62 mm Type 86", rof = 700, belt = 250, rounds = 2500, rl = { 10.4, 8 }, tr = ".T", fill = "AP-I/API-T", pen = { 13, 12, 7, 3, 2, 0 } },
    hmg = { n = "12.7 mm QJC88A", rof = 600, belt = 150, rounds = 600, rl = { 6.5, 5 }, tr = "T.T.", fill = "API-T/IAI/API-T/AP-I(c)", pen = { 34, 32, 24, 17, 12, 8 } },
  },
}

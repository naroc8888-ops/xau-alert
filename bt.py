import sys, bisect
sys.path.insert(0, ".")
import xau_alert as m
from datetime import datetime, timezone
U = "https://query1.finance.yahoo.com/v8/finance/chart/GC=F?interval={i}&range=60d"
def load(i, step):
    d = m.get_json(U.format(i=i))["chart"]["result"][0]; q = d["indicators"]["quote"][0]
    return [(t, o, h, l, c) for t, o, h, l, c in zip(d["timestamp"], q["open"], q["high"], q["low"], q["close"]) if None not in (o, h, l, c) and t % step == 0][:-1]
R = load("5m", 300); H = load("60m", 3600)
print("5m candles", len(R), "days", round((R[-1][0]-R[0][0])/86400, 1))
SPREAD = 0.30  # $0.30 = 3 pips, paid once per trade
C = [r[4] for r in R]; f9 = m.ema(C, 9); s21 = m.ema(C, 21); e50 = m.ema(C, 50); rs = m.rsi(C)
HC = [r[4] for r in H]; H50 = m.ema(HC, 50); Ht = [h[0] for h in H]
trs = [R[0][2]-R[0][3]] + [max(R[i][2]-R[i][3], abs(R[i][2]-R[i-1][4]), abs(R[i][3]-R[i-1][4])) for i in range(1, len(R))]
A = m.ema(trs, 14)
def htrend(t):
    j = bisect.bisect_right(Ht, t - 3600) - 1
    return 0 if j < 50 else (1 if HC[j] > H50[j] else -1)
def base(i):  # current live rule: cross at i-1, confirm at i
    if i < 61: return 0
    up = f9[i-2] <= s21[i-2] and f9[i-1] > s21[i-1] and C[i-1] > e50[i-1] and rs[i-1] > 50
    dn = f9[i-2] >= s21[i-2] and f9[i-1] < s21[i-1] and C[i-1] < e50[i-1] and rs[i-1] < 50
    if up and C[i] > C[i-1]: return 1
    if dn and C[i] < C[i-1]: return -1
    return 0
def sim(i, d, sl_d, tps, be=False):
    e = C[i] + d*SPREAD/2  # pay half spread on entry, half on exit -> approximated here once
    sl = e - d*sl_d; tp = [e + d*x for x in tps]; hits = 0; n = len(tps)
    for j in range(i+1, min(i+800, len(R))):
        h, l = R[j][2], R[j][3]
        if (l <= sl if d > 0 else h >= sl):
            stop_p = (sl - e)*d
            parts = [tps[k] for k in range(hits)] + [stop_p]*(n-hits)
            return (sum(parts)/n - SPREAD/2)*10, j
        while hits < n and (h >= tp[hits] if d > 0 else l <= tp[hits]):
            hits += 1
            if be and hits == 1: sl = e
        if hits == n: return (sum(tps)/n - SPREAD/2)*10, j
    return None, len(R)
def run(name, sl=lambda i: 15, tps=lambda i: (5, 7, 10), filt=lambda i, d: True, be=False, cooldown=0, maxday=99):
    trades = []; i = 61; pause_until = 0; day = None; nday = 0
    while i < len(R)-1:
        d = base(i)
        dt = datetime.fromtimestamp(R[i][0], timezone.utc)
        if dt.date() != day: day, nday = dt.date(), 0
        if d and i >= pause_until and nday < maxday and filt(i, d):
            p, j = sim(i, d, sl(i), tps(i), be)
            if p is not None:
                trades.append(p); nday += 1
                if p < 0 and cooldown: pause_until = j + cooldown
            i = j + 1
        else: i += 1
    n = len(trades); w = sum(1 for p in trades if p > 0); net = sum(trades)
    eq = peak = dd = 0; streak = worst = 0
    for p in trades:
        eq += p; peak = max(peak, eq); dd = max(dd, peak - eq)
        streak = streak + 1 if p < 0 else 0; worst = max(worst, streak)
    gw = sum(p for p in trades if p > 0); gl = -sum(p for p in trades if p < 0)
    pf = gw/gl if gl else 99
    print(f"{name:44} n {n:3} win {w/n*100 if n else 0:3.0f}%  net {net:+6.0f}  maxDD {dd:5.0f}  worstStreak {worst}  PF {pf:4.2f}  biggestLoss {min(trades) if trades else 0:+5.0f}")
# Asia/quiet hours UTC 21-01 often illiquid; London+NY 07-20 UTC
active = lambda i: 7 <= datetime.fromtimestamp(R[i][0], timezone.utc).hour < 20
h1 = lambda i, d: htrend(R[i][0]) == d
run("1 CURRENT: SL15 TP5/7/10")
run("2 SL10 TP5/7/10", sl=lambda i: 10)
run("3 SL8 TP5/7/10", sl=lambda i: 8)
run("4 ATR stop (2xATR, 6..15)", sl=lambda i: max(6, min(15, 2*A[i])))
run("5 current + break-even after TP1", be=True)
run("6 current + 1h trend", filt=h1)
run("7 current + London/NY hours", filt=lambda i, d: active(i))
run("8 current + 1h pause after a loss", cooldown=12)
run("9 SL10 + 1h trend", sl=lambda i: 10, filt=h1)
run("10 SL10 + 1h trend + hours", sl=lambda i: 10, filt=lambda i, d: h1(i, d) and active(i))
run("11 SL10 + 1h + hours + pause", sl=lambda i: 10, filt=lambda i, d: h1(i, d) and active(i), cooldown=12)
run("12 ATR + 1h + hours", sl=lambda i: max(6, min(15, 2*A[i])), filt=lambda i, d: h1(i, d) and active(i))
run("13 SL10 + 1h + hours + BE", sl=lambda i: 10, filt=lambda i, d: h1(i, d) and active(i), be=True)
run("14 SL12 + 1h + hours", sl=lambda i: 12, filt=lambda i, d: h1(i, d) and active(i))
run("15 current + 1h + hours", filt=lambda i, d: h1(i, d) and active(i))
run("16 SL10 + 1h + max 3/day", sl=lambda i: 10, filt=h1, maxday=3)

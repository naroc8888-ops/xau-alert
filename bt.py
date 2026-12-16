import sys, json, urllib.request
sys.path.insert(0, ".")
import xau_alert as m
U = "https://query1.finance.yahoo.com/v8/finance/chart/GC=F?interval={i}&range=60d"
def load(i, step):
    d = m.get_json(U.format(i=i))["chart"]["result"][0]; q = d["indicators"]["quote"][0]
    rows = [(t, o, h, l, c) for t, o, h, l, c in zip(d["timestamp"], q["open"], q["high"], q["low"], q["close"]) if None not in (o, h, l, c) and t % step == 0]
    return rows[:-1]
R = load("5m", 300); H = load("60m", 3600)
print("5m candles", len(R), "days", round((R[-1][0]-R[0][0])/86400, 1))
C = [r[4] for r in R]; f9 = m.ema(C, 9); s21 = m.ema(C, 21); e50 = m.ema(C, 50); rs = m.rsi(C)
HC = [r[4] for r in H]; H50 = m.ema(HC, 50)
def htrend(t):  # last closed 1h candle before t
    j = None
    for k in range(len(H)):
        if H[k][0] + 3600 <= t: j = k
        else: break
    return None if j is None or j < 50 else (1 if HC[j] > H50[j] else -1)
import bisect
Ht = [h[0] for h in H]
def htrend_fast(t):
    j = bisect.bisect_right(Ht, t - 3600) - 1
    return None if j < 50 else (1 if HC[j] > H50[j] else -1)
trs = [R[0][2]-R[0][3]] + [max(R[i][2]-R[i][3], abs(R[i][2]-R[i-1][4]), abs(R[i][3]-R[i-1][4])) for i in range(1, len(R))]
atr = m.ema(trs, 14)
def cross(i):
    if f9[i-1] <= s21[i-1] and f9[i] > s21[i] and C[i] > e50[i] and rs[i] > 50: return 1
    if f9[i-1] >= s21[i-1] and f9[i] < s21[i] and C[i] < e50[i] and rs[i] < 50: return -1
    return 0
def sim(i, d, entry, sl_d=15, tps=(5, 7, 10)):
    sl = entry - d*sl_d; tp = [entry + d*x for x in tps]; hits = 0
    for j in range(i+1, min(i+600, len(R))):
        h, l = R[j][2], R[j][3]
        if (l <= sl if d > 0 else h >= sl):
            parts = [tps[k] for k in range(hits)] + [-sl_d]*(3-hits); return sum(parts)/3*10, hits, j
        while hits < 3 and (h >= tp[hits] if d > 0 else l <= tp[hits]): hits += 1
        if hits == 3: return sum(tps)/3*10, 3, j
    return None, hits, len(R)
def run(name, signal_fn):
    trades = []; i = 60
    while i < len(R)-1:
        s = signal_fn(i)
        if s:
            d, ei, entry = s
            p, hits, j = sim(ei, d, entry)
            if p is not None: trades.append((p, hits))
            i = max(j, ei) + 1
        else: i += 1
    n = len(trades); w = sum(1 for p, _ in trades if p > 0); net = sum(p for p, _ in trades)
    tp = [sum(1 for _, h in trades if h >= k) for k in (1, 2, 3)]
    print(f"{name:42} trades {n:3}  win {w/n*100 if n else 0:4.0f}%  TP1 {tp[0]/n*100 if n else 0:3.0f}% TP2 {tp[1]/n*100 if n else 0:3.0f}% TP3 {tp[2]/n*100 if n else 0:3.0f}%  net {net:+7.0f} pips  avg {net/n if n else 0:+5.1f}")
# A current: enter at next candle open
run("A current (cross, enter next open)", lambda i: (cross(i), i+1, R[i+1][1]) if cross(i) else None)
# B confirm: next candle closes beyond cross close, enter at its close
def B(i):
    d = cross(i)
    if d and i+2 < len(R) and d*(C[i+1]-C[i]) > 0: return d, i+1, C[i+1]
    return None
run("B cross + confirm candle", B)
# C 1h trend agrees
def Cf(i):
    d = cross(i)
    if d and htrend_fast(R[i][0]) == d: return d, i+1, R[i+1][1]
    return None
run("C cross + 1h trend", Cf)
# D pullback to EMA21 within 6 candles, then close back in direction
def D(i):
    d = cross(i)
    if not d: return None
    for k in range(i+1, min(i+7, len(R)-1)):
        if d*(f9[k]-s21[k]) <= 0: return None
        touched = R[k][3] <= s21[k] if d > 0 else R[k][2] >= s21[k]
        if touched and d*(C[k]-s21[k]) > 0: return d, k, C[k]
    return None
run("D pullback to EMA21", D)
def E(i):
    s = B(i)
    return s if s and htrend_fast(R[i][0]) == s[0] else None
run("E confirm + 1h trend", E)
def F(i):
    s = D(i)
    return s if s and htrend_fast(R[i][0]) == s[0] else None
run("F pullback + 1h trend", F)
def G(i):
    d = cross(i)
    if not d: return None
    body = abs(R[i][4]-R[i][1]); rng = R[i][2]-R[i][3] or 1e-9
    strong = d*(R[i][4]-R[i][1]) > 0 and body/rng > 0.5
    not_far = abs(C[i]-s21[i]) < atr[i]
    if strong and not_far and htrend_fast(R[i][0]) == d: return d, i+1, R[i+1][1]
    return None
run("G strong cross candle + not stretched + 1h", G)
def Hh(i):
    s = F(i)
    if not s: return None
    d, k, e = s
    return s if (45 <= rs[k] <= 70 if d > 0 else 30 <= rs[k] <= 55) else None
run("H pullback + 1h + RSI not stretched", Hh)

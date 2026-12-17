import sys, numpy as np, pandas as pd, itertools, random

def load(path):
    df = pd.read_csv(path, sep='\t')
    df.columns = [c.strip('<>').lower() for c in df.columns]
    df['time'] = pd.to_datetime(df['date'] + ' ' + df['time'], format='%Y.%m.%d %H:%M:%S')
    df = df.set_index('time')[['open', 'high', 'low', 'close', 'spread']]
    df['spread'] = df['spread'] * 0.001
    return df

def resample(m1, tf):
    if tf == 1:
        return m1.copy()
    r = m1.resample(f'{tf}min', label='left', closed='left').agg(
        {'open': 'first', 'high': 'max', 'low': 'min', 'close': 'last', 'spread': 'mean'}).dropna()
    return r

def ema(x, n): return pd.Series(x).ewm(span=n, adjust=False).mean().values
def rsi(c, n):
    d = np.diff(c, prepend=c[0]); g = np.maximum(d, 0); l = np.maximum(-d, 0)
    ag = pd.Series(g).ewm(alpha=1/n, adjust=False).mean().values
    al = pd.Series(l).ewm(alpha=1/n, adjust=False).mean().values
    return 100 - 100 / (1 + ag / np.maximum(al, 1e-9))
def atr(h, l, c, n=14):
    pc = np.roll(c, 1); pc[0] = c[0]
    tr = np.maximum(h - l, np.maximum(abs(h - pc), abs(l - pc)))
    return pd.Series(tr).rolling(n, min_periods=1).mean().values

class Engine:
    def __init__(self, m1):
        self.m1 = m1
        self.T = m1.index.values; self.O = m1.open.values; self.H = m1.high.values
        self.L = m1.low.values; self.C = m1.close.values; self.S = m1.spread.values
        self.gap = np.zeros(len(m1), bool)
        dt = np.diff(self.T).astype('timedelta64[s]').astype(int)
        self.gap[1:] = dt > 6 * 3600
        self.pos = {t: i for i, t in enumerate(self.T)}

    def walk(self, i, d, sl, tp, tmax):
        O, H, L, C, S = self.O, self.H, self.L, self.C, self.S
        entry = O[i] + S[i] if d > 0 else O[i]
        n = len(O)
        for j in range(i, n):
            if j > i and self.gap[j]:
                px = O[j] if d > 0 else O[j] + S[j]
                return j, (px - entry) * d
            path = (O[j], L[j], H[j], C[j]) if C[j] >= O[j] else (O[j], H[j], L[j], C[j])
            for p in (path[1:] if j == i else path):
                px = p if d > 0 else p + S[j]
                m = (px - entry) * d
                if m <= -sl: return j, -sl
                if m >= tp: return j, tp
            if tmax and j - i + 1 >= tmax:
                px = C[j] if d > 0 else C[j] + S[j]
                return j, (px - entry) * d
        return n - 1, (C[-1] - entry) * d

    def run(self, tfdf, sig, slm, tpm, tmax_tf, tf, hours=None, rand=None):
        """sig: array of -1/0/1 per tf bar, decided at bar close -> enter at next tf bar open."""
        a = atr(tfdf.high.values, tfdf.low.values, tfdf.close.values)
        idx = tfdf.index
        res = []; busy_until = -1
        hrs = idx.hour
        for k in np.nonzero(sig)[0]:
            if k + 1 >= len(idx): break
            t = idx[k + 1]
            i = self.pos.get(t.to_datetime64())
            if i is None or i <= busy_until: continue
            if hours and not (hours[0] <= hrs[k + 1] < hours[1]): continue
            if t.dayofweek == 4 and t.hour >= 20: continue
            if self.S[i] > 0.6: continue
            d = int(sig[k])
            if rand is not None: d = rand.choice((-1, 1))
            sl, tp = slm * a[k], tpm * a[k]
            j, p = self.walk(i, d, sl, tp, tmax_tf * tf)
            res.append((t, p, sl))
            busy_until = j
        return res

def stats(res):
    if not res: return dict(n=0, win=0, pnl=0, pf=0)
    p = np.array([r[1] for r in res])
    gw, gl = p[p > 0].sum(), -p[p < 0].sum()
    return dict(n=len(p), win=(p > 0).mean() * 100, pnl=p.sum(), pf=gw / gl if gl else 9.9)

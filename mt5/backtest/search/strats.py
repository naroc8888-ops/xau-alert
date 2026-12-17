import numpy as np, pandas as pd
from engine import ema, rsi, atr

def S_cross(df, f=9, s=21):
    c = df.close.values; F, Sl, T = ema(c, f), ema(c, s), ema(c, 50); r = rsi(c, 14)
    up = (np.roll(F, 1) <= np.roll(Sl, 1)) & (F > Sl) & (c > T) & (r > 50)
    dn = (np.roll(F, 1) >= np.roll(Sl, 1)) & (F < Sl) & (c < T) & (r < 50)
    return up.astype(int) - dn.astype(int)

def S_pullback(df):
    c, h, l, o = df.close.values, df.high.values, df.low.values, df.open.values
    e20, e50 = ema(c, 20), ema(c, 50)
    up = (e20 > e50) & (e50 > np.roll(e50, 5)) & (l <= e20) & (c > e20) & (c > o)
    dn = (e20 < e50) & (e50 < np.roll(e50, 5)) & (h >= e20) & (c < e20) & (c < o)
    return up.astype(int) - dn.astype(int)

def S_donchian(df, n=20, trend=True):
    c, h, l = df.close.values, df.high.values, df.low.values
    hh = pd.Series(h).shift(1).rolling(n).max().values; ll = pd.Series(l).shift(1).rolling(n).min().values
    e = ema(c, 200)
    up = (c > hh) & ((c > e) if trend else True); dn = (c < ll) & ((c < e) if trend else True)
    return up.astype(int) - dn.astype(int)

def S_bbfade(df, n=20, k=2.0, trend=False):
    c = df.close.values; m = pd.Series(c).rolling(n).mean().values; sd = pd.Series(c).rolling(n).std().values
    e = ema(c, 200)
    up = (c < m - k * sd) & ((c > e) if trend else True); dn = (c > m + k * sd) & ((c < e) if trend else True)
    return up.astype(int) - dn.astype(int)

def S_rsi2(df, lo=10, trend=True):
    c = df.close.values; r = rsi(c, 2); e = ema(c, 200)
    up = (r < lo) & ((c > e) if trend else True); dn = (r > 100 - lo) & ((c < e) if trend else True)
    return up.astype(int) - dn.astype(int)

def S_asian(df, fade=False, end_h=12):
    idx = df.index; c = df.close.values
    out = np.zeros(len(df), int)
    day = idx.normalize(); hr = idx.hour
    g = pd.DataFrame({'h': df.high.values, 'l': df.low.values, 'd': day, 'hr': hr})
    rng = g[g.hr < 7].groupby('d').agg(hi=('h', 'max'), lo=('l', 'min'))
    done = set()
    for k in range(len(df)):
        if not (7 <= hr[k] < end_h): continue
        d = day[k]
        if d in done or d not in rng.index: continue
        hi, lo = rng.loc[d, 'hi'], rng.loc[d, 'lo']
        if c[k] > hi: out[k] = -1 if fade else 1; done.add(d)
        elif c[k] < lo: out[k] = 1 if fade else -1; done.add(d)
    return out

def S_nyopen(df, fade=False, tf=5):
    idx = df.index; o, c = df.open.values, df.close.values
    out = np.zeros(len(df), int)
    # decide on the bar ending at 13:45 GMT (move since 13:30)
    t = idx.hour * 60 + idx.minute
    starts = {}
    for k in range(len(df)):
        if t[k] == 13 * 60 + 30: starts[idx[k].normalize()] = o[k]
        if t[k] + tf == 13 * 60 + 45 and idx[k].normalize() in starts:
            mv = c[k] - starts[idx[k].normalize()]
            if mv != 0: out[k] = (1 if mv > 0 else -1) * (-1 if fade else 1)
    return out

def S_bigbar(df, k=2.0, fade=False):
    o, c, h, l = df.open.values, df.close.values, df.high.values, df.low.values
    a = atr(h, l, c)
    big = abs(c - o) > k * np.roll(a, 1)
    d = np.sign(c - o).astype(int) * big
    return -d if fade else d

STRATS = {
    'EMA9/21 cross trend': lambda df: S_cross(df),
    'EMA20 pullback': S_pullback,
    'Donchian20 breakout+EMA200': lambda df: S_donchian(df, 20, True),
    'Donchian55 breakout': lambda df: S_donchian(df, 55, False),
    'Bollinger fade': lambda df: S_bbfade(df, 20, 2.0, False),
    'Bollinger fade with EMA200 trend': lambda df: S_bbfade(df, 20, 2.0, True),
    'RSI2 dip-buy in trend': lambda df: S_rsi2(df, 10, True),
    'RSI2 fade no trend': lambda df: S_rsi2(df, 5, False),
    'Asian range breakout': lambda df: S_asian(df, False),
    'Asian range fade': lambda df: S_asian(df, True),
    'Big candle follow': lambda df: S_bigbar(df, 2.0, False),
    'Big candle fade': lambda df: S_bigbar(df, 2.0, True),
}

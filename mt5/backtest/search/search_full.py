import sys, random, itertools, numpy as np, pandas as pd
import os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from engine import *
from strats import STRATS, S_nyopen
m1 = load(sys.argv[1]); E = Engine(m1)
cut = pd.Timestamp('2026-07-01')
EXITS = [(1, 0.5), (1, 1), (1, 2), (2, 0.5), (2, 1), (1.5, 1.5), (3, 1), (3, 0.5)]
TMAX = [0, 20]
HOURS = [None, (7, 20)]
rows = []
for tf in (1, 5, 15):
    df = resample(m1, tf)
    sigs = {n: f(df) for n, f in STRATS.items()}
    sigs['NY open follow'] = S_nyopen(df, False, tf) if tf <= 15 else None
    sigs['NY open fade'] = S_nyopen(df, True, tf) if tf <= 15 else None
    for name, sig in sigs.items():
        if sig is None or not np.any(sig): continue
        sig = np.nan_to_num(sig).astype(int); sig[:200] = 0
        for (slm, tpm), tm, hrs in itertools.product(EXITS, TMAX, HOURS):
            for ctrl in (False, True):
                res = E.run(df, sig, slm, tpm, tm, tf, hrs, random.Random(7) if ctrl else None)
                a = stats([r for r in res if r[0] < cut]); b = stats([r for r in res if r[0] >= cut])
                months = pd.Series([r[1] for r in res], index=[r[0].strftime('%m') for r in res]).groupby(level=0).sum() if res else pd.Series()
                rows.append(dict(tf=tf, strat=name, sl=slm, tp=tpm, tmax=tm, hours=bool(hrs), ctrl=ctrl,
                                 is_n=a['n'], is_win=a['win'], is_pnl=a['pnl'], is_pf=a['pf'],
                                 oos_n=b['n'], oos_win=b['win'], oos_pnl=b['pnl'], oos_pf=b['pf'],
                                 pos_months=int((months > 0).sum()), n_months=len(months)))
    print('done tf', tf, len(rows), flush=True)
pd.DataFrame(rows).to_csv('results_full.csv', index=False)

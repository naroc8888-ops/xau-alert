import sys, numpy as np, pandas as pd, os
import os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from engine import *
exec(open(os.path.join(os.path.dirname(os.path.abspath(__file__)),'ny.py')).read().split("tf=5; df=resample")[0].split("cut=pd.Timestamp('2026-11-01')")[1])
m1=load(sys.argv[1]); E=Engine(m1)
tf=5; df=resample(m1,tf)
def run(start,win,sl,tp,period=None):
    s=sig_at(df,start,win,tf)
    res=E.run(df,s,sl,tp,0,tf)
    return res
def summ(res,lo,hi):
    r=[x for x in res if lo<=x[0]<hi]; a=stats(r); return a
res=run(13*60+30,15,3,0.5)
print("Candidate 13:30 GMT 15m, SL3 TP0.5 ATR(M5)")
m=pd.Series([r[1] for r in res],index=[r[0].strftime('%Y-%m') for r in res])
g=m.groupby(level=0).agg(['count',lambda x:(x>0).mean()*100,'sum'])
g.columns=['trades','win%','pnl$']; print(g.round(1))
for lo,hi,name in [('2026-01-01','2026-09-07','Jan-Aug (new, untested)'),('2026-09-07','2026-12-31','Sep-Dec (where it was found)')]:
    a=summ(res,pd.Timestamp(lo),pd.Timestamp(hi)); print(name,{k:round(v,2) for k,v in a.items()})
print("\nOther exits/times on Jan-Aug:")
for start in [13*60,13*60+15,13*60+30,13*60+45,14*60,14*60+30]:
    for sl,tp in ((3,0.5),(2,1),(1.5,1.5)):
        a=summ(run(start,15,sl,tp),pd.Timestamp('2026-01-01'),pd.Timestamp('2026-09-07'))
        print(f"{start//60:02d}:{start%60:02d} SL{sl}/TP{tp}: n{a['n']} win {a['win']:.0f}% pnl {a['pnl']:+.0f} PF {a['pf']:.2f}")

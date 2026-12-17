import sys, numpy as np, pandas as pd
import os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from engine import *
from strats import S_bigbar, S_bbfade
m1=load(sys.argv[1]); E=Engine(m1)
def show(name,res):
    a=stats(res); q=pd.Series([r[1] for r in res],index=[f"Q{(r[0].month-1)//3+1}" for r in res]).groupby(level=0).sum()
    mo=pd.Series([r[1] for r in res],index=[r[0].month for r in res]).groupby(level=0).sum()
    print(f"{name:48s} n{a['n']:4d} win {a['win']:4.1f}% pnl {a['pnl']:+7.0f} PF {a['pf']:.2f} | "+" ".join(f"{k}:{v:+.0f}" for k,v in q.items())+f" | +months {(mo>0).sum()}/12")
for tf in (15,30,10):
    df=resample(m1,tf)
    print(f"--- {tf}m Big candle fade, hours 07-20, SL3/TP0.5")
    for k in (1.5,2.0,2.5,3.0):
        s=S_bigbar(df,k,True); s[:200]=0
        show(f"body>{k}xATR",E.run(df,s,3,0.5,20,tf,(7,20)))
    s=S_bigbar(df,2.0,True); s[:200]=0
    for sl,tp in ((2,0.5),(3,0.75),(4,0.5),(3,1),(2.5,0.5)):
        show(f"body>2xATR SL{sl}/TP{tp}",E.run(df,s,sl,tp,20,tf,(7,20)))
    show("body>2xATR SL3/TP0.5 all hours",E.run(df,s,3,0.5,20,tf,None))
    print(f"--- {tf}m Bollinger fade with EMA200 trend, hours 07-20")
    for n,k in ((20,2.0),(20,2.5),(30,2.0),(14,2.0)):
        s=S_bbfade(df,n,k,True); s[:200]=0
        for sl,tp in ((1.5,1.5),(3,0.5),(2,1)):
            show(f"BB({n},{k}) SL{sl}/TP{tp}",E.run(df,s,sl,tp,0,tf,(7,20)))

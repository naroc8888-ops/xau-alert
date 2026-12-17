import sys, numpy as np, pandas as pd
import os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from engine import *
m1=load(sys.argv[1]); E=Engine(m1)
cut=pd.Timestamp('2026-11-01')
def sig_at(df, start_min, win, tf, dst=False):
    idx=df.index; o,c=df.open.values,df.close.values
    t=idx.hour*60+idx.minute; out=np.zeros(len(df),int); st={}
    for k in range(len(df)):
        s=start_min + (60 if dst and idx[k]>=pd.Timestamp('2026-11-02') else 0)
        d=idx[k].normalize()
        if t[k]==s: st[d]=o[k]
        if t[k]+tf==s+win and d in st:
            mv=c[k]-st[d]
            if mv: out[k]=1 if mv>0 else -1
    return out
tf=5; df=resample(m1,tf)
print("start(GMT) win | SL3/TP0.5: n win% pnl PF (IS pnl / OOS pnl) | SL1.5/TP1.5: ...")
for dst in ():
  for start in [12*60,12*60+30,13*60,13*60+15,13*60+30,13*60+45,14*60,14*60+30,15*60,8*60,7*60]:
    for win in (15,30):
        s=sig_at(df,start,win,tf,dst)
        out=[]
        for sl,tp in ((3,0.5),(1.5,1.5)):
            res=E.run(df,s,sl,tp,0,tf)
            a=stats(res); i=sum(r[1] for r in res if r[0]<cut); o=sum(r[1] for r in res if r[0]>=cut)
            out.append(f"n{a['n']} {a['win']:.0f}% {a['pnl']:+.0f} PF{a['pf']:.2f} ({i:+.0f}/{o:+.0f})")
        print(f"{'NY-time' if dst else 'GMT'} {start//60:02d}:{start%60:02d} {win}m | "+" | ".join(out))

print('---detail')
s=sig_at(df,13*60+30,15,tf)
res=E.run(df,s,3,0.5,0,tf)
sl=np.array([r[2] for r in res]); p=np.array([r[1] for r in res])
print('avg SL $',sl.mean().round(2),'avg TP $',(sl/6).mean().round(2),'wins',(p>0).sum(),'losses',(p<0).sum(),'avg loss',p[p<0].mean().round(2),'avg win',p[p>0].mean().round(2))
m=pd.Series(p,index=[r[0].strftime('%Y-%m') for r in res]).groupby(level=0).agg(['count','sum'])
print(m.round(1))

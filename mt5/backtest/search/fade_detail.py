import sys, numpy as np, pandas as pd
import os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from engine import *
from strats import S_bigbar
m1=load(sys.argv[1]); E=Engine(m1)
df=resample(m1,15); s=S_bigbar(df,2.0,True); s[:200]=0
res=E.run(df,s,3,0.5,20,15,(7,20))
p=np.array([r[1] for r in res]); sl=np.array([r[2] for r in res])
eq=np.cumsum(p); dd=(np.maximum.accumulate(eq)-eq).max()
print('n',len(p),'avg SL $',sl.mean().round(2),'avg TP $',(sl/6).mean().round(2),'avg win',p[p>0].mean().round(2),'avg loss',p[p<0].mean().round(2),'maxDD $',dd.round(1),'worst trade',p.min().round(1))
# losses by type
print('full SL hits',(p<=-sl+1e-9).sum(),'time-stop exits',((p>-sl+1e-9)&(p<sl/6-1e-9)).sum())
mo=pd.Series(p,index=[r[0].strftime('%m') for r in res]).groupby(level=0).agg(['count','sum']); print(mo.round(0).T)

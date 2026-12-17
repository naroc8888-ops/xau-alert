import sys, csv, math
from datetime import datetime
from collections import defaultdict

rows=[]
with open(sys.argv[1]) as f:
    r=csv.reader(f, delimiter='\t'); next(r)
    for x in r:
        t=datetime.strptime(x[0]+' '+x[1].strip(),'%Y.%m.%d %H:%M:%S')
        rows.append((t,float(x[2]),float(x[3]),float(x[4]),float(x[5]),int(x[8])*0.001))
N=len(rows)
T=[r[0] for r in rows]; O=[r[1] for r in rows]; H=[r[2] for r in rows]; L=[r[3] for r in rows]; C=[r[4] for r in rows]; S=[r[5] for r in rows]
EXTRA=float(sys.argv[2]) if len(sys.argv)>2 else 0.0
def ema(v,n):
    k=2/(n+1); o=[]
    for x in v: o.append(x if not o else x*k+o[-1]*(1-k))
    return o
E9,E21,E50,E200=ema(C,9),ema(C,21),ema(C,50),ema(C,200)
def rsi(c,n):
    o=[50.0]*len(c); g=l=0.0
    for i in range(1,len(c)):
        ch=c[i]-c[i-1]; gg,ll=max(ch,0),max(-ch,0)
        if i<=n: g+=gg/n; l+=ll/n
        else: g=(g*(n-1)+gg)/n; l=(l*(n-1)+ll)/n
        if i>=n: o[i]=100 if l==0 else 100-100/(1+g/l)
    return o
R7=rsi(C,7)
TR=[H[0]-L[0]]+[max(H[i]-L[i],abs(H[i]-C[i-1]),abs(L[i]-C[i-1])) for i in range(1,N)]
ATR=[0]*N
for i in range(N):
    ATR[i]=sum(TR[max(0,i-13):i+1])/len(TR[max(0,i-13):i+1])  # MT5 iATR = SMA of TR
# ADX (MT5 style, EMA smoothing)
pdm=[0]+[max(H[i]-H[i-1],0) if H[i]-H[i-1]>L[i-1]-L[i] else 0 for i in range(1,N)]
mdm=[0]+[max(L[i-1]-L[i],0) if L[i-1]-L[i]>H[i]-H[i-1] else 0 for i in range(1,N)]
pdi=[100*a/b if b else 0 for a,b in zip(ema([p/t if t else 0 for p,t in zip(pdm,TR)],14),[1]*N)]
mdi=[100*a for a in ema([m/t if t else 0 for m,t in zip(mdm,TR)],14)]
DX=[100*abs(a-b)/(a+b) if a+b else 0 for a,b in zip(pdi,mdi)]
ADX=ema(DX,14)

def walk(i, d, entry, tp, sl, spread_fn):
    """Walk from bar i (entry at open of bar i). Returns (exit_bar, pips result, outcome)."""
    for j in range(i, N):
        if j>i and (T[j]-T[j-1]).total_seconds()>3600*6:  # weekend gap: exit at open
            sp=spread_fn(j); px=O[j] if d>0 else O[j]+sp
            return j,(px-entry)*d,'gap'
        sp=spread_fn(j)
        bull=C[j]>=O[j]
        path=[O[j],L[j],H[j],C[j]] if bull else [O[j],H[j],L[j],C[j]]
        if j==i: path=path[1:]
        for p in path:
            px=p if d>0 else p+sp   # exit price: bid for buy, ask for sell
            if (px-entry)*d>=tp: return j,tp,'tp'
            if (px-entry)*d<=-sl: return j,-sl,'sl'
    return N-1,(C[-1]-entry)*d,'end'

sp=lambda j:S[j]+EXTRA
def always(tp_p, sl_p=20, mode='trend'):
    tp,sl=tp_p*0.1,sl_p*0.1
    i=201; res=[]
    while i<N-1:
        if T[i].weekday()==4 and T[i].hour>=20: i+=1; continue
        if S[i]+EXTRA>0.40: i+=1; continue
        if mode=='trend': d=1 if C[i-1]>E21[i-1] else -1
        elif mode=='candle': d=1 if C[i-1]>=O[i-1] else -1
        elif mode=='buy': d=1
        else: d=-1
        entry=O[i]+sp(i) if d>0 else O[i]
        j,p,o=walk(i,d,entry,tp,sl,sp)
        res.append((T[i],p/0.1,o))
        i=j+1
    return res

def summary(name,res):
    n=len(res); w=sum(1 for r in res if r[1]>0); pips=sum(r[1] for r in res)
    days=len(set(r[0].date() for r in res))
    gross_w=sum(r[1] for r in res if r[1]>0); gross_l=-sum(r[1] for r in res if r[1]<0)
    pf=gross_w/gross_l if gross_l else float('inf')
    # max drawdown in pips
    eq=peak=dd=0
    for r in res:
        eq+=r[1]; peak=max(peak,eq); dd=max(dd,peak-eq)
    mon=defaultdict(float)
    for r in res: mon[r[0].strftime('%Y-%m')]+=r[1]
    print(f"{name:34s} trades {n:6d} ({n/days:5.1f}/day)  wins {w}/{n} ({100*w/n:4.1f}%)  net {pips:+9.0f} pips  PF {pf:4.2f}  maxDD {dd:6.0f} pips  months " + ' '.join(f"{k[5:]}:{v:+.0f}" for k,v in sorted(mon.items())))

def setup():
    res=[]; i=201; streak=0; pause=None; last_close=-99; day=None; nday=0
    while i<N-1:
        k=i-1  # last closed bar
        t=T[i]
        if t.date()!=day: day=t.date(); nday=0
        ok = 7<=t.hour<20 and not (t.weekday()==4 and t.hour>=19) and (pause is None or t>=pause) and i-last_close>=3 and nday<15
        if not ok: i+=1; continue
        near=0.3*ATR[k]; rng=H[k]-L[k]; body=rng>0 and abs(C[k]-O[k])>=rng*0.5
        tr=ADX[k]>=22
        d=0
        if E9[k]>E21[k]>E50[k] and C[k]>E200[k-1] and L[k]<=E21[k]+near and C[k]>O[k] and C[k]>E9[k] and 50<R7[k]<75 and tr and body and E50[k]>E50[k-5]: d=1
        elif E9[k]<E21[k]<E50[k] and C[k]<E200[k-1] and H[k]>=E21[k]-near and C[k]<O[k] and C[k]<E9[k] and 25<R7[k]<50 and tr and body and E50[k]<E50[k-5]: d=-1
        if not d: i+=1; continue
        stop=max(1.5,ATR[k]*1.5)
        if stop>5 or sp(i)>0.40 or sp(i)>stop*0.25: i+=1; continue
        entry=O[i]+sp(i) if d>0 else O[i]
        # two halves: half 1 exits at TP1 (0.7R) or SL or time stop; half 2 at TP2 (2R), SL->BE after TP1
        tp1,tp2=0.7*stop,2*stop
        result=0; tp1hit=False; sl_cur=-stop; exit_bar=None
        for j in range(i,N):
            if (T[j]-T[j-1]).total_seconds()>3600*6: 
                px=O[j] if d>0 else O[j]+sp(j); result+= (px-entry)*d*(1 if not tp1hit else 0.5); exit_bar=j; break
            s_=sp(j); bull=C[j]>=O[j]
            path=[O[j],L[j],H[j],C[j]] if bull else [O[j],H[j],L[j],C[j]]
            if j==i: path=path[1:]
            done=False
            for p in path:
                px=p if d>0 else p+s_
                m=(px-entry)*d
                if m<=sl_cur:
                    result+= sl_cur*(1 if not tp1hit else 0.5); done=True; break
                if not tp1hit and m>=tp1:
                    tp1hit=True; result+=0.5*tp1; sl_cur=min(s_,0.2*stop)
                if tp1hit and m>=tp2:
                    result+=0.5*tp2; done=True; break
            if done: exit_bar=j; break
            if not tp1hit and (T[j]-T[i]).total_seconds()>=30*60:
                result+=(C[j]-entry)*d if d>0 else (C[j]+s_-entry)*d; exit_bar=j; break
        res.append((T[i],result/0.1,'x'))
        nday+=1; last_close=exit_bar+1
        if result<0:
            streak+=1
            if streak>=3: pause=T[exit_bar]+__import__('datetime').timedelta(minutes=60); streak=0
        else: streak=0
        i=exit_bar+1
    return res

print(f"Bars {N}, {T[0]} to {T[-1]}, spread median ${sorted(S)[N//2]:.3f}, extra spread ${EXTRA}")
for mode in ['trend','candle','buy','sell']:
    for tp in [1,2,3,4,5]:
        summary(f"Always {mode} TP{tp} SL20",always(tp,20,mode))
summary("Setup mode (v1.20 defaults)",setup())

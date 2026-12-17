import sys; sys.argv=['x',sys.argv[1]]
import os; exec(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'lib.py')).read())
import itertools
def split(res):
    a=[r for r in res if r[0].month in (9,10)]; b=[r for r in res if r[0].month in (11,12)]
    f=lambda x:(len(x),sum(1 for r in x if r[1]>0)/max(1,len(x))*100,sum(r[1] for r in x))
    return f(a),f(b)
out=[]
for tp1r,tp2r,adx,tmax,(h0,h1),atrm in itertools.product([0.5,0.7,1.0],[1.0,1.5,2.0,3.0],[0,22,30],[0,30],[(7,20),(12,17)],[1.0,1.5,2.5]):
    if tp2r<tp1r: continue
    res=setup(tp1r,tp2r,adx,tmax,h0,h1,atrm,maxstop=8)
    a,b=split(res)
    out.append((a[2],b[2],a,b,(tp1r,tp2r,adx,tmax,h0,h1,atrm)))
out.sort(key=lambda x:-x[0])
for o in out[:15]:
    print(f"IS Sep-Oct n{o[2][0]} win{o[2][1]:.0f}% {o[0]:+.0f}p | OOS Nov-Dec n{o[3][0]} win{o[3][1]:.0f}% {o[1]:+.0f}p | {o[4]}")
print('positive both:',sum(1 for o in out if o[0]>0 and o[1]>0),'of',len(out))

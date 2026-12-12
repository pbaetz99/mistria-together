#!/usr/bin/env python3
"""ana.py <name>: villager glitch numbers on the joiner (b), checked against the host's (a) path at b's playback time."""
import json, sys, math, collections
O='rec/'  # gunzip the .json.gz files there first
def load(f):
    r=json.load(open(f))
    if not isinstance(r,list): sys.exit(f'{f}: {r}')
    return r
A=load(O+sys.argv[1]+'-a.json'); B=load(O+sys.argv[1]+'-b.json')
# host tracks: npc -> list of (t, x, y, anim)
ha=collections.defaultdict(list)
for t,play,room,rows in A:
    for r in rows: ha[r[0]].append((t,r[1],r[2],r[3]))
def host_at(i,t):
    tr=ha.get(i)
    if not tr or t<tr[0][0] or t>tr[-1][0]: return None
    lo,hi=0,len(tr)-1
    while hi-lo>1:
        m=(lo+hi)//2
        if tr[m][0]<=t: lo=m
        else: hi=m
    a,b=tr[lo],tr[hi]
    k=0 if b[0]==a[0] else (t-a[0])/(b[0]-a[0])
    return (a[1]+(b[1]-a[1])*k, a[2]+(b[2]-a[2])*k, a[3])
jt=collections.defaultdict(list)
dup=0; frames=len(B)
for t,play,room,rows in B:
    for r in rows:
        jt[r[0]].append((t,play,r[1],r[2],r[3],r[5],r[6]))
        if r[7]>1: dup+=1
dts=[B[k+1][0]-B[k][0] for k in range(len(B)-1)]
print(f'frames b {frames}, a {len(A)}, frame ms max b {max(dts) if dts else 0}, duplicate-instance rows {dup}, rooms b {set(f[2] for f in B)} a {set(f[2] for f in A)}')
tot=collections.Counter()
for i,tr in sorted(jt.items()):
    c=collections.Counter(); dev=[]; mstep=0
    for k in range(1,len(tr)):
        t0,_,x0,y0,an0,_,f0=tr[k-1]; t1,play,x1,y1,an1,st,f1=tr[k]
        d=math.hypot(x1-x0,y1-y0); mstep=max(mstep,d)
        if d>6: c['jump>6px']+=1
        if f1 and d==0 and an1=='walk': c['walk_standing_frames']+=1
        if f1 and d>0.3 and an1=='idle': c['idle_moving_frames']+=1
        if k>=2:
            xp,yp=tr[k-2][2],tr[k-2][3]
            v0=(x0-xp,y0-yp); v1=(x1-x0,y1-y0)
            if math.hypot(*v0)>0.3 and math.hypot(*v1)>0.3 and v0[0]*v1[0]+v0[1]*v1[1]<0: c['reversals']+=1
        if f1 and play>0:
            h=host_at(i,play)
            if h: dev.append(math.hypot(x1-h[0],y1-h[1]))
        if not f1: c['unfollowed_frames']+=1
    # stalls: run of 0-move frames between moves while followed with walk anim
    dev.sort()
    p=lambda q: round(dev[min(len(dev)-1,int(q*len(dev)))],1) if dev else '-'
    print(f'npc {i:2} frames {len(tr):4} maxstep {mstep:5.1f} dev p50 {p(.5)} p95 {p(.95)} max {p(1)} {dict(c)}')
    tot.update(c)
print('total', dict(tot))

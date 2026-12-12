# vis.py <run> <px> <py>: jumps over 6 px of the joiner's villagers, with the distance to her figure (screen = 480x270 px around her: visible if |dx|<240 and |dy|<135)
import json,math,sys,collections
B=json.load(open(sys.argv[1]+'-b.json')); px,py=float(sys.argv[2]),float(sys.argv[3]); t0=B[0][0]
tr=collections.defaultdict(list)
for t,p,room,rows in B:
    for r in rows: tr[r[0]].append((t,r[1],r[2],r[6]))
n=vis=0
for i,v in sorted(tr.items()):
    for k in range(1,len(v)):
        d=math.hypot(v[k][1]-v[k-1][1],v[k][2]-v[k-1][2])
        if d>6:
            n+=1; seen=any(abs(v[j][1]-px)<240+20 and abs(v[j][2]-py)<135+20 for j in (k-1,k)); vis+=seen
            print(f'npc {i} t {(v[k][0]-t0)/1000:.1f}s {d:.0f}px {"fol" if v[k][3] else "own"} {"VISIBLE" if seen else "off-screen"}')
print('jumps >6px',n,'visible',vis)

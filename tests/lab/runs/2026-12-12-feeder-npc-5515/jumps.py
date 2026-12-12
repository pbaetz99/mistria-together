import json,math,collections,sys
B=json.load(open(sys.argv[1]+'-b.json'))
tr=collections.defaultdict(list)
for t,p,room,rows in B:
    for r in rows: tr[r[0]].append((t,r[1],r[2],r[3],r[6],r[5]))
t0=B[0][0]
for i,v in sorted(tr.items()):
    ev=[]
    for k in range(1,len(v)):
        d=math.hypot(v[k][1]-v[k-1][1],v[k][2]-v[k-1][2])
        if d>3 or v[k][4]!=v[k-1][4]: ev.append((round((v[k][0]-t0)/1000,2),round(d,1),(v[k-1][1],v[k-1][2]),'->',(v[k][1],v[k][2]),'fol' if v[k][4] else 'own',v[k][5]))
    print(i,len(v),ev[:8])

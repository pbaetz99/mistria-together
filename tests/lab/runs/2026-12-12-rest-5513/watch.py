import json,subprocess,time,sys
W='/home/baetz/.cache/mistria-wt/rest5513'
def q(i,fn,*a):
    r=subprocess.run(['python3','-I',W+'/tools/mmapi.py',i,fn,*map(str,a)],capture_output=True,text=True).stdout
    try: return json.loads(r)['result']
    except Exception: return None
out=open('/home/baetz/.cache/mistria-lab10/watch.out','w')
def P(*a): print(*a,file=out,flush=True)

prev=None
for k in range(int(sys.argv[1])):
    s=q('b','mp_lab_npc_stats'); A=q('a','mp_lab_npc_all'); B=q('b','mp_lab_npc_all')
    if not (s and A and B): P('no data'); time.sleep(5); continue
    P(time.strftime('%H:%M:%S'),'adopt',s['adoptions'],'clock?')
    for x,y in zip(A,B):
        if x[1:5]!=y[1:5] and y[9]==0:
            d=q('b','mp_lab_npcs',x[0])
            if d: P('  npc',x[0],'a',x[1:5],'b',y[1:5],'want',d.get('want'),'diff',d.get('diff'),'act',d.get('act'))
    time.sleep(6)

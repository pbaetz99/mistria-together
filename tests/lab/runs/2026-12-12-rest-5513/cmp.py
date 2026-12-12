import json,subprocess,sys
W='/home/baetz/.cache/mistria-wt/rest5513'
def q(i,fn,*a):
    r=subprocess.run(['python3','-I',W+'/tools/mmapi.py',i,fn,*map(str,a)],capture_output=True,text=True).stdout
    return json.loads(r)['result']
A=q('a','mp_lab_npc_all'); B=q('b','mp_lab_npc_all')
sb=q('b','mp_lab_npc_stats')
print('b adoptions',sb['adoptions'],'resets',sb['resets'])
for x,y in zip(A,B):
    if x[1:5]!=y[1:5]:
        print('DIFF npc',x[0],'a',x[1:5],x[9],'b',y[1:5],y[9])

from run import vm,basic
import csv,io
basic()
for name in ("team","review","variants","engineer","refuel"):
 print(name,vm(name+".lua")[1])
for mode in [1,3]:
 rt,_=vm('capture.lua')
 data=rt.globals().replayCapture(mode)
 rowmap={};nextrow=0;cmp=[]
 for path,txt in sorted(data.items()):
  if not path.endswith('.tsv') or '/telemetry/' not in path:continue
  z=txt.splitlines()
  for a in csv.DictReader(z[1:-1],delimiter='\t'):rowmap[int(a['row'])]=a
 for path,txt in sorted(data.items()):
  if not path.endswith('.ch2'):continue
  z=txt.splitlines();assert z[0].startswith('#CHENG\t2\t') and z[2].startswith('#setup\t') and 'PRESSURE_LF=17' in z[2]
  items=list(csv.DictReader([s for s in z[1:-1] if not s.startswith('#')],delimiter='\t'))
  assert z[-1]=='#end\t'+str(len(items))
  for a in items:
   assert None not in a and None not in a.values() and len(a)==170 and a['impact'] in ('0','1')
   i=int(a['row']); assert i>nextrow; nextrow=i
   assert abs(float(a['stampMs'])-float(rowmap[i]['stampMs']))<=.001
   assert a['RR_coreC']=='85' and a['RL_middleC']=='90' and a['FR_coldPSI']=='16' and a['trackC']=='30' and a['RR_flatSpot']==''
   for field, expected in [('gLat',1.25),('gLong',-.75)]:
    assert float(a[field])==float(rowmap[i][field])==expected
   cmp.append(a['FL_coldPSI'])
 assert set(cmp)=={'17','18'}
 print(mode, 'samples',len(cmp),len(rowmap),'fields',len(a))

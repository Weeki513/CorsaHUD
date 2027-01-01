-- Cross-vehicle comparisons use only synthetic local files in the fixture.
-- Run after library_check creates a worker with a real JSON round trip.
local F,S=require('fixture'),require('ch_settings')
local P,D,Lib=require('ch_ghost_profile'),require('ch_duel'),require('ch_library')
local T,L,G=require('ch_trail'),require('ch_laps'),require('ch_ghost')
local Catalog=require('ch_ghost_catalog')
local cache='doc/trials'
local function query(id,layout)
  return {car=id or 'test_gt',track='loop',layout=layout or 'north',patch='1',identity='v1',line=.002,
    length=1700,cache=cache,path='doc/old',run='ch-220-1'}
end
local function lap(i,ms,rear)
  local x={}
  for k=1,1500 do x[k]=math.floor(ms*k/1500) end
  return {tyre=1,code='H',ms=ms,trace=x,segment=1,set=1,lap=i,tc=2,abs=3,bias=64.9999999,
    psi={18,19,rear or 17,19},fuel=23,temp=28,wet=0,grip=1,
    setup='PRESSURE_LR=18;FUEL=30;FRONT_BIAS=65;WING=2',
    braking='5000,6500',trail='Y'..string.rep('###',math.floor(ms/100)+1)}
end
local function save(q,batch)
  q.items=JSON.stringify({laps=batch,stops={}})
  assert(Lib.store(q)=='OK')
end
local function spinners()
  return {{name='WING',value=2},{name='FUEL',value=30},{name='FRONT_BIAS',value=65},{name='PRESSURE_LR',value=18}}
end
ac.getSetupSpinners=spinners
ac.FolderID.ContentCars='garage'
for _,s in ipairs({'test_a','test_b'}) do F.dirs['garage/'..s]=true end
F.files['garage/test_a/test_a.kn5']='mesh';F.files['garage/test_a/test_a_LOD_C.kn5']='lod'
F.files['garage/test_a/ui/ui_car.json']='{"name":"Test Alpha","tags":["#GTE-GT3","GT3"],}'
F.files['garage/test_b/ui/ui_car.json']='{"class":"gt4"}'
F.files['garage/test_gt/ui/ui_car.json']='{"class":"race","tags":["GT4"]}'
assert(P.category('sample_gt3',{class='street'})=='Road')
assert(P.category('sample_gt3_cup',{class='race'})=='GT Cup')
assert(P.category('sample_gt2',{tags={'#GTE-GT3','gt2'}})=='GT2')
assert(P.category('sample_f1_gtr',{tags={'gt'}})=='GT1')
assert(P.category('sample_f1_2025',{})=='F1')
assert(P.category('test',{tags={'singleseater','gp'}})=='F1')
assert(P.category('test',{tags={'gt','lmp1'}})=='LMP1')
assert(not P.category('test',{class='race',tags={'#GTE-GT3'}}))
local q=query()
local bad,other=lap(3,14500),lap(4,15000)
bad.sensorOnly=true;other.changed=true
save(q,{lap(1,38000),lap(2,39300,18),bad,other})
save(query('test_a'),{lap(1,30000)})
save(query('test_b'),{lap(1,42000)})
save(query('test_oval','oval'),{lap(1,11000)})
local back=query('wrong_line');back.line=.5;save(back,{lap(1,18000)})
local short=query('wrong_track');short.length=1650;save(short,{lap(2,16000)})
local changed=query('test_gt');changed.identity='different';save(changed,{lap(1,16000)})
F.files[cache..'/driver-0000000999.json']=string.rep('?',50)
assert(not P.car('../wrong') and not P.car('a\\b') and not P.file('test_a/mesh.kn5'))
assert(not P.setup('',lap(2,10000)) and not P.setup('FUEL=8;FUEL=7',lap(2,10000)))
local v={compoundIndex=1,compound='H',driver=true,bias=65,tc=2,abs=3,fuel=20,wheels={},
  pitLane=false,pitBox=false,speed=160,position=vec3(10,0,10)}
for i,n in ipairs({18,19,18,19}) do v.wheels[i]={static=n} end
local track={id='loop',name='Test',layout=q.layout,start=q.line,length=q.length,hasLine=true,sectors=0}
local s={raceSessionType=1,carsCount=1,isSessionStarted=true}
local cfg=S.decode('ghost\t1')
local o={profile={id=q.car,type=1,preset={}},settings=cfg,track=track,laps=L.new(s,track),vehicle=v,book={query=q},
  rec={},tyreSet=1,t=0,started=true,failed={}}
local l=o.laps
local calls=0
local worker=ac.startBackgroundWorker
function ac.startBackgroundWorker(name,data,done)
  assert(name=='ch_ghost_worker')
  calls=calls+1
  return worker(name,data,done)
end
D.sync(o,s)
assert(o.duel.source==1 and not l.duel and calls==0)
local d=D.browse(o)
assert(#d.cars==3 and #d.others==2 and d.errors==1 and d.others[1].title=='Test Alpha')
assert(d.category=='GT4' and d.classBest.car=='test_gt' and d.others[1].category=='GT3')
D.choose(o,6);D.sync(o,s)
assert(d.loaded and d.loaded.ms==38000 and d.loaded.car=='test_gt' and D.label(d,6):find('GT4'))
local savedClass=S.decode(S.encode(cfg))
assert(savedClass.ghostChoices[d.key].source==6)
local prev=calls
for i=1,180 do D.browse(o) end
assert(prev==calls)
D.choose(o,2);D.sync(o,s)
assert(d.loaded.car=='test_a' and d.loaded.ms==30000 and d.loaded.low=='test_a_LOD_C.kn5')
assert(T.decode(d.loaded.trail,30000) and d.loaded.braking=='5000,6500')
l.valid=true;l.begin=true;l.n=2;l.best=40100;l.personal={ms=38000,trace=lap(1,38000).trace}
local own=l.personal
local c={isUserControlled=true,isLapValid=true,lapCount=2,currentSector=0}
local function step(p,ms)
  c.lapTimeMs=ms;v.progress=p+.002
  l.lastN=c.lapCount
  L.update(l,v,c,s,o.profile,o.settings,o.t,false)
end
step(.5,17500)
assert(l.delta==2.5 and L.referenceAt(l,.5)==19000 and l.personal==own and l.best==40100)
D.choose(o,3);D.sync(o,s)
assert(d.loaded.ms==38000 and d.loaded.car==q.car)
step(.5,17500);assert(l.delta==-1.5)
D.choose(o,4);D.sync(o,s)
assert(d.loaded.ms==39300 and d.loaded.trail)
v.fuel=4;o.t=2;D.sync(o,s);assert(d.loaded.ms==39300)
v.wheels[3].static=17;o.tyreSet=2;D.sync(o,s);assert(d.loaded.ms==38000)
v.tc=1;o.t=4;D.sync(o,s)
assert(not d.loaded and not d.selected);step(.5,17500);assert(not l.delta)
v.tc=2;v.pitBox=true;D.sync(o,s);assert(d.loaded.ms==38000)
ac.getSetupSpinners=function() local x=spinners();x[1].value=4;return x end
o.t=5;D.sync(o,s);assert(not d.loaded)
ac.getSetupSpinners=spinners;v.pitBox=false;D.sync(o,s);assert(d.loaded.ms==38000)
D.choose(o,5);D.sync(o,s);assert(not d.loaded)
D.choose(o,5,'test_b');D.sync(o,s)
assert(d.loaded.car=='test_b' and d.loaded.ms==42000 and not d.loaded.low)
local restored=S.decode(S.encode(cfg))
assert(restored.ghost and restored.ghostChoices[P.key(q.car,q.track,q.layout)].id=='test_b')
local b={settings=restored,profile=o.profile,track=track}
assert(D.state(b).source==5)
b.duel=nil;b.track={id=q.track,layout='south'}
assert(D.state(b).source==1)
b.duel=nil;b.profile={id='test_a'};b.track=track
assert(D.state(b).source==1)
-- A dirty lap may compare the next sector against the same selected clock.
c.isLapValid=false;c.lapCutsCount=1
step(.505,17700)
c.currentSector=1;step(.51,17900);step(.515,18050)
assert(l.deltaSector==2 and math.abs(l.delta+.06)<.0001)
D.choose(o,5,'test_a');D.sync(o,s)
step(.52,18200);assert(not l.deltaSector and not l.delta and l.personal==own)
l.cut=false;l.visited=false;l.crossed=true;l.pending={}
D.crossing(o);l.crossed=false;l.pending=nil;l.previousGood=true;l.previous=29400
D.crossing(o);assert(d.last and d.last.gap==-600 and d.last.tag=='Test Alpha')
o.t=o.t+4.01;D.crossing(o);assert(not d.last)
-- Only a local driver profile is re-read after a successful save.
save(q,{lap(5,27500)})
o.rec.guideRevision=1;D.sync(o,s)
assert(#d.others==2 and d.loaded.ms==30000)
D.choose(o,2);D.sync(o,s);assert(d.loaded.ms==27500)
local count=calls
for i=1,1000 do D.sync(o,s) end
assert(calls==count)
-- An out-of-order background callback must not replace a newer choice.
local queue={}
ac.startBackgroundWorker=function(name,data,done) queue[#queue+1]={done,Catalog.worker(data)} end
D.choose(o,5,'test_a');D.sync(o,s)
D.choose(o,5,'test_b');D.sync(o,s)
assert(#queue==2)
queue[2][1](nil,queue[2][2]);queue[1][1](nil,queue[1][2])
assert(d.loaded.car=='test_b')
D.choose(o,3);D.sync(o,s);s.carsCount=2;D.sync(o,s)
queue[3][1](nil,queue[3][2]);assert(not o.duel and not l.duel and not d.loaded)
s.carsCount=1
ac.startBackgroundWorker=worker

-- A previously saved driver can predate model metadata.
do
  local test=query('ks_demo')
  save(test,{lap(2,36000)})
  F.dirs['garage/ks_demo']=true
  F.files['garage/ks_demo/demo.kn5']='mesh'
  F.files['garage/ks_demo/demo_LOD2.kn5']='lod'
  F.files['garage/ks_demo/foreign_LOD2.kn5']='ignore'
  q.models='garage'
  local names=Catalog.index(q)
  for _,entry in ipairs(names.fresh.cars) do
    if entry.car==test.car then q.pick=entry end
  end
  local demo=assert(Catalog.load(q))
  assert(demo.low=='demo_LOD2.kn5' and demo.high=='demo.kn5')
  q.pick=nil
end
-- Model ownership changes exactly once and late scene callbacks are retired.
local handles={}
function ac.INIConfig.raceConfig() return nil end
function ac.findNodes(where)
  assert(where=='dynamicRoot:yes')
  return {createNode=function()
    local n={shown=true}
    handles[#handles+1]=n
    function n:setVisible(x) self.shown=x end
    function n:dispose() self.freed=(self.freed or 0)+1 end
    function n:loadKN5LODAsync(low,high,done)
      assert(low=='content/cars/test_a/test_a_LOD_C.kn5' and high=='content/cars/test_a/test_a.kn5')
      self.done=done
    end
    return n
  end}
end
D.choose(o,5,'test_a');D.sync(o,s)
G.update(o,s,c);assert(#handles==1 and not handles[1].shown and o.guide.modelID=='test_a')
D.choose(o,5,'test_b');D.sync(o,s);G.update(o,s,c)
assert(o.guide.marker and o.guide.modelID=='test_b' and not handles[1].freed)
handles[1].done(nil,{})
assert(handles[1].freed==1 and o.guide.marker and o.guide.modelID=='test_b')
local strokes=0
ui={projectPoint=function(x) return {x=x.x*30,y=x.z-x.y*30} end,drawLine=function()strokes=strokes+1 end}
local g=o.guide
v.stamp=19200;o.profile.preset.gMeter=true
step(.53,19119);G.update(o,s,c)
assert(g.meterAt==L.timeAt(o.duel.loaded.trace,l.p) and g.meterAt~=g.prev)
local meter=require('ch_gmeter')
meter.update(o)
assert(o.meter.b.now==g.meterAt and o.meter.a.now==19200)
v.pitLane=true;G.update(o,s,c);meter.update(o)
assert(not o.meter.b)
v.pitLane=false
g.pos.x=12;g.pos.z=0;g.look.x=0;g.look.z=1;g.shown=true;g.glow=.14;g.brake=true
g.up.y=1
G.marker(o);assert(strokes==12)
ui.projectPoint=function(x) return {x=x.x*2,y=x.z-x.y*2} end
G.marker(o);assert(strokes==17)
ui.projectPoint=function() return {x=math.huge,y=0} end
G.marker(o);assert(strokes==17)
G.release(o);assert(not o.guide)
-- A new car gets a temporary line from the same layout. Prefer an actual
-- mesh to a quicker marker, keep explicit choices strict and never turn
-- another car's lap into a PR. A new own recording displaces the stand-in.
do
  local fresh=query('unseen')
  F.files['garage/unseen/ui/ui_car.json']='{"tags":["gt3"],"description":"raw\nlines"}'
  F.files['garage/marker_car/ui/ui_car.json']='{"class":"GT3"}'
  local other=query('fast_open')
  F.files['garage/fast_open/ui/ui_car.json']='{"class":"F1"}'
  save(other,{lap(1,12000)})
  fresh.guide=true
  local prefer=query('marker_car')
  save(prefer,{lap(1,25000)})
  local x={profile={id=fresh.car,type=1,preset={}},settings=S.decode('ghost\t1'),track=track,vehicle=v,
    laps=L.new(s,track),book={query=fresh},rec={},tyreSet=1,t=1,started=true,failed={}}
  local z=x.laps
  assert(x.settings.ghostAutoCar)
  D.sync(x,s);G.update(x,s,c);assert(x.duel.noLocal)
  D.sync(x,s)
  local zt=x.duel
  assert(zt.auto and z.duel==zt and zt.loaded.car=='test_a' and zt.loaded.low)
  assert(not z.personal and not x.settings.ghostChoices[zt.key])
  D.choose(x,6);D.sync(x,s)
  assert(zt.category=='GT3' and zt.loaded.car=='marker_car' and zt.loaded.ms==25000)
  assert(not zt.auto and not z.personal)
  D.choose(x,2);D.sync(x,s);assert(zt.loaded.car=='fast_open' and zt.loaded.ms==12000)
  D.choose(x,3);D.sync(x,s);assert(zt.loaded.car=='test_a' and zt.auto)
  D.choose(x,1);D.sync(x,s);G.update(x,s,c);D.sync(x,s)
  assert(zt.auto and zt.loaded.car=='test_a')
  local pending=zt.loaded
  for n=1,120 do D.sync(x,s) end
  assert(zt.loaded==pending)
  x.settings.ghostAutoCar=false;D.sync(x,s)
  assert(not z.duel and not zt.auto and not zt.selected)
  assert(not S.decode(S.encode(x.settings)).ghostAutoCar)
  x.settings.ghostAutoCar=true
  D.choose(x,4);D.sync(x,s);assert(not zt.loaded and not zt.auto)
  D.choose(x,3);D.sync(x,s);assert(zt.auto and zt.loaded.car=='test_a')
  D.choose(x,5,'test_b');D.sync(x,s);assert(not zt.auto and zt.loaded.car=='test_b')
  D.choose(x,3);D.sync(x,s)
  local clock=lap(1,41000)
  clock.trail=nil;clock.braking=nil
  save(fresh,{clock});x.rec.guideRevision=1;D.sync(x,s)
  assert(zt.loaded and not zt.loaded.trail and zt.loaded.trace)
  D.sync(x,s);assert(zt.auto and zt.loaded.car=='test_a')
  save(fresh,{lap(2,40000)});x.rec.guideRevision=2;D.sync(x,s)
  assert(not zt.auto and zt.loaded.car==fresh.car and zt.loaded.ms==40000)
  D.choose(x,1);D.sync(x,s);G.update(x,s,c);D.sync(x,s)
  assert(zt.auto)
  x.rec.fastPath=lap(3,39000);x.rec.fastPath.code='H';x.rec.pathVersion=1
  G.update(x,s,c);D.sync(x,s)
  assert(not z.duel and not zt.auto and zt.source==1)
  G.release(x)
  local lone=query('anonymous')
  local m={profile={id=lone.car,type=1,preset={}},settings=S.decode('ghost\t1'),track=track,vehicle=v,
    laps=L.new(s,track),book={query=lone},rec={},tyreSet=1,t=1,started=true,failed={}}
  D.choose(m,6);D.sync(m,s)
  assert(not m.duel.category and not m.duel.loaded and D.reason(m.duel):find('неизвестна'))
  D.choose(m,3);D.sync(m,s);assert(not m.duel.loaded)
  D.choose(m,5,'fast_open');D.sync(m,s);assert(m.duel.loaded.car=='fast_open')
  save(lone,{lap(1,32000)});m.rec.guideRevision=1
  D.choose(m,6);D.sync(m,s);assert(m.duel.loaded.car=='anonymous')
end
-- Compaction must keep a playable fastest time even after a lot of slow laps.
local many={}
for i=1,72 do many[i]=lap(i,35200+100*i,17+i%7) end
local big=query('test_size')
save(big,many)
local compact,path=Lib.read(big)
assert(#compact.laps<72 and #F.files[path]<=131072)
local best
for _,item in ipairs(compact.laps) do if item.ms==35300 then best=item end end
assert(best and best.trail and T.decode(best.trail,best.ms))
-- Longer tracks preserve the start, end and actual brake events past 10 minutes.
local r={segment=1}
local run={valid=true,begin=true,n=1}
local car={position=vec3(0,0,0)}
local long={track={length=21000}}
for i=0,7210 do
  run.ms=i*100
  car.position.x=math.sin(i*math.pi/3605)*3250
  car.position.z=math.cos(i*math.pi/3605)*3250
  car.brake=(i>6110 and i<=6118) and .5 or 0
  T.sample(r,run,car,long)
end
r.priorPath=r.recordPath
local record={segment=1,lap=1,ms=721000,tyre=1,code='H',trace={}}
T.attach(r,record)
local path=assert(T.decode(record.trail,record.ms))
assert(path.n>10800 and path.stepMs>66 and path.last>720900)
assert(T.brake(T.events(record.braking,record.ms),611500))
print('OK per-setup match, driver and circuit isolation, alternate cars, worker races, ghost lifecycle, long lap and archive limits')

-- Synthetic unit checks. Recorded laps and isolated renderer checks are
-- documented separately, without shipping a driver's trajectory.
local F=require('fixture')
ui=ui or {}
local Settings=require('ch_settings')
local Ghost=require('ch_ghost')
local Damage=require('ch_damage')
local Pull=require('ch_pull')
local K=require('ch_corner')
local N=require('ch_notices')
local Tyre=require('ch_tyres')
local Stint=require('ch_stint')
local function near(a,b) assert(math.abs(a-b)<.001,tostring(a)..' differs from '..tostring(b)) end
local cfg=Settings.decode('ghost\t1\nghostLimit\t0\nbody\ttoy\t16\t39\n')
assert(cfg.trainerMode==3 and cfg.ghost and cfg.ghostMode==2 and cfg.ghostAlpha==14 and cfg.ghostLimit==0)
assert(Settings.decode(Settings.encode(cfg)).damageOverrides.toy[2]==39)
assert(not Settings.decode('body\ttest\t24\t18').damageOverrides.test)
assert(Settings.decode('ghostLimit\t1').ghostLimit==2)
do
  local l={ms=2000,n=5,sector=0,segment=2}
  local g={}
  local t,a=Ghost.play(g,l,1901,cfg);near(a,0);near(t,2000)
  t,a=Ghost.play(g,l,1740,cfg);near(a,.14)
  t,a=Ghost.play(g,l,2700,cfg);near(t,2000);near(a,.14)
  l.ms=9000;t=Ghost.play(g,l,6000,cfg);near(t,9000)
  l.ms=9060;l.sector=1;t=Ghost.play(g,l,6060,cfg);near(t,9060)
  l.ms=9170;t,a=Ghost.play(g,l,6170,cfg);near(t,6470);near(a,0)
  l.ms=9560;t,a=Ghost.play(g,l,6560,cfg);near(t,6860);near(a,.14)
  l.ms=12000;t=Ghost.play(g,l,7300,cfg);near(t,9300)
  l.n=6;l.ms=410;t=Ghost.play(g,l,200,cfg);near(t,410)
  cfg.ghostMode=1;l.ms=4700;l.sector=2;t=Ghost.play(g,l,2600,cfg);near(t,4700)
  cfg.ghostMode=3;cfg.ghostLimit=5
  for i=0,200 do
    l.ms=5000+i*5
    t=Ghost.play(g,l,4700+i*2,cfg)
    assert(t<=l.ms and t<=5200+i*2 and (not g.pr or t>=g.pr));g.pr=t
  end
  cfg.ghostLimit=0;t=Ghost.play(g,l,4500,cfg);near(t,l.ms)
end
do
  for id,expected in pairs({F1=15,GT3=30,Touring=35,Drift=50}) do
    assert(Damage.thresholds({profile={profile=id,id='model'}})==expected)
  end
  assert(Damage.thresholds({profile={id='mod_kart_4'}})==math.huge)
  local o={settings=cfg,profile={profile='GT3',id='toy'},track={length=5700},laps={begin=true,n=1},
    vehicle={wheels={{},{},{},{}},gas=1,brake=0,fuel=30,gear=4,steer=0,cap={},damage={0,0,0,0},compoundIndex=1}}
  local lo,hi=Damage.thresholds(o);assert(lo==16 and hi==39)
  local s={roadGrip=1,rainWetness=0,carsCount=1}
  local q={bodyLimit=lo}
  local function straight(lap,gain,damage)
    o.laps.n=lap;o.vehicle.damage[2]=damage
    for j=116,246,2 do
      o.laps.p=j/o.track.length;o.vehicle.speed=150+gain*(j-120)/120
      Pull.observe(o,q,{},s)
    end
  end
  straight(1,10,0);straight(2,9.9,0)
  s.carsCount=2;straight(3,3,10);straight(4,2,10);assert(not q.pullLow)
  s.carsCount=1;straight(5,5,10);assert(not q.pullLow)
  straight(6,9.5,10);straight(7,5,10);assert(not q.pullLow)
  straight(8,4,10);assert(q.pullLow==2)
end
do
  local v={driver=true,wheels={},damage={},speed=144,compound='M',compoundIndex=1,pressureRules={},rulesCompound=1}
  for i=1,4 do
    v.wheels[i]={supported=true,band={lo=77,hi=97},target=26,psi=26,core=85,static=19}
    v.pressureRules[i]={min=15,max=45,step=1}
  end
  local o={vehicle=v,settings={warn=true,health=true,audio=false},track={length=2400},laps={},t=0,started=true}
  local function drive(seconds)
    for i=1,seconds*5 do
      o.t=o.t+.2;o.laps.n=math.floor(o.t/60);o.laps.p=(o.t%60)/60
      for _,w in ipairs(v.wheels) do Tyre.update(w) end
      Stint.update(o);N.update(o)
    end
  end
  local rr=v.wheels[4];rr.core=65;rr.psi=27.6
  drive(79);assert(o.notices[4].mask==0 and not o.stint[4].delta)
  drive(2);assert(o.notices[4].mask==8 and o.notices[4].pending and not o.stint[4].delta)
  o.notices[4].start=o.t;o.notices[4].pending=false;rr.psi=26
  drive(2);assert(o.notices[4].start and o.notices[4].mask==8)
  drive(4);assert(not o.notices[4].start)
  drive(60);assert(o.stint.correct==0)
  rr.psi=27.6;v.wheelsOut=4;v.outside=true;drive(1);v.outside=false;v.wheelsOut=0
  drive(28);assert(not o.stint[4].delta)
  drive(94);assert(o.stint[4].delta==-2 and o.stint.correct==8)
  -- The chosen service must survive a transient gap in clean sampling.
  local Pressure=require('ch_pressure')
  local Strategy=require('ch_strategy')
  local U=require('ch_utils')
  assert(not U.impact{contact=true,contactDepth=.001} and U.impact{contact=true,contactDepth=.001,contactBody=true})
  assert(U.impact{contact=true} and U.impact{contact=true,contactDepth=.004} and U.impact{gain=.5})
  assert(o.stint.planned==8)
  v.contact=true;v.contactDepth=.001;drive(1);v.contact=false
  assert(not o.stint[4].delta and Pressure.service(o.stint[4],rr).delta==-2)
  assert(o.stint.settle-o.stint.seconds<=2.51)
  local a={current=1,tyres={{id=1,code='M'}},psi=true}
  o.profile={type=1}
  local p={lap=6,mode=1,body=1,psi={0,0,0,0}}
  assert(Strategy.serviceSet(o,a,p)==1)
  a.needsFuel=true
  p.tyre=Strategy.serviceSet(o,a,p);Strategy.pressures(o,a,p)
  assert(p.tyre==1 and table.concat(p.psi,'/')=='0/0/0/-2')
  o.profile.type=3;assert(Strategy.serviceSet(o,a,p)==1)
  assert(Strategy.pressure(o,a));o.laps.total=6;o.laps.lap=6
  assert(not Strategy.pressure(o,a));o.laps.lap=5;assert(Strategy.pressure(o,a))
  p.mode=2;assert(Strategy.serviceSet(o,a,p)==0)
  p.mode=1
  o.profile.type=1
  v.contactBody=true;v.contact=true;drive(1);v.contact=false;v.contactBody=false
  assert(o.stint.settle-o.stint.seconds>34 and o.stint.planned==8)
  rr.psi=26;drive(49)
  assert(o.stint.planned==0 and not Pressure.service(o.stint[4],rr))
  v.pitLane=true;drive(1);assert(not o.stint)
end
do
  -- Alternating missed sections prevent direct paired comparisons. An
  -- unbroken one-way deficit on both halves can still justify a stop.
  local E=require('ch_engineer')
  local function series(test)
    local v={driver=true,wheels={},speed=144,compound='Q',compoundIndex=1,damage={0,0,0,0},pressureRules={},rulesCompound=1}
    for i=1,4 do
      v.wheels[i]={supported=true,band={lo=78,hi=97},target=26,psi=26,core=85,static=18}
      v.pressureRules[i]={min=15,max=45,step=1}
    end
    local w=v.wheels[4]
    local o={t=0,vehicle=v,started=true,settings={engineer=true},track={length=4000},profile={type=3},
      laps={total=6},engineer={current=1,index=1,nextInput=0,tyres={{id=1,code='Q',text='Q'}}}}
    local count=0
    for j=1,1025 do
      o.t=j*.2;o.laps.n=math.floor(j/500);o.laps.p=(j%500)/500;o.laps.lap=o.laps.n+1
      local side=(math.floor(j/100)+o.laps.n)%2==0
      -- Each lap has different missing stretches. No invocations are
      -- allowed during the first minute, after a spin, or on one peak.
      v.outside=side and j%100<60 or not side and j%100>=60
      w.psi=27.1
      if test=='peak' and j%500>75 then w.psi=26 end
      if test=='spin' then w.slipRatio=.32 end
      if test=='warming' then w.core=35+o.t*.2;w.psi=20+o.t*.02 end
      if test=='hot' then w.core=105 end
      if test=='reverse' and j%500>250 then w.psi=24.7 end
      if test=='limit' then w.static=15 end
      Stint.update(o);E.update(o,{},true)
      local a=o.engineer
      if a.screen and not a.was then
        count=count+1
        assert(o.t>=120 and a.reason=='Давление шин' and a.plan.tyre==1 and a.plan.lap==o.laps.lap)
        assert(a.plan.psi[4]==-1 and not a.saved and not o.order)
        assert(o.stint[4].sustained and not o.stint[4].confirmed)
      end
      a.was=a.screen
    end
    return count
  end
  assert(series('steady')==1)
  for _,scenario in ipairs({'peak','spin','warming','hot','reverse','limit'}) do assert(series(scenario)==0,scenario) end
end
do
  -- Independent pressure scales, grid steps, weather and in-place changes.
  local weather={roadTemperature=28,ambientTemperature=20,roadGrip=.995,rainWetness=0}
  local v={driver=true,wheels={},speed=126,compound='X',compoundIndex=0,pressureRules={},rulesCompound=0}
  local o={vehicle=v,track={length=2100,id='sample',layout='a'},laps={},t=0,started=true,tyreSet=3}
  local function drive(sec)
    for _=1,sec*5 do
      o.t=o.t+.2;o.laps.n=math.floor(o.t/60);o.laps.p=(o.t%60)/60
      Stint.update(o,weather)
    end
  end
  for i,goal in ipairs({12,22,30,40}) do
    v.wheels[i]={supported=true,band={lo=58,hi=85},target=goal,psi=goal,core=74,static=goal-4}
    v.pressureRules[i]={min=4,max=50,step=i==3 and 2 or 1}
  end
  local w=v.wheels[3]
  w.psi=28.4
  local function qualify()
    drive(160)
    assert(o.stint.planned==4 and o.stint[3].plan.delta==2)
  end
  local function cleared()
    drive(1);assert(o.stint.planned==0 and not o.stint[3].plan)
  end
  qualify();weather.roadTemperature=29;drive(1);assert(o.stint.planned==4)
  weather.roadTemperature=34;cleared()
  qualify();o.track.layout='b';cleared()
  qualify();o.tyreSet=4;cleared()
  qualify();w.static=28;cleared()
  qualify();w.core=90;cleared();w.core=74
  qualify();w.susp=.5;cleared();w.susp=0
  qualify();w.supported=false;cleared();w.supported=true
  qualify();v.wheelsOut=3;v.outside=true;drive(62);cleared()
end
do
  local env={tyre=1,code='M',road=34,air=24,wet=0,grip=1}
  assert(K.matches(env,{tyre=1,code='M',road=37,air=26,wet=0,grip=1}))
  assert(not K.matches(env,{tyre=0,code='S',road=34,air=24,wet=0,grip=1}))
  assert(not K.matches(env,{tyre=1,code='M',road=34,air=24,wet=.22,grip=1}))
  local bank={groups={}}
  for i=1,8 do K.group(bank,{tyre=i,code='S'}) end
  local g=K.group(bank,env)
  assert(#bank.groups==6)
  local z={key='T350-790',name='Шикана'}
  local function row(ms)
    return {ms,210,320,400,92,123,90,480,146,0,0,31,-12,428,120,2400,1900,0,'19/20/18/19',30,7,8,1050}
  end
  local fast=row(6300)
  for i=1,22 do K.save(g,{turns={[z.key]=row(6300+i*9)},sectors={S1=24000+i}}) end
  local h=g.turns[z.key]
  assert(h.count==22 and #h.rows==16 and h.best[1]==6309 and g.sectors.S1==24001 and h.stable)
  local trial=row(7050);trial[4]=368;trial[6]=143;trial[10]=1
  assert(K.compare(z,trial,h,true).id=='release')
  assert(not K.compare(z,trial,{rows={fast}},true).confident)
  trial=row(6900);trial[8]=525;trial[9]=136;trial[16]=2700
  assert(K.compare(z,trial,h).id=='gas')
  trial[11]=520;assert(K.compare(z,trial,h).id=='traction')
  trial=row(6950);trial[13]=10;trial[12]=45;trial[9]=136
  assert(K.compare(z,trial,h).id=='line')
  trial[13]=-999;assert(K.compare(z,trial,h).id~='line')
  local run=K.new({z},g,nil,20)
  run.results[z.key]={row=row(6400),loss=91,key=z.key,name=z.name}
  local follow=K.finish(run,nil,{key=z.key,row=row(6700),loss=340})
  assert(follow.id=='progress' and follow.change==300)
end
return 'OK 2.3 · three ghost modes, alpha, per-car damage, pull, cold high PSI, repeat sections, turn comparisons and follow-up'

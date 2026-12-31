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
  v.pitLane=true;drive(1);assert(not o.stint)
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

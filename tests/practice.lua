-- Targeted regression for the SLS practice report. No calls to the real game.
local F=require('fixture')
local H,S=require('ch_state'),require('ch_settings')
local c,s=F.car,F.sim
s.sessionTimeLeft=1294000;s.systemTime={}
local ctx=H.new(S.decode('telemetry\t0'))
local function step(dt) F.update(ctx,dt or 40) end
step()
local l,v=ctx.laps,ctx.vehicle
assert(l.sessionLabel=='21:34')
c.brake=1;c.collisionDepth=.00274;c.collidedWith=0;c.collisionPosition=vec3(-.94,-.04,1.9)
step()
assert(v.contact and not v.carHit and not v.hits[v.hitIndex].kind)
c.damage[0]=2
step()
assert(not v.carHit and v.hits[v.hitIndex].kind=='track')
local d=F.add(1)
d.position=vec3(2,0,0)
c.collidedWith=2
step()
assert(v.carHit and v.carHit.kind=='car' and not v.carHit.damage)
c.collisionDepth=0
c.wheels[2].tyreCoreTemperature=102
c.wheels[2].tyreOutsideTemperature=72
c.wheels[2].tyreMiddleTemperature=75
c.wheels[2].tyreInsideTemperature=69
step()
assert(v.wheels[3].skin==72 and v.wheels[3].core==102)
local function finish(n,time,cuts,lastValid)
  c.lapTimeMs=time-10;c.splinePosition=.999;c.lapCutsCount=cuts;c.isLapValid=cuts==0;step()
  c.previousLapTimeMs=time;c.lastLapCutsCount=cuts;c.isLastLapValid=lastValid
  c.lapCount=n;c.lapTimeMs=2;c.splinePosition=.003;c.lapCutsCount=0;c.isLapValid=true
  step();c.lapTimeMs=90;step(88)
end
c.bestLapTimeMs=170288
finish(1,170288,1,false)
finish(2,225479,5,false)
assert(l.previous==225479 and l.previousInvalid and not l.best and not l.reference)
finish(3,190000,0,true)
assert(l.best==190000 and not l.previousInvalid)
c.lapCutsCount=1;step()
finish(4,150000,0,true)
assert(l.best==190000 and l.previousInvalid and l.previous==150000)
local geom=require('ch_layout').solve(1800,1169,100,8,100,100,'Chase')
assert(geom.mirror.y==44 and geom.signals.y==44+130*geom.k)
assert(geom.practice.x==geom.practice.y and geom.practice.x==14)
ui={}
local map=require('ch_map')
local a={}
v.speed=0;map.upcoming(a,ctx.track,v,0,42)
local scale=a.scale
v.speed=300;map.upcoming(a,ctx.track,v,.2,42)
assert(math.abs(a.scale/scale-1)<.01)
map.upcoming(a,ctx.track,v,10,42)
assert(scale/a.scale<1.12)
-- A recoverable gap breaks the timed reference, not the ability to
-- follow the rest of the track. A jump or an incompatible clock must wait.
do
  local L=require('ch_laps')
  local function gap(p,dt,ms,pit)
    local q=L.new({},{length=1000,hasLine=true,start=0,sectors=3})
    q.begin=true;q.n=2;q.lastN=2;q.driver=true;q.p=.5;q.lastStamp=12000;q.lastTime=10000;q.lastSpeed=108
    local car={isUserControlled=true,isLapValid=true,lapCount=2,lapTimeMs=10000+ms}
    local a={speed=108,stamp=12000+dt,progress=p,pitLane=pit}
    local game={raceSessionType=1,carsCount=1,isSessionStarted=true}
    L.update(q,a,car,game,{preset={}},ctx.settings,1,false)
    assert(q.segment==2 and not q.begin and not q.trace)
    return q
  end
  assert(gap(.52,660,660).resumed)
  assert(not gap(.72,660,660).resumed)
  assert(not gap(.52,660,20).resumed)
  assert(not gap(.52,660,660,true).resumed)
  assert(not gap(.56,2000,2000).resumed)
end
-- Drive two independent clocks. No real model, telemetry, or car is needed.
do
  local L,T,G=require('ch_laps'),require('ch_trail'),require('ch_ghost')
  local cfg=S.decode('ghost\t1')
  assert(cfg.ghostFallback and cfg.trainingStatus)
  local off=S.decode(S.encode(S.decode('ghostFallback\t0\ntrainingStatus\t0')))
  assert(not off.ghostFallback and not off.trainingStatus)
  local game={raceSessionType=1,carsCount=1,isSessionStarted=true}
  local function path(depth,gain,valid)
    local rec={segment=1}
    local car={position=vec3(),brake=0}
    local a={compoundIndex=0,compound='S',driver=true,speed=72}
    local o={vehicle=a,settings=cfg,tyreSet=1}
    local q={valid=true,begin=true,n=4}
    for i=0,399 do
      q.ms=i*50;car.position.x=i;car.brake=i>90 and i<120 and .8 or 0
      a.contact=i==200;a.contactDepth=depth;a.gain=a.contact and gain or 0
      T.sample(rec,q,car,o,game)
    end
    q.n=5;q.ms=0;q.previousGood=valid
    q.completed={5000,10000,15000,20000,duration=20000}
    T.sample(rec,q,car,o,game)
    return rec
  end
  assert(not path(.05,0,true).paths and not path(.001,2,true).paths)
  assert(not path(.001,0,false).paths)
  local saved=path(.001,0,true)
  local soft=saved.paths[0]
  assert(soft.visual and not saved.fastPath and #T.events(soft.braking,soft.ms)==2)
  local m={ms=soft.ms,tyre=1,code='M',trace=soft.trace,trail=soft.trail,braking=soft.braking}
  local function noop(self) return self end
  local node={setVisible=noop,setPosition=noop,setOrientation=noop,setMaterialTexture=noop}
  local g={node=node,ready=true,meshes=node,pos={},up={},look={}}
  local q={n=4,begin=true,hasLine=true,segment=1,p=.3,ms=6400,best=18000,personal={ms=19000,code='S',tyre=0,trace={9500,19000}}}
  local a={driver=true,compoundIndex=0,compound='S',position=vec3(90,0,0),speed=72}
  local o={settings=cfg,guide=g,laps=q,vehicle=a,started=true,book={data={tyres={['1']={fast=m}}}}}
  G.update(o,game,{});assert(g.shown and g.ref==m and g.other and g.events)
  assert(q.best==18000 and q.personal.ms==19000 and not L.referenceAt(q,q.p))
  cfg.ghostFallback=false
  G.update(o,game,{});assert(not g.shown)
  cfg.ghostFallback=true;cfg.ghostMode=1
  G.update(o,game,{});assert(not g.shown)
  cfg.ghostMode=2;q.visited=true;a.pitLane=true
  G.update(o,game,{});assert(not g.shown)
  a.pitLane=false;q.ms=45000
  G.update(o,game,{});assert(g.shown and g.prev==6300)
  q.n=0;q.begin=false;q.visited=false;q.resumed=false;a.speed=28
  G.update(o,game,{});assert(not g.shown)
  a.speed=72
  G.update(o,game,{});assert(g.shown and g.prev==6300 and not q.begin and not q.duel)
  cfg.ghostMode=1;G.update(o,game,{});assert(not g.shown)
  cfg.ghostMode=2;q.begin=true
  o.rec=saved;q.n=5;q.visited=false;q.ms=6400
  G.update(o,game,{});assert(g.shown and g.ref==soft and not g.other)
  q.personal={tyre=0,code='S',ms=17000,trace={8500,17000},trail='broken'}
  G.update(o,game,{});G.update(o,game,{})
  assert(g.shown and g.ref==soft and not g.other and L.referenceAt(q,.5)==8500)
  q.ms=6050;G.update(o,game,{});assert(not g.shown)
end
return 'Practice timing, interruptions, pit exit, compound changes, ghost eligibility and independent deltas OK'

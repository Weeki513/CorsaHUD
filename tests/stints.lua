-- Local synthetic laps, instruments and session clocks. No AC files needed.
local F=dofile('tests/draw.lua')
local s,c=F.sim,F.car
local S,E,R=require('ch_strategy'),require('ch_engineer'),require('ch_race_fuel')
local V,P,Setup=require('ch_vehicle'),require('ch_paint'),require('ch_setup_plan')
local Settings=require('ch_settings')
local Coach,Draw=require('ch_coach'),require('ch_engineer_view')
local cfg=Settings.decode('audio\t0\nwarn\t0\nreserve\t0.5')
assert(cfg.practiceFuel and cfg.qualifyingFuel and cfg.adaptiveFuel)
local layout=require('ch_layout').solve(1800,1125,100,8,100,100,'GT',cfg)
do
  local profile=require('ch_profiles').new(c,1,cfg)
  local v=V.new(c)
  c.tractionControlModes=13;c.tractionControlMode=3;c.absModes=7;c.absMode=0
  c.tractionControl2Modes=5;c.tractionControl2=2
  local function render()
    V.update(v,c,s,profile,1,true)
    P.use(layout.drive)
    require('ch_drive').draw({vehicle=v,layout=layout,profile=profile})
  end
  render()
  assert(v.slots[5].caption=='TC 3/13' and v.slots[7].caption=='ABS 0/7' and v.slots[6].caption=='TC2 2/5')
  c.tractionControlModes=8;c.tractionControlInAction=true;c.absMode=7
  render()
  assert(v.slots[5].caption=='TC 3/8' and v.slots[7].caption=='ABS 7/7')
  c.tractionControl2Modes=0;c.absModes=0;c.tractionControlMode=10
  assert(not v.cap.drs)
  render()
  assert(not v.tc and not v.tc2 and not v.abs)
  c.kersPresent=true;c.hasCockpitERSDelivery=true;c.mgukDelivery=0;c.mgukDeliveryCount=6
  render();assert(v.slots[2].caption=='ERS 1/6')
  c.mgukDelivery=5;c.kersInput=1
  render();assert(v.slots[2].caption=='ERS 6/6')
end
local function create(kind)
  local l={n=0,lap=1,p=0,total=kind==3 and 20 or nil,pace={}}
  local v={driver=true,fuel=40,tank=90,speed=0,damage={0,0,0,0},compoundIndex=1,compound='M',wheels={}}
  for i=1,4 do v.wheels[i]={wear=0,static=16};l.pace[i]={n=0,sum=0} end
  local o={profile={type=kind,preset={}},settings=cfg,t=0,started=true,laps=l,vehicle=v,layout=layout,tyreSet=1}
  s.raceSessionType=kind;s.isSessionStarted=true;s.tyreConsumptionRate=1
  return o,l,v
end
local list={FUEL={value=30,min=0,max=80,step=1}}
-- No personal data and a missing or unusable simulator estimate. A
-- closed, supported circuit can still supply a bounded first estimate.
do
  local o=create(2)
  o.profile.defaultProfile='GT3'
  o.track={n=120,length=1200,closed=true,x={},z={}}
  for i=1,120 do
    local a=2*math.pi*i/120
    o.track.x[i]=191*math.cos(a);o.track.z[i]=191*math.sin(a)
  end
  local calls=0
  function ac.evaluateLapTime() calls=calls+1;error('unavailable') end
  F.session={durationMinutes=5};s.sessionTimeLeft=299000
  local a=Setup.fill(o,s,c,list)
  assert(a.estimatedPace and a.pace>21000 and a.pace<23000)
  o.track.closed=false;o.lapEstimate=nil
  assert(not Setup.fill(o,s,c,list) and calls==2)
  ac.evaluateLapTime=nil
end
-- The same median with a wider upper tail must produce a larger load.
local function pool(samples)
  local out={startFuel={rates=samples,fastest=90000},transit={},tyres={}}
  return require('ch_archive').finish(out).startFuel
end
local flat=pool({2,2,2,2,2,2,2,2,2,2,2})
local varied=pool({2.2,2.05,1.98,2,2.2,2,2,1.99,1.99,2,1.95})
assert(math.abs(varied.spread-.1)<.00001 and flat.rate==varied.rate)
assert(R.reserve(cfg,20,flat.n,flat.spread)<R.reserve(cfg,20,varied.n,varied.spread))
assert(R.reserve(cfg,20,2,.001)==.5)
do
  local o=create(2)
  o.book={data={tyres={},startFuel=flat}}
  F.session={durationMinutes=10,laps=0}
  s.sessionTimeLeft=600000
  local a=Setup.fill(o,s,c,list)
  assert(a.laps==7 and a.want==15 and a.source=='track')
  o.book.data.startFuel=varied
  assert(Setup.fill(o,s,c,list).want==16)
  s.sessionTimeLeft=450000
  assert(Setup.fill(o,s,c,list).laps==5)
  s.sessionTimeLeft=0
  assert(not Setup.fill(o,s,c,list))
  s.sessionTimeLeft=290000
  cfg.qualifyingFuel=false;assert(not Setup.fill(o,s,c,list));cfg.qualifyingFuel=true
  -- Qualifying is not a service mode, even with a fuel light or damage.
  o.vehicle.fuel=.5;o.laps.low=true;o.vehicle.wheels[1].worn=true
  o.damage={bm=4,sm=0,high=true}
  S.update(o,s);E.update(o,s,true)
  assert(not E.available(o) and not o.engineer)
end
do
  local o,l,v=create(1)
  s.sessionTimeLeft=300000;F.session={durationMinutes=5}
  local g={burn=2,burnN=11,spread=.01,fast={ms=90000}}
  local a=Setup.fill(o,s,c,list,g)
  assert(a.laps==4 and a.want==9)
  o.startLoad=a;o.startBurn=a.rate
  v.fuel=9;v.pitBox=true;v.pitLane=true;S.update(o,s)
  v.pitBox=false;v.pitLane=false
  for k=1,300 do
    l.n=math.floor(k/90);l.p=(k%90)/90;l.lap=l.n+1
    o.t=k;v.fuel=9-2*k/90;s.sessionTimeLeft=(300-k)*1000
    l.rate=2;S.update(o,s);E.update(o,s,true)
    assert(not o.forecast.practiceDue and not o.engineer.screen and S.fuel(o,{mode=1})==0)
  end
  -- An underfilled car still gets a real, capped top-up.
  l.n=1;l.p=.5;v.fuel=1.8;s.sessionTimeLeft=160000
  S.update(o,s)
  local f=o.forecast
  assert(f.practiceDue and f.practiceTarget<9 and f.practiceTarget>=4)
  s.sessionTimeLeft=0;S.update(o,s);assert(not f.practiceDue)
end
do
  local o,l,v=create(3)
  l.rate=3;l.n=6;l.lap=7;l.p=.2
  l.raceFuel={n=28,known=true,established=true}
  local function step(p,balance)
    l.p=p;v.fuel=3*(14-p)+balance;l.range=v.fuel/3
    o.t=o.t+5;S.update(o,s);E.update(o,s,true)
  end
  step(.1,-.52);step(.4,-.52);step(.5,.70)
  assert(not o.forecast.raceDue and not o.engineer.screen)
  assert(S.fuel(o,{mode=1,lap=9})==0 and S.fuel(o,{mode=3,lap=9})>0)
  step(.51,-3);step(.62,-3);step(.70,-3)
  assert(o.engineer.screen=='offer' and o.engineer.plan.fuel>0)
  step(.71,.01)
  assert(not o.engineer.screen and not o.forecast.raceDue)
end
local function wear(o,dist,fraction,rate)
  local l,v=o.laps,o.vehicle
  o.t=dist*90
  l.n=math.floor(dist);l.lap=l.n+1;l.p=dist%1
  for i,w in ipairs(v.wheels) do
    w.wear=fraction;w.virtualKM=dist;w.limitKM=3;w.worn=fraction>=.75
    l.pace[i].n=math.floor(dist*20+.001);l.pace[i].sum=rate
  end
  l.tyreBasis='curve';l.tyreLife=math.max(0,3-dist);l.limiting=1
  S.update(o,s);Coach.update(o,c,true);E.update(o,s,true)
  P.use(layout.advisor);Draw.draw(o)
end
do
  local o,l,v=create(3)
  for i=1,100 do
    wear(o,i/20,.01,.002)
    assert(not o.engineer.screen and not o.coach.tip and not o.forecast.wearDue)
  end
  -- Full-lap evidence precedes a single actually rendered coach cue.
  for i=101,110 do wear(o,i/20,.17,.025) end
  local at=assert(o.forecast.wear.shown)
  assert(not o.engineer.screen and o.coach.recent.wear.args.percent==17)
  for i=111,260 do wear(o,i/20,.25,.025) end
  assert(o.forecast.wear.shown==at and not o.coach.tip and not o.engineer.screen)
  for i=261,267 do wear(o,i/20,.72,.025) end
  assert(o.forecast.wearDue and o.engineer.screen=='offer' and o.engineer.plan.tyre>0)
  for i=268,280 do wear(o,i/20,.72,.025) end
  assert(not o.engineer.screen and o.forecast.wearDue)
  o.tyreSet=2;E.reset(o);wear(o,14.1,.01,.008)
  assert(not o.forecast.wear.shown and not o.forecast.wearDue and not o.engineer.screen)
end
-- A known grip threshold can justify a coaching cue. A dedicated stop
-- must still pay its measured lane and service cost over the laps left.
do
  local o,l,v=create(3)
  for k=60,70 do wear(o,k/20,.13,.01) end
  local f=o.forecast
  assert(f.wear.shown and not f.wearDue)
  f.cost.tyre=5;o.book={data={pitLoss=20,tyres={}}}
  f.trendN=2;f.trend=.25
  for k=71,76 do wear(o,k/20,.13,.01) end
  assert(not f.wearDue and not o.engineer.screen)
  f.trend=.90
  for k=77,84 do wear(o,k/20,.14,.01) end
  assert(f.wearDue and o.engineer.reason=='Износ шин')
  -- With that same evidence, the chequered flag is now too close.
  for k=376,381 do wear(o,k/20,.14,.01) end
  assert(not f.wearDue and not f.wear.due and not o.engineer.screen)
end
for _,problem in ipairs({'blown','worn'}) do
  local o,l,v=create(3)
  v.wheels[1][problem]=true
  wear(o,.2,problem=='worn' and .78 or .01,.001)
  assert(o.engineer.screen=='offer' and o.engineer.urgent and not o.coach.tip)
end
do
  local o,l,v=create(3)
  cfg.trainerMode=1
  for i=40,49 do wear(o,i/20,.67,.07) end
  assert(o.forecast.wearDue and not o.coach.tip and o.engineer.screen=='offer')
  o.tyreSet=2;E.reset(o)
  s.tyreConsumptionRate=0
  wear(o,3.3,.70,.07)
  assert(not o.forecast.wear and not o.forecast.wearDue and not o.engineer.screen)
end
return 'OK per-car level ranges, timed loads, adaptive reserve, recovery, coach before service and urgent tyres'

-- Synthetic laps with a heavy straight followed by a cheap sector. No
-- dependency on a local circuit, game files, controller or keyboard.
local F=require('fixture')
local L,S,E=require('ch_laps'),require('ch_strategy'),require('ch_engineer')
local Plan=require('ch_setup_plan')
local s,c=F.sim,F.car
s.isSessionStarted=true;s.raceSessionType=3;s.fuelConsumptionRate=1;s.rainWetness=0
s.rainIntensity=0;s.isTimedRace=false;c.fuelPerLap=0
local session={laps=16}
function ac.getSession() return session end
local o,l,v
local function init(fuel,seed,laps)
  session.laps=laps or 16
  local track={start=0,length=4200,hasLine=true,sectors=0}
  l=L.new(s,track)
  l.total=session.laps;l.seed=seed
  v={driver=true,damage={0,0,0,0},wheels={{},{},{},{}},fuel=fuel,tank=64,compoundIndex=1,compound='M'}
  o={started=true,track=track,laps=l,vehicle=v,t=0,profile={type=3,preset={}},
    settings={reserve=.5,warn=false,engineer=true,history=true}}
end
local function tick(k,burn,pit)
  o.t=o.t+1;s.currentSessionTime=o.t*1000
  v.stamp=k*200;v.progress=k%100*.01;v.pitLane=pit;v.pitBox=pit
  v.fuel=v.fuel-burn
  c.lapCount=math.floor(k/100);c.lapTimeMs=(k%100)*200;c.previousLapTimeMs=c.lapCount>0 and 20000 or 0
  L.update(l,v,c,s,o.profile,o.settings,o.t,true)
  S.update(o,s);E.update(o,s,true)
end
local function step(k,rate)
  return k>0 and ((k-1)%100<50 and 1.55 or .45)*rate*.01 or 0
end
-- 16 laps and a half-lap reserve. Never re-use the recorded fuel load.
init(8)
local w={min=0,max=64,value=8,step=1}
local list={FUEL=w}
local sample={burnN=3,burn=2.5}
local function fill() return Plan.fill(o,s,c,list,sample) end
local result=fill()
assert(result.want==42 and result.was==8 and result.source=='tyre' and not result.short)
w.step=4;sample.burn=2.51;assert(fill().want==44)
w.step=1;w.itemValues={8,36,48,64};assert(fill().want==48)
session.laps=32;assert(fill().want==64 and fill().short)
w.itemValues=nil;session.laps=16
w.readOnly=true;assert(not fill());w.readOnly=nil
s.fuelConsumptionRate=0;assert(not fill());s.fuelConsumptionRate=1
s.raceSessionType=1;assert(not fill());s.raceSessionType=3
o.settings.startFuel=false;assert(not fill());o.settings.startFuel=true
o.book={data={startFuel={rate=2.43,n=5,fastest=70000}}}
sample.burnN=1
assert(fill().want==41 and fill().source=='track')
session.durationMinutes=10;session.isTimedRace=true;session.hasAdditionalLap=true
assert(fill().laps==10 and fill().want==26 and fill().timed)
session.isTimedRace=false;session.hasAdditionalLap=false
o.settings.history=false;c.fuelPerLap=2.1;w.value=50
assert(fill().source=='AC' and fill().want==50)
c.fuelPerLap=0
local ini=ac.INIConfig.carData
function ac.INIConfig.carData(i,file)
  if file=='fuel_cons.ini' then
    return {get=function(_,g,key,default)
      if g=='FUEL_EVAL' and key=='KM_PER_LITER' then return 2 end
      return default
    end}
  end
  return ini(i,file)
end
w.value=12;s.fuelConsumptionRate=1.2
assert(fill().source=='model' and fill().want==42)
ac.INIConfig.carData=ini;s.fuelConsumptionRate=1
assert(not fill())
-- A reserve is a target for the fill, not a trigger to pit just to keep
-- the entire reserve. A tyre or repair order must not slip in extra fuel.
for _,seed in ipairs({0,2.5}) do
  init(41,seed>0 and seed or nil)
  for k=0,1599 do
    tick(k,step(k,2.5))
    if k>100 then assert(math.abs(l.rate-2.5)<.001) end
    assert(not o.forecast.raceDue and not o.engineer.screen)
    if k==432 then
      assert(S.fuel(o,{mode=1,lap=6})==0)
      E.open(o);assert(o.engineer.plan.fuel==0)
      E.close(o)
    end
  end
end
-- History gets displaced by a sustained current driving change.
init(43,2.5)
for k=0,300 do tick(k,step(k,k<=160 and 2.5 or 3.2)) end
assert(math.abs(l.rate-3.2)<.01 and o.forecast.raceDue)
assert(o.engineer.plan.fuel>=8 and o.engineer.reason=='Топливо до финиша')
for k=301,462 do tick(k,step(k,2)) end
assert(math.abs(l.rate-2)<.01 and not o.forecast.raceDue)
-- A jump in the tank or a visit cannot masquerade as a huge per-lap cost.
init(15,2.5)
for k=0,170 do tick(k,step(k,2.5)) end
assert(o.forecast.raceDue)
v.fuel=v.fuel+27
tick(171,0,true)
for k=172,205 do tick(k,step(k,2.5));assert(not o.forecast.raceDue and l.rate<2.51) end
v.fuel=v.fuel+3
tick(206,0);assert(not o.forecast.raceDue and not o.engineer.screen)
-- The driver can still make the next stop and must be warned urgently.
init(2.1,2.5)
for k=0,6 do tick(k,step(k,2.5)) end
assert(o.forecast.urgentFuel and o.engineer.screen=='offer' and o.engineer.plan.lap==1)
init(1.8,2.5,1)
tick(50,0)
assert(not o.forecast.raceDue and not o.engineer.screen)
return 'OK grid litres, reserve, timed race, changing pace, service, emergency and final lap'

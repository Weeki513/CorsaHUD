-- One short, deterministic race sequence. Only mock sim data, no driver bindings.
local F=dofile('tests/draw.lua')
local E,H,N,S,L,P=require('ch_engineer'),require('ch_state'),require('ch_notices'),require('ch_settings'),require('ch_layout'),require('ch_paint')
local c,s=F.car,F.sim
s.raceSessionType=3;s.cameraMode=2;s.driveableCameraMode=2
local spinners={}
for i,label in ipairs({'LF','RF','LR','RR'}) do
  c.wheels[i-1].tyreStaticPressure=({18,20,17,20})[i]
  spinners[i]={name='PRESSURE_'..label,min=15,max=45,step=1}
end
function ac.getSetupSpinners() return spinners end
local o=H.new(S.decode('telemetry\t0\naudio\t0'))
local x,y,press=0,0,false
ac.GamepadButton={RightThumb=128};ac.GamepadAxis={RightThumbX=4,RightThumbY=5}
function ac.isGamepadButtonPressed(i,k) assert(k==128);return i==4 and press end
function ac.getGamepadAxisValue(i,k) return i==4 and (k==4 and x or y) or 0 end
local base=ac.INIConfig.carData
function ac.INIConfig.carData(i,name)
  local t=base(i,name)
  local get=t.get
  function t:get(sec,k,d)
    if k=='SHORT_NAME' then return ({FRONT='S',FRONT_1='M',FRONT_2='H',FRONT_3='SS'})[sec] or d end
    return get(self,sec,k,d)
  end
  return t
end
function ac.getTyresLongName(i,j) return ({[0]='Soft','Medium','Hard','Wet'})[j] end
local function tick(dt)
  F.update(o,dt or 35)
  assert(not next(o.failed),table.concat(F.logs,'\n'))
end
local function stick(xx,yy)
  tick();x=xx;y=yy;tick();x=0;y=0;tick()
end
local function click(duration)
  press=true;tick();tick(duration or 35);press=false;tick()
end
tick(40)
local l,v,a=o.laps,o.vehicle,o.engineer
assert(a and not a.screen)
c.wheels[0].suspensionDamage=.002;c.damage[0]=12;tick(150)
assert(not a.screen and not o.susp and not o.bodyAlert and o.vehicle.wheels[1].susp>.001)
c.wheels[0].suspensionDamage=.1;c.damage[0]=34
s.raceFlagType=8;tick(150)
assert(o.susp=='ПЛ' and o.service and a.screen=='offer' and a.plan.susp and a.plan.body==5)
local layout=L.solve(1800,1125,100,8,100,100,'GT',o.settings)
o.layout=layout
assert(layout.row==808 and layout.capacity>=3)
P.use(layout.advisor);require('ch_engineer_view').draw(o)
click(1550);assert(a.screen=='offer' and not a.saved and a.mode==1)
press=true;tick();tick(1250);P.use(layout.advisor);require('ch_engineer_view').draw(o)
tick(1251);assert(a.fired and a.mode==2);tick(500);press=false;tick()
assert(a.screen=='edit' and a.mode==2 and a.plan.body==1 and a.plan.susp)
stick(0,-1);assert(a.cursor==2)
stick(0,-1);assert(a.cursor==3)
stick(1,0);assert(a.plan.fuel==1)
-- First horizontal click in a keep-tyres order must work on its own.
-- Validate the menu target after real pad navigation and across refresh.
for i=4,8 do stick(0,-1) end
assert(a.cursor==8 and a.plan.tyre==0 and E.value(a,8)=='20 PSI')
stick(-1,0)
assert(a.plan.tyre==a.current and E.value(a,8):find('19 PSI') and a.plan.psi[4]==-1)
assert(a.plan.fuel==1 and a.plan.susp and a.plan.body==1)
local target=assert(require('ch_pit_plan').target(o,a,a.plan))
assert(target.replace and target[3]==18 and target[4]==20 and target[5]==17 and target[6]==19)
tick(250)
assert(a.plan.psi[4]==-1 and a.plan.tyre==a.current)
stick(1,0);assert(a.plan.tyre==0 and a.plan.psi[4]==0)
for i=1,4 do stick(0,1) end
stick(1,0);assert(a.plan.tyre==1)
stick(0,-1);stick(-1,0);assert(a.plan.psi[1]==-1)
P.use(layout.advisor);require('ch_engineer_view').draw(o)
click()
assert(a.saved and a.screen=='saved' and l.plan==a.saved.lap and c.fuel==43.5 and c.wheels[0].tyrePressure==26.1)
click();assert(a.screen=='edit')
stick(0,-1);stick(1,0);assert(a.plan.lap==a.saved.lap+1)
click(1600);assert(a.screen=='edit' and l.plan==a.saved.lap and a.plan.lap==a.saved.lap+1)
for i=1,21 do tick(1000) end
assert(not a.screen and l.plan==a.saved.lap)
press=true;tick();assert(a.screen=='edit' and a.plan.lap==a.saved.lap+1)
press=false;tick();assert(a.screen=='edit' and l.plan==a.saved.lap)
E.close(o)
c.engineLifeLeft=0;c.gearboxDamage=1;c.wheels[1].isBlown=true;tick(150)
assert(o.failedPower and o.power and o.susp and o.service)
P.use(layout.notices);N.draw(o);tick(500);P.use(layout.notices);N.draw(o)
tick(255);P.use(layout.notices);N.draw(o)
assert(o.notices[1].start)
c.isInPit=true;tick(160)
assert(not o.engineer.saved and not o.service and not l.plan)
c.isInPit=false;c.wheels[0].suspensionDamage=0;c.wheels[1].isBlown=false;c.damage[0]=0;c.gearboxDamage=0
c.engineLifeLeft=1000;s.raceFlagType=0;tick(160)
assert(not o.susp and not o.power)
c.engineLifeLeft=nil;c.rpm=0;c.gas=.5
for i=1,11 do tick(140) end
assert(o.power=='НЕТ ОБОРОТОВ ДВИГАТЕЛЯ' and not o.failedPower)
c.rpm=2500;c.engineLifeLeft=1000;tick(140)
s.rainWetness=.8;s.rainWater=.2
for i=1,90 do tick(140) end
a=o.engineer
assert(a.screen=='offer' and a.plan.tyre==4)
s.rainWater=0;s.rainWetness=0;tick(150)
E.reset(o)
l.n=4;l.lap=5;l.p=.25;l.rate=3;l.range=4;l.total=10;v.fuel=12;v.tank=100
E.open(o);a=o.engineer
assert(a.plan.lap==7 and a.plan.fuel==7)
E.alternative(o)
-- Mode 2 is identical to the current plan, so one interaction reaches the reserve.
assert(a.mode==3 and a.plan.lap==6 and a.plan.fuel==9)
E.alternative(o);assert(a.mode==4 and not a.saved)
E.alternative(o);assert(a.mode==1 and a.plan.lap==7 and a.plan.fuel==7)
local beeps=0
o.radio={start=function() beeps=beeps+1 end,isPlaying=function() return true end};o.settings.audio=true
N.preview(o);F.advance(220);N.tick(o);N.tick(o)
assert(beeps==1 and F.logs[#F.logs]:find('playing=true',1,true)) -- One playback contains both pulses.
s.raceSessionType=1;tick(35);assert(o.engineer and E.available(o))
s.raceSessionType=3;s.time=0;s.currentSessionTime=0;s.rainWetness=0;c.lapCount=0;c.lapTimeMs=8
tick(10)
assert(o.laps.begin and o.laps.valid and o.laps.histN==1)
c.previousLapTimeMs=96778;c.lapCount=1;c.lapTimeMs=20;tick(40);tick(86)
assert(o.laps.best==96778 and o.laps.previous==96778 and not o.rec.active)
c.lapCutsCount=1;tick(40);c.lapCount=2;c.lapCutsCount=0;c.previousLapTimeMs=83654;tick(40);tick(86)
assert(o.laps.best==96778 and o.laps.previous==83654 and o.laps.previousInvalid)
return 'Race OK: 3 alerts, engine/gearbox and stalled motor, chime, simulated R3 + stick, wet set, fuel, reset'

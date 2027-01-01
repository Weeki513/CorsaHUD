-- Synthetic timing cohorts and a fake AC menu. No game files required.
local F=require('fixture')
local C=require('ch_setup_compare')
local P=require('ch_setup_plan')
local G=require('ch_garage')
local s,c=F.sim,F.car
local function options(str)
  local t={}
  for k,v in str:gmatch('([%w_]+)=([%d%-]+)') do t[k]=tonumber(v) end
  return t
end
local function setup(n)
  return 'FUEL=30;CAMBER_LF='..n..';CAMBER_RF='..n..';ABS=3;TRACTION_CONTROL=2;PRESSURE_LF=16;PRESSURE_RF=16;PRESSURE_LR=16;PRESSURE_RR=16'
end
local q={tyre=1,setup=setup(-20),fuel=25,temp=30,air=22,grip=1,wet=0,tank=50}
local function laps(g,n,times,key,mutate)
  for i,ms in ipairs(times) do
    local b={ms=ms,lap=i,setup=setup(n),tyre=1,temp=29,air=22,wet=0,grip=1,fuel=27-i,
      tc=2,abs=3,psi={19,20,18,19},wear={.03,.03,.04,.04}}
    if mutate then mutate(b,i) end
    C.sample(g,b,q,options,key)
  end
end
local function compare(times,mutate)
  local g={}
  laps(g,-20,{90100,90000,89900},'ch-1-1')
  laps(g,-19,times,'ch-2-1',mutate)
  C.finish(g)
  return g.preset
end
local fast={89400,89500,89600}
local wins=compare(fast)
assert(wins.advantage.delta==500 and wins.advantage.pairs==3 and wins.values.CAMBER_RF==-19)
assert(wins.values.PRESSURE_RF==20 and not wins.values.FUEL)
assert(compare({84000}).values.CAMBER_RF==-20)
assert(compare({89900,89900,90000,89950,90000}).values.CAMBER_LF==-20)
assert(compare({84000,91500,92000}).values.CAMBER_RF==-20)
for _,change in ipairs({
  function(b) b.sensorOnly=true end,function(b) b.unstable=true end,
  function(b) b.changed=true end,function(b) b.temp=40 end,function(b) b.wet=.25 end
}) do assert(compare(fast,change).variants==1) end
for _,change in ipairs({
  function(b) b.ers=2 end,function(b) b.wear[2]=.38 end,
  function(b) b.fuel=8 end,function(b) b.fuel=nil end
}) do
  local v=compare(fast,change)
  assert(v.values.CAMBER_LF==-20 and v.trials[1].pairs==0)
end
assert(compare(fast,function(b,i) b.fuel=i>1 and 10 or 25 end).trials[1].pairs==1)
local package=compare(fast,function(b) b.tc=4 end)
assert(package.values.TRACTION_CONTROL==4 and not package.advantage and #package.trials==0)

local spin,writeCount,openCount,editable,down,x,y
local function add(k,n,lo,hi)
  spin[k]={name=k,min=lo,max=hi,step=1,value=n,defaultValue=n,displayMultiplier=1}
end
local function reset(race)
  s.isInMainMenu=true;s.isWindowForeground=true;s.isSessionStarted=false
  s.raceSessionType=race and 3 or 1;s.rainWetness=0;s.rainIntensity=0;s.isPaused=false
  F.ui.uiHidden=false;c.speedKmh=0;c.compoundIndex=1;c.lapCount=0
  spin={};writeCount=0;openCount=0;editable=not race;down=false;x=0;y=0
  add('FUEL',30,0,100);add('COMPOUND',1,0,2)
  add('ABS',3,0,10);add('TRACTION_CONTROL',2,0,10)
  for _,k in ipairs({'LF','RF','LR','RR'}) do add('PRESSURE_'..k,16,15,40) end
  for _,k in ipairs({'LF','RF'}) do
    add('CAMBER_'..k,-20,-50,0);add('TOE_OUT_'..k,1,0,10)
    spin['CAMBER_'..k].units='deg';spin['CAMBER_'..k].displayMultiplier=.1
  end
  local g={index=1,code='M',n=4,gainN={4,4,4,4},offset={7,6,8,7},
    preset={n=4,ms=90400,mad=120,values=options(setup(-20)),trials={}}}
  g.preset.values.FUEL=nil
  for i,k in ipairs({'LF','RF','LR','RR'}) do g.preset.values['PRESSURE_'..k]=({19,20,18,19})[i] end
  g.preset.values.TOE_OUT_LF=1;g.preset.values.TOE_OUT_RF=1
  local b={query={tyre=1,code='M',targets={26,26,26,26}},data={tyres={['1']=g}}}
  return {settings={enabled=true,engineer=true,history=true,autoSetup=true,tryCompound=true,
    setupTrials=true,telemetry=true},book=b},g
end
ac.GamepadButton={RightThumb=128}
ac.GamepadAxis={RightThumbX=1,RightThumbY=2}
function ac.isGamepadButtonPressed(id,k) return down and id==4 and k==128 end
function ac.getGamepadAxisValue(id,k) return id==4 and (k==1 and x or y) or 0 end
function ac.isSetupAvailableToEdit() return editable end
function ac.tryToOpenRaceMenu(tab) assert(tab=='setup');openCount=openCount+1;return true end
function ac.getSetupSpinners() return spin end
function ac.getSetupSpinnerValue(k) return spin[k].value end
function ac.setSetupSpinnerValue(k,n)
  assert(editable and s.isInMainMenu)
  if k=='FUEL' then
    assert(c.lapCount==0 and c.speedKmh<1 and not s.isOnlineRace and not s.fixedSetup)
    assert(s.raceSessionType==1 or s.raceSessionType==2 or s.raceSessionType==3 and not s.isSessionStarted)
  end
  writeCount=writeCount+1;spin[k].value=n
  if k=='COMPOUND' then c.compoundIndex=n end
  return true
end
local function tick(a,dt,hide)
  F.advance(dt or 40)
  if a.garage and not hide then a.garage.shown=os.preciseClock() end
  G.prepare(a,s,c)
end
local function tap(a)
  tick(a);down=true;tick(a);down=false;tick(a,120)
end
local function stick(a,u,v)
  tick(a);x=u;y=v;tick(a);x=0;y=0;tick(a)
end
local a,g=reset(true)
tick(a);assert(a.garage.choice and #a.garage.offer.groups==0 and openCount==0)
tap(a)
assert(openCount==1 and a.garage.opening and writeCount==0)
editable=true;tick(a);assert(writeCount==4 and not a.garage.confirmed)
tick(a,120);assert(a.garage.confirmed and spin.PRESSURE_RR.value==19)
stick(a,-1,0);tap(a);tick(a,120)
assert(a.garage.returned and spin.PRESSURE_RR.value==16 and spin.FUEL.value==30)
a=reset(true);tick(a);tap(a);tick(a,2100);editable=true;tick(a)
assert(writeCount==0 and a.garage.failed)
a=reset(true);tick(a);tap(a);editable=true;spin.FUEL.value=10;tick(a)
assert(writeCount==0 and a.setupDone)
a=reset(false);tick(a);stick(a,1,0)
assert(a.garage.choice.trial and a.garage.choice.sign==1)
stick(a,0,-1);tap(a);tick(a,120)
assert(spin.CAMBER_RF.value==-21 and spin.CAMBER_LF.value==-21 and spin.TOE_OUT_RF.value==1)
a=reset(false);spin.CAMBER_RF.readOnly=true;tick(a);stick(a,1,0);tap(a);tick(a,120)
assert(spin.TOE_OUT_RF.value==2 and spin.TOE_OUT_LF.value==2 and spin.CAMBER_LF.value==-20)
a=reset(false);spin.CAMBER_RF.step=0;tick(a);assert(#a.garage.offer.groups==1)
a=reset(false);s.rainWetness=.3;tick(a);assert(#a.garage.offer.groups==0)
a=reset(false);a.settings.telemetry=false;tick(a);assert(#a.garage.offer.groups==0)
a=reset(false);a.settings.history=false;tick(a);assert(#a.garage.choice.edits==0)
a=reset(false);tick(a);down=true;tick(a);down=false;tick(a);assert(writeCount==0)
down=true;tick(a);tick(a,1100);down=false;tick(a);assert(writeCount==0)
down=true;tick(a);s.isWindowForeground=false;down=false;tick(a);assert(writeCount==0)
a=reset(false);tick(a);down=true;tick(a,500,true);down=false;tick(a);assert(writeCount==0)
a=reset(false);tick(a);tap(a);spin.PRESSURE_LF.value=16;tick(a,1500)
assert(a.garage.failed and spin.PRESSURE_RR.value==16)
a=reset(false);tick(a);tap(a);spin.PRESSURE_RF.value=22;tick(a,1500)
assert(a.garage.failed and spin.PRESSURE_RF.value==22 and spin.PRESSURE_RR.value==16)
a=reset(false);tick(a);s.isInMainMenu=false;s.isSessionStarted=true;tick(a)
s.isInMainMenu=true;tap(a);assert(a.setupDone and writeCount==0)
a,g=reset(false);g.preset=nil;g.gainN={2,1,2,2}
g.scatter={.2,0,.6,.2};g.gain={7,6,8,9.8}
local p=P.build(a,s,c,spin)
assert(p.psi=='17 / 16 / 16 / 16' and #p.groups==0)
g.gainN={0,0,0,0}
a.book.data.axlePrior={front={gain=6.4,n=5},rear={gain=9,n=4}}
assert(P.build(a,s,c,spin).psi=='18 / 18 / 17 / 17')
spin.PRESSURE_LF.value=22;assert(P.build(a,s,c,spin).psi=='22 / 18 / 17 / 17')
a,g=reset(false)
local read=ac.INIConfig.carData
function ac.INIConfig.carData(i,n)
  if n~='tyres.ini' then return read(i,n) end
  return {get=function(_,section,key,d)
    if key=='SHORT_NAME' then return section=='FRONT' and 'S' or 'M' end
    if key=='NAME' then return 'Dry slick' end
    return d
  end}
end
g.index=0;g.code='S';g.preset=nil
a.book.data.tyres={['0']=g}
assert(P.build(a,s,c,spin).idx==1)
g.preset={n=1,ms=90000,mad=0,values={}}
g.n=1;assert(P.build(a,s,c,spin).idx==1)
g.n=2;assert(P.build(a,s,c,spin).idx==0)
a.settings.tryCompound=false;assert(P.build(a,s,c,spin).idx==1)
a.settings.tryCompound=true;s.raceSessionType=3;assert(P.build(a,s,c,spin).idx==0)
s.raceSessionType=1;s.rainIntensity=.5;assert(P.build(a,s,c,spin).idx==1)
-- Clean laps qualify the compound independently of the PSI estimator.
s.raceSessionType=3;s.rainIntensity=0
g.gainN=nil;g.preset.eligible=2
assert(P.build(a,s,c,spin).idx==0)
ac.INIConfig.carData=read
function ac.getSession() return {laps=14} end
s.fuelConsumptionRate=1;c.fuelPerLap=0
local Check=require('ch_setup_check')
local function race()
  local a,g=reset(true)
  a.settings.reserve=.5
  g.burn=2.7;g.burnN=4
  add('ENGINE_LIMITER',100,95,105)
  g.preset.values.ENGINE_LIMITER=97
  g.preset.values.ABS=5;g.preset.values.TRACTION_CONTROL=4
  for _,k in ipairs({'LF','RF'}) do
    add('SPRING_RATE_'..k,120,90,140);g.preset.values['SPRING_RATE_'..k]=125
  end
  return a
end
-- A restart can expose motion carried over from the previous run before
-- the first stationary frame. Never dismiss the new offer for that pulse.
a=race();c.speedKmh=6;tick(a);assert(not a.setupDone)
c.speedKmh=0;tick(a);assert(a.garage.choice.fuel.want==40)
c.speedKmh=3;tick(a);c.speedKmh=0;tick(a)
tap(a);assert(openCount==1);editable=true;tick(a);tick(a,120)
assert(a.garage.confirmed and spin.FUEL.value==40 and a.startCheck.changed==10)
assert(spin.ENGINE_LIMITER.value==97 and spin.ABS.value==5 and spin.TRACTION_CONTROL.value==4)
assert(spin.SPRING_RATE_LF.value==125 and spin.SPRING_RATE_RF.value==125)
stick(a,-1,0);tap(a);tick(a,120)
assert(a.garage.returned and not a.startCheck and spin.FUEL.value==30 and spin.ABS.value==3)
-- If all values already match there is still a visible readback. Verify
-- physical sensor disagreement is retried then explicitly reported.
for _,wrong in ipairs({true,false}) do
  a=race()
  for _,v in ipairs(P.build(a,s,c,spin).edits) do spin[v.k].value=v.want end
  tick(a);tap(a);tick(a,130)
  assert(a.garage.confirmed and a.startCheck and openCount==0 and writeCount==0)
  c.wheels={}
  for i,k in ipairs({'LF','RF','LR','RR'}) do c.wheels[i-1]={tyreStaticPressure=spin['PRESSURE_'..k].value} end
  c.absModes=12;c.absMode=5;c.tractionControlModes=8;c.tractionControlMode=4
  c.fuel=30;a.t=.3;Check.grid(a,c);assert(a.startCheck and not a.setupNotice)
  c.fuel=wrong and 30 or 39.95
  a.t=1.6;Check.grid(a,c);assert(a.setupNotice.ok==not wrong and not a.startCheck)
end
-- Changing one field while the prompt is visible must preserve it, with
-- fresh consent for everything else. No asymmetric spring pair.
a=race();tick(a);spin.FUEL.value=43;spin.SPRING_RATE_RF.value=122;tick(a,500);tick(a,500)
assert(not a.setupDone and a.garage.choice and not a.garage.choice.fuel)
tap(a);editable=true;tick(a);tick(a,120)
assert(a.garage.confirmed and spin.FUEL.value==43 and spin.ABS.value==5)
assert(spin.SPRING_RATE_RF.value==122 and spin.SPRING_RATE_LF.value==120)
-- In a timed garage AC has already started the clock before the car moves.
-- Refresh a shrinking load on screen; only R3 can actually write it.
function ac.getSession() return {durationMinutes=10,laps=0} end
local function timed(kind)
  local x,h=reset(false)
  x.settings.practiceFuel=true;x.settings.qualifyingFuel=true;x.settings.adaptiveFuel=true
  s.raceSessionType=kind;s.isSessionStarted=true;s.sessionTimeLeft=575000
  h.burn=2.6;h.burnN=8;h.spread=.02;h.fast={ms=92000}
  return x
end
for kind=1,2 do
  a=timed(kind);a.session=kind-1;a.t=0;c.speedKmh=5;tick(a)
  assert(not a.setupDone and writeCount==0)
  c.speedKmh=0;tick(a)
  c.speedKmh=3;tick(a);assert(not a.setupDone and not a.garage.active)
  c.speedKmh=0;tick(a)
  assert(a.garage.choice.fuel.want==19 and writeCount==0)
  s.sessionTimeLeft=524000;tick(a)
  assert(a.garage.choice.fuel.want==16 and writeCount==0)
  tap(a);tick(a,150)
  assert(a.garage.confirmed and spin.FUEL.value==16 and a.startCheck.load.want==16)
  stick(a,-1,0);tap(a);tick(a,120)
  assert(a.garage.returned and spin.FUEL.value==30)
  a=timed(kind);tick(a);spin.FUEL.value=22;tick(a,500);tick(a,500)
  assert(a.garage.choice and not a.garage.choice.fuel)
  tap(a);tick(a,140);assert(spin.FUEL.value==22)
  a=timed(kind);tick(a);c.lapCount=1
  local ok=G.apply(s,{{k='FUEL',was=30,want=5,refuel=true}})
  assert(not ok and writeCount==0)
end
return 'OK matched pairs, controls, setup consent, grid tab, undo, trials, aborted writes, history and first estimates'

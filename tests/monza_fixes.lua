local F=require('fixture')
local G=require('ch_garage')
package.loaded.ch_paint={} -- no paint calls in the routing test
local N=require('ch_native')
local Notify=require('ch_notices')
local M=require('ch_messages')
local R=require('ch_reference')
local c,s=F.car,F.sim
local spin={}
local function add(key,n,lo,hi)
  spin[key]={name=key,value=n,min=lo,max=hi,step=1,displayMultiplier=1}
end
add('FUEL',30,1,120);add('COMPOUND',1,0,3)
add('CAMBER_LF',-14,-40,0);add('TRACTION_CONTROL',2,0,10);add('ABS',3,0,10)
for _,k in ipairs({'LF','RF','LR','RR'}) do add('PRESSURE_'..k,16,15,48) end
function ac.getSetupSpinners() return spin end
function ac.isSetupAvailableToEdit() return true end
function ac.setSetupSpinnerValue(k,v) spin[k].value=v;return true end
function ac.getSetupSpinnerValue(k) return spin[k].value end
s.isInMainMenu=true;s.isWindowForeground=true;c.speedKmh=0;c.lapCount=0
local down=false
ac.GamepadButton={RightThumb=128}
function ac.isGamepadButtonPressed(id,key) return down and id==4 and key==128 end
local function tap(a)
  a.garage.shown=os.preciseClock()
  G.prepare(a,s,c)
  down=true;G.prepare(a,s,c)
  s.time=s.time+115
  down=false;G.prepare(a,s,c)
  s.time=s.time+120;G.prepare(a,s,c)
end
local function setup()
  local g={code='M',fast={setup={FUEL=22,COMPOUND=0,CAMBER_LF=-16},abs=8,tc=1,psi={16,16,16,16}},
    gainN={5,5,4,3},offset={7,6,8,7}}
  g.preset={values={CAMBER_LF=-16},n=3,ms=98001,mad=100}
  local b={query={tyre=1,code='M',targets={26,26,26,26}},data={tyres={['1']=g}}}
  return {settings={enabled=true,engineer=true,history=true,autoSetup=true},book=b}
end
local a=setup()
G.prepare(a,s,c)
assert(not a.setupDone and a.garage.choice and not a.garage.undo and spin.PRESSURE_LF.value==16)
tap(a)
assert(a.garage.confirmed and #a.garage.undo==5)
assert(a.garage.initialPSI=='19 / 20 / 18 / 19' and spin.CAMBER_LF.value==-16)
assert(spin.FUEL.value==30 and spin.COMPOUND.value==1 and spin.ABS.value==3 and spin.TRACTION_CONTROL.value==2)
assert(G.apply(s,a.garage.undo,true))
G.prepare(a,s,c);assert(spin.CAMBER_LF.value==-14 and spin.PRESSURE_LF.value==16)
a=setup();a.book.data.tyres['1'].preset=nil
G.prepare(a,s,c);tap(a)
assert(#a.garage.undo==4 and spin.CAMBER_LF.value==-14 and a.garage.initialPSI=='19 / 20 / 18 / 19')
assert(G.apply(s,a.garage.undo,true))
a=setup();a.book.loading=true;G.prepare(a,s,c)
spin.PRESSURE_RF.value=21;a.book.loading=nil;G.prepare(a,s,c)
assert(a.setupDone and not a.garage.undo and spin.PRESSURE_RF.value==21 and spin.PRESSURE_LF.value==16)
for _,key in ipairs({'fixedSetup','isOnlineRace','isReplayActive'}) do
  s[key]=true;a=setup();G.prepare(a,s,c);s[key]=false
  assert(a.setupDone and spin.PRESSURE_RF.value==21)
end
a=setup();c.speedKmh=10;G.prepare(a,s,c)
assert(a.setupDone and spin.PRESSURE_RF.value==21)
local calls={}
function ac.redirectFuelWarningIndicator(on) calls[#calls+1]=on end
local n=N.new()
local v={fuel=4,driver=true,wheels={{supported=true,heat=1},{},{},{}},compoundIndex=1}
local o={settings={clean=true,fuel=true,enabled=true,engineer=true,warn=true},vehicle=v,failed={},profile={type=1},started=true,t=1}
N.tick(n,o);N.tick(n,o)
o.failed.fuel=true;N.tick(n,o)
o.failed.fuel=nil;N.tick(n,o)
o.settings.clean=false;N.tick(n,o)
assert(#calls==4 and calls[1] and not calls[2] and calls[3] and not calls[4])
o.settings.health=true;o.stint={low=15,high=0}
Notify.update(o);o.t=2.1;Notify.update(o)
assert(o.notices[5].mask==0 and o.notices[2].mask==1)
o.notices[2].start=2.1;o.t=7.5;Notify.update(o)
assert(o.notices[2].start)
o.t=7.65;Notify.update(o);assert(not o.notices[2].start)
local View=require('ch_engineer_view')
o.forecast={practiceDue=true,visit=4};o.engineer={screen='offer'}
assert(not View.hasStatus(o,nil))
o.engineer.screen='edit'
assert(not View.hasStatus(o,{stage='cleared',leftLane=true,untilTime=50}))
assert(View.hasStatus(o,{check=true,litres=22,visit=3}))
assert(View.hasStatus(o,{failed=true,litres=22}))
o.engineer.screen=nil;assert(View.hasStatus(o,nil))
local msg=M.stop({tyres={{code='M'}},plan={body=5,fuel=25,tyre=1,psi={3,4,2,3}}})
assert(msg.id=='pit.offer' and msg.compound=='M' and msg.psi[2]==4 and msg.repairs=='кузов')
assert(M.advice('ABS').short and not M.advice('pressure').short and M.coachSeconds==10.5)
local trace={}
for i=1,1500 do trace[i]=i*71+math.floor(i/7) end
local packed=R.pack(trace)
assert(#packed<1600 and R.unpack(packed,trace[1500])[1177]==trace[1177])
assert(not R.unpack(packed:sub(2),trace[1500]))
local t={}
for i=1,200 do t[i]=i*505 end
assert(R.unpack(t,t[200])==t)
t[148]=false
assert(not R.unpack(t,t[200]))
return 'OK confirmed garage and undo, manual/online guards, fuel icon, PSI muted, heat lifespan, messages and references'

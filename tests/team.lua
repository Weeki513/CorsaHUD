-- Small deterministic coverage of the decisions with the largest cost of a
-- mistake. Uses the recorder itself for the clean-lap archive exercise.
local F=require('fixture')
local H,S,A,E,T,O,G,Plan=require('ch_state'),require('ch_settings'),require('ch_archive'),require('ch_engineer'),require('ch_stint'),require('ch_order'),require('ch_garage'),require('ch_pit_plan')
local c,s=F.car,F.sim
local function present(k) return {name=k,value=-13,min=-40,max=4,step=1} end
local spin={CAMBER_RF=present('CAMBER_RF'),CAMBER_LF=present('CAMBER_LF')}
local Pressure=require('ch_pressure')
for _,key in ipairs({'LF','RF','LR','RR'}) do
  local k='PRESSURE_'..key
  spin[k]={name=k,min=15,max=48,step=1,value=17,displayMultiplier=1}
end
local grid=Pressure.grid(spin.PRESSURE_LF)
assert(Pressure.estimate(grid,16,25.3,26)==1 and Pressure.estimate(grid,16,23.6,26)==2)
assert(Pressure.estimate(grid,16,23.49,26,nil,2)==2)
assert(not Pressure.estimate(nil,16,23,26) and not Pressure.estimate(grid,16,28,26))
assert(Pressure.estimate(grid,16,23,26,1.5)==2)
assert(O.supported(1) and O.supported(3) and not O.supported(2))
do
  local ini=ac.INIConfig.carData
  local a={vehicle={compoundIndex=0},t=0}
  function ac.getSetupSpinners() return {} end
  function ac.INIConfig.carData(_,file)
    assert(file=='setup.ini')
    return {get=function(_,k,v,d)
      if k~='PRESSURE_RR' then return d end
      return ({MIN=12,MAX=24,STEP=2})[v] or d
    end}
  end
  local grids=Pressure.limits(a)
  assert(not grids[1] and grids[4].step==2 and Pressure.check(grids[4],20,-2))
  assert(not Pressure.check(grids[4],20,-1) and not Pressure.check(grids[4],12,-2))
  function ac.getSetupSpinners() return spin end
  a.t=6
  assert(Pressure.limits(a)==grids and grids[4].step==1 and grids[1])
  ac.INIConfig.carData=ini
end
function ac.getSetupSpinners() return spin end
function ac.isSetupAvailableToEdit() return true end
function ac.setSetupSpinnerValue(k,v) if F.denySetup==k then return false end;spin[k].value=v;return true end
function ac.getSetupSpinnerValue(k) return spin[k].value end
local edits={{k='CAMBER_LF',was=-13,want=-15},{k='CAMBER_RF',was=-13,want=-15}}
assert(not G.apply(s,edits))
s.isInMainMenu=true;c.speedKmh=0
F.denySetup='CAMBER_RF'
assert(not G.apply(s,edits) and spin.CAMBER_LF.value==-13)
F.denySetup=nil
local old=assert(G.apply(s,edits))
assert(spin.CAMBER_LF.value==-15 and G.apply(s,old,true) and spin.CAMBER_LF.value==-13)
s.isInMainMenu=false;c.speedKmh=100
s.roadTemperature=32;s.ambientTemperature=24;s.rainWetness=0;s.roadGrip=1
s.raceSessionType=1
local o=H.new(S.decode('audio\t0'))
for i=0,3 do c.wheels[i].tyreStaticPressure=17;c.wheels[i].load=2200 end
F.update(o,50)
for i=1,4 do
  local w=o.vehicle.wheels[i]
  w.band={lo=77,hi=97};w.target=26;w.core=i==1 and 68 or 85;w.psi=i==1 and 24 or 26
end
local lapClock=0
local function time(seconds)
  for i=1,seconds*5 do
    lapClock=lapClock+.2/36;o.laps.n=math.floor(lapClock);o.laps.p=lapClock%1
    o.t=o.t+.2;T.update(o)
  end
end
time(60);assert(o.stint.correct==0)
time(33);assert(o.stint.correct==0)
time(27);assert(o.stint.cold==1 and o.stint.correct==1 and o.stint[1].delta==2)
E.update(o,s,true)
local a=o.engineer
assert(a.screen=='offer' and a.reason=='Давление шин' and not a.saved)
assert(a.plan.tyre==a.current and a.plan.psi[1]==2 and a.plan.psi[2]==0 and a.plan.fuel==0)
-- A simultaneous repair must not displace a confirmed pressure change.
o.vehicle.damage[1]=37;o.damage={bm=1,sm=0}
E.reset(o);E.open(o)
local offer=o.engineer
assert(offer.plan.body==5 and offer.plan.tyre==offer.current and offer.plan.psi[1]==2)
E.alternative(o)
assert(offer.plan.tyre==0 or offer.plan.mode==4)
o.vehicle.damage[1]=0;o.damage=nil
o.vehicle.wheels[1].psi=28;time(90);assert(o.stint[1].delta==-2)
o.vehicle.wheels[1].band=nil;time(1);assert(not o.stint[1].delta)
o.vehicle.pitLane=true;time(1);assert(not o.stint)
H.finish(o)
o=H.new(S.decode('audio\t0'))
c.timestamp=0
for lap=0,5 do
  local ms=({[0]=21000,20100,20000,20200,17800,22000})[lap]
  for i=0,99 do
    c.lapCount=lap;c.lapTimeMs=math.floor(ms*i/100)
    c.splinePosition=.0024999029+.01*i
    c.isLapValid=lap~=4;c.isLastLapValid=lap~=5
    c.fuel=40-1.5*(lap+.01*i)
    if i==0 then c.previousLapTimeMs=F.prev or 0 end
    F.update(o,ms/100)
  end
  F.prev=ms
end
H.finish(o)
local config={path='doc/CorsaHUD/telemetry',car=c.model,track=F.track,layout=F.layout,length=s.trackLengthM,
  patch='0.2.5',temp=30,tyre=1,code='M',fuelRate=1,wearRate=1}
local out=A.collect(config);local g=out.tyres['1']
assert(g and g.fast and g.stable,'empty book '..out.n..' '..out.bad)
assert(g.fast.ms==20000 and math.abs(g.stable.ms-20100)<.01 and g.fast.setup.CAMBER_LF==-13)
assert(math.abs(g.burn-1.5)<.03)
config.temp=50;assert(A.collect(config).n==0);config.temp=30;config.track='other';assert(A.collect(config).total==0)
-- New captures have both a raw pulse and a classified event. An isolated
-- underfloor signal does not disqualify a clean lap. Missing evidence,
-- a real contact or an AC cut still exclude that lap from the archive.
do
  local function replay(kind,cut)
    local t=A.new()
    local function point(lap,i)
      local touch=lap==1 and i==35
      local row={row=lap*100+i,stampMs=lap*20000+i*200,segment=1,lap=lap,lapMs=i*200,progress=i*.01,
        prevMs=20000,prevValid=1,valid=touch and cut and 0 or 1,pit=0,box=0,tyreSet=2,compound=1,compoundCode='M',
        speed=142,contact=touch and 1 or 0,impact=kind}
      for _,k in ipairs({'FL','FR','RL','RR'}) do
        row[k..'_coldPSI']=16;row[k..'_psi']=25;row[k..'_coreC']=80
      end
      if not touch then row.impact=nil end
      A.observe(t,row)
    end
    for i=0,99 do point(1,i) end
    point(2,0);point(2,1)
    local b=t.laps[1]
    return b and not b.sensorOnly and b.trace
  end
  assert(replay(0,false) and not replay(0,true) and not replay(1,false) and not replay(nil,false))
end
local plan={tyre=1,fuel=3,psi={1,0,0,0},susp=true,body=1,engine=true}
local target=assert(Plan.target(o,{tyres={{code='S',id=0},{code='M',id=1}}},plan))
local raw={0,'NONE',17,17,17,17,'NO','NO','NO',cursor=0,preset=1}
local state={}
for _=1,20 do
  local sample={}
  for k,v in pairs(raw) do sample[k]=v end
  local seq=assert(Plan.next(target,sample,state))
  if seq=='' then break end
  for dir in seq:gmatch('.') do
    if dir=='D' then raw.cursor=raw.cursor+1
    elseif dir=='U' then raw.cursor=raw.cursor-1
    elseif raw.cursor==2 then raw[2]='S'
    elseif raw.cursor>=7 then raw[raw.cursor]='YES'
    else raw[raw.cursor]=raw[raw.cursor]+(dir=='R' and 1 or -1) end
  end
end
assert(Plan.match(target,raw) and raw[1]==3 and raw[3]==18 and raw[4]==17)
state={before=raw,cursor=1}
assert(not Plan.next(target,raw,state))
o.profile.type=3;s.raceSessionType=3;s.isOnlineRace=true
O.submit(o,{tyres={}},plan);assert(not o.order.active and o.order.stage=='local')
s.isOnlineRace=false;s.isWindowForeground=false
O.submit(o,{tyres={}},plan);assert(not o.order.active)
return 'OK single cold wheel, independent hot deficit and setup grid, setup rollback, history, invalid laps, menu and interlocks'

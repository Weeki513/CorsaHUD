-- Regression scenarios from SLS GT3 Practice. All game inputs are local fixtures.
local F=dofile('tests/draw.lua')
local H,Settings,L=require('ch_state'),require('ch_settings'),require('ch_laps')
local O,E,V=require('ch_order'),require('ch_engineer'),require('ch_engineer_view')
local T,S,P=require('ch_stint'),require('ch_strategy'),require('ch_pressure')
local N,Paint,Coach=require('ch_notices'),require('ch_paint'),require('ch_coach')
local Trail,Guide=require('ch_trail'),require('ch_ghost')
local s,c=F.sim,F.car
local function close(a,b) assert(math.abs(a-b)<.0001,tostring(a)..' vs '..tostring(b)) end
local function service(scenario)
  local j={target={16,'NONE',16,16,16,16,'YES','YES','NO',body=5},stage='matched',check=true}
  local v={driver=true,compound='M',compoundIndex=1,wheels={{susp=0},{susp=0},{susp=.0203},{susp=0}},
    damage={0,45,39,0},fuel=14.4,speed=9.6,pitLane=true,pitBox=true}
  local o={t=1,vehicle=v,settings={warn=false},order=j,inMenu=j,tyreSet=1,laneCheck={done=true}}
  local function step(t) o.t=t;O.update(o,s,true) end
  step(1);v.pitBox=false;v.speed=0
  step(2);assert(not j.arrive and j.check)
  if scenario~='drive' then
    v.fuel=30.4;step(4);assert(j.arrive and j.check)
    v.damage[2]=0;v.damage[3]=0
    if scenario=='all' then v.wheels[3].susp=0 end
    step(40);step(42)
  end
  v.speed=45;v.pitLane=false
  step(43);step(45)
  assert(j.closed and not j.check and not o.inMenu)
  return j.stage
end
assert(service('all')=='verified')
assert(service('dolly')=='partial')
assert(service('drive')=='missed')

-- A cut in S1, nested cut inside S2, fresh S3. The old loss never carries.
do
  local laps=L.new(s,{start=0,hasLine=true,sectors=3})
  laps.personal={ms=100000,trace={25000,50000,75000,100000}}
  local sim={isSessionStarted=true,lapSplits={[0]=0,[1]=.3,[2]=.6}}
  local car={isUserControlled=true,lapCount=1,isLapValid=false,lapCutsCount=1,currentSector=0}
  local v={driver=true,speed=160}
  local function sample(p,ms,sec)
    car.currentSector=sec;car.lapTimeMs=ms;v.progress=p;v.stamp=ms
    L.update(laps,v,car,sim,{preset={}}, {},ms/1000,false)
  end
  sample(.297,31700,0);laps.begin=true
  sample(.299,31900,0);sample(.301,32100,1)
  assert(laps.deltaSector==2 and laps.cut and not laps.valid)
  close(laps.delta,0)
  sample(.304,32350,1);close(laps.delta,-.05)
  car.lapCutsCount=2;sample(.306,32550,1)
  assert(not laps.delta and not laps.deltaSector)
  for j=1,145 do sample(.306+j*.002,32550+208*j,1) end
  sample(.599,62800,1);sample(.601,63000,2)
  assert(laps.deltaSector==3 and not laps.valid);close(laps.delta,0)
  v.contact=true;sample(.603,63200,2);assert(not laps.delta)
  v.contact=false;sample(.605,63400,2);assert(not laps.delta)
  assert(not laps.best and laps.personal.ms==100000)
end

do
  local g={gainN={8},offset={7},scatter={.8}}
  local grid={min=15,max=36,step=1}
  assert(not P.personal(g,1,grid,16,26))
  g.scatter[1]=.22
  assert(P.personal(g,1,grid,16,26)==19)
  assert(P.personal(g,1,grid,18,25.56)==18)
  function ac.getSetupSpinners()
    local a={}
    for _,k in ipairs({'LF','RF','LR','RR'}) do
      a[#a+1]={name='PRESSURE_'..k,value=18,min=15,max=48,step=1,displayMultiplier=1}
    end
    return a
  end
  local o=H.new(Settings.decode('telemetry\t0\naudio\t0'))
  F.update(o,50)
  local v=o.vehicle
  for i,w in ipairs(v.wheels) do
    w.band={lo=77,hi=97};w.target=26;w.core=87;w.psi=i==3 and 27.2 or 26;w.static=18
  end
  for i=1,680 do
    o.laps.n=math.floor(i/220);o.laps.p=(i%220)/220
    o.t=o.t+.2;T.update(o)
  end
  assert(o.stint[3].delta==-1)
  v.wheels[3].susp=.0203;o.t=o.t+.2;T.update(o)
  assert(o.stint.correct==0 and o.stint[3].phase=='damage' and not o.stint[3].delta)
  v.damage[2]=45;v.damage[3]=39;o.damage={bm=6,sm=0}
  E.reset(o);E.open(o,'offer')
  local a=o.engineer
  assert(a.plan.body==5 and a.plan.susp and a.plan.tyre==0)
  assert(a.expires-o.t==20)
  o.layout=require('ch_layout').solve(1800,1125,100,8,100,100,'GT',o.settings)
  local lengths={}
  local line=Paint.line
  Paint.line=function(x,y,z,u,col,w)
    if w==1.8 then lengths[#lengths+1]=z-x end
  end
  local function render()
    Paint.use(o.layout.advisor);V.draw(o);return lengths[#lengths]
  end
  close(render(),410);o.t=o.t+10;close(render(),205)
  E.close(o);E.open(o);assert(a.screen=='edit')
  close(render(),410);o.t=o.t+15;close(render(),102.5)
  E.move(o,0,1);close(render(),410)
  Paint.line=line
  v.pitLane=true;o.t=o.t+.2;T.update(o);assert(not o.stint)
end

-- Off by default. Lead cap affects playback only, never the recorded PB.
do
  local cfg=Settings.decode('')
  assert(not cfg.ghost and cfg.ghostLimit==5)
  local r={segment=1}
  local l={valid=true,begin=true,n=4}
  local c0={position=vec3()}
  local b={segment=1,lap=4,ms=20000,tyre=1,code='M',trace={5000,10000,15000,20000}}
  for i=0,399 do
    l.ms=i*50;c0.position=vec3(i*.5,2,i*.025)
    Trail.sample(r,l,c0)
  end
  l.n=5;l.ms=0;Trail.sample(r,l,c0);Trail.attach(r,b)
  local line=Trail.decode(b.trail,b.ms)
  assert(line and line.n==599 and not line.ground and #b.trail<3400)
  local x,y,z=Trail.sampleAt(line,10450)
  close(x,104.5);close(y,2);assert(math.abs(z-5.225)<.008)
  assert(not Trail.decode(b.trail:sub(1,-60),b.ms))
  assert(not Trail.decode('Xgarbage',b.ms))
  local ref=L.referenceAt({personal=b},.5)
  assert(ref==10000)
  for _,at in ipairs({0,300,500,1500}) do
    for delta=-5000,5000,20 do
      local t=Trail.clock(ref+delta,ref,at)
      assert(t==ref+(at==0 and delta or math.min(at,delta)))
    end
  end
  local o={settings=cfg,vehicle={driver=true},guide={node={setVisible=function(self,v) assert(not v) end,dispose=function() end},shown=true}}
  Guide.update(o,s,c0);assert(not o.guide)
  cfg.ghost=true
  Guide.update(o,{carsCount=2,raceSessionType=1},c0);assert(not o.guide)
  Guide.update(o,{carsCount=1,raceSessionType=3},c0);assert(not o.guide)
  Guide.update(o,{carsCount=1,raceSessionType=1,isReplayActive=true},c0);assert(not o.guide)
  local invalid={segment=1}
  l.ms=0;l.n=6;Trail.sample(invalid,l,c0)
  l.ms=500;Trail.sample(invalid,l,c0)
  assert(invalid.recordPath.bad)
end

-- 10 ms ABS pulses can occur between the 7 Hz tyre checks. A popup that is
-- shown at entry must remain visible through the corner, without repeating.
do
  local v={driver=true,wheels={{},{},{},{}},speed=128,abs=3,brake=0,gas=0}
  local o={t=0,vehicle=v,tyreSet=1,profile={type=1},settings=Settings.decode(''),started=true}
  o.layout=require('ch_layout').solve(1800,1125,100,8,100,100,'GT',o.settings)
  local sim={wheels={}}
  Coach.update(o,sim,true)
  for i=1,3100 do
    o.t=i*.01;v.brake=i<=500 and .9 or 0;sim.absInAction=i<=500 and i%5<2
    Coach.update(o,sim,i%14==0)
  end
  local d=o.coach
  assert(d.tip and d.tip.id=='ABS')
  close(d.tip.args.count,2);close(d.tip.args.total,5);close(d.tip.args.active,2)
  local played=0
  local play=N.play
  N.play=function(_,two,reason) assert(not two and reason=='coach-ABS');played=played+1 end
  local function render() Paint.use(o.layout.advisor);V.draw(o) end
  render();render();assert(played==1)
  v.brake=1;o.t=31.1;Coach.update(o,sim,true);assert(not d.hidden and d.tip);render()
  v.brake=0;o.t=31.2;Coach.update(o,sim,true)
  o.t=32.5;Coach.update(o,sim,true);assert(not d.hidden);render()
  assert(played==1)
  o.t=d.untilTime+.1;Coach.update(o,sim,true);assert(not d.tip)
  N.play=play
  local t={metres=4500,seconds=230}
  o.stint=t;o.track={length=2000};o.tyreSet=2
  for i=1,4 do
    t[i]={byLap=true,meanCore=i<=2 and 66 or 87,phase=i<=2 and 'cold' or 'ready'}
    v.wheels[i].band={lo=77,hi=97}
  end
  for i=1,670 do o.t=o.t+.1;Coach.update(o,sim,true) end
  assert(d.tip and d.tip.id=='coldAxle' and d.tip.short=='Передние ещё холодные')
  o.settings.audio=false;render()
  for i=1,1850 do o.t=o.t+.1;Coach.update(o,sim,true); assert(not d.tip or d.tip.announced) end
end
do
  local Tyres=require('ch_tyres')
  local cfg,api=ac.INIConfig.carData,ac.DataLUT11
  ac.INIConfig.carData=function()
    return {get=function(_,section,key,default)
      local code=section:find('_1',1,true) and 'M' or section:find('_2',1,true) and 'W' or 'S'
      if section=='FRONT_3' then return default end
      if key=='NAME' then return ({M='Medium',S='Soft',W='Wet'})[code] end
      if key=='SHORT_NAME' then return code end
      if key=='PERFORMANCE_CURVE' then return code..'.lut' end
      return default
    end}
  end
  ac.DataLUT11={carData=function(_,path)
    return {bounds=function() return vec2(0,0),vec2(200,1) end,
      get=function() return ({['M.lut']=.965,['S.lut']=.99,['W.lut']=1})[path] end}
  end}
  local g={index=1,code='M',coreN=3,typicalCore={69,62,77,70}}
  local proposal=Tyres.trial(g,0)
  assert(proposal and proposal.code=='S' and not Tyres.trial(g,.2))
  g.coreN=2;assert(not Tyres.trial(g,0))
  ac.INIConfig.carData=cfg;ac.DataLUT11=api
end
return 'OK Monza · delayed service, partial, drive-through, suspension, confidence, sector restarts, timed UI, sounds, cold axle, ghost and lead cap'

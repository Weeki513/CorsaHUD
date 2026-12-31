package.path="./src/CorsaHUD/?.lua;./tests/?.lua;"..package.path
local F=require('fixture')
local U,S,P,H,G,V,L,T,R=require('ch_utils'),require('ch_settings'),require('ch_profiles'),require('ch_state'),require('ch_grid'),require('ch_vehicle'),require('ch_laps'),require('ch_track'),require('ch_record')
local s,c=F.sim,F.car
function checkCore()
  assert(U.short('Кириллица',4)=='Кири')
  assert(not U.num(0/0) and not U.num(math.huge) and U.num(0)==0)
  assert(P.classify('f1_2020_haas')=='F1')
  assert(P.classify('ks_porsche_911_gt3_rs')=='Touring')
  assert(P.classify('ks_porsche_911_gt3_r_2016')=='GT3')
  assert(P.classify('mclaren_mp412c_gt3')=='GT3')
  assert(P.classify('ks_mclaren_f1_gtr')=='GT3')
  assert(P.classify('ks_praga_r1')=='GT3')
  assert(P.classify('bmw_m3_e30_drift')=='Drift')
  assert(P.classify('new_mod',{'#Drift'})=='Drift')
  assert(P.classify('another',{'singleseater'})=='F1')
  local q=S.decode('size\t800\nmirror\tbroken\nbad row\ncar\tbad\tgarbage\tRace\t0\n')
  assert(q.size==100 and q.mirror and q.cars.bad.mode=='Race' and not q.cars.bad.profile)
  q.clean=false;q.telemetry=false;q.map=2;q.size=86;q.cars[c.model]={profile='F1',mode='Race',shift=6700}
  assert(S.save(q))
  local settings=S.load()
  assert(not settings.clean and settings.cars[c.model].profile=='F1' and settings.cars[c.model].shift==6700)
  local o=H.new(settings)
  F.update(o)
  assert(o.profile.profile=='F1' and o.profile.mode=='Race' and o.vehicle.shift==6700)
  local m=o.track
  assert(m.closed and m.hasLine and m.length and T.inZone(m,0.99) and T.inZone(m,0.015) and not T.inZone(m,0.1))
  assert(#T.reduce(m,0.34)<m.n)
  assert(o.visible and o.vehicle.cap.tc and o.vehicle.cap.abs and not o.vehicle.cap.ers and not o.vehicle.cap.drs)
  assert(o.vehicle.wheels[1].inside==92 and o.vehicle.wheels[4].outside==82)
  F.torque=0
  c.kersLoad=0/0;c.kersCurrentKJ=200;c.kersMaxKJ=0;c.drsAvailable=true;c.wheels[0].tyreWear=-1
  c.absModes=0;c.absInAction=true;c.tractionControlModes=0;c.tractionControlInAction=true
  c.handbrake=1
  s.currentSessionIndex=1
  F.update(o)
  assert(not o.vehicle.cap.hand and not o.vehicle.cap.drs and not o.vehicle.used and not o.vehicle.wheels[1].wear)
  assert(not o.vehicle.tcActive and not o.vehicle.absActive)
  c.drsPresent=true;c.kersPresent=true;c.kersMaxKJ=4000;c.kersCharge=0.89
  F.update(o)
  assert(o.vehicle.used==0.05 and o.vehicle.charge==0.89 and o.vehicle.drsAllowed and not o.vehicle.drsOpen)
  c.collisionDepth=0.001;c.collisionPosition=vec3(-0.94,0,1.51);c.collidedWith=4
  F.update(o);assert(o.vehicle.hitEvent and o.vehicle.hx>0.9 and o.vehicle.hz<0)
  c.damage[3]=3.25;F.update(o)
  assert(not o.vehicle.hitEvent and o.vehicle.hits[1].damage)
  c.collisionDepth=0;F.update(o);assert(o.vehicle.hx==nil and o.vehicle.contact==false)
  c.collisionDepth=0.0009;F.update(o);assert(o.vehicle.hitEvent and not o.vehicle.hits[2].damage)
  c.collisionDepth=0;c.damage[3]=0;F.update(o);assert(not o.vehicle.hitEvent and o.vehicle.gain==0)
  o.settings.cars[c.model]={};H.configure(o);F.update(o)
  assert(o.profile.profile=='GT3' and o.profile.mode=='Practice' and o.vehicle.cap.ers)
  local r=F.add(1);r.position=vec3(3,0,-2);r.velocity=vec3(0,0,24)
  F.update(o,100)
  assert(o.grid.nearN==1 and o.grid.near[1].lx==-3 and o.grid.near[1].lz==2)
  r.position.y=6;F.update(o,100);assert(o.grid.nearN==0)
  r.position.y=0;r.isHidingLabels=true;F.update(o,100);assert(o.grid.nearN==0)
  r.isHidingLabels=false;r.isConnected=false;F.update(o,100);assert(o.grid.nearN==0)
  s.isPaused=true;F.update(o);assert(not o.visible)
  s.isPaused=false;s.isReplayActive=true;F.update(o);assert(not o.visible and not o.rec.active)
  s.isReplayActive=false;s.raceSessionType=3;F.update(o)
  assert(o.profile.mode=='Race' and o.laps.total==10)
  s.raceSessionType=6;F.spline=false;F.sim.trackLengthM=0;F.sim.lapSplits={[0]=0,[1]=0}
  F.files['testtrack/map.png']=string.rep(' ',1)..'PNG'..string.rep(' ',12)..string.char(0,0,1,109,0,0,1,94)
  F.update(o)
  assert(o.profile.profile=='Drift' and o.profile.mode=='Practice' and not o.track.hasLine and not o.laps.delta)
  assert(o.track.w==365*1.3 and o.track.h==350*1.3)
  return true
end
function checkPits()
  local r={pits=0}
  local function visit(sec,lane,box,speed,finished)
    c.isInPitlane=lane;c.isInPit=box;c.speedKmh=speed
    G.pits(r,c,sec,true,finished)
  end
  visit(0,true,true,0);visit(5,true,false,15);visit(8,false,false,80)
  visit(10,true,false,80);visit(15,true,true,64);visit(18,true,false,50);visit(22,false,false,80)
  assert(r.pits==0)
  visit(53,true,false,87);visit(69.47,true,true,80);visit(69.65,true,true,0.01);visit(70.1,true,true,0.02)
  visit(70.93,true,false,12);visit(76.7,false,false,80)
  assert(r.pits==1)
  visit(80,true,false,88);visit(82,true,true,0);visit(83,true,true,0)
  c.resetCounter=1
  visit(85,true,false,12);visit(86,false,false,80);visit(120,true,true,0,true);visit(125,false,false,80)
  assert(r.pits==1)
  local a={absolute=1.6,gate=60,gates={[52]=52},times={[52]=32.15}}
  local b={absolute=1.5,gate=52,gates={[52]=52},times={[52]=32.65}}
  assert(G.interval(a,b)=='+0.500')
  b.absolute=0.3;assert(G.interval(a,b)=='+1L')
  b.absolute=1.5;b.times[52]=1/0;assert(not G.interval(a,b))
  b.times[52]=0;assert(not G.interval(a,b))
  return true
end
function checkGrid()
  -- Explicitly check the 18 m custom range with eight occupied slots.
  local h=H.new(S.decode('range\t18'))
  s.raceSessionType=3;s.isSessionStarted=false
  for i=1,31 do
    local q=F.add(i)
    q.position.z=i*2+0.1
  end
  F.update(h)
  assert(h.grid.nearN==8 and #h.grid.rows==32)
  for i=1,8 do assert(h.grid.near[i].id==i) end
  F.cars[9].position=vec3(0,0,-17.2)
  F.cars[10].position=vec3(17.2,0,0)
  F.cars[11].position=vec3(-17.1,0,0)
  F.update(h,100)
  local shown={}
  for i=1,h.grid.nearN do
    local q=h.grid.near[i]
    shown[q.id]=true
    if i>1 then assert(h.grid.near[i-1].orderGap<=q.orderGap) end
  end
  assert(shown[1] and shown[9] and shown[10] and shown[11])
  for i=9,11 do F.cars[i].position=vec3(0,0,i*2+.1) end
  F.cars[2].position.z=-1
  F.update(h,20)
  assert(h.grid.near[1].id==2)
  for i=0,31 do F.cars[i].racePosition=32-i end
  s.isSessionStarted=true;F.update(h,250)
  assert(h.grid.rank==32 and h.grid.first==26 and h.grid.rows[32].id==0)
  assert(h.grid.rows[32].delta==-31)
  F.cars[4].isHidingLabels=true;F.cars[15].racePosition=1;F.cars[2].racePosition=0
  F.update(h,260)
  assert(#h.grid.rows==31 and not h.grid.cars[4])
  local ids={}
  for _,q in ipairs(h.grid.rows) do assert(not ids[q.id]);ids[q.id]=true end
  s.carsCount=3;F.update(h)
  assert(#h.grid.rows==3 and not h.grid.cars[5] and h.grid.nearN==2)
  F.cars[1].position.y=6;F.cars[2].position.z=1000
  F.update(h,120);assert(h.grid.nearN==0)
  s.carsCount=1;F.update(h);assert(#h.grid.rows==1)
  return true
end
function checkMap()
  ui={}
  local Map=require('ch_map')
  local Road=require('ch_road')
  function ac.getTrackAISplineSides(p) return vec2(2.25,7.87) end
  local m={x={0,0,0},z={-10,0,10},length=30,n=3,minX=-50,minZ=-140,w=100,h=280}
  local b=Road.section(m,2)
  assert(b.valid and b.lx==2.25 and b.rx==-7.87 and math.abs(b.width-10.12)<.00001)
  local v={position=vec3(1,0,8),lookX=0,lookZ=1}
  local a=Map.geometry({},m)
  Map.camera(a,m,v,1,0,42)
  assert(a.q==0 and a.home>0)
  local x,y=a.dx,a.dy
  Map.camera(a,m,v,2,1,42)
  Map.camera(a,m,v,2,1.24,42)
  assert(math.abs(a.q-.5)<.001)
  Map.camera(a,m,v,2,1.5,42)
  assert(a.q==1 and math.abs(a.scale-196/42)<.000001)
  local px=a.dx+v.position.x*a.cos-v.position.z*a.sin
  local py=a.dy+v.position.x*a.sin+v.position.z*a.cos
  assert(math.abs(px-149)<.00001 and math.abs(py-111)<.00001)
  assert(a.cos<0 and math.abs(a.sin)<.00001)
  for i=1,20 do
    v.lookX=math.sin(i);v.lookZ=math.cos(i)
    Map.camera(a,m,v,2,1.5+.01*i,42)
  end
  Map.camera(a,m,v,1,2,42)
  v.position.x=30
  Map.camera(a,m,v,1,2.5,42)
  assert(a.q==0 and a.dx==x and a.dy==y)
  ac.getTrackAISplineSides=nil
  assert(not Road.section(m,3).valid)
  return true
end
function checkRace()
  local r=F.add(1);s.raceSessionType=3;s.isSessionStarted=false
  c.racePosition=2;r.racePosition=1;r.position.z=40
  local h=H.new(S.decode(''))
  F.update(h)
  assert(h.grid.rank==2 and not h.grid.rows[2].gap)
  s.isSessionStarted=true
  for i=1,80 do
    c.lapTimeMs=i*100;r.lapTimeMs=i*100
    c.splinePosition=i*0.002+0.01;r.splinePosition=c.splinePosition+0.012
    F.update(h,100)
  end
  assert(h.grid.rows[2].gap=='+0.600',tostring(h.grid.rows[2].gap))
  assert(not h.laps.rate and h.laps.remaining and not h.laps.margin and h.rec.active and not h.rec.extError)
  c.racePosition=1;r.racePosition=2;F.update(h,300)
  assert(h.grid.rows[1].delta==1 and h.grid.rows[2].delta==-1)
  return true
end
function checkRecord()
  local o=H.new(S.decode(''))
  local all=0
  for n=0,3 do
    local duration=n==2 and 42000 or 40000
    for ms=0,(n==3 and 1600 or duration-50),50 do
      c.lapCount=n;c.lapTimeMs=ms;c.splinePosition=(s.lapSplits[0]+ms/duration)%1
      c.previousLapTimeMs=n==3 and 42000 or n>0 and 40000 or 0
      c.bestLapTimeMs=n>0 and 40000 or 0
      c.speedKmh=100+40*math.sin(ms/duration*math.pi*4)
      c.fuel=50-2.5*(n+ms/duration)
      F.update(o,50);all=all+1
      H.update(o,s)
      if n==2 and ms==21000 then
        assert(o.laps.reference and o.laps.reference.duration==40000)
        assert(math.abs(o.laps.delta-1)<0.01,tostring(o.laps.delta))
      end
    end
  end
  assert(o.laps.previousGood and o.rec.rows==all and math.abs(o.laps.rate-2.5)<0.0001)
  assert(o.laps.histN>=100)
  H.finish(o)
  local chunks=0
  for p,q in pairs(F.files) do
    if p:find('/telemetry/',1,true) then
      assert(q:find('#end\t%d+\n$'));chunks=chunks+1
    end
  end
  assert(chunks>30)
  return all
end
function checkDisks(which)
  local opts=S.decode('')
  local o=H.new(opts)
  if which=='queue' then F.block=true end
  if which=='denied' then F.denied=true end
  if which=='online' then s.isOnlineRace=true end
  if which=='replay' then s.isReplayActive=true end
  if which=='ai' then c.isUserControlled=false;c.isAIControlled=true end
  if which=='aiDebug' then opts.debugAI=true;c.isUserControlled=false;c.isAIControlled=true end
  if which=='limit' then opts.maxMB=0.00001 end
  if which=='race' then s.raceSessionType=3 end
  for i=1,320 do c.lapTimeMs=i*50;F.update(o,50) end
  if which=='queue' or which=='denied' or which=='limit' then
    assert(o.rec.error and not o.rec.active and o.visible and #F.queue<=3,which)
  elseif which=='race' then assert(o.rec.active and o.rec.rows>0 and o.rec.ext.count>0 and not o.rec.extError)
  elseif which=='aiDebug' then assert(o.rec.active and o.rec.ai and not o.laps.valid)
  else assert(not o.rec.active and o.rec.rows==0,which) end
  return true
end
return F

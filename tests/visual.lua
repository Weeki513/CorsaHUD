-- Offline adapter: run the actual overlay, stream primitives into a local canvas.
-- All driver and timing data in this visual fixture are illustrative.
local F=require('fixture')
local Clearance=require('ch_clearance')
local noop=function() end
local add=emit
local showMirror=true
ui={pushDWriteFont=noop,popDWriteFont=noop,pushACFont=noop,popACFont=noop}
script={}
function ui.transparentWindow(_,_,_,_,_,cb) cb() end
function ui.drawVirtualMirror(a,b) if showMirror then add('mirror',a.x,a.y,b.x,b.y) end;return showMirror end
function ui.drawRectFilled(a,b,c,r) add('rect',a.x,a.y,b.x,b.y,c,r,0) end
function ui.drawRect(a,b,c,r,_,w) add('rect',a.x,a.y,b.x,b.y,c,r,w) end
function ui.drawCircleFilled(a,r,c) add('circle',a.x,a.y,r,c,0) end
function ui.drawCircle(a,r,c,_,w) add('circle',a.x,a.y,r,c,w) end
function ui.drawTriangleFilled(a,b,c,col) add('poly',col,a.x,a.y,b.x,b.y,c.x,c.y) end
function ui.drawQuadFilled(a,b,c,d,col) add('poly',col,a.x,a.y,b.x,b.y,c.x,c.y,d.x,d.y) end
function ui.drawLine(a,b,c,w) add('line',a.x,a.y,b.x,b.y,c,w) end
function ui.isImageReady() return true end
function ui.beginTextureShade(src) add('mask',src) end
function ui.endTextureShade(a,b) add('unmask',a.x,a.y,b.x,b.y) end
function ui.drawImage(src,a,b,col) add('sprite',src,a.x,a.y,b.x,a.y,a.x,b.y,col) end
function ui.drawImageQuad(src,a,b,c,d,col) add('sprite',src,a.x,a.y,b.x,b.y,d.x,d.y,col) end
function ui.pathFillConvex(c) add('fill',c) end
function ui.pathLineTo(a) add('path',a.x,a.y) end
function ui.pathArcTo(p,r,a,b) add('arc',p.x,p.y,r,a,b) end
function ui.pathStroke(c,close,w) add('stroke',c,close,w) end
function ui.pathClear() add('clear') end
function ui.pushClipRect(a,b) add('clip',a.x,a.y,b.x,b.y) end
function ui.popClipRect() add('restore') end
function ui.dwriteDrawTextClipped(s,f,a,b,h,_,_,c) add('type',s,f,a.x,a.y,b.x,b.y,h,c) end
local x,y
function ui.setCursor(p) x,y=p.x,p.y end
function ui.acText(s,size,_,c) add('digits',s,x,y,size.x,size.y,c) end
function ac.redirectVirtualMirror() end
function ac.redirectDamageDisplayer() end
function ac.getAppWindows()return {} end
local H=require('ch_state')
local new=H.new
local o
H.new=function(...) o=new(...);return o end
local names={'Driver One','Driver Lane','Driver Moss','Driver Reed','Driver Vega','Driver Park','Driver Smith'}
for i=0,19 do
  local c=i==0 and F.car or F.add(i)
  c.name=names[i+1] or 'Driver '..(i+1)
  c.racePosition=i==0 and 4 or i<4 and i or i+1
  c.position=vec3(45+i*5,0,40)
  c.compoundIndex=(i==1 or i==3 or i==4) and 1 or 0
end
if sampleTrack then
  F.sim.trackLengthM=courseLength
  function ac.getTrackAISplineSides(p) return vec2(sampleSides(p)) end
  function ac.trackProgressToWorldCoordinateTo(p,out) out.x,out.z=sampleTrack(p);out.y=0 end
end
F.session.laps=18
-- CSP arrays are zero-based but report the element count. A sentinel lets
-- the ordinary Lua table behave the same way for the three timing sectors.
F.sim.lapSplits={[0]=0,[1]=.33,[2]=.67,[3]=false}
dofile('src/CorsaHUD/CorsaHUD.lua')
local function setup(id,mode,w,h,option)
  local race=mode=='Race'
  F.ui.windowSize=vec2(w,h)
  F.sim.raceSessionType=race and 3 or 1
  F.sim.cameraMode=option.cameraMode
  F.sim.driveableCameraMode=option.driveableCameraMode
  F.sim.sessionTimeLeft=option.sessionTimeLeft
  F.callbacks.onSessionStart()
  local c=F.car
  local f=id:find('f1_')~=nil or id=='ks_ferrari_sf70h'
  local drift=id:find('drift')~=nil
  local gt=id=='mercedes_sls_gt3'
  F.torque=drift and 1600 or 0
  F.auto=f and 11950 or drift and 7800 or gt and 6900 or 6400
  c.model=id;c.isUserControlled=true
  c.speedLimiter=80
  c.brakeBias=f and .565 or gt and .67 or drift and .75 or .70;c.rpmLimiter=f and 14500 or drift and 8000 or 7000
  c.gas=.81;c.steer=option.steer or 47;c.tractionControlModes=gt and 8 or 0;c.absModes=gt and 8 or drift and 1 or 0;c.absMode=drift and 1 or 3
  c.drsPresent=f;c.drsAvailable=f;c.kersPresent=f
  c.kersCharge=.72;c.kersInput=.74;c.kersMaxKJ=6100;c.kersCurrentKJ=option.kersKJ or 1380
  c.gear=f and 6 or 3;c.speedKmh=f and 268 or 137;c.rpm=f and 11840 or 5930
  c.maxFuel=92;c.fuel=18.4;c.fuelPerLap=2.39;c.lapCount=8;c.lapTimeMs=83405
  c.currentSector=2;c.currentSplits={[0]=44183,[1]=36202}
  c.bestSplits={[0]=44272,[1]=36123}
  c.previousLapTimeMs=112375;c.bestLapTimeMs=110182
  c.splinePosition=option.progress or .375
  c.aabbSize=vec3(1.98,1.2,f and 5.4 or 4.55)
  if sampleTrack then
    local x,z,fx,fz=sampleTrack(c.splinePosition)
    local left,right=sampleSides(c.splinePosition)
    local bias=(left-right)*.5-(option.lateral or 0)
    c.position.x=x+fz*bias;c.position.z=z-fx*bias
    local angle=math.rad(option.yaw or 0)
    fx,fz=fx*math.cos(angle)-fz*math.sin(angle),fz*math.cos(angle)+fx*math.sin(angle)
    c.look.x=fx;c.look.z=fz;c.side.x=fz;c.side.z=-fx
  end
  for j=0,3 do
    local a=c.wheels[j]
    a.tyreCoreTemperature=({90,91,97,93})[j+1]
    a.tyreWear=id=='an_honda_civic_tcr' and -1 or ({.12,.11,.16,.13})[j+1]
    a.tyreInsideTemperature=({91,89,104,97})[j+1]
    a.tyreMiddleTemperature=({88,93,109,92})[j+1]
    a.tyreOutsideTemperature=({86,87,117,87})[j+1]
    a.tyrePressure=f and 22.6 or 26.3
  end
  for i=1,19 do
    local other=F.cars[i];other.model=id
    other.lapCount=8;other.splinePosition=(c.splinePosition+(other.racePosition-4)*-.035)%1
    if sampleTrack then
      other.position.x,other.position.z=sampleTrack(other.splinePosition)
      other.look.x=c.look.x;other.look.z=c.look.z
    end
  end
  local cfg=o.settings
  cfg.f1RowDrop=option.before and 0 or 130;cfg.f1RadarDrop=option.before and 0 or 75
  cfg.engineerAlpha=70
  cfg.size=100;cfg.typeSize=option.typeSize or 100;cfg.density=option.density or 100
  cfg.edge=8;cfg.map=option.map or 2;cfg.zoneNumbers=option.numbers;cfg.alpha=option.alpha or 78
  showMirror=not option.noMirror
  F.advance(20);script.update(.02)
  assert(o.visible,table.concat(F.logs,' '))
  local v,g,l=o.vehicle,o.grid,o.laps
  for i,t in ipairs(v.wheels) do
    t.target=22.6+(f and 0 or 3.7)
    t.band={lo=80,hi=103}
    local readings=option.readings and option.readings[i]
    if readings then
      t.inside,t.middle,t.outside=readings[1],readings[2],readings[3]
      t.core,t.psi,t.wear=readings[4],readings[5],readings[6]
    end
    require('ch_tyres').update(t)
  end
  l.best=option.cleanBest
  if option.invalid then
    l.cut=true;l.previousInvalid=true;l.previous=option.previous or 225479;l.lap=3;l.ms=110013
  end
  l.tyreLife=option.tyreLife;l.limiting=3
  if not option.invalid then l.delta=-.284 end
  v.speeding=false
  v.raceFlag=option.flag or 0
  require('ch_notices').capture(o)
  if option.hit then
    v.damage[1]=22;v.damage[4]=14
    v.hits={{x=-.98,z=.12,damage=false,kind='car',with=5,time=o.t-.24}};v.hitIndex=1;v.carHit=v.hits[1]
  end
  v.frontDisc=468;v.rearDisc=415;v.hasDiscs=not f and not option.noDiscs
  if option.strategy then
    local E=require('ch_engineer')
    o.settings.audio=false
    l.rate=2.39;l.range=v.fuel/l.rate;l.remaining=l.total-l.n-l.p;l.margin=v.fuel-l.rate*(l.remaining+.5);l.nextLabel=0
    l.splits[3]={ms=31990,current=false}
    v.wheels[1].susp=.08
    v.damage[1]=34
    if option.strategy=='broken' then
      v.engine=0;v.gear=0;v.speed=0;v.rpm=0;v.gas=.7;v.drsAllowed=false;o.noRPM=o.t-1.45
      v.wheels[2].susp=.12
    end
    if option.pit then v.pitActive=true;v.pitLimit=80;v.speed=80 end
    v.wheels[1].version=v.wheels[1].version+1
    require('ch_damage').sample(o,c)
    local notices=require('ch_notices')
    notices.update(o)
    if option.strategy~='broken' then
      E.open(o,option.strategy)
      if option.strategy=='edit' then
        local a=o.engineer
        a.cursor=4
        if #a.tyres>0 then E.move(o,1,0) end
        a.cursor=5
        E.move(o,-1,0)
        a.pressed=os.preciseClock()-1.52
      end
    end
  end
  v.frontLoad=61;v.traction=1
  v.slip=25;v.combo=4
  for i,r in ipairs(g.rows) do
    r.gap=({'LEAD','+2.367','+0.614','+0.284','+1.079','+1.396','+1.684'})[i]
    r.gapIsTime=i>1 and i<=7
    r.validPits=true;r.pits=(i==5) and 1 or 0
    r.delta=i==4 and 2 or i==6 and -1 or 0
  end
  l.histN=151;l.histIndex=151;l.gasSkip={};l.brakeSkip={}
  for i=1,151 do
    local t=(i-1)/30
    l.history[1][i]=o.t-5+t
    l.history[2][i]=math.max(0,math.min(1,math.sin(t*1.6+1.3)*.9+.36))
    l.history[3][i]=math.max(0,math.min(1,1.5-math.abs(t-1.81)*2.65))*.84
  end
  g.nearN=0
  local function near(x,z,fx,fz,closing)
    g.nearN=g.nearN+1
    local id=({4,2,3,5})[g.nearN]
    local other=F.cars[id]
    local r=g.cars[id]
    other.position.x=c.position.x-c.side.x*x-c.look.x*z
    other.position.z=c.position.z-c.side.z*x-c.look.z*z
    r.x=other.position.x;r.z=other.position.z
    other.look.x=-c.side.x*(fx or 0)-c.look.x*(fz or -1)
    other.look.z=-c.side.z*(fx or 0)-c.look.z*(fz or -1)
    local gap=Clearance.distance(Clearance.prepare(g,c,0,o.t),Clearance.prepare(r,other,id,o.t),
      x,z,fx or 0,fz or -1)
    g.near[g.nearN]={id=id,clearance=gap,lx=x,lz=z,fx=fx or 0,fz=fz or -1,ds=x*x+z*z,width=1.98,length=f and 5.4 or 4.55,closing=closing or 0}
  end
  if option.radar==4 then near(2.52,0);near(0,-5.702);near(-1.8,10)
  elseif option.radar==5 then near(2.52,0);near(-.6,8.5)
  elseif option.radar==3 then near(-2,15.5)
  elseif option.radar==1 then near(1,-6.5)
  elseif option.radar==2 then
    near(2.52,.2,.08,-.997);near(-3.3,1.2,-.08,-.997);near(.7,-7.2);near(-.9,8.4,.08,-.99,10)
  end
end
function screen(id,mode,w,h,option)
  setup(id,mode,w,h,option)
  script.overlay(.02)
  for k in pairs(o.failed) do error('Failed '..k..' '..table.concat(F.logs,' ')) end
end
function currentLayout() return o.layout end
function sample(id,numbers,hits)
  local P=require('ch_paint')
  local health=require('ch_health')
  if not o.profile then setup(id,'Race',1600,1000,{}) end
  o.profile.id=id;o.settings.zoneNumbers=numbers
  local v=o.vehicle
  v.damage=hits and {1,0,0,24} or {}
  v.hits=hits and {{x=-.97,z=.05,damage=false,time=o.t-.32}} or {}
  v.hitIndex=#v.hits
  for i=1,4 do
    local w=v.wheels[i]
    w.wear=id=='an_honda_civic_tcr' and nil or .1+.01*i
    if id=='an_honda_civic_tcr' then w.wear=nil end
    w.version=w.version+1
  end
  local rect=require('ch_layout').solve(1600,1000,100,8,100,100).health
  rect.x=0;rect.y=0;rect.k=1
  o.layout={health=rect}
  P.begin(78)
  P.use(o.layout.health)
  health.draw(o)
  if hits then health.events(o) end
  P.finish()
end

-- README plate. Only generated telemetry and drawing commands enter this fixture.
function previewWidgets()
  setup('mercedes_sls_gt3','Race',1800,1125,{radar=2,alpha=76,readings={
    {101,96,91,94,26.3,.11},{90,87,82,85,26.2,.09},
    {96,94,90,93,27.5,.13},{78,76,73,79,25,.10}
  }})
  local P=require('ch_paint')
  local l=require('ch_layout').solve(1800,1125,100,8,100,100,'GT',o.settings)
  o.layout=l
  o.settings.audio=false
  o.laps.rate=2.39;o.laps.range=7.7;o.laps.margin=1.7;o.laps.remaining=9;o.laps.targetLap=16
  o.laps.nextLabel=0
  o.trainer={tip={title='S2  ·  Лесмо 1  ·  +0,4 с',short='Плавнее открывай газ',id='traction',loss=400},untilTime=o.t+7}
  local function at(key,module,x,y,k)
    local b=l[key]
    b.x=x;b.y=y;b.k=k
    P.use(b)
    require('ch_'..module).draw(o)
  end
  P.begin(76)
  at('drive','drive',44,134,.91)
  at('fuel','fuel',44,274,1)
  at('radar','radar',493,103,1.21)
  at('health','health',864,106,.94)
  at('advisor','engineer_view',864,283-323*.94,.94)
  P.finish()
end

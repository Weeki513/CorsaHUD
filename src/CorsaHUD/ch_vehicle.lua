-- Convert the current CSP car to the small snapshot read by every view.
local U=require('ch_utils')
local P=require('ch_profiles')
local num,clamp,unit=U.num,U.clamp,U.unit
local min,max,abs,atan2=math.min,math.max,math.abs,math.atan2
local Tyres=require('ch_tyres')
local V={}
local function wheel()
  return {supported=false}
end
function V.new(c)
  return {wheels={wheel(),wheel(),wheel(),wheel()}, damage={},hits={},hitIndex=0,
    systems=P.loadSystems(c),nr=0,cap={},tcEnd=0,absEnd=0,limEnd=0,
    lastHit=false, damageEnd=0, nextContact=0, lastWith=-99}
end
function V.clear(v)
  v.hits={};v.hitIndex=0;v.carHit=nil;v.nextTyres=nil;v.lastHit=false;v.lastWith=-99;v.nextContact=0
  v.tcEnd=0;v.absEnd=0;v.limEnd=0;v.damageEnd=0;v.damage={}
  v.gain=nil;v.hitEvent=nil;v.slip=nil;v.sideSlip=nil;v.hasRun=nil;v.engine=nil
end
function V.tyres(v,c,s)
  local j=num(c.compoundIndex,0,255)
  if v.compoundIndex~=j or not v.compound then
    v.compoundIndex=j
    v.compound=U.tyre(0,j)
    v.target=P.targets(v.systems,j)
  end
  v.wearAvailable=false
  local mask=0
  for i=1,4 do
    local a=c.wheels[i-1]
    local w=v.wheels[i]
    w.version=(w.version or 0)+1
    if a then
      w.core=num(a.tyreCoreTemperature,-60,750)
      w.inside=num(a.tyreInsideTemperature,-60,1200)
      w.middle=num(a.tyreMiddleTemperature,-60,1200)
      w.outside=num(a.tyreOutsideTemperature,-60,1200)
      w.opt=num(a.tyreOptimumTemperature,5,500)
      w.psi=num(a.tyrePressure,0,170)
      w.static=num(a.tyreStaticPressure,.01,170);w.virtualKM=num(a.tyreVirtualKM,0)
      w.target=v.target and (i<=2 and v.target.front or i>2 and v.target.rear or nil)
      w.band=v.target and (i<=2 and v.target.frontBand or i>2 and v.target.rearBand or nil)
      w.limitKM=v.target and (i<=2 and v.target.frontKM or i>2 and v.target.rearKM or nil)
      w.wear=(s.tyreConsumptionRate~=0) and num(a.tyreWear,0,1) or nil
      w.susp=num(a.suspensionDamage,0)
      w.toe=num(a.toeIn);w.camber=num(a.camber)
      w.disc=num(a.discTemperature,0.1,1800)
      w.load=num(a.load,0,200000);w.slipRatio=num(a.slipRatio,-100,100)
      w.blown=a.isBlown==true
      w.supported=(w.core~=nil or w.psi~=nil or w.middle~=nil)
      if w.wear~=nil then v.wearAvailable=true end
    else
      w.core=nil;w.inside=nil;w.middle=nil;w.outside=nil;w.opt=nil
      w.psi=nil;w.static=nil;w.virtualKM=nil;w.target=nil;w.band=nil;w.wear=nil
      w.supported=false;w.disc=nil;w.load=nil;w.slipRatio=nil;w.blown=false;w.susp=nil;w.toe=nil;w.camber=nil end
    Tyres.update(w)
    mask=mask*8+(w.supported and 1 or 0)+(w.blown and 2 or 0)+(w.supported and w.wear and 4 or 0)
  end
  v.tyreMask=mask
  local fl,fr,rl,rr=v.wheels[1],v.wheels[2],v.wheels[3],v.wheels[4]
  v.frontLoad=nil
  if fl.load and fr.load and rl.load and rr.load then
    local load=fl.load+fr.load+rl.load+rr.load
    if load>100 then v.frontLoad=100*(fl.load+fr.load)/load end
  end
  v.frontDisc=fl.disc and fr.disc and max(fl.disc,fr.disc) or nil
  v.rearDisc=rl.disc and rr.disc and max(rl.disc,rr.disc) or nil
  -- A static ambient value on a car without a brake heat model must not create a new gauge.
  if v.frontDisc and v.rearDisc then
    v.discBase=v.discBase or v.frontDisc+v.rearDisc
    if abs(v.frontDisc+v.rearDisc-v.discBase)>2 then v.hasDiscs=true end
  end
end
-- The collision channel also fires when the floor scrapes the road.
-- On CSP 3249, track = 0, no participant = -1, other vehicle = index + 1.
-- Require a second, live, physically close car. Never infer an impact from
-- braking, suspension travel, a damage delta or a proximity query by itself.
local function vehiclePair(c,s,other)
  if not other or other<=0 or (s.carsCount or 0)<2 then return false end
  local j=other-1
  if j<1 or j>=s.carsCount then return false end
  local r=ac.getCar(j)
  if not r or not r.isActive or r.isConnected==false then return false end
  local p,q=c.position,r.position
  if not p or not q then return false end
  local dx,dy,dz=p.x-q.x,p.y-q.y,p.z-q.z
  local len1=c.aabbSize and num(c.aabbSize.z,.6,12) or 5
  local len2=r.aabbSize and num(r.aabbSize.z,.6,12) or 5
  if abs(dy)>2.8 or dx*dx+dz*dz>((len1+len2)*.5+1.15)^2 then return false end
  return true
end
local function contacts(v,c,s,t)
  local gain=0
  local d=c.damage
  for i=1,4 do
    local value=d and num(d[i-1],0)
    local prev=v.damage[i]
    if value and prev and value>prev then gain=gain+value-prev end
    v.damage[i]=value
  end
  v.gain=gain
  if gain>0.001 then v.damageEnd=t+1.3 end
  local life=num(c.engineLifeLeft,nil,1000)
  -- Some damage models cross zero in one step. Ignore an initial negative sentinel.
  if life and life<0 then life=(v.engine~=nil and life~=-1) and 0 or nil end
  v.engine=life
  v.gearbox=num(c.gearboxDamage,0,1)
  local depth=num(c.collisionDepth,0.000001)
  local other=c.collidedWith
  local active=depth~=nil
  local fresh=active and (not v.lastHit or other~=v.lastWith)
  v.hitEvent=fresh
  if not active or fresh then v.contactBody=false end
  v.contact=active
  v.contactDepth=depth
  v.hx,v.hz=nil,nil
  if active then
    local p=c.collisionPosition
    local box,center=c.aabbSize,c.aabbCenter
    if p and box and num(p.x) and num(p.z) and num(box.x,0.25) and num(box.z,0.5) then
      -- Vehicle frame X is left, Z is forward. Normalized values here are screen-oriented.
      local x=clamp(-2*(p.x-(center and num(center.x) or 0))/box.x,-1,1)
      local z=clamp(-2*(p.z-(center and num(center.z) or 0))/box.z,-1,1)
      v.hx,v.hz=x,z
      if fresh or t>=v.nextContact then
        v.hitIndex=v.hitIndex%5+1
        local h=v.hits[v.hitIndex] or {}
        if v.carHit==h then v.carHit=nil end
        h.x,h.z,h.time,h.depth,h.with,h.damage=x,z,t,depth,other,gain>0
        h.kind=nil
        if vehiclePair(c,s,other) then
          h.kind='car';v.carHit=h
        elseif other==0 then
          -- A high contact on the body is distinct from the underside.
          -- For low/unknown points wait for actual body damage before showing it.
          local foot=center and num(center.y) and num(box.y,.15,6) and center.y-box.y*.5
          local body=foot and num(p.y) and p.y-foot>.16 and max(abs(x),abs(z))>.68
          if body or h.damage then h.kind='track' end
        end
        v.contactBody=h.kind~=nil
        v.hits[v.hitIndex]=h
        v.nextContact=t+0.14
      end
    end
  end
  local last=v.hits[v.hitIndex]
  if last and t-last.time<=.18 and gain>.001 then
    last.damage=true
    if last.with==0 then last.kind='track' end
  end
  if active and (gain>.001 or other and other>0) then v.contactBody=true end
  v.lastHit=active;v.lastWith=other
end
function V.update(v,c,s,profile,t,slow)
  local has=v.cap
  v.speed=num(c.speedKmh,0,2000)
  v.gear=num(c.gear,-1,32)
  v.rpm=num(c.rpm,0,100000)
  v.gas=unit(c.gas)
  v.brake=unit(c.brake)
  v.steer=num(c.steer,-3600,3600)
  v.steerLock=num(c.steerLock,1,3600)
  v.limiter=num(c.rpmLimiter,500,100000) or v.systems.hard
  local proposed=profile.shiftOverride or v.systems.auto
  if proposed and v.limiter and proposed>v.limiter then proposed=nil end
  v.shift=proposed or v.limiter
  v.shiftSource=proposed and (profile.shiftOverride and 'manual' or 'auto') or (v.limiter and 'limit' or nil)
  v.isCut=c.isEngineLimiterOn==true
  v.top=v.gear and v.gear>0 and num(c.gearCount,1) and v.gear>=c.gearCount
  has.bb=num(c.brakeBias,0.0001,1)~=nil
  v.bias=has.bb and c.brakeBias*100 or nil
  has.drs=c.drsPresent==true
  v.drsOpen=has.drs and c.drsActive==true
  v.drsAllowed=has.drs and c.drsAvailable==true and (s.raceSessionType~=3 or s.isSessionStarted==true)
  has.ers=c.kersPresent==true
  v.charge=has.ers and num(c.kersCharge,0,1) or nil
  v.deploy=has.ers and num(c.kersInput,0,1) or nil
  v.charging=has.ers and c.kersCharging==true
  local kj=has.ers and num(c.kersCurrentKJ,0)
  local limit=has.ers and num(c.kersMaxKJ,0.01)
  v.used=kj and limit and kj<=limit*1.01 and unit(kj/limit) or nil
  v.kj=kj or nil;v.budget=limit or nil
  v.ersMax=has.ers and c.hasCockpitERSDelivery and num(c.mgukDeliveryCount,1,256) or nil
  v.ersMode=v.ersMax and num(c.mgukDelivery,0,v.ersMax-1) or nil
  if v.ersMode~=v.lastMode then
    if v.ersMode then
      local ok,name=pcall(ac.getMGUKDeliveryName,0)
      v.ersName=ok and name~='-' and U.short(name,16) or nil
    else v.ersName=nil end
    v.lastMode=v.ersMode
  end
  v.tcMax=num(c.tractionControlModes,1,256)
  v.tc2Max=num(c.tractionControl2Modes,1,256)
  v.absMax=num(c.absModes,1,256)
  has.tc=v.tcMax~=nil;has.tc2=v.tc2Max~=nil;has.abs=v.absMax~=nil
  v.tc=has.tc and num(c.tractionControlMode,0,c.tractionControlModes) or nil
  v.tc2=has.tc2 and num(c.tractionControl2,0,c.tractionControl2Modes) or nil
  v.abs=has.abs and num(c.absMode,0,c.absModes) or nil
  if has.tc and c.tractionControlInAction then v.tcEnd=t+0.16 end
  if has.abs and c.absInAction then v.absEnd=t+0.16 end
  v.tcActive=has.tc and v.tcEnd>t
  v.absActive=has.abs and v.absEnd>t
  v.pitLane=c.isInPitlane==true
  v.pitBox=c.isInPit==true
  v.pitSpeed=num(c.speedLimiter,0.1,400)
  v.pitManual=c.manualPitsSpeedLimiterEnabled==true
  if c.speedLimiterInAction and (v.pitSpeed or v.pitManual or v.pitLane) then v.limEnd=t+0.15 end
  v.pitActive=v.pitManual or (v.pitSpeed~=nil and (v.pitLane or v.limEnd>t))
  v.pitWorking=v.limEnd>t
  v.pitLimit=v.pitSpeed or ((v.pitManual or v.pitLane) and num(s.pitsSpeedLimit,0.1,400) or nil)
  has.hand=num(v.systems.handTorque,0.001)~=nil
  v.hand=has.hand and unit(c.handbrake) or nil
  local lv=c.localVelocity
  v.slip=nil
  if lv and num(lv.z) and num(lv.x) and lv.z>0 and lv.z*lv.z+lv.x*lv.x>=6.25 then
    v.slip=-atan2(lv.x,lv.z)*57.295779513
  end
  v.driftScore=(s.raceSessionType==6 or (c.driftPoints or 0)>0) and num(c.driftPoints,0) or nil
  v.combo=v.driftScore and num(c.driftComboCounter,1) or nil
  v.driftLive=c.isDriftValid and num(c.driftInstantPoints,0.1) or nil
  v.speeding=v.pitLane and v.pitLimit and v.speed and v.speed>v.pitLimit+1
  v.position=c.position
  v.progress=num(c.splinePosition,0,1);v.wheelsOut=c.wheelsOutside or 0;v.outside=v.wheelsOut>0
  v.fuel=num(c.fuel,0,10000)
  v.tank=num(c.maxFuel,0.01,10000)
  v.reset=c.resetCounter
  v.stamp=num(c.timestamp,0)
  -- CSP already reports G in the car frame. As in the radar, +side is left.
  -- Use +right, +forward consistently in the HUD, exports and lap records.
  local force=c.acceleration
  local side=force and num(force.x,-100,100)
  v.gLat=side and -side
  v.gLong=force and num(force.z,-100,100)
  contacts(v,c,s,t)
  -- Sample all temperatures and pressure from one physics snapshot, independently
  -- of the slower fuel, strategy and notice refresh.
  if v.hitEvent or not v.nextTyres or t>=v.nextTyres or v.sampledCompound~=c.compoundIndex then
    V.tyres(v,c,s)
    local step=1/30
    v.sampledCompound=c.compoundIndex
    v.nextTyres=(v.nextTyres and t>=v.nextTyres and t-v.nextTyres<step and v.nextTyres or t)+step
  end
end
return V

-- A deterministic Lua 5.1 fixture. Track surface and incidental values are synthetic.
package.path='./src/CorsaHUD/?.lua;./tests/?.lua;'..package.path
function vec2(x,y) return {x=x or 0,y=y or x or 0} end
function vec3(x,y,z) return {x=x or 0,y=y or 0,z=z or 0} end
function rgbm(r,g,b,m) return {r=r,g=g,b=b,m=m or 1} end
local F={dirs={},files={},logs={},queue={},windows={},callbacks={}}
F.sim={frame=0,dt=1/120,time=0,raceSessionType=1,currentSessionIndex=0,isLive=true,isOnlineRace=false,
  isInMainMenu=false,isPaused=false,isSessionStarted=true,isSessionFinished=false,trackLengthM=1720.171875,
  lapSplits={[0]=0.0024999029,[1]=0.42697421},isReplayActive=false,tyreConsumptionRate=1,fuelConsumptionRate=1,
  carsCount=1,raceFlagType=0,pitWindowStartTime=0,pitWindowEndTime=0,penaltiesEnabled=true,pitsSpeedLimit=80}
F.ui={windowSize=vec2(1920,1200),uiScale=1,appsHidden=false,uiHidden=false}
F.cars={};F.torque=1600;F.auto=6900;F.hard=7000;F.track='ks_vallelunga';F.layout='club_circuit';F.spline=true
function F.add(i,id)
  local c={index=i,model=id or 'mercedes_sls_gt3',isAIControlled=i~=0,isUserControlled=i==0,
    isActive=true,isConnected=true,isHidingLabels=false,physicsAvailable=true,
    position=vec3(0,0,0),look=vec3(0,0,1),side=vec3(1,0,0),up=vec3(0,1,0),velocity=vec3(0,0,20),
    localVelocity=vec3(0,0,20),aabbSize=vec3(2,1.3,4.5),aabbCenter=vec3(0,0.6,0),damage={[0]=0,0,0,0,0},
    timestamp=0,collisionDepth=0,collidedWith=-1,collisionPosition=vec3(),speedKmh=72,gear=3,gearCount=6,
    gas=0.5,brake=0,handbrake=0,brakeBias=0.62,steer=90,steerLock=270,rpm=5365,rpmLimiter=7000,
    maxFuel=100,fuel=43.5,fuelPerLap=2.53,lapCount=0,lapTimeMs=0,currentSector=0,lapCutsCount=0,
    isInPitlane=false,isInPit=false,splinePosition=0.0024999029,isLastLapValid=true,isLapValid=true,
    resetCounter=0,previousLapTimeMs=0,bestLapTimeMs=0,driftPoints=0,currentSplits={},lastSplits={},bestSplits={},
    absModes=8,absMode=3,tractionControlModes=8,tractionControlMode=2,tractionControl2Modes=0,tractionType=0,
    currentPenaltyType=0,currentPenaltyParameter=0,compoundIndex=1,engineLifeLeft=1000,gearboxDamage=0,
    racePosition=i+1,wheels={}}
  for j=0,3 do
    c.wheels[j]={tyreCoreTemperature=82+j,tyreInsideTemperature=92+j,tyreMiddleTemperature=88+j,tyreOutsideTemperature=79+j,
      tyreOptimumTemperature=90,tyreWear=0.035+j*0.004,tyrePressure=26.1+j*0.42,suspensionDamage=0}
  end
  F.cars[i]=c
  F.sim.carsCount=math.max(F.sim.carsCount,i+1)
  return c
end
F.car=F.add(0)
F.session={laps=10,isTimedRace=false}
function F.advance(ms)
  ms=ms or (1000/120)
  local s=F.sim
  s.dt=ms/1000;s.time=s.time+ms;s.frame=s.frame+1;s.currentSessionTime=s.time
  F.car.timestamp=F.car.timestamp+ms
  return s
end
function F.update(o,ms)
  require('ch_state').update(o,F.advance(ms))
  for k in pairs(o.failed) do error('Module '..k..' / '..table.concat(F.logs,' ')) end
end
ac={FolderID={ACDocuments='doc',CurrentTrackLayout='testtrack'},INIConfig={}}
function ac.getFolder(k) return k end
function ac.getSim() return F.sim end
function ac.getUI() return F.ui end
function ac.getCar(i) return F.cars[i] end
function ac.getCarID(i) return F.cars[i].model end
function ac.getCarTags() return {} end
function ac.getSession() return F.session end
function ac.getTrackName() return 'Vallelunga Club' end
function ac.getTrackID() return F.track end
function ac.getTrackLayout() return F.layout end
function ac.getPatchVersion() return '0.2.5' end
function ac.getPatchVersionCode() return 3249 end
function ac.hasTrackSpline() return F.spline end
function ac.trackProgressToWorldCoordinateTo(p,out)
  out.x=math.sin(p*math.pi*2)*290;out.z=math.cos(p*math.pi*2)*200;out.y=0
  return out
end
function ac.INIConfig.carData(i,name)
  return {get=function(self,g,k,default)
    return ({LIMITER=F.hard,HANDBRAKE_TORQUE=F.torque,UP=F.auto,PRESSURE_IDEAL=26})[k] or default
  end}
end
function ac.INIConfig.trackData(file)
  return {get=function(self,section,k,d)
    if section=='ZONE_0' then return ({START=0.981,END=0.05})[k] or d end
    if section=='PARAMETERS' then return ({SCALE_FACTOR=1.3,X_OFFSET=230,Z_OFFSET=150})[k] or d end
    return d
  end}
end
function ac.getMGUKDeliveryName() return 'Balanced low' end
function ac.getDriverName(i) return F.cars[i].name or ('Driver '..(i+1)) end
function ac.getTyresName(i,j) assert(j~=nil) return ({[0]='S','M','H','SS'})[j] end
function ac.log(s) F.logs[#F.logs+1]=s end
function io.load(k,d) return F.files[k] or d end
function io.dirExists(k) return F.dirs[k] end
function io.createDir(k) if not F.denied then F.dirs[k]=true end end
function io.fileExists(k) return F.files[k]~=nil end
function io.save(k,s) if F.denied then return false end F.files[k]=s return true end
function io.saveAsync(k,s,cb)
  if F.block then F.queue[#F.queue+1]={k,s,cb}
  elseif F.denied then cb('denied')
  else F.files[k]=s;cb(nil) end
end
function io.scanDir(path,mask,fn)
  local a=path..'/'
  local function iter(all,isDir)
    for k,v in pairs(all) do
      local name=k:sub(#a+1)
      if k:sub(1,#a)==a and not name:find('/',1,true) then fn(name,{isDirectory=isDir,fileSize=not isDir and #v or 0}) end
    end
  end
  iter(F.dirs,true);iter(F.files,false)
end
function os.preciseClock() return F.sim.time*0.001 end
function os.time() return 1777001234 end
for _,n in ipairs({'onCarJumped','onRelease','onTyresSetChange','onResolutionChange','onSessionStart'}) do
  local key=n
  ac[key]=function(a,b) F.callbacks[key]=b or a end
end
return F

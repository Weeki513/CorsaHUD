local U=require('ch_utils')
local P=require('ch_profiles')
local V=require('ch_vehicle')
local L=require('ch_laps')
local G=require('ch_grid')
local T=require('ch_track')
local R=require('ch_record')
local Settings=require('ch_settings')
local Cache=require('ch_cache')
local Pace=require('ch_pace')
local Damage=require('ch_damage')
local Notices=require('ch_notices')
local Engineer=require('ch_engineer')
local Book=require('ch_book')
local Garage=require('ch_garage')
local Race=require('ch_race_fuel')
local Check=require('ch_setup_check')
local Stint=require('ch_stint')
local Forecast=require('ch_strategy')
local Coach=require('ch_coach')
local Order=require('ch_order')
local Guide=require('ch_ghost')
local GMeter=require('ch_gmeter')
local Duel=require('ch_duel')
local Trainer=require('ch_trainer')
local M={}
local function protect(ctx,tag,func,...)
  if ctx.failed[tag] then return false end
  local ok,msg=pcall(func,...)
  if not ok then
    ctx.failed[tag]=true
    U.report('FAULT '..tag,msg)
    return false
  end
  return true,msg
end
M.protect=protect
function M.new(settings)
  local o={settings=settings or Settings.load(),failed={},t=0,visible=false,
    session=nil,nextVehicle=0,serial=0,dirty=true}
  return o
end
function M.finish(o)
  o.meter=nil
  if o.guide then U.safe('guide release',Guide.release,o) end
  if o.damage then U.safe('damage end',Damage.finish,o) end
  o.damageFile=nil;o.damageError=nil;o.damageSegment=1
  Engineer.reset(o);Order.reset(o)
  o.duel=nil;o.trainer=nil;o.coach=nil;o.book=nil;o.stint=nil;o.forecast=nil;o.garage=nil;o.setupDone=nil;o.garageR3=nil
  o.setupPending=nil;o.setupNotice=nil;o.startCheck=nil;o.startRestart=nil;o.startBurn=nil;o.startLoad=nil;o.lapEstimate=nil
  Notices.release(o)
  Cache.clear(o)
  if o.rec then U.safe('close',R.close,o.rec) end
  if o.settings.dirty then Settings.save(o.settings) end
  o.visible=false
end
local function begin(o,c,s)
  M.finish(o)
  o.failed={}
  o.session=s.currentSessionIndex;o.tyreSet=0;o.boxTyres=nil
  o.startRestart=o.restarting;o.restarting=nil
  o.t=0;o.geometry=nil;o.started=nil;o.finished=nil;o.practice=nil
  o.profile=P.new(c,s.raceSessionType,o.settings)
  o.track=T.new(s)
  o.vehicle=V.new(c)
  o.laps=L.new(s,o.track)
  o.grid=G.new(o.track)
  o.rec=R.new()
  o.serial=o.serial+1
  o.nextVehicle=0;o.nextId=2;o.lastReset=c.resetCounter
  o.ready=false;o.dirty=false;o.needsReset=false
  o.wasDriver=nil;o.wasStarted=nil;o.stale=0
  o.lastTime=nil
  U.report('init',o.profile.id..' / '..o.profile.profile..' / '..o.profile.mode..' / '..o.track.id..' / '..o.track.layout)
end
function M.configure(o)
  Trainer.sync(o)
  if not o.profile then return end
  Cache.clear(o)
  local p=o.profile
  local mode,profile=p.mode,p.profile
  P.resolve(p,o.settings)
  if p.mode~=mode or p.profile~=profile then
    R.close(o.rec)
    L.split(o.laps)
    Engineer.reset(o)
    o.serial=o.serial+1
  end
  o.grid.changed=true
  o.nextVehicle=0
  o.settings.dirty=true
end
function M.split(o,keepPace)
  if o.guide then U.safe('guide hide',Guide.hide,o) end
  if o.laps then L.split(o.laps,keepPace) end
  -- A pause opens a new recording segment while the physics clock is
  -- stopped. Preserve only the live trace; a jump or reset still clears it.
  if keepPace and o.meter and o.laps then o.meter.segment=o.laps.segment
  else o.meter=nil end
  if o.damage then U.safe('damage end',Damage.finish,o) end
  if o.trainer then o.trainer.run=nil;o.trainer.tip=nil;require('ch_cue').reset(o.trainer) end
  if keepPace then Order.cancel(o,'Пауза') else Order.reset(o);o.boxTyres=nil end
  if not keepPace then o.coach=nil;o.forecast=nil;o.stint=nil;o.damageSegment=(o.damageSegment or 1)+1;Notices.reset(o);Engineer.reset(o)
  elseif o.engineer then o.engineer.locked=true;o.engineer.pressed=nil;o.engineer.ready=false end
  if o.vehicle then V.clear(o.vehicle) end
  if o.grid then G.clear(o.grid) end
  if o.rec then R.pause(o.rec) end
  o.nextVehicle=0;o.lastTime=nil;o.needsReset=false
end
function M.jump(o,i)
  if i==0 then o.needsReset=true
  elseif o.grid then G.jump(o.grid,i) end
end
function M.tyres(o,i)
  if i==0 and o.vehicle then
    o.stint=nil;o.tyreSet=(o.tyreSet or 0)+1
    o.vehicle.compound=nil;o.vehicle.nextTyres=nil;o.nextVehicle=0
    o.laps.valid=false;Pace.tyres(o.laps);o.notices=nil
  end
  if o.grid and o.grid.cars[i] then o.grid.cars[i].tyre=nil;o.grid.cars[i].tyreAt=nil;o.grid.changed=true end
end
local function leave(o,keepPace)
  if o.visible then M.split(o,keepPace) end
  o.visible=false
end
function M.update(o,s)
  if o.frame==s.frame then return end
  o.guideSeconds=0;o.trainerSeconds=0
  o.frame=s.frame;o.gridSeconds=0;o.radarSeconds=0;o.damageSeconds=0;o.engineerSeconds=0;o.recordSeconds=0
  if o.settings.dirty and (o.saveAt or 0)<=os.preciseClock() then Settings.save(o.settings) end
  if s.isShowroomMode or s.isReplayOnlyMode then leave(o);return end
  local c=ac.getCar(0)
  if not c then leave(o);return end
  if o.dirty or o.session~=s.currentSessionIndex or o.profile.type~=s.raceSessionType then begin(o,c,s) end
  o.singlePractice=s.carsCount==1 and s.raceSessionType==1 and not s.isReplayActive and not c.isAIControlled
  if not o.book and o.settings.history and o.settings.engineer then protect(o,'book',Book.read,o,s,c) end
  if not o.setupDone or o.setupPending then protect(o,'garageAuto',Garage.prepare,o,s,c) end
  if not o.settings.enabled or not s.isLive or s.isPaused or s.isReplayActive or s.isInMainMenu
     or s.isLookingAtSessionResults or not c.physicsAvailable or not c.isActive then leave(o,s.isPaused and not s.isReplayActive and not s.isInMainMenu);return end
  local dt=U.num(s.dt,0,5) or 0
  if c.timestamp~=nil and c.timestamp==o.lastTime then
    o.stale=o.stale+dt
    if o.stale>0.50 then leave(o);o.lastTime=c.timestamp;return end
  else o.stale=0 end
  o.t=o.t+dt
  if o.t>=o.nextId then
    o.nextId=o.t+2
    if o.book then protect(o,'book',Book.refresh,o,s,c) end
    local trackID,layout=T.identity()
    if (ac.getCarID(0) or ''):lower()~=o.profile.id or trackID~=o.track.id or layout~=o.track.layout then begin(o,c,s) end
  end
  if (o.wasStarted and not s.isSessionStarted) or (o.laps.n and c.lapCount and c.lapCount<o.laps.n) then
    o.practice=nil;o.forecast=nil
  end
  if o.needsReset or o.lastReset~=c.resetCounter or (o.wasDriver~=nil and o.wasDriver~=c.isAIControlled)
      or (o.wasStarted and not s.isSessionStarted) or (o.lastTime and c.timestamp and c.timestamp+5<o.lastTime) then
    M.split(o)
  end
  o.wasDriver=c.isAIControlled;o.wasStarted=s.isSessionStarted;o.lastReset=c.resetCounter
  o.lastTime=c.timestamp
  local slow=o.t>=o.nextVehicle
  if slow then o.nextVehicle=o.t+0.132 end
  local v=o.vehicle
  if not protect(o,'vehicle',V.update,v,c,s,o.profile,o.t,slow) then leave(o);return end
  o.visible=true
  v.zone=v.cap.drs and T.inZone(o.track,v.progress)
  v.raceFlag=s.raceFlagType
  v.penalty=s.penaltiesEnabled and U.num(c.currentPenaltyType,1,255) or nil
  v.penaltyArg=v.penalty and U.num(c.currentPenaltyParameter,0) or nil
  v.penaltyWarn=v.penalty and not (v.penalty==2 and v.penaltyArg==0 and v.raceFlag~=8)
  v.place=U.num(c.racePosition,1,s.carsCount)
  v.ai=c.isAIControlled==true
  v.driver=c.isUserControlled==true and not v.ai
  v.traction=c.tractionType
  v.lookX=c.look.x;v.lookZ=c.look.z
  if slow or not v.length then
    local box=c.aabbSize
    v.width=box and U.num(box.x,0.8,4)
    v.length=box and U.num(box.z,1,9)
  end
  o.started=s.isSessionStarted
  o.finished=s.isSessionFinished or c.isRaceFinished
  o.online=s.isOnlineRace
  if o.startCheck then protect(o,'setupCheck',Check.grid,o,c) end
  if o.setupNotice and o.t>=o.setupNotice.expires then o.setupNotice=nil end
  o.timed=s.isTimedRace
  if slow and (v.pitBox or v.pitLane or o.boxTyres) and Order.sameCompoundChange(o) then
    M.tyres(o,0)
    U.report('pit','same compound · new static PSI or wear reset')
  end
  if slow or o.laps.personal and o.laps.personal.tyre~=v.compoundIndex then
    local g=Book.current(o)
    o.laps.personal=g and g.fast
  end
  if o.settings.ghost or o.duel or o.laps.duel then
    if not protect(o,'comparison',Duel.sync,o,s) then o.laps.duel=nil end
  end
  if slow and s.raceSessionType==3 then
    local seed,n,spread=Race.seed(o)
    local load=o.startLoad
    o.laps.seed=seed or o.startBurn
    o.laps.burnN=n or load and load.n
    o.laps.spread=seed and spread or load and load.spread
  end
  local timeOk=protect(o,'laps',L.update,o.laps,v,c,s,o.profile,o.settings,o.t,slow)
  if o.settings.ghost or o.guide then
    local start=os.preciseClock()
    if not protect(o,'guide',Guide.update,o,s,c) and o.guide then U.safe('guide release',Guide.release,o) end
    o.guideSeconds=os.preciseClock()-start
  end
  if timeOk then protect(o,'meterSample',GMeter.update,o) else o.meter=nil end
  Notices.capture(o)
  if o.settings.damageLog or o.settings.warn or o.settings.engineer then
    local start=os.preciseClock()
    protect(o,'damage',Damage.sample,o,c,s)
    o.damageSeconds=os.preciseClock()-start
  elseif o.damage then Damage.finish(o) end
  local tEngineer=os.preciseClock()
  if timeOk and o.settings.engineer then
    if slow or o.laps.crossed then protect(o,'forecast',Forecast.update,o,s) end
    if slow then protect(o,'stint',Stint.update,o,s) end
    protect(o,'coach',Coach.update,o,c,slow)
  end
  local urgent=o.damage and o.damage.alert
  if slow or urgent then protect(o,'advice',Notices.update,o) end
  if urgent then o.damage.alert=nil end
  if (o.engineer or o.settings.engineer) and timeOk then
    protect(o,'strategy',Engineer.update,o,s,slow or urgent)
  end
  if o.order then protect(o,'order',Order.update,o,s,slow) end
  o.engineerSeconds=os.preciseClock()-tEngineer
  if s.carsCount>1 or o.grid.count>1 or o.profile.preset.standings then
    local start=os.preciseClock()
    protect(o,'grid',G.tick,o.grid,s,c,o.profile,o.settings,o.t)
    o.gridSeconds=os.preciseClock()-start
    o.radarSeconds=o.grid.radarSeconds or 0
  end
  if timeOk then
    local start=os.preciseClock()
    protect(o,'trainer',Trainer.update,o,s,c)
    o.trainerSeconds=os.preciseClock()-start
    local at=os.preciseClock()
    if not protect(o,'record',R.step,o.rec,o,c,s) then o.rec.error='WRITE';o.rec.active=false end
    o.recordSeconds=os.preciseClock()-at
  end
  if not o.ready and slow then
    o.ready=true
    U.report('live',string.format('DRS=%s ERS=%s ABS=%s TC=%s HB=%s lap=%s compound=%s spline=%s',
      tostring(v.cap.drs),tostring(v.cap.ers),tostring(v.cap.abs),tostring(v.cap.tc),tostring(v.cap.hand),
      tostring(o.laps.n),tostring(v.compound),tostring(o.track.hasLine)))
  end
end
return M

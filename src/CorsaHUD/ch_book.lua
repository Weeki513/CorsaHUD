-- Load a matched personal cohort once, never scan old laps inside update().
local U=require('ch_utils')
local P=require('ch_profiles')
local Capture=require('ch_capture')
local B={}
local function array(t)
  if type(t)~='table' then return {} end
  for i=1,4 do t[i]=U.num(t[i] or t[tostring(i)]) end
  return t
end
function B.select(o,index,code)
  local history=o.book and o.book.data
  local r=history and history.tyres[tostring(index)]
  if r and r.code==code then return r end
end
-- The trainer also needs a stable archive key when pit advice is switched off.
function B.identity(o)
  local root=U.root()
  if not root then return end
  local cfg={car=U.clean(o.profile.id),track=U.clean(o.track.id),layout=U.clean(o.track.layout),
    length=o.track.length,patch=U.clean(ac.getPatchVersion()),cache=root..'/history'}
  local ok,id=pcall(U.identity,cfg.car)
  cfg.identity=ok and id or ''
  return cfg
end
function B.read(o,s,c,force)
  if not o.settings.enabled or not o.settings.engineer or not o.settings.history or not ac.startBackgroundWorker
    or s.isOnlineRace or s.isReplayActive or s.isReplayOnlyMode or not o.track.length or not o.rec.dir then return end
  if c.isAIControlled or not c.physicsAvailable or o.book and not force then return end
  local tyre=U.num(c.compoundIndex,0,255)
  local code=U.tyre(0,tyre)
  if not tyre or not code then return end
  local config=B.identity(o)
  if not config then return end
  config.path=o.rec.dir;config.skip=o.rec.key
  config.startSetup=o.settings.autoSetup and not o.setupDone and s.isInMainMenu and not s.fixedSetup or false
  config.race=s.raceSessionType==3
  config.timedRun=s.raceSessionType==1 or s.raceSessionType==2
  config.tyre=tyre;config.code=code;config.temp=s.roadTemperature;config.air=s.ambientTemperature;config.wet=s.rainWetness
  config.fuel=c.fuel;config.tank=c.maxFuel;config.grip=s.roadGrip;config.wearRate=s.tyreConsumptionRate
  config.ballast=c.ballast;config.restrictor=c.restrictor;config.fuelRate=s.fuelConsumptionRate
  local okSetup,setup=pcall(Capture.setup)
  config.setup=okSetup and setup or ''
  config.guide=o.settings.ghost and s.raceSessionType==1 and s.carsCount==1 or false
  config.fallback=config.guide and o.settings.ghostFallback~=false
  local target=P.targets(o.vehicle.systems,tyre)
  if target and target.front and target.rear then
    config.targets={target.front,target.front,target.rear,target.rear}
    if target.frontBand and target.rearBand then
      local f,r=target.frontBand,target.rearBand
      config.lo={f.lo,f.lo,r.lo,r.lo};config.hi={f.hi,f.hi,r.hi,r.hi}
    end
  end
  local book={query=config,loading=true}
  o.book=book
  local function done(err,raw)
    if o.book~=book then return end
    book.loading=nil
    if not err and type(raw)=='string' and #raw<524288 then
      local ok,data=pcall(JSON.parse,raw)
      if ok and type(data)=='table' and type(data.tyres)=='table' then
        local function normalize(tyres)
          local groups={}
          for k,g in pairs(tyres) do
            if type(g)=='table' and (g.fast or g.index) then
              g.gain=array(g.gain);g.slope=array(g.slope);g.gainN=array(g.gainN)
              g.offset=array(g.offset);g.scatter=array(g.scatter)
              if g.fast then g.fast.psi=array(g.fast.psi);g.fast.hot=array(g.fast.hot) end
              if g.stable then g.stable.psi=array(g.stable.psi);g.stable.hot=array(g.stable.hot) end
              groups[tostring(g.index or g.fast.tyre)]=g
            end
          end
          return groups
        end
        data.tyres=normalize(data.tyres)
        if data.grid then data.grid=normalize(data.grid) end
        book.data=data
        U.report('history',string.format('%d matched / %d clean, %d sessions, %d damaged chunks, %d cached',data.n,data.total,data.runs,data.bad,data.cached or 0))
        return
      end
      err=ok and 'format' or data
    end
    book.error=true
    U.report('history error',err or 'no reply')
  end
  local ok,err=pcall(ac.startBackgroundWorker,'ch_archive_worker',config,done)
  if not ok then done(err) end
end
function B.refresh(o,s,c)
  local b=o.book
  if not b or b.loading or not b.query or not o.settings.history or not o.settings.engineer then return end
  local q=b.query
  local function changed(a,b,d) return a and b and math.abs(a-b)>d end
  if q.tyre~=c.compoundIndex or changed(q.temp,s.roadTemperature,4) or changed(q.air,s.ambientTemperature,5)
      or changed(q.grip,s.roadGrip,.02) or changed(q.wet,s.rainWetness,.1)
      or (q.wet and s.rainWetness and (q.wet>.12)~=(s.rainWetness>.12)) then
    B.read(o,s,c,true)
  end
end
function B.current(o)
  local v=o.vehicle
  return B.select(o,v.compoundIndex,v.compound)
end
return B

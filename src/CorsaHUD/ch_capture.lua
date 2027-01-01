-- Synchronized engineering stream. New channels only extend the end of a row.
local U=require('ch_utils')
local Ring=require('ch_ring')
local Library=require('ch_library')
local Trail=require('ch_trail')
local Archive=require('ch_archive')
local Journal=require('ch_review')
local X={}
local keys={'FL','FR','RL','RR'}
local fields='row segment stampMs lap lapMs progress sector valid prevMs prevValid speed pit box tyreSet compound compoundCode fuel tank fuelRate wearRate damageRate airC trackC grip rain wet water windKmh windDeg engineLife gearbox waterC oilC damageFront damageRear damageLeft damageRight pitLimit place flags penalty wheelsOut ballast restrictor tc tc2 abs bias ers totalLaps cars'
local corner='coldPSI psi targetPSI coreC insideC middleC outsideC optimumC loC hiC wear virtualKm grain blister flatSpot blown loadN slipRatio camber toe suspension discC'
local header=fields:gsub(' ','\t')
for i=1,4 do for k in corner:gmatch('%S+') do header=header..'\t'..keys[i]..'_'..k end end
-- Append only. A 1.5.1 run and a later run share the original 139 columns.
header=header..'\tcontact\ttrafficM\tgas\tbrake\tsteer\ttcAction\tabsAction\tengineBrake\tboost\tdiffPower\tdiffCoast\tpreload\tfrontHeight\trearHeight\tfrontLift\trearLift\tdrag\trecovery'
for i=1,4 do header=header..'\t'..keys[i]..'_travel\t'..keys[i]..'_slipAngle' end
header=header..'\timpact\tlapCutsCount\tcontactCar\tgLat\tgLong'
X.header=header
local cols={}
for name in header:gmatch('[^\t]+') do cols[#cols+1]=name end
Journal.columns(cols)
local function bit(v) if v==nil then return '' end;return v and 1 or 0 end
local function num(x) if U.valid(x) then return x end;return '' end
local function setup()
  if not ac.getSetupSpinners then return '' end
  local entries=ac.getSetupSpinners()
  local a={}
  if type(entries)=='table' then
    for _,p in pairs(entries) do
      local k=p.name
      if type(k)=='string' and #k<=64 and k:match('^[%w_%-]+$') and U.valid(p.value) and #a<384 then
        a[#a+1]=k..'='..p.value
      end
    end
  end
  table.sort(a)
  return table.concat(a,';')
end
X.setup=setup
function X.open(r,o)
  r.review=nil;r.reviewOff=nil
  local ok,identity=pcall(U.identity,r.meta:match('^#CHUD\t1\t[^\t]+\t([^\t]+)') or '')
  r.ext={lines={},cells={},part=0,count=0,next=0,setup='',identity=ok and identity or '',meta=r.meta:gsub('^#CHUD\t1\t','#CHENG\t2\t')}
  if r.ring and o.settings.history and not r.ai and o.track.length and JSON and ac.startBackgroundWorker then
    r.ext.live=Archive.new()
    r.ext.live.traceSize=require('ch_reference').size
    r.libraryConfig={run=r.key,car=U.clean(o.profile.id),track=U.clean(o.track.id),layout=U.clean(o.track.layout),
      length=o.track.length,identity=r.ext.identity,patch=U.clean(ac.getPatchVersion()),cache=U.root()..'/history',
      line=o.track.start}
    local okName,name=pcall(ac.getCarName,0)
    local okModel,high,low=pcall(require('ch_ghost_profile').lods)
    if okName and type(name)=='string' then r.libraryConfig.title=U.short(name,72) end
    if okModel then r.libraryConfig.high=high;r.libraryConfig.low=low end
  end
end
local function ingest(r,a,b)
  local t=a.live
  local row=t.spare or {}
  t.spare=t.last
  for i,k in ipairs(cols) do local v=b[i];if v=='' then row[k]=nil else row[k]=v end end
  t.setup=a.setup
  local n=#t.laps
  Archive.observe(t,row)
  if #t.laps>n and not r.noTrail then
    local ok=pcall(Trail.attach,r,t.laps[n+1])
    if not ok then r.noTrail=true;U.report('guide','path unavailable') end
  end
  if #t.laps>0 or #t.stops>0 then Library.push(r,t) end
end
local function sample(r,o,c,s)
  local a=r.ext
  local v,l=o.vehicle,o.laps
  local t=v.stamp
  local change=a.seg~=r.segment or a.set~=o.tyreSet or a.comp~=v.compoundIndex or a.box~=v.pitBox or a.pit~=v.pitLane
  if not change and t<a.next and not l.crossed and not v.hitEvent and (v.gain or 0)<=.001 then return end
  if change then
    local ok,x=pcall(setup)
    a.setup=ok and x or ''
    a.setupDue=true
    a.next=t
  end
  a.seg=r.segment;a.set=o.tyreSet;a.comp=v.compoundIndex;a.box=v.pitBox;a.pit=v.pitLane
  if a.next<=t then a.next=a.next+(math.floor((t-a.next)/200)+1)*200 end
  local b=a.cells
  local n=0
  local function add(x) n=n+1;b[n]=num(x) end
  add(r.rows);add(r.segment);add(t);add(l.n);add(l.ms);add(l.p);add(l.sector)
  add(bit(c.isLapValid and not l.cut));add(c.previousLapTimeMs);add(bit(c.isLastLapValid and not l.previousInvalid and (c.lastLapCutsCount or 0)==0))
  add(v.speed);add(bit(v.pitLane));add(bit(v.pitBox));add(o.tyreSet or 0);add(v.compoundIndex)
  n=n+1;b[n]=U.clean(v.compound)
  add(v.fuel);add(v.tank);add(s.fuelConsumptionRate);add(s.tyreConsumptionRate);add(s.mechanicalDamageRate)
  add(s.ambientTemperature);add(s.roadTemperature);add(s.roadGrip);add(s.rainIntensity);add(s.rainWetness);add(s.rainWater)
  add(s.windSpeedKmh);add(s.windDirectionDeg);add(v.engine);add(v.gearbox);add(c.waterTemperature);add(c.oilTemperature)
  for i=1,4 do add(v.damage[i]) end
  add(v.pitLimit);add(v.place);add(v.raceFlag);add(v.penalty);add(c.wheelsOutside);add(c.ballast);add(c.restrictor)
  add(v.tc);add(v.tc2);add(v.abs);add(v.bias);add(v.ersMode);add(l.total);add(s.carsCount)
  for i=1,4 do
    local w,q=v.wheels[i],c.wheels[i-1]
    add(w.static);add(w.psi);add(w.target);add(w.core);add(w.inside);add(w.middle);add(w.outside);add(w.opt)
    add(w.band and w.band.lo);add(w.band and w.band.hi);add(w.wear);add(w.virtualKM)
    add(q and q.tyreGrain);add(q and q.tyreBlister);add(q and q.tyreFlatSpot);add(q and bit(q.isBlown))
    add(w.load);add(q and q.slipRatio);add(q and q.camber);add(w.toe);add(w.susp);add(w.disc)
  end
  add(bit(v.contact));add(o.grid and o.grid.lastNearest and o.grid.lastNearest.clearance)
  add(v.gas);add(v.brake);add(v.steer)
  add(v.cap.tc and bit(c.tractionControlInAction) or nil);add(v.cap.abs and bit(c.absInAction) or nil)
  add((c.engineBrakeSettingsCount or 0)>0 and c.currentEngineBrakeSetting or nil)
  add((c.turboCount or 0)>0 and c.turboBoost or nil)
  add(c.differentialPower);add(c.differentialCoast);add(c.differentialPreload)
  add(c.rideHeight and c.rideHeight[0]);add(c.rideHeight and c.rideHeight[1])
  add(c.aeroLiftFront);add(c.aeroLiftRear);add(c.aeroDrag);add(v.cap.ers and c.mgukRecovery or nil)
  for i=0,3 do
    local q=c.wheels[i]
    add(q and q.suspensionTravel);add(q and q.slipAngle)
  end
  add(bit(U.impact(v)));add(c.lapCutsCount);add(v.contact and U.num(c.collidedWith,0,255) or nil)
  add(v.gLat);add(v.gLong)
  local snapshot=''
  if a.setupDue or #a.lines==0 then
    snapshot='#setup\t'..r.rows..'\t'..a.setup..'\n';a.setupDue=false
  end
  if a.live then
    if not o.settings.history or r.libraryError then a.live=nil
    else
      local ok,e=pcall(ingest,r,a,b)
      if not ok then r.libraryError=tostring(e);U.report('history write',e);a.live=nil end
    end
  end
  Journal.sample(r,o,b,c)
  local line=snapshot..table.concat(b,'\t')
  if r.ring and (a.bytes or 0)+#line+#a.meta+#header+192>Ring.ch2 then
    X.flush(r,false,true,true)
    if snapshot=='' then line='#setup\t'..r.rows..'\t'..a.setup..'\n'..line end
  end
  a.lines[#a.lines+1]=line
  a.bytes=(a.bytes or 0)+#line+1
  a.count=a.count+1
end
local function fail(r,e)
  if not r.extError then U.report('telemetry+ error',e) end
  r.extError=tostring(e)
end
function X.sample(r,o,c,s)
  if r.extError or not r.ext then return end
  local ok,e=pcall(sample,r,o,c,s)
  if not ok then fail(r,e) end
end
local function write(r,final,force)
  local a=r.ext
  if not a or #a.lines==0 or r.extError or r.error then return end
  if not force and not final and a.part>0 and #a.lines<45 then return end
  if not final and r.pending>=3 then
    if #a.lines>180 or force then fail(r,'DISK BUSY') end
    return
  end
  a.part=a.part+1
  local body=a.meta..'\t'..a.part..'\t'..a.identity..'\n'..header..'\n'..table.concat(a.lines,'\n')..'\n#end\t'..#a.lines..'\n'
  a.lines={}
  a.bytes=0
  local path,reason=Ring.path(r,'ch2',a.part,#body)
  if not path then fail(r,reason);return end
  if final then
    if not io.save(path,body,true) then fail(r,'TAIL WRITE') end
  else
    r.pending=r.pending+1
    io.saveAsync(path,body,function(err)
      r.pending=math.max(0,r.pending-1)
      if err then fail(r,'DISK WRITE')
      elseif a.part==1 then U.report('telemetry+','CHENG2 '..a.count..' samples, setupBytes='..#a.setup) end
    end)
  end
end
function X.flush(r,final,force,extOnly)
  if final or force and not extOnly then Journal.flush(r,final) end
  local ok,e=pcall(write,r,final,force)
  if not ok then fail(r,e) end
end
return X

-- CSP 3249. Contact, mechanical severity and the value of a stop are three
-- separate decisions. Never interpret body km/h or suspension units as %.
local U=require('ch_utils')
local Pull=require('ch_pull')
local models=require('ch_dimensions')
local D={}
local abs,num=math.abs,U.num
local corners={'ПЛ','ПП','ЗЛ','ЗП'}
local zones={'ПЕРЕД','ЗАД','СЛЕВА','СПРАВА'}
-- Calibration points, not universal properties of a tyre or suspension.
local defaults={susp=.05,suspHigh=.15,life=900,gear=.15}
local limits={F1={15,40},GT3={30,65},Touring={35,75},Drift={50,90}}
function D.thresholds(o)
  local p=o.profile or {}
  local v=o.settings and o.settings.damageOverrides
  local pair=v and v[p.id]
  if pair then return pair[1],pair[2] end
  local id=p.id or ''
  local model=models[id]
  if model and model[1]=='kart' or not model and id:find('kart',1,true) then
    -- Body panels on mod karts vary wildly. Use functional evidence
    -- alone until a per-model calibration has been selected.
    return math.huge,math.huge
  end
  pair=limits[p.profile] or limits.GT3
  return pair[1],pair[2]
end
local function maskText(n,labels)
  if n==0 then return nil end
  local list={}
  for j=1,4 do
    if n%2==1 then list[#list+1]=labels[j] end
    n=math.floor(n/2)
  end
  return #list==4 and 'ВСЕ' or table.concat(list,' ')
end
local function raised(n,last)
  if n==last or n==0 then return false end
  last=last or 0
  while n>0 do
    if n%2==1 and last%2==0 then return true end
    n=math.floor(n/2);last=math.floor(last/2)
  end
  return false
end
-- A small counter can still mean that a wheel has moved. Compare only
-- sustained straight running at a similar speed, without braking or a DRS
-- transition. A kerb, steering input or aero data alone can never trigger it.
local function evidence(q,v,a,t)
  local changed=false
  local steady=a[18] and a[18]>=45 and a[19] and abs(a[19])<=3 and
    v.brake and v.brake<.08 and (not v.slip or abs(v.slip)<2) and not v.contact and not v.pitLane
  local ref=q.reference
  if not steady then q.straight=nil else q.straight=q.straight or t end
  local usable=steady and t-q.straight>=.5
  local clean=true
  for i=1,4 do
    if (a[i] or 0)>.01 or (a[4+i] or 0)>.001 then clean=false;break end
  end
  if clean then
    if q.affected then
      q.affected=nil;q.timers=nil;q.scores=nil;q.reference=nil;ref=nil;changed=true
    end
    if usable then
      ref=ref or {};q.reference=ref
      for j=9,21 do ref[j]=a[j] end
    end
    return changed
  end
  if not ref then return false end
  if not q.affected then q.affected=true;q.timers={};q.scores={} end
  local valid=usable and abs(a[18]-ref[18])<=ref[18]*.15 and a[21]==ref[21] and abs(a[19]-ref[19])<1
  for j=1,8 do
    local raw=a[j] or 0
    if raw<=(j>4 and .001 or .01) then
      if q.scores[j] then q.scores[j]=nil;changed=true end
      q.timers[j]=nil
    elseif not q.scores[j] then
      local off=false
      if valid and j>4 then
        local k=j+4
        off=a[k] and ref[k] and abs(a[k]-ref[k])>=.5
      elseif valid and raw>=8 and j<=4 then
        local k=j+14
        off=(j<=2 and a[k] and ref[k] and abs(ref[k])>.03 and abs(a[k])<abs(ref[k])*.86)
          or (a[17] and ref[17] and ref[17]>.03 and a[17]>ref[17]*1.14)
      end
      if off then
        q.timers[j]=q.timers[j] or t
        if t-q.timers[j]>=.45 then q.scores[j]=true;changed=true end
      else q.timers[j]=nil end
    end
  end
  return changed
end
local function classify(q,v)
  local bm,sm,high,touched=0,0,false,0
  local cfg=defaults
  local bit=1
  for i=1,4 do
    local w=v.wheels[i]
    local d,s=v.damage[i] or 0,w.susp or 0
    if d>.01 then touched=touched+bit end
    if d>=q.bodyLimit or q.pullLow==i or q.scores and q.scores[i] then bm=bm+bit end
    if s>=cfg.susp or q.scores and q.scores[i+4] then sm=sm+bit end
    if d>=q.highLimit or s>=cfg.suspHigh then high=true end
    bit=bit*2
  end
  local life,gear=v.engine,v.gearbox
  local e=life and (life<=0 and 2 or life<=cfg.life and 1) or 0
  local g=gear and (gear>=1 and 2 or gear>=cfg.gear and 1) or 0
  if raised(sm,q.sm) or raised(bm,q.bm) or e>(q.engine or 0) or g>(q.gear or 0) or high and not q.high then
    q.alert=true
  end
  if sm~=q.sm then q.susp=maskText(sm,corners) end
  -- List all affected zones once one is serious. Minor scrapes by
  -- themselves only change the silhouette and never trigger a pit call.
  if bm~=q.bm or touched~=q.touched then q.body=bm>0 and maskText(touched,zones) or nil end
  q.touched=touched
  q.sm,q.bm,q.high,q.engine,q.gear=sm,bm,high,e,g
end
-- Reuse two snapshots. Allocate strings only for an event or a severity change.
local function read(a,v,c)
  for i=1,4 do
    local w=v.wheels[i]
    a[i]=v.damage[i]
    a[4+i]=w.susp
    a[8+i]=w.toe
  end
  a[13],a[14]=v.engine,v.gearbox
  a[15],a[16],a[17]=num(c.aeroLiftFront),num(c.aeroLiftRear),num(c.aeroDrag)
  a[18],a[19],a[20]=v.speed,v.steer,v.rpm
  a[21]=v.cap.drs and (v.drsOpen and 1 or 0) or nil
  a[22]=v.stamp
end
local function changed(a,b)
  for j=1,8 do
    if a[j] and b[j] and abs(a[j]-b[j])>.000001 then return true end
  end
  return (a[13] and b[13] and (abs(a[13]-b[13])>.01 or a[13]<=0 and b[13]>0))
      or (a[14] and b[14] and abs(a[14]-b[14])>.00001)
end
local names={'frontKmh','rearKmh','leftKmh','rightKmh','suspFL','suspFR','suspRL','suspRR',
  'toeFLdeg','toeFRdeg','toeRLdeg','toeRRdeg','life','gearbox','liftFront','liftRear','drag','kmh','steer','rpm','drs','stampMs'}
local header='car\ttrack\tlayout\tsegment\tlap\ttimeSec\ttype\tother\tdepth\tx\tz\tsample\t'..table.concat(names,'\t')
local function numbers(a)
  local cols={}
  for j=1,22 do cols[j]=a[j] and string.format('%.8g',a[j]) or '' end
  return table.concat(cols,'\t')
end
-- Serial, asynchronous writes. Never rewrite files belonging to previous runs.
-- At most one 32-event page retained in memory in the usual case.
local function flush(r)
  if r.busy or r.error then return end
  r.busy=true;r.dirty=false
  local file=r.path..'-'..r.page..'.tsv'
  local block=table.concat(r.rows,'\n')..'\n'
  if #r.rows>=33 then r.rows={header};r.page=r.page+1 end
  io.saveAsync(file,block,function(err)
    r.busy=false
    if err then r.error=true;U.report('damage log','write failed')
    elseif r.dirty then
      if not pcall(flush,r) then r.error=true;U.report('damage log','queue failed') end
    end
  end)
end
local function archive(o,event)
  local r=o.damageFile
  if not r then
    local root=U.root()
    if not root or not U.ensure(root) or not U.ensure(root..'/damage') then error('folder unavailable') end
    local dir=root..'/damage/ch-'..tostring(os.time())..'-'
    local id=1
    while io.fileExists(dir..id..'-1.tsv') do id=id+1 end
    r={path=dir..id,rows={header},page=1}
    o.damageFile=r
  end
  if r.error or #r.rows>64 then return end
  r.rows[#r.rows+1]=event
  r.dirty=true
  flush(r)
end
local function emit(o,q,now)
  local e=q.event
  if not e then return end
  q.event=nil
  if not o.settings.damageLog then return end
  local a,b=numbers(e.before),numbers(now)
  local tag=table.concat({U.clean(o.profile.id),U.clean(o.track.id),U.clean(o.track.layout),
    o.damageSegment or 1,e.lap or '',string.format('%.3f',e.t),e.kind,e.other or '',e.depth or '',e.x or '',e.z or ''},'\t')
  U.report('damage',tag..'\tbefore='..a..'\tafter='..b)
  if not o.damageError then
    local ok=pcall(archive,o,tag..'\tbefore\t'..a..'\n'..tag..'\tafter\t'..b)
    if not ok then o.damageError=true;U.report('damage log','unavailable') end
  end
end
function D.finish(o)
  local q=o.damage
  if q and q.event then emit(o,q,q.last) end
  o.damage=nil
end
function D.sample(o,c,s)
  local v=o.vehicle
  local q=o.damage
  if not o.started or not v.driver or o.finished then
    if q then D.finish(o) end
    return
  end
  if not q then
    q={last={},current={},nextEvent=0}
    o.damage=q
  end
  local sample=v.wheels[1].version
  if q.version==sample and not v.hitEvent and v.engine==q.last[13] and v.gearbox==q.last[14] and (v.gain or 0)==0 then return end
  local now,last=q.current,q.last
  local lo,hi=D.thresholds(o)
  local calibration=q.bodyLimit~=lo or q.highLimit~=hi
  q.bodyLimit,q.highLimit=lo,hi
  read(now,v,c)
  local delta=q.version and changed(now,last)
  local functional=evidence(q,v,now,o.t)
  local low=q.pullLow
  if low and ((now[low] or 0)<8 or (now[low] or 0)<(last[low] or 0)) then
    q.pullLow=nil;q.pull=nil
  end
  if s and not q.pullFault then
    local ok,why=pcall(Pull.observe,o,q,c,s)
    if not ok then q.pullFault=true;U.report('acceleration comparison',why) end
  end
  if low~=q.pullLow then functional=true end
  if not q.version or calibration or delta or functional or v.engine~=last[13] or v.gearbox~=last[14] or v.pitBox then classify(q,v)
  else
    for j=1,8 do if now[j]~=last[j] then classify(q,v);break end end
  end
  local t=o.t
  if v.pitBox then
    if q.event then emit(o,q,last) end
    q.alert=nil
  elseif o.settings.damageLog then
    local hit=v.hitEvent and v.hits[v.hitIndex]
    if hit and hit.time~=t then hit=nil end
    local kind=hit and hit.kind
    if q.event and (t-q.event.t>=.30 or kind and kind=='car' and hit.with~=q.event.other) then emit(o,q,last) end
    if q.version and not q.event and (kind or q.alert or delta and t>=q.nextEvent) then
      local before={}
      for j=1,22 do before[j]=last[j] end
      q.event={t=t,before=before,kind=kind or functional and 'persistent' or 'change',other=hit and hit.with,depth=hit and hit.depth,
        x=hit and hit.x,z=hit and hit.z,lap=o.laps and o.laps.lap}
      q.nextEvent=t+.50
    elseif q.event and kind and q.event.kind=='change' then
      local e=q.event
      e.kind,e.other,e.depth,e.x,e.z=kind,hit.with,hit.depth,hit.x,hit.z
    end
  else q.event=nil end
  q.version=sample;q.last,q.current=now,last
end
return D

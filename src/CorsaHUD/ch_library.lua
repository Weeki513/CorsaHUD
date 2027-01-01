-- Long term records contain lap statistics and deduplicated setup strings
-- only. Reading, ranking, compression and atomic replace run off the HUD thread.
local M={}
local Profile=require('ch_ghost_profile')
local maxTotal,maxProfile=8*1024*1024,128*1024
local fields={'psi','hot','target','core','wear','delta','gain','lo','hi'}
local function id(c)
  local key=table.concat({c.car,c.track,c.layout,c.patch,c.identity or '',math.floor(c.length+.5)},'\t')
  local n=17
  for i=1,#key do n=(n*131+key:byte(i))%2147483647 end
  return key,string.format('driver-%010d.json',n)
end
M.id=id
local function clean(b)
  for _,name in ipairs(fields) do
    local a=b[name] or {}
    for i=1,4 do if type(a[i])~='number' then a[i]=nil end end
    b[name]=a
  end
  return b
end
local function pack(b)
  local t={}
  for k,v in pairs(b) do t[k]=v end
  for _,name in ipairs(fields) do
    local a=b[name] or {}
    local x={}
    for i=1,4 do x[i]=a[i] or false end
    t[name]=x
  end
  return t
end
local function read(c,contents)
  local key,file=id(c)
  local path=c.cache..'/'..file
  local raw=contents or io.load(path,'')
  if not raw or #raw==0 then return {schema=1,key=key,laps={},stops={}},path,file end
  if #raw>maxProfile then return nil end
  local ok,data=pcall(JSON.parse,raw)
  if not ok or type(data)~='table' or data.schema~=1 or data.key~=key or type(data.laps)~='table'
      or type(data.setups)~='table' or type(data.stops)~='table' then return nil end
  for _,b in ipairs(data.laps) do
    if type(b)~='table' or not data.setups[b.setup] or type(b.ms)~='number' or type(b.lap)~='number'
        or type(b.key)~='string' or not b.key:match('^ch%-%d+%-%d+$') then return nil end
    b.setup=data.setups[b.setup];clean(b)
  end
  data.setups=nil
  return data,path,file
end
M.read=read
local function encode(data)
  local setups,idx,laps={},{},{}
  for i,b in ipairs(data.laps) do
    local s=b.setup or ''
    if not idx[s] then setups[#setups+1]=s;idx[s]=#setups end
    local a=pack(b);a.setup=idx[s];laps[i]=a
  end
  return JSON.stringify({schema=1,key=data.key,setups=setups,laps=laps,stops=data.stops,
    title=data.title,high=data.high,low=data.low,line=data.line})
end
-- Preserve a personal best and the most repeatable three consecutive laps
-- in each temperature/tyre/weather class, then distinct cold settings and
-- recent observations. Never merge laps from different sessions.
local function shrink(data)
  local records,keep,seen,series,builds={},{},{},{},{}
  local quickest
  local repeats={}
  local list=data.laps
  local function same(a,b)
    if not a or a.sensorOnly or a.changed or a.key~=b.key or a.set~=b.set or a.tyre~=b.tyre
       or a.segment~=b.segment or a.lap+1~=b.lap or a.setup~=b.setup or a.tc~=b.tc or a.abs~=b.abs
       or a.bias~=b.bias or a.ers~=b.ers then return false end
    for j=1,4 do if a.psi[j]~=b.psi[j] then return false end end
    return true
  end
  for i,b in ipairs(list) do
    local k=table.concat({b.tyre,b.code,math.floor((b.temp or 0)/5),math.floor((b.wet or 0)*8),b.wearRate or -1,b.fuelRate or -1},'/')
    if not b.sensorOnly and not b.changed then
      if not records[k] or list[records[k]].ms>b.ms then records[k]=i end
      if not quickest or list[quickest].ms>b.ms then quickest=i end
      local key=Profile.setup(b.setup,b)
      -- Keep at least one small comparison group per configuration where
      -- space permits. A lone fastest sample cannot establish repeatability.
      if key then
        local trial=k..'/'..key
        local recent=repeats[trial] or {}
        if #recent==3 then table.remove(recent,1) end
        recent[#recent+1]=i;repeats[trial]=recent
      end
      if key and (not builds[key] or list[builds[key]].ms>b.ms) then builds[key]=i end
      if same(list[i-1],b) and same(list[i-2],list[i-1]) then
        local x,y,z=b.ms,list[i-1].ms,list[i-2].ms
        local d=(x-y)^2+(x-z)^2+(y-z)^2
        if not series[k] or series[k].d>d then series[k]={d=d,i=i} end
      end
    end
    for j=1,4 do k=k..'/'..tostring(b.psi[j] or '') end
    seen[k]=i
  end
  for _,i in pairs(seen) do keep[i]=2 end
  for _,recent in pairs(repeats) do
    if #recent==3 then for _,i in ipairs(recent) do keep[i]=3 end end
  end
  for _,s in pairs(series) do for i=s.i-2,s.i do keep[i]=3 end end
  for _,i in pairs(builds) do keep[i]=math.max(3.5,keep[i] or 0) end
  for _,i in pairs(records) do keep[i]=4 end
  for i,b in ipairs(list) do if b.trail then keep[i]=5 end end
  if quickest then keep[quickest]=6 end
  local ranked={}
  for i,b in ipairs(list) do ranked[i]={i=i,p=keep[i] or (b.sensorOnly and 0 or 1)} end
  table.sort(ranked,function(a,b) if a.p==b.p then return a.i>b.i end;return a.p>b.p end)
  local chosen={}
  for i=1,math.floor(#list*.78) do chosen[ranked[i].i]=true end
  local out={}
  for i,b in ipairs(list) do if chosen[i] then out[#out+1]=b end end
  data.laps=out
end
function M.collect(c,fn)
  if not c.cache or not c.length or not JSON then return true end
  local d=read(c)
  if not d then return false end
  local runs,keys={},{}
  local function get(k)
    if not runs[k] then keys[#keys+1]=k;runs[k]={laps={},stops={}} end
    return runs[k]
  end
  for _,b in ipairs(d.laps) do
    if b.key~=c.skip then local a=get(b.key).laps;a[#a+1]=b end
  end
  for _,p in ipairs(d.stops) do
    if p.key and p.key~=c.skip then local a=get(p.key).stops;a[#a+1]=p end
  end
  for _,k in ipairs(keys) do fn(runs[k],k) end
  return true
end
function M.store(c)
  if not io.dirExists(c.cache) then io.createDir(c.cache) end
  local data,path,name=read(c)
  if not data then return 'FORMAT' end
  local used=0
  io.scanDir(c.cache,'*',function(k,v)
    if k~=name and k~=name..'.new' and not v.isDirectory then
      used=used+math.ceil((tonumber(v.fileSize) or 0)/4096)*4096
    end
  end)
  local limit=math.min(maxProfile,maxTotal-used)
  if limit<4096 then return 'HISTORY LIMIT' end
  if c.title then data.title=c.title end
  if c.line and not data.line then data.line=c.line end
  if c.high and c.low then data.high=c.high;data.low=c.low end
  local batch=JSON.parse(c.items)
  for _,b in ipairs(batch.laps or {}) do
    local tail=data.laps[#data.laps]
    if not tail or tail.key~=c.run or tail.segment~=b.segment or tail.lap~=b.lap then
      b.trace=require('ch_reference').pack(b.trace)
      b.key=c.run;data.laps[#data.laps+1]=clean(b)
    end
  end
  for _,s in ipairs(batch.stops or {}) do
    s.key=c.run;data.stops[#data.stops+1]=s
    if #data.stops>32 then table.remove(data.stops,1) end
  end
  -- Keep the fastest playable line per actual setup while it fits. Under
  -- pressure, shed secondary setup paths first, preserving the quickest
  -- lines per peer group before resorting to timing-only history.
  local records,builds={},{}
  for _,b in ipairs(data.laps) do
    if b.trace and b.trail and not b.sensorOnly and not b.changed then
      local k=table.concat({b.tyre,b.code,math.floor((b.temp or 0)/5),math.floor((b.wet or 0)*8),b.wearRate or -1,b.fuelRate or -1},'/')
      if not records[k] or records[k].ms>b.ms then records[k]=b end
      local cfg=Profile.setup(b.setup,b)
      if cfg and (not builds[cfg] or builds[cfg].ms>b.ms) then builds[cfg]=b end
    end
  end
  local rank,quickest,bytes={},nil,0
  for _,b in pairs(builds) do rank[b]=1 end
  for _,b in pairs(records) do
    rank[b]=2
    if not quickest or b.ms<quickest.ms then quickest=b end
  end
  if quickest then rank[quickest]=3 end
  local function discard(b) b.trail=nil;b.braking=nil;b.forces=nil end
  for _,b in ipairs(data.laps) do
    if not rank[b] then discard(b)
    else bytes=bytes+#b.trail end
  end
  local body=encode(data)
  -- Drop optional G samples before sacrificing a stored lap or geometry.
  -- A path with no G samples can still supply a labelled kinematic estimate.
  if #body>limit then
    for pass=1,3 do
      for _,b in ipairs(data.laps) do
        if rank[b]==pass and b.forces and #body>limit then b.forces=nil;body=encode(data) end
      end
    end
  end
  -- Leave room for statistics but keep the fastest playable lap across
  -- compactions. Otherwise a full profile loses every path at once.
  local function trim(lastRank,reserve)
    if #body<=limit then return end
    for pass=1,lastRank do
      for _,b in ipairs(data.laps) do
        if b.trail and rank[b]==pass and bytes>reserve then
          bytes=bytes-#b.trail
          discard(b);body=encode(data)
          if #body<=limit then return end
        end
      end
    end
  end
  trim(2,limit*.45)
  while #body>limit and #data.laps>4 do shrink(data);body=encode(data) end
  trim(3,0)
  if #body>limit then return 'HISTORY LIMIT' end
  local tmp=path..'.new'
  if not io.save(tmp,body,true) or io.load(tmp,'')~=body or not io.move(tmp,path,true) then return 'HISTORY WRITE' end
  return 'OK'
end
-- A worker is started only on a qualified lap or on leaving the pit lane.
function M.push(r,t)
  if r.libraryBusy or r.libraryError or (#t.laps==0 and #t.stops==0) then return end
  local laps={}
  for i,b in ipairs(t.laps) do laps[i]=pack(b) end
  local cfg=r.libraryConfig
  cfg.items=JSON.stringify({laps=laps,stops=t.stops})
  t.laps={};t.stops={};r.libraryBusy=true
  local function done(err,reply)
    r.libraryBusy=nil
    if err or reply~='OK' then
      r.libraryError=tostring(err or reply or 'HISTORY ERROR')
      require('ch_utils').report('history write',r.libraryError)
    else
      r.librarySaved=(r.librarySaved or 0)+#laps
      for _,lap in ipairs(laps) do
        if not lap.sensorOnly and not lap.changed then
          r.guideRevision=(r.guideRevision or 0)+1;break
        end
      end
      M.push(r,t)
    end
  end
  local ok,err=pcall(ac.startBackgroundWorker,'ch_library_worker',cfg,done)
  if not ok then done(err) end
end
return M

-- Compact fallback for post-session analysis. Never used by live timing, the
-- engineer or the driver library. Only recycle our own numbered journal slots.
local U=require('ch_utils')
local J={}
local owner='#CorsaHUD review 1'
local slots,limit=512,32768  -- 16 MiB maximum, excluding directory metadata
local keys={'FL','FR','RL','RR'}
local names='row segment stampMs lap lapMs progress sector valid prevMs prevValid speed pit box tyreSet compound compoundCode fuel tank fuelRate wearRate airC trackC grip wet engineLife gearbox damageFront damageRear damageLeft damageRight place flags penalty wheelsOut ballast restrictor tc abs bias totalLaps cars contact trafficM gas brake steer tcAction absAction impact'
for i=1,4 do
  for name in ('coldPSI psi targetPSI coreC insideC middleC outsideC loC hiC wear suspension'):gmatch('%S+') do
    names=names..' '..keys[i]..'_'..name
  end
end
local header=names:gsub(' ','\t')..'\tgear\trpm\tposX\tposZ\tlapCutsCount\tgLat\tgLong\n'
local index,scale={},{}
function J.columns(cols)
  local lookup={}
  for i,k in ipairs(cols) do lookup[k]=i end
  index={};scale={}
  for k in names:gmatch('%S+') do
    local i=#index+1
    index[i]=assert(lookup[k])
    if k=='progress' then scale[i]=1000000
    elseif k=='gas' or k=='brake' or k=='grip' or k=='wet' then scale[i]=1000
    elseif k:match('_wear$') or k:match('_suspension$') then scale[i]=100000 end
  end
end
local function start(r)
  if r.field and r.field.dir then
    -- The full driver streams live alongside the grid. Only journal the
    -- UI decisions here, without repeating 5 Hz measurements.
    return {dir=r.field.dir,run=r.key,pos=1,part=0,meta=r.meta:gsub('^#CHUD\t1\t','#CHREV\t1\t'),
      lines={},notes={},bytes=0,count=0,pending=0,id=r.ext.identity}
  end
  local dir=U.root()..'/history'
  if not U.ensure(dir) then return end
  dir=dir..'/review'
  local marker=dir..'/owner.txt'
  if not io.dirExists(dir) then
    if not U.ensure(dir) or not io.save(marker,owner,true) then return end
  end
  if io.load(marker,'')~=owner then return end
  local pos=tonumber(io.load(dir..'/next.txt','')) or 1
  if pos<1 or pos>slots or pos~=math.floor(pos) then pos=1 end
  -- A crash may leave the cursor behind. Recover from directory metadata
  -- once, without reading the contents of the 512 slots. On an ordinary
  -- close use the saved cursor (including on coarse timestamp filesystems).
  local cursor,newest,last,used=0,0,nil,{}
  io.scanDir(dir,'*',function(file,a)
    if a.isDirectory then return end
    local stamp=tonumber(a.lastWriteTime) or 0
    if file=='next.txt' then cursor=stamp;return end
    local i=tonumber(file:match('^slot%-(%d%d%d%d)%.rev$'))
    if not i or i<1 or i>slots then return end
    used[i]=true
    if stamp>newest or stamp==newest and last and (i-pos)%slots>(last-pos)%slots then
      newest=stamp;last=i
    end
  end)
  if last and newest>cursor then pos=last%slots+1 end
  if used[pos] then
    -- Also works when Wine omits timestamps on a fresh, partial ring.
    for n=1,slots-1 do
      local i=(pos+n-1)%slots+1
      if not used[i] then pos=i;break end
    end
  end
  return {dir=dir,pos=pos,part=0,meta=r.meta:gsub('^#CHUD\t1\t','#CHREV\t1\t'),
    lines={},notes={},bytes=0,cells={},count=0,pending=0,id=r.ext.identity}
end
local function flush(q,final)
  if q.count==0 and #q.notes==0 then return end
  local body=q.meta..'\t'..(q.part+1)..'\t'..q.id..'\n'..header..table.concat(q.lines)..table.concat(q.notes)..'#end\t'..q.count..'\n'
  if #body>limit or not final and q.pending>=3 then error('journal budget') end
  local path=q.dir..(q.run and string.format('/%s-%06d.rev',q.run,q.part+1) or string.format('/slot-%04d.rev',q.pos))
  q.pos=q.pos%slots+1
  q.part=q.part+1;q.changed=true
  q.lines={};q.notes={};q.bytes=0;q.count=0;q.setup=nil
  if final then
    if not io.save(path,body,true) then error('journal tail') end
  else
    q.pending=q.pending+1
    io.saveAsync(path,body,function(err)
      q.pending=q.pending-1
      if err then q.failed=true;U.report('review',err) end
    end)
  end
end
local function pack(v)
  if type(v)~='number' then return v or '' end
  return math.floor(v*100+.5)*.01
end
local function append(r,o,b,c)
  local q=r.review
  if not q then
    q=start(r)
    if not q then error('journal unavailable') end
    r.review=q
  end
  if q.failed or q.run then return end
  local a=q.cells
  for i,k in ipairs(index) do
    local v=b[k]
    local m=scale[i]
    if m and type(v)=='number' then a[i]=math.floor(v*m+.5)/m
    else a[i]=pack(v) end
  end
  local pos=o.vehicle.position
  local n=#index
  a[n+1]=o.vehicle.gear or '';a[n+2]=pack(o.vehicle.rpm)
  a[n+3]=pack(pos and pos.x);a[n+4]=pack(pos and pos.z)
  a[n+5]=pack(c and c.lapCutsCount)
  a[n+6]=pack(o.vehicle.gLat);a[n+7]=pack(o.vehicle.gLong)
  local line=table.concat(a,'\t')..'\n'
  local setup=r.ext.setup or ''
  if #setup>12000 then setup='' end
  if q.bytes+#line+(setup~=q.setup and #setup+32 or 0)>limit-1800 then flush(q,false) end
  if setup~=q.setup then
    line='#setup\t'..r.rows..'\t'..setup..'\n'..line
    q.setup=setup
  end
  q.lines[#q.lines+1]=line;q.count=q.count+1;q.bytes=q.bytes+#line
end
local function disable(r,e)
  r.reviewOff=true
  U.report('review',tostring(e))
end
function J.sample(r,o,b,c)
  if r.reviewOff or not r.ring or r.ai or not o.settings.history then return end
  local ok,e=pcall(append,r,o,b,c)
  if not ok then disable(r,e) end
end
-- Only checkpoint at release. A forced lap flush during driving must
-- never wait for the OS to overwrite a tiny file on the render thread.
local function checkpoint(q,final)
  flush(q,final)
  if final and q.changed and not q.run then
    if not io.save(q.dir..'/next.txt',tostring(q.pos),true) then error('journal pointer') end
    q.changed=nil
  end
end
function J.flush(r,final)
  if r.review and not r.reviewOff then
    local ok,e=pcall(checkpoint,r.review,final)
    if not ok then disable(r,e) end
  end
end
-- These stages are UI decisions. Neither one asserts delivery to the AC menu.
local function note(o,a,stage)
  local r=o.rec
  if not r or not r.active or not r.review or r.reviewOff or not o.settings.history or not o.settings.telemetry then return end
  local q=r.review
  local p=a.plan
  if not p or not p.tyre or p.mode==4 and stage~='dismissed' then return end
  local tyre=a.tyres and a.tyres[p.tyre]
  local fields={p.fuel or '-',tyre and U.short(tyre.code,12):gsub('/','') or 'NONE'}
  for i=1,4 do
    local w=o.vehicle.wheels[i]
    fields[i+2]=tyre and w.static and p.psi and p.psi[i] and math.floor(w.static+.5)+p.psi[i] or '-'
  end
  fields[7]=({'NO','FRONT','REAR','BOTH','YES'})[p.body] or '-'
  fields[8]=p.susp and 'YES' or 'NO';fields[9]=p.engine and 'YES' or 'NO'
  local line=table.concat({'#note',r.segment,o.vehicle.stamp or '',o.laps.lap or '',stage,
    table.concat(fields,'/'),p.lap or '',os.time(),p.mode or ''},'\t')..'\n'
  if q.bytes+#line>limit-1800 then flush(q,false) end
  q.notes[#q.notes+1]=line;q.bytes=q.bytes+#line
end
function J.note(o,a,stage)
  local ok,e=pcall(note,o,a,stage)
  if not ok then U.report('review note',tostring(e)) end
end
return J

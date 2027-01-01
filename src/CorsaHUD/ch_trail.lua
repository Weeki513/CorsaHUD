-- Time-sampled driver path. Only a qualified clean lap can retain one.
-- Coordinates stay local to AC, in centimetres. A second difference keeps
-- straight sections cheap and avoids changing the existing CHUD schema.
local U=require('ch_utils')
local G=require('ch_gdata')
local M={}
local floor,abs,min,max=math.floor,math.abs,math.min,math.max
local function round(n) return floor(n*100+.5) end
local function append(t,value)
  local u=value<0 and -2*value-1 or 2*value
  while u>=28 do t[#t+1]=string.char(63+u%28);u=floor(u/28) end
  t[#t+1]=string.char(35+u)
end
local function encode(a,i,n)
  local x=round(n)
  local v=x-(a.pos[i] or 0)
  append(a.data,v-(a.step[i] or 0))
  a.step[i],a.pos[i]=v,x
end
local function valid(x) return type(x)=='number' and x>-1000000 and x<1000000 end
-- Sparse pedal transitions are kept with the trajectory. No synthetic brake
-- timing from deceleration: coasting and downshifts must keep lamps dark.
local function pedal(a,t,value)
  if not valid(value) or value<0 or value>1 or not a.edges then a.edges=nil;return end
  local on=value>=(a.on and .025 or .055)
  if on~=a.on then
    if #a.edges>=512 then a.edges=nil;return end
    a.edges[#a.edges+1]=floor(t+.5)
    a.on=on
  end
end
function M.events(text,ms)
  if type(text)~='string' or #text>4096 or text:find('[^0-9,]') then return end
  local list={}
  if text=='' then return list end
  for part in (text..','):gmatch('([^,]*),') do
    local n=tonumber(part)
    if not n or n<(list[#list] or 0) or n>ms or #list>=512 then return end
    list[#list+1]=n
  end
  return list
end
function M.brake(list,t)
  if not list then return false end
  local lo,hi=0,#list+1
  while hi-lo>1 do
    local j=floor((hi+lo)*.5)
    if list[j]<=t then lo=j else hi=j end
  end
  return lo%2==1
end
local function feed(a,t,x,y,z,brake,gLat,gLong)
  if a.bad then return end
  if not valid(t) or t<0 or t>1800000 or not valid(x) or not valid(y) or not valid(z)
    or t<a.t or t-a.t>350 or not a.x and t>130 then a.bad=true;return end
  if a.x and (x-a.x)^2+(z-a.z)^2>(2+(t-a.t)*.19)^2 then a.bad=true;return end
  pedal(a,t,brake)
  G.feed(a,t,gLat,gLong)
  local pt=a.t
  local px,py,pz=a.x or x,a.y or y,a.z or z
  while a.next<=t do
    local u=t==pt and 0 or (a.next-pt)/(t-pt)
    encode(a,1,px+(x-px)*u);encode(a,2,py+(y-py)*u);encode(a,3,pz+(z-pz)*u)
    a.count=a.count+1;a.next=a.count*1000/a.hz
    if #a.data>76000 then a.bad=true;return end
  end
  a.t,a.x,a.y,a.z=t,x,y,z
end
local function new(segment,lap,hz)
  return {segment=segment,lap=lap,hz=hz or 30,count=0,edges={},on=false,t=0,next=0,pos={},step={},data={}}
end
local function finish(a,ms,prefix)
  if a and not a.bad and a.x and ms and ms>=10000 and ms<=1800000
      and a.t<=ms and ms-a.t<=260 and a.next>=ms-260 then
    if not a.encoded then
      a.encoded=(a.hz==15 and 'V' or prefix)..table.concat(a.data)
      a.pedals=a.edges and table.concat(a.edges,',')
      a.forces=G.finish(a)
    end
    return a.encoded,a.pedals,a.forces
  end
end
local function near(x,y,d) return not x or not y or abs(x-y)<=d end
function M.similar(env,q)
  if not env or not q then return true end
  return near(env.temp,q.temp,4) and near(env.air,q.air,5) and near(env.grip,q.grip,.02)
    and near(env.wet,q.wet,.1) and (not env.wet or not q.wet or (env.wet>.12)==(q.wet>.12))
end
local function keep(r,b)
  if not b.tyre or not b.code then return end
  r.paths=r.paths or {}
  local prior=r.paths[b.tyre]
  if prior and prior.code==b.code and M.similar(prior.env,b.env) and (prior.ms<b.ms or prior.ms==b.ms and not prior.visual) then return end
  r.paths[b.tyre]=b
  r.pathVersion=(r.pathVersion or 0)+1
end
-- This private in-memory line can bridge a gap in the much stricter
-- setup archive. It is never sent to the PR, pace, coach or setup code.
local function visual(r,l)
  local a,q=r.priorPath,l.completed
  if not q or not l.previousGood or not a or not a.solo or a.blocked or a.used
      or a.segment~=r.segment or not a.lap or a.lap+1~=l.n then return end
  a.used=true
  local prior=r.paths and r.paths[a.tyre]
  if prior and prior.code==a.code and M.similar(prior.env,a.env) and prior.ms<=q.duration then return end
  local trail,braking,forces=finish(a,q.duration,'Z')
  if trail then
    keep(r,{visual=true,tyre=a.tyre,code=a.code,ms=q.duration,trace=q,trail=trail,braking=braking,forces=forces,env=a.env})
  end
end
local function blocked(a,v,c,o,s)
  if v.compoundIndex~=a.tyre or v.compound~=a.code or a.set~=o.tyreSet or v.pitLane or v.pitBox
      or (v.speed or 0)<8 or U.impact(v)
      or (c.wheelsOutside or 0)>2 or (v.penalty or 0)>0 or (v.engine or 1000)<900 or (v.gearbox or 0)>.1
      or v.raceFlag==2 or v.raceFlag==8 or v.raceFlag==9 or s.carsCount~=1 then return true end
  for i=1,4 do
    local w=v.wheels and v.wheels[i]
    if (v.damage and v.damage[i] or 0)>8 or w and (w.blown or (w.susp or 0)>.01) then return true end
  end
  return false
end
function M.sample(r,l,c,o,s)
  local a=r.recordPath
  if not a or a.segment~=r.segment or a.lap~=l.n then
    r.priorPath=a
    -- A 30 Hz Nordschleife lap can exhaust the geometry budget. Retain
    -- the full circuit at 15 Hz with the same cubic playback interpolation.
    a=new(r.segment,l.n,o and o.track and (o.track.length or 0)>11000 and 15 or 30);r.recordPath=a
    if o and s and s.raceSessionType==1 and s.carsCount==1 and not s.isOnlineRace then
      a.solo=true;a.set=o.tyreSet;a.tyre=o.vehicle.compoundIndex;a.code=o.vehicle.compound
      a.env={temp=s.roadTemperature,air=s.ambientTemperature,wet=s.rainWetness,grip=s.roadGrip}
    end
  end
  if r.priorPath and l.completed then visual(r,l) end
  local p=c.bodyTransform and c.bodyTransform.position or c.position
  if not l.valid or not l.begin or not p then a.bad=true;return end
  if a.solo and not a.blocked then a.blocked=blocked(a,o.vehicle,c,o,s) end
  local v=o and o.vehicle
  feed(a,l.ms,p.x,p.y,p.z,c.brake,v and v.gLat,v and v.gLong)
end
function M.attach(r,b)
  local a=r.priorPath
  if not a or not b or b.sensorOnly or b.changed or not b.trace or a.segment~=b.segment or a.lap~=b.lap then return end
  b.trail,b.braking,b.forces=finish(a,b.ms,'Z')
  r.priorPath=nil
  if b.trail then
    local path={ms=b.ms,tyre=b.tyre,code=b.code,trail=b.trail,braking=b.braking,forces=b.forces,trace=b.trace,env=a.env}
    keep(r,path)
    if not r.fastPath or r.fastPath.tyre~=b.tyre or b.ms<r.fastPath.ms
        or not M.similar(r.fastPath.env,a.env) then r.fastPath=path end
  end
end
function M.decode(text,ms)
  if type(text)~='string' or not valid(ms) or ms<10000 or ms>1800000 or #text>76016 then return end
  local flag=text:sub(1,1)
  if flag~='Y' and flag~='X' and flag~='Z' and flag~='V' then return end
  local a={x={},y={},z={},n=0,stepMs=flag=='Z' and 1000/30 or flag=='V' and 1000/15 or 100,ground=flag=='X',ms=ms}
  local v,d={0,0,0},{0,0,0}
  local cols={a.x,a.y,a.z}
  local u,m,k=0,1,1
  for i=2,#text do
    local b=text:byte(i)-35
    if b<0 or b>=56 or m>28^6 then return end
    u=u+(b%28)*m
    if b>=28 then m=m*28
    else
      d[k]=d[k]+(u%2==0 and u/2 or -(u+1)/2)
      v[k]=v[k]+d[k]
      if abs(v[k])>100000000 or (a.n>=1 and abs(d[k])>2200) then return end
      cols[k][a.n+1]=v[k]*.01
      k=k+1;u=0;m=1
      if k==4 then k=1;a.n=a.n+1 end
    end
  end
  a.last=(a.n-1)*a.stepMs
  if m==1 and k==1 and a.last<=ms+.0001 and a.last>=ms-260-a.stepMs then return a end
end
-- A pace cap only limits the visual playback. A negative gap means the
-- driver is ahead. It is never converted into an artificial lead.
function M.clock(ms,ref,limit)
  if not ms or not ref then return end
  if limit and limit>0 then return min(ms,ref+limit) end
  return ms
end
local function interpolate(a,j,u)
  local b,c=a[j],a[j+1]
  local m=(c-(a[j-1] or 2*b-c))*.5
  local n=((a[j+2] or 2*c-b)-b)*.5
  return b+u*(m+u*(3*(c-b)-2*m-n+u*(2*(b-c)+m+n)))
end
function M.sampleAt(a,ms)
  if not a or not ms or ms<0 or ms>a.last then return end
  local x=ms/a.stepMs
  local i=min(floor(x)+1,a.n-1)
  local u=x-i+1
  return interpolate(a.x,i,u),interpolate(a.y,i,u),interpolate(a.z,i,u)
end
-- Import a qualifying pre-2.2 lap from the rotating 20 Hz slots or a
-- legacy export. They have X/Z only. Height is sampled from the road later.
-- This function must only run on a worker thread.
function M.recover(c,b)
  if not c or not c.path or not b or not b.src or not b.src:match('^ch%-%d+%-%d+$')
    or not b.segment or not b.lap or not b.ms or b.ms>1800000 or not b.trace then return end
  local signature=table.concat({'#CHPATH1',b.src,b.segment,b.lap,b.ms,c.car,c.track,c.layout,c.patch,c.identity or ''},'\t')..'\n'
  local file=c.cache and c.cache..'/guide.tsv'
  local saved=file and io.load(file,'') or ''
  if saved:sub(1,#signature)==signature and M.decode(saved:sub(#signature+1),b.ms) then
    b.trail=b.trail or saved:sub(#signature+1)
  end
  local stops=c.cache and c.cache..'/guide-pedal.tsv'
  local cached=stops and io.load(stops,'') or ''
  if b.trail and cached:sub(1,#signature)==signature then
    local list=cached:sub(#signature+1)
    if M.events(list,b.ms) then return b.trail,list end
  end
  local dir=c.path..'/'..b.src
  local legacy=io.dirExists(dir)
  if not legacy and c.cache then
    local bundle=c.cache:gsub('/history$','/field/')..b.src
    if io.load(bundle..'/owner.txt','')=='#CorsaHUD field 1\t'..b.src then dir=bundle;legacy=true end
  end
  if not legacy then dir=c.path..'/recent' end
  if not io.dirExists(dir) then return end
  local entries={}
  io.scanDir(dir,'*.tsv',function(k,attr)
    if not attr.isDirectory and (legacy and k:sub(1,#b.src+1)==b.src..'-' or k:match('^slot%-%d%d%d%d%.tsv$'))
       and (tonumber(attr.fileSize) or 0)<1048576 and #entries<2400 then
      entries[#entries+1]=dir..'/'..k
    end
  end)
  local selected={}
  for j,path in ipairs(entries) do
    local body=io.load(path,'')
    if body and body:sub(1,#b.src+9)=='#CHUD\t1\t'..b.src..'\t' then
      local h,rows,n=body:match('^([^\r\n]+)\r?\nrow\tsegment\t[^\n]*\n(.*)\n#end\t(%d+)%s*$')
      if n then
        local meta={}
        for x in (h..'\t'):gmatch('([^\t]*)\t') do meta[#meta+1]=x end
        if meta[4]~=c.car or meta[5]~=c.track or meta[6]~=c.layout or meta[10]~='DRIVER' or meta[12]~=c.patch
          or abs((tonumber(meta[8]) or 0)-c.length)>2 then return end
        local size=0
        local relevant={}
        for row in rows:gmatch('[^\r\n]+') do
          size=size+1
          local id,seg,lap,ms=row:match('^(%d+)\t(%d+)\t[^\t]+\t(%d+)\t(%d+)\t')
          if tonumber(seg)==b.segment and tonumber(lap)==b.lap-1 then
            local cols={}
            for v in (row..'\t'):gmatch('([^\t]*)\t') do cols[#cols+1]=v end
            if cols[18]~='1' or cols[19]~='0' or tonumber(cols[17])~=b.tyre then return end
            relevant[#relevant+1]={tonumber(id),tonumber(ms),tonumber(cols[29]),tonumber(cols[30]),tonumber(cols[11]),tonumber(cols[31]),tonumber(cols[32])}
          end
        end
        if size==tonumber(n) then
          for _,sample in ipairs(relevant) do
            if #selected>=20000 then return end
            selected[#selected+1]=sample
          end
        end
      end
    end
    if j%20==0 and os.sleep then os.sleep(0) end
  end
  table.sort(selected,function(u,v) return u[1]<v[1] end)
  local a=new(b.segment,b.lap,10)
  for j,r in ipairs(selected) do
    if j>1 and selected[j-1][1]+1~=r[1] then return end
    feed(a,r[2],r[3],0,r[4],r[5],r[6],r[7])
  end
  local data,braking,forces=finish(a,b.ms,'X')
  if not data or not M.decode(data,b.ms) then return end
  if not c.readOnly and braking and stops and (cached=='' or cached:sub(1,9)=='#CHPATH1\t') and io.save and io.move then
    local tmp=stops..'.new'
    local text=signature..braking
    if io.save(tmp,text,true) and io.load(tmp,'')==text then io.move(tmp,stops,true) end
  end
  if b.trail then return b.trail,braking,forces end
  if not c.readOnly and file and (saved=='' or saved:sub(1,9)=='#CHPATH1\t') and io.save and io.move then
    local tmp=file..'.new'
    local body=signature..data
    if io.save(tmp,body,true) and io.load(tmp,'')==body then io.move(tmp,file,true) end
  end
  return data,braking,forces
end
-- A rotated 20 Hz stream can lack the beginning of a lap. Only for a
-- separately qualified driver record, recover X/Z from a complete Studio
-- stream for that same lap. Never splice streams or promote a journal lap.
function M.review(c,b)
  if not c.cache or not c.identity or c.identity=='' or not b.trace or #b.trace~=1500 then return end
  local dir=c.cache..'/review'
  if io.load(dir..'/owner.txt','')~='#CorsaHUD review 1' then return end
  local names,rows={},{}
  io.scanDir(dir,'*.rev',function(k,a)
    if k:match('^slot%-%d%d%d%d%.rev$') and not a.isDirectory and #names<512
        and (tonumber(a.fileSize) or 0)<=32768 then names[#names+1]=k end
  end)
  local signature=table.concat({'#CHREV','1',b.src,c.car,c.track,c.layout},'\t')..'\t'
  local function split(s)
    local list={}
    for x in (s..'\t'):gmatch('([^\t]*)\t') do list[#list+1]=x end
    return list
  end
  for i,name in ipairs(names) do
    local body=io.load(dir..'/'..name,'')
    if body and #body<=32768 and body:sub(1,#signature)==signature then
      local head,labels,lines,count=body:match('^([^\r\n]+)\r?\n([^\r\n]+)\r?\n(.*)\n#end\t(%d+)%s*$')
      if not count then return end
      local h,col=split(head),{}
      if h[10]~='DRIVER' or h[12]~=c.patch or h[14]~=c.identity or abs((tonumber(h[8]) or 0)-c.length)>1 then return end
      for j,k in ipairs(split(labels)) do col[k]=j end
      local n=0
      for s in lines:gmatch('[^\r\n]+') do
        local id,seg,lap,t=s:match('^(%d+)\t(%d+)\t[^\t]+\t(%d+)\t(%d+)\t')
        if id then n=n+1 end
        if tonumber(seg)==b.segment and tonumber(lap)==b.lap-1 then
          local f=split(s)
          if f[col.valid]~='1' or f[col.pit]~='0' or f[col.box]~='0' or tonumber(f[col.compound])~=b.tyre
            or f[col.compoundCode]~=b.code or (tonumber(f[col.lapCutsCount]) or 0)>0 or #rows>12000 then return end
          local p=tonumber(f[col.progress])
          if not p or p<0 or p>1 then return end
          local z=p*#b.trace
          local j=min(#b.trace-1,floor(z))
          local left=j==0 and 0 or b.trace[j]
          if abs(left+(b.trace[j+1]-left)*(z-j)-tonumber(t))>200 then return end
          rows[#rows+1]={tonumber(id),tonumber(t),tonumber(f[col.posX]),tonumber(f[col.posZ]),tonumber(f[col.brake]),tonumber(f[col.gLat]),tonumber(f[col.gLong])}
        end
      end
      if n~=tonumber(count) then return end
    end
    if i%16==0 and os.sleep then os.sleep(0) end
  end
  table.sort(rows,function(o,p) return o[1]<p[1] end)
  local a=new(b.segment,b.lap-1,10)
  for i,r in ipairs(rows) do
    if i>1 and rows[i-1][1]>=r[1] then return end
    feed(a,r[2],r[3],0,r[4],r[5],r[6],r[7])
  end
  local text,braking,forces=finish(a,b.ms,'X')
  if text and M.decode(text,b.ms) then return text,braking,forces end
end
return M

-- Read-only worker. Pass a short list of winners across the Lua boundary,
-- then fetch geometry only for the requested record. Never write another
-- car into the timing, tyre, setup or coaching databases.
local U=require('ch_utils')
local Profile=require('ch_ghost_profile')
local Library=require('ch_library')
local R=require('ch_reference')
local T=require('ch_trail')
local Archive=require('ch_archive')
local M={}
local abs=math.abs
local function split(text)
  local cells={}
  for s in (text..'\t'):gmatch('([^\t]*)\t') do cells[#cells+1]=s end
  return cells
end
local function metadata(c,id,cache)
  if cache[id] then return cache[id] end
  local meta={}
  if c.models and Profile.car(id) then
    local ok,raw=pcall(io.load,c.models..'/'..id..'/ui/ui_car.json','')
    if ok and type(raw)=='string' and #raw>0 and #raw<262144 then
      -- Older mods can have unescaped lines in descriptions or a trailing
      -- comma. Keep the parser off the render thread and the input bounded.
      local clean=raw:gsub('^\239\187\191',''):gsub('[%c]',' '):gsub(',%s*([%]}])','%1')
      local parsed,data=pcall(JSON.parse,clean)
      if parsed and type(data)=='table' then meta=data
      else
        meta.name=raw:match('"name"%s*:%s*"([^"\\]+)"')
        meta.class=raw:match('"class"%s*:%s*"([^"\\]+)"')
        local tags=raw:match('"tags"%s*:%s*%[([^%]]-)%]') or ''
        meta.tags={}
        for tag in tags:gmatch('"([^"\\]+)"') do meta.tags[#meta.tags+1]=tag end
      end
    end
  end
  local b={name=meta.name,category=Profile.category(id,meta)}
  cache[id]=b
  return b
end
local function allowed(c,id,track,layout,patch,length,start,identity)
  return Profile.car(id) and c.track==track and c.layout==layout and patch==c.patch
    and length and abs(length-c.length)<=1 and (not start or not c.line or abs(start-c.line)<.0002)
    and (id~=c.car or not identity or identity=='' or identity==c.identity)
end
local function head(c,raw,key,ext)
  if type(raw)~='string' or #raw>1048576 then return end
  local h=split(raw:match('^([^\r\n]+)') or '')
  if h[1]~=(ext and '#CHENG' or '#CHUD') or h[2]~=(ext and '2' or '1') or h[3]~=key
      or h[10]~='DRIVER' or not tonumber(h[9])
      or not allowed(c,h[4],h[5],h[6],h[12],tonumber(h[8]),tonumber(h[9]),h[14]) then return end
  return h
end
local function config(c,id,identity)
  return {cache=c.cache,path=c.path,car=id,track=c.track,layout=c.layout,patch=c.patch,
    identity=identity or '',length=c.length,readOnly=true}
end
local function driver(c,name)
  if not name:match('^driver%-%d%d%d%d%d%d%d%d%d%d%.json$') then return end
  local raw=io.load(c.cache..'/'..name,'')
  if not raw or #raw>131072 or #raw<20 then return end
  local data=JSON.parse(raw)
  if type(data)~='table' or type(data.key)~='string' then return end
  local h=split(data.key)
  if #h~=6 or not allowed(c,h[1],h[2],h[3],h[4],tonumber(h[6]),data.line,h[5]) then return end
  local q=config(c,h[1],h[5])
  local _,file=Library.id(q)
  if file~=name then return end
  return Library.read(q,raw),q
end
-- Compact prior-version records are comparison paths only. They must not
-- fabricate tyre data or change the recommendation and training libraries.
local function retained(c,name)
  if #name~=42 or not name:match('^line%-%x+%.json$') then return end
  local raw=io.load(c.cache..'/records/'..name,'')
  if not raw or #raw>131072 or #raw<80 then return end
  local d=JSON.parse(raw)
  if type(d)~='table' or d.format~='CHPR1' or type(d.session)~='table' or type(d.lap)~='table' then return end
  local s,b=d.session,d.lap
  if not allowed(c,s.car,s.track,s.layout,s.patch,s.length,s.offset,s.physics)
    or type(b.key)~='string' or type(b.trace)~='string' or type(b.trail)~='string' then return end
  return {laps={b}},config(c,s.car,s.physics)
end
local function eligible(b)
  return not b.sensorOnly and not b.changed and U.num(b.ms,10000,3600000)
    and U.num(b.tyre,0,255) and type(b.code)=='string' and #b.code<=48
    and U.num(b.lap,0,100000) and U.num(b.segment,0,1000000)
end
local function add(wins,c,q,b,kind,file,run,model)
  if not eligible(b) or not run or not run:match('^ch%-%d+%-%d+$') then return end
  local id=q.car
  local build=id==c.car and Profile.setup(b.setup,b) or nil
  local meta={car=id,src=run,segment=b.segment,lap=b.lap+1,ms=b.ms,code=b.code,tyre=b.tyre,
    kind=kind,file=file,temp=U.num(b.temp),air=U.num(b.air),wet=U.num(b.wet),grip=U.num(b.grip),
    fuel=U.num(b.fuel),geometry=type(b.trail)=='string',timed=b.trace~=nil or kind=='old',
    title=model and model.title or nil,high=model and model.high,low=model and model.low}
  if Profile.newer(meta,wins.cars[id]) then wins.cars[id]=meta end
  if build and Profile.newer(meta,wins.setups[build]) then wins.setups[build]=meta end
end
-- CHUD 1 predates engineering telemetry. It has AC validity, clocks and
-- positions but no trusted setup. It may supply a comparison, never a PR.
local function legacy(c,q,key,wins)
  local dir=c.path..'/'..key
  local files={}
  io.scanDir(dir,'*.tsv',function(f,a)
    if not a.isDirectory and f:sub(1,#key+1)==key..'-' and f:sub(#key+2):match('^%d%d%d%d%d%d%.tsv$')
      and (tonumber(a.fileSize) or 0)<1048576 then files[#files+1]=f end
  end)
  table.sort(files)
  local b,prev
  for i,f in ipairs(files) do
    local raw=io.load(dir..'/'..f,'')
    local h=head(c,raw,key,false)
    if not h or h[4]~=q.car or tonumber(h[13])~=i then return end
    local rows,count=raw:match('^[^\r\n]+\r?\nrow\tsegment\t[^\n]*\n(.*)\n#end\t(%d+)%s*$')
    if not rows or select(2,rows:gsub('\n',''))+1~=tonumber(count) then return end
    for row in rows:gmatch('[^\r\n]+') do
      local a=split(row)
      local index,seg,lap,t,p,tyre=tonumber(a[1]),tonumber(a[2]),tonumber(a[4]),tonumber(a[5]),tonumber(a[6]),tonumber(a[17])
      if not index or not seg or not lap or not t or not p or not tyre then return end
      if not b or b.lap~=lap or b.segment~=seg then
        if b and seg==b.segment and lap==b.lap+1 and prev and prev+1==index
            and b.ok and b.p>.965 and a[21]=='1' then
          b.ms=tonumber(a[20])
          if b.ms and b.ms>=b.t and b.ms-b.t<=350 then add(wins,c,q,b,'old',nil,key) end
        end
        b={lap=lap,segment=seg,tyre=tyre,code='',ok=t<=130 and p<=.015,p=0,t=0}
      end
      if a[18]~='1' or a[19]~='0' or tyre~=b.tyre or t<b.t or t-b.t>350 or p<b.p-.002 or p-b.p>.055
        or p>1 or p<0 or prev and index~=prev+1 or (tonumber(a[28]) or 0)>.001 then b.ok=false end
      b.p=p;b.t=t;prev=index
    end
    if os.sleep and i%16==0 then os.sleep(0) end
  end
end
local function series(c,key,wins)
  local base=c.path..'/'..key..'/'..key..'-000001'
  local first=io.load(base..'.ch2','')
  local ext=first and first~=''
  local h=head(c,ext and first or io.load(base..'.tsv',''),key,ext)
  if not h then return end
  local id=h[4]
  local q=config(c,id,id==c.car and c.identity or h[14])
  if not ext then
    if wins then legacy(c,q,key,wins) end
    return nil,q
  end
  local data=Archive.series(q,key,first)
  if not data or data.bad~=0 then return end
  if wins then
    for _,b in ipairs(data.laps) do add(wins,c,q,b,'archive',nil,key) end
  end
  return data,q
end
-- Only ever use a validated same-folder, low-detail model. Locally
-- installed cars with no LOD can still be followed by their position.
local function model(c,id,d)
  if not c.models or not Profile.car(id) then return end
  local dir=c.models..'/'..id
  if not io.dirExists(dir) then return end
  if d and Profile.file(d.high) and Profile.file(d.low) and d.high:lower()~=d.low:lower()
     and io.fileExists(dir..'/'..d.high) and io.fileExists(dir..'/'..d.low) then return d.high,d.low end
  local map={}
  io.scanDir(dir,'*.kn5',function(k,a)
    if not a.isDirectory and Profile.file(k) then map[k:lower()]=k end
  end)
  -- Some folders include a vendor prefix which is absent from the
  -- model stem. Only pair files with the same exact, recognised stem.
  local base=id:lower()
  local bare=base:gsub('^ks_','')
  for _,suffix in ipairs({'c','2','b','1','d','3'}) do
    for k,name in pairs(map) do
      local prefix=k:match('^(.-)lod_?'..suffix..'%.kn5$')
      if prefix then
        local stem=prefix:gsub('[_%- ]+$','')
        if stem==base or stem==bare then
          local high=map[prefix..'loda.kn5'] or map[prefix..'lod_a.kn5'] or map[prefix..'lod0.kn5']
            or map[prefix..'lod_0.kn5'] or map[stem..'.kn5']
          if high then return high,name end
        end
      end
    end
  end
end
local function compact(c,w,cache)
  local result={cars={},setups={}}
  for id,l in pairs(w.cars) do
    -- Rank automatic stand-ins by whether a lightweight body exists.
    -- Check once per winning car, off the render thread. No model load.
    if l.geometry and id~=c.car and c.models then
      local ok,high,low=pcall(model,c,id,l)
      l.hasModel=ok and high~=nil and low~=nil
    end
    l.high=nil;l.low=nil
    local info=metadata(c,id,cache)
    l.title=Profile.title(l.title or info.name,id)
    l.category=info.category
    result.cars[#result.cars+1]=l
  end
  for k,l in pairs(w.setups) do
    l.title=w.cars[l.car].title
    result.setups[#result.setups+1]={key=k,lap=l}
  end
  return result
end
function M.index(c)
  local fresh,old={cars={},setups={}},{cars={},setups={}}
  local names,dirs={},{}
  if c.recent then
    local _,file=Library.id(c)
    names[1]=file
  elseif io.dirExists(c.cache) then
    io.scanDir(c.cache,'driver-*.json',function(name,a)
      if not a.isDirectory and name:match('^driver%-%d+%.json$') and (tonumber(a.fileSize) or 0)<=131072 then
        names[#names+1]=name
      end
    end)
  end
  local errors=0
  for i,name in ipairs(names) do
    local ok=pcall(function()
      local d,q=driver(c,name)
      if not d then return end
      for _,b in ipairs(d.laps) do add(fresh,c,q,b,'driver',name,b.key,d) end
    end)
    if not ok then errors=errors+1 end
    if i%16==0 and os.sleep then os.sleep(0) end
  end
  if not c.recent and io.dirExists(c.cache..'/records') then
    local saved={}
    io.scanDir(c.cache..'/records','line-*.json',function(k,a)
      if not a.isDirectory and not a.isReparsePoint and (tonumber(a.fileSize) or 0)<=131072 then saved[#saved+1]=k end
    end)
    for _,file in ipairs(saved) do
      local ok,d,q=pcall(retained,c,file)
      if ok and d then add(old,c,q,d.laps[1],'retained',file,d.laps[1].key,d)
      elseif not ok then errors=errors+1 end
    end
  end
  if not c.recent and io.dirExists(c.path) then
    io.scanDir(c.path,'ch-*',function(k,a)
      if a.isDirectory and k:match('^ch%-%d+%-%d+$') and k~=c.skip then dirs[#dirs+1]=k end
    end)
    for _,key in ipairs(dirs) do
      if not pcall(series,c,key,old) then errors=errors+1 end
      if os.sleep then os.sleep(0) end
    end
  end
  local cache={}
  return {category=metadata(c,c.car,cache).category,fresh=compact(c,fresh,cache),
    old=not c.recent and compact(c,old,cache) or nil,errors=errors}
end
function M.load(c)
  local pick=c.pick
  if not pick or not Profile.car(pick.car) or type(pick.src)~='string' or not pick.src:match('^ch%-%d+%-%d+$') then return end
  local d,q
  if pick.kind=='driver' then d,q=driver(c,pick.file or '')
  elseif pick.kind=='retained' then d,q=retained(c,pick.file or '')
  else d,q=series(c,pick.src) end
  if not q or q.car~=pick.car then return end
  local b={tyre=pick.tyre,ms=pick.ms,lap=pick.lap,segment=pick.segment,src=pick.src,code=pick.code}
  if d then
    local found
    for _,r in ipairs(d.laps) do
      if eligible(r) and (not r.key or r.key==b.src) and r.segment==b.segment and r.lap==b.lap-1 and r.ms==b.ms
         and r.tyre==b.tyre and r.code==b.code then
        b.trace=R.unpack(r.trace,b.ms);b.trail=r.trail;b.braking=r.braking;b.forces=r.forces;found=true;break
      end
    end
    if not found then return end
  elseif pick.kind~='old' then return end
  if pick.kind~='driver' and (not b.trace or #b.trace<R.size) then
    local ok,t=pcall(R.legacy,q,b)
    if ok and t then b.trace=t end
  end
  if b.trail and not T.decode(b.trail,b.ms) then b.trail=nil;b.braking=nil;b.forces=nil end
  if b.trace and (not b.trail or not b.braking) then
    local ok,trail,braking,forces=pcall(T.recover,q,b)
    if ok and trail then b.trail=trail;b.braking=braking;b.forces=forces or b.forces end
  end
  if b.trace and not b.trail and pick.kind=='driver' then
    local ok,trail,braking,forces=pcall(T.review,q,b)
    if ok and trail then b.trail=trail;b.braking=braking;b.forces=forces or b.forces;b.review=true end
  end
  if q.car~=c.car then
    local ok,high,low=pcall(model,c,q.car,d)
    if ok then b.high=high;b.low=low end
  end
  b.car=q.car
  return b
end
function M.worker(c)
  if c.pick then return JSON.stringify(M.load(c) or {missing=true}) end
  return JSON.stringify(M.index(c))
end
return M

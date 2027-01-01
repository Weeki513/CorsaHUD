-- Only managed data. Never follow reparse points, recurse through arbitrary
-- directories, or remove a profile/guide. Runs age as a whole, not by chunk.
local M={}
local ttl=48*3600
local last
local function child(dir,name,folder)
  local ok=false
  io.scanDir(dir,name,function(k,a)
    if k==name and not a.isReparsePoint and (not not a.isDirectory)==folder then ok=true end
  end)
  return ok
end
local function split(row)
  local out={}
  for x in (row..'\t'):gmatch('([^\t]*)\t') do out[#out+1]=x end
  return out
end
-- Pit service can change cold pressure without moving a garage spinner.
local function corrected(setup,a,header)
  local values={}
  for k,v in setup:gmatch('([%w_%-]+)=([^;]+)') do if tonumber(v) then values[k]=v end end
  local function read(k,s)
    local v=a[header[s]]
    if tonumber(v) then values[k]=v end
  end
  read('PRESSURE_LF','FL_coldPSI');read('PRESSURE_RF','FR_coldPSI')
  read('PRESSURE_LR','RL_coldPSI');read('PRESSURE_RR','RR_coldPSI')
  read('COMPOUND','compound');read('TRACTION_CONTROL','tc');read('ABS','abs');read('FRONT_BIAS','bias')
  local parts={}
  for k,v in pairs(values) do parts[#parts+1]=k..'='..v end
  table.sort(parts)
  return table.concat(parts,';')
end
local function configs(raw,seen)
  local h=split(raw:match('^[^\r\n]+'))
  if h[10]~='DRIVER' then return end
  local header,setup
  for line in raw:gmatch('[^\r\n]+') do
    if not header and line:sub(1,4)=='row\t' then
      header={}
      for i,k in ipairs(split(line)) do header[k]=i end
    elseif line:sub(1,7)=='#setup\t' then
      setup=line:match('^#setup\t%d+\t(.*)$')
    elseif setup and header and line:match('^%d+\t') then
      local a=split(line)
      local fields={h[4],h[5],h[6],h[12],h[14] or ''}
      for key in ('compound compoundCode airC trackC grip wet fuelRate wearRate'):gmatch('%S+') do
        fields[#fields+1]=a[header[key]] or ''
      end
      setup=corrected(setup,a,header)
      fields[#fields+1]=setup
      -- A setup snapshot is not a lap and cannot become a personal best.
      local id=table.concat({fields[6],fields[7],setup},'\t')
      if setup~='' and not seen[id] then seen[id]='#CHSETUP\t1\t'..table.concat(fields,'\t')..'\n' end
      setup=nil
    end
  end
end
local function preserve(root,seen)
  if not next(seen) then return true end
  local parent=root..'/history'
  local dir=parent..'/setups'
  if not io.dirExists(parent) then io.createDir(parent) end
  if not child(root,'history',true) then return false end
  if not io.dirExists(dir) then io.createDir(dir) end
  if not child(parent,'setups',true) then return false end
  for _,body in pairs(seen) do
    local hash=17
    for i=1,#body do hash=(hash*131+body:byte(i))%2147483647 end
    local name=string.format('cfg-%010d.tsv',hash)
    local path=dir..'/'..name
    if not io.fileExists(path) then
      local tmp=path..'.new'
      if io.fileExists(tmp) or not io.save(tmp,body,true) or io.load(tmp,'')~=body
        or not io.move(tmp,path,false) then return false end
    end
    if not child(dir,name,false) or io.load(path,'')~=body then return false end
  end
  return true
end
local magic={tsv='#CHUD\t1\t',ch2='#CHENG\t2\t',rev='#CHREV\t1\t',bin='#CHFIELD\t1\t'}
local function prune(root,key,cut)
  local dir=root..'/field/'..key
  local owner=dir..'/owner.txt'
  if not child(dir,'owner.txt',false) or io.fileSize(owner)>80 or
     io.load(owner,'')~='#CorsaHUD field 1\t'..key then return end
  local items,latest={},0
  io.scanDir(dir,'*',function(name,a)
    if a.isDirectory or a.isReparsePoint then return end
    local stamp=tonumber(a.lastWriteTime) or 0
    local ext=name:match('^grid%-%d%d%d%d%d%d%.(bin)$')
    if name:sub(1,#key)==key then ext=name:sub(#key+1):match('^%-%d%d%d%d%d%d%.(%w+)$') end
    if magic[ext] or name=='owner.txt' then
      latest=math.max(latest,stamp)
      if stamp<=0 or (tonumber(a.fileSize) or 0)>1048576 then latest=math.huge end
      if ext then items[#items+1]={name=name,ext=ext,time=stamp,bytes=a.fileSize} end
    end
  end)
  if latest<=0 or latest>=cut then return end
  table.sort(items,function(a,b) return a.name<b.name end)
  local seen={}
  for i,item in ipairs(items) do
    local body=io.load(dir..'/'..item.name,'')
    local prefix=magic[item.ext]..key..'\t'
    if body:sub(1,#prefix)==prefix then
      item.owned=true
      if item.ext=='ch2' or item.ext=='rev' then configs(body,seen) end
    end
    if os.sleep and i%32==0 then os.sleep(0) end
  end
  if not preserve(root,seen) then return end
  local removed=0
  for _,item in ipairs(items) do
    if item.owned then
      local path=dir..'/'..item.name
      if io.lastWriteTime(path)~=item.time or io.fileSize(path)~=item.bytes or not io.deleteFile(path) then return end
      removed=removed+1
    end
  end
  local empty=true
  io.scanDir(dir,'*',function(n) if n~='owner.txt' then empty=false end end)
  if empty and io.deleteFile(owner) then io.deleteDir(dir) end
  return removed
end
local function removeLogs(root,folder,pattern,limit,cut,verify)
  if not child(root,folder,true) then return end
  local paths={}
  io.scanDir(root..'/'..folder,'*',function(name,a)
    local stamp=tonumber(a.lastWriteTime) or 0
    if not a.isDirectory and not a.isReparsePoint and stamp>0 and stamp<cut and name:match(pattern)
      and (tonumber(a.fileSize) or math.huge)<=limit then paths[name]=stamp end
  end)
  for name,stamp in pairs(paths) do
    local p=root..'/'..folder..'/'..name
    if verify(p,name) and io.lastWriteTime(p)==stamp then io.deleteFile(p) end
  end
end
function M.run(root,now)
  local cut=now-ttl
  local count=0
  if child(root,'field',true) then
    local names={}
    io.scanDir(root..'/field','ch-*',function(k,a)
      local at=tonumber(k:match('^ch%-(%d+)%-%d+$'))
      if a.isDirectory and not a.isReparsePoint and at and at<cut then names[#names+1]=k end
    end)
    for _,k in ipairs(names) do
      count=count+(prune(root,k,cut) or 0)
      if os.sleep then os.sleep(0) end
    end
  end
  removeLogs(root,'damage','^ch%-%d+%-%d+%-%d+%.tsv$',1048576,cut,function(p)
    return io.load(p,''):match('^car\ttrack\tlayout\tsegment\tlap\ttimeSec\ttype\tother\tdepth\tx\tz\tsample\t')
  end)
  removeLogs(root,'pit','^order%-%d+%-%d+%.tsv$',8192,cut,function(p)
    return io.load(p,''):match('^#CHPIT\t1\tch%-%d+%-%d+\t')
  end)
  if child(root,'reports',true) and io.loadFromZip then
    removeLogs(root..'/reports','exports','^CorsaHUD%-[%w_%-]*ch%-%d+%-%d+%.zip$',4294967296,cut,function(p,name)
      local key=name:match('(ch%-%d+%-%d+)%.zip$')
      local ok,body=pcall(io.loadFromZip,p,'CorsaHUD.txt')
      return ok and body=='#CorsaHUD export 1\t'..key..'\n'
    end)
  end
  return count
end
function M.start(root)
  if not io.deleteFile or not io.lastWriteTime or not ac.startBackgroundWorker then return end
  local now=os.time()
  if last and now-last<3600 then return end
  last=now
  local function done(err)
    if err then require('ch_utils').report('retention',tostring(err)) end
  end
  local ok,err=pcall(ac.startBackgroundWorker,'ch_retention_worker',{root=root,now=now},done)
  if not ok then done(err) end
end
return M

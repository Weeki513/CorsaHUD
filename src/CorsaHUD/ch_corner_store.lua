-- Bounded statistics only. Workers merge small completed-lap packets,
-- never rewrite another module's lap history or store raw position series.
local K=require('ch_corner')
local S={}
local maxSize=98304
function S.identity(c)
  local key,name=require('ch_library').id(c)
  return key,(name:gsub('^driver','turns'))
end
local function validRow(r)
  if type(r)~='table' or #r~=23 or type(r[19])~='string' or #r[19]>64 then return false end
  for i=1,23 do
    if i~=19 and (type(r[i])~='number' or not (math.abs(r[i])<1e7)) then return false end
  end
  return r[1]>0
end
function S.validate(data,key)
  if type(data)~='table' or data.format~=1 or data.key~=key or type(data.groups)~='table' or #data.groups>6 then return false end
  for _,g in ipairs(data.groups) do
    if type(g)~='table' or type(g.env)~='table' or type(g.turns)~='table' or type(g.sectors)~='table'
        or type(g.laps)~='number' then return false end
    for k,v in pairs(g.sectors) do if type(v)~='number' or v<=0 then return false end end
    for k,h in pairs(g.turns) do
      if type(k)~='string' or not k:match('^T%d+%-%d+$') or type(h)~='table'
        or not validRow(h.best) or type(h.rows)~='table' or #h.rows>16 or type(h.count)~='number'
        or h.stable and (type(h.stable)~='number' or type(h.spread)~='number') then return false end
      for _,r in ipairs(h.rows) do if not validRow(r) then return false end end
    end
  end
  return true
end
function S.encode(data,cap)
  local groups=data.groups
  local raw=JSON.stringify(data)
  while #raw>cap and #groups>1 do table.remove(groups,1);raw=JSON.stringify(data) end
  local n=14
  while #raw>cap and n>=2 and groups[1] do
    for _,h in pairs(groups[1].turns) do
      while #h.rows>n do table.remove(h.rows,1) end
    end
    n=n-2;raw=JSON.stringify(data)
  end
  if #raw<=cap then return raw end
end
function S.worker(c)
  local key,name=S.identity(c)
  local file=c.cache..'/'..name
  local raw=io.load(file,'')
  if not raw or raw=='' then raw=JSON.stringify({format=1,key=key,groups={}}) end
  if #raw>maxSize then return 'SIZE' end
  local ok,data=pcall(JSON.parse,raw)
  if not ok or not S.validate(data,key) then return 'FORMAT' end
  if not c.packet then return raw end
  local item=JSON.parse(c.packet)
  K.save(K.group(data,item.env),item.packet)
  if not S.validate(data,key) then return 'DATA' end
  if not io.dirExists(c.cache) then io.createDir(c.cache) end
  local used=0
  io.scanDir(c.cache,'*',function(k,v)
    if not v.isDirectory and k~=name and k~=name..'.new' then
      used=used+math.ceil((tonumber(v.fileSize) or 0)/4096)*4096
    end
  end)
  local body=S.encode(data,math.min(maxSize,8*1024*1024-used))
  if not body then return 'LIMIT' end
  local tmp=file..'.new'
  if io.save(tmp,body,true) and io.load(tmp,'')==body and io.move(tmp,file,true) then return 'OK' end
  return 'WRITE'
end
return S

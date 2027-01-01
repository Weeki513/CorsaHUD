-- Only new recordings use these reusable slots. A directory created by an
-- earlier version, or a user export, is never recycled by this writer.
local U=require('ch_utils')
local M={tsv=12288,ch2=81920}
local function stream(n) return {count=n,files={},size=0} end
local id='#CorsaHUD recent 1'
function M.open(r,mb)
  local dir=r.dir..'/recent'
  local tag=dir..'/owner.txt'
  if not io.dirExists(dir) then
    if not U.ensure(dir) or not io.save(tag,id,true) then return false end
  end
  if io.load(tag,'')~=id then return false end
  local bytes=math.floor(math.min(32,mb)*1048576)
  local n=math.floor(bytes*.35/M.tsv)
  local q={dir=dir,tsv=stream(n),ch2=stream(math.floor((bytes-M.tsv*n)/M.ch2))}
  if q.tsv.count<3 or q.ch2.count<3 then return false end
  io.scanDir(dir,'*',function(file,a)
    local index,kind=file:match('^slot%-(%d%d%d%d)%.(%w+)$')
    local z=q[kind]
    if z and type(z)=='table' and not a.isDirectory then
      index=tonumber(index)
      local size=tonumber(a.fileSize) or 0
      z.size=z.size+size
      local at=tonumber(a.lastWriteTime) or 0
      z.files[index]=size
      if index<=z.count and (not z.time or at<z.time or at==z.time and index<z.first) then
        z.first=index;z.time=at
      end
    end
  end)
  for _,kind in ipairs({'tsv','ch2'}) do
    local z=q[kind]
    for i=1,z.count do if not z.files[i] then z.first=i;break end end
    -- Keep the newest slot even with coarse filesystem timestamps.
    local s=tonumber(io.load(dir..'/next-'..kind..'.txt',''))
    if s and s>=1 and s<=z.count and math.floor(s)==s then z.first=s end
  end
  r.ring=q;r.legacy=r.used;r.used=q.tsv.size+q.ch2.size
  return true
end
function M.path(r,kind,part,size)
  local ring=r.ring
  if not ring then
    if r.used+size>r.limit then return nil,'LIMIT' end
    r.used=r.used+size
    return r.path..string.format('/%s-%06d.',r.key,part)..kind
  end
  if size>M[kind] then return nil,'CHUNK LIMIT' end
  if r.field and r.field.dir then
    r.field.driverBytes=(r.field.driverBytes or 0)+size
    return r.field.dir..string.format('/%s-%06d.',r.key,part)..kind
  end
  local z=ring[kind]
  local i=z.first
  local path=ring.dir..string.format('/slot-%04d.',i)..kind
  local old=z.files[i] or 0
  z.files[i]=size;z.size=z.size+size-old
  r.used=ring.tsv.size+ring.ch2.size
  z.first=i%z.count+1
  return path
end
function M.close(r)
  local q=r.ring
  if not q then return end
  for _,k in ipairs({'tsv','ch2'}) do io.save(q.dir..'/next-'..k..'.txt',tostring(q[k].first),true) end
end
return M

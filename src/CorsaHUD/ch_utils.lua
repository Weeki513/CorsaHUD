-- Lua 5.1 / CSP 0.2.5. A missing measurement is nil. Zero is data.
local M = {}
local min, max, floor, abs = math.min, math.max, math.floor, math.abs
-- Read once, outside the rendering loop. Older CSP hosts might not expose
-- ScriptOrigin, so try the standard Lua Apps directory as well.
local cachedVersion
function M.version()
  if cachedVersion then return cachedVersion end
  local function lookup(folder,suffix)
    if not folder or not io.load then return end
    local dir=ac.getFolder(folder)
    if not dir or dir=='' then return end
    local text=io.load(dir..suffix..'/manifest.ini','')
    return text:match('[\r\n]%s*VERSION%s*=%s*([%w%.%-]+)')
  end
  local ok,value=pcall(lookup,ac.FolderID and ac.FolderID.ScriptOrigin,'')
  if not ok or not value then ok,value=pcall(lookup,ac.FolderID and ac.FolderID.Root,'/apps/lua/CorsaHUD') end
  cachedVersion=ok and value or '?'
  return cachedVersion
end
function M.valid(v)
  return type(v)=='number' and v==v and abs(v)<1e12
end
function M.num(v,lo,hi)
  if M.valid(v) and (not lo or v>=lo) and (not hi or v<=hi) then return v end
  return nil
end
function M.clamp(v,a,b) return max(a,min(b,v)) end
function M.round(x) return floor(x+0.5) end
function M.unit(x)
  if M.valid(x) then return max(0,min(1,x)) end
end
function M.time(ms,detail)
  if not M.num(ms,0,86400000) then return '—' end
  ms=floor(ms+0.5)
  if detail==false then return string.format('%d:%02d',floor(ms/60000),floor(ms/1000)%60) end
  return string.format('%d:%02d.%03d',floor(ms/60000),floor(ms/1000)%60,ms%1000)
end
function M.clean(s)
  return (tostring(s or ''):gsub('[%z\1-\31\127]',' '):gsub('^ +',''):gsub(' +$',''))
end
-- UTF-8-safe truncation without a dependency on a particular utf8 library.
function M.short(s,n)
  s=M.clean(s)
  if #s<=n then return s end
  local len=0
  for k in s:gmatch('()[^\128-\191]') do
    len=len+1
    if len>n then return s:sub(1,k-1) end
  end
  return s
end
function M.root()
  local d=ac.getFolder(ac.FolderID.ACDocuments)
  if d and d~='' then return d..'/CorsaHUD' end
end
function M.ensure(dir)
  if not dir then return false end
  if not io.dirExists(dir) then io.createDir(dir) end
  return io.dirExists(dir)
end
function M.ini(car,file,group,key)
  local cfg=ac.INIConfig.carData(car,file..'.ini')
  if cfg then return cfg:get(group,key,-1) end
end
function M.getINI(car,file,group,key)
  local ok,res=pcall(M.ini,car,file,group,key)
  if ok then return M.num(res,0) end
end
local function compound(i,j) return ac.getTyresName(i,j) end
function M.tyre(i,j)
  if not M.num(j,0,255) then return nil end
  local ok,t=pcall(compound,i,j)
  if ok and t and t~='' and t~='-' and t~='?' then return M.short(t,5) end
end
-- Version evidence only. Do not open or unpack any car physics file.
function M.identity(car)
  if not io.fileSize or not io.lastWriteTime or not ac.FolderID.ContentCars or not car:match('^[%w _%.%-]+$') or car:find('..',1,true) then return '' end
  local folder=ac.getFolder(ac.FolderID.ContentCars)..'/'..car..'/'
  local values={}
  for _,tail in ipairs({'data.acd','data/car.ini','data/tyres.ini','data/setup.ini','data/suspensions.ini','data/engine.ini'}) do
    local f=folder..tail
    if io.fileExists(f) then
      values[#values+1]=tostring(io.fileSize(f))..'-'..tostring(io.lastWriteTime(f))
    end
  end
  return table.concat(values,'_')
end
-- Raw collisionDepth also pulses under the floor on kerbs. Keep those
-- samples out of pressure fitting, but use the same qualification for the
-- driving line, sectors, live archive and saved engineering stream.
function M.impact(v)
  if (v.gain or 0)>.001 then return true end
  if not v.contact then return false end
  local depth=M.num(v.contactDepth,.000001)
  return v.contactBody or not depth or depth>.003 or false
end
function M.report(section,err)
  ac.log('CorsaHUD / '..section..' / '..tostring(err))
end
function M.safe(module,fn,...)
  local ok,res=pcall(fn,...)
  if not ok then M.report(module,res) end
  return ok,res
end
return M

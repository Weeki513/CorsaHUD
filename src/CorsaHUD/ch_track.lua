local U=require('ch_utils')
local M={}
local inf=math.huge
local function pngSize(path)
  local data=io.load(path)
  if not data or #data<24 or data:sub(2,4)~='PNG' then return end
  local function int(i)
    local a,b,c,d=data:byte(i,i+3)
    return ((a*256+b)*256+c)*256+d
  end
  return U.num(int(17),1,65535),U.num(int(21),1,65535)
end
local function basis(m)
  local config=ac.INIConfig.trackData('map.ini')
  local file=ac.getFolder(ac.FolderID.CurrentTrackLayout)..'/map.png'
  if not config or not io.fileExists(file) then return end
  local w,h=pngSize(file)
  local scale=U.num(config:get('PARAMETERS','SCALE_FACTOR',0),0.00001,10000)
  local ox=U.num(config:get('PARAMETERS','X_OFFSET',-1e20))
  local oz=U.num(config:get('PARAMETERS','Z_OFFSET',-1e20))
  if not w or not h or not ox or not oz or not scale then return end
  m.file=file;m.minX=-ox;m.minZ=-oz;m.w=w*scale;m.h=h*scale
end
local function spline(m)
  local n=U.clamp(math.floor(m.length/5),384,2800)
  local p=vec3(0,0,0)
  local minX,minZ,maxX,maxZ=inf,inf,-inf,-inf
  local x,z={},{}
  for i=1,n do
    ac.trackProgressToWorldCoordinateTo((i-1)/n,p)
    if not U.num(p.x) or not U.num(p.z) then return end
    x[i]=p.x;z[i]=p.z
    minX=math.min(minX,p.x);minZ=math.min(minZ,p.z)
    maxX=math.max(maxX,p.x);maxZ=math.max(maxZ,p.z)
  end
  if maxX-minX<2 or maxZ-minZ<2 then return end
  local dx,dz=x[n]-x[1],z[n]-z[1]
  m.closed=(dx*dx+dz*dz)<(15+m.length*2/n)^2
  m.minX=minX;m.minZ=minZ;m.w=maxX-minX;m.h=maxZ-minZ
  m.x=x;m.z=z;m.n=n
end
local function zones(m)
  local ini=ac.INIConfig.trackData('drs_zones.ini')
  if not ini then return end
  for i=0,31 do
    local k='ZONE_'..i
    local a=U.num(ini:get(k,'START',-1),0,1)
    local b=U.num(ini:get(k,'END',-1),0,1)
    if a and b and a~=b then m.zones[#m.zones+1]={a,b} end
  end
end
-- A launcher can leave a stale race.ini. Use the actual loaded track folders when present.
function M.identity()
  local path=ac.getFolder(ac.FolderID.CurrentTrackLayout)
  if path and path~='' then
    path=path:gsub('\\','/'):gsub('/+$','')
    local id,layout=path:match('/[Tt][Rr][Aa][Cc][Kk][Ss]/([^/]+)/?([^/]*)$')
    if id then return id,layout end
  end
  return ac.getTrackID(),ac.getTrackLayout() or ''
end
local function title(id,layout)
  if id==ac.getTrackID() and layout==(ac.getTrackLayout() or '') then return ac.getTrackName() end
  local path=ac.getFolder(ac.FolderID.CurrentTrackLayoutUI)
  if path and JSON and JSON.parse then
    local ok,info=pcall(JSON.parse,io.load(path..'/ui_track.json',''))
    if ok and type(info)=='table' and type(info.name)=='string' and #info.name>0 then return info.name end
  end
  return (id:gsub('^ks_',''):gsub('_',' '):gsub('^%l',string.upper))
end
function M.new(s)
  local id,layout=M.identity()
  local m={id=id,layout=layout,name=U.short(title(id,layout) or id,27),
    zones={},start=0,sectors=0,length=U.num(s.trackLengthM,0.1,500000)}
  m.hasLine=ac.hasTrackSpline()==true and m.length~=nil
  if m.hasLine then
    local splits=s.lapSplits
    m.start=(splits and U.num(splits[0],0,1)) or 0
    if splits then
      m.sectors=math.min(64,#splits)
      m.timing={m.start}
      for i=1,math.min(8,m.sectors) do
        local f=U.num(splits[i-1],0,1)
        if f and math.abs(f-m.start)>.0001 then m.timing[#m.timing+1]=f end
      end
    end
    U.safe('spline',spline,m)
    U.safe('zones',zones,m)
  end
  if not m.x then U.safe('map',basis,m) end
  return m
end
function M.inZone(m,p)
  if not p then return false end
  for i=1,#m.zones do
    local a,b=m.zones[i][1],m.zones[i][2]
    if a<b and p>=a and p<b or a>b and (p>=a or p<b) then return true end
  end
  return false
end
-- Simplify geometry at a specified screen error. No bridge across an open route.
function M.reduce(m,scale)
  if not m.x then return nil end
  local x,z,n=m.x,m.z,m.n
  local keep={[1]=true,[n]=true}
  local epsilon=(0.65/scale)^2
  local function part(a,b,depth)
    if b-a<=1 then return end
    local dx,dz=x[b]-x[a],z[b]-z[a]
    local len=math.max(1e-8,dx*dx+dz*dz)
    local best,index=epsilon,nil
    for i=a+1,b-1 do
      local rx,rz=x[i]-x[a],z[i]-z[a]
      local r=U.clamp((rx*dx+rz*dz)/len,0,1)
      local d=(rx-dx*r)^2+(rz-dz*r)^2
      if d>best then best,index=d,i end
    end
    if index and depth<30 then
      keep[index]=true
      part(a,index,depth+1);part(index,b,depth+1)
    end
  end
  part(1,n,0)
  local pts={}
  for i=1,n do if keep[i] then pts[#pts+1]=i end end
  return pts
end
return M

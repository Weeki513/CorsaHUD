-- Last resort for the first timed outing when AC cannot estimate a lap.
-- Reuse the HUD's loaded centreline. This is a garage-only approximation
-- for planning litres. No synthetic laps enter records or live telemetry.
local U=require('ch_utils')
local M={}
local min,max,sqrt,abs=math.min,math.max,math.sqrt,math.abs
-- Approximate upper speeds (km/h), wheel power per kg (W/kg), lateral,
-- braking and traction limits (m/s²). Personal laps supersede this model.
local classes={
  GT3={285,260,16,16,8},F1={340,675,28,34,13},
  Touring={235,150,11,12,6},Kart={125,120,15,12,6}
}
local function specs(id)
  if not ac.FolderID or not ac.FolderID.ContentCars or not io.fileSize or not io.load
    or not require('ch_ghost_profile').car(id) then return end
  local file=ac.getFolder(ac.FolderID.ContentCars)..'/'..id..'/ui/ui_car.json'
  if not U.num(io.fileSize(file),1,262144) then return end
  local raw=io.load(file,'')
  local block=raw and raw:match('"specs"%s*:%s*(%b{})')
  if not block then return end
  local function number(k,lo,hi)
    local x=block:match('"'..k..'"%s*:%s*"?%s*(%d+%.?%d*)')
    return U.num(tonumber(x),lo,hi)
  end
  local top=number('topspeed',40,500)
  if top and block:lower():match('"topspeed"%s*:%s*"[^"]-mph') then top=top*1.609344 end
  local ratio=number('pwratio',.4,70)
  local power,mass=number('bhp',4,3000),number('weight',50,7000)
  if not ratio and power and mass then ratio=mass/power end
  return top,ratio and 620/ratio
end
function M.estimate(track,profile)
  if not track or not track.closed or not track.x or not track.z or not profile then return end
  local n,length=U.num(track.n,32,2800),U.num(track.length,100,200000)
  if not n or not length then return end
  local id=profile.id or ''
  local design=classes[id:lower():find('kart',1,true) and 'Kart' or profile.defaultProfile]
  if not design then return end
  local ok,speed,power=pcall(specs,id)
  local vmax=(ok and speed or design[1])/3.6
  local watts=ok and power or design[2]
  local ds=length/n
  local offset=max(1,min(math.floor(n/10),math.floor(13/ds+.5)))
  local x,z,v=track.x,track.z,{}
  for i=1,n do
    local a,b=(i-offset-1)%n+1,(i+offset-1)%n+1
    local dx,dz=x[i]-x[a],z[i]-z[a]
    local ex,ez=x[b]-x[i],z[b]-z[i]
    local denom=sqrt((dx*dx+dz*dz)*(ex*ex+ez*ez)*((dx+ex)^2+(dz+ez)^2))
    if denom<.001 then return end
    local curvature=2*abs(dx*ez-dz*ex)/denom
    v[i]=curvature>0 and min(vmax,sqrt(design[3]/curvature)) or vmax
  end
  -- A backwards braking pass and a forward acceleration pass, including
  -- the loop across start/finish. No per-frame physics simulation.
  for pass=1,2 do
    local nextSpeed=v[1]
    for i=n,1,-1 do
      v[i]=min(v[i],sqrt(nextSpeed^2+2*ds*design[4]))
      nextSpeed=v[i]
    end
    local u=v[n]
    for i=1,n do
      local a=min(design[5],watts/max(u,1)*(1-(u/vmax)^3))
      v[i]=min(v[i],sqrt(u*u+2*ds*a))
      u=v[i]
    end
  end
  local time=0
  for i=1,n do time=time+ds/v[i] end
  return U.num(math.floor(time*1000+.5),10000,3600000)
end
return M

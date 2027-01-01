-- Optional load channel for one qualified line. The same byte layout is
-- used when Studio preserves a personal record before raw-data expiry.
-- F = 50 ms intervals, +right/+forward, 3 printable bytes per pair.
-- A 2 min lap costs 7204 bytes. Missing samples must not become 0 G.
local M={}
local floor,min,max=math.floor,math.min,math.max
local function pair(x,y)
  if not (x and y and x>=-8 and x<=8 and y>=-8 and y<=8) then return '~~~' end
  local q=(floor(x*50+.5)+400)*801+floor(y*50+.5)+400
  return string.char(35+floor(q/8100),35+floor(q/90)%90,35+q%90)
end
function M.feed(a,t,x,y)
  local at=a.nextG or 0
  while at<=t do
    local u=t==a.t and 1 or (at-a.t)/(t-a.t)
    local value='~~~'
    if at==t or not a.x and t<=70 then
      value=pair(x,y)
    elseif a.gx and a.gy and x and y and t-a.t<=250 then
      value=pair(a.gx+(x-a.gx)*u,a.gy+(y-a.gy)*u)
    end
    a.gData=a.gData or {'F'}
    a.gData[#a.gData+1]=value
    if value~='~~~' then a.gGood=true end
    at=at+50
  end
  a.gx,a.gy,a.nextG=x,y,at
end
function M.finish(a)
  if a.gGood then return table.concat(a.gData) end
end
local function read(s,k)
  local i=2+3*k
  local a,b,c=s:byte(i,i+2)
  if not c or a<35 or a>124 or b<35 or b>124 or c<35 or c>124 then return end
  local q=(a-35)*8100+(b-35)*90+c-35
  if q>=801*801 then return end
  return (floor(q/801)-400)*.02,(q%801-400)*.02
end
function M.valid(s,ms)
  if type(s)~='string' or not ms or #s<4 or #s>108004 or #s%3~=1 or s:sub(1,1)~='F' then return false end
  local last=(#s-4)/3*50
  return last<=ms and ms-last<311
end
function M.at(s,t)
  if t<0 then return end
  local k=floor(t/50)
  local x,y=read(s,k)
  if not x or t==k*50 then return x,y end
  if k*3+4==#s then return end
  local a,b=read(s,k+1)
  if not a then return end
  local w=(t-50*k)*.02
  return x+(a-x)*w,y+(b-y)*w
end

-- Older ghosts only have regularly sampled centimetre coordinates. Fit a
-- local quadratic in the road plane. Derivatives use the path tangent, not
-- chassis yaw, so these readings are labelled estimates (especially in drift).
function M.estimate(line,t)
  if not line or t<0 or t>line.last or not line.stepMs then return end
  local step=line.stepMs
  local h=floor(300/step+.5)
  if h<2 or line.n<2*h+1 then return end
  local j=max(1+h,min(line.n-h,floor(t/step+.5)+1))
  local mx=h*(h+1)/3
  local s1=(2*h+1)*mx
  local s2=s1*((3*h*h+3*h-1)/5-mx)
  local dx,dz,xx,zz=0,0,0,0
  for k=-h,h do
    local x,z=line.x[j+k],line.z[j+k]
    local w=k*k-mx
    dx=dx+x*k;dz=dz+z*k
    xx=xx+x*w;zz=zz+z*w
  end
  local dt=step*.001
  local ax,az=2*xx/(dt*dt*s2),2*zz/(dt*dt*s2)
  local shift=t*.001-(j-1)*dt
  local vx,vz=dx/(dt*s1)+ax*shift,dz/(dt*s1)+az*shift
  local speed=math.sqrt(vx*vx+vz*vz)
  if speed<2 or speed>185 or ax*ax+az*az>10000 then return end
  local scale=1/(9.80665*speed)
  return (vx*az-vz*ax)*scale,(vx*ax+vz*az)*scale
end
return M

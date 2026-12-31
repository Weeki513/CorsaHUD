-- Full circuit and a heading-up, metre-scaled section use independent cameras.
-- The same affine transform is applied to both edges, every car and all timing lines.
local P=require('ch_paint')
local T=require('ch_track')
local Cache=require('ch_cache')
local Road=require('ch_road')
local Marks=require('ch_mapmarks')
local Cue=require('ch_cue')
local C=P.C
local max,min,floor,pi=math.max,math.min,math.floor,math.pi
local M={}
local function geometry(o,m)
  if not m.w or not m.h or m.w<=0 or m.h<=0 then return end
  -- Use the longer axis of the available slot without changing the aspect ratio.
  local base=min(282/m.w,162/m.h)
  local side=min(282/m.h,162/m.w)
  local turn=side>base*1.04 and (m.x or ui.drawImageQuad)
  local a={base=turn and side or base,home=turn and pi*.5 or 0,m=m,fixed={},auto=false}
  a.hc=a.base*math.cos(a.home);a.hs=a.base*math.sin(a.home)
  local x,z=m.minX+.5*m.w,m.minZ+.5*m.h
  a.hx=162-x*a.hc+z*a.hs;a.hy=101-x*a.hs-z*a.hc
  if m.x then
    a.full=T.reduce(m,a.base)
    a.close=T.reduce(m,min(1.3,a.base*12))
  end
  a.localCam={m=m,q=1,localView=true,close=a.close,compact=true}
  o.geometry=a
  return a
end
local function camera(a,m,v,mode,now,range)
  local pos=v.position
  local goal=(mode==2) and 1 or 0
  if a.goal==nil or now<(a.lastT or 0) then
    a.startT=now;a.goal=goal;a.from=goal;a.q=goal
  elseif a.goal~=goal then
    -- Begin zooming out from the principal heading, even after several laps.
    if a.q==1 then a.heading=nil end
    a.goal=goal;a.from=a.q;a.startT=now
  end
  local u=min(1,(now-a.startT)/.48)
  local q=a.from+(a.goal-a.from)*u*u*(3-2*u)
  a.q=q;a.lastT=now
  local target=196/(range or 42)
  local scale=q==0 and a.base or q==1 and target or a.base*(target/a.base)^q
  local heading=a.home
  if q>0 and (m.x or ui.drawImageQuad) and v.lookX and v.lookZ then
    local angle=math.atan2(-v.lookX,-v.lookZ)
    local prior=q<1 and a.heading or a.home
    angle=prior+(angle-prior+pi)%(pi*2)-pi
    a.heading=angle;heading=a.home+(angle-a.home)*q
  else a.heading=nil end
  local c,d=scale*math.cos(heading),scale*math.sin(heading)
  local fx=a.hx+pos.x*a.hc-pos.z*a.hs
  local fy=a.hy+pos.x*a.hs+pos.z*a.hc
  a.px=fx+(149-fx)*q;a.py=fy+(111-fy)*q
  if q==0 then
    -- Keep the full-map transform bit-stable so a moving car does not rebuild the path.
    a.dx=a.hx;a.dy=a.hy
  else
    a.dx=a.px-pos.x*c+pos.z*d;a.dy=a.py-pos.x*d-pos.z*c
  end
  a.cos=c;a.sin=d;a.scale=scale
end
local function route(a,m,col,width)
  if a.q==0 then P.fixedPath(a.fixed,a.full,m.x,m.z,a.dx,a.dy,a.cos,a.sin)
  else
    local list=a.close
    for j=1,#list do
      local i=list[j]
      P.point(a.dx+m.x[i]*a.cos-m.z[i]*a.sin,a.dy+m.x[i]*a.sin+m.z[i]*a.cos)
    end
  end
  P.stroke(col,width,m.closed)
end
local function imageMap(a,m)
  if not m.file or not ui.isImageReady(m.file) then return end
  local x=a.dx+m.minX*a.cos-m.minZ*a.sin
  local y=a.dy+m.minX*a.sin+m.minZ*a.cos
  local dx,dy=m.w*a.cos,m.w*a.sin
  local ex,ey=-m.h*a.sin,m.h*a.cos
  if ui.drawImageQuad then
    P.tile(m.file,x,y,x+dx,y+dy,x+dx+ex,y+dy+ey,x+ex,y+ey,C.paper)
  else P.image(m.file,x,y,dx,ey,C.paper) end
end
local function course(o)
  local a,m=o.geometry,o.track
  route(a,m,C.mapShadow,7.5)
  route(a,m,C.trace,4.3)
  Road.ticks(a,m,false)
end
-- Keep the driver anchored and the metre scale independent of bend geometry.
-- Only a small, rate-limited change in lookahead is allowed through braking.
local function upcoming(a,m,v,t,range,fixed)
  local dt=t-(a.lastT or t)
  local reset=not a.lastT or dt<0 or dt>1
  a.lastT=t
  local span=(range or 42)/42
  local speed=min(1,max(0,((v.speed or 0)-50)/190))
  local goal=fixed and 129 or 122+14*speed
  if reset or fixed then a.reach=goal
  else
    local delta=(goal-a.reach)*(1-math.exp(-dt*.65))
    a.reach=a.reach+max(-dt*4,min(dt*4,delta))
  end
  local scale=148/(a.reach*span)
  local angle=math.atan2(-(v.lookX or 0),-(v.lookZ or -1))
  if a.heading and not reset then
    angle=a.heading+((angle-a.heading+pi)%(2*pi)-pi)*(1-math.exp(-dt*11))
  end
  local pos=v.position
  a.heading=angle;a.px=150;a.py=152;a.scale=scale
  a.cos=math.cos(angle)*scale;a.sin=math.sin(angle)*scale
  a.dx=a.px-pos.x*a.cos+pos.z*a.sin
  a.dy=a.py-pos.x*a.sin-pos.z*a.cos
  a.front=190/scale;a.back=70/scale
end
local function mapBody(o,a,close)
  local m,v=o.track,o.vehicle
  if close and a.compact then upcoming(a,m,v,o.t,o.settings.mapRange,o.settings.mapFixed)
  else camera(a,m,v,close and 2 or 1,o.t,o.settings.mapRange) end
  if m.x and a.q==0 then
    a.trackWidth=nil
    Cache.panel(o,'course',o.layout.map,course,m)
  elseif m.x then
    if not Road.draw(a,m,v.progress) then
      route(a,m,C.mapShadow,7.5)
      route(a,m,C.trace,4.3)
      a.trackWidth=nil
    end
    Road.ticks(a,m,true)
  else imageMap(a,m) end
  if not close then Cue.map(o,a,P) end
  Marks.draw(a,o,close)
end
local function label(x,y,w,t,size)
  P.mid(x+1,y+1.5,w,21,t,size,C.ink)
  P.mid(x,y,w,21,t,size,C.white)
end
local function scaleBar(a)
  -- In close view give the actual combined width at the driver's station.
  -- With no reliable side data show only a normal metric scale.
  local width=not a.compact and a.localView and a.trackWidth
  if width then
    local dm=floor(width*10+.5)
    if a.widthDM~=dm then
      a.widthDM=dm;a.widthLabel=string.format('%.1f m',dm*.1)
    end
    label(239,147,84,'WIDTH',13.2)
    label(239,164,84,a.widthLabel,18)
    -- Draw the width itself as a scale bar if it fits. Never truncate the bar.
    if width*a.scale>74 then return end
  end
  local target=73/a.scale
  local unit=10^floor(math.log(target)/math.log(10))
  local factor=target/unit
  local m=unit*(factor>=5 and 5 or factor>=2 and 2 or 1)
  local w=max(1,(width or m)*a.scale)
  local x=282-w*.5
  if m~=a.lengthM then
    a.lengthM=m;a.scaleLabel=m>=1 and P.int(m)..' m' or string.format('%.1f m',m)
  end
  P.line(x,191,x+w,191,C.mapShadow,6)
  P.line(x,184,x,198,C.mapShadow,6);P.line(x+w,184,x+w,198,C.mapShadow,6)
  P.line(x,191,x+w,191,C.paper,2.6)
  P.line(x,185,x,197,C.paper,2.6);P.line(x+w,185,x+w,197,C.paper,2.6)
  if not width then label(241,164,82,a.scaleLabel,17.5) end
end
local function drawOne(o,a,r,close)
  P.use(r)
  P.shade(-43,-46,410,294)
  P.clip(0,0,324,202)
  local ok,msg=pcall(mapBody,o,a,close)
  P.endClip()
  if not ok then ui.pathClear();error(msg) end
  if close and a.scale then scaleBar(a) end
end
function M.draw(o)
  local a=o.geometry
  if not a or a.m~=o.track then a=geometry(o,o.track) end
  if not a or not o.vehicle.position then return end
  local mode=o.settings.map
  if mode~=2 then
    local start=os.preciseClock()
    drawOne(o,a,o.layout.map,false)
    o.fullMapSeconds=os.preciseClock()-start
  end
  if mode~=1 then
    local z=a.localCam
    if mode==2 then
      if not a.zoom then
        a.zoom={home=a.home,hx=a.hx,hy=a.hy,hc=a.hc,hs=a.hs,base=a.base,
          fixed={},m=a.m,close=a.close,full=a.full}
      end
      z=a.zoom
    end
    local start=os.preciseClock()
    drawOne(o,z,o.layout.near,true)
    o.nearMapSeconds=os.preciseClock()-start
  end
end
M.geometry=geometry
M.camera=camera
M.upcoming=upcoming
return M

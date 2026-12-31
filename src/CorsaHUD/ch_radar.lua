-- Orthographic radar. The road and every arrow share one rotation and metres-to-pixels scale.
local P=require('ch_paint')
local Road=require('ch_road')
local Clearance=require('ch_clearance')
local U=require('ch_utils')
local C=P.C
local R={}
local min,max,abs,ceil,floor,sqrt=math.min,math.max,math.abs,math.ceil,math.floor,math.sqrt
local clamp=U.clamp
local mask='radar-fade.png'
local ready=false
local lane,edge,axes,rings,player,opponent,selected,warning,danger,unknown,rim,back,soft,gridK,arrowK
local function palette(cfg)
  local grid=(cfg.radarAlpha or 85)*.01
  local arrow=(cfg.markerAlpha or 100)*.01
  if gridK~=grid then
    gridK=grid
    back=P.ink(4,6,8,.28*grid);soft=P.ink(3,5,7,.025*grid)
    lane=P.ink(199,207,216,.245*grid)
    edge=P.ink(223,232,239,.57*grid)
    axes=P.ink(249,249,249,.53*grid)
    rings={P.ink(247,247,247,.66*grid),P.ink(247,247,247,.51*grid),P.ink(247,247,247,.36*grid)}
  end
  if arrowK~=arrow then
    arrowK=arrow
    player={P.ink(255,255,255,arrow),P.ink(205,214,222,arrow),P.ink(255,255,255,arrow)}
    opponent={P.ink(99,201,255,arrow),P.ink(27,124,206,arrow),P.ink(211,244,255,arrow)}
    selected={P.ink(255,237,86,arrow),P.ink(255,196,10,arrow),P.ink(255,251,211,arrow)}
    warning=P.ink(255,215,81,arrow)
    danger=P.ink(255,111,97,arrow)
    unknown={P.ink(182,187,192,arrow),P.ink(117,121,131,arrow),P.ink(220,223,225,arrow)}
    rim=P.ink(5,8,12,.90*arrow)
  end
end
local function normal(x,z)
  local len=sqrt(x*x+z*z)
  if len>.0001 then return x/len,z/len end
end
-- A moving midpoint of the two physical offsets is distinct from the AI racing line.
-- Interpolate between the same cached stations used on the minimap.
local function center(m,u)
  if not m.closed then u=clamp(u,1,m.n) end
  local i=floor(u)
  local a=Road.section(m,Road.index(m,i))
  local j=Road.index(m,i+1)
  if not a.valid then return end
  local x,z=(a.lx+a.rx)*.5,(a.lz+a.rz)*.5
  if not j then return x,z end
  local b=Road.section(m,j)
  if not b.valid then return end
  local t=u-i
  return x+((b.lx+b.rx)*.5-x)*t,z+((b.lz+b.rz)*.5-z)*t
end
local function reference(m,v)
  if not m.x or not m.length or not m.n or m.n<3 or not v.progress or not v.position then return end
  local u=v.progress*m.n+1
  local d=clamp(5*m.n/m.length,1,m.n*.1)
  local x,z=center(m,u)
  if not x then return end
  local x1,z1=center(m,u-d)
  local x2,z2=center(m,u+d)
  if not x1 or not x2 or (x1-x2)^2+(z1-z2)^2>max(40,m.length/m.n*4)^2 then return end
  local fx,fz=normal(x2-x1,z2-z1)
  if not fx then return end
  local dx,dz=x-v.position.x,z-v.position.z
  -- Far from the circuit or on a different spur, do not pull the camera to a remote road.
  if dx*dx+dz*dz>45*45 then return end
  return fx,fz,dx,dz,u
end
local function rotate(a,x,z)
  return a.c*x-a.d*z,a.d*x+a.c*z
end
local function project(a,x,z)
  local sx,sy=rotate(a,x,z)
  return a.px+sx*a.k,a.py+sy*a.k
end
local function fit(o)
  local g,v,m=o.grid,o.vehicle,o.track
  local a=g.radarView
  if not a then
    a={cars={},edges={}};g.radarView=a
  end
  local frame=o.layout.radar
  a.w=frame.w;a.h=frame.h
  local dt=o.t-(a.time or -1)
  local reset=dt>.20 or dt<0 or not a.tx or a.m~=m
  if reset then a.labelID=nil end
  a.time=o.t;a.m=m
  local fx,fz=normal(v.lookX or 0,v.lookZ or 0)
  if not fx then a.tx=nil;return end
  local tx,tz,cx,cz,u=reference(m,v)
  a.station=u
  if not tx then
    -- On layouts without reliable edges, use the direction of travel.
    local own=g.cars[0]
    local vel=own and own.car and own.car.velocity
    if vel and vel.x*vel.x+vel.z*vel.z>16 and vel.x*fx+vel.z*fz>0 then
      tx,tz=normal(vel.x,vel.z)
    end
    if not tx then tx,tz=fx,fz end
  end
  local ease=reset and 0 or math.exp(-dt*13)
  if not reset and a.tx*tx+a.tz*tz>-.65 then
    tx,tz=normal(tx+(a.tx-tx)*ease,tz+(a.tz-tz)*ease)
  end
  a.tx=tx;a.tz=tz
  a.c=-tz;a.d=-tx
  a.fx,a.fy=rotate(a,fx,fz)
  a.nearest=nil
  for i=1,g.nearN do
    local r=g.near[i]
    local b=a.cars[i]
    if not b then b={};a.cars[i]=b end
    -- Use the synchronized pair, never a current driver position against an older rival.
    local dx,dz=r.dx,r.dz
    if not dx then dx=-fz*r.lx-fx*r.lz;dz=fx*r.lx-fz*r.lz end
    b.x,b.y=rotate(a,dx,dz)
    local nx,nz=r.lookX,r.lookZ
    if not nx then nx=-fz*r.fx-fx*r.fz;nz=fx*r.fx-fz*r.fz end
    nx,nz=normal(nx,nz)
    if nx then b.fx,b.fy=rotate(a,nx,nz) else b.fx=nil end
    b.source=r
    -- The closest visible opponent gets the only distance label, in any
    -- direction. For an exact tie keep the previous car to avoid flicker.
    local nearest=a.nearest
    if r.clearance and (not nearest or r.clearance<nearest.source.clearance or
        (r.clearance==nearest.source.clearance and r.id==a.labelID)) then a.nearest=b end
  end
  -- No traffic-dependent zoom or steering. Follow the real track centre.
  local side=cx and clamp(a.c*cx-a.d*cz,-7,7) or 0
  if not reset then side=side+(a.side-side)*ease end
  -- The previous 116 px bias left only 9.9 m behind the driver, despite
  -- an 18 m trigger. Fit the full exit radius, including the arrow outline.
  a.side=side
  a.py=frame.h*.5
  a.k=min(4.5,(a.py-14)/(g.keepRange or ((g.radius or 16)+2.5)))
  a.px=frame.w*.5-a.k*side
  return a
end
-- Connect only neighbouring, valid stations. Never draw across missing sides or a track jump.
local function border(points,first,last,j)
  for i=first,last do local p=points[i];P.point(p[j],p[j+1]) end
  P.stroke(edge,1.35)
end
local function strip(a,n)
  if n<2 then return end
  local points=a.edges
  local first,last=n,1
  for i=2,n do
    local p,q=points[i-1],points[i]
    -- Reject entire sections before submitting vertices across the Lua/UI boundary.
    if not (max(p[2],p[4],q[2],q[4])<0 or min(p[2],p[4],q[2],q[4])>a.h
      or max(p[1],p[3],q[1],q[3])<0 or min(p[1],p[3],q[1],q[3])>a.w) then
      first=min(first,i-1);last=i
      P.quad(p[1],p[2],q[1],q[2],q[3],q[4],p[3],p[4],lane)
    end
  end
  if first<last then border(points,first,last,1);border(points,first,last,3) end
end
local function vertex(a,n,x1,z1,x2,z2,v)
  n=n+1
  local p=a.edges[n]
  if not p then p={};a.edges[n]=p end
  p[1],p[2]=project(a,x1-v.x,z1-v.z)
  p[3],p[4]=project(a,x2-v.x,z2-v.z)
  return n
end
local function smooth(l,b,c,r) return (9*(b+c)-l-r)*.0625 end
local function road(a,pos)
  if not a.station then return end
  local m=a.m
  local step=m.length/m.n
  local mid=floor(a.station+.5)
  local stride=max(1,floor(2.6/step))
  local count=min(floor((m.n-1)/(2*stride)),ceil((205/a.k+abs(a.side)+5)/(step*stride))+1)
  local maxJump=max(12,step*stride*2.75)^2
  local n,b,l=0,nil,nil
  for i=mid-count*stride,mid+count*stride,stride do
    local index=Road.index(m,i)
    local c=index and Road.section(m,index)
    local link=c and c.valid and b and (b.x-c.x)^2+(b.z-c.z)^2<maxJump
    if not link then strip(a,n);n=0;b=nil;l=nil end
    if c and c.valid then
      if l and step*stride*a.k>15 then
        local id=Road.index(m,i+stride)
        local r=id and Road.section(m,id)
        if r and r.valid and (r.x-c.x)^2+(r.z-c.z)^2<maxJump then
          n=vertex(a,n,smooth(l.lx,b.lx,c.lx,r.lx),smooth(l.lz,b.lz,c.lz,r.lz),
            smooth(l.rx,b.rx,c.rx,r.rx),smooth(l.rz,b.rz,c.rz,r.rz),pos)
        end
      end
      n=vertex(a,n,c.lx,c.lz,c.rx,c.rz,pos)
      l=b;b=c
    end
  end
  strip(a,n)
end
local function surface(a,pos,masked)
  if masked then
    P.rect(0,0,a.w,a.h,back)
  else
    for j=1,10 do P.dot(a.w*.5,a.h*.5,23+j*7.3,soft,32) end
  end
  road(a,pos)
  local x,y=a.px,a.py
  local step=5*a.k
  local radius=min(3*step,150)
  P.line(x-radius,y,x+radius,y,axes,1.55)
  P.line(x,y-radius,x,y+radius,axes,1.55)
  for i=1,3 do
    local r=i*step
    if masked or r<min(y,a.h-y,x,a.w-x) then
      P.ring(x,y,r,rings[i],1.55,clamp(ceil(r*.66),24,80))
    end
  end
end
-- Arrow colour identifies the car. Only the readout carries urgency.
local function gapColour(m)
  local level=Clearance.risk(m)
  return level==2 and danger or level==1 and warning or player[1]
end
-- The notch and centre vein distinguish the nose at a glance even when a car spins.
local function arrow(x,y,fx,fy,w,col,focus)
  if not fx then
    P.dot(x,y,w*.83,rim);P.dot(x,y,w*.64,col[1]);return
  end
  local sx,sy=-fy,fx
  local tail=w*1.46
  local tip=w*1.93
  local notch=w*.48
  local tx,ty=x+fx*tip,y+fy*tip
  local bx,by=x-fx*tail,y-fy*tail
  local nx,ny=x-fx*notch,y-fy*notch
  local extra=focus and 1.85 or 1.50
  local ox,oy=tx+fx*extra*1.45,ty+fy*extra*1.45
  local ex,ey=bx-fx*extra*1.75,by-fy*extra*1.75
  P.tri(ox,oy,ex-sx*(w+extra),ey-sy*(w+extra),nx-fx*extra,ny-fy*extra,rim)
  P.tri(ox,oy,nx-fx*extra,ny-fy*extra,ex+sx*(w+extra),ey+sy*(w+extra),rim)
  P.tri(tx,ty,bx-sx*w,by-sy*w,nx,ny,col[1])
  P.tri(tx,ty,nx,ny,bx+sx*w,by+sy*w,col[2])
  P.line(x+fx*tip*.8,y+fy*tip*.8,nx,ny,col[3],focus and 1.35 or 1)
  if focus then
    P.line(bx-sx*w,by-sy*w,nx,ny,col[3],1.1)
    P.line(bx+sx*w,by+sy*w,nx,ny,col[3],1.1)
  end
end
-- A car beyond the visible road is a small outward tick, not a car placed
-- at an incorrect distance. The road, rings and all in-view arrows stay 1:1.
local function rival(a,b,w,col)
  local dx,dy=b.x*a.k,b.y*a.k
  local q=max(1,dx/(a.w-14-a.px),-dx/(a.px-14),dy/(a.h-14-a.py),-dy/(a.py-14))
  if q<=1 then arrow(a.px+dx,a.py+dy,b.fx,b.fy,w,col,false);return end
  local fx,fy=normal(dx,dy)
  local x,y=a.px+dx/q,a.py+dy/q
  P.line(x-fy*4,y+fx*4,x+fx*6,y+fy*6,rim,5)
  P.line(x+fy*4,y-fx*4,x+fx*6,y+fy*6,rim,5)
  P.line(x-fy*4,y+fx*4,x+fx*6,y+fy*6,col[1],2.5)
  P.line(x+fy*4,y-fx*4,x+fx*6,y+fy*6,col[1],2.5)
end
-- Start on the outside of the car. In a pack, use the next clear spot
-- without moving any actual car or covering the player's arrow.
local labelOffsets={{41,0},{-41,0},{0,24},{0,-24},{41,23},{41,-23},{-41,23},{-41,-23},
  {52,0},{-52,0},{52,26},{52,-26},{-52,26},{-52,-26},
  {76,0},{-76,0},{76,28},{76,-28},{-76,28},{-76,-28},{100,0},{-100,0},{126,0},{-126,0}}
local function contactLabel(cx,cy)
  P.rect(cx-44,cy-10,88,20,C.redDeep,5)
  P.mid(cx-43,cy-10,86,20,'КОНТАКТ',14.5,C.white)
end
local function nearestLabel(a,n,hit)
  local b=a.nearest
  local half=hit and 44 or 28
  if hit then
    -- The contour estimate may put another car closer in a pile-up.
    -- Keep the leader on the car reported by CSP, never on a guess.
    b=nil
    for i=1,n do
      if a.cars[i].source.id+1==hit.with then b=a.cars[i];break end
    end
    if not b then contactLabel(a.w*.5,11);return end
  elseif not b then a.labelID=nil;return end
  local x,y=a.px+b.x*a.k,a.py+b.y*a.k
  local dir=a.labelID==b.source.id and a.labelSide or 1
  if abs(b.x)>.75 then dir=b.x>0 and 1 or -1 end
  if not hit then a.labelID=b.source.id;a.labelSide=dir end
  local vertical=b.y<0 and -1 or 1
  for j=1,#labelOffsets do
    local offset=labelOffsets[j]
    local dx,dy=offset[1]*dir,offset[2]*vertical
    if hit and dx~=0 then dx=dx+(dx>0 and 16 or -16) end
    local cx,cy=x+dx,y+dy
    local free=cx>=half+1 and cx<=a.w-half-1 and cy>=10 and cy<=a.h-10
        and (abs(cx-a.px)>half+10 or abs(cy-a.py)>22)
    if free then
      for i=1,n do
        local other=a.cars[i]
        if other~=b and abs(a.px+other.x*a.k-cx)<half+10 and abs(a.py+other.y*a.k-cy)<22 then
          free=false;break
        end
      end
    end
    if free then
      local r=b.source
      local fg=hit and C.red or gapColour(r.clearance)
      if dx~=0 then
        local side=dx<0 and -1 or 1
        local sx,sy=x+8*side,y+dy*8/abs(dx)
        local len=hit and 44 or 25
        local ex,ey=cx-len*side,cy-dy*len/abs(dx)
        P.line(sx,sy,ex,ey,rim,2.5)
        P.line(sx,sy,ex,ey,fg,1.15)
      end
      if hit then contactLabel(cx,cy);return end
      a.distanceText=Clearance.label(r.clearance)
      P.mid(cx-27,cy-8,56,18,a.distanceText,15,rim)
      P.mid(cx-28,cy-9,56,18,a.distanceText,15,fg)
      return
    end
  end
  if hit then contactLabel(a.w*.5,11) end
end
local function impact(a,e,age)
  if not e or age<0 or age>=1.15 or e.x*e.x+e.z*e.z<.001 then return end
  local dir=math.atan2(a.fx*e.x-a.fy*e.z,-a.fy*e.x-a.fx*e.z)
  local fade=min(1,(1.15-age)*1.45)
  local red=P.ink(255,38,38,fade)
  P.arc(a.px,a.py,58,dir-.55,dir+.55,P.ink(65,0,4,fade*.48),14,18)
  P.arc(a.px,a.py,58,dir-.55,dir+.55,red,8,18)
  P.arc(a.px,a.py,69,dir-.32,dir+.32,red,3,14)
end
function R.draw(o)
  local g,v=o.grid,o.vehicle
  local hit=v.carHit
  if hit and (o.t<hit.time or o.t-hit.time>=1.15) then hit=nil end
  if g.nearN<1 and not hit then return end
  palette(o.settings)
  local a=fit(o)
  if not a then return end
  if not ready and ui.beginTextureShade and ui.endTextureShade and ui.isImageReady then
    ready=ui.isImageReady(mask)
  end
  P.clip(0,0,a.w,a.h)
  if ready then ui.beginTextureShade(mask) end
  local ok,why=pcall(surface,a,v.position,ready)
  if ready then P.endMask(0,0,a.w,a.h) end
  P.endClip()
  if not ok then ui.pathClear();error(why) end
  local w=clamp(a.k*1.05,3.7,5.1)
  for i=g.nearN,1,-1 do
    local b=a.cars[i]
    if b~=a.nearest then rival(a,b,w*.94,(b.source.clearance or b.source.beyond) and opponent or unknown) end
  end
  if a.nearest then rival(a,a.nearest,w*.94,selected) end
  arrow(a.px,a.py,a.fx,a.fy,w*1.09,player,true)
  if hit then impact(a,hit,o.t-hit.time) end
  nearestLabel(a,g.nearN,hit)
end
R.fit=fit
R.project=project
return R

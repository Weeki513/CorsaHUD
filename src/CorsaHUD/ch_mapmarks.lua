-- A marker has two independent locations. Its footprint or pin is always at
-- the true XZ position. Only the numbered label may be offset, with a leader.
local P=require('ch_paint')
local Shape=require('ch_shape')
local U=require('ch_utils')
local C=P.C
local M={}
local abs,min,max,sqrt=math.abs,math.min,math.max,math.sqrt
local me=P.ink(185,255,25)
local leader=P.ink(226,56,49)
local ahead=P.ink(247,148,34)
local behind=P.ink(54,192,82)
local lapUp=P.ink(238,213,59)
local lapDown=P.ink(105,160,255)
local quiet=P.ink(158,158,158)
local function role(o,r)
  if r.id==0 then return me end
  if r.retired or r.lane then return quiet end
  if r.place==1 then return leader end
  local l=o.laps
  if o.profile.type==3 and l.p and l.n and r.laps and r.progress then
    local gap=r.laps-l.n+(r.progress-o.track.start)%1-l.p
    if gap>=1 then return lapUp end
    if gap<=-1 then return lapDown end
  end
  if r.place and o.vehicle.place then
    if r.place<o.vehicle.place then return ahead end
    if r.place>o.vehicle.place then return behind end
  end
  return C.paper
end
local function add(a,o,r,x,z)
  local px=a.dx+x*a.cos-z*a.sin
  local py=a.dy+x*a.sin+z*a.cos
  local focus=r.id==0
  if not focus and (px<1 or px>299 or py<2 or py>200) then return end
  local i=a.nMarks+1
  local b=a.entries[i]
  if not b then b={};a.entries[i]=b end
  b.x=px;b.y=py;b.color=role(o,r);b.pos=r.place;b.r=r
  b.rad=focus and 11.3 or r.place and (r.place>=10 and 10 or 9.3) or 5
  b.focus=focus
  a.nMarks=i
end
local function space(a,at,x,y,radius)
  if x<radius+2 or x>315-radius or y<radius+2 or y>200-radius or (x+radius>236 and y+radius>146) then return false end
  for j=1,at-1 do
    local b=a.entries[j]
    if b.ax and (x-b.ax)^2+(y-b.ay)^2<(b.rad+radius+1.45)^2 then return false end
  end
  for i=1,a.nMarks do
    local b=a.entries[i]
    if abs(x-b.x)<radius+b.halfW and abs(y-b.y)<radius+b.halfH then return false end
  end
  return true
end
local ox,oy={},{}
for ring=1,3 do
  for j=1,ring*7 do
    local angle=math.pi*2*(j-1)/(ring*7)
    ox[#ox+1]=(ring*20+2)*math.cos(angle)
    oy[#oy+1]=(ring*20+2)*math.sin(angle)
  end
end
local displacements={0,-22,22,-44,44,-66,66,-88,88,-110,110}
local function locate(a,b,i)
  local x,y,r=b.x,b.y,b.rad
  b.leadY=nil
  do
    -- Read both cars in a door-to-door pass: labels sit outside the road.
    if not b.pos then return end
    local row=b.r
    local offset=x-a.px
    local pref=row.labelSide
    if b.focus then pref=-1
    elseif not pref or abs(offset)>.55*a.scale then pref=offset<0 and -1 or 1 end
    row.labelSide=pref
    -- Lead from the nose when three cars are abreast. This keeps the player's
    -- callout above the neighbouring car instead of drawing through its roof.
    if b.focus and b.known then
      b.leadY=y-b.hl-6
      y=y-max(24,b.hl+8)
    end
    local side=max(42,min(87,(a.trackWidth or 0)*a.scale*.6+18))
    for k=1,4 do
      local dir=k%2==1 and pref or -pref
      local tx=a.px+dir*(side+(k>2 and 27 or 0))
      if (tx-x)*dir<12 then tx=x+dir*26 end
      for j=1,#displacements do
        local ty=U.clamp(y+displacements[j],14,188)
        if space(a,i,tx,ty,r) then return tx,ty end
      end
    end
  end
  for j=1,#ox do
    if space(a,i,x+ox[j],y+oy[j],r) then return x+ox[j],y+oy[j] end
  end
  -- Keep the real pin in a tightly packed field, never cover the focused label.
end
local ready={}
local function car(a,b)
  local x,y=b.x,b.y
  local w,h=b.hw,b.hl
  local fx,fy=b.fx,b.fy
  local wx,wy=-fy*w,fx*w
  local hx,hy=fx*h,fy*h
  local col=b.color
  -- The footprint has the same metre scale as the road. Nose faces actual travel heading.
  if b.sprite and not ready[b.sprite] and ui.drawImageQuad and ui.isImageReady then
    ready[b.sprite]=ui.isImageReady(b.sprite)
  end
  if b.sprite and ready[b.sprite] then
    P.tile(b.sprite,x-wx+hx,y-wy+hy,x+wx+hx,y+wy+hy,x+wx-hx,y+wy-hy,x-wx-hx,y-wy-hy,col)
  else
    P.quad(x-wx+hx,y-wy+hy,x+wx+hx,y+wy+hy,x+wx-hx,y+wy-hy,x-wx-hx,y-wy-hy,col)
    P.line(x+hx*.34-wx*.74,y+hy*.34-wy*.74,x+hx*.34+wx*.74,y+hy*.34+wy*.74,C.ink,2)
  end
  if b.focus then
    local ax,ay=x+fx*(h+2),y+fy*(h+2)
    P.tri(ax-wx,ay-wy,ax+fx*5,ay+fy*5,ax+wx,ay+wy,col)
  end
end
local function init(a,b,o)
  local r=b.r
  local c=r.car
  local box=c and c.aabbSize
  local width=b.focus and o.vehicle.width or r.width or (box and U.num(box.x,.6,4.5))
  local len=b.focus and o.vehicle.length or r.length or (box and U.num(box.z,.85,10))
  local look=c and c.look
  local fx=b.focus and o.vehicle.lookX or (look and look.x) or r.lookX
  local fz=b.focus and o.vehicle.lookZ or (look and look.z) or r.lookZ
  b.known=width and len and fx and fz
  b.halfW=4;b.halfH=5
  if not b.known then return end
  fx,fz=fx*a.cos-fz*a.sin,fx*a.sin+fz*a.cos
  local mag=sqrt(fx*fx+fz*fz)
  if mag<.001 then b.known=false;return end
  b.fx=fx/mag;b.fy=fz/mag
  b.hw=width*a.scale*.5;b.hl=len*a.scale*.5
  b.halfW=abs(b.hw*b.fy)+abs(b.hl*b.fx)+2
  b.halfH=abs(b.hw*b.fx)+abs(b.hl*b.fy)+3
  if r.openWheel==nil then
    local ok,key=true,o.profile.id
    if not b.focus then ok,key=pcall(ac.getCarID,r.id) end
    r.openWheel=ok and key and Shape.open(key:lower()) or false
  end
  b.sprite=r.openWheel and 'radar-open.png' or 'radar-gt.png'
end
local function badge(b)
  local x,y,c,r=b.ax,b.ay,b.color,b.rad
  if not x then return end
  P.dot(x,y,r+1.55,C.mapShadow,24);P.dot(x,y,r,c,24)
  if b.pos then
    local ink=(c==leader) and C.white or C.ink
    P.mid(x-r+.5,y-r,r*2-1,r*2,P.int(b.pos),b.focus and 16.5 or 14.25,ink)
  elseif b.focus then
    P.tri(x,y-6,x+5,y+5,x-5,y+5,C.ink)
  end
end
-- The open ring identifies the driver without filling the space occupied
-- by nearby cars. Paint rival pins last, at their real projected positions.
local function locator(a,v)
  local x,y=a.px,a.py
  local r=a.compact and 12 or 10.5
  P.ring(x,y,r,C.mapShadow,6.4,32)
  P.ring(x,y,r,me,3.4,32)
  local fx,fz=v.lookX,v.lookZ
  if not fx or not fz then return end
  local dx,dy=fx*a.cos-fz*a.sin,fx*a.sin+fz*a.cos
  local mag=sqrt(dx*dx+dy*dy)
  if mag<.00001 then return end
  dx,dy=dx/mag,dy/mag
  local cx,cy=x+dx*(r+1),y+dy*(r+1)
  local tx,ty=cx+dx*6,cy+dy*6
  P.line(cx-5*dy,cy+5*dx,tx,ty,C.mapShadow,6)
  P.line(cx+5*dy,cy-5*dx,tx,ty,C.mapShadow,6)
  P.line(cx-5*dy,cy+5*dx,tx,ty,me,3.1)
  P.line(cx+5*dy,cy-5*dx,tx,ty,me,3.1)
end
local function overview(a,o)
  local v,g=o.vehicle,o.grid
  local c,d=a.cos,a.sin
  local radius=a.compact and 3.55 or g.count>38 and 1.75 or 2.15
  if not a.bins then a.bins={} end
  local stamp=(a.stamp or 0)+1
  a.stamp=stamp
  locator(a,v)
  local winX,winY,winRadius
  local free=true
  -- The 12 Hz sample is sufficient for rejecting a car beyond every corner
  -- of the close map. Retain a 35 m guard and live positions near the edge.
  local reach=a.compact and a.scale and (233/a.scale+35)^2
  local vx,vz=v.position.x,v.position.z
  for i=g.count-1,1,-1 do
    local r=g.cars[i]
    if r and r.seen and r.x and r.z and
      (not reach or (r.x-vx)^2+(r.z-vz)^2<=reach) then
      local p=a.compact and r.car and r.car.position
      local wx,wz=p and p.x or r.x,p and p.z or r.z
      local x,y=a.dx+wx*c-wz*d,a.dy+wx*d+wz*c
      if x>=0 and x<=323 and y>=0 and y<=201 then
        local dist=(x-a.px)^2+(y-a.py)^2
        if dist<49 then free=false end
        local bin=math.floor(x/10)+math.floor(y/10)*40
        local col=a.compact and C.paper or role(o,r)
        local rad=dist<64 and min(1.7,radius) or radius
        if col==leader then winX,winY,winRadius=x,y,dist<64 and 1.9 or 3.15
        elseif a.compact or dist<196 or a.bins[bin]~=stamp then
          a.bins[bin]=stamp
          P.dot(x,y,rad+1,C.mapShadow,12)
          P.dot(x,y,rad,col,12)
        end
      end
    end
  end
  if winX then
    P.dot(winX,winY,winRadius+1,C.mapShadow,14)
    P.dot(winX,winY,winRadius,leader,14)
  end
  if free then
    P.dot(a.px,a.py,4.5,C.mapShadow,16)
    P.dot(a.px,a.py,2.7,me,16)
  end
end
function M.draw(a,o,localView)
  a.localView=localView
  if not localView or a.compact then overview(a,o);return end
  local v,g=o.vehicle,o.grid
  if not a.entries then a.entries={};a.driver={id=0} end
  a.nMarks=0
  a.driver.place=v.place
  add(a,o,a.driver,v.position.x,v.position.z)
  -- Stable order: the player and leader always get the first available labels.
  local sorted=o.profile.preset.standings and o.settings.board and g.rowCount
  for i=1,sorted or (g.count-1) do
    local r=sorted and g.rows[i] or g.cars[i]
    if r and r.id~=0 and r.seen and r.x and r.z then
      local p=r.car and r.car.position
      add(a,o,r,p and p.x or r.x,p and p.z or r.z)
    end
  end
  for i=1,a.nMarks do init(a,a.entries[i],o) end
  for i=1,a.nMarks do
    local b=a.entries[i]
    b.ax,b.ay=locate(a,b,i)
    if b.ax and (abs(b.ax-b.x)>1 or abs(b.ay-b.y)>1) then
      local sy=b.leadY or b.y
      P.line(b.x,sy,b.ax,b.ay,C.mapShadow,2.9)
      P.line(b.x,sy,b.ax,b.ay,b.color,1.25)
    end
  end
  for i=a.nMarks,1,-1 do
    local b=a.entries[i]
    if b.known then car(a,b)
    else P.dot(b.x,b.y,4,C.ink,12);P.dot(b.x,b.y,2.75,b.color,12) end
  end
  for i=a.nMarks,1,-1 do badge(a.entries[i]) end
end
return M

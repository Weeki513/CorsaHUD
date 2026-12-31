-- Minimum planar clearance between two car footprints in metres.
-- The HUD artwork is never used as physics geometry. All local coordinates
-- are measured from the model origin, +x right and +y rearwards.
local U=require('ch_utils')
local profiles=require('ch_perimeters')
local num,abs,min,max,sqrt=U.num,math.abs,math.min,math.max,math.sqrt
local bodies={}
local Q={}

-- Cache a binary hierarchy of segment bounds. Segments remain independent
-- so an opponent beside a narrow nose does not hit an imaginary convex hull.
local function line(n,x,y,u,v)
  n=n or {}
  n.ax=x;n.ay=y;n.dx=u-x;n.dy=v-y
  local d=n.dx*n.dx+n.dy*n.dy
  n.inv=d>1e-15 and 1/d or 0
  n.x=(x+u)*.5;n.y=(y+v)*.5
  n.w=abs(n.dx)*.5;n.h=abs(n.dy)*.5
  return n
end
local function pair(n,l,r)
  n=n or {}
  local a=min(l.x-l.w,r.x-r.w)
  local b=max(l.x+l.w,r.x+r.w)
  local c=min(l.y-l.h,r.y-r.h)
  local d=max(l.y+l.h,r.y+r.h)
  n.l=l;n.r=r;n.x=(a+b)*.5;n.y=(c+d)*.5
  n.w=(b-a)*.5;n.h=(d-c)*.5;n.span=n.w+n.h
  return n
end
local function contour(p,i,j,sign)
  if j-i==2 then return line(nil,sign*p[i+1]*.001,p[i]*.001,sign*p[j+1]*.001,p[j]*.001) end
  local k=i+2*math.floor((j-i)/4)
  return pair(nil,contour(p,i,k,sign),contour(p,k,j,sign))
end
local function body(p)
  local a=bodies[p]
  if a then return a end
  local n=#p
  local front=line(nil,-p[2]*.001,p[1]*.001,p[2]*.001,p[1]*.001)
  local rear=line(nil,-p[n]*.001,p[n-1]*.001,p[n]*.001,p[n-1]*.001)
  local middle=1+2*math.floor((n-2)/4)
  local f=pair(nil,contour(p,1,middle,-1),contour(p,1,middle,1))
  local b=pair(nil,contour(p,middle,n-1,-1),contour(p,middle,n-1,1))
  a=pair(nil,pair(nil,front,f),pair(nil,b,rear))
  bodies[p]=a
  return a
end

-- One reusable four-edge box per exposed tyre. Only the wheel subtrees
-- change with steering. Unknown models use their own measured CSP bounds.
local function rect(n,x,y,c,s,w,h)
  n=n or {}
  if n.cx==x and n.cy==y and n.co==c and n.si==s and n.hw==w and n.hh==h then return n,false end
  n.cx=x;n.cy=y;n.co=c;n.si=s;n.hw=w;n.hh=h
  local ux,uy=c*w,s*w
  local vx,vy=-s*h,c*h
  local ax,ay=x-ux-vx,y-uy-vy
  local bx,by=x+ux-vx,y+uy-vy
  local dx,dy=x-ux+vx,y-uy+vy
  local ex,ey=x+ux+vx,y+uy+vy
  local first,last=n.l,n.r
  first=pair(first,line(first and first.l,ax,ay,bx,by),line(first and first.r,bx,by,ex,ey))
  last=pair(last,line(last and last.l,ex,ey,dx,dy),line(last and last.r,dx,dy,ax,ay))
  return pair(n,first,last),true
end
local function wheel(q,c,i)
  local k=i<=2 and 1 or 5
  local t=q.profile.tyres
  local x=t[k]*(i%2==1 and -.001 or .001)
  local y,w,h=t[k+1]*.001,t[k+2]*.001,t[k+3]*.001
  local co,si=1,0
  local wheel=c.wheels and c.wheels[i-1]
  if wheel then
    local width=num(wheel.tyreWidth,.07,.65)
    local radius=num(wheel.tyreRadius,.075,.65)
    if width and abs(.5*width-w)<w*.4 then w=.5*width end
    if radius and abs(radius-h)<h*.35 then h=radius end
    local p,v=wheel.position,wheel.look
    local a,b=c.side,c.look
    if a and b then
      if p and c.position then
        local dx,dy,dz=p.x-c.position.x,p.y-c.position.y,p.z-c.position.z
        local lateral=-(a.x*dx+a.y*dy+a.z*dz)
        local longitudinal=-(b.x*dx+b.y*dy+b.z*dz)
        -- Remote cars sometimes supply zeroes or stale wheel transforms.
        if abs(lateral-x)<.18 and abs(longitudinal-y)<.23 then x=lateral;y=longitudinal end
      end
      if v then
        local f=b.x*v.x+b.y*v.y+b.z*v.z
        local r=-(a.x*v.x+a.y*v.y+a.z*v.z)
        local len=f*f+r*r
        if len>.5 and len<1.1 then
          local inv=1/sqrt(len)
          co=f*inv;si=r*inv
        end
      end
    end
  end
  local changed
  q[i],changed=rect(q[i],x,y,co,si,w,h)
  return changed
end
local function refresh(q,c)
  if not q.profile or not q.profile.tyres then return end
  local a,b,d,e=wheel(q,c,1),wheel(q,c,2),wheel(q,c,3),wheel(q,c,4)
  if a or b or d or e then
    if a or b then q.front=pair(q.front,q[1],q[2]) end
    if d or e then q.rear=pair(q.rear,q[3],q[4]) end
    q.root=pair(q.root,pair(q.nose,q.body.l,q.front),pair(q.tail,q.body.r,q.rear))
    q.nose=q.root.l;q.tail=q.root.r
  end
end
function Q.new(id,c)
  local p=id and profiles[id:lower()]
  if p then
    local q={profile=p,body=body(p)}
    if p.tyres then refresh(q,c) else q.root=q.body end
    return q
  end
  local d,m=c.aabbSize,c.aabbCenter
  if not d or not num(d.x,.45,5) or not num(d.z,.7,12) then return end
  local x=m and num(m.x,-1,1) or 0
  local y=m and num(m.z,-5,5) or 0
  return {root=rect(nil,-x,-y,1,0,d.x*.5,d.z*.5),box=true}
end
function Q.prepare(row,c,i,stamp)
  local q=row.footprint
  if not q then
    local ok,id=pcall(ac.getCarID,i)
    q=Q.new(ok and id or nil,c)
    row.footprint=q
  elseif q.stamp~=stamp then refresh(q,c) end
  if q then q.stamp=stamp end
  return q
end

-- Convert B to A's frame lazily. No temporary point tables in a pair query.
-- These scratch values live for one synchronous recursive descent.
local co,si,tx,ty,acx,asx,edgeA,edgeB
local function lower(a,b)
  local x=abs(co*b.x-si*b.y+tx-a.x)-a.w-acx*b.w-asx*b.h
  local y=abs(si*b.x+co*b.y+ty-a.y)-a.h-asx*b.w-acx*b.h
  return (x>0 and x*x or 0)+(y>0 and y*y or 0)
end
local function pointSegment(x,y,u,v,inv)
  local t=(x*u+y*v)*inv
  if t>=1 then x=x-u;y=y-v
  elseif t>0 then x=x-u*t;y=y-v*t end
  return x*x+y*y
end
local function segments(a,b)
  local x=co*b.ax-si*b.ay+tx-a.ax
  local y=si*b.ax+co*b.ay+ty-a.ay
  local u,v=a.dx,a.dy
  local p,q=co*b.dx-si*b.dy,si*b.dx+co*b.dy
  local det=u*q-v*p
  if det~=0 then
    local f,g=(x*q-y*p)/det,(x*v-y*u)/det
    if f>=0 and f<=1 and g>=0 and g<=1 then return 0 end
  end
  return min(pointSegment(x,y,u,v,a.inv),pointSegment(x+p,y+q,u,v,a.inv),
    pointSegment(-x,-y,p,q,b.inv),pointSegment(u-x,v-y,p,q,b.inv))
end
local function visit(a,b,best)
  if not a.l and not b.l then
    local d=segments(a,b)
    if d<best then edgeA=a;edgeB=b;return d end
    return best
  end
  local f,g,h,i
  if not b.l or a.l and a.span>b.span then f,g,h,i=a.l,b,a.r,b
  else f,g,h,i=a,b.l,a,b.r end
  local l,r=lower(f,g),lower(h,i)
  if r<l then f,g,h,i,l,r=h,i,f,g,r,l end
  if l<best then best=visit(f,g,best) end
  if r<best then best=visit(h,i,best) end
  return best
end
local function contains(a,x,y)
  if a.box then
    local n=a.root
    return abs(x-n.x)<=n.w and abs(y-n.y)<=n.h
  end
  local p=a.profile
  x=abs(x)*1000;y=y*1000
  if x>a.body.w*1000 or y<p[1] or y>p[#p-1] then return false end
  local i,j=1,#p-1
  while i+2<j do
    local k=i+2*math.floor((j-i)/4)
    if y<p[k] then j=k else i=k end
  end
  return x<=p[i+1]+(p[j+1]-p[i+1])*(y-p[i])/(p[j]-p[i])
end
local function inside(a,b,c,s,x,y)
  local r=b.body or b.root
  if contains(a,x+c*r.x-s*r.y,y+s*r.x+c*r.y) then return true end
  if b[1] then
    for i=1,4 do
      r=b[i]
      if contains(a,x+c*r.x-s*r.y,y+s*r.x+c*r.y) then return true end
    end
  end
  return false
end
-- dx,dy are origin offsets in the driver's side/rear frame. The opposing
-- car's direction is (fx,fy) in that frame. Unit scale is always metres.
function Q.distance(a,b,dx,dy,fx,fy,limit)
  if not a or not b then return nil end
  local norm=fx*fx+fy*fy
  if not (norm>.25 and norm<1.2) then return nil end
  norm=1/sqrt(norm)
  co=-fy*norm;si=fx*norm;tx=dx;ty=dy;acx=abs(co);asx=abs(si)
  local cap=limit and limit*limit or math.huge
  local bound=lower(a.root,b.root)
  if bound>cap then return nil,true end
  -- Previous winning edges are still valid members of the same trees.
  -- Re-evaluate them at the current pose, never reuse an earlier distance.
  -- Their new distance is an upper bound for pruning the remaining pairs.
  local best=cap
  if b.owner==a and b.edgeA then
    edgeA=b.edgeA;edgeB=b.edgeB
    best=min(cap,segments(edgeA,edgeB))
  else
    edgeA=nil;edgeB=nil
  end
  if bound<best then best=visit(a.root,b.root,best) end
  b.owner=a;b.edgeA=edgeA;b.edgeB=edgeB
  -- If one footprint (or a detached wheel) lies entirely inside the other,
  -- no boundary crosses. Report zero clearance, never a collision event.
  if bound==0 and best>0 and (inside(a,b,co,si,dx,dy) or
      inside(b,a,co,-si,-co*dx-si*dy,si*dx-co*dy)) then return 0 end
  if best>=cap then return nil,true end
  if best<1e-12 then return 0 end
  -- Remove floating point noise at exact unit and colour boundaries.
  return math.floor(sqrt(best)*10000000+.5)/10000000
end
-- Only the readout and its leader use a danger level. Contact is a separate event.
function Q.risk(m)
  if m==nil or m>=1 then return 0 end
  if m<.30 then return 2 end
  return 1
end
-- Cache only the small set of strings the radar can actually display.
-- Rounding must never cross a unit or danger boundary.
local labels={}
function Q.label(m)
  if not m then return nil end
  if Q.risk(m)==2 then return '<30 см' end
  local k
  if m<1 then k=min(99,math.floor(m*100+.5))
  elseif m<9.95 then k=math.floor(m*10+.5)*10
  else k=math.floor(m+.5)*100 end
  local text=labels[k]
  if not text then
    if k<100 then text=k..' см'
    elseif k<1000 then text=math.floor(k/100)..','..(k/10%10)..' м'
    else text=(k/100)..' м' end
    labels[k]=text
  end
  return text
end
return Q

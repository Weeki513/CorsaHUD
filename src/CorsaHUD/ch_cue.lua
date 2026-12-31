-- One physical corner, shared by the card, full map and the approach on the
-- next lap. The reminder is silent. No extra observation or advice is made.
local U=require('ch_utils')
local M={}
local abs,min,max,floor,sqrt=math.abs,math.min,math.max,math.floor,math.sqrt
local actions={earlyBrake=true,lateBrake=true,gas=true,release=true,traction=true,line=true}
local function project(m,d)
  local f=(d/m.length+(m.start or 0))%1*m.n
  local i=floor(f)%m.n+1
  local j=i%m.n+1
  local k=f-floor(f)
  return m.x[i]+(m.x[j]-m.x[i])*k,m.z[i]+(m.z[j]-m.z[i])*k
end
-- Draw the road in the direction of travel with the approach at the
-- bottom. The main map instead uses its normal north-up/rotated transform.
local function make(m,z)
  if not m or not m.n or not m.x or not m.z or not m.length or not z.first then return end
  local pad=min(48,(z.last-z.first)*.22)
  local a,b=max(0,z.first-pad),min(m.length-.01,z.last+pad)
  local x0,y0=project(m,a)
  local x1,y1=project(m,a+min(19,(b-a)*.12))
  local u,v=x1-x0,y1-y0
  local len=sqrt(u*u+v*v)
  if len<.05 then return end
  u=u/len;v=v/len
  local lo,hi,top,base=0,0,0,0
  local g={x={},z={},sx={},sy={},n=U.clamp(floor((b-a)/5),17,60)}
  for i=1,g.n do
    local t=(i-1)/(g.n-1)
    g.x[i],g.z[i]=project(m,z.first+t*(z.last-z.first))
    local x,y=project(m,a+t*(b-a))
    local dx,dy=x-x0,y-y0
    local sx,sy=-dx*v+dy*u,-dx*u-dy*v
    lo=min(lo,sx);hi=max(hi,sx);top=min(top,sy);base=max(base,sy)
    g.sx[i]=sx;g.sy[i]=sy
  end
  g.ax,g.az=project(m,z.aim or (z.first+z.last)*.5)
  local scale=min(47/max(1,hi-lo),39/max(1,base-top))
  for i=1,g.n do
    g.sx[i]=41+(g.sx[i]-(lo+hi)*.5)*scale
    g.sy[i]=34+(g.sy[i]-(top+base)*.5)*scale
  end
  return g
end
local function label(z,way)
  if not z then return end
  local name=z.name or ''
  if name:match('^Т%d+$') or name:lower():match('^t?%s*%d+$') or name:lower():match('^turn%s*%d+$') then name='' end
  if name=='' and z.first then
    name=z.first>=1000 and string.format('%.1f км',z.first*.001):gsub('%.',',') or U.round(z.first)..' м'
  end
  if way and name~='' then
    if U.short(way..name,23)==way..name then return way..' · '..name end
    return way
  end
  return way or name~='' and name or 'Участок трассы'
end
function M.reset(t)
  t.upcoming=nil;t.reminder=nil;t.focus=nil
end
function M.note(o,t,r,note)
  local z=note.zone
  if not z then return end
  z.drawing=z.drawing or make(o.track,z)
  note.place=label(z,z.way)
  local faster=note.id=='progress' or (note.loss or 0)<0
  local ms=note.id=='progress' and note.change or note.loss
  note.margin=(faster and 'Выигрыш ' or 'Потеря ')..string.format('%.1f',abs(ms)*.001):gsub('%.',',')..' с'
  if not z.first or not o.settings.cornerReminder or not actions[note.id] or not note.confident or note.dirty then return end
  -- The measured brake point is a deadline, not a command to brake there.
  local brake=note.row and note.row[3] or -1
  local before=brake>=0 and min(brake,z.first) or z.first
  t.upcoming=t.upcoming or {}
  t.upcoming[z.key]={zone=z,lap=r.lap+1,group=r.group,set=r.tyreSet,gate=before,short=note.short,
    way=z.way or note.place,last=-1,id=note.id,loss=note.loss}
end
function M.step(o,t,r)
  if not t.upcoming then return end
  if t.mode==1 or not o.settings.cornerReminder then M.reset(t);return end
  local l,v=o.laps,o.vehicle
  local p=l.p*o.track.length
  local speed=max(1,v.speed/3.6)
  local closest
  t.reminder=nil;t.focus=nil
  for key,q in pairs(t.upcoming) do
    if q.lap<l.n or q.lap==l.n and (p>=q.zone.last or q.group~=r.group or q.set~=r.tyreSet) then
      t.upcoming[key]=nil
    elseif q.lap==l.n and (not closest or q.gate<closest.gate) then closest=q end
  end
  if not closest then return end
  local q=closest
  local dist=q.gate-p
  if dist>U.clamp(speed*7,100,580) then return end
  t.focus=q
  if q.done then return end
  if dist<max(26,speed*1.45) or q.expires and o.t>=q.expires then q.done=true;return end
  if t.tip or v.speed<18 or v.pitLane or v.pitBox or v.contact or o.grid and (o.grid.nearN or 0)>0
      or o.engineer and o.engineer.screen and o.engineer.screen~='saved' then
    if q.expires then q.done=true end
    return
  end
  if not q.expires then
    q.life=min(5.5,dist/speed-1.45)
    if q.life<1.7 then q.done=true;return end
    q.expires=o.t+q.life
  end
  local metres=max(10,floor((q.zone.first-p+5)/10)*10)
  if q.last~=metres then
    q.last=metres;q.place=q.way;q.margin='Через '..metres..' м'
  end
  t.reminder=q
end
function M.sign(P,note,col)
  local g=note.zone and note.zone.drawing
  if not g then return 16 end
  P.rect(10,6,62,55,P.C.cell,9)
  local x,y=g.sx,g.sy
  for i=1,g.n do P.point(x[i],y[i]) end
  P.stroke(col,3.2,false)
  P.dot(x[1],y[1],3.1,P.C.paper)
  local i=g.n
  local dx,dy=x[i]-x[i-2],y[i]-y[i-2]
  local l=max(.01,sqrt(dx*dx+dy*dy))
  dx=dx/l;dy=dy/l
  P.tri(x[i]+dx*4,y[i]+dy*4,x[i]-4*dx-4.4*dy,y[i]-4*dy+4.4*dx,x[i]-4*dx+4.4*dy,y[i]-4*dy-4.4*dx,col)
  return 82
end
function M.map(o,a,P)
  local t=o.trainer
  if not t or t.mode==1 or o.settings.engineer==false then return end
  local tip=t.tip and t.untilTime and t.untilTime>o.t and t.tip or t.focus
  local g=tip and tip.zone and tip.zone.drawing
  if not g then return end
  local col=(tip.id=='progress' or (tip.loss or 0)<0) and P.C.lime or P.C.amber
  local x=a.dx+g.ax*a.cos-g.az*a.sin
  local y=a.dy+g.ax*a.sin+g.az*a.cos
  if a.q==0 then
    for i=1,g.n do
      P.point(a.dx+g.x[i]*a.cos-g.z[i]*a.sin,a.dy+g.x[i]*a.sin+g.z[i]*a.cos)
    end
    P.stroke(col,6,false)
    P.ring(x,y,10,P.C.mapShadow,4)
    P.ring(x,y,10,col,2.3)
  end
end
return M

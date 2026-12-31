local P=require('ch_paint')
local Cache=require('ch_cache')
local Shape=require('ch_shape')
local Tyres=require('ch_tyres')
local C=P.C
local H={}
local labels={'ПЛ','ПП','ЗЛ','ЗП'}
local normal={P.ink(143,148,153),P.ink(168,173,178),P.ink(150,155,160)}
local function surface(w,n,j)
  if not n then return C.glass end
  local f=Tyres.temp(w,n)
  if f>0 then return n-w.band.hi>9 and C.hot or C.warm end
  if f<0 then return w.band.lo-n>12 and C.cool or C.frost end
  return normal[j]
end
local function readings(w,left)
  local r=w.view
  if not r then r={};w.view=r end
  if r.version~=w.version or r.left~=left then
    r.version=w.version;r.left=left
    r.psi=w.psi and string.format('%.1f',w.psi) or '—'
    r.wear=w.wear and string.format('%02d',math.floor(w.wear*100+.5)) or '—'
    r.core=P.int(w.core);r.skin=P.int(w.skin)
    local a,b=w.inside,w.outside
    if left then a,b=b,a end
    r[1]=surface(w,a,1);r[2]=surface(w,w.middle,2);r[3]=surface(w,b,3)
    r[4]=P.int(a);r[5]=P.int(w.middle);r[6]=P.int(b)
  end
  return r
end
local function wheel(w,ax,left,numbers)
  local width=numbers and 53 or 35
  local x=left and 194-ax.inner-width or 194+ax.inner
  local top=ax.y-20
  P.rect(x-1.4,top-1.5,width+2.8,43,C.screen,5.5)
  if not w.supported then P.outline(x,top,width,40,C.rail,5,1.2);return end
  local r=readings(w,left)
  local gap=2.1
  local bw=(width-2*gap)/3
  for j=1,3 do
    local px=x+(j-1)*(bw+gap)
    local fill=r[j]
    P.rect(px,top,bw,40,fill,numbers and 3 or 3.8)
    if fill==C.glass then P.outline(px,top,bw,40,C.line,3,1) end
    if numbers then
      P.digits(px+.25,top+10,bw-.5,20,r[j+3],13.5,(fill==C.glass or fill==C.hot) and C.paper or C.ink,0)
    end
  end
  if w.blown or w.susp and w.susp>.001 then
    P.outline(x-1,top-1,width+2,42,w.blown and C.red or C.amber,5.5,2)
    if w.blown then P.line(x+2,top+37,x+width-2,top+3,C.red,2.7) end
  end
end
local function carSpace(o)
  local h=o.layout.health.h
  local scale=math.min(o.settings.zoneNumbers and .785 or .985,(h-38)/132)
  local cy=(h-34)*.5
  P.localSpace(71-194*scale,cy-66*scale,scale)
end
local function base(o)
  local h=o.layout.health.h
  local dy=(h-30)*.25
  P.panel(438,h)
  P.line(142,12,142,h-12,C.line,1.1)
  P.mid(179,2,60,27,'ПОВ.°',14.5,C.mid)
  P.mid(242,2,60,27,'ЯДРО°',14.5,C.mid)
  P.mid(308,2,66,27,'PSI',15.5,C.mid)
  P.mid(374,2,62,27,'ИЗН. %',14.5,C.mid)
  P.line(153,30,427,30,C.line,1)
  P.line(153,30+2*dy,427,30+2*dy,C.line,1.1)
  for i=1,4 do P.mid(144,30+(i-1)*dy,33,dy,labels[i],16.8,C.mid) end
  carSpace(o)
  Shape.paint(o.vehicle.diagram)
end
local function condition(o,v)
  local shape=v.diagram
  carSpace(o)
  Shape.damage(shape,v.damage)
  for j=1,4 do
    wheel(v.wheels[j],shape.axles[j<=2 and 1 or 2],j%2==1,o.settings.zoneNumbers)
  end
  if v.engine and v.engine<999 then
    P.rect(172,41,44,23,v.engine<=0 and C.redDeep or C.ink,4)
    P.mid(173,41,42,23,'ДВС',17,v.engine<=0 and C.white or C.amber)
  end
  if v.gearbox and v.gearbox>.001 then
    P.rect(172,72,44,23,v.gearbox>=1 and C.redDeep or C.ink,4)
    P.mid(173,72,42,23,'КПП',17,v.gearbox>=1 and C.white or C.amber)
  end
end
-- Reserve the arrow cell only while it is used. Centre the complete group.
local function metric(x,y,text,dir,high,width)
  local alarm=dir and dir~=0
  local col=text=='—' and C.quiet or not alarm and C.paper or dir<0 and C.frost or high
  local gap=alarm and 15 or 0
  local cells=#text-(text:find('.',1,true) and .51 or 0)
  local span=math.min(width-gap,cells*P.pitch(P.readout,31))
  local start=x-(span+gap)*.5
  P.digits(start,y-15.5,span,31,text,P.readout,col,0)
  if alarm then
    local tip=start+span+8
    P.line(tip,y+dir*7,tip,y-dir*7,col,2.4)
    P.line(tip-5,y-dir*1.7,tip,y-dir*7.8,col,2.45)
    P.line(tip+5,y-dir*1.7,tip,y-dir*7.8,col,2.45)
  end
end
function H.events(o)
  local v,t=o.vehicle,o.t
  if not v.diagram or not v.hits[v.hitIndex] or t-v.hits[v.hitIndex].time>=1.15 then return end
  carSpace(o)
  for i=1,#v.hits do
    local e=v.hits[i]
    local age=t-e.time
    if e.kind and age>=0 and age<1.15 then Shape.contact(v.diagram,e,age) end
  end
end
function H.draw(o)
  local v,l,r=o.vehicle,o.laps,o.layout.health
  if not v.diagram or v.diagram.id~=o.profile.id then v.diagram=Shape.new(o.profile.id,v) end
  Cache.panel(o,'car',r,base,v.diagram)
  P.use(r)
  condition(o,v)
  P.use(r)
  local dy=(r.h-30)*.25
  for i=1,4 do
    local w=v.wheels[i]
    local d=readings(w,i%2==1)
    local y=30+(i-.5)*dy
    metric(209,y,d.skin,w.skinHeat,C.red,60)
    metric(272,y,d.core,w.heat,C.red,60)
    if w.blown then P.mid(305,y-15,72,30,'FLAT',20,C.red)
    else metric(341,y,d.psi,w.pressure,C.amber,72) end
    metric(405,y,d.wear,w.worn and 1 or 0,C.red,58)
  end
  if l.tyreLife and l.limiting then
    if l.lastLife~=l.tyreLife or l.lastCorner~=l.limiting or l.lastBasis~=l.tyreBasis then
      l.lastLife=l.tyreLife;l.lastCorner=l.limiting
      l.lastBasis=l.tyreBasis
      l.lifeTitle=labels[l.limiting]..(l.tyreBasis=='curve' and '  до −3% сц.' or '  до 75% изн.')
      local tenths=math.floor(l.tyreLife*10+.5)
      if tenths<1 then l.lifeText='< 0,1 круга'
      elseif tenths%10~=0 then l.lifeText=string.format('≈ %.1f круга',tenths*.1):gsub('%.',',')
      else
        local n=tenths/10
        local ending=n%100>=11 and n%100<=14 and 'кругов' or n%10==1 and 'круг' or n%10>=2 and n%10<=4 and 'круга' or 'кругов'
        l.lifeText='≈ '..P.int(n)..' '..ending
      end
    end
    P.mid(4,r.h-36,134,16,l.lifeTitle,14.4,C.mid)
    P.mid(4,r.h-21,134,19,l.lifeText,16.4,C.paper)
  end
end
return H

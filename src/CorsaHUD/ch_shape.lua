-- A small, original plan view composed only of CSP drawing primitives.
-- Body dimensions are selected by car ID, regardless of discipline overrides.
local DB=require('ch_dimensions')
local P=require('ch_paint')
local U=require('ch_utils')
local C=P.C
local S={}
local abs,min,max,clamp=math.abs,math.min,math.max,U.clamp
local cx,top,length=194,6,120
local stations={0,.042,.11,.20,.29,.385,.47,.555,.635,.72,.81,.90,.963,1}
local alloy=P.ink(216,216,216)
local detail=P.ink(187,187,187,.80)
local shell=P.ink(46,46,46,.85)
local shade=P.ink(108,108,108,.65)
local screen=P.ink(11,11,11,.98)
local fallback={'coupe',4.55,1.83,.20,.80,.84,.84,.43,.72,.65,0,.61,.86,.96,1,.97,.94,.93,.93,.95,.98,1,.98,.86,.67}
local function width(a)
  return clamp(60*a[3]/a[2],16,44)
end
local function outline(a,s)
  local kind=a[1]
  local w=s.half
  local x,y={},{}
  for j=1,#stations do
    x[j]=a[j+11]*w;y[j]=top+length*stations[j]
  end
  -- Separate the nose, front plane, sidepods and diffuser for single-seaters.
  if s.single then
    if kind=='cigar' then
      x[1]=w*.18;x[2]=w*.32;x[3]=w*.40
      for i=4,11 do x[i]=clamp(x[i],w*.34,w*.55) end
      x[12]=w*.33;x[13]=w*.22;x[14]=w*.09
    else
      local wing=max(.6,a[13],a[14])
      x[1]=w*.25;x[2]=w*wing;x[3]=w*wing
      y[2]=top+4.6;y[3]=top+10.7
      x[4]=w*(kind=='classic' and .31 or .16);y[4]=top+11.3
      x[5]=clamp(w*a[16]*.69,w*.21,w*.34)
      x[6]=w*max(.51,a[17]*.93)
      x[7]=w*max(.59,a[18])
      x[8]=w*max(.58,a[19]*.98)
      x[9]=w*max(.43,a[20]*.85)
      x[10]=w*max(.34,a[21]*.63)
      x[11]=w*max(.25,a[22]*.42)
      x[12]=w*.24;y[12]=top+length-13
      x[13]=w*clamp(a[24],.45,.83);x[14]=x[13]
      y[13]=top+length-11
    end
  elseif kind=='kart' then
    x[1]=w*.43;x[2]=w*.77;x[3]=w*.82
    x[4]=w*.3;x[5]=w*.3;x[6]=w*.69
    x[10]=w*.72;x[11]=w*.39;x[12]=w*.41;x[13]=w*.72;x[14]=w*.68
  end
  s.x=x;s.y=y
  local left,right,front,rear={},{},{},{}
  local function push(t,j,dir)
    t[#t+1]=cx+x[j]*dir;t[#t+1]=y[j]
  end
  for i=3,1,-1 do push(front,i,-1) end
  for i=1,3 do push(front,i,1) end
  for i=12,14 do push(rear,i,-1) end
  for i=14,12,-1 do push(rear,i,1) end
  for i=3,12 do push(left,i,-1);push(right,i,1) end
  s.zones={front,rear,left,right}
end
function S.open(id)
  local d=DB[id]
  if not d then return nil end
  local k=d[1]
  return k=='halo' or k=='formula' or k=='classic' or k=='cigar' or k=='kart'
end
function S.new(id,v)
  local a=DB[id]
  if not a then
    a={}
    for j=1,#fallback do a[j]=fallback[j] end
    a[2]=v.length or a[2];a[3]=v.width or a[3]
  end
  local kind=a[1]
  local single=kind=='halo' or kind=='formula' or kind=='classic' or kind=='cigar'
  local s={id=id,data=a,kind=kind,single=single,half=width(a),axles={}}
  outline(a,s)
  for j=1,2 do
    local y=clamp(top+a[3+j]*length,j==1 and 24 or 86,j==1 and 46 or 108)
    local rim=s.half*a[5+j]
    local inside=clamp(single and rim+3.2 or s.half+1+(a[5+j]-.8)*9,14,32)
    s.axles[j]={y=y,inner=inside}
  end
  return s
end
local function plane(y,wa,wb,h,col)
  P.quad(cx-wa,y,cx+wa,y,cx+wb,y+h,cx-wb,y+h,col)
end
local function trace(path,color,line)
  for j=1,#path,2 do P.point(path[j],path[j+1]) end
  P.stroke(color,line)
end
local function edges(s)
  for j=1,4 do trace(s.zones[j],alloy,1.55) end
end
local function lamp(a,w,j,front)
  local k=front and 26 or 30
  if not a[k] or a[k]==0 then
    local y=front and top+7 or top+length-6
    P.line(cx+j*w*.48,y,cx+j*w*.83,y+(front and 3 or -1),alloy,1.7)
    return
  end
  local inner=clamp(a[k],.29,.79)
  local outer=clamp(a[k+1],inner+.13,.966)
  local x1,x2=cx+j*w*inner,cx+j*w*outer
  local t=clamp((a[k+2]+a[k+3])*.5,front and .048 or .888,front and .142 or .963)
  local y=top+length*t
  local h=clamp((a[k+3]-a[k+2])*length,1.85,front and 8 or 4)
  local step=front and h*.5 or -h*.5
  P.line(x1,y-step,x2,y+step,alloy,1.6)
  if h>=4.5 then P.line(x2,y+step,x2-j*1.6,y+step-4,detail,1.25) end
end
local function cockpit(s)
  local a,w=s.data,s.half
  local open=s.kind=='roadster' or s.kind=='barchetta'
  local gt=s.kind=='prototype'
  local roofF=top+length*clamp(a[8],.34,.56)
  local roofR=top+length*clamp(a[9],a[8]+.085,.82)
  local rim=w*(gt and .60 or .84)
  local roof=w*clamp(a[10],gt and .3 or .5,gt and .47 or .75)
  local wind=roofF-(gt and 23 or s.kind=='sedan' and 14 or 17)
  local deck=min(top+length-10,roofR+(s.kind=='hatch' and 8 or 15))
  if a[34] and a[34]>.245 then wind=top+clamp(a[34]*length,23,roofF-top-8) end
  if a[35] and a[35]>.5 then deck=top+clamp(a[35]*length,roofR-top+5,length-9) end
  plane(wind,rim,roof,roofF-wind,screen)
  plane(roofF,roof,roof*.96,roofR-roofF,open and screen or shade)
  plane(roofR,roof*.96,rim*.88,deck-roofR,screen)
  P.line(cx-roof,roofF,cx+roof,roofF,detail,1.15)
  P.line(cx-roof*.96,roofR,cx+roof*.96,roofR,detail,1.05)
  for j=-1,1,2 do
    local x=cx+j*rim
    P.line(cx,wind-2,x,wind,C.metal,1.05)
    P.line(cx,deck+2,cx+j*rim*.88,deck,detail,1)
    P.line(cx+j*roof,roofF,x,wind,detail,1.1)
    P.line(cx+j*roof*.96,roofR,cx+j*rim*.88,deck,detail,1)
    P.line(cx+j*roof,roofF,cx+j*roof*.96,roofR,detail,1)
    if not gt then
      P.line(cx+j*rim,wind+4,cx+j*rim*.96,deck-4,screen,2)
      P.line(x,wind+5,cx+j*(w+2),wind+3,alloy,1.8)
    else
      P.line(cx+j*w*.76,top+13,cx+j*w*.76,wind+3,C.metal,1.5)
      P.line(cx+j*w*.65,deck-12,cx+j*w*.77,deck+3,detail,1)
    end
    lamp(a,w,j,true);lamp(a,w,j,false)
    local endHood=wind-4
    if a[36] and a[36]>.17 then endHood=clamp(top+length*a[36],top+17,wind-1.8) end
    P.line(cx+j*s.x[3]*.66,top+15,cx+j*rim*.8,endHood,detail,1.05)
    P.line(cx+j*rim*.8,endHood,cx+j*.75,endHood-1,shade,.95)
    if s.kind=='sedan' or s.kind=='hatch' then
      P.line(cx+j*(roof+1),roofF+(roofR-roofF)*.5,cx+j*rim,roofF+(roofR-roofF)*.5,C.metal,1)
      P.line(cx+j*s.x[12]*.72,deck+2,cx+j*s.x[12]*.72,top+113,shade,1)
    elseif s.kind=='coupe' and wind>top+37 then
      P.line(cx+j*w*.48,top+22,cx+j*w*.48,wind-10,shade,2.4)
    end
    if open then P.rect(cx+j*roof*.5-3.2,roofF+5,6.4,12,C.graphite,3) end
  end
  if s.kind=='hatch' then P.line(cx-w*.46,deck+2,cx+w*.46,deck+2,detail,1.4) end
  if a[11]>.68 then
    local hw=w*max(.86,a[11])
    P.rect(cx-hw,top+length-8,hw*2,4,screen,.9)
    P.outline(cx-hw,top+length-8,hw*2,4,alloy,.9,1.2)
  end
end
local function formula(s)
  local w=s.half
  local seat=top+length*clamp(s.data[8]-.075,.38,.54)
  local classic=s.kind=='cigar'
  local spine=w*(classic and .28 or .26)
  for j=-1,1,2 do
    if not classic then
      P.line(cx+j*s.x[2]*.93,top+9,cx+j*spine,top+8,detail,1)
      P.line(cx+j*spine,top+11,cx+j*spine*.63,seat-11,detail,1.15)
      P.line(cx+j*w*.31,seat-3,cx+j*w*.68,seat+1,detail,1.35)
      P.line(cx+j*w*.64,seat+5,cx+j*w*.24,top+95,C.graphite,2)
      P.line(cx+j*s.x[14]*.96,top+length-8,cx+j*s.x[14]*.96,top+length-3,alloy,1.45)
    end
  end
  P.rect(cx-spine,seat-8,spine*2,20,screen,spine)
  P.outline(cx-spine,seat-8,spine*2,20,detail,spine,1.1)
  P.dot(cx,seat+3,3.3,C.graphite,12)
  if s.kind=='halo' then
    P.arc(cx,seat+1,spine+1.5,math.pi*.94,math.pi*2.06,C.paper,1.65,14)
    P.line(cx,seat-11,cx,seat-3,alloy,1.6)
  end
  plane(seat+15,spine*.78,1,max(5,top+101-seat-15),shade)
  if not classic then P.line(cx-s.x[14]+1,top+length-4,cx+s.x[14]-1,top+length-4,detail,1.4) end
end
function S.paint(s)
  for j=1,2 do
    local ax=s.axles[j]
    local y=ax.y
    P.line(cx-ax.inner-2,y,cx+ax.inner+2,y,C.metal,2.2)
    if s.single or s.kind=='kart' then
      for dir=-1,1,2 do
        P.line(cx+dir*ax.inner,y+1,cx+dir*3,y-7,C.metal,1.25)
        P.line(cx+dir*ax.inner,y-1,cx+dir*4,y+8,C.metal,1.25)
      end
    end
  end
  for i=1,13 do plane(s.y[i],s.x[i],s.x[i+1],s.y[i+1]-s.y[i],shell) end
  edges(s)
  if s.single then formula(s)
  elseif s.kind=='kart' then
    P.ring(cx,top+46,8,alloy,2,22)
    P.rect(cx-10,top+57,20,23,screen,6)
    P.outline(cx-10,top+57,20,23,C.glint,6,1.2)
    P.rect(cx+11,top+72,9,15,C.metal,1)
    P.line(cx-13,top+95,cx+13,top+95,alloy,2)
  else cockpit(s) end
end
local shades={P.ink(255,220,24,.33),P.ink(255,161,10,.47),P.ink(255,54,30,.56)}
local hot={C.yellow,C.amber,C.red}
-- Damage uses four independent portions of the *measured* outline. Contacts do not
-- update this layer. Live readings, including repairs, always take precedence.
function S.damage(s,damage)
  for j=1,4 do
    local d=damage[j]
    if d and d>.01 then
      local k=d>45 and 3 or d>14 and 2 or 1
      local path=s.zones[j]
      trace(path,shades[k],6.3);trace(path,hot[k],2.8)
    end
  end
end
function S.contact(s,e,age)
  local x,z=e.x,e.z
  local y=top+(1+z)*60
  local px=cx+x*s.half
  local j=abs(z)>.81 and (z<0 and 1 or 2) or x<0 and 3 or 4
  local a=s.zones[j]
  local best,bx,by=1e9,px,y
  -- Closest point on the affected part of the drawing, including a narrow nose.
  for i=1,#a-2,2 do
    local ax,ay=a[i],a[i+1]
    local dx,dy=a[i+2]-ax,a[i+3]-ay
    local f=clamp(((px-ax)*dx+(y-ay)*dy)/max(.0001,dx*dx+dy*dy),0,1)
    local qx,qy=ax+f*dx,ay+f*dy
    local ds=(px-qx)^2+(y-qy)^2
    if ds<best then best=ds;bx=qx;by=qy end
  end
  local fade=min(1,(1.15-age)*1.45)
  local c=e.kind=='track' and P.ink(255,180,45,fade) or P.ink(255,38,38,fade)
  P.clip(bx-8,by-9,16,18)
  trace(a,c,4)
  P.endClip()
  P.ring(bx,by,5+age*5,c,1.8,18);P.dot(bx,by,3.4,c,14)
end
return S

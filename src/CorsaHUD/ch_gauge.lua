-- Practice only. Everything fits under the timing card, outside the sight line.
local P=require('ch_paint')
local G=require('ch_gmeter')
local C=P.C
local floor,min,sqrt,abs=math.floor,math.min,math.sqrt,math.abs
local cx,cy,r=81,84,65
local function palette(red,green,blue)
  local a={solid=P.ink(red,green,blue)}
  for i=1,25 do a[i]=P.ink(red,green,blue,(i-.5)/25*.93) end
  return a
end
local mint,gold=palette(88,233,172),palette(255,183,88)
local veil=P.ink(5,10,15,.38)
local function point(x,y,range)
  local d=x*x+y*y
  local k=r/(d>range*range and sqrt(d) or range)
  return cx+x*k,cy-y*k
end
-- A small fixed number of age bands avoids a colour allocation or a draw
-- command per sample. Never draw through missing sensor readings.
local function trail(a,range,palette,width)
  local lastX,lastY,lastT,band
  local now=a.now
  for i=a.i-G.slots+1,a.i+1 do
    local t,x,y
    if i>a.i then
      t,x,y=now,a.x,a.y
    else
      local sample=a[i%G.slots+1]
      if sample and sample.i==i then t,x,y=sample.t,sample.x,sample.y end
    end
    if t and now-t<G.window and now>=t then
      if x and y then
        x,y=point(x,y,range)
        local ink=25-floor((now-t)*25/G.window)
        if band and (ink~=band or t-lastT>250) then P.stroke(palette[band],width);band=nil end
        if lastT and t>lastT and t-lastT<=250 and (abs(lastX-x)+abs(lastY-y)>.03) then
          if not band then P.point(lastX,lastY);band=ink end
          P.point(x,y)
        end
        lastX,lastY,lastT=x,y,t
      else
        if band then P.stroke(palette[band],width);band=nil end
        lastT=nil
      end
    end
  end
  if band then P.stroke(palette[band],width) end
end
local function vector(a,range,color,ring)
  if not a.x or not a.y then return end
  local x,y=point(a.x,a.y,range)
  P.line(cx,cy,x,y,C.shadow,ring and 5.8 or 4.1)
  P.line(cx,cy,x,y,color,ring and 4.2 or 2.3)
  if ring then
    P.ring(x,y,7.2,C.shadow,4.3,24)
    P.ring(x,y,7.2,color,2.8,24)
  else
    P.dot(x,y,5.5,C.shadow);P.dot(x,y,4.2,color)
  end
end
local function value(x,y,w,n,col)
  if not n then P.mid(x,y,w,30,'—',22,C.mid);return end
  local text=abs(n)<.005 and '0.00' or string.format('%+.2f',n)
  P.digits(x,y,w,30,text,24,col,0)
end
local function draw(o)
  local m=o.meter
  local a,b,range=m.a,m.b,m.range
  P.panel(312,168)
  P.dot(cx,cy,r,veil,64)
  for i=1,3 do P.ring(cx,cy,r*i/3,i==3 and C.edge or C.line,1.05,56) end
  P.line(cx-r-5,cy,cx+r+5,cy,C.line,1.2)
  P.line(cx,cy-r-5,cx,cy+r+5,C.line,1.2)
  P.tri(cx,cy-r-8,cx-3.5,cy-r-2,cx+3.5,cy-r-2,C.mid)
  P.text(10,4,43,20,range..' G',15,C.mid)
  P.text(10,144,37,21,'5 с',15,C.mid)
  -- A wider reference stays visible even where the two paths coincide.
  if b then trail(b,range,gold,4.1) end
  trail(a,range,mint,2.35)
  if b then vector(b,range,gold.solid,true) end
  vector(a,range,mint.solid,false)
  local w=b and 70 or 142
  P.mid(157,9,144,21,'Боковая · G',16,C.mid)
  value(158,30,w,a.x,mint.solid)
  P.mid(157,67,144,21,'Продольная · G',16,C.mid)
  value(158,88,w,a.y,mint.solid)
  P.line(160,128,298,128,C.line)
  if b then
    value(231,30,70,b.x,gold.solid)
    value(231,88,70,b.y,gold.solid)
    P.dot(166,146,4,mint.solid)
    P.text(176,134,26,23,'Я',16,C.paper)
    P.ring(207,146,4.3,gold.solid,2.2)
    P.text(218,134,85,23,b.measured and 'Призрак' or '≈ Призрак',16,C.paper)
  else
    P.mid(158,134,142,23,'G-METER',15,C.paper)
  end
end
return {draw=draw}

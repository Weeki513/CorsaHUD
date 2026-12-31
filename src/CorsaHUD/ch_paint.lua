-- Immediate-mode drawing with a small pool of vectors. CSP copies a point as it is submitted.
local P={}
local ox,oy,k,textK=0,0,1,1
local v1,v2,v3,v4=vec2(0,0),vec2(0,0),vec2(0,0),vec2(0,0)
local function pt(v,x,y)
  v.x=ox+x*k;v.y=oy+y*k
  return v
end
function P.use(rect)
  ox,oy,k,textK=rect.x,rect.y,rect.k,rect.textK or 1
end
function P.localSpace(x,y,scale)
  ox,oy=ox+x*k,oy+y*k
  k=k*scale
end
P.readout=25.5
function P.offsetY(n) oy=oy+n*k end
function P.scale() return k end
local function ink(r,g,b,a) return rgbm(r/255,g/255,b/255,a or 1) end
P.ink=ink
local C={
  paper=ink(249,249,249),white=ink(255,255,255),ink=ink(10,10,10),
  mid=ink(205,205,205),label=ink(180,180,180),quiet=ink(145,145,145),
  panel=ink(6,6,6,.78),shadow=ink(0,0,0,.8),dark=ink(0,0,0,.7),
  cell=ink(240,240,240,.092),line=ink(235,235,235,.32),rail=ink(140,140,140,.48),
  idle=ink(145,145,145,.25),dash=ink(8,8,8,.81),
  green=ink(92,244,33),lime=ink(183,248,76),red=ink(255,66,46),
  lapRed=ink(255,135,127),lapBest=ink(133,255,95),
  redDeep=ink(211,29,20,.96),amber=ink(255,175,18),yellow=ink(255,224,29),
  blue=ink(80,176,255),blueDark=ink(25,88,170),frost=ink(138,205,255),
  cool=ink(60,160,253),good=ink(142,142,142),warm=ink(244,162,8),hot=ink(255,64,33),
  chartGreen=ink(93,238,66),chartRed=ink(255,73,62),
  trace=ink(251,251,251,.96),screen=ink(15,15,15,.97),
  ghost=ink(5,5,5,.45),glass=ink(18,18,18),metal=ink(172,172,172),
  graphite=ink(73,73,73),glint=ink(241,241,241,.65),edge=ink(224,224,224,.56),
  selected=ink(251,251,251,.28),mapShadow=ink(0,0,0,.86)
}
P.C=C
P.font='content/fonts/seguisb.ttf'
function P.rect(x,y,w,h,color,r)
  if w<=0 or h<=0 then return end
  ui.drawRectFilled(pt(v1,x,y),pt(v2,x+w,y+h),color,(r or 0)*k)
end
function P.outline(x,y,w,h,color,r,lw)
  ui.drawRect(pt(v1,x,y),pt(v2,x+w,y+h),color,(r or 0)*k,nil,(lw or 1)*k)
end
function P.line(x1,y1,x2,y2,color,width)
  ui.drawLine(pt(v1,x1,y1),pt(v2,x2,y2),color,(width or 1)*k)
end
-- Remaining visible time. Use the same clock as expiry, not wall time.
-- Persistent warnings and ongoing work deliberately have no countdown.
function P.countdown(x,bottom,w,inset,now,deadline,life,color)
  if not deadline or not now or not life or life<=0 or now>=deadline then return end
  local remaining=math.min(1,(deadline-now)/life)
  local left=x+inset
  P.line(left,bottom-1.25,left+(w-2*inset)*remaining,bottom-1.25,color,1.8)
end
function P.dot(x,y,r,color,n)
  ui.drawCircleFilled(pt(v1,x,y),r*k,color,n or 14)
end
function P.ring(x,y,r,color,lw,n)
  ui.drawCircle(pt(v1,x,y),r*k,color,n or 36,(lw or 1)*k)
end
function P.tri(ax,ay,bx,by,cx,cy,color)
  ui.drawTriangleFilled(pt(v1,ax,ay),pt(v2,bx,by),pt(v3,cx,cy),color)
end
function P.quad(ax,ay,bx,by,cx,cy,dx,dy,color)
  ui.drawQuadFilled(pt(v1,ax,ay),pt(v2,bx,by),pt(v3,cx,cy),pt(v4,dx,dy),color)
end
function P.point(x,y) ui.pathLineTo(pt(v1,x,y)) end
function P.fixedPath(points,indices,x,z,dx,dy,c,d)
  if points.ox~=ox or points.oy~=oy or points.k~=k or points.dx~=dx or points.dy~=dy or points.c~=c or points.d~=d then
    points.dx=dx;points.dy=dy;points.c=c;points.d=d
    points.ox=ox;points.oy=oy;points.k=k
    for j=1,#indices do
      local i=indices[j]
      local p=points[j] or vec2(0,0)
      points[j]=pt(p,dx+x[i]*c-z[i]*d,dy+x[i]*d+z[i]*c)
    end
  end
  local push=ui.pathLineTo
  for j=1,#indices do push(points[j]) end
end
function P.stroke(color,width,close) ui.pathStroke(color,close==true,width*k) end
function P.arc(x,y,r,a,b,color,width,n)
  ui.pathArcTo(pt(v1,x,y),r*k,a,b,n or 12);ui.pathStroke(color,false,width*k)
end
function P.clip(x,y,w,h)
  ui.pushClipRect(pt(v1,x,y),pt(v2,x+w,y+h),true)
end
function P.endClip() ui.popClipRect() end
function P.endMask(x,y,w,h)
  ui.endTextureShade(pt(v1,x,y),pt(v2,x+w,y+h))
end
function P.image(src,x,y,w,h,color)
  ui.drawImage(src,pt(v1,x,y),pt(v2,x+w,y+h),color or C.white)
end
-- Advance widths in ems, measured from the installed semibold face. Bound the cache:
-- even dynamically supplied names, fuel and timing strings cannot grow it indefinitely.
local advance={0.275,0.304,0.438,0.591,0.555,0.84,0.715,0.258,0.332,0.332,0.434,0.694,0.241,0.402,0.241,0.414,
 0.555,0.402,0.555,0.555,0.576,0.555,0.558,0.536,0.555,0.558,0.241,0.241,0.694,0.694,0.694,0.444,
 0.955,0.671,0.604,0.621,0.717,0.518,0.502,0.697,0.735,0.292,0.396,0.611,0.489,0.924,0.767,0.756,
 0.584,0.756,0.623,0.544,0.552,0.703,0.642,0.966,0.619,0.577,0.587,0.332,0.405,0.332,0.694,0.415,
 0.289,0.522,0.603,0.47,0.603,0.531,0.345,0.603,0.582,0.261,0.261,0.525,0.261,0.886,0.583,0.597,
 0.603,0.603,0.37,0.431,0.361,0.583,0.507,0.756,0.501,0.508,0.464,0.332,0.278,0.332,0.694}
local widths={};local count=0
local function ems(str)
  local val=widths[str]
  if val then return val end
  val=.035
  for i=1,#str do
    local code=str:byte(i)
    if code<128 then val=val+(advance[code-31] or .62)
    elseif code>=192 then val=val+(code==194 and .47 or code>=224 and 1 or .84) end
  end
  if count<720 then widths[str]=val;count=count+1 end
  return val
end
local soft=P.ink(0,0,0,.55)
function P.shade(x,y,w,h)
  P.image('radar-fade.png',x,y,w,h,soft)
end
function P.tile(path,ax,ay,bx,by,cx,cy,dx,dy,col)
  ui.drawImageQuad(path,pt(v1,ax,ay),pt(v2,bx,by),pt(v3,cx,cy),pt(v4,dx,dy),col)
end
function P.text(x,y,w,h,str,size,color,align)
  if str==nil or w<=0 or h<=0 then return end
  local fit=math.min(size*textK,w/ems(str),h*1.07)
  ui.dwriteDrawTextClipped(str,fit*k,pt(v1,x,y),pt(v2,x+w,y+h),align or -1,0,false,color or C.paper)
end
-- Screen-space runs reuse their vectors. Submit all numeric text together so the AC atlas
-- is bound only once per overlay, even when the race table and all four tyres are changing.
local numbers={}
local used=0
local haveDigits=ui.acText and ui.pushACFont and ui.popACFont and ui.setCursor
local previousAlpha
function P.begin(alpha)
  if alpha~=previousAlpha then
    previousAlpha=alpha
    local a=(alpha or 78)*.01
    C.panel=ink(6,6,6,a)
    C.edge=ink(237,237,237,.65*a)
    C.dash=ink(7,7,7,a)
    C.ghost=ink(4,4,4,a*.53)
    C.cell=ink(250,250,250,.119*a)
    C.selected=ink(255,255,255,.21+.09*a)
  end
  used=0
end
local function submit()
  for i=1,used do
    local e=numbers[i]
    ui.setCursor(e.pos)
    ui.acText(e.txt,e.size,0,e.col,0,true)
  end
end
function P.finish()
  if used==0 then return end
  ui.pushACFont('CHDigits')
  local ok,why=pcall(submit)
  ui.popACFont()
  if not ok then haveDigits=nil;ac.log('CorsaHUD / numbers fallback / '..tostring(why)) end
end
local function run(x,y,pitch,size,str,col)
  used=used+1
  local e=numbers[used]
  if not e then e={pos=vec2(0,0),size=vec2(0,0)};numbers[used]=e end
  pt(e.pos,x,y-size*0.535)
  e.size.x=pitch*k;e.size.y=size*1.07*k
  e.txt=str;e.col=col or C.paper
end
function P.pitch(size,h)
  size=math.min(size*textK,h*1.055)
  return size*(size>=44 and .70 or size>=25 and .63 or .603)
end
function P.digits(x,y,w,h,str,size,col,align)
  if not haveDigits or not str or str=='—' then
    if str and str:find('@',1,true) then str=str:gsub('@','°') end
    P.text(x,y,w,h,str,size,col,align)
    return
  end
  local n=#str
  if n==0 then return end
  size=math.min(size*textK,h*1.055)
  -- Digits have a fixed advance. The two separators in a clock each need
  -- only half a space. Dot centres move with the same advance as the digits.
  local dot=n>1 and str:find('.',1,true)
  local colon=n>1 and str:find(':',1,true)
  local units=n-(dot and .51 or 0)-(colon and .50 or 0)
  local pitch=math.min(w/units,size*(size>=44 and .70 or size>=25 and .63 or .603))
  if align==0 then x=x+(w-units*pitch)*.5 elseif align==1 then x=x+w-units*pitch end
  local center=y+h*.5
  if not dot and not colon then run(x,center,pitch,size,str,col);return end
  local start=1
  if colon then
    run(x,center,pitch,size,str:sub(start,colon-1),col)
    x=x+pitch*(colon-start)
    P.dot(x+pitch*.25,center-size*.177,pitch*.109,col or C.paper,9)
    P.dot(x+pitch*.25,center+size*.224,pitch*.109,col or C.paper,9)
    x=x+pitch*.5;start=colon+1
  end
  if dot then
    run(x,center,pitch,size,str:sub(start,dot-1),col)
    x=x+pitch*(dot-start)
    P.dot(x+pitch*.245,center+size*.297,pitch*.111,col or C.paper,9)
    x=x+pitch*.49;start=dot+1
  end
  run(x,center,pitch,size,str:sub(start),col)
end
function P.mid(x,y,w,h,str,size,color) P.text(x,y,w,h,str,size,color,0) end
function P.right(x,y,w,h,str,size,color) P.text(x,y,w,h,str,size,color,1) end
function P.panel(w,h)
  local r=math.min(15,h*.3)
  P.rect(0,0,w,h,C.panel,r)
  P.outline(.6,.6,w-1.2,h-1.2,C.edge,r,1.2)
end
function P.band(x,y,w,h,q,color,back)
  P.rect(x,y,w,h,back or C.rail,h*0.35)
  if q and q>0 then P.rect(x,y,math.min(w,w*q),h,color,h*0.35) end
end
local small={}
for i=-90,520 do small[i]=tostring(i) end
function P.int(n)
  if n==nil then return '—' end
  n=math.floor(n+0.5)
  return small[n] or tostring(n)
end
function P.fmt(v,fmt) return v and string.format(fmt,v) or '—' end
return P

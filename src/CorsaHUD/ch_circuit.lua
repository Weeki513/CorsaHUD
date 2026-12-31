-- Distance gates in metres from the timing line. Track-provided turn names
-- take precedence. For tracks without sections, group bends of the AI spline.
local U=require('ch_utils')
local C={}
local floor,min,max,abs=math.floor,math.min,math.max,math.abs
local labels={
  ['Prima Variante']='Первая шикана',['Curva Biassono']='Курва Гранде',['Variante della Roggia']='Роджа',
  ['Prima Curva di Lesmo']='Лесмо 1',['Seconda Curva di Lesmo']='Лесмо 2',['Curva del Serraglio']='Серральо',
  ['Variante Ascari']='Аскари',['Curva Parabolica']='Параболика',
  ['La Source']='Ла-Сурс',['Eau Rouge']='О Руж',Raidillon='Радийон',['Les Combes']='Ле-Комб',
  Bruxelles='Брюссель',['Double Gauche']='Пуон',Fagnes='Фань',Campus='Кампус',
  ['Courbe Paul Frere']='Поль Фрер',Blanchimont='Бланшимон'}
local function read()
  local ini=ac.INIConfig.trackData('sections.ini')
  local result={}
  if not ini then return result end
  for i=0,159 do
    local k='SECTION_'..i
    local a,b=ini:get(k,'IN',-1),ini:get(k,'OUT',-1)
    if a and b and a>=0 and b<=1 and b>a then
      result[#result+1]={a,b,ini:get(k,'TEXT','')}
    elseif i>4 and #result==0 or i>#result+10 then break end
  end
  return result
end
local function tangent(m,i,d)
  local j,k=(i-d-1)%m.n+1,(i+d-1)%m.n+1
  return m.x[k]-m.x[j],m.z[k]-m.z[j]
end
-- Signed distance from the AI line. Positive values are left, as for AC.
function C.line(m,d,x,z)
  if not (x and z and m.x and m.n) then return end
  local i=floor(((d/m.length+(m.start or 0))%1)*m.n+.5)%m.n+1
  local dx,dz=tangent(m,i,1)
  local len=math.sqrt(dx*dx+dz*dz)
  if len<.05 then return end
  local value=((x-m.x[i])*dz-(z-m.z[i])*dx)/len
  if abs(value)<40 then return value end
end
local function bends(m)
  local step=m.length/m.n
  local d=max(1,floor(min(14,m.length*.009)/step+.5))
  local turn={}
  for i=1,m.n do
    local a,b=tangent(m,(i-d-1)%m.n+1,d)
    local x,z=tangent(m,(i+d-1)%m.n+1,d)
    local s=math.atan2(b*x-a*z,a*x+b*z)
    if not m.closed and (i<=d*2 or i>m.n-d*2) then s=0 end
    turn[i]=s/(2*d)
  end
  return turn
end
local function automatic(m,b)
  local group,result=nil,{}
  local step=m.length/m.n
  local gap=min(65,max(16,.011*m.length))
  local radius=min(320,max(60,.058*m.length))
  local function add()
    if group and group.angle>.34 then
      result[#result+1]={max(0,group.first-10)/m.length,min(m.length,group.last+gap*.7)/m.length,''}
    end
  end
  for i=1,m.n do
    local j=(i-1+floor((m.start or 0)*m.n+.5))%m.n+1
    local angle=abs(b[j])
    local d=(i-1)*step
    if angle>step/radius then
      if not group or d-group.last>gap then add();group={first=d,angle=0} end
      group.last=d;group.angle=group.angle+angle
    end
  end
  add()
  return result
end
-- A chicane's hardest bend is often its second one. Integrate successive
-- arcs instead of using that single sample as the turn-in instruction.
local function describe(m,q,turn)
  if not turn then return end
  local step=m.length/m.n
  local offset=floor((m.start or 0)*m.n+.5)
  local arcs,arc={},nil
  for i=floor(q.first/step),floor(q.last/step) do
    local s=turn[(i+offset)%m.n+1]
    if abs(s)>.0007*step then
      local sign=s>0 and 1 or -1
      if not arc or sign~=arc.sign or i-arc.last>max(4,60/step) then
        arc={sign=sign,angle=0,peak=0};arcs[#arcs+1]=arc
      end
      arc.last=i;arc.angle=arc.angle+abs(s)
      if arc.peak<abs(s) then arc.peak=abs(s);arc.at=i*step end
    end
  end
  local bends={}
  for _,a in ipairs(arcs) do if a.angle>=.30 then bends[#bends+1]=a end end
  if #bends==0 then
    for _,a in ipairs(arcs) do if a.angle>=.135 then bends[1]=a;break end end
  end
  if #bends==0 then return end
  local a,b=bends[1],bends[2]
  q.aim=U.clamp(a.at,q.first,q.last)
  local left=a.sign==1
  q.way=left and 'Левый' or 'Правый'
  if b and a.sign~=b.sign then
    q.way=left and 'Левый → правый' or 'Правый → левый'
    if bends[3] and bends[3].sign==a.sign then q.way=q.way..(left and ' → левый' or ' → правый') end
  elseif b then q.way=left and 'Два левых' or 'Два правых'
  elseif a.angle>2.38 and q.last-q.first<270 then q.way=left and 'Шпилька влево' or 'Шпилька вправо'
  end
end
function C.build(m,sections)
  if not m.length or m.length<180 or not m.hasLine then return {} end
  local turn=m.x and m.n and bends(m)
  if not sections then
    local ok,data=pcall(read)
    sections=ok and data or {}
  end
  local list={}
  local function insert(items,generated)
    for _,row in ipairs(items) do
      local start=generated and 0 or m.start or 0
      local a,b=(row[1]-start)*m.length,(row[2]-start)*m.length
      local text=U.clean(row[3] or '')
      local lower=text:lower()
      local straight=lower:find('rettifilo',1,true) or lower:find('straight',1,true) or lower:find('pit lane',1,true)
      if not straight and a>=0 and b-a>12 and b<=m.length and #list<64 then
        local strongest,total,direction=0,0,0
        if turn then
          for i=floor(a*m.n/m.length),floor(b*m.n/m.length) do
            local value=turn[(i+floor((m.start or 0)*m.n+.5))%m.n+1]
            total=total+abs(value)
            if abs(value)>strongest then strongest=abs(value);direction=value>0 and 1 or -1 end
          end
        end
        if (not turn and labels[text]) or generated or total>.22 or labels[text] then
          list[#list+1]={first=a,last=b,sign=direction,name=labels[text] or text}
        end
      end
    end
  end
  insert(sections,false)
  if turn and #list<64 then
    local fills={}
    -- Some tracks provide names for only part of the lap. Keep their
    -- original timed gates intact and only fill genuinely unmarked gaps.
    local gap=min(72,m.length*.018)+2
    for _,r in ipairs(automatic(m,turn)) do
      local a,b=r[1]*m.length,r[2]*m.length
      local clear=true
      for _,known in ipairs(list) do
        if b+gap>known.first and a-gap<known.last then clear=false;break end
      end
      if clear then fills[#fills+1]=r end
    end
    insert(fills,true)
  end
  table.sort(list,function(a,b)return a.first<b.first end)
  local result={}
  for _,q in ipairs(list) do
    local prev=result[#result]
    -- Avoid attributing the same loss twice in tightly linked complexes.
    local left=prev and prev.last or 0
    q.first=max(left,q.first)
    q.start=max(left,q.first-min(240,m.length*.046))
    q.gate=max(q.start,q.first-min(72,m.length*.018))
    q.entry=q.first+min(88,(q.last-q.first)*.34)
    q.exit=q.first+(q.last-q.first)*.67
    if q.last-q.first>=15 and q.last<m.length-2 then
      q.index=#result+1
      q.key=string.format('T%d-%d',floor(q.first+.5),floor(q.last+.5))
      q.name=q.name~='' and U.short(q.name,18) or 'Т'..q.index
      describe(m,q,turn)
      result[q.index]=q
    end
  end
  return result
end
return C

-- Top-left timing. The header never moves when the field gets smaller.
local P=require('ch_paint')
local U=require('ch_utils')
local C=P.C
local A={}
local min,max,abs=math.min,math.max,math.abs
-- Index both pedal traces in one pass per new sample, not twice on every
-- game frame. Keep a separate left edge, even on a long straight.
local function traces(l,t)
  local n=l.histN
  if n<2 then return end
  local h=l.history
  local last=l.histIndex
  local first=(last-n)%160+1
  while n>0 and t-h[1][first]>5 do first=first%160+1;n=n-1 end
  if n<2 then return end
  local a=l.plot
  if not a then a={{},{}};l.plot=a end
  if a.first~=first or a.last~=last or a.stamp~=h[1][last] then
    local gas,brake=a[1],a[2]
    local ng,nb=1,1
    gas[1]=first;brake[1]=first
    for j=1,n-2 do
      local i=(first+j-1)%160+1
      if not l.gasSkip[i] then ng=ng+1;gas[ng]=i end
      if not l.brakeSkip[i] then nb=nb+1;brake[nb]=i end
    end
    gas[ng+1]=last;brake[nb+1]=last
    gas.n=ng+1;brake.n=nb+1
    a.first=first;a.last=last;a.stamp=h[1][last]
  end
  for i=1,2 do
    local line=a[i]
    for j=1,line.n do
      local p=line[j]
      P.point(223-42*(t-h[1][p]),172-h[i+1][p]*50)
    end
    P.stroke(i==1 and C.chartGreen or C.chartRed,2.55)
  end
end
local function steer(v)
  if not v.steer then return end
  local a=-math.rad(v.steer)
  local sx,sy=math.sin(a),-math.cos(a)
  local x,y=267,147
  local col=abs(v.steer)>=(v.steerLock or 1e6)*.97 and C.amber or C.paper
  P.ring(x,y,27,col,4.5,42)
  for j=-1,1,2 do
    P.line(x+sy*25*j,y-sx*25*j,x-sx*4,y-sy*4,col,4.4)
  end
  P.line(x,y,x-sx*26,y-sy*26,col,5)
  P.dot(x,y,8,col);P.dot(x,y,4,C.ink)
  P.line(x+sx*23,y+sy*23,x+sx*31,y+sy*31,C.amber,4.5)
end
-- Thin dark key shadow keeps the bright time readable against sky and kerbs.
local function lapTime(x,y,w,h,ms,size,color,align)
  local text=U.time(ms)
  if ms and (color==C.lapRed or color==C.lapBest) then
    P.digits(x+.95,y+1.3,w,h,text,size,C.shadow,align)
  end
  P.digits(x,y,w,h,text,size,color,align)
end
function A.practice(o)
  local v,l=o.vehicle,o.laps
  local chart=o.settings.graph
  local base=chart and 186 or 110
  local coach,guide
  if o.settings.trainingStatus~=false and o.profile.type==1 and not o.profile.preset.standings and not o.online then
    local t,g=o.trainer,o.guide
    if t and t.mode~=1 then coach=t.note and o.t<t.noteUntil and t.note or t.badge end
    guide=g and g.badge
    if o.failed and o.failed.trainer then coach='Тренер · ошибка' end
    if o.failed and o.failed.guide then guide='Призрак · ошибка' end
  end
  P.panel(312,base+((coach or guide) and 26 or 0))
  if coach or guide then
    P.rect(10,base,292,1,C.line)
    if coach then P.text(12,base+1,guide and 139 or 288,22,coach,15,C.paper) end
    if guide then P.right(coach and 154 or 12,base+1,coach and 146 or 288,22,guide,15,o.guide and o.guide.other and C.frost or C.paper) end
  end
  if l.hasLine then
    if o.profile.preset.standings and l.total and not o.timed then
      P.text(13,3,140,23,'LAP  '..P.int(l.lap and min(l.lap,l.total))..' / '..P.int(l.total),17,C.mid)
    else
      P.text(13,3,58,23,l.lap and 'LAP '..P.int(l.lap) or 'LAP',17,C.mid)
      if o.rec.active then P.dot(77,15,3.5,C.green) end
      if l.sessionLabel then P.digits(87,3,65,23,l.sessionLabel,18,C.paper,1) end
    end
    lapTime(10,23,144,42,l.ms,30,l.cut and o.started and not v.ai and C.lapRed or C.white)
    local pb=l.personal and l.personal.ms
    if l.best and (not pb or l.best<pb) then pb=l.best end
    P.text(164,2,38,21,'PR',13,C.label)
    P.text(164,23,38,21,'BEST',13,C.label)
    P.text(164,44,38,21,'LAST',13,C.label)
    lapTime(203,0,98,24,pb,17,pb and C.lapBest or C.mid,1)
    lapTime(203,21,98,24,l.best,17,l.best and C.white or C.mid,1)
    lapTime(203,42,98,24,l.previous,17,l.previousInvalid and C.lapRed or C.mid,1)
    P.rect(10,67,292,1,C.line)
    local count=min(4,l.sectors)
    if count>0 then
      local first=max(1,min(l.sector or 0,l.sectors-count+1))
      local width=296/count
      for i=1,count do
        local j=first+i-1
        local e=l.splits[j]
        local x=8+(i-1)*width
        if i>1 then P.rect(x,76,1,23,C.line) end
        local value=e and e.ms
        local txt=value and string.format('%.3f',value/1000) or '—'
        local active=j==(l.sector or 0)+1
        P.text(x+5,72,21,31,'S'..P.int(j),14,active and C.white or C.label)
        P.digits(x+27,71,width-33,32,txt,count>3 and 13 or 17,
          e and e.current and (not l.cut and e.best and value<=e.best and C.green or C.white) or C.mid,1)
      end
    else P.text(13,72,287,29,'SECTORS   —',15,C.label) end
  else
    local drift=o.profile.profile=='Drift'
    P.text(14,6,210,23,drift and 'DRIFT' or 'SESSION',16,C.label)
    P.digits(12,25,141,42,l.sessionLabel or U.time(o.t*1000,false),34,C.paper)
    if o.rec.active then P.dot(105,17,3.5,C.green) end
    if drift and v.driftLive then
      P.right(154,8,144,20,'RUN',14,C.label)
      P.right(151,27,147,40,P.int(v.driftLive)..' PT',25,C.paper)
    end
    P.text(15,70,282,30,o.track.name,18,C.mid)
  end
  if chart then
    P.rect(10,107,292,1,C.line)
    P.rect(13,122,210,1,C.cell);P.rect(13,147,210,1,C.cell);P.rect(13,172,210,1,C.line)
    traces(l,o.t)
    steer(v)
  end
end
local tyreColors={S=C.red,SS=C.red,US=C.red,M=C.yellow,H=C.paper,I=C.green,W=C.blue}
local badge={SOFT='S',MEDIU='M',HARD='H',WET='W',INTER='I'}
local function header(o,g,v,l)
  local pos=v.place or (g.rows[g.rank] and g.rows[g.rank].place)
  P.text(14,1,48,35,'P'..P.int(pos),23.5,C.white)
  P.text(pos and pos>9 and 62 or 52,1,54,35,'/ '..P.int(g.count),22,C.label)
  P.rect(126,9,1.2,20,C.glint)
  if o.settings.raceTiming~=false and l.hasLine then
    P.right(131,2,151,34,'До предыдущего',17,C.mid)
  elseif o.timed and l.timeLeft then
    P.right(136,2,143,34,U.time(l.timeLeft,false),23,C.white)
  else
    local lap=l.total and l.lap and min(l.lap,l.total) or l.lap
    local s=P.int(lap)..(l.total and ' / '..P.int(l.total) or '')
    P.right(135,2,46,34,'LAP',20,C.label)
    P.text(187,1,93,35,s,22.5,C.white)
  end
  P.rect(9,37,276,1,C.line)
end
function A.standings(o)
  local g,l,v=o.grid,o.laps,o.vehicle
  local n=min(g.visible,o.settings.sevenRows and 7 or 6)
  if n<1 then return end
  local first=max(1,min(g.first,g.rowCount-n+1))
  if g.rank>=first+n or first+n-1<g.rowCount and g.rank>g.rowCount-3 then
    first=min(g.rowCount-n+1,max(1,g.rank-3))
  end
  if n<g.visible and g.rank>=g.rowCount-2 then first=g.rowCount-n+1 end
  P.panel(312,44+30*n)
  P.localSpace(9,0,1)
  header(o,g,v,l)
  for j=1,n do
    local r=g.rows[first+j-1]
    if r then
      local y=40+(j-1)*30
      local me=r.id==0
      if me then P.rect(6,y+.5,282,29,C.selected,8) end
      P.digits(9,y,36,29,P.int(r.place),21.4,C.white,0)
      P.text(59,y,58,29,me and 'YOU' or r.displayCode or r.code or r.name or '—',22,C.paper)
      if r.delta and r.delta~=0 then
        local sign=r.delta>0 and 1 or -1
        local color=sign>0 and C.green or C.red
        P.tri(122,y+15-4*sign,118,y+15+3*sign,126,y+15+3*sign,color)
        P.digits(128,y,20,29,P.int(abs(r.delta)),14,color)
      end
      if r.gapIsTime then P.digits(147,y,86,29,r.gap,21.5,C.paper,1)
      else P.mid(148,y,89,29,r.gap=='LEAD' and '–' or r.gap or '–',20,r.lane and C.amber or C.paper) end
      if r.validPits and r.pits>0 then
        P.mid(235,y,23,29,'P'..P.int(r.pits),13.5,C.mid)
      elseif not r.validPits then P.mid(235,y,23,29,'·',15,C.label) end
      if r.tyre then
        local code=badge[r.tyre:upper()] or r.tyre:upper()
        local color=tyreColors[code] or C.mid
        P.ring(272.5,y+14.5,12.25,color,2,28)
        P.mid(262,y+2.5,21,24,code,16,color)
      else P.mid(258,y,27,29,'–',17,C.label) end
    end
  end
end
function A.race(o)
  if o.settings.raceTiming~=false then
    A.practice(o)
    P.offsetY(o.settings.graph and 193 or 117)
  end
  A.standings(o)
end
return A

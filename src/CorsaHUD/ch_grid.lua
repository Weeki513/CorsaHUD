-- Persistent identities use CSP indices. The sorted race order is a separate view.
local U=require('ch_utils')
local num,abs,floor,min,max,sqrt=U.num,math.abs,math.floor,math.min,math.max,math.sqrt
local Clearance=require('ch_clearance')
local G={}
local function resetGates(r)
  r.previous=nil;r.absolute=nil;r.gate=nil;r.gates={};r.times={}
end
local function row(i)
  local r={id=i,pits=0,validPits=true,seen=false,near=false}
  resetGates(r)
  return r
end
function G.new(track)
  return {track=track,cars={},rows={},near={},queue={},directions={},staged={},cycle=0,candidates={},nextCar=0,count=0,visible=0,nearN=0,rank=0,
    nextTable=0,nextRadar=0,changed=true,
    divisions=U.clamp(floor((track.length or 3000)/55),32,160),lastActive=-1}
end
function G.clear(g)
  for _,r in pairs(g.cars) do
    r.near=false;r.x=nil;r.lane=nil;r.visit=nil;r.jumped=true;r.footprint=nil
    resetGates(r)
  end
  g.radarView=nil;g.footprint=nil;g.lastNearest=nil;g.queue={}
  g.candidates={};g.nearN=0;g.nextTable=0;g.nextRadar=0;g.changed=true
end
function G.jump(g,i)
  local r=g.cars[i]
  g.candidates[i]=nil;g.nextRadar=0
  if r then r.visit=nil;r.lane=nil;r.jumped=true;r.near=false;resetGates(r) end
end
-- A completed low-speed visit is a pit stop estimate, not proof of tyre service.
function G.pits(r,c,t,race,finished)
  local lane=c.isInPitlane==true
  local box=c.isInPit==true
  local reset=r.reset~=nil and c.resetCounter~=r.reset
  local warped=reset or r.jumped or (r.lastPos and c.splinePosition and abs(c.splinePosition-r.lastPos)>0.15 and abs(c.splinePosition-r.lastPos)<0.85)
  if not race or finished or c.isRaceFinished or warped then
    r.visit=nil
  elseif lane and r.lane==false and not box then
    r.visit={entered=t}
  elseif r.visit then
    local q=r.visit
    if lane then
      if box and num(c.speedKmh,0,1.9999) then
        q.since=q.since or t
        if t-q.since>=0.30 then q.stop=true end
      else
        q.since=nil
        if q.stop and not box then q.departed=true end
      end
    else
      if q.departed and t-q.entered>1 and r.lane then r.pits=r.pits+1 end
      r.visit=nil
    end
  end
  r.lastPos=c.splinePosition;r.lane=lane;r.box=box;r.reset=c.resetCounter
  if warped then resetGates(r) end
  r.jumped=false
end
local function crossing(r,c,g,t)
  local p,n=c.splinePosition,r.laps
  if r.lane or r.box or not n or not num(p,0,1) or not c.lapTimeMs or c.lapTimeMs<=0 then
    if r.absolute then resetGates(r) end
    return
  end
  p=(p-g.track.start)%1
  if p>0.93 and c.lapTimeMs<1000 then p=0 end
  local amount=n+p
  local before=r.previous
  local dt=before and t-r.prevTime
  if before and (amount<before-0.002 or amount>before+0.045 or dt<=0 or dt>0.45) then
    resetGates(r);before=nil
  end
  if before and amount>before then
    local divisions=g.divisions
    local last=floor(before*divisions)
    local current=floor(amount*divisions)
    for i=last+1,current do
      local q=i%192
      r.times[q]=r.prevTime+(i/divisions-before)/(amount-before)*dt
      r.gates[q]=i;r.gate=i
    end
  end
  r.previous=amount;r.prevTime=t;r.absolute=amount
end
function G.interval(a,b)
  if not a or not b or b.lane or a.lane or not a.absolute or not b.absolute then return nil end
  if a.absolute-b.absolute>=1 then return '+'..floor(a.absolute-b.absolute)..'L' end
  if not b.gate or not a.gate then return nil end
  local gate=min(b.gate,a.gate)
  local ix=gate%192
  if a.gates[ix]==gate and b.gates[ix]==gate then
    local secs=b.times[ix]-a.times[ix]
    if secs>=0 and secs<600 then return string.format('+%.3f',secs) end
  end
end
local function earlier(a,b)
  local p,q=a.place or 1e6,b.place or 1e6
  if p==q then return a.id<b.id end
  return p<q
end
local function names(r,c,ready)
  local n=ac.getDriverName(r.id)
  if n and n~='' then
    if n==r.rawName then return end
    r.rawName=n
    local name=U.clean(n)
    local change=r.full and name~=r.full
    if change then
      r.start=nil;r.pits=0;r.validPits=not ready;r.visit=nil;r.jumped=true
      resetGates(r)
    end
    r.full=name
    local tag=name:match('([^%s]+)$') or name
    tag=tag:gsub('[%p]','')
    if tag=='' then tag=name end
    local prefix=U.short(tag,3)
    if tag:match('^%d+$') then prefix=tag:sub(-3) end
    r.code=prefix:upper()
    r.displayCode=nil;r.uniqueCode=nil
    local first,last=name:match('^(%S+)%s+(.+)$')
    local short=first and U.short(first,1)..'. '..last or name
    -- Prefer a complete surname over a clipped initial plus surname.
    if last and U.short(short,13)~=short then short=last end
    if U.short(short,13)~=short then short=U.short(short,11)..'…' end
    r.name=short
    r.fontSize=U.short(short,10)~=short and 12.2 or 14
  else r.name='—';r.rawName=nil;r.code=nil;r.displayCode=nil;r.uniqueCode=nil end
end
local function dot(x,y,z,v) return x*v.x+y*v.y+z*v.z end
-- A centre distance may reject an off-screen car but cannot select the
-- closest opponent. A tie (for example two contacts) uses a stable order.
local function closer(a,b)
  if a.orderGap~=b.orderGap then return a.orderGap<b.orderGap end
  if a.ds~=b.ds then return a.ds<b.ds end
  return a.id<b.id
end
local function stage(r,c,me,distance,g)
  local x,y,z=r.x-me.position.x,r.y-me.position.y,r.z-me.position.z
  local ds=x*x+y*y+z*z
  local reach=r.near and g.keepRange or distance
  if ds>reach*reach or abs(dot(x,y,z,me.up))>2.8 or c.isInPit then
    r.near=false;return
  end
  r.dx=x;r.dz=z   -- World-space offsets sampled at the same instant as the player.
  r.lx=-dot(x,y,z,me.side)
  r.lz=-dot(x,y,z,me.look)
  r.lookX,r.lookZ=c.look.x,c.look.z
  r.fx=-dot(c.look.x,c.look.y,c.look.z,me.side)
  r.fz=-dot(c.look.x,c.look.y,c.look.z,me.look)
  r.ds=ds;r.near=true;r.dy=y
  local j=g.totalNear+1
  g.totalNear=j
  if r==g.lastNearest and j>1 then g.queue[j]=g.queue[1];j=1 end
  g.queue[j]=r
end
local function radar(r,me,g,t,own)
  local c=r.car
  local sector=abs(r.lx)>abs(r.lz) and (r.lx<0 and 1 or 2) or (r.lz<0 and 3 or 4)
  local prior=g.directions[sector]
  local other=Clearance.prepare(r,c,r.id,t)
  -- All markers fit when there are at most eight. Only the nearest needs
  -- a number. Keep every sub-metre gap exact, and never prune ties. For a
  -- larger pack retain the original top-eight and directional guarantees.
  local cap
  if g.totalNear<=8 then
    local leader=g.nearN>0 and g.near[1]
    if leader and leader.clearance then cap=max(1,leader.clearance)+.000001 end
  elseif g.nearN==8 and prior then cap=max(prior.orderGap,g.near[8].orderGap)+.000001 end
  r.clearance,r.beyond=Clearance.distance(own,other,r.lx,r.lz,r.fx,r.fz,cap)
  r.orderGap=r.clearance or math.huge
  if not prior or closer(r,prior) then g.directions[sector]=r end
  local k=g.nearN+1
  while k>1 and closer(r,g.near[k-1]) do
    if k<=8 then g.near[k]=g.near[k-1] end
    k=k-1
  end
  if k<=8 then g.near[k]=r;g.nearN=min(8,g.nearN+1) end
end
-- Fetch position once per timing pass. A short list of cars within the guard
-- distance gets a fresh projection at radar rate, even between those passes.
local function sample(r,c)
  local pos=c.position
  if pos then
    local x,y,z=pos.x,pos.y,pos.z
    if x>-1e7 and x<1e7 and z>-1e7 and z<1e7 and y>-1e7 and y<1e7 then
      r.x=x;r.y=y;r.z=z
      return true
    end
  end
  r.x=nil
  return false
end
local function updateRow(g,s,i,me,t,race,guard,board)
  local r=g.cars[i]
  local c=ac.getCar(i)
  if not c or not c.isActive or not c.isConnected or c.isHidingLabels then
    if r then
      r.seen=false;r.near=false;g.cars[i]=nil
      g.candidates[i]=nil;g.changed=true
    end
    return
  end
  if not r then
    r=row(i);g.cars[i]=r
    r.validPits=not race or (s.currentSessionTime or 0)<3000
  end
  r.car=c;r.seen=true
  r.place=num(c.racePosition,1,s.carsCount)
  r.progress=num(c.splinePosition,0,1)
  r.laps=num(c.lapCount,0)
  r.retired=c.isRetired==true
  r.finished=c.isRaceFinished==true
  if i~=0 and sample(r,c) and me then
    local dx,dz=r.x-me.x,r.z-me.z
    if dx*dx+dz*dz<guard then g.candidates[i]=r
    else g.candidates[i]=nil;r.near=false end
  else g.candidates[i]=nil;r.near=false end
  if not board then
    r.lane=c.isInPitlane==true
    return
  end
  G.pits(r,c,t,race,s.isSessionFinished)
  if race and g.track.hasLine then crossing(r,c,g,t) end
  if not r.nameAt or t>=r.nameAt then
    names(r,c,race)
    r.nameAt=t+(r.nameAt and 4 or 0.5+i*0.17)
  end
  if r.index~=c.compoundIndex or (not r.tyre and (not r.tyreAt or t>=r.tyreAt)) then
    r.tyreAt=t+1.4;r.index=c.compoundIndex
    r.tyre=U.tyre(i,r.index)
  end
end
local function standings(g,s,n,t,race)
  local list,cycle=g.rows,g.cycle+1
  g.cycle=cycle;g.nextTable=t+0.2
  local activeCount,sorted=0,true
  local atStart=s.raceSessionType==3 and not s.isSessionStarted
  local early=race and (s.currentSessionTime or 1e9)<2000
  for i=0,n-1 do
    local r=g.cars[i]
    if r and r.seen then
      local place=num(r.car.racePosition,1,n)
      r.place=place
      if place and (atStart or (not r.start and early)) then r.start=place end
      r.delta=r.start and place and (r.start-place) or nil
      activeCount=activeCount+1
      if place and floor(place)==place and g.staged[place]~=cycle then
        list[place]=r;g.staged[place]=cycle
      else sorted=false end
    end
  end
  if not sorted or activeCount~=n then
    -- Missing or duplicated positions during a shuffle cannot be used as array indices.
    local j=0
    for i=0,n-1 do
      local r=g.cars[i]
      if r and r.seen then j=j+1;list[j]=r end
    end
    for i=activeCount+1,max(g.rowCount or 0,n) do list[i]=nil end
    table.sort(list,earlier)
  elseif g.rowCount and g.rowCount>n then
    for j=n+1,g.rowCount do list[j]=nil end
  end
  -- Duplicate abbreviations are disambiguated by the stable car index, not position.
  local codes=g.codes
  if not codes then codes={};g.codes=codes end
  for j=1,activeCount do
    local r=list[j]
    if r.code then
      local other=codes[r.code]
      if other and other.codeTick==cycle then
        if not other.uniqueCode then other.uniqueCode=U.short(other.code,2)..(other.id+1) end
        if not r.uniqueCode then r.uniqueCode=U.short(r.code,2)..(r.id+1) end
        other.displayCode=other.uniqueCode;r.displayCode=r.uniqueCode
      else
        codes[r.code]=r;r.codeTick=cycle;r.displayCode=r.code
      end
    end
  end
  g.rowCount=activeCount
  local rank=1
  for j=1,activeCount do if list[j].id==0 then rank=j;break end end
  g.rank=rank
  g.first=max(1,min(rank-3,activeCount-6))
  g.visible=min(activeCount,7)
  for j=g.first,g.first+g.visible-1 do
    local r=list[j]
    local prev=list[j-1]
    if r.retired then r.gap='OUT'
    elseif r.lane or r.box then r.gap='PIT'
    elseif r.finished then r.gap='FIN'
    elseif j==1 and r.place==1 then r.gap='LEAD'
    elseif race and r.place and prev and prev.place and prev.place==r.place-1 then r.gap=G.interval(prev,r)
    else r.gap=nil end
    r.gapIsTime=r.gap and r.gap:sub(1,1)=='+' and r.gap:sub(-1)~='L'
    r.deltaLabel=r.delta and r.delta~=0 and string.format('%+d',r.delta) or nil
  end
end
-- If more than eight cars are close, reserve one spot per occupied direction.
-- Otherwise a crowded line of cars in front can make a lone rear car disappear.
local function cover(g)
  local near,dirs=g.near,g.directions
  for j=1,4 do
    local r=dirs[j]
    if r then
      local found,replace=false,nil
      for i=8,1,-1 do
        local q=near[i]
        if q==r then found=true;break end
        if not replace and q~=dirs[1] and q~=dirs[2] and q~=dirs[3] and q~=dirs[4] then replace=i end
      end
      if not found and replace then
        local k=replace
        while k<8 and closer(near[k+1],r) do near[k]=near[k+1];k=k+1 end
        near[k]=r
      end
    end
  end
end
function G.tick(g,s,me,profile,settings,t)
  g.radarSeconds=0
  local n=max(1,s.carsCount or 1)
  local radius=settings.range
  local pos=me.position
  local board=profile.preset.standings and settings.board
  local fresh=g.changed or n~=g.count
  local race=s.raceSessionType==3 and s.isSessionStarted
  local frame=t-(g.lastTick or t)
  g.lastTick=t;g.radius=radius;g.keepRange=radius+2.5;g.changed=false
  if fresh then
    for i=n,g.count-1 do g.cars[i]=nil;g.candidates[i]=nil end
    g.count=n;g.nextCar=0
  end
  -- The rolling sample covers the entire grid about 12 times per second.
  -- At lower frame rates expand each slice instead of dropping competitors.
  local first=g.nextCar
  -- Carry fractional work across frames. Rounding every slice up for
  -- 24 cars at 120 FPS used to visit 360 rows/s instead of the required 288.
  local quota=fresh and n or min(n,max(0,frame*12*n)+(g.pendingRows or 0))
  local count=floor(quota+.000001)
  g.pendingRows=quota-count
  local guard=(radius+18)^2
  for i=first,first+count-1 do updateRow(g,s,i%n,pos,t,race,guard,board) end
  g.nextCar=(first+count)%n
  if fresh or g.changed or t>=g.nextRadar then
    local tic=os.preciseClock()
    g.nextRadar=t+1/60-0.00025;g.nearN=0;g.totalNear=0
    for k=1,4 do g.directions[k]=nil end
    local gaps=settings.radar or profile.profile=='Drift'
    if (gaps or settings.map~=1) and not me.isInPit and pos and me.look and me.up and me.side and n>1 then
      for _,r in pairs(g.candidates) do
        local c=r.car
        if c.isConnected and c.isActive and not c.isHidingLabels and c.look and sample(r,c) then
          if gaps then stage(r,c,me,radius,g) else r.near=false end
        else r.near=false end
      end
    end
    if g.totalNear>0 then
      local own=Clearance.prepare(g,me,0,t)
      for i=1,g.totalNear do radar(g.queue[i],me,g,t,own) end
      if g.totalNear>8 then cover(g) end
      local r=g.near[1]
      g.lastNearest=r
      r.closing=nil
      if profile.profile=='Drift' and r.ds>.01 then
        local a,v=me.velocity,r.car.velocity
        if a and v then r.closing=-((v.x-a.x)*r.dx+(v.y-a.y)*r.dy+(v.z-a.z)*r.dz)/sqrt(r.ds) end
      end
    else g.lastNearest=nil end
    g.radarSeconds=os.preciseClock()-tic
  end
  if board and (fresh or g.changed or t>=g.nextTable) then standings(g,s,n,t,race) end
end
return G

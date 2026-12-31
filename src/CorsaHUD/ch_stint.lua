-- Tyre qualification and correction. Times are seconds of actual running.
-- Live colour always follows the measurements; these filters affect advice only.
local B=require('ch_book')
local U=require('ch_utils')
local Pressure=require('ch_pressure')
local S={}
local abs,max,min=math.abs,math.max,math.min
-- Keep evidence local to a stint, its geometry and its weather regime.
-- Track resets also discard the stint in ch_state.
local function changed(t,v,o,s)
  if not t or t.set~=o.tyreSet or t.id~=v.compoundIndex or t.code~=v.compound or t.track~=o.track then return true end
  local track=o.track
  if track and (t.trackID~=track.id or t.layout~=track.layout or t.length~=track.length) then return true end
  if s then
    local wet=s.rainWetness
    if t.temp and s.roadTemperature and abs(t.temp-s.roadTemperature)>4
        or t.air and s.ambientTemperature and abs(t.air-s.ambientTemperature)>5
        or t.wet and wet and (abs(t.wet-wet)>.1 or (t.wet>.12)~=(wet>.12))
        or t.grip and s.roadGrip and abs(t.grip-s.roadGrip)>.02 then return true end
  end
  for i=1,4 do
    local w=v.wheels[i]
    if t.base[i]~=w.static or t.goal[i]~=w.target then return true end
  end
end
local function new(v,o,s)
  local t={set=o.tyreSet,id=v.compoundIndex,code=v.compound,track=o.track,base={},goal={},seconds=0,metres=0,ready=0,cold=0,hot=0,correct=0,
    last=o.t,mask=0,low=0,high=0,revision=0,start=o.t,grids=Pressure.limits(o)}
  if o.track then t.trackID=o.track.id;t.layout=o.track.layout;t.length=o.track.length end
  if s then t.temp=s.roadTemperature;t.air=s.ambientTemperature;t.wet=s.rainWetness;t.grip=s.roadGrip end
  for i=1,4 do
    t.base[i]=v.wheels[i].static;t.goal[i]=v.wheels[i].target
    t[i]={phase='warmup',clock=0,n=0,s1=0,s2=0,hot={},temp={},span=0}
  end
  return t
end
-- A worn or bent corner can heat the tyre out of proportion to the
-- pressure it will need after the repair. Forget that wheel's windows.
local function damaged(w) return (w.susp or 0)>.001 end
local function resetCorner(t,i)
  local q=t[i]
  if q.phase~='damage' then
    t[i]={phase='damage',clock=0,n=0,s1=0,s2=0,hot={},temp={},span=0,ready=false}
    t.revision=t.revision+1
  end
end
local function sample(q,w,dt)
  if not w.psi or not w.core or w.blown or not w.supported or not w.band then
    q.phase=w.blown and 'puncture' or 'unknown';q.stable=false;q.ready=false
    q.delta=nil;q.cold=nil;q.span=0;q.clock=0;q.n=0;q.s1=0;q.s2=0;q.since=nil;q.side=nil;q.proof=nil;q.confirmed=nil
    return
  end
  q.clock=q.clock+dt
  q.n=q.n+1;q.s1=q.s1+w.psi;q.s2=q.s2+w.core
  if q.clock<4 then return end
  local idx=q.span%6+1
  q.hot[idx],q.temp[idx]=q.s1/q.n,q.s2/q.n
  q.n=0;q.clock=0;q.s1=0;q.s2=0;q.span=q.span+1
  local count=min(6,q.span)
  local p,t,minP,maxP=0,0,math.huge,0
  for j=1,count do
    local a=q.hot[j]
    p=p+a;t=t+q.temp[j]
    minP=min(minP,a);maxP=max(maxP,a)
  end
  q.psi=p/count;q.core=t/count
  -- Compare like-for-like windows, not a single loaded corner or a burnout.
  local early=q.span%6+1
  q.stable=count==6 and maxP-minP<=max(.48,.025*q.psi)
    and abs(q.hot[idx]-q.hot[early])<=max(.32,.017*q.psi)
    and abs(q.temp[idx]-q.temp[early])<=4
end
-- One rolling lap split into twenty equal distances. This stabilizes advice
-- even for a whole axle that never enters the published temperature window.
local function distance(q,w,t,step,clean,dt)
  if not step or not w.supported or not w.core or not w.psi or not w.band or w.blown then q.bins=nil;return end
  local a=q.bins
  if not a then
    a={p={},t={},seconds={},duration=0,next=t.metres+step,n=0,partP=0,partT=0,k=0}
    q.bins=a
  end
  a.seen=(a.seen or 0)+1
  if clean then
    a.partP=a.partP+w.psi;a.partT=a.partT+w.core;a.k=a.k+1
    if t.seconds>=60 and t.metres>=1000 then a.duration=a.duration+dt end
  end
  if t.metres<a.next then return end
  local at=a.n%20+1
  local enough=a.k>=.5*a.seen
  a.seen=0
  a.p[at]=enough and a.partP/a.k or nil;a.t[at]=enough and a.partT/a.k or nil
  a.seconds[at]=enough and a.duration or 0;a.duration=0
  a.n=a.n+1;a.next=a.next+step;a.partP=0;a.partT=0;a.k=0
  if a.n<20 then return end
  local p0,p1,t0,t1,n0,n1=0,0,0,0,0,0
  for i=1,10 do
    local x=(a.n-i)%20+1;local y=(a.n-i-10)%20+1
    if a.p[x] then p0=p0+a.p[x];t0=t0+a.t[x];n0=n0+1 end
    if a.p[y] then p1=p1+a.p[y];t1=t1+a.t[y];n1=n1+1 end
  end
  a.ready=false;a.sustained=nil
  if n0<4 or n1<4 or n0+n1<10 then return end
  a.psi=(p0/n0+p1/n1)*.5;a.core=(t0/n0+t1/n1)*.5
  local drift=abs(p0/n0-p1/n1)
  local heat=abs(t0/n0-t1/n1)
  a.ready=n0>=8 and n1>=8 and drift<=max(.7,.035*a.psi) and heat<=5
  -- A missed braking point can prevent paired laps for an entire stint.
  -- An alternative requires *all* usable sections on the same side of
  -- the live warning band, plus a plateau in both pressure and core heat.
  if not w.target or t.seconds<(a.core<w.band.lo and 180 or 120)
      or drift>max(.4,.02*a.psi) or heat>3.5 or a.core>w.band.hi then return end
  local side=a.psi>w.target and 1 or -1
  local margin=max(.5,.035*w.target)
  local seconds,lo,hi=0,math.huge,0
  for i=1,20 do
    if a.p[i] then
      if a.seconds[i]<=0 or (a.p[i]-w.target)*side<=margin or a.t[i]>w.band.hi then return end
      seconds=seconds+a.seconds[i]
      lo=min(lo,a.p[i]);hi=max(hi,a.p[i])
    end
  end
  if seconds>=30 and hi-lo<=max(.8,.05*a.psi) then a.sustained=side end
end
-- Keep one previous pass per section. A deficit from one off or one
-- braking zone must not prescribe a new starting pressure. Each vote
-- expires when its section is crossed again (or after one lap).
local function repeated(q,w,l,speed,dt,clean,side,band)
  if not l or not l.p or not l.n or not w.psi or not w.core or not w.target or w.blown
     or not w.supported or not w.band then q.proof=nil;q.confirmed=nil;return end
  local lap=l.n
  local bin=min(15,math.floor(l.p*16))
  local order=lap*16+bin
  local a=q.proof
  if not a or order<a.order or order>a.order+1 then
    a={last={},votes={},order=order,sec=0,psi=0,core=0,speed=0}
    q.proof=a;q.confirmed=nil;q.plan=nil
  end
  if order~=a.order then
    local index=a.order%16
    local prev=a.last[index]
    a.last[index]=nil;a.votes[index]=nil
    if not a.skip and a.sec>=.60 then
      local p=a.psi/a.sec-w.target
      local c=a.core/a.sec
      local v=a.speed/a.sec
      if abs(p)>band and c<=w.band.hi then
        if prev and prev.order+16==a.order and prev.p*p>0 and abs(prev.c-c)<=5 and abs(prev.v-v)<=max(12,.2*v) then
          a.votes[index]={side=p>0 and 1 or -1,order=a.order}
        end
        a.last[index]={order=a.order,p=p,c=c,v=v}
      end
    end
    a.sec=0;a.psi=0;a.core=0;a.speed=0;a.order=order;a.skip=nil
    local high,low=0,0
    for _,vote in pairs(a.votes) do
      if vote.order>=order-16 then
        if vote.side==1 then high=high+1 else low=low+1 end
      end
    end
    a.high=high;a.low=low
    q.confirmed=high>=3 and low==0 and 1 or low>=3 and high==0 and -1 or nil
  end
  if not clean then
    a.skip=true
    return false
  end
  a.sec=a.sec+dt;a.psi=a.psi+dt*w.psi;a.core=a.core+dt*w.core;a.speed=a.speed+dt*speed
  return side~=0 and q.confirmed==side
end
-- Advice for the current instant can disappear at a cut, crest or impact.
-- Keep a confirmed proposal through brief periods of unusable telemetry.
-- Revoke on recovery, contrary evidence, stale distance or an invalid tyre.
local function remember(t,q,w,l,dt,grid)
  local a=q.plan
  local progress=l and l.n and l.p and l.n+l.p
  if not progress or not w.static or not w.target or not w.psi or not w.core or not w.band or not w.supported
      or not Pressure.onGrid(grid,w.static) or w.blown or w.core>w.band.hi or q.phase=='hot' then q.plan=nil;return end
  if a then
    local age=progress-a.at
    if age<-.01 or age>1 or t.seconds-a.time>240 or a.base~=w.static or a.target~=w.target
       or q.confirmed and q.confirmed~=-a.sign then q.plan=nil;a=nil end
  end
  if a and q.clean then
    local diff=(w.target-w.psi)*a.sign
    a.recovery=diff<a.margin and (a.recovery or 0)+dt or 0
    if a.recovery>=12 then q.plan=nil;a=nil end
  end
  if q.clean and q.delta and (q.confirmed or q.sustained) and q.ready and q.proof and
      (q.byLap or q.stable) and (w.target-w.psi)*q.delta>0 then
    local sign=q.delta>0 and 1 or -1
    local margin=max(.1,abs(q.predicted-q.measured)/abs(q.delta)*grid.step*.35)
    if (w.target-w.psi)*sign>=margin then
      a=a or {};q.plan=a
      a.at=progress;a.time=t.seconds;a.base=w.static;a.target=w.target;a.sign=sign;a.margin=margin;a.recovery=0
      a.delta=q.delta;a.measured=q.measured;a.error=q.error;a.predicted=q.predicted;a.learned=q.learned
      a.sustained=q.sustained
    end
  end
end
local function qualify(t,q,w,i,hotCount,g,l,speed,dt)
  local window=q.bins and q.bins.sustained
  local lap=q.bins and (q.bins.ready or window~=nil) and t.seconds>=90
  local temp=lap and q.bins.core or q.core
  local pressure=lap and q.bins.psi or q.psi
  local valid=w.supported and (lap or q.stable) and t.seconds>=60 and t.metres>=1000 and w.band and w.core and w.psi and not w.blown
  local cold=valid and temp<w.band.lo
  -- One wheel can stay persistently cold. Never treat a whole fresh set
  -- below the band as four underinflated tyres.
  local isolated=cold and t.seconds>=100 and t.metres>=1800 and (hotCount>=2 or lap)
  local hot=valid and (temp>w.band.hi or w.core>w.band.hi)
  q.ready=valid and (not cold or isolated) or false
  q.phase=w.blown and 'puncture' or not w.band and 'unknown' or not valid and 'warmup'
    or cold and (isolated and 'cold' or 'warming') or hot and 'hot' or 'ready'
  local side=0
  q.measured=pressure;q.meanCore=temp;q.byLap=lap or false
  local slope=g and g.slope and g.slope[i]
  local grid=t.grids[i]
  local band=max(.35,(grid and grid.step or 1)*(slope or 1)*.5+.1)
  if q.ready and w.target and pressure then
    local diff=pressure-w.target
    -- Require at least half a feasible click plus a margin for measurement
    -- noise. A predicted change must bring the wheel measurably closer.
    if abs(diff)>band*(q.delta and .7 or 1) and not hot then side=diff>0 and 1 or -1 end
    q.error=diff
  end
  -- On long circuits wait for the first full sample before prescribing PSI.
  -- Do not revoke a correct suggestion just because load is changing. A
  -- sustained recovery or reversal is required, except after heat or damage.
  if q.bins and q.bins.n<20 and t.seconds<150 then side=0 end
  if side~=q.side and q.delta and side==0 and w.band and w.psi and w.target and not w.blown and not hot then
    q.clear=q.clear or t.seconds
    if t.seconds-q.clear<22 or (not valid and (w.psi-w.target)*q.side>max(.5,w.target*.035)) then side=q.side end
  else q.clear=nil end
  if q.side~=side then q.side=side;q.since=t.seconds end
  local confirmed=repeated(q,w,l,speed,dt,q.clean and t.seconds>=60 and t.metres>=1000,side,band)
  -- A new sample still has to agree. A rolling window cannot override
  -- contrary paired observations or keep refreshing a stale proposal.
  q.sustained=window and q.clean and side==window and q.proof and
    (window==1 and (q.proof.low or 0)==0 or window==-1 and (q.proof.high or 0)==0)
    and (w.psi-w.target)*window>band and window or nil
  local last=q.delta
  q.delta=nil;q.predicted=nil;q.raw=nil
  local mask=2^(i-1)
  if q.ready then t.ready=t.ready+1 end
  if isolated then t.cold=t.cold+mask end
  if hot then t.hot=t.hot+mask end
  if side~=0 and (q.sustained or t.seconds-(q.since or t.seconds)>=8) then
    if side==1 then t.high=t.high+mask else t.low=t.low+mask end
    -- The hot deficit, predicted cold change and permitted setting are
    -- separate values. Cold tyres need comparable load, not a fixed click.
    if (confirmed or q.sustained) and q.ready and not hot and (not cold or lap or hotCount>=2) then
      local delta,raw,predicted=Pressure.estimate(t.grids[i],w.static,pressure,w.target,slope,last)
      q.raw=raw;q.learned=U.num(slope,.55,1.8)~=nil
      if delta and delta*side<0 and abs(predicted-w.target)+.1<abs(pressure-w.target) then
        q.delta=delta;q.predicted=predicted
        t.correct=t.correct+mask
      end
    end
  end
  remember(t,q,w,l,dt,grid)
  if q.plan then t.planned=t.planned+mask end
end
function S.update(o,s)
  local v=o.vehicle
  local t=o.stint
  if not o.started or o.finished or not v.driver or v.pitBox or v.pitLane then o.stint=nil;return end
  if changed(t,v,o,s) then t=new(v,o,s);o.stint=t
  elseif v.retryRules and o.t>=v.retryRules then t.grids=Pressure.limits(o) end
  local dt=U.clamp(o.t-t.last,0,.4)
  t.last=o.t
  local speed=v.speed or 0
  -- A standing burnout can heat the tread while the car is barely moving.
  -- Drop the old advice and do not feed that heating into the next stint.
  for i=1,4 do
    local w=v.wheels[i]
    if damaged(w) then resetCorner(t,i) end
    if w.band and w.skin and w.skin>w.band.hi+35 and speed<40 then
      o.stint=nil;return
    end
  end
  if speed<25 or dt<=0 then
    if speed<8 then
      t.stopped=t.stopped or o.t
      if o.t-t.stopped>10 then o.stint=nil end
    end
    return
  end
  t.stopped=nil
  t.seconds=t.seconds+dt;t.metres=t.metres+speed*dt/3.6
  if U.impact(v) or (v.wheelsOut or 0)>=3 or abs(v.slip or 0)>10 then
    t.settle=t.seconds+35
  elseif v.contact then
    -- collisionDepth includes momentary kerb and floor contacts. Exclude
    -- this local sample; reserve the long cooldown for actual instability.
    t.settle=max(t.settle or 0,t.seconds+2.5)
  end
  local hotCount=0
  local step=o.track and o.track.length and o.track.length>300 and o.track.length/20 or nil
  for i=1,4 do
    local w,q=v.wheels[i],t[i]
    if not damaged(w) then
      local slip=abs(w.slipRatio or 0)
      if slip>.28 then q.settle=t.seconds+35 end
      local clean=not v.outside and t.seconds>(t.settle or 0) and t.seconds>(q.settle or 0) and slip<.2
      q.clean=clean
      if clean or w.blown or not w.supported then sample(q,w,dt) end
      distance(q,w,t,step,clean,dt)
      if w.supported and q.stable and w.band and q.core and q.core>=w.band.lo then hotCount=hotCount+1 end
    end
  end
  t.ready=0;t.hot=0;t.cold=0;t.correct=0;t.planned=0;t.low=0;t.high=0
  local g=B.current(o)
  for i=1,4 do
    if not damaged(v.wheels[i]) then qualify(t,t[i],v.wheels[i],i,hotCount,g,o.laps,speed,dt) end
  end
  local key=t.low+t.high*16+t.cold*256+t.hot*4096+t.planned*65536
  for i=1,4 do key=key*11+(t[i].delta or 0)+5 end
  if key~=t.mask then t.mask=key;t.revision=t.revision+1 end
end
return S

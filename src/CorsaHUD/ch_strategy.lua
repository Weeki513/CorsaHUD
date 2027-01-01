-- Estimate an actionable stop window. Local .ini values and the player's
-- current run dominate. A lack of observations must not create a gain in seconds.
local B=require('ch_book')
local Pressure=require('ch_pressure')
local Race=require('ch_race_fuel')
local Wear=require('ch_wear')
local Profiles=require('ch_profiles')
local U=require('ch_utils')
local S={}
local min,max,abs,floor,ceil=math.min,math.max,math.abs,math.floor,math.ceil
local function times()
  local function value(key) return U.num(U.getINI(0,'car','PIT_STOP',key),.001,300) end
  return {tyre=value('TYRE_CHANGE_TIME_SEC'),fuel=value('FUEL_LITER_TIME_SEC'),body=value('BODY_REPAIR_TIME_SEC'),
    susp=value('SUSP_REPAIR_TIME_SEC'),engine=value('ENGINE_REPAIR_TIME_SEC')}
end
function S.remain(o)
  local l=o.laps
  if l.n and l.p and o.profile.type==3 then
    local finish=o.timed and o.forecast and o.forecast.endLap or l.total
    if finish then return max(0,finish-l.n-l.p) end
  end
end
local function pace(f,l)
  if l.crossed then f.accept=l.n end
  if not f.accept or l.pending or f.accept~=l.n then return end
  f.accept=nil
  if not l.previous or l.previousInvalid or l.previousGood==false then f.recent=nil;f.trendN=0;return end
  local sec=l.previous*.001
  if sec<10 or sec>3600 then return end
  if f.hitLap then
    -- Use only complete laps after a change. Discard the incident lap itself.
    if f.normal and l.n>f.hitLap+1 and abs(sec-f.normal)<=.10*f.normal then
      local loss=max(0,sec-f.normal)
      f.hurtN=f.hurtN+1
      f.hurt=f.hurt and .55*f.hurt+.45*loss or loss
    end
    f.trendN=0;f.recent=nil
    return
  end
  if f.normal and abs(sec-f.normal)>f.normal*.12 then f.recent=nil;f.trendN=0;return end
  f.laps=f.laps+1
  f.normal=f.normal and .72*f.normal+.28*sec or sec
  if f.recent then
    local loss=sec-f.recent
    f.trendN=loss>.04 and loss<2.5 and (f.trendN or 0)+1 or 0
    f.trend=f.trend and f.trend*.67+loss*.33 or loss
  end
  f.recent=sec
end
-- In a timed practice the start load is an upper bound. Work out how
-- far the driver can still go including the lap in progress at expiry.
local function practiceLimit(o,f,s,start,rate,reach)
  if not start.duration then return end
  local l=o.laps
  local load=o.startLoad
  local data=o.settings.history and o.book and o.book.data
  local pool=data and data.startFuel
  local pace=load and load.pace or pool and pool.fastest or o.lapEstimate
  if f.pace then pace=pace and min(pace,f.pace*1000) or f.pace*1000 end
  local left=s.sessionTimeLeft
  if left and left<=0 then return 0 end
  if not pace or not U.num(left,1,start.duration) then return end
  local rem=Race.timedLaps(s,start.duration,pace,l.p)
  if not rem then return end
  local after=max(0,rem-reach)
  local reserve=Race.reserve(o.settings,after,load and load.n or pool and pool.n,
    load and load.spread or pool and pool.spread)
  f.practiceTarget=min(start.litres,math.ceil((after+reserve)*rate-.00001))
  return rem
end
local function practice(o,f,s)
  local v,l=o.vehicle,o.laps
  local wasDue=f.practiceDue
  f.practiceDue=false;f.practiceRange=nil;f.arrival=nil;f.boxCost=nil
  if f.noFuel or not v.fuel or not v.tank then f.practiceRate=nil;return end
  local start=o.practice
  if not start then start={};o.practice=start end
  local inPit=v.pitLane or v.pitBox
  -- The spinner is the chosen quantity even if the HUD loads after departure.
  -- Before the first exit prefer the measured full load over a stale preset.
  if not start.checked and (v.driver or o.started) then
    start.checked=true
    local session=ac.getSession and ac.getSession(s.currentSessionIndex)
    if session and U.num(session.durationMinutes,.1,1440) then
      start.duration=session.durationMinutes*60000
    end
    if ac.getSetupSpinners then
      local ok,list=pcall(ac.getSetupSpinners)
      if ok and type(list)=='table' then
        for _,p in pairs(list) do
          if p.name=='FUEL' then start.litres=U.num(p.value,.1,v.tank);break end
        end
      end
    end
  end
  if not start.left and (l.n or 0)==0 and v.pitBox and (v.speed or 0)<2 and v.fuel>0 then
    if not start.observedBox and (not start.litres or abs(start.litres-v.fuel)>.25) then start.litres=v.fuel end
    start.observedBox=true
    start.box=l.p or start.box
  end
  if not inPit and o.started then start.left=true end
  if not start.litres and (l.n or 0)==0 and not start.observed and o.started then
    if (inPit or (v.speed or 0)<2) and v.fuel>.1 then start.litres=v.fuel end
    start.observed=true
  end
  if v.pitLane and not f.inLane and l.p and not v.pitBox and start.left then
    start.entry=l.p;f.enteredWith=v.fuel
  end
  if v.pitBox and start.left and f.enteredWith then
    local burn=f.enteredWith-v.fuel
    if burn>=0 and burn<max(1,(f.practiceRate or 0)*.4) then
      start.laneBurn=start.laneBurn and .5*(start.laneBurn+burn) or burn
    end
    f.enteredWith=nil;start.box=l.p or start.box
  end
  if not inPit then f.enteredWith=nil end
  f.inLane=inPit
  f.practiceTarget=start.litres
  f.practiceRemaining=nil
  if not f.practiceRate and o.startBurn then f.practiceRate=o.startBurn end
  local meter=l.pace and l.pace[0]
  local running=v.fuel>max(.05,(f.practiceRate or 0)*.62)
  if not inPit and l.rate and l.rate>0 and running and
     (not f.practiceRate or not meter or meter.n>=8) then
    local rate=l.rate
    if meter and meter.n>=8 and meter.sum then
      if start.duration and f.practiceRate and meter.n<20 then rate=f.practiceRate
      elseif start.duration and meter.n>=20 then rate=meter.sum
      else rate=.35*rate+.65*meter.sum*20/min(meter.n,20) end
    end
    if not meter or meter~=f.practiceMeter or f.practiceN~=meter.n then
      f.practiceRate=f.practiceRate and .6*f.practiceRate+.4*rate or rate
      f.practiceMeter=meter;f.practiceN=meter and meter.n
    end
  end
  local rate=f.practiceRate
  if not rate or rate<=0 then return end
  local range=v.fuel/rate
  f.practiceRange=range
  -- A measured pit entry can be before or after the timing line. Start at
  -- the timing line until the first observed approach, never at the pit exit.
  local entry=start.entry or 0
  local p=l.p
  local reach=p and (entry-p)%1 or 1
  if inPit then reach=0 end
  local extra=start.laneBurn or (start.box and (start.box-entry)%1<.2 and (start.box-entry)%1*rate) or 0
  f.boxCost=inPit and 0 or rate*reach+extra
  f.arrival=max(0,v.fuel-f.boxCost)
  f.visit=p and (l.n or 0)+(p>=entry and 1 or 0) or l.n
  local due=range<=(wasDue and 3.3 or 3)
  if not start.litres then return end
  local rem=practiceLimit(o,f,s,start,rate,reach)
  f.practiceRemaining=rem
  if rem then
    -- No automatic top-up with enough fuel for this session. Count the
    -- out lap before trusting a transient sample, unless fuel is critical.
    if rem<=reach+.05 or range>=rem or range>1.35 and (rem-range<.10 or meter and meter.n<20) then
      f.practiceTarget=min(f.practiceTarget,f.arrival)
      start.shortSince=nil
      return
    end
    start.shortSince=start.shortSince or f.split
    if range>1.35 and f.split and f.split-start.shortSince<.2 then due=false end
  end
  if inPit then start.shortSince=nil;return end
  if start.duration and not rem and range>1.35 and meter and meter.n<20 then return end
  -- A very short starting load should not summon the driver on pit exit.
  local spent=start.litres-v.fuel
  if spent<min(.5,start.litres*.1) and range>1.15 then return end
  f.practiceDue=due and f.practiceTarget-f.arrival>=.5
end
function S.update(o,s)
  local l,v=o.laps,o.vehicle
  local f=o.forecast
  if not f then f={cost=times(),laps=0};o.forecast=f end
  local g=B.current(o)
  local q=o.damage
  local impact=q and ((q.bm or 0)+16*(q.sm or 0)) or 0
  if f.impact~=impact or v.pitBox then
    f.impact=impact
    f.hitLap=impact>0 and l.n or nil
    f.hurtN=0;f.hurt=nil
  end
  pace(f,l)
  f.split=l.n and l.p and l.n+l.p
  f.pace=f.normal or (g and g.ms and g.ms*.001)
  if o.timed and f.split then
    if s.timeRaceLastLap or s.leaderLastLap then f.endLap=l.lap
    elseif f.pace and l.timeLeft then f.endLap=ceil(f.split+l.timeLeft*.001/f.pace)+(s.timeRaceAdditionalLap and 1 or 0) end
  else f.endLap=l.total end
  f.remaining=S.remain(o)
  -- The last completed valid lap is the first baseline. Only let a sustained
  -- loss affect a tyre stop, not a single mistake or a slow pit lap.
  if v.pitLane or v.pitBox or f.set~=o.tyreSet then
    f.set=o.tyreSet;f.trend=nil;f.recent=nil;f.trendN=0
  end
  f.noFuel=s.fuelConsumptionRate==0
  f.rate=not f.noFuel and l.rate or nil
  f.reach=not f.noFuel and l.range or nil
  f.samples=l.pace and l.pace[0] and l.pace[0].n or 0
  if o.profile.type==1 then practice(o,f,s)
  elseif o.profile.type==3 then Race.project(o,f) end
  f.prior=not f.noFuel and g and g.burnN and g.burnN>=2 and g.burn or nil
  f.transit=o.book and o.book.data and o.book.data.pitLoss
  Wear.update(o,f,s,g)
  f.windowStart=nil;f.windowEnd=nil;f.windowMiss=nil
  if f.pace and f.split and s.time and l.pitWindow and l.pitWindow~='CLOSED' then
    f.windowStart=ceil(f.split+max(0,s.pitWindowStartTime-s.time)/1000/f.pace)
    f.windowEnd=floor(f.split+max(0,s.pitWindowEndTime-s.time)/1000/f.pace)
    f.windowMiss=f.windowStart>f.windowEnd
  end
  if v.pitBox and o.started and o.profile.type==3 and l.pitWindow=='OPEN' then f.visitedWindow=true end
end
-- Distinguish a damage warning from buying a stand-alone repair. Measured
-- pit-lane loss is a lower bound before any repair time is added.
function S.repair(o,remaining)
  local q,f=o.damage,o.forecast
  if not remaining or q and q.high then return true end
  if q and q.scores and next(q.scores) then return true end
  if remaining<=2 then return false end
  if f and f.transit and f.hurt and f.hurtN>=2 and f.laps>=2 then
    return f.hurt*remaining>=f.transit
  end
  return true
end
-- Compare retaining the current set with compounds we have actually driven.
-- Do not extrapolate a dry compound choice into a wet condition or vice versa.
function S.compound(o,a,lap,mode)
  if a.weather then return a.weather end
  local f=o.forecast
  local current=a.current
  if not f or not current or not lap or not f.endLap or not a.tyres[current] then return current end
  local first=a.tyres[current]
  if first.wet or first.inter then return current end
  local left=f.endLap-lap
  local best,score=current,nil
  local old=B.current(o)
  if not old or old.n<3 then return current end
  for i,d in ipairs(a.tyres) do
    local hist=B.select(o,d.id,d.code)
    if not d.wet and not d.inter and hist and hist.n>=3 and hist.ms then
      local viable=(hist.wear and hist.wear*left<=(mode==3 and .6 or .75)) or i==current
      if viable then
        local s=hist.ms*.001*left
        if hist.wear and hist.wear*left>.75 then s=s+(f.transit or 0)+(f.cost.tyre or 0) end
        if mode==3 and hist.stable then s=s+hist.stable.sd*.001*left end
        if i~=current then s=s+.0025*hist.ms*.001*left end
        if not score or s<score then best=i;score=s end
      end
    end
  end
  return best
end
function S.pressures(o,a,p)
  local target=a.tyres[p.tyre]
  if not target then return end
  local g=B.select(o,target.id,target.code)
  local same=p.tyre==a.current
  local sys=o.vehicle.systems
  local alt=not same and g and sys and sys.targets and Profiles.targets(sys,target.id)
  for i=1,4 do
    local q=o.stint and o.stint[i]
    local w=o.vehicle.wheels[i]
    local bent=(w.susp or 0)>.001
    local verified=same and Pressure.service(q,w)
    if verified then p.psi[i]=verified.delta
    elseif same and not a.psi and g and w.static and w.target and (not q or not q.ready or bent) then
      local cold=Pressure.personal(g,i,Pressure.limits(o)[i],w.static,w.target)
      if cold then p.psi[i]=cold-w.static end
    elseif alt and w.static then
      local goal=i<=2 and alt.front or i>2 and alt.rear
      local cold=Pressure.personal(g,i,Pressure.limits(o)[i],w.static,goal)
      if cold then p.psi[i]=cold-w.static end
    end
  end
end
-- Live PSI colours can precede a reliable cold correction. A service
-- proposal needs both a confirmed direction and a legal, usable set.
function S.pressure(o,a)
  local t=o.stint
  if not a.current or not a.tyres[a.current] or not t or ((t.correct or 0)==0 and (t.planned or 0)==0) then return false end
  local last=o.timed and o.forecast and o.forecast.endLap or o.laps.total
  if o.profile.type==3 and last and o.laps.lap and o.laps.lap>=last then return false end
  if not Pressure.available(o) then return false end
  local grids=Pressure.limits(o)
  local found,changes=false,0
  for i=1,4 do
    local w=o.vehicle.wheels[i]
    local q=Pressure.service(t[i],w)
    if q and q.delta and q.delta~=0 and Pressure.check(grids[i],w.static,q.delta) then
      found=true
      -- Until approval, update a single offer as additional tyres settle.
      -- Afterwards signal a new corner or a reversal once, never a change
      -- already covered by the submitted order.
      local saved=a.saved
      if saved and (saved.tyre~=a.current or saved.psi[i]~=q.delta) then
        -- Do not reprompt for a one-click oscillation within the same
        -- direction. A new wheel or reversal is a different correction.
        local old=saved.psi[i] or 0
        if o.profile.type~=3 or saved.tyre~=a.current or old*q.delta<=0
            or abs(q.delta-old)>(grids[i].step or 1) then
          changes=changes+2^(i-1+(q.delta<0 and 4 or 0))
        end
      end
    end
  end
  return found,changes
end
function S.serviceSet(o,a,p)
  if p.mode==4 then return 0 end
  -- A verified click is specific to this compound. Only a mandatory
  -- weather change takes precedence. A minimum-work stop can omit PSI.
  if a.psi and a.current and not (a.weather and a.weather~=a.current)
      and (p.mode~=2 or a.replace or a.pressureOnly) then return a.current end
  if a.replace then return S.compound(o,a,p.lap,p.mode) or 0 end
  if p.mode==3 and (a.reason or a.repair or a.needsFuel or o.laps.plan) then return a.current or 0 end
  return 0
end
function S.fuel(o,p)
  local l,v,f=o.laps,o.vehicle,o.forecast
  local rem=S.remain(o)
  if f and f.noFuel then return 0,false,false,0 end
  if o.profile and o.profile.type==1 then
    if not v.fuel or not v.tank then return end
    local arrival=f and f.arrival or v.fuel
    local free=max(0,floor(v.tank-arrival+.00001))
    if not f or not f.practiceTarget or not f.practiceRate or not f.arrival then return nil,false,false,free end
    -- Restore the chosen start as closely as AC's whole litre steps allow.
    local need=max(0,floor(f.practiceTarget-arrival+.5))
    return min(need,free),false,false,free
  end
  if not rem or rem<=0 or not l.rate or l.rate<=0 or not v.fuel or not v.tank or not l.lap then return end
  local reserve=Race.reserve(o.settings,rem,l.burnN,l.spread)
  if p.mode==3 then reserve=max(reserve,o.settings.adaptiveFuel and .5 or 0)+.5 end
  local reach=max(0,(p.lap or l.lap)-l.n-l.p)
  local arrival=v.fuel-l.rate*reach
  local free=max(0,floor(v.tank-max(0,arrival)+.00001))
  if p.mode~=3 and l.rate*rem<=v.fuel+.00001 then return 0,arrival<0,false,free end
  local deficit=l.rate*(rem+reserve)-v.fuel
  local need=deficit>.00001 and Race.amount(o,p,ceil(deficit-.00001)) or 0
  return min(need,free),arrival<0,need>free,free
end
-- Search over integer pit laps, including the number of additional stints.
-- If the price of a pit visit is unknown the ordering remains lexicographic:
-- avoid a stranded car, avoid unnecessary stops, retain usable tyres.
function S.window(o,a,mode)
  if o.profile and o.profile.type==1 then return nil end
  local l,f,v=o.laps,o.forecast,o.vehicle
  local total=(o.timed and f and f.endLap) or l.total
  if not l.lap or not total or not l.n or not l.p then return nil end
  local dist=l.n+l.p
  local first,last=l.lap,total-1
  if last<first then return nil end
  local reserve=Race.reserve(o.settings,total-dist,l.burnN,l.spread)
  if l.range then last=min(last,floor(dist+l.range-reserve)) end
  local life=f and f.tyres
  if life then last=min(last,floor(dist+life-.25)) end
  if l.plan and l.plan>=first then last=min(last,l.plan) end
  if a.urgent then return first end
  if not a.reason and not (l.plan and l.plan>=first) then return min(first+1,total-1) end
  if f and not f.visitedWindow and f.windowStart and not f.windowMiss and f.windowStart<=last and f.windowEnd>=first then
    last=min(last,f.windowEnd);first=max(first,f.windowStart)
  end
  last=max(first,last-(mode==3 and 1 or 0))
  if not f or not a.reason then return last end
  if f.remaining and f.remaining<=0 then return nil end
  local span=(f.rate and v.tank) and (v.tank/f.rate-reserve) or math.huge
  span=min(max(.01,span),f.fresh or math.huge)
  local best,score
  local trend=f.laps>=3 and (f.trendN or 0)>=2 and f.trend and U.clamp(f.trend,0,1.5) or 0
  if mode==2 or not a.replace or not life then trend=0 end
  -- A new set that cannot reach the projected next stop must not be
  -- preferred just because the current lap happened to be slow.
  if span<=.01 then return first end
  local start=max(first,last-149)
  for lap=start,last do
    local left=total-lap
    local nextStops=max(0,ceil(left/span)-1)
    local risk=max(0,lap-dist)
    local cost=nextStops*(f.transit or 0)+nextStops*(f.cost.tyre or 0)+trend*risk*(risk+1)*.5
    local key=nextStops*1e6+cost
    if not score or key<=score then score=key;best=lap end
  end
  f.pitFrom=first;f.pitTo=last
  return best
end
function S.evaluate(o,a,p)
  local f=o.forecast
  if not f then return end
  p.estimate=o.timed or nil
  p.wearLap=f.tyres
  p.windowMiss=f.windowMiss or p.lap and f.windowEnd and p.lap>f.windowEnd and not f.visitedWindow
  local k=f.cost
  if f.transit and (p.tyre==0 or k.tyre) and (not p.fuel or p.fuel==0 or k.fuel)
    and not (p.body>1 or p.susp or p.engine) then
    p.cost=f.transit+max(p.tyre>0 and k.tyre or 0,p.fuel and p.fuel>0 and k.fuel*p.fuel or 0)
  else p.cost=nil end
end
-- Revisit an accepted stop only when the actual stint materially diverges.
-- The previous order stays untouched until a new explicit confirmation.
function S.review(o,a)
  local p,f=a.saved,o.forecast
  if not p or not f or not p.lap or not o.laps.lap or p.lap<o.laps.lap or not f.rate
    or f.noFuel or not f.remaining or f.samples<5 or o.t-(a.acceptedAt or 0)<12 then
    a.drift=nil;return
  end
  local add,short=S.fuel(o,p)
  if not add then a.drift=nil;return end
  local delta=add-(p.fuel or 0)
  local meter=o.laps.raceFuel
  local up=meter and max(2,ceil(.6*f.rate)) or 2
  local down=meter and max(3,ceil(1.15*f.rate)) or 3
  -- Do not ask to remove an approved reserve while still running close
  -- to empty, or while the new lap estimate is incomplete.
  if meter and not short and delta<0 and add==0 and (not meter.established or not f.surplus
      or f.surplus<Race.releaseMargin(o)*f.rate) then a.drift=nil;return end
  -- Even a one-litre fuel-only visit costs an entire pit lane transit.
  local cancel=meter and add==0 and (p.fuel or 0)>0 and p.tyre==0 and p.body==1 and not p.susp and not p.engine
  local change=short and 'earlier' or delta>=up and 'more' or (cancel or delta<=-down) and not p.manualFuel and 'less'
  if not change then a.drift=nil;return end
  if a.drift~=change then a.drift=change;a.driftAt=o.t;a.driftFrom=f.split;return end
  if meter and not short and not f.urgentFuel and f.split and a.driftFrom and f.split-a.driftFrom<.35 then return end
  if o.t-a.driftAt<(short and 2 or 12) or a.driftShown==change then return end
  if a.screen or a.pressed or o.order and o.order.active then return end
  a.driftShown=change
  local edited={}
  for k,v in pairs(p) do edited[k]=v end
  edited.psi={unpack(p.psi)}
  if short then
    local latest=S.window(o,a,p.mode)
    if not latest or latest>=p.lap then latest=o.laps.lap end
    edited.lap=latest
  end
  edited.fuelEdit=nil;edited.fuelFloor=nil
  if not short and cancel then
    edited.retract=true;edited.lap=nil
    return edited,'Хватает до финиша'
  end
  return edited,short and 'Раньше в боксы' or delta>0 and 'Расход вырос' or 'Расход снизился'
end
return S

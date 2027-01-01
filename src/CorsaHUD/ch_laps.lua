-- Timers in ms, speed in km/h. Geometry is measured relative to the actual timing line.
local U=require('ch_utils')
local Pace=require('ch_pace')
local Race=require('ch_race_fuel')
local num,min,max,floor,abs=U.num,math.min,math.max,math.floor,math.abs
local L={}
local BINS=require('ch_reference').size
local function newTrace()
  return {bin=0,p=0,ms=0,[0]=0,good=true}
end
function L.new(s,track)
  return {start=track.start,hasLine=track.hasLine,length=track.length,history={{},{},{}},histIndex=0,histN=0,
    nextPedal=0,splits={},sectors=track.sectors,segment=1,begin=false,splitClock=0,
    valid=false,cut=false}
end
function L.split(l,keepPace)
  if not keepPace then Pace.reset(l) end
  l.pending=nil;l.completed=nil;l.gridStarted=nil;l.resumed=nil;l.lastSpeed=nil
  l.sectorRun=nil;l.deltaSector=nil;l.wasCut=nil;l.cuts=nil;l.trainSector=nil;l.trainMs=nil;l.trainP=nil
  l.segment=l.segment+1
  l.begin=false;l.trace=nil;l.lastN=nil;l.lastTime=nil;l.lastStamp=nil;l.delta=nil
  l.histIndex=0;l.histN=0;l.nextPedal=0;l.plot=nil
  l.crossed=false;l.splits={};l.splitClock=0;l.lap=nil;l.prevSector=nil;l.previousGood=false;l.nextLabel=nil
end
function L.relativeProgress(p,start,ms)
  if not p then return end
  local r=(p-start)%1
  if r>0.92 and ms and ms<1000 then return 0 end
  return r
end
local function feed(q,p,t)
  if not p or not t or not q.good then return end
  if t<q.ms or p<q.p-0.005 or p-q.p>0.06 or t-q.ms>400 then q.good=false;return end
  if p<=q.p then return end
  local a,b=q.p,q.ms
  local r=(t-b)/(p-a)
  for i=q.bin+1,min(BINS,floor(p*BINS)) do q[i]=b+(i/BINS-a)*r end
  q.bin=min(BINS,floor(p*BINS))
  q.p=p;q.ms=t
end
-- AC can report a cut lap in bestLapTimeMs. Commit a local personal best
-- only after the result is stable and both laps' validity signals agree.
local function dirtyLast(c)
  return c.isLastLapValid==false or (c.lastLapCutsCount or 0)>0
end
local function crossing(l,c,t)
  local dirty=l.cut or l.visited
  l.previous=num(c.previousLapTimeMs,1000,86400000)
  l.previousGood=false;l.completed=nil
  l.previousInvalid=dirty or dirtyLast(c)
  l.pending={clean=l.begin and l.valid and not dirty,dirty=dirty,trace=l.trace,at=t}
end
local function settle(l,c,t)
  local pending=l.pending
  if not pending or t-pending.at<.06 then return end
  local duration=num(c.previousLapTimeMs,1000,86400000)
  if not duration and t-pending.at<.6 then return end
  l.pending=nil
  l.previous=duration
  l.previousInvalid=pending.dirty or dirtyLast(c)
  l.previousGood=pending.clean and not l.previousInvalid and c.isLastLapValid==true and duration~=nil
  if not l.previousGood then return end
  -- A different compound can have a usable line without beating the
  -- session best. Keep this lap's clock until the next crossing only.
  local q=pending.trace
  if q and q.p>.955 then
    feed(q,1,duration)
    if q.good and q.bin==BINS then q.duration=duration;l.completed=q end
  end
  if not l.best or duration<l.best then
    l.best=duration;l.reference=l.completed
  end
end
function L.timeAt(a,p,n)
  if not a or not p or p<0 or p>1 then return end
  n=n or #a
  if n<1 then return end
  local z=p*n
  local i=min(n-1,floor(z))
  local lo=i==0 and 0 or a[i]
  local hi=a[i+1]
  if lo and hi and hi>=lo then return lo+(hi-lo)*(z-i) end
end
-- The clock for timing and sectors is independent of the visual guide.
function L.referenceAt(l,p)
  if not p or p<0 or p>1 then return end
  local pb=l.personal
  local a=l.reference
  local n,ms=BINS,l.best
  if pb and pb.ms and (not l.best or pb.ms<l.best or pb.ms==l.best and not a) then
    a=pb.trace;n=a and #a or 0;ms=pb.ms
  end
  local ref=L.timeAt(a,p,n)
  if ref then return ref,a,n,ms end
end
-- A selected opponent has its own display clock. It never becomes the
-- source of a PR, an invalid lap fallback, or an AC performance meter.
local function against(l,p)
  if not l.duel then return L.referenceAt(l,p) end
  local b=l.duel.loaded
  if b and b.trace then return L.timeAt(b.trace,p),b.trace end
end
local function delta(l,c)
  if not l.hasLine or not l.valid or not l.begin or not l.ms or not l.p then return end
  local ref=against(l,l.p)
  if ref then return (l.ms-ref)*.001 end
  if l.duel then return end
  if l.personal and l.personal.ms and (not l.best or l.personal.ms<l.best) then return end
  if not l.reference and l.best and c.bestLapTimeMs==l.best and l.n>0 and l.previousGood then
    return num(c.performanceMeter,-max(30,l.best*0.0005),max(30,l.best*0.0005))
  end
end
-- AC leaves isLapValid=false for the rest of a cut lap. Only start a
-- local comparison on a witnessed, forward transition into another sector.
local function training(l,c,v,s)
  local sec,p,ms=l.sector,l.p,l.ms
  local cuts=c.lapCutsCount or 0
  local prev,pt,pm=l.trainSector,l.trainP,l.trainMs
  local run=l.sectorRun
  local interrupted=l.crossed or not l.begin or not l.driver or l.visited or not s.isSessionStarted
    or not sec or not p or not ms or not pt or not pm or ms<pm or ms-pm>400
    or p<pt-.0005 or p-pt>.045 or U.impact(v) or (c.wheelsOutside or 0)>(num(s.allowedTyresOut,0,3) or 2)
    or not l.wasCut or not l.cut or (l.cuts and cuts>l.cuts)
  l.deltaSector=nil;l.wasCut=l.cut;l.cuts=cuts
  l.trainSector=sec;l.trainP=p;l.trainMs=ms
  if interrupted then l.sectorRun=nil;return end
  if sec~=prev then
    l.sectorRun=nil
    if not prev or sec~=prev+1 or sec<1 or p<=pt then return end
    local mark=s.lapSplits and num(s.lapSplits[sec],0,1)
    local gate=mark and (mark-l.start)%1
    if gate and (gate<pt-.004 or gate>p+.004) then return end
    -- Estimate crossing between telemetry frames, independent of old losses.
    local start=gate and max(pt,min(p,gate)) or p
    local reference,trace=against(l,start)
    if not reference then return end
    local at=pm+(ms-pm)*(start-pt)/(p-pt)
    run={sector=sec,trace=trace,offset=at-reference}
    l.sectorRun=run
  end
  if not run or sec~=run.sector then return end
  local ref,trace=against(l,p)
  if not ref or trace~=run.trace then l.sectorRun=nil;return end
  l.delta=(ms-ref-run.offset)*.001
  l.deltaSector=sec+1
end
local function strategy(l,v,c,s,settings,profile)
  local fuel=v.fuel
  local inPit=v.pitLane or (v.pitBox and (v.speed or 0)<2)
  if inPit and l.plan and l.n and l.plan<=l.n+1 then l.plan=nil end
  Pace.update(l,v,s,inPit)
  if s.raceSessionType==3 then Race.sample(l,v,s,inPit) end
  local rate=l.rate
  l.remaining=nil;l.margin=nil;l.arrival=nil;l.need=nil;l.targetLap=nil
  if s.raceSessionType==3 and l.total and l.p and l.n and not s.isTimedRace then
    if l.plan and l.plan>l.n and l.plan<l.total then l.targetLap=l.plan end
    local remain=max(0,(l.targetLap or l.total)-l.n-l.p)
    l.remaining=remain
    if rate and fuel and remain>0 then
      l.arrival=fuel-rate*remain
      local margin=l.arrival-rate*Race.reserve(settings,remain,l.burnN,l.spread)
      l.margin=margin
      l.need=max(0,-margin)
    end
  end
  l.low=(l.range and l.range<1+(settings.reserve or .5) and (not l.arrival or l.arrival<0)) or
    (not rate and fuel and v.tank and fuel<v.tank*.045 and s.fuelConsumptionRate~=0)
  local start,finish=s.pitWindowStartTime,s.pitWindowEndTime
  if num(finish,1) and num(start,0) and finish>start then
    l.pitWindow=s.time<start and 'WAIT' or s.time<finish and 'OPEN' or 'CLOSED'
  else l.pitWindow=nil end
  l.timeLeft=num(tonumber(s.sessionTimeLeft),1,86400000)
  local seconds=l.timeLeft and math.ceil(l.timeLeft/1000)
  if l.seconds~=seconds then
    l.seconds=seconds
    l.sessionLabel=seconds and U.time(seconds*1000,false) or nil
  end
end
local function history(l,v,t)
  if v.gas and v.brake and t>=l.nextPedal then
    local n=l.histIndex%160+1
    l.history[1][n]=t;l.history[2][n]=v.gas;l.history[3][n]=v.brake
    -- Only draw the endpoints of a straight, level pedal segment.
    local prev=(n-2)%160+1
    local older=(n-3)%160+1
    if not l.gasSkip then l.gasSkip={};l.brakeSkip={} end
    l.gasSkip[prev]=l.history[2][older]==v.gas and l.history[2][prev]==v.gas
    l.brakeSkip[prev]=l.history[3][older]==v.brake and l.history[3][prev]==v.brake
    l.histIndex=n;l.histN=min(160,l.histN+1)
    -- Real time on the horizontal axis, no synthetic samples after a dropped frame.
    l.nextPedal=max(t,l.nextPedal)+1/30-0.0001
  end
end
-- A short interruption on a continuous practice lap should split the
-- recording, but the pilot can still use the guide and later corners.
-- A jump, rewind, tow, pit visit or missing finish can never use this.
local function resume(l,v,c,s,n,ms,p,inPit)
  if s.raceSessionType~=1 or s.carsCount~=1 or s.isOnlineRace or not s.isSessionStarted
      or not (l.begin or l.resumed) or not l.driver or not c.isUserControlled or c.isAIControlled
      or inPit or l.visited or not n or n~=l.lastN or not ms or not l.lastTime or not p or not l.p
      or not l.length or not v.stamp or not l.lastStamp or not l.lastSpeed or not v.speed then return end
  local gap=v.stamp-l.lastStamp
  if gap<=550 or gap>1500 or abs(ms-l.lastTime-gap)>85 then return end
  local dist=(p-l.p)*l.length
  local expect=(v.speed+l.lastSpeed)*gap/7200
  if dist>1 and abs(dist-expect)<=max(5,expect*.35) then return true end
end
function L.update(l,v,c,s,profile,settings,t,slow)
  local ms=num(c.lapTimeMs,0,86400000)
  local n=num(c.lapCount,0,100000)
  local p=l.hasLine and L.relativeProgress(v.progress,l.start,ms) or nil
  local inPit=v.pitLane or (v.pitBox and (v.speed or 0)<2)
  local reset=(n and l.lastN and (n<l.lastN or n>l.lastN+1 or (n==l.lastN and ms and l.lastTime and ms+600<l.lastTime)))
    or (v.stamp and l.lastStamp and (v.stamp<l.lastStamp-1 or v.stamp-l.lastStamp>550))
  if n and l.lastN and n<l.lastN then
    l.raceFuel=nil
    l.best=nil;l.previous=nil;l.previousInvalid=nil;l.reference=nil;l.cut=false;l.plan=nil
  end
  if reset then
    local ok=resume(l,v,c,s,n,ms,p,inPit)
    if v.stamp and l.lastStamp and v.stamp-l.lastStamp>550 then
      U.report('sample gap',string.format('%.0f ms / lap=%s / %s',v.stamp-l.lastStamp,
        n and n+1 or '-',ok and 'resume guidance' or 'await timing line'))
    end
    L.split(l)
    l.resumed=ok
  end
  l.crossed=l.lastN~=nil and n==l.lastN+1 and l.hasLine
  if l.crossed then crossing(l,c,t)
  elseif l.pending then settle(l,c,t) end
  if l.crossed or not l.lastN then
    -- Only crossings witnessed in this uninterrupted stint can start a reference lap.
    l.begin=l.crossed
    if l.crossed then l.resumed=nil end
    l.trace=l.crossed and newTrace() or nil
    l.valid=true;l.visited=false
    l.cut=not l.crossed and l.n==n and l.cut or false
    l.splits={};l.splitClock=0
  end
  -- Race timing can start at green lights. A Practice out-lap or a
  -- mid-session attach still needs the first witnessed crossing.
  if s.raceSessionType==3 and n==0 and not l.gridStarted and s.isSessionStarted then
    l.gridStarted=true
    if not l.visited and not inPit and ms and ms<=1000 and p and (p<.025 or p>.94)
      and (s.currentSessionTime or 0)<=1500 and l.hasLine then
      l.begin=true;l.valid=true;l.trace=newTrace()
    end
  end
  l.visited=l.visited or inPit
  l.driver=c.isUserControlled and not c.isAIControlled
  l.cut=l.cut or (c.lapCutsCount or 0)>0 or c.isLapValid==false
  if l.cut or not l.driver or l.visited or not s.isSessionStarted then l.valid=false end
  if l.trace and l.valid then feed(l.trace,p,ms) end
  l.n=n;l.ms=ms;l.p=p
  l.lastN=n;l.lastTime=ms;l.lastStamp=v.stamp;l.lastSpeed=v.speed
  l.sector=num(c.currentSector,0,255)
  l.lap=n and n+1 or nil
  if not l.previous then
    l.previous=num(c.previousLapTimeMs,1000,86400000)
    if l.previous then l.previousInvalid=dirtyLast(c) end
  end
  l.delta=delta(l,c)
  training(l,c,v,s)
  local timing=profile.preset.graph and settings.board~=false and (not profile.preset.standings or settings.raceTiming~=false)
  if timing and l.sectors>0 and (l.prevSector~=l.sector or t>=l.splitClock) then
    l.prevSector=l.sector;l.splitClock=t+1.1
    local curSet,lastSet,bestSet=c.currentSplits,c.lastSplits,c.bestSplits
    for j=1,l.sectors do
      local e=l.splits[j] or {}
      local cur=curSet and num(curSet[j-1],1,86400000)
      local last=lastSet and num(lastSet[j-1],1,86400000)
      e.best=bestSet and num(bestSet[j-1],1,86400000)
      e.current=cur and (l.sector or 0)>=j or false
      e.ms=e.current and cur or last
      l.splits[j]=e
    end
  end
  if slow or l.crossed then
    if s.raceSessionType==3 and not s.isTimedRace and (not l.total or l.crossed) then
      local session=ac.getSession(s.currentSessionIndex)
      l.total=(session and not session.isTimedRace and num(session.laps,1,9999)) or nil
    end
    strategy(l,v,c,s,settings,profile)
  end
  if timing and settings.graph then history(l,v,t) end
end
return L

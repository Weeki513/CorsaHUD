-- Separate the instantaneous tyre graphic, the coach's first warning and
-- the decision to spend time in pit lane. The grip LUT's -3% crossing
-- alone does not establish either a mandatory stop or a loss of pace.
local M={}
local min,max=math.min,math.max
local function newSet(o)
  return {set=o.tyreSet,compound=o.vehicle.compoundIndex,{},{},{},{}}
end
local function rolling(r,meter)
  if not meter or meter.n<20 or not meter.sum or meter.sum<=.0001 then return end
  if meter~=r.meter then
    r.meter=meter;r.n=nil;r.rate=nil;r.baseline=nil
  end
  if meter.n~=r.n then
    -- Each input is one sliding lap, each update adds 1/20 of a lap.
    r.rate=r.rate and .90*r.rate+.10*meter.sum or meter.sum
    if not r.baseline and meter.n>=40 then r.baseline=r.rate end
    r.n=meter.n
  end
  return r.rate
end
local function resetRisk(q)
  q.since=nil;q.risk=nil;q.due=nil;q.clear=nil
end
function M.update(o,f,s,history)
  local l,v=o.laps,o.vehicle
  f.wearDue=false;f.wearTip=nil;f.tyres=nil;f.fresh=nil;f.corner=nil
  if s.tyreConsumptionRate==0 then f.wear=nil;return end
  local q=f.wear
  if not q or q.set~=o.tyreSet or q.compound~=v.compoundIndex then
    q=newSet(o);f.wear=q
  end
  if not l.pace or not f.split or v.pitLane or v.pitBox then
    resetRisk(q);return
  end
  local split=f.split
  local worst,corner,fast=0,nil,false
  local curve=false
  for i=1,4 do
    local w,meter=v.wheels[i],l.pace[i]
    local rate=w.wear and not w.blown and rolling(q[i],meter)
    if rate and meter.n>=40 then
      local wear=w.wear
      local left=max(0,.75-wear)/rate
      if not f.tyres or left<f.tyres then f.tyres=left;f.corner=i end
      f.fresh=min(f.fresh or math.huge,.75/rate)
      local base=history and (history.wearN or 0)>=3 and history.wear or q[i].baseline
      local rising=base and base>.0001 and rate>base*1.4 and rate-base>.005
      if wear>worst then worst=wear;corner=i;fast=rising end
      if wear>=.10 and w.limitKM and w.virtualKM and w.virtualKM>=w.limitKM then curve=true end
    end
  end
  local rem=f.remaining
  if not corner or worst>=.75 or rem and rem<=1.35 then resetRisk(q);return end
  -- One cue per set. Substantial accumulated wear or a sustained acceleration
  -- relative to this car/compound can prompt it; never a first-lap forecast.
  local notable=worst>=.15 or worst>=.08 and fast or curve
  if not notable then resetRisk(q);return end
  q.since=q.since or split
  if split-q.since<.15 then return end
  local coach=o.settings.coach and o.settings.trainerMode~=1
  if coach and not q.shown then
    q.corner=corner;q.percent=math.floor(worst*100+.5);q.fast=fast
    f.wearTip=q
    return
  end
  if not rem or o.profile.type~=3 or coach and o.t-q.shown<12 then return end
  -- Only a credible near-term service limit before the finish, or measured
  -- clean-lap losses large enough to pay for a stop, justify a dedicated pit.
  local near=worst>=.25 and f.tyres<=2.25 and f.tyres+.35<rem
  local loss=(curve or worst>=.35) and f.transit and f.cost and f.cost.tyre and (f.trendN or 0)>=2
    and f.trend and f.trend>.20 and rem*min(2,f.trend*f.trendN)>f.transit+f.cost.tyre+2
  if near or loss then
    q.risk=q.risk or split
    q.clear=nil
    if split-q.risk>=.15 then q.due=true end
  else
    q.risk=nil;q.clear=q.clear or split
    if split-q.clear>=.30 or f.tyres>=rem then q.due=nil end
  end
  f.wearDue=q.due==true
end
return M

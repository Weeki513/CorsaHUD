-- Keep the quick display in practice. For a long race one isolated braking
-- zone or straight is a poor predictor of every remaining lap. A complete
-- sliding lap replaces the historical seed, one equal-distance bin at a time.
local U=require('ch_utils')
local M={}
local min,max,abs=math.min,math.max,math.abs
-- A load includes one margin, never a margin on top of an upper estimate.
-- With little evidence use a shrinking safety allowance. Bound its cost
-- on long races and show the actual percent used in the garage.
function M.reserve(cfg,laps,n,spread)
  if not cfg.adaptiveFuel then return U.num(cfg.reserve,0,3) or .5 end
  if not laps or laps<=0 then return 0 end
  local unknown=(n or 0)<2
  local allowance=unknown and min(.06,1/laps)
    or min(.03,.5/laps)*U.clamp((6-n)/4,0,1)
  local fraction=max(min(U.num(spread,0) or 0,.12),allowance,min(.005,.10/laps))
  return laps*fraction,fraction
end
function M.enabled(cfg,kind)
  if kind==3 then return cfg.startFuel~=false end
  return kind==1 and cfg.practiceFuel or kind==2 and cfg.qualifyingFuel or false
end
-- The timer counts down in the P/Q garage too. Ignore stale/sentinel
-- values. The last lap started before zero can be completed.
function M.timedLaps(s,ms,pace,p)
  if not U.num(ms,1) or not U.num(pace,10000,3600000) then return end
  local left=U.num(tonumber(s.sessionTimeLeft),1,ms)
  if s.isSessionStarted and s.sessionTimeLeft==0 then return end
  return max(1,math.ceil((p or 0)+(left or ms)/pace-.000001))-(p or 0)
end
function M.seed(o)
  local book=o.settings.history and o.book and o.book.data
  local pool=book and book.startFuel
  if not pool then return end
  local v=o.vehicle
  local g=book.tyres and book.tyres[tostring(v.compoundIndex)]
  if g and g.code==v.compound and (g.burnN or 0)>=2 and U.num(g.burn,.01) then return g.burn,g.burnN,g.spread end
  if (pool.n or 0)>=2 then return U.num(pool.rate,.01),pool.n,pool.spread end
end
function M.sample(l,v,s,inPit)
  if s.fuelConsumptionRate==0 or not l.driver or not v.fuel then
    l.raceFuel=nil;return
  end
  local q=l.raceFuel
  local meter=l.pace and l.pace[0]
  if not q or q.multiplier~=s.fuelConsumptionRate then
    q={multiplier=s.fuelConsumptionRate};l.raceFuel=q
  end
  if not l.n or not l.p then return end
  local d=l.n+l.p
  if q.meter~=meter or inPit or q.last and (v.fuel>q.last+.10 or d<q.d-.05) then
    -- No extrapolation of pit lane fuel use. A positive tank jump is new
    -- fuel, even if there was no recorded or HUD-approved pit service.
    q.meter=meter;q.n=0;q.since=nil;q.due=false;q.advised=nil;q.negative=nil
    q.established=nil
  end
  q.last=v.fuel;q.d=d
  local n=meter and meter.n or 0
  if n~=q.n then
    q.n=n
    if n>=20 and meter.sum>.01 and meter.sum<=(v.tank or 2000) then
      -- The circular meter already includes exactly the latest 20 bins.
      -- Retain the last complete estimate while leaving a pit or resuming.
      q.rolling=q.established and q.rolling*.55+meter.sum*.45 or meter.sum
      q.established=true
    end
  end
  local rate=q.rolling or l.seed
  if rate and rate>0 then l.rate=rate;l.range=v.fuel/rate end
  q.known=rate~=nil
  q.inPit=inPit
end
-- Reserve is included in a planned load. Slightly eating into it on the
-- track is not by itself a reason to pay for an extra stop.
function M.project(o,f)
  local l=o.laps
  local q=l.raceFuel
  f.raceDue=nil;f.urgentFuel=nil;f.surplus=nil;f.saveFuel=nil
  if not q or not f.remaining then return end
  f.raceDue=false
  if f.noFuel or q.inPit or not f.rate or not f.reach or not f.split or f.remaining<=0 then return end
  local spare=f.reach-f.remaining
  f.surplus=spare*f.rate
  -- FIN is the expected balance at the flag. The reserve is ballast
  -- already carried on board and can be used. Withdraw stale drafts as
  -- soon as the driver recovers, even if a new sample is not yet complete.
  if spare>=-.00001 then
    q.due=false;q.since=nil;q.negative=nil
    return
  end
  local d=f.split
  local canStop=f.endLap and l.lap and l.lap<f.endLap
  local emergency=f.reach<1.35 and ((q.n or 0)>=4 or q.known)
  -- Small deficits are usually cheaper to save. Require a distance-based
  -- confirmation so one straight, a fuel jump or a pit exit cannot call a stop.
  local material=-spare>max(.10,min(.40,.015*f.remaining))
  if not canStop then
    q.due=false;q.since=nil
  elseif emergency then
    q.due=true
  elseif q.known and material then
    q.since=q.since or d
    if -spare>.8 and d-q.since>=.1 or q.established and (q.n or 0)>=25 and d-q.since>=.4 then
      q.due=true
    end
  else
    q.since=nil
    if -spare<.05 then q.due=false end
  end
  f.raceDue=q.due==true
  f.urgentFuel=canStop and emergency or false
  q.negative=q.negative or d
  f.saveFuel=not f.raceDue and not q.advised and q.established and d-q.negative>=.25
    and -spare>.015 and -spare<.07*f.remaining
end
-- A draft can be opened between slow updates, including on a session
-- jump or just after the driver switches cars.
function M.current(o)
  local f,l=o.forecast,o.laps
  return f and f.raceDue~=nil and f.split and l.n and l.p and abs(f.split-l.n-l.p)<.04
    and f.rate==l.rate and (o.timed or f.endLap==l.total)
end
function M.releaseMargin(o)
  local l,f=o.laps,o.forecast
  local margin=M.reserve(o.settings,f and f.remaining,l.burnN,l.spread)
  -- A verified order still needs a sustained recovery and another R3.
  -- Avoid demanding the entire starting reserve before suggesting recall.
  if o.settings.adaptiveFuel then return U.clamp(margin,.05,.15) end
  return max(.3,margin)
end
function M.amount(o,p,raw)
  local f=o.forecast
  if not M.current(o) or p.mode==3 then return raw end
  -- Mixed repair and tyre plans must not smuggle the reserve back in
  -- as a one-litre top-up every time the native menu is opened.
  if not f.raceDue then return 0 end
  return raw
end
return M

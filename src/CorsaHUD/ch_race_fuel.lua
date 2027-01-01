-- Keep the quick display in practice. For a long race one isolated braking
-- zone or straight is a poor predictor of every remaining lap. A complete
-- sliding lap replaces the historical seed, one equal-distance bin at a time.
local U=require('ch_utils')
local M={}
local min,abs=math.min,math.abs
function M.seed(o)
  local book=o.settings.history and o.book and o.book.data
  local pool=book and book.startFuel
  if not pool then return end
  local v=o.vehicle
  local g=book.tyres and book.tyres[tostring(v.compoundIndex)]
  if g and g.code==v.compound and (g.burnN or 0)>=2 and U.num(g.burn,.01) then return g.burn end
  if (pool.n or 0)>=2 then return U.num(pool.rate,.01) end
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
    q.meter=meter;q.n=0;q.since=nil;q.due=false;q.clear=nil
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
  f.raceDue=nil;f.urgentFuel=nil;f.surplus=nil
  if not q or not f.remaining then return end
  f.raceDue=false
  if f.noFuel or q.inPit or not f.rate or not f.reach or not f.split or f.remaining<=0 then return end
  local spare=f.reach-f.remaining
  f.surplus=spare*f.rate
  local reserve=o.settings.reserve or 0
  local guard=min(.15,reserve*.3)
  local emergency=f.reach<1.35 and spare<guard and ((q.n or 0)>=4 or q.known)
  local canStop=f.endLap and l.lap and l.lap<f.endLap
  if not canStop then
    -- No usable entry remains. Show the live range, never buy fuel for a
    -- lap which ends at the finish line.
    q.due=false;q.since=nil
    return
  end
  local d=f.split
  if emergency then
    q.due=true;q.clear=nil
  elseif q.known and spare<guard then
    q.clear=nil;q.since=q.since or d
    local hold=spare<-.8 and .10 or .35
    if d-q.since>=hold and (q.established or spare<-.8 or f.reach<2) then q.due=true end
  else
    q.since=nil
    if spare>=guard+.08 then
      q.clear=q.clear or d
      if d-q.clear>=.15 then q.due=false end
    else q.clear=nil end
  end
  f.raceDue=q.due==true
  f.urgentFuel=emergency
end
-- A draft can be opened between slow updates, including on a session
-- jump or just after the driver switches cars.
function M.current(o)
  local f,l=o.forecast,o.laps
  return f and f.raceDue~=nil and f.split and l.n and l.p and abs(f.split-l.n-l.p)<.04
    and f.rate==l.rate and (o.timed or f.endLap==l.total)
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

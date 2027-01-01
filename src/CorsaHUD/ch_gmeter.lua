-- The live trail is indexed by simulation timestamp. The reference uses
-- its own last five seconds ending at the same spline position, even when
-- the 3D guide is faded, chasing or running on a different lap clock.
local Data=require('ch_gdata')
local M={window=5000,step=50,slots=101}
local floor,max=math.floor,math.max
local function put(a,i,t,x,y)
  local k=i%M.slots+1
  local p=a[k]
  if not p then p={};a[k]=p end
  p.i,p.t,p.x,p.y=i,t,x,y
end
local function sample(a,t)
  if a.measured then return Data.at(a.measured,t) end
  return Data.estimate(a.line,t)
end
local function reference(m,g)
  if not g or not g.meterAt or not g.ref or not g.line then m.b=nil;return end
  local b=m.b
  if not b or b.ref~=g.ref or b.line~=g.line then
    local raw=g.ref.forces
    b={ref=g.ref,line=g.line,measured=Data.valid(raw,g.ref.ms) and raw or nil}
    m.b=b
  end
  local t=g.meterAt
  local stop=floor(t/M.step)
  -- Keep only the current fixed time bins. A seek can replace all bins,
  -- but normal forward motion needs a single new sample every 50 ms.
  local first=max(0,stop-M.slots+1)
  if b.i and stop>=b.i then first=max(first,b.i+1) end
  for i=first,stop do
    local k=i*M.step
    put(b,i,k,sample(b,k))
  end
  b.i,b.now=stop,t
  b.x,b.y=sample(b,t)
end
function M.update(o)
  if not o.profile.preset.gMeter or o.settings.gMeter==false then o.meter=nil;return end
  local v,l=o.vehicle,o.laps
  local t=v.stamp
  if not t then o.meter=nil;return end
  local m=o.meter
  if not m or m.segment~=l.segment or t<m.a.now or t-m.a.now>550 then
    m={segment=l.segment,a={},range=o.profile.profile=='F1' and 6 or 3}
    o.meter=m
  end
  local a=m.a
  a.i,a.now,a.x,a.y=floor(t/M.step),t,v.gLat,v.gLong
  put(a,a.i,t,a.x,a.y)
  reference(m,o.settings.ghost and o.guide)
  -- One common scale. Keep it stable when the car exits a corner.
  local b=m.b
  if b and not b.range then
    local id=b.ref.car or o.guide.modelID
    b.range=id and require('ch_profiles').classify(id)=='F1' and 6 or 3
  end
  m.range=o.profile.profile=='F1' and 6 or b and b.range or 3
end
return M

-- The inputs are monotone counters over distance, measured in this stint only.
-- Each observation covers the same distance. The last quarter-lap reacts fast.
-- Once available, compare those sectors with their own cost one lap earlier,
-- so a straight after a slow corner does not look like a new driving style.
local U=require('ch_utils')
local M={}
local count,fast=20,5
local min,max=math.min,math.max
local function sample(a,value,noise)
  local i=a.n%count+1
  local replaced=a[i]
  local old=a[(a.n-fast)%count+1] or 0
  local part=max(0,value-a.boundary)
  a.boundary=value
  a.recent=a.recent+part-(a.n>=fast and old or 0)
  a.sum=a.sum+part-(replaced or 0)
  a[i]=part
  a.n=a.n+1
  if replaced then
    local j=(a.n-1)%fast+1
    a.previous=a.previous+replaced-(a.prior[j] or 0)
    a.prior[j]=replaced
  end
  if a.n<4 or a.sum<noise then a.rate=nil;return end
  local avg=a.sum*count/min(a.n,count)
  local fresh=a.recent*count/min(a.n,fast)
  local rate
  if a.n>count then
    local n=min(a.n-count,fast)
    local current=0
    for j=0,n-1 do current=current+a[(a.n-1-j)%count+1] end
    local shift=(current-a.previous)*count/fast
    rate=avg+U.clamp(shift*.64,-avg*.55,avg*.65)
  else
    rate=avg*.62+fresh*.38
  end
  a.rate=a.rate and .4*a.rate+.6*rate or rate
end
local function observe(p,i,d,value,noise)
  if not value then p[i]=nil;return end
  local a=p[i]
  if not a or value<a.last-noise*.25 or d-a.dist>.08 or d<a.dist-.012 then
    p[i]={last=value,dist=d,boundary=value,next=d+1/count,n=0,sum=0,recent=0,previous=0,prior={}}
    return
  end
  if d>a.dist then
    while d>=a.next do
      sample(a,a.last+(value-a.last)*(a.next-a.dist)/(d-a.dist),noise)
      a.next=a.next+1/count
    end
    a.dist=d;a.last=value
  end
  return a.rate
end
function M.reset(l)
  l.pace=nil;l.tyreLife=nil;l.limiting=nil;l.tyreBasis=nil;l.rate=nil;l.range=nil;l.margin=nil;l.low=nil;l.nextLabel=nil
end
function M.tyres(l)
  l.tyreLife=nil;l.limiting=nil;l.tyreBasis=nil
  if l.pace then for i=1,8 do l.pace[i]=nil end end
end
function M.update(l,v,s,inPit)
  if not l.driver or not s.isSessionStarted or not l.hasLine or not l.n or not l.p or inPit then
    M.reset(l)
    return
  end
  local p=l.pace
  if not p then p={};l.pace=p end
  if p.compound~=v.compoundIndex then M.tyres(l);p.compound=v.compoundIndex end
  local d=l.n+l.p
  l.rate=observe(p,0,d,s.fuelConsumptionRate~=0 and v.fuel and -v.fuel or nil,.001)
  l.range=l.rate and v.fuel/l.rate or nil
  l.tyreLife=nil;l.limiting=nil;l.tyreBasis=nil
  for i=1,4 do
    local w=v.wheels and v.wheels[i]
    local wear=w and not w.blown and w.wear
    local rate=observe(p,i,d,wear,.0001)
    local km=wear and w.limitKM and w.virtualKM
    local kRate=km and observe(p,i+4,d,km,.0001)
    local left,basis
    if kRate and kRate>0 and p[i+4].n>=10 then
      left=max(0,(w.limitKM-km)/kRate);basis='curve'
    elseif rate and rate>0 then
      left=max(0,(.75-wear)/rate);basis='wear'
    end
    if left and left<1000 and (not l.tyreLife or left<l.tyreLife) then
      l.tyreLife=left;l.limiting=i;l.tyreBasis=basis
    end
  end
end
return M

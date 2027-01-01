-- Per-driver library. Only runs in a low-priority worker (also used by the
-- offline replay harness). No code or expressions are loaded from user files.
local Compare=require('ch_setup_compare')
local Reference=require('ch_reference')
local A={}
local abs,max,min,sqrt=math.abs,math.max,math.min,math.sqrt
local corners={'FL','FR','RL','RR'}
local function split(line)
  local r={}
  for s in (line..'\t'):gmatch('([^\t]*)\t') do r[#r+1]=s end
  return r
end
local function number(raw)
  local n=tonumber(raw)
  if n and n==n and abs(n)<1e12 then return n end
end
local function median(a)
  local n=#a
  if n>0 then table.sort(a);return .5*(a[math.floor((n+1)/2)]+a[math.floor(n/2)+1]) end
end
-- All statistics stay in the history worker. Interpolate P90 on the same
-- matched, clean full laps as the median; never use a PR's tank level.
local function consumption(a)
  local typical=median(a)
  if #a<2 or not typical or typical<=0 then return typical end
  local idx=1+(#a-1)*.9
  local lo=math.floor(idx)
  local high=a[lo]+(a[lo+1]-a[lo])*(idx-lo)
  return typical,max(0,high/typical-1)
end
local function options(str)
  local v={}
  for key,s in (str or ''):gmatch('([%w_%-]+)=([^;]+)') do
    if #key<=64 then v[key]=number(s) end
  end
  return v
end
local function reject(t)
  t.pending=nil;t.lap=nil;t.box=nil;t.last=nil
end
local function start(t,r)
  local b={lap=r.lap,segment=r.segment,start=r.stampMs,set=r.tyreSet,tyre=r.compound,code=r.compoundCode,
    temp=r.trackC,air=r.airC,wet=r.wet,grip=r.grip,ballast=r.ballast,restrictor=r.restrictor,wearRate=r.wearRate,
    fuelRate=r.fuelRate,fuel=r.fuel,setup=t.setup,tc=r.tc,tc2=r.tc2,abs=r.abs,bias=r.bias,ers=r.ers,
    mm=0,n=0,bins={},trace={},traceP=0,traceMs=0,invalid=not r.progress or r.progress>.035 or not r.lapMs or r.lapMs>2400,
    prev=r.progress,psi={},hot={},target={},core={},wear={},delta={},gain={},bent={},lo={},hi={}}
  for j=1,4 do
    local k=corners[j]..'_'
    b.psi[j]=r[k..'coldPSI'];b.target[j]=r[k..'targetPSI'];b.wear[j]=r[k..'wear']
    b.lo[j]=r[k..'loC'];b.hi[j]=r[k..'hiC'];b.bins[j]={}
  end
  t.lap=b
  return b
end
local function complete(t,b,r)
  local ms=r.prevMs
  if b.lap+1~=r.lap or not ms or ms<10000 or ms>3600000
    or b.mm<.965 or b.n<30 or b.segment~=r.segment or abs(r.stampMs-b.start-ms)>2800
    or not b.tyre or not b.code or b.code=='' then return end
  -- A cut can invalidate the clock while valid on-track tyre observations
  -- still exist. Such runs NEVER enter times, pace, fuel, wear or setups.
  b.sensorOnly=(b.invalid or r.prevValid~=1 or b.changed) and true or nil
  local count=0
  b.ms=ms
  local size=t.traceSize or 200
  -- Keep no reference for disqualified, incomplete or discontinuous laps.
  if not b.sensorOnly and b.trace and b.traceP>=.965 and b.traceP<1 and ms>=b.traceMs then
    for i=#b.trace+1,size do
      b.trace[i]=math.floor(.5+b.traceMs+(ms-b.traceMs)*(i/size-b.traceP)/(1-b.traceP))
    end
  else b.trace=nil end
  b.traceP=nil;b.traceMs=nil
  if b.fuel and r.fuel and b.fuelRate and b.fuelRate>0 and b.fuel-r.fuel>.01 then b.burn=b.fuel-r.fuel end
  for j=1,4 do
    -- Weight equal distances equally. Cold but stable is useful for pressure
    -- calibration; excess heat, extended warm-up and isolated spikes are not.
    local p,q,u,v,n,m=0,0,0,0,0,0
    for i=1,20 do
      local a=b.bins[j][i]
      if a and a.n>=2 then
        if i<=10 then p=p+a.p/a.n;u=u+a.t/a.n;n=n+1
        else q=q+a.p/a.n;v=v+a.t/a.n;m=m+1 end
      end
    end
    if n>=8 and m>=8 and abs(p/n-q/m)<=max(.7,.035*(p+q)/(n+m)) and abs(u/n-v/m)<=5
      and not b.unstable and not b.bent[j] and b.psi[j] and b.psi[j]>0 then
      b.hot[j]=.5*(p/n+q/m);b.core[j]=.5*(u/n+v/m)
      b.gain[j]=b.hot[j]-b.psi[j];count=count+1
    end
    local w=r[corners[j]..'_wear']
    if b.wear[j] and w and w>b.wear[j] and b.wearRate and b.wearRate>0 then b.delta[j]=w-b.wear[j] end
  end
  b.bins=nil;b.bent=nil;b.prev=nil;b.mm=nil;b.invalid=nil
  if b.sensorOnly and count==0 then return end
  t.laps[#t.laps+1]=b
end
local function observe(t,r)
  local last=t.last
  if not (r.row and r.segment and r.stampMs and r.lap and r.progress) or r.progress<0 or r.progress>1.01 then reject(t);return end
  if last and (last.segment~=r.segment or r.row<=last.row or r.stampMs<last.stampMs or r.stampMs-last.stampMs>1250) then
    reject(t);last=nil
  end
  if last and r.pit==1 and last.pit==0 then t.box={t=r.stampMs,d=r.lap+r.progress,stand=0} end
  if t.box then
    local box=t.box
    if r.pit==0 then
      box.time=(r.stampMs-box.t)*.001;box.dist=r.lap+r.progress-box.d
      if box.time>3 and box.time<240 and box.dist>0 and box.dist<.6 then t.stops[#t.stops+1]=box end
      t.box=nil
    elseif last and r.speed and r.speed<1 then box.stand=box.stand+(r.stampMs-last.stampMs)*.001 end
  end
  local b=t.lap
  if b and b.lap~=r.lap then
    t.pending={b=b,stamp=r.stampMs,lap=r.lap};b=nil
  end
  local prev=t.pending
  if prev and r.lap==prev.lap and r.stampMs-prev.stamp>=65 then
    -- AC sometimes publishes the preceding lap time after the crossing tick.
    local at=r.stampMs;r.stampMs=prev.stamp
    complete(t,prev.b,r)
    r.stampMs=at;t.pending=nil
  end
  b=b or start(t,r)
  local diff=r.progress-(b.prev or r.progress)
  -- Old streams had only a raw contact flag. Without the additional
  -- classification, preserve the conservative legacy decision.
  local impact=r.impact==1 or (r.contact or 0)>0 and r.impact~=0
  if r.valid~=1 or r.pit~=0 or r.box~=0 or b.set~=r.tyreSet or b.tyre~=r.compound or b.setup~=t.setup
    or diff<-.018 or diff>.055 or (r.penalty or 0)>0 or (r.wheelsOut or 0)>2 or impact
    or (r.flags==2 or r.flags==8 or r.flags==9) or (r.engineLife and r.engineLife<900)
    or (r.gearbox or 0)>.1 or max(r.damageFront or 0,r.damageRear or 0,r.damageLeft or 0,r.damageRight or 0)>8
    or (r.speed or 0)<8 or (r.trafficM and r.trafficM>=0 and r.trafficM<5) then b.invalid=true end
  if b.trace then
    if b.invalid or not r.lapMs or r.lapMs<b.traceMs or r.progress<b.traceP-.005
      or r.lapMs-b.traceMs>650 or r.progress-b.traceP>.055 then b.trace=nil
    elseif r.progress>b.traceP then
      local slope=(r.lapMs-b.traceMs)/(r.progress-b.traceP)
      local size=t.traceSize or 200
      for i=#b.trace+1,min(size,math.floor(r.progress*size)) do
        b.trace[i]=math.floor(.5+b.traceMs+slope*(i/size-b.traceP))
      end
      b.traceP=r.progress;b.traceMs=r.lapMs
    end
  end
  b.prev=r.progress;b.mm=max(b.mm,r.progress);b.n=b.n+1
  if b.tc~=r.tc or b.tc2~=r.tc2 or b.abs~=r.abs or b.ers~=r.ers or b.bias and r.bias and abs(b.bias-r.bias)>.05 then b.changed=true end
  if r.pit~=0 or r.box~=0 or b.set~=r.tyreSet or b.tyre~=r.compound or b.setup~=t.setup
    or diff<-.018 or diff>.055 or max(r.damageFront or 0,r.damageRear or 0,r.damageLeft or 0,r.damageRight or 0)>8
    or (r.speed or 0)<8 then b.unstable=true end
  local bin=min(20,math.floor(r.progress*20)+1)
  local road=not b.unstable and (r.contact or 0)==0 and (r.wheelsOut or 0)==0 and (r.speed or 0)>35
  for j=1,4 do
    local k=corners[j]..'_'
    if (r[k..'suspension'] or 0)>.001 then b.bent[j]=true end
    if (r[k..'blown'] or 0)>0 or (r[k..'suspension'] or 0)>.01 or b.psi[j]~=r[k..'coldPSI'] then b.invalid=true;b.unstable=true end
    local core,psi=r[k..'coreC'],r[k..'psi']
    if road and psi and psi>0 and core and b.lo[j] and b.hi[j] and core<=b.hi[j] and abs(r[k..'slipRatio'] or 0)<.2 then
      local a=b.bins[j][bin]
      if not a then a={n=0,p=0,t=0};b.bins[j][bin]=a end
      a.n=a.n+1;a.p=a.p+psi;a.t=a.t+core
    end
  end
  t.last=r
end
A.observe=observe
function A.new() return {laps={},stops={},setup='',bad=0,parts=0} end
function A.part(t,body,key,cfg)
  if type(body)~='string' or #body>1048576 then reject(t);t.bad=t.bad+1;return end
  local head,names,data,n=body:match('^([^\r\n]+)\r?\n([^\r\n]+)\r?\n(.*)\n#end\t(%d+)%s*$')
  if not n then reject(t);t.bad=t.bad+1;return end
  local h=split(head)
  if h[1]~='#CHENG' or h[2]~='2' or h[3]~=key or h[4]~=cfg.car or h[5]~=cfg.track or h[6]~=cfg.layout
    or h[10]~='DRIVER' or h[12]~=cfg.patch or not number(h[8]) or not cfg.length
    or abs(cfg.length-number(h[8]))>max(2,cfg.length*.002) then reject(t);return false end
  if h[14] and h[14]~='' and cfg.identity and cfg.identity~='' and h[14]~=cfg.identity then reject(t);return false end
  t.legacy=not h[14] or h[14]==''
  if tonumber(h[13])~=t.parts+1 then reject(t) end
  t.parts=tonumber(h[13]) or 0
  local header=split(names)
  if header[1]~='row' or #header<139 or #header>360 then reject(t);t.bad=t.bad+1;return end
  local rows={}
  for line in data:gmatch('[^\r\n]+') do
    if line:sub(1,7)=='#setup'..'\t' then
      rows[#rows+1]=line:match('^#setup\t%d+\t([%w_%.;=+%-]*)$') or ''
    else
      local tokens=split(line)
      if #tokens~=#header then reject(t);t.bad=t.bad+1;return end
      local row={}
      for i,k in ipairs(header) do row[k]=k=='compoundCode' and tokens[i] or number(tokens[i]) end
      rows[#rows+1]=row
    end
  end
  local len=0
  for _,row in ipairs(rows) do if type(row)=='table' then len=len+1 end end
  if len~=tonumber(n) then reject(t);t.bad=t.bad+1;return end
  for _,row in ipairs(rows) do
    if type(row)=='string' then t.setup=row else observe(t,row) end
  end
  return true
end
local function near(a,b,tolerance) return not a or not b or abs(a-b)<=tolerance end
local function matches(b,c,anyLoad)
  return near(b.temp,c.temp,4) and near(b.air,c.air,5) and near(b.grip,c.grip,.02)
    and near(b.wearRate,c.wearRate,.001) and near(b.fuelRate,c.fuelRate,.001)
    and near(b.wet,c.wet,.1) and near(b.ballast,c.ballast,.5) and near(b.restrictor,c.restrictor,.5)
    and (anyLoad or near(b.fuel,c.fuel,c.tank and max(10,c.tank*.3) or 25))
    and (not b.wet or not c.wet or (b.wet>.12)==(c.wet>.12))
end
local function same(a,b)
  if not (a and b) or a.segment~=b.segment or a.lap+1~=b.lap or a.set~=b.set or a.tyre~=b.tyre
      or a.setup~=b.setup or a.changed or b.changed or a.tc~=b.tc or a.tc2~=b.tc2 or a.abs~=b.abs
      or a.ers~=b.ers or not near(a.bias,b.bias,.05) then return false end
  for j=1,4 do if a.psi[j]~=b.psi[j] then return false end end
  return true
end
local function copy(b,key)
  return {ms=b.ms,trace=b.trace,trail=b.trail,braking=b.braking,forces=b.forces,segment=b.segment,src=key,lap=b.lap+1,stamp=tonumber(key:match('^ch%-(%d+)')),code=b.code,tyre=b.tyre,setup=options(b.setup),
    psi=b.psi,hot=b.hot,tc=b.tc,abs=b.abs,bias=b.bias,ers=b.ers,tc2=b.tc2,fuel=b.fuel,temp=b.temp,wet=b.wet,burn=b.burn}
end
-- Compare the operating temperatures of four healthy tyres together.
-- Never mix a one-off hot lap with a cold start or data from a cut lap.
local function thermalSample(g,b)
  if not b.core or not b.hot or not b.target or b.sensorOnly or b.changed then return end
  for j=1,4 do
    if not b.core[j] or not b.hot[j] or not b.target[j] or abs(b.hot[j]-b.target[j])>.65 then return end
  end
  if not g.thermal then g.thermal={{},{},{},{}} end
  for j=1,4 do local a=g.thermal[j];a[#a+1]=b.core[j] end
end
local function tyre(out,b)
  local k=tostring(b.tyre)
  local g=out.tyres[k]
  if not g then
    g={index=b.tyre,code=b.code,n=0,burn={},wear={},times={},gain={{},{},{},{}},points={{},{},{},{}},matched=0}
    out.tyres[k]=g
  end
  if g.code~=b.code then return end
  return g
end
local function sample(out,b,c,key)
  local g=tyre(out,b)
  if g and b.tyre==c.tyre and b.code==c.code then
    for j=1,4 do if not near(b.target[j],c.targets and c.targets[j],.2)
      or not near(b.lo[j],c.lo and c.lo[j],1) or not near(b.hi[j],c.hi and c.hi[j],1) then g=nil;break end end
  end
  if g then
    for j=1,4 do
      if b.gain[j] and abs(b.gain[j])<=35 and b.psi[j] and b.hot[j] then
        local a=g.gain[j];a[#a+1]=b.gain[j]
        local pts=g.points[j];pts[#pts+1]={b.psi[j],b.hot[j]}
      end
    end
  end
  if g and not b.sensorOnly then
    thermalSample(g,b)
    Compare.sample(g,b,c,options,key)
    g.n=g.n+1;g.times[#g.times+1]=b.ms
    if not b.unstable and b.burn and b.burn>.01 and b.burn<=(c.tank or 2000) and
        (not c.race or b.fuelRate and c.fuelRate and c.fuelRate>0) and near(b.fuelRate,c.fuelRate,.001) then
      g.burn[#g.burn+1]=b.burn
    end
    local wear=0
    for j=1,4 do
      wear=max(wear,b.delta[j] or 0)
    end
    if wear>0 and near(b.wearRate,c.wearRate,.001) then g.wear[#g.wear+1]=wear end
  end
  return g
end
function A.aggregate(out,t,c,key)
  local prev,prior
  local all={}
  for _,b in ipairs(t.laps) do
    if not b.sensorOnly then
      all[#all+1]=b.ms*.001
      out.total=out.total+1
      -- A fuel load should not suppress its own evidence on a restart.
      -- Only this estimate pools different starting loads and compounds.
      if (c.race or c.startSetup or c.timedRun) and not b.changed and not b.unstable and matches(b,c,true)
        and b.burn and b.burn>.01 and b.burn<=(c.tank or 2000)
        and b.fuelRate and c.fuelRate and c.fuelRate>0 and b.ms>=10000 then
        local pool=out.startFuel or {rates={},fastest=b.ms}
        pool.rates[#pool.rates+1]=b.burn
        pool.fastest=min(pool.fastest,b.ms)
        out.startFuel=pool
      end
    end
    -- A change in starting fuel must not erase the baseline on restart.
    -- Keep the wider garage cohort separate from PRs, ghosts and live advice.
    if c.race and c.startSetup and not b.changed and matches(b,c,true) then
      out.grid=out.grid or {tyres={}}
      local grid=sample(out.grid,b,c,key)
      if grid and not b.sensorOnly and (not grid.fast or b.ms<grid.fast.ms) then
        local best=copy(b,key)
        best.trace=nil;best.trail=nil;best.braking=nil;best.forces=nil
        grid.fast=best
      end
    end
    if matches(b,c) and not b.changed then
      local g=sample(out,b,c,key)
      if g and not b.sensorOnly then
        out.n=out.n+1
        if not g.fast or b.ms<g.fast.ms then g.fast=copy(b,key) end
        -- A faster time-only PR must not erase the last renderable lap.
        if c.guide and b.trail and b.trace and (not g.playable or b.ms<g.playable.ms) then
          g.playable={ms=b.ms,code=b.code,tyre=b.tyre,trace=b.trace,trail=b.trail,braking=b.braking,forces=b.forces,
            segment=b.segment,lap=b.lap+1,src=key}
        end
        if same(prev,b) and same(prior,prev) then
          local avg=(prior.ms+prev.ms+b.ms)/3
          local sd=sqrt(((prior.ms-avg)^2+(prev.ms-avg)^2+(b.ms-avg)^2)/3)
          if not g.stable or sd<g.stable.sd or sd==g.stable.sd and avg<g.stable.ms then
            local best=copy(prior,key);best.trace=nil;best.trail=nil;best.braking=nil;best.forces=nil;best.ms=avg;best.sd=sd;g.stable=best
          end
        end
        prior=prev;prev=b
      else prev=nil;prior=nil end
    else prev=nil;prior=nil end
  end
  local normal=median(all)
  if normal then
    for _,p in ipairs(t.stops) do
      local loss=p.time-p.stand-normal*p.dist
      if loss>1 and loss<100 then out.transit[#out.transit+1]=loss end
    end
  end
end
function A.results() return {tyres={},total=0,n=0,runs=0,transit={},bad=0} end
-- Fit one response per corner to medians at repeatable cold settings.
-- Use the median pairwise slope to avoid overweighting one long session.
local function calibration(points)
  local groups,base={},{}
  for _,p in ipairs(points) do
    local x=p[1]
    if not groups[x] then groups[x]={};base[#base+1]=x end
    local a=groups[x];a[#a+1]=p[2]
  end
  local slopes={}
  for i,x in ipairs(base) do
    local a=groups[x]
    if #a>=2 then
      for j=1,i-1 do
        local y=base[j]
        local b=groups[y]
        if #b>=2 and abs(x-y)>=.99 then
          local k=(median(a)-median(b))/(x-y)
          if k>=.55 and k<=1.8 then slopes[#slopes+1]=k end
        end
      end
    end
  end
  local k=#points>=6 and median(slopes) or nil
  local offsets={}
  for _,p in ipairs(points) do offsets[#offsets+1]=p[2]-(k or 1)*p[1] end
  local bias=median(offsets)
  if not bias then return end
  local deviations={}
  for i=1,#offsets do deviations[i]=abs(offsets[i]-bias) end
  return k,bias,median(deviations)
end
local function finishGroup(g)
  Compare.finish(g)
  if g.thermal and #g.thermal[1]>=3 then
    g.coreN=#g.thermal[1];g.typicalCore={}
    for i=1,4 do g.typicalCore[i]=median(g.thermal[i]) end
  end
  g.thermal=nil
  g.wearN=#g.wear;g.burnN=#g.burn;g.burn,g.spread=consumption(g.burn);g.wear=median(g.wear);g.ms=median(g.times);g.times=nil
  g.slope={};g.offset={};g.gainN={};g.scatter={}
  for j=1,4 do g.gainN[j]=#g.gain[j];g.gain[j]=median(g.gain[j]);g.slope[j],g.offset[j],g.scatter[j]=calibration(g.points[j]) end
  g.points=nil
end
function A.finish(out)
  local pool=out.startFuel
  if pool then
    pool.n=#pool.rates;pool.rate,pool.spread=consumption(pool.rates);pool.rates=nil
    if pool.n<2 then out.startFuel=nil end
  end
  out.pitLoss=median(out.transit);out.stops=#out.transit;out.transit=nil
  for _,g in pairs(out.tyres) do
    if g.fast then g.fast.trace=Reference.unpack(g.fast.trace,g.fast.ms) end
    if g.playable then
      if g.fast and g.fast.trace and g.fast.trail==g.playable.trail then g.playable=nil
      else g.playable.trace=Reference.unpack(g.playable.trace,g.playable.ms) end
    end
    finishGroup(g)
  end
  if out.grid then
    out.grid=out.grid.tyres
    for k,g in pairs(out.grid) do
      local nearLoad=out.tyres[k]
      if nearLoad and nearLoad.n>=2 and nearLoad.preset or g.n<2 then out.grid[k]=nil
      else finishGroup(g) end
    end
  end
  return out
end
-- CSP JSON may serialize sparse Lua arrays as objects. Never let an absent
-- front temperature move a rear sensor into the front slot on cache reload.
local columns={'psi','hot','target','core','wear','delta','gain','lo','hi'}
local function pack4(t)
  local r={}
  for j=1,4 do r[j]=t[j] or false end
  return r
end
function A.transport(out)
  if out.grid then A.transport({tyres=out.grid}) end
  for _,g in pairs(out.tyres) do
    if g.fast then g.fast.psi=pack4(g.fast.psi);g.fast.hot=pack4(g.fast.hot) end
    if g.stable then g.stable.psi=pack4(g.stable.psi);g.stable.hot=pack4(g.stable.hot) end
    g.gain=pack4(g.gain);g.slope=pack4(g.slope);g.offset=pack4(g.offset);g.scatter=pack4(g.scatter or {})
  end
  return out
end
-- Derived summaries are safe to discard. Never interpret a recording as Lua.
local function cached(c,key,signature)
  if not c.cache or not JSON then return nil end
  local file=c.cache..'/'..key..'.json'
  local data=io.load(file,'')
  if data and #data>1 and #data<8388608 then
    local ok,r=pcall(JSON.parse,data)
    -- Keep the first physics association even on cache schema upgrades.
    if ok and type(r)=='table' and r.legacy and r.physics and r.physics~='' and c.identity
       and c.identity~='' and r.physics~=c.identity then return {laps={},stops={},bad=0} end
    if ok and type(r)=='table' and r.signature==signature and type(r.laps)=='table' and type(r.stops)=='table' then
      if type(r.bad)~='number' or r.bad>0 then return nil end
      for _,b in ipairs(r.laps) do
        if type(b)~='table' or type(b.ms)~='number' or type(b.lap)~='number' then return nil end
        for _,name in ipairs(columns) do
          local t=b[name]
          if type(t)~='table' then return nil end
          for j=1,4 do if type(t[j])~='number' then t[j]=nil end end
        end
      end
      return r
    end
  end
end
local function save(c,key,t,signature)
  if not c.cache or not JSON or t.bad>0 then return end
  if not io.dirExists(c.cache) then io.createDir(c.cache) end
  local archive={}
  for i,b in ipairs(t.laps) do
    local a={}
    for name,value in pairs(b) do a[name]=value end
    for _,name in ipairs(columns) do a[name]=pack4(b[name]) end
    archive[i]=a
  end
  local body=JSON.stringify({signature=signature,laps=archive,stops=t.stops,bad=t.bad,legacy=t.legacy,physics=c.identity})
  local name=key..'.json'
  local bytes=0
  io.scanDir(c.cache,'*',function(k,v)
    if k~=name and not v.isDirectory then bytes=bytes+math.ceil((tonumber(v.fileSize) or 0)/4096)*4096 end
  end)
  if bytes+#body<=8388608 then io.save(c.cache..'/'..name,body,true) end
end
-- Shared legacy decoder. A comparison can read a series without creating caches.
function A.series(c,key,initial)
  local dir=c.path..'/'..key..'/'
  local first=initial or io.load(dir..key..'-000001.ch2','')
  if first and first~='' then
    local t=A.new()
    if A.part(t,first,key,c)~=false then
      local files={}
      local bytes,stamp=0,0
      io.scanDir(dir:sub(1,-2),'*.ch2',function(f,a)
        if not a.isDirectory and f:sub(1,#key+1)==key..'-' and f:sub(#key+2):match('^%d%d%d%d%d%d%.ch2$') then
          files[#files+1]=f
          bytes=bytes+(tonumber(a.fileSize) or 0)
          stamp=math.max(stamp,tonumber(a.lastWriteTime) or 0)
        end
      end)
      table.sort(files)
      local signature=table.concat({'6',key,#files,bytes,stamp,files[#files] or ''},'/')
      local hit=cached(c,key,signature)
      if hit then t=hit
      else
        for i=2,#files do
          A.part(t,io.load(dir..files[i],''),key,c)
          if os.sleep and i%12==0 then os.sleep(0) end
        end
        if not c.readOnly then pcall(save,c,key,t,signature) end
      end
      return t,hit~=nil
    end
  end
end
-- First visit to a layout. Only the mean warm-up gain of an axle can
-- transfer, never the inside/outside asymmetry, lap time or alignment.
-- Called only in the history worker, for the same car physics and compound.
local function prior(out,c,library)
  if not c.startSetup or not c.cache or not c.identity or c.identity=='' or not c.targets
    or not c.temp or not c.air or not c.wet or c.wet>.05 or not c.grip then return end
  local here=out.tyres[tostring(c.tyre)]
  if here and here.gainN[1]>=3 and here.gainN[2]>=3 and here.gainN[3]>=3 and here.gainN[4]>=3 then return end
  local _,self=library.id(c)
  local gains={{},{}}
  io.scanDir(c.cache,'driver-*.json',function(name,attr)
    if name==self or attr.isDirectory or not name:match('^driver%-%d+%.json$')
      or (tonumber(attr.fileSize) or 0)>131072 then return end
    local raw=io.load(c.cache..'/'..name,'')
    if not raw or #raw>131072 or not raw:find(c.car,1,true) then return end
    local ok,data=pcall(JSON.parse,raw)
    if not ok or type(data)~='table' or data.schema~=1 or type(data.key)~='string' then return end
    local k=split(data.key)
    if #k~=6 or k[1]~=c.car or k[4]~=c.patch or k[5]~=c.identity
      or k[2]==c.track and k[3]==c.layout or type(data.laps)~='table' then return end
    for _,b in ipairs(data.laps) do
      if b.tyre==c.tyre and b.code==c.code and not b.unstable and not b.changed and not b.sensorOnly
        and b.wet and b.wet<=.05 and b.temp and abs(b.temp-c.temp)<=4 and b.air and abs(b.air-c.air)<=5
        and near(b.wearRate,c.wearRate,.001) and near(b.fuelRate,c.fuelRate,.001)
        and b.grip and abs(b.grip-c.grip)<=.015 and near(b.ballast,c.ballast,.5)
        and near(b.restrictor,c.restrictor,.5) and near(b.fuel,c.fuel,max(10,(c.tank or 80)*.25))
        and b.target and b.gain and b.key~=c.skip then
        for i=1,3,2 do
          local x,y=b.gain[i],b.gain[i+1]
          if x and y and x>0 and y>0 and x<=25 and y<=25
            and b.target[i]==c.targets[i] and b.target[i+1]==c.targets[i+1] then
            local t=gains[(i+1)/2]
            t[#t+1]=(x+y)*.5
          end
        end
      end
    end
  end)
  local result={}
  for i,list in ipairs(gains) do
    if #list>=3 then
      local gain=median(list)
      for j,x in ipairs(list) do list[j]=abs(x-gain) end
      if median(list)<=.5 then result[i==1 and 'front' or 'rear']={gain=gain,n=#list} end
    end
  end
  if next(result) then out.axlePrior=result end
end
function A.collect(c)
  local out=A.results()
  local ok,read=pcall(require('ch_library').collect,c,function(t,key)
    if #t.laps>0 then out.runs=out.runs+1;A.aggregate(out,t,c,key) end
  end)
  if not ok or not read then out.bad=out.bad+1 end
  local function finalize()
    A.finish(out)
    if c.startSetup then pcall(prior,out,c,require('ch_library')) end
    return out
  end
  if not io.dirExists(c.path) then return finalize() end
  local dirs={}
  io.scanDir(c.path,'ch-*',function(k,attr)
    if attr.isDirectory and k:match('^ch%-%d+%-%d+$') and k~=c.skip then dirs[#dirs+1]=k end
  end)
  table.sort(dirs)
  for _,key in ipairs(dirs) do
    local t,hit=A.series(c,key)
    if t then
      if hit then out.cached=(out.cached or 0)+1 end
      out.bad=out.bad+t.bad
      if #t.laps>0 then out.runs=out.runs+1;A.aggregate(out,t,c,key) end
    end
    if os.sleep then os.sleep(0) end
  end
  finalize()
  local g=out.tyres[tostring(c.tyre)]
  if g and g.fast and g.fast.trace and #g.fast.trace<Reference.size then
    local ok,fine=pcall(Reference.legacy,c,g.fast)
    if ok and fine then g.fast.trace=fine end
  end
  if c.guide then
    local path=g and g.fast
    if not path or not path.trace then
      path=g and g.playable
      if not path and c.fallback then
        for _,group in pairs(out.tyres) do
          local b=group.playable or group.fast
          if b and b.trace and b.trail and (not path or b.ms<path.ms) then path=b end
        end
      end
    end
    if path and (not path.trail or path.braking==nil) then
      local ok,trail,pedal,forces=pcall(require('ch_trail').recover,c,path)
      if ok and trail then path.trail=trail;path.braking=pedal;path.forces=forces or path.forces end
    end
  end
  return out
end
return A

-- Plans are previews. All writes, including compound changes, go through
-- the checked garage transaction only after a visible, accepted offer.
local U=require('ch_utils')
local Race=require('ch_race_fuel')
local Pressure=require('ch_pressure')
local Profile=require('ch_profiles')
local Tyres=require('ch_tyres')
local M={}
local fmt,abs=string.format,math.abs
local keys={'LF','RF','LR','RR'}
local function writable(v,n)
  if not v or v.readOnly or not U.valid(n) or n~=math.floor(n)
    or not U.num(v.min) or not U.num(v.max) or n<v.min or n>v.max then return false end
  if v.itemValues and #v.itemValues>0 then
    for _,x in ipairs(v.itemValues) do if x==n then return true end end
    return false
  end
  local step=U.num(v.step,1)
  return step and step==math.floor(step) and (n-v.min)%step==0 or false
end
M.writable=writable
local function category(k)
  if k:find('CAMBER') or k:find('TOE') or k:find('CASTER') then return 1 end
  if k:find('^PRESSURE_') or k=='COMPOUND' then return 2 end
  if k:find('^ENGINE_') or k:find('^TURBO') or k:find('^BOOST') or k:find('^MGU') or k:find('^ERS')
      or k:find('^ECU') or k:find('^FUEL_PRESSURE') or k:find('^FUEL_MAP') or k:find('^REGEN') then return 8 end
  if k=='ABS' or k:find('TRACTION') or k:find('BRAKE') or k:find('BIAS') or k:find('^TC%d*$') then return 3 end
  if k:find('SUSPENSION') or k:find('SPRING') or k:find('DAMP') or k:find('ROD') or k:find('PACKER') or k:find('ARB') or k:find('BUMP_STOP') then return 4 end
  if k:find('WING') or k:find('AERO') or k:find('SPLITTER') then return 5 end
  if k:find('GEAR') or k:find('RATIO') or k:find('DIFF') then return 6 end
  if k=='FUEL' then return 9 end
  return 7
end
M.category=category
local function preference(g,b)
  if not g or not g.preset then return false end
  -- No compound decisions from one lucky lap. With a sparse record we
  -- can still offer a measured pressure baseline for an untried tyre.
  local x=g.preset
  if x.n<3 and (x.eligible or 0)<2 then
    if (g.n or 0)<2 or not g.gainN then return false end
    for i=1,4 do if (g.gainN[i] or 0)<3 then return false end end
  end
  if not b or not b.preset then return true end
  local y=b.preset
  if x.n<3 then return false end
  if y.n<3 then return true end
  return y.ms-x.ms>math.max(150,.002*y.ms,x.mad+y.mad)
end
local function compound(o,s,list,current,code,manual)
  local b=o.book
  local groups=b and b.data and b.data.tyres
  if groups and b.data.grid and s.raceSessionType==3 then
    local all={}
    for k,v in pairs(groups) do all[k]=v end
    for k,v in pairs(b.data.grid) do all[k]=v end
    groups=all
  end
  local g=o.settings.history and groups and groups[tostring(current)] or nil
  if g and g.code~=code then g=nil end
  if not b or not groups or manual==true or type(manual)=='table' and manual.COMPOUND or not list.COMPOUND or list.COMPOUND.value~=current
    or not o.settings.history or o.settings.tryCompound==false or s.raceSessionType~=1 and s.raceSessionType~=3
    or not U.num(s.rainWetness,0,.05) or (s.rainIntensity or 0)>.01 or (s.rainWater or 0)>.025
    or not Tyres.dry(current,code) then return current,code,g end
  local distance
  if s.raceSessionType==3 and ac.getSession and not s.isTimedRace then
    local session=ac.getSession(s.currentSessionIndex)
    distance=session and not session.isTimedRace and U.num(session.laps,1,9999)
  end
  local best
  for _,v in pairs(groups) do
    local extraStop=distance and v.wear and (v.wearN or 0)>=3 and v.wear*distance>.75
      and g and g.wear and (g.wearN or 0)>=3 and g.wear*distance<=.75
    if v.index~=current and writable(list.COMPOUND,v.index) and not extraStop and preference(v,g)
      and v.code==U.tyre(0,v.index) and Tyres.dry(v.index,v.code) then
      local a,d=v.preset,best and best.preset
      local n,m=math.min(a.n,3),d and math.min(d.n,3) or 0
      if not d or n>m or n==m and (a.ms+.5*a.mad<d.ms+.5*d.mad or
        a.ms+.5*a.mad==d.ms+.5*d.mad and v.index<best.index) then best=v end
    end
  end
  if best then return best.index,best.code,best end
  return current,code,g
end
local function targets(o,idx,code)
  local q=o.settings.history and o.book and o.book.query
  if q and q.tyre==idx and q.code==code and q.targets then return q.targets end
  local k=o.vehicle and o.vehicle.systems
  local t=k and Profile.targets(k,idx)
  if t and t.front and t.rear then return {t.front,t.front,t.rear,t.rear} end
end
local function psi(o,g,t,list,i,idx,ref)
  local key='PRESSURE_'..keys[i]
  local w=list[key]
  local grid=Pressure.grid(w)
  if not w then return end
  if not grid or w.readOnly then return w.value end
  local target=t and t[i]
  local personal=Pressure.personal(g,i,grid,w.value,target)
  if personal and writable(w,personal) then return personal,'measured' end
  -- If the running target is unknown, avoid translating a hot reading.
  -- An actual, repeatable cold setting is still a valid recorded click.
  local old=ref and ref[key]
  if old and writable(w,old) and abs(old-w.value)<=5 then return old,'recorded' end
  -- With two consistent local measurements, allow just one step from
  -- stock towards the target. Never extrapolate a single sensor reading.
  if target and w.value==w.defaultValue and grid.step==1 and g and g.gainN and g.gainN[i]==2
    and g.scatter and U.num(g.scatter[i],0,.3) and g.gain and U.num(g.gain[i],0,25) then
    local error=target-w.value-g.gain[i]
    if abs(error)>=1 and abs(error)<=5 then
      local n=w.value+(error>0 and 1 or -1)
      if writable(w,n) then return n,'provisional' end
    end
  end
  local b=o.book
  local seed=o.settings.history and b and b.query and idx==b.query.tyre and b.data and b.data.axlePrior
  local data=seed and seed[i<=2 and 'front' or 'rear']
  if data and target and not (g and g.gainN and (g.gainN[i] or 0)>=3) and
    w.defaultValue and w.value==w.defaultValue then
    local n=grid.min+grid.step*U.round((target-data.gain-grid.min)/grid.step)
    n=w.value+U.clamp(n-w.value,-2,2)
    if writable(w,n) then return n,'estimated' end
  end
  -- With a new car retain the user's loaded values. Some cars expose a
  -- compound-specific factory pressure different from the generic default.
  if w.defaultValue and w.value==w.defaultValue then
    local axle=(i<=2 and 'FRONT' or 'REAR')..(idx==0 and '' or '_'..idx)
    local nominal=U.getINI(0,'tyres',axle,'PRESSURE_STATIC')
    if nominal and abs(nominal-w.value)<=2 and writable(w,nominal) then return nominal,'factory' end
  end
  return w.value
end
-- Fuel is a new decision for the upcoming distance, never the litres
-- stored with a fast lap. Loss of this estimate must not block other edits.
local function lapTime(o,c,pool,g)
  local best=pool and U.num(pool.fastest,10000,3600000)
    or o.settings.history and g and g.fast and U.num(g.fast.ms,10000,3600000)
    or U.num(c.bestLapTimeMs,10000,3600000)
  if best then return best end
  if o.lapEstimate==nil then
    o.lapEstimate=false
    if ac.evaluateLapTime then
      local ok,r=pcall(ac.evaluateLapTime)
      if ok and type(r)=='table' then o.lapEstimate=U.num(r.lapTimeMs,10000,3600000) or false end
    end
    if not o.lapEstimate then
      local ok,estimated=pcall(require('ch_lap_estimate').estimate,o.track,o.profile)
      o.lapEstimate=ok and estimated or false
    end
  end
  return o.lapEstimate or nil
end
local function fill(o,s,c,list,g,manual)
  local w,kind=list.FUEL,s.raceSessionType
  if not w or not (manual and kind==3 or Race.enabled(o.settings,kind))
      or not U.num(s.fuelConsumptionRate,.0001) or not ac.getSession then return end
  local session=ac.getSession(s.currentSessionIndex)
  if not session or not writable(w,w.value) then return end
  local pool=o.settings.history and o.book and o.book.data and o.book.data.startFuel
  local rate,source,n,spread
  if o.settings.history and g and (g.burnN or 0)>=2 and U.num(g.burn,.01) then
    rate,source,n,spread=g.burn,'tyre',g.burnN,g.spread
  elseif pool and (pool.n or 0)>=2 and U.num(pool.rate,.01) then
    rate,source,n,spread=pool.rate,'track',pool.n,pool.spread
  elseif U.num(c.fuelPerLap,.01) then
    rate,source=c.fuelPerLap,'AC'
  elseif o.track and U.num(o.track.length,100,2000000) then
    -- AC often returns zero for fuelPerLap before the green lights.
    -- The current car can provide its own estimate in km per litre.
    local economy=U.num(U.getINI(0,'fuel_cons','FUEL_EVAL','KM_PER_LITER'),.01,200)
    if economy then rate,source=o.track.length*.001*s.fuelConsumptionRate/economy,'model' end
  end
  local cap=math.min(w.max,U.num(c.maxFuel,1) or w.max)
  if not U.num(rate,.001,cap) then return end
  local timed=kind~=3 or s.isTimedRace or session.isTimedRace
  local laps=U.num(session.laps,1,9999)
  local pace,ms
  if timed then
    if not U.num(session.durationMinutes,.1,1440) then return end
    ms=session.durationMinutes*60000
    pace=lapTime(o,c,pool,g)
    if not pace then return end
    if kind==3 then
      laps=math.floor(ms/pace)+1+(session.hasAdditionalLap and 1 or 0)
    else
      laps=Race.timedLaps(s,ms,pace)
    end
  end
  if not laps then return end
  local reserve,fraction=Race.reserve(o.settings,laps,n,spread)
  local need=math.ceil((laps+reserve)*rate-.00001)
  local want,high
  if w.itemValues and #w.itemValues>0 then
    for _,v in ipairs(w.itemValues) do
      if v<=cap and v>=w.min then
        if not high or v>high then high=v end
        if v>=need and (not want or v<want) then want=v end
      end
    end
  else
    high=w.min+math.floor((cap-w.min)/w.step)*w.step
    want=math.min(high,w.min+math.max(0,math.ceil((need-w.min)/w.step))*w.step)
  end
  want=want or high
  if not want or not writable(w,want) or want<=0 or w.value>cap then return end
  -- Respect the legacy manual race load when no personal data exists.
  if kind==3 and not o.settings.adaptiveFuel and not n then want=math.max(w.value,want) end
  return {want=want,was=w.value,need=need,rate=rate,laps=laps,timed=timed,source=source,n=n,
    reserve=reserve,fraction=fraction,spread=spread,pace=pace,duration=ms,
    estimatedPace=pace and pace==o.lapEstimate,short=want<need}
end
M.fill=fill
local function edits(list,v)
  local a={}
  for k,n in pairs(v) do
    local s=list[k]
    if s and n~=s.value and category(k)~=7 and writable(s,n) then
      a[#a+1]={k=k,was=s.value,want=n,compound=k=='COMPOUND' or nil,refuel=k=='FUEL' or nil}
    end
  end
  table.sort(a,function(x,y)
    if x.k=='COMPOUND' or y.k=='COMPOUND' then return x.k=='COMPOUND' and y.k~='COMPOUND' end
    return x.k<y.k
  end)
  return a
end
local labels={'Углы колёс','Давление','Электроника и тормоза','Подвеска','Аэродинамика','Трансмиссия','Другие','Двигатель','Топливо'}
local function tyreLabel(idx,code)
  local ok,long=pcall(ac.getTyresLongName,0,idx)
  if not ok or type(long)~='string' then return code end
  local name=long:gsub('%s*%([^()]*%)%s*$',''):gsub('^Slick%s+','')
  if #name>0 and #name<=16 and name~='-' and name~='?' then return name end
  return code
end
local function summary(a)
  local changed,groups,pressures={}, {},0
  for _,e in ipairs(a) do
    if e.k~='COMPOUND' and e.k~='FUEL' then
      local n=category(e.k)
      if n==2 then pressures=pressures+1 end
      if e.k=='ABS' or e.k=='TRACTION_CONTROL' then
        groups[#groups+1]=(e.k=='ABS' and 'ABS ' or 'TC ')..e.was..' → '..e.want
      else changed[n]=true end
    end
  end
  for i,k in ipairs(labels) do
    if changed[i] then
      groups[#groups+1]=i==2 and ('Давление · '..pressures..(pressures==1 and ' колесо' or ' колеса')) or k
    end
  end
  if #groups>3 then return groups[1]..'   ·   '..groups[2]..'   ·   ещё '..(#groups-2) end
  return #groups>0 and table.concat(groups,'   ·   ') or #a==0 and 'Уже выставлено в AC' or ''
end
local axles={
  {'Развал спереди','CAMBER_LF','CAMBER_RF'},{'Развал сзади','CAMBER_LR','CAMBER_RR'},
  {'Схождение спереди','TOE_OUT_LF','TOE_OUT_RF'},{'Схождение сзади','TOE_OUT_LR','TOE_OUT_RR'},
  {'Схождение спереди','TOE_LF','TOE_RF'},{'Схождение сзади','TOE_LR','TOE_RR'},
  {'Передний стабилизатор','ARB_FRONT'},{'Задний стабилизатор','ARB_REAR'}
}
local function priorTest(trials,key,n,second,n2)
  for _,r in ipairs(trials or {}) do
    if #r.changes==(second and 2 or 1) then
      local found=0
      for _,e in ipairs(r.changes) do
        if e.k==key and e.want==n or second and e.k==second and e.want==n2 then found=found+1 end
      end
      if found==#r.changes then return r end
    end
  end
end
local function click(w,n)
  local k=w.displayMultiplier
  if w.units=='deg' and U.num(k,.0001,100) then
    return fmt('%.2f°',n*k):gsub('0°$','°'):gsub('%.',',')
  end
  return fmt('%g',n)
end

M.summary=summary
local function trial(a,list,ref,axis,direction)
  local k,j=axis[2],axis[3]
  local w=list[k]
  local z=list[j]
  local old=ref.values[k]
  if not w or not old or not U.num(w.step,1) or j and (not z or z.step~=w.step or
    ref.values[j]~=old or z.units~=w.units or z.displayMultiplier~=w.displayMultiplier) then return end
  local n=old+direction*w.step
  if not writable(w,n) or j and not writable(z,n) then return end
  local history=priorTest(ref.trials,k,n,j,n)
  if history and history.pairs>=3 then return end
  local v={}
  for key,x in pairs(ref.values) do v[key]=x end
  v[k]=n
  if j then v[j]=n end
  local nPrior=history and history.pairs or 0
  if a.fuel then v.FUEL=a.fuel.want end
  local test={fuel=a.fuel,title=axis[1]..'   '..click(w,old)..' → '..click(w,n),
    note=(j and 'На обоих колёсах' or 'Один шаг')..'   ·   '..nPrior..'/3 пар   ·   база '..U.time(ref.ms),
    edits=edits(list,v),code=a.code,psi=a.psi,idx=a.idx,trial=true,
    detail=(direction>0 and 'Шаг +1' or 'Шаг −1')..'   ·   остальное как в серии',sign=direction}
  return test
end
local function addTests(a,list,ref)
  for _,axis in ipairs(axles) do
    local add,sub=trial(a,list,ref,axis,1),trial(a,list,ref,axis,-1)
    if add or sub then
      a.groups[#a.groups+1]={up=add,down=sub}
    end
  end
end
function M.build(o,s,c,list,manual)
  local current=U.num(c.compoundIndex,0,255)
  local code=U.tyre(0,current) or '—'
  if not current or list.COMPOUND and list.COMPOUND.value~=current then return end
  local idx,label,g=compound(o,s,list,current,code,manual)
  local ref=g and g.preset
  local t=targets(o,idx,label)
  local v,pressures,source={},{},{}
  local held=type(manual)=='table' and manual or {}
  local exact=ref and ref.n>=3
  local base=ref and (exact and ref.values or ref.common)
  local blocked={}
  local function family(k)
    local n=category(k)
    -- A read-only click on one side must not make the axle asymmetric.
    if n==1 or n==4 then return (k:gsub('_([LR])([FR])$','_%2')) end
    if n==6 then return 'drivetrain' end
    return k
  end
  if base and not exact then
    for k in pairs(ref.values) do
      if base[k]==nil then blocked[family(k)]=true end
    end
  end
  for k,n in pairs(base or {}) do
    local w=list[k]
    if k~='FUEL' and k~='COMPOUND' and (not w or w.value~=n and
        (category(k)==7 or held[k] or not writable(w,n))) then
      blocked[family(k)]=true;exact=false
    end
  end
  local compatible=exact
  for k,n in pairs(base or {}) do
    if k~='FUEL' and not blocked[family(k)] then v[k]=n end
  end
  v.COMPOUND=idx
  for i=1,4 do
    local key='PRESSURE_'..keys[i]
    local n,origin=psi(o,g,t,list,i,idx,base)
    if held[key] and list[key] then n,origin=list[key].value,nil end
    if origin then source[origin]=true end
    if n then v[key]=n end
    pressures[i]=n and fmt('%g',n) or '—'
    if exact and ref.values[key]~=n then exact=false end
  end
  local fuel=not held.FUEL and fill(o,s,c,list,g) or nil
  if fuel then v.FUEL=fuel.want end
  local changes=edits(list,v)
  local a={idx=idx,code=label,edits=changes,psi=table.concat(pressures,' / '),
    groups={},detail=summary(changes),preset=ref,fuel=fuel,manual=manual~=nil and manual~=false,
    partial=next(blocked)~=nil}
  if compatible then
    a.title='Личная серия  ·  '..U.time(ref.ms)
    a.note=fmt('Медиана за %d кр.   ·   разброс %.2f с',ref.n,ref.mad*.001)
    if not exact then
      a.note=fmt('Серия %d кр.   ·   PSI уточнены по прогреву',ref.n)
    elseif ref.advantage then
      a.note=fmt('%s   ·   быстрее на %.2f с   ·   пар %d',ref.advantage.family,ref.advantage.delta*.001,ref.advantage.pairs)
    end
  elseif base and ref.n<3 then
    a.title='Настройки по чистым кругам'
    a.note=fmt('Кругов %d   ·   лучший %s   ·   PSI по прогреву',ref.eligible,U.time(g.fast and g.fast.ms or ref.best))
  elseif base then
    a.title='Доступная часть серии'
    a.note='Недоступные параметры сохранены'
  elseif source.measured then
    a.title='Давление по твоим замерам'
    a.note='По каждому колесу   ·   сверю после прогрева'
  elseif source.provisional then
    a.title='Первая поправка давления'
    a.note='Два близких замера   ·   не больше одного шага'
  elseif source.estimated then
    a.title='Стартовая оценка по осям'
    a.note='Та же машина на другой трассе   ·   сверю после прогрева'
  else
    a.title=source.factory and #changes>0 and 'Штатное давление состава' or 'Старт с текущими настройками'
    if not o.settings.history then a.note='История выключена   ·   сверю PSI после прогрева'
    elseif ref and ref.n<3 then a.note=fmt('В лучшей серии %d/3 чистых кругов',ref.n)
    elseif ref then a.note='Часть параметров серии недоступна в AC'
    else a.note='Начальная база   ·   сверю PSI после прогрева' end
    if t and t[1] and t[3] then
      local goal=t[1]==t[3] and fmt('%g PSI',t[1]) or fmt('%g перед  /  %g зад, PSI',t[1],t[3])
      a.detail='Цель на ходу   '..goal
    end
  end
  a.tyreName=tyreLabel(idx,label)
  a.tcMax=U.num(c.tractionControlModes,1,256) or list.TRACTION_CONTROL and U.num(list.TRACTION_CONTROL.max,1,256)
  a.absMax=U.num(c.absModes,1,256) or list.ABS and U.num(list.ABS.max,1,256)
  a.tc=v.TRACTION_CONTROL or list.TRACTION_CONTROL and list.TRACTION_CONTROL.value
  a.abs=v.ABS or list.ABS and list.ABS.value
  if idx~=current then
    a.detail=tyreLabel(current,code)..' → '..a.tyreName..(a.detail~='' and '   ·   '..a.detail or '')
  end
  if exact and not manual and s.raceSessionType==1 and o.settings.setupTrials~=false and o.settings.telemetry~=false
    and o.settings.history and U.num(s.rainWetness,0,.05) and (s.rainIntensity or 0)<.01
    and (s.rainWater or 0)<.025 then addTests(a,list,ref) end
  if fuel then
    if fuel.short then
      a.title=s.raceSessionType==2 and 'Бака на всю сессию не хватит' or 'Потребуется дозаправка'
    elseif #changes>0 and not compatible then
      a.title=a.tyreName..'  ·  топливо до финиша'
    end
    if not g or not g.preset then
      if fuel.estimatedPace then a.note='Оценка темпа по трассе и машине'
      elseif fuel.source=='model' or fuel.source=='AC' then a.note='Первая оценка  ·  уточню по твоему темпу'
      elseif fuel.source=='track' then a.note='Расход на этой трассе по доступным составам' end
    end
  elseif Race.enabled(o.settings,s.raceSessionType) and s.fuelConsumptionRate~=0
      and list.FUEL and not list.FUEL.readOnly and not held.FUEL then
    a.fuelUnknown=true
  end
  return a
end
return M

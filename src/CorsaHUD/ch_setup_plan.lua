-- Plans are previews. All writes, including compound changes, go through
-- the checked garage transaction only after a visible, accepted offer.
local U=require('ch_utils')
local Pressure=require('ch_pressure')
local Profile=require('ch_profiles')
local Book=require('ch_book')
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
  if k:find('PRESSURE') or k=='COMPOUND' then return 2 end
  if k=='ABS' or k:find('TRACTION') or k:find('BRAKE') or k:find('BIAS') or k:find('^ERS') or k:find('TURBO')
      or k:find('^MGU') or k=='ENGINE_LIMITER' then return 3 end
  if k:find('SPRING') or k:find('DAMP') or k:find('ROD') or k:find('PACKER') or k:find('ARB') or k:find('BUMP_STOP') then return 4 end
  if k:find('WING') or k:find('AERO') or k:find('SPLITTER') then return 5 end
  if k:find('GEAR') or k:find('RATIO') or k:find('DIFF') then return 6 end
  return 7
end
M.category=category
local function preference(g,b)
  if not g or not g.preset then return false end
  -- No compound decisions from one lucky lap. With a sparse record we
  -- can still offer a measured pressure baseline for an untried tyre.
  local x=g.preset
  if x.n<3 then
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
  local g=o.settings.history and Book.select(o,current,code) or nil
  local b=o.book
  if not b or not b.data or manual or not list.COMPOUND or list.COMPOUND.value~=current
    or not o.settings.history or o.settings.tryCompound==false or s.raceSessionType~=1
    or not U.num(s.rainWetness,0,.05) or (s.rainIntensity or 0)>.01 or (s.rainWater or 0)>.025
    or not Tyres.dry(current,code) then return current,code,g end
  local best
  for _,v in pairs(b.data.tyres) do
    if v.index~=current and writable(list.COMPOUND,v.index) and preference(v,g)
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
local function edits(list,v)
  local a={}
  for k,n in pairs(v) do
    local s=list[k]
    if s and n~=s.value and k~='FUEL' and category(k)<7 and writable(s,n) then
      a[#a+1]={k=k,was=s.value,want=n,compound=k=='COMPOUND' or nil}
    end
  end
  table.sort(a,function(x,y)
    if x.k=='COMPOUND' or y.k=='COMPOUND' then return x.k=='COMPOUND' and y.k~='COMPOUND' end
    return x.k<y.k
  end)
  return a
end
local labels={'Углы колёс','Давление','Электроника и тормоза','Подвеска','Аэродинамика','Трансмиссия'}
local function summary(a)
  local changed,groups,pressures={}, {},0
  for _,e in ipairs(a) do
    if e.k~='COMPOUND' then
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
  local test={title=axis[1]..'   '..click(w,old)..' → '..click(w,n),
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
  local exact=ref and ref.n>=3
  if ref then
    for k,n in pairs(ref.values) do
      local w=list[k]
      if not w or w.value~=n and (category(k)==7 or not writable(w,n)) then exact=false end
    end
  end
  -- A model baseline with scarce data may use the driver's pressure
  -- measurements, but must not attribute a fast singleton to geometry.
  local compatible=exact
  if exact then for k,n in pairs(ref.values) do v[k]=n end end
  v.COMPOUND=idx
  for i=1,4 do
    local key='PRESSURE_'..keys[i]
    local n,origin=psi(o,g,t,list,i,idx,compatible and ref.values)
    if origin then source[origin]=true end
    if n then v[key]=n end
    pressures[i]=n and fmt('%g',n) or '—'
    if exact and ref.values[key]~=n then exact=false end
  end
  local changes=edits(list,v)
  local a={idx=idx,code=label,edits=changes,psi=table.concat(pressures,' / '),
    groups={},detail=summary(changes),preset=ref}
  if compatible then
    a.title='Личная серия  ·  '..U.time(ref.ms)
    a.note=fmt('Медиана за %d кр.   ·   разброс %.2f с',ref.n,ref.mad*.001)
    if not exact then
      a.note=fmt('Серия %d кр.   ·   PSI уточнены по прогреву',ref.n)
    elseif ref.advantage then
      a.note=fmt('%s   ·   быстрее на %.2f с   ·   пар %d',ref.advantage.family,ref.advantage.delta*.001,ref.advantage.pairs)
    end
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
  if idx~=current then
    a.detail='Состав '..code..' → '..label..(a.detail~='' and '   ·   '..a.detail or '')
  end
  if exact and s.raceSessionType==1 and o.settings.setupTrials~=false and o.settings.telemetry~=false
    and o.settings.history and U.num(s.rainWetness,0,.05) and (s.rainIntensity or 0)<.01
    and (s.rainWater or 0)<.025 then addTests(a,list,ref) end
  return a
end
return M

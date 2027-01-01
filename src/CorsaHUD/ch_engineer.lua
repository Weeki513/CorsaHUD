-- A proposal, its explicit approval and the real service are separate events.
local Strategy=require('ch_strategy')
local Race=require('ch_race_fuel')
local U=require('ch_utils')
local Notices=require('ch_notices')
local Order=require('ch_order')
local Journal=require('ch_review')
local Pressure=require('ch_pressure')
local E={tap=1,hold=2.5,idle=20}
local min,max,abs,floor,ceil=math.min,math.max,math.abs,math.floor,math.ceil
local clamp=U.clamp
local corners={'ПЛ','ПП','ЗЛ','ЗП'}
local body={'Не трогать','Перед','Зад','Перед и зад','Весь кузов'}
local modes={'Основной','Минимум работ','С запасом','Закрыть без заказа'}
local function wheelIn(mask,i) return floor(mask/2^(i-1))%2==1 end
local function values(o)
  if not o.engineer then o.engineer={cursor=1,ready=false,nextInput=0,nextCheck=0} end
  return o.engineer
end
local function catalogue(o,a)
  if a.tyres then return end
  local list={}
  local current=o.vehicle.compoundIndex
  local function add(j,code,title)
    local id=U.short(code,12)
    if id=='' or id=='-' or id=='?' then return end
    local full=U.short(title or id,21)
    local name=full:upper()
    local wet=name:find('WET',1,true) or name:find('RAIN',1,true) or id=='W'
    local inter=name:find('INTER',1,true) or id=='I'
    list[#list+1]={id=j,code=id,text=full~='' and full or id,wet=wet,inter=inter}
    if j==current then a.current=#list end
    if wet then a.wet=a.wet or #list
    elseif inter then a.inter=a.inter or #list
    elseif name:find('SLICK',1,true) or name:find('DRY',1,true) then a.dry=a.dry or #list end
  end
  -- Only use indices backed by the installed tyre set or the current car.
  local ok=pcall(function()
    local ini=ac.INIConfig.carData(0,'tyres.ini')
    if not ini then return end
    for i=0,31 do
      local key=i==0 and 'FRONT' or 'FRONT_'..i
      local code=ini:get(key,'SHORT_NAME','')
      if not code or code=='' then break end
      local label=ac.getTyresName(0,i)
      if label and label~='' and label~='-' and label~='?' then
        add(i,label,ac.getTyresLongName and ac.getTyresLongName(0,i) or ini:get(key,'NAME',label))
      end
    end
  end)
  if not ok then U.report('engineer','current compound only') end
  if not a.current and current and o.vehicle.compound then add(current,o.vehicle.compound) end
  a.tyres=list;a.index=current
end
local remaining=Strategy.remain
-- Numeric trigger and debounce. Do not construct new plans per update.
local function status(o,a)
  local v,l=o.vehicle,o.laps
  local q=o.damage
  local susp,puncture,worn,damage=q and q.susp~=nil or false,false,false,0
  for i=1,4 do
    local w=v.wheels[i]
    if w.blown then puncture=true end
    if w.worn then worn=true end
    damage=max(damage,v.damage[i] or 0)
  end
  local rem=remaining(o)
  local fuel=rem and rem>0 and l.range and l.range<rem
  local f=o.forecast
  local practice=o.profile.type==1
  local low=l.low
  if o.profile.type==3 and Race.current(o) then
    fuel=f.raceDue
    low=f.urgentFuel
  end
  if practice and f then
    -- A short practice run can start with the stock fuel light already on.
    -- Keep the light and the amber fuel value, but do not interrupt the
    -- out lap with a zero-litre order before the first consumption sample.
    low=f.practiceDue and f.practiceRate and f.practiceTarget and f.arrival
      and not f.noFuel and f.practiceTarget-f.arrival>=.5 or false
    fuel=low
  end
  local wear=f and f.wearDue and not worn and not puncture
  local engine=q and q.engine==1
  local gearbox=q and q.gear==1
  local psi,changes=Strategy.pressure(o,a)
  -- In a race, allow the other corners to complete the same pressure
  -- window before asking for an unscheduled tyre-only stop. An existing
  -- repair or fuel stop can still include the correction immediately.
  if o.profile.type==3 and psi then a.psiSince=a.psiSince or o.t else a.psiSince=nil end
  local pressureMask=a.saved and (changes or 0)*16384 or psi and 128 or 0
  local wet=a.weather and a.weather~=a.current
  local due=l.plan and l.plan==l.lap and l.plan>0
  -- Report major changes immediately via Notices, even if it is better to
  -- finish the last laps. The game can mandate a stop independently (flag 8).
  local called=o.service and o.service[8]
  local bodyDamage=q and q.bm>0
  local worthwhile=Strategy.repair(o,rem)
  local required=l.pitWindow=='OPEN' and f and not f.visitedWindow
  local other=called or puncture or worn or fuel or low or wear or wet or due or required
  if psi and a.psiSince and not (a.saved and a.saved.tyre>0) and not (susp or bodyDamage or engine or gearbox or called or low or puncture)
      and o.t-a.psiSince<15 and (rem or 3)>1.4 then
    pressureMask=0
  end
  a.pressureOnly=psi and not (other or worthwhile and (susp or bodyDamage) or engine or gearbox)
  other=other or psi
  local repair=worthwhile or other
  local mask=(called and 1 or 0)+(puncture and 2 or 0)+(repair and susp and 4 or 0)+(repair and bodyDamage and 8 or 0)
    +(worn and 16 or 0)+((fuel or low) and 32 or 0)+(wear and 64 or 0)+pressureMask
    +(wet and 256 or 0)+(due and 512 or 0)+(q and q.high and 1024 or 0)+(engine and 2048 or 0)+(gearbox and 4096 or 0)+(required and 8192 or 0)
  if o.profile.type==3 and low then mask=mask+4194304 end
  local why=puncture and 'Прокол' or engine and 'Повреждён двигатель' or gearbox and 'Коробка передач' or called and 'Вызов в боксы' or low and 'Мало топлива'
    or wet and 'Смена условий' or worthwhile and susp and 'Подвеска'
    or worthwhile and bodyDamage and (q.pullLow and 'Хуже разгон' or 'Кузов') or worn and 'Износ шин' or fuel and 'Топливо до финиша'
    or wear and 'Износ шин' or required and 'Окно пит-стопа' or psi and 'Давление шин' or due and 'Плановый пит'
  a.reason=why;a.puncture=puncture;a.susp=susp;a.damage=damage;a.psi=psi
  a.repair=repair and (susp or bodyDamage) or false
  a.engine=engine;a.gearbox=gearbox
  a.optional=not other and not engine and not worthwhile or false
  a.urgent=puncture or engine or called or low or (worthwhile and (susp or bodyDamage)) or wet or worn or psi
  a.replace=puncture or worn or wear or wet
  a.needsFuel=low or fuel
  a.dead=(v.engine and v.engine<=0) or (v.gearbox and v.gearbox>=1)
  return mask
end
local stopLap=Strategy.window
local function refreshFuel(o,p)
  local add,unreachable,multi,space=Strategy.fuel(o,p)
  p.need=add;p.unreachable=unreachable;p.multi=multi;p.free=space
  if p.tyresOnly and o.profile.type==1 and not o.engineer.needsFuel then p.need=0 end
  if not p.fuelEdit then p.fuel=p.fuelFloor and max(p.fuelFloor,p.need or 0) or p.need end
  if o.profile.type==1 and o.forecast then
    p.practiceRate=o.forecast.practiceRate
    p.practiceTarget=o.forecast.practiceTarget
    p.arrival=o.forecast.arrival
    p.practiceVisit=o.forecast.visit
  end
  Strategy.evaluate(o,o.engineer,p)

end
local function proposal(o,a,mode)
  local v=o.vehicle
  local p={mode=mode,lap=stopLap(o,a,mode),psi={0,0,0,0},body=1,tyre=0,susp=a.susp and true or false,engine=a.engine and true or false}
  p.cold={}
  for i=1,4 do p.cold[i]=v.wheels[i].static end
  local d=v.damage
  local limit=require('ch_damage').thresholds(o)
  local hurdle=mode==2 and o.profile.type~=1 and limit*1.5 or limit
  local scores=o.damage and o.damage.scores
  local poor=o.damage and o.damage.pullLow
  local front=poor==1 or (d[1] or 0)>=hurdle or scores and scores[1]
  local rear=poor==2 or (d[2] or 0)>=hurdle or scores and scores[2]
  if poor==3 or poor==4 or max(d[3] or 0,d[4] or 0)>=hurdle or scores and (scores[3] or scores[4]) then p.body=5
  elseif front and rear then p.body=4 elseif front then p.body=2 elseif rear then p.body=3 end
  -- Stock AC 1.2x quick pits on 3249 offers a single binary BODY row.
  -- Keep location on the damage diagram; show the actual work before approval.
  if Order.supported(o.profile.type) and p.body>1 then p.body=5 end
  -- An amber corner alone must not call the driver in. In practice, fix
  -- even minor lasting suspension damage when already stopping for work.
  if o.profile.type==1 and mode~=2 and (p.body>1 or p.engine or a.needsFuel or a.replace or a.psi) then
    for i=1,4 do
      if (v.wheels[i].susp or 0)>.001 then p.susp=true;break end
    end
  end
  if mode==4 then
    p.lap=nil;p.susp=false;p.engine=false;p.body=1;p.fuel=0;p.fuelEdit=true
    return p
  end
  if a.pressureOnly and o.profile.type==1 and mode~=3 then
    p.tyresOnly=true
  end
  if mode==2 and o.profile.type==1 and not a.needsFuel and (p.body>1 or p.susp or p.engine or a.replace) then
    p.fuel=0;p.fuelEdit=true
  end
  refreshFuel(o,p)
  p.tyre=Strategy.serviceSet(o,a,p)
  if a.optional and not a.urgent and not o.laps.plan then p.lap=nil end
  Strategy.pressures(o,a,p)
  if p.tyre==a.current and o.stint then
    local miss=0
    for i=1,4 do
      local w=v.wheels[i]
      local q=Pressure.service(o.stint[i],w)
      if q and q.delta and q.measured and q.error and w.target and w.static and abs(q.error)>miss then
        miss=abs(q.error)
        p.pressureNote=string.format('%s  %.1f из %g PSI  ·  старт %g → %g',corners[i],q.measured,w.target,w.static,w.static+q.delta)
      end
    end
  end
  refreshFuel(o,p)
  return p
end
local function copy(p)
  local d={}
  for k,v in pairs(p) do d[k]=v end
  d.psi={unpack(p.psi)}
  return d
end
-- Revising the main plan must not silently trade existing approved
-- work for a set of tyres, or erase a driver's manual clicks when a
-- repair is added later. An alternative is deliberately a fresh draft.
local function combine(o,a,p)
  local accepted=a.saved
  if not accepted or p.mode~=1 or not (o.profile.type==3 or a.psi or accepted.manualPSI) then return end
  if accepted.lap and o.laps.lap and accepted.lap<o.laps.lap then return end
  if a.psi or o.profile.type==3 then
    if (accepted.fuel or 0)>0 and (o.profile.type==1 or accepted.manualFuel or accepted.byDriver) then
      p.fuelFloor=accepted.fuel
    end
    if o.profile.type==3 and accepted.tyre>0 and not a.weather then
      if p.tyre==0 then p.tyre=accepted.tyre end
      if p.tyre==accepted.tyre then
        for i=1,4 do
          if p.psi[i]==0 then p.psi[i]=accepted.psi[i] end
        end
      end
    end
    p.body=max(p.body,accepted.body)
    p.engine=p.engine or accepted.engine;p.susp=p.susp or accepted.susp
  end
  if accepted.manualPSI and accepted.tyre>0 and (p.tyre==0 or p.tyre==accepted.tyre) then
    p.tyre=accepted.tyre;p.manualPSI=accepted.manualPSI
    for i=1,4 do
      if wheelIn(p.manualPSI,i) then p.psi[i]=accepted.psi[i] end
    end
    p.pressureNote=nil
  end
  refreshFuel(o,p)
end
local function compose(o,a,mode)
  catalogue(o,a)
  a.mask=status(o,a)
  a.plan=proposal(o,a,mode)
  combine(o,a,a.plan)
  a.stint=o.stint
  a.mode=mode
  a.edited=false
  a.pressureRevision=o.stint and o.stint.revision
end
local function show(o,a,screen)
  if screen=='offer' then Journal.note(o,a,'offer') end
  a.empty=nil;a.editHint=nil
  a.revisionTitle=nil;a.screen=screen;a.cursor=1;a.ready=false;a.repeatAt=nil;a.folded=nil
  a.expires=o.t+(screen=='saved' and 6 or E.idle)
end
function E.open(o,screen)
  local a=values(o)
  if a.dead then return end
  if not screen and a.folded and a.plan then
    local cursor=a.cursor
    if not a.edited and not a.saved and not a.revisionTitle and o.stint and a.pressureRevision~=o.stint.revision then
      compose(o,a,a.mode)
    end
    if a.plan.lap and o.laps.lap and a.plan.lap<o.laps.lap then
      a.plan.lap=(o.laps.total and o.laps.lap<o.laps.total) and o.laps.lap or nil
    end
    refreshFuel(o,a.plan)
    show(o,a,'edit');a.cursor=cursor
    return
  end
  if a.saved and screen~='offer' and not (o.profile.type==1 and o.forecast and o.forecast.practiceDue and
    (a.saved.practiceVisit~=o.forecast.visit or (a.saved.fuel or 0)==0)) then
    a.plan=copy(a.saved);a.mode=a.plan.mode
    if a.plan.lap and o.laps.lap then a.plan.lap=max(a.plan.lap,o.laps.lap) end
    refreshFuel(o,a.plan)
  else compose(o,a,1) end
  a.stint=o.stint
  if not screen and not a.saved then Journal.note(o,a,'draft') end
  show(o,a,screen or 'edit')
  if o.profile.type==1 and a.needsFuel and not a.plan.fuel and a.screen=='offer' then
    a.screen='edit';a.cursor=3
  end
  if o.profile.type==1 and a.screen=='edit' and a.plan.tyre==0 and not a.plan.susp and a.plan.body==1 and not a.plan.engine then a.cursor=3 end
end
function E.close(o)
  local a=o.engineer
  if a then
    a.screen=nil;a.expires=nil;a.ready=false;a.pressed=nil;a.repeatAt=nil
    a.folded=nil;a.wake=nil;a.fired=nil
  end
end
local function sameWork(u,v)
  if not u or not v then return false end
  if u.mode==4 or v.mode==4 then return u.mode==v.mode end
  if (u.fuel or 0)~=(v.fuel or 0) or u.lap~=v.lap or u.tyre~=v.tyre or u.body~=v.body
      or u.susp~=v.susp or u.engine~=v.engine then return false end
  for i=1,4 do if u.psi[i]~=v.psi[i] then return false end end
  return true
end
function E.alternative(o,dir)
  local a=values(o)
  catalogue(o,a)
  a.mask=status(o,a)
  local plans={}
  for i=1,3 do
    local p=proposal(o,a,i)
    local unique=i==1 or (p.fuel or 0)>0 or p.tyre>0 or p.body>1 or p.engine or p.susp
    for j=1,i-1 do if sameWork(p,plans[j]) then unique=false end end
    if unique then plans[i]=p end
  end
  -- Only cycle through plans which change at least one real item. Closing
  -- leaves the previous accepted order intact and never sends an empty plan.
  plans[4]=proposal(o,a,4)
  local mode=a.mode
  for i=1,4 do
    mode=(mode-1+(dir or 1))%4+1
    if plans[mode] and not sameWork(plans[mode],a.plan) then break end
  end
  a.plan=plans[mode] or plans[1];a.mode=a.plan.mode;a.stint=o.stint;a.edited=false
  a.pressureRevision=o.stint and o.stint.revision
  if a.mode~=4 then Journal.note(o,a,'alternative') end
  show(o,a,'edit')
end
function E.confirm(o)
  local a=values(o)
  if o.order and o.order.active then return end
  if not a.screen or a.screen=='saved' then E.open(o);return end
  if a.mode==4 then Journal.note(o,a,'dismissed');E.close(o);return end
  local p=a.plan
  if p.lap and o.laps.lap and p.lap<o.laps.lap then
    compose(o,a,a.mode);show(o,a,'edit');return
  end
  if a.dead then E.close(o);return end
  if o.profile.type==3 and not p.retract and not p.fuelEdit and p.mode~=3 and (p.fuel or 0)>0 then
    local shown=p.fuel
    refreshFuel(o,p)
    if p.fuel~=shown then
      if p.fuel==0 and p.tyre==0 and p.body==1 and not p.susp and not p.engine then
        E.close(o)
      else show(o,a,'edit') end
      return
    end
  end
  if a.needsFuel and (not p.fuel or p.fuel==0) and not p.fuelEdit and o.profile.type==1 then
    refreshFuel(o,p)
    show(o,a,'edit');a.cursor=3;a.empty=not p.fuel or p.fuel==0
    return
  end
  if p.retract then
    -- A plan can go stale even while the driver holds R3. Never withdraw
    -- the existing order on a stale forecast or after another intervention.
    local f=o.forecast
    if Race.current(o) and f.surplus and f.rate and f.surplus>=Race.releaseMargin(o)*f.rate
        and not f.raceDue and Order.recall(o,a.saved) then
      Journal.note(o,a,'withdraw');E.close(o);return
    end
    E.close(o);E.open(o);return
  end
  if (p.fuel or 0)<=0 and p.tyre==0 and p.body==1 and not p.susp and not p.engine then
    -- Keep an empty draft editable. In particular do not displace the last
    -- verified request in the native menu with a spurious "saved" state.
    show(o,a,'edit');a.cursor=3;a.empty=true
    return
  end
  a.empty=nil
  a.saved=copy(p);a.saved.byDriver=a.edited or a.mode~=1;a.acceptedAt=o.t;a.drift=nil;a.driftShown=nil
  -- Re-opening an accepted order must display the exact approved amount.
  a.saved.fuelEdit=true
  local endLap=o.timed and o.forecast and o.forecast.endLap or o.laps.total
  if o.profile.type==3 and p.lap and endLap and p.lap<endLap then
    o.laps.plan=p.lap;o.laps.nextLabel=0;o.nextVehicle=0
  end
  a.mask=status(o,a)
  a.edited=false
  show(o,a,'saved')
  Journal.note(o,a,'approved')
  Order.submit(o,a,a.saved)
end
function E.move(o,dx,dy)
  local a=values(o)
  if not a.screen then return end
  if a.screen=='saved' then E.open(o) end
  if a.plan and a.plan.retract then E.close(o);E.open(o) end
  a.revisionTitle=nil;a.screen='edit';a.expires=o.t+E.idle;a.editHint=nil
  local p=a.plan
  if dy~=0 then
    a.cursor=(a.cursor-1+dy)%#E.labels+1
    return
  end
  local r=a.cursor
  if r==1 then E.alternative(o,dx);return end
  if p.mode==4 then
    -- Navigating away from "close" must not silently discard inputs.
    compose(o,a,1);p=a.plan
  end
  a.edited=true;a.summaryPlan=nil
  a.empty=nil
  local last=o.timed and o.forecast and o.forecast.endLap or o.laps.total
  if r==2 and last and o.laps.lap and last>o.laps.lap then
    p.lap=clamp((p.lap or o.laps.lap)+dx,o.laps.lap,last-1)
    refreshFuel(o,p)
  elseif r==3 and o.vehicle.tank and o.vehicle.fuel then
    p.fuel=clamp((p.fuel or 0)+dx,0,p.free or floor(o.vehicle.tank))
    p.fuelEdit=true;p.manualFuel=true
  elseif r==4 then
    p.tyre=(p.tyre+dx)%(#a.tyres+1);p.autoSet=nil;p.manualPSI=nil
    p.pressureNote=nil
    for i=1,4 do p.psi[i]=0 end
    Strategy.pressures(o,a,p)
  elseif r>=5 and r<=8 then
    local i=r-4
    if p.tyre==0 and (not a.current or not a.tyres[a.current]) then
      a.editHint='Выбери доступный состав в строке «Шины»';return
    end
    local ok,hint=Pressure.available(o)
    if not ok then a.editHint=hint;return end
    local grid=Pressure.limits(o)[i]
    local base=o.vehicle.wheels[i].static
    local n=p.psi[i]+dx*(grid and grid.step or 1)
    ok,hint=Pressure.check(grid,base,n)
    if not ok then a.editHint=hint;return end
    -- Changing pressure requires fresh tyres in AC. The first click is
    -- already the requested correction, not a separate arming gesture.
    if p.tyre==0 then p.tyre=a.current;p.autoSet=true end
    p.psi[i]=n;p.pressureNote=nil
    if not wheelIn(p.manualPSI or 0,i) then p.manualPSI=(p.manualPSI or 0)+2^(i-1) end
    if p.autoSet and n==0 then
      for j=1,4 do if p.psi[j]~=0 then return end end
      p.tyre=0;p.autoSet=nil;p.manualPSI=nil
    end
  elseif r==9 then
    if Order.supported(o.profile.type) then p.body=p.body==1 and 5 or 1
    else p.body=(p.body-1+dx)%#body+1 end
  elseif r==10 then p.susp=not p.susp
  elseif r==11 then p.engine=not p.engine end
end
E.labels={'Работы','В конце круга','Долить','Шины','Δ PSI · ПЛ','Δ PSI · ПП','Δ PSI · ЗЛ','Δ PSI · ЗП','Кузов','Подвеска','Двигатель'}
function E.value(a,i)
  local p=a.plan
  if i==1 then
    if p.mode==4 then return modes[4] end
    local work={}
    if (p.fuel or 0)>0 then work[#work+1]='Топливо' end
    if p.tyre>0 then work[#work+1]='Шины' end
    if p.susp or p.engine or p.body>1 then work[#work+1]='Ремонт' end
    return #work>0 and table.concat(work,' + ') or 'Выбрать работы'
  end
  if p.mode==4 then return '—' end
  if i==2 then return p.lap and tostring(p.lap) or 'Ближайший въезд' end
  if i==3 then return p.fuel and (p.fuel>0 and '+'..p.fuel..' л' or 'Без дозаправки') or 'Нет прогноза' end
  if i==4 then return p.tyre>0 and a.tyres[p.tyre].text or 'Оставить' end
  if i<=8 then
    local k=i-4
    local base=p.cold and p.cold[k]
    if not base then return 'Нет данных' end
    local n=p.psi[k]
    if n==0 then return string.format('%g PSI',base) end
    return string.format('%+d   ·   %g PSI',n,base+n)
  end
  if i==9 then return body[p.body] end
  if i==11 then return p.engine and 'Ремонт' or 'Не трогать' end
  return p.susp and 'Ремонт' or 'Не трогать'
end
function E.summary(a)
  local p=a.plan
  if a.summaryPlan==p and a.summaryFuel==p.fuel then return a.summaryMain,a.summaryPsi,a.summaryRest end
  local lines={}
  local fuel=p.fuel and p.fuel>0 and '+'..p.fuel..' л'
  if fuel then lines[#lines+1]=fuel end
  if p.tyre>0 then lines[#lines+1]='Шины '..a.tyres[p.tyre].code end
  if p.tyre==0 and fuel then lines[#lines+1]='Шины оставить' end
  if p.body>1 then lines[#lines+1]=p.body==5 and body[5] or 'Кузов · '..body[p.body] end
  if p.susp then lines[#lines+1]='Подвеска' end
  if p.engine then lines[#lines+1]='Двигатель' end
  local psi={}
  for i=1,4 do
    if p.psi[i]~=0 then psi[#psi+1]=corners[i]..string.format(' %+d',p.psi[i]) end
  end
  if #lines==0 then lines[1]='Без дополнительных работ' end
  a.summaryPlan=p;a.summaryFuel=p.fuel
  local n=#lines
  local split=n>3 or n==3 and #table.concat(lines,'   /   ')>55
  local at=split and (n>3 and 2 or 1) or n
  a.summaryMain=table.concat(lines,'   /   ',1,at)
  a.summaryRest=split and table.concat(lines,'  /  ',at+1) or nil
  a.summaryPsi=#psi>0 and 'Δ PSI   '..table.concat(psi,'   ') or nil
  return a.summaryMain,a.summaryPsi,a.summaryRest
end
function E.caution(o,a)
  local p=a.plan
  if a.mode==4 then return 'Закрыть без изменения принятого плана' end
  if a.editHint then return a.editHint end
  if a.screen=='edit' and a.cursor>=5 and a.cursor<=8 then
    local i=a.cursor-4
    local w=o.vehicle.wheels[i]
    local grid=Pressure.limits(o)[i]
    if not grid or not w.static then return 'Нет данных о шаге или стартовом PSI' end
    if p.tyre==0 then
      local tyre=a.current and a.tyres[a.current]
      if not tyre then return 'Выбери состав в строке «Шины»' end
      return string.format('← →  Новый комплект %s  ·  шаг %g PSI',tyre.code,grid.step)
    end
    return string.format('%s  ·  холодное %g → %g PSI  ·  шаг %g',corners[i],w.static,w.static+p.psi[i],grid.step)
  end
  if a.empty and a.screen=='edit' then return 'Выбери литры ← → или работы  ·  Заказ не менялся' end
  if a.dead then return o.power or 'Отказ силового агрегата' end
  if o.laps.pitWindow=='CLOSED' then return 'Окно пит-стопа закрыто' end
  if p.windowMiss then return 'Проверь обязательное окно остановки' end
  if p.unreachable then return 'До этого круга топлива не хватит' end
  if a.puncture and p.tyre==0 then return 'Прокол · выбери замену шин' end
  if p.need and (p.fuel or 0)<p.need then
    if o.profile.type==1 then return string.format('Долив вручную  ·  по расчёту нужно +%d л',p.need) end
    return 'Дозаправки до финиша не хватит'
  end
  if p.fuel and p.free and p.fuel>p.free then return 'Столько топлива не поместится' end
  if p.multi then return 'По прогнозу потребуется ещё одна остановка' end
  if a.susp and not p.susp then return 'Подвеска останется повреждённой' end
  if o.laps.pitWindow=='WAIT' then return 'Окно пит-стопа ещё не открыто' end
  if a.gearbox then return 'Отдельной команды ремонта КПП нет' end
  if p.pressureNote then return p.pressureNote end
  if p.practiceRate and p.fuel and p.fuel>0 then
    if p.arrival and p.practiceTarget then
      if p.arrival==0 and not p.fuelEdit then return 'Риск не доехать  ·  В боксы при первой возможности' end
      return string.format('В боксе ≈%.1f л  ·  после ≈%.1f  ·  цель %g л',p.arrival,p.arrival+p.fuel,p.practiceTarget)
    end
  end
  if a.optional and not p.lap then return 'При следующей остановке  ·  Без срочного пита' end
  if o.profile.type==1 then
    if a.needsFuel and not p.need then return 'Нет замера  ·  Укажи литры в строке «Долить»' end
    return 'Practice  ·  Работы при заезде в свой бокс'
  end
  if o.profile.type~=3 then return 'Только рекомендации  ·  Проверь гараж' end
  if p.estimate then return 'По времени  ·  Круг финиша оценочный' end
  if not p.need and o.vehicle.fuel then return 'Расход до финиша пока неизвестен' end
  if p.cost and p.lap then return string.format('Потеря на остановке  ·  около %.0f с',p.cost) end
end
local function weather(o,s,a)
  local wet=U.num(s.rainWetness,0,1)
  local rain=U.num(s.rainIntensity,0,1)
  local water=U.num(s.rainWater,0,1)
  local choice
  if wet and wet>=.62 and ((water and water>.12) or (rain and rain>.18)) then
    choice=a.wet or a.inter
  elseif wet and wet>=.35 and rain and rain>.06 then choice=a.inter
  elseif wet and wet<.06 and rain and rain<.01 and water and water<.025
    and a.current and (a.current==a.wet or a.current==a.inter) then choice=a.dry end
  if choice~=a.pendingWeather then
    a.pendingWeather=choice;a.weatherSince=o.t;a.weather=nil
  elseif choice and o.t-a.weatherSince>=12 then a.weather=choice end
end
local pads={4,0,1,2,3,5,6,7}
local function controls(o,a)
  if not ac.isGamepadButtonPressed or not ac.GamepadButton or not ac.getGamepadAxisValue or not ac.GamepadAxis then return end
  local uiState=ac.getUI()
  if uiState.uiHidden or uiState.appsHidden or uiState.wantCaptureKeyboard then
    a.pressed=nil;a.wake=nil;a.fired=nil;a.locked=true;a.ready=false;return
  end
  local id=a.pad
  local down=id and ac.isGamepadButtonPressed(id,ac.GamepadButton.RightThumb)
  if not id then
    for i=1,#pads do
      if ac.isGamepadButtonPressed(pads[i],ac.GamepadButton.RightThumb) then
        id=pads[i];down=true;a.pad=id;break
      end
    end
  end
  if o.garageR3 then
    o.garageR3=down or nil;a.locked=true;a.pressed=nil;a.ready=false
    return
  end
  if a.locked then
    if not down then a.locked=false end
    return
  end
  if down or a.pressed then
    local now=os.preciseClock()
    if not a.pressed then
      a.wake=not a.screen or a.screen=='saved'
      if a.wake then E.open(o) end
      a.pressed=now;a.fired=false;a.wasOpen=a.screen
    end
    local held=now-a.pressed
    a.expires=o.t+E.idle
    if not a.fired and a.screen and a.wasOpen==a.screen and held>=E.hold then
      -- Fire once at threshold, including when the first sample over it is release.
      E.alternative(o,1)
      a.fired=true
    end
    if not down then
      local accept=not a.wake and not a.fired and a.wasOpen==a.screen and held<E.tap
      a.pressed=nil;a.fired=nil;a.wake=nil;a.ready=false;a.repeatAt=nil
      if accept then E.confirm(o) end
    end
    return
  end
  if not a.screen or a.screen=='saved' then return end
  -- Stick motion cannot open a hidden window or accept a plan. Require neutral
  -- before the first edit and on every change of direction.
  local ids=ac.GamepadAxis
  local x,y=0,0
  if id then
    x=ac.getGamepadAxisValue(id,ids.RightThumbX) or 0
    y=ac.getGamepadAxisValue(id,ids.RightThumbY) or 0
  else
    for i=1,#pads do
      x=ac.getGamepadAxisValue(pads[i],ids.RightThumbX) or 0
      y=ac.getGamepadAxisValue(pads[i],ids.RightThumbY) or 0
      if max(abs(x),abs(y))>.64 then
        if a.ready then a.pad=pads[i] end
        break
      end
    end
  end
  local strength=max(abs(x),abs(y))
  if strength<.3 then a.ready=true;a.repeatAt=nil;return end
  if strength<.64 or abs(abs(x)-abs(y))<.12 then return end
  if o.settings.invertStick then y=-y end
  local dx,dy=0,0
  if abs(y)>abs(x) then dy=y>0 and -1 or 1 else dx=x>0 and 1 or -1 end
  if not a.ready and (not a.repeatAt or dx~=a.dx or dy~=a.dy or o.t<a.repeatAt) then return end
  local delay=a.ready and .48 or .145
  E.move(o,dx,dy)
  a.dx=dx;a.dy=dy;a.ready=false
  if dx~=0 and (a.cursor==2 or a.cursor==3) then a.repeatAt=o.t+delay else a.repeatAt=nil end
end
local function newIssue(now,prior)
  if now==0 or now==prior then return false end
  while now>0 do
    if now%2==1 and prior%2==0 then return true end
    now=floor(now*.5);prior=floor(prior*.5)
  end
  return false
end
function E.reset(o)
  if o.engineer and o.engineer.saved and o.laps and o.laps.plan==o.engineer.saved.lap then
    o.laps.plan=nil;o.laps.nextLabel=0
  end
  o.engineer=nil
end
function E.available(o)
  return o.settings.engineer and o.started and not o.finished and not o.online and o.vehicle.driver
    and Order.supported(o.profile.type)
end
function E.update(o,s,slow)
  if not E.available(o) then
    if o.engineer then E.reset(o) end
    return
  end
  local a=values(o)
  local t,v=o.t,o.vehicle
  if v.pitBox then
    if not a.inBox then E.reset(o);a=values(o);a.inBox=true end
    return
  end
  if a.inBox then a.inBox=nil;a.blockUntil=t+6 end
  if a.screen and a.expires and t>=a.expires and not a.pressed then
    local draft=a.screen~='saved'
    E.close(o);a.folded=draft
  end
  if slow then
    if not a.tyres or a.index~=v.compoundIndex then
      if a.tyres then E.reset(o);a=values(o) end
      catalogue(o,a)
    end
    if not v.pitLane then
      a.stint=o.stint
      weather(o,s,a)
      if o.profile.type==3 and a.saved and a.saved.lap and o.laps.lap and o.laps.lap>a.saved.lap then
        -- The driver passed the entry. AC still has the approved work.
        -- Keep it editable and check the amount again, without generating
        -- a new order or issuing the same prompt at each timing line.
        if o.laps.plan==a.saved.lap then o.laps.plan=nil;o.laps.nextLabel=0 end
        a.saved.lap=o.laps.lap;a.saved.deferred=true
      end
      local mask=status(o,a)
      local f=o.forecast
      if o.profile.type==1 and f and f.visit and f.practiceDue and not a.pressed
          and a.screen~='edit' and not (o.order and o.order.active) then
        -- A missed entry changes the forecast even though the low-fuel bit
        -- is still set. A new quantity always needs a new explicit approval.
        if a.offeredVisit and a.offeredVisit~=f.visit and not a.dead then
          local last=a.saved
          a.folded=nil;a.saved=nil
          E.open(o,'offer')
          if last and last.byDriver and last.practiceVisit~=f.visit then
            -- Preserve the driver's deliberate repair and tyre selections.
            a.plan=copy(last);a.plan.fuelEdit=nil;a.mode=a.plan.mode
            refreshFuel(o,a.plan);a.edited=true
          end
          a.revisionTitle='Следующий въезд'
          if o.settings.warn then Notices.play(o,true,'engineer') end
        end
        a.offeredVisit=f.visit
      elseif not (f and f.practiceDue) then a.offeredVisit=nil end
      if a.saved and a.saved.lap and o.laps.lap and o.laps.lap>a.saved.lap then
        a.saved=nil;a.mask=nil;E.close(o)
      end
      if a.screen=='offer' and not a.revisionTitle and mask==0 and not a.edited
          and a.mask and floor(a.mask/32)%2==1 then
        E.close(o);a.mask=0
      end
      if mask~=a.sample then a.sample=mask;a.since=t end
      if a.folded and (a.dead or mask==0 and not a.edited) then a.folded=nil end
      if not a.urgent and t-a.since<3 then
        -- Wait for a steady estimate, especially on pit exit.
      elseif mask~=a.mask and (a.urgent or not a.blockUntil or t>=a.blockUntil) then
        local fresh=newIssue(mask,a.mask or 0)
        if fresh and not a.dead and a.screen~='edit' and not a.pressed and not (o.order and o.order.active) then
          if a.saved and mask==(a.mask or 0)+512 then
            a.plan=copy(a.saved);a.mode=a.plan.mode;a.mask=mask;show(o,a,'saved');a.expires=t+9
          else E.open(o,'offer') end
          if o.settings.warn then Notices.play(o,true,'engineer') end
        elseif a.screen~='edit' and not a.pressed and not (fresh and o.order and o.order.active) then
          -- A new problem during a native menu transaction still needs
          -- to be offered once the keyboard has been released.
          if a.screen=='offer' and (mask==0 or a.dead) then E.close(o)
          elseif a.screen=='offer' then compose(o,a,a.mode) end
          a.mask=mask
        end
      end
      if a.dead and (a.screen or a.saved) then
        if a.saved and a.saved.lap==o.laps.plan then o.laps.plan=nil;o.laps.nextLabel=0 end
        a.saved=nil;E.close(o)
      end
      local revise,label=Strategy.review(o,a)
      if revise and not a.dead and (not revise.retract or Order.canRecall(o,a.saved)) then
        a.plan=revise;a.mode=revise.mode;a.edited=false;refreshFuel(o,a.plan)
        show(o,a,'offer');a.revisionTitle=label
        if o.settings.warn and revise.unreachable then Notices.play(o,true,'engineer') end
      end
      if a.screen=='offer' and a.plan.retract and (not Order.canRecall(o,a.saved) or not f or f.raceDue
          or not f.surplus or not f.rate or f.surplus<Race.releaseMargin(o)*f.rate) then
        E.close(o);a.driftShown=nil
      end
      if a.screen=='offer' and not a.revisionTitle then
        -- Corners can stabilise several seconds apart. Only update an
        -- untouched proposal, never an edit, a press in progress or an order.
        if mask~=0 and not a.pressed and not a.edited and a.pressureRevision~=(o.stint and o.stint.revision) then
          compose(o,a,a.mode)
        end
        local lap=stopLap(o,a,a.mode)
        if a.optional and not a.urgent and not o.laps.plan then lap=nil end
        if lap~=a.plan.lap then a.plan.lap=lap end
        if not a.pressed and a.mode~=4 then refreshFuel(o,a.plan) end
      elseif not a.pressed and (a.screen=='edit' or a.revisionTitle and a.screen=='offer') then refreshFuel(o,a.plan) end
    elseif not a.lane and a.saved then
      a.plan=copy(a.saved);a.mode=a.saved.mode;show(o,a,'saved')
      a.expires=t+12
    end
    a.lane=v.pitLane
  end
  if a.screen=='edit' and a.plan.lap and o.laps.lap and a.plan.lap<o.laps.lap then
    a.plan.lap=(o.laps.total and o.laps.lap<o.laps.total) and o.laps.lap or nil
    refreshFuel(o,a.plan)
  end
  if o.order and o.order.active then return end
  if not a.dead and (a.pressed or t>=a.nextInput) then
    a.nextInput=t+1/40-.0001
    controls(o,a)
  end
end
return E

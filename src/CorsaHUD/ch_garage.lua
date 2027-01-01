-- Setup comparisons use native spinner units. Dynamic angles are shown in
-- degrees, never copied back into CAMBER/TOE spinners.
local U=require('ch_utils')
local Book=require('ch_book')
local Pressure=require('ch_pressure')
local Tyres=require('ch_tyres')
local Plan=require('ch_setup_plan')
local Race=require('ch_race_fuel')
local Check=require('ch_setup_check')
local G={}
local names={'ПЛ','ПП','ЗЛ','ЗП'}
local phases={warmup='прогрев',warming='холодные',ready='рабочая',hot='перегрев',cold='не прогрелась',unknown='нет диапазона',puncture='прокол',damage='повреждение подвески'}
local fmt=string.format
local keys={'LF','RF','LR','RR'}
local function value(n,dec) if not U.valid(n) then return '—' end;return fmt(dec or '%g',n) end
local function spinners()
  local list={}
  if ac.getSetupSpinners then
    for _,v in pairs(ac.getSetupSpinners() or {}) do
      if type(v.name)=='string' and v.name:match('^[%w_%-]+$') and U.valid(v.value) then list[v.name]=v end
    end
  end
  return list
end
local writable=Plan.writable
local category=Plan.category
function G.can(s)
  local c=ac.getCar(0)
  return s and c and not s.isOnlineRace and not s.isReplayActive and not s.isReplayOnlyMode and not s.fixedSetup
    and not s.isSessionFinished and not c.isAIControlled and (s.isInMainMenu or not s.isSessionStarted or c.isInPit)
    and (c.speedKmh or 100)<1 and ac.isSetupAvailableToEdit and ac.isSetupAvailableToEdit()
    and ac.setSetupSpinnerValue and ac.getSetupSpinnerValue and true or false
end
local groups={'Геометрия','Шины','Электроника и тормоза','Подвеска','Аэродинамика','Трансмиссия','Остальные настройки','Двигатель','Топливо'}
local function rows(ref,list)
  local a={}
  for k,v in pairs(list) do
    local want=ref and ref.setup and ref.setup[k]
    if ref then
      if k=='TRACTION_CONTROL' then want=ref.tc or want elseif k=='ABS' then want=ref.abs or want end
      for i=1,4 do if k=='PRESSURE_'..keys[i] then want=ref.psi[i] or want end end
    end
    local change=want and want~=v.value and k~='FUEL' and k~='COMPOUND' and writable(v,want)
    a[#a+1]={k=k,label=U.short(v.label or k,30),was=v.value,want=want,change=change,category=category(k)}
  end
  table.sort(a,function(x,y) if x.category==y.category then return x.k<y.k end;return x.category<y.category end)
  return a
end
-- Restore only values still owned by this transaction. Never overwrite
-- a third value entered manually during delayed verification.
local function restore(s,edits,count)
  local function rollback()
    if not G.can(s) then return false end
    for i=count,1,-1 do
      local r=edits[i]
      local live=ac.getSetupSpinnerValue(r.k,-99999)
      if live==r.want and G.can(s) then ac.setSetupSpinnerValue(r.k,r.was) end
    end
    for i=1,count do
      local r=edits[i]
      if ac.getSetupSpinnerValue(r.k,-99999)~=r.was then return false end
    end
    return true
  end
  local ok,done=pcall(rollback)
  return ok and done
end
-- Practice and qualifying clocks already run at the entry list. Only
-- the stationary, pre-departure menu may commit a proposed starting load.
local function starting(s,c)
  local kind=s.raceSessionType
  return s.isInMainMenu and c and (c.lapCount or 0)==0 and (c.speedKmh or 100)<1
    and (kind==1 or kind==2 or kind==3 and not s.isSessionStarted)
end
function G.apply(s,changes,undo)
  if not G.can(s) then return nil,'Доступно только в открытом гараже офлайн' end
  local ok,t=pcall(spinners)
  if not ok or not t then return nil,'Список настроек недоступен' end
  local edits,seen={},{}
  for _,r in ipairs(changes) do
    local was,want=r.was,r.want
    if undo then was,want=want,was end
    if seen[r.k] or not writable(t[r.k],want) or t[r.k].value~=was or r.k=='COMPOUND' and (not r.compound or not s.isInMainMenu or s.raceSessionType~=1 and s.raceSessionType~=3)
      or r.k=='FUEL' and (not r.refuel or not starting(s,ac.getCar(0))) then
      return nil,'Значения изменились  ·  Проверь список'
    end
    seen[r.k]=true
    edits[#edits+1]={k=r.k,was=was,want=want,refuel=r.refuel,compound=r.compound}
  end
  local touched=0
  local function write()
    for i,r in ipairs(edits) do
      if not G.can(s) then return false end
      touched=i
      if not ac.setSetupSpinnerValue(r.k,r.want) then return false end
    end
    for _,r in ipairs(edits) do if ac.getSetupSpinnerValue(r.k,-99999)~=r.want then return false end end
    return true
  end
  local success,result=pcall(write)
  if success and result then return edits,'Подтверждено в гараже  ·  '..#edits end
  local rollback=restore(s,edits,touched)
  return nil,rollback and 'AC отклонила изменение  ·  Возврат проверен' or 'Проверь настройки  ·  Возврат не подтверждён'
end

-- Startup is independent from the on-track engineer. An offer is inert
-- until it has been rendered, the pad has returned to neutral, and the
-- driver has deliberately tapped R3. The AC Start button always works.
local pads={4,0,1,2,3,5,6,7}
local function snapshot(list)
  local v={}
  for k,r in pairs(list) do v[k]=r.value end
  return v
end
local function changed(base,list)
  for k,n in pairs(base) do if not list[k] or list[k].value~=n then return true end end
  for k in pairs(list) do if base[k]==nil then return true end end
  return false
end
local function status(a,text)
  if a.autoStatus~=text then U.report('garage',text);a.autoStatus=text end
end
local function cancel(o,a,text)
  o.setupDone=true
  if a then
    a.waiting=nil;a.offer=nil;a.choice=nil;a.pressed=nil;a.verify=nil;a.opening=nil
    if text then status(a,text) end
  end
end
-- A manual change invalidates the old consent, not the next opportunity
-- to tune the rest of the car. Leave every hand-edited value alone.
local function review(o,a,list)
  local locked=a.locked or {}
  for k,n in pairs(a.baseline) do if list[k] and list[k].value~=n then locked[k]=true end end
  o.startCheck=nil
  o.setupPending={at=os.preciseClock()+.35,locked=locked}
  cancel(o,a,'Сохранены твои ручные настройки')
end
local function clearInput(a)
  a.pressed=nil;a.armed=false;a.neutral=false;a.shown=nil
end
local function sameWeather(q,s)
  if not q then return true end
  local function close(x,y,t) return not x or not y or math.abs(x-y)<=t end
  return close(q.temp,s.roadTemperature,4) and close(q.air,s.ambientTemperature,5)
    and close(q.grip,s.roadGrip,.015) and close(q.wet,s.rainWetness,.04)
    and (not q.wet or not s.rainWetness or (q.wet>.12)==(s.rainWetness>.12))
end
-- At the race entry list AC exposes the spinners for reading, but only
-- the setup tab accepts changes. Opening that tab is part of the R3 tap,
-- never a side effect of a preview. Only AC can grant write permission.
local function canOpen(s,c)
  return starting(s,c) and not s.isSessionFinished
    and not s.isOnlineRace and not s.fixedSetup and not s.isReplayActive and not s.isReplayOnlyMode
    and not c.isAIControlled and (c.lapCount or 0)==0 and (c.speedKmh or 100)<1
    and ac.tryToOpenRaceMenu and ac.getSetupSpinners and ac.isSetupAvailableToEdit
    and ac.setSetupSpinnerValue and ac.getSetupSpinnerValue and true or false
end
local function openError(a,now)
  a.opening=nil;a.failed=true;a.untilTime=now+7
  status(a,'AC не открыла настройки · открой гараж')
end
local function confirm(o,s,c,a,now,opened)
  local current=spinners()
  if not a.choice or changed(a.baseline,current) then
    return review(o,a,current)
  end
  local choice=a.choice
  if a.confirmed then
    if not a.revert or not a.undo then return end
    choice={edits=a.undo,idx=a.previous}
  end
  if #choice.edits==0 then
    clearInput(a)
    a.verify={};a.expected=choice.idx;a.verifyAfter=now+.1;a.timeout=now+1.4
    Check.arm(o,a)
    return status(a,'Сверяю текущие настройки AC')
  end
  if choice.trial and (not U.num(s.rainWetness,0,.05) or (s.rainIntensity or 0)>=.01
    or (s.rainWater or 0)>=.025 or not o.settings.history or o.settings.telemetry==false
    or o.settings.setupTrials==false) then return cancel(o,a,'Проба отменена') end
  if choice.idx~=c.compoundIndex and not a.revert then
    if s.raceSessionType~=1 and s.raceSessionType~=3 or not o.settings.history or o.settings.tryCompound==false or not U.num(s.rainWetness,0,.05)
      or (s.rainIntensity or 0)>.01 or (s.rainWater or 0)>.025
      or U.tyre(0,choice.idx)~=choice.code then return cancel(o,a,'Состав изменился · настройка отменена') end
  end
  if choice.fuel and (not Race.enabled(o.settings,s.raceSessionType) or s.fuelConsumptionRate==0 or not starting(s,c)) then
    a.offer=nil;a.choice=nil;clearInput(a);return
  end
  if not G.can(s) then
    if not opened and canOpen(s,c) and ac.tryToOpenRaceMenu('setup') then
      clearInput(a)
      a.opening=now+1.8
      status(a,'Открываю настройки AC')
      return
    end
    return openError(a,now)
  end
  local done,msg=G.apply(s,choice.edits,a.revert)
  clearInput(a)
  if not done then
    a.failed=true;a.untilTime=now+7;status(a,msg);return
  end
  a.verify=done;a.expected=choice.idx;a.verifyAfter=now+.10;a.timeout=now+1.4
  for _,x in ipairs(done) do a.baseline[x.k]=x.want end
  if a.revert then o.startCheck=nil else Check.arm(o,a) end
  a.due=0
  status(a,'Проверяю настройки в AC')
end
local function verify(o,s,c,a,now)
  if now<a.verifyAfter then return end
  local n,errors=Check.read(a.baseline,c,false)
  local ok=n>0 and #errors==0 and c.compoundIndex==a.expected
  if not ok and now<a.timeout then return end
  if not ok then
    o.startCheck=nil
    U.report('garage mismatch',table.concat(errors,', '))
    local restored=#a.verify>0 and restore(s,a.verify,#a.verify)
    if c.compoundIndex~=(a.revert and a.choice.idx or a.previous) then restored=false end
    a.failed=true;a.verify=nil;a.untilTime=now+7
    status(a,restored and 'AC отклонила настройки · изменения отменены' or 'AC не подтвердила настройки · открой гараж')
    return
  end
  if a.revert then
    a.undo=nil;a.initialPSI=nil;a.receipt=nil;a.revert=nil;a.confirmed=nil;a.untilTime=now+3;a.returned=true
    status(a,'Исходные настройки восстановлены')
  else
    a.undo=#a.verify>0 and a.verify or nil
    a.initialPSI=a.choice.psi;a.confirmed=true;a.checked=n;a.receipt=a.choice
    local title=#a.verify==0 and 'Уже выставлено' or a.choice.trial and 'Проба применена' or 'Применено в AC'
    status(a,title..'  ·  сверено '..n)
    U.report('garage PSI',a.initialPSI)
  end
  a.verify=nil
  clearInput(a)
  -- Re-query the archive for the newly selected tyre and actual setup.
  if o.rec and o.settings.history then Book.read(o,s,c,true) end
end
local function move(a,x,y)
  if a.confirmed then
    if a.undo and x~=0 then a.revert=not a.revert;clearInput(a) end
    return
  end
  local groups=a.offer.groups
  if #groups==0 then return end
  if x~=0 then a.page=((a.page or 0)+x)%(#groups+1) end
  local g=groups[a.page or 0]
  if g then
    a.choice=y<0 and g.down or y>0 and g.up or x==0 and a.choice or g.up or g.down
  else a.choice=a.offer end
  clearInput(a)
end
local function pad(o,s,c,a,now)
  if not ac.isGamepadButtonPressed or not ac.GamepadButton or not ac.GamepadButton.RightThumb then return end
  local view=ac.getUI()
  if not s.isWindowForeground or view.uiHidden or view.wantCaptureKeyboard or s.isPaused
    or not a.shown or now-a.shown>.25 then clearInput(a);return end
  local x,y=0,0
  local down
  local axes=ac.GamepadAxis
  for _,id in ipairs(pads) do
    if ac.isGamepadButtonPressed(id,ac.GamepadButton.RightThumb) then down=id;break end
    if axes and ac.getGamepadAxisValue and (a.confirmed or #a.offer.groups>0) then
      local dx=ac.getGamepadAxisValue(id,axes.RightThumbX) or 0
      local dy=ac.getGamepadAxisValue(id,axes.RightThumbY) or 0
      if math.max(math.abs(dx),math.abs(dy))>math.max(math.abs(x),math.abs(y)) then x,y=dx,dy end
    end
  end
  if down or a.pressed then
    if down then
      o.garageR3=true
      if not a.armed then return end
      a.pressed=a.pressed or now;a.neutral=false
      return
    end
    local tap=now-a.pressed<1
    a.pressed=nil;a.armed=false;a.neutral=false
    if tap then confirm(o,s,c,a,now) end
    return
  end
  if math.max(math.abs(x),math.abs(y))<.30 then a.neutral=true;a.armed=true;return end
  if not a.neutral then return end
  if math.abs(x)>.69 and math.abs(y)<.4 then move(a,x>0 and 1 or -1,0)
  elseif math.abs(y)>.69 and math.abs(x)<.4 then move(a,0,(y>0 and 1 or -1)*(o.settings.invertStick and -1 or 1)) end
end

function G.prepare(o,s,c)
  local queued=o.setupPending
  if queued then
    if not starting(s,c) then o.setupPending=nil;return end
    if os.preciseClock()<queued.at then return end
    o.setupPending=nil;o.setupDone=nil;o.garage={due=0,locked=queued.locked}
    if o.rec and o.settings.history then Book.read(o,s,c,true) end
  end
  if o.setupDone then return end
  local cfg,a=o.settings,o.garage
  -- A reset pulse can expose the previous speed/lap counter for several
  -- menu frames, including between weekend sessions with a running clock.
  -- Never apply during that pulse or permanently dismiss the new preview.
  local initial=s.isInMainMenu and (a or o.session~=nil and o.t==0)
  if not s.isSessionFinished and (initial or not s.isSessionStarted and not a)
    and ((c.speedKmh or 0)>=1 or (c.lapCount or 0)>0) then
    if a then a.active=nil;a.opening=nil;clearInput(a) end
    return
  end
  if not cfg.enabled or not cfg.engineer or not cfg.autoSetup or s.isOnlineRace or s.fixedSetup
    or s.isReplayActive or s.isReplayOnlyMode or c.isAIControlled or s.isLookingAtSessionResults or s.isSessionFinished
    or (s.raceSessionType~=1 and s.raceSessionType~=2 and s.raceSessionType~=3) then return cancel(o,a) end
  if (c.speedKmh or 0)>=1 or (c.lapCount or 0)>0 or not s.isInMainMenu and (s.isSessionStarted or o.visible or a and a.offer) then
    return cancel(o,a,a and a.verify and 'Выезд до повторной сверки' or nil)
  end
  if a and a.opening then
    local now=os.preciseClock()
    local ui=ac.getUI()
    if not s.isInMainMenu or not s.isWindowForeground or s.isPaused or not c.physicsAvailable
      or ui.uiHidden or ui.wantCaptureKeyboard or not starting(s,c) or a.pending
      or cfg.history and o.book and not sameWeather(o.book.query,s) then
      return cancel(o,a,'Настройка отменена')
    end
    if now>=a.opening then return openError(a,now) end
    if G.can(s) then
      a.opening=nil
      return confirm(o,s,c,a,now,true)
    end
    return
  end
  if not s.isInMainMenu or not c.physicsAvailable or not (G.can(s) or canOpen(s,c)) then
    if a then clearInput(a);a.active=nil end
    return
  end
  if not a then a={due=0};o.garage=a end
  local now=os.preciseClock()
  a.active=true
  if a.verify then return verify(o,s,c,a,now) end
  if a.untilTime then
    if now>=a.untilTime then cancel(o,a) end
    return
  end
  if a.pending or a.undo and not a.confirmed then return cancel(o,a) end
  if not a.baseline then
    local initial=spinners()
    if not next(initial) then return end
    a.baseline=snapshot(initial);a.previous=c.compoundIndex;a.start=now;a.scan=now+.4
  end
  if now>=a.scan then
    a.scan=now+.4
    local list=spinners()
    if changed(a.baseline,list) then return review(o,a,list) end
  end
  if a.confirmed then return pad(o,s,c,a,now) end
  local b=cfg.history and o.book
  if cfg.history and (not b or b.loading) and now-a.start<3 then a.waiting=true;return end
  if b and b.query and not sameWeather(b.query,s) then
    if not b.loading and o.rec and now>=(a.refresh or 0) then
      a.refresh=now+1;Book.read(o,s,c,true)
    end
    a.waiting=true;a.choice=nil;a.offer=nil;clearInput(a);return
  end
  local dry=U.num(s.rainWetness,0,.05) and (s.rainIntensity or 0)<.01 and (s.rainWater or 0)<.025 or false
  local prefs=(cfg.tryCompound and 1 or 0)+(cfg.setupTrials and 2 or 0)+(cfg.telemetry and 4 or 0)
    +(Race.enabled(cfg,s.raceSessionType) and 8 or 0)+(cfg.adaptiveFuel and 16 or 0)+(cfg.reserve or .5)*320
  local fuel=a.offer and a.offer.fuel
  if fuel and fuel.duration and s.raceSessionType~=3 and not a.pressed
    and fuel.laps~=Race.timedLaps(s,fuel.duration,fuel.pace) then a.offer=nil end
  if not a.offer or a.bookData~=(b and b.data) or dry~=a.dry or a.prefs~=prefs then
    local list=spinners()
    if changed(a.baseline,list) then return review(o,a,list) end
    local offer=Plan.build(o,s,c,list,a.locked)
    if not offer then return end
    a.waiting=nil;a.offer=offer;a.choice=offer;a.bookData=b and b.data;a.page=0
    a.dry=dry;a.prefs=prefs;a.restart=o.startRestart
    clearInput(a)
    U.report('garage offer',offer.title..' · '..offer.code..' '..offer.psi..' · '..#offer.edits..' изм. · проб '..#offer.groups..(offer.fuel and fmt(' · %d L @ %.3f %s',offer.fuel.want,offer.fuel.rate,offer.fuel.source) or ''))
  end
  pad(o,s,c,a,now)
end
local function label(b)
  if not b then return '—' end
  local when=''
  if b.stamp and os.date then
    local ok,d=pcall(os.date,'%d.%m.%y',b.stamp)
    if ok and d then when='   '..d end
  end
  return U.time(b.ms)..(b.sd and fmt('   σ %.3f с',b.sd*.001) or '')..when
end
local function startingPressure(o,g,a,s)
  if not g or not g.gainN or not o.book or not o.book.query then return end
  local target=o.book.query.targets
  if not target or o.book.query.tyre~=ac.getCar(0).compoundIndex then return end
  local changes={}
  local title=false
  for i,k in ipairs(keys) do
    local id='PRESSURE_'..k
    local spin=a.live[id]
    local gain,n=g.gain[i],g.gainN[i]
    if gain and n and n>=3 and target[i] and spin and spin.value>0 then
      if not title then
        ui.textWrapped('Стабильное давление на ходу  ·  прогноз по твоим заездам')
        title=true
      end
      local cold,pred=Pressure.personal(g,i,Pressure.grid(spin),spin.value,target[i])
      local change=cold and cold-spin.value
      local text=cold and fmt('%s   %g → %g холод.  ·  ≈%.1f / %g PSI  ·  n=%d',names[i],spin.value,cold,pred,target[i],n)
        or fmt('%s   Нет надёжной поправки',names[i])
      if g.scatter and g.scatter[i] then text=text..fmt('   ·   разброс %.2f',g.scatter[i]) end
      ui.textWrapped(text)
      if change and change~=0 and writable(spin,spin.value+change) then
        changes[#changes+1]={k=id,was=spin.value,want=spin.value+change}
      end
    end
  end
  if #changes>0 and not a.pending and G.can(s) and ui.button('Сверить стартовое давление') then a.pending=changes end
end
local function details(o)
  local t=o.stint
  for i=1,4 do
    local q=t and t[i];local w=o.vehicle.wheels[i]
    local summary=q and q.phase and phases[q.phase] or '—'
    ui.text(names[i]..'   '..summary..'   ·   '..value(w.psi,'%.1f')..' / '..value(w.target)..' PSI')
    local advice=Pressure.service(q,w)
    if advice and advice.delta and advice.measured and w.target and w.static then
      if advice.sustained then ui.textWrapped('   Устойчивое отклонение на обеих половинах круга')
      elseif advice~=q then ui.textWrapped('   Сохранена поправка по повторным проездам') end
      local q=advice
      local grid=t.grids and t.grids[i]
      ui.textWrapped(fmt('   Среднее %.1f  ·  до цели %+.1f PSI',q.measured,w.target-q.measured))
      ui.textWrapped(fmt('   Старт %g → %g  ·  шаг %g  ·  прогноз %.1f PSI',w.static,w.static+q.delta,grid and grid.step or 1,q.predicted))
      ui.textWrapped(q.learned and '   По истории разных настроек' or '   Оценка при том же нагреве')
    elseif q and q.ready and q.side and q.side~=0 and q.proof then
      local n=(q.side==1 and q.proof.high or q.proof.low) or 0
      if not q.confirmed and n<3 then
        ui.textWrapped(fmt('   Повторные проезды  ·  совпадений %d из 3',math.min(n,3)))
      end
    end
    ui.text('       Развал '..value(w.camber,'%.2f')..'°     Схождение '..value(w.toe,'%.2f')..'°')
  end
  local d=o.coach
  if d then
    for _,r in pairs(d.recent) do
      ui.textWrapped(r.title..'   ·   '..r.body..'   /   '..r.where)
      if r.args and r.args.ratio then
        local x=r.args
        ui.textWrapped(fmt('   Скольжение или система %.1f из %.1f с   ·   сама %s %.1f с',x.count,x.total,r.id,x.active))
      end
    end
  end
end
local function press(a,s,changes)
  if #changes>0 and G.can(s) then
    if not a.pending and ui.button('Сверить изменения  ·  '..#changes) then a.pending=changes end
    if a.pending then
      for _,v in ipairs(a.pending) do ui.text(v.k..'   '..value(v.was)..' → '..value(v.want)) end
      if ui.button('Применить в гараже') then
        a.undo,a.status=G.apply(s,a.pending)
        a.pending=nil;a.due=0
      end
      ui.sameLine()
      if ui.button('Отмена') then a.pending=nil end
    end
  elseif #changes>0 then ui.textWrapped('Изменения доступны при остановке в открытом гараже.') end
  if a.undo and G.can(s) and ui.button('Вернуть прежние значения') then
    local ok,msg=G.apply(s,a.undo,true)
    a.status=msg;if ok then a.undo=nil;a.autoStatus=nil;a.initialPSI=nil end;a.due=0
  end
  if a.status then ui.textWrapped(a.status) end
end
function G.draw(o)
  local s=ac.getSim()
  if not o.garage then o.garage={due=0} end
  local a=o.garage
  local now=os.preciseClock()
  if now>=a.due then
    local ok,list=pcall(spinners)
    a.live=ok and list or {};a.due=now+.8
  end
  local idx=U.num(ac.getCar(0).compoundIndex,0,255)
  local code=U.tyre(0,idx)
  local g=o.settings.history and Book.select(o,idx,code)
  local grid=o.settings.history and o.book and o.book.data and o.book.data.grid
  if grid and s.isInMainMenu and grid[tostring(idx)] and grid[tostring(idx)].code==code then
    g=grid[tostring(idx)]
  end
  ui.text('Моя история   /   '..(code or '—'))
  if not o.settings.history then ui.text('Личная история выключена')
  elseif o.book and o.book.error then ui.text('Недоступна  ·  Проверь журнал CSP')
  elseif o.book and o.book.loading then ui.text('Подбираю похожие условия…')
  elseif g and g.fast then
    ui.textWrapped(fmt('%d чистых кругов на этом составе',g.n))
    ui.text('Лучший   '..label(g.fast))
    ui.text('Серия 3   '..label(g.stable))
    if a.details and g.stable then
      if ui.radioButton('Быстрее',a.fast==true) then a.fast=true;a.pending=nil end
      ui.sameLine()
      if ui.radioButton('Стабильнее',not a.fast) then a.fast=false;a.pending=nil end
    end
  else ui.textWrapped('Нет подходящих чистых кругов. Продолжай заезд с записью.') end
  local best=g and g.preset
  if best and best.n>=3 then
    ui.textWrapped(fmt('База инженера   %s   ·   медиана %d кр.',U.time(best.ms),best.n))
    if best.advantage then
      local gain=best.advantage
      ui.textWrapped(fmt('%s   ·   выигрыш %.2f с на %d парах',gain.family,gain.delta*.001,gain.pairs))
    end
  end
  if a.gridStatus or a.autoStatus then ui.textWrapped(a.gridStatus or a.autoStatus) end
  if a.initialPSI then ui.textWrapped('Старт, PSI   '..a.initialPSI) end
  local v=o.vehicle
  local f,r=v and v.wheels and v.wheels[1],v and v.wheels and v.wheels[3]
  -- In the initial setup screen the live wheels have not been sampled yet.
  local q=o.book and o.book.query
  local preset=q and q.tyre==idx and q.targets
  local front,back=preset and preset[1] or f and f.target,preset and preset[3] or r and r.target
  if front and back then
    local target=front==back and value(front) or value(front)..' спереди / '..value(back)..' сзади'
    ui.textWrapped('Цель на ходу по составу   '..target..' PSI')
  end
  if ui.button(a.details and 'Скрыть подробности' or 'Подробности и ручная настройка') then a.details=not a.details end
  if not a.details then press(a,s,{});return end
  local display=a.receipt or not o.setupDone and a.choice
  if display and not a.verify and not a.opening and not a.failed and not a.returned and #display.edits>0 then
    ui.textWrapped((a.receipt and 'Сверено в гараже   ·   ' or 'По R3 в меню старта   ·   ')..display.title)
    for _,r in ipairs(display.edits) do ui.textWrapped(r.k..'   '..value(r.was)..' → '..value(r.want)) end
    ui.separator()
  end
  if best and best.n>=3 and best.trials and o.settings.setupTrials then
    for _,t in ipairs(best.trials) do
      if t.family=='Развал' or t.family=='Схождение' or t.family=='Стабилизаторы' then
        local keys={}
        for _,r in ipairs(t.changes) do keys[#keys+1]=r.k..' '..value(r.want) end
        local result
        if t.pairs<3 then result=fmt('собрано пар %d/3',t.pairs)
        elseif t.slower then result=fmt('медленнее на %.2f с',-t.delta*.001)
        elseif t.faster then result=fmt('быстрее на %.2f с',t.delta*.001)
        else result='разница в пределах разброса' end
        ui.textWrapped(table.concat(keys,' / ')..'  ·  '..result)
      end
    end
  end
  if o.settings.history and not (o.book and o.book.loading) and ui.button('Обновить историю') then
    Book.read(o,s,ac.getCar(0),true);a.pending=nil
  end
  local ref=g and ((not a.fast and g.stable) or g.fast)
  local list=rows(ref,a.live)
  local changes={}
  for _,v in ipairs(list) do if v.change then changes[#changes+1]=v end end
  if preset and q.lo and q.hi then
    ui.textWrapped(fmt('Ориентир ядра по кривой сцепления, °C   перед %.1f–%.1f   зад %.1f–%.1f',
      q.lo[1],q.hi[1],q.lo[3],q.hi[3]))
  end
  local dry=U.num(s.rainWetness,0,.05) and (s.rainIntensity or 0)<.01 and (s.rainWater or 0)<.025
  if g and dry and g.coreN and g.typicalCore then
    if a.checkedCurve~=g then
      a.checkedCurve=g;a.trial=Tyres.trial(g,s.rainWetness)
    end
    local trial=a.trial
    if trial then
      ui.textWrapped(fmt('Для сравнения в Practice   %s и %s',g.code,trial.code))
      ui.textWrapped(fmt('Медиана ядра по %d чистым кругам   %.0f / %.0f / %.0f / %.0f °C',g.coreN,unpack(g.typicalCore)))
      ui.textWrapped(fmt('При тех же °C   %s %.1f%% пика своей кривой   ·   %s %.1f%%',g.code,trial.score*100,trial.code,trial.alternative*100))
      ui.textWrapped('На другом составе нагрев и износ изменятся. Сравни темп на одинаковом топливе.')
    end
  end
  startingPressure(o,g,a,s)
  if g and g.test and o.book and o.book.query then
    local t=g.test
    ui.textWrapped(fmt('%s · медиана быстрее на %.2f с. Кругов в сравнении %d и %d. Проверить на трассе.',t.family,t.delta/1000,t.n,t.prior))
    local possible=#t.changes>0
    for _,r in ipairs(t.changes) do
      local now=a.live[r.k]
      if not writable(now,r.want) or now.value~=r.was then possible=false end
      ui.textWrapped(r.k..'   '..value(r.was)..' → '..value(r.want))
    end
    if G.can(s) and possible and not a.pending and ui.button('Сверить только эти изменения') then
      local ok,snapshot=pcall(require('ch_capture').setup)
      if ok and snapshot==o.book.query.setup then a.pending=t.changes
      else a.status='Настройки изменились  ·  Обнови историю' end
    end
  end
  if starting(s,ac.getCar(0)) then
    local fuel=Plan.fill(o,s,ac.getCar(0),a.live,g,true)
    if fuel then
      local source=(fuel.source=='AC' or fuel.source=='model') and 'Оценка AC' or 'По истории'
      ui.textWrapped(fmt('%s %.2f л/круг  ·  На заезд %d л',source,fuel.rate,fuel.need))
      if fuel.short then ui.textWrapped('Понадобится долив  ·  максимум на старте '..fuel.want..' л') end
      if fuel.was~=fuel.want and G.can(s) and not a.pending and ui.button('Сверить заправку') then
        a.pending={{k='FUEL',was=fuel.was,want=fuel.want,refuel=true}}
      end
    end
  end
  press(a,s,a.pending or changes)
  ui.separator()
  if ref then ui.textWrapped('Сейчас → выбранная серия. Топливо и состав отдельно. Значения в единицах меню AC.') end
  local last
  for _,r in ipairs(list) do
    if last~=r.category then last=r.category;ui.separator();ui.text(groups[last]) end
    local text=r.k..'   '..value(r.was)
    if r.want and r.want~=r.was and r.k~='FUEL' then text=text..' → '..value(r.want) end
    ui.textWrapped(text)
  end
  ui.separator()
  ui.text('На трассе  ·  Текущие углы и давление')
  details(o)
end
return G

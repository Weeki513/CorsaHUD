-- Setup comparisons use native spinner units. Dynamic angles are shown in
-- degrees, never copied back into CAMBER/TOE spinners.
local U=require('ch_utils')
local Book=require('ch_book')
local Pressure=require('ch_pressure')
local Tyres=require('ch_tyres')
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
local function writable(v,n)
  return v and not v.readOnly and U.valid(n) and n==math.floor(n) and U.num(v.min) and U.num(v.max)
    and n>=v.min and n<=v.max and ((n-v.min)%math.max(1,v.step or 1))==0
end
function G.can(s)
  local c=ac.getCar(0)
  return s and c and not s.isOnlineRace and not s.isReplayActive and not s.isReplayOnlyMode and not s.fixedSetup
    and not c.isAIControlled and (s.isInMainMenu or not s.isSessionStarted or c.isInPit)
    and (c.speedKmh or 100)<1 and ac.isSetupAvailableToEdit and ac.isSetupAvailableToEdit()
    and ac.setSetupSpinnerValue and ac.getSetupSpinnerValue and true or false
end
local function category(k)
  if k:find('CAMBER') or k:find('TOE') or k:find('CASTER') then return 1 end
  if k:find('PRESSURE') or k=='COMPOUND' then return 2 end
  if k:find('ABS') or k:find('TRACTION') or k:find('BRAKE') or k:find('BIAS') or k:find('ERS') or k:find('TURBO') then return 3 end
  if k:find('SPRING') or k:find('DAMP') or k:find('ROD') or k:find('PACKER') or k:find('ARB') then return 4 end
  if k:find('WING') or k:find('AERO') or k:find('SPLITTER') then return 5 end
  if k:find('GEAR') or k:find('RATIO') or k:find('DIFF') then return 6 end
  return 7
end
local groups={'Геометрия','Шины','Электроника и тормоза','Подвеска','Аэродинамика','Трансмиссия','Остальные настройки'}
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
function G.apply(s,changes,undo)
  if not G.can(s) then return nil,'Доступно только в открытом гараже офлайн' end
  local ok,t=pcall(spinners)
  if not ok or not t then return nil,'Список настроек недоступен' end
  local edits={}
  for _,r in ipairs(changes) do
    local was,want=r.was,r.want
    if undo then was,want=want,was end
    if not writable(t[r.k],want) or t[r.k].value~=was or r.k=='COMPOUND' or r.k=='FUEL' and not r.refuel then
      return nil,'Значения изменились  ·  Проверь список'
    end
    edits[#edits+1]={k=r.k,was=was,want=want,refuel=r.refuel}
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
  local rollback=true
  for i=touched,1,-1 do
    local r=edits[i]
    local safe,done=pcall(function()
      if not G.can(s) then return false end
      if ac.getSetupSpinnerValue(r.k,-99999)~=r.was then ac.setSetupSpinnerValue(r.k,r.was) end
      return ac.getSetupSpinnerValue(r.k,-99999)==r.was
    end)
    if not safe or not done then rollback=false end
  end
  return nil,rollback and 'AC отклонила изменение  ·  Возврат проверен' or 'Проверь настройки  ·  Возврат не подтверждён'
end
-- One shot during the first editable garage only. Preserve fuel, compound,
-- restrictions, car-specific switches and any setup the driver changed while
-- the matching worker was busy. No simulated keys and no edits on track.
local function stop(o,a,text)
  o.setupDone=true
  if text then
    a.autoStatus=text;U.report('garage',text)
  end
end
local function seenSetup(t)
  local v={}
  for k,n in pairs(t) do v[k]=n.value end
  return v
end
local function userChanged(snapshot,list)
  for k,n in pairs(snapshot) do if list[k] and list[k].value~=n then return true end end
  return false
end
function G.prepare(o,s,c)
  if o.setupDone then return end
  local cfg=o.settings
  if not cfg.enabled or not cfg.engineer or not cfg.autoSetup or not cfg.history or s.isOnlineRace
      or s.fixedSetup or s.isReplayActive or s.isReplayOnlyMode or c.isAIControlled then o.setupDone=true;return end
  if (c.speedKmh or 0)>=1 or (c.lapCount or 0)>0 or s.isSessionStarted and not s.isInMainMenu and not c.isInPit then
    o.setupDone=true
    if o.garage and o.garage.autoPending then stop(o,o.garage,'Выезд начался · настройки сохранены без изменений') end
    return
  end
  if not c.physicsAvailable or not G.can(s) then return end
  local b=o.book
  if not b or not b.query then return end
  if not o.garage then o.garage={due=0} end
  local a=o.garage
  local q=b.query
  if not a.baseline then
    local first=spinners()
    if not next(first) then return end
    a.baseline=seenSetup(first);a.autoPending=true
  end
  if b.loading then return end
  a.autoPending=nil
  local idx=U.num(c.compoundIndex,0,255)
  local code=idx and U.tyre(0,idx)
  local g=idx and Book.select(o,idx,code)
  if not g or not g.fast or b.error or idx~=q.tyre or code~=q.code then
    return stop(o,a,'Без изменений · нет подходящего круга')
  end
  if (q.wet and s.rainWetness and (q.wet>.12)~=(s.rainWetness>.12)) or
      q.temp and s.roadTemperature and math.abs(q.temp-s.roadTemperature)>4 then
    return stop(o,a,'Условия изменились · исходный сетап')
  end
  local list=spinners()
  if a.pending or a.undo or userChanged(a.baseline,list) then return stop(o,a,'Сохранены твои изменения') end
  -- A single fast lap can be viewed and chosen manually. For automatic
  -- geometry or electronics we require the stable three-lap setup.
  local ref=g.stable
  local edits,psi={},{}
  -- Set only the parameters actually present in the saved garage setup.
  -- Live TC / ABS, wheel alignment telemetry and restrictors are not spinners.
  for _,r in ipairs(rows(ref,list)) do
    local k=r.k
    local n=ref and ref.setup and ref.setup[k]
    if r.category~=2 and r.category<7 and n and n~=r.was and writable(list[k],n) then
      edits[#edits+1]={k=k,was=r.was,want=n}
    end
  end
  local setupCount=#edits
  for i,k in ipairs(keys) do
    local id='PRESSURE_'..k
    local w=list[id]
    local grid=Pressure.grid(w)
    if grid and q.targets and q.targets[i] then
      local n=Pressure.personal(g,i,grid,w.value,q.targets[i])
      if n and n~=w.value and writable(w,n) then edits[#edits+1]={k=id,was=w.value,want=n} end
      psi[i]=tostring(n or w.value)
    else psi[i]='—' end
  end
  if #edits==0 then return stop(o,a,'Нет подтверждённых изменений') end
  o.setupDone=true
  local ok,status=G.apply(s,edits)
  if not ok then return stop(o,a,status) end
  a.undo=ok;a.pending=nil;a.due=0;a.initialPSI=table.concat(psi,' / ')
  local source=setupCount==0 and 'по замерам PSI' or setupCount==#edits and 'серия 3' or 'серия 3 и замеры PSI'
  stop(o,a,'Применено · '..#edits..' изм. · '..source)
  U.report('garage PSI',a.initialPSI)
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
  local g=Book.select(o,idx,code)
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
  if a.autoStatus then ui.textWrapped(a.autoStatus) end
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
  local fuel= a.live.FUEL
  local session=ac.getSession(s.currentSessionIndex)
  if g and g.burn and g.burnN>=2 and fuel and session and s.raceSessionType==3 and not s.isTimedRace and (session.laps or 0)>0 then
    local target=math.ceil(g.burn*(session.laps+(o.settings.reserve or 0)))
    ui.textWrapped(fmt('По истории %.2f л/круг  ·  На гонку %d л',g.burn,target))
    if writable(fuel,target) and fuel.value~=target and G.can(s) and ui.button('Сверить заправку') then
      a.pending={{k='FUEL',was=fuel.value,want=target,refuel=true}}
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

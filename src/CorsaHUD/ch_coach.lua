-- Observed symptoms and setup comparisons. Advice is deliberately separate
-- from control of the car. No assistance parameters are changed on the move.
local U=require('ch_utils')
local B=require('ch_book')
local Pressure=require('ch_pressure')
local Messages=require('ch_messages')
local C={}
local abs,max,min=math.abs,math.max,math.min
local names={'ПЛ','ПП','ЗЛ','ЗП'}
local fmt=string.format
local function add(d,kind,title,body,where,priority,args)
  local prev=d.log[kind]
  local tip=Messages.advice(kind,title,body,where,priority,d.time,args)
  d.recent[kind]=tip
  -- A diagnosis for the mechanic is still inspectable in the garage.
  if not tip.short then return end
  if (not prev or d.time-prev>125) and (not d.nextTip or tip.priority>d.nextTip.priority) then d.nextTip=tip end
end
local function personal(d,g,o)
  local v=o.vehicle
  if d.intro or not g or not g.fast then return end
  local grid=Pressure.limits(o)
  local suggested={}
  for i=1,4 do
    local w=v.wheels[i]
    suggested[i]=Pressure.personal(g,i,grid[i],w.static,w.target)
  end
  if suggested[1] and suggested[2] and suggested[3] and suggested[4] then
    add(d,'book','ПО ТВОИМ ЗАЕЗДАМ  ·  '..U.time(g.fast.ms),
      fmt('Старт PSI   %g   %g   /   %g   %g',unpack(suggested)),
      'Прогноз к цели  ·  CorsaHUD → Гараж',1)
    return
  end
  local b=g.stable or g.fast
  local s=b.psi or {}
  local text=s[1] and s[2] and s[3] and s[4] and fmt('Холодные PSI   %g   %g   /   %g   %g',s[1],s[2],s[3],s[4]) or 'Данные настроек в окне CorsaHUD'
  add(d,'book',g.stable and 'СТАБИЛЬНАЯ СЕРИЯ  ·  '..U.time(b.ms) or 'ТВОЙ КРУГ  ·  '..U.time(b.ms),text,
    fmt('%s  ·  %d круг.  ·  CorsaHUD → Гараж',v.compound or '',g.n),1)
end
local function mixed(d,title,count,total,mode,ref)
  if total<3 or count<1.2 or count/total<.32 or not mode then return end
  local active=title=='ABS' and d.absActive or d.tcActive
  U.report('coach trigger',fmt('%s window=%.3f moving seconds / %.3fs of %.3fs (%.1f%%), intervention %.3fs / at=%.3f',
    title,d.elapsed,count,total,100*count/total,active,d.time))
  local msg
  if ref and ref~=mode then msg=fmt('Сейчас %s %g   ·   стабильная серия %g',title,mode,ref)
  elseif mode==0 then msg=title=='ABS' and 'Блокировки при торможении  ·  Проверь ABS' or 'Пробуксовка на выходах  ·  Проверь TC'
  else msg=title=='ABS' and 'Снизь пиковое усилие на тормозе' or 'Плавнее открывай газ на выходах' end
  add(d,title,fmt('%s   ·   %d%% времени под нагрузкой',title,U.round(100*count/total)),msg,'НА ТРАССЕ  ·  Проверь на следующем круге',3,{ratio=count/total,count=count,total=total,active=active,mode=mode,reference=ref})
end
local function compare(d,o,g)
  local best=g and g.stable
  local v=o.vehicle
  if not best then return end
  if best.bias and v.bias and abs(best.bias-v.bias)>.4 and d.braking>4 and d.lock>1 then
    add(d,'bias','БАЛАНС ТОРМОЗОВ',fmt('Сейчас %.1f%%   ·   в серии %.1f%%',v.bias,best.bias),'НА ТРАССЕ  ·  Сравни на прямой',3)
  end
  if best.ers and v.ersMode and best.ers~=v.ersMode and v.charge and v.charge<.12 then
    add(d,'ers','НИЗКИЙ ЗАРЯД ERS',fmt('Режим %d   ·   в серии %d',v.ersMode+1,best.ers+1),'НА ТРАССЕ  ·  Проверь расход энергии',3)
  end
end
-- Unlike instantaneous tread colours, report a persistent cold axle only
-- once per set, after two like-for-like windows and two laps of distance.
local function persistentCold(d,o,t)
  if d.warnedCold or (t.seconds or 0)<180 or not o.track or not o.track.length
      or (t.metres or 0)<2*o.track.length then d.coldAxis=nil;return end
  local function cold(i)
    local w,q=o.vehicle.wheels[i],t[i]
    return q and q.byLap and q.phase=='cold' and q.meanCore and w.band
      and q.meanCore<w.band.lo-5 and (w.susp or 0)<=.001 and not w.blown
  end
  local front=cold(1) and cold(2)
  local rear=cold(3) and cold(4)
  local axis=(front and 1 or 0)+(rear and 2 or 0)
  if axis>0 and axis==d.coldAxis then
    add(d,'coldAxle','УСТОЙЧИВЫЙ НЕДОГРЕВ','Ядро ниже окна на 5 °C или больше',
      'ШИНЫ  ·  Сравни условия и состав',2,{both=axis==3,rear=axis==2})
  end
  d.coldAxis=axis
end
local function evaluate(d,o,g)
  local v,t=o.vehicle,o.stint
  local stable=g and g.stable
  local test=g and g.test
  if test and d.sameSetup then
    add(d,'personal','ПО ТВОИМ КРУГАМ  ·  '..test.family,fmt('Медиана быстрее на %.2f с  ·  %d и %d круг.',test.delta/1000,test.n,test.prior),
      'В ГАРАЖЕ  ·  Сверь один набор изменений',2)
  end
  if o.profile.profile~='Drift' then
    mixed(d,'TC',d.spin,d.drive,v.tc,stable and stable.tc)
    mixed(d,'ABS',d.lock,d.braking,v.abs,stable and stable.abs)
  end
  compare(d,o,g)
  if d.full>5 and d.cut>1.5 and not v.top then
    add(d,'rpm','ОТСЕЧКА  ·  РАЗГОН','Переключай передачу чуть раньше','НА ТРАССЕ  ·  Проверь точки переключений',2)
  end
  if d.full>6 and d.cut>2 and v.top then
    add(d,'ratio','ОТСЕЧКА  ·  ВЫСШАЯ ПЕРЕДАЧА','Проверь передаточное число на прямой','В ГАРАЖЕ  ·  Сравни скорость на отсечке',2)
  end
  if t then
    persistentCold(d,o,t)
    local worst,corner=0,nil
    local agreed=o.order and (o.order.active or o.order.check)
    for i=1,4 do
      local q=t[i]
      if q.delta and q.error and math.abs(q.error)>worst then
        worst=math.abs(q.error);corner=i
      end
    end
    if corner and not agreed and not (o.forecast and o.forecast.practiceDue) then
      local q,w=t[corner],v.wheels[corner]
      add(d,'pressure',fmt('%s  ·  %.1f из %g PSI  ·  %+.1f до цели',names[corner],q.measured,w.target,-q.error),
        fmt('Холодное %g → %g  ·  прогноз %.1f PSI',w.static,w.static+q.delta,q.predicted),
        'ДАВЛЕНИЕ  ·  Проверь план остановки',4)
    end
    if t.cold==15 and not corner then
      add(d,'coldset','ВСЕ ШИНЫ НИЖЕ ДИАПАЗОНА','Сверь состав и температуру трассы','ШИНЫ  ·  Холодное ядро после прогрева',3)
    end
    for i=1,4 do
      local z,q=d[i],t[i]
      if q.phase=='cold' and t.cold~=15 and not corner and q.meanCore and v.wheels[i].band then
        add(d,'cold'..i,fmt('%s  ·  ЯДРО %.0f °C  ·  минимум %.0f °C',names[i],q.meanCore,v.wheels[i].band.lo),
          'Сравни нагрузку на левую и правую стороны','ШИНЫ  ·  Устойчивый недогрев',3)
      end
      if z.n>10 and q.phase=='ready' and q.side==0 and not o.susp and not v.contact and o.profile.profile~='Drift' then
        local gap=z.gap/z.n
        local middle=z.middle/z.n
        if abs(gap)>18 then
          add(d,'camber'..i,names[i]..'  ·  РАЗВАЛ',fmt('%s край горячее на %.0f °C',gap>0 and 'Внутренний' or 'Внешний',abs(gap)),
            'В ГАРАЖЕ  ·  Сравни развал и схождение',2)
        elseif abs(middle)>12 then
          add(d,'tread'..i,names[i]..'  ·  ПРОТЕКТОР',fmt('Центр и края отличаются на %.0f °C',abs(middle)),
            'В ГАРАЖЕ  ·  Проверь давление и износ',2)
        end
      end
    end
  end
  if o.forecast and o.forecast.saveFuel and o.forecast.remaining and o.laps.rate and v.fuel and not o.laps.plan then
    local laps=o.forecast.remaining
    if laps>1 and v.fuel>0 then
      local goal=v.fuel/laps
      if goal<o.laps.rate and goal>=o.laps.rate*.93 then
        add(d,'save','МОЖНО СЭКОНОМИТЬ',fmt('Цель %.2f  ·  сейчас %.2f л/круг',goal,o.laps.rate),
          'ДО ФИНИША  ·  Без дополнительного пита',4,{target=goal,actual=o.laps.rate})
      end
    end
  end
end
local function reset(d)
  d.sampleTime=0;d.elapsed=0;d.drive=0;d.braking=0;d.full=0;d.cut=0;d.spin=0;d.lock=0;d.absActive=0;d.tcActive=0
  for i=1,4 do d[i]={n=0,gap=0,middle=0} end
end
-- Integrate short ABS/TC pulses each simulation update. The heavier tyre
-- summaries, publication and eligibility checks stay at the slow cadence.
local function consume(d,o,c,dt,slow)
  local v=o.vehicle
  if (v.speed or 0)<35 or v.pitLane or v.pitBox or v.contact or v.outside then return end
  d.elapsed=d.elapsed+dt
  local brake=(v.brake or 0)>.4
  local gas=(v.gas or 0)>.55 and (v.brake or 0)<.08
  local spin,lock=false,false
  d.sampleTime=(d.sampleTime or 0)+dt
  if slow then
    local duration=d.sampleTime;d.sampleTime=0
    if o.stint then
      for i=1,4 do
        local w,z=v.wheels[i],d[i]
        if w.skin and w.load and w.load>150 and not w.blown and o.stint[i].ready then
          z.n=z.n+duration;z.gap=z.gap+(w.inside-w.outside)*duration
          z.middle=z.middle+(w.middle-(w.inside+w.outside)*.5)*duration
        end
      end
    end
  end
  if brake and not c.absInAction or gas and not c.tractionControlInAction then
    local limit=brake and .18 or .15
    for i=0,3 do
      local q=c.wheels[i]
      if q and (q.load or 0)>150 and U.valid(q.slipRatio) and abs(q.slipRatio)>limit then
        lock=brake;spin=gas;break
      end
    end
  end
  if brake then
    d.braking=d.braking+dt
    if c.absInAction then d.absActive=d.absActive+dt end
    if lock or c.absInAction then d.lock=d.lock+dt end
  elseif gas then
    d.drive=d.drive+dt
    if c.tractionControlInAction then d.tcActive=d.tcActive+dt end
    if spin or c.tractionControlInAction then d.spin=d.spin+dt end
    if (v.gas or 0)>.96 then d.full=d.full+dt;if v.isCut then d.cut=d.cut+dt end end
  end
end
function C.update(o,c,slow)
  local v=o.vehicle
  if not o.settings.coach or not o.settings.engineer or not v.driver or o.online or o.finished then o.coach=nil;return end
  local d=o.coach
  if not d then
    d={last=o.t,log={},recent={},tyre=o.tyreSet};reset(d);o.coach=d
  end
  if not d.checked and o.started and o.book and o.book.data then
    local ok,snapshot=pcall(require('ch_capture').setup)
    d.sameSetup=ok and snapshot~='' and snapshot==o.book.query.setup
    d.checked=true
  end
  if d.tyre~=o.tyreSet then d.sameSetup=nil;d.checked=nil; reset(d);d.tyre=o.tyreSet;d.tip=nil;d.nextTip=nil;d.warnedCold=nil;d.coldAxis=nil end
  local dt=U.clamp(o.t-d.last,0,.4)
  d.time=o.t;d.last=o.t
  if d.tip and o.t>=d.untilTime then d.tip=nil end
  if not (o.forecast and o.forecast.saveFuel) then
    if d.nextTip and d.nextTip.id=='save' then d.nextTip=nil end
    if d.tip and d.tip.id=='save' and not d.tip.announced then d.tip=nil end
  end
  local g=B.current(o)
  if not d.intro and o.t<45 and g and g.fast then personal(d,g,o);d.intro=true end
  if o.started and dt>0 then consume(d,o,c,dt,slow~=false) end
  if slow==false and d.elapsed<30 then return end
  if d.elapsed>=30 then
    d.nextTip=nil
    evaluate(d,o,g);reset(d)
  end
  if v.pitLane or v.pitBox then d.nextTip=nil;d.tip=nil;d.coldAxis=nil;return end
  -- Confirmation and duplicate suppression belong to diagnosis. Steering,
  -- pedals and nearby cars never retract or suspend a confirmed message.
  local wear=o.forecast and o.forecast.wearTip
  if wear and not wear.shown and not d.tip and o.settings.trainerMode~=1 then
    local wheel=names[wear.corner]
    local args={corner=wear.corner,wheel=wheel,percent=wear.percent,fast=wear.fast,set=wear.set}
    local body=fmt('%s  ·  износ %d%%',wheel,wear.percent)
    d.nextTip=Messages.advice('wear','ИЗНОС ШИН',body,'НА ТРАССЕ  ·  Береги шины',5,o.t,args)
    d.recent.wear=d.nextTip
  end
  if not d.tip and d.nextTip then
    d.tip=d.nextTip;d.log[d.tip.id]=o.t;d.nextTip=nil
    d.untilTime=o.t+Messages.coachSeconds
    local args=d.tip.args
    local detail=args and args.ratio and fmt(' / %.2fs of %.2fs (%.1f%%), intervention %.2fs',args.count,args.total,100*args.ratio,args.active) or ''
    U.report('coach queued',d.tip.id..' / '..d.tip.body..detail)
  end
end
return C

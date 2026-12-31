-- Live adapter. The mathematics in ch_corner is identical during replay.
local C=require('ch_circuit')
local Cue=require('ch_cue')
local K=require('ch_corner')
local Store=require('ch_corner_store')
local U=require('ch_utils')
local M={}
local abs,max,fmt=math.abs,math.max,string.format
local function env(o,s,c)
  local v=o.vehicle
  return {tyre=v.compoundIndex,code=v.compound,road=s.roadTemperature,air=s.ambientTemperature,
    wet=s.rainWetness,grip=s.roadGrip,ballast=c.ballast,restrictor=c.restrictor,
    wear=s.tyreConsumptionRate,rate=s.fuelConsumptionRate,wind=s.windSpeedKmh}
end
local function pressures(v)
  local a={}
  for i=1,4 do
    if not v.wheels[i].static then return '' end
    a[i]=fmt('%.1f',v.wheels[i].static)
  end
  return table.concat(a,'/')
end
local function archive(t,packet)
  if not t.file or t.error or not ac.startBackgroundWorker then return end
  if t.busy then
    if packet and #t.queue<3 then t.queue[#t.queue+1]=packet end
    return
  end
  local cfg={}
  for k,v in pairs(t.file) do cfg[k]=v end
  if packet then cfg.packet=JSON.stringify(packet) end
  t.busy=true
  local function done(err,raw)
    t.busy=nil
    if not packet then
      t.loading=nil
      if not err and type(raw)=='string' and #raw<=98304 then
        local ok,data=pcall(JSON.parse,raw)
        if ok and Store.validate(data,t.data.key) then
          t.data=data;t.group=nil
          U.report('trainer','loaded '..#data.groups..' groups / '..#t.zones..' turns')
          return
        end
      end
    elseif not err and raw=='OK' then
      if #t.queue>0 then archive(t,table.remove(t.queue,1)) end
      return
    end
    t.error=true
    U.report('trainer history',tostring(err or raw):sub(1,65))
  end
  local ok,err=pcall(ac.startBackgroundWorker,'ch_trainer_worker',cfg,done)
  if not ok then done(err) end
end
local function inside(z,x)
  local m=x.track
  if not x.line or not m.n or z.sign==0 or not ac.getTrackAISplineSides then return end
  local index=math.floor(((x.p/m.length+(m.start or 0))%1)*m.n+.5)%m.n+1
  local edge=require('ch_road').section(m,index)
  if edge.valid then return z.sign==1 and edge.left-x.line or edge.right+x.line end
end
local function init(o)
  local t={zones=C.build(o.track),data={groups={}},x={track=o.track,inside=inside},queue={},history=o.settings.history,recording=o.settings.telemetry}
  o.trainer=t
  local base=o.book and o.book.query
  if not base and #t.zones>0 and t.history and t.recording and o.rec and o.rec.dir and ac.startBackgroundWorker and JSON then
    base=require('ch_book').identity(o)
  end
  if #t.zones>0 and base and o.settings.history and o.settings.telemetry and ac.startBackgroundWorker and JSON then
    t.file={car=base.car,track=base.track,layout=base.layout,length=base.length,patch=base.patch,identity=base.identity,cache=base.cache}
    t.data.key=Store.identity(t.file);t.loading=true
    archive(t)
  end
  return t
end
-- Muting feedback must never break the current sample, group or archive.
function M.sync(o)
  local t=o.trainer
  if not t then return end
  local mode=o.settings.engineer==false and 1 or o.settings.trainerMode or 3
  if not o.settings.cornerReminder or mode~=t.mode then Cue.reset(t) end
  if mode~=t.mode then
    t.mode=mode;t.untilTime=nil;t.tip=nil;t.note=nil
  end
end
local function consecutive(t,r)
  return t.lastGroup==r.group and t.lastLap==r.lap-1 and t.lastSet==r.tyreSet
end
local function present(o,t,r,result,index)
  if not result or t.mode==1 then return end
  local tip={}
  for k,v in pairs(result) do tip[k]=v end
  if index then tip.title='S'..(index+1)..'  ·  '..result.title end
  Cue.note(o,t,r,tip)
  r.advised=true
  t.tip=tip;t.untilTime=o.t+require('ch_messages').coachSeconds
  U.report('trainer',fmt('lap=%d / %s / %s / peers=%d / %s',r.lap+1,tip.title,tip.id,tip.n,tip.detail))
end
local function checkpoint(o,t,r,index)
  if index<=(r.reported or -1) then return end
  r.reported=index
  if t.mode~=4 then return end
  local previous=consecutive(t,r) and t.sectors and t.sectors[index]
  local result=K.pick(r,previous,index)
  if result then
    r.suggestions=r.suggestions or {}
    r.suggestions[index]=result
    present(o,t,r,result,index)
  end
end
local function complete(o,t,r,ms)
  local last=consecutive(t,r) and t.last or nil
  local result,follow=K.finish(r,ms,last)
  if t.mode==4 then
    checkpoint(o,t,r,r.sector)
  elseif t.mode==3 then
    present(o,t,r,result)
  elseif t.mode==2 then
    local significant=K.pick(r,nil,nil,500)
    present(o,t,r,significant)
  end
  local clean,compared=r.clean or 0,r.compared or 0
  local why=t.mode==1 and 'тихий режим' or r.advised and 'есть совет'
    or clean==0 and 'нет чистых поворотов' or compared==0 and 'собираю базу'
    or t.mode==2 and 'ниже порога' or 'без замечаний'
  t.summary=fmt('Круг %d  ·  %s. Чистых поворотов %d из %d, со сравнением %d.',r.lap+1,why,clean,#t.zones,compared)
  t.note=t.mode~=1 and not r.advised and (clean==0 and 'Нет чистых зон' or compared==0 and 'База пополнена'
    or t.mode==2 and 'Ниже порога' or 'Без замечаний') or nil
  t.noteUntil=o.t+8
  U.report('training',fmt('lap=%d / %s / clean=%d/%d compared=%d / %s',r.lap+1,
    r.group.env.code or '-',clean,#t.zones,compared,why))
  t.lastLap=r.lap;t.lastSet=r.tyreSet;t.sectors=r.suggestions
  t.lastGroup=r.group;t.last=result;t.follow=follow;t.results=r.results
  if t.file and (next(r.packet.turns) or next(r.packet.sectors)) then
    archive(t,{env=r.group.env,packet=r.packet})
  end
end
local function blocked(o,s,c)
  local v,q=o.vehicle,o.damage
  if v.contact or v.hitEvent or (v.gain or 0)>.001 or v.pitLane or v.pitBox or (v.penaltyWarn and o.profile.type~=1)
    or q and ((q.bm or 0)>0 or (q.sm or 0)>0 or (q.engine or 0)>0 or (q.gear or 0)>0) then return true end
  for i=1,4 do
    local w=v.wheels[i]
    if w.blown or (w.susp or 0)>.005 or (v.damage[i] or 0)>5 then return true end
  end
  if (s.carsCount or 1)>1 then
    local grid=o.grid
    if not grid or (grid.nearN or 0)>0 then return true end
    local p=v.position
    for _,r in pairs(grid.candidates) do
      if p and r.x and not r.lane and (p.x-r.x)^2+(p.z-r.z)^2<24^2 then return true end
    end
  end
  return false
end
local function idle(t,reason)
  if t.run and not t.run.stopped then
    t.run.stopped=true
    U.report('training','lap='..(t.run.lap+1)..' / '..reason)
  end
  Cue.reset(t)
  t.note=nil;t.badge=reason
end
local function progress(t,r)
  local clean=r.clean or 0
  if r.badgeN~=clean then
    r.badgeN=clean
    r.badge=fmt('%s %s  %d/%d',next(r.group.turns) and 'Тренер' or 'Сбор',
      U.short(r.group.env.code or '',5),clean,#t.zones)
  end
  t.badge=r.badge
end
function M.update(o,s,c)
  local l,v=o.laps,o.vehicle
  if not v.driver or o.online
    or not l.hasLine or not o.track.length or o.profile.profile=='Drift'
    or (o.profile.type~=1 and o.profile.type~=3 and o.profile.type~=2 and o.profile.type~=4) then
    o.trainer=nil;return
  end
  local t=o.trainer
  if not t or t.history~=o.settings.history or t.recording~=o.settings.telemetry
      or not t.file and o.book and o.book.query and t.history and t.recording
        and #t.zones>0 and ac.startBackgroundWorker and JSON then t=init(o) end
  M.sync(o)
  if #t.zones==0 then t.badge='Нет поворотов';return end
  if t.loading then t.badge='Тренер · загрузка';return end
  if t.tip and (not t.untilTime or o.t>=t.untilTime or v.pitLane or v.pitBox) then t.tip=nil end
  t.reminder=nil;t.focus=nil
  if not v.compound or not l.ms or not l.n or not l.p or not v.speed or not v.steer or not v.brake or not v.gas then
    -- One missing frame must not silence the remainder of this lap.
    -- Exclude the interrupted corner, then resume at another valid entry.
    if t.run then
      t.run.sectorBad=true;t.run.turn=nil;t.run.avoid=(t.run.p or 0)+150
      t.run.gap=true
    end
    t.badge='Жду телеметрию';return
  end
  local r=t.run
  if r and l.resumed and r.segment~=l.segment and r.lap==l.n and r.tyreSet==o.tyreSet then
    -- K.step discards the interrupted turn and suppresses that sector.
    -- Clean, fully witnessed turns on either side can still be compared.
    r.segment=l.segment;r.gap=true;r.sectorBad=true
  end
  if r and (r.lap~=l.n or r.segment~=l.segment or r.tyreSet~=o.tyreSet) then
    if l.crossed and r.segment==l.segment and r.lap+1==l.n and r.tyreSet==o.tyreSet and not r.invalid then
      complete(o,t,r,l.previous)
    else idle(t,'Со старта круга') end
    t.run=nil;r=nil
  end
  -- The finish flag can arrive in the same frame as the last crossing.
  -- Keep the summary and do not start another lap after the chequered flag.
  if o.finished then t.run=nil;t.badge='Финиш';return end
  if not o.started or not (l.begin or l.resumed) or l.visited or v.pitLane or v.pitBox then
    idle(t,(v.pitLane or v.pitBox) and 'Тренер · боксы' or l.visited and 'Тренер · выезд' or 'Со старта круга')
    t.run=nil
    if not t.group or t.group.env.tyre~=v.compoundIndex or t.group.env.code~=v.compound then
      t.summary=nil
      t.group=K.group(t.data,env(o,s,c));t.last=nil;t.results=nil;t.follow=nil;t.sectors=nil
    end
    return
  end
  if not r then
    if l.ms>350 then t.badge='Со старта круга';return end
    local group=K.group(t.data,env(o,s,c))
    if t.group~=group then t.summary=nil;t.note=nil;t.last=nil;t.results=nil;t.follow=nil;t.sectors=nil end
    t.group=group
    r=K.new(t.zones,t.group,pressures(v),v.fuel)
    r.segment=l.segment;r.lap=l.n;r.tyreSet=o.tyreSet;r.checkAt=0
    t.run=r
  end
  local cut=(l.cut and not r.cut) or (c.lapCutsCount or 0)>(r.cuts or 0)
  r.cut=l.cut;r.cuts=c.lapCutsCount or 0
  if r.invalid then return end
  if o.t>=r.checkAt then
    r.checkAt=o.t+1.5
    if not K.matches(r.group.env,env(o,s,c)) then r.invalid=true;idle(t,'Смена условий');return end
  end
  if t.upcoming then Cue.step(o,t,r) end
  if not cut and not v.hitEvent and (not l.sector or l.sector==r.sector) and l.ms<(r.next or 0) and (c.wheelsOutside or 0)<3 then return end
  r.next=l.ms+31
  local x=t.x
  x.p=l.p*o.track.length;x.ms=l.ms;x.speed=v.speed;x.steer=v.steer;x.brake=v.brake;x.gas=v.gas
  x.sector=l.sector
  local gate=x.sector and l.sectors and x.sector<l.sectors and s.lapSplits and s.lapSplits[x.sector]
  x.split=gate and (gate-o.track.start)%1*o.track.length or nil
  x.block=r.gap or blocked(o,s,c);r.gap=nil
  x.dirty=cut or (c.wheelsOutside or 0)>=3
  x.tc=c.tractionControlInAction==true
  x.spin=abs(v.slip or 0)>6 or abs(v.wheels[3].slipRatio or 0)>.14 or abs(v.wheels[4].slipRatio or 0)>.14
  local p=v.position
  x.line=p and C.line(o.track,x.p,p.x,p.z)
  K.step(r,x)
  progress(t,r)
  if r.closedSector then checkpoint(o,t,r,r.closedSector) end
end
function M.summary(o)
  local t=o.trainer
  if not t then ui.textWrapped('Локальное сравнение с твоими чистыми прохождениями в кольцевых заездах офлайн.');return end
  if t.loading then ui.text('Загружаю историю поворотов…');return end
  if t.error then ui.textWrapped('История поворотов недоступна. Сравнение только в этой сессии.') end
  if #t.zones==0 then ui.textWrapped('Недостаточно данных о поворотах трассы.');return end
  if t.summary then ui.textWrapped(t.summary) end
  local recent=t.tip or t.last
  if recent then
    ui.textWrapped(recent.title..(recent.zone and recent.zone.way and '  ·  '..recent.zone.way or ''))
    ui.textWrapped(recent.short);ui.textWrapped(recent.detail)
  end
  if t.follow and t.follow.change and t.follow~=t.last then
    ui.text('Прошлый совет  ·  '..t.follow.name..'  '..K.delta(-t.follow.change))
  end
  local g=t.group
  if not g then return end
  local parts={}
  for i=1,8 do
    local v=g.sectors['S'..i]
    if v then parts[#parts+1]='S'..i..'  '..U.time(v) end
  end
  if #parts>0 then ui.textWrapped(table.concat(parts,'    ')) end
  if ui.button((t.more and 'Скрыть' or 'Показать')..' разбор поворотов') then t.more=not t.more end
  if not t.more then return end
  ui.textWrapped('Лучшее чистое прохождение, стабильная серия из трёх и последняя попытка. Состав '..(g.env.code or '—')..'.')
  for _,q in ipairs(t.zones) do
    local h=g.turns[q.key]
    local res=t.results and t.results[q.key]
    if h or res then
      ui.separator()
      ui.textWrapped(q.name..(q.way and '  ·  '..q.way or '')..'  ·  '..math.floor(q.first or 0)..' м от старта  ·  '..(h and h.count or 0)..' чистых')
      if h then
        ui.text('PR  '..U.time(h.best[1])..'     Серия  '..(h.stable and U.time(h.stable) or '—'))
      end
      if res then
        local a=res.row
        ui.textWrapped((res.dirty and 'С нарушением' or 'Последняя')..'  '..U.time(a[1])..'    '..(res.loss and K.delta(res.loss) or ''))
        if res.detail then ui.textWrapped(res.detail) end
        ui.textWrapped(fmt('Подход %d  ·  вход %d  ·  минимум %d  ·  выход %d км/ч',a[2],a[6],a[7],a[9]))
        if a[3]>=0 then ui.textWrapped(fmt('Тормоз %d–%d м  ·  пик %d%%  ·  %.2f с',a[3],a[4],a[5],a[17]/1000)) end
        if a[8]>=0 then ui.textWrapped('Газ 80% на '..a[8]..' м') end
        if a[13]~=-999 then
          ui.textWrapped(fmt('Руль на входе %.0f°  ·  от линии ИИ %.1f м %s',a[12],abs(a[13])*.1,
            a[13]>0 and 'влево' or a[13]<0 and 'вправо' or ''))
        end
        if a[22]~=-999 and a[22]>=0 then ui.textWrapped(fmt('До внутренней границы около %.1f м в точке минимума',a[22]*.1)) end
      end
    end
  end
end
return M

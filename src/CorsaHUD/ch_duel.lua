-- A selected recording controls only the comparison clock and its ghost.
-- Values in the driver's own book are never replaced by another car's lap.
local U=require('ch_utils')
local Profile=require('ch_ghost_profile')
local Capture=require('ch_capture')
local D={}
-- IDs 1…5 are persisted in settings. Keep them independent of menu order.
D.labels={'По шинам и условиям','Все категории','Эта машина','Текущие настройки','Другая машина','Рекорд категории'}
D.order={1,3,4,6,5,2}
function D.label(d,i)
  if i==6 and d.category then return D.labels[i]..' · '..d.category end
  return D.labels[i]
end
D.help={
  'Своя машина на текущих шинах в близких условиях.',
  'Самый быстрый твой круг среди всех машин на этой конфигурации.',
  'Твой лучший круг на этой машине с любыми настройками и шинами.',
  'Только тот же сетап, состав, холодные давления и настройки в кокпите.',
  'Выбери машину из своих записей на этой конфигурации трассы.',
  'Твой лучший круг в категории текущей машины на этой конфигурации трассы.'
}
local function state(o)
  if o.duel then return o.duel end
  local cfg=o.settings
  local key=Profile.key(o.profile.id,o.track.id,o.track.layout)
  local choice=cfg.ghostChoices and cfg.ghostChoices[key]
  local d={key=key,source=choice and choice.source or 1,id=choice and choice.id,
    current=o.profile.id,cars={},others={},byCar={},setups={},search=''}
  o.duel=d
  return d
end
D.state=state
local function clear(d)
  d.auto=nil;d.skipAuto=nil;d.noLocal=nil;d.noPath=nil;d.nextAuto=nil
  d.selected=nil;d.loaded=nil;d.request=nil;d.failed=nil;d.last=nil;d.finishTarget=nil
end
function D.choose(o,source,id)
  local d=state(o)
  if not D.labels[source] or id and (not Profile.car(id) or id==d.current) then return end
  id=id or d.id
  if source==5 and not id and #d.others==1 then id=d.others[1].car end
  if source==d.source and id==d.id then return end
  d.source=source;d.id=id;d.nextPoll=nil;d.search=''
  local cfg=o.settings
  cfg.ghostChoices=cfg.ghostChoices or {}
  cfg.ghostChoices[d.key]={source=source,id=id};cfg.dirty=true
  clear(d)
end
local function accept(winner,byCar)
  if type(winner)~='table' or not Profile.car(winner.car) or not U.num(winner.ms,10000,3600000)
      or type(winner.title)~='string' then return end
  if Profile.newer(winner,byCar[winner.car]) then byCar[winner.car]=winner end
end
local function index(d)
  d.byCar={};d.setups={};d.cars={};d.others={};d.nextAuto=nil;d.skipAuto=nil;d.noPath=nil
  local function include(g)
    if not g then return end
    for _,b in ipairs(g.cars) do accept(b,d.byCar) end
    for _,a in ipairs(g.setups) do
      if type(a.key)=='string' and a.lap.car==d.current and Profile.newer(a.lap,d.setups[a.key]) then
        d.setups[a.key]=a.lap
      end
    end
  end
  include(d.fresh);include(d.old)
  for _,b in pairs(d.byCar) do d.cars[#d.cars+1]=b end
  table.sort(d.cars,function(a,b)
    if a.ms==b.ms then return a.car<b.car end
    return a.ms<b.ms
  end)
  d.classBest=nil
  for _,b in ipairs(d.cars) do
    if b.car~=d.current then d.others[#d.others+1]=b end
    if (b.car==d.current or d.category and b.category==d.category)
        and (not d.classBest or b.ms==d.classBest.ms and b.car==d.current) then d.classBest=b end
  end
end
local function query(o)
  local q=o.book and o.book.query
  if not q or not q.path or not q.cache or not q.car or not q.track or not q.length then return end
  local models=ac.FolderID.ContentCars and ac.getFolder(ac.FolderID.ContentCars)
  return {car=q.car,track=q.track,layout=q.layout,length=q.length,patch=q.patch,identity=q.identity or '',
    path=q.path,skip=q.skip,cache=q.cache,line=o.track.start,models=models}
end
local function job(c,done)
  local function finish(error,raw)
    if not error and type(raw)=='string' and #raw<=1048576 then
      local ok,data=pcall(JSON.parse,raw)
      if ok and type(data)=='table' then return done(data) end
    end
    done(nil)
  end
  local ok=pcall(ac.startBackgroundWorker,'ch_ghost_worker',c,finish)
  if not ok then done(nil) end
end
local function scan(o,d,force)
  if d.scanning then return end
  if not ac.startBackgroundWorker then d.indexError=true;return end
  local revision=o.rec and o.rec.guideRevision or 0
  if not force and d.revision==revision then return end
  local c=query(o)
  if not c then return end
  c.recent=d.fresh~=nil and not force
  d.revision=revision;d.scanning=true;d.indexError=nil
  job(c,function(data)
    if o.duel~=d then return end
    d.scanning=nil
    if not data or not data.fresh then d.indexError=true;return end
    -- Only the current car could have written a lap while driving.
    if c.recent and d.fresh then
      for _,b in ipairs(d.fresh.cars) do
        if b.car~=d.current then data.fresh.cars[#data.fresh.cars+1]=b end
      end
    end
    d.fresh=data.fresh;d.old=data.old or d.old
    d.errors=data.errors;d.category=data.category
    local ok=pcall(index,d)
    if not ok then d.indexError=true;return end
    if d.source==5 and not d.id and #d.others==1 then D.choose(o,5,d.others[1].car) end
    U.report('comparison',string.format('%d cars / %d unreadable',#d.cars,data.errors or 0))
  end)
end
function D.browse(o,force)
  local d=state(o)
  if o.settings.ghost and o.settings.history and o.settings.engineer and not o.online and o.profile.type==1 and o.singlePractice~=false then
    scan(o,d,force)
  end
  if force then clear(d) end
  return d
end
local function same(a,b)
  return a==b or a and b and a.src==b.src and a.ms==b.ms and a.car==b.car and a.lap==b.lap and a.segment==b.segment
end
local function load(o,d,b)
  if same(d.selected,b) and not (d.failed and d.selected~=b) then return end
  d.selected=b;d.loaded=nil;d.failed=nil;d.request=nil
  if not b then return end
  local c=query(o)
  if not c then d.selected=nil;return end
  local token={}
  d.request=token
  c.pick=b
  job(c,function(r)
    if o.duel~=d or token~=d.request then return end
    d.request=nil
    if not r or r.missing or not same(r,b) or r.tyre~=b.tyre then d.failed=true;return end
    if type(r.trace)~='table' or #r.trace<2 or r.trace[#r.trace]~=r.ms then r.trace=nil;r.trail=nil end
    r.tag=Profile.tag(b.title)
    d.loaded=r
    U.report('comparison',b.car..' / '..U.time(b.ms)..(r.trail and ' / ghost' or r.trace and ' / clock' or ' / finish'))
  end)
end
local function build(o,d,now)
  local v=o.vehicle
  if d.set==o.tyreSet and d.inPit==v.pitLane and d.box==v.pitBox and d.nextPoll and now<d.nextPoll then return end
  d.set=o.tyreSet;d.inPit=v.pitLane;d.box=v.pitBox
  d.nextPoll=now+(v.pitBox and .45 or 1)
  local sample=o.rec and o.rec.ext
  local src=d.raw or sample and sample.setup
  -- Spinners are refreshed when leaving the garage or changing the set.
  if not src or src=='' or v.pitLane or v.pitBox or d.raw==nil or d.onSet~=o.tyreSet or d.depart~=v.pitLane or d.wasBox~=v.pitBox then
    local ok,text=pcall(Capture.setup)
    if ok then src=text end
  end
  d.raw=src;d.onSet=o.tyreSet;d.depart=v.pitLane;d.wasBox=v.pitBox
  d.setup=Profile.live(v,src)
end
-- Only a missing own ghost can trigger this. Prefer a full driving line.
-- Older records may be recoverable from the local review, so try those
-- second. Never switch the driver's saved mode, PR, coach or setup source.
local function alternate(d)
  if d.auto and d.selected and (d.failed or d.loaded and not d.loaded.trail) then
    d.skipAuto=d.skipAuto or {}
    d.skipAuto[d.selected.car]=true;d.nextAuto=nil
  end
  if d.nextAuto~=nil then return d.nextAuto or nil end
  local line,recoverable
  for _,b in ipairs(d.others) do
    if d.category and b.category==d.category and not (d.skipAuto and d.skipAuto[b.car]) then
      if b.geometry and b.hasModel then line=b;break end
      if b.geometry and not line then line=b end
      if b.timed and not recoverable then recoverable=b end
    end
  end
  d.nextAuto=line or recoverable or false
  return d.nextAuto or nil
end
function D.sync(o,s)
  local cfg,l=o.settings,o.laps
  l.duel=nil
  if not cfg.ghost or not cfg.engineer or not cfg.history or o.online or s.isReplayActive or s.isReplayOnlyMode
      or s.carsCount~=1 or s.raceSessionType~=1 or not o.vehicle.driver then
    o.duel=nil;return
  end
  local d=state(o)
  local choice=cfg.ghostChoices and cfg.ghostChoices[d.key]
  local source=choice and choice.source or 1
  if d.source~=source or d.id~=(choice and choice.id) then
    d.source=source;d.id=choice and choice.id;d.nextPoll=nil;clear(d)
  end
  local enabled=cfg.ghostAutoCar and (d.source==3 or d.source==1 and d.noLocal)
  if d.source==1 and not enabled then
    if d.auto then clear(d) end
    return
  end
  scan(o,d)
  local b
  if d.source==2 then b=d.cars[1]
  elseif d.source==6 then b=d.classBest
  elseif d.source==3 then b=d.byCar[d.current]
  elseif d.source==4 then
    build(o,d,o.t)
    b=d.setups[d.setup]
  elseif d.source==5 and d.id~=d.current then b=d.byCar[d.id] end
  -- A clock-only PR still deserves a chance to recover from local
  -- telemetry. If recovery failed, retain its clock when no stand-in
  -- exists. Never load the same irrecoverable PR on every frame.
  if enabled and b and same(d.selected,b) and (d.failed or d.loaded and not d.loaded.trail) then
    d.noPath=b
  end
  local auto=false
  if enabled and (not b or same(b,d.noPath)) then
    local other=alternate(d)
    if other or not b then b=other;auto=true end
  end
  if (auto or false)~=(d.auto or false) then d.last=nil;d.finishTarget=nil end
  d.auto=auto
  load(o,d,b)
  if not auto or d.loaded and d.loaded.trail then l.duel=d end
end
-- Freeze the actual opponent at the line. The new result can become the
-- next target while the previous gap is still being displayed.
function D.crossing(o)
  local l=o.laps
  local d=l.duel
  if not d then return end
  if l.crossed then
    d.finishTarget=d.loaded;d.finishLap=l.n;d.last=nil
  end
  if d.finishTarget and not l.pending then
    local b=d.finishTarget;d.finishTarget=nil
    if l.previousGood and not l.previousInvalid and d.finishLap==l.n and l.previous then
      d.last={gap=l.previous-b.ms,tag=b.tag,ms=b.ms,untilTime=o.t+4,lap=l.n}
    end
  end
  if d.last and (o.t>=d.last.untilTime or not l.begin or d.last.lap~=l.n or l.cut or l.visited) then d.last=nil end
end
function D.reason(d)
  if d.indexError then return 'Ошибка чтения истории','Ошибка архива' end
  if d.failed then return 'Запись изменилась. Обнови список.','Нет записи' end
  if d.request or not d.fresh then return 'Ищу подходящую запись…','Поиск записи' end
  if d.source==6 or d.auto and not d.selected then
    if not d.category then return 'Категория неизвестна. Выбери соперника вручную.','Класс неизвестен' end
    return 'В категории '..d.category..' пока нет подходящего круга на этой конфигурации.','Нет круга '..d.category
  end
  if d.source==5 and not d.id then
    if #d.others==0 then return 'Здесь пока нет чистого круга другой машины.','Нет других авто' end
    return 'Выбери машину для сравнения','Выбери машину'
  end
  if d.source==4 then
    if not d.setup then return 'Не удалось прочитать настройки или холодное давление.','Жду настройки' end
    return 'С такими настройками чистых кругов пока нет.','Нет совпадений'
  end
  return 'Нет подходящего круга на этой конфигурации трассы.','Нет записи'
end
return D

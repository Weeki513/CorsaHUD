 -- Offline. One approval covers submission, bounded recovery and retiring that exact preset after service.
-- An observed menu match and a completed service are different outcomes.
local U=require('ch_utils')
local Planner=require('ch_pit_plan')
local Menu=require('ch_pit_menu')
local Notices=require('ch_notices')
local O={}
local clock=os.preciseClock
local function receipt(t)
  local fuel=t[1]>0 and ('+'..t[1]..' л') or '0 л'
  local details={fuel}
  if t.replace then details[#details+1]=t[2]..' '..t[3]..'/'..t[4]..'/'..t[5]..'/'..t[6] end
  if t[7]~='NO' then details[#details+1]='кузов' end
  if t[8]=='YES' then details[#details+1]='подвеска' end
  if t[9]=='YES' then details[#details+1]='мотор' end
  if #details==1 then details[2]='шины оставить' end
  return table.concat(details,' · ')
end
local function alert(o,j)
  j.failed=true
  if o.settings.warn and o.visible then Notices.play(o,true,'pit-failed') end
end
local function write(j,stage,detail)
  U.report('pit',stage..' '..(detail or ''))
  if not j.folder or not io.saveAsync then return end
  j.rev=(j.rev or 0)+1
  local path=j.folder..'/order-'..j.token..'-'..j.rev..'.tsv'
  local body=table.concat({'#CHPIT','1',j.key or '',stage,U.clean(detail),j.target and Planner.summary(j.target) or '',
    tostring(j.target and j.target.lap or ''),tostring(j.seq or 0),tostring(os.time())},'\t')..'\n'
  pcall(io.saveAsync,path,body,function(err) if err then U.report('pit log',err) end end)
end
local function shutdown(j)
  if not j.active then return end
  j.active=false
  if j.base and not j.exited then
    pcall(io.save,j.base..'.stop','1',true)
  end
  j.due=nil
end
local function finish(o,j,stage,message,detail)
  shutdown(j)
  j.stage=stage;j.message=message;j.shownAt=o.t;j.untilTime=o.t+12
  write(j,stage,detail or message)
  if j.token then
    U.report('pit cost',string.format('%s · keys=%d samples=%d resync=%d peak=%.2fms (%s) readMain=%.2fms',
      stage,j.seq or 0,j.reads or 0,j.decisions.resyncs or 0,1000*(j.peak or 0),j.slowest or '-',1000*(j.ocr or 0)))
  end
end
local function dropReceipt(o,p)
  if o.engineer and o.engineer.saved==p then
    o.engineer.saved=nil;o.engineer.folded=nil;o.engineer.drift=nil
    if o.laps and o.laps.plan==p.lap then o.laps.plan=nil;o.laps.nextLabel=0 end
  end
end
local function abort(o,j,why)
  j.check=nil
  if j.cleanup then
    j.failed=true
    local message='В AC остался заказ'
    if why=='Настройки изменены' then
      message='В AC ручной план';j.failed=false
      if j.retract then
        o.owner=nil;o.inMenu=nil;o.lastMenu=nil;o.laneCheck=nil
        dropReceipt(o,j.retract)
      end
    end
    finish(o,j,'kept',message,why)
    return
  end
  local message=j.edited and 'Заказ не подтверждён · R3 открыть' or 'Заказ не передан · '..why
  alert(o,j)
  finish(o,j,'stopped',message,j.readError and (why..' ['..j.readError..']') or why)
end
function O.cancel(o,reason)
  local j=o.order
  if j and j.active then abort(o,j,reason or 'Ввод отменён') end
end
function O.reset(o)
  O.cancel(o,'Заезд изменился')
  o.order=nil;o.inMenu=nil;o.lastMenu=nil;o.laneCheck=nil;o.retire=nil;o.owner=nil
end
function O.supported(kind)
  return kind==1 or kind==3
end
local function allowed(o,s,initial)
  if not o.settings.pitKeys or not o.settings.enabled or not o.settings.engineer then return nil,'Автоввод выключен' end
  if not s or not O.supported(s.raceSessionType) or s.raceSessionType~=o.profile.type
     or s.isOnlineRace or s.isReplayActive or s.isReplayOnlyMode or not s.isLive then return nil,'Только офлайн Practice / Race' end
  if s.isInMainMenu or s.isLookingAtSessionResults or s.isPaused or not s.isSessionStarted or s.isSessionFinished or not s.isWindowForeground then return nil,'Окно игры неактивно' end
  local uiState=ac.getUI()
  if uiState.wantCaptureKeyboard or uiState.appsHidden or uiState.uiHidden then return nil,'Ввод занят' end
  local c=ac.getCar(0)
  if not c or not c.isUserControlled or c.isAIControlled or c.isInPit or c.isRaceFinished or not c.physicsAvailable then return nil,'Нет управления' end
  if initial and (s.needsDPad or c.isInPitlane) then return nil,'Закрой пит-меню' end
  if s.raceFlagType==4 then return nil,'Пит-лейн закрыт' end
  if not ac.makeSimpleScreenshot or not ac.ScreenshotFormat or not ac.ScreenshotFormat.BMP or not os.runConsoleProcess then return nil,'CSP без автоввода' end
  return true
end
local function launch(o,j)
  local root=U.root()
  local app=ac.getFolder(ac.FolderID.ACAppsLua)
  if not root or not app or not io.fileExists(app..'/CorsaHUD/CHPit.exe') or not U.ensure(root) or not U.ensure(root..'/pit') then
    return abort(o,j,'Нет модуля ввода')
  end
  j.token=string.format('%010d%06d',os.time(),math.floor(clock()*1000000)%1000000)
  j.folder=root..'/pit';j.base=j.folder..'/q'..j.token
  j.cmd=j.base..'.cmd1';j.ack=j.base..'.ack000';j.tmp=j.base..'.new'
  local cfg=io.load(ac.getFolder(ac.FolderID.ACDocuments)..'/cfg/extension/state/imgui_settings.ini','')
  local x,y=cfg:match('PITS=([%.%d]+),([%.%d]+)')
  j.x=tonumber(x);j.y=tonumber(y)
  j.active=true;j.stage='relay';j.next=clock();j.deadline=j.next+9;j.limit=j.next+27
  j.message='Проверяю пит-меню…'
  write(j,j.cleanup and 'clear-begin' or 'accepted',Planner.summary(j.target))
  local file=(app..'/CorsaHUD/CHPit.exe'):gsub('/','\\')
  local wd=j.folder:gsub('/','\\')
  os.runConsoleProcess({filename=file,workingDirectory=wd,arguments={j.token},timeout=28500,terminateWithScript=true},
    function(err,res)
      j.exited=true
      if j.active then j.processError=err or 'relay '..tostring(res and res.exitCode or '?') end
    end)
end
function O.submit(o,a,p)
  if o.order and o.order.active then return end
  local s=ac.getSim()
  local j={key=o.rec and o.rec.key,stage='local',seq=0,decisions={},accepted=o.t,shownAt=o.t,untilTime=o.t+9,litres=p.fuel or 0,visit=p.practiceVisit,goal=p.practiceTarget}
  o.order=j;o.laneCheck=nil
  local function blocked(reason)
    j.message=(j.litres>0 and ('+'..j.litres..' л  ·  ') or '')..'Не передано  ·  '..reason
    if o.settings.pitKeys then alert(o,j) end
    U.report('pit','blocked mode='..tostring(o.profile.type)..' fuel='..j.litres..' '..reason)
  end
  if not O.supported(o.profile.type) then return blocked('Режим без заказа') end
  local ok,why=allowed(o,s,true)
  if not ok then return blocked(why) end
  local t,msg=Planner.target(o,a,p)
  if not t then return blocked(msg) end
  if t[1]==0 and not t.replace and t[7]=='NO' and t[8]=='NO' and t[9]=='NO' then
    return blocked('Работы не выбраны')
  end
  if p.unreachable or p.fuel and p.free and p.fuel>p.free then return blocked('Проверь топливо') end
  j.target=t;o.retire=nil
  local start=clock()
  local success,err=pcall(launch,o,j)
  j.peak=clock()-start;j.slowest='start'
  if not success then U.report('pit error',err);abort(o,j,'Модуль недоступен') end
end
local keyNames={D='Down',U='Up',L='Left',R='Right'}
local function held(except)
  if ac.isKeyPressed and ui and ui.KeyIndex then
    for k,v in pairs(keyNames) do
      if k~=except and ac.isKeyPressed(ui.KeyIndex[v]) then return true end
    end
    if ac.isKeyPressed(ui.KeyIndex.Escape) or ac.isKeyPressed(ui.KeyIndex.Return) then return true end
  end
end
local function issue(o,j,now)
  local k=j.batch:sub(1,1)
  if j.seq>=180 or held() then return abort(o,j,'Вмешательство в меню') end
  j.seq=j.seq+1
  j.ack=j.base..string.format('.ack%03d',j.seq)
  if io.fileExists(j.ack) then return abort(o,j,'Повтор команды') end
  if not io.save(j.tmp,string.format('%03d%s',j.seq,k),true) or not io.move(j.tmp,j.cmd,true) then
    return abort(o,j,'Запрос не доставлен')
  end
  if k=='L' or k=='R' then
    j.edited=true
    -- Save just the expected range of a partially transmitted step. An
    -- ambiguous or foreign menu cannot become ours by a failed key press.
    if not j.cleanup then
      local d=j.decisions
      o.owner={target=j.target,token=j.token,raw=j.lastRead,edit=d.edit,expected=d.expected}
    end
    -- Once the native preset might have changed, a previous match expires.
    o.inMenu=nil;o.lastMenu=nil
  end
  j.batch=j.batch:sub(2);j.keyDown=k;j.stage='wait';j.deadline=now+.8;j.next=now+.048
end
local function read(o,j,now)
  j.stage='image';j.deadline=now+1.8;j.next=now
  ac.makeSimpleScreenshot(ac.ScreenshotFormat.BMP,function(err,data)
    if not j.active or o.order~=j or j.stage~='image' then return end
    local begin=clock()
    j.reads=(j.reads or 0)+1
    local function ready(raw,reason,partial)
      if not j.active or o.order~=j or j.stage~='image' or j.got then return end
      j.partial=partial;j.got=true
      if not raw then j.problem=reason or 'frame' else j.raw=raw end
    end
    if err or not data then return ready(nil,err) end
    local ok=pcall(Menu.request,data,j.x,j.y,ready)
    j.ocr=math.max(j.ocr or 0,clock()-begin)
    if not ok then ready(nil,'request') end
  end)
end
local function step(o,j,s)
  local now=clock()
  local ok,reason=allowed(o,s,false)
  if not ok then return abort(o,j,reason) end
  if j.processError then return abort(o,j,j.processError) end
  if j.cleanup and (o.vehicle.pitLane or o.vehicle.pitBox) then return abort(o,j,'Пит-лейн') end
  if now>j.limit or now>j.deadline then return abort(o,j,'Истекло время '..j.stage) end
  if j.open and not s.needsDPad then return abort(o,j,'Меню закрылось') end
  if held(j.keyDown) then return abort(o,j,'Ручное управление') end
  if now<j.next then return end
  if j.stage=='relay' or j.stage=='wait' then
    j.next=now+.012
    if not io.fileExists(j.ack) then return end
    j.keyDown=nil;j.deadline=now+1
    if j.stage=='relay' then
      if s.needsDPad then return abort(o,j,'Меню занято') end
      j.batch='D'
      return issue(o,j,now)
    end
    j.stage='ready';j.next=now+(#j.batch>0 and .048 or .085)
  elseif j.stage=='ready' then
    if not s.needsDPad then
      if now+0.5>j.deadline then return abort(o,j,'Пит-меню не открыто') end
      return
    end
    j.open=true
    if #j.batch>0 then return issue(o,j,now) end
    read(o,j,now)
  elseif j.stage=='image' and j.got then
    local raw=j.raw
    j.raw=nil;j.got=nil
    if not raw then
      -- On two equal readings of all eight other values and preset row,
      -- move the focus down once. The red background improves contrast.
      -- No value can change until a fresh full reading has succeeded.
      local a=j.partial
      j.partial=nil
      if a and a.cursor==0 and j.seq==1 and not j.edited and not j.decisions.before then
        local tag=a.preset..'/'..a.x..'/'..a.y..'/'..Planner.signature(a)
        if tag==j.focusCandidate then
          j.focus=tag;j.retry=nil;j.batch='D'
          U.report('pit read','focus '..tostring(j.problem))
          return issue(o,j,now)
        end
        j.focusCandidate=tag
      else j.focusCandidate=nil end
      if (j.retry or 0)<4 then
        j.retry=(j.retry or 0)+1;j.stage='ready';j.next=now+.05*j.retry;j.deadline=now+1.2;return
      end
      U.report('pit read',j.problem)
      local code=tostring(j.problem or '')
      j.readError=code:match('^([%w/]+)')
      return abort(o,j,code:find('^read1/') and 'Строка топлива не читается' or 'Меню не распознано')
    end
    if j.focus then
      local n=raw[1];raw[1]=nil
      local tag=raw.preset..'/'..raw.x..'/'..raw.y..'/'..Planner.signature(raw)
      raw[1]=n
      if raw.cursor~=1 or tag~=j.focus then return abort(o,j,'Проверь строку топлива') end
      j.focus=nil
    end
    if not j.layout then
      j.layout=raw.wings or 0
      U.report('pit form','wings='..j.layout..' '..(raw.aero or ''))
    end
    j.retry=nil;j.x=raw.x;j.y=raw.y
    if raw.extra and not j.detail then j.detail=true;U.report('pit read','signed litres + '..raw[1]) end
    local d=j.decisions
    if j.cleanup and not j.ownershipChecked then
      local normalized=Planner.normalize(j.target,raw)
      -- After service AC can reset inactive rows itself. Before service
      -- even one changed row means we no longer own the approved order.
      if not normalized or j.retract and Planner.signature(raw)~=Planner.signature(j.original)
          or not (Planner.belongs(j.original,raw) or j.source.edit and
          Planner.recover(j.source.target,raw,{before=j.original,edit=j.source.edit,expected=j.source.expected})) then
        return abort(o,j,'Настройки изменены')
      end
      local sample=raw.preset..'/'..Planner.signature(raw)..'/'..raw.cursor
      if not j.ownershipTag then
        j.ownershipTag=sample;j.stage='ready';j.next=now+.075;j.deadline=now+1.2
        return
      end
      if j.ownershipTag~=sample then return abort(o,j,'Настройки изменены') end
      j.ownershipChecked=true
    end
    local batch,errorText=Planner.next(j.target,raw,d)
    if not batch and not j.final and Planner.recover(j.target,raw,d) then
      -- The cursor or a digit may be one render behind. No new input
      -- until two independent reads acknowledge the same full state.
      local sample=raw.preset..'/'..Planner.signature(raw)..'/'..raw.cursor
      if j.recheck~=sample then
        j.rechecks=(j.rechecks or 0)+1
        if j.rechecks>8 then return abort(o,j,'Меню нестабильно') end
        j.recheck=sample;j.stage='ready';j.next=now+.115;j.deadline=now+1.4
        return
      end
      write(j,'resync',string.format('%s row=%d/%d now=%s',errorText,raw.cursor,d.cursor or -1,Planner.summary(raw)))
      Planner.resume(d)
      batch,errorText=Planner.next(j.target,raw,d)
    end
    j.recheck=nil
    if not batch then
      U.report('pit stop',tostring(errorText)..' row='..raw.cursor..' expected='..tostring(d.cursor)..' values='..Planner.signature(raw))
      return abort(o,j,errorText)
    end
    j.lastRead=raw
    if not j.cleanup and j.edited then o.owner={raw=raw,token=j.token,target=j.target} end
    if batch=='' then
      -- Confirm the final value a second time before displaying a receipt.
      local last=raw.preset..'/'..Planner.signature(raw)
      if not j.final then
        j.final=last;j.stage='ready';j.next=now+.085;j.deadline=now+1.8;return
      end
      if last~=j.final then return abort(o,j,'Заказ изменился') end
      if j.cleanup then
        o.owner=nil;o.inMenu=nil;o.lastMenu=nil;o.laneCheck=nil
        if j.retract then dropReceipt(o,j.retract) end
        finish(o,j,'cleared',j.retract and 'Долив снят в AC' or 'Пит-меню сброшено',Planner.summary(raw))
        j.untilTime=o.t+(j.retract and 6 or 0)
        return
      end
      o.owner={raw=raw,token=j.token,target=j.target}
      j.check=true
      j.receipt=receipt(j.target)
      o.inMenu=j;o.lastMenu=j.receipt
      return finish(o,j,'matched','В AC  ·  '..j.receipt,Planner.summary(raw))
    end
    if j.final then return abort(o,j,'Заказ изменился') end
    j.batch=batch;j.message=j.cleanup and 'Сброс меню для следующего пита' or 'Передаю заказ в AC…' 
    issue(o,j,now)
  end
end
-- CSP 3249 can omit onTyresSetChange for M → M. Take one snapshot on
-- arrival and only infer a set in the box, with a stable compound ID.
-- Hot PSI is deliberately ignored: cooling and braking can change it.
function O.sameCompoundChange(o)
  local v=o.vehicle
  -- isInPit can flicker off as the car rolls past the marker. Keep the
  -- approach sample until the end of this slow stop, not only inside the box.
  if not (v.pitBox or v.pitLane) or (v.speed or 999)>=35 then
    o.boxTyres=nil
    return false
  end
  local b=o.boxTyres
  if not b then
    b={set=o.tyreSet,index=v.compoundIndex}
    o.boxTyres=b
    for i=1,4 do
      local w=v.wheels[i]
      b[i]={static=w.static,wear=w.wear,km=w.virtualKM}
    end
    return false
  end
  if (v.speed or 999)>=3 or b.set~=o.tyreSet or b.index==nil or b.index~=v.compoundIndex then return false end
  local reset=0
  for i=1,4 do
    local old,w=b[i],v.wheels[i]
    if old.static and w.static and math.abs(old.static-w.static)>.05 then return true end
    if (old.wear and old.wear>.0005 and w.wear and w.wear<.0001)
      or (old.km and old.km>.25 and w.virtualKM and w.virtualKM<.03) then reset=reset+1 end
  end
  return reset>=2
end
-- Require an observed state change for each requested type of repair.
-- A green tick for an already intact component would be misleading.
local function inspect(v,t)
  local body,susp
  if t[7]~='NO' then
    body=0
    for i=1,4 do
      if t.body==5 or t.body==4 and i<3 or i==t.body-1 then
        if not v.damage[i] then body=nil;break end
        body=math.max(body,v.damage[i])
      end
    end
  end
  if t[8]=='YES' then
    susp=0
    for i=1,4 do
      local d=v.wheels[i].susp
      if not d then susp=nil;break end
      susp=math.max(susp,d)
    end
  end
  return body,susp
end
-- Record the last rolling approach. At Monza isInPit dropped at 9.6 km/h
-- and service started before our first stationary sample. Merely stopping in
-- the lane never verifies work. Require a physical change outside the box.
local function approach(o,j)
  local v=o.vehicle
  j.startFuel=v.fuel;j.before=v.compoundIndex;j.startSet=o.tyreSet
  j.beforeLife=v.engine;j.beforeBody,j.beforeSusp=inspect(v,j.target)
  j.approach=o.t
end
local function changed(o,j)
  local v=o.vehicle
  if j.startFuel and v.fuel and v.fuel>j.startFuel+.24
    or j.startSet and j.startSet~=o.tyreSet or j.before and v.compoundIndex and v.compoundIndex~=j.before
    or j.beforeLife and v.engine and v.engine>j.beforeLife+.1 then return true end
  local body,susp=inspect(v,j.target)
  return body and j.beforeBody and j.beforeBody-body>.05
    or susp and j.beforeSusp and j.beforeSusp-susp>.001
end
local function service(o,j)
  local v,t=o.vehicle,j.target
  local inLane=v.pitLane or v.pitBox
  local speed=v.speed or 999
  if inLane then j.wasLane=true end
  local parked=inLane and speed<3
  if inLane and not j.arrive then
    if not j.approach or speed>=6 then approach(o,j) end
    -- Keep the baseline while stopped. AC can repair body and suspension
    -- several seconds after refuelling, with isInPit false throughout.
    if parked and (v.pitBox or changed(o,j)) then
      j.arrive=o.t
      write(j,'box','fuel='..tostring(j.startFuel)..(v.pitBox and ' marker' or ' telemetry'))
    end
  end
  if parked and j.arrive then
    if v.fuel then j.top=math.max(j.top or 0,v.fuel) end
    j.left=nil
  elseif j.arrive then
    j.left=j.left or o.t
    if o.t-j.left<1.2 then return end
  elseif j.wasLane and not inLane then
    j.check=nil;finish(o,j,'missed','Пит-лейн  ·  Остановка не подтверждена')
    return
  else return end
  local issues={}
  if t[1]>0 and (not j.startFuel or not j.top or math.abs(j.top-j.startFuel-t[1])>.24
    or not v.fuel or v.fuel<j.startFuel+t[1]-1.2) then issues[#issues+1]='топливо' end
  if t[1]==0 and j.top and j.startFuel and j.top-j.startFuel>.24 then issues[#issues+1]='лишний долив' end
  if not t.replace and ((j.before and v.compoundIndex~=j.before) or o.tyreSet~=j.startSet) then
    issues[#issues+1]='шины заменены'
  end
  if t.replace then
    if v.compoundIndex~=t.index or (j.before==t.index and o.tyreSet==j.startSet) then issues[#issues+1]='шины' end
    for i=1,4 do
      local w=v.wheels[i]
      if not w.static or math.abs(w.static-t[i+2])>.05 then issues[#issues+1]='PSI';break end
    end
  end
  local body,susp=inspect(v,t)
  local unobserved=false
  if t[7]~='NO' then
    if not body or body>.05 then issues[#issues+1]='кузов'
    elseif not j.beforeBody or j.beforeBody<=.05 then unobserved=true end
  end
  if t[8]=='YES' then
    if not susp or susp>.001 then issues[#issues+1]='подвеска'
    elseif not j.beforeSusp or j.beforeSusp<=.001 then unobserved=true end
  end
  if t[9]=='YES' then
    if not v.engine or v.engine<999 then issues[#issues+1]='мотор'
    elseif not j.beforeLife or j.beforeLife>=999 then unobserved=true end
  end
  if parked then
    if #issues>0 or unobserved then j.stable=nil;return end
    j.stable=j.stable or o.t
    if o.t-j.stable<1.2 then return end
  end
  j.check=nil
  if #issues>0 then alert(o,j);finish(o,j,'partial','Не подтверждено · '..table.concat(issues,', '))
  elseif unobserved then finish(o,j,'nominal','Состояние в норме  ·  Ремонт не подтверждён')
  else
    local message='Выполнено  ·  '..(j.receipt or receipt(t))
    if t[1]>0 and v.fuel and not t.replace and t[7]=='NO' and t[8]=='NO' and t[9]=='NO' then
      message=string.format('Выполнено  ·  +%d л  ·  в баке %.1f л',t[1],v.fuel)
    end
    finish(o,j,'verified',message)
  end
end
-- Read back the preset on entry even after an interrupted submission.
-- This path never sends keys. A previous order can persist across several
-- visits and must not be presented as the result of a later button press.
local function inspectLane(o,s,j)
  local v=o.vehicle
  if not v.pitLane and not v.pitBox then
    if o.laneCheck then
      j.leftLane=true
      o.laneCheck=nil
    end
    return
  end
  if (j.stage=='verified' or j.stage=='partial' or j.stage=='nominal') and not j.leftLane then
    if o.laneCheck then o.laneCheck.warning=nil;o.laneCheck.done=true end
    return
  end
  local a=o.laneCheck
  if not a then a={attempts=0,due=o.t+.24,start=o.t};o.laneCheck=a end
  if v.pitBox or a.done then return end
  if a.busy and o.t-a.busy<1.7 then return end
  if a.attempts>=5 or o.t-a.start>7 then
    a.done=true
    write(j,'lane-unread',a.reason or 'not visible')
    -- Losing a redundant read cannot invalidate a confirmed hand-off.
    -- Reserve a warning for actual disagreement or an unconfirmed order.
    if j.failed or not (j.check or o.inMenu) then
      a.warning='На въезде заказ не подтверждён'
      if o.settings.warn then Notices.play(o,true,'pit-check') end
    else a.unread=true end
    return
  end
  if o.t<a.due or not s.needsDPad then return end
  local ready,reason=allowed(o,s,false)
  if not ready then a.reason=reason;return end
  a.busy=o.t;a.attempts=a.attempts+1;a.due=o.t+.35*a.attempts
  local pass=a.attempts
  local function checked(raw,why)
    if a~=o.laneCheck or o.order~=j or a.done or pass~=a.attempts or o.vehicle.pitBox then return end
    a.busy=nil
    if not raw then a.reason=why or 'frame';return end
    local tag=raw.preset..'/'..Planner.signature(raw)
    if tag~=a.sample then a.sample=tag;a.due=o.t+.14;a.reason='menu changing';return end
    a.done=true;a.litres=raw[1];a.warning=nil
    write(j,'lane',Planner.summary(raw))
    -- A missed keystroke can leave a strictly partial, but known, order.
    -- Adopt the last observed state only inside that exact step's bounds.
    if o.owner then
      local u=o.owner
      local test={}
      for k,v in pairs(raw) do test[k]=v end
      local ok=Planner.normalize(u.target,test)
      if ok and (Planner.belongs(u.raw,test) or (u.edit and Planner.recover(u.target,test,
          {before=u.raw,edit=u.edit,expected=u.expected}))) then
        u.raw=test;u.edit=nil;u.expected=nil
      else o.owner=nil end
    end
    local missing=(j.litres or 0)>0 and raw[1]~=j.litres
    if missing then
      a.warning='В AC '..raw[1]..' л  ·  Заказано +'..j.litres..' л'
    elseif (not j.check and not o.inMenu) or j.failed then
      a.warning='В меню AC  ·  '..raw[1]..' л  ·  Шины '..(raw[2]=='NOCHANGE' and 'оставить' or raw[2])..'  ·  Без сверки'
    elseif j.check and j.target then
      local read=Planner.normalize(j.target,raw)
      if not read or not Planner.match(j.target,read) then a.warning='В AC изменён заказ' end
    end
    if a.warning and o.settings.warn then Notices.play(o,true,'pit-check') end
  end
  ac.makeSimpleScreenshot(ac.ScreenshotFormat.BMP,function(err,data)
    if a~=o.laneCheck or o.order~=j or a.done or pass~=a.attempts then return end
    if err or not data then return checked() end
    if not pcall(Menu.request,data,j.x,j.y,checked) then checked() end
  end)
end
-- On service completion, stop comparing all future visits against the
-- expired request. An independent guarded transaction neutralizes only
-- a preset observed to belong to this approval. Leave manual changes alone.
local function consumed(o,j,v)
  if j.closed then return end
  j.closed=true;j.check=nil;j.leftLane=true
  o.inMenu=nil;o.lastMenu=nil;o.laneCheck=nil
  local a=o.engineer
  if a then
    if a.saved and a.saved.lap and o.laps and a.saved.lap==o.laps.plan then o.laps.plan=nil end
    a.saved=nil;a.folded=nil;a.offeredVisit=nil
    if j.stage=='missed' then a.mask=nil end
    if a.screen=='saved' then a.screen=nil end
  end
  local u=o.owner
  if u and u.raw and u.target and u.target.sku then
    o.retire={owner=u,due=o.t+.45}
  end
end
local function clearOwned(o,u,retract)
  local j={key=o.rec and o.rec.key,stage='local',seq=0,decisions={},litres=0,
    cleanup=true,original=u.raw,source=u,target=Planner.neutral(u.target),priorStage=o.order.stage,
    retract=retract}
  o.retire=nil;o.order=j
  local ok,err=pcall(launch,o,j)
  if not ok then U.report('pit cleanup',err);abort(o,j,'Модуль недоступен') end
end
-- Explicit recall is narrower than post-service cleanup: only an intact,
-- matched, fuel-only receipt may be withdrawn. Re-read twice before input.
function O.canRecall(o,p)
  local u,j=o.owner,o.order
  local t=u and u.target
  return o.profile.type==3 and p and not p.manualFuel and p.mode==1 and p.tyre==0 and p.body==1
    and not p.engine and not p.susp and j and j.check and j.stage=='matched' and not j.closed
    and not j.active and not j.arrive and not j.wasLane and o.inMenu==j and u and u.raw and t
    and t==j.target and j.token and u.token==j.token and t[1]>0 and t[1]==p.fuel and t[2]=='NONE'
    and t[7]=='NO' and t[8]=='NO' and t[9]=='NO'
end
function O.recall(o,p)
  if not O.canRecall(o,p) or held() or not allowed(o,ac.getSim(),true) then return false end
  clearOwned(o,o.owner,p)
  return true
end
local function retire(o,s)
  local q=o.retire
  if not q or o.t<q.due then return end
  if o.vehicle.pitBox or o.vehicle.pitLane then return end
  q.by=q.by or o.t+55
  if o.owner~=q.owner or o.t>q.by or o.finished or o.online then
    o.retire=nil
    if o.owner==q.owner then
      local j=o.order
      j.failed=true;j.message='В AC мог остаться заказ';j.shownAt=o.t;j.untilTime=o.t+8
      write(j,'clear-skipped','no safe window')
    end
    return
  end
  if s.needsDPad or held() or
      o.engineer and (o.engineer.screen or o.engineer.pressed) or not allowed(o,s,true) then return end
  clearOwned(o,q.owner)
end
function O.update(o,s,slow)
  local j=o.order
  if not j then return end
  if j.active then
    local start,stage=clock(),j.stage
    local ok,err=pcall(step,o,j,s)
    local duration=clock()-start
    if duration>(j.peak or 0) then j.peak=duration;j.slowest=stage end
    if not ok then U.report('pit error',err);abort(o,j,'Ввод недоступен') end
  elseif slow then
    if j.cleanup then return end
    if j.closed then return retire(o,s) end
    local v=o.vehicle
    local checked=o.inMenu or (j.check and j)
    if checked and checked.check then
      service(o,checked)
      if not checked.check then
        o.inMenu=nil
        -- A drive through the pit lane does not service or renew a visit.
        if checked.arrive or checked.stage=='missed' then consumed(o,j,v);return end
      end
    end
    if j.failed then
      if (v.pitBox or v.pitLane) and (v.speed or 999)<3 then
        j.failedPark=j.failedPark or o.t
        if v.fuel then
          j.startFuel=j.startFuel or v.fuel
          j.seenFuel=math.max(j.seenFuel or 0,v.fuel-j.startFuel)
          if j.seenFuel>.24 then j.seenLabel=string.format('Фактически +%.1f л',j.seenFuel) end
        end
      elseif j.failedPark and not v.pitBox and not v.pitLane then
        local msg=j.seenLabel or 'Заказ завершён без сверки'
        finish(o,j,'observed',msg)
        consumed(o,j,v);return
      end
    end
    if j.target or j.failed or o.lastMenu then inspectLane(o,s,j) end
  end
end
return O

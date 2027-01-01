-- One episode per wheel and cause. Muting or clearing a condition never
-- leaves an obsolete message in the queue. The viewport decides capacity.
local P,C
local U=require('ch_utils')
local life=require('ch_messages').noticeSeconds
local N={}
local names={'ПЛ','ПП','ЗЛ','ЗП'}
local kinds={
  {'Прокол','Замени шину','red',0},
  {'Перегрев','Охлади шины','red',1},
  {'Износ','Смени шины','red',.3},
  {'Высокое PSI','Выше цели','amber',20},
  {'Низкое PSI','Ниже цели','frost',20}
}
-- The two radio pulses are one sample. A late frame cannot swallow the second.
local function load(o,radio)
  local key=radio and 'radio' or 'chime'
  -- CSP 3249 sometimes leaves a completed one-shot in a stopped FMOD
  -- channel. Retire it only on the next alert, outside the frame hot path.
  if o[key] then
    local old=o[key]
    if not old.dispose then return old end
    if o.audioCheck==old then o.audioCheck=nil end
    o[key]=nil
    pcall(function() old:dispose() end)
  end
  local file=ac.getFolder(ac.FolderID.ACAppsLua)..'/CorsaHUD/'..(radio and 'ch-radio.wav' or 'ch-alert.wav')
  local event=ac.AudioEvent.fromFile({filename=file,use3D=false,loop=false,useOcclusion=false},false)
  if not event or not event:isValid() then error('audio unavailable: '..key) end
  event.cameraExteriorMultiplier=1;event.cameraInteriorMultiplier=1;event.cameraTrackMultiplier=1
  o[key]=event
  return event
end
local function sound(o,radio,why,now)
  local event=load(o,radio)
  event.volume=(o.settings.soundLevel or 90)*.01
  event:start()
  o.audioCheck=event;o.checkAt=now+.045
  U.report('chime',why..' start '..(radio and 'double' or 'single')..' volume='..(o.settings.soundLevel or 90))
end
local function chime(o,two,why)
  if not o.settings.audio then return end
  local now=os.preciseClock()
  if o.lastPing and now-o.lastPing<(o.lastRadio and .57 or .36) and (not two or o.lastRadio) then return end
  o.lastPing=now;o.lastRadio=two or false
  local ok,err=pcall(sound,o,two,why or 'tyre',now)
  o.soundFailed=not ok
  if not ok then U.report('chime',err) end
end
function N.tick(o)
  if not o.audioCheck or os.preciseClock()<o.checkAt then return end
  local event=o.audioCheck
  o.audioCheck=nil
  local ok,running=pcall(function() return event:isPlaying() end)
  if ok then U.report('chime','playing='..tostring(running)..' afterMs='..math.floor((os.preciseClock()-o.lastPing)*1000+.5)) end
end
function N.preview(o)
  o.lastPing=nil
  chime(o,true,'preview')
end
N.play=chime
function N.reset(o)
  o.notices=nil;o.service=nil;o.servicedFlag=nil;o.audioCheck=nil;o.lastPing=nil;o.lastRadio=nil
  o.power=nil;o.susp=nil;o.bodyAlert=nil;o.mechanics=nil;o.noRPM=nil;o.newDamage=nil;o.failedPower=nil
end
-- Read one-frame race flags at the simulation cadence. ReturnToPits (8)
-- is not evidence of damage. Retain the call, not a guessed penalty timer.
function N.capture(o)
  local v=o.vehicle
  local f=v.raceFlag
  if not o.started or o.finished or not o.settings.warn or not o.settings.health then
    o.service=nil;o.servicedFlag=nil;return
  end
  if v.pitBox or f==11 then
    o.service=nil;o.servicedFlag=f;return
  end
  if f==o.servicedFlag then return end
  o.servicedFlag=nil
  if f~=8 and f~=9 then return end
  local pin=o.service
  if pin and pin[f] then return end
  if not pin then
    pin={lap=o.laps and o.laps.lap}
    o.service=pin
  end
  pin[f]=true
  pin.text=pin[9] and (pin[8] and 'В БОКСЫ  ·  НЕИСПРАВНОСТЬ' or 'НЕИСПРАВНОСТЬ') or 'ВЫЗОВ В БОКСЫ'
  pin.stamp=pin.lap and ('Сигнал на круге '..pin.lap) or nil
  chime(o,true,'race-flag')
end
function N.release(o)
  N.reset(o)
  if o.chime then pcall(function() o.chime:dispose() end);o.chime=nil end
  if o.radio then pcall(function() o.radio:dispose() end);o.radio=nil end
end
-- A tyre can leave the blankets inside the temperature band while its
-- pressure is still rising. Count actual running time outside the pits.
-- Do not mute punctures, heat or wear, or alter the live PSI indication.
local function warmup(list,v,t)
  local dt=U.clamp(t-(list.sampleAt or t),0,.35)
  list.sampleAt=t
  local speed=v.speed or 0
  if v.pitLane or v.pitBox then
    list.running=0;list.metres=0;list.warm=nil
    return
  end
  if speed<25 then return end
  list.running=list.running+dt
  list.metres=list.metres+dt*speed/3.6
  if not list.warm then list.warm={{},{},{},{}} end
  for i=1,4 do
    local w=v.wheels[i]
    local q=list.warm[i]
    if not (w.band and w.core and w.heat>=0 and w.target and w.psi and not w.blown) then
      q.psi=nil;q.ready=false
    elseif not q.psi or (not q.ready and math.abs(w.psi-q.psi)>.25) then
      q.psi=w.psi;q.at=list.running;q.ready=false
    elseif list.running-q.at>=12 and list.running>=60 and list.metres>=1000 then
      q.ready=true
    end
  end
end
local function active(w,k,ready)
  if not w.supported then return false end
  if k==1 then return w.blown end
  if w.blown then return false end
  if k==2 then return w.heat==1 end
  if k==3 then return w.worn end
  if not (ready and w.target and w.psi) then return false end
  return w.pressure==(k==4 and 1 or -1)
end
local function assess(o)
  local v,q=o.vehicle,o.damage
  local motor=v.engine and v.engine<=0
  local box=v.gearbox and v.gearbox>=1
  if v.rpm and v.rpm>500 then v.hasRun=true end
  if (v.hasRun or motor) and v.rpm and v.rpm<20 and (v.gas or 0)>.18 and not v.pitLane and v.driver then
    o.noRPM=o.noRPM or o.t
  else o.noRPM=nil end
  local stopped=o.noRPM and o.t-o.noRPM>1.2
  local immobile=motor and stopped and v.speed and v.speed<2 and v.fuel and v.fuel>0
  local e,g=q and q.engine or 0,q and q.gear or 0
  local power=immobile and 'ОТКАЗ ДВС  ·  ПРОДОЛЖИТЬ НЕВОЗМОЖНО' or
    motor and (box and 'ОТКАЗ ДВИГАТЕЛЯ И КПП' or 'ОТКАЗ ДВИГАТЕЛЯ') or
    box and 'ОТКАЗ КПП' or stopped and 'НЕТ ОБОРОТОВ ДВИГАТЕЛЯ' or
    e>0 and (g>0 and 'ПОВРЕЖДЕНЫ ДВС И КПП' or 'ПОВРЕЖДЁН ДВИГАТЕЛЬ') or g>0 and 'ПОВРЕЖДЕНА КПП' or nil
  -- A more specific label for an existing engine failure is not a new failure.
  o.newDamage=(q and q.alert) or (power and power~=o.power and not o.failedPower and (motor or box or stopped))
  o.power=power;o.failedPower=motor or box
  o.mechanics=q and q.sm or 0;o.susp=q and q.susp;o.bodyAlert=q and q.body
  if o.newDamage and not v.pitBox then chime(o,true,'damage') end
end
function N.update(o)
  if not (o.settings.warn and o.settings.health and o.started) or o.finished then
    o.notices=nil;o.power=nil;o.mechanics=nil;o.susp=nil;o.bodyAlert=nil;o.newDamage=nil;o.noRPM=nil;return
  end
  assess(o)
  if o.vehicle.pitBox then o.notices=nil;o.newDamage=nil;return end
  local list=o.notices
  if not list or list.tyre~=o.vehicle.compoundIndex then
    list={tyre=o.vehicle.compoundIndex,lastStart=-1,running=0,metres=0}
    for k=1,#kinds do list[k]={since={},seen={},mask=0} end
    o.notices=list
  end
  local t=o.t
  warmup(list,o.vehicle,t)
  local v=o.vehicle
  local rolling=(v.speed or 0)>=25 and not v.pitLane and not v.pitBox and (v.wheelsOut or 0)<3
    and list.running>=60 and list.metres>=1000
  for k=1,#kinds do
    local e=list[k]
    local mask,fresh=0,false
    local worst=0
    for i=1,4 do
      local w=o.vehicle.wheels[i]
      -- High pressure matters even with a cool core. For low pressure
      -- require a stable warm reading or a qualified cold stint.
      local q=o.stint and o.stint[i]
      local ready=rolling and (k==4 or list.warm and list.warm[i].ready or q and q.ready)
      local show=active(w,k,ready)
      if show then
        e.since[i]=e.since[i] or t
        if t-e.since[i]>=kinds[k][4] then
          mask=mask+2^(i-1)
          if not e.seen[i] then fresh=true;e.seen[i]=true end
          if k==3 then worst=math.max(worst,U.round(w.wear*100)) end
        end
      else
        if e.since[i] then e.clear=e.clear or {};e.clear[i]=t end
        e.since[i]=nil
        if e.clear and e.clear[i] and t-e.clear[i]>(k>=4 and 25 or 5) then e.seen[i]=nil end
      end
    end
    if e.start and t-e.start>=life then e.start=nil end
    if mask==0 then
      e.pending=nil
      if v.pitLane then e.start=nil end
    elseif fresh and not e.start then e.pending=true end
    -- Once displayed, preserve the lifetime and caption even when a
    -- sensor crosses its boundary. Pending, unseen notes can be cancelled.
    if e.start and mask==0 then mask=e.mask;worst=e.loss or 0 end
    if e.mask~=mask then
      local group={}
      for i=1,4 do if math.floor(mask/2^(i-1))%2==1 then group[#group+1]=names[i] end end
      e.wheels=#group==4 and 'ВСЕ' or table.concat(group,' ')
      e.span=math.max(50,#group==4 and 55 or #group*31+15)
      e.mask=mask
    end
    if k==3 and e.loss~=worst then e.loss=worst;e.main='Износ '..worst..'%' end
  end
end
local function row(e,k,pos,h,t,compact)
  local dt=t-e.start
  local a=U.clamp(dt/.175,0,1)*U.clamp((life-dt)/.5,0,1)
  if a<=0 then return end
  local label=kinds[k]
  local split=e.span
  local y=pos*h+6*a
  local box=h-6
  local ink,body,rule,fg=C[label[3]],C.paper,C.line,C.dash
  if a<.999 then
    ink=rgbm(ink.r,ink.g,ink.b,a)
    body=P.ink(249,249,249,a)
    rule=P.ink(235,235,235,.32*a)
    fg=P.ink(7,7,7,(C.dash.mult or .60)*a)
  end
  if compact then
    P.rect(213,y,225,box,fg,8)
    P.countdown(213,y+box,225,8,t,e.start+life,life,ink)
    P.mid(217,y,217,box,e.wheels..'   '..(e.main or label[1]),17,ink)
    return
  end
  P.rect(0,y,438,box,fg,8)
  P.countdown(0,y+box,438,8,t,e.start+life,life,ink)
  P.mid(5,y,split-9,box,e.wheels,17,ink)
  P.line(split,y+6,split,y+box-6,rule,1.25)
  if k>=4 then
    P.text(split+12,y,414-split,box,k==4 and 'Давление выше цели' or 'Давление ниже цели',18,ink)
    return
  end
  P.text(split+9,y,110,box,e.main or label[1],17.8,ink)
  P.right(split+121,y,307-split,box,label[2],16.4,body)
end
function N.draw(o)
  if not P then P=require('ch_paint');C=P.C end
  local t,list,layout=o.t,o.notices,o.layout
  local pin=o.service
  local capacity=layout.capacity
  if capacity<1 then return end
  if not pin and not o.power and not o.susp and not o.bodyAlert and not o.setupNotice then
    if not list then return end
    local work=false
    for k=1,#kinds do if list[k].pending or list[k].start then work=true;break end end
    if not work then return end
  end
  local reserved=0
  local step=layout.notices.h
  local h=step-6
  local function persistent(text,info,col,short)
    local y=6+step*reserved
    local w=short and 207 or 438
    P.rect(0,y,w,h,C.dash,7)
    P.rect(0,y+3,4,h-6,col,2)
    P.text(12,y,info and 253 or w-21,h,text,18,col)
    if info then P.right(266,y,160,h,info,16,C.paper) end
    reserved=reserved+1
  end
  if o.power then
    persistent(o.power,nil,o.failedPower and C.lapRed or C.amber)
  end
  if pin then
    local label=o.failedPower and pin[8] and 'СИГНАЛ AC  ·  БОКСЫ' or pin.text
    persistent(label,pin.stamp,pin[9] and C.lapRed or C.amber)
  end
  local compact=false
  if o.susp or o.bodyAlert then
    if reserved+1>=capacity and list then
      for k=1,#kinds do
        if list[k].pending or list[k].start then compact=true;break end
      end
    end
    local repair
    if o.susp and o.bodyAlert then
      repair=compact and 'ПОДВЕСКА + КУЗОВ' or 'ПОДВЕСКА '..o.susp..'  ·  КУЗОВ '..o.bodyAlert
    elseif o.susp then repair='ПОДВЕСКА  ·  '..o.susp
    else repair=(o.damage and o.damage.pullLow and not compact and 'ХУЖЕ РАЗГОН  ·  ' or 'КУЗОВ  ·  ')..o.bodyAlert end
    persistent(repair,nil,C.amber,compact)
    if compact then reserved=reserved-1 end
  end
  local setup=o.setupNotice
  if setup and reserved==0 and t<setup.expires then
    local ink=setup.ok and C.lapBest or C.amber
    persistent(setup.msg,nil,ink)
    P.countdown(0,6+h,438,8,t,setup.expires,setup.life,ink)
  end
  if not list then return end
  capacity=capacity-reserved
  local activeN=0
  for k=1,#kinds do
    local e=list[k]
    if e.start then
      if t-e.start>=life then e.start=nil
      elseif activeN>=capacity then e.start=nil;e.pending=true
      else activeN=activeN+1 end
    end
  end
  if activeN<capacity then
    for k=1,#kinds do
      local e=list[k]
      if e.pending then
        e.pending=nil;e.start=t;list.lastStart=t
        chime(o)
        activeN=activeN+1
        if activeN>=capacity then break end
      end
    end
  end
  local n=reserved
  for k=1,#kinds do
    local e=list[k]
    if e.start then
      row(e,k,n,layout.notices.h,t,compact)
      n=n+1
    end
  end
end
return N

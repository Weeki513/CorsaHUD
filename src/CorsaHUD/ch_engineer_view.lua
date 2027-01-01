-- Same advisory state for the in-game overlay and the optional app window.
local P=require('ch_paint')
local E=require('ch_engineer')
local Order=require('ch_order')
local Messages=require('ch_messages')
local Notices=require('ch_notices')
local Cue=require('ch_cue')
local C=P.C
local V={}
local opacity,tint
local function matte(o,height)
  P.offsetY(392-height)
  local alpha=o.settings.engineerAlpha or 70
  if alpha~=opacity then tint=P.ink(6,6,6,alpha*.01);opacity=alpha end
  P.rect(0,0,438,height,tint,14)
  P.outline(.6,.6,436.8,height-1.2,C.edge,14,1.2)
end
local function header(a,title,tone)
  P.text(14,4,243,27,title,18.5,tone)
  P.right(262,4,162,27,a.plan.lap and 'ПИТ  ·  КРУГ '..a.plan.lap or 'ПИТ-СТОП',17,C.paper)
end
local arcX,arcY={},{}
for i=0,32 do
  local theta=math.pi*i/16
  arcX[i],arcY[i]=math.sin(theta)*12,-math.cos(theta)*12
end
local function guidance(o,a,y)
  local hold=a.pressed and math.max(0,os.preciseClock()-a.pressed) or 0
  local step=math.min(32,math.floor(hold*32/E.hold))
  local color=step==32 and C.lapBest or C.lime
  local x,cy=31,y+13
  P.ring(x,cy,12,C.line,1.5,32)
  for i=1,step do
    P.line(x+arcX[i-1],cy+arcY[i-1],x+arcX[i],cy+arcY[i],color,2.2)
  end
  P.mid(x-11,cy-10,22,20,'R3',13.5,C.white)
  local text=a.fired and 'Другой план · отпусти R3'
    or hold>=E.tap and 'Держи для другого плана'
    or a.wake and 'План открыт  ·  Отпусти R3'
    or a.plan and a.plan.retract and 'Снять заказ на долив'
    or a.mode==4 and 'Закрыть     /     ↔  Сменить тактику'
    or 'Принять    /    2,5 с другой план    /    Стик'
  P.mid(50,y,374,26,text,15.5,a.fired and C.lapBest or C.paper)
end
local function route(o,y,saved)
  local order=o.order
  local good=order and (order.stage=='matched' or order.stage=='verified')
  local text=saved and order and order.message or not Order.supported(o.profile.type) and 'Только рекомендации  ·  Без заказа'
    or o.settings.pitKeys and 'R3  ·  Передать в пит-меню AC' or 'Автоввод выключен  ·  Только план HUD'
  P.mid(12,y,414,21,text,15.5,good and C.lapBest or saved and C.amber or C.mid)
end
-- Native pit UI can occupy the entire right column until leaving the box.
-- This small strip below fuel stays visible throughout the handoff.
local function inPlan(o)
  local screen=o.engineer and o.engineer.screen
  return screen=='offer' or screen=='edit'
end
function V.hasStatus(o,j)
  local v=o.vehicle
  -- While the card is visible R3 approves it. Never simultaneously tell
  -- the driver that R3 opens it. Preserve actual receipts and exceptions.
  if inPlan(o) and not v.pitLane and not v.pitBox and
      not (j and (j.active or j.check or j.failed)) then return false end
  return j and (j.active or j.untilTime and o.t<j.untilTime or
    (v.pitLane or v.pitBox) and (o.lastMenu or j.check or j.failed or o.laneCheck) or
    j.failed and (j.litres or 0)>0 and not j.leftLane or
    j.check and o.forecast and o.forecast.practiceDue)
    or (o.forecast and o.forecast.practiceDue and not v.pitBox and o.started and not o.finished and not o.online)
end
function V.status(o)
  local j=o.order
  local a=o.laneCheck
  local low=o.forecast and o.forecast.practiceDue
  local text,tone=j and j.message,C.amber
  if j and j.active then
    text=j.retract and 'Снимаю долив в AC' or j.cleanup and (j.priorStage=='verified' and 'Пит выполнен  ·  Сброс меню AC' or 'Сброс меню для следующего пита') or 'Передаю заказ в AC'
    tone=C.paper
  elseif j and j.seenLabel and o.vehicle.pitBox then
    text=j.seenLabel
  elseif a and a.warning and not (j and j.arrive and j.check) then
    text=a.warning;tone=C.red
  elseif j and j.failed and not j.leftLane then
    tone=C.red
    if inPlan(o) and j.edited then text='Предыдущий заказ не подтверждён' end
    if o.lastMenu and not j.edited and j.stage=='stopped' and o.t>j.untilTime then
      text='Остался прошлый заказ  ·  '..o.lastMenu
    end
    if o.vehicle.pitBox and (j.litres or 0)>0 then text='Долив не подтверждён' end
  elseif j and j.check and j.arrive then
    text=o.t-j.arrive<30 and 'Идёт обслуживание' or 'Работы не подтверждены'
  elseif j and j.check and low and j.visit and o.forecast.visit~=j.visit then
    text='В AC +'..j.litres..' л  ·  '..(inPlan(o) and 'Прошлый заказ' or 'Обнови заказ по R3');tone=C.amber
  elseif j and j.check and j.target[1]==0 and low then
    text=inPlan(o) and 'В AC пока без долива' or 'В ЗАКАЗЕ 0 Л  ·  R3 для дозаправки';tone=C.red
  elseif j and j.check then
    if a and a.unread then
      text='До въезда подтверждено · '..(j.receipt or 'заказ AC')
      tone=C.paper
    else tone=C.lapBest end
  elseif low and not o.vehicle.pitBox then
    if inPlan(o) and not o.vehicle.pitLane then return end
    text=o.vehicle.pitLane and 'Долив не подтверждён' or 'Нужна дозаправка  ·  R3 открыть план'
    tone=C.red
  elseif j and (j.stage=='verified' or j.stage=='cleared') and j.untilTime and o.t<j.untilTime then
    tone=C.lapBest
  elseif o.lastMenu and o.vehicle.pitLane then
    text='Прошлый заказ  ·  '..o.lastMenu
  end
  if not text then return end
  P.rect(0,0,465,29,C.screen,8)
  P.mid(7,0,451,29,text,17,tone)
  if j and not j.active and j.shownAt and j.untilTime and not (j.failed and (j.litres or 0)>0 and not j.leftLane)
      and not ((o.vehicle.pitLane or o.vehicle.pitBox) and (o.lastMenu or j.check or j.failed or o.laneCheck))
      and not low then
    P.countdown(0,29,465,8,o.t,j.untilTime,j.untilTime-j.shownAt,tone)
  end
end
local function info(o)
  local d=o.coach and o.coach.tip
  if not d or not d.short or not o.coach.untilTime or o.t>=o.coach.untilTime then return end
  -- A queued hint may never reach the screen (pit UI).
  -- Sound only once on its first rendered frame, never during sampling.
  if not d.announced then
    d.announced=true
    require('ch_utils').report('coach shown',string.format('%s / at=%.3f / delay=%.3fs',d.id,o.t,o.t-(d.at or o.t)))
    if d.id=='coldAxle' then o.coach.warnedCold=true end
    if d.id=='wear' and o.forecast and o.forecast.wear and d.args.set==o.tyreSet then
      o.forecast.wear.shown=o.t
    end
    if d.id=='save' and o.laps.raceFuel then o.laps.raceFuel.advised=true end
    Notices.play(o,false,'coach-'..d.id)
  end
  local screen=o.engineer and o.engineer.screen
  if screen=='offer' then P.offsetY(-193) end
  matte(o,49)
  P.countdown(0,49,438,14,o.t,o.coach.untilTime,Messages.coachSeconds,C.lime)
  P.rect(0,9,4,31,C.lime,2)
  P.text(16,6,94,37,d.topic or '',18,C.mid)
  P.text(112,6,311,37,d.short,22,C.white)
end
local function trainer(o,spare)
  if o.settings.trainerMode==1 or o.settings.engineer==false then return end
  local t=o.trainer
  local note=t and (t.tip or t.reminder)
  if not note then return end
  local nextTurn=note==t.reminder
  local untilTime=nextTurn and note.expires or t.untilTime
  if not untilTime or o.t>=untilTime then return end
  if not nextTurn and not note.announced then
    note.announced=true
    require('ch_utils').report('trainer shown',note.title..' / '..note.id)
    Notices.play(o,false,'trainer-'..note.id)
  end
  local colour=((note.loss or 0)<0 or note.id=='progress') and C.lime or C.amber
  P.offsetY(-spare)
  matte(o,69)
  P.countdown(0,69,438,14,o.t,untilTime,nextTurn and note.life or Messages.coachSeconds,colour)
  P.rect(0,10,4,49,colour,2)
  local left=Cue.sign(P,note,colour)
  if note.place then
    P.text(left,4,299-left,25,note.place,17.5,C.paper)
    P.right(302,4,123,25,note.margin,17.5,colour)
  else P.text(left,4,424-left,25,note.title,18.5,colour) end
  P.text(left,28,424-left,33,note.short,21,C.white)
  P.offsetY(spare-323)
end
function V.draw(o)
  local a=o.engineer
  local screen=a and a.screen
  if screen~='edit' then
    local extra=screen=='offer' and 193 or 0
    trainer(o,extra+(o.coach and o.coach.tip and 57 or 0))
    if o.coach and o.coach.tip then
      info(o)
      P.use(o.layout.advisor)
    end
  end
  if not screen or not a.plan then return end
  if a.screen=='edit' then
    local note=E.caution(o,a)
    matte(o,392)
    P.countdown(0,392,438,14,o.t,a.expires,E.idle,C.lime)
    header(a,'ИНЖЕНЕР  /  ПЛАН',C.paper)
    P.line(13,33,425,33,C.line,1)
    for i,label in ipairs(E.labels) do
      local y=35+(i-1)*24.8
      local selected=a.cursor==i
      local value=E.value(a,i)
      if selected then
        P.rect(7,y,424,24,C.selected,6)
        P.rect(7,y+3,3,20,C.lime,1)
      end
      P.text(16,y,173,26,i==2 and not a.plan.lap and 'Когда' or label,17,selected and C.white or C.mid)
      P.right(194,y,selected and 210 or 227,26,value,18,selected and C.lapBest or value=='—' and C.quiet or C.paper)
      if selected then
        P.mid(178,y,15,26,'‹',21,C.lime);P.mid(408,y,15,26,'›',21,C.lime)
      end
    end
    P.line(13,309,425,309,C.line,1)
    P.mid(10,312,418,24,note or 'Стик  ↑ ↓  строка     /     ← →  значение',16,note and C.amber or C.mid)
    guidance(o,a,338)
    route(o,364,false)
  else
    if a.screen=='saved' then return end
    local p=a.plan
    if a.messagePlan~=p or a.messageLitres~=p.fuel or a.messageLap~=p.lap then
      a.message=Messages.stop(a);a.messagePlan=p;a.messageLitres=p.fuel;a.messageLap=p.lap
    end
    local m=a.message
    local warn=not o.settings.pitKeys and 'Только план · автоввод выключен'
      or not Order.supported(o.profile.type) and 'Только рекомендация'
      or p.unreachable and 'Топлива не хватит до въезда'
      or p.multi and 'Нужен ещё один пит-стоп'
      or p.windowMiss and 'Вне обязательного окна'
      or o.laps.pitWindow=='CLOSED' and 'Пит-лейн закрыт'
      or p.practiceRate and p.arrival==0 and 'Риск не доехать'
    local h=130+(m.repairs and 29 or 0)+(warn and 24 or 0)
    matte(o,h)
    P.countdown(0,h,438,14,o.t,a.expires,E.idle,warn and C.amber or C.lime)
    local title=a.revisionTitle or a.reason or 'Боксы'
    P.text(15,4,247,27,title,19,C.lapBest)
    local when=p.retract and 'Отмена пита' or p.lap and ('Круг '..p.lap) or 'Ближайший въезд'
    P.right(258,4,165,27,when,17.5,C.paper)
    P.line(15,33,423,33,C.line,1)
    P.text(15,35,93,31,'Топливо',17.5,C.mid)
    local receipt=o.order
    local already=receipt and receipt.stage=='matched' and receipt.check and receipt.litres==p.fuel and (p.fuel or 0)>0
    local fuel=p.retract and a.saved and ('Снять +'..a.saved.fuel..' л') or already and ('Уже в AC  '..m.fuel) or m.fuel
    P.right(115,35,308,31,fuel,22,C.white)
    P.text(15,65,93,30,'Шины',17.5,C.mid)
    P.right(115,65,308,30,m.tyres,20,C.white)
    local y=96
    if m.repairs then
      P.text(15,y,93,27,'Ремонт',17.5,C.mid)
      P.right(112,y,311,27,m.repairs,18.5,C.white)
      y=y+29
    end
    if warn then P.mid(12,y,414,24,warn,17,C.amber);y=y+24 end
    P.line(15,y+1,423,y+1,C.line,1)
    guidance(o,a,y+4)
  end
end
return V

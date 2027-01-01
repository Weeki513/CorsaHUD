-- The native AC pre-start menu has a separate UI pass. Never consume that
-- pass, mouse input, or the stock Start button.
local P=require('ch_paint')
local C=P.C
local M={}
local pane=P.ink(10,15,19,.96)
local divider=P.ink(222,232,245,.23)
local keyBg=P.ink(178,218,255,.11)
local origin=vec2(0,0)
local function fuelLine(f,done)
  if not f then return 'Топливо без изменений' end
  local amount=f.was~=f.want and f.was..' → '..f.want or f.want
  if f.short then return 'Бак '..f.want..' / нужно '..f.need..' л' end
  return (done and 'В баке  '..f.want or 'Топливо  '..amount)..' л'
end
local function level(label,n,limit)
  if not n then return '' end
  return label..P.int(n)..(limit and limit>=n and '/'..P.int(limit) or '')
end
local function card(a,kind,now)
  local p=a.choice
  local done=a.confirmed or a.returned
  local status=a.failed or a.returned or a.verify or a.waiting or a.opening
  local active=not status and (not done or a.revert)
  local tests=not done and not status and a.offer and #a.offer.groups>0
  local tone=a.failed and C.lapRed or a.revert and C.amber or done and C.lapBest
    or p and p.trial and C.amber or C.frost
  local title,note,detail,hint,action
  if status then
    title=a.waiting and 'Подбираю настройки…' or a.autoStatus
    note=a.waiting and 'Сверяю машину, трассу и условия' or p and p.title
  elseif done then
    title=a.revert and 'Вернуть исходные настройки?' or a.autoStatus
    note=#p.edits>0 and 'Изменено '..#p.edits..'   ·   '..p.title or 'Настройки совпали  ·  без изменений'
    detail=a.revert and 'Восстановлю значения до нажатия R3' or p.detail
    hint=a.revert and 'Правый стик  ← →  Отмена' or 'Правый стик  ← →  Вернуть исходные'
    if not a.undo then hint='Можно нажимать «Старт»' end
    action='Вернуть'
  else
    title=p.title;note=p.note;detail=p.detail
    action=#p.edits>0 and 'Применить' or 'Сверить'
    if tests then
      hint='Правый стик  ← →  '..(p.trial and 'Параметр      ↑ ↓  Шаг' or 'Проверить другой вариант')
    else hint='Для выезда без изменений нажми «Старт»' end
  end
  local x,w,h=0,630,status and 108 or 215
  P.rect(x,0,w,h,pane,12)
  P.outline(.7,.7,w-1.4,h-1.4,divider,12,1.3)
  P.rect(18,17,5,15,tone,2)
  P.text(32,10,375,28,'ИНЖЕНЕР    /    '..(kind==3 and 'ГОНКА' or kind==2 and 'КВАЛИФИКАЦИЯ' or 'ПРАКТИКА')..(a.restart and '    /    РЕСТАРТ' or '')..
    (p and p.trial and '    /    ПРОБА' or ''),15,tone)
  P.text(18,36,status and 590 or 454,37,title,25,C.white)
  P.text(19,72,status and 590 or 454,25,note,17,C.mid)
  if status then
    if a.untilTime then P.countdown(0,h-1,w,16,now,a.untilTime,a.returned and 3 or 7,tone) end
    return
  end
  P.text(19,99,456,24,detail,16.5,p.trial and C.amber or C.white)
  P.line(492,17,492,120,divider,1)
  if active then
    P.rect(529,23,62,49,keyBg,11)
    P.outline(529,23,62,49,tone,11,1.8)
    P.text(530,24,60,44,'R3',24,C.white,0)
    P.text(501,78,118,30,action,18,tone,0)
  else
    P.text(502,36,117,50,'Готово',21,tone,0)
  end
  P.line(18,131,w-18,131,divider,1)
  local pressure=p.psi:gsub('^(.- / .-) / ','Перед %1    Зад ')
  local f=p.fuel
  local assists=level('TC ',p.tc,p.tcMax)..level('    ABS ',p.abs,p.absMax)
  local detailFuel=''
  if f then
    local source=f.estimatedPace and 'оценка темпа' or f.source=='model' and 'оценка машины' or f.source=='AC' and 'оценка AC' or f.source=='track' and 'по трассе' or 'по составу'
    local extra=f.fraction and string.format('%.1f%%',100*f.fraction) or string.format('%g кр.',f.reserve)
    detailFuel=string.format('%s%d кр. + %s  ·  %.2f л/кр.  ·  %s',f.timed and '≈' or '',f.laps,extra,f.rate,source)
  elseif p.fuelUnknown then detailFuel='Нет данных для расчёта топлива' end
  P.text(19,138,345,22,(p.tyreName or p.code)..'     '..pressure..'  PSI',17,C.white)
  P.right(372,138,239,22,fuelLine(f,done),18,f and f.short and C.amber or f and tone or C.mid)
  P.text(19,162,210,20,assists,15.5,C.paper)
  P.right(230,162,381,20,detailFuel,15.5,p.fuelUnknown and C.amber or C.paper)
  P.text(19,186,591,21,hint,15.5,tone)
end
function M.draw(o,s,view)
  local a=o.garage
  if not a or not a.active or not (a.choice or a.waiting) or o.setupDone
    or not o.settings.enabled or not o.settings.engineer or not o.settings.autoSetup
    or not s.isInMainMenu or s.isPaused or view.uiHidden or s.isOnlineRace or s.fixedSetup then return end
  local z=view.windowSize
  if not z or z.x<500 or z.y<350 then return end
  local k=math.min(z.x/1390,z.y/850,2.4)
  local h=a.waiting or a.verify or a.failed or a.returned or a.opening
  local r={x=(z.x-630*k)*.5,y=z.y-(h and 134 or 241)*k,k=k}
  local now=os.preciseClock()
  ui.transparentWindow('##CorsaHUD.Start',origin,z,true,false,function()
    ui.pushDWriteFont(P.font)
    P.use(r)
    local ok,err=pcall(card,a,s.raceSessionType,now)
    ui.popDWriteFont()
    if not ok then error(err) end
    a.shown=now
  end)
end
return M

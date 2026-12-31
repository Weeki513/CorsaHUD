-- The native AC pre-start menu has a separate UI pass. Never consume that
-- pass, mouse input, or the stock Start button.
local P=require('ch_paint')
local C=P.C
local M={}
local pane=P.ink(10,15,19,.96)
local divider=P.ink(222,232,245,.23)
local keyBg=P.ink(178,218,255,.11)
local origin=vec2(0,0)
local function card(a,race,now)
  local p=a.choice
  local done=a.confirmed or a.returned
  local status=a.failed or a.returned or a.verify or a.waiting or a.opening
  local active=not status and (not done or a.revert)
  local tests=not done and not status and #a.offer.groups>0
  local tone=a.failed and C.lapRed or a.revert and C.amber or done and C.lapBest
    or p and p.trial and C.amber or C.frost
  local title,note,detail,hint,action
  if status then
    title=a.waiting and 'Подбираю настройки…' or a.autoStatus
    note=a.waiting and 'Сверяю машину, трассу и условия' or p and p.title
  elseif done then
    title=a.revert and 'Вернуть исходные настройки?' or a.autoStatus
    note=p.title
    detail=a.revert and 'Восстановлю значения до нажатия R3' or 'Сверено с настройками AC'
    hint=a.revert and 'Правый стик  ← →  Отмена' or 'Правый стик  ← →  Вернуть исходные'
    action='Вернуть'
  else
    title=p.title;note=p.note;detail=p.detail
    action=#p.edits>0 and 'Применить' or 'Оставить'
    if tests then
      hint='Правый стик  ← →  '..(p.trial and 'Параметр      ↑ ↓  Шаг' or 'Проверить другой вариант')
    else hint='Для выезда без изменений нажми «Старт»' end
  end
  local x,w,h=0,582,status and 108 or 186
  P.rect(x,0,w,h,pane,12)
  P.outline(.7,.7,w-1.4,h-1.4,divider,12,1.3)
  P.rect(18,17,5,15,tone,2)
  P.text(32,10,375,28,'ИНЖЕНЕР    /    '..(race and 'ГОНКА' or 'ПРАКТИКА')..
    (p and p.trial and '    /    ПРОБА' or ''),15,tone)
  P.text(18,36,status and 545 or 412,37,title,25,C.white)
  P.text(19,72,status and 545 or 412,25,note,17,C.mid)
  if status then
    if a.untilTime then P.countdown(0,h-1,w,16,now,a.untilTime,a.returned and 3 or 7,tone) end
    return
  end
  P.text(19,99,411,24,detail,16.5,p.trial and C.amber or C.white)
  P.line(444,17,444,120,divider,1)
  if active then
    P.rect(481,23,62,49,keyBg,11)
    P.outline(481,23,62,49,tone,11,1.8)
    P.text(482,24,60,44,'R3',24,C.white,0)
    P.text(453,78,118,30,action,18,tone,0)
  else
    P.text(454,36,117,50,'Готово',21,tone,0)
  end
  P.line(18,131,w-18,131,divider,1)
  local pressure=p.psi:gsub('^(.- / .-) / ','Перед %1    Зад ')
  P.text(19,138,365,20,p.code..'     '..pressure..'  PSI',15.5,C.white)
  P.text(376,138,186,20,'Топливо без изменений',14.5,C.mid,1)
  P.text(19,159,541,20,hint,15.5,tone)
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
  local r={x=(z.x-582*k)*.5,y=z.y-(h and 134 or 212)*k,k=k}
  local now=os.preciseClock()
  ui.transparentWindow('##CorsaHUD.Start',origin,z,true,false,function()
    ui.pushDWriteFont(P.font)
    P.use(r)
    local ok,err=pcall(card,a,s.raceSessionType==3,now)
    ui.popDWriteFont()
    if not ok then error(err) end
    a.shown=now
  end)
end
return M

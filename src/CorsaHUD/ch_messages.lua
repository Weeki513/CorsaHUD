-- Semantic incidents are shared by the glance view and the garage.
-- Keep the identifiers and numeric arguments independent of language and audio.
local M={noticeSeconds=5.5,coachSeconds=10.5}
local actions={
  ABS='Тормози чуть мягче',TC='Плавнее открывай газ',
  coldAxle='Передние ещё холодные',
  rpm='Переключайся раньше',ers='Побереги заряд ERS'
}
function M.advice(id,title,body,where,priority,time,args)
  local short=actions[id]
  if id=='coldAxle' and args then
    short=args.both and 'Не прогрелись обе оси' or args.rear and 'Задние ещё холодные' or 'Передние ещё холодные'
  end
  if id=='wear' and args then
    short=string.format('%s  ·  %s %d%%',args.wheel,args.fast and 'быстрый износ' or 'износ',args.percent)
  end
  if id=='save' and args then short=string.format('Цель %.2f л/круг',args.target) end
  return {id=id,title=title,body=body,where=where,priority=priority or 1,at=time,args=args,
    short=short,topic=id=='wear' and 'Тренер' or id=='coldAxle' and 'Шины' or (id=='ABS' or id=='TC') and id or id=='save' and 'Топливо' or id=='rpm' and 'Обороты' or id=='ers' and 'ERS'}
end
function M.stop(a)
  local p=a.plan
  local tyre=p.tyre>0 and a.tyres[p.tyre]
  local changes,corner=0,nil
  for i=1,4 do
    if p.psi[i]~=0 then changes=changes+1;corner=i end
  end
  local parts={}
  if p.body>1 then parts[#parts+1]='кузов' end
  if p.susp then parts[#parts+1]='подвеска' end
  if p.engine then parts[#parts+1]='двигатель' end
  local fuel=p.fuel and (p.fuel>0 and '+'..p.fuel..' л' or 'без долива') or 'нет расчёта'
  local set=tyre and ('новые '..tyre.code) or 'оставить'
  if tyre and changes>0 then
    local base=p.cold and p.cold[corner]
    if changes==1 and base then
      local side=({'ПЛ','ПП','ЗЛ','ЗП'})[corner]
      set=string.format('%s · %s %g → %g PSI',tyre.code,side,base,base+p.psi[corner])
    elseif p.cold and p.cold[1] and p.cold[2] and p.cold[3] and p.cold[4] then
      set=string.format('%s · %g/%g  %g/%g PSI',tyre.code,p.cold[1]+p.psi[1],p.cold[2]+p.psi[2],
        p.cold[3]+p.psi[3],p.cold[4]+p.psi[4])
    else set=set..' · коррекция PSI' end
  end
  return {id='pit.offer',lap=p.lap,litres=p.fuel,compound=tyre and tyre.code,
    psi=tyre and {unpack(p.psi)},body=p.body,suspension=p.susp,engine=p.engine,
    fuel=fuel,tyres=set,repairs=#parts>0 and table.concat(parts,', ') or nil}
end
return M

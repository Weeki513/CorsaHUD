local U=require('ch_utils')
local S=require('ch_settings')
local H=require('ch_state')
local E=require('ch_engineer')
local G=require('ch_garage')
local Order=require('ch_order')
local O={}
local function selectOne(id,labels,values,current)
  local v=current
  for i=1,#labels do
    if i>1 then ui.sameLine() end
    if ui.radioButton(labels[i]..'##'..id..i,current==values[i]) then v=values[i] end
  end
  return v
end
local function toggle(cfg,key,label)
  if ui.checkbox(label,cfg[key]) then cfg[key]=not cfg[key];cfg.dirty=true end
end
local function scale(cfg,key,name,lo,hi,format)
  ui.setNextItemWidth(217)
  local v,change=ui.slider(name,cfg[key],lo,hi,format)
  if change then
    v=math.min(hi,math.max(lo,v))
    cfg[key]=key=='reserve' and U.round(v*10)/10 or U.round(v)
    cfg.dirty=true
  end
end
local function auto(s) if s=='auto' then return nil end return s end
local function device(o)
  local cfg,p=o.settings,o.profile
  local v=o.vehicle
  local current=S.row(cfg,p.id)
  ui.text('Профиль этой машины')
  local val=auto(selectOne('profile',{'Авто','F1','GT3','Touring','Drift'},{'auto','F1','GT3','Touring','Drift'},current.profile or 'auto'))
  if val~=current.profile then current.profile=val;cfg.dirty=true end
  ui.text('Режим этой машины')
  val=auto(selectOne('mode',{'Авто','Practice','Race'},{'auto','Practice','Race'},current.mode or 'auto'))
  if val~=current.mode then current.mode=val;cfg.dirty=true end
  local lo,hi=require('ch_damage').thresholds(o)
  local pair=cfg.damageOverrides[p.id]
  if ui.checkbox('Свои пороги кузова для этой машины',pair~=nil) then
    cfg.damageOverrides[p.id]=not pair and {math.min(lo,149),math.min(hi,150)} or nil
    if lo==math.huge then cfg.damageOverrides[p.id]={30,65} end
    cfg.dirty=true;pair=cfg.damageOverrides[p.id]
  end
  if pair then
    scale(pair,1,'Сообщить',1,pair[2]-1,'%.0f км/ч')
    scale(pair,2,'Серьёзный урон',pair[1]+1,150,'%.0f км/ч')
    if pair.dirty then pair.dirty=nil;cfg.dirty=true end
  elseif lo==math.huge then ui.textWrapped('Карт · по влиянию на ход машины. Пороги кузова можно задать вручную.')
  else ui.textWrapped(string.format('Кузов · предупреждение от %d, серьёзный урон от %d км/ч. Это эквивалент удара.',lo,hi)) end
  local autoShift=v.systems.auto or v.limiter
  if autoShift then
    ui.separator()
    local manual=current.shift~=nil
    if ui.checkbox('Свой порог переключения',manual) then current.shift=not manual and autoShift or nil;cfg.dirty=true end
    if current.shift then
      local upper=v.limiter or math.max(autoShift,20000)
      ui.setNextItemWidth(250)
      local value,changed=ui.slider('об/мин',current.shift,math.min(1000,upper*0.5),upper,'%.0f')
      if changed then current.shift=math.min(upper,math.max(500,U.round(value/25)*25));cfg.dirty=true end
    else ui.text('Порог по данным машины   '..U.round(autoShift)..' RPM') end
  end
  ui.separator()
  ui.text('Карты')
  local q=selectOne('map',{'Вся трасса','Ближе','Обе'},{1,2,3},cfg.map)
  if cfg.map~=q then cfg.map=q;cfg.dirty=true end

  if cfg.map==2 then scale(cfg,'mapRange','Участок карты, м',28,90,'%.0f')
  elseif cfg.map==3 then
    toggle(cfg,'mapFixed','Постоянный масштаб ближней карты')
    ui.setNextItemWidth(217)
    local look,changed=ui.slider('Обзор вперёд',cfg.mapRange*100/42,67,214,'%.0f%%')
    if changed then cfg.mapRange=U.clamp(U.round(look*.42),28,90);cfg.dirty=true end
  end
  scale(cfg,'range','Появление радара, м',10,32,'%.0f')
  ui.textWrapped('Белая стрелка — ты. Жёлтая — ближайший соперник, синие — остальные. Число показывает зазор между контурами. От 1 м оно белое, от 30 до 99 см жёлтое, при меньшем зазоре видно красное «<30 см». Красная дуга — контакт с машиной. Кольца через 5 м.')
  local l=o.laps
  if l and l.total and l.total>1 and o.profile.type==3 then
    ui.setNextItemWidth(217)
    local lap,edited=ui.slider('Пит на круге',l.plan or 0,0,l.total-1,'%.0f')
    if edited then E.reset(o);l.plan=U.clamp(U.round(lap),0,l.total-1);l.nextLabel=0;o.nextVehicle=0 end
    ui.textWrapped('0 — расчёт до финиша. Цель пит-стопа действует только в текущей гонке.')
  end
end
local function style(o)
  local cfg=o.settings
  scale(cfg,'size','Масштаб HUD',75,120,'%.0f%%')
  scale(cfg,'typeSize','Размер текста',85,115,'%.0f%%')
  scale(cfg,'tyreSize','Шины и часы',85,115,'%.0f%%')
  scale(cfg,'density','Плотность',90,110,'%.0f%%')
  scale(cfg,'alpha','Непрозрачность',0,100,'%.0f%%')
  scale(cfg,'radarAlpha','Сетка радара',0,100,'%.0f%%')
  scale(cfg,'markerAlpha','Стрелки',0,100,'%.0f%%')
  scale(cfg,o.layout and o.layout.camera=='F1' and 'radarOffset' or 'otherRadarOffset','Радар по Y',-70,120,'%.0f')
  scale(cfg,'dialOffset','Ряд приборов по Y',-80,90,'%.0f')
  if o.layout and o.layout.camera=='F1' then
    scale(cfg,'f1RowDrop','F1 · ряд ниже',-60,210,'%.0f')
    scale(cfg,'f1RadarDrop','F1 · радар ниже',-60,180,'%.0f')
    ui.textWrapped('Сдвиг F1 в пикселях при высоте 1125. Оба нуля возвращают прежнюю высоту.')
  end
  ui.setNextItemWidth(217)
  local val,changed=ui.slider('Отступ от края',cfg.edge*.1,.5,1,'%.1f%%')
  if changed then cfg.edge=U.clamp(U.round(val*10),5,10);cfg.dirty=true end
  ui.separator()
  toggle(cfg,'sevenRows','Семь позиций в гонке вместо шести')
  toggle(cfg,'zoneNumbers','Числа температур на шинах')
  ui.textWrapped('ПОВ. — средняя температура трёх зон протектора сейчас. ЯДРО — температура внутри шины. Износ в процентах. Под схемой указан прогноз до 100% износа для шины с наименьшим запасом кругов.')
  if ui.button('Стандартный вид 16:10') then
    cfg.size=100;cfg.typeSize=100;cfg.density=100;cfg.alpha=60;cfg.edge=8
    cfg.f1RowDrop=130;cfg.f1RadarDrop=75;cfg.engineerAlpha=70
    cfg.tyreSize=100;cfg.radarAlpha=85;cfg.markerAlpha=100;cfg.radarOffset=90;cfg.otherRadarOffset=0;cfg.dialOffset=0;cfg.zoneNumbers=false;cfg.dirty=true
  end
end
local function modules(o,n)
  local cfg=o.settings
  toggle(cfg,'clean','Убирать дубли штатных приборов')
  toggle(cfg,'mirror','Виртуальное зеркало')
  if cfg.mirror then
    ui.textWrapped(n.mirror and 'Штатное зеркало AC.' or n.shot and
      (n.hz and string.format('Камера CorsaHUD · %.1f кадр/с',n.hz) or 'Камера заднего вида CorsaHUD.') or 'Ожидание изображения заднего вида.')
    ui.text('Лимит резервной камеры')
    local hz=selectOne('mirrorHz',{'30 Гц','60 Гц','120 Гц'},{30,60,120},cfg.mirrorHz)
    if hz~=cfg.mirrorHz then cfg.mirrorHz=hz;cfg.dirty=true end
  end
  toggle(cfg,'showDelta','Дельта к валидному кругу')
  toggle(cfg,'clock','Местное время устройства')
  toggle(cfg,'audio','Звук предупреждений и вызова в боксы')
  if cfg.audio then
    scale(cfg,'soundLevel','Громкость сигнала',5,100,'%.0f%%')
    if ui.button('Прослушать сигнал') then require('ch_notices').preview(o) end
  end
  if o.soundFailed then ui.textWrapped('Сигнал недоступен. Подробнее в журнале CSP.') end
  toggle(cfg,'warn','Флаги и предупреждения')
  toggle(cfg,'fuel','Топливо и стратегия')
  toggle(cfg,'radar','Радар при сближении')
  toggle(cfg,'board','Хронометраж или позиции')
  toggle(cfg,'raceTiming','Хронометраж над позициями в Race')
  toggle(cfg,'graph','График педалей и руль')
  toggle(cfg,'gMeter','G-Meter · перегрузки в Practice')
  if cfg.gMeter then
    ui.textWrapped('Вверх — разгон, вниз — торможение. Слева и справа — боковое ускорение. След за 5 с. Золотой контур — призрак в этой же точке трассы. Знак ≈ означает оценку по траектории.')
  end
  toggle(cfg,'health','Шины, контакты и повреждения')
  ui.separator()
  ui.textWrapped('Отключение HUD возвращает штатные приборы. CSP и настройки игры не меняются.')
end
local Duel=require('ch_duel')
local Profile=require('ch_ghost_profile')
local function combo(label,preview,items)
  local available=ui.availableSpaceX and ui.availableSpaceX() or 350
  ui.setNextItemWidth(math.max(172,available-4))
  ui.combo('##'..label,preview,items)
end
local function entry(b)
  return U.time(b.ms)..'   '..(b.category and b.category..'  ·  ' or '')..U.short(b.title,37)..(b.code~='' and '  ·  '..b.code or '')
end
local function chooseCar(o,d)
  if #d.others==0 then
    if not d.scanning and not d.indexError then ui.textWrapped('Сохрани здесь чистый круг на другой машине. Она появится в списке.') end
    return
  end
  local b=d.auto and d.selected or d.byCar[d.id]
  combo('ghostCar',b and entry(b) or 'Выбери соперника',function()
    local count=0
    if #d.others>5 then
      ui.setNextItemWidth(213)
      d.search=ui.inputText('Поиск##findGhost',d.search or '')
    else d.search='' end
    local text=d.search:lower()
    for _,candidate in ipairs(d.others) do
      if text=='' or candidate.title:lower():find(text,1,true) or candidate.car:lower():find(text,1,true) then
        count=count+1
        if ui.selectable(entry(candidate)..'##pick'..candidate.car,candidate==b) then
          Duel.choose(o,5,candidate.car)
        end
      end
    end
    if count==0 then ui.text('Совпадений нет') end
  end)
end
local function target(o,d)
  if d.source==1 and not d.auto then
    ui.textWrapped(o.guide and o.guide.status or 'Подбираю запись для текущих шин.')
    return
  end
  local b=d.selected
  if not b or d.request or d.failed then
    if d.source~=5 or #d.others>0 or d.indexError then
      local text=Duel.reason(d)
      ui.textWrapped(text)
    end
    return
  end
  if d.source~=5 and not d.auto then ui.textWrapped(entry(b)) end
  local line={}
  if b.temp then line[#line+1]='Асфальт '..U.round(b.temp)..' °C' end
  if b.wet then line[#line+1]=b.wet>.12 and 'мокро' or 'сухо' end
  if b.fuel then line[#line+1]=string.format('%.1f л на старте круга',b.fuel) end
  if #line>0 then ui.textWrapped(table.concat(line,'   ·   ')) end
  local this=d.byCar[d.current]
  if this and this~=b and (this.car~=b.car or d.source==4 and this.ms~=b.ms) then
    ui.textWrapped('Твой лучший на '..Profile.tag(this.title)..'   '..U.time(this.ms)..'   ·   '..Profile.timeGap(this.ms-b.ms))
  end
  local g=o.guide
  if g and g.error then ui.textWrapped(g.status)
  elseif d.loaded then
    if not d.loaded.trail then ui.textWrapped(d.loaded.trace and 'Только дельта. Нет полной траектории.' or 'Сравнение на финише. Сохранилось только время.')
    elseif g and g.marker then ui.textWrapped('Без модели кузова. Маркер показывает траекторию и торможение.')
    elseif d.loaded.review then ui.textWrapped('Траектория восстановлена из журнала Studio.') end
  end
end
local function ghost(o)
  local cfg=o.settings
  toggle(cfg,'ghost','Показывать призрака')
  if not cfg.ghost then
    ui.textWrapped('Одиночная практика офлайн. Запись чистых кругов продолжится, если включены история и телеметрия.')
    return
  end
  if o.singlePractice==false or o.online or o.profile.type~=1 then ui.textWrapped('Сравнение доступно в одиночной практике офлайн.');return end
  if not cfg.engineer or not cfg.history then ui.textWrapped('Во вкладке «Инженер» включи инженера и личную историю.');return end
  if o.singlePractice and (not o.book or not o.book.query or not o.book.query.path) then
    ui.textWrapped('Жду доступа к личной истории в практике.')
  end
  if o.failed.guide or o.failed.comparison then ui.textWrapped('Призрак недоступен. Подробности в журнале CSP.');return end
  local d=Duel.browse(o)
  ui.separator()
  ui.text('С чем сравниваем')
  combo('ghostSource',Duel.label(d,d.source),function()
    for _,i in ipairs(Duel.order) do
      if ui.selectable(Duel.label(d,i)..'##source'..i,d.source==i) then Duel.choose(o,i) end
    end
  end)
  if d.source==5 then chooseCar(o,d) end
  if d.source==6 and not d.category and d.fresh and d.classBest then
    ui.textWrapped('Категория неизвестна. Сравниваю только с этой машиной.')
  elseif d.source~=5 or #d.others>0 then ui.textWrapped(Duel.help[d.source]) end
  if d.source==1 or d.source==3 then
    toggle(cfg,'ghostAutoCar','Если нет своего круга, искать в своей категории')
    if cfg.ghostAutoCar and d.auto and d.selected then
      ui.textWrapped('Своей траектории пока нет. Выбери соперника в списке, чтобы закрепить его.')
      chooseCar(o,d)
    end
  end
  if d.scanning then ui.text('Читаю записи трассы…')
  else
    target(o,d)
    if ui.button('Обновить список') then Duel.browse(o,true) end
  end
  if not cfg.telemetry then ui.textWrapped('Автозапись выключена. Новые круги не сохраняются.') end
  ui.separator()
  ui.text('Как едет призрак')
  local mode=selectOne('ghostMode',{'Рекорд','Тренировка','Погоня'},{1,2,3},cfg.ghostMode)
  if mode~=cfg.ghostMode then cfg.ghostMode=mode;cfg.dirty=true end
  if mode~=1 then
    local train=mode==2
    local key=train and 'ghostReset' or 'ghostLimit'
    ui.setNextItemWidth(170)
    local gap,touched=ui.slider(train and 'Порог возврата' or 'Макс. отрыв',cfg[key]*.1,train and .3 or 0,train and 2 or 1.5,'%.1f с')
    if touched then
      local steps=U.round(gap*10)
      cfg[key]=steps==1 and 2 or steps
      cfg.dirty=true
    end
  end
  ui.textWrapped(mode==2 and 'При большом отрыве вернётся ближе в начале следующего сектора.'
    or mode==3 and 'Сдерживает отрыв. Ноль снимает ограничение.'
    or 'Повторяет записанный круг в исходном темпе.')
  if d.source==1 and mode~=1 then
    toggle(cfg,'ghostFallback','Ориентир на другом составе')
    if cfg.ghostFallback then ui.textWrapped('Если записи на текущих шинах нет, берём другую. Дельта остаётся своей.') end
  elseif d.source~=1 then
    ui.textWrapped('Под зеркалом реальная разница с эталоном. Возврат и предел отрыва на неё не влияют.')
  end
  scale(cfg,'ghostAlpha','Непрозрачность',4,45,'%.0f%%')
  toggle(cfg,'showDelta','Дельта под зеркалом')
end

local trainerLabels={'Тихий','Экономный','Тренировка','Интенсивный'}
local trainerHelp={
  'Только разбор в меню. Без подсказок и звука тренера.',
  'На финише только потери от 0,5 с в повороте, если есть хотя бы три сопоставимые попытки.',
  'На финише до одной подсказки за круг.',
  'До одной подсказки в конце каждого сектора.'
}
local function trainerOptions(o)
  local cfg=o.settings
  ui.separator()
  ui.text('Тренер по поворотам')
  for i,label in ipairs(trainerLabels) do
    if i%2==0 then ui.sameLine(149) end
    if ui.radioButton(label..'##trainer'..i,cfg.trainerMode==i) and cfg.trainerMode~=i then
      cfg.trainerMode=i;cfg.dirty=true
    end
  end
  ui.textWrapped(cfg.engineer and trainerHelp[cfg.trainerMode] or 'Инженер выключен. Подсказки тренера отключены.')
  ui.textWrapped(cfg.history and cfg.telemetry and 'Статистика собирается во всех режимах.'
    or 'Статистика только в этом заезде. Для сохранения включи личную историю и запись телеметрии.')
  toggle(cfg,'cornerReminder','Напоминать перед поворотом')
  if cfg.cornerReminder then ui.textWrapped('На следующем подходе тренер подсветит место на карте и без звука напомнит, что изменить.') end
  toggle(cfg,'trainingStatus','Статус тренера и призрака в практике')
  if cfg.trainingStatus then ui.textWrapped('Под таймингом видно, сколько чистых поворотов разобрано за круг. «Ориентир» означает другой состав шин.') end
  require('ch_trainer').summary(o)
  ui.separator()
end
local function engineer(o)
  local cfg=o.settings
  toggle(cfg,'engineer','Инженер и подготовка к заезду')
  trainerOptions(o)
  if not cfg.engineer then E.reset(o);Order.cancel(o,'Выключен');o.coach=nil;o.stint=nil;return end
  toggle(cfg,'pitKeys','R3 → пит-меню AC · офлайн Practice / Race')
  toggle(cfg,'history','Личная история настроек')
  ui.separator()
  ui.text('Топливо и старт')
  toggle(cfg,'adaptiveFuel','Резерв по личному расходу')
  if cfg.adaptiveFuel then
    ui.textWrapped('Учитываю разброс расхода на сопоставимых кругах. При нехватке данных добавляю страховочный запас.')
  else scale(cfg,'reserve','Резерв, круги',0,3,'%.1f') end
  toggle(cfg,'autoSetup','Предложить настройки перед стартом · R3')
  if cfg.autoSetup then
    ui.textWrapped('Короткое R3 применяет показанные значения. После рестарта подтверди их заново. «Старт» без R3 оставляет текущие настройки.')
    toggle(cfg,'startFuel','Рассчитать топливо на гонку')
    toggle(cfg,'practiceFuel','Практика · топливо по времени')
    toggle(cfg,'qualifyingFuel','Квалификация · топливо по времени')
    ui.textWrapped('Учитываю последний круг до финиша. В практике отключи расчёт для тренировки с выбранным весом. В квалификации заказов на пит нет.')
    if cfg.history then
      toggle(cfg,'tryCompound','Подбирать сухой состав в гонке и практике')
      toggle(cfg,'setupTrials','В практике сравнивать развал, схождение и стабилизаторы')
      if cfg.setupTrials then
        if cfg.telemetry then
          ui.textWrapped('После трёх чистых кругов на одной базе выбери пробу правым стиком. Влево и вправо — параметр, вверх и вниз — шаг. Результат смотри в «Гараже».')
        else ui.textWrapped('Для сравнения настроек включи телеметрию во вкладке «Запись».') end
      end
    end
  end
  if not cfg.history then o.book=nil end
  toggle(cfg,'coach','Подсказки по ходу заезда')
  if o.order and o.order.message then ui.textWrapped(o.order.message) end
  scale(cfg,'engineerAlpha','Непрозрачность',20,100,'%.0f%%')
  ui.textWrapped('На трассе R3 открывает свёрнутый план. Если план открыт, нажатие короче 1 с принимает его, удержание 2,5 с даёт альтернативу. Между ними — отмена нажатия.')
  ui.textWrapped('Правый стик ↑ ↓ выбирает строку, ← → меняет значение. Через 20 с без действий план сворачивается.')
  ui.textWrapped('Принимай на трассе с закрытым меню. Ручной ввод останавливает передачу. После обслуживания инженер снимает свой заказ в AC.')
  ui.textWrapped('Практика · За три круга до пустого бака предложу долив, если до конца сессии топлива не хватает. Учитываю стартовый запас и оставшееся время.')
  toggle(cfg,'invertStick','Инвертировать вертикаль правого стика')
  if not E.available(o) or o.vehicle.pitBox or o.failed.strategy then return end
  local a=o.engineer
  if not a or not a.screen or a.screen=='saved' then
    if ui.button('Открыть план') then E.open(o) end
    if a and a.saved then
      if ui.button('Забыть план HUD · AC без изменений') then E.reset(o) end
    end
    return
  end
  if ui.button('Строка выше') then E.move(o,0,-1) end
  ui.sameLine()
  if ui.button('Строка ниже') then E.move(o,0,1) end
  ui.text(E.labels[a.cursor]..'   '..E.value(a,a.cursor))
  if ui.button('Меньше') then E.move(o,-1,0) end
  ui.sameLine()
  if ui.button('Больше') then E.move(o,1,0) end
  if ui.button('Другой вариант') then E.alternative(o) end
  if ui.button('Принять план') then E.confirm(o) end
  ui.sameLine()
  if ui.button('Закрыть') then E.close(o) end
end
local function data(o,meters)
  local cfg,r=o.settings,o.rec
  toggle(cfg,'damageLog','Журнал контактов и повреждений')
  if cfg.damageLog then
    ui.textWrapped('Practice и Race · Документы / Assetto Corsa / CorsaHUD / damage. Сохраняются замеры до и после события.')
    if o.damageError or o.damageFile and o.damageFile.error then ui.textWrapped('Ошибка записи повреждений. См. журнал CSP.') end
  end
  toggle(cfg,'telemetry','Автозапись в Practice и Race')
  toggle(cfg,'field','Весь заезд и траектории соперников · 48 ч')
  if cfg.field then
    ui.textWrapped(cfg.telemetry and cfg.history and 'Офлайн · все машины до 20 Гц, рядом до 60 Гц. В Studio выбери «Скачать заезд».'
      or 'Для полной записи включи автозапись и личную историю.')
    local q=r.field
    if q and q.error then ui.textWrapped('Запись траекторий прервана · '..tostring(q.error))
    elseif q then ui.text(string.format('Заезд   %.1f МиБ   ·   машин   %d',((q.driverBytes or 0)+q.bytes+q.total)/1048576,math.max(1,q.count))) end
  end
  toggle(cfg,'debugAI','Сохранять диагностику ИИ отдельно')
  scale(cfg,'maxMB','Кольцевой буфер, МиБ',8,32,'%.0f')
  ui.textWrapped('Буфер используется без полной записи и для диагностики ИИ. Подробные данные удаляются через 48 ч при запуске HUD или Studio.')
  ui.text(string.format('Подробные   %.1f МиБ   ·   прежние   %.1f',r.used/1048576,(r.legacy or 0)/1048576))
  ui.textWrapped(r.libraryError and 'Ошибка истории  ·  '..r.libraryError or 'Личная история  ·  до 8 МиБ  ·  сохраняется отдельно')
  ui.text('Состояние   '..(r.error or (r.active and (r.ai and 'ИИ' or 'Запись') or 'Ожидание')))
  if r.extError then ui.textWrapped('Запись инженера прервана  ·  '..tostring(r.extError))
  elseif r.ext then ui.text('Инженер   '..r.ext.count..' замеров') end
  if r.key then ui.text(r.key..'  /  '..r.rows..' строк') end
  ui.textWrapped('После заезда откройте CorsaHUD Studio или 00 Аналитика.command на Mac.')
  if cfg.telemetry and cfg.history and not cfg.field then
    ui.textWrapped(r.reviewOff and 'Журнал Studio недоступен. Основная запись сохраняется отдельно.' or
      'Журнал Studio  ·  дополнительно до 16 МиБ для разбора длинных заездов.')
  end
  ui.separator()
  ui.text('Lua   '..(meters.p95 and string.format('p95 %.2f  /  p99 %.2f мс',meters.p95,meters.p99) or 'идёт замер'))
  if meters.engineerMean then
    ui.text(string.format('Инженер   ср. %.3f мс    пик %.3f мс',meters.engineerMean,meters.engineerPeak))
    ui.text(string.format('Запись     ср. %.3f мс',meters.recordMean))
    ui.text(string.format('Призрак   %.4f мс    Тренер   %.4f мс',meters.guideMean or 0,meters.trainerMean or 0))
  end
  ui.textWrapped('Последние 480 кадров. Время обновления и вывода HUD, без окна настроек и работы GPU.')
  if next(o.failed) then ui.textWrapped('Остановлен модуль '..tostring(next(o.failed))..'. Подробности в журнале CSP.') end
end
function O.draw(o,n,meters)
  local p,cfg=o.profile,o.settings
  if not p then ui.text('CorsaHUD '..U.version()..'  /  ожидание сессии');return end
  local pending=cfg.dirty
  cfg.dirty=false
  ui.textWrapped('CorsaHUD '..U.version()..'   /   '..p.id)
  ui.text(p.profile..'   /   '..p.mode..'   /   '..U.short(o.track.name,23))
  ui.separator()
  toggle(cfg,'enabled','CorsaHUD включён')
  if ui.beginTabBar('##chTabs') then
    if ui.beginTabItem('Профиль') then device(o);ui.endTabItem() end
    if ui.beginTabItem('Вид') then style(o);ui.endTabItem() end
    if ui.beginTabItem('Приборы') then modules(o,n);ui.endTabItem() end
    if ui.beginTabItem('Призрак') then ghost(o);ui.endTabItem() end
    if ui.beginTabItem('Инженер') then engineer(o);ui.endTabItem() end
    if ui.beginTabItem('Гараж') then G.draw(o);ui.endTabItem() end
    if ui.beginTabItem('Запись') then data(o,meters);ui.endTabItem() end
    ui.endTabBar()
  end
  ui.separator()
  if ui.button('Сбросить профиль и общие опции') then S.reset(cfg,p.id) end
  if cfg.error then ui.text('Не удалось записать настройки') end
  if cfg.dirty then
    H.configure(o)
    o.saveAt=os.preciseClock()+0.32
    n.tick=nil
  else cfg.dirty=pending end
end
return O

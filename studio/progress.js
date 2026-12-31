function coachPool(a){
 const pool=contextRows(a.s,a).filter(b=>b.turns.some(Boolean)&&b!==a);
 const targets=pool.length?pool:a.s.laps.filter(b=>b!==a&&b.ref&&b.turns.some(Boolean));
 return targets.sort((x,y)=>x.ms-y.ms);
}
function splitInsight(a,i,rows){
 const g=a.s.gates[i],p=a.turns[i];
 const peers=rows.map(b=>({b,t:turnMatch(a,b,i)})).filter(z=>z.t);
 if(!p||!peers.length)return null;
 const target=median(peers.slice(0,5).map(z=>z.t[0]));
 const closest=peers.slice(0,5).sort((x,y)=>Math.abs(x.t[0]-target)-Math.abs(y.t[0]-target))[0];
 const medianCells=p.map((_,k)=>median(peers.slice(0,5).map(z=>z.t[k])));
 const top=medianCells[0],dt=Math.round(p[0]-top);
 const recent=peers.filter(v=>v.b.s.date<a.s.date||v.b.s===a.s&&v.b.at<a.at)
   .sort((x,y)=>y.b.s.date-x.b.s.date||y.b.at-x.b.at).slice(0,5);
 const spread=mad(peers.map(x=>x.t[0])), threshold=Math.max(100,spread*.65);
 const slow=recent.filter(x=>x.t[0]-top>threshold).length;
 let text='Участок пройден близко к ориентиру.';
 const d=p.map((x,k)=>is(x)&&is(medianCells[k])?x-medianCells[k]:null);
 if(dt>80)text='Проверь участок на наложении кругов.';
 if(dt< -80)text='На этом участке ты быстрее ориентира.';
 const examples=[];
 if(is(d[4])&&Math.abs(d[4])>=6)examples.push('Торможение началось на '+num(Math.abs(d[4]))+' м '+(d[4]>0?'позже':'раньше'));
 if(is(d[2])&&Math.abs(d[2])>=3)examples.push('Минимум скорости '+(d[2]>0?'выше':'ниже')+' на '+num(Math.abs(d[2]),1,' км/ч'));
 if(is(d[5])&&Math.abs(d[5])>=9)examples.push('Газ 90% набран на '+num(Math.abs(d[5]))+' м '+(d[5]>0?'позже':'раньше'));
 if(is(d[3])&&Math.abs(d[3])>=2)examples.push('На выходе '+(d[3]>0?'быстрее':'медленнее')+' на '+num(Math.abs(d[3]),1,' км/ч'));
 let task='';
 if(dt>80&&peers.length>=3&&a.ref){
  if(d[5]>10&&d[3]<-2)task='Сравни момент открытия газа после минимальной скорости и скорость на выходе.';
  else if(d[4]>8&&d[2]<-3)task='Сопоставь позднее начало торможения с потерей скорости внутри поворота.';
  else if(d[4]<-8&&d[1]<-2)task='Посмотри, на каком метре теряется скорость ещё до входа.';
  else task='Сопоставь график скорости и педалей до входа и после выхода.';
 }
 return {i,g,p,dt,top,examples,text,task,count:peers.length,base:medianCells,
         peer:closest.b,recent:recent.length,slow,spread};
}
function coach(query){
 const s=S;
 const eligible=s.laps.filter(b=>b.turns.some(Boolean));
 let focus=byKey.get(query.get('lap'));
 if(!eligible.includes(focus))focus=best(eligible)||eligible[0];
 const header=screenTitle(s,tab);
 if(!focus){
  page.innerHTML=header+`<section class="panel">${empty('Для разбора не хватает траектории','Нужен круг с координатами и непрерывной записью хотя бы на одном повороте.',btn('Выбрать заезд','history','secondary','book'))}</section>`;
  return;
 }
 const peers=coachPool(focus);
 const picker=`<div class="inline"><span class="hint">Разобрать</span><select class="auto" id="coachLap" aria-label="Круг тренера">${eligible.map(b=>choice(b.key,rowLabel(b)+' · '+lapTime(b.ms)+' · '+states[b.status],b===focus)).join('')}</select></div>`;
 const data=s.gates.map((g,i)=>splitInsight(focus,i,peers)).filter(Boolean);
 const order=data.slice().sort((a,b)=>b.dt-a.dt);
 const fastest=order.at(-1);
 const defaultRow=order[0]?.dt>55?order[0]:fastest;
 let current=data.find(x=>x.i===Number(query.get('t'))&&query.has('t'))||defaultRow;
 const maxGap=Math.max(1,...data.map(x=>Math.abs(x.dt)));
 const count=Math.min(5,peers.length);
 const desc=focus.ref?'Ориентир — медиана прохождений на твоих быстрых чистых кругах.':'Круг вне зачёта тренера. Его можно разобрать, но он не участвует в формировании ориентира.';
 page.innerHTML=header+`<div class="stack">
  <section class="panel">${panelHead('Разбор поворотов',picker)}
  <div class="coachIntro">${desc} ${count?'В сравнении '+count+' из '+peers.length+' подходящих кругов.':''}</div></section>
  ${current?`<div class="half">
   <section class="panel coachList">${panelHead('Где меняется время','<span class="hint">К ориентиру, с</span>')}
   <div class="turnStats">${data.map(x=>`<button data-do="focusTurn" data-value="${x.i}">
    <span><small>${pad(x.i+1)}</small>${esc(x.g[3])}</span>
    <i><i class="${x.dt<0?'gain':'loss'}" style="width:${100*Math.abs(x.dt)/(maxGap*2)}%"></i></i><strong>${delta(x.dt)}</strong></button>`).join('')}</div>
   <div class="legend pad">${lamp(colors[0],'Быстрее')}${lamp('#ff8384','Медленнее')}</div></section>
   <div id="focusCard" class="panel"></div>
  </div><section class="panel">${panelHead('Техника прохождения',tag('Круг '+focus.num,'type'))}
  <div class="scroll"><table><thead><tr><th>Поворот</th><th>Время, с</th><th>Ориентир</th><th>Тормоз, м</th><th>Вход, км/ч</th><th>Минимум</th><th>Выход</th><th>Газ 90%, м</th><th></th></tr></thead>
  <tbody>${data.map(x=>`<tr><td>${esc(x.g[3])}</td><td>${seconds(x.p[0])}</td><td>${seconds(x.top)}</td>
  ${[4,1,2,3,5].map(k=>`<td>${num(x.p[k],k===4||k===5?0:1)}</td>`).join('')}<td>${compareLink(focus,x.peer,Math.round((x.g[1]+x.g[2])/2),x.g[2]-x.g[0]+370)}</td></tr>`).join('')}</tbody></table></div>
  ${notes('Поворот включает до 72 м перед входом. Дистанции от линии старта. Тормоз — первое нажатие от 12% перед минимумом скорости, газ — первое достижение 90% после него. Точки примерные и зависят от частоты записи. Сравнение открывает реальный круг с ближайшим временем поворота к медиане.')}</section>`:
  `<section class="panel">${empty('Нет сопоставимого ориентира','Понадобится ещё один чистый круг на этой машине и конфигурации с подходящими условиями. Пока можно вручную наложить два графика.',compareLink(focus,candidate(focus)))}</section>`}
 </div>`;
 $('#coachLap').onchange=e=>route('coach',s,{lap:e.target.value});
 if(!current)return;
 function focusTurn(i){
  const x=data.find(t=>t.i===+i);if(!x)return;
  current=x;
  for(const row of $$('.turnStats button'))row.classList.toggle('active',+row.dataset.value===x.i);
  const box=$('#focusCard'),enough=x.recent>=3&&x.slow>=3;
  box.innerHTML=panelHead(x.g[3],tag(x.count>=3?'Опорных кругов · '+Math.min(5,x.count):'Малая выборка',x.count>=3?'type':'alert'))+
  `<div class="coachFocus"><div class="turnMap">${circuit(s,{compact:true})}</div><div class="focusText"><div class="big">${delta(x.dt)} <small>с</small></div><b>${x.text}</b>
  <p>${x.g[0]}–${x.g[2]} м · ${seconds(x.p[0])} с</p></div></div>
  <div class="focusBody">${x.examples.map(v=>'<p>'+esc(v)+'.</p>').join('')}
  ${enough?`<p class="warn">В ${x.slow} из ${x.recent} предыдущих прохождений была потеря на этом участке.</p>`:''}
  ${x.task?'<p class="practice">'+x.task+'</p>':''}
  <div class="inline">${btn('Открыть на графике','analyzeTurn','primary','activity')}<span class="hint">${when(x.peer.s)} · круг ${x.peer.num}</span></div></div>`;
  const map=bindMap(box,s,{compact:true,hover:()=>{},go:m=>{const i=s.gates.indexOf(gateAt(s,m));if(i>=0)focusTurn(i)}});
  map.highlight?.(x.g[0],x.g[2]);map.move?.([x.p[6]],null);
  route('coach',s,{lap:focus.key,t:x.i},true);
 }
 action.focusTurn=focusTurn;action.analyzeTurn=()=>jumpTurn(focus,current.peer,current.g);
 focusTurn(current.i);
}
function progress(){
 const s=S,main=anchor(s),family=runs.filter(t=>pair(t,s)).reverse();
 let scope=contextRows(s,main).length?'near':'all';
 page.innerHTML=screenTitle(s,tab)+`<div class="stack">
  <div class="panel">${panelHead('История темпа',chips('scope',[['near','Похожие условия'],['all','Все условия']],scope))}<div class="pad hint" id="scopeLine"></div></div>
  <div id="trend" class="stack"></div></div>`;
 function show(){
  const list=family.map(t=>{
   const laps=t.laps.filter(x=>clean(x)&&(scope==='all'||conditions(main,x)));
   return {s:t,laps,fast:best(laps),mid:typical(laps)};
  }).filter(v=>v.laps.length);
  const all=list.flatMap(x=>x.laps),pr=best(all);
  $('#scopeLine').textContent=scope==='near'?'Одинаковые машина, конфигурация, физика и состав. Сопоставимые температура, сцепление, влажность и расход.':'Одна машина и конфигурация трассы. Состав, физика и условия могли отличаться.';
  if(!pr){$('#trend').innerHTML=`<section class="panel">${empty('Нет чистых кругов в выборке','Попробуй расширить выборку или открыть другую машину.')}</section>`;return}
  const bestSeries=list.filter(v=>v.laps.length>=3).sort((u,v)=>u.mid-v.mid)[0];
  const first=list[0].fast, last=list.at(-1).fast;
  const target=scope==='near'?main:pr;
  const matches=all.filter(x=>x.ref&&conditions(target,x)&&x.sectors.length&&x.sectors.length===target.sectors.length&&
    x.splits.every((p,i)=>Math.abs(p[2]-target.splits[i][2])<50));
  const theoretical=matches.length?target.sectors.map((x,i)=>matches.slice().sort((a,b)=>a.sectors[i]-b.sectors[i])[0]):[];
  const points=list.map(v=>({label:date(v.s.date)+' '+clock(v.s.date),y:v.fast.ms,b:v.mid,focus:v.fast===pr,entry:v,
    tip:`<b>${when(v.s)}</b><br>Лучший · ${lapTime(v.fast.ms)}<br>Медиана · ${lapTime(v.mid)}<br>Чистых · ${v.laps.length}`}));
  const minDiff=list.length>1?last.ms-first.ms:null;
  $('#trend').innerHTML=`<div class="metrics">
  ${metric('Лучший в выборке',lapTime(pr.ms),when(pr.s),'good')+metric('Чистые круги',String(all.length),'Заездов · '+list.length)+metric('Изменение',delta(minDiff)+(minDiff!==null?' с':''),'Последний к первому')+
    metric('Лучшая медиана',lapTime(bestSeries?.mid),bestSeries?when(bestSeries.s):'От 3 чистых кругов')+
    metric('Идеальный круг',theoretical.length?lapTime(sum(theoretical.map((b,i)=>b.sectors[i]))):'—','Сумма лучших секторов')}</div>
  <section class="panel trend">${panelHead('Темп по заездам',`<div class="legend">${lamp(colors[0],'Лучший')+lamp(colors[1],'Медиана')}</div>`)}
   <div id="progressPlot" class="pad">${dotChart(points,{width:1160,height:255,left:92,ticks:8,flip:true})}</div>
  </section>
  ${theoretical.length?`<section class="panel">${panelHead('Твои лучшие секторы',tag('Сопоставимо · '+matches.length,'type'))}
  <div class="sectorCards">${theoretical.map((b,i)=>`<div>${lamp(colors[i%colors.length],'Сектор '+(i+1))}<strong>${seconds(b.sectors[i])}</strong><p>${when(b.s)} · круг ${b.num}</p>
   ${compareLink(b,b===pr?candidate(b):pr,Math.round(((b.splits[i-1]?.[2]||0)+(b.splits[i]?.[2]||b.s.length))/2),
     Math.round((b.splits[i]?.[2]||b.s.length)-(b.splits[i-1]?.[2]||0)),'К сектору')}</div>`).join('')}</div>
   ${notes('Идеальный круг складывается из лучших замеренных секторов в близких условиях. Это ориентир, отдельного заезда с таким временем могло не быть.')}</section>`:''}
  <section class="panel">${panelHead('Заезды',btn('Экспорт','progressCsv','link','download'))}
  <div class="scroll"><table><thead><tr><th>Заезд</th><th>Состав</th><th>Асфальт</th><th>Чистых</th><th>Лучший</th><th>Медиана</th><th>Разброс</th><th>л/круг</th><th></th></tr></thead>
   <tbody>${[...list].reverse().map(v=>`<tr><td>${btn(when(v.s),'session','link neutral','',v.s.id)}</td><td>${esc(v.fast.code||'—')}</td><td>${num(v.fast.temp,0,' °C')}</td><td>${v.laps.length}</td><td class="time ${pr===v.fast?'good':''}">${lapTime(v.fast.ms)}</td>
   <td>${lapTime(v.mid)}</td><td>${v.laps.length>1?num(mad(v.laps.map(b=>b.ms))/1000,3,' с'):'—'}</td><td>${num(median(v.laps.map(b=>b.burn)),2)}</td><td>${compareLink(v.fast,v.fast===pr?candidate(pr):pr)}</td></tr>`).join('')}</tbody></table></div></section>`;
  bindChart($('#progressPlot'),points,p=>route('overview',p.entry.s));
  action.progressCsv=()=>exportLaps(all);
 }
 action.scope=(v,el)=>{scope=v;for(const x of el.parentNode.children)x.setAttribute('aria-pressed',x===el);show()};
 show();
}


function category(key){
 const hit=[['PRESSURE','Давление'],['CAMBER','Развал'],['TOE','Схождение'],['DAMP','Амортизаторы'],
  ['ROD_LENGTH|HEIGHT','Клиренс'],['SPRING|PACKER','Пружины и отбойники'],['ARB','Стабилизаторы'],['WING|AERO|SPLITTER','Аэродинамика'],
  ['GEAR|RATIO','Передаточные числа'],['DIFF','Дифференциал'],['BRAKE_POWER|FRONT_BIAS','Тормоза'],['^ABS','ABS'],['TRACTION','TC'],
  ['COMPOUND','Состав шин'],['ENGINE|BOOST|TURBO','Двигатель'],['ERS|MGU|RECOVERY','Энергия']].find(([pattern])=>new RegExp(pattern).test(key));
 return hit?hit[1]:key;
}
const keyName={PRESSURE_LF:'Давление ПЛ',PRESSURE_RF:'Давление ПП',PRESSURE_LR:'Давление ЗЛ',
 PRESSURE_RR:'Давление ЗП',TRACTION_CONTROL:'Трекшн-контроль',FRONT_BIAS:'Баланс тормозов',ABS:'ABS',COMPOUND:'Индекс состава'};
function configName(a){
 const p=a.cold;
 return (a.code?a.code+' · ':'')+(p.some(is)?p.map(t=>num(t,0)).join(' / ')+' PSI':'Без значений PSI');
}
function setupGroups(s){
 const rows=lapsFor(s).filter(x=>is(x.setup)&&x.s.setups[x.setup]);
 return [...group(rows,x=>JSON.stringify(Object.entries(x.s.setups[x.setup]).sort(([a],[b])=>a.localeCompare(b)))+
   '|'+x.s.physics+'|'+x.s.patch).values()].map((items,i)=>{
  const x=items[0],fast=best(items.filter(b=>b.ref));
  return {i,x:fast||x,spec:x.s.setups[x.setup],items,fast,title:configName(x)};
 });
}
function setups(query){
 const s=S,sets=setupGroups(s);
 const current=byKey.get(query.get('lap'))||anchor(s);
 const exact=sets.find(g=>g.items.includes(current));
 if(!sets.length){page.innerHTML=screenTitle(s,tab)+`<section class="panel">${empty('Нет сохранённых настроек','Для этой машины и конфигурации пока нет снимка параметров из гаража. Открой заезд с инженерной телеметрией.',btn('Заезды','history','secondary','book'))}</section>`;return}
 let a=exact||sets.find(g=>g.items.some(b=>b.s===s))||sets[0],b=sets.find(t=>t!==a&&t.fast)||sets.find(t=>t!==a);
 let detailsMode='diff';
 page.innerHTML=screenTitle(s,tab)+'<div class="stack" id="config"></div>';
 function display(){
  const base=a.items.includes(current)&&current.ref?current:a.x;
  const options=x=>sets.map(g=>choice(g.i,`№${g.i+1} · ${g.title} · ${when(g.x.s)}`,x===g)).join('');
  const diffs=[...new Set([...Object.keys(a.spec),...Object.keys(b?.spec||{})])].sort((x,y)=>category(x).localeCompare(category(y),'ru'));
  const changes=diffs.filter(k=>b&&a.spec[k]!==b.spec[k]);
  const families=[...new Set(changes.map(category))];
  const good=g=>g?.items.filter(x=>x.ref&&clean(x)&&conditions(x,base,true))||[];
  const ga=good(a),gb=good(b);
  const enough=ga.length>=3&&gb.length>=3;
  const fair=enough&&families.length===1&&changes.every(k=>k in a.spec&&k in b.spec);
  const spread=xs=>mad(xs.map(l=>l.ms));
  const sign=ga.length&&gb.length?typical(ga)-typical(gb):null;
  const noise=enough?Math.max(120,spread(ga)+spread(gb)):0;
  const title=!b?'Пока одна конфигурация':!enough?'Недостаточно сопоставимых кругов':!fair?'Одновременно менялось несколько параметров':
    Math.abs(sign)<=noise?'Разница внутри разброса':'Медиана '+(sign<0?'A':'B')+' быстрее на '+num(Math.abs(sign)/1000,3,' с');
  const summary=!b?'Появится после сохранения другой конфигурации.':!enough?
   'Для оценки нужны минимум три чистых круга на каждом варианте в сходных условиях. Трафик, повреждения и разница в массе топлива ограничивают выборку.':
    !fair?'Сравнивай конфигурации целиком. Влияние отдельной группы настроек выделить нельзя.':
    'Разница рассчитана по твоим кругам. На неё также могли повлиять прогрев шин, траектория и накопленный опыт.';
  const pick=key=>`<label class="pick ${key}"><span>${key}</span><select aria-label="Настройки ${key}" id="set${key}">${options(key==='A'?a:b)}</select></label>`;
  const card=(g,key,rows)=>`<section class="panel setupCard">${panelHead(key+' · '+g.title,tag('Кругов · '+rows.length,rows.length>=3?'type':'muted'))}
   <div class="miniStats">${[['Лучший',lapTime(best(rows)?.ms)],['Медиана',lapTime(typical(rows))],['Разброс',rows.length>=2?num(spread(rows)/1000,3,' с'):'—'],['Бак',num(median(rows.map(l=>l.fuel)),1,' л')]].map(([title,value])=>`<div><small>${title}</small><b>${value}</b></div>`).join('')}</div>
   <div class="pad"><div class="tyreBars">${wheel.map((w,i)=>{
    const recorded=rows.map(r=>r.hot?.[i]).filter(is);
    const psi=median(recorded),target=median(rows.map(l=>l.target?.[i]));
    const gap=is(psi)&&is(target)?psi-target:null;
    return `<div><b>${w}</b><i title="Отклонение от цели ±4 PSI">${is(gap)?`<span style="left:${clamp(50+gap*12.5,1,99)}%;background:${gap>0.5?'var(--warn)':gap<-.5?'var(--b)':'var(--a)'}"></span>`:''}</i><span>${num(psi,2)}</span><small>из ${recorded.length}</small></div>`;
   }).join('')}</div></div></section>`;
  const join=`<div class="assessment"><div class="spark">${icon('info',20)}</div><div><h3>${esc(title)}</h3><p>${esc(summary)}</p></div>
  ${fair?compareLink(best(ga),best(gb),undefined,undefined,'Наложить лучшие'):''}</div>`;
  const body=detailsMode==='diff'&&b?changes:diffs;
  $('#config').innerHTML=`<section class="panel">
   ${panelHead('Сравнение настроек',tag('Вариантов · '+sets.length))}
   <div class="picks pad">${pick('A')}${b?iBtn('swap','Поменять настройки местами','swapConfig')+pick('B'):''}</div>
   ${!exact?notes('На выбранном круге нет снимка. Для сравнения открыты сохранённые настройки этой машины и трассы.'):''}
   ${join}</section>
   <div class="${b?'half':'stack'}">${card(a,'A',ga)}${b?card(b,'B',gb):''}</div>
   <section class="panel">${panelHead('Параметры гаража',`<div>${b?chips('params',[['diff','Изменения · '+changes.length],['all','Все · '+diffs.length]],detailsMode):''}${iBtn('download','Скачать сравнение настроек','downloadSettings')}</div>`)}
    <div class="scroll settingsTable"><table><thead><tr><th>Группа</th><th class="left">Параметр</th><th class="good">A</th>${b?'<th class="blue">B</th><th>A − B</th>':''}</tr></thead>
    <tbody>${body.map(k=>`<tr><td>${esc(category(k))}</td><td class="left">${esc(keyName[k]||k)}</td><td class="good">${esc(a.spec[k]??'—')}</td>
    ${b?`<td class="blue">${esc(b.spec[k]??'—')}</td><td>${is(a.spec[k])&&is(b.spec[k])?signed(a.spec[k]-b.spec[k],Number.isInteger(a.spec[k]-b.spec[k])?0:2):'—'}</td>`:''}</tr>`).join('')}</tbody></table></div>
    ${!body.length?notes('Значения совпали. Версии физики автомобиля могут отличаться.'):''}
    ${notes('PSI в заголовках — холодная настройка. На шкалах — медиана стабильного давления по данным инженера, середина соответствует цели машины. «Из» показывает число замеров. Значения параметров гаража сохранены в шкале игры, без перевода делений в градусы.')}</section>
    <section class="panel">${panelHead('Все варианты на этой трассе',tag('Без фильтра по топливу'))}
    <div class="scroll"><table><thead><tr><th>Конфигурация</th><th>Заездов</th><th>Чистых</th><th>Лучший</th><th>Медиана</th><th>Круг</th><th></th></tr></thead>
    <tbody>${sets.map(g=>{
     const xs=g.items.filter(x=>clean(x)&&x.ref);
     return `<tr><td>№${g.i+1} · ${esc(g.title)}</td><td>${new Set(g.items.map(x=>x.s)).size}</td><td>${xs.length}</td><td class="time">${lapTime(g.fast?.ms)}</td><td>${lapTime(typical(xs))}</td><td>${btn(when(g.x.s)+' · '+g.x.num,'linkLap','link neutral','',g.x.key)}</td>
      <td>${btn('Открыть A','chooseA','link','',g.i)}</td></tr>`}).join('')}</tbody></table></div>
    ${notes('Для сравнения A и B круги отобраны относительно A. Разница топлива не больше 10% бака или 3 л, если бак маленький. Внизу — все сохранённые варианты, включая настройки без чистого времени. Данные только для анализа, изменения в игру не отправляются.')}</section>`;
  action.params=v=>{detailsMode=v;display()};
  action.swapConfig=()=>{[a,b]=[b,a];display()};
  action.chooseA=v=>{const t=sets[+v];if(t===b)b=a;a=t;display();scrollTo(0,0)};
  action.downloadSettings=()=>exportRows('setup',['parameter','A','B'],diffs.map(k=>[k,a.spec[k],b?.spec[k]]));
  $('#setA').onchange=e=>{const t=sets[+e.target.value];if(t===b)b=a;a=t;display()};
  if(b)$('#setB').onchange=e=>{const t=sets[+e.target.value];if(t===a)a=b;b=t;display()};
 }
 display();
}

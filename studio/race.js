const damageNames=['Перед','Зад','Левый борт','Правый борт','Подвеска ПЛ','Подвеска ПП','Подвеска ЗЛ','Подвеска ЗП','Двигатель','Коробка'];
const stages={
  offer:'Предложение инженера',alternative:'Другой вариант',draft:'Открыт план',approved:'Подтверждено пилотом',dismissed:'Закрыто без заказа',
  accepted:'Заказ принят к передаче',matched:'Сверено с меню AC',lane:'Меню при въезде',box:'В боксах',
  verified:'Выполнение подтверждено',nominal:'Ремонт без подтверждения',observed:'По датчикам',partial:'Выполнено частично',
  stopped:'Передача прервана',kept:'Сохранён прошлый заказ',missed:'Без подтверждённой остановки',
  'clear-begin':'Очистка меню','clear-skipped':'Сброс пропущен',cleared:'Меню очищено','lane-unread':'Меню не считано'
};
function plan(raw){
 const [fuel,tyre,fl,fr,rl,rr,body,susp,motor]=String(raw||'').split('/');
 if(!motor)return raw;
 const result=[];
 if(+fuel>0)result.push('+'+num(+fuel,0,' л'));
 if(tyre==='NONE'||tyre==='NOCHANGE')result.push('Шины оставить');
 else if(tyre&&tyre!=='-'){
  result.push('Шины '+tyre);
  if([fl,fr,rl,rr].every(v=>Number.isFinite(+v)))result.push([fl,fr,rl,rr].join(' / ')+' PSI');
 }
 if(body&&body!=='NO'&&body!=='-')result.push(({YES:'Кузов',FRONT:'Перед',REAR:'Зад',BOTH:'Перед и зад'})[body]||body);
 if(susp==='YES')result.push('Подвеска');
 if(motor==='YES')result.push('Двигатель');
 return result.join(' · ')||'Без работ';
}
function orderLog(s){
 const events=[];
 for(const ev of s.orders){
  const last=events.at(-1);
  if(ev.stage==='observed'&&last&&last.stage===ev.stage&&ev.token===last.token&&/^fuel=/.test(ev.detail)&&/^fuel=/.test(last.detail)){
   last.detail=ev.detail;last.date=ev.date;continue;
  }
  events.push({...ev});
 }
 if(!events.length)return empty('Нет записей о заказах','Состояние машины и посещения пит-лейна показаны по телеметрии.');
 const groups=group(events.filter(x=>x.token&&x.stage==='accepted'),x=>x.token);
 const count=events.filter(x=>x.stage==='offer'||x.stage==='alternative').length;
 const brief=`<div class="orderCounts">${[['Предложено',count||'—'],['Принято',events.filter(x=>x.stage==='approved').length||groups.size],['Сверено с AC',events.filter(x=>x.stage==='matched').length],['Подтверждено',events.filter(x=>x.stage==='verified').length]].map(([t,v])=>`<div><small>${t}</small><b>${v}</b></div>`).join('')}</div>`;
 const legacy=!events.some(x=>!x.token);
 return brief+`<ol class="orders">${events.map(x=>{
  const success=['matched','verified','approved'].includes(x.stage),fail=['stopped','missed','partial','lane-unread'].includes(x.stage);
  let desc=['accepted','matched','lane','offer','draft','alternative','approved'].includes(x.stage)?plan(x.detail||x.target):x.detail;
  if(x.stage==='dismissed')desc='Пилот закрыл предложение';
  if(x.stage==='cleared'||x.stage==='clear-begin')desc='';
  if(x.stage==='box'&&String(desc).startsWith('fuel='))desc='В баке '+num(parseFloat(desc.slice(5)),1,' л');
  if(x.stage==='observed'&&String(desc).startsWith('fuel='))desc='Прирост в баке +'+num(parseFloat(desc.slice(5)),1,' л');
  const state=success?'good':fail?'bad':x.stage==='offer'?'blue':'';
  const short=groups.has(x.token)?'Заказ '+([...groups.keys()].indexOf(x.token)+1):x.lap?'Круг '+x.lap:'';
  return `<li><time>${is(x.date)?clock(x.date)+':'+pad(new Date(x.date*1000).getSeconds()):'—'}<small>${short}</small></time><div class="${state}"><b>${esc(stages[x.stage]||x.stage)}</b><p>${esc(desc)}${x.goal&&['offer','approved','accepted'].includes(x.stage)?' · Пит на круге '+x.goal:''}</p></div></li>`;
 }).join('')}</ol>`+(legacy?notes('В ранней записи нет исходных рекомендаций. Принятие заказа подтверждает решение пилота. Сверка с AC и выполнение работ отмечены отдельно.'):'');
}
function workSummary(p){
 let work=[];
 if(p.added)work.push('+'+num(p.added,1,' л'));
 if(p.swap)work.push('Смена шин'+(p.code?' · '+p.code:''));
 if(p.repairs?.length)work.push('Снижение урона · '+p.repairs.map(i=>damageNames[i]).join(', '));
 return work.join(' · ')||(!p.stored&&p.stand===0?'Проезд без остановки':'Нет замеров работ');
}
function visitLog(s){
 return s.stops.length?`<div class="visits">${s.stops.map(p=>`<div>
  <div class="inline">${tag('Круг '+p.lap,'pit')}<b>${esc(workSummary(p))}</b></div>
  <p>${p.incomplete?'Часть пит-лейна не записана':`Пит-лейн ${num(p.time,1,' с')} · стоянка ${num(p.stand,1,' с')}`}${is(p.tank)?' · на выезде '+num(p.tank,1,' л'):''}</p>
  ${p.swap&&p.cold?.some(is)?'<p>Холодные шины · '+p.cold.map(v=>num(v,1)).join(' / ')+' PSI</p>':''}</div>`).join('')}</div>`:empty('Нет заездов в боксы','Начальный выезд из гаража не считается остановкой.');
}
function stretches(s){
 const visits=s.stops,stints=[];
 const changes=s.events.filter(e=>e.kind==='tyre');
 const marks=[...visits.map(p=>p.end),...changes.map(e=>e.at)].sort((a,b)=>a-b);
 for(const lap of s.laps){
  const i=marks.filter(t=>t<=lap.end).length;
  const prev=stints.at(-1);
  if(!prev||prev.i!==i||prev.last.seg!==lap.seg||prev.last.num+1!==lap.num||((prev.last.set!==lap.set||prev.last.code!==lap.code)&&prev.last.status!=='pit')){
   stints.push({i,laps:[],first:lap});
  }
  const zone=stints.at(-1);zone.last=lap;zone.laps.push(lap);
 }
 return stints;
}
function stintTable(s){
 const stints=stretches(s);
 return `<div class="scroll"><table><thead><tr><th>Отрезок</th><th>Круги</th><th>Состав</th><th>Чистых</th><th>Лучший</th><th>Медиана</th><th>Разброс</th><th>л/круг</th><th>Износ в конце</th>${s.mode===3?'<th>Место</th>':''}</tr></thead><tbody>${stints.map((t,i)=>{
 const ls=t.laps.filter(clean),times=ls.map(b=>b.ms),peak=t.last.wear.filter(is),representative=t.laps.find(b=>b.status!=='pit')||t.first;
 return `<tr><td>${pad(i+1)}</td><td>${t.first.num===t.last.num?t.first.num:t.first.num+'–'+t.last.num}</td><td>${esc(representative.code||'—')}</td><td>${ls.length}</td>
  <td class="time good">${lapTime(amin(times))}</td><td>${lapTime(median(times))}</td><td>${times.length>1?num(mad(times)/1000,3,' с'):'—'}</td>
  <td>${num(median(ls.map(b=>b.burn)),2)}</td><td>${peak.length?num(Math.max(...peak),1,'%'):'—'}</td>${s.mode===3?'<td>'+(t.last.position?'P'+t.last.position:'—')+'</td>':''}</tr>`;
 }).join('')}</tbody></table></div>${notes('Новый отрезок начинается после пит-лейна, смены шин или разрыва сессии. Темп и расход по чистым кругам. Разброс — медианное отклонение от типичного времени. Износ — максимум четырёх колёс.')}`;
}
const flagNames={2:'Жёлтый флаг',3:'Скользкое покрытие',4:'Пит-лейн закрыт',5:'Чёрный флаг',6:'Медленная машина',7:'Медицинская машина',8:'Вызов в боксы',9:'Техническая проблема',10:'Предупреждение за поведение',11:'Остановка отменена',12:'Синий флаг',13:'Финиш',14:'Последний круг',15:'Заезд приостановлен',16:'Code 60'};
const eventNames={cut:'Срезка',damage:'Повреждение',contact:'Касание',off:'Вне трассы',penalty:'Штраф',tyre:'Смена шин',invalid:'Не зачтён',flag:'Флаг',impact:'Рост урона'};
function eventText(x){
 if(x.kind==='damage')return x.items.map(([i,v,t])=>`${damageNames[i]} ${i===8?'−':'+'}${num(v,i<4?1:4)}${i<4?' км/ч экв.':''}`).join(' · ');
 if(x.kind==='cut')return 'Игра зарегистрировала срезку';
 if(x.kind==='flag'&&flagNames[x.value])return flagNames[x.value];
 if(x.kind==='off')return 'Три или четыре колеса за границей';
 if(x.kind==='tyre')return x.code||'Сменился комплект';
 if(x.kind==='invalid')return 'Игра или телеметрия отметила нарушение';
 if(x.kind==='contact')return 'Датчик касания, включая поребрики';
 if(x.kind==='impact')return 'В записи нет разбивки по зонам';
 return 'Код AC · '+x.value;
}
function incidents(s,mode){
 const list=s.events.filter(x=>mode==='all'||mode==='damage'&&['impact','damage'].includes(x.kind)||
  mode==='track'&&['flag','penalty','off','invalid','cut'].includes(x.kind)||
  mode==='important'&&!['off','contact'].includes(x.kind));
 if(!list.length)return empty('Нет событий в этой группе');
 return `<div class="scroll eventLog"><table><thead><tr><th>Круг</th><th>Дистанция</th><th class="left">Событие</th><th class="left">Детали</th><th></th></tr></thead><tbody>${list.map(x=>{
  const b=s.laps.find(y=>y.seg===x.seg&&y.num===x.lap);
  return `<tr><td>${pad(x.lap)}</td><td>${num(x.m,0,' м')}</td><td class="left">${tag(eventNames[x.kind],['damage','penalty','cut'].includes(x.kind)?'error':'')}</td><td class="left">${esc(eventText(x))}</td><td>${compareLink(b,null,x.m,490,'График')}</td></tr>`;
 }).join('')}</tbody></table></div>${notes('Урон кузова показан в эквиваленте скорости удара из симулятора. Для подвески, КПП и двигателя указано изменение исходного значения датчика.')}`;
}


function sessionSeries(s,raw,mode){
 const labels={fuel:['Топливо','л',['fuel']],place:['Позиция','',['place']],
  psi:['Давление','PSI'],surface:['Поверхность','°C'],core:['Ядро','°C'],wear:['Износ','%'],
  water:['Температура','°C',['water','oil'],['Охлаждающая жидкость','Масло']],
  body:['Кузов','км/ч экв.',['front','rear','left','right'],damageNames.slice(0,4)],
  susp:['Подвеска','',['suspFL','suspFR','suspRL','suspRR']],life:['Ресурс двигателя','',['life']]};
 const [title,unit,keys,names]=labels[mode],keysList=keys||['FL','FR','RL','RR'].map(w=>w+'_'+mode);
 const cols=keysList.map(k=>db.channels.indexOf(k)),leg=names||(cols.length===4?wheel:[title]);
 const box=$('#sessionPlot');
 const nums=cols.flatMap(k=>raw.map(v=>v[k]).filter(is));
 if(!nums.length){box.innerHTML=empty('Этого канала нет в записи','Выбери другой показатель.');return}
 const W=1170,H=248,edge=65,w=W-edge-24,h=H-66;
 let mn=nums.reduce((p,v)=>Math.min(v,p)),mx=nums.reduce((p,v)=>Math.max(v,p));
 let padY=Math.max((mx-mn)*.13,mode==='susp'?.0001:mode==='place'?0:mode==='body'?.01:.2);
 if(mode==='place'){mn=1;mx=Math.max(2,s.grid||mx)}
 else {mn=Math.max(0,mn-padY);mx+=padY}
 let offset=0;
 const data=raw.map((row,i)=>{
   if(i&&row[0]<raw[i-1][0])offset+=raw[i-1][0]-row[0]+1000;
   return [row[0]+offset,row];
 });
 const t0=data[0][0],span=Math.max(1000,data.at(-1)[0]-t0);
 const pos=m=>edge+(m-t0)/span*w, y=v=>18+h*(mode==='place'?(v-mn)/(mx-mn):(mx-v)/(mx-mn));
 const prec=mode==='susp'?4:mode==='place'?0:mode==='body'?2:1;
 let grid='',lines='',marks='';
 for(let i=0;i<5;i++){
  let v=mn+(mx-mn)*i/4;if(mode==='place')v=Math.round(v);
  grid+=line(edge,y(v),edge+w,y(v),'#34404a',1,'3 5')+text(edge-12,y(v)+4,num(v,prec),'#97a8b7',12,'end');
 }
 let lane=null,lastTag=-100;
 data.forEach(([stamp,p],i)=>{
   if(!i||data[i-1][1][1]!==p[1]){
    const x=pos(stamp);
    if(x-lastTag>30){
     grid+=line(x,12,x,H-33,'#303941')+text(x,H-18,p[1],'#93a2b0',12);
     lastTag=x;
    }
   }
   if(p[8]&&lane===null)lane=stamp;
   if(lane!==null&&(!p[8]||i===data.length-1)){
    marks+=`<rect x="${pos(lane)}" y="10" width="${Math.max(1,pos(stamp)-pos(lane))}" height="${h+14}" fill="#ffbe6e15"/>${line(pos(lane),9,pos(lane),H-33,'#ffb768aa',1,'4 4')}`;
    lane=null;
   }
 });
 cols.forEach((k,j)=>{
  const ps=[];
  data.forEach(([stamp,p],i)=>{
    const last=i?data[i-1][1]:null;
    if(!is(p[k])){ps.push(null);return}
    if(last&&(p[0]-last[0]>3000||p[23]!==last[23]))ps.push(null);
    else if(last&&mode==='place'&&is(last[k]))ps.push([pos(stamp),y(last[k])]);
    ps.push([pos(stamp),y(p[k])]);
  });
  lines+=path(ps,colors[j],1.8);
 });
 box.innerHTML=`<div class="toolrow"><div class="legend">${leg.map((k,i)=>lamp(colors[i],k)).join('')+lamp('#ffc27b','Пит-лейн')}</div>
 <div class="hint">${title}${unit?' · '+unit:''} / круг</div></div>
 <div id="strip">${svg(W,H,marks+grid+lines+line(edge,8,edge,H-32,'#d6e6ed',1).replace('<line','<line id="bar" visibility="hidden"'),'Ход заезда · '+title,'sessionGraph')}</div>`;
 const strip=$('#strip'), bar=$('#bar');
 function pick(e){
  const pt=new DOMPoint(e.clientX,e.clientY).matrixTransform($('.sessionGraph').getScreenCTM().inverse());
  return near(data,t0+clamp((pt.x-edge)/w,0,1)*span);
 }
 strip.onpointermove=e=>{
  const [time,row]=pick(e),x=pos(time);
  bar.setAttribute('visibility','visible');bar.setAttribute('x1',x);bar.setAttribute('x2',x);
  tip(e,`<b>Круг ${row[1]} · ${num(row[2],0,' м')}</b><br><small>${duration((time-t0)/1000)} · ${num(row[3],0,' км/ч')}</small>${cols.map((k,i)=>`<div>${lamp(colors[i],leg[i]+'  '+num(row[k],prec,' '+unit))}</div>`).join('')}`);
 };
 strip.onpointerleave=()=>{bar.setAttribute('visibility','hidden');hideTip()};
 strip.onclick=e=>{
  const [,row]=pick(e),b=s.laps.find(v=>v.num===row[1]&&v.seg===row[23]);
  if(b){hideTip();if(traceable(b))compare(b,null,row[2],600);else lapSheet(b)}
 };
}
async function race(query,tick){
 const s=S;
 const {series}=await details(s);
 if(tick!==ticket)return;
 const visits=s.stops.filter(p=>p.stand>0),filled=s.stops.map(x=>x.added).filter(is);
 const durations=visits.map(x=>x.time).filter(is);
 const attacks=s.laps.filter(clean).map(x=>x.ms);
 const fuel=s.clean.map(b=>b.burn);
 const selectors=[['fuel','Бак'],['psi','PSI'],['surface','Поверхность'],['core','Ядро'],['wear','Износ'],['body','Кузов'],['susp','Подвеска'],['life','Мотор'],['water','Охлаждение']];
 if(s.mode===3)selectors.unshift(['place','Места']);
 const init=s.mode===3&&s.places.length?'place':'fuel';
 page.innerHTML=screenTitle(s,tab)+`<div class="stack">
  <div class="metrics">${s.mode===3?metric('Позиция',s.places.length?'P'+s.places[0]+' → P'+s.places[1]:'—',s.grid?'Участников · '+s.grid:'По ходу гонки'):metric('Типичный темп',lapTime(median(attacks)),'Чистые круги')}
  ${metric('На пит-лейне',durations.length?num(sum(durations),1,' с'):'—','Остановок · '+visits.length)}
  ${metric('Долив',filled.length?'+'+num(sum(filled),1,' л'):'—','По датчику топлива')}
  ${metric('Расход',num(median(fuel),2)+' <small>л/круг</small>','Медиана чистых')}
  ${metric('Комплекты',num(new Set(s.laps.map(x=>x.set).filter(is)).size||null),'По датчику смены')}</div>
  ${series?.length?`<section class="panel sessionPlot">${panelHead('Ход заезда',chips('series',selectors,init))}<div id="sessionPlot"></div></section>`:''}
  <section class="panel">${panelHead('Отрезки')}${stintTable(s)}</section>
  <div class="half"><section class="panel">${panelHead('Инженер и заказ',tag(s.orders.length?'Журнал':'Нет записей'))}${orderLog(s)}</section>
   <div class="stack"><section class="panel">${panelHead('Фактические остановки',tag('Телеметрия','type'))}${visitLog(s)}</section>
   <section class="panel">${panelHead('Шины по кругам',`<select id="tyreLap" aria-label="Круг для просмотра шин">${s.laps.map(b=>choice(b.key,rowLabel(b)+' · '+lapTime(b.ms),b===anchor(s))).join('')}</select>`)}<div id="wheelTable"></div>${notes('Холодное давление, медиана в движении и цель из данных машины. Износ на конец круга.')}</section></div></div>
  <section class="panel">${panelHead('События',chips('incident',[['important','Основные'],['damage','Повреждения'],['track','Трасса'],['all','Все']],'important'))}
   <div id="eventBox">${incidents(s,'important')}</div></section>
  </div>`;
 if(series?.length)sessionSeries(s,series,init);
 const picker=$('#tyreLap');picker.onchange=()=>$('#wheelTable').innerHTML=tyresTable(byKey.get(picker.value));picker.onchange();
 const select=(el)=>{for(const x of el.parentNode.children)x.setAttribute('aria-pressed',x===el)};
 action.incident=(v,el)=>{select(el);$('#eventBox').innerHTML=incidents(s,v)};
 action.series=(v,el)=>{select(el);sessionSeries(s,series,v)};
}

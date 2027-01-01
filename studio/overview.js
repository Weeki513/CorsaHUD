function turnMatch(a,b,i){
 if(!a||!b)return;
 const gate=a.s.gates[i];if(!gate)return;
 return b.turns[b.s.gates.findIndex(x=>Math.abs(x[1]-gate[1])<=6&&Math.abs(x[2]-gate[2])<=6)];
}
function differences(a,b){
 if(!a||!b)return [];
 return a.s.gates.map(([from,x,to,name],i)=>{
  const p=a.turns[i],q=turnMatch(a,b,i);
  return p&&q?{title:name,from,x,to,dt:p[0]-q[0],i,p,q}:null;
 }).filter(Boolean);
}
function jumpTurn(a,b,g){
 if(g&&a)compare(a,b,Math.round((g[1]+g[2])/2),Math.max(300,Math.round((g[2]-g[0])+370)));
}
function contrast(a,b){
 const ds=differences(a,b).sort((a,b)=>Math.abs(b.dt)-Math.abs(a.dt));
 if(!ds.length)return `<div class="quick">${icon('activity',23)}<div><b>${a?'Детальный график круга':'Нет замеренного круга'}</b><p>${a?'Проверь торможение, разгон и точки переключения.':'Заверши круг для сравнения темпа.'}</p></div>${compareLink(a,b,undefined,undefined,'Открыть')}</div>`;
 const g=ds[0],time=a.ms-b.ms;
 return `<div class="quick"><div class="spark">${icon('trend',21)}</div><div><b>${esc(g.title)} <span class="${g.dt<=0?'good':'bad'}">${diff(g.dt)} с</span></b><p>Круг ${a.num} против ${lapTime(b.ms)} · за круг ${delta(time)} с</p></div>${compareLink(a,b,Math.round((g.x+g.to)/2),g.to-g.from+370,'Разобрать')}</div>`;
}
function overallMetrics(s){
 const records=(db.retained||[]).filter(x=>x.ms&&x.date<s.date&&same(x.s,s)).map(x=>({...x,status:'clean',s:{...x.s,date:x.date}}));
 const pool=lapsFor(s).concat(records);
 const b=s.best,refs=b?pool.filter(x=>x!==b&&clean(x)&&x.s.date<s.date&&conditions(b,x)):[],pr=best(refs);
 const all=best(pool.filter(x=>clean(x)&&conditions(b||anchor(s),x)));
 const laps=s.laps, n=laps.length,issue=lots=>lots.filter(x=>x.status==='invalid').length;
 const pace=median(laps.filter(x=>clean(x)).map(x=>x.burn));
 const high=Math.max(...laps.map(b=>b.peak||0));
 let result=`<div class="metrics">${metric('Лучший круг',lapTime(b?.ms),b?rowLabel(b)+(pr&&b.ms<pr.ms?' · Новый PR':''):'Нет чистого времени','good')}
 ${metric('Личный рекорд',lapTime(all?.ms),all&&all.s!==s?when(all.s):pr?delta(b.ms-pr.ms)+' с к прошлому PR':all?'Первый результат':'Мало данных')}
 ${metric('Чистые круги',s.clean.length+' <small>/ '+n+'</small>',issue(laps)?'Не зачтено · '+issue(laps):'Включая неполные')}
 ${metric('Пиковая скорость',num(high||null)+' <small>км/ч</small>',high?'Круг '+laps.find(x=>x.peak===high).num:'Нет замеров')}
 ${s.mode===3?metric('Позиция',s.places.length?'P'+s.places[0]+' → P'+s.places[1]:'—',s.grid?'Машин · '+s.grid:'По ходу гонки'):metric('Расход',num(pace,2)+' <small>л/круг</small>',s.clean.length>1?'Медиана чистых':'На чистом круге')}</div>`;
 return result;
}
function overview(){
 const s=S,a=s.laps.find(x=>x===s.best&&traceable(x))||best(s.laps.filter(traceable))||s.laps.find(b=>traceable(b)&&b.ms)||s.laps.find(traceable);
 const other=candidate(a);
 const points=s.laps.map(b=>({label:b.num,y:timed(b)?b.ms:null,pit:b.status==='pit',invalid:!clean(b),focus:b===s.best,lap:b,
  tip:`<b>${rowLabel(b)} &nbsp; ${lapTime(b.ms)}</b><br><small>${states[b.status]} · ${num(b.peak,0,' км/ч')}</small>`}));
 const pace=typical(s.laps);
 page.innerHTML=screenTitle(s,'overview')+`<div class="stack">
 ${overallMetrics(s)}
 <div class="grid2">
 <section id="course" class="panel trackpanel">
 ${panelHead('Карта трассы',`<span class="muted">${num(s.length/1000,3,' км')} · ${duration(s.duration)}</span>`)}
 ${circuit(s,{pins:!!a,sectors:true})}
 </section>
 <section class="panel pacepanel">
 ${panelHead('Темп по кругам',s.clean.length>1?`<span class="muted">Медиана · ${lapTime(pace)}</span>`:'')}
 <div class="legend">${lamp(colors[0],'Чистый')}${lamp('#ef9090','Не зачтён')}<span class="lamp"><b class="warn">P</b> Пит-лейн</span></div>
 <div id="pace">${dotChart(points,{height:205,bridge:false,flip:true,showBest:true,color:'#70818f',dashed:true,msg:'Нет полных кругов вне пит-лейна'})}</div>
 ${contrast(a,other)}
 </section></div>
 <section class="panel" id="laps">
 ${panelHead('Круги',`<div>${chips('tableFilter',[['all','Все'],['clean','Чистые'],['invalid','Не зачтены'],['pit','Боксы']],'all')}${iBtn('download','Скачать таблицу кругов в CSV','csv')}</div>`)}
 <div class="scroll"></div></section>
 </div>`;
 bindMap($('#course'),s,{go:x=>{if(a)compare(a,other,Math.round(x),600)}});
 bindChart($('#pace'),points,v=>lapSheet(v.lap));
 const filter={state:'all',col:'order',asc:1};
 const sectorCount=Math.max(0,...s.laps.map(b=>b.sectors.length));
 const columns=[['order','Круг'],['status','Статус'],['ms','Время'],['delta','К лучшему'],
  ...Array.from({length:sectorCount},(_,i)=>['s'+i,'S'+(i+1)]),
  ['peak','Макс. км/ч'],['code','Шины'],['fuel','Бак, л'],['burn','л/круг'],['link','']];
 const bestParts=Array.from({length:sectorCount},(_,i)=>amin(s.clean.map(b=>b.sectors[i]).filter(is)));
 function table(){
  function field(b){
   let k=filter.col;
   if(k==='order')return s.laps.indexOf(b);
   if(k==='delta')return b.ms;
   if(/^s\d+$/.test(k))return b.sectors[+k.slice(1)];
   return b[k];
  }
  const list=s.laps.filter(b=>filter.state==='all'||b.status===filter.state);
  list.sort((a,b)=>{let x=field(a),y=field(b);return x==null?(y==null?0:1):y==null?-1:filter.asc*(x>y?1:x<y?-1:0)});
  $('#laps .scroll').innerHTML=list.length?`<table><thead><tr>${columns.map(([k,v])=>`<th class="${k==='status'?'left':''}">${v?btn(v+(k===filter.col?(filter.asc===1?' ↑':' ↓'):''),'sortLap','','',k):''}</th>`).join('')}</tr></thead>
  <tbody>${list.map(b=>`<tr class="${b===s.best?'pr':''}" data-do="linkLap" data-value="${b.key}" tabindex="0" aria-label="${rowLabel(b)}, ${states[b.status]}">
   <td><b>${pad(b.num)}</b>${s.repeated.has(b.num)?' · '+b.seg:''}</td><td class="left">${status(b)}</td>
   <td class="time ${b===s.best?'good':b.status==='invalid'?'bad':''}">${lapTime(b.ms)}</td>
   <td>${timed(b)&&s.best&&b!==s.best?delta(b.ms-s.best.ms):'—'}</td>
   ${bestParts.map((v,i)=>`<td class="${is(v)&&v===b.sectors[i]&&clean(b)?'good':'muted'}">${seconds(b.sectors[i])}</td>`).join('')}
   <td>${num(b.peak,1)}</td><td>${esc(b.code||'—')}</td><td>${num(b.fuel,1)}</td><td>${num(b.burn,2)}</td>
   <td>${compareLink(b,candidate(b),undefined,undefined,'График')||icon('right',15)}</td></tr>`).join('')}</tbody></table>`:empty('Нет таких кругов');
 }
 action.tableFilter=(v,el)=>{filter.state=v;for(const x of el.parentNode.children)x.setAttribute('aria-pressed',x===el);table()};
 action.sortLap=v=>{filter.asc=filter.col===v?-filter.asc:1;filter.col=v;table()};
 action.turn=i=>jumpTurn(a,other,s.gates[+i]);table();
}
function tyresTable(b){
 const value=(v,lo,hi,d=1,u='')=>`<span class="${is(v)&&is(lo)&&v<lo?'blue':is(v)&&is(hi)&&v>hi?'warn':''}">${num(v,d,u)}</span>`;
 return `<div class="scroll"><table><thead><tr><th>Шина</th><th>Хол. PSI</th><th>В пути</th><th>Цель</th><th>Пов. °C</th><th>Ядро °C</th><th>Износ</th></tr></thead>
 <tbody>${wheel.map((k,i)=>{const t=b.target[i];return `<tr><td title="${fullWheel[i]}">${k}</td><td>${num(b.cold[i],1)}</td>
 <td>${value(b.psi[i],is(t)?t-.5:null,is(t)?t+.5:null,2)}</td><td>${num(t,1)}</td><td>${num(b.surface[i],1)}</td>
 <td>${value(b.core[i],b.lo[i],b.hi[i])}</td><td>${num(b.wear[i],1,'%')}</td></tr>`}).join('')}</tbody></table></div>`;
}
function lapSheet(b){
 if(!b)return;
 const c=candidate(b);
 const msg=b.stored?'Архивная сводка. Детальные каналы сохранились частично или отсутствуют.':b.low?`Использовано ${b.low} точек резервной записи. Эта часть графика менее детальна.`:'';
 openSheet(rowLabel(b)+' · '+when(b.s),`<div class="pad inline lapTitle">${status(b)} <b class="time">${lapTime(b.ms)}</b> ${esc(b.s.model)} ${esc(b.code||'')}</div>
 <div class="metrics small">${metric('Топливо',num(b.fuel,1,' л'),'на старте')+metric('Скорость',num(b.peak,0),'максимум, км/ч')+metric('ABS',num(b.absPct,1,'%'),'при торможении')+metric('TC',num(b.tcPct,1,'%'),'под газом')}</div>
 <div class="panelHead"><h3>Состояние шин</h3></div>
 ${tyresTable(b)}
 ${notes('В пути — медиана давления за круг вне боксов. Износ на конец круга. Поверхность — среднее трёх зон, ядро — отдельно.')}
 ${msg?notes(msg):''}
 ${b.gaps.length?notes('Разрывы записи · '+b.gaps.length):''}
 ${b.cuts.length?notes('Отметка недействительного круга · '+b.cuts.join(', ')+' м'):''}
 <div class="toolrow">${compareLink(b,c,undefined,undefined,'Открыть телеметрию')||'<span></span>'}${btn('К настройкам авто','setupLap','secondary','arrow',b.key)}</div>`);
 action.setupLap=key=>{sheet.close();const x=byKey.get(key);route('setup',x.s,{lap:key})};
}

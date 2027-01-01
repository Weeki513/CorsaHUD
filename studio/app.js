const $=(css,root=document)=>root.querySelector(css), $$=(css,root=document)=>[...root.querySelectorAll(css)];
const page=$('#page'), sheet=$('#sheet'), db=JSON.parse($('#database').textContent);
$('#database').remove();
const runs=db.runs, byId=new Map(), byKey=new Map(), buffers=new Map();
const tabs={overview:'Обзор',compare:'Телеметрия',coach:'Тренер',race:'Стратегия',progress:'Прогресс',setup:'Настройки авто'};
const kinds={1:'Практика',2:'Квалификация',3:'Гонка',4:'Хотлап',5:'Заезд на время',6:'Дрифт',7:'Дрэг'};
const wheel=['ПЛ','ПП','ЗЛ','ЗП'], fullWheel=['Переднее левое','Переднее правое','Заднее левое','Заднее правое'];
const states={clean:'Чистый',invalid:'Не зачтён',pit:'Пит-лейн',partial:'Неполный',gap:'Разрыв',sensor:'Датчики',reverse:'Разворот',change:'Смена настроек'};
const colors=['#58e9ac','#7cb9ff','#ffb768','#c494ff','#f28093','#c3d7db'];
const io={
  list:'M8 6h12M8 12h12M8 18h12M3 6h1M3 12h1M3 18h1',
  book:'M3 6h7l2 2h9v12H3z M5 3h6l2 2h6', four:'M3 3h7v7H3zM14 3h7v7h-7zM3 14h7v7H3zM14 14h7v7h-7z',
  search:'M17 17l4 4M19 11a8 8 0 1 1-16 0 8 8 0 0 1 16 0',
  down:'M6 9l6 6 6-6', right:'M9 5l7 7-7 7', left:'M15 5l-7 7 7 7',
  jump:'M6 18L18 6M7 6h11v11',arrow:'M4 12h16m-6-6 6 6-6 6',
  close:'M6 6l12 12M6 18 18 6',download:'M12 3v12m-5-5 5 5 5-5M4 16v4h16v-4',
  info:'M22 12a10 10 0 1 1-20 0 10 10 0 0 1 20 0M12 11v5M12 7.5v.3',
  calendar:'M3 6h18v15H3zM7 3v5m10-5v5M3 11h18', air:'M3 10h13a3 3 0 1 0-3-3M2 14h17a2 2 0 1 1-2 2M4 18h5',
  road:'M7 4 3 20m14-16 4 16M12 5v3m0 4v2m0 4v2',drop:'M12 2C9 7 5 11 5 15a7 7 0 0 0 14 0c0-4-4-8-7-13z',
  time:'M21 13a9 9 0 1 1-18 0 9 9 0 0 1 18 0M12 8v5l4 2M9 1h6',
  flag:'M5 22V3m0 1c6-5 9 4 15-1v10c-6 5-9-4-15 1',
  trend:'m2 18 7-7 4 4 9-10M14 5h8v8', activity:'M2 12h5l4-9 4 18 3-9h4',
  play:'M7 4v16l13-8z',pause:'M7 4v16M17 4v16', reset:'M4 11a8 8 0 1 1 1 6M4 4v7h7',
  minus:'M5 12h14', plus:'M5 12h14M12 5v14', swap:'M4 8h16l-4-4m4 12H4l4 4',
  ok:'m4 12 5 5L20 6',pin:'M4 4h16l-4 4v4l3 4H5l3-4V8zM12 16v6',
  dot:'M16 12a4 4 0 1 1-8 0 4 4 0 0 1 8 0M22 12a10 10 0 1 1-20 0 10 10 0 0 1 20 0',
  expand:'M4 9V4h5m6 0h5v5M4 15v5h5m6 0h5v-5',lock:'M5 10h14v11H5zM8 10V7a4 4 0 0 1 8 0v3',
  fuel:'M4 21V4h10v17M2 21h14M4 11h10m0 2c7-3 1 8 6 6 1-.4 1-2 1-3V8l-4-4',
  tyre:'M22 12a10 10 0 1 1-20 0 10 10 0 0 1 20 0M18 12a6 6 0 1 1-12 0 6 6 0 0 1 12 0',
  mark:'M4 12a8 8 0 1 0 8-8M4 4v8h8',car:'M3 11l3-7h12l3 7v8h-3v-2H6v2H3zM3 11h18M6 14h2m8 0h2'
};
function icon(name,size=17){
  return `<svg aria-hidden="true" width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"><path d="${io[name]||''}"/></svg>`;
}
const esc=s=>String(s??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const is=Number.isFinite, clamp=(x,min,max)=>Math.min(max,Math.max(min,x));
const num=(x,d=0,u='')=>is(x)?(Math.abs(x)<.5/10**d?0:x).toFixed(d).replace('.',',')+u:'—';
const pad=x=>String(x).padStart(2,'0');
function lapTime(t){
  if(!is(t)||t<0)return '—';
  t=Math.round(t);
  return `${Math.floor(t/60000)}:${pad(Math.floor(t/1000)%60)}.${String(t%1000).padStart(3,'0')}`;
}
const seconds=t=>is(t)?(t/1000).toFixed(3):'—';
const duration=x=>!is(x)?'—':(x>=3600?Math.floor(x/3600)+':':'')+pad(Math.floor(x/60)%60)+':'+pad(Math.floor(x%60));
const signed=(x,n=3,unit='')=>is(x)?(x>0?'+':x<0?'−':'')+num(Math.abs(x),n,unit):'—';
const diff=t=>is(t)?signed(t/1000):'—';
const delta=t=>`<span class="${t<0?'good':t>0?'bad':''}">${diff(t)}</span>`;
function median(a){const ar=a.filter(is).sort((x,y)=>x-y);const n=ar.length;return n?(ar[(n-1)>>1]+ar[n>>1])/2:null}
const mad=a=>{let m=median(a);return median(a.filter(is).map(x=>Math.abs(x-m)))};
const sum=a=>a.reduce((n,x)=>n+x,0), amin=a=>a.length?Math.min(...a):null;
function group(xs,key){const m=new Map(); for(const x of xs){let k=key(x);if(!m.has(k))m.set(k,[]);m.get(k).push(x)}return m}
const clock=t=>{const d=new Date(t*1000);return pad(d.getHours())+':'+pad(d.getMinutes())};
const date=t=>new Date(t*1000).toLocaleDateString('ru-RU',{day:'numeric',month:'short'}).replace(/\.$/,'');
const fullDate=t=>new Date(t*1000).toLocaleDateString('ru-RU',{day:'numeric',month:'long',year:'numeric'}).replace(' г.','');
function iso(t){let d=new Date(t*1000);return [d.getFullYear(),pad(d.getMonth()+1),pad(d.getDate())].join('-')}
const when=s=>date(s.date)+' · '+clock(s.date), kind=s=>kinds[s.mode]||'Архив';
const course=s=>s.title+(s.layout?' · '+s.layout:'');
const clean=b=>b.status==='clean'&&is(b.ms), traceable=b=>b&&b.s.data&&is(b.idx)&&b.count>=2;
const best=laps=>laps.filter(clean).sort((a,b)=>a.ms-b.ms)[0];
const timed=b=>b.ms&&!b.flags.some(k=>['pit','gap','partial','reverse'].includes(k));
const typical=x=>median(x.filter(clean).map(b=>b.ms));
const keyOf=s=>[s.track,s.layout].join('/');
const sameTrack=(x,y)=>keyOf(x)===keyOf(y)&&Math.abs(x.length-y.length)<Math.max(5,x.length*.002);
const pair=(x,y)=>sameTrack(x,y)&&x.car===y.car;
const same=(x,y)=>pair(x,y)&&x.patch===y.patch&&x.physics===y.physics;
const lapsFor=(s)=>runs.filter(x=>pair(x,s)).flatMap(x=>x.laps);
const tag=(text,c='')=>`<span class="tag ${c}">${esc(text)}</span>`;
const lamp=(c,t)=>`<span class="lamp"><i style="background:${c}"></i>${esc(t)}</span>`;
const rowLabel=b=>'Круг '+b.num+(b.s.repeated.has(b.num)?' · фрагм. '+b.seg:'');
const status=b=>tag(states[b.status],b.status);
const choice=(k,t,yes)=>`<option value="${esc(k)}"${yes?' selected':''}>${esc(t)}</option>`;
function metric(name,value,sub='',c=''){
 return `<div class="metric"><div>${esc(name)}</div><strong class="${c}">${value}</strong><small>${sub}</small></div>`;
}
const panelHead=(title,more='')=>`<div class="panelHead"><h2>${esc(title)}</h2>${more}</div>`;
function empty(title,text='',action=''){
 return `<div class="empty"><b>${esc(title)}</b><p>${esc(text)}</p>${action}</div>`;
}
function btn(text,action,cls='',ico='',value=''){
 return `<button type="button" class="${cls}" data-do="${action}" data-value="${esc(value)}">${ico?icon(ico):''}${esc(text)}</button>`;
}
function iBtn(ico,text,action,value=''){
 return `<button type="button" class="square" aria-label="${esc(text)}" title="${esc(text)}" data-do="${action}" data-value="${esc(value)}">${icon(ico)}</button>`;
}
function notes(text){return `<p class="caption">${esc(text)}</p>`}
function chips(key,list,selected){
 return '<div class="chips">'+list.map(([x,label])=>`<button data-do="${key}" data-value="${esc(x)}" aria-pressed="${x===selected}">${esc(label)}</button>`).join('')+'</div>';
}
function conditions(a,b,strict=false){
 if(!a||!b||!same(a.s,b.s)||!a.code||a.code!==b.code||a.tyre!==b.tyre)return false;
 for(const [k,margin] of Object.entries({temp:4,air:5,wet:.04,grip:.015,wearRate:.001,fuelRate:.001,ballast:1,restrictor:.1})){
  if(!is(a[k])||!is(b[k])||Math.abs(a[k]-b[k])>margin)return false;
 }
 return !strict||is(a.fuel)&&is(b.fuel)&&Math.abs(a.fuel-b.fuel)<=Math.max(3,.1*(a.tank||80));
}
function candidate(a){
 if(!a)return;
 let xs=lapsFor(a.s).filter(b=>traceable(b)&&clean(b)&&b!==a);
 let nearby=xs.filter(b=>conditions(a,b)&&b.ref);
 return best(nearby)||best(xs.filter(b=>b.s===a.s))||best(xs);
}
function anchor(s){return s.best||s.laps.find(b=>b.ms)||s.laps[0]}
const contextRows=(s,ref=anchor(s))=>lapsFor(s).filter(b=>clean(b)&&b.ref&&conditions(ref,b));
function downloadRun(s){
 const d=s.download;
 if(!d||!/^ch-\d{1,11}-\d{1,6}$/.test(s.id))return '';
 const file=d.file;
 if(!/^CorsaHUD-[A-Za-z0-9_-]+\.zip$/.test(file)||!file.endsWith(s.id+'.zip'))return '';
 const size=d.size<1000000?Math.ceil(d.size/1000)+' КБ':num(d.size/1000000,1,' МБ');
 const count=d.cars?(d.partial?'Часть траекторий':'Траектории')+' · '+d.cars+(s.grid>d.cars?' из '+s.grid:'')+' авто':
   s.grid>1?'Без траекторий соперников':'Телеметрия пилота';
 const hint=[count,d.results?'Результаты AC':'','ZIP · '+size,'До '+date(d.expires)+' '+clock(d.expires)].filter(Boolean).join('   /   ');
 const name=file;
 return `<a class="save-run secondary" href="exports/${file}" download="${name}" title="${esc(hint)}" data-do="downloadRun" data-value="${s.id}">${icon('download',16)}Скачать заезд<small>ZIP · ${size}</small></a>`;
}
function fieldBadge(s){
 const d=s.download;
 if(!d||!(s.grid>1||d.cars>1))return '';
 const text=d.cars?(d.partial?'Часть траекторий':'Траектории')+' · '+d.cars+(s.grid>d.cars?' из '+s.grid:'')+' авто':'Без траекторий соперников';
 return tag(text,d.partial||!d.cars?'muted':'field-good');
}
function screenTitle(s,active){
 return `<div class="session-head"><div><div class="eyebrow">${tag(kind(s),'type')}<span>${fullDate(s.date)} · ${clock(s.date)}</span>${s.profile?'<i></i>'+esc(s.profile):''}${s.partial?tag('Часть данных','muted'):''}${fieldBadge(s)}</div>
 <div class="name"><h1>${esc(course(s))}</h1><span>${esc(s.model)}</span></div></div>
 <div class="context">${[[s.air,'air','Воздух','°C'],[s.temp,'road','Асфальт','°C'],[s.grip,'tyre','Сцепление','%'],[s.wet,'drop','Влажность трассы','%']].filter(([v])=>is(v)).map(([v,i,t,u])=>`<span title="${t}">${icon(i)}${num(u==='%'?v*100:v,0,u)}</span>`).join('')}
 ${downloadRun(s)}${active==='overview'?btn('Сравнить круги','compare','primary','activity'):''}</div></div>`;
}
let S, tab, ticket=0, cleanup=()=>{}, action={}, filters={}, hintTimer;
function tell(text){
 const el=$('#notice');el.hidden=false;el.textContent=text;clearTimeout(hintTimer);
 hintTimer=setTimeout(()=>el.hidden=true,3700);
}
async function details(s){
 if(!s?.data)return {tracks:[],series:[]};
 if(buffers.has(s))return buffers.get(s);
 if(!window.DecompressionStream)throw Error('Для графиков нужен браузер с поддержкой DecompressionStream. Откройте файл в актуальном Safari или Chrome.');
 const binary=atob(s.data),bytes=new Uint8Array(binary.length);
 for(let i=0;i<binary.length;i++)bytes[i]=binary.charCodeAt(i);
 const stream=new Blob([bytes]).stream().pipeThrough(new DecompressionStream('gzip'));
 const payload=await new Response(stream).json();
 buffers.set(s,payload);
 if(buffers.size>4)buffers.delete(buffers.keys().next().value);
 return payload;
}
function openSheet(title,content,wide=false){
 sheet.className=wide?'wide':'';
 sheet.innerHTML=`<div class="panelHead"><h2 id="sheetTitle">${esc(title)}</h2>${iBtn('close','Закрыть','close')}</div>${content}`;
 if(!sheet.open)sheet.showModal();
}
function route(view,session=S,params={},replace=false){
 const search=new URLSearchParams();
 for(const [k,v] of Object.entries(params))if(v!=null&&v!=='')search.set(k,v);
 const target='#'+view+'/'+(session?.id||'')+(search.size?'?'+search:'');
 if(replace){history.replaceState(null,'',target);return}
 if(location.hash===target)renderPage();else location.hash=target;
}
function compare(a,b,m,zoom){
 if(!traceable(a)){tell('У этого круга нет сохранённой траектории.');return}
 route('compare',a.s,{a:a.key,b:b===null?'none':b?.key,m,zoom});
}
function compareLink(a,b,m,zoom,label='Сравнить'){
 return !traceable(a)?'':`<button class="link" data-do="pair" data-value="${[a.key,b?.key||'',m??'',zoom??''].join('|')}">${esc(label)}${icon('jump',14)}</button>`;
}
function exportRows(name,headers,rows){
 const value=v=>{
   if(v==null)return '';
   if(typeof v==='number')return ''+v;
   let raw=String(v);
   if(/^\s*[=+@-]/.test(raw))raw="'"+raw;
   return '"'+raw.replaceAll('"','""')+'"';
 };
 const csv=[headers,...rows].map(row=>row.map(value).join(',')).join('\r\n');
 const a=document.createElement('a'),url=URL.createObjectURL(new Blob(['\ufeff',csv],{type:'text/csv;charset=utf-8'}));
 a.href=url;a.download='CorsaHUD-'+name+'.csv';document.body.append(a);a.click();a.remove();
 setTimeout(()=>URL.revokeObjectURL(url),3000);
}
function exportLaps(list){
 exportRows('laps',['run','date','track','layout','car','mode','segment','lap','status','ms','sectors_ms','compound','fuel_l','burn_l','top_kmh','cold_psi','observed_psi','surface_c','core_c','wear_end_pct','tc','abs','bias','track_c','air_c','wet','grip','setup'],
 list.map(b=>[b.s.id,new Date(b.s.date*1000).toISOString(),b.s.track,b.s.layout,b.s.car,kind(b.s),b.seg,b.num,b.status,b.ms,b.sectors.join('|'),b.code,b.fuel,b.burn,b.peak,b.cold.join('|'),b.psi.join('|'),b.surface.join('|'),b.core.join('|'),b.wear.join('|'),b.tc,b.abs,b.bias,b.temp,b.air,b.wet,b.grip,is(b.setup)?JSON.stringify(b.s.setups[b.setup]):'']));
}


function retainedList(){
 const items=db.retained||[];
 const brand=x=>runs.find(r=>r.car===x.s.car)?.model||x.s.car.replaceAll('_',' ');
 const track=x=>runs.find(r=>keyOf(r)===keyOf(x.s))?.title||x.s.track.replaceAll('_',' ');
 const surface=x=>[x.code,is(x.temp)?num(x.temp,0,' °C'):'',is(x.wet)?(x.wet>.04?'Влажно':'Сухо'):''].filter(Boolean).join(' · ');
 openSheet('Настройки и рекорды',`<div class="retained-tools">${btn('Заезды','history','secondary','book')}
 <input id="savedSearch" aria-label="Поиск по сохранённым настройкам" placeholder="Трасса или машина" type="search"></div>
 <div class="results" id="savedRows"></div>
 ${notes('Здесь остаются параметры автомобиля и лучшие траектории. Температура указана для асфальта. У отдельных старых записей известна только траектория.')}`,true);
 const input=$('#savedSearch');
 function display(){
  const term=input.value.trim().toLowerCase();
  const rows=items.map((x,i)=>{
   if(![brand(x),track(x),x.s.car,keyOf(x.s),x.code].join(' ').toLowerCase().includes(term))return '';
   const spec=Object.entries(x.settings);
   return `<details class="saved-line"><summary><div><b>${esc(track(x))}${x.s.layout?' · '+esc(x.s.layout):''}</b><small>${esc(brand(x))}</small></div>
   <div><b>${esc(surface(x)||'Условия не записаны')}</b><small>${spec.length?'Параметров · '+spec.length:'Без настроек'}</small></div>
   <div>${x.ms?`<b class="good">${lapTime(x.ms)}</b><small>Призрак · ${date(x.date)}</small>`:'<small>Настройки</small>'}</div>${icon('right',15)}</summary>
   <div class="saved-info">${spec.length?btn('Скачать настройки','downloadSaved','secondary','download',i):''}
   <span>${esc(x.s.car)} · ${esc(x.s.layout?keyOf(x.s):x.s.track)}</span></div>
   ${spec.length?`<dl>${spec.sort(([a],[b])=>a.localeCompare(b)).map(([k,v])=>`<div><dt>${esc(keyName[k]||k)}</dt><dd>${esc(v)}</dd></div>`).join('')}</dl>`:''}</details>`;
  }).join('');
  $('#savedRows').innerHTML=rows||empty('Нет совпадений','Попробуй другую трассу или машину.');
 }
 input.oninput=display;display();
}
function library(){
 const list=(name,title,values,render=x=>x)=>`<label>${title}<select name="${name}">${choice('', 'Все',!filters[name])}${[...new Set(values)].sort().map(x=>choice(x,render(x),x===filters[name])).join('')}</select></label>`;
 const dateField=(key,label)=>`<label>${label}<input type="date" name="${key}" value="${esc(filters[key])}"></label>`;
 openSheet('История заездов',`<form id="filter" class="filter" autocomplete="off">
 <label class="search">Поиск<input type="search" placeholder="Трасса или машина" name="q" value="${esc(filters.q)}"></label>
 ${list('track','Трасса и конфигурация',runs.map(keyOf),k=>course(runs.find(s=>keyOf(s)===k)))}
 ${list('car','Автомобиль',runs.map(s=>s.car),k=>runs.find(s=>s.car===k).model)}
 ${list('mode','Режим',['Практика','Гонка',...runs.map(kind)])}
 ${dateField('from','От')+dateField('until','До')}
 ${list('compound','Состав',runs.flatMap(s=>s.laps.map(b=>b.code).filter(Boolean)))}
 ${list('road','Покрытие',['Сухое','Влажное','Нет данных'])}
 <label class="check"><input type="checkbox" name="sim" ${filters.sim?'checked':''}>Условия как в выбранном заезде</label></form>
 <div class="panelHead libraryMeta"><span id="found"></span><div>${db.retained?.length?btn('Настройки и рекорды','retained','secondary','book'):''}${btn('Сбросить','resetHistory','link','reset')}${btn('CSV','csvHistory','secondary','download')}</div></div>
 <div class="results" id="records"></div>`,true);
 const form=$('#filter');
 form.onsubmit=e=>e.preventDefault();
 function filter(){
   const f=filters=Object.fromEntries(new FormData(form));
   const views=runs.filter(s=>{
    const road=is(s.wet)?s.wet>.04?'Влажное':'Сухое':'Нет данных';
    return (!f.q||[s.title,s.track,s.layout,s.model,s.car,s.profile].join(' ').toLowerCase().includes(f.q.trim().toLowerCase()))&&
     (!f.car||s.car===f.car)&&(!f.mode||f.mode===kind(s))&&(!f.track||f.track===keyOf(s))&&
     (!f.from||iso(s.date)>=f.from)&&(!f.until||iso(s.date)<=f.until)&&(!f.road||road===f.road)&&
     (!f.compound||s.laps.some(b=>b.code===f.compound))&&(!f.sim||s===S||s.laps.some(b=>conditions(anchor(S),b)));
   });
   $('#found').textContent='Показано '+views.length+' из '+runs.length;
   $('#records').innerHTML=views.map(s=>`<button data-do="session" data-value="${s.id}" class="record ${S===s?'active':''}">
    <span><b>${when(s)}</b><small>${new Date(s.date*1000).getFullYear()} · ${kind(s)}</small></span>
    <span><b>${esc(course(s))}</b><small>${esc(s.model)}</small></span>
    <span><b>${s.clean.length} / ${s.laps.length}</b><small>чистых · всего</small></span>
    <span><b>${num(s.temp,0,'°C')} · ${esc([...new Set(s.laps.map(b=>b.code).filter(Boolean))].join('/')||'—')}</b><small>${!s.data?'Сводка':s.partial?'Часть данных':duration(s.duration)}</small></span>
    <span class="time"><b>${lapTime(s.best?.ms)}</b><small>лучший</small></span>${icon('right')}</button>`).join('')||empty('Таких заездов пока нет','Измени фильтры или открой аналитику после нового заезда.');
   $('#sheet [data-do=csvHistory]').disabled=!views.length;
   $('#sheet [data-do=csvHistory]').onclick=()=>exportLaps(views.flatMap(s=>s.laps));
 }
 form.oninput=filter;form.onchange=filter;filter();
}
function guide(){
 const n=db.stats;
 openSheet('О данных',`<section class="guide">
 <h3>Локальный отчёт</h3><p>Обновлён ${fullDate(db.created)} в ${clock(db.created)}. Заездов — ${runs.length}. Сжатые графики занимают ${num(n.details/1048576,1,' МБ')}.</p>
 <p>После заезда снова открой <b>CorsaHUD Studio.app</b> или <b>00 Аналитика.command</b>. Страница содержит личную телеметрию. Чтобы начать архив заново, перемести файл CorsaHUD-Studio.html в другую папку. При следующем запуске доступны оставшиеся в игре записи.</p>
 <h3>Скачать заезд</h3><p>Открой «Заезды», выбери нужный заезд и нажми «Скачать заезд». Браузер сохранит ZIP в «Загрузки», если ты не выбрал другую папку. Внутри — сводка в JSON и таблицы телеметрии. В старых записях может не быть траекторий соперников.</p>
 <p>Подробная запись хранится 48 часов после последнего замера. При запуске CorsaHUD и Studio старые записи очищаются. Настройки и лучшие чистые круги для призрака остаются. Копии в «Загрузках» удаляешь только ты.</p>
 ${n.protected||n.exportErrors?`<p class="warn">Пропущено при очистке — ${n.protected||0}. Ошибок выгрузки — ${n.exportErrors||0}. Исходные данные оставлены на диске.</p>`:''}
 <h3>Что вошло</h3><p>Загружено заново — ${n.read}. Повторно использовано — ${n.cached}. Сохранено из прошлого отчёта — ${n.archived}. Пропущено повреждённых фрагментов — ${n.broken}, фрагментов ИИ — ${n.ai}. Только сводки из-за лимита — ${n.trimmed}. За пределами архива — ${n.dropped}.</p>
 <p>Для новых заездов включи в CorsaHUD запись телеметрии и локальную историю. Подробная запись идёт до 20 Гц. «Весь заезд» сохраняет поле до 20 Гц, а рядом с игроком частота возрастает до 60 Гц. Действует только офлайн. График состояния машины сохраняет секундные точки и смены состояний. Максимум для графиков отчёта — 40 МиБ, для сводок — 8 МиБ.</p>
 <h3>G-Meter · перегрузки</h3>
 <p>Вверх — разгон, вниз — торможение. Вправо и влево — боковое ускорение. «Всего» показывает длину вектора в G. Точка — круг A, золотое кольцо — B или выбранный призрак. Шкала общая, значения за пределами круга видны в цифрах.</p>
 <p>Яркий конец следа соответствует текущей точке на трассе. За каждым вектором видны 5 секунд его собственного круга. Даже при выборе оси времени G-Meter сравнивает одну и ту же дистанцию. Выбор призрака меняет только этот прибор.</p>
 <p>Знак ≈ означает оценку по движению машины в плоскости трассы. Она менее точна на неровностях и при скольжении. Прочерк означает отсутствие замера.</p>
 <h3>Время и сравнение</h3>
 <p>Чистое время подтверждается пересечением финиша и флагами игры. Время секторов рассчитано по первому отсчёту в новом секторе. Пунктирные линии и прочерки обозначают границы или отсутствие данных. В телеметрии дельта равна времени A минус время B на той же дистанции. Отрицательная дельта означает, что A быстрее.</p>
 <p>Личный рекорд (PR) сравнивает одну машину, конфигурацию трассы, версию физики и состав. Для сопоставимых условий допускается разница до 4 °C по асфальту, 5 °C по воздуху, 1,5 п. п. по сцеплению и 4 п. п. по влажности. Учитываются множители расхода и износа, балласт и рестриктор. При неполных условиях выводится только результат сессии.</p>
 <p>Для рекомендаций отбрасываются круги с заездом в боксы, срезками, разрывами, близким трафиком и серьёзными повреждениями. Простой контакт может включать поребрик. Прирост урона отмечается отдельно.</p>
 <h3>Управление</h3><p><kbd>H</kbd> Заезды · <kbd>1</kbd> – <kbd>6</kbd> Разделы · <kbd>Esc</kbd> Закрыть. В телеметрии — стрелки для перемещения, пробел для воспроизведения, <kbd>+</kbd> и <kbd>−</kbd> для масштаба, <kbd>0</kbd> для сброса. Можно выделить часть графика мышью.</p>
 </section>`);
}
function boot(){
 for(const s of runs){
  byId.set(s.id,s);
  s.laps.forEach((b,i)=>{b.s=s;b.key=s.id+'.'+i;byKey.set(b.key,b)});
  s.clean=s.laps.filter(clean);s.best=best(s.laps);
  s.repeated=new Set([...group(s.laps,b=>b.num)].filter(([,v])=>v.length>1).map(([k])=>k));
 }
 $('#tools').innerHTML=btn('Заезды','history','secondary','book')+iBtn('info','О данных и управлении','guide');
 $('#foot').innerHTML=`<span>${icon('lock',14)} Локально · ${runs.length} заездов · ${date(db.created)}, ${clock(db.created)}</span>${btn('Как считаем показатели','guide','link','info')}`;
 sheet.addEventListener('click',e=>{if(e.target===sheet){const r=sheet.getBoundingClientRect();if(e.clientX<r.left||e.clientX>r.right||e.clientY<r.top||e.clientY>r.bottom)sheet.close()}});
 document.addEventListener('click',e=>{
  const el=e.target.closest('[data-do]');if(!el||el.disabled)return;
  const k=el.dataset.do,v=el.dataset.value;
  if(k==='close')sheet.close();
  else if(k==='history')library();
  else if(k==='retained')retainedList();
  else if(k==='downloadSaved'){
   const selected=db.retained[Number(v)];if(!selected)return;
   const a=document.createElement('a'),url=URL.createObjectURL(new Blob([JSON.stringify(selected,null,2)],{type:'application/json'}));
   a.href=url;a.download=('CorsaHUD-'+selected.s.track+'-'+selected.s.car+'-setup.json').replace(/[^a-zA-Z0-9_.-]/g,'_');
   document.body.append(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(url),3000);
  }
  else if(k==='downloadRun'){
   const d=byId.get(v)?.download;
   if(!d||Date.now()>=d.expires*1000){e.preventDefault();tell('Срок хранения истёк. Открой Studio заново.')}
   else tell('Загрузка ZIP через браузер · '+(d.cars?'траектории '+d.cars+' авто':'без траекторий соперников'));
  }
  else if(k==='guide')guide();
  else if(k==='resetHistory'){filters={};library()}
  else if(k==='session'){sheet.close();route('overview',byId.get(v))}
  else if(k==='csv')exportLaps(S.laps);
  else if(k==='pair'){
    const [a,b,m,z]=v.split('|');sheet.close();compare(byKey.get(a),byKey.get(b),m,z);
  }else if(k==='tab'){if(sheet.open)sheet.close();route(v)}
  else if(k==='linkLap')lapSheet(byKey.get(v));
  else if(action[k])action[k](v,el,e);
  else if(k==='compare')route('compare');
 });
 document.addEventListener('keydown',e=>{
  const interact=e.target.closest('tr[data-do],.mapPin');
  if(interact&&['Enter',' '].includes(e.key)&&e.target===interact){e.preventDefault();interact.dispatchEvent(new MouseEvent('click',{bubbles:true}));return}
  if(sheet.open||e.metaKey||e.ctrlKey||e.altKey||/INPUT|SELECT|TEXTAREA/.test(e.target.tagName))return;
  if(e.key.toLowerCase()==='h')library();
  else if(/^[1-6]$/.test(e.key)&&S)route(Object.keys(tabs)[Number(e.key)-1]);
  else if(action.keyboard)action.keyboard(e);
 });
 window.addEventListener('hashchange',renderPage);
 renderPage();
}
async function renderPage(){
 cleanup();cleanup=()=>{};action={};hideTip();
 if(sheet.open)sheet.close();
 const my=++ticket;
 const [path,query]=location.hash.slice(1).split('?'),[view,sid]=path.split('/');
 tab=Object.hasOwn(tabs,view)?view:'overview';S=byId.get(sid)||S||runs[0];
 $('#nav').innerHTML=Object.entries(tabs).map(([k,v])=>`<a href="#${k}/${S?.id||''}" ${tab===k?'aria-current="page"':''}>${v}</a>`).join('');
 document.title=(S?course(S)+' · '+tabs[tab]+' — ':'')+'CorsaHUD Studio'+(db.viewerVersion?' '+db.viewerVersion:'');
 scrollTo(0,0);
 if(!S&&db.retained?.length){
   page.innerHTML=empty('Нет свежих заездов','После 48 часов настройки и рекордные круги хранятся отдельно.',btn('Настройки и рекорды','retained','secondary','book'));return;
 }
 if(!S){page.innerHTML=empty('Нет доступных записей','Включи телеметрию и локальную историю CorsaHUD, заверши офлайн-заезд и снова открой «00 Аналитика.command».',btn('О данных','guide','secondary','info'));return}
 try{
  const render={overview,compare:(...v)=>telemetry(...v),coach:(...v)=>coach(...v),race:(...v)=>race(...v),progress:(...v)=>progress(...v),setup:(...v)=>setups(...v)}[tab];
  await render(new URLSearchParams(query),my);
 }catch(e){
  console.error(e);
  if(my===ticket)page.innerHTML=empty('Раздел не удалось открыть',String(e.message),btn('К заездам','history','secondary','book'));
 }
}

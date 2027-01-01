const channelList=[
 ['delta','Дельта','с',null,3],['speed','Скорость','км/ч',2,1],['brake','Тормоз','%',4,0],
 ['gas','Газ','%',3,0],['steer','Руль','°',5,0],['gear','Передача','',6,0],
 ['rpm','Обороты','об/мин',7,0],['fuel','Топливо','л',10,2],['abs','ABS','',11,0],
 ['tc','TC','',12,0],['drs','DRS','',15,0],['charge','Заряд','%',16,1]
];
const digital=new Set([6,11,12,13,14,15]);
let selectedChannels=new Set(channelList.slice(0,6).map(x=>x[0]));
function indexTrace(raw,b,length=b.s.length){
 if(!raw?.length)return;
 const gaps=new Set(b.gaps);
 const pts=raw.map((row,i)=>{
  const p=row.slice();p.cut=gaps.has(i);return p;
 });
 if(timed(b)&&b.start<=30&&pts[0][1]>0&&pts[0][1]<600&&pts[0][0]>0){
  const p=[0,0,...pts[0].slice(2)];p.synthetic=true;pts.unshift(p);
 }
 if(timed(b)&&pts.at(-1)[0]>=b.s.length-38&&b.ms-pts.at(-1)[1]<600){
  const prev=pts.at(-1);
  if(prev[0]>=b.s.length-.001){prev[0]=b.s.length;prev[1]=b.ms}
  else if(prev[1]<b.ms){const p=[b.s.length,b.ms,...prev.slice(2)];p.synthetic=true;pts.push(p)}
 }
 const axes=[[],[]];
 for(let i=0;i<pts.length;i++){
  const p=pts[i],prev=pts[i-1];
  if(length!==b.s.length)p[0]*=length/b.s.length;
  p.cut=p.cut||prev&&(Math.abs(p[1]-prev[1])>600||Math.abs(p[0]-prev[0])>length*.055);
  for(let k=0;k<2;k++){
   const arr=axes[k],last=arr.at(-1);
   if(is(p[k])&&(!last||p[k]>last[k]))arr.push(p);
  }
 }
 function at(x,k=0){
  const arr=axes[k],i=atIndex(arr,x,k),hi=arr[i];
  if(hi&&hi[k]===x)return hi;
  if(!hi||!i||hi.cut)return null;
  const lo=arr[i-1];
  if(hi[1]-lo[1]>600||hi[1]<lo[1])return null;
  const u=(x-lo[k])/(hi[k]-lo[k]);
  return lo.map((v,j)=>digital.has(j)?v:is(v)&&is(hi[j])?v+(hi[j]-v)*u:null);
 }
 return {raw,axes,at,b};
}
function lapPicker(name,b,choices,blank=false){
 const seg=s=>`<optgroup label="${esc(when(s)+' · '+kind(s)+' · '+s.model)}">`;
 return `<label class="pick ${name}"><span>${name}</span><select aria-label="Круг ${name}" id="pick${name}">${blank?choice('none','Без сравнения',!b):''}
  ${[...group(choices,x=>x.s)].map(([s,xs])=>seg(s)+xs.map(x=>choice(x.key,`${s.car!==S.car?s.model+' · ':''}${when(s)}  /  ${rowLabel(x)}  ·  ${lapTime(x.ms)}  ·  ${states[x.status]}${x.code?'  ·  '+x.code:''}`,x===b)).join('')+'</optgroup>').join('')}</select></label>`;
}
function samplesDisplay(ch,value){
 const [id,,,idx,d]=ch;
 if(!is(value))return '—';
 if(idx===6)return value===0?'N':value<0?'R':String(value);
 if(idx===11||idx===12||idx===15)return value?'Вкл':'Выкл';
 return id==='delta'?signed(value,d):num(value,d);
}
function getDelta(x,ref){
 if(!x||!ref)return null;
 const p=ref.at(x[0],0);
 return p&&is(p[1])&&is(x[1])?(x[1]-p[1])/1000:null;
}
function scaleBox(ch,series){
 const key=ch[0],values=series.flatMap(xs=>xs.filter(is));
 let lo=0,hi=1;
 if(values.length){
  lo=values.reduce((v,x)=>Math.min(v,x),Infinity);hi=values.reduce((v,x)=>Math.max(v,x),-Infinity);
 }
 if(['gas','brake','charge'].includes(key))return [0,100];
 if(['abs','tc','drs'].includes(key))return [0,1];
 if(key==='gear')return [Math.min(1,lo),Math.max(hi,2)];
 if(key==='steer'){const m=Math.max(5,Math.ceil(Math.max(-lo,hi)/10)*10);return [-m,m]}
 if(key==='delta'){lo=Math.min(0,lo);hi=Math.max(0,hi)}
 const unit=key==='speed'?10:key==='rpm'?500:key==='delta'?.1:.1;
 if(hi===lo){lo-=unit;hi+=unit}
 return [Math.floor(lo/unit)*unit,Math.ceil(hi/unit)*unit];
}
function selectSeries(x,k,lo,hi,w){
 if(!x)return [];
 const arr=x.axes[k],first=Math.max(0,atIndex(arr,lo,k)-1),last=Math.min(arr.length,atIndex(arr,hi,k)+1);
 return arr.slice(first,last);
}
function channelRow(ch,inputs,ctx){
 const {ax,lo,hi,w}=ctx,[id,label,unit,idx]=ch;
 const h=id==='speed'?129:id==='delta'?95:id==='steer'?85:69;
 const top=9,base=h-10;
 const series=inputs.map(xs=>xs.map(p=>idx===null?getDelta(p,ctx.b):p[idx]));
 if(idx===null)series.pop();
 const [min,max]=scaleBox(ch,series),y=v=>base-(base-top)*(v-min)/(max-min);
 const x=v=>w*(v-lo)/(hi-lo);
 const precision=(max-min<=1&&id==='delta')?2:(id==='delta'||id==='fuel')?1:0;
 let marks='',curves='';
 for(const tick of ctx.ticks)marks+=line(x(tick),0,x(tick),h,'#293139',1,'2 4');
 for(const g of ctx.highlights)marks+=`<rect x="${x(g[0])}" y="0" width="${x(g[1])-x(g[0])}" height="${h}" fill="#8fb5ce09"/>`;
 for(const c of ctx.cuts)marks+=line(x(c),0,x(c),h,'#fa787887',1.3,'4 4');
 marks+=line(0,top,w,top,'#30383f',.8)+line(0,base,w,base,'#30383f',.8);
 if(min<0&&max>0)marks+=line(0,y(0),w,y(0),'#64727d',1,'5 4');
 for(let k=series.length-1;k>=0;k--){
  const pts=[];let prior=null;
  series[k].forEach((v,i)=>{
   const p=inputs[k][i];
   if(!is(v)||p.cut){pts.push(null);prior=null}
   if(!is(v))return;
   if(digital.has(idx)&&is(prior)&&v!==prior)pts.push([x(p[ax]),y(prior)]);
   pts.push([x(p[ax]),y(v)]);prior=v;
  });
  const col=idx===null?`url(#deltaFill)`:gColors[k];
  if(idx===null){
   const limit=clamp(y(0)/h,0,1);
   curves+=`<defs><linearGradient id="deltaFill" gradientUnits="userSpaceOnUse" x1="0" y1="0" x2="0" y2="${h}"><stop offset="${limit}" stop-color="#ff8e8c"/><stop offset="${limit}" stop-color="#58e9ac"/></linearGradient></defs>`;
  }
  curves+=path(pts,col,k===0?1.85:1.65,k?'opacity=".95" stroke-dasharray="5 2"':'');
 }
 const values=series.some(xs=>xs.some(is));
 const plot=values?marks+curves:marks+text(w/2,h/2+4,'Нет отсчётов на этом участке',undefined,12);
 const data=`<svg class="wave" viewBox="0 0 ${w} ${h}" width="100%" height="${h}" preserveAspectRatio="none" aria-label="${label}" role="img">${plot}</svg>`;
 return `<div class="channel" data-c="${id}" style="--high:${h}px">
  <div class="chname"><div>${label}<span>${unit}</span></div><div class="numbers"><b class="va good">—</b>${idx!==null&&ctx.b?'<b class="vb blue">—</b>':''}</div>
   <span class="ticks">${values?num(max,precision):''}<i></i>${values?num(min,precision):''}</span></div>
  <div class="curve" data-min="${min}" data-max="${max}">${data}<i class="point a"></i>${idx!==null&&ctx.b?'<i class="point b"></i>':''}</div></div>`;
}
async function telemetry(query,ticketAt){
 const s=S,choices=runs.filter(r=>gCompatible(s,r)).flatMap(r=>r.laps).filter(traceable);
 let a=byKey.get(query.get('a')),b=byKey.get(query.get('b'));
 if(!a||!traceable(a)||a.s!==s)a=best(s.laps.filter(traceable))||s.laps.find(x=>traceable(x)&&x.ms)||s.laps.find(traceable);
 if(!a){
  page.innerHTML=screenTitle(s,tab)+`<section class="panel">${empty('Осталась только сводка','У этого заезда нет отсчётов по дистанции. Для графиков выбери заезд с подробной записью.',btn('Заезды','history','secondary','book'))}</section>`;
  return;
 }
 if(query.get('b')==='none')b=null;
 else if(!choices.includes(b)||a===b){
  b=candidate(a);
  if(!choices.includes(b))b=null;
 }
 const raw=await details(s),rawB=b&&b.s!==s?await details(b.s):raw;
 if(ticketAt!==ticket)return;
 const A=indexTrace(raw.tracks[a.idx],a),B=b?indexTrace(rawB.tracks[b.idx],b,s.length):null;
 const mismatch=b&&!conditions(a,b);
 const gaps=[a,b].filter(x=>x&&(!timed(x)||!clean(x)||x.gaps.length));
 const missing=b&&(!timed(a)||!timed(b));
 const ctx={a:A,b:B,ax:query.get('axis')==='time'?1:0};
 const length=s.length;
 let cursor=query.get('m')?clamp(+query.get('m')||0,0,length):a.turns.length?(s.gates[0]?.[1]||length*.2):a.start+.3*(a.to-a.start);
 const initialScale=+query.get('zoom');
 let playing=false,rate=1,anim=0,last=0,drag=null,resize;
 const warning=[mismatch?'Условия отличаются или известны не полностью.':'',gaps.length?'Есть незачётные или неполные круги.':'',missing?'Дельта на фрагментах показана только там, где есть обе отметки времени.':'',
 [a,b].some(x=>x?.flags.includes('reverse'))?'При развороте график по дистанции берёт первый проход. Выбери ось времени для полного манёвра.':''].filter(Boolean);
 const marks=x=>x?.cutMarks?.length?x.cutMarks.map(z=>z[0]):x?.cuts||[];
 const jumpLinks=[a,b].flatMap((x,i)=>marks(x).map(m=>btn((i?'B':'A')+' · '+(x.cutMarks?.length?'Срезка':'Потеря зачёта')+' · '+num(m,0,' м'),'cutAt','link','',i+'_'+m))).join('');
 const compareHeader=`<div class="picks">${lapPicker('A',a,choices)}${iBtn('swap','Поменять круги местами','swap')}`;


 page.innerHTML=`<div class="compareHead">${compareHeader}${lapPicker('B',b,choices.filter(x=>x!==a),true)}
  <div class="diffTotal">${b&&a.ms&&b.ms?delta(a.ms-b.ms)+' с':b?'Δ —':'Один круг'}</div>${iBtn('download','Экспорт каналов A и B','exportTrace')}</div>
  ${warning.length?notes(warning.join(' ')):''}</div>
  <div class="compareGrid"><section class="panel charts">
   <div class="toolrow"><div class="inline">${chips('axis',[['m','Дистанция'],['time','Время']],ctx.ax?'time':'m')}${btn('Каналы','channels','link neutral','list')}</div>
    <div class="inline"><span id="limits" class="hint"></span>${iBtn('minus','Отдалить','zoom','1.8')+iBtn('plus','Приблизить','zoom','.54')+iBtn('reset','Весь круг','reset')}</div></div>
   ${jumpLinks?'<div class="inline cutLinks">'+jumpLinks+'</div>':''}
   <div id="scale"></div>
   <div id="signals"><div id="waves"></div><div id="gesture" role="slider" tabindex="0" aria-label="Курсор телеметрии"><div id="hair"></div><div id="selection" hidden></div></div></div>
   <div class="player">${iBtn('play','Воспроизвести','play')}<input aria-label="Положение на круге" id="trackSeek" type="range" min="0" step=".1" max="${length}"><button id="rate" data-do="rate">1×</button><b id="atM"></b></div>
  </section>
  <aside class="stack">${gPanel(s,B)}<section class="panel mini">
   <div class="panelHead"><h2 id="currentGate">${esc(course(s))}</h2>${iBtn('info','Как сравнивать','guide')}</div>
   ${circuit(s,{compact:true,bColor:gColors[1]})}
   <div class="sync"><div><small>Время A</small><b class="good" id="timeA">—</b></div><div><small>Время B</small><b class="blue" id="timeB">—</b></div><div><small>Δ по дистанции</small><b id="nowDiff">—</b></div></div>
  </section>
  <section class="panel">${panelHead('Повороты',b?'<span class="hint">A − B, с</span>':'')}
   <div class="turnlist">${s.gates.map((g,i)=>{
     const x=a.turns[i],y=turnMatch(a,b,i);
     return `<button data-do="sectorZoom" data-value="${i}"><small>${pad(i+1)}</small><span>${esc(g[3])}</span><b>${b&&x&&y?delta(x[0]-y[0]):!b&&x?seconds(x[0]):'—'}</b>${icon('right',13)}</button>`;
    }).join('')||notes('Границы поворотов неизвестны. Выдели нужную дистанцию на графике.')}</div>
   <div id="rangeInfo"></div>
  </section></aside></div>`;
 if(!b)$('[data-do=swap]').disabled=true;
 $('#pickA').onchange=e=>{let x=byKey.get(e.target.value);compare(x,b===x?a:b)};
 $('#pickB').onchange=e=>compare(a,byKey.get(e.target.value)||null,cursor);
 const gesture=$('#gesture'),seek=$('#trackSeek'),waves=$('#waves');
 const plotG=bindG(s,A,B);
 const track=bindMap($('.mini'),s,{compact:true,hover:jumpDistance,go:x=>{jumpDistance(x);if(ctx.hi-ctx.lo<ctx.end)setRange(ctx.pos,ctx.hi-ctx.lo)}});
 const atDistance=(m,k=ctx.ax)=>k?A.at(m,0)?.[1]:m;
 const describe=v=>ctx.ax?lapTime(v):num(v,0,' м');
 const coords=x=>100*(x-ctx.lo)/(ctx.hi-ctx.lo);
 function jumpDistance(x){
  const pos=atDistance(x);
  if(is(pos))scrub(pos);
 }
 function updateUrl(){
  route('compare',s,{a:a.key,b:b?.key||'none',m:Math.round(cursor),axis:ctx.ax?'time':null,
    zoom:ctx.hi-ctx.lo<ctx.end?Math.round(ctx.hi-ctx.lo):null},true);
 }
 function setRange(mid,span){
  const min=Math.min(ctx.end,ctx.ax?2000:70);
  const width=clamp(span||ctx.end,min,ctx.end);
  ctx.lo=clamp(mid-width/2,0,ctx.end-width);ctx.hi=ctx.lo+width;
  draw();scrub(clamp(ctx.pos,ctx.lo,ctx.hi));updateUrl();
 }
 function draw(){
  const {ax,lo,hi}=ctx;const w=ctx.w=Math.max(180,Math.round(gesture.clientWidth));
  const fmt=x=>ax?(x>=60000?lapTime(x).slice(0,-4):num(x/1000,x%1000===0?0:1)+' с'):num(x,0)+' м';
  const count=clamp(Math.floor(w/95),2,13);
  const dt=(hi-lo)/count,base=10**Math.floor(Math.log10(dt));
  const increment=base*([1,2,2.5,5,10].find(x=>x*base>=dt)||10);
  ctx.ticks=[];
  for(let x=Math.ceil(lo/increment)*increment;x<=hi;x+=increment)ctx.ticks.push(x);
  $('#scale').innerHTML=ctx.ticks.filter(x=>coords(x)<96).map(x=>`<span style="left:${coords(x)}%;transform:translateX(${coords(x)<5?0:-50}%)">${fmt(x)}</span>`).join('');
  $('#limits').textContent=describe(lo)+' – '+describe(hi);
  ctx.highlights=s.gates.map(([l,m,r])=>[atDistance(m),atDistance(r)]).filter(g=>g.every(is)&&g[0]<hi&&g[1]>lo);
  ctx.cuts=[...marks(a).map(v=>atDistance(v)),...marks(b).map(v=>ax?B.at(v)?.[1]:v)].filter(v=>is(v)&&v>=lo&&v<=hi);
  const current=channelList.filter(ch=>selectedChannels.has(ch[0])&&(b||ch[0]!=='delta'));
  if(!current.length)current.push(channelList[1]);
  const inputs=[selectSeries(A,ax,lo,hi,w),selectSeries(B,ax,lo,hi,w)];
  waves.innerHTML=current.map(ch=>channelRow(ch,inputs,ctx)).join('');
  ctx.nodes=current.map((ch,i)=>{
   const parent=waves.children[i],box=$('.curve',parent);
   return {ch, box, min:+box.dataset.min,max:+box.dataset.max,
    labels:[$('.va',parent),$('.vb',parent)],points:[$('.a',box),$('.b',box)]};
  });
  const p1=ax?A.at(lo,1)?.[0]:lo, p2=ax?A.at(hi,1)?.[0]:hi;
  track.highlight?.(p1,p2);
  const l=A.at(p1),r=A.at(p2);
  const d1=getDelta(l,B),d2=getDelta(r,B);
  $('#rangeInfo').innerHTML=is(d1)&&is(d2)?`<div class="rangeDiff">Выбранный участок <b>${delta((d2-d1)*1000)} с</b></div>`:'';
  gesture.setAttribute('aria-valuemin',Math.round(lo));gesture.setAttribute('aria-valuemax',Math.round(hi));
 }
 function scrub(v){
  if(!is(v))return;
  ctx.pos=v=clamp(v,0,ctx.end);
  const p=A.at(v,ctx.ax),q=B?.at(v,ctx.ax),dt=getDelta(p,B);
  if(!ctx.ax||p)cursor=p?.[0]??v;
  seek.value=v;
  const percent=coords(v);
  $('#hair').style.left=clamp(percent,0,100)+'%';
  $('#hair').hidden=percent<0||percent>100;
  gesture.setAttribute('aria-valuenow',Math.round(v));gesture.setAttribute('aria-valuetext',describe(v));
  const m=ctx.ax?p?.[0]:v;
  $('#currentGate').textContent=gateAt(s,m)?.[3]||course(s);
  $('#atM').textContent=num(m,0,' м');
  $('#timeA').textContent=lapTime(p?.[1]);$('#timeB').textContent=lapTime(q?.[1]);
  $('#nowDiff').innerHTML=is(dt)?delta(dt*1000):'—';
  for(const el of $$('.turnlist button')){
   const g=s.gates[+el.dataset.value];
   el.classList.toggle('active',g[0]<=m&&m<=g[2]);
  }
  track.move?.(p,q);
  plotG(p);
  for(const {ch,box,min,max,labels,points} of ctx.nodes||[]){
   const vals=ch[2]==='с'?[dt]:[p?.[ch[3]],q?.[ch[3]]];
   for(let i=0;i<vals.length;i++){
    if(!labels[i])continue;
    const x=vals[i];
    labels[i].textContent=samplesDisplay(ch,x);
    if(ch[0]==='delta')labels[i].className=x>0?'va bad':'va good';
    const marker=points[i];marker.hidden=!is(x)||percent<0||percent>100;
    if(!marker.hidden){
     marker.style.left=percent+'%';const u=(x-min)/(max-min);
     marker.style.top=`calc(${100*(1-u)}% + ${19*u-10}px)`;
     if(ch[0]==='delta')marker.style.background=x>0?'var(--bad)':'var(--a)';
    }
   }
  }
 }
 function stop(){
  playing=false;cancelAnimationFrame(anim);
  const button=$('[data-do=play]');
  if(button){button.innerHTML=icon('play');button.title='Воспроизвести';button.setAttribute('aria-label',button.title)}
 }
 function play(){
  if(playing){stop();return}
  const row=A.at(ctx.pos,ctx.ax)||near(A.axes[ctx.ax],ctx.pos,ctx.ax);
  if(!row||!is(row[1])){tell('На этом участке нет времени круга.');return}
  let start=row[1];
  if(ctx.pos>=ctx.hi-1||start>=A.axes[1].at(-1)?.[1]-1)start=near(A.axes[ctx.ax],ctx.lo,ctx.ax)[1];
  const button=$('[data-do=play]');button.innerHTML=icon('pause');button.title='Пауза';button.setAttribute('aria-label',button.title);
  playing=true;last=performance.now();
  function frame(now){
   if(!playing)return;
   start+=Math.min(100,now-last)*rate;last=now;
   const p=A.at(start,1);
   if(!p||p[ctx.ax]>ctx.hi){stop();return}
   scrub(p[ctx.ax]);anim=requestAnimationFrame(frame);
  }
  anim=requestAnimationFrame(frame);
 }
 function move(x){
  stop();scrub(x);
  if(ctx.pos<ctx.lo||ctx.pos>ctx.hi)setRange(ctx.pos,ctx.hi-ctx.lo);
 }
 function seekX(e){const rect=gesture.getBoundingClientRect();return ctx.lo+clamp((e.clientX-rect.left)/rect.width,0,1)*(ctx.hi-ctx.lo)}
 gesture.onpointerdown=e=>{
  if(e.button!==0)return;
  stop();drag=seekX(e);gesture.setPointerCapture(e.pointerId);scrub(drag);
 };
 gesture.onpointermove=e=>{
  if(playing)return;const x=seekX(e);
  if(drag!=null){
   const area=$('#selection');
   area.hidden=false;area.style.left=coords(Math.min(x,drag))+'%';
   area.style.width=Math.abs(coords(x)-coords(drag))+'%';
  }
  scrub(x);
 };
 gesture.onpointerup=e=>{
  const x=seekX(e);
  if(drag!=null&&Math.abs(coords(drag)-coords(x))>1.5){
   ctx.pos=(x+drag)/2;setRange(ctx.pos,Math.abs(x-drag));
  }else{scrub(x);updateUrl()}
  drag=null;$('#selection').hidden=true;
 };
 gesture.onpointercancel=()=>{drag=null;$('#selection').hidden=true};
 gesture.ondblclick=()=>setRange(ctx.pos,ctx.end);
 seek.oninput=()=>move(+seek.value);seek.onchange=updateUrl;
 function init(m,span){
  ctx.end=ctx.ax?Math.max(A.axes[1].at(-1)?.[1]||1,B?.axes[1].at(-1)?.[1]||1):length;
  seek.max=ctx.end;ctx.pos=atDistance(m)??A.axes[ctx.ax][0]?.[ctx.ax]??0;setRange(ctx.pos,span);
 }
 action.swap=()=>{if(b)compare(b,a,Math.round(cursor))};
 action.axis=(v,el)=>{stop();ctx.ax=v==='time'?1:0;for(const x of el.parentNode.children)x.setAttribute('aria-pressed',x===el);init(cursor)};
 action.zoom=v=>{stop();setRange(ctx.pos,(ctx.hi-ctx.lo)*Number(v))};
 action.reset=()=>{stop();setRange(ctx.pos,ctx.end)};
 action.play=play;
 action.rate=()=>{rate=({1:2,2:4,4:.25,.25:.5,.5:1})[rate];$('#rate').textContent=rate+'×'};
 action.cutAt=v=>{
  const [i,m]=v.split('_').map(Number);
  const pos=ctx.ax?(i?B:A).at(m)?.[1]:m;
  if(!is(pos)){tell('В этой точке нет замера.');return}
  stop();ctx.pos=pos;setRange(pos,ctx.ax?8000:490);
 };
 action.sectorZoom=v=>{
  stop();const [lo,entry,hi]=s.gates[+v];
  const l=atDistance(Math.max(0,lo-175)),r=atDistance(Math.min(length,hi+165));
  if(!is(l)||!is(r)){tell('Нет отсчётов на этом участке.');return}
  ctx.pos=atDistance((entry+hi)/2)??(l+r)/2;setRange((l+r)/2,r-l);
 };
 action.channels=()=>{
  openSheet('Каналы телеметрии',`<div class="channelSelect">${channelList.map(([id,n,u])=>`<label class="check"><input name="channels" type="checkbox" value="${id}" ${selectedChannels.has(id)?'checked':''} ${id==='delta'&&!b?'disabled':''}>${n} ${u?'· '+u:''}</label>`).join('')}</div>
   <div class="toolrow">${btn('Базовый набор','defaultChannels','link','reset')}${btn('Готово','close','primary','ok')}</div>`);
  for(const l of $$('input[name=channels]'))l.onchange=()=>{
   selectedChannels=new Set($$('input[name=channels]:checked').map(el=>el.value));
   if(![...selectedChannels].some(k=>b||k!=='delta')){l.checked=true;selectedChannels.add(l.value)}
   draw();scrub(ctx.pos);
  };
 };
 action.defaultChannels=()=>{selectedChannels=new Set(channelList.slice(0,6).map(x=>x[0]));sheet.close();draw();scrub(ctx.pos)};
 action.exportTrace=()=>{
  exportRows('telemetry',['run','segment','lap','line',...db.trace],
   [A,B].filter(Boolean).flatMap((d,i)=>d.raw.map(p=>[d.b.s.id,d.b.seg,d.b.num,i?'B':'A',...db.trace.map((_,j)=>p[j]??null)])));
 };
 action.keyboard=e=>{
  if(e.code==='Space'&&e.target.tagName!=='BUTTON'){e.preventDefault();play()}
  else if(e.key==='+'||e.key==='=')action.zoom(.55);
  else if(e.key==='-')action.zoom(1.8);
  else if(e.key==='0')action.reset();
  else if(e.key==='ArrowLeft'||e.key==='ArrowRight'){
   e.preventDefault();move(ctx.pos+(e.key==='ArrowRight'?1:-1)*(ctx.ax?100:5)*(e.shiftKey?10:1));
  }
 };
 cleanup=()=>{stop();resize?.disconnect()};
 init(cursor,initialScale);
 resize=new ResizeObserver(()=>{if(Math.abs(gesture.clientWidth-ctx.w)>2&&gesture.clientWidth>=180){draw();scrub(ctx.pos)}});
 resize.observe(gesture);
}

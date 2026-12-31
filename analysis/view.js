(() => {
  'use strict';
  const el=id=>document.getElementById(id);
  const hide=(id,v)=>{el(id).hidden=!!v;};
  const set=(id,s)=>{el(id).textContent=s;};
  const pressed=(id,v)=>el(id).setAttribute('aria-pressed',String(!!v));
  const finite=Number.isFinite;
  const clamp=(x,a,b)=>Math.min(b,Math.max(a,x));
  const f=(x,n=0)=>finite(x)?x.toFixed(n).replace('.',','):'—';
  const signed=(x,n=3)=>finite(x)?(x>0?'+':'')+f(x,n):'—';
  const tone=x=>x<0?'pos':x>0?'neg':'';
  const value=(v,n=1,unit='')=>finite(v)?f(v,n)+unit:'—';
  function time(ms){
    if(!finite(ms))return '—';
    const t=Math.round(ms);
    return Math.floor(t/60000)+':'+String(Math.floor(t/1000)%60).padStart(2,'0')+'.'+String(t%1000).padStart(3,'0');
  }
  const date=t=>new Date(t).toLocaleString('ru-RU',{day:'2-digit',month:'2-digit',year:'2-digit',hour:'2-digit',minute:'2-digit'});
  const carTitle=x=>x.replace(/_/g,' ').replace(/^ks /,'').toUpperCase();
  const trackTitle=g=>[g.track,g.layout].filter(Boolean).map(x=>x.replace(/^ks_/,'').replace(/_/g,' ').replace(/\b[a-z]/g,a=>a.toUpperCase())).join(' · ');
  const node=(type,cls,s)=>{const n=document.createElement(type);if(cls)n.className=cls;if(s!==undefined)n.textContent=s;return n;};
  const option=(e,id,name)=>e.add(new Option(name,id));
  const rowsOf=g=>[g.car,g.track,g.layout,g.length.toFixed(1),g.start.toFixed(5)].join('\t');
  let db=null, groups=[], data=[], errors=[], selectedA=null,selectedB=null, raw=false, requested=0;
  let from=0,to=1000, cursor=415, zoom=false, section=-1, bands=[], bounds=null, cuts=[];
  function announce(s,ok=false){
    set('load',s);el('load').className=ok?'ok':'';hide('load',!s);
  }
  function notice(s){set('notice',s);hide('notice',!s);}
  function optionList(id,items,name,preferred) {
    const target=el(id);
    target.replaceChildren();
    items.forEach(x=>option(target,x.id,name(x)));
    if(items.some(x=>x.id===preferred))target.value=preferred;
    if(!items.length)option(target,'','Нет данных');
    target.disabled=items.length<2;
  }
  async function ingest(records){
    const ticket=++requested;
    const items=Array.from(records).filter(f=>/\.tsv$/i.test(f.name)&&!f.name.startsWith('._'));
    if(!items.length)return announce('Выберите папку telemetry или блоки .tsv из неё.');
    const bytes=items.reduce((a,x)=>a+x.size,0);
    if(bytes>96*1024*1024 || items.length>14000)return announce('Слишком много файлов для одного просмотра. Выберите отдельный заезд или несколько папок общим размером до 96 МиБ.');
    announce('Читаю файлы на устройстве…',true);
    const blocks=[], issues=[];
    let rowTotal=0;
    for(let i=0;i<items.length;i+=32){
      const current=items.slice(i,i+32);
      const parsed=await Promise.all(current.map(async file=>{
        try{
          if(file.size>262144)throw Error('слишком большой блок');
          return CHUD.chunk(await file.text());
        }catch(e){issues.push(file.name.slice(0,100)+' · '+e.message);return null;}
      }));
      if(ticket!==requested)return;
      for(const block of parsed)if(block){blocks.push(block);rowTotal+=block.rows.length;}
      if(rowTotal>480000)return announce('Выберите менее 480 000 отсчётов за один раз. Удобнее открыть отдельную папку заезда.');
      if(i%384===0){
        announce('Читаю файлы  '+Math.min(i+32,items.length)+' / '+items.length,true);
        await new Promise(done=>setTimeout(done,0));
      }
    }
    if(!blocks.length)return announce('Не найдено целых блоков CorsaHUD. '+(issues[0]||'Проверьте выбранную папку.'));
    db=CHUD.analyse(blocks);
    errors=[...issues,...db.errors];
    groups=[];
    const registered=new Set();
    for (const s of db.sessions){
      const key=rowsOf(s);
      if(!registered.has(key)){registered.add(key);groups.push({id:key,g:s});}
    }
    el('debug').checked=false;
    const preferred=db.laps.find(x=>x.clean);
    const current=preferred?rowsOf(preferred.session):groups[0].id;
    optionList('group',groups,x=>carTitle(x.g.car)+'  /  '+trackTitle(x.g),current);
    hide('blank',true);hide('work',false);announce('');
    showAudit();
    changeGroup();
  }
  function showAudit(){
    const laps=db.laps.filter(x=>x.clean).length;
    const text='Сессий '+db.sessions.length+'   ·   Отсчётов '+db.total.toLocaleString('ru-RU')+
      '   ·   Чистых кругов '+laps+'   ·   Диагностических '+(db.laps.length-laps)+'   ·   Замечаний '+errors.length;
    set('auditHead',text);
    const out=el('auditText');out.replaceChildren();
    out.append(node('p','', 'В личное сравнение входят круги между двумя зафиксированными пересечениями линии. Учитываются отметки игры, пропуски, выезд в боксы и режим управления. Обрыв записи и разрыв более 250 мс разделяют фрагменты. Для неполных кругов используйте просмотр по времени.'));
    for (const issue of errors.slice(0,25))out.append(node('p','issue',issue));
    if(errors.length>25)out.append(node('p','issue','Ещё '+(errors.length-25)+' замечаний.'));
    for (const s of db.sessions.slice(0,200)){
      out.append(node('p','',date(s.date)+' · '+s.key+' · '+s.profile+' · '+s.car+' / '+s.track+(s.layout?' / '+s.layout:'')+' · '+(s.driver==='AI'?'ИИ':'Пилот')+' · отсчётов '+s.points+' · зачтено '+s.laps));
    }
  }
  const inGroup=x=>rowsOf(x.session)===el('group').value;
  const allowDiag=()=>el('debug').checked;
  const eligible=()=>db.laps.filter(x=>inGroup(x)&&(x.clean||allowDiag())).sort((a,b)=>(Number(!a.clean)-Number(!b.clean))||a.time-b.time);
  const fragments=()=>db.fragments.filter(x=>inGroup(x)&&(allowDiag()||x.session.driver==='DRIVER')&&x.rows.length>=2&&x.duration>0).sort((a,b)=>b.duration-a.duration);
  function changeGroup(){
    const g=groups.find(x=>x.id===el('group').value).g;
    set('vehicle',g.profile+'   /   '+carTitle(g.car));
    set('circuit',trackTitle(g)+(g.length?'  ·  '+f(g.length)+' м':''));
    selectedA=null;selectedB=null;
    raw=!eligible().length && !db.laps.some(inGroup);
    refresh();
  }
  const nameLap=x=>'К'+x.n+'  ·  '+time(x.time)+'  ·  '+date(x.session.date)+(x.clean?'':'  ·  '+(x.session.driver==='AI'?'ИИ':'!'));
  function refresh(){
    hide('fieldPart',!raw);for(const k of ['fieldA','fieldB','swap'])hide(k,raw);
    pressed('byDist',!raw);pressed('byTime',raw);
    el('group').parentElement.parentElement.classList.toggle('raw',raw);
    if(raw) {
      const list=fragments();
      optionList('fragment',list,x=>date(x.session.date)+'  ·  '+time(x.duration)+'  ·  '+(x.session.driver==='AI'?'ИИ':'Пилот')+'  ·  №'+x.id.split('.').at(-1),selectedA?.id);
      selectedA=list.find(x=>x.id===el('fragment').value)||null;
      selectedB=null;
    } else {
      const list=eligible();
      optionList('a',list,nameLap,selectedA?.id);
      selectedA=list.find(x=>x.id===el('a').value)||null;
      const matches=list.filter(x=>CHUD.compatible(selectedA,x));
      optionList('b',matches,nameLap,selectedB?.id);
      selectedB=matches.find(x=>x.id===el('b').value)||null;
      el('swap').disabled=!selectedB;
    }
    display();
  }
  function emptyMessage(){
    if(!allowDiag() && db.laps.some(inGroup))return 'Есть только диагностические круги. Включите показ ИИ и незачётных кругов для отдельного просмотра.';
    if(!allowDiag() && db.fragments.some(x=>inGroup(x)&&x.session.driver==='AI'))return 'Найдены записи ИИ. Чтобы открыть их, включите показ диагностических данных.';
    if(raw)return 'Не найдено непрерывного фрагмента с двумя отсчётами.';
    return 'Пока нет полного круга с двумя пересечениями линии. Проверьте всю папку заезда или откройте просмотр по времени.';
  }
  function display(){
    data=[];hide('plots',!selectedA);hide('export',!selectedA);
    if(!selectedA){notice(emptyMessage());return;}
    const a=selectedA,b=selectedB;
    data=CHUD.join(a,b,raw);
    if(data.length<2){notice('В записи недостаточно точек.');hide('plots',true);hide('export',true);return;}
    const issues=[];
    if(raw){
      if(a.session.driver==='AI')issues.push('Диагностическая запись ИИ.');
      issues.push('Показан один непрерывный фрагмент. Время отсчитывается от его начала.');
      if(!a.session.length)issues.push('Дистанция на этой площадке не определена.');
    }else{
      if(!a.clean || (b&&!b.clean)){
        issues.push('Диагностика. '+[!a.clean?'A — '+a.reasons.join(', '):'',b&&!b.clean?'B — '+b.reasons.join(', '):''].filter(Boolean).join('. ')+'.');
      }
      if(b && a.tyre!==null && b.tyre!==null && a.tyre!==b.tyre)issues.push('Разные индексы состава шин.');
      if(!b)issues.push('Доступен один полный круг. Добавьте второй в том же автомобиле и конфигурации трассы.');
    }
    notice(issues.join(' '));
    const summary=el('summary');
    summary.replaceChildren();
    const vals=(q,k)=>q.rows.map(x=>x[k]).filter(finite);
    const maxSpeed=vals(a,'speed').reduce((m,s)=>Math.max(s,m),-Infinity);
    stat(summary,raw?'Длительность':'A  /  Эталон',time(raw?a.duration:a.time),'labelA');
    if(b){
      stat(summary,'B  /  Сравнение',time(b.time),'labelB');
      stat(summary,'На финише  ·  B − A',signed((b.time-a.time)/1000)+' с',tone(b.time-a.time));
      stat(summary,'Макс. скорость  ·  A / B',f(maxSpeed)+' / '+f(vals(b,'speed').reduce((m,s)=>Math.max(s,m),-Infinity))+' км/ч');
    }else{
      stat(summary,'Макс. скорость',value(maxSpeed,0,' км/ч'));
      stat(summary,'Отсчёты',a.rows.length.toLocaleString('ru-RU'));
      stat(summary,'Профиль',a.session.profile);
    }
    set('method',raw?'Шкала времени в секундах. Разрывы разделены.':'Дистанция по сплайну. Отсечки секторов приближённые.'+(b?' Отрицательная Δ означает выигрыш B.':''));
    cuts=raw?[]:a.cuts.filter(x=>x>0.002&&x<0.998).map(x=>Math.round(x*1000));
    if(cuts.length>12)cuts=[];
    scale(-1);
  }
  function stat(parent,k,v,c){
    const item=node('div','stat');
    item.append(node('small','',k),node('b',c,v));
    parent.append(item);
  }
  function scale(selected=-1){
    if(!data.length)return;
    section=selected;
    const stops=[0,...cuts,1000];
    zoom=selected===-2;
    if(zoom){
      from=clamp(cursor-125,0,750);to=from+250;
    }else{
      from=selected<0?0:stops[selected];to=selected<0?1000:stops[selected+1];
      if(cursor<from || cursor>to)cursor=Math.round((from+to)/2);
    }
    const box=el('sectors');box.replaceChildren();
    const tags=[raw?'Вся запись':'Весь круг'];
    if(cuts.length)for(let j=0;j<=cuts.length;j++)tags.push('S'+(j+1));
    tags.forEach((name,i)=>{
      const btn=node('button','',name);btn.setAttribute('aria-pressed',String(i-1===section));
      btn.onclick=()=>scale(i-1);box.append(btn);
    });
    pressed('zoom',zoom);set('zoom',zoom?'Убрать зум':'Участок ×4');
    buildGraph();
  }
  const rgb={a:'#c5f77b',b:'#79c5ff',axis:'#909ba3',zero:'#59616a',rule:'#2b3035',ink:'#f2f4f5',red:'#ff927b'};
  const modes=[
    {key:'delta',title:'Дельта, с',type:'delta',min:0.08},
    {key:'speed',title:'Скорость, км/ч',min:5},
    {key:'gas',title:'Газ, %',range:[0,1],factor:100},
    {key:'brake',title:'Тормоз, %',range:[0,1],factor:100},
    {key:'steer',title:'Руль, °',min:5,center:true},
    {key:'gear',title:'Передача',min:1,step:true}
  ];
  const get=(r,d,c)=>d.key==='delta'?r.delta:r[c]?.[d.key];
  function prepare(canvas,w,h){
    const k=Math.min(3,Math.max(1,window.devicePixelRatio||1));
    canvas.width=Math.round(w*k);canvas.height=Math.round(h*k);
    canvas.style.width=w+'px';canvas.style.height=h+'px';
    const g=canvas.getContext('2d');g.setTransform(k,0,0,k,0,0);return g;
  }
  function edge(ctx,x,y,x2,y2,color,width=1){
    ctx.strokeStyle=color;ctx.lineWidth=width;ctx.beginPath();ctx.moveTo(x,y);ctx.lineTo(x2,y2);ctx.stroke();
  }
  function desc(d,num){
    if(!finite(num))return '—';
    if(d.key==='gear')return num<0?'R':num===0?'N':f(num);
    if(d.type==='delta')return signed(num);
    return f(num*(d.factor||1),d.key==='speed'?1:0);
  }
  function buildGraph(){
    if(!data.length || el('plots').hidden)return;
    const w=Math.floor(el('chart').getBoundingClientRect().width);
    if(w<150)return;
    const slim=w<745, left=slim?92:175, right=w-(slim?13:26);
    const region=data.slice(from,to+1);
    const series=selectedB?['a','b']:['a'];
    bands=[];
    for (const def of modes){
      let min=Infinity,max=-Infinity;
      for(const r of region)for(const k of series){
        const val=get(r,def,k);
        if(!finite(val))continue;
        min=Math.min(min,val);max=Math.max(max,val);
      }
      if(min===Infinity)continue;
      if(def.range)[min,max]=def.range;
      else if(def.center || def.key==='delta'){
        const a=Math.max(def.min,Math.abs(min),Math.abs(max))*1.08;min=-a;max=a;
      }else{
        const delta=Math.max(def.min,max-min)*0.065;
        min-=delta;max+=delta;
      }
      bands.push({...def,min,max});
    }
    const step=slim?94:Math.max(73,Math.min(105,Math.floor((window.innerHeight-395)/Math.max(1,bands.length))));
    const h=step*bands.length+37;
    el('chart').style.height=h+'px';
    const ctx=prepare(el('graph'),w,h);
    const over=prepare(el('line'),w,h);
    const xAt=i=>left+(i-from)*(right-left)/(to-from);
    const base=h-30;
    bounds={w,h,left,right,over,xAt,base};
    ctx.font='11px Menlo,monospace';ctx.fillStyle=rgb.axis;ctx.textBaseline='middle';
    const ticks=Math.max(2,Math.min(10,Math.floor((right-left)/90)));
    for(let k=0;k<=ticks;k++){
      const frac=k/ticks;
      const x=left+frac*(right-left);
      edge(ctx,x,2,x,base,rgb.rule);
      ctx.textAlign=k===ticks?'right':k?'center':'left';
      const col=data[from].pos+frac*(data[to].pos-data[from].pos);
      ctx.fillText(f(col,raw?1:0)+(k===ticks?(raw?' с':' м'):''),x,base+14);
    }
    for (const cut of cuts)if(cut>from&&cut<to){
      ctx.setLineDash([3,4]);edge(ctx,xAt(cut),2,xAt(cut),base,'#888e99');ctx.setLineDash([]);
    }
    const legend=el('legend');legend.replaceChildren();
    bands.forEach((d,j)=>{
      const start=j*step;
      d.y=v=>start+12+(step-24)*(d.max-v)/(d.max-d.min);
      if(j)edge(ctx,0,start,w,start,rgb.rule);
      if(d.min<0&&d.max>0)edge(ctx,left,d.y(0),right,d.y(0),rgb.zero);
      const lane=node('div','lane');lane.style.top=(start+step/2)+'px';
      lane.append(node('span','',d.title));const values=node('div','values');lane.append(values);
      const traces=d.key==='delta'?['a']:series;
      d.labels=[];
      for(const key of traces){
        const label=node('span',key==='a'?'labelA':'labelB');
        d.labels.push({key,label});values.append(label);
        ctx.beginPath();let active=false,prev=0;
        for(let i=from;i<=to;i++){
          const v=get(data[i],d,key);
          if(!finite(v)){active=false;continue;}
          const x=xAt(i),y=d.y(v);
          if(active){
            if(d.step)ctx.lineTo(x,prev);
            ctx.lineTo(x,y);
          }else ctx.moveTo(x,y);
          prev=y;active=true;
        }
        if(d.key==='delta'){
          const g=ctx.createLinearGradient(0,d.y(0)-0.5,0,d.y(0)+0.5);
          g.addColorStop(0,rgb.red);g.addColorStop(1,rgb.a);ctx.strokeStyle=g;
        }else ctx.strokeStyle=rgb[key];
        ctx.lineWidth=key==='a'?2:1.7;
        ctx.lineJoin='round';
        if(key==='b')ctx.setLineDash([6,2]);
        ctx.stroke();ctx.setLineDash([]);
      }
      legend.append(lane);
    });
    scrub(cursor);
  }
  function scrub(i){
    if(!data.length||!bounds)return;
    cursor=clamp(Math.round(i),from,to);const row=data[cursor];
    const {w,h,over:g,xAt,base}=bounds,x=xAt(cursor);
    const text=f(row.pos,1)+(raw?' с':' м');
    set('distance',text);el('chart').setAttribute('aria-valuenow',cursor);el('chart').setAttribute('aria-valuetext',text);
    g.clearRect(0,0,w,h);edge(g,x,0,x,base,rgb.ink,1);
    for (const d of bands)for(const {key,label} of d.labels){
      const v=get(row,d,key);
      label.textContent=desc(d,v);
      if(d.key==='delta')label.className=tone(v);
      if(!finite(v))continue;
      g.beginPath();g.arc(x,d.y(v),3.6,0,Math.PI*2);
      g.fillStyle=d.key==='delta'?(v>0?rgb.red:rgb.a):rgb[key];
      g.fill();g.lineWidth=1.5;g.strokeStyle='#15181b';g.stroke();
    }
    const meta=el('detail');meta.replaceChildren();
    const series=selectedB?['a','b']:['a'];
    for (const [field,title,converter] of [
      ['lapMs',raw?'Время':'Время круга',time],['rpm','Обороты',x=>f(x)],
      ['fuel','Топливо, л',x=>f(x,2)],['bias','Баланс, %',x=>f(x,1)],['charge','Заряд, %',x=>f(x*100)],
      ['drs','DRS',x=>x?'ON':'OFF'],['slip','Скольжение, °',x=>signed(x,1)],['handbrake','Ручник, %',x=>f(x*100)]
    ]){
      if(!series.some(key=>finite(row[key][field])))continue;
      const item=node('div','stat');item.append(node('small','',title));
      for(const key of series){
        const n=row[key][field];
        if(key==='b') item.append(node('span','','  /  '));
        item.append(node('b',key==='a'?'labelA':'labelB',finite(n)?converter(n):'—'));
      }
      meta.append(item);
    }
  }
  el('chart').onpointermove=el('chart').onpointerdown=e=>{
    if(!bounds)return;
    const box=el('chart').getBoundingClientRect();
    const u=(e.clientX-box.left-bounds.left)/(bounds.right-bounds.left);
    if(u>=-0.04) scrub(from+u*(to-from));
  };
  el('chart').onkeydown=e=>{
    if(!data.length)return;
    const step=e.shiftKey?25:1;
    switch(e.key){
      case 'ArrowRight':scrub(cursor+step);break;
      case 'ArrowLeft':scrub(cursor-step);break;
      case 'Home':scrub(from);break;
      case 'End':scrub(to);break;
      default:return;
    }
    e.preventDefault();
  };
  const changes={
    group:changeGroup,
    debug:()=>{selectedA=selectedB=null;refresh();},
    a:()=>{selectedA=eligible().find(x=>x.id===el('a').value);refresh();},
    b:()=>{selectedB=eligible().find(x=>x.id===el('b').value);display();},
    fragment:()=>{selectedA=fragments().find(x=>x.id===el('fragment').value);display();}
  };
  Object.entries(changes).forEach(([k,fn])=>{el(k).onchange=fn;});
  el('swap').onclick=()=>{if(selectedB){[selectedA,selectedB]=[selectedB,selectedA];refresh();}};
  el('byTime').onclick=()=>{raw=true;refresh();};
  el('byDist').onclick=()=>{raw=false;refresh();};
  el('zoom').onclick=()=>scale(zoom?-1:-2);
  const open=records=>ingest(records).catch(e=>announce('Не удалось загрузить данные. '+e.message));
  el('openDir').onclick=el('pick').onclick=()=>el('directory').click();
  el('openFiles').onclick=()=>el('files').click();
  for (const k of ['directory','files']){
    el(k).onchange=()=>{const all=Array.from(el(k).files);el(k).value='';if(all.length)open(all);};
  }
  el('export').onclick=()=>{
    if(!data.length)return;
    const blob=new Blob([CHUD.csv(data,raw)],{type:'text/csv;charset=utf-8'});
    const link=document.createElement('a');
    link.href=URL.createObjectURL(blob);
    link.download='CorsaHUD-'+selectedA.id+(selectedB?'__'+selectedB.id:'')+(raw?'-time':'-distance')+'.csv';
    link.click();
    setTimeout(()=>URL.revokeObjectURL(link.href),4000);
  };
  let resize;
  window.onresize=()=>{clearTimeout(resize);resize=setTimeout(buildGraph,90);};
  window.ondragover=e=>{e.preventDefault();hide('drag',false);};
  window.ondragleave=e=>{if(!e.relatedTarget)hide('drag',true);};
  async function walk(entry,list,depth){
    if(!entry||depth>4||list.length>14000)return;
    if(entry.isFile){
      if(/\.tsv$/i.test(entry.name))list.push(await new Promise((ok,no)=>entry.file(ok,no)));
    }else if(entry.isDirectory){
      const reader=entry.createReader();
      while(true){
        const entries=await new Promise((ok,no)=>reader.readEntries(ok,no));
        if(!entries.length)break;
        for(const child of entries)await walk(child,list,depth+1);
      }
    }
  }
  window.ondrop=async e=>{
    e.preventDefault();hide('drag',true);
    const files=Array.from(e.dataTransfer.files);
    const entries=Array.from(e.dataTransfer.items||[]).map(x=>x.webkitGetAsEntry?.());
    if(entries.some(x=>x?.isDirectory)){
      const list=[];
      try{
        for(const item of entries)await walk(item,list,0);
        open(list);
      }catch{announce('Браузер не прочитал папку. Нажмите «Выбрать папку».');}
    }else open(files);
  };
  try{
    const bundled=JSON.parse(el('local').textContent);
    if(bundled.length){
      const decoder=new TextDecoder();
      open(bundled.map(([name,base64])=>({name,size:base64.length*0.75,
        text:async()=>decoder.decode(Uint8Array.from(atob(base64),s=>s.charCodeAt(0)))})));
    }
  }catch{announce('Откройте папку telemetry с исходными записями.');}
})();

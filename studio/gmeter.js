// G pairs use the same sign convention throughout: +right, +forward.
// A curve is sampled on its own clock; its endpoint alone is selected by
// track progress. No animation state is accumulated while scrubbing.
const gColors=[colors[0],colors[2]],gWindow=5000;
function gCompatible(a,b){
 return sameTrack(a,b)&&(!is(a.offset)||!is(b.offset)||Math.abs(a.offset-b.offset)<.0002);
}
function gFit(rows,i){
 // Fit x,z to 1,t,t² with the original, irregular timestamps. Old files
 // have no chassis attitude, so these estimates are tangent to the path.
 const t=rows[i][1];
 // At 5 Hz a three-point second difference amplifies centimetre and
 // timestamp rounding. Take two neighbours on each side where possible.
 const radius=(t-rows[i-1]?.[1]>145||rows[i+1]?.[1]-t>145)?420:310;
 let lo=i,hi=i;
 while(lo>0&&!rows[lo].cut&&rows[lo][1]-rows[lo-1][1]<=250&&t-rows[lo-1][1]<=radius)lo--;
 while(hi+1<rows.length&&!rows[hi+1].cut&&rows[hi+1][1]-rows[hi][1]<=250&&rows[hi+1][1]-t<=radius)hi++;
 const n=hi-lo+1;
 if(n<3||rows[hi][1]-rows[lo][1]<280)return;
 let s1=0,s2=0,s3=0,s4=0,x=0,x1=0,x2=0,z=0,z1=0,z2=0;
 let count=0,total=0,ts=0,t2=0,tv=0;
 for(let j=lo;j<=hi;j++){
  const p=rows[j],u=(p[1]-t)/1000,v=u*u;
  if(!is(p[8])||!is(p[9]))return;
  s1+=u;s2+=v;s3+=u*v;s4+=v*v;
  x+=p[8];x1+=p[8]*u;x2+=p[8]*v;
  z+=p[9];z1+=p[9]*u;z2+=p[9]*v;
  if(is(p[2])&&Math.abs(u)<=.215){
   count++;total+=p[2];ts+=u;t2+=v;tv+=p[2]*u;
  }
 }
 const a=s2-s1*s1/n,b=s3-s1*s2/n,c=s4-s2*s2/n,det=a*c-b*b;
 if(det<1e-9)return;
 x1-=s1*x/n;x2-=s2*x/n;z1-=s1*z/n;z2-=s2*z/n;
 const vx=(c*x1-b*x2)/det,vz=(c*z1-b*z2)/det;
 const ax=2*(a*x2-b*x1)/det,az=2*(a*z2-b*z1)/det;
 const v=Math.hypot(vx,vz);
 if(v<2||v>185||Math.hypot(ax,az)>100)return;
 // Along the tangent the recorded speed needs only one derivative.
 const lon=count>=3&&count*t2-ts*ts>1e-6?(count*tv-ts*total)/(3.6*(count*t2-ts*ts)):(vx*ax+vz*az)/v;
 if(Math.abs(lon)>100)return;
 return [(vx*az-vz*ax)/(9.80665*v),lon/9.80665];
}
function gSeries(input){
 const rows=input.axes[1].filter(p=>!p.synthetic);
 const estimate=!rows.some(p=>is(p[17])&&is(p[18]));
 const frames=rows.map((p,i)=>{
  const pair=estimate?gFit(rows,i):[p[17],p[18]];
  return [p[1],pair?.[0],pair?.[1],!!p.cut];
 });
 return {frames,estimate,available:frames.some(p=>is(p[1])&&is(p[2]))};
}
function gGhost(record){
 const {pairs,times,estimate}=record.gRef,frames=[];
 for(let j=1;j+2<pairs.length;j+=3){
  const k=(pairs.charCodeAt(j)-35)*8100+(pairs.charCodeAt(j+1)-35)*90+pairs.charCodeAt(j+2)-35;
  const t=frames.length*50;
  frames.push(k<0||k>=801*801?[t,null,null]:[t,(Math.floor(k/801)-400)/50,(k%801-400)/50]);
 }
 function clock(progress){
  if(!is(progress)||progress<0||progress>1||!times.length)return;
  const p=progress*times.length,i=Math.min(times.length-1,Math.floor(p));
  const left=i===0?0:times[i-1];
  return left+(times[i]-left)*(p-i);
 }
 return {frames,estimate,clock,available:frames.some(p=>is(p[1]))};
}
function gSlice(series,t){
 const rows=series?.frames;
 if(!is(t)||!rows?.length)return [];
 const n=atIndex(rows,t,0),a=rows[n-1],b=rows[n];
 let head;
 if(b&&t===b[0])head=b;
 else if(a&&b&&!b[3]&&b[0]-a[0]<=250&&[a[1],a[2],b[1],b[2]].every(is)){
  const w=(t-a[0])/(b[0]-a[0]);
  head=[t,a[1]+w*(b[1]-a[1]),a[2]+w*(b[2]-a[2])];
 }
 if(!head||!is(head[1])||!is(head[2]))return [];
 const pts=[head];
 for(let j=n-1;j>=0;j--){
  const last=pts.at(-1),q=rows[j];
  if(last[3]||last[0]-q[0]>250||!is(q[1])||!is(q[2])||t-q[0]>=gWindow)break;
  pts.push(q);
 }
 return pts;
}
// The channel charts can use elapsed time. The diagram always compares
// the first pass through this position, even if the reference is faster.
function gAligned(point,length,B,ghost){
 const d=point?.[0];
 if(is(d)&&length>0)return ghost?ghost.clock(d/length):B?.at(d,0)?.[1];
}
function gRecords(s){
 return (db.retained||[]).filter(x=>x.gRef&&x.ms&&gCompatible(s,{...x.s,offset:x.gRef.offset}))
  .sort((a,b)=>Number(b.s.car===s.car)-Number(a.s.car===s.car)||a.ms-b.ms);
}
function gPanel(s,B){
 const records=gRecords(s);
 const refName=x=>(runs.find(r=>r.car===x.s.car)?.model||x.s.car.replaceAll('_',' '))+' · '+lapTime(x.ms)+' · '+[x.code,date(x.date)].filter(Boolean).join(' · ');
 const menu=records.length?`<select id="gRef" aria-label="С чем сравнить перегрузки">
  ${choice('laps',B?'Круг B':'Только A',true)}
  <optgroup label="Призраки на этой трассе">${records.map((x,i)=>choice(i,refName(x),false)).join('')}</optgroup>
 </select>`:'';
 const circles=[26,52,78].map((r,i)=>`<circle cx="150" cy="104" r="${r}" fill="none" stroke="${i===2?'#5b6974':'#39454e'}" />`).join('');
 const ticks=Array.from({length:24},(_,i)=>{
  const a=i*Math.PI/12,x=Math.cos(a),y=Math.sin(a);
  return line(150+x*78,104+y*78,150+x*82,104+y*82,'#60707c');
 }).join('');
 const axis=line(65,104,235,104,'#53616d',1,'3 3')+line(150,19,150,189,'#53616d',1,'3 3');
 const letters=text(150,12,'Разгон',undefined,12)+text(150,205,'Торможение',undefined,12)+text(33,108,'Влево',undefined,12)+text(267,108,'Вправо',undefined,12);
 const bands=i=>`<g id="gTail${i}" fill="none" stroke="${gColors[i]}" stroke-linecap="round" stroke-linejoin="round">${
  Array.from({length:25},(_,j)=>`<path stroke-opacity="${(j+.5)/25}" stroke-width="${(i?2.6:1.25)+j*.055}"/>`).join('')
 }</g>`;
 const head=i=>`<g id="gHead${i}" visibility="hidden"><line x1="150" y1="104" stroke="${gColors[i]}" stroke-width="${i?3.4:2}" ${i?'stroke-dasharray="5 3"':''}/>
  <g class="gTip">${i?dot(0,0,7.3,'transparent',gColors[i],2.7):dot(0,0,4.8,gColors[i],'#101418',1.6)}</g></g>`;
 const row=i=>`<div class="gValues" id="gRow${i}"><span class="gId">${i?'B':'A'}</span><b>—</b><b>—</b><b>—</b></div>`;
 const grid=`<circle cx="150" cy="104" r="78" fill="#10151a"/>`+circles+ticks+axis+letters+'<g id="gUnit"></g>'+bands(1)+bands(0)+dot(150,104,2,'#c0cbd5','none',0)+head(1)+head(0);
 return `<section class="panel gg" aria-label="G-Meter">
  <div class="panelHead"><h2>G-Meter</h2><span class="hint">5 с · по дистанции</span></div>
  ${menu}
  <div class="gField">${svg(300,210,grid,'Поперечное ускорение по горизонтали, продольное по вертикали. Единицы G.')}
   <span class="gEmpty" hidden>Нет данных в этой точке</span></div>
  <div class="gReadings"><div class="gValues gLabels"><span>G</span><span>Боковая</span><span>Продольная</span><span title="Длина вектора ускорения">Всего</span></div>
   ${row(0)}${row(1)}</div><p class="gNote" hidden></p></section>`;
}
function bindG(s,A,B){
 const refs=gRecords(s),select=$('#gRef'),a=gSeries(A),b=B?gSeries(B):null;
 const labels=$('#gUnit'),note=$('.gNote'),empty=$('.gEmpty'),second=$('#gRow1');
 const layers=[0,1].map(i=>{
  const head=$('#gHead'+i);
  return {head,ray:$('line',head),tip:$('.gTip',head),paths:$$('#gTail'+i+' path'),cells:$$('#gRow'+i+' b')};
 });
 let ghost,range,point;
 function draw(i,pts){
  const {head,ray,tip,paths,cells}=layers[i];
  const front=pts[0],buckets=Array(25).fill('');
  let prev='',prior=-1;
  for(let j=pts.length-1;j>=0;j--){
   const [t,x,y]=pts[j],k=78/Math.max(range,Math.hypot(x,y));
   const u=(150+x*k).toFixed(2),v=(104-y*k).toFixed(2);
   const pos=u+' '+v,bin=24-Math.floor((front[0]-t)/200);
   if(prev){
    if(prior!==bin)buckets[bin]='M'+prev;
    buckets[bin]+='L'+pos;prior=bin;
   }
   prev=pos;
   if(j===0){
    ray.setAttribute('x2',u);ray.setAttribute('y2',v);
    tip.setAttribute('transform','translate('+u+' '+v+')');
   }
  }
  paths.forEach((el,j)=>{if(el.getAttribute('d')!==buckets[j])el.setAttribute('d',buckets[j])});
  head.setAttribute('visibility',front?'visible':'hidden');
  for(let j=0;j<3;j++){
   const n=front&&(j===2?Math.hypot(front[1],front[2]):front[j+1]);
   const value=is(n)?(Math.abs(n)<.005?num(0,2):j===2?num(n,2):signed(n,2)):'—';
   if(cells[j].textContent!==value)cells[j].textContent=value;
  }
 }
 function move(p){
  point=p;
  const x=gSlice(a,p?.[1]);
  const at=gAligned(p,s.length,B,ghost);
  const y=gSlice(ghost||b,at);
  draw(0,x);draw(1,y);
  empty.hidden=!!(x.length||y.length);
 }
 function source(){
  const r=select&&select.value!=='laps'?refs[Number(select.value)]:null;
  ghost=r?gGhost(r):null;
  const ref=ghost||b;
  second.hidden=!ref;
  $('.gId',second).textContent=r?'Призрак':'B';
  const car=r?.s.car;
  const formula=r?runs.some(v=>v.car===car&&v.profile==='F1')||/^f1_/i.test(car):B?.b.s.profile==='F1';
  range=s.profile==='F1'||formula?6:3;
  labels.innerHTML=[1,2,3].map(j=>text(155,104-j*26+11,j*range/3+' G','#94a5b2',10,'start')).join('');
  const estimates=[a.estimate&&a.available?'A':'',ref?.estimate&&ref.available?(r?'призрак':'B'):''].filter(Boolean);
  note.textContent=estimates.length?'≈ '+estimates.join(' и ')+' · расчёт по траектории':'';
  note.hidden=!estimates.length;
  if(select)select.title=r?select.selectedOptions[0].textContent:'Сравнение перегрузок';
  move(point);
 }
 if(select)select.onchange=source;
 source();
 return move;
}

function tip(e,html){
 const n=$('#hover');
 n.hidden=false;n.innerHTML=html;
 const x=e.clientX,y=e.clientY,w=n.offsetWidth,h=n.offsetHeight;
 n.style.left=Math.max(6,Math.min(innerWidth-w-8,x+16))+'px';
 n.style.top=(y+h+20>innerHeight?Math.max(6,y-h-10):y+15)+'px';
}
function hideTip(){$('#hover').hidden=true}
function svg(w,h,inside,aria,css=''){
 return `<svg viewBox="0 0 ${w} ${h}" role="img" aria-label="${esc(aria)}" class="${css}" width="100%" preserveAspectRatio="xMidYMid meet">${inside}</svg>`;
}
function line(x,y,u,v,c='var(--stroke)',width=1,dash=''){
 return `<line x1="${x}" y1="${y}" x2="${u}" y2="${v}" stroke="${c}" stroke-width="${width}" ${dash?'stroke-dasharray="'+dash+'"':''}/>`;
}
function text(x,y,label,color='var(--muted)',size=12,anchor='middle',more=''){
 return `<text fill="${color}" font-size="${size}" text-anchor="${anchor}" x="${x}" y="${y}" ${more}>${esc(label)}</text>`;
}
function path(points,color,width=2,more=''){
 let d='',newPath=true;
 for(const p of points){
  if(!p||!is(p[0])||!is(p[1])){newPath=true;continue}
  d+=(newPath?'M':'L')+p[0].toFixed(2)+' '+p[1].toFixed(2);newPath=false;
 }
 return `<path d="${d}" fill="none" stroke="${color}" stroke-width="${width}" stroke-linecap="round" stroke-linejoin="round" ${more}/>`;
}
function dot(x,y,r=4,color='var(--a)',border='var(--panel)',width=2){
 return `<circle cx="${x}" cy="${y}" r="${r}" fill="${color}" stroke="${border}" stroke-width="${width}"/>`;
}
function atIndex(xs,v,k=0){
 let lo=0,hi=xs.length;
 while(lo<hi){const mid=(lo+hi)>>>1;if(xs[mid][k]<v)lo=mid+1;else hi=mid}
 return lo;
}
function near(data,x,k=0){
 if(!data.length)return null;
 const i=atIndex(data,x,k);
 if(!i)return data[0];
 if(i>=data.length)return data[data.length-1];
 return x-data[i-1][k]<data[i][k]-x?data[i-1]:data[i];
}
function gateAt(s,x){
 return s.gates.find(([a,,b])=>x>=a&&x<=b);
}
function origin(s){
 const similar=runs.filter(t=>sameTrack(s,t)&&t.shape.length>6);
 const complete=t=>t.shape.length&&t.shape.at(-1)[0]-t.shape[0][0]>=t.length*.94;
 return complete(s)?s:similar.find(complete)||similar.sort((a,b)=>b.shape.length-a.shape.length)[0]||s;
}
function mapModel(s,wide=true){
 const source=origin(s),raw=source.shape;
 if(raw.length<2)return null;
 const w=wide?600:440,h=wide?277:270;
 let score=0,chosen;
 for(let i=-18;i<18;i++){
  const ang=i*Math.PI/36,c=Math.cos(ang),d=Math.sin(ang);
  const xy=raw.map(([m,x,z])=>[m,c*x-d*z,d*x+c*z]);
  const x=xy.map(p=>p[1]),y=xy.map(p=>p[2]),u=Math.min(...x),v=Math.min(...y);
  const dx=Math.max(...x)-u,dy=Math.max(...y)-v;
  const scale=Math.min((w-95)/Math.max(1,dx),(h-57)/Math.max(1,dy));
  const fitness=Math.min(505/Math.max(1,dx),220/Math.max(1,dy))*(1-.004*Math.abs(i));
  if(fitness>score){
   score=fitness;
   const project=(x,z)=>[w/2+(c*x-d*z-u-dx/2)*scale,h/2+(d*x+c*z-v-dy/2)*scale];
   chosen={w,h,project,pts:raw.map(([m,x,z])=>[m,...project(x,z)])};
  }
 }
 return chosen;
}
function circuit(s,opt={}){
 const model=mapModel(s,!opt.compact);
 if(!model)return empty('Нет координат','Для этой конфигурации нужна запись с положением машины.');
 const {w,h,pts}=model;
 const splits=(s.best?.splits.length?s.best:s.laps.find(b=>b.splits.length&&b.ms))?.splits||[];
 let lines='',pins='',background='',legend='';
 const split=x=>splits.filter(t=>t[2]<=x).length;
 let pieces=[],seg=-1;
 for(let i=0;i<pts.length;i++){
  let p=pts[i],k=split(p[0]),q=pts[i-1],gap=q&&(p[0]-q[0]>s.length*.02||Math.hypot(p[1]-q[1],p[2]-q[2])>90);
  if(k!==seg||gap){pieces.push([k,q&&!gap?[q.slice(1)]:[]]);seg=k}
  pieces.at(-1)[1].push(p.slice(1));
 }
 if(pts[0][0]<s.length*.008&&pts.at(-1)[0]>s.length*.988)pieces.at(-1)[1].push(pts[0].slice(1));
 for(const [k,ps] of pieces){
  background+=path(ps,'#080b0e',opt.compact?10:12);
  lines+=path(ps,opt.sectors?colors[k%colors.length]:'#71808c',opt.compact?5:7);
 }
 let check='';
 if(pts[0][0]<s.length*.01){
   const [,x,y]=pts[0],r=pts[1];
   const rot=Math.atan2(r[2]-y,r[1]-x)*180/Math.PI;
   check=`<g transform="translate(${x} ${y}) rotate(${rot})"><rect x="-5" y="-10" width="10" height="20" fill="#f4fffd" stroke="#05090c"/>${[-10,-5,0,5].map((a,i)=>`<rect x="${i%2?-5:0}" y="${a}" width="5" height="5" fill="#10151a"/>`).join('')}</g>`;
 }
 if(opt.pins){
   const used=[];
   s.gates.forEach(([a,b,c,label],i)=>{
    const x=(b+c)/2,p=near(pts,x);
    if(Math.abs(p[0]-x)>s.length*.018)return;
    let qx=p[1],qy=p[2],pr=-1;
    for(let k=0;k<16;k++){
     const dx=Math.cos(k*Math.PI/8),dy=Math.sin(k*Math.PI/8);
     const x=p[1]+dx*31,y=p[2]+dy*31;
     if(x<16||x>w-16||y<14||y>h-15)continue;
     const dist=Math.min(...pts.map(v=>Math.hypot(x-v[1],y-v[2])),...used.map(v=>Math.hypot(x-v[0],y-v[1])-16));
     if(dist>pr){pr=dist;qx=x;qy=y}
    }
    if(pr<8)return;
    used.push([qx,qy]);
    pins+=`<g role="button" tabindex="0" aria-label="${esc(label)}" class="mapPin" data-turn="${i}" data-do="turn" data-value="${i}">${line(p[1],p[2],qx,qy,'#72818c',1)}${dot(qx,qy,11,'#222e36','#51616e',1)}${text(qx,qy+4,i+1,'#eff6fa',12,'middle','font-weight="600"')}</g>`;
   });
 }
 if(opt.sectors&&splits.length){
  const bs=s.best?.sectors||[];
  legend=`<div class="sectionTimes">${Array.from({length:splits.length+1},(_,i)=>`<div>${lamp(colors[i%colors.length],'S'+(i+1))}<b>${seconds(bs[i])}</b></div>`).join('')}</div>`;
 }
 const marker=(id,c)=>`<g class="cursor${id}" visibility="hidden">${dot(0,0,12,c+'24','none',0)}${dot(0,0,6.7,c,'#070e12',2.5)}${dot(0,0,2,'#080d11','none',0)}</g>`;
 const layer=background+lines+'<g class="highlight"></g>'+check+pins+marker('B',opt.bColor||colors[1])+marker('A',colors[0]);
 return `<div class="circuit ${opt.compact?'compact':''}">${svg(w,h,layer,'Схема трассы '+course(s),'track')}</div>${legend}`;
}
function bindMap(el,s,opt={}){
 const root=$('.track',el);if(!root)return {};
 const model=mapModel(s,!opt.compact),{pts,w,h}=model;
 const highlight=(from,to,color=colors[0])=>{
  $('.highlight',root).innerHTML=path(pts.filter(p=>p[0]>=from&&p[0]<=to).map(p=>p.slice(1)),color,7);
 };
 function move(a,b){
  for(const [p,k] of [[a,'A'],[b,'B']]){
   const target=$('.cursor'+k,root);
   if(!p){target.setAttribute('visibility','hidden');continue}
   const [x,y]=is(p[8])&&is(p[9])?model.project(p[8],p[9]):near(pts,p[0]).slice(1);
   target.setAttribute('transform',`translate(${x} ${y})`);target.setAttribute('visibility','visible');
  }
 }
 function at(e){
  const matrix=root.getScreenCTM();
  if(!matrix)return;
  const loc=new DOMPoint(e.clientX,e.clientY).matrixTransform(matrix.inverse());
  let d=1e5,selected;
  for(const [m,x,y] of pts){const v=(loc.x-x)**2+(loc.y-y)**2;if(v<d){d=v;selected=m}}
  return d<Math.min(w,h)**2*.04?selected:null;
 }
 root.addEventListener('pointermove',e=>{
  const i=e.target.closest('[data-turn]')?.dataset.turn;
  const turn=i?s.gates[+i]:null;
  const x=turn?(turn[1]+turn[2])/2:at(e);
  if(!is(x)){hideTip();return}
  if(opt.hover){opt.hover(x);return}
  const g=turn||gateAt(s,x);
  if(g)highlight(g[0],g[2],'#fff');
  else highlight(-1,-1);
  tip(e,`<b>${esc(g?.[3]||num(x,0,' м'))}</b>${g?'<br><small>'+g[1]+'–'+g[2]+' м · Разобрать</small>':''}`);
 });
 root.addEventListener('pointerleave',()=>{hideTip();if(!opt.hover)highlight(-1,-1)});
 root.addEventListener('click',e=>{
  if(e.target.closest('[data-turn]'))return;
  const x=at(e);if(is(x)&&opt.go)opt.go(x);
 });
 return {move,highlight};
}
function dotChart(values,opt={}){
 const W=opt.width||680,H=opt.height||205,left=opt.left||78,top=22,right=28,bottom=H-32;
 let ys=values.flatMap(d=>[d.y,d.b]).filter(is);
 if(!ys.length)return empty(opt.msg||'Нет данных для графика');
 let min=Math.min(...ys),max=Math.max(...ys);
 let margin=Math.max(opt.minSpan||300,(max-min)*.18);
 min-=margin;max+=margin;
 const x=i=>values.length>1?left+i*(W-left-right)/(values.length-1):(left+W-right)/2;
 const y=v=>top+(bottom-top)*(opt.flip?(v-min)/(max-min):1-(v-min)/(max-min));
 const fmt=opt.format||lapTime;
 let grid='',data='',dots='',hits='';
 for(let i=0;i<4;i++){
  const v=min+i*(max-min)/3;
  grid+=line(left-10,y(v),W-right+10,y(v),'#313a42',1,'3 5')+text(left-19,y(v)+4,fmt(v),'#94a4b0',12,'end');
 }
 const stride=Math.max(1,Math.ceil(values.length/(opt.ticks||14)));
 const space=values.length===1?W-left-right:(W-left-right)/(values.length-1);
 for(const key of ['b','y']){
  const color=key==='b'?colors[1]:colors[0];
  const pts=[];
  values.forEach((v,i)=>{
   if(!is(v[key])){if(!opt.bridge)pts.push(null);return}
   const xx=x(i),yy=y(v[key]),current=key==='y';
   pts.push([xx,yy]);
   if(v.focus&&current){
    dots+=dot(xx,yy,10,'#58e9ac20','#58e9ac55',1);
    if(opt.showBest) dots+=text(xx,yy-16,lapTime(v.y),'var(--a)',13,i===0?'start':i===values.length-1?'end':'middle','font-weight="600"');
   }
   dots+=dot(xx,yy,v.focus?5.2:4.6,v.invalid?'var(--panel)':color,v.invalid?'#ef9090':'var(--panel)',2.3);
  });
  data+=path(pts,opt.color||color,2,key==='b'||opt.dashed?'stroke-dasharray="5 5"':'');
 }
 values.forEach((v,i)=>{
  if(i%stride===0||i===values.length-1&&stride===1)
    grid+=text(x(i),H-6,v.label,v.focus?'var(--a)':'#9dacb7',12);
  if(v.pit)dots+=text(x(i),bottom-4,'P','var(--warn)',13,'middle','font-weight="650"');
  if(!is(v.y)&&!v.pit&&!is(v.b))dots+=text(x(i),bottom-4,'—','var(--low)');
  hits+=`<rect data-idx="${i}" class="hit" fill="transparent" x="${Math.max(left-12,x(i)-space/2)}" y="0" width="${Math.min(W-right+12,x(i)+space/2)-Math.max(left-12,x(i)-space/2)}" height="${H-3}"/>`;
 });
 return svg(W,H,grid+data+dots+hits,opt.aria||'Темп','dotChart');
}
function bindChart(el,values,go){
 if(!el)return;
 el.onpointermove=e=>{const i=e.target.dataset.idx;if(i!=null)tip(e,values[i].tip);else hideTip()};
 el.onpointerleave=hideTip;
 el.onclick=e=>{const i=e.target.dataset.idx;if(i!=null){hideTip();go(values[i],+i)}};
}

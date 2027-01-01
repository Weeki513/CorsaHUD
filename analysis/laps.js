/* CorsaHUD telemetry reader. Keep untrusted file content away from HTML markup. */
'use strict';
const CHUD = (() => {
  const names = 'row segment stampMs lap lapMs progress speed gear rpm gas brake steer bias drs charge fuel compound valid pit previousMs previousValid sector slip handbrake tc abs hit gain posX posZ'.split(' ');
  const header = names.join('\t'), withG = names.concat('gLat','gLong');
  const int = value => Number.isSafeInteger(value);
  const finite = Number.isFinite;
  function numeric(s) {
    if (s === '') return null;
    if (!/^[+-]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?$/.test(s)) throw Error('нечисловой канал');
    const n = Number(s);
    if (!finite(n) || Math.abs(n)>1e12) throw Error('некорректное число');
    return n;
  }
  function chunk(raw) {
    if (!raw || raw.length>262144) throw Error('пустой или слишком большой блок');
    const lines = raw.replace(/^\uFEFF/,'').replace(/[\r\n]+$/,'').split(/\r?\n/);
    const m = lines[0].split('\t');
    const columns=lines[1]===withG.join('\t')?withG:names;
    if (m.length!==13 || m[0]!=='#CHUD' || m[1]!=='1' || (columns===names && lines[1]!==header))
      throw Error('другой формат или версия');
    const [,version,key,car,track,layout,profile,l,offset,driver,type,patch,idx]=m;
    const part=numeric(idx), length=numeric(l), start=numeric(offset);
    if (!/^ch-\d{1,12}-\d{1,4}$/.test(key) || !car || !track || !['AI','DRIVER'].includes(driver) ||
        !int(part) || part<1 || part>999999 || !finite(length) || length<0 || length>500000 ||
        !finite(start) || start<0 || start>1 || m.some(s=>s.length>250 || /[\x00-\x1f\x7f]/.test(s))) throw Error('метаданные');
    if (lines.length<4 || lines.length>123 || lines[lines.length-1]!=='#end\t'+(lines.length-3)) throw Error('незавершённый блок');
    const rows=[];
    for (let i=2;i<lines.length-1;i++){
      const fields=lines[i].split('\t');
      if (fields.length!==columns.length) throw Error('число столбцов');
      const x=Object.create(null);
      columns.forEach((k,j)=>x[k]=numeric(fields[j]));
      if (!int(x.row) || x.row<1 || !int(x.segment) || x.segment<1 || !finite(x.stampMs) || x.stampMs<0 ||
          (x.lap!==null && (!int(x.lap)||x.lap<0)) || (x.progress!==null && (x.progress<0||x.progress>1)) ||
          (x.lapMs!==null && (x.lapMs<0||x.lapMs>86400000)) ||
          (x.sector!==null && (!int(x.sector)||x.sector<0||x.sector>255)) ||
          (x.gear!==null && (!int(x.gear)||x.gear< -1||x.gear>32)) ||
          [x.drs,x.tc,x.abs].some(v=>v!==null && v!==0 && v!==1) || [x.gas,x.brake,x.handbrake,x.charge].some(v=>v!==null && (v<0||v>1)) ||
          ![x.valid,x.pit,x.previousValid].every(v=>v===1||v===0) ||
          (rows.length && rows[rows.length-1].row+1!==x.row)) throw Error('нарушена структура отсчётов');
      rows.push(x);
    }
    return {key,car,track,layout,profile,driver,type,patch,part,length,start,version,rows,
      date:Number(key.split('-')[1])*1000, meta:m.slice(0,-1).join('\t')};
  }
  function analyse(chunks) {
    const groups=new Map(), laps=[], fragments=[], sessions=[], errors=[];
    let total=0;
    for(const block of chunks) {
      let g=groups.get(block.key);
      if(!g) {
        const {rows,part,...meta}=block;
        g={...meta,parts:new Map(),duplicates:new Set()};
        groups.set(block.key,g);
      }
      if(g.meta!==block.meta || g.parts.has(block.part)) {
        g.duplicates.add(block.part);
        errors.push(block.key+' · повтор или конфликт блока '+block.part);
      }
      g.parts.set(block.part,block);
    }
    for(const g of groups.values()){
      const ordered=Array.from(g.parts.values()).sort((a,b)=>a.part-b.part);
      const session={key:g.key,date:g.date,profile:g.profile,driver:g.driver,car:g.car,track:g.track,layout:g.layout,
        type:g.type,patch:g.patch,length:g.length,start:g.start,points:0,laps:0};
      sessions.push(session);
      let prev=null,part=0,run=[],serial=0;
      function close() {
        if (!run.length) return;
        const id=g.key+'.'+(++serial);
        const frag={session,id,rows:run};
        fragments.push(frag);
        const a=run[0], b=run[run.length-1];
        frag.duration=b.stampMs-a.stampMs;
        if(g.length>0){
          let start=-1;
          for(let i=1;i<run.length;i++){
            const before=run[i-1], current=run[i];
            if(before.lap===current.lap)continue;
            const crossing=before.lap!==null && current.lap===before.lap+1 &&
              finite(current.progress) && current.progress<0.045 && finite(current.lapMs) && current.lapMs<250 &&
              finite(before.progress) && (before.progress>0.95 || before.progress===0 && before.lapMs>1000);
            if(crossing && start>=0){
              const samples=run.slice(start,i);
              const lap=checkLap(session,id+'.'+start,samples,current);
              if(lap) {
                laps.push(lap);
                if(lap.clean) session.laps++;
              }
            }
            start=crossing?i:-1;
          }
        }
        run=[];
      }
      for(const block of ordered) {
        if (g.duplicates.has(block.part)) continue;
        if (part+1!==block.part) {close();prev=null;errors.push(g.key+' · пропуск перед блоком '+block.part);}
        part=block.part;
        for (const r of block.rows) {
          if(prev){
            if (prev.segment!==r.segment) close();
            else if (prev.row+1!==r.row || r.stampMs<=prev.stampMs || r.stampMs-prev.stampMs>250){
              close();errors.push(g.key+' · разрыв перед строкой '+r.row);
            }
          }
          prev=r;run.push(r);total++;session.points++;
        }
      }
      close();
    }
    sessions.sort((x,y)=>y.date-x.date);
    return {sessions,laps,fragments,errors,total};
  }
  function checkLap(session,id,rows,next){
    const time=next.previousMs;
    const first=rows[0],last=rows[rows.length-1];
    if(rows.length<15 || !finite(time) || time<1000 || time>86400000 || !finite(last.lapMs) ||
       last.progress<0.95 || last.lapMs>time+10 || time-last.lapMs>260) return null;
    // The two clocks can slip by a few frames. A larger drift indicates a reset or a broken capture.
    const origin=first.stampMs-first.lapMs;
    if(!finite(origin)||!finite(next.lapMs)||Math.abs(next.stampMs-next.lapMs-origin-time)>220)return null;
    let prev=first, peak=0,invalid=false,pit=false;
    const cuts=[];
    let tyre=first.compound,different=false;
    for (const p of rows) {
      if(!finite(p.progress)||!finite(p.lapMs)||p.lapMs<prev.lapMs||p.lapMs-prev.lapMs>300 || Math.abs(p.stampMs-p.lapMs-origin)>220 ||
         p.progress<peak-0.002 || p.progress-prev.progress>0.06) return null;
      if(p.sector!==null && prev.sector!==null && p.sector===prev.sector+1) cuts.push(p.progress);
      peak=Math.max(peak,p.progress);
      invalid ||= p.valid!==1;
      pit ||= p.pit===1;
      different ||= p.compound!==tyre;
      prev=p;
    }
    const reasons=[];
    if(session.driver==='AI')reasons.push('ИИ');
    if(invalid || next.previousValid!==1)reasons.push('круг не засчитан');
    if(pit)reasons.push('пит-лейн');
    if(different)reasons.push('смена шин');
    return {id,session,rows,time,cuts,tyre,n:first.lap+1,clean:!reasons.length,reasons};
  }
  function compatible(a,b) {
    return a && b && a.id!==b.id && ['car','track','layout'].every(k=>a.session[k]===b.session[k]) &&
      Math.abs(a.session.length-b.session.length)<0.5 && Math.abs(a.session.start-b.session.start)<0.0001;
  }
  const channels=['lapMs','speed','gas','brake','gear','steer','rpm','bias','fuel','charge','drs','tc','abs','handbrake','slip','posX','posZ'];
  const discreet=new Set(['gear','drs','tc','abs']);
  // Interpolate by distance, never by wall-clock index. End time comes from the game.
  function trace(record,raw=false,count=1000){
    let list=record.rows,points=[],peak=-1;
    const first=list[0];
    const end=raw?record.duration:record.time;
    if(!(end>0))return [];
    for(const sample of list){
      const u=raw?(sample.stampMs-first.stampMs)/end:sample.progress;
      if(!finite(u)||u<peak)continue;
      if(u===peak) points.pop();
      points.push({u,sample});
      peak=u;
    }
    if(!points.length)return [];
    if(!raw){
      if(points[0].u===0)points[0].sample={...points[0].sample,lapMs:0};
      if(points[0].u>0)points.unshift({u:0,sample:{lapMs:0}});
      if(points[points.length-1].u===1)points[points.length-1].sample={...points[points.length-1].sample,lapMs:end};
      if(points[points.length-1].u<1)points.push({u:1,sample:{lapMs:end}});
    }
    let data=[],i=0;
    for(let j=0;j<=count;j++){
      const x=j/count;
      while(i+1<points.length && points[i+1].u<=x)i++;
      const left=points[i],right=points[i+1]||left;
      const w=right.u===left.u?0:(x-left.u)/(right.u-left.u);
      const row={x};
      for(const key of channels){
        const a=left.sample[key],b=right.sample[key];
        row[key]=w<=1e-9||discreet.has(key)?(a??null):finite(a)&&finite(b)?a+(b-a)*w:null;
      }
      if(raw) row.lapMs=x*end;
      else if(j===count||j===0)row.lapMs=j===0?0:end;
      data.push(row);
    }
    return data;
  }
  function join(a,b,raw=false){
    if(b&&!compatible(a,b))throw Error('нужно выбрать разные круги одной машины и конфигурации');
    const x=trace(a,raw),y=b?trace(b,raw):[];
    return x.map((r,i)=>({u:r.x,a:r,b:y[i],pos:r.x*(raw?a.duration/1000:a.session.length),
      delta:y[i]&&finite(y[i].lapMs)&&finite(r.lapMs)?(y[i].lapMs-r.lapMs)/1000:null}));
  }
  function csv(data,raw) {
    const paired=!!data[0]?.b;
    const keys=[raw?'time_s':'distance_m',...(paired?['B_minus_A_s']:[]), ...channels.map(k=>'A_'+k), ...(paired?channels.map(k=>'B_'+k):[])];
    const lines=[keys.join(',')];
    for (const r of data) {
      const cells=[r.pos,...(paired?[r.delta]:[]),...channels.map(k=>r.a[k]),...(paired?channels.map(k=>r.b[k]):[])];
      lines.push(cells.map(x=>finite(x)?String(+x.toFixed(6)):'').join(','));
    }
    return lines.join('\r\n')+'\r\n';
  }
  return {chunk,analyse,checkLap,trace,compatible,join,csv,channels};
})();
if (typeof module!=='undefined' && module.exports) module.exports=CHUD;

'use strict';
const assert=require('node:assert/strict'), fs=require('node:fs'), path=require('node:path');
const {analyse,chunk,join,compatible,csv}=require('../analysis/laps.js');
const root=process.argv[2];
assert.ok(root,'Pass a fixture folder generated with tests/run.py --samples');
function read(dir){
  return fs.readdirSync(dir,{withFileTypes:true}).flatMap(e=>{
    const p=path.join(dir,e.name);
    return e.isDirectory()?read(p):e.name.endsWith('.tsv')?[fs.readFileSync(p,'utf8')]:[];
  });
}
const raw=read(root);
const chunks=raw.map(chunk).sort((a,b)=>a.part-b.part);
const old=raw.map(t=>chunk(t.split('\n').map((row,i)=>i>0&&row.includes('\t')&&!row.startsWith('#')?row.split('\t').slice(0,30).join('\t'):row).join('\n')));
assert.equal(analyse(old).total,2473);
assert.ok(chunks.every(c=>'gLat' in c.rows[0]&&'gLong' in c.rows[0]));
const d=analyse([...chunks].reverse());
assert.equal(d.total,2473);
assert.deepEqual(d.errors,[]);
assert.deepEqual(d.laps.map(l=>[l.time,l.clean]),[[40000,true],[42000,true]]);
const [a,b]=d.laps, rows=join(a,b);
assert.equal(rows.length,1001);
assert.equal(rows[0].delta,0);
assert.ok(Math.abs(rows[500].delta-1)<0.001);
assert.equal(rows[1000].delta,2);
assert.equal(join(b,a)[1000].delta,-2);
assert.equal(csv(rows,false).trim().split('\r\n').length,1002);
assert.ok(!compatible(a,a));
for(const [channel,value] of [['track','bad_track'],['car','another'],['layout','full'],['length',1700],['start',0.02]]){
  assert.throws(()=>join(a,{...b,session:{...b.session,[channel]:value}}));
}
assert.throws(()=>chunk(raw[0].replace('#end','#unfinished')));
assert.throws(()=>chunk(raw[0].replace(/\n1\t/,'\nNaN\t')));
assert.throws(()=>chunk(raw[0].replace('stampMs','stampms')));
assert.throws(()=>chunk(raw[0].replace('#CHUD\t1','#CHUD\t99')));
const loss=analyse(chunks.filter((_,i)=>i!==20));
assert.equal(loss.laps.length,1);
assert.ok(loss.errors.length);
const dup=analyse([...chunks,chunks[20]]);
assert.equal(dup.laps.length,1);
assert.ok(dup.errors.length);
function mutate(fn){
  const c=JSON.parse(JSON.stringify(chunks));
  const rows=c.flatMap(block=>block.rows);
  fn(rows);
  return analyse(c);
}
for(const key of ['valid','pit','compound']){
  const m=mutate(r=>{r[950][key]=key==='valid'?0:key==='pit'?1:6;});
  assert.equal(m.laps.length,2);
  assert.ok(!m.laps[0].clean && m.laps[1].clean);
}
assert.equal(mutate(rows=>{rows[940].progress=0.96;}).laps.length,1);
assert.equal(mutate(rows=>{for(let i=920;i<rows.length;i++)rows[i].stampMs+=(i-920)*0.7;}).laps.length,0);
assert.equal(mutate(rows=>{rows[831].stampMs=rows[830].stampMs;}).laps.length,1);
assert.equal(mutate(rows=>{rows[1135].segment++;}).laps.length,1);
const diag=analyse(raw.map(t=>chunk(t.replace('\tDRIVER\t','\tAI\t'))));
assert.equal(diag.laps.length,2);assert.ok(diag.laps.every(l=>!l.clean));
assert.ok(join(d.fragments[0],null,true).every(p=>Number.isFinite(p.a.lapMs)));
assert.ok(rows.every(p=>p.a.charge===null && p.a.drs===null));
console.log('PASS distance resampling, lap eligibility, legacy and extended channels, 1001 points, boundaries, missing and damaged data, mismatched sessions and AI');

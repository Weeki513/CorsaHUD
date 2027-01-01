'use strict';
// Pure playback tests use the production modules and two artificial laps.
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path'),vm=require('node:vm');
const code=['plots','gmeter','compare'].map(name=>fs.readFileSync(path.join(__dirname,'..','studio',name+'.js'),'utf8')).join('\n');
const {gSeries,gSlice,gFit,gGhost,gAligned,gCompatible,indexTrace}=vm.runInNewContext(code+
 '\n;({gSeries,gSlice,gFit,gGhost,gAligned,gCompatible,indexTrace})',
 {is:Number.isFinite,colors:['a','b','c'],timed:b=>!!b.ms,sameTrack:(a,b)=>a.track===b.track&&a.layout===b.layout});
function lap(seconds,length=1000,skip=-1){
 const raw=Array.from({length:seconds*20+1},(_,j)=>{
  const m=j*length/(seconds*20);
  const row=[m,50*j];row[17]=j===skip?null:j*.005;row[18]=j===skip?null:-1;
  return row;
 });
 const b={s:{length},ms:seconds*1000,start:0,gaps:[]};
 return {raw,b};
}
const one=lap(30),two=lap(20,1001);
const A=indexTrace(one.raw,one.b),B=indexTrace(two.raw,two.b,1000),a=gSeries(A),b=gSeries(B);
const almost=(x,y,tol=.00001)=>assert.ok(Math.abs(x-y)<tol,x+' vs '+y);
assert.ok(a.available&&!a.estimate&&!b.estimate);
assert.equal(two.raw.at(-1)[0],1001);
assert.equal(B.axes[0].at(-1)[0],1000);
for(const [position,time] of [[500,15000],[900,27000],[1000,30000],[0,0],[100,3000],[500,15000]]){
 const p=A.at(time,1);
 almost(p[0],position);
 const ref=gAligned(p,1000,B);
 almost(ref,position*20);
 const x=gSlice(a,p[1]),y=gSlice(b,ref);
 almost(x[0][1],time*.0001);
 almost(y[0][1],ref*.0001);
 for(const tail of [x,y]){
  assert.ok(tail.length<=100);
  const oldest=tail.at(-1)[0];
  assert.ok(tail[0][0]-oldest<5000);
  if(tail[0][0]>=5000)assert.ok(tail[0][0]-oldest>=4950);
 }
}
almost(gSlice(a,15025)[0][1],1.5025);
assert.equal(gSlice(a,31000).length,0);
assert.equal(gSlice(a,null).length,0);
assert.equal(gAligned(null,1000,B),undefined);
const gap=lap(20,1000,201);
gap.b.gaps=[145];
const C=indexTrace(gap.raw,gap.b),c=gSeries(C);
assert.equal(gAligned([7230/20,99],1000,C),undefined);
assert.equal(gSlice(c,7225).length,0);
assert.equal(gSlice(c,7300).length,2);
assert.equal(gSlice(c,10025).length,0);
assert.equal(gSlice(c,10050).length,0);
assert.equal(gSlice(c,10100).length,1);
const raw=Array.from({length:101},(_,i)=>{
 const t=i*.2;
 const p=[t,t*1000];p[8]=80*Math.cos(t*.4);p[9]=80*Math.sin(t*.4);
 return p;
});
const curve=gSeries(indexTrace(raw,{s:{length:1000},start:0,gaps:[]}));
assert.ok(curve.estimate&&curve.available);
almost(curve.frames[10][1],80*.16/9.80665,.006);
almost(curve.frames[10][2],0);
for(const r of raw){
 const t=r[1]/1000;r[2]=(70-9.80665*t)*3.6;
 r[8]=0;r[9]=70*t-9.80665*t*t/2;
}
almost(gFit(raw,15)[1],-1);
raw[15][8]=null;assert.equal(gFit(raw,15),undefined);
const pack=(x,y)=>{
 const n=(x*50+400)*801+y*50+400;
 return String.fromCharCode(35+Math.floor(n/8100),35+Math.floor(n/90)%90,35+n%90);
};
const ghost=gGhost({gRef:{times:[6000,11000,16000,20000],pairs:'F'+pack(-1,0).repeat(220)+pack(2,-1)+'~~~',estimate:false}});
const r=gAligned([500,15000],1000,B,ghost);
assert.equal(r,11000);
assert.equal(gAligned([0,0],1000,B,ghost),0);
assert.equal(gAligned([1000,30000],1000,B,ghost),20000);
assert.equal(gAligned([1001,30000],1000,B,ghost),undefined);
const tip=gSlice(ghost,r)[0];
almost(tip[1],2);almost(tip[2],-1);
assert.equal(gSlice(ghost,11050).length,0);
const s={track:'circuit',layout:'A',offset:0};
assert.ok(gCompatible(s,{...s,car:'other'}));
assert.ok(!gCompatible(s,{...s,layout:'B'})&&!gCompatible(s,{...s,offset:.07}));
console.log('PASS G-meter: different lap clocks, saved ghost, 5 s decay, seek, channel gaps, signed legacy estimates, layout');

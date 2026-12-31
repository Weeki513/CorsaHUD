// Offline equivalent of the subset of the CSP drawing API used by the overlay.
// Proportions and text boxes come directly from Lua, no layout rules live here.
function paint(canvas,cmds,scale=1,mirror=null,dx=0,dy=0){
 let g=canvas.getContext('2d'), parent, mask;
 const glyphs=window.glyphs;
 g.setTransform(scale,0,0,scale,dx*scale,dy*scale);
 g.lineJoin='round';
 g.lineCap='butt';
 let path=false;
 function apply(c,w){
    if(!w){g.fillStyle=c;g.fill()}else{g.lineWidth=w;g.strokeStyle=c;g.stroke()}
 }
 for (const [kind,a,b,c,d,e,f,h,i] of cmds){
  switch(kind){
   case 'rect':
    g.beginPath();g.roundRect(a,b,c-a,d-b,f);apply(e,h);break;
   case 'line':
    g.beginPath();g.moveTo(a,b);g.lineTo(c,d);apply(e,f);break;
   case 'poly':g.beginPath();g.moveTo(b,c);g.lineTo(d,e);g.lineTo(f,h);
    if(i!=null)throw new Error('bad poly buffer');
    g.closePath();apply(a);break;
   case 'quad':g.beginPath();g.moveTo(b,c);g.lineTo(d,e);g.lineTo(f,h);g.lineTo(i[0],i[1]);g.closePath();apply(a);break;
   case 'circle':g.beginPath();g.arc(a,b,c,0,Math.PI*2);apply(d,e);break;
   case 'path':if(!path){g.beginPath();g.moveTo(a,b);path=true}else g.lineTo(a,b);break;
   case 'arc':if(!path)g.beginPath();path=true;g.arc(a,b,c,d,e);break;
   case 'stroke':if(b)g.closePath();apply(a,c);path=false;break;
   case 'clear':g.beginPath();path=false;break;
   case 'clip':g.save();g.beginPath();g.rect(a,b,c-a,d-b);g.clip();break;
   case 'restore':g.restore();break;
   case 'type':{
    g.save();g.beginPath();g.rect(c,d,e-c,f-d);g.clip();
    g.font='600 '+b+'px HUD, -apple-system, Arial, sans-serif';
    g.textBaseline='alphabetic';g.fillStyle=i;
    g.textAlign=h===0?'center':h>0?'right':'left';
    g.fillText(a,h===0?(c+e)/2:h>0?e:c,(d+f)/2+b*.356,e-c);
    g.restore();break;
   }
   case 'digits':
    g.save();g.translate(b,c);g.scale(d/80,e/128);g.strokeStyle=f;
    for(const k of a){
     if(!glyphs[k])throw new Error('missing glyph: '+k);
     g.lineWidth='@%'.includes(k)?11:'.:'.includes(k)?18:14.6;
     g.save();g.translate(8,16);g.stroke(new Path2D(glyphs[k]));g.restore();g.translate(80,0);
    }
    g.restore();break;
   case 'fill':g.closePath();apply(a);path=false;break;
   case 'mask':{
    parent=g;mask=sprites[a];
    const surface=document.createElement('canvas');
    surface.width=canvas.width;surface.height=canvas.height;
    g=surface.getContext('2d');g.setTransform(parent.getTransform());
    g.lineJoin='round';g.lineCap='butt';break;
   }
   case 'unmask':{
    g.globalCompositeOperation='destination-in';g.drawImage(mask,a,b,c-a,d-b);
    parent.save();parent.resetTransform();parent.drawImage(g.canvas,0,0);
    parent.restore();g=parent;break;
   }
   case 'sprite':{
    const img=sprites[a],key=a+i;
    let tile=toned[key];
    if(!tile){
      const t=document.createElement('canvas');
      t.width=img.width;t.height=img.height;
      const u=t.getContext('2d');
      u.drawImage(img,0,0);u.globalCompositeOperation=a==='radar-fade.png'?'source-in':'multiply';
      u.fillStyle=i;u.fillRect(0,0,t.width,t.height);
      u.globalCompositeOperation='destination-in';u.drawImage(img,0,0);
      tile=toned[key]=t;
    }
    g.save();g.transform(d-b,e-c,f-b,h-c,b,c);
    g.imageSmoothingQuality='high';g.drawImage(tile,0,0,1,1);g.restore();break;
   }
   case 'mirror':{
    g.save();g.beginPath();g.roundRect(a,b,c-a,d-b,11*scale);g.clip();
    if(mirror){
     const w=Math.min(503,79*(c-a)/(d-b));
     g.drawImage(mirror,792.5-w*.5,36,w,79,a,b,c-a,d-b);
    }
    else {g.fillStyle='#373737';g.fillRect(a,b,c-a,d-b)}
    g.restore();break;
   }
   default:throw new Error('bad instruction '+kind);
  }
 }
}

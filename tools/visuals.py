"""Render a visual fixture without starting the game. Requires lupa and Playwright."""
import argparse,struct,json,os,tempfile,base64,math,bisect
from pathlib import Path
from lupa import lua51
from numerals import CHARS,ROOT

def session(ac=None):
    rt=lua51.LuaRuntime(unpack_returned_tuples=True)
    rt.execute("package.path='./src/CorsaHUD/?.lua;./tests/?.lua;'..package.path")
    buf=[]
    def number(x):
        if isinstance(x,(int,float)):return round(x,3)
        if isinstance(x,str):return x
        return 'rgba(%d,%d,%d,%.3f)'%(round(x.r*255),round(x.g*255),round(x.b*255),x.m)
    def emit(cmd,*arr):
        args=[number(x) for x in arr]
        if cmd=='poly' and len(args)==9:
            cmd='quad';args=args[:7]+[args[7:]]
        buf.append([cmd,*args])
    rt.globals().emit=emit
    if ac:
        path=ac/'content/tracks/spa/ai/fast_lane.ai'
        if path.is_file():
            with path.open('rb') as f:
                version,n=struct.unpack_from('<ii',f.read(16))
                assert version==7 and 0<n<1000000
                points=[(x,z) for x,_,z,_,_ in struct.iter_unpack('<4fi',f.read(n*20))]
                f.seek(16)
                distances=[r[3] for r in struct.iter_unpack('<4fi',f.read(n*20))]
                count=struct.unpack('<i',f.read(4))[0]
                assert count==n
                sides=[(v[5],v[6]) for v in struct.iter_unpack('<18f',f.read(n*72))]
            length=distances[-1]+math.dist(points[-1],points[0])
            def track(p):
                d=p*length
                i=min(n-1,max(0,bisect.bisect_right(distances,d)-1))
                j=(i+1)%n
                t=(d-distances[i])/max(.001,(distances[j] if j else length)-distances[i])
                x,z=points[i];stepX=points[j][0]-x;stepZ=points[j][1]-z
                norm=math.hypot(stepX,stepZ)
                return x+t*stepX,z+t*stepZ,stepX/norm,stepZ/norm
            def widths(p):
                d=p*length
                i=min(n-1,max(0,bisect.bisect_right(distances,d)-1))
                j=(i+1)%n
                t=(d-distances[i])/max(.001,(distances[j] if j else length)-distances[i])
                return tuple(l+(r-l)*t for l,r in zip(sides[i],sides[j]))
            rt.globals().sampleTrack=track
            rt.globals().sampleSides=widths
            rt.globals().courseLength=length
            print('Spa at .375, m',length,*widths(.375))
    rt.execute((ROOT/'tests/visual.lua').read_text(),name='visual.lua')
    return rt,buf

def js():
    return 'window.glyphs='+json.dumps(CHARS)+';\n'+(ROOT/'tools/draw.js').read_text()
def export(args):
    from playwright.sync_api import sync_playwright
    rt,buf=session(args.ac)
    args.out.mkdir(parents=True,exist_ok=True)
    with sync_playwright() as p,tempfile.TemporaryDirectory() as tmp:
        browser=p.chromium.launch(executable_path=args.browser,headless=True)
        page=browser.new_page(viewport={'width':1600,'height':1000})
        page.on('pageerror',lambda error:print('renderer',error))
        tmp=Path(tmp)
        font=args.ac/'content/fonts/seguisb.ttf' if args.ac else None
        face="@font-face{font-family:HUD;src:url('"+font.as_uri()+"');font-weight:600}" if font and font.exists() else ''
        photo=args.reference.as_uri() if args.reference else ''
        art={p.name:'data:image/png;base64,'+base64.b64encode(p.read_bytes()).decode() for p in (ROOT/'src/CorsaHUD').glob('radar-*.png')}
        doc=tmp/'canvas.html'
        doc.write_text(f'''<!doctype html><html lang=ru><meta charset=utf-8>
        <style>{face} html,body{{width:100%;height:100%;background:#494949;margin:0;overflow:hidden}}
        #world{{position:absolute;left:-44%;top:-46.6%;width:188%;height:188%;object-fit:cover}}
        canvas{{position:relative;display:block;width:100%;height:100%}}</style>
        <img hidden id=world><canvas id=stage></canvas>
        <script>{js()}
        const sprites={{}},toned={{}},art={json.dumps(art)}
        async function render(c,w,h){{
          for(const [k,b] of Object.entries(art)){{const i=new Image();i.src=b;await i.decode();sprites[k]=i}}
          await document.fonts.load('600 20px HUD');
          if('{photo}'){{world.src='{photo}';await world.decode();world.hidden=false}}
          stage.width=w;stage.height=h;
          paint(stage,c,1,world.hidden?null:world)
        }}</script>''',encoding='utf8')
        page.goto(doc.as_uri())
        plates=[]
        for name,car,mode,opts in (
          ('01-F1-Race','f1_2020_mercedes','Race',dict(radar=2,map=2)),
          ('02-GT3-Practice','mercedes_sls_gt3','Practice',dict(radar=0,map=1,numbers=True)),
          ('03-Touring-Race','an_honda_civic_tcr','Race',dict(radar=2,map=1,hit=True,flag=2)),
          ('04-Drift-Practice','bmw_m3_e30_drift','Practice',dict(radar=1,map=2,hit=True,noMirror=True,flag=12))):
            w,h=args.width,args.width*10//16
            page.set_viewport_size(dict(width=w,height=h))
            buf.clear()
            rt.globals().screen(car,mode,w,h,rt.table_from(opts))
            page.evaluate('([c,w,h])=>render(c,w,h)',[buf,w,h])
            page.screenshot(path=str(args.out/(name+'.png')))
            if name.startswith(('01-', '03-')):
                frame=rt.globals().currentLayout().map
                plates.append([buf.copy(),frame.x,frame.y,frame.k])
            print(name,len(buf),'commands')
        if args.width==1600:
            page.set_viewport_size({'width':1064,'height':438})
            page.evaluate('''async ([a,b])=>{
                const body=document.body;
                body.innerHTML=`
                <style>
                  body{background:#111316;color:#f3f3f3;font:600 18px HUD, -apple-system, Arial, sans-serif}
                  main{display:flex;padding:17px 20px 12px}
                  section{width:512px;text-align:center}
                  section+section{border-left:1px solid #333537}
                  h2{font:inherit;margin:4px 0 10px;font-size:21px}
                  canvas{width:500px;height:311.73px;margin:auto}
                  footer{height:54px;display:flex;align-items:center;justify-content:center;gap:30px;border-top:1px solid #333537}
                  span:before{content:"";display:inline-block;vertical-align:1px;width:11px;height:11px;background:var(--color);border-radius:50%;margin-right:9px}
                </style>
                <main>
                  <section><h2>Ближний вид · 42 м</h2><canvas id="detail" width="972" height="606"></canvas></section>
                  <section><h2>Вся трасса · Spa</h2><canvas id="circuit" width="972" height="606"></canvas></section>
                </main>
                <footer><span style="--color:#14e6f2">Вы</span><span style="--color:#e23831">Лидер</span>
                <span style="--color:#f79422">Впереди по позиции</span><span style="--color:#36c052">Позади по позиции</span></footer>`;
                await document.fonts.ready;
                paint(document.getElementById('detail'),a[0],3/a[3],null,-a[1],-a[2]);
                paint(document.getElementById('circuit'),b[0],3/b[3],null,-b[1],-b[2]);
            }''',plates)
            page.screenshot(path=str(args.out/'05-Minimap.png'))
        browser.close()
if __name__=='__main__':
    os.chdir(ROOT)
    a=argparse.ArgumentParser()
    a.add_argument('--ac',type=Path)
    a.add_argument('--reference',type=Path)
    a.add_argument('--out',type=Path,required=True)
    a.add_argument('--width',type=int,default=1600)
    a.add_argument('--browser',default='/Applications/Google Chrome.app/Contents/MacOS/Google Chrome')
    export(a.parse_args())

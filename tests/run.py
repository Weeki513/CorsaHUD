"""Run in a local Python 3.12 environment with lupa. Read-only access to audit CSV/ZIP data."""
from pathlib import Path as P
import sys,os,csv,zipfile,argparse,math,json,re
from lupa import lua51
ROOT=P(__file__).resolve().parents[1]
os.chdir(ROOT)
def vm(file='data.lua',fallback=False):
    rt=lua51.LuaRuntime(unpack_returned_tuples=True)
    rt.globals().TEST_FALLBACK=fallback
    rt.execute('package.path="./src/CorsaHUD/?.lua;./tests/?.lua;"..package.path')
    return rt,rt.execute((ROOT/'tests'/file).read_text(),name=file)
def basic(samples=None):
    fs=list((ROOT/'src/CorsaHUD').glob('*.lua'))
    compiler=lua51.LuaRuntime()
    for f in fs:compiler.compile(f.read_text(),name=f.name)
    print('Lua 5.1 compilation:',len(fs),'source files')
    for k in ['Core','Grid','Map','Race','Pits','Record','online','replay','denied','queue','limit','race','ai','aiDebug']:
        rt,fx=vm()
        result=rt.globals()['check'+k]() if k[0].isupper() else rt.globals().checkDisks(k)
        assert result
        if k=='Record' and samples:
            for name,txt in fx.files.items():
                if '/telemetry/' in name:
                    target=P(samples)/P(name).parent.name/P(name).name
                    target.parent.mkdir(parents=True,exist_ok=True)
                    target.write_text(txt)
    print('PASS classification, overrides, split, fuel, wrap, flags, contact without damage, pits, delta, recorder and I/O errors')
    rt,fx=vm()
    garage=rt.eval('require("garage")')
    if (ROOT/'docs/garage.csv').is_file() and (ROOT/'src/CorsaHUD/garage.lua').is_file():
        allcars=read(ROOT/'docs/garage.csv')
        assert len(allcars)==len(list(garage.items()))
        for r in allcars:assert garage[r['id']]==r['profile']
    else:
        assert garage['ks_praga_r1']=='GT3' and garage['mercedes_sls_gt3']=='GT3'
    print('PASS',len(list(garage.items())),'garage records')
def read(p):
    with p.open(encoding='utf-8-sig') as f:return list(csv.DictReader(f))
def replay(e,out=None):
    history={r['run']:r for r in read(e/'live/car-config.csv')}
    used=[]
    for r in read(e/'live/runs.csv'):
        k=r['run']
        if not r['capture_rows']:continue
        rt,obj=vm('replay.lua')
        cfg=history[k]
        with zipfile.ZipFile(e/'live'/(k+'-samples.zip')) as z:
            meta,=csv.DictReader(z.read('context.tsv').decode().splitlines(),delimiter='\t')
            rt.globals().replayBegin(r['car'],r['track'],r['layout'],float(meta['lengthM']),meta['spline']=='1',
                int(r['grid']),float(cfg['handbrake_torque']),float(cfg['engine_limiter']),float(cfg['autoshift_up']),1)
            for f in sorted(z.namelist()):
                if f.startswith('p'):info=dict(rt.globals().replayBlock(z.read(f).decode()).items())
        assert info['count']==int(r['capture_rows']) and info['active']>0
        if k=='tcr1':assert info['wear']==0 and info['noGain']>=1
        if k in ('sf70','spaB1'):assert info['hybrid']>0 and info['drs']>0
        if k=='gt3race':assert info['mode']=='Race'
        if k=='drift1':assert info['profile']=='Drift'
        used.append(dict(run=k,**info))
    print('PASS',len(used),'archives and',sum(a['count'] for a in used),'rows through normalized state')
    if out:
        with P(out).open('w',encoding='utf-8',newline='') as f:
            writer=csv.DictWriter(f,fieldnames=['run']+sorted(set(used[0])-{'run'}))
            writer.writeheader();writer.writerows(used)
if __name__=='__main__':
    arg=argparse.ArgumentParser()
    arg.add_argument('--samples',type=P)
    arg.add_argument('--audit',type=P,default=ROOT.parent/'evidence')
    arg.add_argument('--save',type=P)
    a=arg.parse_args()
    basic(a.samples)
    for case in ('setup','monza_fixes','monza_220','monza_230','monza_240','orders','refuel','practice','team','race_fuel','stints','review','engineer','gmeter'):
        print(vm(case+'.lua')[1])
    rt,_=vm("draw.lua")
    print("PASS %d geometry cases and %d simulated draws" % rt.globals().testDraw())
    rt,_=vm("draw.lua",True)
    print("PASS fallback %d geometry cases and %d simulated draws" % rt.globals().testDraw())
    if (a.audit/'live/runs.csv').is_file():replay(a.audit,a.save)
    else:print('Audit data not supplied. Only fixture tests ran.')

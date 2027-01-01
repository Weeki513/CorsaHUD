"""Keep a playable personal record when an old recorder had no driver library.

Older CHUD files have X/Z but no height. Use the HUD's ground-following X
codec. No invented Y, tyre setup or engineering samples in the live library.
"""
import hashlib
import json
import math
from pathlib import Path
import re
import tempfile
from collections import Counter, defaultdict
from itertools import groupby

import studio_data as data

LINE = re.compile(r'line-[0-9a-f]{32}\.json\Z')


def delta(out, d):
    n=2*d if d>=0 else -2*d-1
    while n>=28:
        out.append(63+n%28)
        n//=28
    out.append(35+n)


def geometry(rows, ms):
    """Match ch_trail.decode, ch_trail.events and ch_reference.unpack."""
    trail,trace=bytearray(b'X'),bytearray()
    pos=[0,0,0]
    step=[0,0,0]
    first=rows[0]
    x,z=first.get('posX'),first.get('posZ')
    if None in (x,z) or first.get('lapMs',999)>130 or first['progress']>.015:
        return
    last=first['row']-1
    brake,edges=False,[]
    p0=t0=prev=slope=next_t=n=0
    for r in rows:
        t,p,xx,zz=r.get('lapMs'),r['progress'],r.get('posX'),r.get('posZ')
        if (None in (t,xx,zz) or r['row']!=last+1 or not 0<=t-t0<=350 or
                not -.002<=p-p0<=.055 or p>1 or r.get('compound')!=first.get('compound') or
                (r.get('gain') or 0)>.001 or (xx-x)**2+(zz-z)**2>(2+(t-t0)*.19)**2):
            return
        last=r['row']
        value=r.get('brake')
        if edges is not None:
            if value is None or not 0<=value<=1 or len(edges)>=512:
                edges=None
            elif (value>=(.025 if brake else .055))!=brake:
                brake=not brake
                edges.append(str(int(t+.5)))
        while next_t<=t:
            u=(next_t-t0)/(t-t0) if t!=t0 else 1
            for j,y in enumerate((x+(xx-x)*u,0,z+(zz-z)*u)):
                cell=math.floor(y*100+.5)
                v=cell-pos[j]
                if next_t and abs(v)>2200:
                    return
                delta(trail,v-step[j])
                pos[j],step[j]=cell,v
            next_t+=100
            if len(trail)>76000:
                return
        while n<1500 and (n+1)/1500<=p and p>p0:
            n+=1
            q=math.floor(t0+(t-t0)*(n/1500-p0)/(p-p0)+.5)
            if q<prev or q>ms:
                return
            delta(trace,q-prev-slope)
            slope,prev=q-prev,q
        t0,p0,x,z=t,p,xx,zz
    if not .965<=p0<1 or not 0<=ms-t0<=260:
        return
    for i in range(n+1,1501):
        q=math.floor(t0+(ms-t0)*(i/1500-p0)/(1-p0)+.5)
        delta(trace,q-prev-slope)
        slope,prev=q-prev,q
    if prev!=ms:
        return
    return dict(trail=trail.decode('ascii'),trace=trace.decode('ascii'),
                braking=','.join(edges) if edges is not None else None)


def group(s,b):
    return [s['car'],s['track'],s['layout'],s['patch'],s['physics'],round(s['length']),
            b['tyre'],b.get('code') or '',math.floor((b.get('temp') or 0)/5),
            math.floor((b.get('wet') or 0)*8),b.get('wearRate'),b.get('fuelRate')]


def native(root):
    winners={}
    base=root/'history'
    if not data.safe_folder(base):
        return winners
    for f in base.glob('driver-*.json'):
        if not data.safe_file(f,131072):
            continue
        try:
            d=json.loads(f.read_bytes())
            car,track,layout,patch,phys,length=d['key'].split('\t')
            session=dict(car=car,track=track,layout=layout,patch=patch,physics=phys,length=float(length))
            for b in d['laps']:
                if b.get('trail') and b.get('trace') and not b.get('sensorOnly') and not b.get('changed'):
                    k=tuple(group(session,b))
                    winners[k]=min(winners.get(k,math.inf),b['ms'])
        except (OSError,TypeError,AttributeError,KeyError,ValueError):
            continue
    return winners


def keep(root, session, lap, rows, meta, winners):
    k=group(session,lap)
    if winners.get(tuple(k),math.inf)<=lap['ms']:
        return
    key=hashlib.sha256(json.dumps(k,separators=(',',':')).encode()).hexdigest()[:32]
    base=root/'history'
    folder=base/'records'
    for d in (base,folder):
        if d.is_symlink():
            raise ValueError('record path')
        d.mkdir(mode=0o700,exist_ok=True)
    target=folder/('line-'+key+'.json')
    if target.is_symlink():
        raise ValueError('record link')
    if target.exists():
        if not data.safe_file(target,131072):
            raise ValueError('foreign record')
        old=json.loads(target.read_bytes())
        if old.get('format')!='CHPR1' or old.get('group')!=k:
            raise ValueError('record collision')
        if old['lap']['ms']<=lap['ms']:
            return
    g=geometry(rows,lap['ms'])
    if not g:
        return
    b={name:lap.get(name) for name in ('tyre','ms','temp','air','wet','grip','fuel','fuelRate','wearRate')}
    b.update(g,key=session['id'],lap=lap['num']-1,segment=lap['seg'],code=lap.get('code') or '',
             setup=meta.get('setup') or '')
    clean={name:session[name] for name in ('car','track','layout','patch','physics','length','offset')}
    record=dict(format='CHPR1',group=k,session=clean,lap={n:v for n,v in b.items() if v is not None})
    body=json.dumps(record,ensure_ascii=False,allow_nan=False,separators=(',',':')).encode()
    if len(body)>131072:
        raise ValueError('record too large')
    with tempfile.TemporaryDirectory(dir=folder,prefix='.record-') as tmp:
        path=Path(tmp)/'line.json'
        path.write_bytes(body)
        path.chmod(0o600)
        if json.loads(path.read_bytes())!=record:
            raise ValueError('record verification')
        path.replace(target)
    if target.read_bytes()!=body:
        raise ValueError('record write')


def preserve(root, files, winners):
    sources={(p.suffix,int(h[12])):(p,h) for p,_,h in files if p.suffix in data.TYPES and h[9]=='DRIVER'}
    if not sources:
        return
    meta=next((h for p,h in sources.values() if p.suffix=='.ch2'),next(iter(sources.values()))[1])
    session=data.metadata(meta)
    session['setups']=[]
    drive,ext,_,_=data.read(sources,Counter(broken=0))
    sensors=defaultdict(list)
    for r in ext:
        sensors[(r['segment'],r['lap'])].append(r)
    previous=None
    for key,grouping in groupby(drive,key=lambda r:(r['segment'],r['lap'])):
        current=list(grouping)
        if previous and previous[0]==(key[0],key[1]-1):
            chunks=previous[1]
            eng=sensors[previous[0]]
            lap=data.lap(session,chunks,eng,current[:30])
            if (lap['status']=='clean' and not lap['compromised'] and not lap['traffic']
                    and lap.get('tyre') is not None and 10000<=lap['ms']<=1800000):
                keep(root,session,lap,chunks,eng[0] if eng else {},winners)
        previous=key,current


def retained(root):
    """Overview references and the archive drawer never embed ghost coordinates."""
    base=root/'history'
    if not data.safe_folder(base):
        return []
    items={}

    def add(s,b,raw):
        setup={k:data.num(v) for item in raw.split(';') if '=' in item
               for k,v in [item.split('=',1)] if re.fullmatch(r'[A-Za-z0-9_-]{1,64}',k)
               and data.num(v) is not None}
        for w,v in zip(('LF','RF','LR','RR'),b.get('psi') or []):
            if data.num(v) is not None:
                setup['PRESSURE_'+w]=v
        for k,n in (('COMPOUND','tyre'),('TRACTION_CONTROL','tc'),('ABS','abs'),('FRONT_BIAS','bias')):
            if data.num(b.get(n)) is not None:
                setup[k]=b[n]
        meta=dict(car=s['car'],track=s['track'],layout=s['layout'],patch=s['patch'],
                  physics=s['physics'],length=s.get('length'))
        env={k:data.num(b.get(k)) for k in ('tyre','air','temp','grip','wet','fuelRate','wearRate','ballast','restrictor')}
        env['code']=data.label(b.get('code'),40)
        item=dict(s=meta,settings=setup,**env)
        if b.get('trail') and b.get('trace') and data.num(b.get('ms')) and data.RUN.fullmatch(b.get('key','')):
            item.update(ms=int(b['ms']),date=int(b['key'].split('-')[1]))
        if not (setup or item.get('ms')):
            return
        key=(meta['car'],meta['track'],meta['layout'],meta['patch'],meta['physics'],
             tuple(sorted(setup.items())),env['code'],env['temp'],env['air'],env['wet'],env['grip'])
        if key not in items or item.get('ms',math.inf)<items[key].get('ms',math.inf):
            items[key]=item
    for f in sorted(base.glob('driver-*.json')):
        if not data.safe_file(f,131072):
            continue
        try:
            doc=json.loads(f.read_bytes())
            car,track,layout,patch,physics,length=doc['key'].split('\t')
            s=dict(car=car,track=track,layout=layout,patch=patch,physics=physics,length=data.num(length))
            for b in doc['laps']:
                if not b.get('sensorOnly') and not b.get('changed') and b.get('trail') and b.get('trace'):
                    add(s,b,doc['setups'][b['setup']-1])
        except (OSError,ValueError,KeyError,TypeError,AttributeError,IndexError):
            continue
    folder=base/'records'
    if data.safe_folder(folder):
        for f in sorted(folder.glob('line-*.json')):
            if not LINE.fullmatch(f.name) or not data.safe_file(f,131072):
                continue
            try:
                d=json.loads(f.read_bytes())
                if d.get('format')=='CHPR1':
                    add(d['session'],d['lap'],d['lap'].get('setup',''))
            except (OSError,ValueError,KeyError,TypeError,AttributeError):
                continue
    folder=base/'setups'
    if data.safe_folder(folder):
        for f in sorted(folder.glob('cfg-*.tsv')):
            if not data.safe_file(f,65536):
                continue
            try:
                v=f.read_text(encoding='utf-8').rstrip('\n').split('\t')
                if len(v)!=16 or v[:2]!=['#CHSETUP','1']:
                    continue
                s=dict(zip(('car','track','layout','patch','physics'),v[2:7]))
                b=dict(zip(('tyre','code','air','temp','grip','wet','fuelRate','wearRate'),v[7:15]))
                b['tyre']=data.num(b['tyre'])
                add(s,b,v[-1])
            except (OSError,ValueError,KeyError,TypeError,AttributeError):
                continue
    budget=2**21
    result=[]
    for item in sorted(items.values(),key=lambda x:(x['s']['track'],x['s']['car'],x.get('ms',math.inf),-x.get('date',0))):
        budget-=len(json.dumps(item).encode())+64
        if budget<0:
            break
        result.append(item)
    return result

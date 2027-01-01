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


def forces(rows):
    """Optional 20 Hz G pairs, encoded exactly like ch_gdata.lua."""
    out = bytearray(b'F')
    at = 0
    prior = x0 = y0 = None
    good = False
    for row in rows:
        t, x, y = row['lapMs'], row.get('gLat'), row.get('gLong')
        if not 0 <= t <= 1800000:
            return
        while at <= t:
            lat = lon = None
            if at == t or (prior is None and t <= 70):
                lat, lon = x, y
            elif None not in (x0,y0,x,y) and 0 < t-prior <= 250:
                w = (at-prior)/(t-prior)
                lat, lon = x0+(x-x0)*w, y0+(y-y0)*w
            if None in (lat,lon) or not (-8<=lat<=8 and -8<=lon<=8):
                out.extend(b'~~~')
            else:
                q = (math.floor(lat*50+.5)+400)*801 + math.floor(lon*50+.5)+400
                out.extend((35+q//8100, 35+q//90%90, 35+q%90))
                good = True
            at += 50
        prior, x0, y0 = t, x, y
    return out.decode('ascii') if good else None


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
    return dict(trail=trail.decode('ascii'),trace=trace.decode('ascii'),forces=forces(rows),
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
    if len(body)>131072 and record['lap'].pop('forces',None):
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


def differences(text, axes):
    """Read the bounded second differences used by ch_reference and ch_trail."""
    pos = [0]*axes
    step = [0]*axes
    u = k = 0
    m = 1
    for ch in text:
        b = ord(ch)-35
        if not 0 <= b < 56 or m > 28**6:
            raise ValueError('ghost data')
        u += b%28*m
        if b >= 28:
            m *= 28
            continue
        step[k] += -(u+1)//2 if u%2 else u//2
        pos[k] += step[k]
        if abs(pos[k]) > 100000000:
            raise ValueError('ghost bounds')
        yield pos[k]
        k = (k+1)%axes
        u, m = 0, 1
    if k or m != 1:
        raise ValueError('incomplete ghost')


def projected(trail, ms):
    """Fit acceleration in the plane of an older line, as in ch_gdata.estimate."""
    hz = {'X':10, 'Y':10, 'Z':30, 'V':15}.get(trail[:1])
    if not hz or len(trail)>76016:
        return
    raw = list(differences(trail[1:],3))
    n = len(raw)//3
    if not 0 <= ms-(n-1)*1000/hz <= 260+1000/hz:
        return
    x,z = raw[0::3],raw[2::3]
    h = math.floor(.3*hz+.5)
    if n < 2*h+1:
        return
    mx = h*(h+1)/3
    s1 = (2*h+1)*mx
    s2 = s1*((3*h*h+3*h-1)/5-mx)
    weights = [(k,k*k-mx) for k in range(-h,h+1)]
    rows=[]
    for t in range(0,ms+1,50):
        j = max(h,min(n-h-1,math.floor(t*hz/1000+.5)))
        dx=dz=xx=zz=0
        for k,w in weights:
            dx += x[j+k]*k
            dz += z[j+k]*k
            xx += x[j+k]*w
            zz += z[j+k]*w
        ax,az = .02*xx*hz*hz/s2,.02*zz*hz*hz/s2
        shift = t*.001-j/hz
        vx,vz = .01*dx*hz/s1+ax*shift,.01*dz*hz/s1+az*shift
        speed = math.hypot(vx,vz)
        r = dict(lapMs=t)
        if 2 <= speed <= 185 and ax*ax+az*az<=10000 and t*hz<=(n-1)*1000:
            r.update(gLat=(vx*az-vz*ax)/(9.80665*speed),gLong=(vx*ax+vz*az)/(9.80665*speed))
        rows.append(r)
    return forces(rows)


def g_reference(b):
    """Only the progress clock and G pair stream, never ghost coordinates."""
    ms = data.num(b.get('ms'))
    if ms is None or not 10000<=ms<=1800000 or int(ms)!=ms:
        return
    ms=int(ms)
    times=b.get('trace')
    if isinstance(times,str) and 1500<=len(times)<=7500:
        times=list(differences(times,1))
    if not isinstance(times,list) or len(times) not in (200,1500) or times[-1]!=ms:
        return
    prev=0
    for t in times:
        if not isinstance(t,(int,float)) or not prev<=t<=ms:
            return
        prev=t
    series=b.get('forces')
    if (isinstance(series,str) and series.startswith('F') and len(series)%3==1
            and 0<=ms-((len(series)-4)//3)*50<311 and re.fullmatch(r'F[#-|~]+',series)):
        return dict(times=times, pairs=series, estimate=False)
    if isinstance(b.get('trail'),str):
        series=projected(b['trail'],ms)
        if series:
            return dict(times=times, pairs=series, estimate=True)


def retained(root):
    """Overview references and the archive drawer never embed ghost coordinates."""
    base=root/'history'
    if not data.safe_folder(base):
        return []
    items={}
    references={}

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
            if item.get('ms'):
                references[key]=(b,s.get('offset'))
    for f in sorted(base.glob('driver-*.json')):
        if not data.safe_file(f,131072):
            continue
        try:
            doc=json.loads(f.read_bytes())
            car,track,layout,patch,physics,length=doc['key'].split('\t')
            s=dict(car=car,track=track,layout=layout,patch=patch,physics=physics,length=data.num(length),offset=data.num(doc.get('line')))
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
    # Give compact G pairs a separate budget so no saved configuration gets
    # displaced. Prefer each car's quickest records. Keep old formats readable.
    remaining=2**21
    included={id(item) for item in result}
    for key,item in sorted(items.items(),key=lambda kv:kv[1].get('ms',math.inf)):
        if remaining<1024:
            break
        if id(item) not in included or key not in references or not item.get('ms'):
            continue
        lap,offset=references[key]
        try:
            ref=g_reference(lap)
            if ref:
                ref['offset']=data.num(offset)
                size=len(json.dumps(ref,ensure_ascii=True))
                if size<=remaining:
                    item['gRef']=ref
                    remaining-=size
        except (ValueError,TypeError,OverflowError):
            continue
    return result

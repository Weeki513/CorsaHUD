"""Stream one offline session to a text-only ZIP. No game files or other runs."""
import base64
import gzip
import json
import os
import struct
import re
import time
import tempfile
import zipfile
from pathlib import Path

import studio_data as data
import studio_storage as store

FRAME = struct.Struct('<IHBB')
CAR = struct.Struct('<BHbHbHbhHBBBHB')
COLUMNS = (b'segment,stamp_ms,kind,car_id,x_cm,y_cm,z_cm,yaw_rad_x10000,speed_kmh_x10,'
           b'gas_254,brake_254,gear,pit_lane,pit_box,lap_valid,laps_completed,position\n')
HELP = """CorsaHUD · локальный разбор одного заезда
Начни с session.json. Там условия, настройки, круги, события, заказы инженера и качество записи.
В поле laps номер круга начинается с 1, setup — индекс в setups с нуля. Время круга ms в миллисекундах.
driver.tsv — входы пилота и движение. engineering.tsv — телеметрия машины и шин.
В новых записях gLat и gLong — ускорения в G. Положительные направления — вправо и вперёд соответственно.
review.tsv — компактная запись предыдущих версий. Сопоставляй потоки по segment и row.
setup_changes.json — исходные значения параметров игры при изменении настроек.
В trajectories.csv одна строка на машину и момент игры. Связь с пилотом по segment и stamp_ms (stampMs).
Время относится к сессии симулятора. Не соединяй сегменты через паузы, перезапуски и перемещения в боксы.
kind 0 — всё доступное поле до 20 Гц. kind 1 — дополнительные точки рядом с игроком до 60 Гц суммарно.
car_id 0 — игрок. Индексы grid.json и results.json начинаются с 0, положение в гонке — с 1.
x_cm, y_cm, z_cm — мировые координаты в см, высота по Y. yaw_rad_x10000 — atan2(look.x, look.z) × 10000.
Скорость в десятых км/ч. Педали от 0 до 254, передача -1 — задняя, 0 — нейтраль.
laps_completed — число завершённых кругов. Пустые ячейки и null — нет измерения. Координаты не достраивались.
В grid.json перечислены участники, наблюдаемые завершения кругов, отрезки и пропуски записи.
Последняя замеченная позиция может отличаться от официального результата. При наличии results.json используй его.
В results.json raceResult — car_id в порядке финиша, laps[].lap с нуля, time и sectors в мс.
Из архива старых версий доступны только сохранённые потоки. Сводка Studio не заменяет отсутствующие измерения.
"""


def encode(obj):
    return json.dumps(obj, ensure_ascii=False, allow_nan=False, separators=(',', ':')).encode()


def number(value):
    n = data.num(value)
    return n if type(n) in (float, int) else None


def packet(path, key, part):
    if not data.safe_file(path, 2**20):
        raise ValueError('packet')
    header, sep, buf = path.read_bytes().partition(b'\n#data\n')
    if not sep or len(header)>512*1024:
        raise ValueError('missing grid')
    lines = header.decode('utf-8-sig').splitlines()
    meta = lines[0].split('\t')
    if len(meta)!=7 or meta[:4]!=['#CHFIELD','1',key,str(part)]:
        raise ValueError('wrong session')
    frames, size, slots = map(int, meta[4:])
    if len(buf)!=size or not 1<=frames<=4096 or not 1<=slots<=255:
        raise ValueError('truncated')
    drivers, states = {}, []
    for line in lines[1:]:
        a=line.split('\t')
        if a[0]=='#car' and len(a)==6 and 0<=int(a[1])<slots:
            i=int(a[1])
            drivers[i]=dict(id=i,name=data.label(a[2]),model=data.label(a[3]),
                            title=data.label(a[4]),skin=data.label(a[5]))
        elif a[0]=='#state' and len(a)==8 and 0<=int(a[3])<slots:
            states.append(dict(zip(('segment','stampMs','id','lapsCompleted','compound',
                                    'previousLapMs','previousLapValid'), map(number, a[1:]))))
        else:
            raise ValueError('driver header')
    offset=0
    offsets=[]
    for _ in range(frames):
        stamp, seg, kind, count = FRAME.unpack_from(buf,offset)
        offset+=FRAME.size
        if kind>1 or not 1<=count<=slots or seg==0 or offset+count*CAR.size>size:
            raise ValueError('frame')
        ids=buf[offset:offset+count*CAR.size:CAR.size]
        if ids[0]!=0 or len(set(ids))!=count or any(i not in drivers for i in ids):
            raise ValueError('roster')
        offsets.append((seg, stamp, kind, offset, count))
        offset+=count*CAR.size
    if offset!=size:
        raise ValueError('tail')
    return slots, drivers, states, buf, offsets


def trajectories(z, session, chunks):
    key=session['id']
    grid=dict(expected=int(session.get('grid') or 0),fullHz=20,nearHz=60,radiusMetres=18,
              samples=0,fullFrames=0,nearFrames=0,badParts=[],missingParts=0,states=[])
    roster, segments, previous = {}, {}, {}
    previous_part=0
    with z.open('trajectories.csv','w',force_zip64=True) as out:
        out.write(COLUMNS)
        for part, path in chunks:
            grid['missingParts']+=max(0,part-previous_part-1)
            previous_part=part
            try:
                slots, cars, states, buf, offsets=packet(path,key,part)
            except (OSError, ValueError, IndexError, struct.error):
                grid['badParts'].append(part)
                continue
            grid['expected']=max(slots,grid['expected'])
            grid['states'].extend(states)
            for i,d in cars.items():
                roster.setdefault(i,dict(d,samples=0,fullFrames=0,longestGapMs=0))
            lines=[]
            for seg,t,kind,offset,count in offsets:
                span=segments.setdefault(seg,dict(segment=seg,startMs=t,endMs=t,longestGapMs=0,
                                                    gapsOver150Ms=0,missingCarsFrames=0,frames=0))
                span['endMs']=t
                if kind:
                    grid['nearFrames']+=1
                else:
                    span['frames']+=1
                    span['missingCarsFrames']+=int(count<slots)
                    if seg in previous:
                        gap=t-previous[seg]
                        span['longestGapMs']=max(gap,span['longestGapMs'])
                        span['gapsOver150Ms']+=int(gap>150)
                    previous[seg]=t
                    grid['fullFrames']+=1
                grid['samples']+=count
                for _ in range(count):
                    i,x,hx,y,hy,zz,hz,yaw,speed,gas,brake,flags,lap,pos=CAR.unpack_from(buf,offset)
                    offset+=CAR.size
                    r=roster[i]
                    if r.get('lastSegment')==seg:
                        r['longestGapMs']=max(r['longestGapMs'],t-r['lastMs'])
                    if not r['samples']:
                        r['firstSegment']=seg
                        r['firstMs']=t
                    r['samples']+=1
                    r['fullFrames']+=1-kind
                    r['lastSegment']=seg
                    r['lastMs']=t
                    r['lastPosition']=pos or None
                    lines.append('%d,%d,%d,%d,%d,%d,%d,%s,%s,%s,%s,%s,%d,%d,%s,%s,%s\n'%(
                        seg,t,kind,i,x+(hx<<16),y+(hy<<16),zz+(hz<<16),
                        '' if yaw==-32768 else yaw,'' if speed==65535 else speed,
                        '' if gas==255 else gas,'' if brake==255 else brake,
                        '' if flags&15==15 else (flags&15)-1,(flags>>4)&1,(flags>>5)&1,
                        ('',1,0,'')[flags>>6],'' if lap==65535 else lap,pos or ''))
            out.write(''.join(lines).encode('ascii'))
    grid['drivers']=[roster[i] for i in sorted(roster) if roster[i]['samples']]
    grid['segments']=list(segments.values())
    grid['partial']=bool(grid['badParts'] or grid['missingParts'] or len(grid['drivers'])<grid['expected']
                         or any(v['gapsOver150Ms'] or v['missingCarsFrames'] for v in segments.values()))
    if segments:
        first, last=next(iter(segments.values())),list(segments.values())[-1]
        if ((session.get('start') is not None and first['startMs']>session['start']+150) or
            (session.get('end') is not None and last['endMs']<session['end']-150)):
            grid['partial']=True
    z.writestr('grid.json',encode(grid))
    return grid


def official(root, s, end):
    """AC overwrites this file, so require independent evidence of this exact race."""
    folder=root.parent/'out'
    path=folder/'race_out.json'
    if s.get('mode')!=3 or not data.safe_folder(folder) or not data.safe_file(path,16*1024*1024):
        return
    if abs(path.stat().st_mtime-end)>300:
        return
    try:
        doc=json.loads(path.read_bytes().decode('utf-8-sig'))
        players=doc['players']
        track=doc['track']
        if (track not in (s['track'],s['track']+'-'+s['layout'],s['track']+'/'+s['layout'])
                or not players or players[0]['car']!=s['car'] or len(players)!=s.get('grid')):
            return
        laps={(b['num']-1, b['ms']) for b in s['laps'] if b.get('ms')}
        for race in doc['sessions']:
            if race.get('type')!=3:
                continue
            times={(r['lap'],r['time']) for r in race['laps'] if r.get('car')==0}
            if not times or len(times & laps)<min(2,len(times)):
                continue
            if sorted(race['raceResult'])!=list(range(len(players))):
                continue
            out=dict(track=track,players=[{k:data.label(p.get(k)) for k in ('name','car','skin')} for p in players])
            for k in ('lapsCount','duration','lapstotal','raceResult'):
                out[k]=race.get(k)
            for k, names in (('laps',('lap','car','sectors','time','cuts','tyre')),('bestLaps',('car','time','lap'))):
                out[k]=[{n:r.get(n) for n in names} for r in race.get(k,[])]
            return out
    except (KeyError, TypeError, AttributeError, ValueError, IndexError, OSError):
        return


def driver_files(z, files):
    changes, counts, bad = [], {}, 0
    for ext,name in (('.tsv','driver.tsv'),('.ch2','engineering.tsv'),('.rev','review.tsv')):
        previous_setup=None
        heading=None
        stream=None
        try:
            for (kind,part),(p,meta) in sorted(files.items()):
                if kind!=ext:
                    continue
                try:
                    if not data.safe_file(p,2**20):
                        raise ValueError('file')
                    rows=p.read_bytes().decode('utf-8-sig').splitlines()
                    if len(rows)<3 or rows[0].split('\t')!=meta or not rows[1].startswith('row\tsegment\tstampMs\t'):
                        raise ValueError('rotated')
                    header=rows[1]
                    measurements=[]
                    updates=[]
                    width=header.count('\t')
                    for line in rows[2:-1]:
                        if line.startswith('#setup\t'):
                            _,row,setup=line.split('\t',2)
                            if setup and setup!=previous_setup:
                                values={k:number(v) for item in setup.split(';') if '=' in item
                                        for k,v in [item.split('=',1)] if k and number(v) is not None}
                                if values:
                                    updates.append(dict(row=int(row),settings=values,source=name))
                                previous_setup=setup
                        elif not line.startswith('#note\t'):
                            if line.count('\t')!=width or not line[:1].isdigit():
                                raise ValueError('width')
                            measurements.append(line)
                    if rows[-1]!='#end\t'+str(len(measurements)) or heading and header!=heading:
                        raise ValueError('end')
                except (OSError, IndexError, ValueError):
                    bad+=1
                    previous_setup=None
                    continue
                changes.extend(updates)
                if not measurements:
                    continue
                if stream is None:
                    stream=z.open(name,'w',force_zip64=True)
                    heading=header
                    stream.write((heading+'\n').encode())
                stream.write(('\n'.join(measurements)+'\n').encode())
                counts[name]=counts.get(name,0)+len(measurements)
        finally:
            if stream is not None:
                stream.close()
    if changes:
        z.writestr('setup_changes.json',encode(changes))
    return counts,bad


def write_zip(path, s, files, chunks, results, expires):
    summary={k:v for k,v in s.items() if k not in ('data','sig','download')}
    summary.update(formatVersion=1,expiresAt=expires)
    with zipfile.ZipFile(path,'w',compression=zipfile.ZIP_DEFLATED,compresslevel=2) as z:
        z.writestr('CorsaHUD.txt',store.marker(s['id']))
        z.writestr('README.txt',HELP.encode())
        counts,bad=driver_files(z,files)
        summary['sourceRows']=counts
        summary['unreadableDriverParts']=bad
        if results:
            z.writestr('results.json',encode(results))
        grid=trajectories(z,s,chunks) if chunks else {}
        cars=len(grid.get('drivers',[]))
        summary['field']=dict(captured=cars,expected=grid.get('expected') or s.get('grid'),
                              partial=grid.get('partial',False),samples=grid.get('samples',0))
        summary['hasOfficialResults']=bool(results)
        if s.get('data') and (s.get('cachedOnly') or not counts):
            saved=json.loads(gzip.decompress(base64.b64decode(s['data'])))
            saved.update(trace=data.CHANNELS,channels=data.ENGINEERING)
            z.writestr('studio.json',encode(saved))
        z.writestr('session.json',encode(summary))
    return dict(cars=cars,samples=grid.get('samples',0),partial=bool(grid.get('partial') or bad),
                results=bool(results),expires=expires,size=path.stat().st_size)


def prepare(root, out, s, files, prior, end):
    key=s['id']
    when=time.strftime('%Y-%m-%d_%H-%M',time.localtime(s['date']))
    track=re.sub('[^A-Za-z0-9_-]','_',s['track'])[:42]
    car=re.sub('[^A-Za-z0-9_-]','_',s['car'])[:54]
    target=out/f'CorsaHUD-{when}_{track}_{car}_{key}.zip'
    if target.is_symlink() or target.exists() and not store.owned_zip(target,key):
        raise ValueError('foreign archive')
    chunks=store.grid_files(root,key)
    token=store.fingerprint(s,chunks)
    cached=(prior or {}).get('download',{})
    results=official(root,s,end)
    if (s.get('sig') and cached.get('token')==token and cached.get('file')==target.name
            and (cached.get('results') or not results) and target.is_file()
            and target.stat().st_size==cached.get('size') and int(target.stat().st_mtime)==int(end)):
        return cached
    if target.exists() and not results:
        with zipfile.ZipFile(target) as old:
            if 'results.json' in old.namelist() and old.getinfo('results.json').file_size<=16*1024*1024:
                results=json.loads(old.read('results.json'))
    expires=int(end+store.TTL)
    with tempfile.TemporaryDirectory(dir=out,prefix='.zip-') as d:
        path=Path(d)/'session.zip'
        brief=write_zip(path,s,files,chunks,results,expires)
        path.chmod(0o600)
        os.utime(path,(end,end))
        brief['token']=token
        brief['file']=target.name
        if not store.owned_zip(path,key):
            raise ValueError('unverified export')
        path.replace(target)
    return brief

"""Offline CorsaHUD import. No inferences about approval or service from a plan."""
import configparser
import json
import math
import re
from collections import defaultdict
from pathlib import Path
from statistics import median

RUN = re.compile(r'ch-([0-9]{1,11})-([0-9]{1,6})\Z')
WHEELS = ('FL', 'FR', 'RL', 'RR')
BODY = ('damageFront', 'damageRear', 'damageLeft', 'damageRight')
DAMAGE = BODY + tuple(w+'_suspension' for w in WHEELS) + ('engineLife', 'gearbox')
ENV = {'temp': 'trackC', 'air': 'airC', 'grip': 'grip', 'wet': 'wet', 'rain': 'rain',
       'wind': 'windKmh', 'ballast': 'ballast', 'restrictor': 'restrictor',
       'fuelRate': 'fuelRate', 'wearRate': 'wearRate', 'tank': 'tank'}
TURNS = {
    'Prima Variante': 'Первая шикана', 'Curva Biassono': 'Курва Гранде',
    'Variante della Roggia': 'Роджа', 'Prima Curva di Lesmo': 'Лесмо 1',
    'Seconda Curva di Lesmo': 'Лесмо 2', 'Curva del Serraglio': 'Серральо',
    'Variante Ascari': 'Аскари', 'Curva Parabolica': 'Параболика',
    'La Source': 'Ла-Сурс', 'Eau Rouge': 'О Руж', 'Raidillon': 'Радийон',
    'Les Combes': 'Ле-Комб', 'Bruxelles': 'Брюссель', 'Double Gauche': 'Пуон',
    'Fagnes': 'Фань', 'Campus': 'Кампус', 'Courbe Paul Frere': 'Поль Фрер',
    'Blanchimont': 'Бланшимон',
}
TYPES = {'.tsv': ('#CHUD', '1'), '.ch2': ('#CHENG', '2'), '.rev': ('#CHREV', '1')}
CHANNELS = ('m ms speed gas brake steer gear rpm x z fuel abs tc valid pit drs charge gLat gLong').split()
ENGINEERING = ('time lap m speed fuel place set code pit flags penalty '
               'front rear left right suspFL suspFR suspRL suspRR life gearbox '
               'water oil segment').split() + [w+'_'+field for w in WHEELS
                                      for field in ('psi', 'surface', 'core', 'wear')]
NEEDED = set(('row segment stampMs lap lapMs progress speed gear rpm gas brake steer bias drs charge '
              'fuel compound valid pit previousMs previousValid sector tc abs hit gain posX posZ gLat gLong '
              'box tyreSet compoundCode prevMs prevValid place flags penalty wheelsOut lapCutsCount totalLaps cars '
              'contact impact trafficM tcAction absAction waterC oilC').split()) | set(ENV.values()) | set(DAMAGE)
NEEDED.update(w+'_'+field for w in WHEELS for field in
              'coldPSI psi targetPSI coreC insideC middleC outsideC loC hiC wear blown'.split())


def num(v):
    if v is None or v == '' or isinstance(v, bool):
        return None
    try:
        n = float(v)
        if abs(n) < 1e13:
            return int(n) if n.is_integer() else n
    except (TypeError, ValueError, OverflowError):
        pass


def rounded(x, places=2):
    if x is not None:
        y = round(x, places)
        return int(y) if int(y) == y else y


def pct(x):
    return rounded(x*100, 1) if x is not None else None


def med(values, digits=2):
    xs = [x for x in values if x is not None]
    return rounded(median(xs), digits) if xs else None


def label(x, length=96):
    return ' '.join(x.split())[:length] if isinstance(x, str) else ''


def safe_file(f, size):
    return not f.is_symlink() and f.is_file() and 0 < f.stat().st_size <= size


def safe_folder(f):
    return not f.is_symlink() and f.is_dir()


def product(path):
    # AC UI files can have unescaped line breaks in the description.
    if safe_file(path, 2_000_000):
        s = path.read_text('utf-8-sig', errors='replace')
        match = re.search(r'"name"\s*:\s*"((?:[^"\\]|\\.){1,150})"', s)
        if match:
            return label(match.group(1).replace('\\"', '"'))
    return ''


def names(session, game):
    car, track, layout = (session[k] for k in ('car', 'track', 'layout'))
    session['title'] = track.replace('_', ' ').title()
    session['model'] = car.replace('_', ' ').replace('ks ', '').title()
    session['sections'] = []
    if not game or any(not re.fullmatch(r'[\w .+-]+', k) or k in ('.', '..')
                       for k in (car, track, layout) if k):
        return
    base = Path(game)/'content'
    try:
        car_file = base/'cars'/car/'ui/ui_car.json'
        circuit = base/'tracks'/track
        ui = circuit/'ui'/layout/'ui_track.json'
        file = circuit/layout/'data/sections.ini'
        for p in (car_file, ui, file):
            p.resolve().relative_to(base.resolve())
        session['model'] = product(car_file) or session['model']
        session['title'] = product(ui) or session['title']
        if not safe_file(file, 256*1024):
            return
        cfg = configparser.ConfigParser(interpolation=None, strict=False, inline_comment_prefixes=(';', '#'))
        cfg.read_string(file.read_text('utf-8-sig', errors='replace'))
        length = session['length']
        for k in cfg.sections()[:192]:
            a, b = num(cfg[k].get('IN')), num(cfg[k].get('OUT'))
            name = label(cfg[k].get('TEXT'), 48)
            if a is None or b is None or not 0 <= a < b <= 1:
                continue
            if re.search(r'rettifilo|straight|pit lane|start.finish|retta\b', name, re.I):
                continue
            x, y = (a-session['offset'])*length, (b-session['offset'])*length
            if y < 0:
                x, y = x+length, y+length
            if 0 <= x < y <= length and y-x >= 12:
                session['sections'].append([round(x), round(y), TURNS.get(name, name)])
        session['sections'].sort()
    except (OSError, ValueError, RuntimeError, configparser.Error):
        return


def metadata(a):
    run = RUN.fullmatch(a[2])
    length, offset, mode, no = map(num, (a[7], a[8], a[10], a[12]))
    if not (run and label(a[3]) and label(a[4]) and length and 10 <= length <= 2e6
            and offset is not None and 0 <= offset <= 1 and isinstance(no, int) and no >= 1):
        raise ValueError('header')
    return dict(id=a[2], date=int(run[1]), car=label(a[3]), track=label(a[4]), layout=label(a[5]),
                profile=label(a[6]), length=rounded(length, 3), offset=offset, mode=mode,
                patch=label(a[11]), physics=label(a[13]) if len(a) > 13 else '')


def field_folder(f):
    if not RUN.fullmatch(f.name) or not safe_folder(f.parent) or not safe_folder(f):
        return False
    owner = f/'owner.txt'
    return safe_file(owner, 80) and owner.read_bytes()==('#CorsaHUD field 1\t'+f.name).encode()


def folders(root):
    tel = root/'telemetry'
    dirs = []
    if safe_folder(tel):
        dirs += [f for f in tel.iterdir() if RUN.fullmatch(f.name) and safe_folder(f)]
        d = tel/'recent'
        if safe_folder(d) and safe_file(d/'owner.txt', 64) and (d/'owner.txt').read_bytes().strip() == b'#CorsaHUD recent 1':
            dirs.append(d)
    rev = root/'history/review'
    if safe_folder(root/'history') and safe_folder(rev) and safe_file(rev/'owner.txt', 64):
        if (rev/'owner.txt').read_bytes().strip() == b'#CorsaHUD review 1':
            dirs.append(rev)
    field = root/'field'
    if safe_folder(field):
        dirs.extend(f for f in field.iterdir() if field_folder(f))
    return dirs


def collect(root, stats, include=()):
    """Index bounded chunks by recorder ID. Slot names have no time ordering."""
    runs = {}
    dirs = folders(root)
    rev = root/'history/review'
    imported=set()
    for folder in include:
        folder=Path(folder).expanduser().absolute()
        if not safe_folder(folder):
            raise ValueError('Импортировать можно только обычную папку телеметрии.')
        if folder not in dirs:
            dirs.append(folder)
            imported.add(folder)
    for folder in dirs:
        external=folder in imported
        for f in sorted(folder.iterdir()):
            if f.suffix not in TYPES or not (re.fullmatch(r'(?:slot-\d{4}|ch-\d+-\d+-\d+)', f.stem) or external and re.fullmatch(r'\d{1,9}', f.stem)):
                continue
            try:
                if not safe_file(f, 2**20):
                    raise ValueError('file')
                with f.open('rb') as src:
                    a = src.readline(2048).decode('utf-8-sig').rstrip('\r\n').split('\t')
                if len(a) < 13 or tuple(a[:2]) != TYPES[f.suffix]:
                    raise ValueError('type')
                if a[9] != 'DRIVER':
                    stats['ai'] += 1
                    continue
                if not external and folder.parent!=root/'field' and (folder == rev) != (f.suffix == '.rev'):
                    raise ValueError('location')
                if not external and folder.name not in ('recent', 'review') and a[2] != folder.name:
                    raise ValueError('run')
                m = metadata(a)
                s, files = runs.setdefault(m['id'], (m, {}))
                if any(m[k] != s[k] for k in ('car','track','layout','length','offset','mode','patch')):
                    raise ValueError('mixed')
                if m['physics']:
                    if s['physics'] and s['physics'] != m['physics']:
                        raise ValueError('physics')
                    s['physics'] = m['physics']
                key = (f.suffix, int(a[12]))
                if key in files:
                    if external and files[key][0].read_bytes()==f.read_bytes():
                        continue
                    raise ValueError('duplicate')
                if external:
                    stats['imported']+=1
                files[key] = (f, a)
            except (OSError, IndexError, ValueError):
                stats['broken'] += 1
    return runs


def chunk(f, expected):
    raw = f.read_bytes()
    if len(raw) > 2**20 or not raw.endswith(b'\n'):
        raise ValueError('truncated')
    lines = raw.decode('utf-8-sig').splitlines()
    if len(lines) < 3 or lines[0].split('\t') != expected:
        raise ValueError('rotated')
    header = lines[1].split('\t')
    if len(set(header)) != len(header) or not {'row','segment','lap','lapMs','stampMs','progress','valid','pit','speed'} <= set(header):
        raise ValueError('columns')
    cols = [(i,k) for i,k in enumerate(header) if k in NEEDED]
    rows, notes, setup = [], [], None
    for line in lines[2:-1]:
        if line.startswith('#setup\t'):
            setup = line.split('\t', 2)[2][:16384]
            continue
        cells = line.split('\t')
        if cells[0]=='#note' and f.suffix == '.rev':
            if len(cells) == 9 and cells[4] in ('approved','alternative','draft','offer','dismissed'):
                notes.append(dict(stage=cells[4], seg=num(cells[1]), at=num(cells[2]), lap=num(cells[3]),
                                  target=label(cells[5], 180), goal=num(cells[6]), date=num(cells[7]), mode=num(cells[8])))
            continue
        if len(cells) != len(header):
            raise ValueError('width')
        r = {k: (label(cells[i], 20) if k=='compoundCode' else num(cells[i])) for i,k in cols if cells[i]}
        if not all(isinstance(r.get(k), int) and 0 <= r[k] <= 1e9 for k in ('row','segment','lap')):
            raise ValueError('index')
        if (r.get('stampMs') is None or r.get('progress') is None or not 0 <= r['progress'] <= 1.001
                or r.get('valid') not in (0,1) or r.get('pit') not in (0,1)):
            raise ValueError('clock')
        if setup:
            r['setup'] = setup
        if f.suffix != '.tsv':
            r['previousValid'] = r.get('prevValid')
            r['previousMs'] = r.get('prevMs')
        rows.append(r)
    if lines[-1] != '#end\t'+str(len(rows)):
        raise ValueError('end')
    return rows, notes


def recorded_impact(row, driver):
    # Keep the raw contact for the timeline. Old compact records can only
    # distinguish a very shallow solo contact with an exact driver sample.
    if row.get('impact') in (0, 1):
        return bool(row['impact'])
    if not row.get('contact'):
        return False
    if not driver or row.get('cars') != 1 or any(
            row.get(k) is None or row[k] != driver.get(k)
            for k in ('segment', 'lap', 'stampMs', 'row')):
        return True
    return not (0 < (driver.get('hit') or 0) <= .003 and driver.get('gain') == 0)


def read(files, stats):
    drive, extended, compact, notes = {}, {}, {}, []
    dest = {'.tsv':drive, '.ch2':extended, '.rev':compact}
    for key, (path,a) in sorted(files.items()):
        try:
            rows, more = chunk(path,a)
        except (ValueError, OSError, IndexError):
            stats['broken'] += 1
            continue
        notes.extend(more)
        series = dest[key[0]]
        for r in rows:
            series.setdefault(r['row'],r)
    original = len(drive)
    for i, r in compact.items():
        extended.setdefault(i,r)
        if 'lapCutsCount' in r:
            extended[i]['lapCutsCount'] = r['lapCutsCount']
    for i, r in extended.items():
        r['impact'] = recorded_impact(r, drive.get(i))
        if i not in drive:
            fallback = r.copy()
            fallback.update(abs=r.get('absAction'),tc=r.get('tcAction'),fallback=True)
            drive[i] = fallback
    return ([drive[i] for i in sorted(drive)], [extended[i] for i in sorted(extended)],
            notes, [original,len(extended),len(compact)])


def orders(root):
    by_run = defaultdict(list)
    d = root/'pit'
    if not safe_folder(d):
        return by_run
    for f in d.glob('order-*.tsv'):
        m = re.fullmatch(r'order-(\d{10,18})-(\d{1,7})\.tsv', f.name)
        if not m or not safe_file(f,8192):
            continue
        try:
            a = f.read_text('utf-8').rstrip('\r\n').split('\t')
        except (OSError, ValueError):
            continue
        if len(a) == 9 and a[:2]==['#CHPIT','1'] and RUN.fullmatch(a[2]) and num(a[8]):
            by_run[a[2]].append(dict(token=m[1], rev=int(m[2]), stage=label(a[3],32), detail=label(a[4],260),
                                     target=label(a[5],180), goal=num(a[6]), date=num(a[8])))
    for v in by_run.values():
        v.sort(key=lambda r:(r['date'],r['token'],r['rev']))
    return by_run


def vector(a):
    return [num(a[i]) if isinstance(a, list) and i<len(a) else None for i in range(4)]


def setup_id(s, raw, row):
    if not raw or not isinstance(raw,str):
        return None
    settings = {}
    for item in raw.split(';')[:384]:
        name, _, value = item.partition('=')
        if name!='FUEL' and re.fullmatch('[A-Za-z0-9_-]{1,64}', name) and num(value) is not None:
            settings[name] = rounded(num(value), 4)
    if not settings:
        return None
    for i,w in enumerate(('LF','RF','LR','RR')):
        if row['cold'][i] is not None:
            settings['PRESSURE_'+w] = row['cold'][i]
    for key,item in (('TRACTION_CONTROL','tc'),('ABS','abs'),('FRONT_BIAS','bias'),('COMPOUND','tyre')):
        v = row.get(item)
        if v is not None:
            settings[key] = rounded(v, 2)
    if settings not in s['setups']:
        s['setups'].append(settings)
    return s['setups'].index(settings)


def history(root, stats):
    by_run, stops, physical, contexts = defaultdict(list), defaultdict(list), {}, {}
    folder = root/'history'
    if not safe_folder(folder):
        return by_run, stops, physical, contexts
    for path in sorted(folder.glob('*.json')):
        legacy = RUN.fullmatch(path.stem)
        if not legacy and not re.fullmatch(r'driver-\d+',path.stem):
            continue
        try:
            if not safe_file(path, 2**21):
                continue
            data = json.loads(path.read_bytes())
            if legacy:
                physical[path.stem] = label(data.get('physics'))
            else:
                car, track, layout, patch, physics, length = data['key'].split('\t')
                if not (num(length) and 10 < num(length) < 2e6):
                    continue
            for field, records in (('laps',by_run), ('stops',stops)):
                for row in data.get(field,[]):
                    if not isinstance(row,dict):
                        continue
                    key = path.stem if legacy else row.get('key','')
                    if not isinstance(key,str) or not RUN.fullmatch(key):
                        continue
                    if not legacy:
                        contexts[key] = dict(id=key, date=int(key.split('-')[1]), car=label(car),
                                             track=label(track), layout=label(layout), profile='', mode=None,
                                             patch=label(patch), offset=0, physics=label(physics), length=num(length))
                        if type(row.get('setup')) is int and 0 < row['setup'] <= len(data.get('setups',[])):
                            row['setup'] = data['setups'][row['setup']-1]
                    if field=='laps' and any(num(row.get(k)) is None for k in ('lap','segment','ms','start')):
                        continue
                    if field=='stops' and any(num(row.get(k)) is None for k in ('t','d','stand','time')):
                        continue
                    records[key].append(row)
        except (ValueError,KeyError,AttributeError,TypeError,OSError):
            stats['broken'] += 1
    return by_run, stops, physical, contexts


def surface(r,w):
    x = [r.get(w+'_'+f+'C') for f in ('inside','middle','outside')]
    return rounded(sum(x)/3, 1) if None not in x else None


def wheel_values(b, rows):
    for k,f in (('cold','coldPSI'), ('target','targetPSI'), ('lo','loC'), ('hi','hiC')):
        b[k] = [rounded(rows[0].get(w+'_'+f),2) if rows else None for w in WHEELS]
    b['wear'] = [pct(rows[-1].get(w+'_wear')) if rows else None for w in WHEELS]
    b['wear0'] = [pct(rows[0].get(w+'_wear')) if rows else None for w in WHEELS]
    for k,f in (('psi','psi'),('core','coreC'),('surface',None)):
        b[k] = [med((r.get(w+'_'+f) if f else surface(r,w) for r in rows if not r['pit']), 2) for w in WHEELS]


def environmental(b, r):
    for key, src in ENV.items():
        b[key] = rounded(r.get(src), 4)
    for key, src in (('code','compoundCode'),('set','tyreSet'),('tyre','compound'),('abs','abs'),('tc','tc')):
        b[key] = r.get(src)
    b['bias'] = rounded(r.get('bias'),2)


def trace(rows, length):
    out = []
    for r in rows:
        out.append([rounded(r['progress']*length), rounded(r.get('lapMs'),0), rounded(r.get('speed'),1),
                    pct(r.get('gas')), pct(r.get('brake')), rounded(r.get('steer'),1), r.get('gear'),
                    rounded(r.get('rpm'),0), rounded(r.get('posX')), rounded(r.get('posZ')),
                    rounded(r.get('fuel'),3), r.get('abs'), r.get('tc'), r['valid'], r['pit'],
                    r.get('drs'), pct(r.get('charge')), rounded(r.get('gLat'),3), rounded(r.get('gLong'),3)])
    return out


def bad_gap(a,b):
    return (b['segment']!=a['segment'] or b['stampMs']-a['stampMs']>600
            or b['stampMs']<a['stampMs']
            or (b['row']!=a['row']+1 and not (a.get('fallback') or b.get('fallback'))))


def activity(rows, name):
    den, applied = 0, 0
    pedal = 'brake' if name=='abs' else 'gas'
    for a,b in zip(rows,rows[1:]):
        if a.get(name) is not None and (a.get(pedal) or 0)>.1:
            dt=b['stampMs']-a['stampMs']
            if 0<dt<400:
                den+=dt
                if a[name]:
                    applied+=dt
    return pct(applied/den) if den else None


def lap(s, rows, ext, after):
    r, end = rows[0], rows[-1]
    length = s['length']
    next_row = after[0] if after else None
    seg, n = r['segment'], r['lap']
    b = dict(num=n+1, seg=seg, at=round(r['stampMs']), end=round(end['stampMs']),
             start=round(length*r['progress']), to=round(length*end['progress']), count=len(rows),
             low=sum(1 for z in rows if z.get('fallback')), fuel=rounded(r.get('fuel')),
             left=rounded(end.get('fuel')), peak=round(max((x.get('speed') or 0) for x in rows),1),
             absPct=activity(rows,'abs'), tcPct=activity(rows,'tc'))
    flags = set()
    if not (r['progress']<=.035 and (r.get('lapMs') is not None and r['lapMs']<=2400)
            and end['progress']>=.965 and next_row and next_row['segment']==seg and next_row['lap']==n+1
            and len(rows)>=12 and not bad_gap(end,next_row)):
        flags.add('partial')
    broken = []
    starts = []
    cuts = []
    pit = any(z['pit'] for z in rows)
    if pit:
        flags.add('pit')
    for i,current in enumerate(rows):
        if current.get('lapMs') is None:
            flags.add('partial')
        if not current['valid'] and (not i or rows[i-1]['valid']) and not current['pit']:
            cuts.append(round(current['progress']*length))
        if i==0:
            continue
        prior = rows[i-1]
        diff = current['progress']-prior['progress']
        if bad_gap(prior,current) or abs(diff)>.055 or (current.get('lapMs') or 0)<(prior.get('lapMs') or 0)-25:
            flags.add('gap')
            broken.append(i)
        if diff<-.002:
            flags.add('reverse')
        if current.get('sector') is not None and prior.get('sector') is not None and current['sector']==prior['sector']+1:
            if current.get('lapMs') is not None:
                starts.append([current['sector'],round(current['lapMs']),round(current['progress']*length)])
    b['splits'] = starts
    b['cuts'] = cuts
    # The invalidity tick can indicate something other than a cut. Keep each
    # increase in the simulator's per-lap counter separately. No guessing
    # after gaps or when a recording starts in the middle of a lap.
    b['cutMarks'] = [[round(v['progress']*length), round(v['stampMs'])]
                     for u,v in zip(ext,ext[1:]) if 'lapCutsCount' in u
                     and v.get('lapCutsCount',0)>u['lapCutsCount']
                     and 0<v['stampMs']-u['stampMs']<1250 and not v['pit']]
    if b['cutMarks']:
        flags.add('invalid')
    b['gaps'] = broken
    settled = next((x for x in after if x['stampMs']-next_row['stampMs']>=65 and
                    x['stampMs']-next_row['stampMs']<650 and x['lap']==n+1 and x['segment']==seg),None)
    ms = settled.get('previousMs') if settled else None
    if not (ms and 1000 < ms < 86400000 and end.get('lapMs') is not None and -30<=ms-end['lapMs']<=650
            and (next_row.get('lapMs') or 0)<1200):
        flags.add('partial')
        ms = None
    if not all(z['valid']==1 for z in rows) or (settled and settled.get('previousValid')==0):
        flags.add('invalid')
    if not settled or settled.get('previousValid') is None:
        flags.add('partial')
    if ext and any(z.get('tyreSet')!=ext[0].get('tyreSet') or z.get('compound')!=ext[0].get('compound')
                   or z.get('setup')!=ext[0].get('setup') for z in ext):
        flags.add('change')
    if any((z.get('penalty') or 0)>0 or (z.get('wheelsOut') or 0)>2 for z in ext):
        flags.add('invalid')
    if ms and 'partial' not in flags and abs(next_row['stampMs']-(next_row.get('lapMs') or 0)
                                           -r['stampMs']+(r.get('lapMs') or 0)-ms)>360:
        flags.add('gap')
    if 'partial' not in flags and any(x.get('sector') is not None and (x['sector']<0 or x['sector']>64) for x in rows):
        starts=[]
        b['splits']=[]
    b['flags'] = sorted(flags)
    b['ms'] = rounded(ms,0) if 'partial' not in flags else None
    b['status'] = next((k for k in ('pit','partial','gap','invalid','change','reverse') if k in flags),'clean')
    b['sectors'] = []
    if b['ms'] and starts and len(starts)<20 and [x[0] for x in starts]==list(range(1,len(starts)+1)):
        times = [0]+[x[1] for x in starts]+[b['ms']]
        if all(x<y for x,y in zip(times,times[1:])):
            b['sectors'] = [y-x for x,y in zip(times,times[1:])]
    if not pit and b['ms'] and r.get('fuel') is not None and next_row.get('fuel') is not None:
        used = r['fuel']-next_row['fuel']
        if used>.01:
            b['burn'] = rounded(used,3)
    environmental(b,ext[0] if ext else {})
    b['tyre'] = r.get('compound', b.get('tyre'))
    b['position'] = endpos = ext[-1].get('place') if ext and s['mode']==3 else None
    if not endpos or endpos<1:
        b['position'] = None
    wheel_values(b,ext)
    b['setup'] = setup_id(s, ext[0].get('setup') if ext else None, b)
    b['traffic'] = any(0<=x.get('trafficM',1e5)<5 for x in ext)
    b['compromised'] = any(x.get('impact', x.get('contact')) or x.get('flags') in (2,8,9)
                           or (x.get('engineLife',1000)<900) or (x.get('gearbox') or 0)>.1
                           or any(x.get(k,0)>8 for k in BODY) or x.get('speed',100)<8 for x in ext)
    return b


def merge_archive(s, older):
    index = {(x['seg'],x['num']):x for x in s['laps']}
    for record in older:
        key = (int(record['segment']),int(record['lap'])+1)
        b = index.get(key)
        if b is None:
            clean = not record.get('sensorOnly')
            b = dict(num=key[1], seg=key[0], ms=round(record['ms']), status='clean' if clean else 'sensor',
                     at=round(record['start']), end=round(record['start']+record['ms']), count=0, low=0,
                     flags=[], gaps=[], cuts=[], sectors=[], splits=[], turns=[], fuel=rounded(num(record.get('fuel'))),
                     burn=rounded(num(record.get('burn')),3), stored=True)
            for k in (*ENV, 'set','tc','abs','bias','tyre'):
                b[k]=rounded(num(record.get(k)),4)
            b['code']=label(record.get('code'),20)
            for k in ('cold','core','lo','hi','target','psi','wear0','wear','surface'):
                vals = vector(record.get({'cold':'psi','psi':'hot','wear0':'wear','wear':'','surface':''}.get(k,k)))
                b[k] = [(pct(x) if k=='wear0' else rounded(x)) for x in vals]
            b['setup']=setup_id(s,record.get('setup'),b)
            s['laps'].append(b)
            index[key]=b
        b['sensor'] = bool(record.get('sensorOnly'))
        if not b.get('ms') and not b['sensor'] and not b.get('cuts') and 'pit' not in b['flags']:
            b['ms']=int(record['ms'])
            b['status']='clean'
            b['stored']=True
        if not b.get('code'):
            b['code']=label(record.get('code'),20)
            for k in ENV:
                if k in record:
                    b[k]=rounded(num(record[k]),4)
            for k in ('cold','target','lo','hi'):
                b[k]=[rounded(x) for x in vector(record.get('psi' if k=='cold' else k))]
            b['setup']=setup_id(s,record.get('setup'),b)
        b['hot']=[rounded(x) for x in vector(record.get('hot'))]
    s['laps'].sort(key=lambda b:(b['seg'], b['at'], b['num']))


def summaries(ext, length):
    """One-second engineering trace plus all transitions, with gaps intact."""
    data = []
    next_at = last = None
    for i,r in enumerate(ext):
        now = r['stampMs']
        sig = tuple(r.get(k) for k in ('segment','lap','pit','tyreSet','place','flags','box','compound'))
        if sig == last and now < next_at and i<len(ext)-1:
            continue
        last, next_at = sig,now+920
        pt = [round(now), r['lap']+1, round(length*r['progress']), rounded(r.get('speed'),1),
              rounded(r.get('fuel'),2), r.get('place'),r.get('tyreSet'),r.get('compoundCode'),
              r['pit'],r.get('flags'),rounded(r.get('penalty'),1)]
        pt.extend(rounded(r.get(k),4) for k in DAMAGE)
        pt.extend([rounded(r.get('waterC'),1), rounded(r.get('oilC'),1),r['segment']])
        for w in WHEELS:
            pt.extend([rounded(r.get(w+'_psi')),surface(r,w),rounded(r.get(w+'_coreC'),1),pct(r.get(w+'_wear'))])
        data.append(pt)
    return data


def stop(a,b,rows,full):
    stand = sum((r['stampMs']-p['stampMs']) for p,r in zip(rows,rows[1:]) if r.get('speed',99)<1)
    values = [x['fuel'] for x in rows if x.get('fuel') is not None]
    change = None
    work = []
    for i,k in enumerate(DAMAGE):
        if k not in a or k not in b:
            continue
        diff = b[k]-a[k]
        if (i==8 and diff>1) or (i!=8 and -diff>(.01 if i<4 else .0001)):
            work.append(i)
    swap = None
    if a.get('tyreSet') is not None and b.get('tyreSet') is not None:
        swap = a['tyreSet']!=b['tyreSet']
    if a.get('compound')!=b.get('compound') and None not in (a.get('compound'), b.get('compound')):
        swap = True
    # The tank can be slowly burning fuel on entry/exit. A falling trace alone
    # is not refuelling. Use the largest rise after a previous local minimum.
    if values:
        change = 0
        low=values[0]
        for value in values:
            low=min(low,value)
            change=max(change,value-low)
    return dict(lap=a['lap']+1,at=round(a['stampMs']),end=round(b['stampMs']),
                time=rounded((b['stampMs']-a['stampMs'])/1000,1) if full else None,
                stand=rounded(stand/1000,1) if full else None, incomplete=not full,
                added=rounded(change,1) if change is not None and change>.1 else None,
                tank=rounded(b.get('fuel'),1), repairs=work, swap=swap, code=b.get('compoundCode'),
                before=a.get('compoundCode'), seg=a['segment'],
                cold=[rounded(b.get(w+'_coldPSI')) for w in WHEELS])


def timeline(s, rows, ext, saved):
    pieces = []
    lane = None
    before = None
    events = []
    length = s['length']
    def mark(r,kind,fields):
        events.append(dict(at=round(r['stampMs']), lap=r['lap']+1, seg=r['segment'],
                           m=round(r['progress']*length), kind=kind, **fields))
    for r in ext or rows:
        if before and (r['segment']!=before['segment'] or not 0<r['stampMs']-before['stampMs']<1250):
            if lane:
                pieces.append(stop(lane[0],lane[-1],lane,False))
            lane=before=None
        if r['pit'] and lane is None:
            lane = []
            entered = before is not None
        if lane is not None:
            lane.append(r)
            if not r['pit']:
                if entered or len(lane)>1 and any(x.get('fuel',0)-lane[0].get('fuel',0)>.5 for x in lane):
                    pieces.append(stop(lane[0],r,lane,entered))
                lane = None
        if before:
            dmg = []
            for j,key in enumerate(DAMAGE):
                if key in before and key in r:
                    amount = (r[key]-before[key]) * (-1 if j==8 else 1)
                    if amount>(.01 if j<4 else 2 if j==8 else .0001):
                        dmg.append([j,rounded(amount,4),rounded(r[key],4)])
            if dmg:
                if events and events[-1]['kind']=='damage' and 0<=r['stampMs']-events[-1]['at']<1200:
                    d={x[0]:x for x in events[-1]['items']}
                    for i,plus,value in dmg:
                        d[i]=[i,rounded(d.get(i,[i,0])[1]+plus,4),value]
                    events[-1]['items']=list(d.values())
                else:
                    mark(r,'damage',{'items':dmg})
            if r.get('flags') and r.get('flags')!=before.get('flags'):
                mark(r,'flag',{'value':r['flags']})
            if r.get('penalty',0)>0 and r['penalty']!=before.get('penalty'):
                mark(r,'penalty',{'value':rounded(r['penalty'],1)})
            if r.get('wheelsOut',0)>2>=before.get('wheelsOut',0) and not r['pit']:
                mark(r,'off',{})
            if r.get('tyreSet')!=before.get('tyreSet') and r.get('tyreSet') is not None and not r['pit'] and not before['pit']:
                mark(r,'tyre',{'code':r.get('compoundCode')})
        before=r
    if lane and entered:
        pieces.append(stop(lane[0],lane[-1],lane,False))
    for x in saved:
        if not any(abs(p['at']-x['t'])<1500 for p in pieces):
            pieces.append(dict(at=round(x['t']), end=round(x['t']+1000*x['time']),
                               lap=math.floor(x['d'])+1, stand=rounded(x['stand'],1),
                               time=rounded(x['time'],1), stored=True, repairs=[]))
    s['stops'] = sorted(pieces,key=lambda x:x['at'])
    last = -1e9
    for r in rows:
        if r.get('hit',0)>0 and r['stampMs']-last>1200:
            mark(r,'contact',{})
            last=r['stampMs']
        if not ext and r.get('gain',0)>.001 and r['stampMs']-last>1200:
            mark(r,'impact',{})
            last=r['stampMs']
    for b in s['laps']:
        for m,stamp in b.get('cutMarks',[]):
            events.append(dict(at=stamp,lap=b['num'],seg=b['seg'],kind='cut',m=m))
        if 'invalid' in b['flags'] and 'pit' not in b['flags'] and not b.get('cutMarks'):
            events.append(dict(at=b.get('invalidAt',b['end']),lap=b['num'],seg=b['seg'],kind='invalid',
                               m=b['cuts'][0] if b['cuts'] else None))
    s['events'] = sorted(events,key=lambda x:(x['seg'],x['at']))[:1800]


def shape(points, length, n=420):
    # Keep a hole where there is no measured position.
    out = []
    step = length/n
    threshold = 0
    for p in points:
        x = p[0]
        if x>=threshold and p[8] is not None and p[9] is not None:
            out.append([round(x),rounded(p[8],1),rounded(p[9],1)])
            threshold=x+step*.7
    return out


def infer(shape, length):
    bends=[]
    if len(shape)<32:
        return bends
    point_step=med((b[0]-a[0] for a,b in zip(shape,shape[1:]) if b[0]>a[0])) or 1
    stride=min(6,max(1,round(min(26,length*.012)/point_step)))
    for a,b,c in zip(shape, shape[stride:], shape[2*stride:]):
        if c[0]-a[0]>max(length*.038,4*stride*point_step):
            continue
        x,y = b[1]-a[1],b[2]-a[2]
        u,v = c[1]-b[1],c[2]-b[2]
        if math.hypot(x,y)<2 or math.hypot(u,v)<2:
            continue
        angle=abs(math.atan2(x*v-u*y,x*u+y*v))
        if angle<.14:
            continue
        if not bends or a[0]-bends[-1][1]>min(65,length*.012):
            bends.append([a[0],c[0],angle])
        else:
            bends[-1][1]=c[0]
            bends[-1][2]+=angle
    turns=[]
    for start,end,total in bends:
        if total>.58 and end-start>12:
            turns.append([start,end,'T'+str(len(turns)+1)])
    return turns[:50]


def gates(session):
    turns = []
    length = session['length']
    expanded = session['sections'] or infer(session['shape'],length)
    for lo,hi,name in expanded:
        prev=turns[-1][2] if turns else 0
        lo=max(prev,lo)
        if hi-lo<14 or hi>=length-1:
            continue
        turns.append([max(prev,lo-round(min(72,length*.018))),lo,hi,name or 'T'+str(len(turns)+1)])
    return turns


def turn_values(b, points, parts):
    # Independent gate-to-gate times. No interpolation across missing observations.
    from bisect import bisect_left
    if not points or b['gaps'] or 'reverse' in b['flags'] or b['status']=='pit':
        return []
    monotone=[]
    for p in points:
        if p[1] is not None and (not monotone or p[0]>monotone[-1][0]):
            monotone.append(p)
    distances=[p[0] for p in monotone]
    def at(x,k):
        j=bisect_left(distances,x)
        if j<len(distances) and distances[j]==x:
            return monotone[j][k]
        if not 0<j<len(distances):
            return None
        a,c=monotone[j-1],monotone[j]
        if a[k] is not None and c[k] is not None and 0<=c[1]-a[1]<=600:
            return a[k]+(c[k]-a[k])*(x-a[0])/(c[0]-a[0])
    out=[]
    for gate,apex,end,_ in parts:
        begin,finish=at(gate,1),at(end,1)
        if begin is None or finish is None or finish<=begin:
            out.append(None)
            continue
        l,r=bisect_left(distances,apex),bisect_left(distances,end)
        samples=monotone[l:r]
        if not samples or any(x[2] is None for x in samples):
            out.append(None)
            continue
        minimum=min(samples,key=lambda t:t[2])
        brake=next((round(x[0]) for x in monotone[bisect_left(distances,max(0,apex-240)):r]
                    if x[0]<minimum[0] and (x[4] or 0)>=12),None)
        gas=next((round(x[0]) for x in samples if x[0]>=minimum[0] and (x[3] or 0)>=90),None)
        out.append([round(finish-begin),rounded(at(apex,2),1),minimum[2],rounded(at(end,2),1),
                    brake,gas,round(minimum[0])])
    return out


def compile_run(s, files, hist, visits, receipts, stats):
    from itertools import groupby
    drive, ext, notes, counts = read(files,stats)
    s.update(laps=[], setups=[], counts=counts, shape=[], orders=sorted(
        notes+receipts, key=lambda x:(x.get('date') or 0, {'offer':0,'draft':1,'alternative':2,'approved':3}.get(x['stage'],4))))
    info = defaultdict(list)
    for z in ext:
        info[(z['segment'],z['lap'])].append(z)
    chunks = [list(lst) for _,lst in groupby(drive,key=lambda z:(z['segment'],z['lap']))]
    chunks.append([])
    tracks = []
    better = (-1,-1)
    for now,after in zip(chunks,chunks[1:]):
        key = (now[0]['segment'],now[0]['lap'])
        x = lap(s,now,info[key],after[:30])
        if x['cuts']:
            x['invalidAt'] = round(next(z['stampMs'] for z in now if not z['valid'] and not z['pit']))
        x['idx'] = len(tracks)
        p = trace(now,s['length'])
        tracks.append(p)
        s['laps'].append(x)
        grade = (2 if x['status']=='clean' else 1 if not x['gaps'] and 'reverse' not in x['flags'] else 0, x['to']-x['start'])
        if grade>better and any(t[8] is not None for t in p):
            s['shape']=shape(p,s['length'])
            better=grade
    merge_archive(s,hist)
    s['gates']=gates(s)
    del s['sections']
    for b in s['laps']:
        b['turns']=turn_values(b,tracks[b['idx']],s['gates']) if 'idx' in b else []
        b['ref']=(b['status']=='clean' and not b.get('sensor') and not b.get('traffic')
                  and not b.get('compromised') and not b.get('gaps'))
    timeline(s,drive,ext,visits)
    for key in ENV:
        s[key]=med((x.get(key) for x in s['laps']),4)
    s['start'] = min((x['at'] for x in s['laps']), default=None)
    s['end'] = max((x['end'] for x in s['laps']), default=None)
    s['duration'] = round(sum(max(0,b['end']-b['at']) for b in s['laps'])/1000) if s['laps'] else None
    s['total'] = max((r.get('totalLaps',0) for r in ext),default=0) or None
    s['grid'] = max((r.get('cars',0) for r in ext),default=0) or None
    places = [r.get('place') for r in ext if (r.get('place') or 0)>0 and s['mode']==3]
    s['places'] = [places[0],places[-1]] if places else []
    s['roll'] = bool(files and min(j for k,j in files)>1) or not files
    s['recorded'] = len(drive)
    s['partial'] = bool(s['roll'] or any(x.get('stored') or x['gaps'] for x in s['laps']))
    if ext:
        return dict(tracks=tracks, series=summaries(ext,s['length']))
    return dict(tracks=tracks,series=summaries(drive,s['length']))

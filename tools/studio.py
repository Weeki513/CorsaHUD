"""Generate a single portable, private Studio report without opening a socket."""
import base64
import gzip
import hashlib
import json
import tempfile
import zipfile
import time
from collections import Counter
from pathlib import Path

import studio_data as data
import studio_storage as storage
import studio_records
import studio_export
import versioning

MARKER = '<!-- CorsaHUD Studio · private · 1 -->'
OPEN = '<script type="application/json" id="database">'
END = '</script>'
FORMAT = 1
DETAIL = 40*1024*1024
META = 8*1024*1024
BUNDLE = ('index.html', 'style.css', 'app.js', 'plots.js', 'overview.js',
          'gmeter.js', 'compare.js', 'race.js', 'progress.js')
FILES = ('tools/studio.py','tools/studio_data.py','tools/studio_app.py','tools/studio_storage.py','tools/studio_export.py','tools/studio_records.py')+tuple('studio/'+x for x in BUNDLE)


def encode(obj):
    return (json.dumps(obj, ensure_ascii=False, allow_nan=False, separators=(',',':'))
            .replace('&', r'\u0026').replace('<', r'\u003c').replace('>', r'\u003e')
            .replace('\u2028',r'\u2028').replace('\u2029',r'\u2029'))


def previous(dest):
    if dest.is_symlink():
        raise ValueError('Вместо отчёта обнаружена ссылка.')
    if not dest.exists():
        return {}
    if not data.safe_file(dest,DETAIL+META+4*1024*1024):
        raise ValueError('Проверьте файл отчёта. Обновление отменено.')
    with dest.open('r',encoding='utf-8') as stream:
        if stream.readline().strip()!=MARKER:
            raise ValueError('В этой папке уже есть другой файл с таким именем.')
        for line in stream:
            if line.startswith(OPEN) and line.rstrip().endswith(END):
                old=json.loads(line.rstrip()[len(OPEN):-len(END)])
                if old.get('format')==FORMAT and isinstance(old.get('runs'),list):
                    return {s['id']:s for s in old['runs'] if data.RUN.fullmatch(s['id'])}
    raise ValueError('Предыдущий отчёт не читается. Файл оставлен без изменений.')


def signature(s, parts, hist, stops, receipts):
    state = hashlib.sha256(encode([FORMAT,"impact-v1-g-v1",s,hist,stops,receipts]).encode())
    for k,(path,hdr) in sorted(parts.items()):
        attr=path.stat()
        state.update(encode([k,hdr,attr.st_size,attr.st_mtime_ns]).encode())
    return state.hexdigest()


def compact(info):
    return base64.b64encode(gzip.compress(encode(info).encode(),compresslevel=3,mtime=0)).decode('ascii')


def build_catalog(root,game,old=None,limit=DETAIL,metadata=META,include=(),exports=None,ends=None,now=None):
    """Archive the newest measurements. Detailed traces expire before summaries."""
    old=dict(old or {})
    stats=Counter(broken=0,ai=0,read=0,cached=0,archived=0,trimmed=0,dropped=0)
    sources=data.collect(root,stats,include)
    history,stops,physics,seen=data.history(root,stats)
    orders=data.orders(root)
    output=[]
    now=time.time() if now is None else now
    for k in sorted(set(sources)|set(old)|set(seen),reverse=True):
        prior=old.get(k)
        files={}
        # An expired session must not reappear from HTML or the ghost library.
        end=(ends or {}).get(k) or (prior or {}).get('lastRecorded') or int(k.split('-')[1])+((prior or {}).get('duration') or 0)
        if ends is not None and end<now-storage.TTL and k not in sources:
            continue
        if k in sources or k in seen:
            s,files=sources.get(k,(seen.get(k),{}))
            if not s['physics']:
                s['physics']=physics.get(k) or seen.get(k,{}).get('physics','')
            data.names(s,game)
            sig=signature(s,files,history[k],stops[k],orders[k])
            if prior and prior.get('sig')==sig and (prior.get('data') or not files):
                s=prior.copy()
                stats['cached']+=1
            else:
                start=stats['broken']
                info=data.compile_run(s,files,history[k],stops[k],orders[k],stats)
                s['sig']=sig if stats['broken']==start else None
                s['data']=compact(info) if s['recorded'] else ''
                stats['read']+=1
                # Scanning after the ring advances must never replace a finished
                # lap with its surviving tail or a lower-frequency duplicate.
                if prior and prior.get('data') and (prior.get('end') or 0)>=(s.get('end') or 0)-1000 and (
                        prior.get('recorded',0)>s['recorded'] or (prior.get('start') or 0)<(s.get('start') or 0)-1200):
                    retained=prior.copy()
                    retained['sig']=s.get('sig')
                    if len(s['orders'])>len(retained['orders']):
                        retained['orders']=s['orders']
                    retained['cachedOnly']=True
                    s=retained
        else:
            s=prior.copy()
            s['cachedOnly']=True
        if not s.get('laps'):
            continue
        if s.get('cachedOnly'):
            stats['archived']+=1
        if exports is not None and ends is not None:
            if k not in ends and files:
                end=max(path.stat().st_mtime for path, hdr in files.values())
            s['lastRecorded']=int(end)
            s.pop('download',None)
            if end>=now-storage.TTL:
                try:
                    s['download']=studio_export.prepare(root,exports,s,files,prior,end)
                    stats['exports']+=1
                except (OSError, ValueError, RuntimeError, KeyError, zipfile.BadZipFile) as err:
                    stats['exportErrors']+=1
                    print('Не собран ZIP', k, type(err).__name__)
        body=s.pop('data','')
        n=len(encode(s).encode('utf-8'))+32
        if n>metadata:
            stats['dropped']+=1
            continue
        metadata-=n
        if len(body)>limit:
            body=''
            stats['trimmed']+=1
        limit-=len(body)
        s['data']=body
        output.append(s)
    output.sort(key=lambda s:(s['date'],s['id']),reverse=True)
    stats['details']=sum(len(s['data']) for s in output)
    return dict(format=FORMAT, viewerVersion=str(versioning.current()), created=int(time.time()), stats=stats, runs=output, retained=studio_records.retained(root),
                trace=data.CHANNELS, channels=data.ENGINEERING)


def render(template,db):
    source=[(template/f).read_text(encoding='utf-8') for f in BUNDLE]
    html,style,*scripts=source
    if any(html.count(token)!=1 for token in ('<!--style-->','<!--app-->','<!--data-->')):
        raise ValueError('Шаблон аналитики повреждён.')
    html=html.replace('<!--style-->','<style>'+style+'</style>')
    html=html.replace('<!--app-->',"<script>\n(()=>{\n'use strict';\n"+'\n'.join(scripts)+'\nboot();\n})();\n</script>')
    return MARKER+'\n'+html.replace('<!--data-->',OPEN+encode(db)+END)


def generate(root, game, template, include=()):
    reports=root/'reports'
    if root.is_symlink() or reports.is_symlink():
        raise ValueError('Путь к отчёту не должен быть ссылкой.')
    reports.mkdir(mode=0o700,parents=True,exist_ok=True)
    dest=reports/'CorsaHUD-Studio.html'
    old=previous(dest)
    out=reports/'exports'
    if out.is_symlink():
        raise ValueError('Папка выгрузок оказалась ссылкой.')
    out.mkdir(mode=0o700,exist_ok=True)
    now=time.time()
    ends,removed,skipped=storage.cleanup(root,now)
    db=build_catalog(root,game,old,include=include,exports=out,ends=ends,now=now)
    db['stats'].update(expiredBytes=removed,protected=skipped)
    with tempfile.TemporaryDirectory(dir=reports,prefix='.studio-') as tmp:
        page=Path(tmp)/'studio.html'
        page.write_text(render(template,db),encoding='utf-8')
        page.chmod(0o600)
        page.replace(dest)
    if include:
        print('Внешних фрагментов для импорта —',db['stats'].get('imported',0))
    print('CorsaHUD · заездов',len(db['runs']),'· обновлено',db['stats']['read'],
          '· повреждённых фрагментов',db['stats']['broken'])
    return dest

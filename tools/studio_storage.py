"""Local, per-session storage. Retention never traverses user-selected imports."""
import hashlib
import json
import os
import re
import tempfile
import time
import zipfile
from collections import defaultdict
from pathlib import Path

import studio_data as data
import studio_records as records

TTL = 48 * 3600
GRID = re.compile(r'grid-(\d{6})\.bin\Z')
EXPORT = re.compile(r'CorsaHUD-(?:[A-Za-z0-9_-]{1,140}_)?(ch-\d+-\d+)\.zip\Z')
CONFIG = ('compound', 'compoundCode', 'airC', 'trackC', 'grip', 'wet', 'fuelRate', 'wearRate')


def marker(key):
    return f'#CorsaHUD export 1\t{key}\n'.encode()


def owned_zip(path, key):
    if not data.safe_file(path, 2**36):
        return False
    try:
        with zipfile.ZipFile(path) as z:
            m = z.getinfo('CorsaHUD.txt')
            return m.file_size < 96 and z.read(m) == marker(key)
    except (KeyError, OSError, ValueError, zipfile.BadZipFile, RuntimeError):
        return False


def version(p):
    if p.is_symlink():
        raise ValueError('link')
    st = p.stat()
    return st.st_dev, st.st_ino, st.st_size, st.st_mtime_ns


def atomic(directory, target, body):
    with tempfile.TemporaryDirectory(dir=directory, prefix='.save-') as tmp:
        f = Path(tmp)/'setup'
        f.write_bytes(body)
        f.chmod(0o600)
        if f.read_bytes() != body:
            raise OSError('setup verification')
        # Never replace an existing setup, even in a hash collision.
        try:
            os.link(f, target)
        except FileExistsError:
            pass


def corrected(setup,row):
    values={k:v for part in setup.split(';') if '=' in part for k,v in [part.split('=',1)]
            if re.fullmatch(r'[a-zA-Z0-9_-]{1,64}',k) and data.num(v) is not None}
    for k,s in (('PRESSURE_LF','FL_coldPSI'),('PRESSURE_RF','FR_coldPSI'),
                ('PRESSURE_LR','RL_coldPSI'),('PRESSURE_RR','RR_coldPSI'),
                ('COMPOUND','compound'),('TRACTION_CONTROL','tc'),('ABS','abs'),('FRONT_BIAS','bias')):
        if data.num(row.get(s)) is not None:
            values[k]=row[s]
    return ';'.join(sorted(k+'='+v for k,v in values.items()))


def save_configs(root, items):
    """Store a distinct setup once, with its actual tyre and conditions.

    Identical representation in the CSP worker. Never deduce a setup from
    dynamic tyre pressure or promote a partial lap to a record.
    """
    snapshots = {}
    for path, stamp, head in items:
        if path.suffix not in ('.ch2', '.rev') or head[9] != 'DRIVER':
            continue
        if version(path) != stamp:
            raise ValueError('rotated setup')
        lines = path.read_bytes().decode('utf-8-sig').splitlines()
        if len(lines)<2 or lines[0].split('\t') != head:
            raise ValueError('changed header')
        fields = lines[1].split('\t')
        setup = None
        for line in lines[2:]:
            if line.startswith('#setup\t'):
                setup = line.split('\t', 2)[-1]
            elif setup is not None and line[:1].isdigit():
                row = dict(zip(fields, line.split('\t')))
                setup = corrected(setup,row)
                if not setup:
                    setup=None
                    continue
                values = [*head[3:6], head[11], head[13] if len(head)>13 else '',
                          *(row.get(k, '') for k in CONFIG), setup]
                snapshots.setdefault((values[5], values[6], setup), values)
                setup = None
    if not snapshots:
        return
    base = root/'history'
    store = base/'setups'
    for p in (base, store):
        if p.is_symlink():
            raise ValueError('link')
        p.mkdir(exist_ok=True, mode=0o700)
    for values in snapshots.values():
        body = ('#CHSETUP\t1\t'+'\t'.join(values)+'\n').encode()
        h = 17
        for v in body:
            h = (h*131+v) % 2147483647
        target = store/f'cfg-{h:010d}.tsv'
        if not target.is_symlink() and not target.exists():
            atomic(store, target, body)
        if not data.safe_file(target, 65536) or target.read_bytes()!=body:
            raise ValueError('setup verification')


def remove(path, stamp):
    if version(path) != stamp or not path.is_file():
        raise ValueError('file changed')
    path.unlink()


def grid_files(root, key):
    folder = root/'field'/key
    if not data.field_folder(folder):
        return []
    return sorted((int(m[1]), p) for p in folder.iterdir() if (m:=GRID.fullmatch(p.name)))


def collect(root):
    """Read headers in managed locations only. Group all streams before ageing."""
    groups = defaultdict(list)
    for folder in data.folders(root):
        ring = folder.name in ('recent','review')
        field = folder.parent == root/'field'
        for p in sorted(folder.iterdir()):
            is_grid = field and GRID.fullmatch(p.name)
            if not is_grid and (p.suffix not in data.TYPES or not re.fullmatch(
                    r'slot-\d{4}' if ring else re.escape(folder.name)+r'-\d{6}', p.stem)):
                continue
            if not data.safe_file(p, 2**20):
                continue
            snapshot = version(p)
            try:
                with p.open('rb') as src:
                    head = src.readline(2048).decode('utf-8-sig').rstrip('\r\n').split('\t')
                if len(head)<3 or not data.RUN.fullmatch(head[2]) or (not ring and head[2]!=folder.name):
                    continue
                if is_grid:
                    if len(head)!=7 or head[:2]!=['#CHFIELD','1'] or int(head[3])!=int(is_grid[1]):
                        continue
                elif (len(head)<13 or tuple(head[:2])!=data.TYPES[p.suffix]
                      or head[9] not in ('DRIVER','AI') or (not field and
                        (p.suffix=='.rev')!=(folder.name=='review'))):
                    continue
                else:
                    data.metadata(head)  # Validate the CHUD identity, layout and part number.
                groups[head[2]].append((p, snapshot, head))
            except (OSError, ValueError, IndexError):
                continue
    return groups


def logs(root):
    for folder, mask, limit in (('pit',r'order-\d{10,18}-\d{1,7}\.tsv',8192),
                                ('damage',r'ch-\d+-\d+-\d+\.tsv',2**20)):
        d = root/folder
        if not data.safe_folder(d):
            continue
        for p in d.iterdir():
            if not re.fullmatch(mask,p.name) or not data.safe_file(p,limit):
                continue
            stamp = version(p)
            with p.open('rb') as stream:
                line = stream.readline(2048)
            m = re.match(rb'#CHPIT\t1\t(ch-\d+-\d+)\t',line)
            if folder=='pit' and m:
                yield p, stamp, m[1].decode()
            elif folder=='damage' and line.startswith(b'car\ttrack\tlayout\tsegment\tlap\ttimeSec\ttype\tother\tdepth\tx\tz\tsample\t'):
                yield p, stamp, None


def cleanup(root, now=None):
    if not data.safe_folder(root):
        raise ValueError('Папка CorsaHUD недоступна.')
    cut = (now if now is not None else time.time()) - TTL
    ends, removed, skipped = {}, 0, 0
    protected=set()
    winners=records.native(root)
    for key, files in collect(root).items():
        end = max([int(key.split('-')[1])]+[v[3]/1e9 for _,v,_ in files])
        ends[key] = end
        if end>=cut:
            continue
        try:
            # The fallback ring can be active while personal history is off.
            # A review journal proves opt-in there. Full recording has its own marker.
            if any(p.parent.name!='recent' for p,_,_ in files):
                save_configs(root, files)
                records.preserve(root, files, winners)
            for p, ver, _ in files:
                remove(p,ver)
                removed += ver[2]
            for folder in {p.parent for p, _, _ in files if p.parent.name==key}:
                if data.field_folder(folder) and set(folder.iterdir())=={folder/'owner.txt'}:
                    (folder/'owner.txt').unlink()
                if data.safe_folder(folder) and not any(folder.iterdir()):
                    folder.rmdir()
        except (OSError, ValueError, IndexError, TypeError, KeyError, OverflowError):
            skipped += 1
            protected.add(key)
    history=root/'history'
    if data.safe_folder(history):
        for path in history.glob('ch-*.json'):
            if not data.RUN.fullmatch(path.stem) or not data.safe_file(path,2**21):
                continue
            snapshot=version(path)
            if ends.get(path.stem,snapshot[3]/1e9)>=cut:
                continue
            try:
                saved=json.loads(path.read_bytes())
                # A CHENG cache is derived from the original stream. Leave a
                # lone or unrecognized file untouched.
                if (path.stem in ends and isinstance(saved,dict)
                        and re.match(r'^\d+/'+re.escape(path.stem)+'/',str(saved.get('signature','')))
                        and isinstance(saved.get('laps'),list) and isinstance(saved.get('stops'),list)
                        and not (root/'telemetry'/path.stem).exists()):
                    remove(path,snapshot)
                    removed+=snapshot[2]
            except (OSError,ValueError):
                skipped+=1
    for p, ver, key in logs(root):
        if ver[3]/1e9<cut and ends.get(key,0)<cut and key not in protected:
            try:
                remove(p,ver)
                removed += ver[2]
            except (OSError,ValueError):
                skipped += 1
    reports = root/'reports'
    if data.safe_folder(reports):
        out = reports/'exports'
        if data.safe_folder(out):
            for p in out.iterdir():
                match = EXPORT.fullmatch(p.name)
                if not match or not data.RUN.fullmatch(match[1]) or p.is_symlink():
                    continue
                ver=version(p)
                if match[1] not in protected and ends.get(match[1],ver[3]/1e9)<cut and owned_zip(p,match[1]):
                    try:
                        remove(p,ver)
                        removed += ver[2]
                    except (OSError,ValueError):
                        skipped += 1
        page = reports/'CorsaHUD-Last.html'
        if data.safe_file(page,2**28):
            ver=version(page)
            with page.open('rb') as f:
                if ver[3]/1e9<cut and f.readline(128)==b'<!-- CorsaHUD local report -->\n':
                    remove(page,ver)
                    removed += ver[2]
    return ends, removed, skipped


def fingerprint(session, chunks):
    h = hashlib.sha256(str(session.get('sig')).encode())
    for part, p in chunks:
        if not data.safe_file(p, 2**20):
            h.update(str(('bad',part)).encode())
        else:
            h.update(str((part, *version(p)[2:])).encode())
    return h.hexdigest()

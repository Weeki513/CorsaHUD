"""Common package structure. Nothing here reads a game installation or a driver profile."""
from pathlib import Path
import hashlib, json, shutil, stat, zipfile
from manager import VERSION, verify

ROOT=Path(__file__).resolve().parents[1]
DIST=ROOT/"distribution"
NAME="CorsaHUD-"+VERSION
SCRIPTS={
    "00 Аналитика.command":"studio",
    "01 Установить.command":"install",
    "02 Сравнить круги.command":"compare",
    "03 Удалить.command":"uninstall",
    "04 Восстановить.command":"restore",
    "05 Проверить.command":"verify"
}
WRAPPER='''#!/bin/zsh -f
set -eu
cd -- "$0:h"
export PYTHONDONTWRITEBYTECODE=1
unset PYTHONPATH PYTHONHOME
for p in /Library/Frameworks/Python.framework/Versions/3.12/bin/python3.12 /opt/homebrew/bin/python3 /usr/local/bin/python3 /usr/bin/python3; do
  if [[ -x "$p" ]] && "$p" -EsB -c 'import sys;sys.exit(sys.version_info < (3,9))' 2>/dev/null; then
    exec "$p" -EsB tools/manager.py @ACTION@ "$@"
  fi
done
echo 'CorsaHUD требует Python 3.9 или новее. Порядок ручной установки есть в README.md.' >&2
exit 1
'''

def sha(f):
    return hashlib.sha256(f.read_bytes()).hexdigest()

def copy(src,dst):
    assert src.is_file() and not src.is_symlink()
    dst.parent.mkdir(parents=True,exist_ok=True)
    shutil.copyfile(src,dst)
    dst.chmod(0o644)

def finalize(root):
    for name,action in SCRIPTS.items():
        p=root/name
        p.write_text(WRAPPER.replace("@ACTION@",action),encoding="utf-8")
        p.chmod(0o755)
    files={p.relative_to(root).as_posix():sha(p) for p in sorted(root.rglob("*")) if p.is_file()}
    spec=root/"checksums.json"
    spec.write_text(json.dumps({"version":VERSION,"files":files},indent=2,ensure_ascii=False)+"\n",encoding="utf-8")
    spec.chmod(0o644)
    assert verify(root)==len(files)
    return root

def archive(root,name,items,output=DIST):
    out=output/(name+".zip")
    tmp=out.with_suffix(".zip.new")
    with zipfile.ZipFile(tmp,"w",compression=zipfile.ZIP_DEFLATED,compresslevel=9) as z:
        for f in sorted(items):
            rel=f.relative_to(root)
            assert not f.is_symlink() and not any(x.startswith('.') for x in rel.parts)
            entry=zipfile.ZipInfo(name+"/"+rel.as_posix(),(2026,12,30,0,0,0))
            entry.create_system=3
            entry.external_attr=(stat.S_IFREG|(0o755 if f.suffix==".command" else 0o644))<<16
            z.writestr(entry,f.read_bytes(),compress_type=zipfile.ZIP_DEFLATED,compresslevel=9)
    with zipfile.ZipFile(tmp,"r") as z:
        assert z.testzip() is None
        assert len(z.namelist())==len(set(z.namelist()))
        assert not any(".." in Path(x).parts or x.startswith("/") for x in z.namelist())
    tmp.chmod(0o644)
    tmp.replace(out)
    print(out.name,out.stat().st_size,sha(out))
    return out

def all_files(root):
    return [f for f in root.rglob("*") if f.is_file()]

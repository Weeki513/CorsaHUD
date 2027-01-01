"""CorsaHUD offline installer. Only its own marked app folder can be replaced or moved."""
from pathlib import Path
import argparse, base64, datetime as dt, hashlib, json, os, re, shutil, subprocess, sys, tempfile
import garage
import versioning

BUNDLE = Path(__file__).resolve().parents[1]
try:
    VERSION = str(versioning.current())
except (OSError, ValueError):
    if __name__ == "__main__":
        raise SystemExit("CorsaHUD · ошибка версии в manifest.ini. Распакуйте комплект заново.") from None
    raise
DOCS = Path.home()/"Documents"/"Assetto Corsa"
APP = Path("apps/lua/CorsaHUD")
STAMP = ".corsahud.json"
MAGIC = "CorsaHUD / CSP Lua / managed / 1"
SAFE = re.compile(r"(?:CorsaHUD\.lua|ch_[a-z_]+\.lua|ch-(?:alert|radio)\.wav|garage\.lua|CHPit\.exe|CHDigits\.(?:txt|png)|radar-(?:open|gt|fade)\.png|icon\.png|manifest\.ini)")
CRITICAL = {"CorsaHUD.lua","manifest.ini","garage.lua","ch_state.lua","ch_drive.lua","ch_record.lua","icon.png","CHDigits.png","CHDigits.txt"}

class Failure(Exception):
    pass

def require(ok, text):
    if not ok:
        raise Failure(text)

def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def hashes(root):
    require(root.is_dir() and not root.is_symlink(), f"Нужна обычная папка {root}")
    result={}
    for p in sorted(root.iterdir()):
        require(not p.is_symlink() and p.is_file(), f"Неожиданный объект {p.name}. Папку оставил на месте.")
        if p.name in {STAMP, ".DS_Store"} or p.name.startswith("._"):
            continue
        require(SAFE.fullmatch(p.name), f"Посторонний файл {p.name}. Папку оставил на месте.")
        result[p.name]=sha(p)
    require(CRITICAL<=result.keys(),"В приложении отсутствуют обязательные файлы.")
    return result

def read_marker(folder):
    stamp=folder/STAMP
    require(not folder.is_symlink() and not stamp.is_symlink() and stamp.is_file(),
            f"Папка {folder} не принадлежит установщику. Сохраните её отдельно.")
    info=json.loads(stamp.read_text(encoding="utf-8"))
    require(isinstance(info,dict) and info.get("product")==MAGIC and isinstance(info.get("files"),dict),
            "Не удалось подтвердить происхождение папки CorsaHUD.")
    return info

def verify(root=BUNDLE):
    spec=json.loads((root/"checksums.json").read_text(encoding="utf-8"))
    require(spec.get("version")==VERSION, "Проверьте версию комплекта.")
    files=spec["files"]
    required=CRITICAL|{"ch-alert.wav","ch-radio.wav","ch_damage.lua","ch_clearance.lua","ch_perimeters.lua","ch_clock.lua","ch_fuel.lua","ch_notices.lua","ch_pace.lua","ch_race_fuel.lua","ch_lap_estimate.lua","ch_wear.lua","ch_tyres.lua","ch_engineer.lua","ch_engineer_view.lua","ch_messages.lua","ch_reference.lua","ch_ghost.lua","ch_duel.lua","ch_ghost_catalog.lua","ch_ghost_profile.lua","ch_ghost_worker.lua","ch_cue.lua","ch_trail.lua","ch_gdata.lua","ch_gmeter.lua","ch_gauge.lua","ch_pit_worker.lua","ch_pit_type.lua","ch_pit_menu.lua","ch_pit_plan.lua","ch_order.lua","CHPit.exe","ch_archive.lua","ch_archive_worker.lua","ch_library.lua","ch_library_worker.lua","ch_ring.lua","ch_coach.lua","ch_strategy.lua","ch_pressure.lua","ch_stint.lua","ch_garage.lua","ch_capture.lua","ch_book.lua","ch_setup_compare.lua","ch_setup_check.lua","ch_trainer.lua","ch_trainer_worker.lua","ch_corner.lua","ch_corner_store.lua","ch_circuit.lua","ch_review.lua","ch_field.lua","ch_retention.lua","ch_retention_worker.lua"}
    require(set((APP/k).as_posix() for k in required)<=files.keys(),"Неполная опись файлов.")
    require({"tools/versioning.py","tools/studio.py","tools/studio_data.py","tools/studio_app.py","tools/studio_storage.py","tools/studio_export.py","tools/studio_records.py","00 Аналитика.command"}<=files.keys()
            and all("studio/"+name in files for name in ("app.js","index.html","plots.js","gmeter.js","compare.js","style.css","overview.js","race.js","progress.js")),
            "Неполный комплект аналитики.")
    for key, digest in files.items():
        require(not Path(key).is_absolute() and ".." not in Path(key).parts,"Ошибочный путь в описи.")
        p=root/key
        require(not p.is_symlink() and p.is_file() and p.resolve().is_relative_to(root.resolve()) and sha(p)==digest,
                f"Файл повреждён или изменён — {key}. Распакуйте архив заново.")
    require(all((APP/k).as_posix() in files for k in hashes(root/APP)), "В комплекте есть лишний код.")
    require(str(versioning.read(root/APP/"manifest.ini"))==VERSION,"Версия HUD отличается от версии комплекта.")
    return len(files)

def check_game(game):
    require((game/"acs.exe").is_file() and (game/"content/cars").is_dir() and (game/"extension/internal/lua-sdk/ac_apps/lib.lua").is_file(),
            f"Не нашёл Assetto Corsa с Lua SDK CSP в {game}. Проверьте путь к игре.")
    for p in [game,game/"apps",game/"apps/lua"]:
        require(p.is_dir() and not p.is_symlink(), f"Нужна обычная папка {p}")
    apps=subprocess.check_output(["/bin/ps","-ax","-o","comm="],text=True,errors="replace")
    require(not any(re.split(r"[\\/]",line.strip())[-1].lower() in ("acs.exe","acs_x86.exe") for line in apps.splitlines()),
            "Завершите заезд и закройте симулятор перед изменением файлов.")

def home(docs):
    require(docs.is_dir() and not docs.is_symlink(), f"Не найдена папка документов AC — {docs}")
    d=docs/"CorsaHUD"
    require(not d.is_symlink(), "Папка данных CorsaHUD оказалась ссылкой.")
    return d

def reserve(docs,target):
    b=home(docs)/"backups"
    require(not b.is_symlink(),"Папка резервных копий оказалась ссылкой.")
    b.mkdir(exist_ok=True,parents=True)
    require(b.stat().st_dev==target.parent.stat().st_dev,"Документы и игра на разных томах. Перенос приложения не выполнялся.")
    label=dt.datetime.now().strftime("%Y%m%d-%H%M%S-%f-")
    return Path(tempfile.mkdtemp(prefix=label,dir=b))/"CorsaHUD"

def previous(docs):
    backups=home(docs)/"backups"
    require(not backups.is_symlink(),"Папка резервных копий оказалась ссылкой.")
    for p in sorted(backups.glob("20*-*/CorsaHUD"),reverse=True):
        if p.parent.is_symlink() or p.is_symlink():
            continue
        info=read_marker(p)
        require(info["files"]==hashes(p),"В последней резервной копии изменены файлы. Она оставлена для ручного восстановления.")
        return p
    raise Failure("Резервных копий приложения пока нет.")

def manage(action, game=garage.DEFAULT, docs=DOCS, root=BUNDLE):
    check_game(game)
    require(action in ("install","uninstall","restore","status"),"Неизвестная команда.")
    target=game/APP
    require(not target.is_symlink(),"Ссылка вместо приложения. Файлы не менялись.")
    old=None
    if target.exists():
        info=read_marker(target)
        old=hashes(target)
        require(old==info["files"],"Установленное приложение изменено вручную. Сохраните папку CorsaHUD отдельно, чтобы не потерять правки.")
    if action=="status":
        return "Установлена версия "+info["version"] if old else "CorsaHUD не установлен."
    if action=="uninstall":
        if not old:
            return "CorsaHUD уже отсутствует."
        out=reserve(docs,target)
        target.rename(out)
        return f"Приложение снято. Сохранённая копия — {out}\nНастройки и телеметрия сохранены."
    verify(root)
    source=previous(docs) if action=="restore" else root/APP
    with tempfile.TemporaryDirectory(prefix=".CorsaHUD-",dir=target.parent) as raw:
        stage=Path(raw)/"CorsaHUD"
        stage.mkdir()
        before=hashes(source)
        for f in before:
            shutil.copyfile(source/f,stage/f)
        require(hashes(stage)==before, "Ошибка копирования приложения.")
        if action=="install":
            cars=garage.generate(game,stage/"garage.lua")
            text=f"В реестре {len(cars)} записей. Найдено моделей — {sum(x.model for x in cars)}."
            version=VERSION
        else:
            text="Восстановлены файлы из "+str(source)
            version=read_marker(source)["version"]
        files=hashes(stage)
        if old==files:
            return f"Файлы уже актуальны. {text}"
        stamp={"product":MAGIC,"version":version,"files":files}
        (stage/STAMP).write_text(json.dumps(stamp,indent=2)+"\n",encoding="utf-8")
        require(read_marker(stage)["files"]==hashes(stage),"Ошибка контрольной проверки.")
        backup=None
        if old:
            backup=reserve(docs,target)
            require(hashes(target)==old,"Содержимое изменилось. Повторите установку.")
            target.rename(backup)
        try:
            require(not os.path.lexists(target), "Папка занята другим процессом.")
            stage.rename(target)
        except BaseException:
            if backup and not os.path.lexists(target):
                backup.rename(target)
            raise
        note=f"\nПредыдущая версия — {backup}" if backup else ""
        return f"Установлен CorsaHUD {version}. {text}\nПуть — {target}"+note

def recent(docs):
    data=home(docs)/"telemetry"
    require(not data.is_symlink(),"Папка телеметрии оказалась ссылкой.")
    import studio_data
    files=[]
    size=0
    count=0
    # A rolling slot can change its session. Trust the validated CHUD header,
    # never the slot index, when ordering lap comparisons.
    sessions={}
    field=home(docs)/'field'
    if studio_data.safe_folder(field):
        for folder in field.iterdir():
            if not studio_data.field_folder(folder):
                continue
            for p in folder.glob('*.tsv'):
                m=re.fullmatch(re.escape(folder.name)+r'-(\d{6})\.tsv',p.name)
                if m and studio_data.safe_file(p,12288):
                    sessions.setdefault(folder.name,[]).append((int(m[1]),p))
    rolling=data/"recent"
    marker=rolling/"owner.txt"
    if (not rolling.is_symlink() and not marker.is_symlink() and marker.is_file()
            and marker.read_bytes()==b"#CorsaHUD recent 1"):
        for path in rolling.glob("slot-????.tsv"):
            if path.is_symlink() or not path.is_file() or path.stat().st_size>12288:
                continue
            with path.open("rb") as stream:
                head=stream.readline(2048).rstrip().split(b"\t")
            if len(head)!=13 or head[:2]!=[b"#CHUD",b"1"] or not head[12].isdigit():
                continue
            if not re.fullmatch(rb"ch-\d{1,12}-\d{1,4}",head[2]):
                continue
            key=head[2].decode("ascii")
            sessions.setdefault(key,[]).append((int(head[12]),path))
    if sessions:
        for key in sorted(sessions,key=lambda k:tuple(map(int,k.split("-")[1:])),reverse=True):
            for part,path in sorted(sessions[key]):
                raw=path.read_bytes()
                if not raw.startswith(b"#CHUD\t1\t"+key.encode()+b"\t"):
                    continue
                if size+len(raw)>28*1048576 or len(files)>=4800:
                    return files
                files.append([f"{key}-{part:06d}.tsv",base64.b64encode(raw).decode("ascii")])
                size+=len(raw)
            count+=1
            if count==6:
                return files
    if not data.is_dir():
        return files
    dirs=[d for d in data.iterdir() if d.is_dir() and not d.is_symlink() and re.fullmatch(r"ch-\d{1,12}-\d{1,4}",d.name)]
    dirs.sort(key=lambda p:tuple(map(int,p.name.split("-")[1:])), reverse=True)
    for parent in dirs:
        items=[x for x in sorted(parent.glob("*.tsv")) if not x.is_symlink() and x.is_file()
               and re.fullmatch(re.escape(parent.name)+r"-\d{6}\.tsv",x.name)]
        if not items:
            continue
        n=sum(x.stat().st_size for x in items)
        if size+n>28*1048576 or len(files)+len(items)>4800:
            break
        for item in items:
            size0=item.stat().st_size
            if size0<=262144:
                raw=item.read_bytes()
                if raw.startswith(b"#CHUD\t1\t"):
                    files.append([item.name,base64.b64encode(raw).decode("ascii")])
        size+=n
        count+=1
        if count==6:
            break
    return files

def compare(docs=DOCS,root=BUNDLE):
    verify(root)
    page=root/"CorsaHUD-Laps.html"
    embedded=recent(docs)
    if not embedded:
        return page
    path=home(docs)/"reports"
    require(not path.is_symlink(), "Папка отчётов оказалась ссылкой.")
    path.mkdir(exist_ok=True)
    out=path/"CorsaHUD-Last.html"
    require(not out.is_symlink(),"Ссылка вместо отчёта.")
    src=page.read_text(encoding="utf-8")
    tag='id="local">[]</script>'
    require(src.count(tag)==1,"Неверный шаблон анализатора.")
    if out.exists():
        with out.open("rb") as stream:
            require(stream.readline()==b"<!-- CorsaHUD local report -->\n","Обнаружен посторонний файл вместо отчёта.")
    with tempfile.TemporaryDirectory(prefix=".report-",dir=path) as d:
        stage=Path(d)/"report.html"
        stage.write_text("<!-- CorsaHUD local report -->\n"+src.replace(tag,'id="local">'+json.dumps(embedded)+'</script>'),encoding="utf-8")
        stage.chmod(0o600)
        stage.replace(out)
    return out

def studio_report(docs=DOCS,game=garage.DEFAULT,root=BUNDLE,include=()):
    verify(root)
    import studio
    return studio.generate(home(docs),game,root/"studio",include)

def main():
    parser=argparse.ArgumentParser(description="CorsaHUD для macOS и CrossOver")
    parser.add_argument("action",choices=("install","status","uninstall","restore","verify","compare","studio"))
    parser.add_argument("--ac-root",type=Path,default=garage.DEFAULT)
    parser.add_argument("--docs",type=Path,default=DOCS)
    parser.add_argument("--no-open",action="store_true")
    parser.add_argument("--include",type=Path,action="append",default=[],
                        help="Добавить архивную папку с исходными записями в отчёт Studio")
    a=parser.parse_args()
    if a.action in ("studio","compare"):
        docs=a.docs.expanduser().absolute()
        target=studio_report(docs,a.ac_root.expanduser().absolute(),include=a.include) if a.action=="studio" else compare(docs)
        if not a.no_open:
            subprocess.run(["/usr/bin/open",str(target)],check=True)
        print(target)
    elif a.action=="verify":
        print(f"CorsaHUD {VERSION} · проверено файлов — {verify()}")
    else:
        print(manage(a.action,a.ac_root.expanduser().absolute(),a.docs.expanduser().absolute()))
if __name__=="__main__":
    try:
        main()
    except (Failure,OSError,ValueError,KeyError,TypeError,subprocess.SubprocessError) as err:
        print("CorsaHUD · операция прервана.\n"+str(err),file=sys.stderr)
        raise SystemExit(1)

"""Build a clean macOS/CrossOver release, including a fresh, reproducible pit helper."""
from pathlib import Path
import argparse
import re
import subprocess
import tempfile

from build_view import build
from studio import FILES as STUDIO
from manager import APP, VERSION, verify
from package_core import NAME, ROOT, all_files, archive, copy, finalize, sha

ART = ('CHDigits.txt', 'CHDigits.png', 'icon.png', 'manifest.ini', 'radar-fade.png',
       'radar-open.png', 'radar-gt.png', 'ch-alert.wav', 'ch-radio.wav')
DOCS = ('README.md', 'CONTRIBUTING.md', 'CHANGELOG.md', 'docs/guide.md', 'docs/preview.png',
        'tools/manager.py', 'tools/garage.py', 'tools/pit_arrows.c')


def prepare(root):
    src = ROOT / 'src/CorsaHUD'
    dest = root / APP
    version = (src / 'manifest.ini').read_text(encoding='utf-8')
    if not re.search(r'^VERSION\s*=\s*' + re.escape(VERSION) + r'\s*$', version, re.M):
        raise ValueError('Version mismatch in manifest.ini and manager.py')
    for name in ART + ('CorsaHUD.lua',):
        copy(src / name, dest / name)
    for path in sorted(src.glob('ch_*.lua')):
        copy(path, dest / path.name)

    # Never bundle a driver-specific car registry or any prebuilt executable.
    (dest / 'garage.lua').write_text('-- Populated by the local installer.\nreturn {}\n', encoding='utf-8')
    subprocess.run(['sh', str(ROOT / 'tools/build_arrows.sh'), str(dest / 'CHPit.exe')], check=True)
    for name in DOCS + STUDIO:
        copy(ROOT / name, root / name)
    build(root / 'CorsaHUD-Laps.html')
    finalize(root)
    verify(root)


def release(output):
    output = output.resolve()
    output.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='corsahud-release-') as tmp:
        stage = Path(tmp)
        prepare(stage)
        bundle = archive(stage, NAME + '-macOS', all_files(stage), output)
    (output / 'SHA256SUMS.txt').write_text(sha(bundle) + '  ' + bundle.name + '\n', encoding='utf-8')
    return bundle


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--output', type=Path, default=ROOT / 'dist')
    print(release(parser.parse_args().output))

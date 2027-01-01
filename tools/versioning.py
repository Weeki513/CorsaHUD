"""CorsaHUD versions. The source manifest is authoritative, also in packaged apps."""
import argparse
from dataclasses import dataclass, replace
import os
from pathlib import Path
import re
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / 'src/CorsaHUD/manifest.ini'
PACKAGED = ROOT / 'apps/lua/CorsaHUD/manifest.ini'
STAGES = ('alpha', 'beta', 'rc')
NUMBER = r'(0|[1-9][0-9]*)'
PATTERN = re.compile(r'\.'.join([NUMBER]*3) + r'(?:-(alpha|beta|rc)\.([1-9][0-9]*)\.([1-9][0-9]*))?')
FIELD = re.compile(r'(?m)^[ \t]*VERSION[ \t]*=[ \t]*([^\r\n]*?)[ \t]*\r?$')


@dataclass(frozen=True)
class Version:
    major: int
    minor: int
    patch: int
    stage: str = ''
    cycle: int = 0
    build: int = 0

    @classmethod
    def parse(cls, text):
        m = PATTERN.fullmatch(text)
        if not m:
            raise ValueError('Expected X.Y.Z or X.Y.Z-(alpha|beta|rc).cycle.build')
        x, y, z, stage, cycle, build = m.groups()
        return cls(int(x), int(y), int(z), stage or '', int(cycle or 0), int(build or 0))

    @property
    def base(self):
        return f'{self.major}.{self.minor}.{self.patch}'

    def __str__(self):
        return f'{self.base}-{self.stage}.{self.cycle}.{self.build}' if self.stage else self.base

    def advance(self, change, stage='beta'):
        if stage not in STAGES:
            raise ValueError('Unknown testing stage')
        if not self.stage:
            if change == 'patch':
                return Version(self.major, self.minor, self.patch+1, stage, 1, 1)
            if change == 'minor':
                return Version(self.major, self.minor+1, 0, stage, 1, 1)
            if change == 'major':
                return Version(self.major+1, 0, 0, stage, 1, 1)
            raise ValueError('Start a patch, minor or major series first')
        if change == 'build':
            return replace(self, build=self.build+1)
        if change == 'cycle':
            return replace(self, cycle=self.cycle+1, build=1)
        if change in STAGES and STAGES.index(change) > STAGES.index(self.stage):
            return replace(self, stage=change, cycle=1, build=1)
        if change == 'finalize':
            return Version.parse(self.base)
        raise ValueError('Use build, cycle, a later stage, or finalize')

    def follows(self, previous):
        """Only one public increment at a time. No carry at patch 9 or 99."""
        return not self.stage and not previous.stage and any(
            previous.advance(change).base == self.base for change in ('patch', 'minor', 'major'))


def from_manifest(contents):
    fields = FIELD.findall(contents)
    if len(fields) != 1:
        raise ValueError('Expected one VERSION in manifest.ini')
    return Version.parse(fields[0])


def read(path):
    return from_manifest(path.read_text(encoding='utf-8'))


def current():
    return read(PACKAGED if PACKAGED.is_file() else SOURCE)


def update(path, change, stage='beta', dry_run=False):
    if path.is_symlink():
        raise ValueError('A symlink is not a source manifest')
    original = path.read_bytes()
    text = original.decode('utf-8')
    before = from_manifest(text)
    after = before.advance(change, stage)
    if not dry_run:
        field = FIELD.search(text)
        body = text[:field.start(1)] + str(after) + text[field.end(1):]
        with tempfile.TemporaryDirectory(dir=path.parent) as directory:
            tmp = Path(directory)/path.name
            tmp.write_bytes(body.encode('utf-8'))
            tmp.chmod(path.stat().st_mode & 0o777)
            if read(tmp) != after or path.read_bytes() != original:
                raise ValueError('Manifest changed during update')
            os.replace(tmp, path)
    return after


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', nargs='?', default='show',
                        choices=('show','patch','minor','major','build','cycle','beta','rc','finalize'))
    parser.add_argument('--stage', choices=STAGES, help='First test stage for a new target (default beta)')
    parser.add_argument('--dry-run', action='store_true', help='Compute without changing the source tree')
    args = parser.parse_args()
    if args.stage and args.action not in ('patch','minor','major'):
        parser.error('--stage only applies to a new target')
    try:
        if args.action == 'show':
            print(current())
        elif PACKAGED.exists() or not SOURCE.is_file():
            parser.error('Change versions only in a source checkout')
        else:
            print(update(SOURCE, args.action, args.stage or 'beta', args.dry_run))
    except (ValueError, OSError) as exc:
        parser.error(str(exc))


if __name__ == '__main__':
    main()

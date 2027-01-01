"""Local, synthetic checks for public and private CorsaHUD version transitions."""
from pathlib import Path
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))
from lupa import lua51
import manager
import package_core
import versioning as versions
from versioning import Version


def invalid(fn, *args):
    try:
        fn(*args)
    except ValueError:
        return
    raise AssertionError(args)


def hud(contents, fallback=False):
    vm = lua51.LuaRuntime(unpack_returned_tuples=True)
    vm.globals().manifest = contents
    vm.globals().hasOrigin = not fallback
    vm.execute("""
        ac={FolderID={Root='root',ScriptOrigin=hasOrigin and 'app' or nil}}
        function ac.getFolder(folder) return folder end
        local reads=0
        function io.load(name)
          reads=reads+1
          assert(reads==1)
          assert(name=='app/manifest.ini' or name=='root/apps/lua/CorsaHUD/manifest.ini')
          return manifest
        end
    """)
    utils = vm.execute((ROOT / 'src/CorsaHUD/ch_utils.lua').read_text(encoding='utf-8'))
    first = utils.version()
    assert utils.version() == first
    return first


def check():
    current = versions.current()
    assert str(current) == manager.VERSION
    assert package_core.NAME == 'CorsaHUD-'+manager.VERSION
    assert hud(versions.SOURCE.read_text()) == str(current)
    for raw in ('0.1.0', '0.1.17-beta.1.62', '0.1.18-rc.2.1', '3.4.17-beta.1.62',
                '0.2.0-alpha.1.1', '3.4.101', '0.12.199-beta.20.140'):
        assert str(Version.parse(raw)) == raw
        assert hud('[ABOUT]\r\nVERSION = '+raw+'\r\n', True) == raw
    for raw in ('3.4', 'v0.1.0', '0.01.0', '0.1.0-beta', '0.1.1-beta.01.2',
                '1.0.0-alpha.1.0', '1.0.0-rc.0.1', '0.1.0+1', '0.1.0-beta.1.1.x',
                '0.1.0/../../', '0.1.0\n', '', '0.1.0-preview.1.1'):
        invalid(Version.parse, raw)
    invalid(versions.from_manifest,'VERSION = 0.1.0\nVERSION = 0.2.0\n')
    invalid(versions.from_manifest,'[ABOUT]\nNAME = Test\n')
    base = Version.parse('0.1.99')
    assert Version.parse('0.1.100').follows(base)
    assert Version.parse('0.2.0').follows(base)
    assert Version.parse('1.0.0').follows(base)
    assert not Version.parse('0.1.99').follows(base)
    assert not Version.parse('0.1.2').follows(base)
    assert not Version.parse('0.2.1').follows(base)
    assert not Version.parse('3.4.0').follows(base)
    assert not Version.parse('0.1.100-beta.1.1').follows(base)
    assert str(Version.parse('3.4.17-beta.1.61').advance('build'))=='3.4.17-beta.1.62'
    invalid(base.advance,'build')
    invalid(base.advance,'finalize')
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp)/'manifest.ini'
        before = b'[ABOUT]\r\nNAME = Test\r\nVERSION = 0.1.99\r\n[CORE]\r\n'
        path.write_bytes(before)
        assert str(versions.update(path,'minor',dry_run=True))=='0.2.0-beta.1.1'
        assert path.read_bytes()==before
        assert str(versions.update(path,'patch','alpha'))=='0.1.100-alpha.1.1'
        for step, expected in [('build','alpha.1.2'),('beta','beta.1.1'),('build','beta.1.2'),
                               ('cycle','beta.2.1'),('rc','rc.1.1')]:
            assert str(versions.update(path,step))=='0.1.100-'+expected
            assert hud(path.read_text())==str(versions.read(path))
        kept=path.read_bytes()
        for step in ('beta','alpha','rc','major','minor','patch'):
            invalid(versions.update,path,step)
            assert path.read_bytes()==kept
        assert str(versions.update(path,'finalize'))=='0.1.100'
        assert path.read_bytes()==before.replace(b'0.1.99',b'0.1.100')
    print('PASS version transitions, numeric counters, invalid versions, HUD, package and source consistency')


if __name__ == '__main__':
    check()

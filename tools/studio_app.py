"""Create an optional Finder launcher using the local macOS AppleScript compiler."""
from pathlib import Path
import os
import plistlib
import struct
import subprocess
import tempfile

import manager

NAME='CorsaHUD Studio.app'
SCRIPT="""
on run
    try
        set here to POSIX path of (path to me)
        set folderPath to do shell script "/usr/bin/dirname " & quoted form of here
        set launcher to folderPath & "/00 Аналитика.command"
        do shell script quoted form of launcher
    on error problem
        display alert "CorsaHUD Studio" message problem as warning
    end try
end run
"""


def create(kit):
    manager.verify(kit)
    dest=kit/NAME
    if dest.exists() or dest.is_symlink():
        raise ValueError('В комплекте уже есть CorsaHUD Studio.app. Приложение оставлено без изменений.')
    with tempfile.TemporaryDirectory(dir=kit,prefix='.launcher-') as temp:
        app=Path(temp)/NAME
        subprocess.run(['/usr/bin/osacompile','-o',str(app),'-e',SCRIPT],check=True)
        info=app/'Contents/Info.plist'
        config=plistlib.loads(info.read_bytes())
        config.update(CFBundleName='CorsaHUD Studio',CFBundleDisplayName='CorsaHUD Studio',
                      CFBundleIdentifier='app.corsahud.studio',CFBundleIconFile='Studio.icns',
                      CFBundleShortVersionString=manager.VERSION.split('-',1)[0],CFBundleVersion='1',
                      CorsaHUDVersion=manager.VERSION)
        info.write_bytes(plistlib.dumps(config))
        # The existing 128px application PNG fits the native ic07 container.
        image=(kit/manager.APP/'icon.png').read_bytes()
        (app/'Contents/Resources/Studio.icns').write_bytes(
            struct.pack('>4sI4sI',b'icns',len(image)+16,b'ic07',len(image)+8)+image)
        subprocess.run(['/usr/bin/codesign','--force','--sign','-',str(app)],check=True)
        subprocess.run(['/usr/bin/codesign','--verify','--strict',str(app)],check=True)
        os.rename(app,dest)
    return dest


if __name__=='__main__':
    print(create(manager.BUNDLE))

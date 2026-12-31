"""Render documentation from the Lua draw functions with synthetic data only."""
import argparse
import base64
import json
import os
from pathlib import Path
import subprocess
import tempfile

from visuals import ROOT, js, session


def plate():
    os.chdir(ROOT)
    rt, commands = session()
    rt.globals().previewWidgets()
    art = {p.name: 'data:image/png;base64,' + base64.b64encode(p.read_bytes()).decode()
           for p in (ROOT / 'src/CorsaHUD').glob('radar-*.png')}
    icon = (ROOT / 'tools/icon.svg').read_text(encoding='utf-8')
    return """<!doctype html><html lang="ru"><meta charset="utf-8">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data:">
<style>
*{box-sizing:border-box}body{margin:0;background:#121820;color:#f6f8fb;font:600 31px -apple-system,Arial,sans-serif}
main{position:relative;width:1320px;height:394px;background:
  radial-gradient(ellipse at 51% 96%,#28384788,transparent 55%),
  linear-gradient(132deg,#1a2530,#121920 50%,#1d2832);overflow:hidden}
header{height:78px;display:flex;align-items:center;margin:0 44px;border-bottom:1px solid #b4ccde32;letter-spacing:-1.3px}
header svg{width:44px;height:44px;margin-right:13px}i{font-weight:740}em{color:#62ebac;font-style:inherit}
aside{margin-left:auto;font:600 15px -apple-system,Arial,sans-serif;letter-spacing:2px;color:#d3dfe7}
b{color:#65efae;margin:0 15px}canvas{position:absolute;inset:0;width:1320px;height:394px}
</style><main><header>""" + icon + """<i>Corsa<em>HUD</em></i>
<aside>ASSETTO CORSA<b>/</b>CSP 0.2.5</aside></header>
<canvas width="2640" height="788"></canvas></main><script>""" + js() + """
const art=""" + json.dumps(art) + """, sprites={}, toned={}, cmds=""" + json.dumps(commands) + """;
(async()=>{
  for(const [k,src] of Object.entries(art)){
    let img=new Image();img.src=src;await img.decode();sprites[k]=img;
  }
  paint(document.querySelector('canvas'),cmds,2);
})()
</script></html>"""


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--browser', default='/Applications/Google Chrome.app/Contents/MacOS/Google Chrome')
    p.add_argument('--out', type=Path, default=ROOT / 'docs/preview.png')
    p.add_argument('--scale', type=int, choices=(1, 2), default=2)
    args = p.parse_args()
    dest = args.out.resolve()
    with tempfile.TemporaryDirectory(prefix='corsahud-preview-') as tmp:
        page = Path(tmp) / 'plate.html'
        page.write_text(plate(), encoding='utf-8')
        subprocess.run([args.browser, '--headless', '--no-first-run', '--no-default-browser-check',
                        '--disable-background-networking', '--disable-component-update',
                        '--user-data-dir=' + tmp + '/profile', '--window-size=1320,394',
                        '--force-device-scale-factor=' + str(args.scale), '--hide-scrollbars',
                        '--virtual-time-budget=1200', '--screenshot=' + str(dest), page.as_uri()],
                       timeout=25, check=True)
    if not dest.is_file() or dest.stat().st_size < 30000:
        raise ValueError('Preview was not rendered')

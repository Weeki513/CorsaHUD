"""Build CorsaHUD's own tabular motorsport figures. Vector paths are in a 64 x 96 em box."""
from pathlib import Path
import argparse

ROOT=Path(__file__).resolve().parents[1]
CHARS={
    '0':'M32 11 Q54 11 54 34 V62 Q54 85 32 85 Q10 85 10 62 V34 Q10 11 32 11 Z',
    '1':'M10 27 L33 12 H36 V92',
    '2':'M10 34 Q10 11 32 11 Q54 11 54 30 C54 44 45 49 30 61 L11 78 V85 H56',
    '3':'M11 30 Q12 11 32 11 Q53 11 53 29 Q53 47 34 47 H25 M34 47 Q55 47 55 66 Q55 85 32 85 Q11 85 10 65',
    '4':'M44 92 V12 H39 L7 58 V64 H61',
    '5':'M55 12 H15 L12 46 Q19 40 32 40 Q54 40 54 61 Q54 85 32 85 Q11 85 10 66',
    '6':'M52 27 Q50 11 33 11 Q10 11 10 42 V63 Q10 85 32 85 Q54 85 54 63 Q54 42 34 42 Q19 42 10 54',
    '7':'M7 12 H54 V20 L22 90',
    '8':'M32 47 Q12 47 12 29 Q12 11 32 11 Q52 11 52 29 Q52 47 32 47 Q10 47 10 66 Q10 85 32 85 Q54 85 54 66 Q54 47 32 47 Z',
    '9':'M11 68 Q13 85 31 85 Q54 85 54 55 V33 Q54 11 32 11 Q10 11 10 33 Q10 54 30 54 Q45 54 54 42',
    'N':'M10 92 V12 H13 L51 85 H54 V4',
    'R':'M10 92 V12 H34 Q54 12 54 32 Q54 52 34 52 H11 M31 52 L55 90',
    '+':'M5 49 H59 M32 22 V76','-':'M7 49 H57',
    '.':'M32 75 V92',':':'M32 16 V36 M32 64 V84',
    '/':'M9 92 L55 4',
    '@':'M27 11 A14 14 0 1 0 27 39 A14 14 0 1 0 27 11',
    '%':'M7 90 L57 6 M14 10 Q24 10 24 23 Q24 36 14 36 Q4 36 4 23 Q4 10 14 10 M50 60 Q60 60 60 73 Q60 86 50 86 Q40 86 40 73 Q40 60 50 60',
}
def paint(folder, browser):
    from playwright.sync_api import sync_playwright
    folder.mkdir(parents=True,exist_ok=True)
    offsets=[i*(80/8192) for i in range(96)]
    shapes=[]
    for key,draw in CHARS.items():
        x=(ord(key)-32)*80+8
        width=11 if key in ('@','%') else 18 if key in '.:' else 14.6
        shapes.append(f'<path stroke-width="{width}" d="{draw}" transform="translate({x} 16)"/>')
    html='<style>*{margin:0}body{background:black}</style><svg width="8192" height="128" viewBox="0 0 8192 128"><g stroke="white" fill="none" stroke-width="14.6" stroke-linejoin="round">'+''.join(shapes)+'</g></svg>'
    with sync_playwright() as p:
        chrome=p.chromium.launch(headless=True,executable_path=browser if Path(browser).exists() else None)
        page=chrome.new_page(viewport={'width':8192,'height':128})
        page.set_content(html)
        page.screenshot(path=str(folder/'CHDigits.png'))
        for kind in ('gt','open','fade'):
            page.set_viewport_size({'width':512,'height':512} if kind=='fade' else {'width':144,'height':256})
            vector=(ROOT/'tools'/('radar-'+kind+'.svg')).read_text()
            page.set_content('<style>*{margin:0}body{background:transparent}</style>'+vector)
            page.screenshot(path=str(folder/('radar-'+kind+'.png')),omit_background=True)
        chrome.close()
    (folder/'CHDigits.txt').write_bytes(''.join(f'{a}\r\n' for a in offsets).encode('ascii'))

if __name__=="__main__":
    parser=argparse.ArgumentParser()
    parser.add_argument('target',type=Path)
    parser.add_argument('--browser',default='/Applications/Google Chrome.app/Contents/MacOS/Google Chrome')
    opt=parser.parse_args()
    paint(opt.target,opt.browser)

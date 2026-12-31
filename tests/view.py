"""Exercise the standalone viewer from file: with all outbound requests blocked."""
import argparse,sys,tempfile,shutil,csv,os
from pathlib import Path as P
from playwright.sync_api import sync_playwright
ROOT=P(__file__).resolve().parents[1]
def check(page,samples,out,ai):
    logs=[];net=[]
    page.on("pageerror",lambda err:logs.append(str(err)))
    def route(r):
        if r.request.url.startswith(('http:','https:')):net.append(r.request.url);r.abort()
        else:r.continue_()
    page.route('**/*',route)
    def openpage():
        page.goto((ROOT/'analysis/CorsaHUD-Laps.html').as_uri())
        page.wait_for_selector('#blank')
    def screenshot(k):
        if out:
            out.mkdir(exist_ok=True,parents=True)
            page.screenshot(path=str(out/(k+'.png')),full_page=True)
    openpage()
    screenshot('viewer-empty')
    page.locator('#directory').set_input_files(str(samples))
    page.wait_for_selector('#plots',timeout=6000)
    page.wait_for_timeout(100)
    assert '+2,000 с' in page.locator('#summary').inner_text(),page.locator('#summary').inner_text()
    assert page.locator('#a option').count()==2
    assert not page.locator('#debug').is_checked()
    page.locator('#chart').press('End')
    assert '1720,2' in page.locator('#distance').inner_text()
    page.locator('#chart').press('Shift+ArrowLeft')
    assert page.locator('#chart').get_attribute('aria-valuenow')=='975'
    page.locator('#swap').click()
    assert '-2,000 с' in page.locator('#summary').inner_text()
    page.locator('#zoom').click()
    assert page.locator('#zoom').get_attribute('aria-pressed')=='true'
    page.locator('#zoom').click()
    page.locator('#byTime').click()
    assert page.locator('#fieldPart').is_visible() and not page.locator('#fieldB').is_visible()
    page.locator('#byDist').click()
    assert page.locator('#fieldB').is_visible()
    page.locator('#chart').press('Home')
    page.locator('#chart').press('ArrowRight')
    assert page.locator('#chart').get_attribute('aria-valuenow')=='1'
    with page.expect_download(timeout=4000) as wait:
        page.locator('#export').click()
    with wait.value.path().open() as fp:
        table=list(csv.DictReader(fp))
    assert len(table)==1001 and abs(float(table[-1]['B_minus_A_s']))==2
    points=page.locator('#chart').bounding_box()
    page.mouse.move(points['x']+points['width']*.45,points['y']+98)
    screenshot('viewer-synthetic')
    if ai:
        page.locator('#directory').set_input_files(str(ai))
        page.wait_for_function('()=>document.querySelector("#vehicle").textContent.includes("FERRARI")',timeout=6000)
        page.wait_for_selector('#notice')
        assert not page.locator('#plots').is_visible()
        page.locator('#debug').check()
        page.wait_for_selector('#plots',timeout=4500)
        assert 'ИИ' in page.locator('#notice').inner_text()
        assert page.locator('#a option').count()>=2
        assert page.locator('#sectors button').count()>=3
        page.locator('#sectors button').nth(1).click()
        assert page.locator('#sectors button').nth(1).get_attribute('aria-pressed')=='true'
        page.locator('#sectors button').first.click()
        page.mouse.move(668,420)
        screenshot('viewer-ai')
    for width in [1024,768,430,390,320,1440]:
        page.set_viewport_size({'width':width,'height':910});page.wait_for_timeout(150)
        assert page.evaluate('document.documentElement.scrollWidth')<=width,(width,page.evaluate('document.documentElement.scrollWidth'))
        if width==390:screenshot('viewer-mobile')
    openpage()
    with tempfile.TemporaryDirectory() as z:
        f=P(z)/'bad.tsv';f.write_text('wrong')
        page.locator('#files').set_input_files([str(f)])
        page.wait_for_selector('#load')
        assert 'Не найдено' in page.locator('#load').inner_text()
        assert not page.locator('#plots').is_visible()
        src=sorted(samples.rglob('*.tsv'))
        for k,g in enumerate(src):
            if k!=6:
                (P(z)/g.name).write_text(g.read_text().replace('mercedes_sls_gt3','<b>test</b>'))
        page.locator('#directory').set_input_files(str(z))
        page.wait_for_selector('#work')
        assert not page.locator('#vehicle b').count()
        assert '<B>TEST</B>' in page.locator('#vehicle').inner_text()
        assert 'пропуск' in page.locator('#auditText').text_content()
    assert not logs,logs
    assert not net,net
    print('PASS offline load, parser, cursor, A/B swap, independent time trace, CSV, 6 widths, no network, markup rejected as HTML')
    if ai:print('PASS isolated AI data, opt-in only, sectors')
if __name__=='__main__':
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('samples',type=P)
    ap.add_argument('--out',type=P)
    ap.add_argument('--ai',type=P)
    ap.add_argument('--browser',default='/Applications/Google Chrome.app/Contents/MacOS/Google Chrome')
    a=ap.parse_args()
    with sync_playwright() as pw:
        browser=pw.chromium.launch(headless=True,executable_path=a.browser if P(a.browser).exists() else None)
        page=browser.new_page(viewport={'width':1440,'height':980},locale='ru-RU',accept_downloads=True)
        check(page,a.samples.absolute(),a.out,a.ai)
        browser.close()

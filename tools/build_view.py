"""Build the offline viewer. The only JSON island is populated locally by the optional launcher."""
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
def build(output=None):
    src=ROOT/'analysis'
    text=(src/'index.html').read_text(encoding='utf-8')
    for fragment,name in [('STYLE','style.css'),('ENGINE','laps.js'),('VIEW','view.js')]:
        body=(src/name).read_text(encoding='utf-8')
        assert '</script' not in body.lower()
        text=text.replace('/* '+fragment+' */',body)
    assert 'id="local">[]</script>' in text
    file=output or src/'CorsaHUD-Laps.html'
    file.write_text(text,encoding='utf-8')
    return file
if __name__=='__main__':print(build())

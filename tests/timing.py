"""Recalculate Lua wall time and whole-frame statistics from sanitized QA captures."""
from pathlib import Path
import csv, gzip, math, statistics, argparse, sys
ROOT=Path(__file__).resolve().parents[1]
def percentile(values,p):
    return sorted(values)[math.ceil(p*len(values))-1]
def window(trace,lo,hi):
    return [d for d in trace if (lo<=float(d["wall_s"])<hi and d["active"]=="1" and d["foreground"]=="1")]
def describe(rows):
    if not rows:raise ValueError("no foreground frames")
    ui=[float(x['ui_ms']) for x in rows]
    lua=[float(r['update_us'])+float(r['draw_us']) for r in rows if r['visible']=='1' and r['draw_us']!='' and float(r['draw_us'])>0]
    stat={
        'frames':len(rows),'fps':round(1000/statistics.mean(ui),2),'frame95_ms':round(percentile(ui,0.95),3),
        'frame99_ms':round(percentile(ui,0.99),3),
        'lua_frames':len(lua),
        'ai_frames':sum(r["ai"]=="1" for r in rows),
        'top_kmh':round(max(float(r['speed']) for r in rows),1),
    }
    for label,p in (('p50',0.5),('p95',0.95),('p99',0.99),('max',1)):
        stat['lua_'+label+'_ms']=round(percentile(lua,p)/1000,4) if lua else ''
    stat['goal']='' if not lua else 'pass' if percentile(lua,.95)<=400 and percentile(lua,.99)<=1000 else 'over'
    return stat
def summarize(folder,out=None):
    data=[]
    for f in sorted(folder.glob('*.csv.gz')):
        with gzip.open(f,'rt',encoding='utf8') as r:
            rows=list(csv.DictReader(r))
        end=math.floor(float(rows[-1]["wall_s"]))
        for lo,hi in [(2,end),(15,45),(45,75)]:
            if hi>end or hi-lo<5:continue
            data.append(dict(run=f.name[:-7],start_s=lo,end_s=hi,**describe(window(rows,lo,hi))))
    if not data:raise ValueError("no compressed timing traces")
    fp=out.open('w',encoding='utf8',newline='') if out else sys.stdout
    try:
        w=csv.DictWriter(fp,fieldnames=data[0].keys())
        w.writeheader();w.writerows(data)
    finally:
        if out:fp.close()
    return data
if __name__=="__main__":
    ap=argparse.ArgumentParser()
    ap.add_argument('--folder',type=Path,default=ROOT/'qa/timing')
    ap.add_argument('--out',type=Path)
    opt=ap.parse_args()
    summarize(opt.folder,opt.out)

"""End-to-end, synthetic only. A Race through the Lua recorder and offline archive."""
from pathlib import Path
import base64
import gzip
import json
import sys
import tempfile
from run import ROOT, lua51

sys.path.insert(0, str(ROOT/'tools'))
import studio
from studio_data import recorded_impact

signal = dict(contact=1, cars=1, segment=1, lap=1, row=7, stampMs=1020)
pulse = dict(signal, hit=.001, gain=0)
assert not recorded_impact(dict(signal, impact=0), None)
assert recorded_impact(dict(signal, impact=1), pulse)
assert not recorded_impact(signal, pulse)
assert recorded_impact(signal, dict(pulse, gain=.3))
assert recorded_impact(signal, dict(pulse, row=8))
assert recorded_impact(dict(signal, cars=2), pulse)
assert recorded_impact(signal, None)
assert recorded_impact(signal, dict(pulse, hit=None))
assert recorded_impact(dict(signal, stampMs=None), dict(pulse, stampMs=None))

def race(settings=''):
    vm=lua51.LuaRuntime(unpack_returned_tuples=True)
    vm.globals().config=settings
    return vm.execute(r"""
package.path='./src/CorsaHUD/?.lua;./tests/?.lua;'..package.path
local F=require('fixture')
local S,H=require('ch_settings'),require('ch_state')
local E,J=require('ch_engineer'),require('ch_review')
local c,s=F.car,F.sim
local was=io.save
local pointers,blocks=0,0
io.save=function(k,body,...)
  if k:match('/review/next%.txt$') then pointers=pointers+1 end
  return was(k,body,...)
end
local async=io.saveAsync
io.saveAsync=function(k,body,...)
  if k:match('/review/slot%-%d+%.rev$') then blocks=blocks+1 end
  return async(k,body,...)
end
function io.move(a,b)
  if not F.files[a] then return false end
  F.files[b]=F.files[a];F.files[a]=nil;return true
end
function ac.getSetupSpinners()
  return {{name='ABS',value=3},{name='PRESSURE_LF',value=17},{name='CAMBER_RF',value=-6},{name='FUEL',value=30}}
end
F.track='sim_ring';F.layout='short'
c.acceleration=vec3(-1.25,8,-.75)
s.raceSessionType=3;s.ambientTemperature=24;s.roadTemperature=30;s.roadGrip=.96
s.rainWetness=0;s.rainIntensity=0;s.windSpeedKmh=0
for i=1,4 do
  local other=F.add(i)
  other.position.x=8000+i*40
  c.wheels[i-1].tyreStaticPressure=17;c.wheels[i-1].load=2200
end
local o=H.new(S.decode(config))
local fuel=30
local ms=0
for lap=0,6 do
  c.previousLapTimeMs=ms
  ms=({40100,40400,44000,43000,39600,40900,41200})[lap+1]
  for i=0,399 do
    if lap==6 and i>80 then break end
    local p=i/400
    c.lapCount=lap;c.lapTimeMs=math.floor(ms*p)
    c.gas=math.sin(6*p)^2;c.brake=(i>=80 and i<120) and .75 or 0
    c.steer=50*math.cos(12*p);c.speedKmh=130+math.sin(12*p)*50
    c.gear=math.floor(c.speedKmh/45)+1
    c.splinePosition=(.0024999029+p)%1
    c.currentSector=p>=.425 and 1 or 0
    c.position=vec3(220*math.cos(2*p*math.pi),0,125*math.sin(4*p*math.pi))
    c.lapCutsCount=lap==1 and (i>=320 and 2 or i>=250 and 1 or 0) or 0
    c.isLapValid=lap~=1 or i<250;c.isLastLapValid=lap~=2
    c.isInPitlane=lap==2 and i>=375 or lap==3 and i<60
    c.isInPit=lap==3 and i<35
    c.racePosition=lap<2 and 4 or lap<4 and 5 or 2
    if lap==2 and i==35 then c.damage[0]=18 end
    if lap==3 and i==21 then
      fuel=fuel+12;c.damage[0]=0;H.tyres(o,0)
      c.compoundIndex=0;c.wheels[0].tyreStaticPressure=18
    end
    if c.isInPit then c.speedKmh=0 else fuel=fuel-.004 end
    c.fuel=fuel
    F.update(o,ms/400)
    if lap==2 and i==123 then
      E.open(o,'offer')
      local a=o.engineer
      a.plan.fuel=12;a.plan.fuelEdit=true;a.plan.body=5
      J.note(o,a,'approved')
      E.close(o)
    end
  end
end
assert(not o.rec.error and not o.rec.extError and not o.rec.reviewOff,table.concat(F.logs,' / '))
local q=o.rec.review
assert(pointers==0)
if q then
  J.flush(o.rec,false)
  assert(blocks>5 and pointers==0 and q.count==0)
end
H.finish(o)
if q then assert(pointers==1 and tonumber(F.files[q.dir..'/next.txt'])==q.pos) end
return F.files
""")


def stage(home):
    for name,txt in race().items():
        if '/CorsaHUD/' not in name:
            continue
        dest=home/name.split('/CorsaHUD/')[1]
        dest.parent.mkdir(exist_ok=True,parents=True)
        dest.write_text(txt,encoding='utf-8')
    rev=list((home/'history/review').glob('*.rev'))
    assert rev and all(f.stat().st_size<=32768 for f in rev)
    d=home/'pit'
    d.mkdir(exist_ok=True)
    target='12/S/18/17/17/17/YES/NO/NO'
    for i,step in enumerate(('accepted','matched','lane','box','verified')):
        text='Выполнено · +12 л' if step=='verified' else 'fuel=24' if step=='box' else target
        (d/f'order-1777001235000000-{i+1}.tsv').write_text(
            f'#CHPIT\t1\tch-1777001234-1\t{step}\t{text}\t{target}\t3\t0\t{1777001235+i}\n',encoding='utf-8')


def check(root):
    from studio_data import CHANNELS, ENGINEERING
    db=studio.build_catalog(root,None)
    assert db['stats']['broken']==0,db['stats']
    s,=db['runs']
    assert s['mode']==3 and s['layout']=='short' and s['places']==[4,2],s['places']
    assert s['gates'] and s['counts'][2] and s['events']
    assert {'offer','approved','accepted','matched','verified'}<={x['stage'] for x in s['orders']},s['orders']
    assert [b['status'] for b in s['laps']]==['clean','invalid','pit','pit','clean','clean','partial'],[(b['status'],b['flags']) for b in s['laps']]
    assert s['laps'][4]['ms']==39600 and sum(s['laps'][4]['sectors'])==39600
    assert s['laps'][1]['cuts'] and len(s['laps'][1]['cutMarks'])==2
    assert sum(evt['kind']=='cut' for evt in s['events'])==2
    visit,=s['stops']
    assert visit['swap'] and visit['added']==12 and visit['repairs']==[0],visit
    assert visit['stand']>0 and visit['time']>visit['stand']
    assert any(evt['kind']=='damage' for evt in s['events'])
    traces=json.loads(gzip.decompress(base64.b64decode(s['data'])))
    assert all(len(r)==len(CHANNELS) for tr in traces['tracks'] for r in tr)
    assert CHANNELS[-2:]==['gLat','gLong']
    assert all(r[-2:]==[1.25,-.75] for tr in traces['tracks'] for r in tr)
    assert all(len(r)==len(ENGINEERING) for r in traces['series'])
    assert min(b['ms'] for b in s['laps'] if b['ref'])==39600
    return s


def interrupted():
    vm=lua51.LuaRuntime(unpack_returned_tuples=True)
    vm.execute(r"""
package.path='./src/CorsaHUD/?.lua;./tests/?.lua;'..package.path
local F,J=require('fixture'),require('ch_review')
require('ch_capture')
local o={settings={history=true},vehicle={}}
local function start()
  local r={meta='#CHUD',ext={identity='test'},ring={},rows=1}
  J.sample(r,o,{},{});assert(not r.reviewOff)
  return r
end
local r=start()
local base=r.review.dir..'/'
io.save(base..'next.txt','1')
J.flush(r,false)
assert(io.load(base..'next.txt')=='1' and r.review.pos==2)
-- No final callback at all. Even a filesystem without mtimes must skip slot one.
local s=start()
assert(s.review.pos==2)
local names={}
for i=1,512 do names[('slot-%04d.rev'):format(i)]=1 end
names['next.txt']=20;names['slot-0512.rev']=30
names['slot-0999.rev']=90;names['unrelated']=95
function io.scanDir(_,_,callback)
  for name,stamp in pairs(names) do callback(name,{lastWriteTime=stamp}) end
end
io.save(base..'next.txt','511')
local t=start();assert(t.review.pos==1)
names['slot-0001.rev']=30
local u=start();assert(u.review.pos==2)
names['next.txt']=50
local v=start();assert(v.review.pos==511)
J.flush(v,true)
assert(io.load(base..'next.txt')=='512')
io.save(base..'owner.txt','another app')
local other={meta='#CHUD',ext={identity='test'},ring={}}
J.sample(other,o,{},{})
assert(other.reviewOff and not other.review)
""")


if __name__=='__main__':
    interrupted()
    for pref in ('history\t0\n','telemetry\t0\n'):
        assert not any('/review/' in k for k in race(pref))
    with tempfile.TemporaryDirectory() as tmp:
        root=Path(tmp)/'CorsaHUD'
        stage(root)
        s=check(root)
        report=studio.generate(root,None,ROOT/'studio')
        prev=studio.previous(report)
        assert studio.build_catalog(root,None,prev)['stats']['cached']==1
        assert not (report.stat().st_mode&0o077)
        assert '</script>' not in studio.encode({'a':'</script><img>'})
        assert not studio.build_catalog(root,None,limit=1)['runs'][0]['data']
        for f in (root/'telemetry/recent').glob('slot-*'):
            f.unlink()
        low=check(root)
        assert low['counts'][0]==0 and low['recorded']<s['recorded']
        assert studio.build_catalog(root,None,studio.previous(report))['runs'][0]['data']==s['data']
        slot=next((root/'history/review').glob('*.rev'))
        slot.write_bytes(slot.read_bytes()[:-8])
        assert studio.build_catalog(root,None)['stats']['broken']==1
        report.write_text('unrelated')
        try:
            studio.generate(root,None,ROOT/'studio')
            raise AssertionError('Overwrote a foreign report')
        except ValueError:
            assert report.read_text()=='unrelated'
    print('PASS Race, partial lap, incidents, compound, fuel, repairs, decisions, response, offline cache and review journal')

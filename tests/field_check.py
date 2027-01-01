"""Synthetic offline session with the actual Lua recorder. No user inputs."""
import csv
import io
import json
import os
import shutil
import sys
import tempfile
import time
import zipfile
from pathlib import Path
from run import ROOT, lua51

sys.path.insert(0, str(ROOT/'tools'))
import studio
import studio_storage as store

KEY='ch-1777001234-1'
SIM=b"""
local F=dofile('tests/fixture.lua')
local S,H=require('ch_settings'),require('ch_state')
local c,s=F.car,F.sim
function io.move(a,b)
  if not F.files[a] then return false end
  F.files[b]=F.files[a];F.files[a]=nil;return true
end
function io.deleteFile(p) F.files[p]=nil;return true end
function ac.getSetupSpinners()
  return {{name='ABS',value=3},{name='CAMBER_RF',value=-6},{name='FUEL',value=30}}
end
F.track='test_ring';F.layout='short'
c.acceleration=vec3(-.64,9,-.92)
s.raceSessionType=3;s.ambientTemperature=24;s.roadTemperature=30;s.roadGrip=.96
s.rainWetness=0;s.rainIntensity=0;s.windSpeedKmh=0
for i=1,21 do
  local other=F.add(i,'test_car_'..i)
  other.position.x=i*30
  other.isHidingLabels=true
end
local o=H.new(S.decode(config))
local other=F.cars[1]
other.gear=-1;other.brake=1;other.name='Two\\tWords';other.look=vec3(-1,0,0)
for k=1,steps do
  local v=(k-1)/120
  local p=v/40%1
  c.lapCount=math.floor(v/40);c.lapTimeMs=math.floor(p*40000+.5)
  c.previousLapTimeMs=c.lapCount>0 and 40000 or 0
  c.splinePosition=(.0024999029+p)%1
  c.currentSector=p>=.425 and 1 or 0
  c.position=vec3(220*math.cos(2*p*math.pi),0,125*math.sin(4*p*math.pi))
  other.position=vec3(c.position.x-5.25,-1.23,c.position.z+2.56)
  if k==12 then
    local a={plan={mode=1,fuel=4,tyre=1,psi={1,1,1,1},body=1}}
    require('ch_review').note(o,a,'approved')
  end
  F.update(o,1000/120)
end
assert(not o.rec.error and not o.rec.extError and not o.rec.reviewOff,table.concat(F.logs,' / '))
if o.rec.field then assert(not o.rec.field.error,table.concat(F.logs,' / ')) end
H.finish(o)
return F.files
"""


def stage(home, settings='', steps=6000):
    vm=lua51.LuaRuntime(encoding=None,unpack_returned_tuples=True)
    vm.globals()[b'config']=settings.encode()
    vm.globals()[b'steps']=steps
    for name,body in vm.execute(SIM).items():
        if b'/CorsaHUD/' in name:
            p=home/name.decode().split('/CorsaHUD/')[1]
            p.parent.mkdir(exist_ok=True,parents=True)
            p.write_bytes(body)


def check(home):
    report=studio.generate(home,None,ROOT/'studio')
    a=studio.previous(report)[KEY]
    export=a['download']
    assert export['cars']==22 and not export['partial'],export
    assert any(o['stage']=='approved' for o in a['orders'])
    path=report.parent/'exports'/export['file']
    with zipfile.ZipFile(path) as z:
        assert z.testzip() is None
        grid=json.loads(z.read('grid.json'))
        rows=list(csv.DictReader(io.StringIO(z.read('trajectories.csv').decode())))
        assert len(rows)==grid['samples']==export['samples']
        assert grid['fullFrames']==1000 and grid['nearFrames']==2000,grid['segments']
        assert grid['drivers'][1]['name']=='Two Words'
        assert grid['drivers'][0]['samples']==grid['drivers'][1]['samples']==3000
        assert grid['drivers'][21]['samples']>=1000
        assert rows[1]['gear']=='-1' and rows[1]['brake_254']=='254' and rows[1]['y_cm']=='-123'
        assert rows[1]['yaw_rad_x10000']=='-15708'
        assert rows[0]['x_cm']=='22000' and rows[1]['x_cm']=='21475'
        assert json.loads(z.read('setup_changes.json'))[0]['settings']['FUEL']==30
        assert len(z.read('driver.tsv').splitlines())>=1001
        assert len(z.read('engineering.tsv').splitlines())>=251
        assert set(x['car_id'] for x in rows)==set(map(str,range(22)))
        assert rows[-1]['stamp_ms']=='49992' or int(rows[-1]['stamp_ms'])>=49980
    return path


def check_worker():
    vm=lua51.LuaRuntime(encoding=None,unpack_returned_tuples=True)
    vm.globals()[b'config']=b''
    vm.globals()[b'steps']=1500
    raw=vm.execute(SIM.replace(b'return F.files',b"""
local root=require('ch_utils').root()
io.lastWriteTime=function()return os.time()end
function io.fileSize(p)return #F.files[p] end
function io.deleteDir(p) F.dirs[p]=nil;return true end
local scan=io.scanDir
function io.scanDir(d,m,cb)
 scan(d,m,function(n,a) a.lastWriteTime=os.time();cb(n,a) end)
end
local before=0
for k in pairs(F.files) do if k:match('/field/') then before=before+1 end end
local r=require('ch_retention')
local foreign=root..'/field/ch-1777001234-1/grid-123456.bin'
F.files[foreign]='private'
assert(r.run(root,os.time()+172800)==0)
assert(r.run(root,os.time()+172801)==before-1)
assert(F.files[foreign]=='private')
for k,v in pairs(F.files) do if k:match('/setups/') then return v end end
error('no setup saved')
"""))
    assert raw.startswith(b'#CHSETUP\t1\t') and b'CAMBER_RF=-6' in raw
    return raw


def playback(folder):
    # The Lua consumer has to understand both geometry and timing after all
    # original measurement chunks and ZIP files have been removed.
    vm=lua51.LuaRuntime(unpack_returned_tuples=True)
    vm.globals().JSON=vm.table_from({'parse':lambda s:vm.table_from(json.loads(s),recursive=True)})
    f,=folder.glob('line-*.json')
    vm.globals().record=f.read_text()
    vm.globals().name=f.name
    return vm.execute("""
local F=dofile('tests/fixture.lua')
local C=require('ch_ghost_catalog')
local T=require('ch_trail')
local d=JSON.parse(record)
local s=d.session
F.dirs.hist=true
F.dirs['hist/records']=true
F.files['hist/records/'..name]=record
local c={car=s.car,path='telemetry',cache='hist',layout=s.layout,track=s.track,patch=s.patch,
  identity=s.physics,length=s.length,line=s.offset}
local index=C.index(c)
assert(index.errors==0 and #index.old.cars==1)
c.pick=index.old.cars[1]
local b=C.load(c)
assert(b and #b.trace==1500 and b.trace[1500]==d.lap.ms)
local D=require('ch_gdata')
assert(D.valid(b.forces,b.ms))
local lat,lon=D.at(b.forces,16970)
assert(math.abs(lat-.64)<.01 and math.abs(lon+.92)<.01)
local decoded=T.decode(b.trail,b.ms)
assert(decoded and decoded.ground and T.events(b.braking,b.ms))
c.layout='different'
assert(C.load(c)==nil)
return b.ms,decoded.n
""")


def expiry(home, path):
    import manager
    assert manager.recent(home.parent)
    before=studio.previous(home/'reports/CorsaHUD-Studio.html')
    keep=home.parent/'Downloads'
    keep.mkdir()
    external=keep/'mine.zip'
    shutil.copy2(path,external)
    folder=home/'field'/KEY
    other=folder/'notes.tsv'
    other.write_text('do not delete')
    alias=folder/'grid-999999.bin'
    alias.symlink_to(external)
    foreign=folder/'grid-999998.bin'
    foreign.write_bytes(b'other')
    old=time.time()-store.TTL-30
    for f in folder.iterdir():
        if not f.is_symlink():
            os.utime(f,(old,old))
    last=next(folder.glob('*.ch2'))
    os.utime(last,(old+60,old+60))
    at=last.stat().st_mtime+store.TTL
    assert store.cleanup(home,now=at)[1:]==(0,0)
    assert path.is_file()
    # Block writes. Nothing in the raw journal may be discarded in this case.
    base=home/'history'
    base.mkdir(exist_ok=True)
    (base/'setups').symlink_to(keep,target_is_directory=True)
    result=store.cleanup(home,now=at+1)
    assert result[2] and last.is_file() and path.is_file()
    (base/'setups').unlink()
    ends,n,errors=store.cleanup(home,now=at+1)
    assert not errors and n>0 and not path.exists() and not last.exists()
    assert other.read_text()=='do not delete' and alias.is_symlink() and external.is_file() and foreign.read_bytes()==b'other'
    assert not any(p.suffix in ('.ch2','.rev') for p in folder.iterdir())
    assert playback(base/'records')==(40000,400)
    assert check_worker() in [p.read_bytes() for p in (base/'setups').glob('*.tsv')]
    db=studio.build_catalog(home,None,before,ends=ends,now=at+1)
    assert not db['runs'] and any(x.get('ms')==40000 for x in db['retained'])
    ref=next(x['gRef'] for x in db['retained'] if x.get('ms')==40000)
    assert not ref['estimate'] and ref['times'][-1]==40000 and ref['pairs'].startswith('F')
    assert store.cleanup(home,now=at+1)[1:]==(0,0)


def fragmented(home):
    stage(home)
    folder=home/'field'/KEY
    p=folder/'grid-000002.bin'
    p.write_bytes(p.read_bytes()[:-2])
    (folder/'grid-000003.bin').unlink()
    report=studio.generate(home,None,ROOT/'studio')
    a=studio.previous(report)[KEY]
    assert a['download']['partial']
    with zipfile.ZipFile(report.parent/'exports'/a['download']['file']) as z:
        g=json.loads(z.read('grid.json'))
        assert g['badParts']==[2] and g['missingParts']==1
        assert g['fullFrames']<1000 and g['segments'][0]['gapsOver150Ms']>0
        assert g['samples']>0 and z.testzip() is None


if __name__=='__main__':
    with tempfile.TemporaryDirectory() as tmp:
        parent=Path(tmp)
        home=parent/'CorsaHUD'
        stage(home)
        path=check(home)
        stamp=store.version(path)
        studio.generate(home,None,ROOT/'studio')
        assert store.version(path)==stamp
        expiry(home,path)
        fragmented(parent/'damaged')
        for pref in ('history','telemetry','field'):
            d=parent/pref
            stage(d,pref+'\t0\n',120)
            assert not (d/'field').exists()
    print('PASS synthetic grid, adaptive frequency, ZIP, expiry, setup, playback, opt-out and damaged segments')

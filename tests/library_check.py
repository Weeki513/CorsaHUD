"""Offline CHUD/CHENG rotation plus reload with a JSON boundary between workers."""
from run import lua51,ROOT
import json,sys,tempfile
from pathlib import Path
sys.path.insert(0,str(ROOT/'tools'))
from manager import recent,home
rt=lua51.LuaRuntime(unpack_returned_tuples=True)
def native(t):
    if lua51.lua_type(t)!='table':
        return t
    d={k:native(v) for k,v in t.items()}
    if d and all(k in d for k in range(1,len(d)+1)):
        return list(d.values()) if list(d)==list(range(1,len(d)+1)) else [d[i] for i in range(1,len(d)+1)]
    return d
rt.globals().JSON=rt.table_from({'stringify':lambda x:json.dumps(native(x),separators=(',',':')),'parse':lambda txt:rt.table_from(json.loads(txt),recursive=True)})
files=rt.execute("""
package.path='./src/CorsaHUD/?.lua;./tests/?.lua;'..package.path
local F=require('fixture')
local S,H,B=require('ch_settings'),require('ch_state'),require('ch_book')
local c,s=F.car,F.sim
function ac.getSetupSpinners() return {{name='PRESSURE_LF',value=17},{name='CAMBER_RF',value=-6},{name='FUEL',value=30}} end
function io.move(a,b)
  if not F.files[a] then return false end
  F.files[b]=F.files[a];F.files[a]=nil;return true
end
function ac.startBackgroundWorker(script,data,done)
  __input=data
  local fn=assert(loadfile('./src/CorsaHUD/'..script..'.lua'))
  local ok,r=pcall(fn);if not ok then error(r) end
  done(nil,r)
end
s.ambientTemperature=24;s.roadTemperature=30;s.roadGrip=.96
for j=0,3 do c.wheels[j].tyreStaticPressure=17;c.wheels[j].load=2200 end
local o=H.new(S.decode('maxMB\\t2048'))
assert(o.settings.maxMB==24)
for lap=0,5 do
  local ms=({[0]=21000,20100,20000,20200,17800,22000})[lap]
  for i=0,99 do
    c.lapCount=lap;c.lapTimeMs=math.floor(ms*i/100);c.brake=(i>=24 and i<31) and .68 or 0
    c.acceleration=vec3(-1.25,3,-.5)
    c.splinePosition=.0024999029+.01*i
    c.position=vec3(60*math.cos(.02*i*math.pi),1+.005*i,60*math.sin(.02*i*math.pi))
    c.isLapValid=lap~=4;c.isLastLapValid=lap~=5
    c.fuel=30-1.5*(lap+.01*i)
    if i==0 then c.previousLapTimeMs=F.prev or 0 end
    F.update(o,ms/100)
  end
  F.prev=ms
end
assert(o.rec.ring and not o.rec.error and not o.rec.libraryError and (o.rec.librarySaved or 0)>0,table.concat(F.logs,' | '))
H.finish(o)
-- The next load sees best and stable sessions without playing back raw slots.
c.lapCount=0;c.timestamp=0;c.fuel=30
o=H.new(S.decode(''));F.update(o,100)
local g=B.current(o)
assert(g and g.fast and g.fast.ms==20000 and g.fast.setup.CAMBER_RF==-6 and g.stable,table.concat(F.logs,' | '))
local pb=g.fast.ms
local path=require('ch_trail').decode(g.fast.trail,pb)
assert(path and not path.ground and path.stepMs<34 and path.n>=590, 'No 30 Hz PR after reload')
local Data=require('ch_gdata')
assert(Data.valid(g.fast.forces,pb),'missing 20 Hz G data after reload')
local lat,lon=Data.at(g.fast.forces,5500)
assert(math.abs(lat-1.25)<=.011 and math.abs(lon+.5)<.001)
local tr=require('ch_trail')
local events=assert(tr.events(g.fast.braking,pb),'missing brake events')
assert(#events==2 and not tr.brake(events,4700) and tr.brake(events,5000) and not tr.brake(events,6300))
local x,y,z=require('ch_trail').sampleAt(path,10000)
assert(math.abs(x+60)<.02 and math.abs(y-1.25)<.011 and math.abs(z)<.02)
assert(not g.stable.trail and g.fast.trace and #g.fast.trace==1500)
-- A faster lap without a recorded model path may set the time, but
-- must leave the last usable geometry available to a training session.
local lib=require('ch_library')
local q=o.book.query
local _,file=lib.id(q)
local stored=JSON.parse(io.load(q.cache..'/'..file))
local faster
for _,lap in ipairs(stored.laps) do if lap.ms==pb then faster=lap end end
assert(faster and faster.trail)
faster.ms=pb-10;faster.lap=20;faster.trail=nil;faster.braking=nil;faster.forces=nil;faster.trace=nil
faster.setup=stored.setups[faster.setup]
q.run='ch-1777009999-1'
q.items=JSON.stringify({laps={faster},stops={}})
assert(lib.store(q)=='OK')
o.settings.ghost=true;B.read(o,s,c,true)
local h=B.current(o)
assert(h.fast.ms==pb-10 and not h.fast.trail and h.playable and h.playable.ms==pb)
assert(tr.decode(h.playable.trail,pb) and #h.playable.trace==1500 and Data.valid(h.playable.forces,pb))
s.roadTemperature=51;B.read(o,s,c,true);assert(not B.current(o))
H.finish(o)
return F.files
""")
rt.execute((ROOT/'tests/duel.lua').read_text(), name='duel.lua')
with tempfile.TemporaryDirectory() as work:
    docs=Path(work)
    for name,body in files.items():
        if '/CorsaHUD/' not in name:continue
        dest=home(docs)/name.split('/CorsaHUD/')[1]
        dest.parent.mkdir(exist_ok=True,parents=True)
        dest.write_text(body)
    assert len(recent(docs))>1
    print("OK compact PR, 30 Hz trail with brake edges + stable setup, unmatched weather, old settings, recent slots and lap viewer")

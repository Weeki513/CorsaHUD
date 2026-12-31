-- Targeted regression for the SLS practice report. No calls to the real game.
local F=require('fixture')
local H,S=require('ch_state'),require('ch_settings')
local c,s=F.car,F.sim
s.sessionTimeLeft=1294000;s.systemTime={}
local ctx=H.new(S.decode('telemetry\t0'))
local function step(dt) F.update(ctx,dt or 40) end
step()
local l,v=ctx.laps,ctx.vehicle
assert(l.sessionLabel=='21:34')
c.brake=1;c.collisionDepth=.00274;c.collidedWith=0;c.collisionPosition=vec3(-.94,-.04,1.9)
step()
assert(v.contact and not v.carHit and not v.hits[v.hitIndex].kind)
c.damage[0]=2
step()
assert(not v.carHit and v.hits[v.hitIndex].kind=='track')
local d=F.add(1)
d.position=vec3(2,0,0)
c.collidedWith=2
step()
assert(v.carHit and v.carHit.kind=='car' and not v.carHit.damage)
c.collisionDepth=0
c.wheels[2].tyreCoreTemperature=102
c.wheels[2].tyreOutsideTemperature=72
c.wheels[2].tyreMiddleTemperature=75
c.wheels[2].tyreInsideTemperature=69
step()
assert(v.wheels[3].skin==72 and v.wheels[3].core==102)
local function finish(n,time,cuts,lastValid)
  c.lapTimeMs=time-10;c.splinePosition=.999;c.lapCutsCount=cuts;c.isLapValid=cuts==0;step()
  c.previousLapTimeMs=time;c.lastLapCutsCount=cuts;c.isLastLapValid=lastValid
  c.lapCount=n;c.lapTimeMs=2;c.splinePosition=.003;c.lapCutsCount=0;c.isLapValid=true
  step();c.lapTimeMs=90;step(88)
end
c.bestLapTimeMs=170288
finish(1,170288,1,false)
finish(2,225479,5,false)
assert(l.previous==225479 and l.previousInvalid and not l.best and not l.reference)
finish(3,190000,0,true)
assert(l.best==190000 and not l.previousInvalid)
c.lapCutsCount=1;step()
finish(4,150000,0,true)
assert(l.best==190000 and l.previousInvalid and l.previous==150000)
local geom=require('ch_layout').solve(1800,1169,100,8,100,100,'Chase')
assert(geom.mirror.y==44 and geom.signals.y==44+130*geom.k)
assert(geom.practice.x==geom.practice.y and geom.practice.x==14)
ui={}
local map=require('ch_map')
local a={}
v.speed=0;map.upcoming(a,ctx.track,v,0,42)
local scale=a.scale
v.speed=300;map.upcoming(a,ctx.track,v,.2,42)
assert(math.abs(a.scale/scale-1)<.01)
map.upcoming(a,ctx.track,v,10,42)
assert(scale/a.scale<1.12)
return 'Practice, lap validity, impact type, tyre separation, timer, geometry and map OK'

-- GT bonnet, an actual collision amid closer geometry, and a one-frame pit flag.
local F=dofile('tests/draw.lua')
local H,S,L=require('ch_state'),require('ch_settings'),require('ch_layout')
local N,P,R=require('ch_notices'),require('ch_paint'),require('ch_radar')
local c,s=F.car,F.sim
s.cameraMode=2;s.driveableCameraMode=2;s.raceSessionType=3
local o=H.new(S.decode('telemetry\t0\naudio\t0'))
F.update(o,20)
local key=L.camera(s,o.profile)
local l=L.solve(1800,1125,100,8,100,100,key)
o.layout=l
local r=l.radar
assert(key=='GT' and r.y>l.height*.5 and r.y+r.h*r.k<l.row and l.capacity>=3)
local lines={}
local drawText=ui.dwriteDrawTextClipped
function ui.dwriteDrawTextClipped(str,size,a,b,...)
  lines[str]={x=(a.x+b.x)*.5,y=a.y}
  return drawText(str,size,a,b,...)
end
s.raceFlagType=8;F.update(o,5)
assert(o.service and o.service[8])
s.raceFlagType=0;F.update(o,50)
for i=1,10 do F.update(o,500) end
H.tyres(o,0)
P.use(l.notices);N.draw(o)
assert(lines['ВЫЗОВ В БОКСЫ'].y>l.health.y+l.health.h*l.health.k)
c.isInPitlane=true;F.update(o,40);assert(o.service)
c.isInPit=true;F.update(o,20);assert(not o.service)
c.isInPit=false;c.isInPitlane=false
s.raceFlagType=9;F.update(o,20);assert(o.service and o.service[9])
s.raceFlagType=11;F.update(o,20);assert(not o.service)
s.raceFlagType=8;F.update(o,20);assert(o.service)
s.raceFlagType=0;c.resetCounter=1;F.update(o,20);assert(not o.service)
local car1,car2=F.add(1),F.add(2)
car1.position=vec3(2,0,0);car2.position=vec3(-2,0,0)
c.collisionDepth=.003;c.collidedWith=3;c.collisionPosition=vec3(-1,.5,.1)
F.update(o,10)
assert(o.vehicle.carHit and o.vehicle.carHit.with==3)
o.track={}
o.grid={cars={},nearN=2,near={
  {id=1,clearance=0,dx=2,dz=0,lookX=0,lookZ=1},
  {id=2,clearance=.17,dx=-2,dz=0,lookX=0,lookZ=1}}}
P.use(r);lines={};R.draw(o)
assert(lines['КОНТАКТ'] and lines['КОНТАКТ'].x>l.width*.5 and not lines['<30 см'])
o.grid.nearN=0;lines={};R.draw(o)
assert(lines['КОНТАКТ'])
o.t=o.t+1.2;o.grid.nearN=2;lines={};R.draw(o)
assert(lines['<30 см'] and not lines['КОНТАКТ'])
return string.format('Monza OK, GT radar y=%.1f..%.1f, row=%d, capacity=%d',r.y,r.y+r.h*r.k,l.row,l.capacity)

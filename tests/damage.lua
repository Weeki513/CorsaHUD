-- Fast, deterministic reproduction of the user's short race and controller input.
local F=dofile('tests/fixture.lua')
local H,S,L,E=require('ch_state'),require('ch_settings'),require('ch_layout'),require('ch_engineer')
local o=H.new(S.decode('telemetry\t0\n'))
local c,s=F.car,F.sim
s.raceSessionType=3
local count=0
ac.FolderID.ACAppsLua='lua/apps'
ac.AudioEvent={fromFile=function(opt)
  assert(not opt.use3D and not opt.loop)
  return {isValid=function()return true end, start=function()
    assert(opt.filename:find('ch-radio.wav',1,true))
    count=count+1
  end, isPlaying=function() return true end,dispose=function()end}
end}
local function step(dt)
  F.update(o,dt or 150)
  require('ch_notices').tick(o)
end
local a=L.solve(1800,1125,100,8,100,100,'F1',o.settings)
local b=L.solve(1800,1125,100,8,100,100,'F1',{f1RowDrop=0,f1RadarDrop=0})
assert(a.row-b.row==130 and math.abs(a.radar.y-b.radar.y-75)<.01)
assert(a.mirror.y==b.mirror.y and a.standings.y==b.standings.y and a.clock.y==b.clock.y)
assert(a.capacity>=3 and a.radar.y+a.radar.h*a.radar.k<a.row)
assert(a.row==a.map.y and a.row==a.near.y and a.row==a.health.y and a.row==a.drive.y)
c.wheels[0].toeIn=.18;c.aeroLiftFront=.92;c.aeroDrag=.45;c.aeroLiftRear=1.2
step()
c.brake=1;c.wheels[0].toeIn=1.5
step()
assert(not o.damage.event and count==0)
c.damage[0]=10;c.wheels[0].suspensionDamage=.002
step()
assert(count==0 and not o.engineer.screen and not o.susp and not o.bodyAlert)
step(350)
assert(o.damageFile and not o.damageFile.error)
local file=F.files[o.damageFile.path..'-1.tsv']
assert(file:find('suspFL') and file:find('toeFLdeg') and file:find('before\t0\t0') and file:find('after\t10\t0') and file:find('0.002',1,true))
-- Two laps left with no other service reason. Warn now, keep driving.
o.laps.total=10;o.laps.n=8;o.laps.lap=9;o.laps.p=.2;c.lapCount=8
s.sessionTimeLeft=600000
c.wheels[0].suspensionDamage=.07
step()
assert(count==1 and o.susp=='ПЛ' and not o.engineer.screen,table.concat(F.logs,'\n'))
step(800);assert(count==1 and not o.engineer.screen)
c.damage[0]=70
step()
assert(o.bodyAlert=='ПЕРЕД' and o.engineer.screen=='offer' and count==2 and o.engineer.plan.susp)
c.damage[1]=11;c.damage[2]=9
step(750)
assert(o.bodyAlert=='ПЕРЕД ЗАД СЛЕВА' and count==2)
c.speedKmh=0;c.rpm=0;c.gas=1;c.engineLifeLeft=0
step()
assert(o.failedPower and o.power=='ОТКАЗ ДВИГАТЕЛЯ' and not o.engineer.screen)
step(1300)
assert(o.power:find('НЕВОЗМОЖНО',1,true) and count==3)
H.finish(o)
-- A corroborated small reading gets more attention. Turning the wheel alone
-- or changing the DRS state must never be enough.
local D=require('ch_damage')
local x={vehicle=o.vehicle,started=true,settings={damageLog=false},t=0}
local v=x.vehicle
v.engine=1000;v.gas=.6;v.brake=0;v.slip=0;v.speed=115;v.steer=0;v.contact=false;v.driver=true
v.wheels[1].susp=0;v.wheels[1].toe=.6;v.damage={0,0,0,0};v.drsOpen=false;v.cap.drs=true
local function samples(n)
  for _=1,n do
    v.wheels[1].version=v.wheels[1].version+1;x.t=x.t+.1
    D.sample(x,c)
  end
end
samples(8)
v.wheels[1].susp=.004;v.wheels[1].toe=1.3
v.damage[1]=10;c.aeroLiftFront=.4;v.drsOpen=true
samples(10);assert(not x.damage.alert)
v.drsOpen=false;v.steer=28;samples(9);assert(not x.damage.alert)
v.steer=0;samples(12);assert(x.damage.susp=='ПЛ' and x.damage.body=='ПЕРЕД' and x.damage.alert)
v.damage[1]=0;v.wheels[1].susp=0;samples(2)
assert(not x.damage.body and not x.damage.susp)
return string.format('OK major alert vs stop, snapshots, engine failure. F1 row %d -> %d, radar center %.1f -> %.1f, slots %d',b.row,a.row,b.radar.y+98*b.k,a.radar.y+98*a.k,a.capacity)

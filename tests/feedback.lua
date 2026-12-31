-- Reported Spa cases, no game process or network access.
local F=require('fixture')
local N=require('ch_notices')
local T=require('ch_tyres')
local G=require('ch_grid')
local S=require('ch_settings')
local Cost=require('ch_cost')
local v={speed=100,pitLane=true,wheels={},compoundIndex=1}
for i=1,4 do
  v.wheels[i]={supported=true,band={lo=75,hi=100},core=80,target=26,psi=22}
end
local o={vehicle=v,t=0,started=true,settings={warn=true,health=true,audio=false}}
local function drive(seconds)
  for i=1,seconds*5 do
    o.t=o.t+.2
    for j=1,4 do T.update(v.wheels[j]) end
    N.update(o)
  end
end
drive(15);assert(not o.notices[5].pending)
v.pitLane=false;v.speed=0
drive(30);assert(o.notices.running==0)
v.speed=100
drive(58);assert(not o.notices[5].pending and v.wheels[1].pressure==-1)
v.wheels[2].core=55
v.wheels[3].psi=23.1
v.wheels[4].psi=26
drive(21);assert(not o.notices[5].pending)
drive(2);assert(o.notices[5].mask==1 and o.notices[5].pending)
drive(10);assert(o.notices[5].mask==5)
v.pitLane=true;drive(1);assert(not o.notices[5].pending and o.notices.running==0)
v.pitLane=false;v.wheels[3].blown=true;drive(1)
assert(o.notices[1].pending and not o.notices[5].pending)
v.wheels[3].blown=false;v.compoundIndex=2;drive(8)
assert(o.notices.running<8.1 and not o.notices[5].pending)
local g=G.new({})
local cfg=S.decode('')
local c=F.add(1)
local function rear(m,t)
  c.position.z=-m
  G.tick(g,F.sim,F.car,{preset={standings=false}},cfg,t)
end
rear(17,0);assert(g.nearN==0)
rear(15.5,.1);assert(g.nearN==1 and g.near[1].lz==15.5)
rear(18.4,.2);assert(g.nearN==1)
rear(18.6,.3);assert(g.nearN==0)
local meter=Cost.new()
local sim={carsCount=24,fps=90,cpuOccupancy=75,physicsLate=0}
for i=1,481 do
  F.sim.time=F.sim.time+(i==8 and 660 or 10)
  sim.fps=i==8 and 47 or 90;sim.cpuOccupancy=i==8 and 99 or 75
  Cost.add(meter,i,os.preciseClock()-(i==13 and .008 or i==7 and .003 or 0),false,nil,.000034,nil,.000012,nil,nil,i==7 and .002 or nil,i==13 and 'image' or nil)
  Cost.add(meter,i,os.preciseClock(),true,sim,nil,{full=.000040,near=.000061,map=.000102,radar=i%2==0 and .0001 or 0,mirror=.000155})
end
local report=F.logs[#F.logs]
assert(F.logs[#F.logs-1]:find('longestMs=660.00 frame=8 prevHudMs=3.000 prevRecord=2.000',1,true))
assert(report:find('hudFrame=13 fps=90.00',1,true) and report:find('pit=image',1,true))
assert(report:find('fpsFrame=8 fps=47.00',1,true))
assert(report:match('fpsFrame=8 .-prevHudMs=3%.000 prevRecord=2%.000 prevDraw=0%.000'))
assert(report:find('fps_min=47.00 cpuOccupancy_max=99.00',1,true))
assert(report:find('detail ms fullMap=0.040 nearMap=0.061 radarCalc=0.012',1,true))
assert(report:find('within draw ms map=0.102 radar=0.050 mirror=0.155',1,true))
return 'Spa: pressure warmup, pit reset, puncture, radar thresholds and performance log OK'

local F=require('fixture')
local S=require('ch_strategy')
local O=require('ch_order')
local o={settings={reserve=.5},profile={type=3},t=20,started=true,
  laps={lap=3,n=2,p=.5,total=12,rate=3,range=4},vehicle={fuel=12,tank=85,wheels={},damage={0,0,0,0}},
  forecast={samples=27,remaining=9.5,rate=3,laps=3,cost={}}}
local a={acceptedAt=1,saved={mode=1,lap=5,psi={0,1,0,0},fuel=14},reason='fuel'}
assert(not S.review(o,a))
o.t=31;assert(not S.review(o,a))
o.t=33;local plan,label=S.review(o,a)
assert(label=='Расход вырос' and plan.psi[2]==1 and a.saved.fuel==14 and S.fuel(o,plan)==18)
assert(not S.review(o,a))
o.laps.rate=2.4;o.laps.range=5;a.saved.fuel=18
assert(not S.review(o,a))
o.t=46;plan,label=S.review(o,a)
assert(label=='Расход снизился' and a.saved.fuel==18 and S.fuel(o,plan)==12)
o.vehicle.fuel=5;o.laps.rate=3;o.laps.range=5/3
assert(not S.review(o,a))
o.t=49;plan,label=S.review(o,a)
assert(label=='Раньше в боксы' and plan.lap==3 and a.saved.lap==5)
local v=o.vehicle
for i=1,4 do v.wheels[i]={static=16,susp=0} end
local order={target={3,'S',17,16,16,16,'NO','NO','NO',index=0,replace=true},check=true,startSet=1}
o.order=order;v.pitLane=true;v.pitBox=true;v.speed=0;v.compoundIndex=1
O.update(o,{},true)
v.fuel=v.fuel+3;v.compoundIndex=0
o.t=52;O.update(o,{},true);assert(order.check)
v.wheels[1].static=17;O.update(o,{},true);assert(order.check)
o.t=54;O.update(o,{},true);assert(order.stage=='verified')
-- Medium → Medium in offline Practice. Native compound/set events may
-- remain unchanged. Refuelling alone or fluctuating hot PSI proves nothing.
v.compoundIndex=1;o.tyreSet=0;o.profile.type=1;v.fuel=28.5552
for i=1,4 do v.wheels[i].static=16 end
order={target={3,'M',19,20,18,19,'NO','NO','NO',index=1,replace=true},check=true}
o.order=order
assert(not O.sameCompoundChange(o));O.update(o,{},true)
v.wheels[1].psi=29;v.fuel=31.5552
o.t=70;assert(not O.sameCompoundChange(o));O.update(o,{},true);assert(order.check and not order.stable)
for i=1,4 do v.wheels[i].static=order.target[i+2] end
assert(O.sameCompoundChange(o));o.tyreSet=1;assert(not O.sameCompoundChange(o))
o.t=75;O.update(o,{},true)
o.t=77;O.update(o,{},true);assert(order.stage=='verified')
return 'OK replan economy, higher fuel, unreachable lap, independent service checks including static PSI'

local F=require('fixture')
local S,E,Order,Plan=require('ch_strategy'),require('ch_engineer'),require('ch_order'),require('ch_pit_plan')
local v={driver=true,pitBox=true,pitLane=true,speed=0,fuel=30,tank=120,compoundIndex=1,compound='M',
  wheels={{static=19},{static=19},{static=18},{static=18}},damage={0,0,0,0}}
local l={n=0,p=.04,lap=1,rate=nil}
local o={t=0,profile={type=1},vehicle=v,laps=l,started=true,settings={engineer=true,reserve=.5,warn=false,pitKeys=true}}
local c,s=F.car,F.sim
function ac.getSetupSpinners() return {{name='FUEL',value=30}} end
do
  local test={t=0,profile={type=1},vehicle=v,laps={n=0,p=.04,lap=1,low=true},started=true,settings=o.settings}
  v.fuel=4
  S.update(test,s)
  v.pitBox=false;v.pitLane=false;v.speed=70;v.fuel=3.9
  for i=1,25 do test.t=i*.25;S.update(test,s);E.update(test,s,true) end
  assert(test.laps.low and test.practice.litres==4 and not test.forecast.practiceRate
    and not test.engineer.screen and not test.order)
  test.laps.p=.41;test.laps.rate=1.5;v.fuel=3.5
  S.update(test,s);E.update(test,s,true)
  assert(test.forecast.practiceDue and test.engineer.screen=='offer' and test.engineer.plan.fuel==1)
  v.pitBox=true;v.pitLane=true;v.fuel=30;v.speed=0
end
local function frame()
  o.t=o.t+.25;S.update(o,s);E.update(o,s,true)
end
frame()
v.pitBox=false;v.pitLane=false;v.speed=120;l.p=.6;l.n=6;l.lap=7
v.fuel=9.9;l.rate=3;frame()
assert(not o.forecast.practiceDue and o.practice.litres==30)
v.fuel=9;frame()
local a=o.engineer
assert(o.forecast.practiceDue and a.screen=='offer' and a.plan.fuel==22 and a.plan.tyre==0)
assert(a.plan.practiceTarget==30 and a.plan.arrival>7.6 and a.plan.arrival<7.8)
local old=a.plan.fuel
a.screen=nil;a.folded=true
l.p=.6;l.n=7;l.lap=8;v.fuel=6;frame()
assert(a.screen=='offer' and a.plan.fuel==old+3 and a.plan.practiceVisit==8)
a.tyres={{code='S',id=0},{code='M',id=1}};a.current=2

local t=assert(Plan.target(o,a,a.plan))
assert(t[1]==25 and t[2]=='NONE' and not t.replace)
local raw={0,'M',19,19,18,18,'NO','NO','NO',cursor=0,preset=1}
local state={}
for i=1,20 do
  local sample={};for k,x in pairs(raw) do sample[k]=x end
  local seq=assert(Plan.next(t,sample,state))
  if seq=='' then break end
  for key in seq:gmatch('.') do
    if key=='D' then raw.cursor=raw.cursor+1
    elseif key=='U' then raw.cursor=raw.cursor-1
    elseif raw.cursor==1 and key=='R' then raw[1]=raw[1]+1
    elseif raw.cursor==2 and key=='L' then raw[2]=({M='S',S='NOCHANGE'})[raw[2]]
    else error('unexpected edit: '..key) end
  end
end
assert(raw[1]==25 and raw[2]=='NOCHANGE' and Plan.match(t,Plan.normalize(t,raw)))
o.order={target=t,check=true,receipt='+25 л'}
v.pitLane=true;v.pitBox=true;v.speed=0;v.fuel=4.7
Order.update(o,s,true);v.fuel=29.7;o.t=o.t+1;Order.update(o,s,true)
o.t=o.t+2;Order.update(o,s,true);assert(o.order.stage=='verified')
frame();v.pitLane=false;v.pitBox=false;frame()
assert(not o.forecast.practiceDue and o.forecast.practiceTarget==30)
-- A blank plan stays editable without replacing a receipt or changing AC.
local prior=o.order
E.open(o);a=o.engineer
a.plan.fuel=0;a.plan.fuelEdit=true;a.plan.tyre=0
E.confirm(o);assert(o.order==prior and a.screen=='edit' and a.cursor==3 and a.empty)
E.move(o,1,0);assert(a.plan.fuel==1 and not a.empty)
local fu=assert(Plan.target(o,a,a.plan))
assert(fu[1]==1 and not fu.replace)
s.fuelConsumptionRate=0;frame();assert(not o.forecast.practiceDue and S.fuel(o,a.plan)==0)
return 'OK Practice 30 L, 3 laps +22, missed box +25, NOCHANGE, service, empty R3 guard'

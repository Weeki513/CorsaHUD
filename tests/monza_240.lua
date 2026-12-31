-- Identical synthetic laps must teach the same data at all notification levels.
local F=dofile('tests/draw.lua')
local K,T=require('ch_corner'),require('ch_trainer')
local S,N=require('ch_settings'),require('ch_notices')
local View,Paint=require('ch_engineer_view'),require('ch_paint')
assert(S.decode('').trainerMode==3)
assert(S.decode('trainer\t0').trainerMode==1 and S.decode('trainer\t1').trainerMode==3)
assert(S.decode('trainer\t0\ntrainerMode\t4').trainerMode==4)
assert(S.decode('trainerMode\t2\ntrainer\t0').trainerMode==2)
for _,bad in ipairs({'0','-1','1.5','5','x'}) do assert(S.decode('trainerMode\t'..bad).trainerMode==3) end
for i=1,4 do
  local cfg=S.decode('trainerMode\t'..i)
  assert(S.decode(S.encode(cfg)).trainerMode==i)
  S.reset(cfg,'car');assert(cfg.trainerMode==3)
end
local zones={}
for i=1,3 do zones[i]={key='T'..i..'-1',name='Turn '..i,start=900,last=950} end
require('ch_circuit').build=function()return zones end
local function sample(i,loss,n)
  return {key=zones[i].key,name=zones[i].name,sector=i-1,id='fact',title='Turn '..i,short='Measured',
    detail='Test',weight=math.abs(loss),loss=loss,n=n,confident=n>=3,row={10000+loss}}
end
local a,b,c=sample(1,499,6),sample(2,500,3),sample(3,1250,2)
local choices={zones=zones,results={[a.key]=a,[b.key]=b,[c.key]=c}}
assert(K.pick(choices,nil,nil,500)==b)
assert(K.pick(choices,nil,0,500)==nil and K.pick(choices,nil,2,500)==nil)
assert(K.pick(choices,nil,2)==c and K.pick(choices)==c)
local gain=sample(1,-900,4);choices.results[a.key]=gain
assert(not K.pick(choices,nil,0,500))
local previous=sample(1,1900,4)
assert(K.pick(choices,previous,0).id=='progress' and not gain.change and gain.id=='fact')
local sim={carsCount=1,lapSplits={[0]=0,[1]=.1,[2]=.2}}
local function create(mode,disabled)
  local o={settings=S.decode('trainerMode\t'..mode),t=0,laps={hasLine=true,n=1,segment=1,begin=true,sector=0,sectors=3,ms=0,p=0},
    vehicle={driver=true,speed=120,brake=0,gas=.8,steer=0,compound='M',compoundIndex=1,wheels={{},{},{},{}},damage={}},
    profile={profile='GT3',type=1},started=true,tyreSet=0,track={length=1000,start=0}}
  if disabled then o.settings.engineer=false;o.settings.warn=false;o.settings.coach=false end
  o.layout=require('ch_layout').solve(1800,1125,100,8,100,100,'GT',o.settings)
  T.update(o,sim,{})
  return o
end
local function step(o,ms,index)
  local l=o.laps
  o.t=ms*.001;l.ms=ms;l.p=ms*.0001;l.sector=index
  T.update(o,sim,{})
end
local plays=0
N.play=function(_,two,why) assert(not two and why=='trainer-fact');plays=plays+1 end
local function render(o) Paint.use(o.layout.advisor);View.draw(o) end
for mode=1,5 do
  local disabled=mode==5
  local o=create(disabled and 3 or mode,disabled)
  local l,t=o.laps,o.trainer
  local r=t.run
  plays=0
  for i=1,3 do
    local rec=({a,b,c})[i]
    r.results[rec.key]=rec;r.packet.turns[rec.key]=rec.row
    for ms=(i-1)*1000+100,i*1000-100,100 do step(o,ms,i-1) end
    if i<3 then
      step(o,i*1000-10,i-1);step(o,i*1000,i)
      assert(t.group.laps==0 and t.run==r)
    else
      l.crossed=true;l.n=2;l.previous=3000;o.finished=true
      step(o,0,0)
    end
    if mode==4 then
      assert(t.tip and t.tip.title:sub(1,2)=='S'..i and t.tip.key==rec.key)
    elseif i<3 or mode==1 or disabled then assert(not t.tip)
    else assert(t.tip and t.tip.key==(mode==2 and b.key or c.key)) end
    render(o);render(o)
    if mode==4 and i==1 then
      local tip=t.tip
      step(o,1040,0);step(o,1080,1)
      assert(t.tip==tip)
    end
  end
  assert(plays==({0,1,1,3,0})[mode])
  assert(t.last==c and t.group.laps==1 and not t.run and t.results==r.results)
  for _,z in ipairs(zones) do assert(t.group.turns[z.key].count==1) end
  assert(not c.announced and not b.announced)
  o.t=25;l.crossed=false;T.update(o,sim,{});assert(not t.tip)
end
do
  local o=create(4)
  local t=o.trainer
  local g,r=t.group,t.run
  r.results[a.key]=a
  for ms=100,900,100 do step(o,ms,0) end
  step(o,1000,1);assert(t.tip)
  local before=plays
  o.settings.trainerMode=1;render(o);assert(plays==before)
  T.sync(o);assert(not t.tip and not t.untilTime and g==t.group and t.run==r)
  o.settings.trainerMode=4;step(o,1010,1);assert(not t.tip and t.run==r)
  o.settings.telemetry=false;step(o,1020,1);assert(not o.trainer.file)
  o.online=true;step(o,1030,1);assert(not o.trainer)
end
-- A missing channel or a short recorded interruption excludes that
-- turn, then the same lesson can continue without muting the whole lap.
do
  local o=create(3)
  local t=o.trainer
  local r=t.run
  assert(t.badge:find('0/3',1,true))
  o.vehicle.steer=nil;step(o,500,0)
  assert(t.run==r and r.gap and t.badge=='Жду телеметрию')
  o.vehicle.steer=0;step(o,560,0)
  assert(t.run==r and not r.gap and r.sectorBad)
  o.laps.segment=2;o.laps.begin=false;o.laps.resumed=true
  step(o,1250,0)
  assert(t.run==r and r.segment==2 and r.avoid>r.p)
  o.vehicle.pitLane=true;step(o,2000,0)
  assert(not t.run and t.badge=='Тренер · боксы')
  o.vehicle.pitLane=false;o.laps.visited=true;step(o,2600,0)
  assert(not t.run and t.badge=='Тренер · выезд')
end
-- Exercise the actual settings tab and its save path.
do
  local H=require('ch_state')
  local o=H.new(S.decode(''));F.update(o,16)
  local opts=require('ch_options')
  ui.beginTabItem=function(label) return label=='Инженер' end
  for _,i in ipairs({4,1,2,3}) do
    local seen=0
    ui.radioButton=function(key)
      if key:match('##trainer%d$') then seen=seen+1 end
      return key:match('##trainer'..i..'$')~=nil
    end
    opts.draw(o,{},{});assert(seen==4 and o.settings.trainerMode==i and o.settings.dirty)
    assert(S.save(o.settings) and S.load().trainerMode==i)
  end
  ui.radioButton=function()return false end
  ui.checkbox=function(key) return key:find('Статус тренера',1,true)~=nil end
  opts.draw(o,{},{});assert(o.settings.trainingStatus==false and S.save(o.settings) and not S.load().trainingStatus)
  ui.beginTabItem=function(label) return label=='Приборы' end
  o.settings.ghost=true
  ui.checkbox=function(key) return key:find('Ориентир на другом',1,true)~=nil end
  opts.draw(o,{},{});assert(o.settings.ghostFallback==false and S.save(o.settings) and not S.load().ghostFallback)
end
return 'PASS trainer modes, default, migration, threshold, sector jitter, finish, identical collection, sound, settings UI'

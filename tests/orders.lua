-- Uses the actual transaction with deterministic simulator, OCR and key relay doubles.
local F=require('fixture')
local O,M,P=require('ch_order'),require('ch_pit_menu'),require('ch_pit_plan')
local s,c=F.sim,F.car
s.isWindowForeground=true;c.physicsAvailable=true;c.isUserControlled=true
ac.FolderID.ACAppsLua='apps';F.files['apps/CorsaHUD/CHPit.exe']='test'
ac.ScreenshotFormat={BMP=1}
local raw,shots,keys,drift,wrong,o
function os.runConsoleProcess(opts)
  F.files[o.order.ack]='ready'
end
function io.move(src,dst)
  local k=F.files[src]:sub(4,4)
  keys=keys+1
  if not s.needsDPad then s.needsDPad=true;assert(k=='D')
  elseif k=='D' then raw.cursor=raw.cursor+1
  elseif k=='U' then raw.cursor=raw.cursor-1
  else
    local i=raw.cursor
    if i>6 then
      assert(i>6+(raw.wings or 0),'attempted to adjust a protected control')
      i=i-(raw.wings or 0)
    end
    assert(i>=1 and i<=9)
    if i==2 then raw[i]=k=='R' and 'M' or 'NONE'
    elseif i>=7 then raw[i]=k=='R' and 'YES' or 'NO'
    else raw[i]=raw[i]+(k=='R' and 1 or -1) end
  end
  assert(raw.cursor<=9+(raw.wings or 0) and raw.cursor>=0)
  F.files[o.order.ack]='ok';return true
end
function ac.makeSimpleScreenshot(fmt,cb) cb(nil,'fixture') end
function M.read()
  shots=shots+1
  if drift and raw[1]==17 and raw.cursor==1 then
    raw.cursor=2;drift=false
    if wrong then raw[9]='YES' end
  end
  local copy={}
  for k,v in pairs(raw) do copy[k]=v end
  return copy
end
local function tick()
  F.advance(33);o.t=o.t+.033;O.update(o,s,true)
end
local function drain(stage)
  for i=1,1000 do tick();if not o.order.active then break end end
  assert(o.order.stage==stage,table.concat(F.logs,' / ')..' '..tostring(o.order.message))
  s.needsDPad=false
end
local function run(manual,foreign,through)
  local v={driver=true,speed=130,fuel=8,tank=120,compoundIndex=1,compound='M',
    wheels={{static=16},{static=16},{static=16},{static=16}},damage={0,0,0,0}}
  local a={tyres={{id=1,code='M'}}}
  o={t=0,profile={type=1},vehicle=v,settings={engineer=true,enabled=true,warn=false,pitKeys=true},engineer=a,laps={},tyreSet=1}
  raw={9,'NONE',16,16,16,16,'NO','NO','NO',cursor=0,preset=1,x=5,y=8}
  shots,keys,drift,wrong=0,0,true,foreign
  O.submit(o,a,{fuel=22,tyre=1,psi={3,4,2,3},body=1})
  drain(foreign and 'stopped' or 'matched')
  if foreign then assert(raw[9]=='YES' and raw[1]==17 and keys==10);return end
  assert(raw[1]==22 and raw[2]=='M' and raw[4]==20 and o.order.decisions.resyncs==1)
  if through then
    v.pitLane=true;v.speed=60;tick();v.pitLane=false;tick()
    assert(o.order.stage=='missed' and o.order.closed and o.retire and not o.inMenu)
    raw.cursor=0;o.t=o.t+.65;drain('cleared')
    assert(raw[1]==0 and not o.engineer.saved)
    return
  end
  v.pitBox=true;v.pitLane=true;v.speed=0;v.fuel=7.8;tick()
  v.fuel=v.fuel+22;o.tyreSet=2
  for i=1,4 do v.wheels[i].static=raw[i+2] end
  for i=1,50 do tick() end
  assert(o.order.stage=='verified' and o.retire and not o.inMenu)
  assert(o.order.message:find('M 19/20/18/19',1,true))
  o.t=o.t+81;tick();v.pitBox=false;v.pitLane=false;v.speed=80
  if manual then raw[1]=14 end
  raw.cursor=0
  drain(manual and 'kept' or 'cleared')
  assert(raw[1]==(manual and 14 or 0) and raw[2]==(manual and 'M' or 'NONE'))
  local prior=keys
  v.pitBox=true;v.pitLane=true;tick();tick();assert(keys==prior and not o.inMenu)
end
run(false,false);run(true,false);run(false,true);run(false,false,true)
-- Same nine requested values, different physical menus. Exercise both
-- directions, the extra fields, and the menu ownership guard.
for wings=0,8 do
  local a=o.engineer
  o.vehicle.pitBox=false;o.vehicle.pitLane=false
  O.reset(o)
  raw={0,'NONE',18,18,18,18,'NO','NO','NO',cursor=0,preset=1,x=1,y=1,
    wings=wings,aero=wings>0 and string.rep('+0(5)/',wings) or nil}
  local control=raw.aero
  shots,keys,drift,wrong=0,0,false,false
  O.submit(o,a,{fuel=3,tyre=0,psi={0,0,0,0},body=5,susp=true,engine=true})
  drain('matched')
  assert(raw[1]==3 and raw[7]=='YES' and raw[8]=='YES' and raw[9]=='YES' and raw.aero==control)
  assert(raw.cursor==9+wings)
  local target=P.neutral(o.order.target)
  local orig=o.owner.raw
  local state={}
  assert(P.next(target,orig,state)==string.rep('U',8+wings))
  if wings>0 then
    local changed={}
    for k,v in pairs(orig) do changed[k]=v end
    changed.aero='+1(6)'
    assert(not P.recover(target,changed,state) and not P.belongs(orig,changed))
    assert(not P.next(target,changed,state))
    changed.aero=control;changed.cursor=7
    assert(P.recover(target,changed,state))
    P.resume(state)
    assert(P.next(target,changed,state)=='UUUUUU')
  end
end
-- A saved keep-tyres order can be changed directly on a pressure row.
-- No keystroke until confirmation. Leave fuel, repairs, wings and the
-- three unedited corners exactly as approved.
do
  local E=require('ch_engineer')
  s.raceSessionType=3
  local v={driver=true,speed=130,fuel=12,tank=90,compoundIndex=1,compound='M',
    wheels={},pressureRules={},rulesCompound=1,damage={36,0,0,0}}
  for i,value in ipairs({18,20,17,20}) do
    v.wheels[i]={static=value}
    v.pressureRules[i]={min=15,max=35,step=1}
  end
  local a={tyres={{id=1,code='M',text='Medium'}},current=1,index=1,cursor=1,nextInput=0}
  o={t=0,started=true,profile={type=3},vehicle=v,settings={engineer=true,enabled=true,warn=false,pitKeys=true},
    engineer=a,laps={lap=4,n=3,p=.3,total=7},tyreSet=1,damage={bm=1}}
  raw={6,'NONE',18,20,17,20,'YES','NO','NO',cursor=0,preset=1,x=1,y=1,wings=2,aero='+0(5)/+0(6)'}
  shots,keys,drift,wrong=0,0,false,false
  E.open(o)
  assert(a.plan.tyre==0 and a.plan.body==5)
  a.plan.fuel=6;a.plan.fuelEdit=true
  E.confirm(o);drain('matched')
  local old=a.saved
  E.open(o);a.cursor=8
  keys=0
  E.move(o,-1,0)
  assert(E.value(a,8):find('19 PSI') and a.plan.psi[4]==-1 and a.plan.tyre==1)
  assert(require('ch_messages').stop(a).tyres:find('20 → 19 PSI'))
  assert(old.tyre==0 and old.psi[4]==0 and keys==0 and not o.order.active)
  raw.cursor=0
  E.confirm(o);drain('matched')
  assert(P.signature(raw)=='6/M/18/20/17/19/YES/NO/NO@+0(5)/+0(6)')
  assert(old.tyre==0 and P.summary(o.order.target)=='6/M/18/20/17/19/YES/NO/NO')
  -- An additional confirmed correction must preserve the approved
  -- repair, minimum fuel and the manual RR setting. No automatic submit.
  local before=keys
  local rr=v.wheels[4];rr.psi=27;rr.core=85;rr.target=26;rr.band={lo=75,hi=100}
  o.stint={correct=8,planned=8,revision=1,{},{},{},{delta=-1,measured=27,error=1}}
  E.update(o,s,true)
  assert(a.screen~='offer' and a.saved.psi[4]==-1 and keys==before)
  local lf=v.wheels[1];lf.psi=24;lf.core=85;lf.target=26;lf.band={lo=75,hi=100}
  o.stint={correct=9,planned=9,revision=1,{delta=2,measured=24,error=-2},{},{},o.stint[4]}
  E.update(o,s,true)
  assert(a.screen=='offer' and a.plan.body==5 and a.plan.fuel==6 and a.plan.psi[1]==2 and a.plan.psi[4]==-1)
  assert(not o.order.active and a.saved.psi[1]==0 and keys==before)
  E.move(o,0,1)
  local draft=a.plan
  o.stint[1].delta=3;o.stint.revision=2
  E.update(o,s,true)
  assert(draft==a.plan and a.plan.psi[1]==2 and a.plan.psi[4]==-1 and a.plan.fuel==6)
  v.wheels[4].static=21
  assert(not P.target(o,a,a.saved))
end
-- A garage step of two may still advance by one in the native menu.
for _,step in ipairs({1,2}) do
  local state={}
  local target={0,'M',18,20,17,18,'NO','NO','NO',sku={'NONE','M'},steps={[6]=2}}
  local function snapshot(psi)
    return {0,'M',18,20,17,psi,'NO','NO','NO',cursor=6,preset=1}
  end
  assert(P.next(target,snapshot(20),state)=='L')
  if step==1 then assert(P.next(target,snapshot(19),state)=='L') end
  assert(P.next(target,snapshot(18),state)=='')
end
-- The driver's R3 is necessary to withdraw a now redundant fuel-only stop.
-- A later manual edit supersedes our receipt, even after that R3.
for _,manual in ipairs({false,'fuel','pressure'}) do
  s.raceSessionType=3
  local v={driver=true,speed=100,fuel=35,tank=65,compoundIndex=1,compound='M',
    wheels={{static=18},{static=18},{static=18},{static=18}},damage={0,0,0,0}}
  local a={tyres={{id=1,code='M'}},screen='offer',mode=1}
  local saved={mode=1,lap=5,fuel=manual and 9 or 1,tyre=0,psi={0,0,0,0},body=1}
  o={t=40,profile={type=3},vehicle=v,settings={engineer=true,enabled=true,warn=false,pitKeys=true,reserve=.5},
    engineer=a,started=true,laps={total=12,lap=3,n=2,p=.5,rate=3,range=35/3,plan=5,raceFuel={established=true}},
    forecast={rate=3,endLap=12,split=2.5,remaining=9.5,samples=24,raceDue=false,surplus=6.5},tyreSet=1}
  raw={0,'NONE',18,18,18,18,'NO','NO','NO',cursor=0,preset=1,x=1,y=1}
  shots,keys,drift,wrong=0,0,false,false
  O.submit(o,a,saved);drain('matched');a.saved=saved;assert(O.canRecall(o,saved))
  local before=keys;a.screen=nil
  local S=require('ch_strategy')
  assert(not S.review(o,a));o.t=o.t+14;o.forecast.split=3;o.forecast.remaining=9
  o.laps.p=0;o.laps.n=3;o.laps.lap=4
  local revised=S.review(o,a);assert(revised and revised.retract and keys==before)
  a.screen='offer';a.plan=revised;raw.cursor=0
  if manual=='fuel' then raw[1]=6 elseif manual=='pressure' then raw[5]=19 end
  require('ch_engineer').confirm(o);drain(manual and 'kept' or 'cleared')
  assert(raw[1]==(manual=='pressure' and 9 or manual and 6 or 0))
  if manual then assert(keys==before+1) end
  assert(not a.saved and not o.laps.plan and not o.owner and not o.inMenu)
end
return 'OK +9 to +17 with cursor shift, resume +22 M 19/20/18/19, 81s box, neutral, manual preserved, foreign row stopped'

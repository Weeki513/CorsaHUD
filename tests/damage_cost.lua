-- Offline CPU comparison. No real SSD, game, renderer or mixer. Includes
-- formatting the two TSV measurements and the request to a mock saveAsync.
local F=dofile('tests/fixture.lua')
local D=require('ch_damage')
local v={wheels={{},{},{},{}},engine=1000,gearbox=0,damage={0,0,0,0},cap={drs=true},drsOpen=false,
  speed=145,steer=5,rpm=11020,driver=true,stamp=0,gain=0,hits={},hitIndex=1}
for j=1,4 do local w=v.wheels[j];w.susp=0;w.toe=j%2==1 and .1 or -.1;w.version=0 end
local c=F.car
c.aeroLiftFront=1.1;c.aeroLiftRear=1.2;c.aeroDrag=.45
for i=0,3 do c.wheels[i].toeIn=.25 end
local num=require('ch_utils').num
local function trial(enabled,stride,n)
  local o={vehicle=v,settings={damageLog=true},started=true,serial=1,t=0,laps={lap=8},profile={id='f1_2020_mercedes'},track={id='spa'}}
  v.damage[1]=0;v.wheels[1].susp=0;F.files={};F.logs={}
  local times={}
  local start=os.clock()
  for i=1,n do
    o.t=i/120;v.stamp=o.t*1000
    if i%4==1 then
      v.wheels[1].version=i
      if enabled then for k=1,4 do v.wheels[k].toe=num(c.wheels[k-1].toeIn) end end
    end
    if stride>0 and i%stride==1 and i>1 then
      v.damage[1]=v.damage[1]+.035;v.wheels[1].susp=v.wheels[1].susp+.00003
    end
    if enabled then
      local writing=o.damage and o.damage.event
      local writing=writing and o.t-writing.t>=.3 and writing
      local t=writing and os.clock()
      local ok,msg=pcall(D.sample,o,c);assert(ok,msg)
      if writing and writing~=o.damage.event then times[#times+1]=1000*(os.clock()-t) end
      o.damage.alert=nil
    end
  end
  local elapsed=(os.clock()-start)*1000/n
  return elapsed,times
end
local function median(xs) table.sort(xs);return xs[math.ceil(#xs*.5)] end
local function measure(stride)
  local deltas,costs={},{}
  for i=1,5 do
    local base=trial(false,stride,14400)
    local after,events=trial(true,stride,14400)
    deltas[i]=after-base
    for _,t in ipairs(events) do costs[#costs+1]=t end
  end
  local dt=median(deltas)
  local drop=120-1000/(1000/120+dt)
  if stride==0 then return string.format('idle add %.6f ms, model %.4f FPS',dt,drop) end
  table.sort(costs)
  return string.format('change every %.0fs add %.6f ms, model %.4f FPS, %d writes median %.4fms p95 %.4fms',stride/120,dt,drop,#costs,median(costs),costs[math.ceil(#costs*.95)])
end
return measure(0)..'; '..measure(240)

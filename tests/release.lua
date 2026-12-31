-- One short offline check of the actual callbacks. No car controls, disk or audio.
local F=dofile('tests/draw.lua')
local count,beeps,frames,disposals=0,0,0,0
local function idle() end
function ac.findNodes(filter) assert(filter=='sceneRoot:yes');return {} end
function ac.GeometryShot(_,resolution)
  assert(resolution.x==512)
  return {setSky=idle,setOriginalLighting=idle,setClippingPlanes=idle,setOpaqueAlphaFix=idle,
    update=function(self,p,d) assert(d.z<0 and p.z<0);frames=frames+1 end,
    dispose=function() disposals=disposals+1 end}
end
ac.FolderID.ACAppsLua='apps/lua'
ac.AudioEvent={fromFile=function(opts)
  assert(opts.filename:find('ch-alert.wav',1,true) and not opts.loop)
  return {isValid=function()return true end,start=function()beeps=beeps+1 end,dispose=idle}
end}
local calls=testDraw(true)
assert(frames>0 and disposals>0)
-- One simulated 3-second window at 120 game frames/s. This tests the
-- scheduler and reported update rate, not the GPU or the actual AC frame rate.
do
  local native=require('ch_native')
  local n=native.new()
  local env={vehicle={length=4.5},settings={mirror=true,mirrorHz=60}}
  local rect=require('ch_layout').solve(1800,1169,100,8,100,100,'Chase').mirror
  local oldTime,oldMirror,base=F.sim.time,ui.drawVirtualMirror,frames
  ui.drawVirtualMirror=function() return false end
  for i=0,360 do
    env.t=i/120
    F.sim.time=env.t*1000
    assert(native.drawMirror(n,env,rect))
  end
  assert(frames-base==181 and math.abs(n.hz-60)<.01)
  native.release(n)
  F.sim.time=oldTime;ui.drawVirtualMirror=oldMirror
end
local Pace=require('ch_pace')
local l={driver=true,n=0,hasLine=true}
local v={wheels={{},{},{},{}},fuel=40}
for i=0,64 do
  local d=i/50
  l.n=math.floor(d);l.p=d-l.n
  local cost=math.min(d,1)*3+math.max(d-1,0)*1.5
  v.fuel=40-cost
  for j=1,4 do v.wheels[j].wear=cost*.01 end
  Pace.update(l,v,F.sim,false)
  if i==0 then assert(not l.rate) end
  if i==50 then assert(math.abs(l.rate-3)<.001) end
end
assert(l.rate<2.5 and l.tyreLife>38)
local T,N=require('ch_tyres'),require('ch_notices')
local o={layout=require('ch_layout').solve(1800,1169,100,8,100,100,'Chase'),
  t=0,started=true,vehicle=v,settings={audio=true,warn=true,health=true}}
local P=require('ch_paint')
P.use(o.layout.notices)
for i,w in ipairs(v.wheels) do
  w.supported=true;w.core=i==1 and 68 or 114;w.psi=25.6;w.target=22.6
  w.band={lo=80,hi=103}
  T.update(w)
end
assert(v.wheels[1].heat==-1 and v.wheels[1].pressure==1)
N.update(o);o.t=1.2;N.update(o);N.draw(o)
o.t=1.7;N.update(o);N.draw(o)
assert(beeps==1 and o.notices[2].mask==14)
N.release(o)
return 'Lua 5.1, '..calls..' simulated frame layouts, mirror fallback, local pace and grouped alert OK'

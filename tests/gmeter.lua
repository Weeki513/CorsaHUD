-- No real simulator, disk or driver data. The reference clock is independent
-- of the 3D ghost's draw time and of the player's clock.
local F=require('fixture')
local S,H=require('ch_settings'),require('ch_state')
local M,D=require('ch_gmeter'),require('ch_gdata')
local function near(x,y,e) assert(x and math.abs(x-y)<(e or .00001),tostring(x)..' vs '..tostring(y)) end
local cfg=S.decode('telemetry\t0')
local o=H.new(cfg)
F.car.acceleration=vec3(-1.21,9,-.75)
F.update(o,16)
assert(o.meter and o.meter.a and cfg.gMeter)
near(o.meter.a.x,1.21);near(o.meter.a.y,-.75)
local before=o.meter
F.sim.isPaused=true;F.update(o,10)
assert(not o.visible and o.meter==before and o.meter.a.now==16)
F.sim.isPaused=false;F.update(o,10)
assert(o.visible and o.meter==before)
H.jump(o,0);F.update(o,10)
assert(o.meter and o.meter~=before)
F.car.acceleration=vec3(0,75,0);F.update(o,16)
assert(o.meter.a.x==0 and o.meter.a.y==0)
F.car.acceleration=nil;F.update(o,16)
assert(not o.meter.a.x and not o.meter.a.y)
cfg.gMeter=false;F.update(o,16)
assert(not o.meter and not S.decode(S.encode(cfg)).gMeter)
cfg.gMeter=true;F.update(o,16)
assert(o.meter)
H.finish(o);assert(not o.meter)
local function packed()
  local d={t=0}
  for i=0,200 do
    local t=i*100
    D.feed(d,t,i*.02,-1.2)
    d.t,d.x=t,22
  end
  return D.finish(d)
end
local str=packed()
assert(#str==1204 and D.valid(str,20000) and not D.valid(str,21000))
assert(not D.valid(str:sub(1,-2),20000) and not D.valid({},20000))
local a,b=D.at(str,2125)
near(a,.43);near(b,-1.2)
assert(not D.at(str,-1) and not D.at(str,20001))
local d={t=0}
D.feed(d,0,8,-8);d.x=1
D.feed(d,350,-8,8)
local z=D.finish(d)
assert(D.at(z,0)==8 and D.at(z,350)==-8 and not D.at(z,20) and not D.at(z,250))
local guide={line={},ref={ms=20000,car='f1_test',forces=str},meterAt=2400,prev=1200}
o={settings={gMeter=true,ghost=true},profile={preset={gMeter=true},profile='GT3'},
  laps={segment=2},vehicle={gLat=1.4,gLong=-2.5},guide=guide}
for t=0,12000,10 do
  o.vehicle.stamp=t;guide.meterAt=2400+t*.5;M.update(o)
end
local m=o.meter
assert(M.window==5000 and #m.a==101 and #m.b==101 and m.range==6)
near(m.b.x,1.68);near(m.b.y,-1.2)
assert(m.a.now==12000 and m.b.now==8400 and m.b.i==168)
for i=1,101 do
  assert(m.a[i].t>=7000 and m.b[i].t>=3400)
end
for i=1,20 do M.update(o) end
assert(m.a.now==12000 and m.b.now==8400)
guide.meterAt=400;M.update(o)
assert(m.b.now==400 and m.b.i==8);near(m.b.x,.08)
guide.meterAt=nil;M.update(o)
assert(m.range==3 and not m.b)
o.vehicle.stamp=2000;M.update(o)
assert(o.meter~=m)
m=o.meter;o.laps.segment=3;M.update(o)
assert(o.meter~=m)
o.profile.preset.gMeter=false;M.update(o);assert(not o.meter)
-- An older trajectory with a constant radius, then a braking straight.
local line={n=101,x={},z={},stepMs=100,last=10000}
for i=1,line.n do
  local t=(i-1)*.1
  line.x[i]=80*math.cos(.4*t);line.z[i]=80*math.sin(.4*t)
end
local lat,lon=D.estimate(line,5000)
near(lat,80*.4*.4/9.80665,.005);near(lon,0)
for i=1,line.n do
  local t=(i-1)*.1
  line.x[i]=0;line.z[i]=75*t-9.80665*t*t/2
end
lat,lon=D.estimate(line,4025)
near(lat,0);near(lon,-1)
assert(not D.estimate(line,11000))
return 'PASS G-meter: Practice and toggle, axes, fixed 5 s buffer, pause, reset, ghost clock, gaps, legacy path'

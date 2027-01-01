local F=require('fixture')
local S,H=require('ch_settings'),require('ch_state')
local c,s=F.car,F.sim
function ac.getSetupSpinners() return {{name='PRESSURE_LF',value=17},{name='CAMBER_RF',value=-6}} end
function replayCapture(mode)
  s.raceSessionType=mode
  c.acceleration=vec3(-1.25,8,-.75)
  s.ambientTemperature=24;s.roadTemperature=30;s.roadGrip=.96
  local o=H.new(S.decode(''))
  for i=0,3 do
    local w=c.wheels[i]
    w.tyreStaticPressure=i==0 and 17 or 16;w.tyreVirtualKM=4;w.tyreWear=.01
  end
  for i=1,240 do
    c.lapTimeMs=i*50
    if i==67 then c.isInPitlane=true end
    if i==76 then c.isInPit=true end
    if i==82 then H.tyres(o,0);c.wheels[0].tyreStaticPressure=18 end
    if i==105 then c.isInPitlane=false;c.isInPit=false end
    F.update(o,50)
  end
  assert(o.rec.active and not o.rec.error and not o.rec.extError and o.rec.ext.count>=55)
  H.finish(o)
  return F.files
end

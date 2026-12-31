-- A conservative fallback for cars that report zero aero forces. Look for
-- repeatable lost acceleration on the SAME straight, not for a slow lap.
-- No drag or downforce estimate is inferred from speed.
local M={}
local abs,max,floor=math.abs,math.max,math.floor
local function clear(q)
  if q.pull then q.pull.prev=nil end
end
function M.observe(o,q,c,s)
  local l,v=o.laps,o.vehicle
  if o.profile and o.profile.profile=='Drift' or not l or not l.p or not l.n or not o.track or not o.track.length or not l.begin
    or not s or not s.roadGrip or not s.rainWetness or s.rainWetness>.03
    or not v.speed or v.speed<115 or not v.gear or v.gear<2 or not v.fuel
    or not v.gas or v.gas<.985 or not v.brake or v.brake>.01 or not v.steer or abs(v.steer)>3
    or v.isCut or v.outside or v.pitLane or v.pitBox or v.hitEvent or v.contact or v.penaltyWarn
    or abs(v.slip or 0)>1.5 or c.tractionControlInAction or (v.engine or 1000)<990
    or (v.gearbox or 0)>.005 or (v.cap.ers and (not v.deploy or v.charging))
    or (s.carsCount or 1)>1 then clear(q);return end
  local severity,zone=0
  for i=1,4 do
    local w=v.wheels[i]
    if w.blown or (w.susp or 0)>.005 or abs(w.slipRatio or 0)>.08 then clear(q);return end
    if (v.damage[i] or 0)>severity then severity=v.damage[i];zone=i end
  end
  if severity>.01 and (severity<8 or severity>=q.bodyLimit or q.pullLow) then clear(q);return end
  local a=q.pull
  if not a then a={base={}};q.pull=a end
  local at=l.p*o.track.length
  local index=floor(at/120)
  local speed=v.speed
  if a.prev and at>a.prev and at-a.prev<15 and v.gear==a.gear and v.drsOpen==a.drs and a.tyre==v.compoundIndex
      and a.lap==l.n and a.damage==severity and a.mode==v.ersMode and abs((v.deploy or 0)-a.deploy)<.05 then
    if index==a.index+1 then
      local split=a.speed+(speed-a.speed)*(index*120-a.prev)/(at-a.prev)
      if a.entry then
        local gain=split-a.entry
        local h=a.base[index]
        local match=h and h.gear==v.gear and h.tyre==a.tyre and h.drs==a.drs
          and abs(h.speed-a.entry)<3 and abs(h.grip-s.roadGrip)<.008 and abs(h.fuel-v.fuel)<12
          and h.mode==a.mode and abs(h.deploy-a.deploy)<.05
          and abs(h.wind-(s.windSpeedKmh or 0))<3
          and (h.wind<3 or abs(h.direction-(s.windDirectionDeg or 0))<15)
        if severity<=.01 and gain>3 then
          if not match or abs(h.gain-gain)>max(1.2,gain*.2) then
            a.base[index]={gear=v.gear,tyre=a.tyre,drs=a.drs,speed=a.entry,grip=s.roadGrip,fuel=v.fuel,
              mode=a.mode,deploy=a.deploy,gain=gain,wind=s.windSpeedKmh or 0,direction=s.windDirectionDeg or 0,
              n=1,lap=l.n}
          elseif h.lap~=l.n then
            h.n=h.n+1;h.lap=l.n;h.gain=h.gain+(gain-h.gain)/h.n
          end
        elseif zone and match and h.n>=2 then
          if h.gain-gain>max(2.5,.35*h.gain) then
            if h.lowLap and l.n==h.lowLap+1 and h.zone==zone then
              q.pullLow=zone
              require('ch_utils').report('damage pull',string.format('%d m / baseline %.1f observed %.1f km/h',index*120,h.gain,gain))
            end
            h.lowLap=l.n;h.zone=zone
          else h.lowLap=nil end
        end
      end
      a.entry=split
    end
  else a.entry=nil end
  a.gear=v.gear;a.speed=speed;a.lap=l.n;a.prev=at;a.index=index;a.damage=severity
  a.tyre=v.compoundIndex;a.drs=v.drsOpen;a.deploy=v.deploy or 0;a.mode=v.ersMode
end
return M

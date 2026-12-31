-- Overlay captured channels onto the Lua fixture, never use these runs as proof of rendering.
local F=require('fixture')
local H=require('ch_state')
local S=require('ch_settings')
local o=H.new(S.decode('telemetry\t0'))
local c,s=F.car,F.sim
local lastStamp,count,lastSegment
local bool={}
for k in ('physicsAvailable isAIControlled isUserControlled isLapValid isLastLapValid isEngineLimiterOn hasUserBrakeBias drsPresent drsAvailable drsActive kersPresent kersCharging mguhChargingBatteries tractionControlInAction absInAction speedLimiterInAction manualPitsSpeedLimiterEnabled userSpeedLimiterEnabled isInPitlane isInPit isSessionStarted penaltiesEnabled isPitsSpeedLimiterForced isVirtualMirrorActive isVirtualMirrorForced'):gmatch('%S+') do bool[k]=true end
local wheels={FL=0,FR=1,RL=2,RR=3}
local info={count=0,drs=0,wear=0,abs=0,hits=0,noGain=0,gear=0,hybrid=0,tc=0,delta=0,active=0}
function replayBegin(model,track,layout,length,spline,grid,torque,limit,up,kind)
  c.model=model;F.track=track;F.layout=layout;s.trackLengthM=length;F.spline=spline
  F.torque=torque;F.hard=limit;F.auto=up
  s.lapSplits=track=='spa' and {[0]=0.0005749485,0.32565036,0.7250182} or {[0]=0.0024999029,0.42697421}
  for i=1,grid-1 do F.add(i) end
  s.raceSessionType=kind
end
function replayBlock(data)
  local keys,simLimit
  for line in data:gmatch('[^\n\r]+') do
    if not keys then
      keys={}
      for k in line:gmatch('[^\t]+') do
        keys[#keys+1]=k
        if k=='isVirtualMirrorForced' then simLimit=#keys end
      end
    else
      local i=0
      for raw in (line..'\t'):gmatch('([^\t]*)\t') do
        i=i+1
        local k=keys[i]
        local v=tonumber((raw:gsub('ULL$','')))
        if bool[k] then v=(v==1) end
        local wheel,key=k:match('^(%u%u)_(.+)$')
        if i<=simLimit then s[k]=v
        elseif wheel and wheels[wheel] then c.wheels[wheels[wheel]][key]=v
        elseif k=='x' or k=='y' or k=='z' then c.position[k]=v
        elseif k=='localVX' then c.localVelocity.x=v
        elseif k=='localVZ' then c.localVelocity.z=v
        elseif k:sub(1,3)=='hit' then c.collisionPosition[k:sub(-1):lower()]=v
        elseif k:match('^damage%d$') then c.damage[tonumber(k:sub(-1))]=v
        elseif k:sub(1,5)~='other' then c[k]=v end
      end
      assert(i==#keys)
      s.dt=lastStamp and (c.timestamp-lastStamp)*0.001 or 0.016
      lastStamp=c.timestamp
      H.update(o,s)
      info.count=info.count+1
      assert(not next(o.failed),table.concat(F.logs,' / '))
      if o.visible then
        info.active=info.active+1
        local v=o.vehicle
        assert(v.cap.drs==c.drsPresent and v.cap.ers==c.kersPresent)
        if not v.cap.drs then assert(not v.drsAllowed and not v.drsOpen) end
        if not v.cap.ers then assert(not v.used and not v.charge) end
        if c.wheels[0].tyreWear and c.wheels[0].tyreWear<0 then assert(not v.wheels[1].wear) end
        if v.hitEvent then
          info.hits=info.hits+1
          if v.gain==0 then info.noGain=info.noGain+1 end
        end
        if v.drsOpen then info.drs=info.drs+1 end
        if v.wearAvailable then info.wear=info.wear+1 end
        if v.cap.ers then info.hybrid=info.hybrid+1 end
        if v.tcActive then info.tc=info.tc+1 end
        if v.absActive then info.abs=info.abs+1 end
        if o.laps.delta then info.delta=info.delta+1 end
        if v.gear>info.gear then info.gear=v.gear end
      end
    end
  end
  info.mode=o.profile.mode;info.profile=o.profile.profile
  return info
end
return o

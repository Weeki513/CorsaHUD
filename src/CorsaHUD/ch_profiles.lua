local registry=require('garage')
local U=require('ch_utils')
local Tyres=require('ch_tyres')
local P={}
-- Discipline is a display preference, not proof that a system is present.
P.data={
  F1={title='F1',body='formula',ramp=0.72,alert=0.96,focus='energy',radar=1.1},
  GT3={title='GT3',body='gt',ramp=0.62,alert=0.95,focus='brakes',radar=1},
  Touring={title='Touring',body='touring',ramp=0.58,alert=0.94,focus='axle',radar=1},
  Drift={title='Drift',body='drift',ramp=0.50,alert=0.97,focus='slip',radar=0.86}
}
P.sessions={
  Practice={title='Practice',gMeter=true,standings=false,record=true,graph=true},
  Race={title='Race',gMeter=false,standings=true,record=true,graph=true}
}
function P.classify(id,tags)
  id=(id or ''):lower()
  if registry[id] then return registry[id],'ID' end
  local keys={}
  for _,v in pairs(tags or {}) do keys[tostring(v):lower():gsub('^#','')]=true end
  if id:find('drift',1,true) or keys.drift then return 'Drift','tags' end
  if keys.wtcr or keys.tcr or keys.dtm or keys.touring or id:match('_tcr$') then return 'Touring','tags' end
  if keys.lmp1 or keys.lmp2 or keys.lmp3 or keys['proto c'] then return 'GT3','tags' end
  if id:match('^f1_') or keys.f1 or keys.singleseater or keys['formula 1'] then return 'F1','tags' end
  if not keys.street and (keys.gt3 or keys.gt2 or keys.gt or keys.gte or keys.gt4 or id:find('_gt3',1,true)) then return 'GT3','tags' end
  return 'Touring','generic'
end
function P.resolve(state,settings)
  local row=settings.cars[state.id] or {}
  state.profile=row.profile or (state.type==6 and 'Drift' or state.defaultProfile)
  state.mode=row.mode or (state.type==3 and 'Race' or 'Practice')
  state.design=P.data[state.profile]
  state.preset=P.sessions[state.mode]
  state.shiftOverride=row.shift
end
function P.new(car,sessionType,settings)
  local id=(ac.getCarID(0) or ''):lower()
  local name,basis=P.classify(id,not registry[id] and ac.getCarTags(0) or nil)
  local state={id=id,defaultProfile=name,basis=basis,type=sessionType}
  P.resolve(state,settings)
  return state
end
function P.loadSystems(c)
  local hand=U.getINI(0,'brakes','DATA','HANDBRAKE_TORQUE')
  local auto=U.getINI(0,'drivetrain','AUTO_SHIFTER','UP')
  local hard=U.getINI(0,'engine','ENGINE_DATA','LIMITER')
  return {handTorque=hand,auto=U.num(auto,500,40000),hard=U.num(hard,500,40000),targets={}}
end
function P.targets(sys,j)
  if j==nil then return end
  if not sys.targets[j] then
    local suffix=j==0 and '' or '_'..j
    sys.targets[j]={frontKM=Tyres.wearPoint('FRONT'..suffix),rearKM=Tyres.wearPoint('REAR'..suffix),frontBand=Tyres.load('FRONT'..suffix),rearBand=Tyres.load('REAR'..suffix),
      front=U.num(U.getINI(0,'tyres','FRONT'..suffix,'PRESSURE_IDEAL'),1,150),
      rear=U.num(U.getINI(0,'tyres','REAR'..suffix,'PRESSURE_IDEAL'),1,150)}
  end
  return sys.targets[j]
end
return P

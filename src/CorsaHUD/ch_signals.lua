local P=require('ch_paint')
local U=require('ch_utils')
local C=P.C
local S={}
local flags={
  [2]={'YELLOW',C.yellow,C.ink},[5]={'BLACK FLAG',C.ink,C.paper},
  [8]={'PIT REQUIRED',C.amber,C.ink},[12]={'BLUE FLAG',C.blueDark,C.paper},
  [13]={'FINISH',C.paper,C.ink},[14]={'FINAL LAP',C.paper,C.ink},
  [3]={'SLIPPERY',C.yellow,C.ink},[4]={'PITS CLOSED',C.redDeep,C.paper},
  [6]={'SLOW CAR',C.paper,C.ink},[7]={'AMBULANCE',C.paper,C.ink},
  [9]={'MECHANICAL',C.amber,C.ink},[10]={'CONDUCT',C.amber,C.ink},
  [11]={'STOP CANCEL',C.paper,C.ink},[15]={'SUSPENDED',C.redDeep,C.paper},
  [16]={'CODE 60',C.blueDark,C.paper}
}
local function warning(o)
  local v,l=o.vehicle,o.laps
  if v.speeding then return 'PIT SPEED',C.red end
  if v.penaltyWarn and v.raceFlag~=8 then return 'PENALTY',C.amber end
  if v.engine and v.engine<=0 and (not o.power or o.failed.notices) then return 'ENGINE',C.red end
  for i=1,4 do if v.wheels[i].blown then return 'PUNCTURE',C.red end end
  if l.low then return 'LOW FUEL',C.amber end
  if o.rec.error and o.profile.preset.record and o.settings.telemetry then return 'REC  /  '..o.rec.error,C.amber end
  if v.pitLane and l.pitWindow and l.pitWindow=='CLOSED' then return 'PIT WINDOW CLOSED',C.amber end
  if v.isCut and not v.top and v.driver then return 'SHIFT',C.red end
end
function S.draw(o)
  local v,l=o.vehicle,o.laps
  local flag=o.settings.warn and flags[v.raceFlag]
  if flag and o.service and o.service[v.raceFlag] and o.layout.capacity>0 and not o.failed.notices then flag=nil end
  local msg,col
  if o.settings.warn then msg,col=warning(o) end
  local duel=l.duel
  local result=duel and duel.last
  local value=o.settings.showDelta and (result and result.gap*.001 or l.delta)
  local invalid=o.settings.showDelta and l.hasLine and l.cut and v.driver and not v.pitLane and o.started and (l.ms or 0)>600
  if value then
    local color=value<-.0005 and C.green or value>.0005 and C.red or C.paper
    local txt=math.abs(value)<100 and string.format('%+.3f',value) or string.format('%+.1f',value)
    local width=336
    P.rect(139,0,width,36,C.dash,13)
    P.outline(139.5,.5,width-1,35,C.edge,13,1)
    if duel and (result or duel.loaded) then
      -- Under the mirror only the selected car's raw clock is compared.
      -- Returning or capping the displayed model never changes this gap.
      local name=result and result.tag or duel.loaded.tag
      if l.deltaSector then name='ГРЯЗНЫЙ · S'..l.deltaSector
      elseif result then name='КРУГ · '..name end
      local faster=value<-.0005 and 'быстрее' or value>.0005 and 'медленнее' or 'вровень'
      P.mid(144,0,118,36,name,16,l.deltaSector and C.lapRed or C.paper)
      P.line(263,7,263,29,C.line,1)
      P.digits(267,1,111,34,txt,25,color,0)
      P.mid(378,0,91,36,faster,15.5,color)
    elseif l.deltaSector then
      P.mid(148,0,118,36,'КРУГ ГРЯЗНЫЙ',15,C.lapRed)
      P.line(272,8,272,28,C.line,1)
      P.mid(275,0,48,36,'S'..l.deltaSector,19,C.paper)
      P.digits(324,1,141,34,txt,27,color,0)
    else
      P.digits(151,1,126,34,txt,29,color,0)
      local q=U.clamp(math.abs(value)/.5,0,1)
      P.rect(289,10,165,16,C.dark,2)
      if q>0 then P.rect(289,10,165*q,16,color,1) end
    end
  elseif invalid then
    P.rect(216,1,182,34,C.dash,12)
    P.mid(221,2,174,34,'LAP INVALID',17,C.shadow)
    P.mid(220,1,174,34,'LAP INVALID',17,C.lapRed)
  end
  local either=value or invalid
  if flag then
    local x=either and 3 or msg and 162 or 238
    P.rect(x,2,130,32,flag[2],9)
    P.mid(x+4,2,122,32,flag[1],15.5,flag[3])
  end
  if msg then
    local x=either and 481 or flag and 298 or 214
    local w=either and 130 or 186
    P.rect(x,2,w,32,C.dash,9)
    P.mid(x+5,2,w-10,32,msg,16.5,col)
  end
end
return S

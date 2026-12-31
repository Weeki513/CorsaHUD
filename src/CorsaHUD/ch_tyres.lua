-- Read-only. The temperature band must be backed by the selected compound,
-- with both a cold and a hot side. A single optimum is not a working range.
local U=require('ch_utils')
local T={}
local function thermal(cfg,section)
  local file=cfg:get('THERMAL_'..section,'PERFORMANCE_CURVE','')
  if not file or file=='' or not ac.DataLUT11 then return end
  local lut
  if file:sub(1,1)=='(' then lut=ac.DataLUT11.parse(file)
  elseif file:lower():sub(-4)=='.lut' then lut=ac.DataLUT11.carData(0,file) end
  return lut
end
local function band(cfg,section)
  local lut=thermal(cfg,section)
  if not lut then return end
  local a,b=lut:bounds()
  if not a or not b or not U.num(b.y,.01,200) or a.y>=.995*b.y then return end
  local peak=b.y*.995
  local low,high,px,py
  for i=0,255 do
    local x,y=lut:getPointInput(i),lut:getPointOutput(i)
    if not U.num(x) or not U.num(y) then break end
    if px then
      if x<=px then return end
      if py<peak and y>=peak then
        if low then return end
        low=px+(x-px)*(peak-py)/(y-py)
      elseif py>=peak and y<peak then high=px+(x-px)*(peak-py)/(y-py) end
    end
    px=x;py=y
  end
  if low and high and low>0 and high>low+1 and high<300 then return {lo=low,hi=high} end
end
function T.load(section)
  local ok,r=pcall(function()
    return band(ac.INIConfig.carData(0,'tyres.ini'),section)
  end)
  if ok then return r end
end
-- Read-only garage comparison at identical temperatures. A compound's
-- thermal multiplier is not a pace prediction. No changes to the pit plan.
local function dryCode(cfg,index)
  local suffix=index==0 and '' or '_'..index
  local key='FRONT'..suffix
  local code=cfg:get(key,'SHORT_NAME','')
  if not code or code=='' then return nil end
  local label=cfg:get(key,'NAME',''):upper()
  local dry=label:find('SLICK',1,true) or label:find('DRY',1,true) or label:find('SOFT',1,true)
    or label:find('MEDIUM',1,true) or label:find('HARD',1,true)
  if not dry or label:find('WET',1,true) or label:find('RAIN',1,true) or label:find('INTER',1,true)
      or code=='W' or code=='I' then return false end
  return code,suffix
end
function T.dry(index,code)
  local ok,result=pcall(function() return dryCode(ac.INIConfig.carData(0,'tyres.ini'),index) end)
  return ok and result and result==code or false
end
local function score(cfg,suffix,t)
  local total,lowest=0,1
  for j=1,3,2 do
    local lut=thermal(cfg,(j==1 and 'FRONT' or 'REAR')..suffix)
    if not lut then return end
    local lo,hi=lut:bounds()
    if not lo or not hi or not U.num(hi.y,.01,200) then return end
    for k=j,j+1 do
      if not U.num(t[k],lo.x,hi.x) then return end
      local value=U.num(lut:get(t[k]),0,hi.y+.0001)
      if not value then return end
      local ratio=value/hi.y
      lowest=math.min(lowest,ratio);total=total+ratio
    end
  end
  return total*.25,lowest
end
local function compare(g)
  local cfg=ac.INIConfig.carData(0,'tyres.ini')
  local code,base=dryCode(cfg,g.index)
  if not code or code~=g.code then return end
  local current,worst=score(cfg,base,g.typicalCore)
  if not current or current>=.995 then return end
  local result
  for i=0,31 do
    local other,suffix=dryCode(cfg,i)
    if other==nil then break end
    if other and i~=g.index then
      local avg,low=score(cfg,suffix,g.typicalCore)
      if avg and avg>current+.005 and low>=worst and (not result or avg>result.alternative) then
        result={code=other,score=current,alternative=avg}
      end
    end
  end
  return result
end
function T.trial(g,wet)
  if not g or not g.coreN or g.coreN<3 or not g.typicalCore or not U.num(wet,0,.05) then return end
  local ok,result=pcall(compare,g)
  if ok then return result end
end
-- First measured drop past 97% of the post-scrub peak. This is an
-- explicit strategy trigger, not an assertion that a tyre is unusable.
local function curve(section)
  if not ac.DataLUT11 then return end
  local f=ac.INIConfig.carData(0,'tyres.ini'):get(section,'WEAR_CURVE','')
  local lut
  if f:sub(1,1)=='(' then lut=ac.DataLUT11.parse(f)
  elseif f:lower():sub(-4)=='.lut' then lut=ac.DataLUT11.carData(0,f) end
  if not lut then return end
  local first,peak=lut:bounds()
  if not first or not peak or not U.num(peak.y,.05,200) or not U.num(peak.x,.01,100000) then return end
  local threshold=peak.y*.97
  local last,previous
  for i=0,255 do
    local x,y=lut:getPointInput(i),lut:getPointOutput(i)
    if not U.num(x,0) or not U.num(y,0) then break end
    if last then
      if x<=last then break end
      if previous>=threshold and y<threshold then
        return last+(x-last)*(threshold-previous)/(y-previous)
      end
    end
    last=x;previous=y
  end
end
function T.wearPoint(section)
  local ok,km=pcall(curve,section)
  if ok then return km end
end
function T.temp(w,x)
  local b=w.band
  if not x or not b then return 0 end
  return x<b.lo and -1 or x>b.hi and 1 or 0
end
function T.update(w)
  -- Do not smooth or substitute surface and carcass temperatures for each
  -- other. This is the instantaneous mean of all three measured tread bands.
  w.skin=w.inside and w.middle and w.outside and (w.inside+w.middle+w.outside)/3 or nil
  w.skinHeat=T.temp(w,w.skin)
  w.heat=T.temp(w,w.core)
  w.pressure=0
  if w.target and w.psi then
    local diff=w.psi-w.target
    local slack=math.max(.5,w.target*.035)
    w.pressure=diff>slack and 1 or diff< -slack and -1 or 0
  end
  w.worn=w.wear and w.wear>=.75 or false
end
return T

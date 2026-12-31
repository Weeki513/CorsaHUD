-- A comparison is a playback preference, separate from PRs and the garage.
local U=require('ch_utils')
local G={}
local fmt=string.format
local wheels={'LF','RF','LR','RR'}
local function finite(x)
  if U.valid(x) then return math.floor(x*1000+.5) end
end
-- Spinners describe the garage. A pit stop can change cold pressures or
-- the compound without changing those spinners. Prefer the measured values.
-- FUEL here is the configured start load. Fuel left on track is never a key.
function G.setup(s,b)
  if type(s)~='string' or s=='' or #s>32768 or not b or not U.num(b.tyre,0,255)
    or not b.code or b.code=='' then return end
  local fields,n={},0
  for pair in (s..';'):gmatch('([^;]*);') do
    local k,v=pair:match('^([%w_%-]+)=([^;]+)$')
    local value=finite(tonumber(v))
    if not k or not value or fields[k] or n>=384 then return end
    n=n+1;fields[k]=value
  end
  if n==0 then return end
  fields.COMPOUND=finite(b.tyre)
  for i,suffix in ipairs(wheels) do
    local val=b.psi and b.psi[i]
    if not U.num(val,.01,300) then return end
    fields['PRESSURE_'..suffix]=finite(val)
  end
  -- In-cockpit controls are part of a setup even without a corresponding
  -- adjustable garage slider. Unknown and disabled are different states.
  local function put(key,x)
    if U.valid(x) then fields[key]=finite(x) end
  end
  put('TRACTION_CONTROL',b.tc);put('ABS',b.abs);put('FRONT_BIAS',b.bias)
  put('TRACTION_CONTROL_2',b.tc2);put('ERS_MODE',b.ers)
  local a={}
  for k,v in pairs(fields) do a[#a+1]=k..'='..v end
  table.sort(a)
  return b.code..';'..table.concat(a,';')
end
function G.live(v,s)
  local b={tyre=v.compoundIndex,code=v.compound,tc=v.tc,abs=v.abs,tc2=v.tc2,bias=v.bias,ers=v.ersMode,psi={}}
  for i=1,4 do b.psi[i]=v.wheels and v.wheels[i] and v.wheels[i].static end
  return G.setup(s,b)
end
function G.key(car,track,layout)
  return table.concat({U.clean(car),U.clean(track),U.clean(layout)},'\t')
end
function G.car(id)
  return type(id)=='string' and #id<=180 and id:match('^[%w_ %-.]+$') and not id:find('..',1,true) and not id:match('^%.')
end
function G.file(name)
  return type(name)=='string' and #name<=200 and name:lower():match('^[%w_ %-.]+%.kn5$') and not name:find('..',1,true)
end
function G.lods()
  local ini=ac.INIConfig.carData(0,'lods.ini')
  if not ini then return end
  local high=ini:get('LOD_0','FILE','')
  if not G.file(high) then return end
  for _,index in ipairs({2,1,3}) do
    local low=ini:get('LOD_'..index,'FILE','')
    if G.file(low) and low:lower()~=high:lower() then return high,low end
  end
end
function G.title(name,id)
  local s=type(name)=='string' and U.clean(name):gsub('#','') or ''
  if s=='' then s=(id or ''):gsub('^ks_',''):gsub('_',' '):gsub('%f[%w]%w',string.upper) end
  return U.short(s,72)
end
function G.tag(name)
  local t=name:gsub('^Mercedes%-Benz ',''):gsub('^Mercedes AMG ','AMG '):gsub('^Porsche ',''):gsub('^Audi ','')
  t=t:gsub('^Mercedes ',''):gsub('^F1 %d%d%d%d ','F1 '):gsub(' quattro$','')
  t=t:gsub('^Ferrari ',''):gsub('^Lamborghini ',''):gsub('^BMW ',''):gsub('^McLaren ','')
  if U.short(t,14)~=t then return U.short(t,13)..'…' end
  return t
end
function G.newer(a,b)
  if not a then return false end
  if not b or a.ms~=b.ms then return not b or a.ms<b.ms end
  if a.geometry~=b.geometry then return a.geometry==true end
  if a.timed~=b.timed then return a.timed==true end
  if a.src~=b.src then return (a.src or '')>(b.src or '') end
  return (a.lap or 0)>(b.lap or 0)
end
function G.timeGap(ms)
  if math.abs(ms)<.5 then return 'вровень' end
  return (ms<0 and 'быстрее на ' or 'медленнее на ')..fmt('%.3f',math.abs(ms)*.001):gsub('%.',',')..' с'
end
return G

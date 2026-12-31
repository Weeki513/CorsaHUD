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
-- This is a sporting class, not the instrument layout. Classify once in
-- the catalogue worker. A generic 'race' tag is not evidence of a match.
local classes={
  {'LMP1','lmp1','lmp 1'}, {'LMP2','lmp2','lmp 2'}, {'LMP3','lmp3','lmp 3'},
  {'Hypercar','lmh','lmdh','le mans hypercar'}, {'Group C','proto c','prototype c','group c'},
  {'GT1','gt1'}, {'GT2','gt2'}, {'GTE','gte','gte pro','gte am'}, {'GT3','gt3','gt 3','fia gt3','lmgt3'},
  {'GT4','gt4','gt 4'}, {'DTM','dtm'}, {'TCR','wtcr','tcr'}, {'BTCC','btcc'},
  {'F2','f2','formula 2','formula two'}, {'F3','f3','formula 3','formula three'},
  {'F4','f4','formula 4'}, {'IndyCar','indycar'}, {'Formula E','formula e'}
}
function G.category(id,meta)
  local tags={}
  local function add(value)
    if type(value)~='string' then return end
    local key=value:lower():match('^%s*#?%s*(.-)%s*$')
    tags[key]=true
  end
  if type(meta)=='table' then
    add(meta.class)
    if type(meta.tags)=='table' then for _,tag in ipairs(meta.tags) do add(tag) end end
  end
  local name=' '..(id or ''):lower():gsub('[^a-z0-9]+',' ')..' '
  local function token(s) return name:find(' '..s..' ',1,true) end
  if tags.drift or token('drift') then return 'Drift' end
  if tags.kart or tags.karting or token('kart') or token('gokart') then return 'Kart' end
  if tags.rally or token('rally') then return 'Rally' end
  if tags.street or tags.road or token('gt3 rs') and not tags.race then return 'Road' end
  if tags['porsche cup'] or tags['gt cup'] or tags['gt3 cup'] or token('gt3 cup')
      or token('super trofeo') or token('challenge') or token('huracan st') then return 'GT Cup' end
  if token('cup') or tags.cup then return 'Cup' end
  -- Composite lobby tags (e.g. GTE-GT3) span multiple race classes.
  -- Use exact tags first. Street models and one-make variants were
  -- handled above, so "GT3" in their names cannot opt them in.
  for _,group in ipairs(classes) do
    for i=2,#group do if tags[group[i]] then return group[1] end end
  end
  if tags.f1 or tags['formula 1'] or tags['formula one'] or tags.formula1 then return 'F1' end
  if token('f1 gtr') then return 'GT1' end
  for _,group in ipairs(classes) do
    for i=2,#group do if token(group[i]) then return group[1] end end
  end
  if (token('f1') and not tags.gt) or token('formula 1') or token('formula1')
      or tags.singleseater and tags.gp and not token('exos') then return 'F1' end
  if tags.singleseater or tags.formula then return 'Formula' end
  if tags['hypercars r'] then return 'Hypercars R' end
  if tags['vintage can am'] then return 'Can-Am' end
  if tags['90s touring'] then return '90s Touring' end
  if tags['vintage touring'] then return 'Vintage Touring' end
  if tags.touring then return 'Touring' end
  if tags['vintage gt'] then return 'Vintage GT' end
  -- Unknown cars remain usable as explicit references, never as a
  -- catch-all group for automatic comparisons.
  return nil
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

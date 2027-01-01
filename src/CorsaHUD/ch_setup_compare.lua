-- A setup is a set of garage clicks actually used on a clean lap. Pit
-- changes can leave the original compound and pressure spinners untouched.
-- All matching and pair construction takes place in the archive worker.
local M={}
local abs,max,min,floor=math.abs,math.max,math.min,math.floor
local corners={'LF','RF','LR','RR'}
local families={
  {'CAMBER','Развал'},{'TOE','Схождение'},{'CASTER','Кастер'},{'PRESSURE','Давление'},
  {'DAMP','Амортизаторы'},{'SPRING','Пружины'},{'PACKER','Отбойники'},{'ROD','Высота'},
  {'ARB','Стабилизаторы'},{'WING','Аэродинамика'},{'SPLITTER','Аэродинамика'},{'AERO','Аэродинамика'},
  {'DIFF','Дифференциал'},{'GEAR','Передачи'},{'RATIO','Передачи'},{'FRONT_BIAS','Баланс тормозов'},
  {'BRAKE_POWER','Тормозное усилие'},{'TRACTION','TC'},{'ABS','ABS'},{'ENGINE_BRAKE','Торможение мотором'},
  {'TURBO','Наддув'},{'LIMITER','Отсечка'},{'RECOVERY','Рекуперация'},{'MGUK','ERS'}}
local function group(k)
  for _,p in ipairs(families) do if k:find(p[1],1,true) then return p[2] end end
  return k
end
M.group=group
local function near(a,b,allow)
  return a==nil or b==nil or abs(a-b)<=allow
end
local function median(t)
  table.sort(t);local n=#t
  return (t[floor((n+1)/2)]+t[floor(n/2)+1])*.5
end
local function estimate(t)
  local v=median(t)
  local d={}
  for i,n in ipairs(t) do d[i]=abs(v-n) end
  return v,median(d)
end
local function tag(a)
  local keys={}
  for k,n in pairs(a) do
    if k~='FUEL' and k~='COMPOUND' then keys[#keys+1]=k..'='..n end
  end
  table.sort(keys)
  return table.concat(keys,';')
end
local function fields(a,base,b)
  for k in pairs(base) do if a[k]==nil then return false end end
  for k in pairs(a) do if base[k]==nil then return false end end
  a.FUEL=nil;a.COMPOUND=nil
  if a.TRACTION_CONTROL and b.tc then a.TRACTION_CONTROL=b.tc end
  if a.TRACTION_CONTROL_2 and b.tc2 then a.TRACTION_CONTROL_2=b.tc2 end
  if a.ABS and b.abs then a.ABS=b.abs end
  -- Brake bias can have a car-specific multiplier. Never turn dynamic
  -- wheel angles, ride height or percent readouts into setup clicks.
  for i,k in ipairs(corners) do
    local name='PRESSURE_'..k
    if a[name] then
      local n=b.psi and b.psi[i]
      if not n or n<=0 or abs(n-floor(n+.5))>.01 then return false end
      a[name]=floor(n+.5)
    end
  end
  return true
end
local function controls(b)
  return table.concat({b.tc or '-',b.tc2 or '-',b.abs or '-',b.ers or '-',b.bias and floor(b.bias*20+.5) or '-'},'/')
end
function M.sample(g,b,c,options,key)
  if b.sensorOnly or b.changed or b.unstable or not b.ms or b.ms<10000 or b.ms>3600000
    or not c.setup or c.setup=='' or not b.setup or b.setup=='' then return end
  if not near(b.temp,c.temp,4) or not near(b.air,c.air,5)
    or not near(b.grip,c.grip,.015) or not near(b.wet,c.wet,.04)
    or not near(b.fuelRate,c.fuelRate,.001) or not near(b.wearRate,c.wearRate,.001) then return end
  local q=g.choices
  if not q then
    q={base=options(c.setup),variants={},n=0,tolerance=max(4,min(10,(c.tank or 80)*.08)),current=b.tyre==c.tyre}
    q.id=tag(q.base);g.choices=q
  end
  local a=options(b.setup)
  if not next(a) or not next(q.base) or not fields(a,q.base,b) then return end
  local id=tag(a)
  if id=='' then return end
  local signature=id..'|'..controls(b)
  local r=q.variants[signature]
  if not r then
    if q.n>=128 and id~=q.id then return end
    r={id=signature,stock=id==q.id,values=a,times={},laps={},source=key,dates={}}
    q.n=q.n+1;q.variants[signature]=r
  end
  -- Select the first repeatable baseline even if a later trial collects
  -- more samples. A switch must be supported by pace, not sample count.
  q.order=(q.order or 0)+1
  local stamp=key and tonumber(key:match('^ch%-(%d+)'))
  r.dates[#r.dates+1]=stamp and stamp*10000+(b.lap or 0) or q.order
  r.times[#r.times+1]=b.ms
  r.laps[#r.laps+1]=b
end
-- A quicker multi-change setup may be reused as a whole. A claim about
-- a particular adjustment requires a comparison with just that family.
local function difference(a,b)
  local edits,kind={}
  for k,n in pairs(a.values) do
    if b.values[k]~=n then
      local category=group(k)
      if kind and kind~=category then return end
      kind=category
      edits[#edits+1]={k=k,was=n,want=b.values[k]}
    end
  end
  table.sort(edits,function(x,y) return x.k<y.k end)
  return kind,edits
end
local function comparable(a,b,tolerance,kind)
  if (a.fuel==nil)~=(b.fuel==nil) or (a.temp==nil)~=(b.temp==nil)
    or (a.grip==nil)~=(b.grip==nil) or (a.wet==nil)~=(b.wet==nil)
    or not near(a.temp,b.temp,4) or not near(a.air,b.air,5) or not near(a.wet,b.wet,.04)
    or not near(a.grip,b.grip,.015) or not near(a.fuel,b.fuel,tolerance)
    or not near(a.ballast,b.ballast,.5) or not near(a.restrictor,b.restrictor,.5)
    or not near(a.fuelRate,b.fuelRate,.001) or not near(a.wearRate,b.wearRate,.001)
    or a.ers~=b.ers or kind~='TC' and (a.tc~=b.tc or a.tc2~=b.tc2)
    or kind~='ABS' and a.abs~=b.abs or kind~='Баланс тормозов' and not near(a.bias,b.bias,.05) then return end
  local weight=abs((a.fuel or 0)-(b.fuel or 0))/tolerance
  for i=1,4 do
    local x,y=a.wear and a.wear[i],b.wear and b.wear[i]
    if (x==nil)~=(y==nil) or not near(x,y,.08) then return end
    if x and y then weight=weight+abs(x-y)*3 end
  end
  return weight
end

local function contrast(a,b,tolerance)
  local kind,edits=difference(a,b)
  if not kind then return end
  local edges={}
  for i,x in ipairs(a.laps) do
    local list={}
    for j,y in ipairs(b.laps) do
      local w=comparable(x,y,tolerance,kind)
      if w then list[#list+1]={j=j,w=w} end
    end
    table.sort(list,function(x,y)
      if x.w~=y.w then return x.w<y.w end
      return x.j<y.j
    end)
    if #list>0 then edges[i]=list end
  end
  -- Avoid reusing observations. Resolve a contested lap by reassigning
  -- an earlier pair if necessary. Lap times never decide the matching.
  local assigned={}
  local function link(i,seen)
    for _,p in ipairs(edges[i]) do
      if not seen[p.j] and not assigned[p.j] then assigned[p.j]=i;return true end
    end
    for _,p in ipairs(edges[i]) do
      if not seen[p.j] then
        seen[p.j]=true
        if link(assigned[p.j],seen) then assigned[p.j]=i;return true end
      end
    end
  end
  local count=0
  local sequence={}
  for i,list in pairs(edges) do sequence[#sequence+1]={i=i,n=#list,w=list[1].w} end
  table.sort(sequence,function(a,b)
    if a.n~=b.n then return a.n<b.n end
    if a.w~=b.w then return a.w<b.w end
    return a.i<b.i
  end)
  for _,p in ipairs(sequence) do
    if count==#b.laps then break end
    if link(p.i,{}) then count=count+1 end
  end
  local left,right,gaps={},{},{}
  local wins=0
  for j,i in pairs(assigned) do
    local x,y=a.laps[i].ms,b.laps[j].ms
    left[#left+1]=x;right[#right+1]=y;gaps[#gaps+1]=x-y
    if x>y then wins=wins+1 end
  end
  local r={family=kind,changes=edits,n=b.n,prior=a.n,pairs=#left,source=b.source}
  if #left>=3 then
    local x,sx=estimate(left)
    local y,sy=estimate(right)
    local gap,noise=estimate(gaps)
    r.delta=x-y;r.spread=sy;r.threshold=max(150,.002*x,sx+sy,noise)
    r.faster=min(r.delta,gap)>r.threshold and wins*3>=2*#left
    r.slower=min(-r.delta,-gap)>r.threshold and wins*3<=#left
  end
  return r
end
-- One lucky lap cannot displace a repeatable group. Prefer the loaded
-- settings in a tie. Keep the first well-supported configuration as the
-- reference for a controlled test, even after AC resets the menu to stock.
local function priority(a,b)
  if min(a.n,b.n)<3 and a.n~=b.n then return a.n>b.n end
  if a.stock~=b.stock then return a.stock end
  if a.since~=b.since then return a.since<b.since end
  if a.n~=b.n then return a.n>b.n end
  if a.score~=b.score then return a.score<b.score end
  return a.id<b.id
end
function M.finish(g)
  local q=g.choices;g.choices=nil
  if not q then return end
  local list={}
  for _,v in pairs(q.variants) do
    v.n=#v.times;v.median,v.spread=estimate(v.times)
    table.sort(v.dates);v.since=v.dates[3] or 0
    v.score=v.median+.5*v.spread
    list[#list+1]=v
  end
  if #list==0 then return end
  table.sort(list,priority)
  local anchor,stock=list[1],nil
  for _,v in ipairs(list) do if v.stock then stock=v;break end end
  if stock and stock.n>=3 then anchor=stock end
  local best=anchor
  for _,v in ipairs(list) do
    if v~=anchor and (v.n>=3 or anchor.n<3 and v.n>=anchor.n) and v.score<best.score then
      local pair=contrast(anchor,v,q.tolerance)
      -- For an isolated adjustment require a consistent gain. For a whole
      -- package rank the observed pace without assigning causality.
      if anchor.n<3 or pair and pair.faster or not pair and
        anchor.median-v.median>max(150,anchor.median*.002,anchor.spread+v.spread) then best=v end
    end
  end
  local trials={}
  for _,v in ipairs(list) do
    if v~=best then
      local x=contrast(best,v,q.tolerance)
      if x and #x.changes<=2 and #trials<40 then trials[#trials+1]=x end
    end
    if stock and stock.n>=3 and v~=stock and q.current and v.n>=3 then
      local x=contrast(stock,v,q.tolerance)
      if x and x.faster and (not g.test or x.delta>g.test.delta) then g.test=x end
    end
  end
  local advantage=best~=anchor and contrast(anchor,best,q.tolerance) or nil
  if not (advantage and advantage.faster) then advantage=nil end
  -- With sparse evidence only reuse settings shared by every eligible lap.
  -- A single outlier, even a personal best, cannot establish a geometry.
  local common,n={},0
  for k,v in pairs(best.values) do common[k]=v end
  for _,v in ipairs(list) do
    n=n+v.n
    for k,x in pairs(common) do if v.values[k]~=x then common[k]=nil end end
  end
  g.preset={values=best.values,common=n>=2 and best.n<3 and common or nil,eligible=n,n=best.n,ms=best.median,mad=best.spread,best=best.times[1],
    trials=trials,advantage=advantage,variants=#list}
end
return M

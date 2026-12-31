-- Compare the current setup against personal variants with one changed
-- family of settings. This runs in the archive worker, never in draw().
local M={}
local abs,max=math.abs,math.max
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
local function accuracy(a,b,allow)
  return a==nil or b==nil or abs(a-b)<=allow
end
local function median(t)
  table.sort(t);local n=#t
  return (t[math.floor((n+1)/2)]+t[math.floor(n/2)+1])*.5
end
local function estimate(t)
  if not t or #t.times<3 then return end
  local middle=median(t.times)
  local dev={}
  for i,n in ipairs(t.times) do dev[i]=abs(n-middle) end
  t.median=middle;t.spread=median(dev);t.n=#t.times
  return t
end
function M.sample(g,b,c,options,key)
  if b.tyre~=c.tyre or not c.setup or c.setup=='' or not b.setup or b.setup=='' then return end
  if not accuracy(b.temp,c.temp,4) or not accuracy(b.air,c.air,5)
    or not accuracy(b.fuel,c.fuel,max(3,(c.tank or 80)*.10)) or not accuracy(b.grip,c.grip,.015)
    or not accuracy(b.wet,c.wet,.04) or not accuracy(b.fuelRate,c.fuelRate,.001)
    or not accuracy(b.wearRate,c.wearRate,.001) then return end
  local q=g.choices
  if not q then q={base=options(c.setup),variants={},n=0};g.choices=q end
  local a=options(b.setup)
  if not next(a) or not next(q.base) then return end
  if a.TRACTION_CONTROL and b.tc then a.TRACTION_CONTROL=b.tc end
  if a.ABS and b.abs then a.ABS=b.abs end
  for i,k in ipairs(corners) do
    local name='PRESSURE_'..k
    if a[name] and b.psi[i] then a[name]=b.psi[i] end
  end
  local changes,kind={},nil
  for k,n in pairs(q.base) do
    if a[k]==nil then return end
    if k~='FUEL' and n~=a[k] then
      if k=='COMPOUND' then return end
      local category=group(k)
      if kind and kind~=category then return end
      kind=category;changes[#changes+1]=k
    end
  end
  for k in pairs(a) do if not q.base[k] then return end end
  table.sort(changes)
  local txt={}
  for _,k in ipairs(changes) do txt[#txt+1]=k..'='..a[k] end
  local id=table.concat(txt,';')
  local r=q.variants[id]
  if not r then
    if q.n>=128 and id~='' then return end
    local edits={}
    for _,k in ipairs(changes) do edits[#edits+1]={k=k,was=q.base[k],want=a[k]} end
    r={family=kind,times={},edits=edits,source=key}
    q.n=q.n+1;q.variants[id]=r
  end
  r.times[#r.times+1]=b.ms
end
function M.finish(g)
  local q=g.choices;g.choices=nil
  if not q then return end
  local base=estimate(q.variants[''])
  if not base then return end
  local best
  for id,v in pairs(q.variants) do
    if id~='' and estimate(v) then
      local gap=base.median-v.median
      local noise=max(150,.002*base.median,base.spread+v.spread)
      if gap>noise and (not best or gap>best.delta or gap==best.delta and id<best.id) then
        best={id=id,delta=gap,spread=v.spread,n=v.n,prior=base.n,family=v.family,changes=v.edits,source=v.source}
      end
    end
  end
  g.test=best
end
return M

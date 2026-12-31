-- Pure, bounded state machine. The service order is the target state, never
-- a set of memorized key presses. Each batch must be acknowledged visually.
local Pressure=require('ch_pressure')
local M={}
local abs,min=math.abs,math.min
local function normalize(v)
  if v=='-' or v=='NONE' or v=='NOCHANGE' or v=='NO' or v=='KEEP' then return 'NONE' end
  return v
end
local body={'NO','FRONT','REAR','BOTH','YES'}
function M.target(o,a,p)
  local v=o.vehicle
  if not a.tyres or not p.psi or p.mode==4 then return nil,'Нет плана' end
  if p.tyre~=0 and not a.tyres[p.tyre] then return nil,'Нет такого состава' end
  if p.body and p.body>1 and p.body<5 then return nil,'Нужен ремонт кузова целиком' end
  local sku={'NONE'}
  local seen={NONE=true}
  for i,b in ipairs(a.tyres) do
    local code=b.code:upper():gsub('%s','')
    if not code:match('^[%w%-]+$') or seen[code] then return nil,'Неоднозначный состав' end
    seen[code]=true;sku[#sku+1]=code
  end
  local t={p.fuel or 0,sku[p.tyre+1],false,false,false,false,body[p.body],p.susp and 'YES' or 'NO',p.engine and 'YES' or 'NO'}
  t.sku=sku;t.index=p.tyre>0 and a.tyres[p.tyre].id or nil;t.unknown=p.fuel==nil
  t.replace=p.tyre>0;t.body=p.body;t.lap=p.lap
  if not t[7] or t[1]<0 or t[1]~=math.floor(t[1]) or t[1]>180 then return nil,'Проверь объём работ' end
  for i=1,4 do
    if not t.replace and p.psi[i]~=0 then return nil,'Для изменения PSI нужна смена шин' end
    if t.replace then
      local w=v.wheels[i]
      local cold=w.static
      if not cold or abs(cold-math.floor(cold+.5))>.01 then return nil,'Неизвестно стартовое PSI' end
      if p.cold and (not p.cold[i] or abs(p.cold[i]-cold)>.01) then return nil,'Стартовое PSI изменилось' end
      if p.cold and p.psi[i]~=0 then
        local g=Pressure.limits(o)[i]
        local ok,why=Pressure.check(g,cold,p.psi[i])
        if not ok then return nil,why end
        if g.step>1 then t.steps=t.steps or {};t.steps[i+2]=g.step end
      end
      local psi=math.floor(cold+.5)+p.psi[i]
      if psi<1 or psi>100 or psi~=math.floor(psi) then return nil,'Проверь PSI' end
      t[i+2]=psi
    end
  end
  return t
end
local function pos(list,code)
  for i,v in ipairs(list) do if v==code then return i end end
end
function M.normalize(t,raw)
  raw[2]=normalize(raw[2])
  if raw[7]=='ALL' then raw[7]='YES' end
  if not pos(t.sku,raw[2]) then return nil,'Незнакомый состав' end
  if t.unknown and raw[1]~=0 then return nil,'В меню уже есть топливо' end
  return raw
end
function M.match(t,raw)
  for j=1,9 do if t[j] and raw[j]~=t[j] then return false,j end end
  return true
end
local function delta(t,from,j)
  if j==2 then
    local old,want=pos(t.sku,from[2]),pos(t.sku,t[2])
    if not old or not want then return nil end
    return want-old
  end
  if j>=7 then return t[j]=='NO' and -1 or 1 end
  return t[j]-from[j]
end
local function samePreset(a,b)
  return (a.wings or 0)==(b.wings or 0) and a.aero==b.aero and a.preset==b.preset
    and (not a.x or not b.x or abs(a.x-b.x)<=1 and abs(a.y-b.y)<=2)
end
-- A lost step is recoverable only if nothing except the approved row
-- changed and any numeric progress is between the old and intended values.
-- Never blindly replay a key burst. Require two fresh identical samples.
function M.recover(t,raw,state)
  local old=state.before
  if not old or not samePreset(old,raw) or type(raw.cursor)~='number'
      or raw.cursor<0 or raw.cursor>9+(raw.wings or 0) or (state.resyncs or 0)>=4 then return false end
  for i=1,9 do
    if raw[i]~=old[i] then
      if i==state.edit then
        if i==2 then
          if raw[i]~=state.expected then return false end
        elseif i<=6 then
          local a,b,c=old[i],raw[i],state.expected
          if not c or type(b)~='number' or (b-a)*(b-c)>0 then return false end
        elseif raw[i]~=t[i] then return false end
      elseif not (state.edit==2 and raw[2]==state.expected and i>=3 and i<=6) then return false end
    end
  end
  return true
end
function M.resume(state)
  state.resyncs=(state.resyncs or 0)+1
  state.before=nil;state.expected=nil;state.edit=nil;state.cursor=nil
  state.reduced=true;state.bodySeen=nil
end
-- For a consumed order only return service switches to neutral. A changed
-- preset or a manual change is never overwritten. Static PSI is inert with
-- NOCHANGE and is never reset behind the driver's back.
function M.neutral(t)
  return {0,'NONE',false,false,false,false,'NO','NO','NO',sku=t.sku,body=1,cleanup=true}
end
function M.belongs(last,raw)
  if not samePreset(last,raw) then return false end
  for i=1,9 do
    local v=raw[i]
    if v~=last[i] then
      if i==1 then
        if v~=0 then return false end
      elseif i==2 then
        if v~='NONE' then return false end
      elseif i>=7 then
        if v~='NO' then return false end
      elseif raw[2]~='NONE' then return false end
    end
  end
  return true
end
function M.next(t,raw,state)
  local read,err=M.normalize(t,raw)
  if not read then return nil,err end
  local before=state.before
  if before then
    if not samePreset(raw,before) then return nil,'Пресет изменился' end
    if raw.cursor~=state.cursor then return nil,'Курсор не совпал' end
    for j=1,9 do
      if j==state.edit then
        if raw[j]==before[j] then return nil,'AC не приняла значение' end
        if type(raw[j])=='number' and raw[j]~=state.expected and raw[j]~=state.single then return nil,'Изменение не совпало' end
        if j==2 and raw[j]~=state.expected then return nil,'Иной порядок составов' end
      elseif raw[j]~=before[j] and not (state.edit==2 and j>=3 and j<=6) then
        return nil,'Другая строка изменилась'
      end
    end
  end
  local ok,j=M.match(t,raw)
  if ok then return '',nil end
  local seq=''
  -- raw.cursor is physical. Only the nine service rows can be edited.
  local cursor=j>=7 and j+(raw.wings or 0) or j
  state.before=raw;state.cursor=cursor;state.edit=nil;state.expected=nil;state.single=nil
  if raw.cursor~=cursor then
    seq=string.rep(cursor>raw.cursor and 'D' or 'U',abs(cursor-raw.cursor))
  else
    local d=delta(t,raw,j)
    if not d or d==0 then return nil,'Проверь строку '..j end
    state.edit=j
    local count=min(abs(d),state.reduced and (j==1 and 3 or 1) or j==1 and 8 or j>=3 and j<=6 and 3 or 1)
    if j==7 then
      state.bodySeen=state.bodySeen or {}
      if state.bodySeen[raw[j]] then return nil,'Вид ремонта недоступен' end
      state.bodySeen[raw[j]]=true
    end
    -- On a coarse setup grid observe one native click at a time. A pit
    -- preset might advance by 1 PSI or by the garage step. Verify either
    -- exact result before sending any further key.
    local step=t.steps and t.steps[j]
    if step then count=1;state.single=raw[j]+(d>0 and 1 or -1) end
    seq=string.rep(d>0 and 'R' or 'L',count)
    if j==2 then state.expected=t.sku[pos(t.sku,raw[j])+(d>0 and 1 or -1)]
    elseif j<=6 then state.expected=raw[j]+(d>0 and 1 or -1)*min(abs(d),step or count) end
  end
  return seq
end
function M.summary(t)
  local z={}
  for j=1,9 do z[j]=tostring(t[j] or '-') end
  return table.concat(z,'/')
end
function M.signature(raw)
  return M.summary(raw)..(raw.aero and ('@'..raw.aero) or '')
end
return M

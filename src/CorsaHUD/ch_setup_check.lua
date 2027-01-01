-- A successful write, a garage read-back and an actual grid configuration
-- are separate observations. Only the first two can ever happen in a menu.
local U=require('ch_utils')
local M={}
local labels={FUEL='Топливо',COMPOUND='Состав',TRACTION_CONTROL='TC',ABS='ABS',
  PRESSURE_LF='ПЛ',PRESSURE_RF='ПП',PRESSURE_LR='ЗЛ',PRESSURE_RR='ЗП'}
local wheels={PRESSURE_LF=0,PRESSURE_RF=1,PRESSURE_LR=2,PRESSURE_RR=3}
local function physics(k,c)
  if k=='COMPOUND' then return c.compoundIndex,0 end
  if k=='FUEL' then return c.fuel,.55 end
  if k=='ABS' and (c.absModes or 0)>0 then return c.absMode,0 end
  if k=='TRACTION_CONTROL' and (c.tractionControlModes or 0)>0 then return c.tractionControlMode,0 end
  local i=wheels[k]
  if i and c.wheels and c.wheels[i] then return c.wheels[i].tyreStaticPressure,.15 end
end
local function read(values,c,grid)
  local n,sensors,errors=0,0,{}
  local function mismatch(k,v,x)
    errors[#errors+1]=string.format('%s %g → %s',labels[k] or k,v,x and string.format('%.1f',x) or '?')
  end
  for k,v in pairs(values) do
    local spinner=ac.getSetupSpinnerValue(k,-99999)
    local x,tolerance
    if grid or k=='COMPOUND' then x,tolerance=physics(k,c) end
    if tolerance and U.valid(x) then sensors=sensors+1 end
    if tolerance and (not U.valid(x) or math.abs(v-x)>tolerance) then mismatch(k,v,x)
    elseif spinner~=v then mismatch(k,v,spinner~=-99999 and spinner or nil)
    else n=n+1 end
  end
  if #errors>0 then table.sort(errors) end
  return n,errors,sensors
end
M.read=read
function M.arm(o,a)
  o.startCheck={values=a.baseline,code=a.choice.code,changed=#a.verify,load=a.choice.fuel}
  local changes={}
  for _,r in ipairs(a.verify) do changes[#changes+1]=r.k..'='..r.was..'→'..r.want end
  U.report('garage target',#changes>0 and table.concat(changes,' ') or 'already matched')
end
function M.grid(o,c)
  local check=o.startCheck
  if not check then return end
  if not o.settings.engineer or not o.settings.autoSetup or o.online or c.isAIControlled then
    o.startCheck=nil;return
  end
  local t=o.t
  if t<(check.next or .18) then return end
  check.next=t+.20
  local n,errors,sensors=read(check.values,c,true)
  local ok=#errors==0 and n>0
  if not ok and t<1.45 then return end
  o.startCheck=nil
  if ok and check.load then o.startLoad=check.load;o.startBurn=check.load.rate end
  local msg
  if ok then
    local amount=check.values.FUEL
    msg='Старт  ·  '..check.code..(amount and '  ·  '..amount..' л' or '')..'  ·  Сверено '..n
  else msg='Старт  ·  '..(errors[1] or 'Нет данных')..(#errors>1 and '  + '..(#errors-1) or '') end
  if o.garage then o.garage.gridStatus=msg end
  local life=ok and 4 or 8
  o.setupNotice={msg=msg,ok=ok,life=life,expires=t+life}
  U.report('garage grid',string.format('%d matched, %d sensors, %d changed · %s',n,sensors,check.changed,
    ok and msg or table.concat(errors,', ')))
end
return M

local P=require('ch_paint')
local C=P.C
local abs,min,max,floor=math.abs,math.min,math.max,math.floor
local D={}
local ramp={}
for i=1,18 do
  local t=(i-1)/17
  if i<=9 then ramp[i]=P.ink(46+169*t*2,220+11*t,8)
  elseif i<=15 then ramp[i]=P.ink(255,228-(i-10)*12,5)
  else ramp[i]=P.ink(255,86-(i-16)*21,27) end
end
local function tach(v,design)
  if not v.shift or not v.rpm then return false end
  local q=v.rpm/v.shift
  local relative=q<design.ramp and q/design.ramp*.36 or .36+(q-design.ramp)/(1-design.ramp)*.64
  local lit=min(18,floor(relative*18+.35))
  local light=v.isCut or q>=1 and not v.top
  local bright=q>=design.alert and not v.top
  for i=1,18 do
    local x=18+(i-1)*17.65
    local col=i<=lit and (light and C.red or (bright and i>=16) and C.red or ramp[i]) or C.idle
    P.quad(x+2.1,12,x+18,12,x+15.9,26,x,26,col)
  end
  return light
end
local function feature(o,v,design)
  if design.focus=='slip' then
    local slip=v.slip and (abs(v.slip)<.5 and '0°' or string.format('%+.0f°',v.slip)) or '—'
    local suffix=''
    if v.combo then suffix='   ×'..P.int(v.combo)
    elseif v.driftScore then suffix='   '..P.int(v.driftScore)..' PT'
    elseif o.grid.nearN>0 and o.grid.near[1].closing then suffix=string.format('  %+.1f m/s',o.grid.near[1].closing) end
    return 'SLIP  '..slip..suffix,v.slip and abs(v.slip)>50 and C.amber or C.mid
  elseif v.cap.ers and v.budget and v.kj and v.used then
    local q=floor(v.kj*.1+.5)
    if q~=v.kjTick or v.budget~=v.lastBudget then
      v.kjTick=q;v.lastBudget=v.budget
      v.runMJ=string.format('ERS  %.2f/%.2f MJ',v.kj*.001,v.budget*.001)
    end
    return v.runMJ,v.used>=.95 and C.amber or C.mid
  elseif design.focus=='brakes' and v.hasDiscs and v.frontDisc and v.rearDisc then
    return 'DISC  '..P.int(v.frontDisc)..'° / '..P.int(v.rearDisc)..'°',C.mid
  elseif design.focus=='axle' and v.frontLoad then
    local axle=v.traction==1 and 'FWD' or v.traction==0 and 'RWD' or (v.traction==2 or v.traction==3) and 'AWD' or ''
    return axle..'  FRONT '..P.int(v.frontLoad)..'%',C.mid
  elseif v.ersName then return v.ersName,C.mid
  elseif v.shift then
    local marker=v.shiftSource=='limit' and 'LIMIT' or 'SHIFT'
    return marker..'  '..P.int(v.shift)..' RPM',C.mid
  end
end
local function bias(v,line,col)
  if not line and not v.bias then return end
  local short=line and v.bias
  local y,h=short and 34 or 41,short and 34 or 44
  P.rect(353,y,149,h,C.cell,11)
  if v.bias then
    if v.bias~=v.prevBias then v.prevBias=v.bias;v.biasText=string.format('%.1f',v.bias) end
    P.mid(365,y,42,h,'BB',short and 22 or 24,C.label)
    P.digits(407,y,83,h,v.biasText,short and 27 or 30,C.white,0)
  end
  if line then
    if short then P.mid(354,69,147,19,line,15,col)
    else P.mid(356,y,143,h,line,20,col) end
  end
end
-- The widths are fixed for a given equipment mask. Activation changes ink only.
local weights={1.19,1.71,1.48,1,1.07,1.2,1.2,.62,1.55}
local function slots(v,mask)
  local list,total={},0
  for j=1,9 do
    if mask%2==1 then
      list[j]={start=total,weight=weights[j]}
      total=total+weights[j]
    end
    mask=floor(mask/2)
  end
  local unit=min(163,498/total)
  for _,r in pairs(list) do
    r.x=(512-total*unit)*.5+r.start*unit;r.w=r.weight*unit
  end
  v.slots=list
  return list
end
local function cell(r,label,value,col,part,accent)
  if r.start>0 then P.rect(r.x-.55,104,1.1,24,C.glint) end
  local x,w=r.x+4,r.w-8
  local size=min(20.5,15+r.w*.048)
  if accent then P.rect(x,100,w,33,accent,7) end
  if not value then P.mid(x,97,w,38,label,size,col);return end
  local gap=min(6,w*.05)
  local wl=(w-gap)*part
  local left=accent and C.ink or C.paper
  P.right(x,97,wl,38,label,size,left)
  P.text(x+wl+gap,97,w-wl-gap,38,value,size,col)
end
-- The controller range belongs to this car. Cache the label per slot so
-- even rapid ABS/TC activation only changes colour, never text or layout.
local function level(r,label,n,limit,active)
  if r.n~=n or r.limit~=limit then
    r.n=n;r.limit=limit
    r.caption=label..' '..P.int(n)..(limit and limit>=n and '/'..P.int(limit) or '')
  end
  cell(r,r.caption,nil,active and C.ink or n==0 and C.quiet or C.paper,0,active and C.amber)
end
local function equipment(v,foot,col)
  local mask=(v.cap.drs and 1 or 0)+(v.cap.ers and (v.deploy or v.charging or v.ersMode or v.ersName) and 2 or 0)
      +((v.pitLimit or v.pitManual) and 4 or 0)+(v.cap.ers and v.charge and 8 or 0)
      +(v.tc and 16 or 0)+(v.tc2 and 32 or 0)+(v.abs and 64 or 0)+(v.cap.hand and v.hand and 128 or 0)
  if foot then mask=mask+256 end
  if mask==0 then return false end
  if v.slotMask~=mask then v.slotMask=mask;slots(v,mask) end
  local r=v.slots
  if r[1] then
    cell(r[1],'DRS',v.drsOpen and 'OPEN' or v.drsAllowed and 'READY' or 'OFF',
      v.drsOpen and C.ink or v.drsAllowed and C.green or C.label,.41,v.drsOpen and C.green)
    if v.zone and not v.drsOpen then P.rect(r[1].x+12,132,r[1].w-24,2,v.drsAllowed and C.green or C.label,1) end
  end
  if r[2] then
    local push=v.deploy and v.deploy>.02
    local label=push and 'DEPLOY' or v.charging and 'REGEN' or v.ersName or 'IDLE'
    local slot=r[2]
    -- Delivery modes are indexed from zero in AC. Display the position
    -- in the selector while preserving the name and live deployment state.
    if slot.mode~=v.ersMode or slot.limit~=v.ersMax then
      slot.mode=v.ersMode;slot.limit=v.ersMax
      slot.caption=v.ersMode and v.ersMax and v.ersMax>1
        and 'ERS '..P.int(v.ersMode+1)..'/'..P.int(v.ersMax) or nil
    end
    cell(slot,slot.caption or 'ERS',label,push and C.green or v.charging and C.blue or C.mid,slot.caption and .45 or .37)
  end
  if r[3] then
    local on=v.pitActive or v.pitWorking
    cell(r[3],'PIT',on and (v.pitLimit and P.int(v.pitLimit)..' км/ч' or 'ON') or 'OFF',
      on and C.ink or C.mid,on and v.pitLimit and .31 or .47,v.speeding and C.red or on and C.green)
  end
  if r[4] then
    local color=v.charge<.12 and C.amber or v.charging and C.blue or C.green
    cell(r[4],'SOC',P.int(v.charge*100)..'%',color,.47)
  end
  if r[5] then level(r[5],'TC',v.tc,v.tcMax,v.tcActive) end
  if r[6] then level(r[6],'TC2',v.tc2,v.tc2Max,v.tcActive) end
  if r[7] then level(r[7],'ABS',v.abs,v.absMax,v.absActive) end
  if r[8] then cell(r[8],'HB',nil,v.hand>.03 and C.ink or C.mid,0,v.hand>.03 and C.amber) end
  if r[9] then cell(r[9],foot,nil,col) end
  return true
end
function D.draw(o)
  local v,design=o.vehicle,o.profile.design
  local any=v.cap.drs or v.cap.ers and (v.deploy or v.charging or v.ersMode or v.ersName or v.charge)
      or v.pitLimit or v.pitManual or v.tc or v.tc2 or v.abs or v.cap.hand and v.hand
  local line,col=feature(o,v,design)
  local sparse=not (v.cap.drs or v.cap.ers or v.tc or v.tc2 or (v.abs and v.cap.hand))
  local foot=sparse and line or nil
  local full=any or foot
  o.layout.fuel.y=o.layout.drive.y+o.layout.drive.k*((full and 140 or 96)+8.5)
  P.panel(512,full and 140 or 96)
  local light=tach(v,design)
  if not v.rpm or not v.shift then P.rect(18,18,315,2,C.line) end
  P.digits(343,3,105,31,P.int(v.rpm),25.5,light and C.red or C.white,1)
  P.text(455,7,47,27,'RPM',15.5,C.paper)
  P.rect(10,35,110,53,light and C.red or C.cell,12)
  local gear=v.gear and (v.gear<0 and 'R' or v.gear==0 and 'N' or P.int(v.gear)) or '—'
  P.digits(10,31,110,61,gear,#gear==2 and 49 or 57,C.white,0)
  P.digits(127,31,139,61,P.int(v.speed),56,C.white,1)
  P.text(276,55,72,31,'KM/H',19,C.paper)
  if foot then bias(v) else bias(v,line,col) end
  if full then P.rect(12,94,488,1,C.line);equipment(v,foot,col) end
end
return D

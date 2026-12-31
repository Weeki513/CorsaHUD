-- Hot readings are continuous. Setup values follow the car's own click grid.
-- Never send a fractional or off-grid PSI to the integer native menu.
local U=require('ch_utils')
local M={}
local abs,round,floor=math.abs,U.round,math.floor
local idx={PRESSURE_LF=1,PRESSURE_RF=2,PRESSURE_LR=3,PRESSURE_RR=4}
function M.grid(r)
  if not r or not U.num(r.min,0,170) or not U.num(r.max,1,170) or r.min>=r.max
    or not U.num(r.step,1,100) or r.step~=floor(r.step)
    or r.min~=floor(r.min) or r.max~=floor(r.max)
    or (r.displayMultiplier and r.displayMultiplier~=1) then return end
  return {min=r.min,max=r.max,step=r.step}
end
function M.limits(o)
  local v=o.vehicle
  local rules=v.rulesCompound==v.compoundIndex and v.pressureRules
  local now=o.t or 0
  if rules and (not v.retryRules or now<v.retryRules) then return rules end
  -- Some cars expose their spinners only after the first physics frames.
  -- Complete the same table so a stint already in progress sees the limits.
  rules=rules or {}
  local exposed={}
  local ok,list=pcall(ac.getSetupSpinners)
  if ok and list then
    for _,r in pairs(list) do
      local i=idx[r.name]
      if i then exposed[i]=true;rules[i]=M.grid(r) end
    end
  end
  -- Car data may specify the grid even when the garage list is not
  -- exposed in this session. Never guess a grid for a scaled spinner.
  if (not rules[1] or not rules[2] or not rules[3] or not rules[4]) and (not v.pressureRules or v.rulesCompound~=v.compoundIndex) then
    local has,ini=pcall(function() return ac.INIConfig.carData(0,'setup.ini') end)
    if has and ini then
      for key,i in pairs(idx) do
        if not rules[i] and not exposed[i] then
          local valid,range=pcall(function()
            return M.grid{min=ini:get(key,'MIN',-1),max=ini:get(key,'MAX',-1),
              step=ini:get(key,'STEP',-1),displayMultiplier=ini:get(key,'DISPLAY_MULT',1)}
          end)
          if valid then rules[i]=range end
        end
      end
    end
  end
  v.retryRules=nil
  for i=1,4 do if not rules[i] then v.retryRules=now+5;break end end
  v.rulesCompound=v.compoundIndex
  v.pressureRules=rules
  return rules
end
function M.onGrid(g,x)
  return g and U.num(x,g.min,g.max) and abs(x-round(x))<.001 and (round(x)-g.min)%g.step==0
end
-- If different starts have not yet been observed, assume equal change in
-- stationary and running PSI. The predicted value is an estimate, not a fit.
function M.estimate(g,base,hot,target,slope,last)
  if not M.onGrid(g,base) or not U.num(hot,.01,170) or not U.num(target,.01,170) then return end
  local k=U.num(slope,.55,1.8) or 1
  local raw=(target-hot)/k
  local delta=(raw<0 and -1 or 1)*floor(abs(raw)/g.step+.5)*g.step
  -- A tenth of PSI around the midpoint must not alternate two clicks
  -- on every corner. Leave the displayed measurement untouched.
  if last and last*raw>0 and abs(raw-last)<.65*g.step and M.onGrid(g,base+last) then delta=last end
  -- Outside the plan's adjustment range ask for a setup review instead of
  -- pretending a clipped value reaches the target.
  if abs(delta)>5 or not M.onGrid(g,base+delta) then return nil,raw end
  return delta,raw,hot+delta*k
end
-- Return a legal, per-wheel cold setting and the predicted running PSI.
-- A single session with one baseline cannot identify a response slope.
function M.personal(g,i,grid,base,target)
  if not g or not g.offset or not g.offset[i] or not g.gainN or (g.gainN[i] or 0)<3 or not base or not target then return end
  local slope=g.slope and g.slope[i]
  -- A variation larger than half a real setup click, or a predicted
  -- improvement smaller than the observed noise, is not actionable.
  if not grid then return end
  local scatter=g.scatter and g.scatter[i] or 0
  if scatter>.5*grid.step*(slope or 1) then return end
  local hot=base*(slope or 1)+g.offset[i]
  local delta,raw,after=M.estimate(grid,base,hot,target,slope)
  if delta==nil then return end
  if delta~=0 and abs(hot-target)-abs(after-target)<=math.max(.1,scatter) then return base,hot,hot,raw end
  return base+delta,after,hot,raw
end
-- Live indicators follow the sensor. A pit plan can additionally use the
-- last verified sample from this set while measurements are settling.
function M.service(q,w)
  if not q or not w or w.blown or (w.susp or 0)>.001 or w.supported==false
     or w.core and w.band and w.core>w.band.hi then return end
  if q.delta then return q end
  local a=q.plan
  if a and w.psi and w.core and w.band and w.static==a.base and w.target==a.target then return a end
end
-- A tyre order writes all four cold values, even for a one-corner edit.
-- Keep the manual and automatic paths on the same legal grid.
function M.check(grid,base,delta)
  if not M.onGrid(grid,base) then return false,'Нет данных о шаге или стартовом PSI' end
  if abs(delta)>5 then return false,'Предел коррекции ±5 PSI' end
  if not M.onGrid(grid,base+delta) or base+delta<1 or base+delta>100 then
    return false,string.format('Диапазон %g–%g PSI  ·  шаг %g',grid.min,grid.max,grid.step)
  end
  return true
end
function M.available(o)
  local grid=M.limits(o)
  for i=1,4 do
    local base=o.vehicle.wheels[i].static
    if not U.num(base,1,100) or abs(base-round(base))>.001 then return false,'Нет стартового PSI для комплекта' end
    if grid[i] and not M.onGrid(grid[i],base) then return false,'Стартовое PSI вне сетки автомобиля' end
  end
  return true
end
return M

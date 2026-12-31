local M=require('ch_setup_compare')
local cfg={tyre=0,setup='CAMBER_LF=-20;ABS=3;FUEL=30',fuel=30,temp=31,tank=100}
local function options(s)
  local t={}
  for k,v in s:gmatch('([%w_]+)=([%d%-]+)') do t[k]=tonumber(v) end
  return t
end
local group={}
local function series(setup,base,temp)
  for i=1,3 do
    M.sample(group,{tyre=0,setup=setup,fuel=27,temp=temp or 29,psi={},ms=base+40*i},cfg,options,'source')
  end
end
series(cfg.setup,102000);series('CAMBER_LF=-17;ABS=3;FUEL=29',101550)
series('CAMBER_LF=-19;ABS=1;FUEL=30',97000)
series('CAMBER_LF=-16;ABS=3;FUEL=30',96000,47)
series('CAMBER_LF=-18;ABS=3;FUEL=30',101900)
M.finish(group)
assert(group.test.delta==450 and group.test.n==3 and group.test.changes[1].want==-17)
return 'OK one-setting contrast, excluded mixed changes, weather and noise'

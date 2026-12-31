"""Test the digit segmentation independently of CSP and rendered images."""
from run import lua51,ROOT
rt=lua51.LuaRuntime(unpack_returned_tuples=True)
rt.execute('package.path="./src/CorsaHUD/?.lua;"..package.path')
src=(ROOT/'src/CorsaHUD/ch_pit_menu.lua').read_text()
assert src.endswith('\nreturn M\n')
print(rt.execute(src.rsplit('\nreturn M\n',1)[0]+"""
local function token(n)
  local chars='+'..n
  local dx=46-4*#chars
  local a={}
  for i=1,#chars do
    local g={unpack(model[chars:sub(i,i)][1])}
    g.left=dx;dx=dx+8;a[i]=g
  end
  return a
end
for _,v in ipairs({'0','1','3','6','8','9','12','16','17','22','25','30','111','180'}) do assert(amount(token(v))=='+'..v,v) end
assert(not amount(token('181')) and not amount(token('00')))
local a=token('2')
a[3]={44385,left=56}
assert(not amount(a),'unreadable adjacent character')
a[3]={42273,left=55}
assert(not amount(a),'decimal point')
a=token('0');a[3]={44385,left=69}
local s,_,hint=amount(a)
assert(s=='+0' and hint,'isolated right edge')
a=token('0');a[1].left=20;a[2].left=29
a[3]={46218,46218,left=39}
a[4]={unpack(model['3'][1])};a[4].left=48
a[5]={46218,46218,left=69}
assert(amount(a)=='+0','bracketed note')
return 'OK signed fuel, two-digit orders, annotation, occlusion, decimal rejection'
"""))

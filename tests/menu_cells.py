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
-- Quantized columns and artificial bars only. A qualifying compound
-- must not turn into a different letter on the way through the menu.
local function char(k,start)
  local g={unpack(model[k][1])};g.left=start
  return g
end
assert(decode({char('Q',0)})=='Q' and decode({char('O',0)})=='O')
local wing={char('+',0),char('0',8),{46218,46218,left=20},char('1',24),char('4',31),{46218,46218,left=39}}
assert(wingValue(wing)=='+0(14)')
wing[1]={42273,42273,42273,42273,left=1}
assert(wingValue(wing)=='-0(14)')
wing[1]={42273,42273,42273,42273,42273,42273,left=0}
assert(wingValue(wing)=='-0(14)')
local minus=token('12');minus[1]=wing[1]
assert(not amount(minus))
wing[4]=char('O',25);assert(not wingValue(wing))
wing[4]=char('1',24);wing[3].left=15;assert(not wingValue(wing))
-- A single lucky threshold is not enough. Simulate glare that merges
-- a bracket, and reject a disagreement between two possible controls.
local function cutTest(cuts)
  local real=glyphs
  glyphs=function(_,_,_,_,c)
    if not c or not cuts[c] then return {} end
    return {char('+',0),char('0',8),{46218,46218,left=20},char(cuts[c],24),{46218,46218,left=39}}
  end
  local value=readWing({},0,0)
  glyphs=real
  return value
end
assert(cutTest{[172]='4',[180]='4'}=='+0(4)')
assert(not cutTest{[172]='4'})
assert(not cutTest{[172]='4',[180]='4',[188]='5'})
-- A row with a dark and a bright half may need local contrast.
-- Do not accept a skipped leading digit, an offset digit or a conflict.
do
  local original={char('1',37),char('8',45)}
  local real=glyphs
  local function pressure(set)
    glyphs=function(_,_,_,_,c,adaptive)
      if not adaptive then return {} end
      local digit=set[c]
      if not digit then return {} end
      return {char('1',37),char(digit,45)}
    end
    local value=retry({},0,0,pressureDigits,original)
    glyphs=real
    return value
  end
  assert(pressure{[145]='8',[153]='8'}=='18')
  assert(not pressure{[145]='8',[153]='6'})
  assert(not pressure{[145]='8'})
  original[2].left=49
  assert(not pressure{[145]='8',[153]='8'})
  original[2]=nil
  assert(not pressure{[145]='8',[153]='8'})
  local dim=string.rep(string.char(45),3)
  local light=string.rep(string.char(125),3)
  local line=string.rep(light,20)
  local rows={}
  for j=1,19 do rows[j]=line end
  rows[10]=string.rep(dim,4)..string.rep(string.char(182),3)..string.rep(dim,5)..
           string.rep(light,4)..string.rep(string.char(182),3)..string.rep(light,5)
  local field={off=1,step=60,stride=3,pixels=table.concat(rows)}
  assert(#glyphs(field,0,9,20,153)==2 and #glyphs(field,0,9,20,153,true)==1)
end
-- Synthetic title bars, no image or game data. The repair section has
-- a real vertical displacement in addition to the number of controls.
local function bar(pattern)
  local bright,dark=string.rep(string.char(255),3),string.rep(string.char(0),3)
  local row=string.rep(bright,4)
  for _,n in ipairs(pattern) do row=row..string.rep(dark,n)..bright end
  return row..string.rep(bright,252-#row/3)
end
local function menu(n,bad)
  local blank=string.rep(string.char(255),252*3)
  local a={}
  for y=0,600 do a[y+1]=blank end
  a[234]=bar(n==0 and repairHeader or aeroHeader)
  if n>0 then a[1+math.floor(275+25.2*(n-1))]=bar(bad and {4,4} or repairHeader) end
  return {pixels=table.concat(a),off=1,step=#blank,stride=3,w=252,h=600}
end
for n=0,8 do
  local b=menu(n)
  local f=assert(layout(b,0,0))
  assert(f.count==n and #f.levels==9+n)
  if n>0 then
    assert(not layout(menu(n,true),0,0))
    b.h=f.levels[#f.levels]+8
    assert(not layout(b,0,0))
  end
end
assert(not layout(menu(9),0,0))
assert(not M.decode{wings=2,stride=3,pixels='short'})
return 'OK signed fuel, compound Q, aero rows 0..8, unsupported forms, ambiguous glyphs, truncated reads'
"""))

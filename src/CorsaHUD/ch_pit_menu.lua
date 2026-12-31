-- Native keyboard pit menu. Read a small region of an in-memory BMP and
-- require one unambiguous labelled form. No screenshot is saved by the app.
local M={}
local model=require('ch_pit_type')
local min,max,abs,floor=math.min,math.max,math.abs,math.floor
local byte=string.byte
local names={'ADDLITERS','COMPOUND','PRESSURELF','PRESSURERF','PRESSURELR','PRESSURERR','BODY','SUSPENSION','ENGINE'}
local levels={70,112,137,162,188,213,254,279,304}
local function uint(s,p)
  local a,b,c,d=byte(s,p,p+3)
  return a+256*(b+256*(c+256*d))
end
local function bitmap(raw)
  if type(raw)~='string' or #raw<100 or raw:sub(1,2)~='BM' then return end
  local w,h,offset=uint(raw,19),uint(raw,23),uint(raw,11)
  local bytes=byte(raw,29)/8
  if (bytes~=3 and bytes~=4) or w<300 or w>10000 then return end
  local step=floor((w*bytes+3)/4)*4
  if h>2147483648 then h=4294967296-h;offset=offset+1
  else offset=offset+1+step*(h-1);step=-step end
  if h<320 or h>8000 or abs(step)*h+uint(raw,11)>#raw then return end
  return {pixels=raw,w=w,h=h,step=step,off=offset,stride=bytes}
end
local function rgb(b,x,y)
  local p=b.off+b.step*y+x*b.stride
  local blue,green,red=byte(b.pixels,p,p+2)
  return red,green,blue
end
local function white(b,x,y)
  local r,g,u=rgb(b,x,y)
  return r and r>=235 and g>=235 and u>=235
end
local function red(b,x,y)
  local r,g,u=rgb(b,x,y)
  return r and r>=162 and r<218 and max(g,u)<38
end
local function valid(b,x,y)
  if x<0 or y<0 or x+252>b.w or y+317>b.h then return false end
  for _,dy in ipairs({7,49,91,233}) do
    if not white(b,x+239,y+dy) or not white(b,x+103,y+dy) then return false end
  end
  if white(b,x+240,y+27) or white(b,x+140,y+69) then return false end
  return true
end
local function find(b,x,y)
  if x and y then
    for dy=-2,2 do
      for dx=-1,1 do
        local i,j=floor(x)+dx,floor(y)+dy
        if valid(b,i,j) and white(b,i+251,j+5) and (i+252==b.w or not white(b,i+252,j+5))
          and white(b,i+219,j) and (j==0 or not white(b,i+219,j-1)) then return i,j end
      end
    end
  end
  -- Scan sparse white header strips. The label and value checks below remain
  -- mandatory, including when the user's previous menu coordinates changed.
  for j=3,b.h-310,8 do
    for i=b.w-14,80,-62 do
      if white(b,i,j) and white(b,i,j+42) and white(b,i,j+84) and white(b,i,j+226) and not white(b,i,j+64) then
        local x2=i
        while x2<b.w and x2-i<=260 and white(b,x2,j) do x2=x2+1 end
        local top=j
        while top>0 and j-top<19 and white(b,x2-22,top-1) do top=top-1 end
        if valid(b,x2-252,top) then return x2-252,top end
      end
    end
  end
end
-- Each glyph is a sequence of column descriptors: amount, first and last
-- ink, and number of strokes. Compare normalized local contrast.
local function glyphs(b,x,y,w,threshold)
  local cut=threshold or 163
  local result={}
  local current
  local origin=b.off+(y-9)*b.step+x*b.stride
  for dx=0,w-1 do
    local n,lo,hi,strokes,prev=0,19,0,0,false
    local p=origin+dx*b.stride
    for j=0,18 do
      local c,g,r=byte(b.pixels,p,p+2)
      local ink=min(c,g,r)>cut
      if ink then
        n=n+1;lo=min(lo,j);hi=j
        if not prev then strokes=strokes+1 end
      end
      prev=ink;p=p+b.step
    end
    if n==0 then current=nil
    else
      if not current then current={left=dx};result[#result+1]=current end
      current[#current+1]=n+32*lo+1024*hi+32768*strokes
    end
  end
  return result
end
local function distance(a,b,dy)
  local n=#a
  if n~=#b then return 100 end
  local d=0
  for i=1,n do
    -- A stock row centre can land one pixel above or below an integer
    -- position. Shift the two vertical coordinates, never the ink or stroke
    -- count. The same displacement is required throughout the whole glyph.
    local x,y=a[i],b[i]+(dy or 0)*1056
    if x~=y then
      d=d+abs(x%32-y%32)+.6*abs(floor(x/32)%32-floor(y/32)%32)
        +.6*abs(floor(x/1024)%32-floor(y/1024)%32)+1.2*abs(floor(x/32768)-floor(y/32768))
    end
  end
  return d/n
end
-- Glyphs repeat across 9 rows, across passes and between video frames.
-- Entries are indexed by the full column vector, not a lossy hash.
local memo,nmemo={},0
local function symbol(g,allowed,align)
    local key=(allowed or '*')..(align and '!' or ':')..table.concat(g,',')
    local found=memo[key]
    if found~=nil then return found end
    local best,alt,name=100,100,nil
    for k,variants in pairs(model) do
      if not allowed or allowed:find(k,1,true) then
        local d=100
        for i=1,#variants do
          local shape=variants[i]
          d=min(d,distance(g,shape))
          if align then d=min(d,distance(g,shape,-1),distance(g,shape,1)) end
        end
        if d<best then alt=best;best=d;name=k elseif d<alt then alt=d end
      end
    end
    if nmemo>=512 then memo={};nmemo=0 end
    local res=(best<=1.65 and alt-best>=.3 and name) or false
    memo[key]=res;nmemo=nmemo+1
    return res
end
local function decode(groups,allowed,align)
  local a={}
  for j,g in ipairs(groups) do
    local name=symbol(g,allowed,align)
    if not name then return nil,j end
    a[j]=name
  end
  if #a>0 then return table.concat(a) end
end
-- The transparent menu changes the contrast of antialiased edges as the
-- track moves behind it. Validate known multi-letter labels as complete
-- words; for numeric cells and compound codes retain strict digit matching.
local function word(a,k,limit,peak)
  if #a~=#k then return false end
  local total=0
  for i=1,#a do
    local options=model[k:sub(i,i)]
    if not options then return false end
    local d=100
    for _,shape in ipairs(options) do d=min(d,distance(a[i],shape)) end
    if peak and d>peak then return false end
    total=total+min(d,10)
  end
  return total/#a<=limit
end
-- A worker receives only ten strips of the menu. The rest of the
-- framebuffer never crosses the thread boundary and is not written to disk.
local function centre(b,y,j)
  return b.strips and (10+19*(j-1)) or y+levels[j]
end
local function labels(b,x,y)
  for j,k in ipairs(names) do
    local row=centre(b,y,j)
    -- Bright gravel behind the translucent pit window can lift the
    -- antialiased rim of ENGINE. Require the same complete label at
    -- two higher cutoffs. Never relax the matching of actual values.
    if not word(glyphs(b,x+2,row,110),k,1.75)
      and not (word(glyphs(b,x+2,row,110,173),k,1.75)
        and word(glyphs(b,x+2,row,110,181),k,1.75)) then return false,j end
  end
  return true
end
-- Only ADD LITERS is a signed integer. Keep numeric ink contiguous. Extra
-- hints must be optically separate from the token; never truncate a digit,
-- a decimal separator, a negative number or a damaged leading glyph.
local function inkHeight(g)
  local lo,hi=19,0
  for i=1,#g do lo=min(lo,floor(g[i]/32)%32);hi=max(hi,floor(g[i]/1024)%32) end
  return hi-lo+1
end
local function amount(groups)
  local n=#groups
  local value,ix=decode(groups,'+0123456789-',true)
  if value=='0' or value=='-' then return value end
  if n<2 or n>20 then return nil,ix end
  local j=1
  if decode({groups[1]},'+',true)~='+' then return nil,ix or 1 end
  local first=groups[1]
  local token={first}
  while j<n and j<4 do
    local prev,g=groups[j],groups[j+1]
    local gap=g.left-prev.left-#prev
    if gap<1 or gap>6 or not decode({g},'0123456789',true) then break end
    j=j+1;token[j]=g
  end
  if j<2 then return nil,ix or 2 end
  local s=decode(token,'+0123456789',true)
  if not s or not s:match('^%+%d%d?%d?$') or s:match('^%+0%d') or tonumber(s:sub(2))>180 then return nil,ix or j end
  local last=groups[j]
  local ctr=(first.left+last.left+#last)*.5
  if j==n then return s end
  local nextG=groups[j+1]
  local gap=nextG.left-last.left-#last
  if decode({nextG},'0123456789+-',true) then return nil,ix or j+1 end
  local suffix=groups[n]
  local allCtr=(first.left+suffix.left+#suffix)*.5
  local tall=inkHeight(nextG)
  local bracket=tall>=10 and #nextG<=4 and #suffix<=4 and inkHeight(suffix)>=10 and n>=j+3
  local unit=decode({nextG},'L',true)=='L'
  -- A centered token may have an isolated overlay at the far edge. For
  -- centered compound strings accept a bracketed note or a litre label.
  if (abs(ctr-46)<=2 and gap>=7 and nextG.left>=60)
    or (abs(allCtr-46)<=4 and ((gap>=2 and bracket) or (gap>=1 and unit))) then return s,nil,true end
  return nil,ix or j+1
end
local function readFuel(b,x,y,groups)
  local value,ix,extra=amount(groups)
  if value and not extra then return value end
  -- Require a second threshold to confirm a split string. Unknown glyphs
  -- after a plus and one digit must never be treated as a successful read.
  local a=amount(glyphs(b,x,y,92,153))
  local c=amount(glyphs(b,x,y,92,177))
  if a and a==c and (not value or value==a) then return a,nil,true end
  if value and extra and (value==a or value==c) then return value,nil,true end
  -- Numeric column statistics for this one cell; never log a screen image.
  local hints={}
  for j=1,min(#groups,14) do
    local g=groups[j]
    local char=decode({g},'+0123456789-L',true)
    hints[j]=(char or '?')..'@'..g.left..'x'..#g..(not char and #g<10 and '['..table.concat(g,'.')..']' or '')
  end
  return nil,'read1/'..(ix or 0)..' '..table.concat(hints,',')
end
-- The signed fuel amount can also have a lap estimate. Its glyphs
-- cover the old probes at +166/+242. Read only the blank gutter between
-- names and values, with a second row of samples outside the type.
local function selection(b,x,y)
  local n=0
  for dx=115,150,7 do
    if red(b,x+dx,y-6) then n=n+1 end
    if red(b,x+dx,y+6) then n=n+1 end
  end
  if n>=10 then return true end
  if n>=3 then return nil end
  return false
end
local function values(b,x,y)
  local a={x=x,y=y,cursor=0,preset=nil}
  local top=b.strips and 0 or y+28
  for i=1,3 do
    if red(b,x+18+(i-1)*84,top) and red(b,x+62+(i-1)*84,top) then
      if a.preset then return nil,'preset' end
      a.preset=i
    end
  end
  if not a.preset then return nil,'preset' end
  for j=1,9 do
    local row=centre(b,y,j)
    local selected=selection(b,x,row)
    if selected==nil then return nil,'cursor' end
    if selected then
      if a.cursor~=0 then return nil,'cursor' end
      a.cursor=j
    end
    local groups=glyphs(b,x+158,row,92)
    local allow=j==1 and '+0123456789-' or j>=3 and j<=6 and '0123456789-' or j>=7 and 'NOYESALLFRBTKH' or nil
    local s,ix
    if j==1 then s,ix,a.extra=readFuel(b,x+158,row,groups)
    elseif j==2 and word(groups,'NOCHANGE',1.05,4) then s='NOCHANGE'
    elseif j>=7 and word(groups,'YES',1.1,2.8) then s='YES'
    elseif j>=7 and word(groups,'NO',1.1,2.8) then s='NO'
    else s,ix=decode(groups,allow) end
    if not s and j>=3 and j<=6 then s,ix=decode(groups,allow,true) end
    if not s and j~=1 then return nil,'read'..j..'/'..tostring(ix or 0) end
    if j==1 then
      if not s then a.unread=ix
      elseif s=='-' or s=='0' then a[j]=0
      elseif s:match('^%+%d%d?%d?$') then a[j]=tonumber(s:sub(2))
      else return nil,'fuel' end
    elseif j==2 then a[j]=s
    elseif j<=6 then
      if not s:match('^%d%d?%d?$') or tonumber(s)>170 or tonumber(s)<1 then return nil,'pressure'..j end
      a[j]=tonumber(s)
    elseif j==7 then
      if s~='NO' and s~='YES' and s~='ALL' and s~='FRONT' and s~='REAR' and s~='BOTH' then return nil,'body' end
      a[j]=s
    else
      if s~='NO' and s~='YES' then return nil,'repair'..j end
      a[j]=s
    end
  end
  if a.unread then return nil,a.unread,a end
  return a
end
function M.read(data,x,y)
  local b=bitmap(data)
  if not b then return nil,'bmp' end
  x,y=find(b,x,y)
  if not x then return nil,'layout' end
  local ok,n=labels(b,x,y)
  if not ok then return nil,'label'..n end
  return values(b,x,y)
end
function M.strips(data,x,y)
  local b=bitmap(data)
  if not b then return nil,'bmp' end
  x,y=find(b,x,y)
  if not x then return nil,'layout' end
  local rows={}
  local w=b.stride*252
  local addr=b.off+b.step*(y+28)+x*b.stride
  rows[1]=data:sub(addr,addr+w-1)
  for j=1,9 do
    addr=b.off+b.step*(y+levels[j]-9)+x*b.stride
    for i=1,19 do rows[#rows+1]=data:sub(addr,addr+w-1);addr=addr+b.step end
  end
  return {pixels=table.concat(rows),stride=b.stride,x=x,y=y}
end
function M.decode(c)
  if (c.stride~=3 and c.stride~=4) or #c.pixels~=172*252*c.stride then return nil,'truncated' end
  local b={pixels=c.pixels,off=1,step=c.stride*252,stride=c.stride,strips=true}
  local ok,n=labels(b,0,0)
  if not ok then return nil,'label'..n end
  local raw,why,partial=values(b,0,0)
  local a=raw or partial
  if a then a.x=c.x;a.y=c.y end
  return raw,why,partial
end
-- Mixed string / integer keys are an unsafe JSON round-trip in AC. Return
-- named fields and an explicit dense value vector, also for an unread fuel row.
function M.reply(c)
  local raw,why,partial=M.decode(c)
  local a=raw or partial
  if not a then return JSON.stringify({why=why}) end
  local row={why=why,x=c.x,y=c.y,extra=a.extra or false,partial=not raw,preset=a.preset,cursor=a.cursor,values={}}
  for i=1,9 do row.values[i]=a[i] or false end
  return JSON.stringify(row)
end
local function unpackReply(s)
  local a=JSON.parse(s)
  if type(a)~='table' or not a.values then return nil,a and a.why or 'response' end
  local v=a.values
  if #v~=9 or type(a.preset)~='number' or type(a.cursor)~='number' or type(a.x)~='number' or type(a.y)~='number' then return nil,'response' end
  v.x=a.x;v.y=a.y;v.preset=a.preset;v.cursor=a.cursor;v.extra=a.extra
  if a.partial then v[1]=nil;return nil,a.why,v end
  return v
end
function M.request(data,x,y,done)
  if not ac.startBackgroundWorker or not JSON then return done(M.read(data,x,y)) end
  local crop,why=M.strips(data,x,y)
  if not crop then return done(nil,why) end
  ac.startBackgroundWorker('ch_pit_worker',crop,function(err,reply)
    if err or type(reply)~='string' or #reply>4096 then return done(nil,'worker') end
    local ok,raw,msg,partial=pcall(unpackReply,reply)
    if not ok then return done(nil,'response') end
    done(raw,msg,partial)
  end)
end
return M

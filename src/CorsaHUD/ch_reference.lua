-- Milliseconds at fixed progress, in workers only. A second difference
-- encodes smooth stretches in one printable byte per sample. Older arrays
-- remain readable with their original resolution.
local R={size=1500}
local floor,abs,min=math.floor,math.abs,math.min
function R.pack(trace)
  if type(trace)~='table' or #trace~=R.size then return trace end
  local out,prev,step={},0,0
  for i=1,R.size do
    local value=trace[i]
    if type(value)~='number' or value<prev or value>3600000 or value~=floor(value) then return end
    local d=value-prev-step
    step=value-prev;prev=value
    local u=d<0 and -2*d-1 or 2*d
    while u>=28 do out[#out+1]=string.char(63+u%28);u=floor(u/28) end
    out[#out+1]=string.char(35+u)
  end
  return table.concat(out)
end
function R.unpack(t,ms)
  if type(ms)~='number' or ms<=0 or ms>3600000 then return end
  if type(t)=='table' and (#t==200 or #t==R.size) then
    local previous=0
    for i=1,#t do
      local x=t[i]
      if type(x)~='number' or x<previous or x>ms or x~=floor(x) then return end
      previous=x
    end
    if previous==ms then return t end
    return
  end
  if type(t)~='string' or #t<R.size or #t>R.size*5 then return end
  local out,prev,step,u,m={},0,0,0,1
  for i=1,#t do
    local b=t:byte(i)-35
    if b<0 or b>=56 or m>28^4 then return end
    u=u+(b%28)*m
    if b>=28 then m=m*28
    else
      step=step+(u%2==0 and u/2 or -(u+1)/2)
      if step<0 or prev+step>ms or #out>=R.size then return end
      prev=prev+step;out[#out+1]=prev;u=0;m=1
    end
  end
  if #out==R.size and m==1 and prev==ms then return out end
end
local function feed(a,p,t)
  if p<a.p-.002 or p>1 or t<a.t or t-a.t>400 or p-a.p>.055 then return false end
  if p>a.p then
    local slope=(t-a.t)/(p-a.p)
    for k=#a.x+1,min(R.size,floor(p*R.size)) do
      a.x[k]=floor(.5+a.t+slope*(k/R.size-a.p))
    end
    a.t=t;a.p=p
  end
  return true
end
-- Locate only the winning legacy lap. Never read 20 Hz files on the HUD
-- thread or interpolate a coarse curve and call the result high precision.
function R.legacy(c,b)
  if not b or not b.segment or not b.lap or not b.src or not b.src:match('^ch%-%d+%-%d+$') then return end
  local dir=c.path..'/'..b.src
  if not io.dirExists(dir) then return end
  local n=0
  io.scanDir(dir,'*.tsv',function(k,attr)
    if not attr.isDirectory and k:sub(1,#b.src+1)==b.src..'-' then
      local id=tonumber(k:match('%-(%d%d%d%d%d%d)%.tsv$'))
      if id and id>n then n=id end
    end
  end)
  local function part(i)
    local body=io.load(dir..'/'..b.src..string.format('-%06d.tsv',i),'')
    if not body or #body>1048576 then return end
    local head,data,count=body:match('^([^\r\n]+)\r?\nrow\tsegment\t[^\n]*\n(.*)\n#end\t(%d+)%s*$')
    if not count then return end
    local h={}
    for x in (head..'\t'):gmatch('([^\t]*)\t') do h[#h+1]=x end
    if h[1]~='#CHUD' or h[2]~='1' or h[3]~=b.src or h[4]~=c.car or h[5]~=c.track or h[6]~=c.layout
       or h[10]~='DRIVER' or h[12]~=c.patch or tonumber(h[13])~=i or abs((tonumber(h[8]) or 0)-c.length)>2 then return end
    return data,tonumber(count)
  end
  local lap=b.lap-1
  local lo,hi=1,n+1
  while lo<hi do
    local i=floor((lo+hi)/2)
    local data=part(i)
    if not data then return end
    local seg,l=data:match('^%d+\t(%d+)\t[^\t]+\t(%d+)\t')
    if not seg then return end
    if tonumber(seg)<b.segment or tonumber(seg)==b.segment and tonumber(l)<lap then lo=i+1 else hi=i end
  end
  local a={x={},t=0,p=0}
  local prev,done
  for i=math.max(lo-1,1),min(n,lo+1200) do
    local data,count=part(i)
    if not data then return end
    local seen=0
    for line in data:gmatch('[^\r\n]+') do
      seen=seen+1
      local row,seg,l,t,p=line:match('^(%d+)\t(%d+)\t[^\t]+\t(%d+)\t(%d+)\t([%d%.]+)\t')
      if not row then return end
      if tonumber(seg)==b.segment and tonumber(l)==lap and not done then
        if prev and tonumber(row)~=prev+1 then return end
        prev=tonumber(row)
        if not feed(a,tonumber(p),tonumber(t)) then return end
      elseif prev then done=true end
    end
    if seen~=count then return end
    if done then break end
    if os.sleep and i%16==0 then os.sleep(0) end
  end
  if a.p>.965 and feed(a,1,b.ms) and #a.x==R.size then return a.x end
end
return R

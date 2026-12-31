-- The racing line is not necessarily the centre. Cache two independent offsets,
-- measured in metres along the local XZ normal, for each requested station.
local P=require('ch_paint')
local U=require('ch_utils')
local C=P.C
local R={}
local min,max,ceil,floor,sqrt=math.min,math.max,math.ceil,math.floor,math.sqrt
local asphalt=P.ink(29,31,34,.76)
local border=P.ink(250,250,250,.98)
local function index(m,j)
  if m.closed then return (j-1)%m.n+1 end
  if j>=1 and j<=m.n then return j end
end
local function section(m,i)
  if not m.edges then m.edges={} end
  local s=m.edges[i]
  if s then return s end
  local first=index(m,i-1) or i
  local last=index(m,i+1) or i
  local dx,dz=m.x[last]-m.x[first],m.z[last]-m.z[first]
  local len=sqrt(dx*dx+dz*dz)
  s={x=m.x[i],z=m.z[i],valid=false}
  m.edges[i]=s
  if len<.02 or len>max(50,6*m.length/m.n) then return s end
  -- In AC's car frame positive X is left when looking towards positive Z.
  local nx,nz=dz/len,-dx/len
  s.nx=nx;s.nz=nz
  if not ac.getTrackAISplineSides or m.noSides then return s end
  local ok,side=pcall(ac.getTrackAISplineSides,(i-1)/m.n)
  if not ok then m.noSides=true;return s end
  if not side then return s end
  local l,r=U.num(side.x,0,80),U.num(side.y,0,80)
  if not l or not r or l+r<1.5 or l+r>100 then return s end
  s.lx=s.x+l*nx;s.lz=s.z+l*nz
  s.rx=s.x-r*nx;s.rz=s.z-r*nz
  s.valid=true;s.width=l+r;s.left=l;s.right=r
  return s
end
R.section=section
local function stroke(rows,first,last,a,b,c,width)
  for j=first,last do
    local p=rows[j]
    P.point(p[a],p[b])
  end
  P.stroke(c,width)
end
local function paint(rows,i,j,valid)
  if j<=i then return end
  if valid then
    for k=i+1,j do
      local a,b=rows[k-1],rows[k]
      P.quad(a[1],a[2],b[1],b[2],b[3],b[4],a[3],a[4],asphalt)
    end
    stroke(rows,i,j,1,2,C.mapShadow,4.6);stroke(rows,i,j,3,4,C.mapShadow,4.6)
    stroke(rows,i,j,1,2,border,2.25);stroke(rows,i,j,3,4,border,2.25)
  else
    -- No side data on this stretch: only a centreline is justified.
    stroke(rows,i,j,5,6,C.mapShadow,6.5);stroke(rows,i,j,5,6,C.trace,3.1)
  end
end
function R.draw(a,m,progress)
  if not progress or not m.n or not m.length then return false end
  local i=floor(progress*m.n+.5)+1
  if i>m.n then i=m.closed and 1 or m.n end
  local s=section(m,i)
  local c,d,dx,dy=a.cos,a.sin,a.dx,a.dy
  local cx,cy=dx+s.x*c-s.z*d,dy+s.x*d+s.z*c
  -- At a pit or a jump, keep the vehicle at its world position even off track.
  local extra=min(65,sqrt((cx-a.px)^2+(cy-a.py)^2)/a.scale)
  local count=min(floor((m.n-1)/2),ceil((240/a.scale+extra+8)*m.n/m.length)+1)
  if not a.rows then a.rows={} end
  local rows=a.rows
  local n,first,valid=0,1,nil
  local stride=a.compact and max(1,ceil(count/54)) or 1
  local gap=max(20,3.8*stride*m.length/m.n)
  local from,to=count,count
  if a.compact then
    local step=m.length/m.n
    from=min(count,ceil((a.back+extra+14)/step)+1)
    to=min(m.n-from-1,ceil((a.front+extra+14)/step)+1)
    stride=max(1,ceil((from+to)/66))
    gap=max(20,3.8*stride*step)
  end
  for j=i-floor(from/stride)*stride,i+to,stride do
    local k=index(m,j)
    if k then
      local r=section(m,k)
      n=n+1
      local p=rows[n]
      if not p then p={};rows[n]=p end
      p[5]=dx+r.x*c-r.z*d;p[6]=dy+r.x*d+r.z*c
      p.valid=r.valid
      if r.valid then
        p[1]=dx+r.lx*c-r.lz*d;p[2]=dy+r.lx*d+r.lz*c
        p[3]=dx+r.rx*c-r.rz*d;p[4]=dy+r.rx*d+r.rz*c
      end
      if n>1 then
        local prev=rows[n-1]
        local both=prev.valid and p.valid
        local jump=(p[5]-prev[5])^2+(p[6]-prev[6])^2>(gap*a.scale)^2
        if jump or valid~=both then
          if valid~=nil then paint(rows,first,n-1,valid) end
          first=jump and n or n-1;valid=both
        end
      end
    end
  end
  if n>=2 then paint(rows,first,n,valid) end
  a.trackWidth=nil
  if s.valid then
    local delta=progress*m.n+1-i
    if delta>1 and m.closed then delta=delta-m.n end
    local offset=index(m,i+(delta<0 and -1 or 1))
    local other=offset and section(m,offset)
    a.trackWidth=other and other.valid and s.width+(other.width-s.width)*math.abs(delta) or s.width
  end
  return n>=2
end
function R.ticks(a,m,detail)
  if not m.timing or not m.n then return end
  for j=1,#m.timing do
    local s=section(m,min(m.n,floor(m.timing[j]*m.n+.5)+1))
    local x,y=a.dx+s.x*a.cos-s.z*a.sin,a.dy+s.x*a.sin+s.z*a.cos
    if s.nx and x>-20 and x<325 and y>-20 and y<222 then
      local nx,nz=s.nx*a.cos-s.nz*a.sin,s.nx*a.sin+s.nz*a.cos
      local l,r=7/a.scale,7/a.scale
      if detail and s.valid then l=s.left;r=s.right end
      local col=j==1 and C.red or C.blue
      P.line(x+nx*l,y+nz*l,x-nx*r,y-nz*r,C.ink,5)
      P.line(x+nx*l,y+nz*l,x-nx*r,y-nz*r,col,3)
    end
  end
end
R.index=index
R.section=section
return R

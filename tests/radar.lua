-- Diagram-only fixture. The real Spa centre and left/right offsets come from the
-- local track. Traffic follows synthetic smooth paths through the last chicane.
local F=require('fixture')
local G=require('ch_grid')
local Map=require('ch_track')
local Radar=require('ch_radar')
local P=require('ch_paint')
local sin,cos=math.sin,math.cos
local o
local function point(m,side)
  local p=(m/courseLength)%1
  local x,z,fx,fz=sampleTrack(p)
  local l,r=sampleSides(p)
  local d=(l-r)*.5-side
  return x+fz*d,z-fx*d
end
local function lane(m,id)
  local x=-.54-1.84*cos((m-6670)*.064)
  if id==1 then x=x+3.02
  elseif id==2 then x=x-1.86
  elseif id==3 then x=x-.98 end
  return x
end
local function path(m,id)
  -- Local smoothing of fixture motion only, never applied to actual car samples.
  local x,z=0,0
  for j=-2,2 do
    local s=m+j*1.2
    local a,b=point(s,lane(s,id))
    x=x+a;z=z+b
  end
  return x*.2,z*.2
end
local function place(id,m,speed)
  local c=F.cars[id]
  local x,z=path(m,id)
  local x1,z1=path(m-1.8,id)
  local x2,z2=path(m+1.8,id)
  local dx,dz=x2-x1,z2-z1
  local len=math.sqrt(dx*dx+dz*dz)
  local fx,fz=dx/len,dz/len
  c.look.x=fx;c.look.z=fz;c.side.x=fz;c.side.z=-fx
  c.position.x=x;c.position.z=z;c.position.y=0
  c.velocity.x=fx*speed;c.velocity.z=fz*speed
  c.splinePosition=(m/courseLength)%1
  c.aabbSize.x=1.98;c.aabbSize.z=5.4
end
function radarFrame(t)
  local car=F.car
  if not o then
    local track=Map.new(F.sim)
    o={track=track,grid=G.new(track),profile={design={radar=1.1},preset={standings=false}},
      settings={range=18,radar=true,map=3,board=false,alpha=78},
      vehicle={position=car.position,width=1.98,length=5.4},
      layout={radar={x=0,y=0,k=1,w=316,h=196}}}
    F.sim.carsCount=4
  end
  local m=6672+118*t
  place(0,m,16.86)
  place(1,m-6+14*t,18.86)
  place(2,m+11.5+sin(5*t),16.86+cos(5*t)*.7)
  place(3,m-8.5-3*t,16.43)
  o.t=t*7
  local v=o.vehicle
  v.lookX=car.look.x;v.lookZ=car.look.z;v.progress=car.splinePosition
  G.tick(o.grid,F.sim,car,o.profile,o.settings,o.t)
  P.begin(78);P.use(o.layout.radar);Radar.draw(o);P.finish()
  local a=o.grid.radarView
  assert(a and a.station and o.grid.nearN==3)
  for j=1,o.grid.nearN do
    local b=a.cars[j]
    local x,y=a.px+b.x*a.k,a.py+b.y*a.k
    assert(x>0 and x<a.w and y>0 and y<a.h)
    assert(math.abs(b.x^2+b.y^2-b.source.ds)<.0001)
  end
  return a.px,a.py,a.fx,a.k
end

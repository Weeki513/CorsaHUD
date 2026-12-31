-- Offline geometry fixtures in metres. No game or file system required.
local F=require('fixture')
local Q,G,S=require('ch_clearance'),require('ch_grid'),require('ch_settings')
local c=F.car
local function close(d,want) assert(d and math.abs(d-want)<1e-6,tostring(d)..' ~= '..want) end
local box=Q.new('unknown',{aabbSize=vec3(2,1,4)})
assert(box.box and Q.new('unknown',{})==nil)
close(Q.distance(box,box,3.17,0,1,0),.17)
close(Q.distance(box,box,2.3,4.4,0,-1),.5)
close(Q.distance(box,box,0,0,1,0),0)
close(Q.distance(box,Q.new('small',{aabbSize=vec3(1,1,1.5)}),0,0,0,-1),0)
assert(not Q.distance(box,box,4,0,0,-1,.5))
assert(not Q.distance(box,box,1,1,0,0))
assert(not Q.label(nil))
for _,m in ipairs({0,.003,.03,.05,.06,.209,.29999}) do
  assert(Q.label(m)=='<30 см' and Q.risk(m)==2)
end
assert(Q.label(Q.distance(box,box,2.3,0,0,-1))=='30 см' and Q.risk(.3)==1)
assert(Q.label(.999)=='99 см' and Q.risk(.999)==1 and Q.label(1)=='1,0 м' and Q.risk(1)==0)
assert(Q.label(12.7)=='13 м')
local L=require('ch_layout')
local key=L.camera({cameraMode=2,driveableCameraMode=1},{profile='GT3',id='mercedes_sls_gt3'})
local layout=L.solve(1800,1169,100,8,100,100,key)
assert(key=='Chase' and layout.radar.y>layout.height*.5 and layout.radar.y+196*layout.k<layout.row)
c.model='f1_2020_redbull'
local g=G.new({})
local cfg=S.decode('')
local function sample(t) G.tick(g,F.sim,c,{preset={standings=false}},cfg,t) end
local right=F.add(1,c.model)
right.position=vec3(-2.52,0,0)
local front=F.add(2,c.model)
front.position=vec3(0,0,5.702)
sample(0)
local a,b=g.near[1],g.near[2]
assert(a.id==2 and b.id==1 and a.ds>b.ds)
close(a.clearance,.209);close(b.clearance,.52)
assert(Q.label(a.clearance)=='<30 см' and Q.label(b.clearance)=='52 см')
assert(Q.risk(a.clearance)==2 and Q.risk(b.clearance)==1)
front.position.z=-5.702
sample(.1);assert(g.near[1].id==2);close(g.near[1].clearance,.209)
front.position.z=6.5
sample(.2);assert(g.near[1].id==1)
-- Rival 12 is outside the first eight by centre distance and is in
-- the same sector as eight others but wins by body gap.
for i=2,11 do
  local r=F.add(i,c.model)
  r.position=vec3(-2.75-.07*i,0,3.7+.04*i)
end
local last=F.add(12,c.model)
last.position=vec3(0,0,5.702)
sample(.3)
assert(g.totalNear==12 and g.nearN==8 and g.near[1].id==12)
-- A close car can be overtaken by one that was rejected on the last scan.
-- Compare only the visible nearest readout against a full contour scan.
local g2=G.new({})
local hits=0
c.model='mercedes_sls_gt3'
for i=1,25 do
  local r=F.cars[i] or F.add(i)
  r.model=c.model;r.position=vec3(0,0,i>6 and 120+i*5 or i*1.5+5)
end
for step=1,5 do
  F.cars[1].position.z=5+.7*step
  F.cars[6].position.z=9.5-.8*step
  G.tick(g2,F.sim,c,{preset={standings=false}},cfg,step*.05)
  local gap,which=math.huge,nil
  for i=1,6 do
    local r=g2.cars[i]
    if r.beyond then hits=hits+1 end
    local d=Q.distance(g2.footprint,r.footprint,r.lx,r.lz,r.fx,r.fz)
    if d<gap then gap=d;which=r end
  end
  assert(g2.nearN==6 and g2.near[1].id==which.id)
  close(g2.near[1].clearance,gap)
end
assert(hits>0)
local kart=Q.new('legion_kart',c)
assert(kart[1] and kart[1].si==0)
c.wheels[0].look=vec3(-.6,0,.8)
Q.prepare({footprint=kart},c,0,1)
close(kart[1].si,.6)
local count=0
for id in pairs(require('ch_perimeters')) do
  local q=Q.new(id,c)
  assert(q.profile and q.root and not q.box)
  count=count+1
end
return string.format('OK: %d car IDs, contour ranking with 12 candidates, angled, overlap, steering and colour boundaries',count)

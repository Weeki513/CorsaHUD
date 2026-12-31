-- A non-physical, opt-in personal best for solo practice. Load only an
-- existing light LOD from this car. Never alter the player's materials,
-- weather, race.ini, game objects or the native Hotlap recording.
local U=require('ch_utils')
local Book=require('ch_book')
local L=require('ch_laps')
local Trail=require('ch_trail')
local M={}
local abs,min,max,sqrt,floor=math.abs,math.min,math.max,math.sqrt,math.floor
local function visible(g,on)
  if g and g.node and g.shown~=on then g.node:setVisible(on);g.shown=on end
end
function M.hide(o) visible(o.guide,false) end
function M.release(o)
  local g=o.guide
  o.guide=nil
  if not g then return end
  g.retired=true
  if g.node then
    pcall(visible,g,false)
    if not g.loading then pcall(function() g.node:dispose() end) end
  end
end
local function fail(g,msg)
  visible(g,false)
  g.error=true;g.status='Призрак недоступен для этой модели'
  U.report('guide','unavailable '..tostring(msg))
end
local function name(cfg,index)
  local k=cfg:get('LOD_'..index,'FILE','')
  if k and k:lower():match('^[%w_ %-.]+%.kn5$') and not k:find('..',1,true) then return k end
end
-- Use only named rear-light meshes from our own LOD. Never tint an
-- arbitrary lens, wheel, brake disc or the actual car.
local function findLamps(m)
  local lamps,indices={},{}
  for i=1,m:size() do
    local n=(m:name(i) or ''):lower():gsub('[^%w]','')
    local k=(m:materialName(i) or ''):lower():gsub('[^%w]','')
    local function stop(s)
      return s:find('brakelight') or s:find('lightbrake') or s:find('lightsbrake')
        or s:find('stoplight') or s:find('lightstop') or s:find('brakelamp')
    end
    if not (n:find('reverse') or n:find('retro') or n:find('turnsignal') or n:find('disc')) then
      if stop(n) then indices[#indices+1]=i
      elseif stop(k) then indices.byMaterial=indices.byMaterial or {};table.insert(indices.byMaterial,i) end
    end
  end
  for _,i in ipairs(#indices==0 and indices.byMaterial or indices) do
    local ref=m:at(i)
    ref:ensureUniqueMaterials()
    lamps[#lamps+1]=ref
  end
  return lamps
end
local function paint(g,opacity,brake)
  -- Quantized transitions only. AC caches solid colour textures.
  local a=floor(255*opacity+.5)
  if a<1 then return false end
  if g.alpha==a and g.brake==brake then return true end
  local tint=rgbm(.43,.87,1,a/255)
  if g.alpha~=a then g.meshes:setMaterialTexture('txDiffuse',tint) end
  if g.lamps and #g.lamps>0 and (g.brake~=brake or brake) then
    local colour=brake and rgbm(1,.008,.006,min(.96,a/37)) or tint
    local glow=brake and rgb(8,.045,.01) or rgb(.1,.28,.4)
    for _,mesh in ipairs(g.lamps) do
      mesh:setMaterialTexture('txDiffuse',colour):setMaterialProperty('ksEmissive',glow)
    end
  end
  g.alpha=a;g.brake=brake
  return true
end
local function loadModel(g,id)
  if not id:match('^[%w_ %-.]+$') or id:find('..',1,true) then return fail(g,'car ID') end
  local lod=ac.INIConfig.carData(0,'lods.ini')
  local high=name(lod,0)
  local low=name(lod,2) or name(lod,1) or name(lod,3)
  if not high or not low or low:lower()==high:lower() then return fail(g,'no lighter LOD') end
  local folder='content/cars/'..id..'/'
  local parent=ac.findNodes('dynamicRoot:yes'):createNode('CorsaHUDPracticeGuide',false)
  if not parent then return fail(g,'no scene') end
  g.node=parent;visible(g,false)
  g.loading=true;g.status='Загружаю модель…'
  local function ready(err,model)
    if g.retired then parent:dispose();return end
    if err or not model then return fail(g,err or 'model') end
    g.model=model
    local m=model:findMeshes('?')
    if not m or m:size()==0 then return fail(g,'empty LOD') end
    -- Built-in AC material, no shader program or textures shipped by HUD.
    m:ensureUniqueMaterials()
    m:applyShaderReplacements('SHADER = ksPerPixel\nIS_TRANSPARENT = 1\nBLEND_MODE = ALPHA_BLEND')
    m:setTransparent(true):setBlendMode(render.BlendMode.AlphaBlend):setDepthMode(render.DepthMode.ReadOnly)
    m:setShadows(false):excludeFromSecondary(false):excludeFromCubemap(true)
    m:setMaterialProperty('ksEmissive',rgb(.1,.28,.4)):setMaterialProperty('ksAmbient',.64):setMaterialProperty('ksDiffuse',.5)
    local ok,lamps=pcall(findLamps,m)
    g.lamps=ok and lamps or {}
    g.meshes=m;g.ready=true
    U.report('guide','ready '..low..' / '..tostring(m:size())..' meshes / '..#g.lamps..' rear lights')
  end
  local ok,why=pcall(function()
    parent:loadKN5LODAsync(folder..low,folder..high,function(err,model)
      g.loading=false
      local done,e=pcall(ready,err,model)
      if not done and not g.retired then fail(g,e) end
    end)
  end)
  if not ok then g.loading=false;fail(g,why) end
end
local function match(o)
  local pb=o.laps.personal
  local b=o.rec and o.rec.fastPath
  local v=o.vehicle
  if b and b.tyre==v.compoundIndex and b.code==v.compound and (not pb or b.ms<pb.ms) then return b end
  if pb and pb.tyre==v.compoundIndex and pb.code==v.compound then return pb end
end
local function progress(trace,t)
  local lo,hi=0,#trace
  while lo+1<hi do
    local mid=floor((lo+hi)*.5)
    if trace[mid]<t then lo=mid else hi=mid end
  end
  local a=lo==0 and 0 or trace[lo]
  return (lo+min(1,max(0,(t-a)/max(1,trace[hi]-a))))/#trace
end
-- Old recordings only contain X/Z. Sample the road once per recorded
-- point, not once per frame. Interpolate the ground and normal together.
local function road(g,l,j)
  local a=g.line
  local known=a.road[j]
  if known~=nil then return known end
  local t=(j-1)*100
  local ray=g.ray
  ac.trackProgressToWorldCoordinateTo((progress(g.ref.trace,t)+l.start)%1,ray)
  ray.x=a.x[j];ray.z=a.z[j];ray.y=ray.y+3
  local hit=physics.raycastTrack(ray,g.down,6,g.pos,g.up)
  if not hit or hit<0 or hit>6 or not (g.up.y>.45) then a.road[j]=false;return false end
  local r={g.pos.y+.008,g.up.x,g.up.y,g.up.z}
  a.road[j]=r
  return r
end
local function smooth(x)
  x=max(0,min(x,1))
  return x*x*(3-2*x)
end
-- Record and training advance on lap time. The latter only repositions
-- at a witnessed sector boundary, with a brief cross-fade to empty space.
-- Chase rounds the cap over its final 100 ms. The cap never affects deltas.
function M.play(g,l,ref,cfg)
  local mode=cfg.ghostMode or 2
  local ms=l.ms
  if g.mode~=mode or g.lap~=l.n or g.segment~=l.segment or g.at and ms<g.at then
    g.mode=mode;g.lap=l.n;g.segment=l.segment;g.shift=0;g.sector=nil;g.seek=nil;g.prev=nil
  end
  g.at=ms
  local t=ms
  local fade=1
  if mode==2 then
    t=ms-(g.shift or 0)
    local limit=(cfg.ghostReset or 5)*100
    if l.sector and g.sector and l.sector==g.sector+1 and t-ref>limit then
      g.seek=ms;g.target=ms-ref-min(300,limit*.7)
    end
    g.sector=l.sector
    if g.seek then
      local elapsed=ms-g.seek
      if elapsed<110 then fade=1-smooth(elapsed/110)
      else
        g.shift=g.target;t=ms-g.shift;fade=smooth((elapsed-110)/220)
        if elapsed>=330 then g.seek=nil end
      end
    end
  elseif mode==3 and (cfg.ghostLimit or 0)>0 then
    local cap=ref+cfg.ghostLimit*100
    local d=ms-cap
    if d>100 then t=cap elseif d> -100 then t=ms-(d+100)^2/400 end
    if g.prev and t<g.prev and g.prev-t<150 then t=min(cap,g.prev) end
  end
  g.prev=t
  return t,fade*smooth((abs(t-ref)-100)/150)*(cfg.ghostAlpha or 14)*.01
end
local function place(g,l,v,ms,alpha)
  local a=g.line
  local x,y,z=Trail.sampleAt(a,ms)
  local player=v.position
  if not x or not player then return false end
  local dx,dz=x-player.x,z-player.z
  local distance=dx*dx+dz*dz
  g.rear=v.lookX and v.lookZ and dx*v.lookX+dz*v.lookZ<0 or false
  local safe=max(1.7,(v.length or 4.5)*.93)
  if distance<safe*safe or distance>250*250 then return false end
  alpha=alpha*smooth((sqrt(distance)-safe)/max(1.2,safe*.45))*smooth((250-sqrt(distance))/35)
  if alpha<.001 then return false end
  local span=a.stepMs>50 and 105 or 68
  local ax,ay,az=Trail.sampleAt(a,max(0,ms-span))
  local bx,by,bz=Trail.sampleAt(a,min(a.last,ms+span))
  local lx,ly,lz=bx-ax,by-ay,bz-az
  if lx*lx+lz*lz<.02 then return false end
  local pos,up,look=g.pos,g.up,g.look
  up.x=0;up.y=1;up.z=0
  if a.ground then
    local j=min(floor(ms*.01)+1,a.n-1)
    local r,s=road(g,l,j),road(g,l,j+1)
    if not r or not s or abs(r[1]-s[1])>4 then return false end
    local u=ms*.01-j+1
    y=r[1]+u*(s[1]-r[1])
    up.x=r[2]+u*(s[2]-r[2]);up.y=r[3]+u*(s[3]-r[3]);up.z=r[4]+u*(s[4]-r[4])
    local k=sqrt(up.x*up.x+up.y*up.y+up.z*up.z)
    up.x=up.x/k;up.y=up.y/k;up.z=up.z/k
    ly=-(lx*up.x+lz*up.z)/up.y
  end
  if abs(y-player.y)>max(6,sqrt(distance)*.55) then return false end
  pos.x=x;pos.y=y;pos.z=z
  local d=sqrt(lx*lx+ly*ly+lz*lz)
  look.x=lx/d;look.y=ly/d;look.z=lz/d
  g.node:setPosition(pos):setOrientation(look,up)
  return paint(g,alpha,Trail.brake(g.events,ms))
end
function M.update(o,s,c)
  if not o.settings.ghost or not o.settings.enabled or o.online or s.isReplayActive or s.isReplayOnlyMode
      or s.carsCount~=1 or s.raceSessionType~=1 or o.finished or not o.vehicle.driver
      or not o.settings.history or not o.settings.engineer then return M.release(o) end
  local g=o.guide
  if not g then
    g={pos=vec3(),look=vec3(),up=vec3(),down=vec3(0,-1,0),ray=vec3()}
    o.guide=g
    local cfg=ac.INIConfig.raceConfig()
    if cfg and cfg:get('GHOST_CAR','PLAYING',0)==1 then
      g.error=true;g.status='Включён штатный призрак AC';return
    end
  end
  if g.error then return end
  local book=o.book
  if book and book.query and not book.query.guide and not book.loading and not g.requested then
    g.requested=true;Book.read(o,s,c,true);book=o.book
  end
  if book and book.loading then g.status='Ищу лучший круг…';visible(g,false);return end
  local b=match(o)
  if not b or not b.trace or not b.trail then
    g.status='Нужна полная запись чистого круга';visible(g,false);return
  end
  if g.ref~=b then
    visible(g,false)
    g.ref=b;g.line=Trail.decode(b.trail,b.ms);g.events=Trail.events(b.braking,b.ms);g.mode=nil
    if not g.line then g.status='Неполная запись траектории';return end
    if g.line.ground then g.line.road={} end
    U.report('guide','PR '..U.time(b.ms)..' / '..g.line.n..(g.line.ground and ' XZ' or ' XYZ')..' / brake edges='..(g.events and #g.events or '-'))
  end
  if not g.line then return end
  if not g.node then loadModel(g,o.profile.id);return end
  if not g.ready then return end
  if g.statusRef~=b then g.status='Рекорд '..U.time(b.ms)..'  ·  со старта круга';g.statusRef=b end
  local v,l=o.vehicle,o.laps
  if not o.started or not l.hasLine or not l.begin or l.visited or v.pitLane or v.pitBox
      or not l.p or not l.ms or not v.speed or v.speed<5 or (s.focusedCar and s.focusedCar~=0) then
    visible(g,false);return
  end
  local ref,_,_,duration=L.referenceAt(l,l.p)
  if not ref or duration~=b.ms then visible(g,false);return end
  local at,alpha=M.play(g,l,ref,o.settings)
  visible(g,alpha>.001 and place(g,l,v,at,alpha))
end
return M

-- A non-physical, opt-in personal best for solo practice. Load only an
-- existing light LOD from a local car. Never alter the player's materials,
-- weather, race.ini, game objects or the native Hotlap recording.
local U=require('ch_utils')
local Book=require('ch_book')
local L=require('ch_laps')
local Trail=require('ch_trail')
local Duel=require('ch_duel')
local Profile=require('ch_ghost_profile')
local M={}
local abs,min,max,sqrt,floor=math.abs,math.min,math.max,math.sqrt,math.floor
local function visible(g,on)
  if g and g.shown~=on then
    if g.node and not g.marker then g.node:setVisible(on) end
    g.shown=on
  end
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
-- Cars without a separate lightweight KN5 still get a projected position
-- and two brake lights. Never silently put a different body on a lap.
local function fail(g,msg)
  visible(g,false)
  g.marker=true;g.ready=true;g.status='Лёгкой модели нет. Показываю положение на трассе.'
  g.point=vec3()
  U.report('guide','position only / '..tostring(msg))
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
local function loadModel(g,id,recorded)
  if not Profile.car(id) then return fail(g,'car ID') end
  local high,low
  if recorded then high=recorded.high;low=recorded.low
  else
    local ok,a,b=pcall(Profile.lods)
    if ok then high=a;low=b end
  end
  if not Profile.file(high) or not Profile.file(low) or low:lower()==high:lower() then return fail(g,'no lighter LOD') end
  local folder='content/cars/'..id..'/'
  local parent=ac.findNodes('dynamicRoot:yes'):createNode('CorsaHUDPracticeGuide',false)
  if not parent then return fail(g,'no scene') end
  g.node=parent;g.shown=nil;visible(g,false)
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
-- Lookup is only repeated on a new archive, compound, or recorded line.
-- All library candidates were matched to this car/layout and conditions by
-- the worker. A fallback never becomes the reference for timing or setups.
local function match(o,g)
  local pb,r,v=o.laps.personal,o.rec,o.vehicle
  local data=o.book and o.book.data
  local mode=o.settings.ghostMode or 2
  local fallback=mode~=1 and o.settings.ghostFallback~=false
  local version=r and r.pathVersion
  local fast=r and r.fastPath
  if g.scanned and g.data==data and g.book==o.book and g.pb==pb and g.version==version
      and g.fast==fast and g.tyre==v.compoundIndex and g.code==v.compound
      and g.pickMode==mode and g.allowOther==fallback then return g.picked end
  g.scanned=true;g.data=data;g.book=o.book;g.pb=pb;g.fast=fast;g.version=version
  g.tyre=v.compoundIndex;g.code=v.compound;g.pickMode=mode;g.allowOther=fallback
  local best,exact
  local q=o.book and o.book.query
  local function consider(b)
    if not b or type(b.trail)~='string' or type(b.trace)~='table' or #b.trace==0
        or type(b.ms)~='number' or type(b.code)~='string' or not b.tyre
        or g.rejected and g.rejected[b] or not Trail.similar(b.env,q) then return end
    local same=b.tyre==g.tyre and b.code==g.code
    if mode==1 and b.visual then return end
    if not same and (not fallback or exact or b.tyre==g.tyre or not g.code or not g.tyre) then return end
    if not best or same and not exact or b.ms<best.ms
        or b.ms==best.ms and (best.visual and not b.visual or not best.braking and b.braking) then
      best=b;exact=same
    end
  end
  consider(pb);consider(fast)
  if r and r.paths then for _,b in pairs(r.paths) do consider(b) end end
  if data and data.tyres then
    for _,group in pairs(data.tyres) do consider(group.fast);consider(group.playable) end
  end
  g.picked=best
  return best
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
function M.play(g,l,ref,cfg,out)
  local mode=cfg.ghostMode or 2
  local ms=l.ms
  if g.mode~=mode or g.out~=out or g.lap~=l.n or g.segment~=l.segment or g.at and ms<g.at then
    g.mode=mode;g.out=out;g.lap=l.n;g.segment=l.segment;g.shift=0;g.sector=nil;g.seek=nil;g.prev=nil
    -- On a practice out-lap the clocks can differ by the entire pit stop.
    -- Align once on rejoining, then play at recorded pace until the line.
    if out then g.shift=ms-ref-300 end
  end
  g.at=ms
  local t=ms-(g.shift or 0)
  local fade=1
  if mode==2 then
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
    local d=t-cap
    if d>100 then t=cap elseif d> -100 then t=t-(d+100)^2/400 end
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
  g.far=distance>250*250;g.close=distance<safe*safe
  if g.close or g.far then return false end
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
  if g.marker then
    g.glow=alpha;g.brake=Trail.brake(g.events,ms)
    return not g.rear
  end
  g.node:setPosition(pos):setOrientation(look,up)
  return paint(g,alpha,Trail.brake(g.events,ms))
end
function M.update(o,s,c)
  if o.guide then o.guide.meterAt=nil end
  if not o.settings.ghost or not o.settings.enabled or o.online or s.isReplayActive or s.isReplayOnlyMode
      or s.carsCount~=1 or s.raceSessionType~=1 or o.finished or not o.vehicle.driver
      or not o.settings.history or not o.settings.engineer then return M.release(o) end
  Duel.crossing(o)
  local d=o.laps.duel
  local selected=d and d.loaded
  local vehicle=o.profile and o.profile.id
  local id=d and d.selected and d.selected.car or vehicle
  local g=o.guide
  if g and g.modelID and g.modelID~=id then M.release(o);g=nil end
  if not g then
    g={modelID=id,pos=vec3(),look=vec3(),up=vec3(),down=vec3(0,-1,0),ray=vec3()}
    o.guide=g
    local cfg=ac.INIConfig.raceConfig()
    if cfg and cfg:get('GHOST_CAR','PLAYING',0)==1 then
      g.error=true;g.badge='Призрак AC';g.status='Включён штатный призрак AC';return
    end
  end
  if g.error then return end
  local book=o.book
  if not d and book and book.query and not book.query.guide and not book.loading and not g.requested then
    g.requested=true;Book.read(o,s,c,true);book=o.book
  end
  local v,l=o.vehicle,o.laps
  if not d and book and book.loading then
    g.status='Ищу лучший круг…';g.badge='Призрак · поиск';visible(g,false);return
  end
  -- Keep checking the cached same-car match while an automatic stand-in
  -- is running. A newly recorded local line takes priority on the next tick.
  if o.duel and o.duel.source==1 then
    o.duel.noLocal=not (book and book.loading) and not match(o,g)
  end
  local b
  if d then
    b=selected
    if not b then
      g.status,g.badge=Duel.reason(d);visible(g,false);return
    end
    if not b.trail or not b.trace or g.rejected and g.rejected[b] then
      g.status=b.trace and 'Есть дельта, траектория не сохранилась' or 'Сохранилось только итоговое время'
      g.badge=b.trace and 'Только дельта' or 'Только финиш'
      visible(g,false);return
    end
  else b=match(o,g) end
  if not b then
    g.status='Нужна полная запись чистого круга';g.badge='Нет траектории'
    if not g.waiting then U.report('guide','waiting for usable lap / '..tostring(v.compound));g.waiting=true end
    visible(g,false);return
  end
  g.waiting=nil
  local other=d and b.car~=vehicle or not d and b.tyre~=v.compoundIndex
  if g.ref~=b or g.other~=other then
    local reuse=g.line and g.ref and g.ref.ms==b.ms and g.ref.trail==b.trail
    if not reuse then
      visible(g,false)
      g.line=Trail.decode(b.trail,b.ms);g.mode=nil
      if not g.line then
        g.rejected=g.rejected or setmetatable({},{__mode='k'})
        g.rejected[b]=true;g.scanned=false;g.ref=nil;g.other=nil;g.status='Неполная запись траектории';g.badge='Нет траектории'
        U.report('guide','skipped incomplete line');return
      end
      if g.line.ground then g.line.road={} end
    end
    g.ref=b;g.other=other;g.events=Trail.events(b.braking,b.ms)
    local code=U.short(b.code,6)
    g.label=(other and 'Ориентир ' or 'Призрак ')..code
    g.detail=g.label..'  ·  '..U.time(b.ms)..(other and '  ·  другой состав' or b.visual and '  ·  этот заезд' or '')
    if d then
      g.label=b.tag
      g.detail=d.selected.title..'  ·  '..U.time(b.ms)
    end
    g.behind=d and other and U.short(g.label,11)..' сзади' or other and g.label or 'Призрак сзади'
    U.report('guide',(other and 'fallback ' or b.visual and 'session ' or 'line ')..U.time(b.ms)..' / '..code..
      ' on '..tostring(v.compound)..' / '..g.line.n..(g.line.ground and ' XZ' or ' XYZ')..' / brake edges='..(g.events and #g.events or '-'))
  end
  if not g.node and not g.marker then
    g.badge='Загрузка модели'
    local ok,err=pcall(loadModel,g,id,d and id~=vehicle and b or nil)
    if not ok then fail(g,err) end
    return
  end
  if not g.ready then g.badge='Загрузка модели';return end
  g.status=g.marker and (g.detail..'  ·  маркер без кузова') or g.detail
  -- The first practice lap has no witnessed timing line. It may guide
  -- visually on rejoining, but can never create a timed lap or a PR.
  local untimed=not (l.begin or l.resumed)
  local out=(o.settings.ghostMode or 2)~=1 and (l.visited or untimed and l.n==0) or false
  if l.resumed and g.lap==l.n and g.segment~=l.segment then g.segment=l.segment end
  if not o.started or not l.hasLine or (untimed or l.visited) and not out or v.pitLane or v.pitBox
      or not l.p or not l.ms or not v.speed or v.speed<(out and 35 or 5) or (s.focusedCar and s.focusedCar~=0) then
    g.badge=(v.pitLane or v.pitBox) and 'Призрак · пит'
      or out and 'От 35 км/ч' or untimed and 'С линии старта' or 'Призрак · старт'
    if v.pitLane or v.pitBox then g.mode=nil end
    visible(g,false);return
  end
  local ref=L.timeAt(b.trace,l.p)
  if not ref then g.badge='Нет привязки';visible(g,false);return end
  -- The G diagram always ends at the car's actual position on the track.
  g.meterAt=ref
  local at,alpha=M.play(g,l,ref,o.settings,out)
  local on=alpha>.001 and place(g,l,v,at,alpha)
  visible(g,on)
  if at>g.line.last then g.badge='Уже на финише'
  elseif abs(at-ref)<100 or alpha>.001 and g.close then g.badge='Рядом · скрыт'
  elseif alpha>.001 and g.far then g.badge=at<ref and 'Сзади >250 м' or 'Впереди >250 м'
  elseif at<ref then g.badge=g.behind
  else g.badge=g.label end
end
-- A flat arrow viewed from the cockpit collapses to a single horizontal
-- stroke. Project a raised outline at the recorded position, with depth,
-- a roof, rear corners and two separate brake strips. No imported mesh.
function M.marker(o)
  local g=o.guide
  if not g or not g.shown or not g.marker or not ui.projectPoint then return end
  local q,d,p,u=g.point,g.look,g.pos,g.up
  local own=o.profile and o.profile.id==g.modelID and o.vehicle
  local span=own and min(1.28,max(.6,(own.width or 1.9)*.5)) or .95
  local half=own and min(2.7,max(1,(own.length or 4.5)*.46)) or 2
  local function point(along,side,height)
    along=along*half;side=side*span
    q.x=p.x+along*d.x+side*d.z+height*u.x
    q.y=p.y+along*d.y+height*u.y
    q.z=p.z+along*d.z-side*d.x+height*u.z
    local a=ui.projectPoint(q)
    if a and U.valid(a.x) and U.valid(a.y) then return a end
  end
  local a,b=point(-.8,-1,.12),point(-.8,1,.12)
  if not a or not b then return end
  local size=sqrt((b.x-a.x)^2+(b.y-a.y)^2)
  local width=max(1.2,min(size*.032,3.5))
  local alpha=min(.88,(g.glow or 0)*5.5)
  local line=rgbm(.53,.91,1,alpha)
  local tail=g.brake and rgbm(1,.075,.035,min(1,alpha*2.6)) or rgbm(.65,.94,1,alpha)
  local l,r=point(-.8,-1,.59),point(-.8,1,.59)
  local c,e=point(-.8,-.52,.59),point(-.8,.52,.59)
  if not l or not r or not c or not e then return end
  if size>=13 then
    local f,h=point(-.12,-.44,1.04),point(-.12,.44,1.04)
    local i,j=point(.87,-.75,.33),point(.87,.75,.33)
    if not f or not h or not i or not j then return end
    local edge=rgbm(.24,.78,1,alpha*.72)
    ui.drawLine(l,i,edge,width);ui.drawLine(i,j,edge,width);ui.drawLine(j,r,edge,width)
    ui.drawLine(c,f,line,width);ui.drawLine(f,h,line,width);ui.drawLine(h,e,line,width)
    ui.drawLine(c,e,edge,width)
  end
  ui.drawLine(a,l,line,width);ui.drawLine(b,r,line,width);ui.drawLine(a,b,line,width)
  ui.drawLine(l,c,tail,width*1.9);ui.drawLine(r,e,tail,width*1.9)
end
return M

-- Keep the AC desk intact. Only the five known stock windows can be routed to a spare layer.
local N={}
local Paint=require('ch_paint')
local targets={AC_ESSENTIALS='drive',TYRES_APP='health',LAP_TIME='board',PEDALS='graph',KSMAP='map'}
local function change(id,layer)
  local handle=ac.accessAppWindow(id)
  if not handle then return false end
  handle:setRedirectLayer(layer,false)
  return true
end
local function restore(n)
  for _,app in ipairs(ac.getAppWindows() or {}) do
    if n.layerSet[app.name] and app.layer==n.layer then pcall(change,app.name,0) end
  end
end
local function leaderboard(n,want)
  if not ac.accessOverlayLeaderboardParams then return end
  local params=ac.accessOverlayLeaderboardParams()
  if not params then return end
  if want then
    if n.boardMode==nil then
      n.boardMode=params.displayMode
      if n.boardMode~=0 then params.displayMode=0 end
    end
  elseif n.boardMode~=nil then
    if params.displayMode==0 and n.boardMode~=0 then params.displayMode=n.boardMode end
    n.boardMode=nil
  end
end
local function dispose(n)
  if n.shot then
    local shot=n.shot
    n.shot=nil
    pcall(function() shot:dispose() end)
  end
  n.nextShot=nil;n.rateStart=nil;n.shots=0;n.hz=nil;n.lastHzLog=nil
end
function N.release(n)
  dispose(n)
  if n.boardMode~=nil then pcall(leaderboard,n,false) end
  if n.mirror then pcall(ac.redirectVirtualMirror,false);n.mirror=false end
  if n.damage then pcall(ac.redirectDamageDisplayer,false);n.damage=false end
  if n.fuel then pcall(ac.redirectFuelWarningIndicator,false);n.fuel=false end
  if n.layerSet then pcall(restore,n);n.layerSet=nil end
  n.count=0;n.tick=nil;n.active=false;n.layer=nil;n.retry=nil
end
local function isolate(n,o)
  local apps=ac.getAppWindows()
  if not apps then return end
  n.layerSet=n.layerSet or {}
  if not n.layer then
    local busy={}
    for _,app in ipairs(apps) do if app.layer and app.layer>0 then busy[app.layer]=true end end
    for id=3,1,-1 do if not busy[id] then n.layer=id;break end end
  end
  if not n.layer then return end
  local count=0
  for _,app in ipairs(apps) do
    local window=app.name
    local kind=targets[window]
    local hide=kind and (kind=='drive' and not o.failed.drive or kind=='map' and not o.failed.map and (o.track.x or o.track.file)
      or kind=='health' and o.settings.health and not o.failed.health
      or kind=='graph' and o.settings.board and (o.profile.preset.standings or o.settings.graph) and not o.failed.left
      or kind=='board' and o.settings.board and not o.failed.left)
    if n.layerSet[window] and app.layer~=n.layer then n.layerSet[window]=nil end
    if n.layerSet[window] and not hide then
      change(window,0);n.layerSet[window]=nil
    elseif hide and app.visible and app.layer==0 and change(window,n.layer) then
      n.layerSet[window]=true
    end
    if n.layerSet[window] then count=count+1 end
  end
  n.count=count
end
function N.tick(n,o)
  if not o.settings.clean then
    if n.active then N.release(n) end
    return
  end
  n.active=true
  -- Restore the stock indicator immediately if the fuel row disappears.
  local fuel=o.settings.fuel and not o.failed.fuel and o.vehicle and o.vehicle.fuel~=nil
  if ac.redirectFuelWarningIndicator and (not not fuel)~=(not not n.fuel) then
    if pcall(ac.redirectFuelWarningIndicator,not not fuel) then n.fuel=not not fuel end
  end
  if not n.tick or o.t>=n.tick then
    n.tick=o.t+3
    if ac.getAppWindows and ac.accessAppWindow then isolate(n,o) end
    leaderboard(n,o.profile.type==3 and o.settings.board and o.profile.preset.standings and not o.failed.left and o.grid.visible>0)
    local want=o.settings.health and not o.failed.health
    if want and not n.damage then ac.redirectDamageDisplayer(true);n.damage=true
    elseif not want and n.damage then ac.redirectDamageDisplayer(false);n.damage=false end
  end
end
-- Some cameras do not expose the AC virtual mirror. Keep the fallback entirely
-- inside the app, without synthesizing F11 or touching the user's gameplay.ini.
local U=require('ch_utils')
local function camera(n,o)
  if not n.shot then
    if not ac.findNodes or not ac.GeometryShot then return false end
    n.shot=ac.GeometryShot(ac.findNodes('sceneRoot:yes'),vec2(512,120),1,false)
    n.pos=vec3(0,0,0);n.look=vec3(0,0,0)
    n.flip1=vec2(1,0);n.flip2=vec2(0,1)
    n.shot:setSky(true)
    n.shot:setOriginalLighting(true)
    n.shot:setClippingPlanes(.08,360)
    n.shot:setOpaqueAlphaFix(true)
    n.cameraReady=false;n.translucent=false
  end
  -- Preserve the fractional frame remainder. A 55 Hz game must not turn a
  -- 60 Hz rear-view target into a 27 Hz feed. Never render twice to catch up.
  local now=os.preciseClock()
  local hz=o.settings.mirrorHz or 60
  local step=1/hz
  if not n.nextShot or n.targetHz~=hz or now<n.nextShot-step-.001 or now-n.nextShot>.25 then
    n.nextShot=now;n.rateStart=now;n.shots=0;n.hz=nil;n.targetHz=hz;n.lastHzLog=nil
  end
  if now+.00025>=n.nextShot then
    local car=ac.getCar(0)
    if not car then return false end
    local p,f,u=car.position,car.look,car.up
    if not p or not f or not u then return false end
    local ext,center=car.aabbSize,car.aabbCenter
    local rear=(o.vehicle.length or 4.5)*.5-(center and center.z or 0)+.07
    local high=(center and center.y or 0)+math.min(.65,(ext and ext.y or 1.25)*.36)+.14
    local q,d=n.pos,n.look
    q.x=p.x-f.x*rear+u.x*high;q.y=p.y-f.y*rear+u.y*high;q.z=p.z-f.z*rear+u.z*high
    d.x=-f.x-.052*u.x;d.y=-f.y-.052*u.y;d.z=-f.z-.052*u.z
    -- Transparent pass costs a second draw. Only request it for the
    -- practice ghost while it is actually behind the player.
    local ghost=o.guide
    local translucent=ghost and not ghost.marker and ghost.shown and ghost.rear or false
    if translucent~=n.translucent and n.shot.setTransparentPass then
      n.shot:setTransparentPass(translucent)
      n.translucent=translucent
    end
    n.shot:update(q,d,u,23)
    if not n.cameraReady then n.cameraReady=true;U.report('mirror','rear camera 512x120') end
    n.nextShot=n.nextShot+step
    if n.nextShot<=now then n.nextShot=now+step end
    local span=now-n.rateStart
    if span>=3 then
      n.hz=n.shots/span
      if not n.lastHzLog or now-n.lastHzLog>=60 then
        n.lastHzLog=now
        U.report('mirror rate',string.format('%.1f updates/s, target %d',n.hz,hz))
      end
      n.rateStart=now;n.shots=0
    end
    n.shots=n.shots+1
  end
  ui.drawImage(n.shot,n.p1,n.p2,Paint.C.white,n.flip1,n.flip2)
  return true
end
function N.drawMirror(n,o,rect)
  if not o.settings.mirror then
    if n.mirror then ac.redirectVirtualMirror(false);n.mirror=false end
    if n.shot then dispose(n) end
    n.retry=nil
    return false
  end
  local pos,size=n.p1,n.p2
  local k=rect.k
  pos.x=rect.x+3.5*k;pos.y=rect.y+3.5*k
  size.x=rect.x+(rect.w-3.5)*k;size.y=rect.y+(rect.h-3.5)*k
  local ok=false
  if n.mirror or not n.retry or o.t>=n.retry or n.retry-o.t>.41 then
    ok=ui.drawVirtualMirror and ui.drawVirtualMirror(pos,size)==true
    n.retry=o.t+.4
    if ok and not n.mirror then
      ac.redirectVirtualMirror(true);n.mirror=true;U.report('mirror','native')
      dispose(n)
    elseif not ok and n.mirror then ac.redirectVirtualMirror(false);n.mirror=false end
  end
  if not ok and not n.cameraFailed then
    local valid,result=pcall(camera,n,o)
    if not valid then
      n.cameraFailed=true;dispose(n);U.report('mirror fallback',result)
    else ok=result end
  end
  if ok then
    Paint.use(rect)
    Paint.outline(2.6,2.6,rect.w-5.2,rect.h-5.2,Paint.C.screen,12,5)
    Paint.outline(.55,.55,rect.w-1.1,rect.h-1.1,Paint.C.line,14,1)
  end
  return ok
end
function N.new() return {count=0,mirror=false,p1=vec2(0,0),p2=vec2(0,0)} end
return N

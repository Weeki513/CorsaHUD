-- CorsaHUD for AC / CSP 0.2.5. Garage changes and offline pit orders require explicit confirmation.
local U=require('ch_utils')
local H=require('ch_state')
local N=require('ch_native')
local Cost=require('ch_cost')
local Layout=require('ch_layout')
local Options=require('ch_options')
local Drive=require('ch_drive')
local Left=require('ch_left')
local Gauge=require('ch_gauge')
local Health=require('ch_health')
local Fuel=require('ch_fuel')
local Notices=require('ch_notices')
local EngineerView=require('ch_engineer_view')
local SetupView=require('ch_setup_view')
local Clock=require('ch_clock')
local Map=require('ch_map')
local Radar=require('ch_radar')
local Signals=require('ch_signals')
local Guide=require('ch_ghost')
local P=require('ch_paint')
local Cache=require('ch_cache')
local sim,view=ac.getSim(),ac.getUI()
local ctx,native,meters=H.new(),N.new(),Cost.new()
local origin=vec2(0,0)
local stopped=false
-- One reused sample. These spans belong to draw, including time in CSP calls.
local spans={map=0,radar=0,mirror=0}
local protect=H.protect
local function hide()
  if native.active or native.mirror or native.shot then N.release(native) end
end
local function handleError(key,err)
  hide()
  stopped=true
  ctx.failed[key]=true
  U.report('FAULT '..key,err)
  H.finish(ctx)
end
local function renderArea(key,r,fn)
  P.use(r)
  if not protect(ctx,key,fn,ctx) then ui.pathClear() end
end
local function panels()
  local l,cfg=ctx.layout,ctx.settings
  local v=ctx.vehicle
  if ctx.guide and ctx.guide.marker then protect(ctx,'guideMarker',Guide.marker,ctx) end
  ctx.fullMapSeconds=0;ctx.nearMapSeconds=0
  local tic=os.preciseClock()
  renderArea('map',l.map,Map.draw)
  spans.map=os.preciseClock()-tic
  spans.full=ctx.fullMapSeconds;spans.near=ctx.nearMapSeconds
  renderArea('drive',l.drive,Drive.draw)
  if cfg.board then
    if ctx.profile.preset.standings then renderArea('left',l.standings,Left.race)
    else renderArea('left',l.practice,Left.practice) end
  end
  if ctx.meter and l.gMeter and not ctx.failed.meterSample then renderArea('gMeter',l.gMeter,Gauge.draw) end
  if cfg.clock then renderArea('clock',l.clock,Clock.draw) end
  if cfg.fuel and v.fuel then renderArea('fuel',l.fuel,Fuel.draw) end
  if cfg.health then
    renderArea('health',l.health,Health.draw)
    if v.hitIndex>0 then renderArea('contacts',l.health,Health.events) end
    if cfg.warn and (ctx.notices or ctx.service or ctx.power or ctx.susp or ctx.bodyAlert or ctx.setupNotice) then renderArea('notices',l.notices,Notices.draw) end
  end
  local j=ctx.order
  local status=ctx.settings.engineer and EngineerView.hasStatus(ctx,j)
  if status and cfg.engineer then renderArea('pitStatus',l.pitStatus,EngineerView.status) end
  local screen=ctx.engineer and ctx.engineer.screen
  local advisor=screen and screen~='saved' or ctx.coach and ctx.coach.tip or ctx.trainer and (ctx.trainer.tip or ctx.trainer.reminder)
  if advisor and not ctx.failed.strategy and not sim.needsDPad and not (j and j.active) then
    renderArea('engineer',l.advisor,EngineerView.draw)
  end
  local hit=v.carHit
  if cfg.radar and (ctx.grid.nearN>0 or hit and ctx.t-hit.time<1.15) and not ctx.failed.grid then
    tic=os.preciseClock()
    renderArea('radar',l.radar,Radar.draw)
    spans.radar=os.preciseClock()-tic
  end
  tic=os.preciseClock()
  local _,mirror=protect(ctx,'mirror',N.drawMirror,native,ctx,l.mirror)
  spans.mirror=os.preciseClock()-tic
  if ctx.failed.mirror and (native.mirror or native.shot) then hide() end
  renderArea('signals',mirror and l.signals or l.noMirror,Signals.draw)
end
local function canvas()
  ui.pushDWriteFont(P.font)
  P.begin(ctx.settings.alpha)
  local ok,msg=pcall(panels)
  ui.popDWriteFont()
  if not ok then error(msg) end
  P.finish()
end
local function draw()
  local z,cfg,l=view.windowSize,ctx.settings,ctx.layout
  if not z or z.x<320 or z.y<180 then hide();return end
  local camera=Layout.camera(sim,ctx.profile)
  if not l or l.camera~=camera or l.width~=z.x or l.height~=z.y or l.size~=cfg.size or l.edge~=cfg.edge
    or l.density~=cfg.density or l.typeSize~=cfg.typeSize or l.alpha~=cfg.alpha or l.tyreSize~=cfg.tyreSize
    or l.f1RowDrop~=cfg.f1RowDrop or l.f1RadarDrop~=cfg.f1RadarDrop
    or l.board~=cfg.board or l.trainingStatus~=cfg.trainingStatus or l.raceTiming~=cfg.raceTiming or l.graph~=cfg.graph or l.dialOffset~=cfg.dialOffset or l.radarOffset~=(camera=='F1' and cfg.radarOffset or cfg.otherRadarOffset) then
    Cache.clear(ctx)
    ctx.layout=Layout.solve(z.x,z.y,cfg.size,cfg.edge,cfg.density,cfg.typeSize,camera,cfg)
    ctx.layout.alpha=cfg.alpha
    local r=ctx.layout.radar
    U.report('view',string.format('%s %s/%s, %dx%d, radar y=%.0f..%.0f, panels y=%.0f',
      camera,tostring(sim.cameraMode),tostring(sim.driveableCameraMode),z.x,z.y,r.y,r.y+r.h*r.k,ctx.layout.row))
  end
  ui.transparentWindow('##CorsaHUD.Main',origin,z,true,false,canvas)
  if ctx.failed.drive then hide()
  elseif not ctx.failed.native and not protect(ctx,'native',N.tick,native,ctx) then hide() end
end
if ui.onExclusiveHUD then
  ui.onExclusiveHUD(function(mode)
    if mode=='menu' and not stopped and ctx.garage and not ctx.setupDone then
      protect(ctx,'setupCard',SetupView.draw,ctx,sim,view)
    end
    -- No return value. Keep all AC menu controls and other apps visible.
  end)
end
function script.overlay(dt)
  if stopped or not ctx.visible or view.uiHidden or view.appsHidden or sim.isPaused or sim.isInMainMenu then hide();return end
  local start=os.preciseClock()
  spans.map,spans.radar,spans.mirror=0,0,0
  local ok,msg=pcall(draw)
  if not ok then handleError('canvas',msg);return end
  Cost.add(meters,sim.frame,start,true,sim,nil,spans)
end
function script.update(dt)
  if stopped then return end
  local start=os.preciseClock()
  if ctx.audioCheck then Notices.tick(ctx) end
  local ok,msg=pcall(H.update,ctx,sim)
  if not ok then handleError('snapshot',msg);return end
  if not ctx.visible or view.uiHidden or view.appsHidden then hide() end
  Cost.add(meters,sim.frame,start,false,nil,ctx.gridSeconds,nil,ctx.radarSeconds,ctx.damageSeconds,ctx.engineerSeconds,ctx.recordSeconds,
    ctx.order and ctx.order.active and ctx.order.stage or nil,ctx.guideSeconds,ctx.trainerSeconds)
end
function script.windowMain(dt)
  if stopped then
    ui.textWrapped('CorsaHUD выключен после ошибки. Проверьте журнал CSP.')
    if ui.button('Перезапустить CorsaHUD') then
      ctx=H.new();native=N.new();stopped=false
    end
    return
  end
  Options.draw(ctx,native,meters)
end
ac.onSessionStart(function(_,restarted) ctx.restarting=restarted==true;ctx.dirty=true;meters=Cost.new();hide() end)
ac.onCarJumped(-1,function(i) H.jump(ctx,i) end)
ac.onTyresSetChange(-1,function(i) H.tyres(ctx,i) end)
ac.onResolutionChange(function() ctx.layout=nil end)
ac.onRelease(function()
  hide()
  H.finish(ctx)
end)
U.report('loaded',U.version()..' CSP '..tostring(ac.getPatchVersion())..' / '..tostring(ac.getPatchVersionCode()))

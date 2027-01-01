-- Exercise the real module entry points. This verifies geometry and state, not font rasterisation.
local F=require('fixture')
local L=require('ch_layout')
local activeCtx
local H=require("ch_state")
local makeCtx=H.new
H.new=function(...) activeCtx=makeCtx(...);return activeCtx end
local font,clip,draws,windows=0,0,0,0
local mirror,damage,available=false,false,true
F.sim.systemTime={} -- like SDK int64 cdata, not a Lua number or valid date() argument
F.sim.sessionTimeLeft=1294000
local option, cursor, glyphs
local board={displayMode=3}
local numberCalls=0
local hooks={}
ui={}
script={}
function ui.transparentWindow(id,p,z,inputs,flag,fn)
  assert(p.x==0 and p.y==0 and z.x==F.ui.windowSize.x and z.y==F.ui.windowSize.y and inputs and not flag)
  windows=windows+1
  fn()
end
function ui.drawVirtualMirror(a,b) assert(a.y<b.y and a.x<b.x);return available end
function ac.accessOverlayLeaderboardParams()return board end
function ac.redirectDamageDisplayer(x)damage=x end
function ac.redirectVirtualMirror(x)mirror=x end
for _,id in ipairs({'AC_ESSENTIALS','TYRES_APP','LAP_TIME','PEDALS','KSMAP','Other'}) do
  local w={name=id,visible=true,layer=0}
  function w:valid()return true end
  function w:redirectLayer() return self.layer end
  function w:setRedirectLayer(n) self.layer=n end
  hooks[id]=w;F.windows[#F.windows+1]=w
end
function ac.getAppWindows()return F.windows end
function ac.accessAppWindow(id) return hooks[id] end
function ui.pushDWriteFont(name)assert(type(name)=='string');font=font+1 end
function ui.popDWriteFont()font=font-1 end
if not TEST_FALLBACK then
  function ui.pushACFont(name)assert(name=='CHDigits' and not glyphs);glyphs=true end
  function ui.popACFont()glyphs=false end
  function ui.setCursor(pt)cursor=pt end
  function ui.acText(s,pitch,space,col,line,mono)
    assert(glyphs and cursor and pitch.x>0 and pitch.y>0 and mono and col.m and space==0)
    assert(type(s)=='string' and #s>0 and not s:find('[^%dN@R:.%%+%-%/]'),'missing glyph in '..tostring(s))
    assert(cursor.x>=-1 and cursor.y>=-1 and cursor.x+pitch.x*#s<=F.ui.windowSize.x+1 and cursor.y+pitch.y<=F.ui.windowSize.y+1,'number outside display '..s)
    numberCalls=numberCalls+1;draws=draws+1
  end
end
function ui.pushClipRect()clip=clip+1 end
function ui.popClipRect()clip=clip-1 end
function ui.dwriteDrawTextClipped(str,size,a,b,align,v,wrap,col)
  assert(type(str)=='string' and size>0 and b.x>a.x and b.y>a.y and col.m)
  if clip==0 then
    local z=F.ui.windowSize
    assert(a.x>=-0.5 and a.y>=-0.5 and b.x<=z.x+0.5 and b.y<=z.y+0.5,'text outside display '..str)
  end
  draws=draws+1
end
local function paint(...)
  draws=draws+1
  for j=1,select('#',...) do
    local pt=select(j,...)
    if type(pt)=='table' and pt.x then
      assert(math.abs(pt.x)<1e7 and math.abs(pt.y)<1e7,'invalid vector')
    end
  end
end
for _,k in ipairs({'drawCircleFilled','drawTriangleFilled','drawQuadFilled','pathLineTo','pathArcTo','pathClear','drawImage','drawRectFilled','drawRect','drawCircle','drawLine','pathStroke'}) do ui[k]=paint end
local shading=false
if not TEST_FALLBACK then
  ui.drawImageQuad=paint;ui.pathFillConvex=paint
  function ui.beginTextureShade(name)
    assert(not shading and name=='radar-fade.png');shading=true
  end
  function ui.endTextureShade(a,b)
    assert(shading and a.x<b.x and a.y<b.y);shading=false
  end
end
for _,k in ipairs({'separator','sameLine','text','textWrapped','endTabItem','endTabBar','setNextItemWidth'}) do ui[k]=function()end end
function ui.beginTabItem()return true end
ui.beginTabBar=ui.beginTabItem
ui.isImageReady=ui.beginTabItem
function ui.checkbox(key)return key==option end
ui.radioButton=ui.checkbox
ui.button=ui.checkbox
function ui.slider(key,v)return v,false end
function ui.combo() end
function ui.selectable() return false end
function ui.inputText(_,s) return s,false,false end
local function tick(dt)
  F.advance(dt)
  script.update(F.sim.dt)
  script.overlay(F.sim.dt)
  assert(font==0 and clip==0 and not glyphs and not shading)
  for _,s in ipairs(F.logs) do assert(not s:find('FAULT',1,true) and not s:find('fallback',1,true),s) end
  assert(hooks.Other.layer==0)
end
local cases=0
local function boxes(keys,l)
  for i,k in ipairs(keys) do
    local a=l[k]
    local ax,ay=a.x+a.w*a.k,a.y+a.h*a.k
    assert(a.x>=0 and a.y>=0 and ax<=l.width and ay<=l.height,k)
    for j=i+1,#keys do
      local b=l[keys[j]]
      assert(ax<=b.x or ay<=b.y or b.x+b.w*b.k<=a.x or b.y+b.h*b.k<=a.y,k..' overlaps '..keys[j])
    end
  end
  cases=cases+1
end
local function noRoad()
  local radar=require('ch_radar')
  local near={}
  for i,d in ipairs({{-18,0},{18,0},{0,-18},{0,18}}) do
    near[i]={id=i,clearance=15,ds=18*18,dx=d[1],dz=d[2],lookX=1,lookZ=0}
  end
  local v={lookX=0,lookZ=1,position=vec3(0,0,0)}
  local o={layout=L.solve(1600,1000,100,8,100,100),vehicle=v,t=0,track={},grid={cars={},nearN=4,near=near}}
  local a=radar.fit(o)
  assert(not a.station and a.cars[1].x>0 and a.cars[2].x<0 and a.cars[3].y>0 and a.cars[4].y<0)
  for i=1,4 do
    local b=a.cars[i]
    local x,y=a.px+b.x*a.k,a.py+b.y*a.k
    assert(x>=14 and x<=a.w-14 and y>=14 and y<=a.h-14)
    assert(a.k==4.5 and math.abs((x-a.px)^2+(y-a.py)^2-(18*a.k)^2)<1e-6)
    assert(b.fx<-.99 and math.abs(b.fy)<.001)
  end
  for i=1,4 do
    local b=near[i]
    local x,z=b.dx,b.dz
    b.dx=x*.5;b.dz=z*.5;b.ds=9*9;b.clearance=6
    assert(radar.fit(o).nearest.source==b)
    b.dx=x;b.dz=z;b.ds=18*18;b.clearance=15
  end
end
function testDraw(quick)
  F.car.acceleration=vec3(-1.532,0,-1.1)
  noRoad()
  for j=1,19 do
    local c=F.add(j)
    c.name=j%2==0 and 'Длинная Фамилия Пилота' or 'W. Verstappen'
    c.position=vec3(3*(j%3-1),0,math.ceil(j/3)*5)
  end
  dofile('src/CorsaHUD/CorsaHUD.lua')
  for _,res in ipairs(quick and {{1800,1169}} or {{320,180},{640,480},{1280,800},{1920,1200},{1920,1080},{2560,1440},{3440,1440},{3840,2160},{5760,1080},{1440,1920}}) do
    F.ui.windowSize=vec2(res[1],res[2]);F.callbacks.onResolutionChange()
    for index,id in ipairs({'f1_2020_mercedes','mercedes_sls_gt3','legion_kart','bmw_m3_e30_drift'}) do
      F.sim.cameraMode=2;F.sim.driveableCameraMode=({2,2,4,0})[index]
      for _,race in ipairs({1,3}) do
        F.car.model=id;F.sim.raceSessionType=race;F.callbacks.onSessionStart()
        for _,size in ipairs(quick and {100} or {75,100,120}) do
          for _,d in ipairs(quick and {{8,100,100}} or {{5,90,115},{8,100,100},{10,110,85}}) do
            local key=({'F1','GT','Kart','Chase'})[index]
            local l=L.solve(res[1],res[2],size,d[1],d[2],d[3],key)
            assert(l.drive.y==l.health.y and l.map.y==l.drive.y and l.near.y==l.drive.y)
            assert(l.mirror.w==516 and l.mirror.h==125 and l.radar.k==l.k)
            assert(l.health.textK==l.clock.textK and l.health.k==l.clock.k)
            assert(l.capacity>=1 and l.notices.y+l.capacity*l.notices.k*l.notices.h<=l.bottom+.01)
            assert(l.capacity>=3)
            local cfg=activeCtx.settings
            cfg.size=size;cfg.edge=d[1];cfg.density=d[2];cfg.typeSize=d[3]
            cfg.zoneNumbers=d[1]==5;cfg.sevenRows=d[1]==10;cfg.alpha=d[1]==5 and 0 or 78
            for _,state in ipairs({0,1}) do
              available=state==1;F.sim.raceFlagType=state*2
              local a={'drive','health','clock','fuel','near',race==3 and 'standings' or 'practice','map','radar',available and 'signals' or 'noMirror'}
              if available then a[#a+1]='mirror' end
              if race==1 then a[#a+1]='gMeter' end
              boxes(a,l)
              F.car.collisionDepth=state*0.002
              F.car.collisionPosition.x=-0.95
              F.car.lapTimeMs=F.car.lapTimeMs+600
              tick(600)
              assert(mirror==available and damage)
              assert(board.displayMode==(race==3 and 0 or 3))
            end
          end
        end
        script.windowMain(0.01)
        for j=1,5 do assert(F.windows[j].layer==3,F.windows[j].name) end
        F.ui.appsHidden=true;tick();assert(not mirror and not damage and board.displayMode==3)
        for j=1,5 do assert(F.windows[j].layer==0) end
        F.ui.appsHidden=false
      end
    end
  end
  tick(600)
  option='GT3##profile3';script.windowMain(0.01);option=nil;tick(350)
  local saved=F.files['doc/CorsaHUD/settings.tsv']
  assert(saved and saved:find('bmw_m3_e30_drift\tGT3'))
  option='CorsaHUD включён';script.windowMain(0.01);option=nil;local n=windows;tick(400)
  assert(windows==n and not damage and not mirror)
  option='CorsaHUD включён';script.windowMain(0.01);option=nil;tick(400)
  assert(windows==n+1)
  F.callbacks.onRelease()
  assert(not mirror and not damage and hooks.PEDALS.layer==0)
  if not TEST_FALLBACK then assert(numberCalls>(quick and 0 or 1000)) end
  return cases,draws
end
return F

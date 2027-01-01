-- Screen reference is the game viewport, in CSP UI units. One top edge per camera.
local L={}
local min,max,floor=math.min,math.max,math.floor
local function round(v) return floor(v+.5) end
local anchors={F1={740,368.5},GT={914,714},Kart={825,518},Chase={1008,704},Cockpit={825,518}}
function L.camera(s,p)
  local drive=s.cameraMode==2 and s.driveableCameraMode
  if drive==0 or drive==1 then return 'Chase' end
  if p.id:find('kart',1,true) then return 'Kart' end
  if p.profile=='F1' then return 'F1' end
  if drive==2 or drive==3 then return 'GT' end
  if s.cameraMode==nil or s.cameraMode>=3 then
    if p.profile=='Drift' then return 'Chase' end
    if p.profile=='GT3' then return 'GT' end
  end
  return 'Cockpit'
end
function L.solve(w,h,size,edge,density,typeSize,key,cfg)
  key=key or 'F1'
  local cam=anchors[key] or anchors.GT
  cfg=cfg or {}
  edge=min(10,max(5,edge or 8))
  local d=100/(density or 100)
  local g=(typeSize or 100)*.01
  local xPad,yPad=round(w*edge*.001),round(h*edge*.001)
  local availX,availY=w-2*xPad,h-2*yPad
  local k=min(min(w/1600,h/1000)*(size or 100)*.01,
    (availX-2)/(2*778*d),(availY-2)/(480+270*d))
  local small,b=k*.82,k*d
  local mid,base=w*.5,h-yPad
  local function box(x,y,width,height,scale,baseType)
    return {x=x,y=y,w=width,h=height,k=scale,textK=g*k/scale*(baseType or 1)}
  end
  local m={width=w,height=h,k=k,edge=edge,size=size,density=density or 100,typeSize=typeSize or 100,
    bottom=base,top=yPad,left=xPad,camera=key,tyreSize=cfg.tyreSize or 100}
  local chase=key=='Chase'
  local cardH=chase and 160 or 178
  local noteStep=chase and 36 or 43
  local driveK=b*465/512
  local offset=cfg.dialOffset or 0
  -- Independent F1 offsets in game pixels at 1800 x 1125, outside HUD scaling.
  -- Preserve the user's existing global offsets, chase/GT/kart and mirror.
  m.f1RowDrop=cfg.f1RowDrop or 130
  m.f1RadarDrop=cfg.f1RadarDrop or 75
  local f1unit=key=='F1' and h/1125 or 0
  local wantY=h*cam[1]/1169+offset*k-70*driveK+m.f1RowDrop*f1unit
  -- Keep the entire mirror and signal stack below the MacBook notch.
  local top=max(yPad,min(44,60*k))
  local corner=min(xPad,round(h*.035))
  -- Keep the common top edge. Shrink the notice pitch before moving instruments.
  local row=round(min(base-(cardH+3*28)*b-.5,max(top+207*k,wantY)))
  noteStep=min(noteStep,floor((base-row-cardH*b)/(3*b)+.00001))
  m.row=row;m.dialOffset=offset
  m.drive=box(mid-256*driveK,row,512,140,driveK,465/512)
  m.fuel=box(m.drive.x,row+135*b,465,40,b)
  m.pitStatus=box(m.drive.x,row+180*b,465,29,b)
  m.health=box(mid+258*b,row,438,cardH,b)
  m.health.textK=m.health.textK*m.tyreSize*.01
  m.map=box(mid-776*b,row,324,202,b*.83,.83)
  m.near=box(mid-505*b,row,324,202,b*.83,.83)
  m.notices=box(m.health.x,row+cardH*b,438,noteStep,b)
  m.capacity=max(0,floor((base-m.notices.y)/b/noteStep+.00001))
  m.capacity=min(m.capacity,5)
  local practiceH=(cfg.graph==false and 110 or 186)+(cfg.trainingStatus==false and 0 or 26)
  m.practice=box(corner,corner,312,practiceH,small*d,.82)
  local gY=corner+(cfg.board==false and 0 or (practiceH+8)*small*d)
  local gK=min(small*d,max(0,(row-gY-9*k)/168))
  m.board=cfg.board
  if gK>0 then m.gMeter=box(corner,gY,312,168,gK,gK/k/d) end
  local stack=254+(cfg.raceTiming==false and 0 or cfg.graph==false and 117 or 193)
  local raceK=min(small*d,(row-corner-8*k)/stack)
  m.standings=box(corner,corner,312,stack,raceK,raceK/k/d)
  m.raceTiming=cfg.raceTiming;m.graph=cfg.graph;m.trainingStatus=cfg.trainingStatus
  local sideK=min(b,(row-corner-49*b)/392)
  m.advisor=box(m.health.x,row-392*sideK-9*b,438,392,sideK,sideK/k/d)
  m.mirror=box(mid-258*k,top,516,125,k)
  m.signals=box(mid-307*small,top+130*k,614,66,small,.82)
  m.noMirror=box(mid-307*small,top,614,66,small,.82)
  m.radarOffset=key=='F1' and (cfg.radarOffset or 90) or (cfg.otherRadarOffset or 0)
  local aim=min(row-103*k,max(top+(130+66*.82+98)*k,h*cam[2]/1169+m.radarOffset*k+m.f1RadarDrop*f1unit))
  m.radar=box(mid-158*k,aim-98*k,316,196,k)
  m.clock=box(w-corner-108*b,corner,108,38,b)
  m.clock.textK=m.health.textK
  return m
end
return L

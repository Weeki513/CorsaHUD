-- Offline only. Sample against physics time, independently of the radar, labels
-- and render rate. Frame <IHBB>, then 20 bytes per car, little endian.
local U=require('ch_utils')
local F={}
local floor,char,atan2=math.floor,string.char,math.atan2
local radius2=18*18
local function fail(q,err)
  if not q.error then U.report('field',tostring(err)) end
  q.error=tostring(err)
end
function F.enabled(cfg,ai)
  return not ai and cfg.history==true and cfg.field==true and io.move~=nil and io.deleteFile~=nil
end
function F.open(r,cfg)
  r.field=nil
  if not F.enabled(cfg,r.ai) then return end
  local q={part=0,pending=0,bytes=0,total=0,frames={},drivers={},near={},events={},samples=0,count=0}
  r.field=q
  local base=U.root()..'/field'
  local dir=base..'/'..r.key
  if not U.ensure(base) or io.dirExists(dir) or not U.ensure(dir)
      or not io.save(dir..'/owner.txt','#CorsaHUD field 1\t'..r.key,true) then
    fail(q,'FOLDER');return
  end
  q.dir=dir
end
local function save(q,key,final)
  if #q.frames==0 then return end
  if not final and q.pending>=3 then fail(q,'DISK BUSY');return end
  q.part=q.part+1
  local meta={table.concat({'#CHFIELD',1,key,q.part,#q.frames,q.bytes,q.expected},'\t')}
  for i=0,q.expected-1 do
    local d=q.drivers[i]
    if d then meta[#meta+1]=d.info end
  end
  for _,e in ipairs(q.events) do meta[#meta+1]=e end
  local body=table.concat(meta,'\n')..'\n#data\n'..table.concat(q.frames)
  local path=q.dir..string.format('/grid-%06d.bin',q.part)
  q.frames={};q.events={};q.bytes=0;q.since=nil
  q.total=q.total+#body
  if final then
    if not io.save(path,body,true) then fail(q,'TAIL WRITE') end
  else
    q.pending=q.pending+1
    io.saveAsync(path,body,function(err)
      q.pending=q.pending-1
      if err then fail(q,'WRITE') end
    end)
  end
end
function F.flush(r,final)
  local q=r.field
  if not q or q.error then return end
  local ok,err=pcall(save,q,r.key,final)
  if not ok then fail(q,err) end
  q.seg=nil
end
local function name(fn,i)
  if not fn then return '' end
  local ok,v=pcall(fn,i)
  return ok and U.short(v,96) or ''
end
local function measure(q,c,i,seg,t)
  local d=q.drivers[i]
  if not d then
    d={info=table.concat({'#car',i,name(ac.getDriverName,i),name(ac.getCarID,i),
      name(ac.getCarName,i),name(ac.getCarSkinID,i)},'\t')}
    q.drivers[i]=d;q.count=q.count+1
  end
  local lap=c.lapCount
  if d.seg~=seg or d.lap~=lap or d.tyre~=c.compoundIndex then
    local crossed=d.seg==seg and lap and d.lap and lap==d.lap+1
    q.events[#q.events+1]=table.concat({'#state',seg,t,i,lap or '',c.compoundIndex or '',
      crossed and c.previousLapTimeMs or '',crossed and c.physicsAvailable~=false
        and (c.isLastLapValid and (c.lastLapCutsCount or 0)==0 and 1 or 0) or ''},'\t')
    d.seg=seg;d.lap=lap;d.tyre=c.compoundIndex
  end
end
local function pedal(x)
  if x and x>=0 and x<=1 then return floor(x*254+.5) end
  return 255
end
local function pack(i,c,p)
  local x,y,z=floor(p.x*100+.5),floor(p.y*100+.5),floor(p.z*100+.5)
  if not (x>=-8388608 and y>=-8388608 and z>=-8388608 and x<8388608 and y<8388608 and z<8388608) then return end
  local h=c.look
  local angle=h and (h.x~=0 or h.z~=0) and floor(atan2(h.x,h.z)*10000+.5) or -32768
  if angle~=angle then angle=-32768 end
  local v=c.speedKmh
  local speed=v and v>=0 and v<6553.4 and floor(v*10+.5) or 65535
  local lap=c.lapCount
  if not lap or lap<0 or lap>=65535 then lap=65535 end
  local pos=c.racePosition
  if not pos or pos<1 or pos>255 then pos=0 end
  local gear=c.gear
  local flags=(gear and gear>=-1 and gear<=13 and gear+1 or 15)
    +(c.isInPitlane and 16 or 0)+(c.isInPit and 32 or 0)
  if c.physicsAvailable~=false and c.isLapValid~=nil then
    flags=flags+(c.isLapValid and 64 or 128)
  end
  return char(i,x%256,floor(x/256)%256,floor(x/65536)%256,y%256,floor(y/256)%256,floor(y/65536)%256,
    z%256,floor(z/256)%256,floor(z/65536)%256,angle%256,floor(angle/256)%256,speed%256,floor(speed/256),
    pedal(c.gas),pedal(c.brake),flags,lap%256,floor(lap/256),pos)
end
local function sample(q,r,c,s,now)
  local seg=r.segment
  if seg~=q.seg or now<q.origin then
    q.seg=seg;q.origin=now;q.tick=-1;q.full=-1;q.n=0
  end
  -- Skip missed ticks. One full frame per 50 ms, up to two additional
  -- frames with the player and nearby rivals. No duplicate interpolation.
  local tick=floor((now-q.origin)*.06+.0001)
  if tick<=q.tick then return end
  q.tick=tick
  local interval=floor(tick/3)
  local all=interval>q.full
  if not all and q.n==0 then return end
  if not c.position then return end
  local t=floor(now+.5)
  if t<0 then return end
  if t>=4294967296 or seg>=65536 then fail(q,'CLOCK');return end
  local p=c.position
  local me=pack(0,c,p)
  if not me then return end
  local cars=q.cars
  if not cars then cars={};q.cars=cars end
  cars[2]=me
  local n=1
  local slots=math.max(1,s.carsCount or 1)
  if slots>255 then fail(q,'GRID LIMIT');return end
  if all then
    q.full=interval;q.n=0
    q.expected=math.max(q.expected or 0,slots)
    measure(q,c,0,seg,t)
  end
  for j=1,all and slots-1 or q.n do
    local i=all and j or q.near[j]
    local other=ac.getCar(i)
    if other and other.isActive~=false and other.isConnected~=false and other.position then
      local a=other.position
      local rec=pack(i,other,a)
      if rec then
        n=n+1;cars[n+1]=rec
        if all then
          measure(q,other,i,seg,t)
          local x,y,z=a.x-p.x,a.y-p.y,a.z-p.z
          if x*x+y*y+z*z<=radius2 then q.n=q.n+1;q.near[q.n]=i end
        end
      end
    end
  end
  if not all and n==1 then return end
  cars[1]=char(t%256,floor(t/256)%256,floor(t/65536)%256,floor(t/16777216),
    seg%256,floor(seg/256),all and 0 or 1,n)
  local frame=table.concat(cars,'',1,n+1)
  q.frames[#q.frames+1]=frame
  q.since=q.since or now;q.bytes=q.bytes+#frame;q.samples=q.samples+n
  if now-q.since>=5000 or q.bytes>=196608 then save(q,r.key,false) end
end
function F.step(r,c,s,now)
  local q=r.field
  if not q or q.error or (s.carsCount or 1)<2 and not q.expected then return end
  local ok,err=pcall(sample,q,r,c,s,now)
  if not ok then fail(q,err) end
end
return F

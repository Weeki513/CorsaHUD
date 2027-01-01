-- Chunks can be validated independently. A failed disk never disables the HUD.
local U=require('ch_utils')
local X=require('ch_capture')
local Ring=require('ch_ring')
local Trail=require('ch_trail')
local Field=require('ch_field')
local R={}
local header='row\tsegment\tstampMs\tlap\tlapMs\tprogress\tspeed\tgear\trpm\tgas\tbrake\tsteer\tbias\tdrs\tcharge\tfuel\tcompound\tvalid\tpit\tpreviousMs\tpreviousValid\tsector\tslip\thandbrake\ttc\tabs\thit\tgain\tposX\tposZ\tgLat\tgLong'
local function stop(r,message)
  if not r.error then U.report('telemetry',message) end
  r.error=message;r.active=false
end
local function countBytes(path)
  local sum=0
  if io.dirExists(path) then
    io.scanDir(path,'ch-*',function(folder,attr)
      if attr.isDirectory and folder:match('^ch%-%d+%-%d+$') then
        io.scanDir(path..'/'..folder,'*',function(_,a)
          if not a.isDirectory then sum=sum+(tonumber(a.fileSize) or 0) end
        end)
      end
    end)
  end
  return sum
end
function R.new()
  local root=U.root()
  local r={dir=root and root..'/telemetry',used=0,rows=0,pending=0,lines={},part=0,
    active=false,block=0,segment=0,nextT=0,since=0}
  if not root then stop(r,'NO PATH');return r end
  require('ch_retention').start(root)
  local ok,size=pcall(countBytes,r.dir)
  if ok then r.used=size else stop(r,'DISK READ') end
  return r
end
local function create(r,ctx,ai)
  if not U.ensure(U.root()) or not U.ensure(r.dir) then return stop(r,'NO FOLDER') end
  local prefix='ch-'..tostring(os.time())..'-'
  if io.move and ctx.settings.maxMB>=8 then
    if not r.ring and not Ring.open(r,ctx.settings.maxMB) then return stop(r,'RECENT FOLDER') end
    local tag=r.ring.dir..'/last.txt'
    local previous=io.load(tag,'')
    local revision=(tonumber(previous:sub(1,#prefix)==prefix and previous:sub(#prefix+1) or '') or 0)+1
    while io.dirExists(r.dir..'/'..prefix..revision) or io.dirExists(U.root()..'/field/'..prefix..revision) do revision=revision+1 end
    if revision>9999 or not io.save(tag,prefix..revision,true) then return stop(r,'RECENT ID') end
    r.path=r.ring.dir;r.key=prefix..revision
  else
    for j=1,999 do
      local key=prefix..j
      local path=r.dir..'/'..key
      if not io.dirExists(path) and U.ensure(path) then
        r.path=path;r.key=key
        break
      end
    end
  end
  if not r.path then return stop(r,'CREATE') end
  local track=ctx.track
  r.recordPath=nil;r.priorPath=nil;r.fastPath=nil;r.paths=nil;r.pathVersion=0
  r.ai=ai;r.filename=nil;r.sourceSegment=nil;r.part=0;r.rows=0;r.segment=0
  r.meta=table.concat({'#CHUD','1',r.key,U.clean(ctx.profile.id),U.clean(track.id),
    U.clean(track.layout),ctx.profile.profile,track.length or 0,track.start or 0,ai and 'AI' or 'DRIVER',
    tostring(ctx.profile.type),U.clean(ac.getPatchVersion())},'\t')
  X.open(r,ctx)
  local ok,err=pcall(Field.open,r,ctx.settings)
  if not ok then r.field={error=tostring(err)};U.report('field',err) end
  U.report('telemetry',r.key..' '..(ai and 'AI diagnostic' or ctx.profile.mode)..' + CHENG2')
end
local function write(r,final)
  if r.error or #r.lines==0 or not r.path then return end
  if r.pending>=3 and not final then stop(r,'DISK BUSY');return end
  r.part=r.part+1
  local body=r.meta..'\t'..r.part..'\n'..header..'\n'..table.concat(r.lines,'\n')..'\n#end\t'..#r.lines..'\n'
  r.lines={}
  r.bytes=0
  local path,reason=Ring.path(r,'tsv',r.part,#body)
  if not path then stop(r,reason);return end
  if final then
    if not io.save(path,body,true) then stop(r,'TAIL WRITE') end
  else
    r.pending=r.pending+1
    io.saveAsync(path,body,function(err)
      r.pending=math.max(0,r.pending-1)
      if err then stop(r,'DISK WRITE') end
    end)
  end
end
function R.pause(r,final)
  if not r then return end
  if r.active or final then
    local ok=pcall(write,r,final)
    if not ok then stop(r,'WRITE') end
    X.flush(r,final,true)
    Field.flush(r,final)
    r.active=false;r.sourceSegment=nil
  end
end
function R.close(r)
  R.pause(r,true);Ring.close(r);r.path=nil;r.key=nil;r.field=nil;r.sourceSegment=nil
end
local function flag(v) return v and 1 or 0 end
-- Blanks represent missing channels. Each chunk has an explicit terminal count.
local function number(x,precision)
  if U.valid(x) then return string.format(precision,x) end
  return ''
end
local function row(r,v,l,c)
  local pos=v.position
  -- Write at 20 Hz. No duplicated rows if the host misses a time slot.
  r.rows=r.rows+1
  local cells=r.cells
  if not cells then cells={};r.cells=cells end
  cells[1]=r.rows;cells[2]=r.segment;cells[3]=number(v.stamp,'%.3f')
  cells[4]=l.n or '';cells[5]=l.ms or '';cells[6]=number(l.p,'%.7f')
  cells[7]=number(v.speed,'%.2f');cells[8]=v.gear or '';cells[9]=number(v.rpm,'%.0f')
  cells[10]=number(v.gas,'%.4f');cells[11]=number(v.brake,'%.4f');cells[12]=number(v.steer,'%.2f')
  cells[13]=number(v.bias,'%.2f');cells[14]=v.cap.drs and flag(v.drsOpen) or ''
  cells[15]=number(v.charge,'%.4f');cells[16]=number(v.fuel,'%.4f')
  cells[17]=v.compoundIndex or '';cells[18]=flag(c.isLapValid and not l.cut)
  cells[19]=flag(v.pitLane or v.pitBox)
  cells[20]=c.previousLapTimeMs or '';cells[21]=flag(c.isLastLapValid and not l.previousInvalid and (c.lastLapCutsCount or 0)==0)
  cells[22]=l.sector or '';cells[23]=number(v.slip,'%.2f');cells[24]=number(v.hand,'%.3f')
  cells[25]=v.cap.tc and flag(c.tractionControlInAction) or ''
  cells[26]=v.cap.abs and flag(c.absInAction) or ''
  cells[27]=number(v.contactDepth,'%.5f');cells[28]=number(v.gain,'%.4f')
  cells[29]=number(pos and pos.x,'%.3f');cells[30]=number(pos and pos.z,'%.3f')
  cells[31]=number(v.gLat,'%.3f');cells[32]=number(v.gLong,'%.3f')
  local line=table.concat(cells,'\t')
  if r.ring and (r.bytes or 0)+#line+#header+#r.meta+128>Ring.tsv then write(r,false) end
  r.lines[#r.lines+1]=line
  r.bytes=(r.bytes or 0)+#line+1
end
function R.step(r,ctx,c,s)
  if r.error then return end
  local v,l,settings=ctx.vehicle,ctx.laps,ctx.settings
  local ai=c.isAIControlled==true
  local allow=ctx.profile.preset.record and settings.telemetry
    and not s.isOnlineRace and not s.isReplayActive and not s.isReplayOnlyMode and not s.isPaused
    and s.isSessionStarted and s.isLive and not s.isSessionFinished and v.stamp
    and (ai and settings.debugAI or not ai and c.isUserControlled)
  if not allow then R.pause(r);return end
  r.limit=settings.maxMB*1048576
  if (not io.move or settings.maxMB<8) and r.used>=r.limit then stop(r,'LIMIT');return end
  if r.path and (ai~=r.ai or (r.field~=nil)~=Field.enabled(settings,ai)) then R.close(r) end
  if not r.path then create(r,ctx,ai) end
  if r.error then return end
  local now=v.stamp
  if r.sourceSegment~=l.segment then
    if r.active then write(r,false);X.flush(r,false,true) end
    if r.error then return end
    r.segment=r.segment+1;r.sourceSegment=l.segment;r.lastStamp=nil
    r.nextT=now;r.due=now+1000
  end
  r.active=true
  if now==r.lastStamp then return end
  Field.step(r,c,s,now)
  -- Record the guide independently of the 20 Hz telemetry writer.
  if r.ext and r.ext.live and settings.history and not ai and not r.noTrail then
    local ok=pcall(Trail.sample,r,l,c,ctx,s)
    if not ok then r.noTrail=true;U.report('guide','recording unavailable') end
  end
  if now>=r.nextT or v.hitEvent or v.gain>0.001 or l.crossed then
    row(r,v,l,c)
    X.sample(r,ctx,c,s)
    r.lastStamp=now
    if now>=r.nextT then r.nextT=r.nextT+(math.floor((now-r.nextT)/50)+1)*50 end
  end
  if now>=r.due or #r.lines>=120 or l.crossed then
    write(r,false);X.flush(r,false,l.crossed);r.due=now+3000
  end
end
return R

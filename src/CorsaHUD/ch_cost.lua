-- Aggregate update and IN_GAME execution by frame. Only publish whole windows.
local U=require('ch_utils')
local M={}
-- Keep the measured values of each extreme together. A minimum frame rate
-- and the slowest HUD call in a window are not necessarily the same frame.
local function remember(dst,a)
  dst.id=a.frame;dst.us=a.sum;dst.fps=a.fps;dst.cpu=a.cpu;dst.late=a.late
  dst.prev=a.prev;dst.prevRecord=a.prevRecord;dst.prevDraw=a.prevDraw
  dst.guide=a.guideTime;dst.trainer=a.trainerTime
  dst.draw=a.drawTime;dst.update=a.updateTime;dst.engineer=a.engineerTime
  dst.record=a.recordTime;dst.map=a.mapTime;dst.radar=a.radarTime
  dst.mirror=a.mirrorTime;dst.grid=a.gridTime;dst.phase=a.phase
end
local function describe(name,k)
  return string.format(' / %s=%s fps=%.2f occupancy=%.1f late=%.1f hudMs=%.3f update=%.3f grid=%.3f engineer=%.3f record=%.3f draw=%.3f map=%.3f radar=%.3f mirror=%.3f pit=%s guide=%.3f trainer=%.3f prevHudMs=%.3f prevRecord=%.3f prevDraw=%.3f',
    name,tostring(k.id),k.fps or -1,k.cpu or -1,k.late or -1,k.us*.001,k.update*.001,k.grid*.001,
    k.engineer*.001,k.record*.001,k.draw*.001,k.map*.001,k.radar*.001,k.mirror*.001,k.phase or '-',
    k.guide*.001,k.trainer*.001,(k.prev or -1000)*.001,(k.prevRecord or -1000)*.001,(k.prevDraw or -1000)*.001)
end
local function gaps(a)
  -- Separate the time between overlay calls from the smoothed FPS
  -- reported by AC. One line per affected window, no per-frame tracing.
  if a.gaps>0 then
    U.report('cadence',string.format('overlay gaps >=33ms=%d / longestMs=%.2f frame=%s prevHudMs=%.3f prevRecord=%.3f prevDraw=%.3f',
      a.gaps,a.gapMax,tostring(a.gapId),a.gapHud*.001,a.gapRecord*.001,a.gapDraw*.001))
  end
end
local function summarize(a)
  -- Raw CSP counters, local log only. A high CPU value is not a process attribution.
  gaps(a)
  local function fmt(x) return x and string.format('%.2f',x) or '-' end
  local ms=.001/a.frames
  a.engineerMean=a.engineerTotal*ms
  a.engineerPeak=a.engineerMax*.001
  a.recordMean=a.recordTotal*ms
  a.guideMean=a.guideTotal*ms;a.trainerMean=a.trainerTotal*ms
  local parts=string.format(' / mean ms update=%.3f grid=%.3f draw=%.3f',a.updateTotal*ms,a.gridTotal*ms,a.drawTotal*ms)
  parts=parts..string.format(' / within draw ms map=%.3f radar=%.3f mirror=%.3f',a.mapTotal*ms,a.radarTotal*ms,a.mirrorTotal*ms)
  parts=parts..string.format(' / detail ms fullMap=%.3f nearMap=%.3f radarCalc=%.3f',a.fullTotal*ms,a.nearTotal*ms,a.calcTotal*ms)
  parts=parts..string.format(' / damage meanMs=%.5f peakMs=%.4f',a.damageTotal*ms,a.damageMax*.001)
  parts=parts..string.format(' / engineer meanMs=%.5f peakMs=%.4f record meanMs=%.5f',a.engineerTotal*ms,a.engineerMax*.001,a.recordTotal*ms)
  parts=parts..string.format(' / guide meanMs=%.5f peakMs=%.4f trainer meanMs=%.5f peakMs=%.4f',
    a.guideTotal*ms,a.guideMax*.001,a.trainerTotal*ms,a.trainerMax*.001)
  if a.peak>=4000 or a.fpsMin and a.fpsMin<60 then
    parts=parts..describe('hudFrame',a.slowest)
    if a.fpsMin then parts=parts..describe('fpsFrame',a.dip) end
  end
  U.report('perf',string.format('%d cars / %d frames / fps_min=%s cpuOccupancy_max=%s physicsLate_max=%s / Lua ms p95=%.2f p99=%.2f max=%.2f',
    a.cars or 0,a.frames,fmt(a.fpsMin),fmt(a.cpuMax),fmt(a.lateMax),a.p95,a.p99,a.max)..parts)
end
function M.new()
  local a={bins={},gaps=0,gapMax=0,guideTotal=0,guideMax=0,trainerTotal=0,trainerMax=0,slowest={},dip={},frames=0,total=0,peak=0,sum=0,updateTotal=0,gridTotal=0,drawTotal=0,
    mapTotal=0,radarTotal=0,mirrorTotal=0,engineerTotal=0,engineerMax=0,recordTotal=0,damageTotal=0,damageMax=0,fullTotal=0,nearTotal=0,calcTotal=0}
  for k=1,1001 do a.bins[k]=0 end
  return a
end
local function finish(a)
  local us=a.sum
  a.last=us
  if not a.drawn or not a.updated then
    a.prev=nil;a.prevRecord=nil;a.prevDraw=nil;a.lastAt=nil;return
  end
  if a.lastAt and a.prev then
    local gap=(a.drawAt-a.lastAt)*1000
    if gap>=33 then
      a.gaps=a.gaps+1
      if gap>a.gapMax then
        a.gapMax=gap;a.gapId=a.frame;a.gapHud=a.prev;a.gapRecord=a.prevRecord;a.gapDraw=a.prevDraw
      end
    end
  end
  a.lastAt=a.drawAt
  local index=math.min(1001,math.max(1,math.ceil(us*0.1)))
  a.bins[index]=a.bins[index]+1
  a.frames=a.frames+1
  if a.fps and a.fps>0 and (not a.fpsMin or a.fps<a.fpsMin) then a.fpsMin=a.fps;remember(a.dip,a) end
  if a.cpu and (not a.cpuMax or a.cpu>a.cpuMax) then a.cpuMax=a.cpu end
  if a.late and (not a.lateMax or a.late>a.lateMax) then a.lateMax=a.late end
  if not a.lastBin or index>a.lastBin then a.lastBin=index end
  a.total=a.total+us
  a.updateTotal=a.updateTotal+a.updateTime
  a.gridTotal=a.gridTotal+a.gridTime
  a.drawTotal=a.drawTotal+a.drawTime
  a.fullTotal=a.fullTotal+a.fullTime;a.nearTotal=a.nearTotal+a.nearTime;a.calcTotal=a.calcTotal+a.calcTime
  a.mapTotal=a.mapTotal+a.mapTime
  a.radarTotal=a.radarTotal+a.radarTime
  a.mirrorTotal=a.mirrorTotal+a.mirrorTime
  a.guideTotal=a.guideTotal+a.guideTime;a.guideMax=math.max(a.guideMax,a.guideTime)
  a.trainerTotal=a.trainerTotal+a.trainerTime;a.trainerMax=math.max(a.trainerMax,a.trainerTime)
  a.damageTotal=a.damageTotal+a.damageTime
  if a.damageTime>a.damageMax then a.damageMax=a.damageTime end
  a.engineerTotal=a.engineerTotal+a.engineerTime
  a.recordTotal=a.recordTotal+a.recordTime
  if a.engineerTime>a.engineerMax then a.engineerMax=a.engineerTime end
  if a.frames==1 or us>a.peak then a.peak=us;remember(a.slowest,a) end
  -- sim.fps can reflect an earlier render. Keep that sample separate
  -- from the HUD cost observed on this callback and from the window peak.
  a.prev=us;a.prevRecord=a.recordTime;a.prevDraw=a.drawTime
  if a.frames>=480 then
    local n,lo=0,nil
    for i=1,1001 do
      n=n+a.bins[i]
      if not lo and n>=a.frames*0.95 then lo=i*0.01 end
      if n>=a.frames*0.99 then a.p99=i*0.01;break end
    end
    a.p95=lo;a.mean=a.total/a.frames*0.001;a.max=a.peak*0.001
    pcall(summarize,a)
    a.updateTotal=0;a.gridTotal=0;a.drawTotal=0
    a.mapTotal=0;a.radarTotal=0;a.mirrorTotal=0
    a.fullTotal=0;a.nearTotal=0;a.calcTotal=0
    a.guideTotal=0;a.guideMax=0;a.trainerTotal=0;a.trainerMax=0
    a.damageTotal=0;a.damageMax=0;a.engineerTotal=0;a.engineerMax=0;a.recordTotal=0
    a.gaps=0;a.gapMax=0
    a.total=0;a.peak=0;a.frames=0;a.fpsMin=nil;a.cpuMax=nil;a.lateMax=nil
    for k=1,a.lastBin do a.bins[k]=0 end
    a.lastBin=0
  end
end
function M.add(a,id,started,draw,sim,gridSeconds,spans,radarSeconds,damageSeconds,engineerSeconds,recordSeconds,phase,guideSeconds,trainerSeconds)
  local us=(os.preciseClock()-started)*1e6
  if a.frame~=id then
    finish(a)
    a.frame=id;a.sum=0;a.phase=nil;a.fps=nil;a.cpu=nil;a.late=nil;a.drawn=false;a.updated=false
    a.guideTime=0;a.trainerTime=0
    a.drawTime=0;a.updateTime=0;a.gridTime=0;a.damageTime=0;a.engineerTime=0;a.recordTime=0
    a.mapTime=0;a.radarTime=0;a.mirrorTime=0
    a.fullTime=0;a.nearTime=0;a.calcTime=0
  end
  if draw then
    if not a.drawn then a.drawAt=started end
    a.drawn=true;a.drawTime=a.drawTime+us
    if spans then
      a.fullTime=a.fullTime+(spans.full or 0)*1e6;a.nearTime=a.nearTime+(spans.near or 0)*1e6
      a.mapTime=a.mapTime+spans.map*1e6
      a.radarTime=a.radarTime+spans.radar*1e6
      a.mirrorTime=a.mirrorTime+spans.mirror*1e6
    end
    if sim then
      a.fps=tonumber(sim.fps);a.cpu=tonumber(sim.cpuOccupancy)
      a.late=tonumber(sim.physicsLate);a.cars=tonumber(sim.carsCount)
    end
  else
    a.phase=phase or a.phase
    a.guideTime=a.guideTime+(guideSeconds or 0)*1e6
    a.trainerTime=a.trainerTime+(trainerSeconds or 0)*1e6
    a.damageTime=a.damageTime+(damageSeconds or 0)*1e6
    a.engineerTime=a.engineerTime+(engineerSeconds or 0)*1e6
    a.recordTime=a.recordTime+(recordSeconds or 0)*1e6
    a.updated=true;a.updateTime=a.updateTime+us
    a.gridTime=a.gridTime+(gridSeconds or 0)*1e6
    a.calcTime=a.calcTime+(radarSeconds or 0)*1e6
  end
  a.sum=a.sum+us
end
return M

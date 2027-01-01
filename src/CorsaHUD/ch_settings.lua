-- Own profile only. Never write into cfg or share persistent keys with other apps.
local U=require('ch_utils')
local S={}
local Profile=require('ch_ghost_profile')
local defaults={
  ghostFallback=true, ghostAutoCar=true, gMeter=true, trainingStatus=true, cornerReminder=true,
  ghost=false, ghostLimit=5, ghostMode=2, ghostAlpha=14, ghostReset=5, trainerMode=3,
  enabled=true, clean=true, mirror=true, mirrorHz=60, map=3, mapFixed=false, radar=true, graph=true,
  fuel=true, board=true, raceTiming=true, engineer=true, autoSetup=true, startFuel=true, practiceFuel=true, qualifyingFuel=true, adaptiveFuel=true, setupTrials=true, tryCompound=true, history=true, coach=true, pitKeys=true, invertStick=false, health=true, telemetry=true, field=true, debugAI=false,
  size=100, edge=8, typeSize=100, density=100, alpha=60, clock=true, audio=true, tyreSize=100, radarAlpha=85, markerAlpha=100,
  f1RowDrop=130, f1RadarDrop=75, engineerAlpha=70, damageLog=true, soundLevel=90,
  radarOffset=90, otherRadarOffset=0, dialOffset=0, zoneNumbers=false, sevenRows=false, mapRange=42, range=16, reserve=0.5, maxMB=24, showDelta=true, warn=true
}
local limits={ghostMode={1,3},ghostAlpha={4,45},ghostReset={3,20},ghostLimit={0,15},soundLevel={5,100},f1RowDrop={-60,210},f1RadarDrop={-60,180},engineerAlpha={20,100},mirrorHz={30,120},tyreSize={85,115},radarAlpha={0,100},markerAlpha={0,100},radarOffset={-70,120},otherRadarOffset={-70,120},dialOffset={-80,90},map={1,3},mapRange={28,90},size={75,120},edge={5,10},typeSize={85,115},density={90,110},alpha={0,100},range={10,32},reserve={0,3},maxMB={8,32}}
local validProfiles={F1=true,GT3=true,Touring=true,Drift=true}
local function parse(str)
  local v={cars={},ghostChoices={},dirty=false}
  for k,d in pairs(defaults) do v[k]=d end
  v.damageOverrides={}
  local oldTrainer,explicitMode
  -- Version 1 margins were absolute design pixels. Keep the new screen-relative default.
  for line in (str or ''):gmatch('[^\r\n]+') do
    local key,s=line:match('^(%w+)\t([^\t]+)$')
    if key=='trainer' and (s=='0' or s=='1') then
      oldTrainer=s=='0' and 1 or 3
    elseif key=='trainerMode' then
      if s:match('^[1-4]$') then v.trainerMode=tonumber(s);explicitMode=true end
    elseif defaults[key]~=nil then
      if type(defaults[key])=='boolean' then
        if s=='0' or s=='1' then v[key]=(s=='1') end
      elseif limits[key] then
        local n=U.num(tonumber(s),limits[key][1],limits[key][2])
        if n then v[key]=key=='reserve' and n or math.floor(n+0.5) end
      end
    elseif line:sub(1,6)=='ghost'..'\t' then
      local car,track,layout,source,id=line:match('^ghost\t([^\t]+)\t([^\t]+)\t([^\t]*)\t([1-6])\t([^\t]*)$')
      if car and #car<=240 and #track<=240 and #layout<=240 and (id=='' or Profile.car(id)) then
        v.ghostChoices[Profile.key(car,track,layout)]={source=tonumber(source),id=id~='' and id or nil}
      end
    elseif line:sub(1,5)=='body\t' then
      local id,lo,hi=line:match('^body\t([^\t]+)\t(%d+)\t(%d+)$')
      lo=U.num(tonumber(lo),1,149);hi=U.num(tonumber(hi),2,150)
      if id and #id<=240 and lo and hi and hi>lo then v.damageOverrides[id]={lo,hi} end
    elseif line:sub(1,4)=='car\t' then
      local id,profile,mode,shift=line:match('^car\t([^\t]+)\t(%w+)\t(%w+)\t([%d%.]+)$')
      if id and #id<=240 then
        v.cars[id]={profile=validProfiles[profile] and profile or nil,
          mode=(mode=='Practice' or mode=='Race') and mode or nil,
          shift=U.num(tonumber(shift),500,40000)}
      end
    end
  end
  if oldTrainer and not explicitMode then v.trainerMode=oldTrainer end
  -- At 100 ms the model is fully hidden. The first useful chase step is 200 ms.
  if v.ghostLimit==1 then v.ghostLimit=2 end
  return v
end
function S.decode(s) return parse(s) end
function S.load()
  local d=U.root()
  if not d then return parse('') end
  local ok,s=pcall(io.load,d..'/settings.tsv','')
  return parse(ok and s or '')
end
function S.encode(v)
  local list={'version\t3'}
  for k,d in pairs(defaults) do
    local s=v[k]
    if type(d)=='boolean' then s=s and '1' or '0' end
    list[#list+1]=k..'\t'..tostring(s)
  end
  for id,row in pairs(v.cars) do
    if row.profile or row.mode or row.shift then
      list[#list+1]=table.concat({'car',U.clean(id),row.profile or 'auto',row.mode or 'auto',row.shift or 0},'\t')
    end
  end
  for id,pair in pairs(v.damageOverrides or {}) do
    list[#list+1]=table.concat({'body',U.clean(id),pair[1],pair[2]},'\t')
  end
  for k,b in pairs(v.ghostChoices or {}) do
    if b.source~=1 or b.id then list[#list+1]='ghost\t'..k..'\t'..b.source..'\t'..(b.id or '') end
  end
  table.sort(list)
  return table.concat(list,'\n')..'\n'
end
local function write(v)
  local d=U.root()
  return U.ensure(d) and io.save(d..'/settings.tsv',S.encode(v),true)
end
function S.save(v)
  local ok,result=pcall(write,v)
  v.error=not (ok and result)
  v.dirty=false
  if v.error then U.report('settings',ok and 'write failed' or result) end
  return not v.error
end
function S.row(v,id)
  if not v.cars[id] then v.cars[id]={} end
  return v.cars[id]
end
function S.reset(v,id)
  for k,d in pairs(defaults) do v[k]=d end
  v.cars[id]=nil;v.damageOverrides[id]=nil
  for k in pairs(v.ghostChoices or {}) do
    if k:match('^([^\t]+)')==id then v.ghostChoices[k]=nil end
  end
  v.dirty=true
end
return S

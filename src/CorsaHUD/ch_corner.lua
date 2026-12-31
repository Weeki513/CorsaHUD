-- Local, deterministic comparison of equivalent parts of a lap. Distances
-- are in metres on the same spline, times in ms. No PR or setup writes.
local M={}
local min,max,abs,floor=math.min,math.max,math.abs,math.floor
local fmt=string.format
local function round(v) return floor(v+.5) end
local function decimal(v) return fmt('%.1f',abs(v)*.001):gsub('%.',',') end
local function delta(v) return (v<0 and '−' or '+')..decimal(v)..' с' end
M.delta=delta
-- Compact rows. Brake and throttle positions are absolute distances, not
-- inferred from acceleration. -1 means unavailable. Keep the schema fixed.
local TIME,APP,BEGIN,END,PEAK,ENTRY,MIN,GAS,OUT,REPEAT,TC,STEER,LINE,APEX,EXIT,MS,BRAKE,SLIP,PSI,FUEL,PRE,INSIDE,INMS=
      1,   2,  3,    4,  5,   6,    7,  8,  9,  10,    11,12,   13,  14,  15,  16,17,   18,  19, 20,  21, 22,    23
local function matches(a,b)
  local function near(k,tol)
    return a[k]==b[k] or type(a[k])=='number' and type(b[k])=='number' and abs(a[k]-b[k])<=tol
  end
  return a.code==b.code and a.tyre==b.tyre and near('road',4) and near('air',5)
    and near('wet',.075) and ((a.wet or 0)>.1)==((b.wet or 0)>.1)
    and near('grip',.02) and near('ballast',2) and near('restrictor',1)
    and near('wear',.01) and near('rate',.01) and near('wind',8)
end
M.matches=matches
function M.group(data,env)
  local groups=data.groups
  for i=#groups,1,-1 do
    local g=groups[i]
    if matches(g.env,env) then
      if i~=#groups then table.remove(groups,i);groups[#groups+1]=g end
      return g
    end
  end
  local g={env=env,turns={},sectors={},laps=0}
  if #groups>=6 then table.remove(groups,1) end
  groups[#groups+1]=g
  return g
end
local function faster(a,b) return a[TIME]<b[TIME] end
local function median(a,k,top)
  local values={}
  for i=1,top or #a do
    local v=a[i][k]
    if type(v)=='number' and v>=0 then values[#values+1]=v end
  end
  if #values==0 then return end
  table.sort(values)
  return .5*(values[floor((#values+1)/2)]+values[floor(#values/2)+1])
end
local function peers(history,row)
  local similar,same={},{}
  for _,old in ipairs(history or {}) do
    if abs(old[APP]-row[APP])<=max(10,.065*row[APP])
      and (old[FUEL]<0 or row[FUEL]<0 or abs(row[FUEL]-old[FUEL])<=30) then
      similar[#similar+1]=old
      if row[PSI]~='' and row[PSI]==old[PSI] then same[#same+1]=old end
    end
  end
  local choices=#same>=3 and same or similar
  table.sort(choices,faster)
  return choices
end
-- Keep the best and the recent attempts separately. The stable target
-- is the tightest three-attempt run, with an explicit dispersion limit.
local function remember(g,key,row)
  local t=g.turns[key]
  if not t then t={rows={},count=0};g.turns[key]=t end
  local a=t.rows
  t.count=t.count+1
  if not t.best or row[TIME]<t.best[TIME] then t.best=row end
  a[#a+1]=row
  if #a>=3 then
    local x,y,z=a[#a-2][TIME],a[#a-1][TIME],row[TIME]
    local mean=round((x+y+z)/3)
    local spread=max(x,y,z)-min(x,y,z)
    if spread<=max(120,mean*.035) and (not t.spread or spread<t.spread or spread==t.spread and mean<t.stable) then
      t.stable=mean;t.spread=spread
    end
  end
  if #a>16 then table.remove(a,1) end
end
local function save(g,packet)
  for k,r in pairs(packet.turns) do remember(g,k,r) end
  for k,ms in pairs(packet.sectors) do
    local prev=g.sectors[k]
    if not prev or prev>ms then g.sectors[k]=ms end
  end
  g.laps=(g.laps or 0)+1
end
M.save=save
local function note(z,row,hist,dirty)
  local a=peers(hist and hist.rows,row)
  local n=#a
  local old=hist and hist.best
  if old and (not a[1] or old[TIME]<a[1][TIME]) and #peers({old},row)==1 and
      (old[PSI]==row[PSI] or n<3 or a[1][PSI]~=row[PSI]) then
    table.insert(a,1,old);n=n+1
  end
  local result={key=z.key,name=z.name,zone=z,n=n,row=row,dirty=dirty,stable=hist and hist.stable}
  if n==0 then return result end
  local first=a[1]
  local loss=row[TIME]-first[TIME]
  local top=min(n,max(2,math.ceil(n/3)))
  local target=median(a,TIME,top)
  result.loss=loss;result.best=first[TIME];result.usual=median(a,TIME)
  result.confident=n>=3
  local function say(kind,short,detail)
    result.id=kind;result.short=short;result.detail=detail
    result.title=z.name..'  ·  '..delta(loss)
    result.weight=(loss>0 and row[TIME]-target or -loss)*((kind=='fact' or n<3) and .65 or 1)
    return result
  end
  if loss< -75 and not dirty and (not old or row[TIME]<old[TIME]) then
    local exit=row[OUT]>=first[OUT]+3 and row[MS]<first[MS]-40
    return say('gain',exit and fmt('На выходе быстрее на %d км/ч',row[OUT]-first[OUT]) or 'Твоё лучшее прохождение',
      fmt('Быстрее на %s с. Выход %d км/ч, раньше %d.',decimal(loss),row[OUT],first[OUT]))
  end
  if loss<125 or row[TIME]-target<75 then return result end
  local hi,lo=0,math.huge
  for i=1,n do hi=max(hi,a[i][ENTRY]);lo=min(lo,a[i][ENTRY]) end
  local entry=row[ENTRY]-median(a,ENTRY,top)
  local start,release,gas=median(a,BEGIN,top),median(a,END,top),median(a,GAS,top)
  local fastSpeed=median(a,OUT,top)
  local step=max(5,min(14,row[APP]*.05))
  local earlier=release and row[END]>=0 and release-row[END]>step
  local hard=entry>max(6,row[ENTRY]*.045) and row[ENTRY]>=hi+3
  local double=row[REPEAT]>0 and first[REPEAT]==0
  -- A dirty attempt may support a measured observation but can never
  -- improve the reference. Only give a cue if independent signals agree.
  if n>=3 then
    if earlier and hard and row[END]<first[END]-step and (double or row[OUT]<fastSpeed-3) then
      return say('release','Отпусти тормоз чуть позже',
        fmt('Отпустил тормоз на %d м раньше своего лучшего прохождения. Вошёл на %d км/ч, раньше было %d–%d.%s',
          first[END]-row[END],row[ENTRY],lo,hi,double and ' Повторное торможение.' or ''))
    elseif hard and start and first[BEGIN]>=0 and row[BEGIN]>start+step and row[BEGIN]>first[BEGIN]+step then
      return say('lateBrake','Тормози чуть раньше',
        fmt('Начал тормозить на %d м позже, чем в быстрых попытках. Скорость на входе %d км/ч.',round(row[BEGIN]-start),row[ENTRY]))
    elseif row[INMS]>first[INMS]+100 and entry< -7 and start and row[BEGIN]>=0 and row[BEGIN]<start-step and not dirty then
      return say('earlyBrake','Тормози чуть позже',
        fmt('Начал тормозить на %d м раньше, чем в быстрых попытках. Вошёл на %d км/ч медленнее.',round(start-row[BEGIN]),round(-entry)))
    elseif row[MS]>first[MS]+65 and row[OUT]<fastSpeed-3 and not dirty then
      if row[TC]>median(a,TC,top)+180 or row[SLIP]>median(a,SLIP,top)+160 then
        return say('traction','На выходе добавляй газ плавнее',fmt('При разгоне колёса чаще буксовали или срабатывал TC. На выходе %d вместо %d км/ч.',row[OUT],round(fastSpeed)))
      elseif gas and row[GAS]>=0 and row[GAS]-gas>step and row[MIN]>=median(a,MIN,top)-5 and abs(entry)<8 then
        return say('gas','Начни разгон чуть раньше',
          fmt('Нажал газ на 80%% на %d м позже, чем в быстрых попытках. На выходе %d вместо %d км/ч.',round(row[GAS]-gas),row[OUT],round(fastSpeed)))
      end
    end
    -- Only describe a line that was repeated in the fastest three passes.
    -- A lateral offset alone is not evidence of a missed apex.
    if not dirty and row[LINE]~=-999 and abs(entry)<7 and row[OUT]<fastSpeed-3 then
      local l1,l2,l3=a[1][LINE],a[2][LINE],a[3][LINE]
      local mid=(l1+l2+l3)/3
      local drift=row[LINE]-mid
      if l1~=-999 and max(l1,l2,l3)-min(l1,l2,l3)<=8 and abs(drift)>=15
        and (abs(row[STEER]-median(a,STEER,3))>9 or row[MIN]<median(a,MIN,top)-6) then
        local side=drift>0 and 'левее' or 'правее'
        return say('line',drift>0 and 'На входе держись правее' or 'На входе держись левее',
          fmt('На входе на %.1f м %s трёх быстрых попыток. Выход %d вместо %d км/ч.',
            abs(drift)*.1,side,row[OUT],round(fastSpeed)))
      end
    end
    if not dirty and row[MIN]<median(a,MIN,top)-7 and row[INMS]>=first[INMS]+60 then
      return say('minimum',fmt('В повороте медленнее на %d км/ч',round(median(a,MIN,top)-row[MIN])),
        fmt('Минимум %d км/ч, в быстрых попытках %d.',row[MIN],round(median(a,MIN,top))))
    end
  end
  if double then return say('fact','Тормозил дважды','Нажал на тормоз ещё раз внутри поворота. В лучшей попытке тормозил один раз.') end
  if dirty then return result end
  if abs(entry)>5 then
    return say('fact',fmt('Вошёл на %d км/ч %s',round(abs(entry)),entry>0 and 'быстрее' or 'медленнее'),
      fmt('На входе %d км/ч. Быстрые попытки %d.',row[ENTRY],round(median(a,ENTRY,top))))
  end
  if row[OUT]<fastSpeed-3 then
    return say('fact',fmt('Вышел на %d км/ч медленнее',round(fastSpeed-row[OUT])),
      fmt('На выходе %d км/ч. Быстрые попытки %d.',row[OUT],round(fastSpeed)))
  end
  return result
end
M.compare=note
local function brakeEnd(z)
  if z.onset and z.onTime>=110 then
    if not z.brake or z.brakeHigh<.3 and z.peak>z.brakeHigh+.2 then
      z.brake=z.onset;z.release=z.lastOn;z.brakeHigh=z.peak;z.duration=z.onTime
    elseif z.onset>z.release+4 then z.again=1 end
  end
  z.onset=nil;z.peak=0;z.onTime=0
end
local function interp(r,x,d,k)
  local t=(d-r.p)/max(.0001,x.p-r.p)
  return r[k]+(x[k]-r[k])*min(1,max(0,t))
end
local function tick(z,r,x,q)
  local p,t,speed=x.p,x.ms,x.speed
  local dt=t-r.ms
  if x.block or dt>300 or p<r.p-.3 or p-r.p>dt*.18+3 or speed<12 then z.block=true end
  if x.dirty then z.dirty=true end
  if not z.begin and p>=q.gate then
    z.begin=interp(r,x,q.gate,'ms')
  end
  if x.brake>=.15 then
    if not z.onset then z.onset=p;z.onAt=t end
    z.lastOn=p;z.onTime=t-z.onAt;z.peak=max(z.peak,x.brake)
  elseif z.onset then brakeEnd(z) end
  if not z.entry and p>=q.entry then
    z.entry=interp(r,x,q.entry,'speed');z.entryAt=interp(r,x,q.entry,'ms')
    z.steer=abs(x.steer);z.line=x.line
  end
  if not z.exit and p>=q.exit then
    z.exit=interp(r,x,q.exit,'speed');z.exitAt=interp(r,x,q.exit,'ms')
  end
  if p>=q.first or z.brake or z.onset then
    if speed<z.low then
      z.low=speed;z.apex=p;z.gas=nil;z.open=nil;z.tc=0;z.spin=0
      z.inside=x.inside and x.inside(q,x) or nil
    end
    if x.gas>=.8 and not z.gas then
      if not z.open then z.open=p;z.openAt=t end
      if t-z.openAt>=150 then z.gas=z.open end
    elseif x.gas<.8 and not z.gas then z.open=nil end
    if x.gas>.35 then
      if x.tc then z.tc=z.tc+dt end
      if x.spin then z.spin=z.spin+dt end
    end
  end
end
local function decimetres(a) return a and round(10*a) or -999 end
local function close(r,x,z,q)
  if z.block or not z.begin or not z.entry or not z.exit or not z.apex then return end
  if z.onset then brakeEnd(z) end
  local t=interp(r,x,q.last,'ms')
  if t-z.begin<150 or t-z.begin>120000 then return end
  local row={round(t-z.begin),round(z.approach),round(z.brake or -1),round(z.release or -1),
    round((z.brakeHigh or 0)*100),round(z.entry),round(z.low),round(z.gas or -1),
    round(interp(r,x,q.last,'speed')),z.again or 0,round(z.tc),round(z.steer),decimetres(z.line),
    round(z.apex),round(z.exit),round(t-z.exitAt),round(z.duration or 0),round(z.spin),
    r.psi or '',round(r.fuel or -1),decimetres(z.approachLine),decimetres(z.inside),round(z.entryAt-z.begin)}
  local result=note(q,row,r.group.turns[q.key],z.dirty)
  -- A turn belongs to the sector in which its exit gate was passed.
  result.sector=r.sector
  if r.closedSector and q.last<=r.boundary then result.sector=r.closedSector end
  r.results[q.key]=result
  if result.n>0 then r.compared=(r.compared or 0)+1 end
  if not z.dirty then
    r.packet.turns[q.key]=row
    r.clean=(r.clean or 0)+1
  end
end
function M.new(zones,g,psi,fuel)
  return {zones=zones,group=g,index=1,results={},psi=psi,fuel=fuel,packet={turns={},sectors={}},
    sectorAt=0,sector=0,avoid=-1}
end
local function sector(r,ms)
  local value=round(ms-r.sectorAt)
  if not r.sectorBad and value>=500 and value<=1200000 then r.packet.sectors['S'..(r.sector+1)]=value end
end
function M.step(r,x)
  r.closedSector=nil
  if not r.p then
    r.sector=x.sector or 0
    if r.sector~=0 or x.ms>300 then r.sectorBad=true end
  elseif x.ms<r.ms or x.ms-r.ms>350 or x.p<r.p-2 or x.p-r.p>(x.ms-r.ms)*.21+6 then
    r.avoid=x.p+150;r.turn=nil;r.sectorBad=true
  end
  if x.sector and x.sector~=r.sector and r.p then
    if x.sector==r.sector+1 then
      local split=x.split
      local ms=split and split>=r.p and split<=x.p and interp(r,x,split,'ms') or x.ms
      if x.ms>=r.ms and x.ms-r.ms<=350 and x.p>=r.p and x.p-r.p<=(x.ms-r.ms)*.21+6 then
        r.closedSector=r.sector;r.boundary=split or x.p
      end
      sector(r,ms);r.sectorAt=ms;r.sectorBad=r.avoid>=x.p
    else r.sectorAt=x.ms;r.sectorBad=true end
    r.sector=x.sector
  end
  if x.block or x.dirty then r.sectorBad=true end
  if r.p and x.ms>r.ms then
    local q=r.zones[r.index]
    while q and q.last<=r.p do r.index=r.index+1;r.turn=nil;q=r.zones[r.index] end
    while q and x.p>=q.start do
      if not r.turn and r.p<=q.start+4 and r.avoid<q.start then
        r.turn={approach=interp(r,x,q.start,'speed'),approachLine=x.line,low=math.huge,spin=0,tc=0,peak=0,onTime=0}
      end
      if r.turn then
        tick(r.turn,r,x,q)
        if x.p>=q.last then close(r,x,r.turn,q) end
      end
      if x.p<q.last then break end
      r.index=r.index+1;r.turn=nil;q=r.zones[r.index]
    end
  end
  if x.dirty or x.block then r.avoid=x.p+150 end
  r.p=x.p;r.speed=x.speed;r.ms=x.ms
end
-- Pure selection. Sector feedback never commits a partial lap or modifies
-- the raw observations used by a later full-lap or compact summary.
function M.pick(r,previous,index,minLoss)
  local loss,gain
  for _,z in ipairs(r.zones) do
    local q=r.results[z.key]
    if q and q.short and (index==nil or q.sector==index)
        and (not minLoss or q.confident and q.loss>=minLoss) then
      if q.loss>0 then
        if not loss or q.weight>loss.weight then loss=q end
      elseif not gain or q.weight>gain.weight then gain=q end
    end
  end
  local best=loss or gain
  local sample=not minLoss and previous and r.results[previous.key]
  local follow
  if sample and not sample.dirty and (index==nil or sample.sector==index) then
    follow={}
    for k,v in pairs(sample) do follow[k]=v end
    if sample==best then best=follow end
    local change=previous.row[TIME]-follow.row[TIME]
    follow.change=change
    if change>120 and previous.loss>0 and (not loss or loss.weight<change*.65) then
      follow.id='progress';follow.title=follow.name..'  ·  −'..decimal(change)..' с'
      follow.short='Быстрее, чем круг назад'
      follow.detail='На '..decimal(change)..' с быстрее предыдущего прохождения.'
      best=follow
    end
  end
  return best,follow
end
function M.finish(r,ms,previous)
  if ms and r.ms and ms>=r.ms and ms-r.ms<350 then sector(r,ms) end
  local best,follow=M.pick(r,previous)
  if next(r.packet.turns) or next(r.packet.sectors) then save(r.group,r.packet) end
  return best,follow
end
return M

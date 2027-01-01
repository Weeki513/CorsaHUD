local P=require('ch_paint')
local C=P.C
local F={}
local fmt=string.format
local function update(o,l)
  l.nextLabel=o.t+.18
  l.fuelLabel=fmt('%.1f L',o.vehicle.fuel)
  local f=o.profile.type==1 and o.forecast
  local rate,range=f and f.practiceRate or l.rate,f and f.practiceRange or l.range
  l.rateLabel=rate and fmt('%.2f L/LAP',rate) or '— L/LAP'
  l.rangeLabel=range and fmt('%.1f LAPS',range) or '— LAPS'
  local target=l.targetLap and ('PIT '..l.targetLap) or 'FIN'
  local balance=l.arrival or l.margin
  l.marginLabel=l.remaining and (balance and fmt('%s %+.1f L',target,balance) or target..' —') or nil
end
local function divider(x) P.line(x,9,x,31,C.line,1.1) end
function F.draw(o)
  local l=o.laps
  if not l.nextLabel or o.t>=l.nextLabel then update(o,l) end
  P.panel(465,40)
  local ink=(l.low or o.forecast and o.forecast.practiceDue) and C.amber or C.paper
  if l.marginLabel or l.pitWindow then
    P.mid(4,1,80,38,l.fuelLabel,20,ink)
    divider(86);P.mid(90,1,111,38,l.rateLabel,18.9,C.paper)
    divider(205);P.mid(210,1,105,38,l.rangeLabel,18.9,ink)
    divider(320)
    local col=not (l.rate and l.margin) and C.mid or (l.arrival or l.margin)<0 and C.red or (l.margin<0 or l.margin>l.rate) and C.amber or C.lime
    if l.marginLabel then
      P.mid(324,1,136,l.pitWindow and 20 or 38,l.marginLabel,18.9,col)
    end
    if l.pitWindow then
      P.mid(324,l.marginLabel and 20 or 1,136,l.marginLabel and 18 or 38,'PIT '..l.pitWindow,15.5,l.pitWindow=='OPEN' and C.lime or C.mid)
    end
  else
    P.mid(6,1,132,38,l.fuelLabel,20,ink)
    divider(142);P.mid(145,1,174,38,l.rateLabel,18.9,C.paper)
    divider(322);P.mid(326,1,132,38,l.rangeLabel,18.9,ink)
  end
end
return F

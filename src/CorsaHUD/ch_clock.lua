-- Local wall time only. CSP's systemTime is int64 cdata on this build.
-- Calling os.date with no timestamp avoids converting a foreign numeric type.
local P=require('ch_paint')
local M={}
function M.draw(o)
  local t=os.preciseClock()
  if not o.clockDue or t>=o.clockDue or t<o.clockDue-.3 then
    o.clockLabel=os.date('%H:%M')
    o.clockDue=t+.25
  end
  if not o.clockLabel then return end
  P.shade(-29,-21,166,80)
  P.digits(0,3,108,32,o.clockLabel,P.readout,P.C.white,0)
end
return M

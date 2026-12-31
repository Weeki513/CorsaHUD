-- Only safe serializable values cross the CSP worker boundary.
local A=require('ch_archive')
return JSON.stringify(A.transport(A.collect(__input)))

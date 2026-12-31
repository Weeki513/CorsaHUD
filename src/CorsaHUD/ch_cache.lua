-- Only cache static geometry. Never refresh GPU render targets on the telemetry clock.
local U=require('ch_utils')
local P
local M={}
local clear
local function dispose(e)
  if e.canvas then e.canvas:dispose();e.canvas=nil end
end
function M.clear(o)
  if o.layers then for _,e in pairs(o.layers) do pcall(dispose,e) end end
  o.layers=nil
end
local function initLayer(e,rect)
  local k=rect.k
  e.w=math.ceil(rect.w*k);e.h=math.ceil(rect.h*k)
  e.localRect={x=0,y=0,k=k,w=rect.w,h=rect.h,textK=rect.textK}
  e.canvas=ui.ExtraCanvas(vec2(e.w,e.h),1)
  e.paint=function()
    P.use(e.localRect)
    ui.pushDWriteFont(P.font)
    e.ready,e.issue=pcall(e.fn,e.ctx)
    ui.popDWriteFont()
  end
end
local function render(e,o,rect,fn,rev)
  if not e.canvas then initLayer(e,rect) end
  if not e.ready or e.rev~=rev then
    e.ctx=o
    e.fn=fn
    e.canvas:clear(clear)
    e.ready=false
    e.canvas:update(e.paint)
    e.ctx=nil
    if not e.ready then error(e.issue or 'canvas unavailable') end
    e.rev=rev
  end
  P.use(rect)
  P.image(e.canvas,0,0,e.w/rect.k,e.h/rect.k,P.C.white)
end
function M.panel(o,key,rect,fn,rev)
  if not P then P=require('ch_paint');clear=rgbm(0,0,0,0) end
  if ui.ExtraCanvas and not o.noCanvases and rect.k<=3 then
    if not o.layers then o.layers={} end
    local e=o.layers[key]
    if not e then e={};o.layers[key]=e end
    local ok,err=pcall(render,e,o,rect,fn,rev)
    if ok then return end
    o.noCanvases=true
    U.report('cache fallback',err)
    M.clear(o)
  end
  P.use(rect)
  fn(o)
end
return M

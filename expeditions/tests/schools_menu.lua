local file="@OUT@"
local function log(...)
    local f=assert(io.open(file,"a"))
    for i=1,select("#",...) do f:write(tostring(select(i,...))," ") end
    f:write("\n") f:close()
end
love.errhand=function(s) log("ERROR",s,debug.traceback()) os.exit(2) end
local mod=require("GenesisComfort")
local base=mod.init
local function snap(title)
    local g=love.graphics
    local w,h=g.getDimensions()
    local width=math.floor(576*w/h+.5)
    local thumb=g.newCanvas(width,576)
    local shot=g.newImage(g.newScreenshot())
    g.push("all") g.origin() g.setScissor() g.setShader() g.setColor(255,255,255,255)
    g.setCanvas(thumb) g.draw(shot,0,0,0,width/w,576/h) g.setCanvas() g.pop()
    thumb:newImageData():encode("png","QA-"..title..".png")
end
function mod:init()
 assert(love.filesystem.getIdentity():match('^GenesisRQA_'))
 local t=love.timer.getTime()
 local present=love.graphics.present
 local last,at,done,step
 local R=mod.expedition
 local function tick()
   local now=love.timer.getTime()-t
   local active=require("director").active_item
   local title="none"
   for k,v in pairs(package.loaded) do if v==active then title=k break end end
   if last~=title then last=title at=now done=nil log("scene",title,now) end
   if now>65 then error("Timed out before hero room") end
   if title=="screen_splash" and now-at>1 and not done then done=true love.keypressed("space","space",false) end
   if not done and now-at>3 and active and active.window and title~="screen_loading" then
     done=true
     if title=="screen_slots" then
         active.c_show_slots()
         active.window:ci("slot_1"):ci("slot_used"):on_click(1)
         log("clicked slot")
         return
     end
     log("slot",require("storage").active_slot_idx,main.params.slot)
     if title=="screen_map" then
       local a=R.pack.legacy.load(R) for i=1,12 do a[i].xp=5 end assert(R.pack.spells.save(a))
       local p=R.pack.spells.load(R) p[1].xp=5 assert(R.pack.spells.save(p))
       local b=active.window:ci("button_map_powers")
       if b then b:on_click(1) else active:show_power_room() end
       return
     end
   elseif done and title=="screen_map" and now-at>5 then
       step=(step or 0)+1
       local w,h=love.graphics.getDimensions()
       local z=math.min(w/1024,h/768)
       local function click(x,y)
           x,y=z*x+w/2,z*y+h/2
           love.mousepressed(x,y,1,false) love.mousereleased(x,y,1,false)
       end
       local d=R.pack.spells.load(R)
       log("book",step,d.pick,d[1].tier,d[1].path,next(R.failed))
       assert(not next(R.failed))
       if step==1 then snap("grid") click(104,-148)
       elseif step==2 then snap("card") click(-218,229)
       elseif step==3 then assert(d.pick==1) click(18,34)
       elseif step==4 then assert(d[1].tier==1) click(18,158)
       elseif step==5 then assert(d[1].tier==2) snap("path") click(218,36)
       elseif step==6 then assert(d[1].path==2 and d[1].tier==1) click(214,157)
       elseif step==7 then assert(d[1].tier==2) click(226,-69)
       elseif step==8 then assert(d[1].tier==0 and d[1].xp==5) click(166,-148)
       elseif step==9 then click(-218,229)
       elseif step==10 then assert(d.pick==2) click(14,32)
       elseif step==11 then assert(d[2].tier==0) click(224,-148)
       elseif step==12 then click(-218,229)
       elseif step==13 then assert(d.pick==3) click(285,-148)
       elseif step==14 then snap("oath") click(-218,229)
       elseif step==15 then assert(d.pick==4) click(-218,229)
       elseif step==16 then assert(d.pick==0) click(0,322)
       elseif step<=64 then
           local n=step-17
           local i=1+math.floor(n/4)
           local a=R.pack.legacy.load(R)[i]
           if n%4==0 then click(16,35)
           elseif n%4==1 then assert(a.tier==1 and a.path==1) click(14,150)
           elseif n%4==2 then assert(a.tier==2) if i==1 or i==6 then snap("school"..i) end click(220,32)
           else assert(a.tier==1 and a.path==2) click(-134,4) end
       elseif step==65 then click(-218,229)
       elseif step==66 then assert(not next(R.failed)) log("PASS") love.event.quit() end
   end
 end
 love.graphics.present=function(...)
    local ok,err=xpcall(tick,debug.traceback)
    if not ok then log('ERROR',err) love.event.quit() end
    return present(...)
 end
 local desktop=love.window.getDesktopDimensions
 if ("@RUN@"):find("narrow") then love.window.getDesktopDimensions=function() return 1296,736 end end
 base(self)
 love.window.getDesktopDimensions=desktop
 log("resolution",love.graphics.getDimensions())
end
custom_script=mod
return mod

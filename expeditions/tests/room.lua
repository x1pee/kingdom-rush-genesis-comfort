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
    local thumb=g.newCanvas(1376,576)
    local shot=g.newImage(g.newScreenshot())
    g.push("all") g.origin() g.setScissor() g.setShader() g.setColor(255,255,255,255)
    g.setCanvas(thumb) g.draw(shot,0,0,0,1376/w,576/h) g.setCanvas() g.pop()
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
     local p=R.pack.career.load(1) p[3].xp=16 assert(R.pack.career.save(p))
     if title=="screen_map" then
        local v=active.window:ci("hero_room_view")
        log("room",v,v and v.hidden,v and v.pos.x,v and v.size.x)
     end
     if title=="screen_map" then
       local b=active.window:ci("button_map_heroes")
       if b then b:on_click(1) else active:show_hero_room() end
       return
     end
     error("Unexpected scene "..title)
   elseif done and title=="screen_map" and now-at>5 then
       step=(step or 0)+1
       local z,w,h=R.pack.ui.skin.metrics()
       local function click(x,y)
           x,y=z*x,z*y
           love.mousepressed(x,y,1,false) love.mousereleased(x,y,1,false)
       end
       local c=R.pack.career
       local p=c.load(1)
       log("test",step,p.pick,p[3][1],p[3].path,next(R.failed))
       local x,y=(w-870)/2,(h-600)/2
       if step==1 then snap("hero") click(w/2+431,h/2-210)
       elseif step==2 then snap("captains") click(x+411,y+113)
       elseif step==3 then click(x+760,y+243)
       elseif step==4 then click(x+767,y+461)
       elseif step==5 then click(x+134,y+556)
       elseif step==6 then snap("picked") love.keypressed("escape","escape",false) love.keyreleased("escape","escape")
       elseif step==7 then
           assert(not next(R.failed) and p.pick==3 and p[3][1]==1 and p[3].path==2)
           click(w/2+431,h/2-210)
       elseif step==8 then click(x+771,y+192)
       elseif step==9 then
           assert(p.pick==3 and p[3][1]==0 and p[3].path==0 and p[3].xp==16)
           click(x+134,y+556)
       elseif step==10 then
           assert(p.pick==0 and p[3].xp==16 and c.load(2).pick==0 and not next(R.failed))
           log("PASS") love.event.quit()
       end
   end
 end
 love.graphics.present=function(...)
    local ok,err=xpcall(tick,debug.traceback)
    if not ok then log('ERROR',err) love.event.quit() end
    return present(...)
 end
 base(self)
end
custom_script=mod
return mod

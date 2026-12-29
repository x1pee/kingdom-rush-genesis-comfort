local function log(...)
    local f=assert(io.open("@OUT@", "a"))
    for i=1,select("#",...) do f:write(tostring(select(i,...))," ") end
    f:write("\n")
    f:close()
end
local id="@RUN@"
love.errhand=function(s) log("ERROR",s,debug.traceback()) os.exit(2) end
local mod=id:find("clean") and {} or require("GenesisComfort")
local init=mod.init
local op=print
print=function(...) if tostring(...):match("Siege") or tostring(...):match("Expedition") then log(...) end return op(...) end
function mod:init()
    local g=love.graphics
    local director=main.handler
    local ok,err=xpcall(function() if init then init(self) end end,debug.traceback) if not ok then log("INIT ERROR",err) love.event.quit() end
    local w,h,m=love.window.getMode() log("mode",w,h,m.fullscreen,m.borderless,m.vsync,love.audio and love.audio.getVolume())
    local function key(k,sc) love.keypressed(k,sc or k,false) love.keyreleased(k,sc or k) end
    local shift=false
    local down=love.keyboard.isDown
    love.keyboard.isDown=function(k,...) if k=="lshift" then return shift end return down(k,...) end
    local function click(x,y,b)
        love.mouse.getPosition=function() return x,y end
        love.mouse.getX=function() return x end
        love.mouse.getY=function() return y end
        if love.mousemoved then love.mousemoved(x,y,0,0,false) end
        love.mousepressed(x,y,b,false) love.mousereleased(x,y,b,false)
    end
    local function capture(k)
        local w,h=g.getDimensions()
        local thumb=g.newCanvas(1376,576)
        local shot=g.newImage(g.newScreenshot())
        g.push("all")
        g.origin() g.setScissor() g.setShader() g.setColor(255,255,255,255)
        g.setCanvas(thumb)
        g.draw(shot,0,0,0,1376/w,576/h)
        g.setCanvas()
        g.pop()
        thumb:newImageData():encode("png","QA-"..k..".png")
    end
    local old=g.present
    local start,step,nextstep,hero,squad,loading=love.timer.getTime(),0
    local function check()
        local tm=love.timer.getTime()-start
        if not loading and tm>1 then capture("loading") loading=true end
        local gui=game and game.game_gui
        if not gui or not gui.mode or not game.store then return end
        if not nextstep and gui.mode=="IDLE" then nextstep=tm+2.4 end
        if not nextstep or tm<nextstep then return end
        step=step+1
        nextstep=tm+0.45
local st=game.store local R=mod.expedition
if step==1 then
   assert(not R.frontier and st.level_idx==3)
   key("c") assert(R.ui.open) key("5") assert(R.pet and R.pet.e)
   nextstep=tm+.5
elseif step==2 then
   local e=R.pet.e
   assert(st.entities[e.id]==e)
   click(1565,425,2)
   log("new order",R.pet.goal~=nil)
   assert(R.pet.goal)
   shift=true click(1470,620,2) shift=false
   log("queued",#R.pet.queue)
   key("s") assert(#R.pet.queue==0)
   click(1470,620,1) assert(not R.pet.selected)
   key("1") assert(gui.mode==GUI_MODE_RALLY_HERO)
   key("1") assert(gui.mode=="IDLE")
   key("c") key("right") key("right") key("1")
   assert(R.ui.points==0)
   key("f") nextstep=tm+1.6
elseif step==3 then
   assert(st.wave_group_number==1 and not next(R.failed))
   log("OK",st.wave_group_total,st.wave_group_number,love.timer.getFPS())
   love.event.quit()
end
    end
    g.present=function(...)
        local ok,err=xpcall(check,debug.traceback)
        if not ok then log('ERROR',err) love.event.quit() end
        return old(...)
    end
end
custom_script=mod
return mod

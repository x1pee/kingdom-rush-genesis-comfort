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
local R=mod.expedition local st=game.store
if step==1 then
    log("level",st.level_idx,st.wave_group_total,"gold",st.player_gold,st.tick_ts,game.game_scale,game.camera.zoom)
    capture("start")
    if R.pack.company then R.pack.company.hire(R,game,5) end
    local offer=R.pack.arsenal.offers(R,game)[1] if offer then offer.take() end
    key("f") st.lives=10000
    local upd=love.update
    love.update=function(dt)
        if game.store==st and not st.paused and not gui.gui_hud_hidden then
            for i=1,28 do upd(.033) end
        else upd(dt) end
    end
    nextstep=tm+.15
else
    nextstep=tm+.1
    local count=0
    local kinds={}
    for _,v in pairs(st.entities) do if v.enemy then count=count+1 kinds[v.template_name]=true end end
    if not hero or hero~=st.wave_group_number then
        hero=st.wave_group_number squad=st.tick_ts log("wave",hero,"time",squad,"live",count,st.lives,"rate",love.timer.getFPS())
        if hero==2 or hero==5 or hero==11 then capture("wave"..hero) end
    end
    if R.pet and R.pet.e and R.pet.ready<=R.time then R.pack.company.cast(R) end
    for _,v in pairs(st.entities) do
        if v.enemy and v.regen and v.regen.health>0 and v.nav_path and v.nav_path.ni>10 and not v.bad_recovery then
            log('regen_check',v.template_name,v.regen.health) v.bad_recovery=true
        end
    end
    if hero<st.wave_group_total and st.tick_ts-squad>41 then key("f") end
    if R.boss and R.boss.e and not shift and st.tick_ts-squad>30 then capture("boss") log("boss",R.boss.key,R.boss.e.health.hp,R.boss.e.health.armor,R.boss.e.vis.bans) shift=true end
    if hero>=st.wave_group_total and (count==0 and st.tick_ts-squad>45 or st.tick_ts-squad>210) or tm>286 then
        capture("end")
        for k,v in pairs(R.failed) do log("broken",k,v) end log("done",hero,st.tick_ts,count,st.lives) love.event.quit()
    end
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

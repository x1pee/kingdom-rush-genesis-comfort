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
        local thumb=g.newCanvas(860,360)
        local shot=g.newImage(g.newScreenshot())
        g.push("all")
        g.origin() g.setScissor() g.setShader() g.setColor(255,255,255,255)
        g.setCanvas(thumb)
        g.draw(shot,0,0,0,860/w,360/h)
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
local st=game.store local R=mod.expedition local a=R.pet local u=R.ui
local mint=st.level_idx==3
local d=R.pack.roads.data(st.level_idx)
local build=mint and {{10,4},{11,4},{5,4},{12,4},{2,4},{3,4},{14,4},{15,4},{9,2},{6,4},{8,4},{13,4},{10,6},{11,6},{5,6},{12,6},{2,6},{3,6},{14,6},{15,6},{8,6},{13,6},{6,6},{10,6},{11,6},{5,6},{12,6},{1,4},{16,4},{4,4},{7,4}}
  or {{4,4},{8,4},{7,4},{10,4},{9,4},{11,4},{3,4},{2,4},{4,6},{7,6},{11,6},{8,6},{10,6},{9,6},{3,6},{2,6},{5,4},{6,4},{12,4},{13,4}}
local spots={{-110,-164},{110,-164},{-180,45},{180,45},{0,185},{0,-298}}
if step==1 then
    log("begin",st.level_idx,st.player_gold,st.lives)
    key("c") key("3") key("c") key("3")
    local update=love.update
    love.update=function(dt)
        if game.store==st and not st.paused and not gui.gui_hud_hidden and st.lives>0 then
            local ticks=st.wave_group_number>0 and 14 or 5
            for i=1,ticks do update(.03) end
        else update(dt) end
    end
    hero=0 squad=1
    nextstep=tm+.24
else
    nextstep=tm+.19
    local p=build[squad]
    if p and (st.player_gold>=125 or R.ui.openSpot) and not R.ui.pass then
        local x,y=gui:g2s(d.holders[p[1]])
        if not u.openSpot then
            click(x,p[2]==6 and y-38 or y,1) u.openSpot=true
            nextstep=tm+.26
        else
            local dx,dy=unpack(spots[p[2]])
            click(x+dx,y+dy,1) click(x+dx,y+dy,1)
            log("order",squad,st.player_gold,gui.mode)
            if gui.mode=="TOWER_MENU" then key("escape") end
            squad=squad+1 u.openSpot=false
            if squad==13 or squad==18 then capture("purchase"..squad) end
            nextstep=tm+.26
        end
    elseif st.wave_group_number==0 then
        key("f") log("ready",squad,st.player_gold) capture("open")
        nextstep=tm+.7
    else
        if hero~=st.wave_group_number then
            hero=st.wave_group_number
            local n,up,k=0,0,0
            for _,e in pairs(st.entities) do
                if e.tower and e.tower.type~="holder" then
                    n=n+1 if (e.tower.level or 0)>1 then up=up+1 end
                end
            end
            for _,v in pairs(R.arsenal.guns) do if v.fired then k=k+1 end end
            log("wave",hero,"time",st.tick_ts,"lives",st.lives,"gold",st.player_gold,n,up,k)
            if hero==3 or hero==5 then capture("wave"..hero) end
        end
        if u.points>0 then
            key("c")
            local wanted={"arsenal_coil_2","arsenal_coil_3","contract_gale_2","talent_keep_1","talent_keep_2"}
            local found=false
            for _,id in ipairs(wanted) do
                for j,v in ipairs(u.cards or {}) do
                    if v.id==id then
                        local page=1+math.floor((j-1)/4)
                        for q=1,5 do if u.page==page then break end key("right") end
                        key(tostring(1+(j-1)%4)) found=true break
                    end
                end
                if found then break end
            end
            if u.open then key("c") end
        end
        if a and a.e and a.ready<R.time then key("r") end
        if not u.nextPower or R.time>=u.nextPower then
            u.nextPower=R.time+6
            local pos=mint and {x=509,y=215} or {x=511,y=358}
            local x,y=gui:g2s(pos)
            for _,k in ipairs({"q","w","e"}) do
                key(k)
                if gui.mode~="IDLE" then click(x,y,1) end
            end
        end
    end
    if st.lives<=0 or tm>173 or st.tick_ts>240 then
        capture("result")
        for k,v in pairs(R.failed) do log("broken",k,v) end log("done",st.wave_group_number,st.tick_ts,st.lives,squad,a and a.shots) love.event.quit()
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

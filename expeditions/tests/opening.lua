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
        local thumb=g.newCanvas(1720,720)
        local shot=g.newImage(g.newScreenshot())
        g.push("all")
        g.origin() g.setScissor() g.setShader() g.setColor(255,255,255,255)
        g.setCanvas(thumb)
        g.draw(shot,0,0,0,1720/w,720/h)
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
local build=mint and {{1,4},{2,3},{5,4},{6,4},{7,1},{8,4},{9,2},{12,3},{13,4},{14,3},{15,4},{3,1},{4,4},{16,1}} or
 {{3,1},{4,4},{6,3},{7,4},{8,3},{9,1},{10,4},{11,1},{12,4},{13,2}}
local spots={{-110,-164},{110,-164},{-180,45},{180,45},{0,185}}
if step==1 then
    log("begin",st.level_idx,st.player_gold,st.lives)
    local z=math.min(g.getWidth()/1220,g.getHeight()/765)
    click(g.getWidth()-170*z,23*z,1)
    log("mouse C",u.open)
    click(g.getWidth()/2-440*z,g.getHeight()/2,1)
    log("mouse hire",R.pet and R.pet.card.key)
    key("c") key("3")
    nextstep=tm+.32
elseif step<=#build*2+1 then
    local i=math.floor(step/2)
    local p=build[i]
    local x,y=gui:g2s(d.holders[p[1]])
    if step%2==0 then
        click(x,y,1)
    else
        local dx,dy=unpack(spots[p[2]])
        click(x+dx,y+dy,1) click(x+dx,y+dy,1)
        log("new",i,p[1],st.player_gold,gui.mode)
    end
    nextstep=tm+.31
elseif step==#build*2+2 then
    capture("placed") key("f")
    for _,v in pairs(st.entities) do
        if v.tower and v.tower.type~="holder" then log("tower",v.id,v.template_name,v.pos.x,v.pos.y) end
        if v.regen or v.template_name:match("regenerat") then
            local l={} for k,m in pairs(v.regen or v.aura or {}) do if type(m)~="table" then l[#l+1]=tostring(k).."="..tostring(m) end end
            log("regen",v.template_name,table.concat(l," "))
        end
    end
    local update=love.update
    love.update=function(dt)
        if game.store==st and not st.paused and not gui.gui_hud_hidden and st.lives>0 then
            for i=1,16 do update(.03) end
        else update(dt) end
    end
    hero=0
else
    nextstep=tm+.22
    if not hero or hero~=st.wave_group_number then
        hero=st.wave_group_number squad=st.tick_ts log("wave",hero,"time",squad,"lives",st.lives,"gold",st.player_gold)
        if hero==2 then capture("attack") end
        if u.points>0 and hero>3 then key("c") key("1") end
    end
    if a and a.e and a.ready<R.time then key("r") end
    if hero>=3 and not shift then
        log("new upgrades",u.points,u.open) key("c") capture("upgrade") key("2") log("taken",a.contract,u.points) shift=true
    end
    if st.tick_ts>105 or st.lives<=0 or tm>75 then
        capture("result") local guns,fired=0,0
        for e,p in pairs(R.arsenal.guns) do guns=guns+1 if p.fired then fired=fired+1 end end
        for k,v in pairs(R.failed) do log("broken",k,v) end log("done",hero,st.tick_ts,st.lives,"guns",guns,fired,"shots",a and a.shots) love.event.quit()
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

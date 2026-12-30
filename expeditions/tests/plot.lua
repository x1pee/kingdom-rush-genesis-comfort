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
    local c=mod.expedition.pack.career
    assert(love.filesystem.getIdentity():match('^GenesisRQA_'))
    local p=c.load(1)
    p.pick=3 p[3].xp=16 p[3][1]=1 p[3].path=2
    assert(c.save(p))
    local w,h,m=love.window.getMode() log("mode",w,h,m.fullscreen,m.borderless,m.vsync,love.audio and love.audio.getVolume())
    local function key(k,sc) love.keypressed(k,sc or k,false) love.keyreleased(k,sc or k) end
    local shift,ctrl=false,false
    local down=love.keyboard.isDown
    love.keyboard.isDown=function(k,...) if k=="lshift" then return shift elseif k=="lctrl" then return ctrl end return down(k,...) end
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
local s=R.shop
if step==1 then
    log("career",R.career.profile.slot,R.pet and R.pet.index,next(R.failed))
    assert(R.pet and R.pet.index==3 and R.pet.contract==2 and R.pet.level==4 and not R.pet.selected)
    log("mode",gui.mode,gui.gui_hud_hidden)
    if gui.mode=="NOTIFICATION" then key("escape") end
    game:force_fps(30)
    for i=1,1300 do
        game:update(1/30)
        if gui.mode=="NOTIFICATION" then key("escape") end
        if gui.mode=="IDLE" and not gui.gui_hud_hidden then break end
    end
    key("c") log("C",R.ui.open,gui.mode,gui.gui_hud_hidden,next(R.failed)) assert(R.ui.open) key("c")
    for _,e in pairs(st.entities) do
        if e.tower and e.tower.type=="holder" and e.tower.holder_id then
            local x,y=gui:g2s(e.pos)
            if x>w*.21 and x<w*.76 and y>h*.24 and y<h*.85 then
                click(x,y-10,1)
                hero=e
                log("holder",gui.mode,e.id,x,y,e.tower.holder_id,gui.selected_entity==e,gui.gui_hud_hidden)
                break
            end
        end
    end
    assert(hero and gui.mode=="TOWER_MENU")
elseif step==2 then
    capture("holder")
    local z,w,h=R.pack.ui.skin.metrics()
    local x,y=gui:g2s(hero.pos)
    x,y=x/z,y/z
    local left=x>w/2 and x-426 or x+177
    local top=math.max(58,math.min(h-91-62*3,y-31*3-42))
    click((left+80)*z,(top+60)*z,1)
    log("built",R.field.b.pad==hero,gui.mode,next(R.failed))
    assert(R.field.b.pad==hero and gui.mode=="IDLE")
elseif step==3 then
    local x,y=gui:g2s(hero.pos)
    capture("built")
    click(x,y-14,1)
    assert(s.open and s.target.group=="b")
    local z,w,h=R.pack.ui.skin.metrics()
    st.player_gold=1100
    for i=1,5 do
        click((w-270)*z,((h-535)*.5+130+(i-1)*76)*z,1)
        assert(s.target.owned[i])
    end
    local funds=st.player_gold
    click((w-284)*z,((h-535)*.5+560)*z,1)
    assert(R.field.b.master and st.player_gold==funds-340)
elseif step==4 then
    capture("upgrades")
    local z,w,h=R.pack.ui.skin.metrics()
    click((w-54)*z,((h-535)*.5+26)*z,1)
    assert(not s.open)
    R.field.b.ready=0
    assert(R.pack.fieldworks.place(R,"b",{x=hero.pos.x+67,y=hero.pos.y}))
    assert(hero.ui.can_click and not hero.expeditionOwner and not hero.render.sprites[1].hidden)
    local x,y=gui:g2s(hero.pos)
    click(x,y-10,1)
    assert(gui.mode=="TOWER_MENU" and gui.selected_entity==hero)
    assert(not next(R.failed))
    game.game_gui.c_deselect()
    -- Exercise the other field cards with a custom selection and a real holder.
    for _,k in ipairs({"v","n"}) do
        R.field.enabled.b=false R.field.enabled.v=k=="v" R.field.enabled.n=k=="n"
        local e
        for _,q in pairs(st.entities) do
            if q.tower and q.tower.type=="holder" and not q.expeditionOwner and q.tower.holder_id then
                local px,py=gui:g2s(q.pos)
                if px>w*z*.16 and px<w*z*.82 and py>h*z*.2 and py<h*z*.88 then
                    click(px,py-10,1)
                    if gui.mode=="TOWER_MENU" and gui.selected_entity==q then e=q break end
                end
            end
        end
        assert(e,"no plot")
        local px,py=gui:g2s(e.pos)
        local l=px/z>w/2 and px/z-426 or px/z+177
        local y0=math.max(58,math.min(h-153,py/z-73))
        st.player_gold=1450
        click((l+80)*z,(y0+60)*z,1)
        assert(R.field[k].pad==e and st.player_gold==(k=="n" and 1290 or 1450))
        click(px,py-14,1)
        assert(s.open and s.target.group==k)
        for i=1,5 do click((w-270)*z,((h-535)*.5+130+(i-1)*76)*z,1) assert(s.target.owned[i]) end
        click((w-54)*z,((h-535)*.5+26)*z,1)
        log("purchased",k)
    end
    key("f")
    for j=1,45 do
        for n=1,30 do game:update(1/30) end
        if gui.mode=="NOTIFICATION" then key("escape") end
        if st.wave_group_number==0 and gui.mode=="IDLE" then key("f") end
    end
    log("shots",R.field.b.shots,R.field.v.shots,st.wave_group_number,next(R.failed))
    assert(st.wave_group_number>0 and not next(R.failed))
    log("PASS") love.event.quit()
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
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
            hero=e.tower.holder_id
            e.tower.upgrade_to="tower_build_archers"
            break
        end
    end
    assert(hero)
    game:force_fps(30)
    for i=1,120 do game:update(1/30) end
    local function place(k)
        for _,e in pairs(st.entities) do
            if e.tower and e.pos then
                if R.pack.fieldworks.place(R,k,{x=e.pos.x+65,y=e.pos.y}) then return true end
            end
        end
    end
    assert(place("b") and place("v"))
    local funds=st.player_gold
    st.player_gold=159 assert(not place("n") and st.player_gold==159)
    st.player_gold=funds+160
    assert(place("n") and st.player_gold==funds)
    local spring=R.field.n
    local h=R.pet.e.health
    local save=spring.p
    spring.p=R.pet.e.pos
    h.hp=1 spring.fire=R.time R.field.when=0
    R.pack.fieldworks.tick(R,game,.1)
    assert(h.hp==1+spring.power and spring.shots==1)
    spring.p=save
    log("spring",h.hp-1)
    for _,e in pairs(st.entities) do
        if e.tower and e.tower.holder_id==hero then
            local x,y=gui:g2s(e.pos) click(x,y-15,1)
            log("tower_click",gui.mode,gui.selected_entity==e)
            break
        end
    end
    key("g") log("opened",s.open,gui.mode,#s.list)
    assert(s.open and s.target.group=="bow" and #s.list==4)
    st.player_gold=2500
    for _,v in ipairs(s.list) do log("site",v.id,v.group) end
    for n=1,#s.list do
        if s.target.group=="bow" then break end
        key("right")
    end
    assert(s.target.group=="bow")
    local z,w,h=R.pack.ui.skin.metrics()
    click((w-270)*z,((h-535)*.5+135)*z,1)
    assert(s.target.owned[1])
    key("2") key("3") key("4") key("5")
    for i=1,5 do assert(s.target.owned[i]) end
    local cash=st.player_gold
    key("5") assert(st.player_gold==cash)
    log("gold",cash)
elseif step==2 then
    capture("shop")
    local old=s.target
    old.e.tower.upgrade_to="tower_archers_lvl2"
    for i=1,100 do game:update(1/30) end
    log("tier",s.target.group,s.target.e and s.target.e.tower.level,s.target==old)
    assert(s.target==old and old.e.tower.level==2 and old.owned[1])
    for i=1,#s.list do
        key("right")
        if not s.target.e then
            for j=1,5 do key(tostring(j)) assert(s.target.owned[j]) end
        end
    end
    key("escape") assert(not s.open)
    key("f")
    for t=1,116 do
        for i=1,30 do game:update(1/30) end
        if gui.mode=="NOTIFICATION" then key("escape") end
        if gui.mode=="IDLE" and (t%5==1 or st.wave_group_number==0) then key("f") end
        if st.wave_group_number>=2 then break end
    end
    local p=c.load(1)
    log("wave",st.wave_group_number,"xp",p[3].xp,"fail",next(R.failed))
    assert(p[3].xp>16 and not next(R.failed))
    nextstep=love.timer.getTime()-start+.5
elseif step==3 then
    capture("battle")
    log("PASS",R.version,st.level_idx)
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
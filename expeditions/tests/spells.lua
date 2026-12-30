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
    local magic=mod.expedition.pack.spells
    local book=magic.load(mod.expedition) book.slot=1 book.pick=1 assert(magic.save(book))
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
    local spells=R.pack.spells
    assert(R.magic.id==1)
    local function runFor(frames)
        for j=1,frames do
            game:update(1/30)
            if gui.mode=="NOTIFICATION" then key("escape") end
        end
        if next(R.failed) then error("broken "..tostring(next(R.failed))) end
    end
    local function readyEnemy()
        for loop=1,100 do
            local best,screenX,screenY
            for _,e in pairs(st.entities) do
                if e.enemy and e.pos and e.health and e.health.hp>0 and not e.health.dead and
                   R.pack.arsenal.tools.valid(e) and R.pack.arsenal.tools.allowed(e,false) and
                   not R.pack.arsenal.tools.flying(e) then
                    local x,y=gui:g2s(e.pos)
                    if x>220 and x<w-220 and y>200 and y<h-190 and (not best or e.id<best.id) then
                        best=e screenX=x screenY=y
                    end
                end
            end
            if best and gui.mode=="IDLE" then return best,screenX,screenY end
            if loop%6==1 and gui.mode=="IDLE" then key("f") end
            runFor(15)
        end
        error("no living enemy "..gui.mode)
    end
    local function cardClick()
        local z,w,h=R.pack.ui.skin.metrics()
        local l,t=R.pack.grimoire.rect(R,w,h)
        click((l+34)*z,(t+30)*z,1)
    end
    key("f") runFor(30)
    local foe,x,y=readyEnemy()
    cardClick()
    log("aim",gui.mode,R.magic.aim)
    assert(R.magic.aim)
    click(x,y,2)
    assert(not R.magic.aim and R.magic.ready==0)
    key("d") assert(R.magic.aim) key("escape")
    assert(not R.magic.aim and not st.paused and R.magic.ready==0)
    assert(not spells.cast(R,{x=-10000,y=-10000}) and R.magic.ready==0)
    key("q") assert(gui.mode=="POWER_1")
    key("d") assert(R.magic.aim and gui.mode=="IDLE")
    local hp=foe.health.hp
    click(x+13,y+8,1)
    log("first",R.magic.casts,hp,gui.mode,R.magic.aim)
    assert(R.magic.casts==1)
    local due=R.magic.ready
    cardClick() assert(not R.magic.aim and due==R.magic.ready)
    runFor(5)
    log("damage",hp,foe.health.hp,R.magic.active.hits)
    assert(foe.health.hp<hp and spells.load(R)[1].xp==1)
    runFor(10)
    nextstep=love.timer.getTime()-start+.1
elseif step==2 then
    capture("cast")
    local spells=R.pack.spells
    game:force_fps(30)
    local function run(n)
        for i=1,n do
            game:update(1/30)
            if gui.mode=="NOTIFICATION" then key("escape") end
        end
        assert(not next(R.failed))
    end
    local function enemy()
        for i=1,100 do
            local best
            for _,e in pairs(st.entities) do
                if e.enemy and e.pos and e.health and e.health.hp>0 and not e.health.dead and
                    R.pack.arsenal.tools.valid(e) and R.pack.arsenal.tools.allowed(e,false) and
                    not R.pack.arsenal.tools.flying(e) then
                    local x,y=gui:g2s(e.pos)
                    if x>230 and x<w-230 and y>180 and y<h-190 and (not best or e.id<best.id) then best=e end
                end
            end
            if best and gui.mode=="IDLE" then return best end
            if i%7==1 and gui.mode=="IDLE" then key("f") end
            run(15)
        end
        error("no foe")
    end
    -- Wait for the complete first cooldown using the simulation clock.
    for j=1,90 do
        if R.magic.ready<=R.time then break end
        run(15)
    end
    assert(R.magic.ready<=R.time)
    local p=spells.load(R)
    for i=1,4 do
        for path=1,2 do
            -- Only the fixture can change loadouts mid-battle.
            p.pick=i p[i]={path=path,tier=2,xp=5}
            assert(spells.save(p))
            spells.start(R)
            local a=R.magic
            local e=enemy()
            if i==3 or (i==2 and path==1) then e=gui.window:ci("hero_portrait_1").hero_entity end
            local x,y=gui:g2s(e.pos)
            if i==3 then e.health.hp=math.max(1,e.health.hp_max-95) end
            local hp=e.health.hp
            if path==1 then key("d") else
                local z,w0,h0=R.pack.ui.skin.metrics()
                local l,t=R.pack.grimoire.rect(R,w0,h0)
                click((l+34)*z,(t+30)*z,1)
            end
            assert(a.aim)
            click(x+17,y+14,1)
            log("cast",i,path,a.casts,a.aim,gui.mode)
            assert(a.casts==1 and not a.aim)
            local c=assert(a.active)
            if i==2 and path==1 then e.health.hp=math.max(1,hp-60) end
            if i==3 then assert(e.health.hp>hp) end
            run(6)
            if i==4 then
                local e1,e2=c.guards[1],c.guards[2]
                assert(st.entities[e1.id]==e1 and st.entities[e2.id]==e2)
                if path==1 then
                    e1.health.hp=68 e2.health.hp=65
                    run(60) assert(c.healed>0)
                    e2.health.hp=0 run(8)
                    assert(c.lastStand and a.ready<=c.start+29)
                    run(525)
                    log("departed",st.entities[e1.id]~=e1,e1.health.dead,e1.health.hp)
                    assert(st.entities[e1.id]~=e1 or e1.health.dead)
                else
                    log("landed",c.start,c.next,c.squad,e1.reinforcement.squad_id,e1.ui.can_click,e1.ui.can_select,e1.pos.x,e1.pos.y,e.pos.x,e.pos.y)
                    run(65)
                    log("post",R.time,c.next,e1.health.hp,e2.health.hp,e1.pos.x,e1.pos.y,e.health.hp,gui.mode)
                    key("4")
                    if gui.mode~="IDLE" then key("4") end
                    local number=game.comfort_squad_keys[c.squad]
                    log("squad",number,c.hits)
                    assert(number)
                    key(number)
                    assert(gui.selected_entity==e1 or gui.selected_entity==e2)
                    local dest=gui.window:ci("hero_portrait_1").hero_entity.pos
                    local px,py=gui:g2s(dest)
                    click(px,py,2)
                    log("order",gui.mode,e1.nav_rally.center.x,e2.nav_rally.center.x,dest.x)
                    assert(gui.mode=="RALLY_RE" and math.abs(e1.nav_rally.center.x-dest.x)<35 and math.abs(e2.nav_rally.center.x-dest.x)<35)
                    key(number)
                    assert(gui.mode=="IDLE")
                    for n=1,5 do if c.hits==0 then run(62) end end
                    log("last",c.hits,R.time)
                    assert(c.hits>0)
                end
            elseif i==3 then run(187) assert(c.healed>0 and c.count==4)
            elseif i==2 then run(187) assert(c.count==2 and (path==1 and c.healed>0 or path==2 and c.hits>0))
            else run(100) assert(c.hits>0 and c.count==(path==1 and 3 or 1)) end
            log("effects",i,path,c.hits,c.healed,c.count)
        end
    end
    nextstep=love.timer.getTime()-start+.1
elseif step==3 then
    capture("summon")
    assert(not next(R.failed))
    log("PASS",R.version)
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
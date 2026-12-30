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
    local function click(x,y,b)
        love.mouse.getPosition=function() return x,y end
        love.mouse.getX=function() return x end
        love.mouse.getY=function() return y end
        if love.mousemoved then love.mousemoved(x,y,0,0,false) end
        love.mousepressed(x,y,b,false) love.mousereleased(x,y,b,false)
    end
    local old=g.present
    local start,step,nextstep=love.timer.getTime(),0
    local function check()
        local tm=love.timer.getTime()-start
        local gui=game and game.game_gui
        if not gui or not gui.mode or not game.store then return end
        if not nextstep and gui.mode=="IDLE" then nextstep=tm+2.4 end
        if not nextstep or tm<nextstep then return end
        step=step+1
        nextstep=tm+0.45
        local st=game.store local R=mod.expedition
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
            key("f")
            for t=1,36 do
               for i=1,30 do game:update(1/30) end
               if gui.mode=="NOTIFICATION" then key("escape") end
               if gui.mode=="IDLE" and st.wave_group_number==0 then key("f") end
            end
            local s=R.schools
            local hero=gui.window:ci("hero_portrait_1").hero_entity
            key("q") if gui.mode=="POWER_1" then key("escape") end
            for tick=1,3 do game:update(1/30) end
            assert(s.casts==0,"false cast")
            for i,k in ipairs({"q","w","e"}) do
               local b=gui.window:ci("power_button_"..i)
               local id=R.pack.legacy.index[b.power_name]
               local a=s.data[id]
               assert(id==3*(tonumber(("@RUN@"):match("SchoolSet(%d)") or 1)-1)+i)
               a.xp=2 a.path=("@RUN@"):match("West") and 1 or 2 a.tier=1
               local p=hero.pos
               local enemies=R.pack.spells.tools.nearby(R,p,2500)
               if enemies[1] and id~=1 then p=enemies[1].pos end
               local x,y=gui:g2s(p)
               local before=s.casts
               log("before",i,b.power_name,b.mode,gui.mode,#enemies)
               key(k) log("aim",k,gui.mode)
               click(x,y,1)
               for tick=1,4 do game:update(1/30) end
               if (gui.mode or ""):find("POWER") then
                    local u,v=gui:g2s(hero.pos) click(u,v,1)
               end
               for tick=1,170 do game:update(1/30) end
               log("cast",i,b.power_name,b.mode,s.casts-before,s.last and s.last.id,s.last and s.last.hits,s.last and s.last.healed,gui.mode)
               if s.casts>before then assert(a.xp==3 and R.pack.legacy.load(R)[id].xp==3) end
               if gui.mode~="IDLE" then key("escape") end
            end
            assert(s.casts==3)
            if ("@RUN@"):match("SchoolSet1") then
                local btn=gui.window:ci("power_button_1")
                for tick=1,460 do game:update(1/30) end
                log("repeat",btn.mode,s.casts)
                key("q") local x,y=gui:g2s(hero.pos) click(x,y,1)
                for tick=1,7 do game:update(1/30) end
                log("after",btn.mode,s.casts)
                assert(s.casts==4 and R.pack.legacy.load(R)[1].xp==4)
            end
            for k,v in pairs(R.failed) do log("broken",k,v) end
            assert(not next(R.failed))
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
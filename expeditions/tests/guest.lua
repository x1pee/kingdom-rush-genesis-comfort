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
            game:force_fps(30)
            key("f")
            for t=1,65 do
                for frame=1,30 do game:update(1/30) end
                if gui.mode=="NOTIFICATION" then key("escape") end
                if gui.mode=="IDLE" and gui.q_is_hero_active_idx({},3) then log("third",t,st.wave_group_number) break end
                if st.lives<1 then break end
            end
            for t=1,30 do
              if st.wave_group_number==0 and gui.mode=="IDLE" then key("f") end
              for i=1,30 do game:update(1/30) end
            end
            log("wave",st.wave_group_number,gui.mode)
            assert(st.wave_group_number>0 and gui.mode=="IDLE")
            local guest=assert(gui.window:ci("hero_portrait_101"))
            local third=assert(guest.hero_entity)
            local x,y=gui:g2s(gui.window:ci("hero_portrait_1").hero_entity.pos)
            key("q")
            assert(gui.mode=="POWER_1")
            click(x,y,1)
            for i=1,70 do game:update(1/30) end
            local function select_third()
                key("3")
                log("third",gui.mode,gui.selected_entity==third)
                assert(gui.mode=="RALLY_HERO" and gui.selected_entity==third)
            end
            select_third()
            click(x,y,2)
            assert(gui.selected_entity==third)
            key("3") assert(gui.mode=="IDLE")
            key("4") assert(gui.mode=="RALLY_RE")
            key("4") assert(gui.mode=="IDLE")
            for _,k in ipairs({"w","e"}) do
               key(k) assert(gui.mode:match("^POWER_"))
               select_third()
               key("3") assert(gui.mode=="IDLE")
            end
            -- Simulate two late mod portraits and an extended spell bar. Keep
            -- native tests above separate from these stand-in click handlers.
            local window=gui.window
            local lookup=window.ci
            local down=love.keyboard.isDown
            local alt=false
            love.keyboard.isDown=function(k,...)
                if k=="lalt" then return alt end
                return down(k,...)
            end
            local received
            local additions={}
            local function button(id,hero)
                return {id=id,hero_entity=hero,on_click=function() received=id end}
            end
            for i=4,5 do
                local id="hero_portrait_"..i
                additions[id]=button(id,{hero=true,id=10000+i})
            end
            for i=4,12 do
                local id="power_button_"..i
                additions[id]=button(id)
            end
            function window:ci(id,...)
                return additions[id] or lookup(self,id,...)
            end
            for i=4,5 do
                key(tostring(i))
                assert(received=="hero_portrait_"..i,"hero "..i)
            end
            key("6") assert(gui.mode=="RALLY_RE")
            key("6") assert(gui.mode=="IDLE")
            local numbers="1234567890-="
            alt=true
            for i=4,12 do
                key(numbers:sub(i,i))
                assert(received=="power_button_"..i,"power "..i)
            end
            log("extended controls","5 portraits","12 powers","summons 6")
            love.keyboard.isDown=down
            window.ci=lookup
            key("w") key("c") assert(R.ui.open)
            key("4") assert(R.pet and R.pet.e and not R.ui.open)
            for i=1,30 do game:update(1/30) end
            key("r") assert(R.pet.ready>R.time)
            key("c") key("1") assert(R.ui.points==0 and #R.ui.taken==1)
            key("t") assert(R.pet.selected)
            select_third()
            assert(not R.pet.selected)
            -- Controlled wounds only in the throwaway QA identity. Measure
            -- recovery credited by the mod separately from native healing.
            local units={window:ci("hero_portrait_1").hero_entity,
                         window:ci("hero_portrait_2").hero_entity,third,R.pet.e}
            local before={}
            for i,unit in ipairs(units) do
                local rate,_,total=R.heroes.recovery(unit)
                assert(rate and rate>0,"missing recovery "..i)
                before[i]=total
                unit.health.hp=math.max(1,unit.health.hp-25)
            end
            for i=1,84 do game:update(1/30) end
            for i,unit in ipairs(units) do
                local rate,active,total=R.heroes.recovery(unit)
                log("recovery",i,rate,active,total and total-before[i])
                assert(total and total>before[i],"no healing "..i)
            end
            nextstep=love.timer.getTime()-start+.6
        elseif step==2 then
            assert(not next(R.failed))
            assert(gui.window:ci("hero_portrait_101").comfort_number==3)
            log("OK",st.level_idx,st.level_difficulty,#R.pack.company.roster,"cast and perk",#R.ui.taken)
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

local R={pack={},failed={},version="0.7.0"}
local scene=love.filesystem.isFile("Expeditions.txt") and love.filesystem.read("Expeditions.txt") or ""
R.mission=scene:find("siege",1,true)~=nil
R.pass=scene:find("frontierpass",1,true)~=nil
R.frontier=scene:find("frontier",1,true)~=nil
function R.log(s) print("[Expedition] "..tostring(s)) end
local function call(name,fn,...)
    if R.failed[name] or not fn then return end
    local ok,res=pcall(fn,...)
    if ok then return res end
    R.failed[name]=tostring(res)
    if (name=="company.tick" or name=="company.draw") and R.pack.company then R.pack.company.restore(R) end
    R.log(name.." ERROR "..tostring(res))
end
-- @MODULES@
local parts={"levels","roads","land","heroes","arsenal","company","fieldworks","talents","banners","career","workshop","roster","spells","grimoire","legacy","ui"}
local function setup(game)
    R.game=game
    for _,k in ipairs(parts) do
        local m=R.pack[k]
        if m then call(k..".install",m.install,R) end
    end
end
local function start(game)
    local gui,st=game.game_gui,game.store
    R.time,R.battle=st.tick_ts,st
    for k in pairs(R.failed) do
        if not k:match("%.install$") then R.failed[k]=nil end
    end
    R.pet=nil
    R.heroes=R.pack.heroes
    R.healing_factor=nil
    for _,k in ipairs(parts) do
        local m=R.pack[k]
        if m then call(k..".start",m.start,R,game) end
    end
    local win=gui.window
    if not win._expedition then
        win._expedition=true
        local draw=win.draw_child
        function win:draw_child(child,...)
            if child==gui.layer_gui and R.battle==game.store then
                local g=love.graphics
                g.push("all") g.origin() g.setShader()
                for _,k in ipairs({"arsenal","fieldworks","company","talents","spells","banners"}) do
                    local m=R.pack[k]
                    if m then call(k..".draw",m.draw,R,game) end
                end
                g.pop()
            end
            return draw(self,child,...)
        end
        local hud=gui.layer_gui
        local base=hud._draw_children
        function hud:_draw_children(...)
            base(self,...)
            local ui=R.pack.ui
            if ui and R.battle==game.store and not gui.gui_hud_hidden and not game.store.paused then
                local g=love.graphics
                g.push("all") g.origin() g.setShader()
                call("ui.draw",ui.draw,R,game)
                g.pop()
            end
        end
    end
    if not gui._expedition then
        gui._expedition=true
        local update,kp,press,release=gui.update,gui.keypressed,gui.mousepressed,gui.mousereleased
        function gui:update(...)
            update(self,...)
            local s=game.store
            if not s or R.battle~=s or s.paused then return end
            local dt=math.max(0,math.min(.25,s.tick_ts-R.time))
            R.time=s.tick_ts
            for _,k in ipairs(parts) do
                local m=R.pack[k]
                if m and m.tick then call(k..".tick",m.tick,R,game,dt) end
            end
        end
        function gui:keypressed(key,rep,...)
            if R.pack.ui and call("ui.key",R.pack.ui.key,R,game,key,rep) then return true end
            return kp(self,key,rep,...)
        end
        function gui:mousepressed(x,y,b,touch,...)
            if not touch and R.pack.ui and call("ui.press",R.pack.ui.press,R,game,x,y,b) then
                R.buttons[b]=true
                return
            end
            if b==1 and R.battle==game.store then
                call("legacy.aim",R.pack.legacy.aim,R,game,x,y)
            end
            return press(self,x,y,b,touch,...)
        end
        function gui:mousereleased(x,y,b,touch,...)
            if R.buttons[b] then R.buttons[b]=nil return end
            return release(self,x,y,b,touch,...)
        end
    end
    R.buttons={}
    R.log("stage "..st.level_idx.." / "..st.wave_group_total)
end
mod.expedition=R

-- Keep four entries in the native power room. The fourth action uses
-- the engine's existing point-selection state only while it is armed.
local M={}
local function copy(t,seen)
    if type(t)~="table" then return t end
    seen=seen or {}
    if seen[t] then return seen[t] end
    local out={}
    seen[t]=out
    for k,v in pairs(t) do out[k]=copy(v,seen) end
    return setmetatable(out,getmetatable(t))
end
local function normal(st)
    return st and st.level_mode==(GAME_MODE_CAMPAIGN or 1)
        and not (st.level and st.level.no_powers)
end
local function expand(node,room,st)
    if not (node and node.children) then return end
    local list=node.children
    if room and node.id=="group_power_selected" or not room and node.id=="powers_view" then
        local prefix=room and "button_selected_power_0" or "power_button_"
        local a,b,c
        for _,view in ipairs(list) do
            if view.id==prefix.."4" then return true end
            if view.id==prefix.."1" then a=view
            elseif view.id==prefix.."2" then b=view
            elseif view.id==prefix.."3" then c=view end
        end
        if not (a and b and c and c.pos) then return end
        local d=copy(c)
        d.id=prefix.."4"
        if room then
            if math.abs(a.pos.y-c.pos.y)>30 then
                -- Desktop: two aligned rows inside the equipped-spell frame.
                c.pos.x,d.pos.x=a.pos.x,b.pos.x
            else
                local mid=b.pos.x
                for i,v in ipairs({a,b,c,d}) do
                    v.pos.x=mid+(i-2.5)*94
                    v.scale=v.scale or {x=1,y=1}
                    v.scale.x,v.scale.y=v.scale.x*.86,v.scale.y*.86
                end
            end
        else
            if not normal(st) or not (st.selected_powers and st.selected_powers[4]) then return end
            d.power_id=4
            d.pos.x=c.pos.x+(c.pos.x-b.pos.x)
        end
        list[#list+1]=d
        return true
    end
    for _,v in ipairs(list) do if expand(v,room,st) then return true end end
end
M.expand=expand
function M.install(R)
    local k=package.loaded["klove.kui_db"]
    local cfg=package.loaded.game_settings
    if not (k and k.get_table and cfg) or k.get_table==M.read then return end
    local get=k.get_table
    M.read=function(self,name,...)
        local def=get(self,name,...)
        if type(name)=="string" and type(def)=="table" then
            if name=="group_selected_towers_desktop" or name=="group_selected_towers" or name=="room_tower" or name=="screen_map" then
                if expand(def,true) and cfg.number_of_powers==3 then cfg.number_of_powers=4 end
            elseif name=="game_gui" then
                expand(def,false,R.game.store)
            end
        end
        return def
    end
    k.get_table=M.read
end
function M.start(R,game)
    local st,g=game.store,game.game_gui
    g._releaseFourth=nil
    local w=g.window
    if not (normal(st) and st.selected_powers and st.selected_powers[4] and w and w.ci) then return end
    local b,c=w:ci("power_button_4"),w:ci("power_button_3")
    if not b or not c or w._comfortFour then return end
    w._comfortFour=true
    local ci=w.ci
    local choosing,armed=false,false
    local function active()
        return armed and (choosing or g.mode==GUI_MODE_POWER_3)
    end
    function w:ci(name,...)
        if name=="power_button_3" and active() then return b end
        return ci(self,name,...)
    end
    if b.set_power and not b.power_name then b:set_power(4) end
    b.selected_gui_mode=GUI_MODE_POWER_3
    -- User powers are name-driven. Only three native targeting states
    -- exist. Keep button 4's own icon, XP, cooldown and selection payload.
    local previous=c.toggle_selection
    function c:toggle_selection(...)
        if active() then g.c_deselect() end
        armed=false
        return previous(self,...)
    end
    function b:toggle_selection()
        if self.hidden or self:is_disabled() or self.mode=="cooldown" then return end
        if active() then
            g.c_deselect()
            armed=false
            return
        end
        g.c_deselect()
        choosing,armed=true,true
        local ok,err=pcall(g.c_select_power,{power_id=3,from_mouse=true},3)
        choosing=false
        if not ok or g.mode~=GUI_MODE_POWER_3 then armed=false end
        if not ok then R.pack.trace.event(R,nil,"fourth-power-error",nil,tostring(err)) end
    end
    local mode=g.set_mode
    if not g._fourthMode then
        g._fourthMode=true
        function g:set_mode(which,...)
            if self._releaseFourth and which~=GUI_MODE_POWER_3 then self._releaseFourth() end
            return mode(self,which,...)
        end
    end
    g._releaseFourth=function() if not choosing then armed=false end end
    local label=b:ci("input_text")
    if label then label.hidden=true end
    if b.mode=="locked" and b.can_be_unlocked~=false and not c.hidden
        and not (st.level and st.level.locked_powers and st.level.locked_powers[4]) then
        b:set_mode("unlocked")
    end
    R.pack.trace.event(R,nil,"fourth-power",nil,tostring(b.power_name))
end
return M

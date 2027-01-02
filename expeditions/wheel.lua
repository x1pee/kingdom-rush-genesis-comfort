-- Use the game's own buy confirmation, rank lights, tooltip, gold and sale ledger.
local M={}
local function prices(R)
    R.shopCheck=0
    R.pack.discount.tick(R,R.battle)
end
function M.attach(R,e)
    local t=e.tower
    local spec=t and t.level==4 and R.pack.fourth.spec[t.type]
    if not spec or not e.powers then return end
    local p=e.powers.skill_d
    if not p then
        p={level=0,max_level=3,price={unpack(spec.cost)},changed=false,_comfort=true}
        e.powers.skill_d=p
    end
    if p._comfort then
        e._fourth=p.level>0 and p.level or nil
        p.changed=false
    end
end
local function decorate(R,btn)
    local item=btn.item
    if not item or not item._crest then return end
    local icon=btn.button
    if not icon or not icon.draw or icon._comfortIcon then return end
    local draw=icon.draw
    icon._comfortIcon=true
    function icon:draw(...)
        draw(self,...)
        if self.hidden or not self.size then return end
        local g=love.graphics
        g.push("all")
        g.setShader()
        local p=btn.entity and btn.entity.powers and btn.entity.powers.skill_d
        local price=p and p.price[p.level+1]
        local grey=btn.click_disabled or btn._disabled or self.disabled==true
            or price and R.battle and R.battle.player_gold<price
            or type(self.image_name)=="string" and self.image_name:find("_disabled",1,true)
        local ok,err=pcall(R.pack.crests.draw,g,item._crest,self.size.x*.5,self.size.y*.5,
            math.min(self.size.x,self.size.y),grey)
        g.pop()
        if not ok and not R.failed.crest then R.failed.crest=tostring(err) R.log(err) end
    end
end
local function labels(R,kind,config)
    local s=R.pack.fourth.spec[kind]
    local key="GENESIS_"..kind:upper().."_D_"
    local loc=package.loaded.i18n
    local msgs=loc and loc.msgs
    local tips={}
    for i=1,3 do
        local name,desc=key..i.."_NAME",key..i.."_DESCRIPTION"
        if msgs then
            for lang,m in pairs(msgs) do
                if type(m)=="table" then
                    m[name]=(lang=="ru" and s.ru or s.en).." "..({"I","II","III"})[i]
                    m[desc]=(lang=="ru" and s.desc or s.english)[i]
                    m[key.."NOTE"]=""
                end
            end
        end
        tips[i]={tt_title=name,tt_desc=desc}
    end
    config.tt_list=tips
    config.tt_phrase=key.."NOTE"
end
function M.menu(R,menus,layout)
    if not menus then return end
    local places=layout and layout.tower_menu_button_places
    for kind in pairs(R.pack.fourth.spec) do
        local list=menus[kind] and menus[kind][4]
        if list and list[1] and list[1].action=="upgrade_power" then
            local prior,mode,sell
            for _,item in ipairs(list) do
                if item.action_arg=="skill_d" then prior=item end
                if item.action=="tw_change_mode" then mode=item end
                if item.action=="tw_sell" then sell=item end
            end
            if prior then
                if prior._crest then labels(R,kind,prior) end
            elseif not mode or places then
                if mode then
                    -- Split the bottom pair on wheels that already use the left notch.
                    local base=places[9]
                    for i,x in ipairs({-33,33}) do
                        local id=19+i
                        if not places[id] then
                            places[id]=require("klua.vector").v(x,base.y+5)
                            local hit=layout.tower_menu_buttons_hit_rect_factors
                            if hit then hit[id]=hit[i==1 and 13 or 9] end
                        end
                    end
                    mode.place=20
                    if sell then sell.place=21 end
                end
                local d={place=13,action="upgrade_power",action_arg="skill_d",_crest=kind,
                    image=list[1].image,check=list[1].check,halo=list[1].halo,sounds=list[1].sounds}
                labels(R,kind,d)
                list[#list+1]=d
            end
        end
    end
end
function M.start(R,game)
    local g=game.game_gui
    local menus=package.loaded["data.tower_menus_data"] or g.tower_menus
    local layout=package.loaded["data.game_gui_data"] or g.game_gui_data
    local btn=rawget(_G,"TowerMenuButton")
    if not (btn and btn.initialize and menus) then return end
    local menu=rawget(_G,"TowerMenu")
    if menu and menu.show and not menu._comfortShow then
        local native=menu.show
        menu._comfortShow=true
        function menu:show(e,...)
            if type(e)=="table" and e.tower then M.attach(R,e) end
            if R.battle then prices(R) end
            return native(self,e,...)
        end
    end
    if not btn._comfortWheel then
        local init,confirm=btn.initialize,btn.confirm
        btn._comfortWheel=true
        function btn:initialize(...)
            init(self,...)
            decorate(R,self)
        end
        function btn:confirm(...)
            if not (self.item and self.item._crest) then return confirm(self,...) end
            local e=self.entity
            if not e or R.battle.entities[e.id]~=e or e.tower.sell or e.pending_removal then return end
            prices(R)
            local p=e.powers.skill_d
            if not p or not p._comfort or p.level>=3 or R.battle.player_gold<p.price[p.level+1] then return end
            local old=p.level
            local result=confirm(self,...)
            if p.level~=old then
                M.attach(R,e)
                prices(R)
                R.pack.trace.event(R,e,"fourth-upgrade",nil,e.tower.type.." rank="..p.level)
            end
            return result
        end
    end
    M.menu(R,menus,layout)
    if g.tower_menus and g.tower_menus~=menus then M.menu(R,g.tower_menus,layout) end
    prices(R)
end
return M

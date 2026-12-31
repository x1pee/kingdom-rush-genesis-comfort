-- Technical playthrough, in a disposable profile only. No extra gold, lives,
-- ranks, damage, invulnerability, fabricated results or manual wave completion.
local function log(...)
    local f=assert(io.open("@OUT@", "a"))
    for i=1,select("#",...) do f:write(tostring(select(i,...))," ") end
    f:write("\n") f:close()
end
local id="@RUN@"
local confirmed
local spear=id:match("Spear")
love.errhand=function(s) log("ERROR",s,debug.traceback()) os.exit(2) end
local mod=require("GenesisComfort")
local base=mod.init
local function key(k) love.keypressed(k,k,false) love.keyreleased(k,k) end
local function click(x,y,b)
    love.mouse.getPosition=function() return x,y end
    love.mouse.getX=function() return x end
    love.mouse.getY=function() return y end
    if love.mousemoved then love.mousemoved(x,y,0,0,false) end
    love.mousepressed(x,y,b,false) love.mousereleased(x,y,b,false)
end
local function dist(p,q) return (p.x-q.x)^2+((p.y-q.y)/.76)^2 end
local function plan(st)
    local P=require("path_db")
    local sites={}
    for _,e in pairs(st.entities) do
        if e.tower and e.tower.type=="holder" and e.tower.holder_id then
            local site={pos=e.pos,hid=e.tower.holder_id,weight=0,hits={}}
            for i,path in pairs(P.paths) do
                local lane=path[1]
                if lane then
                    for j=4,#lane-3,3 do
                        local n=lane[j]
                        if n.x and dist(n,e.pos)<154^2 and P:is_node_valid(i,j) then
                            local amount=1+(j/#lane)^2*1.1
                            site.hits[i]=(site.hits[i] or 0)+amount
                            site.weight=site.weight+amount
                        end
                    end
                end
            end
            sites[#sites+1]=site
        end
    end
    table.sort(sites,function(a,b) return tostring(a.hid)<tostring(b.hid) end)
    local function kind(name)
        if type(name)~="string" then return "" end
        return (name:gsub("^tower_build_",""):gsub("^tower_",""):gsub("_lvl%d+.*$",""))
    end
    local blocked={}
    for _,v in pairs(st.level.locked_towers or {}) do blocked[kind(v)]=true end
    local hasMagic,hasArcher=false,false
    for _,entry in pairs(st.level.available_towers or st.selected_towers) do
        local v=kind(entry)
        if not blocked[v] then
            if v=="wizard" then hasMagic=true end
            if v=="archers" then hasArcher=true end
        end
    end
    log("deck",hasMagic,hasArcher,blocked.wizard,blocked.archers)
    local ranked,covered={},{}
    while #sites>0 do
        local first,score=1,-1
        for i,v in ipairs(sites) do
            local sum=0
            for lane,hits in pairs(v.hits) do sum=sum+hits/(1+(covered[lane] or 0)*.05) end
            for _,b in ipairs(ranked) do if dist(v.pos,b.pos)<145^2 then sum=sum*.86 end end
            if sum>score then first,score=i,sum end
        end
        local next=table.remove(sites,first)
        next.kind=hasMagic and (not hasArcher or (#ranked+1)%5~=0) and "wizard" or hasArcher and "archers" or nil
        if spear and hasArcher and #ranked%3~=2 then next.kind="archers" end
        ranked[#ranked+1]=next
        for lane,c in pairs(next.hits) do covered[lane]=(covered[lane] or 0)+c end
    end
    return ranked
end
local function purchase(st,sites)
    local E=require("entity_db")
    local byid={}
    for _,v in pairs(st.entities) do if v.tower and v.tower.holder_id then byid[v.tower.holder_id]=v end end
    local maxTier=math.min(4,st.level.max_upgrade_level or 4)
    local best,candidate,upgrade=1e9
    for i,site in ipairs(sites) do
        local e=byid[site.hid]
        if e and not e.pending_removal and not e.tower.upgrade_to and not e.template_name:match("^tower_build_") then
            local current=e.tower.type=="holder" and 0 or e.tower.level
            local kind=site.kind
            local lvl=(current or 0)+1
            if kind and lvl<=maxTier and (current==0 or e.tower.type==kind) then
                local template=E:get_template("tower_"..kind.."_lvl"..lvl)
                local cost=template and template.tower.price
                local priority=i+({0,2.4,5.6,10.5})[lvl]
                if cost and cost<=st.player_gold and priority<best then
                    best,candidate,upgrade=priority,e,current==0 and "tower_build_"..kind or template.template_name
                    if current~=0 then upgrade="tower_"..kind.."_lvl"..lvl end
                end
            end
        end
    end
    if candidate then candidate.tower.upgrade_to=upgrade end
end
local desired={"arsenal_coil_1","arsenal_coil_2","arsenal_coil_3","contract_gale_2","arsenal_lance_1","arsenal_lance_2","arsenal_lance_3","talent_keep_1","talent_keep_2"}
if spear then desired={"arsenal_swifts_1","arsenal_swifts_2","arsenal_swifts_3","arsenal_coil_1","arsenal_coil_2","arsenal_coil_3","contract_gale_2","talent_keep_1"} end
local function card(R,game)
    if R.ui.points<1 then return end
    local options={}
    for _,k in ipairs({"company","arsenal","talents"}) do
        for _,offer in ipairs(R.pack[k].offers(R,game)) do options[offer.id]=offer end
    end
    for _,k in ipairs(desired) do
        if options[k] and options[k].take() then R.ui.points=R.ui.points-1 return end
    end
end
local function deploy(R,stage,goal)
    local f=R.field
    if not f or not goal then return end
    for _,k in ipairs({"b","v"}) do
        local tower=f[k]
        if tower.ready<=R.time and (not tower.p or dist(tower.p,goal)>(tower.r*.83)^2) then
            for i=1,16 do
                local angle=(k=="b" and 0 or math.pi)+i*.7854
                local offset=i<=8 and 65 or 102
                local p={x=goal.x+math.cos(angle)*offset, y=goal.y+math.sin(angle)*offset*.76}
                local sx,sy=R.game.game_gui:g2s(p)
                if sx>75 and sy>110 and sx<R.game.screen_w-85 and sy<R.game.screen_h-140 and R.pack.fieldworks.place(R,k,p) then break end
            end
        end
    end
end
local function orders(R,game,t)
    local s=game.store
    local P=require("path_db")
    local closest,score,foes=nil,1e9,0
    local heavy
    for _,v in pairs(s.entities) do
        if v.enemy and v.health and not v.health.dead and v.health.hp>0 and v.nav_path then
            local n=v.nav_path
            if n.pi and n.ni and P:is_node_valid(n.pi,n.ni) then
                local left=P:nodes_to_goal(n.pi,n.spi or 1,n.ni)
                foes=foes+1
                if id:match("Burst") and not v.health.ignore_damage and v.health.hp_max>=6000 and
                    (not heavy or v.health.hp>heavy.health.hp) then heavy=v end
                if left<score then score=left closest=v end
            end
        end
    end
    if not closest then return end
    if id:match("Trace") and s.wave_group_number>=s.wave_group_total-2 and t%5==0 then
        local detail={}
        for _,v in pairs(s.entities) do
            if (v.enemy or v.hero) and v.health and v.pos and v.health.hp>0 and (v.hero or v.health.hp_max>1800) then
                local h=v.health
                detail[#detail+1]=string.format("%s=%d/%d,%d,%d,%d,%d",v.template_name,h.hp,h.hp_max,(h.armor or 0)*100,(h.magic_armor or 0)*100,v.pos.x,v.pos.y)
            end
        end
        log("TACTIC",t,s.lives,foes,R.field.b.shots,R.field.v.shots,table.concat(detail," "))
    end
    local goal=closest.pos
    local n=closest.nav_path
    local lane=P.paths[n.pi] and P.paths[n.pi][n.spi or 1]
    if lane and score>18 then goal=lane[n.ni+14] or goal end
    deploy(R,s,heavy and heavy.pos or goal)
    if id:match("Focus") and R.field and (heavy or score<48 or foes>=5 or closest.health.hp_max>=1400) then
        for _,k in ipairs({"v","b"}) do
            local tower=R.field[k]
            local hold=id:match("Burst") and k=="b" and s.wave_group_number==s.wave_group_total and not heavy
            if not hold and tower.master and (tower.cool or 0)<=R.time and R.pack.fieldworks.special(R,k,k=="b" and heavy~=nil) then
                tower.casts=(tower.casts or 0)+1
            end
        end
    end
    if R.pet and R.pet.e and R.pet.ready<=s.tick_ts then R.pack.company.cast(R) end
    if t<0 or t%4~=0 then return end
    local p=heavy and heavy.pos or closest.pos
    local x,y=game.game_gui:g2s(p)
    if R.pet and R.pet.e then
        R.pet.selected=false
        if dist(R.pet.e.pos,p)>177^2 and score<55 then R.pack.company.move(R,p,false) end
    end
    if game.game_gui.mode:match("^POWER") then click(x,y,2) end
    if spear and game.game_gui.mode=="IDLE" and (score<58 or foes>4) and t%8==0 then
        for i=1,2 do
            local portrait=game.game_gui.window:ci("hero_portrait_"..i)
            local e=portrait and portrait.hero_entity
            if e and e.pos and e.health and not e.health.dead and dist(e.pos,p)>160^2 then
                key(tostring(i))
                if game.game_gui.mode==GUI_MODE_RALLY_HERO then
                    click(x,y,2)
                    if game.game_gui.mode==GUI_MODE_RALLY_HERO then key(tostring(i)) end
                end
            end
        end
    end
    if game.game_gui.mode=="IDLE" and (score<48 or foes>=8) then
        if id:match("Schools") and R.magic.ready<=R.time then R.pack.spells.cast(R,p) end
        for _,k in ipairs({"q","w","e"}) do
            key(k)
            if game.game_gui.mode:match("^POWER") then
                click(x,y,1)
                if game.game_gui.mode:match("^POWER") then click(x,y,2) end
            end
        end
    end
end
local function play(game,R,d)
    local st=game.store
    assert(st.level_difficulty==d and st.level_mode==GAME_MODE_CAMPAIGN)
    assert(R.pass==(id:match("frontierpass")~=nil))
    assert(R.frontier==(id:match("frontier")~=nil) and R.mission==(id:match("siege")~=nil))
    game:force_fps(30)
    local stage=st.level_idx
    if id:match("Schools") then
        assert(love.filesystem.getIdentity():match('^GenesisRQA_'))
        local p=R.schools.data
        for i=1,3 do p[i].xp=5 p[i].path=i==2 and 1 or 2 p[i].tier=2 end
        local book=R.magic.data
        book.pick=1 book[1]={xp=5,path=1,tier=2}
        assert(R.pack.spells.save(book))
        R.pack.spells.start(R)
    end
    local t0=love.timer.getTime()
    local prev,stuck,last=-1,0,0
    local used=0
    local sites,opened
    local slot=require("storage"):load_slot()
    log("BEGIN",stage,d,st.player_gold,st.lives,st.wave_group_total,#slot.levels,game.game_gui.mode)
    for t=1,1450 do
        for frame=1,30 do
            game:update(1/30)
            if type(st.game_outcome)=="table" and st.game_outcome.victory~=nil or st.lives<=0 then break end
        end
        if type(st.game_outcome)=="table" and st.game_outcome.victory~=nil or st.lives<=0 then break end
        if st.paused or last==st.tick_ts then stuck=stuck+1 else stuck=0 end
        last=st.tick_ts
        local gui=game.game_gui
        if gui.mode=="NOTIFICATION" and st.paused then
            key("escape")
            if gui.mode=="NOTIFICATION" then key("return") end
        end
        if stuck>3 then log("WAIT",gui.mode,st.paused,st.wave_group_number,st.tick_ts) break end
        if not sites and gui.mode=="IDLE" and t>=2 then
            sites=plan(st) opened=t
            log("sites",#sites,st.level.max_upgrade_level,table.concat(st.selected_towers,","))
            R.pack.company.hire(R,game,3)
            if R.pet then R.pet.selected=false end
        end
        if sites and not st.paused then
            local bought=false
            if R.field and R.pack.fieldworks.upgrade and st.wave_group_number>=4 then
                for _,k in ipairs({"v","b"}) do
                    if R.pack.fieldworks.upgrade(R,k) then bought=true used=used+1 break end
                end
            end
            if not bought and (not id:match("Focus") or st.wave_group_number<3 or used>=2 or not R.field) then purchase(st,sites) end
            if t%2==0 then card(R,game) end
            if st.wave_group_number==0 and t-opened>=math.min(30,#sites+4) then key("f") end
            if st.wave_group_number>0 then orders(R,game,t) end
        end
        if prev~=st.wave_group_number then
            prev=st.wave_group_number
            local built,maxed=0,0
            for _,e in pairs(st.entities) do if e.tower and e.tower.type~="holder" then built=built+1 maxed=math.max(maxed,e.tower.level or 0) end end
            log("W",d,prev,math.floor(st.tick_ts),st.lives,st.player_gold,built,maxed,gui.mode)
        end
        if t%100==0 then log("tick",t,gui.mode,st.wave_group_number,st.waves_finished) end
    end
    for i=1,18 do if not st.game_outcome then game:update(1/30) end end
    local saved=require("storage"):load_slot()
    for k,v in pairs(R.failed) do log("broken",k,v) end
    if R.field then log("abilities",R.field.b.shots,R.field.v.shots,used,R.field.b.casts or 0,R.field.v.casts or 0) end
    log("pressure",R.pressure,R.reinforced,R.schools and R.schools.casts,R.magic and R.magic.casts)
    local record=st.game_outcome
    local items={}
    if type(record)=="table" then
        for k,v in pairs(record) do if type(v)~="table" then items[#items+1]=tostring(k).."="..tostring(v) end end
        log("record",table.concat(items,","))
    end
    local valid=type(record)=="table" and record.victory and record.level_difficulty==d and record.level_idx==stage and st.lives>0 and not next(R.failed)
    if valid and R.pack.career and R.pet then
        local p=R.pack.career.load(R.career.profile.slot)
        local xp=p[R.pet.index].xp
        log("career",xp,R.career.finished)
        assert(R.career.finished and xp>=math.min(45,st.wave_group_total+2),"missing wave or victory XP")
    end
    if id:match("unlock") and valid then confirmed=stage end
    log("RESULT",stage,d,st.wave_group_number,st.wave_group_total,st.lives,valid and "WIN" or st.lives<=0 and "LOSS" or "CHECK",st.waves_finished,#saved.levels,math.floor(st.tick_ts),math.floor((love.timer.getTime()-t0)*100)/100)
end
function mod:init()
    if jit and jit.on then pcall(jit.on) end
    local oldprint=print
    print=function(s,...) if tostring(s):match("Expedition") and (tostring(s):match("ERROR") or tostring(s):match("stage ") or tostring(s):match("fallback")) then log(s) end return oldprint(s,...) end
    base(self)
    local game=require("game")
    local R=mod.expedition
    local present=love.graphics.present
    local ready,done,after,requested
    local lastEvent=0
    local clock=love.timer.getTime()
    local lastName=""
    local lastSkip=0
    log("loaded")
    love.graphics.present=function(...)
        local gui=game and game.game_gui
        local director=require("director")
        local active=director.active_item
        local title="none"
        for k,v in pairs(package.loaded) do if v==active then title=k break end end
        local elapsed=love.timer.getTime()-clock
        if title~=lastName then log("scene",title,gui and gui.mode,elapsed) lastName=title end
        if active and active~=game and elapsed>4 and title:match("comic") and math.floor(elapsed)>lastSkip then
            lastSkip=math.floor(elapsed) key("space")
        end
        if not done and elapsed>80 then log("NO_BATTLE",title,gui and gui.mode) love.event.quit() end
        if not done and gui and game.store and R.battle==game.store and gui.mode then
            if not ready then ready=love.timer.getTime() end
            if love.timer.getTime()-ready>1.5 then
                done=true
                local ok,msg=xpcall(function()
                    local initial=game.store.level_difficulty
                    for d=initial,id:match("One") and initial or 1,-1 do
                        if d~=initial then game.store.level_difficulty=d game:restart() end
                        play(game,R,d)
                    end
                end,debug.traceback)
                if not ok then log('ERROR',msg) end
                if not confirmed then love.event.quit() end
                after=love.timer.getTime()
            end
        end
        if after and confirmed then
            local t=love.timer.getTime()-after
            if t>3 and not requested and title=="game" then
                requested=true
                log("GO",gui.mode,type(gui.c_go_to_map))
                gui.c_go_to_map()
            end
            if title~="game" and title~="screen_map" and t>lastEvent+1.5 then
                lastEvent=t
                key("space") key("return")
                if title:match("^screen_level") then click(1720,945,1) end
            end
            if (title=="screen_map" and t>10) or t>55 then
                local slot=require("storage"):load_slot()
                local entry=slot.levels[confirmed] or {}
                log("MAP",title,#slot.levels,entry.stars,entry[1] and type(entry[1]),slot.levels[confirmed+1]~=nil)
                for k,v in pairs(entry) do
                    if type(v)=='table' then for a,b in pairs(v) do log("stat",k,a,b) end else log("stat",k,v) end
                end
                if title~="screen_map" or not entry.stars or not entry[1] or not slot.levels[confirmed+1] then log("ERROR","map progress") end
                love.event.quit()
            end
        end
        return present(...)
    end
end
custom_script=mod
return mod
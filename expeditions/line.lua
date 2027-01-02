-- The primary opponent remains owned by the native knight controller.
-- The extra opponent uses the normal enemy blocker list, so it can also
-- attack the knight. Never lend a blocker to flying or unblockable units.
local M={}
local band=require("bit").band
local function release(e,f)
    local list=f.enemy and f.enemy.blockers
    if list then
        for i=#list,1,-1 do
            if list[i]==e.id then table.remove(list,i) end
        end
    end
end
local function alive(e)
    return e and e.pos and e.health and not e.pending_removal and not e.health.dead and e.health.hp>0
end
local function free(e)
    return alive(e) and not (e.unit and e.unit.is_stunned)
        and not e.in_cinematic and not (e.render and e.render.hidden)
end
local function blockable(f)
    local en=f.enemy
    local v=f.vis or {}
    return en and en.blockers and en.can_be_blocked~=false and en.max_blockers~=0
        and not f.health.ignore_damage and not f.health.invulnerable
        and band(v.flags or 0,F_FLYING or 0)==0 and band(v.flags or 0,F_CLIFF or 0)==0
        and band(v.bans or 0,F_BLOCK or 0)==0 and free(f)
end
local function gap(e,f)
    return (e.pos.x-f.pos.x)^2+((e.pos.y-f.pos.y)/.7)^2
end
local function knight(e,units)
    local t=e.soldier and units[e.soldier.tower_id]
    if not (t and t.tower and t.tower.type=="knights" and t.tower.level==4)
        and e.template_name~="soldier_knights_lvl4" then return end
    local u=e.powers and e.powers.ultimate
    local a=e.timed_attacks and e.timed_attacks.list and e.timed_attacks.list[2]
    -- Only a learned ultimate enables the second engagement.
    if not (u and (u.level or 0)>0) then return end
    if a then a.disabled,a.hp_trigger=true,-1 end
    local main=units[e.soldier.target_id]
    if not free(e) or not main or not main.enemy or not alive(main)
        or e.nav_rally and e.nav_rally.new or e.motion and e.motion.arrived==false
        or t and (t.pending_removal or t.tower.sell or t.tower.destroy)
        or gap(e,main)>64^2 then return end
    return main
end
function M.start(R)
    R.pairs2,R.nextPair={},0
    local U=package.loaded.utils
    if U and U.unblock_all and U.unblock_all~=M.clear then
        local native=U.unblock_all
        M.clear=function(st,f,...)
            if R.battle==st and f and f._secondKnight then
                local k=f._secondKnight
                release(k,f)
                f._secondKnight,R.pairs2[k]=nil,nil
            end
            return native(st,f,...)
        end
        U.unblock_all=M.clear
    end
end
function M.tick(R,st)
    local units=st.entities
    for e,f in pairs(R.pairs2) do
        if units[e.id]~=e or units[f.id]~=f or not knight(e,units) or not blockable(f)
            or e.soldier.target_id==f.id or gap(e,f)>48^2 or f.enemy.blockers[1]~=e.id then
            if e.soldier.target_id~=f.id then release(e,f) end
            R.pairs2[e],f._secondKnight=nil,nil
        end
    end
    if st.tick_ts<R.nextPair then return end
    R.nextPair=st.tick_ts+.08
    local knights,foes
    for _,e in pairs(units) do
        if e.soldier and not e.enemy and not R.pairs2[e] and knight(e,units) then
            knights=knights or {}
            knights[#knights+1]=e
        end
    end
    if not knights then return end
    foes={}
    for _,f in pairs(units) do
        if f.enemy and f.enemy.blockers and not next(f.enemy.blockers) and blockable(f) then
            foes[#foes+1]=f
        end
    end
    for _,e in ipairs(knights) do
        local best,dist=nil,35^2
        for _,f in ipairs(foes) do
            if f.id~=e.soldier.target_id and not next(f.enemy.blockers) then
                local d=gap(e,f)
                if d<dist and (not e.nav_grid or not R.pack.lane or R.pack.lane.clear(e,e.pos,f.pos)) then
                    best,dist=f,d
                end
            end
        end
        if best then
            best.enemy.blockers[1]=e.id
            R.pairs2[e],best._secondKnight=best,e
        end
    end
end
return M

-- Per-entity cast timing. Values are seconds removed from the original
-- windup, never from a previous frame. Do not edit the cooldown or its stamp.
local M={}
local min,max=math.min,math.max
local records=setmetatable({},{__mode="k"})
local sprites=setmetatable({},{__mode="k"})
-- Positive indices belong to attacks.list, negative to timed_attacks.list.
-- Only verified secondary attack slots. Some skills are passive, supplied by
-- independent soldiers or replace a projectile with no separate preparation.
M.towers={
    archers={[2]="a",[-2]="c"},ranger={[2]="a",[3]="b",[4]="c"},
    catapult={[2]="a",[-1]="c"},wizard={[2]="a",[3]="b",[4]="c"},
    forger={[-1]="a",[-2]="b",[-3]="c"},light_priestess={[-1]="a",[-2]="b",[-3]="c"},
    crossbows={[-1]="a",[-3]="c"},culverine={[-1]="a",[-2]="c"},
    alchemist={[-1]="a"},tree={[-1]="a",[-2]="b",[-3]="c"},sniper={[2]="b"}
}
local reductions={.10,.15,.20}
local times={"hit_time","cast_time","shoot_time","throw_time","decal_cast_time","casing_spawn_time","sound_time"}
local function tune(a,cut)
    if cut<=0 and not records[a] then return end
    local saved=records[a]
    if not saved then saved={} records[a]=saved end
    if saved.cut==cut and not a.changed then return end
    saved.cut=cut
    for _,key in ipairs(times) do
        local x=a[key]
        if type(x)=="number" and x>0 and x<=4 then
            local r=saved[key]
            if not r or math.abs(x-r.out)>1e-6 then r={base=x} saved[key]=r end
            r.out=max(min(r.base,1/30),r.base*(1-cut))
            a[key]=r.out
        end
    end
    -- Copy event arrays before editing. A second tower may share its template.
    for _,key in ipairs({"shoot_times","hit_times"}) do
        local xs=a[key]
        if type(xs)=="table" and #xs>0 then
            local r=saved[key]
            if not r or xs~=r.out then r={base=xs} saved[key]=r end
            local seq={}
            for i,t in ipairs(r.base) do seq[i]=type(t)=="number" and t*(1-cut) or t end
            r.out=seq a[key]=seq
        end
    end
end
local function matches(n,tag)
    return type(tag)=="string" and #tag>0 and tag~="idle" and tag~="run" and tag~="attack" and tag~="shoot"
        and (n==tag or n:sub(1,#tag+1)==tag.."_")
end
local function animation(sp,a)
    local n=sp.name
    if type(n)~="string" or type(sp.ts)~="number" or sp.loop or sp.loop_forced then return false end
    if matches(n,a.animation) or matches(n,a.animation_name) or matches(n,a.animation_in)
        or matches(n,a.animation_start) or matches(n,a.animation_out) then return true end
    if type(a.animations)=="table" then
        for _,name in pairs(a.animations) do if matches(n,name) then return true end end
    end
    return false
end
local function advance(sp,cut,now)
    local state=sprites[sp]
    if not state or state.name~=sp.name or math.abs(sp.ts-state.ts)>.00001 or now<state.last then
        state={name=sp.name,ts=sp.ts,last=sp.ts,cut=cut}
        sprites[sp]=state
    end
    if now<=state.last or now-sp.ts>4 then return end
    local dt=now-state.last
    state.last=now
    -- Use simulation time only. Once per sprite even if two slots share art.
    sp.ts=sp.ts-dt*state.cut/(1-state.cut)
    state.ts=sp.ts
end
local function apply(e,a,cut,now,hero)
    if type(a)~="table" or a.disabled or a.basic_attack or a.revive or a.teleport
        or a.ultimate or a.is_ultimate or a.animation=="ultimate" or a.animation=="ulti"
        or a.animation=="ult" or a.animation=="fated_survivor" then return end
    tune(a,cut)
    local list=e.render and e.render.sprites
    if not list or not (a.animation or a.animations or a.animation_name or a.animation_in
        or a.animation_start or a.animation_out) then return end
    for _,sp in pairs(list) do
        if type(sp)=="table" and animation(sp,a) and now>=sp.ts and now-sp.ts<4 then
            if cut>0 then advance(sp,cut,now) end
            if hero and now-sp.ts<2.2 then hero.casting=true end
        end
    end
end
function M.tower(e,now)
    local kind=e.tower.type or (e.template_name or ""):match("^tower_(.+)_lvl4$")
    local slots=M.towers[kind]
    if not slots then return end
    for i,slot in pairs(slots) do
        local power=e.powers["skill_"..slot]
        local level=power and power.level
        if type(level)=="number" and level>0 then
            local lane
            if i>0 then lane=e.attacks else lane=e.timed_attacks end
            local a=lane and lane.list and lane.list[math.abs(i)]
            apply(e,a,reductions[min(3,level)] or 0,now)
        end
    end
end
function M.hero(e,v,now)
    v.casting=false
    local cut=v.castCut or 0
    local timed=e.timed_attacks and e.timed_attacks.list
    if timed then
        for i=1,3 do
            local a=timed[i]
            if e.template_name=="hero_bolin" and i==1 and a and a.min_targets==1 and a.animation=="mortarskill" then
                -- Native code checks mortar before rifle. Save it for groups.
                a.min_targets=2
            end
            if not (e.template_name=="hero_gerald" and i==3 or e.template_name=="hero_bolin" and i==3) then
                apply(e,a,cut,now,v)
            end
        end
    end
    if e.melee and e.melee.attacks then
        for i=2,#e.melee.attacks do apply(e,e.melee.attacks[i],cut,now,v) end
    end
    if e.ranged and e.ranged.attacks then
        for i=2,#e.ranged.attacks do apply(e,e.ranged.attacks[i],cut,now,v) end
    end
    if e.template_name=="hero_osnir" then
        apply(e,e.antler_slam,cut,now,v)
        apply(e,e.stampede,cut,now,v)
    end
end
return M

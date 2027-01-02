"""Audit local HP tables and hostile sustain. Only --report writes an anonymous CSV."""
from pathlib import Path
import sys
import argparse

root = Path(__file__).resolve().parents[1]
sys.path.insert(0,str(root / "heroes"))
from lua_runtime import run

parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument("game",type=Path)
parser.add_argument("--report",type=Path)
args=parser.parse_args()
setup="""FPS=30 F_FRIEND=1 F_ENEMY=2
local stats=balance()
package.loaded["data.balance.balance"]=stats
package.loaded["klua.vector"]={v=function(x,y)return {x=x,y=y}end}
local R={pack={trace={event=function()end}},failed={},log=print}
"""
for module in ("service","recovery","tactics","panel"):
    setup+="R.pack."+module+"=(function()\n"+(root/(module+".lua")).read_text("utf8")+"\nend)()\n"

checks=r"""
local M,V,A=R.pack.recovery,R.pack.service,R.pack.tactics
local report={"Категория;Профиль;Сложность или уровень;ОЗ;Базовые ОЗ/с;После 5 с;Лимит лечения за жизнь;Макс. секунд среди 4 сценариев;Ранг;Базовый % ОЗ/с;После отдыха % ОЗ/с;Множитель урона;Возрождение, с;Бонус скорости %;Бонус дальности %;Снижение перезарядки %;Бонус регена %;Сокращение применения %;Скорость без рывка"}
local seq={}
local function add(kind,key,level,hp,rate,rest,budget,time,rank,damage,revive,v)
    local id=seq[key]
    if not id then
        seq[kind]=(seq[kind] or 0)+1
        id=string.format("%03d",seq[kind])
        seq[key]=id
    end
    report[#report+1]=table.concat({kind,id,level,hp,rate,rest,budget or "-",time or "-",rank or "-",
        string.format("%.4f",100*rate/hp),type(rest)=="number" and string.format("%.4f",100*rest/hp) or "-",
        damage or "-",revive or "-",v and v.haste*100 or "-",v and v.reach*100 or "-",v and v.hasteSkill*100 or "-",v and v.sustain*100 or "-",v and v.castCut*100 or "-",v and v.walk or "-"},";"):gsub("%.",",")
end
local function sorted(t)
    local keys={} for k in pairs(t) do keys[#keys+1]=k end
    table.sort(keys,function(a,b)return tostring(a)<tostring(b)end)
    return keys
end
local function world(e,tier)
    local st={entities={e},tick_ts=0,level_difficulty=tier}
    R.battle=st M.start(R) V.start(R,st)
    return st
end
local function advance(st,dt)
    st.tick_ts=st.tick_ts+dt
    M.tick(R,st,dt)
end
local units,hosts,tiers,fights,variants,ranks=0,0,0,0,0,0
local worst=0
local function readout(e,spec)
    local data=spec and (spec.ranged_attack or spec.basic_ranged or spec.basic_attack or spec.melee_attack or spec.basic_melee)
    local cd=type(data)=="table" and data.cooldown
    if type(cd)=="table" then cd=cd[1] end
    if type(cd)=="number" and cd>0 then
        e.melee={attacks={{cooldown=cd}}}
    end
    local actual=R.pack.panel.data(R,e)
    assert(actual.heal==M.rate(e),"incorrect HP/s")
    if e.melee then assert(actual.speed==1/cd) end
    assert(actual.armor==(e.health.armor or 0) and actual.magic==(e.health.magic_armor or 0))
end
local function friendly(path,name,level,hp,role,spec)
    local e={id=1,template_name=name=="ally" and path or name,health={hp=1,hp_max=hp},soldier={},unit={}}
    if role~="hero" then
        local a=spec.armor
        e.health.armor=type(a)=="table" and (a[level] or a[1]) or tonumber(a) or 0
        if spec.ranged_attack then e.ranged={attacks={}} end
    end
    if role=="hero" then
        e.hero={level=level,skills={}} e.unit.damage_factor=1
        e.motion={max_speed=spec and spec.speed}
        if stats.heroes[name] then e.health.dead_lifetime=stats.heroes[name].dead_lifetime end
    elseif path:match("^powers%.") then
        e.reinforcement={} e.level=level
    end
    local st=world(e,2)
    if path:match("^towers%.") then
        e.soldier.tower_id=2
        st.entities[2]={tower={type=path:match("^towers%.([^.]+)"),level=level}}
    end
    V.tick(R,st)
    advance(st,.01)
    readout(e,spec)
    local r=assert(M.rate(e),path)
    advance(st,5)
    local rest=M.rate(e)
    assert(r>0 and rest>=r and e.health.hp<=hp,path)
    if role=="hero" then
        assert(A.profile(e),path)
        local v=R.roster[e]
        local wall=name=="hero_malik"
        local prevHP,prevDMG,prevHeal,prevCut=0,0,0,-1
        local fifth,cure5
        local power=({hero_gerald=.09,hero_rhodes=.11,hero_connor=.08,hero_malik=.10,hero_oni=.07,hero_ignus=.08,hero_princess=.10})[name] or 0
        local cap=({hero_bolin={90,55},hero_illiana={67,43},hero_zefira={74,40},hero_myriath={69,47},hero_osnir={52,45},hero_ashbite={65,42},hero_drakkan={55,49},hero_faustus={59,36},hero_gerald={82,31},hero_rhodes={70,34},hero_malik={80,45},hero_connor={54,51},hero_oni={52,56},hero_ignus={59,45},hero_princess={64,42}})[name] or {56,35}
        for rank=0,10 do
            v.rank=rank V.tick(R,st)
            local target=math.floor(hp*(1+(wall and .45 or 0)+cap[1]/100)+.50000001)
            if rank>5 then target=math.ceil(fifth*1.56) end
            local actual=e.health.hp_max
            if rank>0 then
                assert(actual>=prevHP+math.floor(hp*.05),path.." weak health rank")
                assert(e.unit.damage_factor>=prevDMG*1.04,path.." weak damage rank")
            end
            local damage=e.unit.damage_factor
            assert(actual<=target and (rank~=5 or actual==target) and actual>prevHP and damage>prevDMG,path)
            if rank==5 then assert(math.abs(damage-(1+cap[2]/100)*(1+power))<.00001,path) end
            if wall then assert(e.health.dead_lifetime==14-rank,path) end
            e.health.hp=1
            M.start(R)
            advance(st,.01)
            local normal=M.rate(e)
            advance(st,5)
            local rested=M.rate(e)
            assert(normal>=r and rested>=normal and e.health.hp<=actual,path)
            assert(normal>=prevHeal and v.castCut>prevCut and v.castCut<=.440001,path.." healing or cast regression")
            if rank==5 then fifth,cure5=actual,normal end
            if rank==10 then
                assert(actual>=fifth*1.44 and normal>cure5,path.." final reserve")
                if wall then assert(normal>=7 and rested>=30) end
            end
            if spec and spec.speed and A.profile(e).reach then assert(e.motion.max_speed<=spec.speed) end
            prevHeal,prevCut=normal,v.castCut
            add("Герой",path,level,actual,normal,rested,nil,nil,rank,damage,e.health.dead_lifetime,v)
            prevHP,prevDMG=actual,damage
            ranks=ranks+1
        end
        variants=variants+1
    else
        add("Союзник",path,level,hp,r,rest)
        units=units+1
    end
end
local function enemy(key,hp,tier,armor,magic,spec)
    local sh=stats.enemies.orcs.orc_shaman.heal
    local heal=sh.heal_per_second_max[tier]*sh.duration
    local hit=math.max(1,math.ceil(hp*.015))
    local longest,budget,rate=0
    for _,count in ipairs({0,1,3,6}) do
        local e={id=1,enemy={},template_name=key,health={hp=hp,hp_max=hp,armor=armor,magic_armor=magic}}
        local st=world(e,tier)
        advance(st,.01)
        readout(e,spec)
        rate=M.rate(e)
        local allowance,burst,reserve=M.limits(e,tier)
        local varied={enemy={},template_name=key,health={hp=hp,hp_max=hp*2}}
        if hp==1 then
            -- A one-hit prop can never have a living wounded state.
            assert(rate==0 and M.rate(varied)==.1,key)
        else
            assert(rate==M.rate(varied),key.." lacks a stable recovery profile")
        end
        budget=allowance+reserve
        local limit=math.ceil((hp+budget)/((reserve>0 and .8 or 1)*hit))+2
        if spec.regeneration and spec.regeneration.health>0 then
            assert(rate>spec.regeneration.health/spec.regeneration.cooldown,key.." lost native trait")
        end
        local h=e.health
        for k=1,limit do
            if (k-1)%sh.cooldown==0 and h.hp<=hp*sh.max_target_hp then
                -- Assume a second healable ally is always present. All casts overlap.
                h.hp=math.min(hp,h.hp+count*heal)
            end
            st.damage_queue={{source_id=27,target_id=1,damage_applied=hit}}
            M.before_damage(R,st)
            h.hp=h.hp-hit
            if h.hp<=0 then longest=math.max(longest,k) break end
            V.damage(R,st)
            advance(st,1)
            local state=R.recovery[e]
            assert(h.hp<=hp and state.spent<=allowance+1e-6,key)
            assert((state.selfHealed or 0)<=reserve+.2*k*hit+1e-6,key)
        end
        assert(h.hp<=0,"infinite healing "..key.." tier "..tier)
        fights=fights+1
    end
    worst=math.max(worst,longest)
    add("Противник",key,tier,hp,rate,rate,budget,longest)
    tiers=tiers+1
end
local function at(x,i)
    if type(x)=="table" then return x[i] or x[2] or x[1] end
    return x
end
for _,family in ipairs(sorted(stats.enemies)) do
    local group=stats.enemies[family]
    if group.hp then group={[family]=group} end
    for _,name in ipairs(sorted(group)) do
        local spec=group[name]
        if type(spec)=="table" and spec.hp then
            hosts=hosts+1
            for i=1,4 do enemy(name,at(spec.hp,i),i,at(spec.armor,i),at(spec.magic_armor,i),spec) end
        end
    end
end
local guests={
    ["specials.heroes.hero_alleria"]="hero_stage_05_alleria",
    ["specials.heroes.hero_alleria_stage_22"]="hero_stage_22_alleria",
    ["specials.heroes.hero_alleria_stage_24"]="hero_stage_24_alleria",
    ["specials.heroes.hero_denas"]="hero_stage_18_denas",
    ["specials.stage_15.lord_blackburn"]="hero_stage_15_lord_blackburn"
}
local function scan(p,t)
    if p:match("%.stats$") or p:match("%.bottom_info_stats$") then return end
    local val=t.hp_max or t.hp
    if val then
        local name=p:match("^heroes%.(hero_%w+)$") or guests[p]
        if p:find("%.boss") or p:find("%.enemy$") or p:find("%.tutorial_bandit$") then
            for i=1,4 do enemy(p,at(val,i),i,at(t.armor,i),at(t.magic_armor,i),t) end
            hosts=hosts+1
        else
            local unit=p:match("reinforcements%.(.+)")
            local kind=unit and (unit=="soldier" and "soldier_reinforcement_base" or "soldier_reinforcement_special")
                or (p:match("knight_patrol") and "soldier_knight_patrol") or "ally"
            for i=1,type(val)=="table" and #val or 1 do
                friendly(p,name or kind,i,at(val,i),name and "hero" or "ally",t)
            end
        end
    end
    for _,key in ipairs(sorted(t)) do
        if type(t[key])=="table" and type(key)=="string" then scan(p.."."..key,t[key]) end
    end
end
for _,category in ipairs({"heroes","towers","specials","powers","kr1_mode"}) do scan(category,stats[category]) end
print("HP inventory",variants,"hero levels",ranks,"rank states",units,"ally variants",tiers,"hostile tiers",fights,"stress cases",worst,"max seconds")
assert(variants==157 and ranks==1727 and hosts==84 and tiers==336 and fights==1344 and units==69)
return table.concat(report,"\n")
"""
data=run(args.game,setup+checks,[("balance","kr6/data/balance/balance.lua")])
if args.report:
    args.report.write_text(data+"\n",encoding="utf-8-sig")

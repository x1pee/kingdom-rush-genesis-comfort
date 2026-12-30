"""Run spell branches in the local LuaJIT with deterministic isolated entities."""
from pathlib import Path
import sys
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'arsenal'))
from test_contracts import SETUP, run

stub=SETUP.split("local M=(function()")[0].replace('nav_rally={}', 'info={},nav_rally={}')
for key, path in [('arsenal','arsenal/module'),('fieldworks','fieldworks'),('career','career'),
                  ('spells','spells'),('grimoire','grimoire'),('legacy','legacy')]:
    stub+=f'R.pack.{key}=(function()\n'+(ROOT/(path+'.lua')).read_text('utf-8-sig')+'\nend)()\n'
script=r"""
local A,M,U=R.pack.arsenal,R.pack.spells,R.pack.grimoire
local files={}
love.filesystem={isFile=function(f) return files[f] end,read=function(f) return files[f] end,
    write=function(f,s) files[f]=s return true end}
package.loaded.storage={active_slot_idx=1}
A.install(R)
local st={level_idx=6,level_mode=1,entities={},damage_queue={}}
local game={store=st,game_gui={mode="IDLE"},simulation={
    queue_insert_entity=function(_,e) st.entities[e.id]=e end}}
R.game=game R.battle=st R.ui={}
local function tick(now)
    local dt=now-R.time
    R.time=now M.tick(R,game,dt)
end
local function runOne(i,path,tier)
    local p=M.load(R)
    p.pick=i p[i]={path=path,tier=tier,xp=5}
    assert(M.save(p))
    R.time=0 R.effects={} st.entities={} st.damage_queue={}
    local function entity(id,x,foe,hp)
        local e=make(id,x,foe,hp)
        st.entities[id]=e return e
    end
    local hero=entity(1,-15,false,100)
    hero.hero={}
    local friend=entity(2,70,false,75)
    local first=entity(3,10,true,180)
    for k=4,7 do entity(k,10+(k-3)*20,true,190) end
    local bad=entity(9,1,true,190)
    bad.health.ignore_damage=true
    M.start(R)
    assert(not M.cast(R,vec(-999,-999)))
    st.paused=true assert(not M.cast(R,vec(0,0))) st.paused=false
    assert(M.cast(R,vec(0,0)))
    local s=R.magic local c=s.active
    assert(c.path==path and c.tier==tier and not M.cast(R,vec(0,0)))
    if i==1 then
        assert(c.hits==4)
        if path==2 and tier==2 then first.health.dead=true end
        tick(1.05) tick(2.1) tick(3.15)
        assert(c.hits==({[0]=4,7,tier==2 and 6 or 5})[path])
        assert(c.healed==(path==1 and tier==2 and 54 or 0))
    elseif i==2 then
        assert(c.hits==5)
        first.health.hp=120 hero.health.hp=23
        if path==2 then first.health.dead=true end
        tick(3.1)
        if path==1 then assert(hero.health.hp==100) end
        if path==2 then assert(c.hits>=8) end
        hero.health.hp=15 tick(6.11)
        assert(hero.health.hp==(path==1 and tier==2 and 100 or 15))
        assert(c.count==(tier==2 and 2 or 1))
    elseif i==3 then
        assert(c.healed==44)
        if path==1 then
            hero.pos.x=-30 tick(2.1)
            assert(c.p.x==(tier==2 and 70 or -30))
        else
            hero.health.hp=200 friend.health.hp=200 tick(2.1)
            assert(c.hits==(path==2 and (tier==2 and 11 or 8) or 6))
        end
        tick(4.21) tick(6.22) assert(c.count==4)
    else
        local x,y=c.guards[1],c.guards[2]
        assert(x.reinforcement.squad_id==y.reinforcement.squad_id)
        x.health.hp=50 tick(2.05)
        if path==2 then assert(c.hits==(tier==2 and 6 or 2)) end
        if path==1 then
            assert(x.health.hp==66)
            y.health.dead=true tick(2.15)
            assert(x.health.hp==(tier==2 and 150 or 66))
            assert(s.ready==(tier==2 and 29 or 37))
        end
    end
    for _,q in ipairs(st.damage_queue) do
        assert(q.value>0 and q.target_id~=bad.id and st.entities[q.target_id].enemy)
    end
    tick(20) assert(s.active==nil)
end
for i=1,4 do
    runOne(i,0,0)
    for branch=1,2 do for rank=1,2 do runOne(i,branch,rank) end end
end
package.loaded.storage.active_slot_idx=2
local p=M.load(R)
assert(p.pick==0)
local v={deck=p,k=1}
U.action(R,v,"equip")
U.action(R,v,"r11")
assert(p[1].tier==0 and v.info)
p[1].xp=2 U.action(R,v,"r11") assert(p[1].tier==1)
U.action(R,v,"r12") assert(p[1].tier==1)
p[1].xp=5 U.action(R,v,"r12") assert(p[1].tier==2)
U.action(R,v,"reset") assert(p[1].tier==0 and p[1].xp==5)
files["Spellbook-2-"..(p.seq%2)..".txt"]="incomplete"
assert(M.load(R)[1].tier==2)
local L=R.pack.legacy
local s=L.load(R)
local ui={schools=s,k=5}
s[1].xp=2
U.action(R,ui,"r21") assert(L.load(R)[1].path==2)
U.action(R,ui,"r22") assert(L.load(R)[1].tier==1)
s[1].xp=5 U.action(R,ui,"r22")
assert(L.load(R)[1].tier==2)
U.action(R,ui,"reset") assert(L.load(R)[1].tier==0 and L.load(R)[1].xp==5)
assert(M.load(R).pick==1 and M.load(R)[1].tier==2)
local total=0
local function sample(i,path,tier,variant)
    R.time=0 R.effects={} st.entities={} st.damage_queue={}
    local function entity(id,x,foe,hp)
        local e=make(id,x,foe,hp)
        st.entities[id]=e return e
    end
    local h=entity(1,-15,false,50) h.hero={}
    for j=2,5 do entity(j,-10+j,false,45+j).soldier.target_id=6 end
    for j=6,11 do entity(j,(j-6)*14,true,160-(j-6)*25) end
    local bad=entity(12,1,true,190) bad.health.ignore_damage=true
    L.start(R)
    local c={pos=vec(0,0),id=i,path=path,tier=tier,card=L.book[i],hits=0,healed=0}
    if variant==2 then
        for j=6,11 do st.entities[j].pos.x=225 end
    elseif variant==3 then
        for j=7,11 do st.entities[j].pos.x=225 end
    end
    L.apply(R,c)
    for j=1,5 do st.entities[j].health.hp=10 end
    if variant==1 then
        for _,id in ipairs({6,11}) do st.entities[id].health.hp=0 st.entities[id].health.dead=true end
    else st.entities[6].health.hp=15 end
    for t=1,8 do
        R.time=t
        if t==6 then h.health.hp=10 end
        L.tick(R,game,1)
    end
    assert(#R.schools.pending==0)
    local damage=0
    for _,d in ipairs(st.damage_queue) do
        assert(d.target_id>=6 and d.target_id<=11 and d.value>0)
        damage=damage+d.value
    end
    assert(R.schools.casts==0)
    return damage+c.healed
end
for i=1,12 do
    for path=1,2 do
        local low,high,changed=0,0,false
        for variant=0,3 do
            local a,b=sample(i,path,1,variant),sample(i,path,2,variant)
            low=low+a high=high+b
            if b>a then changed=true end
        end
        assert(low>0 and high>0 and changed,"ineffective school "..i.." / "..path)
        total=total+1
    end
end
assert(total==24)
return "PASS 48 legacy ranks in 192 scenarios, 4 base spells, 16 branch ranks, XP gates, reset, backup and profile slot isolation"
"""
print(run(Path(sys.argv[1]),stub+script))

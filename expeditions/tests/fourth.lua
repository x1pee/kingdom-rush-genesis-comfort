-- Run in a fresh VM with the installed balance chunk and fourth.lua.
local savedDB,savedPath=package.loaded.entity_db,package.loaded.path_db
local old={DAMAGE_PHYSICAL,DAMAGE_MAGICAL,DAMAGE_TRUE,F_AREA,F_RANGED,F_FLYING,love}
DAMAGE_PHYSICAL,DAMAGE_MAGICAL,DAMAGE_TRUE,F_AREA,F_RANGED,F_FLYING=1,2,4,8,16,32
local db={}
function db:create_entity(k) assert(k=="damage") return {} end
package.loaded.entity_db=db
package.loaded.path_db={is_node_valid=function(_,pi,ni) return pi==1 and ni>0 end}
local draws=0
local function paint(...)
    for i=1,select("#",...) do
        local x=select(i,...)
        assert(type(x)=="string" or type(x)=="number" and x==x)
    end
    draws=draws+1
end
love={graphics={setLineWidth=paint,line=paint,polygon=paint,setColor=paint,circle=paint,ellipse=paint}}
local function body(id,x,foe)
    return {id=id,pos={x=x,y=100},health={hp=150,hp_max=600,armor=.6,magic_armor=.2},
        nav_path={pi=1,ni=1},vis={flags=0,bans=0},unit={hit_offset={x=0,y=14}},
        enemy=foe and {blockers={}} or nil,soldier=not foe and {tower_id=1} or nil}
end
local function fixture(k,lvl)
    local t={id=1,pos={x=100,y=140},tower={type=k,level=4},_fourth=lvl}
    local e,u,b,c,d=body(2,120,true),body(3,110,false),body(4,180,true),body(5,240,true),body(6,310,true)
    local st={entities={t,e,u,b,c,d},tick_ts=0,damage_queue={},player_gold=400}
    local R={battle=st}
    fourth.start(R,st)
    local function hit(target,src,owner)
        fourth.hit(R,st,{target_id=target.id,source_id=(src or t).id},10,owner)
    end
    local function tick(time)
        local dt=time-st.tick_ts
        st.tick_ts=time
        fourth.tick(R,st,dt)
        return st.damage_queue
    end
    return st,t,e,u,b,c,d,hit,tick,R
end
local count=0
for k,p in pairs(stock.towers) do
    if p.skill_a and not k:find("kr1") then
        local spec=assert(fourth.spec[k],k)
        assert(spec.ru~=spec.en and #spec.cost==3 and #spec.desc==3 and #spec.english==3)
        for lvl=1,3 do
            local st,t,e,u,b,c,d,hit,tick,R=fixture(k,lvl)
            local n=spec.power[lvl]
            assert(spec.cost[lvl]>0 and spec.cost[lvl]%1==0 and spec.desc[lvl]:find(tostring(n),1,true)
                and spec.english[lvl]:find(tostring(n),1,true) and (lvl==1 or spec.power[lvl-1]<n),k)
            local expected=1
            local value=n
            local kind=DAMAGE_TRUE
            local target=e
            if k=="knights" then
                hit(u,e)
                hit(u,e)
                kind=DAMAGE_PHYSICAL
            elseif k=="forger" then
                e.enemy.blockers={u.id}
                hit(e)
                hit(e,u,t)
                hit(e,u,t)
            elseif k=="light_priestess" then
                hit(e)
                hit(u,e)
                hit(e)
                kind=DAMAGE_MAGICAL
            elseif k=="alchemist" then
                hit(e)
                hit(e)
                assert(#tick(0)==0)
                u.hero={}
                hit(e,u,u)
                hit(e,u,u)
                kind=DAMAGE_MAGICAL
            elseif k=="archers" then
                hit(e)
                assert(#tick(.2)==0)
                hit(e)
                expected=4
            elseif k=="tree" then
                u.health.hp=540
                hit(e)
                hit(e)
                expected=0
                assert(u.health.hp==math.min(600,540+n))
            else
                if k=="owl" then e.vis.flags=F_FLYING end
                if k=="elven_barrack" or k=="miners" or k=="owl" or k=="wildcat" then
                    hit(e,u,t)
                else hit(e) end
                if k=="ranger" then hit(e) kind=DAMAGE_PHYSICAL
                elseif k=="sniper" or k=="sunray_master" or k=="owl" then value=n*2
                elseif k=="miners" then kind=DAMAGE_PHYSICAL value=n*4
                elseif k=="catapult" then kind=DAMAGE_PHYSICAL expected=3 target=nil
                elseif k=="wizard" then kind=DAMAGE_MAGICAL expected=3 target=nil
                elseif k=="culverine" then kind=DAMAGE_PHYSICAL target=c
                elseif k=="elven_barrack" then kind=DAMAGE_PHYSICAL target=b end
            end
            assert(#st.damage_queue==0,k.." mutated health pass")
            tick(0)
            local game={store=st,game_scale=1,camera={zoom=1},game_gui={g2s=function(_,p) return p.x,p.y end}}
            local function draw()
                fourth.draw(R,game)
            end
            local before=draws
            draw()
            tick(.5) draw()
            local q=tick(2.2)
            draw()
            assert(draws>before,k.." no feedback")
            assert(#q==expected,k.." count "..#q)
            for i,v in ipairs(q) do
                assert(v.value==value and v.damage_type==kind,k.." wrong damage")
                assert(v._fourthBonus and v.xp_dest_id==1 and v.source_id==1,k.." wrong credit")
                if target then assert(v.target_id==target.id,k)
                elseif k=="wizard" then assert(v.target_id==i+3,k.." chain")
                elseif k=="catapult" then assert(v.target_id==(i==2 and b.id or e.id),k.." impact") end
                fourth.hit(R,st,v,v.value,t)
            end
            assert(#tick(10)==expected and #R.fourth.fx==0,k.." recursive damage")
            count=count+1
        end
    end
end
assert(count==51)
-- The burn has a fixed cadence, even if refreshed before every pulse.
do
    local st,t,e,u,b,c,d,hit,tick,R=fixture("archers",3)
    hit(e)
    for i=1,5 do tick(i*.2) hit(e) end
    assert(#st.damage_queue==2)
    st.paused=true
    hit(e)
    fourth.tick(R,st,99)
    assert(#st.damage_queue==2)
    st.paused=false
    assert(#tick(3)==6)
    hit(e) t.tower.sell=true
    assert(#tick(6)==6)
    t.tower.sell=nil hit(e)
    fourth.start(R,st)
    assert(#tick(9)==6)
    hit(e) st.entities[e.id]=body(e.id,120,true)
    assert(#tick(12)==6)
end
do
    local st,t,e,u,b,c,d,hit,tick=fixture("wizard",3)
    b.vis.bans=F_RANGED
    assert(#tick(0)==0) hit(e)
    assert(#tick(1)==0)
    b.vis.bans=0 b.nav_path.ni=0
    hit(e) assert(#tick(2)==0)
    b.nav_path.ni=1 hit(e)
    b.health.invulnerable=true c.health.dead=true d.pending_removal=true
    assert(#tick(3)==0)
end
do
    local st,t,e,u,b,c,d,hit,tick=fixture("catapult",3)
    e.boss=true
    b.vis.flags=F_FLYING
    hit(e)
    local q=tick(1.1)
    assert(#q==3 and q[1].target_id==2 and q[2].target_id==2 and q[3].target_id==2)
    assert(e.health.hp==150 and e.nav_path.ni==1 and not e.unit.is_stunned)
end
-- A target that becomes untargetable between jumps keeps its immunity.
do
    local st,t,e,u,b,c,d,hit,tick=fixture("wizard",3)
    hit(e)
    assert(#tick(0)==1)
    c.vis.bans=F_RANGED
    d.nav_path.ni=0
    assert(#tick(.3)==1)
end
-- Burns from neighboring towers have their own rank, credit and lifetime.
do
    local st,t,e,u,b,c,d,hit,tick=fixture("archers",1)
    local other={id=7,tower={type="archers",level=4},_fourth=3}
    st.entities[7]=other
    hit(e,t) hit(e,other)
    local q=tick(.5)
    assert(#q==2 and q[1].source_id~=q[2].source_id and q[1].value+q[2].value==12)
    t.tower.destroy=true
    assert(#tick(2)==5 and q[5].source_id==7 and q[5].value==9)
end
do
    local st,t,e,u,b,c,d,hit,tick=fixture("forger",3)
    e.enemy.blockers={3}
    hit(e) tick(5)
    hit(e,u) assert(#tick(6)==0)
    hit(e) t.tower.blocked=true
    hit(e,u) assert(#tick(7)==0)
end
do
    local st,t,e,u,b,c,d,hit,tick=fixture("alchemist",2)
    local ally={id=7,tower={type="archers",level=4}}
    st.entities[7]=ally
    hit(e) tick(5)
    hit(e,ally) assert(#tick(6)==0)
    hit(e) t.tower.sell=true
    hit(e,ally) assert(#tick(7)==0)
end
do
    local st,t,e,u,b,c,d,hit,tick=fixture("wildcat",1)
    b.pos.x=125 hit(e)
    assert(#tick(1)==0)
    b.health.dead=true hit(e)
    assert(#tick(2)==1)
end
do
    local st,t,e,u,b,c,d,hit,tick=fixture("miners",3)
    st.player_gold=99 hit(e,u)
    local q=tick(1)
    assert(q[1].value==15 and st.player_gold==99)
    st.player_gold=200 hit(e,u)
    assert(tick(2)[2].value==45 and st.player_gold==200)
end
do
    local st,t,e,u,b,c,d,hit,tick=fixture("light_priestess",3)
    hit(u,e) tick(6) hit(e)
    assert(#tick(7)==0)
end
do
    local st,t,e,u,b,c,d,hit,tick=fixture("tree",3)
    u.health.dead=true hit(e)
    assert(u.health.hp==150)
end
do
    local st,t,e,u,b,c,d,hit,tick=fixture("sniper",3)
    e.health.armor=0 hit(e)
    assert(#tick(1)==0)
    e.health.armor=.25 hit(e)
    assert(tick(2)[1].value==66)
    t._fourth=nil
    tick(6) hit(e)
    assert(#tick(7)==1)
end
package.loaded.entity_db,package.loaded.path_db=savedDB,savedPath
DAMAGE_PHYSICAL,DAMAGE_MAGICAL,DAMAGE_TRUE,F_AREA,F_RANGED,F_FLYING,love=unpack(old,1,7)
return "OK - 17 fourth branches x 3 ranks, bilingual text, costs, attributed damage, feedback calls, cooldowns, no recursion, pause, sale, restart and immunity"

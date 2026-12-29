"""Run with python -B test_contracts.py <directory containing lua51.dll>.

Runs the production company module in a fresh Lua state. No installed data,
profile or application is loaded. Expected damage is measured at queue input,
before armour, resistance, other modifiers and the end-of-tick death pass.
"""
from pathlib import Path
import argparse
import csv
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "heroes"))
from lua_runtime import run

SETUP = r"""
local R={failed={},pack={},time=0,log=function()end}
DAMAGE_TRUE=1 DAMAGE_PHYSICAL=2 DAMAGE_MAGICAL=4 DAMAGE_EXPLOSION=8
F_AREA=4 F_RANGED=2 F_FLYING=128 F_BOSS=64 F_ENEMY=2048 F_FRIEND=1024
F_INSTAKILL=16384 F_EAT=32768 F_POLYMORPH=65536
GAME_MODE_CAMPAIGN=1
local function vec(x,y) return {x=x,y=y} end
local function make(id,x,foe,hp)
    local e={id=id,pos=vec(x,0),nav_rally={},nav_grid={},reinforcement={},ui={},
        motion={arrived=true},melee={attacks={{ts=-5}}},render={sprites={{}}},
        health={hp=hp or 200,hp_max=200,armor=.2},nav_path={pi=1,ni=1},unit={},
        vis={flags=foe and F_ENEMY or F_FRIEND,bans=0}}
    if foe then e.enemy={} else e.soldier={} end
    return e
end
local serial=500
love={graphics={}}
package.loaded["klua.vector"]={v=vec}
package.loaded.path_db={is_node_valid=function(self,pi,ni) return ni>=1 end}
package.loaded.entity_db={create_entity=function(self,k)
    if k=="damage" then return {} end
    assert(k=="soldier_reinforcement_base",k)
    serial=serial+1
    return make(serial,0,false)
end}
R.heroes={is_ally=function(e) return e.soldier~=nil and not e.health.dead end}
R.pack.roads={data=function() return {spawn={vec(0,0),vec(0,0),vec(0,0)}} end}
local M=(function()
"""

CHECKS = r"""
end)()
local game,st
local function fresh(index)
    st={level_difficulty=2,level_mode=1,level_idx=3,wave_group_number=1,entities={},damage_queue={}}
    R.battle,R.pet,R.time,R.frontier=st,nil,0,true
    game={store=st,game_gui={window={ci=function()end}},simulation={
        queue_insert_entity=function(_,e) st.entities[e.id]=e end}}
    M.start(R,game)
    assert(#M.offers(R,game)==0,"offers available without captain")
    assert(M.hire(R,game,index),"could not hire")
    assert(not M.hire(R,game,index),"double hire")
    return R.pet
end
local function add(id,x,foe,health)
    local e=make(id,x,foe,health)
    st.entities[id]=e
    return e
end
local function tick(now)
    local dt=now-R.time
    assert(dt>0,"clock must advance")
    R.time=now
    M.tick(R,game,dt)
end
local function expect(actual,wanted,why)
    assert(actual==wanted,why..": expected "..tostring(wanted)..", got "..tostring(actual))
end
local function hit(i,target,n,kind)
    local q=assert(st.damage_queue[i],"missing queued hit "..i)
    expect(q.source_id,R.pet.e.id,"source")
    expect(q.target_id,target.id,"target")
    expect(q.value,n,"damage")
    expect(q.damage_type,kind,"damage type")
end
local function cast()
    assert(M.cast(R),"cast failed")
    assert(not M.cast(R),"repeat cast on cooldown")
end
local metadata={}
local function choose(index,option,allowPassive)
    local a=fresh(index)
    for _,wave in ipairs({1,2}) do
        st.wave_group_number=wave
        expect(#M.offers(R,game),0,"contracts before wave 3")
    end
    st.wave_group_number=3
    local offers=M.offers(R,game)
    expect(#offers,2,"pair of contracts")
    local c=offers[option]
    local key="contract_"..a.card.key.."_"..option
    expect(c.id,key,"contract id")
    expect(c.owner,a.card.name,"owner")
    assert(c.title~="" and c.body~="" and c.icon~="","empty card")
    if not metadata[key] then metadata[key]=table.concat({c.owner,c.id,c.title,c.body},"\t") end
    assert(c.take(),"could not take contract")
    assert(not c.take() and not offers[3-option].take(),"choices not exclusive")
    expect(a.contract,option,"wrong closure index")
    expect(#M.offers(R,game),0,"offered second contract")
    -- Keep normal attacks out of timed ability checks, except when the
    -- specialization itself is attached to a passive.
    if not allowPassive then a.next=math.huge end
    return a
end
local function count(n) expect(#st.damage_queue,n,"queue length") end
local function hp(e,n) expect(e.health.hp,n,"HP of "..e.id) end
do
    fresh(1)
    st.wave_group_number=3
    local stale=M.offers(R,game)[1]
    fresh(2)
    assert(not stale.take(),"a stale choice on a different captain")
end

-- Forge. Moving target, survivor at the old location, then loss of target.
do
    local a=choose(1,1)
    local leader=add(1,10,true)
    cast()
    add(2,10,true)
    local v=add(3,120,true)
    leader.pos.x=120
    tick(.49)
    count(2) hit(1,leader,43,DAMAGE_EXPLOSION) hit(2,v,43,DAMAGE_EXPLOSION)
    leader.health.dead=true
    leader.pos.x=-250
    tick(1.05) tick(1.61)
    count(4) hit(3,v,43,DAMAGE_EXPLOSION) hit(4,v,43,DAMAGE_EXPLOSION)
    assert(not a.mine and not a.barrage,"wrong barrage end state")
end
local function plant()
    local a=choose(1,2)
    local target=add(1,10,true)
    cast()
    tick(.49) tick(1.05)
    assert(not a.mine,"mine before last shell")
    tick(1.61)
    count(3)
    assert(a.mine and not a.barrage,"missing mine")
    target.pos.x=39
    tick(1.70)
    count(3)
    return a,target
end
do
    local a,target=plant()
    target.pos.x=38
    for i=2,8 do add(i,37+i,true) end
    tick(1.8)
    count(9) hit(4,target,54,DAMAGE_EXPLOSION)
    tick(2) count(9)
    assert(not a.mine,"mine can trigger twice")
    local expired,late=plant()
    late.pos.x=10
    tick(11.62) count(3)
    assert(not expired.mine,"expired mine")
end

-- Fern. Attack from the patient's position; grove stays at cast point.
do
    choose(2,1,true)
    local patient=add(1,140,false,100)
    local near=add(2,225,true)
    add(3,3,true)
    tick(.61)
    count(1) hit(1,near,13,DAMAGE_MAGICAL) hp(patient,114)
    near.pos.x=227
    tick(2.82)
    hp(patient,128) count(1)
    patient.health.hp=200
    tick(5.03)
    count(2) hit(2,st.entities[3],12,DAMAGE_MAGICAL)
end
do
    local a=choose(2,2)
    for i=1,6 do add(i,i,false,50) end
    local outside=add(7,99,false,120)
    cast()
    a.e.pos.x=300
    hp(st.entities[1],95)
    tick(1.9) hp(st.entities[1],95)
    tick(2) hp(st.entities[1],107) hp(st.entities[6],62)
    tick(4) tick(6)
    assert(not a.grove,"grove never expires")
    hp(st.entities[6],86)
    hp(outside,120)
    local sum=0
    for i=1,6 do sum=sum+st.entities[i].health.hp end
    expect(sum,6*50+5*45+3*5*12,"combined grove healing")
end

-- Gale. Chain thresholds and terminal rather than starting search position.
do
    choose(3,1)
    for i=1,5 do add(i,i*90,true) end
    local near=add(8,451,false,130)
    local weak=add(9,600,false,35)
    local outside=add(10,621,false,20)
    cast()
    count(5) hp(near,163) hp(weak,35) hp(outside,20)
    choose(3,1)
    for i=1,6 do add(i,i*10,true) end
    local waiting=add(9,65,false,60)
    cast()
    count(6) hp(waiting,60)
end
do
    for _,n in ipairs({1,3,4,6}) do
        choose(3,2)
        for i=1,n do add(i,i*90,true) end
        cast()
        for i=1,n do hit(i,st.entities[i],38,DAMAGE_MAGICAL) end
        if n>=4 then
            count(n+1) hit(n+1,st.entities[1],36,DAMAGE_TRUE)
        elseif n==1 then
            count(2) hit(2,st.entities[1],72,DAMAGE_MAGICAL)
        else count(3) end
    end
end

-- Rock. First counter per stance; one outer target only per counter.
do
    local a=choose(4,1)
    for i=1,5 do add(i,i,false,100) end
    cast()
    tick(.1)
    local patient=st.entities[1]
    patient.health.hp=80
    tick(.2)
    hp(patient,112) hp(st.entities[4],122) hp(st.entities[5],100)
    tick(.9)
    patient.health.hp=92
    tick(1)
    hp(patient,102) hp(st.entities[5],100)
    tick(26.1)
    cast()
    tick(26.2)
    patient.health.hp=82
    tick(26.3)
    hp(patient,114)
end
do
    local a=choose(4,2)
    local inner=add(1,108,true)
    local outer=add(2,109,true)
    local nextOne=add(3,205,true)
    add(4,206,true)
    cast()
    tick(.1)
    a.e.health.hp=266
    tick(.2)
    hp(a.e,286)
    count(2) hit(1,inner,12,DAMAGE_PHYSICAL) hit(2,outer,16,DAMAGE_MAGICAL)
    a.e.health.hp=266
    tick(.3) count(2)
    outer.health.dead=true
    tick(.9)
    a.e.health.hp=256
    tick(1)
    count(4) hit(4,nextOne,16,DAMAGE_MAGICAL)
end

-- Jay. Ricochet requires an already wounded first target; shared kill credit.
do
    choose(5,1,true)
    local primary=add(1,10,true,50)
    local other=add(2,84,true)
    tick(.61)
    count(2) hit(1,primary,25,DAMAGE_PHYSICAL) hit(2,other,12,DAMAGE_TRUE)
    primary.health.hp=200
    tick(2.22) count(3) hit(3,primary,9,DAMAGE_PHYSICAL)
    primary.health.hp=100
    other.pos.x=85
    tick(3.83) count(4)
end
do
    local a=choose(5,2)
    for i=1,4 do add(i,i,true,100) end
    local patient=add(10,175,false,50)
    local outside=add(11,176,false,25)
    cast()
    count(3)
    for i=1,3 do st.entities[i].health.dead=true end
    tick(.5) hp(patient,50)
    tick(.66)
    hp(patient,92) hp(outside,25)
    expect(a.ready,13,"single refund for three marked deaths")
    tick(.8) hp(patient,92)
    local b=choose(5,2)
    local alive=add(1,30,true,60)
    local hurt=add(2,40,false,70)
    cast()
    tick(.66)
    alive.health.dead=true
    tick(.8) hp(hurt,70)
    expect(b.ready,21,"late kill refund")
end

-- Contracts survive the loss of their captain, transient effects do not.
for i=1,5 do
    for j=1,2 do
        local a=choose(i,j)
        local e=add(1,35,true,80)
        cast()
        a.e.health.dead=true
        tick(.1)
        assert(not a.e and not a.grove and not a.mine and not a.barrage and not a.mark)
        tick(24.11)
        assert(a.e and a.e.health.hp==a.card.hp)
        expect(a.contract,j,"lost specialization on respawn")
        expect(#M.offers(R,game),0,"contract appeared twice")
    end
end
local rows={}
for _,line in pairs(metadata) do rows[#rows+1]=line end
table.sort(rows)
return table.concat(rows,"\n")
"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("runtime", type=Path, help="Local directory containing a trusted LuaJIT lua51.dll")
    options = parser.parse_args()
    source = (HERE.parent / "company.lua").read_text(encoding="utf-8-sig")
    raw = run(options.runtime, SETUP + source + "\n" + CHECKS)
    actual = sorted(line.split("\t") for line in raw.splitlines())
    with (HERE / "contracts.csv").open("r", encoding="utf-8-sig", newline="") as stream:
        table = list(csv.reader(stream, delimiter=";"))
    expected = sorted(row[:4] for row in table[1:])
    if len(table) != 11 or any(len(row) != 7 or not all(row) for row in table):
        raise ValueError("contracts.csv must contain ten complete rows of seven fields")
    if len({row[1] for row in actual}) != 10 or actual != expected:
        raise ValueError(f"CSV and active in-game contract text differ: {actual!r}")
    for owner, key, title, _ in actual:
        print(f"PASS {key} | {owner} | {title}")
    print("10/10 captain contracts verified in isolated LuaJIT; CSV matches.")


if __name__ == "__main__":
    main()

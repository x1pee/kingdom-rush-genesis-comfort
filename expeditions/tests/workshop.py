"""Exercise individual paid effects against simulated entities with the installed LuaJIT."""
import csv
import json
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'arsenal'))
from test_contracts import SETUP, run

stub = SETUP.split("local M=(function()")[0]
for key, path in [('arsenal','arsenal/module'),('fieldworks','fieldworks'),
                  ('career','career'),('roster','roster'),('company','company'),('workshop','workshop')]:
    stub += f'R.pack.{key}=(function()\n' + (ROOT / (path+'.lua')).read_text('utf-8-sig') + '\nend)()\n'
with (ROOT / "arsenal/towers.csv").open(encoding="utf-8-sig") as file:
    rows = list(csv.reader(file, delimiter=';'))
families = sorted(set(row[2] for row in rows[1:]))
assert len(families) == 44
stub += "local names={" + ",".join(map(json.dumps, families)) + "}\n"
script = r"""
local A,W,C=R.pack.arsenal,R.pack.workshop,R.pack.career
local files={}
love.filesystem={isFile=function(f) return files[f] end,read=function(f) return files[f] end,
    write=function(f,s) files[f]=s return true end}
package.loaded.storage={active_slot_idx=1}
local p=C.load(1)
for k=1,5 do
    p.pick=k
    p[k]={3,3,3,path=(k%2)+1,xp=45}
    assert(C.save(p))
    p=C.load(1)
    assert(p.pick==k and p[k][2]==3 and C.load(2).pick==0)
    R.career={profile=p} R.pet={}
    C.apply(R,k)
    assert(R.pet.level==10 and R.pet.echo==3 and R.pet.focus==3 and R.pet.medic==3 and R.pet.contract==p[k].path)
end
files["Captains-1-1.txt"]="truncated"
assert(C.load(1).pick==4)
p[5].xp=0
assert(not C.save(p))
-- Spend all three skill ranks and exercise the resulting effects, not just the save.
local M=R.pack.company
for rank=1,3 do
    for i=1,5 do
        local pr=C.load(2)
        pr[i]={rank,rank,rank,path=0,xp=45}
        R.career={profile=pr}
        local st={level_difficulty=2,level_mode=1,level_idx=3,wave_group_number=1,entities={},damage_queue={}}
        R.battle,R.pet,R.time,R.frontier=st,nil,0,true
        local game={store=st,game_gui={window={ci=function()end}},simulation={
            queue_insert_entity=function(_,e) st.entities[e.id]=e end}}
        M.start(R,game)
        assert(M.hire(R,game,i) and R.pet.level==10)
        st.entities[1]=make(1,10,true,100)
        for k=2,4 do st.entities[k]=make(k,14,false,10) end
        local a=R.pet
        assert(M.cast(R))
        local expected=0
        for k=2,4 do
            if st.entities[k].health.hp==(i==2 and 79 or 34) then expected=expected+1 end
        end
        assert(expected==rank,'medicine '..i)
        a.barrage=nil a.mark=nil a.guard=nil
        local ready=a.ready
        a.combo=6-rank
        st.damage_queue={}
        R.time=1
        M.tick(R,game,1)
        assert(a.ready==ready-.25*rank and a.combo==0,'focus '..i)
        if i==2 then
            local total=0
            for k=2,4 do total=total+st.entities[k].health.hp end
            assert(total==55*3+rank*24+28,'healing echo')
        else assert(#st.damage_queue==2,'attack echo '..i) end
    end
end
R.frontier=false
R.pet=nil
A.install(R)
love.mouse={getPosition=function() return 0,0 end}
for _,name in ipairs({"miners","tree","culverine","knights","archers"}) do
    for lvl=1,4 do
        local tower={id=10,pos=vec(1,2),tower={level=lvl,type=name},template_name="tower_"..name.."_lvl"..lvl}
        local st={level_idx=6,level_mode=1,entities={[10]=tower},damage_queue={}}
        local game={store=st}
        local group=assert(A.classify(tower))
        A.start(R,game)
        R.arsenal.active=true
        R.arsenal.choices[group]={key="horn",rank=1}
        A.tick(R,game,.2)
        local extra=(name=="knights" or name=="archers") and 0 or lvl
        assert(R.arsenal.guns[tower].power==({6,13,22,32})[lvl]+extra)
    end
end
local uniq={}
for name,family in pairs(W.families) do
    for i=2,6 do
        local k=family[i]
        assert(not uniq[k],"shared upgrade "..k) uniq[k]=true
    end
end
for name,family in pairs(W.families) do
    assert(#family==6)
end
files["FieldDeck-1.txt"]="001"
local testStore={level_idx=6,level_mode=1,entities={},player_gold=200}
testStore.entities[1]={id=1,tower={type="holder"},pos=vec(0,0)}
R.battle=testStore
R.pack.fieldworks.start(R,{store=testStore})
assert(not R.field.enabled.b and not R.field.enabled.v and R.field.enabled.n)
assert(R.pack.fieldworks.operator(R)==testStore.entities[1])
assert(not R.pack.fieldworks.aim(R,'b') and not R.pack.fieldworks.aim(R,'v'))
assert(not R.pack.fieldworks.place(R,'b',vec(0,0)))
package.loaded.storage.active_slot_idx=2
assert(R.pack.roster.load(R).b)
package.loaded.storage.active_slot_idx=1
files["FieldDeck-1.txt"]="111"
local observed={}
local count=0
for _,field in ipairs({"b","v","n"}) do names[#names+1]=field end
for _,name in ipairs(names) do
    for i=1,5 do
        R.time=0 R.ui={}
        local st={level_idx=6,level_mode=1,player_gold=0,entities={},damage_queue={}}
        R.battle=st
        local game={store=st,game_gui={mode="IDLE",g2s=function() return 0,0 end}}
        R.pack.ui={skin={metrics=function() return 1 end}}
        A.start(R,game) W.start(R,game) R.pack.fieldworks.start(R,game)
        local e={id=10,tower={level=1,holder_id=1},attacks={range=180},template_name="tower_"..name.."_lvl1",pos=vec(0,0)}
        if R.field[name] then R.field[name].p=e.pos else st.entities[10]=e end
        local ally=make(1,10,false,35)
        ally.hero={} st.entities[1]=ally
        W.key(R,game,"g",false)
        local v=assert(R.shop.target,name)
        local family=W.options(v)
        assert(#family==6)
        local key=family[i+1]
        observed[key]=true
        local d=W.upgrades[key]
        local unique={}
        for j=2,6 do assert(not unique[family[j]]) unique[family[j]]=true end
        assert(not W.buy(R,i))
        st.player_gold=d[2]+200
        assert(W.buy(R,i) and not W.buy(R,i) and st.player_gold==200)
        for j=2,key=="solo" and 2 or 6 do
            local enemy=make(j,10+j,true,50)
            enemy.enemy.blockers={1}
            if j==6 then enemy.vis.flags=F_FLYING end
            st.entities[j]=enemy
        end
        local function tick(t)
            R.time=t A.tick(R,game,.25) W.tick(R,game,.25)
        end
        if v.e then
            e.tower.blocked=true tick(.5)
            assert(ally.health.hp==35 and #st.damage_queue==0)
            e.tower.blocked=false
        end
        tick(1)
        assert(v.due[i]==1+d[3],key)
        local hit=#st.damage_queue
        local hp=ally.health.hp
        assert(hit>0 or hp>35,key)
        for _,q in pairs(st.damage_queue) do
            assert(st.entities[q.target_id].enemy and q.value>0 and q.damage_type and q.source_id==(v.e and 10 or 1))
        end
        tick(1.5)
        assert(hit==#st.damage_queue and ally.health.hp==hp)
        if key=="cinder" or key=="brand" then
            local q=assert(v[key])
            if q.e then q.e.pos.x=115 end
            tick(q.due+.05)
            assert(not v[key] and #st.damage_queue>hit)
            if q.e then assert(st.damage_queue[#st.damage_queue].target_id==q.e.id) end
        elseif key=="bounty" then
            v.bounty.e.health.dead=true
            tick(1.75)
            assert(R.field.b.cycle==2 and R.field.b.fire==1.75)
        elseif key=="falcon" then assert(hit==2)
        elseif key=="comet" then assert(hit==3)
        elseif key=="wildfire" then assert(hit==5)
        elseif key=="skewer" then assert(hit==4)
        elseif key=="sanctuary" then assert(hp==81 and R.field.n.fire<=1.15)
        elseif key=="pin" or key=="tide" or key=="kiln" then assert(hp>35 and hit>0)
        end
        if v.e then
            e.tower.sell=true tick(2)
            e.tower.sell=false tick(3)
            assert(not next(R.shop.target.owned))
        else
            R.field[name].p=vec(1,2) tick(3.4)
            assert(R.shop.target==v and v.owned[i])
        end
        count=count+1
    end
end
for key in pairs(W.upgrades) do assert(observed[key],key) end
return "PASS "..count.." single-effect tower scenarios, 5 careers x 3 active skill ranks, isolated slots, backup recovery"
"""
print(run(Path(sys.argv[1]),stub+script))

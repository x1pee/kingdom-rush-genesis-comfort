"""Load native TSV schedules and measure the damage gate for every campaign hero."""
from pathlib import Path
import re,sys,zipfile
root=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(root/"heroes"))
from lua_runtime import run
game=Path(sys.argv[1])
deps=[("tab","lib/klua/table.lua"),("macro","lib/klua/macros.lua"),("str","lib/klua/string.lua"),("tsv","lib/klua/tsv.lua"),("waves","all/wave_db.lua"),("balance","kr6/data/balance/balance.lua")]
with zipfile.ZipFile(game/'main.kra') as z:
 names=sorted(n for n in z.namelist() if re.search(r'waves/level\d\d_waves_[a-z0-9_]+\.tsv$',n))
 fs=''.join('fs["'+n+'"]=[==['+z.read(n).decode("utf-8-sig")+']==]\n' for n in names)
source=r'''local log=setmetatable({level=1,PARANOID_LEVEL=0,error=function()end},{__index=function() return function()end end})
package.loaded["klua.log"]=setmetatable({new=function()return log end},{__call=function()return log end})
package.loaded.constants={} package.loaded.entity_db={}
KR_PATH_GAME="kr6" KR_PATH_ALL="all" FPS=30 REF_H=768 REF_W=1024 IS_SEQUEL=true
GAME_MODE_CAMPAIGN=1 GAME_MODE_HEROIC=2 GAME_MODE_IRON=3 GAME_MODE_ENDLESS=4 GAME_MODE_NO_HEROES=5 GAME_MODE_EXTRA_HEROES=6 GAME_MODE_BLITZ=7 GAME_MODE_KR1=8
local fs={}
love={filesystem={isFile=function(n)return fs[n]~=nil end,read=function(n)return fs[n],#fs[n] end,load=function(n) return fs[n] end}}
function dump()return "" end getdump=dump getfulldump=dump
package.loaded["klua.table"]=tab() or true
package.loaded["klua.macros"]=macro() or true
package.loaded["klua.string"]=str() or true
package.loaded["klua.tsv"]=tsv() or true
local W=waves()
local B=balance()
package.loaded.wave_db=W
package.loaded["data.balance.balance"]=B
'''+fs
source+="local service=(function()\n"+(root/"service.lua").read_text("utf8")+"\nend)()\n"
print(run(game,source+r'''
local nr,cases,total,observed,minGoal,maxGoal=0,0,0,0,1e9,0
for i=1,24 do
 for _,mode in ipairs({1,3,5,6,7,8}) do
    if W:load_tsv(string.format("level%02d",i),mode) and W:groups_count()>0 then
        nr=nr+1
        for tier=1,4 do
            local st={level_difficulty=tier,wave_group_total=W:groups_count(),entities={},tick_ts=0}
            local R={battle=st,failed={},pack={trace={event=function()end},tactics={profiles={}}}}
            service.start(R,st)
            if mode==1 then assert(R.budget,"campaign without schedule "..i) end
            if R.budget then
                if mode==1 and tier==3 then
                    total=total+R.budget.count
                    if i==8 then assert(R.budget.count==491 and R.budget.hp==49115) end
                end
                R.party=mode==6 and 5 or 2
                for name in pairs(B.heroes) do if name:match("^hero_") then
                    local e={id=1,hero={level=3},template_name=name,health={hp=150,hp_max=150}}
                    local v={rank=0,xp=0,kills=0,done=0,report=1e9}
                    R.roster[e]=v
                    local _,_,_,first=service.progress(R,e)
                    local target=v.target
                    assert(target and first>0 and first<target)
                    for _,lv in ipairs({1,10}) do
                        local copy={template_name=name,hero={level=lv}}
                        R.roster[copy]={rank=0,xp=0}
                        service.progress(R,copy)
                        assert(R.roster[copy].target==target,name.." meta penalty")
                        R.roster[copy]=nil
                    end
                    minGoal=math.min(minGoal,target) maxGoal=math.max(maxGoal,target)
                    R.pack.tactics.profiles[name]=true
                    local f={id=2,enemy={},health={hp=target*4,hp_max=target*4}}
                    st.entities={e,f}
                    local gate=R.fastRanks and 1 or math.ceil(R.waves*.8)
                    local function hit(n)
                        st.damage_queue={{source_id=1,target_id=2,damage_applied=n}}
                        service.damage(R,st)
                        service.damage(R,st)
                    end
                    R.wave=math.max(0,gate-1)
                    local rate=service.rate(e)
                    local function required(xp) return math.ceil(xp/rate-1e-8) end
                    local need=required(target)
                    hit(need-1)
                    assert(v.rank<5 and v.done==need-1 and v.xp<target)
                    R.wave=gate
                    hit(1)
                    assert(v.rank==5 and v.done==need and v.xp>=target and v.kills==0)
                    if mode==1 and i==8 and tier==3 and name=="hero_connor" then observed=target end
                    for nextRank=6,10 do
                        local rank,_,unlock,cost=service.progress(R,e)
                        assert(rank==nextRank-1 and cost>target)
                        R.wave=math.max(gate,unlock-1)
                        hit(required(cost)-v.done-1)
                        assert(v.rank==rank,"bonus XP gate")
                        hit(1)
                        if R.wave<unlock then
                            assert(v.rank==rank,"bonus wave gate")
                            R.wave=unlock
                            -- No extra hit needed on a new wave.
                            st.wave_group_number=unlock
                            st.damage_queue={}
                            service.tick(R,st)
                        end
                        assert(v.rank==nextRank and v.xp>=cost and v.xp<cost+2)
                    end
                    assert(v.xp>=2.38*target and v.xp<=2.4*target+2 and select(1,service.progress(R,e))==10)
                    cases=cases+1
                end end
            end
        end
    end
 end
end
assert(nr==144 and cases==8640 and observed>0)
-- Check the observed two-hero party against its actual modified schedule.
for k,lv in pairs({hero_princess=5,hero_bolin=6}) do
    local e={id=1,template_name=k,hero={level=lv}}
    local v={rank=0,xp=0}
    local R={pack={trace={event=function()end}},budget={hp=68480},party=2,waves=15,roster={[e]=v}}
    service.progress(R,e)
    assert(v.target>=8500 and v.target<=11000)
    print("Wave HP replay",k,v.target)
end
return string.format("Native schedules %d, hero and tier cases %d, mean campaign %.2f, L8 target %d, range %d-%d",nr,cases,total/24,observed,minGoal,maxGoal)
''',deps))

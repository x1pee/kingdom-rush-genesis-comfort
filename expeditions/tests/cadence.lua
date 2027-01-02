-- Match the packaged upgrade menu against the live native game data.
local saved=_
_=function(key) return key end
local menus=tower_menus()
_=saved
local cadence=R.pack.cadence
local db=package.loaded.entity_db
local copy={powers={skill_a={level=0,cooldown={15,15,15}}}}
db.get_template=function(_,id) if id=="tower_ranger_lvl4" then return copy end end
cadence.install()
db.get_template=nil
assert(copy.powers.skill_a.cooldown[3]==13,"template copy still uses the stock timer")
local count,timers,faster,descriptions=0,0,0,0
local stock=balance().towers
local ru,en=loc.msgs.ru,loc.msgs.en
local original={}
local function resolve(text,i)
    return (text:gsub("{b%.towers%.([%w_]+)%.([%w_]+)%.cooldown%[(%d+)%]}",function(k,p,n)
        assert(tonumber(n)==i)
        return stock[k][p].cooldown[i]
    end))
end
for kind,b in pairs(stock) do
    if type(b)=="table" and b.skill_a then
        local menu=assert(menus[kind][4])
        local tower={id=1,tower={type=kind,level=4},powers={}}
        for _,button in ipairs(menu) do
            if button.action=="upgrade_power" then
                local slot=button.action_arg
                local info=assert(b[slot],kind..slot)
                local cd=info.cooldown
                local p={level=0,cooldown=type(cd)=="table" and {unpack(cd)} or cd}
                tower.powers[slot]=p
                count=count+1
                local timed=cd and not (kind=="knights" and slot=="skill_b")
                if timed then timers=timers+1 end
                for i,tip in ipairs(button.tt_list) do
                    local key=tip.tt_desc
                    local r=assert(ru[key],key)
                    local a=assert(en[key],key)
                    original[key]=r
                    p.level=i
                    local expected=stats.towers[kind][slot].cooldown
                    if type(expected)=="table" then expected=expected[i] end
                    if kind=="archers" and slot=="skill_a" then
                        tower.attacks={list={{cooldown=.6},{cooldown=15,ts=9}}}
                        expected=16-i
                    end
                    -- A fresh entity has all its powers before the first tick.
                    local e={powers={[slot]=p},tower=tower.tower,attacks=tower.attacks}
                    cadence.apply(e)
                    cadence.apply(e)
                    if timed then
                        local live=type(p.cooldown)=="table" and p.cooldown[i] or p.cooldown
                        assert(live==expected,kind..slot.." power mismatch")
                        local before=type(cd)=="table" and cd[i] or cd
                        if i==3 and expected<before then faster=faster+1 end
                        assert(expected<=before and (i>1 or expected==before))
                        if kind=="archers" and slot=="skill_a" then
                            local list=tower.attacks.list
                            assert(list[2].cooldown==expected and list[2].ts==9 and list[1].cooldown==.6)
                        end
                        local number=tostring(expected):gsub("%.",",")
                        assert(resolve(r,i):find(number,1,true),key.." RU "..r)
                        assert(resolve(a,i):find(tostring(expected),1,true),key.." EN "..a)
                    else
                        assert(not r:match("^Перезарядка ") and not a:match("^Cooldown "),key)
                    end
                    descriptions=descriptions+1
                end
            end
        end
    end
end
cadence.install()
for key,text in pairs(original) do assert(ru[key]==text,"stacked timing "..key) end
assert(ru.TOWER_ARCHERS_4_SKILL_C_3_DESCRIPTION:match("^Перезарядка 13 с%."))
assert(ru.TOWER_ARCHERS_4_SKILL_A_3_DESCRIPTION:match("^Перезарядка 12 с%."))
assert(ru.TOWER_RANGER_4_SKILL_A_2_DESCRIPTION:match("^Перезарядка 14 с%."))
assert(ru.TOWER_CATAPULT_4_SKILL_A_3_DESCRIPTION:match("^Перезарядка 13 с%."))
assert(ru.TOWER_ELVEN_BARRACK_4_SKILL_B_3_DESCRIPTION:match("^Перезарядка 1,5 с%."))
assert(ru.TOWER_ELVEN_BARRACK_4_SKILL_A_3_DESCRIPTION:match("^Шанс 25%%"))
assert(ru.TOWER_STAGE_23_DRUID_SKILL_B_1_DESCRIPTION:match("^Возрождение 16 с%."))
print("Native tower branches, RU/EN ranks, timers, shorter timers",count,descriptions,timers,faster)
assert(count==51 and descriptions==151 and timers==34 and faster==17)

"""Reproducible 0.6 comparison. Requires the 0.5 heroes/module.lua and a licensed local game."""
from pathlib import Path
import sys, csv, re
base=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(base/'heroes'))
from lua_runtime import run
game=Path(sys.argv[1])
def read(path):
    with (base/path).open(encoding="utf-8-sig",newline="") as f:
        return list(csv.reader(f,delimiter=";"))
def write(name,rows,n):
    assert len(rows)==n+1 and all(len(row)==len(rows[0]) for row in rows)
    with (base/'analysis'/name).open("w",encoding="utf-8-sig",newline="") as f:
        csv.writer(f,delimiter=";").writerows(rows)
    print(name,n)
def rows(raw):
    return [s.split('\t') for s in raw.splitlines() if s]
def num(s): return float(str(s).replace(',','.'))
def dec(n): return str(round(n,2)).replace('.',',')
def bench(module):
    setup=(base/'heroes/test.lua').read_text('utf8').split('local count=0')[0]
    script="local function load_module()\n"+module.read_text('utf-8-sig')+"\nend\n"+setup+r"""
    local lines={}
    for name in pairs(m.rates) do
        local h,e=battle(name)
        local ally=add("soldier_myriath_clone",40)
        ally.soldier.target_id=e.id
        if name=="hero_bolin" then
            h.soldier.target_id=nil
            h.ranged={attacks={{ts=0}}} e.pos.x=110 ally.pos.x=90
        end
        for t=1,120 do
            if t%4==0 then
                h.health.hp=h.health.hp-9
                ally.health.hp=ally.health.hp-9
                if h.ranged then h.ranged.attacks[1].ts=world.tick_ts end
            end
            advance(.25)
        end
        local hits=0
        for _,d in ipairs(world.damage_queue) do hits=hits+d.value end
        local _,_,gain=m.recovery(h)
        local _,_,shared=m.recovery(ally)
        lines[#lines+1]=table.concat({name,gain,shared,#world.damage_queue,hits},"\t")
    end
    return table.concat(lines,"\n")
    """
    return {k:list(map(int,v)) for k,*v in rows(run(game,script))}
before=bench(Path(sys.argv[2]))
after=bench(base/'heroes/module.lua')
assert len(before)==len(after)==15
heroes=[['Герой','Роль','Индекс комплекта из 100','Лечение до','Лечение после','Лечение союзника до','После у союзника','Удары до','Удары после','Урон до','Урон после','Решение','Условие в версии 0.6']]
for name,key,role,score,*data in read('heroes/heroes.csv')[1:]:
    a,b=before[key],after[key]
    change='Сохранено'
    if a[3]<b[3]: change='Усилен приём'
    elif a[0]>b[0]: change='Снижен реген'
    heroes.append([name,role,score,*sum(([x,y] for x,y in zip(a,b)),[]),change,data[-1]])
assert sum(row[-2]=='Усилен приём' for row in heroes)==4
assert sum(row[-2]=='Снижен реген' for row in heroes)==3
write('duels-060.csv',heroes,15)
raw=run(game,r"""
FPS=30
local b=balance()
local values={}
local function last(x)
    if type(x)=='table' then x=x[4] end
    return x or "-"
end
for name,t in pairs(b.towers) do
    if type(t.price)=='table' and #t.price==4 then
        local a=t.basic_attack or {}
        local cost=0
        for _,price in ipairs(t.price) do cost=cost+price end
        values[#values+1]=table.concat({name,t.price[1],cost,last(a.damage_min),last(a.damage_max),last(a.cooldown)},"\t")
    end
end
return table.concat(values,"\n")
""",[('balance','kr6/data/balance/balance.lua')])
stats={k:v for k,*v in rows(raw)}
assert len(stats)==17
towers=[['Башня','Набор','Класс','Цена I','Цена I–IV','Удар IV','Интервал, с','Сила ветки до IV','Сила ветки после IV','Сила на 100 золота до','После на 100 золота','Изменение','Условие применения']]
seen=set()
for group,name,k,levels,kind,role,*_ in read("arsenal/towers.csv")[1:]:
    if k in seen:continue
    seen.add(k)
    cost,total,lo,hi,cd=stats.get(k,['']*5)
    hit='' if not lo or lo=='-' else lo+'–'+hi
    old,new=(32,36 if k in ('tree','miners','culverine') else 32) if total else ('','')
    heal=k in ('knights','elven_barrack')
    note='После двух секунд блока +0,28 п. п. лечения в секунду' if heal else 'Сила ветки выше на 1–4' if old!=new else 'Без изменения'
    towers.append([name,group,kind,cost,total,hit,cd if cd!='-' else '',old,new,
                   dec(old*100/int(total)) if total else '',dec(new*100/int(total)) if total else '',note,role])
assert stats.keys()<=seen and len(seen)==44
for name,cost,text in [('Дозорная башня',0,'Стрельба по одиночной цели'),('Огненный маяк',0,'Урон по группе'),('Родник',160,'Лечение и поддержка')]:
    towers.append([name,'Полевые','Особая',cost,'','','','','','','','Без изменения',text])
write('towers-060.csv',towers,47)
spells=[['Заклинание','Школа','Ступень I','После 2 применений','Ступень II','После 5 применений']]
script="local L=(function()\n"+(base/'legacy.lua').read_text('utf8')+"\nend)()\n"+r"""
local out={}
for i,c in ipairs(L.book) do
    for j=1,2 do
        local a,b=c[j][1],c[j][2]
        out[#out+1]=table.concat({c.name,j,a[1],a[2],b[1],b[2]},"\t")
    end
end
return table.concat(out,"\n")
"""
write('schools-060.csv',spells+rows(run(game,script)),24)
matrix=[['Сценарий','Режим','№','Сложность','Волны','Старт','Нагрузка 0.5','Нагрузка 0.6','Здоровье 0.5','Здоровье 0.6','Разница, %','Разнообразие из 10','Пик за 10 с','Осталось жизней','Звёзды','Попытки','Победа с новыми школами']]
modes={'Кампания':'campaign','Отдельная миссия':'siege','Новая карта':'frontier'}
results=base/'analysis/results-060.csv'
tested={(m,int(i),int(d)):v for m,i,d,*v in read(results)[1:]} if results.exists() else {}
for d in range(1,5):
    a=read('check/prior06%d.csv'%d)
    b=read('check/after06%d.csv'%d)
    assert len(a)==len(b)==34
    for pre,row in zip(a[1:],b[1:]):
        assert pre[:12]==row[:12] and int(row[19])>=int(pre[19])
        mode,i,name,waves,gold=row[:5]
        key=modes[mode],int(i),d
        values=['','','','']
        if key in tested:
            n,hp,stars,seconds,runid,wins,attempts=tested[key]
            assert int(hp)>0 and int(n)==int(waves)
            values=[hp,stars,attempts,"Да" if 'Schools' in runid else "Нет"]
        matrix.append([name,mode,i,d,waves,gold,pre[17],row[17],pre[19],row[19],dec((int(row[19])/int(pre[19])-1)*100),row[15],row[11],*values])
write('matrix-060.csv',matrix,132)
print('Native results',len(tested))
sys.path.insert(0,str(base/'arsenal'))
from test_contracts import SETUP,CHECKS
script=SETUP+(base/'company.lua').read_text('utf8')+CHECKS.split("local function expect")[0]+r"""
local out={}
for i=1,5 do
    for _,n in ipairs({1,6}) do
        local a=fresh(i)
        local healed,uses=0,0
        for j=1,n do add(j,20+j,true,50) end
        local troop={}
        for j=1,4 do troop[j]=add(10+j,25+j,false,100) end
        for step=1,600 do
            local before=0
            for _,e in ipairs(troop) do
                if step%10==0 then e.health.hp=math.max(1,e.health.hp-7) end
                before=before+e.health.hp
            end
            if M.cast(R) then uses=uses+1 end
            tick(step*.1)
            for _,e in ipairs(troop) do healed=healed+e.health.hp end
            healed=healed-before
        end
        local sum=0
        for _,d in ipairs(st.damage_queue) do sum=sum+d.value end
        assert(uses>0 and sum>0)
        out[#out+1]=table.concat({a.card.name,a.card.job,n,uses,#st.damage_queue,sum,healed,a.card.hp,a.card.r,a.card.cd},"\t")
    end
end
return table.concat(out,"\n")
"""
captains=[['Имя','Роль','Мишени','Применения','Попадания','Урон за 60 с','Помощь за 60 с, ОЗ','Здоровье','Дальность','Откат, с']]+rows(run(game,script))
write('captains-060.csv',captains,10)

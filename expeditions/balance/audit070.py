"""Aggregate four offline exports and check the workshop's actual mappings."""
from pathlib import Path
import csv, sys, json
root = Path(__file__).resolve().parents[1]
sys.path.insert(0,str(root/'arsenal'))
from test_contracts import SETUP, run
game = Path(sys.argv[1])
def read(path):
    with (root/path).open(encoding='utf-8-sig', newline='') as f:
        return list(csv.reader(f,delimiter=';'))[1:]
def write(path,rows):
    with (root/'analysis'/path).open('w',encoding='utf-8-sig',newline='') as f:
        csv.writer(f,delimiter=';').writerows(rows)
def num(x):return float(x.replace(',','.'))
old = {(row[1],row[2],row[3]):row for row in read('analysis/matrix-060.csv')}
report=[['Режим','№','Карта','Сложность','Волн','Врагов','Типов','Дорог','Пик за 10 с','Разнообразие из 10','Нагрузка оригинала','Нагрузка 0.6','Нагрузка 0.7','Запас здоровья врагов','Золото за врагов','Самые плотные волны']]
higher=0
for tier in range(1,5):
    rows=read('check/tier070-'+str(tier)+'.csv')
    assert len(rows)==len(set((r[0],r[1]) for r in rows))==34
    assert sum(int(x[3]) for x in rows)==464
    for r in rows:
        mode,i,name=r[:3]
        prev=old.get((mode,i,str(tier)))
        if mode=='Кампания':
            assert num(r[17])>num(r[16]),(mode,i,tier)
        if prev:
            assert prev[0]==name and num(r[17])>=num(prev[7])
            higher+=num(r[17])>num(prev[7])
        else: assert mode=='Перевал'
        report.append([mode,i,name,tier,r[3],r[6],r[8],r[9],r[11],r[15],r[16],prev[7] if prev else '',r[17],r[19],r[20],r[18]])
assert len(report)==137
write('matrix-070.csv',report)
print('136 map/tier pairs · 1856 waves · 96/96 campaigns above stock · higher than 0.6:',higher,'of 132')
names={r[2]:r[1] for r in read('arsenal/towers.csv')}
names.update(b='Дозорная башня',v='Огненный маяк',n='Родник')
stub=SETUP.split('local M=(function()')[0]
for k,p in [('arsenal','arsenal/module'),('workshop','workshop'),('banners','banners')]:
    stub+='R.pack.'+k+'=(function()\n'+(root/(p+'.lua')).read_text('utf-8-sig')+'\nend)()\n'
stub+='local names={'+','.join(map(json.dumps,sorted(names)))+'}\n'
text=run(game,stub+r"""
local out={}
local W=R.pack.workshop
for _,name in ipairs(names) do
 local group,family=R.pack.arsenal.classify({tower={},attacks={},pos=vec(0,0),template_name='tower_'..name..'_lvl1'})
 local slots=W.options({family=family,group=group or name})
 local row={name,slots[1]}
 for j=2,6 do
  local info=W.upgrades[slots[j]]
  row[#row+1]=info[1].." ("..info[2].." / "..info[3].." с)"
 end
 out[#out+1]=table.concat(row,"\t")
end
return table.concat(out,"\n")
""")
rows=[['Башня','Класс']+['Приём '+str(k)+' (монеты / откат)' for k in range(1,6)]]
for line in text.splitlines():
    key,*data=line.split('\t')
    assert len(data)==6 and len(set(data[1:]))==5
    rows.append([names[key],*data])
assert len(rows)==48
print('47 families with 5 slots, distinct effects:',len({c for r in rows[1:] for c in r[2:]}))
write('workshop-070.csv',rows)

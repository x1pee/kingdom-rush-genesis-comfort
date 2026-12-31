"""Reproduce the two Russian scenario reports with a trusted local PC installation.

python -B -X utf8 test_balance.py "path to Kingdom Rush Genesis" [--write]
No game, save, graphics or network service is started. Only aggregate metrics are exported.
"""
import argparse
import csv
import math
import statistics
import ctypes as C
import zipfile
from pathlib import Path
from collections import Counter

here = Path(__file__).resolve().parent
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("game_dir", type=Path)
parser.add_argument("--write", action="store_true", help="replace levels.csv and risk.csv next to this script")
parser.add_argument("--difficulty", type=int, choices=range(1,5), default=2, help="Difficulty for a fresh read-only comparison")
parser.add_argument("--prior",action="store_true",help="Model the same waves without the 0.6 reserve")
parser.add_argument("--export",type=Path,help="Write comparison totals, all scenarios")
args = parser.parse_args()
if args.write and args.difficulty!=2: parser.error("The original report uses difficulty 2")
g = args.game_dir.resolve()
z = zipfile.ZipFile(g / "main.kra")
names = z.namelist()
lib=C.CDLL(str(g/'lua51.dll'))
P,I,S=C.c_void_p,C.c_int,C.c_char_p
def method(name,r,*args):
 f=getattr(lib,'lua'+name);f.argtypes=args;f.restype=r;return f
L=method('L_newstate',P)()
method('L_openlibs',None,P)(L)
def run(s,n='test',ret=False):
 if isinstance(s,str): s=s.encode()
 if method('L_loadbuffer',I,P,S,C.c_size_t,S)(L,s,len(s),n.encode()) or method('_pcall',I,P,I,I,I)(L,0,int(ret),0):
  raise ValueError(method('_tolstring',S,P,I,P)(L,-1,None).decode('utf-8','replace'))
 if ret: return method('_tolstring',S,P,I,P)(L,-1,None).decode('utf-8')
def push(s,name):
 method('_pushlstring',None,P,S,C.c_size_t)(L,s,len(s));method('_setfield',None,P,I,S)(L,-10002,name.encode())
run('''
fs = {}
love={filesystem={read=function(name) return fs[name] end,isFile=function(n) return fs[n]~=nil end,load=function(n) return loadstring(fs[n]) end}}
local log=setmetatable({level=1,PARANOID_LEVEL=0,error=print},{__index=function() return function()end end})
package.loaded["klua.log"]=setmetatable({new=function()return log end},{__call=function()return log end})
package.loaded.constants={}
package.loaded.entity_db={get_template=function()return {vis={flags=0}} end}
F_FLYING=16;FPS=30
KR_PATH_GAME='kr6'
for i,n in ipairs({'CAMPAIGN','IRON','HEROIC','NO_HEROES','EXTRA_HEROES','BLITZ','KR1','ENDLESS'}) do _G['GAME_MODE_'..n]=i end
function dump() return '' end
''')
for path,name in [('lib/klua/'+n+'.lua','klua.'+n) for n in ('table','string','macros','tsv')]+[('all/wave_db.lua','wave_db')]:
 push(z.read(path),'src')
 run("package.loaded['%s']=assert(loadstring(src))() or true"%name)
for n in names:
 if n.startswith('kr6/data/waves/') and n.endswith('.tsv') and '_campaign' in n:
  push(z.read(n),'src')
  run("fs['%s']=src"%n)
run('''
getdump=dump;getfulldump=dump; W=require('wave_db')
function readlevel(i,mode)
 local ok,err=W:load(string.format("level%02d",i),mode or 1)
 assert(W.format=='tsv',tostring(ok)..' '..tostring(err))
 return W.db_cmds
end
''')

push(z.read('kr6/data/balance/balance.lua'),'bal')
push(z.read('_assets/kr6-desktop/strings/ru.lua'),'titles')
push((here / 'module.lua').read_bytes(),'modsrc')
push((here / 'roads.lua').read_bytes(),'roadsrc')

run('''
for _,n in ipairs({'serpent','hump.signal','klove.image_db','game_settings','love.graphics','grid_a_star'}) do package.loaded[n]={} end
KR_PATH_ALL='all'
TERRAIN_CLIFF=8;TERRAIN_ICE=16;TERRAIN_FAERIE=32;TERRAIN_NONE=0;TERRAIN_LAND=1;TERRAIN_NOWALK=256;TERRAIN_WATER=2;TERRAIN_SHALLOW=4;TERRAIN_TYPES_MASK=255;TERRAIN_PROPS_MASK=0xff00
REF_H=768 REF_W=1024
love.filesystem.load=function(n) if n=='all/constants.lua' then return function()end end if fs[n] then return loadstring(fs[n]) end return nil,'missing' end
''')
for path,name in [('lib/hump/vector-light.lua','hump.vector-light'),('lib/klua/vector.lua','klua.vector'),('all/grid_db.lua','grid_db'),('all/path_db.lua','path_db'),('all/level_utils.lua','level_utils')]:
 push(z.read(path),'src')
 run("package.loaded['%s']=assert(loadstring(src))() or true"%name)
for n in names:
 if n.startswith('kr6/data/levels/level') and n.endswith(('_grid.lua','_paths.lua','_data.lua')):
  push(z.read(n),'src')
  run("fs['%s']=src"%n)
run('''
G=require("grid_db")
P=require("path_db")
LU=require("level_utils")
store={level_name='level03',level_idx=3,level_mode=1}
''')

z.close()

run('difficulty='+str(args.difficulty)+'; prior='+str(args.prior).lower())
raw = run(r'''
local M=assert(loadstring(modsrc))()
local roads=assert(loadstring(roadsrc))()
do
 local rows={{name="spawn",wait_time=1},{name="spawn",wait_time=2},{name="spawn",wait_time=1},
  {name="event",wait_time=7},{name="spawn",wait_time=1}}
 M.cadence(rows,3,3)
 assert(rows[1].wait_time<1 and math.abs(rows[1].wait_time+rows[2].wait_time+rows[3].wait_time-4)<.00001)
 assert(rows[4].wait_time==7 and rows[5].wait_time==1)
 local ctx={pressure=10,screen=true,reinforced=0}
 local e={enemy={},health={hp=50,hp_max=100},nav_path={pi=1}}
 M.spawn(ctx,e) M.spawn(ctx,e)
 assert(e.health.hp==63 and e.health.hp_max==126 and ctx.reinforced==1)
 e._expReserve=nil e.boss=true M.spawn(ctx,e) assert(ctx.reinforced==1)
 assert(M.reserve(1501,15,true)==0 and M.reserve(251,10,true)==25)
 assert(M.reserve(250,10,true)==65 and M.reserve(250,10,false)==25)
 assert(not M.screen("campaign",1,3) and not M.screen("mission",23,4))
 local n=0
 for i=1,24 do
  if M.screen("campaign",i,4) then n=n+1 end
  if M.missions()[i] and M.screen("mission",i,4) then n=n+1 end
 end
 assert(n+2==22)
end

local b=assert(loadstring(bal))()
local title=assert(loadstring(titles))()
local enemy={}
for _,family in pairs(b.enemies) do
 if type(family)=='table' then
  for k,v in pairs(family) do if type(v)=='table' and v.hp then enemy[k]=v end end
 end
end
local function tier(v) if type(v)=='table' then return v[difficulty] or v[2] or v[1] else return v end end
local out={}
local function note(...) out[#out+1]=table.concat({...},'\t') end
local R={log=function(s) assert(not s:match('fallback'),s) end}
local originals={}
local function scan(id,mode)
 local namekey=string.format('level%02d',id)
 store.level_name=namekey;store.level_idx=id;store.level_mode=GAME_MODE_CAMPAIGN
 if mode=='frontier' or mode=='pass' then
  local info=LU.load_level(store,namekey)
  local data=roads.data(id)
  assert(#info.nav_mesh==#data.holders)
  local function visit(node,seen)
   if seen[node] then return end
   seen[node]=true
   for _,neighbor in pairs(info.nav_mesh[node]) do visit(neighbor,seen) end
  end
  for origin=1,#data.holders do
   local seen={}
   visit(origin,seen)
   for dest=1,#data.holders do assert(seen[dest],'unreachable controller target') end
  end
  for _,group in ipairs(info.required_textures) do assert(group~='go_enemies_T1') end
 end
 G:load(namekey)
 P:load(namekey,{left=-170,right=1194,bottom=0,top=768})
 if mode=='frontier' or mode=='pass' then
  assert(#P.paths==3)
  for _,path in ipairs(P.paths) do
   for _,lane in ipairs(path) do
    for _,node in ipairs(lane) do assert(G:cell_type(node.x,node.y)==TERRAIN_LAND) end
   end
  end
 end
 local cmds=readlevel(id)
 local name=title['LEVEL_'..id..'_TITLE']:gsub('^%d+%.%s*','')
 local concept=M.profiles()[id][3]
 if mode=='mission' then name=M.missions()[id].title;concept=M.missions()[id].body end
 if mode=='frontier' or mode=='pass' then
  name=roads.data(id).title
  concept=id==3 and 'Три конвоя сходятся у хранилища. В финале на 19-й секунде с севера выходит тяжёлый рыцарь.' or
    'Вожди ускоряют колонны. В одиннадцатой волне с третьей дороги идёт ледяной великан, в финале нужен резерв на Стылого князя.'
 end
 if mode=='pass' then
  concept='Два выхода, три колонны и развилка в центре. Резерв встречает второй удар на короткой дороге.'
  local design=roads.data(3)
  for _,p in ipairs(design.holders) do
   for _,road in ipairs(design.paths) do
    for _,q in ipairs(road) do
     assert((p.x-q.x)^2+(p.y-q.y)^2>51^2,'pad close to road '..p.x..' '..p.y)
    end
   end
  end
  for _,p in ipairs(design.spawn) do assert(G:cell_type(p.x,p.y)==TERRAIN_LAND,'spawn off road '..p.x..' '..p.y) end
 end
 note('CASE',mode,id,name,W:initial_gold(),concept)
 local wave,t,spawns,bosses=0,0,0,0
 local signature={}
 for _,c in ipairs(cmds) do
  if c.name~='spawn' then signature[#signature+1]=c.name..'/'..tostring(c.wait_time)..'/'..tostring(c.signal_name or c.event_name or c.wave_name or '') end
 end
 if mode=='base' then originals[id]=table.concat(signature,'|')
 elseif mode~='frontier' and mode~='pass' then assert(originals[id]==table.concat(signature,'|'),'script changed') end
 for _,c in ipairs(cmds) do
  if c.name=='manual_wave' then break end
  if c.name=='wave' then
   wave=wave+1; t=0
   local display=W:create_wave_group_from_tsv(c)
   assert(display and display.waves)
   note('W',wave)
  else
   t=t+(c.wait_time or 0)
   if c.name=='event' or c.name=='wait_signal' then note('E') end
   if c.name=='spawn' then
    for _,s in ipairs(c.spawns) do
     local k=s.enemy:sub(7)
     local unit=assert(enemy[k:gsub('_jumper_stage_%d+$',''):gsub('_stage_%d+_suicide$','')],k)
     local span=P:nodes_to_goal(s.pi,1,1)
     assert(span>0)
     local health=tier(unit.hp)
     local armor=tier(unit.armor) or 0
     if (mode=='frontier' or mode=='pass') and wave==12 then
      if id==3 and k=='dark_slayer' and s.pi==2 then health=math.max(health,math.floor(4050*(.8+.1*difficulty))); armor=math.min(armor,.65); bosses=bosses+1; assert(math.abs(t-19)<.01) end
      if id==6 and k=='troll_crusher' and s.pi==3 then health=math.max(health,math.floor(4850*(.8+.1*difficulty))); bosses=bosses+1; assert(math.abs(t-18)<.01) end
     end
     if not prior then health=health+M.reserve(health,M.percent(mode=="pass" and "frontier" or mode,id,difficulty),M.screen(mode=="pass" and "frontier" or mode,id,difficulty)) end
     local regen=mode=='base' and unit.regeneration
     note('S',t,k,s.pi,span+1,health,armor,tier(unit.magic_armor) or 0,
       tier(unit.speed)*(difficulty==4 and 1.1 or 1),math.floor(tier(unit.gold)*(difficulty==1 and 1.2 or 1)+.5),regen and (tier(regen.health) or 0)/(tier(regen.cooldown) or 1) or 0)
     spawns=spawns+1
    end
   end
  end
 end
 assert(wave==((mode=='frontier' or mode=='pass') and 12 or #M.profiles()[id][1]))
 assert(spawns>0)
 if mode=="frontier" then assert(bosses==1) end
end
for id=1,24 do scan(id,'base') end
M.install(R)
for id=1,24 do scan(id,'campaign') end
R.mission=true
for id=1,24 do if M.missions()[id] then scan(id,'mission') end end
R.mission=false
R.frontier=true
roads.install(R)
for _,id in ipairs({3,6}) do
 scan(id,'frontier')
 -- A non-campaign load must reset the remapped grid/path lookup.
 store.level_mode=GAME_MODE_IRON
 LU.load_level(store,store.level_name)
 local k='kr6/data/levels/'..store.level_name..'_paths.lua'
 local restored=assert(love.filesystem.load(k))()
 local orig=assert(loadstring(fs[k]))()
 assert(#restored.paths[1][1]==#orig.paths[1][1])
end
roads.select_pass(true)
scan(3,'pass')
roads.select_pass(false)
assert(not roads.data(3).pass)
return table.concat(out,'\n')
''',ret=True)
method('_close',None,P)(L)

cases = {}
for line in raw.splitlines():
    tag, *v = line.split("\t")
    if tag == 'CASE':
        mode, i, name, gold, concept = v
        case = cases[mode, int(i)] = dict(name=name, gold=int(gold), concept=concept, waves=[], events=0)
    elif tag == 'W':
        wave = []
        case["waves"].append(wave)
    elif tag == 'E':
        case["events"] += 1
    elif tag == 'S':
        t, kind, pi, count, hp, a, ma, speed, bounty, regen = v
        hp, a, ma, speed, bounty, regen = map(float,(hp, a, ma, speed, bounty, regen))
        assert 0 < speed and 0 <= a + ma < 2 and hp > 0
        # The average valid path node spacing is approximately 7.5 world units.
        # Both invulnerable edges and time before the first shot reduce useful contact.
        exposure = min(35, max(12, (int(count)-1)*7.5/speed * .72))
        work = (hp + min(8,exposure)*regen)/(1-.5*(a+ma))
        wave.append((float(t), float(t)+exposure, work, kind, int(pi), bounty, hp))
assert Counter(k for k,i in cases) == {"base":24, "campaign":24, "mission":7, "frontier":2, "pass":1}

def evaluate(case):
    budget = case['gold']
    details = []
    units = [s for wave in case['waves'] for s in wave]
    types = {s[3] for s in units}
    paths = {s[4] for s in units}
    changes = []
    previous = set()
    for idx, wave in enumerate(case['waves'],1):
        if not wave:
            continue
        kinds = {s[3] for s in wave}
        if previous:
            changes.append(1-len(previous & kinds)/len(previous | kinds))
        previous = kinds
        # Preemptive single-pool lower bound. Work released at or after a must
        # finish by b. Scan all releases, then deadlines in ascending order.
        required = 0
        peak = 0
        ordered = sorted(wave, key=lambda x:x[1])
        for a in {s[0] for s in wave}:
            work = 0
            peak = max(peak,sum(1 for s in wave if a <= s[0] < a+10))
            for t, b, cost, *_ in ordered:
                if t>=a:
                    work += cost
                    required = max(required,work/(b-a))
        # Buy before the wave. No income for early calls, hero damage or items.
        rate = required / (budget * .07)
        details.append(dict(idx=idx, dps=required, rate=rate, peak=peak, budget=budget, n=len(wave),
                            paths=len({s[4] for s in wave}), kinds=len(kinds)))
        budget += sum(s[5] for s in wave)
    heavy = sorted(details, key=lambda d:d["rate"],reverse=True)
    risk = statistics.mean(d['rate'] for d in heavy[:3])
    return dict(n=len(units), hp=sum(s[6] for s in units), bounty=budget-case['gold'], types=len(types),
                paths=len(paths), change=statistics.mean(changes), peak=max(d['peak'] for d in details),
                risk=risk, heavy=heavy, details=details)
stats = {k:evaluate(case) for k,case in cases.items()}

def grade(key):
    case, s = cases[key],stats[key]
    average_types = statistics.mean(d['kinds'] for d in s['details'])
    average_routes = statistics.mean(d['paths'] for d in s['details'])
    scripted = min(1,case['events']/10)
    difficulty = (3.4*math.log2(1+s['risk']) + .115*min(s['types'],12) +
                  .19*min(s['paths'],7) + .07*len(case['waves']) + .55*scripted)
    interest = (1 + .14*min(12,s['types']) + .65*average_types +
                .55*min(4,average_routes) + 1.7*s['change'] + .65*scripted)
    return [decimal(min(10,max(1,x)),1) for x in (difficulty,interest)]

def decimal(n, digits=2):
    return f"{n:.{digits}f}".replace(".",",")

labels = {'campaign':'Кампания', 'mission':'Отдельная миссия', 'frontier':'Новая карта','pass':'Перевал'}
levels = [['Режим','Уровень','Название','Волн','Стартовое золото','Врагов до','Врагов после',
           'Типов до','Типов после','Маршрутов после','Пик за 10 с до','Пик за 10 с после',
           'Сложность до / 10','Сложность после / 10','Интерес до / 10','Интерес после / 10',
           'Индекс нагрузки до','Индекс нагрузки после','Три напряжённые волны по убыванию',
           'Сумма здоровья после','Золото за врагов после','Особенность сценария']]
risks = [['Режим','Уровень','Название','Волна','Врагов','Маршрутов','Типов','Пик за 10 с',
          'Бюджет к началу','Расчётный урон в секунду','Нагрузка до','Нагрузка после',
          'Оценка запаса по модели','Особое условие']]
for key,s in stats.items():
    mode, i = key
    if mode=='base':
        continue
    c = cases[key]
    earlier = ('base',i)
    base = stats[earlier] if mode not in ('frontier','pass') else None
    d1,f1 = grade(earlier) if base else ('','')
    d2,f2 = grade(key)
    head = [labels[mode], i, c['name']]
    levels.append(head+[len(c['waves']), c['gold'],base['n'] if base else '',s['n'],
                  base['types'] if base else '',s['types'],s['paths'],base['peak'] if base else '',s['peak'],
                  d1,d2,f1,f2,decimal(base['risk']) if base else '',decimal(s['risk']),
                  ' / '.join(str(d['idx']) for d in s['heavy'][:3]),round(s['hp']),round(s['bounty']),c['concept']])
    for n,wave in enumerate(c['waves'],1):
        row = head+[n]
        if not wave:
            risks.append(row+[0,0,0,0,'','','','','Не оценено','Только сценарные события'])
            continue
        d = next(x for x in s['details'] if x['idx']==n)
        before = next(x for x in base['details'] if x['idx']==n) if base else None
        warning = ('Нужны дополнительные источники урона' if d['rate']>1.25 else
                   'Небольшой запас или дефицит' if d['rate']>=.85 else 'Есть расчётный запас')
        special = ''
        if mode in ('frontier','pass') and n==12:
            special = ('Литейщик, 4050 здоровья и не более 65% брони' if i==3 else 'Стылый князь, 4850 здоровья') + ', прорыв стоит 20 жизней'
        risks.append(row+[d['n'], d['paths'],d['kinds'],d['peak'],round(d['budget']),decimal(d['dps'],1),
                          decimal(before['rate']) if before else '',decimal(d['rate']),warning,special])
for key, data in stats.items():
    mode, i = key
    if args.difficulty==2 and mode in ('campaign','mission') and i in (9,10,12,13):
        assert data['risk'] >= stats['base',i]['risk'], f"Winter scenario under target: {key}"
assert len(levels)==35
assert len(risks)==1+sum(len(c['waves']) for (mode,i),c in cases.items() if mode!='base')
assert all(len(row)==len(report[0]) for report in (levels,risks) for row in report)
for key,case in cases.items():
    if key[0]!='base':
        assert math.isfinite(stats[key]['risk']) and stats[key]['n']>0 and case['gold']>=0
print("Difficulty",args.difficulty,"checked",len(levels)-1,"scenarios and",len(risks)-1,"waves")
if args.export:
    with args.export.open('w',encoding='utf-8-sig',newline='') as f:
        csv.writer(f,delimiter=';').writerows(levels)
if args.difficulty!=2 or args.prior: raise SystemExit(0)
for report,filename in [(levels,'levels.csv'),(risks,'risk.csv')]:
    if args.write:
        with (here/filename).open('w',encoding='utf-8-sig',newline='') as f:
            csv.writer(f,delimiter=';').writerows(report)
    with (here/filename).open(encoding='utf-8-sig',newline='') as f:
        assert list(csv.reader(f,delimiter=';')) == [[str(x) for x in row] for row in report],filename
    print(f'{filename} OK, {len(report)-1} records')
print('Highest load',sorted(((round(s['risk'],3),mode,i) for (mode,i),s in stats.items() if mode!='base'),reverse=True)[:5])

"""Run the battle career on installed wave schedules without launching the game."""
import argparse
import csv
import io
import re
import sys
import zipfile
from pathlib import Path

root = Path(__file__).resolve().parents[1]
sys.path.insert(0,str(root / "heroes"))
from lua_runtime import run

parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument("game",type=Path)
parser.add_argument("--report",type=Path)
args=parser.parse_args()
data=[]
with zipfile.ZipFile(args.game / "main.kra") as z:
    for name in sorted(z.namelist()):
        m=re.fullmatch(r"kr6/data/waves/level(\d\d)_waves_([a-z0-9_]+)\.tsv",name)
        if not m or not 1<=int(m[1])<=24:
            continue
        lines=z.read(name).decode("utf-8-sig").splitlines()
        cmds=[line.split("\t") for line in lines if line.startswith("\t")]
        total=sum(c[1] in ("wave","manual_wave") for c in cmds)
        gold=next((int(c[2]) for c in cmds if c[1]=="gold" and c[2].isdigit()),0)
        if total:
            data.append((int(m[1]),m[2],gold,total))
assert sum(1 for r in data if r[1]=="campaign")==24
schedules=",".join("{%d,'%s',%d,%d}"%x for x in data)
source="local V=(function()\n"+(root/"service.lua").read_text("utf8")+"\nend)()\n"
out=run(args.game,source+"local schedules={"+schedules+"}"+r"""
local lines={}
for _,row in ipairs(schedules) do
    local level,mode,gold,n=unpack(row)
    for tier=1,4 do
        local R={log=print,failed={},pack={trace={event=function()end},tactics={profiles={hero_bolin=true}}}}
        local e={id=1,health={hp=170,hp_max=170},unit={damage_factor=1},hero={level=1},template_name="hero_bolin"}
        local st={entities={e},tick_ts=0,player_gold=gold,wave_group_total=n,wave_group_number=0,level_difficulty=tier}
        R.battle=st V.start(R,st) V.tick(R,st)
        assert(R.roster[e].rank==0)
        local waves={}
        for i=1,n do
            st.wave_group_number=i st.tick_ts=i
            R.roster[e].xp=100000
            V.tick(R,st)
            while #waves<R.roster[e].rank do waves[#waves+1]=i end
        end
        assert(#waves==10 and waves[5]==(gold>=5000 and 1 or math.ceil(n*.8-1e-8)))
        assert(waves[10]==(gold>=5000 and 1 or math.ceil(n*.97-1e-8)))
        lines[#lines+1]=table.concat({level,mode,tier,gold,n,unpack(waves)},";")
    end
end
return table.concat(lines,"\n")
""")
rows=list(csv.reader(io.StringIO(out),delimiter=";"))
assert len(rows)==len(data)*4
print("Schedules",len(data),"tier checks",len(rows),"5000+ gold",sum(g>=5000 for _,_,g,_ in data))
print("Campaign wave counts",sorted(set(n for _,mode,_,n in data if mode=="campaign")))
if args.report:
    with args.report.open("w",encoding="utf-8-sig",newline="") as f:
        writer=csv.writer(f,delimiter=";")
        writer.writerow(["Карта","Режим","Сложность","Стартовое золото","Волн по расписанию","I","II","III","IV","V","VI","VII","VIII","IX","X"])
        writer.writerows(rows)

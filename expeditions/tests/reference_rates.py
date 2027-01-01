"""Fetch public numeric balance tables and compare basic health regeneration, without items or passives."""
import argparse
import csv
import json
import statistics
import urllib.request
from pathlib import Path

def read(url):
    req=urllib.request.Request(url,headers={"User-Agent":"Genesis-hero-balance-data/1.0"})
    with urllib.request.urlopen(req,timeout=20) as res:
        return json.load(res)

def champions():
    riot=read("https://ddragon.leagueoflegends.com/cdn/16.24.1/data/en_US/champion.json")["data"]
    dota=read("https://api.opendota.com/api/constants/heroes")
    for e in dota.values():
        ranged=e["attack_type"]=="Ranged"
        group="ranged" if ranged else "durable" if "Durable" in e["roles"] else "melee"
        for level in range(1,31):
            strength=e["base_str"]+(level-1)*e["str_gain"]
            cap=e["base_health"]+22*strength
            regen=(e["base_health_regen"] or 0)+.1*strength
            yield "Dota 2",e["localized_name"],group,level,strength,cap,regen,100*regen/cap
    for e in riot.values():
        s=e["stats"]
        group="marksman" if "Marksman" in e["tags"] else "tank" if "Tank" in e["tags"] else "other"
        for level in range(1,19):
            growth=(level-1)*(.7025+.0175*(level-1))
            cap=s["hp"]+growth*s["hpperlevel"]
            regen=(s["hpregen"]+growth*s["hpregenperlevel"])/5
            yield "LoL",e["name"],group,level,None,cap,regen,100*regen/cap

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--report",type=Path)
    args=parser.parse_args()
    rows=sorted(champions())
    for game in ("Dota 2","LoL"):
        subset=[r for r in rows if r[0]==game]
        print(game,len(subset),"rows",len({r[1] for r in subset}),"roster")
        for group in sorted({r[2] for r in subset}):
            selected=[r for r in subset if r[2]==group]
            samples=[[r[-1] for r in selected if r[3]==n] for n in (1,10,18)]
            print(group,len(samples[0]),*[round(statistics.median(x),4)for x in samples])
        for r in subset:
            if r[1] in ("Sniper","Centaur Warrunner","Huskar","Caitlyn","Garen") and r[3] in (1,10,18):
                print(r[1],r[3],*[round(v,4)for v in r[4:]if v is not None])
    if args.report:
        with args.report.open("w",encoding="utf-8-sig",newline="") as out:
            w=csv.writer(out,delimiter=";")
            w.writerow(["Игра","Герой","Группа","Уровень","Сила","ОЗ","ОЗ/с","% максимума в секунду"])
            for row in rows:
                w.writerow([str(round(n,5)).replace(".",",") if isinstance(n,float) else n for n in row])
if __name__=="__main__":
    main()

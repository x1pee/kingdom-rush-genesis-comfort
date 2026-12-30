"""Read numerical balance data and verify the hero module in a fresh Lua state."""
import argparse
import csv
import io
from pathlib import Path
from lua_runtime import run

HERE = Path(__file__).resolve().parent
MODULE = "local function load_module()\n"+(HERE/"module.lua").read_text("utf8")+"\nend\n"
BALANCE = r"""
FPS=30
local rates=load_module().rates
local b=balance().heroes
local labels=localization()
local result={}
local function metric(x)
    return type(x)=="table" and x[10] or x
end
for k,t in pairs(b) do
    if k:match("^hero_") then
        local a=t.basic_attack or t.basic_ranged or t.basic_melee
        local ult=t.ulti or t.ultimate
        assert(rates[k] and ult.cooldown and labels[k:upper().."_NAME"], k)
        table.insert(result,table.concat({
            k:sub(6),labels[k:upper().."_NAME"],t.hp_max[1],t.hp_max[10],t.armor[10],t.speed,
            metric(a.damage_min),metric(a.damage_max),a.cooldown or "-",a.max_range or 0,
            ult.cooldown,rates[k]
        },"\t"))
    end
end
table.sort(result)
return table.concat(result,"\n")
"""

# Whole kit with talents: single target, clearing groups, control and support,
# ease of use. Keep the judgment calls visible and independent from game data.
RUBRIC = {
    "ashbite": (5,5,3,5, "Урон с воздуха", "Встроенные поджог и снижение брони. Не держит проход на земле.",
        "Прикрывает раненых блокирующих бойцов ниже 35% здоровья в радиусе 95. Им +0,35 п. п./с."),
    "bolin": (3,3,3,2, "Огонь за строем", "Мины и дым требуют подготовки. Стрельба ограничена дистанцией 70–200.",
        "Раз в 4 с бьёт ближайшую цель на 70–200, если союзник держал её 1 с. На уровне 10 это 35 физического урона."),
    "connor": (5,4,2,3, "Штурм и риск", "Урон навыков растёт ниже 40% здоровья. Родное возрождение имеет откат 180 с.",
        "Ниже 40% здоровья +0,50 п. п./с. При достижении 40% лечение продолжается с базовой скоростью."),
    "drakkan": (4,5,4,4, "Магия и переброска", "Телепорт и метеоры помогают на двух дорогах. Клон живёт только 10 с.",
        "У боевого двойника в радиусе 160 +0,55 п. п./с, у героя рядом с ним +0,20 п. п./с."),
    "faustus": (4,5,5,4, "Яд и ослабление", "Базовая атака усиливает входящий урон по цели. Для подъёма мертвецов нужны убийства в газе.",
        "Свои оживлённые мертвецы двух размеров в радиусе 140 получают +0,65 п. п./с. Время их жизни прежнее."),
    "gerald": (3,3,5,5, "Оборона отряда", "Блок и талант на 3% здоровья в секунду уже сильны. Рассеянный строй хуже использует броню.",
        "В радиусе 105 блокирующим союзникам +0,45 п. п./с, самому герою +0,20 п. п./с при наличии такого союзника."),
    "ignus": (3,5,2,3, "Ближний бой по площади", "Чистый урон и лечение при применении умений. Без брони опасны длинные дуэли.",
        "После выхода из блока на 2 с получает +0,60 п. п./с для перехода к следующей группе. Ниже 60% здоровья после 2 с блока бьёт на 31 ед. раз в 5 с на ур. 10."),
    "illiana": (4,4,4,3, "Стрелок и дракон", "Групповое оглушение и огонь по дороге. Минимальный запас здоровья и зависимость от дистанции.",
        "При наличии блокирующего союзника в радиусе 165 получает +0,45 п. п./с, пока сама не в блоке."),
    "malik": (3,5,3,3, "Разрушитель строя", "Молот бьёт по площади. Без брони опасна долгая схватка с одиночной целью.",
        "После 2 с блока +0,50 п. п./с. С 3-й секунды против цели с запасом здоровья от 150% своего наносит 36 физического урона раз в 7 с на уровне 10."),
    "myriath": (3,4,3,2, "Иллюзии", "Иллюзии взрываются при гибели. Малая дальность и отсутствие брони усложняют позиционирование.",
        "Рядом с боевой иллюзией в радиусе 130 герою +0,75 п. п./с, копиям +0,95 п. п./с. Раз в 5 с бьёт цель копии в радиусе 175 на 24 ед. на ур. 10."),
    "oni": (5,3,2,3, "Дуэлянт", "Лечение атаками требует удерживать одну цель. Уязвим при частой смене врага.",
        "С 1-й до 4-й секунды удержания одной цели +0,40 п. п./с до выхода на родной вампиризм."),
    "osnir": (3,4,5,3, "Мобильный контроль", "Атака на ходу, оглушение и призыв стража. Для максимальной отдачи нужно менять позицию.",
        "В радиусе 120 бойцы подкрепления в бою получают +0,55 п. п./с."),
    "princess": (4,3,3,2, "Уклонение и ответный удар", "90% уклонения сильно меняют результат дуэли. Обычная атака слаба, а магия опасна.",
        "При реальной потере здоровья отвечает блокируемому врагу раз в 4 с. На уровне 10 это 28 физического урона."),
    "rhodes": (3,4,4,4, "Удержание позиции", "Высокая броня и собственное лечение. Скорость 40 ограничивает смену дороги.",
        "После 3 с непрерывного блока союзникам с менее чем половиной здоровья в радиусе 90 даёт +0,55 п. п./с."),
    "zefira": (4,4,5,3, "Манёвр и ослабление", "Снижает сопротивления врагов и усиливает атаку после рывка. Небольшой запас здоровья.",
        "После перемещения на 100 от исходной боевой точки +0,65 п. п./с на 4 с. Новая точка отсчёта там, где сработал бонус."),
}

HEADER = ["Герой","ID","Роль","Индекс силы из 100","Простота игры из 5","Одна цель из 5",
          "Группы из 5","Контроль и помощь из 5","Здоровье ур. 1","Здоровье ур. 10",
          "Броня ур. 10, %","Физическая стойкость ур. 10","Скорость","Базовая атака",
          "Средний удар ур. 10","Интервал, с","Урон в секунду (один удар за интервал)",
          "Макс. дальность выстрела","Откат ульты, с","Базовое лечение мода, % в секунду",
          "Лечение за 10 с на ур. 10, HP","Возможности и риск","Условная прибавка в бою"]

def number(n):
    return f"{float(n):.2f}".rstrip("0").rstrip(".").replace(".",",")

def calculate(root):
    chunks = [("balance","kr6/data/balance/balance.lua"),("localization","_assets/kr6-desktop/strings/ru.lua")]
    values=run(root, MODULE+BALANCE, chunks)
    rows=[]
    for line in values.splitlines():
        key,name,h1,h10,armor,speed,lo,hi,cd,reach,ult,rate=line.split("\t")
        single,area,support,ease,role,risk,change=RUBRIC[key]
        ehp=int(h10)/(1-float(armor))
        power=6*single + 5*area + 4*support + 15*min(1,ehp/600) + 10*min(1,int(speed)/100)
        damage=(float(lo)+float(hi))/2
        interval=number(cd) if cd!="-" else "н/д"
        dps=number(damage/float(cd)) if cd!="-" else "н/д"
        rows.append([name.capitalize(),"hero_"+key,role,round(power,1),ease,single,area,support,h1,h10,
                     number(100*float(armor)),number(ehp),speed,"дальняя" if int(reach) else "ближняя",
                     number(damage),interval,dps,reach,ult,number(rate),int(int(h10)*float(rate)/10+1e-8),risk,change])
    assert len(rows)==len(RUBRIC)==15
    assert {r[1][5:] for r in rows}==RUBRIC.keys()
    rows.sort(key=lambda r:(-r[3],r[0]))
    out=io.StringIO(newline="")
    writer=csv.writer(out,delimiter=";")
    writer.writerow(HEADER)
    for row in rows:
        row[3]=number(row[3])
        writer.writerow(row)
    return out.getvalue().encode("utf-8-sig")

if __name__=="__main__":
    p=argparse.ArgumentParser()
    p.add_argument("game",type=Path,help="Local installation directory containing lua51.dll and main.kra")
    p.add_argument("--write",action="store_true",help="Regenerate heroes.csv instead of checking it")
    args=p.parse_args()
    run(args.game,MODULE+(HERE/"test.lua").read_text("utf8"))
    data=calculate(args.game)
    path=HERE/"heroes.csv"
    if args.write:
        path.write_bytes(data)
    if path.read_bytes()!=data:
        raise SystemExit("heroes.csv differs from current game balance or rubric")
    print("15 heroes checked against the installed balance and recovery module")

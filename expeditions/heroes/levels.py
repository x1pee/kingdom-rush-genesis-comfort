"""Independent campaign inventory. No images or game code are copied to the report."""
import csv
import io
import re
import sys
import zipfile
from pathlib import Path
from lua_runtime import run

HERE=Path(__file__).parent
LEVELS=range(1,25)
SCRIPT=r"""
local out={}
local strings=lang()
for i=1,24 do
    local board=_G["map"..i]()
    local paths=_G["routes"..i]().paths
    local layers,names,holders=0,{},0
    local minlen,maxlen=1e6,0
    local entries,ends={},{}
    for idx,route in ipairs(paths) do
        local lane=route[1]
        local len=0
        for j=2,#lane do
            local a,b=lane[j-1],lane[j]
            len=len+math.sqrt((a.x-b.x)^2+(a.y-b.y)^2)
        end
        entries[idx]=string.format("%d/%d",lane[1].x,lane[1].y)
        ends[idx]=string.format("%d/%d",lane[#lane].x,lane[#lane].y)
        minlen,maxlen=math.min(minlen,len),math.max(maxlen,len)
    end
    for _,e in ipairs(board.entities_list) do
        local name=e.template or ""
        if name=="decal_background" then layers=layers+1 end
        if name:match("^tower_holder") then holders=holders+1 end
        if name:match("^controller_stage") or name:match("^tower_stage") or name:match("boss_stage") or name:match("^aura_stage") then
            names[name]=true
        end
    end
    local tags={}
    for name in pairs(names) do tags[#tags+1]=name end
    table.sort(tags)
    out[i]=table.concat({strings["LEVEL_"..i.."_TITLE"],#paths,layers,holders,table.concat(tags,","),table.concat(entries,","),table.concat(ends,",")},"\t")
end
return table.concat(out,"\n")
"""


def inspect(root):
    chunks=[("lang","_assets/kr6-desktop/strings/ru.lua")]
    for i in LEVELS:
        chunks.extend([(f"map{i}",f"kr6/data/levels/level{i:02}_data.lua"),(f"routes{i}",f"kr6/data/levels/level{i:02}_paths.lua")])
    data=run(root,SCRIPT,chunks).splitlines()
    assert len(data)==24
    with zipfile.ZipFile(root/"main.kra") as z:
        for i,line in enumerate(data,1):
            title,n,layers,holders,tags,origins,exits=line.split("\t")
            lines=z.read(f"kr6/data/waves/level{i:02}_waves_campaign.tsv").decode("utf-8-sig").splitlines()
            rows=[ln.split("\t") for ln in lines if ln.startswith("\t")]
            header=next(r for r in rows if r[1]=="column_names")
            routes={j:int(c.split(":")[0]) for j,c in enumerate(header) if re.fullmatch(r"[0-9]+:([*]|[0-9]+)",c.strip())}
            wave=0
            reading=False
            pressure={}
            roster=set()
            for row in rows:
                if row[1]=="wave":
                    wave+=1
                    reading=True
                if row[1] in ("manual_wave","manual_wave_repeat"):
                    reading=False
                if not reading:
                    continue
                group=pressure.setdefault(wave,set())
                for j,path in routes.items():
                    if j<len(row) and re.fullmatch(r"[a-z][a-z_0-9]+",row[j].strip()):
                        group.add(path)
                        roster.add(row[j].strip())
            yield i,title.split(". ",1)[-1].replace("Ë","Ё"),n,layers,holders,tags,origins,exits,sum(r[1]=="wave" for r in rows),max(map(len,pressure.values())),len(roster),next(r[2] for r in rows if r[1]=="gold")


# Difficulty and interest reflect the topology and encounter design, not win rates.
STYLES = [
    (1,2,"Солнечный зелёный луг, деревня и массивная каменная стена со стройкой слева.",
     "Одна основная дорога позволяет увидеть эффект каждой покупки. Мало причин менять план."),
    (1,3,"Парадный сад академии, бирюзовые каналы и белые арки с парными статуями.",
     "Два близких выхода заставляют распределять огонь. Телепорты добавляют повод следить за второй дорогой."),
    (2,3,"Сельская долина между утёсом и рекой. Два деревянных моста, пшеница и пасеки.",
     "Потоки с мостов пересекаются и расходятся. Первые вороны требуют прикрытия воздуха."),
    (2,4,"Коричневый карьер, резные ворота, отвалы породы, светлая дорога и вода по краям.",
     "Изгибы выгодны для плотного огня. Подрыв стены меняет приоритеты, пока кран отвлекает от основного хода."),
    (3,4,"Ночная деревня в корнях. Мятные тропы, синие кроны и янтарные окна.",
     "Центр обслуживает несколько направлений, но у левого края два выхода. Волки на коротком пути проверяют запас обороны."),
    (3,5,"Лесная поляна с одинокой кривой башней под лиловой кровлей и прудом в глубине.",
     "Три подхода к одной башне дают выбор между сильным центром и ранним перехватом на каждой дороге."),
    (3,4,"Лесная опушка, конный загон и палатки, вытянутые параллельные дороги.",
     "Боковые заходы прячутся за зеленью. Резерв у развилки полезнее равномерного усиления всего фронта."),
    (4,5,"Переход от зелёного поля к вытоптанному городу у красных ворот. Среднюю часть достраивают игровые слои.",
     "Фазы осады меняют глубину обороны. Катапульта и разные конечные точки заставляют переносить внимание."),
    (3,4,"Подземный каменный мост над провалом, боковые колонны и один луч верхнего света.",
     "Главный коридор прост, но дополнительные подходы троллей сокращают время реакции. Впечатление одной дороги обманчиво."),
    (4,5,"Ледяное логово. Светящийся бирюзовый лёд, белые тропы и почти чёрная кромка пещеры.",
     "Переходы между прорубями нарушают предсказуемое движение. Позиция у выхода может быть важнее длинной простреливаемой дуги."),
    (5,5,"Тёмное гнездо с зеленоватой дымкой, паутиной и бледными тропами к центральной площадке.",
     "Оборона лагеря с нескольких сторон при малом стартовом запасе. Спуск пауков делает локальный резерв необходимым."),
    (4,5,"Ярусная деревня на деревянных настилах с красной кожей, бивнями и пятнами снега.",
     "Лифт и спуски разделяют бой на этажи. Выгодно заранее прикрыть выходы, пока тролли ещё на верхней дороге."),
    (5,5,"Симметричная площадка из белого камня, круглый обелиск, бирюзовые каналы и разрывы в полу.",
     "Короткие заходы к центральной башне сочетаются с длинными флангами. Сильный центр нужно защищать от прорыва."),
    (3,3,"Осенняя деревня в золотой листве. Каменная мостовая пересекает грунтовые дороги возле кузницы.",
     "Набор врагов сужается, зато приходится оценивать ценность местных построек на двух пересекающихся маршрутах."),
    (4,4,"Болотистое предместье, деревянная переправа и две каменные дороги к фиолетовым знамёнам.",
     "Болотные выходы и некроманты отвлекают от двух ворот. Сильная позиция у центра не всегда спасает дальний проход."),
    (4,4,"Золотой лес с огромным деревом, голубой водой и несколькими длинными петлями.",
     "Петли дают повторный обстрел, но ответвления ведут к разным краям. Локальная угроза у дерева ломает привычную расстановку."),
    (4,5,"Светлая крепость между янтарным лесом и обугленными руинами. По обе стороны видны ряды укреплений.",
     "Две линии фронта и нижняя дорога сходятся рядом с паладинами. Дуэль и конница создают естественные моменты для переброски."),
    (5,5,"Одна геометрия показана в светлой и вулканической версиях с фиолетовыми и алыми порталами.",
     "Открытие порталов меняет состав и направление потоков. Эффект сильнее всего, когда резерв успевает сменить позицию до прорыва."),
    (3,4,"Зелёный берег с длинным мостом слева и разрытым перекрёстком перед ним.",
     "Все подходы сходятся к мосту. Узкое место надёжно, однако скопление врагов даёт шанс для сильных атак по площади."),
    (4,4,"Закрытый листвой лабиринт. В просветах между кронами видны разветвлённые грунтовые дороги.",
     "Два западных выхода и заходы с разных краёв наказывают за позднее перемещение. Густота крон может скрывать связь дорожек."),
    (5,5,"Палаточный лагерь, красные флажки, деревянная арена и частокол на утоптанной земле.",
     "Короткие маршруты внутри лагеря и длинные внешние подходы конкурируют за огонь. Внутренние спавны требуют запаса по времени."),
    (4,4,"Сумеречный лес с золотыми окнами и светлой развилкой перед ратушей в стволе дерева.",
     "Синие дорожки ведут к ярко выраженной цели, а боковые подходы заставляют отвести часть сил с главной ветки."),
    (4,5,"Светящееся кольцо на фоне ночного леса. Рунические камни образуют второй ритм вокруг площадки.",
     "Длинная дуга и короткие боковые атаки требуют разных башен. Размещение друида меняет ценность каждого фланга."),
    (5,5,"Бирюзовая гавань с куполами, расходящимися мостами и тёмными следами порчи на белой мостовой.",
     "Восточный и южные подходы сходятся перед двумя выходами. Центральный узел приходится делить между быстрыми врагами и элитой."),
]


def calculate(root):
    output=io.StringIO(newline="")
    writer=csv.writer(output,delimiter=";")
    writer.writerow(["№","Уровень","Волн кампании","Стартовое золото","Маршрутов в paths","Макс. путей за волну",
                     "Типов противников в обычных волнах","Слоёв decal_background","Сложность из 5","Интерес из 5",
                     "Визуальный мир","Тактический выбор и риск"])
    assert len(STYLES)==24
    for i,name,paths,layers,_,_,_,_,waves,peak,types,gold in inspect(root):
        assert min(int(paths),int(layers),waves,peak,types)>0
        writer.writerow([i,name,waves,gold,paths,peak,types,layers,*STYLES[i-1]])
    return output.getvalue().encode("utf-8-sig")


if __name__=="__main__":
    import argparse
    parser=argparse.ArgumentParser()
    parser.add_argument("game",type=Path)
    parser.add_argument("--write",action="store_true")
    args=parser.parse_args()
    data=calculate(args.game)
    target=HERE/"levels-style.csv"
    if args.write:
        target.write_bytes(data)
    if target.read_bytes()!=data:
        raise SystemExit("levels-style.csv differs from campaign data or visual review")
    print("24 stage records checked")

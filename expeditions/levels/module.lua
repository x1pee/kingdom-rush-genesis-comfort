-- Companion wave director. No files are patched. Input is the game's parsed wave database.
-- Profile: intensity per wave (0 = original clocks, 1..3 = 6, 12, 18% tighter),
-- then escorts {wave, path, local unit, requested count, starting row fraction}.
-- Only units seen on that route, and only on rows already using that route.
local M = {}
local profiles = {
 [1] = {"00123", {
   {3,1,"bandit",2,.5},{4,1,"bandit",3,.1},{5,1,"blackguard",1,.3},{5,1,"bandit",2,.7}},
   "Первые две волны знакомят с управлением. С третьей бандиты расходуют блоки перед выходом брони."},
 [2] = {"01213223", {
   {2,4,"bandit",3,.1},{3,2,"shadow_archer",2,.4},{4,4,"blackguard",2,.1},
   {5,2,"shadow_archer",2,.3},{5,3,"bandit",4,.5},{6,2,"bandit",4,.1},
   {7,1,"blackguard",2,.1},{8,2,"shadow_blades",4,.5},{8,1,"blackguard",2,.2}},
   "Лучи обстрела расходятся на два фланга. В седьмой волне бронированный заслон прикрывает рывок клинков."},
 [3] = {"0122313213", {
   {2,2,"shadow_blades",3,.5},{3,1,"blackguard",2,.2},{4,2,"crow",5,.5},
   {5,4,"bandit",5,.1},{6,2,"shadow_blades",3,.4},{7,1,"bandit",5,.2},
   {7,2,"crow",5,.6},{8,3,"blackguard",2,.2},{9,4,"shadow_archer",3,.6},
   {10,1,"blackguard",2,.5},{10,2,"shadow_blades",4,.5},{10,1,"crow",5,.65}},
   "За налётами ворон идут наземные группы. В седьмой волне оставьте бойцов у дороги, в финале прикройте оба направления от воздуха."},
 [4] = {"011221032132", {
   {2,2,"bandit",4,.25},{3,2,"shadow_archer",3,.4},{4,1,"blackguard",2,.1},
   {5,1,"shadow_blades",3,.4},{5,2,"shadow_archer",3,.55},{6,1,"bandit",4,.4},
   {8,3,"goblin",6,.4},{8,1,"crow",4,.15},{9,2,"blackguard",2,.1},
   {10,3,"orc_warrior",3,.4},{11,1,"shadow_blades",5,.5},{11,2,"crow",5,.6},
   {12,3,"orc_shaman",1,.3},{12,2,"shadow_archer",3,.55}},
   "До открытия третьего пути лучники давят на правый фланг. После паузы орки наступают под прикрытием налёта."},
 [5] = {"011232132131223", {
   {2,1,"bandit",4,.3},{3,3,"crow",3,.5},{4,2,"blackguard",2,.1},
   {5,1,"wulf",6,.5},{5,4,"shadow_blades",3,.2},{6,3,"wulf",5,.5},
   {7,1,"orc_shaman",1,.3},{8,1,"crow",5,.5},{8,4,"worg",3,.4},
   {9,1,"shadow_blades",5,.6},{10,5,"worg",2,.55},{11,5,"goblin",6,.15},
   {12,3,"orc_wildling",3,.3},{13,2,"shadow_archer",3,.3},{14,5,"goblin",5,.55},
   {15,1,"orc_warrior",4,.2},{15,5,"worg",4,.6}},
   "Стаи догоняют заслон. С восьмой волны короткие налёты отвлекают от волков, в конце опаснее пятый путь."},
 [6] = {"011223121323213", {
   {2,3,"blackguard",2,.1},{3,2,"wulf",5,.55},{4,3,"headhunter",1,.4},
   {5,3,"blackguard",3,.15},{6,2,"wulf",6,.55},{6,1,"orc_shaman",1,.45},
   {7,3,"shadow_archer",4,.4},{8,2,"crow",4,.4},{9,1,"shadow_blades",6,.6},
   {10,1,"orc_shaman",2,.25},{11,3,"orc_warrior",4,.1},{12,2,"crow",6,.55},
   {12,3,"headhunter",2,.3},{13,1,"orc_warrior",4,.2},{14,2,"wulf",6,.6},
   {15,3,"orc_shaman",2,.2},{15,1,"shadow_archer",5,.5},{15,2,"crow",6,.6}},
   "Шаманы поддерживают тяжёлую колонну, а стая идёт следом за воздушной группой. В конце понадобятся резервы у всех трёх дорог."},
 [7] = {"012132231231213", {
   {2,4,"goblin",5,.25},{3,1,"worg",3,.5},{4,1,"goblin",5,.3},
   {5,3,"shadow_archer",3,.45},{6,4,"wulf",6,.5},{7,2,"orc_warrior",3,.1},
   {8,1,"crow",5,.45},{9,4,"rider_goblin",2,.15},{10,1,"worg",4,.6},
   {11,2,"orc_shaman",1,.4},{11,1,"rider_goblin",3,.4},{12,3,"headhunter",2,.3},
   {13,2,"blackguard",3,.2},{14,1,"crow",4,.45},{15,2,"orc_warrior",4,.2},
   {15,4,"rider_goblin",4,.45},{15,1,"worg",5,.6}},
   "Всадники и волки выходят вслед за ограми. Три коротких атаки перед финалом вынуждают выбирать момент для перезарядки."},
 [8] = {"011102231232310", {
   {2,2,"goblin",5,.3},{3,1,"orc_warrior",3,.2},{4,2,"shadow_archer",3,.3},
   {6,3,"orc_warrior",3,.25},{7,4,"rider_goblin",3,.45},{8,4,"orc_shaman",1,.3},
   {8,3,"shadow_blades",4,.6},{9,3,"crow",4,.45},{10,4,"rider_goblin",3,.3},
   {11,3,"shadow_archer",3,.4},{11,4,"goblin",5,.55},{12,4,"crow",5,.55},
   {13,3,"orc_warrior",4,.15},{13,4,"orc_shaman",1,.35},{14,4,"wulf",6,.45}},
   "После смены входов на пятой волне гоните всадников от шаманов. Главный штурм перенесён на предпоследнюю пару волн, финал оставлен боссу."},
 [9] = {"023232321231213", {
   {2,1,"troll_warrior",4,.4},{2,1,"troll_champion",2,.12},{3,1,"troll_champion",3,.1},{3,2,"troll_warrior",5,.32},{4,2,"troll_warrior",4,.5},
   {5,6,"troll_warrior",7,.25},{5,4,"troll_warrior",8,.35},{6,7,"troll_glider",3,.35},{7,2,"troll_warrior",4,.25},
   {7,8,"troll_glider",3,.5},{8,4,"troll_warrior",5,.4},{9,2,"troll_champion",1,.3},
   {10,7,"troll_glider",4,.55},{11,1,"troll_warrior",4,.35},{12,2,"troll_champion",2,.1},
   {12,2,"troll_crusher",1,.3},{13,2,"troll_warrior",4,.6},{14,8,"troll_glider",4,.35},{15,2,"troll_champion",2,.1},{15,2,"troll_crusher",1,.1},
   {15,7,"troll_glider",4,.5},{15,4,"troll_warrior",5,.4}},
   "Воздушная угроза чередуется с плотными колоннами на земле. В тринадцатой волне воины перехватывают свободных защитников."},
 [10] = {"012213231321231", {
   {2,4,"troll_warrior",4,.4},{2,5,"troll_champion",2,.1},{3,1,"troll_champion",2,.1},{4,1,"troll_glider",4,.55},
   {5,5,"troll_pathfinder",2,.45},{6,5,"troll_champion",2,.1},{7,4,"troll_warrior",5,.5},
   {8,3,"troll_warrior",4,.35},{9,4,"troll_glider",3,.45},{10,1,"troll_pathfinder",3,.5},{10,1,"troll_champion",2,.25},
   {11,6,"troll_warrior",4,.3},{11,1,"troll_glider",3,.6},{12,2,"frost_baiter",3,.5},
   {13,5,"troll_champion",2,.2},{13,5,"frost_icecaller",1,.45},{14,1,"troll_glider",5,.5},{14,5,"troll_pathfinder",3,.4},
   {15,3,"troll_warrior",4,.4}},
   "Группы следопытов пользуются паузами после налёта. Начиная с десятой волны держите часть контроля для второй половины колонны."},
 [11] = {"011212131322023", {
   {2,2,"spiderling",6,.4},{3,4,"giant_spider",3,.15},{4,7,"giant_spider",2,.35},
   {5,8,"spiderling",5,.5},{6,6,"leaper_spider",3,.45},{7,2,"giant_spider",3,.25},
   {8,3,"spiderling",8,.35},{8,2,"giant_spider",3,.15},{9,7,"leaper_spider",2,.5},
   {10,6,"leaper_spider",3,.45},{11,4,"spiderling",6,.2},{12,8,"leaper_spider",3,.55},
   {14,5,"giant_spider",3,.25},{15,1,"spiderling",6,.3},{15,7,"leaper_spider",3,.6}},
   "Рой заполняет проход перед прыгунами. Тринадцатая волна сохраняет сценарную паузу, после которой снова нужен урон по площади."},
 [12] = {"011202231321232", {
   {2,7,"troll_warrior",4,.45},{3,2,"frost_baiter",2,.45},{4,1,"troll_champion",3,.1},{4,7,"troll_warrior",6,.3},{4,2,"troll_chieftain",1,.1},
   {6,2,"troll_pathfinder",3,.35},{7,11,"troll_glider",4,.45},{7,9,"troll_warrior",4,.2},
   {8,2,"frost_baiter",3,.5},{9,8,"troll_warrior",4,.45},{10,1,"troll_champion",2,.1},
   {10,10,"troll_glider",3,.55},{10,2,"troll_chieftain",1,.25},{11,8,"troll_warrior",5,.45},{12,2,"troll_pathfinder",3,.45},
   {13,1,"troll_champion",2,.15},{14,11,"troll_glider",5,.45},{14,2,"frost_baiter",3,.4},
   {15,8,"troll_warrior",5,.4},{15,2,"troll_pathfinder",3,.5},{15,1,"troll_champion",3,.2},{15,8,"troll_crusher",1,.3}},
   "Волны с вождями получают прикрытие. Воздух подключается с разных сторон, поэтому одно дальнее укрепление не решит задачу."},
 [13] = {"011221321323210", {
   {1,4,"troll_champion",2,.3},{2,3,"troll_warrior",4,.35},{3,2,"troll_warrior",4,.4},{4,4,"troll_champion",2,.1},
   {5,1,"troll_pathfinder",3,.5},{6,3,"frost_baiter",3,.35},{7,1,"troll_champion",2,.15},
   {7,3,"troll_pathfinder",3,.5},{8,4,"troll_warrior",5,.45},{9,1,"frost_baiter",3,.4},
   {10,2,"troll_champion",2,.2},{11,3,"troll_warrior",5,.3},{11,1,"troll_chieftain",1,.35},{11,1,"troll_champion",2,.12},{12,4,"frost_baiter",3,.55},
   {12,2,"troll_champion",2,.1},{13,1,"troll_pathfinder",3,.45},{13,2,"troll_champion",3,.2},{13,4,"troll_crusher",1,.45},{13,4,"troll_chieftain",1,.25},{14,4,"troll_warrior",6,.4},
   {14,2,"frost_baiter",3,.55}},
   "Смена флангов перед бурей. С двенадцатой волны за чемпионами вступают приманки. Специальные полёты и последняя волна идут по сценарию."},
 [14] = {"012123231231323", {
   {2,3,"brigand",3,.3},{3,1,"brigand",3,.35},{4,3,"shadow_archer",3,.5},
   {5,4,"brigand",3,.2},{6,4,"dark_sapper",1,.45},{7,2,"gargoyle",2,.5},
   {8,3,"shadow_archer",3,.15},{8,2,"gargoyle",2,.55},{9,2,"brigand",3,.25},
   {10,1,"shadow_archer",3,.4},{11,3,"gargoyle",3,.55},{12,1,"tainted_wolf",4,.6},
   {13,4,"dark_sapper",1,.25},{13,2,"tainted_wolf",4,.4},{14,1,"gargoyle",3,.45},
   {15,2,"shadow_archer",3,.4},{15,4,"tainted_wolf",4,.6}},
   "Начиная с третьей волны воздушные группы получают наземное сопровождение. На восьмой волне стрелки задерживают защитников перед волчьей стаей."},
 [15] = {"012230132012310", {
   {2,4,"brigand",4,.5},{3,4,"brigand",3,.2},{4,2,"shadow_archer",3,.4},
   {5,1,"tainted_wolf",4,.5},{5,4,"brigand",3,.2},{7,3,"dark_sapper",1,.35},
   {8,1,"brigand",4,.2},{8,1,"shadow_archer",2,.6},{9,3,"gargoyle",3,.5},
   {11,2,"gargoyle",3,.4},{12,4,"tainted_wolf",4,.55},{13,1,"dark_sapper",1,.3},
   {13,2,"shadow_archer",4,.45},{14,4,"tainted_wolf",2,.45}},
   "Две атаки по краям разделяют силы перед некромантом. На шестой, десятой и пятнадцатой волнах темп диктует сама крепость."},
 [16] = {"012201320012323", {
   {2,5,"tainted_wolf",3,.5},{3,2,"brigand",3,.2},{4,4,"shadow_archer",3,.4},
   {6,3,"tainted_wolf",3,.5},{7,1,"brigand",4,.15},{7,2,"tainted_wolf",3,.55},
   {8,2,"brigand",3,.2},{11,4,"dark_sapper",1,.3},{12,6,"brigand",3,.25},
   {13,1,"shadow_archer",3,.4},{13,5,"tainted_wolf",3,.55},{14,2,"brigand",3,.2},
   {15,4,"shadow_archer",3,.35},{15,3,"tainted_wolf",3,.6}},
   "Всадникам помогают мелкие отвлекающие отряды. Передышка на девятой и десятой волнах сохраняет время на перестройку."},
 [17] = {"011232132321323", {
   {2,3,"shadow_archer",3,.35},{3,1,"brigand",3,.3},{4,4,"tainted_wolf",4,.5},
   {5,1,"dark_knight",1,.1},{5,3,"tainted_wolf",3,.55},{6,4,"gargoyle",3,.45},
   {7,3,"shadow_archer",3,.35},{8,1,"dark_sapper",1,.3},{8,3,"tainted_wolf",4,.5},
   {9,5,"gargoyle",3,.45},{10,2,"gargoyle",3,.45},{10,3,"brigand",4,.25},
   {11,1,"dark_knight",1,.1},{12,4,"tainted_wolf",3,.5},{13,5,"dark_sapper",1,.3},
   {13,6,"dark_knight",1,.1},{14,3,"shadow_archer",3,.4},{15,4,"tainted_wolf",4,.55},
   {15,5,"gargoyle",4,.45},{15,1,"dark_knight",1,.15}},
   "Медленные рыцари стягивают огонь к центру. С флангов тем временем заходят волки и горгульи. Одну способность стоит приберечь до конца."},
 [18] = {"011221232012310", {
   {2,1,"brigand",3,.3},{3,2,"shadow_archer",3,.45},{4,1,"gargoyle",3,.5},
   {5,8,"dark_knight",1,.1},{6,9,"brigand",3,.35},{7,4,"gargoyle",3,.45},
   {8,4,"dark_knight",1,.1},{8,8,"shadow_archer",3,.45},{9,5,"brigand",4,.4},
   {11,12,"demon_hound",3,.5},{12,12,"demon_spawn",4,.2},{13,1,"gargoyle",3,.45},
   {13,12,"demon_hound",3,.55},{14,10,"demon_spawn",4,.3},{14,9,"demon_hound",3,.55}},
   "У первой армии усилены фланги, у демонов быстрый второй эшелон. Переход на десятой волне и развязка сохраняют исходный ритм."},
 [19] = {"012132231321323", {
   {2,4,"shadow_blades",4,.45},{3,2,"blackguard",3,.2},{4,1,"shadow_archer",3,.5},
   {5,1,"crow",5,.5},{5,4,"shadow_blades",4,.6},{6,2,"headhunter",2,.4},
   {7,4,"blackguard",3,.2},{8,1,"crow",5,.5},{8,5,"shadow_blades",4,.6},
   {9,2,"trickster",2,.35},{10,1,"shadow_archer",3,.5},{10,4,"headhunter",2,.35},
   {11,3,"bandit",6,.25},{12,5,"shadow_blades",4,.5},{13,4,"trickster",2,.4},
   {14,1,"crow",4,.4},{15,2,"blackguard",4,.1},{15,4,"shadow_blades",5,.5},
   {15,5,"headhunter",2,.4}},
   "Пока медведи удерживают бойцов, клинки прорываются по краю. В конце лёгкие налёты сменяются плотным наземным штурмом."},
 [20] = {"012213231323123", {
   {2,1,"shadow_blades",4,.55},{3,2,"bandit",5,.3},{4,6,"shadow_blades",4,.5},
   {5,3,"trickster",2,.35},{6,5,"shadow_blades",4,.5},{6,2,"blackguard",3,.1},
   {7,7,"shadow_blades",4,.5},{8,2,"crow",5,.4},{8,4,"trickster",2,.35},
   {9,1,"shadow_archer",3,.45},{10,2,"shadow_blades",4,.55},{10,7,"blackguard",3,.1},
   {11,5,"headhunter",2,.4},{12,6,"shadow_blades",4,.6},{12,1,"crow",4,.45},
   {13,2,"trickster",2,.4},{14,7,"shadow_blades",4,.5},{15,5,"shadow_archer",4,.4},
   {15,6,"headhunter",2,.35},{15,2,"crow",5,.55}},
   "Ложная атака оборачивается ударом в нескольких местах. Тяжёлые цели задерживают бой, а у дальних путей появляются стрелки и вороны."},
 [21] = {"011222131322310", {
   {2,1,"shadow_blades",5,.45},{3,1,"bandit",6,.35},{4,12,"shadow_archer",4,.4},
   {5,2,"shadow_blades",5,.5},{6,5,"shadow_blades",4,.45},{7,5,"headhunter",2,.35},
   {8,1,"crow",5,.45},{8,2,"blackguard",3,.15},{9,4,"blackguard",3,.25},
   {10,1,"shadow_archer",4,.35},{10,5,"shadow_blades",4,.55},{11,2,"crow",5,.5},
   {12,3,"trickster",2,.4},{13,2,"blackguard",3,.2},{14,1,"crow",5,.5},
   {14,4,"trickster",2,.35},{14,5,"shadow_blades",5,.6}},
   "В первые минуты клинки и стрелки пользуются боковыми тропами. На восьмой и четырнадцатой волнах отвлекающий налёт прикрывает наземный удар."},
 [22] = {"011212302132323", {
   {2,2,"twilight_shredder",5,.4},{3,1,"twilight_harasser",3,.45},{4,3,"twilight_harasser",3,.4},
   {5,2,"twilight_shredder",5,.25},{6,3,"twilight_dasher",3,.55},{7,1,"twilight_dasher",3,.5},
   {7,2,"twilight_darkwing",3,.45},{9,3,"twilight_harasser",3,.35},{10,5,"twilight_shredder",6,.3},
   {11,2,"twilight_darkwing",4,.45},{11,1,"twilight_dasher",3,.55},{12,3,"twilight_shredder",6,.3},
   {13,1,"twilight_harasser",3,.35},{13,4,"twilight_darkwing",3,.45},{14,2,"twilight_dasher",4,.55},
   {15,5,"twilight_shredder",6,.25},{15,3,"twilight_darkwing",4,.45},{15,1,"twilight_dasher",4,.55}},
   "После знакомства с рывками враг сочетает их с полётами. Восьмая волна уже плотная, следующий пик наступит на одиннадцатой."},
 [23] = {"012132231323123", {
   {2,2,"twilight_harasser",3,.45},{3,1,"twilight_shredder",5,.25},{4,2,"twilight_harasser",3,.4},
   {5,1,"twilight_darkwing",3,.4},{5,3,"twilight_shredder",5,.25},{6,6,"twilight_harasser",3,.45},
   {7,1,"twilight_dasher",3,.5},{8,2,"twilight_shredder",5,.3},{8,1,"twilight_darkwing",3,.5},
   {9,3,"twilight_harasser",3,.4},{10,4,"twilight_dasher",3,.5},{10,5,"twilight_shredder",5,.25},
   {11,7,"twilight_harasser",3,.4},{12,1,"twilight_darkwing",3,.45},{12,6,"twilight_dasher",3,.55},
   {13,3,"twilight_shredder",5,.25},{14,1,"twilight_dasher",4,.5},{15,4,"twilight_shredder",5,.25},
   {15,7,"twilight_dasher",3,.55},{15,1,"twilight_darkwing",4,.45}},
   "Основные группы занимают дороги, затем летуны отвлекают дальние башни. В конце следите за рывками рядом с элитой."},
 [24] = {"011232132312320", {
   {2,2,"twilight_shredder",5,.3},{3,2,"twilight_harasser",3,.4},{4,1,"twilight_dasher",3,.55},
   {5,3,"twilight_darkwing",3,.45},{5,7,"twilight_harasser",3,.4},{6,1,"twilight_shredder",5,.3},
   {7,7,"twilight_darkwing",3,.45},{8,2,"twilight_harasser",3,.4},{8,3,"twilight_dasher",3,.55},
   {9,6,"twilight_darkwing",3,.45},{10,3,"twilight_shredder",5,.25},{10,1,"twilight_dasher",3,.55},
   {11,7,"twilight_harasser",3,.4},{12,1,"twilight_darkwing",3,.45},{13,2,"twilight_dasher",3,.55},
   {13,3,"twilight_dasher",3,.4},{14,7,"twilight_darkwing",3,.45},{14,1,"twilight_shredder",5,.3}},
   "Налёты с берега меняют сторону. На фоне приливов лёгкие отряды сковывают оборону, но последнее событие не получает лишних подкреплений."}
}

local missions = {
 [2]={title="Расколотый щит",body="Разделите оборону. Две колонны меняются ролями, а в конце клинки идут вслед за стрелками."},
 [3]={title="Чёрный урожай",body="Вороны идут тремя налётами. Между ними прорывается броня, поэтому держите в резерве бойцов."},
 [6]={title="Погоня за стаей",body="Волки догоняют передовой отряд под прикрытием шаманов. Оставьте огонь для отстающих охотников."},
 [9]={title="Слепая зона",body="Следите за обоими воздушными подходами. После ложного налёта ударят чемпионы и тяжёлая пехота."},
 [14]={title="Комендантский час",body="Сапёры отвлекают от волков, горгульи заходят парами. В финале четыре дороги оживут по очереди."},
 [20]={title="Подставной обоз",body="Ложный обоз ведёт в засаду. Пока медведи отвлекают башни, клинки и охотники меняют фланг."},
 [23]={title="Ночная смена",body="Ударные группы передают эстафету от дороги к дороге. За быстрыми разведчиками появится гвардия."}
}
function M.missions() return missions end
function M.profiles() return profiles end

-- Hand-timed formations for alternate missions: {start seconds, path, unit, count, spacing}.
-- All routes have already carried that unit in this mission's source, by the specified wave.
local raids = {
 [2] = {
  [4]={{0,4,"blackguard",4,2},{2,3,"bandit",9,.68},{8,4,"shadow_archer",4,1.3},
       {16,3,"bandit",9,.7},{19,4,"blackguard",3,2},{24,4,"shadow_archer",3,1.6}},
  [5]={{0,2,"bandit",8,.64},{4,3,"shadow_archer",4,1.2},{7,3,"bandit",8,.6},
       {12,2,"shadow_archer",4,1.2},{16,2,"bandit",7,.6},{20,3,"bandit",7,.6}},
  [7]={{0,1,"blackguard",4,2},{4,4,"shadow_blades",6,.7},{8,1,"shadow_blades",6,.7},
       {14,4,"shadow_archer",3,1.6},{18,4,"shadow_blades",6,.75}},
  [8]={{0,1,"blackguard",6,1.5},{2,2,"shadow_archer",4,1.4},{8,2,"shadow_blades",8,.64},
       {15,1,"shadow_blades",7,.7},{19,1,"blackguard",5,1.6},{22,2,"shadow_archer",4,1.5},
       {28,2,"shadow_blades",6,.7}}
 },
 [3] = {
  [3]={{0,2,"crow",6,.58},{3,1,"bandit",7,.8},{11,2,"crow",6,.6},{14,1,"blackguard",3,2},
       {22,2,"crow",6,.65},{25,1,"bandit",5,.8}},
  [6]={{0,1,"blackguard",5,1.6},{3,2,"crow",6,.6},{10,3,"shadow_blades",6,.75},
       {15,1,"shadow_archer",5,1.25},{20,2,"crow",6,.7},{26,2,"shadow_blades",6,.8}},
  [7]={{0,1,"crow",8,.5},{3,2,"crow",8,.5},{8,1,"blackguard",5,1.8},{13,2,"shadow_blades",6,.8},
       {19,1,"crow",8,.5},{22,2,"crow",8,.5},{28,1,"bandit",9,.6}},
  [10]={{0,1,"blackguard",6,1.6},{3,2,"crow",8,.5},{10,2,"shadow_archer",5,1.3},
        {12,1,"crow",8,.55},{19,1,"shadow_archer",5,1.4},{22,2,"shadow_blades",8,.7},
        {26,1,"blackguard",5,1.5},{32,1,"crow",6,.55},{33,2,"crow",6,.55}}
 },
 [6] = {
  [5]={{0,3,"blackguard",5,1.4},{5,2,"wulf",10,.48},{10,3,"shadow_archer",6,1.2},
       {16,2,"worg",4,1.2},{20,2,"wulf",12,.48},{24,3,"headhunter",3,2}},
  [9]={{0,1,"orc_shaman",2,3},{1,1,"bandit",14,.52},{4,2,"wulf",12,.45},
       {11,2,"crow",12,.52},{15,1,"orc_shaman",2,3},{16,1,"bandit",14,.52},
       {21,2,"worg",5,.9},{24,2,"wulf",12,.46},{29,1,"crowcaller",2,2}},
  [12]={{0,3,"orc_warrior",6,1.5},{3,1,"shadow_blades",12,.5},{6,2,"wulf",14,.4},
        {11,3,"orc_shaman",2,2.5},{14,2,"worg",6,.9},{16,1,"bandit",14,.48},
        {21,3,"shadow_archer",7,1.1},{23,2,"wulf",12,.48},{26,1,"shadow_blades",9,.56}},
  [15]={{0,1,"orc_shaman",3,3},{1,1,"orc_warrior",7,1.5},{5,2,"wulf",12,.4},
        {9,3,"orc_wildling",5,1.25},{13,3,"headhunter",3,2},{17,2,"worg",8,1},
        {21,1,"shadow_blades",12,.55},{23,3,"crow",10,.55},{29,2,"wulf",9,.55},
        {33,1,"headhunter",2,2},{34,3,"headhunter",3,2}}
 },
 [9] = {
  [7]={{0,7,"troll_glider",3,1},{5,1,"troll_champion",3,2},{8,8,"troll_glider",5,1},
       {13,2,"troll_champion",3,2},{17,2,"troll_warrior",6,.85},{22,7,"troll_glider",5,1}},
  [10]={{0,7,"troll_glider",4,.95},{4,4,"troll_warrior",9,.75},{9,8,"troll_glider",6,.85},
        {14,5,"troll_warrior",10,.8},{19,7,"troll_glider",5,.85},{22,4,"troll_warrior",6,.85}},
  [13]={{0,7,"troll_glider",4,.85},{4,2,"troll_crusher",1,1},{6,2,"troll_warrior",6,.9},
        {13,2,"troll_champion",4,1.8},{19,7,"troll_glider",4,.9}},
  [15]={{0,8,"troll_glider",4,.9},{4,1,"troll_crusher",1,1},{5,4,"troll_warrior",9,.75},
        {9,1,"frost_icecaller",1,1},{12,6,"troll_warrior",10,.75},{17,7,"troll_glider",7,.8},
        {20,2,"troll_champion",4,1.8},{24,3,"troll_warrior",10,.7},{28,2,"frost_icecaller",1,1},
        {31,8,"troll_glider",6,.9},{32,2,"troll_crusher",1,1},{34,1,"troll_warrior",9,.75}}
 },
 [14] = {
  [4]={{0,1,"gargoyle",2,1.5},{2,3,"brigand",5,1.3},{7,1,"brigand",5,1.3},
       {11,3,"shadow_archer",5,1.2},{16,1,"gargoyle",2,1.5}},
  [9]={{0,2,"dark_sapper",1,1},{2,1,"brigand",6,1.2},{6,2,"tainted_wolf",6,.75},
       {11,1,"shadow_archer",5,1.5},{14,2,"gargoyle",2,1.5},{18,1,"gargoyle",2,1.5},
       {22,2,"tainted_wolf",5,.8}},
  [13]={{0,4,"dark_sapper",1,1},{2,2,"tainted_wolf",6,.8},{6,3,"gargoyle",2,1.4},
        {9,4,"gargoyle",2,1.4},{12,3,"shadow_archer",4,1.25},{16,2,"tainted_wolf",6,.8},
        {20,3,"gargoyle",2,1.4},{22,4,"gargoyle",2,1.4},{24,3,"dark_sapper",1,1}},
  [15]={{0,1,"brigand",7,1.2},{4,2,"dark_sapper",2,3},{8,3,"tainted_wolf",7,.75},
        {13,4,"gargoyle",2,1.4},{16,1,"gargoyle",2,1.4},{19,2,"shadow_archer",5,1.3},
        {23,3,"dark_sapper",1,1},{26,4,"tainted_wolf",7,.75},{31,1,"tainted_wolf",6,.8}}
 },
 [20] = {
  [4]={{0,6,"grizzly",2,3},{2,1,"bandit",8,.75},{6,4,"trickster",4,1.2},
       {11,6,"shadow_blades",7,.75},{16,1,"crow",7,.65},{21,4,"blackguard",4,1.5}},
  [8]={{0,4,"blackguard",7,1.2},{4,1,"crow",11,.5},{8,5,"shadow_blades",9,.62},
       {13,2,"crow",9,.52},{17,4,"hammercrow",1,1},{19,1,"bandit",9,.63},
       {23,5,"headhunter",2,2},{26,2,"shadow_blades",8,.7},{28,1,"crow",8,.5}},
  [12]={{0,6,"grizzly",2,3},{3,7,"shadow_blades",6,.7},{6,2,"crow_alchemist",1,1},
        {8,4,"red_shadow",1,1},{12,1,"crow",7,.6},{15,5,"headhunter",2,2},
        {19,6,"trickster",4,1.3},{23,7,"grizzly",2,3},{26,2,"hammercrow",1,1},
        {30,4,"shadow_archer",5,1.3}},
  [15]={{0,1,"grizzly",2,3},{3,2,"trickster",4,1.3},{6,5,"grizzly",2,3},
        {9,6,"shadow_blades",7,.75},{13,7,"headhunter",2,2},{17,1,"hammercrow",1,1},
        {19,2,"red_shadow",1,1},{22,5,"shadow_blades",7,.75},{26,6,"crow_alchemist",2,2.5},
        {29,7,"shadow_blades",7,.75},{34,1,"red_shadow",1,1},{36,2,"grizzly",2,3},
        {40,6,"headhunter",3,2}}
 },
 [23] = {
  [5]={{0,1,"twilight_dasher",5,1},{4,3,"twilight_shredder",7,.72},{8,4,"twilight_scourger",1,1},
       {11,6,"twilight_avenger",1,1},{14,7,"twilight_harasser",4,1.6},{19,1,"twilight_darkwing",4,1.3},
       {24,4,"twilight_shredder",6,.8},{28,6,"twilight_harasser",3,1.5}},
  [8]={{0,1,"twilight_darkwing",5,1.3},{4,2,"assassin_mantis",1,1},{8,4,"twilight_harasser",4,1.4},
       {12,6,"twilight_avenger",1,1},{16,7,"twilight_scourger",1,1},{19,8,"twilight_harasser",4,1.4},
       {23,1,"twilight_dasher",5,1},{27,2,"twilight_shredder",6,.8}},
  [12]={{0,4,"twilight_dasher",4,.9},{3,6,"twilight_dasher",4,.9},{6,7,"twilight_dasher",4,.9},
        {10,1,"assassin_mantis",1,1},{13,2,"twilight_avenger",1,1},{17,4,"twilight_harasser",4,1.4},
        {21,6,"twilight_elite",3,2},{25,7,"twilight_harasser",4,1.5},{28,1,"twilight_darkwing",4,1.25}},
  [15]={{0,1,"twilight_dasher",5,1},{4,4,"twilight_elite",3,1.9},{8,5,"twilight_harasser",4,1.6},
        {12,6,"assassin_mantis",2,3},{16,7,"twilight_dasher",4,1},{20,1,"twilight_scourger",1,1},
        {23,4,"twilight_avenger",2,2.5},{27,5,"twilight_elite",3,1.9},{31,6,"twilight_scourger",1,1},
        {34,7,"twilight_elite",3,1.9},{37,1,"twilight_darkwing",4,1.2}}
 }
}

local function copy(t)
 local out={}
 for k,v in pairs(t) do out[k]=v end
 return out
end

local function timeline(packets, known, active)
 local events, keys = {}, {}
 for _,p in ipairs(packets) do
  local pi, enemy = p[2], "enemy_"..p[3]
  assert(active[pi] and known[pi][enemy], "unsupported route "..pi.."/"..enemy)
  for n=0,p[4]-1 do
   local frame=math.floor((p[1]+n*p[5])*FPS+.5)
   if not events[frame] then events[frame]={}; keys[#keys+1]=frame end
   local list=events[frame]
   list[#list+1]={enemy=enemy,pi=pi,spi="*"}
  end
 end
 table.sort(keys)
 local rows, prev = {}, 0
 for _,frame in ipairs(keys) do
  rows[#rows+1]={name="spawn",wait_time=(frame-prev)/FPS,spawns=events[frame]}
  prev=frame
 end
 return rows
end

-- Shift small packets within an existing run, preserving every scripted event time.
-- Alternate pincer and relief instead of speeding up every individual spawn.
local function cadence(rows,index,wave)
 if wave<3 or index==13 or index==12 or index==21 or index==10 then return end
 local length=3+(index+wave)%3
 local i=1
 while i<=#rows do
  local last=i+length-1
  local ok=last<=#rows
  if ok then
   for j=i,last do
    local c=rows[j]
    if c.name~="spawn" or not c.wait_time or c.wait_time<=.2 or c.wait_time>5 then ok=false break end
   end
  end
  if ok then
   local saved=0
   local bunch=(index+wave)%2==0
   local rest=bunch and last or i
   for j=i,last do
    if j~=rest then
     local shift=math.min(.42,rows[j].wait_time*.24)
     rows[j].wait_time=rows[j].wait_time-shift
     saved=saved+shift
    end
   end
   rows[rest].wait_time=rows[rest].wait_time+saved
   i=last+1
  else i=i+1 end
 end
end
M.cadence=cadence
local function transform(input,idx,alternate)
 local profile=profiles[idx]
 local turns=alternate and raids[idx]
 local out,known={},{}
 local w,added,replaced=0,0,0
 local i=1
 while i<=#input do
  local cmd=input[i]
  out[#out+1]=cmd
  i=i+1
  if cmd.name=="manual_wave" then
   -- All later commands belong to scripted sequences. Their stored indices are immutable.
   assert(replaced==0,"manual wave in alternate map")
   while i<=#input do out[#out+1]=input[i]; i=i+1 end
  elseif cmd.name=="wave" then
   w=w+1
   local scale=1-0.06*assert(tonumber(profile[1]:sub(w,w)),"unexpected wave count")
   local routes,rows={},{}
   local packet=turns and turns[w]
   while i<=#input and input[i].name~="wave" and input[i].name~="manual_wave" do
    local c=input[i]
    if c.name=="spawn" then
     local seen={}
     c=copy(c)
     c.spawns=copy(c.spawns)
     c.wait_time=c.wait_time*scale
     for _,s in ipairs(c.spawns) do
      local pi=s.pi
      known[pi]=known[pi] or {}
      known[pi][s.enemy]=true
      routes[pi]=routes[pi] or {}
      if not seen[pi] then
       local lane=routes[pi]
       lane[#lane+1]=c
       seen[pi]=true
      end
     end
    elseif packet then
     error("scripted row in replacement wave "..w)
    end
    rows[#rows+1]=c
    i=i+1
   end
   if packet then
    rows=timeline(packet,known,routes)
    replaced=replaced+1
   else
    for _,p in ipairs(profile[2]) do
     if p[1]==w then
      local pi,enemy=p[2],"enemy_"..p[3]
      local lane=routes[pi]
      assert(lane and known[pi][enemy],"wave "..w.." unsupported escort "..pi.."/"..enemy)
      local start=1+math.floor((#lane-1)*p[5])
      local count=math.min(p[4],#lane-start+1)
      for j=0,count-1 do
       local row=lane[start+math.floor(j*(#lane-start+1)/count)]
       local list=row.spawns
       list[#list+1]={enemy=enemy,pi=pi,spi="*"}
       added=added+1
      end
     end
    end
   end
   cadence(rows,idx,w)
   for _,row in ipairs(rows) do out[#out+1]=row end
  end
 end
 assert(w==#profile[1],"campaign size changed")
 return out,added,replaced
end

function M.install(R)
 local W=require("wave_db")
 if W._remaster_director then return end
 local original=W.load
 W.load=function(self,name,mode,...)
  local format=original(self,name,mode,...)
  local idx=tonumber(name:match("^level(%d+)$"))
  if format=="tsv" and mode==GAME_MODE_CAMPAIGN and profiles[idx] and not (R.frontier and (idx==3 or idx==6)) then
   local ok,cmds,n,replaced=pcall(transform,self.db_cmds,idx,R.mission)
   if ok then
    self.db_cmds=cmds
    R.log(("waves %s +%d escorts, %d custom waves"):format(name,n,replaced))
   else
    R.log("waves fallback "..name.." "..tostring(cmds))
   end
  end
  return format
 end
 W._remaster_director=true
end
local high={[1]=true,[2]=true,[3]=true,[9]=true,[10]=true,[15]=true}
local tight={[5]=true,[6]=true,[7]=true,[8]=true,[11]=true,[12]=true,[13]=true,[19]=true,[21]=true,[23]=true,[24]=true}
local pressure={{0,1,2,3},{1,3,5,7},{2,5,8,11},{3,6,10,14}}
-- Only the 22 clean finishes in the first tier-four batch get a tougher light screen.
local vanguard={[1]=true,[2]=true,[3]=true,[4]=true,[5]=true,[6]=true,[9]=true,
 [14]=true,[15]=true,[17]=true,[18]=true,[19]=true,[20]=true,[22]=true}
function M.percent(mode,id,d)
 if mode=="base" or not profiles[id] then return 0 end
 local alt=mode=="mission" and missions[id] or mode=="frontier" and (id==3 or id==6)
 local base=pressure[alt and 4 or tight[id] and 1 or high[id] and 3 or 2][d] or 0
 if not alt and id==13 then return base+(d==1 and 2 or 0) end
 if not alt and tight[id] then return base+(({2,2,2,0})[d] or 0) end
 return base+(({2,2,3,3})[d] or 0)
end
function M.reserve(hp,pct,screen)
 if hp<10 or hp>1500 then return 0 end
 if screen and hp<=250 then pct=pct+16 end
 return math.floor(hp*pct/100+.5)
end
function M.screen(mode,id,d)
 if d~=4 or mode=="base" then return false end
 if mode=="mission" and missions[id] then return id~=23 end
 if mode=="frontier" and (id==3 or id==6) then return true end
 return vanguard[id] or false
end
function M.start(R,game)
 local s=game.store
 local mode=R.frontier and "frontier" or R.mission and "mission" or "campaign"
 R.pressure=s.level_mode==GAME_MODE_CAMPAIGN and M.percent(mode,s.level_idx,s.level_difficulty) or 0
 R.screen=s.level_mode==GAME_MODE_CAMPAIGN and M.screen(mode,s.level_idx,s.level_difficulty)
 R.reinforced=0
end
function M.spawn(R,e)
 if e._expReserve or R.pressure==0 or not e.nav_path or e.hero or e.soldier or e.boss or e.enemy.boss then return end
 local h=e.health
 if not h or h.dead or not h.hp_max or not h.hp or h.hp<=0 then return end
 e._expReserve=true
 local bonus=M.reserve(h.hp_max,R.pressure,R.screen)
 if bonus>0 then
  h.hp=h.hp+math.floor(bonus*h.hp/h.hp_max)
  h.hp_max=h.hp_max+bonus
  R.reinforced=R.reinforced+1
 end
end
return M

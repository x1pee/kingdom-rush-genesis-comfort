import { Workbook, SpreadsheetFile } from "@oai/artifact-tool";
import fs from "node:fs/promises";
import path from "node:path";
import {fileURLToPath} from "node:url";
import assert from "node:assert/strict";
const out=process.argv[2], here=path.dirname(fileURLToPath(import.meta.url));
const chunks=[];
for await(const chunk of process.stdin) chunks.push(chunk);
const sources=JSON.parse(Buffer.concat(chunks).toString("utf8"));
const specs=[
  ["Уровни","Уровни на второй сложности    /    исходная игра и версия 0.6",
    "Шкала до 10. Модель сравнивает состав и ритм волн. Интерес отражает разнообразие ситуаций. Результаты боёв на листе «Все сложности».",
    "У новых карт нет исходной версии. Изменение в баллах равно разнице между оценками после и до переработки.",
    [2,0,1,12,13,-1,14,15,-2,18,16,17,3,4,5,6,7,8,9,10,11,19,20,21],
    [254,154,57,112,112,104,97,97,104,149,112,112,74,114,94,94,94,94,116,100,100,126,126,440],
    ["Уровень или миссия","Режим","№","Сложность до","Сложность после","Разница сложности","Интерес до","Интерес после","Разница интереса","Сложные волны по убыванию","Нагрузка до","Нагрузка после"]],
  ["Волны","Нагрузка на оборону по волнам",
    "Расчёт для второй сложности. Нагрузка показывает отношение требуемого урона в секунду к оценке урона башен при доступном бюджете.",
    "Ориентир модели составляет 0,07 урона в секунду на монету. События без прямого появления врагов могут остаться без оценки.",
    [2,0,1,3,10,11,12,13,4,5,6,7,8,9],
    [254,154,54,76,108,108,220,292,86,120,76,100,116,148],
    ["Уровень или миссия","Режим","№","Волна"]],
  ["Герои","Исходные герои и боевое лечение",
    "Сила учитывает оценки урона, контроля и поддержки, физическую стойкость и скорость. Простота игры оценивается отдельно.",
    "Атака взята на уровне 10. В расчёте один удар за интервал, без умений и спутников. Для Игнуса интервал не указан.",
    [0,2,3,4,5,6,7,19,20,21,22,8,9,10,11,12,13,14,15,16,17,18,1],
    [130,203,100,128,100,100,134,144,142,325,355,114,114,104,150,99,124,114,110,168,127,99,192]],
  ["Капитаны и боссы","Капитаны и боссы новых карт",
    "Характеристики указаны для второй сложности. Урон пассивных умений рассчитан до защиты цели при непрерывной атаке.",
    "У боссов вместо роли указаны место и волна появления. Пустая ячейка означает отсутствие соответствующего параметра.",
    [0,1,3,4,5,6,7,15,16,17,8,9,10,11,12,13,14,18,19,20,2],
    [144,208,122,98,149,158,150,156,149,308,265,90,145,116,135,150,164,304,330,440,107]],
  ["Башни","Развитие башен",
    "Выберите набор, башню и группу. После первой ступени доступны два варианта финала, из которых можно взять один.",
    "Период дан в секундах. Сила зависит от уровня башни. Ограничения особых объектов приведены в описании применения.",
    [1,0,4,3,8,9,7,10,11,12,13,14,15,5,16,17,18,2,6],
    [185,145,136,105,172,251,109,170,251,166,251,166,251,278,266,260,359,206,125]],
  ["Таланты","Условия и эффекты талантов",
    "Каждая строка описывает одну ступень. Для сравнения путей смотрите условия срабатывания, откат и ограничения.",
    "При совместном действии нескольких усилений боевого лечения используется самый большой множитель.",
    [3,0,2,4,5,6,7,1],
    [196,195,98,284,299,301,292,171]],
  ["Облик карт","Окружение и тактика исходной кампании",
    "Оценки по шкале до 5 выставлены вручную по оформлению и маршрутам исходных уровней. Это отдельная шкала от модели на листе «Уровни».",
    "Разные пути могут иметь общий вход. Максимум за волну учитывает все пути, задействованные в течение волны.",
    [1,0,8,9,10,11,2,3,4,5,6,7],
    [254,60,112,95,334,370,102,112,133,126,158,148],
    ["Уровень","№","Сложность из 5","Интерес из 5","Визуальный мир","Тактический выбор и риск","Волн кампании","Стартовое золото","Маршрутов в данных карты","Макс. путей за волну","Типов противников в обычных волнах","Слоёв фона"]],
  ["Специализации","Специализации капитанов",
    "Для каждого капитана можно сравнить два варианта развития. Краткое описание дано рядом с механикой умения.",
    "Отфильтруйте строки по имени капитана, чтобы сопоставить условия применения и ограничения.",
    [0,2,3,4,5,6,1],[142,177,245,325,299,296,144]],
  ["Все сложности","33 сценария × 4 сложности    /    0.5 → 0.6",
    "Слева расчёт по волнам. Справа результаты отдельных боёв с автопилотом. Жизни и звёзды взяты из первого подтверждённого выигрыша.",
    "Нагрузка усредняет три худшие волны. Сумма ОЗ учитывает описанные в волнах появления. Призыв и сценарные события могут менять её в бою.",
    [0,1,2,3,13,14,15,16,6,7,10,8,9,4,5,11,12],
    [232,156,56,95,96,81,91,154,108,108,104,121,121,82,87,134,94]],
  ["Сравнение героев","15 героев    /    вклад мода за 30 секунд",
    "Индекс описывает исходный набор умений. Замеры справа учитывают только дополнительные приёмы мода и лечение. Это не полный урон героя.",
    "Стенд с блоком, одной копией и потерей 9 ОЗ в секунду. Здоровье нормировано до 1 000, герой 10-го уровня. Броня цели не учитывается.",
    [0,1,2,11,9,10,3,4,7,8,5,6,12],[144,198,120,164,92,95,102,102,96,96,125,124,424]],
  ["Капитаны в бою","5 капитанов    /    один враг и группа за 60 секунд",
    "Пассивные и активные умения до защиты. Четыре раненых союзника, одна или шесть неподвижных целей ниже трети ОЗ. Обычный ближний бой исключён.",
    "Лечение учитывает реально возвращённые ОЗ. Тест выгоден атакам по площади и добиванию. Специализации и таланты отключены.",
    [0,1,2,5,6,3,4,7,8,9],[149,200,94,119,126,126,112,106,108,106]],
  ["Экономика башен","47 семейств и полевых башен    /    стоимость и специализация",
    "Сила ветки на 100 золота сравнивает только усиление арсенала в пределах одного класса. Урон и контроль основных атак в неё не входят.",
    "Цены из данных игры, без скидок. Пусто, если нет сопоставимой четырёхступенчатой линейки. Для гарнизонов отдельно указано лечение.",
    [0,1,2,3,4,7,8,9,10,11,12,5,6],[207,152,127,99,102,104,104,117,117,280,318,101,102]],
  ["Школы","12 штатных заклинаний    /    24 школы",
    "Выбери школу после двух применений и вторую ступень после пяти. Вторая ступень сохраняет первую. Смена школы бесплатна.",
    "Требования к разблокировке исходного заклинания сохраняются. Дополнительные эффекты срабатывают только при успешном применении.",
    [0,1,2,3,4,5],[194,79,165,305,173,319]]
];
const wb=Workbook.create();
const font=(size=10,bold=false,color="#242424")=>({name:"Arial",size,bold,color});
const addr=i=>String.fromCharCode(i+65);
const label=x=>x.replaceAll("Ë","Ё");
function lines(s,w){
  if(typeof s!=="string")return 1;
  let n=1,line=0;
  for(const word of s.split(/\s+/)){
    const len=Array.from(word).reduce((a,c)=>a+(/[А-ЯЁA-ZШЩЮМ]/.test(c)?9.55:/[.,;:!iІтг]/.test(c)?4.9:7.65),0);
    if(line&&line+len>w) {n++;line=0}
    line+=len+4;
  }
  return n;
}
const preview=[], checks=[];
for(const [index,spec] of specs.entries()){
  const [name,title,scope,method,order,width,short=[]]=spec;
  const {source,rows}=sources[index];
  const [raw,...body]=rows;
  assert.equal(order.length,width.length,name);
  assert.deepEqual(order.filter(k=>k>=0).sort((a,b)=>a-b),raw.map((_,i)=>i),source);
  const sheet=wb.worksheets.add(name);
  sheet.showGridLines=false;
  if(index===0||index>=8) sheet.tabColor="#303030";
  const header=order.map((k,j)=>short[j]??raw[k]);
  const percent=order.map(k=>k>=0&&raw[k].includes("%"));
  const values=body.map(row=>order.map((k,j)=>{
    const s=row[k];
    if(k<0||s==="")return null;
    if(/^-?\d+(?:[.,]\d+)?$/.test(s)){
      return Number(s.replace(",","."))/(percent[j]?100:1);
    }
    return label(s);
  }));
  checks.push({header,values});
  const n=order.length,end=6+body.length, last=addr(n-1);
  const R=a=>sheet.getRange(a);
  const all=R("A1:"+last+end);
  all.format.font=font(); all.format.verticalAlignment="center";
  const data=R("A7:"+last+end);
  R("A6:"+last+end).values=[header,...values];
  const table=sheet.tables.add("A6:"+last+end,true,"Genesis"+(index+1));
  table.style="TableStyleLight1"; table.showFilterButton=true;
  const headings=R("A6:"+last+"6");
  headings.format.fill="#333333";
  headings.format.font=font(10,true,"#FFFFFF");
  headings.format.horizontalAlignment="center";
  headings.format.wrapText=true;
  headings.format.borders={insideVertical:{style:"thin",color:"#FFFFFF"}};
  data.format.wrapText=true;
  data.format.fill="#FFFFFF";
  const maxlines=Math.max(...header.map((s,i)=>lines(s,width[i]-24)));
  headings.format.rowHeightPx=Math.max(50,maxlines*17+10);
  const top=R("A1:"+last+"5");
  top.format.wrapText=false;
  R("A1").format.rowHeightPx=9;
  for(const [j,text] of [title,scope,method,"Источник данных — "+source].entries()){
    const a=R("A"+(j+2));
    let edge=0,span=width[0];
    while(edge+1<n && span+width[edge+1]<=1130) span+=width[++edge];
    const titleBlock=R("A"+(j+2)+":"+addr(edge)+(j+2));
    titleBlock.merge();
    titleBlock.format.wrapText=true;
    titleBlock.format.horizontalAlignment="left";
    a.values=[[text]];
    a.format.rowHeightPx=j===0?32:j===3?25:Math.max(25,lines(text,span-20)*19+8);
    a.format.font=j===0?font(15,true,"#161616"):font(10,false,j===3?"#666666":"#373737");
  }
  R("A2:"+last+"2").format.borders={bottom:{style:"thin",color:"#888888"}};
  const textFlags=order.map((k,j)=>k>=0&&!values.some(row=>typeof row[j]==="number"));
  for(let j=0;j<n;j++){
    const c=addr(j),col=R(c+"7:"+c+end);
    R(c+"6").format.columnWidthPx=width[j];
    col.format.horizontalAlignment=textFlags[j]?"left":"right";
    if(!textFlags[j]){
      const decimals=body.reduce((m,r)=>Math.max(m,/^-?\d+[.,]\d+$/.test(r[order[j]])?r[order[j]].split(/[.,]/)[1].length:0),0);
      const code=percent[j]?(decimals?"0.00%":"0%"):decimals===0?"#,##0":decimals===1?"#,##0.0":"#,##0.00";
      col.setNumberFormat(code+(textFlags[j+1]?"_0":""));
    }
  }
  for(const [j,row] of values.entries()){
    const h=Math.max(1,...row.map((v,k)=>lines(v,width[k]-14)));
    const block=R("A"+(j+7)+":"+last+(j+7));
    block.format.rowHeightPx=Math.max(29,h*18+10);
    if(j%2)block.format.fill="#F3F3F3";
  }
  R("A7:A"+end).format.font=font(10,true);
  if(index===0){
    for(const [col,old,newer] of [["F","D","E"],["I","G","H"]]){
      const delta=R(col+"7:"+col+end);
      delta.formulas=values.map((row,i)=>['=IF(COUNT('+old+(i+7)+':'+newer+(i+7)+')=2,ROUND('+newer+(i+7)+'-'+old+(i+7)+',1),"")']);
      delta.setNumberFormat("+0.0_0;-0.0_0;0.0_0");
      delta.format.fill="#E8E8E8";
      delta.format.font=font(10,true);
    }
    for(const c of ["E","H"]) R(c+"7:"+c+end).format.font=font(10,true);
    R("J7:J"+end).format.horizontalAlignment="center";
    for(let i=1;i<values.length;i++) if(values[i][1]!==values[i-1][1]){
      R("A"+(i+7)+":"+last+(i+7)).format.borders={top:{style:"medium",color:"#8E8E8E"}};
    }
  }
  sheet.freezePanes.freezeRows(6);
  sheet.freezePanes.freezeColumns(1);
  let stop=0,px=0;
  while(stop+1<n&&px<1180)px+=width[stop++];
  preview.push({sheetName:name,range:"A1:"+addr(stop-1)+(index===0?15:index===1?10:8)});
}
wb.recalculate();
const results=await wb.inspect({kind:"region",sheetId:"Уровни",range:"A6:I8",maxChars:850,tableMaxCols:9});
console.log(results.ndjson);
const errors=await wb.inspect({kind:"match",searchTerm:"#REF!|#DIV/0!|#VALUE!|#NAME\\?|#N/A|#NUM!|#NULL!|#SPILL!|#CALC!",options:{useRegex:true,maxResults:5},maxChars:700});
console.log(errors.ndjson);
if(process.argv.includes("--preview")){
  for(const [idx,view] of preview.entries()){
    const img=await wb.render({...view,format:"png",scale:1});
    await fs.writeFile(path.join(here,"qa-"+idx+".png"),new Uint8Array(await img.arrayBuffer()));
  }
}
const xlsx=await SpreadsheetFile.exportXlsx(wb);
await xlsx.save(path.join(out,"book.xlsx"));
await fs.writeFile(path.join(out,"check.json"),JSON.stringify(checks));

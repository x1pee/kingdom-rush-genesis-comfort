"""Build the workbook from UTF-8 CSV files. Use the bundled Python runtime."""
from pathlib import Path
import _winapi
import csv
import json
import os
import subprocess
import sys
import tempfile
import zipfile
import xml.etree.ElementTree as ET

BASE = Path(__file__).resolve().parent
PROJECT = BASE.parent
DEPS = Path(sys.executable).parent.parent
SOURCES = ("levels/levels.csv", "levels/risk.csv", "heroes/heroes.csv",
           "arsenal/captains.csv", "arsenal/towers.csv", "arsenal/talents.csv",
           "heroes/levels-style.csv", "arsenal/contracts.csv",
           "analysis/matrix-060.csv","analysis/duels-060.csv","analysis/captains-060.csv",
           "analysis/towers-060.csv","analysis/schools-060.csv")
TARGET = PROJECT.parent / "outputs" / "Expeditions" / "Разбор после прохождения" / "Баланс 0.6.0.xlsx"


def data():
    sheets = []
    for rel in SOURCES:
        with (PROJECT / rel).open(encoding="utf-8-sig", newline="") as stream:
            rows = list(csv.reader(stream, delimiter=";"))
        assert len(rows)>1 and all(len(r) == len(rows[0]) for r in rows), rel
        sheets.append(dict(source=Path(rel).name, rows=rows))
    expected={(r[0],r[1],r[2]):int(r[3]) for r in sheets[0]["rows"][1:]}
    observed={}
    for row in sheets[1]["rows"][1:]:
        observed.setdefault(tuple(row[:3]),[]).append(int(row[3]))
    assert set(expected)==set(observed)
    for key,n in expected.items():
        assert sorted(observed[key])==list(range(1,n+1)), (key,n,observed[key])
    return sheets


def validate(book, sheets, fixed):
    # Some artifact-tool builds omit native pane serialization. Only restore
    # missing panes at the same row/column boundary requested in the builder.
    ns = "{http://schemas.openxmlformats.org/spreadsheetml/2006/main}"
    with zipfile.ZipFile(book) as z:
        assert z.testzip() is None
        files = {name:z.read(name) for name in z.namelist()}
    tabs=ET.fromstring(files["xl/workbook.xml"]).find(ns+"sheets")
    assert len(tabs)==len(sheets)
    sources=ET.fromstring(files["xl/sharedStrings.xml"])
    strings=["".join(n.itertext()) for n in sources]
    checks=json.loads((book.parent/"check.json").read_text("utf-8"))
    for i, block in enumerate(sheets,1):
        path = f"xl/worksheets/sheet{i}.xml"
        raw = files[path].decode("utf-8")
        xml = ET.fromstring(raw)
        table=ET.fromstring(files[f"xl/tables/table{i}.xml"])
        rows=block["rows"]
        end=5+len(rows)
        assert table.find(ns+"autoFilter") is not None, (i,"filter")
        assert table.get("ref").endswith(str(end)), (i,end,table.get("ref"))
        assert len(table.find(ns+"tableColumns"))==len(rows[0])+(2 if i==1 else 0)
        assert not xml.findall(f".//{ns}c[@t='e']"), (i,"error cells")
        expected_rows=checks[i-1]["values"]
        assert [c.get("name") for c in table.find(ns+"tableColumns")]==checks[i-1]["header"]
        seen=[]
        for r in xml.find(ns+"sheetData"):
            num=int(r.get("r"))
            if num < 7:
                continue
            assert num <= end
            seen.append(num)
            for j,expected_value in enumerate(expected_rows[num-7]):
                if i==1 and j in (5,8):
                    continue
                addr=chr(65+j)+str(num)
                item=r.find(f"{ns}c[@r='{addr}']")
                actual=item.findtext(ns+"v") if item is not None else None
                if item is not None and item.get("t")=="s": actual=strings[int(actual)]
                if isinstance(expected_value,(float,int)):
                    assert item.get("t","n")=="n" and abs(float(actual)-expected_value)<1e-7,(i,addr,actual,expected_value)
                else:
                    assert (actual or None)==expected_value, (i,addr,actual,expected_value)
            if i==1:
                for index,col,a,b in [(0,"F",12,13),(1,"I",14,15)]:
                    cell=r.find(f"{ns}c[@r='{col}{num}']")
                    assert cell.find(ns+"f") is not None
                    old,new=rows[num-6][a],rows[num-6][b]
                    value=cell.findtext(ns+"v") or ""
                    if cell.get("t")=="s": value=strings[int(value)]
                    if old and new:
                        expected=float(new.replace(",","."))-float(old.replace(",","."))
                        assert abs(float(value)-expected)<1e-6,(num,value,expected)
                    else:
                        assert not value,(num,value)
        assert seen==list(range(7,end+1))
        view=xml.find(f"{ns}sheetViews/{ns}sheetView")
        assert view is not None
        pane=view.find(ns+"pane")
        if pane is None or pane.get("xSplit")!="1" or pane.get("ySplit")!="6":
            import re
            start=re.search(r'<((?:\w+:)?)sheetView\b[^>]*>',raw)
            assert start
            prefix=start.group(1)
            node=f'<{prefix}pane xSplit="1" ySplit="6" topLeftCell="B7" activePane="bottomRight" state="frozen"/>'
            original=start.group()
            rest=raw[start.end():]
            if original.endswith("/>"):
                tag=original[:-2]+">"+node+f"</{prefix}sheetView>"
            else:
                rest=re.sub(r'<(?:\w+:)?pane\b[^>]*/>',"",rest,count=1)
                tag=original+node
            raw=raw[:start.start()]+tag+rest
            files[path]=raw.encode("utf-8")
            check=ET.fromstring(files[path]).findall(f".//{ns}pane")
            assert len(check)==1 and check[0].get("topLeftCell")=="B7"
        print(tabs[i-1].get("name"), len(rows)-1, table.get("ref"))
    with zipfile.ZipFile(fixed,"w",compression=zipfile.ZIP_DEFLATED) as out:
        for name,content in files.items():
            out.writestr(name,content)


def main():
    sheets=data()
    node=DEPS/"node"/"bin"/"node.exe"
    packages=DEPS/"node"/"node_modules"
    assert (packages/"@oai"/"artifact-tool").is_dir() and node.is_file(), "Use bundled Python"
    junction=BASE/"node_modules"
    assert not os.path.lexists(junction), "Another build is active or node_modules already exists"
    with tempfile.TemporaryDirectory(prefix="book-",dir=BASE) as folder:
        tmp=Path(folder)
        _winapi.CreateJunction(str(packages),str(junction))
        try:
            subprocess.run([str(node),str(BASE/"build.mjs"),str(tmp),*sys.argv[1:]],cwd=BASE,
                input=json.dumps(sheets,ensure_ascii=False).encode(),check=True,
                creationflags=subprocess.CREATE_NO_WINDOW,
                env={**os.environ,"TEMP":folder,"TMP":folder})
        finally:
            assert os.path.samefile(junction,packages) and os.path.isjunction(junction)
            os.rmdir(junction)
        fixed=tmp/"verified.xlsx"
        validate(tmp/"book.xlsx",sheets,fixed)
        if sheets!=data():
            raise SystemExit("Source data changed during export. Please rebuild.")
        TARGET.parent.mkdir(exist_ok=True,parents=True)
        os.replace(fixed,TARGET)
        print(TARGET,TARGET.stat().st_size,"bytes")


if __name__=="__main__":
    main()

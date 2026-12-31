"""Run a matrix of real game simulations using disposable profiles and silent private desktops."""
from pathlib import Path
import argparse,os,re,sys,subprocess,concurrent.futures as cf
root=Path(__file__).resolve().parents[1]
def run(case):
    tag,level=case
    name=args.name+tag+f'{level:02d}'
    logfile=root/'check'/(name+'.txt')
    cmd=[sys.executable,'-B','-X','utf8','qa.py',name,'tests/campaign',str(level),str(args.timeout),str(args.tier)]
    r=subprocess.run(cmd,cwd=root,creationflags=subprocess.CREATE_NO_WINDOW,capture_output=True,encoding='utf8',errors='replace')
    data=logfile.read_text('utf8') if logfile.exists() else ''
    result=[row.split() for row in data.splitlines() if row.startswith('RESULT ')]
    expected=[args.tier] if "One" in name else list(range(args.tier,0,-1))
    ok=not r.returncode and not any(k in data for k in ('ERROR','broken','fallback','NO_BATTLE')) and [int(x[2]) for x in result]==expected and all(x[6]=='WIN' for x in result)
    print(name, r.returncode, ','.join('%s=%s(%s/%s)'%(x[2],x[6],x[3],x[4]) for x in result) or 'CHECK',flush=True)
    return ok
if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('name',type=str)
    p.add_argument('stages',nargs='*')
    p.add_argument('--jobs',type=int,default=2,choices=range(1,5))
    p.add_argument('--tier',type=int,default=4,choices=range(1,5))
    p.add_argument('--timeout',type=int,default=300000)
    args=p.parse_args()
    assert re.fullmatch('[A-Za-z0-9_]+',args.name) and not any(k in args.name for k in ('base','siege','frontier'))
    assert Path(os.environ["GENESIS_DIR"],"main.kra").is_file()
    cases=[]
    for k in (args.stages or list(map(str,range(1,25)))):
        tag,num=re.fullmatch(r'(siege|frontierpass|frontier)?([0-9]+)',k).groups()
        assert 1<=int(num)<=24 and (tag!="frontierpass" or int(num)==3)
        cases.append((tag or '',int(num)))
    assert len(set(cases))==len(cases)
    with cf.ThreadPoolExecutor(max_workers=args.jobs) as pool:
        results=list(pool.map(run,cases))
    sys.exit(0 if all(results) else 1)

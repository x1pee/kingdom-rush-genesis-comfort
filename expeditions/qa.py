from pathlib import Path
import ctypes as c,ctypes.wintypes as w,shutil,os,uuid,sys,subprocess,re
root=Path(__file__).parent.resolve()
game=Path(os.environ['GENESIS_DIR'])/'Kingdom Rush Genesis.exe'
profile=Path(os.environ['APPDATA'])/'kingdom_rush_genesis'
name='GenesisRQA_'+uuid.uuid4().hex[:12]
qa=profile.parent/name
run_id=sys.argv[1]
assert re.fullmatch(r'[A-Za-z0-9_-]+',run_id)
candidate=root/('candidate' if os.environ.get('GENESIS_CANDIDATE')=='1' else 'build')/'GenesisComfort.lua'
if 'base' in run_id: candidate=profile/'GenesisComfort.lua'
out=root/'check'/(run_id+'.txt')
out.parent.mkdir(exist_ok=True)
out.write_text('','utf8')
u=c.WinDLL('user32',use_last_error=True)
kernel=c.WinDLL('kernel32',use_last_error=True)
H=w.HANDLE
class Startup(c.Structure):
    _fields_=[('cb',w.DWORD),('res',w.LPWSTR),('desktop',w.LPWSTR),('title',w.LPWSTR)]+[(s,w.DWORD) for s in ('x','y','w','h','xc','yc','fill','flags')]+[('show',w.WORD),('res2',w.WORD),('reserved',H),('stdin',H),('stdout',H),('stderr',H)]
class Process(c.Structure):
    _fields_=[('process',H),('thread',H),('pid',w.DWORD),('tid',w.DWORD)]
def api(lib,name,restype,*types):
    fn=getattr(lib,name)
    fn.restype=restype
    fn.argtypes=types
    return fn
desk=api(u,'CreateDesktopW',H,w.LPCWSTR,H,H,w.DWORD,w.DWORD,H)(name,None,None,0,0x1ff,None)
assert desk
start=Startup()
start.cb=c.sizeof(start)
start.desktop=name
start.flags=1
info=Process()
create=api(kernel,'CreateProcessW',w.BOOL,w.LPCWSTR,w.LPWSTR,H,H,w.BOOL,w.DWORD,H,w.LPCWSTR,c.POINTER(Startup),c.POINTER(Process))
close=api(kernel,'CloseHandle',w.BOOL,H)
wait=api(kernel,'WaitForSingleObject',w.DWORD,H,w.DWORD)
os.environ['ALSOFT_DRIVERS']='null'
os.environ['SDL_AUDIODRIVER']='dummy'
from_settings = '--from-settings' in sys.argv[6:]
module = 'ComfortBody' if from_settings else 'GenesisComfort'
probe = 'GenesisComfort' if from_settings else 'TrialProbe'
qa.mkdir()
try:
    shutil.copyfile(candidate,qa/(module+'.lua'))
    for f in profile.glob('slot_*.lua'):shutil.copyfile(f,qa/f.name)
    # Optional test loadout in the disposable copy only. Never write into a player's slot.
    group=re.search(r'SchoolSet([1-4])',run_id)
    if group and sys.argv[2]=='tests/native_cast':
        assert qa.parent==profile.parent and qa.name.startswith('GenesisRQA_')
        positions=re.findall(r'card\("([a-z_]+)",',(root/'legacy.lua').read_text('utf8'))
        assert len(positions)==12
        pos=3*(int(group[1])-1)
        file=qa/'slot_1.lua'
        data=file.read_text('utf-8-sig')
        selection=''.join(f'[{i+1}] = "{power}";' for i,power in enumerate(positions[pos:pos+3]))
        data,n=re.subn(r'(\["powers"\]\s*=\s*\{\s*\["selected"\]\s*=\s*\{)[^}]*',lambda m:m[1]+selection,data)
        assert n==1
        file.write_text(data,encoding='utf8')
    s=(profile/'settings.lua').read_text('utf-8-sig')
    s=re.sub(r'(\["volume_(fx|music)"\]\s*=\s*)[^;]+;',r'\g<1>0;',s)
    assert all(('"volume_'+k+'"] = 0;') in s for k in ('music','fx'))
    (qa/'settings.lua').write_text(s.replace('"GenesisComfort"', '"'+probe+'"'),'utf-8')
    code=(root/(sys.argv[2]+'.lua')).read_text('utf-8').replace('@OUT@',out.as_posix()).replace('@RUN@',run_id)
    code='if love.audio then love.audio.setVolume(0) end\n'+code
    if from_settings:
        # Keep the installed entry name. The game may read settings before
        # switching to the disposable identity.
        code=code.replace('require("GenesisComfort")','require("ComfortBody")')
    (qa/(probe+'.lua')).write_text(code,'utf-8')
    options=['-level',sys.argv[3]] if sys.argv[3]!='menu' else []
    if len(sys.argv)>5:
        diff=int(sys.argv[5])
        assert 1<=diff<=4
        options+=['-diff',str(diff)]
    if 'siege' in run_id: (qa/'Expeditions.txt').write_text('siege','ascii')
    if 'frontier' in run_id:
        (qa/'Expeditions.txt').write_text('frontierpass' if 'frontierpass' in run_id else 'frontier','ascii')
        shutil.copytree(root/'assets',qa/'assets')
    entry=[] if from_settings else ['-custom_script',probe]
    cmd=c.create_unicode_buffer(subprocess.list2cmdline([str(game),'-identity',name,*entry,*options]))
    if not create(str(game),cmd,None,None,False,0x08004000,None,str(game.parent),c.byref(start),c.byref(info)):
        raise c.WinError(c.get_last_error())
    close(info.thread)
    if wait(info.process,int(sys.argv[4]) if len(sys.argv)>4 else 54000)!=0:
        api(kernel,'TerminateProcess',w.BOOL,H,w.UINT)(info.process,1)
        wait(info.process,4000)
    status=w.DWORD()
    api(kernel,'GetExitCodeProcess',w.BOOL,H,c.POINTER(w.DWORD))(info.process,c.byref(status))
    close(info.process)
    print('exit',status.value)
    for pic in qa.glob('QA-*.png'):shutil.copyfile(pic,out.parent/(run_id+'-'+pic.name))
    print(out.read_text('utf8')[-1300:])
    if status.value: sys.exit(status.value)
    logged=out.read_text('utf8')
    if not logged or 'ERROR' in logged or 'broken ' in logged: sys.exit(2)
finally:
    api(u,'CloseDesktop',w.BOOL,H)(desk)
    assert qa.resolve()==qa and qa.parent==profile.parent and qa.name==name
    shutil.rmtree(qa)

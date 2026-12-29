from pathlib import Path
import ctypes as C
import zipfile

P, S, I, Z = C.c_void_p, C.c_char_p, C.c_int, C.c_size_t


def run(root, script, chunks=()):
    """Use a trusted local installation. No game executable, Steam, saves or HTTP."""
    lib = C.CDLL(str(Path(root).resolve()/"lua51.dll"))

    def bind(name, result, *args):
        f = getattr(lib,"lua"+name)
        f.argtypes, f.restype = args,result
        return f

    state = bind("L_newstate", P)()
    if not state:
        raise MemoryError()
    load = bind("L_loadbuffer",I,P,S,Z,S)
    call = bind("_pcall", I, P,I,I,I)
    read = bind("_tolstring", S, P,I,P)
    put = bind("_setfield",None,P,I,S)
    try:
        bind("L_openlibs",None,P)(state)

        def check(status):
            if status:
                raise RuntimeError(read(state,-1,None).decode("utf8","replace"))

        if chunks:
            with zipfile.ZipFile(Path(root)/"main.kra") as z:
                for key,name in chunks:
                    data = z.read(name)
                    check(load(state,data,len(data),name.encode()))
                    put(state,-10002,key.encode())
        data = script.encode()
        check(load(state,data,len(data),b"@heroes-check.lua"))
        check(call(state,0,1,0))
        result = read(state,-1,None)
        return result.decode("utf8") if result else ""
    finally:
        bind("_close",None,P)(state)

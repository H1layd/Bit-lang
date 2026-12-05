"""Load a Bit DLL normally in this process; never inject into another process."""
import ctypes as c
from ctypes import wintypes as w
import json, struct, sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
path=Path(sys.argv[1]).resolve(); data=path.read_bytes()
pe=struct.unpack_from('<I',data,60)[0]; opt=pe+24
preferred=struct.unpack_from('<Q',data,opt+24)[0]
size=struct.unpack_from('<I',data,opt+56)[0]
k=c.WinDLL('kernel32',use_last_error=True)
k.LoadLibraryExW.argtypes=[w.LPCWSTR,w.HANDLE,w.DWORD];k.LoadLibraryExW.restype=w.HMODULE
k.GetProcAddress.argtypes=[w.HMODULE,c.c_char_p];k.GetProcAddress.restype=c.c_void_p
k.FreeLibrary.argtypes=[w.HMODULE];k.FreeLibrary.restype=w.BOOL
k.VirtualAlloc.argtypes=[c.c_void_p,c.c_size_t,w.DWORD,w.DWORD];k.VirtualAlloc.restype=c.c_void_p
k.VirtualFree.argtypes=[c.c_void_p,c.c_size_t,w.DWORD];k.VirtualFree.restype=w.BOOL
k.GetCurrentProcess.restype=w.HANDLE
k.GetProcessHandleCount.argtypes=[w.HANDLE,c.POINTER(w.DWORD)];k.GetProcessHandleCount.restype=w.BOOL

def handles():
 value=w.DWORD();assert k.GetProcessHandleCount(k.GetCurrentProcess(),c.byref(value));return value.value

def cycle(stress=False):
 h=k.LoadLibraryExW(str(path),None,0x1100)
 if not h:raise c.WinError(c.get_last_error())
 try:
  assert h!=preferred,'test must exercise a relocated image'
  def fn(name,result,*args):
   address=k.GetProcAddress(h,name.encode('ascii'));assert address,name
   return c.WINFUNCTYPE(result,*args)(address)
  assert fn('add',c.c_int64,c.c_int64,c.c_int64)(-12,54)==42
  assert fn('mixed',c.c_double,c.c_int64,c.c_double,c.c_bool,c.c_double,c.c_int64,c.c_double,c.c_int64,c.c_int64)(1,2.5,True,4.25,5,6.75,7,8)==35.5
  assert fn('many',c.c_int64,*([c.c_int64]*16))(*range(1,17))==136
  assert fn('flip',c.c_bool,c.c_bool)(False) is True
  assert fn('flip',c.c_bool,c.c_bool)(True) is False
  assert fn('scaled',c.c_double,c.c_double)(4.0)==6.0
  assert fn('borrowed',c.c_int64)()==42
  assert fn('factorial',c.c_int64,c.c_int64)(10)==3628800
  assert fn('get',c.c_int64)()==7,'module globals must reset after a real unload'
  fn('set',None,c.c_int64)(91)
  assert fn('get',c.c_int64)()==91
  if stress:
   add=fn('add',c.c_int64,c.c_int64,c.c_int64)
   def worker(index):
    for value in range(1000):assert add(value,index)==value+index
   with ThreadPoolExecutor(max_workers=4) as pool:list(pool.map(worker,range(4)))
  assert not k.GetProcAddress(h,b'_bit_export_add'),'only public requested names are exported'
 finally:
  assert k.FreeLibrary(h)

# Occupy the preferred image base so loader relocation is required.
reserved=k.VirtualAlloc(preferred,size,0x2000,1)
try:
 cycle(True);before=handles()
 for _ in range(100):cycle()
 after=handles();assert after==before,(before,after)
 print(json.dumps(dict(cycles=100,relocation=True,scalar_abi=True,host_threads=4,mixed_float=True,stack16=True,globals_reset=True,handles_before=before,handles_after=after)))
finally:
 if reserved:assert k.VirtualFree(reserved,0,0x8000)

import ctypes as c
from ctypes import wintypes as w
import json, os, struct, subprocess, time, zlib, traceback
from pathlib import Path
root=Path(__file__).parent
u=c.WinDLL('user32',use_last_error=True); g=c.WinDLL('gdi32',use_last_error=True)
u.GetWindowThreadProcessId.argtypes=[w.HWND,c.POINTER(w.DWORD)];u.GetWindowThreadProcessId.restype=w.DWORD
u.GetClientRect.argtypes=[w.HWND,c.POINTER(w.RECT)];u.GetClientRect.restype=w.BOOL
u.GetDC.argtypes=[w.HWND];u.GetDC.restype=w.HDC
u.ReleaseDC.argtypes=[w.HWND,w.HDC]
u.PrintWindow.argtypes=[w.HWND,w.HDC,w.UINT];u.PrintWindow.restype=w.BOOL
u.PostMessageW.argtypes=[w.HWND,w.UINT,w.WPARAM,w.LPARAM]
g.CreateCompatibleDC.argtypes=[w.HDC];g.CreateCompatibleDC.restype=w.HDC
g.CreateCompatibleBitmap.argtypes=[w.HDC,c.c_int,c.c_int];g.CreateCompatibleBitmap.restype=w.HBITMAP
g.SelectObject.argtypes=[w.HDC,w.HGDIOBJ];g.SelectObject.restype=w.HGDIOBJ
g.GetDIBits.argtypes=[w.HDC,w.HBITMAP,w.UINT,w.UINT,c.c_void_p,c.c_void_p,w.UINT]
g.DeleteObject.argtypes=[w.HGDIOBJ];g.DeleteDC.argtypes=[w.HDC]
class Header(c.Structure):
 _fields_=[('size',w.DWORD),('width',w.LONG),('height',w.LONG),('planes',w.WORD),('bits',w.WORD),('compression',w.DWORD),('image',w.DWORD),('x',w.LONG),('y',w.LONG),('used',w.DWORD),('important',w.DWORD)]
def chunk(kind,data): return struct.pack('>I',len(data))+kind+data+struct.pack('>I',zlib.crc32(kind+data)&0xffffffff)
def capture(h):
 r=w.RECT();assert u.GetClientRect(h,c.byref(r));width=r.right; height=r.bottom
 dc=u.GetDC(h); mem=g.CreateCompatibleDC(dc); bmp=g.CreateCompatibleBitmap(dc,width,height);old=g.SelectObject(mem,bmp)
 try:
  assert u.PrintWindow(h,mem,1)
  g.SelectObject(mem,old)
  info=Header(c.sizeof(Header),width,-height,1,32,0,0,0,0,0,0)
  data=(c.c_ubyte*(width*height*4))();assert g.GetDIBits(mem,bmp,0,height,data,c.byref(info),0)==height
  raw=bytes(data)
  def rgb(x,y):
   off=(y*width+x)*4;return [raw[off+2],raw[off+1],raw[off]]
  scan=b''.join(b'\0'+bytes(v for x in range(width) for v in rgb(x,y)) for y in range(height))
  png=b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',width,height,8,2,0,0,0))+chunk(b'IDAT',zlib.compress(scan))+chunk(b'IEND',b'')
  (root/'rectangle.png').write_bytes(png)
  assert rgb(30,30)==[255,64,64],rgb(30,30)
  assert rgb(30,200)==[64,128,255],rgb(30,200)
  return dict(width=width,height=height,top=rgb(30,30),bottom=rgb(30,200))
 finally:
  g.SelectObject(mem,old);g.DeleteObject(bmp);g.DeleteDC(mem);u.ReleaseDC(h,dc)

u.GetWindowRect.argtypes=[w.HWND,c.POINTER(w.RECT)]
u.SetWindowPos.argtypes=[w.HWND,w.HWND,c.c_int,c.c_int,c.c_int,c.c_int,w.UINT]
u.GetGuiResources.argtypes=[w.HANDLE,w.DWORD];u.GetGuiResources.restype=w.DWORD
k=c.WinDLL('kernel32',use_last_error=True)
k.OpenProcess.argtypes=[w.DWORD,w.BOOL,w.DWORD];k.OpenProcess.restype=w.HANDLE
k.CloseHandle.argtypes=[w.HANDLE]
class Memory(c.Structure):
 _fields_=[('size',w.DWORD),('faults',w.DWORD),('peak',c.c_size_t),('working',c.c_size_t),('peak_paged',c.c_size_t),('paged',c.c_size_t),('peak_nonpaged',c.c_size_t),('nonpaged',c.c_size_t),('peak_pagefile',c.c_size_t),('pagefile',c.c_size_t),('private',c.c_size_t)]
ps=c.WinDLL('psapi');ps.GetProcessMemoryInfo.argtypes=[w.HANDLE,c.c_void_p,w.DWORD]
def resources(handle):
 m=Memory();m.size=c.sizeof(m);assert ps.GetProcessMemoryInfo(handle,c.byref(m),m.size)
 return dict(gdi=u.GetGuiResources(handle,0),user=u.GetGuiResources(handle,1),private_bytes=m.private)
def wait(name,expected=None):
 path=root/name
 for _ in range(600):
  if p.poll() is not None:raise RuntimeError('probe exited '+str(p.returncode)+'\n'+(root/'probe.log').read_text(errors='replace'))
  try:
   text=path.read_text(encoding='utf-8')
   if text:
    if expected is not None:assert text==expected,(name,text)
    return text
  except (FileNotFoundError,PermissionError):pass
  time.sleep(.05)
 raise TimeoutError(name)
def test_text_input():
 wait('text-ready.flag');found={}
 u.GetWindowTextW.argtypes=[w.HWND,w.LPWSTR,c.c_int];u.GetWindowTextW.restype=c.c_int
 callback=c.WINFUNCTYPE(w.BOOL,w.HWND,w.LPARAM)
 @callback
 def visit(h,arg):
  pid=w.DWORD();u.GetWindowThreadProcessId(h,c.byref(pid));name=c.create_unicode_buffer(64);u.GetWindowTextW(h,name,64)
  if pid.value==p.pid:found[name.value]=h
  return True
 u.EnumWindows(visit,0);a=found['Bit text A'];b=found['Bit text B']
 def post(h,code,repeat=1,message=0x102):assert u.PostMessageW(h,message,code,repeat)
 def step(number):
  (root/('text-go'+str(number)+'.flag')).write_text('go');wait('text-step'+str(number)+'.flag','ok')
 for cp in 'Az09 Жё':post(a,ord(cp))
 for cp in [13,9,8,3,127]:post(a,cp)
 post(b,ord('Я'));step(0)
 post(a,ord('я'),300);step(1)
 for cp in [0xd83d,0xde42,0xdc00,0xd800,ord('Q')]:post(a,cp)
 post(a,0x10437,message=0x109);step(2)
 post(a,0xd83d);step(3);post(a,0xde00);step(4)
 post(a,0xffff,message=0x109);post(a,0x110000,message=0x109);post(a,13,2);step(5)
 post(a,0xd83d,2);post(a,0xde00,2);step(6)

try:
 for path in root.glob('*.flag'):
  if path.name!='text.flag':path.unlink()
 for filename in ['probe-error.txt','probe-result.json']:
  (root/filename).unlink(missing_ok=True)
 with (root/'probe.log').open('wb') as log:
  p=subprocess.Popen([str(root/'probe.exe')],stdout=log,stderr=subprocess.STDOUT)
  handle=k.OpenProcess(0x410,False,p.pid);assert handle
  try:
   if (root/'text.flag').exists():test_text_input()
   wait('ready.flag')
   found=[]
   callback=c.WINFUNCTYPE(w.BOOL,w.HWND,w.LPARAM)
   @callback
   def enum(hwnd,arg):
    pid=w.DWORD();u.GetWindowThreadProcessId(hwnd,c.byref(pid))
    if pid.value==p.pid and u.IsWindowVisible(hwnd):found.append(hwnd)
    return True
   u.EnumWindows(enum,0);assert found
   h=found[0];time.sleep(.4);image=capture(h)
   u.PostMessageW(h,0x200,0,(60<<16)|50)
   u.PostMessageW(h,0x201,1,(60<<16)|50);wait('mouse-down.flag','50,60')
   u.PostMessageW(h,0x202,0,(60<<16)|50);wait('mouse-up.flag')
   u.PostMessageW(h,0x100,65,1);wait('key-down.flag','true')
   u.PostMessageW(h,0x101,65,0xc0000001);wait('key-up.flag','false')
   r=w.RECT();cr=w.RECT();u.GetWindowRect(h,c.byref(r));u.GetClientRect(h,c.byref(cr))
   assert u.SetWindowPos(h,0,0,0,r.right-r.left+100,r.bottom-r.top+20,0x16)
   for _ in range(200):
    try:
     if (root/'size.flag').read_text(encoding='utf-8')=='500,320':break
    except (FileNotFoundError,PermissionError):pass
    time.sleep(.05)
   else:raise AssertionError('resize not observed')
   u.PostMessageW(h,0x10,0,0);wait('close-request.flag','alive')
   wait('baseline.flag');before=resources(handle)
   (root/'go.flag').write_text('go')
   wait('done.flag','100');after=resources(handle)
   assert before['gdi']==after['gdi'],(before,after)
   assert before['user']==after['user'],(before,after)
   (root/'finish.flag').write_text('finish')
   assert p.wait(timeout=30)==0
   result=dict(image=image,mouse=True,keyboard=True,resize=True,close_request=True,owner_checks=3,cycles=100,before=before,after=after)
   (root/'probe-result.json').write_text(json.dumps(result,indent=2),encoding='utf-8')
  finally:
   k.CloseHandle(handle)
   if p.poll() is None:p.kill();p.wait()
except Exception:
 (root/'probe-error.txt').write_text(traceback.format_exc(),encoding='utf-8');raise

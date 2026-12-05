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
u.ClientToScreen.argtypes=[w.HWND,c.POINTER(w.POINT)];u.ClientToScreen.restype=w.BOOL
u.SetCursorPos.argtypes=[c.c_int,c.c_int];u.SetCursorPos.restype=w.BOOL
u.GetCursorPos.argtypes=[c.POINTER(w.POINT)];u.GetCursorPos.restype=w.BOOL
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
  origin=w.POINT(0,0); assert u.ClientToScreen(h,c.byref(origin))
  desktop=u.GetDC(None)
  try: assert g.BitBlt(mem,0,0,width,height,desktop,origin.x,origin.y,0x00CC0020)
  finally: u.ReleaseDC(None,desktop)
  g.SelectObject(mem,old)
  info=Header(c.sizeof(Header),width,-height,1,32,0,0,0,0,0,0)
  data=(c.c_ubyte*(width*height*4))();assert g.GetDIBits(mem,bmp,0,height,data,c.byref(info),0)==height
  raw=bytes(data)
  def rgb(x,y):
   off=(y*width+x)*4;return [raw[off+2],raw[off+1],raw[off]]
  if (root/'text.flag').exists():
   def ink(left,top,wid,hei):return sum(max(abs(a-b) for a,b in zip(rgb(x,y),[16,24,32]))>4 for y in range(top,top+hei) for x in range(left,left+wid))
   assert ink(20,190,350,32)>100,'Cyrillic text missing'
   assert ink(20,230,500,40)>100,'second font missing'
   assert ink(20,280,300,60)>100,'multiline text missing'
   assert rgb(410,200)==[0,0,255],'shape shader was not restored after text'
  scan=b''.join(b'\0'+bytes(v for x in range(width) for v in rgb(x,y)) for y in range(height))
  png=b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',width,height,8,2,0,0,0))+chunk(b'IDAT',zlib.compress(scan))+chunk(b'IEND',b'')
  (root/'overlay.png').write_bytes(png)
  for x,y,wanted in [(5,5,[16,24,32]),(40,40,[106,176,146]),(40,120,[255,178,112]),(20,100,[16,24,32]),(240,60,[128,191,255]),(210,30,[16,24,32]),(310,30,[255,178,112]),(330,30,[16,24,32])]:
   assert all(abs(a-b)<=3 for a,b in zip(rgb(x,y),wanted)),(x,y,rgb(x,y),wanted)
  return dict(width=width,height=height,orange=rgb(40,120))
 finally:
  g.SelectObject(mem,old);g.DeleteObject(bmp);g.DeleteDC(mem);u.ReleaseDC(h,dc)

g.BitBlt.argtypes=[w.HDC,c.c_int,c.c_int,c.c_int,c.c_int,w.HDC,c.c_int,c.c_int,w.DWORD];g.BitBlt.restype=w.BOOL
u.GetWindowRect.argtypes=[w.HWND,c.POINTER(w.RECT)];u.GetWindowRect.restype=w.BOOL
u.ShowWindow.argtypes=[w.HWND,c.c_int];u.ShowWindow.restype=w.BOOL
u.IsIconic.argtypes=[w.HWND];u.IsIconic.restype=w.BOOL
u.SetWindowPos.argtypes=[w.HWND,w.HWND,c.c_int,c.c_int,c.c_int,c.c_int,w.UINT];u.SetWindowPos.restype=w.BOOL
u.SetProcessDpiAwarenessContext.argtypes=[c.c_void_p];u.SetProcessDpiAwarenessContext(c.c_void_p(-4))
p=None
try:
 for name in ['ready.flag','resized.flag']: (root/name).unlink(missing_ok=True)
 with (root/'host.log').open('w') as log:
  p=subprocess.Popen([str(root/'host.exe'),'overlay.dll']+(['hardware'] if (root/'hardware.flag').exists() else [])+(['--flip'] if (root/'flip.flag').exists() else [])+(['--rgba'] if (root/'rgba.flag').exists() else []),cwd=root,stdout=log,stderr=log)
  def wait_file(name):
   for _ in range(600):
    if p.poll() is not None: raise RuntimeError(f'host exited 0x{p.returncode&0xffffffff:08x}\n'+(root/'host.log').read_text())
    if (root/name).exists():return
    time.sleep(.05)
   raise TimeoutError(name)
  wait_file('ready.flag')
  found=[]
  CALLBACK=c.WINFUNCTYPE(w.BOOL,w.HWND,w.LPARAM)
  @CALLBACK
  def visit(h,unused):
   pid=w.DWORD();u.GetWindowThreadProcessId(h,c.byref(pid))
   if pid.value==p.pid and u.IsWindowVisible(h):found.append(h)
   return True
  u.EnumWindows(visit,0);assert found
  h=found[0];assert u.SetWindowPos(h,w.HWND(-1),40,40,0,0,0x0001|0x0040)
  time.sleep(.3);image=capture(h)
  u.ShowWindow(h,6);time.sleep(.15);assert u.IsIconic(h)
  u.ShowWindow(h,9);time.sleep(.2);assert not u.IsIconic(h);capture(h)
  r=w.RECT();u.GetClientRect(h,c.byref(r));outer=w.RECT();u.GetWindowRect(h,c.byref(outer))
  assert u.SetWindowPos(h,w.HWND(-1),40,40,800+outer.right-outer.left-r.right,480+outer.bottom-outer.top-r.bottom,0x0040)
  wait_file('resized.flag');time.sleep(.2);resized=capture(h)
  u.PostMessageW(h,0x10,0,0);code=p.wait(timeout=90);assert code==0,(code,(root/'host.log').read_text())
  result=dict(ok=True,initial=image,resized=resized,host=json.loads((root/'host.log').read_text().splitlines()[-1]))
except Exception:
 result=dict(ok=False,error=traceback.format_exc())
 if p is not None and p.poll() is None:
  p.terminate();p.wait(timeout=10)
(root/'result.json').write_text(json.dumps(result,indent=2),encoding='utf-8')

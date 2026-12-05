#!/usr/bin/env python3
"""Build native Windows DLLs without external tools; optionally load on Windows."""
import argparse, json, os, struct, subprocess, tempfile, uuid
from pathlib import Path
ROOT=Path(__file__).resolve().parent.parent
NAMES=['add','mixed','many','flip','get','set','scaled','factorial','borrowed']
def run(cmd,**kw):
 r=subprocess.run([str(x) for x in cmd],capture_output=True,encoding='utf-8',timeout=120,**kw)
 if r.returncode:raise RuntimeError(str(cmd)+'\n'+r.stdout+r.stderr)
 return r.stdout

def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('--compiler',type=Path,default=ROOT/'bitc');p.add_argument('--host');p.add_argument('--artifacts',type=Path,default=ROOT/'build/dll-artifacts');a=p.parse_args();compiler=a.compiler.resolve()
 with tempfile.TemporaryDirectory(prefix='bit dll ') as folder:
  work=Path(folder);source=ROOT/'tests/windows/dll/scalars.bit';dll=work/'scalars.dll'
  env=dict(os.environ,BIT_LINKER='own',BIT_NO_UPDATE_CHECK='1',PATH=str(work/'no-helper-tools'))
  command=[compiler,'build',source,'--dll']
  for name in NAMES:command+=['--export',name]
  command+=['-o',dll]
  run(command,cwd=ROOT,env=env);first=dll.read_bytes();run(command,cwd=ROOT,env=env);assert first==dll.read_bytes()
  pe=struct.unpack_from('<I',first,60)[0];opt=pe+24
  assert first[:2]==b'MZ' and first[pe:pe+4]==b'PE\0\0'
  assert struct.unpack_from('<H',first,pe+22)[0]&0x2000
  assert struct.unpack_from('<II',first,opt+112)!=(0,0),'missing export directory'
  assert struct.unpack_from('<II',first,opt+112+5*8)!=(0,0),'missing relocations'
  print('deterministic PE DLL, exports/relocations, empty helper PATH passed',flush=True)
  for text,flags in [
   ('fn helper(string x) { do(x >> ch("b")); return 1; } fn f() { return helper("a"); }',['--export','f']),
   ('fn helper(string x) { return x; } fn f() { return 1; }',['--export','f']),
   ('fn f() { string x = "a"; return 1; }',['--export','f']),
   ('fn helper(string x) { return x >> sz; } fn f() { return helper("a"); }',['--export','f']),
   ('fn helper(string x) { return 1; } fn f() { return helper("value {42}"); }',['--export','f']),
   ('fn f(string x) { return 1; }',['--export','f']),
   ('string caption = "x"; fn f() { return 1; }',['--export','f']),
   ('fn f(string x) { return x; }',['--export','f']),
   ('fn f() { mas a = (1, 2); return 1; }',['--export','f']),
   ('fn f() { recover { num x = 1; } else {} return 1; }',['--export','f']),
   ('fn f() { return 1; }',['--export','missing']),
   ('host {} fn f() { return 1; }',['--export','f']),
   ('num x = 1 + 2; fn f() { return x; }',['--export','f']),
   ('fn f() { return 1; }',['--export','f','--os','linux']),
  ]:
   bad=work/'bad.bit';bad.write_text(text)
   saved=dll.read_bytes();r=subprocess.run([compiler,'build',bad,'--dll',*flags,'-o',dll],env=env,capture_output=True,timeout=60)
   assert r.returncode==1 and dll.read_bytes()==saved,(text,r.stdout,r.stderr)
  print('unsupported ABI/host/initializers/targets rejected without changing output',flush=True)
  a.artifacts.mkdir(parents=True,exist_ok=True)
  (a.artifacts/'scalars.dll').write_bytes(first)
  if not a.host:return
  opts=['-o','BatchMode=yes','-o','ConnectTimeout=10'];remote='bit-dll-'+uuid.uuid4().hex[:12]
  run(['ssh',*opts,a.host,'mkdir '+remote])
  try:
   run(['scp','-q',*opts,dll,ROOT/'tests/windows/dll/load.py',a.host+':'+remote+'/'])
   result=run(['ssh',*opts,a.host,f'cd {remote} && python -X utf8 load.py scalars.dll'])
   data=json.loads(result);assert data['cycles']==100
   (a.artifacts/'result.json').write_text(json.dumps(data,indent=2));print(result,flush=True)
  finally:run(['ssh',*opts,a.host,f'powershell -NoProfile -Command "Remove-Item -Recurse -Force {remote}"'])
if __name__=='__main__':main()

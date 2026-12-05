#!/usr/bin/env python3
"""Install dx11 offline, build a Bit DLL, optionally test Present on Windows.
MinGW builds only the independent C test host, never the Bit DLL.
"""
import argparse,json,os,re,shutil,subprocess,tempfile,time,uuid
from pathlib import Path
ROOT=Path(__file__).resolve().parent.parent
EXPORTS=['attach','frame','detach','status','count','outside']
def run(cmd,**kw):
 r=subprocess.run([str(x) for x in cmd],capture_output=True,encoding='utf-8',timeout=120,**kw)
 if r.returncode:raise RuntimeError(str(cmd)+'\n'+r.stdout+r.stderr)
 return r.stdout

def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('--compiler',type=Path,default=ROOT/'bitc');p.add_argument('--packages',type=Path,required=True);p.add_argument('--revision');p.add_argument('--host');p.add_argument('--hardware',action='store_true');p.add_argument('--stress',action='store_true');p.add_argument('--text',action='store_true');p.add_argument('--flip',action='store_true');p.add_argument('--rgba',action='store_true');p.add_argument('--artifacts',type=Path,default=ROOT/'build/dx11-validation');a=p.parse_args()
 assert not (a.stress and a.text), '--text and --stress select separate fixtures'
 compiler=a.compiler.resolve();origin=a.packages.resolve();a.artifacts=a.artifacts.resolve();a.artifacts.mkdir(parents=True,exist_ok=True)
 with tempfile.TemporaryDirectory(prefix='bit dx11 offline ') as folder:
  work=Path(folder);index=work/'index';index.mkdir();project=work/'project';project.mkdir()
  revision=a.revision or '1'*40
  if a.revision:
   assert len(revision)==40 and all(c in '0123456789abcdef' for c in revision)
   snapshot=work/'snapshot'
   for name in run(['git','ls-tree','-r','--name-only',revision,'--','packages/dx11'],cwd=origin).splitlines():
    target=snapshot/name;target.parent.mkdir(parents=True,exist_ok=True);target.write_bytes(subprocess.check_output(['git','show',revision+':'+name],cwd=origin))
   origin=snapshot
  version=next(x.split()[1] for x in (origin/'packages/dx11/bit.pkg').read_text().splitlines() if x.startswith('version '))
  (index/'names').write_text('dx11\n');(index/'dx11').write_text(f'{version} {json.dumps(str(origin))} {revision} packages/dx11\n')
  env=dict(os.environ,BIT_HOME=str(work/'cache'),BIT_NIBBLE_INDEX=str(index),BIT_PLAIN='1',BIT_NO_UPDATE_CHECK='1')
  run([compiler,'add','dx11'],cwd=project,env=env)
  installed=next((work/'cache/nibble/dx11').rglob('lib.bit')).parent
  for path in (origin/'packages/dx11').rglob('*'):
   if path.is_file():assert (installed/path.relative_to(origin/'packages/dx11')).read_bytes()==path.read_bytes()
  locked=(project/'bit.lock').read_bytes()
  source=project/'overlay.bit';source.write_text((installed/'tests/text.bit').read_text(encoding='utf-8').replace('use "../lib.bit" as dx11;','use dx11;') if a.text else (installed/'tests/edge_cases.bit').read_text().replace('use "../lib.bit" as dx11;','use dx11;') if a.stress else (installed/'examples/overlay.bit').read_text().replace('use "../lib.bit" as dx11;','use dx11;'),encoding='utf-8')
  dll=a.artifacts/'overlay.dll';empty=work/'no helper tools';empty.mkdir()
  flags=sum((['--export',x] for x in EXPORTS+(['scenario','observation','drop'] if a.stress else [])+(['metric','new_font','free_font','text_scenario','text_observation','text_page'] if a.text else [])),[]);cmd=[compiler,'build',source,'--dll',*flags,'-o',dll]
  build_env=dict(env,PATH=str(empty),BIT_LINKER='own');run(cmd,cwd=project,env=build_env);data=dll.read_bytes();run(cmd,cwd=project,env=build_env);assert dll.read_bytes()==data
  if a.text:
   assembly=run([compiler,'asm',source,'--dll',*flags],cwd=project,env=build_env)
   front=assembly.split('\n.data',1)[0]
   assert not re.search(r'\bcall\s+_bit_(?:str_retain|own_str|drop_owned|str_adopt|cat)\b',front),'borrowed strings generated ownership/heap calls'
  assert (project/'bit.lock').read_bytes()==locked
  for osname in ['macos','linux','windows']:
   bad=project/'bad.bit';bad.write_text('use dx11; host { print(dx11.install(0,0)); }')
   r=subprocess.run([compiler,'build',bad,'--os',osname,'-o',work/'bad'],cwd=project,env=env,capture_output=True,timeout=60)
   assert r.returncode!=0 and b'Windows DLL' in r.stdout+r.stderr,(osname,r.stdout,r.stderr)
  plain=project/'plain.bit';plain.write_text('use dx11; host { print(1); }')
  for osname,arch in [('macos','arm64'),('macos','x86_64'),('linux','x86_64'),('windows','x86_64')]:
   image=work/('plain-'+osname+'-'+arch)
   run([compiler,'build',plain,'--os',osname,'--arch',arch,'-o',image],cwd=project,env=build_env)
   assert b'DXBC' not in image.read_bytes(),'unused dx11 import included shader runtime'
  print('offline dx11: installed files, deterministic DLL with empty PATH, target guards and unused imports passed',flush=True)
  if not a.host:return
  host_binary=work/'host.exe'
  run(['x86_64-w64-mingw32-gcc','-O1','-static',*(['-DBIT_DX11_STRESS=1'] if a.stress else []),*(['-DBIT_DX11_TEXT=1'] if a.text else []),ROOT/'tests/windows/dx11/host.c','-o',host_binary,'-ld3d11','-luser32','-lgdi32'])
  opts=['-o','BatchMode=yes','-o','ConnectTimeout=10'];remote='bit-dx11-'+uuid.uuid4().hex[:12];task='BitDX11-'+remote[9:]
  run(['ssh',*opts,a.host,'mkdir '+remote])
  try:
   run(['scp','-q',*opts,dll,host_binary,ROOT/'tests/windows/dx11/interactive.py',ROOT/'tests/windows/dx11/start.ps1',a.host+':'+remote+'/'])
   for enabled,name in [(a.hardware,'hardware'),(a.flip,'flip'),(a.rgba,'rgba'),(a.text,'text')]:
    if enabled:
     marker=work/(name+'.flag');marker.write_text(name);run(['scp','-q',*opts,marker,a.host+':'+remote+'/'])
   run(['ssh',*opts,a.host,f'powershell -NoProfile -ExecutionPolicy Bypass -File {remote}\\start.ps1 -TaskName {task}'])
   deadline=time.monotonic()+120
   while time.monotonic()<deadline:
    status=run(['ssh',*opts,a.host,f'python -c "from pathlib import Path; print((Path.home()/\'{remote}\'/\'result.json\').exists())"']).strip()
    if status=='True':break
    time.sleep(1)
   else:raise TimeoutError('DX11 desktop test')
   run(['scp','-q',*opts,a.host+':'+remote+'/result.json',a.host+':'+remote+'/host.log',a.artifacts])
   result=json.loads((a.artifacts/'result.json').read_text());assert result['ok'],result
   run(['scp','-q',*opts,a.host+':'+remote+'/overlay.png',a.artifacts])
   print(json.dumps(result),flush=True)
  finally:
   subprocess.run(['scp','-q',*opts,a.host+':'+remote+'/result.json',a.host+':'+remote+'/host.log',a.artifacts],capture_output=True,timeout=30)
   run(['ssh',*opts,a.host,f'powershell -NoProfile -Command "Stop-ScheduledTask -TaskName {task} -ErrorAction SilentlyContinue; Unregister-ScheduledTask -TaskName {task} -Confirm:$false -ErrorAction SilentlyContinue; Remove-Item -Recurse -Force {remote}"'])
if __name__=='__main__':main()

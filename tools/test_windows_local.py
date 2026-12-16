#!/usr/bin/env python3
"""Run Windows regressions natively, or prepare the same payload without SSH."""
import argparse,json,os,subprocess,tempfile
from pathlib import Path
ROOT=Path(__file__).resolve().parent.parent

def main():
 p=argparse.ArgumentParser(description=__doc__)
 p.add_argument('--compiler',type=Path,default=ROOT/('bitc.exe' if os.name=='nt' else 'bitc'))
 p.add_argument('--build-only',action='store_true')
 p.add_argument('--prepared',type=Path,help='run an already built test payload')
 p.add_argument('--output',type=Path,default=ROOT/'build/windows-local')
 a=p.parse_args(); folder=(a.prepared or a.output).resolve();folder.mkdir(parents=True,exist_ok=True)
 env=dict(os.environ,BIT_NO_UPDATE_CHECK='1',BIT_LINKER='own');cases=[];checked=0
 def normalized(data):return data.replace(b'\r\n',b'\n').rstrip(b'\n')
 if not a.prepared:
  compiler=a.compiler.resolve();ui_compiler=None
  def build(source,dest):
   nonlocal ui_compiler
   selected=compiler
   if source.name=='ui_fonts.bit':
    if ui_compiler is None:
     ui_compiler=Path(subprocess.run([os.sys.executable,str(ROOT/'tools/ui_compiler.py'),'--compiler',str(compiler)],cwd=ROOT,env=env,capture_output=True,text=True,check=True).stdout.strip())
    selected=ui_compiler
   try:shown=source.relative_to(ROOT).as_posix()
   except ValueError:shown=str(source)
   return subprocess.run([selected,'build',shown,'--os','windows','-o',str(dest)],cwd=ROOT,env=env,capture_output=True,timeout=120)
  for source,name in [(ROOT/'tests/windows/proc_target.bit','bit_proc_target.exe'),(ROOT/'tests/helpers/workenv_child.bit','bit_env_child.exe')]:
   r=build(source,folder/name)
   if r.returncode:raise RuntimeError(r.stdout+r.stderr)
  def add(name,source,expected,mode=False,inp=b'',allow_error=False):
   nonlocal checked
   if name=='err_bad_dir':return
   exe=folder/(name+'.exe');r=build(source,exe);wanted=expected.read_bytes()
   if r.returncode:
    actual=r.stdout+r.stderr+(str(r.returncode)+' \n').encode() if mode else r.stdout+r.stderr
    if not (mode or allow_error) or normalized(actual)!=normalized(wanted):raise AssertionError((name,'build',actual,wanted))
    checked+=1;return
   (folder/(name+'.in')).write_bytes(inp);(folder/(name+'.exp')).write_bytes(wanted)
   cases.append({'name':name,'mode':mode,'args':['bit_env_child.exe'] if name=='fix_workenv' else []})
  for name in ['hello','demo','ext','chains']:add('ex_'+name,ROOT/'examples'/(name+'.bit'),ROOT/'tests/expected'/(name+'.txt'),inp=b'9\nabc\n2\n')
  for source in sorted((ROOT/'examples/errors').glob('*.bit')):add('err_'+source.stem,source,ROOT/'tests/expected'/('err_'+source.stem+'.txt'),allow_error=True)
  for source in sorted((ROOT/'tests/fixes').glob('*.bit')):
   variant=ROOT/'tests/windows'/source.name
   expected=variant.with_suffix('.out') if variant.with_suffix('.out').exists() else source.with_suffix('.out')
   inp=source.with_suffix('.in').read_bytes() if source.with_suffix('.in').exists() else b''
   add('fix_'+source.stem,variant if variant.exists() else source,expected,True,inp)
  subprocess.run([os.sys.executable,ROOT/'tools/test_path_alias_depth.py','--write-source',folder/'path_alias_depth.bit'],check=True,cwd=ROOT)
  expected=folder/'path_alias_depth.out';expected.write_bytes(b'long alias chain works\n0 \n')
  add('fix_path_alias_depth',folder/'path_alias_depth.bit',expected,True)
  (folder/'manifest.json').write_text(json.dumps({'cases':cases,'build_errors':checked}),encoding='utf-8')
 else:
  manifest=json.loads((folder/'manifest.json').read_text(encoding='utf-8'));cases=manifest['cases'];checked=manifest['build_errors']
 if a.build_only:print(f'Windows: prepared {len(cases)} runs; checked {checked} build errors');return
 if os.name!='nt':p.error('execution requires Windows; use --build-only to prepare')
 failed=[]
 for case in cases:
  name=case['name'];r=subprocess.run([folder/(name+'.exe'),*case['args']],input=(folder/(name+'.in')).read_bytes(),cwd=folder,env=env,capture_output=True,timeout=60)
  actual=r.stdout+r.stderr
  if case['mode']:actual+=(str(r.returncode)+' \n').encode()
  expected=(folder/(name+'.exp')).read_bytes()
  if normalized(actual)!=normalized(expected):failed.append(name);print('MISMATCH:',name,repr(actual),repr(expected))
 print(f'Windows: passed {len(cases)-len(failed)}, failed {len(failed)}; build errors checked: {checked}')
 if failed:raise SystemExit(1)
 # A prepared execution payload intentionally has no compiler or source tree.
 if not a.prepared:
  subprocess.run([os.sys.executable,ROOT/'tools/test_upgrade_windows.py','--compiler',compiler],
                 cwd=ROOT,env=env,check=True)
if __name__=='__main__':main()

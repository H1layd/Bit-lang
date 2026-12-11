"""Check system primitives and the official ui plugin together, without helper utilities."""
import argparse,os,pathlib,platform,subprocess,tempfile
ROOT=pathlib.Path(__file__).resolve().parent.parent
p=argparse.ArgumentParser(description=__doc__);p.add_argument('--compiler',default=ROOT/('bitc.exe' if os.name=='nt' else 'bitc'));a=p.parse_args()
compiler=str(pathlib.Path(a.compiler).resolve())
ui=subprocess.run([os.sys.executable,str(ROOT/'tools/ui_compiler.py'),'--compiler',compiler],capture_output=True,encoding='utf-8',check=True).stdout.strip()
program='''fn check(bool ok) { if not ok { do(term >> fail("system primitives with ui")); } }
host {
    bytes data=random >> bytes(32);
    string hx=data >> hex, b64=data >> b64;
    bytes from_hex=hx >> unhex, from_b64=b64 >> unb64;
    do(check((from_hex >> hex)==hx and (from_b64 >> hex)==hx));
    bytes key="603deb1015ca71be2b73aef0857d77811f352c073b6108d72d9810a30914dff4" >> unhex;
    bytes iv="f0f1f2f3f4f5f6f7f8f9fafbfcfdfeff" >> unhex;
    bytes plain="6bc1bee22e409f96e93d7e117393172a" >> unhex;
    bytes cipher=plain >> aes256_ctr(key,iv), decoded=cipher >> aes256_ctr(key,iv);
    do(check((cipher >> hex)=="601ec313775789a5b7a7f504bbf3d228"));
    do(check((decoded >> hex)==(plain >> hex)));
    bytes source="$CODE" >> unhex, code=mem >> jit(16);
    for i in 0:(source >> sz)-1 { if i>=0 and i<code >> sz { do(code >> set(i,source >> get(i,0))); } }
    do(code >> seal);do(check((code >> call)==42));
    do(check((os >> call("$PID"))==(term >> pid)));
    do(data >> free);do(key >> free);do(iv >> free);do(from_hex >> free);do(from_b64 >> free);
    do(cipher >> free);do(plain >> free);do(decoded >> free);do(source >> free);do(code >> free);
    print("native system primitives");
}
'''
host={'Darwin':'macos','Linux':'linux','Windows':'windows'}[platform.system()]
with tempfile.TemporaryDirectory(prefix='bit sysops and ui ') as tmp:
 work=pathlib.Path(tmp);empty=work/'no helpers';empty.mkdir()
 env=dict(os.environ,PATH=str(empty),BIT_LINKER='own',BIT_NO_UPDATE_CHECK='1')
 for osname,arch in [('macos','arm64'),('macos','x86_64'),('linux','x86_64'),('windows','x86_64')]:
  code='40058052c0035fd6' if arch=='arm64' else 'b82a000000c3'
  lib={'macos':'libSystem.B.dylib!getpid','linux':'libc.so.6!getpid','windows':'kernel32.dll!GetCurrentProcessId'}[osname]
  text=program.replace('$CODE',code).replace('$PID',lib)
  if osname!='linux':text+='\nfn window_probe() { window w=ui_window("sysops and ui",64,64); do(w >> close); }\n'
  source=work/'integration.bit';source.write_text(text,encoding='utf-8')
  target=work/('integration-'+osname+'-'+arch+('.exe' if osname=='windows' else ''))
  cmd=[ui,'build',str(source),'--os',osname,'--arch',arch,'-o',str(target)]
  subprocess.run(cmd,env=env,check=True,capture_output=True,timeout=120)
  first=target.read_bytes();subprocess.run(cmd,env=env,check=True,capture_output=True,timeout=120)
  assert target.read_bytes()==first,'nondeterministic integration image'
  print('ui plus all five system primitives:',osname,arch,'deterministic, no helper utilities',flush=True)
  if osname==host and (osname!='macos' or platform.machine()=='arm64' or arch=='x86_64'):
   r=subprocess.run([str(target)],env=env,capture_output=True,timeout=60)
   assert r.returncode==0 and r.stdout.replace(b'\r\n',b'\n')==b'native system primitives\n',(r.returncode,r.stdout,r.stderr)
   print('native integration execution passed:',osname,arch,flush=True)

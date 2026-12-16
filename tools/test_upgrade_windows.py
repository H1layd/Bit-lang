#!/usr/bin/env python3
"""Exercise the native Windows upgrade protocol and replacement of a running EXE."""
import argparse, os, shutil, subprocess, tempfile
from pathlib import Path
ROOT=Path(__file__).resolve().parent.parent

def main():
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--compiler',type=Path,default=ROOT/'bitc.exe');a=p.parse_args()
    if os.name!='nt':print('Windows upgrade: run this check on Windows');return
    compiler=a.compiler.resolve()
    with tempfile.TemporaryDirectory(prefix='bit native upgrade ') as tmp:
        work=Path(tmp);home=work/'home';bin=home/'bin';bin.mkdir(parents=True);installed=bin/'bitc.exe';shutil.copy2(compiler,installed);original=installed.read_bytes()
        mirror=work/'mirror';sha='b'*40;tree=mirror/sha;(tree/'bootstrap').mkdir(parents=True);(mirror/'latest').write_text(sha+'\n')
        seed=tree/'bootstrap/bitc_x86_64-windows.exe'
        code='host { mas args=term >> args; if args >> get(0,"")=="build" { file original=r"'+str(seed)+'"; file output=args >> get(3,""); do(original >> copy(output >> path)); } else { print("bitc 0.1.0 '+sha+'"); } }\n'
        source=tree/'bitc.bit';source.write_text(code,encoding='utf-8');(tree/'version.bit').write_text('fn build() { return "'+sha+'"; }\n')
        (tree/'bootstrap/sources.txt').write_text('bit-sources-v1\nbitc.bit\nversion.bit\n')
        env=dict(os.environ,BIT_HOME=str(home),BIT_UPGRADE_SOURCE=str(mirror),BIT_NO_UPDATE_CHECK='1',BIT_LINKER='own',PATH='')
        env.pop('BIT_SOURCE',None)
        r=subprocess.run([str(compiler),'build',str(source),'-o',str(seed)],env=env,capture_output=True,text=True,timeout=60);assert r.returncode==0,(r.stdout,r.stderr)
        r=subprocess.run([str(installed),'upgrade'],env=env,capture_output=True,text=True,timeout=120)
        assert r.returncode==0,(r.stdout,r.stderr)
        assert installed.read_bytes()==seed.read_bytes(),'new native image was not installed'
        assert (bin/'bitc.old.exe').read_bytes()==original,'backup differs'
        assert not (bin/'bitc.new.exe').exists() and not (bin/'bitc.old.new.exe').exists(),'staging files leaked'
        retired=bin/'bitc.replaced.exe';assert retired.exists();retired.unlink()
        assert not list((home/'lang').glob('build-*')),'source staging leaked'
        snapshot=home/'compiler-sources'/sha
        files={p.relative_to(snapshot).as_posix() for p in snapshot.rglob('*') if p.is_file()}
        assert files=={'bitc.bit','version.bit'},('missing or extraneous snapshot files',files)
        assert (snapshot/'bitc.bit').read_bytes()==source.read_bytes(),'wrong compiler source'
        assert sha in (snapshot/'version.bit').read_text(),'wrong source version'
        before={p:(snapshot/p).read_bytes() for p in files}
        # A corrupt source tree must preserve the real installed compiler.
        installed.unlink();shutil.copy2(compiler,installed);(tree/'bootstrap/sources.txt').write_text('404: Not Found\n')
        r=subprocess.run([str(installed),'upgrade'],env=env,capture_output=True,text=True,timeout=60)
        assert r.returncode!=0 and installed.read_bytes()==original,(r.stdout,r.stderr)
        assert all((snapshot/p).read_bytes()==data for p,data in before.items()),'failed upgrade changed sources'
    print('Windows native upgrade: no PATH tools, running-image replacement, source snapshot, backup and corrupt-source refusal passed')
if __name__=='__main__':main()

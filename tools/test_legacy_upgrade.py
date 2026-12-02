#!/usr/bin/env python3
"""Run an unchanged archived bitc upgrader against the current release, offline.

The legacy executable is supplied explicitly so the test does not download or
silently substitute a simulated old updater. All installation files are temporary.
"""
import argparse, os, shutil, subprocess, tempfile
from pathlib import Path
import test_upgrade as fixtures
ROOT=Path(__file__).resolve().parent.parent

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--legacy-compiler',type=Path,required=True)
    a=p.parse_args()
    if os.name=='nt':raise SystemExit('The legacy archive upgrader supported macOS/Linux only')
    with tempfile.TemporaryDirectory(prefix='bit legacy upgrade ') as name:
        work=Path(name);home=work/'home';base=home/'.bit';installed=base/'bin/bitc';installed.parent.mkdir(parents=True)
        shutil.copy2(a.legacy_compiler.resolve(),installed);original=installed.read_bytes()
        mirror=work/'mirror';mirror.mkdir();sha='d'*40;fixtures.make_commit(str(mirror),sha)
        env=dict(os.environ,HOME=str(home),BIT_HOME=str(base),BIT_UPGRADE_SOURCE=str(mirror),BIT_NO_UPDATE_CHECK='1',TMPDIR=str(work))
        r=subprocess.run([str(installed),'upgrade'],env=env,capture_output=True,text=True,timeout=600)
        assert r.returncode==0,(r.stdout,r.stderr)
        assert (base/'bin/bitc.old').read_bytes()==original,'legacy backup changed'
        r=subprocess.run([str(installed),'--version'],env=env,capture_output=True,text=True,timeout=15)
        assert r.returncode==0 and r.stdout.startswith('bitc 0.') and sha not in r.stdout and not r.stderr,r
        r=subprocess.run([str(installed),'--version','--verbose'],env=env,capture_output=True,text=True,timeout=15)
        assert sha in r.stdout,r
        assert not list((base/'lang').glob('build-*')),'legacy staging leaked'
    print('unchanged legacy upgrader: archive -> matching self-build -> version handshake -> installation passed')
if __name__=='__main__':main()

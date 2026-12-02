#!/usr/bin/env python3
"""Semantic version output and nonblocking, cached update notices without networking."""
import argparse, os, subprocess, tempfile, time, re
from pathlib import Path
ROOT=Path(__file__).resolve().parent.parent

def main():
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--compiler',type=Path,default=ROOT/'bitc');a=p.parse_args();compiler=str(a.compiler.resolve())
    current=re.search(r'return \"([0-9.]+)\"', (ROOT/'release.bit').read_text())[1]
    future='99.0.0'
    with tempfile.TemporaryDirectory(prefix='bit release checks ') as tmp:
        work=Path(tmp);home=work/'home';cache=home/'lang/latest-release';cache.parent.mkdir(parents=True)
        source=work/'release.bit';source.write_text('fn number() { return "'+future+'"; }\n')
        env=dict(os.environ,BIT_HOME=str(home),BIT_RELEASE_SOURCE=str(source),BIT_UPDATE_CHECK='1');env.pop('CI',None);env.pop('BIT_NO_UPDATE_CHECK',None)
        def run(*cmd,disabled=False):
            e=dict(env)
            if disabled:e['BIT_NO_UPDATE_CHECK']='1'
            return subprocess.run([compiler,*cmd],env=e,capture_output=True,text=True,timeout=15)
        r=run('--version',disabled=True);assert r.returncode==0 and r.stdout=='bitc '+current+'\n' and r.stderr=='',r
        r=run('--version','--verbose',disabled=True);assert 'Build: ' in r.stdout and 'Target: ' in r.stdout,r
        # Foreground never prints network errors or the worker's output.
        r=run('--version');assert r.returncode==0 and r.stdout=='bitc '+current+'\n' and not r.stderr,r
        deadline=time.monotonic()+15
        while not cache.exists() and time.monotonic()<deadline:time.sleep(.05)
        assert cache.exists(),'background check did not produce its cache'
        assert cache.read_text().startswith(future+'\n'),cache.read_text()
        stamp=cache.read_bytes()
        for _ in range(2):
            r=run('--version');assert r.stdout=='bitc '+current+'\n' and 'bitc '+current+' -> '+future in r.stderr and 'bitc upgrade' in r.stderr,r
        assert cache.read_bytes()==stamp,'fresh cache unexpectedly checked again'
        r=run('--version',disabled=True);assert not r.stderr,r
        cache.write_text(current+'\n'+str(int(time.time()))+'\n');assert not run('--version').stderr
        # Failure is cached too; unavailable metadata must not trigger a request every launch.
        source.unlink();cache.write_text(current+'\n0\n');r=run('--version');assert r.returncode==0 and not r.stderr,r
        deadline=time.monotonic()+15
        while cache.read_text().endswith('\n0\n') and time.monotonic()<deadline:time.sleep(.05)
        assert not cache.read_text().endswith('\n0\n'),cache.read_text()
    print('release CLI: clean version, background check, stderr notices, six-hour cache and offline failures passed')
if __name__=='__main__':main()

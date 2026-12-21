#!/usr/bin/env python3
"""Package receipts, repeat installs, newer versions and invalid source metadata."""
import argparse, hashlib, os, shutil, subprocess, tempfile
from pathlib import Path
ROOT=Path(__file__).resolve().parent.parent

def main():
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--compiler',type=Path,default=ROOT/'bitc');a=p.parse_args()
    compiler=str(a.compiler.resolve())
    with tempfile.TemporaryDirectory(prefix='bit package receipts ') as tmp:
        work=Path(tmp);project=work/'project';project.mkdir();index=work/'index';index.mkdir();source=work/'source';source.mkdir()
        home=work/'home';sha='1'*40
        package=source/'greet';package.mkdir()
        manifest='name greet\nversion 1.0.0\nentry lib.bit\nfiles lib.bit README.md\nlicense Apache-2.0\nreleased 2026-12-02\n'
        (package/'bit.pkg').write_text(manifest);(package/'lib.bit').write_text('fn hello() { return "hi"; }\n');(package/'README.md').write_text('A sample package.\n')
        import json
        line='1.0.0 '+json.dumps(str(source))+' '+sha+' greet\n';(index/'greet').write_text(line)
        env=dict(os.environ,BIT_HOME=str(home),BIT_NIBBLE_INDEX=str(index),BIT_PLAIN='1',BIT_NO_UPDATE_CHECK='1')
        def run(*cmd,ok=True):
            r=subprocess.run([compiler,*cmd],cwd=project,env=env,capture_output=True,text=True,timeout=60)
            if (r.returncode==0)!=ok:raise AssertionError((cmd,r.returncode,r.stdout,r.stderr))
            return r.stdout+r.stderr
        def contains(out,*values):
            for v in values:assert v in out,(v,out)
        out=run('add','greet');contains(out,'Installed greet@1.0.0','Released  2026-12-02','Apache-2.0','in 3 files','Source    ')
        assert '[######' not in out and '\x1b' not in out,out
        contains(out, str(sum(f.stat().st_size for f in package.iterdir()))+' B')
        lock=(project/'bit.lock').read_bytes();out=run('add','greet');contains(out,'Already installed greet@1.0.0');assert 'Downloaded' not in out,out
        # A newer index row must not silently change a repeated add.
        newer=source/'newer';shutil.copytree(package,newer);(newer/'bit.pkg').write_text(manifest.replace('1.0.0','1.1.0'))
        (index/'greet').write_text(line+'1.1.0 '+json.dumps(str(source))+' '+'2'*40+' newer\n')
        out=run('add','greet');contains(out,'Already installed greet@1.0.0','1.0.0 -> 1.1.0','bitc update greet');assert (project/'bit.lock').read_bytes()==lock
        out=run('update','greet');contains(out,'Updated greet@1.1.0')
        expected=['greet','1.1.0',str(source),'2'*40,'newer']
        # Find the exact installed entry by the compiler's recorded provenance,
        # not a glob's arbitrary first result or an old SHA-only path.
        def field(value):
            if not value or any(c in value for c in (' ', '\t', '\n', '\r', '"', '\\')):
                return json.dumps(value, ensure_ascii=False)
            return value
        expected_lock = ' '.join(map(field, expected))
        assert (project/'bit.lock').read_text(encoding='utf-8') == expected_lock+'\n'
        exact = expected_lock+' '+field(str(source))+'\n'
        candidates = [m.parent for m in (home/'nibble/greet').glob('1.1.0-*/.ok')
                      if m.read_text(encoding='utf-8') == exact]
        assert len(candidates) == 1, candidates
        cached, = candidates
        assert (cached/'README.md').read_bytes() == (newer/'README.md').read_bytes()
        (cached/'README.md').unlink()
        contains(run('add','greet'),'Restored greet@1.1.0')
        assert (cached/'README.md').read_bytes() == (newer/'README.md').read_bytes()
        assert (cached/'.ok').read_text(encoding='utf-8') == exact

        # Exact source links also work for already-cached GitHub packages, offline.
        # Seed a legitimate cache entry for this independent lock identity.
        remote='https://github.com/example/packages.git'
        remote_lock='greet 1.1.0 '+remote+' '+'2'*40+' packages/greet'
        remote_identity=(remote_lock+' '+remote+'\n').encode()
        remote_cache=cached.parent/('1.1.0-'+hashlib.sha256(remote_identity).hexdigest())
        shutil.copytree(cached, remote_cache)
        (remote_cache/'.ok').write_bytes(remote_identity)
        (project/'bit.lock').write_text(remote_lock+'\n', encoding='utf-8')
        contains(run('add','greet'),'Already installed greet@1.1.0',
                 'https://github.com/example/packages/tree/'+'2'*40+'/packages/greet')
        broken=source/'broken';broken.mkdir();(broken/'bit.pkg').write_text('404: Not Found\n')
        (index/'broken').write_text('0.1.0 '+json.dumps(str(source))+' '+'3'*40+' broken\n')
        out=run('add','broken',ok=False);contains(out,'bit.pkg','404: Not Found');assert 'names it «»' not in out,out
    print('package CLI: receipts, release metadata, pinned source, cache repair and updates passed')
if __name__=='__main__':main()

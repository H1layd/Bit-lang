#!/usr/bin/env python3
"""Compiler execution must reject a non-image instead of trying an implicit shell."""
import argparse, os, subprocess, tempfile
from pathlib import Path
ROOT=Path(__file__).resolve().parent.parent

def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('--compiler',type=Path,default=ROOT/'bitc');a=p.parse_args()
 if os.name=='nt':print('direct capture: POSIX exec fallback check skipped on Windows');return
 with tempfile.TemporaryDirectory(prefix='bit capture ') as tmp:
  work=Path(tmp);source=work/'probe.bit';out=work/'probe';invalid=work/'invalid image';marker=work/'shell-ran'
  source.write_text('host { mas args=term >> args; mas command=(args >> get(0,""), args >> get(1,"")); string out=_bitc_capture_direct(command); print(term >> status); }\n')
  invalid.write_text('printf called > "$1"\n');invalid.chmod(0o755)
  r=subprocess.run([str(a.compiler.resolve()),'build',str(source),'-o',str(out)],capture_output=True,timeout=60);assert r.returncode==0,(r.stdout,r.stderr)
  r=subprocess.run([str(out),str(invalid),str(marker)],capture_output=True,timeout=15)
  assert (r.returncode,r.stdout)==(0,b'127\n') and not marker.exists(),(r,marker.exists())
 print('compiler direct capture: invalid executable never falls back to a shell')
if __name__=='__main__':main()

#!/usr/bin/env python3
"""Round-trip raw Bit source and explicit shell syntax in paths with spaces."""
import argparse
import os
from pathlib import Path
import platform
import subprocess
import tempfile
ROOT=Path(__file__).resolve().parent.parent
SOURCE='''host {
 file target = term >> args >> get(0, "");
 do(target >> write(r'host { print("raw-generated"); }'));
}
'''

def run(cmd, **kwargs):
 return subprocess.run([str(x) for x in cmd],check=True,capture_output=True,encoding='utf-8',timeout=60,**kwargs).stdout

def main():
 parser=argparse.ArgumentParser(description=__doc__)
 parser.add_argument('--compiler',type=Path,default=ROOT/'bitc')
 args=parser.parse_args();compiler=args.compiler.resolve()
 with tempfile.TemporaryDirectory(prefix='bit raw shell ') as folder:
  work=Path(folder);source=work/'writer.bit';source.write_text(SOURCE,encoding='utf-8')
  arches=['arm64','x86_64'] if platform.system()=='Darwin' and platform.machine()=='arm64' else [None]
  for arch in arches:
   flags=['--arch',arch] if arch else []
   extension='.exe' if os.name=='nt' else ''
   writer=work/('writer'+extension);generated=work/'generated program.bit';binary=work/('generated'+extension)
   run([compiler,'build',source,*flags,'-o',writer]);run([writer,generated])
   assert generated.read_text()=='host { print("raw-generated"); }'
   run([compiler,'build',generated,*flags,'-o',binary]);assert run([binary]).strip()=='raw-generated'
   fixture=work/'shell.bit'
   # Redirection and chaining must be interpreted only on an explicit shell path.
   command='echo redirected > "shell output.txt" && echo chained'
   fixture.write_text('host { print(r\''+command+'\' >> shell >> trim); file f = "shell output.txt"; print(f >> read >> trim); }',encoding='utf-8')
   run([compiler,'build',fixture,*flags,'-o',binary]);assert run([binary],cwd=work).splitlines()==['chained','redirected']
   print(str(arch or platform.system())+': raw generated source, spaced paths and shell redirection/chaining passed',flush=True)

if __name__=='__main__':main()

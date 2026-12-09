#!/usr/bin/env python3
"""Build reproducible native release archives from a clean source revision."""
import argparse,gzip,hashlib,io,json,os,re,shutil,subprocess,tarfile,tempfile,zipfile
from pathlib import Path
ROOT=Path(__file__).resolve().parent.parent
TARGETS=[('macos','arm64'),('macos','x86_64'),('linux','x86_64'),('windows','x86_64')]
def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('--compiler',type=Path,default=ROOT/'bitc');p.add_argument('--output',type=Path,default=ROOT/'build/release');a=p.parse_args()
 subprocess.run(['git','diff','--exit-code','HEAD','--'],cwd=ROOT,check=True,stdout=subprocess.PIPE)
 sha=subprocess.check_output(['git','rev-parse','HEAD'],cwd=ROOT,text=True).strip()
 version=re.search(r'return "([0-9.]+)"', (ROOT/'release.bit').read_text())[1]
 dest=a.output.resolve();dest.mkdir(parents=True,exist_ok=True);records=[]
 env=dict(os.environ,BIT_LINKER='own',BIT_NO_UPDATE_CHECK='1')
 with tempfile.TemporaryDirectory(prefix='bit release ') as tmp:
  tree=Path(tmp)
  for name in ['bitc.bit','release.bit','plugins.bit','official','backend']:
   source=ROOT/name;target=tree/name
   if source.is_dir():shutil.copytree(source,target)
   else:shutil.copy2(source,target)
  (tree/'version.bit').write_text('fn build() { return "'+sha+'"; }\n')
  for osname,arch in TARGETS:
   binary=tree/('bitc.exe' if osname=='windows' else 'bitc')
   binary.unlink(missing_ok=True)
   subprocess.run([a.compiler.resolve(),'build','bitc.bit','--os',osname,'--arch',arch,'-o',binary],cwd=tree,env=env,check=True)
   name=f'bitc-{version}-{osname}-{arch}'+('.zip' if osname=='windows' else '.tar.gz');archive=dest/name
   contents={binary.name:binary.read_bytes(),'LICENSE':(ROOT/'LICENSE').read_bytes(),'README.txt':f'Bit {version}\nSource: {sha}\nTarget: {osname}/{arch}\nSystem libraries remain required. See https://github.com/H1layd/Bit-lang\n'.encode()}
   if osname=='windows':
    with zipfile.ZipFile(archive,'w',zipfile.ZIP_DEFLATED) as z:
     for path,data in contents.items():
      info=zipfile.ZipInfo(path,(1980,1,1,0,0,0));info.compress_type=zipfile.ZIP_DEFLATED;info.external_attr=(0o755 if path==binary.name else 0o644)<<16;z.writestr(info,data)
   else:
    with archive.open('wb') as stream,gzip.GzipFile(filename='',mode='wb',fileobj=stream,mtime=0) as compressed,tarfile.open(fileobj=compressed,mode='w') as t:
     for path,data in contents.items():
      info=tarfile.TarInfo(path);info.size=len(data);info.mode=0o755 if path==binary.name else 0o644;t.addfile(info,io.BytesIO(data))
   records.append({'file':name,'sha256':hashlib.sha256(archive.read_bytes()).hexdigest(),'bytes':archive.stat().st_size})
 (dest/'SHA256SUMS').write_text(''.join(f'{r["sha256"]}  {r["file"]}\n' for r in records))
 (dest/'manifest.json').write_text(json.dumps({'version':version,'source_commit':sha,'artifacts':records},indent=2)+'\n')
 print(dest)
if __name__=='__main__':main()

#!/usr/bin/env python3
"""Regenerate bootstrap seeds through bitc itself; no assembly is edited by hand."""
import argparse, os, subprocess
from pathlib import Path
ROOT=Path(__file__).resolve().parent.parent
p=argparse.ArgumentParser(description=__doc__);p.add_argument('--compiler',type=Path,default=ROOT/'bitc');a=p.parse_args()
compiler=str(a.compiler.resolve());env=dict(os.environ,BIT_LINKER='own',BIT_NO_UPDATE_CHECK='1')
for osname,arch,name in [('macos','arm64','bitc_arm64'),('macos','x86_64','bitc_x86_64'),('linux','x86_64','bitc_x86_64-linux'),('windows','x86_64','bitc_x86_64-windows')]:
    if osname!='windows':
        target=ROOT/'bootstrap'/(name+'.s');stage=target.with_suffix('.s.new')
        with stage.open('wb') as out:subprocess.run([compiler,'asm','bitc.bit','--os',osname,'--arch',arch],cwd=ROOT,env=env,stdout=out,check=True)
        stage.replace(target)
    ext={'macos':'.macho','linux':'.elf','windows':'.exe'}[osname]
    subprocess.run([compiler,'build','bitc.bit','--os',osname,'--arch',arch,'-o',str(ROOT/'bootstrap'/(name+ext))],cwd=ROOT,env=env,check=True)
    print('refreshed',name,flush=True)

#!/usr/bin/env python3
"""Exercise native Cocoa events and raster capture with Bit's own Mach-O writer."""
from pathlib import Path
import argparse,subprocess,os,importlib.util,platform
ROOT=Path(__file__).resolve().parent.parent
p=argparse.ArgumentParser(description=__doc__);p.add_argument('--compiler',type=Path,default=ROOT/'bitc');a=p.parse_args();compiler=a.compiler.resolve()
if platform.system()!='Darwin':p.error('requires a logged-in macOS graphical session')
work=ROOT/'build/window-macos';work.mkdir(parents=True,exist_ok=True)
spec=importlib.util.spec_from_file_location('bridge',ROOT/'tools/make_macos_window.py');bridge=importlib.util.module_from_spec(spec);spec.loader.exec_module(bridge)
subprocess.run([compiler,'build',ROOT/'tools/own_macho_probe.bit','-o',work/'link'],check=True,cwd=ROOT)
for arch in ['arm64','x86_64']:
 source=work/(arch+'.s');source.write_text(bridge.compile_bridge(ROOT/'tests/macos/window_probe.c',arch))
 binary=work/('probe-'+arch)
 binary.unlink(missing_ok=True)
 subprocess.run([work/'link',source,binary,arch],check=True,cwd=ROOT);binary.chmod(0o755)
 subprocess.run([binary,work/('window-'+arch+'.png')],check=True,cwd=ROOT,timeout=180)

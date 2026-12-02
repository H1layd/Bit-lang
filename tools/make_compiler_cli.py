#!/usr/bin/env python3
"""Regenerate the small native compiler CLI bridge; development tool only."""
from pathlib import Path
import re, subprocess, tempfile
ROOT=Path(__file__).resolve().parent.parent
BEGIN='// BEGIN GENERATED COMPILER CLI'
END='// END GENERATED COMPILER CLI'
for name,target in [('arm64.s','arm64-apple-macos11'),('x86_64.s','x86_64-apple-macos11'),('x86_64-linux.s','x86_64-linux-gnu'),('x86_64-windows.s','x86_64-w64-windows-gnu')]:
    with tempfile.TemporaryDirectory() as work:
        out=Path(work)/'bridge.s'
        command=['clang','-target',target,'-O1','-S','-fno-stack-protector','-fno-asynchronous-unwind-tables','-fno-unwind-tables','-fno-ident','-fno-addrsig','-fno-vectorize','-fno-slp-vectorize']
        if target.startswith('x86'):command+=['-masm=intel','-mno-red-zone']
        subprocess.run(command+[str(ROOT/'rt/compiler_cli/native.c'),'-o',str(out)],check=True)
        asm=out.read_text()
    asm=re.sub(r'^\s*\.(?:file|ident|build_version|macosx_version_min|subsections_via_symbols|cfi_\w+|addrsig\w*|seh_\w+|intel_syntax)\b[^\n]*\n','',asm,flags=re.M)
    asm=re.sub(r'^\s*\.section\s+"?\.note\.GNU-stack"?[^\n]*\n','',asm,flags=re.M)
    labels=re.findall(r'^([.]?L[\w.$]+|l_[\w.$]+):',asm,re.M)
    names={label:('Lbit_cli_'+str(i)) for i,label in enumerate(labels)}
    if names:
        pattern=r'(?<![\w.$])('+'|'.join(re.escape(n) for n in sorted(names,key=len,reverse=True))+r')(?![\w.$])'
        asm=re.sub(pattern,lambda m:names[m[0]],asm)
    if target.endswith('gnu'):asm=asm.replace('bit_cli_', '_bit_cli_')
    # Windows exports use the same leading underscore runtime naming as other targets.
    if 'windows' in target:asm=asm.replace('bit_cli_', '_bit_cli_') if '_bit_cli_' not in asm else asm
    (ROOT/'rt/compiler_cli'/name).write_text(asm+'\n.text\n')
    text=(ROOT/'rt'/name).read_text()
    pattern=r'(?m)^\s*(?://|#) BEGIN GENERATED COMPILER CLI\n[\s\S]*?^\s*(?://|#) END GENERATED COMPILER CLI\n*'
    text=re.sub(pattern,'',text).rstrip()
    comment='#' if name=='x86_64-linux.s' else '//'
    block=comment+BEGIN[2:]+'\n'+asm+'\n.text\n'+comment+END[2:]
    (ROOT/'rt'/name).write_text(text+'\n\n'+block+'\n')

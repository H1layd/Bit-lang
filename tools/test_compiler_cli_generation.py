#!/usr/bin/env python3
"""Regenerating CLI bridges twice must not duplicate platform functions/markers.

Developer-only check: uses Clang to regenerate saved assembly, never for a bit build.
"""
from pathlib import Path
import shutil, subprocess, sys, tempfile
ROOT=Path(__file__).resolve().parent.parent
with tempfile.TemporaryDirectory(prefix='bit CLI generation ') as name:
    work=Path(name);(work/'tools').mkdir();(work/'rt/compiler_cli').mkdir(parents=True)
    script=work/'tools/make_compiler_cli.py';shutil.copy2(ROOT/'tools/make_compiler_cli.py',script)
    shutil.copy2(ROOT/'rt/compiler_cli/native.c',work/'rt/compiler_cli/native.c')
    targets=['arm64.s','x86_64.s','x86_64-linux.s','x86_64-windows.s']
    for target in targets:shutil.copy2(ROOT/'rt'/target,work/'rt'/target)
    subprocess.run([sys.executable,str(script)],check=True)
    before={p:p.read_bytes() for p in (work/'rt').rglob('*.s')}
    subprocess.run([sys.executable,str(script)],check=True)
    for path,content in before.items():assert path.read_bytes()==content,('non-idempotent bridge generator',path.name)
    for target in targets:
        text=(work/'rt'/target).read_text()
        assert text.count('_bit_cli_tty:')==1,(target,'duplicate function')
        assert text.count('BEGIN GENERATED COMPILER CLI')==1,(target,'duplicate bridge')
    assert '\n// BEGIN GENERATED' not in (work/'rt/x86_64-linux.s').read_text()
print('compiler CLI generation: two regenerations identical on all four targets')

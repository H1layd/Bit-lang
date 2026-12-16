#!/usr/bin/env python3
"""Check local documentation links and compile/run marked, complete Bit examples."""
import argparse
import json
import os
from pathlib import Path
import platform
import re
import subprocess
import sys
import tempfile
from urllib.parse import unquote

ROOT=Path(__file__).resolve().parent.parent
EXAMPLE=re.compile(r'<!-- bit-example: ([a-z0-9-]+) -->\s*```bit\n(.*?)\n```',re.S)
LINK=re.compile(r'(?<!!)\[[^\]\n]+\]\(([^\s)]+)(?:\s+"[^"]*")?\)')

def headings(text):
    found=set();counts={};inside=False
    for line in text.splitlines():
        if line.startswith('```'):inside=not inside;continue
        if inside or not re.match(r'^#{1,6} ',line):continue
        title=line.split(' ',1)[1]
        anchor=re.sub(r'[^\w\- ]','',title.replace('`','').lower()).replace(' ','-')
        count=counts.get(anchor,0);counts[anchor]=count+1
        found.add(anchor+('-'+str(count) if count else ''))
    return found

def links(files):
    errors=[];checked=0
    for path in files:
        text=path.read_text(encoding='utf-8')
        # Markdown inside fenced source blocks is source, not a document link.
        text=re.sub(r'```[^\n]*\n.*?\n```','',text,flags=re.S)
        for match in LINK.finditer(text):
            value=unquote(match.group(1).strip('<>'))
            if re.match(r'^[a-zA-Z][a-zA-Z0-9+.-]*:',value):continue
            target,sep,anchor=value.partition('#')
            full=(path.parent/target).resolve() if target else path
            checked+=1
            if not full.exists():errors.append(str(path.relative_to(ROOT))+': missing '+value)
            elif sep and full.suffix=='.md' and anchor not in headings(full.read_text(encoding='utf-8')):
                errors.append(str(path.relative_to(ROOT))+': missing anchor '+value)
    if errors:raise AssertionError('\n'.join(errors))
    print(f'{len(files)} Markdown pages: {checked} local links/anchors passed',flush=True)

def run(cmd,**kwargs):
    result=subprocess.run([str(x) for x in cmd],capture_output=True,encoding='utf-8',timeout=60,**kwargs)
    if result.returncode:raise AssertionError(str(cmd)+'\n'+result.stdout+result.stderr)
    return result.stdout.replace('\r','')

def package_environment(work,nibble):
    index=work/'offline index';index.mkdir();names=[]
    sha=run(['git','rev-parse','HEAD'],cwd=nibble).strip()
    for name in ['test','strx','web','ui']:
        manifest=(nibble/'packages'/name/'bit.pkg').read_text(encoding='utf-8')
        version=next(line.split()[1] for line in manifest.splitlines() if line.startswith('version '))
        (index/name).write_text(version+' '+json.dumps(str(nibble))+' '+sha+' packages/'+name+'\n',encoding='utf-8');names.append(name)
    (index/'names').write_text('\n'.join(names)+'\n')
    return dict(os.environ,BIT_HOME=str(work/'package cache'),BIT_NIBBLE_INDEX=str(index),BIT_PLAIN='1')

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--compiler',type=Path,default=ROOT/('bitc.exe' if os.name=='nt' else 'bitc'))
    parser.add_argument('--nibble',type=Path,help='local nibble source repository for offline package examples')
    parser.add_argument('--links-only',action='store_true')
    args=parser.parse_args();compiler=args.compiler.resolve()
    files=[ROOT/'README.md',ROOT/'README.ru.md',*sorted((ROOT/'docs').glob('*.md'))]
    links(files)
    if args.links_only:return
    definitions=json.loads((ROOT/'docs/examples.json').read_text(encoding='utf-8'))
    examples={}
    for path in files:
        for match in EXAMPLE.finditer(path.read_text(encoding='utf-8')):
            name,source=match.groups();assert name in definitions,(path,name)
            if name in examples:assert examples[name]==source,(name,'translations have different code')
            examples[name]=source
    assert set(examples)==set(definitions),('missing example',set(definitions)-set(examples))
    native_arches=['arm64','x86_64'] if platform.system()=='Darwin' and platform.machine()=='arm64' else [None]
    with tempfile.TemporaryDirectory(prefix='bit documentation ') as folder:
        work=Path(folder);env=package_environment(work,args.nibble.resolve()) if args.nibble else None
        skipped=[]
        for name,source in examples.items():
            metadata=definitions[name];project=work/name;project.mkdir()
            source_file=project/'main.bit';source_file.write_text(source+'\n',encoding='utf-8')
            if metadata.get('package'):
                if env is None:skipped.append(name);continue
                run([compiler,'add',metadata['package']],cwd=project,env=env)
            if metadata.get('mode')=='compile':
                flags=['--os',metadata['os']] if metadata.get('os') else []
                selected=compiler
                if metadata.get('plugin')=='ui':
                    selected=Path(subprocess.check_output(
                        [sys.executable,ROOT/'tools/ui_compiler.py','--compiler',compiler],
                        text=True,timeout=960).strip())
                run([selected,'asm',source_file,*flags],cwd=project,env=env)
                print(name+': compile passed (not executed)',flush=True)
            else:
                for arch in native_arches:
                    flags=['--arch',arch] if arch else []
                    binary=project/('program.exe' if os.name=='nt' else 'program')
                    run([compiler,'build',source_file,*flags,'-o',binary],cwd=project,env=env)
                    output=run([binary],cwd=project,env=env)
                    assert output==metadata['stdout'],(name,arch,'expected',repr(metadata['stdout']),'got',repr(output))
                    print(name+': output passed '+str(arch or platform.system()),flush=True)
        print(str(len(examples)-len(skipped))+' distinct examples checked; package skips: '+str(skipped),flush=True)

if __name__=='__main__':main()

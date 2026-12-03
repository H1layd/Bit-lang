#!/usr/bin/env python3
"""Measure checked workloads and self-builds (POSIX); write raw samples under build/."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import statistics
import subprocess
import time

ROOT = Path(__file__).resolve().parent.parent
CASES = {
    'integer': ('''host {
    num n=term >> args >> get(0,"120000000") >> num;
    if n<1 { do(term >> fail("positive count required")); }
    num total=0;
    for i in 0:n-1 {
        if i%7<3 { do(total >> ch(total+i)); }
        else { do(total >> ch(total-i)); }
    }
    print(total);
}
''', ['120000000']),
    'array': ('''host {
    num rounds=term >> args >> get(0,"1500") >> num;
    mas values=(num);
    for i in 0:99999 { do(values >> add(i%97)); }
    num total=0;
    for pass in 1:rounds {
        for value in values {
            if value>=48 { do(total >> ch(total+value)); }
            else { do(total >> ch(total-value)); }
        }
    }
    print(total);
}
''', ['1500']),
    'strings': ('''host {
    num n=term >> args >> get(0,"400000") >> num;
    if n<1 { do(term >> fail("positive count required")); }
    num total=0;
    for i in 0:n-1 {
        string line="{i},alpha,beta";
        mas fields=line >> split(",");
        num value=fields >> get(0,"0") >> num;
        do(total >> ch(total+value+(fields >> get(1,"") >> sz)));
    }
    print(total);
}
''', ['400000']),
    'recursion': ((ROOT / 'examples/bench.bit').read_text(), []),
}


def expected(name):
    if name == 'integer':
        n=120000000; groups,tail=divmod(n,7)
        positive=21*groups*(groups-1)//2+3*groups+sum(7*groups+r for r in range(min(tail,3)))
        return str(2*positive-n*(n-1)//2)
    if name == 'array':return str(1500*sum(i%97 if i%97>=48 else -(i%97) for i in range(100000)))
    if name == 'strings':
        n=400000; return str(n*(n-1)//2+5*n)
    return 'fib(36) = 14930352'


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--compiler',type=Path,default=ROOT/'bitc')
    p.add_argument('--label',required=True)
    p.add_argument('--compare-compiler',type=Path)
    p.add_argument('--require-identical-images',action='store_true')
    p.add_argument('--runs',type=int,default=5)
    p.add_argument('--self-runs',type=int,default=3)
    a=p.parse_args()
    if a.require_identical_images and a.compare_compiler is None:
        p.error('--require-identical-images requires --compare-compiler')
    if a.runs<1 or a.self_runs<0:p.error('runs must be positive and self-runs nonnegative')
    if not hasattr(os,'wait4'):p.error('peak-RSS measurement requires POSIX wait4')
    if not a.label or any(c not in 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_' for c in a.label):p.error('invalid label')
    compilers={'candidate':a.compiler.resolve()}
    if a.compare_compiler:compilers={'baseline':a.compare_compiler.resolve(),**compilers}
    folder=ROOT/'build/performance-20261203'/a.label
    if folder.exists():p.error('label already exists; keep previous samples')
    folder.mkdir(parents=True)
    env=dict(os.environ,BIT_NO_UPDATE_CHECK='1',BIT_LINKER='own')
    report={'compiler_sha256':{k:hashlib.sha256(v.read_bytes()).hexdigest() for k,v in compilers.items()},'platform':platform.platform(),
            'self_sources_sha256':{str(p.relative_to(ROOT)):hashlib.sha256(p.read_bytes()).hexdigest()
                                   for p in [ROOT/'bitc.bit',*sorted((ROOT/'backend').glob('*.bit'))]},'cases':{}}

    def run(command,label):
        log=folder/(label+'.log');start=time.perf_counter()
        with log.open('wb') as stream:
            child=subprocess.Popen([str(x) for x in command],cwd=ROOT,env=env,stdout=stream,stderr=stream)
            _,status,usage=os.wait4(child.pid,0);child.returncode=os.waitstatus_to_exitcode(status)
        elapsed=time.perf_counter()-start;out=log.read_text(errors='replace').strip()
        if child.returncode:raise RuntimeError(f'{command}: {child.returncode}\n{out[:4000]}')
        rss=int(usage.ru_maxrss)*(1 if platform.system()=='Darwin' else 1024)
        return {'seconds':elapsed,'peak_rss_bytes':rss},out

    def record(name,samples,**more):
        report['cases'][name]={'samples':samples,'median_seconds':statistics.median(s['seconds'] for s in samples),
                              'max_peak_rss_bytes':max(s['peak_rss_bytes'] for s in samples),**more}
        (folder/'report.json').write_text(json.dumps(report,indent=2)+'\n')
        print(name,json.dumps(report['cases'][name]),flush=True)

    for name,(source,arguments) in CASES.items():
        path=folder/(name+'.bit');path.write_text(source)
        images={};samples={k:[] for k in compilers};warmups={}
        for variant,compiler in compilers.items():
            exe=folder/(name+'-'+variant);images[variant]=exe
            run([compiler,'build',path,'-o',exe],name+'-build-'+variant)
            warmups[variant],warm_output=run([exe,*arguments],name+'-warmup-'+variant)
            if warm_output != expected(name):
                raise RuntimeError(f'{name} warmup returned {warm_output!r}; expected {expected(name)!r}')
        if a.require_identical_images and len({p.read_bytes() for p in images.values()}) != 1:
            raise RuntimeError(f'{name}: compiler images differ')
        for i in range(a.runs):
            order=list(compilers)
            if i%2:order.reverse()
            for variant in order:
                sample,output=run([images[variant],*arguments],f'{name}-{variant}-{i}')
                if output != expected(name):
                    raise RuntimeError(f'{name} returned {output!r}; expected {expected(name)!r}')
                samples[variant].append(sample)
        for variant in compilers:
            record(name+'-'+variant,samples[variant],warmup=warmups[variant],
                   image_sha256=hashlib.sha256(images[variant].read_bytes()).hexdigest(),
                   source_sha256=hashlib.sha256(source.encode()).hexdigest(),output=output)
    if a.self_runs:
        samples={k:[] for k in compilers};images={k:folder/('self-built-'+k) for k in compilers}
        for i in range(a.self_runs):
            order=list(compilers)
            if i%2:order.reverse()
            for variant in order:
                sample,_=run([compilers[variant],'build','bitc.bit','-o',images[variant]],f'self-{variant}-{i}')
                sample['image_sha256']=hashlib.sha256(images[variant].read_bytes()).hexdigest()
                samples[variant].append(sample)
            if a.require_identical_images and len({p.read_bytes() for p in images.values()}) != 1:
                raise RuntimeError('self-build: compiler images differ')
        for variant in compilers:
            record('self-build-'+variant,samples[variant],output_sha256=hashlib.sha256(images[variant].read_bytes()).hexdigest())


if __name__=='__main__':main()

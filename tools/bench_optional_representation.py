#!/usr/bin/env python3
"""Compare ordinary storage, record boxes and real optional values (--actual)."""
import argparse
import json
from pathlib import Path
import statistics
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parent.parent


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--compiler', type=Path, default=ROOT / 'bitc')
    parser.add_argument('--count', type=int, default=100000)
    parser.add_argument('--runs', type=int, default=3)
    parser.add_argument('--report', type=Path, required=True)
    parser.add_argument("--actual", action="store_true", help="also measure implemented mb values")
    args = parser.parse_args()
    if args.count < 1 or args.runs < 1:
        parser.error('count and runs must be positive')
    report = dict(count=args.count, runs=args.runs, models={})
    with tempfile.TemporaryDirectory(prefix='bit-optional-model-') as name:
        folder = Path(name)
        models = [('num', 'num', 'i'), ('reference', 'string', '"present"'),
                  ('boxed_num', 'ScalarBox', 'ScalarBox(i)')]
        if args.actual:
            models += [('optional_reference', 'mb(string)', '"present"'),
                       ('optional_num', 'mb(num)', 'i'),
                       ('optional_none', 'mb(num)', 'none')]
        for model, element, value in models:
            source = folder / (model + '.bit')
            source.write_text('record ScalarBox:\n    num value;\nhost {\n'
                              f'    mas values = ({element});\n'
                              f'    for i in 0:{args.count - 1} {{ do(values >> add({value})); }}\n'
                              '    print(mem >> used);\n    print(values >> sz);\n}\n')
            exe = folder / model
            subprocess.run([str(args.compiler.resolve()), 'build', str(source), '-o', str(exe)],
                           check=True, stdout=subprocess.PIPE)
            samples = []
            for _ in range(args.runs):
                started = time.perf_counter()
                result = subprocess.run([str(exe)], capture_output=True, text=True, check=True)
                elapsed = time.perf_counter() - started
                used, count = map(int, result.stdout.splitlines())
                assert count == args.count
                samples.append(dict(wall_seconds=round(elapsed, 6), mem_used_bytes=used))
            report['models'][model] = dict(samples=samples,
                median_wall_seconds=statistics.median(s['wall_seconds'] for s in samples),
                median_mem_used_bytes=statistics.median(s['mem_used_bytes'] for s in samples))
    args.report.parent.mkdir(parents=True, exist_ok=True)
    args.report.write_text(json.dumps(report, indent=2) + '\n')
    print(json.dumps(report, indent=2))


if __name__ == '__main__':
    main()

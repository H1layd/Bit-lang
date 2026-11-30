#!/usr/bin/env python3
"""Check container ownership and a global root in an offline nibble package."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parent.parent


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--compiler', type=Path, default=ROOT / 'bitc')
    parser.add_argument('--cross', action='store_true')
    parser.add_argument('--windows-host')
    args = parser.parse_args()
    compiler = args.compiler.resolve()
    with tempfile.TemporaryDirectory(prefix='bit-mas-nibble-') as folder:
        base = Path(folder)
        fixture = base / 'fixture'
        shutil.copytree(ROOT / 'tests/nibble', fixture)
        package = fixture / 'src/greet-1.1/lib.bit'
        package.write_text(package.read_text() + '''
record PackageValue:
    string text;
PackageValue last = PackageValue("");
fn record_value(num n) { do(last >> ch(PackageValue("pkg-record-{n}"))); return last; }
fn record_map(num n) { map result = (PackageValue); do(result >> set("key", record_value(n))); return result; }
fn values(num n) {
    mas result = (string);
    do(result >> add("pkg-{n}"));
    return result;
}
fn map_values(num n) {
    map result = (string);
    do(result >> set("key-{n}", "pkg-map-{n}"));
    return result;
}
fn change(mas values, num n) {
    do(values >> add("more-{n}"));
}
''')
        project = base / 'project'
        project.mkdir()
        env = dict(os.environ, BIT_HOME=str(base / 'home'), BIT_NIBBLE_INDEX=str(fixture / 'index'))
        subprocess.run([str(compiler), 'add', 'greet', '1.1'], cwd=project, env=env,
                       check=True, stdout=subprocess.DEVNULL)
        source = project / 'main.bit'
        source.write_text('''use greet;
fn exercise(num n) {
    string from_record = greet.record_value(n) >> text;
    if from_record != "pkg-record-{n}" { print("bad package record" >> num); }
    mas record_values = greet.record_map(n) >> values;
    for value in record_values { if (value >> text) != from_record { print("bad package record map" >> num); } }
    string from_map = greet.map_values(n) >> get("key-{n}");
    if from_map != "pkg-map-{n}" { print("bad package map" >> num); }
    mas values = greet.values(n);
    mas alias = values;
    do(greet.change(alias, n));
    if (values >> get(0, "")) != "pkg-{n}" { print("bad package value" >> num); }
    if (values >> get(1, "")) != "more-{n}" { print("bad package alias" >> num); }
}
host { for i in 0:99 { do(exercise(i)); } }
''')
        probe = [str(ROOT / 'tools/test_string_refs.py'), '--compiler', str(compiler),
                 '--only-unwind', '--check-arrays', '--drop-global-reference', 'greet__last',
                 '--lifetime-source', str(source)]
        if args.cross:
            probe.append('--cross')
        if args.windows_host:
            probe.extend(['--windows-host', args.windows_host])
        subprocess.run(['python3', *probe], cwd=project, env=env, check=True)
    print('nibble: array and string ownership across package calls passed')


if __name__ == '__main__':
    main()

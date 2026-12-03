#!/usr/bin/env python3
"""Validate native synchronization layouts and repeated multi-producer handoffs."""
import argparse
from pathlib import Path
import platform
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parent.parent
LAYOUT = r'''
#include "storage.h"
#ifdef _WIN32
#include <windows.h>
typedef CRITICAL_SECTION NativeMutex;
typedef CONDITION_VARIABLE NativeCondition;
#else
#include <pthread.h>
typedef pthread_mutex_t NativeMutex;
typedef pthread_cond_t NativeCondition;
#endif
_Static_assert(sizeof(NativeMutex) <= sizeof(BitChannelMutex), "mutex storage too small");
_Static_assert(_Alignof(NativeMutex) <= _Alignof(BitChannelMutex), "mutex alignment too small");
_Static_assert(sizeof(NativeCondition) <= sizeof(BitChannelCondition), "condition storage too small");
_Static_assert(_Alignof(NativeCondition) <= _Alignof(BitChannelCondition), "condition alignment too small");
int main(void) { return 0; }
'''


def run(command, **kwargs):
    return subprocess.run([str(x) for x in command], check=True, timeout=60, **kwargs)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--compiler', type=Path, default=ROOT / 'bitc')
    parser.add_argument('--windows-host')
    parser.add_argument('--runs', type=int, default=5)
    args = parser.parse_args()
    if args.runs < 1:
        parser.error('runs must be positive')
    compiler = args.compiler.resolve()
    expected = '4000\n7998000\n21325334000\n'
    with tempfile.TemporaryDirectory(prefix='bit-channel-test-') as name:
        work = Path(name)
        source = work / 'layout.c'
        source.write_text(LAYOUT)
        targets = [('arm64', ['--arch', 'arm64'], ['cc', '-arch', 'arm64']),
                   ('x86_64', ['--arch', 'x86_64'], ['cc', '-arch', 'x86_64'])]
        if platform.system() == 'Darwin' and platform.machine() != 'arm64':
            targets = [targets[1]]
        if platform.system() == 'Linux':
            targets = [('linux', ['--os', 'linux'], ['cc'])]
        for name, flags, cc in targets:
            layout = work / ('layout-' + name)
            run([*cc, '-std=c11', '-I', ROOT / 'rt/channel', source, '-o', layout])
            run([layout])
            binary = work / name
            run([compiler, 'build', ROOT / 'tests/fixes/channels_many.bit', *flags, '-o', binary], stdout=subprocess.DEVNULL)
            for _ in range(args.runs):
                result = run([binary], capture_output=True, text=True)
                assert result.stdout == expected, result.stdout
            print(f'{name}: channel layout and {args.runs} multi-producer/consumer runs passed', flush=True)
        if args.windows_host:
            host = args.windows_host
            run(['x86_64-w64-mingw32-gcc', '-std=c11', '-I', ROOT / 'rt/channel', source, '-o', work / 'layout.exe'])
            run([compiler, 'build', ROOT / 'tests/fixes/channels_many.bit', '--os', 'windows', '-o', work / 'handoff.exe'], stdout=subprocess.DEVNULL)
            options = ['-o', 'BatchMode=yes', '-o', 'ConnectTimeout=10']
            for local, remote in [('layout.exe', 'bit-channel-layout.exe'), ('handoff.exe', 'bit-channel-handoff.exe')]:
                run(['scp', '-q', *options, work / local, f'{host}:{remote}'])
            try:
                run(['ssh', *options, host, 'bit-channel-layout.exe'])
                for _ in range(args.runs):
                    result = run(['ssh', *options, host, 'bit-channel-handoff.exe'], capture_output=True, text=True)
                    assert result.stdout == expected, result.stdout
            finally:
                run(['ssh', *options, host, 'del bit-channel-layout.exe bit-channel-handoff.exe'])
            print(f'Windows: channel layout and {args.runs} multi-producer/consumer runs passed', flush=True)


if __name__ == '__main__':
    main()

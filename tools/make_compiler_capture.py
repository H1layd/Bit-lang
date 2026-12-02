#!/usr/bin/env python3
"""Derive compiler-only native capture from the regular runtime capture loop.

execv deliberately avoids execvp's implicit shell fallback for invalid images.
Run after platform runtime generators and before embed_rt.bit.
"""
from pathlib import Path
import re

BEGIN = '// BEGIN GENERATED COMPILER CAPTURE'
END = '// END GENERATED COMPILER CAPTURE'


def add_capture(text, comment='//'):
    pattern = r'(?m)^\s*(?://|#) BEGIN GENERATED COMPILER CAPTURE\n[\s\S]*?^\s*(?://|#) END GENERATED COMPILER CAPTURE\n*'
    text = re.sub(pattern, '', text)
    start = text.index('\n_bit_exec:') + 1
    match = re.search(r'^_bit_[a-z_0-9]+:', text[start + 1:], re.M)
    end = start + 1 + match.start()
    body = text[start:end].replace('_bit_exec:', '_bit_compiler_capture_direct:', 1)
    assert body.count('_execvp') == 1 or body.count('execvp@PLT') == 1
    body = body.replace('_execvp', '_execv').replace('execvp@PLT', 'execv@PLT')
    return text[:end] + comment + BEGIN[2:] + '\n' + body + comment + END[2:] + '\n\n' + text[end:]


if __name__ == '__main__':
    root = Path(__file__).resolve().parent.parent
    for name in ['arm64.s', 'x86_64.s', 'x86_64-linux.s']:
        path = root / 'rt' / name
        path.write_text(add_capture(path.read_text()))

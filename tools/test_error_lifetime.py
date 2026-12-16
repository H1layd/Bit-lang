#!/usr/bin/env python3
"""Count term.fail allocations in a native Linux program, including worker exit."""

import argparse
import re
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

PROBE = r"""
#include <assert.h>
#include <pthread.h>
#include <stdlib.h>

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static void *copies[3];
static unsigned allocated;

void *probe_error_malloc(size_t size) {
    if (getenv("BIT_ERROR_PROBE_OOM")) return NULL;
    void *ptr = malloc(size);
    assert(ptr);
    pthread_mutex_lock(&lock);
    for (unsigned i = 0; i < 3; ++i) {
        if (!copies[i]) {
            copies[i] = ptr;
            ++allocated;
            pthread_mutex_unlock(&lock);
            return ptr;
        }
    }
    // At most the host's last error and two worker messages during replacement.
    abort();
}

void __real_free(void *ptr);
void __wrap_free(void *ptr) {
    pthread_mutex_lock(&lock);
    for (unsigned i = 0; ptr && i < 3; ++i)
        if (copies[i] == ptr) copies[i] = NULL;
    pthread_mutex_unlock(&lock);
    __real_free(ptr);
}

__attribute__((destructor)) static void verify(void) {
    assert(allocated == (getenv("BIT_ERROR_PROBE_OOM") ? 0u : 66u));
    for (unsigned i = 0; i < 3; ++i) assert(!copies[i]);
}
"""

OOM = """host {
    recover { do(term >> fail("dynamic {42}")); }
    else { print(term >> error); }
}
"""


def build_and_run(compiler, work, source, expected, env):
    compiled = subprocess.check_output(
        [compiler, "asm", source, "--os", "linux"], cwd=ROOT, text=True, timeout=30
    )
    patched, count = re.subn(
        r"(^_bit_fail:[^\n]*\n(?:(?!^_bit_)[\s\S])*?^\s*call )malloc@PLT$",
        r"\g<1>probe_error_malloc",
        compiled,
        flags=re.M,
    )
    if count != 1:
        raise RuntimeError("could not find the term.fail allocation")
    asm = work / "probe.s"
    asm.write_text(patched)
    binary = work / "probe"
    subprocess.run(
        ["cc", "-no-pie", "-pthread", "-Wl,--wrap=free", asm, work / "probe.c", "-o", binary],
        check=True, timeout=30,
    )
    result = subprocess.check_output([binary], text=True, env=env, timeout=15)
    if result != expected:
        raise AssertionError((expected, result))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compiler", type=Path, default=ROOT / "bitc")
    compiler = parser.parse_args().compiler.resolve()
    with tempfile.TemporaryDirectory(prefix="bit-error-lifetime-") as temp:
        work = Path(temp)
        (work / "probe.c").write_text(PROBE)
        build_and_run(compiler, work, ROOT / "tests/fixes/term_error_lifetime.bit", "error lifetime ok\n", {})
        source = work / "oom.bit"
        source.write_text(OOM)
        build_and_run(compiler, work, source, "out of memory\n", {"BIT_ERROR_PROBE_OOM": "1"})
    print("term.fail: copies released on replacement and worker exit; OOM handled")


if __name__ == "__main__":
    main()

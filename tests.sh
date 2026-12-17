#!/bin/sh
# Проверка bit: примеры, ошибки и исправления на arm64 и x86_64, плюс самосборка.
cd "$(dirname "$0")"
ok=0; bad=0
pass() { ok=$((ok+1)); }
fail() { bad=$((bad+1)); echo "MISMATCH: $1"; }

ARCHES="arm64 x86_64"
[ "$(uname -m)" = arm64 ] || ARCHES="x86_64"
mkdir -p build/test-helpers
for a in $ARCHES; do
    helper="build/test-helpers/workenv_child_$a"
    ./bitc build tests/helpers/workenv_child.bit --arch "$a" -o "$helper" >/dev/null || exit 1
    for f in hello demo ext chains; do
        out=$(printf '9\nabc\n2\n' | ./bitc run "examples/$f.bit" --arch "$a" 2>&1)
        if [ "$out" = "$(cat "tests/expected/$f.txt")" ]; then
            pass
        else
            fail "$f [$a]"
            printf 'Expected:\n%s\nGot:\n%s\n' "$(cat "tests/expected/$f.txt")" "$out"
        fi
    done
    for f in examples/errors/*.bit; do
        n=$(basename "$f" .bit)
        out=$(./bitc run "$f" --arch "$a" </dev/null 2>&1)
        if [ "$out" = "$(cat "tests/expected/err_$n.txt")" ]; then
            pass
        else
            fail "$f [$a]"
            printf 'Expected:\n%s\nGot:\n%s\n' "$(cat "tests/expected/err_$n.txt")" "$out"
        fi
    done
    for f in tests/fixes/*.bit; do
        n="${f%.bit}"; inp=/dev/null; [ -f "$n.in" ] && inp="$n.in"
        bc=./bitc; [ "$(basename "$n")" = ui_fonts ] && bc="$(python3 tools/ui_compiler.py)"
        if [ "$(basename "$n")" = workenv ]; then
            out=$("$bc" run "$f" --arch "$a" -- "$helper" < "$inp" 2>&1; echo "$? ")
        else
            out=$("$bc" run "$f" --arch "$a" < "$inp" 2>&1; echo "$? ")
        fi
        if [ "$out" = "$(cat "$n.out")" ]; then
            pass
        else
            fail "$f [$a]"
            printf 'Expected:\n%s\nGot:\n%s\n' "$(cat "$n.out")" "$out"
        fi
    done
done

T="${TMPDIR:-/tmp}"
./bitc asm bitc.bit --os macos --arch arm64 > "$T/bit_self.s" \
    && ./bitc build bitc.bit -o "$T/bit_self" >/dev/null \
    && "$T/bit_self" asm bitc.bit --os macos --arch arm64 > "$T/bit_self_next.s" \
    && cmp -s "$T/bit_self_next.s" "$T/bit_self.s" \
    && { pass; echo "self-hosting: converged"; } || fail "self-hosting"
# Низкоуровневая проверка реально освобождённых строк и очистки recover.
# Не делает Python зависимостью компилятора: при его отсутствии сообщает о пропуске.
if command -v python3 >/dev/null 2>&1; then
    if python3 tools/test_string_refs.py; then pass; else fail "string reference counting"; fi
    if [ "$(uname -s)" = Linux ]; then
        if command -v cc >/dev/null 2>&1; then
            if python3 tools/test_error_lifetime.py; then pass; else fail "recover error lifetime"; fi
            if python3 tools/test_file_io_cleanup.py --compiler ./bitc; then pass; else fail "binary and text file I/O cleanup"; fi
        else
            echo "recover and file I/O instrumentation skipped: no C compiler"
        fi
    fi
    if python3 tools/test_mas_lifetime.py; then pass; else fail "array and nested string ownership"; fi
    if python3 tools/test_map_lifetime.py; then pass; else fail "map and nested string ownership"; fi
    if python3 tools/test_record_lifetime.py; then pass; else fail "record and nested container ownership"; fi
    if python3 tools/test_channels.py; then pass; else fail "native channels"; fi
    if python3 tools/test_string_refs.py --only-unwind --check-arrays --lifetime-source tests/rt/channel_lifetime.bit --drop-global-reference shared --drop-global-reference empty --drop-global-reference full; then pass; else fail "channel ownership"; fi
    if python3 tools/test_string_refs.py --only-unwind --check-arrays --lifetime-source tests/rt/optional_lifetime.bit; then pass; else fail "optional payload ownership"; fi
    if python3 tools/test_string_refs.py --only-unwind --check-arrays --lifetime-source tests/rt/language_expressions_lifetime.bit; then pass; else fail "literal and expression chain ownership"; fi
    if python3 tools/test_path_alias_depth.py; then pass; else fail "long alias chain"; fi
    if python3 tools/test_thread_lifecycle.py; then pass; else fail "thread waiting"; fi
    if python3 tools/test_x86_stack_audit.py; then pass; else fail "x86 stack alignment"; fi
    if python3 tools/test_ieee_constants.py; then pass; else fail "IEEE constants on four targets"; fi
    if python3 tools/test_input_bounds.py; then pass; else fail "typed input bounds"; fi
    if python3 tools/test_byte_codecs.py; then pass; else fail "native byte codecs"; fi
    if python3 tools/test_jit.py; then pass; else fail "JIT mappings and native ABI"; fi
    if python3 tools/test_oscall.py; then pass; else fail "native system calls"; fi
    if python3 tools/test_aes256_ctr.py; then pass; else fail "AES-256-CTR OpenSSL oracle"; fi
    if [ "$(uname -s)" = Darwin ]; then
        if python3 tools/test_own_arm64.py --assembly rt/system/arm64.s; then pass; else fail "system bridge ARM64 encodings"; fi
    fi
    if [ "$(uname -s)" = Linux ] || command -v x86_64-elf-as >/dev/null 2>&1; then
        python3 tools/compiler_assembly.py --os linux -o build/bootstrap-asm/bitc_x86_64-linux.s || exit 1
    fi
    if [ "$(uname -s)" = Linux ]; then
        if python3 tools/test_own_build.py; then pass; else fail "own Linux build without tools"; fi
        if python3 tools/test_own_elf.py --execute; then pass; else fail "native own ELF"; fi
        if python3 tools/test_own_x86.py --assembly build/bootstrap-asm/bitc_x86_64-linux.s; then pass; else fail "own x86 encodings against GNU as"; fi
        if python3 tools/test_own_x86.py --assembly rt/system/linux.s; then pass; else fail "system bridge x86 encodings against GNU as"; fi
        if python3 tools/test_own_assemble.py --assembly tests/asm/layout.s tests/asm/branches.s tests/asm/float.s tests/asm/aligned_forward.s tests/asm/relative_data.s rt/system/linux.s build/bootstrap-asm/bitc_x86_64-linux.s; then pass; else fail "own sections and relocations against GNU as"; fi
    elif command -v x86_64-elf-as >/dev/null 2>&1; then
        if python3 tools/test_own_x86.py --tool-prefix x86_64-elf-; then pass; else fail "own x86 encodings against GNU ELF as"; fi
        if python3 tools/test_own_assemble.py --as-tool x86_64-elf-as --assembly tests/asm/layout.s tests/asm/branches.s tests/asm/float.s tests/asm/aligned_forward.s tests/asm/relative_data.s rt/system/linux.s build/bootstrap-asm/bitc_x86_64-linux.s; then pass; else fail "own sections and relocations against GNU ELF as"; fi
    fi
    if python3 tools/test_posix_signals.py; then pass; else fail "POSIX signals"; fi
    if python3 tools/test_raw_shell.py; then pass; else fail "raw strings and explicit shell"; fi
    if python3 tools/test_upgrade.py; then pass; else fail "installer and bitc upgrade"; fi
    if python3 tools/test_plugins.py; then pass; else fail "compiler plugins: bitc plus and minus"; fi
    if python3 tools/test_sysops_plugins.py; then pass; else fail "system primitives with the ui plugin"; fi
    if python3 tools/test_ping_native.py; then pass; else fail "ping without an external program"; fi
    if python3 tools/test_socket_bytes.py; then pass; else fail "binary sockets"; fi
    if python3 tools/test_windows_socket_handles.py; then pass; else fail "Windows socket size"; fi
    if [ "$(uname -s)" = Darwin ]; then
        if python3 tools/test_http_native.py; then pass; else fail "HTTP without an external program"; fi
    elif [ "$(uname -s)" = Linux ]; then
        if python3 tools/test_http_linux_missing.py; then pass; else fail "HTTP without the library"; fi
        if python3 -c 'import ctypes; ctypes.CDLL("libcurl.so.4")' >/dev/null 2>&1; then
            if python3 tools/test_http_native.py; then pass; else fail "HTTP without an external program"; fi
        else
            echo "HTTP check skipped: no libcurl.so.4"
        fi
    fi
    if python3 tools/test_os_cpus_native.py; then pass; else fail "CPU count without an external program"; fi
    if python3 tools/test_os_procs_native.py; then pass; else fail "process list without an external program"; fi
    if python3 tools/test_compiler_no_helpers.py; then pass; else fail "build without helper utilities"; fi
    if python3 tools/test_compiler_macos_sdk.py; then pass; else fail "macOS SDK lookup"; fi
    if python3 tools/test_mkdtemp_native.py; then pass; else fail "temporary folder creation"; fi
    if python3 tools/test_source_paths.py --compiler ./bitc; then pass; else fail "native source paths"; fi
    if python3 tools/test_nibble_fields.py; then pass; else fail "nibble fields with spaces"; fi
    if python3 tools/test_nibble.py; then pass; else fail "nibble packages"; fi
    if python3 tools/test_package_cli.py; then pass; else fail "package installation receipts"; fi
    if python3 tools/test_release_cli.py; then pass; else fail "language version and update notices"; fi
    if python3 tools/test_native_build.py; then pass; else fail "four native targets without helpers"; fi
    if python3 tools/test_bench_performance_cli.py; then pass; else fail "benchmark CLI validation"; fi
else
    echo "extra runtime and compiler checks skipped: python3 is needed"
fi
echo "passed: $ok, failed: $bad"
[ "$bad" = 0 ]

#!/bin/sh
# Собирает компилятор bit с нуля — без Python и без C.
#   1. нативное семя ELF/Mach-O из bootstrap/, без as/ld/codesign
#   2. bitc0 собирает bitc из исходника bitc.bit
#   3. bitc собирает себя ещё раз и проверяет, что код не изменился
set -e
cd "$(dirname "$0")"
ARCH=$(uname -m)
OS=$(uname -s)
BOOTSTRAP_WORK="${TMPDIR:-/tmp}/bit_bootstrap.$$"
mkdir "$BOOTSTRAP_WORK"
trap 'rm -rf "$BOOTSTRAP_WORK"' EXIT HUP INT TERM

if [ "$OS" = Linux ]; then
    [ "$ARCH" = x86_64 ] || { echo "Linux bootstrap supports x86-64" >&2; exit 1; }
    SEED="bootstrap/bitc_x86_64-linux.elf"
    OSFLAG="--os linux"
else
    case "$ARCH" in arm64|x86_64) ;; *) echo "unsupported macOS architecture: $ARCH" >&2; exit 1;; esac
    SEED="bootstrap/bitc_$ARCH.macho"
    OSFLAG=""
fi
echo "1/3 native seed: $SEED -> bitc0"
[ -f "$SEED" ] || { echo "missing native compiler seed: $SEED" >&2; exit 1; }
cp "$SEED" "$BOOTSTRAP_WORK/bitc0"
chmod 755 "$BOOTSTRAP_WORK/bitc0"

echo "2/3 bitc0: bitc.bit -> intermediate compiler"
"$BOOTSTRAP_WORK/bitc0" build bitc.bit -o "$BOOTSTRAP_WORK/bitc1" >/dev/null
"$BOOTSTRAP_WORK/bitc1" build bitc.bit -o bitc >/dev/null
cmp -s "$BOOTSTRAP_WORK/bitc1" bitc || { echo "native self-build binaries differ" >&2; exit 1; }
echo "3/3 bitc builds itself"
./bitc asm bitc.bit $OSFLAG > "$BOOTSTRAP_WORK/a.s"
"$BOOTSTRAP_WORK/bitc1" asm bitc.bit $OSFLAG > "$BOOTSTRAP_WORK/b.s"
cmp -s "$BOOTSTRAP_WORK/a.s" "$BOOTSTRAP_WORK/b.s" && echo "done: ./bitc (self-hosting converged)"

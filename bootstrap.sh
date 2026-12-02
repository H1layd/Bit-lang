#!/bin/sh
# Собирает компилятор bit с нуля — без Python и без C.
#   1. Linux: готовое ELF-семя; macOS: системные as/ld из семени bootstrap/
#   2. bitc0 собирает bitc из исходника bitc.bit
#   3. bitc собирает себя ещё раз и проверяет, что код не изменился
set -e
cd "$(dirname "$0")"
ARCH=$(uname -m)
OS=$(uname -s)
TMP="${TMPDIR:-/tmp}/bit_bootstrap"
mkdir -p "$TMP"

if [ "$OS" = Linux ]; then
    SEED="bootstrap/bitc_x86_64-linux.elf"
    echo "1/3 native ELF seed: $SEED -> bitc0"
    [ -f "$SEED" ] || { echo "missing Linux ELF seed: $SEED" >&2; exit 1; }
    cp "$SEED" "$TMP/bitc0"
    chmod 755 "$TMP/bitc0"
    OSFLAG="--os linux"
else
    SEED="bootstrap/bitc_$ARCH.s"
    SDK=$(xcrun --show-sdk-path 2>/dev/null || echo /Library/Developer/CommandLineTools/SDKs/MacOSX.sdk)
    echo "1/3 as + ld: $SEED -> bitc0"
    as -arch "$ARCH" -mmacosx-version-min=13.0 -o "$TMP/bitc0.o" "$SEED"
    ld -arch "$ARCH" -platform_version macos 13.0 13.0 -syslibroot "$SDK" -lSystem -e _main -o "$TMP/bitc0" "$TMP/bitc0.o"
    OSFLAG=""
fi

echo "2/3 bitc0: bitc.bit -> intermediate compiler"
"$TMP/bitc0" build bitc.bit -o "$TMP/bitc1" >/dev/null
"$TMP/bitc1" build bitc.bit -o bitc >/dev/null
echo "3/3 bitc builds itself"
./bitc asm bitc.bit $OSFLAG > "$TMP/a.s"
"$TMP/bitc1" asm bitc.bit $OSFLAG > "$TMP/b.s"
cmp -s "$TMP/a.s" "$TMP/b.s" && echo "done: ./bitc (self-hosting converged)"

#!/bin/sh
# Installs the bit language: takes the newest sources from GitHub, builds the compiler,
# puts it into ~/.bit/bin and adds that folder to PATH. Afterwards just type: bitc
#
#   curl -fsSL https://raw.githubusercontent.com/H1layd/Bit-lang/main/install.sh | sh
#
# Later, `bitc upgrade` updates it. Needs: curl, tar, as and ld (macOS: xcode-select --install;
# Linux: binutils and the C library development files). macOS and x86-64 Linux only for now.
#
# Settings (all optional):
#   BIT_HOME=dir            install into dir instead of ~/.bit
#   BIT_NO_MODIFY_PATH=1    do not touch shell startup files
#   BIT_UPGRADE_SOURCE=dir  take the sources from a folder with «latest» and «<commit>.tar.gz»
set -eu

REPO="H1layd/Bit-lang"
HOME_DIR="${BIT_HOME:-$HOME/.bit}"
BIN="$HOME_DIR/bin"
SRC="${BIT_UPGRADE_SOURCE:-}"

say() { printf '%s\n' "$*"; }
die() { printf 'install: %s\n' "$*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "$1 is not installed. $2"; }

OS=$(uname -s)
ARCH=$(uname -m)
case "$OS" in
    Darwin)
        need as "Run: xcode-select --install"
        need ld "Run: xcode-select --install"
        ;;
    Linux)
        [ "$ARCH" = x86_64 ] || die "only x86-64 Linux is supported for now (this is $ARCH)"
        need as "Install binutils (Arch: pacman -S binutils; Debian/Ubuntu: apt install binutils libc6-dev)"
        need ld "Install binutils (Arch: pacman -S binutils; Debian/Ubuntu: apt install binutils libc6-dev)"
        ;;
    *)
        die "this system is not supported yet ($OS). macOS and x86-64 Linux work."
        ;;
esac
need tar "It ships with the system."
need sh "It ships with the system."
if [ -z "$SRC" ]; then
    need curl "Install curl and run this again."
fi

# the newest commit of main
if [ -n "$SRC" ]; then
    SHA=$(tr -d ' \r\n' < "$SRC/latest")
else
    SHA=$(curl -fsSL "https://api.github.com/repos/$REPO/commits/main" |
        sed -n 's/^  "sha": *"\([0-9a-f]*\)".*/\1/p' | head -n 1) || true
fi
case "$SHA" in
    "" | *[!0-9a-f]*) die "cannot read the newest version from GitHub (too many requests? try again later)" ;;
esac
[ "${#SHA}" -eq 40 ] || die "cannot read the newest version from GitHub (unexpected answer)"
SHORT=$(printf '%s' "$SHA" | cut -c1-7)
if [ -x "$BIN/bitc" ] && "$BIN/bitc" --version 2>/dev/null | grep -q "$SHA"; then
    say "bit $SHORT is already installed: $BIN/bitc"
else
    say "bit $SHORT: downloading"

    WORK=$(mktemp -d "${TMPDIR:-/tmp}/bit-install.XXXXXX")
    trap 'rm -rf "$WORK"; rm -f "$BIN/bitc.new" "$BIN/bitc.old.new"' EXIT INT TERM
    TREE="$WORK/tree"
    mkdir -p "$TREE"

    if [ -n "$SRC" ]; then
        cp "$SRC/$SHA.tar.gz" "$WORK/source.tar.gz" || die "no $SHA.tar.gz in $SRC"
    else
        curl -fL --retry 3 -o "$WORK/source.tar.gz" "https://codeload.github.com/$REPO/tar.gz/$SHA" ||
            die "cannot download the sources"
    fi
    tar -xzf "$WORK/source.tar.gz" -C "$TREE" --strip-components=1 || die "cannot unpack the sources"

    # the compiler remembers which commit it was built from: bitc --version
    printf "fn build() {\n    return '%s';\n}\n" "$SHA" > "$TREE/version.bit"

    say "bit $SHORT: building (about 30 seconds)"
    ( cd "$TREE" && sh ./bootstrap.sh ) || die "the compiler did not build. Nothing was installed."
    "$TREE/bitc" --version | grep -q "$SHORT" || die "the new compiler does not report its version. Nothing was installed."

    # install by writing a new file and renaming it: the old bitc may be running right now
    mkdir -p "$BIN"
    cp "$TREE/bitc" "$BIN/bitc.new"
    chmod 755 "$BIN/bitc.new"
    if [ -f "$BIN/bitc" ]; then
        cp "$BIN/bitc" "$BIN/bitc.old.new"
        chmod 755 "$BIN/bitc.old.new"
        mv -f "$BIN/bitc.old.new" "$BIN/bitc.old"
    fi
    mv -f "$BIN/bitc.new" "$BIN/bitc"
    say "bit $SHORT: installed $BIN/bitc"
fi

# PATH
if [ "${BIT_NO_MODIFY_PATH:-}" = 1 ]; then
    say "PATH was not changed (BIT_NO_MODIFY_PATH=1). Add $BIN to it yourself."
    exit 0
fi

MARK="# bit language"
add_line() {  # file line: append once
    f="$1"; line="$2"
    if [ -f "$f" ] && grep -qF "$line" "$f"; then return 0; fi
    mkdir -p "$(dirname "$f")"
    printf '\n%s\n%s\n' "$MARK" "$line" >> "$f"
    say "PATH: added to $f"
}

# one small file that every POSIX shell can read; the startup files just source it
cat > "$HOME_DIR/env" <<EOF
# bit language: puts the compiler folder first in PATH
case ":\${PATH}:" in
    *":$BIN:"*) ;;
    *) export PATH="$BIN:\$PATH" ;;
esac
EOF
SOURCE_LINE=". \"$HOME_DIR/env\""

SHELL_NAME=$(basename "${SHELL:-sh}")
add_line "$HOME/.profile" "$SOURCE_LINE"
case "$SHELL_NAME" in
    zsh) add_line "$HOME/.zshenv" "$SOURCE_LINE" ;;
    bash) add_line "$HOME/.bashrc" "$SOURCE_LINE"
          [ ! -f "$HOME/.bash_profile" ] || add_line "$HOME/.bash_profile" "$SOURCE_LINE" ;;
esac
[ ! -f "$HOME/.zshenv" ] || add_line "$HOME/.zshenv" "$SOURCE_LINE"
[ ! -f "$HOME/.bashrc" ] || add_line "$HOME/.bashrc" "$SOURCE_LINE"
[ ! -f "$HOME/.bash_profile" ] || add_line "$HOME/.bash_profile" "$SOURCE_LINE"

# fish does not read POSIX files
if [ "$SHELL_NAME" = fish ] || command -v fish >/dev/null 2>&1 || [ -d "$HOME/.config/fish" ]; then
    FISH_FILE="$HOME/.config/fish/conf.d/bit.fish"
    mkdir -p "$(dirname "$FISH_FILE")"
    cat > "$FISH_FILE" <<EOF
# bit language: puts the compiler folder first in PATH
if not contains -- "$BIN" \$PATH
    set -gx PATH "$BIN" \$PATH
end
EOF
    say "PATH: wrote $FISH_FILE"
fi

say ""
say "Done. Open a new terminal and type: bitc --version"
say "(or, in this one: . \"$HOME_DIR/env\"  — fish: set -gx PATH \"$BIN\" \$PATH)"

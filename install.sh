#!/bin/sh
# Installs the bit language: takes the newest sources from GitHub, builds the compiler,
# puts it into ~/.bit/bin and adds that folder to PATH. Afterwards just type: bitc
#
#   curl -fsSL https://raw.githubusercontent.com/H1layd/Bit-lang/main/install.sh | sh
#
# Later, `bitc upgrade` updates it. Needs: curl, tar and sh. Native compiler seeds
# build without as, ld, codesign, an SDK or a C toolchain.
# macOS and x86-64 Linux only for now.
#
# Settings (all optional):
#   BIT_HOME=dir            install into dir instead of ~/.bit
#   BIT_NO_MODIFY_PATH=1    do not touch shell startup files
#   BIT_UPGRADE_SOURCE=dir  take the sources from a folder with «latest» and «<commit>.tar.gz»
set -eu

REPO="H1layd/Bit-lang"
HOME_DIR="${BIT_HOME:-$HOME/.bit}"
BIN="$HOME_DIR/bin"
SOURCE_ROOT="$HOME_DIR/compiler-sources"
SRC="${BIT_UPGRADE_SOURCE:-}"

say() { printf '%s\n' "$*"; }
die() { printf 'install: %s\n' "$*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "$1 is not installed. $2"; }

# Copy only the compiler inputs, not the bootstrap seeds, tools or build outputs.
stage_sources() {
    manifest="$TREE/bootstrap/sources.txt"
    [ -f "$manifest" ] || die "compiler source manifest is missing"
    mkdir "$WORK/src"
    {
        IFS= read -r header && [ "$header" = bit-sources-v1 ] ||
            die "unsupported compiler source manifest"
        while IFS= read -r path || [ -n "$path" ]; do
            case "$path" in
                "" | \#*) continue ;;
                /* | ./* | ../* | *//* | */./* | */../* | *[!A-Za-z0-9_./-]*)
                    die "invalid compiler source path: $path" ;;
                *.bit) ;;
                *) die "invalid compiler source path: $path" ;;
            esac
            [ -f "$TREE/$path" ] || die "compiler source is missing: $path"
            mkdir -p "$(dirname "$WORK/src/$path")"
            cp "$TREE/$path" "$WORK/src/$path"
        done
    } < "$manifest"
    [ -f "$WORK/src/bitc.bit" ] && [ -f "$WORK/src/version.bit" ] ||
        die "compiler source manifest needs bitc.bit and version.bit"
}

publish_sources() {
    if [ -e "$COMPILER_SRC" ] || [ -L "$COMPILER_SRC" ]; then
        die "not replacing existing compiler sources at $COMPILER_SRC; keep a copy before reinstalling"
    fi
    mkdir -p "$SOURCE_ROOT"
    mv "$WORK/src" "$COMPILER_SRC"
}

OS=$(uname -s)
ARCH=$(uname -m)
case "$OS" in
    Darwin)
        case "$ARCH" in arm64|x86_64) ;; *) die "unsupported macOS architecture: $ARCH";; esac
        ;;
    Linux)
        [ "$ARCH" = x86_64 ] || die "only x86-64 Linux is supported for now (this is $ARCH)"
        [ -r /lib64/ld-linux-x86-64.so.2 ] || die "the glibc x86-64 loader is needed: /lib64/ld-linux-x86-64.so.2"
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
COMPILER_SRC="$SOURCE_ROOT/$SHA"
have_sources=0
if [ -f "$COMPILER_SRC/bitc.bit" ] && [ -f "$COMPILER_SRC/version.bit" ]; then
    have_sources=1
fi
already_installed=0
if [ -x "$BIN/bitc" ] && "$BIN/bitc" --version --verbose 2>/dev/null | grep -qF "$SHA"; then
    already_installed=1
fi
if [ "$already_installed" = 1 ] && [ "$have_sources" = 1 ]; then
    say "bit $SHORT is already installed: $BIN/bitc"
else
    if [ "$have_sources" = 0 ] && { [ -e "$COMPILER_SRC" ] || [ -L "$COMPILER_SRC" ]; }; then
        die "not replacing existing compiler sources at $COMPILER_SRC; keep a copy before reinstalling"
    fi
    say "bit $SHORT: downloading"

    mkdir -p "$HOME_DIR"
    WORK=$(mktemp -d "$HOME_DIR/.install.XXXXXX")
    trap 'rm -rf "$WORK"; rm -f "$BIN/bitc.new" "$BIN/bitc.old.new"' EXIT
    trap 'exit 1' HUP INT TERM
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

    if [ "$have_sources" = 0 ]; then stage_sources; fi
    if [ "$already_installed" = 1 ]; then
        publish_sources
        say "bit $SHORT: restored compiler sources at $COMPILER_SRC"
    else
        say "bit $SHORT: building (about 30 seconds)"
        ( cd "$TREE" && sh ./bootstrap.sh ) || die "the compiler did not build. Nothing was installed."
        "$TREE/bitc" --version --verbose | grep -qF "$SHA" || die "the new compiler does not report its version. Nothing was installed."

        # Install by renaming: the old bitc may be running right now.
        mkdir -p "$BIN"
        [ ! -d "$BIN/bitc" ] || die "$BIN/bitc is a directory"
        cp "$TREE/bitc" "$BIN/bitc.new"
        chmod 755 "$BIN/bitc.new"
        if [ -f "$BIN/bitc" ]; then
            cp "$BIN/bitc" "$BIN/bitc.old.new"
            chmod 755 "$BIN/bitc.old.new"
            mv -f "$BIN/bitc.old.new" "$BIN/bitc.old"
        fi
        if [ "$have_sources" = 0 ]; then publish_sources; fi
        if ! mv -f "$BIN/bitc.new" "$BIN/bitc"; then
            if [ "$have_sources" = 0 ]; then
                mv "$COMPILER_SRC" "$WORK/src" ||
                    die "cannot activate the new compiler or remove its source snapshot at $COMPILER_SRC"
            fi
            die "cannot activate the new compiler; the previous executable is unchanged"
        fi
        say "bit $SHORT: installed $BIN/bitc"
    fi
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

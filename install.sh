#!/bin/sh
# Install the latest stable Bit release on macOS or x86-64 glibc Linux.
#   curl -fsSL https://github.com/H1layd/Bit-lang/releases/latest/download/install.sh -o install-bit.sh
#   sh install-bit.sh
# Requires sh, curl, and sha256sum or shasum. No compiler toolchain is needed.
#
# Settings (all optional):
#   BIT_HOME=dir            install into dir instead of ~/.bit
#   BIT_NO_MODIFY_PATH=1    do not touch shell startup files
#   BIT_UPGRADE_SOURCE=dir  explicitly self-build from a local latest + <commit>.tar.gz mirror
set -eu
export LC_ALL=C

REPO="H1layd/Bit-lang"
HOME_DIR="${BIT_HOME:-$HOME/.bit}"
BIN="$HOME_DIR/bin"
SOURCE_ROOT="$HOME_DIR/compiler-sources"
SRC="${BIT_UPGRADE_SOURCE:-}"
RELEASE_FIXTURE="${BIT_RELEASE_FIXTURE:-}"
RELEASE_MAX_BYTES=16777216

say() { printf '%s\n' "$*"; }
die() { printf 'install: %s\n' "$*" >&2; exit 1; }
need() { command -v "$1" >/dev/null 2>&1 || die "$1 is not installed. $2"; }

hex() {
    [ "${#1}" -eq "$2" ] || return 1
    case "$1" in *[!0-9a-f]*) return 1;; esac
}

# Only read identity fields at the top level and digest fields from the actual
# asset list, never lookalike strings in the nested release body or metadata.
release_json() {
    awk -v mode="$1" '
        function fail() { exit 1 }
        function next_token(  c, e) {
            while (substr(input, i, 1) ~ /[ \t\r\n]/) i++
            c=substr(input,i++,1); token=c; data=""
            if (c=="\"") {
                token="string"
                while (i<=length(input)) {
                    c=substr(input,i++,1)
                    if (c=="\"") return
                    if (c ~ /[[:cntrl:]]/) fail()
                    if (c=="\\") {
                        e=substr(input,i++,1); data=data c e
                        if (e=="u") {
                            e=substr(input,i,4)
                            if (length(e)!=4 || e ~ /[^0-9a-fA-F]/) fail()
                            data=data e; i+=4
                        } else if (e=="" || index("\"\\/bfnrt",e)==0) fail()
                    } else data=data c
                }
                fail()
            }
            if (c=="" || index("{}[],:",c)>0) return
            i--
            if (!match(substr(input,i), /^(true|false|null|-?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?)/)) fail()
            token=substr(input,i,RLENGTH); i+=RLENGTH
        }
        function value(depth) {
            if (depth>64) fail()
            if (token=="{") object(depth)
            else if (token=="[") {
                next_token()
                if (token!="]") {
                    value(depth+1)
                    while (token==",") { next_token(); value(depth+1) }
                    if (token!="]") fail()
                }
                next_token()
            } else if (token=="string" || token=="true" || token=="false" || token=="null" ||
                       token ~ /^[-0-9]/) next_token()
            else fail()
        }
        function asset_array(depth) {
            if (token!="[") fail()
            next_token()
            if (token!="]") {
                while (1) {
                    if (token!="{") fail()
                    object(depth+1, 1)
                    if (token!=",") break
                    next_token()
                }
                if (token!="]") fail()
            }
            next_token()
        }
        function object(depth, asset,  key, name, state, hash, has_name, has_state, has_hash) {
            next_token()
            if (token!="}") {
                while (1) {
                    if (token!="string") fail()
                    key=data; next_token()
                    if (token!=":") fail()
                    next_token()
                    if (depth==0) {
                        if (key !~ /^[A-Za-z0-9_]+$/ || seen[key]++) fail()
                        if (mode=="latest" && key=="tag_name") {
                            if (token!="string") fail()
                            tag=data
                        } else if (mode=="latest" && key=="draft") draft=token
                        else if (mode=="latest" && key=="prerelease") prerelease=token
                        else if (mode=="commit" && key=="sha") {
                            if (token!="string") fail()
                            commit=data
                        }
                    }
                    if (asset) {
                        if (key !~ /^[A-Za-z0-9_]+$/) fail()
                        if (key=="name") {
                            if (has_name++ || token!="string") fail()
                            name=data
                        } else if (key=="state") {
                            if (has_state++ || token!="string") fail()
                            state=data
                        } else if (key=="digest") {
                            if (has_hash++ || (token!="string" && token!="null")) fail()
                            hash=data
                        }
                    }
                    if (depth==0 && mode=="latest" && key=="assets") asset_array(depth+1)
                    else value(depth+1)
                    if (token!=",") break
                    next_token()
                }
                if (token!="}") fail()
            }
            if (asset && name=="bit-release-v1.txt") {
                if (++asset_count!=1) fail()
                if (state=="uploaded" && length(hash)==71 && hash ~ /^sha256:[0-9a-f]+$/)
                    manifest_hash=substr(hash,8)
            }
            next_token()
        }
        { input=input $0 "\n" }
        END {
            i=1; next_token()
            if (token!="{") fail()
            object(0)
            if (token!="") fail()
            if (mode=="latest" && tag!="" && (draft=="false" || draft=="true") &&
                (prerelease=="false" || prerelease=="true"))
                print tag, draft, prerelease, (manifest_hash=="" ? "-" : manifest_hash)
            else if (mode=="commit" && commit!="") print commit
            else fail()
        }
    ' "$2"
}

# In a fixture, endpoint-relative names stand in for GitHub responses.
# The normal path constructs its own URLs and only follows HTTPS redirects.
release_fetch() {
    path="$1"; url="$2"; destination="$3"; limit="$4"; DIAG="$5"
    if [ -n "$RELEASE_FIXTURE" ]; then
        [ -f "$RELEASE_FIXTURE/$path" ] || die "$DIAG"
        cp "$RELEASE_FIXTURE/$path" "$destination" || die "$DIAG"
    else
        if ! curl --disable --silent --fail --location --proto '=https' --proto-redir '=https' \
            --connect-timeout 15 --max-time 120 --retry 2 --max-filesize "$limit" \
            --output "$destination" "$url"; then
            die "$DIAG"
        fi
    fi
    RELEASE_BYTES=$(wc -c < "$destination")
    [ "$RELEASE_BYTES" -le "$limit" ] || die "$DIAG: response is too large"
}

source_path_ok() {
    case "$1" in
        /* | ./* | ../* | *//* | */./* | */../* | *[!A-Za-z0-9_./-]*) return 1;;
        *.bit) return 0;;
        *) return 1;;
    esac
}

release_source_path_ok() {
    [ "${#1}" -le 160 ] || return 1
    printf '%s\n' "$1" | grep -Eq '^([a-z0-9_-]+/)*[a-z0-9_-]+\.bit$' || return 1
    rest=${1%.bit}
    while :; do
        part=${rest%%/*}
        case "$part" in con|prn|aux|nul|com[0-9]|lpt[0-9]) return 1;; esac
        case "$rest" in
            */*) rest=${rest#*/};;
            *) return 0;;
        esac
    done
}

digest_ok() {
    if command -v sha256sum >/dev/null 2>&1; then
        digest=$(sha256sum < "$1") || return 1
    else
        digest=$(shasum -a 256 < "$1") || return 1
    fi
    [ "${digest%% *}" = "$2" ]
}

inspect_release() {
    API="https://api.github.com/repos/$REPO"
    release_fetch releases/latest.json "$API/releases/latest" "$WORK/latest.json" 4194304 \
        "no published stable GitHub Release is available, or GitHub could not be reached; no fallback to main"
    meta=$(release_json latest "$WORK/latest.json") || die "unexpected GitHub release metadata"
    # Split the single validated JSON fields without glob expansion.
    TAG=${meta%% *}
    flags=${meta#* }
    [ "${flags% *}" = 'false false' ] || die "refusing a draft or prerelease"
    MANIFEST_SHA=${meta##* }
    hex "$MANIFEST_SHA" 64 || die "stable release is missing an uploaded manifest with a valid GitHub SHA-256 digest"
    [ "${#TAG}" -le 30 ] &&
        printf '%s\n' "$TAG" | grep -Eq '^v(0|[1-9][0-9]{0,8})\.(0|[1-9][0-9]{0,8})\.(0|[1-9][0-9]{0,8})$' ||
        die "invalid stable release tag (expected vX.Y.Z)"
    VERSION=${TAG#v}
    RELEASE_URL="https://github.com/$REPO/releases/download/$TAG"
    release_fetch "commits/$TAG.json" "$API/commits/$TAG" "$WORK/commit.json" 4194304 \
        "cannot resolve the stable release tag $TAG to a commit"
    SHA=$(release_json commit "$WORK/commit.json") || die "unexpected GitHub release commit metadata"
    hex "$SHA" 40 || die "unexpected GitHub release commit identity"
    release_fetch "assets/$TAG/bit-release-v1.txt" "$RELEASE_URL/bit-release-v1.txt" \
        "$WORK/release.txt" 65536 "cannot download the stable release manifest"
    digest_ok "$WORK/release.txt" "$MANIFEST_SHA" ||
        die "checksum mismatch for the stable release manifest (does not match GitHub)"
    compare_manifest
}

compare_manifest() {
    RELEASE_BINARY_SHA=""
    {
        IFS= read -r line && [ "$line" = bit-release-v1 ] ||
            die "unsupported stable release manifest"
        IFS= read -r line && [ "$line" = "tag $TAG" ] ||
            die "release manifest tag does not match $TAG"
        IFS= read -r line && [ "$line" = "commit $SHA" ] ||
            die "release manifest commit does not match $TAG"
        for key in sources macos-arm64 macos-x86_64 linux-x86_64 windows-x86_64; do
            IFS= read -r line || die "missing release manifest entry: $key"
            case "$line" in "$key "*) ;; *) die "invalid release manifest entry: $key";; esac
            checksum=${line#* }
            hex "$checksum" 64 || die "invalid release manifest checksum: $key"
            if [ "$key" = "$PLATFORM" ]; then RELEASE_BINARY_SHA="$checksum"; fi
        done
        count=0
        : > "$WORK/inputs"
        while :; do
            if ! IFS= read -r line; then
                [ -z "$line" ] || die "unterminated release manifest entry"
                break
            fi
            count=$((count + 1))
            [ "$count" -le 256 ] || die "too many compiler inputs in release manifest"
            case "$line" in "source "*) ;; *) die "invalid compiler input in release manifest";; esac
            entry=${line#* }
            checksum=${entry%% *}
            input=${entry#* }
            hex "$checksum" 64 && release_source_path_ok "$input" ||
                die "invalid compiler input in release manifest"
            if grep -Fqx -e "$input" "$WORK/inputs"; then die "duplicate compiler input: $input"; fi
            printf '%s\n' "$input" >> "$WORK/inputs"
            printf '%s %s\n' "$checksum" "$input" >> "$WORK/input-hashes"
        done
    } < "$WORK/release.txt"
    for input in bitc.bit version.bit release.bit plugins.bit official/ui.bit; do
        grep -Fqx -e "$input" "$WORK/inputs" || die "release manifest is missing compiler input: $input"
    done
    [ -n "$RELEASE_BINARY_SHA" ] || die "release manifest has no binary for $PLATFORM"
}

stage_release_sources() {
    mkdir "$WORK/src"
    remaining="$RELEASE_MAX_BYTES"
    while IFS=' ' read -r checksum input; do
        [ "$remaining" -gt 0 ] || die "release compiler sources exceed the size limit"
        mkdir -p "$(dirname "$WORK/src/$input")"
        release_fetch "raw/$SHA/$input" "https://raw.githubusercontent.com/$REPO/$SHA/$input" \
            "$WORK/src/$input" "$remaining" "cannot download compiler input: $input"
        remaining=$((remaining - RELEASE_BYTES))
        digest_ok "$WORK/src/$input" "$checksum" || die "checksum mismatch for compiler input: $input"
    done < "$WORK/input-hashes"
    stamp "$WORK/src/version.bit"
}

# Only reuse an existing exact release snapshot when activating a base binary.
# Re-running a same-release install above it keeps user-managed plugins untouched.
check_release_sources() {
    [ ! -s "$COMPILER_SRC/plugins/list" ] ||
        die "compiler sources at $COMPILER_SRC have plugins; use release-aware bitc upgrade"
    stamp "$WORK/version.bit"
    while IFS=' ' read -r checksum input; do
        [ -f "$COMPILER_SRC/$input" ] ||
            die "compiler sources at $COMPILER_SRC are incomplete: $input"
        if [ "$input" = version.bit ]; then
            cmp -s "$COMPILER_SRC/$input" "$WORK/version.bit" ||
                die "cannot reuse compiler sources with a different stamped build"
        else
            digest_ok "$COMPILER_SRC/$input" "$checksum" ||
                die "not replacing modified compiler sources at $COMPILER_SRC: $input"
        fi
    done < "$WORK/input-hashes"
}

# Copy only the compiler inputs from an explicitly selected source mirror.
stage_offline_sources() {
    manifest="$TREE/bootstrap/sources.txt"
    [ -f "$manifest" ] || die "compiler source manifest is missing"
    mkdir "$WORK/src"
    {
        IFS= read -r header && [ "$header" = bit-sources-v1 ] ||
            die "unsupported compiler source manifest"
        while IFS= read -r path || [ -n "$path" ]; do
            case "$path" in "" | \#*) continue ;; esac
            source_path_ok "$path" || die "invalid compiler source path: $path"
            [ -f "$TREE/$path" ] || die "compiler source is missing: $path"
            mkdir -p "$(dirname "$WORK/src/$path")"
            cp "$TREE/$path" "$WORK/src/$path"
        done
    } < "$manifest"
    [ -f "$WORK/src/bitc.bit" ] && [ -f "$WORK/src/version.bit" ] ||
        die "compiler source manifest needs bitc.bit and version.bit"
}

stamp() {
    printf "fn build() {\n    return '%s';\n}\n" "$SHA" > "$1"
}

publish_sources() {
    if [ -e "$COMPILER_SRC" ] || [ -L "$COMPILER_SRC" ]; then
        die "not replacing existing compiler sources at $COMPILER_SRC; keep a copy before reinstalling"
    fi
    mkdir -p "$SOURCE_ROOT"
    mv "$WORK/src" "$COMPILER_SRC"
}

native_release_binary() {
    od -An -N 20 -t u1 "$1" | awk -v target="$PLATFORM" '
        { for (i=1; i<=NF; i++) b[++n]=$i }
        END {
            if (n<20) exit 1
            if (target=="linux-x86_64")
                exit !(b[1]==127 && b[2]==69 && b[3]==76 && b[4]==70 &&
                       b[5]==2 && b[6]==1 && b[19]==62 && b[20]==0)
            if (target=="macos-arm64") cpu=12
            else if (target=="macos-x86_64") cpu=7
            else exit 1
            exit !(b[1]==207 && b[2]==250 && b[3]==237 && b[4]==254 &&
                   b[5]==cpu && b[6]==0 && b[7]==0 && b[8]==1)
        }
    '
}

reports_version() {
    report=$(BIT_NO_UPDATE_CHECK=1 "$1" --version --verbose 2>/dev/null) || return 1
    if [ -n "$SRC" ]; then
        # Older compilers from explicit local mirrors print the SHA inline.
        printf '%s\n' "$report" | grep -qF "$SHA"
        return
    fi
    printf '%s\n' "$report" | grep -Fqx "Build: $SHA" &&
        printf '%s\n' "$report" | grep -Fqx "bitc $VERSION" &&
        printf '%s\n' "$report" | grep -Fqx "Target: $ARCH-$TARGET_OS"
}

OS=$(uname -s)
ARCH=$(uname -m)
case "$OS" in
    Darwin)
        case "$ARCH" in arm64|x86_64) ;; *) die "unsupported macOS architecture: $ARCH";; esac
        TARGET_OS=macos
        ;;
    Linux)
        [ "$ARCH" = x86_64 ] || die "only x86-64 Linux is supported for now (this is $ARCH)"
        [ -r /lib64/ld-linux-x86-64.so.2 ] || die "the glibc x86-64 loader is needed: /lib64/ld-linux-x86-64.so.2"
        TARGET_OS=linux
        ;;
    *)
        die "this system is not supported yet ($OS). macOS and x86-64 Linux work."
        ;;
esac
PLATFORM="$TARGET_OS-$ARCH"

# For stable releases keep everything staged until both binary and sources pass.
# Use unique staging paths; do not touch another or an interrupted install.
WORK=""
cleanup() { if [ -n "$WORK" ]; then rm -rf "$WORK"; fi; }
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
make_work() {
    if [ -z "$WORK" ]; then
        mkdir -p "$HOME_DIR"
        WORK=$(mktemp -d "$HOME_DIR/.install.XXXXXX")
    fi
}

if [ -n "$SRC" ]; then
    need tar "It ships with the system."
    SHA=$(tr -d ' \r\n' < "$SRC/latest") || die "cannot read latest from the local compiler mirror"
    hex "$SHA" 40 || die "invalid commit in $SRC/latest"
    LABEL=$(printf 'bit %.7s' "$SHA")
else
    case "$RELEASE_FIXTURE" in
        "") need curl "Install curl and run this again.";;
        /*) [ -d "$RELEASE_FIXTURE" ] || die "BIT_RELEASE_FIXTURE is not a directory";;
        *) die "BIT_RELEASE_FIXTURE must be an absolute local path";;
    esac
    if ! command -v sha256sum >/dev/null 2>&1; then need shasum "Install a SHA-256 checker and run this again."; fi
    make_work
    inspect_release
    LABEL="bit $TAG"
fi

COMPILER_SRC="$SOURCE_ROOT/$SHA"
have_sources=0
if [ -z "$SRC" ] && { [ -e "$COMPILER_SRC" ] || [ -L "$COMPILER_SRC" ]; }; then
    # A same-release rerun may keep local edits and installed plugins, but
    # cannot report a usable snapshot if any required release input is gone.
    while IFS= read -r input; do
        [ -f "$COMPILER_SRC/$input" ] ||
            die "compiler sources at $COMPILER_SRC are incomplete: $input; move the incomplete snapshot aside to reinstall"
    done < "$WORK/inputs"
    have_sources=1
elif [ -f "$COMPILER_SRC/bitc.bit" ] && [ -f "$COMPILER_SRC/version.bit" ]; then
    have_sources=1
fi
already_installed=0
if [ -x "$BIN/bitc" ] && reports_version "$BIN/bitc"; then
    already_installed=1
fi
if [ "$already_installed" = 1 ] && [ "$have_sources" = 1 ]; then
    say "$LABEL is already installed: $BIN/bitc"
else
    if [ "$have_sources" = 0 ] && { [ -e "$COMPILER_SRC" ] || [ -L "$COMPILER_SRC" ]; }; then
        die "not replacing existing compiler sources at $COMPILER_SRC; keep a copy before reinstalling"
    fi
    if [ -z "$SRC" ] && [ "$already_installed" = 0 ] && [ -x "$BIN/bitc" ]; then
        # The release binary is unmodified: do not silently replace a compiler
        # with installed plugins. The release-aware upgrader carries modules.
        if ! prior_plugins=$(BIT_NO_UPDATE_CHECK=1 "$BIN/bitc" plus 2>/dev/null) ||
            [ "$prior_plugins" != "no plugins" ]; then
            die "the installed compiler has plugins or their state is unknown; use release-aware bitc upgrade to carry them over"
        fi
    fi
    say "$LABEL: downloading"
    make_work

    if [ -n "$SRC" ]; then
        TREE="$WORK/tree"
        mkdir -p "$TREE"
        cp "$SRC/$SHA.tar.gz" "$WORK/source.tar.gz" || die "no $SHA.tar.gz in $SRC"
        tar -xzf "$WORK/source.tar.gz" -C "$TREE" --strip-components=1 || die "cannot unpack the sources"
        stamp "$TREE/version.bit"
        if [ "$have_sources" = 0 ]; then stage_offline_sources; fi
        if [ "$already_installed" = 0 ]; then
            say "$LABEL: building (about 30 seconds)"
            ( cd "$TREE" && sh ./bootstrap.sh ) || die "the compiler did not build. Nothing was installed."
            mv "$TREE/bitc" "$WORK/bitc.new"
        fi
    else
        if [ "$have_sources" = 0 ]; then
            if [ "$already_installed" = 1 ]; then
                digest_ok "$BIN/bitc" "$RELEASE_BINARY_SHA" ||
                    die "cannot restore a customized compiler's sources from the base release snapshot"
            fi
            stage_release_sources
        elif [ "$already_installed" = 0 ]; then
            check_release_sources
        fi
        if [ "$already_installed" = 0 ]; then
            asset="bitc-$PLATFORM"
            release_fetch "assets/$TAG/$asset" "$RELEASE_URL/$asset" "$WORK/bitc.new" \
                "$RELEASE_MAX_BYTES" "cannot download the stable release binary for $PLATFORM"
            digest_ok "$WORK/bitc.new" "$RELEASE_BINARY_SHA" ||
                die "checksum mismatch for the stable release binary"
            native_release_binary "$WORK/bitc.new" ||
                die "the stable release binary is not native for $PLATFORM"
        fi
    fi

    if [ "$already_installed" = 1 ]; then
        publish_sources
        say "$LABEL: restored compiler sources at $COMPILER_SRC"
    else
        chmod 755 "$WORK/bitc.new"
        reports_version "$WORK/bitc.new" || die "the new compiler does not report the expected release, build and target. Nothing was installed."

        # Install by renaming: the old bitc may be running right now.
        mkdir -p "$BIN"
        [ ! -d "$BIN/bitc" ] || die "$BIN/bitc is a directory"
        [ ! -d "$BIN/bitc.old" ] || die "$BIN/bitc.old is a directory"
        if [ -f "$BIN/bitc" ]; then
            cp "$BIN/bitc" "$WORK/bitc.old"
            chmod 755 "$WORK/bitc.old"
        fi
        if [ "$have_sources" = 0 ]; then publish_sources; fi
        if ! mv -f "$WORK/bitc.new" "$BIN/bitc"; then
            if [ "$have_sources" = 0 ]; then
                mv "$COMPILER_SRC" "$WORK/src" ||
                    die "cannot activate the new compiler or remove its source snapshot at $COMPILER_SRC"
            fi
            die "cannot activate the new compiler; the previous executable is unchanged"
        fi
        if [ -f "$WORK/bitc.old" ] && ! mv -f "$WORK/bitc.old" "$BIN/bitc.old"; then
            if mv -f "$WORK/bitc.old" "$BIN/bitc"; then
                if [ "$have_sources" = 0 ]; then
                    mv "$COMPILER_SRC" "$WORK/src" ||
                        die "restored the previous compiler but could not remove staged sources at $COMPILER_SRC"
                fi
                die "cannot save the compiler backup; restored the previous executable"
            fi
            saved="$WORK/bitc.old"
            WORK=""
            die "cannot place the backup or restore the active compiler; previous executable saved at $saved"
        fi
        say "$LABEL: installed $BIN/bitc"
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

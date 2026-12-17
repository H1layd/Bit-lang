#!/usr/bin/env python3
"""Exercise the POSIX installer from a clean home with stable release fixtures."""
import hashlib
import json
import os
import platform
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from test_upgrade import BASE_PATH, ROOT, native_seed_name

ROOT = Path(ROOT)
TARGETS = ("macos-arm64", "macos-x86_64", "linux-x86_64", "windows-x86_64")
INPUTS = [
    line for line in (ROOT / "bootstrap/sources.txt").read_text().splitlines()[1:]
    if line and not line.startswith("#")
]


def digest(contents):
    return hashlib.sha256(contents).hexdigest()


def write(path, contents):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(contents)


def set_manifest_digest(latest, manifest):
    metadata = json.loads(latest.read_text())
    for item in metadata["assets"]:
        if item.get("name") == "bit-release-v1.txt":
            item["digest"] = "sha256:" + digest(manifest.read_bytes())
            break
    latest.write_text(json.dumps(metadata))


def make_fixture(work, sha, version, native):
    tag = "v" + version
    fixture = work / ("fixture-" + tag)
    latest = fixture / "releases/latest.json"
    commit = fixture / "commits" / (tag + ".json")
    asset_root = fixture / "assets" / tag
    binary = asset_root / ("bitc-" + native)
    manifest = asset_root / "bit-release-v1.txt"
    raw = fixture / "raw" / sha
    # Keep unrelated, nested release metadata before the actual selected fields.
    write(latest, json.dumps({
        "assets": [
            {"name": "unrelated", "tag_name": "v99.99.99", "draft": True},
            {"name": "bit-release-v1.txt", "state": "uploaded", "digest": None},
        ],
        "body": "ignore escaped \": { braces, slashes \\ and Cyrillic текст }",
        "tag_name": tag, "draft": False, "prerelease": False,
    }).encode())
    write(commit, json.dumps({"commit": {"sha": "3" * 40}, "sha": sha}).encode())
    for name in INPUTS:
        contents = (ROOT / name).read_bytes()
        if name == "release.bit":
            contents = f'fn number() {{ return "{version}"; }}\n'.encode()
        write(raw / name, contents)

    tree = work / ("build-" + tag)
    shutil.copytree(raw, tree)
    (tree / "version.bit").write_text(f"fn build() {{\n    return '{sha}';\n}}\n")
    binary.parent.mkdir(parents=True)
    result = subprocess.run(
        [str(ROOT / "bootstrap" / native_seed_name()), "build", "bitc.bit", "-o", str(binary)],
        cwd=tree, env=dict(os.environ, BIT_NO_UPDATE_CHECK="1", BIT_LINKER="own"),
        capture_output=True, text=True, timeout=600,
    )
    assert result.returncode == 0, (result.stdout, result.stderr)
    build = binary.read_bytes()
    checksums = {target: digest(target.encode()) for target in TARGETS}
    checksums[native] = digest(build)
    write(manifest, (
        f"bit-release-v1\ntag {tag}\ncommit {sha}\nsources {digest(b'sources archive')}\n" +
        "".join(f"{target} {check}\n" for target, check in checksums.items()) +
        "".join(f"source {digest((raw / name).read_bytes())} {name}\n" for name in INPUTS)
    ).encode())
    set_manifest_digest(latest, manifest)
    return fixture, latest, commit, manifest, binary, raw


def main():
    arch = platform.machine()
    if sys.platform == "darwin" and arch in ("arm64", "x86_64"):
        native = "macos-" + arch
    elif sys.platform == "linux" and arch == "x86_64":
        native = "linux-x86_64"
    else:
        print("stable install test skipped: need macOS or x86-64 glibc Linux")
        return

    with tempfile.TemporaryDirectory(prefix="bit stable install ") as directory:
        work = Path(directory)
        home = work / "clean home"
        home.mkdir()
        state = home / ".bit"
        installed = state / "bin/bitc"
        old = state / "bin/bitc.old"
        sha_a, sha_b = "a" * 40, "b" * 40
        sources_a = state / "compiler-sources" / sha_a
        sources_b = state / "compiler-sources" / sha_b
        first = make_fixture(work, sha_a, "0.1.9", native)
        second = make_fixture(work, sha_b, "0.1.10", native)
        fixture, latest, commit, manifest, binary, raw = second
        empty = work / "no release endpoint"
        empty.mkdir()
        base = {
            "HOME": str(home), "PATH": BASE_PATH, "TMPDIR": directory,
            "BIT_NO_MODIFY_PATH": "1", "BIT_NO_UPDATE_CHECK": "1",
        }

        def run(*command, env=None, ok=True):
            result = subprocess.run(
                [str(arg) for arg in command], cwd=work, env=dict(base, **(env or {})),
                capture_output=True, text=True, timeout=600,
            )
            output = result.stdout + result.stderr
            assert (result.returncode == 0) == ok, (command, result.returncode, output)
            return output

        def install(selected, *, ok=True, msg=None, extra=None):
            env = dict(BIT_RELEASE_FIXTURE=str(selected), **(extra or {}))
            output = run("sh", ROOT / "install.sh", env=env, ok=ok)
            if msg is not None:
                assert msg in output, output
            assert not list(state.glob(".install.*"))
            return output

        install(empty, ok=False, msg="no published stable GitHub Release")
        assert not installed.exists()

        # Exercise the default URL route without relying on a live release or
        # the timing of GitHub. Refusing /latest must not query any other URL.
        no_network = work / "no network"
        no_network.mkdir()
        requests = work / "requests"
        curl = no_network / "curl"
        curl.write_text(
            "#!/bin/sh\n"
            'printf "%s\\n" "$@" >> "$REQUEST_LOG"\n'
            "exit 22\n"
        )
        curl.chmod(0o755)
        output = run("sh", ROOT / "install.sh", ok=False, env={
            "PATH": str(no_network) + os.pathsep + BASE_PATH, "REQUEST_LOG": str(requests),
        })
        assert "no published stable GitHub Release" in output
        calls = requests.read_text().splitlines()
        assert [x for x in calls if x.startswith("https://")] == [
            "https://api.github.com/repos/H1layd/Bit-lang/releases/latest",
        ]
        for option in ("--proto", "--proto-redir"):
            assert calls[calls.index(option) + 1] == "=https"
        assert not installed.exists() and not list(state.glob(".install.*"))
        install(first[0], msg="installed")
        original = installed.read_bytes()
        assert original == first[4].read_bytes()
        assert sha_a in run(installed, "--version", "--verbose")
        assert run(installed, "plus").strip() == "no plugins"
        assert {p.relative_to(sources_a).as_posix() for p in sources_a.rglob("*.bit")} == set(INPUTS)
        assert not (sources_a / "bootstrap").exists()
        sample = work / "hello.bit"
        sample.write_text('host { print("release smoke"); }\n')
        native_exe = work / "hello"
        run(installed, "build", sample, "-o", native_exe)
        assert run(native_exe).strip() == "release smoke"

        shutil.rmtree(sources_a)
        install(first[0], msg="restored compiler sources")
        assert installed.read_bytes() == original and not old.exists()
        assert f"'{sha_a}'" in (sources_a / "version.bit").read_text()
        install(first[0], msg="already installed")

        missing_input = sources_a / "official/ui.bit"
        saved_input = missing_input.read_bytes()
        missing_input.unlink()
        install(first[0], ok=False, msg="are incomplete: official/ui.bit")
        assert not missing_input.exists(), "replaced part of an existing snapshot"
        assert installed.read_bytes() == original and not old.exists()
        missing_input.write_bytes(saved_input)
        install(first[0], msg="already installed")

        old.write_bytes(b"previous rollback content")
        for changed, transform, diagnostic in [
            (latest, lambda x: x.replace(b'"draft": false', b'"draft": true'), "draft or prerelease"),
            (latest, lambda x: x.replace(b'"prerelease": false', b'"prerelease": true'), "draft or prerelease"),
            (latest, lambda x: x.replace(b'"v0.1.10"', b'"main"'), "invalid stable release tag"),
            (latest, lambda x: x.replace(b'"v0.1.10"', b'"v0.1.10-rc.1"'), "invalid stable release tag"),
            (latest, lambda x: x.replace(b'"v0.1.10"', b'"v0.1.1000000000"'), "invalid stable release tag"),
            (latest, lambda x: x[:-1] + b', "draft": false}', "unexpected GitHub release metadata"),
            (latest, lambda x: x + b'{}', "unexpected GitHub release metadata"),
            (latest, lambda x: x.replace(b'"uploaded"', b'"starter"'), "missing an uploaded manifest"),
            (latest, lambda x: x.replace(b'sha256:', b'sha512:'), "missing an uploaded manifest"),
            (latest, lambda x: x.replace(digest(manifest.read_bytes()).encode(), b"d" * 64), "checksum mismatch for the stable release manifest"),
            (commit, lambda x: x.replace(sha_b.encode(), b"c" * 40), "commit does not match"),
            (manifest, lambda x: x.replace(b"tag v0.1.10", b"tag v0.1.9"), "manifest tag does not match"),
            (manifest, lambda x: x + x.splitlines()[-1] + b"\n", "duplicate compiler input"),
            (manifest, lambda x: x.replace(b" official/ui.bit", b" Official/ui.bit"), "invalid compiler input"),
            (manifest, lambda x: x.replace(b" official/ui.bit", b" official/con.bit"), "invalid compiler input"),
            (manifest, lambda x: x.rstrip(b"\n"), "unterminated release manifest"),
            (manifest, lambda x: b"\n".join(l for l in x.split(b"\n") if not l.endswith(b" official/ui.bit")), "missing compiler input"),
            (raw / "version.bit", lambda x: x + b"\n# changed\n", "checksum mismatch for compiler input"),
            (binary, lambda x: x + b"\0", "checksum mismatch for the stable release binary"),
        ]:
            contents = changed.read_bytes()
            updated = transform(contents)
            assert updated != contents, changed
            previous_latest = latest.read_bytes()
            changed.write_bytes(updated)
            if changed == manifest:
                set_manifest_digest(latest, manifest)
            try:
                install(fixture, ok=False, msg=diagnostic)
                assert installed.read_bytes() == original
                assert old.read_bytes() == b"previous rollback content"
                assert not sources_b.exists()
            finally:
                changed.write_bytes(contents)
                if changed == manifest:
                    latest.write_bytes(previous_latest)

        # A correctly hashed, wrong-format release asset must not be executed.
        content = binary.read_bytes()
        old_manifest = manifest.read_bytes()
        previous_latest = latest.read_bytes()
        binary.write_bytes(b"not an executable")
        manifest.write_bytes(old_manifest.replace(digest(content).encode(), digest(binary.read_bytes()).encode()))
        set_manifest_digest(latest, manifest)
        try:
            install(fixture, ok=False, msg="the stable release binary is not native")
            assert installed.read_bytes() == original and not sources_b.exists()
        finally:
            binary.write_bytes(content)
            manifest.write_bytes(old_manifest)
            latest.write_bytes(previous_latest)

        # A native, correctly hashed executable with the wrong embedded target
        # must also fail the post-download version probe without activating.
        source = work / "wrong-target.bit"
        candidate = work / "wrong-target"
        source.write_text(
            f'host {{ print("bitc 0.1.10"); print("Build: {sha_b}"); '
            'print("Target: arm64-windows"); }\n'
        )
        run(installed, "build", source, "-o", candidate)
        probe = candidate.read_bytes()
        binary.write_bytes(probe)
        manifest.write_bytes(old_manifest.replace(digest(content).encode(), digest(probe).encode()))
        set_manifest_digest(latest, manifest)
        try:
            install(fixture, ok=False, msg="does not report the expected release, build and target")
            assert installed.read_bytes() == original and not sources_b.exists()
        finally:
            binary.write_bytes(content)
            manifest.write_bytes(old_manifest)
            latest.write_bytes(previous_latest)

        # Fail at the final activation rename after sources were staged/published:
        # the previous executable, backup and persistent snapshot should not change.
        wrappers = work / "wrapper"
        wrappers.mkdir()
        mv = wrappers / "mv"
        mv.write_text(
            "#!/bin/sh\ncase \"$2\" in */bitc.new) exit 1 ;; esac\n"
            f'exec "{shutil.which("mv")}" "$@"\n'
        )
        mv.chmod(0o755)
        install(fixture, ok=False, msg="previous executable is unchanged",
                extra={"PATH": str(wrappers) + os.pathsep + BASE_PATH})
        assert installed.read_bytes() == original
        assert old.read_bytes() == b"previous rollback content"
        assert not sources_b.exists()

        # Backups must be recoverable even if final bitc.old placement fails.
        mv.write_text(
            "#!/bin/sh\ncase \"$3\" in */bitc.old) exit 1 ;; esac\n"
            f'exec "{shutil.which("mv")}" "$@"\n'
        )
        install(fixture, ok=False, msg="restored the previous executable",
                extra={"PATH": str(wrappers) + os.pathsep + BASE_PATH})
        assert installed.read_bytes() == original
        assert old.read_bytes() == b"previous rollback content"
        assert not sources_b.exists()

        install(fixture, msg="installed")
        assert installed.read_bytes() == content and old.read_bytes() == original
        assert sha_b in run(installed, "--version", "--verbose")
        assert "plugin ui installed" in run(installed, "plus", "ui", "--yes")
        with_ui = installed.read_bytes()
        install(fixture, msg="already installed")
        assert installed.read_bytes() == with_ui
        assert run(installed, "plus").startswith("ui ")
        install(first[0], ok=False, msg="the installed compiler has plugins")
        assert installed.read_bytes() == with_ui
        assert old.read_bytes() == content
        print("stable install: native compile, precise metadata, checksum/target failures, rollback, restore and plus ui passed")


if __name__ == "__main__":
    main()

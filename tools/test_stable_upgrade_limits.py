#!/usr/bin/env python3
"""Exercise stable-upgrade policy and recovery on normal local release fixtures."""

import argparse
import json
import re
import sys
import tempfile
from pathlib import Path

from package_release import PAYLOAD_LIMIT
from test_stable_upgrade import (
    ROOT, SOURCE_PATHS, Release, env_for, execute, host_target, install_copy, require, sha256,
)


def test(compiler):
    target = host_target()
    suffix = ".exe" if sys.platform == "win32" else ""
    version = re.search(r'return "([0-9.]+)"', (ROOT / "release.bit").read_text())[1]
    with tempfile.TemporaryDirectory(prefix="Bit release limits ") as name:
        base = Path(name).resolve()
        work = base / "empty project"
        work.mkdir()
        release = Release(base / "fixture", "v" + version, "b" * 40, target)
        env = env_for(base / "isolated user", release.base)
        installed = install_copy(compiler, env, suffix)
        original = sha256(installed)
        home = Path(env["BIT_HOME"])
        snapshot = home / "compiler-sources" / release.commit
        backup = installed.with_name("bitc.old" + suffix)
        release.build_probe(compiler, env, work)
        release.seal()

        def refused(expected, *arguments):
            execute([compiler, "upgrade", *arguments], env, work, ok=False, contains=expected)
            require(sha256(installed) == original, "a refused download changed the compiler")
            require(not backup.exists() and not snapshot.exists(), "a refused download published an install")
            require(not list((home / "lang").glob("build-*")), "a refused download left a stage")
            require(not installed.with_name("bitc.new" + suffix).exists(), "left a staged executable")

        latest = release.latest.read_bytes()
        release.metadata(body="ordinary release notes " + "x" * (1024 * 1024))
        refused("metadata is too large", "--check")
        release.latest.write_bytes(latest)
        resolved = release.resolved.read_bytes()
        release.resolved.write_text(json.dumps({"sha": release.commit, "description": "x" * (1024 * 1024)}),
                                    encoding="ascii")
        refused("metadata is too large", "--check")
        release.resolved.write_bytes(resolved)

        manifest = release.manifest.read_bytes()
        release.manifest.write_bytes(manifest + b"\n" * 65536)
        release.metadata()
        refused("size", "--check")
        release.manifest.write_bytes(manifest)
        release.metadata()

        image = release.image.read_bytes()
        with release.image.open("r+b") as output:
            output.truncate(PAYLOAD_LIMIT + 1)
        release.seal()
        refused("size", "--force")
        release.image.write_bytes(image)
        release.seal()

        # Each ordinary source is under the limit; the total exceeds it, before
        # any source is compiled. Keep both local fixture files reversible.
        a, b = [release.sources / p for p in SOURCE_PATHS[:2]]
        originals = (a.read_bytes(), b.read_bytes())
        for path, data in zip((a, b), originals):
            path.write_bytes(data + b"\n#" + b" " * (PAYLOAD_LIMIT // 2))
        release.seal()
        refused("size", "--force")
        for path, data in zip((a, b), originals):
            path.write_bytes(data)
        release.seal()

        # The same install and release now succeed. This also proves a failure
        # inside the transaction did not strand the install-wide lock.
        execute([compiler, "upgrade", "--force"], env, work, contains=f"bitc is now {release.tag}")
        execute([installed, "--version", "--verbose"], env, work, contains=f"Build: {release.commit}")
        require(sha256(backup) == original, "successful retry lost the last working compiler")
        require((snapshot / "official" / "ui.bit").is_file(), "successful retry did not publish its sources")
        require(not list((home / "lang").glob("build-*")), "successful retry left a stage")

    print(f"{target}: metadata, manifest, native image and aggregate source limits leave the old "
          "install unchanged; clean retry released the home and kept the exact backup")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compiler", type=Path, default=ROOT / ("bitc.exe" if sys.platform == "win32" else "bitc"))
    test(parser.parse_args().compiler.resolve())

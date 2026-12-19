#!/usr/bin/env python3
"""Run the binary from the exact published-format candidate archive, not the checkout."""

import argparse
import hashlib
import shutil
import sys
import tempfile
from pathlib import Path

from test_package_release import check_archives, check_package
from test_stable_upgrade import Release, env_for, execute, host_target, require


def smoke(directory, expected_target):
    target = host_target()
    require(target == expected_target, f"native release runner is {target}, not {expected_target}")
    commit, version, sources = check_package(directory)
    windows = sys.platform == "win32"
    suffix = ".exe" if windows else ""
    binary_name = "bitc" + suffix
    archive = directory / f"bitc-{version}-{target}{'.zip' if windows else '.tar.gz'}"
    # check_archives examines the exact names/modes; only materialize the one known member.
    archived = check_archives(archive, [binary_name, "LICENSE", "README.txt"], Path(binary_name))
    with tempfile.TemporaryDirectory(prefix="Bit archive native ") as tmp:
        base = Path(tmp).resolve()
        work = base / "empty project"
        work.mkdir()
        standalone = base / binary_name
        standalone.write_bytes(archived)
        standalone.chmod(0o755)
        release = Release(base / "fixture", "v" + version, commit, target)
        # A Windows Git checkout may have CRLF; the released source bytes come from Git blobs.
        for path, data in sources.items():
            (release.sources / path).write_bytes(data)
        shutil.copyfile(directory / release.image.name, release.image)
        # Reuse the production manifest; do not generate a different release to smoke.
        shutil.copyfile(directory / release.manifest.name, release.manifest)
        release.metadata()
        profile = base / "new profile with spaces" / "nested user"
        env = env_for(profile, release.base)
        report = execute([standalone, "--version", "--verbose"], env, work, contains=f"Build: {commit}")
        osname, arch = target.split("-", 1)
        require(f"Target: {arch}-{osname}" in report and f"bitc {version}" in report, report)
        src = work / "small example.bit"
        src.write_text("host { print(42); }\n", encoding="ascii")
        program = work / ("small example" + suffix)
        execute([standalone, "build", src, "-o", program], env, work)
        require(execute([program], env, work).strip() == "42", "unpacked compiler emitted a wrong result")

        home = Path(env["BIT_HOME"])
        installed = home / "bin" / binary_name
        snapshot = home / "compiler-sources" / commit
        require(not profile.parent.exists(), "archive upgrade fixture is not a fresh nested home")
        execute([standalone, "upgrade", "--check"], env, work, contains="not fully installed")
        require(not profile.parent.exists(), "check-only created the nested home")
        # A failed pre-transaction checksum check must not install a compiler or sources.
        exact_manifest = release.manifest.read_bytes()
        release.manifest.write_bytes(exact_manifest + b"\n")
        execute([standalone, "upgrade", "--force"], env, work, ok=False, contains="release checksum mismatch")
        require((home / ".upgrade.lock").is_file(), "updater did not create its nested home and lock")
        require(not installed.exists() and not snapshot.exists(), "failed upgrade activated an install")
        require(standalone.read_bytes() == archived, "upgrade modified the unpacked executable")
        release.manifest.write_bytes(exact_manifest)
        execute([standalone, "upgrade", "--force"], env, work, contains=f"bitc is now v{version}")
        require(installed.is_file(), f"missing installed compiler: {installed}")
        for path, data in sources.items():
            if path != "version.bit":
                require((snapshot / path).read_bytes() == data, f"source does not match release asset: {path}")
        require(commit in (snapshot / "version.bit").read_text(encoding="ascii"), "wrong source stamp")
        execute([installed, "--version", "--verbose"], env, work, contains=f"Build: {commit}")
        env.pop("BIT_RELEASE_FIXTURE")
        # No checkout, PATH or release fixture can satisfy this offline plugin lookup.
        execute([installed, "plus", "--diff", "ui"], env, work, contains="plugin ui: module")
        execute([installed, "build", src, "-o", program], env, work)
        require(execute([program], env, work).strip() == "42", "installed compiler emitted a wrong result")
        digest = hashlib.sha256(archive.read_bytes()).hexdigest()
    print(f"{target}: ran unpacked v{version} @ {commit}, archive {digest}; "
          "matching sources, failed checksum rollback and offline plugin source checked")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--packages", required=True, type=Path)
    parser.add_argument("--target", required=True)
    args = parser.parse_args()
    smoke(args.packages.resolve(), args.target)

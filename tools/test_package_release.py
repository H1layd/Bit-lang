#!/usr/bin/env python3
"""Check exact release asset consistency and reproducibility."""

import argparse
import json
import os
import platform
import shutil
import subprocess
import tarfile
import tempfile
import zipfile
from pathlib import Path

from package_release import (
    RELEASE_MANIFEST, ROOT, SOURCE_ARCHIVE, SOURCE_LIST, TARGETS,
    TrackedTree, git, release_version, require_empty_output, sha256, source_inputs, write_tar_gz, write_zip,
)


def require(condition, message):
    if not condition:
        raise AssertionError(message)


def digest(path):
    return sha256(path.read_bytes())


def check_archives(output, expected_files, binary):
    if output.suffix == ".zip":
        with zipfile.ZipFile(output) as archive:
            require(archive.namelist() == expected_files, f"unexpected paths in {output.name}")
            for info in archive.infolist():
                require(info.date_time == (1980, 1, 1, 0, 0, 0), f"non-fixed time: {info}")
            require(
                archive.getinfo(binary.name).external_attr >> 16 == 0o100755,
                "binary is not executable in ZIP metadata",
            )
            return archive.read(binary.name)
    with tarfile.open(output, "r:gz") as archive:
        require(archive.getnames() == expected_files, f"unexpected paths in {output.name}")
        require(all(member.isfile() and member.mtime == 0 for member in archive), output.name)
        require(archive.getmember(binary.name).mode == 0o755, "binary is not executable")
        return archive.extractfile(binary.name).read()


def check_package(directory):
    commit = git(ROOT, "rev-parse", "HEAD").decode("ascii").strip()
    tree = TrackedTree(ROOT, commit)
    version = release_version(tree)
    source_list, sources = source_inputs(tree)
    manifest = (directory / RELEASE_MANIFEST).read_bytes()
    require(manifest.endswith(b"\n") and b"\r" not in manifest, "manifest must have LF lines")
    rows = manifest.decode("ascii").splitlines()
    require(
        rows[:3] == ["bit-release-v1", f"tag v{version}", f"commit {commit}"],
        "wrong release identity",
    )
    source_archive = directory / SOURCE_ARCHIVE
    require(rows[3] == f"sources {digest(source_archive)}", "wrong source archive hash")
    with tarfile.open(source_archive, "r:gz") as archived:
        require(archived.getnames() == [SOURCE_LIST, *sources], "source list mismatch")
        require(all(info.isfile() and info.mtime == 0 for info in archived), "source metadata")
        require(archived.extractfile(SOURCE_LIST).read() == source_list, SOURCE_LIST)
        for path, data in sources.items():
            require(archived.extractfile(path).read() == data, f"wrong source bytes in {path}")
    for index, (platform, arch) in enumerate(TARGETS, 4):
        target = f"{platform}-{arch}"
        exe = ".exe" if platform == "windows" else ""
        binary = Path("bitc" + exe)
        suffix = ".zip" if exe else ".tar.gz"
        raw = directory / f"bitc-{target}{exe}"
        wrapped = directory / f"bitc-{version}-{target}{suffix}"
        require(rows[index] == f"{target} {digest(raw)}", f"wrong compiler hash for {target}")
        require(
            check_archives(wrapped, [binary.name, "LICENSE", "README.txt"], binary)
            == raw.read_bytes(),
            f"wrapped compiler differs from raw asset: {target}",
        )
        if exe:
            with zipfile.ZipFile(wrapped) as archive:
                readme = archive.read("README.txt").decode("ascii")
        else:
            with tarfile.open(wrapped, "r:gz") as archive:
                readme = archive.extractfile("README.txt").read().decode("ascii")
        installer_hint = "bitc.exe upgrade --force" if exe else "install.sh"
        require(
            f"Source: {commit}\n" in readme
            and "does not include sources for bitc plus" in readme
            and f"{installer_hint} selects the current stable release, not this archive's commit."
            in readme,
            f"archive instructions do not distinguish stable selection from archive identity: {target}",
        )
    require(
        rows[4 + len(TARGETS):] == [f"source {sha256(data)} {path}" for path, data in sources.items()],
        "manifest does not pin the exact raw source tree",
    )

    machine = json.loads((directory / "manifest.json").read_text(encoding="ascii"))
    require(machine["version"] == version and machine["source_commit"] == commit, "JSON identity")
    records = machine["artifacts"]
    require(len(records) == 11, "expected 4 archive + 4 raw + source archive + installer + manifest")
    require((directory / "install.sh").read_bytes() == tree.read("install.sh"), "installer not pinned")
    checksums = []
    for record in records:
        name = record["file"]
        require("/" not in name and "\\" not in name, "asset name must be flat")
        path = directory / name
        require(path.stat().st_size == record["bytes"], f"wrong asset length: {name}")
        require(digest(path) == record["sha256"], f"wrong asset digest: {name}")
        checksums.append(f'{record["sha256"]}  {name}\n')
    require({p.name for p in directory.iterdir()} ==
            {r['file'] for r in records} | {'SHA256SUMS', 'manifest.json'},
            "extra or missing files in release output")
    require(RELEASE_MANIFEST in {r["file"] for r in records}, "release manifest not in checksums")
    require((directory / "SHA256SUMS").read_text(encoding="ascii") == "".join(checksums), "SHA256SUMS")
    return commit, version, sources


def smoke_native_installer(directory, commit, version, sources):
    host = {"Darwin": "macos", "Linux": "linux"}.get(platform.system())
    arch = platform.machine()
    require((host, arch) in TARGETS, "installer smoke needs a supported POSIX host")
    target = f"{host}-{arch}"
    tag = f"v{version}"
    with tempfile.TemporaryDirectory(prefix="bit published release fixture ") as temp:
        work = Path(temp)
        home = work / "home"
        home.mkdir()
        fixture = work / "github"
        (fixture / "releases").mkdir(parents=True)
        (fixture / "commits").mkdir()
        (fixture / f"commits/{tag}.json").write_text(json.dumps({"sha": commit}), encoding="ascii")
        asset_data = {"name": RELEASE_MANIFEST, "state": "uploaded",
                      "digest": "sha256:" + digest(directory / RELEASE_MANIFEST)}
        latest = {"tag_name": tag, "draft": False, "prerelease": False, "assets": [asset_data]}
        (fixture / "releases/latest.json").write_text(json.dumps(latest), encoding="ascii")
        assets = fixture / f"assets/{tag}"
        assets.mkdir(parents=True)
        for name in (RELEASE_MANIFEST, f"bitc-{target}"):
            shutil.copyfile(directory / name, assets / name)
        for name, data in sources.items():
            path = fixture / f"raw/{commit}/{name}"
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)
        bit_home = home / ".bit"
        env = dict(os.environ, HOME=str(home), BIT_HOME=str(bit_home),
                   BIT_RELEASE_FIXTURE=str(fixture), BIT_NO_MODIFY_PATH="1",
                   BIT_NO_UPDATE_CHECK="1", BIT_LINKER="own")
        for name in ("BIT_SOURCE", "BIT_UPGRADE_SOURCE", "BIT_RELEASE_SOURCE"):
            env.pop(name, None)

        def run(*args, isolated=False):
            settings = dict(env, PATH="") if isolated else env
            result = subprocess.run([str(x) for x in args], cwd=work, env=settings,
                                    capture_output=True, text=True, timeout=180)
            require(result.returncode == 0, (args, result.stdout, result.stderr))
            return result.stdout

        require("installed" in run("sh", directory / "install.sh"), "installer didn't activate compiler")
        compiler = bit_home / "bin/bitc"
        original = directory / f"bitc-{target}"
        require(digest(compiler) == digest(original), "installed binary not from release")
        require(f"Build: {commit}" in run(compiler, "--version", "--verbose", isolated=True),
                "installed compiler has wrong stamped build")
        require((bit_home / "compiler-sources" / commit / "official/ui.bit").read_bytes() ==
                sources["official/ui.bit"], "installed compiler is missing its UI source")
        require("plugin ui: module" in run(compiler, "plus", "--diff", "ui", isolated=True),
                "packaged compiler cannot resolve official UI without BIT_SOURCE")
        source = work / "smoke.bit"
        source.write_text("host { print(42); }\n", encoding="ascii")
        program = work / "smoke"
        run(compiler, "build", source, "-o", program, isolated=True)
        require(run(program, isolated=True).strip() == "42", "installed compiler output mismatch")
    print(f"release packaging: exact installer assets passed a native {target} smoke")


def check_reproducibility_primitives():
    files = {"bitc": (b"example binary", 0o755), "README.txt": (b"readme\n", 0o644)}
    with tempfile.TemporaryDirectory() as temp:
        directory = Path(temp)
        for writer, suffix in ((write_tar_gz, ".tar.gz"), (write_zip, ".zip")):
            first, second = directory / ("a" + suffix), directory / ("b" + suffix)
            writer(first, files)
            writer(second, files)
            require(first.read_bytes() == second.read_bytes(), f"timestamps or names leaked: {suffix}")


def check_source_validation():
    class SourceFixture:
        def __init__(self, rows):
            self.rows = rows

        def read(self, path):
            if path == SOURCE_LIST:
                return ("bit-sources-v1\n" + "\n".join(self.rows) + "\n").encode("ascii")
            return path.encode("ascii")

    valid = ["bitc.bit", "version.bit", "release.bit", "plugins.bit", "official/ui.bit", "backend/file.bit"]
    _, good = source_inputs(SourceFixture(valid))
    require(list(good) == valid, "manifest order changed")
    for rows in (
        valid[1:],
        valid + ["../outside.bit"],
        valid + ["backend/../outside.bit"],
        valid + ["/outside.bit"],
        valid + ["backend//alias.bit"],
        valid + ["backend/UPPER.bit"],
        valid + ["backend/nul.bit"],
        valid + ["com1/alias.bit"],
        valid + ["backend/trailing.dot.bit"],
        valid + ["backend\\alias.bit"],
        valid + ["backend/ambiguous name.bit"],
        valid + ["backend/file.bit"],
        valid + ["backend/file.c"],
    ):
        try:
            source_inputs(SourceFixture(rows))
        except ValueError:
            continue
        raise AssertionError(f"accepted invalid release source list: {rows}")

    with tempfile.TemporaryDirectory() as temp:
        directory = Path(temp)
        git(directory, "init", "-q")
        (directory / "file.bit").write_bytes(b"committed")
        (directory / "link.bit").symlink_to("file.bit")
        git(directory, "add", "file.bit", "link.bit")
        git(directory, "-c", "user.name=Bit-lang Project", "-c", "user.email=bit-lang@users.noreply.github.com",
            "commit", "-qm", "Package fixture")
        commit = git(directory, "rev-parse", "HEAD").decode("ascii").strip()
        (directory / "file.bit").write_bytes(b"working copy")
        (directory / "local.bit").write_bytes(b"untracked")
        tree = TrackedTree(directory, commit)
        require(tree.read("file.bit") == b"committed", "read uncommitted source bytes")
        for path in ("local.bit", "link.bit"):
            try:
                tree.read(path)
            except ValueError:
                continue
            raise AssertionError(f"accepted untracked or non-file source: {path}")


def check_fresh_output():
    with tempfile.TemporaryDirectory() as temp:
        output = Path(temp, "release")
        require_empty_output(output)
        output.mkdir()
        require_empty_output(output)
        old = output / "bitc-0.1.9-linux-x86_64.tar.gz"
        old.write_bytes(b"old release")
        try:
            require_empty_output(output)
        except ValueError:
            require(old.read_bytes() == b"old release", "previous output was modified")
        else:
            raise AssertionError("accepted a stale release directory")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--packages", type=Path, help="directory produced by package_release.py")
    parser.add_argument("--smoke-installer", action="store_true", help="install exact assets on the native POSIX host from a release fixture")
    parser.add_argument("--compare", type=Path, help="second independently built package directory")
    args = parser.parse_args()
    check_source_validation()
    check_fresh_output()
    check_reproducibility_primitives()
    if args.packages:
        commit, version, sources = check_package(args.packages)
        print(f"release packaging: v{version}, {commit}, four targets and {len(sources)} pinned files")
    if args.smoke_installer:
        require(args.packages is not None, "--smoke-installer requires --packages")
        smoke_native_installer(args.packages.resolve(), commit, version, sources)
    if args.compare:
        require(args.packages is not None, "--compare requires --packages")
        check_package(args.compare)
        first = {p.name: digest(p) for p in args.packages.iterdir()}
        second = {p.name: digest(p) for p in args.compare.iterdir()}
        require(first == second, "independent builds differed")
        print(f"release packaging: {len(first)} assets reproduced byte for byte")
    print("release packaging: source validation and deterministic archive metadata passed")


if __name__ == "__main__":
    main()

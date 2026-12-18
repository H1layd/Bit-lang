#!/usr/bin/env python3
"""Build native release archives and stable-upgrade assets from a clean Git revision."""

import argparse
import gzip
import hashlib
import io
import json
import os
import re
import subprocess
import tarfile
import tempfile
import zipfile
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent
TARGETS = (
    ("macos", "arm64"),
    ("macos", "x86_64"),
    ("linux", "x86_64"),
    ("windows", "x86_64"),
)
SOURCE_LIST = "bootstrap/sources.txt"
REQUIRED_SOURCES = {"bitc.bit", "version.bit", "release.bit", "plugins.bit", "official/ui.bit"}
SOURCE_ARCHIVE = "bit-sources.tar.gz"
RELEASE_MANIFEST = "bit-release-v1.txt"
VERSION_PART = r"(?:0|[1-9][0-9]{0,8})"
STABLE_VERSION = r"\.".join([VERSION_PART] * 3)
SOURCE_PATH = re.compile(r"[a-z0-9_-]+(?:/[a-z0-9_-]+)*\.bit")
WINDOWS_DEVICE = re.compile(r"(?:con|prn|aux|nul|com[0-9]|lpt[0-9])")
PAYLOAD_LIMIT = 16 * 1024 * 1024


def git(root, *args):
    return subprocess.check_output(["git", *args], cwd=root)


class TrackedTree:
    """Read package inputs from the selected commit, never from untracked files."""

    def __init__(self, root, sha):
        self.root = root
        self.entries = {}
        for record in git(root, "ls-tree", "-r", "-z", sha).split(b"\0"):
            if record:
                metadata, path = record.split(b"\t", 1)
                mode, kind, oid = metadata.split()
                self.entries[path] = mode, kind, oid.decode("ascii")

    def read(self, path):
        entry = self.entries.get(path.encode("ascii"))
        if not entry or entry[0] not in {b"100644", b"100755"} or entry[1] != b"blob":
            raise ValueError(f"{path} is not a regular tracked file in the release commit")
        return git(self.root, "cat-file", "blob", entry[2])


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def release_version(tree):
    text = tree.read("release.bit").decode("utf-8")
    match = re.search(r'\breturn\s+"(' + STABLE_VERSION + r')"\s*;', text)
    if not match:
        raise ValueError("release.bit must declare a stable version X.Y.Z")
    return match[1]


def source_inputs(tree):
    manifest = tree.read(SOURCE_LIST)
    rows = manifest.decode("ascii").splitlines()
    if not rows or rows[0] != "bit-sources-v1":
        raise ValueError(f"{SOURCE_LIST} must start with bit-sources-v1")
    sources = {}
    total = 0
    for raw in rows[1:]:
        path = raw.strip()
        if not path or path.startswith("#"):
            continue
        if (len(path) > 160 or not SOURCE_PATH.fullmatch(path) or
                any(WINDOWS_DEVICE.fullmatch(part) for part in path[:-4].split("/"))):
            raise ValueError(f"invalid compiler source path: {path!r}")
        if path in sources or len(sources) >= 256:
            raise ValueError(f"duplicate or excessive compiler source entry: {path!r}")
        data = tree.read(path)
        total += len(data)
        if not data or total > PAYLOAD_LIMIT:
            raise ValueError(f"empty or excessive compiler source entry: {path!r}")
        sources[path] = data
    if not REQUIRED_SOURCES.issubset(sources):
        missing = sorted(REQUIRED_SOURCES - sources.keys())
        raise ValueError(f"{SOURCE_LIST} is missing: {', '.join(missing)}")
    return manifest, sources


def write_tar_gz(archive, files):
    with (
        archive.open("wb") as stream,
        gzip.GzipFile(filename="", mode="wb", fileobj=stream, mtime=0) as compressed,
        tarfile.open(fileobj=compressed, mode="w") as tar,
    ):
        for path, (data, permissions) in files.items():
            info = tarfile.TarInfo(path)
            info.size = len(data)
            info.mode = permissions
            tar.addfile(info, io.BytesIO(data))


def write_zip(archive, files):
    with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED) as zipped:
        for path, (data, permissions) in files.items():
            info = zipfile.ZipInfo(path, (1980, 1, 1, 0, 0, 0))
            info.compress_type = zipfile.ZIP_DEFLATED
            info.create_system = 3  # Store POSIX modes consistently on all build hosts.
            info.external_attr = (0o100000 | permissions) << 16
            zipped.writestr(info, data)


def stable_manifest(tag, commit, archive_hash, platform_hashes, sources):
    rows = ["bit-release-v1", f"tag {tag}", f"commit {commit}", f"sources {archive_hash}"]
    for platform, arch in TARGETS:
        target = f"{platform}-{arch}"
        rows.append(f"{target} {platform_hashes[target]}")
    for path, data in sources.items():
        rows.append(f"source {sha256(data)} {path}")
    return ("\n".join(rows) + "\n").encode("ascii")


def require_empty_output(output):
    if output.is_symlink() or (output.exists() and (not output.is_dir() or any(output.iterdir()))):
        raise ValueError(f"release output must be a new or empty directory: {output}")


def build_package(root, compiler, output, requested_tag=None):
    subprocess.run(
        ["git", "diff", "--exit-code", "HEAD", "--"],
        cwd=root,
        check=True,
        stdout=subprocess.PIPE,
    )
    commit = git(root, "rev-parse", "HEAD").decode("ascii").strip()
    if not re.fullmatch(r"[a-f0-9]{40}", commit):
        raise ValueError("expected a full SHA-1 Git commit for release packaging")
    tracked = TrackedTree(root, commit)
    version = release_version(tracked)
    tag = f"v{version}"
    if requested_tag is not None and requested_tag != tag:
        raise ValueError(f"release tag must match release.bit: expected {tag}")
    source_list, sources = source_inputs(tracked)
    license_text = tracked.read("LICENSE")
    installer = tracked.read("install.sh")
    require_empty_output(output)
    output = output.resolve()
    compiler = compiler.resolve()
    output.parent.mkdir(parents=True, exist_ok=True)
    env = dict(os.environ, BIT_LINKER="own", BIT_NO_UPDATE_CHECK="1")
    records = []

    with tempfile.TemporaryDirectory(prefix=".bit-release-", dir=output.parent) as tmp:
        stage = Path(tmp)
        tree = stage / "compiler"
        tree.mkdir()
        assets = stage / "assets"
        assets.mkdir()
        for name, data in sources.items():
            path = tree / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)
        # Match the exact source stamp produced by install.sh and bitc upgrade.
        (tree / "version.bit").write_bytes(
            f"fn build() {{\n    return '{commit}';\n}}\n".encode("ascii")
        )

        def record(name, data=None):
            path = assets / name
            if data is None:
                data = path.read_bytes()
            digest = sha256(data)
            records.append({"file": name, "sha256": digest, "bytes": len(data)})
            return digest

        platform_hashes = {}
        for osname, arch in TARGETS:
            windows = osname == "windows"
            binary = tree / ("bitc.exe" if windows else "bitc")
            binary.unlink(missing_ok=True)
            subprocess.run(
                [str(compiler), "build", "bitc.bit", "--os", osname, "--arch", arch,
                 "-o", str(binary)],
                cwd=tree,
                env=env,
                check=True,
            )
            if not 0 < binary.stat().st_size <= PAYLOAD_LIMIT:
                raise ValueError(f"invalid release compiler size for {osname}-{arch}")
            data = binary.read_bytes()
            target = f"{osname}-{arch}"
            raw_name = f"bitc-{target}" + (".exe" if windows else "")
            raw = assets / raw_name
            raw.write_bytes(data)
            raw.chmod(0o755)
            platform_hashes[target] = record(raw_name, data)
            name = f"bitc-{version}-{target}" + (".zip" if windows else ".tar.gz")
            installer_hint = "bitc.exe upgrade --force" if windows else "install.sh"
            plus_help = (
                "This compiler archive does not include sources for bitc plus.\n"
                f"{installer_hint} selects the current stable release, not this archive's commit.\n"
                "Use the installed compiler with the sources selected for that installation.\n"
            )
            readme = (
                f"Bit {version}\nSource: {commit}\nTarget: {osname}/{arch}\n"
                "System libraries remain required. See https://github.com/H1layd/Bit-lang\n"
                f"{plus_help}"
            ).encode("ascii")
            files = {
                binary.name: (data, 0o755),
                "LICENSE": (license_text, 0o644),
                "README.txt": (readme, 0o644),
            }
            writer = write_zip if windows else write_tar_gz
            writer(assets / name, files)
            record(name)

        # The archive stores raw inputs from Git, including unstamped version.bit.
        # Upgrade/install verify the raw inputs and generate the same stamp locally.
        raw_sources = {SOURCE_LIST: (source_list, 0o644)}
        raw_sources.update({path: (data, 0o644) for path, data in sources.items()})
        write_tar_gz(assets / SOURCE_ARCHIVE, raw_sources)
        archive_hash = record(SOURCE_ARCHIVE)
        (assets / "install.sh").write_bytes(installer)
        (assets / "install.sh").chmod(0o755)
        record("install.sh", installer)
        (assets / RELEASE_MANIFEST).write_bytes(
            stable_manifest(tag, commit, archive_hash, platform_hashes, sources)
        )
        record(RELEASE_MANIFEST)
        (assets / "SHA256SUMS").write_bytes(
            "".join(f'{r["sha256"]}  {r["file"]}\n' for r in records).encode("ascii")
        )
        (assets / "manifest.json").write_bytes(
            (json.dumps(
                {"version": version, "source_commit": commit, "artifacts": records}, indent=2
            ) + "\n").encode("ascii")
        )
        # Check again in case another build reached this directory first. Never
        # publish a directory that mixes assets from two commit or version IDs.
        require_empty_output(output)
        if output.exists():
            output.rmdir()
        assets.rename(output)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compiler", type=Path, default=ROOT / "bitc")
    parser.add_argument("--output", type=Path, default=ROOT / "build/release")
    parser.add_argument("--tag", help="expected stable tag, e.g. v0.1.9; no tag is created")
    args = parser.parse_args()
    try:
        build_package(ROOT, args.compiler, args.output, args.tag)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"package_release: {error}\n")
    print(args.output.resolve())


if __name__ == "__main__":
    main()

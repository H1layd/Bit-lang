#!/usr/bin/env python3
"""Verify the shell installer and official plugins in a clean, offline home."""

import platform
import subprocess
import sys
import tempfile
from pathlib import Path

from test_upgrade import BASE_PATH, ROOT, make_commit, make_probe_commit


def main():
    if not (sys.platform == "darwin" or
            (sys.platform == "linux" and platform.machine() == "x86_64")):
        print("install/plugins test skipped: needs macOS or x86-64 Linux")
        return

    with tempfile.TemporaryDirectory(prefix="bit install plugins ") as folder:
        work = Path(folder)
        home, mirror = work / "clean home", work / "mirror"
        home.mkdir()
        mirror.mkdir()
        sha = "a" * 40
        make_commit(str(mirror), sha)
        env = {
            "HOME": str(home), "PATH": BASE_PATH, "TMPDIR": folder,
            "BIT_UPGRADE_SOURCE": str(mirror), "BIT_NO_MODIFY_PATH": "1",
            "BIT_NO_UPDATE_CHECK": "1",
        }
        bit_home = home / ".bit"
        bitc = bit_home / "bin/bitc"
        snapshot_root = bit_home / "compiler-sources"
        sources = snapshot_root / sha
        installer = ("sh", str(Path(ROOT, "install.sh")))

        def run(*command, ok=True):
            result = subprocess.run(
                [str(arg) for arg in command], cwd=work, env=env,
                capture_output=True, text=True, timeout=600,
            )
            output = result.stdout + result.stderr
            assert (result.returncode == 0) == ok, (command, result.returncode, output)
            return output

        run(*installer)
        assert sha in run(bitc, "--version", "--verbose")
        assert run(bitc, "plus").strip() == "no plugins"
        assert not (sources / "bootstrap").exists(), "saved unnecessary build inputs"
        before = bitc.read_bytes()

        # Recovery for an existing installation made by the old binary-only installer.
        sources.rename(work / "saved sources")
        assert "restored compiler sources" in run(*installer)
        assert bitc.read_bytes() == before

        legacy = bit_home / "src"
        legacy.mkdir()
        (legacy / "bitc.bit").write_text("keep my own source tree")
        assert "plugin ui installed" in run(bitc, "plus", "ui", "--yes")
        assert run(bitc, "plus").startswith("ui ")
        assert sha in run(bitc, "--version", "--verbose")
        assert (bit_home / "bin/bitc.old").read_bytes() == before
        with_ui = bitc.read_bytes()
        sample = work / "window.bit"
        sample.write_text('host { window w = ui_window("test", 64, 64); do(w >> close); }\n')
        output = work / "window.exe"
        run(bitc, "build", sample, "--os", "windows", "--arch", "x86_64", "-o", output)
        assert output.read_bytes().startswith(b"MZ")

        assert "already installed" in run(*installer)
        assert run(bitc, "plus").startswith("ui ")
        # A nonmatching snapshot must not be used by the running compiler.
        different = snapshot_root / ("c" * 40)
        sources.rename(different)
        legacy.rename(work / "saved legacy tree")
        assert "no compiler sources" in run(bitc, "plus", "ui", "--yes", ok=False)
        different.rename(sources)
        (work / "saved legacy tree").rename(legacy)

        # A cheap, native version probe exercises installer activation of a newer SHA.
        sha_b = "b" * 40
        make_probe_commit(str(mirror), sha_b, compiler=str(bitc), compiler_env=env)
        assert "installed" in run(*installer)
        assert sha_b in run(bitc, "--version", "--verbose")
        assert sha in (sources / "version.bit").read_text()
        assert sha_b in (snapshot_root / sha_b / "version.bit").read_text()
        assert (sources / "plugins/ui.bit").is_file()
        assert (legacy / "bitc.bit").read_text() == "keep my own source tree"
        assert (bit_home / "bin/bitc.old").read_bytes() == with_ui
        assert not list(bit_home.glob(".install.*"))
        print("install -> plus ui: clean HOME, exact build, PE smoke and source preservation passed")


if __name__ == "__main__":
    main()

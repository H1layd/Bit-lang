#!/usr/bin/env python3
"""Exercise real contenders via the native upgrade CLI with local fixtures."""
import argparse
import os
from pathlib import Path
import subprocess
import tempfile
import time

from test_stable_upgrade import Release, env_for, execute, host_target

ROOT = Path(__file__).resolve().parents[1]
SUFFIX = ".exe" if os.name == "nt" else ""


def initialized_fixture(base, compiler):
    target = host_target()
    release = Release(base / "fixture", "v0.2.0", "a" * 40, target)
    source = base / "retry-fixture.bit"
    arch, system = target.split("-", 1)[1], target.split("-", 1)[0]
    source.write_text(f'''host {{
    mas args = term >> args;
    if (args >> get(0, "")) == "build" {{
        file original = r"{release.image.as_posix()}";
        string output = args >> get(3, "");
        string gate = term >> env("BIT_TEST_UPGRADE_GATE");
        if gate != "" {{
            file ready = gate + "/ready";
            file go = gate + "/go";
            do(ready >> write(output));
            num started = os >> clock;
            while not (go >> exists) {{
                if os >> clock - started > 45000 {{ do(term >> exit(88)); }}
                do(term >> wait(20));
            }}
        }}
        do(original >> copy(output));
        if _bitc_executable(output) != 0 {{ do(term >> exit(1)); }}
        if gate != "" {{ file done = gate + "/done"; do(done >> write("ready")); }}
    }} else {{
        print("bitc 0.2.0");
        print("Build: {release.commit}");
        print("Target: {arch}-{system}");
    }}
}}
''', encoding="utf-8")
    env = env_for(base / "test-compiler-user", release.base)
    env.update(TMPDIR=str(base), TEMP=str(base))
    execute([compiler, "build", source, "-o", release.image], env, base)
    release.seal()
    return release


def wait_file(path, child=None):
    until = time.monotonic() + 30
    while not path.exists():
        if child is not None and child.poll() is not None:
            raise AssertionError((child.returncode, child.communicate()))
        if time.monotonic() > until:
            raise AssertionError(f"timed out waiting for {path.name}")
        time.sleep(0.02)


def case(compiler):
    with tempfile.TemporaryDirectory(prefix="bit upgrade lock ") as folder:
        base = Path(folder).resolve()
        release = initialized_fixture(base, compiler)
        home = base / "new parent with spaces" / "different name ü"
        env = dict(env_for(base / "user", release.base), BIT_HOME=str(home),
                   TMPDIR=str(base), TEMP=str(base))
        marker = home / ".upgrade.lock"
        installed = home / "bin" / ("bitc" + SUFFIX)

        def upgrade(settings=env, opts=(), ok=True, contains="bitc is now"):
            return execute([compiler, "upgrade", *opts], settings, base, ok=ok, contains=contains)

        def hold(settings, gate):
            gate.mkdir()
            return subprocess.Popen([compiler, "upgrade", "--force"], cwd=base,
                                    env=dict(settings, BIT_TEST_UPGRADE_GATE=str(gate)),
                                    stdout=subprocess.PIPE, stderr=subprocess.PIPE, encoding="utf-8")

        upgrade(opts=("--check",), contains="stable:")
        assert not home.parent.exists(), "check-only created the installation home or its parent"
        gate = base / "success gate"
        owner = hold(env, gate)
        try:
            wait_file(gate / "ready", owner)
            first_stage = next((home / "lang").glob("build-*"))
            assert marker.is_file() and not installed.exists()
            alias = home.relative_to(base).as_posix() + "/../" + home.name + "/."
            settings = dict(env, BIT_HOME=alias)
            missed = subprocess.run([compiler, "upgrade"], cwd=base, env=settings, capture_output=True,
                                    encoding="utf-8", timeout=10)
            assert missed.returncode == 1 and "another bitc upgrade is running" in missed.stdout, missed
            if os.name != "nt":
                symlink = base / "other alias"
                symlink.symlink_to(home, target_is_directory=True)
                upgrade(dict(env, BIT_HOME=str(symlink)), ok=False, contains="another bitc upgrade is running")
            assert list((home / "lang").glob("build-*")) == [first_stage]
            assert not installed.exists(), "rejected updater wrote installation"
            upgrade(opts=("--check",), contains="stable:")
            upgrade(dict(env, BIT_HOME=str(base / "independent home")))
            assert owner.poll() is None, "parallel unrelated home did not leave first update active"
        finally:
            (gate / "go").touch()
            output = owner.communicate(timeout=40)
        assert owner.returncode == 0 and "bitc is now" in output[0], output
        assert installed.is_file() and not list((home / "lang").glob("build-*"))
        original_marker = marker.stat()

        invalid = base / "invalid metadata"
        (invalid / "releases").mkdir(parents=True)
        (invalid / "releases" / "latest.json").write_text('{"status":"404"}', encoding="ascii")
        upgrade(dict(env, BIT_RELEASE_FIXTURE=str(invalid)), ok=False, contains="no published stable GitHub Release")
        upgrade(opts=("--force",))
        assert not list((home / "lang").glob("build-*"))
        assert marker.stat().st_ino == original_marker.st_ino, "lock marker was replaced"
        blocked = base / "invalid lock object"
        (blocked / ".upgrade.lock").mkdir(parents=True)
        upgrade(dict(env, BIT_HOME=str(blocked)), ok=False, contains="cannot acquire the compiler upgrade lock")
        assert not (blocked / "bin").exists()
        print("upgrade lock: alias contention, independent homes, check-only, normal/error release, bad lock object", flush=True)

        # A POSIX worker of a terminated owner may still be alive. It does not
        # own our record lock, and only its original private stage stays writable.
        if os.name != "nt":
            killed_home = base / "terminated owner home"
            settings = dict(env, BIT_HOME=str(killed_home))
            orphan = base / "termination gate"
            leader = hold(settings, orphan)
            try:
                wait_file(orphan / "ready", leader)
                abandoned = next((killed_home / "lang").glob("build-*"))
                leader.kill()
                leader.wait(timeout=10)
                assert not (orphan / "done").exists(), "fixture build child exited before retry"
                upgrade(settings, opts=("--force",))
                assert abandoned.is_dir() and not (orphan / "done").exists(), "retry removed the active child stage"
                assert list((killed_home / "lang").glob("build-*")) == [abandoned]
            finally:
                (orphan / "go").touch()
                if leader.poll() is None:
                    leader.kill()
                leader.communicate(timeout=40)
            wait_file(orphan / "done")
            assert (killed_home / "bin" / "bitc").is_file()
            print("upgrade lock: killed POSIX owner, live child, same-release retry in distinct stage", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compiler", type=Path, default=ROOT / ("bitc" + SUFFIX))
    case(parser.parse_args().compiler.resolve())

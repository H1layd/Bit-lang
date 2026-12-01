#!/usr/bin/env python3
"""Checks install.sh and `bitc upgrade` without touching the network or the real home folder.

A folder plays the part of GitHub (BIT_UPGRADE_SOURCE: a file named `latest` and one
`<commit>.tar.gz` per commit, like codeload serves it). HOME is a temporary folder, so no real
shell startup file or ~/.bit is changed. Two real builds of the compiler are made (about a
minute), then the failure cases, which must leave the installed compiler untouched."""
import os
import shutil
import subprocess
import sys
import tarfile
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SKIP = {".git", "bitc", "graphify-out", "bit.deps", "bit.lock"}
BASE_PATH = "/usr/bin:/bin:/usr/sbin:/sbin"


def fail(msg):
    print("upgrade test FAILED:", msg)
    sys.exit(1)


def check(cond, msg):
    if not cond:
        fail(msg)


def make_commit(mirror, sha, mutate=None, garbage=False):
    """Publish a commit: <sha>.tar.gz with the working tree, and make it the newest."""
    stage = os.path.join(mirror, "stage", "Bit-lang-" + sha)
    shutil.rmtree(stage, ignore_errors=True)
    os.makedirs(stage)
    for name in os.listdir(ROOT):
        if name in SKIP:
            continue
        src = os.path.join(ROOT, name)
        dst = os.path.join(stage, name)
        if os.path.isdir(src):
            shutil.copytree(src, dst, symlinks=True)
        else:
            shutil.copy2(src, dst)
    if mutate:
        mutate(stage)
    archive = os.path.join(mirror, sha + ".tar.gz")
    if garbage:
        with open(archive, "w") as f:
            f.write("not an archive\n")
    else:
        with tarfile.open(archive, "w:gz") as t:
            t.add(stage, arcname="Bit-lang-" + sha)
    with open(os.path.join(mirror, "latest"), "w") as f:
        f.write(sha + "\n")


def run(args, env, **kw):
    return subprocess.run(args, env=env, capture_output=True, text=True, **kw)


def main():
    if sys.platform not in ("darwin", "linux") or not shutil.which("as") or not shutil.which("ld"):
        print("upgrade test skipped: needs macOS or Linux with as and ld")
        return
    tmp = tempfile.mkdtemp(prefix="bit_upgrade_test.")
    try:
        mirror = os.path.join(tmp, "mirror")
        home = os.path.join(tmp, "home")
        os.makedirs(mirror)
        os.makedirs(os.path.join(home, ".config", "fish"))  # a fish user
        env = {
            "HOME": home, "PATH": BASE_PATH, "SHELL": "/bin/zsh",
            "BIT_UPGRADE_SOURCE": mirror, "TMPDIR": tmp,
        }
        bitc = os.path.join(home, ".bit", "bin", "bitc")
        sha_a, sha_b = "a" * 40, "b" * 40
        sha_c, sha_d = "c" * 40, "d" * 40

        # 1. install.sh builds the compiler and puts it into PATH
        make_commit(mirror, sha_a)
        r = run(["sh", os.path.join(ROOT, "install.sh")], env)
        check(r.returncode == 0, "install.sh failed:\n" + r.stdout + r.stderr)
        check(os.access(bitc, os.X_OK), "bitc was not installed")
        v = run([bitc, "--version"], env)
        check(sha_a in v.stdout, "installed bitc does not report its commit: " + v.stdout)
        for name in (".profile", ".zshenv"):
            text = open(os.path.join(home, name)).read()
            check(text.count(".bit/env") == 1, name + " does not source ~/.bit/env exactly once")
        check(os.path.exists(os.path.join(home, ".bit", "env")), "~/.bit/env is missing")

        # a new terminal finds `bitc` without ./
        shells = [(["/bin/zsh", "-c"], "/bin/zsh"), (["/bin/bash", "-lc"], "/bin/bash")]
        check(os.path.exists(os.path.join(home, ".config/fish/conf.d/bit.fish")), "fish file is missing")
        fish = shutil.which("fish")
        if fish:
            shells.append(([fish, "-c"], fish))
        for argv, sh in shells:
            if not os.path.exists(sh):
                continue
            e = {"HOME": home, "PATH": BASE_PATH, "SHELL": sh}
            r = run(argv + ["bitc --version"], e)
            check(sha_a in r.stdout, sh + " does not find bitc in PATH: " + r.stdout + r.stderr)

        # 2. running the installer again changes nothing and does not build again
        r = run(["sh", os.path.join(ROOT, "install.sh")], env)
        check(r.returncode == 0 and "already installed" in r.stdout, "second install.sh: " + r.stdout + r.stderr)
        for name in (".profile", ".zshenv"):
            check(open(os.path.join(home, name)).read().count(".bit/env") == 1, name + " got a duplicate line")

        # 3. upgrade --check, then a new commit appears and bitc upgrade installs it
        env["PATH"] = os.path.join(home, ".bit", "bin") + ":" + BASE_PATH
        r = run(["bitc", "upgrade", "--check"], env)
        check("up to date" in r.stdout, "--check on the newest: " + r.stdout)
        make_commit(mirror, sha_b)
        r = run(["bitc", "upgrade", "--check"], env)
        check("newer version exists" in r.stdout, "--check with a new commit: " + r.stdout)
        r = run(["bitc", "upgrade"], env)
        check(r.returncode == 0, "bitc upgrade failed:\n" + r.stdout + r.stderr)
        check(sha_b in run(["bitc", "--version"], env).stdout, "bitc did not become the new version")
        check(os.path.exists(bitc + ".old"), "the previous bitc was not kept as bitc.old")
        check("already the newest" in run(["bitc", "upgrade"], env).stdout, "second upgrade should do nothing")

        # 4. failures leave the installed compiler untouched and clean up after themselves
        def break_source(stage):
            with open(os.path.join(stage, "bitc.bit"), "a") as f:
                f.write("\nfn broken( { ;;;\n")
        make_commit(mirror, sha_c, mutate=break_source)
        r = run(["bitc", "upgrade"], env)
        check(r.returncode != 0 and "untouched" in r.stdout + r.stderr, "broken commit was not refused")
        check(sha_b in run(["bitc", "--version"], env).stdout, "a broken commit replaced the compiler")
        make_commit(mirror, sha_d, garbage=True)
        r = run(["bitc", "upgrade"], env)
        check(r.returncode != 0, "a corrupt archive was not refused")
        check(sha_b in run(["bitc", "--version"], env).stdout, "a corrupt archive replaced the compiler")
        lang = os.path.join(home, ".bit", "lang")
        check(not os.path.isdir(lang) or not os.listdir(lang), "failed upgrades left build folders in ~/.bit/lang")
        print("installer and bitc upgrade passed")
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Checks install.sh and `bitc upgrade` without touching the network or the real home folder.

A folder plays GitHub: latest + <commit>/ native files for upgrade, and
<commit>.tar.gz for the explicit shell installer. HOME is a temporary folder, so no real
shell startup file or ~/.bit is changed. Two real builds of the compiler are made (about a
minute), then the failure cases, which must leave the installed compiler untouched."""
import hashlib
import io
import platform
import shlex
import os
import shutil
import subprocess
import sys
import tarfile
import tempfile
from pathlib import Path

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
    for name in ("bitc.bit", "version.bit", "release.bit", "plugins.bit", "official", "backend", "bootstrap", "bootstrap.sh", "bootstrap.ps1", "install.sh"):
        if not os.path.exists(os.path.join(ROOT, name)):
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
    source_tree = os.path.join(mirror, sha)
    if os.path.lexists(source_tree):
        if os.path.islink(source_tree): os.unlink(source_tree)
        else: shutil.rmtree(source_tree)
    if not garbage:
        os.symlink(stage, source_tree, target_is_directory=True)
    with open(os.path.join(mirror, "latest"), "w") as f:
        f.write(sha + "\n")


def run(args, env, **kw):
    return subprocess.run(args, env=env, capture_output=True, text=True, **kw)


def native_seed_name():
    if sys.platform == 'linux': return 'bitc_x86_64-linux.elf'
    return 'bitc_' + ('arm64' if platform.machine() == 'arm64' else 'x86_64') + '.macho'


def make_probe_commit(mirror, sha, compiler=None, compiler_env=None):
    """Native fake compiler for fault injection; installer archive also stays available."""
    stage = os.path.join(mirror, sha)
    os.makedirs(os.path.join(stage, 'bootstrap'))
    seed = os.path.join(stage, 'bootstrap', native_seed_name())
    with open(os.path.join(stage, 'bootstrap', 'sources.txt'), 'w') as stream:
        stream.write('bit-sources-v1\nbitc.bit\nversion.bit\n')
    code = ('host { mas args=term >> args;\n'
            'if args >> get(0, "")=="build" {\n'
            f'file original=r"{seed}"; file output=args >> get(3, "");\n'
            'do(original >> copy(output >> path));\n'
            'if _bitc_executable(output >> path)!=0 { do(term >> exit(1)); }\n'
            '} else { print("bitc ' + sha[:7] + ' (' + sha + ')"); } }\n')
    source = os.path.join(stage, 'bitc.bit')
    with open(source, 'w') as stream: stream.write(code)
    with open(os.path.join(stage, 'version.bit'), 'w') as stream: stream.write('fn build() { return "' + sha + '"; }\n')
    result = run([compiler or os.path.join(ROOT, 'bitc'), 'build', source, '-o', seed],
                 dict(compiler_env or os.environ, BIT_LINKER='own', BIT_NO_UPDATE_CHECK='1'))
    check(result.returncode == 0, 'native installation probe failed: ' + result.stdout + result.stderr)
    payload = open(seed, 'rb').read()
    bootstrap = b'#!/bin/sh\nset -e\ncd "$(dirname "$0")"\ncp payload bitc\n'
    with tarfile.open(os.path.join(mirror, sha + '.tar.gz'), 'w:gz') as archive:
        for name, data in [
            ('payload', payload), ('bootstrap.sh', bootstrap),
            *((name, Path(stage, name).read_bytes())
              for name in ('bootstrap/sources.txt', 'bitc.bit', 'version.bit')),
        ]:
            info = tarfile.TarInfo('Bit-lang-' + sha + '/' + name)
            info.mode = 0o755
            info.size = len(data)
            archive.addfile(info, io.BytesIO(data))
    with open(os.path.join(mirror, 'latest'), 'w') as stream: stream.write(sha + '\n')


def install_failures(mirror, env, bitc):
    sha = 'e' * 40
    make_probe_commit(mirror, sha, compiler_env=env)
    before = open(bitc, 'rb').read()
    previous = open(bitc + '.old', 'rb').read()
    fake = os.path.join(mirror, 'fake-tools')
    os.makedirs(fake)
    real_chmod = shutil.which('chmod')
    real_mv = shutil.which('mv')
    for mode in ('new-destination', 'backup-destination', 'installer-mode', 'installer-rename'):
        if not mode.startswith('installer-'):
            suffix = '.new' if mode == 'new-destination' else '.old.new'
            blocker = bitc + suffix
            os.mkdir(blocker)
            result = run([bitc, 'upgrade'], env)
            os.rmdir(blocker)
        else:
            chmod = '#!/bin/sh\n'
            if mode == 'installer-mode': chmod += 'exit 1\n'
            else: chmod += 'exec ' + shlex.quote(real_chmod) + ' "$@"\n'
            path = os.path.join(fake, 'chmod')
            with open(path, 'w') as stream: stream.write(chmod)
            os.chmod(path, 0o755)
            path = os.path.join(fake, 'mv')
            with open(path, 'w') as stream:
                stream.write('#!/bin/sh\ncase "$2" in */bitc.new) exit 1;; esac\nexec ' + shlex.quote(real_mv) + ' "$@"\n')
            os.chmod(path, 0o755)
            # Exercise reinstalling over an old binary without an installed source tree.
            # The normal install now has sources and refuses to replace them.
            legacy = Path(mirror, mode + '-home')
            legacy_bitc = legacy / '.bit/bin/bitc'
            legacy_bitc.parent.mkdir(parents=True)
            shutil.copy2(bitc, legacy_bitc)
            shutil.copy2(bitc + '.old', str(legacy_bitc) + '.old')
            fault_env = dict(env, HOME=str(legacy), PATH=fake + ':' + env['PATH'])
            result = run(['sh', os.path.join(ROOT, 'install.sh')], fault_env)
            failed_snapshot = legacy / '.bit/compiler-sources' / sha
            check(not failed_snapshot.exists(), mode + ' published sources for a failed install')
        checked = str(legacy_bitc) if mode.startswith('installer-') else bitc
        check(result.returncode != 0, mode + ' incorrectly reported success: ' + result.stdout + result.stderr)
        check(open(checked, 'rb').read() == before and os.access(checked, os.X_OK), mode + ' damaged the installed compiler')
        if mode != 'installer-rename':
            check(open(checked + '.old', 'rb').read() == previous, mode + ' damaged the existing backup')
        for suffix in ('.new', '.old.new'):
            check(not os.path.exists(checked + suffix), mode + ' left a staging file')
    snapshot_probe(mirror, env, bitc, sha)
    print('installer and upgrade permission/rename failures preserve the executable')


def snapshot_probe(mirror, env, bitc, sha):
    """Reuse the tiny local seed; bitc remains the real driver outside BIT_HOME."""
    stage = Path(mirror, sha)
    with (stage / 'bootstrap/sources.txt').open('a') as manifest:
        manifest.write('plugins.bit\n')
    (stage / 'plugins.bit').write_text('# no plugins\n')
    external = Path(mirror, 'external sources')
    (external / 'plugins').mkdir(parents=True)
    (external / 'bitc.bit').write_text('# user tree\n')
    plugin = Path(ROOT, 'examples/plugins/bits.bit').read_bytes()
    (external / 'plugins/bits.bit').write_bytes(plugin)
    (external / 'plugins/list').write_text('bits ' + hashlib.sha256(plugin).hexdigest() + '\n')
    home = Path(mirror, 'snapshot probe')
    target = home / 'compiler-sources' / sha
    probe = dict(env, BIT_HOME=str(home), BIT_SOURCE=str(external), PATH='', BIT_LINKER='own')

    def files(folder):
        return {p: (p.stat().st_ino, p.read_bytes()) for p in folder.rglob('*') if p.is_file()}

    def force(ok, message):
        before = files(target if ok else home)
        result = run([bitc, 'upgrade', '--force'], probe)
        output = result.stdout + result.stderr
        check((result.returncode == 0) == ok and message in output, 'snapshot probe: ' + output)
        if not ok or before:
            after = files(target if ok else home)
            lock_marker = home / '.upgrade.lock'
            if not ok and lock_marker not in before:
                # The first mutating attempt initializes the persistent OS-lock
                # inode, even if activation fails. It never contains user data.
                created = after.pop(lock_marker, None)
                check(created is not None and created[1] == b'', 'upgrade did not leave an empty lock marker')
            changed = sorted(str(path.relative_to(home)) for path in before.keys() | after.keys()
                             if before.get(path) != after.get(path))
            check(not changed, 'force modified protected files: ' + ', '.join(changed))

    # Fail after publishing the snapshot but before activating the compiler.
    blocker = home / 'bin/bitc.old'
    blocker.mkdir(parents=True)
    shutil.copy2(bitc, home / 'bin/bitc')
    force(False, 'cannot install')
    check(not target.exists(), 'failed native upgrade published sources')
    blocker.rmdir()
    force(True, 'kept 1 plugin')
    check((target / 'plugins/bits.bit').read_bytes() == plugin, 'missing module snapshot')
    (target / 'mine.txt').write_text('keep my edits')
    probe['BIT_SOURCE'] = str(target)
    force(True, 'kept 1 plugin')
    # The source of a carried module can be the target itself: compare its digest too.
    (target / 'plugins/bits.bit').write_bytes(plugin + b'\n')
    force(False, 'plugin bits has changed')
    probe['BIT_SOURCE'] = str(external)
    force(False, 'not replacing existing compiler sources')
    (target / 'plugins/bits.bit').write_bytes(plugin)
    (target / 'plugins/list').write_text('bits ' + '0' * 64 + '\n')
    force(False, 'not replacing existing plugins')
    (target / 'plugins/list').write_bytes((external / 'plugins/list').read_bytes())
    (target / 'version.bit').write_text('# keep my compiler version\n')
    force(False, 'not replacing existing compiler sources')
    # The probe still reports sha, not the new commit sharing its short prefix.
    other = sha[:7] + '0' * 33
    shutil.copytree(stage, Path(mirror, other))
    Path(mirror, 'latest').write_text(other + '\n')
    force(False, 'does not report its version')
    print('native snapshot rollback, --force preservation and full build identity passed')


def main():
    if sys.platform not in ("darwin", "linux"):
        print("upgrade test skipped: needs Linux or macOS")
        return
    tmp = tempfile.mkdtemp(prefix="bit_upgrade_test.")
    try:
        mirror = os.path.join(tmp, "mirror")
        home = os.path.join(tmp, "home")
        os.makedirs(mirror)
        os.makedirs(os.path.join(home, ".config", "fish"))  # a fish user
        with open(os.path.join(home, ".bash_profile"), "w") as profile:
            profile.write("# Existing Bash login profile\n")
        env = {
            "HOME": home, "PATH": BASE_PATH, "SHELL": "/bin/zsh",
            "BIT_UPGRADE_SOURCE": mirror, "TMPDIR": tmp, "BIT_NO_UPDATE_CHECK": "1",
        }
        bitc = os.path.join(home, ".bit", "bin", "bitc")
        sha_a, sha_b = "a" * 40, "b" * 40
        sha_c, sha_d = "c" * 40, "d" * 40

        # 1. install.sh builds the compiler and puts it into PATH
        make_commit(mirror, sha_a)
        r = run(["sh", os.path.join(ROOT, "install.sh")], env)
        check(r.returncode == 0, "install.sh failed:\n" + r.stdout + r.stderr)
        check(os.access(bitc, os.X_OK), "bitc was not installed")
        v = run([bitc, "--version", "--verbose"], env)
        check(sha_a in v.stdout, "installed bitc does not report its commit: " + v.stdout)
        for name in (".profile", ".zshenv", ".bash_profile"):
            text = open(os.path.join(home, name)).read()
            check(text.count(".bit/env") == 1, name + " does not source ~/.bit/env exactly once")
        check(os.path.exists(os.path.join(home, ".bit", "env")), "~/.bit/env is missing")

        # Compatibility with the unchanged pre-0.1 upgrader: it invokes the
        # staged image without --verbose and searches stdout+stderr for its SHA.
        legacy_work = os.path.join(home, '.bit', 'lang', 'build-' + sha_a[:7])
        legacy_tree = os.path.join(legacy_work, 'tree')
        os.makedirs(legacy_tree)
        staged = os.path.join(legacy_tree, 'bitc')
        shutil.copy2(bitc, staged)
        archive = os.path.join(legacy_work, 'source.tar.gz')
        with open(archive, 'wb') as stream: stream.write(b'legacy archive marker')
        r = run([staged, '--version'], env)
        check(r.returncode == 0 and sha_a in r.stderr and sha_a not in r.stdout,
              'old upgrader version handshake: ' + r.stdout + r.stderr)
        check(run([bitc, '--version'], env).stderr == '', 'installed version leaked the legacy handshake')
        verbose = run([staged, '--version', '--verbose'], env)
        check(sha_a in verbose.stdout and not verbose.stderr, 'verbose legacy probe must not duplicate build identity')
        os.unlink(archive)
        check(run([staged, '--version'], env).stderr == '', 'native staging must not use legacy handshake')
        shutil.rmtree(legacy_work)
        print('legacy archive version probe and clean installed version passed')

        # a new terminal finds `bitc` without ./
        shells = [(["/bin/zsh", "-c"], "/bin/zsh"), (["/bin/bash", "-lc"], "/bin/bash")]
        check(os.path.exists(os.path.join(home, ".config/fish/conf.d/bit.fish")), "fish file is missing")
        fish = shutil.which("fish")
        if fish:
            shells.append(([fish, "-c"], fish))
        for argv, sh in shells:
            if not os.path.exists(sh):
                continue
            e = {"HOME": home, "PATH": BASE_PATH, "SHELL": sh, "BIT_NO_UPDATE_CHECK": "1"}
            r = run(argv + ["bitc --version --verbose"], e)
            check(sha_a in r.stdout, sh + " does not find bitc in PATH: " + r.stdout + r.stderr)

        # 2. running the installer again changes nothing and does not build again
        r = run(["sh", os.path.join(ROOT, "install.sh")], env)
        check(r.returncode == 0 and "already installed" in r.stdout, "second install.sh: " + r.stdout + r.stderr)
        for name in (".profile", ".zshenv", ".bash_profile"):
            check(open(os.path.join(home, name)).read().count(".bit/env") == 1, name + " got a duplicate line")

        # 3. upgrade --check, then a new commit appears and bitc upgrade installs it
        env["PATH"] = os.path.join(home, ".bit", "bin") + ":" + BASE_PATH
        r = run(["bitc", "upgrade", "--check"], env)
        check("up to date" in r.stdout, "--check on the newest: " + r.stdout)
        make_commit(mirror, sha_b)
        r = run(["bitc", "upgrade", "--check"], env)
        check("newer version exists" in r.stdout, "--check with a new commit: " + r.stdout)
        traps = os.path.join(tmp, 'no-upgrade-tools')
        os.mkdir(traps)
        marker = os.path.join(tmp, 'upgrade-tool-called')
        for tool in ('as', 'ld', 'tar', 'sh', 'chmod', 'codesign', 'xcrun', 'gcc'):
            path = os.path.join(traps, tool)
            with open(path, 'w') as stream:
                stream.write('#!/bin/sh\nprintf called > "$BIT_UPGRADE_TOOL_MARKER"\nexit 99\n')
            os.chmod(path, 0o755)
        no_tools = dict(env, PATH=traps, BIT_UPGRADE_TOOL_MARKER=marker, BIT_LINKER='own')
        r = run([bitc, "upgrade"], no_tools)
        check(not os.path.exists(marker), "upgrade invoked an external utility")
        check(r.returncode == 0, "bitc upgrade failed:\n" + r.stdout + r.stderr)
        check(sha_b in run(["bitc", "--version", "--verbose"], env).stdout, "bitc did not become the new version")
        check(os.path.exists(bitc + ".old"), "the previous bitc was not kept as bitc.old")
        check("already the newest" in run(["bitc", "upgrade"], env).stdout, "second upgrade should do nothing")

        snapshots = Path(home, ".bit/compiler-sources")
        manifest = Path(ROOT, "bootstrap/sources.txt").read_text().splitlines()[1:]
        expected = {p.strip() for p in manifest if p.strip() and not p.strip().startswith("#")}
        files = {f.relative_to(snapshots / sha_b).as_posix()
                 for f in (snapshots / sha_b).rglob("*") if f.is_file()}
        check(files == expected, "native snapshot missing inputs or containing build artifacts")
        check(sha_b in (snapshots / sha_b / "version.bit").read_text(), "wrong snapshot identity")
        check("plugin ui: module" in run([bitc, "plus", "--diff", "ui"], no_tools).stdout,
              "native upgrade did not retain the official UI plugin")
        install_failures(mirror, env, bitc)

        # 4. failures leave the installed compiler untouched and clean up after themselves
        def break_source(stage):
            with open(os.path.join(stage, "bitc.bit"), "a") as f:
                f.write("\nfn broken( { ;;;\n")
        make_commit(mirror, sha_c, mutate=break_source)
        r = run(["bitc", "upgrade"], env)
        check(r.returncode != 0 and "untouched" in r.stdout + r.stderr, "broken commit was not refused")
        check(sha_b in run(["bitc", "--version", "--verbose"], env).stdout, "a broken commit replaced the compiler")
        make_commit(mirror, sha_d, garbage=True)
        r = run(["bitc", "upgrade"], env)
        check(r.returncode != 0, "a corrupt archive was not refused")
        check(sha_b in run(["bitc", "--version", "--verbose"], env).stdout, "a corrupt archive replaced the compiler")
        lang = os.path.join(home, ".bit", "lang")
        check(not os.path.isdir(lang) or not os.listdir(lang), "failed upgrades left build folders in ~/.bit/lang: " + str(os.listdir(lang)))
        # 5. plugins survive an upgrade: the new compiler is built with them again
        plug_tree = os.path.join(tmp, "plugin tree")
        os.makedirs(plug_tree)
        for name in ("bitc.bit", "version.bit", "release.bit", "plugins.bit", "official", "backend"):
            src = os.path.join(ROOT, name)
            dst = os.path.join(plug_tree, name)
            if os.path.isdir(src):
                shutil.copytree(src, dst)
            else:
                shutil.copy2(src, dst)
        penv = dict(env, BIT_SOURCE=plug_tree)
        r = run([bitc, "plus", os.path.join(ROOT, "examples", "plugins", "bits.bit"), "--yes"], penv)
        check(r.returncode == 0, "bitc plus failed:\n" + r.stdout + r.stderr)
        program = os.path.join(tmp, "popcount.bit")
        with open(program, "w") as f:
            f.write('host { print("{popcount(255)}"); }\n')
        r = run([bitc, "run", program], penv)
        check(r.stdout.strip() == "8", "plugin does not work before upgrade: " + r.stdout + r.stderr)
        sha_f = "f" * 40
        make_commit(mirror, sha_f)
        r = run([bitc, "upgrade"], penv)
        check(r.returncode == 0 and "kept 1 plugin" in r.stdout, "upgrade with a plugin: " + r.stdout + r.stderr)
        check(sha_f in run([bitc, "--version", "--verbose"], penv).stdout, "upgrade with a plugin did not install the new version")
        # Do not let the original BIT_SOURCE hide a missing installed snapshot.
        r = run([bitc, "plus"], env)
        check(r.stdout.startswith("bits "), "the plugin list was lost by the upgrade: " + r.stdout)
        r = run([bitc, "run", program], env)
        check(r.stdout.strip() == "8", "plugin lost after upgrade: " + r.stdout + r.stderr)
        check(not os.path.isdir(lang) or not os.listdir(lang), "the upgrade with plugins left build folders")
        # a plugin that no longer builds must not block the upgrade
        with open(snapshots / sha_f / "plugins/bits.bit", "a") as f:
            f.write("\nfn broken( { ;;;\n")
        sha_g = "9" * 40
        make_commit(mirror, sha_g)
        r = run([bitc, "upgrade"], env)
        check(r.returncode == 0 and "without them" in r.stdout, "upgrade with a broken plugin: " + r.stdout + r.stderr)
        check(sha_g in run([bitc, "--version", "--verbose"], env).stdout, "upgrade with a broken plugin did not install")
        check(run([bitc, "run", program], env).returncode != 0, "the broken plugin should be gone")
        check(not os.path.isdir(lang) or not os.listdir(lang), "the fallback upgrade left build folders")
        check(run([bitc, "plus"], env).stdout.strip() == "no plugins", "fallback retained broken metadata")
        print("installer and bitc upgrade passed")
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    main()

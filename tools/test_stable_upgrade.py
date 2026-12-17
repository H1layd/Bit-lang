#!/usr/bin/env python3
"""Exercise native `bitc upgrade` against a local stable release fixture.

The fixture implements the fixed GitHub URL layout without HTTP, credentials,
checkout fallbacks or real installs. Python independently calculates all digests.
The successful install self-builds a real compiler and uses its snapshot for UI.
"""
import argparse
import hashlib
import json
import os
import platform
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
TARGETS = ('macos-arm64', 'macos-x86_64', 'linux-x86_64', 'windows-x86_64')
SOURCE_PATHS = [line for line in (ROOT / 'bootstrap/sources.txt').read_text().splitlines()[1:]
                if line and not line.startswith('#')]


def require(condition, detail):
    if not condition:
        raise AssertionError(detail)


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def execute(command, env, cwd, ok=True, contains=None, input_text=None):
    run = subprocess.run([str(x) for x in command], cwd=cwd, env=env,
                         input=input_text, capture_output=True, text=True, encoding='utf-8', timeout=1800)
    result = run.stdout + run.stderr
    require((run.returncode == 0) == ok, (command, run.returncode, result))
    if contains is not None:
        require(contains in result, (command, contains, result))
    return result


def host_target():
    machine = platform.machine().lower()
    arch = 'arm64' if machine in ('arm64', 'aarch64') else 'x86_64' if machine in ('x86_64', 'amd64') else machine
    system = {'darwin': 'macos', 'linux': 'linux', 'win32': 'windows'}[sys.platform]
    result = f'{system}-{arch}'
    require(result in TARGETS, f'unsupported native CI target: {result}')
    return result


class Release:
    def __init__(self, base, tag, commit, target):
        self.base, self.tag, self.commit, self.target = base, tag, commit, target
        self.assets = base / 'assets' / tag
        self.sources = base / 'raw' / commit
        self.latest = base / 'releases/latest.json'
        self.resolved = base / 'commits' / f'{tag}.json'
        self.manifest = self.assets / 'bit-release-v1.txt'
        suffix = '.exe' if target == 'windows-x86_64' else ''
        self.image = self.assets / ('bitc-' + target + suffix)
        for path in (self.assets, self.sources, self.latest.parent, self.resolved.parent):
            path.mkdir(parents=True, exist_ok=True)
        self.resolved.write_text(json.dumps({'commit': {'sha': 'd' * 40}, 'sha': commit}), encoding='utf-8')
        for name in SOURCE_PATHS:
            dest = self.sources / name
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / name, dest)

    def seal(self):
        lines = ['bit-release-v1', f'tag {self.tag}', f'commit {self.commit}', 'sources ' + 'c' * 64]
        for target in TARGETS:
            lines.append(f'{target} ' + (sha256(self.image) if target == self.target else 'b' * 64))
        lines.extend(f'source {sha256(self.sources / p)} {p}' for p in SOURCE_PATHS)
        self.manifest.write_bytes(('\n'.join(lines) + '\n').encode())
        self.metadata()

    def metadata(self, **overrides):
        values = {'body': 'Notes with a quote and JSON text "tag_name": "v9.9.9".',
                  'extra': {'draft': True, 'prerelease': True, 'tag_name': 'v9.9.9'},
                  'tag_name': self.tag, 'draft': False, 'prerelease': False,
                  'assets': [
                    {'name': 'README', 'state': 'uploaded', 'digest': 'sha256:' + 'b' * 64},
                    {'name': self.manifest.name, 'state': 'uploaded', 'digest': 'sha256:' + sha256(self.manifest)},
                  ]}
        values.update(overrides)
        self.latest.write_text(json.dumps(values), encoding='utf-8')

    def build_real_seed(self, compiler, env, stage):
        shutil.copytree(self.sources, stage)
        stamp(stage, self.commit)
        execute([compiler, 'build', 'bitc.bit', '-o', self.image], env, stage)

    def build_probe(self, compiler, env, stage, report=None):
        # A small native fixture lets force & rollback checks exercise the real
        # transaction without repeatedly compiling the entire compiler in CI.
        arch = self.target.split('-', 1)[1]
        system = self.target.split('-', 1)[0]
        source = stage / 'release-probe.bit'
        source.write_text(f'''host {{
 mas args = term >> args;
 if (args >> get(0, "")) == "build" {{
     file image = r"{self.image.as_posix()}";
     string output = args >> get(3, "");
     do(image >> copy(output));
     if _bitc_executable(output) != 0 {{ do(term >> exit(1)); }}
 }} else {{
     print("bitc {report or self.tag[1:]}");
     print("Build: {self.commit}");
     print("Target: {arch}-{system}");
 }}
}}
''', encoding='utf-8')
        execute([compiler, 'build', source, '-o', self.image], env, stage)


def stamp(path, commit):
    (path / 'version.bit').write_bytes(f"fn build() {{\n    return '{commit}';\n}}\n".encode())


def env_for(base, release_fixture):
    env = dict(os.environ, HOME=str(base), USERPROFILE=str(base),
               BIT_HOME=str(base / '.bit'), BIT_NO_UPDATE_CHECK='1', BIT_LINKER='own',
               BIT_RELEASE_FIXTURE=str(release_fixture), PATH='')
    for key in ('BIT_SOURCE', 'BIT_UPGRADE_SOURCE', 'BIT_RELEASE_SOURCE', 'BIT_UPDATE_CHECK'):
        env.pop(key, None)
    return env


def install_copy(compiler, env, suffix):
    installed = Path(env['BIT_HOME']) / 'bin' / ('bitc' + suffix)
    installed.parent.mkdir(parents=True)
    shutil.copy2(compiler, installed)
    return installed


def test(compiler):
    target = host_target()
    suffix = '.exe' if sys.platform == 'win32' else ''
    version = re.search(r'return "([0-9.]+)"', (ROOT / 'release.bit').read_text())[1]
    with tempfile.TemporaryDirectory(prefix='bit stable upgrade ') as tmp:
        base = Path(tmp).resolve()
        cwd = base / 'empty-current-directory'
        cwd.mkdir()
        release = Release(base / 'releases', 'v' + version, 'a' * 40, target)
        env = env_for(base / 'user', release.base)
        installed = install_copy(compiler, env, suffix)
        home = Path(env['BIT_HOME'])
        before = sha256(installed)
        backup = installed.with_name('bitc.old' + suffix)
        snapshot = home / 'compiler-sources' / release.commit
        (release.base / 'commits/main.json').write_text(json.dumps({'sha': 'e' * 40}), encoding='utf-8')

        def fail(expected, *options):
            if not options:
                options = ('--check',)
            execute([installed, 'upgrade', *options], env, cwd, ok=False, contains=expected)
            require(sha256(installed) == before and not backup.exists() and not snapshot.exists(),
                    f'failed upgrade changed installation: {expected}')

        release.latest.write_text('{"message":"Not Found","status":"404"}', encoding='utf-8')
        fail('no published stable GitHub Release')
        release.latest.write_text('{"tag_name":"v0.1.9","draft":true,"prerelease":false}', encoding='utf-8')
        fail('did not return a published stable release')
        release.latest.write_text('{"tag_name":"v0.1.9","draft":false,"prerelease":true}', encoding='utf-8')
        fail('did not return a published stable release')
        release.latest.write_text('{"tag_name":"v0.1.9-rc.1","draft":false,"prerelease":false}', encoding='utf-8')
        fail('did not return a published stable release')
        release.latest.write_text('{"tag_name":"v0.1.9","tag_name":"v0.1.8","draft":false,"prerelease":false}', encoding='utf-8')
        fail('duplicate GitHub metadata field')
        release.latest.write_text('{"example":{"tag_name":"v0.1.9","draft":false,"prerelease":false}}', encoding='utf-8')
        fail('did not return a published stable release')
        print('stable upgrade: no release, draft, prerelease and misleading metadata refused', flush=True)

        # Authenticated metadata is independent of the bytes served as the asset.
        release.image.write_bytes(b'wrong binary format')
        release.seal()
        release.metadata(assets=[])
        fail('stable release has no bit-release-v1.txt asset')
        item = {'name': release.manifest.name, 'state': 'uploaded', 'digest': 'sha256:' + sha256(release.manifest)}
        release.metadata(assets=[item, item])
        fail('duplicate stable release manifest asset')
        release.metadata(assets=[{**item, 'digest': None}])
        fail('no GitHub SHA-256 digest')
        release.metadata()
        with release.manifest.open('ab') as stream:
            stream.write(b'\n')
        fail('release checksum mismatch')
        release.seal()
        release.resolved.write_text(json.dumps({'sha': 'f' * 40}), encoding='utf-8')
        fail('release manifest does not match the published tag and commit')
        release.resolved.write_text(json.dumps({'commit': {'sha': 'd' * 40}, 'sha': release.commit}), encoding='utf-8')
        with release.manifest.open('ab') as stream:
            stream.write(f"source {'c' * 64} bitc.bit\n".encode())
        release.metadata()
        fail('invalid source entry in stable release manifest')
        release.seal()
        execute([installed, 'upgrade', '--check'], env, cwd, contains=f'{release.tag} ({release.commit})')
        require(sha256(installed) == before and not backup.exists() and not snapshot.exists(), 'check changed install')
        fail('not native for this computer', '--force')
        older = Release(base / 'older', 'v0.0.0', 'e' * 40, target)
        older.image.write_bytes(b'wrong binary format')
        older.seal()
        older_env = dict(env, BIT_RELEASE_FIXTURE=str(older.base))
        execute([installed, 'upgrade', '--check'], older_env, cwd, contains='the stable release is older')
        execute([installed, 'upgrade'], older_env, cwd, ok=False, contains='use bitc upgrade --force')
        require(sha256(installed) == before and not backup.exists(), 'older release silently replaced the compiler')
        execute([installed, 'upgrade', '--force'], older_env, cwd, ok=False, contains='not native for this computer')
        print('stable upgrade: manifest, tag identity, check-only, downgrade guard and mismatched platform covered', flush=True)

        release.build_real_seed(compiler, env, base / 'real-source-build')
        release.seal()
        original_source = (release.sources / 'bitc.bit').read_bytes()
        (release.sources / 'bitc.bit').write_bytes(b'changed source')
        fail('release checksum mismatch', '--force')
        (release.sources / 'bitc.bit').write_bytes(b'host { invalid fixture source syntax }\n')
        release.seal()
        fail('the new compiler did not build', '--force')
        (release.sources / 'bitc.bit').write_bytes(original_source)
        release.seal()
        with release.image.open('ab') as stream:
            stream.write(b'changed binary bytes')
        fail('release checksum mismatch', '--force')
        with release.image.open('r+b') as stream:
            stream.truncate(release.image.stat().st_size - len(b'changed binary bytes'))
        # Simulate the archived CLI path used for migrating from a compiler
        # without release-aware upgrade. The old identity belongs to installed,
        # not to the verified release image now driving the upgrade.
        previous = Release(base / 'previous', 'v0.1.9', 'c' * 40, target)
        previous.build_probe(compiler, env, base)
        shutil.copy2(previous.image, installed)
        previous_hash = sha256(installed)
        previous_snapshot = home / 'compiler-sources' / previous.commit
        (previous_snapshot / 'plugins').mkdir(parents=True)
        (previous_snapshot / 'bitc.bit').write_bytes(original_source)
        previous_plugin = previous_snapshot / 'plugins/bits.bit'
        shutil.copyfile(ROOT / 'examples/plugins/bits.bit', previous_plugin)
        listing = f'bits {sha256(previous_plugin)}\n'
        (previous_snapshot / 'plugins/list').write_text(listing, encoding='utf-8')
        result = execute([release.image, 'upgrade', '--force'], env, cwd, contains='kept 1 plugin')
        require(f'bitc is now {release.tag} ({release.commit})' in result, result)
        require(sha256(backup) == previous_hash, 'previous executable not kept byte-for-byte')
        execute([installed, '--version', '--verbose'], env, cwd, contains=f'Build: {release.commit}')
        for path in SOURCE_PATHS:
            if path not in ('version.bit', 'plugins.bit'):
                require((snapshot / path).read_bytes() == (release.sources / path).read_bytes(), path)
        require(release.commit in (snapshot / 'version.bit').read_text(), 'snapshot commit not stamped')
        require((snapshot / 'plugins/list').read_text() == listing, 'plugin list not carried')
        require((snapshot / 'plugins/bits.bit').read_bytes() == previous_plugin.read_bytes(), 'plugin input changed')
        require((previous_snapshot / 'plugins/list').read_text() == listing, 'old plugin list modified')
        require(execute([installed, 'plus'], env, cwd).strip().startswith('bits '), 'plugin inventory missing bits')
        program = base / 'plugin-smoke.bit'
        program.write_text('host { print(popcount(15)); }\n', encoding='utf-8')
        app = base / ('plugin-smoke' + suffix)
        execute([installed, 'build', program, '-o', app], env, cwd)
        require(execute([app], env, cwd).strip() == '4', 'carried plugin did not execute')
        same = sha256(installed)
        execute([installed, 'upgrade'], env, cwd, contains='already the newest')
        require(sha256(installed) == same and sha256(backup) == previous_hash, 'no-op replaced an image')
        execute([installed, 'plus', 'ui'], env, cwd, contains='plugin ui', input_text='ui\n')
        execute([installed, 'plus'], env, cwd, contains='ui')
        execute([installed, '--version', '--verbose'], env, cwd, contains=f'Build: {release.commit}')
        print('stable upgrade: real download layout, native self-build, exact snapshot, archived upgrade carries bits, no-op and plus ui with empty PATH', flush=True)

        probe = Release(base / 'probes', 'v8.7.6', 'b' * 40, target)
        (probe.sources / 'release.bit').write_bytes(b'fn number() { return "8.7.6"; }\n')
        probe_env = env_for(base / 'probe-user', probe.base)
        probe_installed = install_copy(compiler, probe_env, suffix)
        probe_backup = probe_installed.with_name('bitc.old' + suffix)
        probe_snapshot = Path(probe_env['BIT_HOME']) / 'compiler-sources' / probe.commit
        probe.build_probe(compiler, probe_env, base, report='8.7.5')
        probe.seal()
        execute([probe_installed, 'upgrade'], probe_env, cwd, ok=False, contains='does not report its expected version')
        require(sha256(probe_installed) == before and not probe_snapshot.exists(), 'wrong version changed installation')
        probe.build_probe(compiler, probe_env, base)
        probe.seal()
        blocker = probe_installed.with_name('bitc.new' + suffix)
        blocker.mkdir()
        try:
            execute([probe_installed, 'upgrade'], probe_env, cwd, ok=False, contains='cannot install')
            require(sha256(probe_installed) == before and not probe_snapshot.exists(), 'rollback left new artifact')
        finally:
            blocker.rmdir()
        execute([probe_installed, 'upgrade'], probe_env, cwd, contains='bitc is now')
        require(sha256(probe_backup) == before, 'rollback image does not match the original')
        # The probe compiler is an inert fixture. Use the actual updater to
        # exercise --force against this verified current snapshot and binary.
        forced_source = base / 'force-source'
        shutil.copytree(release.sources, forced_source)
        stamp(forced_source, probe.commit)
        shutil.copyfile(probe.sources / 'release.bit', forced_source / 'release.bit')
        forced = base / ('current-updater' + suffix)
        execute([compiler, 'build', 'bitc.bit', '-o', forced], probe_env, forced_source)
        archived_env = env_for(base / 'fresh-from-archive', probe.base)
        execute([forced, 'upgrade', '--check'], archived_env, cwd, contains='not fully installed')
        archive_home = Path(archived_env['BIT_HOME'])
        archive_snapshot = archive_home / 'compiler-sources' / probe.commit
        archive_snapshot.mkdir(parents=True)
        partial = archive_snapshot / 'bitc.bit'
        partial.write_bytes(b'local partial source')
        execute([forced, 'upgrade'], archived_env, cwd, ok=False, contains='are incomplete; not replacing them')
        require(partial.read_bytes() == b'local partial source' and not (archive_home / 'bin').exists(),
                'partial snapshot was replaced')
        shutil.rmtree(archive_snapshot)
        execute([forced, 'upgrade'], archived_env, cwd, contains='bitc is now')
        require((archive_snapshot / 'official/ui.bit').is_file(), 'same SHA archive did not acquire its snapshot')
        execute([forced, 'upgrade'], probe_env, cwd, contains='already the newest')
        execute([forced, 'upgrade', '--force'], probe_env, cwd, contains='bitc is now')
        (probe_snapshot / 'bitc.bit').write_bytes(b'locally changed snapshot')
        after_probe = sha256(probe_installed)
        execute([forced, 'upgrade', '--force'], probe_env, cwd, ok=False, contains='not replacing existing compiler sources')
        require(sha256(probe_installed) == after_probe and
                (probe_snapshot / 'bitc.bit').read_bytes() == b'locally changed snapshot', 'force replaced a modified snapshot')
        print('stable upgrade: exact version, blocked-install rollback, force and snapshot preservation', flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--compiler', type=Path, default=ROOT / ('bitc.exe' if sys.platform == 'win32' else 'bitc'))
    test(parser.parse_args().compiler.resolve())

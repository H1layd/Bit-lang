#!/usr/bin/env python3
"""Exercise only the release-specific HTTP calls with a benign loopback fixture."""
import argparse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import os
from pathlib import Path
import subprocess
import tempfile
import threading
import time

ROOT = Path(__file__).resolve().parents[1]
TEXT = b'{"ok":1}'
BINARY = b'\x00\x01\xff\x02'
SOURCE = '''
host {
    string mode = term >> args >> get(0, "");
    string url = term >> args >> get(1, "");
    num cap = (term >> args >> get(2, "8")) >> num;
    num ms = (term >> args >> get(3, "1000")) >> num;
    recover {
        if mode == "plain" { print(url >> fetch); }
        else if mode == "file" {
            do(_bitc_release_download(url, "target.bin", cap, ms));
            print("stored");
        } else { print(_bitc_release_fetch(url, cap, ms)); }
    } else { print(term >> error); }
}
'''


class Fixture(BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'

    def log_message(self, *_):
        pass

    def do_GET(self):
        try:
            if self.path == '/slow_headers':
                time.sleep(2.2)
            self.send_response(200)
            self.send_header('Connection', 'close')
            self.close_connection = True
            if self.path == '/chunked':
                self.send_header('Transfer-Encoding', 'chunked')
                self.end_headers()
                self.wfile.write(b'4\r\nabcd\r\n4\r\nefgh\r\n4\r\nijkl\r\n0\r\n\r\n')
                return
            body = BINARY if self.path == '/binary' else TEXT
            self.send_header('Content-Length', str(len(body)))
            self.end_headers()
            if self.path == '/slow_body':
                self.wfile.write(body[:1])
                self.wfile.flush()
                time.sleep(2.2)
                body = body[1:]
            self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError):
            pass  # The bounded client deliberately abandons timed-out requests.


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--compiler', type=Path,
                        default=ROOT / ('bitc.exe' if os.name == 'nt' else 'bitc'))
    compiler = parser.parse_args().compiler.resolve()
    with tempfile.TemporaryDirectory(prefix='bit-release-http-') as name:
        work = Path(name)
        (work / 'probe.bit').write_text(SOURCE, encoding='utf-8')
        probe = work / ('probe.exe' if os.name == 'nt' else 'probe')
        env = dict(os.environ, BIT_NO_UPDATE_CHECK='1', BIT_LINKER='own',
                   NO_PROXY='localhost,127.0.0.1', no_proxy='localhost,127.0.0.1')
        subprocess.run([compiler, 'build', 'probe.bit', '-o', probe],
                       cwd=work, env=env, check=True, timeout=30)
        env['PATH'] = ''
        with ThreadingHTTPServer(('127.0.0.1', 0), Fixture) as server:
            server.daemon_threads = True
            thread = threading.Thread(target=server.serve_forever)
            thread.start()
            url = f'http://127.0.0.1:{server.server_port}'
            dest = work / 'target.bin'

            def run(mode, path, cap, ms, expect, content=None, time_bound=None):
                dest.write_bytes(b'old-file')
                start = time.monotonic()
                result = subprocess.run([probe, mode, url + path, str(cap), str(ms)],
                                        cwd=work, env=env, check=True,
                                        capture_output=True, encoding='utf-8', timeout=6)
                elapsed = time.monotonic() - start
                assert result.stdout.strip() == expect, (mode, path, result.stdout, result.stderr)
                if time_bound is not None:
                    assert elapsed < time_bound, (mode, path, elapsed)
                assert dest.read_bytes() == (content if content is not None else b'old-file')
                assert not list(work.glob('.bit-copy-*')), 'temporary download not cleaned up'

            large = 'release HTTP body exceeds the size limit'
            timed_out = 'release HTTP transfer timed out'
            try:
                run('text', '/', len(TEXT), 1500, TEXT.decode())
                run('text', '/', len(TEXT) - 1, 1500, large)
                run('text', '/chunked', 8, 1500, large)
                run('plain', '/chunked', 1, 1, 'abcdefghijkl')
                run('file', '/binary', len(BINARY), 1500, 'stored', BINARY)
                run('file', '/chunked', 8, 1500, large)
                run('file', '/slow_headers', 64, 250, timed_out, time_bound=1.5)
                run('file', '/slow_body', 64, 250, timed_out, time_bound=1.5)
                run('file', '/binary', 0, 1000, 'invalid release HTTP bounds')
                run('file', '/binary', len(BINARY), 1500, 'stored', BINARY)
            finally:
                server.shutdown()
                thread.join()
    print('Release HTTP bounds: exact-size, cumulative chunks, deadline, cleanup and retry passed')


if __name__ == '__main__':
    main()

"""Start Signalbox only with valid options and working non-root Docker access.

Using the internal port in the public URL can break clients after a port change.
A root-only probe or ignored daemon failure could leave local servers unusable.
The image build checks binaries, not startup behavior, and CI has no Supervisor.
"""

import os
from pathlib import Path
import socket
import subprocess
import tempfile
import unittest


SCRIPT = Path(__file__).resolve().parents[1] / 'run.sh'
PASSWORD = 'fixture $secret * "quoted"'


class LauncherTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.sock = socket.socket(socket.AF_UNIX)
        self.addCleanup(self.sock.close)
        self.sock.bind(str(self.root / 'docker.sock'))
        self.stub('setpriv', '''
echo "$@" >> calls
shift 4
exec "$@"''')
        self.stub('curl', '''
test -z "${SIGNALBOX_ADMIN_PASSWORD+x}"
echo "$response"
exit "$status"''')
        self.stub('signalbox', '''
test "$SIGNALBOX_ADMIN_PASSWORD" = "$admin_password"
printf '%s\\n' "$SIGNALBOX_PUBLIC_URL" "$SIGNALBOX_PORT" "$SIGNALBOX_LOG_LEVEL" \
    "$SIGNALBOX_DATA_DIR" "$DOCKER_HOST" > started''')

    def stub(self, name, body):
        path = self.root / name
        path.write_text('#!/bin/bash\nset -eu\n' + body + '\n')
        path.chmod(0o755)

    def launch(self, **options):
        env = dict(PATH=f'{self.root}:/usr/bin:/bin', public_url='https://ha.local:8443',
                   admin_password=PASSWORD, log_level='warn', status='0', response='OK')
        env.update(options)
        source = SCRIPT.read_text().replace('/run/docker.sock', str(self.root / 'docker.sock'))
        source = source.replace('/data/signalbox', str(self.root / 'data'))
        helpers = '''
bashio::config() { printf '%s' "${!1}"; }
bashio::info.hostname() { echo "$ha_host"; }
bashio::app.port() { test "$1" = 8080 && echo "$mapped_port"; }
bashio::log.info() { echo "$*"; }
bashio::log.error() { echo "$*" >&2; }
install() { echo "$@" >> permissions; mkdir -p "${!#}"; }
'''
        result = subprocess.run(['bash'], input=helpers + source, text=True, cwd=self.root,
                                env=env, capture_output=True, timeout=5)
        self.assertNotIn(PASSWORD, result.stdout + result.stderr)
        return result

    def test_launch_and_restart(self):
        data = self.root / 'data'
        sock = self.root / 'docker.sock'
        identity = f'--reuid=65532 --regid=65532 --groups={sock.stat().st_gid} --no-new-privs'
        for attempt in range(2):
            result = self.launch()
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual((self.root / 'started').read_text().splitlines(),
                             ['https://ha.local:8443', '8080', 'warn', str(data), f'unix://{sock}'])
            self.assertEqual((self.root / 'calls').read_text().splitlines()[-2:], [
                f'{identity} curl -fsS --max-time 5 --unix-socket {sock} http://localhost/_ping',
                f'{identity} signalbox serve'])
            self.assertEqual((self.root / 'permissions').read_text().splitlines()[-1],
                             f'-d -m 0700 -o 65532 -g 65532 {data}')
            if attempt == 0:
                (data / 'master.key').write_text('existing')
        self.assertEqual((data / 'master.key').read_text(), 'existing')

    def test_automatic_origin(self):
        for setting, host, expected in (('null', 'ha', 'ha.local'), ('', 'ha.example.org', 'ha.example.org')):
            with self.subTest(host=host):
                result = self.launch(public_url=setting, ha_host=host, mapped_port='9123')
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual((self.root / 'started').read_text().splitlines()[:2],
                                 [f'http://{expected}:9123', '8080'])

    def test_unavailable_origin(self):
        for options in ({}, {'ha_host': 'null', 'mapped_port': '8080'},
                        {'ha_host': 'ha', 'mapped_port': ''}, {'ha_host': 'ha', 'mapped_port': 'null'}):
            with self.subTest(options=options):
                self.assertNotEqual(self.launch(public_url='null', **options).returncode, 0)
        self.assertFalse((self.root / 'calls').exists())

    def test_invalid_options(self):
        for url in ('ftp://host', 'http://host/', 'https://user@host',
                    'http://host?q', 'http://host#f', 'http://host:0', 'http://host:65536'):
            with self.subTest(url=url):
                self.assertNotEqual(self.launch(public_url=url).returncode, 0)
        for password in ('', 'null'):
            self.assertNotEqual(self.launch(admin_password=password).returncode, 0)
        self.assertFalse((self.root / 'calls').exists())

    def test_docker_failure(self):
        for options in ({'status': '7'}, {'response': 'not OK'}):
            with self.subTest(options=options):
                self.assertNotEqual(self.launch(**options).returncode, 0)
        (self.root / 'docker.sock').unlink()
        self.assertNotEqual(self.launch().returncode, 0)
        self.assertFalse((self.root / 'started').exists())


if __name__ == '__main__':
    unittest.main()

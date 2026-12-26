#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

python3 - "${1:-config.yaml}" <<'PY'
from pathlib import Path
import sys
import yaml

config = yaml.safe_load(Path(sys.argv[1]).read_text())
labels = yaml.safe_load(Path('translations/en.yaml').read_text())
expected = {
    'lan_access': (True, 'bool'),
    't3_connect_email': ('', 'str?'),
    'tailscale': ('disabled', 'list(disabled|persistent|ephemeral)'),
    'tailscale_auth_key': ('', 'password?'),
    'ssh_authorized_key': ('', 'str?'),
    'packages': ([], ['str']),
    'init_commands': ([], ['str']),
    'env_vars': ([], [{'name': 'match(^[A-Za-z_][A-Za-z0-9_]*$)', 'value': 'str'}]),
}
assert config['options'] == {key: pair[0] for key, pair in expected.items()}
assert config['options']['lan_access'] is True
assert config['schema'] == {key: pair[1] for key, pair in expected.items()}
assert labels['configuration'].keys() == expected.keys()
for label in labels['configuration'].values():
    assert label['name'] and label['description']
assert config['ports'] == {'3773/tcp': 3773, '22223/tcp': 22223}
assert config['ports'].keys() == labels['network'].keys() == config['ports_description'].keys()
assert config['webui'] == 'http://[HOST]:[PORT:3773]', 'incorrect Web UI port or template'
assert config['map'] == [{'type': 'homeassistant_config', 'path': '/homeassistant', 'read_only': False}]
assert config['hassio_role'] == 'homeassistant'
assert all(config[k] is True for k in ('apparmor', 'homeassistant_api', 'hassio_api', 'docker_api'))
assert not any(config.get(k) for k in ('ingress', 'host_network', 'full_access', 'host_pid', 'privileged'))
assert config['backup'] == 'cold'
assert config['arch'] == ['amd64', 'aarch64']
assert config['image'] == 'docker.io/bradsjm/addon-t3code'
print('PASS: T3 Code manifest and translations')
PY

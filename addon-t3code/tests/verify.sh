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
    'ssl': (False, 'bool'),
    'certfile': ('fullchain.pem', 'str'),
    'keyfile': ('privkey.pem', 'str'),
    'pairing_hostname': ('', 'str?'),
    't3_connect_email': ('', 'str?'),
    'tailscale': ('disabled', 'list(disabled|persistent|ephemeral)'),
    'tailscale_ssh': (False, 'bool'),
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
assert config['webui'] == '[PROTO:ssl]://[HOST]:[PORT:3773]', 'incorrect Web UI port or template'
assert config['map'] == [{'type': 'homeassistant_config', 'path': '/homeassistant', 'read_only': False},
                         {'type': 'ssl', 'read_only': True}]
assert config['hassio_role'] == 'homeassistant'
assert all(config[k] is True for k in ('apparmor', 'homeassistant_api', 'hassio_api', 'docker_api'))
assert not any(config.get(k) for k in ('ingress', 'host_network', 'full_access', 'host_pid', 'privileged'))
assert config['backup'] == 'cold'
assert config['arch'] == ['amd64', 'aarch64']
assert config['image'] == 'docker.io/bradsjm/addon-t3code'
workflow = yaml.safe_load(Path('../.github/workflows/addon-t3code.yml').read_text())
env = workflow['env']
assert env['VERSION'] == config['version']
assert env['REGISTRY_PREFIX'] + '/' + env['IMAGE_NAME'] == config['image']
assert yaml.safe_load(env['ARCHITECTURES']) == config['arch']
print('PASS: T3 Code manifest, workflow and translations')
PY

while IFS= read -r script; do
  [[ -x $script ]] || { echo "Not executable: $script" >&2; exit 1; }
  bash -n "$script"
done < <(find . -type f \( -name '*.sh' -o -name run -o -name finish -o -path '*/usr/local/bin/*' \))
version=$(awk -F= '/^ARG T3_VERSION=/{print $2}' Dockerfile)
release="https://github.com/pingdotgg/t3code/releases/download/v$version"
checksums=$(curl -fsSL --retry 3 "$release/SHA256SUMS")
for arch in x64 arm64; do
  file="t3-$version-linux-$arch.tar.gz"
  grep -Fq " $file" <<< "$checksums"
  curl -fsSIL --retry 3 "$release/$file" >/dev/null
done
echo "PASS: executable scripts and T3 $version release assets"

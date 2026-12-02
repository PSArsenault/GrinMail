"""Build and optionally upload the bounded release ZIP. Never touches game files."""
import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import urllib.request
import uuid

import build


def release_version(base, ref, serial):
    if not re.fullmatch(r'\d+\.\d+\.\d+', base):
        raise ValueError('Source version must be major.minor.patch')
    if ref in ('alpha', 'beta'):
        if not re.fullmatch(r'\d+\.\d+', serial):
            raise ValueError('Expected run number.attempt')
        major, minor, patch = map(int, base.split('.'))
        return f'{major}.{minor}.{patch + 1}-{ref}.{serial}', ref
    if ref != 'v' + base:
        raise ValueError('Stable tag must exactly match the source version')
    return base, 'release'


def package(ref, serial):
    root = build.ROOT
    toc = (root / 'src/GrinMail.toc').read_text()
    base = re.search(r'^## Version: (.+)$', toc, re.M)[1].strip()
    version, channel = release_version(base, ref, serial)
    with tempfile.TemporaryDirectory() as folder:
        stage = Path(folder)
        for name in build.FILES:
            dest = stage / name
            dest.parent.mkdir(parents=True, exist_ok=True)
            content = (root / name).read_bytes()
            if name in ('src/GrinMail.toc', 'src/Core.lua', 'README.txt'):
                content = content.replace(base.encode(), version.encode())
            dest.write_bytes(content)
        try:
            build.ROOT = stage
            build.build()
        finally:
            build.ROOT = root
        output = root / 'dist' / f'GrinMail-{version}.zip'
        output.parent.mkdir(exist_ok=True)
        shutil.copy2(stage / 'dist' / output.name, output)
    return output, version, channel


def upload(path, version, channel):
    token = os.environ['CF_API_TOKEN'].strip()
    if not token:
        raise ValueError('CF_API_TOKEN repository secret is missing')
    metadata = {
        'displayName': f'GrinMail {version}', 'releaseType': channel,
        'gameVersionNames': ['1.60.1'],
        'changelogType': 'text',
        'changelog': f'Channel: {channel}\nCommit: {os.environ.get("GITHUB_SHA", "unknown")}\n\n'
                     + (build.ROOT / 'CHANGELOG.txt').read_text(),
    }
    boundary = uuid.uuid4().hex
    body = (f'--{boundary}\r\nContent-Disposition: form-data; name="metadata"\r\n'
            f'Content-Type: application/json\r\n\r\n{json.dumps(metadata)}\r\n'
            f'--{boundary}\r\nContent-Disposition: form-data; name="file"; filename="{path.name}"\r\n'
            'Content-Type: application/zip\r\n\r\n').encode()
    body += path.read_bytes() + f'\r\n--{boundary}--\r\n'.encode()
    request = urllib.request.Request(
        'https://wow.curseforge.com/api/projects/1844707/upload-file', data=body,
        headers={'X-Api-Token': token, 'Content-Type': f'multipart/form-data; boundary={boundary}'})
    with urllib.request.urlopen(request, timeout=120) as response:
        result = json.load(response)
    file_id = int(result['id'])
    print(f'Uploaded {channel}: https://www.curseforge.com/wow/addons/grinmail/files/{file_id}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--ref', required=True)
    parser.add_argument('--serial', default='0.0')
    parser.add_argument('--upload', action='store_true')
    args = parser.parse_args()
    if args.ref.startswith('v'):
        subprocess.run(['git', 'merge-base', '--is-ancestor', 'HEAD', 'origin/main'], check=True)
    path, version, channel = package(args.ref, args.serial)
    print(f'Prepared {channel}: {path}')
    if args.upload:
        upload(path, version, channel)

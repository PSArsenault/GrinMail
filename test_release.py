"""Release policy and archive regression checks, without network access."""
import zipfile
import build
import release

assert release.release_version('1.0.6', 'alpha', '42.1') == ('1.0.7-alpha.42.1', 'alpha')
assert release.release_version('1.0.6', 'beta', '43.1') == ('1.0.7-beta.43.1', 'beta')
assert release.release_version('1.0.6', 'v1.0.6', '0.0') == ('1.0.6', 'release')
for ref in ('main', 'feature/test', 'v1.0.7'):
    try:
        release.release_version('1.0.6', ref, '0.0')
    except ValueError:
        pass
    else:
        raise AssertionError('Unsafe release ref accepted')
before = {name: (build.ROOT / name).read_bytes() for name in build.FILES}
path, version, channel = release.package('alpha', '0.0')
with zipfile.ZipFile(path) as archive:
    assert len(archive.namelist()) == 6
    assert version.encode() in archive.read('GrinMail/GrinMail.toc')
    assert version.encode() in archive.read('GrinMail/Core.lua')
assert all((build.ROOT / name).read_bytes() == content for name, content in before.items())
path.unlink()
print('Release policy, version stamping, allowlist and source preservation passed.')

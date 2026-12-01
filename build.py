"""Create a bounded public ZIP; never reads WTF or installs into the game."""
from pathlib import Path
import hashlib,json,zipfile

ROOT=Path(__file__).resolve().parent
FILES=('src/GrinMail.toc','src/Core.lua','src/MailContacts.lua','README.txt','LICENSE.txt','CHANGELOG.txt')
def build():
    version=next(line.split(':',1)[1].strip() for line in (ROOT/'src/GrinMail.toc').read_text().splitlines() if line.startswith('## Version:'))
    assert version in (ROOT/'src/Core.lua').read_text()
    output=ROOT/'dist'/('GrinMail-'+version+'.zip')
    output.parent.mkdir(exist_ok=True)
    hashes={}
    with zipfile.ZipFile(output,'w',zipfile.ZIP_DEFLATED) as archive:
        for name in FILES:
            content=(ROOT/name).read_bytes()
            target='GrinMail/'+Path(name).name
            # Stable archive metadata makes identical sources produce identical releases.
            info=zipfile.ZipInfo(target,(2026,11,30,0,0,0))
            info.compress_type=zipfile.ZIP_DEFLATED
            archive.writestr(info,content)
            hashes[target]=hashlib.sha256(content).hexdigest()
    with zipfile.ZipFile(output) as archive:
        assert archive.testzip() is None
        assert set(archive.namelist())==set(hashes)
        for name in hashes: assert hashlib.sha256(archive.read(name)).hexdigest()==hashes[name]
    (ROOT/'dist/manifest.json').write_text(json.dumps({'version':version,'files':hashes,'zip_sha256':hashlib.sha256(output.read_bytes()).hexdigest(),'live_test':'Owner reported testing complete; screenshots supplied December 1, 2026. No automated game-client testing.','published':False},indent=2))
    print(str(output))
    print('Verified ZIP: six allowlisted files; no personal configuration or contacts.')
if __name__=='__main__': build()

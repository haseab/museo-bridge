#!/usr/bin/env python3
"""Prepare a pinned local MuseoKit integration; never overwrite an existing checkout."""
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
INTEGRATION = ROOT / 'integration'
LOCK = json.loads((INTEGRATION / 'kit-lock.json').read_text())
DEST = ROOT.parent / 'museo-kit'


def run(*args, cwd=None):
    subprocess.run(args, cwd=cwd, check=True)


def verify(folder):
    return all((folder / path).is_file() and
               hashlib.sha256((folder / path).read_bytes()).hexdigest() == digest
               for path, digest in LOCK['sha256'].items())


def main():
    if DEST.exists():
        if verify(DEST):
            print('Pinned MuseoKit integration already matches:', DEST)
            return
        raise SystemExit('Existing MuseoKit differs; left untouched: ' + str(DEST) +
                         '\nKeep that checkout and clone Bridge into a separate parent directory.')
    temporary = Path(tempfile.mkdtemp(prefix='.museo-kit-setup-', dir=ROOT.parent))
    try:
        run('git', 'clone', '--no-checkout', LOCK['repository'], str(temporary))
        run('git', 'checkout', '--detach', LOCK['base'], cwd=temporary)
        run('git', 'apply', '--check', str(INTEGRATION / 'kit.patch'), cwd=temporary)
        run('git', 'apply', str(INTEGRATION / 'kit.patch'), cwd=temporary)
        for target, source in LOCK['fetch'].items():
            data = subprocess.check_output(['git', 'show', LOCK['features'] + ':' + source], cwd=temporary)
            path = temporary / target
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(data)
        shutil.copytree(INTEGRATION / 'overlay', temporary, dirs_exist_ok=True)
        run('git', 'apply', '--check', str(INTEGRATION / 'adapters.patch'), cwd=temporary)
        run('git', 'apply', str(INTEGRATION / 'adapters.patch'), cwd=temporary)
        if not verify(temporary):
            raise SystemExit('Integration checksum verification failed; nothing installed.')
        temporary.rename(DEST)
        print('Prepared pinned MuseoKit integration:', DEST)
    finally:
        if temporary.exists():
            shutil.rmtree(temporary)


if __name__ == '__main__':
    main()

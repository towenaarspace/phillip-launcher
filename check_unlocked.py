"""Exercise the packaged launcher and real AI module without running the game."""
import json, os, runpy, shutil, sys, tempfile
from pathlib import Path
from unittest.mock import patch
from slippi_ai import models

root = Path(__file__).resolve().parent
resources = root.parent / 'Phillip Launcher.app/Contents/Resources'
game = root.parent / 'MeleeUnlocked.app'
probe = root / '.build/probe'
assert probe.is_file() and game.is_dir()
info = models.ModelInfo.from_json(next(m for m in json.loads((resources/'index.json').read_text())['models'] if m['name']=='diamond'))
assert models.downloaded_path(info), "Cache Diamond first"
backend = runpy.run_path(str(resources/'unlocked.py'))
backend['validate_game'](game)
for bad in ['', root.parent/'Phillip Launcher.app']:
    try: backend['validate_game'](bad)
    except ValueError: pass
    else: raise AssertionError(bad)
messages = []
def check(command,folder,session,metadata,stopped,status):
    host = Path(command[0])
    assert host.is_relative_to(folder) and not host.is_symlink()
    assert (host.parent/'libonnxruntime.so').is_file()
    assert '--vanilla-only' in command and command[2]==str(iso)
    host.unlink()
    shutil.copy2(probe,host)
    backend['run_host']([str(host)],folder,session,metadata,stopped,messages.append)

entry = runpy.run_path(str(resources/'play.py'))
original = runpy.run_path
def load(path,*args,**kwargs):
    data = original(path,*args,**kwargs)
    if Path(path).name=='unlocked.py':
        data['play_unlocked'].__globals__['run_host']=check
    return data

with tempfile.TemporaryDirectory() as temp:
    iso = Path(temp)/'header.iso'
    iso.write_bytes(b'GALE01\x00\x02')
    sys.argv = ['play.py','--unlocked',str(game),str(iso),'diamond','FOX',info.sha256]
    with patch.object(runpy,'run_path',load):
        entry['play']()
assert any('responding' in m for m in messages),messages
print('Packaged Unlocked route passed without starting a game.')

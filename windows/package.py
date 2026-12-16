"""Create a portable folder from the Windows runner's official CPython install."""
from pathlib import Path
import sys, shutil, subprocess
base=Path(sys.base_prefix)
out=Path('.build/Phillip-Launcher-Windows-x64')
dest=out/'engine'
dest.mkdir(parents=True, exist_ok=False)
for pattern in ('python.exe','pythonw.exe','*.dll','LICENSE.txt'):
    for file in base.glob(pattern):
        shutil.copy2(file,dest/file.name)
for folder in ['DLLs','Lib','tcl']:
    shutil.copytree(base/folder,dest/folder,ignore=shutil.ignore_patterns('site-packages','__pycache__','*.pyc'))
from PIL import Image
import plistlib
shutil.copytree("windows/art",dest/"art")
(dest/"version.txt").write_text(plistlib.loads(Path("Info.plist").read_bytes())["CFBundleShortVersionString"])
for source in Path("Portraits").glob("*.webp"):
    with Image.open(source) as pic:
        pic.thumbnail((110,142),Image.Resampling.LANCZOS)
        pic.save(dest/"art"/(source.stem+".png"))
for item in ['costumes.py','costumes.json','play.py' ,'catalog.py','index.json','windows/launcher.py','check_profile.py']:
    shutil.copy2(item,dest)
for item in ['README.md','Slippi-AI-LICENSE']:
    shutil.copy2(item,out)
subprocess.run([sys.executable,'-m','pip','install','--no-compile','--no-index','--find-links','.build/wheels',
                'Send2Trash==1.8.3','--target',str(dest/'Lib/site-packages'),'-r','requirements.txt','slippi-ai[onnx]==0.2.0'],check=True)
subprocess.run([str(dest/'python.exe'),'-IB','-X','utf8',str(dest/'check_profile.py')],check=True)

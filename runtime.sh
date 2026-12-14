#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build
if [ "$#" -gt 0 ]; then
    runtime="$1"
else
    uv python install 3.12.16 --no-bin --install-dir "$PWD/.build/managed"
    runtime="$PWD/.build/managed/cpython-3.12.16-macos-aarch64-none"
    mkdir -p .build/wheels
    uv venv .build/build-env --python "$runtime/bin/python3.12" --seed
    pip=.build/build-env/bin/pip
    "$pip" wheel -w .build/wheels -r requirements.txt 'git+https://github.com/vladfi1/slippi-ai.git@4344e9d66452acd7789d3920ddfb985ade4f9df0'
    "$pip" install --no-index --no-compile -f .build/wheels --target "$runtime/lib/python3.12/site-packages" -r requirements.txt 'slippi-ai[onnx]==0.2.0'
fi
stage=$(mktemp -d "$PWD/.build/pack.XXXXXXXX")
export COPYFILE_DISABLE=1
tar -C "$runtime" --exclude='__pycache__' --exclude='site-packages/bin' --exclude='site-packages/pip*' --exclude='libpython3.12.dylib' -cf - bin/python3.12 lib share | tar -C "$stage" -xf -
"$stage/bin/python3.12" -IB - "$stage" <<'PY'
import sys,pathlib,runpy
root=pathlib.Path(sys.argv[1])
file=root/'lib/python3.12/_sysconfigdata__darwin_darwin.py'
prefix=runpy.run_path(str(file))['build_time_vars']['BINDIR'].rsplit('/',1)[0]
file.write_text(file.read_text().replace(prefix,'/opt/phillip'))
from slippi_ai import session, models
import onnxruntime, certifi
print('Engine verified',sys.version,onnxruntime.__version__)
PY
"$stage/bin/python3.12" -IB check_profile.py
tar -C "$stage" -czf .build/runtime.tar.gz bin lib share

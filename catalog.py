"""Shared model discovery. Only the registry and optional file metadata are fetched."""
import json, os, re, ssl, sys, tempfile, time, urllib.request, urllib.error
from pathlib import Path
import certifi

BUNDLE = Path(__file__).with_name('index.json')
INDEX = 'https://huggingface.co/vladfi/phillip-models/resolve/main/index-v1.json'
TREE = 'https://huggingface.co/api/models/vladfi/phillip-models/tree/main?expand=true&limit=100'
MODEL = re.compile(r'https://huggingface\.co/vladfi/phillip-models/resolve/[0-9a-f]{40}/[A-Za-z0-9_-][A-Za-z0-9_.-]*\.onnx')
MAX_BYTES = 8 * 1024 * 1024

def get(url, etag=None):
    headers={'User-Agent':'PhillipLauncher/1.2','Cache-Control':'no-cache'}
    if etag: headers['If-None-Match']=etag
    req=urllib.request.Request(url,headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=12, context=ssl.create_default_context(cafile=certifi.where())) as res:
            raw=res.read(MAX_BYTES+1)
            if len(raw)>MAX_BYTES: raise ValueError('Oversized catalog response')
            return json.loads(raw),res.headers
    except urllib.error.HTTPError as error:
        if error.code==304 and etag: return None,{}
        raise

def validate(data):
    from melee import Character
    if not isinstance(data.get('models'),list): raise ValueError('Missing model list')
    seen=set()
    result=[]
    for m in data['models']:
        if m['format_version']!=1 or m['batch_size']!=1 or m['agent_type'] not in ('RL','IMITATION'):
            continue
        if not MODEL.fullmatch(m['url']) or not re.fullmatch('[0-9a-f]{64}',m['sha256']):
            raise ValueError('Untrusted model location or digest')
        if not re.fullmatch(r'[A-Za-z0-9_. -]{1,120}',m['name']) or m['name'] in seen:
            raise ValueError('Invalid or duplicate model name')
        if not m['characters'] or not all(isinstance(m[k],list) for k in ('characters','opponents')):
            raise ValueError('Invalid roster')
        if any(c not in Character.__members__ for c in m['characters']+m['opponents']): continue
        if type(m['size'])!=int or not 0<m['size']<2**40 or type(m['delay'])!=int or m['delay']<2:
            raise ValueError('Invalid model size or delay')
        if not isinstance(m.get('ratings',{}),dict) or not all(type(r)==int and abs(r)<10**9 for r in m.get('ratings',{}).values()):
            raise ValueError('Invalid ratings')
        seen.add(m['name'])
        result.append(m)
    if not result: raise ValueError('No compatible models')
    return result

def load(path):
    try:
        data=json.loads(path.read_text(encoding='utf-8'))
        data['models']=validate(data)
        return data
    except (OSError,ValueError,TypeError,KeyError,AttributeError):
        if path==BUNDLE: raise
        return load(BUNDLE)

def add_dates(models,previous,fetch):
    known={m['sha256']:m['file_updated'] for m in previous if m.get('file_updated')}
    missing={m['sha256'] for m in models}-known.keys()
    url=TREE
    for _ in range(12):
        if not missing or not url or not url.startswith(TREE.split('?')[0]+'?'): break
        try:
            files,headers=fetch(url)
            for item in files:
                sha=item.get('lfs',{}).get('oid')
                if sha in missing and item.get('lastCommit',{}).get('date'):
                    known[sha]=item['lastCommit']['date']
                    missing.remove(sha)
            match=re.search(r'<([^>]+)>;\s*rel="?next',headers.get('Link',''))
            url=match[1] if match else None
        except Exception:
            break  # Optional metadata must never block a new playable model.
    for m in models:
        m.pop('file_updated',None)
        if m['sha256'] in known: m['file_updated']=known[m['sha256']]

def refresh(path,fetch=get):
    previous=load(path)
    remote,headers=fetch(INDEX,previous.get('etag'))
    data=remote if remote is not None else previous
    models=validate(data)
    add_dates(models,previous['models'],fetch)
    updated=data.get('updated','')
    if not isinstance(updated,str) or updated<previous.get('updated',''):
        raise ValueError('Registry older than the installed catalog')
    result=dict(models=models,updated=updated,checked=int(time.time()),
                etag=headers.get('ETag') if remote is not None else previous.get('etag'),
                omitted=len(data['models'])-len(models) if remote is not None else previous.get('omitted',0))
    path.parent.mkdir(parents=True,exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent,delete=False) as f:
        f.write(json.dumps(result,allow_nan=False).encode())
    os.replace(f.name,path)
    return result

def selected(path,name,sha):
    for source in (path,BUNDLE):
        for m in load(source)['models']:
            if m['name']==name and m['sha256']==sha: return m
    raise ValueError('The selected model changed. Refresh the list and select it again.')

if __name__=='__main__':
    data=refresh(Path(sys.argv[1]))
    print('Checked',len(data['models']),'compatible models;',data['omitted'],'incompatible')

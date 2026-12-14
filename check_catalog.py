"""Offline tests for changed, unchanged, broken and unavailable registries."""
import copy, runpy, tempfile
from pathlib import Path
c=runpy.run_path(str(Path(__file__).with_name('catalog.py')))
with tempfile.TemporaryDirectory() as tmp:
    path=Path(tmp)/'catalog-v1.json'
    initial=c['load'](path)
    new=copy.deepcopy(initial['models'][0])
    new.update(name='test-model',sha256='a'*64)
    new.pop('file_updated',None)
    remote=dict(initial,models=initial['models']+[new])
    def first(url,etag=None):
        if url==c['INDEX']: return remote,{'ETag':'v2'}
        return [{'lfs':{'oid':new['sha256']},'lastCommit':{'date':'2026-12-01T00:00:00Z'}}],{}
    fresh=c['refresh'](path,first)
    assert len(fresh['models'])==len(initial['models'])+1
    assert c['selected'](path,new['name'],new['sha256'])['file_updated'].startswith('2026-12-01')
    def repeat(url,etag):
        assert etag=='v2'
        return None,{}
    assert c['refresh'](path,repeat)['models']==fresh['models']
    saved=path.read_bytes()
    def offline(*args): raise OSError('offline')
    for fetch in [offline,lambda *_: ({'models':[]},{}),
                  lambda *_: (dict(remote,models=[dict(new,url='https://example.org/model.onnx')]),{})]:
        try: c['refresh'](path,fetch)
        except (ValueError,OSError): pass
        else: raise AssertionError('Invalid response accepted')
        assert path.read_bytes()==saved
    path.write_bytes(b'bad')
    assert c['load'](path)==initial
    print('Catalog checks passed')

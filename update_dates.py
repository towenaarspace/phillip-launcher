"""Refresh file modification timestamps for the pinned, hash-checked ONNX catalog."""
from pathlib import Path
import json, re, urllib.request, urllib.parse
url='https://huggingface.co/api/models/vladfi/phillip-models/tree/main?expand=true&limit=100'
dates={}
while url:
    if urllib.parse.urlparse(url).netloc!='huggingface.co': raise ValueError(url)
    with urllib.request.urlopen(url,timeout=25) as response:
        for item in json.load(response):
            sha=item.get('lfs',{}).get('oid')
            if sha and item.get('lastCommit'):
                dates[(item['path'],sha)]=item['lastCommit']['date']
        link=re.search(r'<([^>]+)>;\s*rel="?next',response.headers.get('Link',''))
        url=link[1] if link else None
file=Path(__file__).with_name('index.json')
data=json.loads(file.read_text())
for model in data['models']:
    key=(model['url'].rsplit('/',1)[-1],model['sha256'])
    if key in dates: model['file_updated']=dates[key]
print(len(dates),'file records,',sum('file_updated' in m for m in data['models']),'matched')
file.write_text(json.dumps(data,ensure_ascii=False,indent=2)+'\n')

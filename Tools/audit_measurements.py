"""Run with python3 Tools/audit_measurements.py path/to/AutoEq [output-dir]."""
from collections import defaultdict, Counter
from itertools import combinations
from pathlib import Path
import csv, hashlib, io, json, math, statistics, struct, subprocess, sys

assets = Path(__file__).resolve().parents[1] / 'Assets'
out = Path(sys.argv[2] if len(sys.argv)>2 else '.build/audit-results')
out.mkdir(parents=True, exist_ok=True)
rev = (assets/'AutoEq-LICENSE.txt').read_text().split('/tree/')[1].split('/')[0]
git = ['git','-C',sys.argv[1]]
def read(path):
    return subprocess.check_output(git+['show',rev+':'+path]).decode()
def write(file, rows):
    with (out/file).open('w',newline='') as f:
        w=csv.DictWriter(f, fieldnames=rows[0].keys())
        w.writeheader()
        w.writerows(rows)

profiles=json.loads((assets/'Headphones.json').read_text())
data=(assets/'Responses.bin').read_bytes()
reference=list(csv.reader((assets/'HD660S2.csv').open()))[1:]
grid=[float(r[0]) for r in reference]
N=len(grid)
assert N==695 and all(a<b for a,b in zip(grid,grid[1:]))
assert len(set(p['id'] for p in profiles))==len(profiles)
measured=[p for p in profiles if 'offset' in p]
assert sorted(p['offset'] for p in measured)==list(range(0,len(data),2*N))
assert len(data)==len(measured)*2*N
idx=defaultdict(set)
paths=subprocess.check_output(git+['ls-tree','-r','--name-only',rev+':measurements']).decode().splitlines()
for path in paths:
    if path.endswith('/name_index.tsv'):
        for row in csv.DictReader(io.StringIO(read('measurements/'+path)),delimiter='\t'):
            if row['rig'].strip():
                idx[path.split('/')[0],row['form'],row['name']].add(row['rig'].strip())
models=defaultdict(list)
families=[]
hd={}
hd_targets={}
harman=[float(row['raw']) for row in csv.DictReader((assets/'Harman2018.csv').open())]
anchor=min(range(N),key=lambda i:abs(grid[i]-1000))
batch=subprocess.Popen(git+['cat-file','--batch'],stdin=subprocess.PIPE,stdout=subprocess.PIPE)
for p in sorted(measured,key=lambda p:p['id']):
    src,folder,name=p['id'].split('/')
    rig,_,form=folder.rpartition(' ')
    rigs=idx[src,form,name]
    if not rig and len(rigs)==1: rig=next(iter(rigs))
    if rigs and rig and rig not in rigs: raise ValueError(p['id'])
    offset=p['offset']
    packed=data[offset:offset+2*N]
    raw=struct.unpack('<695h',packed)
    path=f'results/{p["id"]}/{name}.csv'
    batch.stdin.write((rev+':'+path+'\n').encode())
    batch.stdin.flush()
    header=batch.stdout.readline().split()
    assert header[1]==b'blob',path
    rows=batch.stdout.read(int(header[2])).decode().splitlines()
    assert batch.stdout.read(1)==b'\n'
    assert rows[0].startswith('frequency,raw,') and rows[0].endswith(',target'),path
    assert len(rows)==N+1
    target=[]
    for i,line in enumerate(rows[1:]):
        f,x,rest=line.split(',',2)
        assert float(f)==grid[i] and round(float(x)*100)==raw[i],path
        target.append(round(float(rest.rsplit(',',1)[1])*100))
    # Remove overall target gain. Rounding to 0.01 dB twice permits 0.02 dB spread.
    shape=[x-target[anchor] for x in target]
    for j,(lo,hi) in enumerate(families):
        if all(h-2<=x<=l+2 for x,l,h in zip(shape,lo,hi)):
            families[j]=(list(map(min,lo,shape)),list(map(max,hi,shape)))
            break
    else:
        j=len(families)
        families.append((shape,shape))
    if name=='Sennheiser HD 660S2':
        hd_targets[src]=[v/100 for v in shape]
        hd[src]=[v/100 for v in raw]
        if src=='oratory1990': assert hd[src]==[float(r[1]) for r in reference]
    models[name].append(dict(model=name,source=src,form=form,rig=rig or 'unknown',
        target=f'T{j+1}',preamp_dB=p['preamp'],offset=offset,sha256=hashlib.sha256(packed).hexdigest()))
batch.stdin.close()
assert batch.wait()==0
print(len(profiles),len(measured),len(models),len(families),flush=True)
write('measurements.csv',[r for name in sorted(models) for r in models[name]])
write('HD660S2.csv',[{'Hz':f,**{k:v[i] for k,v in hd.items()}} for i,f in enumerate(grid)])

pairs=[]
summary=[]
for name, group in sorted(models.items()):
    counts=Counter()
    sources={r['source'] for r in group}
    for a,b in combinations(group,2):
        if a['source']==b['source']: continue
        if a['sha256']==b['sha256']: level='duplicate'
        elif a['form']!=b['form']: level='different form'
        elif a['target']!=b['target']: level='different target'
        elif 'unknown' in (a['rig'],b['rig']): level='unknown rig'
        elif a['rig']!=b['rig']: level='different rig'
        elif a['rig']=='711': level='711 family'
        else: level='named rig'
        counts[level]+=1
        pairs.append(dict(model=name,sourceA=a['source'],sourceB=b['source'],formA=a['form'],formB=b['form'],
                          rigA=a['rig'],rigB=b['rig'],targetA=a['target'],targetB=b['target'],classification=level))
    best=next((k for k in ['named rig','711 family','different rig','unknown rig','different target','different form','duplicate'] if counts[k]),'one source')
    summary.append(dict(model=name,sources=len(sources),curves=len(group),best_match=best,
                        candidate_pairs=counts['named rig']+counts['711 family']))
write('pairs.csv',pairs)
write('models.csv',summary)
print('models', Counter(s['best_match'] for s in summary))
print('pairs',Counter(p['classification'] for p in pairs))
print('matched',Counter((p['rigA'],p['formA']) for p in pairs if p['classification'] in ('named rig','711 family')))
print('models by form',Counter(p['formA'] for p in pairs if p['classification']=='named rig'))
print('same source only multiple',sum(s['sources']==1 and s['curves']>1 for s in summary))
regions=[]
for low, high in [(20,100),(100,2000),(2000,5000),(5000,8000),(8000,20000),(20,5000)]:
    points=[i for i,f in enumerate(grid) if low<=f<high]
    spans=[max(c[i] for c in hd.values())-min(c[i] for c in hd.values()) for i in points]
    result=dict(lower_Hz=low,upper_Hz_exclusive=high,median_spread_dB=round(statistics.median(spans),3),
                max_spread_dB=round(max(spans),3),max_at_Hz=grid[points[spans.index(max(spans))]])
    for a,b in combinations(hd,2):
        result[f'{a} vs {b} RMS_dB']=round(math.sqrt(statistics.mean((hd[a][i]-hd[b][i])**2 for i in points)),3)
    regions.append(result)
write('HD660S2-regions.csv',regions)

diffs=[]
for src,shape in hd_targets.items():
    delta=[round(t-h+harman[anchor],2) for t,h in zip(shape,harman)]
    peak=max(map(abs,delta))
    diffs.append(dict(source=src,max_abs_target_delta_dB=peak,at_Hz=grid[next(i for i,v in enumerate(delta) if abs(v)==peak)]))
write('HD660S2-targets.csv',diffs)
write('HD660S2-reference-shapes.csv',[dict(Hz=f,Contour=round(harman[i]-harman[anchor],2),**{s:t[i] for s,t in hd_targets.items()}) for i,f in enumerate(grid)])

# Store a representative shape per family. Each is centered at the grid sample
# nearest 1 kHz. The midpoint differs from any member by at most 0.01 dB.
profiles_by_offset = {p["offset"]:p for p in measured}
metadata = {}
for group in models.values():
    for row in group:
        p = profiles_by_offset[row['offset']]
        metadata[p['id']] = dict(rig=row['rig'],form=row['form'],family=row['target'],
                                 fingerprint=row['sha256'])
targets={f'T{i+1}':[(a+b)/200 for a,b in zip(lo,hi)]
         for i,(lo,hi) in enumerate(families)}
(out/'Calibration.json').write_text(json.dumps(dict(revision=rev,entries=metadata,targets=targets),
                                              ensure_ascii=False,separators=(',',':')))

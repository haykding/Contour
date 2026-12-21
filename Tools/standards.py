"""Offline Contour standards regression. Run from project root with NumPy and SciPy."""
from pathlib import Path
import argparse, hashlib, json, re, subprocess, zipfile
import numpy as np
from scipy.io import wavfile

parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('--ebu', action='store_true', help='include the cached EBU v05 archive')
args=parser.parse_args()
cache=Path('.build/standards')
cache.mkdir(exist_ok=True,parents=True)
probe=cache/'probe'
subprocess.run(['clang++','-std=c++17','-O2','-fobjc-arc','Tools/Standards.mm',
                '-framework','Foundation','-framework','CoreAudio','-framework','Accelerate','-o',probe],check=True)
digest='60d022fdac47ad0be2688411be9daecbff85da994d6fa4921bba6cffab841b081d8b15d9ce284ad2253efb686463450a84a0d19cb0bad7a934546cc52dd73771'
rows=[]
def check(source,metric,expected,actual,tol=.1,rate=48000):
    low,high=tol if isinstance(tol,tuple) else (tol,tol)
    error=float(actual)-float(expected)
    rows.append(dict(source=source,metric=metric,rate=rate,expected=float(expected),
                     measured=float(actual),error=error,lower=-low,upper=high,
                     status='PASS' if -low<=error<=high else 'FAIL'))

# Independent transcription of BS.1770-5 Tables 1 and 2 at 48 kHz.
coeff=[1.53512485958697,-2.69169618940638,1.19839281085285,-1.69065929318241,
       .73248077421585,1,-2,1,-1.99004745483398,.99007225036621]
values=np.fromstring(subprocess.check_output([probe]),sep=' ')
assert len(values)==88
for i,v in enumerate(coeff):
    check('BS.1770-5','K '+str(i+1),v,values[i],1e-12)
# IEC 60268-1 Table 2 in tenths of a dB. Grid positions use exact octave fractions.
levels=np.array([-134,-102,-74,-52,-35,-23,-14,-9,-5,-2,-1,0,0,0,0,0,0,
                 -1,-3,-6,-10,-16,-25,-37,-51,-70,-94,-119,-148,-182,-216])/10
for i,v in enumerate(values[10:73],-1):
    check('IEC 60268-1','grid '+str(i/2),np.interp(i/2,np.arange(31),levels),v,.001,None)
# Compare cached weights against the reference biquads transformed from 48 kHz.
# The high-pass numerator stays [1,-2,1] in Contour at every rate.
for j,rate in enumerate([32000,44100,48000,96000,192000]):
    for k,hz in enumerate([100,1000,10000]):
        z=np.exp(-2j*np.pi*hz/rate)
        def transfer(section,fc,hp):
            scale=np.tan(np.pi*fc/48000)/np.tan(np.pi*fc/rate)
            a,b=1+scale,1-scale
            w=(b+a*z)/(a+b*z)
            b0,b1,b2,a1,a2=section
            numerator=b0+b1*w+b2*w*w
            if hp:
                numerator=(1-z)**2*(a*a+a1*a*b+a2*b*b)/(a+b*z)**2
            return numerator/(1+a1*w+a2*w*w)
        gain=transfer(coeff[:5],1681.974450955533,False)*transfer(coeff[5:],38.13547087602444,True)
        check('IEC + K','weight '+str(hz)+' Hz',[-.9,-.1,-11.9][k]+20*np.log10(abs(gain)),values[73+3*j+k],1e-6,rate)

def db(power):
    return -.691+10*np.log10(np.maximum(power,1e-30))

def gated(power,delta):
    audible=power[db(power)>-70]
    if not audible.size:
        return audible
    return audible[db(audible)>db(audible.mean())-delta]

def analyze(path):
    name=path.name
    rate,x=wavfile.read(path)
    assert rate==48000 and x.dtype in (np.int16,np.int32)
    channels=x.shape[1] if x.ndim==2 else 1
    case=int(name.split('-')[2].split('_')[0]) if name.startswith('seq-3341') else 0
    if case==2011:case=8
    tp=15<=case<=23
    pcm=np.ldexp(x.astype('float32'),1-x.dtype.itemsize*8)
    out=subprocess.check_output([probe,str(channels),'peak' if tp else 'meter'],input=pcm.tobytes())
    def test(metric,expected,actual,tol=.1):
        check(name,metric,expected,actual,tol)
    if tp:
        test('8x dBTP',-6 if case<19 else 3 if case==19 else 0,float(out),(.4,.2))
        return
    power,live=np.fromstring(out,sep=' ').reshape(-1,2).T
    def windows(n):
        if len(power)<n:return np.array([])
        return np.convolve(power,np.ones(n)/n,'valid')
    moment=windows(40)
    short=windows(300)
    if case in (1,2,3,4,5,6,7,8) or name.startswith(('1kHz','EBU-')):
        expected=-33 if case==2 else int(name.split()[2]) if name.startswith('1kHz') else -23
        test('I LUFS',expected,db(gated(moment[::10],10).mean()))
    if case in (1,2,9,12):
        target=-33 if case==2 else -23
        if case!=9:
            test('M worst LUFS',target,max(db(moment[60 if case==12 else 0:]),key=lambda v:abs(v-target)))
        if case!=12:
            test('S live worst LUFS',target,max(live[299::10],key=lambda v:abs(v-target)))
    if case in (10,13):
        test('Max S' if case==10 else 'Max M',-23,db(max(short if case==10 else moment)))
    if case in (11,14):
        width,n=(600,300) if case==11 else (80,40)
        assert len(power)==20*width
        for i,block in enumerate(power.reshape(20,width)):
            test(('S ' if case==11 else 'M ')+str(i+1),-38+i,db(max(np.convolve(block,np.ones(n)/n,'valid'))))
    if '3342-' in name:
        idx=int(re.search('3342-([1-6])',name)[1])
        levels=np.sort(db(gated(short[::10],20)))
        lo,hi=np.rint((len(levels)-1)*np.array([.10,.95])).astype(int)
        test('LRA LU',[10,5,20,15,5,15][idx-1],levels[hi]-levels[lo],1)
    if not rows or rows[-1]['source']!=name:raise ValueError(name)

if args.ebu:
    archive=cache/'ebu.zip'
    if not archive.exists() or hashlib.sha512(archive.read_bytes()).hexdigest()!=digest:
        raise SystemExit('Missing or incorrect .build/standards/ebu.zip. See docs/STANDARDS.md.')
    with zipfile.ZipFile(archive) as z:
        waves=[p for p in z.namelist() if p.lower().endswith('.wav')]
        if len(waves)!=70:raise ValueError('Unexpected EBU archive')
        for p in sorted(waves):analyze(Path(z.extract(p,cache)))
report=Path('Reports/Standards')
report.mkdir(exist_ok=True,parents=True)
base=report/('EBU' if args.ebu else 'Core')
build=subprocess.check_output(['git','describe','--always','--dirty'],text=True).strip()
failed=[r for r in rows if r['status']=='FAIL']
summary=f"{len(rows)-len(failed)}/{len(rows)} checks passed. {len(set(r['source'] for r in rows if r['source'].endswith('.wav')))} EBU files."
print(summary)
base.with_suffix('.json').write_text(json.dumps(dict(build=build,summary=summary,archiveSHA512=digest if args.ebu else None,checks=rows),indent=2,allow_nan=False))
with base.with_suffix('.md').open('w') as f:
    print('# Offline standards regression\n\nBuild',build,summary,file=f)
    print('\n[Method and reproduction](../../docs/STANDARDS.md)\n\n| Source | Test | Hz | Expected | Measured | Error | Tolerance | Result |\n|---|---|---|---|---|---|---|---|',file=f)
    for r in rows:
        print('| {source} | {metric} | {rate} | {expected:.8g} | {measured:.8g} | {error:.5g} | {lower:g} / +{upper:g} | {status} |'.format(**r),file=f)
for row in failed[:10]:print(row)
raise SystemExit(bool(failed))

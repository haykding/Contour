"""Rebuild the offline catalog from a local AutoEq git checkout.

Usage: python3 Tools/build_catalog.py /path/to/AutoEq
The git object database must include the results CSVs and ParametricEQ files.
"""
import csv
import json
from pathlib import Path
import struct
import subprocess
import sys

repo = Path(sys.argv[1])
assets = Path(__file__).resolve().parents[1] / "Assets"

def git(*args):
    return subprocess.check_output(["git", "-C", repo, "-c", "core.quotepath=false", *args])

commit = git("rev-parse", "HEAD").decode().strip()
tree = {path: meta.split()[2] for meta, path in
        (line.split("\t", 1) for line in git("ls-tree", "-r", "HEAD", "results").decode().splitlines())}
brands = [line.split("\t")[0] for line in git("show", "HEAD:dbtools/manufacturers.tsv").decode().splitlines()]
brands.append("NF Audio")
brands.sort(key=len, reverse=True)
ref = list(csv.reader((assets / "HD660S2.csv").open()))[1:]
grid = [float(row[0]) for row in ref]
batch = subprocess.Popen(["git","-C",repo,"cat-file","--batch"], stdin=subprocess.PIPE,stdout=subprocess.PIPE)
def blob(path):
    batch.stdin.write((tree[path]+"\n").encode())
    batch.stdin.flush()
    oid, kind, size = batch.stdout.readline().split()
    assert kind == b"blob"
    data = batch.stdout.read(int(size))
    assert batch.stdout.read(1)==b"\n"
    return data.decode().splitlines()

rows = []
curves = bytearray()
for path in sorted(tree):
    if not path.endswith(" ParametricEQ.txt"):
        continue
    _, source, fixture, name, _ = path.split("/")
    brand = next(b for b in brands if name.casefold().startswith(b.casefold()+" "))
    lines = blob(path)
    trim = float(lines[0].split()[1])
    params = []
    for line in lines[1:]:
        t = line.split()
        assert t[2]=="ON" and t[4]=="Fc" and t[7]=="Gain" and t[10]=="Q"
        params.extend([{"PK":0,"LSC":2,"HSC":3}[t[3]],int(t[5]),float(t[8]),float(t[11])])
    assert len(params)==40
    record = dict(id="/".join([source,fixture,name]),brand=brand,preamp=trim,params=params)
    raw = path[:-len(" ParametricEQ.txt")]+".csv"
    if raw in tree:
        lines = blob(raw)
        assert lines[0].startswith("frequency,raw,")
        pairs = [line.split(",",2) for line in lines[1:]]
        assert [float(p[0]) for p in pairs]==grid,raw
        record["offset"]=len(curves)
        curves.extend(struct.pack("<695h",*(round(float(p[1])*100) for p in pairs)))
    rows.append(record)
batch.stdin.close()
assert batch.wait()==0
rows.sort(key=lambda r:(r["brand"].casefold(),r["id"].split("/")[-1].casefold(),r["id"].split("/")[0]!="oratory1990",r["id"]))
print(len(rows),"profiles",len({x['brand'] for x in rows}),"brands",len({x['id'].split('/')[-1] for x in rows}),"names",len(curves)//1390,"measurements")
(assets / "Headphones.json").write_text(json.dumps(rows,ensure_ascii=False,separators=(",",":")))
(assets / "Responses.bin").write_bytes(curves)
(assets / "AutoEq-LICENSE.txt").write_text("AutoEq headphone presets and measurements\nhttps://github.com/jaakkopasanen/AutoEq/tree/"+commit+"/results\n\n"+git("show","HEAD:LICENSE").decode())

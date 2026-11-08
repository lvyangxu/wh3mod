import sys, os, struct
sys.path.insert(0, r"E:\dev\wh3mod\hero-auto-skill\tools")
import pack_read
h, entries = pack_read.parse(r"F:\SteamLibrary\steamapps\common\Total War WARHAMMER III\data\data.pack")
data=h["data"]
dest=r"E:\dev\wh3mod\_docs"
os.makedirs(dest, exist_ok=True)
n=0
for e in entries:
    p=e["path"].replace("\\","/")
    if not p.startswith("documentation/"): continue
    if not (p.endswith(".html") or p.endswith(".txt") or p.endswith(".css")): continue
    raw=data[e["offset"]:e["offset"]+e["size"]]
    if e["compressed"]:
        usize=struct.unpack_from("<I",raw,0)[0]
        import zstandard
        raw=zstandard.ZstdDecompressor().decompress(raw[4:],max_output_size=usize)
    out=os.path.join(dest, p.replace("/",os.sep))
    os.makedirs(os.path.dirname(out),exist_ok=True)
    open(out,"wb").write(raw); n+=1
print("extracted",n)

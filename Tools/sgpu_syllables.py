"""Reconstruct the SGPU identifier sequence from the Wanxiang zi dictionary."""
from pathlib import Path
import hashlib
import unicodedata
import sys

def from_zi(path):
    raw=path.read_bytes()
    if hashlib.sha256(raw).hexdigest()!="72d19be950e11a71688b1991534f35ddc9a56fcbf6692baa7524cdf8be478777":
        raise ValueError("Unexpected zi dictionary")
    sounds=set()
    for row in raw.decode().splitlines():
        fields=row.split("\t")
        if len(fields)<3 or row.startswith("#"): continue
        raw_sound=unicodedata.normalize("NFD",fields[1]).replace("u\u0308","v")
        code="".join(ch for ch in raw_sound if not unicodedata.combining(ch)).lower()
        if code.isascii() and code.isalpha(): sounds.add(code)
    sounds.difference_update(("biang","cei","hm","m","n","ng"))
    result=" ".join(sorted(sounds,key=lambda s:{"lve":"lue","nve":"nue"}.get(s,s)))
    if len(result.split())!=413 or hashlib.sha256(result.encode()).hexdigest()!="8e2ca052557f767f67d2d5b568756d21d195a69e7ce3445794ed079bcb2acdd4":
        raise ValueError("Unexpected SGPU identifier sequence")
    return result

if __name__=="__main__":
    print(from_zi(Path(sys.argv[1])))

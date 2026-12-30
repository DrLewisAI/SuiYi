"""Recreate the community grammar from published Wanxiang data, with pinned inputs and no downloads.

Needs the public Darts-clone 0.32 header only while compiling this utility.
https://github.com/s-yata/darts-clone/blob/87b71afd6cf784953e3c08f24c64203397f3b724/include/darts.h
It is not a new iOS dependency. Xcode uses the prebuilt grammar.
"""
import argparse
import collections
import hashlib
import math
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
GRAM = "wanxiang-lts-zh-hans.gram"
INPUTS = ROOT / ".build" / "grammar"
INSTALLED = INPUTS / GRAM
APP = ROOT / "Vendor/RimeMobile/PhoneRime/suiyi-talk-202612.gram"
SOURCE = "f524299e34277883f36068ec2cd036bac91d16656c39f66279c91408aa0a742b"
HEADER = "acfb9cb7522d4c6a6f6099b981f7f12edb17a9b77fe33b3d38da9c20cd77301a"
OUTPUT = "b7b4d7ccfd1c0e537d1d17a6cfa87b1515c5e609e32304da517cd7d09ee6b42b"

def check(path, expected):
    with path.open('rb') as f:
        value = hashlib.file_digest(f, "sha256").hexdigest()
    if value != expected:
        raise SystemExit(f"Different input or result for {path.name}: {value}")

def encoded(c):
    n = ord(c)
    return ((n>>8)+64)*256+(n&255) if n&255 else (0xe100+(n>>8)+64)

def weights(work,zi):
    check(zi, "72d19be950e11a71688b1991534f35ddc9a56fcbf6692baa7524cdf8be478777")
    freq = collections.Counter()
    for row in zi.read_text().splitlines():
        parts = row.split("\t")
        if len(parts)==3 and len(parts[0])==1 and parts[2].isdigit():
            freq[parts[0]] += int(parts[2])
    terms = set((ROOT/"Tools/phone_topics.txt").read_text().split())
    for name, multiplier in [("Tools/chat.tsv",1), ("Tools/spoken.tsv",1),
                             ("RimeConfig/suiyi-phrases.tsv",2)]:
        for line in (ROOT/name).read_text().splitlines():
            if not line.strip() or line.startswith("#"):
                continue
            fields=line.split()
            if name.startswith("Tools/"):
                terms.add(fields[0])
            if fields[-1].isdigit():
                for c in fields[0]:
                    freq[c] += min(int(fields[-1]),1400000)*multiplier
    def han(t):
        return all(0x4000<=ord(c)<0xa000 for c in t)
    counts = collections.Counter("".join(sorted(terms)))
    (work/"scores").write_text("".join(
        f"{encoded(c)} {round(min(8,math.log10(v))*10)}\n"
        for c,v in sorted(freq.items()) if han(c) and v>0))
    (work/"uni").write_text("".join(
        f"{encoded(c)} {int(c in terms)*9+min(8,v*2)}\n"
        for c,v in sorted(counts.items()) if han(c)))
    pairs = {t[i:i+2]for t in terms for i in range(len(t)-1) if han(t)}
    (work/"bi").write_text("".join(f"{encoded(x)*65536+encoded(y)}\n" for x,y in sorted(pairs)))

def main():
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--check",action="store_true",help="Verify packaged file only")
    cli.add_argument("--source",type=Path,default=INSTALLED)
    cli.add_argument("--zi",type=Path,default=INPUTS/"zi.dict.yaml")
    cli.add_argument("--header",type=Path)
    cli.add_argument("--out",type=Path,help="Optional output path, never overwrite an existing file")
    opts=cli.parse_args()
    if opts.check:
        check(APP,OUTPUT)
        check(ROOT/"CoreRime"/APP.name,OUTPUT)
        print("OK",APP.name,APP.stat().st_size)
        return
    if not opts.header:
        cli.error("Provide the pinned public header with --header")
    check(opts.source,SOURCE)
    check(opts.header,HEADER)
    with tempfile.TemporaryDirectory(prefix="suiyi-grammar-") as tmp:
        work=Path(tmp)
        (work/"darts.h").write_bytes(opts.header.read_bytes())
        weights(work,opts.zi)
        exe = work/"compile"
        out = work/"candidate.gram"
        subprocess.run(["/usr/bin/clang++","-std=c++17","-O3","-I",work,
                        ROOT/"Tools/CompilePhoneGrammar.cpp","-o",exe],check=True)
        subprocess.run([exe,opts.source.resolve(),out],cwd=work,check=True)
        check(out, OUTPUT)
        print("Community grammar verified",OUTPUT)
        if opts.out:
            with opts.out.open('xb') as f:
                f.write(out.read_bytes())


if __name__=="__main__":
    main()

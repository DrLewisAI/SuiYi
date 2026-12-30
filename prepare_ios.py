"""Download iOS library files only on request. No package installation or signing."""
from pathlib import Path
from tempfile import TemporaryDirectory
import hashlib,json,subprocess,sys

repo=Path(__file__).resolve().parent
base=repo/'Vendor'/'RimeMobile'
prefix="https://raw.githubusercontent.com/imfuxiao/Hamster/6fdc80b2bec64dd2f15d29f60e44c78f2b27b571/"
manifest=json.loads((repo/'ios-libraries.json').read_text())
def valid(file,sha):
    return file.is_file() and not file.is_symlink() and hashlib.sha256(file.read_bytes()).hexdigest()==sha

def main():
    if sys.argv[1:] not in (["--fetch"],["--check"]):raise SystemExit("Use --check or --fetch")
    for m in manifest:
        p=base/m['dest']
        if valid(p,m["sha256"]):continue
        if sys.argv[-1]!="--fetch":raise SystemExit("Missing or changed dependency: "+p.name)
        if p.exists() or p.is_symlink():raise SystemExit("Will not replace local file: "+p.name)
        if not p.resolve().is_relative_to(base.resolve()):raise SystemExit("Invalid destination")
        p.parent.mkdir(exist_ok=True,parents=True)
        with TemporaryDirectory(dir=p.parent) as td:
            f=Path(td)/'data'
            subprocess.run(["curl","--fail","--silent","--show-error","--location",
                 "--max-time","120","--proto","=https","--proto-redir","=https",
                 prefix+m["origin"],"-o",f],check=True)
            if not valid(f,m["sha256"]):raise SystemExit("Digest mismatch: "+p.name)
            f.rename(p)
    print("All pinned iOS artifacts verified locally.")
if __name__=="__main__": main()

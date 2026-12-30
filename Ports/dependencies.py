"""Prepare only explicitly pinned public files outside the source checkout."""
import hashlib, os, pathlib, subprocess, sys
out=pathlib.Path(sys.argv[1]).resolve()
out.mkdir(parents=True,exist_ok=True)
def prepare(name,url,digest):
    path=out/name
    if path.is_symlink():raise SystemExit("Dependency path is a link")
    if not path.is_file():
        subprocess.run(["curl","-q","-fsSL","--proto","=https","--proto-redir","=https","--retry","3",
                        "--max-time","180",url,"-o",str(path)],check=True)
    if hashlib.sha256(path.read_bytes()).hexdigest()!=digest:raise SystemExit("Dependency verification failed")
url="https://raw.githubusercontent.com/nlohmann/json/v3.12.0/"
prepare("json.hpp",url+"single_include/nlohmann/json.hpp","aaf127c04cb31c406e5b04a63f1ae89369fccde6d8fa7cdda1ed4f32dfc5de63")
prepare("LICENSE.MIT",url+"LICENSE.MIT","46a65cffd1ea955132d95a8dd921640714a8d6b537d2e4e482d31145ae95b603")
base=pathlib.Path(__file__).resolve().parents[1]
for line in (base/"docs/DATA.sha256").read_text().splitlines():
    checksum,asset=line.split()
    if asset not in ("Resources/Pinyin.bin","Keyboard/PhoneSegments.bin"): continue
    if hashlib.sha256((base/asset).read_bytes()).hexdigest()!=checksum:raise SystemExit("Dictionary mismatch")
print("Pinned dependencies and portable dictionary verified")

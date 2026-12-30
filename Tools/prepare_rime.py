"""Generate a tone-free, Simplified Chinese Rime dictionary from the pinned data."""
from pathlib import Path
import functools
import hashlib
import re
import shutil
import unicodedata

root = Path(__file__).resolve().parents[1]
work = root / ".build/RimeSetup"
dist = work / "data"
sources = work / "downloads"
dist.mkdir(exist_ok=True)
(dist / "build").mkdir(exist_ok=True)
for spec in ("default.yaml", "suiyi.schema.yaml"):
    shutil.copyfile(root / "RimeConfig" / spec, dist / spec)
digests = {
    "cuoyin.dict.yaml": "591876187b7ef44386a6f98f838f4927863cf582",
    "diming.dict.yaml": "512d69b891747c1b571da402d1533a8942245a78",
    "duoyin.dict.yaml": "eb119f984c8d52cd630d8d69adce2a214efd4a63",
    "jichu.dict.yaml": "70f05a532d94f306fe943d2c15863290c91f21e8",
    "zi.dict.yaml": "3a650055bd268a1a39b322c18d942c7ff22dba5b",
}
normal = re.compile(r"[a-z]+(?: [a-z]+)*")

@functools.lru_cache(maxsize=8192)
def pinyin(syllable):
    raw = unicodedata.normalize("NFD", syllable).replace("u\u0308","v")
    return "".join(x for x in raw if not unicodedata.combining(x)).lower()

with (dist / "suiyi.dict.yaml").open("w", encoding="utf8") as ostream:
    ostream.write("# Rime dictionary\n---\nname: suiyi\nversion: '1.0'\nsort: by_weight\nuse_preset_vocabulary: false\n...\n")
    count = 0
    custom = root / "RimeConfig/suiyi-phrases.tsv"
    overrides = {}
    for line in custom.read_text(encoding="utf8").splitlines():
        if line.strip() and not line.startswith("#"):
            word, code, score = line.split("\t")
            if not normal.fullmatch(code) or not score.isdecimal():
                raise ValueError("Invalid custom phrase: " + word)
            overrides[(word, code)] = int(score)
    for part in ("zi", "jichu", "duoyin", "diming", "cuoyin"):
        file = sources / "dicts" / (part + ".dict.yaml")
        raw = file.read_bytes()
        if hashlib.sha1(b"blob %d\0" % len(raw) + raw).hexdigest() != digests[file.name]:
            raise RuntimeError("Source mismatch: " + file.name)
        del raw
        with file.open(encoding="utf8") as stream:
            for line in stream:
                if line.strip() == "...":
                    break
            for line in stream:
                if not line or line.startswith("#"):
                    continue
                fields = line.rstrip().split("\t")
                if len(fields)<3 or not fields[2].isdigit():
                    continue
                word, code, score = fields[:3]
                if not word or any(ch.isascii() for ch in word):
                    continue
                code = " ".join(pinyin(x) for x in code.split())
                if not normal.fullmatch(code) or (word,code) in overrides:
                    continue
                ostream.write(f"{word}\t{code}\t{max(1,int(score))}\n")
                count+=1
    # Explicit times distinguish 早上九点见 from 商务酒店.
    for hour, py in zip("一两三四五六七八九十", "yi liang san si wu liu qi ba jiu shi".split()):
        for suffix, sy in (("见","jian"),("半见","ban jian"),("开会","kai hui")):
            ostream.write(f"{hour}点{suffix}\t{py} dian {sy}\t12500\n")
            count += 1
    for period, prefix in (("早上","zao shang"),("上午","shang wu"),("下午","xia wu"),("晚上","wan shang")):
        for hour, py in zip("一两三四五六七八九十","yi liang san si wu liu qi ba jiu shi".split()):
            ostream.write(f"{period}{hour}点\t{prefix} {py} dian\t1200\n")
            count += 1
    for (word, code), score in overrides.items():
        ostream.write(f"{word}\t{code}\t{score}\n")
        count += 1
print(f"Built {count:,} phonetic entries",flush=True)

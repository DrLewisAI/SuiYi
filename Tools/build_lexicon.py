"""Build the memory-mapped, read-only lexicon from the community Wanxiang dictionary."""
from collections import defaultdict
from pathlib import Path
import hashlib
import math
import re
import struct
import heapq
import functools

root = Path(__file__).resolve().parents[1]
entries = defaultdict(dict)
# Initialisms use a distinct namespace, so a real full syllable always
# competes separately from a shortcut with the same letters.
initials = defaultdict(dict)
single = defaultdict(list)

def index_shortcut(word, sounds, weight):
    if not (2 <= len(sounds) <= 9 and len(word) == len(sounds) and weight >= 100):
        return
    abbrev = "".join(s[0] for s in sounds)
    initials[abbrev][word] = max(initials[abbrev].get(word, 0), weight)
    if weight >= 60000 and len(sounds) <= 5:
        aliases = {sounds[0]+abbrev[1:], abbrev[:-1]+sounds[-1]}
        if weight >= 350000 and 3 <= len(sounds) <= 4:
            for mask in range(1, (1 << len(sounds))-1):
                aliases.add("".join(full if mask & (1<<i) else full[0] for i,full in enumerate(sounds)))
        for alias in sorted(aliases):
            if alias not in (abbrev, "".join(sounds)):
                initials[alias][word] = max(initials[alias].get(word, 0), round(weight * .65))

source = root / ".build/RimeSetup/data/suiyi.dict.yaml"
raw = source.read_bytes()
if hashlib.sha256(raw).hexdigest() != "66a60c32de539ef8b9f4d4c825b64fcec708254509bbaaf4bf3ddeed3276fb5c":
    raise ValueError("Unexpected Wanxiang dictionary. Run Tools/prepare_rime.py first.")
for line in raw.decode().split("\n...\n", 1)[1].splitlines():
    if line.startswith("#"):
        continue
    fields = line.split("\t")
    if len(fields) < 3 or not fields[2].isdigit():
        continue
    word, syllables = fields[:2]
    key, weight = syllables.replace(" ", ""), int(fields[2])
    if not re.fullmatch(r"[a-z]{1,44}", key) or (len(word) > 1 and weight < 450):
        continue
    if len(word) > 1:
        # A few encyclopedic entries in the general word list are very
        # frequent in news but should not dominate a single-letter input.
        weight = min(weight, 560000)
    else:
        single[word].append(key)
    entries[key][word] = max(1, weight, entries[key].get(word, 0))
    index_shortcut(word, syllables.split(), weight)
    # Explicit syllable boundary for e.g. xi'an versus xian.
    marked = re.sub(r" (?=[aoe])", "'", syllables).replace(" ", "")
    if marked != key:
        entries[marked][word] = max(1, weight)


# A small, reviewable bias for conversational text. No typed history is collected.
for line in (root / "Tools/chat.tsv").read_text().splitlines():
    if line and not line.startswith("#"):
        word, key, weight = line.split()
        entries[key][word] = int(weight)
        @functools.lru_cache(None)
        def infer(i, offset):
            if i == len(word):
                return [] if offset == len(key) else None
            for syllable in single[word[i]]:
                if key.startswith(syllable, offset):
                    tail = infer(i+1, offset+len(syllable))
                    if tail is not None:
                        return [syllable] + tail
            return None
        index_shortcut(word, infer(0,0) or [], int(weight))

def add(word, syllables, weight):
    if len(word) != len(syllables.split()):
        raise ValueError(word)
    entries[syllables.replace(" ","")][word] = weight
    index_shortcut(word, syllables.split(), weight)

for line in (root / "Tools/spoken.tsv").read_text().splitlines():
    if line and not line.startswith("#"):
        word, syllables, weight = line.split("\t")
        add(word,syllables,int(weight))

# Retain the curated trade, support and social vocabulary as well.
vocabulary=(root/"Shared/WorkVocabulary.swift").read_text().split('"""')[1]
for line in vocabulary.splitlines():
    if line and not line.startswith("["):
        key, word, _ = line.split(" ",2)
        entries[key][word] = 2_000_000

# Reduce ambiguities such as 酒店 / 九点 when the user supplies a time of day.
for hour, h in zip("一两三四五六七八九十", "yi liang san si wu liu qi ba jiu shi".split()):
    add(hour+"点半",h+" dian ban",1900000)
    add(hour+"点钟",h+" dian zhong",1300000)

for period, p in [("早上","zao shang"),("上午","shang wu"),("中午","zhong wu"),("下午","xia wu"),("晚上","wan shang"),("明天","ming tian"),("今天","jin tian")]:
    for hour, h in zip("一两三四五六七八九十", "yi liang san si wu liu qi ba jiu shi".split()):
        add(period + hour + "点", p + " " + h + " dian", 1500000)


# Incomplete last syllables get a few possible completions. '~' never occurs in pinyin.
prefix = defaultdict(list)
for key, group in entries.items():
    if "'" in key:
        continue
    word = max(group, key=group.get)
    if group[word] >= 10000:
        for i in range(1, min(len(key), 12)):
            if i == 1 and len(word)>1:
                continue
            if len(word) <= 1 + i:
                prefix["~" + key[:i]].append((round(group[word] / (1 + (len(key) - i) * .10)), word))
word_count = sum(len(g) for g in entries.values())
for key, group in initials.items():
    options = heapq.nlargest(32, group.items(), key=lambda pair: pair[1])
    entries["@"+key] = dict(options)
for key, options in prefix.items():
    entries[key] = {word: weight for weight, word in heapq.nlargest(10, options)}

# SYP1 | bucket count | little-endian absolute offsets (count + 1) | sorted buckets.
# Bucket = byte count + ASCII key + repeated (cost uint16, byte count, UTF-8 text).
offsets, data = [], bytearray()
base = 8 + (len(entries) + 1) * 4
for key in sorted(entries):
    offsets.append(base + len(data))
    data.append(len(key))
    data.extend(key.encode("ascii"))
    for index,(word, weight) in enumerate(sorted(entries[key].items(), key=lambda v: -v[1])):
        utf8 = word.encode()
        cost = round(100 * math.log(300_000_000 / weight))
        # Calibrate multi-syllable paths for the public dictionary's
        # frequency scale. Keep the ordering and protect single characters.
        if index == 0 and len(word)>1 and cost>=628:
            cost=max(628,cost-round(100*math.log(8)))
        data.extend(struct.pack("<HB", cost, len(utf8)))
        data.extend(utf8)
offsets.append(base + len(data))
(root/"Resources").mkdir(exist_ok=True)
with (root / "Resources/Pinyin.bin").open("wb") as output:
    output.write(struct.pack("<4sI", b"SYP1", len(entries)))
    output.write(struct.pack(f"<{len(offsets)}I", *offsets))
    output.write(data)
print(f"{word_count} entries; {len(entries)} buckets; {offsets[-1]} bytes")

"""Compile a small read-only spelling trie from the bundled public dictionary.
No input history or imported words are used. Run after build_lexicon.py.
"""
from pathlib import Path
import argparse
from tempfile import NamedTemporaryFile
from collections import deque
import struct

cli = argparse.ArgumentParser(description=__doc__)
cli.add_argument("--check", action="store_true", help="Compare without touching the signed input file.")
args = cli.parse_args()
root = Path(__file__).resolve().parents[1]
data = (root / "Resources/Pinyin.bin").read_bytes()
magic, count = struct.unpack_from("<4sI", data)
assert magic == b"SYP1" and struct.unpack_from("<I", data, 8+count*4)[0] == len(data)
tree = {}
words = 0
for pos, in struct.iter_unpack("<I", data[8:8+4*count]):
    length = data[pos]
    key = data[pos+1:pos+1+length]
    if length > 25 or not key.isalpha():
        continue
    cost, nbytes = struct.unpack_from("<HB", data, pos+1+length)
    if cost > 920 and nbytes > 3:
        continue
    node = tree
    for letter in key:
        node = node.setdefault(letter, {})
    node[0] = (max(1, cost), nbytes <= 3)
    words += 1

# Breadth-first layout. Node (first child, terminal cost, fanout, letter).
pending = deque([(0, tree)])
output = bytearray(b"SYT2" + bytes(4))
nodes = 0
while pending:
    letter, node = pending.popleft()
    cost, single = node.pop(0, (0, False))
    children = sorted(node.items())
    # The high bit of the letter identifies single-Han terminals, which
    # may be segmented but must not win a standalone word correction.
    assert 0 <= letter < 128 and len(children) <= 26
    output.extend(struct.pack("<IHBB", nodes+1+len(pending), cost, len(children),
                              letter | (128 if single else 0)))
    pending.extend(children)
    nodes += 1
struct.pack_into("<I", output, 4, nodes)
target = root / "Keyboard/PhoneSegments.bin"
if args.check:
    if not target.is_file() or target.read_bytes() != output:
        cli.error("Keyboard/PhoneSegments.bin is missing or stale. Rebuild with this command without --check.")
else:
    with NamedTemporaryFile(dir=target.parent, delete=False) as handle:
        handle.write(output)
    Path(handle.name).replace(target)
print("Indexed",words,"spellings in",nodes,"nodes,",len(output),"bytes")

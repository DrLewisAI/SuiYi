"""Compare complete pairs of offline keyboard replays. Use only your own XCTest logs."""
import argparse
import csv
from collections import Counter
from pathlib import Path

LABEL = {
    "clean": "完整拼音", "edge": "横向按偏", "row": "跨行按偏", "safeEdge": "横向靠边但按对",
    "safeRow": "纵向靠边但按对", "center": "按到邻键中间", "omit": "漏键", "repeat": "重复",
    "swap": "换序", "natural": "随机落点", "random": "随机落点", "offset": "固定偏移",
    "mixed": "邻键并漏键", "inward": "双手向内偏移", "alternating": "交替方向偏移",
    "calibrated": "同偏移加校准", "plain": "正常输入", "extra": "多键",
}
COUNTS = {"SYY": 1152, "SYNOISE": 720, "SYEXTRA": 360, "SYREFERENCE": 38, "SYDAILY": 360,
          "SYNEW": 512, "SYHABIT": 1152}
for votes in (0, 2, 5):
    for intact in (False, True):
        LABEL[f"habit-{votes}-{int(intact)}"] = f"纠正 {votes} 次 · " + ("正常按键" if intact else "邻键偏按")


def samples(filename, tag, side=None):
    found = {}
    for line in filename.read_text(errors="replace").splitlines():
        if not line.startswith(tag + "|"):
            continue
        parts = line.split("|")[1:]
        run = 0
        if tag == "SYY":
            idx, group, goal, raw, _, _, _, _, output, _ = parts
        elif tag == "SYNOISE":
            idx, run, group, _, raw, goal, _, output, _ = parts
        elif tag == "SYEXTRA":
            idx, group, goal, raw, output = parts
        elif tag == "SYDAILY":
            idx, which, goal, raw, output, visible = parts
            kinds = ["clean", "omit", "swap", "edge", "mixed", "repeat"]
            if which not in set(map(str,range(len(kinds)))) or visible not in ("0","1") or not 0 <= int(idx) < 60:
                raise ValueError("Unexpected everyday replay sample")
            group = kinds[int(which)]
        elif tag == "SYNEW":
            which, idx, goal, raw, output, visible, same = parts
            kinds = ["clean", "omit", "swap", "edge", "mixed", "repeat", "alternating", "inward"]
            if (not 0 <= int(which) < len(kinds) or not 0 <= int(idx) < 64 or
                    visible not in ("0", "1") or same not in ("0", "1")):
                raise ValueError("Unexpected rapid typing sample")
            group = kinds[int(which)]
        elif tag == "SYHABIT":
            idx, run, votes, raw, goal, output, _, visible = parts
            if (not 0 <= int(run) < 8 or not 0 <= int(idx) < 48 or
                    votes not in ("0", "2", "5") or visible not in ("0", "1")):
                raise ValueError("Unexpected adaptive typing sample")
            group = f"habit-{votes}-{int(int(run) >= 6)}"
        elif tag == "SYREFERENCE":
            keyboard, idx, group, goal, raw, output = parts
            if keyboard != side:
                continue
        else:
            raise ValueError(tag)
        key = (int(idx), group, int(run))
        if key in found or group not in LABEL or not goal or not raw.isascii() or not raw.isalpha():
            raise ValueError(f"{filename.name} • duplicate or invalid row {key}")
        found[key] = (goal, raw, output)
    return found


def compare(old, new, expected):
    if len(old) != expected or old.keys() != new.keys():
        raise ValueError(f"Different or incomplete replay sets ({len(old)}, {len(new)}, expected {expected})")
    rows = []
    for (i, group, run), (target, keys, output) in old.items():
        goal, raw, next_output = new[i, group, run]
        if (target, keys) != (goal, raw):
            raise ValueError(f"Non-identical test cases {i}, {group}, {run}")
        rows.append([i + 1, LABEL[group], run + 1, target, keys, output, next_output])
    return rows


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("previous", type=Path, help="Earlier tests log, or Apple comparison log")
    cli.add_argument("current", type=Path, help="Current tests log")
    cli.add_argument("--set", dest="tag", choices=sorted(COUNTS), required=True)
    cli.add_argument("--out", type=Path)
    args = cli.parse_args()
    ref = args.tag == "SYREFERENCE"
    count = COUNTS[args.tag]
    rows = compare(samples(args.previous, args.tag, "system"), samples(args.current, args.tag, "ours"), count)
    groups = Counter(row[1] for row in rows)
    for name, total in groups.items():
        matches = [row for row in rows if row[1] == name]
        print(name, total, sum(r[3] == r[5] for r in matches), "→", sum(r[3] == r[6] for r in matches),
              "原先命中后来失误", sum(r[3] == r[5] and r[3] != r[6] for r in matches))
    if args.out:
        if args.out.suffix.lower() != ".csv" or args.out.resolve() in (args.previous.resolve(), args.current.resolve()):
            cli.error("Use a separate .csv file")
        with args.out.open("w", newline="", encoding="utf-8-sig") as handle:
            writer = csv.writer(handle)
            writer.writerow(["序号", "输入类型", "轮次", "目标", "实际按键", "苹果系统" if ref else "改版前", "随译"])
            for row in rows:
                writer.writerow(["'"+x if isinstance(x, str) and x.startswith(("=", "+", "-", "@")) else x for x in row])


if __name__ == "__main__":
    main()

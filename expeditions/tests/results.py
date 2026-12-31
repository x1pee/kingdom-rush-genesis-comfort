"""Validate native game outcomes. Accept only specifically named batches, no route probes."""
import argparse
import csv
from collections import defaultdict
from pathlib import Path
import re

root = Path(__file__).resolve().parents[1]
stages = {"campaign": range(1, 25), "frontier": (3, 6), "frontierpass": (3,), "siege": (2, 3, 6, 9, 14, 20, 23)}
keys = [(mode, number, tier) for mode, numbers in stages.items() for number in numbers for tier in range(1, 5)]


def parse(path, mode, number):
    data = path.read_text("utf8")
    if any(error in data for error in ("ERROR", "broken ", "fallback", "NO_BATTLE")):
        raise ValueError(f"{path.name}: incomplete run")
    if "WAIT " in data:
        if ("WAIT NOTIFICATION " in data and data.count("RESULT ") == 1
                and re.search(r"^RESULT [0-9 ]+CHECK ", data, re.M)):
            print("Interrupted by a game notification, no result counted:", path.name)
            return
        raise ValueError(f"{path.name}: stalled run")
    header, record = None, {}
    seen = set()
    for line in data.splitlines():
        if line.startswith("BEGIN "):
            if header:
                raise ValueError(f"{path.name}: unfinished attempt")
            header = tuple(map(int, line.split()[1:6]))
            record = {}
        if line.startswith("record "):
            record = dict(re.findall(r"(\w+)=([\w.-]+)", line))
        if not line.startswith("RESULT "):
            continue
        row = line.split()
        stage, tier, wave, total, lives = map(int, row[1:6])
        key = mode, stage, tier
        if not (header and header[:2] == (number, tier) and stage == number and header[4] == total
                and key in keys and tier not in seen and row[6] in ("LOSS", "WIN")):
            raise ValueError(f"{path.name}: unexpected result {line}")
        won = row[6] == "WIN"
        if won:
            fields = {"level_idx": str(stage), "level_mode": "1", "level_difficulty": str(tier),
                      "lives_left": str(lives), "victory": "true"}
            if not (row[7] == "true" and wave == total > 0 and lives > 0
                    and all(record.get(k) == v for k, v in fields.items())
                    and record.get("stars") in ("1", "2", "3")):
                raise ValueError(f"{path.name}: ambiguous victory {line} {record}")
        elif lives != 0 or record.get("victory") == "true":
            raise ValueError(f"{path.name}: ambiguous defeat {line}")
        seen.add(tier)
        header = None
        yield key, (won, path.stem, total, lives, int(record.get("stars", 0)), int(row[9]))
    if not seen or header:
        raise ValueError(f"{path.name}: truncated log")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("batches", nargs="+", help="Exact batch names from run_matrix.py")
    parser.add_argument("--write", type=Path, help="Output CSV, only for complete matrices")
    args = parser.parse_args()
    attempts = defaultdict(list)
    paths = sorted((root / "check").glob("*.txt"))
    for prefix in dict.fromkeys(args.batches):
        if not re.fullmatch(r"[a-zA-Z0-9_]+", prefix):
            parser.error("Invalid batch ID")
        matched = False
        for path in paths:
            m = re.fullmatch(re.escape(prefix) + r"(frontierpass|frontier|siege)?(\d\d)", path.stem)
            if not m:
                continue
            matched = True
            for key, result in parse(path, m[1] or "campaign", int(m[2])):
                attempts[key].append(result)
        if not matched:
            raise SystemExit(f"No logs for {prefix}")
    rows, missing = [], []
    for key in keys:
        winners = [v for v in attempts[key] if v[0]]
        if not winners:
            missing.append(key)
            continue
        _, name, waves, lives, stars, seconds = winners[0]
        rows.append([*key, waves, lives, stars, seconds, name, len(winners), len(attempts[key])])
    for mode, numbers in stages.items():
        by_tier = [sum(r[0] == mode and r[2] == t for r in rows) for t in range(1, 5)]
        print(mode, by_tier, "of", len(numbers), "per tier")
    print("Confirmed", len(rows), "/", len(keys), "unconfirmed", missing[:12], "..." if len(missing)>12 else "")
    if missing:
        raise SystemExit(1)
    if args.write:
        with args.write.open("w", encoding="utf-8-sig", newline="") as out:
            writer = csv.writer(out, delimiter=";")
            writer.writerow(["profile", "stage", "difficulty", "waves", "lives_left", "stars",
                             "game_seconds", "first_winning_run", "wins", "attempts"])
            writer.writerows(rows)


if __name__ == "__main__":
    main()

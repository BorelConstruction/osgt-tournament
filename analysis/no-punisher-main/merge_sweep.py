"""Merge each stop probability's six shards into sweep/<p>/matches.jsonl.

Keeps the first copy (in shard order) of each (a, b, repetition), written in
the full config's order. Duplicates replay the same match with the same
seeds, so they can differ only where a run ended near the time limit; the
report counts them. It also checks shard completeness, commits and the
orientation of every match.

Usage: python3 -I merge_sweep.py <run folder>
"""

import collections
import json
import sys
from pathlib import Path

here = Path(sys.argv[1])
for folder in sorted((here / "sweep").iterdir(), key=lambda f: int(f.name.split("_")[1])):
    full = json.loads((folder / "tournament.json").read_text())
    order = {e["id"]: n for n, e in enumerate(full["strategies"])}
    seen = {}
    dup_same = dup_diff = flipped = 0
    differing = []
    statuses = collections.Counter()
    commits = set()
    shards = sorted((folder / "results").glob("shard-*")) if (folder / "results").exists() else []
    finished = [s for s in shards if (s / "summary.json").exists()]
    if len(finished) != 6:
        print(f"{folder.name}: {len(finished)} of 6 shards finished, skipped")
        continue
    for shard in shards:
        summary = json.loads((shard / "summary.json").read_text())
        version = summary["code_version"]
        commits.add(version["git_commit"][:7] + (" (uncommitted changes)" if version["uncommitted_changes"] else ""))
        if summary["completed_matches"] != summary["planned_matches"] or summary.get("status") != "ok":
            print(f"  {folder.name}/{shard.name}: {summary['completed_matches']} of "
                  f"{summary['planned_matches']}, status {summary.get('status')}")
        with (shard / "matches.jsonl").open() as f:
            for line in f:
                m = json.loads(line)
                a, b = m["strategy_a_id"], m["strategy_b_id"]
                flipped += order[a] > order[b]
                key = (a, b, m["repetition"])
                actions = (m["scored_action_a"], m["scored_action_b"], m["status_a"], m["status_b"])
                if key in seen:
                    if seen[key][0] == actions:
                        dup_same += 1
                    else:
                        dup_diff += 1
                        differing.append((key, seen[key][0], actions))
                    continue
                seen[key] = (actions, line.rstrip("\n"))
                statuses.update([m["status_a"], m["status_b"]])
    n = len(full["strategies"])
    expected = n * (n - 1) // 2 * full["repetitions_per_pair"]
    with (folder / "matches.jsonl").open("w") as w:
        for key in sorted(seen, key=lambda k: (order[k[0]], order[k[1]], k[2])):
            w.write(seen[key][1] + "\n")
    print(f"{folder.name} (p {full['simulation_depth_stop_probability']}): merged {len(seen)} matches "
          f"(expected {expected}); duplicates identical {dup_same}, differing {dup_diff}; "
          f"orientation flipped {flipped}; run statuses {dict(statuses)}; commits {sorted(commits)}")
    for key, first, second in differing[:10]:
        print(f"    differs: {key} {first} vs {second}")

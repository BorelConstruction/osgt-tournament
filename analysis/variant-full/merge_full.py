"""Merge each variant's six shards into results/<prefix>/matches.jsonl.

Keeps one copy of each (a, b, repetition), in the full config's order. It
reports duplicates that differ (only runs near the time limit should), shard
completeness and commits, and whether every match kept the full config's
orientation. It also checks that each baseline group finished.

Usage: python3 -I merge_full.py <variant-full folder>
"""

import collections
import json
import sys
from pathlib import Path

here = Path(sys.argv[1])
for prefix in ("np", "ep", "npep"):
    full = json.loads((here / f"tournament-{prefix}.json").read_text())
    order = {e["id"]: n for n, e in enumerate(full["strategies"])}
    seen = {}
    dup_same = dup_diff = flipped = 0
    differing = []
    statuses = collections.Counter()
    commits = set()
    for shard in sorted((here / "shards" / prefix / "results").glob("shard-*")):
        summary = json.loads((shard / "summary.json").read_text())
        commits.add(summary["code_version"]["git_commit"][:7])
        if summary["completed_matches"] != summary["planned_matches"] or summary.get("status") != "ok":
            print(f"  {prefix}/{shard.name}: {summary['completed_matches']} of {summary['planned_matches']}, "
                  f"status {summary.get('status')}")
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
    out = here / "results" / prefix
    out.mkdir(parents=True, exist_ok=True)
    with (out / "matches.jsonl").open("w") as w:
        for key in sorted(seen, key=lambda k: (order[k[0]], order[k[1]], k[2])):
            w.write(seen[key][1] + "\n")
    print(f"{prefix}: merged {len(seen)} matches (expected {expected}); duplicates identical {dup_same}, "
          f"differing {dup_diff}; orientation flipped {flipped}; run statuses {dict(statuses)}; commits {sorted(commits)}")
    for key, first, second in differing[:10]:
        print(f"    differs: {key} {first} vs {second}")

for result in sorted((here / "baselines" / "results").glob("*")):
    summary = json.loads((result / "summary.json").read_text())
    outcome = collections.Counter()
    with (result / "matches.jsonl").open() as f:
        for line in f:
            m = json.loads(line)
            outcome.update([m["status_a"], m["status_b"]])
    print(f"baselines {result.name}: {summary['completed_matches']} of {summary['planned_matches']}, "
          f"status {summary.get('status')}, commit {summary['code_version']['git_commit'][:7]}, statuses {dict(outcome)}")

"""What the programs of the no-punisher field (np), the paper's main tournament
since 2026-12-14, do when no simulation answers: the no-answer probe of
run_runs.sh plays the field at stop probability 1/1, where every simulate call
returns Nothing. A run's simulate calls are then the calls the program makes
before it decides without any answer (questions and their repetitions
together), and its action is its default. Per model and overall.

Usage: python3 -I probe_report.py <run folder>
"""

import collections
import json
import statistics
import sys
from pathlib import Path

here = Path(sys.argv[1])
MODELS = {"claude-opus-5-5": "Opus", "claude-sonnet-5-5": "Sonnet", "gemini-4-neon": "Neon",
          "gpt-6-astra": "Astra", "gpt-6.1-sol": "Sol"}
calls = collections.defaultdict(list)
actions = collections.defaultdict(collections.Counter)
statuses = collections.Counter()
with (here / "probe" / "results" / "matches.jsonl").open() as f:
    for line in f:
        m = json.loads(line)
        for side in "ab":
            sid = m[f"strategy_{side}_id"]
            statuses[m[f"status_{side}"]] += 1
            calls[sid].append(m[f"simulate_calls_{side}"])
            actions[sid][m[f"scored_action_{side}"]] += 1
print(f"runs: {sum(statuses.values())}, statuses {dict(statuses)}")
typical = {s: statistics.median(c) for s, c in calls.items()}
default = {s: a.most_common(1)[0][0] for s, a in actions.items()}
assert all(len(a) == 1 for a in actions.values()), "a program's default varies"
for m, name in list(MODELS.items()) + [("", "all")]:
    group = [s for s in calls if s.startswith("np-" + m)]
    print(f"  {name:7s} {len(group):3d} programs: calls when nothing answers median {statistics.median(typical[s] for s in group):g}, "
          f"range {min(typical[s] for s in group):g} to {max(typical[s] for s in group):g}; "
          f"defect then: {sum(default[s] == 'defect' for s in group)}")

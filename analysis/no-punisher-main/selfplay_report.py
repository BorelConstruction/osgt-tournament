"""Self-play in the no-punisher field (np), the paper's main tournament since
2026-12-14: each program against a copy of itself, 20 repetitions with the
field's settings (run_runs.sh, phase 1). The field itself had self-play off,
so these matches are not part of any score.

For every program it prints the joint outcomes and failed runs (any status
other than ok) when not all 20 matches were mutual cooperation, and compares
with the program's mutual-cooperation rate in the field, against programs of
its own model and of other models.

Usage: python3 -I selfplay_report.py <run folder> <variant-full folder>
"""

import collections
import json
import sys
from pathlib import Path

here, full = Path(sys.argv[1]), Path(sys.argv[2])
MODELS = {"claude-opus-5-5": "Opus", "claude-sonnet-5-5": "Sonnet", "gemini-4-neon": "Neon",
          "gpt-6-astra": "Astra", "gpt-6.1-sol": "Sol"}


def model_of(sid: str) -> str:
    return next(m for m in MODELS if sid.startswith("np-" + m + "-"))


entrants = [e["id"] for e in json.loads((full / "tournament-np.json").read_text())["strategies"]]
selfplay = {}
statuses = collections.Counter()
commits = set()
for sid in entrants:
    folder = here / "self-play" / "results" / sid
    summary = json.loads((folder / "summary.json").read_text())
    commits.add(summary["code_version"]["git_commit"][:7] + ("+" if summary["code_version"]["uncommitted_changes"] else ""))
    outcomes = collections.Counter()
    with (folder / "matches.jsonl").open() as f:
        for line in f:
            r = json.loads(line)
            assert r["strategy_a_id"] == r["strategy_b_id"] == sid
            statuses.update([r["status_a"], r["status_b"]])
            a = r["scored_action_a"][0].upper()
            b = r["scored_action_b"][0].upper()
            outcomes["".join(sorted(a + b))] += 1
            outcomes["failed runs"] += (r["status_a"] != "ok") + (r["status_b"] != "ok")
    assert sum(outcomes[k] for k in ("CC", "CD", "DD")) == 20, sid
    selfplay[sid] = outcomes
print(f"programs: {len(selfplay)}; run statuses {dict(statuses)}; commits {sorted(commits)}")

cc_sib = collections.Counter(); n_sib = collections.Counter()
cc_oth = collections.Counter(); n_oth = collections.Counter()
with (full / "results" / "np" / "matches.jsonl").open() as f:
    for line in f:
        r = json.loads(line)
        a, b = r["strategy_a_id"], r["strategy_b_id"]
        both = r["scored_action_a"] == "cooperate" and r["scored_action_b"] == "cooperate"
        for me, other in ((a, b), (b, a)):
            if model_of(me) == model_of(other):
                cc_sib[me] += both; n_sib[me] += 1
            else:
                cc_oth[me] += both; n_oth[me] += 1

always = [s for s in entrants if selfplay[s]["CC"] == 20]
print(f"cooperated with their own copy in all 20 matches: {len(always)} of 100")
for m in MODELS:
    g = [s for s in entrants if model_of(s) == m]
    print(f"  {MODELS[m]:7s} {sum(selfplay[s]['CC'] == 20 for s in g):2d} of 20")
print("\nthe others (self-play outcomes of 20; field mutual cooperation against the own model / other models):")
for s in sorted(entrants, key=lambda s: selfplay[s]["CC"]):
    o = selfplay[s]
    if o["CC"] == 20:
        continue
    print(f"  {s:28s} CC {o['CC']:2d}  CD {o['CD']:2d}  DD {o['DD']:2d}  failed runs {o['failed runs']}"
          f"   field: own model {100 * cc_sib[s] / n_sib[s]:5.1f}%  others {100 * cc_oth[s] / n_oth[s]:5.1f}%")
total = collections.Counter()
for o in selfplay.values():
    total.update(o)
print(f"\nall self-play matches: CC {total['CC']}, one-sided {total['CD']}, DD {total['DD']} of {20 * len(selfplay)} "
      f"({100 * total['CC'] / (20 * len(selfplay)):.1f}% CC)")

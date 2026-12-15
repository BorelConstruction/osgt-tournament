"""Each variant's programs against the main tournament's programs, from
Rebeca's mixed tournaments 006-008 (osgt-strategy d75cb1f). Each holds 100
variant programs, the 100 originals and the 7 baselines, all against all.

Here every program is scored only against the 100 originals, so all four
groups face the same opponents:
  originals   mean payoff per match against the other 99 originals
  variant x   mean payoff per match against the 100 originals
Scored with T = 3 and T = 4 by rescoring the scored actions (exact).
Opponents are fixed here, so the 95% intervals resample programs within each
group (2,000 draws). The original-vs-original matches are the same in all
three tournaments; the script checks that.

Usage: python3 -I common_field.py <osgt-strategy root>
"""

import collections
import gzip
import json
import random
import statistics
import sys
from pathlib import Path

PAY = {3: {"CC": (2, 2), "CD": (0, 3), "DC": (3, 0), "DD": (1, 1)},
       4: {"CC": (2, 2), "CD": (0, 4), "DC": (4, 0), "DD": (1, 1)}}
MODELS = [("opus", "claude-opus-5-5"), ("sonnet", "claude-sonnet-5-5"), ("neon", "gemini-4-neon"),
          ("astra", "gpt-6-astra"), ("sol", "gpt-6.1-sol")]
TOURNAMENTS = [("np", "006-no-punisher", "hidden, T=3"), ("ep", "007-more-exploit-payoff", "shown, T=4"),
               ("npep", "008-no-punisher-exploit4", "hidden, T=4")]
mean = statistics.fmean


def model_of(sid):
    for short, key in MODELS:
        if key in sid:
            return short
    raise ValueError(sid)


def is_original(sid):
    return not sid.startswith(("np-", "ep-", "npep-", "baseline-"))


root = Path(sys.argv[1])
rng = random.Random(20261214)
orig_matches = {}
scores = {}  # (group, t) -> {program: mean vs originals}
outcomes = {}
for prefix, folder, label in TOURNAMENTS:
    total = {t: collections.Counter() for t in (3, 4)}
    count = collections.Counter()
    mine = collections.Counter()
    oo = {}
    statuses = collections.Counter()
    with gzip.open(root / "tournaments" / folder / "results" / "matches.jsonl.gz", "rt") as f:
        for line in f:
            m = json.loads(line)
            a, b = m["strategy_a_id"], m["strategy_b_id"]
            xy = m["scored_action_a"][0].upper() + m["scored_action_b"][0].upper()
            statuses.update([m["status_a"], m["status_b"]])
            if is_original(a) and is_original(b):
                oo[(a, b, m["repetition"])] = xy
            for me, other, pair in ((a, b, xy), (b, a, xy[::-1])):
                if not is_original(other) or me.startswith("baseline-"):
                    continue
                if not (is_original(me) or me.startswith(prefix + "-")):
                    continue
                for t in (3, 4):
                    total[t][me] += PAY[t][pair][0]
                count[me] += 1
                if me.startswith(prefix + "-"):
                    mine[pair] += 1
    orig_matches[prefix] = oo
    groups = {"orig": [x for x in count if is_original(x)], prefix: [x for x in count if x.startswith(prefix + "-")]}
    assert len(groups["orig"]) == 100 and len(groups[prefix]) == 100, {g: len(v) for g, v in groups.items()}
    assert {count[x] for x in groups["orig"]} == {990} and {count[x] for x in groups[prefix]} == {1000}
    for group, ids in groups.items():
        for t in (3, 4):
            scores.setdefault((group, t), {})
            for x in ids:
                value = total[t][x] / count[x]
                if group == "orig" and x in scores[(group, t)]:
                    assert abs(scores[(group, t)][x] - value) < 1e-12, (x, prefix)
                scores[(group, t)][x] = value
    outcomes[prefix] = mine
    print(f"{folder}: {sum(statuses.values()) // 2} matches, run statuses {dict(statuses)}")

keys = list(orig_matches)
same = sum(orig_matches[keys[0]].get(k) == v for k, v in orig_matches[keys[1]].items())
same2 = sum(orig_matches[keys[0]].get(k) == v for k, v in orig_matches[keys[2]].items())
print(f"original-vs-original matches equal across 006/007/008: {same} and {same2} of {len(orig_matches[keys[0]])}")

o = collections.Counter()
for (a, b, r), xy in orig_matches[keys[0]].items():
    o[xy] += 1
    o[xy[::-1]] += 1
n = sum(o.values())
print(f"\noutcomes against the originals (from the scored side), CC / CD / DC / DD:")
print(f"  {'originals':<24} " + " / ".join(f"{100 * o[k] / n:4.1f}" for k in ("CC", "CD", "DC", "DD")))
for prefix, folder, label in TOURNAMENTS:
    c = outcomes[prefix]
    n = sum(c.values())
    print(f"  {label + ' (' + prefix + ')':<24} " + " / ".join(f"{100 * c[k] / n:4.1f}" for k in ("CC", "CD", "DC", "DD")))


def boot_diff(x, y, draws=2000):
    est = mean(x) - mean(y)
    d = sorted(mean(rng.choices(x, k=len(x))) - mean(rng.choices(y, k=len(y))) for _ in range(draws))
    return est, d[int(0.025 * draws)], d[int(0.975 * draws) - 1]


for t in (3, 4):
    print(f"\nmean payoff per match against the 100 originals, scored with T={t}")
    print(f"  {'':<24} {'all':>6} " + " ".join(f"{m:>6}" for m, _ in MODELS) + "   all minus originals")
    base = scores[("orig", t)]
    rows = [("originals (shown, T=3)", "orig")] + [(f"{label} ({p})", p) for p, _, label in TOURNAMENTS]
    for name, group in rows:
        s = scores[(group, t)]
        per = [mean(v for x, v in s.items() if model_of(x) == m) for m, _ in MODELS]
        diff = ""
        if group != "orig":
            est, lo, hi = boot_diff(list(s.values()), list(base.values()))
            diff = f"   {est:+.3f} [{lo:+.3f}, {hi:+.3f}]"
        print(f"  {name:<24} {mean(s.values()):>6.3f} " + " ".join(f"{v:>6.3f}" for v in per) + diff)
    print("  temptation, hidden (npep - np): {:+.3f} [{:+.3f}, {:+.3f}]".format(
        *boot_diff(list(scores[("npep", t)].values()), list(scores[("np", t)].values()))))
    print("  hiding PunishBot at T=4 (npep - ep): {:+.3f} [{:+.3f}, {:+.3f}]".format(
        *boot_diff(list(scores[("npep", t)].values()), list(scores[("ep", t)].values()))))

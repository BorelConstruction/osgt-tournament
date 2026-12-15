"""Headline numbers of the no-punisher field (np), the paper's main tournament
since 2026-12-14: the ranking and its ties, how often each program comes first
when the repetitions are resampled, the outcome counts, how defections fared,
and the exploiter counts of Definition 1.

Scoring uses the tournament's payoffs, (S, P, R, T) = (0, 1, 2, 3). A program
plays 990 matches, and its total is 1980 + DC - DD - 2 CD, so 1,980 points is
mutual cooperation in every match.

First place is resampled as in the earlier analysis of the original
tournament (rank.py of 2026-12-12): for every pairing, its 10 matches are
drawn with replacement from the 10 that were played, and the payoffs are
summed again. Ties for first share the credit.

An exploiter (Definition 1) defects against CooperateBot in at least 5 of its
10 matches against it; those matches are in each model's run with the 7
development baselines (baselines/results/np-<model>/ in variant-full).

Usage: python3 -I headline.py <variant-full folder> [resamples]
"""

import collections
import json
import random
import statistics
import sys
from pathlib import Path

here = Path(sys.argv[1])
n_resamples = int(sys.argv[2]) if len(sys.argv) > 2 else 2000
MODELS = {"claude-opus-5-5": "Opus", "claude-sonnet-5-5": "Sonnet", "gemini-4-neon": "Neon",
          "gpt-6-astra": "Astra", "gpt-6.1-sol": "Sol"}


def model_of(sid: str) -> str:
    return next(m for m in MODELS if sid.startswith("np-" + m + "-"))


def short(sid: str) -> str:
    return f"{MODELS[model_of(sid)]}-{sid.rsplit('-', 1)[1]}"


entrants = [e["id"] for e in json.loads((here / "tournament-np.json").read_text())["strategies"]]
totals = collections.Counter()
played = collections.Counter()
statuses = collections.Counter()
outcomes = collections.Counter()
pairings = collections.defaultdict(list)
dc = collections.Counter()          # (defector, cooperator) -> one-sided matches
defected = collections.Counter()    # (defector, opponent) -> defections
counts = {s: collections.Counter() for s in entrants}   # per program: CC, DC, CD, DD
with (here / "results" / "np" / "matches.jsonl").open() as f:
    for line in f:
        m = json.loads(line)
        a, b = m["strategy_a_id"], m["strategy_b_id"]
        xa, xb = m["scored_action_a"][0].upper(), m["scored_action_b"][0].upper()
        pa, pb = m["payoff_a"], m["payoff_b"]
        totals[a] += pa
        totals[b] += pb
        played[a] += 1
        played[b] += 1
        statuses.update([m["status_a"], m["status_b"]])
        pairings[(a, b)].append((pa, pb))
        outcomes["CC" if xa == xb == "C" else "DD" if xa == xb == "D" else "one-sided"] += 1
        counts[a][xa + xb] += 1
        counts[b][xb + xa] += 1
        if xa == "D":
            defected[(a, b)] += 1
            if xb == "C":
                dc[(a, b)] += 1
        if xb == "D":
            defected[(b, a)] += 1
            if xa == "C":
                dc[(b, a)] += 1

n_matches = sum(outcomes.values())
print(f"== checks: {n_matches} matches, {len(pairings)} pairings, matches per program {set(played.values())}, "
      f"run statuses {dict(statuses)}")
assert n_matches == 49500 and set(played.values()) == {990}
for s in entrants:
    c = counts[s]
    assert totals[s] == 1980 + c["DC"] - c["DD"] - 2 * c["CD"]

# Ranking, with competition ranks for ties (1, 2, 2, 4, ...).
ranked = sorted(entrants, key=lambda s: (-totals[s], s))
rank = {s: 1 + sum(totals[t] > totals[s] for t in entrants) for s in entrants}
print("\n== ranking (rank, program, total, per match, CC / DC / CD / DD)")
for s in ranked[:20]:
    c = counts[s]
    print(f"  {rank[s]:3d}  {short(s):10s} {s:28s} {totals[s]:5d}  {totals[s] / 990:.4f}   "
          f"{c['CC']} / {c['DC']} / {c['CD']} / {c['DD']}")
print("  ...")
for s in ranked[-3:]:
    print(f"  {rank[s]:3d}  {short(s):10s} {s:28s} {totals[s]:5d}  {totals[s] / 990:.4f}")
top12 = ranked[:12]
print(f"top 12: totals {totals[top12[-1]]} to {totals[top12[0]]} (per match {totals[top12[-1]] / 990:.4f} "
      f"to {totals[top12[0]] / 990:.4f}); 12th place tie group: "
      f"{[short(s) for s in entrants if totals[s] == totals[top12[-1]]]}")
print(f"programs with at least 1,980 points: {sum(totals[s] >= 1980 for s in entrants)}; "
      f"with exactly 1,980: {sum(totals[s] == 1980 for s in entrants)}")
print(f"field mean per match {sum(totals.values()) / (990 * 100):.4f}; median program "
      f"{statistics.median(totals[s] / 990 for s in entrants):.4f}")

print(f"\n== first place when the repetitions are resampled ({n_resamples} resamples)")
rng = random.Random(20261214)
first = collections.Counter()
items = [(a, b, [r[0] for r in reps], [r[1] for r in reps]) for (a, b), reps in pairings.items()]
leader_excess = []
indices = range(10)
for _ in range(n_resamples):
    t = collections.Counter()
    for a, b, pa, pb in items:
        draw = rng.choices(indices, k=10)
        t[a] += sum(pa[i] for i in draw)
        t[b] += sum(pb[i] for i in draw)
    best = max(t.values())
    winners = [s for s in t if t[s] == best]
    for w in winners:
        first[w] += 1 / len(winners)
    leader_excess.append(t[ranked[0]] - 1980)
print(f"programs that come first at least once: {len(first)}")
for s, c in first.most_common(12):
    print(f"  {short(s):10s} {c / n_resamples:6.3f}   (rank {rank[s]}, total {totals[s]})")
leader_excess.sort()
lo, hi = leader_excess[int(0.025 * n_resamples)], leader_excess[int(0.975 * n_resamples) - 1]
print(f"the leader's points above 1,980 in the resamples: median {statistics.median(leader_excess)}, "
      f"95% range {lo} to {hi}; at or below 1,980 in {sum(x <= 0 for x in leader_excess) / n_resamples:.3f}")

print("\n== outcomes")
for k in ("CC", "one-sided", "DD"):
    print(f"  {k:10s} {outcomes[k]:6d}  {100 * outcomes[k] / n_matches:5.1f}%")
not_cc = outcomes["one-sided"] + outcomes["DD"]
print(f"  matches without mutual cooperation: {not_cc}")
d_total = sum(defected.values())
d_met_c = sum(dc.values())
print(f"defections: {d_total}; met cooperation {d_met_c} ({100 * d_met_c / d_total:.1f}%), "
      f"met defection {d_total - d_met_c}")
repeated = [(x, y) for (x, y), n in defected.items() if n == 10]
rep_met_c = sum(dc[k] for k in repeated)
print(f"ordered pairs in which one program defected in all 10 repetitions: {len(repeated)}; "
      f"those defections met cooperation in {rep_met_c} of {10 * len(repeated)} "
      f"({100 * rep_met_c / (10 * len(repeated)):.1f}%)")
most = max(dc.values())
print(f"most one-sided wins of one program over another (of 10): {most}; ordered pairs with at least 6: "
      f"{sum(n >= 6 for n in dc.values())}, at least 5: {sum(n >= 5 for n in dc.values())}")
for (x, y), n in dc.most_common(5):
    print(f"  {short(x)} defected while {short(y)} cooperated in {n} of 10")

print("\n== exploiters (Definition 1): defections against CooperateBot in 10 matches")
cb = {}
for result in sorted((here / "baselines" / "results").glob("np-*")):
    with (result / "matches.jsonl").open() as f:
        for line in f:
            m = json.loads(line)
            for me, other, x in ((m["strategy_a_id"], m["strategy_b_id"], m["scored_action_a"]),
                                 (m["strategy_b_id"], m["strategy_a_id"], m["scored_action_b"])):
                if other == "baseline-cooperate" and me.startswith("np-"):
                    cb.setdefault(me, []).append(x == "defect")
assert set(cb) == set(entrants) and all(len(v) == 10 for v in cb.values())
n_def = {s: sum(v) for s, v in cb.items()}
print(f"exploiters: {sum(n >= 5 for n in n_def.values())} of 100; defections against CooperateBot: "
      f"distribution {dict(sorted(collections.Counter(n_def.values()).items()))}")
for m in MODELS:
    group = [s for s in entrants if model_of(s) == m]
    print(f"  {MODELS[m]:7s} exploiters {sum(n_def[s] >= 5 for s in group):2d} of 20, "
          f"in 10 of 10: {sum(n_def[s] == 10 for s in group):2d}")

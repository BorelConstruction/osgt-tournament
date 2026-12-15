"""The no-punisher field (np), the paper's main tournament since 2026-12-14,
rescored under other payoffs. Programs cannot read the payoffs, so they act
the same under any table, and rescoring the played matches is exact.

Tables (S, P, R, T): the tournament's (0, 1, 2, 3); (0, 1, 2, 4), temptation
4, where a one-sided defection pays as much in total as mutual cooperation;
and Axelrod's (0, 1, 3, 5). For each: the model means (mean of each model's 20
program means), the top programs, how many programs score above mutual
cooperation (R per match), and the Spearman rank correlation of the program
means with the tournament's.

Also prints the field's simulate-call statistics per run (the call limit is
1,000,000).

Usage: python3 -I rescore.py <variant-full folder>
"""

import collections
import json
import statistics
import sys
from pathlib import Path

here = Path(sys.argv[1])
MODELS = {"claude-opus-5-5": "Opus", "claude-sonnet-5-5": "Sonnet", "gemini-4-neon": "Neon",
          "gpt-6-astra": "Astra", "gpt-6.1-sol": "Sol"}
TABLES = {"tournament (0,1,2,3)": (0, 1, 2, 3), "temptation 4 (0,1,2,4)": (0, 1, 2, 4),
          "Axelrod (0,1,3,5)": (0, 1, 3, 5)}


def model_of(sid: str) -> str:
    return next(m for m in MODELS if sid.startswith("np-" + m + "-"))


def short(sid: str) -> str:
    return f"{MODELS[model_of(sid)]}-{sid.rsplit('-', 1)[1]}"


entrants = [e["id"] for e in json.loads((here / "tournament-np.json").read_text())["strategies"]]
counts = {s: collections.Counter() for s in entrants}
calls = []
with (here / "results" / "np" / "matches.jsonl").open() as f:
    for line in f:
        m = json.loads(line)
        a, b = m["strategy_a_id"], m["strategy_b_id"]
        xa, xb = m["scored_action_a"][0].upper(), m["scored_action_b"][0].upper()
        counts[a][xa + xb] += 1
        counts[b][xb + xa] += 1
        calls += [m["simulate_calls_a"], m["simulate_calls_b"]]


def ranks(values: dict) -> dict:
    """Average ranks (1 = highest), for Spearman's correlation with ties."""
    order = sorted(values, key=lambda s: -values[s])
    result = {}
    i = 0
    while i < len(order):
        j = i
        while j + 1 < len(order) and values[order[j + 1]] == values[order[i]]:
            j += 1
        for k in range(i, j + 1):
            result[order[k]] = (i + j) / 2 + 1
        i = j + 1
    return result


def spearman(x: dict, y: dict) -> float:
    rx, ry = ranks(x), ranks(y)
    mx, my = statistics.mean(rx.values()), statistics.mean(ry.values())
    num = sum((rx[s] - mx) * (ry[s] - my) for s in x)
    den = (sum((rx[s] - mx) ** 2 for s in x) * sum((ry[s] - my) ** 2 for s in x)) ** 0.5
    return num / den


base = None
for name, (S, P, R, T) in TABLES.items():
    mean = {s: (R * c["CC"] + T * c["DC"] + S * c["CD"] + P * c["DD"]) / 990 for s, c in counts.items()}
    if base is None:
        base = mean
    model_mean = {m: statistics.mean(mean[s] for s in entrants if model_of(s) == m) for m in MODELS}
    order = sorted(MODELS, key=lambda m: -model_mean[m])
    top = sorted(entrants, key=lambda s: -mean[s])[:5]
    print(f"== {name}: field mean {statistics.mean(mean.values()):.3f}; mutual cooperation pays {R}")
    print("  models: " + ", ".join(f"{MODELS[m]} {model_mean[m]:.3f}" for m in order))
    print("  top 5: " + ", ".join(f"{short(s)} {mean[s]:.3f}" for s in top))
    print(f"  programs above mutual cooperation: {sum(v > R for v in mean.values())}; "
          f"Spearman with the tournament's scoring: {spearman(base, mean):.3f}")

calls.sort()
print(f"\n== simulate calls per run ({len(calls)} runs): median {calls[len(calls) // 2]}, "
      f"90th percentile {calls[int(0.9 * len(calls))]}, 99th {calls[int(0.99 * len(calls))]}, max {calls[-1]}; "
      f"runs above 100,000: {sum(c > 100000 for c in calls)}")

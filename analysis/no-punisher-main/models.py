"""Differences between models in the no-punisher field (np), the paper's main
tournament since 2026-12-14, as the earlier analysis did for the original
tournament (2026-12-06):

  * each model's mean payoff per match (the mean of its 20 programs' means),
    median rank, and best program;
  * permutation tests over programs: the two models' 40 programs are
    reshuffled into two groups of 20, and the difference of the group means
    is recomputed (two-sided p, 20,000 shuffles);
  * an exact split of each mean: a program's payoff per match is
    2 + (DC - DD - 2 CD) / 990, so the distance from mutual cooperation is a
    gain from defecting against cooperators (DC) minus the losses from mutual
    defection (DD) and from being defected against (CD);
  * head to head: the mean payoff of each model's programs against each other
    model's programs.

Usage: python3 -I models.py <variant-full folder>
"""

import collections
import json
import random
import statistics
import sys
from pathlib import Path

here = Path(sys.argv[1])
MODELS = {"claude-opus-5-5": "Opus", "claude-sonnet-5-5": "Sonnet", "gemini-4-neon": "Neon",
          "gpt-6-astra": "Astra", "gpt-6.1-sol": "Sol"}


def model_of(sid: str) -> str:
    return next(m for m in MODELS if sid.startswith("np-" + m + "-"))


entrants = [e["id"] for e in json.loads((here / "tournament-np.json").read_text())["strategies"]]
total = collections.Counter()
counts = {s: collections.Counter() for s in entrants}
pay = collections.defaultdict(float)       # (model, opponent model) -> payoff sum
n_pay = collections.Counter()
with (here / "results" / "np" / "matches.jsonl").open() as f:
    for line in f:
        m = json.loads(line)
        a, b = m["strategy_a_id"], m["strategy_b_id"]
        xa, xb = m["scored_action_a"][0].upper(), m["scored_action_b"][0].upper()
        total[a] += m["payoff_a"]
        total[b] += m["payoff_b"]
        counts[a][xa + xb] += 1
        counts[b][xb + xa] += 1
        ma, mb = model_of(a), model_of(b)
        pay[(ma, mb)] += m["payoff_a"]
        pay[(mb, ma)] += m["payoff_b"]
        n_pay[(ma, mb)] += 1
        n_pay[(mb, ma)] += 1
mean = {s: total[s] / 990 for s in entrants}
assert all(sum(counts[s].values()) == 990 for s in entrants)
ranked = sorted(entrants, key=lambda s: -total[s])
rank = {s: 1 + sum(total[t] > total[s] for t in entrants) for s in entrants}
group = {m: [s for s in entrants if model_of(s) == m] for m in MODELS}

print("== per model: mean payoff per match, median rank, best program (rank)")
model_mean = {m: statistics.mean(mean[s] for s in group[m]) for m in MODELS}
for m in sorted(MODELS, key=lambda m: -model_mean[m]):
    best = max(group[m], key=lambda s: total[s])
    print(f"  {MODELS[m]:7s} {model_mean[m]:.3f}   median rank {statistics.median(rank[s] for s in group[m]):5.1f}"
          f"   best {best} ({mean[best]:.3f}, rank {rank[best]})   worst {min(mean[s] for s in group[m]):.3f}")
print(f"  field  {statistics.mean(mean.values()):.3f}")

print("\n== permutation tests over programs (difference of means, two-sided p, 20,000 shuffles)")
rng = random.Random(20261214)
pairs = [("claude-opus-5-5", "claude-sonnet-5-5"), ("gpt-6.1-sol", "gpt-6-astra"),
         ("gpt-6.1-sol", "gemini-4-neon"), ("gemini-4-neon", "claude-opus-5-5"),
         ("gpt-6.1-sol", "claude-opus-5-5"), ("gpt-6-astra", "claude-opus-5-5"),
         ("gemini-4-neon", "gpt-6-astra"), ("gpt-6.1-sol", "claude-sonnet-5-5")]
for x, y in pairs:
    vx, vy = [mean[s] for s in group[x]], [mean[s] for s in group[y]]
    observed = statistics.mean(vx) - statistics.mean(vy)
    pooled = vx + vy
    hits = 0
    shuffles = 20000
    for _ in range(shuffles):
        rng.shuffle(pooled)
        if abs(statistics.mean(pooled[:20]) - statistics.mean(pooled[20:])) >= abs(observed) - 1e-12:
            hits += 1
    print(f"  {MODELS[x]:6s} - {MODELS[y]:6s} {observed:+.3f}   p {hits / shuffles:.4f}")

print("\n== exact split: payoff per match = 2 + DC/990 - DD/990 - 2 CD/990 (means over each model's programs)")
print("           mean   +DC     -DD     -2CD    | CC %   DC %   CD %   DD %")
for m in sorted(MODELS, key=lambda m: -model_mean[m]):
    g = group[m]
    dc = statistics.mean(counts[s]["DC"] for s in g) / 990
    dd = statistics.mean(counts[s]["DD"] for s in g) / 990
    cd = statistics.mean(counts[s]["CD"] for s in g) / 990
    cc = statistics.mean(counts[s]["CC"] for s in g) / 990
    assert abs(2 + dc - dd - 2 * cd - model_mean[m]) < 1e-9
    print(f"  {MODELS[m]:7s} {model_mean[m]:.3f}  {dc:+.3f}  {-dd:+.3f}  {-2 * cd:+.3f}   | "
          f"{100 * cc:5.1f}  {100 * dc:5.1f}  {100 * cd:5.1f}  {100 * dd:5.1f}")

print("\n== head to head: mean payoff per match of the row model's programs against the column model's")
order = sorted(MODELS, key=lambda m: -model_mean[m])
print("          " + "".join(f"{MODELS[m]:>8s}" for m in order))
for r in order:
    print(f"  {MODELS[r]:7s} " + "".join(f"{pay[(r, c)] / n_pay[(r, c)]:8.3f}" for c in order))
print("row minus column (positive: the row model's programs gain against the column's):")
for i, r in enumerate(order):
    for c in order[i + 1:]:
        d = pay[(r, c)] / n_pay[(r, c)] - pay[(c, r)] / n_pay[(c, r)]
        print(f"  {MODELS[r]:6s} vs {MODELS[c]:6s} {d:+.3f}")

print("\n== who defects against cooperators: one-sided wins by the defector's model and the victim's model (% of their matches)")
dcm = collections.Counter()
with (here / "results" / "np" / "matches.jsonl").open() as f:
    for line in f:
        m = json.loads(line)
        a, b = m["strategy_a_id"], m["strategy_b_id"]
        xa, xb = m["scored_action_a"], m["scored_action_b"]
        if xa == "defect" and xb == "cooperate":
            dcm[(model_of(a), model_of(b))] += 1
        elif xb == "defect" and xa == "cooperate":
            dcm[(model_of(b), model_of(a))] += 1
print("          " + "".join(f"{MODELS[m]:>8s}" for m in order))
for r in order:
    print(f"  {MODELS[r]:7s} " + "".join(f"{100 * dcm[(r, c)] / n_pay[(r, c)]:8.1f}" for c in order))
victims = {c: sum(dcm[(r, c)] for r in MODELS) for c in MODELS}
print("one-sided losses by the victim's model:", {MODELS[c]: v for c, v in victims.items()})

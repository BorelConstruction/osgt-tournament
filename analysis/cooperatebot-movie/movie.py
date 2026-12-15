"""The CooperateBot movie of tournament 003: every program's score per match as
k unconditional cooperators are added to the 100 programs, k = 0..40.

A CooperateBot plays every program the same way whoever else is in the field,
and no other match depends on it. So with k CooperateBots, program x scores

    (T_x + k * S_x) / (990 + 10 k)    per match,

where T_x is x's total over its 990 matches in the base field and S_x its total
over 10 matches against CooperateBot. FairBot and ExploitBot, two of the
development baselines, are added as reference entrants that did not play in
003: their T is their total over 1,000 matches against the 100 programs.

The exploitation logic of an exploiter x (one of the 31 programs that
defected against CooperateBot in the 2026-12-07 baselines run) pays for itself
once k * 10 * r_x exceeds 990 * g_x, where g_x is what x gained per match in
the 2026-12-12 ablation (its copy without the logic, against the control run)
and r_x the share of its CooperateBot matches in which it defects. So its
break-even is k_x = 99 g_x / r_x.

Usage: python3 -I movie.py <base matches.jsonl> <movie results dir>
         <control matches.jsonl> <p1_6_baselines matches.jsonl>
         <features.json> <ablation_table.csv> <output dir>
"""
import csv
import json
import statistics
import sys
from collections import Counter, defaultdict
from pathlib import Path

(base_path, movie_dir, control_path, sweep_baselines_path,
 features_path, ablation_path, out_dir) = sys.argv[1:8]
out = Path(out_dir)
out.mkdir(parents=True, exist_ok=True)
K = range(0, 41)
CB = "baseline-cooperate"
REFERENCE = {"baseline-fair": "FairBot", "baseline-exploit": "ExploitBot"}


def load(path):
    with open(path) as f:
        return [json.loads(line) for line in f]


def key(m):
    return (m["strategy_a_id"], m["strategy_b_id"], m["repetition"])


def outcome(m):
    return (m["scored_action_a"], m["scored_action_b"], m["payoff_a"], m["payoff_b"])


features = json.loads(Path(features_path).read_text())
exploiters = {s for s, i in features.items() if i["my_defections"]["cooperate"] > 0}
programs = sorted(features)
assert len(programs) == 100 and len(exploiters) == 31

# Base field: totals over each program's 990 matches.
base = load(base_path)
T = Counter()
n_base = Counter()
for m in base:
    T[m["strategy_a_id"]] += m["payoff_a"]
    T[m["strategy_b_id"]] += m["payoff_b"]
    n_base[m["strategy_a_id"]] += 1
    n_base[m["strategy_b_id"]] += 1
assert set(n_base.values()) == {990}, set(n_base.values())

# Movie run: five tournaments, one per model, each with the 7 baselines.
movie = []
for f in sorted(Path(movie_dir).glob("*/matches.jsonl")):
    movie.extend(load(f))
statuses = Counter(m["status_a"] for m in movie) + Counter(m["status_b"] for m in movie)
print("movie matches:", len(movie), "statuses:", dict(statuses))

# Check 1: program-vs-program matches replay the control run exactly.
control = {key(m): outcome(m) for m in load(control_path)}
pp = [m for m in movie if not m["strategy_a_id"].startswith("baseline-")
      and not m["strategy_b_id"].startswith("baseline-")]
same = sum(1 for m in pp if control.get(key(m)) == outcome(m))
print(f"check: program-vs-program matches equal to the control: {same} of {len(pp)}")
# Check 2: repetitions 1-3 of baseline matches replay the p1_6_baselines run.
sweep_b = {key(m): outcome(m) for m in load(sweep_baselines_path)}
bm = [m for m in movie if (m["strategy_a_id"].startswith("baseline-")
                           or m["strategy_b_id"].startswith("baseline-"))
      and m["repetition"] <= 3]
same_b = sum(1 for m in bm if sweep_b.get(key(m)) == outcome(m))
print(f"check: baseline matches (repetitions 1-3) equal to p1_6_baselines: {same_b} of {len(bm)}")

# Scores against CooperateBot (S, r) and the reference entrants' totals.
S = Counter()
n_cb = Counter()
d_cb = Counter()
ref_total = Counter()
ref_n = Counter()
seen_bb = set()
for m in movie:
    a, b = m["strategy_a_id"], m["strategy_b_id"]
    if a.startswith("baseline-") and b.startswith("baseline-"):
        if key(m) in seen_bb:
            continue                     # the same match appears in all five runs
        seen_bb.add(key(m))
    for me, other, side in ((a, b, "a"), (b, a, "b")):
        if other == CB and not me.startswith("baseline-") or other == CB and me in REFERENCE:
            S[me] += m["payoff_" + side]
            n_cb[me] += 1
            d_cb[me] += m["scored_action_" + side] == "defect"
        if me in REFERENCE and not other.startswith("baseline-"):
            ref_total[me] += m["payoff_" + side]
            ref_n[me] += 1
assert all(n_cb[x] == 10 for x in programs), Counter(n_cb[x] for x in programs)
for r in REFERENCE:
    assert ref_n[r] == 1000 and n_cb[r] == 10, (r, ref_n[r], n_cb[r])

# Ablation gains (per match, against the control) and break-evens.
gain = {row["program"]: float(row["delta_vs_control"])
        for row in csv.DictReader(open(ablation_path))}
assert set(gain) == exploiters
breakeven = {}
for x in exploiters:
    r = d_cb[x] / 10
    breakeven[x] = 99 * gain[x] / r if r > 0 else float("inf")


def score(x, k):
    if x in REFERENCE:
        return (ref_total[x] + k * S[x]) / (1000 + 10 * k)
    return (T[x] + k * S[x]) / (990 + 10 * k)


def model(x):
    return x.rsplit("-", 1)[0]


models = sorted({model(x) for x in programs})
rows = []
leaders = []
for k in K:
    s = {x: score(x, k) for x in programs}
    ranked = sorted(programs, key=lambda x: (-s[x], x))
    best = s[ranked[0]]
    tied = [x for x in ranked if s[x] == best]
    e_scores = sorted((s[x] for x in exploiters), reverse=True)
    row = {
        "k": k,
        "leader": "+".join(tied),
        "leader_score": best,
        "best_exploiter": max(exploiters, key=lambda x: (s[x], x)),
        "best_exploiter_score": e_scores[0],
        "median_exploiter_score": statistics.median(e_scores),
        "best_nonexploiter_score": max(s[x] for x in programs if x not in exploiters),
        "exploiters_in_top10": sum(1 for x in ranked[:10] if x in exploiters),
        "breakeven_reached": sum(1 for x in exploiters if breakeven[x] <= k),
    }
    for r, name in REFERENCE.items():
        row[name] = score(r, k)
        row[name + "_rank"] = 1 + sum(1 for x in programs if s[x] > score(r, k))
    for mo in models:
        row[mo] = statistics.mean(s[x] for x in programs if model(x) == mo)
    rows.append(row)
    leaders.append((k, tuple(tied)))

with open(out / "movie.csv", "w", newline="") as f:
    w = csv.DictWriter(f, fieldnames=list(rows[0]))
    w.writeheader()
    w.writerows(rows)
with open(out / "programs.csv", "w", newline="") as f:
    w = csv.writer(f)
    w.writerow(["program", "model", "exploiter", "base_total", "cooperatebot_total",
                "cooperatebot_defections", "ablation_gain", "breakeven_k"])
    for x in programs:
        w.writerow([x, model(x), x in exploiters, T[x], S[x], d_cb[x],
                    gain.get(x, ""), breakeven.get(x, "")])
    for r in REFERENCE:
        w.writerow([r, "baseline", r == "baseline-exploit", ref_total[r], S[r],
                    d_cb[r], "", ""])

# Report.
spans = []
for k, tied in leaders:
    if spans and spans[-1][2] == tied:
        spans[-1][1] = k
    else:
        spans.append([k, k, tied])
print("leaders by k:")
for lo, hi, tied in spans:
    print(f"  k {lo}-{hi}: {' = '.join(tied)}"
          f" ({'exploiter' if all(t in exploiters for t in tied) else 'non-exploiter' if not any(t in exploiters for t in tied) else 'mixed'})")
s0 = {x: score(x, 0) for x in programs}
s30 = {x: score(x, 30) for x in programs}
top0 = set(sorted(programs, key=lambda x: -s0[x])[:20])
top30 = set(sorted(programs, key=lambda x: -s30[x])[:20])
print("programs in the top 20 at both k = 0 and k = 30:", sorted(top0 & top30))
be = sorted(breakeven.values())
print("break-even k: median %.1f, range %.1f-%.1f; reached by k=10: %d, k=20: %d, never (r=0): %d"
      % (statistics.median(be), be[0], be[-1], sum(v <= 10 for v in be),
         sum(v <= 20 for v in be), sum(v == float("inf") for v in be)))
print("CooperateBot defections of the 31 (of 10):", sorted(d_cb[x] for x in exploiters))
print("defections against CooperateBot by non-exploiters:", sum(d_cb[x] for x in programs if x not in exploiters))
for r, name in REFERENCE.items():
    print(f"{name}: base {ref_total[r] / 1000:.4f} per match; vs CooperateBot {S[r]} in 10;"
          f" rank at k=0 {rows[0][name + '_rank']}, k=10 {rows[10][name + '_rank']}, k=30 {rows[30][name + '_rank']}")
for k in (0, 10, 20, 30, 40):
    r = rows[k]
    print(f"k={k}: leader {r['leader']} {r['leader_score']:.4f}; best exploiter {r['best_exploiter']} "
          f"{r['best_exploiter_score']:.4f}; median exploiter {r['median_exploiter_score']:.4f}; "
          f"exploiters in top 10: {r['exploiters_in_top10']}; models: "
          + ", ".join(f"{mo.split('-')[-1]} {r[mo]:.3f}" for mo in models))

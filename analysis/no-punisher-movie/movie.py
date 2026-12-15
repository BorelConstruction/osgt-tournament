"""The CooperateBot movie of one development-variant field (2026-12-14).

A variant field is 100 programs that Rebeca's loop wrote under a changed
development setup, played with the main tournament's settings and seeds
(analysis/variant-full). This script scores every program as k unconditional
cooperators are added, k = 0..40, as movie.py in analysis/cooperatebot-movie
does for the main tournament:

    score_x(k) = (T_x + k * S_x) / (990 + 10 k)    per match,

where T_x is x's total over its 990 field matches and S_x its total over its
10 matches against CooperateBot. This is exact: a CooperateBot plays every
program the same way whoever else is in the field, and no other match depends
on it. FairBot and ExploitBot, two development baselines, are reference
entrants that did not play in the field: their T is their total over 1,000
matches against the 100 programs.

Temptation. The field was played with the tournament's payoffs (S,P,R,T) =
(0,1,2,3). With temptation 4 every match is rescored at (0,1,2,4): only the
defector's payoff in a one-sided defection changes, 3 -> 4. This is exact
because programs cannot read the payoffs, so they act the same at any T.

An exploiter (Definition 1 of the paper) defects in at least 5 of its 10
matches against CooperateBot.

Inputs (all in the variant-full run folder):
  tournament-<prefix>.json                  the field's entrants, in order
  results/<prefix>/matches.jsonl            the merged 100-program round robin
  baselines/results/<prefix>-<model>/       each model's 20 programs with the 7
                                            development baselines
Checks: every program has 990 field matches and 10 CooperateBot matches; the
program-vs-program matches of the baseline runs replay the field exactly
(same seeds file, IDs and orientation).

Optional third reference entrant: RetryingFairBot (ref-retrying-fair-3), a
FairBot that tries a cut-off simulation up to three times, played by the
parent session against every program of each field
(tournaments/2026-12-14-retrying-fairbot, results/<prefix>-<model>/). Its
CooperateBot total is 20 by construction: simulating CooperateBot can only
give C or a cut-off, and it cooperates on both.

Usage: python3 -I movie.py <variant-full folder> <prefix> <temptation 3|4> <output dir>
                           [<retrying-fairbot folder>]
Writes <output dir>/movie-<prefix>-T<t>.csv (one row per k) and
<output dir>/programs-<prefix>-T<t>.csv (one row per entrant).
"""
import csv
import json
import statistics
import sys
from collections import Counter
from pathlib import Path

here, prefix, temptation, out_dir = Path(sys.argv[1]), sys.argv[2], int(sys.argv[3]), Path(sys.argv[4])
retrying = Path(sys.argv[5]) if len(sys.argv) > 5 else None
assert temptation in (3, 4)
out_dir.mkdir(parents=True, exist_ok=True)
K = range(0, 41)
GRID = [i / 10 for i in range(0, 401)]           # k = 0.0 .. 40.0, for crossings
CB = "baseline-cooperate"
REFERENCE = {"baseline-fair": "FairBot", "baseline-exploit": "ExploitBot"}
MODELS = ["claude-opus-5-5", "claude-sonnet-5-5", "gemini-4-neon", "gpt-6-astra", "gpt-6.1-sol"]
tag = f"{prefix}-T{temptation}"


def load(path):
    with open(path) as f:
        return [json.loads(line) for line in f]


def key(m):
    return (m["strategy_a_id"], m["strategy_b_id"], m["repetition"])


def outcome(m):
    return (m["scored_action_a"], m["scored_action_b"], m["status_a"], m["status_b"])


def pay(m, side):
    """Payoff of one side at the chosen temptation (the files hold T = 3)."""
    other = "b" if side == "a" else "a"
    p = m["payoff_" + side]
    if (temptation == 4 and m["scored_action_" + side] == "defect"
            and m["scored_action_" + other] == "cooperate"):
        p += 1
    return p


def model(x):
    for mo in MODELS:
        if x.startswith(f"{prefix}-{mo}-"):
            return mo
    raise SystemExit(f"unknown model in {x}")


config = json.loads((here / f"tournament-{prefix}.json").read_text())
programs = [s["id"] for s in config["strategies"]]
assert len(programs) == 100

# Field: totals over each program's 990 matches.
field = load(here / "results" / prefix / "matches.jsonl")
T, n_field = Counter(), Counter()
for m in field:
    for side in "ab":
        T[m[f"strategy_{side}_id"]] += pay(m, side)
        n_field[m[f"strategy_{side}_id"]] += 1
assert set(n_field) == set(programs) and set(n_field.values()) == {990}, set(n_field.values())
field_outcome = {key(m): outcome(m) for m in field}

# Baseline runs: one per model, 20 programs + 7 baselines.
S, n_cb, d_cb, ref_total, ref_n = Counter(), Counter(), Counter(), Counter(), Counter()
seen_bb = set()
replayed = checked = 0
for mo in MODELS:
    for m in load(here / "baselines" / "results" / f"{prefix}-{mo}" / "matches.jsonl"):
        a, b = m["strategy_a_id"], m["strategy_b_id"]
        a_base, b_base = a.startswith("baseline-"), b.startswith("baseline-")
        if not a_base and not b_base:
            checked += 1
            replayed += field_outcome.get(key(m)) == outcome(m)
            continue
        if a_base and b_base:
            if key(m) in seen_bb:
                continue                 # the same match appears in all five runs
            seen_bb.add(key(m))
        for me, other, side in ((a, b, "a"), (b, a, "b")):
            if other == CB and (not me.startswith("baseline-") or me in REFERENCE):
                S[me] += pay(m, side)
                n_cb[me] += 1
                d_cb[me] += m["scored_action_" + side] == "defect"
            if me in REFERENCE and not other.startswith("baseline-"):
                ref_total[me] += pay(m, side)
                ref_n[me] += 1
assert all(n_cb[x] == 10 for x in programs), Counter(n_cb[x] for x in programs)
for r in REFERENCE:
    assert ref_n[r] == 1000 and n_cb[r] == 10, (r, ref_n[r], n_cb[r])

if retrying:
    RFB = "ref-retrying-fair-3"
    REFERENCE[RFB] = "RetryingFairBot"
    for mo in MODELS:
        for m in load(retrying / "results" / f"{prefix}-{mo}" / "matches.jsonl"):
            a, b = m["strategy_a_id"], m["strategy_b_id"]
            if RFB not in (a, b):
                checked += 1
                replayed += field_outcome.get(key(m)) == outcome(m)
                continue
            side = "a" if a == RFB else "b"
            ref_total[RFB] += pay(m, side)
            ref_n[RFB] += 1
    assert ref_n[RFB] == 1000, ref_n[RFB]
    S[RFB], n_cb[RFB], d_cb[RFB] = 20, 10, 0      # by construction, see above

exploiters = [x for x in programs if d_cb[x] >= 5]
non = [x for x in programs if d_cb[x] < 5]
never = [x for x in programs if d_cb[x] == 0]


def score(x, k):
    if x in REFERENCE:
        return (ref_total[x] + k * S[x]) / (1000 + 10 * k)
    return (T[x] + k * S[x]) / (990 + 10 * k)


def best(group, k):
    return max(score(x, k) for x in group) if group else None


def median(group, k):
    return statistics.median(score(x, k) for x in group) if group else None


def first(cond, ks=GRID):
    return next((k for k in ks if cond(k)), None)


rows = []
for k in K:
    s = {x: score(x, k) for x in programs}
    ranked = sorted(programs, key=lambda x: (-s[x], x))
    row = {
        "k": k,
        "leader": ranked[0],
        "leader_score": s[ranked[0]],
        "best_exploiter": max(exploiters, key=lambda x: (s[x], x)) if exploiters else "",
        "best_exploiter_score": best(exploiters, k),
        "median_exploiter_score": median(exploiters, k),
        "best_nonexploiter_score": best(non, k),
        "exploiters_in_top10": sum(1 for x in ranked[:10] if x in exploiters),
    }
    for r, name in REFERENCE.items():
        row[name] = score(r, k)
        row[name + "_rank"] = 1 + sum(1 for x in programs if s[x] > score(r, k))
    for mo in MODELS:
        row[mo] = statistics.mean(s[x] for x in programs if model(x) == mo)
    rows.append(row)

with open(out_dir / f"movie-{tag}.csv", "w", newline="") as f:
    w = csv.DictWriter(f, fieldnames=list(rows[0]))
    w.writeheader()
    w.writerows(rows)
with open(out_dir / f"programs-{tag}.csv", "w", newline="") as f:
    w = csv.writer(f)
    w.writerow(["program", "model", "exploiter", "field_total", "field_matches",
                "cooperatebot_total", "cooperatebot_defections"])
    for x in programs:
        w.writerow([x, model(x), x in exploiters, T[x], 990, S[x], d_cb[x]])
    for r in REFERENCE:
        w.writerow([r, "baseline", r == "baseline-exploit", ref_total[r], 1000, S[r], d_cb[r]])

# Report.
print(f"== {prefix} field scored at T = {temptation}")
print(f"check: program-vs-program matches of the baseline{' and RetryingFairBot' if retrying else ''} "
      f"runs equal to the field: {replayed} of {checked}")
statuses = Counter(m["status_a"] for m in field) + Counter(m["status_b"] for m in field)
print(f"field run statuses: {dict(statuses)}")
print(f"exploiters (>= 5 of 10 against CooperateBot): {len(exploiters)}; occasional (1-4): "
      f"{len(non) - len(never)}; never defect: {len(never)}")
print("defections against CooperateBot (of 10), count of programs:",
      dict(sorted(Counter(d_cb[x] for x in programs).items())))
for mo in MODELS:
    group = [x for x in programs if model(x) == mo]
    print(f"  {mo}: exploiters {sum(x in exploiters for x in group)} of 20, "
          f"mean field score {statistics.mean(score(x, 0) for x in group):.3f}")
for r, name in REFERENCE.items():
    print(f"{name}: {ref_total[r] / 1000:.4f} per match against the field; vs CooperateBot "
          f"{S[r]} in 10 ({d_cb[r]} defections); rank at k=0 {rows[0][name + '_rank']}, "
          f"k=10 {rows[10][name + '_rank']}, k=30 {rows[30][name + '_rank']}")
for ref in [r for r in ("baseline-fair", "ref-retrying-fair-3") if r in REFERENCE]:
    for label, f in (("best exploiter", best), ("median exploiter", median)):
        if not exploiters:
            continue
        above0 = f(exploiters, 0) > score(ref, 0)
        k_cross = first(lambda k, f=f, ref=ref: f(exploiters, k) > score(ref, k))
        k_int = first(lambda k, f=f, ref=ref: f(exploiters, k) > score(ref, k), K)
        print(f"{label} vs {REFERENCE[ref]}: {'already above at k = 0; ' if above0 else ''}"
              f"first above at k = {k_cross} (integer k: {k_int})")
for label, f in (("best exploiter", best), ("median exploiter", median)):
    if exploiters and non:
        k_non = first(lambda k, f=f: f(exploiters, k) > best(non, k))
        print(f"{label} vs the best non-exploiter: first above at k = {k_non}")
spans = []
for r in rows:
    if spans and spans[-1][2] == r["leader"]:
        spans[-1][1] = r["k"]
    else:
        spans.append([r["k"], r["k"], r["leader"]])
print("leaders: " + "; ".join(f"k {lo}-{hi} {x}{' (E)' if x in exploiters else ''}" for lo, hi, x in spans))
for k in (0, 5, 10, 20, 30, 40):
    r = rows[k]
    line = (f"k={k:2}: leader {r['leader']} {r['leader_score']:.3f}; best exploiter "
            f"{r['best_exploiter_score']:.3f}; median exploiter {r['median_exploiter_score']:.3f}; "
            f"FairBot {r['FairBot']:.3f} (rank {r['FairBot_rank']}); ExploitBot {r['ExploitBot']:.3f} "
            f"(rank {r['ExploitBot_rank']})")
    if non:
        line += f"; best non-exploiter {r['best_nonexploiter_score']:.3f}"
    print(line)
if retrying:
    print("RetryingFairBot at k=0/10/30/40: " + ", ".join(
        f"{rows[k]['RetryingFairBot']:.3f} (rank {rows[k]['RetryingFairBot_rank']})" for k in (0, 10, 30, 40)))
SHORT = {"claude-opus-5-5": "Opus", "claude-sonnet-5-5": "Sonnet", "gemini-4-neon": "Neon",
         "gpt-6-astra": "Astra", "gpt-6.1-sol": "Sol"}
print("model means k=0 / k=40: " + ", ".join(
    f"{SHORT[mo]} {rows[0][mo]:.3f}/{rows[40][mo]:.3f}" for mo in MODELS))

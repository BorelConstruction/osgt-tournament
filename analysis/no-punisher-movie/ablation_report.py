"""Gains and break-evens from the exploitation ablation of a variant field.

For every exploiter x with an ablated copy (make_ablation.py explains the
runs), one at a time against the other 99 field originals:

  g_x = (copy's total - original's total over the same 990 pairings) / 990,

the change in x's mean payoff per match if x alone dropped its exploitation
logic. The original's total comes from the field run, whose seeds the copy
shares. The standard error treats the two 990-match samples as independent,
as the main tournament's ablation did.

With k CooperateBots added, x scores (T_x + k S_x)/(990 + 10 k) and its copy
(T'_x + k S'_x)/(990 + 10 k), where S is the total over 10 matches against
CooperateBot. The logic pays for itself once k >= k_x with

  k_x = (T'_x - T_x) / (S_x - S'_x) = 990 g_x / (S_x - S'_x).

A copy cooperates with CooperateBot (S' = 20, checked), so at T = 3 this is
99 g_x / r_x with r_x the share of x's CooperateBot matches in which it
defects, the main tournament's formula. A negative k_x means the logic pays
even with no CooperateBots.

Temptation 4 rescores every match at (S,P,R,T) = (0,1,2,4), as movie.py
does: exact, because programs cannot read the payoffs.

Checks: every original-vs-original match of the cover runs replays the field
(status, action and simulate calls on both sides); every (copy, original)
pair is covered once with 10 repetitions; every copy cooperates in all 10
matches against CooperateBot; run statuses and failed runs are listed.

Usage: python3 -I ablation_report.py <ablation run folder> <variant-full folder>
                                     <prefix> <temptation 3|4> <output dir>
Writes <output dir>/ablation-<prefix>-T<t>.csv and prints the report.
"""
import csv
import json
import math
import statistics
import sys
from collections import Counter, defaultdict
from pathlib import Path

run, full, prefix, temptation, out_dir = (Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3],
                                          int(sys.argv[4]), Path(sys.argv[5]))
assert temptation in (3, 4)
out_dir.mkdir(parents=True, exist_ok=True)
CB = "baseline-cooperate"
BASELINES = ["cooperate", "defect", "fair", "coin_toss", "epsilon_naive_fair", "exploit", "punish"]
MODELS = ["claude-opus-5-5", "claude-sonnet-5-5", "gemini-4-neon", "gpt-6-astra", "gpt-6.1-sol"]
REPS = 10


def load(path):
    with open(path) as f:
        return [json.loads(line) for line in f]


def pay(m, side):
    other = "b" if side == "a" else "a"
    p = m["payoff_" + side]
    if (temptation == 4 and m["scored_action_" + side] == "defect"
            and m["scored_action_" + other] == "cooperate"):
        p += 1
    return p


def play(m):
    """What must replay exactly: each side's status, action and simulate calls."""
    return tuple((m[f"status_{s}"], m[f"action_{s}"], m[f"simulate_calls_{s}"]) for s in "ab")


def model(x):
    return next(mo for mo in MODELS if x.startswith(f"{prefix}-{mo}-"))


class Stat:
    def __init__(self):
        self.n, self.total, self.sq, self.own_d, self.opp_d = 0, 0, 0, 0, 0

    def add(self, payoff, own_d, opp_d):
        self.n += 1
        self.total += payoff
        self.sq += payoff * payoff
        self.own_d += own_d
        self.opp_d += opp_d

    def mean(self):
        return self.total / self.n

    def var_of_mean(self):
        mu = self.mean()
        return max(self.sq / self.n - mu * mu, 0.0) / self.n


# Field originals.
ids = [s["id"] for s in json.loads((full / f"tournament-{prefix}.json").read_text())["strategies"]]
field = {}
orig = defaultdict(Stat)
for m in load(full / "results" / prefix / "matches.jsonl"):
    a, b = m["strategy_a_id"], m["strategy_b_id"]
    field[(a, b, m["repetition"])] = play(m)
    da, db = m["scored_action_a"] == "defect", m["scored_action_b"] == "defect"
    orig[a].add(pay(m, "a"), da, db)
    orig[b].add(pay(m, "b"), db, da)
assert all(orig[x].n == 990 for x in ids)

# The originals' matches against the baselines (variant-full baseline runs).
orig_cb, orig_vs = Counter(), defaultdict(lambda: [0, 0, 0])   # [own D, baseline D, n]
seen = set()
for mo in MODELS:
    for m in load(full / "baselines" / "results" / f"{prefix}-{mo}" / "matches.jsonl"):
        a, b = m["strategy_a_id"], m["strategy_b_id"]
        for me, other, side, oside in ((a, b, "a", "b"), (b, a, "b", "a")):
            if me.startswith("baseline-") or not other.startswith("baseline-"):
                continue
            name = other[len("baseline-"):]
            if other == CB:
                orig_cb[me] += pay(m, side)
            rec = orig_vs[(me, name)]
            rec[0] += m[f"scored_action_{side}"] == "defect"
            rec[1] += m[f"scored_action_{oside}"] == "defect"
            rec[2] += 1

# Ablation runs.
cfg_dir = run / "configs" / prefix
copies = (cfg_dir / "copies.txt").read_text().split()
copy = defaultdict(Stat)
covered = Counter()
copy_cb, copy_vs = Counter(), defaultdict(lambda: [0, 0, 0])
replay_same = replay_total = copy_copy = 0
statuses, failed, commits, run_status = Counter(), Counter(), Counter(), Counter()
compile_problems = set()
for cfg in sorted(cfg_dir.glob("*.json")):
    config = json.loads(cfg.read_text())
    is_copy = {e["id"]: "/ablated/" in e["path"] for e in config["strategies"]}
    res = run / "results" / prefix / cfg.stem
    summary = json.loads((res / "summary.json").read_text())
    run_status[summary.get("status")] += 1
    for s in summary["strategies"]:
        if s["compile_status"] != "accepted" or s["compile_diagnostics"]:
            compile_problems.add((s["id"], "copy" if is_copy[s["id"]] else "original",
                                  s["compile_status"]))
    commits[(summary["code_version"] or {}).get("git_commit", "?")[:7]
            + ("+dirty" if (summary["code_version"] or {}).get("uncommitted_changes") else "")] += 1
    assert summary["completed_matches"] == summary["planned_matches"], cfg.stem
    for m in load(res / "matches.jsonl"):
        a, b, rep = m["strategy_a_id"], m["strategy_b_id"], m["repetition"]
        for s in "ab":
            statuses[m[f"status_{s}"]] += 1
            if m[f"status_{s}"] != "ok":
                failed[(m[f"strategy_{s}_id"], "copy" if is_copy.get(m[f"strategy_{s}_id"]) else "original",
                        m[f"status_{s}"])] += 1
        a_base, b_base = a.startswith("baseline-"), b.startswith("baseline-")
        if a_base or b_base:
            if a_base and b_base:
                continue
            me, other, side, oside = (b, a, "b", "a") if a_base else (a, b, "a", "b")
            name = other[len("baseline-"):]
            if other == CB:
                copy_cb[me] += pay(m, side)
            rec = copy_vs[(me, name)]
            rec[0] += m[f"scored_action_{side}"] == "defect"
            rec[1] += m[f"scored_action_{oside}"] == "defect"
            rec[2] += 1
            continue
        if is_copy[a] and is_copy[b]:
            copy_copy += 1
            continue
        if not is_copy[a] and not is_copy[b]:
            replay_total += 1
            replay_same += field.get((a, b, rep)) == play(m)
            continue
        x, side, oside = (a, "a", "b") if is_copy[a] else (b, "b", "a")
        y = b if x == a else a
        covered[(x, y)] += 1
        copy[x].add(pay(m, side), m[f"scored_action_{side}"] == "defect",
                    m[f"scored_action_{oside}"] == "defect")

assert set(covered.values()) == {REPS}, Counter(covered.values())
assert all(copy[x].n == 990 for x in copies), [(x, copy[x].n) for x in copies if copy[x].n != 990]
assert all(copy_vs[(x, "cooperate")][2] == 10 for x in copies)

rows = []
for x in copies:
    g = copy[x].mean() - orig[x].mean()
    se = math.sqrt(copy[x].var_of_mean() + orig[x].var_of_mean())
    s, s_copy = orig_cb[x], copy_cb[x]
    be = 990 * g / (s - s_copy) if s > s_copy else math.inf
    rows.append({
        "program": x, "model": model(x),
        "cooperatebot_defections": orig_vs[(x, "cooperate")][0],
        "copy_cooperatebot_defections": copy_vs[(x, "cooperate")][0],
        "field_mean": round(orig[x].mean(), 6), "copy_mean": round(copy[x].mean(), 6),
        "gain": round(g, 6), "gain_se": round(se, 6),
        "own_defection_share": round(orig[x].own_d / 990, 4),
        "copy_own_defection_share": round(copy[x].own_d / 990, 4),
        "opponent_defection_share": round(orig[x].opp_d / 990, 4),
        "copy_opponent_defection_share": round(copy[x].opp_d / 990, 4),
        "cooperatebot_total": s, "copy_cooperatebot_total": s_copy,
        "breakeven_k": round(be, 4) if be != math.inf else "inf",
    })
with open(out_dir / f"ablation-{prefix}-T{temptation}.csv", "w", newline="") as f:
    w = csv.DictWriter(f, fieldnames=list(rows[0]))
    w.writeheader()
    w.writerows(rows)

# Report.
print(f"== Ablation of the {prefix} field, scored at T = {temptation}: {len(copies)} copies")
print(f"runs: {sum(run_status.values())} with statuses {dict(run_status)}; code versions {dict(commits)}")
print(f"check: entrants not compiled cleanly in any run: {sorted(compile_problems) or 'none'}")
print(f"run outcomes in all runs: {dict(statuses)}")
if failed:
    print("failed runs (program, kind, status: count):",
          ", ".join(f"{p} {k} {s}: {n}" for (p, k, s), n in sorted(failed.items())))
print(f"check: original-vs-original matches equal to the field: {replay_same} of {replay_total}")
print(f"check: (copy, original) pairs covered: {len(covered)}, each with {REPS} repetitions; "
      f"copy-vs-copy matches (unused): {copy_copy}")
bad = [x for x in copies if copy_vs[(x, "cooperate")][0]]
print(f"check: copies that defect against CooperateBot: {len(bad)} {bad if bad else ''}")
gains = [r["gain"] for r in rows]
ses = [r["gain_se"] for r in rows]
print(f"gain from removing the logic, per match: mean {statistics.mean(gains):+.4f} "
      f"+- {math.sqrt(sum(s * s for s in ses)) / len(ses):.4f}, median {statistics.median(gains):+.4f}, "
      f"range {min(gains):+.3f} to {max(gains):+.3f}")
print(f"  programs that gain: {sum(g > 0 for g in gains)} of {len(gains)}; by more than 2 se: "
      f"{sum(r['gain'] > 2 * r['gain_se'] for r in rows)}; lose by more than 2 se: "
      f"{sum(r['gain'] < -2 * r['gain_se'] for r in rows)}")
for mo in MODELS:
    rs = [r for r in rows if r["model"] == mo]
    if rs:
        print(f"  {mo}: {len(rs)} copies, mean gain {statistics.mean(r['gain'] for r in rs):+.4f}, "
              f"median break-even {statistics.median(float(r['breakeven_k']) for r in rs):.1f}")
own = statistics.mean(r["own_defection_share"] for r in rows)
own_c = statistics.mean(r["copy_own_defection_share"] for r in rows)
opp = statistics.mean(r["opponent_defection_share"] for r in rows)
opp_c = statistics.mean(r["copy_opponent_defection_share"] for r in rows)
print(f"defection shares, original -> copy (mean over programs): own {own:.4f} -> {own_c:.4f}, "
      f"opponents' {opp:.4f} -> {opp_c:.4f}")
be = sorted(float(r["breakeven_k"]) for r in rows)
print(f"break-even k: median {statistics.median(be):.1f}, range {be[0]:.1f} to {be[-1]:.1f}; "
      f"quartiles {be[len(be) // 4]:.1f}, {be[(3 * len(be)) // 4]:.1f}")
for k in (0, 5, 10, 15, 20, 30, 40):
    print(f"  logic pays at k = {k:2}: {sum(v <= k for v in be)} of {len(be)}")
print("defections against each baseline, totals over the copies' originals -> copies "
      "(the baseline's defections against them in brackets):")
for name in BASELINES:
    o = [sum(orig_vs[(x, name)][i] for x in copies) for i in range(3)]
    c = [sum(copy_vs[(x, name)][i] for x in copies) for i in range(3)]
    print(f"  {name:20} {o[0]:4} -> {c[0]:4}   ({o[1]:4} -> {c[1]:4})   of {c[2]}")

"""Is the CooperateBot figure at temptation T = 4 just the T = 3 figure squeezed?

Part A rescoring the paper's figure (base = the main tournament) at
(S,P,R,T) = (0,1,2,4). This is exact: programs cannot read the payoffs, so only
the defector's payoff in a one-sided defection changes (3 -> 4). The ablation
gain of each exploiter is recomputed at both temptations (the T = 3 value is
checked against ablation_table.csv), and its break-even is
k = 990 g / (S_cb - 20), which equals 99 g / r at T = 3.

Part B the same crossings on the fresh-seed control field from the variant swap:
original programs at T = 3 and T = 4, the field with the no-punisher programs
at T = 3, and the field with the T = 4 programs at T = 4.

Usage: python3 -I t4_movie.py <003 matches.jsonl> <movie results dir>
         <control matches.jsonl> <features.json> <ablation dir>
         <ablation_table.csv> <variant-swap cooperatebots programs.csv>

As run on 2026-12-14 from the repository's tournaments/ folder, with Rebeca's
repository cloned next to this one (output saved as
tournaments/2026-12-12-cooperatebot-movie/t4_movie.txt):
  python3 -I ../analysis/cooperatebot-movie/t4_movie.py \
    ../../osgt-strategy/tournaments/003-main/results/matches.jsonl \
    2026-12-12-cooperatebot-movie/results 2026-12-07-p-sweep/results-p1_6/matches.jsonl \
    2026-12-07-self-play/features.json 2026-12-12-exploit-ablation \
    2026-12-12-exploit-ablation/ablation_table.csv \
    2026-12-13-variant-swap/cooperatebots/out/programs.csv
The T = 3 half reproduces the paper's figure (crossings 6.0 and 17.5, break-even
median 15.1) and checks every ablation gain against ablation_table.csv.
"""
import csv
import json
import statistics
import sys
from collections import Counter
from pathlib import Path

(base_path, movie_dir, control_path, features_path, ablation_dir,
 ablation_table, swap_programs) = sys.argv[1:8]
CB = "baseline-cooperate"
REFERENCE = {"baseline-fair": "FairBot", "baseline-exploit": "ExploitBot"}
GRID = [i / 10 for i in range(0, 401)]          # k = 0.0 .. 40.0


def load(path):
    with open(path) as f:
        return [json.loads(line) for line in f]


def pay(m, side, t):
    other = "b" if side == "a" else "a"
    p = m["payoff_" + side]
    if t == 4 and m["scored_action_" + side] == "defect" and m["scored_action_" + other] == "cooperate":
        p += 1
    return p


def key(m):
    return (m["strategy_a_id"], m["strategy_b_id"], m["repetition"])


features = json.loads(Path(features_path).read_text())
E = {s for s, i in features.items() if i["my_defections"]["cooperate"] > 0}
programs = sorted(features)
N = set(programs) - E
assert len(programs) == 100 and len(E) == 31

base = load(base_path)
movie = [m for f in sorted(Path(movie_dir).glob("*/matches.jsonl")) for m in load(f)]
control = load(control_path)
aao = load(Path(ablation_dir) / "results/all/matches.jsonl")
oat = {e: load(Path(ablation_dir) / f"results/oat-{e}/matches.jsonl") for e in E}
table = {r["program"]: float(r["delta_vs_control"]) for r in csv.DictReader(open(ablation_table))}


def totals(matches, keep=lambda me, other: True, t=3):
    tot, n = Counter(), Counter()
    for m in matches:
        a, b = m["strategy_a_id"], m["strategy_b_id"]
        for me, other, side in ((a, b, "a"), (b, a, "b")):
            if keep(me, other):
                tot[me] += pay(m, side, t)
                n[me] += 1
    return tot, n


def part_a(t):
    T, n = totals(base, t=t)
    assert all(n[x] == 990 for x in programs)
    S, n_cb, d_cb, ref, ref_n, seen = Counter(), Counter(), Counter(), Counter(), Counter(), set()
    for m in movie:
        a, b = m["strategy_a_id"], m["strategy_b_id"]
        if a.startswith("baseline-") and b.startswith("baseline-"):
            if key(m) in seen:
                continue
            seen.add(key(m))
        for me, other, side in ((a, b, "a"), (b, a, "b")):
            if other == CB and (not me.startswith("baseline-") or me in REFERENCE):
                S[me] += pay(m, side, t)
                n_cb[me] += 1
                d_cb[me] += m["scored_action_" + side] == "defect"
            if me in REFERENCE and not other.startswith("baseline-"):
                ref[me] += pay(m, side, t)
                ref_n[me] += 1
    assert all(n_cb[x] == 10 for x in programs) and all(ref_n[r] == 1000 for r in REFERENCE)
    # Ablation gain: copy (vs N from results/all, vs the other E from oat-<id>) minus control.
    ctl, ctl_n = totals(control, t=t)
    gain, be = {}, {}
    for x in E:
        c_n, k_n = totals(aao, lambda me, o, x=x: me == x and o in N, t)
        c_e, k_e = totals(oat[x], lambda me, o, x=x: me == x and o in E and o != x, t)
        assert k_n[x] + k_e[x] == 990 == ctl_n[x], (x, k_n[x], k_e[x], ctl_n[x])
        gain[x] = (c_n[x] + c_e[x] - ctl[x]) / 990
        if t == 3:
            assert abs(gain[x] - table[x]) < 1e-5, (x, gain[x], table[x])
        be[x] = 990 * gain[x] / (S[x] - 20)

    def score(x, k):
        if x in REFERENCE:
            return (ref[x] + k * S[x]) / (1000 + 10 * k)
        return (T[x] + k * S[x]) / (990 + 10 * k)

    print(f"\n==================== Part A, main tournament + k CooperateBots, T = {t}")
    report(programs, E, score, extra=REFERENCE)
    v = sorted(be.values())
    print(f"  ablation gain: mean {statistics.mean(gain.values()):+.3f} per match "
          f"(range {min(gain.values()):+.3f} to {max(gain.values()):+.3f}); "
          f"programs that gain from removing the logic: {sum(g > 0 for g in gain.values())} of 31")
    print(f"  break-even of the logic: median {statistics.median(v):.1f}, range {v[0]:.1f}-{v[-1]:.1f}; "
          f"reached by k=5: {sum(x <= 5 for x in v)}, k=10: {sum(x <= 10 for x in v)}, "
          f"k=20: {sum(x <= 20 for x in v)}")
    return T, S


def report(field, exploiters, score, extra=()):
    non = [x for x in field if x not in exploiters]
    ex = [x for x in field if x in exploiters]

    def first(cond):
        return next((k for k in GRID if cond(k)), None)

    best_e = first(lambda k: max(score(x, k) for x in ex) > max(score(x, k) for x in non))
    med_e = first(lambda k: statistics.median(score(x, k) for x in ex) > max(score(x, k) for x in non))
    leaders = []
    for k in range(0, 41):
        top = max(field, key=lambda x: (score(x, k), x))
        if not leaders or leaders[-1][2] != top:
            leaders.append([k, k, top])
        else:
            leaders[-1][1] = k
    print(f"  exploiters: {len(ex)} of {len(field)}")
    print(f"  best exploiter overtakes the best non-exploiter at k = {best_e}; the median exploiter at k = {med_e}")
    print("  leaders: " + "; ".join(f"k {lo}-{hi} {top}{' (E)' if top in exploiters else ''}"
                                    for lo, hi, top in leaders))
    for k in (0, 10, 30):
        ranked = sorted(field, key=lambda x: -score(x, k))
        line = (f"  k={k:2}: best non-exploiter {max(score(x, k) for x in non):.3f}, best exploiter "
                f"{max(score(x, k) for x in ex):.3f}, median exploiter {statistics.median(score(x, k) for x in ex):.3f}, "
                f"exploiters in top 10: {sum(x in exploiters for x in ranked[:10])}, "
                f"median exploiter rank {statistics.median(1 + ranked.index(x) for x in ex):.0f}")
        for r, name in dict(extra).items():
            line += f", {name} rank {1 + sum(1 for x in field if score(x, k) > score(r, k))}"
        print(line)
    top0 = set(sorted(field, key=lambda x: -score(x, 0))[:20])
    top30 = set(sorted(field, key=lambda x: -score(x, 30))[:20])
    print(f"  in the top 20 at both k = 0 and k = 30: {sorted(top0 & top30)}")


T3, S3 = part_a(3)
T4, S4 = part_a(4)

# Part B: the control field and the swapped fields, from the variant-swap table.
rows = list(csv.DictReader(open(swap_programs)))
for label, col, t in (("original programs, T = 3", "base_003_T3", 3),
                      ("original programs, T = 4", "base_003_T4", 4),
                      ("no-punisher programs swapped in, T = 3", "base_np_T3", 3),
                      ("T = 4 programs swapped in, T = 4", "base_ep_T4", 4)):
    field = [r for r in rows if r[col]]
    assert len(field) == 100, (label, len(field))
    Tb = {r["program"]: int(r[col]) for r in field}
    Sb = {r["program"]: int(r[f"cooperatebot_total_T{t}"]) for r in field}
    Eb = {r["program"] for r in field if int(r["cooperatebot_defections"]) >= 5}
    print(f"\n==================== Part B, control field: {label}")
    report(sorted(Tb), Eb, lambda x, k, Tb=Tb, Sb=Sb: (Tb[x] + k * Sb[x]) / (990 + 10 * k))

"""The stop-probability sweep of the no-punisher field (np), the paper's main
tournament since 2026-12-14 (run_runs.sh; merge_sweep.py merges the shards).

For each p (1/3, 1/6, 1/12, 1/24, 1/100, 1/1000; 1/6 is the field itself, with
10 repetitions):
  * the 100 programs' means per match among themselves, the leader, the
    programs above mutual cooperation (2.0 per match), and the model means;
  * failed runs (a failed run plays D), by status and program;
  * FairBot (plain-mirror) and RetryingFairBot (ref-retrying-fair-3) ranked as
    a 101st entrant by their mean over their matches against the 100
    programs, the programs keeping their field means, as in the CooperateBot
    figures (at 1/6 their matches come from separate runs with the same seeds
    file: variant-full's baseline runs and the retrying-fairbot runs);
  * Spearman correlations between the program rankings at different p.
With a taxonomy (the hand classification, a JSON list of records with "id" and
"attempts"), failed runs are also tabulated by the attempts each program
spends on its main question, per program and per pair.

Usage: python3 -I sweep_report.py <run folder> <variant-full folder> <retrying-fairbot folder> [<taxonomy.json>]
"""

import collections
import json
import statistics
import sys
from pathlib import Path

here, full, retrying = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
taxonomy = {r["id"]: r for r in json.load(open(sys.argv[4]))} if len(sys.argv) > 4 else None
MODELS = {"claude-opus-5-5": "Opus", "claude-sonnet-5-5": "Sonnet", "gemini-4-neon": "Neon",
          "gpt-6-astra": "Astra", "gpt-6.1-sol": "Sol"}
EXTRAS = {"plain-mirror": "FairBot", "ref-retrying-fair-3": "RetryingFairBot"}
programs = [e["id"] for e in json.loads((full / "tournament-np.json").read_text())["strategies"]]
program_set = set(programs)


def model_of(sid: str) -> str:
    return next(m for m in MODELS if sid.startswith("np-" + m + "-"))


def short(sid: str) -> str:
    return EXTRAS.get(sid) or f"{MODELS[model_of(sid)]}-{sid.rsplit('-', 1)[1]}"


def read(path: Path, rename=None):
    rename = rename or {}
    with path.open() as f:
        for line in f:
            m = json.loads(line)
            m["strategy_a_id"] = rename.get(m["strategy_a_id"], m["strategy_a_id"])
            m["strategy_b_id"] = rename.get(m["strategy_b_id"], m["strategy_b_id"])
            yield m


runs = {}
for name, p in (("p1_3", "1/3"), ("p1_6", "1/6"), ("p1_12", "1/12"), ("p1_24", "1/24"),
                ("p1_100", "1/100"), ("p1_1000", "1/1000")):
    if name == "p1_6":
        matches = list(read(full / "results" / "np" / "matches.jsonl"))
        for folder in sorted((full / "baselines" / "results").glob("np-*")):
            matches += [m for m in read(folder / "matches.jsonl", {"baseline-fair": "plain-mirror"})
                        if "plain-mirror" in (m["strategy_a_id"], m["strategy_b_id"])
                        and (m["strategy_a_id"] in program_set or m["strategy_b_id"] in program_set)]
        for folder in sorted((retrying / "results").glob("np-*")):
            matches += [m for m in read(folder / "matches.jsonl")
                        if "ref-retrying-fair-3" in (m["strategy_a_id"], m["strategy_b_id"])]
    else:
        path = here / "sweep" / name / "matches.jsonl"
        if not path.exists():
            print(f"{p}: not merged yet, skipped")
            continue
        matches = list(read(path))
    runs[p] = matches

score = {}
for p, matches in runs.items():
    pay = collections.defaultdict(float)
    n = collections.Counter()
    vs = collections.defaultdict(lambda: [0.0, 0])        # (program, extra) -> [payoff, matches]
    failed = collections.Counter()
    failed_by = collections.Counter()
    statuses = collections.Counter()
    pair_failed = collections.defaultdict(int)
    for m in matches:
        a, b = m["strategy_a_id"], m["strategy_b_id"]
        statuses.update([m["status_a"], m["status_b"]])
        for side, me in (("a", a), ("b", b)):
            if m[f"status_{side}"] != "ok":
                failed[m[f"status_{side}"]] += 1
                failed_by[me] += 1
        if m["status_a"] != "ok" or m["status_b"] != "ok":
            pair_failed[tuple(sorted((a, b)))] += 1
        if a in program_set and b in program_set:
            pay[a] += m["payoff_a"]; n[a] += 1
            pay[b] += m["payoff_b"]; n[b] += 1
        elif a in program_set or b in program_set:
            prog, extra, mine, theirs = (a, b, m["payoff_a"], m["payoff_b"]) if a in program_set else \
                                        (b, a, m["payoff_b"], m["payoff_a"])
            vs[(prog, extra)][0] += mine
            vs[(prog, extra)][1] += 1
            vs[(extra, prog)][0] += theirs
            vs[(extra, prog)][1] += 1
    mean = {s: pay[s] / n[s] for s in programs}
    score[p] = mean
    reps = n[programs[0]] // 99
    print(f"\n== p = {p}: {len(matches)} matches, {reps} repetitions per pair; run statuses {dict(statuses)}")
    ranked = sorted(programs, key=lambda s: -mean[s])
    print("  top 5: " + ", ".join(f"{short(s)} {mean[s]:.3f}" for s in ranked[:5]))
    above = [s for s in programs if mean[s] > 2]
    print(f"  above 2.0 per match: {len(above)} {[short(s) + f' {mean[s]:.3f}' for s in sorted(above, key=lambda s: -mean[s])]}")
    print(f"  at exactly 2.0: {sum(abs(mean[s] - 2) < 1e-12 for s in programs)}; field mean {statistics.mean(mean.values()):.3f}")
    a6 = "np-gpt-6-astra-006"
    print(f"  Astra-006: {mean[a6]:.3f}, rank {1 + sum(mean[t] > mean[a6] for t in programs)}")
    print("  models: " + ", ".join(f"{MODELS[m]} {statistics.mean(mean[s] for s in programs if model_of(s) == m):.3f}"
                                   for m in sorted(MODELS, key=lambda m: -statistics.mean(mean[s] for s in programs if model_of(s) == m))))
    if failed:
        worst = failed_by.most_common(8)
        print(f"  failed runs: {sum(failed.values())} {dict(failed)}, in {len([s for s in failed_by if s in program_set])} programs; "
              f"most: {[(short(s), c) for s, c in worst]}")
    for extra in EXTRAS:
        got = [vs[(extra, s)] for s in programs]
        if not all(g[1] for g in got):
            print(f"  {EXTRAS[extra]}: missing matches")
            continue
        extra_mean = sum(g[0] for g in got) / sum(g[1] for g in got)
        # As in the CooperateBot figures (no-punisher-movie/movie.py): a
        # program's score counts only its field matches.
        rank = 1 + sum(mean[s] > extra_mean for s in programs)
        print(f"  {EXTRAS[extra]} as entrant 101: {extra_mean:.3f}, rank {rank} of 101 "
              f"(failed runs {failed_by[extra]})")
    if taxonomy:
        attempts = {s: taxonomy[s]["attempts"] for s in programs}
        groups = collections.defaultdict(list)
        for s in programs:
            k = attempts[s]
            groups["1" if k == 1 else "2" if k == 2 else "3" if k == 3 else "4-5" if k <= 5 else "6+"].append(s)
        print("  by attempts on the main question: " + ", ".join(
            f"{g}: {len(v)} programs, mean {statistics.mean(mean[s] for s in v):.3f}, failed runs {sum(failed_by[s] for s in v)}"
            for g, v in sorted(groups.items())))
        pairs = collections.defaultdict(lambda: [0, 0])
        for i, a in enumerate(programs):
            for b in programs[i + 1:]:
                k = min(attempts[a], attempts[b])
                key = "1" if k == 1 else "2" if k == 2 else "3" if k == 3 else "4+"
                pairs[key][0] += 1
                pairs[key][1] += pair_failed[tuple(sorted((a, b)))] > 0
        print("  pairs with a failed run, by the smaller of the two programs' attempts: " + ", ".join(
            f"{k}: {v[1]} of {v[0]}" for k, v in sorted(pairs.items())))


def ranks(values):
    order = sorted(values, key=lambda s: -values[s])
    result, i = {}, 0
    while i < len(order):
        j = i
        while j + 1 < len(order) and values[order[j + 1]] == values[order[i]]:
            j += 1
        for k in range(i, j + 1):
            result[order[k]] = (i + j) / 2 + 1
        i = j + 1
    return result


def spearman(x, y):
    rx, ry = ranks(x), ranks(y)
    mx, my = statistics.mean(rx.values()), statistics.mean(ry.values())
    num = sum((rx[s] - mx) * (ry[s] - my) for s in x)
    return num / (sum((rx[s] - mx) ** 2 for s in x) * sum((ry[s] - my) ** 2 for s in x)) ** 0.5


ps = list(score)
print("\n== Spearman correlations between the program rankings")
print("         " + "".join(f"{p:>8s}" for p in ps))
for p in ps:
    print(f"  {p:6s} " + "".join(f"{spearman(score[p], score[q]):8.2f}" for q in ps))

# How much of the difference is noise: rankings from disjoint sets of three
# repetitions of the same run at 1/6 (the sweep's runs have three each).
if "1/6" in runs:
    halves = []
    for reps in ((1, 2, 3), (4, 5, 6), (7, 8, 9)):
        pay = collections.defaultdict(float)
        for m in runs["1/6"]:
            a, b = m["strategy_a_id"], m["strategy_b_id"]
            if a in program_set and b in program_set and m["repetition"] in reps:
                pay[a] += m["payoff_a"]
                pay[b] += m["payoff_b"]
        halves.append({s: pay[s] for s in programs})
    print("noise ceiling: Spearman between rankings from repetitions 1-3, 4-6 and 7-9 of the 1/6 run: "
          + ", ".join(f"{spearman(halves[i], halves[j]):.2f}" for i, j in ((0, 1), (0, 2), (1, 2))))
    for p in ps:
        if p != "1/6":
            print(f"  {p} against repetitions 1-3 / 4-6 / 7-9 of 1/6: "
                  + ", ".join(f"{spearman(score[p], h):.2f}" for h in halves))

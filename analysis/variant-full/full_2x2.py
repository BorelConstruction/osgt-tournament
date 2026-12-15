"""The full 2x2 of development conditions (2026-12-14): PunishBot shown or
hidden in development x payoff table told to the models (T = 3 or 4), now
with 20 programs from each of the five models in every cell. Each cell's
100 programs play their own field, with the settings and seeds file of the
p-sweep's fresh 1/6 control (make_full.py):
  shown, T=3   the main tournament's programs  (the control, results-p1_6)
  hidden, T=3  Rebeca's np- programs           (results/np)
  shown, T=4   Rebeca's ep- programs           (results/ep)
  hidden, T=4  Rebeca's npep- programs         (results/npep)
Every field is scored with both payoff tables by rescoring the scored actions
(exact: programs cannot read the payoffs). Matches against CooperateBot and
PunishBot come from the 2026-12-12 movie run (control) and baselines/results
(variants). Adding k of a bot gives (T_x + k B_x) / (990 + 10 k), as in
movie_swap.py.

Intervals: each cell is a different field, so a cell's mean depends on all
of its programs at once. A bootstrap draw resamples the 100 programs with
replacement and recomputes every drawn program's mean payoff against the
drawn field (U-statistic bootstrap). Cells are resampled independently.
Permutation tests would need matches between programs of different cells,
which these fields do not have.

Usage: python3 -I full_2x2.py <variant-full folder> <control matches.jsonl>
       <2026-12-12 movie results dir> <2026-12-13 variant-swap folder>
"""

import collections
import json
import random
import statistics
import sys
from pathlib import Path

PAY = {3: {"CC": (2, 2), "CD": (0, 3), "DC": (3, 0), "DD": (1, 1)},
       4: {"CC": (2, 2), "CD": (0, 4), "DC": (4, 0), "DD": (1, 1)}}
MODELS = [("opus", "claude-opus-5-5"), ("sonnet", "claude-sonnet-5-5"), ("neon", "gemini-4-neon"),
          ("astra", "gpt-6-astra"), ("sol", "gpt-6.1-sol")]
CB, PB = "baseline-cooperate", "baseline-punish"
CELLS = [("shown, T=3", "orig"), ("hidden, T=3", "np"), ("shown, T=4", "ep"), ("hidden, T=4", "npep")]
OWN_T = {"orig": 3, "np": 3, "ep": 4, "npep": 4}
B = 1000
mean = statistics.fmean


def model_of(sid):
    for short, key in MODELS:
        if key in sid:
            return short
    raise ValueError(sid)


def load(path):
    rows = []
    with Path(path).open() as f:
        for line in f:
            m = json.loads(line)
            rows.append((m["strategy_a_id"], m["strategy_b_id"], m["repetition"],
                         m["scored_action_a"][0].upper() + m["scored_action_b"][0].upper(),
                         m["status_a"], m["status_b"]))
    return rows


class Field:
    """One round robin: mean payoff per match of every program against every other."""

    def __init__(self, rows):
        self.ids = sorted({r[0] for r in rows} | {r[1] for r in rows})
        index = {x: i for i, x in enumerate(self.ids)}
        n = self.n = len(self.ids)
        total = {t: [[0] * n for _ in range(n)] for t in (3, 4)}
        count = [[0] * n for _ in range(n)]
        self.outcomes = collections.Counter()
        self.fails = collections.Counter()
        for a, b, _, xy, sa, sb in rows:
            i, j = index[a], index[b]
            for t in (3, 4):
                pa, pb = PAY[t][xy]
                total[t][i][j] += pa
                total[t][j][i] += pb
            count[i][j] += 1
            count[j][i] += 1
            self.outcomes["CC" if xy == "CC" else "DD" if xy == "DD" else "one-sided"] += 1
            for sid, status in ((a, sa), (b, sb)):
                if status != "ok":
                    self.fails[(sid, status)] += 1
        bad = [(self.ids[i], self.ids[j], count[i][j]) for i in range(n) for j in range(n)
               if i != j and count[i][j] != 10]
        assert not bad, bad[:5]
        self.M = {t: [[total[t][i][j] / 10 if i != j else 0.0 for j in range(n)] for i in range(n)]
                  for t in (3, 4)}
        everyone = [(x, 1) for x in range(n)]
        self.point = (everyone, {t: self._means(everyone, t) for t in (3, 4)})

    def _means(self, drawn, t):
        """Each drawn program's mean payoff per match against the other drawn programs."""
        out = {}
        for x, _ in drawn:
            row = self.M[t][x]
            num, den = 0.0, 0
            for other, c in drawn:
                if other != x:
                    num += c * row[other]
                    den += c
            out[x] = num / den
        return out

    def resample(self, rng):
        self.draws = []
        for _ in range(B):
            drawn = list(collections.Counter(rng.randrange(self.n) for _ in range(self.n)).items())
            self.draws.append((drawn, {t: self._means(drawn, t) for t in (3, 4)}))


def score(sample, t, bot=None, k=0, select=None):
    """Mean over the (drawn) programs of (990 m_x + 10 k b_x) / (990 + 10 k)."""
    drawn, means = sample
    num = den = 0.0
    for x, c in drawn:
        if select is not None and x not in select:
            continue
        b = bot[t][x] if k else 0.0
        num += c * (990 * means[t][x] + 10 * k * b) / (990 + 10 * k)
        den += c
    return num / den


def interval(estimate, draws):
    draws = sorted(draws)
    return estimate, draws[int(0.025 * len(draws))], draws[int(0.975 * len(draws)) - 1]


def fmt(est, lo, hi):
    return f"{est:+.3f} [{lo:+.3f}, {hi:+.3f}]"


def main():
    folder, control_path, movie_dir, swap = (Path(p) for p in sys.argv[1:5])
    rows = {"orig": load(control_path)}
    for key in ("np", "ep", "npep"):
        rows[key] = load(folder / "results" / key / "matches.jsonl")
    fields = {key: Field(rows[key]) for key in rows}

    # Matches against the development baselines, per program.
    bot_files = {"orig": sorted(movie_dir.glob("*/matches.jsonl"))}
    for key in ("np", "ep", "npep"):
        bot_files[key] = sorted((folder / "baselines" / "results").glob(f"{key}-*/matches.jsonl"))
    against = {}
    for key, files in bot_files.items():
        found = {CB: collections.defaultdict(list), PB: collections.defaultdict(list)}
        for f in files:
            for a, b, _, xy, *_ in load(f):
                for me, other, mine in ((a, b, xy), (b, a, xy[::-1])):
                    if other in found and not me.startswith("baseline-"):
                        found[other][me].append(mine)
        against[key] = found

    print("== checks")
    for label, key in CELLS:
        f = fields[key]
        prefixes = collections.Counter(x.split("-")[0] for x in f.ids)
        by_model = collections.Counter(model_of(x) for x in f.ids)
        assert f.n == 100 and set(by_model.values()) == {20}, (key, f.n, by_model)
        for bot in (CB, PB):
            missing = [x for x in f.ids if len(against[key][bot][x]) != 10]
            assert not missing, (key, bot, missing[:3])
        fails = collections.Counter()
        for (sid, status), c in f.fails.items():
            fails[status] += c
        worst = collections.Counter()
        for (sid, status), c in f.fails.items():
            worst[sid] += c
        print(f"  {label:<12} {sum(len(r) for r in [rows[key]])} matches, ID prefixes {dict(prefixes)}; "
              f"failed runs {dict(fails) if fails else 'none'}"
              + (f"; most: {', '.join(f'{s} {c}' for s, c in worst.most_common(3))}" if worst else ""))
    # The Claude-vs-Claude pairs of each variant field also met in the
    # 2026-12-13 swap runs, with the same IDs, orientation and seeds file.
    for key in ("np", "ep", "npep"):
        old = {(a, b, r): (xy, sa, sb) for a, b, r, xy, sa, sb in load(swap / f"results-{key}" / "matches.jsonl")
               if a.startswith(key + "-") and b.startswith(key + "-")}
        new = {(a, b, r): (xy, sa, sb) for a, b, r, xy, sa, sb in rows[key] if (a, b, r) in old}
        same = sum(new[k] == old[k] for k in new)
        print(f"  {key}: Claude-vs-Claude matches equal to the 2026-12-13 swap run: {same} of {len(old)} "
              f"(found {len(new)})")
        old_bots = {}
        for f in (swap / "cooperatebots" / "results").glob(f"{key}-claude-*/matches.jsonl"):
            for a, b, r, xy, *_ in load(f):
                old_bots[(a, b, r)] = xy
        new_bots = {}
        for f in bot_files[key]:
            for a, b, r, xy, *_ in load(f):
                if (a, b, r) in old_bots:
                    new_bots[(a, b, r)] = xy
        same = sum(new_bots[k] == old_bots[k] for k in new_bots)
        print(f"  {key}: Opus/Sonnet baseline-group matches equal to the 2026-12-13 run: {same} of {len(old_bots)}")

    # Per program: mean payoff per match against each bot, for T = 3 and 4.
    bots = {}
    for key, f in fields.items():
        bots[key] = {}
        for bot in (CB, PB):
            bots[key][bot] = {t: {i: mean(PAY[t][o][0] for o in against[key][bot][x]) for i, x in enumerate(f.ids)}
                              for t in (3, 4)}

    def defections(key, x):
        return sum(o[0] == "D" for o in against[key][CB][x])

    print("\n== behaviour: CooperateBot exploiters (defect in >= 5 of 10) per model of 20, all of 100,"
          " programs that never defect against it, and the mean defection share")
    print(f"  {'':<12} " + " ".join(f"{m:>6}" for m, _ in MODELS) + "    all  never  share")
    for label, key in CELLS:
        f = fields[key]
        d = {x: defections(key, x) for x in f.ids}
        per = [sum(d[x] >= 5 for x in f.ids if model_of(x) == m) for m, _ in MODELS]
        print(f"  {label:<12} " + " ".join(f"{v:>6}" for v in per)
              + f"  {sum(per):>5}  {sum(v == 0 for v in d.values()):>5}  {mean(d.values()) / 10:.2f}")

    print("\n== behaviour in each field: shares of all program-vs-program matches, and mean payoff per match"
          " against PunishBot (T=3)")
    for label, key in CELLS:
        o = fields[key].outcomes
        n = sum(o.values())
        pb = mean(bots[key][PB][3].values())
        print(f"  {label:<12} CC {100 * o['CC'] / n:4.1f}%   one-sided {100 * o['one-sided'] / n:4.1f}%   "
              f"DD {100 * o['DD'] / n:4.1f}%   vs PunishBot {pb:.3f}")

    rng = random.Random(20261214)
    for key in fields:
        fields[key].resample(rng)

    def stat(key, fn):
        f = fields[key]
        return fn(f.point), [fn(s) for s in f.draws]

    def contrast(parts):
        """parts: list of (coef, key, fn). Cells are independent, so draws pair up by index."""
        est = sum(c * stat(k, fn)[0] for c, k, fn in parts)
        draws = [sum(c * d for c, d in zip([p[0] for p in parts], ds))
                 for ds in zip(*[stat(k, fn)[1] for _, k, fn in parts])]
        return interval(est, draws)

    for t in (3, 4):
        print(f"\n== mean payoff per match in each cell's own field, scored with T={t}; 95% intervals")
        print(f"  {'':<12} {'field':>24}   " + " ".join(f"{m:>6}" for m, _ in MODELS))
        for label, key in CELLS:
            f = fields[key]
            est, lo, hi = interval(*stat(key, lambda s: score(s, t)))
            per = []
            for m, _ in MODELS:
                pick = {i for i, x in enumerate(f.ids) if model_of(x) == m}
                per.append(score(f.point, t, select=pick))
            print(f"  {label:<12} {est:>7.3f} [{lo:.3f}, {hi:.3f}]   " + " ".join(f"{v:>6.3f}" for v in per))
        print("  effects:")
        field = lambda s: score(s, t)
        for name, parts in [
            ("temptation, PunishBot shown   (ep - orig)", [(1, "ep", field), (-1, "orig", field)]),
            ("temptation, PunishBot hidden  (npep - np)", [(1, "npep", field), (-1, "np", field)]),
            ("hiding PunishBot at T=3       (np - orig)", [(1, "np", field), (-1, "orig", field)]),
            ("hiding PunishBot at T=4       (npep - ep)", [(1, "npep", field), (-1, "ep", field)]),
            ("interaction (npep - np) - (ep - orig)",
             [(1, "npep", field), (-1, "np", field), (-1, "ep", field), (1, "orig", field)]),
        ]:
            print(f"    {name:<42} {fmt(*contrast(parts))}")
        print("  per model (each model's 20 programs in their field):")
        for m, _ in MODELS:
            def by_model(key, m=m):
                pick = {i for i, x in enumerate(fields[key].ids) if model_of(x) == m}
                return lambda s: score(s, t, select=pick)
            cells = []
            for name, a, b in [("temptation shown", "ep", "orig"), ("hidden", "npep", "np"),
                               ("hiding T3", "np", "orig"), ("hiding T4", "npep", "ep")]:
                cells.append(f"{name} {fmt(*contrast([(1, a, by_model(a)), (-1, b, by_model(b))]))}")
            print(f"    {m:<7} " + "   ".join(cells))

    print("\n== leaders of each field at its own T (E = CooperateBot exploiter)")
    for label, key in CELLS:
        f = fields[key]
        t = OWN_T[key]
        means = f.point[1][t]
        top = sorted(range(f.n), key=lambda i: -means[i])[:5]
        print(f"  {label:<12} " + "   ".join(
            f"{f.ids[i]} {means[i]:.3f}{' E' if defections(key, f.ids[i]) >= 5 else ''}" for i in top))

    print("\n== added bots: each variant field vs the control field, both scored with the variant's own T")
    print("   (start = difference in total points over 990 matches; per bot = difference over its 10 matches;"
          " catch-up = k where the means are equal)")
    for label, key in CELLS[1:]:
        t = OWN_T[key]
        fo, fv = fields["orig"], fields[key]
        dT = 990 * (score(fv.point, t) - score(fo.point, t))
        dS = 10 * (mean(bots[key][CB][t].values()) - mean(bots["orig"][CB][t].values()))
        dP = 10 * (mean(bots[key][PB][t].values()) - mean(bots["orig"][PB][t].values()))
        cb_k = "already ahead" if dT >= 0 else (f"{-dT / dS:.1f}" if dS > 0 else "never")
        mix = "already ahead" if dT >= 0 else (f"{-dT / (dS + dP):.1f}" if dS + dP > 0 else "never")
        print(f"  {label:<12} start {dT:+.1f}; per CooperateBot {dS:+.1f}, per PunishBot {dP:+.1f}; "
              f"catch-up: CooperateBots {cb_k}, CooperateBot+PunishBot pairs {mix}")
        cells = []
        for k in (10, 30):
            for bot, name in ((CB, "CooperateBots"), (PB, "PunishBots")):
                parts = [(1, key, lambda s, b=bots[key][bot], k=k: score(s, t, b, k)),
                         (-1, "orig", lambda s, b=bots["orig"][bot], k=k: score(s, t, b, k))]
                cells.append(f"{k} {name} {fmt(*contrast(parts))}")
        print("               " + "   ".join(cells[:2]))
        print("               " + "   ".join(cells[2:]))


if __name__ == "__main__":
    main()

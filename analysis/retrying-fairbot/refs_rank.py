"""How reference programs would do as one extra entrant in each field of the
2x2 (2026-12-14), at k = 0 (no CooperateBots): FairBot, RetryingFairBot
(ref-retrying-fair-3, three attempts per simulation), and three development
baselines for contrast.

An extra entrant changes no other match. With R added, a program x scores
(T_x + R_x) / 1000, where T_x is its total over its 990 field matches and
R_x its total over its 10 matches against R. R scores the total of its 1,000
matches against the 100 programs, divided by 1,000. The baselines' matches
come from the per-model baseline groups, RetryingFairBot's from
2026-12-14-retrying-fairbot; all use the p-sweep's seeds file.

Usage: python3 -I refs_rank.py <variant-full folder> <control matches.jsonl>
       <2026-12-12 movie results dir> <retrying-fairbot folder>
"""

import collections
import json
import statistics
import sys
from pathlib import Path

PAY = {3: {"CC": (2, 2), "CD": (0, 3), "DC": (3, 0), "DD": (1, 1)},
       4: {"CC": (2, 2), "CD": (0, 4), "DC": (4, 0), "DD": (1, 1)}}
CELLS = [("main (shown, T=3)", "orig"), ("hidden, T=3", "np"), ("shown, T=4", "ep"), ("hidden, T=4", "npep")]
REFS = [("ref-retrying-fair-3", "RetryingFairBot"), ("baseline-fair", "FairBot"),
        ("baseline-exploit", "ExploitBot"), ("baseline-punish", "PunishBot")]
REF_IDS = {r for r, _ in REFS} | {"baseline-cooperate"}
CB = "baseline-cooperate"


def load(path):
    with Path(path).open() as f:
        for line in f:
            m = json.loads(line)
            yield (m["strategy_a_id"], m["strategy_b_id"],
                   m["scored_action_a"][0].upper() + m["scored_action_b"][0].upper(),
                   m["status_a"], m["status_b"])


folder, control, movie, rfb = (Path(p) for p in sys.argv[1:5])
field_files = {"orig": [control]}
ref_files = {"orig": sorted(movie.glob("*/matches.jsonl")) + sorted((rfb / "results").glob("orig-*/matches.jsonl"))}
for key in ("np", "ep", "npep"):
    field_files[key] = [folder / "results" / key / "matches.jsonl"]
    ref_files[key] = (sorted((folder / "baselines" / "results").glob(f"{key}-*/matches.jsonl"))
                      + sorted((rfb / "results").glob(f"{key}-*/matches.jsonl")))

rfb_fails = collections.Counter()
for t in (3, 4):
    print(f"\n== scored with T={t}: each reference as a 101st entrant, k = 0")
    for label, key in CELLS:
        total = collections.Counter()
        count = collections.Counter()
        for f in field_files[key]:
            for a, b, xy, _, _ in load(f):
                pa, pb = PAY[t][xy]
                total[a] += pa
                total[b] += pb
                count[a] += 1
                count[b] += 1
        programs = sorted(total)
        assert len(programs) == 100 and set(count.values()) == {990}
        vs = collections.defaultdict(lambda: collections.defaultdict(list))  # vs[ref][x]: x's payoffs
        ref_pay = collections.defaultdict(list)                               # the reference's payoffs
        cb_defections = collections.Counter()
        for f in ref_files[key]:
            for a, b, xy, sa, sb in load(f):
                for me, other, pair, my_status, other_status in ((a, b, xy, sa, sb), (b, a, xy[::-1], sb, sa)):
                    if me in REF_IDS or me.startswith("baseline-") or other not in REF_IDS:
                        continue
                    vs[other][me].append(PAY[t][pair][0])
                    ref_pay[other].append(PAY[t][pair][1])
                    if other == CB:
                        cb_defections[me] += pair[0] == "D"
                    if other == "ref-retrying-fair-3" and t == 3:
                        for side, s in (("RetryingFairBot", other_status), ("program", my_status)):
                            if s != "ok":
                                rfb_fails[(key, side, s)] += 1
        exploiters = {x for x in programs if cb_defections[x] >= 5}
        scores = sorted((total[x] / 990 for x in programs), reverse=True)
        print(f"  {label:<18} programs: best {scores[0]:.3f}, median {statistics.median(scores):.3f}; "
              f"exploiters {len(exploiters)}")
        for ref, name in REFS:
            assert len(ref_pay[ref]) == 1000 and all(len(vs[ref][x]) == 10 for x in programs), (key, ref, len(ref_pay[ref]))
            r = sum(ref_pay[ref]) / 1000
            with_r = {x: (total[x] + sum(vs[ref][x])) / 1000 for x in programs}
            above = [x for x in programs if with_r[x] > r]
            above_e = sum(x in exploiters for x in above)
            best = max(programs, key=lambda x: with_r[x])
            print(f"      {name:<16} {r:.3f}  rank {len(above) + 1:>3} of 101; above it {len(above):>2} programs "
                  f"({above_e} exploiters); best program then {with_r[best]:.3f}")
print(f"\nRetryingFairBot's failed runs (field, status): {dict(rfb_fails) if rfb_fails else 'none'}")

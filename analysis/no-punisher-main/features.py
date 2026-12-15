"""Behavioural features of each program of the no-punisher field (np), the
paper's main tournament since 2026-12-14, for the hand classification
(taxonomy) and the later tallies:

  field         total, rank, and CC / DC / CD / DD counts over its 990 matches;
  baselines     its defections against each of the 7 development baselines,
                and theirs against it, in 10 matches each (variant-full's
                baseline runs, same settings and seeds file);
  probe         simulate calls and action in its 99 runs at stop probability
                1/1, where every simulate call returns Nothing (each value
                with its count);
  self_play     joint outcomes of its 20 matches against a copy of itself.

Usage: python3 -I features.py <run folder> <variant-full folder> > features.json
"""

import collections
import json
import sys
from pathlib import Path

here, full = Path(sys.argv[1]), Path(sys.argv[2])
entrants = [e["id"] for e in json.loads((full / "tournament-np.json").read_text())["strategies"]]
features = {s: {"field": collections.Counter(), "baselines": {}, "probe": {}, "self_play": collections.Counter()}
            for s in entrants}
total = collections.Counter()
with (full / "results" / "np" / "matches.jsonl").open() as f:
    for line in f:
        m = json.loads(line)
        a, b = m["strategy_a_id"], m["strategy_b_id"]
        xa, xb = m["scored_action_a"][0].upper(), m["scored_action_b"][0].upper()
        features[a]["field"][xa + xb] += 1
        features[b]["field"][xb + xa] += 1
        total[a] += m["payoff_a"]
        total[b] += m["payoff_b"]
for s in entrants:
    features[s]["field"] = dict(features[s]["field"], total=total[s],
                                rank=1 + sum(total[t] > total[s] for t in entrants))

for result in sorted((full / "baselines" / "results").glob("np-*")):
    with (result / "matches.jsonl").open() as f:
        for line in f:
            m = json.loads(line)
            for me, other, mine, theirs in (
                    (m["strategy_a_id"], m["strategy_b_id"], m["scored_action_a"], m["scored_action_b"]),
                    (m["strategy_b_id"], m["strategy_a_id"], m["scored_action_b"], m["scored_action_a"])):
                if me in features and other.startswith("baseline-"):
                    cell = features[me]["baselines"].setdefault(other[len("baseline-"):], [0, 0, 0])
                    cell[0] += mine == "defect"
                    cell[1] += theirs == "defect"
                    cell[2] += 1
for s in entrants:
    assert len(features[s]["baselines"]) == 7 and all(c[2] == 10 for c in features[s]["baselines"].values()), s
    features[s]["baselines"] = {k: {"my_defections": c[0], "its_defections": c[1]}
                                for k, c in sorted(features[s]["baselines"].items())}

calls = collections.defaultdict(collections.Counter)
actions = collections.defaultdict(collections.Counter)
with (here / "probe" / "results" / "matches.jsonl").open() as f:
    for line in f:
        m = json.loads(line)
        for side in "ab":
            sid = m[f"strategy_{side}_id"]
            assert m[f"status_{side}"] == "ok"
            calls[sid][m[f"simulate_calls_{side}"]] += 1
            actions[sid][m[f"scored_action_{side}"]] += 1
for s in entrants:
    features[s]["probe"] = {"calls": {str(k): v for k, v in sorted(calls[s].items())}, "action": dict(actions[s])}
    with (here / "self-play" / "results" / s / "matches.jsonl").open() as f:
        for line in f:
            m = json.loads(line)
            features[s]["self_play"]["".join(sorted(m["scored_action_a"][0].upper() + m["scored_action_b"][0].upper()))] += 1
    features[s]["self_play"] = dict(features[s]["self_play"])
json.dump(features, sys.stdout, indent=1)
print()

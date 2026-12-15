"""Configs for the full 2x2 of development variants, 2026-12-14.

Rebeca's three variants now have 20 programs from each of the five models
(osgt-strategy d75cb1f). Here each variant gets the tournament the
2026-12-13 swap runs used, with every one of the 100 programs swapped:

  np    no-punisher        (runs/no-punisher),          PunishBot hidden, T = 3
  ep    more-exploit-payoff (runs/more-exploit-payoff), PunishBot shown,  T = 4
  npep  no-punisher-exploit4 (runs/no-punisher-exploit4), hidden,         T = 4

The fourth cell, PunishBot shown and T = 3, is the p-sweep's fresh 1/6
control of the main tournament's 100 programs.

1. strategies/<prefix>-<model>-<run>.hs, copied from the run folders.
2. tournament-<prefix>.json: settings and entrant order of the control
   (tournament-p1_6.json). The k-th original of each model (in the control's
   order) is replaced by the k-th variant run of that model by run number.
   Opus and Sonnet keep their numbers, as in the swap runs. Neon, Astra and
   Sol have gaps where failed runs were redone, so their numbers can differ.
   Seeds are keyed by entrant IDs, so the slot only fixes the orientation.
3. shards/<prefix>/shard-ij.json: six overlapping shards, as make_npep.py
   made them. Entrants are dealt into four groups by position, and each shard
   holds two groups in the full config's order. Every pair then meets in at
   least one shard with the orientation and seeds of a single run.
4. baselines/configs/<prefix>-<model>.json: each model's 20 programs with
   the 7 development baselines (include_baselines), for the CooperateBot and
   PunishBot matches.

Usage: python3 -I make_full.py <this folder> <p-sweep folder> <osgt-strategy root>
"""

import hashlib
import itertools
import json
import shutil
import sys
from pathlib import Path

here, sweep, strategy_repo = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
control = json.loads((sweep / "tournament-p1_6.json").read_text())
settings = {key: value for key, value in control.items() if key != "strategies"}
models = ["claude-opus-5-5", "claude-sonnet-5-5", "gemini-4-neon", "gpt-6-astra", "gpt-6.1-sol"]
variants = {"np": "no-punisher", "ep": "more-exploit-payoff", "npep": "no-punisher-exploit4"}


def model_of(sid: str) -> str:
    for m in models:
        if sid.startswith(m + "-"):
            return m
    raise SystemExit(f"unknown model in {sid}")


(here / "strategies").mkdir(exist_ok=True)
mapping_lines = ["variant\toriginal\treplacement"]
for prefix, folder in variants.items():
    runs = {}
    for m in models:
        run_dirs = sorted(p for p in (strategy_repo / "runs" / folder / m).iterdir() if p.is_dir())
        if len(run_dirs) != 20:
            sys.exit(f"{folder}/{m}: {len(run_dirs)} runs, expected 20")
        runs[m] = []
        for run in run_dirs:
            source = run / "strategy.hs"
            sid = f"{prefix}-{m}-{run.name}"
            target = here / "strategies" / f"{sid}.hs"
            shutil.copyfile(source, target)
            if hashlib.sha256(source.read_bytes()).digest() != hashlib.sha256(target.read_bytes()).digest():
                sys.exit(f"copy of {source} differs")
            runs[m].append(sid)

    entrants = []
    taken = {m: 0 for m in models}
    for entry in control["strategies"]:
        m = model_of(entry["id"])
        sid = runs[m][taken[m]]
        taken[m] += 1
        entrants.append({"id": sid, "path": f"strategies/{sid}.hs"})
        mapping_lines.append(f"{prefix}\t{entry['id']}\t{sid}")
    assert all(n == 20 for n in taken.values()), taken
    assert len({e["id"] for e in entrants}) == 100
    (here / f"tournament-{prefix}.json").write_text(json.dumps(dict(settings, strategies=entrants), indent=2) + "\n")
    print(f"tournament-{prefix}.json: {len(entrants)} entrants")

    shard_dir = here / "shards" / prefix
    shard_dir.mkdir(parents=True, exist_ok=True)
    groups = [set(range(g, len(entrants), 4)) for g in range(4)]
    for i, j in itertools.combinations(range(4), 2):
        members = [{"id": e["id"], "path": "../../" + e["path"]}
                   for n, e in enumerate(entrants) if n in groups[i] | groups[j]]
        (shard_dir / f"shard-{i}{j}.json").write_text(json.dumps(dict(settings, strategies=members), indent=2) + "\n")
    print(f"  6 shards of {len(entrants) // 2} entrants")

    cb = here / "baselines" / "configs"
    cb.mkdir(parents=True, exist_ok=True)
    for m in models:
        config = dict(settings, include_baselines=True,
                      strategies=[{"id": i, "path": f"../../strategies/{i}.hs"} for i in runs[m]])
        (cb / f"{prefix}-{m}.json").write_text(json.dumps(config, indent=2) + "\n")
    print(f"  5 baseline configs")

(here / "mapping.tsv").write_text("\n".join(mapping_lines) + "\n")
print("mapping.tsv written")

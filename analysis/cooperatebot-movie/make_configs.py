"""Write the tournament configurations of the 2026-12-12 CooperateBot movie.

Question: how does the order of tournament 003's field change as unconditional
cooperators are added? A CooperateBot plays every program the same way whoever
else is in the field, so adding k of them only needs each program's matches
against CooperateBot (10 per program, at 003's settings). The development
baselines come with `include_baselines`, which also gives FairBot and
ExploitBot as reference entrants.

To keep the run short, the 100 programs are split into five tournaments, one
per model (20 programs plus the 7 baselines each). With the p-sweep's seeds
file, every program-vs-program match replays the same match of the sweep's
p = 1/6 run, and repetitions 1-3 of the baseline matches replay its
p1_6_baselines run, so both serve as checks.

Usage: python3 -I make_configs.py <run folder> <p-sweep folder>
"""
import json
import sys
from pathlib import Path

run = Path(sys.argv[1])
sweep = Path(sys.argv[2])
base = json.loads((sweep / "tournament-p1_6.json").read_text())
assert base["simulation_depth_stop_probability"] == "1/6"
assert base["repetitions_per_pair"] == 10 and len(base["strategies"]) == 100

models = ["claude-opus-5-5", "claude-sonnet-5-5", "gemini-4-neon", "gpt-6-astra", "gpt-6.1-sol"]
settings = {k: v for k, v in base.items() if k != "strategies"}
settings["include_baselines"] = True

(run / "configs").mkdir(parents=True, exist_ok=True)
total = 0
for model in models:
    strategies = [
        {"id": s["id"], "path": f"../../{sweep.name}/{s['path']}"}
        for s in base["strategies"]
        if s["id"].rsplit("-", 1)[0] == model
    ]
    assert len(strategies) == 20, (model, len(strategies))
    total += len(strategies)
    config = dict(settings, strategies=strategies)
    (run / "configs" / f"{model}.json").write_text(json.dumps(config, indent=2) + "\n")
assert total == 100
print(f"wrote {len(models)} configs, settings: {json.dumps(settings)}")

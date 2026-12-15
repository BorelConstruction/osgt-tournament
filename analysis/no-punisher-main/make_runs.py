"""Configs for the checks of the no-punisher field (np), the paper's main
tournament since 2026-12-14.

Every run keeps the field's settings (those of the p-sweep's fresh 1/6
control: 1,000,000 simulate calls, 5 s and 256 MB per run, no self-play, no
baselines) and the p-sweep's seeds file, and changes only what its check
needs:

  probe/      stop probability 1/1, so every simulate call returns Nothing;
              1 repetition and a 100,000-call limit. A run's simulate_calls is
              then the number of calls the program makes when nothing answers,
              which checks the hand classification of retries.
  self-play/  one config per program: the program alone, with self-play on,
              20 repetitions, so its only match is against a copy of itself.
  sweep/      the field at other stop probabilities, with FairBot
              (plain-mirror.hs) and RetryingFairBot (ref-retrying-fair-3.hs)
              added as entrants 101 and 102: p 1/3, 1/12 and 1/24 with 3
              repetitions, 1/100 and 1/1000 with 1. Each p is played as six
              overlapping shards (the design of variant-full/make_full.py):
              the entrants are dealt into four groups by position, and each
              shard holds two groups in the full order, so every pair meets in
              at least one shard with the orientation and seeds of a single
              run. Seeds are keyed by the two entrant IDs and the repetition,
              so the added entrants change no other match.

The field's entrant order is tournament-np.json's, so a match between two np
programs gets the same orientation and seeds as in the field itself.

Usage (from the repository root):
  python3 -I analysis/no-punisher-main/make_runs.py <run folder> \
    tournaments/2026-12-14-variant-full analysis/no-punisher-main/plain-mirror.hs \
    analysis/retrying-fairbot/ref-retrying-fair-3.hs
"""

import itertools
import json
import os
import shutil
import sys
from pathlib import Path

here, full = Path(sys.argv[1]).resolve(), Path(sys.argv[2]).resolve()
fairbot, retrying = Path(sys.argv[3]).resolve(), Path(sys.argv[4]).resolve()

field = json.loads((full / "tournament-np.json").read_text())
settings = {key: value for key, value in field.items() if key != "strategies"}
assert settings["simulation_depth_stop_probability"] == "1/6" and settings["repetitions_per_pair"] == 10
assert len(field["strategies"]) == 100

strategies = here / "strategies"
strategies.mkdir(parents=True, exist_ok=True)
programs = []
for entry in field["strategies"]:
    target = strategies / f"{entry['id']}.hs"
    shutil.copyfile(full / entry["path"], target)
    programs.append((entry["id"], target))
references = []
for sid, source in (("plain-mirror", fairbot), ("ref-retrying-fair-3", retrying)):
    target = strategies / f"{sid}.hs"
    shutil.copyfile(source, target)
    references.append((sid, target))


def write(config_path: Path, entrants, **changes) -> None:
    """Strategy paths are relative to the config file: the runner sees the
    repository under another absolute path inside the dev container."""
    config_path.parent.mkdir(parents=True, exist_ok=True)
    listed = [{"id": sid, "path": os.path.relpath(path, config_path.parent)} for sid, path in entrants]
    config_path.write_text(json.dumps(dict(settings, **changes, strategies=listed), indent=2) + "\n")


write(here / "probe" / "tournament.json", programs,
      simulation_depth_stop_probability="1/1", repetitions_per_pair=1, simulate_call_limit=100000)
print("probe: 100 programs at p = 1/1, 1 repetition")

for sid, path in programs:
    write(here / "self-play" / "configs" / f"{sid}.json", [(sid, path)],
          include_self_play=True, repetitions_per_pair=20)
print("self-play: 100 configs, 20 repetitions")

sweep = {"p1_3": ("1/3", 3), "p1_12": ("1/12", 3), "p1_24": ("1/24", 3),
         "p1_100": ("1/100", 1), "p1_1000": ("1/1000", 1)}
entrants = programs + references
groups = [set(range(g, len(entrants), 4)) for g in range(4)]
for name, (p, repetitions) in sweep.items():
    full_config = here / "sweep" / name / "tournament.json"
    write(full_config, entrants, simulation_depth_stop_probability=p, repetitions_per_pair=repetitions)
    for i, j in itertools.combinations(range(4), 2):
        members = [e for n, e in enumerate(entrants) if n in groups[i] | groups[j]]
        write(here / "sweep" / name / f"shard-{i}{j}.json", members,
              simulation_depth_stop_probability=p, repetitions_per_pair=repetitions)
    print(f"sweep {name}: p {p}, {repetitions} repetitions, {len(entrants)} entrants in 6 shards")

"""Configs that play one reference entrant, RetryingFairBot
(strategies/ref-retrying-fair-3.hs), against every program of the four
fields of the 2x2 (2026-12-14):
  orig  the main tournament's 100 programs (p-sweep fresh 1/6 control)
  np, ep, npep  Rebeca's variants (2026-12-14-variant-full)
Each config holds one model's 20 programs, under their field IDs, and the
reference entrant last, with the control's settings. Seeds are keyed by
entrant IDs and repetition, so each match gets the seeds it would get in a
full round robin with the reference added.

Usage: python3 -I make_refs.py <this folder> <p-sweep folder> <variant-full folder>
"""

import json
import os
import sys
from pathlib import Path

here, sweep, full = (Path(p).resolve() for p in sys.argv[1:4])
control = json.loads((sweep / "tournament-p1_6.json").read_text())
settings = {key: value for key, value in control.items() if key != "strategies"}
models = ["claude-opus-5-5", "claude-sonnet-5-5", "gemini-4-neon", "gpt-6-astra", "gpt-6.1-sol"]
configs = here / "configs"


def rel(path: Path) -> str:
    """Strategy paths are relative to the config file: the runner sees the
    repository under another absolute path inside the dev container."""
    return os.path.relpath(path, configs)


ref = {"id": "ref-retrying-fair-3", "path": rel(here / "strategies" / "ref-retrying-fair-3.hs")}

fields = {"orig": [(e["id"], sweep / e["path"]) for e in control["strategies"]]}
for prefix in ("np", "ep", "npep"):
    config = json.loads((full / f"tournament-{prefix}.json").read_text())
    fields[prefix] = [(e["id"], full / e["path"]) for e in config["strategies"]]

configs.mkdir(exist_ok=True)
for key, entrants in fields.items():
    assert len(entrants) == 100
    for m in models:
        for sid, path in entrants:
            assert m not in sid or path.exists(), path
        group = [{"id": sid, "path": rel(path)} for sid, path in entrants if m in sid]
        assert len(group) == 20, (key, m, len(group))
        (configs / f"{key}-{m}.json").write_text(
            json.dumps(dict(settings, strategies=group + [ref]), indent=2) + "\n")
print(f"wrote {len(fields) * len(models)} configs")

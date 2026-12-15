"""Configs for the exploitation ablation of a variant field (2026-12-14).

Each exploiter x of the field has a hand-written copy without its
exploitation logic (ablated/<prefix>/<id>.hs next to this script; the
comment at the top of each copy says what it removed). The ablation needs
x's copy against each of the other 99 field originals, one at a time, with
the seeds of the same match in the field run. Seeds are keyed by the two
entrant IDs and the repetition, so a copy entered under its original's ID
gets them; listing every run's entrants in the field config's order keeps
each pair's orientation (who is strategy a).

A run plays every pair of its entrants, and a copy and its original share an
ID, so they cannot meet in one run. The runs below cover every (copy x,
original y) pair, y != x, exactly once without playing every copy against
every original in its own tournament:

  rest       the copies C with every original outside C (skipped when every
             program has a copy): covers x in C against y outside C;
  h<path>    recursive halves of C in field order. A group G is split into a
             first half A and a second half B; one run holds the copies of A
             with the originals of B, another the copies of B with the
             originals of A; then each half is split again. Two members of
             C first fall into different halves at one level, and that
             level's run with x's half as copies covers (x, y).

About half of each run's pairs are copy-vs-original; the rest are
original-vs-original, which must replay the field (a check), and
copy-vs-copy, which are not used. For 100 copies this is 198 runs and about
195,000 matches, four times the field.

  base-<model>  each model's copies with the 7 development baselines
                (include_baselines): every copy's 10 matches against
                CooperateBot (it must cooperate in all of them) and against
                the other baselines, to compare with the originals'.

Usage: python3 -I make_ablation.py <ablation run folder> <variant-full folder> <prefix>
The run folder must hold ablated/<prefix>/<id>.hs. Writes
configs/<prefix>/*.json and configs/<prefix>/copies.txt there.
"""
import json
import sys
from pathlib import Path

run, full, prefix = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3]
field = json.loads((full / f"tournament-{prefix}.json").read_text())
settings = {k: v for k, v in field.items() if k != "strategies"}
assert settings["include_baselines"] is False and settings["include_self_play"] is False
entrants = field["strategies"]
ids = [e["id"] for e in entrants]
copies = [i for i in ids if (run / "ablated" / prefix / f"{i}.hs").is_file()]
assert copies, f"no copies in {run / 'ablated' / prefix}"
MODELS = ["claude-opus-5-5", "claude-sonnet-5-5", "gemini-4-neon", "gpt-6-astra", "gpt-6.1-sol"]

out = run / "configs" / prefix
out.mkdir(parents=True, exist_ok=True)
for old in out.glob("*.json"):
    old.unlink()


def entry(sid, copy):
    """Paths are relative to configs/<prefix>/ in the run folder."""
    if copy:
        return {"id": sid, "path": f"../../ablated/{prefix}/{sid}.hs"}
    return {"id": sid, "path": f"../../../{full.name}/strategies/{sid}.hs"}


runs = {}


def add(name, copy_ids, original_ids):
    members = set(copy_ids) | set(original_ids)
    assert not set(copy_ids) & set(original_ids)
    runs[name] = [entry(i, i in copy_ids) for i in ids if i in members]


rest = [i for i in ids if i not in copies]
if rest:
    add("rest", copies, rest)


def halves(group, path):
    if len(group) < 2:
        return
    a, b = group[: len(group) // 2], group[len(group) // 2:]
    add(f"h{path}-a", a, b)
    add(f"h{path}-b", b, a)
    halves(a, path + "0")
    halves(b, path + "1")


halves(copies, "")

# Check the cover: every (copy, original) pair exactly once, field order kept.
seen = {}
for name, members in runs.items():
    order = [ids.index(e["id"]) for e in members]
    assert order == sorted(order), name
    cs = [e["id"] for e in members if "/ablated/" in e["path"]]
    os_ = [e["id"] for e in members if "/ablated/" not in e["path"]]
    for x in cs:
        for y in os_:
            assert (x, y) not in seen, (x, y, name, seen[(x, y)])
            seen[(x, y)] = name
missing = [(x, y) for x in copies for y in ids if y != x and (x, y) not in seen]
assert not missing, missing[:5]

reps = settings["repetitions_per_pair"]
matches = 0
for name, members in runs.items():
    (out / f"{name}.json").write_text(json.dumps(dict(settings, strategies=members), indent=2) + "\n")
    matches += len(members) * (len(members) - 1) // 2 * reps
for model in MODELS:
    group = [i for i in copies if i.startswith(f"{prefix}-{model}-")]
    if not group:
        continue
    config = dict(settings, include_baselines=True, strategies=[entry(i, True) for i in group])
    (out / f"base-{model}.json").write_text(json.dumps(config, indent=2) + "\n")
    n = len(group) + 7
    matches += n * (n - 1) // 2 * reps
(out / "copies.txt").write_text("\n".join(copies) + "\n")
print(f"{prefix}: {len(copies)} copies, {len(runs)} cover runs + baseline runs, "
      f"{len(seen)} (copy, original) pairs covered once, about {matches} matches in all")

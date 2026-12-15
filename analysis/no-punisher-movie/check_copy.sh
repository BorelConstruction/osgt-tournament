#!/usr/bin/env bash
# Quick check of one ablated copy while it is written (2026-12-14). Validates
# the copy, plays it and its original against the 7 development baselines
# (`osgt baselines`, development settings, 10 matches each) and prints both
# programs' defections per baseline. A copy passes if it is accepted with no
# diagnostics and cooperates in all 10 matches against CooperateBot. The
# tournament-settings check is the base-<model> runs of run_ablation.sh.
# Run from anywhere in the repository (WSL, with the dev container):
#   bash analysis/no-punisher-movie/check_copy.sh <prefix> <id> [copy file]
# The copy file defaults to ablated/<prefix>/<id>.hs next to this script. It
# is copied into the run folder (tournaments/2026-12-14-no-punisher-ablation)
# before the checks; the original is read from the variant-full folder.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
cd "$(git -C "$here" rev-parse --show-toplevel)" || exit 1
prefix=$1
id=$2
src=${3:-$here/ablated/$prefix/$id.hs}
dir=tournaments/2026-12-14-no-punisher-ablation
original=tournaments/2026-12-14-variant-full/strategies/$id.hs
[ -f "$original" ] || { echo "no original $original"; exit 1; }
mkdir -p "$dir/ablated/$prefix" "$dir/checks/dev"
cp "$src" "$dir/ablated/$prefix/$id.hs"
docker ps -q | grep -q . || devcontainer up --workspace-folder . >/dev/null 2>&1
bin=$(devcontainer exec --workspace-folder . cabal list-bin osgt 2>/dev/null | tail -1)
out=$dir/checks/dev
devcontainer exec --workspace-folder . bash -c '
  bin=$0; copy=$1; original=$2; out=$3; id=$4
  "$bin" validate "$copy" --json > "$out/$id.validate.json" 2> /dev/null
  "$bin" baselines "$copy" > "$out/$id.copy.json" 2> /dev/null
  [ -s "$out/$id.original.json" ] || "$bin" baselines "$original" > "$out/$id.original.json" 2> /dev/null
  ' "$bin" "$dir/ablated/$prefix/$id.hs" "$original" "$out" "$id"
python3 -I - "$out" "$id" <<'EOF'
import json
import sys
from pathlib import Path

out, sid = Path(sys.argv[1]), sys.argv[2]


def read(name):
    try:
        return json.loads((out / f"{sid}.{name}.json").read_text())
    except (OSError, ValueError) as e:
        return {"status": f"unreadable ({e.__class__.__name__})"}


v, o, c = read("validate"), read("original"), read("copy")
print(f"{sid}: validate {v.get('status')}, diagnostics {v.get('diagnostics') or 'none'}")
if o.get("status") != "ok" or c.get("status") != "ok":
    print(f"baselines status: original {o.get('status')}, copy {c.get('status')}")
    sys.exit(1)


def table(report):
    rows = {}
    for r in report["results"]:
        joint = r["joint_actions"]
        rows[r["baseline"]] = (r["submission_actions"].get("defect", 0),
                               joint.get("CD", 0) + joint.get("DD", 0), r["matches"])
    return rows


to, tc = table(o), table(c)
print("baseline              program D: original -> copy    baseline's D: original -> copy")
for b in to:
    flag = "" if to[b][0] == tc[b][0] else "   <- changed"
    print(f"  {b:20} {to[b][0]:3} -> {tc[b][0]:3} of {tc[b][2]:2}           "
          f"{to[b][1]:3} -> {tc[b][1]:3}{flag}")
ok = v.get("status") == "accepted" and not v.get("diagnostics") and tc["cooperate"][0] == 0
print("PASS" if ok else "FAIL", "(accepted, no diagnostics, cooperates with CooperateBot in all 10)")
sys.exit(0 if ok else 1)
EOF

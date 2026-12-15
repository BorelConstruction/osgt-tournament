#!/usr/bin/env bash
# Exploitation ablation of the no-punisher variant fields, 2026-12-14
# (make_ablation.py explains the design). Copies the committed ablated
# programs into the run folder, writes the configs, validates every copy and
# plays all runs with the variant-full runs' settings and seeds file (the
# p-sweep's), at most 8 at once, the biggest first. Then
# ablation_report.py gives each exploiter's gain and break-even.
# Run from anywhere in the repository (WSL, with the dev container):
#   bash analysis/no-punisher-movie/run_ablation.sh [run folder] [prefix ...]
# The run folder is repo-relative, under the git-excluded tournaments/, and
# must be a sibling of the variant-full folder; the defaults are the
# 2026-12-14 run and the prefixes np and npep.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
cd "$(git -C "$here" rev-parse --show-toplevel)" || exit 1
dir=${1:-tournaments/2026-12-14-no-punisher-ablation}
shift
prefixes=${*:-np npep}
# The job list, timings and build log are per call (tag = the prefixes), so
# two calls for different prefixes can run at once.
tag=$(echo $prefixes | tr ' ' '-')
full=tournaments/2026-12-14-variant-full
sweep=tournaments/2026-12-07-p-sweep
for p in $prefixes; do
  mkdir -p "$dir/ablated/$p"
  cp "$here/ablated/$p"/*.hs "$dir/ablated/$p/"
  python3 -I "$here/make_ablation.py" "$dir" "$full" "$p" || exit 1
done
docker ps -q | grep -q . || devcontainer up --workspace-folder . >/dev/null 2>&1
devcontainer exec --workspace-folder . cabal build osgt > "$dir/build-$tag.log" 2>&1 || { echo "build failed, see build-$tag.log"; exit 1; }
bin=$(devcontainer exec --workspace-folder . cabal list-bin osgt 2>/dev/null | tail -1)
echo "binary: $bin"
echo "commit: $(git rev-parse --short HEAD), uncommitted outside tournaments/: $(git status --porcelain -- . ':!tournaments' | wc -l)"

# Validate every copy (one container call, so the loop runs inside it).
mkdir -p "$dir/checks/validate"
devcontainer exec --workspace-folder . bash -c '
  bin=$0; dir=$1; shift
  for p in "$@"; do
    for f in "$dir/ablated/$p"/*.hs; do
      "$bin" validate "$f" --json > "$dir/checks/validate/$(basename "$f" .hs).json"
    done
  done' "$bin" "$dir" $prefixes
python3 -I -c '
import json, sys
from pathlib import Path
files = sorted(Path(sys.argv[1]).glob("*.json"))
bad = [p.stem for p in files
       if (lambda v: v["status"] != "accepted" or v["diagnostics"])(json.loads(p.read_text()))]
print("validation:", len(files), "copies,", "problems:", bad or "none")
sys.exit(1 if bad or not files else 0)' "$dir/checks/validate" || exit 1

# Play: one job per config, the biggest configs first.
mkdir -p "$dir/logs"
timings=$dir/timings-$tag.txt
: > "$timings"
for p in $prefixes; do
  for f in "$dir/configs/$p"/*.json; do
    n=$(grep -c '"id"' "$f")
    echo "$n $f $dir/results/$p/$(basename "$f" .json) $dir/logs/$p-$(basename "$f" .json).log"
  done
done | sort -rn | cut -d' ' -f2- > "$dir/jobs-$tag.txt"
echo "jobs: $(wc -l < "$dir/jobs-$tag.txt")"
export bin dir sweep timings
xargs -P 8 -L 1 bash -c '
  config=$0; out=$1; log=$2
  mkdir -p "$(dirname "$out")"
  start=$(date +%s)
  devcontainer exec --workspace-folder . "$bin" tournament "$config" \
    --seeds-file "$sweep/seeds.txt" --output-dir "$out" > "$log" 2>&1
  echo "$(basename "$out") ($config) exit $? after $(( $(date +%s) - start )) s" >> "$timings"
' < "$dir/jobs-$tag.txt"
echo "all done: $(grep -c ' exit 0 ' "$timings") of $(wc -l < "$dir/jobs-$tag.txt") runs exited 0"

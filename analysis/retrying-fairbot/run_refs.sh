#!/usr/bin/env bash
# RetryingFairBot against the four fields of the 2x2 (make_refs.py), with the
# p-sweep's seeds file and the same binary as the field runs. At most 8 runs
# at once. Run from anywhere in the repository (WSL, with the dev container):
#   bash analysis/retrying-fairbot/run_refs.sh [run folder]
# The run folder is repo-relative, under the git-excluded tournaments/; the
# default is the 2026-12-14 run. The bot, ref-retrying-fair-3.hs, is the one
# committed next to this script.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
cd "$(git -C "$here" rev-parse --show-toplevel)" || exit 1
dir=${1:-tournaments/2026-12-14-retrying-fairbot}
sweep=tournaments/2026-12-07-p-sweep
mkdir -p "$dir/strategies"
cp "$here/ref-retrying-fair-3.hs" "$dir/strategies/"
python3 -I "$here/make_refs.py" "$dir" "$sweep" tournaments/2026-12-14-variant-full || exit 1
docker ps -q | grep -q . || devcontainer up --workspace-folder . >/dev/null 2>&1
devcontainer exec --workspace-folder . cabal build osgt > "$dir/build.log" 2>&1 || { echo "build failed, see build.log"; exit 1; }
bin=$(devcontainer exec --workspace-folder . cabal list-bin osgt 2>/dev/null | tail -1)
echo "commit: $(git rev-parse --short HEAD)"
mkdir -p "$dir/logs" "$dir/results"
: > "$dir/timings.txt"
export bin dir sweep
ls "$dir"/configs/*.json | xargs -P 8 -I {} bash -c '
  config={}; name=$(basename "$config" .json)
  start=$(date +%s)
  devcontainer exec --workspace-folder . "$bin" tournament "$config" \
    --seeds-file "$sweep/seeds.txt" --output-dir "$dir/results/$name" > "$dir/logs/$name.log" 2>&1
  status=$?
  echo "$name exit $status after $(( $(date +%s) - start )) s" >> "$dir/timings.txt"
'
echo "all done"
sort "$dir/timings.txt"

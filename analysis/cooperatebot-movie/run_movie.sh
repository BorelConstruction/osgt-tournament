#!/usr/bin/env bash
# CooperateBot movie for tournament 003 (2026-12-12): every program's matches
# against the development baselines, CooperateBot among them, at 003's
# settings (p = 1/6, 10 repetitions). make_configs.py explains the design.
# Run from anywhere in the repository (WSL, with the dev container):
#   bash analysis/cooperatebot-movie/run_movie.sh [run folder] [p-sweep folder]
# Both folders are repo-relative, under the git-excluded tournaments/, and
# must be siblings. The defaults are the 2026-12-12 run.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
cd "$(git -C "$here" rev-parse --show-toplevel)" || exit 1
dir=${1:-tournaments/2026-12-12-cooperatebot-movie}
sweep=${2:-tournaments/2026-12-07-p-sweep}
mkdir -p "$dir"
python3 -I "$here/make_configs.py" "$dir" "$sweep" || exit 1
docker ps -q | grep -q . || devcontainer up --workspace-folder . >/dev/null 2>&1
devcontainer exec --workspace-folder . cabal build osgt > "$dir/build.log" 2>&1 || { echo "build failed, see build.log"; exit 1; }
bin=$(devcontainer exec --workspace-folder . cabal list-bin osgt 2>/dev/null | tail -1)
echo "binary: $bin"
echo "commit: $(git rev-parse --short HEAD)"
mkdir -p "$dir/results" "$dir/logs"
: > "$dir/timings.txt"
for f in "$dir"/configs/*.json; do
  name=$(basename "$f" .json)
  (
    start=$(date +%s)
    devcontainer exec --workspace-folder . "$bin" tournament "$f" \
      --seeds-file "$sweep/seeds.txt" --output-dir "$dir/results/$name" > "$dir/logs/$name.log" 2>&1
    echo "$name exit $? after $(( $(date +%s) - start )) s" >> "$dir/timings.txt"
  ) &
done
wait
echo "all done"
cat "$dir/timings.txt"

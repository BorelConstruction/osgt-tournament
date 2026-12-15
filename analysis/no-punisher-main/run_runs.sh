#!/usr/bin/env bash
# Checks of the no-punisher field (np), the paper's main tournament since
# 2026-12-14; make_runs.py explains each run. Same binary, settings and
# p-sweep seeds file as the field run (variant-full). Phases, in order:
#   1. the no-answer probe and the 100 self-play tournaments, 8 at a time;
#   2. the sweep's shards at p 1/3, 1/12 and 1/24, 8 at a time, slowest first;
#   3. the shards at p 1/100, then those at 1/1000, 6 at a time, as in the
#      main tournament's small-p runs of 2026-12-07 (at small p, failures are
#      timeouts, which depend on how loaded the machine is).
# Afterwards merge_sweep.py merges each p's shards.
# Run from anywhere in the repository (WSL, with the dev container):
#   bash analysis/no-punisher-main/run_runs.sh [run folder]
# The run folder is repo-relative, under the git-excluded tournaments/; the
# default is the 2026-12-14 run.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
cd "$(git -C "$here" rev-parse --show-toplevel)" || exit 1
dir=${1:-tournaments/2026-12-14-no-punisher-main}
sweep=tournaments/2026-12-07-p-sweep
mkdir -p "$dir"
python3 -I "$here/make_runs.py" "$dir" tournaments/2026-12-14-variant-full \
  "$here/plain-mirror.hs" analysis/retrying-fairbot/ref-retrying-fair-3.hs || exit 1
docker ps -q | grep -q . || devcontainer up --workspace-folder . >/dev/null 2>&1
devcontainer exec --workspace-folder . cabal build osgt > "$dir/build.log" 2>&1 || { echo "build failed, see build.log"; exit 1; }
bin=$(devcontainer exec --workspace-folder . cabal list-bin osgt 2>/dev/null | tail -1)
echo "binary: $bin"
echo "commit: $(git rev-parse --short HEAD), uncommitted: $(git status --porcelain -- . ':!tournaments' | wc -l)"
mkdir -p "$dir/logs"
: > "$dir/timings.txt"

# One job per line: config, output folder, log.
{
  echo "$dir/probe/tournament.json $dir/probe/results $dir/logs/probe.log"
  for f in "$dir"/self-play/configs/*.json; do
    name=$(basename "$f" .json)
    echo "$f $dir/self-play/results/$name $dir/logs/self-play-$name.log"
  done
} > "$dir/jobs-1.txt"
: > "$dir/jobs-2.txt"
for p in p1_24 p1_12 p1_3; do
  for f in "$dir"/sweep/$p/shard-*.json; do
    name=$(basename "$f" .json)
    echo "$f $dir/sweep/$p/results/$name $dir/logs/$p-$name.log" >> "$dir/jobs-2.txt"
  done
done
for p in p1_100 p1_1000; do
  for f in "$dir"/sweep/$p/shard-*.json; do
    name=$(basename "$f" .json)
    echo "$f $dir/sweep/$p/results/$name $dir/logs/$p-$name.log"
  done > "$dir/jobs-$p.txt"
done

export bin dir sweep
play() {
  xargs -P "$1" -L 1 bash -c '
    config=$0; out=$1; log=$2
    mkdir -p "$(dirname "$out")"
    start=$(date +%s)
    devcontainer exec --workspace-folder . "$bin" tournament "$config" \
      --seeds-file "$sweep/seeds.txt" --output-dir "$out" > "$log" 2>&1
    status=$?
    echo "$out exit $status after $(( $(date +%s) - start )) s" >> "$dir/timings.txt"
  ' < "$2"
  echo "$(date +%T) done: $2"
}
play 8 "$dir/jobs-1.txt"
play 8 "$dir/jobs-2.txt"
play 6 "$dir/jobs-p1_100.txt"
play 6 "$dir/jobs-p1_1000.txt"
echo "all done"
echo "nonzero exits: $(grep -vc ' exit 0 ' "$dir/timings.txt")"

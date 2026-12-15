#!/usr/bin/env bash
# Full 2x2 of development variants, 2026-12-14 (make_full.py explains the
# design): for each of np, ep and npep, six overlapping shards of the
# 100-program field, plus each model's 20 programs against the 7 development
# baselines. Same binary, settings and p-sweep seeds file as the 2026-12-13
# swap runs. At most 8 runs at once (8 cores), the heavy shards first.
# Afterwards merge_full.py writes results/<prefix>/matches.jsonl:
#   python3 -I analysis/variant-full/merge_full.py <run folder>
# Run from anywhere in the repository (WSL, with the dev container):
#   bash analysis/variant-full/run_full.sh [run folder] [osgt-strategy root]
# The run folder is repo-relative, under the git-excluded tournaments/; the
# default is the 2026-12-14 run. The default osgt-strategy root is a clone of
# Rebeca's repository next to this one; the 2026-12-14 run read d75cb1f
# (branch exploration-2026-12).
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
cd "$(git -C "$here" rev-parse --show-toplevel)" || exit 1
dir=${1:-tournaments/2026-12-14-variant-full}
strategy_repo=${2:-../osgt-strategy}
sweep=tournaments/2026-12-07-p-sweep
mkdir -p "$dir"
python3 -I "$here/make_full.py" "$dir" "$sweep" "$strategy_repo" || exit 1
docker ps -q | grep -q . || devcontainer up --workspace-folder . >/dev/null 2>&1
devcontainer exec --workspace-folder . cabal build osgt > "$dir/build.log" 2>&1 || { echo "build failed, see build.log"; exit 1; }
bin=$(devcontainer exec --workspace-folder . cabal list-bin osgt 2>/dev/null | tail -1)
echo "binary: $bin"
echo "commit: $(git rev-parse --short HEAD), uncommitted: $(git status --porcelain -- . ':!tournaments' | wc -l)"
mkdir -p "$dir/logs"
: > "$dir/timings.txt"
: > "$dir/jobs.txt"
for f in "$dir"/shards/*/shard-*.json; do
  prefix=$(basename "$(dirname "$f")")
  name=$(basename "$f" .json)
  echo "$f $dir/shards/$prefix/results/$name $dir/logs/$prefix-$name.log" >> "$dir/jobs.txt"
done
for f in "$dir"/baselines/configs/*.json; do
  name=$(basename "$f" .json)
  echo "$f $dir/baselines/results/$name $dir/logs/baselines-$name.log" >> "$dir/jobs.txt"
done
echo "jobs: $(wc -l < "$dir/jobs.txt")"
export bin dir sweep
xargs -P 8 -L 1 bash -c '
  config=$0; out=$1; log=$2
  mkdir -p "$(dirname "$out")"
  start=$(date +%s)
  devcontainer exec --workspace-folder . "$bin" tournament "$config" \
    --seeds-file "$sweep/seeds.txt" --output-dir "$out" > "$log" 2>&1
  status=$?
  echo "$(basename "$out") ($config) exit $status after $(( $(date +%s) - start )) s" >> "$dir/timings.txt"
' < "$dir/jobs.txt"
echo "all done"
cat "$dir/timings.txt"

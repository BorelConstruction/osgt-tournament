# Analysis

Scripts behind the paper's numbers (the CooperateBot figures, the main
tournament's Results and the comparison of development conditions), and behind
the runs they read. The run data (configs, copies of programs, results, seeds
files) stays in the git-excluded `tournaments/` folder; each section names the
run folder its scripts read and write. Paths are repo-relative. The programs the
models wrote come from Rebeca's repository, osgt-strategy, which the scripts
expect cloned next to this one (`../osgt-strategy`).

Since 2026-12-14 the paper's main tournament is the no-punisher field (`np`,
see variant-full and no-punisher-main). Sections written before that date call
the field of Rebeca's `tournaments/003` the main tournament; the paper now
calls it the original tournament.

The Python scripts use only the standard library and run with WSL's python3
as `python3 -I <script> ...`, except the `plot.py` scripts, which need
matplotlib (they were run with Windows python). Tournaments run through the
dev container, as the shell scripts show. Every run below used commit 2805877,
except the no-punisher ablation, which ran at f4e24ab, and the no-punisher-main
runs, which ran at fbdd2db and later commits: the same Haskell code, plus this
folder.

## Shared inputs

These come from earlier runs whose scripts are not in this folder.

- `tournaments/2026-12-07-p-sweep/`: a fresh-seed replicate of the main
  tournament (Rebeca's `tournaments/003`, renamed `003-main` on her branch
  `exploration-2026-12`).
  - `strategies/` holds copies of its 100 programs.
  - `tournament-p1_6.json` gives its entrant order and settings: p = 1/6,
    10 repetitions, 1M simulate calls, 5 s, 256 MB, no self-play.
  - `results-p1_6/` is that run, the control of the ablation below.
  - `results-p1_6_baselines/` has the same programs with the 7 development
    baselines (3 repetitions).
  - `seeds.txt` is the seeds file of every run below. Seeds are keyed by the
    two entrant IDs and the repetition, so a match between two IDs replays
    exactly in any run with this file that lists them in the same order.
- `tournaments/2026-12-07-self-play/features.json`: features of the main
  tournament's programs. The 31 exploiters are those with
  `my_defections.cooperate > 0`; each defects against CooperateBot in at least
  5 of 10 matches.

## cooperatebot-movie: the main tournament with k CooperateBots (2026-12-12)

Figures `cooperatebots-punishbot.pdf` and `cooperatebots-models-punishbot.pdf`.
They were the paper's fig:cooperatebots and fig:cooperatebots-models until
2026-12-14, when the no-punisher field became its main tournament (see
no-punisher-movie below); the paper's folder keeps them under these names.
Run folder `tournaments/2026-12-12-cooperatebot-movie/`.

With k CooperateBots added, program x scores (T_x + k S_x)/(990 + 10 k) per
match. T_x is its total over its 990 matches in the main tournament and S_x
its total over 10 matches against CooperateBot. This is exact, because a
CooperateBot changes no other match. FairBot and ExploitBot are reference
entrants, scored over 1,000 matches against the 100 programs.

1. `bash analysis/cooperatebot-movie/run_movie.sh` writes one config per model
   (`make_configs.py`: 20 programs and the 7 development baselines) and plays
   them, about 2 minutes.
2. From `tournaments/`, `movie.py` writes `out/movie.csv` and `out/programs.csv`
   and checks that the runs replay the p-sweep's:

       python3 -I ../analysis/cooperatebot-movie/movie.py \
         ../../osgt-strategy/tournaments/003/results/matches.jsonl \
         2026-12-12-cooperatebot-movie/results \
         2026-12-07-p-sweep/results-p1_6/matches.jsonl \
         2026-12-07-p-sweep/results-p1_6_baselines/matches.jsonl \
         2026-12-07-self-play/features.json \
         2026-12-12-exploit-ablation/ablation_table.csv \
         2026-12-12-cooperatebot-movie/out

   Panel (b) needs the ablation's `ablation_table.csv` (next section).
3. `python plot.py <out folder> <figure folder>` draws both figures.
4. `t4_movie.py` rescores everything at T = 4 and prints the crossings (no
   figure). Its docstring has the command; the output of 2026-12-14 is
   `2026-12-12-cooperatebot-movie/t4_movie.txt`.

## exploit-ablation: the main tournament's exploiters without their logic (2026-12-12)

Panel (b) of the original tournament's figure (`cooperatebots-punishbot.pdf`).
Run folder `tournaments/2026-12-12-exploit-ablation/`.

`ablated/` holds a hand-written copy of each of the 31 exploiters without its
exploitation logic; each starts with a comment on what it removed. The rule:
remove the branch that defects because the opponent was judged exploitable,
and every simulation only that branch used; keep mirroring, retries,
cut-off defaults, screens and punish rules; remove the branch from a
self-model or counter copy too. A copy is entered under its original's ID,
so it gets the seeds of the same match in the control run.

1. `bash analysis/exploit-ablation/run_ablation.sh` copies the originals and
   the copies into the run folder, writes the configs (`make_configs.py`:
   `all` = the 31 copies and the 69 other originals; `oat-<id>` = one copy and
   the other 30 exploiters) and plays them, about 30 minutes.
2. `devcontainer exec --workspace-folder . bash analysis/exploit-ablation/check_copies.sh`
   validates the copies and plays copies and originals against the
   development baselines; `python3 -I analysis/exploit-ablation/check_report.py tournaments/2026-12-12-exploit-ablation`
   compares them.
3. `ablation_report.py` writes `report.txt` and `ablation_table.csv` (each
   program's gain from losing the logic, with its standard error):

       python3 -I analysis/exploit-ablation/ablation_report.py \
         tournaments/2026-12-12-exploit-ablation \
         ../osgt-strategy/tournaments/003/results/matches.jsonl \
         tournaments/2026-12-07-p-sweep/results-p1_6/matches.jsonl \
         tournaments/2026-12-07-self-play/features.json

   `table_md.py` prints the table as Markdown; `runtime_by_kind.py` sums
   match times by kind of pair.

The logic of exploiter x pays for itself once k > 99 g_x / r_x, where g_x is
its gain per match from losing the logic and r_x the share of its
CooperateBot matches in which it defects.

## variant-full: the three development variants as full fields (2026-12-14)

Run folder `tournaments/2026-12-14-variant-full/`. Rebeca's three variants
have 20 programs from each of the five models (osgt-strategy d75cb1f, branch
`exploration-2026-12`):

| prefix | variant | development |
|---|---|---|
| `np` | no-punisher | PunishBot hidden, payoffs as in the tournament (T = 3) |
| `ep` | more-exploit-payoff | PunishBot shown, models told T = 4 |
| `npep` | no-punisher-exploit4 | PunishBot hidden, models told T = 4 |

Each variant plays as its own 100-program field, with the main tournament's
settings, entrant order (the k-th program of each model takes the k-th
original's slot) and seeds file.

1. `bash analysis/variant-full/run_full.sh` copies the programs and writes the
   configs (`make_full.py`): each field as six overlapping shards, and each
   model's 20 programs with the 7 development baselines. It plays them, 8 at
   a time.
2. `python3 -I analysis/variant-full/merge_full.py tournaments/2026-12-14-variant-full`
   merges the shards into `results/<prefix>/matches.jsonl` and checks
   duplicates, orientation and statuses.
3. `full_2x2.py` compares the four sets of programs (the three variants, and
   the original tournament's programs in the p-sweep's fresh 1/6 control):
   CooperateBot exploiters per model, outcome shares, each field's mean
   payoff at T = 3 and T = 4 with bootstrap intervals over programs, the
   effects between cells, and the leaders (the paper's app:development). The
   output of 2026-12-14 is `full_2x2.txt` in the run folder:

       python3 -I analysis/variant-full/full_2x2.py tournaments/2026-12-14-variant-full \
         tournaments/2026-12-07-p-sweep/results-p1_6/matches.jsonl \
         tournaments/2026-12-12-cooperatebot-movie/results tournaments/2026-12-13-variant-swap

4. `python3 -I analysis/variant-full/common_field.py ../osgt-strategy` scores
   each variant's programs only against the 100 original programs, from
   Rebeca's mixed tournaments 006-008 (osgt-strategy d75cb1f), so that all
   groups face the same opponents (output `common_field.txt` in the run
   folder).
5. `python3 -I analysis/variant-full/punish_mentions.py` counts the models'
   strategy descriptions that mention punishment in the four development
   conditions; it reads `~/code/osgt-strategy/runs`.

## retrying-fairbot: a FairBot that retries cut-off simulations (2026-12-14)

Run folder `tournaments/2026-12-14-retrying-fairbot/`. `ref-retrying-fair-3.hs`
is FairBot, except that a simulation that is cut off is tried again, up to
three attempts in all (the median number among the main tournament's
programs); it cooperates only if all three are cut off. FairBot cooperates
whenever its one simulation is cut off, so 1 time in 6 it looks like a sucker
to an exploiter's test; RetryingFairBot rarely does. It never defects against
CooperateBot.

1. `bash analysis/retrying-fairbot/run_refs.sh` plays it against every
   program of the four fields (the main tournament's control and the three
   variants), one config per field and model (`make_refs.py`), with the
   p-sweep's seeds file.
2. `refs_rank.py` ranks it, FairBot, ExploitBot and PunishBot as a 101st
   entrant in each field at k = 0, with each program's score counting its
   matches against the extra entrant:

       python3 -I analysis/retrying-fairbot/refs_rank.py tournaments/2026-12-14-variant-full \
         tournaments/2026-12-07-p-sweep/results-p1_6/matches.jsonl \
         tournaments/2026-12-12-cooperatebot-movie/results tournaments/2026-12-14-retrying-fairbot

## no-punisher-movie: CooperateBots in the no-punisher world (2026-12-14)

The CooperateBot figures for the fields whose programs never saw PunishBot:
`np`, scored at T = 3, and `npep`, scored at T = 4. Since 2026-12-14 the np
field is the paper's main tournament, and these are its fig:cooperatebots
(`cooperatebots-np.pdf`) and fig:cooperatebots-models
(`cooperatebots-models-np.pdf`). Every program in both fields is an exploiter, so panel (a)
has no non-exploiter line. RetryingFairBot is the non-exploiting reference
there, and the dots mark where the exploiters overtake it; FairBot and
ExploitBot are drawn as in the original tournament's figure.

1. `movie.py` scores one variant field as k CooperateBots are added, as the
   main tournament's `movie.py` does, at T = 3 or T = 4 (an exact rescoring:
   programs cannot read the payoffs). As there, a program's score counts only
   its field matches, and a reference entrant's its 1,000 matches against the
   100 programs. The optional last argument adds RetryingFairBot. From the
   repository root:

       python3 -I analysis/no-punisher-movie/movie.py tournaments/2026-12-14-variant-full np 3 \
         tournaments/2026-12-14-no-punisher-movie/out tournaments/2026-12-14-retrying-fairbot
       python3 -I analysis/no-punisher-movie/movie.py tournaments/2026-12-14-variant-full npep 4 \
         tournaments/2026-12-14-no-punisher-movie/out tournaments/2026-12-14-retrying-fairbot

2. The ablation: `ablated/<prefix>/` holds the copies of all 200 programs,
   made by the rule of the main tournament's ablation and extended to the
   variants' tests (`judgment-calls.md` lists the calls). Each copy starts with a
   comment on what it removed. `check_copy.sh` checks one copy while it is
   written. (`sample.txt` lists a random 40 that were written first.)
   `run_ablation.sh [run folder] [prefix ...]` copies them into
   `tournaments/2026-12-14-no-punisher-ablation/`, writes the configs
   (`make_ablation.py`: runs that cover every copy against every other
   original exactly once, and each model's copies with the development
   baselines), validates the copies and plays the runs, 8 at a time. Each
   prefix took about 30 minutes on 8 cores. (The 2026-12-14 runs used the
   version in f4e24ab, whose validation step skipped every copy because of a
   `shift 2`; the copies had been validated by `check_copy.sh`, and every
   tournament compiled them cleanly, which `ablation_report.py` checks.)
3. `ablation_report.py` gives each exploiter's gain g_x from losing its logic
   and its break-even k_x = 990 g_x / (S_x - S'_x), where S'_x is the copy's
   total against CooperateBot (at T = 3, 99 g_x / r_x as above):

       python3 -I analysis/no-punisher-movie/ablation_report.py tournaments/2026-12-14-no-punisher-ablation tournaments/2026-12-14-variant-full np 3 tournaments/2026-12-14-no-punisher-movie/out
       python3 -I analysis/no-punisher-movie/ablation_report.py tournaments/2026-12-14-no-punisher-ablation tournaments/2026-12-14-variant-full npep 4 tournaments/2026-12-14-no-punisher-movie/out

   It also checks that the original-vs-original matches of every run replay
   the field exactly (46,340 of 46,340 for each prefix). The reports of
   2026-12-14 are saved next to the CSVs as `ablation-<prefix>-T<t>.txt`.
4. `python plot.py <out folder> <figure folder>` draws `cooperatebots-np.pdf`:
   (a) the np field at T = 3, (b) how many exploiters' logic pays for itself,
   at T = 3 (np) and T = 4 (npep). Lines of entrants that did not play in the
   field have their own legend, "not in the tournament". It also draws
   `cooperatebots-models-np.pdf`, each model's mean payoff per match in the np
   field at T = 3. The paper's Overleaf project is shared and keeps old
   uploads, so a figure that changes gets a file name the project has never
   used: these names replaced `cooperatebots.pdf` and
   `cooperatebots-models.pdf`, which now hold old versions there.

## no-punisher-main: the main tournament's numbers (2026-12-14)

Since 2026-12-14 the paper's main tournament is the no-punisher field (`np`
in variant-full): 100 programs, 20 per model, written with PunishBot removed
from the development baselines and the prompt otherwise unchanged, played with
the settings and seeds file of the p-sweep's fresh 1/6 control. This folder
holds the scripts behind the main tournament's numbers in the paper's Results
outside the CooperateBot section (that one is no-punisher-movie), and the
runs they need. Run folder `tournaments/2026-12-14-no-punisher-main/`.

1. `bash analysis/no-punisher-main/run_runs.sh` writes the configs
   (`make_runs.py`) and plays, in order:
   - the no-answer probe: the field at stop probability 1/1, so every
     simulate call returns Nothing; a run's simulate calls are then the calls
     the program makes before it decides without any answer;
   - each program's self-play: the program alone with self-play on, 20
     repetitions;
   - a stop-probability sweep of the field with FairBot (`plain-mirror.hs`)
     and RetryingFairBot (`../retrying-fairbot/ref-retrying-fair-3.hs`) added
     as entrants: p 1/3, 1/12 and 1/24 with 3 repetitions, 8 shards at a
     time; then 1/100 and 1/1000 with 1, 6 shards at a time, as the original
     tournament's small-p runs did (their failures are mostly timeouts, which depend
     on the machine's load).
   Each p is played as six overlapping shards (variant-full's design). All
   runs use the p-sweep's seeds file. The 2026-12-14 runs started at fbdd2db;
   later shards ran at the commits after it, which change only this folder,
   so the Haskell code is that of 2805877 throughout (`merge_sweep.py` lists
   each p's commits). The probe took 3 minutes, the self-play under a minute,
   and the shards 2 to 12 minutes each at 1/3 to 1/24, 9 to 18 at 1/100 and
   28 to 38 at 1/1000.
2. `python3 -I analysis/no-punisher-main/merge_sweep.py <run folder>` merges
   each p's shards into `sweep/<p>/matches.jsonl`, once all six are done. It
   reports duplicates that differ: only runs near the time limit should.

The reports (`<full>` is `tournaments/2026-12-14-variant-full`, `<run>` the
run folder; all `python3 -I analysis/no-punisher-main/<script>`):

| script | arguments | paper numbers |
|---|---|---|
| `headline.py` | `<full> [resamples]` | the winner, ties and the top 12; first place when the repetitions are resampled; outcome counts; how defections fared; exploiters (Definition 1) |
| `models.py` | `<full>` | model means, permutation tests between models, the split of each mean into gains and losses, head to head |
| `same_model.py` | `<matches.jsonl> [<classes.json>\|- [shuffles]]` | the same-model excess over a logistic fit with one term per program, with a label-shuffle p; with classes, net of class-pair terms. On the original tournament's matches with its E/P/N classes it reproduces the earlier +2.77 and +1.15 points |
| `features.py` | `<run> <full>` | `features.json`: each program's field counts, behaviour against the development baselines, probe results and self-play |
| `probe_report.py` | `<run>` | what programs do when no simulation answers |
| `selfplay_report.py` | `<run> <full>` | self-play |
| `sweep_report.py` | `<run> <full> tournaments/2026-12-14-retrying-fairbot` | the sweep: leaders, programs above mutual cooperation, failed runs, FairBot and RetryingFairBot as entrants, rank correlations and their noise ceiling |
| `rescore.py` | `<full>` | the field under the payoffs (0,1,2,4) and Axelrod's (0,1,3,5); simulate calls per run |

The quick class check in the paper's same-model note used, as each program's
class, its action in the probe (cooperate or defect when nothing answers):
`python3 -I analysis/no-punisher-main/probe_classes.py <run>/features.json > classes.json`,
then `same_model.py <full>/results/np/matches.jsonl classes.json`.

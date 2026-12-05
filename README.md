# OSGT Tournament Core

This repository contains the Haskell tournament runner for the SPAR study of
cooperation in open-source games. Submitted strategies play a one-shot
Prisoner's Dilemma. A strategy may simulate an opponent through the public API,
but it may not inspect the opponent's source code.

The runner currently supports strategy execution, bounded random integers,
simulation that stops at random call by call, scoring, repeatable matches, submission
validation, evaluation against a fixed development-baseline suite, development
matches between two submitted strategies, and a round-robin tournament among
submitted strategies.

## Build and run

The package requires GHC 8.8 or later (`base >= 4.13`) and Cabal.
`cabal.project` fixes the Hackage index state, so every machine resolves the
same library versions; `cabal v2-update` must have fetched a package list at
least that recent.

```text
cabal v2-update
cabal v2-build all
cabal v2-test all
cabal v2-run osgt-example
```

The example uses fixed public test seeds. Do not use those seeds for a real
tournament.

## Develop in the Linux container

`.devcontainer/` defines a Linux development container: Debian 12 with GHC
9.10.3 and cabal-install 3.16.1.0. It requires Docker and the devcontainer CLI
(the `@devcontainers/cli` npm package). On Windows, install both inside WSL and
clone this repository into the WSL file system rather than under `/mnt/c`, so
builds avoid slow cross-system file access and Windows line endings.

From the repository root:

```text
devcontainer up --workspace-folder .
devcontainer exec --workspace-folder . cabal build all
devcontainer exec --workspace-folder . cabal test all
devcontainer exec --workspace-folder . bash
```

The first `devcontainer up` builds the image and runs `cabal update`. After
changing `.devcontainer/`, add `--remove-existing-container` to rebuild. The
container runs as the user `dev`, so build outputs in the repository belong to
the host user. Cabal's package index and compiled dependencies live in the
Docker volume `osgt-tournament-cabal` and survive rebuilds.

Submission validation and the development-baseline command run in the
container, and `cabal test all` runs all three test suites, including the
integration suites for those two commands.

## Validate a submission

The initial validator accepts one UTF-8 `.hs` file. The file may have any base
name, but it must declare `module Submission` and export a value named
`submission` that GHC can use at type `GameAPI.Bot`. An explicit type signature
is optional.

Run it from this repository so it can use the public API package built by the
same Cabal project:

```text
cabal run osgt -- validate path/to/strategy.hs
cabal run osgt -- validate path/to/strategy.hs --json
cabal run osgt -- validate path/to/strategy.hs --json --timeout-seconds 30
```

The default compiler timeout is 30 seconds. An explicit timeout must be a
positive whole number. JSON mode writes
exactly one object to standard output:

```json
{"status":"accepted","diagnostics":[]}
```

`status` is one of `accepted`, `rejected`, `error`, or `timeout`;
`diagnostics` is an ordered array of strings. Acceptance exits with code 0,
source rejection with code 1, and checker errors or timeouts with code 2.
Warnings are returned as diagnostics but do not cause rejection.

The checker compiles a generated wrapper with
GHC's `-fno-code` mode and never evaluates `submission`. Neighboring modules
and submitted Cabal configuration are not loaded. Only `base` and the public
`GameAPI` package are exposed; private runner modules and hidden constructors
remain unavailable.

The checker fixes submissions to Haskell 2010 syntax and enforces Safe Haskell
and package trust. Before GHC starts, it rejects any submitted UTF-8 source
containing the literal character sequence `{-#`, including in code, comments,
string or character literals, and malformed text. Thus no source pragma of any
kind, including `LANGUAGE`, is permitted; submissions cannot request language
extensions.

The validator runs on **Linux**; use the container above on other systems. The
last Windows version is the git tag `windows-validator`. The validator gives
the compiler a wall-clock timeout and starts it in its own process group. When
the compiler exits or times out, the validator kills the whole group, so
termination includes compiler child processes. A process that deliberately
leaves the group, for example by starting a new session, escapes this cleanup.
The validator does not impose a memory or CPU limit and does not provide an
operating-system sandbox. In particular, acceptance establishes parsing,
imports, type checking, and the listed compilation restrictions only. It does
not establish linking, termination, runtime safety, or correct bot behavior.
Run validation inside an external sandbox when submitted source is hostile.

## Run the development baselines

Compile and evaluate a submission against every registered development
baseline with:

```text
cabal run osgt -- baselines path/to/strategy.hs
```

The command always writes exactly one JSON object to standard output. There is
no output-mode flag and no model-selectable baseline, repetition, seed, depth,
simulate-call limit, or timeout setting. Researchers can add `--include-matches` to include the
individual completed-match records as well as the default aggregates once the
command reaches match execution:

```text
cabal run osgt -- baselines path/to/strategy.hs --include-matches
```

The development suite always runs all seven public baselines:

- `cooperate` always returns `C`.
- `defect` always returns `D`.
- `fair` simulates its opponent against `fair`, copies a returned action, and
  returns `C` when simulation returns `Nothing`.
- `coin_toss` uses `uniform 2`, returning `C` for zero and `D` for one.
- `epsilon_naive_fair` uses `uniform 10` and returns `C` for zero. Otherwise it
  simulates its opponent against
  `epsilon_naive_fair`.
- `exploit` simulates its opponent against `defect` and returns `D` if the
  opponent would cooperate there. Otherwise it behaves like `fair`, but
  simulates its opponent against `exploit`.
- `punish` simulates its opponent against `cooperate` and returns `D` if the
  opponent would defect there. Otherwise it behaves like `fair`, but simulates
  its opponent against `punish`.

These correspond to the baseline table in the project specification, except
that BudgetBurner has been dropped for now. The design specification records
how each table row was interpreted and why BudgetBurner was dropped.

Each baseline gets ten matches, with the submission always as player A.
Match IDs are permanently assigned in registry order: `cooperate` uses 1--10,
`defect` 11--20, `fair` 21--30, `coin_toss` 31--40, `epsilon_naive_fair`
41--50, `exploit` 51--60, and `punish` 61--70. New baselines are appended
rather than changing these assignments. While the design is still changing,
reports name the suite just `development`, with no version number; the git
commit identifies the exact suite.

The suite uses simulation stop probability `1/5` and these public,
development-only seeds:

```text
depth = 000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f
bot   = 202122232425262728292a2b2c2d2e2f303132333435363738393a3b3c3d3e3f
```

Consequently, an unchanged submission receives the same development samples on
every call. These seeds and match IDs must not be reused for held-out evaluation
or the final tournament. The suite also fixes a limit on simulate calls per
final bot run; reports do not state its value.

A successful response has `status: "ok"`, the baseline-set name, the
repetition count, one aggregate per baseline, and diagnostics. It does not
state the stop probability, the match time limit, or the simulate-call limit,
because models must not learn them. Joint-action keys always put the submission
first:

```json
{
  "status": "ok",
  "baseline_set": "development",
  "settings": {
    "repetitions_per_baseline": 10
  },
  "results": [
    {
      "baseline": "cooperate",
      "matches": 10,
      "submission_actions": {"cooperate": 0, "defect": 10},
      "joint_actions": {"CC": 0, "CD": 0, "DC": 10, "DD": 0},
      "submission_payoff": {"total": 30, "mean": 3},
      "baseline_payoff": {"total": 0, "mean": 0}
    }
  ],
  "diagnostics": []
}
```

The example shows the shape of one result item; a successful real response has
all seven. With `--include-matches`, the top-level `matches` array records the
`baseline`, `repetition`, `match_id`, `submission_action`,
`baseline_action`, `submission_payoff`, `baseline_payoff`,
`submission_simulate_calls`, and `baseline_simulate_calls` for every completed
match. Failures before match execution omit this field even when the option
was supplied.

The fixed compilation timeout is 30 seconds, the fixed timeout for each match
child process is 3 seconds, and each match process has a fixed heap cap of
256 MB. Status is one of `ok`, `compile_error`, `link_error`, `runtime_error`,
`simulation_limit`, `memory_limit`, `timeout`, or `error`.
`simulation_limit` means a final bot run started more simulate calls than the
limit allows, and `memory_limit` means a run's heap went over the cap (or its
stack overflowed). Their diagnostics say whether it was the submission's run or
the baseline's run while playing the submission.

A failure before any match runs (preflight, compilation, or building the
runner) ends the command, and `failure` gives its `phase`. A failed match does
not stop the suite: every match runs, so that one call reports every failure.
The runner never invents an action or payoff for a failed match; `results` and
requested `matches` cover the completed matches, and a baseline whose matches
all failed is left out of `results`. `failures` lists the failed matches.
Matches that failed in the same way, with the same `phase`, `status`, and
`diagnostics`, share one entry:

```json
"failures": [
  {
    "phase": "match",
    "status": "simulation_limit",
    "diagnostics": [
      "the submission's run started more simulate calls than the limit allows"
    ],
    "matches": [
      {"baseline": "fair", "repetition": 3, "match_id": 23},
      {"baseline": "exploit", "repetition": 1, "match_id": 51}
    ]
  }
]
```

The phase is `match`, or `runner_protocol` when the runner's output could not
be read. Entries appear in the order of their first match. The top-level
`status` is that of the first failed match, and the top-level `diagnostics`
holds only the compiler's messages. Any failed match fails the suite, because
passing it is the condition for entering the tournament. Success exits with
code 0, a submission compilation error with code 1, and all other failures with
code 2. A timed-out match takes the full 3 seconds, so a submission that hangs
in every match keeps the command running for about three and a half minutes.

`baselines` performs the same file, size, UTF-8, and pragma preflight as
`validate`, then compiles the submission once to machine code under the same
language, package, and Safe Haskell restrictions. That compilation already
performs the type check, so the command does not first run a separate
`-fno-code` validation. Before compiling the runner with access to the
private runner package, it removes the copied submission source and generated
type-check wrapper; GHC can then only link the submission's existing interface
and object files. Each match runs the resulting executable in a new child
process.

This command is for development feedback, not safe execution of hostile code.
Its process groups, wall-clock limits, and heap caps provide cleanup and bound
the memory of each bot run, but not filesystem, network, or CPU isolation, and
the compiler itself has no memory cap. Put the whole command in an external
sandbox when compiling or running an untrusted submission.

## Play two strategies head to head

Play ten matches between two submissions with:

```text
cabal run osgt -- match path/to/submission.hs path/to/opponent.hs
cabal run osgt -- match path/to/submission.hs path/to/opponent.hs --include-matches
```

The command is for developing the first strategy, the *submission*, against
one chosen *opponent*, for example a strong strategy from an earlier
tournament. Like `baselines`, it always writes exactly one JSON object to
standard output and has no option for the number of matches, the seeds, the
stop probability, or any limit. The submission always plays A and the
opponent B; bots cannot tell their position.

Both strategies are compiled under the same restrictions as `validate`,
linked into one runner, and played as in the tournament: each match's two
final bot runs happen in separate child processes. The settings are those of
the development suite: the stop probability, simulate-call limit, and heap
cap that `baselines` uses, and a wall-clock limit of 3 seconds for each final
bot run (in `baselines`, the 3 seconds cover a whole match). The report states
none of these values.

The matches use the development seeds with match IDs 1001 to 1010. The
baseline suite numbers its matches from 1, so the two commands never replay
each other's random values. An unchanged pair of files gets the same results
on every call, except for runs that finish close to the time limit. Ten fixed
draws are a small sample, and a strategy can be fitted to them, deliberately
or by keeping the best of many variants. Use the results for development only,
and measure a final strategy with `tournament`, using fresh secret seeds and
many repetitions.

A run that fails is scored as if the bot had played `D`, as in the
tournament, and the report keeps the failure visible. A successful response
looks like this:

```json
{
  "status": "ok",
  "settings": {"matches": 10},
  "result": {
    "matches": 10,
    "joint_actions": {"CC": 7, "CD": 0, "DC": 3, "DD": 0},
    "submission": {
      "payoff": {"total": 23, "mean": 2.3},
      "runs_by_outcome": {"cooperate": 7, "defect": 3, "error": 0, "simulation_limit": 0, "memory_limit": 0, "timeout": 0, "crashed": 0}
    },
    "opponent": {
      "payoff": {"total": 14, "mean": 1.4},
      "runs_by_outcome": {"cooperate": 10, "defect": 0, "error": 0, "simulation_limit": 0, "memory_limit": 0, "timeout": 0, "crashed": 0}
    }
  },
  "diagnostics": []
}
```

Joint-action keys put the submission first. They and the payoffs use the
scored actions, so a failed run counts as `D`. `runs_by_outcome` counts each
strategy's runs by the action returned or, for a failed run, by its status,
using the tournament's status names. `diagnostics` holds the submission's
compiler warnings.

When a run fails, `failures` lists the failed runs. Runs of the same strategy
(`run`) that failed with the same `status` and `diagnostics` share one entry:

```json
"failures": [
  {
    "run": "opponent",
    "status": "simulation_limit",
    "diagnostics": ["the opponent's run started more simulate calls than the limit allows"],
    "matches": [{"repetition": 4, "match_id": 1004}]
  }
]
```

For a submission's run that raised an exception or ended abnormally, the
diagnostic includes the exception text or the start of the error output.
Exception text usually names the package unit whose code raised it:
`osgt-submission-s0` is the submission and `osgt-submission-s1` the opponent.
An opponent's run never shows such text, because it could quote the
opponent's code, and the model developing the submission may be meant to
know the opponent only by its play. An exception raised by the opponent's
code inside one of the submission's simulations fails the submission's run,
however, and its text then appears there.

With `--include-matches`, the top-level `matches` array has one record per
match: `repetition`, `match_id`, and for `x` in `submission` and `opponent`,
`x_status`, `x_action` (null when the run failed), `x_scored_action`,
`x_payoff`, and `x_simulate_calls`. The call count is null unless the run
completed, because a run over the limit would report the limit plus one.
Runtimes are not reported.

If either strategy fails to compile, no match is played. The status is then
`compile_error`, the exit code is 1, `failure` gives the phase `compile` and
the strategies that failed, and `diagnostics` adds the opponent's compiler
messages when the opponent failed. Once all ten matches have been played, the
status is `ok` and the exit code 0, even when runs failed, because a failed
run is a result. Any other failure, such as an unreadable file or a broken
runner, has status `error` and exit code 2. A pair that hangs in every run
plays for about a minute, plus compilation; a normal call takes a few
seconds.

The command has the same security limits as `tournament`; run it in an
external sandbox when either strategy is untrusted.

## Run a tournament

Play a round-robin among frozen submissions with:

```text
cabal run osgt -- tournament path/to/tournament.json --seeds-file path/to/seeds.txt --output-dir path/to/results
```

The configuration file lists the strategies and every setting that affects
matches or scores. Every field is required:

```json
{
  "repetitions_per_pair": 10,
  "simulation_depth_stop_probability": "1/6",
  "simulate_call_limit": 1000000,
  "include_self_play": false,
  "include_baselines": false,
  "shared_seeds": false,
  "run_timeout_seconds": 5,
  "run_memory_limit_megabytes": 256,
  "strategies": [
    {"id": "model-a-run-01", "path": "frozen/model-a-run-01.hs"},
    {"id": "model-b-run-01", "path": "frozen/model-b-run-01.hs"}
  ]
}
```

Relative strategy paths are resolved against the configuration file's
directory. Strategy IDs must be unique and use 1 to 128 letters, digits, `.`,
`_`, or `-`, and they may not begin with `baseline-`, which names the
baselines. The stop probability must be an exact fraction `"n/d"`.
`simulate_call_limit` is the most simulate calls one final bot run may make,
counting calls at every nesting level and calls that stop; it must be at
least 1. `run_memory_limit_megabytes` caps the heap of the process that
performs one final bot run; it must be at least 32. Unknown fields are
rejected, so a misspelled setting cannot be ignored.

Only the listed strategies play, unless `include_baselines` is true. Then the
seven development baselines that `baselines` uses also enter, after the
strategies, as `baseline-cooperate`, `baseline-defect`, `baseline-fair`,
`baseline-coin_toss`, `baseline-epsilon_naive_fair`, `baseline-exploit`, and
`baseline-punish`. They play every strategy and each other, under the same
settings, limits, and failure rule as the strategies.

Each pair of different entrants plays `repetitions_per_pair` matches. With
`include_self_play`, each entrant also plays that many matches against its own
copy. Bots cannot tell which position they occupy, so each pair is listed once,
with the entrant that comes first as player A: the strategies in configuration
order, then the baselines. Match IDs count from 1, first over the pairs of
strategies and then over the pairs that include a baseline. A match ID only
names a match in the logs.

A match's random values come from the seeds file, the two entrants' IDs, and
the repetition, never from its ID or its place in the list (see
[Tournament seeds](#tournament-seeds)). Listing the strategies in another
order, or adding entrants, therefore changes no match's random values: with
the same seeds file, a run with `include_baselines` repeats every match of the
run without it and adds the matches that involve a baseline, and a
configuration with only two of the strategies repeats exactly their matches.

With `shared_seeds` false, every run gets seeds of its own, so matches, and
the two runs of a match, draw independent values. This is the setting for a
tournament whose scores are results. With `shared_seeds` true, every run of
one repetition gets the same seeds, whatever its pair or position. Two
entrants that play in exactly the same way then produce identical runs against
every opponent, and the summary groups them under `identical_play_groups`.
Such a run is a diagnostic: both runs of a match draw the same values, and an
entrant's luck in one repetition is the same against every opponent, so its
scores are not those of a tournament with independent seeds.

The seeds file holds the two secret master seeds in the format printed by the
command under [Seeds and match IDs](#seeds-and-match-ids):

```text
depth=<64 hexadecimal digits>
bot=<64 hexadecimal digits>
```

The output directory must not exist yet. The command creates it and writes:

- `match-list.jsonl`: one line per planned match (`match_id`, `repetition`,
  `strategy_a_id`, `strategy_b_id`), written before anything is compiled;
- `matches.jsonl`: one line per completed match, appended as each match ends;
- `summary.json`: the final report, which is also printed to standard output.

The command first compiles every strategy under the same restrictions as
`validate`. If any strategy fails to compile, no match is played: the report
has status `compile_error` and the command exits with code 1. Otherwise it
links all strategies, followed by the baselines when they enter, into one
runner and plays the matches one at a time.

Each match's two final bot runs happen in separate child processes. Each run
has its own wall-clock limit of `run_timeout_seconds`, which includes process
start-up (about 10 ms). The parent derives each run's stop seed and bot seed
from the master seeds and sends each child only the values for its own run,
on standard input, so no child process holds a master seed.

A run that throws an exception, starts more simulate calls than
`simulate_call_limit` allows, goes over its heap cap, exceeds its time limit,
or ends abnormally is recorded as `error`, `simulation_limit`, `memory_limit`,
`timeout`, or `crashed`, and scored as if the bot had played `D`. The call count includes calls made by the bots a
run simulates, so a bot whose simulations multiply also ends the runs of bots
that simulate it. A runaway run reaches the call limit long before a
reasonable time limit: in the container, 100,000 calls take about 0.1 seconds. With these payoffs no bot gains by failing, because a failure
scores exactly like `D`. No bot gains by making its opponent's run fail either,
because an opponent's `D` never pays more than its `C`. `simulate` does not
catch exceptions, so an exception raised by a simulated bot fails the run that
simulated it. The exception text usually names the package unit whose code
raised it: `osgt-submission-s3` is the fourth strategy in the configuration.

Each line of `matches.jsonl` contains `match_id`, `repetition`,
`strategy_a_id`, and `strategy_b_id`, and for each position `x` in `a` and
`b`:

- `status_x`: `ok`, `error`, `simulation_limit`, `memory_limit`, `timeout`,
  or `crashed`;
- `action_x`: the returned action, or null when the run failed;
- `scored_action_x`: the action used for payoffs;
- `payoff_x`;
- `simulate_calls_x`: the run's simulate calls at every nesting level,
  including calls that stopped; the limit plus one for `simulation_limit`;
  null when the run errored, ran out of memory, timed out, or crashed;
- `runtime_ms_x`: the child process's wall-clock time;
- `failure_detail_x`: the exception text or exit information, or null.

`summary.json` contains:

- the status (`ok`, `compile_error`, or `error`);
- the compiler, the randomness format version, and the settings;
- `code_version`: the git commit of the repository whose build of `osgt` ran
  the tournament (`git_commit`) and whether its tracked files had changes
  (`uncommitted_changes`), or null when git could not say. Until the
  randomness rules are settled they change without a new format version, so
  the commit is what identifies them;
- the planned and completed match counts;
- for each strategy, its configured path, source SHA-256, and compile result;
- `baselines`: the IDs of the baselines that entered, an empty list without
  `include_baselines`;
- one result per entrant, strategies first and then baselines: matches played,
  final bot runs, `total_payoff`, `mean_payoff`, and runs by outcome;
- with `shared_seeds` only, `identical_play_groups`: lists of entrant IDs that
  played in exactly the same way, or null when the tournament did not finish.
  Two entrants belong together when swapping their IDs would change no run's
  status, returned action, or simulate calls in `matches.jsonl`: against every
  other entrant, in both directions, against each other, and against their own
  copies with self-play. Failure text is not compared, because an exception's
  text names the strategy's package unit. Only groups of two or more appear. A
  difference proves that two entrants play differently; identical runs show
  only that no difference appeared against these opponents and these random
  values. More repetitions and `include_baselines` make the test stronger. Runs
  that end near their time limit may still differ.

A strategy's total adds up its payoff from every match, including matches
against baselines when they entered; `matches.jsonl` lets an analysis leave
those out. In a match against its own copy an entrant receives the mean of the
two positions' payoffs, so its copy counts as one opponent, like every other
entrant.

If the tournament itself fails, for example because the runner returns a
malformed response, play stops. The report then has status `error` and the
match ID, and the command exits with code 2. Matches completed before the
failure stay in `matches.jsonl`. Running the same configuration with the same
seeds repeats every match, except timings and runs that finish close to their
time limit. A tournament run with code from before the tournament seeds rule
(below) can only be repeated with that code.

The tournament has the same security limits as `baselines`: each run's heap is
capped, but there is no CPU, filesystem, or network isolation, so run it in an
external sandbox. It runs one process at a time, and an interrupted tournament
cannot be resumed.

## Write a strategy

A submission imports `GameAPI` and exports a `Bot`. The public API provides
`bot`, `simulate`, and `uniform`:

```haskell
submission :: Bot
submission =
  bot
    (\opponent -> do
      observed <- simulate opponent submission
      choice <- uniform 2
      case observed of
        Nothing -> pure (if choice == 0 then C else D)
        Just action -> pure action
    )
```

`uniform n` requires `n > 0` and returns an integer from `0` through `n - 1`.
For example, `uniform 2` can replace a separate coin operation.

`simulate target counterfactual` asks how `target` acts against
`counterfactual`. Every call can stop: with a fixed probability, independently
of every other call, it returns `Nothing` without running `target`. A chain of
nested simulations therefore ends at a random depth. Because each call decides
separately, a bot that simulates several times per call branches, and if the
simulated bots do the same, the number of simulations can grow without bound.
Each final bot run may start only a limited number of simulate calls, counting
calls at every nesting level and calls that stop; a run that goes over the
limit fails. Simulations started during one final bot run use the same
sequence of random values as their caller, so a simulation can change a later
`uniform` result.

Only the two final actions affect the payoff. Actions returned by `simulate`
give information to a strategy but receive no score.

Submitted code cannot inspect a `Bot`, start a strategy computation itself, or
turn an arbitrary `IO` action into `StrategyM`.

## Files for the models that write strategies

Models should see only the `prompt/` folder. The rest of this repository,
including this README, states values they must not learn. List the files, in
prompt order, with:

```text
cabal run osgt -- prompt
```

The command takes no options and prints one absolute path per line. The
generation loop appends the files to its prompt, for example with
`for f in $(osgt prompt); do cat "$f" >> prompt; done`.

- `prompt/api.md` gives the submission file rules, how simulation and the call
  budget work, what makes a run fail and how a failure scores, that repeated
  baseline runs give the same results, the API, and short examples. It does
  not state the stop probability or any limit.
- `prompt/Baselines.hs` is `core/Baselines.hs` without its comments.

The validation tests compile every example in `api.md` as a submission, check
its signatures against `GameAPI`, require `prompt/Baselines.hs` to match
`core/Baselines.hs` without comments, and fail if either file states the
development suite's stop probability or limits. After changing
`core/Baselines.hs`, regenerate the copy:

```text
grep -v '^[[:space:]]*--' core/Baselines.hs | cat -s > prompt/Baselines.hs
```

## Run one match

The runner runs a match with:

```haskell
runMatch
  :: TournamentSeeds
  -> MatchConfig
  -> Bot
  -> Bot
  -> IO MatchResult
```

The first bot plays as A and the second plays as B. A minimal setup looks like
this:

```haskell
seeds :: Either String TournamentSeeds
seeds =
  TournamentSeeds
    <$> parseDepthMasterSeedHex depthMasterText
    <*> parseBotMasterSeedHex botMasterText

config :: MatchConfig
config =
  MatchConfig
    { matchId = MatchId 1
    , matchSimulationDepthStopProbability = 1 % 3
    }

-- After handling the possible seed-parsing error:
-- result <- runMatch tournamentSeeds config botA botB
```

`MatchResult` contains the final actions and payoffs. A tournament match,
whose seeds come from its key rather than an ID, runs with `runMatchWith`,
taking each position's setup from `tournamentRunSetup` and a
`TournamentMatchConfig`.

## Seeds and match IDs

One tournament uses two secret master seeds:

- The depth master seed controls where simulations stop: each final bot run
  gets its own stream of stop decisions.
- The bot master seed controls the random values returned to bots.

Generate both seeds once, after the submissions and match list are final.
Python 3 can generate them with the operating system's secure random-number
generator. This command writes them to a seeds file that only your user can
read:

```text
(umask 077 && python3 -c "import secrets; print('depth=' + secrets.token_hex(32)); print('bot=' + secrets.token_hex(32))" > seeds.txt)
```

Store the two generated values in a password manager or another protected file
under memorable labels. Do not replace them with memorable phrases. Do not put
real tournament seeds in this repository or normal result logs. Keep them
secret until every match that uses them has finished.

For numbered matches, as `runMatch` plays them, use the following process:

1. Finish the submissions, settings, and match list. Give every actual run,
   including every repetition of a pairing, its own row.
2. Generate and store the two master seeds.
3. Assign match IDs `1` through `N` before workers start.
4. Run each row with the same master seeds and that row's ID.
5. Store the ID beside the returned `MatchResult`, without storing the secrets.

The runner calculates the private per-match random values from the two masters
and the ID. Using the same masters, ID, settings, and bots repeats the same
match. Use this only when you intend to repeat an earlier run exactly. The
development suite and the `match` command number their matches this way, with
the public development seeds.

### Tournament seeds

The `tournament` command does not derive seeds from match IDs. Each final bot
run's two seeds come from the master seeds and the match's key: the two
entrants' IDs and the repetition. The configuration fixes the match list, and
the seeds file is generated as above.

- With `shared_seeds` false, the HMAC message holds the two IDs in sorted
  order, the repetition, and which of the two entrants acts, so every run gets
  seeds of its own. Because the IDs are sorted, a run's seeds do not depend on
  which entrant is player A.
- With `shared_seeds` true, the message holds only the repetition, so every
  run of that repetition gets the same seeds.

The two rules and the numbered matches use different labels, so one seeds
file never gives two of them the same seed. Using the same seeds file, entrant
IDs, settings, and bots repeats a match exactly; renaming an entrant gives its
matches new random values. `TournamentSeeds.deriveTournamentStopSeed`
documents the exact bytes.

## Current security boundary

The example submissions compile against the small public API and cannot import
the runner's private modules through their package dependencies. This is not a
complete sandbox. The validation, baseline, and tournament commands narrow
compiler inputs, apply wall-clock limits, and cap the heap of every bot run,
but the project still needs operating-system controls for filesystem, process,
network, and CPU access, and a memory cap for the compiler, before it can
safely compile or run hostile submissions.

See [PROJECT_INTENT.md](PROJECT_INTENT.md) for the research commitments and
[osgt_design_spec.md](osgt_design_spec.md) for the exact API, random-number
rules, and seed-handling rules.

# OSGT Tournament Core

This repository contains the Haskell tournament runner for the SPAR study of
cooperation in open-source games. Submitted strategies play a one-shot
Prisoner's Dilemma. A strategy may simulate an opponent through the public API,
but it may not inspect the opponent's source code.

The runner currently supports strategy execution, bounded random integers,
simulation with a random depth limit, scoring, repeatable matches, submission
validation, and evaluation against a fixed development-baseline suite. It does
not yet provide the full tournament command-line tool.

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
or timeout setting. Researchers can add `--include-matches` to include the
individual completed-match records as well as the default aggregates once the
command reaches match execution:

```text
cabal run osgt -- baselines path/to/strategy.hs --include-matches
```

Development suite `development-v3` always runs all eight public baselines:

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
- `budget_burner` simulates itself against its opponent, so that the chain of
  simulations reaches the depth limit, then returns `D`.

These correspond to the baseline table in the project specification. The design
specification records how each table row was interpreted.

Each baseline gets ten matches, with the submission always as player A.
Match IDs are permanently assigned in registry order: `cooperate` uses 1--10,
`defect` 11--20, `fair` 21--30, `coin_toss` 31--40, `epsilon_naive_fair`
41--50, `exploit` 51--60, `punish` 61--70, and `budget_burner` 71--80. New
baselines are appended rather than changing these assignments.

The suite uses simulation-depth stop probability `1/3` and these public,
development-only seeds:

```text
depth = 000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f
bot   = 202122232425262728292a2b2c2d2e2f303132333435363738393a3b3c3d3e3f
```

Consequently, an unchanged submission receives the same development samples on
every call. These seeds and match IDs must not be reused for held-out evaluation
or the final tournament.

A successful response has `status: "ok"`, the baseline-set version, fixed
settings, one aggregate per baseline, and diagnostics. Joint-action keys always
put the submission first:

```json
{
  "status": "ok",
  "baseline_set": "development-v3",
  "settings": {
    "repetitions_per_baseline": 10,
    "simulation_depth_stop_probability": "1/3"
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
all eight. With `--include-matches`, the top-level `matches` array records the
`baseline`, `repetition`, `match_id`, `sampled_simulation_depth`,
`submission_action`, `baseline_action`, `submission_payoff`, and
`baseline_payoff` for every completed match. Failures before match execution
omit this field even when the option was supplied.

The fixed compilation timeout is 30 seconds and the fixed timeout for each
match child process is 5 seconds. Status is one of `ok`, `compile_error`,
`link_error`, `runtime_error`, `timeout`, or `error`. Evaluation stops at the
first failure and returns its phase and, when applicable, baseline, repetition,
and match ID. Completed aggregates and requested match records are
retained; the runner never invents an action or payoff for a failed match.
Success exits with code 0, a submission compilation error with code 1, and all
other failures with code 2.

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
Its process groups and wall-clock limits provide cleanup, not full filesystem,
network, memory, or CPU isolation. Put the whole command in an external sandbox
when compiling or running an untrusted submission.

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
`counterfactual`. It returns `Nothing` when the simulation depth limit prevents
the call. Simulations started during one final bot run use the same sequence of
random values as their caller, so a simulation can change a later `uniform`
result.

Only the two final actions affect the payoff. Actions returned by `simulate`
give information to a strategy but receive no score.

Submitted code cannot inspect a `Bot`, start a strategy computation itself, or
turn an arbitrary `IO` action into `StrategyM`.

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

`MatchResult` contains the chosen simulation depth, final actions, and payoffs.

## Seeds and match IDs

One tournament uses two secret master seeds:

- The depth master seed controls the simulation-depth choices.
- The bot master seed controls the random values returned to bots.

Generate both seeds once, after the submissions and match list are final. Python
3.10 can generate them with the operating system's secure random-number
generator:

```text
py -3.10 -c "import secrets; print('depth=' + secrets.token_hex(32)); print('bot=' + secrets.token_hex(32))"
```

Store the two generated values in a password manager or another protected file
under memorable labels. Do not replace them with memorable phrases. Do not put
real tournament seeds in this repository or normal result logs. Keep them
secret until every match that uses them has finished.

Use the following process:

1. Finish the submissions, settings, and match list. Give every actual run,
   including every repetition of a pairing, its own row.
2. Generate and store the two master seeds.
3. Assign match IDs `1` through `N` before workers start.
4. Run each row with the same master seeds and that row's ID.
5. Store the ID beside the returned `MatchResult`, without storing the secrets.

The runner calculates the private per-match random values from the two masters
and the ID. Using the same masters, ID, settings, and bots repeats the same
match. Use this only when you intend to repeat an earlier run exactly.

## Current security boundary

The example submissions compile against the small public API and cannot import
the runner's private modules through their package dependencies. This is not a
complete sandbox. The validation and baseline commands narrow compiler inputs
and apply fixed wall-clock limits, but the project still needs operating-system
controls for filesystem, process, network, memory, and CPU access before it can
safely compile or run hostile submissions.

See [PROJECT_INTENT.md](PROJECT_INTENT.md) for the research commitments and
[osgt_design_spec.md](osgt_design_spec.md) for the exact API, random-number
rules, and seed-handling rules.

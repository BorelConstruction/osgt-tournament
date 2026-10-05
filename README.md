# OSGT Tournament Core

This repository contains the Haskell tournament runner for the SPAR study of
cooperation in open-source games. Submitted strategies play a one-shot
Prisoner's Dilemma. A strategy may simulate an opponent through the public API,
but it may not inspect the opponent's source code.

The runner currently supports strategy execution, bounded random integers,
simulation with a random depth limit, scoring, repeatable matches, and an
initial submission-compilation command. It does not yet provide the full
tournament command-line tool.

## Build and run

The package requires GHC 8.8 or later (`base >= 4.13`) and Cabal.

```text
cabal v2-update
cabal v2-build all
cabal v2-test all
cabal v2-run osgt-example
```

The example uses fixed public test seeds. Do not use those seeds for a real
tournament.

## Validate a submission

The initial validator accepts one UTF-8 `.hs` file. The file may have any base
name, but it must declare `module Submission` and export a value named
`submission` that GHC can use at type `GameAPI.Bot`. An explicit type signature
is optional.

Run it from this repository so it can use the public API package built by the
same Cabal project:

```text
cabal run osgt -- validate path\to\strategy.hs
cabal run osgt -- validate path\to\strategy.hs --json
cabal run osgt -- validate path\to\strategy.hs --json --timeout-seconds 30
```

The default compiler timeout is 30 seconds. A zero-second timeout is accepted
for testing. Human output begins with the status. JSON mode writes exactly one
object to standard output:

```json
{"status":"accepted","diagnostics":[]}
```

`status` is one of `accepted`, `rejected`, `error`, or `timeout`;
`diagnostics` is an ordered array of strings. Acceptance exits with code 0,
source rejection with code 1, and checker errors or timeouts with code 2.
Warnings are returned as diagnostics but do not cause rejection.

The checker copies at most 1 MiB of the source, byte for byte, into a fresh
temporary directory as `Submission.hs`. It compiles a trusted wrapper with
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

This first validator is **Windows-only**. It gives the compiler a wall-clock
timeout and uses a Windows process job so termination includes compiler child
processes. It does not impose a memory or CPU limit and does not provide an
operating-system sandbox. In particular, acceptance establishes parsing,
imports, type checking, and the listed compilation restrictions only. It does
not establish linking, termination, runtime safety, or correct bot behavior.
Run validation inside an external sandbox when submitted source is hostile.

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

Trusted code runs a match with:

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
It does not contain the match ID. The caller already has `MatchConfig.matchId`
and writes that ID beside the result in the tournament log.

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
complete sandbox. The validation command narrows compiler inputs and applies a
compiler timeout, but the project still needs operating-system controls for
filesystem, process, network, memory, and CPU access before it can safely
compile or run hostile submissions.

See [PROJECT_INTENT.md](PROJECT_INTENT.md) for the research commitments and
[osgt_design_spec.md](osgt_design_spec.md) for the exact API, random-number
rules, and seed-handling rules.

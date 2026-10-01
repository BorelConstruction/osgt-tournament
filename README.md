# OSGT Tournament Core

This repository contains the Haskell tournament runner for the SPAR study of
cooperation in open-source games. Submitted strategies play a one-shot
Prisoner's Dilemma. A strategy may simulate an opponent through the public API,
but it may not inspect the opponent's source code.

The runner currently supports strategy execution, bounded random integers,
simulation with a random depth limit, scoring, and repeatable matches. It does
not yet provide the full tournament command-line tool or a complete sandbox for
untrusted submissions.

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

## Write a strategy

A submission imports `GameAPI` and exports a `Bot`. The public API provides
`bot`, `simulate`, and `uniform`:

```haskell
submission :: Bot
submission = bot $ \opponent -> do
  observed <- simulate opponent submission
  choice <- uniform 2
  case observed of
    Nothing -> pure (if choice == 0 then C else D)
    Just action -> pure action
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
complete sandbox. The project still needs controls for filesystem, process,
network, memory, CPU, and elapsed-time access before it can safely run hostile
submissions.

See [PROJECT_INTENT.md](PROJECT_INTENT.md) for the research commitments and
[osgt_design_spec.md](osgt_design_spec.md) for the exact API, random-number
rules, and seed-handling rules.

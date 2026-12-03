# Tournament rules and API

## Your file

- One Haskell source file that declares `module Submission (submission) where`,
  imports `GameAPI`, and defines `submission :: Bot`.
- It is compiled as Haskell 2010 with Safe Haskell. Only the `base` package and
  `GameAPI` are available.
- The characters `{-#` must not appear anywhere in the file, not even in a
  comment or a string, so no pragmas are allowed, including `LANGUAGE`.
- The file must be UTF-8 text of at most 1 MiB.

## Simulation

Your strategy cannot read its opponent's code, but it can run it:
`simulate opponent someBot` runs the opponent's strategy against `someBot` and
returns `Just` the action the opponent would choose. Opponents can simulate you
in the same way.

There is a chance a `simulate` call does not result in a simulation: with a
fixed probability, independently of every other call, it returns `Nothing`
without running anything. You are not told this probability, and the
tournament may use a different value from the baseline runs. Simulations can
contain further simulations, so a chain of nested simulations ends at a random
depth.

The random number seeds used for the simulation and in the real match will not
be the same, so simulations agree with the real behavior only on average.

## Budget and failures

Each time your strategy plays a match, that run, together with every
simulation started inside it, has limits you are not told. The tournament's
limits may differ from those of the baseline runs.

- A budget of `simulate` calls. It counts calls at every nesting level,
  including calls made by the strategies you simulate and calls that return
  `Nothing`.
- A memory limit.
- A time limit.

A run fails if it goes over a limit or raises an error, for example `error`,
`undefined`, a missing case in a pattern match, or `uniform` with an argument
below 1. A failure inside a simulation fails the whole run that started it, so
if a strategy you simulate fails, your own run fails.

In the tournament, a strategy whose run fails is scored as if it had played D.

## Baseline runs

Each baseline run replays the same matches with the same random values, so
testing an unchanged strategy again gives the same results. The only exception
is a match that comes close to the time limit, which can finish in one
baseline run and not in the next. The tournament uses different random values.

## API

```haskell
data Action = C | D    -- with Eq and Show

bot      :: (Bot -> StrategyM Action) -> Bot
simulate :: Bot -> Bot -> StrategyM (Maybe Action)
uniform  :: Integer -> StrategyM Integer
```

- `bot f` makes a strategy. When it plays, `f` receives the opponent.
- `simulate target counterfactual` runs `target` against `counterfactual`, as
  described under Simulation.
- `uniform n` returns a random integer from 0 to n - 1, each equally likely.
  `n` must be at least 1.
- `StrategyM` is a monad, so you can use `do` notation.
- A `Bot` cannot be compared, printed or inspected; it can only be run with
  `simulate`.

Your strategy cannot read or write files, use the network, or start other
programs.

## Examples

A complete file:

```haskell
module Submission (submission) where

import GameAPI

submission :: Bot
submission = bot (\_ -> pure C)
```

Inside a strategy, where `opponent` is the bot that `bot` passed to you:

```haskell
reply <- simulate opponent submission   -- the opponent against your own strategy
let theyDefect = reply == Just D        -- False if they cooperate or the call stopped
```

```haskell
roll <- uniform 6                       -- 0, 1, 2, 3, 4 or 5
let isEven = roll `mod` 2 == 0
```
